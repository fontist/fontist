# frozen_string_literal: true

# Ractor plumbing for the boot/worker split (fontist/fontist#643).
#
# {Fontist::Context} is the architecture: global read-only content (the
# installed-font indexes, the font paths, the module settings) is published
# by the boot phase as a shareable value; context information (the per-Ractor
# memos) stays in the Ractor that derived it. This module is the plumbing
# underneath: the per-Ractor store, the Ractor predicates and the
# third-party shims.
#
# The shims at the bottom of this file (and in bindata_ractor_shims.rb) keep
# Lutaml 0.12 and BinData 3.0.1 usable in a non-main Ractor: both memoize
# per-class data into class instance variables a worker may not write. The
# file reopens several third-party classes and mirrors upstream method
# bodies, so the structural metrics do not apply to it.
# rubocop:disable Style/OneClassPerFile, Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/MethodLength, Layout/LineLength
module Fontist
  module RactorSupport
    # Read-only, shareable view of a BinData class's accepted parameters.
    class AcceptedParameters
      def initialize(mandatory, optional, default, mutually_exclusive)
        @mandatory = mandatory
        @optional = optional
        @default = default
        @mutually_exclusive = mutually_exclusive
      end

      def mandatory
        @mandatory
      end
      alias mandatory_parameters mandatory

      def optional
        @optional
      end
      alias optional_parameters optional

      def default(_args = nil)
        @default
      end
      alias default_parameters default

      def mutually_exclusive
        @mutually_exclusive
      end
      alias mutually_exclusive_parameters mutually_exclusive
    end

    EMPTY_ACCEPTED_PARAMETERS =
      AcceptedParameters.new([].freeze, [].freeze, {}.freeze, [].freeze).freeze

    class << self
      # Whether the caller runs in a non-main Ractor. Always false on engines
      # without Ractor (JRuby) and on the main Ractor. `Ractor.main` tests
      # the current Ractor on every Ruby that ships Ractor; `Ractor.main?`
      # only exists since Ruby 3.4.
      def non_main_ractor?
        ractor? && !Ractor.current.equal?(Ractor.main)
      end

      def main_ractor?
        !non_main_ractor?
      end

      def ractor?
        defined?(Ractor) && Ractor.respond_to?(:main)
      end

      def assert_main_ractor!(operation)
        return if main_ractor?

        raise Errors::GeneralError,
              "#{operation} must be called in the main Ractor"
      end

      # A deeply frozen, shareable copy of +value+. Falls back to +value+
      # where Ractor is unavailable or the value cannot be made shareable.
      def shareable(value)
        return value unless defined?(Ractor) && Ractor.respond_to?(:make_shareable)
        return value if Ractor.shareable?(value)

        Ractor.make_shareable(value)
      rescue Ractor::Error, TypeError
        value
      end

      # Deep-freeze a declaration so it is read-only content in every Ruby
      # (and therefore Ractor-shareable where Ractor exists).
      def deep_freeze(value)
        case value
        when Hash
          value.each do |key, item|
            deep_freeze(key)
            deep_freeze(item)
          end
          value.freeze
        when Array
          value.each { |item| deep_freeze(item) }
          value.freeze
        when String
          value.freeze
        else
          value
        end
      end

      # Whether +value+ may cross a Ractor boundary.
      def shareable?(value)
        return true unless defined?(Ractor) && Ractor.respond_to?(:shareable?)

        Ractor.shareable?(value)
      end

      # Per-Ractor store: Ractor-local storage when available (shared by every
      # thread of that Ractor), thread-local storage otherwise.
      def store
        if ractor? && Ractor.current.respond_to?(:[])
          Ractor.current[:fontist_ractor_store] ||= {}
        else
          Thread.current[:fontist_ractor_store] ||= {}
        end
      end

      # The value for +key+, computing it once per Ractor on first use.
      def local_fetch(key)
        local_store = store
        return local_store[key] if local_store.key?(key)

        local_store[key] = yield
      end

      def local_set(key, value)
        store[key] = value
      end

      def local_get(key)
        store[key]
      end

      def local_delete(key)
        store.delete(key)
      end

      # Install the third-party shims. The Lutaml ones live in this file
      # (Lutaml is loaded with fontist); the BinData ones need fontisan, the
      # gem that loads BinData, so it is loaded here (idempotent) in the main
      # Ractor: a worker must find the classes already prepared, never load
      # and shim them itself.
      def apply_third_party_shims!
        return unless main_ractor?
        return if @third_party_shims_applied

        require "fontisan"
        patch_bindata_primitive!
        seed_bindata_int_classes!
        # fontisan installs the same BinData shims when it loads BinData.
        # Reapplying them here redefines EMPTY_PARAMS and every mirrored
        # method, emitting a warning on every boot. Only fill the gap for a
        # fontisan release that predates the shims.
        if defined?(BinData) &&
            !BinData::BaseArgProcessor.const_defined?(:EMPTY_PARAMS, false)
          require "fontist/bindata_ractor_shims"
        end

        @third_party_shims_applied = true
      rescue StandardError => e
        Fontist.ui.debug("Ractor shims not applied: #{e.message}")
      end

      # BinData::BasePrimitive#method_missing caches a delegated method with
      # class_eval on the object's class. In a worker that class belongs to
      # the main Ractor, so Ruby 4.1 raises Ractor::IsolationError. Dispatch
      # straight to the snapshot value there; keep BinData's cache in main.
      def patch_bindata_primitive!
        return unless defined?(BinData::BasePrimitive)

        klass = BinData::BasePrimitive
        return if klass.method_defined?(:__fontist_original_base_primitive_method_missing, false) ||
          klass.method_defined?(:__fontisan_original_base_primitive_method_missing, false)

        klass.class_eval do
          alias __fontist_original_base_primitive_method_missing method_missing

          def respond_to_missing?(symbol, include_all = false)
            snapshot.respond_to?(symbol, include_all) || super
          end

          def method_missing(symbol, ...)
            if Fontist::RactorSupport.non_main_ractor?
              child = snapshot
              return child.__send__(symbol, ...) if child.respond_to?(symbol)

              return super
            end

            __fontist_original_base_primitive_method_missing(symbol, ...)
          end
        end
      end

      # BinData defines its integer classes lazily through a class-variable
      # mutex and a module_eval of BinData, both main-Ractor-only. Define the
      # classes a worker could name before any worker runs.
      def seed_bindata_int_classes!
        return unless defined?(BinData)

        (8..64).step(8) do |bits|
          ["Uint#{bits}be", "Uint#{bits}le", "Int#{bits}be", "Int#{bits}le"].each do |name|
            BinData.const_get(name)
          end
        end
      end

      # Build the formula lookup sidecars (the JSON beside each formula index
      # file) in the main Ractor, so a worker's formula lookups only read:
      # a worker never writes a sidecar.
      def prepare_formula_lookups!
        return unless main_ractor?

        [Fontist::Indexes::DefaultFamilyFontIndex,
         Fontist::Indexes::PreferredFamilyFontIndex,
         Fontist::Indexes::FilenameIndex].each(&:lookup_index)
      rescue StandardError => e
        Fontist.ui.debug("Ractor formula lookups not prepared: #{e.message}")
      end

      # Publish a shareable mapping snapshot for every Lutaml model class the
      # process has loaded, so a worker Ractor can parse the same documents
      # (a model class loaded later publishes its own mappings when its
      # mapping DSL runs).
      def publish_lutaml_mappings!
        return unless main_ractor?
        return unless defined?(Lutaml::Model::Serializable)

        ObjectSpace.each_object(Class) do |klass|
          next unless klass <= Lutaml::Model::Serializable
          next unless klass.respond_to?(:fontist_publish_ractor_mappings!)

          klass.fontist_publish_ractor_mappings!
        end
      end

      # Compile every loaded Lutaml model's state-default seed methods in
      # the main Ractor. lutaml-model 0.12.37 compiles them onto the model
      # class on first use with a per-Ractor cache; Ruby 4.1 forbids a
      # non-main Ractor from modifying a class created by another Ractor, so
      # a worker must find the methods compiled (see the
      # AttributeDefinition shim).
      def prepare_lutaml_state_defaults!
        return unless main_ractor?
        return unless defined?(Lutaml::Model::Serializable)
        return unless defined?(Lutaml::Model::Serialize::AttributeDefinition)
        return unless Lutaml::Model::Serialize::AttributeDefinition
          .method_defined?(:walk_state_defaults_name!)

        register_id = Lutaml::Model::Config.default_register
        ObjectSpace.each_object(Class) do |klass|
          next unless klass <= Lutaml::Model::Serializable
          next unless klass.respond_to?(:walk_state_defaults_name!)

          prepare_class_state_defaults!(klass, register_id)
        rescue StandardError => e
          Fontist.ui.debug(
            "Lutaml state defaults not prepared for #{klass}: #{e.message}",
          )
        end
      end

      def prepare_class_state_defaults!(klass, register_id)
        klass.compiled_state_defaults_name!(register_id)
        klass.sparse_state_defaults_name!(register_id)
        klass.walk_state_defaults_name!(register_id)
        return unless klass.respond_to?(:lutaml_content_scanner_name!)

        klass.lutaml_content_scanner_name!(register_id)
      end
      private :prepare_class_state_defaults!

      # A shareable snapshot of a BinData
      # BinData::AcceptedParametersPlugin::AcceptedParameters instance.
      def accepted_parameters_snapshot(params)
        shareable(AcceptedParameters.new(
                    params.mandatory.dup,
                    params.optional.dup,
                    params.default.dup,
                    params.mutually_exclusive.map(&:dup),
                  ))
      end

      # Lutaml::Model::Register._resolve_for_child_uncached (private) without
      # the RESOLVE_CACHE constant, which a non-main Ractor may not touch.
      def lutaml_resolve_for_child(child_class, parent_register)
        default_reg = if child_class.is_a?(Class) &&
            child_class.include?(Lutaml::Model::Serialize)
                        child_class.lutaml_default_register
                      end
        return parent_register unless default_reg

        parent_id =
          case parent_register
          when Symbol then parent_register
          when String then parent_register.to_sym
          else
            parent_register.respond_to?(:id) ? parent_register.id : parent_register
          end
        return default_reg if parent_id.nil?
        return default_reg if parent_id == default_reg
        return default_reg if parent_id == Lutaml::Model::Config.default_register

        parent_ctx = Lutaml::Model::GlobalContext.context(parent_id)
        if parent_ctx&.fallback_ids&.include?(default_reg)
          parent_id
        else
          default_reg
        end
      end

      # A shareable snapshot of a BinData DSL parser: its fields container
      # (copied, the field/prototype objects are frozen in place) and the
      # dsl_params hash computed from it.
      def bindata_dsl_snapshot(parser)
        fields = parser.fields
        fields_snapshot = shareable(fields.fontist_snapshot)
        params = parser.dsl_params
        params = params.merge(fields: fields_snapshot) if params[:fields].equal?(fields)
        shareable({ dsl_params: params, fields: fields_snapshot })
      end
    end

    # Fallback for an unshareable implicit default Proc (Lutaml's
    # `initialize_empty: true` collection default closes over its Attribute
    # object): a shareable Proc returning an empty Array.
    EMPTY_COLLECTION_DEFAULT = shareable(-> { [] })
  end
end

# Lutaml 0.12 memoizes per-class data in class instance variables and
# mutable constants, which a non-main Ractor may neither write nor read
# unless shareable. The shims below keep every memo in the main Ractor and
# let a worker compute the value without touching class state (the shims
# mirror fontisan's RactorSupport, fontisan#453).
module Lutaml
  module Model
    class Collection
      class << self
        # The per-subclass ivar name for the `collection` accessors.
        def collection_ivar_name
          name = @collection_ivar_name
          return name if name
          return :"@#{instance_name}" if Fontist::RactorSupport.non_main_ractor?

          @collection_ivar_name = :"@#{instance_name}"
        end
      end
    end

    class Transform
      class << self
        alias __fontist_original_cached_transform cached_transform

        # The compiled-transform cache is a mutable constant; a non-main
        # Ractor compiles a fresh Transform for its call instead.
        def cached_transform(context, register, mappings = nil)
          return new(context, register, mappings) if Fontist::RactorSupport.non_main_ractor?

          __fontist_original_cached_transform(context, register, mappings)
        end
      end
    end

    class Register
      class << self
        alias __fontist_original_resolve_for_child resolve_for_child

        # The register resolution cache is a Concurrent::Map constant; a
        # non-main Ractor computes the resolution without touching it.
        def resolve_for_child(child_class, parent_register)
          if Fontist::RactorSupport.non_main_ractor?
            return Fontist::RactorSupport.lutaml_resolve_for_child(child_class,
                                                                   parent_register)
          end

          __fontist_original_resolve_for_child(child_class, parent_register)
        end
      end
    end

    module Delta
      class << self
        alias __fontist_original_delta_epoch epoch

        # The baseline epoch lives in a module ivar; a non-main Ractor uses
        # its local copy (a fresh full render).
        def epoch
          return 0 if Fontist::RactorSupport.non_main_ractor?

          __fontist_original_delta_epoch
        end
      end
    end

    module Serialize
      module TransformationBuilder
        alias __fontist_original_transformation_for transformation_for

        # The TransformationRegistry singleton holds mutable caches a
        # non-main Ractor may not touch; compile a fresh transformation.
        def transformation_for(format, register = nil, mapping: nil)
          if Fontist::RactorSupport.non_main_ractor? && mapping.nil?
            resolved = Lutaml::Model::Register.resolve_for_child(self, register)
            return build_transformation(format, resolved)
          end
          __fontist_original_transformation_for(format, register,
                                                mapping: mapping)
        end
      end

      module ClassMethods
        # Refresh Lutaml's own shareable mapping snapshot after the XML
        # mapping DSL runs. Lutaml publishes it at attribute-definition
        # time, before a class's `xml do` block. Its snapshot is built from
        # detached Marshal blobs, so it never freezes the live mapping; a
        # deep_dup copy would (the Sequence keys of
        # sequence_importable_mappings and options[:sequence] keep the live
        # mapping reachable), breaking later deferred imports such as
        # omml's ensure_mappings_imported!.
        def fontist_publish_ractor_mappings!
          return unless defined?(Ractor) && Ractor.respond_to?(:make_shareable)
          return if Fontist::RactorSupport.non_main_ractor?
          return unless respond_to?(:publish_ractor_mappings!)

          publish_ractor_mappings!
        rescue StandardError
          nil
        end

        def mappings
          return @mappings unless Fontist::RactorSupport.non_main_ractor?

          cache = (Ractor.current[:__fontist_ractor_mappings__] ||= {})
          return cache[self] if cache.key?(self)

          cache[self] = defined?(super) ? super : {}
        end
      end

      module FormatConversion
        alias __fontist_original_process_mapping process_mapping

        def process_mapping(format, ...)
          result = __fontist_original_process_mapping(format, ...)
          fontist_publish_ractor_mappings!
          result
        end

        alias __fontist_original_declare_serialization_mapping declare_serialization_mapping

        def declare_serialization_mapping(format, name, ...)
          result = __fontist_original_declare_serialization_mapping(format,
                                                                    name, ...)
          fontist_publish_ractor_mappings!
          result
        end

        alias __fontist_original_mappings_for mappings_for

        def mappings_for(format, register = nil)
          unless Fontist::RactorSupport.non_main_ractor?
            return __fontist_original_mappings_for(format, register)
          end

          resolved = Lutaml::Model::Register.resolve_for_child(self, register)
          mapping = mappings[format] || default_mappings(format)
          register_id = resolved.respond_to?(:id) ? resolved.id : resolved
          mapping.ensure_mappings_imported!(register_id)
          mapping
        end
      end

      module Initialization
        alias __fontist_original_publish_ractor_metadata! publish_ractor_metadata!

        def publish_ractor_metadata!
          result = __fontist_original_publish_ractor_metadata!
          fontist_publish_ractor_mappings!
          result
        end
      end

      if defined?(AttributeDefinition) &&
          AttributeDefinition.method_defined?(:walk_state_defaults_name!)
        # lutaml-model 0.12.37 compiles the state-default seed methods onto
        # the model class on first use, cached per Ractor. Ruby 4.1 forbids
        # a non-main Ractor from modifying a class created by another
        # Ractor, so a worker cannot recompile a seed the main Ractor
        # already compiled: return the compiled method name when it is
        # present, and only compile when the class belongs to the worker.
        module AttributeDefinition
          def fontist_worker_state_defaults_name!(method_name)
            return method_name if method_defined?(method_name, false) ||
              private_method_defined?(method_name, false)

            yield
          rescue StandardError => e
            raise unless defined?(Ractor::IsolationError) &&
              e.is_a?(Ractor::IsolationError)

            raise Fontist::Context::NotPublishedError.new(
              "#{inspect} compiled state defaults #{method_name}",
            )
          end
          private :fontist_worker_state_defaults_name!

          alias __fontist_original_compiled_state_defaults_name! compiled_state_defaults_name!

          def compiled_state_defaults_name!(register_id)
            if Fontist::RactorSupport.non_main_ractor?
              return fontist_worker_state_defaults_name!(
                :"__init_state_defaults_#{register_id}",
              ) do
                __fontist_original_compiled_state_defaults_name!(register_id)
              end
            end

            __fontist_original_compiled_state_defaults_name!(register_id)
          end

          alias __fontist_original_sparse_state_defaults_name! sparse_state_defaults_name!

          def sparse_state_defaults_name!(register_id)
            if Fontist::RactorSupport.non_main_ractor?
              return fontist_worker_state_defaults_name!(
                :"__init_sparse_state_defaults_#{register_id}",
              ) do
                __fontist_original_sparse_state_defaults_name!(register_id)
              end
            end

            __fontist_original_sparse_state_defaults_name!(register_id)
          end

          alias __fontist_original_walk_state_defaults_name! walk_state_defaults_name!

          def walk_state_defaults_name!(register_id)
            if Fontist::RactorSupport.non_main_ractor?
              return fontist_worker_state_defaults_name!(
                :"__init_walk_state_defaults_#{register_id}",
              ) do
                __fontist_original_walk_state_defaults_name!(register_id)
              end
            end

            __fontist_original_walk_state_defaults_name!(register_id)
          end

          alias __fontist_original_lutaml_content_scanner_name! lutaml_content_scanner_name!

          def lutaml_content_scanner_name!(register)
            if Fontist::RactorSupport.non_main_ractor?
              register_id = extract_register_id(register)
              return fontist_worker_state_defaults_name!(
                :"__lutaml_content_scan_#{register_id}",
              ) do
                __fontist_original_lutaml_content_scanner_name!(register)
              end
            end

            __fontist_original_lutaml_content_scanner_name!(register)
          end
        end
      end
    end

    class Mapping
      FontistRactorWorkerRegister = ::Struct.new(:id) do
        def get_class_without_register(name)
          Object.const_get(name.to_s)
        rescue NameError
          raise Lutaml::Model::UnknownTypeError.new(name, id)
        end
      end

      alias __fontist_original_model_mapping_initialize initialize

      def initialize
        __fontist_original_model_mapping_initialize
        @mappings_imported = {}
      end

      alias __fontist_original_register register

      def register(register_id = nil)
        register_id ||= Lutaml::Model::Config.default_register
        if Fontist::RactorSupport.non_main_ractor?
          cache = (Ractor.current[:__fontist_worker_registers__] ||= {})
          return cache[register_id] ||= FontistRactorWorkerRegister.new(register_id)
        end

        __fontist_original_register(register_id)
      end
    end

    module RenderPolicy
      # The render skip-plan cache is a mutable constant; a non-main Ractor
      # keeps its own identity-keyed plan table.
      def check_skip_logic?(value, rule, context_obj)
        plans =
          if Fontist::RactorSupport.non_main_ractor?
            Ractor.current[:__fontist_lutaml_render_skip_plans__] ||=
              {}.compare_by_identity
          else
            SKIP_PLANS
          end
        per_host = (plans[self] ||= {}.compare_by_identity)
        skip_plan = (per_host[rule] ||= [extract_attribute_name(rule),
                                         to_value_map(rule)])
        attr_name, to_map = skip_plan

        if value.nil?
          return to_map[:nil] == :omitted
        end
        if Lutaml::Model::Utils.empty?(value)
          return to_map[:empty] == :omitted
        end
        if Lutaml::Model::Utils.uninitialized?(value)
          return to_map[:omitted] == :omitted || to_map[:omitted].nil?
        end
        if (value.is_a?(TrueClass) || value.is_a?(FalseClass)) && to_map[value] &&
            (to_map[value] == :omitted)
          return true
        end

        should_skip_default?(value, rule, context_obj, attr_name)
      end
      private :check_skip_logic?
    end

    module Type
      class Value
        class << self
          def fontist_prepare_ractor_serializers!
            @format_type_serializers = Fontist::RactorSupport.shareable(
              @format_type_serializers,
            )
          end

          alias __fontist_original_format_type_serializer_for format_type_serializer_for

          # The format type serializer registry/cache lives in class state;
          # keep the registry shareable and the cache Ractor-local.
          def format_type_serializer_for(format, type_class)
            unless Fontist::RactorSupport.non_main_ractor?
              return __fontist_original_format_type_serializer_for(format,
                                                                   type_class)
            end

            lookup = (Ractor.current[:__fontist_serializer_lookup_cache__] ||= {})
            per_format = (lookup[format] ||= {}.compare_by_identity)
            return per_format[type_class] if per_format.key?(type_class)

            klass = type_class
            found = nil
            while klass && klass <= Value
              s = @format_type_serializers[[format, klass]]
              if s
                found = s
                break
              end

              klass = klass.superclass
            end
            per_format[type_class] = found
            found
          end

          alias __fontist_original_register_format_type_serializer register_format_type_serializer

          def register_format_type_serializer(format, type_class, to: nil, from: nil) # rubocop:disable Naming/MethodParameterName
            entry = { to: to, from: from }.compact
            key = [format, type_class].freeze
            if Fontist::RactorSupport.non_main_ractor?
              cache = (Ractor.current[:__fontist_format_type_serializers__] ||= {})
              cache[key] = entry
            else
              @format_type_serializers = Fontist::RactorSupport.shareable(
                @format_type_serializers.merge(key => entry),
              )
            end
            entry
          end
        end
      end
    end

    class AdapterResolver
      class << self
        alias __fontist_original_warn_deprecated_adapter warn_deprecated_adapter

        # The adapter deprecation table holds mutable array keys; a non-main
        # Ractor skips the one-time deprecation warning.
        def warn_deprecated_adapter(format, type_name)
          return if Fontist::RactorSupport.non_main_ractor?

          __fontist_original_warn_deprecated_adapter(format, type_name)
        end
      end
    end
  end

  module KeyValue
    class Mapping
      alias __fontist_original_kv_mapping_initialize initialize

      def initialize(format = nil)
        __fontist_original_kv_mapping_initialize(format)
        @register_mappings = {}
      end

      alias __fontist_original_mappings_hash mappings_hash

      def mappings_hash(register_id = nil)
        if register_id.nil? || register_id == :default
          @mappings
        else
          @mappings.merge(@register_mappings[register_id] || {})
        end
      end

      alias __fontist_original_import_model_mappings import_model_mappings

      def import_model_mappings(model, register_id = nil)
        reg_id = register(register_id).id
        @register_mappings[reg_id] ||= {}
        __fontist_original_import_model_mappings(model, register_id)
      end
    end
  end

  module Native
    class << self
      alias __fontist_original_configured_lane configured_lane

      # The native KV lane caches plans and small-emit gate state in
      # unshareable module ivars; a non-main Ractor uses the Ruby lane.
      def configured_lane
        return :ruby if Fontist::RactorSupport.non_main_ractor?

        __fontist_original_configured_lane
      end
    end
  end
end

Lutaml::Model::Type::Value.fontist_prepare_ractor_serializers!

if defined?(Lutaml::Model::RactorSupport)
  # Lutaml's Ractor metadata publication rejects Proc attribute defaults
  # (e.g. `default: -> { [] }`) in shareable_copy even when the class-body
  # lambda itself can be made shareable. Extend it to freeze/shareable Procs;
  # an unshareable implicit collection default falls back to an empty Array.
  module Lutaml
    module Model
      module RactorSupport
        class << self
          alias __fontist_original_shareable_copy shareable_copy

          def shareable_copy(value)
            if value.is_a?(Proc)
              unless defined?(Ractor) && Ractor.respond_to?(:make_shareable)
                return value
              end
              return value if Ractor.shareable?(value)

              begin
                return Ractor.make_shareable(value)
              rescue StandardError
                return Fontist::RactorSupport::EMPTY_COLLECTION_DEFAULT
              end
            end
            __fontist_original_shareable_copy(value)
          end
        end
      end
    end
  end
end

# Lutaml's yeptris adapter availability probe memoizes into a class ivar;
# a non-main Ractor probes locally instead (fontist/fontist#643).
begin
  require "lutaml/json/adapter/yeptris_adapter"
  require "lutaml/yaml/adapter/yeptris_adapter"
rescue LoadError
  nil
end
module Lutaml
  module Json
    module Adapter
      class YeptrisAdapter
        class << self
          alias __fontist_original_native_ready? native_ready?

          def native_ready?
            return __fontist_original_native_ready? unless Fontist::RactorSupport.non_main_ractor?

            begin
              ::Yeptris::JSON.load('{"native_probe": 1}')
              true
            rescue StandardError
              false
            end
          end
          private :native_ready?
        end
      end
    end
  end

  module Yaml
    module Adapter
      class YeptrisAdapter
        class << self
          alias __fontist_original_native_ready? native_ready?

          def native_ready?
            return __fontist_original_native_ready? unless Fontist::RactorSupport.non_main_ractor?

            begin
              ::Yeptris::YAML.load("native_probe: 1")
              true
            rescue StandardError
              false
            end
          end
          private :native_ready?
        end
      end
    end
  end
end

# rubocop:enable Style/OneClassPerFile, Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/MethodLength, Layout/LineLength

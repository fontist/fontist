# frozen_string_literal: true

# BinData 3.0.1 in a non-main Ractor (fontist/fontist#643): BinData
# materializes its argument processors and accepted-parameter tables lazily
# into class instance variables (and reads a class variable in its hot
# path), which a non-main Ractor may neither write nor read unless
# shareable. The shims below make those caches shareable in the main Ractor,
# and resolve them without writing class state from a non-main Ractor.
#
# Required on demand (via Fontist::RactorSupport.apply_third_party_shims!)
# once BinData is loaded — fontistan is the gem that loads it. The shims
# mirror fontisan's RactorSupport (fontisan#453). The file reopens several
# BinData classes and mirrors upstream method bodies, so the structural
# metrics do not apply to it.
# rubocop:disable Style/OneClassPerFile, Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/MethodLength, Layout/LineLength
module BinData
  class BaseArgProcessor
    # Same sentinel BinData keeps in a class variable, which a non-main Ractor
    # may not read.
    EMPTY_PARAMS = {}.freeze
    private_constant :EMPTY_PARAMS

    # BinData's #separate_args without the @@empty_hash class variable.
    def separate_args(_obj_class, obj_args)
      args = obj_args.dup
      value = parameters = parent = nil
      if args.length > 1 && args.last.is_a?(BinData::Base)
        parent = args.pop
      end
      parameters = args.pop if args.length.positive? && args.last.is_a?(Hash)
      value = args.pop if args.length.positive?
      parameters ||= EMPTY_PARAMS
      [value, parameters, parent]
    end
  end

  class BasePrimitive
    alias __fontist_original_base_primitive_method_missing method_missing

    # BinData caches a delegated method on the object's class. In a worker
    # that class was created by the main Ractor, so class_eval raises
    # Ractor::IsolationError. Dispatch straight to the snapshot value there.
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

  class Base
    class << self
      # BinData's lazy arg_processor cache made Ractor-safe: processors are
      # shareable when materialized in the main Ractor, and a non-main Ractor
      # resolves a symbol/nil without writing the class instance variable.
      def arg_processor(name = nil)
        return super unless name.nil?

        if Fontist::RactorSupport.non_main_ractor?
          case @arg_processor
          when Symbol then BinData.const_get(@arg_processor).new
          when nil then superclass.arg_processor
          else @arg_processor
          end
        else
          return @arg_processor if @arg_processor.is_a?(BinData::BaseArgProcessor)

          @arg_processor =
            case @arg_processor
            when Symbol then Fontist::RactorSupport.shareable(BinData.const_get(@arg_processor).new)
            else Fontist::RactorSupport.shareable(superclass.arg_processor)
            end
        end
      end
    end
  end

  class SanitizedFields
    # A copy of this fields container whose array is independent; the field
    # objects are shared (and frozen when the snapshot is made shareable).
    def fontist_snapshot
      copy = self.class.allocate
      copy.fontist_copy(@namespace, @hints, raw_fields)
    end

    def fontist_copy(namespace, hints, fields)
      @namespace = namespace
      @hints = hints
      @fields = fields
      self
    end
  end

  class SanitizedPrototype
    # Frozen snapshots cannot memoize @factory; allocate the factory per
    # instantiation instead. The live (mutable) path keeps BinData's memo.
    def instantiate(value = nil, parent = nil)
      if frozen?
        # A prototype frozen after the main Ractor already parsed with it
        # carries a frozen @factory; never reuse it (BinData's Base#new
        # clones and assigns). Build a fresh unfrozen factory per thread.
        cache = (Thread.current[:__fontist_bindata_factories__] ||= {}.compare_by_identity)
        factory = (cache[self] ||= if defined?(@obj_class) && @obj_class
                                     @obj_class.new(@obj_params)
                                   else
                                     @factory.dup
                                   end)
        factory.new(value, parent)
      else
        @factory ||= @obj_class.new(@obj_params)
        @factory.new(value, parent)
      end
    end
  end

  module DSLMixin
    alias __fontist_original_method_missing method_missing

    # rubocop:disable-next Style/MissingRespondToMissing
    def method_missing(...)
      result = __fontist_original_method_missing(...)
      fontist_dsl_snapshot!
      result
    end

    # Refresh the shareable snapshot of this class's DSL state (main Ractor
    # only; class definitions run there, including under autoload).
    def fontist_dsl_snapshot!
      return if Fontist::RactorSupport.non_main_ractor?
      return unless @dsl_parser

      @dsl_shareable_snapshot =
        Fontist::RactorSupport.bindata_dsl_snapshot(@dsl_parser)
    end

    # Runtime accessors: the live parser in the main Ractor, the shareable
    # snapshot in a non-main Ractor (falling back to the superclass snapshot
    # for a class that defines no fields of its own).
    def dsl_params
      if Fontist::RactorSupport.non_main_ractor?
        snapshot = @dsl_shareable_snapshot
        return snapshot[:dsl_params] if snapshot
        return superclass.dsl_params if superclass.respond_to?(:dsl_params)
      end
      dsl_parser.dsl_params
    end

    def fields
      if Fontist::RactorSupport.non_main_ractor?
        snapshot = @dsl_shareable_snapshot
        return snapshot[:fields] if snapshot
        return superclass.fields if superclass.respond_to?(:fields)
      end
      dsl_parser.fields
    end
  end

  module AcceptedParametersPlugin
    # BinData's lazy accepted-parameters cache made Ractor-safe. The mutable
    # table is built in the main Ractor; a shareable snapshot is kept beside
    # it for non-main Ractors, refreshed after every class-definition DSL call.
    def accepted_parameters
      if Fontist::RactorSupport.non_main_ractor?
        return @accepted_parameters_shareable if @accepted_parameters_shareable
        if superclass.respond_to?(:accepted_parameters)
          return superclass.accepted_parameters
        end

        return Fontist::RactorSupport::EMPTY_ACCEPTED_PARAMETERS
      end

      @accepted_parameters ||= begin
        ancestor = superclass.respond_to?(:accepted_parameters) ? superclass.accepted_parameters : nil
        AcceptedParameters.new(ancestor)
      end
      @accepted_parameters_shareable ||= Fontist::RactorSupport.accepted_parameters_snapshot(@accepted_parameters)
      @accepted_parameters
    end

    # Class-definition mutators keep the shareable snapshot current.
    # Explicit defs (not define_method): a method defined from a Proc is not
    # callable from a non-main Ractor unless the Proc is shareable.
    def mandatory_parameters(*args)
      return accepted_parameters.mandatory if args.empty?

      result = accepted_parameters.mandatory(*args)
      refresh_shareable_accepted_parameters
      result
    end
    alias mandatory_parameter mandatory_parameters

    def optional_parameters(*args)
      return accepted_parameters.optional if args.empty?

      result = accepted_parameters.optional(*args)
      refresh_shareable_accepted_parameters
      result
    end
    alias optional_parameter optional_parameters

    def default_parameters(*args)
      return accepted_parameters.default if args.empty?

      result = accepted_parameters.default(*args)
      refresh_shareable_accepted_parameters
      result
    end
    alias default_parameter default_parameters

    def mutually_exclusive_parameters(*args)
      return accepted_parameters.mutually_exclusive if args.empty?

      result = accepted_parameters.mutually_exclusive(*args)
      refresh_shareable_accepted_parameters
      result
    end
    alias mutually_exclusive_parameter mutually_exclusive_parameters

    private

    def refresh_shareable_accepted_parameters
      return unless @accepted_parameters

      @accepted_parameters_shareable =
        Fontist::RactorSupport.accepted_parameters_snapshot(@accepted_parameters)
    end
  end
end

module Fontist
  module RactorSupport
    class << self
      # Snapshot every BinData class that already has a DSL parser (the core
      # classes are defined before fontist loads). Called from
      # apply_third_party_shims!.
      def seed_bindata_dsl_snapshots!
        ObjectSpace.each_object(Class) do |klass|
          next unless klass.singleton_class.include?(BinData::DSLMixin)

          klass.fontist_dsl_snapshot!
        end
      end

      # Define every integer class BinData would otherwise define lazily in
      # whichever Ractor first names it. Int.define_class takes a class
      # variable mutex and module_evals BinData, both main-Ractor-only.
      def seed_bindata_int_classes!
        return if Fontist::RactorSupport.non_main_ractor?

        (8..64).step(8) do |bits|
          ["Uint#{bits}be", "Uint#{bits}le", "Int#{bits}be", "Int#{bits}le"].each do |name|
            BinData.const_get(name)
          end
        end
      end
    end
  end
end

Fontist::RactorSupport.seed_bindata_dsl_snapshots!
Fontist::RactorSupport.seed_bindata_int_classes!

# rubocop:enable Style/OneClassPerFile, Metrics/AbcSize, Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity, Metrics/MethodLength, Layout/LineLength

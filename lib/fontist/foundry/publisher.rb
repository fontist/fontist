# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "digest"
require "fileutils"
require "tmpdir"

module Fontist
  module Foundry
    # Publishes a verified foundry package to a private distribution
    # repository. Only package files are staged (explicit paths); files that
    # belonged to the previous manifest and are no longer part of the package
    # are removed from the repository.
    class Publisher
      Result = Struct.new(:repository, :branch, :commit, :changed,
                          keyword_init: true)

      def initialize(package_dir, repo:, public_key:, branch: nil,
                     token_env: nil, token_user: "x-access-token",
                     message: nil)
        @package_dir = package_dir.to_s
        @repo = repo.to_s
        @public_key = public_key
        @branch = branch.to_s.empty? ? nil : branch.to_s
        @token_env = token_env
        @token_user = token_user.to_s
        @token_user = "x-access-token" if @token_user.empty?
        @message = message.to_s.empty? ? nil : message.to_s
      end

      def call
        Fontist::RactorSupport.assert_main_ractor!("Fontist foundry publish")
        if @repo.empty?
          raise Error, "Distribution repository URL is required."
        end

        verification = Verifier.new(@package_dir, public_key: @public_key)
          .call.verify!
        manifest = verification.manifest
        token, = Git.resolve_token(@token_env)

        Dir.mktmpdir("fontist-foundry-publish") do |tmp|
          checkout = File.join(tmp, "repo")
          Git.clone(@repo, checkout, token: token, token_user: @token_user)
          branch = target_branch(checkout)
          ensure_branch!(checkout, branch)
          new_files = package_files(manifest)
          old_paths = previous_manifest_paths(checkout)
          copy_package_files!(checkout, new_files)
          remove_stale_files(checkout, old_paths, new_files)
          Verifier.new(checkout, public_key: @public_key).call.verify!
          stage_changes(checkout, new_files)
          unless changes?(checkout)
            return Result.new(
              repository: @repo,
              branch: branch,
              commit: current_commit(checkout),
              changed: false,
            )
          end

          commit!(checkout, manifest)
          push!(checkout, branch, token)
          Result.new(
            repository: @repo,
            branch: branch,
            commit: current_commit(checkout),
            changed: true,
          )
        end
      end

      private

      def package_files(manifest)
        manifest.file_paths + [Manifest::MANIFEST_NAME,
                               Manifest::SIGNATURE_NAME,
                               Manifest::CHECKSUMS_NAME]
      end

      def copy_package_files!(checkout, files)
        files.each do |relative|
          source = Paths.resolve(@package_dir, relative)
          destination = Paths.resolve(checkout, relative)
          FileUtils.mkdir_p(File.dirname(destination))
          FileUtils.cp(source, destination)
        end
      end

      def remove_stale_files(checkout, old_paths, new_files)
        stale = old_paths - new_files
        stale.each do |relative|
          Paths.safe_relative!(relative)
          Git.run("rm", "--quiet", "--ignore-unmatch", "--", relative,
                  chdir: checkout)
        end
      end

      def previous_manifest_paths(checkout)
        path = File.join(checkout, Manifest::MANIFEST_NAME)
        return [] unless File.file?(path)

        previous = Manifest.from_yaml(File.read(path))
        previous.file_paths + [Manifest::MANIFEST_NAME,
                               Manifest::SIGNATURE_NAME,
                               Manifest::CHECKSUMS_NAME]
      rescue StandardError
        [Manifest::MANIFEST_NAME, Manifest::SIGNATURE_NAME,
         Manifest::CHECKSUMS_NAME]
      end

      def stage_changes(checkout, new_files)
        Git.run("add", "--", *new_files, chdir: checkout)
      end

      def changes?(checkout)
        out, = Git.run("status", "--porcelain", chdir: checkout)
        !out.strip.empty?
      end

      def target_branch(checkout)
        return @branch if @branch

        out, _, ok = Git.run("symbolic-ref", "--short", "HEAD",
                             chdir: checkout, allow_failure: true)
        branch = out.to_s.strip
        return branch if ok && !branch.empty?

        "main"
      end

      def ensure_branch!(checkout, branch)
        out, = Git.run("symbolic-ref", "--short", "HEAD",
                       chdir: checkout, allow_failure: true)
        return if out.to_s.strip == branch

        _, _, remote_exists = Git.run(
          "rev-parse", "--verify", "--quiet", "refs/remotes/origin/#{branch}",
          chdir: checkout, allow_failure: true
        )
        if remote_exists
          Git.run("checkout", "--quiet", "-B", branch, "origin/#{branch}",
                  chdir: checkout)
        else
          Git.run("checkout", "--quiet", "-B", branch, chdir: checkout)
        end
      end

      def commit!(checkout, manifest)
        message = @message ||
          "Publish #{manifest.name} #{manifest.version}"
        Git.run("commit", "--quiet", "-m", message, chdir: checkout)
      end

      def push!(checkout, branch, token)
        Git.run("push", "--quiet", "origin", "HEAD:#{branch}",
                chdir: checkout, token: token, token_user: @token_user)
      end

      def current_commit(checkout)
        out, = Git.run("rev-parse", "HEAD", chdir: checkout)
        out.to_s.strip
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity

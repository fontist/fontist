# The checks mirror the package/provenance on-disk formats and stay
# linear; structural metrics do not apply.
# rubocop:disable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity
require "open3"

module Fontist
  module Foundry
    # Thin git wrapper for private-repository delivery. Tokens are resolved
    # from the environment and passed to git as an ephemeral http.extraHeader
    # via GIT_CONFIG_COUNT/KEY/VALUE, so they never appear in command-line
    # arguments, remotes, saved git config or trust records.
    module Git
      module_function

      def run(*args, chdir: nil, token: nil, token_user: "x-access-token",
              allow_failure: false)
        env = config_env(token, token_user)
        options = {}
        options[:chdir] = chdir.to_s if chdir
        out, err, status = Open3.capture3(env, "git", *args, **options)
        return [out, err, status.success?] if allow_failure || status.success?

        message = err.to_s.strip
        if token && !token.to_s.empty?
          message = message.gsub(token.to_s, "[REDACTED]")
        end
        raise Error, "git #{args.first} failed: #{message}"
      end

      def clone(url, dest, token: nil, token_user: "x-access-token",
                branch: nil)
        args = ["clone", "--quiet"]
        args += ["--branch", branch.to_s] if branch
        args += ["--", url.to_s, dest.to_s]
        run(*args, token: token, token_user: token_user)
      end

      # Build the environment that makes git send the token as an HTTP
      # Authorization header for HTTPS remotes only during this process.
      def config_env(token, token_user)
        return {} if token.to_s.empty?

        count = ENV["GIT_CONFIG_COUNT"].to_i
        {
          "GIT_CONFIG_COUNT" => (count + 1).to_s,
          "GIT_CONFIG_KEY_#{count}" => "http.extraHeader",
          "GIT_CONFIG_VALUE_#{count}" =>
            "AUTHORIZATION: basic #{["#{token_user}:#{token}"].pack('m0')}",
        }
      end

      # Resolve a token from an explicit env var name, or the conventional
      # FONTIST_FOUNDRY_TOKEN / GITHUB_TOKEN variables. Returns
      # [token, env_var_name], or [nil, nil] when no token is configured.
      def resolve_token(token_env = nil)
        if token_env && !token_env.to_s.empty?
          token = ENV.fetch(token_env.to_s, nil)
          if token.to_s.empty?
            raise Error, "Token environment variable '#{token_env}' is not set."
          end

          return [token, token_env.to_s]
        end

        %w[FONTIST_FOUNDRY_TOKEN GITHUB_TOKEN].each do |name|
          token = ENV.fetch(name, nil)
          return [token, name] unless token.to_s.empty?
        end
        [nil, nil]
      end
    end
  end
end
# rubocop:enable Metrics/AbcSize, Metrics/BlockLength, Metrics/CyclomaticComplexity, Metrics/MethodLength, Metrics/ParameterLists, Metrics/PerceivedComplexity

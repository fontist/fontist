module Fontist
  module Foundry
    # GitHub Actions workflow template a foundry drops into its source
    # repository to build, verify and publish signed foundry packages to its
    # private distribution repository.
    module CliTemplate
      module_function

      def render
        <<~YAML
          name: Publish foundry package

          on:
            push:
              tags:
                - "v*"
            workflow_dispatch:

          permissions:
            contents: read

          jobs:
            publish:
              runs-on: ubuntu-latest
              steps:
                - uses: actions/checkout@v4

                - uses: ruby/setup-ruby@v1
                  with:
                    ruby-version: "3.4"

                - name: Install fontist
                  run: gem install fontist --no-document

                - name: Write signing key
                  env:
                    FOUNDRY_SIGNING_KEY: ${{ secrets.FOUNDRY_SIGNING_KEY }}
                  run: |
                    umask 077
                    printf '%s\\n' "$FOUNDRY_SIGNING_KEY" > "$RUNNER_TEMP/foundry-signing-key.pem"

                - name: Derive the public key for verification
                  run: |
                    openssl pkey -in "$RUNNER_TEMP/foundry-signing-key.pem" \\
                      -pubout -out "$RUNNER_TEMP/foundry-public-key.pem"

                - name: Build signed package
                  run: |
                    fontist foundry build . \\
                      --signing-key "$RUNNER_TEMP/foundry-signing-key.pem" \\
                      --output dist

                - name: Verify package
                  run: |
                    fontist foundry verify dist \\
                      --public-key "$RUNNER_TEMP/foundry-public-key.pem"

                - name: Publish to the private distribution repository
                  env:
                    FOUNDRY_PUBLISH_TOKEN: ${{ secrets.FOUNDRY_PUBLISH_TOKEN }}
                  run: |
                    git config --global user.name "github-actions[bot]"
                    git config --global user.email "41898282+github-actions[bot]@users.noreply.github.com"
                    fontist foundry publish dist \\
                      --repo "${{ vars.FOUNDRY_DIST_REPOSITORY }}" \\
                      --branch main \\
                      --public-key "$RUNNER_TEMP/foundry-public-key.pem" \\
                      --token-env FOUNDRY_PUBLISH_TOKEN
        YAML
      end
    end
  end
end

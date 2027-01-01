---
title: Release Provenance
---

# Release Provenance and Signing Policy

Every artifact published from the `fontist/fontist` repository carries
verifiable source and build provenance. This page documents what the release
workflows produce, how to verify it, and which platform-level signing steps
require owner-configured secrets.

## Published artifacts and provenance

| Artifact | Build workflow | Provenance / signature |
|----------|----------------|------------------------|
| Ruby gems (source and platform gems) | `.github/workflows/release.yml` | GitHub build provenance attestation (`actions/attest`, Sigstore), in-toto/SLSA v1 provenance JSON, `SHA256SUMS` + keyless Sigstore signature |
| Standalone executables and `.deb`/`.rpm` packages | `.github/workflows/tebako-pack.yml` | GitHub build provenance attestation (`actions/attest`, Sigstore), SLSA provenance bundle, `fontist-<version>-binaries.sha256sums` + keyless Sigstore signature, optional macOS Developer ID signing and notarization |

`fontist` does not publish npm packages or crates from this repository. Any
package added later must use the equivalent OIDC provenance mechanisms
(`npm publish --provenance`, crates.io trusted publishing, and
`actions/attest`) and follow this policy.

## Gems (release workflow)

The release workflow builds the source and platform gems, then before
publishing:

1. Generates `fontist-<version>.slsa-provenance.json` with
   `fontist provenance generate`. It is an in-toto Statement v1 with an SLSA
   v1 build provenance predicate recording the workflow file, git ref,
   repository, event, run id/attempt, release tag, and the resolved git
   commit (`resolvedDependencies`).
2. Attests every gem with `actions/attest@v4` (GitHub artifact attestations
   signed through Sigstore using GitHub OIDC). The generated Sigstore bundle
   is attached to the release as
   `fontist-<version>.sigstore-attestation.json` and stored in the
   repository's attestations API.
3. Writes `SHA256SUMS` over every gem and both provenance files.
4. Signs `SHA256SUMS` keylessly with `cosign sign-blob`, producing
   `SHA256SUMS.sigstore.json`.
5. Verifies all of the above before pushing the gems to RubyGems:
   `fontist provenance verify` for the SLSA statement and checksums,
   `gh attestation verify` for every gem, and `cosign verify-blob` for the
   checksum signature.
6. Uploads `SHA256SUMS`, `SHA256SUMS.sigstore.json`,
   `fontist-<version>.slsa-provenance.json` and
   `fontist-<version>.sigstore-attestation.json` to the GitHub release.

## Standalone binaries (tebako-pack workflow)

When the tebako-pack workflow publishes to a release tag, the publish job:

1. Attests the platform executables and Linux packages with
   `actions/attest@v4`; the Sigstore bundle is written to
   `fontist-<version>-binaries.slsa-provenance.json`.
2. Writes `fontist-<version>-binaries.sha256sums` over the executables,
   packages and provenance bundle and signs it keylessly with
   `cosign sign-blob`, producing
   `fontist-<version>-binaries.sha256sums.sigstore.json`.
3. Verifies the attestations (`gh attestation verify`), the checksum
   signature (`cosign verify-blob`), and the checksums (`sha256sum -c`).
4. Uploads the binaries, packages, checksums, signature and provenance bundle
   to the release.

### macOS Developer ID signing and notarization (owner-configured)

macOS executables are signed with a Developer ID Application certificate and
notarized when the repository owner configures these secrets:

| Secret | Purpose |
|--------|---------|
| `APPLE_DEVELOPER_ID_CERTIFICATE_P12` | base64-encoded Developer ID Application certificate (.p12) |
| `APPLE_DEVELOPER_ID_CERTIFICATE_PASSWORD` | password for the .p12 |
| `APPLE_DEVELOPER_ID_SIGNING_IDENTITY` | optional explicit signing identity; otherwise the first `Developer ID Application:` identity in the certificate is used |
| `APPLE_NOTARY_APPLE_ID` | Apple ID for `notarytool` |
| `APPLE_NOTARY_TEAM_ID` | Apple Developer team id |
| `APPLE_NOTARY_PASSWORD` | app-specific password for `notarytool` |

When the certificate secret is not configured, the workflow logs that macOS
signing/notarization was skipped and publishes the binary with its Sigstore
build provenance and checksums. No signature is ever fabricated: a platform
signature exists only when a real certificate was configured and applied.
macOS standalone binaries are not built on Windows; Windows distribution uses
the RubyGems platform gems, whose DLLs are covered by the gem attestations
and checksums. Linux binaries and `.deb`/`.rpm` packages are covered by the
GitHub attestation and keyless Sigstore checksum signature.

## Verifying a release

Install the GitHub CLI (`gh`) and `cosign` (or use
`fontist provenance verify` for the local integrity checks).

```sh
# GitHub build provenance attestation for a published gem
gh attestation verify fontist-3.0.66-x86_64-linux-gnu.gem --repo fontist/fontist

# Verify the checksum signature for gems (release.yml)
cosign verify-blob --bundle SHA256SUMS.sigstore.json \
  --certificate-identity https://github.com/fontist/fontist/.github/workflows/release.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  SHA256SUMS

# Verify the checksum signature for standalone binaries (tebako-pack.yml)
cosign verify-blob --bundle fontist-3.0.68-binaries.sha256sums.sigstore.json \
  --certificate-identity https://github.com/fontist/fontist/.github/workflows/tebako-pack.yml@refs/heads/main \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com \
  fontist-3.0.68-binaries.sha256sums

# Verify the SLSA statement subjects and checksums locally
fontist provenance verify fontist-3.0.66.slsa-provenance.json \
  --artifacts . --repository fontist/fontist --commit <release-commit>
fontist provenance verify SHA256SUMS --artifacts .

# Verify a release's Sigstore attestation bundle payload locally
# (signature verification itself is done by gh attestation verify/cosign)
fontist provenance verify fontist-3.0.66.sigstore-attestation.json \
  --artifacts .
```

`fontist provenance verify` accepts a plain SLSA statement JSON, a Sigstore
bundle whose DSSE payload holds the in-toto statement, or a
sha256sum-format checksum file, and checks that every recorded SHA-256 matches
the artifact files. `--commit` checks the statement's
`resolvedDependencies` git commit and `--repository` checks the recorded
source repository.

Choose the certificate identity matching the workflow that produced the
signature: `.github/workflows/release.yml@<ref>` for gems and
`.github/workflows/tebako-pack.yml@<ref>` for standalone binaries.

## Owner signing requirements

- The release workflows use GitHub OIDC (`id-token: write`) for Sigstore
  keyless signing and GitHub artifact attestations; no long-lived signing key
  is stored in the repository or in Actions secrets for this.
- OS-level macOS signing and notarization are opt-in through the secrets
  listed above. Configure them in the repository settings to enable them.
- Never commit private keys, tokens or notarization credentials to the
  repository. Secrets are passed only through GitHub Actions secrets.

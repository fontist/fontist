# fontist provenance

Generate and verify SLSA-style build provenance metadata for release
artifacts.

See the [Release Provenance guide](/guide/provenance) for the signing policy
and verification workflow.

## provenance generate

```sh
fontist provenance generate ARTIFACT... --output FILE \
  --repository OWNER/REPO --revision SHA \
  [--ref REF] [--workflow FILE] [--event NAME] \
  [--run-id ID] [--run-attempt N] [--release-tag TAG]
```

Writes an in-toto Statement v1 JSON file with the SLSA v1 build provenance
predicate. Each artifact is recorded with its SHA-256 digest; the source
commit is recorded in `resolvedDependencies`.

`--repository` and `--revision` fall back to `GITHUB_REPOSITORY` and
`GITHUB_SHA`; `--ref`, `--event`, `--run-id` and `--run-attempt` fall back to
the corresponding `GITHUB_*` environment variables when not passed.

## provenance verify

```sh
fontist provenance verify RECORD --artifacts DIR [--commit SHA] [--repository OWNER/REPO]
```

`RECORD` may be:

- a plain SLSA statement JSON file;
- a Sigstore bundle whose DSSE payload is an in-toto statement (for example
  the attestation bundle attached to a release); or
- a `SHA256SUMS` checksum file.

Verification checks that every recorded SHA-256 matches the file in
`--artifacts` (resolving basenames for subject names that carry a path
prefix). `--commit` checks the recorded git commit in
`resolvedDependencies`; `--repository` checks the recorded source repository.
Signature verification of Sigstore bundles is performed by
`gh attestation verify` / `cosign verify-blob`.

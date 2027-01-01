---
title: Foundry Packages
---

# Foundry Packages

A foundry package is a signed, checksummed bundle of fontist formulas,
license terms and attribution that a type foundry delivers to customers
through a private repository.

`fontist foundry` builds the package, signs its manifest, publishes it to a
private git repository, and lets customers verify and install it with a
pinned public key. It also produces an audit report of the delivered
licenses, attribution and installed files.

The complete worked example lives in
[`examples/foundry_sample`](https://github.com/fontist/fontist/tree/main/examples/foundry_sample).

## Source layout

A foundry source repository contains:

```
foundry.yaml
formulas/acme_display.yml
formulas/acme_text.yml
terms/acme-display-license.txt
terms/acme-text-license.txt
```

`foundry.yaml` lists the licensed formulas, their license-terms files and
attribution notices:

```yaml
schema_version: 1
name: acme-foundry
title: Acme Type Foundry
description: Sample licensed font package
version: 1.0.0
homepage: https://example.com/acme-type
contact: licensing@example.com
license_terms: terms/acme-license.txt   # optional default for formulas
formulas:
  - key: acme_display
    file: formulas/acme_display.yml
    license_terms: terms/acme-display-license.txt
    attribution: "Copyright (c) 2026 Acme Type Foundry. All rights reserved."
  - key: acme_text
    file: formulas/acme_text.yml
```

Each formula is a normal fontist v5 formula. Formula URLs that download
from a private host can carry an `Authorization` header referencing an
environment variable (`${NAME}`); the token is expanded at download time and
never committed to the formula:

```yaml
resources:
  acme-display.zip:
    urls:
      - url: https://downloads.example.com/acme/acme-display-1.0.0.zip
        headers:
          Authorization: Bearer ${FONTIST_FOUNDRY_TOKEN}
```

A proprietary formula (one with `requires_license_agreement`) must have a
license-terms file; `fontist foundry build` refuses to package it otherwise.
Every `formulas/*.yml` in the source directory must be declared in
`foundry.yaml`.

## Signing keys

Generate a key pair once and keep the private key in your secret store:

```sh
fontist foundry keygen --output keys
```

This writes `foundry-signing-key.pem` (mode 0600; never commit it) and
`foundry-public-key.pem`. Supported algorithms are `ed25519` (default),
`rsa-sha256` and `ecdsa-sha256`. The key id is the SHA-256 fingerprint of the
public key (`sha256:...`).

Distribute the public key to customers out of band. Customers pin it when
they install the foundry package; a package signed by any other key is
rejected.

## Building a package

```sh
fontist foundry build . \
  --signing-key keys/foundry-signing-key.pem \
  --output dist
```

The output directory must be absent or empty. The package contains:

```
manifest.yaml          # package metadata, formulas, file checksums (signed)
manifest.yaml.sig      # detached signature over the exact manifest.yaml bytes
SHA256SUMS             # sha256sum format over every package file + manifest + signature
ATTRIBUTION.md         # human-readable attribution notices
attribution.yaml       # machine-readable attribution entries
formulas/<key>.yml     # the licensed fontist formulas
licenses/<key>.txt     # the delivered license terms
```

Every file is recorded in `manifest.yaml` with its SHA-256, size and role
(`formula`, `license_terms`, `attribution`). `manifest.yaml.sig` is a JSON
envelope carrying the algorithm, key id and base64 signature.

## Verifying a package

```sh
fontist foundry verify dist --public-key keys/foundry-public-key.pem
```

Verification checks:

- the detached signature over the manifest bytes with the pinned public key;
- every recorded file's SHA-256 and size;
- `SHA256SUMS` against all package files, including the manifest and signature;
- formula files parse and match the manifest metadata;
- proprietary formulas deliver their license terms file;
- attribution files are present;
- no unexpected files or symlinks are in the package directory.

Any failure exits non-zero with the specific errors. This is the same check
`fontist foundry setup`, `publish` and `update` perform before trusting a
package.

## Publishing to a private distribution repository

```sh
fontist foundry publish dist \
  --repo https://github.com/acme/fonts-private.git \
  --branch main \
  --public-key keys/foundry-public-key.pem \
  --token-env FOUNDRY_PUBLISH_TOKEN
```

`fontist foundry publish` verifies the package first, clones the private
distribution repository into a temporary directory, copies the package files,
removes files that belonged to the previous manifest and are gone from the
new one, verifies the resulting tree, commits with explicit paths and pushes.

The token is read from the named environment variable (falling back to
`FONTIST_FOUNDRY_TOKEN`, then `GITHUB_TOKEN`). It is passed to git as an
ephemeral `http.extraHeader`, so it never appears in command arguments,
remotes, git config or trust records. The commit uses your configured git
identity; in CI configure a real identity (the CI template uses the
platform `github-actions[bot]` identity).

The distribution repository must contain only package files (plus its
`.git` directory). A repository with unrelated files fails verification
before anything is pushed.

### CI template

Generate a GitHub Actions workflow for the foundry source repository:

```sh
fontist foundry ci-template > .github/workflows/foundry-publish.yml
# or: fontist foundry ci-template --output .github/workflows/foundry-publish.yml
```

Configure in the foundry repository:

| Name | Kind | Value |
|------|------|-------|
| `FOUNDRY_SIGNING_KEY` | secret | PEM contents of the private signing key |
| `FOUNDRY_PUBLISH_TOKEN` | secret | Token with write access to the distribution repository |
| `FOUNDRY_DIST_REPOSITORY` | variable | URL of the private distribution repository |

The workflow builds the package, derives the public key from the signing
key with `openssl pkey -pubout`, verifies the built package, and publishes it
to the distribution repository with `--token-env FOUNDRY_PUBLISH_TOKEN`.

## Customer install and authentication

```sh
export FONTIST_FOUNDRY_TOKEN=...   # token with read access to the private repo
fontist foundry setup acme https://github.com/acme/fonts-private.git \
  --public-key acme-public-key.pem \
  --token-env FONTIST_FOUNDRY_TOKEN
```

`fontist foundry setup`:

1. clones the private repository (authenticated with the token from the
   environment variable, if one is set);
2. verifies the package against the pinned public key;
3. registers the formulas in the fontist index;
4. writes a trust record to `~/.fontist/foundry/<name>.yaml` with the pinned
   public key, key id, fingerprint, manifest SHA-256, version, formula keys,
   license-terms paths and the token environment variable **name** (never the
   token value).

After setup, the formulas resolve like any other fontist formula:

```sh
fontist install "Acme Display" --accept-all-licenses
```

Private font files whose formula URLs reference `${FONTIST_FOUNDRY_TOKEN}`
in a request header are downloaded with the token expanded from the
environment. Export the same variable for install commands.

If a token was not used, git falls back to its normal credential
configuration (SSH keys, credential helper, local paths). For HTTPS private
repositories the token is sent as a basic-auth header for the git process
only.

### Updating and removing

```sh
fontist foundry update acme
fontist foundry remove acme
```

`update` clones the repository into a temporary directory, verifies the new
package with the pinned public key, swaps the repository atomically and
updates the trust record only after successful verification. `remove` removes
the registered foundry package and its trust record and rebuilds the index.

## Customer audit output

```sh
fontist foundry audit            # all registered foundries, human-readable
fontist foundry audit acme --format json --output audit.json
```

The audit report records, per foundry:

- name, URL, version, repository and manifest paths;
- signature verification, checksum verification and whether the manifest
  still matches the trust record;
- the pinned key id and public-key fingerprint;
- every package file with role, size, SHA-256 and verification status;
- every formula with license type, SPDX identifier, license URL, copyright,
  attribution text, license-terms path and whether the terms file was
  delivered and verified;
- installed font files per formula under the fontist fonts directory;
- errors for any failure.

The command exits non-zero when any foundry fails verification (after
printing/writing the report).

## Ruby API

```ruby
Fontist::Foundry.build("source", output_dir: "dist",
                                   signing_key: "foundry-signing-key.pem")
Fontist::Foundry.verify("dist", public_key: "foundry-public-key.pem")
Fontist::Foundry::Installer.new.setup("acme", "https://github.com/acme/fonts-private.git",
                                      public_key: "acme-public-key.pem")
Fontist::Foundry::Auditor.new.call("acme")
```

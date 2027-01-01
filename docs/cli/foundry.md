# fontist foundry

Build, sign, verify, publish and audit foundry font packages for private
repository licensing delivery.

## Subcommands

| Command | Description |
|---------|-------------|
| [`fontist foundry keygen`](#foundry-keygen) | Generate a signing key pair |
| [`fontist foundry build`](#foundry-build) | Build a signed, checksummed package |
| [`fontist foundry verify`](#foundry-verify) | Verify a package |
| [`fontist foundry publish`](#foundry-publish) | Publish to a private distribution repository |
| [`fontist foundry ci-template`](#foundry-ci-template) | Print a GitHub Actions publish workflow |
| [`fontist foundry setup`](#foundry-setup) | Install and verify a foundry package |
| [`fontist foundry update`](#foundry-update) | Update a registered foundry |
| [`fontist foundry remove`](#foundry-remove) | Remove a registered foundry |
| [`fontist foundry audit`](#foundry-audit) | Audit foundries and report licenses/attribution |

See the [Foundry Packages guide](/guide/foundry) for the full workflow and a
sample package.

---

## foundry keygen

Generate `foundry-signing-key.pem` (mode 0600) and
`foundry-public-key.pem`. Refuses to overwrite existing key files.

```sh
fontist foundry keygen [--algorithm ed25519|rsa-sha256|ecdsa-sha256] [--output keys]
```

| Option | Default | Description |
|--------|---------|-------------|
| `--algorithm` | `ed25519` | Signing algorithm |
| `--output` | `keys` | Directory for the key files |

---

## foundry build

```sh
fontist foundry build [SOURCE] --signing-key PATH [--output dist] [--key-id ID]
```

| Option | Default | Description |
|--------|---------|-------------|
| `--signing-key` | — | Private signing key PEM (required) |
| `--output` | `dist` | Output package directory (must be absent or empty) |
| `--key-id` | public key fingerprint | Key id recorded in the manifest |

Builds a signed `manifest.yaml`, `manifest.yaml.sig`, `SHA256SUMS`,
`ATTRIBUTION.md`, `attribution.yaml`, `formulas/<key>.yml` and
`licenses/<key>.txt`.

---

## foundry verify

```sh
fontist foundry verify PACKAGE_DIR --public-key PATH
```

Verifies the manifest signature with the pinned public key, every file
checksum, `SHA256SUMS`, formula metadata, license-terms delivery, attribution
files, and that no unexpected files or symlinks are present.

| Option | Description |
|--------|-------------|
| `--public-key` | Public key file or PEM content (default: `FONTIST_FOUNDRY_PUBLIC_KEY`) |

---

## foundry publish

```sh
fontist foundry publish PACKAGE_DIR --repo URL --public-key PATH \
  [--branch main] [--token-env VAR] [--token-user x-access-token] [--message MSG]
```

Verifies the package, then copies it into the distribution repository,
removes files dropped from the previous manifest, commits with explicit
paths and pushes. Tokens come from `--token-env`, `FONTIST_FOUNDRY_TOKEN` or
`GITHUB_TOKEN` and are passed to git through a process-local
`http.extraHeader`.

---

## foundry ci-template

```sh
fontist foundry ci-template [--output PATH] [--force]
```

Prints a GitHub Actions workflow that builds, verifies and publishes the
foundry package, or writes it to `--output`. Uses repository secrets
`FOUNDRY_SIGNING_KEY` and `FOUNDRY_PUBLISH_TOKEN` and variable
`FOUNDRY_DIST_REPOSITORY`.

---

## foundry setup

```sh
fontist foundry setup NAME URL --public-key PATH [--token-env VAR] [--token-user x-access-token]
```

Clones the private foundry repository, verifies it against the pinned public
key, registers its formulas and writes a trust record to
`~/.fontist/foundry/NAME.yaml`.

---

## foundry update

```sh
fontist foundry update NAME [--token-env VAR]
```

Clones the latest package, verifies it with the pinned public key, replaces
the registered repository only after successful verification, and updates the
trust record and formula index.

---

## foundry remove

```sh
fontist foundry remove NAME
```

Removes the registered foundry package, its trust record and rebuilds the
index.

---

## foundry audit

```sh
fontist foundry audit [NAME] [--format text|json] [--output PATH]
```

Reports verification status, manifest and key identifiers, files, license
terms delivery, attribution and installed files for one or all registered
foundries. Exits non-zero if any foundry fails verification.

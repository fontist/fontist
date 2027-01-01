# Sample Foundry Package

This directory is a complete sample of the foundry private-repository
licensing workflow:

- `foundry.yaml` — foundry metadata (name, version, formula list, terms,
  attribution)
- `formulas/` — fontist v5 formulas for the licensed fonts; the download
  request headers reference `${FONTIST_FOUNDRY_TOKEN}` so the token is never
  committed
- `terms/` — license terms delivered for each formula
- `public_key.pem` — the public key for the built sample package (this is a
  demo key; the private key was discarded and is not in this repository)
- `dist/` — a real signed and checksummed package built from this source with
  the demo key

## Verify the sample package

```sh
fontist foundry verify examples/foundry_sample/dist \
  --public-key examples/foundry_sample/public_key.pem
```

This checks the Ed25519 manifest signature, all file checksums,
`SHA256SUMS`, formula metadata, delivered license terms
(`licenses/acme_display.txt`, `licenses/acme_text.txt`), attribution
(`ATTRIBUTION.md`, `attribution.yaml`) and the absence of unexpected files.

## Rebuild it with your own key

```sh
fontist foundry keygen --output /tmp/acme-keys
fontist foundry build examples/foundry_sample \
  --signing-key /tmp/acme-keys/foundry-signing-key.pem \
  --output /tmp/acme-dist
fontist foundry verify /tmp/acme-dist \
  --public-key /tmp/acme-keys/foundry-public-key.pem
```

`build` refuses to overwrite a non-empty output directory.

## Publish and install (private distribution)

Publish the built package to a private git repository:

```sh
git init --bare /tmp/acme-dist.git  # or use your private GitHub repository
FOUNDRY_PUBLISH_TOKEN=... fontist foundry publish /tmp/acme-dist \
  --repo /tmp/acme-dist.git \
  --public-key /tmp/acme-keys/foundry-public-key.pem \
  --branch main
```

Customer install and audit:

```sh
export FONTIST_FOUNDRY_TOKEN=...   # read token for the private repository
fontist foundry setup acme /tmp/acme-dist.git \
  --public-key /tmp/acme-keys/foundry-public-key.pem \
  --token-env FONTIST_FOUNDRY_TOKEN
fontist foundry audit acme --format json --output audit.json
fontist foundry update acme
```

Generate the GitHub Actions publish workflow for a foundry source repository:

```sh
fontist foundry ci-template --output .github/workflows/foundry-publish.yml
```

The sample package is tested in `spec/fontist/foundry_spec.rb`.

# Xila package - build and sign Xila application packages in GitHub Actions

[![Test](https://github.com/xila-project/package-action/actions/workflows/test.yml/badge.svg)](https://github.com/xila-project/package-action/actions/workflows/test.yml)

Build, sign and verify a Xila application package (`.xpk`) from your own repository in one step.
The action contains **no packaging logic**: it downloads a pinned release of
[`xila-package`](https://github.com/xila-project/package_manager), verifies its SHA-256 (failing
closed on any difference), and runs it with your inputs. Packaging, signing and verification stay
in `package_manager`.

```yaml
- uses: actions/checkout@v7
- run: cargo build --release --target wasm32-wasip1
- id: package
  uses: xila-project/package-action@v1
  with:
    manifest: xila-package.json
    executable: target/wasm32-wasip1/release/hello.wasm
    executable-path: executables/hello.wasm
    signing-key: ${{ secrets.XILA_SIGNING_KEY }}
- uses: actions/upload-artifact@v7
  with:
    name: package
    path: ${{ steps.package.outputs.package-path }}
```

## Setup

1. Generate a key pair for the package once, locally, with the hybrid suite:
   `xila-package key generate seed.key public.key --suite ed25519+slh-dsa-sha2-128s`.
   Without `--suite` the command makes an `ed25519` key. Both files are tagged: the first byte
   names the suite. The seed file is private. The public key file is 65 bytes for the hybrid suite
   (one suite byte, then the 32-byte Ed25519 key and the 32-byte SLH-DSA key).
   Give the key to [xila-project/registry](https://github.com/xila-project/registry) when you
   publish the package (see the submission text below). Devices trust the repository key of the registry, never your package
   key directly. Use one key pair for each package identifier.
2. Store the seed, base64 encoded (`base64 --wrap 0 seed.key`), as the repository secret
   `XILA_SIGNING_KEY`. The decoded secret is the tagged seed file. Keep the seed out of the
   repository.
3. Write a developer manifest (`xila-package bundle init` creates one).

The seed names its suite, so the action has no suite input. It signs with the suite of the seed.
A registry that requires the hybrid suite for package keys refuses a package that an `ed25519`
seed signed.

## Inputs

Give either `input-directory`, or `manifest` with `executable` and `executable-path`.

| Input | Default | |
| --- | --- | --- |
| `input-directory` | | Directory holding `xila-package.json` and every payload file |
| `manifest` | | Developer manifest to package |
| `executable` | | Built executable (such as a `.wasm` file) to ship |
| `executable-path` | | Bundle-relative path of the executable, such as `executables/hello.wasm` |
| `xila-version` | | Minimum Xila version (`major.minor`) the manifest must declare; the job fails otherwise |
| `signing-key` | | Base64 of the tagged seed file, from a secret; the seed selects the suite. Without it the package is unsigned |
| `output-directory` | `xila-package` | Where the package, public key and registry entry are written |
| `xila-package-version` | `0.6.0` | Release of `xila-package` to download (tag `xila-package-builder-vX.Y.Z`). Use 0.6.0 or later: earlier releases do not read tagged files |
| `registry-entry-url` | | HTTPS address the package will be downloaded from; writes the registry entry JSON and checks it against the package |

The signing key is written to a `0600` file in a private temporary directory, never logged, and
deleted when the action ends, even on failure.

**Breaking changes with `xila-package` 0.6.** The `registry-publisher` input is removed: a
registry entry no longer names a developer key. A seed in the old raw 32-byte format is refused.
Generate a tagged key pair and store its seed again.

## Outputs

| Output | |
| --- | --- |
| `package-path` | Path of the `.xpk` package (`<name>-<version>-<target>.xpk`) |
| `package-sha256` | SHA-256 of the package |
| `public-key-path` | Suite-tagged public key file matching `signing-key` (empty when unsigned) |
| `registry-entry-path` | Registry entry JSON (empty without `registry-entry-url`) |
| `xila-package-path` | Absolute path of the `xila-package` executable the action installed and checked, for later steps (verifying the package, building a registry entry) |

Later steps can reuse the installed executable instead of downloading it again:

```yaml
- run: '"$XILA_PACKAGE" verify "$PACKAGE" public.key'
  env:
    XILA_PACKAGE: ${{ steps.package.outputs.xila-package-path }}
    PACKAGE: ${{ steps.package.outputs.package-path }}
```

The submission form of the registry takes the package key as `<suite>:<base64 payload>`, as a
registry entry writes it. Print it from the `.pub` file that the action writes next to the package, for a hybrid key:

```sh
printf 'ed25519+slh-dsa-sha2-128s:%s\n' "$(tail -c +2 <name>-<version>-<target>.xpk.pub | base64 -w0)"
```

## Examples

Publish a signed package to a release, with its registry entry:

```yaml
on:
  push:
    tags: ["v*"]

jobs:
  package:
    runs-on: ubuntu-24.04
    permissions:
      contents: write
    steps:
      - uses: actions/checkout@v7
        with:
          persist-credentials: false
      - run: cargo build --release --target wasm32-wasip1
      - id: package
        uses: xila-project/package-action@v1
        with:
          manifest: xila-package.json
          executable: target/wasm32-wasip1/release/hello.wasm
          executable-path: executables/hello.wasm
          signing-key: ${{ secrets.XILA_SIGNING_KEY }}
          registry-entry-url: https://github.com/${{ github.repository }}/releases/download/${{ github.ref_name }}/hello-${{ github.ref_name }}-wasm32-wasip1.xpk
      - run: gh release upload "$GITHUB_REF_NAME" "$PACKAGE" "$PUBLIC_KEY" "$ENTRY"
        env:
          GH_TOKEN: ${{ github.token }}
          PACKAGE: ${{ steps.package.outputs.package-path }}
          PUBLIC_KEY: ${{ steps.package.outputs.public-key-path }}
          ENTRY: ${{ steps.package.outputs.registry-entry-path }}
```

Build from a prepared directory instead:

```yaml
- uses: xila-project/package-action@v1
  with:
    input-directory: package-source
    signing-key: ${{ secrets.XILA_SIGNING_KEY }}
```

## Trust

The `xila-package` archive is checked against the release's `.sha256` asset and, for versions
listed in [`checksums.txt`](checksums.txt), against the digest pinned by this action. Raising
`xila-package-version` to a release without a line there still verifies the release's own digest
and prints a warning. Runners supported: Linux (x64, arm64), macOS (arm64) and Windows (x64); the
tests run on the first three.

Reference the action by a release tag, or by full commit SHA to pin it.

## Development

`tests/run.sh` tests the download and checksum script against a local release directory. CI also
lints the scripts and workflows, then packages a tiny Wasm fixture with throwaway keys generated
in the job (the hybrid suite on every runner, `ed25519` on one) and verifies the result with
`xila-package`. No private key is ever committed.

Releases are tagged `vX.Y.Z`; the release workflow moves the major tag `vX` to the latest of its
series.

## License

[Apache-2.0](LICENSE).

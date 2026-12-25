# Xila package - build and sign Xila application packages in GitHub Actions

[![Test](https://github.com/xila-project/package-action/actions/workflows/test.yml/badge.svg)](https://github.com/xila-project/package-action/actions/workflows/test.yml)

Build, sign and verify a Xila application package (`.xpk`) from your own repository in one step.
The action contains **no packaging logic**: it downloads a pinned release of
[`xila-package`](https://github.com/xila-project/package_manager), verifies its SHA-256 (failing
closed on any difference), and runs it with your inputs. Packaging, signing and verification stay
in `package_manager`.

The packages follow the current formats of Xila: developer manifest format 3, tagged keys, and
registry entry format 5. The official registry accepts them when the key has the hybrid suite.

## Setup

1. Copy the project in [`examples/hello`](examples/hello), or add its files `xila-package.json` and
   [`.github/workflows/release.yml`](examples/hello/.github/workflows/release.yml) to your project.
2. In `xila-package.json`, replace `example-account` and set your version and `metadata`. For the official
   registry, use `io.github.<account>.<package>` with your GitHub account. `metadata.source` must
   name your repository.
3. Install `xila-package` from the
   [releases of package_manager](https://github.com/xila-project/package_manager/releases).
   Generate one key pair for each package identifier, on your computer and outside the repository:

   ```sh
   xila-package key generate package.seed package.pub --suite ed25519+slh-dsa-sha2-128s
   base64 < package.seed | tr -d '\n'
   ```

   Always give `--suite`. Without it, the command makes an `ed25519` key, and the official registry
   refuses a package that this key signed.
4. Store the base64 text as the secret `XILA_SIGNING_KEY` of your repository. The seed file is
   private. Keep a copy of it offline: each later version of the package needs the same key, until you
   [change the package key](#change-the-package-key).

The seed names its suite, so the action has no suite input. It refuses a seed without a suite tag.

## Change the package key

A rotation record names the old and the new public key. The old seed signs it. The rotation
record lets installed devices accept the new key. You make the record on your computer. The action
reads the record to write the registry entry.

The `rotation-record` input needs version 1.1.0 of the action or later. An earlier version ignores
it and writes generation 1.

You need the old seed file. Without it, you cannot sign a rotation record, and a device cannot
upgrade an existing installation to the new key. In that case, open an issue in the
[registry](https://github.com/xila-project/registry/issues).

The first key of a package is generation 1. Each rotation adds 1, up to 33. The commands below
change `io.github.example-account.hello` from generation 1 to generation 2 in version 1.1.0.

1. Generate the new key pair outside the repository. A package with a hybrid key cannot go back
   to an `ed25519` key.

   ```sh
   xila-package key generate next.seed next.pub --suite ed25519+slh-dsa-sha2-128s
   ```

2. Sign the rotation record with the old seed, here `package.seed`. The command writes `2.json`
   and its signature `2.json.sig`.

   ```sh
   xila-package registry rotate io.github.example-account.hello 2 package.seed next.pub 2.json
   ```

3. Replace the secret `XILA_SIGNING_KEY` with the base64 text of the new seed:

   ```sh
   base64 < next.seed | tr -d '\n'
   ```

4. Commit `2.json` to your repository. The record is public. Give its path to the action:

   ```yaml
   rotation-record: 2.json
   ```

5. Set the new version in `xila-package.json` and release it as usual. The registry entry of the
   release names generation 2. The action fails when the record is for another package, or when the
   seed is not the one of the new key. It does not check the signature of the record. The registry
   does.
6. Open a pull request in the [registry](https://github.com/xila-project/registry) with these
   files. A maintainer reviews each key change. The submission form does not accept it.

   - `rotations/io/github/example-account/hello/2.json`
   - `rotations/io/github/example-account/hello/2.json.sig`
   - `packages/io/github/example-account/hello/1.1.0.json`, the registry entry file of the release

Before you open the pull request, you can check the chain. Put the two rotation files in your
clone of the registry, then run the check with the last entry of the old key and the new entry:

```sh
xila-package registry check-rotation ./registry 1.0.0.json 1.1.0.json
```

Keep the new seed offline and private. Keep `rotation-record` in your workflow for each later
version, and change it to the newest record after each rotation. Without it, the registry entry file
of the release names generation 1, and the registry refuses that file. After the registry accepts the
rotation record, use the submission form for later versions. The registry workflow reads the record
and writes the correct generation.

A device that installs from a registry gets the rotation record from there. A device that
installed the package from a file with `--public-key` needs the new public key and the record.
Put `2.json.sig` beside `2.json`, then run:

```sh
sudo package upgrade <package>.xpk --public-key next.pub --rotation 2.json
```

The [registry trust chain](https://github.com/xila-project/package_manager/blob/main/documentation/registry-trust.md#later-publications-and-rotation)
describes the rules.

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
| `xila-package-version` | `0.11.0` | Release of `xila-package` to download (tag `xila-package-builder-vX.Y.Z`). Use 0.6.0 or later: earlier releases do not read tagged files |
| `registry-entry-url` | | HTTPS address the package will be downloaded from; writes the registry entry JSON and checks it against the package |
| `rotation-record` | | Newest rotation record after a [key rotation](#change-the-package-key); gives the key generation of the registry entry |

The signing key is written to a `0600` file in a private temporary directory, never logged, and
deleted when the action ends, even on failure.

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

## Example

[`examples/hello`](examples/hello) is a complete project. When you push the tag `v1.0.0`, its
workflow builds the application, signs the package and creates a GitHub release:

```yaml
name: Release package

# Push the tag vX.Y.Z of the version in xila-package.json to build, sign and release the package.
on:
  push:
    tags: ["v*"]

permissions:
  contents: read

jobs:
  package:
    runs-on: ubuntu-24.04
    timeout-minutes: 15
    permissions:
      contents: write
    steps:
      - uses: actions/checkout@v7
        with:
          persist-credentials: false
      - name: Read the file name of the package
        id: manifest
        run: |
          test "$GITHUB_REF_NAME" = "v$(jq -er .version xila-package.json)"
          jq -er '"file=\(.name)-\(.version)-\(.target).xpk"' xila-package.json >> "$GITHUB_OUTPUT"
      - name: Build the application
        run: |
          rustup target add wasm32-wasip1
          cargo build --locked --release --target wasm32-wasip1
      - name: Package and sign
        id: package
        uses: xila-project/package-action@v1
        with:
          manifest: xila-package.json
          executable: target/wasm32-wasip1/release/hello.wasm
          executable-path: executables/hello.wasm
          signing-key: ${{ secrets.XILA_SIGNING_KEY }}
          registry-entry-url: https://github.com/${{ github.repository }}/releases/download/${{ github.ref_name }}/${{ steps.manifest.outputs.file }}
      - name: Create the release
        run: gh release create "$GITHUB_REF_NAME" --verify-tag --generate-notes "$PACKAGE" "$PUBLIC_KEY" "$ENTRY"
        env:
          GH_REPO: ${{ github.repository }}
          GH_TOKEN: ${{ github.token }}
          PACKAGE: ${{ steps.package.outputs.package-path }}
          PUBLIC_KEY: ${{ steps.package.outputs.public-key-path }}
          ENTRY: ${{ steps.package.outputs.registry-entry-path }}
      - name: Print the values for the registry form
        run: |
          jq -er '"Archive URL: \(.archive.url)", "Archive SHA-256: \(.archive.sha256)", "Package public key: \(.package_key.public_key)"' "$ENTRY" | tee -a "$GITHUB_STEP_SUMMARY"
        env:
          ENTRY: ${{ steps.package.outputs.registry-entry-path }}
```

The last step prints the archive URL, the archive SHA-256 and the package public key. Give these
values to the [submission form of the registry](https://github.com/xila-project/registry/issues/new?template=submit-package.yml).
A maintainer reviews the first version of each package. A web page cannot download an archive from
a GitHub release, but a device can.

With `manifest` and `executable`, the package holds only the executable. To add shortcuts, resources
or data files, prepare a directory with `xila-package.json` and these files, and use
`input-directory`:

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

Use the tag `v1` to follow the compatible releases of this action. Use a tag `v1.Y.Z` or a full
commit SHA to pin one release. The job gives your signing key to the action, so a full commit SHA is
the safest reference.

## Development

`tests/run.sh` tests the download and checksum script against a local release directory. CI also
lints the scripts and workflows, then packages a small Wasm fixture with throwaway keys that the job
generates (the hybrid suite on every runner, `ed25519` on one). `tests/registry.sh` gives the registry
entry to a new registry with the package policy of the official one: it accepts the hybrid key and
refuses the `ed25519` key. Another job builds and packages `examples/hello`. No private key is ever
committed.

To use a new default release of `xila-package`, change `xila-package-version` in `action.yml`, the
version in `.github/workflows/test.yml` and in this file, and the digests in `checksums.txt`.

Releases are tagged `vX.Y.Z`; the release workflow moves the major tag `vX` to the latest of its
series.

## License

[Apache-2.0](LICENSE).

# manymatrix

Rust core library for Matrix clients, with a Dart/Flutter plugin and a CLI.

## Goals

- **Rust core**, Matrix Client-Server API, E2EE, sync, storage, rooms.
- **Flutter plugin**, Dart bindings via cbindgen + ffigen + cargokit.
- **CLI**, terminal client for testing and debugging.

## Layout

```
crates/
  core/, matrix client library
  cli/, CLI binary
  ffi/, C API (cbindgen)
  web/, wasm-bindgen dispatcher for browser builds
flutter_plugin/, Dart/Flutter plugin and its example app
apps/
  ManyMatrix/, the ManyMatrix client app
  ManyMatrix.com/, the project website
testing/, separate Cargo workspace for E2E harnesses, web E2E and in-tree Tuwunel
  vendor/, test-server patches scoped to testing/Cargo.toml
scripts/, compatibility, release, and web build wrappers
```

## Testing

- `scripts/testing-cargo.sh test --locked -p test-harness` runs the default embedded Tuwunel tier without Docker.
- `scripts/testing-cargo.sh test --locked -p test-harness --features docker-tests` re-enables the Docker tiers (Synapse, Tuwunel, Continuwuity, and Dendrite).
- `scripts/testing-cargo.sh test --locked -p test-harness --test shadow --no-default-features --features shadow-tests -- --nocapture` runs the Shadow latency scenario.

Deterministic compatibility commands are also available through the local wrapper:

- `scripts/compatibility.sh embedded` runs the default embedded tier.
- `scripts/compatibility.sh report` writes the embedded compatibility report to `target/compat/compatibility-report.json`.
- `scripts/compatibility.sh docker` runs the Docker opt-in report tier.
- `scripts/compatibility.sh shadow` runs optional Shadow latency and encrypted-message scenarios.
- `scripts/compatibility.sh shadow-multi` explicitly runs the ignored Shadow multi-homeserver scenario; expect a long run on some hosts.
- `scripts/compatibility.sh all-local` runs embedded plus report only; it excludes Docker and Shadow.

Shadow requirements:

- Linux only.
- Build and run with dynamically linked `x86_64-unknown-linux-gnu` binaries; the Shadow harness verifies this with `ldd`.
- If you run Shadow inside Docker or another restricted container, use `seccomp=unconfined`.
- The system `shadow` binary must be installed and on `PATH`.

Docker and Shadow are sufficient for local compatibility validation. Public federation is a deployment concern and requires DNS, TLS certificates, and a reverse proxy.

## Consuming manymatrix-core

The shipping workspace contains core, CLI, FFI, and WASM crates. It uses registry
sources without test-server patches or `ruma_unstable_exhaustive_types`. The
independent `testing/` workspace retains the embedded server's pinned forks,
patches, lockfile, and compiler configuration. Use `scripts/testing-cargo.sh`
from the repository root: `--manifest-path` alone does not load Cargo config
from the manifest's directory. See [testing/README.md](testing/README.md).

`scripts/verify_core_package.sh` packages core with Cargo's real file selection,
extracts the candidate outside this repository, and checks a fresh downstream
consumer and checks the included license texts. Root `LICENSE-MIT` and
`LICENSE-APACHE` are canonical; publishable crates carry byte-identical copies
so Cargo includes both license texts. The verifier never uploads a crate. `scripts/verify_git_dependency.sh` separately
checks the committed Git dependency path. Private candidate checks do not imply
that a new version is available on crates.io or on the public GitHub mirror.

For a public Git dependency, select an owner-mirrored commit:

```toml
[dependencies]
manymatrix-core = { git = "https://github.com/ManyMath/ManyMatrix", rev = "<owner-mirrored-commit-sha>" }
```

## Flutter Workspace

This project uses a Dart/Flutter workspace at the repository root.

The ManyMatrix app (`apps/ManyMatrix`) is a standalone Flutter package outside
that workspace. For now it takes ManyUI from the ManyMath Gitea at
ssh://git@ssh.manymath.com:2222/sneurlax/manyui.git, as git dependencies
pinned to a full commit SHA in `apps/ManyMatrix/pubspec.yaml`, so building it
needs read access to that repository. Push coordinated ManyUI changes there
first, then bump that pin. To work against a local ManyUI checkout instead, use
an untracked `apps/ManyMatrix/pubspec_overrides.yaml`; the comment in the app's
`pubspec.yaml` shows the snippet.

See [flutter_plugin/README.md](flutter_plugin/README.md) for how to use the `manymatrix` plugin as a `path:` dependency in your own app.

### Tools

This repository is a standard Dart pub workspace with a shared root lockfile.
Run the raw commands below from the repository root. The `monorepo` CLI is an
optional globally installed helper; neither pub resolution nor CI requires it.

### Workflows

```sh
flutter pub get
dart analyze flutter_plugin
dart format flutter_plugin/lib flutter_plugin/test flutter_plugin/example/integration_test flutter_plugin/example/lib flutter_plugin/example/test flutter_plugin/example/test_driver flutter_plugin/example/tool
dart format --output none --set-exit-if-changed flutter_plugin/lib flutter_plugin/test flutter_plugin/example/integration_test flutter_plugin/example/lib flutter_plugin/example/test flutter_plugin/example/test_driver flutter_plugin/example/tool
(cd flutter_plugin && flutter test)
(cd flutter_plugin/example && flutter test)
```

| Command | Description |
| --- | --- |
| `(cd flutter_plugin/example && xvfb-run -a flutter test -d linux integration_test)` | Linux integration smoke |
| `(cd flutter_plugin/example && flutter build web --csp --no-web-resources-cdn --no-wasm-dry-run --release)` | Web example |
| `(cd flutter_plugin/example && dart run tool/build_extension.dart)` | Chrome extension |
| `(cd flutter_plugin && dart run build_runner build --delete-conflicting-outputs) && (cd flutter_plugin/example && dart run build_runner build --delete-conflicting-outputs)` | Code generation |
| `(cd flutter_plugin && flutter clean) && (cd flutter_plugin/example && flutter clean)` | Clean members |

Optional equivalents include `monorepo format`, `monorepo format --check`,
`monorepo test`, `monorepo run build:web`,
`monorepo exec -- dart run build_runner build --delete-conflicting-outputs`,
and `monorepo exec -- flutter clean`. `monorepo plan test --lines` prints the
raw package commands. Named scripts store raw commands and are usable without
the helper.

The canonical example under `flutter_plugin/example/` now owns the web scaffold,
Chrome extension packaging assets, and Linux desktop integration smoke surface.
The plugin package itself remains native-first; browser packaging is restored as
an example-app regression surface rather than a published web plugin contract.

### Rust Workflows

| Command | Description | Tool |
|---------|-------------|------|
| `cargo build` | Build the Rust libraries and CLI | Cargo |
| `cargo test` | Run Rust tests | Cargo |

### Generated Artifact Policy

This project tracks generated artifacts (like FFI bindings and JSON serialization) in Git to ensure consistent behavior for consumers. 
If you modify Rust FFI signatures or models, you **must** update the generated code:

1.  Build Rust to update headers: `cargo build -p manymatrix-ffi`
2.  Run `dart run build_runner build --delete-conflicting-outputs` in `flutter_plugin` and `flutter_plugin/example`.
3.  Commit both source and generated changes.

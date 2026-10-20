# Matrix test infrastructure

This directory is an independent Cargo workspace. Its harness consumes the
shipping core and FFI crates through path dependencies; its server dependencies
never participate in the shipping workspace's lockfile or resolution.

From the repository root:

```sh
scripts/testing-cargo.sh check --locked --workspace
scripts/testing-cargo.sh test --locked -p test-harness
scripts/compatibility.sh report
```

The wrapper enters `testing/` before invoking Cargo. Cargo discovers configuration
from the current directory, so `cargo --manifest-path testing/Cargo.toml` from
the repository root is insufficient: it will miss `.cargo/config.toml` and the
embedded homeserver's exhaustive Ruma types setting. Direct invocations after
`cd testing` are equivalent. Avoid setting that flag globally in shell profiles.

The following compatibility patches remain required by the embedded server:

- `core_affinity`: pinned upstream fork/revision, as before the workspace split.
- `vendor/event-listener-5.4.1` and `vendor/async-channel-2.5.0`: in-tree patches.
- `vendor/ruma-client-api-0.22.1`: handles `PostContent` when exhaustive types are
  enabled. This requirement is scoped to server testing, not packaged SDK use.
- `tuwunel/`: pinned in-tree embedded server source, with its own upstream
  workspace retained. The testing workspace's source patches select this copy.

Do not remove these patches based on a successful shipping-core build. Test
infrastructure must independently compile and exercise registration, login,
sync, messaging and FFI behavior before its compatibility claims can change.

`Cargo.lock` here belongs to test infrastructure; `../Cargo.lock` belongs to the
SDK. Commit both when a shared SDK dependency update changes both resolutions.
Build output is `testing/target/`, including `debug/web_e2e_actor` and
`shadow/shadow-client` unless `CARGO_TARGET_DIR` overrides the build directory.
Compatibility reports use `$CARGO_TARGET_DIR/compat/` when that variable is set;
otherwise they retain the repository-level `target/compat/` path. Use an absolute
custom target path for consistent resolution across working directories. Set
`ACTOR_BIN` when using a custom target directory for browser E2E. Shadow's own build helpers use their standard target
paths and require the system Shadow tool; Docker and hosted tests are opt-in.

Private CI runs SDK checks/package consumption separately from embedded server
compilation and integration. No task in this directory publishes a release.

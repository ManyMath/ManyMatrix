# Matrix CI and optional runtime qualification

Core CI and included-tooling verification run automatically on private primary
maintenance branches and main. Their success covers the executed shipping SDK,
package/Git consumers, isolated embedded server, WASM/Worker, Flutter, font-notice
and tooling-archive checks. Embedded Tuwunel provides local SDK runtime coverage
(37 tests in the recorded baseline); it does not establish hosted or Docker
compatibility.

The retained `hosted-e2e.yml` and `docker-compat.yml` workflows are **manual-only
qualification, awaiting a provisioned runner**. Neither was executed as part of
this maintenance program. Prior main runs 83450/83451 queued against the old
`ubuntu-latest` label because no matching runner was available. They must not be
counted as passing when core CI succeeds. Their prior definitions remain in Git
history; test commands and coverage are retained in the current definitions.

Both manual workflows require the dedicated label
`manymath-matrix-ephemeral-linux-x64`, an explicit `workflow_dispatch` event and
the private primary server. No runner with that qualification capability was
provisioned in this program. Never assign this label to the persistent
`manymath-maintenance-linux-x64` host. These legacy qualification jobs install
system/SDK dependencies and use rust-cache; they require a disposable environment
with isolated HOME/toolchains/Cargo caches that is destroyed after each job.

Before an authorized qualification run:

- Provision an isolated disposable Linux runner with the expected package-manager
  privileges, network access, disk space, Rust/Flutter build prerequisites and
  browser support. Review/pin installer dependencies for the intended run.
- Docker qualification needs an isolated Docker daemon capable of starting the
  testcontainers homeservers. Do not share an existing user's daemon/data.
- Hosted qualification needs explicit authorization to access the configured
  Synapse/Tuwunel test servers and register test accounts. Its four existing
  secret references are scoped only to manual jobs; no values were inspected or
  used during this program. The browser job also exercises embedded and hosted
  flows, so it has the same authorization requirement.
- Record exact source, SDKs, server images/versions and run results separately
  from core CI. A queued, skipped, unavailable or undispatched qualification lane
  is not a passing runtime test.

This change does not dispatch qualification, provision services, use hosted
credentials, deploy an application or change public release workflows.

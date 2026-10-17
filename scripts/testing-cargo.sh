#!/usr/bin/env bash
# Cargo discovers .cargo/config.toml from its working directory, not the
# --manifest-path directory. Always enter testing/ to enable server-only flags.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root/testing"
exec cargo "$@"

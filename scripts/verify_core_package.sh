#!/usr/bin/env bash
# Verify Cargo's actual core package, then a consumer outside both workspaces.
# No publish command and no registry mutation. Existing output is not evidence.
set -euo pipefail
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"
# Root license texts are canonical; Cargo archives each crate's verified copy.
for crate in core cli ffi; do
  for license in LICENSE-MIT LICENSE-APACHE; do
    cmp "$license" "crates/$crate/$license"
  done
done
cargo package --locked --allow-dirty -p manymatrix-core
metadata="$(cargo metadata --locked --no-deps --format-version 1)"
archive="$(python3 -c 'import json,sys; m=json.load(sys.stdin); p=next(p for p in m["packages"] if p["name"]=="manymatrix-core"); print(m["target_directory"]+"/package/"+p["name"]+"-"+p["version"]+".crate")' <<< "$metadata")"
test -s "$archive"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
python3 - "$archive" "$scratch" "$repo_root" <<'PY'
import json, pathlib, sys, tarfile
archive, destination, repo_root = sys.argv[1:]
with tarfile.open(archive, 'r:gz') as package:
    package.extractall(destination, filter='data')
core = next(pathlib.Path(destination).glob('manymatrix-core-*'))
for name in ['LICENSE-MIT', 'LICENSE-APACHE']:
    if (core / name).read_bytes() != (pathlib.Path(repo_root) / name).read_bytes():
        raise SystemExit(f'Packaged {name} differs from the canonical root text')
consumer = pathlib.Path(destination) / 'consumer'
(consumer / 'src').mkdir(parents=True)
(consumer / 'Cargo.toml').write_text('''[package]
name = "manymatrix-package-consumer"
version = "0.0.0"
edition = "2021"
[workspace]
[dependencies]
manymatrix-core = { path = ''' + json.dumps(str(core)) + ''' }
''')
(consumer / 'src' / 'main.rs').write_text('fn main() { let _ = std::mem::size_of::<manymatrix_core::CreateRoomOptions>(); }\n')
PY
# Enter the scratch directory so no repository Cargo config can leak in.
(cd "$scratch/consumer" && cargo check)
python3 - "$archive" <<'PYHASH'
import hashlib, pathlib, sys
archive = pathlib.Path(sys.argv[1])
print(hashlib.sha256(archive.read_bytes()).hexdigest(), archive)
PYHASH
echo "Core candidate and isolated downstream consumer verified (no upload)."

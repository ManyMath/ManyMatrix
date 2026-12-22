#!/usr/bin/env bash
# Captures the ManyMatrix.com showcase screenshots into site/assets/shots/.
#
#   tool/capture_showcase.sh [--only desktop|web|phone]...
#
# With no --only, it captures all three. Each platform gets a fresh local
# homeserver seeded with the same invented people and conversations
# (tool/showcase/seed.js), so the platforms do not change each other's
# unread counts:
#
#   desktop  native Linux app, 1152x720 at 2x, under Xvfb
#            desktop-{light,dark}.png    Release planning with a thread open
#            desktop-2-{light,dark}.png  General
#   web      web build in headless Chrome, 1152x720 at 2x
#            web-{light,dark}.png        the threads list
#   phone    web build in headless Chrome, 390x844 at 2x, touch
#            phone-{light,dark}.png      Design, with reactions
#            phone-2-{light,dark}.png    the room list
#
# Requirements:
#   - cargo, to build the homeserver (testing/test-harness, showcase_homeserver)
#   - desktop: flutter, xvfb-run, xdotool and dbus-run-session; the first run
#     builds the Linux debug app, Rust library included
#   - web, phone: node 18 or newer, Google Chrome, the playwright package
#     (through NODE_PATH) and the web build that tool/build_web.sh leaves in
#     apps/ManyMatrix/build/web
#
# Environment:
#   SHOWCASE_DISPLAY  X display number for Xvfb (default 99)
#   SHOWCASE_PORT     homeserver port on 127.0.0.1 (default: any free port)
#   SHOWCASE_WEB_PORT port the web build is served on (default: any)
#
# Nothing leaves the machine: the homeserver listens on 127.0.0.1 with
# federation off, and the browser blocks every other host. The homeserver's
# database and the app's data live in a temporary directory that is removed
# at the end.
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
site_app_dir="$(cd "$script_dir/.." && pwd)"
repo_root="$(cd "$site_app_dir/../.." && pwd)"
matrix_app_dir="$repo_root/apps/ManyMatrix"
shots_dir="$site_app_dir/site/assets/shots"
display_number="${SHOWCASE_DISPLAY:-99}"

platforms=()
while [ "$#" -gt 0 ]; do
  case "$1" in
    --only)
      case "${2:-}" in
        desktop | web | phone) platforms+=("$2") ;;
        *)
          echo "--only takes desktop, web or phone" >&2
          exit 2
          ;;
      esac
      shift 2
      ;;
    -h | --help)
      sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d; s/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      exit 2
      ;;
  esac
done
[ "${#platforms[@]}" -gt 0 ] || platforms=(desktop web phone)

work="$(mktemp -d)"
homeserver_pid=""
stop_homeserver() {
  if [ -n "$homeserver_pid" ]; then
    kill "$homeserver_pid" 2>/dev/null || true
    wait "$homeserver_pid" 2>/dev/null || true
    homeserver_pid=""
  fi
}
cleanup() {
  stop_homeserver
  rm -rf "$work"
}
trap cleanup EXIT

# --------------------------------------------------------------- homeserver

if [ -z "${SHOWCASE_HOMESERVER_BIN:-}" ]; then
  echo "building the local homeserver"
  (cd "$repo_root/testing" && cargo build --quiet -p test-harness --bin showcase_homeserver)
  SHOWCASE_HOMESERVER_BIN="${CARGO_TARGET_DIR:-$repo_root/testing/target}/debug/showcase_homeserver"
fi

# Starts a fresh homeserver and exports what the seeding needs.
start_homeserver() {
  local name="$1" log="$work/$1-homeserver.log"
  SHOWCASE_AS_TOKEN="showcase-$(od -An -N12 -tx1 /dev/urandom | tr -d ' \n')"
  export SHOWCASE_AS_TOKEN
  SHOWCASE_DB_DIR="$work/$name-db" "$SHOWCASE_HOMESERVER_BIN" >"$log" 2>&1 &
  homeserver_pid=$!
  until grep -q '^ready$' "$log"; do
    if ! kill -0 "$homeserver_pid" 2>/dev/null; then
      cat "$log" >&2
      echo "the homeserver did not start" >&2
      exit 1
    fi
    sleep 0.2
  done
  SHOWCASE_HOMESERVER_URL="$(sed -n 's/^base_url=//p' "$log")"
  SHOWCASE_REGISTRATION_TOKEN="$(sed -n 's/^registration_token=//p' "$log")"
  export SHOWCASE_HOMESERVER_URL SHOWCASE_REGISTRATION_TOKEN
}

# ------------------------------------------------------------------ desktop

capture_desktop() {
  local out="$1" password timezone
  start_homeserver desktop
  password="$(node "$script_dir/showcase/seed.js")"
  timezone="$(node "$script_dir/showcase/seed.js" --timezone)"
  echo "example content created"

  # A private session bus with no services, so the app reaches nothing of
  # the desktop session it was started from.
  mkdir -p "$work/run" "$work/data"
  chmod 700 "$work/run"
  cat >"$work/session.conf" <<EOF
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig>
  <type>session</type>
  <listen>unix:tmpdir=$work/run</listen>
  <policy context="default">
    <allow send_destination="*" eavesdrop="true"/>
    <allow eavesdrop="true"/>
    <allow own="*"/>
  </policy>
</busconfig>
EOF

  # The integration test signs in and takes the pictures; this sizes the
  # window to 1152x720 logical pixels at GDK_SCALE=2 once it appears.
  cat >"$work/desktop.sh" <<'EOF'
#!/usr/bin/env bash
set -u
cd "$MATRIX_APP_DIR"
flutter test integration_test/showcase_test.dart -d linux --no-pub \
  --dart-define=SHOWCASE_HOMESERVER="$SHOWCASE_HOMESERVER_URL" \
  --dart-define=SHOWCASE_PASSWORD="$SHOWCASE_PASSWORD" \
  --dart-define=SHOWCASE_OUT="$SHOWCASE_OUT" &
test_pid=$!
while kill -0 "$test_pid" 2>/dev/null; do
  window="$(xdotool search --onlyvisible --name '^ManyMatrix$' 2>/dev/null | head -n 1)"
  if [ -n "$window" ]; then
    xdotool windowmove "$window" 0 0 windowsize "$window" 2304 1440
    break
  fi
  sleep 0.5
done
wait "$test_pid"
EOF
  env -u DBUS_SESSION_BUS_ADDRESS \
    XDG_RUNTIME_DIR="$work/run" XDG_DATA_HOME="$work/data" \
    GDK_SCALE=2 GDK_DPI_SCALE=1 TZ="$timezone" \
    MATRIX_APP_DIR="$matrix_app_dir" SHOWCASE_PASSWORD="$password" SHOWCASE_OUT="$out" \
    xvfb-run -n "$display_number" -s "-screen 0 2304x1440x24" \
    dbus-run-session --config-file="$work/session.conf" -- bash "$work/desktop.sh"
  stop_homeserver
}

# --------------------------------------------------------------- web, phone

capture_browser() {
  local view="$1" out="$2"
  start_homeserver "$view"
  node "$script_dir/showcase/capture_web.js" "$view" "$out"
  stop_homeserver
}

# --------------------------------------------------------------------- main

# Width and height of a PNG.
png_size() {
  python3 -c 'import struct, sys
with open(sys.argv[1], "rb") as f:
    head = f.read(24)
print("%dx%d" % struct.unpack(">II", head[16:24]))' "$1"
}

out="$work/shots"
mkdir -p "$out"
for platform in "${platforms[@]}"; do
  echo "== $platform"
  case "$platform" in
    desktop) capture_desktop "$out" ;;
    web | phone) capture_browser "$platform" "$out" ;;
  esac
done

declare -A expected=(
  [desktop]="desktop:2304x1440 desktop-2:2304x1440"
  [web]="web:2304x1440"
  [phone]="phone:780x1688 phone-2:780x1688"
)
files=()
for platform in "${platforms[@]}"; do
  for entry in ${expected[$platform]}; do
    name="${entry%%:*}" size="${entry#*:}"
    for scheme in light dark; do
      file="$out/$name-$scheme.png"
      [ -f "$file" ] || { echo "missing $name-$scheme.png" >&2; exit 1; }
      actual="$(png_size "$file")"
      [ "$actual" = "$size" ] || {
        echo "$name-$scheme.png is $actual, expected $size" >&2
        exit 1
      }
      files+=("$file")
    done
  done
done

# Only now replace the pictures, so a failed run leaves the old ones.
mkdir -p "$shots_dir"
for file in "${files[@]}"; do
  cp "$file" "$shots_dir/"
  echo "wrote ${shots_dir#"$repo_root"/}/$(basename "$file")"
done

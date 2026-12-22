# ManyMatrix.com

The ManyMatrix product site and web client are deployed as one static
distribution:

- `/` introduces ManyMatrix and links the wider ManyMath product family.
- `/chat/` serves the production Flutter web client.

## Build

From the repository root, run:

```sh
./apps/ManyMatrix.com/tool/build_web.sh
```

The build requires Flutter, `wasm-pack`, and the Rust `wasm32-unknown-unknown`
target. It builds the Rust web runtime and Flutter client with a `/chat/` base
path, then creates the deployable directory at `apps/ManyMatrix.com/build/dist`.

Verify an existing distribution without rebuilding it:

```sh
./apps/ManyMatrix.com/tool/verify_web_dist.sh
```

For a local preview:

```sh
python3 -m http.server 8181 --bind 127.0.0.1 \
  --directory apps/ManyMatrix.com/build/dist
```

Open `http://127.0.0.1:8181/` for the product site or
`http://127.0.0.1:8181/chat/` for the client.

## Screenshots

The page shows the app on desktop, web and phone. The pictures live in
`site/assets/shots/`, a light and a dark PNG each, and come from the real app
signed in to a local homeserver filled with invented people and rooms:

```sh
./apps/ManyMatrix.com/tool/capture_showcase.sh                 # all three
./apps/ManyMatrix.com/tool/capture_showcase.sh --only desktop  # or one
python3 apps/ManyMatrix.com/tool/showcase.py apps/ManyMatrix.com/site
```

- `desktop` runs the native Linux app under Xvfb at 1152x720 and 2x, driven
  by `apps/ManyMatrix/integration_test/showcase_test.dart`. It needs
  `xvfb-run`, `xdotool` and `dbus-run-session`, and builds the Linux debug app
  the first time.
- `web` and `phone` use the web build from `build_web.sh` in headless Chrome
  (1152x720 at 2x, and 390x844 at 2x with touch). They need Node, Google
  Chrome and the `playwright` package on `NODE_PATH`.

Each platform starts its own homeserver (`showcase_homeserver` in
`testing/test-harness`, built with Cargo on first use) on 127.0.0.1, and
nothing leaves the machine. `SHOWCASE_DISPLAY`, `SHOWCASE_PORT` and
`SHOWCASE_WEB_PORT` pick the X display and ports. The example content is in
`tool/showcase/seed.js`.

`site/showcase.json` holds the alt text and captions. `tool/showcase.py`,
copied from the brand repository, writes the showcase markup into
`index.html` from it; re-run it after recapturing. It also writes the
header's GitHub link and the open source band from `site/opensource.json`,
and the family list from its own table. `verify_web_dist.sh` fails while
the page is out of date.

## Deploy

Upload the **contents** of `apps/ManyMatrix.com/build/dist` to the
ManyMatrix.com Cloudflare Pages project. Keep the complete `/chat/` directory;
the app requires its Worker, JavaScript modules, and WebAssembly binary.

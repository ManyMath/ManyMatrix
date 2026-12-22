// Web and phone screenshots for the ManyMatrix.com showcase, from the Flutter
// web build in headless Chrome. tool/capture_showcase.sh runs this; see it for
// the whole picture.
//
//   node capture_web.js <web|phone> <shots directory>
//
// Environment, set by capture_showcase.sh:
//   SHOWCASE_HOMESERVER_URL   the local homeserver (http://127.0.0.1:<port>)
//   SHOWCASE_AS_TOKEN         its application service token
//   SHOWCASE_REGISTRATION_TOKEN
//   SHOWCASE_WEB_PORT         port to serve the web build on (default: any)
//
// The homeserver must be freshly started: this seeds it, then serves
// apps/ManyMatrix/build/web at http://127.0.0.1:<port>/chat/, signs in as Ada
// through the real sign-in form and writes, in light and dark:
//   web:   web-*.png       1152x720 at scale 2, the threads list
//   phone: phone-*.png     390x844 at scale 2, the Design conversation
//          phone-2-*.png   390x844 at scale 2, the room list
//
// Nothing leaves the machine. Requests to any other host are blocked and
// listed, except the emoji font: the web client asks fonts.gstatic.com for
// Noto Color Emoji when a reaction needs it, and that request is answered
// from the emoji subset bundled with the app, which has the emoji the example
// reactions use.

const { chromium } = require("playwright");
const fs = require("node:fs");
const http = require("node:http");
const path = require("node:path");

const { seed, afternoonTimezone, ROOMS } = require("./seed.js");

const APP_ROOT = path.resolve(__dirname, "../../../ManyMatrix");
const WEB_ROOT = path.join(APP_ROOT, "build/web");
const EMOJI_FONT = path.join(APP_ROOT, "fonts/noto-emoji-sas/NotoColorEmoji-SAS.ttf");

function requiredEnv(name) {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set`);
  return value;
}

// ------------------------------------------------------------- static server

const MIME = {
  ".bin": "application/octet-stream",
  ".css": "text/css; charset=utf-8",
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".mjs": "text/javascript; charset=utf-8",
  ".otf": "font/otf",
  ".png": "image/png",
  ".svg": "image/svg+xml",
  ".ttf": "font/ttf",
  ".wasm": "application/wasm",
};

function startWebServer() {
  const server = http.createServer((request, response) => {
    const url = new URL(request.url, "http://127.0.0.1");
    if (!url.pathname.startsWith("/chat/")) {
      response.writeHead(404).end();
      return;
    }
    const relative = decodeURIComponent(url.pathname.slice("/chat/".length)) || "index.html";
    const file = path.resolve(WEB_ROOT, relative);
    if (!file.startsWith(`${WEB_ROOT}${path.sep}`)) {
      response.writeHead(403).end();
      return;
    }
    fs.stat(file, (error, info) => {
      if (error || !info.isFile()) {
        response.writeHead(404).end();
        return;
      }
      response.writeHead(200, {
        "cache-control": "no-store",
        "content-length": info.size,
        "content-type": MIME[path.extname(file)] || "application/octet-stream",
      });
      fs.createReadStream(file).pipe(response);
    });
  });
  return new Promise((resolve) =>
    server.listen(Number(process.env.SHOWCASE_WEB_PORT || 0), "127.0.0.1", () => resolve(server)),
  );
}

// ---------------------------------------------------------- driving the app

// Flutter web paints to a canvas. Turning on its accessibility tree gives DOM
// nodes with the widgets' labels, which is how the controls are located. All
// input still goes through real pointer and keyboard events.
async function enableSemantics(page) {
  await page.waitForSelector("flt-semantics-placeholder", { state: "attached", timeout: 60_000 });
  await page.evaluate(() => document.querySelector("flt-semantics-placeholder").click());
  await page.waitForFunction(() => document.querySelectorAll("flt-semantics").length >= 6, null, {
    timeout: 60_000,
  });
}

async function fillField(page, label, value) {
  const field = page.locator(`input[aria-label="${label}"], textarea[aria-label="${label}"]`).last();
  await field.waitFor({ state: "attached", timeout: 30_000 });
  // The semantics input is only a proxy; let taps through to the canvas.
  await page.evaluate(() => {
    for (const element of document.querySelectorAll("flt-semantics, flt-semantics-host")) {
      element.style.pointerEvents = "none";
    }
  });
  // The first tap after a route change can land before Flutter is ready for
  // it, so tap again (slightly off centre) until the field takes focus, and
  // type again until the field holds the text.
  for (const dy of [0, -4, 4, 0]) {
    const box = await field.boundingBox();
    if (!box) throw new Error(`field has no bounds: ${label}`);
    await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2 + dy, { delay: 40 });
    const focused = await page
      .waitForFunction(
        (expected) => (document.activeElement?.getAttribute("aria-label") ?? "") === expected,
        label,
        { timeout: 2_000 },
      )
      .then(() => true, () => false);
    if (!focused) continue;
    await page.keyboard.press("Control+A");
    await page.keyboard.press("Backspace");
    if (value !== "") await page.keyboard.insertText(value);
    await page.waitForTimeout(250);
    // A password field reports bullets, so compare lengths.
    const held = await field.inputValue().catch(() => null);
    if (held === null || held.length === value.length) return;
  }
  throw new Error(`text field did not take the text: ${label}`);
}

// Labels of every button in the accessibility tree, with its centre point.
const listButtons = (page) =>
  page.evaluate(() => {
    const clean = (value) => (value ?? "").replace(/\s+/g, " ").trim();
    const found = [];
    for (const element of document.querySelectorAll('[role="button"], [role="tab"], [role="radio"]')) {
      const box = element.getBoundingClientRect();
      if (box.width === 0 || box.height === 0) continue;
      found.push({
        labels: [
          clean(element.getAttribute("aria-label")),
          clean(element.parentElement?.getAttribute("aria-label")),
          clean(element.textContent),
        ],
        x: box.x + box.width / 2,
        y: box.y + box.height / 2,
      });
    }
    return found;
  });

async function findButton(page, test, description, timeout = 90_000) {
  const deadline = Date.now() + timeout;
  for (;;) {
    const hit = (await listButtons(page)).find((button) => button.labels.some(test));
    if (hit) return hit;
    if (Date.now() > deadline) throw new Error(`button not found: ${description}`);
    await page.waitForTimeout(250);
  }
}

async function tapButton(page, test, description, { touch = false } = {}) {
  const button = await findButton(page, test, description);
  if (touch) await page.touchscreen.tap(button.x, button.y);
  else await page.mouse.click(button.x, button.y, { delay: 40 });
}

const exactly = (text) => (label) => label === text;
const startsWith = (text) => (label) => label.startsWith(text);
const roomTile = (name) => (label) => label === `Open room ${name}` || label.startsWith(`Open room ${name},`);

const hasText = (page, text) =>
  page.evaluate(
    (expected) =>
      [...document.querySelectorAll("flt-semantics")].some((element) =>
        `${element.textContent ?? ""} ${element.getAttribute("aria-label") ?? ""}`
          .replace(/\s+/g, " ")
          .includes(expected),
      ),
    text,
  );

async function waitForText(page, text, timeout = 90_000) {
  const deadline = Date.now() + timeout;
  while (!(await hasText(page, text))) {
    if (Date.now() > deadline) throw new Error(`text never appeared: ${text}`);
    await page.waitForTimeout(250);
  }
}

async function signIn(page, homeserver, password, touch) {
  await waitForText(page, "Sign in to Matrix");
  await fillField(page, "Homeserver", homeserver);
  await fillField(page, "Username", "ada");
  await fillField(page, "Password", password);
  for (let attempt = 0; attempt < 3; attempt += 1) {
    await tapButton(page, exactly("Sign in"), "Sign in", { touch });
    const deadline = Date.now() + 20_000;
    while (Date.now() < deadline) {
      if (await page.locator('input[aria-label="Search rooms"]').count()) return;
      await page.waitForTimeout(250);
    }
  }
  throw new Error("sign-in did not reach the room list");
}

// The room list once every room is listed with its preview and the unread
// rooms carry their counts.
async function waitForRoomList(page) {
  await findButton(page, (label) => roomTile(ROOMS.general)(label) && label.includes(", 1 mention,"), "General with a mention");
  await findButton(page, startsWith(`Open room ${ROOMS.docs}, 3 unread messages`), "Docs unread");
  await findButton(page, startsWith(`Open room ${ROOMS.website}, Sam Okafor:`), "Website preview");
}

// Takes the pointer and keyboard focus off the controls, then writes light
// and dark pictures.
async function shoot(page, out, name) {
  await page.mouse.move(0, 0);
  await page.waitForTimeout(3_000);
  for (const scheme of ["light", "dark"]) {
    await page.emulateMedia({ colorScheme: scheme });
    await page.waitForTimeout(1_500);
    const file = path.join(out, `${name}-${scheme}.png`);
    await page.screenshot({ path: file });
    console.log(`captured ${file}`);
  }
  await page.emulateMedia({ colorScheme: "light" });
}

// ------------------------------------------------------------------- views

const VIEWS = {
  // The threads list: recent thread activity across rooms.
  web: {
    context: { viewport: { width: 1152, height: 720 }, deviceScaleFactor: 2 },
    async run(page, out) {
      await waitForRoomList(page);
      await tapButton(page, (label) => label === "Threads" || label.startsWith("Threads, "), "Threads");
      for (const thread of [
        "Release planning, Signing check passed",
        "Docs, I started an outline",
        "Website, Can we get the new pricing page",
      ]) {
        await findButton(page, startsWith(`Open thread in ${thread}`), `thread in ${thread}`);
      }
      await shoot(page, out, "web");
    },
  },
  phone: {
    context: {
      viewport: { width: 390, height: 844 },
      deviceScaleFactor: 2,
      isMobile: true,
      hasTouch: true,
    },
    async run(page, out) {
      // The room list, with unread counts and a mention.
      await waitForRoomList(page);
      await shoot(page, out, "phone-2");
      // A busy conversation with reactions and a thread.
      await tapButton(page, roomTile(ROOMS.design), "Design room tile", { touch: true });
      await waitForText(page, "Contrast passes on both themes, including the badges.");
      await findButton(page, startsWith("Open thread, 2 replies"), "thread under the swatch message");
      await findButton(page, (label) => label.includes("👍"), "a reaction");
      await shoot(page, out, "phone");
    },
  },
};

// ----------------------------------------------------------------------- main

async function main() {
  const [viewName, outArg] = process.argv.slice(2);
  const view = VIEWS[viewName];
  if (!view || !outArg) {
    throw new Error(`usage: node ${path.basename(__filename)} <${Object.keys(VIEWS).join("|")}> <shots directory>`);
  }
  if (!fs.existsSync(path.join(WEB_ROOT, "index.html"))) {
    throw new Error(`no web build at ${WEB_ROOT}; run apps/ManyMatrix.com/tool/build_web.sh first`);
  }
  const out = path.resolve(outArg);
  fs.mkdirSync(out, { recursive: true });
  const homeserver = requiredEnv("SHOWCASE_HOMESERVER_URL");
  const { password } = await seed({
    baseUrl: homeserver,
    asToken: requiredEnv("SHOWCASE_AS_TOKEN"),
    registrationToken: requiredEnv("SHOWCASE_REGISTRATION_TOKEN"),
  });
  console.log("example content created");

  const webServer = await startWebServer();
  const appUrl = `http://127.0.0.1:${webServer.address().port}/chat/`;
  const browser = await chromium.launch({ channel: "chrome", headless: true });
  let page = null;
  try {
    const context = await browser.newContext({
      ...view.context,
      colorScheme: "light",
      locale: "en-US",
      timezoneId: afternoonTimezone(),
    });
    const blocked = new Set();
    const emojiFont = fs.readFileSync(EMOJI_FONT);
    await context.route(
      (url) => url.hostname !== "127.0.0.1",
      (route) => {
        const url = new URL(route.request().url());
        if (url.hostname === "fonts.gstatic.com" && url.pathname.startsWith("/s/notocoloremoji/")) {
          return route.fulfill({ status: 200, contentType: "font/ttf", body: emojiFont });
        }
        blocked.add(`${url.origin}${url.pathname}`);
        return route.abort();
      },
    );
    page = await context.newPage();
    page.on("pageerror", (error) => console.error(`[page error] ${error.message}`));
    await page.goto(appUrl, { waitUntil: "load" });
    await page.waitForSelector("flutter-view", { state: "attached", timeout: 60_000 });
    await enableSemantics(page);
    await signIn(page, homeserver, password, Boolean(view.context.hasTouch));
    console.log("signed in as Ada");
    await view.run(page, out);
    if (blocked.size > 0) {
      console.log(`blocked off-machine requests:\n  ${[...blocked].join("\n  ")}`);
    }
  } catch (error) {
    // Leave a picture of where it stopped, outside the shots directory.
    if (page) {
      const file = path.join(require("node:os").tmpdir(), `manymatrix-showcase-${viewName}-failure.png`);
      await page.screenshot({ path: file }).catch(() => {});
      console.error(`picture of the failure: ${file}`);
      const labels = await listButtons(page).catch(() => []);
      console.error(`buttons on screen:\n  ${labels.map((button) => button.labels.filter(Boolean)[0]).join("\n  ")}`);
    }
    throw error;
  } finally {
    await browser.close().catch(() => {});
    await new Promise((resolve) => webServer.close(resolve));
  }
}

main().catch((error) => {
  console.error(error);
  process.exitCode = 1;
});

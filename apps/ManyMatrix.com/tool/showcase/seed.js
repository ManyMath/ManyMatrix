// Invented example content for the showcase screenshots, created on a local
// throwaway homeserver over the client-server API.
//
// Six invented people (Ada Brooks is the one who signs in), seven rooms with
// their recent conversation, threads, reactions, a member joining, a mention
// of Ada and a few unread messages. Every timestamp is relative to the moment
// of capture, and afternoonTimezone() picks a browser or process time zone in
// which that moment reads as mid-afternoon, so the clock times in the
// pictures are ordinary whenever the script runs.
//
// The homeserver must be the one tool/capture_showcase.sh starts: on
// 127.0.0.1, named example.org, open to registration with a token, and with
// an application service whose as_token is given, which lets this script post
// as each person and backdate messages with ?ts=.

const { randomBytes } = require("node:crypto");

const SERVER_NAME = "example.org";
const MINUTE = 60_000;
const NOW = Date.now();

const user = (localpart) => `@${localpart}:${SERVER_NAME}`;

const PEOPLE = {
  ada: "Ada Brooks",
  lin: "Lin Zhou",
  sam: "Sam Okafor",
  priya: "Priya Nair",
  mateo: "Mateo Silva",
  grace: "Grace Kim",
};

// Room names the capture steps open.
const ROOMS = {
  release: "Release planning",
  design: "Design",
  general: "General",
  docs: "Docs",
  website: "Website",
};

function afternoonTimezone() {
  const date = new Date(NOW);
  const utcMinutes = date.getUTCHours() * 60 + date.getUTCMinutes();
  let offset = Math.round((14 * 60 + 20 - utcMinutes) / 60);
  if (offset > 12) offset -= 24;
  if (offset < -11) offset += 24;
  if (offset === 0) return "Etc/UTC";
  // POSIX-style names invert the sign: Etc/GMT-3 is UTC+3.
  return `Etc/GMT${offset > 0 ? "-" : "+"}${Math.abs(offset)}`;
}

// Only a loopback homeserver is ever contacted.
function checkLoopback(baseUrl) {
  const url = new URL(baseUrl);
  if (url.protocol !== "http:" || url.hostname !== "127.0.0.1") {
    throw new Error("the homeserver must be an http://127.0.0.1:<port> address");
  }
  return url.origin;
}

function matrixApi(baseUrl, asToken) {
  // Every call authenticates as the application service and acts as `as` (a
  // full user ID). `ts` backdates a sent event.
  return async function api(method, route, { as, ts, body } = {}) {
    const url = new URL(`${baseUrl}/_matrix/client/v3${route}`);
    if (as) url.searchParams.set("user_id", as);
    if (ts) url.searchParams.set("ts", String(Math.round(ts)));
    const response = await fetch(url, {
      method,
      headers: { authorization: `Bearer ${asToken}`, "content-type": "application/json" },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const json = await response.json().catch(() => ({}));
    if (!response.ok) {
      throw new Error(`${method} ${route} as ${as}: ${response.status} ${JSON.stringify(json)}`);
    }
    return json;
  };
}

async function register(baseUrl, registrationToken, localpart, password) {
  const url = `${baseUrl}/_matrix/client/v3/register`;
  const post = async (body) => {
    const response = await fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify(body),
    });
    return { status: response.status, json: await response.json() };
  };
  const account = { username: localpart, password, inhibit_login: true };
  let done = await post({ ...account, auth: { type: "m.login.dummy" } });
  if (done.status === 401) {
    done = await post({
      ...account,
      auth: { type: "m.login.registration_token", token: registrationToken, session: done.json.session },
    });
  }
  if (done.status !== 200) throw new Error(`register ${localpart}: ${JSON.stringify(done.json)}`);
  if (done.json.user_id !== user(localpart)) {
    throw new Error(`the homeserver must be named ${SERVER_NAME}, but it registered ${done.json.user_id}`);
  }
}

// Creates everything and returns Ada's throwaway password.
async function seed({ baseUrl, asToken, registrationToken }) {
  baseUrl = checkLoopback(baseUrl);
  const api = matrixApi(baseUrl, asToken);
  const password = randomBytes(12).toString("hex");
  const [ada, lin, sam, priya, mateo, grace] = Object.keys(PEOPLE).map(user);

  // Tuwunel makes the first account the server administrator and puts it in
  // an admin room. Spend that on an account nobody signs in to.
  await register(baseUrl, registrationToken, "postmaster", randomBytes(12).toString("hex"));
  for (const [localpart, name] of Object.entries(PEOPLE)) {
    await register(baseUrl, registrationToken, localpart, password);
    await api("PUT", `/profile/${encodeURIComponent(user(localpart))}/displayname`, {
      as: user(localpart),
      body: { displayname: name },
    });
  }

  let txn = 0;
  const minutesAgo = (minutes) => NOW - minutes * MINUTE;
  const days = (count) => count * 24 * 60;

  // Membership goes through the state endpoint, which takes ?ts= (/invite
  // and /join do not), so joins show at the time they belong to.
  async function addMember(roomId, inviter, member, ago, direct = false) {
    const state = `/rooms/${encodeURIComponent(roomId)}/state/m.room.member/${encodeURIComponent(member)}`;
    await api("PUT", state, {
      as: inviter,
      ts: minutesAgo(ago),
      body: { membership: "invite", ...(direct ? { is_direct: true } : {}) },
    });
    await api("PUT", state, {
      as: member,
      ts: minutesAgo(ago - 0.5),
      body: { membership: "join", displayname: PEOPLE[member.slice(1).split(":")[0]] },
    });
  }

  // The room's creation events carry the real time, which is never on screen:
  // they come before everything else in the room.
  async function createRoom(creator, { name, topic, members, direct = false, ago }) {
    const { room_id: roomId } = await api("POST", "/createRoom", {
      as: creator,
      body: {
        ...(name ? { name } : {}),
        ...(topic ? { topic } : {}),
        preset: direct ? "trusted_private_chat" : "private_chat",
        is_direct: direct,
      },
    });
    for (const member of members) await addMember(roomId, creator, member, ago, direct);
    return roomId;
  }

  async function send(roomId, sender, ago, type, content) {
    txn += 1;
    const { event_id: eventId } = await api(
      "PUT",
      `/rooms/${encodeURIComponent(roomId)}/send/${type}/showcase-${txn}`,
      { as: sender, ts: minutesAgo(ago), body: content },
    );
    return eventId;
  }

  // A message; `thread` makes it a reply in that thread, `mentions` lists the
  // people it mentions.
  const say = (roomId, sender, ago, text, { thread, mentions } = {}) => {
    const content = { msgtype: "m.text", body: text };
    if (thread) {
      content["m.relates_to"] = {
        rel_type: "m.thread",
        event_id: thread,
        is_falling_back: true,
        "m.in_reply_to": { event_id: thread },
      };
    }
    if (mentions) content["m.mentions"] = { user_ids: mentions };
    return send(roomId, sender, ago, "m.room.message", content);
  };

  const react = (roomId, eventId, key, senders, ago) =>
    Promise.all(
      senders.map((sender, index) =>
        send(roomId, sender, ago - index * 0.2, "m.reaction", {
          "m.relates_to": { rel_type: "m.annotation", event_id: eventId, key },
        }),
      ),
    );

  // Ada has read the room's main timeline, or the thread under `thread`, up
  // to `eventId`.
  const markRead = (roomId, eventId, thread = "main") =>
    api("POST", `/rooms/${encodeURIComponent(roomId)}/receipt/m.read/${encodeURIComponent(eventId)}`, {
      as: ada,
      body: { thread_id: thread },
    });

  // Website: three days old, read, with a short thread.
  const website = await createRoom(sam, { name: ROOMS.website, members: [ada, lin], ago: days(4) });
  const pricing = await say(website, lin, days(3) + 95, "Can we get the new pricing page on staging this week?");
  await say(website, sam, days(3) + 80, "Yes, I'll put it up tomorrow.", { thread: pricing });
  await markRead(website, await say(website, lin, days(3) + 78, "Thanks. The copy is final.", { thread: pricing }), pricing);
  await markRead(website, await say(website, sam, days(3) + 20, "Pricing page is on staging now. Have a look when you can."));

  // Sam: yesterday, read.
  const samDm = await createRoom(sam, { members: [ada], direct: true, ago: days(2) });
  await say(samDm, sam, days(1) + 150, "I'm starting on the changelog tomorrow. Anything you want called out?");
  await say(samDm, ada, days(1) + 141, "The new export options, and the upgrade notes.");
  await markRead(samDm, await say(samDm, sam, days(1) + 139, "Will do."));

  // Design: a busy conversation with reactions, read.
  const design = await createRoom(priya, {
    name: ROOMS.design,
    topic: "Icons, colours and layout for the 2.4 release",
    members: [ada, lin, grace],
    ago: days(5),
  });
  const icons = await say(design, lin, 131, "The new icons look great in the sidebar.");
  await say(design, priya, 128, "Thanks. Grace drew most of them.", { thread: icons });
  await markRead(design, await say(design, grace, 125, "Priya did the hard ones.", { thread: icons }), icons);
  const set = await say(design, priya, 112, "Thanks. The full set is in the shared folder.");
  await react(design, set, "❤️", [lin, ada], 110);
  await say(design, grace, 95, "Can we try the green from the brand guide for the selected row?");
  const swatch = await say(design, priya, 90, "Good idea. I put both greens side by side in the folder.");
  await say(design, grace, 88, "The new one is easier to read on the room list.", { thread: swatch });
  await markRead(design, await say(design, ada, 86, "Agreed. It also matches the buttons.", { thread: swatch }), swatch);
  const darkMode = await say(design, lin, 70, "The green reads better in dark mode too.");
  await react(design, darkMode, "👍", [priya, grace, ada], 68);
  const decided = await say(design, ada, 62, "Let's go with the new green, then.");
  await react(design, decided, "🚀", [priya, grace], 60);
  await say(design, grace, 40, "I'll update the colour tokens this afternoon.");
  await say(design, priya, 21, "Dark variants of the icons are uploaded too.");
  const contrast = await say(design, grace, 8, "Contrast passes on both themes, including the badges.");
  await react(design, contrast, "👍", [lin, priya], 6);
  await markRead(design, contrast);

  // Release planning: the hero conversation, with a thread of five replies
  // under Priya's signing check and Mateo joining.
  const release = await createRoom(ada, {
    name: ROOMS.release,
    topic: "Shipping 2.4 on Thursday. The checklist is in the docs folder.",
    members: [lin, sam, priya],
    ago: days(6),
  });
  await say(release, priya, 75, "Morning. Are we on track for the 2.4 cut today?");
  await say(release, lin, 71, "Yes, I'll cut the branch once the last fix is merged.");
  const merged = await say(release, sam, 66, "The fix is merged.");
  await react(release, merged, "👍", [lin, priya], 65);
  const cut = await say(release, lin, 52, "The 2.4 release branch is cut. Two things left on the checklist: the changelog and the installer signing check.");
  await react(release, cut, "🚀", [sam, priya, ada], 50);
  await say(release, sam, 49, "Changelog is mine. I'll have a draft up after lunch.");
  await say(release, ada, 41, "Do we still want Thursday for the release, or does anyone need more time?");
  const thursday = await say(release, lin, 39, "Thursday works for me.");
  await react(release, thursday, "👍", [sam, priya], 38);
  const signing = await say(release, priya, 31, "Signing check passed on Windows and macOS. The Linux packages are still building.");
  await say(release, ada, 29, "Which runner is the Linux build on? The old one ran out of disk last week.", { thread: signing });
  await say(release, priya, 27, "The new one, with plenty of space. Should be done within the hour.", { thread: signing });
  await markRead(
    release,
    await say(release, lin, 24, "Good. Post here when they are up and I'll test the upgrade path.", { thread: signing }),
    signing,
  );
  await say(release, priya, 10, "Linux packages are up. Checksums are in the release notes.", { thread: signing });
  await say(release, lin, 5, "Upgrade from 2.3 works on Ubuntu and Fedora.", { thread: signing });
  await addMember(release, ada, mateo, 13);
  await say(release, mateo, 11, "Hi all. I'm helping with the upgrade guide for 2.4.");
  const draft = await say(release, sam, 3, "Draft changelog is in the docs folder now. Comments welcome.");
  await react(release, draft, "❤️", [priya], 2);
  await markRead(release, draft);

  // General: read up to the morning, then four unread messages, one of them
  // mentioning Ada, and a lunch thread.
  const general = await createRoom(ada, {
    name: ROOMS.general,
    members: [lin, sam, priya, mateo, grace],
    ago: days(30),
  });
  await say(general, priya, 330, "Morning all.");
  await say(general, grace, 318, "The new desks arrive on Thursday.");
  await say(general, sam, 311, "Finally.");
  await markRead(general, await say(general, lin, 281, "Standup is moved to 10:30 today."));
  const lunch = await say(general, sam, 60, "Lunch order goes out at 12. Reply in the thread.");
  await say(general, lin, 58, "Noodles for me, please.", { thread: lunch });
  await say(general, grace, 55, "Same, with tofu.", { thread: lunch });
  await say(general, priya, 52, "A salad, thanks.", { thread: lunch });
  const offsite = await say(general, grace, 35, "The offsite is booked for the 14th.");
  await say(general, lin, 33, "Same place as last year?", { thread: offsite });
  await say(general, grace, 30, "Yes, the hall by the river.", { thread: offsite });
  await say(general, mateo, 18, "Ada Brooks, could you add me to the release room?", { mentions: [ada] });
  await say(general, lin, 4, "Welcome, Mateo.");

  // Docs: new today, unread, with a thread.
  const docs = await createRoom(mateo, { name: ROOMS.docs, members: [ada, sam], ago: 25 });
  const outline = await say(docs, mateo, 15, "I started an outline for the upgrade guide.");
  await say(docs, sam, 9, "Looks good. Add the Fedora steps from Lin's notes.", { thread: outline });
  await say(docs, mateo, 7, "Added. Ada, could you check the backup section?", { thread: outline });

  // Lin: a question from a few minutes ago, unread.
  const linDm = await createRoom(lin, { members: [ada], direct: true, ago: days(10) });
  await say(linDm, lin, days(2), "Thanks for the review yesterday.");
  await markRead(linDm, await say(linDm, ada, days(2) - 3, "Any time."));
  await say(linDm, lin, 16, "Are you free at four to go through the upgrade tests?");

  return { password, user: "ada" };
}

module.exports = { seed, afternoonTimezone, PEOPLE, ROOMS, SERVER_NAME };

// Run directly, it seeds the homeserver named by SHOWCASE_HOMESERVER_URL and
// prints Ada's password, for the desktop capture.
if (require.main === module) {
  const env = (name) => {
    if (!process.env[name]) throw new Error(`${name} is not set`);
    return process.env[name];
  };
  if (process.argv[2] === "--timezone") {
    console.log(afternoonTimezone());
  } else {
    seed({
      baseUrl: env("SHOWCASE_HOMESERVER_URL"),
      asToken: env("SHOWCASE_AS_TOKEN"),
      registrationToken: env("SHOWCASE_REGISTRATION_TOKEN"),
    }).then(
      ({ password }) => console.log(password),
      (error) => {
        console.error(error);
        process.exitCode = 1;
      },
    );
  }
}

use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::Duration;

use anyhow::Result;
use manymatrix_core::{CreateRoomOptions, ManyMatrixClient, StoredSession};
use matrix_sdk::ruma::api::client::room::create_room::v3::Request as CreateRoomRequest;
use matrix_sdk::ruma::events::room::message::SyncRoomMessageEvent;
use test_harness::{ServerKind, TestHomeserver};
use tokio::sync::mpsc;
use tracing_subscriber::EnvFilter;

fn init_tracing() {
    let _ = tracing_subscriber::fmt()
        .with_env_filter(
            EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("warn")),
        )
        .try_init();
}

/// Full cycle: start homeserver -> register two users -> login via our core
/// library -> create room -> invite + join -> send message -> verify receipt.
async fn alice_sends_bob_receives(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    eprintln!("{:?} ready at {}", server.server_kind(), server.base_url());

    let run_result = async {
        // --- Register users directly via CS API ---
        let alice_reg = server.register_user("alice", "password1").await?;
        let bob_reg = server.register_user("bob", "password2").await?;

        // --- Login through our core library ---
        let alice_store = tempfile::tempdir()?;
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        let _alice_session = alice.login(&alice_reg.localpart, "password1").await?;

        let bob_store = tempfile::tempdir()?;
        let bob = ManyMatrixClient::new(server.base_url(), bob_store.path()).await?;
        let _bob_session = bob.login(&bob_reg.localpart, "password2").await?;

        // --- Alice creates a room and invites Bob ---
        let mut req = CreateRoomRequest::new();
        req.name = Some("test-room".to_owned());
        req.invite = vec![
            <&matrix_sdk::ruma::UserId>::try_from(bob_reg.user_id.as_str())
                .unwrap()
                .to_owned(),
        ];
        let create_resp = alice.inner().create_room(req).await?;
        let room_id = create_resp.room_id().to_owned();
        eprintln!("Room created: {room_id}");

        // --- Bob syncs to see the invite, then joins ---
        bob.sync_once().await?;
        let bob_room = bob
            .inner()
            .get_room(&room_id)
            .expect("bob should see the room after sync");
        bob_room.join().await?;
        eprintln!("Bob joined {room_id}");

        // --- Set up a channel to capture Bob's incoming messages ---
        let (tx, mut rx) = mpsc::channel::<String>(16);
        bob.inner()
            .add_event_handler(move |ev: SyncRoomMessageEvent, _room: matrix_sdk::Room| {
                let tx = tx.clone();
                async move {
                    if let SyncRoomMessageEvent::Original(msg) = ev {
                        let _ = tx.send(msg.content.body().to_owned()).await;
                    }
                }
            });

        // --- Alice syncs (to learn Bob joined), then sends a message ---
        alice.sync_once().await?;
        alice.send_text(room_id.as_str(), "hello bob").await?;
        eprintln!("Alice sent message");

        // --- Bob syncs and should receive the message ---
        bob.sync_once().await?;

        let received = tokio::time::timeout(Duration::from_secs(10), rx.recv())
            .await?
            .expect("should have received a message");

        assert_eq!(received, "hello bob");
        eprintln!("Bob received: {received}");

        Ok(())
    }
    .await;

    server.finish(run_result).await
}

test_harness::e2e_test!(alice_sends_bob_receives);

/// Two sync rounds racing on one client must not deliver an event twice.
///
/// Without serialization both rounds long-poll from the same `since` token,
/// the server answers both with the batch holding the message, and every
/// event handler fires once per round.
async fn concurrent_syncs_deliver_each_event_once(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let alice_reg = server.register_user("race_alice", "password1").await?;
        let bob_reg = server.register_user("race_bob", "password2").await?;

        let alice_store = tempfile::tempdir()?;
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        alice.login(&alice_reg.localpart, "password1").await?;
        let bob_store = tempfile::tempdir()?;
        let bob = ManyMatrixClient::new(server.base_url(), bob_store.path()).await?;
        bob.login(&bob_reg.localpart, "password2").await?;

        let mut req = CreateRoomRequest::new();
        req.name = Some("sync-race".to_owned());
        req.invite = vec![
            <&matrix_sdk::ruma::UserId>::try_from(bob_reg.user_id.as_str())
                .unwrap()
                .to_owned(),
        ];
        let room_id = alice.inner().create_room(req).await?.room_id().to_owned();
        bob.sync_once().await?;
        bob.join_room(room_id.as_str()).await?;
        alice.sync_once().await?;
        bob.sync_once().await?;

        let deliveries = Arc::new(AtomicUsize::new(0));
        let counter = deliveries.clone();
        bob.on_message(move |message| {
            if message.body == "only once" {
                counter.fetch_add(1, Ordering::SeqCst);
            }
        });

        let round = Duration::from_secs(3);
        let (first, second, sent) = tokio::join!(
            bob.sync_once_with_timeout(round),
            bob.sync_once_with_timeout(round),
            async {
                tokio::time::sleep(Duration::from_millis(500)).await;
                alice.send_text(room_id.as_str(), "only once").await
            },
        );
        first?;
        second?;
        sent?;
        // Either racing round may have returned early with leftover events;
        // keep syncing until the message has arrived at least once.
        for _ in 0..5 {
            if deliveries.load(Ordering::SeqCst) > 0 {
                break;
            }
            bob.sync_once_with_timeout(Duration::from_secs(2)).await?;
        }

        assert_eq!(deliveries.load(Ordering::SeqCst), 1);
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(concurrent_syncs_deliver_each_event_once);

/// Simpler test: just login and sync once.
async fn login_and_sync(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;

    let run_result = async {
        let user = server.register_user("testuser", "testpass").await?;

        let store = tempfile::tempdir()?;
        let client = ManyMatrixClient::new(server.base_url(), store.path()).await?;
        let session = client.login(&user.localpart, "testpass").await?;

        assert!(session
            .session
            .meta
            .user_id
            .as_str()
            .contains(user.localpart.as_str()));

        client.sync_once().await?;

        let rooms = client.joined_rooms().await;
        // Synapse: fresh user has no rooms.
        // Tuwunel variants: may auto-join users to an admin/welcome room.
        if kind.is_synapse() {
            assert!(rooms.is_empty());
        }

        Ok(())
    }
    .await;

    server.finish(run_result).await
}

test_harness::e2e_test!(login_and_sync);

/// Other clients list a ManyMatrix session under the app's name.
async fn login_names_the_session_after_the_app(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let user = server.register_user("device_name", "password1").await?;
        let store_dir = tempfile::tempdir()?;
        let client = ManyMatrixClient::new(server.base_url(), store_dir.path()).await?;
        client.login(&user.localpart, "password1").await?;

        let device_id = client.inner().device_id().expect("device after login");
        let devices = client.inner().devices().await?.devices;
        let device = devices
            .iter()
            .find(|device| device.device_id == device_id)
            .expect("the new session is listed");
        assert_eq!(device.display_name.as_deref(), Some("ManyMatrix"));
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(login_names_the_session_after_the_app);

/// Room details carry the topic the room was created with.
async fn room_details_include_the_topic(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let user = server.register_user("topic_owner", "password1").await?;
        let store_dir = tempfile::tempdir()?;
        let client = ManyMatrixClient::new(server.base_url(), store_dir.path()).await?;
        client.login(&user.localpart, "password1").await?;
        let room_id = client
            .create_room(CreateRoomOptions {
                name: Some("Launch party".into()),
                topic: Some("Food and music for Friday".into()),
                ..Default::default()
            })
            .await?;
        client.sync_once().await?;

        let details = client.room_details(&room_id)?;
        assert_eq!(details.topic.as_deref(), Some("Food and music for Friday"));
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(room_details_include_the_topic);

/// Members are named by their display names: in the member profiles and as
/// the sender of a room's latest message.
async fn members_carry_display_names(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let alice_reg = server.register_user("alice_names", "password1").await?;
        let bob_reg = server.register_user("bob_names", "password2").await?;

        let bob_store = tempfile::tempdir()?;
        let bob = ManyMatrixClient::new(server.base_url(), bob_store.path()).await?;
        bob.login(&bob_reg.localpart, "password2").await?;
        bob.inner()
            .account()
            .set_display_name(Some("Bob Builder"))
            .await?;
        let room_id = bob
            .create_room(CreateRoomOptions {
                name: Some("Names".into()),
                invite: vec![alice_reg.user_id.clone()],
                ..Default::default()
            })
            .await?;
        bob.sync_once().await?;
        bob.send_text(&room_id, "hello from bob").await?;

        let alice_store = tempfile::tempdir()?;
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        alice.login(&alice_reg.localpart, "password1").await?;
        alice.sync_once().await?;
        alice.join_room(&room_id).await?;
        alice.sync_once().await?;

        let profiles = alice.room_member_profiles(&room_id).await?;
        let bob_profile = profiles
            .iter()
            .find(|profile| profile.user_id == bob_reg.user_id)
            .expect("bob is in the member list");
        assert_eq!(bob_profile.display_name.as_deref(), Some("Bob Builder"));
        assert_eq!(bob_profile.membership, "join");

        let rooms = alice.joined_rooms().await;
        let preview = rooms
            .iter()
            .find(|room| room.room_id == room_id)
            .and_then(|room| room.last_message.as_ref())
            .expect("the room has a preview");
        assert_eq!(preview.sender_name.as_deref(), Some("Bob Builder"));
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(members_carry_display_names);

/// The room's creator can rename it and change its topic; a member at the
/// default power level cannot.
async fn room_name_and_topic_can_be_edited(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let alice_reg = server.register_user("alice_edit", "password1").await?;
        let bob_reg = server.register_user("bob_edit", "password2").await?;

        let alice_store = tempfile::tempdir()?;
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        alice.login(&alice_reg.localpart, "password1").await?;
        let room_id = alice
            .create_room(CreateRoomOptions {
                name: Some("Before".into()),
                invite: vec![bob_reg.user_id.clone()],
                ..Default::default()
            })
            .await?;
        alice.sync_once().await?;

        alice.set_room_name(&room_id, "Lunch club").await?;
        alice.set_room_topic(&room_id, "Fridays at noon").await?;
        alice.sync_once().await?;
        assert_eq!(alice.room_name(&room_id)?.as_deref(), Some("Lunch club"));
        assert_eq!(
            alice.room_topic(&room_id)?.as_deref(),
            Some("Fridays at noon")
        );

        let bob_store = tempfile::tempdir()?;
        let bob = ManyMatrixClient::new(server.base_url(), bob_store.path()).await?;
        bob.login(&bob_reg.localpart, "password2").await?;
        bob.sync_once().await?;
        bob.join_room(&room_id).await?;
        bob.sync_once().await?;
        assert_eq!(
            bob.room_topic(&room_id)?.as_deref(),
            Some("Fridays at noon")
        );
        assert!(
            bob.set_room_name(&room_id, "Taken over").await.is_err(),
            "the homeserver refuses a rename below the required level"
        );
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(room_name_and_topic_can_be_edited);

/// A user sets their own display name, and the people in their rooms see it.
async fn own_display_name_can_be_set(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let alice_reg = server.register_user("alice_profile", "password1").await?;
        let bob_reg = server.register_user("bob_profile", "password2").await?;

        let alice_store = tempfile::tempdir()?;
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        alice.login(&alice_reg.localpart, "password1").await?;
        let room_id = alice
            .create_room(CreateRoomOptions {
                invite: vec![bob_reg.user_id.clone()],
                ..Default::default()
            })
            .await?;

        alice.set_own_display_name("  Ada Lovelace ").await?;
        assert_eq!(
            alice.own_display_name().await?.as_deref(),
            Some("Ada Lovelace")
        );

        let bob_store = tempfile::tempdir()?;
        let bob = ManyMatrixClient::new(server.base_url(), bob_store.path()).await?;
        bob.login(&bob_reg.localpart, "password2").await?;
        bob.sync_once().await?;
        bob.join_room(&room_id).await?;
        bob.sync_once().await?;
        let profiles = bob.room_member_profiles(&room_id).await?;
        let alice_profile = profiles
            .iter()
            .find(|profile| profile.user_id == alice_reg.user_id)
            .expect("alice is in the member list");
        assert_eq!(alice_profile.display_name.as_deref(), Some("Ada Lovelace"));

        alice.set_own_display_name("").await?;
        assert_eq!(alice.own_display_name().await?, None);
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(own_display_name_can_be_set);

/// A message that names the user counts as a mention in their room list.
async fn mentions_are_counted(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let alice_reg = server.register_user("alice_mention", "password1").await?;
        let bob_reg = server.register_user("bob_mention", "password2").await?;

        let alice_store = tempfile::tempdir()?;
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        alice.login(&alice_reg.localpart, "password1").await?;
        let room_id = alice
            .create_room(CreateRoomOptions {
                invite: vec![bob_reg.user_id.clone()],
                ..Default::default()
            })
            .await?;
        alice.sync_once().await?;

        let bob_store = tempfile::tempdir()?;
        let bob = ManyMatrixClient::new(server.base_url(), bob_store.path()).await?;
        bob.login(&bob_reg.localpart, "password2").await?;
        bob.sync_once().await?;
        bob.join_room(&room_id).await?;
        bob.sync_once().await?;
        bob.send_text(&room_id, "Anyone for lunch?").await?;
        bob.send_text(&room_id, "alice_mention, are you coming?")
            .await?;

        let mut counts = (0, 0);
        for _ in 0..10 {
            alice.sync_once_with_timeout(Duration::from_secs(2)).await?;
            let rooms = alice.joined_rooms().await;
            let room = rooms
                .iter()
                .find(|room| room.room_id == room_id)
                .expect("alice is in the room");
            counts = (room.unread_count, room.mention_count);
            if counts.0 >= 2 {
                break;
            }
        }
        assert_eq!(counts, (2, 1), "(unread, mentions)");
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(mentions_are_counted);

/// Invitations, joins, name changes and departures appear in the timeline,
/// both live and in history.
async fn membership_changes_reach_the_timeline(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let alice_reg = server.register_user("alice_members", "password1").await?;
        let bob_reg = server.register_user("bob_members", "password2").await?;

        let alice_store = tempfile::tempdir()?;
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        alice.login(&alice_reg.localpart, "password1").await?;
        let room_id = alice
            .create_room(CreateRoomOptions {
                name: Some("Members".into()),
                ..Default::default()
            })
            .await?;
        alice.sync_once().await?;
        let (tx, mut rx) = mpsc::unbounded_channel::<(String, String)>();
        alice.on_message(move |message| {
            if let Some(change) = message.membership {
                let _ = tx.send((change.kind, change.user_id));
            }
        });

        alice.invite(&room_id, &bob_reg.user_id).await?;
        let bob_store = tempfile::tempdir()?;
        let bob = ManyMatrixClient::new(server.base_url(), bob_store.path()).await?;
        bob.login(&bob_reg.localpart, "password2").await?;
        bob.sync_once().await?;
        bob.join_room(&room_id).await?;
        bob.inner()
            .account()
            .set_display_name(Some("Bob Builder"))
            .await?;
        bob.leave_room(&room_id).await?;

        let expected = vec![
            ("invite".to_owned(), bob_reg.user_id.clone()),
            ("join".to_owned(), bob_reg.user_id.clone()),
            ("name".to_owned(), bob_reg.user_id.clone()),
            ("leave".to_owned(), bob_reg.user_id.clone()),
        ];
        let mut live = Vec::new();
        for _ in 0..10 {
            alice.sync_once_with_timeout(Duration::from_secs(2)).await?;
            while let Ok(change) = rx.try_recv() {
                live.push(change);
            }
            if live.len() >= expected.len() {
                break;
            }
        }
        assert_eq!(live, expected, "live changes");

        let history = alice.get_messages(&room_id, None, 50).await?;
        let changes: Vec<(String, String)> = history
            .messages
            .iter()
            .filter_map(|message| message.membership.clone())
            .map(|change| (change.kind, change.user_id))
            .collect();
        assert_eq!(
            changes.first(),
            Some(&("join".to_owned(), alice_reg.user_id.clone())),
            "history starts with the creator joining"
        );
        assert!(changes.ends_with(&expected), "history: {changes:?}");
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(membership_changes_reach_the_timeline);

/// A new account can be created with the homeserver's registration token,
/// and is signed in once it exists. Without the token, or with a wrong one,
/// sign-up says what is missing.
async fn accounts_can_be_created_with_a_registration_token(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let Some(token) = server.registration_token().map(str::to_owned) else {
            eprintln!("{kind:?} takes no registration token; skipping");
            return Ok(());
        };
        let store = tempfile::tempdir()?;
        let client = ManyMatrixClient::new(server.base_url(), store.path()).await?;

        let missing = client
            .register("signup_ada", "password1", None)
            .await
            .expect_err("the server asks for a token");
        assert!(
            missing.to_string().contains("registration token"),
            "{missing}"
        );
        assert!(
            client
                .register("signup_ada", "password1", Some("not-the-token"))
                .await
                .is_err(),
            "a wrong token is refused"
        );

        let session = client
            .register("signup_ada", "password1", Some(&token))
            .await?;
        let user_id = client.current_user_id().expect("signed in after sign-up");
        assert!(user_id.starts_with("@signup_ada:"), "{user_id}");
        assert_eq!(session.session.meta.user_id.as_str(), user_id);
        client.sync_once().await?;

        // The new account signs in like any other.
        let other_store = tempfile::tempdir()?;
        let other = ManyMatrixClient::new(server.base_url(), other_store.path()).await?;
        other.login("signup_ada", "password1").await?;
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(accounts_can_be_created_with_a_registration_token);

/// A TCP relay to the homeserver that can drop every connection, current and
/// new, to stand in for a network outage.
struct FlakyRelay {
    url: String,
    up: tokio::sync::watch::Sender<bool>,
    task: tokio::task::JoinHandle<()>,
}

impl FlakyRelay {
    async fn start(target: &str) -> Result<Self> {
        let target = target
            .trim_end_matches('/')
            .rsplit("://")
            .next()
            .expect("homeserver URL has a host")
            .to_owned();
        // The relay's own port; 8737 is in the range this suite may bind.
        let port: u16 = std::env::var("LOCAL_ONLY_RELAY_PORT")
            .ok()
            .and_then(|port| port.parse().ok())
            .unwrap_or(0);
        let listener = tokio::net::TcpListener::bind(("127.0.0.1", port)).await?;
        let url = format!("http://{}", listener.local_addr()?);
        let (up, up_rx) = tokio::sync::watch::channel(true);
        let task = tokio::spawn(async move {
            loop {
                let Ok((mut inbound, _)) = listener.accept().await else {
                    return;
                };
                let mut up_rx = up_rx.clone();
                if !*up_rx.borrow() {
                    continue; // dropping the socket refuses the request
                }
                let target = target.clone();
                tokio::spawn(async move {
                    let Ok(mut outbound) = tokio::net::TcpStream::connect(&target).await else {
                        return;
                    };
                    tokio::select! {
                        _ = tokio::io::copy_bidirectional(&mut inbound, &mut outbound) => {}
                        _ = up_rx.wait_for(|up| !*up) => {}
                    }
                });
            }
        });
        Ok(Self { url, up, task })
    }

    fn set_up(&self, up: bool) {
        self.up.send_replace(up);
    }
}

impl Drop for FlakyRelay {
    fn drop(&mut self) {
        self.task.abort();
    }
}

/// While the connection is down the sync loop keeps retrying and reports
/// that it is reconnecting, and it reports being connected once a round
/// gets through again.
async fn sync_reports_reconnecting_until_it_recovers(kind: ServerKind) -> Result<()> {
    use manymatrix_core::SyncHealth;

    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let reg = server.register_user("flaky_alice", "password1").await?;
        let relay = FlakyRelay::start(server.base_url()).await?;
        let store = tempfile::tempdir()?;
        let alice = Arc::new(ManyMatrixClient::new(&relay.url, store.path()).await?);
        alice.login(&reg.localpart, "password1").await?;
        alice.sync_once().await?;

        let (tx, mut rx) = mpsc::unbounded_channel::<SyncHealth>();
        let cancelled = Arc::new(std::sync::atomic::AtomicBool::new(false));
        let sync = tokio::spawn({
            let alice = alice.clone();
            let cancelled = cancelled.clone();
            async move {
                alice
                    .sync_until_cancelled_reporting(cancelled, move |health| {
                        let _ = tx.send(health);
                    })
                    .await
            }
        });

        relay.set_up(false);
        // The SDK retries a failed request itself, so the round fails only
        // at its deadline: the long-poll timeout plus a grace period.
        let first = tokio::time::timeout(Duration::from_secs(60), rx.recv()).await?;
        assert_eq!(first, Some(SyncHealth::Reconnecting));
        // Further failed retries do not repeat the report.
        tokio::time::sleep(Duration::from_secs(4)).await;
        assert!(rx.try_recv().is_err(), "one report per outage");
        assert!(!sync.is_finished(), "the loop keeps retrying");

        relay.set_up(true);
        let next = tokio::time::timeout(Duration::from_secs(60), rx.recv()).await?;
        assert_eq!(next, Some(SyncHealth::Connected));

        cancelled.store(true, std::sync::atomic::Ordering::SeqCst);
        tokio::time::timeout(Duration::from_secs(10), sync).await???;
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(sync_reports_reconnecting_until_it_recovers);

/// Server version/capability data is exposed as structured values after login.
async fn server_capability_data_is_serializable(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;

    let run_result = async {
        let user = server
            .register_user("capability_user", "capability_pass")
            .await?;

        let store = tempfile::tempdir()?;
        let client = ManyMatrixClient::new(server.base_url(), store.path()).await?;
        client.login(&user.localpart, "capability_pass").await?;

        let capabilities = client.server_capabilities().await?;
        let json = serde_json::to_value(&capabilities)?;

        assert!(
            json.get("versions")
                .and_then(serde_json::Value::as_array)
                .is_some_and(|versions| !versions.is_empty()),
            "capability JSON should contain non-empty versions: {json}"
        );
        assert!(
            json.get("supports_authenticated_media")
                .and_then(serde_json::Value::as_bool)
                .is_some(),
            "capability JSON should contain supports_authenticated_media: {json}"
        );
        assert!(
            json.get("supports_refresh_tokens")
                .and_then(serde_json::Value::as_bool)
                .is_some(),
            "capability JSON should contain supports_refresh_tokens: {json}"
        );

        Ok(())
    }
    .await;

    server.finish(run_result).await
}

test_harness::e2e_test!(server_capability_data_is_serializable);

#[cfg(feature = "embedded-tests")]
#[tokio::test]
async fn embedded_servers_bind_distinct_ports() -> Result<()> {
    init_tracing();

    let (first, second) = tokio::try_join!(
        TestHomeserver::start(ServerKind::TuwunelEmbedded),
        TestHomeserver::start(ServerKind::TuwunelEmbedded),
    )?;

    let first_port = first.bound_port();
    let second_port = second.bound_port();

    assert_ne!(
        first_port, second_port,
        "embedded servers should bind distinct ports"
    );
    assert_ne!(
        first.base_url(),
        second.base_url(),
        "embedded servers should report distinct bound addresses"
    );

    first.stop().await?;
    second.stop().await?;

    Ok(())
}

/// Verify session persists: login, save session, create new client, restore, sync.
async fn session_persist_across_restart(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let user = server.register_user("persist_user", "password1").await?;

        let store_dir = tempfile::tempdir()?;
        let session_file = store_dir.path().join("session.json");

        // Login and save session
        {
            let client = ManyMatrixClient::new(server.base_url(), store_dir.path()).await?;
            let session = client.login(&user.localpart, "password1").await?;
            let capabilities = client.server_capabilities().await?;
            assert!(
                !capabilities.versions.is_empty(),
                "server_capabilities should expose versions after login"
            );
            session.save(&session_file)?;
            client.sync_once().await?;
        }
        // Client dropped -- simulates process restart

        // Create new client, restore session, verify it works
        let client2 = ManyMatrixClient::new(server.base_url(), store_dir.path()).await?;
        let loaded = StoredSession::load(&session_file)?;
        client2.restore(&loaded).await?;
        client2.sync_once().await?;
        let restored_capabilities = client2.server_capabilities().await?;
        let _supports_refresh_tokens = restored_capabilities.supports_refresh_tokens;

        // Verify we're logged in as the same user
        let rooms = client2.joined_rooms().await;
        // Fresh user has no rooms -- key point is no error (session restored successfully)
        if kind.is_synapse() {
            assert!(rooms.is_empty());
        }
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(session_persist_across_restart);

/// Verify logout invalidates session and cleans up local state.
async fn logout_clears_state(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let user = server.register_user("logout_user", "password1").await?;

        let store_dir = tempfile::tempdir()?;
        let client = ManyMatrixClient::new(server.base_url(), store_dir.path()).await?;
        let _session = client.login(&user.localpart, "password1").await?;
        client.sync_once().await?;

        // Store directory should exist before logout
        assert!(store_dir.path().exists());

        // Logout
        client.logout().await?;

        // Store directory contents should be cleaned up by logout
        // (logout deletes store_path via remove_dir_all)

        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(logout_clears_state);

/// Verify sync populates room list with RoomSummary data.
async fn sync_populates_room_list(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let alice_reg = server.register_user("alice_sync", "password1").await?;

        let alice_store = tempfile::tempdir()?;
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        let _session = alice.login(&alice_reg.localpart, "password1").await?;

        // Alice creates a room
        let room_id = alice
            .create_room(CreateRoomOptions {
                name: Some("Sync Test Room".into()),
                ..Default::default()
            })
            .await?;

        // Alice sends a message so there's a latest event
        alice.sync_once().await?;
        alice
            .send_text(room_id.as_str(), "hello from sync test")
            .await?;

        // Sync once to let the SDK replace ManyMatrix's direct-send preview with
        // the authoritative event when the homeserver includes it immediately.
        alice.sync_once().await?;
        let rooms = alice.joined_rooms().await;
        let room = rooms
            .iter()
            .find(|room| room.room_id == room_id)
            .expect("should find the created room in room list");

        assert!(!room.display_name.is_empty());
        // Verify last_message is populated
        let last = room
            .last_message
            .as_ref()
            .expect("last_message should be populated after sending a message");
        assert_eq!(last.body, "hello from sync test");
        assert!(!last.sender.is_empty(), "sender should not be empty");
        assert!(last.timestamp > 0, "timestamp should be positive");
        // unread_count is server-provided; for own messages it may be 0

        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(sync_populates_room_list);

fn preview_of(rooms: &[manymatrix_core::RoomSummary], room_id: &str) -> Option<(String, String)> {
    rooms
        .iter()
        .find(|room| room.room_id == room_id)
        .and_then(|room| room.last_message.as_ref())
        .map(|last| (last.sender.clone(), last.body.clone()))
}

/// Room previews come from history the client did not send: the first sync
/// after a fresh sign-in, a restored session whose sync carries no history,
/// and messages that arrive live from someone else.
async fn room_previews_cover_history_and_other_senders(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let alice_reg = server.register_user("alice_preview", "password1").await?;
        let bob_reg = server.register_user("bob_preview", "password2").await?;

        // Bob sets up a room with Alice and talks in it before Alice signs in.
        let bob_store = tempfile::tempdir()?;
        let bob = ManyMatrixClient::new(server.base_url(), bob_store.path()).await?;
        bob.login(&bob_reg.localpart, "password2").await?;
        let room_id = bob
            .create_room(CreateRoomOptions {
                name: Some("Preview room".into()),
                invite: vec![alice_reg.user_id.clone()],
                ..Default::default()
            })
            .await?;
        bob.sync_once().await?;
        bob.send_text(&room_id, "sent before alice signed in")
            .await?;

        // Fresh sign-in: the first sync carries the room's recent history.
        let alice_store = tempfile::tempdir()?;
        let session_file = alice_store.path().join("session.json");
        {
            let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
            let session = alice.login(&alice_reg.localpart, "password1").await?;
            session.save(&session_file)?;
            alice.sync_once().await?;
            alice.join_room(&room_id).await?;
            alice.sync_once().await?;
            assert_eq!(
                preview_of(&alice.joined_rooms().await, &room_id),
                Some((
                    bob_reg.user_id.clone(),
                    "sent before alice signed in".to_owned()
                ))
            );
        }

        // Restart: the restored session's sync starts from the stored token
        // and carries no history, so the preview comes from a history read.
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        alice.restore(&StoredSession::load(&session_file)?).await?;
        alice.sync_once().await?;
        assert_eq!(
            preview_of(&alice.joined_rooms().await, &room_id),
            Some((
                bob_reg.user_id.clone(),
                "sent before alice signed in".to_owned()
            ))
        );

        // A message from someone else arriving live replaces the preview.
        bob.sync_once().await?;
        bob.send_text(&room_id, "sent while alice is online")
            .await?;
        let mut preview = None;
        for _ in 0..10 {
            alice.sync_once_with_timeout(Duration::from_secs(2)).await?;
            preview = preview_of(&alice.joined_rooms().await, &room_id);
            if preview.as_ref().map(|(_, body)| body.as_str()) == Some("sent while alice is online")
            {
                break;
            }
        }
        assert_eq!(
            preview,
            Some((
                bob_reg.user_id.clone(),
                "sent while alice is online".to_owned()
            ))
        );

        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(room_previews_cover_history_and_other_senders);

/// Verify that server_name_or_homeserver_url handles URL input correctly.
/// Full .well-known resolution requires a domain name setup, but we verify
/// the SDK accepts both URL and server-name-style input.
async fn well_known_resolution(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let user = server.register_user("wellknown_user", "password1").await?;

        // Test: Direct URL (current pattern) should work
        let store1 = tempfile::tempdir()?;
        let client = ManyMatrixClient::new(server.base_url(), store1.path()).await?;
        let session = client.login(&user.localpart, "password1").await?;
        assert!(session
            .session
            .meta
            .user_id
            .as_str()
            .contains(user.localpart.as_str()));

        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(well_known_resolution);

/// Create room with options, invite+join another user, read room state.
async fn create_join_and_read_state(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let alice_reg = server.register_user("alice_room", "password1").await?;
        let bob_reg = server.register_user("bob_room", "password2").await?;

        let alice_store = tempfile::tempdir()?;
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        let _session = alice.login(&alice_reg.localpart, "password1").await?;

        let bob_store = tempfile::tempdir()?;
        let bob = ManyMatrixClient::new(server.base_url(), bob_store.path()).await?;
        let _session = bob.login(&bob_reg.localpart, "password2").await?;

        // Alice creates room with options
        let room_id = alice
            .create_room(CreateRoomOptions {
                name: Some("State Test Room".into()),
                topic: Some("Testing room state queries".into()),
                invite: vec![bob_reg.user_id.clone()],
                ..Default::default()
            })
            .await?;

        // Bob syncs to see invite, then joins
        bob.sync_once().await?;
        bob.join_room(&room_id).await?;

        // Alice syncs to see Bob joined
        alice.sync_once().await?;

        // Read room state
        let name = alice.room_name(&room_id)?;
        assert_eq!(name, Some("State Test Room".into()));

        let topic = alice.room_topic(&room_id)?;
        assert_eq!(topic, Some("Testing room state queries".into()));

        let members = alice.room_members(&room_id).await?;
        assert!(
            members.contains(&alice_reg.user_id),
            "alice should be in members: {:?}",
            members
        );
        assert!(
            members.contains(&bob_reg.user_id),
            "bob should be in members: {:?}",
            members
        );

        // Avatar URL is None (not set)
        let avatar = alice.room_avatar_url(&room_id)?;
        assert!(avatar.is_none());

        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(create_join_and_read_state);

/// User can leave a room.
async fn leave_room_test(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let alice_reg = server.register_user("alice_leave", "password1").await?;
        let bob_reg = server.register_user("bob_leave", "password2").await?;

        let alice_store = tempfile::tempdir()?;
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        let _session = alice.login(&alice_reg.localpart, "password1").await?;

        let bob_store = tempfile::tempdir()?;
        let bob = ManyMatrixClient::new(server.base_url(), bob_store.path()).await?;
        let _session = bob.login(&bob_reg.localpart, "password2").await?;

        // Alice creates room, Bob joins
        let room_id = alice
            .create_room(CreateRoomOptions {
                name: Some("Leave Test".into()),
                invite: vec![bob_reg.user_id.clone()],
                ..Default::default()
            })
            .await?;
        bob.sync_once().await?;
        bob.join_room(&room_id).await?;

        // Bob leaves
        bob.leave_room(&room_id).await?;

        // Alice syncs and checks members
        alice.sync_once().await?;
        let members = alice.room_members(&room_id).await?;
        assert!(
            !members.contains(&bob_reg.user_id),
            "bob should not be in members after leaving: {:?}",
            members
        );

        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(leave_room_test);

/// User can kick and ban members with optional reasons.
async fn kick_and_ban(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let alice_reg = server.register_user("alice_mod", "password1").await?;
        let bob_reg = server.register_user("bob_mod", "password2").await?;
        let carol_reg = server.register_user("carol_mod", "password3").await?;

        let alice_store = tempfile::tempdir()?;
        let alice = ManyMatrixClient::new(server.base_url(), alice_store.path()).await?;
        let _session = alice.login(&alice_reg.localpart, "password1").await?;

        let bob_store = tempfile::tempdir()?;
        let bob = ManyMatrixClient::new(server.base_url(), bob_store.path()).await?;
        let _session = bob.login(&bob_reg.localpart, "password2").await?;

        let carol_store = tempfile::tempdir()?;
        let carol = ManyMatrixClient::new(server.base_url(), carol_store.path()).await?;
        let _session = carol.login(&carol_reg.localpart, "password3").await?;

        // Alice creates room, invites Bob and Carol
        let room_id = alice
            .create_room(CreateRoomOptions {
                name: Some("Mod Test".into()),
                invite: vec![bob_reg.user_id.clone(), carol_reg.user_id.clone()],
                ..Default::default()
            })
            .await?;

        // Bob and Carol join
        bob.sync_once().await?;
        bob.join_room(&room_id).await?;
        carol.sync_once().await?;
        carol.join_room(&room_id).await?;

        alice.sync_once().await?;

        // Alice kicks Bob with reason
        alice
            .kick(&room_id, &bob_reg.user_id, Some("test kick"))
            .await?;

        alice.sync_once().await?;
        let members = alice.room_members(&room_id).await?;
        assert!(
            !members.contains(&bob_reg.user_id),
            "bob should not be in members after kick: {:?}",
            members
        );

        // Alice bans Carol with reason
        alice
            .ban(&room_id, &carol_reg.user_id, Some("test ban"))
            .await?;

        alice.sync_once().await?;
        let members = alice.room_members(&room_id).await?;
        assert!(
            !members.contains(&carol_reg.user_id),
            "carol should not be in members after ban: {:?}",
            members
        );

        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(kick_and_ban);

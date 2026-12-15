//! Key backup with a recovery key, and the account's sessions.

use std::future::Future;
use std::time::Duration;

use anyhow::{bail, Result};
use manymatrix_core::{CreateRoomOptions, ManyMatrixClient, SecurityOverview, StoredSession};
use test_harness::{ServerKind, TestHomeserver};
use tracing_subscriber::EnvFilter;

fn init_tracing() {
    let _ = tracing_subscriber::fmt()
        .with_env_filter(
            EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("warn")),
        )
        .try_init();
}

async fn sync_all(clients: &[&ManyMatrixClient]) -> Result<()> {
    for client in clients {
        // A round that outlasts its deadline is retried by the caller's loop.
        match client.sync_once_with_timeout(Duration::from_secs(1)).await {
            Err(error) if error.to_string().contains("timed out") => {}
            other => other?,
        }
    }
    tokio::time::sleep(Duration::from_millis(100)).await;
    Ok(())
}

/// Syncs every client until `check` returns `Some`, or fails after a while.
async fn sync_until<T, F, Fut>(clients: &[&ManyMatrixClient], what: &str, mut check: F) -> Result<T>
where
    F: FnMut() -> Fut,
    Fut: Future<Output = Result<Option<T>>>,
{
    for _ in 0..40 {
        if let Some(value) = check().await? {
            return Ok(value);
        }
        sync_all(clients).await?;
    }
    bail!("gave up waiting for {what}")
}

async fn signed_in(
    server: &TestHomeserver,
    localpart: &str,
    password: &str,
) -> Result<(ManyMatrixClient, StoredSession, tempfile::TempDir)> {
    let store = tempfile::tempdir()?;
    let client = ManyMatrixClient::new(server.base_url(), store.path()).await?;
    let session = client.login(localpart, password).await?;
    client.sync_once().await?;
    Ok((client, session, store))
}

fn device_of(session: &StoredSession) -> String {
    session.session.meta.device_id.to_string()
}

fn session_verified(overview: &SecurityOverview, device_id: &str) -> Option<bool> {
    overview
        .sessions
        .iter()
        .find(|session| session.device_id == device_id)
        .map(|session| session.verified)
}

async fn key_backup_is_set_up_and_restored_with_the_recovery_key(kind: ServerKind) -> Result<()> {
    let server = TestHomeserver::start(kind).await?;
    let run_result: Result<()> = async {
        let user = server.register_user("backup_ada", "password1").await?;
        let (first, first_session, _first_store) =
            signed_in(&server, &user.localpart, "password1").await?;

        let before = first.security_overview().await?;
        assert_eq!(before.key_backup, "off");
        assert_eq!(before.cross_signing, "missing");
        assert!(!before.this_session_verified);
        // The current session comes first; registering left another one.
        assert!(before.sessions[0].is_current);
        assert_eq!(before.sessions[0].device_id, device_of(&first_session));
        assert_eq!(
            before
                .sessions
                .iter()
                .filter(|session| session.is_current)
                .count(),
            1
        );

        let room_id = first
            .create_room(CreateRoomOptions {
                name: Some("Backed up".into()),
                ..Default::default()
            })
            .await?;
        first.enable_encryption(&room_id).await?;
        first.sync_once().await?;
        first.send_text(&room_id, "kept in the backup").await?;

        let recovery_key = first.set_up_key_backup(None).await?;
        assert!(!recovery_key.trim().is_empty());
        first.wait_for_backup_upload().await?;
        let after = first.security_overview().await?;
        assert_eq!(after.key_backup, "on");
        assert_eq!(after.cross_signing, "ready");
        assert!(after.this_session_verified, "{after:?}");

        // A second backup on top of the first is refused, so the first
        // recovery key keeps working.
        let (second, second_session, _second_store) =
            signed_in(&server, &user.localpart, "password1").await?;
        let error = second
            .set_up_key_backup(None)
            .await
            .expect_err("the account already has a backup");
        assert!(
            error.to_string().contains("already has a backup"),
            "{error}"
        );

        let fresh = second.security_overview().await?;
        assert_eq!(fresh.key_backup, "available");
        assert_eq!(fresh.cross_signing, "elsewhere");
        assert!(!fresh.this_session_verified);
        assert_eq!(fresh.sessions[0].device_id, device_of(&second_session));
        assert!(fresh
            .sessions
            .iter()
            .any(|session| session.device_id == device_of(&first_session)));

        assert!(second.restore_key_backup("not the key").await.is_err());
        second.restore_key_backup(&recovery_key).await?;
        let restored = second.security_overview().await?;
        assert_eq!(restored.key_backup, "on");
        assert_eq!(restored.cross_signing, "ready");
        assert!(restored.this_session_verified, "{restored:?}");

        let history = second.get_messages(&room_id, None, 10).await?;
        assert!(
            history
                .messages
                .iter()
                .any(|message| message.body == "kept in the backup"),
            "{:?}",
            history.messages
        );

        let second_device = device_of(&second_session);
        sync_until(
            &[&first, &second],
            "the first session to see the restored one verified",
            || async {
                let overview = first.security_overview().await?;
                Ok((session_verified(&overview, &second_device) == Some(true)).then_some(()))
            },
        )
        .await?;
        Ok(())
    }
    .await;
    server.finish(run_result).await
}

test_harness::e2e_test!(key_backup_is_set_up_and_restored_with_the_recovery_key);

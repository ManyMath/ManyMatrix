//! Local-only homeserver for the ManyMatrix.com showcase screenshots.
//!
//! Runs the embedded Tuwunel the test suite uses, on 127.0.0.1, with the
//! server name `example.org` (so the Matrix IDs in the pictures are invented
//! ones), federation off and a throwaway database directory. One application
//! service is configured so the capture script can create the example people
//! and post their messages with chosen timestamps (`?ts=`), which the
//! client-server API allows only for application services.
//!
//! Environment:
//! - `SHOWCASE_DB_DIR`   database directory (required, created if missing)
//! - `SHOWCASE_PORT`     TCP port on 127.0.0.1 (default 0, picks a free one)
//! - `SHOWCASE_AS_TOKEN` application service token (required)
//!
//! Prints `base_url=http://127.0.0.1:<port>`, `registration_token=<token>`
//! and then `ready` on stdout, and stops on SIGINT or SIGTERM.
//!
//! Run from testing/: `cargo run -p test-harness --bin showcase_homeserver`.

use std::{net::TcpListener, path::PathBuf, sync::Arc, time::Duration};

use anyhow::{bail, Context, Result};
use figment::providers::Serialized;
use tokio::signal::unix::{signal, SignalKind};
use tuwunel_core::config::Config;

const SERVER_NAME: &str = "example.org";
const REGISTRATION_TOKEN: &str = "showcase-local-registration-token";

#[tokio::main(flavor = "multi_thread", worker_threads = 2)]
async fn main() -> Result<()> {
    let db_dir = PathBuf::from(std::env::var("SHOWCASE_DB_DIR").context("SHOWCASE_DB_DIR")?);
    std::fs::create_dir_all(&db_dir)?;
    let as_token = std::env::var("SHOWCASE_AS_TOKEN").context("SHOWCASE_AS_TOKEN")?;
    let mut port: u16 = match std::env::var("SHOWCASE_PORT") {
        Ok(value) => value.parse().context("SHOWCASE_PORT")?,
        Err(_) => 0,
    };
    if port == 0 {
        port = TcpListener::bind("127.0.0.1:0")?.local_addr()?.port();
    }

    // The configuration the embedded test tier builds, plus the application
    // service. `Builder::start` has no hook for extra keys, so the start-up
    // below repeats what it does.
    let figment = tuwunel_embed::Builder::new(SERVER_NAME)
        .port(port)
        .registration_token(REGISTRATION_TOKEN)
        .build_figment(&db_dir)
        // Tuwunel appends an emoji to new users' display names by default.
        .merge(Serialized::default("new_user_displayname_suffix", ""))
        .merge(Serialized::default(
            "appservice",
            serde_json::json!({
                "showcase": {
                    "url": null,
                    "as_token": as_token,
                    "hs_token": format!("{as_token}-hs"),
                    "sender_localpart": "showcase-seeder",
                    "users": [{"exclusive": false, "regex": "@.*:example\\.org"}],
                }
            }),
        ));
    let config = Config::new(&figment).map_err(|e| anyhow::anyhow!("{e}"))?;
    let (_flame_guard, logger) =
        tuwunel::logging::init(&config).map_err(|e| anyhow::anyhow!("{e}"))?;
    let server = Arc::new(tuwunel_core::Server::new(
        config,
        Some(tokio::runtime::Handle::current()),
        logger,
    ));
    let services = tuwunel_router::start(&server)
        .await
        .map_err(|e| anyhow::anyhow!("{e}"))?;
    let run_services = services.clone();
    let run_handle = tokio::spawn(async move { tuwunel_router::run(&run_services).await });

    wait_for_port(port).await?;
    println!("base_url=http://127.0.0.1:{port}");
    println!("registration_token={REGISTRATION_TOKEN}");
    println!("ready");

    let mut interrupt = signal(SignalKind::interrupt())?;
    let mut terminate = signal(SignalKind::terminate())?;
    tokio::select! {
        _ = interrupt.recv() => {}
        _ = terminate.recv() => {}
    }

    // A client that just went away can leave a long poll open, which trips
    // Tuwunel's strict shutdown checks. The database is throwaway, so say so
    // and exit normally.
    server.shutdown().map_err(|e| anyhow::anyhow!("{e}"))?;
    let stopped = async {
        run_handle.await?.map_err(|e| anyhow::anyhow!("{e}"))?;
        tuwunel_router::stop(services)
            .await
            .map_err(|e| anyhow::anyhow!("{e}"))?;
        Result::<()>::Ok(())
    };
    if let Err(error) = stopped.await {
        eprintln!("homeserver stopped with pending work: {error}");
    }
    Ok(())
}

async fn wait_for_port(port: u16) -> Result<()> {
    for _ in 0..150 {
        if tokio::net::TcpStream::connect(("127.0.0.1", port))
            .await
            .is_ok()
        {
            return Ok(());
        }
        tokio::time::sleep(Duration::from_millis(200)).await;
    }
    bail!("the homeserver did not listen within 30 seconds")
}

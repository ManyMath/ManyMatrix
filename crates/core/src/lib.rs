mod client;
mod error;
mod session;
mod types;

#[cfg(not(target_family = "wasm"))]
pub use client::ClientOptions;
pub use client::ManyMatrixClient;
pub use client::SyncHealth;
pub use error::Error;
pub use session::StoredSession;
pub use types::{
    CreateRoomOptions, CustomEvent, IncomingVerification, LastMessage, MembershipChange,
    MessageEvent, OwnSession, PaginatedMessages, PaginatedThreadMessages, ReactionEvent,
    ReceiptEvent, RoomDetails, RoomInvite, RoomMemberProfile, RoomSummary, RoomVisibility,
    SasEmoji, SasEmojis, SecurityOverview, ServerCapabilities, ThreadSummary, VerificationStatus,
};

pub use matrix_sdk;

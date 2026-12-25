//! The phone's side of TerminalVibe. The desktop app serves an API on the local network (its `mobile.rs`); this crate
//! speaks it, keeps the connection alive, and hands Flutter values that are ready to be drawn.
//!
//! - [`pair`]: the code the desktop shows, and what is typed by hand
//! - [`link`]: one request to the desktop, over whichever of its addresses answers
//! - [`sync`]: what is polled, and only told when it changed
//! - [`chat`]: a thread's history as entries of a chat
//! - [`term`]: a terminal's live stream and its keys
//! - [`glass`]: the desktop's window, as pictures of what changed
//! - [`picture`]: the projects' logos, as something Flutter can show
//! - [`api`]: what Dart sees
pub mod api;
pub mod cache;
pub mod chat;
pub mod diff;
#[allow(clippy::all)]
mod frb_generated;
pub mod glass;
pub mod json;
pub mod link;
pub mod pair;
pub mod picture;
pub mod sync;
pub mod term;

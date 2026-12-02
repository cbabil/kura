//! Drive health for Settings (ADR-039): `GET /api/drives`. The helper runs
//! smartctl as root and decides which drive needs attention; its JSON is
//! passed on as it is.

use std::sync::Arc;

use axum::extract::State;
use axum::response::Response;
use kura_desktop_core::actions::Action;

use super::AppState;
use super::guard::{Authed, asked};

/// Every drive's health (administrators).
pub(super) async fn read(State(state): State<Arc<AppState>>, authed: Authed) -> Response {
    asked(&state, &authed, Action::ReadDrives, &()).await
}

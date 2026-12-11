//! Kura's own certificate authority, as the desktop hands it out (ADR-044).
//! `kura-desktop-cert` puts the root certificate and its fingerprint in the
//! state folder; the keys never come near this server.

use std::sync::Arc;

use axum::Json;
use axum::extract::State;
use axum::http::{HeaderValue, StatusCode, header};
use axum::response::{IntoResponse, Response};

use super::AppState;
use super::guard::{Authed, error};

/// A SHA-256 fingerprint as openssl prints it: 32 bytes in hex, with colons.
const FINGERPRINT_LEN: usize = 95;

/// `GET /ca.crt`: the root certificate, for anyone. It is public, and a
/// device has to fetch it before it can trust this server.
pub(super) async fn certificate(State(state): State<Arc<AppState>>) -> Response {
    match tokio::fs::read(state.state_dir.join("ca.crt")).await {
        Ok(pem) => (
            [
                (header::CONTENT_TYPE, HeaderValue::from_static("application/x-x509-ca-cert")),
                (header::CACHE_CONTROL, HeaderValue::from_static("no-store")),
            ],
            pem,
        )
            .into_response(),
        Err(_) => error(StatusCode::NOT_FOUND, "not_found"),
    }
}

/// `GET /api/authority`: the root's fingerprint, shown beside the download
/// so the owner can compare it with what their device says it trusts.
pub(super) async fn fingerprint(State(state): State<Arc<AppState>>, _authed: Authed) -> Response {
    let read = tokio::fs::read_to_string(state.state_dir.join("ca-fingerprint")).await;
    match read.as_deref().map(str::trim) {
        Ok(found) if is_fingerprint(found) => Json(serde_json::json!({ "fingerprint": found })).into_response(),
        _ => error(StatusCode::NOT_FOUND, "not_found"),
    }
}

/// Whether `text` is 32 hex pairs with colons between, and nothing else.
fn is_fingerprint(text: &str) -> bool {
    text.len() == FINGERPRINT_LEN
        && text.split(':').all(|pair| pair.len() == 2 && pair.bytes().all(|b| b.is_ascii_hexdigit()))
}

//! Kura's own certificate authority, as the desktop hands it out (ADR-044).
//! `kura-desktop-cert` puts the root certificate and its fingerprint in the
//! state folder; the keys never come near this server.

use std::sync::Arc;

use axum::Json;
use axum::extract::State;
use axum::http::{HeaderValue, StatusCode, header};
use axum::response::{IntoResponse, Response};

use super::AppState;
use super::guard::error;

/// A SHA-256 fingerprint as openssl prints it: 32 bytes in hex, with colons.
const FINGERPRINT_LEN: usize = 95;

/// Never kept by a browser: the authority can be made again.
const NO_STORE: [(header::HeaderName, HeaderValue); 1] =
    [(header::CACHE_CONTROL, HeaderValue::from_static("no-store"))];

/// `GET /ca.crt`: the root certificate, for anyone. It is public, and a
/// device has to fetch it before it can trust this server.
pub(super) async fn certificate(State(state): State<Arc<AppState>>) -> Response {
    match tokio::fs::read(state.state_dir.join("ca.crt")).await {
        Ok(pem) => {
            ([(header::CONTENT_TYPE, HeaderValue::from_static("application/x-x509-ca-cert")), NO_STORE[0].clone()], pem)
                .into_response()
        }
        Err(_) => error(StatusCode::NOT_FOUND, "not_found"),
    }
}

/// `GET /api/authority`: the root's fingerprint and the name its certificates
/// are for, for anyone: the hash of a public file, shown where the owner learns how to trust it (ADR-046) so
/// they can compare it with what the device's own screen says.
pub(super) async fn fingerprint(State(state): State<Arc<AppState>>) -> Response {
    let Some(found) = read_fingerprint(&state).await else { return error(StatusCode::NOT_FOUND, "not_found") };
    let mut said = serde_json::json!({ "fingerprint": found });
    // The name the certificate is for, which is no secret: the certificate says it
    if let Some(name) = host_name(&state).await {
        said["name"] = format!("{name}.local").into();
    }
    (NO_STORE, Json(said)).into_response()
}

/// The device's host name, when it is a plain one.
async fn host_name(state: &AppState) -> Option<String> {
    let read = tokio::fs::read_to_string(state.root.path("/proc/sys/kernel/hostname")).await.ok()?;
    let name = read.trim();
    let plain = !name.is_empty() && name.len() <= 63 && name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'-');
    plain.then(|| name.to_owned())
}

/// `GET /kura.mobileconfig`: the root certificate as an Apple profile, for
/// anyone. An iPhone installs a profile where it only shows a bare
/// certificate. Not signed: the phone says so, and the owner checks the
/// fingerprint instead.
pub(super) async fn profile(State(state): State<Arc<AppState>>) -> Response {
    let pem = tokio::fs::read_to_string(state.state_dir.join("ca.crt")).await.ok();
    let made = pem.as_deref().and_then(base64_of).zip(read_fingerprint(&state).await);
    match made {
        Some((der, print)) => (
            [(header::CONTENT_TYPE, HeaderValue::from_static("application/x-apple-aspen-config")), NO_STORE[0].clone()],
            apple_profile(&der, &print),
        )
            .into_response(),
        None => error(StatusCode::NOT_FOUND, "not_found"),
    }
}

/// The fingerprint `kura-desktop-cert` wrote, when it is one.
async fn read_fingerprint(state: &AppState) -> Option<String> {
    let read = tokio::fs::read_to_string(state.state_dir.join("ca-fingerprint")).await.ok()?;
    is_fingerprint(read.trim()).then(|| read.trim().to_owned())
}

/// The base64 between the lines of one PEM certificate, and nothing else:
/// it goes into the profile as it is.
fn base64_of(pem: &str) -> Option<String> {
    let mut lines = pem.lines().map(str::trim).filter(|l| !l.is_empty());
    (lines.next()? == "-----BEGIN CERTIFICATE-----").then_some(())?;
    let mut body: Vec<&str> = lines.collect();
    (body.pop()? == "-----END CERTIFICATE-----").then_some(())?;
    let der = body.concat();
    let plain = |b: u8| b.is_ascii_alphanumeric() || matches!(b, b'+' | b'/' | b'=');
    (!der.is_empty() && der.bytes().all(plain)).then_some(der)
}

/// An identifier shaped like a UUID from 16 bytes of the fingerprint's hex.
fn uuid_of(hex: &str) -> String {
    format!("{}-{}-{}-{}-{}", &hex[..8], &hex[8..12], &hex[12..16], &hex[16..20], &hex[20..32])
}

/// The profile for one root. Its identifiers come from the fingerprint, so
/// installing it again replaces it, and another Kura's sits beside it.
fn apple_profile(der: &str, fingerprint: &str) -> String {
    let hex: String = fingerprint.chars().filter(|c| *c != ':').map(|c| c.to_ascii_uppercase()).collect();
    let whole = uuid_of(&hex[..32]);
    // The certificate inside is another thing to the phone than the profile
    let back: String = hex[32..].chars().rev().collect();
    let inside = if back == hex[..32] { uuid_of(&format!("{}0", &back[..31])) } else { uuid_of(&back) };
    format!(
        r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>PayloadContent</key>
  <array>
    <dict>
      <key>PayloadCertificateFileName</key>
      <string>kura.cer</string>
      <key>PayloadContent</key>
      <data>{der}</data>
      <key>PayloadDisplayName</key>
      <string>Kura</string>
      <key>PayloadIdentifier</key>
      <string>local.kura.authority.{inside}</string>
      <key>PayloadType</key>
      <string>com.apple.security.root</string>
      <key>PayloadUUID</key>
      <string>{inside}</string>
      <key>PayloadVersion</key>
      <integer>1</integer>
    </dict>
  </array>
  <key>PayloadDescription</key>
  <string>Lets this device open Kura and its apps without a warning.</string>
  <key>PayloadDisplayName</key>
  <string>Kura</string>
  <key>PayloadIdentifier</key>
  <string>local.kura.authority.{whole}</string>
  <key>PayloadType</key>
  <string>Configuration</string>
  <key>PayloadUUID</key>
  <string>{whole}</string>
  <key>PayloadVersion</key>
  <integer>1</integer>
</dict>
</plist>
"#
    )
}

/// Whether `text` is 32 hex pairs with colons between, and nothing else.
fn is_fingerprint(text: &str) -> bool {
    text.len() == FINGERPRINT_LEN
        && text.split(':').all(|pair| pair.len() == 2 && pair.bytes().all(|b| b.is_ascii_hexdigit()))
}

//! Taking a renewed certificate without a restart (ADR-044).
//! `kura-desktop-cert` replaces the files and has systemd send SIGHUP;
//! connections made from then on get the new certificate, and nobody is
//! signed out.

use std::path::{Path, PathBuf};

use axum_server::tls_rustls::RustlsConfig;

/// Reads the certificate and key again. One that cannot be read is said
/// and the old one stays in use.
pub async fn reload(tls: &RustlsConfig, crt: &Path, key: &Path) {
    match tls.reload_from_pem_file(crt, key).await {
        Ok(()) => tracing::info!("certificate read again from {}", crt.display()),
        Err(e) => tracing::error!("the new certificate {} was not taken: {e}", crt.display()),
    }
}

/// SIGHUP, listened for from here on. Asked for first thing at startup:
/// until then the signal ends the process, and systemd may send it as soon
/// as the unit counts as started.
#[cfg(unix)]
pub type Hangups = Option<tokio::signal::unix::Signal>;
#[cfg(not(unix))]
pub type Hangups = ();

/// Starts listening for SIGHUP.
pub fn hangups() -> Hangups {
    #[cfg(unix)]
    {
        use tokio::signal::unix::{SignalKind, signal};
        signal(SignalKind::hangup())
            .inspect_err(|e| tracing::warn!("no SIGHUP ({e}): a renewed certificate needs a restart"))
            .ok()
    }
}

/// Reloads at every SIGHUP, for as long as the server runs.
#[cfg(unix)]
pub async fn on_hangup(hangups: Hangups, tls: RustlsConfig, crt: PathBuf, key: PathBuf) {
    let Some(mut hangups) = hangups else { return };
    while hangups.recv().await.is_some() {
        reload(&tls, &crt, &key).await;
    }
}

//! What an administrator may ask of the App Catalog (install, update,
//! remove), and why a request is refused before anything runs.

use serde::{Deserialize, Serialize};

use super::{App, MIN_PORT, TLS_PORTS};

/// One thing an administrator asks of the catalog.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "what", rename_all = "kebab-case", deny_unknown_fields)]
pub enum AppChange {
    Install {
        id: String,
        port: u16,
    },
    /// To the version this Kura ships.
    Update {
        id: String,
    },
    /// `data` also deletes what the app kept.
    Remove {
        id: String,
        data: bool,
    },
}

/// Why a change is refused before anything runs.
#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
pub enum InvalidAppChange {
    #[error("no such app in the catalog")]
    Unknown,
    #[error("already installed")]
    Installed,
    #[error("not installed")]
    NotInstalled,
    #[error("not a port from 1024 to 65535, or one another app has")]
    Port,
}

impl AppChange {
    /// The app the change is about.
    pub fn id(&self) -> &str {
        match self {
            Self::Install { id, .. } | Self::Update { id } | Self::Remove { id, .. } => id,
        }
    }

    /// "install", "update" or "remove", for the journal.
    pub fn name(&self) -> &'static str {
        match self {
            Self::Install { .. } => "install",
            Self::Update { .. } => "update",
            Self::Remove { .. } => "remove",
        }
    }

    /// The arguments of `kura-apps` for this change, given the catalog as
    /// it is now.
    ///
    /// # Errors
    /// An app that is not in the catalog, one installed twice or not at
    /// all, a port out of range, kept for HTTPS, or taken by another
    /// installed app.
    pub fn command(&self, apps: &[App]) -> Result<Vec<String>, InvalidAppChange> {
        let app = apps.iter().find(|a| a.template.id == self.id()).ok_or(InvalidAppChange::Unknown)?;
        let id = app.template.id.clone();
        match self {
            Self::Install { port, .. } => {
                if app.installed.is_some() {
                    return Err(InvalidAppChange::Installed);
                }
                let taken = |a: &App| {
                    a.installed.as_ref().is_some_and(|i| i.port == *port || a.template.fixed_ports.contains(port))
                };
                let kept = *port < MIN_PORT || TLS_PORTS.contains(port);
                if kept || app.template.fixed_ports.contains(port) || apps.iter().any(taken) {
                    return Err(InvalidAppChange::Port);
                }
                Ok(vec!["install".into(), id, port.to_string()])
            }
            _ if app.installed.is_none() => Err(InvalidAppChange::NotInstalled),
            Self::Update { .. } => Ok(vec!["update".into(), id]),
            Self::Remove { data, .. } => {
                let mut args = vec!["remove".to_owned(), id];
                args.extend(data.then(|| "data".to_owned()));
                Ok(args)
            }
        }
    }
}

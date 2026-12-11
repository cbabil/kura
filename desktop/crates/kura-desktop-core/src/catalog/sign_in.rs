//! The first sign-in Kura makes for an app (ADR-043). A template names the
//! user and which of its secrets is that user's password; `kura-apps` notes
//! in `/srv/apps/<id>/first-sign-in` that the app started on no data, so
//! the password took effect. Only then is there one to show.

use serde::{Deserialize, Serialize};

use super::{APPS, CATALOG, Template, valid_app_id};
use crate::root::SysRoot;

/// A template's `signIn`. The interface is told the user, never which
/// secret holds the password.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SignIn {
    pub user: String,
    #[serde(skip_serializing)]
    pub secret: String,
}

/// What an administrator is shown. Not `Debug`: it must not reach a log.
#[derive(Clone, PartialEq, Eq, Serialize)]
pub struct FirstSignIn {
    pub user: String,
    pub password: String,
}

/// Whether `kura-apps` noted that the app started with Kura's password.
pub(super) fn marked(root: &SysRoot, id: &str) -> bool {
    root.path(format!("{APPS}/{id}/first-sign-in")).is_file()
}

/// The first sign-in of an installed app: `None` for a name that is not
/// one, an app that is not installed, has no sign-in or no note, and a
/// secret that is not in its `secrets.env` (root's alone: only the helper
/// can read it).
pub fn first_sign_in(root: &SysRoot, id: &str) -> Option<FirstSignIn> {
    if !valid_app_id(id) || !marked(root, id) || !root.path(format!("{APPS}/{id}/.env")).is_file() {
        return None;
    }
    let facts = root.read(format!("{CATALOG}/{id}/app.json")).ok()?;
    let sign_in = serde_json::from_str::<Template>(&facts).ok().filter(|t| t.id == id)?.sign_in?;
    let secrets = root.read(format!("{APPS}/{id}/secrets.env")).ok()?;
    let key = format!("KURA_SECRET_{}=", sign_in.secret);
    let password = secrets.lines().find_map(|line| line.strip_prefix(&key)).filter(|p| !p.is_empty())?;
    Some(FirstSignIn { user: sign_in.user, password: password.to_owned() })
}

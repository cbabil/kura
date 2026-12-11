//! The arguments each action takes, as JSON on the wire. Every struct
//! refuses a field it does not know.

use serde::{Deserialize, Serialize};

#[cfg(doc)]
use super::Action;
use crate::containers::ContainerAction;

/// Arguments of [`Action::ControlContainer`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ContainerArgs {
    pub id: String,
    pub action: ContainerAction,
}

/// Arguments of [`Action::ChangeOwnPassword`]: the current password proves
/// it is the user, not just their open browser.
#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct OwnPasswordArgs {
    pub current: String,
    pub password: String,
}

/// Arguments of [`Action::ReadAppSignIn`]: the app, and the administrator's
/// own password, since a stored password is about to be shown.
#[derive(Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SignInArgs {
    pub id: String,
    pub current: String,
}

/// Arguments of [`Action::ContainerLogs`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct LogsArgs {
    pub id: String,
    pub lines: u32,
}

/// Arguments of [`Action::ReadJournal`], as the interface sends them; the
/// helper checks them (`JournalQuery::new`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct JournalArgs {
    pub lines: u32,
    /// "" for every unit.
    pub unit: String,
    /// -1 for every priority.
    pub priority: i32,
    /// "" or the cursor of the last entry already shown.
    pub after: String,
    /// Only the kernel's own messages. Left out when false, as `hours` is
    /// when 0, so a helper from before these two still takes the request
    /// while an update replaces both programs.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub kernel: bool,
    /// Only the last this many hours; 0 for no window.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub hours: u32,
}

fn is_zero(hours: &u32) -> bool {
    *hours == 0
}

/// What an update job does.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum UpdateKind {
    /// Refresh the package lists, so a new version shows.
    Check,
    /// Install everything that waits. Never restarts the machine.
    Install,
}

/// Arguments of [`Action::StartUpdate`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct UpdateArgs {
    pub what: UpdateKind,
}

/// How to switch the machine off.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum PowerKind {
    Restart,
    Shutdown,
}

/// Arguments of [`Action::Power`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PowerArgs {
    pub how: PowerKind,
}

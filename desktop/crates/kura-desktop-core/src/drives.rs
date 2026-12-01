//! Drive health as Settings shows it (ADR-039): the shape of `Drive` in
//! driveTypes.ts, what makes a drive need attention, and parsers for what
//! `smartctl --json` prints. The helper runs smartctl, as root; desktopd
//! only passes the answer on.

mod parse;

use serde::{Deserialize, Serialize};

pub use parse::{parse_drive, parse_scan};

/// The most drives read and shown.
pub const MAX_DRIVES: usize = 16;
/// The longest model name kept, in bytes.
pub const MAX_MODEL_BYTES: usize = 64;

/// A drive `smartctl --scan` found: what the helper hands back to smartctl.
/// Both parts are checked by [`parse_scan`], so neither can be an option.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Device {
    /// The device file, such as `/dev/nvme0` or `/dev/sda`.
    pub name: String,
    /// smartctl's device type (`-d`), such as `nvme` or `sat`.
    pub kind: String,
}

/// How a drive is attached, which decides the figures it can report.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum DriveKind {
    Nvme,
    Sata,
    Other,
}

/// Why a drive needs its owner's attention.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Attention {
    /// The drive's own overall check failed.
    Failed,
    /// An NVMe drive raised one of its critical warnings.
    CriticalWarning,
    /// The spare space is at or under the drive's own threshold.
    SpareLow,
    /// The drive could not read or write some of its data.
    MediaErrors,
}

/// One drive's health, as `Drive` in driveTypes.ts. A figure the drive does
/// not report is `None`, never zero. The serial number is left out.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Drive {
    /// The device's name without `/dev/`, such as `nvme0`.
    pub name: String,
    /// "" when the drive did not say.
    pub model: String,
    pub kind: DriveKind,
    /// Bytes.
    pub size: Option<u64>,
    /// The drive's own overall check.
    pub passed: Option<bool>,
    /// Life used; NVMe drives count past 100.
    pub wear_percent: Option<u8>,
    pub spare_percent: Option<u8>,
    /// The spare space under which the drive itself warns.
    pub spare_threshold: Option<u8>,
    pub temp_c: Option<i16>,
    pub power_on_hours: Option<u64>,
    pub unsafe_shutdowns: Option<u64>,
    pub media_errors: Option<u64>,
    /// Empty for a drive that is well, or that says nothing.
    pub attention: Vec<Attention>,
}

impl Drive {
    /// The reasons this drive needs attention, from its figures and
    /// `critical_warning`, an NVMe drive's warning bits.
    fn reasons(&self, critical_warning: Option<u64>) -> Vec<Attention> {
        let spare_low = matches!((self.spare_percent, self.spare_threshold), (Some(s), Some(t)) if s <= t);
        [
            (self.passed == Some(false), Attention::Failed),
            (critical_warning.is_some_and(|w| w != 0), Attention::CriticalWarning),
            (spare_low, Attention::SpareLow),
            (self.media_errors.is_some_and(|n| n > 0), Attention::MediaErrors),
        ]
        .into_iter()
        .filter_map(|(is, reason)| is.then_some(reason))
        .collect()
    }
}

#[cfg(test)]
mod tests;

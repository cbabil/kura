//! Drive health through `smartctl --json` (ADR-039): what the helper runs
//! and what it hands back. SMART needs root and the drives' device files,
//! which is why this is the helper's (its unit allows the drives, read
//! only). No request names a drive: the helper reads the drives smartctl's
//! own scan lists, by the names and types the scan gave, checked.

use std::path::PathBuf;
use std::process::Stdio;
use std::time::Duration;

use kura_desktop_core::drives::{Device, Drive, parse_drive, parse_scan};
use tokio::io::AsyncReadExt;

use crate::Fut;

/// smartctl is run by this path only.
pub const SMARTCTL: &str = "/usr/sbin/smartctl";
/// How long smartctl may take over one drive.
const TIMEOUT: Duration = Duration::from_secs(5);
/// How long all the drives together may take: under the time a call on the
/// bus waits for its answer.
const TOTAL: Duration = Duration::from_secs(20);
/// The most output read from one run.
const MAX_OUTPUT: u64 = 1 << 20;

/// The drives could not be read.
#[derive(Debug, Clone, PartialEq, Eq, thiserror::Error)]
#[error("drives: {0}")]
pub struct DrivesError(pub String);

/// The drives' health.
pub trait Drives: Send + Sync {
    /// Every drive that has SMART, each with what it reports. A drive that
    /// does not answer is listed with nothing known.
    ///
    /// # Errors
    /// Fails when the drives cannot be listed.
    fn read(&self) -> Fut<'_, Result<Vec<Drive>, DrivesError>>;
}

/// The drives through smartctl.
pub struct Smartctl {
    program: PathBuf,
    timeout: Duration,
    total: Duration,
}

impl Default for Smartctl {
    fn default() -> Self {
        Self::new(SMARTCTL)
    }
}

impl Smartctl {
    /// Runs `program` as smartctl.
    pub fn new(program: impl Into<PathBuf>) -> Self {
        Self { program: program.into(), timeout: TIMEOUT, total: TOTAL }
    }

    /// What one run prints. smartctl's exit status is not an error here: it
    /// is a set of flags about the drive's health, and the report is read
    /// either way.
    async fn run(&self, args: &[&str]) -> Result<Vec<u8>, DrivesError> {
        let failed = |e: &dyn std::fmt::Display| DrivesError(e.to_string());
        let mut child = tokio::process::Command::new(&self.program)
            .args(args)
            .env_clear()
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null())
            .kill_on_drop(true)
            .spawn()
            .map_err(|e| failed(&e))?;
        let stdout = child.stdout.take().ok_or_else(|| failed(&"no output"))?;
        let read = async {
            let mut out = Vec::new();
            stdout.take(MAX_OUTPUT).read_to_end(&mut out).await.map_err(|e| failed(&e))?;
            Ok(out)
        };
        // Past the time or the limit smartctl is stopped (kill_on_drop).
        tokio::time::timeout(self.timeout, read).await.map_err(|_| failed(&"no answer in time"))?
    }

    /// One drive's report, within `time`; a drive in standby is not woken
    /// for it. The scan does not open the drives and calls a SATA disk
    /// "scsi": given that type smartctl would not look for the SATA disk
    /// behind it, so for "scsi" it is left to find out itself.
    async fn drive(&self, device: &Device, time: Duration) -> Drive {
        let mut args = vec!["--json", "-i", "-H", "-A", "--nocheck=standby"];
        if device.kind != "scsi" {
            args.extend(["-d", &device.kind]);
        }
        args.push(&device.name);
        let report = tokio::time::timeout(time, self.run(&args)).await;
        parse_drive(device, &report.ok().and_then(Result::ok).unwrap_or_default())
    }

    /// Every drive the scan lists. Once the time for all of them is up, the
    /// drives not yet read are listed with nothing known, so one that hangs
    /// does not hide the others.
    async fn all(&self) -> Result<Vec<Drive>, DrivesError> {
        let end = tokio::time::Instant::now() + self.total;
        let devices = parse_scan(&self.run(&["--scan", "--json"]).await?);
        let mut drives = Vec::with_capacity(devices.len());
        for device in &devices {
            let left = end.saturating_duration_since(tokio::time::Instant::now());
            drives.push(self.drive(device, left).await);
        }
        Ok(drives)
    }
}

impl Drives for Smartctl {
    fn read(&self) -> Fut<'_, Result<Vec<Drive>, DrivesError>> {
        Box::pin(self.all())
    }
}

#[cfg(test)]
mod tests;

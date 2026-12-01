//! desktopd's own memory against its systemd limit (`MemoryMax`).
//!
//! A server without swap cannot push a service's own data out of memory, so
//! at the limit the kernel drops the program's code instead and reads it back
//! from the drive without end: the service crawls, the drive light never
//! goes out, and nothing is killed. Leaving before that point lets systemd
//! start a fresh process.

use std::path::{Component, Path};
use std::time::Duration;

use crate::root::SysRoot;

/// How often desktopd checks its memory.
pub const CHECK_EVERY: Duration = Duration::from_secs(60);
/// The share of the limit its own data may fill; the rest is for its code.
const PERCENT: u64 = 90;
const MIB: u64 = 1024 * 1024;

/// Memory in use against the limit, in bytes.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Usage {
    /// Memory the kernel cannot drop: the heap and stacks.
    pub anon: u64,
    /// The control group's `memory.max`.
    pub max: u64,
}

/// "95 of 96 MiB".
impl std::fmt::Display for Usage {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{} of {} MiB", self.anon / MIB, self.max / MIB)
    }
}

impl Usage {
    /// Whether too little of the limit is left for the program's code.
    pub fn over(&self) -> bool {
        self.anon >= self.max / 100 * PERCENT
    }
}

/// This process's use and limit, from its control group under `root`.
/// `None` without a limit or without cgroup v2 (a Mac, a container).
pub fn read(root: &SysRoot) -> Option<Usage> {
    let groups = root.read("/proc/self/cgroup").ok()?;
    let group = Path::new(groups.lines().find_map(|l| l.strip_prefix("0::/"))?);
    if !group.components().all(|c| matches!(c, Component::Normal(_))) {
        return None;
    }
    let dir = Path::new("/sys/fs/cgroup").join(group);
    let max = root.read(dir.join("memory.max")).ok()?.trim().parse().ok().filter(|max| *max > 0)?;
    let stat = root.read(dir.join("memory.stat")).ok()?;
    let anon = stat.lines().find_map(|l| l.strip_prefix("anon "))?.trim().parse().ok()?;
    Some(Usage { anon, max })
}

/// Resolves once the budget is spent, checking every `every`; never without
/// a limit.
pub async fn exceeded(root: SysRoot, every: Duration) -> Usage {
    let mut timer = tokio::time::interval(every);
    loop {
        timer.tick().await;
        if let Some(usage) = read(&root).filter(Usage::over) {
            return usage;
        }
    }
}

#[cfg(test)]
mod tests;

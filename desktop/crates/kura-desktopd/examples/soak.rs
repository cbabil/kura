//! Days of the stats sampler in minutes, to watch desktopd's memory.
//!
//! Does what `Sampler::step` does (read `/proc` on the blocking pool, list
//! units every fifth tick, record into the hub), but without waiting two
//! seconds between ticks and with a clock that moves two seconds each time,
//! so the history rings fill as they do over days. Prints resident memory
//! every three simulated hours. Linux only (it reads the live `/proc`):
//!
//! ```text
//! soak [ticks]                      # default 108000, which is 60 hours
//! ```
//!
//! Built with `--features soak-musl` it runs on the platform's own
//! allocator instead of desktopd's (ADR-038), to compare.

use std::sync::{Arc, Mutex};
use std::time::{Instant, SystemTime, UNIX_EPOCH};

use kura_desktop_core::lock;
use kura_desktop_core::root::SysRoot;
use kura_desktop_core::stats::collector::Collector;
use kura_desktop_core::stats::disks::Statvfs;
use kura_desktop_core::stats::sampler::StatsHub;
use kura_desktop_core::units::{StaticUnits, UnitSource};

#[cfg(not(feature = "soak-musl"))]
#[global_allocator]
static ALLOCATOR: mimalloc::MiMalloc = mimalloc::MiMalloc;

/// Simulated milliseconds per tick: the sampler's period.
const STEP_MS: i64 = 2000;
/// Units are listed every this many ticks, as in the sampler.
const UNITS_EVERY: u64 = 5;
/// Ticks between reports: three simulated hours.
const REPORT_EVERY: u64 = 5400;
const DEFAULT_TICKS: u64 = 108_000;

#[tokio::main]
async fn main() {
    let ticks = std::env::args().nth(1).and_then(|a| a.parse().ok()).unwrap_or(DEFAULT_TICKS);
    let root = SysRoot::default();
    let hub = StatsHub::new();
    let collector = Arc::new(Mutex::new(Collector::new(root.clone(), Box::new(Statvfs))));
    let units = units().await;
    let mut t = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_millis() as i64);
    println!("hours  resident_kb  anon_kb");
    for tick in 0..=ticks {
        if tick % REPORT_EVERY == 0 {
            let (resident, anon) = memory(&root);
            println!("{:5}  {resident:11}  {anon:7}", tick as i64 * STEP_MS / 3_600_000);
        }
        let collector = collector.clone();
        let read = tokio::task::spawn_blocking(move || lock(&collector).collect(t, Instant::now()));
        let listed = if tick % UNITS_EVERY == 0 { units.list().await.ok() } else { None };
        if let Ok(Ok((sample, procs))) = read.await {
            hub.record(sample, procs, listed);
        }
        t += STEP_MS;
    }
}

/// systemd on Linux, as desktopd lists it; nothing elsewhere.
async fn units() -> Arc<dyn UnitSource> {
    #[cfg(target_os = "linux")]
    if let Ok(units) = kura_desktop_core::units::systemd::SystemdUnits::connect().await {
        return Arc::new(units);
    }
    Arc::new(StaticUnits::default())
}

/// `VmRSS` and `RssAnon` of this process, in kB; zeros where there is no `/proc`.
fn memory(root: &SysRoot) -> (u64, u64) {
    let status = root.read("/proc/self/status").unwrap_or_default();
    let field = |key: &str| {
        status.lines().find_map(|l| l.strip_prefix(key)?.split_whitespace().next()?.parse().ok()).unwrap_or(0)
    };
    (field("VmRSS:"), field("RssAnon:"))
}

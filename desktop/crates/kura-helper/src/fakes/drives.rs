//! A stand-in for smartctl: the one drive of the NUC this was written for.

use std::sync::atomic::{AtomicBool, Ordering};

use kura_desktop_core::drives::{Device, Drive, parse_drive};

use crate::Fut;
use crate::drives::{Drives, DrivesError};

/// One NVMe drive with media errors; `down` makes the drives unreadable.
#[derive(Default)]
pub struct FakeDrives {
    pub down: AtomicBool,
}

impl Drives for FakeDrives {
    fn read(&self) -> Fut<'_, Result<Vec<Drive>, DrivesError>> {
        Box::pin(async {
            if self.down.load(Ordering::Relaxed) {
                return Err(DrivesError("down".into()));
            }
            let report = include_bytes!("../../../kura-desktop-core/src/drives/fixtures/nvme.json");
            Ok(vec![parse_drive(&Device { name: "/dev/nvme0".into(), kind: "nvme".into() }, report)])
        })
    }
}

//! Reads `smartctl --json`: the list of drives (`--scan`) and one drive's
//! report (`-i -H -A`). Whatever is missing or impossible is left out; a
//! drive is never refused for what it does not say.

use serde_json::Value;

use super::{Device, Drive, DriveKind, MAX_DRIVES, MAX_MODEL_BYTES};
use crate::containers::{clean, cut};

/// Temperatures outside this range are sensor noise.
const PLAUSIBLE_C: std::ops::RangeInclusive<i64> = -40..=150;
/// SATA attributes that count sectors the drive lost or cannot read:
/// reallocated, pending, uncorrectable.
const MEDIA_ERROR_IDS: [u64; 3] = [5, 197, 198];
/// SATA attributes that count power lost without warning.
const UNSAFE_SHUTDOWN_IDS: [u64; 2] = [174, 192];
/// SATA attributes whose value is the percentage of life left, by the name
/// smartctl gives them (vendors reuse the numbers for other things).
const LIFE_LEFT: [&str; 4] =
    ["SSD_Life_Left", "Media_Wearout_Indicator", "Wear_Leveling_Count", "Percent_Lifetime_Remain"];

/// True for a device file smartctl may be given: under `/dev/`, plain
/// characters only, no way up.
fn device_name(name: &str) -> bool {
    name.strip_prefix("/dev/").is_some_and(|rest| {
        !rest.is_empty()
            && rest.len() <= 64
            && rest.split('/').all(|part| !part.is_empty() && part.bytes().all(|b| b.is_ascii_alphanumeric()))
    })
}

/// True for a device type smartctl may be given after `-d`.
fn device_kind(kind: &str) -> bool {
    kind.len() <= 32
        && kind.starts_with(|c: char| c.is_ascii_alphanumeric())
        && kind.bytes().all(|b| b.is_ascii_alphanumeric() || matches!(b, b',' | b'+' | b'_' | b'-'))
}

/// The drives in the output of `smartctl --scan --json`, at most
/// [`MAX_DRIVES`]; an entry whose name or type is not plain is left out.
pub fn parse_scan(json: &[u8]) -> Vec<Device> {
    let root: Value = serde_json::from_slice(json).unwrap_or_default();
    let devices = root["devices"].as_array().map(Vec::as_slice).unwrap_or_default();
    devices
        .iter()
        .filter_map(|d| Some(Device { name: d["name"].as_str()?.to_owned(), kind: d["type"].as_str()?.to_owned() }))
        .filter(|d| device_name(&d.name) && device_kind(&d.kind))
        .take(MAX_DRIVES)
        .collect()
}

/// `value` as a whole number that fits `T`.
fn number<T: TryFrom<u64>>(value: &Value) -> Option<T> {
    T::try_from(value.as_u64()?).ok()
}

/// A percentage: 0 to 100.
fn percent(value: &Value) -> Option<u8> {
    number::<u8>(value).filter(|p| *p <= 100)
}

/// The SATA attribute numbered `id`.
fn attribute(table: &[Value], id: u64) -> Option<&Value> {
    table.iter().find(|a| a["id"].as_u64() == Some(id))
}

/// The health of `device` from the output of `smartctl --json -i -H -A`.
/// Output that is not smartctl's gives a drive with nothing known.
pub fn parse_drive(device: &Device, json: &[u8]) -> Drive {
    let root: Value = serde_json::from_slice(json).unwrap_or_default();
    let log = &root["nvme_smart_health_information_log"];
    let table = root["ata_smart_attributes"]["table"].as_array().map(Vec::as_slice).unwrap_or_default();
    let raw = |id: u64| attribute(table, id).and_then(|a| a["raw"]["value"].as_u64());
    let kind = match root["device"]["protocol"].as_str() {
        Some("NVMe") => DriveKind::Nvme,
        Some("ATA") => DriveKind::Sata,
        _ => DriveKind::Other,
    };
    let sata_wear = || {
        let left = table.iter().find(|a| a["name"].as_str().is_some_and(|n| LIFE_LEFT.contains(&n)))?;
        Some(100 - percent(&left["value"])?)
    };
    let sata_media_errors = || {
        let counts: Vec<u64> = MEDIA_ERROR_IDS.into_iter().filter_map(raw).collect();
        (!counts.is_empty()).then(|| counts.into_iter().fold(0, u64::saturating_add))
    };
    let model: String =
        clean(root["model_name"].as_str().unwrap_or_default()).chars().filter(|c| !c.is_control()).collect();
    let mut drive = Drive {
        name: device.name.trim_start_matches("/dev/").to_owned(),
        model: cut(&model, MAX_MODEL_BYTES),
        kind,
        size: root["user_capacity"]["bytes"].as_u64(),
        passed: root["smart_status"]["passed"].as_bool(),
        wear_percent: number(&log["percentage_used"]).or_else(sata_wear),
        spare_percent: percent(&log["available_spare"]),
        spare_threshold: percent(&log["available_spare_threshold"]),
        temp_c: root["temperature"]["current"].as_i64().filter(|c| PLAUSIBLE_C.contains(c)).map(|c| c as i16),
        power_on_hours: root["power_on_time"]["hours"].as_u64(),
        unsafe_shutdowns: log["unsafe_shutdowns"].as_u64().or_else(|| UNSAFE_SHUTDOWN_IDS.into_iter().find_map(raw)),
        media_errors: log["media_errors"].as_u64().or_else(sata_media_errors),
        attention: Vec::new(),
    };
    drive.attention = drive.reasons(log["critical_warning"].as_u64());
    drive
}

//! Temperature sensors, from `/sys/class/hwmon` and `/sys/class/thermal`
//! (millidegrees Celsius): each by name, and the hottest for the menu bar.

use std::path::{Path, PathBuf};

use serde::Serialize;

use crate::containers::{clean, cut};
use crate::root::SysRoot;

/// Readings outside this range are sensor noise and ignored (one ACPI zone
/// of a NUC reads -263 °C).
const PLAUSIBLE: std::ops::RangeInclusive<f64> = -40.0..=150.0;
/// The most sensors kept.
pub const MAX_SENSORS: usize = 64;
/// The longest sensor name kept, in bytes.
const MAX_NAME_BYTES: usize = 48;

/// A sensor's file and the name it is shown by.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SensorFile {
    pub name: String,
    pub path: PathBuf,
}

/// One sensor's reading, as `Sensor` in types.ts.
#[derive(Debug, Clone, PartialEq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Sensor {
    /// The chip and, where it names them, the sensor: "coretemp Core 0".
    pub name: String,
    pub temp_c: f64,
}

/// Every plausible reading among `sensors`, in their order.
pub fn read_all(sensors: &[SensorFile]) -> Vec<Sensor> {
    let reading = |s: &SensorFile| {
        let c = std::fs::read_to_string(&s.path).ok()?.trim().parse::<f64>().ok()? / 1000.0;
        PLAUSIBLE.contains(&c).then(|| Sensor { name: s.name.clone(), temp_c: super::round1(c) })
    };
    sensors.iter().filter_map(reading).collect()
}

/// The highest plausible reading in °C among `sensors`, or `None`.
pub fn read(sensors: &[SensorFile]) -> Option<f64> {
    read_all(sensors).into_iter().map(|s| s.temp_c).reduce(f64::max)
}

/// The first line of a small text file, cleaned for showing; "" without one.
fn word(path: &Path) -> String {
    let text = std::fs::read_to_string(path).unwrap_or_default();
    cut(clean(text.lines().next().unwrap_or_default()).trim(), MAX_NAME_BYTES)
}

/// The folders of `/sys/class/<class>` named `prefix` and a number, by number.
fn folders(root: &SysRoot, class: &str, prefix: &str) -> Vec<PathBuf> {
    let Ok(dirs) = std::fs::read_dir(root.path(format!("/sys/class/{class}"))) else { return Vec::new() };
    let number = |p: &PathBuf| p.file_name()?.to_str()?.strip_prefix(prefix)?.parse::<u32>().ok();
    let mut found: Vec<(u32, PathBuf)> = dirs.flatten().filter_map(|d| Some((number(&d.path())?, d.path()))).collect();
    found.sort();
    found.into_iter().map(|(_, path)| path).collect()
}

/// One hwmon chip's sensors: "chip label" where the chip labels them,
/// "chip" for its only sensor, "chip N" otherwise.
fn chip(dir: &Path, name: &str) -> Vec<SensorFile> {
    let Ok(entries) = std::fs::read_dir(dir) else { return Vec::new() };
    let number =
        |p: &PathBuf| p.file_name()?.to_str()?.strip_prefix("temp")?.strip_suffix("_input")?.parse::<u32>().ok();
    let mut inputs: Vec<(u32, PathBuf)> =
        entries.flatten().filter_map(|e| Some((number(&e.path())?, e.path()))).collect();
    inputs.sort();
    let alone = inputs.len() == 1;
    let named = |(n, path): (u32, PathBuf)| {
        let name = match word(&dir.join(format!("temp{n}_label"))) {
            label if !label.is_empty() => format!("{name} {label}"),
            _ if alone => name.to_owned(),
            _ => format!("{name} {n}"),
        };
        SensorFile { name, path }
    };
    inputs.into_iter().map(named).collect()
}

/// Finds the sensors once; they do not come and go at runtime. A thermal
/// zone that an hwmon chip of the same name already reports is left out,
/// at most [`MAX_SENSORS`] are kept, and no two share a name.
pub fn sensors(root: &SysRoot) -> Vec<SensorFile> {
    let mut found = Vec::new();
    let mut chips = Vec::new();
    for dir in folders(root, "hwmon", "hwmon") {
        let name = word(&dir.join("name"));
        let name = if name.is_empty() { "hwmon".to_owned() } else { name };
        found.extend(chip(&dir, &name));
        chips.push(name.replace('-', "_"));
    }
    for dir in folders(root, "thermal", "thermal_zone") {
        let name = word(&dir.join("type"));
        let name = if name.is_empty() { "thermal".to_owned() } else { name };
        if !chips.contains(&name.replace('-', "_")) && dir.join("temp").is_file() {
            found.push(SensorFile { name, path: dir.join("temp") });
        }
    }
    found.truncate(MAX_SENSORS);
    // Two drives or two zones of a kind share a name: the later ones get a
    // number, so each can be told apart.
    let mut seen = std::collections::HashMap::<String, u32>::new();
    for sensor in &mut found {
        let count = seen.entry(sensor.name.clone()).or_default();
        *count += 1;
        if *count > 1 {
            sensor.name = format!("{} ({count})", sensor.name);
        }
    }
    found
}

#[cfg(test)]
mod tests;

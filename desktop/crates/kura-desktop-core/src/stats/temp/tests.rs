use super::*;
use crate::stats::fixture::Fixture;

fn names(f: &Fixture) -> Vec<(String, f64)> {
    read_all(&sensors(&f.root())).into_iter().map(|s| (s.name, s.temp_c)).collect()
}

#[test]
fn takes_the_hottest_plausible_sensor() {
    let f = Fixture::full();
    assert_eq!(read(&sensors(&f.root())), Some(51.3));
    f.write("sys/class/hwmon/hwmon1/temp1_input", "200000\n");
    f.write("sys/class/hwmon/hwmon1/temp1_label", "60000\n");
    assert_eq!(read(&sensors(&f.root())), Some(51.3));
}

#[test]
fn none_without_sensors() {
    let f = Fixture::full();
    std::fs::remove_dir_all(f.dir.path().join("sys")).unwrap();
    assert_eq!(read(&sensors(&f.root())), None);
    assert_eq!(names(&f), []);
}

#[test]
fn a_chip_or_zone_without_a_name_still_shows() {
    let f = Fixture::full();
    // hwmon0 has no name file and two inputs (one unreadable); the zone no type
    assert_eq!(names(&f), [("hwmon 1".to_owned(), 51.3), ("thermal".to_owned(), 47.5)]);
}

/// The sensors of the NUC this was written for (2026-11-30).
fn nuc() -> Fixture {
    let f = Fixture::full();
    std::fs::remove_dir_all(f.dir.path().join("sys/class")).unwrap();
    let hwmon = |n: u32, name: &str, temps: &[(u32, &str, &str)]| {
        f.write(&format!("sys/class/hwmon/hwmon{n}/name"), &format!("{name}\n"));
        for (i, label, milli) in temps {
            f.write(&format!("sys/class/hwmon/hwmon{n}/temp{i}_input"), &format!("{milli}\n"));
            if !label.is_empty() {
                f.write(&format!("sys/class/hwmon/hwmon{n}/temp{i}_label"), &format!("{label}\n"));
            }
        }
    };
    hwmon(0, "acpitz", &[(1, "", "-263200"), (2, "", "39000")]);
    hwmon(1, "nvme", &[(1, "Composite", "33850"), (2, "Sensor 1", "33850"), (3, "Sensor 2", "35850")]);
    hwmon(2, "pch_cannonlake", &[(1, "", "35000")]);
    hwmon(3, "tps6598x", &[]);
    hwmon(5, "coretemp", &[(1, "Package id 0", "47000"), (2, "Core 0", "45000"), (3, "Core 1", "47000")]);
    for (n, kind, milli) in
        [(0, "acpitz", "-263200"), (1, "acpitz", "39000"), (2, "pch_cannonlake", "35000"), (4, "x86_pkg_temp", "47000")]
    {
        f.write(&format!("sys/class/thermal/thermal_zone{n}/type"), &format!("{kind}\n"));
        f.write(&format!("sys/class/thermal/thermal_zone{n}/temp"), &format!("{milli}\n"));
    }
    f
}

#[test]
fn every_sensor_is_listed_by_name_without_the_impossible_one_or_repeats() {
    let f = nuc();
    let expected = [
        ("acpitz 2", 39.0),
        ("nvme Composite", 33.9),
        ("nvme Sensor 1", 33.9),
        ("nvme Sensor 2", 35.9),
        ("pch_cannonlake", 35.0),
        ("coretemp Package id 0", 47.0),
        ("coretemp Core 0", 45.0),
        ("coretemp Core 1", 47.0),
        ("x86_pkg_temp", 47.0),
    ];
    assert_eq!(names(&f), expected.map(|(n, c)| (n.to_owned(), c)));
    assert_eq!(read(&sensors(&f.root())), Some(47.0));
    assert_eq!(
        serde_json::to_string(&read_all(&sensors(&f.root()))[0]).unwrap(),
        r#"{"name":"acpitz 2","tempC":39.0}"#
    );
}

#[test]
fn a_pis_zone_is_the_same_sensor_as_its_chip_and_names_are_kept_short_and_few() {
    let f = Fixture::full();
    std::fs::remove_dir_all(f.dir.path().join("sys/class")).unwrap();
    f.write("sys/class/hwmon/hwmon0/name", "cpu_thermal\n");
    f.write("sys/class/hwmon/hwmon0/temp1_input", "52300\n");
    f.write("sys/class/thermal/thermal_zone0/type", "cpu-thermal\n");
    f.write("sys/class/thermal/thermal_zone0/temp", "52300\n");
    assert_eq!(names(&f), [("cpu_thermal".to_owned(), 52.3)]);

    f.write("sys/class/hwmon/hwmon1/name", &format!("{}\u{1b}[31m\nsecond line\n", "x".repeat(100)));
    for i in 1..=80 {
        f.write(&format!("sys/class/hwmon/hwmon1/temp{i}_input"), "40000\n");
    }
    let all = sensors(&f.root());
    assert_eq!(all.len(), MAX_SENSORS);
    assert_eq!(all[1].name, format!("{} 1", "x".repeat(MAX_NAME_BYTES)));
    assert_eq!(all[2].name, format!("{} 2", "x".repeat(MAX_NAME_BYTES)), "in the order of their numbers");
}

#[test]
fn sensors_of_the_same_name_are_numbered_and_chips_come_in_their_own_order() {
    let f = Fixture::full();
    std::fs::remove_dir_all(f.dir.path().join("sys/class")).unwrap();
    for (n, milli) in [(2, "31000"), (10, "32000")] {
        f.write(&format!("sys/class/hwmon/hwmon{n}/name"), "nvme\n");
        f.write(&format!("sys/class/hwmon/hwmon{n}/temp1_input"), &format!("{milli}\n"));
        f.write(&format!("sys/class/hwmon/hwmon{n}/temp1_label"), "Composite\n");
    }
    f.write("sys/class/hwmon/hwmonX/temp1_input", "99000\n");
    assert_eq!(names(&f), [("nvme Composite".to_owned(), 31.0), ("nvme Composite (2)".to_owned(), 32.0)]);
}

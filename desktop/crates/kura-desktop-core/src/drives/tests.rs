use serde_json::json;

use super::*;

const SCAN: &[u8] = include_bytes!("fixtures/scan.json");
/// The NUC's Samsung 980 PRO on 2026-11-30, serial number replaced.
const NVME: &[u8] = include_bytes!("fixtures/nvme.json");
/// Written from smartctl's format, not read from a real drive.
const SATA: &[u8] = include_bytes!("fixtures/sata.json");

fn device(name: &str, kind: &str) -> Device {
    Device { name: name.into(), kind: kind.into() }
}

fn drive(value: serde_json::Value) -> Drive {
    parse_drive(&device("/dev/nvme0", "nvme"), value.to_string().as_bytes())
}

#[test]
fn the_scan_lists_the_devices() {
    assert_eq!(parse_scan(SCAN), [device("/dev/nvme0", "nvme")]);
    assert_eq!(parse_scan(b"not json"), []);
    assert_eq!(parse_scan(b"{}"), []);
}

#[test]
fn the_scan_keeps_only_names_that_cannot_be_options_and_a_bounded_number() {
    let scan = json!({"devices": [
        {"name": "/dev/sda", "type": "sat"},
        {"name": "-x", "type": "sat"},
        {"name": "/dev/../etc/shadow", "type": "sat"},
        {"name": "/dev/sdb", "type": "--all"},
        {"name": "/dev/sdc", "type": ""},
        {"name": "/dev/bus/0", "type": "megaraid,0"},
        {"name": "/dev/sdd"},
    ]});
    assert_eq!(
        parse_scan(scan.to_string().as_bytes()),
        [device("/dev/sda", "sat"), device("/dev/bus/0", "megaraid,0")]
    );
    let many: Vec<_> = (0..40).map(|i| json!({"name": format!("/dev/sd{i}"), "type": "sat"})).collect();
    assert_eq!(parse_scan(json!({"devices": many}).to_string().as_bytes()).len(), MAX_DRIVES);
}

#[test]
fn the_nucs_drive_passes_its_check_and_still_needs_attention() {
    let d = parse_drive(&device("/dev/nvme0", "nvme"), NVME);
    assert_eq!(
        d,
        Drive {
            name: "nvme0".into(),
            model: "Samsung SSD 980 PRO 250GB".into(),
            kind: DriveKind::Nvme,
            size: Some(250_059_350_016),
            passed: Some(true),
            wear_percent: Some(2),
            spare_percent: Some(97),
            spare_threshold: Some(10),
            temp_c: Some(33),
            power_on_hours: Some(6608),
            unsafe_shutdowns: Some(101),
            media_errors: Some(136),
            attention: vec![Attention::MediaErrors],
        }
    );
    let text = serde_json::to_string(&d).unwrap();
    assert!(text.contains(r#""wearPercent":2"#) && text.contains(r#""attention":["media_errors"]"#), "{text}");
    assert!(text.contains(r#""kind":"nvme""#) && text.contains(r#""tempC":33"#), "{text}");
    assert!(!text.contains("S000000000000"), "no serial number leaves the helper");
}

#[test]
fn a_sata_drive_is_read_from_its_attributes() {
    let d = parse_drive(&device("/dev/sda", "sat"), SATA);
    assert_eq!((d.name.as_str(), d.model.as_str(), d.kind), ("sda", "Example SSD 500GB", DriveKind::Sata));
    assert_eq!((d.passed, d.size), (Some(true), Some(500_107_862_016)));
    assert_eq!((d.wear_percent, d.spare_percent, d.spare_threshold), (Some(9), None, None));
    assert_eq!((d.temp_c, d.power_on_hours), (Some(29), Some(12345)));
    assert_eq!((d.unsafe_shutdowns, d.media_errors), (Some(7), Some(0)));
    assert_eq!(d.attention, []);
}

#[test]
fn sata_media_errors_are_reallocated_pending_and_uncorrectable_sectors() {
    let attr = |id: u64, raw: u64| json!({"id": id, "name": "x", "value": 100, "raw": {"value": raw}});
    let d = drive(
        json!({"device": {"protocol": "ATA"}, "ata_smart_attributes": {"table": [attr(5, 3), attr(197, 2), attr(198, 1), attr(9, 50)]}}),
    );
    assert_eq!((d.kind, d.media_errors, d.unsafe_shutdowns, d.wear_percent), (DriveKind::Sata, Some(6), None, None));
    assert_eq!(d.attention, [Attention::MediaErrors]);
    // a disk that reports none of the three says nothing about media errors
    let d = drive(json!({"device": {"protocol": "ATA"}, "ata_smart_attributes": {"table": [attr(9, 50)]}}));
    assert_eq!((d.media_errors, d.attention.len()), (None, 0));
}

#[test]
fn every_reason_for_attention_is_named() {
    let log = |log: serde_json::Value| {
        drive(json!({"smart_status": {"passed": false}, "nvme_smart_health_information_log": log}))
    };
    let d =
        log(json!({"critical_warning": 4, "available_spare": 10, "available_spare_threshold": 10, "media_errors": 1}));
    assert_eq!(
        d.attention,
        [Attention::Failed, Attention::CriticalWarning, Attention::SpareLow, Attention::MediaErrors]
    );
    let d = drive(json!({"nvme_smart_health_information_log":
        {"critical_warning": 0, "available_spare": 11, "available_spare_threshold": 10, "media_errors": 0}}));
    assert_eq!(d.attention, []);
    // spare without a threshold, or the reverse, decides nothing
    let d = drive(json!({"nvme_smart_health_information_log": {"available_spare": 0}}));
    assert_eq!(d.attention, []);
}

#[test]
fn a_drive_that_does_not_answer_is_listed_with_nothing_known() {
    for text in [&b"not json"[..], b"{}", b"[]", br#"{"smartctl":{"messages":[{"string":"open failed"}]}}"#] {
        let d = parse_drive(&device("/dev/sdb", "scsi"), text);
        assert_eq!(
            d,
            Drive {
                name: "sdb".into(),
                model: String::new(),
                kind: DriveKind::Other,
                size: None,
                passed: None,
                wear_percent: None,
                spare_percent: None,
                spare_threshold: None,
                temp_c: None,
                power_on_hours: None,
                unsafe_shutdowns: None,
                media_errors: None,
                attention: vec![],
            }
        );
    }
}

#[test]
fn impossible_and_oversized_values_are_dropped() {
    let d = drive(json!({
        "model_name": "x".repeat(500) + "\u{1b}[31m",
        "temperature": {"current": -263},
        "power_on_time": {"hours": -1},
        "nvme_smart_health_information_log": {"percentage_used": 255, "available_spare": 300},
    }));
    assert_eq!((d.temp_c, d.power_on_hours, d.spare_percent), (None, None, None));
    assert_eq!(d.wear_percent, Some(255), "NVMe counts wear past 100%");
    assert_eq!(d.model.len(), MAX_MODEL_BYTES);
    assert!(d.model.chars().all(|c| !c.is_control()));
    assert_eq!(drive(json!({"temperature": {"current": 151}})).temp_c, None);
    assert_eq!(drive(json!({"temperature": {"current": -40}})).temp_c, Some(-40));
}

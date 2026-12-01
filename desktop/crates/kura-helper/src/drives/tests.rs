use std::os::unix::fs::PermissionsExt;

use kura_desktop_core::drives::Attention;

use super::*;

const CORE: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../kura-desktop-core/src/drives/fixtures");

/// A script standing in for smartctl: it records each run's arguments,
/// answers a scan with the NUC's one drive, and runs `body` for a drive.
fn script(body: &str) -> (Smartctl, tempfile::TempDir) {
    script_with(&format!("cat {CORE}/scan.json"), body)
}

/// The same, answering a scan by running `scan`.
fn script_with(scan: &str, body: &str) -> (Smartctl, tempfile::TempDir) {
    let dir = tempfile::tempdir().unwrap();
    let (path, args) = (dir.path().join("smartctl"), dir.path().join("args"));
    // Written elsewhere, then copied by another program: Linux will not run
    // a file that any process has open for writing, and a test running
    // beside this one may be starting a program of its own just now.
    let text = dir.path().join("smartctl.txt");
    let scan = format!("if [ \"$1\" = --scan ]; then {scan}; exit 0; fi");
    std::fs::write(&text, format!("#!/bin/sh\necho \"$@\" >> {}\n{scan}\n{body}\n", args.display())).unwrap();
    assert!(std::process::Command::new("cp").arg(&text).arg(&path).status().unwrap().success());
    std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
    (Smartctl::new(path), dir)
}

#[tokio::test]
async fn reads_each_drive_the_scan_lists_by_the_scans_own_words() {
    // Exit status 64 is "the drive's error log has entries": still a report.
    let (smartctl, dir) = script(&format!("cat {CORE}/nvme.json; exit 64"));
    let drives = smartctl.read().await.unwrap();
    assert_eq!(drives.len(), 1);
    assert_eq!((drives[0].name.as_str(), drives[0].media_errors), ("nvme0", Some(136)));
    assert_eq!(drives[0].attention, [Attention::MediaErrors]);
    let args = std::fs::read_to_string(dir.path().join("args")).unwrap();
    assert_eq!(args, "--scan --json\n--json -i -H -A --nocheck=standby -d nvme /dev/nvme0\n");
}

#[tokio::test]
async fn a_drive_that_says_nothing_or_takes_too_long_is_listed_as_unknown() {
    for body in ["exit 2", "echo nonsense", "sleep 5"] {
        let (mut smartctl, _dir) = script(body);
        smartctl.timeout = Duration::from_millis(500);
        let drives = smartctl.read().await.unwrap();
        assert_eq!((drives.len(), drives[0].name.as_str(), drives[0].passed), (1, "nvme0", None), "{body}");
        assert!(drives[0].model.is_empty() && drives[0].attention.is_empty(), "{body}");
    }
}

#[tokio::test]
async fn without_smartctl_there_is_an_error_and_without_drives_an_empty_list() {
    let missing = Smartctl::new("/nonexistent-kura/smartctl");
    assert!(missing.read().await.unwrap_err().to_string().starts_with("drives: "));
    assert_eq!(Smartctl::default().program, PathBuf::from(SMARTCTL));

    let dir = tempfile::tempdir().unwrap();
    let (text, path) = (dir.path().join("s.txt"), dir.path().join("s"));
    std::fs::write(&text, "#!/bin/sh\necho '{\"devices\":[]}'\n").unwrap();
    assert!(std::process::Command::new("cp").arg(&text).arg(&path).status().unwrap().success());
    std::fs::set_permissions(&path, std::fs::Permissions::from_mode(0o755)).unwrap();
    assert_eq!(Smartctl::new(path).read().await.unwrap(), []);
}

#[tokio::test]
async fn a_sata_disk_the_scan_calls_scsi_is_left_for_smartctl_to_recognise() {
    let scan = r#"echo '{"devices":[{"name":"/dev/sda","type":"scsi"},{"name":"/dev/sdb","type":"sat"}]}'"#;
    let (smartctl, dir) = script_with(scan, &format!("cat {CORE}/sata.json"));
    let drives = smartctl.read().await.unwrap();
    assert_eq!((drives.len(), drives[0].media_errors, drives[0].wear_percent), (2, Some(0), Some(9)));
    let args = std::fs::read_to_string(dir.path().join("args")).unwrap();
    let expected = "--scan --json\n--json -i -H -A --nocheck=standby /dev/sda\n\
                    --json -i -H -A --nocheck=standby -d sat /dev/sdb\n";
    assert_eq!(args, expected);
}

#[tokio::test]
async fn when_the_time_for_all_is_up_the_rest_are_listed_as_unknown() {
    let scan = r#"echo '{"devices":[{"name":"/dev/sda","type":"sat"},{"name":"/dev/sdb","type":"sat"}]}'"#;
    let (mut smartctl, _dir) = script_with(scan, "sleep 5");
    smartctl.total = Duration::from_millis(300);
    let started = std::time::Instant::now();
    let drives = smartctl.read().await.unwrap();
    assert_eq!(drives.iter().map(|d| (d.name.as_str(), d.passed)).collect::<Vec<_>>(), [("sda", None), ("sdb", None)]);
    assert!(started.elapsed() < Duration::from_secs(3));
}

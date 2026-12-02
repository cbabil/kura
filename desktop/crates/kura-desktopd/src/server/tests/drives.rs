use super::*;

#[tokio::test]
async fn administrators_read_the_drives_health() {
    let app = TestApp::new();
    let cookie = app.sign_in("kura").await;
    let (code, drives) = status(&app, request("GET", "/api/drives", Some(&cookie), None)).await;
    assert_eq!((code, drives.as_array().map(Vec::len)), (200, Some(2)));
    let (well, worn) = (&drives[0], &drives[1]);
    assert_eq!(
        (well["name"].as_str(), well["kind"].as_str(), well["attention"].as_array().map(Vec::len)),
        (Some("sda"), Some("sata"), Some(0))
    );
    assert_eq!(
        (worn["model"].as_str(), worn["passed"].as_bool(), worn["mediaErrors"].as_u64(), worn["attention"][0].as_str()),
        (Some("Samsung SSD 980 PRO 250GB"), Some(true), Some(136), Some("media_errors"))
    );
    assert!(well["sparePercent"].is_null() && worn.get("serial").is_none());
}

#[tokio::test]
async fn the_drives_are_for_administrators_who_are_signed_in() {
    let app = TestApp::with_guests();
    let guest = app.sign_in("guest").await;
    for (cookie, code, error) in [(Some(guest.as_str()), 403, "admin"), (None, 401, "signed_out")] {
        let (got, body) = status(&app, request("GET", "/api/drives", cookie, None)).await;
        assert_eq!((got, body["error"].as_str()), (code, Some(error)));
    }
}

use axum::http::header;

use super::*;

const ROOT: &str = "-----BEGIN CERTIFICATE-----\nMIIB\n-----END CERTIFICATE-----\n";

#[tokio::test]
async fn kuras_certificate_is_handed_to_anyone_who_asks() {
    let app = TestApp::new();
    std::fs::write(app.state_dir.path().join("ca.crt"), ROOT).unwrap();
    // No session: a phone fetches it before it trusts anything
    let (res, body) = app.send(request("GET", "/ca.crt", None, None)).await;
    assert_eq!(res.status(), 200);
    assert_eq!(res.headers()[header::CONTENT_TYPE], "application/x-x509-ca-cert");
    assert_eq!(res.headers()[header::CACHE_CONTROL], "no-store");
    assert_eq!(body, ROOT);
}

#[tokio::test]
async fn without_an_authority_there_is_nothing_to_hand_out() {
    let app = TestApp::new();
    let (res, _) = app.send(request("GET", "/ca.crt", None, None)).await;
    assert_eq!(res.status(), 404);
    let (res, body) = app.send(request("GET", "/api/authority", None, None)).await;
    assert_eq!((res.status().as_u16(), json(&body)["error"].as_str()), (404, Some("not_found")));
}

#[tokio::test]
async fn its_fingerprint_is_told_to_anyone_who_asks() {
    let app = TestApp::new();
    let print = ["5F"; 32].join(":");
    std::fs::write(app.state_dir.path().join("ca-fingerprint"), format!("{print}\n")).unwrap();
    // No session: the page that explains how to trust Kura shows it (ADR-046)
    let (res, body) = app.send(request("GET", "/api/authority", None, None)).await;
    assert_eq!(res.status(), 200);
    assert_eq!(res.headers()[header::CACHE_CONTROL], "no-store");
    // With the name the certificate is for: someone who came by address is told to use it
    assert_eq!(json(&body), serde_json::json!({ "fingerprint": print, "name": "kura-nuc.local" }));
    // A name that is not a plain host name is left out
    for odd in ["", "a b", "<x>", &"a".repeat(64)] {
        app.fixture.write("proc/sys/kernel/hostname", odd);
        let (_, body) = app.send(request("GET", "/api/authority", None, None)).await;
        assert_eq!(json(&body), serde_json::json!({ "fingerprint": print }), "{odd}");
    }
    // Only what openssl prints is passed on
    for other in ["<script>", "AA:BB", &print.replace('F', "G")] {
        std::fs::write(app.state_dir.path().join("ca-fingerprint"), other).unwrap();
        assert_eq!(app.send(request("GET", "/api/authority", None, None)).await.0.status(), 404, "{other}");
    }
}

/// An authority in the state folder: its certificate and fingerprint.
fn authority(app: &TestApp, body: &str, byte: &str) {
    let pem = format!("-----BEGIN CERTIFICATE-----\n{body}\n-----END CERTIFICATE-----\n");
    std::fs::write(app.state_dir.path().join("ca.crt"), pem).unwrap();
    std::fs::write(app.state_dir.path().join("ca-fingerprint"), [byte; 32].join(":")).unwrap();
}

async fn profile(app: &TestApp) -> (u16, String) {
    let (res, body) = app.send(request("GET", "/kura.mobileconfig", None, None)).await;
    if res.status() == 200 {
        assert_eq!(res.headers()[header::CONTENT_TYPE], "application/x-apple-aspen-config");
        assert_eq!(res.headers()[header::CACHE_CONTROL], "no-store");
    }
    (res.status().as_u16(), body)
}

#[tokio::test]
async fn an_apple_profile_carries_the_certificate_for_anyone_who_asks() {
    let app = TestApp::new();
    authority(&app, "MIIBkTCB\n+wIJAKHB", "5F");
    let (status, body) = profile(&app).await;
    assert_eq!(status, 200);
    assert!(body.starts_with("<?xml version=\"1.0\" encoding=\"UTF-8\"?>"), "{body}");
    assert!(body.trim_end().ends_with("</plist>"));
    // The certificate's own bytes, as a root to trust
    assert!(body.contains("<data>MIIBkTCB+wIJAKHB</data>"), "{body}");
    assert!(body.contains("<string>com.apple.security.root</string>"));
    assert!(body.contains("<string>Configuration</string>"));
    assert_eq!(body.matches("<key>PayloadUUID</key>").count(), 2);
}

#[tokio::test]
async fn the_profile_is_the_same_for_one_certificate_and_another_for_another() {
    let app = TestApp::new();
    authority(&app, "MIIB", "5F");
    let first = profile(&app).await.1;
    assert_eq!(first, profile(&app).await.1);
    assert!(first.contains("<string>5F5F5F5F-5F5F-5F5F-5F5F-5F5F5F5F5F5F</string>"), "{first}");
    authority(&app, "MIIB", "A0");
    let second = profile(&app).await.1;
    assert!(second.contains("<string>A0A0A0A0-A0A0-A0A0-A0A0-A0A0A0A0A0A0</string>"));
    assert!(!second.contains("5F5F5F5F"));
    // The profile and what it carries are two things to a phone
    let ids: Vec<&str> =
        second.split("<key>PayloadUUID</key>").skip(1).map(|r| r.split("</string>").next().unwrap().trim()).collect();
    assert_ne!(ids[0], ids[1]);
    for id in ids {
        let shape: Vec<usize> = id.trim_start_matches("<string>").split('-').map(str::len).collect();
        assert_eq!(shape, [8, 4, 4, 4, 12], "{id}");
    }
}

#[tokio::test]
async fn no_profile_without_an_authority_or_from_a_file_that_is_not_a_certificate() {
    let app = TestApp::new();
    assert_eq!(profile(&app).await.0, 404);
    authority(&app, "MIIB", "5F");
    std::fs::remove_file(app.state_dir.path().join("ca-fingerprint")).unwrap();
    assert_eq!(profile(&app).await.0, 404);
    // Nothing but base64 goes into the profile
    for body in ["</data><string>x</string>", "", "MIIB\n-----BEGIN CERTIFICATE-----\nMIIB"] {
        authority(&app, body, "5F");
        assert_eq!(profile(&app).await.0, 404, "{body}");
    }
}

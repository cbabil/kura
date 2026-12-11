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
    let cookie = app.sign_in("kura").await;
    let (res, body) = app.send(request("GET", "/api/authority", Some(&cookie), None)).await;
    assert_eq!((res.status().as_u16(), json(&body)["error"].as_str()), (404, Some("not_found")));
}

#[tokio::test]
async fn its_fingerprint_is_told_to_those_signed_in() {
    let app = TestApp::new();
    let print = ["5F"; 32].join(":");
    std::fs::write(app.state_dir.path().join("ca-fingerprint"), format!("{print}\n")).unwrap();
    assert_eq!(app.send(request("GET", "/api/authority", None, None)).await.0.status(), 401);
    let cookie = app.sign_in("kura").await;
    let (res, body) = app.send(request("GET", "/api/authority", Some(&cookie), None)).await;
    assert_eq!(res.status(), 200);
    assert_eq!(json(&body), serde_json::json!({ "fingerprint": print }));
    // Only what openssl prints is passed on
    for other in ["<script>", "AA:BB", &print.replace('F', "G")] {
        std::fs::write(app.state_dir.path().join("ca-fingerprint"), other).unwrap();
        assert_eq!(app.send(request("GET", "/api/authority", Some(&cookie), None)).await.0.status(), 404, "{other}");
    }
}

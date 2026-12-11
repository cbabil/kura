use super::*;

fn change(cookie: &str, body: &str) -> Request<Body> {
    request("POST", "/api/catalog", Some(cookie), Some(body))
}

async fn app(app: &TestApp, cookie: &str, id: &str) -> serde_json::Value {
    let (code, seen) = status(app, request("GET", "/api/catalog", Some(cookie), None)).await;
    assert_eq!(code, 200, "{seen}");
    seen["apps"].as_array().unwrap().iter().find(|a| a["id"] == id).cloned().unwrap_or_default()
}

/// The names of every template in the repository, as the catalog sorts them.
fn shipped_names() -> Vec<String> {
    let catalog = concat!(env!("CARGO_MANIFEST_DIR"), "/../../../packages/os-desktop/catalog");
    let mut names: Vec<String> = std::fs::read_dir(catalog)
        .unwrap()
        .flatten()
        .filter_map(|folder| std::fs::read_to_string(folder.path().join("app.json")).ok())
        .map(|facts| serde_json::from_str::<serde_json::Value>(&facts).unwrap()["name"].as_str().unwrap().to_owned())
        .collect();
    names.sort_by_key(|name| name.to_lowercase());
    names
}

#[tokio::test]
async fn administrators_install_update_and_remove_what_kura_ships() {
    let test = TestApp::with_guests();
    let (admin, guest) = (test.sign_in("kura").await, test.sign_in("guest").await);
    let (_, seen) = status(&test, request("GET", "/api/catalog", Some(&admin), None)).await;
    let names: Vec<&str> = seen["apps"].as_array().unwrap().iter().map(|a| a["name"].as_str().unwrap()).collect();
    // Every template of the repository: one added there must be added to the development catalog too
    assert_eq!(names, shipped_names());
    assert!(names.contains(&"Jellyfin"));
    assert!(seen["job"].is_null());
    let gitea = app(&test, &admin, "gitea").await;
    let shipped = gitea["version"].as_str().unwrap().to_owned();
    assert_eq!(gitea["installed"]["version"], "1.22.0");
    assert_ne!(shipped, "1.22.0", "an update shows");
    assert_eq!((gitea["category"].as_str(), gitea["memoryMb"].as_u64()), (Some("tools"), Some(512)));

    assert_eq!(status(&test, change(&admin, r#"{"what":"install","id":"jellyfin","port":8096}"#)).await.0, 204);
    assert_eq!(app(&test, &admin, "jellyfin").await["installed"]["port"], 8096);
    assert_eq!(status(&test, change(&admin, r#"{"what":"update","id":"gitea"}"#)).await.0, 204);
    assert_eq!(app(&test, &admin, "gitea").await["installed"]["version"], shipped.as_str());
    assert_eq!(status(&test, change(&admin, r#"{"what":"remove","id":"gitea","data":false}"#)).await.0, 204);
    assert!(app(&test, &admin, "gitea").await["installed"].is_null());
    let (_, after) = status(&test, request("GET", "/api/catalog", Some(&admin), None)).await;
    assert_eq!(
        (after["job"]["state"].as_str(), after["job"]["output"][0].as_str()),
        (Some("done"), Some("kura-apps remove gitea"))
    );

    assert_eq!(status(&test, request("GET", "/api/catalog", Some(&guest), None)).await.1["error"], "admin");
    assert_eq!(status(&test, change(&guest, r#"{"what":"install","id":"syncthing","port":8384}"#)).await.0, 403);
    assert_eq!(status(&test, request("GET", "/api/catalog", None, None)).await.0, 401);
}

#[tokio::test]
async fn only_the_catalog_and_only_a_port_and_only_from_the_desktop() {
    let test = TestApp::new();
    let admin = test.sign_in("kura").await;
    let refused = [
        r#"{"what":"install","id":"nextcloud","port":8080}"#,
        r#"{"what":"install","id":"jellyfin","port":80}"#,
        r#"{"what":"install","id":"jellyfin","port":3003}"#,
        r#"{"what":"install","id":"gitea","port":3999}"#,
        r#"{"what":"install","id":"jellyfin","port":8096,"image":"evil"}"#,
        r#"{"what":"update","id":"jellyfin"}"#,
        r#"{"what":"exec","id":"jellyfin"}"#,
        "not json",
    ];
    for body in refused {
        assert_eq!(
            status(&test, change(&admin, body)).await,
            (400, serde_json::json!({ "error": "bad_request" })),
            "{body}"
        );
    }
    let mut forged = change(&admin, r#"{"what":"install","id":"jellyfin","port":8096}"#);
    forged.headers_mut().remove("x-kura-request");
    assert_eq!(status(&test, forged).await.0, 403);
    assert!(app(&test, &admin, "jellyfin").await["installed"].is_null());
}

fn sign_in(cookie: &str, body: &str) -> Request<Body> {
    request("POST", "/api/catalog/sign-in", Some(cookie), Some(body))
}

#[tokio::test]
async fn an_administrator_is_shown_the_first_sign_in_kura_made_for_an_app() {
    let test = TestApp::with_guests();
    let (admin, guest) = (test.sign_in("kura").await, test.sign_in("guest").await);
    assert_eq!(app(&test, &admin, "grafana").await["signIn"], serde_json::json!({ "user": "admin" }));
    assert_eq!(status(&test, change(&admin, r#"{"what":"install","id":"grafana","port":3010}"#)).await.0, 204);
    assert_eq!(app(&test, &admin, "grafana").await["installed"]["hasSignIn"], true);

    let right = r#"{"id":"grafana","current":"kura"}"#;
    let (code, shown) = status(&test, sign_in(&admin, right)).await;
    assert_eq!((code, shown["user"].as_str()), (200, Some("admin")));
    assert!(shown["password"].as_str().is_some_and(|p| p.len() >= 16));
    assert_eq!(status(&test, sign_in(&admin, r#"{"id":"grafana","current":"wrong"}"#)).await.0, 400);
    assert_eq!(status(&test, sign_in(&admin, r#"{"id":"gitea","current":"kura"}"#)).await.0, 404);
    assert_eq!(status(&test, sign_in(&admin, r#"{"id":"grafana"}"#)).await.0, 400);
    assert_eq!(status(&test, sign_in(&guest, right)).await.0, 403);
    assert_eq!(status(&test, request("POST", "/api/catalog/sign-in", None, Some(right))).await.0, 401);
    let mut forged = sign_in(&admin, right);
    forged.headers_mut().remove("x-kura-request");
    assert_eq!(status(&test, forged).await.0, 403);
}

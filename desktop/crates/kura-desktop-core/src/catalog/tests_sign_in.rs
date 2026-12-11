use super::*;

/// A catalog with Grafana, whose first password Kura makes, installed; and
/// Jellyfin, which has none.
fn fixture() -> (SysRoot, tempfile::TempDir) {
    let dir = tempfile::tempdir().unwrap();
    let write = |id: &str, more: &str| {
        let folder = dir.path().join(format!("usr/lib/kura/catalog/{id}"));
        std::fs::create_dir_all(&folder).unwrap();
        let json = format!(
            r#"{{"id":"{id}","name":"{id}","version":"1","port":3010,"fixedPorts":[],"homepage":"https://example.org","category":"tools","memoryMb":64{more}}}"#
        );
        std::fs::write(folder.join("app.json"), json).unwrap();
        let app = dir.path().join(format!("srv/apps/{id}"));
        std::fs::create_dir_all(&app).unwrap();
        std::fs::write(app.join(".env"), "KURA_PORT=3010\nKURA_VERSION=1\n").unwrap();
    };
    write("grafana", r#","secrets":["ADMIN"],"signIn":{"user":"admin","secret":"ADMIN"}"#);
    write("jellyfin", "");
    let app = dir.path().join("srv/apps/grafana");
    std::fs::write(app.join("secrets.env"), "KURA_SECRET_OTHER=00\nKURA_SECRET_ADMIN=c0ffee\n").unwrap();
    std::fs::write(app.join("first-sign-in"), "").unwrap();
    (SysRoot::new(dir.path()), dir)
}

fn app<'a>(apps: &'a [App], id: &str) -> &'a App {
    apps.iter().find(|a| a.template.id == id).unwrap()
}

#[test]
fn an_app_started_with_kuras_password_says_so_and_never_which_secret() {
    let (root, _dir) = fixture();
    let apps = read_apps(&root);
    let grafana = serde_json::to_value(app(&apps, "grafana")).unwrap();
    assert_eq!(grafana["signIn"], serde_json::json!({ "user": "admin" }), "the secret's name stays here");
    assert_eq!(grafana["installed"]["hasSignIn"], true);
    let jellyfin = serde_json::to_value(app(&apps, "jellyfin")).unwrap();
    assert!(jellyfin.get("signIn").is_none());
    assert_eq!(jellyfin["installed"]["hasSignIn"], false);
    assert!(!format!("{grafana}").contains("c0ffee"), "reading the catalog never reads a password");
}

#[test]
fn the_first_sign_in_is_the_user_and_the_password_kura_made() {
    let (root, _dir) = fixture();
    let found = first_sign_in(&root, "grafana").unwrap();
    assert_eq!((found.user.as_str(), found.password.as_str()), ("admin", "c0ffee"));
    assert_eq!(serde_json::to_value(&found).unwrap(), serde_json::json!({ "user": "admin", "password": "c0ffee" }));
}

#[test]
fn nothing_is_shown_without_the_note_the_secret_or_a_sound_name() {
    let (root, dir) = fixture();
    for id in ["jellyfin", "nextcloud", "../grafana", ""] {
        assert!(first_sign_in(&root, id).is_none(), "{id}");
    }
    let app_dir = dir.path().join("srv/apps/grafana");
    // Taken off with its data kept: not an installed app's sign-in any more
    let env = std::fs::read(app_dir.join(".env")).unwrap();
    std::fs::remove_file(app_dir.join(".env")).unwrap();
    assert!(first_sign_in(&root, "grafana").is_none());
    std::fs::write(app_dir.join(".env"), env).unwrap();
    assert!(first_sign_in(&root, "grafana").is_some());
    // Installed over data it already had: Kura's password is not the app's
    std::fs::remove_file(app_dir.join("first-sign-in")).unwrap();
    assert!(first_sign_in(&root, "grafana").is_none());
    assert_eq!(app(&read_apps(&root), "grafana").installed.as_ref().map(|i| i.has_sign_in), Some(false));
    std::fs::write(app_dir.join("first-sign-in"), "").unwrap();
    std::fs::write(app_dir.join("secrets.env"), "KURA_SECRET_OTHER=00\n").unwrap();
    assert!(first_sign_in(&root, "grafana").is_none());
}

#[test]
fn a_sign_in_with_more_than_a_user_and_a_secret_leaves_the_template_out() {
    let (root, dir) = fixture();
    let facts = dir.path().join("usr/lib/kura/catalog/grafana/app.json");
    let odd =
        std::fs::read_to_string(&facts).unwrap().replace(r#""secret":"ADMIN"}"#, r#""secret":"ADMIN","password":"x"}"#);
    std::fs::write(&facts, odd).unwrap();
    assert!(read_apps(&root).iter().all(|a| a.template.id != "grafana"));
}

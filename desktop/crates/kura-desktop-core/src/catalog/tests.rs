use super::*;

fn fixture() -> (SysRoot, tempfile::TempDir) {
    let dir = tempfile::tempdir().unwrap();
    let facts = |id: &str, name: &str, port: u16, fixed: &str| {
        let folder = dir.path().join(format!("usr/lib/kura/catalog/{id}"));
        std::fs::create_dir_all(&folder).unwrap();
        let json = format!(
            r#"{{"id":"{id}","name":"{name}","version":"1.2.3","port":{port},"fixedPorts":[{fixed}],"shared":[],"homepage":"https://example.org","category":"media","memoryMb":512}}"#
        );
        std::fs::write(folder.join("app.json"), json).unwrap();
    };
    facts("jellyfin", "Jellyfin", 8096, "");
    facts("adguard-home", "AdGuard Home", 3000, "53,5353");
    facts("gitea", "Gitea", 3003, "");
    // Not templates: a folder that is not its id, facts that are not JSON, a name that is no id.
    facts("other", "Other", 4000, "");
    std::fs::rename(dir.path().join("usr/lib/kura/catalog/other"), dir.path().join("usr/lib/kura/catalog/renamed"))
        .unwrap();
    std::fs::create_dir_all(dir.path().join("usr/lib/kura/catalog/broken")).unwrap();
    std::fs::write(dir.path().join("usr/lib/kura/catalog/broken/app.json"), "{").unwrap();
    std::fs::create_dir_all(dir.path().join("usr/lib/kura/catalog/Bad Name")).unwrap();
    let app = dir.path().join("srv/apps/gitea");
    std::fs::create_dir_all(&app).unwrap();
    std::fs::write(app.join(".env"), "KURA_PORT=3999\nKURA_DATA=/srv/apps/gitea/data\nKURA_VERSION=1.0.0\n").unwrap();
    (SysRoot::new(dir.path()), dir)
}

#[test]
fn reads_the_templates_and_what_is_installed() {
    let (root, _dir) = fixture();
    let apps = read_apps(&root);
    let seen: Vec<(&str, Option<u16>)> =
        apps.iter().map(|a| (a.template.id.as_str(), a.installed.as_ref().map(|i| i.port))).collect();
    assert_eq!(seen, [("adguard-home", None), ("gitea", Some(3999)), ("jellyfin", None)], "by name, bad ones left out");
    assert_eq!(apps[1].installed.as_ref().unwrap().version, "1.0.0");
    assert_eq!(apps[0].template.fixed_ports, [53, 5353]);
    let json = serde_json::to_value(&apps[1]).unwrap();
    assert_eq!(
        (json["id"].as_str(), json["fixedPorts"].is_array(), json["installed"]["port"].as_u64()),
        (Some("gitea"), true, Some(3999))
    );
    assert_eq!(read_apps(&SysRoot::new("/nonexistent")), [], "no catalog is an empty one");
}

#[test]
fn ids_are_plain_names() {
    for good in ["gitea", "home-assistant", "a1"] {
        assert!(valid_app_id(good), "{good}");
    }
    for bad in ["", "a", "Gitea", "1app", "-app", "a/b", "..", "a b", &"a".repeat(32)] {
        assert!(!valid_app_id(bad), "{bad:?}");
    }
}

#[test]
fn a_change_becomes_the_root_commands_arguments() {
    let (root, _dir) = fixture();
    let apps = read_apps(&root);
    let change = |json: &str| serde_json::from_str::<AppChange>(json).unwrap().command(&apps);
    assert_eq!(change(r#"{"what":"install","id":"jellyfin","port":8096}"#).unwrap(), ["install", "jellyfin", "8096"]);
    assert_eq!(change(r#"{"what":"update","id":"gitea"}"#).unwrap(), ["update", "gitea"]);
    assert_eq!(change(r#"{"what":"remove","id":"gitea","data":false}"#).unwrap(), ["remove", "gitea"]);
    assert_eq!(change(r#"{"what":"remove","id":"gitea","data":true}"#).unwrap(), ["remove", "gitea", "data"]);

    use InvalidAppChange as No;
    let refused = [
        (r#"{"what":"install","id":"plex","port":8080}"#, No::Unknown),
        (r#"{"what":"install","id":"renamed","port":8080}"#, No::Unknown),
        (r#"{"what":"install","id":"gitea","port":3003}"#, No::Installed),
        (r#"{"what":"install","id":"jellyfin","port":80}"#, No::Port),
        (r#"{"what":"install","id":"jellyfin","port":3999}"#, No::Port),
        (r#"{"what":"install","id":"jellyfin","port":30443}"#, No::Port),
        (r#"{"what":"install","id":"jellyfin","port":30542}"#, No::Port),
        (r#"{"what":"install","id":"adguard-home","port":5353}"#, No::Port),
        (r#"{"what":"update","id":"jellyfin"}"#, No::NotInstalled),
        (r#"{"what":"remove","id":"jellyfin","data":true}"#, No::NotInstalled),
    ];
    for (json, why) in refused {
        assert_eq!(change(json), Err(why), "{json}");
    }
    for bad in [
        r#"{"what":"install","id":"jellyfin","port":70000}"#,
        r#"{"what":"install","id":"jellyfin","port":"8096; id"}"#,
        r#"{"what":"install","id":"jellyfin","port":8096,"image":"evil"}"#,
        r#"{"what":"start","id":"jellyfin"}"#,
        r#"{"what":"remove","id":"gitea"}"#,
    ] {
        assert!(serde_json::from_str::<AppChange>(bad).is_err(), "{bad}");
    }
    let update: AppChange = serde_json::from_str(r#"{"what":"update","id":"gitea"}"#).unwrap();
    assert_eq!((update.id(), update.name()), ("gitea", "update"));
}

#[test]
fn a_template_says_its_kind_and_needs_and_one_of_no_known_kind_is_left_out() {
    let (root, dir) = fixture();
    let write = |id: &str, more: &str| {
        let folder = dir.path().join(format!("usr/lib/kura/catalog/{id}"));
        std::fs::create_dir_all(&folder).unwrap();
        let json = format!(r#"{{"id":"{id}","name":"Zz {id}","version":"1","port":5000,"fixedPorts":[]{more}}}"#);
        std::fs::write(folder.join("app.json"), json).unwrap();
    };
    write("photos-app", r#","homepage":"https://example.org","category":"photos","memoryMb":4096"#);
    write("games-app", r#","homepage":"https://example.org","category":"games","memoryMb":64"#);
    write("no-kind", r#","homepage":"https://example.org","memoryMb":64"#);
    write("odd-link", r#","homepage":"javascript:alert(1)","category":"tools","memoryMb":64"#);
    let apps = read_apps(&root);
    let found = apps.iter().find(|a| a.template.id == "photos-app").expect("a sound template");
    assert_eq!((found.template.category, found.template.memory_mb), (Category::Photos, 4096));
    for left_out in ["games-app", "no-kind", "odd-link"] {
        assert!(apps.iter().all(|a| a.template.id != left_out), "{left_out}");
    }
    let json = serde_json::to_value(found).unwrap();
    assert_eq!((json["category"].as_str(), json["memoryMb"].as_u64()), (Some("photos"), Some(4096)));
}

#[test]
fn an_apps_https_port_is_read_when_it_is_one_kura_gives() {
    let (root, dir) = fixture();
    let env = dir.path().join("srv/apps/gitea/.env");
    let conf = dir.path().join("var/lib/kura/proxy/nginx.conf");
    std::fs::create_dir_all(conf.parent().unwrap()).unwrap();
    let proxy =
        "http {\n    server {\n        listen 30443 ssl;\n    }\n    server {\n        listen 443 ssl;\n    }\n}\n";
    std::fs::write(&conf, proxy).unwrap();
    let port = |tls: &str| {
        std::fs::write(&env, format!("KURA_PORT=3999\nKURA_VERSION=1.0.0\n{tls}")).unwrap();
        let apps = read_apps(&root);
        let gitea = apps.iter().find(|a| a.template.id == "gitea").unwrap();
        (gitea.installed.as_ref().unwrap().tls_port, serde_json::to_value(gitea).unwrap())
    };
    let (seen, json) = port("KURA_TLS_PORT=30443\n");
    assert_eq!((seen, json["installed"]["tlsPort"].as_u64()), (Some(30443), Some(30443)));
    let (seen, json) = port("");
    assert_eq!(seen, None);
    assert!(json["installed"].get("tlsPort").is_none(), "left out, not null");
    for bad in ["KURA_TLS_PORT=443\n", "KURA_TLS_PORT=30543\n", "KURA_TLS_PORT=x\n", "KURA_TLS_PORT=\n"] {
        assert_eq!(port(bad).0, None, "{bad:?}");
    }
    // A port the proxy does not answer is not offered: another one, or no proxy
    assert_eq!(port("KURA_TLS_PORT=30444\n").0, None);
    std::fs::remove_file(&conf).unwrap();
    assert_eq!(port("KURA_TLS_PORT=30443\n").0, None, "the proxy does not run");
}

#[test]
fn a_template_says_whether_it_works_over_https() {
    let facts = |more: &str| {
        format!(
            r#"{{"id":"a1","name":"A","version":"1","port":3000,"fixedPorts":[],"homepage":"https://example.org","category":"tools","memoryMb":64{more}}}"#
        )
    };
    assert!(!serde_json::from_str::<Template>(&facts("")).unwrap().https);
    let yes: Template = serde_json::from_str(&facts(r#","https":true"#)).unwrap();
    assert!(yes.https);
    assert_eq!(serde_json::to_value(&yes).unwrap()["https"], true);
}

#[test]
fn a_template_says_when_it_is_reached_over_https_only() {
    let facts = |more: &str| {
        format!(
            r#"{{"id":"a1","name":"A","version":"1","port":3000,"fixedPorts":[],"homepage":"https://example.org","category":"tools","memoryMb":64{more}}}"#
        )
    };
    let no: Template = serde_json::from_str(&facts(r#","https":true"#)).unwrap();
    assert!(!no.https_only);
    assert!(serde_json::to_value(&no).unwrap().get("httpsOnly").is_none());
    let only: Template = serde_json::from_str(&facts(r#","https":true,"httpsOnly":true"#)).unwrap();
    assert!(only.https_only);
    assert_eq!(serde_json::to_value(&only).unwrap()["httpsOnly"], true);
}

//! The development stand-in for the App Catalog: the templates Kura ships,
//! and "jobs" that are done as soon as they start and only write or take
//! away the `.env` that says an app is installed. No container is started.

use std::path::PathBuf;
use std::sync::Mutex;

use kura_desktop_core::catalog::{APPS, CATALOG, PROXY_CONF, TLS_PORTS, Template};
use kura_desktop_core::lock;
use kura_desktop_core::updates::JobState;
use kura_helper::Fut;
use kura_helper::apps::Apps;

/// The facts of the shipped templates, from the repository itself.
const TEMPLATES: &[&str] = &[
    include_str!("../../../../../../packages/os-desktop/catalog/adguard-home/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/audiobookshelf/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/freshrss/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/gitea/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/grafana/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/home-assistant/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/immich/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/jellyfin/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/kavita/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/mealie/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/memos/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/navidrome/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/nextcloud/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/ntfy/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/paperless-ngx/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/stirling-pdf/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/syncthing/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/uptime-kuma/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/vaultwarden/app.json"),
    include_str!("../../../../../../packages/os-desktop/catalog/vikunja/app.json"),
];

/// The first password of every app in development: nothing is started, so
/// it opens nothing.
const DEV_PASSWORD: &str = "development-only-0000";

/// Applies the catalog's changes to the files under `root`.
pub struct DevApps {
    root: PathBuf,
    /// What the last job was asked.
    last: Mutex<Option<Vec<String>>>,
}

impl DevApps {
    /// Puts the catalog under `root`, with Gitea installed in an older
    /// version so an update shows.
    ///
    /// # Errors
    /// Fails when the files cannot be written.
    pub fn new(root: PathBuf) -> std::io::Result<Self> {
        let apps = Self { root, last: Mutex::new(None) };
        for facts in TEMPLATES {
            let template: Template = serde_json::from_str(facts)?;
            let folder = apps.at(CATALOG).join(&template.id);
            std::fs::create_dir_all(&folder)?;
            std::fs::write(folder.join("app.json"), facts)?;
        }
        apps.write_env("gitea", "3003", "1.22.0", None)?;
        Ok(apps)
    }

    fn at(&self, device: &str) -> PathBuf {
        self.root.join(device.trim_start_matches('/'))
    }

    fn write_env(&self, id: &str, port: &str, version: &str, tls: Option<u16>) -> std::io::Result<()> {
        let folder = self.at(APPS).join(id);
        std::fs::create_dir_all(&folder)?;
        if let Some(port) = tls {
            // As the proxy's command leaves it: the port is one it answers
            use std::io::Write;
            let conf = self.at(PROXY_CONF);
            std::fs::create_dir_all(conf.parent().unwrap_or(&self.root))?;
            let mut conf = std::fs::OpenOptions::new().create(true).append(true).open(conf)?;
            writeln!(conf, "listen {port} ssl;")?;
        }
        let tls = tls.map(|p| format!("KURA_TLS_PORT={p}\n")).unwrap_or_default();
        std::fs::write(folder.join(".env"), format!("KURA_PORT={port}\nKURA_VERSION={version}\n{tls}"))
    }

    /// What `kura-apps` leaves for an app whose first password Kura makes:
    /// the password and the note that the app started with it.
    fn make_sign_in(&self, id: &str) -> std::io::Result<()> {
        let facts = std::fs::read_to_string(self.at(CATALOG).join(id).join("app.json"))?;
        let Some(sign_in) = serde_json::from_str::<Template>(&facts)?.sign_in else { return Ok(()) };
        let folder = self.at(APPS).join(id);
        std::fs::write(folder.join("secrets.env"), format!("KURA_SECRET_{}={DEV_PASSWORD}\n", sign_in.secret))?;
        std::fs::write(folder.join("first-sign-in"), "")
    }

    fn apply(&self, args: &[String]) -> std::io::Result<()> {
        let (what, id) = (args.first().map_or("", String::as_str), args.get(1).map_or("", String::as_str));
        let env = self.at(APPS).join(id).join(".env");
        // The version the catalog has, and the HTTPS port of a template
        // that takes one: its own of the range, by its place in the catalog
        let shipped = || -> std::io::Result<(String, Option<u16>)> {
            let facts = std::fs::read_to_string(self.at(CATALOG).join(id).join("app.json"))?;
            let template = serde_json::from_str::<Template>(&facts)?;
            let place = TEMPLATES.iter().position(|t| *t == facts).unwrap_or(0);
            let tls = template.https.then(|| TLS_PORTS.start() + u16::try_from(place).unwrap_or(0));
            Ok((template.version, tls))
        };
        match what {
            "install" => {
                let (version, tls) = shipped()?;
                self.write_env(id, args.get(2).map_or("", String::as_str), &version, tls)?;
                self.make_sign_in(id)
            }
            "update" => {
                let old = std::fs::read_to_string(&env)?;
                let port = old.lines().find_map(|l| l.strip_prefix("KURA_PORT=")).unwrap_or("");
                let (version, tls) = shipped()?;
                self.write_env(id, port, &version, tls)
            }
            _ => std::fs::remove_file(env),
        }
    }
}

impl Apps for DevApps {
    fn start(&self, args: Vec<String>) -> Fut<'_, Result<(), String>> {
        let done = self.apply(&args).map_err(|e| e.to_string());
        *lock(&self.last) = Some(args);
        Box::pin(async move { done })
    }

    fn job_state(&self) -> Fut<'_, Option<JobState>> {
        let ran = lock(&self.last).is_some();
        Box::pin(async move { ran.then_some(JobState::Done) })
    }

    fn job_output(&self) -> Fut<'_, Vec<String>> {
        let lines = lock(&self.last).as_ref().map(|args| {
            vec![format!("kura-apps {}", args.join(" ")), "Done (development: nothing was started).".to_owned()]
        });
        Box::pin(async move { lines.unwrap_or_default() })
    }
}

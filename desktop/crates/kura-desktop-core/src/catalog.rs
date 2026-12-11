//! The App Catalog (ADR-032): the templates Kura ships in
//! `/usr/lib/kura/catalog/<id>/`, which of them are installed in
//! `/srv/apps/<id>/`, and the three things an administrator may ask for.
//! The root command `kura-apps` does them and checks everything again.

mod change;
mod sign_in;
#[cfg(test)]
mod tests;
#[cfg(test)]
mod tests_sign_in;

use serde::{Deserialize, Serialize};

use crate::root::SysRoot;
use crate::updates::Job;

pub use change::{AppChange, InvalidAppChange};
pub use sign_in::{FirstSignIn, SignIn, first_sign_in};

/// Where the templates are.
pub const CATALOG: &str = "/usr/lib/kura/catalog";
/// Where installed apps are.
pub const APPS: &str = "/srv/apps";
/// The lowest port an app may be given (below are the system's own).
pub const MIN_PORT: u16 = 1024;
/// The ports HTTPS for apps hands out (ADR-045); none of them can be an
/// app's own. The same range as `kura-apps` and the firewall have.
pub const TLS_PORTS: std::ops::RangeInclusive<u16> = 30443..=30542;
/// The proxy's configuration as `kura-proxy-conf` put it in place; absent
/// while the proxy does not run.
pub const PROXY_CONF: &str = "/var/lib/kura/proxy/nginx.conf";

/// A template's facts, as its `app.json` holds them.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Template {
    pub id: String,
    pub name: String,
    /// The version of the app this Kura installs.
    pub version: String,
    /// The port proposed for its page.
    pub port: u16,
    /// Ports it also needs, which cannot be chosen (DNS, file sync).
    pub fixed_ports: Vec<u16>,
    /// Folders under its data folder the administrators fill themselves.
    #[serde(default)]
    pub shared: Vec<String>,
    pub homepage: String,
    /// What kind of app it is, for the catalog's filter.
    pub category: Category,
    /// The memory it needs to run well, in MiB.
    pub memory_mb: u32,
    /// The first sign-in Kura makes for it (ADR-043), when it makes one.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub sign_in: Option<SignIn>,
    /// It works behind Kura's HTTPS proxy (ADR-045), so it gets a port there.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub https: bool,
    /// It is reached over HTTPS only: its own port is kept off the network.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub https_only: bool,
}

/// The kinds of app the catalog has: `CATEGORIES` in the interface.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Category {
    Media,
    Photos,
    Files,
    Documents,
    Home,
    Network,
    Tools,
}

/// An installed app: the port chosen, the version installed, whether it
/// started with a password Kura made that can be shown, and the port it
/// answers over HTTPS when it has one.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Installed {
    pub port: u16,
    pub version: String,
    pub has_sign_in: bool,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub tls_port: Option<u16>,
}

/// One app of the catalog, as `CatalogApp` in the interface.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct App {
    #[serde(flatten)]
    pub template: Template,
    pub installed: Option<Installed>,
}

/// `Catalog` in the interface: the apps and the last install, update or removal.
#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct Catalog {
    pub apps: Vec<App>,
    pub job: Option<Job>,
}

/// An app's name in the catalog: a lowercase letter, then letters, digits
/// and hyphens, 31 at most.
pub fn valid_app_id(id: &str) -> bool {
    let mut chars = id.chars();
    let first = chars.next().is_some_and(|c| c.is_ascii_lowercase());
    first && (2..=31).contains(&id.len()) && chars.all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == '-')
}

/// The ports the proxy answers: the `listen <port> ssl;` lines of its
/// configuration. None when it has none, or it cannot be read.
fn served(root: &SysRoot) -> Vec<u16> {
    let conf = root.read(PROXY_CONF).unwrap_or_default();
    conf.lines()
        .filter_map(|l| l.trim().strip_prefix("listen ")?.strip_suffix(" ssl;")?.parse().ok())
        .filter(|p| TLS_PORTS.contains(p))
        .collect()
}

/// What `/srv/apps/<id>/.env` says, when the app is installed. Its HTTPS
/// port is told only while the proxy answers it: a link to a port nothing
/// serves is worse than none.
fn installed(root: &SysRoot, id: &str, template: &Template, served: &[u16]) -> Option<Installed> {
    let env = root.read(format!("{APPS}/{id}/.env")).ok()?;
    let value = |key: &str| env.lines().find_map(|l| l.strip_prefix(key));
    Some(Installed {
        port: value("KURA_PORT=")?.parse().ok()?,
        version: value("KURA_VERSION=").unwrap_or("").to_owned(),
        has_sign_in: template.sign_in.is_some() && sign_in::marked(root, id),
        tls_port: value("KURA_TLS_PORT=").and_then(|p| p.parse().ok()).filter(|p| served.contains(p)),
    })
}

/// The catalog's apps by name, each with what is installed of it. A
/// template that cannot be read, whose folder is not its id, or whose link
/// is not an https one, is left out.
pub fn read_apps(root: &SysRoot) -> Vec<App> {
    let Ok(folders) = std::fs::read_dir(root.path(CATALOG)) else { return Vec::new() };
    let served = served(root);
    let mut apps: Vec<App> = folders
        .flatten()
        .filter_map(|folder| {
            let id = folder.file_name().into_string().ok().filter(|id| valid_app_id(id))?;
            let facts = root.read(format!("{CATALOG}/{id}/app.json")).ok()?;
            let template: Template = serde_json::from_str(&facts)
                .ok()
                .filter(|t: &Template| t.id == id && t.homepage.starts_with("https://"))?;
            Some(App { installed: installed(root, &id, &template, &served), template })
        })
        .collect();
    apps.sort_by_key(|a| a.template.name.to_lowercase());
    apps
}

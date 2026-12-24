//! Le lien avec le navigateur. L'extension parle à PassApp.exe (messagerie native), qui transmet à l'app ouverte
//! par un canal local. Rien ne passe par le réseau, et un mot de passe ne sort que pour le site qui le demande.
use crate::{otp, vault::now, App};
use interprocess::local_socket::{prelude::*, GenericNamespaced, ListenerOptions, Name};
use passapp_sync_core::{Browser, VaultDocument, VaultEntry};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use std::{
    io::{Read, Write},
    sync::mpsc,
    time::Duration,
};
use tauri::{AppHandle, Emitter, Manager};

/// Fixé par la clé publique du manifeste de l'extension
pub const EXTENSION: &str = "llbniaapjedlmfigomfeldmdngpbmjdk";
pub const FIREFOX: &str = "passapp@je-tu-il.github.io";
pub const HOST: &str = "com.passapp.desktop";

fn channel() -> std::io::Result<Name<'static>> {
    let who = std::env::var("USERNAME")
        .or_else(|_| std::env::var("USER"))
        .unwrap_or_default();
    let place = std::env::var("PASSAPP_DIR").unwrap_or_default();
    let tag = hash(&format!("{who}|{place}"));
    format!("passapp-{}", &tag[..16]).to_ns_name::<GenericNamespaced>()
}
fn hash(text: &str) -> String {
    Sha256::digest(text)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}

// Même format que les navigateurs : la longueur sur 4 octets, puis le JSON.
fn read_frame(from: &mut impl Read) -> Option<Vec<u8>> {
    let mut size = [0u8; 4];
    from.read_exact(&mut size).ok()?;
    let size = u32::from_ne_bytes(size) as usize;
    if size > 4 << 20 {
        return None;
    }
    let mut body = vec![0; size];
    from.read_exact(&mut body).ok()?;
    Some(body)
}
fn write_frame(to: &mut impl Write, body: &[u8]) -> std::io::Result<()> {
    to.write_all(&(body.len() as u32).to_ne_bytes())?;
    to.write_all(body)?;
    to.flush()
}

/// Vrai si c'est un navigateur qui nous lance, et non l'utilisateur.
pub fn called_by_browser() -> bool {
    std::env::args()
        .skip(1)
        .any(|a| a.starts_with("chrome-extension://") || a == FIREFOX)
}

/// Relais entre le navigateur et l'app ouverte.
pub fn relay() {
    let (mut input, mut output) = (std::io::stdin().lock(), std::io::stdout().lock());
    while let Some(message) = read_frame(&mut input) {
        let asked: Value = serde_json::from_slice(&message).unwrap_or_default();
        let answer = ask(&message).unwrap_or_else(|| {
            if asked["action"] == "show" {
                start_app();
            }
            json!({ "id": asked["id"], "state": "closed" })
                .to_string()
                .into_bytes()
        });
        if write_frame(&mut output, &answer).is_err() {
            break;
        }
    }
}
fn ask(message: &[u8]) -> Option<Vec<u8>> {
    let mut stream = LocalSocketStream::connect(channel().ok()?).ok()?;
    write_frame(&mut stream, message).ok()?;
    read_frame(&mut stream)
}
fn start_app() {
    let Ok(exe) = std::env::current_exe() else {
        return;
    };
    let mut command = std::process::Command::new(exe);
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x0000_0008 | 0x0100_0000); // détaché, hors du groupe du navigateur
    }
    let none = std::process::Stdio::null;
    if command
        .stdin(none())
        .stdout(none())
        .stderr(none())
        .spawn()
        .is_err()
    {
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            command.creation_flags(0x0000_0008);
            let _ = command.spawn();
        }
    }
}

/// Côté app : un fil par demande.
pub fn listen(app: AppHandle) {
    std::thread::spawn(move || {
        let Ok(listener) =
            channel().and_then(|name| ListenerOptions::new().name(name).create_sync())
        else {
            return;
        };
        for stream in listener.incoming().flatten() {
            let app = app.clone();
            std::thread::spawn(move || {
                let mut stream = stream;
                if let Some(message) = read_frame(&mut stream) {
                    let request: Value = serde_json::from_slice(&message).unwrap_or_default();
                    let mut answer = answer(&app, &request);
                    answer["id"] = request["id"].clone();
                    let _ = write_frame(&mut stream, answer.to_string().as_bytes());
                }
            });
        }
    });
}

fn site(url: &str) -> Option<(String, bool)> {
    let full = if url.contains("://") {
        url.to_owned()
    } else {
        format!("https://{url}")
    };
    let link = url::Url::parse(full.trim()).ok()?;
    let host = link
        .host_str()?
        .trim_start_matches("www.")
        .to_ascii_lowercase();
    let local = host == "localhost" || host == "127.0.0.1" || host == "[::1]";
    Some((host, link.scheme() == "https" || local))
}

/// 2 : le même site. 1 : le même domaine (mail.exemple.fr et compte.exemple.fr). 0 : rien à voir.
fn closeness(entry: &VaultEntry, page: &str) -> u8 {
    let Some((host, secure)) = site(page) else {
        return 0;
    };
    let saved = entry
        .url
        .as_deref()
        .filter(|u| !u.trim().is_empty())
        .unwrap_or(&entry.title);
    let Some((wanted, saved_secure)) = site(saved) else {
        return 0;
    };
    // Un mot de passe enregistré en https ne part pas sur une page http
    if (!wanted.contains('.') && wanted != "localhost") || (saved_secure && !secure) {
        return 0;
    }
    if host == wanted || host.ends_with(&format!(".{wanted}")) {
        return 2;
    }
    match (psl::domain_str(&host), psl::domain_str(&wanted)) {
        (Some(a), Some(b)) if a == b => 1,
        _ => 0,
    }
}
fn matching<'a>(doc: &'a VaultDocument, page: &str) -> Vec<&'a VaultEntry> {
    let mut list: Vec<_> = doc
        .entries
        .iter()
        .map(|e| (closeness(e, page), e))
        .filter(|x| x.0 > 0)
        .collect();
    list.sort_by_key(|(n, e)| (std::cmp::Reverse(*n), !e.favorite, e.title.to_lowercase()));
    list.into_iter().map(|x| x.1).collect()
}
fn card(e: &VaultEntry) -> Value {
    json!({ "id": e.id, "title": e.title, "username": e.username, "url": e.url, "otp": e.totp_secret.as_deref().is_some_and(|s| !s.is_empty()), "password": e.password.as_deref().is_some_and(|s| !s.is_empty()) })
}

fn answer(app: &AppHandle, request: &Value) -> Value {
    let text = |name: &str| request[name].as_str().unwrap_or("").to_owned();
    let state = app.state::<App>();
    let action = text("action");
    if action == "show" {
        crate::show_main(app);
        return json!({ "state": "shown" });
    }
    let print = hash(&text("key"));
    let known = {
        let vault = state.vault.lock().unwrap();
        let Ok(doc) = vault.doc() else {
            return json!({ "state": "locked" });
        };
        text("key").len() >= 32 && doc.browsers.iter().any(|b| b.hash == print)
    };
    if !known {
        if action != "pair" || text("key").len() < 32 {
            return json!({ "state": "unpaired" });
        }
        // L'utilisateur confirme dans la fenêtre de PassApp, une seule fois par navigateur
        let name: String = text("name").chars().take(40).collect();
        let (send, wait) = mpsc::channel();
        *state.pairing.lock().unwrap() = Some((name.clone(), send));
        crate::show_main(app);
        let _ = app.emit("pairing", &name);
        let accepted = wait.recv_timeout(Duration::from_secs(90)).unwrap_or(false);
        let _ = app.emit("pairing", Value::Null);
        if !accepted {
            return json!({ "state": "unpaired" });
        }
        let saved = state.vault.lock().unwrap().change(|doc| {
            doc.browsers.push(Browser {
                name,
                hash: print,
                added: now(),
            });
            Ok(())
        });
        let _ = app.emit("vault", ());
        return json!({ "state": if saved.is_ok() { "ready" } else { "unpaired" } });
    }

    let page = text("url");
    let mut vault = state.vault.lock().unwrap();
    let Ok(doc) = vault.doc() else {
        return json!({ "state": "locked" });
    };
    match action.as_str() {
        "find" => {
            json!({ "state": "ready", "entries": matching(doc, &page).into_iter().map(card).collect::<Vec<_>>() })
        }
        "search" => {
            let wanted = text("text").to_lowercase();
            let hit = |e: &&VaultEntry| {
                format!(
                    "{} {} {}",
                    e.title,
                    e.username,
                    e.url.as_deref().unwrap_or("")
                )
                .to_lowercase()
                .contains(&wanted)
            };
            json!({ "state": "ready", "entries": doc.entries.iter().filter(hit).take(40).map(card).collect::<Vec<_>>() })
        }
        // `anywhere` : demandé depuis la fenêtre de l'extension, jamais par une page
        "get" => {
            let id = text("entry");
            let allowed = request["anywhere"] == true;
            let entry = doc
                .entries
                .iter()
                .find(|e| e.id == id && (allowed || closeness(e, &page) > 0));
            match entry {
                Some(e) => {
                    json!({ "state": "ready", "username": e.username, "password": e.password, "code": e.totp_secret.as_deref().and_then(|s| otp::code(s, now())) })
                }
                None => json!({ "state": "ready", "error": "Fiche introuvable" }),
            }
        }
        // Avant de proposer d'enregistrer : est-ce nouveau, changé, ou déjà là ?
        "compare" | "save" => {
            let (username, password) = (text("username"), text("password"));
            let Some((host, _)) = site(&page).filter(|_| !password.is_empty()) else {
                return json!({ "state": "ready", "error": "Rien à enregistrer" });
            };
            let old = matching(doc, &page)
                .into_iter()
                .find(|e| e.username.eq_ignore_ascii_case(&username))
                .cloned();
            let status = match &old {
                Some(e) if e.password.as_deref() == Some(&password) => "same",
                Some(_) => "changed",
                None => "new",
            };
            if action == "compare" || status == "same" {
                return json!({ "state": "ready", "status": status });
            }
            let entry = old
                .map(|e| VaultEntry {
                    password: Some(password.clone()),
                    ..e
                })
                .unwrap_or_else(|| VaultEntry {
                    title: name_of(&host),
                    username,
                    password: Some(password),
                    url: Some(format!(
                        "{}://{host}",
                        if page.starts_with("http:") {
                            "http"
                        } else {
                            "https"
                        }
                    )),
                    category: "Personnel".into(),
                    item_type: Some("login".into()),
                    ..Default::default()
                });
            let saved = vault.save(entry);
            drop(vault);
            let _ = app.emit("vault", ());
            crate::sync_soon(app);
            match saved {
                Ok(_) => json!({ "state": "ready", "status": "saved" }),
                Err(error) => json!({ "state": "ready", "error": error }),
            }
        }
        // Ce que l'ancienne extension gardait de son côté
        "import" => {
            let items: Vec<VaultEntry> = request["entries"]
                .as_array()
                .into_iter()
                .flatten()
                .filter_map(|v| {
                    let get = |n: &str| v[n].as_str().filter(|s| !s.is_empty()).map(str::to_owned);
                    Some(VaultEntry {
                        title: get("title")?,
                        username: get("username").unwrap_or_default(),
                        password: get("password"),
                        url: get("url"),
                        notes: get("notes"),
                        totp_secret: get("totpSecret").or_else(|| get("totp_secret")),
                        category: "Personnel".into(),
                        item_type: Some("login".into()),
                        ..Default::default()
                    })
                })
                .collect();
            let done = vault.import(items);
            drop(vault);
            let _ = app.emit("vault", ());
            json!({ "state": "ready", "ok": done.is_ok() })
        }
        _ => json!({ "state": "ready" }),
    }
}
/// accounts.google.com → Google
fn name_of(host: &str) -> String {
    let domain = psl::domain_str(host).unwrap_or(host);
    let word = domain.split('.').next().unwrap_or(domain);
    let mut letters = word.chars();
    letters.next().map_or_else(
        || host.to_owned(),
        |c| c.to_uppercase().collect::<String>() + letters.as_str(),
    )
}

/// Déclare PassApp auprès des navigateurs, pour l'utilisateur courant seulement.
pub fn register(app: &AppHandle) -> Result<(), String> {
    let exe = std::env::current_exe().map_err(|e| e.to_string())?;
    let dir = app.state::<App>().vault.lock().unwrap().dir.clone();
    let manifest = |firefox: bool| {
        let mut m = json!({ "name": HOST, "description": "PassApp", "path": exe, "type": "stdio" });
        if firefox {
            m["allowed_extensions"] = json!([FIREFOX]);
        } else {
            m["allowed_origins"] = json!([format!("chrome-extension://{EXTENSION}/")]);
        }
        serde_json::to_vec_pretty(&m).unwrap()
    };
    #[cfg(windows)]
    {
        let (chrome, firefox) = (dir.join("navigateur.json"), dir.join("firefox.json"));
        std::fs::write(&chrome, manifest(false)).map_err(|e| e.to_string())?;
        std::fs::write(&firefox, manifest(true)).map_err(|e| e.to_string())?;
        let user = winreg::RegKey::predef(winreg::enums::HKEY_CURRENT_USER);
        for (key, file) in [
            ("Google\\Chrome", &chrome),
            ("Microsoft\\Edge", &chrome),
            ("BraveSoftware\\Brave-Browser", &chrome),
            ("Chromium", &chrome),
            ("Vivaldi", &chrome),
            ("Mozilla", &firefox),
        ] {
            let (key, _) = user
                .create_subkey(format!("Software\\{key}\\NativeMessagingHosts\\{HOST}"))
                .map_err(|e| e.to_string())?;
            key.set_value("", &file.to_string_lossy().as_ref())
                .map_err(|e| e.to_string())?;
        }
    }
    #[cfg(not(windows))]
    {
        let _ = dir;
        let home = std::path::PathBuf::from(std::env::var("HOME").map_err(|e| e.to_string())?);
        let places: &[(&str, bool)] = if cfg!(target_os = "macos") {
            &[
                ("Library/Application Support/Google/Chrome", false),
                ("Library/Application Support/Microsoft Edge", false),
                (
                    "Library/Application Support/BraveSoftware/Brave-Browser",
                    false,
                ),
                ("Library/Application Support/Mozilla", true),
            ]
        } else {
            &[
                (".config/google-chrome", false),
                (".config/microsoft-edge", false),
                (".config/BraveSoftware/Brave-Browser", false),
                (".config/chromium", false),
                (".mozilla", true),
            ]
        };
        for (place, firefox) in places {
            let base = home.join(place);
            if !base.exists() {
                continue;
            }
            let folder = match (*firefox, cfg!(target_os = "macos")) {
                (true, false) => "native-messaging-hosts",
                _ => "NativeMessagingHosts",
            };
            let folder = base.join(folder);
            std::fs::create_dir_all(&folder).map_err(|e| e.to_string())?;
            std::fs::write(folder.join(format!("{HOST}.json")), manifest(*firefox))
                .map_err(|e| e.to_string())?;
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    fn entry(url: &str) -> VaultEntry {
        VaultEntry {
            title: "x".into(),
            url: Some(url.into()),
            ..Default::default()
        }
    }
    #[test]
    fn only_the_right_site() {
        let google = entry("https://accounts.google.com/signin");
        assert_eq!(closeness(&google, "https://accounts.google.com/x"), 2);
        assert_eq!(closeness(&google, "https://mail.google.com"), 1);
        assert_eq!(closeness(&google, "https://google.com.pirate.fr"), 0);
        assert_eq!(closeness(&google, "https://notgoogle.com"), 0);
        assert_eq!(
            closeness(&google, "http://accounts.google.com"),
            0,
            "pas de mot de passe https sur du http"
        );
        assert_eq!(
            closeness(&entry("moi.github.io"), "https://toi.github.io"),
            0
        );
        assert_eq!(
            closeness(&entry("impots.gouv.fr"), "https://ameli.gouv.fr"),
            0
        );
        assert_eq!(
            closeness(&entry("http://localhost:3000"), "http://localhost:3000/a"),
            2
        );
        let titled = VaultEntry {
            title: "Google".into(),
            ..Default::default()
        };
        assert_eq!(closeness(&titled, "https://google.com"), 0);
        assert_eq!(name_of("accounts.google.com"), "Google");
    }
    #[test]
    fn frames() {
        let mut pipe = Vec::new();
        write_frame(&mut pipe, b"{}").unwrap();
        assert_eq!(read_frame(&mut pipe.as_slice()).unwrap(), b"{}");
        assert!(read_frame(&mut [255u8, 255, 255, 255].as_slice()).is_none());
    }
}

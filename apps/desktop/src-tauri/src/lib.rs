mod browser;
mod desk;
mod otp;
mod vault;

use base64::{engine::general_purpose::STANDARD as B64, Engine};
use passapp_crypto_core::{random_key, seal, unseal};
use passapp_sync_core::{VaultAttachment, VaultEntry};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use sha2::{Digest, Sha256};
use std::{
    fs,
    path::PathBuf,
    sync::{
        atomic::{AtomicU64, Ordering},
        mpsc::Sender,
        Mutex,
    },
    time::Duration,
};
use tauri::{
    menu::{Menu, MenuItem},
    tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent},
    AppHandle, Emitter, Manager, State, WebviewUrl, WebviewWindowBuilder, WindowEvent,
};
use tauri_plugin_autostart::ManagerExt;
use tauri_plugin_dialog::DialogExt;
use tauri_plugin_global_shortcut::{GlobalShortcutExt, ShortcutState};
use tauri_plugin_opener::OpenerExt;
use vault::{Res, Vault};

/// Le raccourci qui ouvre la petite fenêtre partout dans Windows
/// Le premier que Windows accepte : un autre logiciel peut déjà en tenir un.
const QUICK: [&str; 4] = [
    "Ctrl+Alt+P",
    "Ctrl+Alt+M",
    "Ctrl+Alt+Shift+P",
    "Ctrl+Alt+Shift+M",
];

pub struct App {
    pub vault: Mutex<Vault>,
    pub pairing: Mutex<Option<(String, Sender<bool>)>>,
    settings: Mutex<Settings>,
    front: Mutex<(isize, String)>,
    /// Dernier signe de vie dans l'app, pour les systèmes où l'inactivité n'est pas lisible
    seen: AtomicU64,
}

#[derive(Clone, Serialize, Deserialize)]
#[serde(default)]
struct Settings {
    accent: String,
    theme: String,
    lock_minutes: u64,
    sync_path: Option<String>,
    /// Mot de passe maître, scellé par une clé que seul Windows Hello sait refaire
    hello: Option<(String, String)>,
}
impl Default for Settings {
    fn default() -> Self {
        Self {
            accent: "emerald".into(),
            theme: "auto".into(),
            lock_minutes: 10,
            sync_path: None,
            hello: None,
        }
    }
}
impl App {
    fn keep(&self, edit: impl FnOnce(&mut Settings)) -> Res<()> {
        let dir = self.vault.lock().unwrap().dir.clone();
        let mut settings = self.settings.lock().unwrap();
        edit(&mut settings);
        let text = serde_json::to_vec_pretty(&*settings).map_err(|e| e.to_string())?;
        vault::write_safely(&dir.join("reglages.json"), &text)
            .map_err(|_| "Réglage non enregistré".into())
    }
}

#[derive(Serialize)]
struct Status {
    exists: bool,
    locked: bool,
    accent: String,
    theme: String,
    lock_minutes: u64,
    sync_path: Option<String>,
    hello: bool,
    hello_ready: bool,
    autostart: bool,
    browsers: Vec<String>,
    shortcut: Option<&'static str>,
    windows: bool,
}

#[tauri::command(async)]
fn status(app: AppHandle, state: State<App>) -> Status {
    let settings = state.settings.lock().unwrap().clone();
    let vault = state.vault.lock().unwrap();
    Status {
        exists: vault.path().exists(),
        locked: vault.open.is_none(),
        accent: settings.accent,
        theme: settings.theme,
        lock_minutes: settings.lock_minutes,
        sync_path: settings.sync_path,
        hello: settings.hello.is_some(),
        hello_ready: desk::hello_ready(),
        autostart: app.autolaunch().is_enabled().unwrap_or(false),
        browsers: vault
            .doc()
            .map(|d| d.browsers.iter().map(|b| b.name.clone()).collect())
            .unwrap_or_default(),
        shortcut: QUICK
            .into_iter()
            .find(|s| app.global_shortcut().is_registered(*s)),
        windows: cfg!(windows),
    }
}

#[tauri::command(async)]
fn create(app: AppHandle, state: State<App>, password: String) -> Res<()> {
    state.vault.lock().unwrap().create(password)?;
    state.seen.store(vault::now(), Ordering::Relaxed);
    let _ = app.emit("vault", ());
    Ok(())
}
#[tauri::command(async)]
fn unlock(app: AppHandle, state: State<App>, password: String) -> Res<()> {
    state.vault.lock().unwrap().unlock(password)?;
    state.seen.store(vault::now(), Ordering::Relaxed);
    let _ = app.emit("vault", ());
    sync_soon(&app);
    Ok(())
}
#[tauri::command(async)]
fn lock(app: AppHandle) {
    lock_now(&app);
}
fn lock_now(app: &AppHandle) {
    app.state::<App>().vault.lock().unwrap().open = None;
    let _ = app.emit("vault", ());
}
#[tauri::command(async)]
fn entries(state: State<App>) -> Res<Vec<VaultEntry>> {
    Ok(state.vault.lock().unwrap().doc()?.entries.clone())
}
#[tauri::command(async)]
fn save(app: AppHandle, state: State<App>, entry: VaultEntry) -> Res<VaultEntry> {
    let saved = state.vault.lock().unwrap().save(entry)?;
    changed(&app);
    Ok(saved)
}
#[tauri::command(async)]
fn delete(app: AppHandle, state: State<App>, id: String) -> Res<()> {
    state.vault.lock().unwrap().delete(&id)?;
    changed(&app);
    Ok(())
}
#[tauri::command(async)]
fn import(app: AppHandle, state: State<App>, items: Vec<VaultEntry>) -> Res<usize> {
    let count = state.vault.lock().unwrap().import(items)?;
    changed(&app);
    Ok(count)
}
#[tauri::command(async)]
fn change_password(app: AppHandle, state: State<App>, current: String, new: String) -> Res<()> {
    state.vault.lock().unwrap().change_password(&current, new)?;
    state.keep(|s| s.hello = None)?; // L'ancien mot de passe scellé ne sert plus à rien
    let _ = app.emit("vault", ());
    Ok(())
}
#[tauri::command(async)]
fn code(secret: String) -> Option<otp::Code> {
    otp::code(&secret, vault::now())
}
#[tauri::command(async)]
fn alive(state: State<App>) {
    state.seen.store(vault::now(), Ordering::Relaxed);
}

fn changed(app: &AppHandle) {
    let _ = app.emit("vault", ());
    sync_soon(app);
}

// Réglages

#[tauri::command(async)]
fn set(app: AppHandle, state: State<App>, name: String, value: Value) -> Res<()> {
    let text = value.as_str().unwrap_or("").to_owned();
    match name.as_str() {
        "accent" => state.keep(|s| s.accent = text)?,
        "theme" => state.keep(|s| s.theme = text)?,
        "lock_minutes" => state.keep(|s| s.lock_minutes = value.as_u64().unwrap_or(10))?,
        "autostart" => {
            let auto = app.autolaunch();
            let done = if value == true {
                auto.enable()
            } else {
                auto.disable()
            };
            done.map_err(|_| "Windows a refusé ce réglage")?;
        }
        "browser" => {
            state.vault.lock().unwrap().change(|d| {
                d.browsers.retain(|b| b.name != text);
                Ok(())
            })?;
        }
        _ => return Err("Réglage inconnu".into()),
    }
    let _ = app.emit("vault", ());
    Ok(())
}

// Windows Hello

fn hello_seal_key(create: bool, salt: &str) -> Res<[u8; 32]> {
    Ok(Sha256::digest(desk::hello_key(create, salt)?).into())
}
#[tauri::command(async)]
fn hello_on(app: AppHandle, state: State<App>, on: bool) -> Res<()> {
    let sealed = if on {
        let password = state.vault.lock().unwrap().password()?;
        let salt = B64.encode(random_key().map_err(|_| "Hasard indisponible")?);
        let key = hello_seal_key(true, &salt)?;
        let sealed = seal(&key, b"passapp", &password).map_err(|_| "Chiffrement impossible")?;
        Some((salt, B64.encode(sealed)))
    } else {
        None
    };
    state.keep(|s| s.hello = sealed)?;
    let _ = app.emit("vault", ());
    Ok(())
}
#[tauri::command(async)]
fn hello_unlock(app: AppHandle, state: State<App>) -> Res<()> {
    let kept = state.settings.lock().unwrap().hello.clone();
    let (salt, sealed) = kept.ok_or("Windows Hello n'est pas activé")?;
    let key = hello_seal_key(false, &salt)?;
    let password = B64
        .decode(sealed)
        .ok()
        .and_then(|s| unseal(&key, b"passapp", &s).ok())
        .and_then(|p| String::from_utf8(p).ok())
        .ok_or("Windows Hello a changé. Entre ton mot de passe maître.")?;
    unlock(app.clone(), state, password)
}

// Copie et saisie

#[tauri::command(async)]
fn copy(app: AppHandle, text: String) -> Res<()> {
    let mark = desk::copy(&text)?;
    std::thread::spawn(move || {
        std::thread::sleep(Duration::from_secs(30));
        desk::clear_copy(mark);
        let _ = app;
    });
    Ok(())
}
#[derive(Serialize)]
struct Quick {
    title: String,
}
#[tauri::command(async)]
fn quick_target(state: State<App>) -> Quick {
    Quick {
        title: state.front.lock().unwrap().1.clone(),
    }
}
#[tauri::command(async)]
fn quick_type(app: AppHandle, state: State<App>, id: String, what: String) -> Res<()> {
    let entry = state
        .vault
        .lock()
        .unwrap()
        .doc()?
        .entries
        .iter()
        .find(|e| e.id == id)
        .cloned()
        .ok_or("Fiche introuvable")?;
    let password = entry.password.unwrap_or_default();
    let code = entry
        .totp_secret
        .and_then(|s| otp::code(&s, vault::now()))
        .map(|c| c.code)
        .unwrap_or_default();
    let parts: Vec<&str> = match what.as_str() {
        "code" => vec![&code],
        "password" => vec![&password],
        _ if entry.username.is_empty() => vec![&password],
        _ => vec![&entry.username, &password],
    };
    if parts.iter().all(|p| p.is_empty()) {
        return Err("Rien à taper pour cette fiche".into());
    }
    let window = state.front.lock().unwrap().0;
    if let Some(quick) = app.get_webview_window("quick") {
        let _ = quick.hide();
    }
    let parts: Vec<&str> = parts.into_iter().filter(|p| !p.is_empty()).collect();
    desk::type_into(window, &parts)
}
#[tauri::command(async)]
fn quick_hide(app: AppHandle) {
    if let Some(quick) = app.get_webview_window("quick") {
        let _ = quick.hide();
    }
}
fn quick_show(app: &AppHandle) {
    let Some(quick) = app.get_webview_window("quick") else {
        return;
    };
    if quick.is_visible().unwrap_or(false) {
        let _ = quick.hide();
        return;
    }
    *app.state::<App>().front.lock().unwrap() = desk::front();
    let _ = quick.center();
    let _ = quick.show();
    let _ = quick.set_focus();
    let _ = app.emit_to("quick", "quick", ());
}

// Fichiers

const LIMIT: u64 = 200 << 20;
#[tauri::command(async)]
fn add_files(app: AppHandle, state: State<App>) -> Res<Vec<VaultAttachment>> {
    state.vault.lock().unwrap().doc()?;
    let picked = app
        .dialog()
        .file()
        .blocking_pick_files()
        .unwrap_or_default();
    let mut done = Vec::new();
    for path in picked.into_iter().filter_map(|p| p.into_path().ok()) {
        done.push(add_file(&state, path)?);
    }
    Ok(done)
}
#[tauri::command(async)]
fn drop_files(state: State<App>, paths: Vec<PathBuf>) -> Res<Vec<VaultAttachment>> {
    paths.into_iter().map(|p| add_file(&state, p)).collect()
}
fn add_file(state: &State<App>, path: PathBuf) -> Res<VaultAttachment> {
    let size = fs::metadata(&path)
        .ok()
        .filter(|m| m.is_file())
        .map(|m| m.len())
        .ok_or("Ce fichier n'est pas lisible")?;
    if size > LIMIT {
        return Err("200 Mo au maximum par fichier".into());
    }
    let bytes = fs::read(&path).map_err(|_| "Ce fichier n'est pas lisible")?;
    let name = path
        .file_name()
        .unwrap_or_default()
        .to_string_lossy()
        .into_owned();
    let vault = state.vault.lock().unwrap();
    vault.doc()?;
    vault.write_file(&name, mime(&name), &bytes)
}
fn mime(name: &str) -> &'static str {
    match name
        .rsplit('.')
        .next()
        .unwrap_or("")
        .to_lowercase()
        .as_str()
    {
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "webp" => "image/webp",
        "pdf" => "application/pdf",
        "txt" | "md" | "log" | "csv" | "json" | "pem" | "pub" | "key" => "text/plain",
        _ => "application/octet-stream",
    }
}
fn find_file(state: &State<App>, id: &str) -> Res<(VaultAttachment, Vec<u8>)> {
    let vault = state.vault.lock().unwrap();
    let file = vault
        .doc()?
        .entries
        .iter()
        .flat_map(|e| &e.attachments)
        .find(|f| f.id == id)
        .cloned()
        .ok_or("Enregistre d'abord la fiche")?;
    let bytes = vault.read_file(&file)?;
    Ok((file, bytes))
}
/// Lu dans la fenêtre, jamais écrit en clair sur le disque
#[tauri::command(async)]
fn read_file(state: State<App>, id: String) -> Res<String> {
    find_file(&state, &id).map(|(_, bytes)| B64.encode(bytes))
}
#[tauri::command(async)]
fn export_file(app: AppHandle, state: State<App>, id: String) -> Res<bool> {
    let (file, bytes) = find_file(&state, &id)?;
    let path = app
        .dialog()
        .file()
        .set_file_name(&file.name)
        .blocking_save_file()
        .and_then(|p| p.into_path().ok());
    let Some(path) = path else { return Ok(false) };
    fs::write(path, bytes).map_err(|_| "Écriture impossible à cet endroit")?;
    Ok(true)
}
#[tauri::command(async)]
fn read_import(app: AppHandle) -> Res<Option<String>> {
    let path = app
        .dialog()
        .file()
        .add_filter("Export de mots de passe", &["csv", "json", "txt"])
        .blocking_pick_file()
        .and_then(|p| p.into_path().ok());
    let Some(path) = path else { return Ok(None) };
    let bytes = fs::read(path).map_err(|_| "Ce fichier n'est pas lisible")?;
    Ok(Some(String::from_utf8_lossy(&bytes).into_owned()))
}
#[tauri::command(async)]
fn export(app: AppHandle, state: State<App>, password: String) -> Res<bool> {
    let bytes = {
        let vault = state.vault.lock().unwrap();
        if !vault.check(&password) {
            return Err("Mot de passe maître incorrect".into());
        }
        vault.export()?
    };
    let path = app
        .dialog()
        .file()
        .set_file_name("passapp.json")
        .blocking_save_file()
        .and_then(|p| p.into_path().ok());
    let Some(path) = path else { return Ok(false) };
    fs::write(path, bytes).map_err(|_| "Écriture impossible à cet endroit")?;
    Ok(true)
}

// Synchronisation par dossier partagé

#[tauri::command(async)]
fn sync_choose(app: AppHandle, state: State<App>) -> Res<bool> {
    let folder = app
        .dialog()
        .file()
        .blocking_pick_folder()
        .and_then(|p| p.into_path().ok());
    let Some(folder) = folder else {
        return Ok(false);
    };
    let file = folder.join("vault.passapp");
    let mut vault = state.vault.lock().unwrap();
    if folder == vault.dir {
        return Err("Choisis un autre dossier que celui du coffre".into());
    }
    vault.sync(&file)?;
    drop(vault);
    state.keep(|s| s.sync_path = Some(file.to_string_lossy().into_owned()))?;
    let _ = app.emit("vault", ());
    Ok(true)
}
#[tauri::command(async)]
fn sync_now(app: AppHandle, state: State<App>) -> Res<()> {
    let path = state
        .settings
        .lock()
        .unwrap()
        .sync_path
        .clone()
        .ok_or("Aucun dossier choisi")?;
    state.vault.lock().unwrap().sync(&PathBuf::from(path))?;
    let _ = app.emit("vault", ());
    Ok(())
}
#[tauri::command(async)]
fn sync_stop(app: AppHandle, state: State<App>) -> Res<()> {
    state.keep(|s| s.sync_path = None)?;
    let _ = app.emit("vault", ());
    Ok(())
}
pub fn sync_soon(app: &AppHandle) {
    let app = app.clone();
    std::thread::spawn(move || {
        let state = app.state::<App>();
        let Some(path) = state.settings.lock().unwrap().sync_path.clone() else {
            return;
        };
        let mut vault = state.vault.lock().unwrap();
        if vault.open.is_none() {
            return;
        }
        let before = vault.doc().map(|d| d.updated_at).unwrap_or(0);
        let result = vault.sync(&PathBuf::from(path));
        let after = vault.doc().map(|d| d.updated_at).unwrap_or(0);
        drop(vault);
        if let Err(error) = &result {
            let _ = app.emit("trouble", error);
        }
        if before != after {
            let _ = app.emit("vault", ());
        }
    });
}

// Navigateur

#[tauri::command(async)]
fn pairing(state: State<App>) -> Option<String> {
    state.pairing.lock().unwrap().as_ref().map(|p| p.0.clone())
}
#[tauri::command(async)]
fn pair(state: State<App>, accept: bool) {
    if let Some((_, send)) = state.pairing.lock().unwrap().take() {
        let _ = send.send(accept);
    }
}
/// Dossier de l'extension, livré avec l'app
#[tauri::command(async)]
fn extension(app: AppHandle, open: bool) -> Res<String> {
    let dir = app
        .path()
        .resource_dir()
        .map_err(|e| e.to_string())?
        .join("extension");
    let text = dir.to_string_lossy().trim_start_matches(r"\\?\").to_owned();
    if open {
        app.opener()
            .reveal_item_in_dir(dir.join("manifest.json"))
            .map_err(|_| "Dossier introuvable")?;
    }
    Ok(text)
}
#[tauri::command(async)]
fn visit(app: AppHandle, url: String) -> Res<()> {
    let link = if url.contains("://") {
        url
    } else {
        format!("https://{url}")
    };
    let safe = url::Url::parse(&link).is_ok_and(|u| matches!(u.scheme(), "http" | "https"));
    if !safe {
        return Err("Adresse invalide".into());
    }
    app.opener()
        .open_url(link, None::<&str>)
        .map_err(|_| "Ouverture impossible".into())
}

pub fn show_main(app: &AppHandle) {
    if let Some(window) = app.get_webview_window("main") {
        let _ = window.show();
        let _ = window.unminimize();
        let _ = window.set_focus();
    }
}

/// Verrouille après l'inactivité choisie, et dès que la session Windows se ferme.
fn watch(app: AppHandle) {
    std::thread::spawn(move || {
        let mut last_sync = vault::now();
        loop {
            std::thread::sleep(Duration::from_secs(3));
            let state = app.state::<App>();
            if state.vault.lock().unwrap().open.is_none() {
                continue;
            }
            let minutes = state.settings.lock().unwrap().lock_minutes;
            let idle = if cfg!(windows) {
                desk::idle()
            } else {
                vault::now().saturating_sub(state.seen.load(Ordering::Relaxed))
            };
            if (minutes > 0 && idle >= minutes * 60) || desk::session_locked() {
                lock_now(&app);
            } else if vault::now() - last_sync > 60 {
                last_sync = vault::now();
                sync_soon(&app); // Ce qui vient d'un autre ordinateur
            }
        }
    });
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    if browser::called_by_browser() {
        return browser::relay();
    }
    let test = std::env::var_os("PASSAPP_DIR").map(PathBuf::from);
    let mut builder = tauri::Builder::default();
    if test.is_none() {
        builder = builder.plugin(tauri_plugin_single_instance::init(|app, _, _| {
            show_main(app)
        }));
    }
    builder
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_autostart::init(
            tauri_plugin_autostart::MacosLauncher::LaunchAgent,
            Some(vec!["--discret"]),
        ))
        .plugin(
            tauri_plugin_global_shortcut::Builder::new()
                .with_handler(|app, _, event| {
                    if event.state == ShortcutState::Pressed {
                        quick_show(app);
                    }
                })
                .build(),
        )
        .invoke_handler(tauri::generate_handler![
            status,
            create,
            unlock,
            lock,
            entries,
            save,
            delete,
            import,
            change_password,
            code,
            alive,
            set,
            hello_on,
            hello_unlock,
            copy,
            quick_target,
            quick_type,
            quick_hide,
            add_files,
            drop_files,
            read_file,
            export_file,
            read_import,
            export,
            sync_choose,
            sync_now,
            sync_stop,
            pairing,
            pair,
            extension,
            visit
        ])
        .setup(move |app| {
            let testing = test.is_some();
            let dir = match test {
                Some(dir) => dir,
                None => app.path().app_data_dir()?,
            };
            fs::create_dir_all(&dir)?;
            let settings = fs::read(dir.join("reglages.json"))
                .ok()
                .and_then(|b| serde_json::from_slice(&b).ok())
                .unwrap_or_default();
            app.manage(App {
                vault: Mutex::new(Vault::new(dir)),
                pairing: Mutex::new(None),
                settings: Mutex::new(settings),
                front: Mutex::new((0, String::new())),
                seen: AtomicU64::new(vault::now()),
            });

            let hidden = std::env::args().any(|a| a == "--discret");
            WebviewWindowBuilder::new(app, "main", WebviewUrl::default())
                .title("PassApp")
                .inner_size(1040.0, 700.0)
                .min_inner_size(720.0, 520.0)
                .center()
                .visible(!hidden)
                .build()?;
            WebviewWindowBuilder::new(app, "quick", WebviewUrl::App("index.html#rapide".into()))
                .title("PassApp")
                .inner_size(560.0, 440.0)
                .resizable(false)
                .decorations(false)
                .always_on_top(true)
                .skip_taskbar(true)
                .visible(false)
                .build()?;

            let handle = app.handle().clone();
            // Un raccourci déjà pris par un autre logiciel ne doit pas empêcher l'app de démarrer
            let _ = QUICK
                .into_iter()
                .find(|s| handle.global_shortcut().register(*s).is_ok());
            if !testing {
                let _ = browser::register(&handle);
            }
            browser::listen(handle.clone());
            watch(handle);

            let open = MenuItem::with_id(app, "open", "Ouvrir PassApp", true, None::<&str>)?;
            let quick =
                MenuItem::with_id(app, "quick", "Remplir (Ctrl+Alt+P)", true, None::<&str>)?;
            let lock = MenuItem::with_id(app, "lock", "Verrouiller", true, None::<&str>)?;
            let quit = MenuItem::with_id(app, "quit", "Quitter", true, None::<&str>)?;
            TrayIconBuilder::new()
                .icon(app.default_window_icon().cloned().ok_or("icône absente")?)
                .tooltip("PassApp")
                .menu(&Menu::with_items(app, &[&open, &quick, &lock, &quit])?)
                .show_menu_on_left_click(false)
                .on_menu_event(|app, event| match event.id.as_ref() {
                    "open" => show_main(app),
                    "quick" => quick_show(app),
                    "lock" => lock_now(app),
                    _ => app.exit(0),
                })
                .on_tray_icon_event(|tray, event| {
                    if let TrayIconEvent::Click {
                        button: MouseButton::Left,
                        button_state: MouseButtonState::Up,
                        ..
                    } = event
                    {
                        show_main(tray.app_handle());
                    }
                })
                .build(app)?;
            Ok(())
        })
        .on_window_event(|window, event| match event {
            // Fermer range l'app près de l'horloge : le navigateur en a besoin
            WindowEvent::CloseRequested { api, .. } => {
                api.prevent_close();
                let _ = window.hide();
            }
            WindowEvent::Focused(false) if window.label() == "quick" => {
                let _ = window.hide();
            }
            _ => {}
        })
        .run(tauri::generate_context!())
        .expect("PassApp n'a pas pu démarrer");
}

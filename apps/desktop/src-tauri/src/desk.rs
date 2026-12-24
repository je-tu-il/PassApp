//! Ce qui touche à Windows : saisie dans les autres applications, presse-papiers discret, veille, Windows Hello.
#[cfg(windows)]
mod imp {
    use std::{thread::sleep, time::Duration};
    use windows::{
        core::{w, HSTRING, PCWSTR, PWSTR},
        Security::Credentials::{
            KeyCredentialCreationOption, KeyCredentialManager, KeyCredentialStatus,
        },
        Security::Cryptography::CryptographicBuffer,
        Win32::{
            Foundation::{HANDLE, HWND},
            System::{
                DataExchange::{
                    CloseClipboard, EmptyClipboard, GetClipboardSequenceNumber, OpenClipboard,
                    RegisterClipboardFormatW, SetClipboardData,
                },
                Memory::{GlobalAlloc, GlobalLock, GlobalUnlock, GMEM_MOVEABLE},
                RemoteDesktop::{
                    WTSFreeMemory, WTSQuerySessionInformationW, WTSSessionInfoEx, WTSINFOEXW,
                    WTS_CURRENT_SESSION,
                },
                SystemInformation::GetTickCount,
            },
            UI::{
                Input::KeyboardAndMouse::{
                    GetAsyncKeyState, GetLastInputInfo, SendInput, INPUT, INPUT_0, INPUT_KEYBOARD,
                    KEYBDINPUT, KEYBD_EVENT_FLAGS, KEYEVENTF_KEYUP, KEYEVENTF_UNICODE,
                    LASTINPUTINFO, VIRTUAL_KEY, VK_CONTROL, VK_LWIN, VK_MENU, VK_SHIFT, VK_TAB,
                },
                WindowsAndMessaging::{GetForegroundWindow, GetWindowTextW, SetForegroundWindow},
            },
        },
    };

    /// La fenêtre où l'utilisateur travaillait, et son titre.
    pub fn front() -> (isize, String) {
        unsafe {
            let window = GetForegroundWindow();
            let mut text = [0u16; 512];
            let size = GetWindowTextW(window, &mut text);
            (
                window.0 as isize,
                String::from_utf16_lossy(&text[..size.max(0) as usize]),
            )
        }
    }

    fn key(vk: VIRTUAL_KEY, unicode: u16, up: bool) -> INPUT {
        let mut flags = KEYBD_EVENT_FLAGS(0);
        if unicode != 0 {
            flags |= KEYEVENTF_UNICODE;
        }
        if up {
            flags |= KEYEVENTF_KEYUP;
        }
        INPUT {
            r#type: INPUT_KEYBOARD,
            Anonymous: INPUT_0 {
                ki: KEYBDINPUT {
                    wVk: vk,
                    wScan: unicode,
                    dwFlags: flags,
                    ..Default::default()
                },
            },
        }
    }
    fn send(keys: &[INPUT]) -> Result<(), String> {
        let sent = unsafe { SendInput(keys, size_of::<INPUT>() as i32) };
        if sent as usize == keys.len() {
            Ok(())
        } else {
            Err("Windows a refusé la saisie dans cette fenêtre".into())
        }
    }

    /// Revient à la fenêtre d'origine et y tape les textes, séparés par Tab.
    /// S'arrête net si une autre fenêtre passe devant : un mot de passe ne doit pas atterrir ailleurs.
    pub fn type_into(window: isize, parts: &[&str]) -> Result<(), String> {
        let target = HWND(window as *mut _);
        unsafe {
            let _ = SetForegroundWindow(target);
        }
        for _ in 0..40 {
            let held = [VK_CONTROL, VK_MENU, VK_SHIFT, VK_LWIN]
                .iter()
                .any(|k| unsafe { GetAsyncKeyState(k.0 as i32) } < 0);
            if unsafe { GetForegroundWindow() } == target && !held {
                break;
            }
            sleep(Duration::from_millis(25));
        }
        sleep(Duration::from_millis(60));
        for (n, part) in parts.iter().enumerate() {
            if n > 0 {
                send(&[key(VK_TAB, 0, false), key(VK_TAB, 0, true)])?;
                sleep(Duration::from_millis(80));
            }
            for unit in part.encode_utf16() {
                if unsafe { GetForegroundWindow() } != target {
                    return Err("La fenêtre a changé, saisie arrêtée".into());
                }
                send(&[
                    key(VIRTUAL_KEY(0), unit, false),
                    key(VIRTUAL_KEY(0), unit, true),
                ])?;
                sleep(Duration::from_millis(4));
            }
        }
        Ok(())
    }

    /// Copie sans laisser de trace dans l'historique (Win+V) ni dans le presse-papiers en ligne.
    /// Rend un numéro qui sert à l'effacer plus tard, si rien d'autre n'a été copié entre-temps.
    pub fn copy(text: &str) -> Result<u32, String> {
        unsafe fn put(format: u32, bytes: &[u8]) -> windows::core::Result<()> {
            unsafe {
                let memory = GlobalAlloc(GMEM_MOVEABLE, bytes.len())?;
                let place = GlobalLock(memory) as *mut u8;
                std::ptr::copy_nonoverlapping(bytes.as_ptr(), place, bytes.len());
                let _ = GlobalUnlock(memory);
                SetClipboardData(format, Some(HANDLE(memory.0)))?;
            }
            Ok(())
        }
        let wide: Vec<u8> = text
            .encode_utf16()
            .chain([0])
            .flat_map(u16::to_le_bytes)
            .collect();
        unsafe {
            open_clipboard()?;
            let done = (|| {
                EmptyClipboard()?;
                if text.is_empty() {
                    return Ok(());
                }
                put(13, &wide)?; // CF_UNICODETEXT
                for name in [
                    w!("ExcludeClipboardContentFromMonitorProcessing"),
                    w!("CanIncludeInClipboardHistory"),
                    w!("CanUploadToCloudClipboard"),
                ] {
                    put(RegisterClipboardFormatW(name), &[0, 0, 0, 0])?;
                }
                windows::core::Result::Ok(())
            })();
            let _ = CloseClipboard();
            done.map_err(|_| "Copie impossible".to_owned())?;
            Ok(GetClipboardSequenceNumber())
        }
    }
    fn open_clipboard() -> Result<(), String> {
        for _ in 0..20 {
            if unsafe { OpenClipboard(None) }.is_ok() {
                return Ok(());
            }
            sleep(Duration::from_millis(15));
        }
        Err("Le presse-papiers est occupé".into())
    }
    pub fn clear_copy(mark: u32) {
        if unsafe { GetClipboardSequenceNumber() } == mark {
            let _ = copy("");
        }
    }

    /// Secondes sans clavier ni souris
    pub fn idle() -> u64 {
        let mut info = LASTINPUTINFO {
            cbSize: size_of::<LASTINPUTINFO>() as u32,
            dwTime: 0,
        };
        unsafe {
            if !GetLastInputInfo(&mut info).as_bool() {
                return 0;
            }
            u64::from(GetTickCount().wrapping_sub(info.dwTime)) / 1000
        }
    }
    /// Session Windows verrouillée (Win+L)
    pub fn session_locked() -> bool {
        unsafe {
            let (mut data, mut size) = (PWSTR::null(), 0u32);
            if WTSQuerySessionInformationW(
                None,
                WTS_CURRENT_SESSION,
                WTSSessionInfoEx,
                &mut data,
                &mut size,
            )
            .is_err()
                || data.is_null()
            {
                return false;
            }
            let info = &*(data.0 as *const WTSINFOEXW);
            let locked = info.Level == 1 && info.Data.WTSInfoExLevel1.SessionFlags == 0;
            WTSFreeMemory(data.0 as *mut _);
            locked
        }
    }

    const HELLO: PCWSTR = w!("PassApp");
    pub fn hello_ready() -> bool {
        KeyCredentialManager::IsSupportedAsync()
            .and_then(|x| x.get())
            .unwrap_or(false)
    }
    /// Une clé que seul Windows Hello peut refaire : la signature d'un texte fixe par la puce du PC.
    pub fn hello_key(create: bool, salt: &str) -> Result<Vec<u8>, String> {
        let run = || -> windows::core::Result<Result<Vec<u8>, String>> {
            let name = unsafe { HELLO.to_hstring() };
            let result = if create {
                KeyCredentialManager::RequestCreateAsync(
                    &name,
                    KeyCredentialCreationOption::ReplaceExisting,
                )?
                .get()?
            } else {
                KeyCredentialManager::OpenAsync(&name)?.get()?
            };
            if result.Status()? != KeyCredentialStatus::Success {
                return Ok(Err("Windows Hello a été annulé".into()));
            }
            let text = CryptographicBuffer::CreateFromByteArray(
                HSTRING::from(salt).to_string().as_bytes(),
            )?;
            let signed = result.Credential()?.RequestSignAsync(&text)?.get()?;
            if signed.Status()? != KeyCredentialStatus::Success {
                return Ok(Err("Windows Hello a été annulé".into()));
            }
            let mut bytes = windows::core::Array::new();
            CryptographicBuffer::CopyToByteArray(&signed.Result()?, &mut bytes)?;
            Ok(Ok(bytes.to_vec()))
        };
        run().map_err(|_| "Windows Hello n'est pas disponible".to_owned())?
    }
}

#[cfg(not(windows))]
mod imp {
    const NO: &str = "Disponible sur Windows seulement";
    pub fn front() -> (isize, String) {
        (0, String::new())
    }
    pub fn type_into(_: isize, _: &[&str]) -> Result<(), String> {
        Err(NO.into())
    }
    pub fn copy(_: &str) -> Result<u32, String> {
        Err(NO.into())
    }
    pub fn clear_copy(_: u32) {}
    pub fn idle() -> u64 {
        0
    }
    pub fn session_locked() -> bool {
        false
    }
    pub fn hello_ready() -> bool {
        false
    }
    pub fn hello_key(_: bool, _: &str) -> Result<Vec<u8>, String> {
        Err(NO.into())
    }
}
pub use imp::*;

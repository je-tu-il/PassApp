//! Le coffre : lecture, écriture, fichiers chiffrés à part, synchronisation par fichier.
use base64::{engine::general_purpose::STANDARD as B64, Engine};
use passapp_crypto_core::{decrypt, encrypt, random_key, seal, unseal, EncryptedPayload};
use passapp_sync_core::{VaultAttachment, VaultDocument, VaultEntry};
use std::{
    fs,
    io::Write,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};
use zeroize::Zeroizing;

pub type Res<T> = Result<T, String>;

pub struct Open {
    pub doc: VaultDocument,
    password: Zeroizing<Vec<u8>>,
}

pub struct Vault {
    pub dir: PathBuf,
    pub open: Option<Open>,
}

pub fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |d| d.as_secs())
}

/// Écrit à côté puis remplace : une coupure de courant ne laisse jamais un coffre à moitié écrit.
pub fn write_safely(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    let temporary = path.with_extension("tmp");
    let mut file = fs::File::create(&temporary)?;
    file.write_all(bytes)?;
    file.sync_all()?;
    drop(file);
    fs::rename(temporary, path)
}

fn pack(doc: &VaultDocument, password: &[u8]) -> Res<Vec<u8>> {
    let plain = Zeroizing::new(serde_json::to_vec(doc).map_err(|_| "Coffre invalide")?);
    let sealed = encrypt(password, &plain).map_err(|_| "Chiffrement impossible")?;
    serde_json::to_vec(&sealed).map_err(|_| "Coffre invalide".into())
}

fn unpack(bytes: &[u8], password: &[u8]) -> Res<VaultDocument> {
    let sealed: EncryptedPayload =
        serde_json::from_slice(bytes).map_err(|_| "Ce fichier n'est pas un coffre PassApp")?;
    let plain =
        Zeroizing::new(decrypt(password, &sealed).map_err(|_| "Mot de passe maître incorrect")?);
    serde_json::from_slice(&plain).map_err(|_| "Contenu du coffre illisible".into())
}

/// Un identifiant de fichier vient d'un coffre partagé : il ne doit jamais sortir du dossier.
fn safe_id(id: &str) -> Res<&str> {
    let ok = !id.is_empty()
        && id.len() < 80
        && id.chars().all(|c| c.is_ascii_alphanumeric() || c == '-');
    ok.then_some(id).ok_or_else(|| "Fichier refusé".into())
}

impl Vault {
    pub fn new(dir: PathBuf) -> Self {
        Self { dir, open: None }
    }
    pub fn path(&self) -> PathBuf {
        self.dir.join("vault.passapp")
    }
    pub fn files(&self) -> PathBuf {
        self.dir.join("fichiers")
    }
    pub fn doc(&self) -> Res<&VaultDocument> {
        self.open
            .as_ref()
            .map(|o| &o.doc)
            .ok_or_else(|| "Coffre verrouillé".into())
    }

    pub fn create(&mut self, password: String) -> Res<()> {
        if self.path().exists() {
            return Err("Un coffre existe déjà".into());
        }
        if password.chars().count() < 8 {
            return Err("Choisis au moins 8 caractères".into());
        }
        let password = Zeroizing::new(password.into_bytes());
        self.store(VaultDocument::empty(), &password)?;
        self.open = Some(Open {
            doc: VaultDocument::empty(),
            password,
        });
        Ok(())
    }

    pub fn unlock(&mut self, password: String) -> Res<()> {
        let password = Zeroizing::new(password.into_bytes());
        let bytes = fs::read(self.path()).map_err(|_| "Impossible de lire le coffre")?;
        let mut doc = unpack(&bytes, &password)?;
        // Les anciens coffres gardaient les fichiers dans les fiches : on les range à part, une fois.
        let mut moved = false;
        for file in doc.entries.iter_mut().flat_map(|e| &mut e.attachments) {
            if let Ok(bytes) = B64.decode(&file.data) {
                if !file.data.is_empty() {
                    let new = self.write_file(&file.name, &file.mime_type, &bytes)?;
                    *file = new;
                    moved = true;
                }
            }
        }
        if moved {
            self.store(doc.clone(), &password)?;
        }
        self.open = Some(Open { doc, password });
        Ok(())
    }

    pub fn check(&self, password: &str) -> bool {
        self.open
            .as_ref()
            .is_some_and(|o| o.password.as_slice() == password.as_bytes())
    }
    pub fn password(&self) -> Res<Zeroizing<Vec<u8>>> {
        self.open
            .as_ref()
            .map(|o| o.password.clone())
            .ok_or_else(|| "Coffre verrouillé".into())
    }

    fn store(&self, doc: VaultDocument, password: &[u8]) -> Res<()> {
        let path = self.path();
        let packed = pack(&doc, password)?;
        for (from, to) in [("bak2", "bak3"), ("bak1", "bak2")] {
            let _ = fs::rename(
                path.with_extension(format!("passapp.{from}")),
                path.with_extension(format!("passapp.{to}")),
            );
        }
        let _ = fs::copy(&path, path.with_extension("passapp.bak1"));
        write_safely(&path, &packed)
            .map_err(|_| "Impossible d'enregistrer. Vérifie la place disponible.".into())
    }

    /// Rien n'est changé en mémoire tant que le disque n'a pas suivi.
    pub fn change<T>(&mut self, edit: impl FnOnce(&mut VaultDocument) -> Res<T>) -> Res<T> {
        let open = self.open.as_ref().ok_or("Coffre verrouillé")?;
        let mut doc = open.doc.clone();
        let result = edit(&mut doc)?;
        doc.updated_at = now();
        self.store(doc.clone(), &open.password)?;
        self.open.as_mut().unwrap().doc = doc;
        Ok(result)
    }

    pub fn save(&mut self, mut entry: VaultEntry) -> Res<VaultEntry> {
        entry.updated_at = now();
        if entry.title.trim().is_empty() {
            return Err("Donne un nom à la fiche".into());
        }
        if entry.id.is_empty() {
            entry.id = uuid::Uuid::new_v4().to_string();
        }
        let saved = entry.clone();
        self.change(|doc| {
            match doc.entries.iter_mut().find(|e| e.id == entry.id) {
                Some(old) => *old = entry,
                None => doc.entries.push(entry),
            }
            Ok(())
        })?;
        self.clean();
        Ok(saved)
    }

    pub fn delete(&mut self, id: &str) -> Res<()> {
        self.change(|doc| {
            doc.entries.retain(|e| e.id != id);
            doc.deleted.insert(id.to_owned(), now());
            Ok(())
        })?;
        self.clean();
        Ok(())
    }

    /// Ajoute ce qui n'y est pas déjà : même site, même identifiant, même secret.
    pub fn import(&mut self, items: Vec<VaultEntry>) -> Res<usize> {
        let mut items = items;
        for file in items.iter_mut().flat_map(|e| &mut e.attachments) {
            let bytes = B64.decode(&file.data).unwrap_or_default();
            *file = self.write_file(&file.name, &file.mime_type, &bytes)?;
        }
        self.change(|doc| {
            let same = |a: &VaultEntry, b: &VaultEntry| {
                a.title == b.title
                    && a.username == b.username
                    && a.password.as_deref().unwrap_or("") == b.password.as_deref().unwrap_or("")
                    && a.totp_secret.as_deref().unwrap_or("")
                        == b.totp_secret.as_deref().unwrap_or("")
                    && a.notes.as_deref().unwrap_or("") == b.notes.as_deref().unwrap_or("")
            };
            let before = doc.entries.len();
            for mut item in items {
                if item.title.trim().is_empty() {
                    continue;
                }
                if let Some(have) = doc.entries.iter_mut().find(|e| same(e, &item)) {
                    // Déjà là : on ne garde que les fichiers qu'il n'avait pas
                    for file in item.attachments {
                        if !have.attachments.iter().any(|f| f.name == file.name) {
                            have.attachments.push(file);
                            have.updated_at = now();
                        }
                    }
                    continue;
                }
                item.id = uuid::Uuid::new_v4().to_string();
                item.updated_at = now();
                doc.entries.push(item);
            }
            Ok(doc.entries.len() - before)
        })
    }

    pub fn change_password(&mut self, current: &str, new: String) -> Res<()> {
        if !self.check(current) {
            return Err("Mot de passe actuel incorrect".into());
        }
        if new.chars().count() < 8 {
            return Err("Choisis au moins 8 caractères".into());
        }
        let new = Zeroizing::new(new.into_bytes());
        self.store(self.doc()?.clone(), &new)?;
        self.open.as_mut().unwrap().password = new;
        // Les copies de secours s'ouvrent encore avec l'ancien mot de passe : on les retire.
        for n in 1..=3 {
            let _ = fs::remove_file(self.path().with_extension(format!("passapp.bak{n}")));
        }
        Ok(())
    }

    // Fichiers : chacun a sa clé, gardée dans la fiche.

    pub fn write_file(&self, name: &str, mime: &str, bytes: &[u8]) -> Res<VaultAttachment> {
        let id = uuid::Uuid::new_v4().to_string();
        let key = Zeroizing::new(random_key().map_err(|_| "Chiffrement impossible")?);
        let sealed = seal(&key, id.as_bytes(), bytes).map_err(|_| "Chiffrement impossible")?;
        fs::create_dir_all(self.files()).map_err(|e| e.to_string())?;
        write_safely(&self.files().join(&id), &sealed)
            .map_err(|_| "Impossible d'enregistrer le fichier. Vérifie la place disponible.")?;
        Ok(VaultAttachment {
            id,
            name: name.to_owned(),
            size: bytes.len() as u64,
            mime_type: mime.to_owned(),
            data: String::new(),
            key: Some(B64.encode(*key)),
            updated_at: now(),
        })
    }

    pub fn read_file(&self, file: &VaultAttachment) -> Res<Vec<u8>> {
        if !file.data.is_empty() {
            return B64
                .decode(&file.data)
                .map_err(|_| "Fichier illisible".into());
        }
        let key: [u8; 32] = file
            .key
            .as_ref()
            .and_then(|k| B64.decode(k).ok())
            .and_then(|k| k.try_into().ok())
            .ok_or("Ce fichier est resté sur l'appareil d'origine")?;
        let sealed = fs::read(self.files().join(safe_id(&file.id)?))
            .map_err(|_| "Ce fichier est resté sur l'appareil d'origine")?;
        unseal(&key, file.id.as_bytes(), &sealed).map_err(|_| "Fichier abîmé".into())
    }

    /// Retire les fichiers qu'aucune fiche ne cite. Une heure de marge : une fiche peut être en cours d'écriture.
    fn clean(&self) {
        let (Ok(doc), Ok(list)) = (self.doc(), fs::read_dir(self.files())) else {
            return;
        };
        for item in list.flatten() {
            let old = item
                .metadata()
                .and_then(|m| m.modified())
                .ok()
                .and_then(|t| t.elapsed().ok())
                .is_some_and(|age| age.as_secs() > 3600);
            let name = item.file_name();
            let known = doc
                .entries
                .iter()
                .flat_map(|e| &e.attachments)
                .any(|f| name.to_str() == Some(&f.id));
            if old && !known {
                let _ = fs::remove_file(item.path());
            }
        }
    }

    /// Fusionne avec un coffre posé dans un dossier partagé (Syncthing, OneDrive, iCloud…). Les fichiers voyagent chiffrés à côté.
    pub fn sync(&mut self, shared: &Path) -> Res<()> {
        let password = self.password()?;
        let mut doc = self.doc()?.clone();
        if shared.exists() {
            let bytes =
                fs::read(shared).map_err(|_| "Le fichier partagé n'est pas lisible".to_owned())?;
            let remote = unpack(&bytes, &password).map_err(|e| {
                if e.starts_with("Mot de passe") {
                    "Le coffre partagé a un autre mot de passe maître".to_owned()
                } else {
                    e
                }
            })?;
            let merged = doc.merge(&remote);
            let settled = merged.entries == remote.entries
                && merged.deleted == remote.deleted
                && merged.custom_folders == remote.custom_folders;
            if merged != doc {
                self.store(merged.clone(), &password)?;
                self.open.as_mut().unwrap().doc = merged.clone();
            }
            doc = merged;
            if settled {
                return self.swap_files(shared, &doc); // Rien de neuf à écrire : le partage reste calme
            }
        }
        let parent = shared.parent().ok_or("Emplacement invalide")?;
        fs::create_dir_all(parent).map_err(|_| "Ce dossier n'est pas accessible")?;
        self.swap_files(shared, &doc)?;
        doc.browsers.clear();
        write_safely(shared, &pack(&doc, &password)?)
            .map_err(|_| "Impossible d'écrire dans le dossier partagé".into())
    }

    fn swap_files(&self, shared: &Path, doc: &VaultDocument) -> Res<()> {
        let there = shared.with_file_name("passapp-fichiers");
        let here = self.files();
        for file in doc.entries.iter().flat_map(|e| &e.attachments) {
            let id = safe_id(&file.id)?;
            let (a, b) = (here.join(id), there.join(id));
            let (from, to) = match (a.exists(), b.exists()) {
                (true, false) => (a, b),
                (false, true) => (b, a),
                _ => continue,
            };
            let _ = fs::create_dir_all(to.parent().unwrap());
            let bytes = fs::read(from).map_err(|_| "Un fichier partagé n'est pas lisible")?;
            write_safely(&to, &bytes).map_err(|_| "Un fichier n'a pas pu être copié")?;
        }
        Ok(())
    }

    /// Copie lisible par la version iPhone : tout en clair, fichiers compris.
    pub fn export(&self) -> Res<Vec<u8>> {
        let mut doc = self.doc()?.clone();
        doc.browsers.clear();
        doc.deleted.clear();
        for file in doc.entries.iter_mut().flat_map(|e| &mut e.attachments) {
            if let Ok(bytes) = self.read_file(file) {
                file.data = B64.encode(bytes);
            }
            file.key = None;
        }
        serde_json::to_vec_pretty(&doc).map_err(|_| "Export impossible".into())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn temporary() -> PathBuf {
        let dir = std::env::temp_dir().join(format!("passapp-{}", uuid::Uuid::new_v4()));
        fs::create_dir_all(&dir).unwrap();
        dir
    }
    fn login(title: &str) -> VaultEntry {
        VaultEntry {
            title: title.into(),
            username: "moi".into(),
            password: Some("secret".into()),
            category: "Personnel".into(),
            ..Default::default()
        }
    }

    #[test]
    fn full_life() {
        let mut v = Vault::new(temporary());
        assert!(v.create("court".into()).is_err());
        v.create("motdepasse1".into()).unwrap();
        assert!(v.create("motdepasse1".into()).is_err());
        let mut e = login("GitHub");
        e.attachments
            .push(v.write_file("a.txt", "text/plain", b"bonjour").unwrap());
        let e = v.save(e).unwrap();
        assert_eq!(v.read_file(&e.attachments[0]).unwrap(), b"bonjour");
        // Changer le mot de passe maître ne bloque plus, et l'ancien ne marche plus
        assert!(v.change_password("faux", "nouveau-mdp".into()).is_err());
        v.change_password("motdepasse1", "nouveau-mdp".into())
            .unwrap();
        v.open = None;
        assert!(v.unlock("motdepasse1".into()).is_err());
        v.unlock("nouveau-mdp".into()).unwrap();
        assert_eq!(v.doc().unwrap().entries.len(), 1);
        assert_eq!(
            v.import(vec![login("GitHub"), login("Autre")]).unwrap(),
            1,
            "GitHub y est déjà : il n'est pas ajouté deux fois"
        );
        fs::remove_dir_all(&v.dir).unwrap();
    }

    #[test]
    fn two_computers() {
        let shared = temporary();
        let file = shared.join("vault.passapp");
        let (mut a, mut b) = (Vault::new(temporary()), Vault::new(temporary()));
        a.create("motdepasse1".into()).unwrap();
        b.create("motdepasse1".into()).unwrap();
        let mut e = login("A");
        e.attachments
            .push(a.write_file("p.png", "image/png", b"image").unwrap());
        let e = a.save(e).unwrap();
        b.save(login("B")).unwrap();
        a.sync(&file).unwrap();
        b.sync(&file).unwrap();
        a.sync(&file).unwrap();
        assert_eq!(a.doc().unwrap().entries.len(), 2);
        assert_eq!(b.read_file(&e.attachments[0]).unwrap(), b"image");
        // Une suppression reste une suppression
        std::thread::sleep(std::time::Duration::from_millis(1100));
        a.delete(&e.id).unwrap();
        a.sync(&file).unwrap();
        b.sync(&file).unwrap();
        a.sync(&file).unwrap();
        assert_eq!(a.doc().unwrap().entries.len(), 1);
        assert_eq!(b.doc().unwrap().entries.len(), 1);
        for d in [&a.dir, &b.dir, &shared] {
            fs::remove_dir_all(d).unwrap();
        }
    }

    #[test]
    fn old_vault_keeps_its_files() {
        let mut v = Vault::new(temporary());
        let mut doc = VaultDocument::empty();
        let mut e = login("Ancien");
        e.id = "1".into();
        e.attachments.push(VaultAttachment {
            id: "x".into(),
            name: "n.txt".into(),
            data: B64.encode("avant"),
            ..Default::default()
        });
        doc.entries.push(e);
        v.store(doc, b"motdepasse1").unwrap();
        v.unlock("motdepasse1".into()).unwrap();
        let file = v.doc().unwrap().entries[0].attachments[0].clone();
        assert!(file.data.is_empty());
        assert_eq!(v.read_file(&file).unwrap(), b"avant");
        assert!(String::from_utf8(v.export().unwrap())
            .unwrap()
            .contains(&B64.encode("avant")));
        assert!(safe_id("../vault").is_err());
        fs::remove_dir_all(&v.dir).unwrap();
    }
}

export type Attachment = { id: string; name: string; size: number; mime_type: string; data: string; key?: string; updated_at: number }
export type FieldKind = 'text' | 'secret' | 'pin' | 'email' | 'phone' | 'url' | 'multiline'
export type Field = { id: string; label: string; value: string; kind: FieldKind }
/** Même forme que dans le coffre, côté Rust et côté iPhone */
export type Entry = {
  id: string; title: string; username: string; password?: string | null; url?: string | null; notes?: string | null
  totp_secret?: string | null; category: string; favorite: boolean; updated_at: number
  folder?: string | null; item_type?: string | null; attachments: Attachment[]; fields: Field[]
}
export type Status = {
  exists: boolean; locked: boolean; accent: string; theme: string; lock_minutes: number; sync_path: string | null
  hello: boolean; hello_ready: boolean; autostart: boolean; browsers: string[]; shortcut: string | null; windows: boolean
}
export type Code = { code: string; left: number; period: number }

import PDFKit
import QuickLook
import SwiftUI

/// Une fiche ouverte : toucher une ligne la copie.
struct EntryView: View {
    @EnvironmentObject private var vault: VaultModel
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var revealed: Set<String> = []
    @State private var editing = false
    @State private var deleting = false
    @State private var file: VaultAttachment?

    var body: some View {
        ZStack {
            Backdrop()
            if let entry = vault.entries.first(where: { $0.id == id }) {
                ScrollView { content(entry) }
                    .toolbar {
                        ToolbarItemGroup(placement: .navigationBarTrailing) {
                            Button {
                                var changed = entry
                                changed.favorite.toggle()
                                vault.save(changed)
                            } label: { Image(systemName: entry.favorite ? "star.fill" : "star") }
                            .accessibilityLabel(entry.favorite ? "Retirer des favoris" : "Ajouter aux favoris")
                            Button("Modifier") { editing = true }
                        }
                    }
                    .sheet(isPresented: $editing) { EntryEditor(entry: entry, parts: [], isNew: false) }
                    .confirmationDialog("Supprimer « \(entry.title) » ? C'est définitif.", isPresented: $deleting, titleVisibility: .visible) {
                        Button("Supprimer", role: .destructive) { vault.delete(entry); dismiss() }
                    }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $file) { FileViewer(file: $0) }
    }

    private func content(_ entry: VaultEntry) -> some View {
        VStack(spacing: 14) {
            Badge(title: entry.title, type: entry.itemType ?? "login", size: 84)
            Text(entry.title).font(.title.weight(.heavy)).multilineTextAlignment(.center).padding(.bottom, 8)
            if let otp = entry.totpSecret.flatMap(OTP.init) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Code à usage unique").font(.subheadline).foregroundStyle(.secondary)
                    OTPView(otp: otp, large: true) { vault.copy($0, "Code") }
                }
                .padding(18).card()
            }
            let lines = filled(entry)
            if !lines.isEmpty {
                VStack(spacing: 0) {
                    ForEach(lines) { field in
                        line(field)
                        if field.id != lines.last?.id { Divider().padding(.leading, 18) }
                    }
                }
                .card()
            }
            if !entry.attachments.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 10) {
                    ForEach(entry.attachments) { item in
                        Button { file = item } label: { FileTile(file: item) }.buttonStyle(.plain)
                    }
                }
            }
            if let notes = entry.notes, !notes.isEmpty {
                Text(notes).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(18).card()
            }
            Button("Supprimer", role: .destructive) { deleting = true }.frame(minHeight: 50)
        }
        .padding(18)
    }

    private func filled(_ entry: VaultEntry) -> [VaultField] {
        var list: [VaultField] = []
        func add(_ id: String, _ label: String, _ kind: VaultField.Kind, _ value: String?) {
            guard let value, !value.isEmpty else { return }
            var field = VaultField(label, kind, value: value)
            field.id = id
            list.append(field)
        }
        add("username", "Identifiant", .text, entry.username)
        add("password", "Mot de passe", .secret, entry.password)
        add("url", "Site web", .url, entry.url)
        return list + entry.fields.filter { !$0.value.isEmpty }
    }

    private func line(_ field: VaultField) -> some View {
        HStack(spacing: 8) {
            Button { vault.copy(field.value, field.label) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(field.label).font(.subheadline).foregroundStyle(.secondary)
                    if field.hidden, !revealed.contains(field.id) {
                        Text("••••••••••").font(.body.weight(.semibold))
                    } else {
                        Text(field.value).font(field.hidden ? .body.monospaced().weight(.semibold) : .body.weight(.semibold)).multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Copie")
            if field.hidden {
                Button { if revealed.remove(field.id) == nil { revealed.insert(field.id) } } label: {
                    Image(systemName: revealed.contains(field.id) ? "eye.slash" : "eye").frame(width: 44, height: 44)
                }
                .accessibilityLabel(revealed.contains(field.id) ? "Masquer" : "Afficher")
            } else if field.kind == .url, let url = URL(string: field.value.contains("://") ? field.value : "https://" + field.value) {
                Link(destination: url) { Image(systemName: "arrow.up.right").frame(width: 44, height: 44) }.accessibilityLabel("Ouvrir le site")
            }
        }
        .padding(.leading, 18).padding(.trailing, 8).padding(.vertical, 12)
    }
}

struct FileTile: View {
    let file: VaultAttachment

    private var icon: String {
        switch (file.name as NSString).pathExtension.lowercased() {
        case "pdf": return "doc.richtext.fill"
        case "doc", "docx", "pages", "rtf", "txt": return "doc.text.fill"
        case "xls", "xlsx", "csv", "numbers": return "tablecells.fill"
        case "jpg", "jpeg", "png", "heic", "gif", "webp": return "photo.fill"
        case "mp4", "mov": return "play.rectangle.fill"
        default: return "doc.fill"
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 30)).foregroundStyle(.tint).frame(height: 40)
            Text(file.name).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
            Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file)).font(.caption).foregroundStyle(.secondary)
        }
        .padding(10).frame(maxWidth: .infinity, minHeight: 124).card()
    }
}

/// Photos et PDF s'affichent depuis la mémoire. Word, Excel et le reste passent par Aperçu.
struct FileViewer: View {
    @EnvironmentObject private var vault: VaultModel
    @Environment(\.dismiss) private var dismiss
    let file: VaultAttachment
    @State private var content: Content?
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    private enum Content { case image(UIImage), pdf(PDFDocument), other(URL), unreadable }

    var body: some View {
        NavigationStack {
            Group {
                switch content {
                case .image(let image):
                    GeometryReader { area in
                        ScrollView([.horizontal, .vertical]) {
                            Image(uiImage: image).resizable().scaledToFit()
                                .frame(width: area.size.width * zoom * pinch).frame(minHeight: area.size.height)
                        }
                    }
                    .gesture(MagnificationGesture().updating($pinch) { value, state, _ in state = value }.onEnded { zoom = min(6, max(1, zoom * $0)) })
                    .onTapGesture(count: 2) { withAnimation { zoom = zoom > 1 ? 1 : 2.5 } }
                    .accessibilityLabel(file.name)
                case .pdf(let document): PDFReader(document: document).ignoresSafeArea(edges: .bottom)
                case .other(let url): Preview(url: url).ignoresSafeArea(edges: .bottom)
                case .unreadable: Text("Ce fichier n'est pas lisible.").foregroundStyle(.secondary)
                case nil: ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(file.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } } }
        }
        .task {
            guard let data = vault.read(file) else { content = .unreadable; return }
            if let image = UIImage(data: data) { content = .image(image) }
            else if let document = PDFDocument(data: data) { content = .pdf(document) }
            else if let url = try? FileStore.temporaryCopy(data, name: file.name) { content = .other(url) }
            else { content = .unreadable }
        }
        .onDisappear { FileStore.eraseTemporaryCopies() }
    }
}

private struct PDFReader: UIViewRepresentable {
    let document: PDFDocument

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.document = document
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {}
}

private struct Preview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Source { Source(url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {}

    final class Source: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(_ url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}

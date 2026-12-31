import SwiftUI
import PhotosUI

struct AnimCell: View {
    let sid: String
    @EnvironmentObject var lib: Library
    @State private var data: Data?
    var body: some View {
        Group {
            if let data { AnimView(data: data) } else { Color.clear }
        }
        .allowsHitTesting(false)
        .task { data = lib.data(sid) }
    }
}

struct HomeView: View {
    @EnvironmentObject var lib: Library
    @State private var showNew = false
    @State private var showSettings = false
    @State private var path: [String] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if lib.packs.isEmpty { emptyState } else { list }
            }
            .navigationTitle("Stickify")
            .navigationDestination(for: String.self) { id in PackView(packID: id) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                }
            }
            .sheet(isPresented: $showNew) { NewPackSheet { id in path.append(id) } }
            .sheet(isPresented: $showSettings) { SettingsView() }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "face.smiling").font(.system(size: 64)).foregroundStyle(.tint)
            Text(tr("ما عندك حزم ستيكرات بعد", "No sticker packs yet")).font(.title3.bold())
            Text(tr("اضغط + بالزاوية لإنشاء أول حزمة", "Tap + in the corner to create your first pack"))
                .foregroundStyle(.secondary)
        }.padding()
    }

    private var list: some View {
        List {
            ForEach(lib.packs) { pack in
                NavigationLink(value: pack.id) { PackRow(pack: pack) }
            }
            .onDelete { offsets in
                let ids = offsets.map { lib.packs[$0].id }
                for id in ids { lib.deletePack(id) }
            }
        }
    }
}

struct PackRow: View {
    @EnvironmentObject var lib: Library
    let pack: PackMeta
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                if let f = pack.stickers.first {
                    if pack.animated {
                        AnimCell(sid: f.id).padding(6)
                    } else {
                        Image(uiImage: lib.thumb(f.id)).resizable().scaledToFit().padding(6)
                    }
                } else {
                    Image(systemName: "face.smiling").foregroundStyle(.secondary)
                }
            }
            .frame(width: 56, height: 56)
            .background(Color.gray.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(pack.name).font(.headline)
                Text("\(pack.stickers.count)/30 · " + (pack.animated ? tr("متحركة", "Animated") : tr("صور", "Images")) + " · " + sizeText)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var sizeText: String {
        let bytes = pack.stickers.reduce(0) { sum, s in
            let image = (try? FileManager.default.attributesOfItem(atPath: lib.url(s.id).path)[.size] as? Int) ?? 0
            let sound = (try? FileManager.default.attributesOfItem(atPath: lib.soundURL(s.id).path)[.size] as? Int) ?? 0
            return sum + image + sound
        }
        return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}

struct NewPackSheet: View {
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("publisher") private var defaultPublisher = ""
    @State private var animated = false
    @State private var name = ""
    @State private var publisher = ""
    var onCreate: (String) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section(tr("نوع الحزمة", "Pack type")) {
                    typeRow(false, "photo", tr("صور", "Images"), tr("قص وتكبير وإضافة نص", "Crop, zoom and add text"))
                    typeRow(true, "film", tr("متحركة (فيديو أو GIF)", "Animated (video or GIF)"), tr("تحويل فيديو أو GIF لستيكر", "Turn a video or GIF into a sticker"))
                }
                Section {
                    TextField(tr("اسم الحزمة", "Pack name"), text: $name)
                    TextField(tr("الناشر", "Publisher"), text: $publisher)
                }
            }
            .navigationTitle(tr("حزمة جديدة", "New pack"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { publisher = defaultPublisher }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button(tr("إلغاء", "Cancel")) { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("إنشاء", "Create")) {
                        let n = name.trimmingCharacters(in: .whitespaces)
                        let pub = publisher.trimmingCharacters(in: .whitespaces)
                        let id = lib.addPack(name: n, publisher: pub.isEmpty ? "Stickify" : pub, animated: animated)
                        dismiss()
                        onCreate(id)
                    }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }

    private func typeRow(_ value: Bool, _ icon: String, _ title: String, _ sub: String) -> some View {
        Button { animated = value } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.title2).frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(sub).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if animated == value { Image(systemName: "checkmark.circle.fill").foregroundStyle(.tint) }
            }
        }.buttonStyle(.plain)
    }
}

struct PackView: View {
    let packID: String
    @EnvironmentObject var lib: Library
    @State private var pick: PhotosPickerItem?
    @State private var job: EditJob?
    @State private var loading = false
    @State private var message: String?
    @State private var detail: StickerMeta?
    @State private var showRename = false
    @State private var newName = ""
    @State private var sending = false
    @State private var showTip = false
    @AppStorage("previewTipShown") private var tipShown = false
    @AppStorage("accent") private var accent = 0

    private var pack: PackMeta? { lib.packs.first { $0.id == packID } }

    var body: some View {
        Group {
            if let pack { content(pack) } else { Text("") }
        }
    }

    private func content(_ pack: PackMeta) -> some View {
        let filter: PHPickerFilter = pack.animated ? .any(of: [.videos, .images]) : .images
        return VStack(spacing: 10) {
            Text("\(pack.publisher) · \(pack.stickers.count)/30").font(.footnote).foregroundStyle(.secondary)
            ScrollView {
                if pack.stickers.isEmpty {
                    Text(pack.animated
                         ? tr("اضغط + واختر فيديو أو GIF", "Tap + and pick a video or GIF")
                         : tr("اضغط + واختر صورة", "Tap + and pick a photo"))
                        .foregroundStyle(.secondary).padding(.top, 60)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 10)], spacing: 10) {
                    ForEach(pack.stickers) { s in
                        Button { detail = s } label: {
                            ZStack {
                                Image(uiImage: lib.thumb(s.id)).resizable().scaledToFit()
                            }
                            .padding(6)
                            .aspectRatio(1, contentMode: .fit)
                            .background(Color.gray.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                            .overlay(alignment: .bottomTrailing) {
                                Text(s.emojis.first ?? "").font(.caption).padding(3)
                            }
                            .overlay {
                                if showTip && s.id == pack.stickers.first?.id {
                                    Text(tr("انقر للمعاينة", "Tap to preview"))
                                        .font(.caption2.bold())
                                        .multilineTextAlignment(.center)
                                        .padding(6)
                                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                                        .shadow(radius: 4)
                                        .transition(.move(edge: .bottom).combined(with: .opacity))
                                }
                            }
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal)
            }
            Button {
                send(pack)
            } label: {
                ZStack {
                    // the hidden label keeps the button height unchanged
                    Label(tr("إضافة إلى واتساب", "Add to WhatsApp"), systemImage: "paperplane.fill")
                        .opacity(sending ? 0 : 1)
                    if sending { ProgressView().tint(Palette.colors[min(accent, Palette.colors.count - 1)]) }
                }
                .frame(maxWidth: .infinity).padding()
                .foregroundStyle(.white)
                .background(sending ? Color.gray.opacity(0.2) : Color.green, in: RoundedRectangle(cornerRadius: 16))
            }
            .disabled(sending)
            .padding(.horizontal).padding(.bottom, 8)
        }
        .task(id: pack.stickers.isEmpty) { await showPreviewTip(pack) }
        .navigationTitle(pack.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack {
                    Menu {
                        Button(tr("إعادة تسمية", "Rename")) { newName = pack.name; showRename = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                    PhotosPicker(selection: $pick, matching: filter) {
                        Image(systemName: "plus.circle.fill").font(.title2)
                    }.disabled(pack.stickers.count >= 30)
                }
            }
        }
        .overlay {
            if loading {
                ProgressView().padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .onChange(of: pick) { _ in Task { await loadPick(pack.animated) } }
        .fullScreenCover(item: $job) { j in
            StickerEditor(packID: packID, animatedPack: pack.animated, source: j.source)
        }
        .sheet(item: $detail) { s in StickerDetail(packID: packID, sticker: s) }
        .alert(tr("إعادة تسمية", "Rename"), isPresented: $showRename) {
            TextField(tr("اسم الحزمة", "Pack name"), text: $newName)
            Button(tr("حفظ", "Save")) {
                let n = newName.trimmingCharacters(in: .whitespaces)
                if !n.isEmpty { lib.rename(packID, name: n) }
            }
            Button(tr("إلغاء", "Cancel"), role: .cancel) {}
        }
        .alert(tr("تنبيه", "Notice"), isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private func send(_ pack: PackMeta) {
        if let problem = WhatsApp.check(pack) { message = problem; return }
        sending = true
        let library = lib
        Task.detached(priority: .userInitiated) {
            let data = WhatsApp.prepare(pack, lib: library)
            await MainActor.run {
                sending = false
                if let data { WhatsApp.open(data) }
                else { message = tr("فشل تجهيز البيانات", "Failed to prepare data") }
            }
        }
    }

    @MainActor
    private func showPreviewTip(_ pack: PackMeta) async {
        guard pack.animated, !pack.stickers.isEmpty, !tipShown else { return }
        tipShown = true
        withAnimation { showTip = true }
        try? await Task.sleep(nanoseconds: 4_000_000_000)
        withAnimation { showTip = false }
    }

    @MainActor
    private func loadPick(_ animated: Bool) async {
        guard let item = pick else { return }
        loading = true
        if animated, let m = try? await item.loadTransferable(type: Movie.self) {
            job = EditJob(source: .video(m.url))
        } else if let d = try? await item.loadTransferable(type: Data.self) {
            if animated {
                if let g = Imaging.gifFrames(d) {
                    job = EditJob(source: .gif(g.frames, g.delays))
                } else {
                    message = tr("الحزمة المتحركة تقبل فيديو أو GIF فقط", "Animated packs accept video or GIF only")
                }
            } else if let ui = UIImage(data: d) {
                job = EditJob(source: .image(Imaging.normalize(ui)))
            }
        }
        loading = false
        pick = nil
    }
}

struct StickerDetail: View {
    let packID: String
    let sticker: StickerMeta
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss
    @State private var emoji = "😀"
    @State private var sound: Data?
    @State private var ready = false
    @State private var compressing = false
    @State private var version = 0
    @State private var note: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let d = lib.data(sticker.id) {
                        ZStack(alignment: .bottomTrailing) {
                            if lib.packs.first(where: { $0.id == packID })?.animated == true {
                                if ready {
                                    StickerPlayer(data: d, sound: sound, compressing: compressing, onCompress: compress)
                                        .id(version)
                                }
                            } else { AnimView(data: d).frame(width: 200, height: 200) }
                            Text(emoji).font(.system(size: 48)).padding(6)
                        }
                    }
                    if let note { Text(note).font(.footnote).foregroundStyle(.secondary) }
                    if lib.packs.first(where: { $0.id == packID })?.animated == true, ready { SoundSection(sound: $sound) }
                    EmojiGrid(selection: $emoji)
                }.padding()
            }
            .navigationTitle(tr("ستيكر", "Sticker"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { emoji = sticker.emojis.first ?? "😀"; sound = lib.soundData(sticker.id); ready = true }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .destructive) {
                        lib.deleteSticker(packID, sticker.id)
                        dismiss()
                    } label: { Image(systemName: "trash") }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(tr("تم", "Done")) {
                        lib.setEmojis(packID, sticker.id, [emoji])
                        lib.setSound(packID, sticker.id, sound)
                        dismiss()
                    }
                }
            }
        }
    }

    private func compress() {
        guard !compressing, let old = lib.data(sticker.id) else { return }
        if old.count <= Imaging.animatedTarget {
            note = tr("حجمه مناسب ولا يحتاج ضغط", "Already small enough")
            return
        }
        compressing = true
        note = nil
        Task.detached(priority: .userInitiated) {
            let new = Imaging.recompress(old)
            await MainActor.run {
                compressing = false
                // the sticker may have been deleted while compressing
                guard lib.packs.contains(where: { $0.stickers.contains { $0.id == sticker.id } }) else { return }
                if let new, new.count < old.count {
                    lib.writeSticker(sticker.id, new)
                    version += 1
                    note = "\(old.count / 1000) KB → \(new.count / 1000) KB"
                } else {
                    note = tr("تعذر ضغط الستيكر أكثر", "Could not compress this sticker further")
                }
            }
        }
    }
}

enum SettingsSheet: Identifiable {
    case share(URL)
    case picker
    var id: String {
        switch self {
        case .share(let u): return "share-" + u.absoluteString
        case .picker: return "picker"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var lib: Library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lang") private var lang = "ar"
    @AppStorage("theme") private var theme = 0
    @AppStorage("accent") private var accent = 0
    @AppStorage("publisher") private var publisher = ""

    @State private var sheet: SettingsSheet?
    @State private var showWipe = false
    @State private var status: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    languageSection
                    appearanceSection
                    SCard(tr("افتراضيات", "Defaults")) {
                        SRow(icon: "person.fill", title: tr("اسم الناشر الافتراضي", "Default publisher name"))
                        TextField(tr("الاسم", "Name"), text: $publisher)
                            .padding(12)
                            .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    backupSection
                    SCard(tr("حول", "About")) {
                        HStack {
                            SRow(icon: "info.circle", title: tr("الإصدار", "Version"))
                            Text("2.0").foregroundStyle(.secondary)
                        }
                    }
                    linksSection
                    Button { showWipe = true } label: {
                        SCard(nil) { SRow(icon: "trash", title: tr("مسح كل البيانات", "Delete all data"), tint: .red) }
                    }.buttonStyle(.plain)
                    VStack(spacing: 4) {
                        Text("أبرأ ذمتي من أي استخدام غير لائق للتطبيق")
                        Text("I disclaim any responsibility for inappropriate use of this app")
                    }
                    .foregroundStyle(.red).font(.footnote.bold()).multilineTextAlignment(.center).padding(.horizontal)
                }.padding()
            }
            .navigationTitle(tr("الإعدادات", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button(tr("تم", "Done")) { dismiss() } }
            }
            .confirmationDialog(tr("مسح كل الحزم والستيكرات؟", "Delete all packs and stickers?"),
                                isPresented: $showWipe, titleVisibility: .visible) {
                Button(tr("مسح", "Delete"), role: .destructive) { lib.deleteAll() }
            }
            .sheet(item: $sheet) { s in
                switch s {
                case .share(let u):
                    ShareSheet(url: u)
                case .picker:
                    DocumentPicker { url in handlePick(url) }
                }
            }
        }
    }

    private var languageSection: some View {
        SCard(tr("اللغة", "Language")) {
            Picker("", selection: $lang) {
                Text("العربية").tag("ar")
                Text("English").tag("en")
            }.pickerStyle(.segmented)
        }
    }

    private var appearanceSection: some View {
        SCard(tr("المظهر", "Appearance")) {
            Picker("", selection: $theme) {
                Text(tr("تلقائي", "System")).tag(0)
                Text(tr("فاتح", "Light")).tag(1)
                Text(tr("داكن", "Dark")).tag(2)
            }.pickerStyle(.segmented)
            HStack(spacing: 12) {
                SRow(icon: "paintpalette.fill", title: tr("لون التطبيق", "Accent color"))
                ForEach(0..<Palette.colors.count, id: \.self) { i in
                    Circle().fill(Palette.colors[i]).frame(width: 26, height: 26)
                        .overlay(Circle().stroke(Color.primary, lineWidth: accent == i ? 3 : 0))
                        .onTapGesture { accent = i }
                }
            }
        }
    }

    private var backupSection: some View {
        SCard(tr("النسخ الاحتياطي", "Backup")) {
            Button {
                if let u = lib.makeBackup() { status = nil; sheet = .share(u) }
                else { status = tr("تعذر إنشاء النسخة", "Could not create the backup") }
            } label: { SRow(icon: "square.and.arrow.up", title: tr("إنشاء نسخة احتياطية (ZIP)", "Create backup (ZIP)")) }
            .buttonStyle(.plain)
            .disabled(lib.packs.isEmpty)
            .opacity(lib.packs.isEmpty ? 0.4 : 1)
            Button {
                status = nil
                sheet = .picker
            } label: { SRow(icon: "square.and.arrow.down", title: tr("استرجاع من نسخة احتياطية", "Restore from backup")) }
            .buttonStyle(.plain)
            if let status {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var linksSection: some View {
        SCard(tr("حسابي", "Follow me")) {
            linkRow(logo: "XLogo", title: "Spidey", url: "https://x.com/sh_hhv")
        }
    }

    @ViewBuilder
    private func linkRow(logo: String, title: String, url: String) -> some View {
        if let u = URL(string: url) {
            Link(destination: u) {
                HStack(spacing: 12) {
                    logoImage(logo)
                    Text(title)
                    Spacer()
                }
            }
        }
    }

    @ViewBuilder
    private func logoImage(_ name: String) -> some View {
        if UIImage(named: name) != nil {
            Image(name).renderingMode(.template).resizable().scaledToFit()
                .frame(width: 16, height: 16)
                .frame(width: 36, height: 36)
                .foregroundStyle(Color.accentColor)
                .background(Color.accentColor.opacity(0.15), in: Circle())
        } else {
            Image(systemName: "link")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 36, height: 36)
                .foregroundStyle(Color.accentColor)
                .background(Color.accentColor.opacity(0.15), in: Circle())
        }
    }

    private func handlePick(_ url: URL?) {
        sheet = nil
        guard let url else { return }
        guard let d = try? Data(contentsOf: url), let n = lib.restore(d) else {
            status = tr("الملف غير صالح أو تالف", "The file is invalid or corrupted")
            return
        }
        status = tr("تم استرجاع \(n) حزمة", "Restored \(n) pack(s)")
    }
}

// Settings building blocks: same cards and round icons as the rest of the app
struct SCard<Content: View>: View {
    let title: String?
    @ViewBuilder var content: Content
    init(_ title: String?, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title { Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct SRow: View {
    let icon: String
    let title: String
    var tint = Color.accentColor
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 36, height: 36)
                .foregroundStyle(tint)
                .background(tint.opacity(0.15), in: Circle())
            Text(title).foregroundStyle(tint == .red ? Color.red : Color.primary)
            Spacer(minLength: 0)
        }
    }
}

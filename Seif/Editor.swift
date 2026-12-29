import PhotosUI
import SwiftUI

struct Draft: Identifiable { let id = UUID(); var doc: Doc; var scan: Int? = nil }

/// Новый документ и правка: снимки, распознавание, поля
struct Editor: View {
    @EnvironmentObject var safe: Safe
    let draft: Draft, done: (Doc?) -> Void
    @State private var doc: Doc
    @State private var fresh: [Int: UIImage] = [:]
    @State private var side = 0
    @State private var target: Int? // какую сторону снимаем; nil: обе подряд
    @State private var camera = false
    @State private var library = false
    @State private var reading = false
    @State private var asked = false
    @State private var deleting = false
    @State private var leaving = false
    @State private var picked: [PhotosPickerItem] = []

    init(draft: Draft, done: @escaping (Doc?) -> Void) { self.draft = draft; self.done = done; _doc = State(initialValue: draft.doc) }
    private var isNew: Bool { doc.id.isEmpty }
    private var images: [UIImage?] { [0, 1].map { fresh[$0] ?? safe.image(doc.sides[$0]) } }

    var body: some View {
        NavigationStack {
            Group { if images.allSatisfy({ $0 == nil }) { start } else { form } }
                .background(Color.ink.ignoresSafeArea())
                .navigationTitle(isNew ? doc.type.title : "Изменить").navigationBarTitleDisplayMode(.inline).toolbarColorScheme(.dark, for: .navigationBar).toolbarBackground(Color.ink, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) { Button { if fresh.isEmpty && doc == draft.doc { done(nil) } else { leaving = true } } label: { Text("Отмена").foregroundColor(.white) } }
                    if !images.allSatisfy({ $0 == nil }) { ToolbarItem(placement: .navigationBarTrailing) { Button(action: save) { Text("Сохранить").bold().foregroundColor(.white) } } }
                }
        }
        .overlay { if reading { VStack(spacing: 14) { ProgressView().tint(.white).controlSize(.large); Text("Читаю документ").font(.headline).foregroundColor(.white) }.padding(26).background(Color.deep, in: RoundedRectangle(cornerRadius: 20)) } }
        .overlay(alignment: .top) { Toast() }
        .fullScreenCover(isPresented: $camera) { DocumentCamera { pages in camera = false; Task { await take(pages) } }.ignoresSafeArea() }
        .photosPicker(isPresented: $library, selection: $picked, maxSelectionCount: target == nil ? 2 : 1, selectionBehavior: .ordered, matching: .images)
        .onChange(of: picked) { items in
            guard !items.isEmpty else { return }
            picked = []; reading = true
            Task { var pages: [UIImage] = []; for i in items { if let data = try? await i.loadTransferable(type: Data.self), let image = UIImage(data: data) { pages.append(await Reader.flattened(image)) } }; if pages.isEmpty { reading = false; safe.toast = SafeError.noImage.errorDescription } else { await take(pages) } }
        }
        .confirmationDialog("Удалить «\(doc.title)»?", isPresented: $deleting, titleVisibility: .visible) { Button("Удалить", role: .destructive) { safe.delete(draft.doc); done(nil) } } message: { Text("Вернуть документ можно будет только из копии, если она есть.") }
        .confirmationDialog("Закрыть без сохранения?", isPresented: $leaving, titleVisibility: .visible) { Button("Закрыть", role: .destructive) { done(nil) } }
        .onAppear { if !asked { asked = true; if let s = draft.scan { side = s; shoot(s) } else if isNew { shoot(nil) } } }
        .interactiveDismissDisabled()
    }

    private var start: some View {
        VStack(spacing: 18) {
            Spacer(); Weave().aspectRatio(1.586, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 18))
            Text("Снимите обе стороны подряд: сначала лицевую, потом обратную. Телефон сам найдёт края и прочитает номер и срок, если они есть в машинной зоне.").multilineTextAlignment(.center).foregroundColor(.white.opacity(0.9)); Spacer()
            if DocumentCamera.available { Button { shoot(nil) } label: { Label("Сканировать", systemImage: "doc.viewfinder") }.buttonStyle(MainButton()) }
            Button { target = nil; library = true } label: { Label("Выбрать из фото", systemImage: "photo.on.rectangle") }.buttonStyle(MainButton(style: DocumentCamera.available ? 1 : 0))
        }.padding(20).frame(maxWidth: 520).frame(maxWidth: .infinity)
    }
    private var form: some View {
        ScrollView {
            VStack(spacing: 18) {
                FlipCard(images: images, labels: doc.type.sides, side: $side, onEmpty: { shoot($0) }).frame(maxHeight: 420).padding(.horizontal, 18).padding(.top, 10)
                HStack(spacing: 10) {
                    Button { if let i = images[side] { fresh[side] = Reader.turned(i) } } label: { Label("Повернуть", systemImage: "rotate.right") }.disabled(images[side] == nil)
                    Menu { if DocumentCamera.available { Button { shoot(side) } label: { Label("Камерой", systemImage: "camera") } }; Button { target = side; library = true } label: { Label("Из фото", systemImage: "photo") } } label: { Label("Переснять", systemImage: "camera") }
                }.buttonStyle(Pill())
                VStack(alignment: .leading, spacing: 16) {
                    Text("Поля необязательны. Проверьте то, что прочитал телефон.").font(.subheadline).foregroundColor(.mute)
                    if doc.type == .other { input("Название", $doc.name, id: "name") }
                    ForEach(doc.type.fields, id: \.self) { f in if f.isDate { DateField(title: f.title, value: $doc[f]) } else { input(f.title, $doc[f], id: f.rawValue, code: f.isCode, phone: f == .phone) } }
                    VStack(alignment: .leading, spacing: 7) { Text("Заметка").font(.subheadline).foregroundColor(.mute); TextField("", text: $doc.note, axis: .vertical).lineLimit(3...8).padding(.vertical, 12).field() }
                    Button("Сохранить", action: save).buttonStyle(MainButton(style: 2)).padding(.top, 4)
                    if !isNew { Button("Удалить документ") { deleting = true }.buttonStyle(MainButton(style: 3)) }
                }.padding(.horizontal, 18).padding(.vertical, 22).sheetBackground()
            }.frame(maxWidth: 560).frame(maxWidth: .infinity)
        }.scrollDismissesKeyboard(.interactively)
    }
    private func input(_ title: String, _ text: Binding<String>, id: String, code: Bool = false, phone: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 7) { Text(title).font(.subheadline).foregroundColor(.mute); TextField("", text: text).autocorrectionDisabled().textInputAutocapitalization(code ? .characters : .words).keyboardType(phone ? .phonePad : .default).font(code ? .system(.body, design: .monospaced) : .body).field().accessibilityIdentifier("field-\(id)") }
    }
    private func shoot(_ s: Int?) {
        target = s
        #if DEBUG
        if Samples.camera { Task { await take(Samples.pages) }; return }
        #endif
        if DocumentCamera.available { camera = true } else if s != nil { library = true }
    }

    private func take(_ pages: [UIImage]) async {
        guard !pages.isEmpty else { reading = false; return }
        reading = true
        for (n, page) in pages.enumerated() {
            let i = target ?? n, image = Reader.tidy(page)
            fresh[i] = image
            let found = await Reader.read(image)
            var text = doc.text ?? [[], []]; text[i] = found.text; doc.text = text
            if let m = found.mrz { fill(m) }
            if target != nil { break }
        }
        side = target ?? 0; reading = false
    }
    /// Вписываем только в пустые поля: набранное руками не трогаем
    private func fill(_ m: MRZ) {
        for (f, v) in [(Field.person, m.person), (.number, m.number), (.pin, m.personal), (.until, m.until)] where doc.type.fields.contains(f) && doc[f].isEmpty { doc[f] = v }
        withAnimation { safe.toast = "Номер и срок прочитаны, проверьте" }
    }
    private func save() {
        for f in doc.type.fields { doc[f] = doc[f].trimmingCharacters(in: .whitespacesAndNewlines) }
        do { let saved = try safe.save(doc, fresh: fresh); safe.toast = "Сохранено"; done(saved) } catch { safe.toast = "Не получилось сохранить" }
    }
}

struct DateField: View {
    let title: String
    @Binding var value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title).font(.subheadline).foregroundColor(.mute)
            HStack {
                if let date = Day.iso.date(from: value) {
                    DatePicker(title, selection: Binding(get: { date }, set: { value = Day.iso.string(from: $0) }), displayedComponents: .date).labelsHidden().fixedSize()
                    Spacer(); Button { value = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(.mute) }.accessibilityLabel("Убрать дату")
                } else { Button("Указать дату") { value = Day.iso.string(from: Date()) }.foregroundColor(.ink); Spacer() }
            }.field()
        }
    }
}

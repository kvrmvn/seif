import SwiftUI
import UniformTypeIdentifiers

struct BackupFile: FileDocument {
    static let readableContentTypes = [UTType.json]
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
struct Exporter: ViewModifier {
    @EnvironmentObject var safe: Safe
    @Binding var on: Bool
    @State private var file: BackupFile?
    @State private var saving = false
    func body(content: Content) -> some View {
        content.onChange(of: on) { if $0 { on = false; if let data = try? safe.backupData() { file = BackupFile(data: data); saving = true } else { safe.toast = "Не получилось собрать копию" } } }
            .fileExporter(isPresented: $saving, document: file, contentType: .json, defaultFilename: "seif-" + Day.iso.string(from: Date())) { result in file = nil; if case .success = result { safe.backupSaved() } }
    }
}

struct Settings: View {
    @EnvironmentObject var safe: Safe
    @State private var exporting = false
    @State private var picking = false
    @State private var wiping = false
    @State private var prompt: Prompt?
    @State private var backup: Backup?
    enum Prompt: Int, Identifiable { case face, change, restore; var id: Int { rawValue } }

    var body: some View {
        List {
            Section {
                Toggle(isOn: Binding(get: { safe.meta?.face ?? false }, set: { if $0 { prompt = .face } else { Task { try? await safe.setFace(false) } } })) { row("Открывать по Face ID", "Или по Touch ID и коду телефона") }
                Picker("Закрывать, когда ушли", selection: Binding(get: { safe.meta?.lock ?? 60 }, set: { safe.setLock($0) })) { Text("сразу").tag(0); Text("через минуту").tag(60); Text("через 5 минут").tag(300) }
                Button("Сменить пароль") { prompt = .change }
            }
            Section { Button { exporting = true } label: { row("Сохранить копию", last) }; Button { picking = true } label: { row("Восстановить из копии", "Документы добавятся к тем, что уже есть") } }
                footer: { Text("Копия зашифрована вашим паролем. Если удалить приложение, документы останутся только в ней.").foregroundColor(.white.opacity(0.85)) }
            Section { Button("Закрыть сейф") { safe.lock(quiet: true) }; Button(role: .destructive) { wiping = true } label: { Text("Удалить всё").foregroundColor(.bad) } }
                footer: { Text("Документы лежат только на этом телефоне. Скан не заменяет сам документ: примут ли его, решает тот, кто проверяет.").foregroundColor(.white.opacity(0.85)) }
        }
        .foregroundColor(.text).scrollContentBackground(.hidden).background(Color.ink.ignoresSafeArea()).environment(\.colorScheme, .light)
        .navigationTitle("Настройки").navigationBarTitleDisplayMode(.inline).toolbarColorScheme(.dark, for: .navigationBar).toolbarBackground(Color.ink, for: .navigationBar)
        .modifier(Exporter(on: $exporting))
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url), let b = try? Safe.readBackup(data) { backup = b; prompt = .restore } else { safe.toast = SafeError.notBackup.errorDescription }
        }
        .confirmationDialog("Удалить все документы?", isPresented: $wiping, titleVisibility: .visible) { Button("Удалить всё", role: .destructive) { safe.wipe() } } message: { Text("Сейф на этом телефоне исчезнет целиком. Вернуть его можно только из копии.") }
        .sheet(item: $prompt) { p in
            switch p {
            case .face: Ask(title: "Включить Face ID", labels: ["Пароль сейфа"]) { try await safe.setFace(true, password: $0[0]) }
            case .change: Ask(title: "Сменить пароль", labels: ["Текущий пароль", "Новый пароль", "Новый ещё раз"]) { v in if let weak = Safe.weakness(v[1]) { throw Say(weak) }; if v[1] != v[2] { throw Say("Пароли не совпали.") }; try await safe.changePassword(from: v[0], to: v[1]) }
            case .restore: Ask(title: "Пароль от копии", labels: ["Пароль"]) { if let backup { try await safe.restore(backup, password: $0[0]) } }
            }
        }
    }
    private var last: String { guard let t = safe.meta?.backupAt, t > 0 else { return "Копии ещё нет" }; return "Последняя: " + Day.shown.string(from: Date(timeIntervalSince1970: t / 1000)) }
    private func row(_ a: String, _ b: String) -> some View { VStack(alignment: .leading, spacing: 2) { Text(a).foregroundColor(.text); Text(b).font(.footnote).foregroundColor(.mute) } }
}

struct Say: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

struct Ask: View {
    @Environment(\.dismiss) private var dismiss
    let title: String, labels: [String], action: ([String]) async throws -> Void
    @State private var values = ["", "", ""]
    @State private var error: String?
    @State private var busy = false
    var body: some View {
        NavigationStack {
            ScrollView { VStack(alignment: .leading, spacing: 16) {
                ForEach(labels.indices, id: \.self) { i in VStack(alignment: .leading, spacing: 7) { Text(labels[i]).font(.subheadline).foregroundColor(.mute); SecureField("", text: $values[i]).textContentType(i == 0 ? .password : .newPassword).field() } }
                if let error { Text(error).font(.subheadline.weight(.medium)).foregroundColor(.bad) }
                Button(busy ? "Проверяю" : "Готово") { busy = true; error = nil; Task { do { try await action(values); dismiss() } catch { self.error = error.localizedDescription }; busy = false } }.buttonStyle(MainButton(style: 2)).disabled(busy || values[0].isEmpty)
            }.padding(20) }.background(Color.white.ignoresSafeArea()).navigationTitle(title).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } }
        }.presentationDetents([.medium, .large]).environment(\.colorScheme, .light)
    }
}

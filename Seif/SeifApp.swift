import SwiftUI

@main struct SeifApp: App {
    @StateObject private var safe: Safe
    @Environment(\.scenePhase) private var scene
    @State private var covered = false

    init() {
        #if DEBUG
        if Samples.demo || Samples.fresh { _safe = StateObject(wrappedValue: Samples.safe()); return }
        #endif
        _safe = StateObject(wrappedValue: Safe())
    }
    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.ink.ignoresSafeArea()
                switch safe.phase {
                case .new, .locked: Gate().transition(.opacity)
                case .open: Home().transition(.opacity)
                }
                if covered { ZStack { Color.ink.ignoresSafeArea(); Rosette().padding(60) } } // чтобы документ не был виден в списке приложений
            }
            .animation(.easeOut(duration: 0.25), value: safe.phase)
            .overlay(alignment: .top) { Toast() }
            .environmentObject(safe).tint(.ink).environment(\.locale, Locale(identifier: "ru_RU"))
            .onChange(of: scene) { now in covered = now != .active && safe.phase == .open; if now != .inactive { safe.scene(now == .active) } }
        }
    }
}

struct Toast: View {
    @EnvironmentObject var safe: Safe
    var body: some View {
        if let text = safe.toast {
            Text(text).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).foregroundColor(.white).padding(.horizontal, 18).padding(.vertical, 12).background(Color.text, in: RoundedRectangle(cornerRadius: 14)).padding(.horizontal, 20).padding(.top, 60)
                .transition(.move(edge: .top).combined(with: .opacity)).task(id: text) { try? await Task.sleep(nanoseconds: 2_400_000_000); if safe.toast == text { withAnimation { safe.toast = nil } } }
        }
    }
}

// MARK: Вход

struct Gate: View {
    @EnvironmentObject var safe: Safe
    @State private var step = 0
    @State private var one = ""
    @State private var two = ""
    @State private var error: String?
    @State private var busy = false
    @State private var picking = false
    @State private var backup: Backup?
    @State private var asked = false
    @Environment(\.scenePhase) private var scene
    @FocusState private var focus: Int?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Rosette().frame(maxWidth: .infinity).frame(height: focus == nil ? (step == 0 && safe.phase == .new ? 320 : 220) : 110).padding(.top, 30).padding(.bottom, 6)
                if safe.phase == .locked { unlock } else if backup != nil { restore } else if step == 0 { welcome } else { create }
                if let error { Text(error).font(.subheadline.weight(.medium)).foregroundColor(.white).padding(.horizontal, 14).padding(.vertical, 10).background(Color(hex: 0xB3230C), in: RoundedRectangle(cornerRadius: 12)).accessibilityIdentifier("error") }
            }.padding(.horizontal, 20).padding(.bottom, 30).frame(maxWidth: 480)
        }
        .scrollDismissesKeyboard(.interactively).animation(.easeOut(duration: 0.2), value: focus)
        .overlay { if busy { ProgressView().tint(.white).controlSize(.large).padding(26).background(Color.deep, in: RoundedRectangle(cornerRadius: 18)) } }
        .disabled(busy)
        .topBar()
        .task(id: scene) { // один раз за показ: окно Face ID само ненадолго убирает приложение с переднего плана
            if scene == .background { asked = false; safe.quiet = false }
            guard scene == .active, !asked, !safe.quiet, safe.phase == .locked, safe.meta?.face == true else { return }
            asked = true; await face()
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            guard case .success(let url) = result else { return }
            do { let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }; backup = try Safe.readBackup(Data(contentsOf: url)); error = nil } catch { self.error = SafeError.notBackup.errorDescription }
        }
    }
    private var autofill: Bool {
        #if DEBUG
        return !Samples.fresh // подсказка надёжного пароля мешает автотесту печатать
        #else
        return true
        #endif
    }
    private func title(_ s: String) -> some View { Text(s).font(.system(size: 34, weight: .bold)).foregroundColor(.white).fixedSize(horizontal: false, vertical: true) }
    private func note(_ s: String) -> some View { Text(s).foregroundColor(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true) }
    private func secret(_ label: String, _ text: Binding<String>, _ n: Int, new: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) { Text(label).font(.subheadline).foregroundColor(.white.opacity(0.85)); SecureField("", text: text).textContentType(autofill ? (new ? .newPassword : .password) : nil).focused($focus, equals: n).submitLabel(.done).padding(.horizontal, 16).frame(minHeight: 52).background(.white, in: RoundedRectangle(cornerRadius: 14)).foregroundColor(.text).accessibilityIdentifier("secret\(n)") }
    }
    @ViewBuilder private var welcome: some View {
        title("Личный сейф")
        note("Документы всегда в телефоне: отсканировали, открыли, перевернули. Они зашифрованы и никуда не отправляются.")
        Button("Создать сейф") { step = 1 }.buttonStyle(MainButton())
        Button("Восстановить из копии") { picking = true }.buttonStyle(MainButton(style: 1))
    }
    @ViewBuilder private var create: some View {
        title("Придумайте пароль")
        note("Открывать сейф будет Face ID, пароль нужен как запасной ключ и для копии. Лучше фраза из трёх-четырёх слов.")
        secret("Пароль", $one, 1, new: true)
        secret("Ещё раз", $two, 2, new: true)
        note("Восстановить забытый пароль нельзя. Запишите его и храните отдельно от телефона.")
        Button("Создать сейф") {
            if let weak = Safe.weakness(one) { error = weak; one = ""; two = "" } else if one != two { error = "Пароли не совпали."; two = "" } else { run { try await safe.create(password: one) } }
        }.buttonStyle(MainButton())
    }
    @ViewBuilder private var unlock: some View {
        title("Личный сейф")
        if safe.meta?.face == true { Button { Task { await face() } } label: { Label("Открыть по Face ID", systemImage: "faceid") }.buttonStyle(MainButton()) }
        secret("Пароль", $one, 1, new: false)
        Button("Открыть паролем") { run { try await safe.unlock(password: one) } }.buttonStyle(MainButton(style: safe.meta?.face == true ? 1 : 0)).disabled(one.isEmpty)
    }
    @ViewBuilder private var restore: some View {
        title("Пароль от копии")
        note("Тот, что был у сейфа, когда вы её сохраняли. С ним же сейф откроется на этом телефоне.")
        secret("Пароль", $one, 1, new: false)
        Button("Восстановить") { if let backup { run { try await safe.restore(backup, password: one) } } }.buttonStyle(MainButton()).disabled(one.isEmpty)
        Button("Отмена") { backup = nil; one = ""; error = nil }.buttonStyle(MainButton(style: 1))
    }
    private func run(_ work: @escaping () async throws -> Void) {
        focus = nil; error = nil; busy = true
        Task { do { try await work(); one = ""; two = "" } catch { self.error = error.localizedDescription }; busy = false }
    }
    private func face() async { error = nil; do { try await safe.unlockWithFace() } catch { self.error = SafeError.noFace.errorDescription } }
}

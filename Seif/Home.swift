import SwiftUI

enum Route: Hashable { case doc(String), kinds, settings }

struct Home: View {
    @EnvironmentObject var safe: Safe
    @State private var path: [Route] = []
    @State private var draft: Draft?
    @State private var exporting = false
    @Namespace private var space

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { screen in
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack { Text("Документы").font(.system(size: 36, weight: .bold)).foregroundColor(.white); Spacer(); Button { path.append(.settings) } label: { RoundIcon(name: "slider.horizontal.3") }.accessibilityLabel("Настройки") }.padding(.top, 8)
                        if safe.needsBackup {
                            HStack(spacing: 14) { (Text("Сделайте копию. ").bold() + Text("Без неё документы пропадут вместе с телефоном.")).font(.subheadline).foregroundColor(.white); Spacer(minLength: 0); Button("Сохранить") { exporting = true }.font(.subheadline.weight(.semibold)).foregroundColor(.white).underline().frame(minHeight: 44) }
                                .padding(.horizontal, 16).padding(.vertical, 8).background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                        }
                        if safe.docs.isEmpty { empty } else { cards(width: min(screen.size.width, 520) - 36) }
                    }.padding(.horizontal, 18).padding(.bottom, 110).frame(maxWidth: 520).frame(maxWidth: .infinity)
                }
            }
            .background(Color.ink.ignoresSafeArea()).topBar()
            .safeAreaInset(edge: .bottom) {
                Button { path.append(.kinds) } label: { Label("Сканировать документ", systemImage: "doc.viewfinder") }.buttonStyle(MainButton()).shadow(color: .black.opacity(0.25), radius: 14, y: 6).padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 8).frame(maxWidth: 520)
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .doc(let id): DocView(id: id).zoomTarget(id, space)
                case .kinds: Kinds { draft = Draft(doc: Doc(type: $0)) }
                case .settings: Settings()
                }
            }
        }
        .fullScreenCover(item: $draft) { d in Editor(draft: d) { saved in draft = nil; if let saved { path = [.doc(saved.id)] } } }
        .modifier(Exporter(on: $exporting))
    }
    private var empty: some View { VStack(spacing: 20) { Rosette().frame(height: 250); Text("Пока пусто. Начните с документа, который чаще всего спрашивают.").multilineTextAlignment(.center).foregroundColor(.white.opacity(0.9)) }.frame(maxWidth: .infinity).padding(.top, 40) }

    private func cards(width: CGFloat) -> some View {
        let picture = (width - 16) / 1.586, height = 54 + picture + 8
        return VStack(spacing: -(height - 138)) {
            ForEach(safe.docs) { d in
                Button { path.append(.doc(d.id)) } label: {
                    VStack(spacing: 0) {
                        HStack { Text(d.title).font(.headline).lineLimit(1); Spacer(); badge(d) }.foregroundColor(d.type.textColor).padding(.horizontal, 18).frame(height: 54)
                        Group { if let image = safe.image(d.sides[0] ?? d.sides[1]) { Image(uiImage: image).resizable().scaledToFill() } else { Weave() } }
                            .frame(width: width - 16, height: picture, alignment: .top).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous)).padding(.bottom, 8)
                    }.frame(width: width).background(d.type.color, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }.buttonStyle(Lift()).zoomSource(d.id, space).shadow(color: Color(hex: 0x060C4A).opacity(0.4), radius: 9, y: -4).accessibilityIdentifier("doc-\(d.type.rawValue)").accessibilityLabel(d.title)
            }
        }
    }
    @ViewBuilder private func badge(_ d: Doc) -> some View {
        if let soon = Day.warning(d[.until]) { Text(soon).font(.footnote.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 5).background(Color.alarm, in: RoundedRectangle(cornerRadius: 9)).foregroundColor(Color(hex: 0x2B0800)) }
        else if !d[.until].isEmpty { Text("до " + Day.show(d[.until])).font(.footnote.weight(.medium)) }
    }
}
private struct Lift: ButtonStyle { func makeBody(configuration: Configuration) -> some View { configuration.label.offset(y: configuration.isPressed ? -8 : 0).animation(.spring(response: 0.3), value: configuration.isPressed) } }

struct Kinds: View {
    var pick: (Kind) -> Void
    var body: some View {
        ScrollView { VStack(spacing: 10) { ForEach(Kind.allCases, id: \.self) { k in Button { pick(k) } label: { HStack { Text(k.title).font(.system(size: 18, weight: .semibold)); Spacer(); Image(systemName: "chevron.right").font(.footnote.weight(.bold)).opacity(0.6) }.padding(.horizontal, 18).frame(minHeight: 66).foregroundColor(k.textColor).background(k.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous)) } } }.padding(18).frame(maxWidth: 520).frame(maxWidth: .infinity) }
            .background(Color.ink.ignoresSafeArea()).navigationTitle("Что сканируем").navigationBarTitleDisplayMode(.inline).toolbarColorScheme(.dark, for: .navigationBar).toolbarBackground(Color.ink, for: .navigationBar)
    }
}

// MARK: Документ

struct DocView: View {
    @EnvironmentObject var safe: Safe
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var side = 0
    @State private var full = false
    @State private var draft: Draft?

    var body: some View {
        if let d = safe.docs.first(where: { $0.id == id }) {
            let images = d.sides.map { safe.image($0) }
            ScrollView {
                VStack(spacing: 18) {
                    FlipCard(images: images, labels: d.type.sides, side: $side, onEmpty: { draft = Draft(doc: d, scan: $0) }).frame(maxHeight: 460).shadow(color: Color(hex: 0x060C4A).opacity(0.5), radius: 20, y: 12).padding(.horizontal, 18).padding(.top, 10)
                    HStack(spacing: 10) {
                        Button { side = 1 - side } label: { Label("Перевернуть", systemImage: "arrow.triangle.2.circlepath") }
                        Button { full = true } label: { Label("Во весь экран", systemImage: "arrow.up.left.and.arrow.down.right") }.disabled(images.allSatisfy { $0 == nil })
                    }.buttonStyle(Pill())
                    info(d).padding(.horizontal, 18).padding(.vertical, 22).frame(maxWidth: .infinity, alignment: .leading).sheetBackground()
                }.frame(maxWidth: 560).frame(maxWidth: .infinity)
            }
            .background(Color.ink.ignoresSafeArea())
            .navigationTitle(d.title).navigationBarTitleDisplayMode(.inline).toolbarColorScheme(.dark, for: .navigationBar).toolbarBackground(Color.ink, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button { draft = Draft(doc: d) } label: { Text("Изменить").foregroundColor(.white) } } }
            .fullScreenCover(isPresented: $full) { FullScreen(images: images, labels: d.type.sides, side: $side) }
            .fullScreenCover(item: $draft) { x in Editor(draft: x) { _ in draft = nil; if !safe.docs.contains(where: { $0.id == id }) { dismiss() } } }
        } else { Color.ink.ignoresSafeArea() }
    }
    @ViewBuilder private func info(_ d: Doc) -> some View {
        let rows = d.type.fields.filter { !d[$0].isEmpty }, text = (d.text ?? []).enumerated().filter { !$0.element.isEmpty }
        VStack(alignment: .leading, spacing: 0) {
            if rows.isEmpty && d.note.isEmpty { Text("Впишите номер и срок действия: их можно будет скопировать, а сейф заранее отметит, что документ истекает.").font(.subheadline).foregroundColor(.mute).padding(.bottom, 14); Button("Вписать данные") { draft = Draft(doc: d) }.buttonStyle(MainButton(style: 2)) }
            ForEach(rows, id: \.self) { f in
                let value = f.isDate ? Day.show(d[f]) : d[f]
                Button { copy(value) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(f.title).font(.subheadline).foregroundColor(.mute)
                        HStack(spacing: 8) { Text(value).font(f.isCode ? .system(.body, design: .monospaced).weight(.medium) : .body.weight(.medium)).foregroundColor(.text).multilineTextAlignment(.leading); if f == .until, let soon = Day.warning(d[f]) { Text(soon).font(.footnote.weight(.semibold)).foregroundColor(.bad) }; Spacer(minLength: 0); Image(systemName: "doc.on.doc").font(.footnote).foregroundColor(.mute.opacity(0.7)) }
                    }.padding(.vertical, 12).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("\(f.title): \(value)").accessibilityHint("Скопировать")
                Divider().overlay(Color.line)
            }
            if !d.note.isEmpty { VStack(alignment: .leading, spacing: 3) { Text("Заметка").font(.subheadline).foregroundColor(.mute); Text(d.note).foregroundColor(.text).textSelection(.enabled) }.padding(.vertical, 12) }
            if !text.isEmpty {
                DisclosureGroup("Текст со снимка") {
                    VStack(alignment: .leading, spacing: 0) { ForEach(text, id: \.offset) { part in Text(d.type.sides[part.offset]).font(.footnote).foregroundColor(.mute).padding(.top, 12); ForEach(Array(part.element.enumerated()), id: \.offset) { line in Button { copy(line.element) } label: { Text(line.element).foregroundColor(.text).multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading).contentShape(Rectangle()) }.buttonStyle(.plain) } } }
                }.font(.body.weight(.medium)).foregroundColor(.text).tint(.ink).padding(.top, 14)
            }
        }
    }
    private func copy(_ s: String) {
        // через две минуты буфер очистится сам, на другие устройства Apple он не уходит
        UIPasteboard.general.setItems([["public.utf8-plain-text": s]], options: [.expirationDate: Date().addingTimeInterval(120), .localOnly: true])
        UIImpactFeedbackGenerator(style: .light).impactOccurred(); withAnimation { safe.toast = "Скопировано" }
    }
}

/// Во весь экран: карта повёрнута вдоль телефона, яркость на максимум
struct FullScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    let images: [UIImage?], labels: [String]
    @Binding var side: Int
    @State private var brightness = UIScreen.main.brightness

    var body: some View {
        GeometryReader { g in
            let card = FlipCard(images: images, labels: labels, side: $side, sideways: true, corner: 12), wide = card.ratio > 1.1
            ZStack {
                Color(hex: 0x05071C).ignoresSafeArea()
                if wide { card.frame(width: min(g.size.height - 150, (g.size.width - 20) * card.ratio), height: min(g.size.width - 20, (g.size.height - 150) / card.ratio)).rotationEffect(.degrees(90)).frame(width: g.size.width, height: g.size.height) }
                else { FlipCard(images: images, labels: labels, side: $side, corner: 12).padding(.horizontal, 10).padding(.vertical, 75) }
                VStack { HStack { Button { dismiss() } label: { RoundIcon(name: "xmark") }.accessibilityLabel("Закрыть"); Spacer(); Text(labels[side]).font(.headline).foregroundColor(.white); Spacer(); Button { side = 1 - side } label: { RoundIcon(name: "arrow.triangle.2.circlepath") }.accessibilityLabel("Перевернуть") }.padding(.horizontal, 18).padding(.top, 8); Spacer() }
            }
        }
        .statusBarHidden()
        .onAppear { brightness = UIScreen.main.brightness; UIScreen.main.brightness = 1; UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIScreen.main.brightness = brightness; UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: scene) { UIScreen.main.brightness = $0 == .active ? 1 : brightness; if $0 == .background { dismiss() } }
    }
}

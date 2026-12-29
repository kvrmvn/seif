import SwiftUI

/// Гильош: тонкие линии, какими защищают бланки документов
struct Rosette: View {
    private struct Ring { let radius: Double, wave: Double, petals: Double }
    private static let rings = [Ring(radius: 88, wave: 9, petals: 12), Ring(radius: 66, wave: 13, petals: 9), Ring(radius: 43, wave: 17, petals: 7), Ring(radius: 23, wave: 9, petals: 5)]

    /// Замкнутая волнистая линия вокруг центра, `shift` сдвигает волну
    private static func line(_ ring: Ring, shift: Double, center: CGPoint, scale: Double) -> Path {
        var path = Path()
        for i in 0...240 {
            let angle: Double = Double(i) / 240 * 2 * Double.pi
            let distance: Double = (ring.radius + ring.wave * sin(ring.petals * angle + shift)) * scale
            let point = CGPoint(x: center.x + CGFloat(distance * cos(angle)), y: center.y + CGFloat(distance * sin(angle)))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
    var body: some View {
        Canvas { context, size in
            let scale = Double(min(size.width, size.height)) / 200
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            for (n, ring) in Self.rings.enumerated() {
                let color: Color = n % 2 == 0 ? .pink : .sky
                for k in 0..<9 { context.stroke(Self.line(ring, shift: Double(k) * 2 * Double.pi / 9, center: center, scale: scale), with: .color(color), lineWidth: CGFloat(0.55 * scale)) }
            }
        }.aspectRatio(1, contentMode: .fit).accessibilityHidden(true)
    }
}

struct Weave: View {
    private static func line(_ k: Int, size: CGSize) -> Path {
        var path = Path()
        let row = Double(k)
        for i in 0...80 {
            let part: Double = Double(i) / 80
            let x: Double = part * 320
            let wave: Double = 26 * sin(x / 38 + row / 3) * cos(x / 90 + row / 11)
            let y: Double = 100 + (row - 14) * 9 + wave
            let point = CGPoint(x: CGFloat(part) * size.width, y: CGFloat(y / 200) * size.height)
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
    var body: some View {
        Canvas { context, size in
            for k in 0..<28 { let color: Color = k % 2 == 0 ? .pink : .sky; context.stroke(Self.line(k, size: size), with: .color(color), lineWidth: 0.8) }
        }.background(Color.deep).accessibilityHidden(true)
    }
}

// MARK: Карта, которая переворачивается

private struct FlipBody<Front: View, Back: View>: View, Animatable {
    var angle: Double
    let front: Front, back: Back
    var animatableData: Double { get { angle } set { angle = newValue } }
    private var showsBack: Bool { let a = (angle.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360); return a > 90 && a < 270 }
    var body: some View {
        ZStack { front.opacity(showsBack ? 0 : 1); back.scaleEffect(x: -1).opacity(showsBack ? 1 : 0) }
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
    }
}

struct FlipCard: View {
    let images: [UIImage?], labels: [String]
    @Binding var side: Int
    var sideways = false
    var corner: CGFloat = 18
    var onEmpty: ((Int) -> Void)?
    @State private var turns = 0.0
    @State private var drag = 0.0

    var ratio: CGFloat { (images[0] ?? images[1]).map { $0.size.width / max($0.size.height, 1) } ?? 1.586 }

    var body: some View {
        GeometryReader { box in
            FlipBody(angle: turns * 180 + drag, front: face(0), back: face(1))
                .contentShape(Rectangle())
                .onTapGesture { if images[side] == nil, let onEmpty { onEmpty(side) } else { turn(1) } }
                .simultaneousGesture(DragGesture(minimumDistance: 14)
                    .onChanged { g in let d = sideways ? g.translation.height : g.translation.width, other = sideways ? g.translation.width : g.translation.height; if abs(d) > abs(other) || drag != 0 { drag = d / box.size.width * 200 } }
                    .onEnded { _ in let d = drag; if abs(d) > 40 { turn(d > 0 ? 1 : -1) } else { withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) { drag = 0 } } })
        }
        .aspectRatio(ratio, contentMode: .fit)
        .onChange(of: side) { new in if Int(abs(turns)) % 2 != new { withAnimation(spring) { turns += 1 } } }
        .onAppear { if side == 1 { turns = 1 } }
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton).accessibilityIdentifier("card")
        .accessibilityLabel(labels[side]).accessibilityHint("Нажмите, чтобы перевернуть").accessibilityAction { turn(1) }
    }
    private var spring: Animation { .spring(response: 0.55, dampingFraction: 0.78) }
    private func turn(_ by: Double) {
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        withAnimation(spring) { turns += by; drag = 0 }
        side = Int(abs(turns)) % 2
    }
    @ViewBuilder private func face(_ i: Int) -> some View {
        ZStack {
            if let image = images[i] { Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.deep) }
            else { Weave(); Text(onEmpty == nil ? "Этой стороны нет" : "Добавить: \(labels[i].lowercased())").font(.headline).foregroundColor(.white).padding(.horizontal, 16).padding(.vertical, 10).background(Color.deep, in: RoundedRectangle(cornerRadius: 12)) }
        }.clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

// MARK: Общие детали

struct MainButton: ButtonStyle {
    var style = 0 // 0: белая, 1: контур, 2: синяя, 3: опасная
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.headline).frame(maxWidth: .infinity, minHeight: 54).padding(.horizontal, 12)
            .foregroundColor([Color.deep, .white, .white, .bad][style])
            .background { let r = RoundedRectangle(cornerRadius: 16, style: .continuous); if style == 0 { r.fill(.white) } else if style == 2 { r.fill(Color.ink) } else { r.strokeBorder(style == 1 ? Color.white : Color.bad.opacity(0.4), lineWidth: 1.5) } }
            .opacity(configuration.isPressed ? 0.8 : 1).scaleEffect(configuration.isPressed ? 0.98 : 1).contentShape(Rectangle())
    }
}
struct Pill: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label.font(.subheadline.weight(.semibold)).lineLimit(1).padding(.horizontal, 16).frame(minHeight: 46).foregroundColor(.white).background(Color.white.opacity(configuration.isPressed ? 0.25 : 0.13), in: Capsule()) }
}
struct RoundIcon: View {
    let name: String
    var body: some View { Image(systemName: name).font(.system(size: 18, weight: .semibold)).foregroundColor(.white).frame(width: 46, height: 46).background(Color.white.opacity(0.13), in: Circle()) }
}
extension View {
    /// Содержимое прокручивается под строку состояния, а не поверх неё
    func topBar() -> some View { overlay(alignment: .top) { Color.ink.ignoresSafeArea(edges: .top).frame(height: 0) } }
    func field() -> some View { padding(.horizontal, 16).frame(minHeight: 52).background(Color.field, in: RoundedRectangle(cornerRadius: 14, style: .continuous)).foregroundColor(.text) }
    /// Белый лист, который продолжается вниз за край прокрутки
    func sheetBackground() -> some View { background(alignment: .top) { RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.white).padding(.bottom, -1400) } }
    @ViewBuilder func zoomTarget(_ id: String, _ space: Namespace.ID) -> some View { if #available(iOS 18, *) { navigationTransition(.zoom(sourceID: id, in: space)) } else { self } }
    @ViewBuilder func zoomSource(_ id: String, _ space: Namespace.ID) -> some View { if #available(iOS 18, *) { matchedTransitionSource(id: id, in: space) } else { self } }
}

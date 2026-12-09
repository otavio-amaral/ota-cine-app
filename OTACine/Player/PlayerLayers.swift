import SwiftUI
import AVFoundation
import AVKit
import UIKit

// Camadas do player, de trás para a frente (player.md §2): vídeo, legenda, sombra, cortina,
// avisos do toque duplo e spinner. Os controles estão em PlayerChrome.swift.

// MARK: - Vídeo (AVPlayerLayer)

/// UIView cuja camada é um AVPlayerLayer (`object-fit: contain`, fundo preto).
final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        // swiftlint:disable:next force_cast
        layer as! AVPlayerLayer
    }
}

struct PlayerVideoSurface: UIViewRepresentable {
    let model: PlayerModel

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.backgroundColor = .black
        view.isUserInteractionEnabled = false
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.backgroundColor = UIColor.black.cgColor
        view.playerLayer.player = model.player
        model.attach(layer: view.playerLayer)
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {}
}

// MARK: - AirPlay (no lugar do botão de transmitir do web)

/// Há para onde transmitir? No web o `#pCast` fica escondido até o Chromecast existir
/// (no iPhone, nunca); aqui o botão só aparece quando o AVRouteDetector acha outra saída
/// de vídeo (Apple TV, TV com AirPlay).
@MainActor
final class AirPlayRoutes: ObservableObject {
    @Published private(set) var available = false
    private let detector = AVRouteDetector()
    private var observer: NSObjectProtocol?

    init() {
        detector.detectsCustomRoutes = false
        observer = NotificationCenter.default.addObserver(
            forName: .AVRouteDetectorMultipleRoutesDetectedDidChange,
            object: detector, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        detector.isRouteDetectionEnabled = true
        refresh()
    }

    deinit {
        detector.isRouteDetectionEnabled = false
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    private func refresh() {
        available = detector.multipleRoutesDetected
    }
}

/// Botão de transmitir: o desenho do `#pCast` do web por cima de um AVRoutePickerView
/// invisível (que é quem recebe o toque e abre a lista de saídas).
struct PlayerAirPlayButton: View {
    var body: some View {
        ZStack {
            OTAIcon(.cast, size: 22)
                .foregroundStyle(Color.gelo)
                .allowsHitTesting(false)
            RoutePicker()
        }
        .frame(width: 42, height: 42)
    }

    private struct RoutePicker: UIViewRepresentable {
        func makeUIView(context: Context) -> AVRoutePickerView {
            let view = AVRoutePickerView(frame: CGRect(x: 0, y: 0, width: 42, height: 42))
            view.backgroundColor = .clear
            view.tintColor = .clear
            view.activeTintColor = .clear
            view.prioritizesVideoDevices = true
            return view
        }

        func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
    }
}

// MARK: - Vidro dos botões do player

/// `.pgroup` (tinta .55, blur 22) e `.pbig` (tinta .45, blur 18): sem borda e sem sombra.
struct PlayerGlass<S: Shape>: View {
    let shape: S
    let tint: Color
    var blur: CGFloat = 22
    var saturation: CGFloat = 1.6

    var body: some View {
        ZStack {
            BackdropBlur(radius: blur, saturation: saturation).clipShape(shape)
            shape.fill(tint)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Sombra (§3)

struct PlayerShade: View {
    var body: some View {
        LinearGradient(stops: [
            .init(color: Color.black.opacity(0.6), location: 0),
            .init(color: Color.black.opacity(0.1), location: 0.22),
            .init(color: Color.black.opacity(0.1), location: 0.6),
            .init(color: Color.black.opacity(0.75), location: 1),
        ], startPoint: .top, endPoint: .bottom)
    }
}

// MARK: - Cortina (§4)

/// Preto com a marca OTA vermelha "respirando" (1,6 s, ease-in-out: escala 1 → .94, opacidade 1 → .7).
struct PlayerCurtain: View {
    let logoHeight: CGFloat

    var body: some View {
        ZStack {
            Color.black
            TimelineView(.animation) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                let k = PlayerCurtain.breath(t.truncatingRemainder(dividingBy: 1.6) / 1.6)
                OTALogo(color: Color.vermelho, height: logoHeight)
                    .scaleEffect(1 - 0.06 * k)
                    .opacity(1 - 0.3 * k)
            }
        }
    }

    /// 0 → 1 → 0 ao longo do ciclo, com ease-in-out em cada metade.
    static func breath(_ phase: Double) -> Double {
        let p = min(1, max(0, phase))
        let u = p < 0.5 ? p / 0.5 : (1 - p) / 0.5
        return u * u * (3 - 2 * u)
    }
}

// MARK: - Spinner (§6)

/// Anel de 46 pt (traço 3,5 gelo 20%) com o quarto de cima em vermelho, uma volta a cada 0,8 s.
struct PlayerSpinner: View {
    let reduceMotion: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let angle = reduceMotion ? 0 : (t.truncatingRemainder(dividingBy: 0.8) / 0.8) * 360
            ZStack {
                Circle()
                    .stroke(Color(rgba: 238, 240, 248, 0.2), lineWidth: 3.5)
                Circle()
                    .trim(from: 0.625, to: 0.875)
                    .stroke(Color.vermelho, style: StrokeStyle(lineWidth: 3.5, lineCap: .butt))
            }
            .frame(width: 42.5, height: 42.5)
            .rotationEffect(.degrees(angle))
        }
        .frame(width: 46, height: 46)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Aviso do toque duplo (§8)

/// Painel de 38% da largura, borda interna em meia-elipse, gradiente radial branco 16% → 0 (70%),
/// chevron duplo + "10 s" (o total da sequência de toques duplos: "20 s", "30 s"…, player.md P4).
/// Anima 0,7 s: opacidade 0 → 1 (15%) → 0.
struct PlayerSkipRipple: View {
    let isLeft: Bool
    let trigger: Int
    let seconds: Int
    let panelWidth: CGFloat
    let reduceMotion: Bool

    @State private var opacity: Double = 0
    @State private var fadeTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            PlayerRippleGradient(isLeft: isLeft)
            VStack(spacing: 4) {
                OTAIcon(isLeft ? .skipLeft : .skipRight, size: 30, strokeWidth: 2.2)
                Text("\(seconds) s")
                    .font(.ui(14, .bold))
            }
            .foregroundStyle(Color.gelo)
        }
        .frame(width: panelWidth)
        .frame(maxHeight: .infinity)
        .clipShape(PlayerRippleShape(isLeft: isLeft))
        .opacity(opacity)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isLeft ? .leading : .trailing)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: trigger) { _, _ in
            flash()
        }
    }

    private func flash() {
        fadeTask?.cancel()
        // prefers-reduced-motion: sem animações (o aviso não aparece).
        if reduceMotion { return }
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) { opacity = 0 }
        withAnimation(.otaEase(0.105)) { opacity = 1 }
        fadeTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 105_000_000)
            if Task.isCancelled { return }
            withAnimation(.otaEase(0.595)) { opacity = 0 }
        }
    }
}

/// `border-radius: 0 50% 50% 0 / 0 50% 50% 0` (esquerda) e o espelho (direita).
struct PlayerRippleShape: Shape {
    let isLeft: Bool

    func path(in rect: CGRect) -> Path {
        let rx = rect.width / 2
        let ry = rect.height / 2
        let k: CGFloat = 0.5522847498
        var p = Path()
        if isLeft {
            p.move(to: CGPoint(x: rect.minX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.minX + rx, y: rect.minY))
            p.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY + ry),
                       control1: CGPoint(x: rect.minX + rx + rx * k, y: rect.minY),
                       control2: CGPoint(x: rect.maxX, y: rect.minY + ry - ry * k))
            p.addCurve(to: CGPoint(x: rect.minX + rx, y: rect.maxY),
                       control1: CGPoint(x: rect.maxX, y: rect.minY + ry + ry * k),
                       control2: CGPoint(x: rect.minX + rx + rx * k, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        } else {
            p.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX - rx, y: rect.minY))
            p.addCurve(to: CGPoint(x: rect.minX, y: rect.minY + ry),
                       control1: CGPoint(x: rect.maxX - rx - rx * k, y: rect.minY),
                       control2: CGPoint(x: rect.minX, y: rect.minY + ry - ry * k))
            p.addCurve(to: CGPoint(x: rect.maxX - rx, y: rect.maxY),
                       control1: CGPoint(x: rect.minX, y: rect.minY + ry + ry * k),
                       control2: CGPoint(x: rect.maxX - rx - rx * k, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        }
        p.closeSubpath()
        return p
    }
}

/// `radial-gradient(ellipse at left|right, rgba(255,255,255,.16), transparent 70%)`
/// (elipse farthest-corner: raios w·√2 e (h/2)·√2).
struct PlayerRippleGradient: View {
    let isLeft: Bool

    var body: some View {
        GeometryReader { g in
            let w = max(g.size.width, 1)
            let h = max(g.size.height, 1)
            RadialGradient(stops: [
                .init(color: Color.white.opacity(0.16), location: 0),
                .init(color: Color.white.opacity(0), location: 0.7),
            ], center: isLeft ? .leading : .trailing, startRadius: 0, endRadius: w * 1.41421356)
                .frame(width: w, height: w * 2)
                .scaleEffect(x: 1, y: h / (w * 2), anchor: .center)
                .frame(width: w, height: h)
        }
    }
}

// MARK: - Legendas (§13)

/// Deixas WebVTT desenhadas dentro do retângulo do vídeo, embaixo e centralizadas:
/// fonte do sistema clamp(18, 2,6vw, 34), branco sobre caixa preta 55% por linha.
struct PlayerSubtitleOverlay: View {
    @ObservedObject var timeline: PlayerTimeline
    let fontSize: CGFloat
    /// Tocar na legenda guarda a fala no Caderno (recursos.md §6). nil = só desenho.
    var onTap: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Fundo vermelho que some em 0,7 s depois de guardar (`.legenda.is-saved`).
    @State private var flash = false

    var body: some View {
        GeometryReader { g in
            let rect = PlayerSubtitleOverlay.videoRect(video: timeline.videoSize, in: g.size)
            let bottomInset = max(6, rect.height * 0.04)
            if let text = timeline.cueText {
                let lines = text.components(separatedBy: "\n").filter {
                    !$0.trimmingCharacters(in: .whitespaces).isEmpty
                }
                caption(lines: lines, text: text)
                    .frame(maxWidth: rect.width * 0.94)
                    .frame(width: rect.width, height: max(0, rect.height - bottomInset), alignment: .bottom)
                    .position(x: rect.midX, y: rect.minY + max(0, rect.height - bottomInset) / 2)
            }
        }
        .onChange(of: timeline.falaGuardadaTick) { _, _ in
            guard !reduceMotion else { return }
            flash = true
            Task { @MainActor in
                // Um quadro em vermelho antes de começar a sumir.
                try? await Task.sleep(nanoseconds: 30_000_000)
                withAnimation(.otaEase(0.7)) { flash = false }
            }
        }
    }

    @ViewBuilder
    private func caption(lines: [String], text: String) -> some View {
        let box = VStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { pair in
                Text(pair.element)
                    .font(.system(size: fontSize))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, fontSize * 0.2)
                    .background(flash ? Color.vermelho.opacity(0.85) : Color.black.opacity(0.55))
            }
        }
        if let onTap {
            Button(action: onTap) {
                box.contentShape(Rectangle())
            }
            .buttonStyle(PlayerSubtitlePressStyle())
            .accessibilityLabel(InglesTexto.guardarFala)
            .accessibilityValue(text.replacingOccurrences(of: "\n", with: " "))
        } else {
            box
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// Retângulo do vídeo com `object-fit: contain`.
    static func videoRect(video: CGSize, in container: CGSize) -> CGRect {
        guard video.width > 0, video.height > 0, container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let scale = min(container.width / video.width, container.height / video.height)
        let w = video.width * scale
        let h = video.height * scale
        return CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
    }
}

/// `.legenda:active`: o fundo escurece enquanto o dedo está em cima.
private struct PlayerSubtitlePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

// MARK: - Ícones próprios do player

/// Visto do item escolhido no menu de faixas: caixa 11×6 com bordas esquerda e de baixo de 2,5.
struct PlayerCheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        let inset: CGFloat = 1.25
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + inset, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + inset, y: rect.maxY - inset))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - inset))
        return p
    }
}

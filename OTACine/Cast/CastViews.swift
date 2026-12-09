import SwiftUI

// Peças de interface do Chromecast (spec/cast.md, telas.md §9): o `#castBtn` da barra do topo,
// o `#pCast` do player, a mini barra acima da barra de abas e o controle da TV em tela cheia.

// MARK: - Botão da barra do topo (#castBtn)

/// `.circbtn` de 40 com vidro e o desenho do cast; laranja (`.is-live`) com a TV conectada,
/// piscando enquanto conecta. Toque: lista de aparelhos (ou o controle da TV conectada).
struct CastTopButton: View {
    @EnvironmentObject private var cast: CastController
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        let live = cast.isConnected || cast.isConnecting
        Button {
            cast.openPicker()
        } label: {
            ZStack {
                if reduceTransparency {
                    Circle().fill(Color(rgba: 38, 29, 32, 0.92))
                } else {
                    BackdropBlur(radius: 16).clipShape(Circle())
                    Circle().fill(Color(rgba: 38, 29, 32, 0.55))
                }
                OTAIcon(.cast, size: 22)
                    .foregroundStyle(live ? Color.laranja : Color.gelo)
                    .opacity(cast.isConnecting && pulse ? 0.45 : 1)
            }
            .frame(width: 40, height: 40)
            .contentShape(Circle())
        }
        .buttonStyle(.pressCirc)
        .accessibilityLabel("Transmitir na TV")
        .accessibilityValue(cast.isConnected ? "Conectado" : (cast.isConnecting ? "Conectando" : ""))
        .onChange(of: cast.isConnecting) { _, connecting in
            if connecting && !reduceMotion {
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { pulse = true }
            } else {
                withAnimation(nil) { pulse = false }
            }
        }
    }
}

// MARK: - Botão do player (#pCast)

/// `.pbtn` com o desenho do `#pCast`: passa o filme para a TV na posição atual.
struct PlayerCastButton: View {
    @ObservedObject var model: PlayerModel
    @EnvironmentObject private var cast: CastController

    var body: some View {
        Button {
            model.closeTracks()
            cast.handoff(from: model)
        } label: {
            OTAIcon(.cast, size: 22)
                .foregroundStyle(cast.isConnected ? Color.laranja : Color.gelo)
                .frame(width: 42, height: 42)
                .contentShape(Circle())
        }
        .buttonStyle(.pressPlayerSmall)
        .accessibilityLabel("Transmitir na TV")
        .accessibilityHint("Chromecast")
    }
}

// MARK: - Mini barra (transmitindo)

/// Uma linha de 64 acima da barra de abas, com o mesmo vidro e a mesma largura dela:
/// miniatura 16:9, título + "Na TV · {TV}", play/pausa e a linha de progresso embaixo.
/// Tocar (fora do play/pausa) ou puxar para cima abre o controle da TV.
struct CastMiniBar: View {
    @EnvironmentObject private var cast: CastController
    @Environment(\.metrics) private var metrics

    let info: CastBarInfo

    static let height: CGFloat = 64

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        HStack(spacing: 4) {
            HStack(spacing: 12) {
                CastArtwork(url: info.backdrop, glyphSize: 16)
                    .frame(width: 64, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 1)
                    )
                VStack(alignment: .leading, spacing: 3) {
                    Text(info.title)
                        .font(.ui(15, .semibold))
                        .foregroundStyle(Color.gelo)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    HStack(spacing: 5) {
                        OTAIcon(.cast, size: 13, strokeWidth: 2.2)
                            .foregroundStyle(Color.laranja)
                        Text("Na TV · \(info.device)")
                            .font(.ui(12))
                            .foregroundStyle(Color.cinza)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { cast.openController() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(info.title), na TV \(info.device)")
            .accessibilityHint("Abre o controle da TV")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { cast.openController() }

            CastMiniPlayButton(timeline: cast.timeline) { cast.togglePlay() }
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .frame(width: max(0, min(380, metrics.width - 40)), height: Self.height)
        .overlay(alignment: .bottom) {
            CastProgressLine(timeline: cast.timeline)
                .padding(.horizontal, 20)
                .padding(.bottom, 1)
        }
        .otaGlass(shape)
        .contentShape(shape)
        .gesture(
            DragGesture(minimumDistance: 14)
                .onEnded { v in
                    if v.translation.height < -24 || v.predictedEndTranslation.height < -70 {
                        cast.openController()
                    }
                }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Transmissão na TV")
    }
}

/// Play/pausa da mini barra: só o ícone (24) com área de toque de 44.
private struct CastMiniPlayButton: View {
    @ObservedObject var timeline: CastTimeline
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if timeline.isPaused {
                    OTAIcon(.castPlay, size: 24)
                } else {
                    OTAIcon(.castPause, size: 24, strokeWidth: 2.8)
                }
            }
            .foregroundStyle(Color.gelo)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressIcon)
        .accessibilityLabel(timeline.isPaused ? "Continuar na TV" : "Pausar a TV")
    }
}

/// Linha de 2 pt: vermelho até a posição, branco 15% depois.
private struct CastProgressLine: View {
    @ObservedObject var timeline: CastTimeline

    var body: some View {
        let d = timeline.duration
        let f = d > 0 ? min(1, max(0, timeline.current / d)) : 0
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15))
                Capsule().fill(Color.vermelho).frame(width: g.size.width * CGFloat(f))
            }
        }
        .frame(height: 2)
        .accessibilityHidden(true)
    }
}

/// Fundo do filme (pelo servidor normal); sem imagem, o desenho do cast num quadro escuro.
private struct CastArtwork: View {
    let url: URL?
    var glyphSize: CGFloat = 18

    @State private var failed = false

    var body: some View {
        ZStack {
            Color.breu3
            if url == nil || failed {
                OTAIcon(.cast, size: glyphSize, strokeWidth: 1.8)
                    .foregroundStyle(Color.cinza)
            }
            RemoteImage(url: url, fade: 0.4, onFailure: { failed = true })
        }
        .onChange(of: url) { _, _ in failed = false }
        .accessibilityHidden(true)
    }
}

// MARK: - Controle da TV (tela cheia)

/// O controle da TV: fundo do filme desfocado, capa 16:9, título, barra de tempo, −10 / play /
/// +10, as linhas "Áudio" e "Legendas" sempre à vista, volume da TV e "Parar transmissão".
/// Fecha pela seta, puxando para baixo (no topo ou na capa) ou com o gesto de voltar do VoiceOver.
struct CastControllerView: View {
    @EnvironmentObject private var cast: CastController
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let info: CastBarInfo

    @State private var dragY: CGFloat = 0

    private let side: CGFloat = 24

    var body: some View {
        ZStack(alignment: .bottom) {
            CastControllerBackground(url: info.backdrop)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    header
                        .gesture(dismissDrag)
                    artwork
                        .padding(.top, 12)
                        .gesture(dismissDrag)
                    titleBlock
                        .padding(.top, 20)
                    CastSeekSection(timeline: cast.timeline)
                        .padding(.top, 18)
                    CastTransportRow(timeline: cast.timeline)
                        .padding(.top, 10)
                    trackRows
                        .padding(.top, 22)
                    if let v = cast.volume {
                        CastVolumeRow(volume: v)
                            .padding(.top, 12)
                    }
                    Spacer(minLength: 22)
                    stopButton
                }
                .padding(.horizontal, side)
                .padding(.top, metrics.safeTop + 2)
                .padding(.bottom, max(16, metrics.safeBottom + 4))
                .frame(minHeight: metrics.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityHidden(cast.trackSheet != nil)

            if let kind = cast.trackSheet {
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { cast.trackSheet = nil }
                    .transition(.opacity)
                    .accessibilityHidden(true)
                CastTrackSheet(kind: kind, info: info)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                    .zIndex(2)
            }
        }
        .frame(width: metrics.width, height: metrics.height)
        .clipped()
        .offset(y: dragY)
        .animation(reduceMotion ? Animation.easeOut(duration: 0.15) : Animation.otaEase(0.35), value: cast.trackSheet)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) {
            if cast.trackSheet != nil { cast.trackSheet = nil } else { cast.closeController() }
        }
    }

    // MARK: Partes

    /// Puxador, seta para baixo (fechar), "Transmitindo para {TV}" e o botão dos aparelhos.
    private var header: some View {
        VStack(spacing: 4) {
            Capsule()
                .fill(Color.white.opacity(0.28))
                .frame(width: 36, height: 5)
                .accessibilityHidden(true)
            ZStack {
                HStack(spacing: 6) {
                    OTAIcon(.cast, size: 14, strokeWidth: 2.2)
                        .foregroundStyle(Color.laranja)
                    Text("Transmitindo para \(info.device)")
                        .font(.ui(13, .medium))
                        .foregroundStyle(Color.cinza)
                        .lineLimit(1)
                }
                .padding(.horizontal, 52)
                .accessibilityElement(children: .combine)

                HStack {
                    CastRoundButton(label: "Fechar o controle da TV") {
                        cast.closeController()
                    } content: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Color.gelo)
                    }
                    Spacer(minLength: 0)
                    CastRoundButton(label: "Aparelhos de transmissão") {
                        cast.openDeviceDialog()
                    } content: {
                        OTAIcon(.cast, size: 19, strokeWidth: 2)
                            .foregroundStyle(Color.gelo)
                    }
                }
            }
            .frame(height: 44)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
    }

    /// Capa 16:9 (encolhe em telas baixas para o resto caber).
    private var artwork: some View {
        let available = max(0, metrics.width - side * 2)
        let maxHeight = max(120, metrics.height - 660)
        let height = min(available * 9 / 16, maxHeight)
        let width = height * 16 / 9
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return CastArtwork(url: info.backdrop, glyphSize: 40)
            .frame(width: width, height: height)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            .shadow(color: Color.black.opacity(0.5), radius: 22, x: 0, y: 12)
            .frame(maxWidth: .infinity)
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(info.title)
                .font(.ui(24, .bold))
                .foregroundStyle(Color.gelo)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let meta = info.meta {
                Text(meta)
                    .font(.ui(15))
                    .foregroundStyle(Color.cinza)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// "Áudio" e "Legendas": sempre à vista (desligadas quando não há o que escolher).
    private var trackRows: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let noSubs = info.subtitles.isEmpty
        return VStack(spacing: 0) {
            CastOptionRow(symbol: "waveform", title: "Áudio",
                          value: info.audioName ?? "Padrão do filme",
                          enabled: info.canChooseAudio) {
                cast.trackSheet = .audio
            }
            Rectangle()
                .fill(Color.linha)
                .frame(height: 1)
                .padding(.leading, 54)
                .accessibilityHidden(true)
            CastOptionRow(symbol: "captions.bubble", title: "Legendas",
                          value: noSubs ? "Sem legendas disponíveis" : info.subtitleName,
                          enabled: !noSubs) {
                cast.trackSheet = .subtitle
            }
        }
        .background(shape.fill(Color.white.opacity(0.07)))
        .overlay(shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
        .clipShape(shape)
    }

    private var stopButton: some View {
        Button {
            cast.stop()
        } label: {
            Text("Parar transmissão")
                .font(.ui(17, .semibold))
                .foregroundStyle(Color(hex: 0xFF5A5F))
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(Color.vermelho.opacity(0.16))
                )
                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressBtn)
        .accessibilityHint("Para o filme na TV e fecha o controle")
    }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { v in dragY = max(0, v.translation.height) }
            .onEnded { v in
                if v.translation.height > 120 || v.predictedEndTranslation.height > 280 {
                    cast.closeController()
                } else if reduceMotion {
                    dragY = 0
                } else {
                    withAnimation(.otaEase(0.3)) { dragY = 0 }
                }
            }
    }
}

/// Fundo: o fundo do filme bem desfocado e escurecido, descendo para o --breu.
private struct CastControllerBackground: View {
    let url: URL?

    var body: some View {
        ZStack {
            Color.breu
            RemoteImage(url: url, fade: 0.6, curve: Animation.otaEase)
                .scaleEffect(1.35)
                .blur(radius: 48, opaque: true)
                .opacity(0.75)
            LinearGradient(stops: [
                .init(color: Color.black.opacity(0.30), location: 0),
                .init(color: Color.breu.opacity(0.72), location: 0.42),
                .init(color: Color.breu.opacity(0.96), location: 0.78),
                .init(color: Color.breu, location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Círculo de 40 (vidro claro) com área de toque de 44.
private struct CastRoundButton<Content: View>: View {
    let label: String
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button(action: action) {
            content()
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.white.opacity(0.12)))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.pressCirc)
        .accessibilityLabel(label)
    }
}

/// Barra de tempo com o balão do tempo ao arrastar; tempo passado à esquerda, restante à direita.
private struct CastSeekSection: View {
    @ObservedObject var timeline: CastTimeline
    @EnvironmentObject private var cast: CastController

    var body: some View {
        let d = timeline.duration
        let shown = timeline.scrubFraction.map { $0 * d } ?? timeline.current
        let fraction = d > 0 ? min(1, max(0, shown / d)) : 0
        VStack(spacing: 6) {
            CastScrubber(fraction: fraction,
                         scrubbing: timeline.scrubFraction != nil,
                         bubble: OTAFormat.clock(shown),
                         onChanged: { cast.scrubChanged($0) },
                         onEnded: { cast.scrubEnded($0) })
                .accessibilityElement()
                .accessibilityLabel("Posição na TV")
                .accessibilityValue("\(OTAFormat.clock(shown)) de \(OTAFormat.clock(d))")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: cast.skip(10)
                    case .decrement: cast.skip(-10)
                    @unknown default: break
                    }
                }
            HStack {
                Text(OTAFormat.clock(shown))
                Spacer(minLength: 8)
                Text("-" + OTAFormat.clock(max(0, d - shown)))
            }
            .monoStyle(12)
            .foregroundStyle(Color.cinza)
            .lineLimit(1)
            .accessibilityHidden(true)
        }
    }
}

/// Trilho de 4 (6 arrastando), vermelho até a posição; bolinha gelo de 14 (20 arrastando).
/// O seek sai uma vez, ao soltar.
private struct CastScrubber: View {
    let fraction: Double
    let scrubbing: Bool
    let bubble: String
    let onChanged: (Double) -> Void
    let onEnded: (Double) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width)
            let x = CGFloat(fraction) * w
            let knob: CGFloat = scrubbing ? 20 : 14
            let track: CGFloat = scrubbing ? 6 : 4
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18)).frame(height: track)
                Capsule().fill(Color.vermelho).frame(width: max(0, x), height: track)
                Circle()
                    .fill(Color.gelo)
                    .frame(width: knob, height: knob)
                    .shadow(color: Color.black.opacity(0.45), radius: 3, x: 0, y: 1)
                    .offset(x: min(max(0, x - knob / 2), w - knob))
            }
            .frame(maxHeight: .infinity)
            .overlay {
                if scrubbing {
                    Text(bubble)
                        .monoStyle(13, weight: .semibold)
                        .foregroundStyle(Color.black)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.gelo))
                        .fixedSize()
                        .position(x: min(max(x, 40), w - 40), y: -14)
                        .allowsHitTesting(false)
                }
            }
            .animation(reduceMotion ? nil : Animation.otaEase(0.15), value: scrubbing)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in onChanged(Double(min(max(0, v.location.x / w), 1))) }
                    .onEnded { v in onEnded(Double(min(max(0, v.location.x / w), 1))) }
            )
        }
        .frame(height: 28)
    }
}

/// −10 · play/pausa (círculo gelo de 64, ícone preto) · +10.
private struct CastTransportRow: View {
    @ObservedObject var timeline: CastTimeline
    @EnvironmentObject private var cast: CastController

    var body: some View {
        HStack(spacing: 44) {
            skip(.castBack10, label: "Voltar 10 segundos") { cast.skip(-10) }
            Button {
                cast.togglePlay()
            } label: {
                Group {
                    if timeline.isPaused {
                        OTAIcon(.castPlay, size: 28)
                    } else {
                        OTAIcon(.castPause, size: 28, strokeWidth: 2.8)
                    }
                }
                .foregroundStyle(Color.black)
                .frame(width: 64, height: 64)
                .background(Circle().fill(Color.gelo))
                .contentShape(Circle())
            }
            .buttonStyle(.pressPlayerBig)
            .accessibilityLabel(timeline.isPaused ? "Continuar" : "Pausar")
            skip(.castFwd10, label: "Avançar 10 segundos") { cast.skip(10) }
        }
        .frame(maxWidth: .infinity)
    }

    private func skip(_ glyph: OTAGlyph, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            OTAIcon(glyph, size: 32, strokeWidth: 1.7)
                .foregroundStyle(Color.gelo)
                .frame(width: 56, height: 56)
                .contentShape(Circle())
        }
        .buttonStyle(.pressIcon)
        .accessibilityLabel(label)
    }
}

/// Linha "Áudio"/"Legendas": ícone, nome, valor atual à direita e a seta (só se dá para trocar).
private struct CastOptionRow: View {
    let symbol: String
    let title: String
    let value: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Color.gelo)
                    .frame(width: 30)
                Text(title)
                    .font(.ui(16, .semibold))
                    .foregroundStyle(Color.gelo)
                    .lineLimit(1)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                Text(value)
                    .font(.ui(15))
                    .foregroundStyle(Color.cinza)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if enabled {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.cinza)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(CastRowPressStyle())
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.62)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityHint(enabled ? "Abre a lista de opções" : "")
    }
}

/// Linha de lista: fundo claro enquanto o dedo está em cima (sem escala).
private struct CastRowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.white.opacity(configuration.isPressed ? 0.08 : 0))
    }
}

/// Volume da TV: alto-falante (mudo) · barra · alto-falante com ondas.
private struct CastVolumeRow: View {
    let volume: CastVolume
    @EnvironmentObject private var cast: CastController

    var body: some View {
        let level = volume.muted ? 0 : volume.level
        HStack(spacing: 8) {
            Button {
                cast.toggleMute()
            } label: {
                Image(systemName: volume.muted || level <= 0 ? "speaker.slash.fill" : "speaker.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.cinza)
                    .frame(width: 36, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressIcon)
            .accessibilityLabel(volume.muted ? "Tirar a TV do mudo" : "Deixar a TV no mudo")

            CastVolumeSlider(fraction: level,
                             onChanged: { cast.setVolume($0, final: false) },
                             onEnded: { cast.setVolume($0, final: true) })
                .accessibilityElement()
                .accessibilityLabel("Volume da TV")
                .accessibilityValue("\(Int((level * 100).rounded())) por cento")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: cast.setVolume(level + 0.05, final: true)
                    case .decrement: cast.setVolume(level - 0.05, final: true)
                    @unknown default: break
                    }
                }

            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.cinza)
                .frame(width: 36, height: 44)
                .accessibilityHidden(true)
        }
    }
}

/// Trilho de 4 (gelo até o nível, branco 18% depois) e bolinha gelo de 14.
private struct CastVolumeSlider: View {
    let fraction: Double
    let onChanged: (Double) -> Void
    let onEnded: (Double) -> Void

    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width)
            let x = CGFloat(min(1, max(0, fraction))) * w
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.18)).frame(height: 4)
                Capsule().fill(Color.gelo.opacity(0.9)).frame(width: max(0, x), height: 4)
                Circle()
                    .fill(Color.gelo)
                    .frame(width: 14, height: 14)
                    .shadow(color: Color.black.opacity(0.45), radius: 3, x: 0, y: 1)
                    .offset(x: min(max(0, x - 7), w - 14))
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { v in onChanged(Double(min(max(0, v.location.x / w), 1))) }
                    .onEnded { v in onEnded(Double(min(max(0, v.location.x / w), 1))) }
            )
        }
        .frame(height: 44)
    }
}

// MARK: - Lista de áudio / legendas

/// Folha que sobe de baixo, dentro do controle da TV, com a escolhida marcada em vermelho.
/// Trocar o áudio recarrega o filme na TV (toast "Trocando o áudio na TV…").
private struct CastTrackSheet: View {
    let kind: CastTrackKind
    let info: CastBarInfo

    @EnvironmentObject private var cast: CastController
    @Environment(\.metrics) private var metrics

    private struct Option: Identifiable {
        let id: Int
        let name: String
    }

    var body: some View {
        let options: [Option] = kind == .audio
            ? info.audios.map { Option(id: $0.id, name: $0.name) }
            : [Option(id: -1, name: "Desligada")] + info.subtitles.map { Option(id: $0.id, name: $0.name) }
        let selected: Int? = kind == .audio ? info.audioSelected : info.subSelected
        let shape = UnevenRoundedRectangle(topLeadingRadius: 24, bottomLeadingRadius: 0,
                                           bottomTrailingRadius: 0, topTrailingRadius: 24,
                                           style: .continuous)
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.white.opacity(0.28))
                .frame(width: 36, height: 5)
                .padding(.top, 8)
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(kind == .audio ? "Áudio" : "Legendas")
                        .font(.ui(20, .bold))
                        .foregroundStyle(Color.gelo)
                        .accessibilityAddTraits(.isHeader)
                    Text(kind == .audio ? "Trocar o áudio recarrega o filme na TV." : "Aparecem na TV na hora.")
                        .font(.ui(13))
                        .foregroundStyle(Color.cinza)
                }
                Spacer(minLength: 8)
                Button {
                    cast.trackSheet = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.gelo)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.white.opacity(0.12)))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.pressCirc)
                .accessibilityLabel("Fechar")
            }
            .padding(.leading, 20)
            .padding(.trailing, 10)
            .padding(.top, 6)
            .padding(.bottom, 8)

            ScrollView(.vertical, showsIndicators: options.count > 7) {
                VStack(spacing: 0) {
                    ForEach(options) { option in
                        let isSelected = option.id == selected
                        Button {
                            choose(option.id, isSelected: isSelected)
                        } label: {
                            HStack(spacing: 12) {
                                Text(option.name)
                                    .font(.ui(16, isSelected ? .semibold : .regular))
                                    .foregroundStyle(Color.gelo)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(Color.vermelho)
                                }
                            }
                            .padding(.horizontal, 20)
                            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(CastRowPressStyle())
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
            }
            .frame(height: min(CGFloat(options.count) * 54, metrics.height * 0.5))
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.bottom, metrics.safeBottom + 10)
        .frame(maxWidth: .infinity)
        .background(
            ZStack {
                BackdropBlur(radius: 24, saturation: 1.6).clipShape(shape)
                shape.fill(Color(rgba: 30, 23, 25, 0.94))
                shape.stroke(Color.linha, lineWidth: 1)
            }
            .ignoresSafeArea()
        )
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }

    private func choose(_ id: Int, isSelected: Bool) {
        if isSelected {
            cast.trackSheet = nil
            return
        }
        switch kind {
        case .audio: cast.chooseAudio(id)
        case .subtitle: cast.chooseSubtitle(id)
        }
    }
}

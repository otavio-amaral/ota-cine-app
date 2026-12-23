import SwiftUI
import AVKit

// Controles do player (player.md §5–§7 e §10): barra do topo com o menu de faixas,
// fileira do meio (±10 e play/pausa) e barra de baixo (título, barra de progresso, tempos).

// MARK: - Medidas que dependem da tela

struct PlayerLayout {
    let width: CGFloat
    let height: CGFloat
    let safe: EdgeInsets

    init(metrics: ScreenMetrics) {
        width = metrics.width
        height = metrics.height
        safe = metrics.safe
    }

    var isLandscape: Bool { width > height }
    /// `@media (max-height: 500px)` (iPhone deitado) vence `max-width: 560px`.
    var isShort: Bool { height <= 500 }
    var skipSize: CGFloat { isShort ? 52 : (width <= 560 ? 56 : 62) }
    var playSize: CGFloat { isShort ? 68 : (width <= 560 ? 76 : 84) }
    /// gap: clamp(34px, 9vw, 110px)
    var centerGap: CGFloat { min(110, max(34, width * 0.09)) }
    /// font-size da cortina: clamp(64px, 9vw, 110px)
    var curtainLogoHeight: CGFloat { min(110, max(64, width * 0.09)) }
    /// ::cue font-size: clamp(18px, 2.6vw, 34px)
    var cueFontSize: CGFloat { min(34, max(18, width * 0.026)) }

    var topPadding: CGFloat { max(14, safe.top) }
    var topLeading: CGFloat { max(16, safe.leading) }
    var topTrailing: CGFloat { max(16, safe.trailing) }
    var bottomPadding: CGFloat { max(18, safe.bottom) }
    var bottomLeading: CGFloat { max(22, safe.leading) }
    var bottomTrailing: CGFloat { max(22, safe.trailing) }
    /// Largura de cada painel do aviso de toque duplo.
    var rippleWidth: CGFloat { width * 0.38 }
}

// MARK: - Peças comuns

/// `.pgroup`: cápsula de vidro com 4 pt de respiro e 2 pt entre os botões. Em pé
/// (`vertical`), os botões ficam um embaixo do outro (Elenco e Guardar a cena em tela estreita).
struct PlayerPill<Content: View>: View {
    let vertical: Bool
    let content: Content

    init(vertical: Bool = false, @ViewBuilder content: () -> Content) {
        self.vertical = vertical
        self.content = content()
    }

    var body: some View {
        Group {
            if vertical {
                VStack(spacing: 2) { content }
            } else {
                HStack(spacing: 2) { content }
            }
        }
        .padding(4)
        .background(PlayerGlass(shape: Capsule(), tint: Color(rgba: 36, 32, 33, 0.55)))
    }
}

/// `.pbtn`: 42×42, ícone 22 em gelo.
struct PlayerIconButton: View {
    let glyph: OTAGlyph
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            OTAIcon(glyph, size: 22)
                .foregroundStyle(Color.gelo)
                .frame(width: 42, height: 42)
                .contentShape(Circle())
        }
        .buttonStyle(.pressPlayerSmall)
        .accessibilityLabel(label)
    }
}

/// `.pbig`: círculo de vidro (±10 e play/pausa).
struct PlayerRoundButton<Content: View>: View {
    let size: CGFloat
    let label: String
    let action: () -> Void
    let content: Content

    init(size: CGFloat, label: String, action: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.size = size
        self.label = label
        self.action = action
        self.content = content()
    }

    var body: some View {
        Button(action: action) {
            content
                .foregroundStyle(Color.gelo)
                .frame(width: size, height: size)
                .background(PlayerGlass(shape: Circle(), tint: Color(rgba: 36, 32, 33, 0.45), blur: 18, saturation: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.pressPlayerBig)
        .accessibilityLabel(label)
    }
}

// MARK: - Barra do topo (§5)

struct PlayerTopBar: View {
    @ObservedObject var model: PlayerModel
    let layout: PlayerLayout
    let onFullscreen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var routes = AirPlayRoutes()
    @EnvironmentObject private var cast: CastController
    @EnvironmentObject private var sessao: SessaoStore
    /// O administrador tem "Marcar cena pós-créditos aqui" no menu (recursos.md §3).
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var dublagem: DublagemStore
    @EnvironmentObject private var bolao: BolaoStore

    /// `#pPip` só aparece com suporte no aparelho (nas capturas, `-OTADemoShowPiP` o mostra
    /// mesmo no simulador, que não tem PiP, para conferir a pílula com três botões).
    private let pipSupported = AVPictureInPictureController.isPictureInPictureSupported()
        || DemoMode.config?.forcePiP == true

    /// Botões depois do de faixas na pílula da direita: o de transmitir (só quando há para
    /// onde, como o `#pCast` do web), o de imagem em imagem (com suporte) e o de tela cheia.
    private var buttonsAfterTracks: Int {
        1 + (routes.available ? 1 : 0) + (showsCast ? 1 : 0) + (pipSupported ? 1 : 0)
    }

    /// Na Sessão a dois o Chromecast some (recursos.md §2.6: "Desconecte a TV para assistir junto").
    private var showsCast: Bool {
        cast.showsButton && !model.emSessao && !sessao.cobre(itemId: model.item.id)
    }

    private var panelWidth: CGFloat { min(280, max(200, layout.width - 32)) }

    /// O painel fica sob o botão de faixas (borda direita alinhada com a dele), sem sair da tela.
    private var panelTrailing: CGFloat {
        let underButton = layout.topTrailing + 4 + CGFloat(buttonsAfterTracks) * 44
        let maxTrailing = max(8, layout.width - panelWidth - 16)
        return min(underButton, maxTrailing)
    }

    /// Topo do painel de faixas: logo abaixo das pílulas.
    private var panelTop: CGFloat { layout.topPadding + 4 + 42 + 12 }

    /// O painel vai até perto do pé da tela (com margem de segurança), e não só até 60%:
    /// com o "Dormir" e o "Curador" o menu é comprido e rola dentro do que sobrar.
    private var panelMaxHeight: CGFloat {
        let bottomMargin = max(16, layout.safe.bottom) + 8
        return max(160, layout.height - panelTop - bottomMargin)
    }

    var body: some View {
        let visible = model.controlsVisible
        ZStack(alignment: .topTrailing) {
            // Nunca mais largo que a tela: primeiro tudo numa fileira; se não couber, Elenco e
            // Guardar a cena descem para uma pílula em pé embaixo do fechar; no último caso
            // (muitas saídas de transmissão em tela estreita) sai também o imagem em imagem.
            ViewThatFits(in: .horizontal) {
                topRow(acoesNaFileira: true, comPip: true)
                topRow(acoesNaFileira: false, comPip: true)
                topRow(acoesNaFileira: false, comPip: false)
            }
            .padding(.top, layout.topPadding)
            .padding(.leading, layout.topLeading)
            .padding(.trailing, layout.topTrailing)

            if model.tracksOpen {
                PlayerTracksPanel(model: model, sono: model.sono, maxHeight: panelMaxHeight)
                    .frame(width: panelWidth)
                    .padding(.top, panelTop)
                    .padding(.trailing, panelTrailing)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .offset(y: visible ? 0 : -8)
        .animation(reduceMotion ? nil : .otaEase(0.3), value: visible)
        .opacity(visible ? 1 : 0)
        .animation(reduceMotion ? nil : .cssEase(0.3), value: visible)
        .allowsHitTesting(visible)
    }

    /// Uma das três arrumações do topo (ver o `ViewThatFits` do body).
    private func topRow(acoesNaFileira: Bool, comPip: Bool) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                PlayerPill {
                    PlayerIconButton(glyph: .close, label: "Fechar o filme") {
                        model.close()
                    }
                    if acoesNaFileira {
                        pauseActions(mostraTexto: layout.width > 640)
                    }
                }
                if !acoesNaFileira && model.mostraAcoesPausa {
                    PlayerPill(vertical: true) {
                        pauseActions(mostraTexto: false)
                    }
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            rightPill(comPip: comPip)
                .layoutPriority(1)
        }
    }

    /// Com o filme pausado: "Elenco" e "Guardar a cena" (recursos.md §7.1 e §7.2).
    @ViewBuilder
    private func pauseActions(mostraTexto: Bool) -> some View {
        if model.mostraAcoesPausa {
            if !model.atores.isEmpty {
                PlayerAcaoBotao(forma: .elenco, titulo: ElencoTexto.titulo,
                                mostraTexto: mostraTexto) {
                    model.abrirElenco()
                }
            }
            // Com a dublagem ou o bolão no servidor, "Esta cena" abre as opções (§14 e §15).
            let temOpcoes = dublagem.disponivel || bolao.disponivel
            PlayerAcaoBotao(forma: .cena, titulo: temOpcoes ? EstaCenaTexto.titulo : CenaTexto.guardar,
                            mostraTexto: mostraTexto,
                            ocupado: model.guardandoCena) {
                if temOpcoes { model.abrirEstaCena() } else { model.guardarCena() }
            }
        }
    }

    private func rightPill(comPip: Bool) -> some View {
        PlayerPill {
            // Modo cama (§7.3): a lua (compacta, com o tempo embaixo) abre o menu no "Dormir".
            PlayerLuaBotao(sono: model.sono) {
                if !model.tracksOpen { model.toggleTracks() }
            }
            // Sempre à vista: o menu tem também o "Dormir".
            PlayerIconButton(glyph: .tracks, label: "Áudio e legendas") {
                model.toggleTracks()
            }
            if routes.available {
                PlayerAirPlayButton()
                    .accessibilityLabel("Transmitir na TV")
            }
            // `#pCast`: Chromecast (spec/cast.md), ao lado do AirPlay.
            if showsCast {
                PlayerCastButton(model: model)
            }
            if comPip && pipSupported {
                PlayerIconButton(glyph: .pip, label: "Imagem em imagem") {
                    model.togglePictureInPicture()
                }
            }
            PlayerIconButton(glyph: .fullscreen, label: "Tela cheia") {
                model.closeTracks()
                onFullscreen()
            }
        }
    }
}

// MARK: - Menu "Áudio e legendas" (§10)

/// Fundo dos itens: só aparece ao pressionar (o hover do web não existe no toque).
private struct PlayerMenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 10, style: .circular)
                    .fill(configuration.isPressed ? Color.otaFill : Color.clear)
            )
    }
}

struct PlayerTracksPanel: View {
    @ObservedObject var model: PlayerModel
    /// Modo cama (recursos.md §7.3): o item escolhido do "Dormir".
    @ObservedObject var sono: SonoTimer
    let maxHeight: CGFloat

    @State private var appeared = false
    @State private var contentHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var toasts: ToastCenter

    /// Altura do esmaecido no pé quando o menu não cabe inteiro (dica de que rola).
    private static let fadeHeight: CGFloat = 28

    var body: some View {
        let overflows = contentHeight > maxHeight + 0.5
        let height = contentHeight > 0 ? min(maxHeight, contentHeight) : maxHeight
        ScrollView(.vertical, showsIndicators: true) {
            menuContent
                .background(
                    GeometryReader { g in
                        Color.clear
                            .onAppear { contentHeight = g.size.height }
                            .onChange(of: g.size.height) { _, newHeight in
                                contentHeight = newHeight
                            }
                    }
                )
                // Folga no fim para o último item ("Desligar") sair de baixo do esmaecido.
                .padding(.bottom, overflows ? PlayerTracksPanel.fadeHeight : 0)
        }
        .scrollIndicatorsFlash(onAppear: true)
        .frame(height: height)
        .mask {
            if overflows {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [Color.black, Color.black.opacity(0)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: PlayerTracksPanel.fadeHeight)
                }
            } else {
                Color.black
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .circular))
        // Fundo quase opaco e desfocado: a legenda e o filme não aparecem através do menu.
        .background(PlayerTracksPanelBackground().allowsHitTesting(false))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .circular))
        // Toques no painel fora dos itens não chegam à superfície do player.
        .onTapGesture {}
        .scaleEffect(appeared ? 1 : 0.96, anchor: .top)
        .offset(y: appeared ? 0 : -4)
        .opacity(appeared ? 1 : 0)
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.otaEase(0.22)) { appeared = true }
            }
        }
    }

    private var menuContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.audioStreams.count > 1 {
                header("Áudio")
                ForEach(model.audioStreams, id: \.index) { stream in
                    row(stream.trackName, selected: stream.index == model.selection.audio) {
                        model.chooseAudio(stream.index)
                    }
                }
            }
            if !model.subtitleStreams.isEmpty {
                header("Legendas")
                row("Sem legendas", selected: model.selection.sub == -1 && !model.modoIngles) {
                    model.chooseSubtitle(-1)
                }
                // Modo inglês (recursos.md §6): só com áudio em inglês e legenda pt-BR no arquivo.
                if model.podeModoIngles {
                    row(InglesTexto.soQuandoPedir, selected: model.modoIngles) {
                        model.escolherSoQuandoPedir()
                    }
                }
                ForEach(model.subtitleStreams, id: \.index) { stream in
                    row(stream.trackName, selected: stream.index == model.selection.sub && !model.modoIngles) {
                        model.chooseSubtitle(stream.index)
                    }
                }
            }
            // Modo cama (recursos.md §7.3).
            header(CamaTexto.dormir)
            ForEach(SonoTimer.Modo.allCases) { modo in
                row(CamaTexto.opcao(modo), selected: sono.modo == modo) {
                    model.dormir(modo)
                }
            }
            row(CamaTexto.desligar, selected: sono.modo == nil) {
                model.dormir(nil)
            }
            // Nota do curador (recursos.md §3): só o administrador marca onde começa a cena.
            if casa.souAdmin {
                header(CasaTexto.curador)
                row(CasaTexto.marcarCena, selected: false) {
                    model.closeTracks()
                    NotaAcoes.marcarCena(item: model.item, segundos: model.timeline.current,
                                         casa: casa, toasts: toasts)
                }
            }
        }
        .padding(6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// h3: 700 12px, letter-spacing .08em, maiúsculas, --cinza, margem 12 14 4 14.
    private func header(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.ui(12, .bold))
            .tracking(12 * 0.08)
            .foregroundStyle(Color.cinza)
            .lineLimit(1)
            .frame(height: 12)
            .padding(.top, 12)
            .padding(.leading, 14)
            .padding(.trailing, 14)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    /// Item: 15px, padding 11 14 11 38, raio 10; o escolhido em negrito com o visto vermelho em x = 15.
    private func row(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // line-height 1.45 (21,75 pt por linha): espaço entre linhas + meia entrelinha
            // em cima e embaixo, como a caixa de linha do CSS.
            Text(label)
                .font(.ui(15, selected ? .bold : .regular))
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.leading)
                .statesLineHeight(1.45, size: 15, weight: selected ? .bold : .regular)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 21.75, alignment: .leading)
                .padding(.top, 11)
                .padding(.bottom, 11)
                .padding(.leading, 38)
                .padding(.trailing, 14)
                .overlay(alignment: .leading) {
                    if selected {
                        PlayerCheckShape()
                            .stroke(Color.vermelho, style: StrokeStyle(lineWidth: 2.5, lineCap: .butt, lineJoin: .miter))
                            // ::before tem 11×6 de conteúdo + borda de 2,5 à esquerda e embaixo
                            // (o `* { box-sizing }` não pega pseudo-elementos): caixa de 13,5×8,5,
                            // topo em 50% − 5, então o centro fica 0,75 acima do meio da linha.
                            .frame(width: 13.5, height: 8.5)
                            .rotationEffect(.degrees(-45))
                            .offset(x: 15, y: -0.75)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(PlayerMenuRowStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Fundo do painel de faixas: desfoque 30, tinta escura a 97% + borda --linha + sombra
/// 0 22 60 .55. Mais fechado que o --painel (.92) para a legenda não aparecer por trás.
private struct PlayerTracksPanelBackground: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .circular)
        ZStack {
            OuterShadow(shape: shape, color: Color.black.opacity(0.55), radius: 30, y: 22)
            BackdropBlur(radius: 30, saturation: 1.2).clipShape(shape)
            shape.fill(Color(rgba: 24, 19, 21, 0.97))
            shape.strokeBorder(Color.linha, lineWidth: 1)
        }
    }
}

// MARK: - Fileira do meio (§6)

struct PlayerCenterControls: View {
    @ObservedObject var model: PlayerModel
    let layout: PlayerLayout

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var playFocused: Bool

    /// `.pbig--oque`: 50, 46 em telas de até 560 pt, 44 deitado.
    private var oqueSize: CGFloat { layout.isShort ? 44 : (layout.width <= 560 ? 46 : 50) }
    /// right: calc(100% + clamp(16px, 3vw, 40px)); 14 em telas de até 560 pt.
    private var oqueGap: CGFloat { layout.width <= 560 ? 14 : min(40, max(16, layout.width * 0.03)) }

    var body: some View {
        // Celular deitado: enquanto o cartão "Próximo" está aberto, os botões do meio saem.
        let visible = model.controlsVisible && !(layout.isShort && model.nextVisible)
        // Com o "O que ele disse?" à esquerda, os botões se aproximam no celular em pé.
        // Em 375 pt o espaço menor deixa o "O que ele disse?" a 16 pt da borda.
        let gap: CGFloat = (model.modoIngles && layout.width <= 560)
            ? (layout.width < 390 ? 18 : 24)
            : layout.centerGap
        HStack(spacing: gap) {
            PlayerRoundButton(size: layout.skipSize, label: "Voltar 10 segundos", action: {
                model.skipButton(-10)
            }) {
                OTAIcon(.back10, size: 32, strokeWidth: 1.9)
            }
            // Modo inglês (recursos.md §6): fora do fluxo, à esquerda do −10 (o play fica no
            // centro). O overlay alinha a borda esquerda dos dois; o offset leva o botão inteiro
            // (tamanho + respiro) para a esquerda, e o toque vai junto com o desenho.
            .overlay(alignment: .leading) {
                if model.modoIngles {
                    PlayerRoundButton(size: oqueSize, label: InglesTexto.oQueEleDisse, action: {
                        model.oQueEleDisse()
                    }) {
                        PlayerCasaIcone(forma: .oque, size: 25)
                    }
                    .fixedSize()
                    .offset(x: -(oqueSize + oqueGap))
                    .accessibilityLabel(InglesTexto.oQueEleDisse)
                }
            }

            PlayerRoundButton(size: layout.playSize, label: model.isPaused ? "Continuar" : "Pausar", action: {
                model.togglePlay()
            }) {
                if model.isPaused {
                    OTAIcon(.play, size: 40)
                } else {
                    OTAIcon(.pause, size: 40, strokeWidth: 2.6)
                }
            }
            .opacity(model.isLoading ? 0 : 1)
            .animation(reduceMotion ? nil : .cssEase(0.2), value: model.isLoading)
            .allowsHitTesting(!model.isLoading)
            // O foco vai para o play ao abrir (o `#player` do web é um diálogo modal).
            .accessibilityFocused($playFocused)

            PlayerRoundButton(size: layout.skipSize, label: "Avançar 10 segundos", action: {
                model.skipButton(10)
            }) {
                OTAIcon(.fwd10, size: 32, strokeWidth: 1.9)
            }
        }
        .opacity(visible ? 1 : 0)
        .animation(reduceMotion ? nil : .cssEase(0.3), value: visible)
        .allowsHitTesting(visible)
        // Deitado com o "Próximo" aberto os botões do meio saem também do VoiceOver.
        .accessibilityHidden(layout.isShort && model.nextVisible)
        .onAppear {
            guard UIAccessibility.isVoiceOverRunning else { return }
            Task { @MainActor in
                // Espera o resto do app sair da árvore de acessibilidade.
                try? await Task.sleep(nanoseconds: 500_000_000)
                playFocused = true
            }
        }
    }
}

// MARK: - Barra de baixo (§7)

struct PlayerBottomBar: View {
    @ObservedObject var model: PlayerModel
    @ObservedObject var timeline: PlayerTimeline
    let layout: PlayerLayout

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let visible = model.controlsVisible
        VStack(alignment: .leading, spacing: 4) {
            // Episódio: "Série · T1:E2 · Nome" (T11).
            Text(model.item.fullName)
                .font(.ui(17, .bold))
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
                .truncationMode(.tail)
                .shadow(color: Color.black.opacity(0.6), radius: 4, x: 0, y: 1)
                .frame(maxWidth: .infinity, minHeight: 21.25, alignment: .leading)
                .padding(.bottom, 4)

            PlayerScrubber(model: model, timeline: timeline)

            PlayerTimesRow(model: model, timeline: timeline)
        }
        .padding(.leading, layout.bottomLeading)
        .padding(.trailing, layout.bottomTrailing)
        .padding(.bottom, layout.bottomPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .offset(y: visible ? 0 : 8)
        .animation(reduceMotion ? nil : .otaEase(0.3), value: visible)
        .opacity(visible ? 1 : 0)
        .animation(reduceMotion ? nil : .cssEase(0.3), value: visible)
        .allowsHitTesting(visible)
    }
}

/// "0:00" à esquerda (posição; a do dedo enquanto arrasta) e, à direita, `#pLeft`: um botão
/// que alterna "-1:42:07" (restante) e "termina às 23:40" (player.md P5, `cine.leftmode`).
struct PlayerTimesRow: View {
    @ObservedObject var model: PlayerModel
    @ObservedObject var timeline: PlayerTimeline

    @State private var showsEnd = LocalPrefs.playerShowsEndTime

    var body: some View {
        let d = timeline.duration
        let shown: Double = timeline.scrubFraction.map { $0 * d } ?? timeline.current
        let left = max(0, d - timeline.current)
        HStack(spacing: 8) {
            Text(OTAFormat.clock(shown))
            Spacer(minLength: 0)
            Button {
                showsEnd.toggle()
                LocalPrefs.playerShowsEndTime = showsEnd
                model.wake()
            } label: {
                // O horário "anda" a cada tique e também a cada 20 s (inclusive pausado).
                TimelineView(.periodic(from: .now, by: 20)) { context in
                    Text(showsEnd ? DetailEndTime.label(seconds: left, from: context.date)
                                  : "-" + OTAFormat.clock(left))
                }
                .otaLinkHitArea(top: 14, bottom: 18, horizontal: 12)
            }
            .buttonStyle(.pressNone)
            .accessibilityHint("Alterna entre o tempo restante e o horário de término")
        }
        .font(.ui(12, .semibold))
        .monospacedDigit()
        .foregroundStyle(Color.gelo82)
        .lineLimit(1)
        .frame(height: 12)
        .accessibilityElement(children: .contain)
    }
}

/// Barra de progresso: trilho 6 pt (branco 12% por cima de tudo), buffer branco 32%,
/// assistido em vermelho; bolinha 16 pt que cresce para 1,3 enquanto arrasta. Desenho numa
/// linha de 24 pt; o dedo pega 10 pt acima e abaixo (44 pt). Encostar já leva a bolinha ao
/// ponto, arrastar mostra o balão com o tempo e só um seek é feito ao soltar (player.md P3).
struct PlayerScrubber: View {
    @ObservedObject var model: PlayerModel
    @ObservedObject var timeline: PlayerTimeline

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Onde o dedo está (x na barra), para o balão.
    @State private var fingerX: CGFloat = 0
    @State private var bubbleSize: CGSize = .zero
    /// Dedo na barra. `@GestureState` volta a false sozinho quando o arrasto é cancelado (app
    /// saindo do primeiro plano, gesto do sistema, a barra deixando de receber toques): aí o
    /// seek é feito onde o balão estava (o `pointercancel` → `commitSeek` do web).
    @GestureState private var touching = false

    var body: some View {
        GeometryReader { g in
            let w = max(g.size.width, 17)
            let d = timeline.duration
            let played = PlayerScrubber.clamp(timeline.scrubFraction ?? (d > 0 ? timeline.current / d : 0))
            let buffered = PlayerScrubber.clamp(d > 0 ? timeline.buffered / d : 0)
            let dragging = timeline.scrubFraction != nil
            let thumbCenter = 8 + played * (w - 16)

            ZStack(alignment: .topLeading) {
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(Color.white.opacity(0.32))
                        .frame(width: w * buffered)
                    Rectangle()
                        .fill(Color.vermelho)
                        .frame(width: w * played)
                    Rectangle()
                        .fill(Color.white.opacity(0.12))
                }
                .frame(width: w, height: 6)
                .clipShape(Capsule())
                .offset(y: 9)

                Circle()
                    .fill(Color.gelo)
                    .frame(width: 16, height: 16)
                    .shadow(color: Color.black.opacity(0.5), radius: 3, x: 0, y: 1)
                    .scaleEffect(dragging ? 1.3 : 1)
                    .animation(reduceMotion ? nil : .otaSpring(0.2), value: dragging)
                    .offset(x: thumbCenter - 8, y: 4)
            }
            .frame(width: w, height: 24, alignment: .topLeading)
            .overlay(alignment: .topLeading) {
                if let f = timeline.scrubFraction, d > 0 {
                    let half = bubbleSize.width / 2
                    // Sem dedo na barra (o arrasto do modo demo), o balão fica no ponto da fração.
                    let fx = touching ? fingerX : CGFloat(f) * w
                    let x = min(max(fx, half), max(half, w - half))
                    PlayerSeekBubble(text: OTAFormat.clock(f * d))
                        .background(
                            GeometryReader { b in
                                Color.clear
                                    .onAppear { bubbleSize = b.size }
                                    .onChange(of: b.size) { _, size in bubbleSize = size }
                            }
                        )
                        .offset(x: x - half, y: -6 - bubbleSize.height)
                        .opacity(bubbleSize == .zero ? 0 : 1)
                }
            }
            // Área de toque de 44 pt (o desenho continua com 24).
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .padding(.vertical, -10)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($touching) { _, state, _ in state = true }
                    .onChanged { value in
                        fingerX = min(max(0, value.location.x), w)
                        model.scrubChanged(PlayerScrubber.fraction(at: value.location.x, width: w))
                    }
                    .onEnded { value in
                        model.scrubEnded(PlayerScrubber.fraction(at: value.location.x, width: w))
                    }
            )
        }
        .frame(height: 24)
        .onChange(of: touching) { _, isTouching in
            guard !isTouching else { return }
            // Depois do onEnded (que já limpa); só sobra trabalho se o arrasto foi cancelado.
            Task { @MainActor in model.scrubCancelled() }
        }
        .onDisappear {
            model.scrubCancelled()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Posição do filme")
        .accessibilityValue(accessibilityText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: model.skipButton(10)
            case .decrement: model.skipButton(-10)
            @unknown default: break
            }
        }
    }

    /// `aria-valuetext`: "12:30 de 2:21:05" (de 10 em 10 s de filme; ao vivo no arrasto).
    private var accessibilityText: String {
        let d = timeline.duration
        let t: Double
        if let f = timeline.scrubFraction {
            t = f * d
        } else {
            t = (timeline.current / 10).rounded(.down) * 10
        }
        return d > 0 ? "\(OTAFormat.clock(t)) de \(OTAFormat.clock(d))" : OTAFormat.clock(t)
    }

    static func clamp(_ value: Double) -> CGFloat {
        guard value.isFinite else { return 0 }
        return CGFloat(min(1, max(0, value)))
    }

    /// No toque o web usa a largura inteira da barra: fração = x / largura.
    static func fraction(at x: CGFloat, width: CGFloat) -> Double {
        let track = max(1, width)
        return Double(min(1, max(0, x / track)))
    }
}

/// `.seek__bubble`: padding 4 9, cápsula, fundo rgba(30,23,25,.9), borda --linha,
/// 600 12/1 com algarismos tabulares, gelo 82%. Decorativo (sem acessibilidade).
struct PlayerSeekBubble: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.ui(12, .semibold))
            .monospacedDigit()
            .foregroundStyle(Color.gelo82)
            .lineLimit(1)
            .fixedSize()
            .frame(height: 12)
            .padding(.vertical, 4)
            .padding(.horizontal, 9)
            .background(
                Capsule()
                    .fill(Color(rgba: 30, 23, 25, 0.9))
                    .overlay(Capsule().strokeBorder(Color.linha, lineWidth: 1))
                    .padding(-1)
            )
            .padding(1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

// MARK: - Cartão "Próximo" (player.md P1)

/// `.menu__panel.nextcard`: superfície dos menus (painel, borda --linha, raio 16, desfoque 24,
/// sombra 0 22 60 .55, padding 12). Retrato: miniatura 16:9 de 112 + "Próximo" e o título;
/// embaixo "Assistir agora" (branco, sem ícone) e "Ver créditos". Paisagem (altura ≤ 500):
/// 300 de largura, sem miniatura. Sem contagem no iPhone.
struct PlayerNextCard: View {
    @ObservedObject var model: PlayerModel
    let next: BaseItem
    let layout: PlayerLayout

    @State private var appeared = false
    @State private var artFailed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var sideLeading: CGFloat { max(22, layout.safe.leading) }
    private var sideTrailing: CGFloat { max(22, layout.safe.trailing) }

    private var cardWidth: CGFloat {
        let room = max(0, layout.width - sideLeading - sideTrailing)
        return min(layout.isShort ? 300 : 340, room)
    }

    var body: some View {
        let compact = layout.isShort
        let artURL = model.nextArtURL
        let showsArt = !compact && artURL != nil
        VStack(alignment: .leading, spacing: compact ? 10 : 12) {
            HStack(alignment: .center, spacing: 12) {
                if showsArt {
                    ZStack {
                        Color.breu3
                        if !artFailed {
                            RemoteImage(url: artURL, onFailure: { artFailed = true })
                        }
                    }
                    .frame(width: 112, height: 63)
                    .clipShape(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular))
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    // .nextcard__kicker herda o line-height 1.45 do body (18,85 pt) e tem 2 de
                    // margem embaixo (o spacing do VStack).
                    Text("Próximo")
                        .font(.ui(13, .semibold))
                        .foregroundStyle(Color.cinza)
                        .lineLimit(1)
                        .statesLineHeight(1.45, size: 13, weight: .semibold)
                    Text(PlayerModel.nextTitle(next))
                        .font(.ui(16, .bold))
                        .foregroundStyle(Color.gelo)
                        .lineSpacing(1)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
            HStack(spacing: 16) {
                Button {
                    model.advance()
                } label: {
                    Text("Assistir agora")
                        .font(.ui(17, .bold))
                        .foregroundStyle(Color.black)
                        .lineLimit(1)
                        .padding(.horizontal, compact ? 16 : 20)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular).fill(Color.gelo))
                        .contentShape(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular))
                }
                .buttonStyle(.pressBtn)

                OTALinkButton("Ver créditos") {
                    model.dismissNext()
                }
                .fixedSize()
            }
        }
        // 12 de padding + 1 da borda (--linha) que o fundo desenha por dentro.
        .padding(13)
        .frame(width: cardWidth, alignment: .leading)
        .background(PlayerNextCardBackground().allowsHitTesting(false))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .circular))
        // Toques no cartão fora dos botões não chegam à superfície do player.
        .onTapGesture {}
        .scaleEffect(appeared ? 1 : 0.96, anchor: .top)
        .offset(y: appeared ? 0 : -4)
        .opacity(appeared ? 1 : 0)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Próximo, \(PlayerModel.nextTitle(next))")
        .onAppear {
            if reduceMotion {
                appeared = true
            } else {
                withAnimation(.otaEase(0.22)) { appeared = true }
            }
        }
        .padding(.trailing, sideTrailing)
        .padding(.bottom, max(18, layout.safe.bottom) + 88)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}

/// Fundo do cartão: desfoque 24 + saturação 1.6, --painel, borda --linha, sombra 0 22 60 .55.
private struct PlayerNextCardBackground: View {
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .circular)
        ZStack {
            OuterShadow(shape: shape, color: Color.black.opacity(0.55), radius: 30, y: 22)
            BackdropBlur(radius: 24, saturation: 1.6).clipShape(shape)
            shape.fill(Color.painel)
            shape.strokeBorder(Color.linha, lineWidth: 1)
        }
    }
}

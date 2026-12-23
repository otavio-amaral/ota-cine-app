import SwiftUI
import AVFoundation

/// Canal ao vivo em tela cheia, com o intervalo vermelho (spec/recursos.md §13).
struct CanalAoVivoView: View {
    @EnvironmentObject private var canal: CanalStore

    var body: some View {
        ZStack {
            Color.black
            if let m = canal.aoVivo {
                CanalAoVivoTela(m: m)
                    .id(ObjectIdentifier(m))
            }
        }
    }
}

private struct CanalAoVivoTela: View {
    @ObservedObject var m: CanalAoVivoModel

    @EnvironmentObject private var canal: CanalStore
    @EnvironmentObject private var playback: PlaybackLauncher
    @EnvironmentObject private var sessao: SessaoStore
    @EnvironmentObject private var tracks: TrackSelectionStore
    @Environment(\.metrics) private var metrics

    var body: some View {
        ZStack {
            Color.black
            if m.fase == .filme {
                CanalFilme(m: m, girar: girar)
            } else {
                CanalIntervalo(m: m)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(m.fase == .filme ? "Canal OTA" : "Intervalo do Canal OTA")
        // O VoiceOver fica dentro do canal.
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { canal.fechar() }
        .onAppear { abrir() }
        .onDisappear {
            // Saiu por outro caminho (sair da conta).
            m.encerrar()
            if playback.request == nil { OrientationController.allowLandscape(false) }
        }
        // Outro filme ou a Sessão a dois abriu por cima: sai do canal.
        .onChange(of: playback.request?.id) { _, id in
            if id != nil { canal.fechar() }
        }
        .onChange(of: sessao.mostraSala) { _, mostra in
            if mostra { canal.fechar() }
        }
    }

    private func abrir() {
        m.comecar(tracks: tracks)
        OrientationController.allowLandscape(true)
        guard !DemoMode.isActive, m.fase == .filme else { return }
        // Abre deitado, como o player; a rotação continua livre.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 60_000_000)
            guard canal.aberto else { return }
            OrientationController.rotate(to: .landscape)
        }
    }

    private func girar() {
        let deitado = metrics.width > metrics.height
        OrientationController.rotate(to: deitado ? .portrait : .landscape)
        m.acordar()
    }
}

// MARK: - O filme do momento

private struct CanalFilme: View {
    @ObservedObject var m: CanalAoVivoModel
    let girar: () -> Void

    @EnvironmentObject private var canal: CanalStore
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let layout = PlayerLayout(metrics: metrics)
        ZStack {
            imagem

            PlayerSubtitleOverlay(timeline: m.timeline, fontSize: layout.cueFontSize)
                .allowsHitTesting(false)

            PlayerShade()
                .opacity(m.controles ? 1 : 0)
                .animation(reduceMotion ? nil : Animation.cssEase(0.35), value: m.controles)
                .allowsHitTesting(false)

            if !reduceMotion && !m.cortinaAberta {
                PlayerCurtain(logoHeight: layout.curtainLogoHeight)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }

            // Superfície de toque, abaixo dos botões.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { m.toqueDuplo() }
                .onTapGesture { m.toque() }
                .accessibilityHidden(true)

            if m.carregando {
                PlayerSpinner(reduceMotion: reduceMotion)
            }

            controles(layout)
                .opacity(m.controles ? 1 : 0)
                .animation(reduceMotion ? nil : Animation.cssEase(0.3), value: m.controles)
                .allowsHitTesting(m.controles)
        }
        .animation(reduceMotion ? nil : Animation.otaEase(0.7), value: m.cortinaAberta)
    }

    @ViewBuilder
    private var imagem: some View {
        if let url = m.quadroDemo {
            RemoteImage(url: url)
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            CanalVideo(player: m.player)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func controles(_ layout: PlayerLayout) -> some View {
        ZStack {
            if !m.carregando {
                botaoTocar(layout)
            }
            VStack(spacing: 0) {
                CanalTopo(m: m, layout: layout, girar: girar)
                Spacer(minLength: 0)
                CanalPosto(m: m, timeline: m.timeline, layout: layout)
            }
            if m.faixasAbertas {
                CanalFaixas(m: m)
                    .padding(.top, layout.topPadding + 58)
                    .padding(.bottom, layout.bottomPadding)
                    .padding(.trailing, layout.topTrailing)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            }
        }
    }

    private func botaoTocar(_ layout: PlayerLayout) -> some View {
        Button { m.alternar() } label: {
            CanalTocarIcone(pausado: m.pausado)
                .foregroundStyle(Color.gelo)
                .frame(width: layout.playSize, height: layout.playSize)
                .background(PlayerGlass(shape: Circle(), tint: Color(rgba: 36, 32, 33, 0.45), blur: 18, saturation: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.pressPlayerBig)
        .accessibilityLabel(m.pausado ? "Continuar" : "Pausar")
    }
}

private struct CanalTocarIcone: View {
    let pausado: Bool

    var body: some View {
        if pausado {
            OTAIcon(.play, size: 40)
        } else {
            OTAIcon(.pause, size: 40, strokeWidth: 2.6)
        }
    }
}

/// O AVPlayer do canal numa camada própria.
private struct CanalVideo: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerLayerView {
        let v = PlayerLayerView()
        v.backgroundColor = .black
        v.isUserInteractionEnabled = false
        v.playerLayer.videoGravity = .resizeAspect
        v.playerLayer.backgroundColor = UIColor.black.cgColor
        v.playerLayer.player = player
        return v
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {
        if uiView.playerLayer.player !== player { uiView.playerLayer.player = player }
    }

    static func dismantleUIView(_ uiView: PlayerLayerView, coordinator: ()) {
        uiView.playerLayer.player = nil
    }
}

// MARK: - Topo: fechar, "Ao vivo", faixas, AirPlay e tela cheia

private struct CanalTopo: View {
    @ObservedObject var m: CanalAoVivoModel
    let layout: PlayerLayout
    let girar: () -> Void

    @EnvironmentObject private var canal: CanalStore
    @StateObject private var rotas = AirPlayRoutes()

    var body: some View {
        HStack(spacing: 12) {
            grupo {
                botao(.close, "Sair do canal") { canal.fechar() }
            }
            // Para trás em tela estreita, a pílula de baixo já diz tudo.
            if m.atras == 0 || layout.width > 520 {
                CanalNoAr(texto: m.atras > 0 ? "Atrasado" : "Ao vivo", apagado: m.atras > 0)
                    .id(m.atras > 0)
            }
            Spacer(minLength: 0)
            grupo {
                if m.temFaixas {
                    botao(.tracks, "Áudio e legendas") { m.alternarFaixas() }
                }
                if rotas.available {
                    PlayerAirPlayButton()
                        .accessibilityLabel("Transmitir")
                }
                botao(.fullscreen, "Tela cheia") { girar() }
            }
        }
        .padding(.top, layout.topPadding)
        .padding(.leading, layout.topLeading)
        .padding(.trailing, layout.topTrailing)
    }

    private func grupo<C: View>(@ViewBuilder _ conteudo: () -> C) -> some View {
        HStack(spacing: 2) { conteudo() }
            .padding(4)
            .background(PlayerGlass(shape: Capsule(), tint: Color(rgba: 36, 32, 33, 0.55)))
    }

    private func botao(_ icone: OTAGlyph, _ rotulo: String, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            OTAIcon(icone, size: 22)
                .foregroundStyle(Color.gelo)
                .frame(width: 42, height: 42)
                .contentShape(Circle())
        }
        .buttonStyle(.pressPlayerSmall)
        .accessibilityLabel(rotulo)
    }
}

// MARK: - Embaixo: bloco, nome, com quem, barra e o que vem depois

private struct CanalPosto: View {
    @ObservedObject var m: CanalAoVivoModel
    @ObservedObject var timeline: PlayerTimeline
    let layout: PlayerLayout

    @EnvironmentObject private var canal: CanalStore

    var body: some View {
        if let x = m.item {
            VStack(alignment: .leading, spacing: 14) {
                if layout.width <= 560 {
                    VStack(alignment: .leading, spacing: 14) {
                        nome(x)
                        lado
                    }
                } else {
                    HStack(alignment: .bottom, spacing: 24) {
                        nome(x)
                        Spacer(minLength: 0)
                        lado
                    }
                }
                CanalBarra(fracao: timeline.current / max(1, x.dur))
                horas(x)
            }
            .padding(.leading, layout.bottomLeading)
            .padding(.trailing, layout.bottomTrailing)
            .padding(.bottom, layout.bottomPadding + 8)
        }
    }

    private func nome(_ x: CanalItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if !x.bloco.isEmpty {
                Text(x.bloco)
                    .font(.ui(17))
                    .foregroundStyle(Color(rgba: 238, 240, 248, 0.8))
            }
            Text(x.nome)
                .font(.ui(20, .bold))
                .tracking(-0.4)
                .foregroundStyle(Color.gelo)
                .shadow(color: Color.black.opacity(0.5), radius: 4, y: 1)
                .lineLimit(2)
                .accessibilityAddTraits(.isHeader)
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private var lado: some View {
        if m.atras > 0 {
            HStack(spacing: 12) {
                Text("Você está \(CanalConta.relogio(Double(m.atras))) atrás")
                    .font(.ui(15))
                    .monospacedDigit()
                    .foregroundStyle(Color.gelo)
                    .lineLimit(1)
                CanalBotaoPequeno(titulo: "Voltar ao vivo", branco: true) { m.voltarAoVivo() }
            }
            .padding(.leading, 16)
            .padding([.top, .bottom, .trailing], 8)
            .background(RoundedRectangle(cornerRadius: 14, style: .circular).fill(Color(rgba: 38, 29, 32, 0.9)))
        } else {
            CanalGente(pessoas: canal.vendo.filter { !$0.isSame(asUserId: canal.eu) },
                       frase: CanalConta.fraseVendo(canal.vendo, eu: canal.eu, junto: true))
                .allowsHitTesting(false)
        }
    }

    private func horas(_ x: CanalItem) -> some View {
        HStack(alignment: .top, spacing: 16) {
            Text(CanalConta.hora(x.a))
            Spacer(minLength: 0)
            if let p = m.depois {
                Text("Às " + CanalConta.hora(p.a) + ": " + p.nome)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
            }
        }
        .font(.ui(14))
        .monospacedDigit()
        .foregroundStyle(Color.gelo82)
        .allowsHitTesting(false)
    }
}

// MARK: - Áudio e legendas

private struct CanalFaixas: View {
    @ObservedObject var m: CanalAoVivoModel

    var body: some View {
        // Cabe inteira ou rola.
        ViewThatFits(in: .vertical) {
            lista
            ScrollView(.vertical) { lista }
        }
        .frame(width: 280)
        .background(fundo)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .circular))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Áudio e legendas")
    }

    private var fundo: some View {
        RoundedRectangle(cornerRadius: 16, style: .circular)
            .fill(Color(rgba: 24, 19, 21, 0.97))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .circular).strokeBorder(Color.linha, lineWidth: 1))
    }

    private var lista: some View {
        VStack(alignment: .leading, spacing: 0) {
            if m.faixasDeAudio.count > 1 {
                titulo("Áudio")
                ForEach(m.faixasDeAudio, id: \.index) { f in
                    linha(f.trackName, f.index == m.selection.audio) { m.escolherAudio(f.index) }
                }
            }
            if !m.legendas.isEmpty {
                titulo("Legendas")
                linha("Sem legendas", m.selection.sub == -1) { m.escolherLegenda(-1) }
                ForEach(m.legendas, id: \.index) { f in
                    linha(f.trackName, f.index == m.selection.sub) { m.escolherLegenda(f.index) }
                }
            }
        }
        .padding(8)
    }

    private func titulo(_ t: String) -> some View {
        Text(t)
            .font(.ui(13, .semibold))
            .foregroundStyle(Color.cinza)
            .padding(.horizontal, 12)
            .padding(.top, 10)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func linha(_ t: String, _ ligada: Bool, _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            HStack(spacing: 10) {
                Text(t)
                    .font(.ui(15, ligada ? .semibold : .regular))
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if ligada {
                    OTAIcon(.check, size: 18)
                        .foregroundStyle(Color.vermelho)
                }
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressNone)
        .accessibilityAddTraits(ligada ? .isSelected : [])
    }
}

// MARK: - Intervalo

/// Vermelho, com a marca gigante e a contagem (`.cint`).
private struct CanalIntervalo: View {
    @ObservedObject var m: CanalAoVivoModel

    @EnvironmentObject private var canal: CanalStore
    @Environment(\.metrics) private var metrics

    var body: some View {
        ZStack {
            Color.vermelho
            marca
            VStack(alignment: .leading, spacing: 0) {
                sair
                Spacer(minLength: 12)
                meio
                Spacer(minLength: 12)
                depois
            }
            .foregroundStyle(Color.white)
            .padding(.top, max(18, metrics.safeTop))
            .padding(.bottom, max(22, metrics.safeBottom))
            .padding(.leading, max(20, metrics.safe.leading))
            .padding(.trailing, max(20, metrics.safe.trailing))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .clipped()
    }

    private var marca: some View {
        let larga = metrics.width >= 900
        let w = metrics.width * (larga ? 0.74 : 1.5)
        let h = w / OTALogoPaths.aspect
        // `right` e `top` do site, com o translateY(-54%).
        let x = metrics.width + metrics.width * (larga ? 0.04 : 0.34) - w / 2
        let y = metrics.height * (larga ? 0.5 : 0.34) - h * 0.04
        return CanalMarcaPulando(largura: w)
            .position(x: x, y: y)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var sair: some View {
        Button { canal.fechar() } label: {
            OTAIcon(.close, size: 22)
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color.black.opacity(0.22)))
                .contentShape(Circle())
        }
        .buttonStyle(.pressRound)
        .accessibilityLabel("Sair do canal")
    }

    @ViewBuilder
    private var meio: some View {
        if let p = m.proximo {
            let corpo = min(105, max(38.4, metrics.width * 0.07))
            VStack(alignment: .leading, spacing: 0) {
                Text("A seguir no Canal OTA")
                    .font(.ui(18, .semibold))
                Text(p.nome)
                    .font(.ui(corpo, .heavy))
                    .tracking(-corpo * 0.04)
                    .minimumScaleFactor(0.5)
                    .frame(maxWidth: corpo * 7.6, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                    .padding(.bottom, 20)
                    .accessibilityAddTraits(.isHeader)
                contagem(p)
            }
        }
    }

    private func contagem(_ p: CanalItem) -> some View {
        TimelineView(.periodic(from: Date(), by: 0.5)) { _ in
            Text(textoContagem(p))
                .font(.ui(min(42, max(26, metrics.width * 0.03)), .bold))
                .tracking(-0.5)
                .monospacedDigit()
        }
        .accessibilityAddTraits(.updatesFrequently)
    }

    private func textoContagem(_ p: CanalItem) -> String {
        let f = (p.a - canal.agora()) / 1000
        return f > 0 ? "Começa em " + CanalConta.relogio(f.rounded(.up)) : "Começando"
    }

    @ViewBuilder
    private var depois: some View {
        if let p = m.proximo {
            HStack(alignment: .top, spacing: 18) {
                ForEach(canal.seguintes(a: p, 3)) { x in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(CanalConta.hora(x.a))
                            .font(.ui(14))
                            .monospacedDigit()
                        Text(x.nome)
                            .font(.ui(17, .bold))
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// O, T e A pulando uma depois da outra (2,8 s). Parada com Reduzir Movimento e nas capturas.
private struct CanalMarcaPulando: View {
    let largura: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let altura = largura / OTALogoPaths.aspect
        let parada = reduceMotion || DemoMode.isActive
        TimelineView(.animation(minimumInterval: nil, paused: parada)) { contexto in
            let t = parada ? 0 : contexto.date.timeIntervalSinceReferenceDate
            ZStack {
                letra(OTALogoPaths.o, UnitPoint(x: 0.23, y: 0.974), t, altura)
                letra(OTALogoPaths.t, UnitPoint(x: 0.568, y: 0.711), t - 0.14, altura)
                letra(OTALogoPaths.a, UnitPoint(x: 0.811, y: 0.976), t - 0.28, altura)
            }
        }
        .frame(width: largura, height: altura)
    }

    private func letra(_ caminho: String, _ pe: UnitPoint, _ t: Double, _ altura: CGFloat) -> some View {
        let k = CanalMarcaPulando.quadro(t)
        return SVGShape(path: caminho, viewBox: OTALogoPaths.viewBox)
            .fill(Color(hex: 0xC40E17), style: FillStyle(eoFill: true))
            .scaleEffect(x: k.x, y: k.y, anchor: pe)
            .offset(y: k.sobe * altura)
    }

    /// `@keyframes cpulo`: agacha (14%), sobe (30%), volta (55%).
    private static func quadro(_ t: Double) -> (x: CGFloat, y: CGFloat, sobe: CGFloat) {
        var f = (t / 2.8).truncatingRemainder(dividingBy: 1)
        if f < 0 { f += 1 }
        let agacha: (Double, Double, Double) = (1.03, 0.9, 0)
        let alto: (Double, Double, Double) = (1, 1.05, -0.034)
        let normal: (Double, Double, Double) = (1, 1, 0)
        let de: (Double, Double, Double)
        let ate: (Double, Double, Double)
        let u: Double
        if f < 0.14 {
            de = normal; ate = agacha; u = f / 0.14
        } else if f < 0.30 {
            de = agacha; ate = alto; u = (f - 0.14) / 0.16
        } else if f < 0.55 {
            de = alto; ate = normal; u = (f - 0.30) / 0.25
        } else {
            return (1, 1, 0)
        }
        let e = 1 - pow(1 - u, 4)
        return (CGFloat(de.0 + (ate.0 - de.0) * e),
                CGFloat(de.1 + (ate.1 - de.1) * e),
                CGFloat(de.2 + (ate.2 - de.2) * e))
    }
}

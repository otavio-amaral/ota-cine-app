import SwiftUI
import UIKit

/// Aba Canal (`#/canal`, spec/recursos.md §13): o que está no ar, em quadro grande, e a programação.
struct CanalView: View {
    @EnvironmentObject private var canal: CanalStore
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var playback: PlaybackLauncher
    @Environment(\.metrics) private var metrics
    @Environment(\.scenePhase) private var scenePhase

    /// Só muda quando muda o que está no ar (a barra anda sozinha no palco).
    @State private var sit = CanalSituacao()
    @State private var diaVisto: String?
    @State private var programando = false

    var body: some View {
        Group {
            if programando && canal.grade != nil {
                CanalProgramarView(voltar: { programando = false })
            } else {
                pagina
            }
        }
        .onAppear { olhar() }
        .task { await vigiar() }
        .onChange(of: canal.grade?.versao) { _, _ in olhar() }
        .onChange(of: router.tab) { _, tab in
            if tab == .canal {
                olhar()
                canal.conferir()
            }
        }
        .onChange(of: scenePhase) { _, fase in
            if fase == .active && naTela {
                olhar()
                canal.conferir(idade: 0)
            }
        }
        .onChange(of: casa.souAdmin) { _, admin in
            if !admin { programando = false }
        }
    }

    private var naTela: Bool { router.tab == .canal && router.canalPath.isEmpty }

    private func olhar() {
        let s = canal.situacao()
        if s != sit { sit = s }
    }

    /// Um segundo de cada vez, só com a aba à vista.
    private func vigiar() async {
        if naTela { canal.conferir() }
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            guard naTela, !programando, !canal.aberto, !playback.isPlaying,
                  UIApplication.shared.applicationState == .active else { continue }
            olhar()
            canal.acompanhar()
        }
    }

    // MARK: Página

    @ViewBuilder
    private var pagina: some View {
        if let grade = canal.grade {
            OTAScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if sit.vazia {
                        vazio
                    } else {
                        CanalPalco(sit: sit)
                        programacao(grade)
                    }
                    OTAFooter()
                    Color.clear.frame(height: metrics.contentBottomPadding)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .otaPageFadeIn()
            }
        } else if canal.falhou || casa.temAPI == false {
            OTAScrollView {
                OfflineCard(onRetry: { canal.tentarDeNovo() })
            }
        } else {
            OTAScrollView {
                LoadingSkeleton(kind: .home)
            }
        }
    }

    private var vazio: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Canal OTA")
                .font(.ui(34, .bold))
                .tracking(-1)
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
            Text("O canal começa quando a biblioteca tiver filmes ou séries.")
                .font(.ui(17))
                .foregroundStyle(Color.cinza)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, metrics.pageTopPadding)
    }

    @ViewBuilder
    private func programacao(_ grade: CanalGrade) -> some View {
        let dias = grade.diasVisiveis
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                Text("Programação")
                    .font(.ui(22, .bold))
                    .tracking(-0.48)
                    .foregroundStyle(Color.gelo)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if casa.souAdmin {
                    CanalBotaoPequeno(titulo: "Programar") { programando = true }
                }
            }
            .padding(.horizontal, OTALayout.gutter)
            if let dia = dias.first(where: { $0.dia == diaVisto }) ?? dias.first {
                CanalDias(dias: dias, hoje: grade.hoje, escolhido: dia.dia) { diaVisto = $0 }
                CanalLista(dia: dia, noAr: sit.no?.s, agora: canal.agora())
            }
        }
        .padding(.top, 34)
    }
}

// MARK: - No ar agora

/// O quadro grande do topo (`.cpalco`).
private struct CanalPalco: View {
    let sit: CanalSituacao

    @EnvironmentObject private var canal: CanalStore
    @EnvironmentObject private var playback: PlaybackLauncher
    @Environment(\.metrics) private var metrics

    var body: some View {
        if let x = sit.no ?? sit.prox {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 16) {
                    CanalNoAr(texto: sit.no != nil ? "No ar agora" : "Intervalo")
                    CanalPalcoTitulo(item: x)
                        .id(x.s)
                    if x.ehEpisodio {
                        Text(linhaEpisodio(x))
                            .font(.ui(17, .semibold))
                            .foregroundStyle(CanalCor.gelo84)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    CanalPalcoTempo(sit: sit, item: x)
                    botoes(x)
                }
                gente
            }
            .padding(.horizontal, OTALayout.gutter)
            .padding(.top, 120)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, minHeight: metrics.height * 0.74, alignment: .bottomLeading)
            .background { fundo(x) }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("No ar")
        }
    }

    private func linhaEpisodio(_ x: CanalItem) -> String {
        [x.numero ?? "", x.titulo].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func fundo(_ x: CanalItem) -> some View {
        ZStack {
            Color.breu2
            RemoteImage(url: canal.imagem(x.fundo, 1280), mode: .fill(UnitPoint(x: 0.6, y: 0.2)),
                        curve: Animation.otaEase)
                .id(x.s)
            LinearGradient(stops: [
                .init(color: Color.breu, location: 0.03),
                .init(color: Color(rgba: 11, 9, 10, 0.78), location: 0.42),
                .init(color: Color(rgba: 11, 9, 10, 0.12), location: 0.78),
            ], startPoint: .bottom, endPoint: .top)
        }
        .clipped()
        .accessibilityHidden(true)
    }

    private func botoes(_ x: CanalItem) -> some View {
        HStack(spacing: 12) {
            OTAButton("Entrar agora", kind: .white, width: .infinity) {
                canal.entrar()
            }
            if sit.no != nil {
                CanalBotaoCinza(titulo: "Ver do começo", cresce: true) {
                    playback.play(itemId: x.itemId, start: 0)
                }
            }
        }
    }

    @ViewBuilder
    private var gente: some View {
        let frase = CanalConta.fraseVendo(canal.vendo, eu: canal.eu)
        let seguir = sit.no != nil ? sit.prox : nil
        if !frase.isEmpty || seguir != nil {
            VStack(alignment: .leading, spacing: 18) {
                CanalGente(pessoas: canal.vendo, frase: frase)
                if let p = seguir {
                    HStack(spacing: 14) {
                        CanalQuadro(url: canal.imagem(p.quadro, 320), largura: 128, raio: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("A seguir, " + CanalConta.emBreve(p, hoje: canal.hoje))
                                .font(.ui(14))
                                .monospacedDigit()
                                .foregroundStyle(Color(rgba: 238, 240, 248, 0.72))
                            Text(p.nome)
                                .font(.ui(17, .bold))
                                .foregroundStyle(Color.gelo)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Logo do título, ou o nome quando não há logo.
private struct CanalPalcoTitulo: View {
    let item: CanalItem

    @EnvironmentObject private var canal: CanalStore
    @Environment(\.metrics) private var metrics
    @State private var semLogo = false

    var body: some View {
        if let url = canal.imagem(item.logo, 720), !semLogo {
            RemoteImage(url: url, mode: .fit, curve: Animation.otaEase, onFailure: { semLogo = true })
                .frame(width: min(430, metrics.width * 0.72), height: 96, alignment: .bottomLeading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.nome)
                .accessibilityAddTraits(.isHeader)
        } else {
            Text(item.ehEpisodio ? (item.serie ?? item.nome) : item.titulo)
                .font(.ui(36, .bold))
                .tracking(-1.26)
                .foregroundStyle(Color.gelo)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// A barra andando e "Começou às / Termina às" (ou "Faltam m:ss" no intervalo).
private struct CanalPalcoTempo: View {
    let sit: CanalSituacao
    let item: CanalItem

    @EnvironmentObject private var canal: CanalStore

    var body: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { _ in
            conteudo(canal.agora())
        }
    }

    private func conteudo(_ t: Double) -> some View {
        let noAr = sit.no != nil
        let fracao = noAr ? (t - item.a) / max(1, item.b - item.a) : 0
        return VStack(alignment: .leading, spacing: 8) {
            CanalBarra(fracao: fracao)
            HStack(spacing: 12) {
                Text((noAr ? "Começou" : "Começa") + " às " + CanalConta.hora(item.a))
                Spacer(minLength: 0)
                Text(noAr ? "Termina às " + CanalConta.hora(item.b)
                          : "Faltam " + CanalConta.relogio((item.a - t) / 1000))
            }
            .font(.ui(15))
            .monospacedDigit()
            .foregroundStyle(Color.gelo82)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Programação

/// A lista do dia, por blocos. O que já terminou some.
private struct CanalLista: View {
    let dia: CanalDia
    let noAr: String?
    let agora: Double

    var body: some View {
        let blocos = visiveis
        VStack(alignment: .leading, spacing: 0) {
            if dia.blocos.allSatisfy({ $0.itens.isEmpty }) {
                Text("Nada programado neste dia.")
                    .font(.ui(17))
                    .foregroundStyle(Color.cinza)
                    .padding(.top, 10)
            }
            ForEach(Array(blocos.enumerated()), id: \.offset) { _, bloco in
                Text(bloco.nome)
                    .font(.ui(17, .bold))
                    .foregroundStyle(Color.gelo)
                    .padding(.top, 24)
                    .padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
                ForEach(bloco.itens) { x in
                    CanalLinha(item: x, noAr: x.s == noAr)
                }
            }
        }
        .padding(.horizontal, OTALayout.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var visiveis: [CanalBloco] {
        dia.blocos.compactMap { b in
            let itens = b.itens.filter { $0.b > agora }
            return itens.isEmpty ? nil : CanalBloco(nome: b.nome, itens: itens)
        }
    }
}

private struct CanalLinha: View {
    let item: CanalItem
    let noAr: Bool

    @EnvironmentObject private var canal: CanalStore
    @EnvironmentObject private var router: Router

    var body: some View {
        Button(action: tocar) {
            HStack(spacing: 12) {
                Text(CanalConta.hora(item.a))
                    .font(.ui(15, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(noAr ? Color.gelo : Color.cinza)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: 48, alignment: .leading)
                quadro
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.nome)
                        .font(.ui(15, .semibold))
                        .foregroundStyle(Color.gelo)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if noAr {
                        CanalNoAr(texto: "No ar", tamanho: 13)
                    } else {
                        Text(OTAFormat.runtime(item.dur))
                            .font(.ui(13))
                            .foregroundStyle(Color.cinza)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressTile)
        .accessibilityElement(children: .combine)
        .accessibilityHint(noAr ? "Entrar no canal" : "")
    }

    private var quadro: some View {
        CanalQuadro(url: canal.imagem(item.quadro, 320), largura: 112)
            .overlay {
                if noAr {
                    // Anel gelo com 2 pt de respiro.
                    RoundedRectangle(cornerRadius: 12, style: .circular)
                        .strokeBorder(Color.gelo, lineWidth: 2)
                        .padding(-4)
                }
            }
    }

    private func tocar() {
        if noAr {
            canal.entrar()
        } else if item.ehEpisodio, let serie = OTAText.nonEmpty(item.serieId) {
            router.openSeries(serie)
        } else {
            router.openMovie(item.itemId)
        }
    }
}

// MARK: - Início

/// Bloco "No ar no Canal OTA" da Início (`homeCanal`): inteiro é o botão de entrar.
struct CanalInicioFaixa: View {
    @EnvironmentObject private var canal: CanalStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var playback: PlaybackLauncher
    @Environment(\.scenePhase) private var scenePhase

    @State private var sit = CanalSituacao()

    var body: some View {
        conteudo
            .onAppear { olhar() }
            .task { await vigiar() }
            .onChange(of: canal.grade?.versao) { _, _ in olhar() }
            .onChange(of: scenePhase) { _, fase in
                if fase == .active && naTela {
                    olhar()
                    canal.conferir(idade: 0)
                }
            }
    }

    private var naTela: Bool { router.tab == .inicio && router.homePath.isEmpty }

    private func olhar() {
        let s = canal.situacao()
        if s != sit { sit = s }
    }

    private func vigiar() async {
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            guard naTela, !canal.aberto, !playback.isPlaying,
                  UIApplication.shared.applicationState == .active else { continue }
            olhar()
            canal.acompanhar()
        }
    }

    @ViewBuilder
    private var conteudo: some View {
        if canal.grade == nil {
            if canal.disponivel && !canal.falhou && !DemoMode.isActive {
                // Ainda lendo: guarda o lugar.
                RoundedRectangle(cornerRadius: 18, style: .circular)
                    .fill(Color.breu3)
                    .frame(height: 148)
                    .padding(.horizontal, OTALayout.gutter)
                    .padding(.top, 40)
                    .accessibilityHidden(true)
            } else {
                Color.clear.frame(height: 0)
            }
        } else if let x = sit.no ?? sit.prox {
            Button { canal.entrar() } label: { CanalFaixaDesenho(sit: sit, item: x) }
                .buttonStyle(.pressTile)
                .padding(.horizontal, OTALayout.gutter)
                .padding(.top, 40)
                .accessibilityHint("Entrar no canal")
        } else {
            Color.clear.frame(height: 0)
        }
    }
}

private struct CanalFaixaDesenho: View {
    let sit: CanalSituacao
    let item: CanalItem

    @EnvironmentObject private var canal: CanalStore

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                CanalNoAr(texto: sit.no != nil ? "No ar no Canal OTA" : "Já já no Canal OTA")
                Text(item.nome)
                    .font(.ui(21, .bold))
                    .tracking(-0.42)
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(linha)
                    .font(.ui(15))
                    .monospacedDigit()
                    .foregroundStyle(Color.gelo82)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 12) {
                CanalGente(pessoas: canal.vendo, frase: CanalConta.fraseVendo(canal.vendo, eu: canal.eu))
                Spacer(minLength: 0)
                CanalPilulaTexto(titulo: "Entrar", branco: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, minHeight: 148, alignment: .leading)
        .background { fundo }
        .overlay(alignment: .bottom) { barra }
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .circular))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .circular))
        .accessibilityElement(children: .combine)
    }

    private var linha: String {
        guard sit.no != nil else { return "Começa às " + CanalConta.hora(item.a) }
        let desde = "Desde " + CanalConta.hora(item.a)
        guard let p = sit.prox else { return desde }
        return desde + " · a seguir, " + p.nome
    }

    private var fundo: some View {
        ZStack {
            Color.breu3
            RemoteImage(url: canal.imagem(item.fundo, 1280), mode: .fill(UnitPoint(x: 0.5, y: 0.28)))
                .id(item.s)
            LinearGradient(stops: [
                .init(color: Color(rgba: 11, 9, 10, 0.94), location: 0.18),
                .init(color: Color(rgba: 11, 9, 10, 0.3), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        }
        .accessibilityHidden(true)
    }

    private var barra: some View {
        TimelineView(.periodic(from: Date(), by: 1)) { _ in
            CanalBarra(fracao: sit.no != nil ? (canal.agora() - item.a) / max(1, item.b - item.a) : 0, reta: true)
        }
        .frame(height: 4)
    }
}

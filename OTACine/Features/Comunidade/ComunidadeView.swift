import SwiftUI
import UIKit

// Tela "Comunidade" (spec/recursos.md §11.4): título com o sino de avisos, a fileira de avatares
// (eu primeiro, "Você") e as abas "Atividade" (o feed) e "Listas". Também a tela de avisos.

struct ComunidadeView: View {
    enum Aba: Hashable {
        case atividade
        case listas
    }

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics

    @State private var aba: Aba = .atividade

    init() {}

    var body: some View {
        let store = comunidade
        OTAScrollView {
            VStack(alignment: .leading, spacing: 0) {
                cabecalho
                    .padding(.top, metrics.pageTopPadding)
                avatares
                    .padding(.top, 18)
                ComunidadeAbas(valores: [Aba.atividade, Aba.listas],
                               titulo: { $0 == .atividade ? ComunidadeTexto.atividade : ComunidadeTexto.listas },
                               selecao: $aba)
                    .padding(.top, 22)
                    .padding(.bottom, 6)

                switch aba {
                case .atividade:
                    atividade
                case .listas:
                    listas
                }

                Color.clear.frame(height: metrics.contentBottomPadding + 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .otaPageFadeIn()
        }
        // Puxar para atualizar (a ação é @Sendable: usa a loja capturada, com await).
        .refreshable {
            await store.carregarFeed()
            await store.carregarListas()
        }
        .task {
            if comunidade.demoAbaListas { aba = .listas }
            await comunidade.carregarFeed()
        }
        .onChange(of: aba) { _, nova in
            if nova == .listas {
                Task { await store.carregarListas() }
            }
        }
    }

    // MARK: Cabeçalho

    private var cabecalho: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(ComunidadeTexto.titulo)
                .font(.ui(33.6, .heavy))
                .tracking(-0.84)
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            ComunidadeSinoBotao()
        }
        .padding(.horizontal, OTALayout.gutter)
    }

    // MARK: Avatares

    @ViewBuilder
    private var avatares: some View {
        let pessoas = comunidade.pessoas
        if !pessoas.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(pessoas) { p in
                        let eu = comunidade.ehEu(p.id)
                        let nome = eu ? ComunidadeTexto.voce : ComunidadeTexto.nome(p.pessoa)
                        Button {
                            router.push(.pessoa(uid: p.id))
                        } label: {
                            VStack(spacing: 7) {
                                ComunidadeAvatar(pessoa: p.pessoa, size: 60)
                                    .overlay(
                                        Circle().strokeBorder(eu ? Color.vermelho : Color.clear, lineWidth: 2)
                                            .padding(-3)
                                    )
                                Text(nome)
                                    .font(.ui(13, .semibold))
                                    .foregroundStyle(Color.gelo)
                                    .lineLimit(1)
                            }
                            .frame(width: 70)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressRound)
                        .accessibilityLabel(nome)
                        .accessibilityValue(ComunidadeTexto.filmes(p.vistos))
                    }
                }
                .padding(.horizontal, OTALayout.gutter)
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: Atividade

    @ViewBuilder
    private var atividade: some View {
        let feed = comunidade.feed
        if feed.isEmpty {
            switch comunidade.feedCarga {
            case .falhou:
                ComunidadeErro {
                    Task { await comunidade.carregarFeed() }
                }
            case .pronto, .sumiu:
                ScreensNoResults(title: ComunidadeTexto.feedVazio, message: ComunidadeTexto.feedVazioTexto,
                                 topPadding: 32)
            case .nada, .carregando:
                ComunidadeCarregando()
                    .padding(.top, 24)
            }
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(feed.enumerated()), id: \.element.id) { i, item in
                    ComunidadeFeedLinha(item: item)
                        .onAppear {
                            if i >= feed.count - 5 {
                                Task { await comunidade.carregarMaisFeed() }
                            }
                        }
                }
                if comunidade.feedCarregandoMais {
                    ComunidadeCarregando()
                }
            }
            .padding(.horizontal, OTALayout.gutter)
        }
    }

    // MARK: Listas

    private var listas: some View {
        VStack(alignment: .leading, spacing: 0) {
            ComunidadeNovaListaBotao()
                .padding(.horizontal, OTALayout.gutter)
                .padding(.top, 10)
            gradeListas
        }
    }

    @ViewBuilder
    private var gradeListas: some View {
        let listas = comunidade.listas
        if listas.isEmpty {
            switch comunidade.listasCarga {
            case .falhou:
                ComunidadeErro {
                    Task { await comunidade.carregarListas() }
                }
            case .pronto, .sumiu:
                ScreensNoResults(title: ComunidadeTexto.listasVazio, topPadding: 32)
            case .nada, .carregando:
                ComunidadeCarregando()
                    .padding(.top, 24)
            }
        } else {
            ComunidadeGradeListas(listas: listas, mostraDono: true)
                .padding(.top, 14)
        }
    }
}

/// Grade de cartões de lista (2 colunas no iPhone).
struct ComunidadeGradeListas: View {
    let listas: [ComunidadeLista]
    var mostraDono = true

    @Environment(\.metrics) private var metrics

    var body: some View {
        let colunas = metrics.width >= 600 ? 3 : 2
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: colunas),
                  alignment: .leading, spacing: 12) {
            ForEach(listas) { l in
                ComunidadeListaCartao(lista: l, mostraDono: mostraDono)
            }
        }
        .padding(.horizontal, OTALayout.gutter)
    }
}

// MARK: - Sino de avisos

/// Sino com o número de avisos não lidos. Tocar → Avisos.
struct ComunidadeSinoBotao: View {
    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    var body: some View {
        let n = comunidade.naoLidos
        Button {
            router.push(.avisos)
        } label: {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    Circle().fill(Color.otaFill)
                    ComunidadeIcone(forma: .sino, size: 21)
                        .foregroundStyle(Color.gelo)
                }
                .frame(width: 42, height: 42)
                if n > 0 {
                    Text(n > 99 ? "99+" : "\(n)")
                        .font(.ui(11, .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.gelo)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 19, minHeight: 19)
                        .background(Capsule().fill(Color.vermelho))
                        .overlay(Capsule().strokeBorder(Color.breu, lineWidth: 2))
                        .offset(x: 4, y: -3)
                }
            }
            .frame(width: 48, height: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressCirc)
        .accessibilityLabel(ComunidadeTexto.avisos)
        .accessibilityValue(n > 0 ? "\(n)" : "")
    }
}

// MARK: - Avisos

/// "**Vi** curtiu sua resenha de *Duna*", "**Ota** comentou na sua lista *Terror de domingo*: “boa!”",
/// "**Vi** respondeu na resenha de *Duna*". Abrir a tela marca como lidos.
struct ComunidadeAvisosView: View {
    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics

    /// Quantos estavam sem ler ao abrir (os primeiros ganham o ponto vermelho).
    @State private var novos: Int?

    init() {}

    var body: some View {
        let store = comunidade
        OTAScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreensPageHeader(title: ComunidadeTexto.avisos, subtitle: nil)
                    .padding(.top, metrics.pageTopPadding)

                let avisos = comunidade.avisos
                if avisos.isEmpty {
                    switch comunidade.avisosCarga {
                    case .falhou:
                        ComunidadeErro {
                            Task { await comunidade.carregarAvisos() }
                        }
                    case .pronto, .sumiu:
                        ScreensNoResults(title: ComunidadeTexto.nenhumAviso, topPadding: 24)
                    case .nada, .carregando:
                        ComunidadeCarregando()
                    }
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(avisos.enumerated()), id: \.element.id) { i, a in
                            ComunidadeAvisoLinha(aviso: a, novo: i < (novos ?? 0))
                            Rectangle().fill(Color.linha).frame(height: 1)
                        }
                    }
                    .padding(.horizontal, OTALayout.gutter)
                }

                Color.clear.frame(height: metrics.contentBottomPadding + 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .otaPageFadeIn()
        }
        .refreshable {
            await store.carregarAvisos()
        }
        .task {
            if novos == nil { novos = comunidade.naoLidos }
            await comunidade.carregarAvisos()
            if (novos ?? 0) < comunidade.naoLidos { novos = comunidade.naoLidos }
            await comunidade.marcarAvisosLidos()
        }
    }
}

/// Uma linha de aviso: avatar, a frase, o trecho e o tempo. Tocar → a resenha ou a lista.
struct ComunidadeAvisoLinha: View {
    let aviso: ComunidadeAviso
    let novo: Bool

    @EnvironmentObject private var router: Router

    var body: some View {
        let quando = ComunidadeData.relativo(aviso.data)
        let frase = ComunidadeAvisoLinha.frase(aviso)
        Button {
            abrir()
        } label: {
            HStack(alignment: .top, spacing: 12) {
                ComunidadeAvatar(pessoa: aviso.de, size: 38)
                VStack(alignment: .leading, spacing: 4) {
                    frase
                        .font(.ui(15))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(quando)
                        .font(.ui(13))
                        .foregroundStyle(Color.cinza)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if novo {
                    Circle()
                        .fill(Color.vermelho)
                        .frame(width: 9, height: 9)
                        .padding(.top, 6)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressTile)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ComunidadeAvisoLinha.rotulo(aviso) + ", " + quando)
        .accessibilityAddTraits(.isButton)
    }

    private func abrir() {
        if let p = ComunidadeAlvo.partesResenha(aviso.alvo) {
            router.push(.resenha(chave: p.chave, uid: p.uid))
        } else if let id = ComunidadeAlvo.idLista(aviso.alvo) {
            router.push(.lista(id: id))
        }
    }

    /// As partes da frase: nome, o meio, o título (itálico) e o fim.
    private static func partes(_ a: ComunidadeAviso) -> (nome: String, meio: String, titulo: String?, fim: String?) {
        let nome = ComunidadeTexto.nome(a.de)
        let lista = a.alvo.hasPrefix("l:")
        let trecho = a.trecho.map { ": " + CasaTexto.frase($0) }
        switch a.tipo {
        case .curtiu:
            if lista { return (nome, a.titulo == nil ? " curtiu sua lista" : " curtiu sua lista ", a.titulo, nil) }
            return (nome, a.titulo == nil ? " curtiu sua resenha" : " curtiu sua resenha de ", a.titulo, nil)
        case .comentou:
            if lista { return (nome, a.titulo == nil ? " comentou na sua lista" : " comentou na sua lista ", a.titulo, trecho) }
            return (nome, a.titulo == nil ? " comentou na sua resenha" : " comentou na sua resenha de ", a.titulo, trecho)
        case .respondeu:
            if lista { return (nome, a.titulo == nil ? " respondeu na lista" : " respondeu na lista ", a.titulo, nil) }
            return (nome, a.titulo == nil ? " respondeu na resenha" : " respondeu na resenha de ", a.titulo, nil)
        }
    }

    static func frase(_ a: ComunidadeAviso) -> Text {
        let p = partes(a)
        var t = Text(p.nome).fontWeight(.bold).foregroundColor(Color.gelo)
            + Text(p.meio).foregroundColor(Color.gelo82)
        if let titulo = p.titulo {
            t = t + Text(OTAText.nobrName(titulo)).italic().foregroundColor(Color.gelo)
        }
        if let fim = p.fim {
            t = t + Text(fim).foregroundColor(Color.gelo82)
        }
        return t
    }

    static func rotulo(_ a: ComunidadeAviso) -> String {
        let p = partes(a)
        return p.nome + p.meio + (p.titulo ?? "") + (p.fim ?? "")
    }
}

// MARK: - Entrada na barra do topo

/// Botão com o ícone de pessoas ao lado do avatar (Início), com o ponto vermelho quando há
/// avisos não lidos. Tocar → Comunidade.
struct ComunidadeTopoBotao: View {
    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init() {}

    var body: some View {
        let n = comunidade.naoLidos
        Button {
            router.push(.comunidade)
        } label: {
            ZStack(alignment: .topTrailing) {
                ZStack {
                    if reduceTransparency {
                        Circle().fill(Color(rgba: 38, 29, 32, 0.92))
                    } else {
                        BackdropBlur(radius: 16).clipShape(Circle())
                        Circle().fill(Color(rgba: 38, 29, 32, 0.55))
                    }
                    OTAIcon(.people, size: 22)
                        .foregroundStyle(Color.gelo)
                }
                .frame(width: 40, height: 40)
                if n > 0 {
                    Circle()
                        .fill(Color.vermelho)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(Color.breu, lineWidth: 2))
                        .offset(x: 1, y: -1)
                }
            }
            .frame(width: 40, height: 40)
            .contentShape(Circle())
        }
        .buttonStyle(.pressCirc)
        .accessibilityLabel(ComunidadeTexto.titulo)
        .accessibilityValue(n > 0 ? ComunidadeTexto.avisosNaoLidos(n) : "")
    }
}

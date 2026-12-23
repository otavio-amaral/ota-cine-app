import SwiftUI
import UIKit

// Tela "Comunidade" (spec/recursos.md §11.3 e §11.4), a raiz da aba: título com o sino de avisos,
// as pessoas ("Você" primeiro, "N no ano"), "Assistindo agora", "Em alta na casa", "Vistos na
// casa" e as abas "Atividade" (resenhas e listas) e "Listas". Também a tela de avisos.

struct ComunidadeView: View {
    enum Aba: Hashable {
        case atividade
        case listas
    }

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics
    @Environment(\.scenePhase) private var scenePhase

    @State private var aba: Aba = .atividade

    init() {}

    /// Todas as abas ficam vivas: só lê e só atualiza com esta à vista e o app na frente.
    private var aVista: Bool {
        router.tab == .comunidade && router.comunidadePath.isEmpty && scenePhase == .active
    }

    var body: some View {
        let store = comunidade
        OTAScrollView {
            VStack(alignment: .leading, spacing: 0) {
                cabecalho
                    .padding(.top, metrics.pageTopPadding)
                pessoas
                    .padding(.top, 22)
                if aba == .atividade {
                    ComunidadeDestaques(largura: metrics.width)
                }
                abas
                    .padding(.top, 28)
                    .padding(.bottom, 16)

                switch aba {
                case .atividade:
                    ComunidadeConversa(largura: metrics.width)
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
            await store.carregarVivos()
            await store.carregarListas()
        }
        .task(id: aVista) {
            guard aVista else { return }
            if comunidade.demoAbaListas { aba = .listas }
            await comunidade.abriuComunidade()
        }
        .task(id: aVista) {
            // "Assistindo agora", de 15 em 15 s (nas capturas não há relógio).
            guard aVista, !DemoMode.isActive else { return }
            while !Task.isCancelled {
                await store.carregarVivos()
                try? await Task.sleep(nanoseconds: 15_000_000_000)
            }
        }
        .onChange(of: aba) { _, nova in
            if nova == .listas {
                Task { await store.carregarListas() }
            }
        }
        .onChange(of: comunidade.oculta) { _, fora in
            // 403 `oculta` no meio: a aba some da barra e a tela volta ao Início.
            if fora && router.tab == .comunidade { router.goHome() }
        }
    }

    // MARK: Cabeçalho

    private var cabecalho: some View {
        let resumo = ComunidadeTexto.resumoCasa(comunidade.pessoas, ano: ComunidadeData.anoAtual())
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(ComunidadeTexto.titulo)
                    .font(.ui(34, .bold))
                    .tracking(-1.19)
                    .foregroundStyle(Color.gelo)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityAddTraits(.isHeader)
                if !resumo.isEmpty {
                    Text(resumo)
                        .font(.ui(16, .medium))
                        .foregroundStyle(Color.cinza)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            Spacer(minLength: 0)
            ComunidadeSinoBotao()
        }
        .padding(.horizontal, OTALayout.gutter)
    }

    // MARK: Pessoas

    @ViewBuilder
    private var pessoas: some View {
        let lista = comunidade.pessoas
        if !lista.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 22) {
                    ForEach(lista) { p in
                        ComunidadePessoaBotao(pessoa: p, primeira: p.id == lista.first?.id)
                    }
                }
                .padding(.horizontal, OTALayout.gutter)
                .padding(.vertical, 4)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(ComunidadeTexto.pessoasDaCasa)
        }
    }

    // MARK: Abas

    private var abas: some View {
        ComunidadeAbas(valores: [Aba.atividade, Aba.listas],
                       titulo: { $0 == .atividade ? ComunidadeTexto.atividade : ComunidadeTexto.listas },
                       selecao: $aba)
            .overlay(alignment: .trailing) {
                if aba == .listas {
                    ComunidadeNovaListaBotao()
                        .padding(.trailing, OTALayout.gutter)
                        .padding(.bottom, 6)
                }
            }
    }

    // MARK: Listas

    @ViewBuilder
    private var listas: some View {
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
        }
    }
}

/// Uma pessoa da fileira: avatar (o primeiro com o anel vermelho), "Você" ou o nome e "N no ano".
struct ComunidadePessoaBotao: View {
    let pessoa: ComunidadePessoaResumo
    let primeira: Bool

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    var body: some View {
        let nome = comunidade.ehEu(pessoa.id) ? ComunidadeTexto.voce : ComunidadeTexto.nome(pessoa.pessoa)
        Button {
            router.push(.pessoa(uid: pessoa.id))
        } label: {
            VStack(spacing: 0) {
                ComunidadeAvatar(pessoa: pessoa.pessoa, size: 64)
                    .overlay(
                        Circle()
                            .strokeBorder(primeira ? Color.vermelho : Color.clear, lineWidth: 2)
                            .padding(-4)
                    )
                Text(nome)
                    .font(.ui(13, .semibold))
                    .foregroundStyle(Color.gelo)
                    .lineLimit(1)
                    .padding(.top, 9)
                Text(ComunidadeTexto.noAno(pessoa.noAno))
                    .font(.ui(12))
                    .monospacedDigit()
                    .foregroundStyle(Color.cinza)
                    .lineLimit(1)
                    .padding(.top, 2)
            }
            .frame(width: 72)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressRound)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nome + ", " + ComunidadeTexto.noAno(pessoa.noAno))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Fileiras do alto

/// "Assistindo agora", "Em alta na casa" (com 3 ou mais) e "Vistos na casa".
struct ComunidadeDestaques: View {
    let largura: CGFloat

    @EnvironmentObject private var comunidade: ComunidadeStore

    var body: some View {
        let vivos = comunidade.vivos
        let alta = ComunidadeAlta.montar(comunidade.feed)
        let vistos = Array(comunidade.feed.filter { !$0.ehConversa }.prefix(40))
        VStack(alignment: .leading, spacing: 0) {
            if !vivos.isEmpty {
                ComunidadeFileira(titulo: ComunidadeTexto.assistindoAgora, espaco: 18) {
                    ForEach(vivos) { v in
                        ComunidadeVivoCartao(vivo: v, largura: (largura * 0.82).rounded())
                    }
                }
                .padding(.top, 28)
            }
            if alta.count >= 3 {
                ComunidadeFileira(titulo: ComunidadeTexto.emAlta, espaco: 12) {
                    ForEach(alta) { a in
                        ComunidadeAltaCartao(alta: a)
                    }
                }
                .padding(.top, 28)
            }
            if !vistos.isEmpty {
                ComunidadeFileira(titulo: ComunidadeTexto.vistosNaCasa, espaco: 12) {
                    ForEach(vistos) { x in
                        ComunidadeVistoCartao(item: x)
                    }
                }
                .padding(.top, 28)
            }
        }
    }
}

// MARK: - A conversa

/// Resenhas com texto e listas, da mais nova para a mais velha.
struct ComunidadeConversa: View {
    let largura: CGFloat

    @EnvironmentObject private var comunidade: ComunidadeStore

    var body: some View {
        if comunidade.feed.isEmpty {
            semFeed
        } else {
            let conversa = comunidade.feed.filter { $0.ehConversa }
            LazyVStack(alignment: .leading, spacing: 14) {
                if conversa.isEmpty {
                    vazia
                } else {
                    ForEach(conversa) { x in
                        cartao(x)
                    }
                }
                if comunidade.feedMais {
                    // A cada página o Id muda: a marca aparece de novo e pede a seguinte.
                    ComunidadeCarregando()
                        .id("mais-\(comunidade.feed.count)")
                        .onAppear {
                            Task { await comunidade.carregarMaisFeed() }
                        }
                }
            }
            .padding(.horizontal, OTALayout.gutter)
        }
    }

    @ViewBuilder
    private func cartao(_ x: ComunidadeFeedItem) -> some View {
        if x.tipo == .lista {
            if let l = x.lista {
                ComunidadeListaGrande(lista: l, data: x.data)
            }
        } else {
            ComunidadeResenhaGrande(item: x, largura: max(200, largura - OTALayout.gutter * 2))
        }
    }

    private var vazia: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(ComunidadeTexto.conversaVazia)
                .font(.ui(20, .bold))
                .tracking(-0.4)
                .foregroundStyle(Color.gelo)
            Text(ComunidadeTexto.conversaVaziaTexto)
                .font(.ui(16))
                .foregroundStyle(Color.cinza)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .circular).fill(Color.breu2))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var semFeed: some View {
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
        .accessibilityValue(n > 0 ? ComunidadeTexto.novos(n) : "")
    }
}

// MARK: - Avisos

/// "**Vi** curtiu sua resenha de *Duna*", "**Ota** comentou na sua lista *Terror de domingo*: “boa!”",
/// "**Vi** respondeu na resenha de *Duna*", "**Vi** chamou você para dublar *Duna*". Abrir a tela
/// marca como lidos.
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
                ScreensPageHeader(title: ComunidadeTexto.avisos,
                                  subtitle: (novos ?? 0) > 0 ? ComunidadeTexto.novos(novos ?? 0) : nil)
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
                            if i > 0 {
                                Rectangle().fill(Color.linha).frame(height: 1)
                            }
                            ComunidadeAvisoLinha(aviso: a, novo: i < (novos ?? 0))
                        }
                    }
                    .padding(.horizontal, 8)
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

/// Uma linha de aviso: avatar, a frase, o trecho e o tempo. Os novos têm o véu vermelho, a risca
/// à esquerda e o ponto. Tocar → a resenha, a lista ou a cena da Dublagem da casa.
struct ComunidadeAvisoLinha: View {
    let aviso: ComunidadeAviso
    let novo: Bool

    @EnvironmentObject private var router: Router

    var body: some View {
        let quando = ComunidadeData.relativo(aviso.data)
        let rotulo = ComunidadeAvisoLinha.rotulo(aviso) + ", " + quando + (novo ? ", novo" : "")
        Button {
            abrir()
        } label: {
            conteudo(quando)
                .padding(.vertical, 14)
                .padding(.horizontal, 12)
                .background { fundo }
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressTile)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rotulo)
        .accessibilityAddTraits(.isButton)
    }

    private func conteudo(_ quando: String) -> some View {
        HStack(alignment: .center, spacing: 14) {
            ComunidadeAvatar(pessoa: aviso.de, size: 40)
            VStack(alignment: .leading, spacing: 3) {
                ComunidadeAvisoLinha.frase(aviso)
                    .font(.ui(15))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(quando)
                    .font(.ui(12, .medium))
                    .foregroundStyle(Color.cinza)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if novo {
                Circle()
                    .fill(Color.vermelho)
                    .frame(width: 9, height: 9)
            }
        }
    }

    @ViewBuilder
    private var fundo: some View {
        if novo {
            ZStack(alignment: .leading) {
                LinearGradient(stops: [
                    Gradient.Stop(color: Color(rgba: 224, 18, 28, 0.16), location: 0),
                    Gradient.Stop(color: Color(rgba: 224, 18, 28, 0), location: 0.7),
                ], startPoint: .leading, endPoint: .trailing)
                Rectangle().fill(Color.vermelho).frame(width: 3)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .circular))
        }
    }

    private func abrir() {
        if let p = ComunidadeAlvo.partesResenha(aviso.alvo) {
            router.push(.resenha(chave: p.chave, uid: p.uid))
        } else if let id = ComunidadeAlvo.idLista(aviso.alvo) {
            router.push(.lista(id: id))
        } else if let id = ComunidadeAlvo.idDublagem(aviso.alvo) {
            router.push(.dublagem(id: id, tela: .cena))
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
        case .dublar:
            return (nome, " chamou você para dublar ", a.titulo, nil)
        case .dublou:
            return (nome, " gravou a última voz de ", a.titulo, nil)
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

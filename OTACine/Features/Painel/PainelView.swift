import SwiftUI

// Tela do painel do admin (`#/painel`, spec/recursos.md §12), igual ao site no celular:
// "Assistindo agora", "Com o site aberto", pedidos esperando, "Últimas sessões",
// "Últimos 7 dias" e "Servidor". Lê a cada 5 s só com a tela à vista.

/// Painel do admin (`#/painel`).
struct PainelView: View {
    @EnvironmentObject private var painel: PainelStore
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.pageTab) private var pageTab

    /// Já foi conferido como admin: uma queda da casa não fecha a tela.
    @State private var foiAdmin = false

    init() {}

    private var permitido: Bool {
        casa.souAdmin || painel.demoLigada || (foiAdmin && casa.temAPI != true)
    }

    private var aVista: Bool {
        permitido && scenePhase == .active && router.tab == pageTab && router.currentRoute == .painel
    }

    /// A casa respondeu e a conta não é de administrador.
    private var barrado: Bool { painel.fechado || (casa.temAPI == true && !permitido) }

    var body: some View {
        let store = painel
        Group {
            if permitido {
                pagina
            } else {
                Color.breu
            }
        }
        .onAppear {
            painel.abriu()
            if casa.souAdmin { foiAdmin = true }
            if painel.demoLigada { painel.montarDemo(filmes: library.movies, series: library.series) }
        }
        .onChange(of: casa.souAdmin) { _, admin in
            if admin { foiAdmin = true }
        }
        .task(id: barrado) {
            if barrado && router.currentRoute == .painel { router.goHome() }
        }
        .task(id: aVista) {
            guard aVista else { return }
            await store.acompanharAgora()
        }
        .task(id: aVista) {
            guard aVista else { return }
            await store.acompanharResumo()
        }
    }

    private var subtitulo: String? {
        guard let agora = painel.agora else { return nil }
        return painel.falhou ? PainelTexto.semContato : PainelTexto.resumo(agora)
    }

    private var pagina: some View {
        let store = painel
        return OTAScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreensPageHeader(title: PainelTexto.titulo, subtitle: subtitulo)
                    .padding(.top, metrics.pageTopPadding)
                PainelSecaoAgora(aVista: aVista)
                    .padding(.horizontal, OTALayout.gutter)
                PainelSecaoResumo()
                    .padding(.horizontal, OTALayout.gutter)
                    .padding(.top, 40)
                Color.clear.frame(height: metrics.contentBottomPadding + 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .otaPageFadeIn()
        }
        .refreshable {
            await store.lerAgora()
            await store.lerResumo()
        }
    }
}

// MARK: - Assistindo agora

private struct PainelSecaoAgora: View {
    let aVista: Bool

    @EnvironmentObject private var painel: PainelStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                PainelPulso(ligado: painel.agora != nil && !painel.falhou && aVista)
                ComunidadeSecao(titulo: PainelTexto.assistindoAgora)
            }
            if let agora = painel.agora {
                if agora.assistindo.isEmpty {
                    PainelVazio(texto: PainelTexto.ninguem)
                } else {
                    ForEach(agora.assistindo) { s in
                        PainelVivoCartao(sessao: s, aVista: aVista)
                    }
                }
                if !agora.online.isEmpty {
                    PainelOnlineLista(lista: agora.online)
                        .padding(.top, 8)
                }
            } else {
                PainelVazio(texto: painel.falhou ? PainelTexto.naoRespondeu : PainelTexto.procurando)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Texto cinza no lugar de uma lista vazia.
private struct PainelVazio: View {
    let texto: String

    var body: some View {
        Text(texto)
            .font(.ui(16, .medium))
            .foregroundStyle(Color.cinza)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 4)
    }
}

/// O ponto vermelho que pulsa enquanto o painel está recebendo notícias (cinza quando não).
private struct PainelPulso: View {
    let ligado: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle()
            .fill(ligado ? Color.vermelho : Color.cinza)
            .frame(width: 8, height: 8)
            .background {
                if ligado && !reduceMotion && !DemoMode.isActive {
                    PainelOnda()
                }
            }
            .accessibilityHidden(true)
    }
}

private struct PainelOnda: View {
    @State private var aberta = false

    var body: some View {
        Circle()
            .fill(Color.vermelho.opacity(aberta ? 0 : 0.55))
            .scaleEffect(aberta ? 3.2 : 1)
            .onAppear {
                withAnimation(.easeOut(duration: 2).repeatForever(autoreverses: false)) { aberta = true }
            }
    }
}

/// Quem está vendo, o quê, onde parou, em que aparelho e com que qualidade.
private struct PainelVivoCartao: View {
    let sessao: PainelVivo
    let aVista: Bool

    @EnvironmentObject private var router: Router

    var body: some View {
        let forma = RoundedRectangle(cornerRadius: 18, style: .circular)
        HStack(alignment: .top, spacing: 14) {
            ComunidadePoster(itemId: sessao.titulo.idDoPoster, chave: nil, titulo: sessao.titulo.nome,
                             largura: 78, raio: 10)
            VStack(alignment: .leading, spacing: 0) {
                quem
                titulo
                    .padding(.top, 10)
                PainelTempo(sessao: sessao, aVista: aVista)
                    .padding(.top, 14)
                meta
                    .padding(.top, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(13)
        .background {
            forma.fill(LinearGradient(colors: [Color(rgba: 48, 34, 38, 0.62), Color(rgba: 25, 19, 21, 0.62)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay(forma.strokeBorder(Color.linha, lineWidth: 1))
    }

    private var quem: some View {
        let nome = ComunidadeTexto.nome(sessao.de)
        return HStack(spacing: 10) {
            Button {
                router.push(.pessoa(uid: sessao.de.id))
            } label: {
                HStack(spacing: 9) {
                    ComunidadeAvatar(pessoa: sessao.de, size: 30)
                    Text(nome)
                        .font(.ui(15, .bold))
                        .foregroundStyle(Color.gelo)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressLink)
            .accessibilityLabel(nome)
            Spacer(minLength: 0)
            Text(PainelTexto.estado(sessao))
                .font(.ui(12, .medium))
                .foregroundStyle(sessao.parado ? Color.cinza : Color(hex: 0xFF5A62))
                .lineLimit(1)
        }
    }

    private var titulo: some View {
        let sub = sessao.titulo.sub
        return Button {
            if let rota = sessao.titulo.rota { router.push(rota) }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(OTAText.nobrName(sessao.titulo.nome))
                    .font(.ui(19, .bold))
                    .tracking(-0.19)
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !sub.isEmpty {
                    Text(sub)
                        .font(.ui(14, .medium))
                        .foregroundStyle(Color.cinza)
                        .multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressLink)
        .disabled(sessao.titulo.rota == nil)
    }

    private var meta: some View {
        let lugar = PainelTexto.lugar(sessao.aparelho, sessao.rede)
        return VStack(alignment: .leading, spacing: 2) {
            if sessao.canal {
                Text(PainelTexto.noCanal)
            }
            if !lugar.isEmpty {
                Text(lugar)
            }
            Text(PainelTexto.video(sessao.video))
                .foregroundStyle(sessao.video.convertendo ? Color(hex: 0xF2B65A) : Color.cinza)
        }
        .font(.ui(13))
        .foregroundStyle(Color.cinza)
    }
}

/// A barra e "25:10 de 45:00 … termina às 22:41", que andam de segundo em segundo.
private struct PainelTempo: View {
    let sessao: PainelVivo
    let aVista: Bool

    @EnvironmentObject private var painel: PainelStore

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !aVista || sessao.parado || DemoMode.isActive)) { t in
            // Nunca antes da leitura (a linha do tempo parada guarda uma hora velha).
            linha(agora: DemoMode.isActive ? painel.lidoEm : max(t.date, painel.lidoEm))
        }
    }

    private func linha(agora: Date) -> some View {
        let pos = sessao.posicao(lidoEm: painel.lidoEm, agora: agora)
        let falta = PainelTexto.falta(sessao, pos: pos, agora: agora)
        return VStack(alignment: .leading, spacing: 7) {
            PainelBarra(fracao: sessao.dur.map { pos / $0 } ?? 0,
                        cor: sessao.parado ? Color.gelo.opacity(0.55) : Color.vermelho, altura: 4)
            HStack(spacing: 12) {
                Text(PainelTexto.posicao(pos, dur: sessao.dur))
                Spacer(minLength: 0)
                if !falta.isEmpty {
                    Text(falta)
                }
            }
            .font(.ui(12, .medium))
            .monospacedDigit()
            .foregroundStyle(Color.gelo82)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Barra fina de 0 a 1.
private struct PainelBarra: View {
    let fracao: Double
    var cor: Color = .vermelho
    var fundo: Color = .otaFill2
    var altura: CGFloat = 4

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(fundo)
                Capsule().fill(cor)
                    .frame(width: g.size.width * CGFloat(min(1, max(0, fracao))))
            }
        }
        .frame(height: altura)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// "Com o site aberto": quem está por aqui sem assistir nada.
private struct PainelOnlineLista: View {
    let lista: [PainelOnline]

    @EnvironmentObject private var router: Router

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ComunidadeSecao(titulo: PainelTexto.siteAberto)
            FlowLayout(spacing: 26, lineSpacing: 10) {
                ForEach(lista) { o in
                    pessoa(o)
                }
            }
        }
    }

    private func pessoa(_ o: PainelOnline) -> some View {
        let lugar = PainelTexto.lugar(o.aparelho, o.rede)
        return Button {
            router.push(.pessoa(uid: o.de.id))
        } label: {
            HStack(spacing: 10) {
                ComunidadeAvatar(pessoa: o.de, size: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ComunidadeTexto.nome(o.de))
                        .font(.ui(15, .bold))
                        .foregroundStyle(Color.gelo)
                    if !lugar.isEmpty {
                        Text(lugar)
                            .font(.ui(13))
                            .foregroundStyle(Color.cinza)
                    }
                }
                .lineLimit(1)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressLink)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Resumo

private struct PainelSecaoResumo: View {
    @EnvironmentObject private var painel: PainelStore

    var body: some View {
        if let r = painel.resumo {
            VStack(alignment: .leading, spacing: 36) {
                VStack(alignment: .leading, spacing: 26) {
                    if r.pedidos > 0 {
                        PainelPedidosBotao(n: r.pedidos)
                    }
                    PainelRecentes(lista: r.recentes)
                }
                PainelSemana(resumo: r)
                PainelServidorBloco(servidor: r.servidor)
            }
        } else if painel.resumoFalhou {
            PainelVazio(texto: PainelTexto.semHistorico)
        } else {
            ComunidadeCarregando()
        }
    }
}

/// "**2 pedidos esperando** … Ver pedidos".
private struct PainelPedidosBotao: View {
    let n: Int

    @EnvironmentObject private var router: Router

    var body: some View {
        let forma = RoundedRectangle(cornerRadius: 14, style: .circular)
        Button {
            router.push(.pedidos)
        } label: {
            HStack(spacing: 12) {
                Text(PainelTexto.pedidos(n))
                    .font(.ui(16, .bold))
                    .foregroundStyle(Color.gelo)
                Spacer(minLength: 0)
                Text(PainelTexto.verPedidos)
                    .font(.ui(15, .semibold))
                    .foregroundStyle(Color.gelo82)
            }
            .lineLimit(1)
            .padding(.horizontal, 18)
            .frame(minHeight: 52)
            .background(forma.fill(Color(rgba: 224, 18, 28, 0.16)))
            .overlay(forma.strokeBorder(Color(rgba: 224, 18, 28, 0.4), lineWidth: 1))
            .contentShape(forma)
        }
        .buttonStyle(.pressTile)
        .accessibilityElement(children: .combine)
    }
}

private struct PainelRecentes: View {
    let lista: [PainelRecente]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ComunidadeSecao(titulo: PainelTexto.ultimasSessoes)
            if lista.isEmpty {
                PainelVazio(texto: PainelTexto.nenhumaSessao)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(lista.enumerated()), id: \.offset) { i, s in
                        if i > 0 {
                            Rectangle().fill(Color.linha).frame(height: 1)
                        }
                        PainelRecenteLinha(sessao: s)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "**Vi** viu Sinal Fraco T1:E2" e, embaixo, quanto tempo, onde parou e o aparelho.
private struct PainelRecenteLinha: View {
    let sessao: PainelRecente

    @EnvironmentObject private var router: Router

    var body: some View {
        let quando = ComunidadeData.relativo(CasaLocal.date(sessao.t))
        Button {
            if let rota = sessao.titulo.rota { router.push(rota) }
        } label: {
            HStack(alignment: .center, spacing: 14) {
                ComunidadePoster(itemId: sessao.titulo.idDoPoster, chave: nil, titulo: sessao.titulo.nome,
                                 largura: 40, raio: 6)
                VStack(alignment: .leading, spacing: 3) {
                    frase
                        .font(.ui(15))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(PainelTexto.recente(sessao))
                        .font(.ui(13))
                        .foregroundStyle(Color.cinza)
                        .multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text(quando)
                    .font(.ui(12, .medium))
                    .foregroundStyle(Color.cinza)
                    .lineLimit(1)
                    .fixedSize()
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressTile)
        .disabled(sessao.titulo.rota == nil)
        .accessibilityElement(children: .combine)
    }

    private var frase: Text {
        let base = Text(ComunidadeTexto.nome(sessao.de)).fontWeight(.bold).foregroundColor(Color.gelo)
            + Text(" viu " + sessao.titulo.nome).foregroundColor(Color.gelo)
        guard sessao.titulo.ehEpisodio, let ep = sessao.titulo.ep else { return base }
        return base + Text(" " + ep).foregroundColor(Color.cinza)
    }
}

/// "Últimos 7 dias": o total, uma barra por dia e quem assistiu mais.
private struct PainelSemana: View {
    let resumo: PainelResumo

    var body: some View {
        let total = resumo.dias.reduce(0) { $0 + $1.seg }
        VStack(alignment: .leading, spacing: 12) {
            ComunidadeSecao(titulo: PainelTexto.ultimos7Dias)
            Text(total >= 60 ? PainelTexto.duracao(total) : PainelTexto.nadaAinda)
                .font(.ui(32, .bold))
                .tracking(-0.96)
                .foregroundStyle(Color.gelo)
            barras
            if !resumo.pessoas.isEmpty {
                pessoas
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var barras: some View {
        let maximo = max(1, resumo.dias.map { $0.seg }.max() ?? 1)
        let ultimo = resumo.dias.count - 1
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(resumo.dias.enumerated()), id: \.offset) { i, d in
                PainelDiaBarra(dia: d, fracao: d.seg / maximo, hoje: i == ultimo)
            }
        }
        .frame(height: 120, alignment: .bottom)
    }

    private var pessoas: some View {
        let maximo = max(1, resumo.pessoas.map { $0.seg }.max() ?? 1)
        return VStack(spacing: 4) {
            ForEach(resumo.pessoas) { p in
                PainelPessoaLinha(pessoa: p, fracao: p.seg / maximo)
            }
        }
    }
}

private struct PainelDiaBarra: View {
    let dia: PainelDia
    let fracao: Double
    let hoje: Bool

    var body: some View {
        let nome = PainelTexto.diaDaSemana(dia.dia)
        VStack(spacing: 5) {
            Text(PainelTexto.horasDoDia(dia.seg))
                .font(.ui(12, .bold))
                .monospacedDigit()
                .foregroundStyle(Color.gelo82)
                .lineLimit(1)
                .frame(height: 15)
            UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 3, bottomTrailingRadius: 3,
                                   topTrailingRadius: 6, style: .circular)
                .fill(preenchimento)
                .frame(maxWidth: 44)
                .frame(height: max(3, 80 * CGFloat(fracao)))
            Text(nome)
                .font(.ui(12, .semibold))
                .foregroundStyle(hoje ? Color.gelo : Color.cinza)
                .lineLimit(1)
                .frame(height: 15)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(nome + ": " + (dia.seg >= 60 ? PainelTexto.duracao(dia.seg) : "nada"))
    }

    private var preenchimento: LinearGradient {
        let cores = fracao >= 0.0005 ? [Color.vermelho, Color.vermelho3] : [Color.otaFill, Color.otaFill]
        return LinearGradient(colors: cores, startPoint: .top, endPoint: .bottom)
    }
}

private struct PainelPessoaLinha: View {
    let pessoa: PainelPessoa
    let fracao: Double

    @EnvironmentObject private var router: Router

    var body: some View {
        Button {
            router.push(.pessoa(uid: pessoa.id))
        } label: {
            HStack(spacing: 11) {
                ComunidadeAvatar(pessoa: pessoa.pessoa, size: 30)
                VStack(spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 11) {
                        Text(ComunidadeTexto.nome(pessoa.pessoa))
                            .font(.ui(15, .semibold))
                            .foregroundStyle(Color.gelo)
                        Spacer(minLength: 0)
                        Text(PainelTexto.duracao(pessoa.seg))
                            .font(.ui(12, .medium))
                            .monospacedDigit()
                            .foregroundStyle(Color.gelo82)
                    }
                    .lineLimit(1)
                    PainelBarra(fracao: fracao, fundo: .otaFill, altura: 3)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressTile)
        .accessibilityElement(children: .combine)
    }
}

/// "Servidor": o Jellyfin, há quanto tempo o site está no ar, a biblioteca e os discos.
private struct PainelServidorBloco: View {
    let servidor: PainelServidor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ComunidadeSecao(titulo: PainelTexto.servidor)
            VStack(alignment: .leading, spacing: 8) {
                linha("Jellyfin", PainelTexto.noAr(servidor))
                if let desde = CasaLocal.date(servidor.ligadoDesde) {
                    linha("Site no ar", "há " + PainelTexto.duracaoLonga(Date().timeIntervalSince(desde)))
                }
                if let b = PainelTexto.biblioteca(servidor) {
                    linha("Biblioteca", b)
                }
            }
            ForEach(Array(servidor.discos.enumerated()), id: \.offset) { _, d in
                PainelDiscoLinha(disco: d)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func linha(_ nome: String, _ valor: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(nome)
                .foregroundStyle(Color.cinza)
                .frame(width: 92, alignment: .leading)
            Text(valor)
                .foregroundStyle(Color.gelo)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.ui(15))
        .accessibilityElement(children: .combine)
    }
}

/// "Disco E: … 412 GB livres de 1,0 TB" e a barra do que está ocupado (vermelha quando falta
/// menos de 10%).
private struct PainelDiscoLinha: View {
    let disco: PainelDisco

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 12) {
                Text("Disco " + disco.nome)
                    .foregroundStyle(Color.gelo)
                Spacer(minLength: 0)
                Text(texto)
                    .foregroundStyle(Color.cinza)
            }
            .font(.ui(14))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            if let livre = livrePct {
                PainelBarra(fracao: 1 - livre, cor: livre < 0.1 ? Color.vermelho : Color.gelo.opacity(0.7), altura: 4)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Parte livre, de 0 a 1 (nil = o disco não respondeu).
    private var livrePct: Double? {
        guard let total = disco.total, total > 0 else { return nil }
        return min(1, max(0, (disco.livre ?? 0) / total))
    }

    private var texto: String {
        guard let total = disco.total, total > 0 else { return "não respondeu" }
        return PainelTexto.tamanho(disco.livre ?? 0) + " livres de " + PainelTexto.tamanho(total)
    }
}

import SwiftUI
import UIKit

// Telas de Pedidos e lombadas (spec/recursos.md §9): a página "Pedir um filme" / "Pedidos (3)",
// a faixa "Chegou o filme que você pediu: …" da Início e as lombadas que faltam na grade da saga.

// MARK: - Página de pedidos (Route.pedidos)

/// Formulário (título, ano opcional, recado opcional, **Pedir**) e a lista: "Meus pedidos" com o
/// status em pílula; o admin vê todos ("Abertos" e "Resolvidos") com Vou buscar / Chegou / Não achei.
struct PedidosView: View {
    @EnvironmentObject private var pedidos: PedidosStore
    @EnvironmentObject private var casa: CasaStore
    @Environment(\.metrics) private var metrics

    var body: some View {
        let admin = casa.souAdmin
        let lista = casa.pedidos
        let abertos = lista.filter { $0.aberto }
        let resolvidos = lista.filter { !$0.aberto }
        OTAScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreensPageHeader(title: admin ? PedidosTexto.pedidos : PedidosTexto.pedirUmFilme,
                                  subtitle: PedidosTexto.subtitulo(admin: admin, abertos: abertos.count))
                    .padding(.top, metrics.pageTopPadding)

                if admin {
                    // O admin vem aqui para responder: a lista primeiro, o formulário recolhido no fim.
                    if pedidos.carga == .falhou && lista.isEmpty {
                        falhou
                    } else if lista.isEmpty {
                        ScreensNoResults(title: PedidosTexto.nenhum,
                                         message: PedidosTexto.nenhumTexto,
                                         topPadding: 32)
                    } else {
                        if !abertos.isEmpty {
                            PedidosSecao(titulo: PedidosTexto.abertosTitulo, lista: abertos, admin: true)
                        }
                        if !resolvidos.isEmpty {
                            PedidosSecao(titulo: PedidosTexto.resolvidos, lista: resolvidos, admin: true)
                        }
                    }
                    PedidoFormularioRecolhido()
                        .padding(.horizontal, OTALayout.gutter)
                        .padding(.top, 32)
                } else {
                    PedidoFormulario()
                        .padding(.horizontal, OTALayout.gutter)
                    if pedidos.carga == .falhou && lista.isEmpty {
                        falhou
                    } else {
                        PedidosSecao(titulo: PedidosTexto.meus, lista: lista, admin: false)
                    }
                }

                OTAFooter()
                Color.clear.frame(height: metrics.contentBottomPadding)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .otaPageFadeIn()
        }
        .task {
            await pedidos.carregar()
        }
    }

    private var falhou: some View {
        ScreensNoResults(title: PedidosTexto.naoAbriram,
                         message: PedidosTexto.naoAbriramTexto,
                         topPadding: 32,
                         buttonTitle: PedidosTexto.tentar,
                         action: { Task { await pedidos.carregar() } })
    }
}

/// Textos só desta tela (os do contrato ficam em `PedidosTexto`).
private enum PedidosTelaTexto {
    static let exemploTitulo = "Ex.: Duna"
    static let exemploAno = "Ex.: 2021"
    static let exemploRecado = "Ex.: a versão do diretor, se tiver"
    static let guardarResposta = "Guardar"
    static func guardarRespostaRotulo(_ titulo: String) -> String { "Guardar a resposta de " + titulo }
    static let formularioAberto = "aberto"
    static let formularioFechado = "fechado"
}

/// Para o admin: "Pedir um filme" recolhido embaixo da lista; tocar abre o formulário.
private struct PedidoFormularioRecolhido: View {
    @State private var aberto = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(reduceMotion ? nil : Animation.otaEase(0.25)) {
                    aberto.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Text(PedidosTexto.pedirUmFilme)
                        .font(.ui(19, .bold))
                        .tracking(-0.19)
                        .foregroundStyle(Color.gelo)
                    Spacer(minLength: 0)
                    OTAIcon(.chev, size: 16)
                        .foregroundStyle(Color.cinza)
                        .rotationEffect(.degrees(aberto ? 90 : 0))
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressLink)
            .accessibilityAddTraits(.isHeader)
            .accessibilityValue(aberto ? PedidosTelaTexto.formularioAberto : PedidosTelaTexto.formularioFechado)

            if aberto {
                PedidoFormulario()
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Título da seção e as linhas (vazia: "Você ainda não pediu nenhum filme.").
private struct PedidosSecao: View {
    let titulo: String
    let lista: [CasaPedido]
    let admin: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(titulo)
                .font(.ui(19, .bold))
                .tracking(-0.19)
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
            if lista.isEmpty {
                Text(PedidosTexto.vazio)
                    .font(.ui(15, .semibold))
                    .foregroundStyle(Color.cinza)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(lista) { p in
                    PedidoLinha(pedido: p, admin: admin)
                }
            }
        }
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Formulário

struct PedidoFormulario: View {
    @EnvironmentObject private var pedidos: PedidosStore

    private enum Campo: Hashable {
        case titulo, ano, recado
    }

    @State private var titulo = ""
    @State private var ano = ""
    @State private var recado = ""
    @State private var erro: String?
    @State private var enviando = false
    @FocusState private var foco: Campo?

    /// Sem título não há o que pedir: o **Pedir** fica apagado até escrever algo.
    private var semTitulo: Bool {
        titulo.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        let bloqueado = enviando || semTitulo
        VStack(alignment: .leading, spacing: 12) {
            // Rótulo em cima e, dentro da caixa, um exemplo (não o mesmo texto do rótulo).
            PedidoCampo(rotulo: PedidosTexto.titulo) {
                TextField(PedidosTexto.titulo, text: $titulo,
                          prompt: Text(PedidosTelaTexto.exemploTitulo).foregroundColor(Color.cinza))
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled(true)
                    .submitLabel(.next)
                    .focused($foco, equals: .titulo)
                    .onSubmit { foco = .ano }
            }
            PedidoCampo(rotulo: PedidosTexto.ano) {
                TextField(PedidosTexto.ano, text: $ano,
                          prompt: Text(PedidosTelaTexto.exemploAno).foregroundColor(Color.cinza))
                    .keyboardType(.numberPad)
                    .focused($foco, equals: .ano)
                    .onChange(of: ano) { _, novo in
                        let so = String(novo.filter { $0.isASCII && $0.isNumber }.prefix(4))
                        if so != novo { ano = so }
                    }
            }
            .frame(maxWidth: 200, alignment: .leading)
            PedidoCampo(rotulo: PedidosTexto.recado) {
                TextField(PedidosTexto.recado, text: $recado,
                          prompt: Text(PedidosTelaTexto.exemploRecado).foregroundColor(Color.cinza),
                          axis: .vertical)
                    .lineLimit(1...4)
                    .focused($foco, equals: .recado)
                    .onChange(of: recado) { _, novo in
                        if novo.count > 280 { recado = String(novo.prefix(280)) }
                    }
            }

            if let erro {
                Text(erro)
                    .font(.ui(14, .semibold))
                    .foregroundStyle(Color.vermelho)
                    .fixedSize(horizontal: false, vertical: true)
            }

            OTAButton(PedidosTexto.pedir, kind: .white, width: .infinity) {
                enviar()
            }
            .disabled(bloqueado)
            .opacity(bloqueado ? 0.45 : 1)
            .animation(.cssEase(0.2), value: bloqueado)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func enviar() {
        guard !enviando, !semTitulo else { return }
        erro = nil
        let t = titulo
        let a = ano
        let r = recado
        enviando = true
        Task { @MainActor in
            let e = await pedidos.pedir(titulo: t, anoTexto: a, recado: r)
            enviando = false
            if let e {
                erro = e
                if UIAccessibility.isVoiceOverRunning {
                    UIAccessibility.post(notification: .announcement, argument: e)
                }
            } else {
                titulo = ""
                ano = ""
                recado = ""
                foco = nil
            }
        }
    }
}

/// Rótulo pequeno em cima e a caixa escura (raio 12, 48 de altura) com o campo.
struct PedidoCampo<Content: View>: View {
    let rotulo: String
    let content: () -> Content

    init(rotulo: String, @ViewBuilder content: @escaping () -> Content) {
        self.rotulo = rotulo
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(rotulo)
                .font(.ui(13, .semibold))
                .foregroundStyle(Color.cinza)
                .accessibilityHidden(true)
            content()
                .font(.ui(16, .semibold))
                .foregroundStyle(Color.gelo)
                .tint(Color.vermelho)
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
                .frame(minHeight: 48)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .circular).fill(Color.otaFill))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .circular).strokeBorder(Color.linha, lineWidth: 1))
        }
    }
}

// MARK: - Linha do pedido

/// "Duna (2021)", quem pediu e quando, o recado e a resposta. A pessoa vê o status em pílula,
/// "Ver o filme" (chegou e está no acervo) e "Cancelar pedido" (só enquanto `pedido`).
/// O admin troca o status nas pílulas e escreve a resposta.
struct PedidoLinha: View {
    let pedido: CasaPedido
    let admin: Bool

    @EnvironmentObject private var pedidos: PedidosStore
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @State private var resposta = ""
    @State private var editou = false
    @FocusState private var respostaFoco: Bool

    init(pedido: CasaPedido, admin: Bool) {
        self.pedido = pedido
        self.admin = admin
    }

    private var tituloAno: String {
        pedido.ano.map { pedido.titulo + " (\($0))" } ?? pedido.titulo
    }

    private var linhaQuem: String? {
        var partes: [String] = []
        if admin, let nome = OTAText.nonEmpty(pedido.de?.nome) { partes.append(CasaTexto.nome(nome)) }
        if let d = PedidosTexto.dataCurta(pedido.criado) { partes.append(PedidosTexto.pedidoEm(d)) }
        return partes.isEmpty ? nil : partes.joined(separator: " · ")
    }

    var body: some View {
        let ocupado = pedidos.ocupados.contains(pedido.id)
        let meu = pedido.de?.isSame(asUserId: session.client?.userId) == true
        let filme = pedido.status == "chegou" ? pedidos.acharFilme(pedido, em: library.movies) : nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(tituloAno)
                        .font(.ui(17, .bold))
                        .foregroundStyle(Color.gelo)
                        .fixedSize(horizontal: false, vertical: true)
                    if let q = linhaQuem {
                        Text(q)
                            .font(.ui(13, .semibold))
                            .foregroundStyle(Color.cinza)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                // O status atual também no cartão do admin (as pílulas de baixo são as ações).
                PedidoStatusPilula(status: pedido.status)
            }
            if let recado = OTAText.nonEmpty(pedido.recado) {
                Text(CasaTexto.frase(recado))
                    .font(.ui(15, .medium))
                    .italic()
                    .foregroundStyle(Color.gelo82)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if admin {
                FlowLayout(spacing: 8, lineSpacing: 8, alignment: .leading) {
                    ForEach(PedidosTexto.statusAdmin, id: \.self) { s in
                        PedidoAcaoPilula(label: PedidosTexto.status(s), selected: pedido.status == s) {
                            respostaFoco = false
                            pedidos.mudarStatus(pedido, para: s, resposta: editou ? resposta : nil)
                            editou = false
                        }
                        .disabled(ocupado)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(PedidosTexto.statusDe(pedido.titulo))
                VStack(alignment: .leading, spacing: 6) {
                    Text(PedidosTexto.respostaCampo)
                        .font(.ui(13, .semibold))
                        .foregroundStyle(Color.cinza)
                        .accessibilityHidden(true)
                    HStack(spacing: 8) {
                        TextField(PedidosTexto.respostaCampo, text: $resposta,
                                  prompt: Text(PedidosTexto.respostaExemplo).foregroundColor(Color.cinza))
                            .font(.ui(15, .semibold))
                            .foregroundStyle(Color.gelo)
                            .tint(Color.vermelho)
                            .submitLabel(.done)
                            .focused($respostaFoco)
                            .padding(.horizontal, 14)
                            .frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 12, style: .circular).fill(Color.otaFill))
                            .onChange(of: resposta) { _, novo in
                                if novo.count > 280 { resposta = String(novo.prefix(280)) }
                                if novo != (pedido.resposta ?? "") { editou = true }
                            }
                            .onSubmit { guardar() }
                            .onChange(of: respostaFoco) { _, focado in
                                if !focado { guardar() }
                            }
                        // Botão à vista para guardar (o Retorno e sair do campo também guardam).
                        Button {
                            guardar()
                            respostaFoco = false
                        } label: {
                            Text(PedidosTelaTexto.guardarResposta)
                                .font(.ui(15, .bold))
                                .foregroundStyle(editou ? Color.black : Color.cinza)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 16)
                                .frame(height: 44)
                                .background(RoundedRectangle(cornerRadius: 12, style: .circular)
                                    .fill(editou ? Color.gelo : Color.otaFill))
                                .contentShape(RoundedRectangle(cornerRadius: 12, style: .circular))
                        }
                        .buttonStyle(.pressBtn)
                        .disabled(!editou || ocupado)
                        .accessibilityLabel(PedidosTelaTexto.guardarRespostaRotulo(pedido.titulo))
                    }
                }
            } else if let r = OTAText.nonEmpty(pedido.resposta) {
                (Text(PedidosTexto.resposta + " ").foregroundColor(Color.cinza) + Text(r).foregroundColor(Color.gelo))
                    .font(.ui(14, .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if filme != nil || (meu && pedido.status == "pedido") {
                HStack(spacing: 18) {
                    if let filme {
                        OTALinkButton(PedidosTexto.verFilme, icon: .chev) {
                            router.openMovie(filme.id)
                        }
                    }
                    if meu && pedido.status == "pedido" {
                        // Destrutivo: vermelho, com contorno, para não parecer um link qualquer.
                        Button(role: .destructive) {
                            pedidos.cancelar(pedido)
                        } label: {
                            HStack(spacing: 6) {
                                OTAIcon(.close, size: 13, strokeWidth: 2.4)
                                Text(PedidosTexto.cancelarPedido)
                                    .font(.ui(15, .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(Color.vermelho)
                            .padding(.horizontal, 14)
                            .frame(height: 36)
                            .background(Capsule().fill(Color.vermelho.opacity(0.12)))
                            .overlay(Capsule().strokeBorder(Color.vermelho.opacity(0.6), lineWidth: 1))
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.pressPill)
                        .disabled(ocupado)
                        .accessibilityLabel(PedidosTexto.cancelarPedido)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .circular).fill(Color.breu2))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .circular).strokeBorder(Color.linha, lineWidth: 1))
        .opacity(ocupado ? 0.7 : 1)
        .onAppear { resposta = pedido.resposta ?? "" }
        .onChange(of: pedido.resposta) { _, nova in
            if !respostaFoco {
                resposta = nova ?? ""
                editou = false
            }
        }
    }

    private func guardar() {
        guard admin, editou else { return }
        editou = false
        pedidos.guardarResposta(pedido, texto: resposta)
    }
}

/// Pílula do status: "Pedido" (vidro), "Vou buscar" (laranja), "Chegou" (vermelho da marca),
/// "Não achei" (apagada). O texto diz o status; a cor só reforça.
struct PedidoStatusPilula: View {
    let status: String

    var body: some View {
        let estilo = PedidoStatusPilula.estilo(status)
        Text(PedidosTexto.status(status))
            .font(.ui(13, .bold))
            .foregroundStyle(estilo.texto)
            .lineLimit(1)
            .padding(.horizontal, 11)
            .frame(height: 28)
            .background(Capsule().fill(estilo.fundo))
            .fixedSize()
            .accessibilityLabel(PedidosTexto.status(status))
    }

    private static func estilo(_ s: String) -> (fundo: Color, texto: Color) {
        switch s {
        case "vou_buscar": return (Color.laranja.opacity(0.22), Color.laranja)
        case "chegou": return (Color.vermelho, Color.gelo)
        case "nao_achei": return (Color.otaFill, Color.cinza)
        default: return (Color.otaFill2, Color.gelo)
        }
    }
}

/// Ação do admin (Vou buscar / Chegou / Não achei): a escolhida fica cheia (gelo) e com o
/// visto; as outras, vidro com borda.
private struct PedidoAcaoPilula: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if selected {
                    OTAIcon(.check, size: 13, strokeWidth: 2.8)
                }
                Text(label)
                    .font(.ui(15, .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Color.black : Color.gelo)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Capsule().fill(selected ? Color.gelo : Color.otaFill))
            .overlay(Capsule().strokeBorder(selected ? Color.clear : Color.linha, lineWidth: 1))
            .contentShape(Capsule())
            .animation(.cssEase(0.2), value: selected)
        }
        .buttonStyle(.pressPill)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Faixa da Início

/// "Chegou o filme que você pediu: Duna", uma vez por pedido. "Ver o filme" quando ele está no
/// acervo (tmdbId ou título normalizado); "Entendi" fecha.
struct PedidoChegouFaixa: View {
    @EnvironmentObject private var pedidos: PedidosStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var sessao: SessaoStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // O convite da Sessão a dois já reserva o alto da tela; com ele visível, a faixa vai 10 abaixo.
        let comConvite = sessao.convites.first != nil && sessao.fase == .inativa
        ZStack(alignment: .top) {
            if let p = pedidos.faixas.first {
                card(p)
                    .id(p.id)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, comConvite ? 10 : 0)
        .padding(.horizontal, OTALayout.gutter)
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(reduceMotion ? Animation.easeOut(duration: 0.2) : Animation.otaEase(0.42),
                   value: pedidos.faixas.first?.id)
    }

    private func card(_ p: CasaPedido) -> some View {
        let filme = pedidos.acharFilme(p, em: library.movies)
        let texto = PedidosTexto.chegouRotulo(p.titulo)
        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                Circle().fill(Color.vermelho)
                OTAIcon(.check, size: 16, strokeWidth: 2.8)
                    .foregroundStyle(Color.gelo)
            }
            .frame(width: 34, height: 34)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 10) {
                (Text(PedidosTexto.chegouFaixa + " ").foregroundColor(Color.gelo82)
                    + Text(p.titulo).foregroundColor(Color.gelo).bold())
                    .font(.ui(15, .semibold))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(texto)
                HStack(spacing: 8) {
                    if let filme {
                        Button {
                            pedidos.fecharFaixa(p.id)
                            router.openMovie(filme.id)
                        } label: {
                            Text(PedidosTexto.verFilme)
                                .font(.ui(15, .bold))
                                .foregroundStyle(Color.black)
                                .padding(.horizontal, 18)
                                .frame(height: 36)
                                .background(RoundedRectangle(cornerRadius: 10, style: .circular).fill(Color.gelo))
                                .contentShape(RoundedRectangle(cornerRadius: 10, style: .circular))
                        }
                        .buttonStyle(.pressBtn)
                    }
                    Button {
                        pedidos.fecharFaixa(p.id)
                    } label: {
                        Text(PedidosTexto.entendi)
                            .font(.ui(15, .semibold))
                            .foregroundStyle(Color.gelo)
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: 10, style: .circular).fill(Color.otaFill))
                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .circular))
                    }
                    .buttonStyle(.pressBtn)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .otaPanel(cornerRadius: 16)
        .accessibilityElement(children: .contain)
        .onAppear {
            // Apareceu uma vez: não volta na próxima abertura do app.
            pedidos.marcarVistas([p])
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: texto)
            }
        }
    }
}

// MARK: - Lombadas que faltam (grade da coleção)

/// A grade da saga com as partes que faltam no acervo (cartazes apagados, selo "Falta"), cada uma
/// no lugar do seu ano. Sem `tmdb` (ou sem saga) é a grade de sempre.
struct LombadasGrade: View {
    let chave: String
    let items: [BaseItem]

    @EnvironmentObject private var pedidos: PedidosStore
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var toasts: ToastCenter
    @Environment(\.metrics) private var metrics

    private enum Celula: Identifiable {
        case filme(BaseItem)
        case falta(CasaSagaParte)

        var id: String {
            switch self {
            case .filme(let m): return "f:" + m.id
            case .falta(let p): return "t:" + String(p.tmdbId)
            }
        }
    }

    @State private var faltam: [CasaSagaParte] = []
    @State private var nomeSaga = ""
    @State private var pedir: CasaSagaParte?

    init(chave: String, items: [BaseItem]) {
        self.chave = chave
        self.items = items
    }

    private var celulas: [Celula] {
        guard !faltam.isEmpty else { return items.map { Celula.filme($0) } }
        var out: [Celula] = []
        var resto = faltam.sorted { ($0.ano ?? 0) < ($1.ano ?? 0) }
        for m in items {
            let ano = m.productionYear ?? Int.max
            while let p = resto.first, (p.ano ?? 0) < ano {
                out.append(.falta(p))
                resto.removeFirst()
            }
            out.append(.filme(m))
        }
        out.append(contentsOf: resto.map { Celula.falta($0) })
        return out
    }

    var body: some View {
        let layout = ScreensGridMath.posterColumns(screenWidth: metrics.width)
        let columns = Array(repeating: GridItem(.fixed(layout.width), spacing: OTALayout.gap, alignment: .top),
                            count: layout.count)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
            ForEach(celulas) { c in
                switch c {
                case .filme(let m):
                    ScreensGridCell(item: m, width: layout.width)
                case .falta(let p):
                    LombadaCelula(parte: p, width: layout.width) {
                        tocar(p)
                    }
                }
            }
        }
        .padding(.horizontal, OTALayout.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: chave + "|" + String(casa.tmdb) + "|" + String(items.count)) {
            await buscar()
        }
        .sheet(item: $pedir) { p in
            PedirFilmeSheet(parte: p, saga: nomeSaga)
                .environmentObject(pedidos)
        }
    }

    private func buscar() async {
        guard let r = await pedidos.faltando(colecao: chave, itens: items) else {
            if !faltam.isEmpty { faltam = [] }
            return
        }
        nomeSaga = r.nome
        if faltam != r.partes { faltam = r.partes }
        // Capturas (`-OTADemoCasa pedir`): o "Pedir este filme?" já aberto na primeira que falta.
        if DemoMode.config?.casaDemo == "pedir", pedir == nil, let primeira = r.partes.first {
            try? await Task.sleep(nanoseconds: 600_000_000)
            pedir = primeira
        }
    }

    /// Já pediu (e não é "Não achei"): avisa o status em vez de abrir a folha.
    private func tocar(_ p: CasaSagaParte) {
        if let meu = pedidos.meuPedido(tmdbId: p.tmdbId) {
            toasts.show(PedidosTexto.jaPediu(meu.status))
            return
        }
        pedir = p
    }
}

/// Cartaz apagado (30%) com borda tracejada, o pôster do TMDB (ou o título) e o selo "FALTA".
struct LombadaCelula: View {
    let parte: CasaSagaParte
    let width: CGFloat
    let action: () -> Void

    @EnvironmentObject private var pedidos: PedidosStore
    @State private var falhou = false

    init(parte: CasaSagaParte, width: CGFloat, action: @escaping () -> Void) {
        self.parte = parte
        self.width = width
        self.action = action
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular)
        let url = pedidos.imagem(parte.poster)
        VStack(alignment: .leading, spacing: 0) {
            Button(action: action) {
                ZStack(alignment: .topLeading) {
                    ZStack {
                        CSSLinearGradient(angle: 160, stops: [
                            .init(color: Color.breu3, location: 0),
                            .init(color: Color.breu2, location: 1),
                        ])
                        if let url, !falhou {
                            RemoteImage(url: url, mode: .fill(.center), fade: 0.5, curve: Animation.cssEase,
                                        onFailure: { falhou = true })
                        } else {
                            // Sem pôster: só o desenho de um quadro (o título já vem embaixo).
                            PlayerCasaIcone(forma: .cena, size: min(40, width * 0.32), strokeWidth: 1.6)
                                .foregroundStyle(Color.gelo)
                        }
                    }
                    .frame(width: width, height: width * 1.5)
                    .clipShape(shape)
                    .opacity(0.3)
                    .overlay(shape.strokeBorder(Color.gelo.opacity(0.35),
                                                style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))

                    Text(PedidosTexto.falta.uppercased())
                        .font(.anton(12))
                        .tracking(0.6)
                        .foregroundStyle(Color.gelo)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5, style: .circular).fill(Color.vermelho))
                        .padding(8)
                }
                .frame(width: width, height: width * 1.5)
                .contentShape(shape)
            }
            .buttonStyle(.pressPoster)
            .accessibilityLabel(PedidosTexto.faltaRotulo(parte.titulo, parte.ano))

            Text(OTAText.nobrName(parte.titulo))
                .font(.ui(14, .semibold))
                .foregroundStyle(Color.cinza)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width, alignment: .leading)
                .padding(.top, 9)
                .accessibilityHidden(true)
            if let ano = parte.ano {
                Text(String(ano))
                    .font(.ui(13))
                    .foregroundStyle(Color.cinza)
                    .lineLimit(1)
                    .frame(width: width, alignment: .leading)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
            }
        }
        .onChange(of: url) { _, _ in falhou = false }
    }
}

/// "Pedir este filme?" com o pedido preenchido (título, ano, tmdbId) e o recado opcional.
struct PedirFilmeSheet: View {
    let parte: CasaSagaParte
    let saga: String

    @EnvironmentObject private var pedidos: PedidosStore
    @Environment(\.dismiss) private var dismiss
    @State private var recado = ""
    @State private var erro: String?
    @State private var enviando = false
    @AccessibilityFocusState private var tituloFoco: Bool

    init(parte: CasaSagaParte, saga: String) {
        self.parte = parte
        self.saga = saga
    }

    /// "2013 · Harry Potter"; o nome da saga sai quando o título já o traz ("Jogos Vorazes",
    /// "Jogos Vorazes: Em Chamas" na saga "Jogos Vorazes").
    private var anoSaga: String {
        var partes: [String] = []
        if let a = parte.ano { partes.append(String(a)) }
        if let s = OTAText.nonEmpty(saga), !PedirFilmeSheet.repete(saga: s, titulo: parte.titulo) {
            partes.append(s)
        }
        return partes.joined(separator: " · ")
    }

    /// O título contém o nome da saga (sem "Coleção"/"Collection", maiúsculas e acentos)?
    static func repete(saga: String, titulo: String) -> Bool {
        func normal(_ s: String) -> String {
            var t = s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "pt_BR"))
            for palavra in ["colecao", "collection"] {
                t = t.replacingOccurrences(of: palavra, with: "")
            }
            return t.trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–—:·")))
        }
        let s = normal(saga)
        return !s.isEmpty && normal(titulo).contains(s)
    }

    var body: some View {
        let url = pedidos.imagem(parte.poster, tamanho: "w185")
        VStack(alignment: .leading, spacing: 0) {
            Text(PedidosTexto.pedirEste)
                .font(.ui(22, .heavy))
                .tracking(-0.3)
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($tituloFoco)
                .padding(.top, 28)

            HStack(alignment: .center, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .circular).fill(Color.breu3)
                    if let url {
                        RemoteImage(url: url)
                    }
                }
                .frame(width: 56, height: 84)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .circular))
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(parte.titulo)
                        .font(.ui(17, .bold))
                        .foregroundStyle(Color.gelo)
                        .fixedSize(horizontal: false, vertical: true)
                    if let linha = OTAText.nonEmpty(anoSaga) {
                        Text(linha)
                            .font(.ui(14, .semibold))
                            .foregroundStyle(Color.cinza)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
            }
            .padding(.top, 16)

            PedidoCampo(rotulo: PedidosTexto.recado) {
                TextField(PedidosTexto.recado, text: $recado,
                          prompt: Text(PedidosTelaTexto.exemploRecado).foregroundColor(Color.cinza),
                          axis: .vertical)
                    .lineLimit(1...3)
                    .onChange(of: recado) { _, novo in
                        if novo.count > 280 { recado = String(novo.prefix(280)) }
                    }
            }
            .padding(.top, 18)

            if let erro {
                Text(erro)
                    .font(.ui(14, .semibold))
                    .foregroundStyle(Color.vermelho)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }

            Spacer(minLength: 12)

            OTAButton(PedidosTexto.pedir, kind: .white, width: .infinity) {
                enviar()
            }
            .disabled(enviando)
            .opacity(enviando ? 0.6 : 1)

            Button {
                dismiss()
            } label: {
                Text(PedidosTexto.cancelar)
                    .font(.ui(16, .semibold))
                    .foregroundStyle(Color.gelo)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressLink)
            .padding(.top, 6)
            .padding(.bottom, 12)
        }
        .padding(.horizontal, OTALayout.gutter)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu2.ignoresSafeArea())
        .presentationDetents([.height(440), .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
        .onAppear {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 450_000_000)
                tituloFoco = true
            }
        }
    }

    private func enviar() {
        guard !enviando else { return }
        erro = nil
        enviando = true
        let anoTexto = parte.ano.map { String($0) } ?? ""
        let r = recado
        let p = parte
        Task { @MainActor in
            let e = await pedidos.pedir(titulo: p.titulo, anoTexto: anoTexto, recado: r, tmdbId: p.tmdbId)
            enviando = false
            if let e {
                erro = e
                if UIAccessibility.isVoiceOverRunning {
                    UIAccessibility.post(notification: .announcement, argument: e)
                }
            } else {
                dismiss()
            }
        }
    }
}

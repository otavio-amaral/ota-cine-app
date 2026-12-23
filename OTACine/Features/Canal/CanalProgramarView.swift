import SwiftUI
import UIKit

/// "Programar o canal" (`#/canal/programar`), só para o admin.
struct CanalProgramarView: View {
    let voltar: () -> Void

    @EnvironmentObject private var canal: CanalStore
    @EnvironmentObject private var toasts: ToastCenter
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var m = CanalProgramaModel()
    @FocusState private var foco: UUID?
    /// Redesenha de tempos em tempos: o que terminou some.
    @State private var volta = 0

    private static let bandeja = "canal.bandeja"

    var body: some View {
        ScrollViewReader { proxy in
            OTAScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    cabecalho
                    CanalDias(dias: canal.grade?.diasVisiveis ?? [], hoje: canal.hoje, escolhido: m.dia) { d in
                        foco = nil
                        m.irPara(d)
                    }
                    .padding(.bottom, 26)
                    blocos(proxy)
                    CanalBandeja(m: m)
                        .padding(.horizontal, OTALayout.gutter)
                        .padding(.top, 40)
                        .id(CanalProgramarView.bandeja)
                    OTAFooter()
                    Color.clear.frame(height: metrics.contentBottomPadding)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .otaPageFadeIn()
            }
        }
        .onAppear { m.iniciar(canal: canal, toasts: toasts) }
        .onDisappear { m.salvarJa() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
            m.salvarJa()
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if Task.isCancelled { return }
                if foco == nil { volta += 1 }
            }
        }
    }

    private var cabecalho: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                CanalVoltar(titulo: "Canal") {
                    foco = nil
                    voltar()
                }
                Text("Programar o canal")
                    .font(.ui(34, .bold))
                    .tracking(-1)
                    .foregroundStyle(Color.gelo)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(CanalConta.dataLonga(m.dia) + ". Mudou a ordem, os horários se ajustam sozinhos.")
                    .font(.ui(17))
                    .foregroundStyle(Color.cinza)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 16) {
                CanalBotaoCinza(titulo: "Montar sozinho") {
                    foco = nil
                    m.montar()
                }
                Spacer(minLength: 0)
                Text(m.estado)
                    .font(.ui(14))
                    .foregroundStyle(Color.cinza)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, metrics.pageTopPadding)
        .padding(.bottom, 22)
    }

    private func blocos(_ proxy: ScrollViewProxy) -> some View {
        _ = volta
        let mesas = m.comHora
        let agora = canal.agora()
        let presos = m.presos(mesas)
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(mesas.enumerated()), id: \.element.id) { i, mesa in
                // Bloco inteiro já passou: some.
                if mesa.itens.isEmpty || mesa.itens.contains(where: { $0.item.b > agora }) {
                    CanalMesaView(m: m, mesa: mesa, i: i,
                                  antes: mesas.prefix(i).reduce(0) { $0 + $1.itens.count },
                                  presos: presos, ultima: i == mesas.count - 1, agora: agora,
                                  foco: $foco) {
                        m.escolher(i)
                        withAnimation(reduceMotion ? nil : Animation.otaEase(0.45)) {
                            proxy.scrollTo(CanalProgramarView.bandeja, anchor: .top)
                        }
                    }
                }
            }
            CanalBotaoCinza(titulo: "Novo bloco") {
                let id = m.novoBloco()
                Task { @MainActor in
                    // O campo precisa existir antes de receber o cursor.
                    try? await Task.sleep(nanoseconds: 80_000_000)
                    foco = id
                }
            }
            .padding(.top, 14)
        }
        .padding(.horizontal, OTALayout.gutter)
    }
}

/// `‹ Canal`.
private struct CanalVoltar: View {
    let titulo: String
    let acao: () -> Void

    var body: some View {
        OTALinkButton(titulo, icon: .back, action: acao)
    }
}

// MARK: - Um bloco

private struct CanalMesaView: View {
    @ObservedObject var m: CanalProgramaModel
    let mesa: CanalMesa
    let i: Int
    /// Quantos títulos há antes deste bloco.
    let antes: Int
    let presos: Int
    let ultima: Bool
    let agora: Double
    let foco: FocusState<UUID?>.Binding
    let escolher: () -> Void

    var body: some View {
        let escolhido = i == m.sel
        VStack(alignment: .leading, spacing: 2) {
            if i > 0 {
                Color.linha.frame(height: 1).padding(.bottom, 16)
            }
            if let ini = mesa.itens.first(where: { $0.item.b > agora }) {
                Text(CanalConta.hora(ini.item.a))
                    .font(.ui(15, .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.cinza)
            }
            HStack(spacing: 12) {
                CanalNomeCampo(id: mesa.id, nome: mesa.nome, foco: foco) { m.renomear(mesa.id, $0) }
                CanalBotaoPequeno(titulo: escolhido ? "Recebe os próximos" : "Adicionar aqui",
                                  branco: escolhido, acao: escolher)
                    .accessibilityAddTraits(escolhido ? .isSelected : [])
            }
            .padding(.bottom, 10)
            linhas
        }
        .padding(.vertical, 9)
    }

    @ViewBuilder
    private var linhas: some View {
        if mesa.itens.isEmpty {
            Text("Escolha um título da biblioteca.")
                .font(.ui(15))
                .foregroundStyle(Color.cinza)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(mesa.itens.enumerated()), id: \.element.id) { j, p in
                    if p.item.b > agora {
                        CanalPecaLinha(peca: p, noAr: p.item.a <= agora,
                                       podeSubir: podeSubir(j), podeDescer: podeDescer(j),
                                       subir: { m.mover(i, j, -1) },
                                       descer: { m.mover(i, j, 1) },
                                       tirar: { m.tirar(i, j) })
                    }
                }
            }
        }
    }

    private func podeSubir(_ j: Int) -> Bool {
        !(antes + j <= presos && (j > 0 || i == 0))
    }

    private func podeDescer(_ j: Int) -> Bool {
        !(ultima && j == mesa.itens.count - 1)
    }
}

/// Nome do bloco: grava ao sair do campo.
private struct CanalNomeCampo: View {
    let id: UUID
    let nome: String
    let foco: FocusState<UUID?>.Binding
    let gravar: (String) -> Void

    @State private var texto = ""

    private var editando: Bool { foco.wrappedValue == id }

    var body: some View {
        TextField("", text: $texto)
            .font(.ui(18, .bold))
            .foregroundStyle(Color.gelo)
            .focused(foco, equals: id)
            .submitLabel(.done)
            .autocorrectionDisabled(true)
            .padding(.horizontal, 10)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 9, style: .circular).fill(editando ? Color.breu3 : Color.clear))
            .padding(.leading, -10)
            .accessibilityLabel("Nome do bloco")
            .onAppear { texto = nome }
            .onChange(of: nome) { _, novo in
                if !editando { texto = novo }
            }
            .onChange(of: texto) { _, novo in
                if novo.count > 60 { texto = String(novo.prefix(60)) }
            }
            .onChange(of: editando) { _, agora in
                guard !agora else { return }
                gravar(texto)
                if texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { texto = "Sem nome" }
            }
    }
}

private struct CanalPecaLinha: View {
    let peca: CanalPeca
    let noAr: Bool
    let podeSubir: Bool
    let podeDescer: Bool
    let subir: () -> Void
    let descer: () -> Void
    let tirar: () -> Void

    @EnvironmentObject private var canal: CanalStore

    var body: some View {
        let x = peca.item
        HStack(spacing: 10) {
            CanalQuadro(url: canal.imagem(x.quadro, 240), largura: 72, raio: 8)
            VStack(alignment: .leading, spacing: 1) {
                Text(x.nome)
                    .font(.ui(15, .semibold))
                    .foregroundStyle(Color.gelo)
                    .fixedSize(horizontal: false, vertical: true)
                Text(peca.fora ? "Não cabe neste dia" : CanalConta.hora(x.a) + " às " + CanalConta.hora(x.b))
                    .font(.ui(13))
                    .monospacedDigit()
                    .foregroundStyle(Color.cinza)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if noAr {
                CanalNoAr(texto: "No ar")
            } else {
                HStack(spacing: 0) {
                    mini(.chev, -90, "Subir " + x.nome, podeSubir, subir)
                    mini(.chev, 90, "Descer " + x.nome, podeDescer, descer)
                    mini(.close, 0, "Tirar " + x.nome, true, tirar)
                }
            }
        }
        .opacity(peca.fora ? 0.45 : 1)
    }

    private func mini(_ icone: OTAGlyph, _ giro: Double, _ rotulo: String, _ pode: Bool,
                      _ acao: @escaping () -> Void) -> some View {
        Button(action: acao) {
            OTAIcon(icone, size: 19)
                .rotationEffect(.degrees(giro))
                .foregroundStyle(Color.cinza)
                .frame(width: 36, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressIcon)
        .disabled(!pode)
        .opacity(pode ? 1 : 0.25)
        .accessibilityLabel(rotulo)
    }
}

// MARK: - Sua biblioteca

private struct CanalBandeja: View {
    @ObservedObject var m: CanalProgramaModel

    private let colunas = [GridItem(.flexible(), spacing: 12, alignment: .top),
                           GridItem(.flexible(), spacing: 12, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Sua biblioteca")
                .font(.ui(20, .bold))
                .foregroundStyle(Color.gelo)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
            Text("Toque para pôr em “" + m.nomeEscolhido + "”.")
                .font(.ui(15))
                .foregroundStyle(Color.cinza)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 14)
            campo
            conteudo
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var campo: some View {
        TextField("", text: $m.busca, prompt: Text("Procurar").foregroundStyle(Color(rgba: 238, 240, 248, 0.45)))
            .font(.ui(16, .medium))
            .foregroundStyle(Color.gelo)
            .submitLabel(.search)
            .autocorrectionDisabled(true)
            .padding(.horizontal, 16)
            .frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .circular).fill(Color.breu3))
            .accessibilityLabel("Procurar na biblioteca")
            .onChange(of: m.busca) { _, _ in m.serie = nil }
    }

    @ViewBuilder
    private var conteudo: some View {
        if let acervo = m.acervo {
            if let s = acervo.series.first(where: { $0.id == m.serie }) {
                CanalVoltar(titulo: s.nome) { m.serie = nil }
                    .padding(.top, 12)
                episodios(s)
            } else {
                biblioteca(acervo)
            }
        } else if m.acervoFalhou {
            OTALinkButton("Tentar de novo") { m.lerAcervo() }
                .padding(.top, 16)
        } else {
            PlayerSpinner(reduceMotion: false)
                .frame(maxWidth: .infinity)
                .padding(.top, 32)
                .accessibilityElement()
                .accessibilityLabel("Carregando")
        }
    }

    private func episodios(_ s: CanalSerie) -> some View {
        LazyVGrid(columns: colunas, alignment: .leading, spacing: 16) {
            ForEach(s.eps) { x in
                CanalTile(caminho: x.quadro ?? x.fundo, nome: x.titulo,
                          linha: (x.numero.map { $0 + " · " } ?? "") + OTAFormat.runtime(x.dur),
                          rotulo: "Pôr " + x.nome) { m.por(x) }
            }
        }
        .padding(.top, 16)
    }

    @ViewBuilder
    private func biblioteca(_ acervo: CanalAcervo) -> some View {
        let q = OTAText.norm(m.busca)
        let series = acervo.series.filter { q.isEmpty || OTAText.norm($0.nome).contains(q) }
        let filmes = acervo.filmes.filter { q.isEmpty || OTAText.norm($0.titulo).contains(q) }
        if series.isEmpty && filmes.isEmpty {
            Text("Nada com esse nome na biblioteca.")
                .font(.ui(15))
                .foregroundStyle(Color.cinza)
                .padding(.top, 16)
        } else {
            LazyVGrid(columns: colunas, alignment: .leading, spacing: 16) {
                ForEach(series) { s in
                    CanalTile(caminho: s.fundo, nome: s.nome,
                              linha: OTAFormat.plural(s.eps.count, "episódio", "episódios"),
                              rotulo: "Ver episódios de " + s.nome) { m.serie = s.id }
                }
                ForEach(filmes) { x in
                    CanalTile(caminho: x.quadro ?? x.fundo, nome: x.titulo,
                              linha: OTAFormat.runtime(x.dur),
                              rotulo: "Pôr " + x.titulo) { m.por(x) }
                }
            }
            .padding(.top, 16)
        }
    }
}

private struct CanalTile: View {
    let caminho: String?
    let nome: String
    let linha: String
    let rotulo: String
    let acao: () -> Void

    @EnvironmentObject private var canal: CanalStore

    var body: some View {
        Button(action: acao) {
            VStack(alignment: .leading, spacing: 0) {
                Color.breu3
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .overlay { RemoteImage(url: canal.imagem(caminho, 420)) }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .circular))
                    .overlay(alignment: .bottomTrailing) { mais }
                    .padding(.bottom, 7)
                Text(nome)
                    .font(.ui(14, .semibold))
                    .foregroundStyle(Color.gelo)
                    .lineLimit(1)
                Text(linha)
                    .font(.ui(13))
                    .foregroundStyle(Color.cinza)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressTile)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rotulo)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { acao() }
    }

    private var mais: some View {
        OTAIcon(.plus, size: 18, strokeWidth: 2.6)
            .foregroundStyle(Color.black)
            .frame(width: 28, height: 28)
            .background(Circle().fill(Color.gelo))
            .padding(7)
    }
}

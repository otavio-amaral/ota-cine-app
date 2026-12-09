import SwiftUI
import UIKit

// Telas do Diário de canhotos (spec/recursos.md §5): "Meu diário", o canhoto, o atalho do fim
// da Início, a linha "Na casa" do Detalhe e a folha "E aí?".

// MARK: - Tela "Meu diário"

struct DiarioView: View {
    @EnvironmentObject private var diario: DiarioStore
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics

    var body: some View {
        OTAScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreensPageHeader(title: CasaTexto.meuDiario,
                                  subtitle: diario.totalSessoes > 0 ? CasaTexto.sessoes(diario.totalSessoes) : nil)
                    .padding(.top, metrics.pageTopPadding)

                if diario.carga == .carregando && diario.meses.isEmpty {
                    LoadingSkeleton(kind: .shelf)
                } else if diario.meses.isEmpty {
                    ScreensNoResults(title: CasaTexto.diarioVazio,
                                     message: CasaTexto.diarioVazioTexto,
                                     topPadding: 24,
                                     buttonTitle: CasaTexto.escolherFilme,
                                     action: { router.goHome() })
                } else {
                    VStack(alignment: .leading, spacing: 32) {
                        ForEach(diario.meses) { mes in
                            DiarioMesView(mes: mes)
                        }
                    }
                    .padding(.horizontal, OTALayout.gutter)
                }

                OTAFooter()
                Color.clear.frame(height: metrics.contentBottomPadding)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .otaPageFadeIn()
        }
        .task {
            await diario.carregarDiario()
        }
    }
}

/// "Dezembro de 2026 · 7 sessões", os canhotos e os marcos do mês (uma linha cada).
struct DiarioMesView: View {
    let mes: DiarioMes

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            (Text(mes.titulo) + Text(" · " + CasaTexto.sessoes(mes.canhotos.count)).foregroundColor(Color.cinza))
                .font(.ui(19, .bold))
                .tracking(-0.19)
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
            ForEach(mes.canhotos) { c in
                DiarioCanhotoView(canhoto: c)
            }
            ForEach(mes.marcos) { m in
                HStack(spacing: 8) {
                    CasaIcone(forma: .marco, size: 16)
                        .foregroundStyle(Color.vermelho)
                    Text(m.texto)
                        .font(.ui(14, .semibold))
                        .foregroundStyle(Color.cinza)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - Canhoto

/// Ingresso: pôster recortado à esquerda, picote, título, "sáb, 5 dez · 21:40",
/// "SESSÃO Nº 42 · FILA F · POLTRONA 12", estrelas e frase, "com Vi". Bordas serrilhadas.
/// Tocar abre o Detalhe.
struct DiarioCanhotoView: View {
    let canhoto: DiarioCanhoto

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var casa: CasaStore

    private var nomesCom: [String] {
        (canhoto.avaliacao?.com ?? []).compactMap { id in casa.nome(deId: id).map { SessaoTexto.nome($0) } }
    }

    var body: some View {
        let item = canhoto.item
        let quando = CasaData.canhoto(canhoto.quando)
        let lugar = CasaTexto.lugar(numero: canhoto.numero, fila: canhoto.fila, poltrona: canhoto.poltrona)
        let r = canhoto.avaliacao
        let com = nomesCom
        Button {
            router.openMovie(item.id)
        } label: {
            HStack(spacing: 0) {
                ZStack {
                    Color.breu3
                    RemoteImage(url: session.client?.primaryURL(item, maxWidth: 240))
                }
                .frame(width: 76)
                .frame(maxHeight: .infinity)
                .clipped()

                CanhotoPicote()
                    .stroke(Color.gelo.opacity(0.2), style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)

                VStack(alignment: .leading, spacing: 3) {
                    Text(OTAText.nobrName(item.name))
                        .font(.ui(16, .bold))
                        .foregroundStyle(Color.gelo)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(quando)
                        .font(.ui(13, .semibold))
                        .foregroundStyle(Color.cinza)
                    Text(lugar.uppercased())
                        .font(.mono(11, .medium))
                        .tracking(11 * 0.02)
                        .foregroundStyle(Color.gelo.opacity(0.78))
                        .lineLimit(2)
                        .padding(.top, 5)
                    if let r, r.estrelas != nil || r.frase != nil {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            if let n = r.estrelas {
                                CasaEstrelas(n: n, size: 13)
                            }
                            if let f = r.frase {
                                Text(CasaTexto.frase(f))
                                    .font(.ui(14))
                                    .italic()
                                    .foregroundStyle(Color.gelo.opacity(0.86))
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .padding(.top, 3)
                    }
                    if !com.isEmpty {
                        Text(CasaTexto.com(com))
                            .font(.ui(13, .semibold))
                            .foregroundStyle(Color.cinza)
                            .lineLimit(1)
                    }
                }
                .padding(.top, 10)
                .padding(.bottom, 10)
                .padding(.leading, 13)
                .padding(.trailing, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: 118)
            .background(
                LinearGradient(colors: [Color(hex: 0x2B2124), Color.breu2], startPoint: .leading, endPoint: .trailing)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .circular)
                    .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .circular))
            .mask { CanhotoSerra() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressPoster)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rotulo(quando: quando, lugar: lugar, com: com))
        .accessibilityAddTraits(.isButton)
    }

    private func rotulo(quando: String, lugar: String, com: [String]) -> String {
        var partes = [canhoto.item.name, quando, lugar]
        if let n = canhoto.avaliacao?.estrelas { partes.append(CasaTexto.estrelasRotulo(n)) }
        if let f = canhoto.avaliacao?.frase { partes.append(CasaTexto.frase(f)) }
        if !com.isEmpty { partes.append(CasaTexto.com(com)) }
        return partes.joined(separator: ", ")
    }
}

/// Picote entre o pôster e o texto (linha vertical tracejada).
private struct CanhotoPicote: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return p
    }
}

/// Máscara do papel: meias-luas de 4,5 pt a cada 12,6 pt nas duas laterais.
private struct CanhotoSerra: View {
    var raio: CGFloat = 4.5

    var body: some View {
        GeometryReader { g in
            let passo = raio * 2.8
            let n = max(1, Int(g.size.height / passo))
            let sobra = (g.size.height - CGFloat(n) * passo) / 2
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.black)
                ForEach(0..<n, id: \.self) { i in
                    Circle()
                        .fill(Color.black)
                        .frame(width: raio * 2, height: raio * 2)
                        .position(x: 0, y: sobra + passo * (CGFloat(i) + 0.5))
                        .blendMode(.destinationOut)
                    Circle()
                        .fill(Color.black)
                        .frame(width: raio * 2, height: raio * 2)
                        .position(x: g.size.width, y: sobra + passo * (CGFloat(i) + 0.5))
                        .blendMode(.destinationOut)
                }
            }
            .compositingGroup()
        }
    }
}

// MARK: - Atalho no fim da Início

/// "Meu diário" logo antes do rodapé da Início (no iPhone, além do menu do avatar).
struct DiarioAtalho: View {
    @EnvironmentObject private var router: Router

    var body: some View {
        Button {
            router.push(.diario)
        } label: {
            HStack(spacing: 12) {
                CasaIcone(forma: .marco, size: 20)
                    .foregroundStyle(Color.vermelho)
                Text(CasaTexto.meuDiario)
                    .font(.ui(17, .bold))
                    .foregroundStyle(Color.gelo)
                Spacer(minLength: 0)
                OTAIcon(.chev, size: 18, strokeWidth: 2.4)
                    .foregroundStyle(Color.cinza)
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .background(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular).fill(Color.breu3))
            .overlay(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular).strokeBorder(Color.linha, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular))
        }
        .buttonStyle(.pressTile)
        .accessibilityLabel(CasaTexto.meuDiario)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, 32)
    }
}

// MARK: - "Na casa" (Detalhe, abaixo da sinopse)

/// Já avaliou: as avaliações das outras pessoas (inicial, estrelas, frase). Não avaliou e há
/// avaliações: "2 pessoas avaliaram · avalie para ver", que abre a folha "E aí?".
struct DiarioNaCasa: View {
    let item: BaseItem

    @EnvironmentObject private var diario: DiarioStore

    var body: some View {
        if let r = diario.filme(item) {
            if r.revelado {
                let outras = r.outras.filter { $0.estrelas != nil || $0.frase != nil }
                if !outras.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        titulo
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(outras.enumerated()), id: \.offset) { _, o in
                                linha(o)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if r.contagem > 0 {
                VStack(alignment: .leading, spacing: 8) {
                    titulo
                    OTALinkButton(CasaTexto.avalieParaVer(r.contagem)) {
                        diario.abrirFolha(item)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var titulo: some View {
        Text(CasaTexto.naCasa.uppercased())
            .font(.ui(12, .bold))
            .tracking(12 * 0.14)
            .foregroundStyle(Color.cinza)
            .accessibilityAddTraits(.isHeader)
    }

    private func linha(_ o: CasaAvaliacaoOutra) -> some View {
        let nome = CasaTexto.nome(o.de?.nome)
        return HStack(alignment: .center, spacing: 10) {
            ZStack {
                Circle().fill(Color.breu3)
                Circle().strokeBorder(Color.linha, lineWidth: 1)
                Text(SessaoAvatar.iniciais(nome))
                    .font(.ui(13, .bold))
                    .foregroundStyle(Color.gelo)
            }
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(nome)
                        .font(.ui(15, .semibold))
                        .foregroundStyle(Color.gelo)
                    if let n = o.estrelas {
                        CasaEstrelas(n: n, size: 14)
                    }
                }
                if let f = o.frase {
                    Text(CasaTexto.frase(f))
                        .font(.ui(14))
                        .italic()
                        .foregroundStyle(Color.gelo82)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Folha "E aí?"

/// Folha baixa: 5 estrelas, "Com quem?" (pílulas com as pessoas), "Uma frase (opcional)",
/// Salvar e Agora não. Ao salvar com estrelas, mostra as avaliações das outras pessoas
/// ("Vi deu ★★★★★: 'chorei no final'") ou "Você é a primeira pessoa a avaliar."
struct DiarioEaiSheet: View {
    let item: BaseItem

    @EnvironmentObject private var diario: DiarioStore
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var comunidade: ComunidadeStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var estrelas: Int?
    @State private var com: Set<String> = []
    @State private var frase = ""
    @State private var salvando = false
    @State private var erro: String?
    @State private var revelado = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(CasaTexto.eai)
                    .font(.ui(34, .heavy))
                    .tracking(-0.68)
                    .foregroundStyle(Color.gelo)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 28)
                Text(item.name)
                    .font(.ui(15, .semibold))
                    .foregroundStyle(Color.cinza)
                    .lineLimit(1)
                    .padding(.top, 4)

                if revelado {
                    revelacao
                } else {
                    formulario
                }
            }
            .padding(.horizontal, OTALayout.gutter)
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu2.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
        .onChange(of: frase) { _, novo in
            if novo.count > 140 { frase = String(novo.prefix(140)) }
        }
    }

    // MARK: Formulário

    private var formulario: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 2) {
                ForEach(1...5, id: \.self) { n in
                    Button {
                        estrelas = n
                    } label: {
                        Text("★")
                            .font(.system(size: 34))
                            .foregroundStyle((estrelas ?? 0) >= n ? Color.gelo : Color.gelo.opacity(0.24))
                            .frame(width: 52, height: 52)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressRound)
                    .accessibilityLabel(CasaTexto.estrelasRotulo(n))
                    .accessibilityAddTraits(estrelas == n ? .isSelected : [])
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 8)
            .animation(reduceMotion ? nil : .otaSpring(0.3), value: estrelas)

            if !casa.pessoas.isEmpty {
                Text(CasaTexto.comQuem)
                    .font(.ui(13, .semibold))
                    .foregroundStyle(Color.cinza)
                    .padding(.top, 4)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(casa.pessoas) { p in
                            pilula(p)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .padding(.top, 6)
                .padding(.bottom, 6)
            }

            TextField("", text: $frase, prompt: Text(CasaTexto.umaFrase).foregroundColor(Color.gelo.opacity(0.4)))
                .font(.ui(16))
                .foregroundStyle(Color.gelo)
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .circular).fill(Color(rgba: 14, 11, 12, 0.55))
                        RoundedRectangle(cornerRadius: 12, style: .circular)
                            .strokeBorder(Color.gelo.opacity(0.16), lineWidth: 1.5)
                    }
                )
                .accessibilityLabel(CasaTexto.umaFrase)
                .padding(.top, 8)

            if let erro {
                Text(erro)
                    .font(.ui(14, .semibold))
                    .foregroundStyle(Color.vermelho)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }

            HStack(spacing: 22) {
                Spacer(minLength: 0)
                OTALinkButton(CasaTexto.agoraNao) { dismiss() }
                OTAButton(CasaTexto.salvar, kind: .white) { salvar() }
                    .disabled(salvando)
                    .opacity(salvando ? 0.6 : 1)
            }
            .padding(.top, 18)
        }
    }

    private func pilula(_ p: CasaPessoa) -> some View {
        let on = com.contains(p.id)
        return Button {
            if on { com.remove(p.id) } else { com.insert(p.id) }
        } label: {
            Text(SessaoTexto.nome(p.nome))
                .font(.ui(14, .semibold))
                .foregroundStyle(on ? Color.black : Color.gelo)
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: 36)
                .background(Capsule().fill(on ? Color.gelo : Color.otaFill))
                .contentShape(Capsule())
        }
        .buttonStyle(.pressPill)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func salvar() {
        let texto = frase.trimmingCharacters(in: .whitespacesAndNewlines)
        if estrelas == nil && texto.isEmpty && com.isEmpty {
            dismiss()
            return
        }
        erro = nil
        salvando = true
        let alvo = item
        let n = estrelas
        let ids = Array(com).sorted()
        Task { @MainActor in
            let ok = await diario.avaliar(item: alvo, estrelas: n, com: ids, frase: texto)
            salvando = false
            guard ok else {
                erro = CasaTexto.naoGuardou
                return
            }
            // A Comunidade (Detalhe, feed, meu perfil) vê a avaliação nova.
            let loja = comunidade
            Task { await loja.atualizouResenha(alvo.movieKey) }
            if n == nil {
                dismiss()
                return
            }
            if reduceMotion {
                revelado = true
            } else {
                withAnimation(.otaEase(0.3)) { revelado = true }
            }
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: textoRevelacao())
            }
        }
    }

    /// "Escrever mais": fecha o "E aí?" e abre a folha "Escrever resenha" do mesmo filme.
    private func escreverMais() {
        let filme = item
        let loja = comunidade
        dismiss()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 600_000_000)
            loja.abrirEscrita(filme)
        }
    }

    // MARK: Revelação

    private var outras: [CasaAvaliacaoOutra] {
        (diario.filme(item)?.outras ?? []).filter { $0.estrelas != nil || $0.frase != nil }
    }

    private var revelacao: some View {
        VStack(alignment: .leading, spacing: 0) {
            let lista = outras
            if lista.isEmpty {
                Text(CasaTexto.primeira)
                    .font(.ui(16))
                    .foregroundStyle(Color.gelo)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(lista.enumerated()), id: \.offset) { _, o in
                        linhaOutra(o)
                            .font(.ui(16))
                            .foregroundStyle(Color.gelo)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(rotuloOutra(o))
                    }
                }
                .padding(.top, 16)
            }
            HStack(spacing: 22) {
                // Comunidade (recursos.md §11.4): continua na folha "Escrever resenha".
                if comunidade.disponivel {
                    OTALinkButton(ComunidadeTexto.escreverMais, weight: .bold) { escreverMais() }
                }
                Spacer(minLength: 0)
                OTAButton(CasaTexto.entendi, kind: .white) { dismiss() }
            }
            .padding(.top, 22)
        }
    }

    /// "Vi deu ★★★★★: 'chorei no final'".
    private func linhaOutra(_ o: CasaAvaliacaoOutra) -> Text {
        var t = Text(CasaTexto.nome(o.de?.nome)).fontWeight(.bold)
        if let n = o.estrelas {
            let cheias = max(0, min(5, n))
            t = t + Text(" deu ")
                + Text(String(repeating: "★", count: cheias))
                + Text(String(repeating: "★", count: 5 - cheias)).foregroundColor(Color.gelo.opacity(0.26))
        }
        if let f = o.frase {
            t = t + Text(": " + CasaTexto.frase(f))
        }
        return t
    }

    private func rotuloOutra(_ o: CasaAvaliacaoOutra) -> String {
        var s = CasaTexto.nome(o.de?.nome)
        if let n = o.estrelas { s += " deu " + CasaTexto.estrelasRotulo(n) }
        if let f = o.frase { s += ": " + CasaTexto.frase(f) }
        return s
    }

    private func textoRevelacao() -> String {
        let lista = outras
        if lista.isEmpty { return CasaTexto.primeira }
        return lista.map { rotuloOutra($0) }.joined(separator: ". ")
    }
}

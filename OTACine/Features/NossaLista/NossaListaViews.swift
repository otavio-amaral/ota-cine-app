import SwiftUI
import UIKit

// Telas da Nossa lista (spec/recursos.md §8): o botão de dois corações do Detalhe, a folha
// "Com quem?", a prateleira "Nossa lista · com Vi" da Início e a folha do "Sem trapaça".

// MARK: - Ícone de dois corações (o `ICON_DUPLO` do site)

/// viewBox 24×24, traço 2,2. Na lista, o primeiro coração fica cheio.
struct NossaListaIcone: View {
    let cheio: Bool
    var size: CGFloat = 24
    /// Cor do coração cheio (nil = a cor do traço).
    var corDoCheio: Color? = nil

    private static let viewBox = CGRect(x: 0, y: 0, width: 24, height: 24)
    private static let coracao = "M9 19.5S3 15.8 3 11.2a3.1 3.1 0 0 1 6-1.6 3.1 3.1 0 0 1 6 1.6c0 4.6-6 8.3-6 8.3z"
    private static let segundo = "M14.6 6.2a3 3 0 0 1 5.9 1.1c0 2.7-2.3 4.9-4 6.1"

    var body: some View {
        let style = StrokeStyle(lineWidth: 2.2 * size / 24, lineCap: .round, lineJoin: .round)
        ZStack {
            if cheio {
                if let corDoCheio {
                    SVGShape(path: Self.coracao, viewBox: Self.viewBox)
                        .fill(corDoCheio)
                } else {
                    SVGShape(path: Self.coracao, viewBox: Self.viewBox)
                        .fill(style: FillStyle())
                }
            }
            SVGShape(path: Self.coracao, viewBox: Self.viewBox)
                .stroke(style: style)
            SVGShape(path: Self.segundo, viewBox: Self.viewBox)
                .stroke(style: style)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Fileira de ações apertada

extension View {
    /// Celular estreito com o botão da Nossa lista (como o site em até 420 px): os círculos de 50
    /// viram 42 (o desenho encolhe junto), para a fileira de ações continuar numa linha só.
    @ViewBuilder
    func nossaListaCompacta(_ compacta: Bool) -> some View {
        if compacta {
            self.scaleEffect(0.84).frame(width: 42, height: 42)
        } else {
            self
        }
    }
}

// MARK: - Botão "＋ Nossa lista" (Detalhe)

/// O mesmo círculo de 50 do ＋, do olho e do "Assistir com…", com os dois corações. Com mais de
/// uma pessoa na casa, abre o "Com quem?"; com uma só, liga/desliga na hora.
struct NossaListaBotao: View {
    let item: BaseItem

    @EnvironmentObject private var nossa: NossaListaStore
    @EnvironmentObject private var casa: CasaStore
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var comQuem = false
    @State private var tickScale: CGFloat = 1

    init(item: BaseItem) {
        self.item = item
    }

    var body: some View {
        let nomes = nossa.nomesCom(item)
        let on = !nomes.isEmpty
        Button {
            if nossa.tocarBotao(item) { comQuem = true }
        } label: {
            ZStack {
                if reduceTransparency {
                    Circle().fill(Color(rgba: 60, 52, 55, 0.9))
                } else {
                    BackdropBlur(radius: 16, saturation: 1.5).clipShape(Circle())
                    Circle().fill(Color(rgba: 238, 240, 248, 0.17))
                }
                // Na lista: tinta vermelha no círculo, borda vermelha e o coração cheio em
                // vermelho (o estado também vai no VoiceOver, não só na cor).
                if on {
                    Circle().fill(Color.vermelho.opacity(0.24))
                    Circle().strokeBorder(Color.vermelho.opacity(0.75), lineWidth: 1.5)
                }
                NossaListaIcone(cheio: on, size: 24, corDoCheio: on ? Color.vermelho : nil)
                    .scaleEffect(tickScale)
            }
            .foregroundStyle(Color.gelo)
            .frame(width: 50, height: 50)
            .contentShape(Circle())
        }
        .buttonStyle(.pressRound)
        .accessibilityLabel(NossaListaTexto.rotulo)
        .accessibilityValue(on ? NossaListaTexto.na(nomes) : "")
        .accessibilityAddTraits(on ? .isSelected : [])
        .onChange(of: on) { _, isOn in
            if isOn { playTick() }
        }
        .sheet(isPresented: $comQuem) {
            NossaListaComQuemSheet(item: item)
                .environmentObject(nossa)
                .environmentObject(casa)
        }
        .task {
            // Capturas (`-OTADemoCasa comquem`): o "Com quem?" já aberto.
            if DemoMode.config?.casaDemo == "comquem", casa.pessoas.count > 1, !comQuem {
                try? await Task.sleep(nanoseconds: 500_000_000)
                comQuem = true
            }
        }
    }

    /// `tick .35s spring` quando o coração enche.
    private func playTick() {
        guard !reduceMotion else {
            tickScale = 1
            return
        }
        tickScale = 0.4
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 16_000_000)
            withAnimation(.otaSpring(0.35)) { tickScale = 1 }
        }
    }
}

// MARK: - Folha "Com quem?"

/// As pessoas da casa; cada uma liga/desliga o filme na Nossa lista com ela (o tique marca quem
/// já está). "Pronto" fecha.
struct NossaListaComQuemSheet: View {
    let item: BaseItem

    @EnvironmentObject private var nossa: NossaListaStore
    @EnvironmentObject private var casa: CasaStore
    @Environment(\.dismiss) private var dismiss
    @State private var erro: String?

    init(item: BaseItem) {
        self.item = item
    }

    var body: some View {
        let pessoas = casa.pessoas
        VStack(alignment: .leading, spacing: 0) {
            Text(NossaListaTexto.comQuem)
                .font(.ui(20, .bold))
                .tracking(-0.24)
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 28)
                .padding(.horizontal, OTALayout.gutter)
            // Títulos compridos quebram em até duas linhas em vez de cortar.
            Text(NossaListaTexto.subtitulo(item.name))
                .font(.ui(15, .semibold))
                .foregroundStyle(Color.cinza)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
                .padding(.horizontal, OTALayout.gutter)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(pessoas) { pessoa in
                        linha(pessoa)
                        if pessoa.id != pessoas.last?.id {
                            Rectangle()
                                .fill(Color.linha)
                                .frame(height: 1)
                                .padding(.leading, OTALayout.gutter + 58)
                                .padding(.trailing, OTALayout.gutter)
                        }
                    }
                }
                .padding(.top, 12)
            }

            if let erro {
                Text(erro)
                    .font(.ui(14, .semibold))
                    .foregroundStyle(Color.vermelho)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, OTALayout.gutter)
                    .padding(.top, 6)
            }

            OTAButton(NossaListaTexto.pronto, kind: .white, width: .infinity) {
                dismiss()
            }
            .padding(.horizontal, OTALayout.gutter)
            .padding(.top, 14)
            .padding(.bottom, 20)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu2.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
    }

    private func linha(_ pessoa: CasaPessoa) -> some View {
        let on = nossa.naLista(item, com: pessoa)
        let ocupada = nossa.mudando.contains(pessoa.id)
        let nome = CasaTexto.nome(pessoa.nome)
        return Button {
            erro = nil
            let alvo = item
            Task { @MainActor in
                if let e = await nossa.alternarNaFolha(alvo, com: pessoa) {
                    erro = e
                    if UIAccessibility.isVoiceOverRunning {
                        UIAccessibility.post(notification: .announcement, argument: e)
                    }
                }
            }
        } label: {
            HStack(spacing: 14) {
                SessaoAvatar(nome: nome, size: 44)
                Text(nome)
                    .font(.ui(17, .semibold))
                    .foregroundStyle(Color.gelo)
                    .lineLimit(1)
                Spacer(minLength: 0)
                // `.comquem__ok`: o estado não fica só na cor (o tique aparece).
                ZStack {
                    if on {
                        Circle().fill(Color.vermelho)
                        OTAIcon(.check, size: 15, strokeWidth: 2.8)
                            .foregroundStyle(Color.gelo)
                    } else {
                        Circle().strokeBorder(Color.gelo.opacity(0.3), lineWidth: 1.5)
                    }
                }
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, OTALayout.gutter)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressBtn)
        .disabled(ocupada)
        .opacity(ocupada ? 0.6 : 1)
        .accessibilityLabel(nome)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Início: "Nossa lista · com Vi" (depois de Minha lista)

/// Uma prateleira por pessoa com quem há Nossa lista. Sem lista (ou sem a API), nada aparece.
struct NossaListaPrateleiras: View {
    @EnvironmentObject private var nossa: NossaListaStore
    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.metrics) private var metrics

    var body: some View {
        // Filmes e séries (`homeAfterList` com `movies.concat(series)` do web v35, T12).
        let lista = nossa.prateleiras(library.moviesAndSeries)
        let pw = metrics.posterWidth
        ForEach(lista) { p in
            Shelf(NossaListaTexto.prateleira(p.nome), items: p.itens, itemWidth: pw) { m in
                NossaListaCartao(item: m, pessoa: p.pessoa, nome: p.nome,
                                 segundos: p.segundos[m.id] ?? 0, width: pw)
            }
        }
    }
}

/// Cartaz da Nossa lista: tocar abre a Sessão a dois com a pessoa, do progresso conjunto. A barra
/// é a do progresso conjunto e, embaixo, "Juntos · paramos em 1:12".
struct NossaListaCartao: View {
    let item: BaseItem
    let pessoa: CasaPessoa
    let nome: String
    let segundos: Double
    let width: CGFloat

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var nossa: NossaListaStore
    @EnvironmentObject private var sessao: SessaoStore
    @EnvironmentObject private var chegou: ChegouStore
    @State private var failedURL: URL?

    init(item: BaseItem, pessoa: CasaPessoa, nome: String, segundos: Double, width: CGFloat) {
        self.item = item
        self.pessoa = pessoa
        self.nome = nome
        self.segundos = segundos
        self.width = width
    }

    var body: some View {
        let linha: String? = segundos > 0 ? NossaListaTexto.juntos(segundos) : nil
        let faixa = chegou.faixa(item)
        VStack(alignment: .leading, spacing: 8) {
            Button {
                nossa.abrirSessao(item, com: pessoa)
            } label: {
                art(faixa: faixa)
            }
            .buttonStyle(.pressPoster)
            .disabled(sessao.ocupado)
            .opacity(sessao.ocupado ? 0.6 : 1)
            .accessibilityLabel(rotulo(linha: linha, faixa: faixa))

            if let linha {
                Text(linha)
                    .font(.ui(13, .semibold))
                    .foregroundStyle(Color.gelo.opacity(0.85))
                    .lineLimit(2)
                    .lineHeight(1.3, fontSize: 13)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
                    .frame(width: width, alignment: .leading)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: width, alignment: .topLeading)
    }

    /// "Duna, assistir com Vi, Juntos · paramos em 1:12, novo na Cápsula".
    private func rotulo(linha: String?, faixa: ChegouStore.Faixa?) -> String {
        var out = item.name + ", " + NossaListaTexto.assistirCom(nome)
        if let linha { out += ", " + linha }
        if let faixa { out += ", " + faixa.rotulo }
        return out
    }

    private func art(faixa: ChegouStore.Faixa?) -> some View {
        let shape = RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular)
        let url = session.client?.primaryURL(item)
        let dur = item.runtimeSec
        let pct = segundos > 0 && dur > 0 ? min(100, segundos / dur * 100) : 0
        return ZStack {
            CSSLinearGradient(angle: 160, stops: [
                .init(color: Color.breu3, location: 0),
                .init(color: Color.breu2, location: 1),
            ])
            if let url {
                RemoteImage(url: url, mode: .fill(.center), fade: 0.5, curve: Animation.cssEase,
                            onFailure: { failedURL = url })
            }
            if url == nil || failedURL == url {
                Text(item.name)
                    .font(.ui(15, .bold))
                    .lineHeight(1.25, fontSize: 15)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color.gelo)
                    .padding(12)
            }
            if pct > 0 {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    OTAProgressBar(pct: pct)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                }
            }
            if let faixa {
                ChegouFaixaCartaz(faixa: faixa)
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        .cardShadow()
        .onChange(of: url) { _, _ in failedURL = nil }
    }
}

// MARK: - "Sem trapaça"

/// Folha baixa (a mesma do "Você dormiu em…"): "Esse é da Nossa lista. Assistir sem Vi?" com
/// "Chamar Vi" (abre a Sessão a dois), "Assistir mesmo assim" e Cancelar. Fechar = Cancelar.
struct NossaListaTrapacaSheet: View {
    let trapaca: NossaListaStore.Trapaca

    @EnvironmentObject private var nossa: NossaListaStore
    @AccessibilityFocusState private var tituloFocado: Bool

    init(trapaca: NossaListaStore.Trapaca) {
        self.trapaca = trapaca
    }

    var body: some View {
        let nomes = trapaca.pessoas.map { CasaTexto.nome($0.nome) }
        let extra = CGFloat(max(0, trapaca.pessoas.count - 1)) * 58
        VStack(alignment: .leading, spacing: 0) {
            Text(NossaListaTexto.trapaca(NossaListaTexto.juntar(nomes)))
                .font(.ui(24, .heavy))
                .tracking(-0.48)
                .foregroundStyle(Color.gelo)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($tituloFocado)
                .padding(.top, 28)
            Text(trapaca.item.name)
                .font(.ui(15, .semibold))
                .foregroundStyle(Color.cinza)
                .lineLimit(1)
                .padding(.top, 4)

            VStack(spacing: 10) {
                ForEach(trapaca.pessoas) { pessoa in
                    botao(NossaListaTexto.chamar(CasaTexto.nome(pessoa.nome)), branco: true) {
                        nossa.escolherTrapaca(.chamar(pessoa))
                    }
                }
                botao(NossaListaTexto.mesmoAssim, branco: false) {
                    nossa.escolherTrapaca(.solo)
                }
                Button {
                    nossa.escolherTrapaca(.cancelar)
                } label: {
                    Text(NossaListaTexto.cancelar)
                        .font(.ui(15, .semibold))
                        .foregroundStyle(Color.gelo)
                        .padding(.vertical, 6)
                        .otaLinkHitArea()
                }
                .buttonStyle(.pressLink)
                .padding(.top, 2)
            }
            .padding(.top, 22)
        }
        .padding(.horizontal, OTALayout.gutter)
        .padding(.bottom, 20)
        .frame(maxWidth: 520, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu2.ignoresSafeArea())
        .presentationDetents([.height(352 + extra)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
        .onAppear {
            guard UIAccessibility.isVoiceOverRunning else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 400_000_000)
                tituloFocado = true
            }
        }
    }

    /// `.sono__acts .btn`: largura toda, 48 de altura, cápsula, 16 pt.
    private func botao(_ titulo: String, branco: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(titulo)
                .font(.ui(16, .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(branco ? Color.black : Color.gelo)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Capsule().fill(branco ? Color.gelo : Color.otaFill))
                .contentShape(Capsule())
        }
        .buttonStyle(.pressBtn)
    }
}

import SwiftUI
import UIKit

// Topo do Detalhe (telas.md §2.3–§2.8): imagem, título (logo ou texto), meta, ações,
// linha de "continuar" e sinopse.

/// `.dhero` no celular: `padding-top: min(118vw, 64svh)`; a imagem fica atrás, do topo até
/// esse valor + 120, e o bloco de informações começa 120 acima do fim dela (gap 14, centralizado).
struct DetailHero: View {
    let item: BaseItem
    let saga: DetailSaga?

    @EnvironmentObject var session: SessionStore
    @EnvironmentObject var playback: PlaybackLauncher
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var router: Router
    /// Chegou na Cápsula (recursos.md §4) e Diário de canhotos (§5).
    @EnvironmentObject var chegou: ChegouStore
    @EnvironmentObject var diario: DiarioStore
    /// Nossa lista (recursos.md §8): o botão de dois corações só existe com a API da casa.
    @EnvironmentObject var casa: CasaStore
    /// Comunidade (recursos.md §11): a seção "Da comunidade" abaixo da sinopse.
    @EnvironmentObject var comunidade: ComunidadeStore
    @Environment(\.metrics) var metrics

    init(item: BaseItem, saga: DetailSaga? = nil) {
        self.item = item
        self.saga = saga
    }

    /// min(118vw, 64svh): 460 num iPhone de 390×844.
    private var mediaTop: CGFloat {
        min(metrics.width * 1.18, metrics.height * 0.64)
    }

    var body: some View {
        let top = mediaTop
        VStack(spacing: 14) {
            DetailTitle(item: item)
            MetaLine(item: item, genres: 2, score: true)
            if let saga {
                sagaLine(saga)
            }
            // "Cópia nova: agora em 1080p · 5.1" (recursos.md §4), por 7 dias depois da troca.
            ChegouCopiaLinha(item: item)
            actions
                .padding(.top, 4)
            if item.hasResume {
                resumeRow
                    .padding(.top, -4)
            }
            // Nota do curador (recursos.md §3): entre os botões e a sinopse.
            NotaCuradorBloco(item: item)
            if let overview = OTAText.nonEmpty(item.overview) {
                DetailOverview(text: overview)
            }
            // "Da comunidade" (recursos.md §11.4) no lugar de "Na casa" (§5.3); sem a Comunidade
            // (servidor antigo), fica o "Na casa"; quem está oculto (§11.0) não vê nenhum dos dois.
            if comunidade.disponivel {
                ComunidadeDaComunidade(item: item)
                    .padding(.top, 10)
            } else if !comunidade.oculta {
                DiarioNaCasa(item: item)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, max(0, top - 120))
        .background(alignment: .top) {
            media(height: top + 120)
        }
        .task(id: item.movieKey) {
            // Abrir o Detalhe tira a faixa "NOVO"/"CÓPIA NOVA" e busca o "Na casa".
            chegou.abriuDetalhe(item)
            await diario.abriuDetalhe(item)
        }
    }

    // MARK: Imagem (.dhero__media)

    private func media(height: CGFloat) -> some View {
        ZStack {
            Color.breu2
            RemoteImage(url: session.client?.wideURL(item, maxWidth: 1920),
                        mode: .fill(UnitPoint(x: 0.5, y: 0.22)),
                        fade: 0.8,
                        curve: Animation.otaEase)
            // linear-gradient(to top, breu 0%, rgba(14,11,12,.9) 18%, rgba(14,11,12,0) 56%)
            LinearGradient(stops: [
                .init(color: Color.breu, location: 0),
                .init(color: Color(rgba: 14, 11, 12, 0.9), location: 0.18),
                .init(color: Color(rgba: 14, 11, 12, 0), location: 0.56),
            ], startPoint: .bottom, endPoint: .top)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Ações (.dhero__actions)

    /// [ Assistir/Continuar (cresce) ] [ ＋/✓ ] [ olho ] [ Assistir com… ]. Sem botão de
    /// transmitir: no iPhone o AirPlay fica só dentro do player. O último é a Sessão a dois
    /// (recursos.md §2.5.1). Com a API da casa entra o "＋ Nossa lista" (§8) depois do ＋; num
    /// celular de até 420 de largura a fileira aperta (círculos de 42, gap 8), como o site.
    private var actions: some View {
        let nossa = casa.temAPI == true
        let compacta = nossa && metrics.width <= 420
        return HStack(spacing: compacta ? 8 : 12) {
            OTAButton(item.hasResume ? "Continuar" : "Assistir", icon: .play, kind: .white, width: .infinity,
                      compact: compacta) {
                playback.play(itemId: item.id, origin: ToastFocus.play(item.id))
            }
            .toastFocusTarget(ToastFocus.play(item.id))
            FavoriteButton(item: item)
                .nossaListaCompacta(compacta)
            if nossa {
                NossaListaBotao(item: item)
                    .nossaListaCompacta(compacta)
            }
            DetailSeenButton(item: item)
                .nossaListaCompacta(compacta)
            SessaoAssistirComButton(item: item)
                .nossaListaCompacta(compacta)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Saga (.dhero__saga)

    /// "[Harry Potter] · Filme 3 de 8": 600 14, gelo 82%, centralizada como a meta. O nome é um
    /// linkbtn (gelo, mesmo tamanho) que abre a coleção, com a área de toque de ~44 pt
    /// (`padding 3px 0; margin -3px 0` + a área invisível do linkbtn); o ponto fica a 55%.
    private func sagaLine(_ saga: DetailSaga) -> some View {
        let c = saga.collection
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Button {
                router.openGrid(.colecao(c.key))
            } label: {
                Text(c.name)
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.center)
                    .otaLinkHitArea(top: 11, bottom: 11)
            }
            .buttonStyle(.pressLink)
            Text(" ")
            Text("·")
                .opacity(0.55)
                .accessibilityHidden(true)
            Text(" Filme \(saga.index + 1) de \(c.items.count)")
                .fixedSize()
        }
        .font(.ui(14, .semibold))
        .foregroundStyle(Color.gelo82)
        .statesLineHeight(1.45, size: 14, weight: .semibold)
        .frame(maxWidth: .infinity)
    }

    // MARK: Continuar (.dhero__resume)

    /// Linha 1: barra (60–160, cresce) + "Faltam 48min" + "Do começo" empurrado para a direita.
    /// Linha 2: "Tirar de Continue assistindo" sozinho, à direita, 6 pt abaixo de "Do começo"
    /// (o row-gap de 6 do web entre as duas caixas de 6 + 6 de padding; as áreas de toque
    /// crescem 3 pt cada uma para dentro desse vão e se encontram no meio, como o `::before`).
    /// 600 14pt, gelo 82%; os links são 600 14pt gelo (o de cima com o ícone de recomeçar, 17).
    private var resumeRow: some View {
        VStack(alignment: .trailing, spacing: 6) {
            resumeLine
            Button {
                library.unresume(item)
            } label: {
                Text("Tirar de Continue assistindo")
                    .font(.ui(14, .semibold))
                    .lineLimit(1)
                    .statesLineHeight(1.45, size: 14, weight: .semibold)
                    .foregroundStyle(Color.gelo)
                    .padding(.vertical, 6)
                    .otaLinkHitArea(top: 3, bottom: 8)
            }
            .buttonStyle(.pressLink)
            .fixedSize()
            .toastFocusTarget(ToastFocus.unresume(item.id))
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var resumeLine: some View {
        HStack(spacing: 12) {
            if item.pct > 0 {
                OTAProgressBar(pct: item.pct)
                    .frame(minWidth: 60, maxWidth: 160)
                    .layoutPriority(1)
            }
            Text(OTAFormat.faltam(item.leftSec))
                .font(.ui(14, .semibold))
                .foregroundStyle(Color.gelo82)
                .lineLimit(1)
                .fixedSize()
            // margin-left: auto (um só gap de 12 antes do link, sem Spacer)
            Button {
                playback.play(itemId: item.id, start: 0, origin: ToastFocus.fromStart(item.id))
            } label: {
                HStack(spacing: 6) {
                    OTAIcon(.restart, size: 17)
                    Text("Do começo")
                        .font(.ui(14, .semibold))
                        .lineLimit(1)
                        .statesLineHeight(1.45, size: 14, weight: .semibold)
                }
                .foregroundStyle(Color.gelo)
                .padding(.vertical, 6)
                .otaLinkHitArea(top: 8, bottom: 3)
            }
            .buttonStyle(.pressLink)
            .fixedSize()
            .toastFocusTarget(ToastFocus.fromStart(item.id))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Título (.dhero__title)

/// Logo (`Logo?maxWidth=820`, até 80vw × 120, centro-embaixo, sombra 0 4 24 preto 45%,
/// fade .6s) ou o nome em 800 32/1.02, -.02em, centralizado.
struct DetailTitle: View {
    let item: BaseItem

    @EnvironmentObject var session: SessionStore
    @Environment(\.metrics) var metrics
    /// Logo que falhou ao carregar: volta para o título em texto (home.md H11).
    @State private var logoFailedURL: URL?

    init(item: BaseItem) {
        self.item = item
    }

    var body: some View {
        if let url = session.client?.logoURL(item, maxWidth: 820), logoFailedURL != url {
            DetailLogo(url: url, maxWidth: metrics.width * 0.8, maxHeight: 120,
                       onFailure: { logoFailedURL = url })
                .id(url)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.name)
                .accessibilityAddTraits(.isHeader)
        } else {
            Text(item.name)
                .font(.ui(32, .heavy))
                .tracking(-0.64)
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.center)
                .screensLineBox(1.02, 32)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// A logo como `<img>` de bloco sem tamanho: altura 0 até carregar, depois o tamanho natural
/// reduzido para caber em maxWidth × maxHeight (sem ampliar), com o fade de 0,6 s.
/// Carrega pelo ImageLoader (o mesmo cache da RemoteImage) para saber a proporção antes
/// de desenhar; já em cache aparece na hora, sem fade (como o settleImages do web).
struct DetailLogo: View {
    let url: URL
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    let onFailure: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State var size: CGSize?
    @State var shown: Bool

    init(url: URL, maxWidth: CGFloat, maxHeight: CGFloat, onFailure: (() -> Void)? = nil) {
        self.url = url
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
        self.onFailure = onFailure
        if let cached = ImageMemoryCache.shared.image(for: url) {
            _size = State(initialValue: DetailLogo.fit(cached.size, maxWidth: maxWidth, maxHeight: maxHeight))
            _shown = State(initialValue: true)
        } else {
            _size = State(initialValue: nil)
            _shown = State(initialValue: false)
        }
    }

    /// Tamanho natural (pixels = pontos CSS) reduzido para caber, mantendo a proporção.
    static func fit(_ natural: CGSize, maxWidth: CGFloat, maxHeight: CGFloat) -> CGSize {
        let w = max(natural.width, 1), h = max(natural.height, 1)
        let scale = min(1, maxWidth / w, maxHeight / h)
        return CGSize(width: (w * scale).rounded(), height: (h * scale).rounded())
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            if let size = size {
                RemoteImage(url: url, mode: .fit, fade: 0, curve: Animation.otaEase)
                    .frame(width: size.width, height: size.height)
                    .shadow(color: Color.black.opacity(0.45), radius: 12, x: 0, y: 4)
                    .opacity(shown ? 1 : 0)
            } else {
                // Ainda sem imagem: altura 0 (como o <img> antes de carregar).
                Color.clear.frame(width: 1, height: 0)
            }
        }
        .task(id: url) { await load() }
    }

    @MainActor
    private func load() async {
        if size != nil { return }
        guard let image = await ImageLoader.load(url) else {
            if !Task.isCancelled { onFailure?() }
            return
        }
        if Task.isCancelled { return }
        size = DetailLogo.fit(image.size, maxWidth: maxWidth, maxHeight: maxHeight)
        if reduceMotion {
            shown = true
            return
        }
        // Um quadro com opacidade 0 antes de animar (senão a view já entra com 1).
        try? await Task.sleep(nanoseconds: 16_000_000)
        withAnimation(.otaEase(0.6)) { shown = true }
    }
}

// MARK: - Sinopse (.overview)

/// Bloco de até 60ch (no celular, a largura toda), texto à esquerda, 16/1.45 em gelo 86%,
/// cortado em 3 linhas. "mais" (700 15) só aparece se o texto foi mesmo cortado;
/// abre sem animação e vira "menos".
struct DetailOverview: View {
    let text: String

    @State var expanded = false
    @State var fullHeight: CGFloat = 0
    @State var clampedHeight: CGFloat = 0

    init(text: String) {
        self.text = text
    }

    private static let fontSize: CGFloat = 16
    private static let spacing: CGFloat = max(0, (1.45 - 1.19) * 16)

    private var isTruncated: Bool {
        fullHeight > clampedHeight + 2
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(text)
                .font(.ui(DetailOverview.fontSize))
                .foregroundStyle(Color(rgba: 238, 240, 248, 0.86))
                .multilineTextAlignment(.leading)
                .lineSpacing(DetailOverview.spacing)
                .lineLimit(expanded ? nil : 3)
                .fixedSize(horizontal: false, vertical: true)
                .background {
                    GeometryReader { g in
                        Color.clear
                            .onChange(of: g.size.height, initial: true) { _, h in
                                clampedHeight = h
                            }
                    }
                }
                .background(alignment: .top) {
                    // O texto inteiro, invisível, na mesma largura: mede se o corte escondeu algo.
                    Text(text)
                        .font(.ui(DetailOverview.fontSize))
                        .multilineTextAlignment(.leading)
                        .lineSpacing(DetailOverview.spacing)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .background {
                            GeometryReader { g in
                                Color.clear
                                    .onChange(of: g.size.height, initial: true) { _, h in
                                        fullHeight = h
                                    }
                            }
                        }
                        .accessibilityHidden(true)
                }
                .padding(.vertical, DetailOverview.spacing / 2)

            if expanded || isTruncated {
                Button {
                    expanded.toggle()
                } label: {
                    Text(expanded ? "menos" : "mais")
                        .font(.ui(15, .bold))
                        .foregroundStyle(Color.gelo)
                        .statesLineHeight(1.45, size: 15, weight: .bold)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressNone)
            }
        }
        // max-width: 60ch; no celular ocupa a largura toda, texto à esquerda.
        .frame(maxWidth: 576, alignment: .leading)
    }
}

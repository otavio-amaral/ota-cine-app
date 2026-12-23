import SwiftUI

// Peças visuais usadas por mais de uma tela. Quem constrói telas usa estas peças em vez de
// refazê-las, para que Início, Detalhe, Buscar, Minha lista e grades fiquem idênticas.

// MARK: - Tipos de esqueleto (as views ficam em Screens/States)

enum SkeletonKind: Sendable {
    /// Início: bloco do destaque 520 + título + fileira de 8 cartazes
    case home
    /// Detalhe (`.skel--detail`): imagem min(118vw, 64svh) com fade, título centralizado e um botão
    case detail
    /// Buscar, Minha lista e grades (`.skel--grid`): barra de título + grade de 3 colunas, 9 itens
    case grid
    /// Lugar de "Você também pode gostar" (`.skel--shelf`): título + 6 cartazes, mesma altura da fileira
    case shelf
    /// Minha lista (v40): barra de título + uma coluna de artes 16:9
    case list
}

// MARK: - FlowLayout (flex-wrap)

enum FlowAlignment: Sendable {
    case leading
    case center
    case trailing
}

/// Itens em linha que quebram quando não cabem (como `display:flex; flex-wrap:wrap`).
/// `spacing` = gap entre colunas, `lineSpacing` = gap entre linhas. Cada linha é alinhada
/// por `alignment`; os itens ficam centralizados na vertical dentro da linha.
struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat
    var alignment: FlowAlignment

    init(spacing: CGFloat = 8, lineSpacing: CGFloat = 8, alignment: FlowAlignment = .leading) {
        self.spacing = spacing
        self.lineSpacing = lineSpacing
        self.alignment = alignment
    }

    private struct Row {
        var indices: [Int] = []
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func makeRows(maxWidth: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let sub = subviews[index]
            var size = sub.sizeThatFits(.unspecified)
            if size.width > maxWidth {
                size = sub.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
            }
            // Arredonda cada largura para baixo no pixel (@3x) para o arredondamento de cada
            // item não se acumular, e aceita 3 pt de sobra antes de quebrar (metade em cada
            // calha quando centralizado): a SF é um pouco mais larga que a fonte do navegador
            // e um item sozinho na linha de baixo destoa.
            // (A largura arredondada só decide a quebra e a posição; o item recebe o tamanho
            // inteiro dele, então o texto nunca é cortado com reticências.)
            let w = (size.width * 3).rounded(.down) / 3
            let needed = row.indices.isEmpty ? w : row.width + spacing + w
            if !row.indices.isEmpty && needed > maxWidth + 3 {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? w : row.width + spacing + w
            row.height = max(row.height, size.height)
            row.indices.append(index)
            row.sizes.append(size)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        let rows = makeRows(maxWidth: maxWidth, subviews: subviews)
        let width = min(rows.map { $0.width }.max() ?? 0, maxWidth)
        let height = rows.map { $0.height }.reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = makeRows(maxWidth: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x: CGFloat
            switch alignment {
            case .leading: x = bounds.minX
            case .center: x = bounds.minX + (bounds.width - row.width) / 2
            case .trailing: x = bounds.maxX - row.width
            }
            for (k, index) in row.indices.enumerated() {
                let size = row.sizes[k]
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      anchor: .topLeading,
                                      proposal: ProposedViewSize(width: size.width, height: size.height))
                x += (size.width * 3).rounded(.down) / 3 + spacing
            }
            y += row.height + lineSpacing
        }
    }
}

// MARK: - Linha de meta (metaLine)

/// "Ação · Aventura · 2023 · 2h 17min [14]": 600 14pt, gelo 82%, separadores "·" a 55%,
/// gap 7 entre itens e 4 entre linhas, selo de classificação no fim.
/// Destaque da Início: `MetaLine(item: m)`. Detalhe: `MetaLine(item: m, score: true)`.
struct MetaLine: View {
    let item: BaseItem
    let genres: Int
    let score: Bool
    let alignment: FlowAlignment

    init(item: BaseItem, genres: Int = 2, score: Bool = false, alignment: FlowAlignment = .center) {
        self.item = item
        self.genres = genres
        self.score = score
        self.alignment = alignment
    }

    private enum Token {
        case text(String)
        case dot
    }

    private var tokens: [Token] {
        var out: [Token] = []
        for (i, p) in item.metaParts(genres: genres, score: score).enumerated() {
            if i > 0 { out.append(.dot) }
            out.append(.text(p))
        }
        return out
    }

    var body: some View {
        let list = tokens
        FlowLayout(spacing: 7, lineSpacing: 4, alignment: alignment) {
            ForEach(0..<list.count, id: \.self) { i in
                switch list[i] {
                case .text(let s):
                    Text(s)
                case .dot:
                    Text("·").opacity(0.55).accessibilityHidden(true)
                }
            }
            if let code = item.ratingCode {
                RatingBadge(code: code)
            }
        }
        .font(.ui(14, .semibold))
        .foregroundStyle(Color.gelo82)
    }
}

// MARK: - Cartaz (.poster)

/// Cartaz 2:3 (home.md §5.4): fundo em degradê 160°, Primary @420 com fade de 0,5 s,
/// sem imagem (ou com a imagem quebrada) mostra o nome; barra de progresso se começou;
/// aro interno branco 8%; sombra 0 6 16; toque encolhe para .97 e abre o Detalhe (ou chama `action`).
/// Sem título embaixo (nas grades quem usa põe nome e meta abaixo).
///
/// `showsSeen` (grades e fileira da saga, nunca na Início nem em Similar): o tique discreto de
/// visto (`.poster__seen`) e ", visto" no rótulo. `isCurrent` (fileira da saga): o filme aberto,
/// com o anel gelo de 2 pt por dentro e o traço `.isSelected` (`aria-current`).
struct PosterCard: View {
    let item: BaseItem
    let width: CGFloat?
    let showsSeen: Bool
    let isCurrent: Bool
    let action: (() -> Void)?

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var library: LibraryStore
    /// Faixa "NOVO" / "CÓPIA NOVA" (Chegou na Cápsula, recursos.md §4).
    @EnvironmentObject private var chegou: ChegouStore
    /// A URL cuja imagem falhou (mostra o nome no lugar, `.poster__fallback`).
    @State private var failedURL: URL?
    /// Zoom do cartaz para a página do filme (telas.md §2.15): o namespace da aba e o id
    /// deste cartaz (o mesmo filme pode estar em várias fileiras).
    @Environment(\.posterZoomNamespace) private var zoomNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var zoomID = UUID().uuidString

    /// - Parameters:
    ///   - width: largura fixa (fileiras: `metrics.posterWidth`); nil = ocupa a largura da célula.
    ///   - showsSeen: mostra o tique de visto (grades e fileira "Na saga").
    ///   - isCurrent: o filme aberto na fileira "Na saga".
    ///   - action: nil = `router.openMovie(item.id)`.
    init(item: BaseItem, width: CGFloat? = nil, showsSeen: Bool = false, isCurrent: Bool = false,
         action: (() -> Void)? = nil) {
        self.item = item
        self.width = width
        self.showsSeen = showsSeen
        self.isCurrent = isCurrent
        self.action = action
    }

    var body: some View {
        let seen = showsSeen && library.isPlayed(item)
        // Série (spec/telas.md T10): sem barra de progresso e sem faixas NOVO/CÓPIA NOVA.
        let faixa = item.isMovie ? chegou.faixa(item) : nil
        let rotulo = item.posterAccessibilityLabel(seen: seen)
        Button {
            if let action {
                action()
            } else if zoomsToDetail {
                // O cartaz cresce até virar a página do filme (só vindo de um toque no cartaz).
                router.openMovieFromPoster(item, sourceID: zoomID)
            } else {
                // Série → `#/serie/{id}`; filme → o Detalhe (`hrefOf(m)` do web).
                router.openItem(item)
            }
        } label: {
            art(seen: seen, faixa: faixa)
                .posterZoomSource(id: zoomID, in: zoomsToDetail ? zoomNamespace : nil)
        }
        .buttonStyle(.pressPoster)
        .accessibilityLabel(faixa.map { rotulo + ", " + $0.rotulo } ?? rotulo)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
    }

    /// Zoom ligado: filme, sem ação própria, com o namespace da aba, sem Reduzir movimento e
    /// fora do modo demo (capturas).
    private var zoomsToDetail: Bool {
        action == nil && item.isMovie && zoomNamespace != nil && !reduceMotion && !DemoMode.isActive
    }

    private func art(seen: Bool, faixa: ChegouStore.Faixa?) -> some View {
        let shape = RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular)
        let url = session.client?.primaryURL(item)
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
            if item.isMovie && item.pct > 0 {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    OTAProgressBar(pct: item.pct)
                        .padding(.horizontal, 8)
                        .padding(.bottom, 8)
                }
            }
            if seen {
                PosterSeenMark()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(8)
            }
            if let faixa {
                ChegouFaixaCartaz(faixa: faixa)
            }
        }
        .modifier(PosterSizing(width: width))
        .clipShape(shape)
        .overlay(
            // `.poster__art::after`: aro branco 8%; o filme aberto troca por gelo de 2 pt.
            shape.strokeBorder(isCurrent ? Color.gelo : Color.white.opacity(0.08), lineWidth: isCurrent ? 2 : 1)
        )
        .cardShadow()
        .onChange(of: url) { _, _ in failedURL = nil }
    }
}

/// `.poster__seen`: círculo de 20 (fundo rgba(30,23,25,.9), borda 1 `--linha`) com o tique de 12,
/// traço 2,6, gelo.
private struct PosterSeenMark: View {
    var body: some View {
        ZStack {
            Circle().fill(Color(rgba: 30, 23, 25, 0.9))
            Circle().strokeBorder(Color.linha, lineWidth: 1)
            OTAIcon(.check, size: 12, strokeWidth: 2.6)
                .foregroundStyle(Color.gelo)
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }
}

private struct PosterSizing: ViewModifier {
    let width: CGFloat?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let width {
            content.frame(width: width, height: width * 1.5)
        } else {
            content.aspectRatio(2.0 / 3.0, contentMode: .fit)
        }
    }
}

// MARK: - Prateleira (.shelf)

/// Título da prateleira (v40): 700 22pt, -0,022em de tracking, gelo; com destino, vem o chevron
/// (20pt, traço 2,6, cinza, gap 4) e o título inteiro é tocável.
struct ShelfHeader: View {
    let title: String
    let onTap: (() -> Void)?

    init(_ title: String, onTap: (() -> Void)? = nil) {
        self.title = title
        self.onTap = onTap
    }

    var body: some View {
        if let onTap {
            Button(action: onTap) { label(chevron: true) }
                .buttonStyle(.pressNone)
                .accessibilityAddTraits(.isHeader)
        } else {
            label(chevron: false)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func label(chevron: Bool) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.ui(22, .bold))
                .tracking(-0.484)
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
            if chevron {
                OTAIcon(.chev, size: 20, strokeWidth: 2.6)
                    .foregroundStyle(Color.cinza)
            }
        }
        .frame(height: 25)
    }
}

/// Fileira horizontal (.shelf__row): padding 8 em cima / 16 embaixo, margens laterais de 20,
/// gap 10, sem barra de rolagem, e os cartões encaixam na margem de 20 (iOS 17 viewAligned).
/// O conteúdo é a lista de cartões (use ForEach); cada cartão define a própria largura.
struct ShelfRow<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: OTALayout.gap) {
                content
            }
            .scrollTargetLayout()
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .contentMargins(.horizontal, OTALayout.gutter, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
    }
}

/// Prateleira completa (v40): margem de 40 em cima, cabeçalho (padding 0 20, 8 embaixo) e a fileira.
/// Não mostre a prateleira se `items` estiver vazio (o web omite).
struct Shelf<Item: Identifiable, Card: View>: View {
    let title: String
    let items: [Item]
    let itemWidth: CGFloat
    let topMargin: CGFloat
    let onTitleTap: (() -> Void)?
    let card: (Item) -> Card

    init(_ title: String, items: [Item], itemWidth: CGFloat, topMargin: CGFloat = 40,
         onTitleTap: (() -> Void)? = nil, @ViewBuilder card: @escaping (Item) -> Card) {
        self.title = title
        self.items = items
        self.itemWidth = itemWidth
        self.topMargin = topMargin
        self.onTitleTap = onTitleTap
        self.card = card
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ShelfHeader(title, onTap: onTitleTap)
                .padding(.horizontal, OTALayout.gutter)
                .padding(.bottom, 8)
            ShelfRow {
                ForEach(items) { item in
                    card(item).frame(width: itemWidth)
                }
            }
        }
        .padding(.top, topMargin)
    }
}

// MARK: - Botão "Minha lista" (.roundbtn)

/// Círculo de 50: desligado = branco 17% com blur e "+"; ligado = vermelho com ✓ que entra
/// com escala .4 → 1 (spring .35s). Toque encolhe para .9 (spring .25s) e chama
/// `library.toggleFavorite(item)` (troca otimista, toast, desfaz em falha).
struct FavoriteButton: View {
    let item: BaseItem

    @EnvironmentObject private var library: LibraryStore
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tickScale: CGFloat = 1

    init(item: BaseItem) {
        self.item = item
    }

    var body: some View {
        let on = library.isFavorite(item)
        Button {
            library.toggleFavorite(item)
        } label: {
            ZStack {
                if on {
                    Circle().fill(Color.vermelho)
                } else if reduceTransparency {
                    Circle().fill(Color(rgba: 60, 52, 55, 0.9))
                } else {
                    BackdropBlur(radius: 16, saturation: 1.5).clipShape(Circle())
                    Circle().fill(Color(rgba: 238, 240, 248, 0.17))
                }
                if on {
                    OTAIcon(.check, size: 24, strokeWidth: 2.2)
                        .scaleEffect(tickScale)
                } else {
                    OTAIcon(.plus, size: 24, strokeWidth: 2.2)
                }
            }
            .foregroundStyle(Color.gelo)
            .frame(width: 50, height: 50)
            .contentShape(Circle())
        }
        .buttonStyle(.pressRound)
        .accessibilityLabel("Minha lista")
        .accessibilityAddTraits(on ? .isSelected : [])
        .toastFocusTarget(ToastFocus.favorite(item.id))
        .onChange(of: on) { _, isOn in
            if isOn { playTick() }
        }
    }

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

// MARK: - Botões (.btn, .linkbtn)

enum OTAButtonKind: Sendable {
    /// .btn--white: fundo gelo, texto preto
    case white
    /// .btn--dark: fundo breu, texto gelo
    case dark
    /// .btn--play: fundo vermelho, texto gelo
    case play
}

/// `.btn`: altura 50, padding 0 28, raio 12, 700 17pt, ícone 20 com gap 8; toque .97 em .2s.
/// `width`: nil = do tamanho do conteúdo; `.infinity` = cresce (`.btn--grow` / largura 100%);
/// um número = largura fixa (ex.: destaque da Início: min(240, 56% da tela)).
struct OTAButton: View {
    let title: String
    let icon: OTAGlyph?
    let kind: OTAButtonKind
    let width: CGFloat?
    /// Fileira de ações apertada do Detalhe com a Nossa lista (recursos.md §8, site em até
    /// 420 px): padding 0 14, 700 16pt, gap 6.
    let compact: Bool
    let action: () -> Void

    init(_ title: String, icon: OTAGlyph? = nil, kind: OTAButtonKind = .white,
         width: CGFloat? = nil, compact: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.kind = kind
        self.width = width
        self.compact = compact
        self.action = action
    }

    private var background: Color {
        switch kind {
        case .white: return Color.gelo
        case .dark: return Color.breu
        case .play: return Color.vermelho
        }
    }

    private var foreground: Color {
        switch kind {
        case .white: return Color.black
        case .dark, .play: return Color.gelo
        }
    }

    var body: some View {
        let fixed: CGFloat? = (width ?? 0).isFinite && (width ?? 0) > 0 ? width : nil
        let grows = width == .infinity
        Button(action: action) {
            HStack(spacing: compact ? 6 : 8) {
                if let icon {
                    OTAIcon(icon, size: 20)
                }
                Text(title)
                    .font(.ui(compact ? 16 : 17, .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, compact ? 14 : 28)
            .frame(height: 50)
            .frame(width: fixed)
            .frame(maxWidth: grows ? .infinity : nil)
            .background(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular).fill(background))
            .contentShape(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular))
        }
        .buttonStyle(.pressBtn)
    }
}

/// `playBtn(m)` (telas.md §2.6, web v32/33), no Detalhe e no destaque da Início:
/// sem posição salva é o "▶ Assistir" de sempre; com posição, como no Apple TV, duas linhas no
/// mesmo botão de 50: "▶ Continuar" (ícone 17) e, embaixo, a barra de 46×3 (trilho preto 16%,
/// vermelho) + "Faltam 48min" em 600 11 preto 58% (gap 7, gap 5 entre as linhas, padding 0 22).
struct OTAPlayButton: View {
    let item: BaseItem
    let width: CGFloat?
    let compact: Bool
    /// Texto da linha de cima com posição salva ("Continuar"; na série, "Continuar T1:E2").
    let resumeTitle: String
    let action: () -> Void

    init(item: BaseItem, width: CGFloat? = nil, compact: Bool = false, resumeTitle: String = "Continuar", action: @escaping () -> Void) {
        self.item = item
        self.width = width
        self.compact = compact
        self.resumeTitle = resumeTitle
        self.action = action
    }

    var body: some View {
        if item.hasResume {
            resumeButton
        } else {
            OTAButton("Assistir", icon: .play, kind: .white, width: width, compact: compact, action: action)
        }
    }

    private var resumeButton: some View {
        let fixed: CGFloat? = (width ?? 0).isFinite && (width ?? 0) > 0 ? width : nil
        let grows = width == .infinity
        let left = OTAFormat.faltam(item.leftSec)
        let pct = item.pct
        let shape = RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular)
        return Button(action: action) {
            VStack(spacing: 5) {
                HStack(spacing: compact ? 6 : 8) {
                    OTAIcon(.play, size: 17)
                    Text(resumeTitle)
                        .font(.ui(compact ? 16 : 17, .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(Color.black)
                // Botão estreito (quatro ações ao lado): a barra encolhe antes de cortar o texto.
                ViewThatFits(in: .horizontal) {
                    leftRow(left, pct: pct, bar: 46)
                    leftRow(left, pct: pct, bar: 26)
                    leftRow(left, pct: 0, bar: 0)
                }
            }
            .padding(.horizontal, compact || grows ? 14 : 22)
            .frame(height: 50)
            .frame(width: fixed)
            .frame(maxWidth: grows ? .infinity : nil)
            .background(shape.fill(Color.gelo))
            .contentShape(shape)
        }
        .buttonStyle(.pressBtn)
        .accessibilityLabel(resumeTitle)
        .accessibilityValue(left)
    }

    /// A barra (`bar` pt de largura) e "Faltam 48min".
    private func leftRow(_ left: String, pct: Double, bar: CGFloat) -> some View {
        HStack(spacing: 7) {
            if pct > 0 {
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.black.opacity(0.16))
                    Capsule().fill(Color.vermelho)
                        .frame(width: bar * CGFloat(min(100, max(0, pct)) / 100))
                }
                .frame(width: bar, height: 3)
                .clipShape(Capsule())
            }
            Text(left)
                .font(.ui(11, .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.black.opacity(0.58))
                .lineLimit(1)
        }
    }
}

/// `.linkbtn`: sem fundo, 600 15pt gelo, padding 6 vertical, ícone 17 com gap 6
/// ("Do começo", "Limpar", "mais"/"menos" com `weight: .bold`).
struct OTALinkButton: View {
    let title: String
    let icon: OTAGlyph?
    let weight: Font.Weight
    let action: () -> Void

    init(_ title: String, icon: OTAGlyph? = nil, weight: Font.Weight = .semibold, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.weight = weight
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    OTAIcon(icon, size: 17)
                }
                Text(title).font(.ui(15, weight))
            }
            .foregroundStyle(Color.gelo)
            .padding(.vertical, 6)
            .otaLinkHitArea()
        }
        .buttonStyle(.pressLink)
    }
}

/// `.linkbtn:active` / `.upnext__text:active`: opacidade .7 enquanto o dedo está em cima
/// (sem escala e sem transição, como no web).
struct OTALinkPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == OTALinkPressStyle {
    /// Botões de texto (`.linkbtn`) e o texto de "Continue assistindo" (`.upnext__text`).
    static var pressLink: OTALinkPressStyle { OTALinkPressStyle() }
}

extension View {
    /// `.linkbtn::before { inset: -8px -6px }`: área de toque invisível de ~44 pt sem mudar o
    /// desenho nem o layout. `top`/`bottom` permitem encurtar um lado (dois links empilhados
    /// na retomada do Detalhe não se sobrepõem).
    func otaLinkHitArea(top: CGFloat = 8, bottom: CGFloat = 8, horizontal: CGFloat = 6) -> some View {
        self
            .padding(EdgeInsets(top: top, leading: horizontal, bottom: bottom, trailing: horizontal))
            .contentShape(Rectangle())
            .padding(EdgeInsets(top: -top, leading: -horizontal, bottom: -bottom, trailing: -horizontal))
    }
}

// MARK: - Fundo vermelho com anéis (.board)

/// `radial-gradient(circle at 50% 128%, #B00B13 0 24%, #C80E17 24% 37%, #D3101A 37% 50%,
/// transparent 50%), #E0121C`: anéis duros saindo de baixo, raio relativo ao canto mais distante.
/// Use como `.background(BoardBackground())` + `.clipShape(...)` no Login, cartões de
/// erro/biblioteca vazia e no cartão "Sem ideia do que ver?".
struct BoardBackground: View {
    init() {}

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let cx = w / 2, cy = h * 1.28
            // circle at 50% 128%: o "100%" do gradiente é a distância até o canto mais distante
            let r = max(Self.dist(cx, cy), Self.dist(w - cx, cy), Self.dist(cx, cy - h), Self.dist(w - cx, cy - h))
            ZStack {
                Color.vermelho
                Circle().fill(Color.vermelhoAnel)
                    .frame(width: r * 1.0, height: r * 1.0)
                    .position(x: cx, y: cy)
                Circle().fill(Color.vermelho2)
                    .frame(width: r * 0.74, height: r * 0.74)
                    .position(x: cx, y: cy)
                Circle().fill(Color.vermelho3)
                    .frame(width: r * 0.48, height: r * 0.48)
                    .position(x: cx, y: cy)
            }
        }
        .clipped()
        .allowsHitTesting(false)
    }

    private static func dist(_ dx: CGFloat, _ dy: CGFloat) -> CGFloat {
        (dx * dx + dy * dy).squareRoot()
    }
}

// MARK: - Rodapé (.footer)

/// Rodapé de Início, Detalhe, Buscar, Minha lista e grades, no formato do celular
/// (home.md H11, web até 560 px): margem 40 em cima, linha de 1pt e uma linha só, sem quebrar,
/// gap 12: o logo OTA de 26 (sem o rótulo "CINE") e "Filmes guardados no Time Capsule",
/// com reticências se não couber. Tocar na marca vai para a Início (na própria raiz da
/// Início não faz nada). Depois dele a tela ainda põe `metrics.contentBottomPadding`.
struct OTAFooter: View {
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics
    @Environment(\.pageTab) private var tab
    @Environment(\.pageIsRoot) private var isRoot

    init() {}

    var body: some View {
        HStack(spacing: 12) {
            Button {
                if !(tab == .inicio && isRoot) { router.goHome() }
            } label: {
                OTALogo(color: .vermelho, height: 26)
            }
            .buttonStyle(.pressNone)
            .fixedSize()
            .accessibilityLabel("OTA Cine, início")

            Text("Filmes guardados no Time Capsule")
                .font(.ui(13))
                .lineHeight(1.45, fontSize: 13)
                .foregroundStyle(Color.cinza)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 22)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.bottom, max(28, metrics.safeBottom))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.linha).frame(height: 1)
        }
        .padding(.top, 40)
    }
}

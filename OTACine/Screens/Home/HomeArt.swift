import SwiftUI

// Peças da Início v40: seção com título grande (`.sec`), arte larga com a logo do título (`.art`,
// séries e Minha lista) e a arte alta das coleções com as capinhas (`.saga`).

/// Medidas do v40 no celular.
enum HomeArtMath {
    /// --rg: raio das artes grandes.
    static let radius: CGFloat = 18
    static let spacing: CGFloat = 12
    static let sagaHeight: CGFloat = 300

    /// `flex: 0 0 82vw`
    static func tileWidth(screenWidth: CGFloat) -> CGFloat {
        (screenWidth * 0.82).rounded()
    }

    /// rgba(11,9,10,a): o breu dos degradês.
    static func shade(_ alpha: Double) -> Color {
        Color(rgba: 11, 9, 10, alpha)
    }
}

// MARK: - Seção (.sec)

/// `.sec__t`: 700 22/1.15, -.022em; 40 em cima e 16 embaixo.
struct HomeSectionTitle: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.ui(22, .bold))
            .tracking(-0.484)
            .foregroundStyle(Color.gelo)
            .lineLimit(1)
            .frame(height: 25)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, OTALayout.gutter)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Seção com uma fileira de artes largas que encaixam na margem de 20 (gap 12).
struct HomeArtSection<Content: View>: View {
    let title: String
    private let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HomeSectionTitle(title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: HomeArtMath.spacing) {
                    content
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, OTALayout.gutter, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
        }
        .padding(.top, 40)
    }
}

// MARK: - Arte larga (.art)

/// `artTile(m, sub, play)`: a arte 16:9 com a logo do título (ou o nome), a linha de dados e,
/// se houver, a pílula que toca (`playTitle` + `onPlay`). Tocar na arte abre a página.
struct HomeArtTile: View {
    let item: BaseItem
    let width: CGFloat
    let subtitle: String
    let playTitle: String?
    let playFocus: String
    let onPlay: () -> Void

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var router: Router
    @State private var logoFailedURL: URL?

    init(item: BaseItem, width: CGFloat, subtitle: String, playTitle: String? = nil,
         playFocus: String = "", onPlay: @escaping () -> Void = {}) {
        self.item = item
        self.width = width
        self.subtitle = subtitle
        self.playTitle = playTitle
        self.playFocus = playFocus
        self.onPlay = onPlay
    }

    private var height: CGFloat { (width * 9 / 16).rounded() }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Button {
                router.openItem(item)
            } label: {
                art
            }
            .buttonStyle(.pressTile)
            .accessibilityLabel(subtitle.isEmpty ? item.name : item.name + ", " + subtitle)

            if let playTitle {
                playPill(playTitle)
                    .padding(16)
            }
        }
        .frame(width: width, height: height)
    }

    private var art: some View {
        let shape = RoundedRectangle(cornerRadius: HomeArtMath.radius, style: .circular)
        return ZStack(alignment: .bottomLeading) {
            Color.breu3
            RemoteImage(url: session.client?.wideURL(item, maxWidth: 960), mode: .fill(.center),
                        fade: 0.5, curve: Animation.cssEase)
            LinearGradient(stops: [
                .init(color: HomeArtMath.shade(0.9), location: 0),
                .init(color: HomeArtMath.shade(0.25), location: 0.48),
                .init(color: HomeArtMath.shade(0), location: 0.72),
            ], startPoint: .bottom, endPoint: .top)
            texts
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
            if item.isMovie && item.pct > 0 {
                OTAProgressBar(pct: item.pct)
                    .padding(8)
            }
        }
        .frame(width: width, height: height)
        .clipShape(shape)
        .contentShape(shape)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 9) {
            title
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.ui(14, .medium))
                    .foregroundStyle(Color(rgba: 238, 240, 248, 0.8))
                    .lineLimit(1)
            }
        }
    }

    /// Logo (até 56% × 74) ou o nome em 700 24/1.05.
    @ViewBuilder
    private var title: some View {
        if let url = session.client?.logoURL(item, maxWidth: 420), logoFailedURL != url {
            DetailLogo(url: url, maxWidth: (width - 40) * 0.56, maxHeight: 74,
                       onFailure: { logoFailedURL = url })
                .id(url)
        } else {
            Text(OTAText.nobrName(item.name))
                .font(.ui(24, .bold))
                .tracking(-0.48)
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
        }
    }

    /// `.art__play`: pílula gelo de 38, 700 14, ícone 15.
    private func playPill(_ text: String) -> some View {
        Button(action: onPlay) {
            HStack(spacing: 7) {
                OTAIcon(.play, size: 15)
                Text(text)
                    .font(.ui(14, .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.black)
            .padding(.leading, 12)
            .padding(.trailing, 16)
            .frame(height: 38)
            .background(Capsule().fill(Color.gelo))
            .contentShape(Capsule())
        }
        .buttonStyle(.pressPill)
        .accessibilityLabel(text + ", " + item.name)
        .toastFocusTarget(playFocus)
    }
}

/// `serieTile(s, tv)`: "2024 · 2 temporadas" e, com um episódio em Continue assistindo,
/// a pílula "Continuar T1:E2" / "Assistir T1:E3" que toca direto.
struct HomeSeriesTile: View {
    let series: BaseItem
    let width: CGFloat

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackLauncher

    var body: some View {
        let episode = library.tvUpNext.first(where: { $0.seriesId == series.id })
        // Com a pílula ao lado só cabe o número de temporadas.
        HomeArtTile(item: series, width: width,
                    subtitle: HomeSeriesText.subtitle(series, short: episode != nil),
                    playTitle: episode.map { HomeSeriesText.playTitle($0) },
                    playFocus: "arte:" + series.id) {
            if let episode {
                playback.play(itemId: episode.id, origin: "arte:" + series.id)
            }
        }
    }
}

/// Textos das séries no destaque e nas artes.
enum HomeSeriesText {
    /// "2024 · 2 temporadas"
    static func subtitle(_ s: BaseItem, short: Bool = false) -> String {
        if short, let n = s.childCount, n > 0 { return OTAFormat.plural(n, "temporada", "temporadas") }
        var parts: [String] = []
        if let y = s.productionYear { parts.append(String(y)) }
        if let n = s.childCount, n > 0 { parts.append(OTAFormat.plural(n, "temporada", "temporadas")) }
        return parts.joined(separator: " · ")
    }

    /// `serieLine(s)`: até 2 gêneros, ano e temporadas (o selo vai à parte).
    static func lineParts(_ s: BaseItem) -> [String] {
        var parts = Array((s.genres ?? []).prefix(2))
        if let y = s.productionYear { parts.append(String(y)) }
        if let n = s.childCount, n > 0 { parts.append(OTAFormat.plural(n, "temporada", "temporadas")) }
        return parts
    }

    /// "Continuar T1:E2" / "Assistir T1:E3"
    static func playTitle(_ e: BaseItem) -> String {
        (e.hasResume ? "Continuar " : "Assistir ") + e.episodeLabel
    }
}

// MARK: - Coleções (.saga)

/// `sagaTile(c)`: a arte do próximo filme não visto, o nome da saga, "8 filmes · 3 vistos" e as
/// capinhas de todos os filmes.
struct HomeSagaTile: View {
    let collection: MovieCollection
    let width: CGFloat

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var library: LibraryStore

    var body: some View {
        let name = HomeCatalog.sagaNome(collection)
        let seen = collection.items.filter { library.isPlayed($0) }.count
        let count = Self.countText(total: collection.items.count, seen: seen)
        let shape = RoundedRectangle(cornerRadius: HomeArtMath.radius, style: .circular)
        Button {
            router.openGrid(.colecao(collection.key))
        } label: {
            ZStack(alignment: .bottomLeading) {
                artwork
                texts(name: name, count: count)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 94)
                covers
                    .padding(.horizontal, 22)
                    .padding(.bottom, 20)
            }
            .frame(width: width, height: HomeArtMath.sagaHeight)
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.pressTile)
        .accessibilityLabel(name + ", " + count)
    }

    static func countText(total: Int, seen: Int) -> String {
        let base = OTAFormat.plural(total, "filme", "filmes")
        return seen > 0 ? base + " · " + OTAFormat.plural(seen, "visto", "vistos") : base
    }

    private var artwork: some View {
        let cover = collection.items.first(where: { !library.isPlayed($0) }) ?? collection.items.first
        return ZStack {
            Color.breu3
            RemoteImage(url: cover.flatMap { session.client?.wideURL($0, maxWidth: 1280) },
                        mode: .fill(UnitPoint(x: 0.5, y: 0.25)), fade: 0.5, curve: Animation.cssEase)
            LinearGradient(stops: [
                .init(color: HomeArtMath.shade(0.94), location: 0.12),
                .init(color: HomeArtMath.shade(0.5), location: 0.48),
                .init(color: HomeArtMath.shade(0), location: 0.78),
            ], startPoint: .bottom, endPoint: .top)
        }
    }

    private func texts(name: String, count: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(OTAText.nobrName(name))
                .font(.ui(22.4, .bold))
                .tracking(-0.56)
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
            Text(count)
                .font(.ui(14, .medium))
                .foregroundStyle(Color(rgba: 238, 240, 248, 0.8))
                .lineLimit(1)
        }
    }

    /// Capinhas de 40×60 (gap 5); com muitos filmes elas estreitam para caber todas.
    private var covers: some View {
        let urls = collection.items.compactMap { m -> HomeSagaCover? in
            guard let url = session.client?.primaryURL(m, maxWidth: 200) else { return nil }
            return HomeSagaCover(id: m.id, url: url)
        }
        let n = CGFloat(max(1, urls.count))
        let room = max(0, width - 44 - 5 * (n - 1))
        let w = max(6, min(40, room / n))
        return HStack(spacing: 5) {
            ForEach(urls) { c in
                RemoteImage(url: c.url, mode: .fill(.center), fade: 0.5, curve: Animation.cssEase)
                    .frame(width: w, height: 60)
                    .background(Color.breu2)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .circular))
                    .shadow(color: Color.black.opacity(0.4), radius: 6, x: 0, y: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

private struct HomeSagaCover: Identifiable {
    let id: String
    let url: URL
}

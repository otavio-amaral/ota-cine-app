import SwiftUI

// "Todo o acervo" (`wallHTML`/`mountWall` do web v40): filmes e séries numa parede só de 3 colunas,
// com A–Z, Não vistos, Sortear e os gêneros. Os filtros valem enquanto o app estiver aberto.

/// `wall = { g, unseen, sort }`
struct HomeWallFilter: Equatable {
    /// "" = Todos
    var genre = ""
    var unseen = false
    /// false = recentes primeiro
    var az = false
}

/// Guarda a lista filtrada e só refaz a conta quando a biblioteca (`revision`) ou o filtro mudam.
final class HomeWallCache {
    private var revision = -1
    private var count = -1
    private var filter = HomeWallFilter()
    private(set) var genres: [GenreGroup] = []
    private(set) var list: [BaseItem] = []

    func update(all: [BaseItem], revision: Int, filter: HomeWallFilter) {
        let sameLibrary = revision == self.revision && all.count == count
        if sameLibrary && filter == self.filter { return }
        if !sameLibrary {
            genres = Catalog.genres(all).filter { $0.items.count >= 3 }
        }
        self.revision = revision
        self.count = all.count
        self.filter = filter
        list = HomeWallCache.apply(filter, to: all)
    }

    /// `wallList(all)`
    private static func apply(_ f: HomeWallFilter, to all: [BaseItem]) -> [BaseItem] {
        let kept = all.filter { m in
            if !f.genre.isEmpty && !(m.genres ?? []).contains(f.genre) { return false }
            return !(f.unseen && m.isPlayed)
        }
        if f.az {
            let sorted = kept.enumerated().sorted { a, b in
                if OTAText.ptBRAscending(a.element.name, b.element.name) { return true }
                if OTAText.ptBRAscending(b.element.name, a.element.name) { return false }
                return a.offset < b.offset
            }
            return sorted.map { $0.element }
        }
        let epoch = Date(timeIntervalSince1970: 0)
        let dated = kept.enumerated().map { (offset: $0.offset, at: $0.element.dateCreatedValue ?? epoch, item: $0.element) }
        let sorted = dated.sorted { a, b in
            if a.at != b.at { return a.at > b.at }
            return a.offset < b.offset
        }
        return sorted.map { $0.item }
    }
}

struct HomeWall: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics

    @State private var filter = HomeWallFilter()
    @State private var cache = HomeWallCache()

    private static let columns = 3

    var body: some View {
        let _ = cache.update(all: library.moviesAndSeries, revision: library.revision, filter: filter)
        let list = cache.list
        let cell = cellWidth
        VStack(alignment: .leading, spacing: 0) {
            header(count: list.count)
            options
                .padding(.top, 8)
            HomeWallGenres(genres: cache.genres, selected: filter.genre,
                           travel: gridHeight(count: list.count, cell: cell) + 6) { g in
                filter.genre = g
            }
            .zIndex(1)
            grid(list, cell: cell)
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 48)
    }

    // MARK: Cabeçalho

    /// "Todo o acervo" 700 28/1.1 e, na mesma linha de base, "118 títulos".
    private func header(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text("Todo o acervo")
                .font(.ui(28, .bold))
                .tracking(-0.84)
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
            Text(OTAFormat.plural(count, "título", "títulos"))
                .font(.ui(16, .medium))
                .monospacedDigit()
                .foregroundStyle(Color.cinza)
        }
        .lineLimit(1)
        .padding(.horizontal, OTALayout.gutter)
    }

    private var options: some View {
        HStack(spacing: 8) {
            HomeChip("A–Z", isOn: filter.az) { filter.az.toggle() }
            HomeChip("Não vistos", isOn: filter.unseen) { filter.unseen.toggle() }
            shuffleChip
        }
        .padding(.horizontal, OTALayout.gutter)
    }

    /// `.chip--sorte`: vermelho, com o ícone de sortear.
    private var shuffleChip: some View {
        Button {
            if let m = library.randomPick() { router.openMovie(m.id) }
        } label: {
            HStack(spacing: 7) {
                OTAIcon(.shuffle, size: 17)
                Text("Sortear")
                    .font(.ui(15, .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.gelo)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Capsule().fill(Color.vermelho))
            .contentShape(Capsule())
        }
        .buttonStyle(.pressPill)
    }

    // MARK: Parede

    private var cellWidth: CGFloat {
        let n = CGFloat(Self.columns)
        let room = metrics.width - OTALayout.gutter * 2 - OTALayout.gap * (n - 1)
        return max(1, (room / n).rounded(.down))
    }

    private func gridHeight(count: Int, cell: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        let rows = CGFloat((count + Self.columns - 1) / Self.columns)
        return rows * cell * 1.5 + (rows - 1) * OTALayout.gap
    }

    private func grid(_ list: [BaseItem], cell: CGFloat) -> some View {
        let columns = Array(repeating: GridItem(.fixed(cell), spacing: OTALayout.gap, alignment: .top),
                            count: Self.columns)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: OTALayout.gap) {
            ForEach(list) { m in
                PosterCard(item: m, width: cell, showsSeen: true)
            }
        }
        .padding(.horizontal, OTALayout.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Fileira de gêneros (.wall__f)

/// "Todos" e os gêneros com 3 títulos ou mais. Gruda embaixo da barra do topo (`position: sticky;
/// top: 56px + safe-top`) enquanto a parede está à vista: `travel` é o quanto ela pode descer.
private struct HomeWallGenres: View {
    let genres: [GenreGroup]
    let selected: String
    let travel: CGFloat
    let onSelect: (String) -> Void

    @Environment(\.metrics) private var metrics

    var body: some View {
        let stick = 56 + metrics.safeTop
        let limit = max(0, travel)
        let space = OTAPageScroll.space
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                HomeChip("Todos", isOn: selected.isEmpty) { onSelect("") }
                ForEach(genres) { g in
                    HomeChip(g.name, count: g.items.count, isOn: selected == g.name) { onSelect(g.name) }
                }
            }
            .padding(.vertical, 10)
        }
        .contentMargins(.horizontal, OTALayout.gutter, for: .scrollContent)
        .frame(height: 60)
        .background {
            LinearGradient(stops: [
                .init(color: Color.breu, location: 0),
                .init(color: Color.breu, location: 0.78),
                .init(color: HomeArtMath.shade(0), location: 1),
            ], startPoint: .top, endPoint: .bottom)
        }
        .visualEffect { effect, proxy in
            let y = proxy.frame(in: .named(space)).minY
            return effect.offset(x: 0, y: min(max(stick - y, 0), limit))
        }
    }
}

// MARK: - Chip (.chip)

/// Cápsula de 40 (breu-3, 600 15), com a contagem pequena em cinza; ligada = gelo com texto preto.
struct HomeChip: View {
    let title: String
    let count: Int?
    let isOn: Bool
    let action: () -> Void

    init(_ title: String, count: Int? = nil, isOn: Bool, action: @escaping () -> Void) {
        self.title = title
        self.count = count
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text(title)
                    .font(.ui(15, .semibold))
                if let count {
                    Text(String(count))
                        .font(.ui(12, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(isOn ? Color.black.opacity(0.6) : Color.cinza)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(isOn ? Color.black : Color.gelo)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Capsule().fill(isOn ? Color.gelo : Color.breu3))
            .contentShape(Capsule())
        }
        .buttonStyle(.pressPill)
        .accessibilityLabel(count.map { title + ", " + OTAFormat.plural($0, "título", "títulos") } ?? title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

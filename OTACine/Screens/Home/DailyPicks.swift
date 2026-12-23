import Foundation

/// Destaques do dia (`dailyPicks` do web v40): filmes não vistos e séries, em ordem sorteada pela
/// data. Fica igual o dia todo e não abre com o mesmo título da última vez. Fora: o que já está em
/// Continue assistindo e, de cada saga, tudo depois do próximo filme a ver.
enum DailyPicks {
    static let count = 6

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE MMM dd yyyy"
        return f
    }()

    /// `new Date().toDateString()`: "Wed Dec 23 2026", no fuso do aparelho. Nas capturas é fixo.
    static func today() -> String {
        if DemoMode.isActive { return "Wed Dec 23 2026" }
        return formatter.string(from: Date())
    }

    /// A mesma conta do web (FNV-1a com um embaralho no fim, em 32 bits).
    static func hash(_ text: String) -> UInt32 {
        var h: UInt32 = 2_166_136_261
        for c in text.utf16 {
            h = (h ^ UInt32(c)) &* 16_777_619
        }
        h = (h ^ (h >> 15)) &* 2_246_822_507
        return h ^ (h >> 13)
    }

    /// Ordem do dia (estável).
    private static func shuffled(_ list: [BaseItem], day: String) -> [BaseItem] {
        let keyed = list.enumerated().map { (offset: $0.offset, key: hash(day + $0.element.id), item: $0.element) }
        let sorted = keyed.sorted { a, b in
            if a.key != b.key { return a.key < b.key }
            return a.offset < b.offset
        }
        return sorted.map { $0.item }
    }

    private static func unique(_ list: [BaseItem]) -> [BaseItem] {
        var seen = Set<String>()
        return list.filter { seen.insert($0.id).inserted }
    }

    /// `upNext`: os cartões de Continue assistindo (com os episódios).
    static func pick(movies: [BaseItem], series: [BaseItem], collections: [MovieCollection],
                     upNext: [BaseItem], day: String, old: SavedDailyPicks?) -> [BaseItem] {
        var busy = Set<String>()
        for m in upNext {
            busy.insert(m.id)
            if let sid = m.seriesId { busy.insert(sid) }
        }
        var later = Set<String>()
        for c in collections {
            for m in c.items.filter({ !$0.isPlayed }).dropFirst() { later.insert(m.id) }
        }
        let freeMovies = movies.filter { !$0.isPlayed && !busy.contains($0.id) }
        let shows = shuffled(series.filter { !$0.isPlayed && !busy.contains($0.id) }, day: day)
        let pool = shuffled(freeMovies.filter { !later.contains($0.id) } + shows, day: day)

        var list = pool
        if let old, old.day == day {
            let kept = old.ids.compactMap { id in pool.first(where: { $0.id == id }) }
            list = unique(kept + pool)
        } else if let first = old?.ids.first, list.count > 1, list[0].id == first {
            list.append(list.removeFirst())
        }
        if let show = shows.first, !list.prefix(count).contains(where: { $0.isSeries }) {
            list.removeAll { $0.id == show.id }
            list.insert(show, at: min(2, list.count))
        }
        // Biblioteca pequena: completa com o resto das sagas; quase toda vista: vale qualquer filme.
        list = unique(list + freeMovies)
        if list.count < 3 { list = unique(list + movies) }
        return Array(list.prefix(count))
    }
}

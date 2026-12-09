import Foundation

// Regras das prateleiras da Início na versão atual do site (home.md, seção
// "ATUALIZAÇÃO 2026-12-02: prateleiras e coleções", prioridade máxima):
// sagas pelo `sagaName`, "Adicionados recentemente" com as sagas recolhidas,
// fileiras "Saga {nome}" e no máximo 5 fileiras de gênero (Jaccard < 0,6).
//
// `Catalog.collections` (páginas de coleção, LibraryStore) usa este mesmo
// `collectionsOf`. A chave de cada coleção é `OTAText.norm(sagaName)`.

/// Tudo que a Início monta a partir da lista de filmes (menos o que já vem pronto do
/// LibraryStore: destaques, Continue assistindo e Minha lista).
struct HomeShelfLayout {
    /// "Coleções" (`collectionsOf`): grupos com mais de 1 filme, na ordem em que a saga
    /// aparece pela primeira vez na biblioteca; itens por ano crescente.
    var collections: [MovieCollection] = []
    /// "Adicionados recentemente": sagas recolhidas, no máximo 20.
    var recent: [BaseItem] = []
    /// Uma fileira "Saga {nome}" por coleção com 4 filmes ou mais.
    var sagaRows: [MovieCollection] = []
    /// Até 5 fileiras de gênero (sagas recolhidas).
    var genreRows: [GenreGroup] = []
}

enum HomeCatalog {
    /// `sagaName(title)` do site.
    static func sagaName(_ title: String) -> String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)

        // 1. Antes do primeiro "\s*:\s+", se tiver até 4 palavras.
        if let r = t.range(of: #"\s*:\s+"#, options: .regularExpression) {
            let head = String(t[t.startIndex..<r.lowerBound])
            if wordCount(head) <= 4 { return head }
        }

        // 2. Antes do primeiro " - ", " – " ou " — " (com espaços), se tiver até 3 palavras.
        if let r = t.range(of: #"\s+[-–—]\s+"#, options: .regularExpression) {
            let head = String(t[t.startIndex..<r.lowerBound])
            if wordCount(head) <= 3 { return head }
        }

        let words = t.split(whereSeparator: { $0.isWhitespace }).map { String($0) }

        // 3. Primeira palavra com hífen interno ("Homem-Aranha no Aranhaverso").
        if words.count > 1, words[0].range(of: #"\S-\S"#, options: .regularExpression) != nil {
            return words[0]
        }

        // 4. As duas primeiras palavras ("" se houver menos de 2).
        if words.count >= 2 { return words[0] + " " + words[1] }
        return ""
    }

    private static func wordCount(_ s: String) -> Int {
        s.split(whereSeparator: { $0.isWhitespace }).count
    }

    /// `collectionsOf(movies)` do site, com o `sagaName`.
    static func collections(_ movies: [BaseItem]) -> [MovieCollection] {
        var order: [String] = []
        var names: [String: String] = [:]
        var groups: [String: [BaseItem]] = [:]
        for m in movies {
            let name = sagaName(m.name)
            if name.isEmpty { continue }
            let key = OTAText.norm(name)
            if key.isEmpty { continue }
            if groups[key] == nil {
                order.append(key)
                names[key] = name
                groups[key] = []
            }
            groups[key]?.append(m)
        }
        var out: [MovieCollection] = []
        for key in order {
            guard let items = groups[key], items.count > 1 else { continue }
            let sorted = items.enumerated().sorted { a, b in
                let ya = a.element.productionYear ?? 0
                let yb = b.element.productionYear ?? 0
                if ya != yb { return ya < yb }
                return a.offset < b.offset
            }.map { $0.element }
            out.append(MovieCollection(key: key, name: names[key] ?? key, items: sorted))
        }
        return out
    }

    /// `collapseSagas(list)`: filmes fora de saga ficam; de cada saga sai um só
    /// representante, no lugar do primeiro filme dela na lista. O representante é, entre os
    /// filmes da saga que estão na lista (na ordem da saga): o primeiro com ponto salvo,
    /// senão o primeiro não assistido, senão o primeiro.
    static func collapseSagas(_ list: [BaseItem], sagas: [MovieCollection], sagaOf: [String: Int]) -> [BaseItem] {
        let inList = Set(list.map { $0.id })
        var emitted = Set<Int>()
        var out: [BaseItem] = []
        for m in list {
            guard let s = sagaOf[m.id], s < sagas.count else {
                out.append(m)
                continue
            }
            if emitted.contains(s) { continue }
            emitted.insert(s)
            let members = sagas[s].items.filter { inList.contains($0.id) }
            let rep = members.first(where: { $0.resumeSec > 0 })
                ?? members.first(where: { !$0.isPlayed })
                ?? members.first
                ?? m
            out.append(rep)
        }
        return out
    }

    private static func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        let union = a.union(b).count
        guard union > 0 else { return 0 }
        return Double(a.intersection(b).count) / Double(union)
    }

    /// Monta as prateleiras da Início. `movies` na ordem da biblioteca (DateCreated desc).
    static func layout(_ movies: [BaseItem]) -> HomeShelfLayout {
        let sagas = collections(movies)
        var sagaOf: [String: Int] = [:]
        for (i, c) in sagas.enumerated() {
            for m in c.items where sagaOf[m.id] == nil {
                sagaOf[m.id] = i
            }
        }

        let recent = Array(collapseSagas(movies, sagas: sagas, sagaOf: sagaOf).prefix(20))
        let sagaRows = sagas.filter { $0.items.count >= 4 }

        // Fileiras de gênero: "Adicionados" conta como já mostrada desde o início.
        var shown: [Set<String>] = [Set(recent.map { $0.id })]
        var rows: [GenreGroup] = []
        for g in Catalog.genres(movies) {
            if rows.count >= 5 { break }
            let items = collapseSagas(g.items, sagas: sagas, sagaOf: sagaOf)
            if items.count < 3 { continue }
            if items.count == recent.count && recent.count > 2 { continue }
            let ids = Set(items.map { $0.id })
            if shown.contains(where: { jaccard(ids, $0) >= 0.6 }) { continue }
            shown.append(ids)
            rows.append(GenreGroup(name: g.name, items: items))
        }

        return HomeShelfLayout(collections: sagas, recent: recent, sagaRows: sagaRows, genreRows: rows)
    }
}

/// Guarda o último `HomeShelfLayout` e só recalcula quando a biblioteca recarrega
/// (`revision`), para não refazer as contas a cada redesenho da Início.
final class HomeLayoutCache {
    private var revision: Int = -1
    private var count: Int = -1
    private var cached = HomeShelfLayout()

    func layout(movies: [BaseItem], revision: Int) -> HomeShelfLayout {
        if revision != self.revision || movies.count != count {
            cached = HomeCatalog.layout(movies)
            self.revision = revision
            count = movies.count
        }
        return cached
    }
}

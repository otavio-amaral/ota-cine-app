import Foundation

// Coleções do acervo (home.md, "prateleiras e coleções"): agrupadas pelo `sagaName`; na Início e
// na página da coleção o nome mostrado é o `sagaNome` do web v40.
//
// `Catalog.collections` (páginas de coleção, LibraryStore) usa este mesmo
// `collectionsOf`. A chave de cada coleção é `OTAText.norm(sagaName)`.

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

    // MARK: Nome da coleção (`sagaNome(c)` do web v40)

    /// O começo comum dos nomes dos filmes, palavra por palavra, sem a pontuação e as palavrinhas
    /// soltas do fim ("Harry Potter e a" → "Harry Potter"); só vale se for maior que `c.name`.
    static func sagaNome(_ c: MovieCollection) -> String {
        let words = c.items.map { $0.name.components(separatedBy: " ") }
        guard let first = words.first else { return c.name }
        var n = 0
        while n < first.count {
            let word = bareWord(first[n])
            let common = words.allSatisfy { w in
                n < w.count && !w[n].isEmpty && bareWord(w[n]) == word
            }
            if !common { break }
            n += 1
        }
        var t = first.prefix(n).joined(separator: " ")
        t = t.replacingOccurrences(of: "[:,\\-]+$", with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "( (e|o|a|de|do|da|no|na))+$", with: "",
                                   options: [.regularExpression, .caseInsensitive])
        // "Jogos Vorazes: A" perde o "A" e deixaria os dois-pontos soltos.
        t = t.replacingOccurrences(of: "[:,\\- ]+$", with: "", options: .regularExpression)
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.count > c.name.count ? t : c.name
    }

    /// A palavra sem o ":" ou a "," do fim.
    private static func bareWord(_ s: String) -> String {
        guard let last = s.last, last == ":" || last == "," else { return s }
        return String(s.dropLast())
    }
}

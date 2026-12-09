import Foundation

// Diário de canhotos (spec/recursos.md §5.2): a mesma conta do site (`buildStubs`,
// `milestones`, `byMonth` e `seat` em `cine-capsula/public/casa.js`), sem tela e sem rede.

/// Um canhoto: uma sessão terminada de um filme num dia.
struct DiarioCanhoto: Identifiable, Hashable, Sendable {
    let chave: String
    let item: BaseItem
    let quando: Date
    /// "Sessão nº 42" (ordem cronológica, a partir de 1).
    var numero: Int = 0
    /// Fileira A–L e poltrona 1–20 (hash estável da chave).
    var fila: String = "A"
    var poltrona: Int = 1
    /// A avaliação da pessoa para o filme, presa ao canhoto daquela sessão.
    var avaliacao: CasaAvaliacao?

    var id: String { chave + "|" + String(Int(quando.timeIntervalSince1970)) }
}

/// "Seu 50º filme", "Saga Harry Potter completa em 23 dias".
struct DiarioMarco: Identifiable, Hashable, Sendable {
    let quando: Date
    let texto: String

    var id: String { texto + "|" + String(quando.timeIntervalSince1970) }
}

/// Um mês do diário: "Dezembro de 2026 · 7 sessões", os canhotos (mais novos primeiro) e os
/// marcos daquele mês.
struct DiarioMes: Identifiable, Hashable, Sendable {
    let chave: Int
    let titulo: String
    var canhotos: [DiarioCanhoto]
    var marcos: [DiarioMarco]

    var id: Int { chave }
}

/// Saga para os marcos: nome e as chaves dos filmes.
struct DiarioSaga: Sendable {
    let nome: String
    let chaves: [String]
}

enum DiarioConta {
    /// FNV-1a de 32 bits dos bytes UTF-8 da chave.
    static func fnv1a(_ s: String) -> UInt32 {
        var h: UInt32 = 0x811c9dc5
        for b in s.utf8 {
            h ^= UInt32(b)
            h = h &* 0x01000193
        }
        return h
    }

    private static let filas: [String] = ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "K", "L"]

    /// Fila = "ABCDEFGHIJKL"[h % 12]; poltrona = 1 + (⌊h / 12⌋ % 20).
    static func lugar(_ chave: String) -> (fila: String, poltrona: Int) {
        let h = fnv1a(chave)
        return (filas[Int(h % 12)], 1 + Int((h / 12) % 20))
    }

    /// Canhotos em ordem cronológica, numerados, com o lugar e a avaliação.
    /// - vistos: filmes vistos do Jellyfin com `UserData.LastPlayedDate`.
    /// - historico: `fim` com `pos` ≥ 90% da duração e `visto` (revistas viram canhotos
    ///   separados; no mesmo dia, se juntam e fica a hora mais tarde).
    /// - avaliacoes: `GET /api/diario`; cada uma vai para o último canhoto do filme até 36 h
    ///   depois de avaliar (senão para o último canhoto dele).
    static func canhotos(vistos: [BaseItem], historico: [CasaHistoricoLinha], filmes: [BaseItem],
                         avaliacoes: [CasaAvaliacao]) -> [DiarioCanhoto] {
        var porId: [String: BaseItem] = [:]
        for m in vistos { porId[m.id] = m }
        for m in filmes { porId[m.id] = m }
        var mapa: [String: DiarioCanhoto] = [:]

        func juntar(_ m: BaseItem, _ quando: Date?) {
            guard let quando else { return }
            let chave = m.movieKey
            let k = chave + "|" + CasaData.chaveDia(quando)
            if let atual = mapa[k], atual.quando >= quando { return }
            mapa[k] = DiarioCanhoto(chave: chave, item: porId[m.id] ?? m, quando: quando)
        }

        for m in vistos {
            juntar(m, m.lastPlayedValue)
        }
        for linha in historico {
            guard linha.ev == "fim" || linha.ev == "visto", let m = porId[linha.item] else { continue }
            if linha.ev == "fim" {
                let duracao = m.runtimeSec
                guard duracao > 0, let pos = linha.pos, pos >= 0.9 * duracao else { continue }
            }
            juntar(m, linha.data)
        }

        var lista = mapa.values.sorted { a, b in
            if a.quando != b.quando { return a.quando < b.quando }
            return a.chave < b.chave
        }
        for i in lista.indices {
            lista[i].numero = i + 1
            let l = lugar(lista[i].chave)
            lista[i].fila = l.fila
            lista[i].poltrona = l.poltrona
        }
        for r in avaliacoes where !r.chave.isEmpty {
            let meus = lista.indices.filter { lista[$0].chave == r.chave }
            guard let ultimo = meus.last else { continue }
            var alvo = ultimo
            if let em = CasaLocal.date(r.em) {
                let limite = em.addingTimeInterval(1.5 * 86_400)
                if let antes = meus.last(where: { lista[$0].quando <= limite }) { alvo = antes }
            }
            lista[alvo].avaliacao = r
        }
        return lista
    }

    static let marcosFilmes: [Int] = [10, 25, 50, 100, 150, 200, 250, 300, 400, 500, 750, 1000]

    /// Marcos discretos: o Nº filme diferente e as sagas vistas inteiras (do primeiro ao último
    /// filme, em dias, no mínimo 1). Mais novos primeiro.
    static func marcos(_ canhotos: [DiarioCanhoto], sagas: [DiarioSaga]) -> [DiarioMarco] {
        var primeiro: [String: Date] = [:]
        var out: [DiarioMarco] = []
        for s in canhotos.sorted(by: { $0.quando < $1.quando }) {
            if primeiro[s.chave] != nil { continue }
            primeiro[s.chave] = s.quando
            if marcosFilmes.contains(primeiro.count) {
                out.append(DiarioMarco(quando: s.quando, texto: CasaTexto.marcoFilme(primeiro.count)))
            }
        }
        for g in sagas where g.chaves.count >= 2 {
            let datas = g.chaves.compactMap { primeiro[$0] }
            guard datas.count == g.chaves.count, let fim = datas.max(), let ini = datas.min() else { continue }
            let dias = max(1, Int((fim.timeIntervalSince(ini) / 86_400).rounded()))
            out.append(DiarioMarco(quando: fim.addingTimeInterval(0.001), texto: CasaTexto.marcoSaga(g.nome, dias: dias)))
        }
        return out.sorted { $0.quando > $1.quando }
    }

    /// Canhotos e marcos por mês, mais novos primeiro.
    static func porMes(_ canhotos: [DiarioCanhoto], marcos: [DiarioMarco]) -> [DiarioMes] {
        var grupos: [Int: DiarioMes] = [:]
        for s in canhotos.sorted(by: { $0.quando > $1.quando }) {
            let k = CasaData.chaveMes(s.quando)
            if grupos[k] == nil {
                grupos[k] = DiarioMes(chave: k, titulo: CasaData.mes(s.quando), canhotos: [], marcos: [])
            }
            grupos[k]?.canhotos.append(s)
        }
        for m in marcos {
            let k = CasaData.chaveMes(m.quando)
            if grupos[k] != nil { grupos[k]?.marcos.append(m) }
        }
        return grupos.values.sorted { $0.chave > $1.chave }
    }
}

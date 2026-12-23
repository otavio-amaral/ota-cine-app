import Foundation

// Capturas do simulador (tools/screenshots/CONTRACT.md, OTADemoCasa bolao/bolaopergunta/…):
// perguntas inventadas, só na memória. Nada disso roda fora do modo demo.

enum BolaoDemo {
    static let modos: Set<String> = ["bolao", "bolaopergunta", "bolaocriar", "bolaofim", "dublagens", "cenas"]

    private static let vi = CasaPessoa(id: "demo-vi", nome: "vi")
    private static let mae = CasaPessoa(id: "demo-mae", nome: "mãe")

    static func perguntas(_ modo: String, item: BaseItem, eu: CasaPessoa) -> [BolaoPergunta] {
        let fechada = pergunta("demo-b1", item: item, em: 1830, "Quem está mentindo?",
                               ["O professor", "O padrinho", "O rato", "Todo mundo"])
        var aberta = pergunta("demo-b2", item: item, em: 4215, "Ele volta antes do fim?",
                              ["Volta", "Não volta"])
        aberta.aberta = true
        aberta.meu = 0
        aberta.certa = 0
        aberta.palpites = [
            BolaoPalpite(de: vi, o: 0),
            BolaoPalpite(de: eu, o: 0),
            BolaoPalpite(de: mae, o: 1),
        ]
        switch modo {
        case "bolaofim": return [aberta]
        case "bolaopergunta": return [fechada]
        default: return [fechada, aberta]
        }
    }

    private static func pergunta(_ id: String, item: BaseItem, em: Double, _ texto: String,
                                 _ opcoes: [String]) -> BolaoPergunta {
        BolaoPergunta(id: id, chave: item.movieKey, itemId: item.id, serieId: nil, titulo: item.fullName,
                      de: vi, minha: false, em: em, pergunta: texto, opcoes: opcoes, meu: nil, pulei: false,
                      aberta: false, palpitaram: [vi, mae], certa: nil, palpites: nil)
    }

    static func resumos(item: BaseItem, filmes: [BaseItem]) -> [BolaoResumo] {
        let outro = filmes.first { $0.id != item.id } ?? item
        var l = [BolaoResumo(chave: item.movieKey, itemId: item.id, serieId: nil, titulo: item.fullName,
                             perguntas: 1, palpites: 2, faltam: 1, abertas: 0, quem: [vi, mae])]
        if outro.id != item.id {
            l.append(BolaoResumo(chave: outro.movieKey, itemId: outro.id, serieId: nil, titulo: outro.fullName,
                                 perguntas: 1, palpites: 1, faltam: 0, abertas: 0, quem: [mae]))
        }
        return l
    }
}

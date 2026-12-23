import Foundation

// Capturas do simulador (tools/screenshots/CONTRACT.md, OTADemoCasa dublagens/dublagem/…):
// cenas inventadas, só na memória. Nada disso roda fora do modo demo.

enum DublagemDemo {
    static let modos: Set<String> = ["dublagens", "dublagem", "dublagemfalas", "dublagemgravar", "cenas"]

    private static let vi = CasaPessoa(id: "demo-vi", nome: "vi")
    private static let mae = CasaPessoa(id: "demo-mae", nome: "mãe")

    static func cenas(_ modo: String, item: BaseItem, eu: CasaPessoa, filmes: [BaseItem]) -> [DublagemCena] {
        let outros = filmes.filter { $0.id != item.id }
        let segundo = outros.first ?? item
        let terceiro = outros.dropFirst().first ?? item

        let pronta = modo != "dublagemfalas" && modo != "dublagemgravar"
        var principal = base("demo-d1", titulo: "A reunião de condomínio", de: eu, minha: true, item: item, ini: 1806)
        principal.personagens = [
            DublagemPersonagem(id: "p1", nome: "Síndico", de: eu),
            DublagemPersonagem(id: "p2", nome: "Vizinha do 302", de: vi),
        ]
        principal.falas = falas(gravadas: pronta ? 4 : (modo == "dublagemgravar" ? 1 : 0))
        principal.chamada = modo != "dublagemfalas"
        principal.pronta = pronta
        principal.prontaEm = pronta ? CasaLocal.iso(Date().addingTimeInterval(-7200)) : nil
        principal.mix = pronta ? 3 : nil

        var convite = base("demo-d2", titulo: "Quem comeu meu bolo", de: vi, minha: false, item: segundo, ini: 2410)
        convite.personagens = [
            DublagemPersonagem(id: "p1", nome: "Detetive", de: vi),
            DublagemPersonagem(id: "p2", nome: "Suspeito", de: eu),
        ]
        convite.falas = falas(gravadas: 1)
        convite.chamada = true

        var espera = base("demo-d3", titulo: "Fila do pão", de: mae, minha: false, item: terceiro, ini: 905)
        espera.personagens = [
            DublagemPersonagem(id: "p1", nome: "Padeiro", de: mae),
            DublagemPersonagem(id: "p2", nome: "Cliente", de: vi),
        ]
        espera.falas = falas(gravadas: 1)
        espera.chamada = true

        return [principal, convite, espera]
    }

    private static func base(_ id: String, titulo: String, de: CasaPessoa, minha: Bool,
                             item: BaseItem, ini: Double) -> DublagemCena {
        DublagemCena(id: id, titulo: titulo, de: de, minha: minha, itemId: item.id, chave: item.movieKey,
                     serieId: nil, filme: item.name, ini: ini, dur: 24, estado: .roteiro,
                     chamada: false, pronta: false, prontaEm: nil, personagens: [], falas: [],
                     mix: nil, misturando: false, mixErro: false)
    }

    private static func falas(gravadas: Int) -> [DublagemFala] {
        let linhas: [(p: String, a: Double, b: Double, t: String)] = [
            ("p1", 1.2, 3.4, "Quem deixou a luz acesa?"),
            ("p2", 4.1, 6.3, "Foi o gato, de novo."),
            ("p1", 7.0, 9.6, "O gato paga condomínio?"),
            ("p2", 11.2, 13.8, "Paga mais que você."),
        ]
        var out: [DublagemFala] = []
        for (i, l) in linhas.enumerated() {
            var f = DublagemFala(id: "f\(i + 1)", p: l.p, a: l.a, b: l.b, t: l.t)
            if i < gravadas {
                f.gravada = true
                f.voz = "voz-demo.wav"
                f.desde = l.a - 0.4
            }
            out.append(f)
        }
        return out
    }
}

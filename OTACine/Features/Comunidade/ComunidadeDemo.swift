import Foundation

// Comunidade de mentira para as capturas do simulador (tools/screenshots/CONTRACT.md,
// `-OTADemoCasa comunidade…`, spec/recursos.md §11.5). Só na memória, sem rede. As pessoas são
// você (o usuário do demo), "vi", "mãe" e "ota", as mesmas dos outros modos da casa.

@MainActor
enum ComunidadeDemo {
    /// Modos de `-OTADemoCasa` que ligam a Comunidade.
    static let modos: Set<String> = [
        "comunidade", "comunidadelistas", "numeros", "editarperfil", "escrever", "adicionarlista", "editorlista",
    ]

    /// Ids das pessoas e das listas de mentira (as rotas `pessoa:` e `lista:` usam).
    static let vi = CasaPessoa(id: "demo-vi", nome: "vi")
    static let mae = CasaPessoa(id: "demo-mae", nome: "mãe")
    static let ota = CasaPessoa(id: "demo-ota", nome: "ota")
    static let listaVi = "demo-l1"
    static let listaOta = "demo-l2"
    static let listaMinha = "demo-l3"

    /// Monta tudo e entrega à loja. `alvo` = o filme da rota (senão o Prisioneiro de Azkaban).
    static func aplicar(_ modo: String, alvo: BaseItem, achar: (String) -> BaseItem?, eu: CasaPessoa,
                        store: ComunidadeStore) {
        guard modos.contains(modo) else { return }
        let agora = Date()
        func ha(_ horas: Double) -> String { CasaLocal.iso(agora.addingTimeInterval(-horas * 3600)) }

        let pedra = achar("Pedra Filosofal")
        let camara = achar("Câmara Secreta")
        let calice = achar("Cálice de Fogo")
        let ordem = achar("Ordem da Fênix")
        let lalaland = achar("La La Land")
        let aranha = achar("No Aranhaverso")
        let cantiga = achar("Cantiga")
        let incendios = achar("Incêndios")
        let esperanca = achar("Esperança")
        let devoradores = achar("Devoradores")

        func resenha(_ de: CasaPessoa, _ m: BaseItem?, estrelas: Int?, curtiu: Bool = false, frase: String? = nil,
                     texto: String? = nil, spoiler: Bool = false, revisto: Bool = false, horas: Double,
                     curtidas: Int = 0, comentarios: Int = 0, euCurti: Bool = false) -> ComunidadeResenha? {
            guard let m else { return nil }
            return ComunidadeResenha(de: de, chave: m.movieKey, itemId: m.id, titulo: m.name, estrelas: estrelas,
                                     curtiu: curtiu, frase: frase, texto: texto, spoiler: spoiler,
                                     vistoEm: ha(horas + 3), revisto: revisto, criada: ha(horas),
                                     atualizada: ha(horas), curtidas: curtidas, comentarios: comentarios,
                                     euCurti: euCurti)
        }

        // Resenhas: a de Vi no filme da rota tem spoiler e três comentários.
        let rVi = resenha(vi, alvo, estrelas: 5, curtiu: true,
                          texto: "O vira-tempo é a melhor ideia da saga inteira. Revi com a luz apagada e ainda "
                              + "arrepiei no final, quando tudo se encaixa.\nO Bicuço merecia um filme só dele.",
                          spoiler: true, horas: 2, curtidas: 2, comentarios: 3, euCurti: true)
        let rMae = resenha(mae, alvo, estrelas: 4, frase: "chorei com o Bicuço", horas: 30, curtidas: 1)
        let rOta = resenha(ota, alvo, estrelas: 4, texto: "A direção muda tudo: aqui a saga cresce e fica sombria.",
                           horas: 72)
        let rViLaLa = resenha(vi, lalaland, estrelas: 4, curtiu: true,
                              texto: "Saí cantarolando. O final dói do jeito certo.", horas: 5, curtidas: 1)
        let rMaePedra = resenha(mae, pedra, estrelas: nil, curtiu: true, horas: 26)
        let rEu = resenha(eu, aranha, estrelas: 5, curtiu: true,
                          texto: "Cada quadro parece uma página de quadrinho. Vi duas vezes seguidas.",
                          horas: 50, curtidas: 2, comentarios: 1)
        let rOtaInc = resenha(ota, incendios, estrelas: 5,
                              texto: "Saí calado. Um dos filmes mais fortes da Cápsula; vejam sem ler nada antes.",
                              horas: 100, curtidas: 2)
        let rViCantiga = resenha(vi, cantiga, estrelas: 3, frase: "longo, mas a Lucy Gray vale", revisto: true,
                                 horas: 140)

        // Listas.
        func filme(_ m: BaseItem?, _ nota: String? = nil) -> ComunidadeListaFilme? {
            guard let m else { return nil }
            return ComunidadeListaFilme(chave: m.movieKey, itemId: m.id, titulo: m.name, nota: nota)
        }
        let lVi = ComunidadeLista(id: listaVi, de: vi, titulo: "Para chorar no sofá",
                                  descricao: "Para ver\ncom o lenço do lado", numerada: false,
                                  curtidas: 3, comentarios: 1, criada: ha(20), atualizada: ha(20),
                                  filmes: [filme(lalaland, "o final"), filme(incendios), filme(pedra), filme(esperanca)]
                                      .compactMap { $0 })
        let lOta = ComunidadeLista(id: listaOta, de: ota, titulo: "Maratona Harry Potter",
                                   descricao: "Na ordem, um por noite.", numerada: true, curtidas: 2,
                                   criada: ha(60), atualizada: ha(60),
                                   filmes: [filme(pedra), filme(camara), filme(alvo, "o melhor"), filme(calice),
                                            filme(ordem)].compactMap { $0 })
        let lEu = ComunidadeLista(id: listaMinha, de: eu, titulo: "Domingo à noite", numerada: false, curtidas: 1,
                                  criada: ha(200), atualizada: ha(200),
                                  filmes: [filme(aranha, "para rever"), filme(lalaland), filme(devoradores)]
                                      .compactMap { $0 })
        let listas = [lVi, lOta, lEu]

        // Feed, mais novos primeiro.
        func viu(_ de: CasaPessoa, _ m: BaseItem?, horas: Double, revisto: Bool = false) -> ComunidadeFeedItem? {
            guard let m else { return nil }
            return ComunidadeFeedItem(tipo: .viu, t: ha(horas), de: de, chave: m.movieKey, itemId: m.id,
                                      titulo: m.name, revisto: revisto)
        }
        func avaliou(_ r: ComunidadeResenha?) -> ComunidadeFeedItem? {
            guard let r else { return nil }
            return ComunidadeFeedItem(tipo: .avaliou, t: r.atualizada ?? ha(1), de: r.de, avaliacao: r)
        }
        func criou(_ l: ComunidadeLista) -> ComunidadeFeedItem {
            ComunidadeFeedItem(tipo: .lista, t: l.criada ?? ha(1), de: l.de, lista: l)
        }
        let feedBruto: [ComunidadeFeedItem?] = [
            avaliou(rVi), viu(ota, esperanca, horas: 4), avaliou(rViLaLa), criou(lVi), avaliou(rMaePedra),
            viu(eu, camara, horas: 28, revisto: true), avaliou(rMae), avaliou(rEu), criou(lOta), avaliou(rOta),
            avaliou(rOtaInc), viu(vi, devoradores, horas: 120), avaliou(rViCantiga),
        ]
        let feed = feedBruto.compactMap { $0 }

        // Pessoas (eu primeiro, depois por atividade).
        func ref(_ m: BaseItem?, horas: Double) -> ComunidadeFilmeRef? {
            guard let m else { return nil }
            return ComunidadeFilmeRef(chave: m.movieKey, itemId: m.id, titulo: m.name, t: ha(horas))
        }
        let pessoas = [
            ComunidadePessoaResumo(id: eu.id, nome: eu.nome, vistos: 23, noAno: 14, avaliacoes: 1, listas: 1,
                                   ultimo: ref(camara, horas: 28)),
            ComunidadePessoaResumo(id: vi.id, nome: vi.nome, vistos: 48, noAno: 31, avaliacoes: 3, listas: 1,
                                   ultimo: ref(alvo, horas: 2)),
            ComunidadePessoaResumo(id: ota.id, nome: ota.nome, vistos: 312, noAno: 48, avaliacoes: 2, listas: 1,
                                   ultimo: ref(esperanca, horas: 4)),
            ComunidadePessoaResumo(id: mae.id, nome: mae.nome, vistos: 19, noAno: 12, avaliacoes: 2, listas: 0,
                                   ultimo: ref(pedra, horas: 26)),
        ]

        // Perfis.
        let mesAtual = Calendar.current.component(.month, from: agora) - 1
        func porMes(_ base: [Int]) -> [Int] {
            base.enumerated().map { i, v in i <= mesAtual ? v : 0 }
        }
        func sessao(_ de: CasaPessoa, _ m: BaseItem?, horas: Double, revisto: Bool = false,
                    _ r: ComunidadeResenha? = nil) -> ComunidadeSessao? {
            guard let m else { return nil }
            return ComunidadeSessao(t: ha(horas), uid: de.id, chave: m.movieKey, itemId: m.id, titulo: m.name,
                                    revisto: revisto, avaliacao: r)
        }
        func favorito(_ m: BaseItem?) -> ComunidadeFilmeRef? {
            guard let m else { return nil }
            return ComunidadeFilmeRef(chave: m.movieKey, itemId: m.id, titulo: m.name)
        }
        let perfilVi = ComunidadePerfil(
            pessoa: vi, bio: "Gosto de terror.\nE de musical.",
            favoritos: [favorito(lalaland), favorito(alvo), favorito(aranha), favorito(cantiga)].compactMap { $0 },
            stats: ComunidadeStats(vistos: 48, noAno: 31, horasNoAno: 62, media: 3.9, porEstrela: [0, 1, 4, 7, 5],
                                   porMes: porMes([2, 1, 3, 2, 4, 1, 3, 2, 2, 4, 3, 4]),
                                   series: ComunidadeStatsSeries(vistas: 3, noAno: 2, episodiosNoAno: 14, horasNoAno: 9)),
            diario: [sessao(vi, alvo, horas: 5, revisto: true, rVi), sessao(vi, lalaland, horas: 8, rViLaLa),
                     sessao(vi, devoradores, horas: 120), sessao(vi, cantiga, horas: 143, revisto: true, rViCantiga),
                     sessao(vi, incendios, horas: 24 * 9), sessao(vi, pedra, horas: 24 * 16),
                     sessao(vi, esperanca, horas: 24 * 21), sessao(vi, alvo, horas: 24 * 40, nil)].compactMap { $0 })
        let perfilEu = ComunidadePerfil(
            pessoa: eu, bio: nil, favoritos: [],
            stats: ComunidadeStats(vistos: 23, noAno: 14, horasNoAno: 29, media: 5, porEstrela: [0, 0, 0, 0, 1],
                                   porMes: porMes([1, 0, 2, 1, 1, 0, 2, 1, 1, 2, 1, 2])),
            diario: [sessao(eu, camara, horas: 28, revisto: true), sessao(eu, aranha, horas: 53, rEu),
                     sessao(eu, lalaland, horas: 24 * 12), sessao(eu, pedra, horas: 24 * 30)].compactMap { $0 })
        let perfilOta = ComunidadePerfil(
            pessoa: ota, bio: "Curador da Cápsula.",
            favoritos: [favorito(incendios), favorito(alvo), favorito(esperanca)].compactMap { $0 },
            stats: ComunidadeStats(vistos: 312, noAno: 48, horasNoAno: 96, media: 3.8, porEstrela: [1, 3, 9, 14, 8],
                                   porMes: porMes([4, 3, 5, 4, 3, 4, 5, 3, 4, 5, 4, 4])),
            diario: [sessao(ota, esperanca, horas: 4), sessao(ota, alvo, horas: 75, rOta),
                     sessao(ota, incendios, horas: 103, rOtaInc)].compactMap { $0 })
        let perfilMae = ComunidadePerfil(
            pessoa: mae, bio: nil, favoritos: [favorito(pedra)].compactMap { $0 },
            stats: ComunidadeStats(vistos: 19, noAno: 12, horasNoAno: 24, media: 4, porEstrela: [0, 0, 0, 1, 0],
                                   porMes: porMes([1, 1, 0, 2, 1, 1, 0, 1, 2, 1, 1, 1])),
            diario: [sessao(mae, pedra, horas: 29, rMaePedra), sessao(mae, alvo, horas: 33, rMae)].compactMap { $0 })

        var resenhasDe: [String: [ComunidadeResenha]] = [:]
        resenhasDe[vi.id] = [rVi, rViLaLa, rViCantiga].compactMap { $0 }
        resenhasDe[eu.id] = [rEu].compactMap { $0 }
        resenhasDe[ota.id] = [rOta, rOtaInc].compactMap { $0 }
        resenhasDe[mae.id] = [rMaePedra, rMae].compactMap { $0 }

        // "Da comunidade" no filme da rota.
        var filmes: [String: ComunidadeFilme] = [:]
        filmes[alvo.movieKey] = ComunidadeFilme(
            media: 4.3, total: 3, porEstrela: [0, 0, 0, 2, 1],
            avaliacoes: [rVi, rMae, rOta].compactMap { $0 },
            viram: [ComunidadeViu(de: vi, vezes: 2, ultimo: ha(5)), ComunidadeViu(de: mae, vezes: 1, ultimo: ha(33)),
                    ComunidadeViu(de: ota, vezes: 3, ultimo: ha(75))],
            listas: [lOta])

        var minhas: [String: ComunidadeMinha] = [:]
        if let r = rEu {
            minhas[r.chave] = ComunidadeMinha(chave: r.chave, itemId: r.itemId, titulo: r.titulo, estrelas: r.estrelas,
                                              texto: r.texto, curtiu: r.curtiu, vistoEm: r.vistoEm,
                                              criada: r.criada, atualizada: r.atualizada)
        }

        // Comentários.
        var comentarios: [String: [ComunidadeComentario]] = [:]
        if let r = rVi {
            comentarios[r.alvo] = [
                ComunidadeComentario(id: "demo-c1", alvo: r.alvo, de: mae, texto: "eu também arrepiei no final",
                                     t: ha(1.6)),
                ComunidadeComentario(id: "demo-c2", alvo: r.alvo, de: ota, texto: "o Bicuço merece mesmo",
                                     t: ha(1.1)),
                ComunidadeComentario(id: "demo-c3", alvo: r.alvo, de: eu, texto: "revi ontem por causa disso 😄",
                                     t: ha(0.4)),
            ]
        }
        if let r = rEu {
            comentarios[r.alvo] = [
                ComunidadeComentario(id: "demo-c4", alvo: r.alvo, de: vi, texto: "concordo demais", t: ha(1.2)),
            ]
        }
        comentarios[lVi.alvo] = [
            ComunidadeComentario(id: "demo-c5", alvo: lVi.alvo, de: eu, texto: "boa lista", t: ha(18)),
        ]

        // Avisos (3 não lidos), com o chamado para dublar (§14).
        var avisos: [ComunidadeAviso] = [
            ComunidadeAviso(tipo: .dublar, t: ha(0.5), de: vi, alvo: ComunidadeAlvo.dublagem("demo-d1"),
                            titulo: alvo.name),
            ComunidadeAviso(tipo: .dublou, t: ha(26), de: mae, alvo: ComunidadeAlvo.dublagem("demo-d1"),
                            titulo: alvo.name),
        ]
        if let r = rEu {
            avisos.append(ComunidadeAviso(tipo: .comentou, t: ha(1.2), de: vi, alvo: r.alvo, titulo: r.titulo,
                                          trecho: "concordo demais"))
            avisos.append(ComunidadeAviso(tipo: .curtiu, t: ha(1.3), de: vi, alvo: r.alvo, titulo: r.titulo))
        }
        if let r = rVi {
            avisos.append(ComunidadeAviso(tipo: .respondeu, t: ha(1.1), de: ota, alvo: r.alvo, titulo: r.titulo))
        }
        avisos.append(ComunidadeAviso(tipo: .curtiu, t: ha(30), de: mae, alvo: lEu.alvo, titulo: lEu.titulo))
        avisos.sort { $0.t > $1.t }

        // Assistindo agora (§11.3): Vi vendo e ota com o filme pausado.
        func vendo(_ de: CasaPessoa, _ m: BaseItem?, parte: Double, pausado: Bool = false) -> ComunidadeVivo? {
            guard let m else { return nil }
            let dur = m.runtimeSec > 0 ? m.runtimeSec : 7200
            return ComunidadeVivo(de: de, itemId: m.id, chave: m.movieKey, tipo: "filme", titulo: m.name,
                                  pos: dur * parte, dur: dur, pausado: pausado)
        }
        let vivos = [vendo(vi, calice, parte: 0.42), vendo(ota, ordem, parte: 0.71, pausado: true)].compactMap { $0 }

        store.aplicarDemo(pessoas: pessoas, feed: feed, listas: listas,
                          perfis: [perfilEu, perfilVi, perfilOta, perfilMae], resenhasDe: resenhasDe,
                          filmes: filmes, minhas: minhas, comentarios: comentarios, avisos: avisos, naoLidos: 3,
                          aba: modo == "numeros" ? .numeros : nil,
                          editarPerfil: modo == "editarperfil",
                          abaListas: modo == "comunidadelistas",
                          adicionarLista: modo == "adicionarlista",
                          editarLista: modo == "editorlista",
                          vivos: vivos)
    }
}

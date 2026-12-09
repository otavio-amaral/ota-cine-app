import SwiftUI
import Combine

// Nossa lista (spec/recursos.md §8): uma lista por par de pessoas, guardada no servidor da casa.
// O botão "＋ Nossa lista" do Detalhe, a prateleira "Nossa lista · com Vi" da Início (o cartão
// abre a Sessão a dois do progresso conjunto) e o "Sem trapaça", que pergunta antes de tocar
// sozinho um filme da lista (no `PlaybackLauncher.play`, a função central de tocar).
// Os textos são os do site (`cine-capsula/public/casa.js`), sem artigo antes de nome (§0.3.2).

// MARK: - Textos

enum NossaListaTexto {
    static let rotulo = "Nossa lista"
    static let adicionar = "＋ Nossa lista"
    static let comQuem = "Com quem?"
    static let pronto = "Pronto"
    static let naoMudou = "Não consegui mudar a Nossa lista."
    /// Estado do botão (o `title` do site): "Na Nossa lista com Vi".
    static func na(_ nomes: String) -> String { "Na Nossa lista com " + nomes }
    static func entrou(_ nome: String) -> String { "Na Nossa lista com \(nome)." }
    static func saiu(_ nome: String) -> String { "Fora da Nossa lista com \(nome)." }
    /// "Duna · Nossa lista" (subtítulo do "Com quem?").
    static func subtitulo(_ titulo: String) -> String { titulo + " · Nossa lista" }
    static func prateleira(_ nome: String) -> String { "Nossa lista · com " + nome }
    /// "Juntos · paramos em 1:12" (horas:minutos).
    static func juntos(_ segundos: Double) -> String { "Juntos · paramos em " + hm(segundos) }
    static func assistirCom(_ nome: String) -> String { "assistir com " + nome }
    // "Sem trapaça"
    static func trapaca(_ nomes: String) -> String { "Esse é da Nossa lista. Assistir sem \(nomes)?" }
    static func chamar(_ nome: String) -> String { "Chamar " + nome }
    static let mesmoAssim = "Assistir mesmo assim"
    static let cancelar = "Cancelar"

    /// "1:12": horas e minutos (segundos truncados).
    static func hm(_ segundos: Double) -> String {
        let s = segundos.isFinite ? max(0, Int(segundos.rounded(.down))) : 0
        return "\(s / 3600):" + String(format: "%02d", (s % 3600) / 60)
    }

    /// "Vi", "Vi e Mãe", "Vi, Mãe e Léo".
    static func juntar(_ nomes: [String]) -> String {
        guard nomes.count > 1, let ultimo = nomes.last else { return nomes.joined() }
        return nomes.dropLast().joined(separator: ", ") + " e " + ultimo
    }
}

// MARK: - API (§8)

extension CasaAPI {
    /// `POST /api/nossa-lista {com, chave, itemId, titulo}` ou `DELETE /api/nossa-lista {com, chave}`.
    /// Devolve a lista com a pessoa como ficou (`itens` vazio quando a lista acabou).
    /// O DELETE leva `com` e `chave` no corpo e também na query (o servidor aceita os dois).
    func mudarNossaLista(adicionar: Bool, com: String, chave: String, itemId: String,
                         titulo: String) async throws -> CasaNossaLista? {
        let data: Data
        if adicionar {
            data = try await send("POST", "/nossa-lista", json: [
                "com": com, "chave": chave, "itemId": itemId, "titulo": titulo,
            ])
        } else {
            data = try await send("DELETE", "/nossa-lista",
                                  query: [URLQueryItem(name: "com", value: com),
                                          URLQueryItem(name: "chave", value: chave)],
                                  json: ["com": com, "chave": chave])
        }
        return try? JSONDecoder().decode(CasaNossaLista.self, from: data)
    }
}

// MARK: - Loja

@MainActor
final class NossaListaStore: ObservableObject {
    /// A folha "Esse é da Nossa lista. Assistir sem Vi?".
    struct Trapaca: Identifiable {
        let id = UUID()
        let item: BaseItem
        /// Com quem o filme está na Nossa lista.
        let pessoas: [CasaPessoa]
    }

    enum EscolhaTrapaca: Equatable {
        /// "Assistir mesmo assim".
        case solo
        /// Cancelar (ou fechou a folha).
        case cancelar
        /// "Chamar Vi": abre a Sessão a dois.
        case chamar(CasaPessoa)
    }

    /// Uma prateleira "Nossa lista · com Vi" (os filmes que existem no acervo).
    struct Prateleira: Identifiable {
        let pessoa: CasaPessoa
        /// "Vi" (primeira letra em maiúscula).
        let nome: String
        let itens: [BaseItem]
        /// Progresso conjunto em segundos, pelo `Id` do filme.
        let segundos: [String: Double]

        var id: String { pessoa.id }
    }

    @Published var trapaca: Trapaca?
    /// Pessoas com uma troca em andamento (os botões do "Com quem?" não repetem).
    @Published private(set) var mudando: Set<String> = []

    private let session: SessionStore
    private let casa: CasaStore
    private let toasts: ToastCenter
    private weak var sessao: SessaoStore?
    private let isDemo = DemoMode.isActive
    private var continuacao: CheckedContinuation<EscolhaTrapaca, Never>?

    init(session: SessionStore, casa: CasaStore, toasts: ToastCenter, sessao: SessaoStore) {
        self.session = session
        self.casa = casa
        self.toasts = toasts
        self.sessao = sessao
    }

    // MARK: Derivados

    /// O botão e a prateleira só existem com a API da casa (§0.2).
    var disponivel: Bool { casa.temAPI == true }

    /// As listas (uma por pessoa) que têm o filme.
    func listasCom(chave: String) -> [CasaNossaLista] {
        casa.nossaLista.filter { l in
            guard let p = l.com, !p.id.isEmpty else { return false }
            return l.contem(chave)
        }
    }

    /// Com quem o filme está na Nossa lista.
    func pessoasCom(_ item: BaseItem) -> [CasaPessoa] {
        listasCom(chave: item.movieKey).compactMap { $0.com }
    }

    /// "Vi e Mãe" (vazio = fora da Nossa lista).
    func nomesCom(_ item: BaseItem) -> String {
        NossaListaTexto.juntar(pessoasCom(item).map { CasaTexto.nome($0.nome) })
    }

    func naLista(_ item: BaseItem, com pessoa: CasaPessoa) -> Bool {
        casa.lista(com: pessoa.id)?.contem(item.movieKey) == true
    }

    // MARK: Botão do Detalhe

    /// Toque no "＋ Nossa lista". Sem ninguém: o aviso; com uma pessoa: liga/desliga na hora;
    /// com mais de uma: devolve true e o botão abre o "Com quem?".
    func tocarBotao(_ item: BaseItem) -> Bool {
        let pessoas = casa.pessoas
        if pessoas.isEmpty {
            sessao?.mensagem = SessaoStore.Mensagem(titulo: NossaListaTexto.rotulo, texto: SessaoTexto.ninguem)
            return false
        }
        if pessoas.count == 1, let unica = pessoas.first {
            alternar(item, com: unica)
            return false
        }
        return true
    }

    /// Liga/desliga com uma pessoa, com os toasts do site ("Na Nossa lista com Vi." e
    /// "Fora da Nossa lista com Vi." com Desfazer).
    func alternar(_ item: BaseItem, com pessoa: CasaPessoa) {
        guard !mudando.contains(pessoa.id) else { return }
        let estava = naLista(item, com: pessoa)
        let nome = CasaTexto.nome(pessoa.nome)
        Task { @MainActor in
            do {
                try await self.mudar(item, com: pessoa, adicionar: !estava)
                if !estava {
                    self.toasts.show(NossaListaTexto.entrou(nome), duration: 2600)
                } else {
                    self.toasts.show(NossaListaTexto.saiu(nome)) { [weak self] in
                        guard let self else { return }
                        Task { @MainActor in
                            do {
                                try await self.mudar(item, com: pessoa, adicionar: true)
                            } catch {
                                if NossaListaStore.relatar(error) { self.toasts.show(NossaListaTexto.naoMudou) }
                            }
                        }
                    }
                }
            } catch {
                if NossaListaStore.ja404(error), estava {
                    // Já tinha saído em outro aparelho: só atualiza.
                    await self.recarregar()
                    return
                }
                if NossaListaStore.relatar(error) { self.toasts.show(NossaListaTexto.naoMudou) }
            }
        }
    }

    /// Uma pessoa do "Com quem?" (sem toast; o erro vai para a linha da folha). Devolve o erro.
    func alternarNaFolha(_ item: BaseItem, com pessoa: CasaPessoa) async -> String? {
        guard !mudando.contains(pessoa.id) else { return nil }
        let estava = naLista(item, com: pessoa)
        do {
            try await mudar(item, com: pessoa, adicionar: !estava)
            return nil
        } catch {
            if NossaListaStore.ja404(error), estava {
                await recarregar()
                return nil
            }
            return NossaListaStore.relatar(error) ? NossaListaTexto.naoMudou : nil
        }
    }

    /// 401 (vai para o login) e cancelado não mostram erro.
    private static func relatar(_ error: Error) -> Bool {
        guard let e = error as? CasaAPIError else { return true }
        return e != .login && e != .cancelado
    }

    private static func ja404(_ error: Error) -> Bool {
        if let e = error as? CasaAPIError, case .http(let code, _) = e, code == 404 { return true }
        return false
    }

    private func mudar(_ item: BaseItem, com pessoa: CasaPessoa, adicionar: Bool) async throws {
        let chave = item.movieKey
        if isDemo {
            // Capturas: muda só na memória.
            let atual = casa.lista(com: pessoa.id)
            var itens = (atual?.itens ?? []).filter { $0.chave != chave }
            var progresso = atual?.progresso ?? [:]
            if adicionar {
                itens.append(CasaNossaListaItem(chave: chave, itemId: item.id, titulo: item.name,
                                                por: casa.eu, em: CasaLocal.iso(Date())))
            } else {
                progresso[chave] = nil
            }
            guardar(CasaNossaLista(com: pessoa, itens: itens, progresso: progresso), com: pessoa)
            return
        }
        guard let api = casa.api, let uid = session.client?.userId else { throw CasaAPIError.semAPI }
        mudando.insert(pessoa.id)
        defer { mudando.remove(pessoa.id) }
        let lista = try await api.mudarNossaLista(adicionar: adicionar, com: pessoa.id, chave: chave,
                                                  itemId: item.id, titulo: item.name)
        guard session.client?.userId == uid else { return }
        if let lista {
            guardar(lista, com: pessoa)
        } else {
            await recarregar()
        }
    }

    /// Guarda a lista que o servidor devolveu (lista vazia some), como o `guardarLista` do site.
    private func guardar(_ lista: CasaNossaLista, com pessoa: CasaPessoa) {
        var todas = casa.nossaLista.filter { l in
            !(l.com?.isSame(asUserId: pessoa.id) ?? false)
        }
        if !lista.itens.isEmpty || !lista.progresso.isEmpty {
            let com: CasaPessoa
            if let c = lista.com, !c.id.isEmpty {
                com = c
            } else {
                com = pessoa
            }
            todas.append(CasaNossaLista(com: com, itens: lista.itens, progresso: lista.progresso))
        }
        casa.trocarNossaLista(todas)
    }

    /// `GET /api/nossa-lista` de novo (mudou em outro aparelho).
    func recarregar() async {
        guard !isDemo, let api = casa.api, let uid = session.client?.userId else { return }
        guard let listas = try? await api.nossaLista() else { return }
        guard session.client?.userId == uid else { return }
        casa.trocarNossaLista(listas)
    }

    // MARK: Prateleiras da Início

    /// Uma prateleira por pessoa (por nome, pt-BR), com os filmes que estão no acervo: os que têm
    /// progresso conjunto primeiro (o mais recente antes), depois os mais novos na lista.
    func prateleiras(_ movies: [BaseItem]) -> [Prateleira] {
        guard casa.temAPI == true, !casa.nossaLista.isEmpty, !movies.isEmpty else { return [] }
        var porChave: [String: BaseItem] = [:]
        var porId: [String: BaseItem] = [:]
        for m in movies {
            let k = m.movieKey
            if porChave[k] == nil { porChave[k] = m }
            porId[m.id] = m
        }
        var out: [Prateleira] = []
        for lista in casa.nossaLista {
            guard let pessoa = lista.com, !pessoa.id.isEmpty else { continue }
            var itens: [BaseItem] = []
            var vistos = Set<String>()
            var segundos: [String: Double] = [:]
            for entrada in NossaListaStore.ordem(lista) {
                var achado = porChave[entrada.chave]
                if achado == nil, let id = entrada.itemId { achado = porId[id] }
                guard let m = achado, !vistos.contains(m.id) else { continue }
                vistos.insert(m.id)
                itens.append(m)
                if let p = lista.progresso[entrada.chave], p.seg > 0 { segundos[m.id] = p.seg }
            }
            guard !itens.isEmpty else { continue }
            out.append(Prateleira(pessoa: pessoa, nome: CasaTexto.nome(pessoa.nome), itens: itens, segundos: segundos))
        }
        return out.sorted { a, b in OTAText.ptBRAscending(a.nome, b.nome) }
    }

    private struct Ordenado {
        let n: Int
        let item: CasaNossaListaItem
        let progresso: Double
        let em: Double
    }

    /// `nossaOrdem` do site.
    static func ordem(_ lista: CasaNossaLista) -> [CasaNossaListaItem] {
        var tmp: [Ordenado] = []
        for (n, item) in lista.itens.enumerated() where !item.chave.isEmpty {
            var p: Double = 0
            if let pr = lista.progresso[item.chave], pr.seg > 0 {
                p = CasaLocal.date(pr.em)?.timeIntervalSince1970 ?? 1
            }
            let e = CasaLocal.date(item.em)?.timeIntervalSince1970 ?? 0
            tmp.append(Ordenado(n: n, item: item, progresso: p, em: e))
        }
        tmp.sort { a, b in
            if a.progresso != b.progresso { return a.progresso > b.progresso }
            if a.em != b.em { return a.em > b.em }
            return a.n < b.n
        }
        return tmp.map { $0.item }
    }

    /// Cartão da prateleira: a Sessão a dois com a pessoa, do progresso conjunto (a Sessão a dois
    /// busca a Nossa lista na hora, como o site).
    func abrirSessao(_ item: BaseItem, com pessoa: CasaPessoa) {
        sessao?.chamar(pessoa, para: item)
    }

    // MARK: "Sem trapaça" (no PlaybackLauncher.play)

    /// Tocar sozinho um filme da Nossa lista pergunta antes. Devolve true para tocar; false para
    /// não tocar (Cancelar, ou "Chamar Vi", que abre a Sessão a dois).
    func semTrapaca(item: BaseItem) async -> Bool {
        guard session.isLoggedIn, casa.temAPI == true else { return true }
        if let sessao, sessao.fase != .inativa { return true }
        let pessoas = pessoasCom(item)
        guard !pessoas.isEmpty else { return true }
        // Uma pergunta por vez: a anterior conta como cancelada.
        responder(.cancelar)
        let escolha = await withCheckedContinuation { (c: CheckedContinuation<EscolhaTrapaca, Never>) in
            continuacao = c
            trapaca = Trapaca(item: item, pessoas: pessoas)
        }
        switch escolha {
        case .solo:
            // Deixa a folha terminar de fechar antes de outra (a do Modo cama) abrir.
            try? await Task.sleep(nanoseconds: 450_000_000)
            return true
        case .cancelar:
            return false
        case .chamar(let pessoa):
            try? await Task.sleep(nanoseconds: 450_000_000)
            sessao?.chamar(pessoa, para: item)
            return false
        }
    }

    /// Um dos botões da folha.
    func escolherTrapaca(_ escolha: EscolhaTrapaca) {
        if trapaca != nil { trapaca = nil }
        responder(escolha)
    }

    /// A folha fechou (arrastando para baixo ou depois de escolher).
    func fechouTrapaca() {
        if trapaca != nil { trapaca = nil }
        responder(.cancelar)
    }

    private func responder(_ e: EscolhaTrapaca) {
        guard let c = continuacao else { return }
        continuacao = nil
        c.resume(returning: e)
    }

    // MARK: Conta

    func entrouConta() {
        fechouTrapaca()
        if !mudando.isEmpty { mudando = [] }
    }

    func saiuConta() {
        fechouTrapaca()
        if !mudando.isEmpty { mudando = [] }
    }

    // MARK: Modo demo (OTADemoCasa trapaca)

    /// Capturas: a folha "Sem trapaça" aberta sobre o Detalhe, sem tocar nada depois.
    func demoTrapaca(_ item: BaseItem) {
        guard isDemo else { return }
        let pessoas = pessoasCom(item)
        guard !pessoas.isEmpty else { return }
        trapaca = Trapaca(item: item, pessoas: pessoas)
    }
}

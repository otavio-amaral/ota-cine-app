import SwiftUI
import UIKit

// Diário de canhotos (spec/recursos.md §5): a tela "Meu diário", o "E aí?" depois de 90% de
// um filme (uma vez por filme e pessoa, `cine.eai.<uid>`) e a linha "Na casa" do Detalhe
// (revelação às cegas, `GET /api/diario/:chave`).

@MainActor
final class DiarioStore: ObservableObject {
    enum Carga: Equatable, Sendable {
        case carregando
        case pronto
    }

    /// Folha "E aí?" de um filme.
    struct FolhaEai: Identifiable, Equatable {
        let id = UUID()
        let item: BaseItem
    }

    /// `{minha, outras, contagem}` por chave do filme (Detalhe e folha).
    @Published private(set) var porChave: [String: CasaDiarioFilme] = [:]
    @Published var folha: FolhaEai?
    /// Tela "Meu diário".
    @Published private(set) var meses: [DiarioMes] = []
    @Published private(set) var totalSessoes = 0
    @Published private(set) var carga: Carga = .carregando

    private let session: SessionStore
    private let library: LibraryStore
    private let casa: CasaStore
    private let playback: PlaybackLauncher
    private let isDemo = DemoMode.isActive
    private var diarioTask: Task<Void, Never>?
    /// Capturas: avaliações de mentira (OTADemoCasa).
    private var demoAvaliacoes: [CasaAvaliacao] = []
    private var demoVistos: [BaseItem] = []

    init(session: SessionStore, library: LibraryStore, casa: CasaStore, playback: PlaybackLauncher) {
        self.session = session
        self.library = library
        self.casa = casa
        self.playback = playback
    }

    // MARK: Conta

    func entrouConta() { limpar() }
    func saiuConta() { limpar() }

    private func limpar() {
        diarioTask?.cancel()
        diarioTask = nil
        porChave = [:]
        folha = nil
        meses = []
        totalSessoes = 0
        carga = .carregando
    }

    // MARK: Detalhe ("Na casa")

    /// O Detalhe abriu: busca `{minha, outras, contagem}` do filme (sem a API, nada).
    func abriuDetalhe(_ item: BaseItem) async {
        guard !isDemo else { return }
        if casa.temAPI == nil { await casa.carregar() }
        guard casa.temAPI == true, let api = casa.api, let uid = session.client?.userId else { return }
        let chave = item.movieKey
        guard let r = try? await api.diario(chave: chave) else { return }
        guard session.client?.userId == uid else { return }
        if porChave[chave] != r { porChave[chave] = r }
    }

    func filme(_ item: BaseItem) -> CasaDiarioFilme? {
        porChave[item.movieKey]
    }

    // MARK: "E aí?" (§5.3)

    /// Fechou o player (ou parou o cast) em `posicao` de `duracao`: depois de 90%, uma vez por
    /// filme e pessoa, sobe a folha (se a pessoa ainda não avaliou).
    func talvezPerguntar(item: BaseItem, posicao: Double, duracao: Double) {
        guard !isDemo, let uid = OTAText.nonEmpty(session.client?.userId) else { return }
        let dur = duracao > 0 ? duracao : item.runtimeSec
        guard dur > 0, posicao.isFinite, posicao >= 0.9 * dur else { return }
        let chave = item.movieKey
        guard !perguntados(uid).contains(chave) else { return }
        Task { @MainActor in
            if self.casa.temAPI != true { await self.casa.carregar() }
            // Sem a API não dá para guardar.
            guard self.casa.temAPI == true, let api = self.casa.api, self.session.client?.userId == uid else { return }
            guard let r = try? await api.diario(chave: chave) else { return }
            guard self.session.client?.userId == uid else { return }
            self.porChave[chave] = r
            if r.minha != nil {
                // Já avaliou (em outro aparelho, por exemplo).
                self.marcarPerguntado(chave, uid)
                return
            }
            // O player sai da tela antes.
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard self.folha == nil, self.playback.request == nil, self.session.client?.userId == uid else { return }
            self.marcarPerguntado(chave, uid)
            self.folha = FolhaEai(item: item)
        }
    }

    /// "N pessoas avaliaram · avalie para ver" do Detalhe.
    func abrirFolha(_ item: BaseItem) {
        folha = FolhaEai(item: item)
    }

    private func perguntados(_ uid: String) -> [String] {
        CasaLocal.read([String].self, CasaLocal.eaiKey(uid)) ?? []
    }

    private func marcarPerguntado(_ chave: String, _ uid: String) {
        var lista = perguntados(uid).filter { $0 != chave }
        lista.append(chave)
        CasaLocal.write(Array(lista.suffix(800)), CasaLocal.eaiKey(uid))
    }

    /// `POST /api/diario` e depois `GET /api/diario/:chave` (para revelar as outras). false = erro.
    func avaliar(item: BaseItem, estrelas: Int?, com: [String], frase: String) async -> Bool {
        let chave = item.movieKey
        let f = String(frase.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140))
        if isDemo {
            let minha = CasaAvaliacao(chave: chave, itemId: item.id, titulo: item.name, estrelas: estrelas,
                                      frase: f.isEmpty ? nil : f, com: com, em: CasaLocal.iso(Date()))
            let atual = porChave[chave]
            porChave[chave] = CasaDiarioFilme(minha: minha, outras: atual?.outras ?? [],
                                              contagem: atual?.contagem ?? 0)
            return true
        }
        guard let api = casa.api, casa.temAPI == true, let uid = session.client?.userId else { return false }
        do {
            try await api.avaliar(chave: chave, itemId: item.id, titulo: item.name, estrelas: estrelas,
                                  frase: f.isEmpty ? nil : f, com: com)
        } catch {
            return false
        }
        guard session.client?.userId == uid else { return false }
        if let r = try? await api.diario(chave: chave), session.client?.userId == uid {
            porChave[chave] = r
        }
        return true
    }

    // MARK: "Meu diário" (§5.2)

    /// Monta os canhotos: vistos do Jellyfin (a lista em memória) mais `GET /api/historico`,
    /// com as avaliações de `GET /api/diario`.
    func carregarDiario() async {
        diarioTask?.cancel()
        let task = Task { @MainActor in await self.montar() }
        diarioTask = task
        await task.value
    }

    private func montar() async {
        if meses.isEmpty { carga = .carregando }
        await library.ensureLoaded()
        let uid = session.client?.userId
        var historico: [CasaHistoricoLinha] = []
        var avaliacoes: [CasaAvaliacao] = []
        if isDemo {
            avaliacoes = demoAvaliacoes
        } else {
            if casa.temAPI == nil { await casa.carregar() }
            if casa.temAPI == true, let api = casa.api {
                async let h: [CasaHistoricoLinha]? = try? await api.historico()
                async let a: [CasaAvaliacao]? = try? await api.diarioTodo()
                historico = (await h) ?? []
                avaliacoes = (await a) ?? []
            }
        }
        if Task.isCancelled || session.client?.userId != uid { return }
        let filmes = library.movies
        var vistos: [BaseItem] = []
        for m in filmes where library.isPlayed(m) {
            let p = library.patched(m)
            if p.lastPlayedValue != nil { vistos.append(p) }
        }
        if isDemo && !demoVistos.isEmpty { vistos = demoVistos }
        let canhotos = DiarioConta.canhotos(vistos: vistos, historico: historico, filmes: filmes,
                                            avaliacoes: avaliacoes)
        let sagas = library.collections.map { c in DiarioSaga(nome: c.name, chaves: c.items.map { $0.movieKey }) }
        let marcos = DiarioConta.marcos(canhotos, sagas: sagas)
        let novos = DiarioConta.porMes(canhotos, marcos: marcos)
        if meses != novos { meses = novos }
        if totalSessoes != canhotos.count { totalSessoes = canhotos.count }
        carga = .pronto
    }

    // MARK: Modo demo (OTADemoCasa)

    /// Canhotos, avaliações e "Na casa" de mentira (sem rede).
    func aplicarDemo(vistos: [BaseItem], avaliacoes: [CasaAvaliacao], filmes: [String: CasaDiarioFilme]) {
        guard isDemo else { return }
        demoVistos = vistos
        demoAvaliacoes = avaliacoes
        porChave = filmes
    }

    /// Abre a folha "E aí?" (capturas).
    func demoAbrirFolha(_ item: BaseItem) {
        guard isDemo else { return }
        folha = FolhaEai(item: item)
    }
}

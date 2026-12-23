import SwiftUI
import Combine
import UIKit

// Canal OTA (spec/recursos.md §13): a grade (uma cópia só para todas as telas), o relógio do
// servidor, quem está vendo e a porta de entrada do ao vivo.

@MainActor
final class CanalStore: ObservableObject {
    private let session: SessionStore
    private let casa: CasaStore
    private let library: LibraryStore
    private let playback: PlaybackLauncher
    private let sessao: SessaoStore
    private let cast: CastController
    private let toasts: ToastCenter

    /// O canal ao vivo está na tela (filme do momento ou intervalo).
    @Published private(set) var aberto = false
    @Published private(set) var grade: CanalGrade?
    /// Quem está no canal agora.
    @Published private(set) var vendo: [CasaPessoa] = []
    /// A leitura falhou e não há grade para mostrar.
    @Published private(set) var falhou = false
    /// O servidor não tem o canal (404 ou sem a API da casa): some sem erro.
    @Published private(set) var semCanal = false
    /// Motor do ao vivo, enquanto `aberto`.
    private(set) var aoVivo: CanalAoVivoModel?

    /// Todos os títulos, na ordem do horário, com o bloco e o dia.
    private(set) var itens: [CanalItem] = []

    /// `servidor = aparelho + desvio` (ms). O relógio que vale é o do servidor.
    private var desvio: Double = 0
    private var rtt: Double = .infinity
    /// Quando a grade foi lida (ms do aparelho).
    private var lidaEm: Double = 0
    private var leitura: Task<Bool, Never>?
    private var ultimoPulso: Double = 0
    private var entrando = false
    /// Muda ao sair ou trocar de conta: resposta atrasada da conta anterior não entra.
    private var conta = 0
    private var cancellables = Set<AnyCancellable>()

    /// Hora parada das capturas (ms); nil = relógio de verdade.
    private(set) var horaDemo: Double?

    init(session: SessionStore, casa: CasaStore, library: LibraryStore, playback: PlaybackLauncher, sessao: SessaoStore, cast: CastController, toasts: ToastCenter) {
        self.session = session
        self.casa = casa
        self.library = library
        self.playback = playback
        self.sessao = sessao
        self.cast = cast
        self.toasts = toasts
        // A API da casa respondeu depois do login: busca a grade.
        casa.estadoAplicado
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.grade == nil, !DemoMode.isActive, self.session.isLoggedIn else { return }
                Task { await self.ler() }
            }
            .store(in: &cancellables)
    }

    // MARK: Conta

    func entrouConta() {
        guard !DemoMode.isActive else { return }
        limpar()
        // A faixa da Início já sai pronta.
        Task { await self.ler() }
    }

    func saiuConta() {
        fechar()
        limpar()
    }

    private func limpar() {
        conta += 1
        leitura = nil
        grade = nil
        itens = []
        vendo = []
        falhou = false
        semCanal = false
        desvio = 0
        rtt = .infinity
        lidaEm = 0
        ultimoPulso = 0
        horaDemo = nil
    }

    // MARK: Relógio e situação

    private static var aparelho: Double { Date().timeIntervalSince1970 * 1000 }

    /// Agora no relógio do servidor (ms).
    func agora() -> Double { horaDemo ?? (CanalStore.aparelho + desvio) }

    func situacao() -> CanalSituacao { CanalConta.situacao(itens, em: agora()) }

    /// O que está no ar (ou o próximo) depois do título `x`.
    func depois(de x: CanalItem) -> CanalItem? {
        let s = CanalConta.situacao(itens, em: x.b + 1000)
        return s.no ?? s.prox
    }

    /// Os `n` títulos depois de `x`.
    func seguintes(a x: CanalItem, _ n: Int) -> [CanalItem] {
        guard let i = itens.firstIndex(where: { $0.s == x.s }) else { return [] }
        return Array(itens.dropFirst(i + 1).prefix(n))
    }

    var eu: String? { DemoMode.isActive ? "demo-ota" : session.user?.id }
    var hoje: String { grade?.hoje ?? "" }

    /// O recurso existe neste servidor.
    var disponivel: Bool { DemoMode.isActive || (casa.temAPI == true && !semCanal) }

    private func acertar(_ servidor: Double, t0: Double) {
        let t1 = CanalStore.aparelho
        let ida = t1 - t0
        if ida <= rtt + 40 {
            desvio = servidor - (t0 + t1) / 2
            rtt = ida
        } else {
            rtt += 5
        }
    }

    private func guardar(_ g: CanalGrade) {
        lidaEm = CanalStore.aparelho
        ultimoPulso = lidaEm
        var todos: [CanalItem] = []
        for d in g.dias {
            for b in d.blocos {
                for x in b.itens {
                    var y = x
                    y.bloco = b.nome
                    y.dia = d.dia
                    todos.append(y)
                }
            }
        }
        itens = todos.sorted { $0.a < $1.a }
        falhou = false
        semCanal = false
        if vendo != g.vendo { vendo = g.vendo }
        grade = g
    }

    // MARK: Leitura

    /// `GET /api/canal`. Uma de cada vez; quem chama no meio espera a mesma.
    @discardableResult
    func ler() async -> Bool {
        guard !DemoMode.isActive else { return grade != nil }
        if let leitura { return await leitura.value }
        guard let api = casa.api else {
            falhou = true
            return false
        }
        let minha = conta
        let t = Task { @MainActor [weak self] () -> Bool in
            let t0 = CanalStore.aparelho
            do {
                let g = try await api.canal()
                guard let self, self.conta == minha else { return false }
                self.acertar(g.agora, t0: t0)
                self.guardar(g)
                return true
            } catch {
                guard let self, self.conta == minha else { return false }
                switch error as? CasaAPIError {
                case .some(.cancelado), .some(.login):
                    break
                case .some(.http(404, _)):
                    self.semCanal = true
                    self.falhou = true
                default:
                    self.falhou = true
                }
                return false
            }
        }
        leitura = t
        let ok = await t.value
        if conta == minha { leitura = nil }
        return ok
    }

    /// Pergunta se algo mudou (ou avisa onde estou, com `corpo`). Grade nova: lê de novo.
    @discardableResult
    func pulso(_ corpo: [String: Any]? = nil) async -> Bool {
        guard !DemoMode.isActive, let api = casa.api else { return false }
        let minha = conta
        let t0 = CanalStore.aparelho
        ultimoPulso = t0
        do {
            let r: CanalPulso
            if let corpo { r = try await api.canalVendo(corpo) } else { r = try await api.canalAgora() }
            guard conta == minha else { return false }
            acertar(r.agora, t0: t0)
            if vendo != r.vendo { vendo = r.vendo }
            if r.versao != grade?.versao { await ler() }
            return true
        } catch {
            return false
        }
    }

    /// `{sair: true}`, com tempo extra do sistema se o app estiver indo embora.
    func avisarSaida() {
        guard !DemoMode.isActive, let api = casa.api else { return }
        let minha = conta
        let tarefa = UIApplication.shared.beginBackgroundTask(withName: "OTACine.Canal", expirationHandler: nil)
        Task {
            let r = try? await api.canalVendo(["sair": true])
            if let r, self.conta == minha, self.vendo != r.vendo { self.vendo = r.vendo }
            if tarefa != .invalid { UIApplication.shared.endBackgroundTask(tarefa) }
        }
    }

    /// Uma tela do canal está à vista (a cada segundo): a cada 20 s pergunta se algo mudou.
    func acompanhar() {
        guard !DemoMode.isActive, disponivel, !aberto, !playback.isPlaying, leitura == nil else { return }
        guard CanalStore.aparelho - ultimoPulso >= 20_000 else { return }
        ultimoPulso = CanalStore.aparelho
        Task {
            if self.grade == nil { await self.ler() } else { await self.pulso() }
        }
    }

    /// A tela apareceu (ou o app voltou): confere se a grade já tem mais de `idade` segundos.
    func conferir(idade: Double = 60) {
        guard !DemoMode.isActive, casa.temAPI == true, !aberto else { return }
        if grade == nil {
            Task { await self.ler() }
        } else if CanalStore.aparelho - ultimoPulso > idade * 1000 {
            Task { await self.pulso() }
        }
    }

    /// "Tentar de novo" do cartão de servidor dormindo.
    func tentarDeNovo() {
        falhou = false
        semCanal = false
        Task { await self.ler() }
    }

    // MARK: Imagens

    /// `/jf/Items/…?tag=…` da grade → URL inteira na largura pedida.
    func imagem(_ caminho: String?, _ largura: Int) -> URL? {
        guard let caminho = OTAText.nonEmpty(caminho) else { return nil }
        // Capturas: a URL já vem pronta.
        if caminho.hasPrefix("http") { return URL(string: caminho) }
        guard caminho.hasPrefix("/"), let base = session.client?.baseURL.absoluteString else { return nil }
        var raiz = base
        while raiz.hasSuffix("/") { raiz.removeLast() }
        if raiz.hasSuffix("/jf") { raiz.removeLast(3) }
        let junta = caminho.contains("?") ? "&" : "?"
        return URL(string: raiz + caminho + junta + "maxWidth=\(largura)&quality=85")
    }

    // MARK: Ao vivo

    /// "Entrar agora": o ponto de todo mundo, neste aparelho (mesmo com a TV conectada).
    func entrar() {
        guard !DemoMode.isActive, !aberto, !entrando, !playback.isPlaying, !playback.isOpening,
              let client = session.client else { return }
        entrando = true
        let minha = conta
        Task {
            defer { self.entrando = false }
            if self.grade == nil || CanalStore.aparelho - self.lidaEm > 600_000 { await self.ler() }
            guard self.conta == minha, self.session.isLoggedIn, !self.playback.isPlaying else { return }
            guard !self.situacao().vazia else {
                self.toasts.show("O canal não respondeu. Tente de novo.")
                return
            }
            // O canal e a Sessão a dois não tocam juntos.
            self.sessao.sair()
            self.aoVivo = CanalAoVivoModel(canal: self, client: client, library: self.library, toasts: self.toasts)
            self.aberto = true
        }
    }

    /// Sai do canal (idempotente).
    func fechar() {
        guard aberto else { return }
        let m = aoVivo
        aberto = false
        aoVivo = nil
        m?.encerrar()
        if horaDemo == nil { avisarSaida() }
    }

    /// Um filme abriu no player de sempre (fecha o canal).
    var outroPlayerAberto: Bool { playback.isPlaying }

    // MARK: Programar (só o admin)

    var admin: Bool { casa.souAdmin }

    func acervo() async -> CanalAcervo? {
        guard let api = casa.api else { return nil }
        return try? await api.canalAcervo()
    }

    /// PUT do dia (com `corpo`) ou "Montar sozinho" (sem). Devolve o erro, se houver.
    func gravar(dia: String, corpo: [String: Any]?) async -> CasaAPIError? {
        guard let api = casa.api else { return .semAPI }
        let minha = conta
        let t0 = CanalStore.aparelho
        do {
            let g: CanalGrade
            if let corpo {
                g = try await api.canalGravar(dia: dia, corpo: corpo)
            } else {
                g = try await api.canalMontar(dia: dia)
            }
            guard conta == minha else { return .cancelado }
            acertar(g.agora, t0: t0)
            guardar(g)
            return nil
        } catch {
            return (error as? CasaAPIError) ?? .semAPI
        }
    }

    // MARK: Capturas

    /// `-OTADemoCasa <modo>` das capturas: preenche a loja com dados de mentira (sem `/api`).
    func aplicarDemo(_ modo: String, item: BaseItem?) {
        guard DemoMode.isActive, let client = session.client,
              ["canal", "canalinicio", "canalaovivo", "canalintervalo"].contains(modo),
              let d = CanalDemo.montar(filmes: library.movies, noAr: item, client: client,
                                       intervalo: modo == "canalintervalo") else { return }
        horaDemo = d.agora
        guardar(d.grade)
        guard modo == "canalaovivo" || modo == "canalintervalo" else { return }
        let m = CanalAoVivoModel(canal: self, client: client, library: library, toasts: toasts)
        m.demo(base: item)
        aoVivo = m
        aberto = true
    }
}

// MARK: - Dados de mentira das capturas

enum CanalDemo {
    /// Hoje é sempre quarta, 23 de dezembro de 2026, 21h48 (ou 23h33, no intervalo).
    static func montar(filmes: [BaseItem], noAr: BaseItem?, client: JellyfinClient,
                       intervalo: Bool) -> (grade: CanalGrade, agora: Double)? {
        guard let primeiro = noAr ?? filmes.first else { return nil }
        var outros = filmes.filter { $0.id != primeiro.id }
        guard !outros.isEmpty else { return nil }
        // Um título de cada vez, sem a mesma saga em seguida.
        outros.sort { ($0.productionYear ?? 0, $0.name) > ($1.productionYear ?? 0, $1.name) }

        let hoje = "2026-12-23"
        guard let base = ms(dia: 23, hora: 6, minuto: 0) else { return nil }
        var n = 0
        func vez(_ m: BaseItem, _ a: Double) -> CanalItem {
            n += 1
            var x = CanalItem(itemId: m.id)
            x.s = "demo-\(n)"
            x.titulo = m.name
            x.ano = m.productionYear
            x.dur = max(1800, m.runtimeSec)
            x.fundo = client.wideURL(m, maxWidth: 1280)?.absoluteString
            x.quadro = (client.thumbURL(m, maxWidth: 480) ?? client.wideURL(m, maxWidth: 480))?.absoluteString
            x.logo = client.logoURL(m, maxWidth: 720)?.absoluteString
            x.a = a
            x.b = a + x.dur * 1000
            return x
        }
        /// `quantos` títulos em sequência a partir de `t` (segundos do dia).
        func bloco(_ nome: String, _ lista: [BaseItem], _ t: inout Double, _ base: Double) -> CanalBloco {
            var itens: [CanalItem] = []
            for m in lista {
                // O dia tem 24 horas.
                guard t + max(1800, m.runtimeSec) <= 86_400 else { break }
                let x = vez(m, base + t * 1000)
                itens.append(x)
                t = CanalConta.proximoInicio(t + x.dur)
            }
            return CanalBloco(nome: nome, itens: itens)
        }
        func pega(_ i: Int, _ q: Int) -> [BaseItem] {
            (0..<q).map { outros[(i + $0) % outros.count] }
        }

        // Hoje: a sessão da noite começa às 21h com o filme da vez.
        var t: Double = 15 * 3600
        let noite = bloco("Sessão da noite", [primeiro] + pega(0, 1), &t, base)
        let madrugada = bloco("Madrugada", pega(1, 2), &t, base)
        // Amanhã.
        var u: Double = 0
        let base2 = base + CanalConta.diaMs
        let manha = bloco("Manhã em casa", pega(3, 3), &u, base2)
        let tarde = bloco("Tarde de aventura", pega(6, 3), &u, base2)
        var w: Double = 0
        let base3 = base2 + CanalConta.diaMs
        let sexta = bloco("Manhã em casa", pega(2, 3), &w, base3)

        let agora: Double
        if intervalo, let segundo = noite.itens.last {
            agora = segundo.a - 103_000 // "Começa em 1:43"
        } else if let um = noite.itens.first {
            agora = um.a + 48 * 60_000
        } else {
            return nil
        }
        let gente = [CasaPessoa(id: "demo-vi", nome: "vi"), CasaPessoa(id: "demo-mae", nome: "mãe")]
        let grade = CanalGrade(agora: agora, versao: "demo", vendo: gente, hoje: hoje, dias: [
            CanalDia(dia: hoje, base: base, blocos: [noite, madrugada]),
            CanalDia(dia: "2026-12-24", base: base2, blocos: [manha, tarde]),
            CanalDia(dia: "2026-12-25", base: base3, blocos: [sexta]),
        ])
        return (grade, agora)
    }

    private static func ms(dia: Int, hora: Int, minuto: Int) -> Double? {
        var c = DateComponents()
        c.year = 2026
        c.month = 12
        c.day = dia
        c.hour = hora
        c.minute = minuto
        return Calendar.current.date(from: c).map { $0.timeIntervalSince1970 * 1000 }
    }
}

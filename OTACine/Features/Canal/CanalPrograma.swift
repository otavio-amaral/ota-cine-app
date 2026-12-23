import SwiftUI

// Programar o canal (spec/recursos.md §13, só o admin): montar o dia à mão. Mudou a ordem,
// os horários se ajustam sozinhos com a mesma conta do servidor.

/// Um título na mesa de montagem. `chave` é a identidade na tela (o mesmo filme pode repetir).
struct CanalPeca: Identifiable, Equatable {
    let chave: UUID
    var item: CanalItem
    /// Passou das 24 horas do dia.
    var fora = false

    var id: UUID { chave }

    init(_ item: CanalItem, chave: UUID = UUID()) {
        self.chave = chave
        self.item = item
    }
}

struct CanalMesa: Identifiable, Equatable {
    let id: UUID
    var nome: String
    var itens: [CanalPeca]

    init(id: UUID = UUID(), nome: String, itens: [CanalPeca]) {
        self.id = id
        self.nome = nome
        self.itens = itens
    }
}

enum CanalMontagem {
    /// Horário de cada título, um depois do outro, a partir de `abre` (segundos do dia).
    static func encaixar(_ mesas: [CanalMesa], base: Double, abre: Double) -> [CanalMesa] {
        var t = abre
        var out = mesas
        for i in out.indices {
            for j in out[i].itens.indices {
                let dur = out[i].itens[j].item.dur
                out[i].itens[j].item.a = base + t * 1000
                out[i].itens[j].item.b = base + (t + dur) * 1000
                out[i].itens[j].fora = t * 1000 >= CanalConta.diaMs
                t = CanalConta.proximoInicio(t + dur)
            }
        }
        return out
    }

    /// Sobe (-1) ou desce (1) um título, passando de um bloco para o outro. O que já começou
    /// (`presos`) não sai do lugar.
    static func mover(_ mesas: [CanalMesa], _ i: Int, _ j: Int, _ passo: Int, presos: Int) -> [CanalMesa]? {
        guard mesas.indices.contains(i), mesas[i].itens.indices.contains(j) else { return nil }
        var ms = mesas
        let antes = mesas.prefix(i).reduce(0) { $0 + $1.itens.count } + j
        if antes < presos { return nil }
        let x = ms[i].itens.remove(at: j)
        if passo < 0 {
            if j > 0 {
                if antes - 1 < presos { return nil }
                ms[i].itens.insert(x, at: j - 1)
            } else if i > 0 {
                ms[i - 1].itens.append(x)
            } else {
                return nil
            }
        } else if j < ms[i].itens.count {
            ms[i].itens.insert(x, at: j + 1)
        } else if i < ms.count - 1 {
            ms[i + 1].itens.insert(x, at: 0)
        } else {
            return nil
        }
        return ms
    }

    static func corpo(_ mesas: [CanalMesa]) -> [String: Any] {
        let blocos: [[String: Any]] = mesas.filter { !$0.itens.isEmpty }.map { m in
            let itens: [[String: Any]] = m.itens.map { p in
                p.item.s.isEmpty ? ["id": p.item.itemId] : ["id": p.item.itemId, "s": p.item.s]
            }
            return ["nome": m.nome, "itens": itens]
        }
        return ["blocos": blocos]
    }
}

@MainActor
final class CanalProgramaModel: ObservableObject {
    @Published private(set) var dia = ""
    @Published private(set) var mesas: [CanalMesa] = []
    /// O bloco que recebe os próximos.
    @Published private(set) var sel = 0
    /// "Salvando…", "Salvo", "Montando…".
    @Published private(set) var estado = ""
    @Published private(set) var acervo: CanalAcervo?
    @Published private(set) var acervoFalhou = false
    @Published var serie: String?
    @Published var busca = ""

    private var canal: CanalStore?
    private var toasts: ToastCenter?
    private var sujo = false
    private var espera: Task<Void, Never>?
    private var envio: Task<Bool, Never>?

    func iniciar(canal: CanalStore, toasts: ToastCenter) {
        guard self.canal == nil else { return }
        self.canal = canal
        self.toasts = toasts
        abrirDia(nil)
        Task {
            await canal.ler()
            if !self.sujo && self.envio == nil { self.abrirDia(self.dia) }
        }
        lerAcervo()
    }

    func lerAcervo() {
        guard let canal else { return }
        acervoFalhou = false
        Task {
            if let a = await canal.acervo() {
                self.acervo = a
            } else {
                self.acervoFalhou = true
                self.toasts?.show("Não consegui ler a biblioteca.")
            }
        }
    }

    // MARK: O dia

    private var dados: CanalDia? { canal?.grade?.dias.first { $0.dia == dia } }

    /// Os blocos com o horário de cada título.
    var comHora: [CanalMesa] {
        guard let d = dados else { return mesas }
        let primeiro = d.blocos.first?.itens.first
        let abre = primeiro.map { ($0.a - d.base) / 1000 } ?? 0
        return CanalMontagem.encaixar(mesas, base: d.base, abre: abre)
    }

    /// Quantos títulos já começaram.
    func presos(_ ms: [CanalMesa]) -> Int {
        let t = canal?.agora() ?? 0
        return ms.reduce(0) { n, m in n + m.itens.filter { $0.item.a <= t }.count }
    }

    private static func mesas(_ d: CanalDia) -> [CanalMesa] {
        d.blocos.map { b in CanalMesa(nome: b.nome, itens: b.itens.map { CanalPeca($0) }) }
    }

    /// A mesma identidade na tela para o que não mudou (o cursor e a rolagem ficam no lugar).
    private static func herdar(_ novas: [CanalMesa], de tela: [CanalMesa]) -> [CanalMesa] {
        let cheias = tela.filter { !$0.itens.isEmpty }
        return novas.enumerated().map { par -> CanalMesa in
            guard cheias.indices.contains(par.offset) else { return par.element }
            let velha = cheias[par.offset]
            let itens = par.element.itens.enumerated().map { q -> CanalPeca in
                guard velha.itens.indices.contains(q.offset),
                      velha.itens[q.offset].item.itemId == q.element.item.itemId else { return q.element }
                return CanalPeca(q.element.item, chave: velha.itens[q.offset].chave)
            }
            return CanalMesa(id: velha.id, nome: par.element.nome, itens: itens)
        }
    }

    private func primeiroLivre() -> Int? {
        let t = canal?.agora() ?? 0
        return mesas.firstIndex { m in m.itens.contains { $0.item.a > t } }
    }

    private func abrirDia(_ pedido: String?) {
        guard let grade = canal?.grade else { return }
        let dias = grade.diasVisiveis
        guard let d = dias.first(where: { $0.dia == pedido }) ?? dias.first else { return }
        dia = d.dia
        mesas = CanalProgramaModel.mesas(d)
        sel = primeiroLivre() ?? max(0, mesas.count - 1)
    }

    /// Troca de dia: o que falta salvar vai antes.
    func irPara(_ novo: String) {
        guard novo != dia else { return }
        guard sujo || envio != nil else {
            abrirDia(novo)
            estado = ""
            return
        }
        espera?.cancel()
        Task {
            await self.salvar()
            self.abrirDia(novo)
            self.estado = ""
        }
    }

    // MARK: Mexer

    private func mudou(_ novas: [CanalMesa]?) {
        guard let novas else { return }
        mesas = novas
        sel = max(0, min(sel, novas.count - 1))
        sujo = true
        estado = "Salvando…"
        espera?.cancel()
        espera = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            if Task.isCancelled { return }
            // Daqui em diante termina mesmo se mexerem de novo.
            guard let self else { return }
            Task { await self.salvar() }
        }
    }

    func escolher(_ i: Int) {
        guard mesas.indices.contains(i) else { return }
        sel = i
    }

    func mover(_ i: Int, _ j: Int, _ passo: Int) {
        mudou(CanalMontagem.mover(mesas, i, j, passo, presos: presos(comHora)))
    }

    func tirar(_ i: Int, _ j: Int) {
        guard mesas.indices.contains(i), mesas[i].itens.indices.contains(j) else { return }
        var ms = mesas
        ms[i].itens.remove(at: j)
        if ms[i].itens.isEmpty { ms.remove(at: i) }
        mudou(ms)
    }

    /// Devolve o id do bloco novo (para pôr o cursor no nome).
    func novoBloco() -> UUID {
        let nova = CanalMesa(nome: "Novo bloco", itens: [])
        sel = min(sel + 1, mesas.count)
        mesas.insert(nova, at: sel)
        return nova.id
    }

    func renomear(_ id: UUID, _ texto: String) {
        let limpo = String(texto.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        let nome = limpo.isEmpty ? "Sem nome" : limpo
        guard let i = mesas.firstIndex(where: { $0.id == id }), mesas[i].nome != nome else { return }
        var ms = mesas
        ms[i].nome = nome
        // Bloco vazio ainda não existe no servidor.
        if ms[i].itens.isEmpty { mesas = ms } else { mudou(ms) }
    }

    func por(_ x: CanalItem) {
        if mesas.isEmpty { _ = novoBloco(); sel = 0 }
        guard mesas.indices.contains(sel) else { return }
        var ms = mesas
        ms[sel].itens.append(CanalPeca(x))
        let nome = ms[sel].nome
        mudou(ms)
        toasts?.show("\(x.nome) entrou em “\(nome)”", duration: 2200)
    }

    var nomeEscolhido: String { mesas.indices.contains(sel) ? mesas[sel].nome : "Novo bloco" }

    // MARK: Salvar

    /// O app foi para o fundo ou a página fechou: não espera os 450 ms.
    func salvarJa() {
        guard sujo else { return }
        espera?.cancel()
        Task { await self.salvar() }
    }

    private func salvar() async {
        if let atual = envio { _ = await atual.value }
        guard sujo else { return }
        sujo = false
        let d = dia
        let mandei = mesas
        let t = Task { await self.enviar(d, CanalMontagem.corpo(mandei), mandei) }
        envio = t
        _ = await t.value
        if envio == t { envio = nil }
        if sujo { await salvar() }
    }

    /// PUT (com `corpo`) ou montar sozinho. `true` = o servidor guardou.
    private func enviar(_ d: String, _ corpo: [String: Any]?, _ mandei: [CanalMesa]?) async -> Bool {
        guard let canal else { return false }
        let erro = await canal.gravar(dia: d, corpo: corpo)
        if erro == nil {
            if dia != d || sujo {
                if dia == d, let mandei { colarIds(mandei) }
                return true
            }
            guard let atual = dados else { return true }
            let tela = mesas
            var novas = CanalProgramaModel.herdar(CanalProgramaModel.mesas(atual), de: tela)
            if let mandei {
                // O servidor devolve a grade certa; os blocos ainda vazios continuam na tela.
                for (i, m) in tela.enumerated() where m.itens.isEmpty {
                    novas.insert(m, at: min(i, novas.count))
                }
                mesas = novas
                sel = max(0, min(sel, novas.count - 1))
                avisarFora(mandei, novas)
            } else {
                mesas = novas
                sel = primeiroLivre() ?? 0
            }
            estado = "Salvo"
            return true
        }
        if erro == CasaAPIError.cancelado || erro == CasaAPIError.login {
            estado = ""
            return false
        }
        if case .some(.http(_, .some("ja_comecou"))) = erro {
            toasts?.show("Um título acabou de entrar no ar. A grade foi atualizada.")
        } else {
            toasts?.show("Não consegui salvar a grade. Tente de novo.")
        }
        sujo = false
        await canal.ler()
        abrirDia(d)
        estado = ""
        return false
    }

    /// O dia tem 24 horas: o que passou disso sai do fim da madrugada.
    private func avisarFora(_ mandei: [CanalMesa], _ novas: [CanalMesa]) {
        let ficou = Set(novas.flatMap { $0.itens }.map { $0.item.itemId })
        let saiu = mandei.flatMap { $0.itens }.filter { !ficou.contains($0.item.itemId) }
        guard let um = saiu.first else { return }
        toasts?.show(saiu.count == 1 ? "\(um.item.nome) não coube neste dia"
                                     : "\(saiu.count) títulos não couberam neste dia", duration: 4000)
    }

    /// Mexeu de novo enquanto salvava: os títulos novos já têm identidade no servidor.
    private func colarIds(_ mandei: [CanalMesa]) {
        guard let d = dados else { return }
        let salvos = d.blocos.flatMap { $0.itens }
        var por: [UUID: CanalItem] = [:]
        for (i, p) in mandei.flatMap({ $0.itens }).enumerated() where i < salvos.count {
            por[p.chave] = salvos[i]
        }
        for i in mesas.indices {
            for j in mesas[i].itens.indices {
                let p = mesas[i].itens[j]
                if p.item.s.isEmpty, let y = por[p.chave], y.itemId == p.item.itemId {
                    mesas[i].itens[j].item.s = y.s
                }
            }
        }
    }

    // MARK: Montar sozinho

    func montar() {
        guard estado != "Montando…" else { return }
        espera?.cancel()
        sujo = false
        let d = dia
        let antes = mesas
        estado = "Montando…"
        Task {
            if let atual = self.envio { _ = await atual.value }
            let t = Task { await self.enviar(d, nil, nil) }
            self.envio = t
            let ok = await t.value
            if self.envio == t { self.envio = nil }
            if self.sujo { await self.salvar() }
            guard ok else { return }
            self.toasts?.show("Grade montada", action: { [weak self] in
                guard let self else { return }
                if self.dia == d {
                    self.mudou(antes)
                } else {
                    Task { _ = await self.enviar(d, CanalMontagem.corpo(antes), nil) }
                }
            })
        }
    }
}

import SwiftUI
import Combine

// Painel do admin (spec/recursos.md §12): quem está assistindo agora, as últimas sessões, a
// semana e o servidor. Só a conta de administrador vê; o servidor confere de novo. Quem liga e
// desliga a leitura é a PainelView (só com a tela à vista e o app na frente).

@MainActor
final class PainelStore: ObservableObject {
    @Published private(set) var agora: PainelAgora?
    /// Quando `agora` chegou (a posição anda sozinha a partir daqui).
    @Published private(set) var lidoEm = Date()
    /// A última leitura de `agora` falhou.
    @Published private(set) var falhou = false
    @Published private(set) var resumo: PainelResumo?
    @Published private(set) var resumoFalhou = false
    /// O servidor não tem painel (404) ou recusou a conta (403): a tela se fecha.
    @Published private(set) var fechado = false
    /// Capturas: o painel de mentira foi ligado (aparece sem ser admin).
    @Published private(set) var demoLigada = false

    private let session: SessionStore
    private let casa: CasaStore
    private let isDemo = DemoMode.isActive
    /// Muda a cada troca de conta: respostas atrasadas são jogadas fora.
    private var geracao = 0
    private var resumoEm: Date?
    private var demoItem: BaseItem?

    init(session: SessionStore, casa: CasaStore) {
        self.session = session
        self.casa = casa
    }

    func entrouConta() { limpar() }
    func saiuConta() { limpar() }

    private func limpar() {
        geracao += 1
        guard !isDemo else { return }
        agora = nil
        falhou = false
        fechado = false
        resumo = nil
        resumoFalhou = false
        resumoEm = nil
    }

    // MARK: Leitura

    /// A tela abriu: tenta de novo mesmo que da última vez tenha se fechado.
    func abriu() {
        if fechado { fechado = false }
    }

    /// `GET /api/admin/agora` a cada 5 s, até a tarefa ser cancelada.
    func acompanharAgora() async {
        guard !isDemo else { return }
        while !Task.isCancelled {
            await lerAgora()
            try? await Task.sleep(nanoseconds: 5_000_000_000)
        }
    }

    /// `GET /api/admin/resumo` a cada 60 s (10 s depois de uma falha), até ser cancelada.
    func acompanharResumo() async {
        guard !isDemo else { return }
        while !Task.isCancelled {
            let passou = resumoEm.map { Date().timeIntervalSince($0) } ?? .infinity
            if passou >= 60 { await lerResumo() }
            let espera = resumoEm.map { max(1, 60 - Date().timeIntervalSince($0)) } ?? 10
            try? await Task.sleep(nanoseconds: UInt64(min(60, espera) * 1_000_000_000))
        }
    }

    func lerAgora() async {
        guard !isDemo else { return }
        let g = geracao
        guard let api = casa.api else {
            falhou = true
            // A casa caiu no meio (`temAPI == false`): pergunta de novo se ela voltou.
            _ = await casa.carregar()
            return
        }
        do {
            let r = try await api.painelAgora()
            guard g == geracao else { return }
            agora = r
            lidoEm = Date()
            if falhou { falhou = false }
        } catch {
            guard g == geracao, !cancelado(error) else { return }
            falhou = true
            if case CasaAPIError.http(let codigo, _) = error, codigo == 403 || codigo == 404 { fechado = true }
        }
    }

    func lerResumo() async {
        guard !isDemo, let api = casa.api else { return }
        let g = geracao
        do {
            let r = try await api.painelResumo()
            guard g == geracao else { return }
            if resumo != r { resumo = r }
            resumoFalhou = false
            resumoEm = Date()
        } catch {
            guard g == geracao, !cancelado(error) else { return }
            resumoFalhou = true
            resumoEm = nil
        }
    }

    private func cancelado(_ error: Error) -> Bool {
        if Task.isCancelled { return true }
        return (error as? CasaAPIError) == .cancelado
    }

    // MARK: Modo demo (OTADemoCasa painel)

    /// `-OTADemoCasa <modo>` das capturas: preenche a loja com dados de mentira (sem `/api`).
    func aplicarDemo(_ modo: String, item: BaseItem?) {
        guard isDemo, modo == "painel" else { return }
        demoLigada = true
        demoItem = item
        montarDemo(filmes: [], series: [])
    }

    /// A tela passa a biblioteca para as capas de mentira (a loja não a conhece).
    func montarDemo(filmes: [BaseItem], series: [BaseItem]) {
        guard isDemo, demoLigada else { return }
        let base = Date()
        let vi = CasaPessoa(id: "demo-vi", nome: "vi")
        let mae = CasaPessoa(id: "demo-mae", nome: "mãe")
        let ota = CasaPessoa(id: "demo-ota", nome: "ota")
        func ha(_ horas: Double) -> String { CasaLocal.iso(base.addingTimeInterval(-horas * 3600)) }
        func filme(_ nome: String) -> PainelTitulo {
            let m = filmes.first { $0.name.localizedCaseInsensitiveContains(nome) }
            return PainelTitulo(itemId: m?.id, titulo: m?.name ?? nome, ano: m?.productionYear)
        }
        let alvo = PainelTitulo(itemId: demoItem?.id, titulo: demoItem?.name ?? "Harry Potter",
                                ano: demoItem?.productionYear)
        let durAlvo = max(3600, demoItem?.runtimeSec ?? 8520)
        let serie = series.first
        let episodio = PainelTitulo(itemId: nil, tipo: "ep", titulo: "Episódio 2", serieId: serie?.id,
                                    serie: serie?.name ?? "Série da casa", ep: "T1:E2")

        agora = PainelAgora(assistindo: [
            PainelVivo(id: "demo-p1", de: vi, titulo: alvo, pos: 3130, dur: durAlvo, aparelho: "iPhone · OTA Cine",
                       rede: "casa", video: PainelVideo(convertendo: true, altura: 720, largura: 1280, mbps: 4.2)),
            PainelVivo(id: "demo-p2", de: mae, titulo: episodio, pos: 1510, dur: 2700, pausado: true,
                       aparelho: "iPad · Safari", rede: "fora", video: PainelVideo(altura: 1080, largura: 1920)),
        ], online: [PainelOnline(de: ota, aparelho: "PC · Chrome", rede: "pc")])
        lidoEm = base
        falhou = false

        let horas: [Double] = [1.2, 0, 2.4, 0.7, 3.1, 4.6, 1.9]
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let dias = horas.enumerated().map { i, h -> PainelDia in
            let d = cal.date(byAdding: .day, value: i - 6, to: base) ?? base
            let c = cal.dateComponents([.year, .month, .day], from: d)
            let dia = String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
            return PainelDia(dia: dia, seg: h * 3600)
        }
        let recentes = [
            PainelRecente(t: ha(3), de: ota, titulo: filme("La La Land"), pos: 7600, dur: 7680, seg: 7500,
                          terminou: true, aparelho: "PC · Chrome"),
            PainelRecente(t: ha(22), de: vi, titulo: episodio, pos: 2690, dur: 2700, seg: 2650, terminou: true,
                          aparelho: "iPhone · OTA Cine"),
            PainelRecente(t: ha(27), de: mae, titulo: filme("Pedra Filosofal"), pos: 3650, dur: 9120, seg: 3600,
                          aparelho: "iPad · Safari"),
            PainelRecente(t: ha(50), de: vi, titulo: filme("Incêndios"), pos: 7800, dur: 7860, seg: 7740,
                          terminou: true, aparelho: "iPhone · OTA Cine"),
        ]
        resumo = PainelResumo(
            dias: dias,
            pessoas: [PainelPessoa(id: vi.id, nome: vi.nome, seg: 22_300),
                      PainelPessoa(id: ota.id, nome: ota.nome, seg: 17_600),
                      PainelPessoa(id: mae.id, nome: mae.nome, seg: 10_140)],
            recentes: recentes,
            servidor: PainelServidor(jellyfin: "10.10.7", ligadoDesde: ha(24 * 6 + 3), filmes: 37, series: 4,
                                     episodios: 112,
                                     discos: [PainelDisco(nome: "E:", livre: 412e9, total: 1000e9),
                                              PainelDisco(nome: "Z:", livre: 152e9, total: 2000e9)]),
            pedidos: 2)
        resumoFalhou = false
    }
}

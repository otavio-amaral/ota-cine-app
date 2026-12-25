#if DEBUG
import ActivityKit
import AppIntents
import SwiftUI

/// Fotos e testes do cartão da TV no simulador (`-OTADemoCartao`, tools/screenshots/CONTRACT.md):
/// `estados` = o cartão em cada estado, desenhado dentro do app; `real` = abre a Atividade ao Vivo;
/// `teste` = aperta cada botão contra a TV de mentira (tools/mocktv) e escreve o resultado no log.
@MainActor
final class CartaoTVDemo: ObservableObject {
    static let unico = CartaoTVDemo()

    struct Amostra: Identifiable {
        let id: Int
        let nome: String
        let a: CartaoTVAtributos
        let e: CartaoTVAtributos.ContentState
        var vencido = false
    }

    @Published var amostras: [Amostra] = []

    private typealias Estado = CartaoTVAtributos.ContentState

    func rodar(_ modo: String, filmes: [BaseItem], client: JellyfinClient) async {
        func filme(_ nome: String) -> BaseItem? { filmes.first { $0.name.localizedCaseInsensitiveContains(nome) } }
        func montar(_ f: BaseItem?) async -> CartaoTVAtributos? {
            guard let f else { return nil }
            let base = CartaoTVControle.Filme(item: f.id, titulo: f.name, episodio: nil, tv: "Sala", host: "127.0.0.1",
                                              porta: 8009, logo: nil, cena: nil).base
            let a = await CartaoTVArte.montar(base, logo: client.logoURL(f, maxWidth: 600), cena: client.wideURL(f, maxWidth: 640))[0]
            DemoMode.log("CARTAO arte \(f.name): total \(CartaoTVArte.tamanho(a)) logo \(a.logo?.count ?? 0) (\(a.logoLargura)x\(a.logoAltura)) cena \(a.cena?.count ?? 0) \(a.cena.flatMap { UIImage(data: $0)?.size }.map { "\($0)" } ?? "-")")
            return a
        }
        func estado(_ fase: Estado.Fase, _ p: Double = 2210, volume: Int? = 45) -> Estado {
            Estado(fase: fase, posicao: p, quando: Date(), duracao: 7672, volume: volume)
        }

        switch modo {
        case "estados":
            for f in filmes { _ = await montar(f) }
            let la = await montar(filme("La La Land")), pedra = await montar(filme("Pedra Filosofal"))
            let outro = await montar(filme("Aranhaverso") ?? filmes.last)
            guard let la, let pedra, let outro else { return DemoMode.log("CARTAO FALHOU: sem filmes") }
            var ep = outro
            ep.episodio = "T1:E2"
            amostras = [
                Amostra(id: 0, nome: "Tocando", a: la, e: estado(.tocando)),
                Amostra(id: 1, nome: "Pausado", a: pedra, e: estado(.pausado, 5200)),
                Amostra(id: 2, nome: "Sem volume, episódio", a: ep, e: estado(.tocando, 900, volume: nil)),
                Amostra(id: 3, nome: "Sem resposta", a: la, e: estado(.semResposta)),
                Amostra(id: 4, nome: "Vencido", a: pedra, e: estado(.tocando), vencido: true),
            ]
        case "real":
            await CartaoTVComando.encerrarTodos()
            guard let a = await montar(filme("La La Land") ?? filmes.first) else { return }
            abrir(a, estado(.tocando))
        case "teste":
            await CartaoTVComando.encerrarTodos()
            guard let a = await montar(filme("La La Land") ?? filmes.first) else { return }
            await medirLimite(a)
            abrir(a, estado(.tocando, 100))
            await testar(a)
        default:
            break
        }
    }

    @discardableResult
    private func abrir(_ a: CartaoTVAtributos, _ e: Estado) -> Activity<CartaoTVAtributos>? {
        do {
            let x = try Activity.request(attributes: a, content: ActivityContent(state: e, staleDate: e.validade))
            DemoMode.log("CARTAO aberto: \(x.id) permitido=\(ActivityAuthorizationInfo().areActivitiesEnabled)")
            return x
        } catch {
            DemoMode.log("CARTAO FALHOU ao abrir: \(error)")
            return nil
        }
    }

    /// Até onde o sistema aceita, com uma "cena" de bytes sorteados (não comprime, como foto).
    private func medirLimite(_ a: CartaoTVAtributos) async {
        var maior = 0
        for n in stride(from: 1500, through: 2300, by: 40) {
            var x = a
            x.cena = Data((0..<n).map { _ in UInt8.random(in: 0...255) })
            let t = CartaoTVArte.tamanho(x)
            do {
                let y = try Activity.request(attributes: x, content: ActivityContent(
                    state: Estado(fase: .tocando, posicao: 12345.678901, quando: Date(), duracao: 12345.678901, volume: 100),
                    staleDate: nil))
                await y.end(nil, dismissalPolicy: .immediate)
                maior = max(maior, t)
            } catch {
                DemoMode.log("CARTAO recusado com \(t): \(error)")
                break
            }
        }
        DemoMode.log("CARTAO \(maior >= CartaoTVArte.limite - 60 ? "ok" : "FALHOU") limite: aceitou \(maior), usamos \(CartaoTVArte.limite)")
        // Foto difícil (ruído colorido) passando pelo mesmo caminho das cenas de verdade.
        let w = 640, h = 360
        let px = (0..<(w * h * 4)).map { _ in UInt8.random(in: 0...255) }
        if let p = CGDataProvider(data: Data(px) as CFData),
           let foto = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                              provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent) {
            var sem = a
            sem.cena = nil
            let x = CartaoTVArte.encaixar(sem, logo: nil, cena: foto)
            DemoMode.log("CARTAO foto difícil: total \(CartaoTVArte.tamanho(x)) cena \(x.cena?.count ?? 0) \(x.cena.flatMap { UIImage(data: $0)?.size }.map { "\($0)" } ?? "-")")
        }
    }

    private func testar(_ a: CartaoTVAtributos) async {
        var falhas = 0
        func confere(_ nome: String, _ ok: Bool, _ detalhe: String = "") {
            if !ok { falhas += 1 }
            DemoMode.log("CARTAO \(ok ? "ok" : "FALHOU") \(nome) \(detalhe)")
        }
        func apertar(_ acao: CartaoTVAcao) async -> Estado? {
            let t = Date()
            _ = try? await CartaoTVBotao(acao).perform()
            try? await Task.sleep(nanoseconds: 250_000_000)
            let e = CartaoTVComando.ativos.first?.content.state
            DemoMode.log("CARTAO   \(acao.rawValue) em \(Int(Date().timeIntervalSince(t) * 1000)) ms -> \(e.map { "\($0.fase.rawValue) \(Int($0.posicao)) vol \($0.volume ?? -1)" } ?? "sem cartao")")
            return e
        }
        // A TV de mentira começa tocando o filme "a.item", em 600 s, volume 50.
        await avisarTV("reset?item=\(a.item)")
        var e = await apertar(.ver)
        confere("ver", e?.fase == .tocando && abs((e?.posicao ?? 0) - 600) < 5 && e?.volume == 50)
        e = await apertar(.pausar)
        confere("pausar", e?.fase == .pausado)
        let p0 = e?.posicao ?? 0
        e = await apertar(.avancar)
        confere("avançar pausado", e?.fase == .pausado && abs((e?.posicao ?? 0) - p0 - 10) < 1)
        let um = Task { _ = try? await CartaoTVBotao(.avancar).perform() }
        let dois = Task { _ = try? await CartaoTVBotao(.avancar).perform() }
        await um.value
        await dois.value
        e = await apertar(.ver)
        confere("dois toques seguidos somam", abs((e?.posicao ?? 0) - p0 - 30) < 1)
        e = await apertar(.voltar)
        confere("voltar", abs((e?.posicao ?? 0) - p0 - 20) < 1)
        e = await apertar(.tocar)
        confere("tocar", e?.fase == .tocando)
        e = await apertar(.mais)
        confere("volume +", e?.volume == 55)
        e = await apertar(.menos)
        confere("volume -", e?.volume == 50)
        await avisarTV("cair")
        e = await apertar(.pausar)
        confere("TV fora do ar", e?.fase == .semResposta)
        await avisarTV("reset?item=\(a.item)")
        e = await apertar(.ver)
        confere("tentar de novo", e?.fase == .tocando)
        await avisarTV("reset?item=outrofilme")
        e = await apertar(.pausar)
        confere("outro filme na TV: não mexe", e == nil)
        let mexeu = await avisarTV("comandos")
        confere("nenhum comando no filme dos outros", mexeu == "0", mexeu)
        await avisarTV("reset?item=\(a.item)")
        abrir(a, Estado(fase: .tocando, posicao: 600, quando: Date(), duracao: 7672, volume: 50))
        e = await apertar(.parar)
        confere("parar tira o cartão", e == nil)
        let parou = await avisarTV("estado")
        confere("parou na TV", parou == "IDLE", parou)
        DemoMode.log("CARTAO FIM falhas=\(falhas)")
    }

    /// Controle da TV de mentira (http, porta 8010).
    @discardableResult
    private func avisarTV(_ caminho: String) async -> String {
        guard let u = URL(string: "http://127.0.0.1:8010/\(caminho)"),
              let r = try? await URLSession.shared.data(from: u) else { return "sem resposta" }
        return String(decoding: r.0, as: UTF8.self)
    }
}

struct CartaoTVDemoView: View {
    @ObservedObject var demo = CartaoTVDemo.unico

    var body: some View {
        if !demo.amostras.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(demo.amostras) { x in
                    CartaoTVView(a: x.a, e: x.e, vencido: x.vencido)
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                }
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 0.2, green: 0.04, blue: 0.06))
            .ignoresSafeArea()
        }
    }
}
#endif

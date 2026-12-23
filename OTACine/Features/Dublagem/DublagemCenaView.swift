import SwiftUI
import UIKit

// A cena (`telaVer` do site): vozes originais × dublagem, quem fez cada voz e "Mandar no grupo".

@MainActor
final class DublagemVer: ObservableObject {
    @Published private(set) var cena: DublagemCena
    /// Tocando as vozes originais.
    @Published private(set) var original: Bool
    /// O vídeo da dublagem já está no aparelho, com o nome da cena, pronto para mandar.
    @Published private(set) var paraMandar: URL?

    let palco = DublagemPalco()
    let eu: String?
    private let store: DublagemStore
    private var vivo = false
    private var troca: Task<Void, Never>?

    init(cena: DublagemCena, store: DublagemStore) {
        self.cena = cena
        self.store = store
        self.eu = store.meuId
        self.original = cena.mix == nil || cena.misturando
    }

    var temMix: Bool { cena.mix != nil && !cena.misturando }

    var aviso: String {
        if cena.misturando { return "Juntando as vozes…" }
        if cena.mixErro { return "Não consegui juntar as vozes. Grave uma fala de novo." }
        guard !DublagemConta.faltaVoz(cena).isEmpty else { return "" }
        return DublagemTexto.faltaVoz(cena, eu: eu, contaEu: true) + "."
    }

    func entrar() {
        guard !vivo else { return }
        vivo = true
        if store.emDemo {
            palco.fixar(max(0, (cena.falas.first?.a ?? 0) - 0.05))
            return
        }
        palco.ligar()
        if !palco.pronto { carregar(em: 0, seguir: false) }
        if temMix { prepararMandar() }
    }

    func sair() {
        // A tela cheia por cima não é sair.
        guard vivo, !palco.cheia else { return }
        vivo = false
        troca?.cancel()
        palco.desligar()
    }

    /// Espera o servidor juntar as vozes (pergunta a cada 1,2 s).
    func esperarMistura() async {
        guard !store.emDemo else { return }
        var falhas = 0
        while cena.misturando && !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if Task.isCancelled { return }
            do {
                let nova = try await store.cena(cena.id)
                falhas = 0
                guard !nova.misturando else { continue }
                cena = nova
                if temMix && !nova.mixErro {
                    original = false
                    carregar(em: palco.posicao, seguir: palco.tocando)
                    prepararMandar()
                }
            } catch {
                falhas += 1
                if falhas > 20 { return }
            }
        }
    }

    /// Troca entre as vozes originais e a dublagem sem perder o ponto.
    func trocar() {
        guard temMix, !store.emDemo else { return }
        original.toggle()
        carregar(em: nil, seguir: nil)
    }

    /// `ponto`/`seguir` nil = o que estiver valendo quando o arquivo chegar.
    private func carregar(em ponto: Double?, seguir: Bool?) {
        troca?.cancel()
        let id = cena.id
        let versao = original ? nil : cena.mix
        let nome = original ? "cena.mp4" : "final.mp4"
        troca = Task {
            do {
                let u = try await store.arquivo(cena: id, nome: nome, versao: versao)
                guard !Task.isCancelled, self.vivo else { return }
                self.palco.carregar(u, em: ponto ?? self.palco.posicao, seguir: seguir ?? self.palco.tocando)
            } catch {
                guard !Task.isCancelled, self.vivo else { return }
                self.palco.naoCarregou()
                self.store.avisarErro(error)
            }
        }
    }

    private func prepararMandar() {
        guard cena.pronta, paraMandar == nil, let mix = cena.mix else { return }
        let id = cena.id
        let arquivo = DublagemConta.nomeArquivo(cena.titulo)
        Task {
            guard let u = try? await store.arquivo(cena: id, nome: "final.mp4", versao: mix) else { return }
            self.paraMandar = DublagemArquivos.paraMandar(u, nome: arquivo)
        }
    }

    /// Folha de compartilhar do iOS com o vídeo.
    func mandar() {
        guard let u = paraMandar, let topo = DublagemVer.controladorDoTopo() else { return }
        palco.pausar()
        let folha = UIActivityViewController(activityItems: [u], applicationActivities: nil)
        if let pop = folha.popoverPresentationController {
            pop.sourceView = topo.view
            pop.sourceRect = CGRect(x: topo.view.bounds.midX, y: topo.view.bounds.midY, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        topo.present(folha, animated: true)
    }

    private static func controladorDoTopo() -> UIViewController? {
        let cenas = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let janelas = cenas.flatMap { $0.windows }
        guard let janela = janelas.first(where: { $0.isKeyWindow }) ?? janelas.first,
              var vc = janela.rootViewController else { return nil }
        while let p = vc.presentedViewController, !p.isBeingDismissed { vc = p }
        return vc
    }
}

struct DublagemCenaView: View {
    let apagar: () -> Void

    @StateObject private var m: DublagemVer
    @EnvironmentObject private var dublagem: DublagemStore
    @EnvironmentObject private var router: Router

    init(cena: DublagemCena, store: DublagemStore, apagar: @escaping () -> Void) {
        _m = StateObject(wrappedValue: DublagemVer(cena: cena, store: store))
        self.apagar = apagar
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            cabecalho
                .padding(.horizontal, OTALayout.gutter)
                .padding(.bottom, 22)
            DublagemPalcoView(palco: m.palco, cena: m.cena, eu: m.eu, capa: dublagem.capa(m.cena),
                              aoTocar: { m.palco.alternar() })
            DublagemCenaControles(m: m, palco: m.palco)
            DublagemAviso(texto: m.aviso)
            links
        }
        .onAppear { m.entrar() }
        .onDisappear { m.sair() }
        .dublagemForaDaTela { m.palco.pausar() }
        .task { await m.esperarMistura() }
    }

    private var faltaMinha: Bool { DublagemConta.faltaMinha(m.cena, m.eu) }

    private var cabecalho: some View {
        let comFala = m.cena.personagens.filter { p in m.cena.falas.contains { $0.p == p.id } }
        return VStack(alignment: .leading, spacing: 0) {
            DublagemVolta(titulo: DublagemTexto.feitoEmCasa, destino: .dublagens)
            DublagemTitulo(titulo: m.cena.titulo)
            FlowLayout(spacing: 20, lineSpacing: 8) {
                ForEach(comFala) { p in
                    DublagemQuemFaz(personagem: p, eu: m.eu)
                }
            }
            .padding(.top, 14)
            if faltaMinha {
                DublagemBotao(titulo: "Gravar minha voz", glifo: .casa(.mic), estilo: .vermelho, cresce: true) {
                    router.push(.dublagem(id: m.cena.id, tela: .gravar))
                }
                .padding(.top, 16)
            }
            if m.cena.pronta {
                DublagemBotao(titulo: "Mandar no grupo", glifo: .casa(.enviar), cresce: true,
                              desligado: m.paraMandar == nil && !dublagem.emDemo) { m.mandar() }
                    .padding(.top, faltaMinha ? 12 : 16)
            }
        }
    }

    private var links: some View {
        FlowLayout(spacing: 26, lineSpacing: 0, alignment: .center) {
            DublagemLink(titulo: m.cena.filme.isEmpty ? "Ver o filme" : m.cena.filme) {
                DublagemPagina.abrirFilme(m.cena, router)
            }
            if !faltaMinha && !DublagemConta.minhasFalas(m.cena, m.eu).isEmpty {
                DublagemLink(titulo: "Refazer minha voz") {
                    router.push(.dublagem(id: m.cena.id, tela: .gravar))
                }
            }
            if m.cena.minha {
                DublagemLink(titulo: "Mudar as falas") {
                    router.push(.dublagem(id: m.cena.id, tela: .falas))
                }
            }
            if m.cena.minha || dublagem.souAdmin {
                DublagemLink(titulo: "Apagar", acao: apagar)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, 8)
    }
}

/// "Você faz Síndico" / "Quem quiser pode fazer Vizinha".
private struct DublagemQuemFaz: View {
    let personagem: DublagemPersonagem
    let eu: String?

    var body: some View {
        HStack(spacing: 8) {
            DublagemAvatar(pessoa: personagem.de)
            (Text(DublagemTexto.nome(personagem.de, eu: eu)).fontWeight(.bold).foregroundColor(Color.gelo)
                + Text((personagem.de == nil ? " pode fazer " : " faz ") + personagem.nome))
                .font(.ui(16))
                .foregroundStyle(Color.gelo82)
                .lineLimit(2)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct DublagemCenaControles: View {
    @ObservedObject var m: DublagemVer
    @ObservedObject var palco: DublagemPalco

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                DublagemBotao(titulo: palco.tocando ? "Pausar" : "Ver a cena",
                              glifo: .ota(palco.tocando ? .pause : .play), estilo: .branco,
                              desligado: !palco.pronto && !DemoMode.isActive) { palco.alternar() }
                Button {
                    palco.cheia = true
                } label: {
                    OTAIcon(.fullscreen, size: 20)
                        .foregroundStyle(Color.gelo)
                        .frame(width: 50, height: 50)
                        .background(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular)
                            .fill(Color.otaFill))
                }
                .buttonStyle(.pressBtn)
                .disabled(!palco.pronto)
                .accessibilityLabel("Tela cheia")
            }
            if m.temMix {
                DublagemBotao(titulo: m.original ? "Ouvir a dublagem" : "Ouvir as vozes originais", cresce: true) {
                    m.trocar()
                }
            }
        }
        .padding(.top, 18)
        .padding(.horizontal, OTALayout.gutter)
    }
}

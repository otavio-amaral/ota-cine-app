import SwiftUI
import UIKit

// "Sua vez, Síndico" (`telaGravar` do site): o botão redondo grava a fala escolhida enquanto o
// texto corre até a linha vermelha; dá para ouvir, refazer e adiantar ou atrasar.

struct DublagemGravarView: View {
    /// Âncora do vídeo na rolagem da página.
    static let ancora = "dublagem.palco"

    /// Rola a página até o vídeo.
    let irAoVideo: () -> Void

    @StateObject private var m: DublagemGravacao
    @EnvironmentObject private var dublagem: DublagemStore
    @EnvironmentObject private var router: Router

    init(cena: DublagemCena, store: DublagemStore, irAoVideo: @escaping () -> Void) {
        self.irAoVideo = irAoVideo
        _m = StateObject(wrappedValue: DublagemGravacao(cena: cena, store: store))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            cabecalho
                .padding(.horizontal, OTALayout.gutter)
                .padding(.bottom, 22)
            DublagemPalcoView(palco: m.palco, cena: m.cena, eu: m.eu, capa: dublagem.capa(m.cena))
                .id(DublagemGravarView.ancora)
            DublagemGravarControles(m: m, palco: m.palco)
            if m.semPermissao { ajustes }
            lista
        }
        .onAppear { m.entrar() }
        .onDisappear { m.sair() }
        .dublagemForaDaTela { m.interromper() }
    }

    private var titulo: String {
        var papeis: [String] = []
        for f in m.minhas {
            guard let n = m.cena.personagem(f.p)?.nome, !papeis.contains(n) else { continue }
            papeis.append(n)
        }
        if papeis.allSatisfy({ $0.hasPrefix("Personagem") }) { return "Sua vez" }
        return "Sua vez, " + DublagemConta.juntar(papeis)
    }

    private var cabecalho: some View {
        VStack(alignment: .leading, spacing: 0) {
            if m.cena.minha {
                DublagemVolta(titulo: "Falas", destino: .dublagem(id: m.cena.id, tela: .falas))
            } else {
                DublagemVolta(titulo: m.cena.titulo, destino: .dublagem(id: m.cena.id, tela: .cena))
            }
            DublagemTitulo(titulo: titulo, sub: "Fale quando o texto encostar na linha vermelha.")
            DublagemBotao(titulo: "Ver como ficou", estilo: m.tudoGravado ? .branco : .vidro, cresce: true) {
                router.push(.dublagem(id: m.cena.id, tela: .cena))
            }
            .padding(.top, 16)
        }
    }

    /// Microfone negado: o caminho até os Ajustes.
    private var ajustes: some View {
        DublagemBotao(titulo: "Abrir os Ajustes") {
            if let u = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(u)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 12)
    }

    private var lista: some View {
        VStack(spacing: 4) {
            ForEach(Array(m.cena.falas.enumerated()), id: \.element.id) { par in
                DublagemGravarLinha(numero: par.offset + 1, fala: par.element,
                                    personagem: m.cena.personagem(par.element.p),
                                    eu: m.eu, escolhida: m.sel == par.element.id) {
                    m.escolher(par.element.id)
                    irAoVideo()
                }
            }
        }
        .padding(.horizontal, OTALayout.gutter - 12)
        .padding(.top, 20)
    }
}

/// Ouvir, gravar, próxima, o acerto de tempo e o aviso.
private struct DublagemGravarControles: View {
    @ObservedObject var m: DublagemGravacao
    @ObservedObject var palco: DublagemPalco

    var body: some View {
        let f = m.fala
        let gravada = f?.gravada == true
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                DublagemBotao(titulo: "Ouvir", glifo: .ota(.play), cresce: true, margem: 8,
                              desligado: !gravada || m.ocupado) { m.ouvir() }
                botaoGravar
                DublagemBotao(titulo: "Próxima", cresce: true, margem: 8,
                              desligado: m.ocupado || m.minhas.count < 2) { m.proxima() }
            }
            .padding(.top, 18)
            if gravada && !m.ocupado {
                acerto(f?.ajuste ?? 0)
            }
            Text(m.aviso)
                .font(.ui(15))
                .foregroundStyle(Color.cinza)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 22)
                .padding(.top, 12)
        }
        .padding(.horizontal, OTALayout.gutter)
    }

    private var gravando: Bool { m.modo == .conta || m.modo == .gravando }

    private var botaoGravar: some View {
        Button {
            m.botaoGravar()
        } label: {
            ZStack {
                Circle().fill(Color.gelo)
                RoundedRectangle(cornerRadius: gravando ? 8 : 30, style: .circular)
                    .fill(Color.vermelho)
                    .frame(width: gravando ? 30 : 60, height: gravando ? 30 : 60)
                    .animation(.otaEase(0.25), value: gravando)
            }
            .frame(width: 76, height: 76)
            .contentShape(Circle())
        }
        .buttonStyle(.pressRound)
        .disabled(!palco.pronto && !DemoMode.isActive)
        .opacity(!palco.pronto && !DemoMode.isActive ? 0.45 : 1)
        .accessibilityLabel(gravando ? "Parar" : "Gravar esta fala")
    }

    private func acerto(_ n: Double) -> some View {
        HStack(spacing: 8) {
            DublagemBotao(titulo: "Mais cedo", pequeno: true, margem: 14) { m.ajustar(-0.1) }
            Text(DublagemTexto.ajuste(n))
                .font(.ui(15))
                .monospacedDigit()
                .foregroundStyle(Color.gelo)
                .frame(minWidth: 100)
            DublagemBotao(titulo: "Mais tarde", pequeno: true, margem: 14) { m.ajustar(0.1) }
        }
        .padding(.top, 14)
    }
}

/// Uma fala do roteiro: de quem é, se já foi gravada e o botão de escolher.
private struct DublagemGravarLinha: View {
    let numero: Int
    let fala: DublagemFala
    let personagem: DublagemPersonagem?
    let eu: String?
    let escolhida: Bool
    let escolher: () -> Void

    private var minha: Bool {
        guard let personagem else { return false }
        return DublagemConta.podeFazer(personagem, eu)
    }

    private var situacao: String {
        let nome = personagem?.nome ?? ""
        if fala.gravada { return nome + ", gravada" }
        if minha { return nome + ", falta gravar" }
        return nome + ", com " + DublagemTexto.nome(personagem?.de, eu: eu)
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            DublagemAvatar(pessoa: personagem?.de)
            VStack(alignment: .leading, spacing: 1) {
                Text(situacao)
                    .font(.ui(13))
                    .foregroundStyle(Color.cinza)
                Text(fala.t)
                    .font(.ui(16))
                    .foregroundStyle(Color.gelo)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if minha { botao }
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .circular).fill(escolhida ? Color.breu3 : Color.clear))
        .contentShape(Rectangle())
        .onTapGesture { if minha { escolher() } }
    }

    private var botao: some View {
        Button(action: escolher) {
            DublagemGlifoView(glifo: fala.gravada ? .ota(.check) : .casa(.mic), size: 19)
                .foregroundStyle(fala.gravada ? Color(hex: 0x120D0E) : Color.gelo)
                .frame(width: 44, height: 44)
                .background(Circle().fill(fala.gravada ? Color.gelo : Color.otaFill))
                .contentShape(Circle())
        }
        .buttonStyle(.pressRound)
        .accessibilityLabel((fala.gravada ? "Gravada. " : "") + "Escolher a fala \(numero)")
        .accessibilityAddTraits(escolhida ? .isSelected : [])
    }
}

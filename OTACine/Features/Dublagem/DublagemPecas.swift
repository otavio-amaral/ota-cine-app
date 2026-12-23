import SwiftUI

// Peças comuns das telas da Dublagem e do Bolão: ícones, botões (`.dbtn`), avatar com "?",
// link de voltar (`.cvolta`) e o cartão de "Feito em casa" (`.fcasa`).

// MARK: - Ícones (viewBox 24, traço 2)

struct DublagemIcone: View {
    enum Forma {
        case mic
        case enviar
        case lixo
        case menos

        var path: String {
            switch self {
            case .mic:
                return "M12 3a3 3 0 0 1 3 3v5a3 3 0 0 1-6 0V6a3 3 0 0 1 3-3zM5.5 11.5a6.5 6.5 0 0 0 13 0M12 18v3"
            case .enviar:
                return "M12 15V4M8 7.5L12 4l4 3.5M5 13v5.5A1.5 1.5 0 0 0 6.5 20h11a1.5 1.5 0 0 0 1.5-1.5V13"
            case .lixo:
                return "M5 7h14M10 7V4.5h4V7M7 7l.8 12.5h8.4L17 7"
            case .menos:
                return "M5 12h14"
            }
        }
    }

    let forma: Forma
    let size: CGFloat

    var body: some View {
        SVGShape(path: forma.path, viewBox: CGRect(x: 0, y: 0, width: 24, height: 24))
            .stroke(style: StrokeStyle(lineWidth: size / 12, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Ícone de um botão: do app ou da Dublagem.
enum DublagemGlifo: Equatable {
    case ota(OTAGlyph)
    case casa(DublagemIcone.Forma)
}

struct DublagemGlifoView: View {
    let glifo: DublagemGlifo
    let size: CGFloat

    var body: some View {
        switch glifo {
        case .ota(let g): OTAIcon(g, size: size)
        case .casa(let f): DublagemIcone(forma: f, size: size)
        }
    }
}

// MARK: - Botões

/// `.btn` com os fundos destas telas: vidro (`.dbtn`), vermelho (`.dbtn--r`) e branco.
struct DublagemBotao: View {
    enum Estilo {
        case vidro
        case vermelho
        case branco
    }

    let titulo: String
    var glifo: DublagemGlifo? = nil
    var estilo: Estilo = .vidro
    /// Ocupa a largura toda.
    var cresce = false
    /// Mais baixo e com menos respiro ("Mais cedo", "Mais tarde").
    var pequeno = false
    var margem: CGFloat = 16
    var desligado = false
    let acao: () -> Void

    private var fundo: Color {
        switch estilo {
        case .vidro: return Color.otaFill
        case .vermelho: return Color.vermelho
        case .branco: return Color.gelo
        }
    }

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 8) {
                if let glifo { DublagemGlifoView(glifo: glifo, size: 20) }
                Text(titulo)
                    .font(.ui(pequeno ? 15 : 17, .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .foregroundStyle(estilo == .branco ? Color.black : Color.gelo)
            .padding(.horizontal, margem)
            .frame(maxWidth: cresce ? .infinity : nil)
            .frame(height: pequeno ? 44 : 50)
            .background(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular).fill(fundo))
            .contentShape(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular))
        }
        .buttonStyle(.pressBtn)
        .disabled(desligado)
        .opacity(desligado ? 0.45 : 1)
    }
}

/// Botão só de ícone, com 44 de toque (`.cmini`).
struct DublagemMini: View {
    let glifo: DublagemGlifo
    let rotulo: String
    let acao: () -> Void

    var body: some View {
        Button(action: acao) {
            DublagemGlifoView(glifo: glifo, size: 18)
                .foregroundStyle(Color.gelo)
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressIcon)
        .accessibilityLabel(rotulo)
    }
}

/// Link de texto (`.linkbtn`) com um ícone da Dublagem na frente.
struct DublagemLink: View {
    let titulo: String
    var glifo: DublagemGlifo? = nil
    var cor: Color = .gelo
    let acao: () -> Void

    var body: some View {
        Button(action: acao) {
            HStack(spacing: 6) {
                if let glifo { DublagemGlifoView(glifo: glifo, size: 17) }
                Text(titulo)
                    .font(.ui(15, .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(cor)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressLink)
    }
}

/// `.cvolta`: "‹ Feito em casa". Volta de verdade se a página de baixo é o destino.
struct DublagemVolta: View {
    let titulo: String
    let destino: Route

    @EnvironmentObject private var router: Router

    var body: some View {
        DublagemLink(titulo: titulo, glifo: .ota(.back), cor: .cinza) {
            let pilha = router.currentPath
            if pilha.count > 1, pilha[pilha.count - 2] == destino {
                router.back()
            } else {
                router.replaceTop(with: destino)
            }
        }
        .accessibilityLabel("Voltar para " + titulo)
    }
}

// MARK: - Avatar

/// Avatar da pessoa, ou "?" para "quem quiser".
struct DublagemAvatar: View {
    let pessoa: CasaPessoa?
    var size: CGFloat = 30

    var body: some View {
        if let pessoa {
            ComunidadeAvatar(pessoa: pessoa, size: size)
        } else {
            Text("?")
                .font(.ui(size * 0.42, .bold))
                .foregroundStyle(Color.cinza)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.breu3))
                .accessibilityHidden(true)
        }
    }
}

/// Avatares um por cima do outro, com aro do fundo.
struct DublagemAvatares: View {
    let pessoas: [CasaPessoa]
    var size: CGFloat = 30

    var body: some View {
        HStack(spacing: -7) {
            ForEach(Array(pessoas.enumerated()), id: \.offset) { par in
                ComunidadeAvatar(pessoa: par.element, size: size)
                    .padding(2)
                    .background(Circle().fill(Color.breu))
                    .padding(-2)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Cartão (.fcasa)

struct FeitoEmCasaCartao: View {
    let imagem: URL?
    let pessoas: [CasaPessoa]
    let titulo: String
    let texto: String
    /// O cartão grande da cena que acabou de ficar pronta.
    var grande = false
    var altura: CGFloat = 210
    let acao: () -> Void

    var body: some View {
        Button(action: acao) {
            conteudo
                .frame(maxWidth: .infinity, minHeight: altura, alignment: .bottomLeading)
                .background(fundo)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .circular))
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .circular))
        }
        .buttonStyle(.pressTile)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titulo + ". " + texto)
        .accessibilityAddTraits(.isButton)
    }

    private var conteudo: some View {
        VStack(alignment: .leading, spacing: grande ? 10 : 6) {
            DublagemAvatares(pessoas: pessoas, size: grande ? 38 : 30)
                .padding(.bottom, 2)
            Text(titulo)
                .font(.ui(grande ? 30 : 20, .bold))
                .tracking(grande ? -1 : -0.4)
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Text(texto)
                .font(.ui(grande ? 16 : 14))
                .foregroundStyle(Color.gelo82)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(grande ? 20 : 18)
    }

    private var fundo: some View {
        ZStack {
            Color.breu3
            RemoteImage(url: imagem, mode: .fill(grande ? UnitPoint(x: 0.5, y: 0.3) : .center))
            LinearGradient(stops: [
                .init(color: Color(rgba: 14, 11, 12, 0.95), location: 0.08),
                .init(color: Color(rgba: 14, 11, 12, 0.15), location: 0.78),
            ], startPoint: .bottom, endPoint: .top)
        }
    }
}

/// Cartão de uma cena dublada: abre a gravação se só falta a minha voz.
struct DublagemCartao: View {
    let cena: DublagemCena
    var grande = false
    var altura: CGFloat = 210

    @EnvironmentObject private var dublagem: DublagemStore
    @EnvironmentObject private var router: Router

    var body: some View {
        let eu = dublagem.meuId
        FeitoEmCasaCartao(imagem: dublagem.capa(cena), pessoas: pessoas,
                          titulo: cena.titulo, texto: texto(eu), grande: grande, altura: altura) {
            let grava = !cena.pronta && cena.chamada && DublagemConta.faltaMinha(cena, eu)
            router.push(.dublagem(id: cena.id, tela: grava ? .gravar : .cena))
        }
    }

    private var pessoas: [CasaPessoa] {
        guard cena.pronta else { return cena.de.map { [$0] } ?? [] }
        var out: [CasaPessoa] = []
        for p in cena.personagens {
            guard let de = p.de, !out.contains(where: { DublagemConta.mesmo($0.id, de.id) }) else { continue }
            out.append(de)
        }
        return out
    }

    private func texto(_ eu: String?) -> String {
        let e = DublagemTexto.estado(cena, eu: eu)
        return cena.filme.isEmpty ? e : e + ". " + cena.filme
    }
}

// MARK: - Página

/// Aviso embaixo dos botões, com altura guardada para a tela não pular.
struct DublagemAviso: View {
    let texto: String

    var body: some View {
        Text(texto)
            .font(.ui(15))
            .foregroundStyle(Color.cinza)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 22)
            .padding(.top, 12)
            .padding(.horizontal, OTALayout.gutter)
    }
}

/// Título (e a linha de baixo) das telas da cena.
struct DublagemTitulo: View {
    let titulo: String
    var sub: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(titulo)
                .font(.ui(33.6, .heavy))
                .tracking(-0.84)
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let sub {
                Text(sub)
                    .font(.ui(16))
                    .foregroundStyle(Color.cinza)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// `.nores` com o microfone no círculo e até dois botões.
struct DublagemVazio<Botoes: View>: View {
    let titulo: String
    let texto: String
    let botoes: Botoes

    init(titulo: String, texto: String, @ViewBuilder botoes: () -> Botoes) {
        self.titulo = titulo
        self.texto = texto
        self.botoes = botoes()
    }

    var body: some View {
        VStack(spacing: 8) {
            DublagemIcone(forma: .mic, size: 30)
                .foregroundStyle(Color.gelo)
                .frame(width: 64, height: 64)
                .background(Circle().fill(Color.otaFill))
                .padding(.bottom, 6)
            Text(titulo)
                .font(.ui(20, .bold))
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
            Text(texto)
                .font(.ui(16))
                .foregroundStyle(Color.cinza)
            HStack(spacing: 12) { botoes }
                .padding(.top, 14)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.vertical, 44)
    }
}

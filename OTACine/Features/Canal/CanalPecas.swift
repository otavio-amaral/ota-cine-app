import SwiftUI

// Peças que se repetem nas telas do Canal OTA (spec/recursos.md §13).

enum CanalCor {
    static let gelo78 = Color(rgba: 238, 240, 248, 0.78)
    static let gelo84 = Color(rgba: 238, 240, 248, 0.84)
    static let trilho = Color(rgba: 238, 240, 248, 0.24)
}

/// "No ar agora": ponto vermelho pulsando e o texto (`.noar`).
struct CanalNoAr: View {
    let texto: String
    var tamanho: CGFloat = 15
    /// Cinza e parado: "Atrasado".
    var apagado = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsa = false

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(apagado ? Color.cinza : Color.vermelho)
                .frame(width: 9, height: 9)
                .opacity(pulsa ? 0.45 : 1)
                .animation(pulsa ? Animation.easeInOut(duration: 1).repeatForever(autoreverses: true) : nil, value: pulsa)
            Text(texto)
                .font(.ui(tamanho, .bold))
                .lineLimit(1)
        }
        .foregroundStyle(Color.gelo)
        .onAppear {
            // Parado nas capturas e com menos movimento.
            pulsa = !reduceMotion && !apagado && !DemoMode.isActive
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(texto)
    }
}

/// `.cbarra`: 4 pt, vermelha sobre gelo 24%.
struct CanalBarra: View {
    /// 0…1
    let fracao: Double
    var reta = false

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                CanalCor.trilho
                Color.vermelho.frame(width: g.size.width * CGFloat(min(1, max(0, fracao))))
            }
        }
        .frame(height: 4)
        .clipShape(RoundedRectangle(cornerRadius: reta ? 0 : 2, style: .circular))
        .accessibilityHidden(true)
    }
}

/// Até 4 iniciais encostadas e a frase ("Vi e Mãe estão vendo").
struct CanalGente: View {
    let pessoas: [CasaPessoa]
    let frase: String

    var body: some View {
        if !frase.isEmpty {
            HStack(spacing: 10) {
                HStack(spacing: -7) {
                    ForEach(Array(pessoas.prefix(4))) { p in
                        ComunidadeAvatar(pessoa: p, size: 30)
                            .background(Circle().fill(Color.breu).padding(-2))
                    }
                }
                Text(frase)
                    .font(.ui(15))
                    .foregroundStyle(CanalCor.gelo84)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// Imagem 16:9 com cantos (`quadro`).
struct CanalQuadro: View {
    let url: URL?
    let largura: CGFloat
    var raio: CGFloat = 9

    var body: some View {
        RemoteImage(url: url)
            .frame(width: largura, height: largura * 9 / 16)
            .background(Color.breu3)
            .clipShape(RoundedRectangle(cornerRadius: raio, style: .circular))
            .accessibilityHidden(true)
    }
}

/// `.btn.cbtn--s`: 40 de altura, 14 pt; branco quando escolhido.
struct CanalBotaoPequeno: View {
    let titulo: String
    var branco = false
    let acao: () -> Void

    var body: some View {
        Button(action: acao) { CanalPilulaTexto(titulo: titulo, branco: branco) }
            .buttonStyle(.pressBtn)
    }
}

/// Só o desenho (dentro da faixa da Início, que já é um botão inteiro).
struct CanalPilulaTexto: View {
    let titulo: String
    var branco = false

    var body: some View {
        Text(titulo)
            .font(.ui(14, .bold))
            .lineLimit(1)
            .foregroundStyle(branco ? Color.black : Color.gelo)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 10, style: .circular).fill(branco ? Color.gelo : Color.otaFill))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .circular))
            .fixedSize()
    }
}

/// `.btn.cbtn`: 50 de altura, cinza.
struct CanalBotaoCinza: View {
    let titulo: String
    var cresce = false
    let acao: () -> Void

    var body: some View {
        Button(action: acao) {
            Text(titulo)
                .font(.ui(17, .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(Color.gelo)
                .padding(.horizontal, cresce ? 14 : 24)
                .frame(maxWidth: cresce ? .infinity : nil)
                .frame(height: 50)
                .background(RoundedRectangle(cornerRadius: 10, style: .circular).fill(Color.otaFill))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .circular))
        }
        .buttonStyle(.pressBtn)
    }
}

/// "Hoje", "Amanhã", "Sexta" (`.cdias`).
struct CanalDias: View {
    let dias: [CanalDia]
    let hoje: String
    let escolhido: String
    let escolher: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(dias) { d in
                    pilula(d)
                }
            }
            .padding(.horizontal, OTALayout.gutter)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Dia")
    }

    private func pilula(_ d: CanalDia) -> some View {
        let ligado = d.dia == escolhido
        return Button {
            escolher(d.dia)
        } label: {
            Text(CanalConta.rotuloDia(d.dia, hoje: hoje))
                .font(.ui(15, .semibold))
                .foregroundStyle(ligado ? Color.black : Color.gelo)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .background(Capsule().fill(ligado ? Color.gelo : Color.breu3))
                .contentShape(Capsule())
        }
        .buttonStyle(.pressPill)
        .accessibilityAddTraits(ligado ? .isSelected : [])
    }
}

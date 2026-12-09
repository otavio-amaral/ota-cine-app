import SwiftUI

// Ícones e botões dos recursos dentro do player (spec/recursos.md §6 e §7), com o mesmo
// desenho do site (viewBox 24, traço 2, pontas redondas).

struct PlayerCasaIcone: View {
    enum Forma {
        /// "O que ele disse?": balão com a seta de voltar.
        case oque
        /// "Elenco": uma pessoa com uma estrela ao lado (o de duas pessoas é o da Sessão a dois).
        case elenco
        /// "Guardar a cena": moldura com montanhas.
        case cena
        /// Modo cama.
        case lua
        /// Caderno de falas: balão com linhas.
        case fala
        /// Apagar.
        case x

        var path: String {
            switch self {
            case .oque:
                return "M4 4.5h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-9l-4 3v-3H4a1 1 0 0 1-1-1v-10a1 1 0 0 1 1-1z"
                    + "M10.4 7.4L8 9.9l2.4 2.5M8.3 9.9h5a2.4 2.4 0 0 1 2.4 2.4v.4"
            case .elenco:
                return "M5.8 8a3.2 3.2 0 1 0 6.4 0a3.2 3.2 0 1 0-6.4 0z"
                    + "M3.5 19.5a5.5 5.5 0 0 1 11 0"
                    + "M18 9.4L18.88 11.79L21.42 11.89L19.43 13.46L20.12 15.91"
                    + "L18 14.5L15.88 15.91L16.57 13.46L14.58 11.89L17.12 11.79z"
            case .cena:
                return "M5.5 4.5h13a2.5 2.5 0 0 1 2.5 2.5v10a2.5 2.5 0 0 1-2.5 2.5h-13A2.5 2.5 0 0 1 3 17V7a2.5 2.5 0 0 1 2.5-2.5z"
                    + "M3.6 16.4l4.9-4.9 4 4 2.6-2.6 5.3 5.3"
                    + "M14 9.4a1.6 1.6 0 1 0 3.2 0a1.6 1.6 0 1 0-3.2 0z"
            case .lua:
                return "M19.5 14.6A8 8 0 1 1 9.4 4.5a6.4 6.4 0 0 0 10.1 10.1z"
            case .fala:
                return "M4 4.5h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-9l-4 3v-3H4a1 1 0 0 1-1-1v-10a1 1 0 0 1 1-1z"
                    + "M7.5 9h9M7.5 12.5h6"
            case .x:
                return "M6 6l12 12M18 6L6 18"
            }
        }
    }

    let forma: Forma
    let size: CGFloat
    var strokeWidth: CGFloat = 2

    var body: some View {
        let scale = size / 24
        SVGShape(path: forma.path, viewBox: CGRect(x: 0, y: 0, width: 24, height: 24))
            .stroke(style: StrokeStyle(lineWidth: strokeWidth * scale, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// `.pbtn--label` (Elenco, Guardar a cena): ícone 21 + texto 600 15 numa cápsula de 42 de
/// altura; em telas de até 640 pt só o ícone (o texto vira o rótulo do VoiceOver).
struct PlayerAcaoBotao: View {
    let forma: PlayerCasaIcone.Forma
    let titulo: String
    let mostraTexto: Bool
    var ocupado: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                PlayerCasaIcone(forma: forma, size: 21)
                if mostraTexto {
                    Text(titulo)
                        .font(.ui(15, .semibold))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
            .foregroundStyle(Color.gelo)
            .padding(.leading, mostraTexto ? 11 : 0)
            .padding(.trailing, mostraTexto ? 15 : 0)
            .frame(width: mostraTexto ? nil : 42, height: 42)
            .contentShape(Capsule())
        }
        .buttonStyle(.pressPlayerSmall)
        .opacity(ocupado ? 0.55 : 1)
        .allowsHitTesting(!ocupado)
        .accessibilityLabel(titulo)
    }
}

/// A lua do Modo cama (`.pbtn--lua`): compacta, do tamanho de um botão (42) para a pílula
/// caber em telas de 375 pt — ícone 17 e, embaixo, o tempo que falta em letra pequena
/// ("29:12"; no "fim desta cena" só "cena"). Tocar abre o menu do player no "Dormir".
struct PlayerLuaBotao: View {
    @ObservedObject var sono: SonoTimer
    let action: () -> Void

    var body: some View {
        if sono.ligado {
            Button(action: action) {
                VStack(spacing: 1) {
                    PlayerCasaIcone(forma: .lua, size: 17)
                    Text(texto)
                        .font(.ui(10, .semibold))
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .foregroundStyle(Color.gelo)
                .frame(width: 42, height: 42)
                .contentShape(Circle())
            }
            .buttonStyle(.pressPlayerSmall)
            .accessibilityLabel(CamaTexto.luaRotulo(restante: sono.restanteMostrado))
        }
    }

    private var texto: String {
        if let r = sono.restanteMostrado { return OTAFormat.clock(Double(r)) }
        return CamaTexto.fimCurto
    }
}

import AppIntents
import SwiftUI
import UIKit
import WidgetKit

// Desenho do cartão da TV: a cena do filme ocupa o cartão, com o logotipo, os botões e o
// progresso na borda de baixo. Entra no app (só para as fotos de teste) e na extensão.

enum CartaoTVCor {
    static let gelo = Color(red: 238 / 255, green: 240 / 255, blue: 248 / 255)
    static let breu = Color(red: 11 / 255, green: 9 / 255, blue: 10 / 255)
    static let vermelho = Color(red: 224 / 255, green: 18 / 255, blue: 28 / 255)
}

// MARK: - Logotipo em uma cor

/// 2 bits por ponto (4 tons), da esquerda para a direita, comprimido com zlib.
enum CartaoTVLogo {
    static func guardar(_ tons: [UInt8]) -> Data? {
        var b = Data(capacity: tons.count / 4 + 1)
        var i = 0
        while i < tons.count {
            var x: UInt8 = 0
            for k in 0..<4 where i + k < tons.count { x |= (tons[i + k] & 3) << UInt8(k * 2) }
            b.append(x)
            i += 4
        }
        return try? (b as NSData).compressed(using: .zlib) as Data
    }

    static func imagem(_ dados: Data?, largura w: Int, altura h: Int) -> UIImage? {
        guard let dados, w > 0, h > 0, w * h <= 100_000,
              let b = try? (dados as NSData).decompressed(using: .zlib) as Data, b.count * 4 >= w * h else { return nil }
        let bytes = [UInt8](b)
        var px = [UInt8](repeating: 0, count: w * h * 4)
        for i in 0..<(w * h) {
            let a = Int(bytes[i / 4] >> UInt8((i % 4) * 2) & 3) * 85
            px[i * 4] = UInt8(238 * a / 255)
            px[i * 4 + 1] = UInt8(240 * a / 255)
            px[i * 4 + 2] = UInt8(248 * a / 255)
            px[i * 4 + 3] = UInt8(a)
        }
        guard let fonte = CGDataProvider(data: Data(px) as CFData),
              let cor = CGColorSpace(name: CGColorSpace.sRGB),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
                               space: cor, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                               provider: fonte, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Cartão

struct CartaoTVView: View {
    let a: CartaoTVAtributos
    let e: CartaoTVAtributos.ContentState
    /// O sistema passou da validade: o filme acabou e ninguém avisou.
    var vencido = false

    static let altura: CGFloat = 158

    private var fase: CartaoTVAtributos.ContentState.Fase {
        vencido && e.fase == .tocando ? .terminou : e.fase
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 0) {
                CartaoTVNome(a: a)
                    .frame(maxWidth: 186, minHeight: 44, maxHeight: 44, alignment: .leading)
                Text(linha)
                    .font(.system(size: 12.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(CartaoTVCor.gelo.opacity(0.88))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .shadow(color: .black.opacity(0.55), radius: 3, y: 1)
                    .padding(.top, 6)
                Spacer(minLength: 0)
                rodape
                    .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                    .padding(.bottom, 14)
            }
            .padding(.leading, 18)
            .padding(.trailing, 14)
            .padding(.top, 14)
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.altura)
        .overlay(alignment: .topTrailing) {
            if fase != .terminou {
                Button(intent: CartaoTVBotao(.parar)) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(CartaoTVCor.gelo)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(.black.opacity(0.5)))
                        .padding(12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Parar na TV")
            }
        }
        .overlay(alignment: .bottom) { CartaoTVProgresso(e: e, fase: fase).frame(height: 5).clipped() }
        .background { fundo }
        .clipped()
    }

    private var linha: String {
        var partes: [String] = []
        if let ep = a.episodio { partes.append(ep) }
        switch fase {
        case .abrindo:
            return "Abrindo na TV…"
        case .semResposta:
            return "Sem resposta da TV"
        case .tocando:
            partes.append(a.tv)
            if e.duracao > 0 { partes.append("termina às " + e.fim.formatted(date: .omitted, time: .shortened)) }
        case .pausado:
            partes.append(a.tv)
            partes.append("pausado")
        case .terminou:
            partes.append(partes.isEmpty ? "Terminou" : "terminou")
        }
        return partes.joined(separator: " · ")
    }

    @ViewBuilder private var rodape: some View {
        switch fase {
        case .tocando, .pausado:
            HStack(spacing: 0) {
                if e.volume != nil { simbolo("speaker.minus.fill", 18, .menos, "Diminuir o volume") }
                Spacer(minLength: 0)
                simbolo("gobackward.10", 23, .voltar, "Voltar 10 segundos")
                Spacer(minLength: 0)
                Button(intent: CartaoTVBotao(fase == .tocando ? .pausar : .tocar)) {
                    Image(systemName: fase == .tocando ? "pause.fill" : "play.fill")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(CartaoTVCor.breu)
                        .frame(width: 64, height: 44)
                        .background(Capsule().fill(CartaoTVCor.gelo))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(fase == .tocando ? "Pausar" : "Continuar")
                Spacer(minLength: 0)
                simbolo("goforward.10", 23, .avancar, "Avançar 10 segundos")
                Spacer(minLength: 0)
                if e.volume != nil { simbolo("speaker.plus.fill", 18, .mais, "Aumentar o volume") }
            }
            .padding(.leading, -8)
            .padding(.trailing, -4)
        case .semResposta:
            HStack {
                Text("Confira se a TV está ligada.")
                    .font(.system(size: 13))
                    .foregroundStyle(CartaoTVCor.gelo.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                Button(intent: CartaoTVBotao(.ver)) {
                    Text("Tentar de novo")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(CartaoTVCor.breu)
                        .padding(.horizontal, 16)
                        .frame(height: 38)
                        .background(Capsule().fill(CartaoTVCor.gelo))
                }
                .buttonStyle(.plain)
            }
        case .abrindo, .terminou:
            Color.clear
        }
    }

    private func simbolo(_ nome: String, _ tamanho: CGFloat, _ acao: CartaoTVAcao, _ rotulo: String) -> some View {
        Button(intent: CartaoTVBotao(acao)) {
            Image(systemName: nome)
                .font(.system(size: tamanho, weight: .semibold))
                .foregroundStyle(CartaoTVCor.gelo)
                .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                .frame(width: 48, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(rotulo)
    }

    private var fundo: some View {
        ZStack {
            CartaoTVCor.breu
            if let cena = a.cena.flatMap({ UIImage(data: $0) }) {
                Color.clear.overlay {
                    Image(uiImage: cena)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .saturation(1.15)
                }
                .clipped()
            } else {
                LinearGradient(colors: [Color(red: 110 / 255, green: 9 / 255, blue: 18 / 255), CartaoTVCor.breu],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
            }
            // Grão de filme: tira a cara de imagem borrada da cena pequena.
            Image("cartao-grao")
                .resizable(resizingMode: .tile)
                .blendMode(.overlay)
                .opacity(0.22)
            LinearGradient(stops: [.init(color: .black.opacity(0.84), location: 0),
                                   .init(color: .black.opacity(0.48), location: 0.46),
                                   .init(color: .black.opacity(0.1), location: 0.8)],
                           startPoint: .leading, endPoint: .trailing)
            LinearGradient(stops: [.init(color: .black.opacity(0.88), location: 0.04),
                                   .init(color: .black.opacity(0.22), location: 0.52),
                                   .init(color: .clear, location: 1)],
                           startPoint: .bottom, endPoint: .top)
        }
    }
}

/// O logotipo do filme; sem ele, o nome escrito.
struct CartaoTVNome: View {
    let a: CartaoTVAtributos

    var body: some View {
        if let logo = CartaoTVLogo.imagem(a.logo, largura: a.logoLargura, altura: a.logoAltura) {
            Image(uiImage: logo)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
                .accessibilityLabel(a.titulo)
        } else {
            Text(a.titulo)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(CartaoTVCor.gelo)
                .lineLimit(2)
                .minimumScaleFactor(0.75)
                .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
        }
    }
}

/// Linha na borda de baixo. Tocando, quem anda com ela é o sistema (o app está dormindo).
struct CartaoTVProgresso: View {
    let e: CartaoTVAtributos.ContentState
    let fase: CartaoTVAtributos.ContentState.Fase

    var body: some View {
        if fase == .tocando && e.duracao > 0 {
            ProgressView(timerInterval: e.inicio...e.fim, countsDown: false) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .progressViewStyle(.linear)
            .tint(CartaoTVCor.vermelho)
            .scaleEffect(y: 2)
        } else {
            GeometryReader { g in
                let f = fase == .terminou ? 1 : (e.duracao > 0 ? min(1, max(0, e.posicao / e.duracao)) : 0)
                Rectangle().fill(.white.opacity(0.2))
                Rectangle().fill(CartaoTVCor.vermelho).frame(width: g.size.width * f)
            }
        }
    }
}

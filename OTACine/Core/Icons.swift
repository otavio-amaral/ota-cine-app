import SwiftUI

// MARK: - Ícones do web (viewBox 24×24, traço 2, pontas e junções redondas)
//
// Uso: `OTAIcon(.play, size: 20)` herda a cor de `.foregroundStyle(...)`.
// `strokeWidth` está em unidades do viewBox (2 = padrão do web) e escala com o tamanho,
// exatamente como `stroke-width` num SVG de 24×24 desenhado em `size` pontos.

enum OTAGlyph: String, CaseIterable, Sendable {
    // home.md §1.7 / telas.md §0.5
    case play          // preenchido (i-fill)
    case plus
    case check
    case chev          // chevron para a direita
    case back          // chevron para a esquerda
    case info
    case restart       // "Do começo"
    case search
    case shuffle
    case cast
    case home          // aba Início (casa)
    case bookmark      // aba Minha lista
    case tracks        // balão de áudio/legendas
    // player.md
    case close         // X do player
    case fullscreen    // quatro cantos
    case back10        // voltar 10 s (com "10")
    case fwd10         // avançar 10 s (com "10")
    case pause         // duas barras (player, traço 2,6)
    case skipLeft      // chevron duplo do toque duplo (esquerda)
    case skipRight     // chevron duplo do toque duplo (direita)
    case volume        // só web (escondido no toque)
    case pip           // Imagem em imagem (player.md P6)
    // barra de transmissão (telas.md §0.5)
    case castBack10
    case castFwd10
    case castPause
    case castPlay      // preenchido
    // botão "Visto" da página do filme (telas.md T1.3)
    case eye           // i-eye: olho com a pupila (não visto)
    case eyeOn         // i-eyeon: olho com o tique no lugar da pupila (visto)
    // Sessão a dois (recursos.md §2.5): "Assistir com…"
    case people        // duas pessoas
    // Barra de abas do layout novo
    case tv            // aba Canal
    case peopleTab     // aba Comunidade
}

/// Uma parte de um ícone.
enum OTAIconPart: Sendable {
    case stroke(String)
    case fill(String)
    case circle(cx: CGFloat, cy: CGFloat, r: CGFloat)
    /// Texto preenchido (o "10" dos botões de pular): âncora no meio, `y` é a linha de base.
    case text(String, x: CGFloat, y: CGFloat, size: CGFloat)
}

extension OTAGlyph {
    /// Espessura padrão do traço em unidades do viewBox.
    var defaultStroke: CGFloat {
        switch self {
        case .pause: return 2.6
        default: return 2
        }
    }

    var parts: [OTAIconPart] {
        switch self {
        case .play:
            return [.fill("M8 5.5v13a1 1 0 0 0 1.5.86l10.6-6.5a1 1 0 0 0 0-1.72L9.5 4.64A1 1 0 0 0 8 5.5z")]
        case .plus:
            return [.stroke("M12 5v14M5 12h14")]
        case .check:
            return [.stroke("M5 12.5l4.5 4.5L19 7.5")]
        case .chev:
            return [.stroke("M9 5l7 7-7 7")]
        case .back:
            return [.stroke("M15 5l-7 7 7 7")]
        case .info:
            return [.circle(cx: 12, cy: 12, r: 8.5), .stroke("M12 11v5.5M12 7.6v.1")]
        case .restart:
            return [.stroke("M3.5 12a8.5 8.5 0 1 0 2.8-6.3L3.5 8.2M3.5 3.5v4.7h4.7")]
        case .search:
            return [.circle(cx: 11, cy: 11, r: 6.5), .stroke("m20 20-4.2-4.2")]
        case .shuffle:
            return [.stroke("M3 7h3.5c5 0 6 10 11 10H21M3 17h3.5c2 0 3.2-1.6 4.2-3.5M13.3 10.5C14.3 8.6 15.5 7 17.5 7H21M18 4l3 3-3 3M18 14l3 3-3 3")]
        case .cast:
            return [.stroke("M2 16.5a5.5 5.5 0 0 1 5.5 5.5M2 12.5a9.5 9.5 0 0 1 9.5 9.5M2 20.5a1.5 1.5 0 0 1 1.5 1.5M4 8V5.5A1.5 1.5 0 0 1 5.5 4h13A1.5 1.5 0 0 1 20 5.5v13a1.5 1.5 0 0 1-1.5 1.5H15")]
        case .home:
            return [.stroke("M4 10.4 12 4l8 6.4V19a1.5 1.5 0 0 1-1.5 1.5H15v-6H9v6H5.5A1.5 1.5 0 0 1 4 19z")]
        case .bookmark:
            return [.stroke("M6.5 3.5h11a1 1 0 0 1 1 1v16l-6.5-4.2-6.5 4.2v-16a1 1 0 0 1 1-1z")]
        case .tracks:
            return [.stroke("M4 5h16a1 1 0 0 1 1 1v10a1 1 0 0 1-1 1h-9l-4 3v-3H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z"),
                    .stroke("M7 10h4M13 10h4M7 13.5h7")]
        case .close:
            return [.stroke("M6 6l12 12M18 6 6 18")]
        case .fullscreen:
            return [.stroke("M4 9V4h5M20 9V4h-5M4 15v5h5M20 15v5h-5")]
        case .back10:
            return [.stroke("M3.5 12a8.5 8.5 0 1 0 2.8-6.3L3.5 8.2M3.5 3.5v4.7h4.7"),
                    .text("10", x: 12.4, y: 15.2, size: 6.4)]
        case .fwd10:
            return [.stroke("M20.5 12a8.5 8.5 0 1 1-2.8-6.3l2.8 2.5M20.5 3.5v4.7h-4.7"),
                    .text("10", x: 11.6, y: 15.2, size: 6.4)]
        case .pause:
            return [.stroke("M8.5 5v14M15.5 5v14")]
        case .skipLeft:
            return [.stroke("M11 6 5 12l6 6M19 6l-6 6 6 6")]
        case .skipRight:
            return [.stroke("m13 6 6 6-6 6M5 6l6 6-6 6")]
        case .volume:
            return [.stroke("M4 9v6h4l5 4V5L8 9zM16.5 8.5a5 5 0 0 1 0 7M19 6a8.5 8.5 0 0 1 0 12")]
        case .pip:
            // rect 3,5 18×14 rx 2 + rect 12,11.5 6×4,5 rx 1
            return [.stroke("M5 5h14a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2z"),
                    .stroke("M13 11.5h4a1 1 0 0 1 1 1v2.5a1 1 0 0 1-1 1h-4a1 1 0 0 1-1-1v-2.5a1 1 0 0 1 1-1z")]
        case .castBack10:
            return [.stroke("M3 12a9 9 0 1 0 3-6.7L3 8M3 3v5h5"),
                    .text("10", x: 12, y: 15.5, size: 6.4)]
        case .castFwd10:
            return [.stroke("M21 12a9 9 0 1 1-3-6.7L21 8M21 3v5h-5"),
                    .text("10", x: 12, y: 15.5, size: 6.4)]
        case .castPause:
            return [.stroke("M8 5v14M16 5v14")]
        case .castPlay:
            return [.fill("M7 4.5v15l12-7.5z")]
        case .eye:
            return [.stroke("M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z"),
                    .circle(cx: 12, cy: 12, r: 3)]
        case .eyeOn:
            return [.stroke("M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12z"),
                    .stroke("M8.6 12.2l2.3 2.3 4.5-4.6")]
        case .tv:
            // rect 3,7.5 18×12.5 rx 2.5 + antenas
            return [.stroke("M5.5 7.5h13a2.5 2.5 0 0 1 2.5 2.5v7.5a2.5 2.5 0 0 1-2.5 2.5h-13a2.5 2.5 0 0 1-2.5-2.5v-7.5a2.5 2.5 0 0 1 2.5-2.5z"),
                    .stroke("m8 3 4 4.5L16 3")]
        case .peopleTab:
            return [.circle(cx: 9, cy: 8, r: 3.2),
                    .stroke("M3 19.5c.6-3.3 3-5.2 6-5.2s5.4 1.9 6 5.2"),
                    .stroke("M15.5 5.2a3 3 0 0 1 0 5.6M17.5 14.6c1.8.6 3 2.2 3.4 4.9")]
        case .people:
            return [.circle(cx: 9, cy: 7.5, r: 3.5),
                    .stroke("M2.5 19.5v-.8A4.7 4.7 0 0 1 7.2 14h3.6a4.7 4.7 0 0 1 4.7 4.7v.8"),
                    .stroke("M15.5 4.3a3.5 3.5 0 0 1 0 6.4"),
                    .stroke("M18 14.3a4.7 4.7 0 0 1 3.5 4.5v.7")]
        }
    }
}

/// Ícone do web desenhado em vetor. A cor vem de `.foregroundStyle`.
struct OTAIcon: View {
    let glyph: OTAGlyph
    let size: CGFloat
    let strokeWidth: CGFloat?

    /// - Parameters:
    ///   - size: lado do quadrado em pontos (o viewBox 24×24 é escalado para ele).
    ///   - strokeWidth: espessura em unidades do viewBox (nil = padrão do ícone, 2).
    init(_ glyph: OTAGlyph, size: CGFloat = 24, strokeWidth: CGFloat? = nil) {
        self.glyph = glyph
        self.size = size
        self.strokeWidth = strokeWidth
    }

    private static let viewBox = CGRect(x: 0, y: 0, width: 24, height: 24)

    var body: some View {
        let scale = size / 24
        let lineWidth = (strokeWidth ?? glyph.defaultStroke) * scale
        let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
        let parts = glyph.parts
        ZStack(alignment: .topLeading) {
            ForEach(0..<parts.count, id: \.self) { i in
                partView(parts[i], scale: scale, style: style)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func partView(_ part: OTAIconPart, scale: CGFloat, style: StrokeStyle) -> some View {
        switch part {
        case .stroke(let d):
            SVGShape(path: d, viewBox: Self.viewBox)
                .stroke(style: style)
                .frame(width: size, height: size)
        case .fill(let d):
            SVGShape(path: d, viewBox: Self.viewBox)
                .fill()
                .frame(width: size, height: size)
        case .circle(let cx, let cy, let r):
            SVGCircleShape(cx: cx, cy: cy, r: r, viewBox: Self.viewBox)
                .stroke(style: style)
                .frame(width: size, height: size)
        case .text(let string, let x, let y, let fontSize):
            Text(string)
                .font(.system(size: fontSize * scale, weight: .bold))
                .fixedSize()
                // y do SVG é a linha de base; o centro dos algarismos fica ~0,35 em acima
                .position(x: x * scale, y: (y - fontSize * 0.35) * scale)
                .frame(width: size, height: size)
        }
    }
}

// MARK: - Logo OTA (vetor da marca, viewBox 30 170 740 460)

enum OTALogoPaths {
    static let viewBox = CGRect(x: 30, y: 170, width: 740, height: 460)
    /// Proporção largura/altura (740/460 ≈ 1,6087).
    static let aspect: CGFloat = 740.0 / 460.0
    /// O (evenodd)
    static let o = "M80 330C150 312 250 300 300 305C345 310 365 350 362 410C358 500 300 610 205 618C120 622 60 520 42 420C35 370 45 340 80 330ZM172 445C190 435 225 428 233 440C240 455 222 492 205 495C185 498 165 475 168 455Z"
    /// T
    static let t = "M360 178H540Q585 178 585 222V262Q585 305 545 308H522V430C522 480 490 497 448 497C405 497 375 478 375 430V308H358Q315 305 315 262V222Q315 178 360 178Z"
    /// A (evenodd)
    static let a = "M600 318C612 307 640 305 660 315C678 324 685 340 690 355L757 568C767 603 742 621 714 619C692 617 678 605 670 592L652 582C642 574 612 574 600 582L588 597C575 615 555 621 535 619C505 614 488 592 497 567L570 345C577 333 588 325 600 318ZM612 428C622 418 640 420 645 432L653 465C655 474 645 478 630 477L605 476C596 475 594 468 597 460Z"
}

/// A marca OTA. O tamanho é dado pela altura (como `height: 1em` no web):
/// topo 30, rodapé 26, cortina do player 64, login 110.
struct OTALogo: View {
    let color: Color
    let height: CGFloat

    init(color: Color = .vermelho, height: CGFloat) {
        self.color = color
        self.height = height
    }

    var body: some View {
        ZStack {
            SVGShape(path: OTALogoPaths.o, viewBox: OTALogoPaths.viewBox)
                .fill(color, style: FillStyle(eoFill: true))
            SVGShape(path: OTALogoPaths.t, viewBox: OTALogoPaths.viewBox)
                .fill(color)
            SVGShape(path: OTALogoPaths.a, viewBox: OTALogoPaths.viewBox)
                .fill(color, style: FillStyle(eoFill: true))
        }
        .frame(width: height * OTALogoPaths.aspect, height: height)
        .accessibilityHidden(true)
    }
}

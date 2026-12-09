import SwiftUI
import UIKit

// Peças compartilhadas pelo Login e pelos estados (esqueleto, cartões de aviso, toast).
// Dono: agente do login/estados. Tudo com o prefixo `States` para não colidir com
// os tipos dos outros agentes.

// MARK: - line-height do CSS para a fonte do sistema

enum StatesType {
    /// Espaço que falta entre linhas (lineSpacing) e meia-entrelinha (acima da primeira e
    /// abaixo da última linha) para imitar `line-height: <multiple>` do CSS com a SF.
    static func leading(size: CGFloat, weight: UIFont.Weight, lineHeight multiple: CGFloat) -> (spacing: CGFloat, half: CGFloat) {
        let natural = UIFont.systemFont(ofSize: size, weight: weight).lineHeight
        let gap = max(0, multiple * size - natural)
        return (gap, gap / 2)
    }

    /// Largura de um espaço na fonte do sistema (para montar parágrafos palavra a palavra).
    static func spaceWidth(size: CGFloat, weight: UIFont.Weight) -> CGFloat {
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        return (" " as NSString).size(withAttributes: [NSAttributedString.Key.font: font]).width
    }
}

extension View {
    /// `line-height` do CSS (texto na fonte do sistema): espaço entre linhas + meia-entrelinha
    /// em cima e embaixo, como a caixa de linha do navegador.
    func statesLineHeight(_ multiple: CGFloat, size: CGFloat, weight: UIFont.Weight = .regular) -> some View {
        let l = StatesType.leading(size: size, weight: weight, lineHeight: multiple)
        return self
            .lineSpacing(l.spacing)
            .padding(.vertical, l.half)
    }
}

// MARK: - Animação "float" dos ícones 3D

/// `@keyframes float { 50% { transform: translateY(-14px) rotate(4deg) } }` com
/// `ease-in-out infinite`: sobe e gira em metade do ciclo, volta na outra metade.
struct StatesFloat: ViewModifier {
    let duration: Double
    @State private var up = false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

    init(duration: Double) {
        self.duration = duration
    }

    /// No modo demo (capturas) fica parado em repouso, como as capturas do web com
    /// prefers-reduced-motion.
    private var reduceMotion: Bool { systemReduceMotion || DemoMode.isActive }

    func body(content: Content) -> some View {
        content
            .rotationEffect(.degrees(up ? 4 : 0))
            .offset(y: up ? -14 : 0)
            .animation(reduceMotion
                       ? nil
                       : Animation.timingCurve(0.42, 0, 0.58, 1, duration: duration / 2)
                           .repeatForever(autoreverses: true),
                       value: up)
            .onAppear {
                if !reduceMotion { up = true }
            }
    }
}

/// Ícone 3D (`.ico3d`): imagem quadrada, `drop-shadow(0 10px 18px rgba(0,0,0,.35))` e "float".
/// Decorativo (alt="" no web), escondido do VoiceOver.
struct States3DIcon: View {
    let name: String
    let size: CGFloat
    let floatDuration: Double

    init(_ name: String, size: CGFloat, floatDuration: Double) {
        self.name = name
        self.size = size
        self.floatDuration = floatDuration
    }

    var body: some View {
        Image(name)
            .resizable()
            .interpolation(.high)
            .scaledToFit()
            .frame(width: size, height: size)
            .shadow(color: Color.black.opacity(0.35), radius: 9, x: 0, y: 10)
            .modifier(StatesFloat(duration: floatDuration))
            .accessibilityHidden(true)
    }
}

// MARK: - Tipo gigante empilhado (bigType do web)

enum StatesBigTypeStyle {
    /// `.big--login`: font-size = min(84vw / (cols × .5), 74px)
    case login
    /// `.big--empty`: no CSS seria min(78vw / (cols × .5), 118px), mas `.empty p` ganha: 17 px.
    case empty
}

/// "EU / PROJETO, / VOCÊ / ASSISTE": Anton em caixa alta, line-height .9, letter-spacing
/// −.005em, a última linha "quente" (no board: #0E0B0C). Cada linha é recortada e sobe de
/// translateY(108%) até 0 em .8s --ease, com atraso i × 85ms + 60ms.
struct StatesBigType: View {
    let text: String
    let maxChars: Int
    let style: StatesBigTypeStyle
    let hotColor: Color
    /// false enquanto a tela está escondida (abas vivas): a animação espera ficar visível.
    let active: Bool

    @Environment(\.metrics) private var metrics

    init(_ text: String, max maxChars: Int, style: StatesBigTypeStyle,
         hotColor: Color = Color.breu, active: Bool = true) {
        self.text = text
        self.maxChars = maxChars
        self.style = style
        self.hotColor = hotColor
        self.active = active
    }

    var body: some View {
        let lines = Self.lines(text, max: maxChars)
        let cols = Swift.max(4, lines.map { $0.count }.max() ?? 0)
        let size = fontSize(cols: cols)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { item in
                StatesBigLine(text: item.element,
                              index: item.offset,
                              fontSize: size,
                              color: (item.offset == lines.count - 1 && lines.count > 1) ? hotColor : Color.gelo,
                              accented: item.offset > 0 && Self.hasAccentedCapital(item.element),
                              active: active)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(text)
    }

    private func fontSize(cols: Int) -> CGFloat {
        let c = CGFloat(cols) * 0.5
        switch style {
        case .login: return Swift.min(metrics.width * 0.84 / c, 74)
        // No web ao vivo o `<p class="big big--empty">` perde o font-size para a regra
        // `.empty p { font-size: 1.0625rem }` (vem depois e é mais específica que `.big`),
        // então o título do cartão sai com 17 px (line-height .9 continua). Igual aqui.
        case .empty: return 17
        }
    }

    /// O algoritmo do web: caixa alta, espaços colapsados, " - " / " – " / " — " forçam quebra,
    /// e as palavras são empacotadas com no máximo `max` caracteres por linha.
    static func lines(_ text: String, max: Int) -> [String] {
        let upper = text.uppercased(with: Locale(identifier: "pt_BR"))
        let body = upper.split(whereSeparator: { $0.isWhitespace }).map(String.init).joined(separator: " ")
        var parts: [String] = [body]
        for separator in [" - ", " – ", " — "] {
            parts = parts.flatMap { $0.components(separatedBy: separator) }
        }
        var result: [String] = []
        for part in parts {
            var current = ""
            for word in part.split(separator: " ").map(String.init) {
                if current.isEmpty {
                    current = word
                } else if (current + " " + word).count <= max {
                    current += " " + word
                } else {
                    result.append(current)
                    current = word
                }
            }
            if !current.isEmpty { result.append(current) }
        }
        return result
    }

    /// Linhas depois da primeira com maiúscula acentuada ganham mais espaço em cima.
    static func hasAccentedCapital(_ line: String) -> Bool {
        line.contains { "ÁÀÂÃÉÊÍÓÔÕÚ".contains($0) }
    }
}

/// Uma linha do tipo gigante. Caixa de linha = .9em; a janela de recorte começa .14em acima
/// (.24em nas linhas acentuadas) e a margem negativa (−.14em / −.12em) devolve esse espaço.
private struct StatesBigLine: View {
    let text: String
    let index: Int
    let fontSize: CGFloat
    let color: Color
    let accented: Bool
    let active: Bool

    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(text: String, index: Int, fontSize: CGFloat, color: Color, accented: Bool, active: Bool) {
        self.text = text
        self.index = index
        self.fontSize = fontSize
        self.color = color
        self.accented = accented
        self.active = active
    }

    var body: some View {
        let box = fontSize * 0.9
        let padTop = fontSize * (accented ? 0.24 : 0.14)
        let marginTop = -fontSize * (accented ? 0.12 : 0.14)
        Text(text)
            .font(.anton(fontSize))
            .tracking(-0.005 * fontSize)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
            // A altura natural da Anton (ascender + descender, sem lineGap) centralizada na
            // caixa de .9em: o mesmo que a meia-entrelinha negativa do CSS.
            .frame(height: box)
            .offset(y: shown ? 0 : box * 1.08)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, padTop)
            .clipped()
            .padding(.top, marginTop)
            .onAppear {
                if active { start() }
            }
            .onChange(of: active) { _, isActive in
                if isActive && !shown { start() }
            }
    }

    private func start() {
        guard !shown else { return }
        if reduceMotion {
            shown = true
        } else {
            withAnimation(Animation.otaEase(0.8).delay(0.06 + 0.085 * Double(index))) {
                shown = true
            }
        }
    }
}

// MARK: - Página dos estados (sem fade, sem rodapé)

/// Coloca o conteúdo do estado no topo da tela (sob a barra de status, como o `<main>` do web)
/// e reserva 74 + safe-bottom no fim. Se couber, fica parado; se não couber, rola.
/// Dentro de um OTAScrollView (altura livre) usa direto a versão parada.
struct StatesPage<Content: View>: View {
    @Environment(\.metrics) private var metrics
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        ViewThatFits(in: .vertical) {
            column
            ScrollView(.vertical, showsIndicators: true) {
                column
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(.container, edges: .vertical)
    }

    private var column: some View {
        content
            .padding(.bottom, metrics.contentBottomPadding)
            .frame(maxWidth: .infinity, alignment: .top)
    }
}

// MARK: - Cartão vermelho dos avisos (.empty.board)

/// `.empty.board`: margem 110 / 20 / 40, padding 32, raio 32, pilha com gap 22 alinhada à
/// esquerda e recortada. Ícone 3D 110 (float 5s), tipo gigante (max 10), parágrafo 17/500
/// e botão escuro.
struct StatesBoardCard<Paragraph: View>: View {
    let icon: String
    let title: String
    /// nil = sem botão (biblioteca vazia vista pela convidada).
    let buttonTitle: String?
    let action: () -> Void
    private let paragraph: Paragraph

    @EnvironmentObject private var router: Router
    @Environment(\.pageTab) private var pageTab

    init(icon: String, title: String, buttonTitle: String?, action: @escaping () -> Void,
         @ViewBuilder paragraph: () -> Paragraph) {
        self.icon = icon
        self.title = title
        self.buttonTitle = buttonTitle
        self.action = action
        self.paragraph = paragraph()
    }

    var body: some View {
        StatesPage {
            VStack(alignment: .leading, spacing: 22) {
                States3DIcon(icon, size: 110, floatDuration: 5)
                StatesBigType(title, max: 10, style: .empty, hotColor: Color.breu,
                              active: router.tab == pageTab)
                paragraph
                    .foregroundStyle(Color.gelo)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let buttonTitle {
                    OTAButton(buttonTitle, kind: .dark, action: action)
                }
            }
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BoardBackground())
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .circular))
            .padding(.top, 110)
            .padding(.horizontal, OTALayout.gutter)
            .padding(.bottom, 40)
        }
    }
}

// MARK: - Largura máxima "encolhe para caber" (como width:auto + max-width do CSS)

/// Propõe no máximo `maxWidth` ao filho. Se o texto cabe numa linha, fica do tamanho dele;
/// se quebra, a caixa fica com a largura máxima inteira (como o shrink-to-fit do navegador),
/// e o texto alinhado à esquerda.
struct StatesMaxWidthLayout: Layout {
    var maxWidth: CGFloat

    init(maxWidth: CGFloat) {
        self.maxWidth = maxWidth
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let first = subviews.first else { return .zero }
        let limit = Swift.max(0, Swift.min(proposal.width ?? maxWidth, maxWidth))
        let ideal = first.sizeThatFits(.unspecified)
        if ideal.width <= limit { return ideal }
        let wrapped = first.sizeThatFits(ProposedViewSize(width: limit, height: nil))
        return CGSize(width: limit, height: wrapped.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let first = subviews.first else { return }
        first.place(at: bounds.origin, anchor: .topLeading,
                    proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}

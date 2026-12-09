import SwiftUI
import UIKit

// MARK: - Cores (tokens do :root do web, com os mesmos nomes)
//
// Declaradas em `ShapeStyle where Self == Color`, então funcionam tanto como
// `Color.gelo` quanto como `.foregroundStyle(.gelo)` / `.fill(.vermelho)`.
// `--fill` e `--fill-2` viraram `otaFill` / `otaFill2` porque `.fill` já é um
// estilo do SwiftUI no iOS 17 (FillShapeStyle) e daria conflito.

extension Color {
    /// Cor sRGB a partir de um hex 0xRRGGBB.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }

    /// Igual ao CSS rgba(r, g, b, a) com r/g/b de 0 a 255.
    init(rgba r: Double, _ g: Double, _ b: Double, _ a: Double = 1) {
        self.init(.sRGB, red: r / 255, green: g / 255, blue: b / 255, opacity: a)
    }
}

extension ShapeStyle where Self == Color {
    /// --vermelho #E0121C (marca, avatar, aba ativa, progresso, favorito)
    static var vermelho: Color { Color(hex: 0xE0121C) }
    /// --vermelho-2 #C80E17 (anel do board)
    static var vermelho2: Color { Color(hex: 0xC80E17) }
    /// --vermelho-3 #B00B13 (anel mais interno do board)
    static var vermelho3: Color { Color(hex: 0xB00B13) }
    /// literal #D3101A (terceiro anel do board)
    static var vermelhoAnel: Color { Color(hex: 0xD3101A) }
    /// --vinho #6E0912
    static var vinho: Color { Color(hex: 0x6E0912) }
    /// --laranja #FF6A13
    static var laranja: Color { Color(hex: 0xFF6A13) }
    /// --gelo #EEF0F8 (texto principal, botão branco)
    static var gelo: Color { Color(hex: 0xEEF0F8) }
    /// --breu #0E0B0C (fundo do app)
    static var breu: Color { Color(hex: 0x0E0B0C) }
    /// --breu-2 #191315 (placeholder de imagem, base do shimmer)
    static var breu2: Color { Color(hex: 0x191315) }
    /// --breu-3 #261D20 (placeholder de cartaz, brilho do shimmer)
    static var breu3: Color { Color(hex: 0x261D20) }
    /// --cinza #A99EA1 (texto secundário)
    static var cinza: Color { Color(hex: 0xA99EA1) }
    /// --linha rgba(238,240,248,.12)
    static var linha: Color { Color(rgba: 238, 240, 248, 0.12) }
    /// --fill rgba(238,240,248,.14)
    static var otaFill: Color { Color(rgba: 238, 240, 248, 0.14) }
    /// --fill-2 rgba(238,240,248,.22)
    static var otaFill2: Color { Color(rgba: 238, 240, 248, 0.22) }
    /// texto secundário 82% (meta do destaque, linha "Faltam")
    static var gelo82: Color { Color(rgba: 238, 240, 248, 0.82) }
    /// fundo dos painéis (menu do avatar, menu de faixas): rgba(30,23,25,.92)
    static var painel: Color { Color(rgba: 30, 23, 25, 0.92) }
}

// MARK: - Layout (valores do web resolvidos para o iPhone)

enum OTALayout {
    /// --gutter: margem lateral das telas
    static let gutter: CGFloat = 20
    /// --gap: espaço entre cartões numa fileira
    static let gap: CGFloat = 10
    /// --r: raio padrão de cartões e botões
    static let radius: CGFloat = 12
    /// --tabbar: reserva para a barra de abas
    static let tabbar: CGFloat = 74

    /// --pw: largura do cartaz = 30% da tela, entre 112 e 170 (117 num iPhone de 390).
    static func posterWidth(screenWidth: CGFloat) -> CGFloat {
        min(170, max(112, screenWidth * 0.30))
    }

    /// --ww: largura do cartão largo = min(78% da tela, 360) (304,2 num iPhone de 390).
    static func wideWidth(screenWidth: CGFloat) -> CGFloat {
        min(screenWidth * 0.78, 360)
    }
}

/// Tamanho da tela e áreas seguras, publicados pelo RootView no ambiente (`\.metrics`).
/// Como todas as telas ignoram a área segura (igual ao web com status bar translúcida),
/// use estes valores para os paddings `calc(… + safe-top)`.
struct ScreenMetrics: Equatable {
    var size: CGSize
    var safe: EdgeInsets
    /// Altura da mini barra da transmissão do Chromecast (0 = escondida). Com ela à vista o fim
    /// das páginas sobe acima dela (barra de abas + mini barra + 16 + safe-bottom).
    var castBar: CGFloat = 0

    var width: CGFloat { size.width }
    var height: CGFloat { size.height }
    var safeTop: CGFloat { safe.top }
    var safeBottom: CGFloat { safe.bottom }

    /// Largura do cartaz nas fileiras (2:3).
    var posterWidth: CGFloat { OTALayout.posterWidth(screenWidth: width) }
    /// Largura dos cartões largos (16:9): Continue assistindo, Coleções.
    var wideWidth: CGFloat { OTALayout.wideWidth(screenWidth: width) }
    /// Altura do carrossel da Início: min(80% da altura da tela, 148% da largura).
    var heroHeight: CGFloat { min(height * 0.8, width * 1.48) }
    /// Padding inferior do conteúdo rolável: 74 + safe-bottom (fica acima da barra de abas).
    var contentBottomPadding: CGFloat { OTALayout.tabbar + safeBottom + (castBar > 0 ? castBar + 16 : 0) }
    /// Distância da barra de abas até a borda de baixo: max(14, safe-bottom).
    var tabBarBottom: CGFloat { max(14, safeBottom) }
    /// Topo das páginas com cabeçalho (Buscar, Minha lista, grades): 80 + safe-top.
    var pageTopPadding: CGFloat { 80 + safeTop }

    /// Valor de reserva (iPhone 390×844 com Dynamic Island) para prévias.
    static let fallback = ScreenMetrics(size: CGSize(width: 390, height: 844),
                                        safe: EdgeInsets(top: 59, leading: 0, bottom: 34, trailing: 0))
}

private struct ScreenMetricsKey: EnvironmentKey {
    static let defaultValue: ScreenMetrics = .fallback
}

extension EnvironmentValues {
    /// Tamanho da tela e áreas seguras (ver ScreenMetrics).
    var metrics: ScreenMetrics {
        get { self[ScreenMetricsKey.self] }
        set { self[ScreenMetricsKey.self] = newValue }
    }
}

// MARK: - Movimento

extension Animation {
    /// --ease: cubic-bezier(.2,.8,.2,1)
    static func otaEase(_ duration: Double) -> Animation {
        .timingCurve(0.2, 0.8, 0.2, 1, duration: duration)
    }

    /// --spring: cubic-bezier(.34,1.56,.64,1) (passa do ponto e volta)
    static func otaSpring(_ duration: Double) -> Animation {
        .timingCurve(0.34, 1.56, 0.64, 1, duration: duration)
    }

    /// palavra-chave `ease` do CSS: cubic-bezier(.25,.1,.25,1) (fade de cartaz, upnext, coleção)
    static func cssEase(_ duration: Double) -> Animation {
        .timingCurve(0.25, 0.1, 0.25, 1, duration: duration)
    }
}

// MARK: - Fontes

extension Font {
    /// Anton Regular (o único peso). Tamanho fixo, como no web (não cresce com o Dynamic Type).
    static func anton(_ size: CGFloat) -> Font {
        .custom("Anton-Regular", fixedSize: size)
    }

    /// Fonte do sistema (SF Pro Text/Display escolhe o tamanho óptico sozinho).
    /// Pesos do web: 400 .regular, 500 .medium, 600 .semibold, 700 .bold, 800 .heavy.
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    /// No lugar do DM Mono (não vem no app): monoespaçada do sistema.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
}

extension View {
    /// Aproxima `line-height` do CSS: acrescenta o espaço entre linhas que falta
    /// em relação à altura natural da SF (~1,19 × tamanho).
    func lineHeight(_ multiple: CGFloat, fontSize: CGFloat) -> some View {
        lineSpacing(max(0, (multiple - 1.19) * fontSize))
    }

    /// `.mono` do web: 13pt, letter-spacing .02em, números tabulares.
    func monoStyle(_ size: CGFloat = 13, weight: Font.Weight = .regular) -> some View {
        font(.mono(size, weight)).tracking(size * 0.02).monospacedDigit()
    }
}

// MARK: - Gradiente linear com ângulo do CSS

/// Pontos inicial/final (UnitPoint) equivalentes a `linear-gradient(<angle>deg, …)` do CSS
/// numa caixa de tamanho `size` (0deg aponta para cima, 90deg para a direita).
func cssGradientPoints(angle degrees: Double, size: CGSize) -> (start: UnitPoint, end: UnitPoint) {
    let w = max(size.width, 1), h = max(size.height, 1)
    let rad = degrees * .pi / 180
    let dx = sin(rad), dy = -cos(rad)
    let half = (abs(Double(w) * sin(rad)) + abs(Double(h) * cos(rad))) / 2
    let sx = 0.5 - dx * half / Double(w), sy = 0.5 - dy * half / Double(h)
    let ex = 0.5 + dx * half / Double(w), ey = 0.5 + dy * half / Double(h)
    return (UnitPoint(x: sx, y: sy), UnitPoint(x: ex, y: ey))
}

/// `linear-gradient(<angle>deg, stops…)` exato para qualquer tamanho.
struct CSSLinearGradient: View {
    let angle: Double
    let stops: [Gradient.Stop]

    init(angle: Double, stops: [Gradient.Stop]) {
        self.angle = angle
        self.stops = stops
    }

    var body: some View {
        GeometryReader { g in
            let p = cssGradientPoints(angle: angle, size: g.size)
            LinearGradient(stops: stops, startPoint: p.start, endPoint: p.end)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Desfoque do fundo (backdrop-filter do CSS)

/// `backdrop-filter: blur(r) saturate(s)` sem a camada cinza dos materiais do sistema.
/// Os materiais do SwiftUI (`.ultraThinMaterial`) somam uma tinta própria e tiram a cor do que
/// está atrás; aqui fica só o desfoque (e a saturação), e a tinta do CSS vai por cima.
/// Recorte com `.clipShape(...)`.
struct BackdropBlur: UIViewRepresentable {
    var radius: CGFloat
    var saturation: CGFloat = 1

    func makeUIView(context: Context) -> TintlessBlurView {
        TintlessBlurView(radius: radius, saturation: saturation)
    }

    func updateUIView(_ view: TintlessBlurView, context: Context) {
        view.radius = radius
        view.saturation = saturation
        view.setNeedsLayout()
    }
}

/// UIVisualEffectView que esconde as camadas de tinta e deixa na camada de fundo só os
/// filtros de desfoque e de saturação, com os valores pedidos.
final class TintlessBlurView: UIVisualEffectView {
    var radius: CGFloat
    var saturation: CGFloat

    init(radius: CGFloat, saturation: CGFloat) {
        self.radius = radius
        self.saturation = saturation
        super.init(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        radius = 18
        saturation = 1
        super.init(coder: coder)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        strip()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        strip()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        strip()
    }

    private func strip() {
        for sub in subviews where sub !== contentView {
            let name = NSStringFromClass(type(of: sub))
            if name.contains("Backdrop") {
                guard let filters = sub.layer.filters, !filters.isEmpty else { continue }
                var kept: [Any] = []
                for case let filter as NSObject in filters {
                    guard filter.responds(to: NSSelectorFromString("name")),
                          let kind = filter.value(forKey: "name") as? String else { continue }
                    if kind == "gaussianBlur" {
                        filter.setValue(radius, forKey: "inputRadius")
                        kept.append(filter)
                    } else if kind == "colorSaturate" {
                        filter.setValue(saturation, forKey: "inputAmount")
                        kept.append(filter)
                    }
                }
                if !kept.isEmpty {
                    sub.layer.filters = kept
                }
                sub.backgroundColor = .clear
            } else {
                // _UIVisualEffectSubview: as tintas cinza do material
                sub.isHidden = true
            }
        }
    }
}

// MARK: - Vidro (.glass do web, home.md §1.5)

/// Sombra externa de uma forma, recortada por dentro (como o box-shadow do CSS).
struct OuterShadow<S: Shape>: View {
    let shape: S
    var color: Color = Color.black.opacity(0.35)
    var radius: CGFloat = 15
    var y: CGFloat = 10

    var body: some View {
        let spread = radius * 3 + abs(y)
        shape
            .fill(Color.black)
            .shadow(color: color, radius: radius, x: 0, y: y)
            .mask(
                ZStack {
                    Rectangle().padding(-spread)
                    shape.fill(Color.black).blendMode(.destinationOut)
                }
                .compositingGroup()
            )
            .allowsHitTesting(false)
    }
}

/// Fundo de vidro fosco, na ordem do spec:
/// desfoque sem tinta (blur 18 + saturate 1.7) + tinta + brilho branco (12% → 0 em 60%) + realce de 1pt no topo (branco 32%)
/// + aro interno de 1pt (branco 10%) + sombra 0 10 30 preto 35%.
/// Com "Reduzir transparência", vira só a tinta mais opaca (`reducedTint`).
struct GlassBackground<S: InsettableShape>: View {
    let shape: S
    var tint: Color
    var reducedTint: Color
    var shadow: Bool = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            if shadow {
                OuterShadow(shape: shape, color: Color.black.opacity(0.35), radius: 15, y: 10)
            }
            if reduceTransparency {
                shape.fill(reducedTint)
            } else {
                BackdropBlur(radius: 18, saturation: 1.7).clipShape(shape)
                shape.fill(tint)
            }
            shape.fill(
                LinearGradient(stops: [
                    .init(color: Color.white.opacity(0.12), location: 0),
                    .init(color: Color.white.opacity(0), location: 0.6),
                ], startPoint: .top, endPoint: .bottom)
            )
            // realce interno no topo: a forma menos ela mesma deslocada 1pt para baixo
            shape
                .fill(Color.white.opacity(0.32))
                .overlay(shape.offset(x: 0, y: 1).fill(Color.black).blendMode(.destinationOut))
                .compositingGroup()
            shape.strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

extension View {
    /// `.glass` do web. Tinta padrão = barra de abas rgba(34,27,29,.58) (reduzida: .88).
    func otaGlass<S: InsettableShape>(_ shape: S,
                                       tint: Color = Color(rgba: 34, 27, 29, 0.58),
                                       reducedTint: Color = Color(rgba: 34, 27, 29, 0.88),
                                       shadow: Bool = true) -> some View {
        background(GlassBackground(shape: shape, tint: tint, reducedTint: reducedTint, shadow: shadow))
    }

    /// Painel flutuante (menu do avatar e menu de faixas do player):
    /// rgba(30,23,25,.92) + blur 24 + borda 1pt --linha + raio 16 + sombra 0 22 60 preto 55%.
    func otaPanel(cornerRadius: CGFloat = 16) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .circular)
        return background(
            ZStack {
                OuterShadow(shape: shape, color: Color.black.opacity(0.55), radius: 30, y: 22)
                BackdropBlur(radius: 24, saturation: 1.6).clipShape(shape)
                shape.fill(Color.painel)
                shape.strokeBorder(Color.linha, lineWidth: 1)
            }
            .allowsHitTesting(false)
        )
    }

    /// Sombra dos cartões: 0 6px 16px rgba(0,0,0,.35).
    func cardShadow() -> some View {
        shadow(color: Color.black.opacity(0.35), radius: 8, x: 0, y: 6)
    }

    /// Fade de entrada da página (`.page { animation: page-in .45s var(--ease) }`).
    /// Use na raiz de Home, Detalhe, Grade, Buscar e Minha lista (não em esqueleto,
    /// cartão de erro nem Login, que no web aparecem sem fade).
    func otaPageFadeIn() -> some View {
        modifier(PageFadeIn())
    }
}

private struct PageFadeIn: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown || reduceMotion ? 1 : 0)
            .onAppear {
                guard !shown else { return }
                if reduceMotion {
                    shown = true
                } else {
                    withAnimation(.otaEase(0.45)) { shown = true }
                }
            }
    }
}

// MARK: - Estilos de toque (escala ao pressionar, valores das correções do revisor)

/// Botão que encolhe ao pressionar. `animation == nil` = sem animação (encaixa na hora).
struct OTAPressStyle: ButtonStyle {
    var scale: CGFloat
    var animation: Animation?

    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, scale: scale, animation: animation)
    }

    private struct PressBody: View {
        let configuration: ButtonStyleConfiguration
        let scale: CGFloat
        let animation: Animation?
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .contentShape(Rectangle())
                .scaleEffect(configuration.isPressed ? scale : 1)
                .animation(reduceMotion ? nil : animation, value: configuration.isPressed)
        }
    }
}

extension ButtonStyle where Self == OTAPressStyle {
    /// .poster: .97 em .35s --ease
    static var pressPoster: OTAPressStyle { OTAPressStyle(scale: 0.97, animation: .otaEase(0.35)) }
    /// .upnext__art: .98 em .35s --ease
    static var pressUpNext: OTAPressStyle { OTAPressStyle(scale: 0.98, animation: .otaEase(0.35)) }
    /// .btn: .97 em .2s --ease
    static var pressBtn: OTAPressStyle { OTAPressStyle(scale: 0.97, animation: .otaEase(0.2)) }
    /// .roundbtn: .9 em .25s --spring
    static var pressRound: OTAPressStyle { OTAPressStyle(scale: 0.9, animation: .otaSpring(0.25)) }
    /// .circbtn (barra do topo): .9 em .25s --spring
    static var pressCirc: OTAPressStyle { OTAPressStyle(scale: 0.9, animation: .otaSpring(0.25)) }
    /// .iconbtn: .9 em .25s --spring
    static var pressIcon: OTAPressStyle { OTAPressStyle(scale: 0.9, animation: .otaSpring(0.25)) }
    /// aba da barra de abas: .94 sem animação (encaixa na hora)
    static var pressTab: OTAPressStyle { OTAPressStyle(scale: 0.94, animation: nil) }
    /// .pill (áudio/legendas): .95 em .2s --ease
    static var pressPill: OTAPressStyle { OTAPressStyle(scale: 0.95, animation: .otaEase(0.2)) }
    /// .genretile: .97 em .3s --ease
    static var pressTile: OTAPressStyle { OTAPressStyle(scale: 0.97, animation: .otaEase(0.3)) }
    /// .pbtn (pílulas do player): .88 em .2s --spring
    static var pressPlayerSmall: OTAPressStyle { OTAPressStyle(scale: 0.88, animation: .otaSpring(0.2)) }
    /// .pbig (±10 e play do player): .86 em .2s --spring
    static var pressPlayerBig: OTAPressStyle { OTAPressStyle(scale: 0.86, animation: .otaSpring(0.2)) }
    /// sem escala (links de texto, itens de menu, avatar, coleções)
    static var pressNone: OTAPressStyle { OTAPressStyle(scale: 1, animation: nil) }
}

// MARK: - Classificação indicativa (home.md §1.8)

struct RatingBadge: View {
    let code: String

    /// `code` já normalizado (sem "BR-", em maiúsculas). Use `BaseItem.ratingCode`.
    init(code: String) {
        self.code = code
    }

    private var background: Color {
        switch code {
        case "L": return Color(hex: 0x0C9447)
        case "10": return Color(hex: 0x0F7DC2)
        case "12": return Color(hex: 0xF8C411)
        case "14": return Color(hex: 0xE67824)
        case "16": return Color(hex: 0xDB2827)
        case "18": return Color.black
        default: return Color(hex: 0x5A5A5A)
        }
    }

    var body: some View {
        Text(code)
            .font(.system(size: 12, weight: .heavy))
            .foregroundStyle(code == "12" ? Color(hex: 0x111111) : Color.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 5)
            .frame(minWidth: 22, minHeight: 22, maxHeight: 22)
            .background(RoundedRectangle(cornerRadius: 5, style: .circular).fill(background))
            .overlay {
                if code == "18" {
                    RoundedRectangle(cornerRadius: 5, style: .circular).strokeBorder(Color.white, lineWidth: 1.5)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(OTAFormat.ratingAccessibilityLabel(code))
    }
}

// MARK: - Barra de progresso (home.md §1.9)

/// Trilho 4pt rgba(238,240,248,.32) com preenchimento #E0121C em cápsula.
/// Ocupa a largura que receber; quem usa decide a largura (sobreposta: left/right/bottom 8;
/// em linha: entre 60 e 160). Só mostre quando `pct > 0`.
struct OTAProgressBar: View {
    /// 0…100
    let pct: Double
    var height: CGFloat = 4

    init(pct: Double, height: CGFloat = 4) {
        self.pct = pct
        self.height = height
    }

    var body: some View {
        GeometryReader { g in
            let fraction = CGFloat(min(100, max(0, pct)) / 100)
            ZStack(alignment: .leading) {
                Capsule().fill(Color(rgba: 238, 240, 248, 0.32))
                Capsule().fill(Color.vermelho).frame(width: g.size.width * fraction)
            }
        }
        .frame(height: height)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

// MARK: - Formatação de tempo e textos (home.md §1.10)

enum OTAFormat {
    /// `runtime(sec)`: "1h 05min", "2h 17min", "45min" (minutos arredondados).
    static func runtime(_ seconds: Double) -> String {
        let minutes = Int((max(0, seconds) / 60).rounded())
        let h = minutes / 60, m = minutes % 60
        if h > 0 { return "\(h)h " + String(format: "%02d", m) + "min" }
        return "\(m)min"
    }

    /// "Faltam 1h 05min"
    static func faltam(_ leftSeconds: Double) -> String {
        "Faltam " + runtime(leftSeconds)
    }

    /// Nota da comunidade: "★ 7,4" (uma casa, vírgula).
    static func score(_ value: Double) -> String {
        "★ " + String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    }

    /// `clock(sec)` do player: "0:00", "9:05", "1:02:03" (segundos truncados).
    static func clock(_ seconds: Double) -> String {
        let total = seconds.isFinite ? max(0, Int(seconds.rounded(.down))) : 0
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 { return "\(h):" + String(format: "%02d", m) + ":" + String(format: "%02d", s) }
        return "\(m):" + String(format: "%02d", s)
    }

    /// `plural(n, one, many)`: "1 filme", "3 filmes".
    static func plural(_ n: Int, _ one: String, _ many: String) -> String {
        "\(n) \(n == 1 ? one : many)"
    }

    /// Rótulo de acessibilidade do selo: "Classificação: Livre", "Classificação: 14 anos".
    static func ratingAccessibilityLabel(_ code: String) -> String {
        if code == "L" { return "Classificação: Livre" }
        if !code.isEmpty, code.allSatisfy({ $0.isASCII && $0.isNumber }) { return "Classificação: \(code) anos" }
        return "Classificação: \(code)"
    }

    /// Texto da linha "Classificação" do Detalhe.
    static func ratingDescription(_ code: String) -> String {
        if code == "L" { return "Livre para todos os públicos" }
        if !code.isEmpty, code.allSatisfy({ $0.isASCII && $0.isNumber }) { return "Não recomendado para menores de \(code) anos" }
        return code
    }

    private static let premiereFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "d 'de' MMMM 'de' yyyy"
        return f
    }()

    /// "5 de março de 2021" (fuso UTC), para "Lançamento".
    static func longDate(_ date: Date) -> String {
        premiereFormatter.string(from: date)
    }
}

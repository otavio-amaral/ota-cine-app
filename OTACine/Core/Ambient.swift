import SwiftUI
import UIKit

// Cor ambiente e movimento do topo (telas.md §2.3 e §2.15, home.md §c; web v32/33):
// o fundo pega um tom escuro da imagem do filme (página do filme e destaque da Início), a imagem
// do topo some por máscara nessa cor e rola a 0,3× da página. As outras telas ficam no breu.

// MARK: - Cor

/// Uma cor sRGB (0…1) que dá para comparar e animar (`--tint`).
struct AmbientRGB: Equatable, Sendable {
    let r: Double
    let g: Double
    let b: Double

    /// Sem imagem: o breu #0E0B0C (o `initial-value` do `--tint`).
    static let breu = AmbientRGB(r: 14.0 / 255, g: 11.0 / 255, b: 12.0 / 255)

    func color(_ opacity: Double = 1) -> Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

/// `tintOfImage` do web: a imagem num quadro de 40×24, cada pixel pesado por
/// saturação² × brilho + 0,002; da média sai o matiz; saturação até 62% (× 0,4 abaixo de 12%)
/// e luminosidade fixa em 14%.
enum AmbientTint {
    /// Por URL da imagem (nil = a imagem não deu cor; fica no breu).
    @MainActor private static var cache: [URL: AmbientRGB?] = [:]

    /// A cor de uma imagem remota (pelo ImageLoader, o mesmo cache da RemoteImage).
    @MainActor
    static func load(_ url: URL) async -> AmbientRGB? {
        if let hit = cache[url] { return hit }
        guard let image = await ImageLoader.load(url) else { return nil }
        let rgb = await Task.detached(priority: .utility) { AmbientTint.compute(image) }.value
        cache.updateValue(rgb, forKey: url)
        return rgb
    }

    /// Roda fora da main thread.
    static func compute(_ image: UIImage) -> AmbientRGB? {
        guard let cg = image.cgImage else { return nil }
        let w = 40, h = 24
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let raw = ctx.data else { return nil }
        let px = raw.bindMemory(to: UInt8.self, capacity: w * h * 4)

        var r = 0.0, g = 0.0, b = 0.0, sum = 0.0
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            let pr = Double(px[i]), pg = Double(px[i + 1]), pb = Double(px[i + 2])
            let mx = max(pr, pg, pb), mn = min(pr, pg, pb)
            let sat = mx > 0 ? (mx - mn) / mx : 0
            let weight = sat * sat * (mx / 255) + 0.002
            r += pr * weight
            g += pg * weight
            b += pb * weight
            sum += weight
        }
        guard sum > 0 else { return nil }
        r /= sum * 255
        g /= sum * 255
        b /= sum * 255

        let mx = max(r, g, b), mn = min(r, g, b)
        let l = (mx + mn) / 2, d = mx - mn
        var hue = 0.0
        if d > 0 {
            if mx == r {
                hue = ((g - b) / d).truncatingRemainder(dividingBy: 6)
            } else if mx == g {
                hue = (b - r) / d + 2
            } else {
                hue = (r - g) / d + 4
            }
        }
        hue = (hue * 60 + 360).truncatingRemainder(dividingBy: 360)
        let s = d > 0 ? d / max(0.0001, 1 - abs(2 * l - 1)) : 0
        // tom de fundo: escuro e não berrante; imagem quase cinza dá um tom quase neutro
        let s2 = min(s, 0.62) * (s < 0.12 ? 0.4 : 1)
        return hsl(hue: hue.rounded(), saturation: (s2 * 100).rounded() / 100, lightness: 0.14)
    }

    private static func hsl(hue: Double, saturation: Double, lightness: Double) -> AmbientRGB {
        let c = (1 - abs(2 * lightness - 1)) * saturation
        let hp = hue / 60
        let x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1))
        var r1 = 0.0, g1 = 0.0, b1 = 0.0
        switch hp {
        case ..<1: (r1, g1, b1) = (c, x, 0)
        case ..<2: (r1, g1, b1) = (x, c, 0)
        case ..<3: (r1, g1, b1) = (0, c, x)
        case ..<4: (r1, g1, b1) = (0, x, c)
        case ..<5: (r1, g1, b1) = (x, 0, c)
        default: (r1, g1, b1) = (c, 0, x)
        }
        let m = lightness - c / 2
        return AmbientRGB(r: r1 + m, g: g1 + m, b: b1 + m)
    }
}

// MARK: - Onde a cor vale

/// Chave da cor na `ChromeState`: a raiz da Início (o slide do destaque) e cada página de filme.
enum AmbientKey {
    static let home = "inicio|root"

    static func movie(_ id: String, tab: AppTab) -> String {
        tab.rawValue + "|movie|" + id
    }

    /// A página no topo de uma aba: Início na raiz e Detalhe têm cor; o resto, breu (nil).
    static func make(tab: AppTab, route: Route?) -> String? {
        switch route {
        case .none:
            return tab == .inicio ? home : nil
        case .some(.movie(let id)):
            return movie(id, tab: tab)
        default:
            return nil
        }
    }
}

/// Invisível: calcula a cor da imagem e guarda em `key` (nil ou falha = breu).
struct AmbientTintReporter: View {
    let url: URL?
    let key: String

    @EnvironmentObject private var chrome: ChromeState

    init(url: URL?, key: String) {
        self.url = url
        self.key = key
    }

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: TaskKey(url: url, key: key)) {
                guard let url else {
                    chrome.setTint(nil, key: key)
                    return
                }
                let rgb = await AmbientTint.load(url)
                if Task.isCancelled { return }
                chrome.setTint(rgb, key: key)
            }
    }

    private struct TaskKey: Hashable {
        let url: URL?
        let key: String
    }
}

// MARK: - Camadas

/// `.ambient`: no topo da página, altura max(1100, 150% da tela); a cor até 42%, 45% dela
/// sobre o breu em 70% e o breu em 100%. A troca de cor leva 1,1 s (na hora com Reduzir movimento).
struct AmbientBackdrop: View {
    let key: String?

    @EnvironmentObject private var chrome: ChromeState
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(key: String?) {
        self.key = key
    }

    var body: some View {
        let rgb = key.flatMap { chrome.tints[$0] } ?? AmbientRGB.breu
        Rectangle()
            .fill(rgb.color())
            .mask(
                LinearGradient(stops: [
                    .init(color: Color.black, location: 0),
                    .init(color: Color.black, location: 0.42),
                    .init(color: Color.black.opacity(0.45), location: 0.70),
                    .init(color: Color.black.opacity(0), location: 1),
                ], startPoint: .top, endPoint: .bottom)
            )
            .frame(maxWidth: .infinity)
            .frame(height: max(1100, metrics.height * 1.5))
            .animation(reduceMotion ? nil : .otaEase(1.1), value: rgb)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// O `::after` da imagem do topo no celular: a cor ambiente a `opacity` embaixo, sumindo até
/// `reach` da altura (`linear-gradient(to top, tint@85% 0%, transparent 50%)`).
struct AmbientShade: View {
    let key: String?
    let opacity: Double
    let reach: CGFloat

    @EnvironmentObject private var chrome: ChromeState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(key: String?, opacity: Double = 0.85, reach: CGFloat = 0.5) {
        self.key = key
        self.opacity = opacity
        self.reach = reach
    }

    var body: some View {
        let rgb = key.flatMap { chrome.tints[$0] } ?? AmbientRGB.breu
        Rectangle()
            .fill(rgb.color(opacity))
            .mask(
                LinearGradient(stops: [
                    .init(color: Color.black, location: 0),
                    .init(color: Color.black.opacity(0), location: reach),
                ], startPoint: .bottom, endPoint: .top)
            )
            .animation(reduceMotion ? nil : .otaEase(1.1), value: rgb)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// `mask-image: linear-gradient(to top, transparent 0%, #000 46%)`: a imagem do topo some
    /// para baixo e deixa ver a cor ambiente atrás, sem linha de corte.
    func ambientFadeMask(_ solidFrom: CGFloat = 0.46) -> some View {
        mask(
            LinearGradient(stops: [
                .init(color: Color.black.opacity(0), location: 0),
                .init(color: Color.black, location: solidFrom),
            ], startPoint: .bottom, endPoint: .top)
        )
    }

    /// O destaque rola mais devagar que a página: desce min(rolagem, altura da tela) × 0,3.
    /// Desligado com Reduzir movimento (e no modo demo das capturas).
    func otaHeroParallax(viewport: CGFloat) -> some View {
        modifier(HeroParallax(viewport: viewport))
    }
}

private struct HeroParallax: ViewModifier {
    let viewport: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let on = !reduceMotion && !DemoMode.isActive
        let limit = max(0, viewport)
        let space = OTAPageScroll.space
        return content.visualEffect { effect, proxy in
            let scrolled = -proxy.frame(in: .named(space)).minY
            let y = on ? min(max(scrolled, 0), limit) * 0.3 : 0
            return effect.offset(x: 0, y: y)
        }
    }
}

// MARK: - Do cartaz para a página do filme (§2.15)

private struct PosterZoomNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

extension EnvironmentValues {
    /// Namespace da transição de zoom do cartaz (um por aba; o RootView define).
    var posterZoomNamespace: Namespace.ID? {
        get { self[PosterZoomNamespaceKey.self] }
        set { self[PosterZoomNamespaceKey.self] = newValue }
    }
}

extension View {
    /// Marca o cartaz como origem do zoom (iOS 18+; antes disso não faz nada).
    @ViewBuilder
    func posterZoomSource(id: String, in namespace: Namespace.ID?) -> some View {
        #if compiler(>=6.0)
        if #available(iOS 18.0, *) {
            if let namespace {
                self.matchedTransitionSource(id: id, in: namespace)
            } else {
                self
            }
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// A página do filme cresce a partir do cartaz tocado (iOS 18+; `sourceID` nil = sem zoom).
    @ViewBuilder
    func posterZoomDestination(sourceID: String?, in namespace: Namespace.ID?) -> some View {
        #if compiler(>=6.0)
        if #available(iOS 18.0, *) {
            if let namespace, let sourceID {
                self.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
            } else {
                self
            }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

enum PosterZoom {
    /// O zoom existe neste aparelho (iOS 18+ e um Xcode que o conhece).
    static var isSupported: Bool {
        #if compiler(>=6.0)
        if #available(iOS 18.0, *) { return true }
        return false
        #else
        return false
        #endif
    }
}

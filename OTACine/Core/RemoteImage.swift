import SwiftUI
import UIKit

// MARK: - Cache de imagens em memória (o disco fica com o URLCache.shared)

final class ImageMemoryCache: @unchecked Sendable {
    static let shared = ImageMemoryCache()
    private let cache: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.totalCostLimit = 120 * 1024 * 1024
        return c
    }()

    func image(for url: URL) -> UIImage? {
        cache.object(forKey: url as NSURL)
    }

    func store(_ image: UIImage, for url: URL) {
        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        cache.setObject(image, forKey: url as NSURL, cost: cost)
    }
}

enum ImageLoader {
    /// Baixa (URLCache) e decodifica fora da main thread. nil em qualquer erro.
    static func load(_ url: URL) async -> UIImage? {
        if let cached = ImageMemoryCache.shared.image(for: url) { return cached }
        var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 30)
        request.httpMethod = "GET"
        guard let result = try? await URLSession.shared.data(for: request) else { return nil }
        let data = result.0
        if let http = result.1 as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { return nil }
        guard let image = decode(data) else { return nil }
        ImageMemoryCache.shared.store(image, for: url)
        return image
    }

    /// Decodifica já no formato de tela (roda fora da main thread: `load` não é isolada).
    private static func decode(_ data: Data) -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }
        return image.preparingForDisplay() ?? image
    }
}

// MARK: - RemoteImage

/// Como o web encaixa a imagem.
enum RemoteImageMode: Equatable {
    /// `object-fit: cover` com `object-position` (x, y de 0 a 1; padrão 50% 50%).
    case fill(UnitPoint)
    /// `object-fit: contain` (logos): a imagem fica do tamanho que couber; quem usa define
    /// `.frame(maxWidth:maxHeight:)` e o alinhamento.
    case fit
}

/// Imagem remota com o fade-in do web (`img[data-fade]`): começa invisível e aparece
/// em `fade` segundos quando carrega; se já estiver em cache aparece na hora (sem fade);
/// se falhar não desenha nada (o fundo/placeholder de quem usa continua visível) e chama
/// `onFailure` (para quem mostra um substituto: o nome do filme no pôster, as iniciais da
/// pessoa, o título em texto no lugar do logo). Com outra URL o substituto deve sumir:
/// zere o estado de falha em `.onChange(of: url)`.
///
/// Não desenha placeholder: ponha o fundo (ex.: `Color.breu2`) atrás dela.
///
/// Tempos do web: destaque/fundo do detalhe 0,8 s `.otaEase`, logo 0,6 s `.otaEase`,
/// banner da coleção 0,7 s `.otaEase`, cartaz/upnext/coleção/gênero/pessoa 0,5 s `.cssEase`.
struct RemoteImage: View {
    let url: URL?
    let mode: RemoteImageMode
    let fade: Double
    let curve: (Double) -> Animation
    let onFailure: (() -> Void)?

    @State private var image: UIImage?
    @State private var visible: Bool
    @State private var loadedURL: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// - Parameters:
    ///   - url: nil = sem imagem (nada é desenhado).
    ///   - mode: `.fill(.center)` (padrão) ou `.fill(UnitPoint(x: 0.5, y: 0.3))` ou `.fit`.
    ///   - fade: duração do fade-in em segundos.
    ///   - curve: `Animation.cssEase` (padrão, cartazes) ou `Animation.otaEase` (fundos e logos).
    ///   - onFailure: chamado (na main thread) quando a URL existe mas a imagem não carregou.
    init(url: URL?, mode: RemoteImageMode = .fill(.center), fade: Double = 0.5,
         curve: @escaping (Double) -> Animation = Animation.cssEase,
         onFailure: (() -> Void)? = nil) {
        self.url = url
        self.mode = mode
        self.fade = fade
        self.curve = curve
        self.onFailure = onFailure
        let cached = url.flatMap { ImageMemoryCache.shared.image(for: $0) }
        _image = State(initialValue: cached)
        _visible = State(initialValue: cached != nil)
        _loadedURL = State(initialValue: cached != nil ? url : nil)
    }

    var body: some View {
        content
            .task(id: url) { await load() }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var content: some View {
        switch mode {
        case .fill(let position):
            GeometryReader { g in
                if let image, loadedURL == url {
                    FilledImage(image: image, size: g.size, position: position)
                        .opacity(visible ? 1 : 0)
                }
            }
        case .fit:
            // O ZStack existe mesmo vazio: sem ele o `.task` não dispara e a imagem nunca baixa.
            ZStack {
                if let image, loadedURL == url {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .opacity(visible ? 1 : 0)
                }
            }
        }
    }

    private func load() async {
        guard let url else {
            image = nil
            loadedURL = nil
            visible = false
            return
        }
        if loadedURL == url, image != nil {
            if !visible { visible = true }
            return
        }
        if let cached = ImageMemoryCache.shared.image(for: url) {
            image = cached
            loadedURL = url
            visible = true
            return
        }
        visible = false
        guard let loaded = await ImageLoader.load(url) else {
            if !Task.isCancelled { onFailure?() }
            return
        }
        if Task.isCancelled { return }
        image = loaded
        loadedURL = url
        if reduceMotion || fade <= 0 {
            visible = true
            return
        }
        // Um quadro com a imagem já desenhada em opacidade 0 antes de animar
        // (senão a view entra direto com 1 e o fade não aparece).
        try? await Task.sleep(nanoseconds: 16_000_000)
        if loadedURL != url { return }
        if Task.isCancelled {
            visible = true
            return
        }
        withAnimation(curve(fade)) { visible = true }
    }
}

/// `object-fit: cover` + `object-position`.
private struct FilledImage: View {
    let image: UIImage
    let size: CGSize
    let position: UnitPoint

    var body: some View {
        let iw = max(image.size.width, 1), ih = max(image.size.height, 1)
        let scale = max(size.width / iw, size.height / ih)
        let w = iw * scale, h = ih * scale
        let x = (size.width - w) * position.x
        let y = (size.height - h) * position.y
        Image(uiImage: image)
            .resizable()
            .frame(width: w, height: h)
            .offset(x: x, y: y)
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
    }
}

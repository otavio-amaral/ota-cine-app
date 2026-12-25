import ActivityKit
import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// Lado do app no cartão da TV: prepara as artes do filme, abre o cartão quando a transmissão
// começa e o mantém igual ao CastController enquanto o app está acordado.

// MARK: - Artes dentro de 4 KB

enum CartaoTVArte {
    /// O iPhone recusa o cartão se os dados fixos e os que mudam passarem de 4 KB somados.
    static let limite = 3_900
    private static let limiteLogo = 1_000

    /// `base` com o logotipo e a cena que couberem: a versão cheia e uma mais leve, para o caso
    /// de o sistema recusar a primeira.
    static func montar(_ base: CartaoTVAtributos, logo: URL?, cena: URL?) async -> [CartaoTVAtributos] {
        async let l = baixar(logo)
        async let c = baixar(cena)
        let (imagemLogo, imagemCena) = await (l, c)
        return [limite, 3_300].map { encaixar(base, logo: imagemLogo, cena: imagemCena, ate: $0) }
    }

    static func encaixar(_ base: CartaoTVAtributos, logo: CGImage?, cena: CGImage?, ate limite: Int = CartaoTVArte.limite) -> CartaoTVAtributos {
        var a = base
        if let logo, let m = mascara(logo) {
            a.logo = m.dados
            a.logoLargura = m.w
            a.logoAltura = m.h
        }
        if let cena {
            // O que sobra vai para a cena (em JSON, cada 3 bytes viram 4 letras).
            let folga = (limite - tamanho(a) - 40) * 3 / 4 * 97 / 100
            a.cena = comprimir(cena, ate: folga)
        }
        if tamanho(a) > limite { a.cena = nil }
        return a
    }

    /// Tamanho do cartão inteiro como o sistema conta: atributos + estado.
    static func tamanho(_ a: CartaoTVAtributos) -> Int {
        let e = CartaoTVAtributos.ContentState(fase: .tocando, posicao: 12345.678901, quando: Date(),
                                               duracao: 12345.678901, volume: 100)
        let j = JSONEncoder()
        return ((try? j.encode(a))?.count ?? 0) + ((try? j.encode(e))?.count ?? 0)
    }

    private static func baixar(_ url: URL?) async -> CGImage? {
        guard let url else { return nil }
        let pedido = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 5)
        guard let (dados, r) = try? await URLSession.shared.data(for: pedido),
              (r as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return UIImage(data: dados)?.cgImage
    }

    // MARK: Logotipo → uma cor

    private static func rgba(_ im: CGImage, _ w: Int, _ h: Int, recorte: CGRect? = nil) -> [UInt8]? {
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let cor = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let ok = px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                    space: cor, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            c.interpolationQuality = .high
            c.draw(recorte.flatMap { im.cropping(to: $0) } ?? im, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? px : nil
    }

    static func mascara(_ im: CGImage) -> (dados: Data, w: Int, h: Int)? {
        let W = min(im.width, 600)
        let H = max(1, im.height * W / max(1, im.width))
        guard W > 8, H > 4, let px = rgba(im, W, H) else { return nil }
        // Só a parte desenhada, e o contraste dentro dela.
        var x0 = W, x1 = -1, y0 = H, y1 = -1, cheios = 0
        var luz = [Int](repeating: 0, count: 256)
        for y in 0..<H {
            for x in 0..<W {
                let i = (y * W + x) * 4
                let a = Int(px[i + 3])
                guard a > 24 else { continue }
                x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y)
                guard a > 128 else { continue }
                cheios += 1
                let l = (Int(px[i]) * 299 + Int(px[i + 1]) * 587 + Int(px[i + 2]) * 114) / 1000 * 255 / a
                luz[min(255, l)] += 1
            }
        }
        guard x1 > x0, y1 > y0, cheios > 0 else { return nil }
        let w0 = x1 - x0 + 1, h0 = y1 - y0 + 1
        // Quase um retângulo cheio, ou letra clara com contorno escuro: em uma cor só vira borrão.
        // Nesses casos o cartão mostra o nome escrito.
        guard Double(cheios) / Double(w0 * h0) < 0.8 else { return nil }
        func tom(_ parte: Double) -> Int {
            var soma = 0
            for (v, n) in luz.enumerated() {
                soma += n
                if Double(soma) >= Double(cheios) * parte { return v }
            }
            return 255
        }
        guard tom(0.94) - tom(0.06) <= 200 else { return nil }

        let recorte = CGRect(x: Double(x0) * Double(im.width) / Double(W), y: Double(y0) * Double(im.height) / Double(H),
                             width: Double(w0) * Double(im.width) / Double(W), height: Double(h0) * Double(im.height) / Double(H))
        var largura = 330
        while largura >= 100 {
            let s = min(Double(largura) / Double(w0), 100 / Double(h0))
            let w = max(1, Int((Double(w0) * s).rounded())), h = max(1, Int((Double(h0) * s).rounded()))
            if let p = rgba(im, w, h, recorte: recorte) {
                let tons = (0..<(w * h)).map { UInt8((Int(p[$0 * 4 + 3]) + 42) / 85) }
                if let d = CartaoTVLogo.guardar(tons), d.count <= limiteLogo { return (d, w, h) }
            }
            largura -= 10
        }
        return nil
    }

    // MARK: Cena

    private static func comprimir(_ im: CGImage, ate limite: Int) -> Data? {
        guard limite > 400 else { return nil }
        // Recorte na proporção do cartão, puxado para cima (os rostos ficam na metade de cima).
        let W = Double(im.width), H = Double(im.height), proporcao = 372.0 / 158.0
        var corte = CGRect(x: 0, y: 0, width: W, height: H)
        if W / H > proporcao {
            corte.size.width = H * proporcao
            corte.origin.x = (W - corte.width) / 2
        } else {
            corte.size.height = W / proporcao
            corte.origin.y = (H - corte.height) * 0.18
        }
        guard let parte = im.cropping(to: corte) else { return nil }
        for (w, h, minimo) in [(240, 102, 0.45), (192, 82, 0.3), (168, 72, 0.22), (144, 62, 0.15), (120, 52, 0.05), (96, 42, 0.0), (64, 28, 0.0)] {
            guard let pequena = reduzir(parte, w, h) else { continue }
            var q = 0.8
            while q >= minimo {
                if let d = heic(pequena, q), d.count <= limite { return d }
                q -= 0.05
            }
        }
        return nil
    }

    private static func reduzir(_ im: CGImage, _ w: Int, _ h: Int) -> CGImage? {
        // Cor "do aparelho": sem perfil de cor dentro do arquivo (ele sozinho pesa 500 bytes).
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high
        c.draw(im, in: CGRect(x: 0, y: 0, width: w, height: h))
        return c.makeImage()
    }

    private static func heic(_ im: CGImage, _ q: Double) -> Data? {
        for tipo in [UTType.heic, UTType.jpeg] {
            let d = NSMutableData()
            guard let saida = CGImageDestinationCreateWithData(d, tipo.identifier as CFString, 1, nil) else { continue }
            CGImageDestinationAddImage(saida, im, [kCGImageDestinationLossyCompressionQuality: q] as CFDictionary)
            if CGImageDestinationFinalize(saida) { return d as Data }
        }
        return nil
    }
}

// MARK: - Controle

@MainActor
final class CartaoTVControle {
    struct Filme: Equatable {
        var item: String
        var titulo: String
        var episodio: String?
        var tv: String
        var host: String
        var porta: Int
        var logo: URL?
        var cena: URL?

        var base: CartaoTVAtributos {
            CartaoTVAtributos(item: item, titulo: String(titulo.prefix(90)), episodio: episodio,
                              tv: String(tv.prefix(40)), host: host, porta: porta)
        }
    }

    typealias Estado = CartaoTVAtributos.ContentState

    private var filme: Filme?
    private var estado: Estado?
    private var cartao: Activity<CartaoTVAtributos>?
    private var preparo: Task<Void, Never>?
    private var tentativas = 0
    /// Logo que o app acorda, o SDK ainda tem o estado de antes de dormir: não vale para o cartão.
    private var acordando = Date.distantPast
    private var observadores: [NSObjectProtocol] = []

    init() {
        let centro = NotificationCenter.default
        observadores.append(centro.addObserver(forName: UIApplication.willResignActiveNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.apressar() }
        })
        observadores.append(centro.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.voltou() }
        })
    }

    /// Chamado a cada segundo com a TV tocando: abre o cartão na primeira vez e depois só o
    /// atualiza quando algo mudou de verdade.
    func mostrar(_ f: Filme, _ e: Estado) {
        estado = e
        if filme?.item != f.item || filme?.host != f.host {
            preparo?.cancel()
            preparo = nil
            tentativas = 0
            filme = f
            // O app pode ter sido fechado e aberto com o cartão ainda na tela.
            cartao = CartaoTVComando.ativos.first { $0.attributes.item == f.item && $0.attributes.host == f.host }
            let fica = cartao?.attributes.item
            Task { await CartaoTVComando.encerrarTodos(menos: fica) }
        }
        if let cartao {
            // Um botão do cartão acorda o app em segundo plano; quem sabe da TV aí é o botão.
            guard UIApplication.shared.applicationState != .background, Date() >= acordando else { return }
            guard cartao.activityState == .active || cartao.activityState == .stale else { return } // a pessoa tirou
            if e.difere(de: cartao.content.state) { Task { await CartaoTVComando.atualizar(cartao, e) } }
            return
        }
        guard preparo == nil, tentativas < 3 else { return }
        preparo = Task { [weak self] in
            let pronto = await CartaoTVArte.montar(f.base, logo: f.logo, cena: f.cena)
            guard let self, !Task.isCancelled else { return }
            self.abrir(pronto)
            self.preparo = nil
        }
    }

    /// O iPhone vai bloquear antes de as artes chegarem: abre o cartão com o nome escrito
    /// (com o app em segundo plano o sistema não deixa mais abrir).
    private func apressar() {
        guard cartao == nil, preparo != nil, let filme else { return }
        preparo?.cancel()
        preparo = nil
        abrir([filme.base])
    }

    private func abrir(_ versoes: [CartaoTVAtributos]) {
        guard cartao == nil, let estado, let a = versoes.last, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        tentativas += 1
        // Mais leve a cada recusa: cena menor, sem a cena, só com o nome.
        var semCena = a
        semCena.cena = nil
        var soNome = semCena
        soNome.logo = nil
        for x in versoes + [semCena, soNome] {
            do {
                cartao = try Activity.request(attributes: x,
                                              content: ActivityContent(state: estado, staleDate: estado.validade))
                return
            } catch ActivityAuthorizationError.attributesTooLarge {
                continue
            } catch {
                return
            }
        }
    }

    /// "Parar" no app ou saída da conta.
    func encerrar() {
        esquecer()
        Task { await CartaoTVComando.encerrarTodos() }
    }

    /// A barra da TV sumiu do app. Pode ser só a ligação do SDK que caiu: quem decide é a TV.
    func sumiu() {
        esquecer()
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard self.filme == nil else { return }
            await CartaoTVComando.conferir()
        }
    }

    private func voltou() {
        acordando = Date().addingTimeInterval(2.5)
        guard !CartaoTVComando.ativos.isEmpty else { return }
        Task {
            // Dá tempo de o SDK achar a TV de novo; se achar, `mostrar` cuida do cartão.
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard self.filme == nil else { return }
            await CartaoTVComando.conferir()
        }
    }

    private func esquecer() {
        preparo?.cancel()
        preparo = nil
        filme = nil
        estado = nil
        cartao = nil
        tentativas = 0
    }
}

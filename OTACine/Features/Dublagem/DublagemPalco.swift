import SwiftUI
import AVFoundation
import UIKit

// A imagem da cena e a tira de texto que corre até a linha vermelha (`estudio` do site).
// O relógio é o do vídeo: um CADisplayLink lê `player.currentTime()` a cada quadro e move a tira
// direto na camada, sem redesenhar o SwiftUI.

// MARK: - Relógio

/// CADisplayLink sem prender quem usa (o link segura o alvo com força).
@MainActor
final class DublagemRelogio: NSObject {
    private var link: CADisplayLink?
    var aCadaQuadro: (() -> Void)?
    /// Quem usa: se sumir sem desligar, o link se desliga sozinho.
    weak var dono: AnyObject?

    func ligar() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(quadro))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 60)
        l.add(to: .main, forMode: .common)
        link = l
    }

    func desligar() {
        link?.invalidate()
        link = nil
    }

    @objc private func quadro() {
        if dono == nil {
            desligar()
            return
        }
        aCadaQuadro?()
    }
}

/// Guarda um observador de notificação e o tira ao sumir.
final class DublagemOuvinte {
    private let token: NSObjectProtocol

    init(_ nome: Notification.Name, objeto: Any? = nil, _ acao: @escaping @Sendable (Notification) -> Void) {
        token = NotificationCenter.default.addObserver(forName: nome, object: objeto, queue: .main, using: acao)
    }

    deinit { NotificationCenter.default.removeObserver(token) }
}

// MARK: - Modelo

@MainActor
final class DublagemPalco: ObservableObject {
    let player = AVPlayer()

    /// O vídeo está tocando (troca o botão entre tocar e pausar).
    @Published private(set) var tocando = false
    /// O vídeo já está no aparelho e pode tocar.
    @Published private(set) var pronto = false
    @Published private(set) var falhou = false
    /// "3, 2, 1" por cima da imagem.
    @Published private(set) var contagem: Int?
    /// Selo "Gravando".
    @Published private(set) var gravando = false
    /// Tela cheia aberta (o vídeo muda de camada).
    @Published var cheia = false

    /// Instante da cena que a tira mostra.
    private(set) var t: Double = 0
    /// Tempo de mentira (a contagem antes do vídeo começar); nil = o do vídeo.
    var preso: Double?
    /// O vídeo chegou ao fim.
    private(set) var acabou = false
    var aCadaQuadro: ((Double) -> Void)?
    weak var tira: DublagemTiraView?

    private let relogio = DublagemRelogio()
    private var alvo: Double?
    /// Busca pedida antes de o vídeo abrir (o AVPlayer só aceita depois), e se é para tocar em seguida.
    private var aoAbrir: Double?
    private var seguirAoAbrir = false
    private var senha = 0
    private var fundo: DublagemOuvinte?
    private var fimDoItem: DublagemOuvinte?

    init() {
        player.automaticallyWaitsToMinimizeStalling = false
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = true
        relogio.dono = self
        relogio.aCadaQuadro = { [weak self] in self?.quadro() }
    }

    // MARK: Vida

    /// A tela apareceu: liga o relógio. Nas capturas nada corre.
    func ligar() {
        guard !DemoMode.isActive else { return }
        relogio.ligar()
        guard fundo == nil else { return }
        fundo = DublagemOuvinte(UIApplication.didEnterBackgroundNotification) { [weak self] _ in
            Task { @MainActor [weak self] in self?.pausar() }
        }
    }

    /// A tela saiu: para o vídeo e o relógio.
    func desligar() {
        pausar()
        relogio.desligar()
        if tocando { tocando = false }
    }

    /// Troca o vídeo, no ponto `em`; `seguir` continua tocando.
    func carregar(_ url: URL, em ponto: Double = 0, seguir: Bool = false) {
        let item = AVPlayerItem(url: url)
        fimDoItem = DublagemOuvinte(.AVPlayerItemDidPlayToEndTime, objeto: item) { [weak self] _ in
            Task { @MainActor [weak self] in self?.acabou = true }
        }
        player.replaceCurrentItem(with: item)
        falhou = false
        pronto = true
        seguirAoAbrir = seguir
        buscar(ponto)
    }

    func naoCarregou() { falhou = true }

    // MARK: Botões

    func tocar() {
        if acabou { buscar(0) }
        player.play()
    }

    func pausar() {
        seguirAoAbrir = false
        if player.rate != 0 { player.pause() }
    }

    func alternar() {
        guard pronto else { return }
        if player.rate != 0 { pausar() } else { tocar() }
    }

    func buscar(_ segundos: Double) {
        acabou = false
        let s = max(0, segundos)
        alvo = s
        if preso == nil { t = s }
        guard player.currentItem?.status == .readyToPlay else {
            aoAbrir = s
            tira?.pintar(t)
            return
        }
        aoAbrir = nil
        senha += 1
        let minha = senha
        player.seek(to: CMTime(seconds: s, preferredTimescale: 600), toleranceBefore: .zero,
                    toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.senha == minha else { return }
                self.alvo = nil
            }
        }
        tira?.pintar(t)
    }

    /// Posição do vídeo (durante uma busca, o destino).
    var posicao: Double {
        if let alvo { return alvo }
        let s = player.currentTime().seconds
        return s.isFinite ? max(0, s) : 0
    }

    var buscando: Bool { alvo != nil }
    /// O vídeo está mesmo andando (não só com o play pedido).
    var rodando: Bool { player.timeControlStatus == .playing }

    // MARK: Contagem e gravação

    func mostrar(contagem n: Int?, gravando g: Bool) {
        if contagem != n { contagem = n }
        if gravando != g { gravando = g }
    }

    func nivel(_ v: Double) { tira?.nivel(v) }

    /// Capturas: um instante fixo.
    func fixar(_ segundos: Double) {
        t = segundos
        tira?.pintar(t)
    }

    /// Escreve o instante mostrado agora (a gravação conta o próprio tempo).
    func mostrar(tempo: Double) { t = tempo }

    /// O vídeo acabou de abrir: faz a busca que esperava.
    private func conferirAbertura() {
        guard let ponto = aoAbrir, let item = player.currentItem else { return }
        if item.status == .failed {
            aoAbrir = nil
            alvo = nil
            falhou = true
        } else if item.status == .readyToPlay {
            let seguir = seguirAoAbrir
            seguirAoAbrir = false
            buscar(ponto)
            if seguir { player.play() }
        }
    }

    private func quadro() {
        conferirAbertura()
        t = preso ?? posicao
        let on = player.rate != 0 || seguirAoAbrir
        if tocando != on { tocando = on }
        aCadaQuadro?(t)
        tira?.pintar(t)
    }
}

// MARK: - Tira (104 de altura, fundo gelo)

final class DublagemTiraView: UIView {
    static let altura: CGFloat = 104

    private let trilho = UIView()
    private let veu = UIView()
    private let linha = UIView()
    private let barra = UIView()

    private var cena: DublagemCena?
    private var eu: String?
    private var largura: CGFloat = 0
    /// Pontos por segundo e a posição da linha vermelha.
    private var pps: CGFloat = 150
    private var bx: CGFloat = 90
    private var agora: Double = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        montarCamadas()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        montarCamadas()
    }

    private func montarCamadas() {
        backgroundColor = UIColor(red: 238 / 255, green: 240 / 255, blue: 248 / 255, alpha: 1)
        clipsToBounds = true
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        accessibilityElementsHidden = true
        let vermelho = UIColor(red: 224 / 255, green: 18 / 255, blue: 28 / 255, alpha: 1)
        veu.backgroundColor = UIColor(red: 238 / 255, green: 240 / 255, blue: 248 / 255, alpha: 0.68)
        linha.backgroundColor = vermelho
        barra.backgroundColor = vermelho
        addSubview(trilho)
        addSubview(veu)
        addSubview(linha)
        addSubview(barra)
    }

    func montar(_ d: DublagemCena, eu id: String?) {
        if let c = cena, c.falas == d.falas, c.personagens == d.personagens, eu == id { return }
        cena = d
        eu = id
        desenhar()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width != largura else { return }
        largura = bounds.width
        desenhar()
    }

    private func desenhar() {
        guard largura > 0, let cena else { return }
        pps = largura < 700 ? 150 : 190
        bx = (largura * 0.24).rounded()
        let h = DublagemTiraView.altura
        veu.frame = CGRect(x: 0, y: 0, width: bx, height: h)
        linha.frame = CGRect(x: bx, y: 0, width: 4, height: h)
        barra.frame = CGRect(x: bx + 4, y: h - 5, width: 0, height: 5)
        trilho.transform = .identity
        trilho.frame = CGRect(x: 0, y: 0, width: 10, height: h)
        for v in trilho.subviews { v.removeFromSuperview() }
        for f in cena.falas { trilho.addSubview(caixa(f, em: cena)) }
        pintar(agora)
    }

    /// Uma fala: nome do personagem em cima e o texto do tamanho do tempo dela.
    private func caixa(_ f: DublagemFala, em d: DublagemCena) -> UIView {
        let w = CGFloat(max(0, f.b - f.a)) * pps
        let p = d.personagem(f.p)
        let meu = p.map { DublagemConta.podeFazer($0, eu) } ?? true
        let v = UIView(frame: CGRect(x: CGFloat(f.a) * pps, y: 0, width: w, height: DublagemTiraView.altura))

        let nome = UILabel()
        nome.text = p?.nome ?? ""
        nome.font = .systemFont(ofSize: 13, weight: .bold)
        nome.textColor = UIColor(red: 107 / 255, green: 95 / 255, blue: 98 / 255, alpha: 1)
        nome.frame = CGRect(x: 0, y: 10, width: max(24, w - 6), height: 17)
        v.addSubview(nome)

        guard !f.t.trimmingCharacters(in: .whitespaces).isEmpty else {
            let vazia = UIView(frame: CGRect(x: 0, y: 62, width: max(8, w - 14), height: 6))
            vazia.backgroundColor = UIColor(red: 207 / 255, green: 200 / 255, blue: 203 / 255, alpha: 1)
            vazia.layer.cornerRadius = 3
            v.addSubview(vazia)
            return v
        }

        let texto = UILabel()
        let fonte = UIFont.systemFont(ofSize: 33, weight: .bold)
        texto.text = f.t
        texto.font = fonte
        texto.textColor = meu
            ? UIColor(red: 18 / 255, green: 13 / 255, blue: 14 / 255, alpha: 1)
            : UIColor(red: 141 / 255, green: 130 / 255, blue: 134 / 255, alpha: 1)
        texto.sizeToFit()
        let natural = max(1, texto.bounds.width)
        let quer = CGFloat(DublagemConta.largura(f.t, Double(w)))
        let alto = texto.bounds.height
        // Linha de base em 76, como no site; a largura estica a partir da esquerda.
        texto.layer.anchorPoint = CGPoint(x: 0, y: 0.5)
        texto.center = CGPoint(x: 0, y: 76 - fonte.ascender + alto / 2)
        texto.transform = CGAffineTransform(scaleX: quer / natural, y: 1)
        v.addSubview(texto)
        return v
    }

    func pintar(_ t: Double) {
        agora = t
        trilho.transform = CGAffineTransform(translationX: bx - CGFloat(t) * pps, y: 0)
    }

    /// Volume do microfone (0 a 1) na barra do pé.
    func nivel(_ v: Double) {
        let w = max(0, largura - bx - 4) * CGFloat(min(1, max(0, v)))
        barra.frame = CGRect(x: bx + 4, y: DublagemTiraView.altura - 5, width: w, height: 5)
    }
}

private struct DublagemTira: UIViewRepresentable {
    let palco: DublagemPalco
    let cena: DublagemCena
    let eu: String?

    func makeUIView(context: Context) -> DublagemTiraView {
        let v = DublagemTiraView(frame: .zero)
        palco.tira = v
        v.montar(cena, eu: eu)
        v.pintar(palco.t)
        return v
    }

    func updateUIView(_ v: DublagemTiraView, context: Context) {
        palco.tira = v
        v.montar(cena, eu: eu)
    }
}

/// O vídeo numa camada própria (a `PlayerLayerView` do player). Só uma tela por vez o mostra.
private struct DublagemVideo: UIViewRepresentable {
    let player: AVPlayer
    let ativo: Bool

    func makeUIView(context: Context) -> PlayerLayerView {
        let v = PlayerLayerView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.playerLayer.videoGravity = .resizeAspect
        v.playerLayer.player = ativo ? player : nil
        return v
    }

    func updateUIView(_ v: PlayerLayerView, context: Context) {
        let quer = ativo ? player : nil
        if v.playerLayer.player !== quer { v.playerLayer.player = quer }
    }
}

// MARK: - Tela

/// Vídeo 1,85 de ponta a ponta com a tira embaixo, a contagem e o selo "Gravando".
struct DublagemPalcoView: View {
    @ObservedObject var palco: DublagemPalco
    let cena: DublagemCena
    let eu: String?
    let capa: URL?
    /// Toque na imagem (nil = não faz nada).
    var aoTocar: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            imagem
                .aspectRatio(1.85, contentMode: .fit)
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture { aoTocar?() }
                .accessibilityHidden(true)
            DublagemTira(palco: palco, cena: cena, eu: eu)
                .frame(height: DublagemTiraView.altura)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .fullScreenCover(isPresented: $palco.cheia) {
            DublagemTelaCheia(palco: palco)
        }
    }

    private var imagem: some View {
        ZStack {
            Color.black
            if !palco.pronto {
                RemoteImage(url: capa)
            }
            DublagemVideo(player: palco.player, ativo: !palco.cheia)
            if !palco.pronto && !palco.falhou && !DemoMode.isActive {
                PlayerSpinner(reduceMotion: reduceMotion)
            }
            if let n = palco.contagem {
                Color(rgba: 14, 11, 12, 0.3)
                Text(String(n))
                    .font(.ui(80, .heavy))
                    .foregroundStyle(Color.gelo)
                    .monospacedDigit()
            }
        }
        .overlay(alignment: .topLeading) {
            if palco.gravando { selo }
        }
    }

    private var selo: some View {
        HStack(spacing: 9) {
            Circle()
                .fill(Color.vermelho)
                .frame(width: 10, height: 10)
            Text("Gravando")
                .font(.ui(14, .bold))
                .foregroundStyle(Color.gelo)
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .background(Capsule().fill(Color(rgba: 14, 11, 12, 0.78)))
        .padding(14)
    }
}

/// "Tela cheia" da cena pronta: só o vídeo; tocar pausa e continua.
private struct DublagemTelaCheia: View {
    @ObservedObject var palco: DublagemPalco

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            DublagemVideo(player: palco.player, ativo: true)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { palco.alternar() }
                .accessibilityElement()
                .accessibilityLabel(palco.tocando ? "Pausar" : "Ver a cena")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { palco.alternar() }
            Button {
                palco.cheia = false
            } label: {
                OTAIcon(.close, size: 22)
                    .foregroundStyle(Color.gelo)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color(rgba: 36, 32, 33, 0.7)))
                    .contentShape(Circle())
            }
            .buttonStyle(.pressRound)
            .accessibilityLabel("Fechar a tela cheia")
            .padding(16)
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            OrientationController.allowLandscape(true)
            OrientationController.rotate(to: .landscape)
        }
        .onDisappear {
            OrientationController.allowLandscape(false)
        }
    }
}

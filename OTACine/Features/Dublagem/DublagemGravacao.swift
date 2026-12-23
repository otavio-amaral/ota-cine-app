import SwiftUI
import AVFoundation
import UIKit

// Gravar a voz por cima da cena (`telaGravar` do site): contagem, microfone, envio, ouvir de volta
// e acerto de tempo.

/// A sessão de áudio do app: `.playback` para tudo, `.playAndRecord` só enquanto grava.
@MainActor
enum DublagemSom {
    /// Liga o microfone: o som sai no alto-falante (não no fone de ouvido do telefone) e aceita Bluetooth.
    static func gravar() throws {
        let s = AVAudioSession.sharedInstance()
        try s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try s.setActive(true)
    }

    /// De volta ao normal do app. Com o microfone aberto o iPhone toca baixinho.
    static func ouvir() {
        let s = AVAudioSession.sharedInstance()
        if s.category != .playback || s.mode != .moviePlayback {
            try? s.setCategory(.playback, mode: .moviePlayback, options: [])
        }
        try? s.setActive(true)
    }

    /// Saiu da tela: devolve a categoria e solta o áudio para os outros apps.
    static func soltar() {
        let s = AVAudioSession.sharedInstance()
        if s.category != .playback || s.mode != .moviePlayback {
            try? s.setCategory(.playback, mode: .moviePlayback, options: [])
        }
        try? s.setActive(false, options: [.notifyOthersOnDeactivation])
    }
}

@MainActor
final class DublagemGravacao: ObservableObject {
    enum Modo: Equatable {
        /// Pedindo o microfone.
        case mic
        /// "3, 2, 1".
        case conta
        case gravando
        /// Mandando a voz para o servidor.
        case envio
    }

    @Published private(set) var cena: DublagemCena
    /// Fala escolhida.
    @Published private(set) var sel: String
    @Published private(set) var modo: Modo?
    @Published private(set) var aviso = ""
    /// O microfone foi negado: mostra o caminho dos Ajustes.
    @Published private(set) var semPermissao = false

    let palco = DublagemPalco()
    let eu: String?
    private let store: DublagemStore

    private var vivo = false
    private var gravador: AVAudioRecorder?
    private var arquivo: URL?
    /// Relógio de parede no começo da contagem.
    private var inicio: CFTimeInterval = 0
    /// O play já foi pedido, e o vídeo já andou de verdade.
    private var pediuPlay = false
    private var andou = false
    /// `instante da cena − tempo do gravador`, um por quadro; a mediana é o `desde`.
    private var amostras: [Double] = []
    private var desdeInicial: Double = 0

    private struct Ouvindo {
        let fala: DublagemFala
        let pos: Double
        let voz: AVAudioPlayer
        var tocou = false
    }
    private var ouvindo: Ouvindo?
    private var ouvirTask: Task<Void, Never>?
    private var observadores: [NSObjectProtocol] = []

    init(cena: DublagemCena, store: DublagemStore) {
        self.cena = cena
        self.store = store
        self.eu = store.meuId
        let minhas = DublagemConta.minhasFalas(cena, store.meuId)
        self.sel = (minhas.first { !$0.gravada } ?? minhas.first)?.id ?? ""
        palco.aCadaQuadro = { [weak self] t in self?.quadro(t) }
    }

    deinit {
        for o in observadores { NotificationCenter.default.removeObserver(o) }
    }

    // MARK: Estado

    var minhas: [DublagemFala] { DublagemConta.minhasFalas(cena, eu) }
    var fala: DublagemFala? { cena.falas.first { $0.id == sel } }
    var tudoGravado: Bool { minhas.allSatisfy { $0.gravada } }
    var ocupado: Bool { modo != nil }

    // MARK: Vida

    func entrar() {
        guard !vivo else { return }
        vivo = true
        if store.emDemo {
            palco.fixar(max(0, (fala?.a ?? 0) - 0.05))
            return
        }
        palco.ligar()
        observar()
        guard !palco.pronto else {
            mirar()
            return
        }
        let id = cena.id
        Task {
            do {
                let u = try await store.arquivo(cena: id, nome: "fundo.mp4")
                guard self.vivo else { return }
                self.palco.carregar(u, em: max(0, (self.fala?.a ?? 0) - 0.05))
            } catch {
                self.palco.naoCarregou()
                if self.vivo { self.aviso = DublagemTexto.erro(error) }
            }
        }
    }

    func sair() {
        guard vivo else { return }
        vivo = false
        ouvirTask?.cancel()
        largar()
        calar()
        modo = nil
        palco.preso = nil
        palco.mostrar(contagem: nil, gravando: false)
        palco.desligar()
        for o in observadores { NotificationCenter.default.removeObserver(o) }
        observadores.removeAll()
        if !store.emDemo { DublagemSom.soltar() }
    }

    /// Foi para outra aba ou outra tela por cima: cancela o que estiver gravando.
    func interromper() {
        if modo == .conta || modo == .gravando { cancelar() }
        calar()
        palco.pausar()
    }

    private func observar() {
        guard observadores.isEmpty else { return }
        let c = NotificationCenter.default
        observadores.append(c.addObserver(forName: UIApplication.didEnterBackgroundNotification,
                                          object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.interromper() }
        })
        // Ligação, Siri ou outro app tomou o áudio.
        observadores.append(c.addObserver(forName: AVAudioSession.interruptionNotification,
                                          object: nil, queue: .main) { [weak self] n in
            let bruto = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard bruto == AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in self?.interromper() }
        })
    }

    // MARK: Escolher

    func escolher(_ id: String) {
        guard modo == nil else { return }
        sel = id
        aviso = ""
        mirar()
    }

    func proxima() {
        let l = minhas
        guard modo == nil, l.count > 1 else { return }
        let i = l.firstIndex { $0.id == sel } ?? -1
        escolher(l[(i + 1) % l.count].id)
    }

    /// Vídeo parado com a fala encostada na linha.
    private func mirar() {
        calar()
        palco.preso = nil
        palco.pausar()
        let t = max(0, (fala?.a ?? 0) - 0.05)
        if store.emDemo { palco.fixar(t) } else { palco.buscar(t) }
    }

    private func calar() {
        ouvindo?.voz.stop()
        ouvindo = nil
    }

    // MARK: Gravar

    /// O botão redondo: começa, cancela a contagem ou termina.
    func botaoGravar() {
        guard !store.emDemo else { return }
        switch modo {
        case .mic?, .envio?:
            return
        case .conta?:
            cancelar()
        case .gravando?:
            terminar()
        case nil:
            Task { await self.comecar() }
        }
    }

    private func comecar() async {
        guard modo == nil, let f = fala else { return }
        guard palco.pronto else { return }
        ouvirTask?.cancel()
        calar()
        palco.pausar()
        modo = .mic
        aviso = ""
        semPermissao = false
        guard await pedirMicrofone() else {
            modo = nil
            if vivo {
                semPermissao = true
                aviso = "O microfone está bloqueado para o OTA Cine. Libere nos Ajustes do iPhone e toque de novo."
            }
            return
        }
        guard vivo, modo == .mic else {
            modo = nil
            return
        }
        guard prepararGravador() else {
            largar()
            modo = nil
            DublagemSom.ouvir()
            aviso = "Não achei um microfone neste aparelho."
            return
        }
        amostras = []
        pediuPlay = false
        andou = false
        // O som da cena sairia no microfone.
        palco.player.isMuted = true
        palco.preso = f.a - 3
        palco.buscar(max(0, f.a - 3))
        inicio = CACurrentMediaTime()
        modo = .conta
    }

    private func pedirMicrofone() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
    }

    private func prepararGravador() -> Bool {
        do {
            try DublagemSom.gravar()
            guard AVAudioSession.sharedInstance().isInputAvailable, let u = DublagemArquivos.gravacao() else { return false }
            let g = try AVAudioRecorder(url: u, settings: [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100.0,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 96_000,
            ])
            g.isMeteringEnabled = true
            arquivo = u
            gravador = g
            return g.prepareToRecord()
        } catch {
            return false
        }
    }

    /// Para o gravador e joga fora o arquivo.
    private func largar() {
        gravador?.stop()
        gravador = nil
        if let arquivo { try? FileManager.default.removeItem(at: arquivo) }
        arquivo = nil
    }

    /// Tira a contagem e o selo, para o vídeo e devolve o som.
    private func limparPalco() {
        palco.preso = nil
        palco.mostrar(contagem: nil, gravando: false)
        palco.nivel(0)
        palco.pausar()
        palco.player.isMuted = false
    }

    private func cancelar() {
        largar()
        modo = nil
        limparPalco()
        mirar()
        DublagemSom.ouvir()
    }

    private func terminar() {
        guard modo == .gravando, let g = gravador, let f = fala, let u = arquivo else {
            cancelar()
            return
        }
        g.stop()
        gravador = nil
        arquivo = nil
        // O que o microfone ouviu num instante entra no arquivo um pouco depois.
        let atraso = AVAudioSession.sharedInstance().inputLatency
        let medido = (DublagemConta.mediana(amostras) ?? desdeInicial) - (atraso.isFinite ? atraso : 0)
        let desde = min(f.b - 0.05, max(f.a - 1.95, medido))
        modo = .envio
        limparPalco()
        mirar()
        DublagemSom.ouvir()
        aviso = "Guardando…"
        Task { await self.enviar(f, arquivo: u, desde: desde) }
    }

    private func enviar(_ f: DublagemFala, arquivo u: URL, desde: Double) async {
        defer { try? FileManager.default.removeItem(at: u) }
        var texto: String
        do {
            let audio = try Data(contentsOf: u)
            let nova = try await store.mandarVoz(cena: cena.id, fala: f.id, desde: desde, audio: audio)
            cena = nova
            texto = tudoGravado ? "Gravou todas as suas falas." : "Gravou. Ouça, ou toque de novo para refazer."
        } catch CasaAPIError.http(422, _) {
            texto = "Não ouvi nada. Chegue mais perto do microfone e grave de novo."
        } catch CasaAPIError.http(404, _) {
            texto = "Essa fala mudou. Volte e abra a cena de novo."
        } catch {
            texto = "Não consegui guardar. Grave de novo."
        }
        modo = nil
        if vivo {
            aviso = texto
            UIAccessibility.post(notification: .announcement, argument: texto)
        }
    }

    // MARK: A cada quadro

    private func quadro(_ t0: Double) {
        if modo == .conta || modo == .gravando {
            quadroGravando()
        } else if ouvindo != nil {
            quadroOuvindo(t0)
        }
    }

    private func quadroGravando() {
        guard let f = fala, let g = gravador else { return }
        if modo == .gravando && palco.acabou {
            terminar()
            return
        }
        let passou = CACurrentMediaTime() - inicio
        var t = f.a - 3 + passou
        if palco.rodando { andou = true }
        if andou {
            // O vídeo manda no tempo.
            t = palco.posicao
            palco.preso = nil
        } else {
            palco.preso = t
            if !pediuPlay && !palco.buscando && t >= palco.posicao {
                pediuPlay = true
                palco.player.play()
            }
        }
        palco.mostrar(tempo: t)
        // Não começou, ou parou no meio.
        let limite = andou ? f.b - f.a + 6 : 4.5
        if passou > limite {
            cancelar()
            aviso = "O vídeo não começou. Toque de novo."
            return
        }

        let falta = f.a - t
        if falta <= 0.5 && modo == .conta {
            // Liga um pouco antes, para a primeira sílaba não sumir.
            guard g.record() else {
                cancelar()
                aviso = "Não achei um microfone neste aparelho."
                return
            }
            desdeInicial = t
            modo = .gravando
        }
        palco.mostrar(contagem: falta > 0 ? max(1, min(3, Int(falta.rounded(.up)))) : nil, gravando: falta <= 0)

        guard modo == .gravando else { return }
        let gravado = g.currentTime
        if andou && gravado > 0.05 { amostras.append(palco.posicao - gravado) }
        g.updateMeters()
        let pico = pow(10, Double(g.peakPower(forChannel: 0)) / 20)
        palco.nivel(min(0.76, pico * 127 / 90))
        if t > f.b + 0.45 { terminar() }
    }

    private func quadroOuvindo(_ t: Double) {
        guard let o = ouvindo else { return }
        if palco.rodando && !o.tocou && t >= o.pos {
            let ponto = max(0, t - o.pos)
            if ponto < o.voz.duration {
                o.voz.currentTime = ponto
                o.voz.play()
            }
            ouvindo?.tocou = true
        }
        if t > o.fala.b + 0.7 || palco.acabou {
            palco.pausar()
            calar()
        }
    }

    // MARK: Ouvir e acertar o tempo

    func ouvir() {
        guard !store.emDemo, modo == nil, palco.pronto, let f = fala, let nome = f.voz else { return }
        calar()
        palco.pausar()
        ouvirTask?.cancel()
        let id = cena.id
        ouvirTask = Task {
            do {
                let u = try await store.arquivo(cena: id, nome: nome)
                guard !Task.isCancelled, self.vivo, self.modo == nil, self.sel == f.id else { return }
                DublagemSom.ouvir()
                let voz = try AVAudioPlayer(contentsOf: u)
                voz.prepareToPlay()
                let pos = f.desde + f.ajuste
                self.palco.player.isMuted = false
                self.palco.buscar(max(0, min(f.a - 0.6, pos)))
                self.ouvindo = Ouvindo(fala: f, pos: pos, voz: voz)
                self.palco.player.play()
            } catch {
                guard !Task.isCancelled, self.vivo else { return }
                self.calar()
                self.aviso = "Não consegui tocar a gravação."
            }
        }
    }

    /// "Mais cedo" / "Mais tarde": de 0,1 em 0,1 s, até 2 s; toca de novo para conferir.
    func ajustar(_ passo: Double) {
        guard modo == nil, let i = cena.falas.firstIndex(where: { $0.id == sel }), cena.falas[i].gravada else { return }
        let n = max(-2, min(2, DublagemConta.r2(cena.falas[i].ajuste + passo)))
        cena.falas[i].ajuste = n
        guard !store.emDemo else { return }
        let id = cena.id
        let fala = sel
        Task {
            do {
                try await store.ajustarVoz(cena: id, fala: fala, ajuste: n)
                if self.vivo && self.sel == fala { self.ouvir() }
            } catch {
                self.store.avisarErro(error)
            }
        }
    }
}

import SwiftUI

// "Quem fala o quê?" (`telaFalas` do site): personagens, quem faz cada voz, o texto e o tempo das
// falas. Salva sozinho 0,6 s depois de mexer, uma vez por vez.

@MainActor
final class DublagemRoteiro: ObservableObject {
    @Published private(set) var cena: DublagemCena
    /// Fala escolhida (mostra Começa/Termina).
    @Published var sel: String?
    @Published private(set) var aviso = ""
    /// Fala que o vídeo está passando.
    @Published private(set) var passando: String?
    /// "Gravar" / "Chamar e gravar" trabalhando.
    @Published private(set) var indo = false

    let palco = DublagemPalco()
    let eu: String?
    private let store: DublagemStore
    /// Id de cada fala no servidor (as novas ganham outro lá; aqui o id não muda, para o campo não perder o foco).
    private var idServidor: [String: String] = [:]
    private var ate: Double?
    private var espera: Task<Void, Never>?
    private var envio: Task<Void, Never>?
    private var sujo = false
    private var erro = false
    private var vivo = false

    init(cena: DublagemCena, store: DublagemStore) {
        self.cena = cena
        self.store = store
        self.eu = store.meuId
        palco.aCadaQuadro = { [weak self] t in self?.quadro(t) }
    }

    // MARK: Contas da tela

    var gente: [CasaPessoa] { store.gente }
    var tenho: Bool { !DublagemConta.minhasFalas(cena, eu).isEmpty }
    /// Tem fala de outra pessoa (ou de quem quiser).
    var outros: Bool {
        cena.personagens.contains { p in
            let deOutro = p.de == nil || !DublagemConta.mesmo(p.de?.id, eu)
            return deOutro && cena.falas.contains { $0.p == p.id }
        }
    }
    var rotuloIr: String {
        if outros && !cena.chamada { return tenho ? "Chamar e gravar" : "Chamar o elenco" }
        return tenho ? "Gravar" : "Ver a cena"
    }

    // MARK: Vida

    func entrar() {
        guard !vivo else { return }
        vivo = true
        if store.emDemo {
            sel = cena.falas.first?.id
            palco.fixar(max(0, (cena.falas.first?.a ?? 0) - 0.05))
            return
        }
        palco.ligar()
        guard !palco.pronto else { return }
        let id = cena.id
        Task {
            do {
                let u = try await store.arquivo(cena: id, nome: "cena.mp4")
                if self.vivo { self.palco.carregar(u) }
            } catch {
                self.palco.naoCarregou()
                if self.vivo { self.aviso = DublagemTexto.erro(error) }
            }
        }
    }

    func sair() {
        guard vivo else { return }
        vivo = false
        palco.desligar()
        // Saiu com algo por salvar: manda agora.
        if sujo { Task { _ = await self.salvarJa() } }
    }

    private func quadro(_ t: Double) {
        if let fim = ate, t > fim {
            ate = nil
            palco.pausar()
        }
        let f = palco.player.rate != 0 ? cena.falas.first { t >= $0.a && t < $0.b } : nil
        if passando != f?.id { passando = f?.id }
    }

    // MARK: Vídeo

    func tocar() {
        ate = nil
        palco.alternar()
    }

    func verTrecho(_ f: DublagemFala) {
        sel = f.id
        guard palco.pronto else { return }
        palco.buscar(max(0, f.a - 0.4))
        ate = f.b + 0.3
        palco.player.play()
    }

    // MARK: Mudar

    func mudarTitulo(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        cena.titulo = t.isEmpty ? DublagemTexto.semNome : String(t.prefix(60))
        mudou()
    }

    func mudarNome(_ id: String, _ s: String) {
        guard let i = cena.personagens.firstIndex(where: { $0.id == id }) else { return }
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        cena.personagens[i].nome = t.isEmpty ? "Personagem" : String(t.prefix(30))
        mudou()
    }

    func mudarQuem(_ id: String, _ p: CasaPessoa?) {
        guard let i = cena.personagens.firstIndex(where: { $0.id == id }) else { return }
        cena.personagens[i].de = p
        mudou()
    }

    /// Devolve o id do personagem novo.
    func maisPersonagem() -> String? {
        guard cena.personagens.count < DublagemConta.maxPersonagens else { return nil }
        let p = DublagemPersonagem(id: DublagemConta.novoId(), nome: "Personagem \(cena.personagens.count + 1)", de: nil)
        cena.personagens.append(p)
        mudou()
        return p.id
    }

    /// As falas de quem saiu passam para o primeiro que ficou.
    func tirarPersonagem(_ id: String) {
        let resto = cena.personagens.filter { $0.id != id }
        guard let primeiro = resto.first else { return }
        for i in cena.falas.indices where cena.falas[i].p == id { cena.falas[i].p = primeiro.id }
        cena.personagens = resto
        mudou()
    }

    func mudarTexto(_ id: String, _ s: String) {
        guard let i = cena.falas.firstIndex(where: { $0.id == id }) else { return }
        let t = String(DublagemConta.limpar(s).prefix(160))
        guard cena.falas[i].t != t else { return }
        cena.falas[i].t = t
        mudou()
    }

    func mudarPersonagem(_ id: String, _ p: String) {
        guard let i = cena.falas.firstIndex(where: { $0.id == id }), cena.falas[i].p != p else { return }
        cena.falas[i].p = p
        mudou()
    }

    func esticar(_ id: String, _ ponta: DublagemConta.Ponta, _ passo: Double) {
        guard let i = cena.falas.firstIndex(where: { $0.id == id }) else { return }
        let f = DublagemConta.esticar(cena.falas[i], ponta, passo, cena.dur)
        cena.falas[i] = f
        mudou()
        ate = nil
        palco.pausar()
        if !store.emDemo { palco.buscar(ponta == .comeco ? f.a : f.b) }
    }

    func tirarFala(_ id: String) {
        cena.falas.removeAll { $0.id == id }
        sel = nil
        mudou()
    }

    /// "Fala neste ponto": devolve o id da fala nova.
    func falaNova() -> String? {
        ate = nil
        palco.pausar()
        guard cena.falas.count < DublagemConta.maxFalas else {
            aviso = "Já são 16 falas, o máximo de uma cena."
            return nil
        }
        guard let p = cena.personagens.first,
              let v = DublagemConta.vaga(cena.falas, palco.t, cena.dur) else {
            aviso = "Já tem uma fala neste ponto."
            return nil
        }
        aviso = ""
        let f = DublagemFala(id: DublagemConta.novoId(), p: p.id, a: v.a, b: v.b, t: "")
        cena.falas = emOrdem(cena.falas + [f])
        sel = f.id
        mudou()
        return f.id
    }

    /// Pela hora de começar, sem trocar as que empatam.
    private func emOrdem(_ l: [DublagemFala]) -> [DublagemFala] {
        l.enumerated()
            .sorted { $0.element.a != $1.element.a ? $0.element.a < $1.element.a : $0.offset < $1.offset }
            .map { $0.element }
    }

    // MARK: Salvar

    private func mudou() {
        sujo = true
        espera?.cancel()
        guard !store.emDemo else { return }
        espera = Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if Task.isCancelled { return }
            _ = await self.salvarJa()
        }
    }

    /// Manda o que mudou, uma vez por vez. false = não salvou.
    private func salvarJa() async -> Bool {
        espera = nil
        while let e = envio { await e.value }
        guard sujo else { return !erro }
        sujo = false
        let t = Task { await self.mandar() }
        envio = t
        await t.value
        return !erro
    }

    private func mandar() async {
        // Zerado aqui dentro: quem espera por este envio já encontra o caminho livre.
        defer { envio = nil }
        let falas = emOrdem(cena.falas)
        let mandadas = falas.map { f in
            DublagemFala(id: idServidor[f.id] ?? f.id, p: f.p, a: f.a, b: f.b, t: f.t)
        }
        do {
            let r = try await store.editar(cena.id, titulo: cena.titulo, personagens: cena.personagens, falas: mandadas)
            erro = false
            if r.falas.count == falas.count {
                for (local, nova) in zip(falas, r.falas) {
                    idServidor[local.id] = nova.id
                    if let i = cena.falas.firstIndex(where: { $0.id == local.id }) {
                        cena.falas[i].gravada = nova.gravada
                        cena.falas[i].voz = nova.voz
                    }
                }
            }
            if aviso.hasPrefix("Não salvou") { aviso = "" }
        } catch {
            erro = true
            sujo = true
            aviso = "Não salvou. " + DublagemTexto.erro(error)
        }
    }

    // MARK: Seguir

    /// Salva, chama quem falta e devolve a tela seguinte (nil = ficou nesta).
    func seguir() async -> DublagemTela? {
        guard !store.emDemo, !indo else { return nil }
        palco.pausar()
        indo = true
        defer { indo = false }
        espera?.cancel()
        guard await salvarJa() else { return nil }
        if let f = cena.falas.first(where: { $0.t.trimmingCharacters(in: .whitespaces).isEmpty }) {
            sel = f.id
            aviso = "Falta escrever uma fala."
            return nil
        }
        if outros && !cena.chamada {
            do {
                try await store.chamar(cena.id)
            } catch {
                store.avisarErro(error)
                return nil
            }
            let nomes = DublagemConta.faltaVoz(cena)
                .compactMap { $0 }
                .filter { !DublagemConta.mesmo($0.id, eu) }
                .map { CasaTexto.nome($0.nome) }
            if nomes.isEmpty {
                store.avisar("Quem quiser já pode gravar.")
            } else {
                store.avisar(DublagemConta.juntar(nomes) + (nomes.count > 1 ? " vão ver" : " vai ver")
                             + " o convite no OTA Cine.")
            }
            cena.chamada = true
        }
        return tenho ? .gravar : .cena
    }
}

// MARK: - Tela

struct DublagemFalasView: View {
    let apagar: () -> Void

    @StateObject private var m: DublagemRoteiro
    @EnvironmentObject private var dublagem: DublagemStore
    @EnvironmentObject private var router: Router
    @FocusState private var foco: String?

    init(cena: DublagemCena, store: DublagemStore, apagar: @escaping () -> Void) {
        _m = StateObject(wrappedValue: DublagemRoteiro(cena: cena, store: store))
        self.apagar = apagar
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            cabecalho
                .padding(.horizontal, OTALayout.gutter)
                .padding(.bottom, 22)
            DublagemPalcoView(palco: m.palco, cena: m.cena, eu: m.eu, capa: dublagem.capa(m.cena),
                              aoTocar: { m.tocar() })
            DublagemFalasControles(palco: m.palco, tocar: { m.tocar() }, nova: {
                if let id = m.falaNova() { focar("f" + id) }
            })
            DublagemAviso(texto: m.aviso)
            VStack(alignment: .leading, spacing: 0) {
                campoNome
                personagens
                falas
                DublagemLink(titulo: "Apagar a cena", cor: .cinza, acao: apagar)
                    .padding(.top, 14)
                    .padding(.leading, 12)
            }
            .padding(.horizontal, OTALayout.gutter)
            .padding(.top, 16)
        }
        .onAppear { m.entrar() }
        .onDisappear { m.sair() }
        .dublagemForaDaTela { m.palco.pausar() }
        .onChange(of: foco) { _, novo in
            if let novo, novo.hasPrefix("f") { m.sel = String(novo.dropFirst()) }
        }
    }

    /// Espera a linha nova existir antes de pedir o teclado.
    private func focar(_ campo: String) {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 80_000_000)
            foco = campo
        }
    }

    // MARK: Partes

    private var cabecalho: some View {
        VStack(alignment: .leading, spacing: 0) {
            DublagemVolta(titulo: DublagemTexto.feitoEmCasa, destino: .dublagens)
            DublagemTitulo(titulo: "Quem fala o quê?",
                           sub: "\(m.cena.filme), a partir de \(OTAFormat.clock(m.cena.ini)). Escreva o que quiser em cada fala.")
            DublagemBotao(titulo: m.rotuloIr, glifo: .casa(.mic), estilo: .vermelho, cresce: true,
                          desligado: m.cena.falas.isEmpty || m.indo) {
                foco = nil
                let id = m.cena.id
                Task {
                    if let tela = await m.seguir() { router.push(.dublagem(id: id, tela: tela)) }
                }
            }
            .padding(.top, 16)
        }
    }

    private var campoNome: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Nome da cena")
                .font(.ui(15, .semibold))
                .foregroundStyle(Color.gelo)
                .accessibilityHidden(true)
            DublagemCampo(inicial: m.cena.titulo == DublagemTexto.semNome ? "" : m.cena.titulo,
                          dica: "Dê um nome", limite: 60, altura: 48) { m.mudarTitulo($0) }
                .focused($foco, equals: "nome")
                .accessibilityLabel("Nome da cena")
        }
        .padding(.bottom, 22)
    }

    private var personagens: some View {
        VStack(alignment: .leading, spacing: 8) {
            DublagemSubtitulo("Personagens")
            ForEach(Array(m.cena.personagens.enumerated()), id: \.element.id) { par in
                DublagemPersonagemLinha(numero: par.offset + 1, personagem: par.element, gente: m.gente, eu: m.eu,
                                        podeTirar: m.cena.personagens.count > 1, foco: $foco,
                                        nome: { m.mudarNome(par.element.id, $0) },
                                        quem: { m.mudarQuem(par.element.id, $0) },
                                        tirar: { m.tirarPersonagem(par.element.id) })
            }
            if m.cena.personagens.count < DublagemConta.maxPersonagens {
                DublagemLink(titulo: "Outro personagem", glifo: .ota(.plus)) {
                    if let id = m.maisPersonagem() { focar("p" + id) }
                }
            }
        }
        .padding(.bottom, 22)
    }

    private var falas: some View {
        VStack(alignment: .leading, spacing: 4) {
            DublagemSubtitulo("Falas")
                .padding(.bottom, 4)
            if m.cena.falas.isEmpty {
                Text("Não achei ninguém falando. Pare o vídeo onde a fala começa e toque em Fala neste ponto.")
                    .font(.ui(16))
                    .foregroundStyle(Color.cinza)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 16)
                    .padding(.horizontal, 12)
            }
            ForEach(Array(m.cena.falas.enumerated()), id: \.element.id) { par in
                DublagemFalaLinha(numero: par.offset + 1, fala: par.element, cena: m.cena,
                                  escolhida: m.sel == par.element.id, passando: m.passando == par.element.id,
                                  foco: $foco, m: m)
            }
        }
        .padding(.horizontal, -12)
    }
}

/// Os dois botões sob o vídeo (observam o palco: só eles redesenham ao tocar e pausar).
private struct DublagemFalasControles: View {
    @ObservedObject var palco: DublagemPalco
    let tocar: () -> Void
    let nova: () -> Void

    var body: some View {
        FlowLayout(spacing: 12, lineSpacing: 12, alignment: .center) {
            DublagemBotao(titulo: palco.tocando ? "Pausar" : "Ouvir a cena original",
                          glifo: .ota(palco.tocando ? .pause : .play), acao: tocar)
            DublagemBotao(titulo: "Fala neste ponto", glifo: .ota(.plus), acao: nova)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 18)
        .padding(.horizontal, OTALayout.gutter)
    }
}

struct DublagemSubtitulo: View {
    let texto: String

    init(_ texto: String) { self.texto = texto }

    var body: some View {
        Text(texto)
            .font(.ui(18, .bold))
            .tracking(-0.18)
            .foregroundStyle(Color.gelo)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Campo de uma linha que guarda o que está escrito e avisa a cada letra.
struct DublagemCampo: View {
    let dica: String
    let limite: Int
    var altura: CGFloat = 44
    var fundo: Color = .breu3
    let mudou: (String) -> Void

    @State private var texto: String

    init(inicial: String, dica: String, limite: Int, altura: CGFloat = 44, fundo: Color = .breu3,
         mudou: @escaping (String) -> Void) {
        self.dica = dica
        self.limite = limite
        self.altura = altura
        self.fundo = fundo
        self.mudou = mudou
        _texto = State(initialValue: inicial)
    }

    var body: some View {
        TextField("", text: $texto, prompt: Text(dica).foregroundColor(Color(hex: 0x94888C)))
            .font(.ui(16))
            .foregroundStyle(Color.gelo)
            .tint(Color.vermelho)
            .autocorrectionDisabled(true)
            .submitLabel(.done)
            .padding(.horizontal, 13)
            .frame(height: altura)
            .background(RoundedRectangle(cornerRadius: 10, style: .circular).fill(fundo))
            .onChange(of: texto) { _, novo in
                if novo.count > limite {
                    texto = String(novo.prefix(limite))
                    return
                }
                mudou(novo)
            }
    }
}

/// Nome do personagem, quem faz a voz e a lixeira.
private struct DublagemPersonagemLinha: View {
    let numero: Int
    let personagem: DublagemPersonagem
    let gente: [CasaPessoa]
    let eu: String?
    let podeTirar: Bool
    var foco: FocusState<String?>.Binding
    let nome: (String) -> Void
    let quem: (CasaPessoa?) -> Void
    let tirar: () -> Void

    var body: some View {
        HStack(spacing: 6) {
            DublagemCampo(inicial: personagem.nome, dica: "Personagem", limite: 30, mudou: nome)
                .focused(foco, equals: "p" + personagem.id)
                .accessibilityLabel("Nome do personagem \(numero)")
            Menu {
                Button("Quem quiser") { quem(nil) }
                ForEach(gente) { g in
                    Button(DublagemTexto.nome(g, eu: eu)) { quem(g) }
                }
            } label: {
                DublagemEscolha(texto: DublagemTexto.nome(personagem.de, eu: eu), altura: 44, cresce: true)
            }
            .accessibilityLabel("Quem faz a voz de " + personagem.nome)
            .accessibilityValue(DublagemTexto.nome(personagem.de, eu: eu))
            if podeTirar {
                DublagemMini(glifo: .casa(.lixo), rotulo: "Tirar " + personagem.nome, acao: tirar)
            }
        }
    }
}

/// Rótulo de um menu de escolha (`.dsel`).
private struct DublagemEscolha: View {
    let texto: String
    let altura: CGFloat
    var cresce = false

    var body: some View {
        HStack(spacing: 6) {
            Text(texto)
                .font(.ui(altura < 40 ? 14 : 16))
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
            if cresce { Spacer(minLength: 0) }
            OTAIcon(.chev, size: 13)
                .foregroundStyle(Color.cinza)
                .rotationEffect(.degrees(90))
        }
        .padding(.horizontal, altura < 40 ? 10 : 13)
        .frame(maxWidth: cresce ? .infinity : nil)
        .frame(height: altura)
        .background(RoundedRectangle(cornerRadius: 10, style: .circular).fill(Color.breu3))
        .contentShape(Rectangle())
    }
}

/// Uma fala: de quem é, o tempo, o texto e, escolhida, os botões de começo e fim.
@MainActor
private struct DublagemFalaLinha: View {
    let numero: Int
    let fala: DublagemFala
    let cena: DublagemCena
    let escolhida: Bool
    let passando: Bool
    var foco: FocusState<String?>.Binding
    let m: DublagemRoteiro

    @State private var texto: String

    init(numero: Int, fala: DublagemFala, cena: DublagemCena, escolhida: Bool, passando: Bool,
         foco: FocusState<String?>.Binding, m: DublagemRoteiro) {
        self.numero = numero
        self.fala = fala
        self.cena = cena
        self.escolhida = escolhida
        self.passando = passando
        self.foco = foco
        self.m = m
        _texto = State(initialValue: fala.t)
    }

    private var fundo: Color {
        if passando { return Color.otaFill }
        return escolhida ? Color.breu3 : Color.clear
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            DublagemAvatar(pessoa: cena.personagem(fala.p)?.de)
            VStack(alignment: .leading, spacing: 2) {
                linhaDeCima
                campo
                if escolhida { tempos }
            }
            Button {
                m.verTrecho(fala)
            } label: {
                OTAIcon(.play, size: 19)
                    .foregroundStyle(Color.gelo)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.otaFill))
                    .contentShape(Circle())
            }
            .buttonStyle(.pressRound)
            .accessibilityLabel("Ver o trecho da fala \(numero)")
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .circular).fill(fundo))
        .contentShape(Rectangle())
        .onTapGesture { m.sel = fala.id }
    }

    private var linhaDeCima: some View {
        HStack(spacing: 10) {
            if cena.personagens.count > 1 {
                Menu {
                    ForEach(cena.personagens) { p in
                        Button(p.nome) { m.mudarPersonagem(fala.id, p.id) }
                    }
                } label: {
                    DublagemEscolha(texto: cena.personagem(fala.p)?.nome ?? "", altura: 32)
                }
                .accessibilityLabel("Personagem da fala \(numero)")
                .accessibilityValue(cena.personagem(fala.p)?.nome ?? "")
            }
            Text(DublagemTexto.tempo(fala))
                .font(.ui(13))
                .foregroundStyle(Color.cinza)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var campo: some View {
        VStack(spacing: 0) {
            TextField("", text: $texto, prompt: Text("O que se diz aqui?").foregroundColor(Color(hex: 0x94888C)),
                      axis: .vertical)
                .font(.ui(16))
                .foregroundStyle(Color.gelo)
                .tint(Color.vermelho)
                .lineLimit(1...4)
                .focused(foco, equals: "f" + fala.id)
                .padding(.vertical, 7)
                .accessibilityLabel("Texto da fala \(numero)")
                .onChange(of: texto) { _, novo in
                    // Enter fecha o teclado (a fala é uma linha só).
                    if novo.contains("\n") {
                        texto = novo.replacingOccurrences(of: "\n", with: "")
                        foco.wrappedValue = nil
                        return
                    }
                    if novo.count > 160 {
                        texto = String(novo.prefix(160))
                        return
                    }
                    m.mudarTexto(fala.id, novo)
                }
            Rectangle()
                .fill(Color.linha)
                .frame(height: 1)
        }
    }

    private var tempos: some View {
        FlowLayout(spacing: 10, lineSpacing: 0) {
            ponta("Começa", DublagemConta.seg(fala.a), menos: "Começar antes", mais: "Começar depois", .comeco)
            ponta("Termina", DublagemConta.seg(fala.b), menos: "Terminar antes", mais: "Terminar depois", .fim)
            DublagemMini(glifo: .casa(.lixo), rotulo: "Tirar a fala \(numero)") { m.tirarFala(fala.id) }
        }
        .padding(.top, 4)
    }

    private func ponta(_ titulo: String, _ valor: String, menos: String, mais: String,
                       _ p: DublagemConta.Ponta) -> some View {
        HStack(spacing: 0) {
            Text(titulo)
                .foregroundStyle(Color.cinza)
            DublagemMini(glifo: .casa(.menos), rotulo: menos) { m.esticar(fala.id, p, -0.1) }
            Text(valor)
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundStyle(Color.gelo)
                .frame(minWidth: 44)
            DublagemMini(glifo: .ota(.plus), rotulo: mais) { m.esticar(fala.id, p, 0.1) }
        }
        .font(.ui(13))
        .fixedSize()
    }
}

import SwiftUI
import UIKit

// Telas da Sessão a dois (spec/recursos.md §2.5): o botão "Assistir com…" do Detalhe, a folha
// com as pessoas, a faixa do convite na Início, a faixa "Sessões abertas" (§2.7), a sala de
// espera com a contagem e os chips/pílulas por cima do player.

// MARK: - Avatar de iniciais

/// Círculo com a inicial (ou as duas iniciais) do nome, como o avatar da barra do topo.
struct SessaoAvatar: View {
    let nome: String
    var size: CGFloat = 44
    /// Quem é o próprio usuário: vermelho da marca; a outra pessoa: vidro claro.
    var destaque = false

    static func iniciais(_ nome: String) -> String {
        let partes = nome.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "_" })
        let letras = partes.prefix(2).compactMap { $0.first }.map { String($0).uppercased() }
        if letras.isEmpty { return "?" }
        return letras.joined()
    }

    var body: some View {
        ZStack {
            Circle().fill(destaque ? Color.vermelho : Color.otaFill2)
            Circle().strokeBorder(Color.linha, lineWidth: 1)
            Text(Self.iniciais(nome))
                .font(.ui(size * 0.4, .bold))
                .foregroundStyle(Color.gelo)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Botão "Assistir com…" (Detalhe, §2.5.1)

/// O mesmo círculo de 50 do ＋ e do olho, com o ícone de duas pessoas.
struct SessaoAssistirComButton: View {
    let item: BaseItem

    @EnvironmentObject private var sessao: SessaoStore
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(item: BaseItem) {
        self.item = item
    }

    var body: some View {
        Button {
            sessao.assistirCom(item)
        } label: {
            ZStack {
                if reduceTransparency {
                    Circle().fill(Color(rgba: 60, 52, 55, 0.9))
                } else {
                    BackdropBlur(radius: 16, saturation: 1.5).clipShape(Circle())
                    Circle().fill(Color(rgba: 238, 240, 248, 0.17))
                }
                if sessao.ocupado {
                    ProgressView()
                        .tint(Color.gelo)
                } else {
                    OTAIcon(.people, size: 24, strokeWidth: 2.2)
                }
            }
            .foregroundStyle(Color.gelo)
            .frame(width: 50, height: 50)
            .contentShape(Circle())
        }
        .buttonStyle(.pressRound)
        .disabled(sessao.ocupado)
        .accessibilityLabel(SessaoTexto.assistirCom)
    }
}

// MARK: - Folha "Assistir com…" (§2.5.1)

/// As pessoas da casa (`pessoas` do pacote inicial), escolha múltipla (§2.8): tocar marca/desmarca
/// (✓ no avatar, até 3); "Chamar Vi e Mãe" cria a sessão e manda um convite por pessoa.
struct SessaoPessoasSheet: View {
    let item: BaseItem

    @EnvironmentObject private var sessao: SessaoStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var nomesEscolhidos: [String] {
        sessao.escolhidas.map { SessaoTexto.nome($0.nome) }
    }

    private var lotado: Bool { sessao.escolhidas.count >= SessaoLimite.convidados }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(SessaoTexto.assistirCom)
                .font(.ui(20, .bold))
                .tracking(-0.24)
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 28)
                .padding(.horizontal, OTALayout.gutter)
            Text(item.fullName)
                .font(.ui(15, .semibold))
                .foregroundStyle(Color.cinza)
                .lineLimit(1)
                .padding(.top, 4)
                .padding(.horizontal, OTALayout.gutter)

            ScrollView {
                VStack(spacing: 0) {
                    ForEach(sessao.pessoas) { pessoa in
                        let marcada = sessao.escolhidas.contains { $0.id == pessoa.id }
                        let apagada = lotado && !marcada
                        Button {
                            sessao.alternarEscolha(pessoa)
                        } label: {
                            HStack(spacing: 14) {
                                ZStack(alignment: .bottomTrailing) {
                                    SessaoAvatar(nome: pessoa.nome, size: 44, destaque: marcada)
                                    if marcada {
                                        ZStack {
                                            Circle().fill(Color.gelo)
                                            OTAIcon(.check, size: 11, strokeWidth: 3)
                                                .foregroundStyle(Color.black)
                                        }
                                        .frame(width: 18, height: 18)
                                        .offset(x: 3, y: 3)
                                        .transition(.scale.combined(with: .opacity))
                                        .accessibilityHidden(true)
                                    }
                                }
                                Text(SessaoTexto.nome(pessoa.nome))
                                    .font(.ui(17, .semibold))
                                    .foregroundStyle(Color.gelo)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, OTALayout.gutter)
                            .frame(minHeight: 64)
                            .contentShape(Rectangle())
                            .opacity(apagada ? 0.35 : 1)
                        }
                        .buttonStyle(.pressBtn)
                        .disabled(apagada)
                        .animation(reduceMotion ? nil : .otaSpring(0.35), value: marcada)
                        .accessibilityLabel(SessaoTexto.nome(pessoa.nome))
                        .accessibilityAddTraits(marcada ? .isSelected : [])
                        if pessoa.id != sessao.pessoas.last?.id {
                            Rectangle()
                                .fill(Color.linha)
                                .frame(height: 1)
                                .padding(.leading, OTALayout.gutter + 58)
                        }
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 12)
            }

            rodape
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu2.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
    }

    /// "Até 4 pessoas por sessão." (com 3 marcadas) e o botão "Chamar …".
    private var rodape: some View {
        let nomes = nomesEscolhidos
        let vazio = nomes.isEmpty
        return VStack(spacing: 12) {
            if lotado {
                Text(SessaoTexto.ateQuatro)
                    .font(.ui(13, .medium))
                    .foregroundStyle(Color.cinza)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .transition(.opacity)
            }
            Button {
                sessao.chamarEscolhidas(para: item)
            } label: {
                Text(SessaoTexto.chamar(nomes))
                    .font(.ui(17, .bold))
                    .foregroundStyle(Color.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(
                        RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular).fill(Color.gelo)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular))
                    .opacity(vazio ? 0.4 : 1)
            }
            .buttonStyle(.pressBtn)
            .disabled(vazio || sessao.ocupado)
        }
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, 8)
        .padding(.bottom, 16)
        .animation(reduceMotion ? nil : .otaEase(0.25), value: lotado)
    }
}

// MARK: - Faixa do convite (Início, §2.5.2)

/// "Ota te chamou para ver Duna": pôster pequeno, Entrar e Agora não. Fica no alto da Início,
/// logo abaixo da barra do topo.
struct SessaoConviteBanner: View {
    @EnvironmentObject private var sessao: SessaoStore
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .top) {
            if let convite = sessao.convites.first, sessao.fase == .inativa {
                card(convite)
                    .id(convite.id)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, metrics.safeTop + 58 + 8)
        .padding(.horizontal, OTALayout.gutter)
        .frame(maxWidth: .infinity, alignment: .top)
        .animation(reduceMotion ? Animation.easeOut(duration: 0.2) : Animation.otaEase(0.42), value: sessao.convites.first?.id)
    }

    private func texto(_ c: CasaConvite) -> String {
        let nome = SessaoTexto.nome(c.de?.nome)
        return nome.isEmpty ? SessaoTexto.chamouAlguem(c.titulo) : SessaoTexto.chamou(nome, c.titulo)
    }

    private func card(_ c: CasaConvite) -> some View {
        let item = library.movie(id: c.itemId)
        let poster = item.flatMap { session.client?.primaryURL($0, maxWidth: 160) }
        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .circular).fill(Color.breu3)
                RemoteImage(url: poster)
            }
            .frame(width: 44, height: 66)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .circular))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 10) {
                Text(texto(c))
                    .font(.ui(15, .semibold))
                    .foregroundStyle(Color.gelo)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button {
                        sessao.entrar(c)
                    } label: {
                        Text(SessaoTexto.entrar)
                            .font(.ui(15, .bold))
                            .foregroundStyle(Color.black)
                            .padding(.horizontal, 18)
                            .frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: 10, style: .circular).fill(Color.gelo))
                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .circular))
                    }
                    .buttonStyle(.pressBtn)
                    .disabled(sessao.ocupado)
                    Button {
                        sessao.recusar(c)
                    } label: {
                        Text(SessaoTexto.agoraNao)
                            .font(.ui(15, .semibold))
                            .foregroundStyle(Color.gelo)
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .background(RoundedRectangle(cornerRadius: 10, style: .circular).fill(Color.otaFill))
                            .contentShape(RoundedRectangle(cornerRadius: 10, style: .circular))
                    }
                    .buttonStyle(.pressBtn)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .otaPanel(cornerRadius: 16)
        .accessibilityElement(children: .contain)
        .onAppear {
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: texto(c))
            }
        }
    }
}

// MARK: - "Sessões abertas" (Início sem a API, §2.7)

/// Cartão largo de um grupo do `GET /SyncPlay/List`: nome do grupo e quem está nele.
struct SessaoGrupoCard: View {
    let grupo: SyncPlayGroup
    let width: CGFloat

    @EnvironmentObject private var sessao: SessaoStore

    /// §2.8: um grupo com 4 pessoas mostra "Cheia" e não deixa entrar.
    private var cheia: Bool { SessaoLimite.contar(grupo.participants) >= SessaoLimite.pessoas }

    var body: some View {
        if cheia {
            cartao
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(grupo.name), \(SessaoTexto.cheia)")
        } else {
            Button {
                sessao.entrarGrupo(grupo)
            } label: {
                cartao
            }
            .buttonStyle(.pressTile)
            .disabled(sessao.ocupado)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(grupo.name)
            .accessibilityHint(SessaoTexto.entrar)
            .accessibilityAddTraits(.isButton)
        }
    }

    private var cartao: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: -10) {
                ForEach(Array(grupo.participants.prefix(SessaoLimite.pessoas).enumerated()), id: \.offset) { _, nome in
                    SessaoAvatar(nome: nome, size: 34)
                }
                if cheia {
                    Spacer(minLength: 0)
                    Text(SessaoTexto.cheia)
                        .font(.ui(13, .semibold))
                        .foregroundStyle(Color.gelo82)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Capsule().fill(Color.otaFill2))
                        .padding(.leading, 10)
                }
            }
            Spacer(minLength: 0)
            Text(grupo.name)
                .font(.ui(15, .bold))
                .foregroundStyle(Color.gelo)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Text(grupo.participants.map { SessaoTexto.nome($0) }.joined(separator: ", "))
                .font(.ui(13, .medium))
                .foregroundStyle(Color.cinza)
                .lineLimit(1)
        }
        .padding(14)
        .frame(width: width, height: width * 9 / 16, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular).fill(Color.breu3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular)
                .strokeBorder(Color.linha, lineWidth: 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular))
    }
}

// MARK: - Sala de espera (§2.5.3)

/// Tela cheia escura com o fundo do filme desfocado, o título, os avatares (até 4, §2.8; o de
/// quem ainda não entrou apagado), "Pronto?" e a contagem 3, 2, 1. "Sair" no canto.
struct SessaoSalaView: View {
    @EnvironmentObject private var sessao: SessaoStore
    @EnvironmentObject private var session: SessionStore
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var numeroEscala: CGFloat = 1

    var body: some View {
        ZStack {
            fundo

            VStack(spacing: 0) {
                Spacer(minLength: 0)
                Text(sessao.titulo)
                    .font(.ui(28, .bold))
                    .tracking(-0.3)
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .padding(.horizontal, OTALayout.gutter + 8)
                    .accessibilityAddTraits(.isHeader)

                avatares
                    .padding(.top, 32)

                status
                    .padding(.top, 16)
                    .frame(minHeight: 22)

                botaoPronto
                    .padding(.top, 28)
                    .frame(minHeight: 50 + 28)

                Spacer(minLength: 0)
            }
            .opacity(sessao.contagem == nil ? 1 : 0.18)
            .animation(reduceMotion ? nil : .otaEase(0.3), value: sessao.contagem == nil)

            if let n = sessao.contagem {
                Text(String(n))
                    .font(.system(size: 160, weight: .heavy, design: .default))
                    .monospacedDigit()
                    .foregroundStyle(Color.gelo)
                    .shadow(color: Color.black.opacity(0.5), radius: 20, x: 0, y: 8)
                    .scaleEffect(numeroEscala)
                    .id(n)
                    .transition(.opacity)
                    .accessibilityLabel(String(n))
            }

            botaoSair
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, metrics.safeTop + 10)
                .padding(.trailing, max(16, metrics.safe.trailing))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .onChange(of: sessao.contagem) { _, n in
            guard n != nil, !reduceMotion else {
                numeroEscala = 1
                return
            }
            numeroEscala = 1.35
            withAnimation(.otaSpring(0.45)) { numeroEscala = 1 }
        }
    }

    private var fundo: some View {
        ZStack {
            Color.breu
            if let item = sessao.item, let url = session.client?.wideURL(item, maxWidth: 1280) {
                RemoteImage(url: url)
                    .blur(radius: 28)
                    .scaleEffect(1.15)
                    .opacity(0.55)
                    .accessibilityHidden(true)
            }
            LinearGradient(colors: [Color.breu.opacity(0.55), Color.breu.opacity(0.92)],
                           startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// Eu e cada pessoa chamada ou presente (até 4, §2.8); quem ainda não entrou fica apagado.
    /// Sem ninguém conhecido, um avatar apagado sem nome (como antes, a dois).
    private var avatares: some View {
        let eu = session.userName
        let outros = sessao.pessoasSala
        let grande = outros.count <= 1
        let tamanho: CGFloat = grande ? 84 : 64
        return HStack(spacing: grande ? 28 : 18) {
            pessoa(nome: eu, destaque: true, pronto: sessao.euPronto, apagado: false, tamanho: tamanho)
            if outros.isEmpty {
                pessoa(nome: "", destaque: false, pronto: false, apagado: true, tamanho: tamanho)
            } else {
                ForEach(outros) { p in
                    pessoa(nome: p.nome, destaque: false, pronto: p.pronto, apagado: !p.presente, tamanho: tamanho)
                }
            }
        }
        .padding(.horizontal, OTALayout.gutter)
    }

    private func pessoa(nome: String, destaque: Bool, pronto: Bool, apagado: Bool, tamanho: CGFloat) -> some View {
        VStack(spacing: 10) {
            ZStack(alignment: .bottomTrailing) {
                SessaoAvatar(nome: nome, size: tamanho, destaque: destaque)
                if pronto && !apagado {
                    ZStack {
                        Circle().fill(Color.gelo)
                        OTAIcon(.check, size: 16, strokeWidth: 3)
                            .foregroundStyle(Color.black)
                    }
                    .frame(width: 26, height: 26)
                    .offset(x: 2, y: 2)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            Text(SessaoTexto.nome(nome))
                .font(.ui(15, .semibold))
                .foregroundStyle(Color.gelo82)
                .lineLimit(1)
        }
        .opacity(apagado ? 0.35 : 1)
        .animation(reduceMotion ? nil : .otaEase(0.35), value: apagado)
        .animation(reduceMotion ? nil : .otaSpring(0.35), value: pronto)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SessaoTexto.nome(nome))
    }

    @ViewBuilder
    private var status: some View {
        if let texto = sessao.textoSala {
            Text(texto)
                .font(.ui(15, .medium))
                .foregroundStyle(Color.cinza)
                .multilineTextAlignment(.center)
                .padding(.horizontal, OTALayout.gutter)
                .accessibilityAddTraits(.updatesFrequently)
        } else {
            Color.clear.frame(height: 1).accessibilityHidden(true)
        }
    }

    @ViewBuilder
    private var botaoPronto: some View {
        // Sem a API não há pronto nem contagem (§2.7): quem criou começa assim que o outro entra.
        if sessao.mostraPronto {
            Button {
                sessao.marcarPronto()
            } label: {
                Text(sessao.euPronto ? SessaoTexto.prontoOk : SessaoTexto.pronto)
                    .font(.ui(17, .bold))
                    .foregroundStyle(sessao.euPronto ? Color.gelo : Color.black)
                    .frame(width: 200, height: 50)
                    .background(
                        RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular)
                            .fill(sessao.euPronto ? Color.vermelho : Color.gelo)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular))
            }
            .buttonStyle(.pressBtn)
            .disabled(sessao.euPronto || sessao.contagem != nil)
            .accessibilityAddTraits(sessao.euPronto ? .isSelected : [])
            .transition(.opacity)
        } else {
            Color.clear.frame(height: 1).accessibilityHidden(true)
        }
    }

    private var botaoSair: some View {
        Button {
            sessao.sair()
        } label: {
            Text(SessaoTexto.sair)
                .font(.ui(15, .semibold))
                .foregroundStyle(Color.gelo)
                .padding(.horizontal, 18)
                .frame(height: 40)
                .background(PlayerGlass(shape: Capsule(), tint: Color(rgba: 36, 32, 33, 0.55)))
                .contentShape(Capsule())
        }
        .buttonStyle(.pressPill)
    }
}

// MARK: - Por cima do player (§2.5.4)

/// Chip "Juntos com Vi e Mãe" (§2.8; ponto verde; cinza se alguém caiu; some junto com os
/// controles, menos quando alguém caiu), avisos discretos
/// ("Vi pausou · pipoca", "Esperando Vi e Mãe carregarem…", "Reconectando…") e, por 5 s depois de
/// pausar, as pílulas Pipoca / Banheiro / Volto já acima da barra de baixo.
struct SessaoPlayerOverlay: View {
    @ObservedObject var model: PlayerModel
    let layout: PlayerLayout

    @EnvironmentObject private var sessao: SessaoStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Verde do "online" (o mesmo do iOS).
    private static let verde = Color(rgba: 52, 199, 89, 1)

    var body: some View {
        let nomes = sessao.juntosNomes
        ZStack {
            VStack(spacing: 8) {
                chip {
                    Circle()
                        .fill(sessao.parceiroOnline ? Self.verde : Color.cinza)
                        .frame(width: 8, height: 8)
                    Text(SessaoTexto.juntos(nomes))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(SessaoTexto.juntos(nomes))
                .opacity(model.controlsVisible || !sessao.parceiroOnline ? 1 : 0)
                .animation(reduceMotion ? nil : .cssEase(0.35), value: model.controlsVisible)

                if sessao.reconectando {
                    chip { Text(SessaoTexto.reconectando) }
                        .transition(.opacity)
                } else if !sessao.carregando.isEmpty {
                    chip { Text(SessaoTexto.esperandoCarregar(sessao.carregando)) }
                        .transition(.opacity)
                } else if let aviso = sessao.pausaAviso {
                    chip { Text(SessaoTexto.pausou(SessaoTexto.nome(aviso.nome), motivo: aviso.motivo)) }
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, layout.topPadding + 50 + 10)
            .allowsHitTesting(false)

            if sessao.mostraMotivos {
                HStack(spacing: 10) {
                    ForEach(SessaoTexto.motivos, id: \.motivo) { m in
                        Button {
                            sessao.escolherMotivo(m.motivo)
                        } label: {
                            Text(m.rotulo)
                                .font(.ui(15, .semibold))
                                .foregroundStyle(Color.gelo)
                                .padding(.horizontal, 18)
                                .frame(height: 40)
                                .background(PlayerGlass(shape: Capsule(), tint: Color(rgba: 36, 32, 33, 0.55)))
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.pressPill)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, layout.bottomPadding + 104)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .otaEase(0.3), value: sessao.mostraMotivos)
        .animation(reduceMotion ? nil : .cssEase(0.25), value: sessao.pausaAviso)
        .animation(reduceMotion ? nil : .cssEase(0.25), value: sessao.carregando)
        .animation(reduceMotion ? nil : .cssEase(0.25), value: sessao.reconectando)
        .onChange(of: sessao.pausaAviso) { _, aviso in
            guard let aviso, UIAccessibility.isVoiceOverRunning else { return }
            UIAccessibility.post(notification: .announcement,
                                 argument: SessaoTexto.pausou(SessaoTexto.nome(aviso.nome), motivo: aviso.motivo))
        }
        .onChange(of: sessao.carregando) { _, nomes in
            guard !nomes.isEmpty, UIAccessibility.isVoiceOverRunning else { return }
            UIAccessibility.post(notification: .announcement,
                                 argument: SessaoTexto.esperandoCarregar(nomes))
        }
    }

    private func chip<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 7) {
            content()
        }
        .font(.ui(13, .semibold))
        .foregroundStyle(Color.gelo)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(PlayerGlass(shape: Capsule(), tint: Color(rgba: 36, 32, 33, 0.55)))
    }
}

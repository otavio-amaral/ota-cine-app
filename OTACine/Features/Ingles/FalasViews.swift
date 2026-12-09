import SwiftUI

// Tela "Caderno de falas" (spec/recursos.md §6), aberta pelo menu do avatar: as falas
// guardadas por filme, a mais nova primeiro. Tocar abre o player 3 s antes da fala;
// deslizar para a esquerda mostra "Apagar" (com "Desfazer" no toast).

struct FalasView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var playback: PlaybackLauncher
    @EnvironmentObject private var toasts: ToastCenter
    @Environment(\.metrics) private var metrics

    @State private var grupos: [FalasGrupo] = []
    /// A fala com o "Apagar" à mostra (uma por vez).
    @State private var aberta: String?

    private var uid: String? { OTAText.nonEmpty(session.user?.id) }
    private var total: Int { grupos.reduce(0) { $0 + $1.falas.count } }

    var body: some View {
        OTAScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreensPageHeader(title: FalasTexto.titulo,
                                  subtitle: total > 0 ? FalasTexto.falas(total) : nil)
                    .padding(.top, metrics.pageTopPadding)

                if grupos.isEmpty {
                    ScreensNoResults(title: FalasTexto.vazio,
                                     message: FalasTexto.vazioTexto,
                                     topPadding: 24,
                                     buttonTitle: CasaTexto.escolherFilme,
                                     action: { router.goHome() })
                } else {
                    VStack(alignment: .leading, spacing: 30) {
                        ForEach(grupos) { g in
                            FalasFilmeView(grupo: g,
                                           filme: filme(de: g),
                                           aberta: $aberta,
                                           onPlay: { f in tocar(f, grupo: g) },
                                           onApagar: { f in apagar(f) })
                        }
                    }
                    .frame(maxWidth: 920, alignment: .leading)
                    .padding(.horizontal, OTALayout.gutter)
                }

                OTAFooter()
                Color.clear.frame(height: metrics.contentBottomPadding)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .otaPageFadeIn()
        }
        .onAppear { recarregar() }
        .onReceive(NotificationCenter.default.publisher(for: FalasLocal.mudou)) { _ in
            recarregar()
        }
        .task {
            await library.ensureLoaded()
        }
    }

    private func recarregar() {
        guard let uid else {
            grupos = []
            return
        }
        grupos = FalasConta.porFilme(FalasLocal.lista(uid))
        if let a = aberta, !grupos.contains(where: { g in g.falas.contains { $0.id == a } }) {
            aberta = nil
        }
    }

    /// O filme da biblioteca (pela chave, senão pelo itemId).
    private func filme(de g: FalasGrupo) -> BaseItem? {
        if !g.itemId.isEmpty, let m = library.movie(id: g.itemId) { return m }
        return library.movies.first { $0.movieKey == g.chave }
    }

    private func tocar(_ f: Fala, grupo g: FalasGrupo) {
        aberta = nil
        let id = filme(de: g)?.id ?? g.itemId
        guard !id.isEmpty else { return }
        playback.play(itemId: id, start: max(0, InglesConta.r1(f.t - 3)))
    }

    private func apagar(_ f: Fala) {
        guard let uid else { return }
        aberta = nil
        FalasLocal.apagar(f, uid: uid)
        let gone = f
        toasts.show(FalasTexto.apagada) {
            FalasLocal.guardar(gone, uid: uid)
        }
    }
}

/// Um filme do caderno: cartaz 46 (2:3), título (abre o Detalhe), "3 falas · 2004" e as falas.
struct FalasFilmeView: View {
    let grupo: FalasGrupo
    let filme: BaseItem?
    @Binding var aberta: String?
    let onPlay: (Fala) -> Void
    let onApagar: (Fala) -> Void

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var router: Router

    private var titulo: String {
        filme?.name ?? OTAText.nonEmpty(grupo.titulo) ?? FalasTexto.filme
    }

    private var meta: String {
        var s = FalasTexto.falas(grupo.falas.count)
        if let y = filme?.productionYear, y != 0 { s += " · \(y)" }
        return s
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                if let filme {
                    ZStack {
                        Color.breu3
                        RemoteImage(url: session.client?.primaryURL(filme, maxWidth: 160))
                    }
                    .frame(width: 46, height: 69)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .circular))
                    .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Button {
                        let id = filme?.id ?? grupo.itemId
                        if !id.isEmpty { router.openMovie(id) }
                    } label: {
                        Text(OTAText.nobrName(titulo))
                            .font(.ui(19, .bold))
                            .tracking(-0.19)
                            .foregroundStyle(Color.gelo)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.pressLink)
                    .accessibilityAddTraits(.isHeader)
                    Text(meta)
                        .font(.ui(13, .semibold))
                        .foregroundStyle(Color.cinza)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(grupo.falas) { f in
                    FalaLinha(fala: f, aberta: $aberta,
                              onPlay: { onPlay(f) },
                              onApagar: { onApagar(f) })
                }
            }
        }
    }
}

/// Uma fala: "1:12:03" em mono e o texto, num cartão de raio 14 com borda --linha.
/// Deslizar para a esquerda mostra "Apagar" atrás do cartão.
struct FalaLinha: View {
    let fala: Fala
    @Binding var aberta: String?
    let onPlay: () -> Void
    let onApagar: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrasto: CGFloat = 0
    @State private var arrastando = false
    /// Largura da coluna do tempo (acompanha o tamanho de texto do sistema).
    @ScaledMetric(relativeTo: .footnote) private var colunaTempo: CGFloat = 60

    private let largura: CGFloat = 88
    private var revelada: Bool { aberta == fala.id }

    var body: some View {
        let base: CGFloat = revelada ? -largura : 0
        let offset = min(0, max(-largura * 1.4, base + arrasto))
        let shape = RoundedRectangle(cornerRadius: 14, style: .circular)
        ZStack(alignment: .trailing) {
            Button(action: onApagar) {
                VStack(spacing: 4) {
                    PlayerCasaIcone(forma: .x, size: 18)
                    Text(FalasTexto.apagar)
                        .font(.ui(13, .semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(Color.gelo)
                .frame(width: largura)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressNone)
            .background(shape.fill(Color.vermelho))
            .opacity(offset < -1 ? 1 : 0)
            .allowsHitTesting(revelada)
            .accessibilityHidden(true)

            Button {
                if revelada {
                    fechar()
                } else {
                    onPlay()
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    // Coluna fixa (cabe "1:12:03"): os textos das falas começam todos na mesma linha.
                    Text(OTAFormat.clock(fala.t))
                        .font(.mono(13, .medium))
                        .tracking(13 * 0.02)
                        .monospacedDigit()
                        .foregroundStyle(Color.gelo.opacity(0.7))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: colunaTempo, alignment: .leading)
                    Text(fala.texto)
                        .font(.ui(16))
                        .foregroundStyle(Color.gelo)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 13)
                .padding(.horizontal, 16)
                .background(
                    ZStack {
                        shape.fill(Color.breu)
                        shape.fill(Color(rgba: 30, 23, 25, 0.55))
                        shape.strokeBorder(Color.linha, lineWidth: 1)
                    }
                )
                .contentShape(shape)
            }
            .buttonStyle(.pressLink)
            .offset(x: offset)
            .accessibilityLabel(OTAFormat.clock(fala.t) + ", " + fala.texto)
            .accessibilityHint(FalasTexto.assistirDaqui)
            .accessibilityAction(named: Text(FalasTexto.apagar)) { onApagar() }
        }
        .fixedSize(horizontal: false, vertical: true)
        .simultaneousGesture(
            DragGesture(minimumDistance: 20)
                .onChanged { v in
                    if !arrastando {
                        // Só o arrasto de lado (a rolagem da página continua livre).
                        guard abs(v.translation.width) > abs(v.translation.height) else { return }
                        arrastando = true
                        if aberta != nil && !revelada { aberta = nil }
                    }
                    arrasto = v.translation.width
                }
                .onEnded { v in
                    guard arrastando else { return }
                    arrastando = false
                    let fim = (revelada ? -largura : 0) + v.predictedEndTranslation.width
                    let abrir = fim < -largura / 2
                    let novo: String?
                    if abrir {
                        novo = fala.id
                    } else if revelada {
                        novo = nil
                    } else {
                        novo = aberta
                    }
                    let mudar = {
                        arrasto = 0
                        aberta = novo
                    }
                    if reduceMotion {
                        mudar()
                    } else {
                        withAnimation(.otaEase(0.25)) { mudar() }
                    }
                }
        )
    }

    private func fechar() {
        if reduceMotion {
            aberta = nil
        } else {
            withAnimation(.otaEase(0.25)) { aberta = nil }
        }
    }
}

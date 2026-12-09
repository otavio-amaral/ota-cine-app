import SwiftUI

// Cartões próprios da Início: "Continue assistindo" (.upnext) e "Coleções" (.coltile).
// O cartaz comum é o PosterCard do núcleo.

extension View {
    /// Altura de uma linha de texto como o `line-height` do CSS: soma o que falta em
    /// relação à altura natural da SF (~1,19 × tamanho), metade em cima e metade embaixo.
    func homeLineBox(_ multiple: CGFloat, fontSize: CGFloat) -> some View {
        padding(.vertical, max(0, (multiple - 1.19) * fontSize / 2))
    }
}

// MARK: - Continue assistindo (.upnext)

/// Cartão largo 16:9 (home.md §5.5 e H10). Tocar na arte começa a tocar do ponto salvo
/// (não abre o Detalhe); tocar no texto abre o Detalhe.
/// "Próximo filme" de uma saga (`entry.isNext`): sem a faixa de baixo (sem o glifo de play e
/// sem a barra), a segunda linha diz "Próximo filme" e a arte toca do começo (não há ponto salvo).
/// Episódio (spec/telas.md T10, `upNextEpisode` do web): a cena do episódio; a faixa de baixo só
/// se estiver pela metade; o texto mostra o nome da série e "T1:E2 · Faltam 26min" /
/// "T1:E3 · Próximo episódio" e leva à página da série; tocar a imagem toca o episódio.
struct HomeUpNextCard: View {
    let entry: ContinueEntry
    let width: CGFloat

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var playback: PlaybackLauncher

    var body: some View {
        let item = entry.item
        let height = width * 9 / 16
        let left = OTAFormat.runtime(item.leftSec)
        let shape = RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular)
        let episode = item.isEpisode
        let showsStrip = episode ? item.hasResume : !entry.isNext
        let artURL = episode ? session.client?.episodeStillURL(item, maxWidth: 720) : session.client?.upNextURL(item)
        let title = episode ? (item.seriesName ?? item.name) : item.name
        let subtitle = HomeUpNextCard.subtitle(entry: entry, left: left)

        VStack(alignment: .leading, spacing: 8) {
            Button {
                playback.play(itemId: item.id, origin: ToastFocus.upNext(item.id))
            } label: {
                ZStack(alignment: .bottom) {
                    Color.breu3
                    RemoteImage(url: artURL, mode: .fill(.center),
                                fade: 0.5, curve: Animation.cssEase)
                    LinearGradient(stops: [
                        .init(color: Color.black.opacity(0.7), location: 0),
                        .init(color: Color.black.opacity(0), location: 0.45),
                    ], startPoint: .bottom, endPoint: .top)
                    .allowsHitTesting(false)
                    if showsStrip {
                        HStack(spacing: 9) {
                            OTAIcon(.play, size: 15)
                                .foregroundStyle(Color.gelo)
                            if item.pct > 0 {
                                OTAProgressBar(pct: item.pct)
                            } else {
                                Spacer(minLength: 0)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 11)
                    }
                }
                .frame(width: width, height: height)
                .clipShape(shape)
                .cardShadow()
            }
            .buttonStyle(.pressUpNext)
            .accessibilityLabel(entry.accessibilityLabel)
            .toastFocusTarget(ToastFocus.upNext(item.id))

            Button {
                if episode, let sid = item.seriesPageId {
                    router.openSeries(sid)
                } else {
                    router.openMovie(item.id)
                }
            } label: {
                VStack(alignment: .leading, spacing: 1) {
                    Text(OTAText.nobrName(title))
                        .font(.ui(15, .semibold))
                        .foregroundStyle(Color.gelo)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .homeLineBox(1.3, fontSize: 15)
                    Text(subtitle)
                        .font(.ui(13))
                        .foregroundStyle(Color.cinza)
                        .lineLimit(1)
                        .homeLineBox(1.45, fontSize: 13)
                }
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressLink)
            .accessibilityLabel(title + ", " + subtitle)
        }
        .frame(width: width, alignment: .leading)
    }

    /// Segunda linha do texto: "Faltam 48min" / "Próximo filme"; episódio: "T1:E2 · Faltam 26min" /
    /// "T1:E3 · Próximo episódio".
    static func subtitle(entry: ContinueEntry, left: String) -> String {
        let item = entry.item
        if item.isEpisode {
            return item.episodeLabel + " · " + (item.hasResume ? "Faltam " + left : "Próximo episódio")
        }
        return entry.isNext ? "Próximo filme" : "Faltam " + left
    }
}

// MARK: - Coleções (.coltile)

/// Bloco largo 16:9 cor de vinho (home.md §5.6): imagem larga do filme mais novo, tinta em
/// degradê de 28°, nome em Anton maiúsculo e a contagem. Toque abre a grade da coleção.
struct HomeCollectionTile: View {
    let collection: MovieCollection
    let width: CGFloat

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var router: Router

    /// Anton 27,2 com line-height .92: a altura natural da Anton é 1,505 em
    /// (ascendente 2409 + descendente 674 sobre 2048), então cada lado perde ~8 pt.
    private static let nameSize: CGFloat = 27.2
    private static let nameTrim: CGFloat = (1.505 - 0.92) * 27.2 / 2

    var body: some View {
        let height = width * 9 / 16
        let shape = RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular)
        let points = cssGradientPoints(angle: 28, size: CGSize(width: width, height: height))

        Button {
            router.openGrid(.colecao(collection.key))
        } label: {
            ZStack(alignment: .bottomLeading) {
                Color.vinho
                if let newest = collection.newest, let url = session.client?.wideURL(newest, maxWidth: 760) {
                    RemoteImage(url: url, mode: .fill(.center), fade: 0.5, curve: Animation.cssEase)
                }
                LinearGradient(stops: [
                    .init(color: Color(rgba: 110, 9, 18, 0.95), location: 0),
                    .init(color: Color(rgba: 224, 18, 28, 0.55), location: 0.42),
                    .init(color: Color(rgba: 14, 11, 12, 0), location: 0.78),
                ], startPoint: points.start, endPoint: points.end)
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 4) {
                    Text(collection.name.uppercased())
                        .font(.anton(Self.nameSize))
                        .tracking(Self.nameSize * 0.005)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, -Self.nameTrim)
                    Text(collection.countLabel)
                        .font(.ui(13, .semibold))
                        .opacity(0.9)
                        .homeLineBox(1.45, fontSize: 13)
                }
                .foregroundStyle(Color.gelo)
                .padding(.vertical, 16)
                .padding(.horizontal, 18)
            }
            .frame(width: width, height: height)
            .clipShape(shape)
            .cardShadow()
        }
        // `.coltile:active`: .97 em .35s --ease
        .buttonStyle(OTAPressStyle(scale: 0.97, animation: .otaEase(0.35)))
        .accessibilityLabel(collection.name + ", " + collection.countLabel)
    }
}

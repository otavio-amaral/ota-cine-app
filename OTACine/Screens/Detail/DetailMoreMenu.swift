import SwiftUI

// ⋯ da página do filme (telas.md §2.6, web v32/33, `moreMenu`): o que se usa pouco sai da
// fileira de ações. Menu do sistema (fecha ao tocar fora, VoiceOver e Dynamic Type de graça),
// na ordem do site.

/// O círculo de 50 do ＋ (branco 17% com blur) com os três pontos cheios; rótulo "Mais opções".
/// Itens, na ordem:
/// - "Assistir do começo" (só com posição salva): toca do 0.
/// - "Marcar como visto" / "Marcar como não visto": `library.setSeen` (toast com Desfazer).
/// - "Tirar de Continue assistindo" (só com posição salva): `library.unresume`.
/// - "Transmitir na TV" (só com Chromecast à vista, `cast.showsButton`): transmite do ponto salvo.
struct DetailMoreMenu: View {
    let item: BaseItem

    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var playback: PlaybackLauncher
    @EnvironmentObject private var cast: CastController
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(item: BaseItem) {
        self.item = item
    }

    var body: some View {
        let seen = library.isPlayed(item)
        let resume = item.hasResume
        Menu {
            if resume {
                Button {
                    playback.play(itemId: item.id, start: 0, origin: ToastFocus.play(item.id))
                } label: {
                    Label("Assistir do começo", systemImage: "arrow.counterclockwise")
                }
            }
            Button {
                library.setSeen(item)
            } label: {
                Label(seen ? "Marcar como não visto" : "Marcar como visto",
                      systemImage: seen ? "eye.slash" : "eye")
            }
            if resume {
                Button {
                    library.unresume(item)
                } label: {
                    Label("Tirar de Continue assistindo", systemImage: "trash")
                }
            }
            if cast.showsButton {
                Button {
                    cast.play(item: item, start: nil)
                } label: {
                    Label("Transmitir na TV", systemImage: "tv")
                }
            }
        } label: {
            ZStack {
                if reduceTransparency {
                    Circle().fill(Color(rgba: 60, 52, 55, 0.9))
                } else {
                    BackdropBlur(radius: 16, saturation: 1.5).clipShape(Circle())
                    Circle().fill(Color(rgba: 238, 240, 248, 0.17))
                }
                // `<circle cx=5|12|19 cy=12 r=2>` num ícone de 24: pontos de 4 com 3 entre eles.
                HStack(spacing: 3) {
                    Circle().frame(width: 4, height: 4)
                    Circle().frame(width: 4, height: 4)
                    Circle().frame(width: 4, height: 4)
                }
                .frame(width: 24, height: 24)
            }
            .foregroundStyle(Color.gelo)
            .frame(width: 50, height: 50)
            .contentShape(Circle())
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Mais opções")
        // O "Desfazer" do visto devolve o foco do VoiceOver para cá (o olho saiu da fileira).
        .toastFocusTarget(ToastFocus.seen(item.id))
        // Capturas (OTADemoMenu): o menu aberto, com os mesmos itens.
        .demoMenuReplica(Self.demoEntries(seen: seen, resume: resume, cast: cast.showsButton))
    }

    /// Os itens do menu, na ordem, para a captura com o ⋯ aberto.
    static func demoEntries(seen: Bool, resume: Bool, cast: Bool) -> [DemoMenuEntry] {
        var out: [DemoMenuEntry] = []
        if resume { out.append(DemoMenuEntry(title: "Assistir do começo", systemImage: "arrow.counterclockwise")) }
        out.append(DemoMenuEntry(title: seen ? "Marcar como não visto" : "Marcar como visto",
                                 systemImage: seen ? "eye.slash" : "eye"))
        if resume { out.append(DemoMenuEntry(title: "Tirar de Continue assistindo", systemImage: "trash")) }
        if cast { out.append(DemoMenuEntry(title: "Transmitir na TV", systemImage: "tv")) }
        return out
    }
}

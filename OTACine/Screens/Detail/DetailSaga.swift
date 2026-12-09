import SwiftUI

// Peças novas do Detalhe (telas.md T1): o olho de "Visto" ao lado do ＋ e a fileira
// "Na saga {nome}" entre "Elenco e equipe" e "Você também pode gostar".

// MARK: - Visto (.roundbtn com o olho)

/// O olho ao lado do ＋ (telas.md T1.3): o mesmo círculo de 50 (branco 17% com blur; vermelho
/// quando visto), o ícone troca de `eye` para `eyeOn` com a mesma entrada do ✓ (escala .4 → 1,
/// spring .35 s). Rótulo fixo "Visto" com `.isSelected`; a dica diz o que o toque faz
/// (o `title` do web). Tocar chama `library.setSeen(item)` (otimista, toast com Desfazer).
struct DetailSeenButton: View {
    let item: BaseItem

    @EnvironmentObject private var library: LibraryStore
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tickScale: CGFloat = 1

    init(item: BaseItem) {
        self.item = item
    }

    var body: some View {
        let on = library.isPlayed(item)
        Button {
            library.setSeen(item)
        } label: {
            ZStack {
                if on {
                    Circle().fill(Color.vermelho)
                } else if reduceTransparency {
                    Circle().fill(Color(rgba: 60, 52, 55, 0.9))
                } else {
                    BackdropBlur(radius: 16, saturation: 1.5).clipShape(Circle())
                    Circle().fill(Color(rgba: 238, 240, 248, 0.17))
                }
                if on {
                    OTAIcon(.eyeOn, size: 24, strokeWidth: 2.2)
                        .scaleEffect(tickScale)
                } else {
                    OTAIcon(.eye, size: 24, strokeWidth: 2.2)
                }
            }
            .foregroundStyle(Color.gelo)
            .frame(width: 50, height: 50)
            .contentShape(Circle())
        }
        .buttonStyle(.pressRound)
        .accessibilityLabel("Visto")
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityHint(on ? "Marcar como não visto" : "Marcar como visto")
        .toastFocusTarget(ToastFocus.seen(item.id))
        .onChange(of: on) { _, isOn in
            if isOn { playTick() }
        }
    }

    private func playTick() {
        guard !reduceMotion else {
            tickScale = 1
            return
        }
        tickScale = 0.4
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 16_000_000)
            withAnimation(.otaSpring(0.35)) { tickScale = 1 }
        }
    }
}

// MARK: - "Na saga {nome}"

/// Fileira da saga (telas.md T1.2): título com chevron que abre a coleção, os cartazes na ordem
/// da saga com o tique de visto, e o filme aberto com o anel gelo e `.isSelected` (tocar nele
/// não faz nada: não empilha o mesmo filme de novo).
///
/// Rolagem inicial: só se o filme aberto estiver menos de 90% à vista
/// (`L.right - L.width * 0.1 > R.right`); aí o cartaz anterior a ele (ou ele, se for o primeiro)
/// fica encostado na margem. Sem animação. Num redesenho a fileira mantém a rolagem que tinha
/// (o estado vive com a view).
struct DetailSagaShelf: View {
    let saga: DetailSaga
    let currentId: String
    let posterWidth: CGFloat

    @EnvironmentObject private var router: Router
    @State private var position: String?

    init(saga: DetailSaga, currentId: String, posterWidth: CGFloat, screenWidth: CGFloat) {
        self.saga = saga
        self.currentId = currentId
        self.posterWidth = posterWidth
        _position = State(initialValue: DetailSagaShelf.initialTarget(
            items: saga.collection.items, currentId: currentId,
            posterWidth: posterWidth, screenWidth: screenWidth))
    }

    /// O id do cartaz que deve ficar na margem ao abrir (nil = a fileira começa do início).
    static func initialTarget(items: [BaseItem], currentId: String,
                              posterWidth: CGFloat, screenWidth: CGFloat) -> String? {
        guard let i = items.firstIndex(where: { $0.id == currentId }) else { return nil }
        let left = OTALayout.gutter + CGFloat(i) * (posterWidth + OTALayout.gap)
        let right = left + posterWidth
        guard right - posterWidth * 0.1 > screenWidth else { return nil }
        return items[max(0, i - 1)].id
    }

    var body: some View {
        let c = saga.collection
        VStack(alignment: .leading, spacing: 0) {
            ShelfHeader("Na saga \(c.name)", onTap: { router.openGrid(.colecao(c.key)) })
                .padding(.horizontal, OTALayout.gutter)
                .padding(.bottom, 4)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: OTALayout.gap) {
                    ForEach(c.items) { m in
                        PosterCard(item: m, width: posterWidth, showsSeen: true,
                                   isCurrent: m.id == currentId,
                                   action: m.id == currentId ? {} : nil)
                            .frame(width: posterWidth)
                            .id(m.id)
                    }
                }
                .scrollTargetLayout()
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .contentMargins(.horizontal, OTALayout.gutter, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $position)
        }
        .padding(.top, 24)
    }
}

import SwiftUI

// Peças compartilhadas pelas telas do agente "screens" (Detalhe, Buscar, Minha lista, grades).
// Tudo aqui leva o prefixo `Screens` para não colidir com tipos de outros agentes.

// MARK: - Caixa de linha do CSS

extension View {
    /// Aproxima `line-height` do CSS para texto em SF: espaço entre linhas e meia-entrelinha
    /// em cima e embaixo (a altura natural da SF é ~1,19 × o tamanho). Com `multiple` menor que
    /// 1,19 só a caixa externa encolhe (o SwiftUI não aproxima linhas internas).
    func screensLineBox(_ multiple: CGFloat, _ fontSize: CGFloat) -> some View {
        let extra = (multiple - 1.19) * fontSize
        return self
            .lineSpacing(max(0, extra))
            .padding(.vertical, extra / 2)
    }

    /// O mesmo para a Anton (altura natural 1,505 × o tamanho: ascent 2409 + descent 674 / 2048).
    /// Ex.: título do banner `48px/.9`, "Sem ideia do que ver?" `30.4px/.95`.
    func screensAntonBox(_ multiple: CGFloat, _ fontSize: CGFloat) -> some View {
        let extra = (multiple - 1.505) * fontSize
        return self.padding(.vertical, extra / 2)
    }
}

// MARK: - Cabeçalho de página (.pagehead)

/// `.pagehead`: padding 0 20, margem 8 em cima e 20 embaixo.
/// Título `.pagetitle` 800 33.6/1.08, -.025em; subtítulo `.pagesub` (4 acima, cinza, 500).
struct ScreensPageHeader: View {
    let title: String
    let subtitle: String?

    init(title: String, subtitle: String?) {
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.ui(33.6, .heavy))
                .tracking(-0.84)
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.leading)
                .screensLineBox(1.08, 33.6)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let subtitle = subtitle {
                Text(subtitle)
                    .font(.ui(16, .medium))
                    .foregroundStyle(Color.cinza)
                    .screensLineBox(1.45, 16)
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, 8)
        .padding(.bottom, 20)
    }
}

// MARK: - Grade de cartazes (.pgrid)

/// Colunas de `.pgrid`: `repeat(auto-fill, minmax(clamp(100px, 27vw, 190px), 1fr))`, gap 24/10.
/// Num iPhone de 390: 3 colunas de 110.
enum ScreensGridMath {
    static func posterColumns(screenWidth: CGFloat) -> (count: Int, width: CGFloat) {
        let inner = max(1, screenWidth - OTALayout.gutter * 2)
        let minCol = min(190, max(100, screenWidth * 0.27))
        let count = max(1, Int(((inner + OTALayout.gap) / (minCol + OTALayout.gap)).rounded(.down)))
        let width = (inner - OTALayout.gap * CGFloat(count - 1)) / CGFloat(count)
        return (count, max(1, width))
    }

    /// `.genres`: `repeat(auto-fill, minmax(min(44%, 250px), 1fr))`, gap 12. Num iPhone: 2 colunas.
    static func genreColumns(screenWidth: CGFloat) -> (count: Int, width: CGFloat) {
        let inner = max(1, screenWidth - OTALayout.gutter * 2)
        let minCol = min(inner * 0.44, 250)
        let gap: CGFloat = 12
        let count = max(1, Int(((inner + gap) / (minCol + gap)).rounded(.down)))
        let width = (inner - gap * CGFloat(count - 1)) / CGFloat(count)
        return (count, max(1, width))
    }
}

/// Grade de cartazes com nome e "ano · duração" embaixo (Buscar, Minha lista e grades).
/// Todas as grades mostram o tique de visto (telas.md T3.3). `onPosterTap` roda antes de abrir
/// o Detalhe (a Buscar grava a busca recente ao tocar num resultado).
struct ScreensPosterGrid: View {
    let items: [BaseItem]
    let onPosterTap: ((BaseItem) -> Void)?

    @Environment(\.metrics) var metrics

    init(items: [BaseItem], onPosterTap: ((BaseItem) -> Void)? = nil) {
        self.items = items
        self.onPosterTap = onPosterTap
    }

    var body: some View {
        let layout = ScreensGridMath.posterColumns(screenWidth: metrics.width)
        let columns = Array(repeating: GridItem(.fixed(layout.width), spacing: OTALayout.gap, alignment: .top),
                            count: layout.count)
        LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
            ForEach(items) { item in
                ScreensGridCell(item: item, width: layout.width, onPosterTap: onPosterTap)
            }
        }
        .padding(.horizontal, OTALayout.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Uma célula de `.pgrid`: cartaz (com o tique de visto), nome (9 acima, 600 14/1.25, até
/// 2 linhas, hífen inseparável só na exibição) e meta (2 acima, 13 cinza, "2021 · 2h 05min").
struct ScreensGridCell: View {
    let item: BaseItem
    let width: CGFloat
    let onPosterTap: ((BaseItem) -> Void)?

    @EnvironmentObject var router: Router

    init(item: BaseItem, width: CGFloat, onPosterTap: ((BaseItem) -> Void)? = nil) {
        self.item = item
        self.width = width
        self.onPosterTap = onPosterTap
    }

    var body: some View {
        let meta = item.yearRuntimeLine
        VStack(alignment: .leading, spacing: 0) {
            if let onPosterTap {
                PosterCard(item: item, width: width, showsSeen: true) {
                    onPosterTap(item)
                    router.openMovie(item.id)
                }
            } else {
                PosterCard(item: item, width: width, showsSeen: true)
            }
            Text(OTAText.nobrName(item.name))
                .font(.ui(14, .semibold))
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
                .screensLineBox(1.25, 14)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width, alignment: .leading)
                .padding(.top, 9)
                .accessibilityHidden(true)
            if !meta.isEmpty {
                Text(meta)
                    .font(.ui(13))
                    .foregroundStyle(Color.cinza)
                    .lineLimit(1)
                    .screensLineBox(1.45, 13)
                    .frame(width: width, alignment: .leading)
                    .padding(.top, 2)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: width, alignment: .topLeading)
    }
}

// MARK: - "Nada por aqui" (.nores)

/// `.nores`: padding 44 20, pilha centralizada com gap 8, cinza. Título 700 20/1.3 em gelo.
/// Opcional: o círculo de 64 com um ícone de 30 (`.nores__icon`: lupa, "+" da Minha lista,
/// tique de "Você já viu todos os filmes"), o parágrafo e um `.btn--white` 14 abaixo.
struct ScreensNoResults: View {
    let title: String
    let message: String?
    let topPadding: CGFloat
    let icon: OTAGlyph?
    let buttonTitle: String?
    let action: (() -> Void)?

    init(title: String, message: String? = nil, topPadding: CGFloat = 44, icon: OTAGlyph? = nil,
         buttonTitle: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.message = message
        self.topPadding = topPadding
        self.icon = icon
        self.buttonTitle = buttonTitle
        self.action = action
    }

    var body: some View {
        VStack(spacing: 8) {
            if let icon {
                ZStack {
                    Circle().fill(Color.otaFill)
                    OTAIcon(icon, size: 30)
                        .foregroundStyle(Color.gelo)
                }
                .frame(width: 64, height: 64)
                .padding(.bottom, 6)
                .accessibilityHidden(true)
            }
            Text(title)
                .font(.ui(20, .bold))
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.center)
                .screensLineBox(1.3, 20)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let message {
                Text(message)
                    .font(.ui(16))
                    .foregroundStyle(Color.cinza)
                    .multilineTextAlignment(.center)
                    .screensLineBox(1.45, 16)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let buttonTitle = buttonTitle, let action = action {
                OTAButton(buttonTitle, kind: .white, action: action)
                    .padding(.top, 14)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, topPadding)
        .padding(.bottom, 44)
    }
}

// MARK: - Fade ao voltar para a aba

/// No web, trocar para `#/buscar` ou `#/lista` re-renderiza a página (fade de 0,45 s).
/// Aqui as abas ficam vivas, então repetimos o fade quando a aba vira a visível
/// (só se ela estiver na raiz, que é a página que este conteúdo representa).
struct ScreensTabRefade: ViewModifier {
    let tab: AppTab

    @EnvironmentObject var router: Router
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @State var opacity: Double = 1

    init(tab: AppTab) {
        self.tab = tab
    }

    func body(content: Content) -> some View {
        content
            .opacity(opacity)
            .onChange(of: router.tab) { old, new in
                guard new == tab, old != tab, router.path(for: tab).isEmpty, !reduceMotion else { return }
                var t = Transaction()
                t.disablesAnimations = true
                withTransaction(t) { opacity = 0 }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 16_000_000)
                    withAnimation(.otaEase(0.45)) { opacity = 1 }
                }
            }
    }
}

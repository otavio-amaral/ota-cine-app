import SwiftUI

/// Esqueleto de carregamento (`loadingHTML(kind)`, telas.md T7 / home.md §7.1), com o formato
/// da tela que vai chegar:
///
/// - `.home`: bloco do destaque na altura do carrossel, título e fileira de cartões largos
///   (Continue assistindo) e, embaixo, título e fileira de artes de 82% da tela (v40).
/// - `.list` (Minha lista): barra de título e uma coluna de artes 16:9 de raio 18.
/// - `.grid` (`.skel--grid`: Todos, Gênero, Coleção, Buscar): `padding-top 80 +
///   safe-top`, barra de título de 60% da largura (máx. 320) × 38,4 (margem 8 20 20) e uma grade
///   com as colunas da grade real (3 no iPhone) e 9 itens, gap 24 / 10.
/// - `.detail` (`.skel--detail`): imagem de `min(118vw, 64svh)` com o degradê para `--breu`
///   (0% → transparente em 52%, de baixo para cima), barra de título centralizada de 60% × 38,4
///   (`margin -56 auto 22`) e um botão de 50 com raio 10 na largura toda (margem 0 20).
///   Sem fileira de cartazes.
/// - `.shelf` (`.skel--shelf`, no lugar de "Você também pode gostar"): margem 40 em cima,
///   barra de título 200 × 19, fileira de 6 cartazes e 16 embaixo, com a mesma altura da
///   prateleira de verdade (as seções de baixo não pulam).
/// - Padding de baixo 40 (menos no `.shelf`).
/// - Brilho em todos os blocos: `linear-gradient(100deg, breu-2 30%, breu-3 50%, breu-2 70%)`
///   com 300% de largura, andando um ciclo inteiro a cada 1,4 s (linear, infinito).
///
/// Aparece sem fade (no web não tem `.page`). Fica no topo da tela, sob a barra de status.
/// Pode ser posto direto como corpo da tela ou dentro de um OTAScrollView. O `.shelf` é uma
/// peça dentro da página do filme (sem rótulo de acessibilidade, como o `aria-hidden` do web).
struct LoadingSkeleton: View {
    let kind: SkeletonKind

    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(kind: SkeletonKind) {
        self.kind = kind
    }

    var body: some View {
        if kind == .shelf {
            TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { context in
                shelf(phase: reduceMotion ? 0 : Self.cyclePhase(at: context.date))
            }
            .accessibilityHidden(true)
        } else {
            TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { context in
                let phase = reduceMotion ? 0 : Self.cyclePhase(at: context.date)
                Group {
                    switch kind {
                    case .grid: grid(phase: phase)
                    case .detail: detail(phase: phase)
                    case .list: list(phase: phase)
                    default: home(phase: phase)
                    }
                }
                .padding(.bottom, 40)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .ignoresSafeArea(.container, edges: .vertical)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Carregando")
        }
    }

    // MARK: Formatos

    /// Fileira de `count` cartazes de --pw, recortada na largura da tela.
    private func posterRow(count: Int, phase: Double) -> some View {
        let pw = metrics.posterWidth
        return HStack(spacing: OTALayout.gap) {
            ForEach(0..<count, id: \.self) { _ in
                StatesShimmerBlock(width: pw, height: pw * 1.5, radius: OTALayout.radius, phase: phase)
            }
        }
        .padding(.horizontal, OTALayout.gutter)
        .frame(width: metrics.width, alignment: .leading)
        .clipped()
    }

    private func home(phase: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            StatesShimmerBlock(width: metrics.width, height: metrics.heroHeight, radius: 0, phase: phase)
            sectionTitle(phase: phase)
            wideRow(count: 3, width: metrics.wideWidth, radius: OTALayout.radius,
                    spacing: OTALayout.gap, phase: phase)
            sectionTitle(phase: phase)
            wideRow(count: 2, width: HomeArtMath.tileWidth(screenWidth: metrics.width),
                    radius: HomeArtMath.radius, spacing: HomeArtMath.spacing, phase: phase)
        }
    }

    /// Título de seção: 40 em cima, 16 embaixo.
    private func sectionTitle(phase: Double) -> some View {
        StatesShimmerBlock(width: 200, height: 22, radius: 6, phase: phase)
            .padding(.top, 42)
            .padding(.leading, OTALayout.gutter)
            .padding(.bottom, 17)
    }

    /// Fileira de blocos 16:9, recortada na largura da tela.
    private func wideRow(count: Int, width: CGFloat, radius: CGFloat, spacing: CGFloat, phase: Double) -> some View {
        HStack(spacing: spacing) {
            ForEach(0..<count, id: \.self) { _ in
                StatesShimmerBlock(width: width, height: (width * 9 / 16).rounded(), radius: radius, phase: phase)
            }
        }
        .padding(.horizontal, OTALayout.gutter)
        .frame(width: metrics.width, alignment: .leading)
        .clipped()
    }

    private func list(phase: Double) -> some View {
        let width = max(1, metrics.width - OTALayout.gutter * 2)
        return VStack(alignment: .leading, spacing: HomeArtMath.spacing) {
            StatesShimmerBlock(width: min(metrics.width * 0.6, 320), height: 38.4, radius: 6, phase: phase)
                .padding(.top, 8)
                .padding(.bottom, 8)
            ForEach(0..<4, id: \.self) { _ in
                StatesShimmerBlock(width: width, height: (width * 9 / 16).rounded(),
                                   radius: HomeArtMath.radius, phase: phase)
            }
        }
        .padding(.leading, OTALayout.gutter)
        .padding(.top, metrics.pageTopPadding)
    }

    private func grid(phase: Double) -> some View {
        let layout = ScreensGridMath.posterColumns(screenWidth: metrics.width)
        let columns = Array(repeating: GridItem(.fixed(layout.width), spacing: OTALayout.gap, alignment: .top),
                            count: layout.count)
        return VStack(alignment: .leading, spacing: 0) {
            StatesShimmerBlock(width: min(metrics.width * 0.6, 320), height: 38.4, radius: 6, phase: phase)
                .padding(.top, 8)
                .padding(.leading, OTALayout.gutter)
                .padding(.bottom, 20)
            LazyVGrid(columns: columns, alignment: .leading, spacing: 24) {
                ForEach(0..<9, id: \.self) { _ in
                    StatesShimmerBlock(width: layout.width, height: layout.width * 1.5,
                                       radius: OTALayout.radius, phase: phase)
                }
            }
            .padding(.horizontal, OTALayout.gutter)
            .frame(width: metrics.width, alignment: .leading)
            .clipped()
        }
        .padding(.top, metrics.pageTopPadding)
    }

    private func detail(phase: Double) -> some View {
        let heroHeight = min(metrics.width * 1.18, metrics.height * 0.64)
        return VStack(spacing: 0) {
            StatesShimmerBlock(width: metrics.width, height: heroHeight, radius: 0, phase: phase)
                .overlay {
                    LinearGradient(stops: [
                        .init(color: Color.breu, location: 0),
                        .init(color: Color(rgba: 11, 9, 10, 0), location: 0.52),
                    ], startPoint: .bottom, endPoint: .top)
                }
            StatesShimmerBlock(width: metrics.width * 0.6, height: 38.4, radius: 6, phase: phase)
                .padding(.top, -56)
                .padding(.bottom, 22)
            StatesShimmerBlock(width: max(1, metrics.width - OTALayout.gutter * 2), height: 50,
                               radius: OTALayout.radius, phase: phase)
        }
        .frame(width: metrics.width)
    }

    /// Título real: 25 de altura + 8 embaixo, e a fileira com 8 em cima; aqui 3 + 19 + 19 dão
    /// os mesmos 41 até o primeiro cartaz.
    private func shelf(phase: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            StatesShimmerBlock(width: 200, height: 19, radius: 6, phase: phase)
                .padding(.top, 3)
                .padding(.leading, OTALayout.gutter)
                .padding(.bottom, 19)
            posterRow(count: 6, phase: phase)
        }
        .padding(.top, 40)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Fração do ciclo de 1,4 s (relógio comum: todos os blocos andam juntos, como no CSS).
    private static func cyclePhase(at date: Date) -> Double {
        let t = date.timeIntervalSinceReferenceDate
        let cycle = 1.4
        let r = t.truncatingRemainder(dividingBy: cycle)
        return (r < 0 ? r + cycle : r) / cycle
    }
}

/// Um bloco com o brilho. O fundo do CSS tem 3× a largura do bloco e se repete na
/// horizontal; `background-position` indo de 0 a −150% desloca a imagem 3× a largura
/// para a direita, então o brilho atravessa da esquerda para a direita e o ciclo emenda.
struct StatesShimmerBlock: View {
    let width: CGFloat
    let height: CGFloat
    let radius: CGFloat
    let phase: Double

    init(width: CGFloat, height: CGFloat, radius: CGFloat, phase: Double) {
        self.width = width
        self.height = height
        self.radius = radius
        self.phase = phase
    }

    var body: some View {
        let tile = max(1, width * 3)
        let points = cssGradientPoints(angle: 100, size: CGSize(width: tile, height: max(1, height)))
        let gradient = LinearGradient(stops: [
            .init(color: Color.breu2, location: 0.3),
            .init(color: Color.breu3, location: 0.5),
            .init(color: Color.breu2, location: 0.7),
        ], startPoint: points.start, endPoint: points.end)
        let shape = RoundedRectangle(cornerRadius: radius, style: .circular)
        return shape
            .fill(Color.breu2)
            .frame(width: width, height: height)
            .overlay(alignment: .leading) {
                HStack(spacing: 0) {
                    gradient.frame(width: tile, height: height)
                    gradient.frame(width: tile, height: height)
                }
                .offset(x: tile * CGFloat(phase) - tile)
            }
            .clipShape(shape)
    }
}

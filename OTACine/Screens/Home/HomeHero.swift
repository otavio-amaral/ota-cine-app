import SwiftUI
import UIKit

// Carrossel dos destaques do dia da Início (home.md §4, `dailyPicks`): até 6 filmes e séries em tela cheia, um por
// deslize, troca sozinho a cada 8 s, pontinhos que enchem como barra de progresso.

/// `HERO_MS` do site.
private let homeHeroInterval: UInt64 = 8_000_000_000

struct HomeHero: View {
    let items: [BaseItem]

    @EnvironmentObject private var router: Router
    @EnvironmentObject private var playback: PlaybackLauncher
    @EnvironmentObject private var session: SessionStore
    @Environment(\.metrics) private var metrics
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Slide atual (`i` do site).
    @State private var index = 0
    /// Posição da rolagem (id do filme do slide visível).
    @State private var scrolledID: String?
    /// Muda a cada `restart()`: reinicia o relógio de 8 s.
    @State private var cycle = 0
    /// Preenchimento do pontinho ativo (scaleX de 0 a 1 em 8 s, linear).
    @State private var fill: CGFloat = 0
    @State private var fillToken = 0
    /// Durante a rolagem animada feita pelo código, ignora as posições intermediárias
    /// (o pontinho pula direto para o destino, também na volta do último para o primeiro).
    @State private var ignoreScrollUntil = Date.distantPast
    /// Opacidade da trilha de slides: na volta do último para o primeiro a trilha some,
    /// pula sem rolar e reaparece (um só salto, sem passar pelos slides do meio).
    @State private var trackOpacity: Double = 1
    /// Muda a cada `go()`: cancela um salto de volta que ainda não terminou.
    @State private var jumpToken = 0

    var body: some View {
        let w = metrics.width
        let h = metrics.heroHeight
        ZStack(alignment: .bottom) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { pair in
                        HomeHeroSlide(item: pair.element,
                                      number: pair.offset + 1,
                                      total: items.count,
                                      width: w,
                                      height: h)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $scrolledID)
            .scrollDisabled(items.count < 2)
            .frame(width: w, height: h)
            .opacity(trackOpacity)

            if items.count > 1 {
                dots
                    .padding(.bottom, 22 - 10)
            }
        }
        .frame(width: w, height: h)
        // Cor ambiente da Início (telas.md §2.15): o tom do slide à vista; muda com o carrossel.
        .background(AmbientTintReporter(url: tintURL, key: AmbientKey.home))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Destaques")
        .onAppear {
            if scrolledID == nil || !items.contains(where: { $0.id == scrolledID }) {
                scrolledID = items.indices.contains(index) ? items[index].id : items.first?.id
            }
            restart()
        }
        .onChange(of: scrolledID) { _, newID in
            handleScroll(newID)
        }
        .onChange(of: items.map { $0.id }) { _, ids in
            guard !ids.isEmpty else { return }
            if let current = scrolledID, let n = ids.firstIndex(of: current) {
                if n != index {
                    index = n
                    restart()
                }
            } else {
                index = 0
                scrolledID = ids[0]
                restart()
            }
        }
        .task(id: cycle) {
            await autoplay()
        }
    }

    /// A imagem do slide atual (a mesma do slide, já em cache quando ele aparece).
    private var tintURL: URL? {
        guard items.indices.contains(index) else { return nil }
        return session.client?.wideURL(items[index], maxWidth: 1920)
    }

    // MARK: Pontinhos

    private var dots: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { pair in
                let active = pair.offset == index
                Button {
                    go(pair.offset)
                } label: {
                    HomeHeroDot(active: active, fill: fill)
                        // área de toque 10 pt acima/abaixo e 4 pt dos lados (gap visual de 8)
                        .padding(.vertical, 10)
                        .padding(.horizontal, 4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressNone)
                .accessibilityLabel(pair.element.name)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Escolher destaque")
    }

    // MARK: Troca de slide

    /// `go(n)` do site: rola até o slide n (com volta do último para o primeiro).
    /// Ir para o slide atual não faz nada (não reinicia o relógio).
    private func go(_ target: Int) {
        guard !items.isEmpty else { return }
        let count = items.count
        let n = ((target % count) + count) % count
        guard n != index else { return }
        let wraps = n == 0 && index == count - 1 && count > 2
        jumpToken &+= 1
        setIndex(n)
        let id = items[n].id
        if wraps && !reduceMotion {
            // Volta do último para o primeiro: um só salto (some, troca sem rolar, aparece),
            // em vez de rolar de volta por todos os slides.
            let token = jumpToken
            ignoreScrollUntil = Date().addingTimeInterval(0.9)
            withAnimation(.easeOut(duration: 0.2)) { trackOpacity = 0 }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 200_000_000)
                if token == jumpToken {
                    var t = Transaction()
                    t.disablesAnimations = true
                    withTransaction(t) { scrolledID = id }
                }
                withAnimation(.otaEase(0.35)) { trackOpacity = 1 }
            }
        } else if reduceMotion {
            ignoreScrollUntil = Date().addingTimeInterval(0.15)
            scrolledID = id
        } else {
            ignoreScrollUntil = Date().addingTimeInterval(0.9)
            if trackOpacity < 1 {
                withAnimation(.otaEase(0.2)) { trackOpacity = 1 }
            }
            withAnimation(.easeInOut(duration: 0.5)) {
                scrolledID = id
            }
        }
    }

    /// O usuário deslizou: o índice vem do slide visível; se mudou, reinicia o relógio.
    private func handleScroll(_ newID: String?) {
        guard let newID, let n = items.firstIndex(where: { $0.id == newID }) else { return }
        if Date() < ignoreScrollUntil { return }
        if n != index { setIndex(n) }
    }

    private func setIndex(_ n: Int) {
        if reduceMotion {
            index = n
        } else {
            // a largura do pontinho anima em .4s (--ease)
            withAnimation(.otaEase(0.4)) { index = n }
        }
        restart()
    }

    /// `restart()` do site: relógio de 8 s do zero e o pontinho ativo enche de novo.
    private func restart() {
        cycle &+= 1
        restartFill()
    }

    private func restartFill() {
        fillToken &+= 1
        if reduceMotion {
            // sem animação o ::after aparece cheio
            fill = 1
            return
        }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { fill = 0 }
        let token = fillToken
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 16_000_000)
            guard token == fillToken else { return }
            withAnimation(.linear(duration: 8)) { fill = 1 }
        }
    }

    // MARK: Autoplay

    /// `setInterval` do site: a cada 8 s avança, mas só com a Início visível, o app ativo
    /// e sem player aberto. Sem autoplay com "Reduzir movimento" ou com 1 destaque.
    private func autoplay() async {
        // Modo demo (capturas): fica no slide 0, como o web com prefers-reduced-motion.
        guard items.count > 1, !reduceMotion, !DemoMode.isActive else { return }
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: homeHeroInterval)
            if Task.isCancelled { return }
            if canAdvance {
                go(index + 1)
                return
            }
        }
    }

    private var canAdvance: Bool {
        router.tab == .inicio
            && router.homePath.isEmpty
            && playback.request == nil
            && UIApplication.shared.applicationState == .active
    }
}

// MARK: - Pontinho

/// 8×8 (ativo: 30 de largura, anima em .4s); o ativo enche da esquerda em 8 s.
private struct HomeHeroDot: View {
    let active: Bool
    let fill: CGFloat

    var body: some View {
        Capsule()
            .fill(Color(rgba: 238, 240, 248, 0.35))
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color.gelo)
                    .scaleEffect(x: active ? fill : 0, y: 1, anchor: .leading)
                    .opacity(active ? 1 : 0)
                    // o ::after some/aparece na hora quando o ativo muda
                    .animation(nil, value: active)
            }
            .frame(width: active ? 30 : 8, height: 8)
            .clipShape(Capsule())
    }
}

// MARK: - Logo do título

/// Logo do filme com `object-fit: contain`, encostada embaixo e no centro, sombra
/// `drop-shadow(0 4px 24px rgba(0,0,0,.45))` e fade de 0,6 s (--ease).
/// Carrega com o ImageLoader do núcleo; tem sempre um fundo transparente para que o
/// `.task` rode mesmo antes de haver imagem.
private struct HomeHeroLogo: View {
    let url: URL
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    /// A logo existe no servidor mas não carregou: quem usa troca pelo título em texto.
    var onFailure: (() -> Void)? = nil

    @State private var image: UIImage?
    @State private var loadedURL: URL?
    @State private var visible: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(url: URL, maxWidth: CGFloat, maxHeight: CGFloat, onFailure: (() -> Void)? = nil) {
        self.url = url
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
        self.onFailure = onFailure
        let cached = ImageMemoryCache.shared.image(for: url)
        _image = State(initialValue: cached)
        _loadedURL = State(initialValue: cached != nil ? url : nil)
        _visible = State(initialValue: cached != nil)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            if let image, loadedURL == url {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .shadow(color: Color.black.opacity(0.45), radius: 12, x: 0, y: 4)
                    .opacity(visible ? 1 : 0)
            }
        }
        .frame(maxWidth: maxWidth, maxHeight: maxHeight)
        .task(id: url) { await load() }
    }

    private func load() async {
        if loadedURL == url, image != nil {
            if !visible { visible = true }
            return
        }
        if let cached = ImageMemoryCache.shared.image(for: url) {
            image = cached
            loadedURL = url
            visible = true
            return
        }
        visible = false
        guard let loaded = await ImageLoader.load(url) else {
            if !Task.isCancelled { onFailure?() }
            return
        }
        if Task.isCancelled { return }
        image = loaded
        loadedURL = url
        if reduceMotion {
            visible = true
            return
        }
        // Um quadro com opacidade 0 antes de animar (senão a view já entra com 1).
        try? await Task.sleep(nanoseconds: 16_000_000)
        if loadedURL != url { return }
        if Task.isCancelled {
            visible = true
            return
        }
        withAnimation(.otaEase(0.6)) { visible = true }
    }
}

// MARK: - Slide

private struct HomeHeroSlide: View {
    let item: BaseItem
    let number: Int
    let total: Int
    let width: CGFloat
    let height: CGFloat

    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var playback: PlaybackLauncher
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.metrics) private var metrics
    /// Logo que falhou ao carregar: o título volta a ser texto (home.md H11).
    @State private var logoFailedURL: URL?

    var body: some View {
        ZStack(alignment: .bottom) {
            // `.slide__media` (web v32/33): some por máscara na cor ambiente da Início, com a
            // cor a 85% por cima até a metade, e rola a 0,3× da página.
            ZStack {
                Color.breu2

                RemoteImage(url: session.client?.wideURL(item, maxWidth: 1920),
                            mode: .fill(UnitPoint(x: 0.5, y: 0.3)),
                            fade: 0.8,
                            curve: Animation.otaEase)

                AmbientShade(key: AmbientKey.home, opacity: 0.85, reach: 0.5)
            }
            .frame(width: width, height: height)
            .clipped()
            .ambientFadeMask(0.46)
            .otaHeroParallax(viewport: viewport)
            .allowsHitTesting(false)

            // O slide inteiro abre o Detalhe (fora dos botões).
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture { router.openItem(item) }
                .accessibilityHidden(true)

            info
        }
        .frame(width: width, height: height)
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(number) de \(total): " + item.name)
    }

    private var info: some View {
        VStack(spacing: 12) {
            title
                .allowsHitTesting(false)

            meta
                .allowsHitTesting(false)

            // O progresso e o "Faltam" ficam dentro do Continuar (home.md §c, web v32/33).
            HStack(spacing: 12) {
                mainButton
                    .toastFocusTarget(ToastFocus.hero(item.id))
                FavoriteButton(item: item)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.bottom, 54)
    }

    /// Filme: gêneros, ano e duração. Série (`serieLine`): gêneros, ano e temporadas.
    @ViewBuilder
    private var meta: some View {
        if item.isSeries {
            SeriesMetaLine(parts: HomeSeriesText.lineParts(item), ratingCode: item.ratingCode)
        } else {
            MetaLine(item: item)
        }
    }

    /// Filme: Assistir/Continuar. Série (`serieBtn`): toca o episódio que está em Continue
    /// assistindo ("Continuar T1:E2") ou, sem nenhum, "Ver episódios" abre a página dela.
    @ViewBuilder
    private var mainButton: some View {
        let buttonWidth = min(240, width * 0.56)
        if !item.isSeries {
            OTAPlayButton(item: item, width: buttonWidth) {
                playback.play(itemId: item.id, origin: ToastFocus.hero(item.id))
            }
        } else if let episode = library.tvUpNext.first(where: { $0.seriesId == item.id }) {
            OTAButton(HomeSeriesText.playTitle(episode), icon: .play, kind: .white, width: buttonWidth) {
                playback.play(itemId: episode.id, origin: ToastFocus.hero(item.id))
            }
        } else {
            OTAButton("Ver episódios", kind: .white, width: buttonWidth) {
                router.openItem(item)
            }
        }
    }

    /// Logo do título (até 78% da largura × 118, encostada embaixo); sem logo, o nome.
    @ViewBuilder
    private var title: some View {
        if let url = session.client?.logoURL(item, maxWidth: 760), logoFailedURL != url {
            HomeHeroLogo(url: url, maxWidth: width * 0.78, maxHeight: 118,
                         onFailure: { logoFailedURL = url })
                .accessibilityElement()
                .accessibilityLabel(item.name)
                .accessibilityAddTraits(.isHeader)
        } else {
            Text(item.name)
                .font(.ui(32, .heavy))
                .tracking(-0.64)
                .multilineTextAlignment(.center)
                .foregroundStyle(Color.gelo)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private var viewport: CGFloat { metrics.height }
}

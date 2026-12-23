import SwiftUI

// Seções do Detalhe abaixo do topo (telas.md §2.9, §2.11, §2.12).

// MARK: - "Elenco e equipe" (§2.9)

/// Até 18 atores e depois até 6 de direção/roteiro/produção (`item.castAndCrew`).
/// Mesma moldura das prateleiras (40 acima, título sem chevron), cartões de 104.
struct DetailPeopleShelf: View {
    let people: [Person]

    init(people: [Person]) {
        self.people = people
    }

    /// `--w: clamp(104px, 9.2vw, 142px)` → 104 no iPhone.
    static let itemWidth: CGFloat = 104

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ShelfHeader("Elenco e equipe")
                .padding(.horizontal, OTALayout.gutter)
                .padding(.bottom, 8)
            ShelfRow {
                // A mesma pessoa pode aparecer duas vezes (ex.: direção e roteiro): id = índice.
                ForEach(0..<people.count, id: \.self) { i in
                    DetailPersonCard(person: people[i], width: DetailPeopleShelf.itemWidth)
                        .frame(width: DetailPeopleShelf.itemWidth)
                }
            }
        }
        .padding(.top, 40)
    }
}

/// `.person` (v40): foto em retrato 4:5 de raio 14 (breu-3, Primary @260 q85, 50% 18%, fade .5s; sem foto, ou com a
/// foto quebrada, as iniciais em 700 22.4 cinza), 6 abaixo, nome 600 13/1.25 e papel 12/1.25
/// cinza (até 2 linhas cada), tudo à esquerda. Pressionar encolhe só a foto (.95 em .3s).
/// Toque: grava o nome nas buscas recentes, põe o nome na busca e abre Buscar.
struct DetailPersonCard: View {
    let person: Person
    let width: CGFloat

    @EnvironmentObject var session: SessionStore
    @EnvironmentObject var router: Router
    /// A URL da foto que falhou (mostra as iniciais no lugar).
    @State private var failedURL: URL?

    init(person: Person, width: CGFloat) {
        self.person = person
        self.width = width
    }

    var body: some View {
        let role = person.roleLabel
        let url = session.client?.personURL(person)
        Button {
            LocalPrefs.addRecentSearch(person.name, userId: session.user?.id)
            router.searchFor(person.name)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                DetailPersonPhoto(width: width) {
                    Color.breu3
                    if let url {
                        RemoteImage(url: url, mode: .fill(UnitPoint(x: 0.5, y: 0.18)), fade: 0.5,
                                    curve: Animation.cssEase, onFailure: { failedURL = url })
                    }
                    if url == nil || failedURL == url {
                        Text(person.initials)
                            .font(.ui(22.4, .bold))
                            .foregroundStyle(Color.cinza)
                    }
                }
                .padding(.bottom, 6)

                Text(person.name)
                    .font(.ui(13, .semibold))
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .screensLineBox(1.25, 13)
                    .fixedSize(horizontal: false, vertical: true)

                if !role.isEmpty {
                    Text(role)
                        .font(.ui(12))
                        .foregroundStyle(Color.cinza)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                        .screensLineBox(1.25, 12)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(width: width, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(DetailPersonPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(person.name), \(role). Buscar filmes")
        .accessibilityAddTraits(.isButton)
        .onChange(of: url) { _, _ in failedURL = nil }
    }
}

/// `.person:active .person__photo { transform: scale(.95) }` com `transition: transform .3s
/// var(--ease)`: o estilo do botão avisa pelo ambiente e só a foto encolhe.
private struct DetailPersonPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.detailPersonPressed, configuration.isPressed)
    }
}

private struct DetailPersonPressedKey: EnvironmentKey {
    static let defaultValue = false
}

private extension EnvironmentValues {
    var detailPersonPressed: Bool {
        get { self[DetailPersonPressedKey.self] }
        set { self[DetailPersonPressedKey.self] = newValue }
    }
}

/// A foto 4:5 (`.person__photo`), que encolhe com o dedo em cima.
private struct DetailPersonPhoto<Content: View>: View {
    let width: CGFloat
    let content: Content

    @Environment(\.detailPersonPressed) private var pressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(width: CGFloat, @ViewBuilder content: () -> Content) {
        self.width = width
        self.content = content()
    }

    var body: some View {
        ZStack { content }
            .frame(width: width, height: width * 5 / 4)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .circular))
            .scaleEffect(pressed ? 0.95 : 1)
            .animation(reduceMotion ? nil : .otaEase(0.3), value: pressed)
    }
}

// MARK: - Moldura de bloco (.block)

/// `.block` (v40): padding 0 20, margem 40 em cima; título 700 22/1.15, -.022em, 16 abaixo.
struct DetailBlock<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.ui(22, .bold))
                .tracking(-0.484)
                .foregroundStyle(Color.gelo)
                .screensLineBox(1.15, 22)
                .padding(.bottom, 16)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, 40)
    }
}

// MARK: - "Áudio e legendas" (§2.11)

/// Pílulas de áudio (só com mais de um áudio) e de legendas ("Sem legendas" + as de texto).
/// A escolha é por filme e fica no TrackSelectionStore: é a mesma que o player usa ao abrir.
/// Trocar o áudio pode trocar a legenda forçada (`setAudio`), por isso tudo redesenha junto.
struct DetailTracksBlock: View {
    let item: BaseItem

    @EnvironmentObject var tracks: TrackSelectionStore

    init(item: BaseItem) {
        self.item = item
    }

    var body: some View {
        let selection = tracks.selection(for: item)
        let audios = item.audioStreams
        let subtitles = item.subtitleStreams
        DetailBlock(title: "Áudio e legendas") {
            if audios.count > 1 || !subtitles.isEmpty {
                VStack(alignment: .leading, spacing: 18) {
                    if audios.count > 1 {
                        DetailChoice(label: "Áudio") {
                            ForEach(audios, id: \.index) { audio in
                                DetailPill(label: audio.trackName, selected: audio.index == selection.audio) {
                                    tracks.setAudio(audio.index, for: item)
                                }
                            }
                        }
                    }
                    if !subtitles.isEmpty {
                        DetailChoice(label: "Legendas") {
                            DetailPill(label: "Sem legendas", selected: selection.sub == -1) {
                                tracks.setSubtitle(-1, for: item)
                            }
                            ForEach(subtitles, id: \.index) { sub in
                                DetailPill(label: sub.trackName, selected: sub.index == selection.sub) {
                                    tracks.setSubtitle(sub.index, for: item)
                                }
                            }
                        }
                    }
                }
            } else {
                Text("Uma faixa de áudio, sem legendas.")
                    .font(.ui(16))
                    .foregroundStyle(Color.cinza)
                    .screensLineBox(1.45, 16)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// `.choice`: rótulo 600 13 cinza e as pílulas quebrando linha com gap 8 (gap 8 entre os dois).
struct DetailChoice<Content: View>: View {
    let label: String
    let content: Content

    init(label: String, @ViewBuilder content: () -> Content) {
        self.label = label
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.ui(13, .semibold))
                .foregroundStyle(Color.cinza)
                .screensLineBox(1.45, 13)
            FlowLayout(spacing: 8, lineSpacing: 8, alignment: .leading) {
                content
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// `.pill`: altura 40, padding 0 16, cápsula, fundo --fill e texto gelo 600 15;
/// marcada = fundo gelo e texto preto (transição .2s); toque .95.
struct DetailPill: View {
    let label: String
    let selected: Bool
    let action: () -> Void

    init(label: String, selected: Bool, action: @escaping () -> Void) {
        self.label = label
        self.selected = selected
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(.ui(15, .semibold))
                .lineLimit(1)
                .foregroundStyle(selected ? Color.black : Color.gelo)
                .padding(.horizontal, 16)
                .frame(height: 40)
                .background(Capsule().fill(selected ? Color.gelo : Color.otaFill))
                .contentShape(Capsule())
                .animation(.cssEase(0.2), value: selected)
        }
        .buttonStyle(.pressPill)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - "Informações" (§2.12)

/// (Também usado nas Informações da página da série, `SeriesInfoBlock`.)
enum DetailFactValue {
    case text(String)
    case rating(String)
    /// Duração com "termina às HH:MM" (agora + `endsIn`: a duração, ou o que falta num filme
    /// começado; web v32/33, telas.md §2.7).
    case runtimeEnd(Double, endsIn: Double)
}

/// "termina às 07:43" (`endAt(sec)`: agora + sec, pt-BR, 24 h com 2 dígitos).
enum DetailEndTime {
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.dateFormat = "HH:mm"
        return f
    }()

    static func label(seconds: Double, from now: Date = Date()) -> String {
        "termina às " + formatter.string(from: now.addingTimeInterval(max(0, seconds)))
    }
}

struct DetailFact: Identifiable {
    let term: String
    let value: DetailFactValue
    var id: String { term }
}

/// Frase de efeito (itálico 17, gelo 80%) e a lista de fatos numa coluna (gap 18):
/// termo 600 13 cinza (3 abaixo) e valor 15/1.4. Linhas sem valor ficam de fora.
struct DetailInfoBlock: View {
    let item: BaseItem

    init(item: BaseItem) {
        self.item = item
    }

    private var tagline: String? {
        OTAText.nonEmpty(item.taglines?.first)
    }

    private var facts: [DetailFact] {
        var out: [DetailFact] = []
        func add(_ term: String, _ text: String?) {
            if let text, !text.isEmpty { out.append(DetailFact(term: term, value: .text(text))) }
        }

        // Lançamento: PremiereDate em pt-BR (UTC), senão o ano.
        if let date = item.premiereValue {
            add("Lançamento", OTAFormat.longDate(date))
        } else if let year = item.productionYear, year != 0 {
            add("Lançamento", String(year))
        }
        if let ticks = item.runTimeTicks, ticks != 0 {
            // "2h 32min · termina às 07:43" (o horário anda a cada 20 s); num filme começado o
            // horário conta o que falta (web v32/33: saiu da linha de continuar e veio para cá).
            let endsIn = item.hasResume ? item.leftSec : item.runtimeSec
            out.append(DetailFact(term: "Duração", value: .runtimeEnd(item.runtimeSec, endsIn: endsIn)))
        }
        if let code = item.ratingCode {
            out.append(DetailFact(term: "Classificação", value: .rating(code)))
        }
        add("Gêneros", (item.genres ?? []).joined(separator: ", "))
        add("Direção", item.names(ofType: "Director").joined(separator: ", "))
        add("Roteiro", item.names(ofType: "Writer").joined(separator: ", "))
        let studios = (item.studios ?? []).compactMap { $0.name }.prefix(3)
        add("Estúdio", studios.joined(separator: ", "))
        if let original = OTAText.nonEmpty(item.originalTitle), original != item.name {
            add("Título original", original)
        }
        add("Áudio", DetailInfoBlock.uniqueLanguages(item.audioStreams))
        add("Legendas", DetailInfoBlock.uniqueLanguages(item.subtitleStreams))
        return out
    }

    /// `[...new Set(arr.map(langLabel))].join(', ')`, na ordem em que aparecem.
    static func uniqueLanguages(_ streams: [MediaStream]) -> String {
        var seen = Set<String>()
        var labels: [String] = []
        for s in streams {
            let label = s.languageLabel
            if !seen.contains(label) {
                seen.insert(label)
                labels.append(label)
            }
        }
        return labels.joined(separator: ", ")
    }

    var body: some View {
        let list = facts
        DetailBlock(title: "Informações") {
            VStack(alignment: .leading, spacing: 0) {
                // Selos da cópia (recursos.md §4): 4K/1080p/720p, 5.1/7.1, Dublado, Legenda pt-BR.
                ChegouSelos(item: item)
                if let tagline = tagline {
                    Text(tagline)
                        .font(.ui(17))
                        .italic()
                        .foregroundStyle(Color(rgba: 238, 240, 248, 0.8))
                        .multilineTextAlignment(.leading)
                        .screensLineBox(1.45, 17)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, -4)
                        .padding(.bottom, 18)
                }
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(list) { fact in
                        DetailFactRow(fact: fact)
                    }
                }
            }
        }
    }
}

struct DetailFactRow: View {
    let fact: DetailFact

    init(fact: DetailFact) {
        self.fact = fact
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(fact.term)
                .font(.ui(13, .semibold))
                .foregroundStyle(Color.cinza)
                .screensLineBox(1.45, 13)
            switch fact.value {
            case .text(let value):
                Text(value)
                    .font(.ui(15))
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.leading)
                    .screensLineBox(1.4, 15)
                    .fixedSize(horizontal: false, vertical: true)
            case .runtimeEnd(let seconds, let endsIn):
                // Os `[data-endat]` do web se atualizam a cada 20 s.
                TimelineView(.periodic(from: .now, by: 20)) { context in
                    Text(OTAFormat.runtime(seconds) + " · " + DetailEndTime.label(seconds: endsIn, from: context.date))
                        .font(.ui(15))
                        .foregroundStyle(Color.gelo)
                        .multilineTextAlignment(.leading)
                        .screensLineBox(1.4, 15)
                        .fixedSize(horizontal: false, vertical: true)
                }
            case .rating(let code):
                // selo (vertical-align -5px, margem 4 + espaço) + descrição
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    RatingBadge(code: code)
                        .alignmentGuide(.firstTextBaseline) { d in d[.firstTextBaseline] - 5 }
                    Text(OTAFormat.ratingDescription(code))
                        .font(.ui(15))
                        .foregroundStyle(Color.gelo)
                        .multilineTextAlignment(.leading)
                        .screensLineBox(1.4, 15)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

import Foundation

// MARK: - Decodificação
//
// O Jellyfin responde em PascalCase ("RunTimeTicks"); o decodificador converte para
// camelCase ("runTimeTicks"). Todos os modelos decodificam de forma tolerante: um campo
// com tipo inesperado vira nil em vez de derrubar a lista inteira, e um item que não
// decodifica é pulado (ver ItemsResponse).

struct AnyCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int?

    init(_ string: String) {
        stringValue = string
        intValue = nil
    }

    init?(stringValue: String) {
        self.stringValue = stringValue
        intValue = nil
    }

    init?(intValue: Int) {
        stringValue = String(intValue)
        self.intValue = intValue
    }
}

enum JellyfinJSON {
    /// JSONDecoder com PascalCase → camelCase.
    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .custom { path in
            guard let last = path.last else { return AnyCodingKey("") }
            if let i = last.intValue { return AnyCodingKey(intValue: i) ?? AnyCodingKey(String(i)) }
            let raw = last.stringValue
            guard let first = raw.first else { return AnyCodingKey(raw) }
            return AnyCodingKey(first.lowercased() + raw.dropFirst())
        }
        return decoder
    }
}

extension KeyedDecodingContainer {
    /// decodeIfPresent que nunca lança: tipo errado vira nil.
    func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        try? decodeIfPresent(type, forKey: key)
    }
}

/// Decodifica um elemento de lista sem derrubar a lista se ele vier quebrado.
struct FailableDecodable<T: Decodable>: Decodable {
    let value: T?

    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// Datas do Jellyfin ("2023-05-14T12:34:56.1234567Z"): lê os 19 primeiros caracteres em UTC.
enum JellyfinDate {
    private static let full: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    private static let dayOnly: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func parse(_ string: String?) -> Date? {
        guard let s = string, !s.isEmpty else { return nil }
        if s.count >= 19, let d = full.date(from: String(s.prefix(19))) { return d }
        if s.count >= 10 { return dayOnly.date(from: String(s.prefix(10))) }
        return nil
    }
}

/// Utilidades de texto iguais às do web.
enum OTAText {
    /// `norm(s)`: NFD, tira os acentos (U+0300–U+036F) e põe em minúsculas.
    static func norm(_ s: String) -> String {
        let decomposed = s.decomposedStringWithCanonicalMapping
        var scalars = String.UnicodeScalarView()
        for u in decomposed.unicodeScalars where !(u.value >= 0x300 && u.value <= 0x36F) {
            scalars.append(u)
        }
        return String(scalars).lowercased()
    }

    /// `a.localeCompare(b, 'pt-BR') < 0`
    static func ptBRAscending(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [], range: nil, locale: Locale(identifier: "pt_BR")) == .orderedAscending
    }

    static func nonEmpty(_ s: String?) -> String? {
        guard let s, !s.isEmpty else { return nil }
        return s
    }

    /// `nobrName(name)`: só para mostrar. O hífen entre dois caracteres que não são espaço
    /// ("Homem-Aranha") vira o hífen inseparável U+2011, para a palavra não quebrar no meio.
    /// Acessibilidade e busca usam o nome cru.
    static func nobrName(_ s: String) -> String {
        guard s.contains("-") else { return s }
        let chars = Array(s)
        var out = ""
        out.reserveCapacity(s.count)
        for (i, c) in chars.enumerated() {
            if c == "-", i > 0, i + 1 < chars.count,
               !chars[i - 1].isWhitespace, !chars[i + 1].isWhitespace {
                out.append("\u{2011}")
            } else {
                out.append(c)
            }
        }
        return out
    }
}

// MARK: - Login

struct AuthResult: Decodable, Sendable {
    let accessToken: String
    let user: AuthUser
}

struct AuthUser: Decodable, Sendable {
    let id: String
    let name: String
    let policy: UserPolicy?
}

struct UserPolicy: Decodable, Sendable {
    let isAdministrator: Bool?
}

// MARK: - Itens

struct ImageTags: Codable, Hashable, Sendable {
    var primary: String?
    var logo: String?
    var thumb: String?

    init(primary: String? = nil, logo: String? = nil, thumb: String? = nil) {
        self.primary = primary
        self.logo = logo
        self.thumb = thumb
    }

    enum CodingKeys: String, CodingKey {
        case primary, logo, thumb
    }
}

extension ImageTags {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        primary = c.lenient(String.self, .primary)
        logo = c.lenient(String.self, .logo)
        thumb = c.lenient(String.self, .thumb)
    }
}

struct UserItemData: Codable, Hashable, Sendable {
    var played: Bool?
    var playbackPositionTicks: Int64?
    var lastPlayedDate: String?
    var isFavorite: Bool?
    var playedPercentage: Double?
    var playCount: Int?

    init(played: Bool? = nil, playbackPositionTicks: Int64? = nil, lastPlayedDate: String? = nil,
         isFavorite: Bool? = nil, playedPercentage: Double? = nil, playCount: Int? = nil) {
        self.played = played
        self.playbackPositionTicks = playbackPositionTicks
        self.lastPlayedDate = lastPlayedDate
        self.isFavorite = isFavorite
        self.playedPercentage = playedPercentage
        self.playCount = playCount
    }

    enum CodingKeys: String, CodingKey {
        case played, playbackPositionTicks, lastPlayedDate, isFavorite, playedPercentage, playCount
    }

    /// `{...antigo, ...novo}` do web: os campos presentes em `other` substituem os daqui.
    func merging(_ other: UserItemData) -> UserItemData {
        var out = self
        if let v = other.played { out.played = v }
        if let v = other.playbackPositionTicks { out.playbackPositionTicks = v }
        if let v = other.lastPlayedDate { out.lastPlayedDate = v }
        if let v = other.isFavorite { out.isFavorite = v }
        if let v = other.playedPercentage { out.playedPercentage = v }
        if let v = other.playCount { out.playCount = v }
        return out
    }
}

extension UserItemData {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        played = c.lenient(Bool.self, .played)
        playbackPositionTicks = c.lenient(Int64.self, .playbackPositionTicks)
        lastPlayedDate = c.lenient(String.self, .lastPlayedDate)
        isFavorite = c.lenient(Bool.self, .isFavorite)
        playedPercentage = c.lenient(Double.self, .playedPercentage)
        playCount = c.lenient(Int.self, .playCount)
    }
}

/// Corpo do `POST /UserItems/{id}/UserData` (chaves em PascalCase). Só os campos presentes
/// vão no JSON: "Tirar de Continue assistindo" manda só `{"PlaybackPositionTicks":0}`.
struct UserDataPatch: Encodable, Hashable, Sendable {
    var played: Bool?
    var playbackPositionTicks: Int64?
    var playCount: Int?
    var lastPlayedDate: String?

    init(played: Bool? = nil, playbackPositionTicks: Int64? = nil, playCount: Int? = nil,
         lastPlayedDate: String? = nil) {
        self.played = played
        self.playbackPositionTicks = playbackPositionTicks
        self.playCount = playCount
        self.lastPlayedDate = lastPlayedDate
    }

    enum CodingKeys: String, CodingKey {
        case played = "Played"
        case playbackPositionTicks = "PlaybackPositionTicks"
        case playCount = "PlayCount"
        case lastPlayedDate = "LastPlayedDate"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(played, forKey: .played)
        try c.encodeIfPresent(playbackPositionTicks, forKey: .playbackPositionTicks)
        try c.encodeIfPresent(playCount, forKey: .playCount)
        try c.encodeIfPresent(lastPlayedDate, forKey: .lastPlayedDate)
    }

    /// `snapUD(m)`: retrato para desfazer "visto": Played, PlaybackPositionTicks (0 se nulo),
    /// PlayCount (0 se nulo) e LastPlayedDate só se existir.
    static func snapshot(of ud: UserItemData?) -> UserDataPatch {
        UserDataPatch(played: ud?.played == true,
                      playbackPositionTicks: ud?.playbackPositionTicks ?? 0,
                      playCount: ud?.playCount ?? 0,
                      lastPlayedDate: OTAText.nonEmpty(ud?.lastPlayedDate))
    }

    /// O valor aplicado localmente quando a resposta não traz UserData.
    var asUserData: UserItemData {
        UserItemData(played: played, playbackPositionTicks: playbackPositionTicks,
                     lastPlayedDate: lastPlayedDate, playCount: playCount)
    }
}

/// Pessoa do elenco/equipe. Atenção: a mesma pessoa pode aparecer duas vezes
/// (ex.: direção e roteiro), então em ForEach use o índice como id.
struct Person: Codable, Hashable, Sendable {
    var id: String
    var name: String
    var role: String?
    var type: String?
    var primaryImageTag: String?

    init(id: String, name: String, role: String? = nil, type: String? = nil, primaryImageTag: String? = nil) {
        self.id = id
        self.name = name
        self.role = role
        self.type = type
        self.primaryImageTag = primaryImageTag
    }

    enum CodingKeys: String, CodingKey {
        case id, name, role, type, primaryImageTag
    }

    /// Papel mostrado embaixo da foto: ator → Role ou "Elenco";
    /// Director → "Direção", Writer → "Roteiro", Producer → "Produção", Composer → "Trilha sonora";
    /// outro tipo → o próprio Type.
    var roleLabel: String {
        if type == "Actor" { return OTAText.nonEmpty(role) ?? "Elenco" }
        switch type ?? "" {
        case "Director": return "Direção"
        case "Writer": return "Roteiro"
        case "Producer": return "Produção"
        case "Composer": return "Trilha sonora"
        default: return type ?? ""
        }
    }

    /// Iniciais: primeiro caractere das duas primeiras palavras, sem mudar maiúsculas.
    var initials: String {
        let words = name.split(whereSeparator: { $0.isWhitespace })
        return words.prefix(2).compactMap { $0.first }.map { String($0) }.joined()
    }
}

extension Person {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(String.self, .id) ?? ""
        name = c.lenient(String.self, .name) ?? ""
        role = c.lenient(String.self, .role)
        type = c.lenient(String.self, .type)
        primaryImageTag = c.lenient(String.self, .primaryImageTag)
    }
}

struct NameIdPair: Codable, Hashable, Sendable {
    var name: String?
    var id: String?

    init(name: String? = nil, id: String? = nil) {
        self.name = name
        self.id = id
    }

    enum CodingKeys: String, CodingKey {
        case name, id
    }
}

extension NameIdPair {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = c.lenient(String.self, .name)
        id = c.lenient(String.self, .id)
    }
}

struct MediaStream: Codable, Hashable, Sendable {
    var index: Int
    var type: String?
    var codec: String?
    var language: String?
    var displayTitle: String?
    var title: String?
    var channels: Int?
    var isDefault: Bool?
    var isForced: Bool?
    var isHearingImpaired: Bool?
    var isTextSubtitleStream: Bool?
    var isExternal: Bool?
    var path: String?
    /// Tamanho do quadro (vídeo): selos de qualidade e "Cópia nova" (recursos.md §4).
    var width: Int?
    var height: Int?
    /// `BitRate` do vídeo: a qualidade pedida quando o servidor recodifica (HLS).
    var bitRate: Int?

    init(index: Int, type: String? = nil, codec: String? = nil, language: String? = nil,
         displayTitle: String? = nil, title: String? = nil, channels: Int? = nil,
         isDefault: Bool? = nil, isForced: Bool? = nil, isHearingImpaired: Bool? = nil,
         isTextSubtitleStream: Bool? = nil, isExternal: Bool? = nil, path: String? = nil,
         width: Int? = nil, height: Int? = nil) {
        self.index = index
        self.type = type
        self.codec = codec
        self.language = language
        self.displayTitle = displayTitle
        self.title = title
        self.channels = channels
        self.isDefault = isDefault
        self.isForced = isForced
        self.isHearingImpaired = isHearingImpaired
        self.isTextSubtitleStream = isTextSubtitleStream
        self.isExternal = isExternal
        self.path = path
        self.width = width
        self.height = height
    }

    enum CodingKeys: String, CodingKey {
        case index, type, codec, language, displayTitle, title, channels
        case isDefault, isForced, isHearingImpaired, isTextSubtitleStream, isExternal, path
        case width, height, bitRate
    }

    var isAudio: Bool { type == "Audio" }
    var isVideo: Bool { type == "Video" }
    /// Legenda de texto (`Type == "Subtitle" && IsTextSubtitleStream !== false`); PGS etc. ficam de fora.
    var isTextSubtitle: Bool { type == "Subtitle" && isTextSubtitleStream != false }
    var isPortuguese: Bool {
        guard let l = language?.lowercased() else { return false }
        return l == "por" || l == "pt" || l == "pt-br"
    }

    /// `langLabel(code)`: por/pt/pt-br → Português, eng/en → Inglês, spa/es → Espanhol,
    /// fre/fra → Francês, jpn → Japonês; outro código em maiúsculas; sem código → "Desconhecido".
    static func languageLabel(_ code: String?) -> String {
        guard let code, !code.isEmpty else { return "Desconhecido" }
        switch code.lowercased() {
        case "por", "pt", "pt-br": return "Português"
        case "eng", "en": return "Inglês"
        case "spa", "es": return "Espanhol"
        case "fre", "fra": return "Francês"
        case "jpn": return "Japonês"
        default: return code.uppercased()
        }
    }

    var languageLabel: String { MediaStream.languageLabel(language) }

    /// `trackName(s)` (player.md §10): "Português · 5.1", "Inglês · estéreo",
    /// "Português · só falas estrangeiras", "Inglês · para surdos".
    var trackName: String {
        var parts = [languageLabel]
        if isAudio {
            if let ch = channels, ch != 0 {
                if ch >= 6 { parts.append("5.1") } else if ch == 2 { parts.append("estéreo") } else { parts.append("\(ch) canais") }
            }
        } else {
            let hay = ((title ?? "") + " " + (displayTitle ?? "") + " " + (path ?? "")).lowercased()
            if isForced == true {
                parts.append("só falas estrangeiras")
            } else if isHearingImpaired == true || hay.contains("sdh") || hay.contains("cc") {
                parts.append("para surdos")
            }
        }
        return parts.joined(separator: " · ")
    }

    /// Idioma da faixa de legenda (srclang do web): por/pt → "pt-BR", eng/en → "en", spa → "es",
    /// senão o código cru, ou "und".
    var subtitleLanguageTag: String {
        switch (language ?? "").lowercased() {
        case "por", "pt": return "pt-BR"
        case "eng", "en": return "en"
        case "spa": return "es"
        default: return OTAText.nonEmpty(language) ?? "und"
        }
    }
}

extension MediaStream {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        index = c.lenient(Int.self, .index) ?? 0
        type = c.lenient(String.self, .type)
        codec = c.lenient(String.self, .codec)
        language = c.lenient(String.self, .language)
        displayTitle = c.lenient(String.self, .displayTitle)
        title = c.lenient(String.self, .title)
        channels = c.lenient(Int.self, .channels)
        isDefault = c.lenient(Bool.self, .isDefault)
        isForced = c.lenient(Bool.self, .isForced)
        isHearingImpaired = c.lenient(Bool.self, .isHearingImpaired)
        isTextSubtitleStream = c.lenient(Bool.self, .isTextSubtitleStream)
        isExternal = c.lenient(Bool.self, .isExternal)
        path = c.lenient(String.self, .path)
        width = c.lenient(Int.self, .width)
        height = c.lenient(Int.self, .height)
        bitRate = c.lenient(Int.self, .bitRate)
    }
}

struct MediaSource: Codable, Hashable, Sendable {
    var id: String
    var container: String?
    var defaultAudioStreamIndex: Int?
    var mediaStreams: [MediaStream]?
    /// `Size` em bytes (assinatura da cópia, recursos.md §4).
    var size: Int64?
    /// `Bitrate` do arquivo inteiro.
    var bitrate: Int?

    init(id: String, container: String? = nil, defaultAudioStreamIndex: Int? = nil, mediaStreams: [MediaStream]? = nil,
         size: Int64? = nil) {
        self.id = id
        self.container = container
        self.defaultAudioStreamIndex = defaultAudioStreamIndex
        self.mediaStreams = mediaStreams
        self.size = size
    }

    enum CodingKeys: String, CodingKey {
        case id, container, defaultAudioStreamIndex, mediaStreams, size, bitrate
    }

    var streams: [MediaStream] { mediaStreams ?? [] }
    /// `audiosOf(ms)`
    var audioStreams: [MediaStream] { streams.filter { $0.isAudio } }
    /// `subsOf(ms)`: só legendas de texto
    var subtitleStreams: [MediaStream] { streams.filter { $0.isTextSubtitle } }
    var videoStream: MediaStream? { streams.first { $0.isVideo } }

    /// `canDirect(ms, audio)` (player.md §13): contêiner mp4/m4v/mov, primeiro vídeo h264,
    /// primeiro áudio aac/mp3 e o áudio escolhido é esse primeiro áudio.
    func canDirectPlay(audioIndex: Int?) -> Bool {
        let c = container ?? ""
        guard c.contains("mp4") || c.contains("m4v") || c.contains("mov") else { return false }
        guard let v = videoStream, v.codec == "h264" else { return false }
        guard let a = audioStreams.first else { return false }
        let codec = a.codec ?? ""
        guard codec.contains("aac") || codec.contains("mp3") else { return false }
        return audioIndex == a.index
    }
}

extension MediaSource {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = c.lenient(String.self, .id) ?? ""
        container = c.lenient(String.self, .container)
        defaultAudioStreamIndex = c.lenient(Int.self, .defaultAudioStreamIndex)
        mediaStreams = c.lenient([FailableDecodable<MediaStream>].self, .mediaStreams)?.compactMap { $0.value }
        size = c.lenient(Int64.self, .size) ?? c.lenient(Double.self, .size).map { Int64($0) }
        bitrate = c.lenient(Int.self, .bitrate)
    }
}

/// Um filme do Jellyfin (BaseItemDto), com os campos que o web usa.
struct BaseItem: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var originalTitle: String?
    var overview: String?
    var taglines: [String]?
    var genres: [String]?
    var productionYear: Int?
    var officialRating: String?
    var communityRating: Double?
    var runTimeTicks: Int64?
    var dateCreated: String?
    var premiereDate: String?
    var imageTags: ImageTags?
    var backdropImageTags: [String]?
    var userData: UserItemData?
    var people: [Person]?
    var mediaSources: [MediaSource]?
    var studios: [NameIdPair]?
    var type: String?
    /// `ProviderIds` (Tmdb/Imdb): dá a chave do filme (recursos.md §0.1, `movieKey`).
    var providerIds: ProviderIds?
    /// `Chapters` (só no item único, pedido com `Fields=Chapters`): o Modo cama espera o
    /// próximo capítulo (recursos.md §7.3).
    var chapters: [ItemChapter]?

    // MARK: Séries (spec/telas.md T9–T12)
    // Episódio: `SeriesId`, `SeriesName`, `SeasonId`, `SeasonName`, `ParentIndexNumber` (temporada),
    // `IndexNumber` (episódio), `IndexNumberEnd` (episódio duplo). Temporada: `IndexNumber`.
    // Série: `Status` ("Continuing"/"Ended"), `EndDate`, `ChildCount`.
    var seriesId: String?
    var seriesName: String?
    var seasonId: String?
    var seasonName: String?
    var indexNumber: Int?
    var indexNumberEnd: Int?
    var parentIndexNumber: Int?
    var childCount: Int?
    var recursiveItemCount: Int?
    var status: String?
    var endDate: String?
    /// Fundo da série no episódio (`epStill` do web: sem cena própria, usa o fundo da série).
    var parentBackdropItemId: String?
    var parentBackdropImageTags: [String]?
    var seriesPrimaryImageTag: String?

    init(id: String, name: String, originalTitle: String? = nil, overview: String? = nil,
         taglines: [String]? = nil, genres: [String]? = nil, productionYear: Int? = nil,
         officialRating: String? = nil, communityRating: Double? = nil, runTimeTicks: Int64? = nil,
         dateCreated: String? = nil, premiereDate: String? = nil, imageTags: ImageTags? = nil,
         backdropImageTags: [String]? = nil, userData: UserItemData? = nil, people: [Person]? = nil,
         mediaSources: [MediaSource]? = nil, studios: [NameIdPair]? = nil, type: String? = nil,
         providerIds: ProviderIds? = nil, chapters: [ItemChapter]? = nil,
         seriesId: String? = nil, seriesName: String? = nil, seasonId: String? = nil,
         seasonName: String? = nil, indexNumber: Int? = nil, indexNumberEnd: Int? = nil,
         parentIndexNumber: Int? = nil, childCount: Int? = nil, recursiveItemCount: Int? = nil,
         status: String? = nil, endDate: String? = nil, parentBackdropItemId: String? = nil,
         parentBackdropImageTags: [String]? = nil, seriesPrimaryImageTag: String? = nil) {
        self.id = id
        self.name = name
        self.originalTitle = originalTitle
        self.overview = overview
        self.taglines = taglines
        self.genres = genres
        self.productionYear = productionYear
        self.officialRating = officialRating
        self.communityRating = communityRating
        self.runTimeTicks = runTimeTicks
        self.dateCreated = dateCreated
        self.premiereDate = premiereDate
        self.imageTags = imageTags
        self.backdropImageTags = backdropImageTags
        self.userData = userData
        self.people = people
        self.mediaSources = mediaSources
        self.studios = studios
        self.type = type
        self.providerIds = providerIds
        self.chapters = chapters
        self.seriesId = seriesId
        self.seriesName = seriesName
        self.seasonId = seasonId
        self.seasonName = seasonName
        self.indexNumber = indexNumber
        self.indexNumberEnd = indexNumberEnd
        self.parentIndexNumber = parentIndexNumber
        self.childCount = childCount
        self.recursiveItemCount = recursiveItemCount
        self.status = status
        self.endDate = endDate
        self.parentBackdropItemId = parentBackdropItemId
        self.parentBackdropImageTags = parentBackdropImageTags
        self.seriesPrimaryImageTag = seriesPrimaryImageTag
    }

    enum CodingKeys: String, CodingKey {
        case id, name, originalTitle, overview, taglines, genres, productionYear, officialRating
        case communityRating, runTimeTicks, dateCreated, premiereDate, imageTags, backdropImageTags
        case userData, people, mediaSources, studios, type, providerIds, chapters
        case seriesId, seriesName, seasonId, seasonName, indexNumber, indexNumberEnd, parentIndexNumber
        case childCount, recursiveItemCount, status, endDate
        case parentBackdropItemId, parentBackdropImageTags, seriesPrimaryImageTag
    }

    static let ticksPerSecond: Double = 10_000_000

    // MARK: Tempo e progresso (home.md §1.9)

    /// `resumeSec`: posição salva em segundos (0 se já assistido ou nunca começado).
    var resumeSec: Double {
        guard userData?.played != true, let t = userData?.playbackPositionTicks, t > 0 else { return 0 }
        return Double(t) / BaseItem.ticksPerSecond
    }

    var hasResume: Bool { resumeSec > 0 }

    /// Duração em segundos (0 se não houver RunTimeTicks).
    var runtimeSec: Double { Double(runTimeTicks ?? 0) / BaseItem.ticksPerSecond }

    /// `pct` = min(100, resumeSec / runtimeSec × 100); 0 sem duração. A barra só aparece se > 0.
    var pct: Double {
        let total = runtimeSec
        guard total > 0 else { return 0 }
        return min(100, resumeSec / total * 100)
    }

    /// `leftSec` = max(0, duração − posição). Use com OTAFormat.faltam(_:).
    var leftSec: Double { max(0, runtimeSec - resumeSec) }

    var isPlayed: Bool { userData?.played == true }

    /// Cópia com o UserData trocado (cache da lista e filme aberto atualizados no lugar).
    func withUserData(_ ud: UserItemData?) -> BaseItem {
        var copy = self
        copy.userData = ud
        return copy
    }
    /// Favorito como veio do servidor. Na UI use `LibraryStore.isFavorite(_:)`,
    /// que considera a troca otimista.
    var isFavorite: Bool { userData?.isFavorite == true }

    var dateCreatedValue: Date? { JellyfinDate.parse(dateCreated) }
    var lastPlayedValue: Date? { JellyfinDate.parse(userData?.lastPlayedDate) }
    var premiereValue: Date? { JellyfinDate.parse(premiereDate) }

    // MARK: Classificação (home.md §1.8)

    /// OfficialRating sem o prefixo "BR-" e em maiúsculas ("14", "L", "PG-13"); nil se não houver.
    var ratingCode: String? {
        guard var r = OTAText.nonEmpty(officialRating) else { return nil }
        if r.lowercased().hasPrefix("br-") { r = String(r.dropFirst(3)) }
        let code = r.uppercased()
        return code.isEmpty ? nil : code
    }

    // MARK: Imagens (as URLs vêm do JellyfinClient)

    var primaryTag: String? { OTAText.nonEmpty(imageTags?.primary) }
    var logoTag: String? { OTAText.nonEmpty(imageTags?.logo) }
    var thumbTag: String? { OTAText.nonEmpty(imageTags?.thumb) }
    var backdropTag: String? { OTAText.nonEmpty(backdropImageTags?.first) }
    /// Existe alguma imagem para `wide(m)` (Backdrop → Thumb → Primary)?
    var hasWideImage: Bool { backdropTag != nil || thumbTag != nil || primaryTag != nil }

    // MARK: Textos

    /// Partes da linha de meta (`metaLine`): até `genres` gêneros, ano, duração e, se `score`,
    /// "★ 7,4". O selo de classificação vem à parte (ratingCode).
    func metaParts(genres maxGenres: Int, score: Bool = false) -> [String] {
        var parts = Array((genres ?? []).prefix(max(0, maxGenres)))
        if let y = productionYear, y != 0 { parts.append(String(y)) }
        if let t = runTimeTicks, t != 0 { parts.append(OTAFormat.runtime(runtimeSec)) }
        if score, let c = communityRating, c != 0 { parts.append(OTAFormat.score(c)) }
        return parts
    }

    /// Meta das grades: "2021 · 2h 05min" (ano e duração).
    var yearRuntimeLine: String {
        var parts: [String] = []
        if let y = productionYear, y != 0 { parts.append(String(y)) }
        if let t = runTimeTicks, t != 0 { parts.append(OTAFormat.runtime(runtimeSec)) }
        return parts.joined(separator: " · ")
    }

    /// Rótulo do cartaz: "{Name}, {Year}" (sem ano: só o nome); série: "{Name}, série, {Year}".
    var posterAccessibilityLabel: String {
        let base = isSeries ? "\(name), série" : name
        if let y = productionYear, y != 0 { return "\(base), \(y)" }
        return base
    }

    /// Rótulo do cartaz com o tique de visto (grades e fileira da saga): "{Name}, {Year}, visto".
    func posterAccessibilityLabel(seen: Bool) -> String {
        seen ? posterAccessibilityLabel + ", visto" : posterAccessibilityLabel
    }

    // MARK: Faixas

    var firstMediaSource: MediaSource? { mediaSources?.first }
    var audioStreams: [MediaStream] { firstMediaSource?.audioStreams ?? [] }
    var subtitleStreams: [MediaStream] { firstMediaSource?.subtitleStreams ?? [] }
    /// O botão/seção "Áudio e legendas" aparece se houver mais de um áudio ou alguma legenda de texto.
    var hasTrackChoices: Bool { audioStreams.count > 1 || !subtitleStreams.isEmpty }

    // MARK: Pessoas (telas.md §2.9 / §2.12)

    /// Até 18 atores e depois até 6 de direção/roteiro/produção.
    var castAndCrew: [Person] {
        let all = people ?? []
        let cast = all.filter { $0.type == "Actor" }.prefix(18)
        let crew = all.filter { ["Director", "Writer", "Producer"].contains($0.type ?? "") }.prefix(6)
        return Array(cast) + Array(crew)
    }

    /// Nomes de um tipo (até `limit`), ex.: names(ofType: "Director").
    func names(ofType type: String, limit: Int = 4) -> [String] {
        Array((people ?? []).filter { $0.type == type }.map { $0.name }.prefix(limit))
    }

    /// Texto normalizado para a busca: Name | OriginalTitle | ano | gêneros | pessoas.
    var searchHaystack: String {
        var fields: [String] = [name, originalTitle ?? "", productionYear.map { String($0) } ?? ""]
        fields += genres ?? []
        fields += (people ?? []).map { $0.name }
        return OTAText.norm(fields.joined(separator: " | "))
    }
}

extension BaseItem {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = c.lenient(String.self, .id), !id.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .id, in: c, debugDescription: "Item sem Id")
        }
        self.id = id
        name = c.lenient(String.self, .name) ?? ""
        originalTitle = c.lenient(String.self, .originalTitle)
        overview = c.lenient(String.self, .overview)
        taglines = c.lenient([String].self, .taglines)
        genres = c.lenient([String].self, .genres)
        productionYear = c.lenient(Int.self, .productionYear)
        officialRating = c.lenient(String.self, .officialRating)
        communityRating = c.lenient(Double.self, .communityRating)
        runTimeTicks = c.lenient(Int64.self, .runTimeTicks)
        dateCreated = c.lenient(String.self, .dateCreated)
        premiereDate = c.lenient(String.self, .premiereDate)
        imageTags = c.lenient(ImageTags.self, .imageTags)
        backdropImageTags = c.lenient([String].self, .backdropImageTags)
        userData = c.lenient(UserItemData.self, .userData)
        people = c.lenient([FailableDecodable<Person>].self, .people)?.compactMap { $0.value }
        mediaSources = c.lenient([FailableDecodable<MediaSource>].self, .mediaSources)?.compactMap { $0.value }
        studios = c.lenient([FailableDecodable<NameIdPair>].self, .studios)?.compactMap { $0.value }
        type = c.lenient(String.self, .type)
        providerIds = c.lenient(ProviderIds.self, .providerIds)
        chapters = c.lenient([FailableDecodable<ItemChapter>].self, .chapters)?.compactMap { $0.value }
        seriesId = OTAText.nonEmpty(c.lenient(String.self, .seriesId))
        seriesName = c.lenient(String.self, .seriesName)
        seasonId = OTAText.nonEmpty(c.lenient(String.self, .seasonId))
        seasonName = c.lenient(String.self, .seasonName)
        indexNumber = c.lenient(Int.self, .indexNumber)
        indexNumberEnd = c.lenient(Int.self, .indexNumberEnd)
        parentIndexNumber = c.lenient(Int.self, .parentIndexNumber)
        childCount = c.lenient(Int.self, .childCount)
        recursiveItemCount = c.lenient(Int.self, .recursiveItemCount)
        status = c.lenient(String.self, .status)
        endDate = c.lenient(String.self, .endDate)
        parentBackdropItemId = OTAText.nonEmpty(c.lenient(String.self, .parentBackdropItemId))
        parentBackdropImageTags = c.lenient([String].self, .parentBackdropImageTags)
        seriesPrimaryImageTag = c.lenient(String.self, .seriesPrimaryImageTag)
    }
}

// MARK: - Séries e episódios (spec/telas.md T9–T12, `isEp`/`epCode`/`epTitle`/`fullName` do web)

extension BaseItem {
    /// `Type == "Series"`.
    var isSeries: Bool { type == "Series" }
    /// `Type == "Episode"`.
    var isEpisode: Bool { type == "Episode" }
    /// `Type == "Season"`.
    var isSeason: Bool { type == "Season" }
    /// Série, temporada ou episódio (a chave é sempre `item:<Id>`, T12).
    var isTV: Bool { isSeries || isEpisode || isSeason }
    /// `isMovie(m)` do web: nem episódio nem série.
    var isMovie: Bool { !isEpisode && !isSeries }

    /// `epCode(e)`: "T1:E2" ("?" no número que faltar).
    var episodeLabel: String {
        let s = parentIndexNumber.map { String($0) } ?? "?"
        let e = indexNumber.map { String($0) } ?? "?"
        return "T\(s):E\(e)"
    }

    /// `epTitle(e)`: "T1:E2 · Nome".
    var episodeTitle: String { "\(episodeLabel) · \(name)" }

    /// `fullName(m)`: episódio → "Série · T1:E2 · Nome"; o resto → o nome.
    var fullName: String {
        guard isEpisode else { return name }
        return "\(seriesName ?? "") · \(episodeTitle)"
    }

    /// Página a abrir para este item: série → ela; episódio/temporada → a série dele; filme → nil.
    var seriesPageId: String? {
        if isSeries { return id }
        if isEpisode || isSeason { return OTAText.nonEmpty(seriesId) }
        return nil
    }

    /// `seasonName(s)` (temporada): 0 → "Especiais", n → "Temporada n", sem número → o nome.
    var seasonDisplayName: String {
        if let n = indexNumber { return n == 0 ? "Especiais" : "Temporada \(n)" }
        return name
    }

    var endDateValue: Date? { JellyfinDate.parse(endDate) }

    /// Anos da série (T9): "2019–2023" se `Status = Ended` e `EndDate` em outro ano; senão o ano
    /// de estreia; "" sem ano.
    var seriesYears: String {
        guard let y0 = productionYear, y0 != 0 else { return "" }
        if status == "Ended", let end = endDateValue {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "UTC") ?? .current
            let y1 = cal.component(.year, from: end)
            if y1 != y0 { return "\(y0)–\(y1)" }
        }
        return String(y0)
    }

    /// Situação (Informações, T9): "Em exibição" / "Encerrada" / "".
    var seriesStatusLabel: String {
        switch status ?? "" {
        case "Continuing": return "Em exibição"
        case "Ended": return "Encerrada"
        default: return ""
        }
    }
}

/// Que episódio ver agora numa série (`nextEpisode(eps)` do web, T9).
enum NextEpisodeKind: String, Hashable, Sendable {
    /// Nada começado: o primeiro ("Assistir T1:E1").
    case start
    /// O mais recente tem posição ("Continuar T1:E2").
    case resume
    /// O próximo não visto depois do último visto ("Assistir T1:E3").
    case next
    /// Tudo visto: o primeiro de novo, do zero ("Assistir de novo T1:E1").
    case again
}

struct NextEpisode: Hashable, Sendable {
    let episode: BaseItem
    let kind: NextEpisodeKind

    /// Começa do zero (só em `.again`, o `data-start="0"` do web); nil = do ponto salvo.
    var start: Double? { kind == .again ? 0 : nil }

    /// Linha acima do botão (T9): "Continuar: T1:E2 · Nome" / "A seguir: …" / "Você já viu tudo: …".
    var headline: String {
        let prefix: String
        switch kind {
        case .resume: prefix = "Continuar"
        case .again: prefix = "Você já viu tudo"
        case .start, .next: prefix = "A seguir"
        }
        return "\(prefix): \(episode.episodeTitle)"
    }

    /// Texto do botão principal: "Continuar T1:E2" / "Assistir de novo T1:E1" / "Assistir T1:E3".
    var buttonTitle: String {
        switch kind {
        case .resume: return "Continuar \(episode.episodeLabel)"
        case .again: return "Assistir de novo \(episode.episodeLabel)"
        case .start, .next: return "Assistir \(episode.episodeLabel)"
        }
    }

    /// Regra única (T9). `episodes` na ordem do `/Shows/{id}/Episodes` (temporada, episódio).
    /// Entre os episódios com `LastPlayedDate`, visto ou com posição, pega o mais recente; com
    /// posição → `.resume`; senão o próximo não visto depois dele (ou o primeiro não visto) →
    /// `.next`; nada começado → `.start`; tudo visto → `.again` com o primeiro. Lista vazia → nil.
    /// `userData` deixa quem chama aplicar o UserData mais novo (ex.: `library.userData(for:)`);
    /// o episódio devolvido já vem com esse UserData.
    static func pick(_ episodes: [BaseItem],
                     userData: (BaseItem) -> UserItemData? = { $0.userData }) -> NextEpisode? {
        guard !episodes.isEmpty else { return nil }
        let list = episodes.map { $0.withUserData(userData($0)) }
        func at(_ e: BaseItem) -> Double { e.lastPlayedValue?.timeIntervalSince1970 ?? 0 }
        var lastIndex: Int?
        for (i, e) in list.enumerated() where at(e) > 0 || e.isPlayed || e.resumeSec > 0 {
            // `reduce((a, b) => t(b) > t(a) ? b : a)`: no empate fica o primeiro.
            if let li = lastIndex {
                if at(e) > at(list[li]) { lastIndex = i }
            } else {
                lastIndex = i
            }
        }
        guard let li = lastIndex else { return NextEpisode(episode: list[0], kind: .start) }
        let last = list[li]
        if last.resumeSec > 0 { return NextEpisode(episode: last, kind: .resume) }
        let after = list[(li + 1)...].first(where: { !$0.isPlayed }) ?? list.first(where: { !$0.isPlayed })
        if let after { return NextEpisode(episode: after, kind: .next) }
        return NextEpisode(episode: list[0], kind: .again)
    }
}

/// Um capítulo do arquivo (`ChapterInfo` do Jellyfin): `StartPositionTicks` e `Name`.
struct ItemChapter: Codable, Hashable, Sendable {
    var startPositionTicks: Int64
    var name: String?

    init(startPositionTicks: Int64, name: String? = nil) {
        self.startPositionTicks = startPositionTicks
        self.name = name
    }

    enum CodingKeys: String, CodingKey {
        case startPositionTicks, name
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        startPositionTicks = c.lenient(Int64.self, .startPositionTicks)
            ?? c.lenient(Double.self, .startPositionTicks).map { Int64($0) }
            ?? 0
        name = c.lenient(String.self, .name)
    }

    /// Começo do capítulo em segundos.
    var startSeconds: Double { Double(startPositionTicks) / BaseItem.ticksPerSecond }
}

// MARK: - Chave do filme (recursos.md §0.1)

/// `ProviderIds` do Jellyfin (`{"Tmdb":"603","Imdb":"tt0133093"}`). O decodificador do app
/// já troca a primeira letra das chaves para minúscula; aqui a comparação ignora maiúsculas
/// e aceita número no lugar de texto.
struct ProviderIds: Codable, Hashable, Sendable {
    var tmdb: String?
    var imdb: String?

    init(tmdb: String? = nil, imdb: String? = nil) {
        self.tmdb = tmdb
        self.imdb = imdb
    }

    enum CodingKeys: String, CodingKey {
        case tmdb = "Tmdb"
        case imdb = "Imdb"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyCodingKey.self)
        var tmdb: String?
        var imdb: String?
        for key in c.allKeys {
            let value = c.lenient(String.self, key) ?? c.lenient(Int.self, key).map { String($0) }
            switch key.stringValue.lowercased() {
            case "tmdb": tmdb = OTAText.nonEmpty(value)
            case "imdb": imdb = OTAText.nonEmpty(value)
            default: break
            }
        }
        self.tmdb = tmdb
        self.imdb = imdb
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(tmdb, forKey: .tmdb)
        try c.encodeIfPresent(imdb, forKey: .imdb)
    }
}

/// Chave do filme (recursos.md §0.1): `tmdb:<ProviderIds.Tmdb>` quando há, senão `item:<Id>`.
/// Tudo o que o servidor da casa guarda sobre um filme usa esta chave (o `Id` do Jellyfin
/// muda quando o arquivo é trocado por uma cópia melhor).
enum MovieKey {
    static func make(itemId: String, tmdb: String?) -> String {
        if let t = tmdb?.trimmingCharacters(in: .whitespaces), !t.isEmpty { return "tmdb:" + t }
        return "item:" + itemId
    }
}

extension BaseItem {
    /// `tmdb:<id>` ou `item:<Id>` (recursos.md §0.1).
    /// Série, temporada e episódio: sempre `item:<Id>` (spec/telas.md T12; o TMDB de série é outra
    /// numeração e pode coincidir com o de um filme).
    var movieKey: String {
        if isTV { return "item:" + id }
        return MovieKey.make(itemId: id, tmdb: providerIds?.tmdb)
    }
}

/// `{ Items: [...] }`. Itens que não decodificam são pulados.
struct ItemsResponse: Decodable, Sendable {
    let items: [BaseItem]

    enum CodingKeys: String, CodingKey {
        case items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let raw = c.lenient([FailableDecodable<BaseItem>].self, .items) ?? []
        items = raw.compactMap { $0.value }
    }
}

// MARK: - Escolha de áudio e legenda (player.md §11)

struct TrackSelection: Hashable, Sendable {
    /// Índice (MediaStream.index) do áudio escolhido; nil se o arquivo não tiver áudio.
    var audio: Int?
    /// Índice da legenda; -1 = sem legendas.
    var sub: Int

    init(audio: Int?, sub: Int) {
        self.audio = audio
        self.sub = sub
    }

    /// `getSel(m)`: áudio português aac/mp3 → qualquer português → IsDefault → primeiro →
    /// DefaultAudioStreamIndex; legenda = a forçada no idioma do áudio escolhido, senão -1.
    static func defaults(for item: BaseItem) -> TrackSelection {
        let ms = item.firstMediaSource
        let audios = ms?.audioStreams ?? []
        let pick = audios.first(where: { a in
            let codec = a.codec ?? ""
            return a.isPortuguese && (codec.contains("aac") || codec.contains("mp3"))
        })
            ?? audios.first(where: { $0.isPortuguese })
            ?? audios.first(where: { $0.isDefault == true })
            ?? audios.first
        let audio = pick?.index ?? ms?.defaultAudioStreamIndex
        let audioLanguage = pick?.language
        let forced = (ms?.subtitleStreams ?? []).first { $0.isForced == true && $0.language == audioLanguage }
        return TrackSelection(audio: audio, sub: forced?.index ?? -1)
    }

    /// `setAudio(ms, sel, idx)`: troca o áudio; se a legenda atual era "sem" ou uma forçada,
    /// passa para a forçada do novo idioma (ou nenhuma).
    func changingAudio(to index: Int, in source: MediaSource?) -> TrackSelection {
        var next = self
        next.audio = index
        let subs = source?.subtitleStreams ?? []
        let current = subs.first { $0.index == sub }
        if sub == -1 || current?.isForced == true {
            let language = (source?.audioStreams ?? []).first { $0.index == index }?.language
            let forced = subs.first { $0.isForced == true && $0.language == language }
            next.sub = forced?.index ?? -1
        }
        return next
    }
}

// MARK: - Coleções, gêneros e prateleiras (home.md §5.3)

/// Coleção = filmes que começam com as mesmas duas palavras ("Jogos Vorazes", "Harry Potter").
struct MovieCollection: Identifiable, Hashable, Sendable {
    /// Chave normalizada (sem acento, minúsculas); é o que vai na rota `.grid(.colecao(key))`.
    let key: String
    /// Nome com a grafia da primeira ocorrência.
    let name: String
    /// Ordenados por ano (sem ano conta como 0).
    let items: [BaseItem]

    var id: String { key }
    /// O mais novo (último por ano): imagem do bloco e do banner.
    var newest: BaseItem? { items.last }
    /// "3 filmes" / "1 filme"
    var countLabel: String { OTAFormat.plural(items.count, "filme", "filmes") }
}

struct GenreGroup: Identifiable, Hashable, Sendable {
    let name: String
    let items: [BaseItem]
    var id: String { name }
}

/// Páginas em grade.
enum GridKind: Hashable, Sendable {
    /// "Todos os filmes", na ordem de `TodosOptions` (A–Z com as sagas em ordem, ou Recentes)
    case todos
    /// um gênero (nome como veio do Jellyfin), na ordem da biblioteca
    case genero(String)
    /// uma coleção pela chave (MovieCollection.key)
    case colecao(String)
}

struct GridContent: Sendable {
    let title: String
    let items: [BaseItem]
    /// A coleção, quando a página é de coleção e ela existe.
    let collection: MovieCollection?
    /// "Todos os filmes" com "Não vistos" ligado: o total da biblioteca (para "12 de 15 filmes").
    var filteredFrom: Int? = nil

    /// Mostra o banner da coleção (existe e o filme mais novo tem imagem larga);
    /// senão usa o cabeçalho simples.
    var showsBanner: Bool { collection?.newest?.hasWideImage == true }
    /// "{n} filme(s)", ou "{n} de {total} filmes" com o filtro "Não vistos".
    var countLabel: String {
        if let total = filteredFrom { return "\(items.count) de \(total) filmes" }
        return OTAFormat.plural(items.count, "filme", "filmes")
    }
    /// "Não vistos" ligado e a biblioteca tem filmes, mas todos já foram vistos
    /// ("Você já viu todos os filmes" + "Mostrar todos").
    var allSeen: Bool { items.isEmpty && (filteredFrom ?? 0) > 0 }
}

/// Escolha da página "Todos os filmes" (`cine.todos`, não é por pessoa).
struct TodosOptions: Codable, Hashable, Sendable {
    enum Sort: String, Codable, Sendable {
        case az
        case recent
    }

    var sort: Sort
    var unseen: Bool

    init(sort: Sort = .az, unseen: Bool = false) {
        self.sort = sort
        self.unseen = unseen
    }

    enum CodingKeys: String, CodingKey {
        case sort, unseen
    }

    /// Valor inválido → `az` / `false` (como o `todosOpts()` do web).
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sort = c.lenient(String.self, .sort).flatMap { Sort(rawValue: $0) } ?? .az
        unseen = c.lenient(Bool.self, .unseen) ?? false
    }
}

/// Um cartão de "Continue assistindo": um filme em andamento ou o próximo filme de uma saga.
struct ContinueEntry: Identifiable, Hashable, Sendable {
    let item: BaseItem
    /// Ordenação: o LastPlayedDate do próprio filme (em andamento) ou do último visto da saga.
    let at: Date
    /// Nome da saga quando o cartão é o "Próximo filme" (sem barra de progresso nem play).
    let sagaName: String?

    var id: String { item.id }
    var isNext: Bool { sagaName != nil }
    /// "Assistir {Name}, próximo filme de {saga}" / "Continuar {Name}, faltam {tempo}".
    /// Episódio (T10): "Continuar {Série}, T1:E2, {Nome}, faltam {tempo}" /
    /// "Assistir {Série}, próximo episódio, T1:E3, {Nome}".
    var accessibilityLabel: String {
        if item.isEpisode {
            let show = item.seriesName ?? ""
            if item.hasResume {
                return "Continuar \(show), \(item.episodeLabel), \(item.name), faltam \(OTAFormat.runtime(item.leftSec))"
            }
            return "Assistir \(show), próximo episódio, \(item.episodeLabel), \(item.name)"
        }
        if let saga = sagaName { return "Assistir \(item.name), próximo filme de \(saga)" }
        return "Continuar \(item.name), faltam \(OTAFormat.runtime(item.leftSec))"
    }
}

/// As regras do web para montar as prateleiras e páginas. `movies` é sempre a lista da
/// biblioteca na ordem do servidor (DateCreated decrescente).
enum Catalog {
    /// Destaques: os mais novos não assistidos primeiro, completados com os assistidos; até 6.
    static func featured(_ movies: [BaseItem]) -> [BaseItem] {
        let unseen = movies.filter { !$0.isPlayed }
        let seen = movies.filter { $0.isPlayed }
        return Array((unseen + seen).prefix(6))
    }

    /// "Continue assistindo" com o "Próximo filme" das sagas (home.md H10): os filmes em
    /// andamento mais, para cada saga sem nada em andamento cujo filme visto mais recentemente
    /// (Played, nos últimos 30 dias) tem um seguinte nem visto nem em andamento, esse seguinte.
    /// Tudo por `at` decrescente (estável).
    static func continueEntries(_ movies: [BaseItem], collections: [MovieCollection],
                                now: Date = Date()) -> [ContinueEntry] {
        let epoch = Date(timeIntervalSince1970: 0)
        func playedAt(_ m: BaseItem) -> Date { m.lastPlayedValue ?? epoch }
        var entries: [ContinueEntry] = movies.filter { $0.resumeSec > 0 }
            .map { ContinueEntry(item: $0, at: playedAt($0), sagaName: nil) }
        let window: TimeInterval = 30 * 86_400
        for c in collections {
            if c.items.contains(where: { $0.resumeSec > 0 }) { continue }
            let seen = c.items.filter { $0.isPlayed && now.timeIntervalSince(playedAt($0)) <= window }
            guard var last = seen.first else { continue }
            for m in seen.dropFirst() where playedAt(m) > playedAt(last) { last = m }
            guard let i = c.items.firstIndex(where: { $0.id == last.id }), i + 1 < c.items.count else { continue }
            let next = c.items[i + 1]
            if !next.isPlayed && !(next.resumeSec > 0) {
                entries.append(ContinueEntry(item: next, at: playedAt(last), sagaName: c.name))
            }
        }
        return entries.enumerated().sorted { a, b in
            if a.element.at != b.element.at { return a.element.at > b.element.at }
            return a.offset < b.offset
        }.map { $0.element }
    }

    /// `collapseSagas(list, cols)`: de cada saga fica um representante (o primeiro em
    /// andamento, senão o primeiro não visto, senão o primeiro), no lugar do primeiro dela.
    static func collapseSagas(_ list: [BaseItem], collections: [MovieCollection]) -> [BaseItem] {
        var sagaOf: [String: Int] = [:]
        for (i, c) in collections.enumerated() {
            for m in c.items where sagaOf[m.id] == nil { sagaOf[m.id] = i }
        }
        return HomeCatalog.collapseSagas(list, sagas: collections, sagaOf: sagaOf)
    }

    /// "Todos os filmes" (`todosList`): A–Z pela chave da saga (o nome da saga, ou o nome do
    /// filme fora de saga), depois ano e nome; Recentes por DateCreated decrescente.
    /// "Não vistos" tira os filmes com Played.
    static func todos(_ movies: [BaseItem], collections: [MovieCollection], options: TodosOptions) -> [BaseItem] {
        var sagaName: [String: String] = [:]
        for c in collections {
            for m in c.items { sagaName[m.id] = c.name }
        }
        let list = options.unseen ? movies.filter { !$0.isPlayed } : movies
        let indexed = Array(list.enumerated())
        switch options.sort {
        case .recent:
            let epoch = Date(timeIntervalSince1970: 0)
            return indexed.sorted { a, b in
                let da = a.element.dateCreatedValue ?? epoch
                let db = b.element.dateCreatedValue ?? epoch
                if da != db { return da > db }
                return a.offset < b.offset
            }.map { $0.element }
        case .az:
            let pt = Locale(identifier: "pt_BR")
            return indexed.sorted { a, b in
                let ka = sagaName[a.element.id] ?? a.element.name
                let kb = sagaName[b.element.id] ?? b.element.name
                let k = ka.compare(kb, options: [], range: nil, locale: pt)
                if k != .orderedSame { return k == .orderedAscending }
                let ya = a.element.productionYear ?? 0
                let yb = b.element.productionYear ?? 0
                if ya != yb { return ya < yb }
                let n = a.element.name.compare(b.element.name, options: [], range: nil, locale: pt)
                if n != .orderedSame { return n == .orderedAscending }
                return a.offset < b.offset
            }.map { $0.element }
        }
    }

    /// Continue assistindo: resumeSec > 0, pelo LastPlayedDate mais recente (estável).
    static func continueWatching(_ movies: [BaseItem]) -> [BaseItem] {
        let resume = movies.enumerated().filter { $0.element.resumeSec > 0 }
        return resume.sorted { a, b in
            let da = a.element.lastPlayedValue ?? Date(timeIntervalSince1970: 0)
            let db = b.element.lastPlayedValue ?? Date(timeIntervalSince1970: 0)
            if da != db { return da > db }
            return a.offset < b.offset
        }.map { $0.element }
    }

    /// Adicionados recentemente: os 20 primeiros.
    static func recentlyAdded(_ movies: [BaseItem]) -> [BaseItem] {
        Array(movies.prefix(20))
    }

    /// `collectionsOf(movies)` da versão atual do site (home.md "ATUALIZAÇÃO 2026-12-02"):
    /// agrupa por `norm(sagaName)`, grupos com mais de 1 filme, na ordem em que a saga
    /// aparece pela primeira vez; itens por ano crescente. É a mesma regra da Início, para a
    /// chave do bloco/fileira "Saga" achar o mesmo grupo na página da coleção.
    static func collections(_ movies: [BaseItem]) -> [MovieCollection] {
        HomeCatalog.collections(movies)
    }

    /// `genresOf(movies)`: todos os gêneros, por quantidade (desc) e depois nome (pt-BR).
    static func genres(_ movies: [BaseItem]) -> [GenreGroup] {
        var order: [String] = []
        var map: [String: [BaseItem]] = [:]
        for m in movies {
            for g in m.genres ?? [] {
                if map[g] == nil {
                    order.append(g)
                    map[g] = []
                }
                map[g]?.append(m)
            }
        }
        let groups = order.map { GenreGroup(name: $0, items: map[$0] ?? []) }
        return groups.sorted { a, b in
            if a.items.count != b.items.count { return a.items.count > b.items.count }
            return OTAText.ptBRAscending(a.name, b.name)
        }
    }

    /// Fileiras de gênero da Início: ≥ 2 filmes, não pode conter todos (se > 2 filmes),
    /// sem repetir o mesmo conjunto, no máximo 6.
    static func homeGenreRows(_ movies: [BaseItem]) -> [GenreGroup] {
        var seen = Set<String>()
        var rows: [GenreGroup] = []
        for g in genres(movies) {
            if g.items.count < 2 { continue }
            if g.items.count == movies.count && movies.count > 2 { continue }
            let signature = g.items.map { $0.id }.sorted().joined(separator: ",")
            if seen.contains(signature) { continue }
            seen.insert(signature)
            rows.append(g)
            if rows.count == 6 { break }
        }
        return rows
    }

    /// Palavras da busca: a consulta normalizada (sem acentos, minúsculas) quebrada nos espaços.
    static func searchWords(_ query: String) -> [String] {
        OTAText.norm(query.trimmingCharacters(in: .whitespacesAndNewlines))
            .split(whereSeparator: { $0.isWhitespace }).map { String($0) }
    }

    /// Busca do web: todas as palavras precisam aparecer, em qualquer ordem ("potter pedra"),
    /// na versão normalizada de Name | OriginalTitle | ano | gêneros | pessoas.
    /// Consulta vazia (depois de tirar espaços) devolve [] (a tela mostra "Navegar por gênero").
    static func search(_ movies: [BaseItem], query: String) -> [BaseItem] {
        let words = searchWords(query)
        guard !words.isEmpty else { return [] }
        return movies.filter { m in
            let hay = m.searchHaystack
            return words.allSatisfy { hay.contains($0) }
        }
    }

    /// Conteúdo das páginas em grade. Coleção inexistente → título "Todos os filmes" e lista vazia.
    static func grid(_ kind: GridKind, movies: [BaseItem], todos options: TodosOptions = TodosOptions()) -> GridContent {
        switch kind {
        case .todos:
            let sorted = todos(movies, collections: collections(movies), options: options)
            return GridContent(title: "Todos os filmes", items: sorted, collection: nil,
                               filteredFrom: options.unseen ? movies.count : nil)
        case .genero(let g):
            return GridContent(title: g, items: movies.filter { ($0.genres ?? []).contains(g) }, collection: nil)
        case .colecao(let key):
            if let c = collections(movies).first(where: { $0.key == key }) {
                return GridContent(title: c.name, items: c.items, collection: c)
            }
            return GridContent(title: "Todos os filmes", items: [], collection: nil)
        }
    }

    /// "Sortear um filme": um não assistido ao acaso, com cada saga representada só pelo
    /// filme da vez (`collapseSagas(nãoVistos, collectionsOf(todos))`); qualquer um se todos
    /// foram vistos.
    static func randomPick(_ movies: [BaseItem], collections: [MovieCollection]? = nil) -> BaseItem? {
        let fresh = movies.filter { !$0.isPlayed }
        if fresh.isEmpty { return movies.randomElement() }
        let sagas = collections ?? self.collections(movies)
        return collapseSagas(fresh, collections: sagas).randomElement()
    }
}

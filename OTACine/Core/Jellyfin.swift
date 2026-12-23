import Foundation
import Security

// MARK: - Erros

enum JellyfinError: Error, LocalizedError, Equatable {
    /// Endereço do servidor inválido.
    case badURL
    /// Sem usuário logado (nenhuma chamada foi feita).
    case notLoggedIn
    /// HTTP 401. Com sessão aberta, o cliente já avisou a sessão (que sai e mostra o toast).
    case unauthorized
    /// Outro status HTTP fora de 2xx.
    case http(Int)
    /// Falha de rede (sem conexão, timeout, TLS…).
    case network(String)
    /// Resposta num formato inesperado.
    case decoding
    /// A tarefa foi cancelada (ex.: a tela sumiu). Ignore em silêncio.
    case cancelled

    /// Status HTTP, quando houver (401 para `.unauthorized`).
    var statusCode: Int? {
        switch self {
        case .unauthorized: return 401
        case .http(let code): return code
        default: return nil
        }
    }

    var errorDescription: String? {
        switch self {
        case .badURL: return "Endereço do servidor inválido."
        case .notLoggedIn: return "Sem sessão."
        case .unauthorized: return "Sessão expirada."
        case .http(let code): return "Erro \(code) do servidor."
        case .network(let message): return message
        case .decoding: return "Resposta inesperada do servidor."
        case .cancelled: return "Cancelado."
        }
    }
}

// MARK: - Reprodução (tipos usados pelo player)

enum PlayMethod: String, Sendable {
    case directPlay = "DirectPlay"
    case transcode = "Transcode"
}

/// URL de vídeo escolhida pela regra `canDirect` (player.md §13).
struct PlaybackStream: Sendable, Equatable {
    let url: URL
    let playMethod: PlayMethod
    var isTranscode: Bool { playMethod == .transcode }
}

enum PlaybackEvent: Sendable {
    /// POST /Sessions/Playing
    case playing
    /// POST /Sessions/Playing/Progress
    case progress
    /// POST /Sessions/Playing/Stopped
    case stopped

    var path: String {
        switch self {
        case .playing: return "/Sessions/Playing"
        case .progress: return "/Sessions/Playing/Progress"
        case .stopped: return "/Sessions/Playing/Stopped"
        }
    }
}

/// Corpo dos três relatórios (player.md §14).
struct PlaybackReport: Encodable, Sendable, Equatable {
    var itemId: String
    var mediaSourceId: String
    var playSessionId: String
    var positionTicks: Int64
    var isPaused: Bool
    var canSeek: Bool
    var playMethod: String
    var audioStreamIndex: Int?
    var subtitleStreamIndex: Int

    init(itemId: String, mediaSourceId: String, playSessionId: String, positionSeconds: Double,
         isPaused: Bool, playMethod: PlayMethod, audioStreamIndex: Int?, subtitleStreamIndex: Int,
         canSeek: Bool = true) {
        self.itemId = itemId
        self.mediaSourceId = mediaSourceId
        self.playSessionId = playSessionId
        self.positionTicks = JellyfinClient.ticks(seconds: positionSeconds)
        self.isPaused = isPaused
        self.canSeek = canSeek
        self.playMethod = playMethod.rawValue
        self.audioStreamIndex = audioStreamIndex
        self.subtitleStreamIndex = subtitleStreamIndex
    }

    enum CodingKeys: String, CodingKey {
        case itemId = "ItemId"
        case mediaSourceId = "MediaSourceId"
        case playSessionId = "PlaySessionId"
        case positionTicks = "PositionTicks"
        case isPaused = "IsPaused"
        case canSeek = "CanSeek"
        case playMethod = "PlayMethod"
        case audioStreamIndex = "AudioStreamIndex"
        case subtitleStreamIndex = "SubtitleStreamIndex"
    }
}

// MARK: - Cliente

/// Cliente do Jellyfin. Valor imutável e Sendable: a SessionStore cria um novo a cada login.
/// Todos os caminhos são relativos ao endereço do servidor digitado pelo usuário
/// (o "/jf" do web JÁ faz parte desse endereço).
struct JellyfinClient: Sendable {
    static let clientName = "OTA Cine iOS"
    static let deviceName = "iPhone"
    static let version = "1.0.0"
    /// Campos da lista de filmes (home.md §8, igual ao web; `ProviderIds` dá a chave do filme,
    /// recursos.md §0.1).
    static let movieFields = "Overview,Genres,ProductionYear,OfficialRating,CommunityRating,RunTimeTicks,Taglines,People,MediaSources,DateCreated,OriginalTitle,ProviderIds"
    /// Campos da lista de séries (`SFIELDS` do web, spec/telas.md T9/T10).
    static let seriesFields = "Overview,Genres,ProductionYear,OfficialRating,CommunityRating,DateCreated,OriginalTitle,People,ChildCount,Status,EndDate,Studios"
    /// Campos dos episódios (`EFIELDS` do web).
    static let episodeFields = "Overview,MediaSources,DateCreated"

    let baseURL: URL
    let deviceId: String
    let token: String?
    let userId: String?
    /// Chamado (fora da main thread) quando uma chamada com token recebe 401.
    let onUnauthorized: (@Sendable () -> Void)?

    init(baseURL: URL, deviceId: String, token: String? = nil, userId: String? = nil,
         onUnauthorized: (@Sendable () -> Void)? = nil) {
        self.baseURL = baseURL
        self.deviceId = deviceId
        self.token = token
        self.userId = userId
        self.onUnauthorized = onUnauthorized
    }

    /// Cópia que não avisa a sessão em caso de 401 (usada no logout).
    func withoutUnauthorizedHandler() -> JellyfinClient {
        JellyfinClient(baseURL: baseURL, deviceId: deviceId, token: token, userId: userId, onUnauthorized: nil)
    }

    // MARK: Utilidades

    /// "otavio.ts.net:7443/jf/" → "https://otavio.ts.net:7443/jf" (sem barra no fim).
    static func normalizeServer(_ text: String) -> URL? {
        var t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return nil }
        let lower = t.lowercased()
        if !lower.hasPrefix("http://") && !lower.hasPrefix("https://") { t = "https://" + t }
        while t.hasSuffix("/") { t.removeLast() }
        guard let url = URL(string: t), url.host != nil else { return nil }
        return url
    }

    /// PlaySessionId novo: UUID sem hífens (32 hex).
    static func newPlaySessionId() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    /// floor(segundos × 1e7)
    static func ticks(seconds: Double) -> Int64 {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int64((seconds * BaseItem.ticksPerSecond).rounded(.down))
    }

    /// `MediaBrowser Client="OTA Cine iOS", Device="iPhone", DeviceId="…", Version="1.0.0"[, Token="…"]`
    var authorizationHeader: String {
        var h = "MediaBrowser Client=\"\(JellyfinClient.clientName)\", Device=\"\(JellyfinClient.deviceName)\", DeviceId=\"\(deviceId)\", Version=\"\(JellyfinClient.version)\""
        if let token, !token.isEmpty { h += ", Token=\"\(token)\"" }
        return h
    }

    /// Monta `base + path` com a query na ordem dada.
    func url(_ path: String, _ query: [URLQueryItem] = []) -> URL? {
        guard var comps = URLComponents(string: baseURL.absoluteString + path) else { return nil }
        if !query.isEmpty { comps.queryItems = query }
        return comps.url
    }

    private func requireUser() throws -> String {
        guard let userId, !userId.isEmpty, token != nil else { throw JellyfinError.notLoggedIn }
        return userId
    }

    // MARK: Transporte

    /// Faz a chamada e devolve o corpo. 401 → avisa a sessão (se houver token) e lança `.unauthorized`.
    @discardableResult
    func send(_ method: String, _ path: String, query: [URLQueryItem] = [], body: Data? = nil,
              timeout: TimeInterval = 30) async throws -> Data {
        guard let u = url(path, query) else { throw JellyfinError.badURL }
        var request = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        let auth = authorizationHeader
        request.setValue(auth, forHTTPHeaderField: "Authorization")
        request.setValue(auth, forHTTPHeaderField: "X-Emby-Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let result: (Data, URLResponse)
        do {
            result = try await URLSession.shared.data(for: request)
        } catch is CancellationError {
            throw JellyfinError.cancelled
        } catch let error as URLError {
            if error.code == .cancelled { throw JellyfinError.cancelled }
            throw JellyfinError.network(error.localizedDescription)
        } catch {
            throw JellyfinError.network(error.localizedDescription)
        }

        let data = result.0
        guard let http = result.1 as? HTTPURLResponse else { throw JellyfinError.http(0) }
        if http.statusCode == 401 {
            if token != nil { onUnauthorized?() }
            throw JellyfinError.unauthorized
        }
        guard (200..<300).contains(http.statusCode) else { throw JellyfinError.http(http.statusCode) }
        return data
    }

    func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try JellyfinJSON.makeDecoder().decode(type, from: data)
        } catch {
            throw JellyfinError.decoding
        }
    }

    func get<T: Decodable>(_ type: T.Type, _ path: String, query: [URLQueryItem] = []) async throws -> T {
        let data = try await send("GET", path, query: query)
        return try decode(type, from: data)
    }

    // MARK: Sessão

    /// POST /Users/AuthenticateByName {"Username","Pw"}.
    func authenticate(username: String, password: String) async throws -> AuthResult {
        let body = try JSONSerialization.data(withJSONObject: ["Username": username, "Pw": password])
        let data = try await send("POST", "/Users/AuthenticateByName", body: body)
        return try decode(AuthResult.self, from: data)
    }

    /// POST /Sessions/Logout (erros ignorados).
    func logout() async {
        _ = try? await send("POST", "/Sessions/Logout")
    }

    /// POST /Library/Refresh (só administrador; lança em qualquer falha).
    func refreshLibrary() async throws {
        try await send("POST", "/Library/Refresh")
    }

    // MARK: Biblioteca

    /// Lista de filmes (home.md §8): ordem DateCreated decrescente.
    func movies() async throws -> [BaseItem] {
        let uid = try requireUser()
        let response = try await get(ItemsResponse.self, "/Items", query: [
            URLQueryItem(name: "userId", value: uid),
            URLQueryItem(name: "IncludeItemTypes", value: "Movie"),
            URLQueryItem(name: "Recursive", value: "true"),
            URLQueryItem(name: "SortBy", value: "DateCreated"),
            URLQueryItem(name: "SortOrder", value: "Descending"),
            URLQueryItem(name: "Fields", value: JellyfinClient.movieFields),
            URLQueryItem(name: "EnableUserData", value: "true"),
        ])
        return response.items
    }

    // MARK: Séries (spec/telas.md T9/T10, `loadSeries`/`loadTvUpNext`/`loadEpisodes` do web)

    /// Lista de séries: `/Items?userId=…&IncludeItemTypes=Series&Recursive=true&SortBy=DateCreated&
    /// SortOrder=Descending&Fields=<seriesFields>&EnableUserData=true` (ordem de chegada).
    func series() async throws -> [BaseItem] {
        let uid = try requireUser()
        let response = try await get(ItemsResponse.self, "/Items", query: [
            URLQueryItem(name: "userId", value: uid),
            URLQueryItem(name: "IncludeItemTypes", value: "Series"),
            URLQueryItem(name: "Recursive", value: "true"),
            URLQueryItem(name: "SortBy", value: "DateCreated"),
            URLQueryItem(name: "SortOrder", value: "Descending"),
            URLQueryItem(name: "Fields", value: JellyfinClient.seriesFields),
            URLQueryItem(name: "EnableUserData", value: "true"),
        ])
        return response.items
    }

    /// Temporadas: `GET /Shows/{id}/Seasons?userId=…&EnableUserData=true` (ordem do Jellyfin).
    func seasons(seriesId: String) async throws -> [BaseItem] {
        let uid = try requireUser()
        let response = try await get(ItemsResponse.self, "/Shows/\(seriesId)/Seasons", query: [
            URLQueryItem(name: "userId", value: uid),
            URLQueryItem(name: "EnableUserData", value: "true"),
        ])
        return response.items
    }

    /// Episódios: `GET /Shows/{id}/Episodes?userId=…[&seasonId=…]&Fields=Overview,MediaSources,
    /// DateCreated&EnableUserData=true`, já na ordem temporada/episódio. Só `Type == "Episode"`.
    /// O web pede a série inteira (sem `seasonId`) e agrupa por temporada no app.
    func episodes(seriesId: String, seasonId: String? = nil) async throws -> [BaseItem] {
        let uid = try requireUser()
        var query = [URLQueryItem(name: "userId", value: uid)]
        if let seasonId, !seasonId.isEmpty {
            query.append(URLQueryItem(name: "seasonId", value: seasonId))
        }
        query += [
            URLQueryItem(name: "Fields", value: JellyfinClient.episodeFields),
            URLQueryItem(name: "EnableUserData", value: "true"),
        ]
        let response = try await get(ItemsResponse.self, "/Shows/\(seriesId)/Episodes", query: query)
        return response.items.filter { $0.isEpisode }
    }

    /// Próximo episódio de cada série que a pessoa está vendo: `GET /Shows/NextUp?Limit=20&
    /// disableFirstEpisode=true&enableResumable=false&userId=…&Fields=…&EnableUserData=true`.
    func nextUp(limit: Int = 20) async throws -> [BaseItem] {
        let uid = try requireUser()
        let response = try await get(ItemsResponse.self, "/Shows/NextUp", query: [
            URLQueryItem(name: "Limit", value: String(limit)),
            URLQueryItem(name: "disableFirstEpisode", value: "true"),
            URLQueryItem(name: "enableResumable", value: "false"),
            URLQueryItem(name: "userId", value: uid),
            URLQueryItem(name: "Fields", value: JellyfinClient.episodeFields),
            URLQueryItem(name: "EnableUserData", value: "true"),
        ])
        return response.items
    }

    /// Episódios começados: `GET /Users/{u}/Items/Resume?IncludeItemTypes=Episode&MediaTypes=Video&
    /// Limit=20&userId=…&Fields=…&EnableUserData=true`.
    func resumeEpisodes(limit: Int = 20) async throws -> [BaseItem] {
        let uid = try requireUser()
        let response = try await get(ItemsResponse.self, "/Users/\(uid)/Items/Resume", query: [
            URLQueryItem(name: "IncludeItemTypes", value: "Episode"),
            URLQueryItem(name: "MediaTypes", value: "Video"),
            URLQueryItem(name: "Limit", value: String(limit)),
            URLQueryItem(name: "userId", value: uid),
            URLQueryItem(name: "Fields", value: JellyfinClient.episodeFields),
            URLQueryItem(name: "EnableUserData", value: "true"),
        ])
        return response.items
    }

    /// "Continue assistindo" das séries (`loadTvUpNext` do web, T10): os começados e depois os
    /// próximos (as duas chamadas juntas; a que falhar conta como vazia), um episódio por série
    /// (o primeiro que aparecer). Quem chama tira as séries escondidas neste aparelho
    /// (`LocalPrefs.tvHidden`).
    func tvUpNext() async -> [BaseItem] {
        async let resumed = try? resumeEpisodes()
        async let upNext = try? nextUp()
        let first = (await resumed) ?? []
        let second = (await upNext) ?? []
        var seen = Set<String>()
        var out: [BaseItem] = []
        for e in first + second where e.isEpisode {
            let sid = e.seriesId ?? ""
            if seen.contains(sid) { continue }
            seen.insert(sid)
            out.append(e)
        }
        return out
    }

    /// Posição salva de um item (POST de UserData só com `PlaybackPositionTicks`): é o que o web
    /// faz em "Tirar de Continue assistindo" da série (0) e no Desfazer (a posição antiga).
    @discardableResult
    func setPlaybackPosition(itemId: String, ticks: Int64) async throws -> UserItemData? {
        try await postUserData(itemId: itemId, patch: UserDataPatch(playbackPositionTicks: max(0, ticks)))
    }

    /// GET /Items/{id}?userId=…&Fields=Chapters; em 404/405 tenta GET /Users/{userId}/Items/{id}.
    /// `Chapters`: o Modo cama espera o fim da cena pelo próximo capítulo (recursos.md §7.3).
    func item(id: String) async throws -> BaseItem {
        let uid = try requireUser()
        do {
            return try await get(BaseItem.self, "/Items/\(id)", query: [
                URLQueryItem(name: "userId", value: uid),
                URLQueryItem(name: "Fields", value: "Chapters"),
            ])
        } catch let error as JellyfinError {
            if error.statusCode == 404 || error.statusCode == 405 {
                return try await get(BaseItem.self, "/Users/\(uid)/Items/\(id)",
                                     query: [URLQueryItem(name: "Fields", value: "Chapters")])
            }
            throw error
        }
    }

    /// GET /Items/{id}/Similar?userId=…&limit=12&Fields=Genres,RunTimeTicks
    func similar(id: String, limit: Int = 12) async throws -> [BaseItem] {
        let uid = try requireUser()
        let response = try await get(ItemsResponse.self, "/Items/\(id)/Similar", query: [
            URLQueryItem(name: "userId", value: uid),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "Fields", value: "Genres,RunTimeTicks"),
        ])
        return response.items
    }

    /// POST (favoritar) ou DELETE (desfavoritar) /UserFavoriteItems/{id}?userId=…;
    /// em 404/405 repete o mesmo método em /Users/{userId}/FavoriteItems/{id}.
    func setFavorite(_ favorite: Bool, itemId: String) async throws {
        let uid = try requireUser()
        let method = favorite ? "POST" : "DELETE"
        do {
            try await send(method, "/UserFavoriteItems/\(itemId)", query: [URLQueryItem(name: "userId", value: uid)])
        } catch let error as JellyfinError {
            if error.statusCode == 404 || error.statusCode == 405 {
                try await send(method, "/Users/\(uid)/FavoriteItems/\(itemId)")
                return
            }
            throw error
        }
    }

    /// Lê um `UserItemDataDto` de uma resposta; corpo vazio, `null` ou fora do formato → nil
    /// (quem chamou aplica o valor esperado localmente).
    static func optionalUserData(_ data: Data) -> UserItemData? {
        guard !data.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              object is [String: Any] else { return nil }
        return try? JellyfinJSON.makeDecoder().decode(UserItemData.self, from: data)
    }

    /// Marcar como visto (POST) / não visto (DELETE) em /UserPlayedItems/{id}?userId=…;
    /// em 404/405 repete o mesmo método em /Users/{userId}/PlayedItems/{id}.
    /// Devolve o UserData da resposta (nil se não veio).
    func setPlayed(_ played: Bool, itemId: String) async throws -> UserItemData? {
        let uid = try requireUser()
        let method = played ? "POST" : "DELETE"
        let data: Data
        do {
            data = try await send(method, "/UserPlayedItems/\(itemId)", query: [URLQueryItem(name: "userId", value: uid)])
        } catch let error as JellyfinError {
            guard error.statusCode == 404 || error.statusCode == 405 else { throw error }
            data = try await send(method, "/Users/\(uid)/PlayedItems/\(itemId)")
        }
        return JellyfinClient.optionalUserData(data)
    }

    /// POST /UserItems/{id}/UserData?userId=… com o corpo em PascalCase ("Tirar de Continue
    /// assistindo" e "Desfazer"); em 404/405 tenta POST /Users/{userId}/Items/{id}/UserData.
    /// Devolve o UserData da resposta (nil se não veio).
    func postUserData(itemId: String, patch: UserDataPatch) async throws -> UserItemData? {
        let uid = try requireUser()
        guard let body = try? JSONEncoder().encode(patch) else { throw JellyfinError.decoding }
        let data: Data
        do {
            data = try await send("POST", "/UserItems/\(itemId)/UserData",
                                  query: [URLQueryItem(name: "userId", value: uid)], body: body)
        } catch let error as JellyfinError {
            guard error.statusCode == 404 || error.statusCode == 405 else { throw error }
            data = try await send("POST", "/Users/\(uid)/Items/\(itemId)/UserData", body: body)
        }
        return JellyfinClient.optionalUserData(data)
    }

    // MARK: Relatórios de reprodução

    /// POST /Sessions/Playing[/Progress|/Stopped]. Erros são engolidos (como no web).
    func report(_ event: PlaybackEvent, _ report: PlaybackReport) async {
        guard let body = try? JSONEncoder().encode(report) else { return }
        _ = try? await send("POST", event.path, body: body, timeout: 15)
    }

    /// DELETE /Videos/ActiveEncodings?deviceId=…&playSessionId=… (ao fechar ou trocar o áudio
    /// quando o modo era Transcode). Erros ignorados.
    func stopTranscoding(playSessionId: String) async {
        _ = try? await send("DELETE", "/Videos/ActiveEncodings", query: [
            URLQueryItem(name: "deviceId", value: deviceId),
            URLQueryItem(name: "playSessionId", value: playSessionId),
        ], timeout: 15)
    }

    // MARK: URLs de imagem (home.md §8 / telas.md §12.3)

    /// `/Items/{id}/Images/{type}?maxWidth=…&quality=88&tag=…`; nil sem tag.
    /// Para Backdrop use `backdropURL` (o caminho tem "/0").
    func imageURL(itemId: String, type: String, tag: String?, maxWidth: Int, quality: Int = 88) -> URL? {
        guard let tag, !tag.isEmpty else { return nil }
        return url("/Items/\(itemId)/Images/\(type)", [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "quality", value: String(quality)),
            URLQueryItem(name: "tag", value: tag),
        ])
    }

    /// Cartaz: Primary (padrão maxWidth 420).
    func primaryURL(_ item: BaseItem, maxWidth: Int = 420) -> URL? {
        imageURL(itemId: item.id, type: "Primary", tag: item.primaryTag, maxWidth: maxWidth)
    }

    /// Logo do título (destaque 760, detalhe 820).
    func logoURL(_ item: BaseItem, maxWidth: Int) -> URL? {
        imageURL(itemId: item.id, type: "Logo", tag: item.logoTag, maxWidth: maxWidth)
    }

    func thumbURL(_ item: BaseItem, maxWidth: Int) -> URL? {
        imageURL(itemId: item.id, type: "Thumb", tag: item.thumbTag, maxWidth: maxWidth)
    }

    /// `/Items/{id}/Images/Backdrop/0?maxWidth=…&quality=88&tag={BackdropImageTags[0]}`
    func backdropURL(_ item: BaseItem, maxWidth: Int) -> URL? {
        guard let tag = item.backdropTag else { return nil }
        return url("/Items/\(item.id)/Images/Backdrop/0", [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "quality", value: "88"),
            URLQueryItem(name: "tag", value: tag),
        ])
    }

    /// `wide(m, w)`: Backdrop → Thumb → Primary (destaque 1920, detalhe 1920, coleção 760,
    /// banner 1920, gênero 560, upnext 720).
    func wideURL(_ item: BaseItem, maxWidth: Int) -> URL? {
        backdropURL(item, maxWidth: maxWidth) ?? thumbURL(item, maxWidth: maxWidth) ?? primaryURL(item, maxWidth: maxWidth)
    }

    /// Cartão "Continue assistindo": Thumb 720, senão wide 720.
    func upNextURL(_ item: BaseItem) -> URL? {
        thumbURL(item, maxWidth: 720) ?? wideURL(item, maxWidth: 720)
    }

    /// Cena do episódio (`epStill(e, w)` do web): `Images/Primary` do episódio; sem ela, o fundo
    /// da série (`/Items/{ParentBackdropItemId}/Images/Backdrop/0?…&tag={ParentBackdropImageTags[0]}`).
    /// Larguras do web: Continue assistindo 720, lista de episódios 640, cartão Próximo 480.
    func episodeStillURL(_ episode: BaseItem, maxWidth: Int) -> URL? {
        if let own = primaryURL(episode, maxWidth: maxWidth) { return own }
        guard let parent = episode.parentBackdropItemId,
              let tag = OTAText.nonEmpty(episode.parentBackdropImageTags?.first) else { return nil }
        return url("/Items/\(parent)/Images/Backdrop/0", [
            URLQueryItem(name: "maxWidth", value: String(maxWidth)),
            URLQueryItem(name: "quality", value: "88"),
            URLQueryItem(name: "tag", value: tag),
        ])
    }

    /// Foto da pessoa: `/Items/{personId}/Images/Primary?maxWidth=260&quality=85&tag=…`.
    func personURL(_ person: Person, maxWidth: Int = 260) -> URL? {
        guard !person.id.isEmpty else { return nil }
        return imageURL(itemId: person.id, type: "Primary", tag: person.primaryImageTag, maxWidth: maxWidth, quality: 85)
    }

    // MARK: URLs de vídeo e legenda (player.md §13)

    /// Direto (`stream.mp4?static=true`) quando `canDirectPlay`; senão HLS (`master.m3u8`) com transcodificação.
    func stream(for item: BaseItem, source: MediaSource, audioIndex: Int?, playSessionId: String) -> PlaybackStream? {
        let key = token ?? ""
        if source.canDirectPlay(audioIndex: audioIndex) {
            guard let u = url("/Videos/\(item.id)/stream.mp4", [
                URLQueryItem(name: "static", value: "true"),
                URLQueryItem(name: "mediaSourceId", value: source.id),
                URLQueryItem(name: "ApiKey", value: key),
            ]) else { return nil }
            return PlaybackStream(url: u, playMethod: .directPlay)
        }
        var query = [
            URLQueryItem(name: "mediaSourceId", value: source.id),
            URLQueryItem(name: "ApiKey", value: key),
            URLQueryItem(name: "DeviceId", value: deviceId),
            URLQueryItem(name: "PlaySessionId", value: playSessionId),
        ]
        if let audioIndex {
            query.append(URLQueryItem(name: "AudioStreamIndex", value: String(audioIndex)))
        }
        query += [
            URLQueryItem(name: "VideoCodec", value: "h264"),
            URLQueryItem(name: "AudioCodec", value: "aac"),
            URLQueryItem(name: "TranscodingMaxAudioChannels", value: "2"),
            URLQueryItem(name: "SegmentContainer", value: "ts"),
            URLQueryItem(name: "MinSegments", value: "1"),
            URLQueryItem(name: "BreakOnNonKeyFrames", value: "True"),
            // Vídeo sempre recodificado (player.md, atualização 2026-12-09): copiando, o Jellyfin só
            // corta no quadro-chave e o relógio do HLS sai alguns segundos do filme quando começa no
            // meio; a legenda ficava fora da fala.
            URLQueryItem(name: "AllowVideoStreamCopy", value: "false"),
        ]
        // Sem VideoBitrate o Jellyfin recodifica no mínimo (416x234): pede a qualidade do próprio
        // arquivo, entre 6 e 25 Mbps (`streamUrl` do site).
        let video = source.videoStream
        let origem = Double(video?.bitRate ?? source.bitrate ?? 8_000_000)
        query += [
            URLQueryItem(name: "VideoBitrate", value: String(Int(min(max(origem * 1.3, 6_000_000), 25_000_000)))),
            URLQueryItem(name: "AudioBitrate", value: "192000"),
            URLQueryItem(name: "MaxWidth", value: String(video?.width ?? 1920)),
            URLQueryItem(name: "MaxHeight", value: String(video?.height ?? 1080)),
        ]
        guard let u = url("/Videos/\(item.id)/master.m3u8", query) else { return nil }
        return PlaybackStream(url: u, playMethod: .transcode)
    }

    /// Legenda WebVTT: `/Videos/{itemId}/{mediaSourceId}/Subtitles/{index}/0/Stream.vtt?ApiKey=…`.
    func subtitleURL(itemId: String, mediaSourceId: String, streamIndex: Int) -> URL? {
        url("/Videos/\(itemId)/\(mediaSourceId)/Subtitles/\(streamIndex)/0/Stream.vtt", [
            URLQueryItem(name: "ApiKey", value: token ?? ""),
        ])
    }
}

// MARK: - Armazenamento local

/// Token no Keychain; se o Keychain falhar (assinatura caseira), cai para UserDefaults.
enum TokenStore {
    private static let service = "br.ota.cine"
    private static let account = "jellyfin-token"

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func set(_ value: String?) {
        SecItemDelete(baseQuery as CFDictionary)
        UserDefaults.standard.removeObject(forKey: account)
        guard let value, let data = value.data(using: .utf8) else { return }
        var add = baseQuery
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        if SecItemAdd(add as CFDictionary, nil) != errSecSuccess {
            UserDefaults.standard.set(value, forKey: account)
        }
    }

    static func get() -> String? {
        var q = baseQuery
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
           let data = out as? Data, let s = String(data: data, encoding: .utf8) {
            return s
        }
        return UserDefaults.standard.string(forKey: account)
    }
}

/// DeviceId persistido (32 hex, como o `cine.device` do web).
enum DeviceIdentity {
    private static let key = "deviceId"

    static var current: String {
        let d = UserDefaults.standard
        if let saved = d.string(forKey: key), !saved.isEmpty { return saved }
        let fresh = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        d.set(fresh, forKey: key)
        return fresh
    }
}

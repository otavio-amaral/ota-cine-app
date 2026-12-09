import Foundation

// SyncPlay do Jellyfin (spec/recursos.md §2.1–§2.2 e spec/syncplay-notas.md): a WebSocket
// (`/socket?ApiKey=…`, com o cabeçalho Authorization também), o KeepAlive, o relógio
// (`GET /GetUtcTime`, amostra de menor ida-e-volta) e os pedidos REST. Quem decide o que
// fazer com os eventos é a SessaoStore.

// MARK: - Relógio e datas

enum SyncTime {
    /// Agora em ms desde 1970 (relógio do aparelho).
    static func nowMs() -> Double {
        Date().timeIntervalSince1970 * 1000
    }

    private static let base: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f
    }()

    private static let output: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
        return f
    }()

    /// "2026-12-06T21:00:01.5123456Z" → ms. O Jellyfin manda de 1 a 7 casas na fração
    /// (notas §2): lê os 19 primeiros caracteres em UTC e só os 3 primeiros dígitos da fração.
    static func parseMs(_ string: String?) -> Double? {
        guard let s = string, s.count >= 19 else { return nil }
        guard let date = base.date(from: String(s.prefix(19))) else { return nil }
        var ms = date.timeIntervalSince1970 * 1000
        let rest = s.dropFirst(19)
        if rest.first == "." {
            var digits = ""
            for ch in rest.dropFirst() {
                guard ch.isASCII, ch.isNumber else { break }
                if digits.count < 3 { digits.append(ch) }
            }
            while digits.count < 3 { digits.append("0") }
            ms += Double(Int(digits) ?? 0)
        }
        return ms
    }

    /// ms → "2026-12-06T21:00:01.512Z" (o `toISOString()` do web).
    static func iso(_ ms: Double) -> String {
        output.string(from: Date(timeIntervalSince1970: ms / 1000))
    }
}

// MARK: - Tipos

/// `SyncPlayCommand.Data`.
struct SyncPlayCommand: Equatable, Sendable {
    let groupId: String
    let playlistItemId: String
    let whenMs: Double
    let positionTicks: Int64
    /// `Unpause` | `Pause` | `Seek` | `Stop`
    let command: String
    let emittedAtMs: Double

    var positionSeconds: Double { Double(positionTicks) / BaseItem.ticksPerSecond }

    /// Mesmo When + PositionTicks + Command + PlaylistItemId (o eco do `Unpause` depois de cada
    /// Ready chega igual: não roda de novo, só confere o estado do player).
    func isSame(as other: SyncPlayCommand) -> Bool {
        abs(whenMs - other.whenMs) < 1 && positionTicks == other.positionTicks
            && command == other.command && SyncPlayClient.sameId(playlistItemId, other.playlistItemId)
    }
}

struct SyncPlayQueueItem: Equatable, Sendable {
    let itemId: String
    let playlistItemId: String
}

/// `PlayQueue.Data`.
struct SyncPlayQueue: Equatable, Sendable {
    let reason: String
    let lastUpdateMs: Double
    let playlist: [SyncPlayQueueItem]
    let playingIndex: Int
    let startPositionTicks: Int64
    let isPlaying: Bool
}

/// `GroupInfoDto` (`GET /SyncPlay/List`, `GroupJoined`).
struct SyncPlayGroup: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let state: String
    /// Nomes de usuário (quem está no grupo, incluindo quem pergunta).
    let participants: [String]

    init(id: String, name: String, state: String, participants: [String]) {
        self.id = id
        self.name = name
        self.state = state
        self.participants = participants
    }

    init(dict: [String: Any], fallbackId: String = "") {
        id = CasaJSON.string(dict["GroupId"]) ?? fallbackId
        name = (dict["GroupName"] as? String) ?? ""
        state = (dict["State"] as? String) ?? ""
        participants = (dict["Participants"] as? [Any] ?? []).compactMap { $0 as? String }
    }
}

enum SyncPlayEvent: Sendable {
    case command(SyncPlayCommand)
    case groupJoined(SyncPlayGroup, lastUpdatedMs: Double?)
    case userJoined(String)
    case userLeft(String)
    case groupLeft
    case playQueue(SyncPlayQueue)
    case stateUpdate(state: String, reason: String)
    case notInGroup
    case groupDoesNotExist
    case libraryAccessDenied
}

// MARK: - Cliente

/// Uma WebSocket por sessão (a SessaoStore cria outra a cada sessão e a cada reconexão).
/// Tudo na fila principal; os eventos chegam por `onEvent`.
@MainActor
final class SyncPlayClient {
    let client: JellyfinClient

    var onEvent: (@MainActor (SyncPlayEvent) -> Void)?
    /// A WebSocket que estava aberta caiu sem a gente pedir.
    var onDisconnect: (@MainActor () -> Void)?

    /// Já chegou a primeira mensagem do servidor (o `ForceKeepAlive` de abertura).
    private(set) var isOpen = false
    /// Já está num grupo (o `Ping` só vale dentro de um: fora dele o servidor responde 403).
    var inGroup = false

    private var socket: URLSessionWebSocketTask?
    private var receiveTask: Task<Void, Never>?
    private var keepAliveTask: Task<Void, Never>?
    private var timeSyncTask: Task<Void, Never>?
    private var keepAliveInterval: Double = 0
    private var failed = false
    private var closedByUs = false

    /// Amostras do relógio (as 8 últimas): desvio para o servidor e ida-e-volta, em ms.
    private var samples: [(offset: Double, delay: Double)] = []
    /// Desvio do relógio: `servidor = aparelho + offsetMs`.
    private(set) var offsetMs: Double = 0
    /// Metade da menor ida-e-volta medida (ms).
    private(set) var pingMs: Double = 500
    private(set) var hasTimeSample = false

    init(client: JellyfinClient) {
        self.client = client
    }

    /// Agora no relógio do servidor (ms).
    var serverNowMs: Double { SyncTime.nowMs() + offsetMs }

    // MARK: Conexão

    /// `wss://host:7443/jf/socket?ApiKey=<token>&deviceId=<deviceId>` (a base do Jellyfin com
    /// `/socket` no fim; o proxy do site tira o `/jf`).
    func socketURL() -> URL? {
        guard let token = client.token, !token.isEmpty,
              var comps = URLComponents(url: client.baseURL, resolvingAgainstBaseURL: false) else { return nil }
        switch comps.scheme?.lowercased() {
        case "https": comps.scheme = "wss"
        case "http": comps.scheme = "ws"
        default: return nil
        }
        var path = comps.path
        while path.hasSuffix("/") { path.removeLast() }
        comps.path = path + "/socket"
        comps.queryItems = [
            URLQueryItem(name: "ApiKey", value: token),
            URLQueryItem(name: "deviceId", value: client.deviceId),
        ]
        return comps.url
    }

    /// Abre a WebSocket, espera a primeira mensagem (até `timeout`) e tira a primeira amostra
    /// do relógio. false = não conectou (a WebSocket já foi fechada).
    func connect(timeout: TimeInterval = 8) async -> Bool {
        guard socket == nil, let url = socketURL() else { return false }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue(client.authorizationHeader, forHTTPHeaderField: "Authorization")
        let ws = URLSession.shared.webSocketTask(with: request)
        socket = ws
        failed = false
        closedByUs = false
        ws.resume()
        startReceiving(ws)
        let deadline = Date().addingTimeInterval(timeout)
        while !isOpen && !failed && socket === ws && Date() < deadline {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard isOpen, socket === ws else {
            close()
            return false
        }
        await syncTime()
        startTimeSyncLoop()
        return socket === ws
    }

    /// Fecha a WebSocket (fechar encerra a sessão no servidor, que tira a gente do grupo).
    func close() {
        closedByUs = true
        teardownSocket()
    }

    private func teardownSocket() {
        receiveTask?.cancel()
        keepAliveTask?.cancel()
        timeSyncTask?.cancel()
        receiveTask = nil
        keepAliveTask = nil
        timeSyncTask = nil
        keepAliveInterval = 0
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        isOpen = false
        inGroup = false
    }

    private func startReceiving(_ ws: URLSessionWebSocketTask) {
        receiveTask?.cancel()
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                let message: URLSessionWebSocketTask.Message
                do {
                    message = try await ws.receive()
                } catch {
                    self?.socketEnded(ws)
                    return
                }
                guard let me = self, me.socket === ws else { return }
                me.handle(message)
            }
        }
    }

    private func socketEnded(_ ws: URLSessionWebSocketTask) {
        guard socket === ws else { return }
        failed = true
        let wasOpen = isOpen
        let byUs = closedByUs
        teardownSocket()
        if wasOpen && !byUs { onDisconnect?() }
    }

    // MARK: Mensagens

    private func handle(_ message: URLSessionWebSocketTask.Message) {
        let data: Data
        switch message {
        case .string(let s): data = Data(s.utf8)
        case .data(let d): data = d
        @unknown default: return
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = obj["MessageType"] as? String else { return }
        if !isOpen { isOpen = true }
        switch type {
        case "ForceKeepAlive":
            startKeepAlive(seconds: CasaJSON.number(obj["Data"]) ?? 60)
        case "KeepAlive":
            break
        case "SyncPlayCommand":
            if let d = obj["Data"] as? [String: Any], let c = SyncPlayClient.command(d) {
                onEvent?(.command(c))
            }
        case "SyncPlayGroupUpdate":
            if let d = obj["Data"] as? [String: Any], let e = SyncPlayClient.groupUpdate(d) {
                onEvent?(e)
            }
        default:
            break
        }
    }

    /// `{"MessageType":"KeepAlive"}` a cada metade do `ForceKeepAlive` (30 s com o padrão 60).
    private func startKeepAlive(seconds: Double) {
        let interval = max(5, seconds / 2)
        if keepAliveTask != nil && abs(interval - keepAliveInterval) < 0.5 { return }
        keepAliveInterval = interval
        keepAliveTask?.cancel()
        sendKeepAlive()
        keepAliveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
                if Task.isCancelled { return }
                self?.sendKeepAlive()
            }
        }
    }

    private func sendKeepAlive() {
        guard let ws = socket else { return }
        ws.send(.string("{\"MessageType\":\"KeepAlive\"}")) { _ in }
    }

    static func command(_ d: [String: Any]) -> SyncPlayCommand? {
        guard let command = d["Command"] as? String else { return nil }
        return SyncPlayCommand(
            groupId: CasaJSON.string(d["GroupId"]) ?? "",
            playlistItemId: CasaJSON.string(d["PlaylistItemId"]) ?? "",
            whenMs: SyncTime.parseMs(d["When"] as? String) ?? 0,
            positionTicks: Int64(CasaJSON.number(d["PositionTicks"]) ?? 0),
            command: command,
            emittedAtMs: SyncTime.parseMs(d["EmittedAt"] as? String) ?? 0)
    }

    static func groupUpdate(_ d: [String: Any]) -> SyncPlayEvent? {
        let type = (d["Type"] as? String) ?? ""
        let groupId = CasaJSON.string(d["GroupId"]) ?? ""
        let inner = d["Data"]
        switch type {
        case "GroupJoined":
            let g = inner as? [String: Any] ?? [:]
            return .groupJoined(SyncPlayGroup(dict: g, fallbackId: groupId),
                                lastUpdatedMs: SyncTime.parseMs(g["LastUpdatedAt"] as? String))
        case "UserJoined":
            return .userJoined(CasaJSON.string(inner) ?? "")
        case "UserLeft":
            return .userLeft(CasaJSON.string(inner) ?? "")
        case "GroupLeft":
            return .groupLeft
        case "PlayQueue":
            guard let q = inner as? [String: Any] else { return nil }
            let list = (q["Playlist"] as? [Any] ?? []).compactMap { raw -> SyncPlayQueueItem? in
                guard let e = raw as? [String: Any],
                      let itemId = CasaJSON.string(e["ItemId"]),
                      let pid = CasaJSON.string(e["PlaylistItemId"]) else { return nil }
                return SyncPlayQueueItem(itemId: itemId, playlistItemId: pid)
            }
            return .playQueue(SyncPlayQueue(
                reason: (q["Reason"] as? String) ?? "",
                lastUpdateMs: SyncTime.parseMs(q["LastUpdate"] as? String) ?? 0,
                playlist: list,
                playingIndex: Int(CasaJSON.number(q["PlayingItemIndex"]) ?? 0),
                startPositionTicks: Int64(CasaJSON.number(q["StartPositionTicks"]) ?? 0),
                isPlaying: (q["IsPlaying"] as? Bool) ?? false))
        case "StateUpdate":
            let s = inner as? [String: Any] ?? [:]
            return .stateUpdate(state: (s["State"] as? String) ?? "", reason: (s["Reason"] as? String) ?? "")
        case "NotInGroup":
            return .notInGroup
        case "GroupDoesNotExist":
            return .groupDoesNotExist
        case "LibraryAccessDenied":
            return .libraryAccessDenied
        default:
            return nil
        }
    }

    /// GUIDs vêm sem hífens e em minúsculas, mas compara sem depender disso.
    nonisolated static func sameId(_ a: String, _ b: String) -> Bool {
        a.replacingOccurrences(of: "-", with: "").lowercased() == b.replacingOccurrences(of: "-", with: "").lowercased()
    }

    // MARK: Relógio (§2.2)

    /// Uma amostra de `GET /GetUtcTime`. Guarda as 8 últimas e usa a de menor ida-e-volta;
    /// dentro de um grupo manda `Ping` com ela.
    func syncTime() async {
        let t0 = SyncTime.nowMs()
        guard let data = try? await client.send("GET", "/GetUtcTime", timeout: 8) else { return }
        let t3 = SyncTime.nowMs()
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let t1 = SyncTime.parseMs(obj["RequestReceptionTime"] as? String),
              let t2 = SyncTime.parseMs(obj["ResponseTransmissionTime"] as? String) else { return }
        let offset = ((t1 - t0) + (t2 - t3)) / 2
        let delay = max(0, (t3 - t0) - (t2 - t1))
        samples.append((offset: offset, delay: delay))
        if samples.count > 8 { samples.removeFirst(samples.count - 8) }
        if let best = samples.min(by: { $0.delay < $1.delay }) {
            offsetMs = best.offset
            pingMs = best.delay / 2
        }
        hasTimeSample = true
        if inGroup { await sendPing() }
    }

    /// 5 amostras no começo (a primeira já veio no connect), depois 1 a cada 30 s.
    private func startTimeSyncLoop() {
        timeSyncTask?.cancel()
        timeSyncTask = Task { [weak self] in
            var count = 1
            while !Task.isCancelled {
                let wait: UInt64 = count < 5 ? 1_000_000_000 : 30_000_000_000
                try? await Task.sleep(nanoseconds: wait)
                if Task.isCancelled { return }
                guard let self, self.socket != nil else { return }
                await self.syncTime()
                count += 1
            }
        }
    }

    /// `POST /SyncPlay/Ping {Ping}` com a ida (ms, inteiro).
    func sendPing() async {
        guard inGroup, hasTimeSample else { return }
        _ = try? await post("/SyncPlay/Ping", ["Ping": Int(pingMs.rounded())])
    }

    // MARK: Pedidos REST (§2.2, pelo `/jf` com o token do usuário)

    @discardableResult
    private func post(_ path: String, _ body: [String: Any]? = nil) async throws -> Data {
        var data: Data?
        if let body {
            data = try JSONSerialization.data(withJSONObject: body)
        }
        return try await client.send("POST", path, body: data, timeout: 10)
    }

    /// `POST /SyncPlay/New {GroupName}` (sai do grupo atual antes, no servidor).
    func newGroup(name: String) async throws {
        try await post("/SyncPlay/New", ["GroupName": name])
    }

    /// `POST /SyncPlay/Join {GroupId}`: sempre 204; erros só pela WebSocket.
    func join(groupId: String) async throws {
        try await post("/SyncPlay/Join", ["GroupId": groupId])
    }

    func leave() async throws {
        try await post("/SyncPlay/Leave")
    }

    /// `POST /SyncPlay/SetNewQueue {PlayingQueue:[itemId], PlayingItemPosition:0, StartPositionTicks}`.
    func setNewQueue(itemId: String, startTicks: Int64) async throws {
        try await setNewQueue(itemIds: [itemId], position: 0, startTicks: startTicks)
    }

    /// `POST /SyncPlay/SetNewQueue {PlayingQueue, PlayingItemPosition, StartPositionTicks}`.
    /// Próximo episódio na Sessão a dois (spec/telas.md T12, `requestNext` do sessao.js):
    /// `setNewQueue(itemIds: [próximo], position: 0, startTicks: 0)`; o `PlayQueue` que volta
    /// pela WebSocket abre o episódio em todo mundo ao mesmo tempo.
    func setNewQueue(itemIds: [String], position: Int, startTicks: Int64) async throws {
        try await post("/SyncPlay/SetNewQueue", [
            "PlayingQueue": itemIds,
            "PlayingItemPosition": position,
            "StartPositionTicks": Int(startTicks),
        ])
    }

    /// `POST /SyncPlay/Ready|Buffering {When, PositionTicks, IsPlaying, PlaylistItemId}`
    /// (`When` = agora no relógio do servidor).
    func ready(positionSeconds: Double, isPlaying: Bool, playlistItemId: String) async throws {
        try await post("/SyncPlay/Ready", stateBody(positionSeconds, isPlaying, playlistItemId))
    }

    func buffering(positionSeconds: Double, isPlaying: Bool, playlistItemId: String) async throws {
        try await post("/SyncPlay/Buffering", stateBody(positionSeconds, isPlaying, playlistItemId))
    }

    private func stateBody(_ seconds: Double, _ isPlaying: Bool, _ pid: String) -> [String: Any] {
        [
            "When": SyncTime.iso(serverNowMs),
            "PositionTicks": Int(JellyfinClient.ticks(seconds: seconds)),
            "IsPlaying": isPlaying,
            "PlaylistItemId": pid,
        ]
    }

    func pause() async throws {
        try await post("/SyncPlay/Pause")
    }

    func unpause() async throws {
        try await post("/SyncPlay/Unpause")
    }

    /// `POST /SyncPlay/Seek {PositionTicks}`.
    func seek(seconds: Double) async throws {
        try await post("/SyncPlay/Seek", ["PositionTicks": Int(JellyfinClient.ticks(seconds: seconds))])
    }

    /// `GET /SyncPlay/List` (sem WebSocket): os grupos abertos que a pessoa pode ver (§2.7).
    nonisolated static func list(client: JellyfinClient) async throws -> [SyncPlayGroup] {
        let data = try await client.send("GET", "/SyncPlay/List", timeout: 10)
        guard let arr = try JSONSerialization.jsonObject(with: data) as? [Any] else { return [] }
        return arr.compactMap { $0 as? [String: Any] }.map { SyncPlayGroup(dict: $0) }.filter { !$0.id.isEmpty }
    }
}

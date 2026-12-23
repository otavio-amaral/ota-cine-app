import Foundation

// Armazenamento local por aparelho (home.md H9), com as mesmas chaves do web:
//
// | Chave                  | Conteúdo                                                          |
// |------------------------|-------------------------------------------------------------------|
// | `cine.todos`           | `{sort: "az"|"recent", unseen: bool}` (não é por pessoa)          |
// | `cine.recent.<userId>` | até 6 buscas, a mais nova primeiro, sem repetir                  |
// | `cine.sel.<userId>`    | faixas escolhidas por filme, até 50 (sai a mais antiga)          |
// | `cine.tracks.<userId>` | `{audioLang, subLang, subOn}`                                     |
// | `cine.leftmode`        | `"left"` (padrão) ou `"end"`                                      |
// | `cine.vol`             | volume (só PC no web; aqui fica disponível para o player)         |
// | `cine.destaque.<userId>` | `{day, ids}`: os destaques do dia (`dailyPicks`)               |
//
// Os valores estruturados vão como JSON (Data), como o `store.set` do web grava no
// localStorage. No modo demo (capturas) nada toca o UserDefaults: fica tudo só em memória,
// para cada abertura começar do mesmo estado.

/// Faixa guardada para um filme: o número (Index) e o idioma da faixa.
struct SavedTrack: Codable, Hashable, Sendable {
    var index: Int
    var lang: String?
}

/// Escolha guardada de um filme (`cine.sel.<userId>[itemId]`).
struct SavedSelection: Codable, Hashable, Sendable {
    var audio: SavedTrack?
    var sub: SavedTrack?
}

/// Preferência de faixas da pessoa (`cine.tracks.<userId>`).
struct TrackPrefs: Codable, Hashable, Sendable {
    var audioLang: String?
    var subLang: String?
    var subOn: Bool

    init(audioLang: String? = nil, subLang: String? = nil, subOn: Bool = false) {
        self.audioLang = audioLang
        self.subLang = subLang
        self.subOn = subOn
    }

    enum CodingKeys: String, CodingKey {
        case audioLang, subLang, subOn
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        audioLang = c.lenient(String.self, .audioLang)
        subLang = c.lenient(String.self, .subLang)
        subOn = c.lenient(Bool.self, .subOn) ?? false
    }
}

/// Destaques do dia de uma pessoa (`cine.destaque.<userId>`).
struct SavedDailyPicks: Codable, Hashable, Sendable {
    var day: String
    var ids: [String]
}

/// Uma entrada de `cine.sel.<userId>` na ordem de gravação (a mais antiga primeiro).
private struct SavedSelectionEntry: Codable {
    var id: String
    var audio: SavedTrack?
    var sub: SavedTrack?
}

enum LocalPrefs {
    static let todosKey = "cine.todos"
    static let leftModeKey = "cine.leftmode"
    static let volumeKey = "cine.vol"
    static func recentKey(_ userId: String) -> String { "cine.recent.\(userId)" }
    static func selKey(_ userId: String) -> String { "cine.sel.\(userId)" }
    static func tracksKey(_ userId: String) -> String { "cine.tracks.\(userId)" }

    static let maxRecent = 6
    static let maxSelections = 50

    // MARK: Transporte (UserDefaults, ou memória no modo demo)

    nonisolated(unsafe) private static var memory: [String: Any] = [:]
    private static let lock = NSLock()

    private static func object(_ key: String) -> Any? {
        if DemoMode.isActive {
            lock.lock(); defer { lock.unlock() }
            return memory[key]
        }
        return UserDefaults.standard.object(forKey: key)
    }

    private static func set(_ value: Any?, _ key: String) {
        if DemoMode.isActive {
            lock.lock(); defer { lock.unlock() }
            memory[key] = value
            return
        }
        if let value {
            UserDefaults.standard.set(value, forKey: key)
        } else {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        let raw = object(key)
        let data: Data?
        if let d = raw as? Data {
            data = d
        } else if let s = raw as? String {
            data = s.data(using: .utf8)
        } else {
            data = nil
        }
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func encode<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        set(data, key)
    }

    // MARK: Todos os filmes

    static var todos: TodosOptions {
        get { decode(TodosOptions.self, todosKey) ?? TodosOptions() }
        set { encode(newValue, todosKey) }
    }

    // MARK: Buscas recentes

    /// Até 6 buscas (a mais nova primeiro), sem vazias.
    static func recentSearches(userId: String?) -> [String] {
        guard let userId, !userId.isEmpty else { return [] }
        let list = decode([String].self, recentKey(userId)) ?? []
        let clean = list.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return Array(clean.prefix(maxRecent))
    }

    /// `addRecent(s)`: põe na frente, tira a repetida (sem diferenciar maiúsculas e acentos)
    /// e fica com 6.
    static func addRecentSearch(_ text: String, userId: String?) {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, let userId, !userId.isEmpty else { return }
        let key = OTAText.norm(s)
        let rest = recentSearches(userId: userId).filter { OTAText.norm($0) != key }
        encode(Array(([s] + rest).prefix(maxRecent)), recentKey(userId))
    }

    /// "Limpar" das buscas recentes.
    static func clearRecentSearches(userId: String?) {
        guard let userId, !userId.isEmpty else { return }
        set(nil, recentKey(userId))
    }

    // MARK: Faixas

    private static func selectionEntries(userId: String) -> [SavedSelectionEntry] {
        decode([SavedSelectionEntry].self, selKey(userId)) ?? []
    }

    /// O que foi escolhido para um filme (nil = nada guardado).
    static func savedSelection(itemId: String, userId: String?) -> SavedSelection? {
        guard let userId, !userId.isEmpty else { return nil }
        guard let e = selectionEntries(userId: userId).last(where: { $0.id == itemId }) else { return nil }
        return SavedSelection(audio: e.audio, sub: e.sub)
    }

    /// Preferência de faixas da pessoa (nil = nada guardado).
    static func trackPrefs(userId: String?) -> TrackPrefs? {
        guard let userId, !userId.isEmpty else { return nil }
        return decode(TrackPrefs.self, tracksKey(userId))
    }

    /// `rememberSel(itemId, ms, sel)`: grava a escolha do filme (regravar move para o fim;
    /// passando de 50 sai a mais antiga) e a preferência da pessoa. A legenda forçada
    /// ("só falas estrangeiras") não conta como legenda ligada.
    static func rememberSelection(_ sel: TrackSelection, itemId: String, source: MediaSource?, userId: String?) {
        guard let userId, !userId.isEmpty, !itemId.isEmpty, let source else { return }
        let audio = source.audioStreams.first(where: { $0.index == sel.audio })
        let sub: MediaStream? = sel.sub >= 0 ? source.subtitleStreams.first(where: { $0.index == sel.sub }) : nil
        var entries = selectionEntries(userId: userId).filter { $0.id != itemId }
        entries.append(SavedSelectionEntry(
            id: itemId,
            audio: audio.map { SavedTrack(index: $0.index, lang: OTAText.nonEmpty($0.language)) },
            sub: sub.map { SavedTrack(index: $0.index, lang: OTAText.nonEmpty($0.language)) }
        ))
        if entries.count > maxSelections {
            entries.removeFirst(entries.count - maxSelections)
        }
        encode(entries, selKey(userId))
        let subOn = sub != nil && sub?.isForced != true
        encode(TrackPrefs(audioLang: OTAText.nonEmpty(audio?.language),
                          subLang: subOn ? OTAText.nonEmpty(sub?.language) : nil,
                          subOn: subOn), tracksKey(userId))
    }

    // MARK: Player

    /// `cine.leftmode`: true = "termina às HH:MM" (`"end"`), false = tempo restante (`"left"`).
    static var playerShowsEndTime: Bool {
        get { (object(leftModeKey) as? String) == "end" }
        set { set(newValue ? "end" : "left", leftModeKey) }
    }

    /// `cine.vol` (0…1; nil = nunca gravado).
    static var volume: Double? {
        get {
            guard let n = object(volumeKey) as? NSNumber else { return nil }
            return min(1, max(0, n.doubleValue))
        }
        set { set(newValue.map { NSNumber(value: min(1, max(0, $0))) }, volumeKey) }
    }

    // MARK: Destaques do dia (`dailyPicks` do web v40)

    static func destaqueKey(_ userId: String) -> String { "cine.destaque.\(userId)" }

    static func dailyPicks(userId: String?) -> SavedDailyPicks? {
        guard let userId, !userId.isEmpty else { return nil }
        return decode(SavedDailyPicks.self, destaqueKey(userId))
    }

    static func setDailyPicks(_ picks: SavedDailyPicks, userId: String?) {
        guard let userId, !userId.isEmpty else { return }
        encode(picks, destaqueKey(userId))
    }

    // MARK: Séries escondidas do Continue assistindo (spec/telas.md T12)

    /// `cine.tvHide.<userId>`: `{seriesId: quando (ms)}`. "Tirar de Continue assistindo" da série
    /// grava; tocar um episódio dela de novo apaga.
    static func tvHideKey(_ userId: String) -> String { "cine.tvHide.\(userId)" }

    static func tvHidden(userId: String?) -> [String: Double] {
        guard let userId, !userId.isEmpty else { return [:] }
        return decode([String: Double].self, tvHideKey(userId)) ?? [:]
    }

    static func isTVHidden(seriesId: String, userId: String?) -> Bool {
        tvHidden(userId: userId)[seriesId] != nil
    }

    /// `tvHide(sid, on)`.
    static func setTVHidden(_ hidden: Bool, seriesId: String, userId: String?) {
        guard let userId, !userId.isEmpty, !seriesId.isEmpty else { return }
        var map = tvHidden(userId: userId)
        if hidden {
            map[seriesId] = (Date().timeIntervalSince1970 * 1000).rounded()
        } else {
            map[seriesId] = nil
        }
        encode(map, tvHideKey(userId))
    }
}

// MARK: - Prioridade de faixas (`getSel`, player.md)

extension TrackSelection {
    /// `getSel(m)` em três camadas:
    /// 1. o que foi salvo para o filme, se o mesmo Index e o mesmo idioma ainda existirem;
    /// 2. a preferência da pessoa: áudio AAC/MP3 no idioma preferido, só se não tirar o filme
    ///    de direct play (`canDirect(pa) || !canDirect(padrão)`); legenda de texto, não forçada,
    ///    no idioma preferido, se a pessoa costuma ligar legenda;
    /// 3. a regra de sempre (`defaults`, português primeiro).
    static func resolve(for item: BaseItem, saved: SavedSelection?, prefs: TrackPrefs?) -> TrackSelection {
        var sel = defaults(for: item)
        guard let ms = item.firstMediaSource else { return sel }
        let audios = ms.audioStreams
        let subs = ms.subtitleStreams
        func same(_ s: MediaStream, _ t: SavedTrack) -> Bool {
            s.index == t.index && OTAText.nonEmpty(s.language) == OTAText.nonEmpty(t.lang)
        }

        if let saved, let savedAudio = saved.audio,
           let sa = audios.first(where: { same($0, savedAudio) }) {
            let ss = saved.sub.flatMap { t in subs.first(where: { same($0, t) }) }
            if saved.sub == nil || ss != nil {
                sel = sel.changingAudio(to: sa.index, in: ms)
                sel.sub = ss?.index ?? -1
                return sel
            }
        }

        if let prefs {
            if let lang = prefs.audioLang,
               let pa = audios.first(where: { a in
                   let codec = a.codec ?? ""
                   return a.language == lang && (codec.contains("aac") || codec.contains("mp3"))
               }),
               pa.index != sel.audio,
               ms.canDirectPlay(audioIndex: pa.index) || !ms.canDirectPlay(audioIndex: sel.audio) {
                sel = sel.changingAudio(to: pa.index, in: ms)
            }
            if prefs.subOn, let lang = prefs.subLang,
               let ps = subs.first(where: { $0.language == lang && $0.isForced != true }) {
                sel.sub = ps.index
            }
        }
        return sel
    }
}

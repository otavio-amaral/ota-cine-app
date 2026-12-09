import Foundation

// Guardado só no aparelho, por pessoa, para os recursos da casa (spec/recursos.md §4 e §5.3):
//
// | Chave                    | Conteúdo                                                        |
// |--------------------------|-----------------------------------------------------------------|
// | `cine.conhecidos.<uid>`  | chaves de filme já vistas na lista (JSON, lista de textos)      |
// | `cine.chegou.<uid>`      | `{"<chave>": {quando}}`, os chegados ainda marcados             |
// | `cine.copia.<uid>`       | `{"<chave>": {bytes, altura, canais, nova?, vista?}}`           |
// | `cine.eai.<uid>`         | chaves em que o "E aí?" já subiu (JSON, lista de textos)        |
//
// Valores em JSON (Data), como o `LocalPrefs`. No modo demo nada toca o UserDefaults: fica
// tudo só em memória, para cada abertura começar do mesmo estado.

enum CasaLocal {
    static func conhecidosKey(_ uid: String) -> String { "cine.conhecidos.\(uid)" }
    static func chegouKey(_ uid: String) -> String { "cine.chegou.\(uid)" }
    static func copiaKey(_ uid: String) -> String { "cine.copia.\(uid)" }
    static func eaiKey(_ uid: String) -> String { "cine.eai.\(uid)" }

    nonisolated(unsafe) private static var memory: [String: Data] = [:]
    private static let lock = NSLock()

    static func has(_ key: String) -> Bool {
        if DemoMode.isActive {
            lock.lock(); defer { lock.unlock() }
            return memory[key] != nil
        }
        return UserDefaults.standard.object(forKey: key) != nil
    }

    static func read<T: Decodable>(_ type: T.Type, _ key: String) -> T? {
        let data: Data?
        if DemoMode.isActive {
            lock.lock()
            data = memory[key]
            lock.unlock()
        } else {
            let raw = UserDefaults.standard.object(forKey: key)
            if let d = raw as? Data {
                data = d
            } else if let s = raw as? String {
                data = s.data(using: .utf8)
            } else {
                data = nil
            }
        }
        guard let data else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func write<T: Encodable>(_ value: T, _ key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        if DemoMode.isActive {
            lock.lock(); defer { lock.unlock() }
            memory[key] = data
            return
        }
        UserDefaults.standard.set(data, forKey: key)
    }

    /// Apaga a chave (o `store.del` do site).
    static func remove(_ key: String) {
        if DemoMode.isActive {
            lock.lock(); defer { lock.unlock() }
            memory[key] = nil
            return
        }
        UserDefaults.standard.removeObject(forKey: key)
    }

    // MARK: Datas (ISO 8601 UTC, como o servidor)

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func iso(_ date: Date) -> String {
        isoFormatter.string(from: date)
    }

    static func date(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        if let d = isoFormatter.date(from: s) { return d }
        return JellyfinDate.parse(s)
    }
}

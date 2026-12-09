import Foundation

/// Leitor de WebVTT (o `Stream.vtt` do Jellyfin). Puro e sem estado: pode rodar fora da main thread.
/// Ignora cabeçalho, NOTE, STYLE, identificadores e configurações da deixa; tira as tags
/// (<i>, <b>, <c.x>, <v Nome>, marcas de tempo) e decodifica as entidades básicas.
enum PlayerVTT {
    static func parse(_ raw: String) -> [PlayerCue] {
        var text = raw.replacingOccurrences(of: "\r\n", with: "\n")
        text = text.replacingOccurrences(of: "\r", with: "\n")
        let lines = text.components(separatedBy: "\n")
        var cues: [PlayerCue] = []
        var i = 0
        while i < lines.count {
            let line = lines[i]
            guard line.contains("-->"), let timing = parseTiming(line) else {
                i += 1
                continue
            }
            i += 1
            var body: [String] = []
            while i < lines.count {
                let next = lines[i]
                if next.trimmingCharacters(in: .whitespaces).isEmpty { break }
                // Arquivo malformado: outra deixa sem linha em branco no meio.
                if next.contains("-->") && parseTiming(next) != nil { break }
                body.append(next)
                i += 1
            }
            let cleaned = body.map { clean($0) }.filter { !$0.isEmpty }
            if !cleaned.isEmpty && timing.end > timing.start {
                cues.append(PlayerCue(start: timing.start, end: timing.end, text: cleaned.joined(separator: "\n")))
            }
        }
        cues.sort { a, b in
            if a.start != b.start { return a.start < b.start }
            return a.end < b.end
        }
        return cues
    }

    /// "00:01:02.500 --> 00:01:04.000 line:90% align:center"
    private static func parseTiming(_ line: String) -> (start: Double, end: Double)? {
        let parts = line.components(separatedBy: "-->")
        guard parts.count >= 2 else { return nil }
        let startText = parts[0].trimmingCharacters(in: .whitespaces)
        let endField = parts[1].trimmingCharacters(in: .whitespaces)
        let endText = endField.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map { String($0) } ?? ""
        guard let start = timestamp(startText), let end = timestamp(endText) else { return nil }
        return (start, end)
    }

    /// "hh:mm:ss.ttt" ou "mm:ss.ttt" (aceita vírgula do SRT) → segundos.
    static func timestamp(_ value: String) -> Double? {
        let normalized = value.replacingOccurrences(of: ",", with: ".")
        let comps = normalized.split(separator: ":")
        guard comps.count == 2 || comps.count == 3 else { return nil }
        var total = 0.0
        for c in comps {
            guard let v = Double(String(c)) else { return nil }
            total = total * 60 + v
        }
        return total
    }

    private static func clean(_ line: String) -> String {
        var out = ""
        var inTag = false
        for ch in line {
            if ch == "<" {
                inTag = true
                continue
            }
            if ch == ">" && inTag {
                inTag = false
                continue
            }
            if !inTag { out.append(ch) }
        }
        let entities: [(String, String)] = [
            ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", "\u{00A0}"), ("&lrm;", ""), ("&rlm;", ""),
            ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&"),
        ]
        for (entity, replacement) in entities where out.contains(entity) {
            out = out.replacingOccurrences(of: entity, with: replacement)
        }
        return out.trimmingCharacters(in: .whitespaces)
    }
}

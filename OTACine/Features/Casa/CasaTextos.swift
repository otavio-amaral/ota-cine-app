import SwiftUI

// Textos, datas e ícones dos recursos da casa (spec/recursos.md §3, §4 e §5), iguais aos do
// site (`cine-capsula/public/casa.js`). Nenhum texto põe artigo antes de nome (§0.3.2).

enum CasaTexto {
    // MARK: §3 Nota do curador
    static let escreverNota = "Escrever nota"
    static let editarNota = "Editar nota do curador"
    static let fica = "Fica! Tem cena depois dos créditos."
    static let pularCena = "Pular para a cena"
    static let curador = "Curador"
    static let marcarCena = "Marcar cena pós-créditos aqui"
    static func cenaMarcada(_ segundos: Double) -> String { "Cena marcada em " + OTAFormat.clock(segundos) }
    static let soAdminCena = "Só a conta de administrador marca a cena."
    static let naoMarcouCena = "Não consegui marcar a cena."
    static let editorTitulo = "Nota do curador"
    static let campoNota = "Nota"
    static let campoChegada = "Linha de chegada"
    static let exemploChegada = "chegou a pedido de Vi"
    static let campoCena = "Cena pós-créditos"
    static let exemploCena = "2:51:10"
    static let cenaInvalida = "Escreva a cena como 2:51:10."
    static let cancelar = "Cancelar"
    static let salvar = "Salvar"
    static let notaSalva = "Nota salva."
    static let notaApagada = "Nota apagada."
    static let soAdminNota = "Só a conta de administrador escreve notas."
    static let naoSalvouNota = "Não consegui salvar a nota."
    /// "— ota · na Cápsula desde março de 2026" (o nome como está no Jellyfin).
    static func assinatura(autor: String?, desde: String?) -> String {
        let a = (autor ?? "").trimmingCharacters(in: .whitespaces)
        var out = a.isEmpty ? "" : "— " + a
        if let desde, !desde.isEmpty {
            out += (a.isEmpty ? "" : " · ") + "na Cápsula desde " + desde
        }
        return out
    }

    // MARK: §4 Chegou na Cápsula
    static let novo = "NOVO"
    static let copiaNova = "CÓPIA NOVA"
    static let novoRotulo = "novo na Cápsula"
    static let copiaRotulo = "cópia nova"
    static let chegouPrateleira = "Chegou desde a sua última visita"
    static let selosRotulo = "Qualidade e idiomas"
    static let dublado = "Dublado"
    static let legendaPt = "Legenda pt-BR"
    /// "Cópia nova: agora em 1080p · 5.1" (só "Cópia nova" sem resolução nem canais).
    static func copiaLinha(resolucao: String?, canais: String?) -> (chave: String, resto: String?) {
        let partes = [resolucao, canais].compactMap { $0 }.filter { !$0.isEmpty }
        guard !partes.isEmpty else { return ("Cópia nova", nil) }
        return ("Cópia nova:", "agora em " + partes.joined(separator: " · "))
    }

    // MARK: §5 Diário de canhotos
    static let meuDiario = "Meu diário"
    static func sessoes(_ n: Int) -> String { OTAFormat.plural(n, "sessão", "sessões") }
    static let diarioVazio = "Seu diário ainda está vazio"
    static let diarioVazioTexto = "Cada filme que você terminar vira um canhoto aqui."
    static let escolherFilme = "Escolher um filme"
    static func lugar(numero: Int, fila: String, poltrona: Int) -> String {
        "Sessão nº \(numero) · Fila \(fila) · Poltrona \(poltrona)"
    }
    /// "com Vi e Mãe".
    static func com(_ nomes: [String]) -> String { "com " + nomes.joined(separator: " e ") }
    static func marcoFilme(_ n: Int) -> String { "Seu \(n)º filme" }
    static func marcoSaga(_ nome: String, dias: Int) -> String {
        "Saga \(nome) completa em " + OTAFormat.plural(dias, "dia", "dias")
    }

    // MARK: §5.3 "E aí?" e "Na casa"
    static let eai = "E aí?"
    static let comQuem = "Com quem?"
    static let umaFrase = "Uma frase (opcional)"
    static let agoraNao = "Agora não"
    static let entendi = "Entendi"
    static let primeira = "Você é a primeira pessoa a avaliar."
    static let naoGuardou = "Não consegui guardar. Tente de novo."
    static let naCasa = "Na casa"
    static func avalieParaVer(_ n: Int) -> String {
        OTAFormat.plural(n, "pessoa avaliou", "pessoas avaliaram") + " · avalie para ver"
    }
    static func estrelasRotulo(_ n: Int) -> String { OTAFormat.plural(n, "estrela", "estrelas") }
    /// Nome para mostrar ("vi" → "Vi"); sem nome, "Alguém".
    static func nome(_ raw: String?) -> String {
        let n = SessaoTexto.nome(raw?.trimmingCharacters(in: .whitespaces))
        return n.isEmpty ? "Alguém" : n
    }
    /// "“chorei no final”" (aspas curvas).
    static func frase(_ s: String) -> String { "“" + s + "”" }
}

// MARK: - Datas (hora local, como o site)

enum CasaData {
    private static let dias = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"]
    private static let meses = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]
    private static let mesesLongos = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho",
                                      "agosto", "setembro", "outubro", "novembro", "dezembro"]

    /// "sáb, 5 dez · 21:40".
    static func canhoto(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.weekday, .day, .month, .hour, .minute], from: date)
        let dia = dias[max(0, min(6, (c.weekday ?? 1) - 1))]
        let mes = meses[max(0, min(11, (c.month ?? 1) - 1))]
        let h = String(format: "%02d", c.hour ?? 0)
        let m = String(format: "%02d", c.minute ?? 0)
        return "\(dia), \(c.day ?? 1) \(mes) · \(h):\(m)"
    }

    /// "Dezembro de 2026".
    static func mes(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.month, .year], from: date)
        let nome = mesesLongos[max(0, min(11, (c.month ?? 1) - 1))]
        let primeira = String(nome.prefix(1)).uppercased()
        return primeira + String(nome.dropFirst()) + " de \(c.year ?? 0)"
    }

    /// "março de 2026" (para "na Cápsula desde …").
    static func desde(_ date: Date?) -> String? {
        guard let date else { return nil }
        let c = Calendar.current.dateComponents([.month, .year], from: date)
        return mesesLongos[max(0, min(11, (c.month ?? 1) - 1))] + " de \(c.year ?? 0)"
    }

    /// Ano × 12 + mês (agrupa por mês).
    static func chaveMes(_ date: Date) -> Int {
        let c = Calendar.current.dateComponents([.month, .year], from: date)
        return (c.year ?? 0) * 12 + ((c.month ?? 1) - 1)
    }

    /// Mesmo dia do calendário (junta as duplicatas de um canhoto).
    static func chaveDia(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.day, .month, .year], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)"
    }

    /// "1:12:03" ⇄ segundos (o campo da cena no editor). nil = vazio; `.nan` = inválido.
    static func lerRelogio(_ raw: String) -> Double? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        if s.isEmpty { return nil }
        // Só segundos ("10230" ou "10230,5").
        if s.range(of: #"^\d+(?:[.,]\d+)?$"#, options: .regularExpression) != nil {
            return Double(s.replacingOccurrences(of: ",", with: ".")) ?? .nan
        }
        // "2:51:10" ou "51:10" (o mesmo padrão do site).
        guard s.range(of: #"^(?:\d+:)?[0-5]?\d:[0-5]\d$"#, options: .regularExpression) != nil else { return .nan }
        var total = 0
        for parte in s.split(separator: ":") {
            total = total * 60 + (Int(parte) ?? 0)
        }
        return Double(total)
    }
}

// MARK: - Ícones (viewBox 24×24, traço 2, os mesmos do site)

struct CasaIcone: View {
    enum Forma {
        /// Lápis do editor da nota.
        case lapis
        /// Linhas com a seta: "Fica! Tem cena depois dos créditos."
        case posCreditos
        /// "Pular para a cena".
        case pular
        /// Estrela dos marcos do diário.
        case marco

        var path: String {
            switch self {
            case .lapis: return "M4 20h4.2L19.4 8.8a2.6 2.6 0 0 0-3.7-3.7L4.5 16.3zM14 6.8l3.7 3.7"
            case .posCreditos: return "M4 6h16M4 12h10M4 18h7M16 15l3 3-3 3"
            case .pular: return "M5 5l8 7-8 7zM15 5v14"
            case .marco: return "M12 3.5l2.4 5 5.4 0.6-4 3.7 1.1 5.3L12 15.4l-4.9 2.7 1.1-5.3-4-3.7 5.4-0.6z"
            }
        }
    }

    let forma: Forma
    let size: CGFloat
    var strokeWidth: CGFloat = 2

    var body: some View {
        let scale = size / 24
        SVGShape(path: forma.path, viewBox: CGRect(x: 0, y: 0, width: 24, height: 24))
            .stroke(style: StrokeStyle(lineWidth: strokeWidth * scale, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// "★★★★☆": as cheias em gelo (ou na cor dada), as vazias apagadas. O VoiceOver lê "4 estrelas".
struct CasaEstrelas: View {
    let n: Int
    var size: CGFloat = 14
    var cor: Color = Color.gelo

    var body: some View {
        let cheias = max(0, min(5, n))
        HStack(spacing: 1) {
            ForEach(0..<5, id: \.self) { i in
                Text("★")
                    .font(.system(size: size, weight: .regular))
                    .foregroundStyle(i < cheias ? cor : Color.gelo.opacity(0.22))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CasaTexto.estrelasRotulo(cheias))
    }
}

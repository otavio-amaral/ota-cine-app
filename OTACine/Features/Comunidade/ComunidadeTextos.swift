import SwiftUI

// Textos, datas, cores de avatar e ícones da Comunidade (spec/recursos.md §11.4), iguais aos do
// site. Nenhum texto põe artigo antes de nome (§0.3.2).

enum ComunidadeTexto {
    // MARK: Entrada e feed
    static let titulo = "Comunidade"
    static let atividade = "Atividade"
    static let listas = "Listas"
    static let voce = "Você"
    static let avisos = "Avisos"
    static func avisosNaoLidos(_ n: Int) -> String { OTAFormat.plural(n, "aviso novo", "avisos novos") }
    /// "4 pessoas · 37 filmes em 2026" (vazio sem ninguém).
    static func resumoCasa(_ pessoas: [ComunidadePessoaResumo], ano: Int) -> String {
        guard !pessoas.isEmpty else { return "" }
        let n = pessoas.reduce(0) { $0 + $1.noAno }
        return OTAFormat.plural(pessoas.count, "pessoa", "pessoas") + " · " + filmes(n) + " em \(ano)"
    }
    static func noAno(_ n: Int) -> String { "\(n) no ano" }
    static func novos(_ n: Int) -> String { OTAFormat.plural(n, "novo", "novos") }
    static let pessoasDaCasa = "Pessoas da casa"
    static let assistindoAgora = "Assistindo agora"
    static let pausado = "pausado"
    static let emAlta = "Em alta na casa"
    static let vistosNaCasa = "Vistos na casa"
    static let naCasa = "Na casa"
    static let conversaVazia = "Ninguém escreveu ainda"
    static let conversaVaziaTexto = "Abra um filme que você viu e toque em Avaliar. A resenha aparece aqui para a casa toda."
    static let abrirSpoiler = "Tem spoiler. Abrir a resenha"
    static func resenhaDe(_ nome: String, _ titulo: String) -> String { "Resenha de \(nome): \(titulo)" }
    static let umaSerie = "uma série"
    static let umFilme = "um filme"
    static let gostouDe = "gostou de"
    static let feedVazio = "Ainda não tem atividade por aqui."
    static let feedVazioTexto = "Quando alguém terminar um filme, ele aparece aqui."
    static let listasVazio = "Nenhuma lista ainda."
    static let lerMais = "ler mais"
    static let temSpoiler = "Tem spoiler"
    static let mostrar = "Mostrar"
    static let temSpoilerMostrar = "Tem spoiler · Mostrar"
    static let reviu = "reviu"
    static let viu = "viu"
    static let avaliou = "avaliou"
    static let criouALista = "criou a lista"
    static let tentarDeNovo = "Tentar de novo"
    static let naoCarregou = "Não consegui carregar a Comunidade."

    static func filmes(_ n: Int) -> String { OTAFormat.plural(n, "filme", "filmes") }
    static func curtidas(_ n: Int) -> String { OTAFormat.plural(n, "curtida", "curtidas") }
    static func comentarios(_ n: Int) -> String { OTAFormat.plural(n, "comentário", "comentários") }
    /// "3 episódios" / "T1:E2" (vazio quando não é dia de série).
    static func episodios(serie: Bool, episodios n: Int, ep: String?) -> String {
        guard serie else { return "" }
        if n == 1, let ep { return ep }
        return n > 0 ? OTAFormat.plural(n, "episódio", "episódios") : ""
    }
    /// "T1:E2 · faltam 25min" do cartão "Assistindo agora".
    static func falta(_ v: ComunidadeVivo) -> String {
        var partes: [String] = []
        if v.tipo == "ep", let ep = v.ep { partes.append(ep) }
        if let dur = v.dur { partes.append("faltam " + OTAFormat.runtime(max(60, dur - v.pos))) }
        return partes.joined(separator: " · ")
    }
    static func avaliacoes(_ n: Int) -> String { OTAFormat.plural(n, "avaliação", "avaliações") }

    /// Nome para mostrar ("vi" → "Vi"); a própria pessoa continua com o nome (só a fileira de
    /// avatares diz "Você").
    static func nome(_ p: CasaPessoa) -> String { CasaTexto.nome(p.nome) }

    // MARK: Perfil
    static let favoritos = "Favoritos"
    static let escolherFavoritos = "Escolher favoritos"
    static let editarPerfil = "Editar perfil"
    static let diario = "Diário"
    static let resenhas = "Resenhas"
    static let numeros = "Números"
    static let bio = "Bio"
    static let bioExemplo = "Uma linha sobre você"
    static let filmesQueVi = "Filmes que você viu"
    static let buscarFilme = "Buscar"
    static let semVistos = "Os filmes que você terminar aparecem aqui."
    static let diarioVazio = "Nenhum filme no diário ainda."
    static let resenhasVazio = "Nenhuma resenha ainda."
    static let listasPessoaVazio = "Nenhuma lista ainda."
    static let pessoaFora = "Essa pessoa não está na Comunidade."
    static let irParaComunidade = "Ir para a Comunidade"
    static let estrelas = "Estrelas"
    static let tirarFavorito = "Tirar dos favoritos"
    static let maximoFavoritos = "Até 4 favoritos."
    /// "312 filmes · 48 em 2026 · média 3,8".
    static func faixa(_ s: ComunidadeStats, ano: Int) -> String {
        var partes = [filmes(s.vistos), "\(s.noAno) em \(ano)"]
        if let m = s.media { partes.append("média " + decimal(m)) }
        if s.series.vistas > 0 { partes.append(OTAFormat.plural(s.series.vistas, "série", "séries")) }
        return partes.joined(separator: " · ")
    }
    /// Os números do alto do perfil: valor grande e o rótulo embaixo.
    static func numerosDoPerfil(_ s: ComunidadeStats, ano: Int) -> [(valor: String, rotulo: String)] {
        var out: [(valor: String, rotulo: String)] = [
            ("\(s.vistos)", s.vistos == 1 ? "filme" : "filmes"),
            ("\(s.noAno)", "em \(ano)"),
        ]
        if let m = s.media { out.append((decimal(m), "média ★")) }
        if s.series.vistas > 0 { out.append(("\(s.series.vistas)", s.series.vistas == 1 ? "série" : "séries")) }
        out.append(("\(s.horasNoAno)", "horas em \(ano)"))
        return out
    }
    static func filmesPorMes(_ ano: Int) -> String { "Filmes por mês em \(ano)" }
    static func horasDeFilme(_ ano: Int) -> String { "Horas de filme em \(ano): " }
    static func seriesEm(_ ano: Int) -> String { "Séries em \(ano): " }
    static func seriesNumero(_ s: ComunidadeStatsSeries) -> String { OTAFormat.plural(s.noAno, "série", "séries") }
    static func seriesResto(_ s: ComunidadeStatsSeries) -> String {
        " · " + OTAFormat.plural(s.episodiosNoAno, "episódio", "episódios") + " · \(s.horasNoAno) h"
    }
    static let mesesLetra = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]
    static let mesesNome = ["janeiro", "fevereiro", "março", "abril", "maio", "junho", "julho",
                            "agosto", "setembro", "outubro", "novembro", "dezembro"]

    // MARK: Resenha
    static let escrevaComentario = "Escreva um comentário…"
    static let enviar = "Enviar"
    static let editar = "Editar"
    static let apagar = "Apagar"
    static let cancelar = "Cancelar"
    static let salvar = "Salvar"
    static let gostei = "Gostei"
    static let curtir = "Curtir"
    static let descurtir = "Tirar curtida"
    static let comentariosTitulo = "Comentários"
    static let semComentarios = "Nenhum comentário ainda."
    static let resenhaSumiu = "Essa resenha não existe mais."
    static let verFilme = "Ver o filme"
    static func apagarResenha(_ titulo: String) -> String { "Apagar sua resenha de \(titulo)?" }
    /// "Vi em 5 dez" (o dia em que viu).
    static func autorEm(_ nome: String, _ data: Date?) -> String {
        guard let data else { return nome }
        return nome + " em " + ComunidadeData.diaMes(data)
    }

    // MARK: Escrever resenha
    static let escreverResenha = "Escrever resenha"
    static let viEm = "Vi em"
    static let jaTinhaVisto = "Já tinha visto antes"
    static let oQueAchou = "O que você achou?"
    static let tirarEstrelas = "Tocar de novo tira as estrelas"

    // MARK: Detalhe "Da comunidade"
    static let daComunidade = "Da comunidade"
    static let verTodas = "Ver todas"
    static let avaliar = "Avaliar"
    static let editarMinha = "Editar minha resenha"
    static let adicionarALista = "Adicionar a uma lista"
    static let ninguem = "Ninguém avaliou ainda."
    static let escreverMais = "Escrever mais"
    /// "3,8 ★ · 5 avaliações".
    static func media(_ media: Double, total: Int) -> String {
        decimal(media) + " ★ · " + avaliacoes(total)
    }
    /// "Vi viu 2×" / "Vi viu".
    static func viuVezes(_ nome: String, _ vezes: Int) -> String {
        vezes > 1 ? "\(nome) viu \(vezes)×" : "\(nome) viu"
    }
    static func estaEmListas(_ n: Int) -> String { "Está em " + OTAFormat.plural(n, "lista", "listas") }

    // MARK: Lista
    static func apagarLista(_ titulo: String) -> String { "Apagar a lista \(titulo)?" }
    static let listaSumiu = "Essa lista não existe mais."
    static let listaSemFilmes = "Nenhum filme nesta lista ainda."
    static func listaDe(_ nome: String) -> String { "Lista de \(nome)" }
    static let novaLista = "Nova lista"
    static let editarLista = "Editar lista"
    static let tituloCampo = "Título"
    static let descricaoCampo = "Descrição"
    static let numerada = "Numerada"
    static let adicionarFilmes = "Adicionar filmes"
    static let buscarNaBiblioteca = "Buscar na biblioteca"
    static let notaCurta = "Nota curta (opcional)"
    static let pronto = "Pronto"
    static let remover = "Remover"
    static let suasListas = "Suas listas"
    static let semListasSuas = "Você ainda não tem listas."
    static let jaEstaNaLista = "Já está nesta lista"
    static let nenhumFilmeAchado = "Nenhum filme encontrado."

    // MARK: Avisos
    static let nenhumAviso = "Nenhum aviso por enquanto."

    // MARK: Toasts
    static let resenhaSalva = "Resenha salva."
    static let resenhaApagada = "Resenha apagada."
    static let listaSalva = "Lista salva."
    static let listaApagada = "Lista apagada."
    static func adicionado(_ titulo: String) -> String { "Adicionado a \(titulo)." }
    static let comentarioApagado = "Comentário apagado."
    static let naoSalvou = "Não consegui salvar. Tente de novo."

    /// "3,8" (uma casa, vírgula).
    static func decimal(_ v: Double) -> String {
        String(format: "%.1f", v).replacingOccurrences(of: ".", with: ",")
    }
}

// MARK: - Datas (hora local, como o site)

enum ComunidadeData {
    private static let dias = ["dom", "seg", "ter", "qua", "qui", "sex", "sáb"]
    private static let meses = ["jan", "fev", "mar", "abr", "mai", "jun", "jul", "ago", "set", "out", "nov", "dez"]

    /// "agora", "há 5 min", "há 2 h", "ontem", "seg, 30 nov" (mesmo ano), "30 nov 2025".
    static func relativo(_ date: Date?, agora: Date = Date()) -> String {
        guard let date else { return "" }
        let s = agora.timeIntervalSince(date)
        if s < 60 { return "agora" }
        if s < 3600 { return "há \(Int(s / 60)) min" }
        let cal = Calendar.current
        if s < 86_400 && cal.isDate(date, inSameDayAs: agora) { return "há \(Int(s / 3600)) h" }
        if let ontem = cal.date(byAdding: .day, value: -1, to: agora), cal.isDate(date, inSameDayAs: ontem) {
            return "ontem"
        }
        if s < 86_400 { return "há \(Int(s / 3600)) h" }
        let c = cal.dateComponents([.weekday, .day, .month, .year], from: date)
        let mes = meses[max(0, min(11, (c.month ?? 1) - 1))]
        if c.year == cal.component(.year, from: agora) {
            let dia = dias[max(0, min(6, (c.weekday ?? 1) - 1))]
            return "\(dia), \(c.day ?? 1) \(mes)"
        }
        return "\(c.day ?? 1) \(mes) \(c.year ?? 0)"
    }

    /// "5 dez" (mesmo ano) ou "5 dez 2025".
    static func diaMes(_ date: Date, agora: Date = Date()) -> String {
        let cal = Calendar.current
        let c = cal.dateComponents([.day, .month, .year], from: date)
        let mes = meses[max(0, min(11, (c.month ?? 1) - 1))]
        if c.year == cal.component(.year, from: agora) { return "\(c.day ?? 1) \(mes)" }
        return "\(c.day ?? 1) \(mes) \(c.year ?? 0)"
    }

    static func anoAtual(_ agora: Date = Date()) -> Int {
        Calendar.current.component(.year, from: agora)
    }

    /// Dia do mês (o número grande do diário do perfil).
    static func dia(_ date: Date) -> Int {
        Calendar.current.component(.day, from: date)
    }
}

// MARK: - Avatar (cor estável por id, §11.0)

enum ComunidadeCor {
    /// 8 cores escuras da paleta (vinho, ferrugem, âmbar, oliva, verde-mar, petróleo, azul, ameixa).
    static let paleta: [Color] = [
        Color(hex: 0x6E0912), Color(hex: 0x7A2E14), Color(hex: 0x6B4A12), Color(hex: 0x3F4A1C),
        Color(hex: 0x1F4A3A), Color(hex: 0x1C4252), Color(hex: 0x2B3866), Color(hex: 0x55264E),
    ]

    /// FNV-1a de 32 bits do id (minúsculo, sem hífens) → uma das 8 cores.
    static func cor(_ id: String) -> Color {
        let h = DiarioConta.fnv1a(CasaPessoa.normalize(id))
        return paleta[Int(h % UInt32(paleta.count))]
    }

    /// Inicial do nome em maiúscula ("?" sem nome).
    static func inicial(_ nome: String) -> String {
        guard let c = nome.trimmingCharacters(in: .whitespaces).first else { return "?" }
        return String(c).uppercased()
    }
}

/// Círculo com a inicial na cor estável da pessoa.
struct ComunidadeAvatar: View {
    let pessoa: CasaPessoa
    var size: CGFloat = 36

    var body: some View {
        ZStack {
            Circle().fill(ComunidadeCor.cor(pessoa.id))
            Circle().strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
            Text(ComunidadeCor.inicial(pessoa.nome))
                .font(.ui(size * 0.42, .bold))
                .foregroundStyle(Color.gelo)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Ícones (viewBox 24×24, traço 2)

struct ComunidadeIcone: View {
    enum Forma {
        /// Coração (curtir / "Gostei").
        case coracao
        /// Balão de comentário.
        case balao
        /// Sino dos avisos.
        case sino
        /// Duas setas em círculo: "reviu".
        case reviu
        /// Lápis (Editar).
        case lapis
        /// Lixeira (Apagar).
        case lixeira
        /// Seta de enviar.
        case enviar

        var path: String {
            switch self {
            case .coracao:
                return "M12 20.3s-7.5-4.6-7.5-10.1A4.3 4.3 0 0 1 12 7.6a4.3 4.3 0 0 1 7.5 2.6c0 5.5-7.5 10.1-7.5 10.1z"
            case .balao:
                return "M5 5.5h14a1.5 1.5 0 0 1 1.5 1.5v8.5a1.5 1.5 0 0 1-1.5 1.5h-8l-4.5 3.5V17H5a1.5 1.5 0 0 1-1.5-1.5V7A1.5 1.5 0 0 1 5 5.5z"
            case .sino:
                return "M6 16.5V11a6 6 0 0 1 12 0v5.5l1.5 1.5h-15zM10 20.5a2 2 0 0 0 4 0"
            case .reviu:
                return "M4.5 12a7.5 7.5 0 0 1 13-5.1M19.5 12a7.5 7.5 0 0 1-13 5.1M17.8 3.6v3.6h-3.6M6.2 20.4v-3.6h3.6"
            case .lapis:
                return "M4 20h4.2L19.4 8.8a2.6 2.6 0 0 0-3.7-3.7L4.5 16.3zM14 6.8l3.7 3.7"
            case .lixeira:
                return "M4.5 7h15M9.5 7V4.5h5V7M6.5 7l1 13h9l1-13M10 11v5.5M14 11v5.5"
            case .enviar:
                return "M4 12l16-7.5-6.5 16-2.3-6.2z"
            }
        }
    }

    let forma: Forma
    let size: CGFloat
    var strokeWidth: CGFloat = 2
    /// Desenha preenchido (coração curtido).
    var cheio = false

    var body: some View {
        let scale = size / 24
        let shape = SVGShape(path: forma.path, viewBox: CGRect(x: 0, y: 0, width: 24, height: 24))
        ZStack {
            if cheio {
                shape.fill()
            }
            shape.stroke(style: StrokeStyle(lineWidth: strokeWidth * scale, lineCap: .round, lineJoin: .round))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

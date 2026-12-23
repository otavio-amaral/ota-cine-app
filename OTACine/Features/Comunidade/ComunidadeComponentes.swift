import SwiftUI

// Peças das telas da Comunidade (spec/recursos.md §11.4): pôster pequeno, curtir, contagem de
// comentários, texto com cuidado de spoiler, cartão de resenha, leque de pôsteres, abas e barras.
// Os cartões grandes com a arte do filme estão em ComunidadeArte.swift. Sem menus de toque longo;
// tudo com rótulo para o VoiceOver.

// MARK: - Pôster pequeno

/// Pôster 2:3 pelo `itemId` (ou pela chave, se o arquivo foi trocado). Sem o filme na biblioteca:
/// o título sobre o breu.
struct ComunidadePoster: View {
    let itemId: String?
    let chave: String?
    let titulo: String?
    var largura: CGFloat = 56
    var raio: CGFloat = 6

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var session: SessionStore

    var body: some View {
        let item = comunidade.item(itemId: itemId, chave: chave)
        let shape = RoundedRectangle(cornerRadius: raio, style: .circular)
        ZStack {
            Color.breu3
            if let item, let url = session.client?.primaryURL(item, maxWidth: largura > 90 ? 420 : 240) {
                RemoteImage(url: url)
            } else if let t = titulo ?? item?.name {
                Text(t)
                    .font(.ui(max(9, largura * 0.14), .semibold))
                    .foregroundStyle(Color.cinza)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .minimumScaleFactor(0.7)
                    .padding(4)
            }
        }
        .frame(width: largura, height: largura * 1.5)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
        .accessibilityHidden(true)
    }
}

// MARK: - Curtir e comentários

/// Coração com o número de curtidas (não aparece nas coisas da própria pessoa).
struct ComunidadeCurtirBotao: View {
    let alvo: String
    let euCurti: Bool
    let total: Int
    var tamanho: CGFloat = 18
    /// "2 curtidas" em vez de só o número (resenha e lista abertas).
    var porExtenso = false

    @EnvironmentObject private var comunidade: ComunidadeStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let c = comunidade.curtida(alvo, euCurti: euCurti, total: total)
        Button {
            comunidade.curtir(alvo: alvo, euCurti: euCurti, total: total)
        } label: {
            HStack(spacing: 5) {
                ComunidadeIcone(forma: .coracao, size: tamanho, cheio: c.curtido)
                    .foregroundStyle(c.curtido ? Color.vermelho : Color.cinza)
                    .animation(reduceMotion ? nil : .otaSpring(0.3), value: c.curtido)
                if porExtenso || c.total > 0 {
                    Text(porExtenso ? ComunidadeTexto.curtidas(c.total) : "\(c.total)")
                        .font(.ui(14, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(c.curtido ? Color.gelo : Color.cinza)
                }
            }
            .frame(minWidth: 44, minHeight: 36, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressIcon)
        .accessibilityLabel(c.curtido ? ComunidadeTexto.descurtir : ComunidadeTexto.curtir)
        .accessibilityValue(ComunidadeTexto.curtidas(c.total))
        .accessibilityAddTraits(c.curtido ? .isSelected : [])
    }
}

/// Nas minhas coisas: o coração parado e "2 curtidas".
struct ComunidadeCurtidasFixas: View {
    let alvo: String
    let euCurti: Bool
    let total: Int

    @EnvironmentObject private var comunidade: ComunidadeStore

    var body: some View {
        let c = comunidade.curtida(alvo, euCurti: euCurti, total: total)
        HStack(spacing: 6) {
            ComunidadeIcone(forma: .coracao, size: 20)
            Text(ComunidadeTexto.curtidas(c.total))
                .font(.ui(14, .semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .foregroundStyle(Color.cinza)
        .frame(minHeight: 36)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ComunidadeTexto.curtidas(c.total))
    }
}

/// Balão com o número de comentários (só leitura; o cartão leva à resenha ou à lista).
struct ComunidadeComentariosNumero: View {
    let alvo: String
    let base: Int
    var tamanho: CGFloat = 18

    @EnvironmentObject private var comunidade: ComunidadeStore

    var body: some View {
        let n = comunidade.numeroComentarios(alvo, base: base)
        HStack(spacing: 5) {
            ComunidadeIcone(forma: .balao, size: tamanho)
            if n > 0 {
                Text("\(n)")
                    .font(.ui(14, .semibold))
                    .monospacedDigit()
            }
        }
        .foregroundStyle(Color.cinza)
        .frame(minWidth: 44, minHeight: 36, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ComunidadeTexto.comentarios(n))
    }
}

// MARK: - Estrelas, coração e "reviu"

/// "★★★★☆ ♥ ⟳ reviu" numa linha (o que existir).
struct ComunidadeNotaLinha: View {
    let estrelas: Int?
    let curtiu: Bool
    let revisto: Bool
    var tamanho: CGFloat = 14

    var body: some View {
        if estrelas != nil || curtiu || revisto {
            HStack(spacing: 8) {
                if let n = estrelas {
                    CasaEstrelas(n: n, size: tamanho)
                }
                if curtiu {
                    ComunidadeIcone(forma: .coracao, size: tamanho + 1, cheio: true)
                        .foregroundStyle(Color.vermelho)
                }
                if revisto {
                    HStack(spacing: 3) {
                        ComunidadeIcone(forma: .reviu, size: tamanho)
                        Text(ComunidadeTexto.reviu)
                            .font(.ui(tamanho - 1, .semibold))
                    }
                    .foregroundStyle(Color.cinza)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(ComunidadeNotaLinha.rotulo(estrelas: estrelas, curtiu: curtiu, revisto: revisto))
        }
    }

    static func rotulo(estrelas: Int?, curtiu: Bool, revisto: Bool) -> String {
        var partes: [String] = []
        if let n = estrelas { partes.append(CasaTexto.estrelasRotulo(n)) }
        if curtiu { partes.append(ComunidadeTexto.gostei) }
        if revisto { partes.append(ComunidadeTexto.reviu) }
        return partes.joined(separator: ", ")
    }
}

// MARK: - Texto da resenha (spoiler e "ler mais")

/// O texto (ou a frase) da resenha. Spoiler de um filme que eu ainda não vi: desfocado, com
/// "Tem spoiler · Mostrar". `linhas` limita (o feed usa 4, com "ler mais" levando à resenha).
struct ComunidadeTextoResenha: View {
    let resenha: ComunidadeResenha
    var linhas: Int? = nil
    var tamanho: CGFloat = 15
    var abrir: (() -> Void)? = nil

    @EnvironmentObject private var comunidade: ComunidadeStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let corpo = resenha.corpo {
            let frase = resenha.texto == nil
            let texto = frase ? CasaTexto.frase(corpo) : corpo
            if comunidade.escondeSpoiler(resenha) {
                ZStack {
                    Text(texto)
                        .font(.ui(tamanho))
                        .foregroundStyle(Color.gelo82)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .blur(radius: 7)
                        .accessibilityHidden(true)
                    Button {
                        if reduceMotion {
                            comunidade.mostrarSpoiler(resenha.alvo)
                        } else {
                            withAnimation(.otaEase(0.3)) { comunidade.mostrarSpoiler(resenha.alvo) }
                        }
                    } label: {
                        (Text(ComunidadeTexto.temSpoiler) + Text(" · ").foregroundColor(Color.cinza)
                            + Text(ComunidadeTexto.mostrar).fontWeight(.bold))
                            .font(.ui(14, .semibold))
                            .foregroundStyle(Color.gelo)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(Capsule().fill(Color(rgba: 14, 11, 12, 0.72)))
                            .overlay(Capsule().strokeBorder(Color.linha, lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.pressPill)
                    .accessibilityLabel(ComunidadeTexto.temSpoiler)
                    .accessibilityHint(ComunidadeTexto.mostrar)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if let abrir {
                Button(action: abrir) {
                    conteudo(texto, frase: frase)
                }
                .buttonStyle(.pressLink)
            } else {
                conteudo(texto, frase: frase)
            }
        }
    }

    private func conteudo(_ texto: String, frase: Bool) -> some View {
        let longo = linhas != nil && ComunidadeTextoResenha.longo(texto, linhas: linhas ?? 4)
        return VStack(alignment: .leading, spacing: 4) {
            Text(texto)
                .font(.ui(tamanho))
                .italic(frase)
                .foregroundStyle(Color.gelo82)
                .lineLimit(linhas)
                .lineSpacing(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if longo {
                Text(ComunidadeTexto.lerMais)
                    .font(.ui(14, .bold))
                    .foregroundStyle(Color.gelo)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Passa de `linhas` (contando ~42 caracteres por linha e as quebras).
    static func longo(_ s: String, linhas: Int) -> Bool {
        var total = 0
        for parte in s.split(separator: "\n", omittingEmptySubsequences: false) {
            total += max(1, Int((Double(parte.count) / 42).rounded(.up)))
        }
        return total > linhas
    }
}

// MARK: - Cabeçalho "Vi avaliou Duna"

enum ComunidadeFrase {
    /// "**Vi** viu *Duna*", "**Vi** avaliou *Duna*", "**Ota** criou a lista *Terror de domingo*".
    static func acao(_ nome: String, _ verbo: String, _ titulo: String) -> Text {
        Text(nome).fontWeight(.bold).foregroundColor(Color.gelo)
            + Text(" " + verbo + " ").foregroundColor(Color.gelo82)
            + Text(OTAText.nobrName(titulo)).italic().foregroundColor(Color.gelo)
    }
}

// MARK: - Cartão de resenha (perfil e "Ver todas")

/// avaliou: pôster, "**Vi** avaliou *Duna*", estrelas, coração, "reviu", o texto até 4 linhas
/// com "ler mais", curtir (não nas minhas) e comentários. Tocar → Resenha.
struct ComunidadeCartaoResenha: View {
    let resenha: ComunidadeResenha
    /// `t` do feed; sem ele, a data em que a resenha mudou.
    var tempo: String? = nil

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    var body: some View {
        let r = comunidade.resenha(resenha.alvo) ?? resenha
        let filme = comunidade.item(itemId: r.itemId, chave: r.chave)
        let titulo = filme?.name ?? r.titulo ?? ""
        let nome = ComunidadeTexto.nome(r.de)
        let quando = ComunidadeData.relativo(CasaLocal.date(tempo) ?? r.dataAtualizada)
        // Só o coração: "gostou de", sem repetir a nota embaixo.
        let soGostou = r.curtiu && r.estrelas == nil && r.corpo == nil
        let verbo = soGostou ? ComunidadeTexto.gostouDe : ComunidadeTexto.avaliou
        let abrir = { router.push(.resenha(chave: r.chave, uid: r.de.id)) }
        HStack(alignment: .top, spacing: 12) {
            Button(action: abrir) {
                ComunidadePoster(itemId: r.itemId, chave: r.chave, titulo: titulo, largura: 56)
            }
            .buttonStyle(.pressPoster)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                Button(action: abrir) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            ComunidadeFrase.acao(nome, verbo, titulo)
                                .font(.ui(15))
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(quando)
                                .font(.ui(13))
                                .foregroundStyle(Color.cinza)
                                .lineLimit(1)
                                .fixedSize()
                        }
                        if !soGostou || r.revisto {
                            ComunidadeNotaLinha(estrelas: r.estrelas, curtiu: r.curtiu, revisto: r.revisto)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressLink)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(rotulo(nome: nome, verbo: verbo, titulo: titulo, quando: quando, r: r))
                .accessibilityAddTraits(.isButton)

                ComunidadeTextoResenha(resenha: r, linhas: 4, abrir: abrir)
                    .padding(.top, 2)

                HStack(spacing: 14) {
                    if !comunidade.ehEu(r.de.id) {
                        ComunidadeCurtirBotao(alvo: r.alvo, euCurti: r.euCurti, total: r.curtidas)
                    }
                    Button(action: abrir) {
                        ComunidadeComentariosNumero(alvo: r.alvo, base: r.comentarios)
                    }
                    .buttonStyle(.pressIcon)
                    Spacer(minLength: 0)
                }
                .padding(.top, -2)
            }
        }
        .padding(.vertical, 12)
    }

    private func rotulo(nome: String, verbo: String, titulo: String, quando: String, r: ComunidadeResenha) -> String {
        var partes = [nome + " " + verbo + " " + titulo]
        let nota = ComunidadeNotaLinha.rotulo(estrelas: r.estrelas, curtiu: r.curtiu, revisto: r.revisto)
        if !nota.isEmpty { partes.append(nota) }
        partes.append(quando)
        return partes.joined(separator: ", ")
    }
}

// MARK: - Leque de pôsteres e cartão de lista

/// Até 4 pôsteres sobrepostos (o primeiro na frente). `girar` abre em leque (cartões da grade):
/// cada pôster gira um pouco a partir da base, como cartas na mão.
struct ComunidadeLeque: View {
    let capas: [String]
    var largura: CGFloat = 60
    var passo: CGFloat = 22
    var girar = false

    var body: some View {
        let lista = Array(capas.prefix(4))
        let n = max(1, lista.count)
        ZStack(alignment: .leading) {
            ForEach(Array((0..<n).reversed()), id: \.self) { i in
                Group {
                    if i < lista.count {
                        ComunidadePoster(itemId: lista[i], chave: nil, titulo: nil, largura: largura, raio: 5)
                    } else {
                        RoundedRectangle(cornerRadius: 5, style: .circular)
                            .fill(Color.breu3)
                            .frame(width: largura, height: largura * 1.5)
                    }
                }
                .shadow(color: Color.black.opacity(0.45), radius: 4, x: 2, y: 0)
                .rotationEffect(.degrees(girar ? ComunidadeLeque.angulo(i, de: n) : 0), anchor: .bottom)
                .offset(x: CGFloat(i) * passo)
            }
        }
        .frame(width: largura + CGFloat(n - 1) * passo, height: largura * 1.5, alignment: .leading)
        .padding(.top, girar && n > 1 ? largura * 0.08 : 0)
        .accessibilityHidden(true)
    }

    /// De -7° (o da frente) a +7° (o de trás), simétrico.
    static func angulo(_ i: Int, de n: Int) -> Double {
        guard n > 1 else { return 0 }
        return (Double(i) - Double(n - 1) / 2) * (14 / Double(n - 1))
    }
}

/// Cartão da grade de listas: leque, título, dono, "12 filmes" e curtidas. Tocar → Lista.
struct ComunidadeListaCartao: View {
    let lista: ComunidadeLista
    var mostraDono = true

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    var body: some View {
        let c = comunidade.curtida(lista.alvo, euCurti: lista.euCurti, total: lista.curtidas)
        let dono = ComunidadeTexto.nome(lista.de)
        Button {
            router.push(.lista(id: lista.id))
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ComunidadeLeque(capas: lista.capas, largura: 56, passo: 22, girar: true)
                    .padding(.bottom, 4)
                Text(lista.titulo)
                    .font(.ui(16, .bold))
                    .foregroundStyle(Color.gelo)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    if mostraDono {
                        ComunidadeAvatar(pessoa: lista.de, size: 18)
                        Text(dono)
                            .font(.ui(13, .semibold))
                            .foregroundStyle(Color.gelo82)
                            .lineLimit(1)
                        Text("·").foregroundStyle(Color.cinza)
                    }
                    Text(ComunidadeTexto.filmes(lista.qtd))
                        .font(.ui(13))
                        .foregroundStyle(Color.cinza)
                        .lineLimit(1)
                    if c.total > 0 {
                        HStack(spacing: 3) {
                            ComunidadeIcone(forma: .coracao, size: 13, cheio: c.curtido)
                            Text("\(c.total)").font(.ui(13)).monospacedDigit()
                        }
                        .foregroundStyle(c.curtido ? Color.vermelho : Color.cinza)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular).fill(Color.breu2))
            .overlay(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular).strokeBorder(Color.linha, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular))
        }
        .buttonStyle(.pressTile)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rotulo(dono: dono, curtidas: c.total))
        .accessibilityAddTraits(.isButton)
    }

    private func rotulo(dono: String, curtidas: Int) -> String {
        var partes = [lista.titulo]
        if mostraDono { partes.append(dono) }
        partes.append(ComunidadeTexto.filmes(lista.qtd))
        if curtidas > 0 { partes.append(ComunidadeTexto.curtidas(curtidas)) }
        return partes.joined(separator: ", ")
    }
}

// MARK: - Abas

/// Abas de texto com o risco vermelho embaixo da escolhida ("Atividade" / "Listas"; "Diário" /
/// "Resenhas" / "Listas" / "Números") e a linha fina ao longo da página.
struct ComunidadeAbas<Valor: Hashable>: View {
    let valores: [Valor]
    let titulo: (Valor) -> String
    @Binding var selecao: Valor

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 22) {
                ForEach(valores, id: \.self) { v in
                    aba(v)
                }
            }
            .padding(.horizontal, OTALayout.gutter)
        }
        .background(alignment: .bottom) {
            Rectangle().fill(Color.linha).frame(height: 1)
                .padding(.horizontal, OTALayout.gutter)
        }
    }

    private func aba(_ v: Valor) -> some View {
        let on = v == selecao
        return Button {
            if reduceMotion {
                selecao = v
            } else {
                withAnimation(.otaEase(0.25)) { selecao = v }
            }
        } label: {
            Text(titulo(v))
                .font(.ui(15, .semibold))
                .foregroundStyle(on ? Color.gelo : Color.gelo.opacity(0.5))
                .lineLimit(1)
                .frame(height: 42)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(on ? Color.vermelho : Color.clear)
                        .frame(height: 3)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressNone)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Título de seção

/// "Da comunidade", "Favoritos", "Comentários": 19 pt em negrito, como os outros títulos.
struct ComunidadeSecao: View {
    let titulo: String

    var body: some View {
        Text(titulo)
            .font(.ui(19, .bold))
            .tracking(-0.34)
            .foregroundStyle(Color.gelo)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Barras

/// Uma barra vertical: o número em cima, a barra vermelha e o rótulo embaixo.
struct ComunidadeBarra: View {
    let valor: Int
    let maximo: Int
    let rotulo: String
    let altura: CGFloat
    var destaque = false

    var body: some View {
        VStack(spacing: 5) {
            Text(valor > 0 ? "\(valor)" : " ")
                .font(.ui(12, .bold))
                .monospacedDigit()
                .foregroundStyle(Color.gelo82)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 3, bottomTrailingRadius: 3,
                                   topTrailingRadius: 6, style: .circular)
                .fill(preenchimento)
                .frame(maxWidth: 44)
                .frame(height: max(3, altura * CGFloat(valor) / CGFloat(max(1, maximo))))
            Text(rotulo)
                .font(.ui(12, .semibold))
                .foregroundStyle(destaque ? Color.gelo : Color.cinza)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }

    private var preenchimento: LinearGradient {
        let cores = valor > 0 ? [Color.vermelho, Color.vermelho3] : [Color.otaFill, Color.otaFill]
        return LinearGradient(colors: cores, startPoint: .top, endPoint: .bottom)
    }
}

/// Barras por mês (o rótulo do mês corrente mais claro). "Filmes por mês em 2026".
struct ComunidadeBarrasMes: View {
    let valores: [Int]
    var mesAtual: Int? = nil
    var altura: CGFloat = 110

    var body: some View {
        let maximo = max(1, valores.max() ?? 1)
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(Array(valores.prefix(12).enumerated()), id: \.offset) { i, v in
                ComunidadeBarra(valor: v, maximo: maximo,
                                rotulo: i < ComunidadeTexto.mesesLetra.count ? ComunidadeTexto.mesesLetra[i] : "",
                                altura: altura, destaque: i == mesAtual)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(rotulo(i, v))
            }
        }
        .frame(height: altura + 40, alignment: .bottom)
    }

    private func rotulo(_ i: Int, _ v: Int) -> String {
        let mes = i < ComunidadeTexto.mesesNome.count ? ComunidadeTexto.mesesNome[i] : ""
        return mes.capitalized + ": " + ComunidadeTexto.filmes(v)
    }
}

/// Distribuição de estrelas: 5 barras, de "1★" a "5★".
struct ComunidadeBarrasEstrelas: View {
    /// `porEstrela`: [n1, n2, n3, n4, n5].
    let valores: [Int]
    var altura: CGFloat = 110

    var body: some View {
        let maximo = max(1, valores.max() ?? 1)
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(Array(valores.prefix(5).enumerated()), id: \.offset) { i, v in
                ComunidadeBarra(valor: v, maximo: maximo, rotulo: "\(i + 1)★", altura: altura)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(CasaTexto.estrelasRotulo(i + 1) + ": \(v)")
            }
        }
        .frame(height: altura + 40, alignment: .bottom)
        .frame(maxWidth: 420, alignment: .leading)
    }
}

/// Mini histograma do Detalhe (5 barrinhas verticais, 1 a 5 estrelas).
struct ComunidadeMiniHistograma: View {
    let valores: [Int]
    var altura: CGFloat = 34

    var body: some View {
        let maximo = max(1, valores.max() ?? 1)
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                let v = i < valores.count ? valores[i] : 0
                RoundedRectangle(cornerRadius: 2, style: .circular)
                    .fill(Color.gelo.opacity(v > 0 ? 0.7 : 0.14))
                    .frame(width: 12, height: max(3, altura * CGFloat(v) / CGFloat(maximo)))
            }
        }
        .frame(height: altura, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

// MARK: - Estados

/// Erro de carga com "Tentar de novo".
struct ComunidadeErro: View {
    var texto: String = ComunidadeTexto.naoCarregou
    let tentar: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(texto)
                .font(.ui(16, .semibold))
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            OTAButton(ComunidadeTexto.tentarDeNovo, kind: .white, action: tentar)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, OTALayout.gutter)
        .padding(.vertical, 32)
    }
}

/// Indicador pequeno ("carregando mais").
struct ComunidadeCarregando: View {
    var body: some View {
        ProgressView()
            .tint(Color.cinza)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
    }
}

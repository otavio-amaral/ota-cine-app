import SwiftUI

// Peças do layout novo da Comunidade (spec/recursos.md §11.3 e §11.4): a arte do filme atrás dos
// cartões e no topo das páginas, a resenha grande, a lista grande, "Assistindo agora",
// "Em alta na casa" e "Vistos na casa". Iguais às do site no celular.

// MARK: - Arte do filme

/// Fundo do filme ou da série preenchendo o quadro (quem usa dá o tamanho e corta). Sem fundo na
/// biblioteca: o pôster (`reservaPoster`) ou, só com o Id, o fundo pedido direto (`semBiblioteca`).
struct ComunidadeFundo: View {
    let itemId: String?
    let chave: String?
    var largura: Int = 900
    var foco = UnitPoint(x: 0.5, y: 0.25)
    var reservaPoster = false
    var semBiblioteca = false

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var session: SessionStore

    private var url: URL? {
        guard let client = session.client else { return nil }
        if let item = comunidade.item(itemId: itemId, chave: chave) {
            if let u = client.backdropURL(item, maxWidth: largura) { return u }
            return reservaPoster ? client.primaryURL(item, maxWidth: 600) : nil
        }
        guard semBiblioteca, let itemId, !itemId.isEmpty else { return nil }
        return client.url("/Items/\(itemId)/Images/Backdrop/0", [
            URLQueryItem(name: "maxWidth", value: String(largura)),
            URLQueryItem(name: "quality", value: "88"),
        ])
    }

    var body: some View {
        RemoteImage(url: url, mode: .fill(foco), curve: Animation.otaEase)
            .accessibilityHidden(true)
    }
}

/// A arte atrás do alto de uma página (perfil, resenha e lista), sumindo no breu.
struct ComunidadeArteTopo: View {
    let itemId: String?
    let chave: String?
    let altura: CGFloat
    var reservaPoster = false

    var body: some View {
        ZStack {
            Color.breu2
            ComunidadeFundo(itemId: itemId, chave: chave, largura: 1600, foco: UnitPoint(x: 0.5, y: 0.22),
                            reservaPoster: reservaPoster)
            LinearGradient(stops: [
                Gradient.Stop(color: Color.breu, location: 0.02),
                Gradient.Stop(color: Color(rgba: 11, 9, 10, 0.62), location: 0.42),
                Gradient.Stop(color: Color(rgba: 11, 9, 10, 0.25), location: 1),
            ], startPoint: .bottom, endPoint: .top)
        }
        .frame(maxWidth: .infinity)
        .frame(height: altura)
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// O logo do título ou, sem logo, o nome escrito.
struct ComunidadeLogoOuNome: View {
    let itemId: String?
    let chave: String?
    let titulo: String
    let larguraMaxima: CGFloat

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var session: SessionStore
    @State private var falhou: URL?

    private var url: URL? {
        guard let item = comunidade.item(itemId: itemId, chave: chave),
              let u = session.client?.logoURL(item, maxWidth: 420), u != falhou else { return nil }
        return u
    }

    var body: some View {
        if let u = url {
            RemoteImage(url: u, mode: .fit, curve: Animation.otaEase, onFailure: { falhou = u })
                .frame(maxWidth: larguraMaxima, maxHeight: 46, alignment: .bottomLeading)
        } else {
            Text(OTAText.nobrName(titulo))
                .font(.ui(20, .bold))
                .tracking(-0.4)
                .foregroundStyle(Color.gelo)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(.trailing, 40)
        }
    }
}

// MARK: - Resenha grande

/// Cartão da conversa: a arte do filme com o logo, quem escreveu, a nota e o texto. Tocar na
/// arte ou no texto → Resenha; no nome → Perfil. `esticar` iguala a altura numa fileira.
struct ComunidadeResenhaGrande: View {
    let item: ComunidadeFeedItem
    let largura: CGFloat
    var linhas = 5
    var esticar = false

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    var body: some View {
        if let base = item.avaliacao {
            cartao(comunidade.resenha(base.alvo) ?? base)
        }
    }

    private func abrir(_ r: ComunidadeResenha) {
        router.push(.resenha(chave: r.chave, uid: r.de.id))
    }

    private func cartao(_ r: ComunidadeResenha) -> some View {
        let forma = RoundedRectangle(cornerRadius: 18, style: .circular)
        return VStack(alignment: .leading, spacing: 0) {
            arte(r)
            VStack(alignment: .leading, spacing: 0) {
                quem(r)
                ComunidadeNotaLinha(estrelas: r.estrelas, curtiu: r.curtiu, revisto: r.revisto, tamanho: 15)
                    .padding(.top, 8)
                texto(r)
                    .padding(.top, 10)
                if esticar { Spacer(minLength: 0) }
                acoes(r)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .frame(width: largura)
        .frame(maxHeight: esticar ? .infinity : nil, alignment: .top)
        .background(Color.breu2)
        .clipShape(forma)
    }

    private func arte(_ r: ComunidadeResenha) -> some View {
        let titulo = comunidade.nomeDoFilme(itemId: r.itemId, chave: r.chave, titulo: r.titulo)
        return Button {
            abrir(r)
        } label: {
            ZStack(alignment: .bottomLeading) {
                Color.breu3
                ComunidadeFundo(itemId: r.itemId, chave: r.chave)
                LinearGradient(stops: [
                    Gradient.Stop(color: Color.breu2, location: 0),
                    Gradient.Stop(color: Color.breu2.opacity(0), location: 0.8),
                ], startPoint: .bottom, endPoint: .top)
                ComunidadeLogoOuNome(itemId: r.itemId, chave: r.chave, titulo: titulo,
                                     larguraMaxima: largura * 0.46)
                    .padding(.leading, 18)
                    .padding(.bottom, 8)
            }
            .frame(width: largura, height: (largura * 9 / 21).rounded())
            .clipped()
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressNone)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ComunidadeTexto.resenhaDe(ComunidadeTexto.nome(r.de), titulo))
        .accessibilityAddTraits(.isButton)
    }

    private func quem(_ r: ComunidadeResenha) -> some View {
        let nome = ComunidadeTexto.nome(r.de)
        return HStack(spacing: 8) {
            Button {
                router.push(.pessoa(uid: r.de.id))
            } label: {
                HStack(spacing: 8) {
                    ComunidadeAvatar(pessoa: r.de, size: 30)
                    Text(nome)
                        .font(.ui(16, .bold))
                        .foregroundStyle(Color.gelo)
                        .lineLimit(1)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressLink)
            .accessibilityLabel(nome)
            Spacer(minLength: 0)
            Text(ComunidadeData.relativo(item.data ?? r.dataAtualizada))
                .font(.ui(13, .medium))
                .foregroundStyle(Color.cinza)
                .lineLimit(1)
        }
    }

    private func texto(_ r: ComunidadeResenha) -> some View {
        let tampa = comunidade.escondeSpoiler(r)
        return Button {
            abrir(r)
        } label: {
            Text(tampa ? ComunidadeTexto.abrirSpoiler : (r.corpo ?? ""))
                .font(.ui(17))
                .underline(tampa)
                .foregroundStyle(tampa ? Color.cinza : Color.gelo)
                .lineSpacing(3)
                .lineLimit(linhas)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressLink)
    }

    private func acoes(_ r: ComunidadeResenha) -> some View {
        HStack(spacing: 14) {
            if !comunidade.ehEu(r.de.id) {
                ComunidadeCurtirBotao(alvo: r.alvo, euCurti: r.euCurti, total: r.curtidas)
            }
            Button {
                abrir(r)
            } label: {
                ComunidadeComentariosNumero(alvo: r.alvo, base: r.comentarios)
            }
            .buttonStyle(.pressIcon)
            Spacer(minLength: 0)
        }
    }
}

/// Lista na conversa: o leque grande e "**Vi** criou a lista *Para chorar no sofá* · 4 filmes".
struct ComunidadeListaGrande: View {
    let lista: ComunidadeLista
    /// `t` do feed; o tempo só aparece se foi hoje.
    let data: Date?

    @EnvironmentObject private var router: Router

    var body: some View {
        let nome = ComunidadeTexto.nome(lista.de)
        let qtd = ComunidadeTexto.filmes(lista.qtd)
        let hoje = data.map { Calendar.current.isDateInToday($0) } ?? false
        let quando = hoje ? ComunidadeData.relativo(data) : ""
        Button {
            router.push(.lista(id: lista.id))
        } label: {
            VStack(spacing: 20) {
                ComunidadeLeque(capas: lista.capas, largura: 84, passo: 36, girar: true)
                    .frame(maxWidth: .infinity, minHeight: 160)
                HStack(alignment: .top, spacing: 10) {
                    ComunidadeAvatar(pessoa: lista.de, size: 30)
                    (ComunidadeFrase.acao(nome, ComunidadeTexto.criouALista, lista.titulo)
                        + Text(" · " + qtd).foregroundColor(Color.gelo82))
                        .font(.ui(17))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 3)
                    if !quando.isEmpty {
                        Text(quando)
                            .font(.ui(13, .medium))
                            .foregroundStyle(Color.cinza)
                            .lineLimit(1)
                            .padding(.top, 6)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 18, style: .circular).fill(Color.breu2))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .circular))
        }
        .buttonStyle(.pressTile)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([nome, ComunidadeTexto.criouALista, lista.titulo, qtd, quando]
            .filter { !$0.isEmpty }.joined(separator: " "))
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Assistindo agora

/// Cartão grande de quem está vendo algo neste momento. Tocar → o filme ou a série.
struct ComunidadeVivoCartao: View {
    let vivo: ComunidadeVivo
    let largura: CGFloat
    /// Numa fileira com resenhas: ocupa a altura toda (mínimo 230). Senão, 16:9.
    var esticar = false

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    var body: some View {
        let forma = RoundedRectangle(cornerRadius: 18, style: .circular)
        Button {
            abrir()
        } label: {
            quadro
                .clipShape(forma)
                .contentShape(forma)
        }
        .buttonStyle(.pressTile)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rotulo)
        .accessibilityAddTraits(.isButton)
    }

    private var nome: String {
        comunidade.ehEu(vivo.de.id) ? ComunidadeTexto.voce : ComunidadeTexto.nome(vivo.de)
    }

    private var rotulo: String {
        let partes = [nome, vivo.pausado ? ComunidadeTexto.pausado : "", vivo.nomeGrande, ComunidadeTexto.falta(vivo)]
        return partes.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    @ViewBuilder
    private var quadro: some View {
        if esticar {
            camadas
                .frame(width: largura)
                .frame(minHeight: 230, maxHeight: .infinity)
        } else {
            camadas
                .frame(width: largura, height: (largura * 9 / 16).rounded())
        }
    }

    private var camadas: some View {
        ZStack(alignment: .bottomLeading) {
            Color.breu3
            ComunidadeFundo(itemId: vivo.idDaPagina, chave: vivo.ehEpisodio ? nil : vivo.chave,
                            foco: .center, semBiblioteca: true)
            LinearGradient(stops: [
                Gradient.Stop(color: Color(rgba: 11, 9, 10, 0.92), location: 0),
                Gradient.Stop(color: Color(rgba: 11, 9, 10, 0), location: 0.75),
            ], startPoint: .bottom, endPoint: .top)
            textos
                .padding(.horizontal, 18)
                .padding(.bottom, 20)
            Rectangle()
                .fill(Color.vermelho)
                .frame(width: largura * CGFloat(vivo.fracao), height: 4)
        }
    }

    private var textos: some View {
        let falta = ComunidadeTexto.falta(vivo)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                ComunidadeAvatar(pessoa: vivo.de, size: 30)
                Text(nome)
                    .font(.ui(15, .bold))
                    .foregroundStyle(Color.gelo)
                    .lineLimit(1)
                if vivo.pausado {
                    Text(ComunidadeTexto.pausado)
                        .font(.ui(13))
                        .foregroundStyle(Color.cinza)
                }
            }
            Text(OTAText.nobrName(vivo.nomeGrande))
                .font(.ui(20, .bold))
                .tracking(-0.4)
                .foregroundStyle(Color.gelo)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            if !falta.isEmpty {
                Text(falta)
                    .font(.ui(14, .medium))
                    .monospacedDigit()
                    .foregroundStyle(Color.gelo82)
                    .lineLimit(1)
            }
        }
    }

    private func abrir() {
        guard let id = vivo.idDaPagina else { return }
        if vivo.ehEpisodio {
            router.openSeries(id)
        } else if let item = comunidade.item(itemId: vivo.itemId, chave: vivo.chave) {
            router.openItem(item)
        } else {
            router.openMovie(id)
        }
    }
}

// MARK: - Em alta na casa

/// Um título que mais de uma pessoa viu ou avaliou, ou com média 4 para cima (`emAlta` do site).
struct ComunidadeAlta: Identifiable, Hashable {
    let chave: String
    let itemId: String?
    let titulo: String?
    let gente: [CasaPessoa]
    let media: Double?

    var id: String { chave }

    static func montar(_ feed: [ComunidadeFeedItem]) -> [ComunidadeAlta] {
        struct Grupo {
            var itemId: String?
            var titulo: String?
            var gente: [CasaPessoa] = []
            var notas: [String: Int] = [:]
        }
        var ordem: [String] = []
        var grupos: [String: Grupo] = [:]
        for x in feed where x.tipo != .lista {
            guard let chave = x.chaveFilme, !x.de.id.isEmpty else { continue }
            if grupos[chave] == nil { ordem.append(chave) }
            var g = grupos[chave] ?? Grupo(itemId: x.itemFilme, titulo: x.tituloFilme)
            if !g.gente.contains(where: { $0.id == x.de.id }) { g.gente.append(x.de) }
            if let n = x.avaliacao?.estrelas, g.notas[x.de.id] == nil { g.notas[x.de.id] = n }
            grupos[chave] = g
        }
        var out: [ComunidadeAlta] = []
        for chave in ordem {
            guard let g = grupos[chave] else { continue }
            let soma = g.notas.values.reduce(0, +)
            let media: Double? = g.notas.isEmpty ? nil : Double(soma) / Double(g.notas.count)
            if g.gente.count > 1 || (media ?? 0) >= 4 {
                out.append(ComunidadeAlta(chave: chave, itemId: g.itemId, titulo: g.titulo, gente: g.gente, media: media))
            }
        }
        // Ordem estável: mais gente, depois a maior média, depois o mais recente.
        let ordenado = out.enumerated().sorted { a, b in
            let x = a.element, y = b.element
            if x.gente.count != y.gente.count { return x.gente.count > y.gente.count }
            let mx = x.media ?? 0, my = y.media ?? 0
            if mx != my { return mx > my }
            return a.offset < b.offset
        }
        return Array(ordenado.map { $0.element }.prefix(8))
    }
}

struct ComunidadeAltaCartao: View {
    let alta: ComunidadeAlta

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    var body: some View {
        let filme = comunidade.item(itemId: alta.itemId, chave: alta.chave)
        let titulo = comunidade.nomeDoFilme(itemId: alta.itemId, chave: alta.chave, titulo: alta.titulo)
        Button {
            if let filme { router.openItem(filme) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                ComunidadePoster(itemId: alta.itemId, chave: alta.chave, titulo: titulo, largura: 118, raio: 10)
                HStack(spacing: 6) {
                    HStack(spacing: -5) {
                        ForEach(Array(alta.gente.prefix(4)), id: \.id) { p in
                            ComunidadeAvatar(pessoa: p, size: 20)
                                .background(Circle().fill(Color.breu).padding(-2))
                        }
                    }
                    Spacer(minLength: 0)
                    if let m = alta.media {
                        Text(ComunidadeTexto.decimal(m) + " ★")
                            .font(.ui(14, .bold))
                            .monospacedDigit()
                            .foregroundStyle(Color.gelo)
                            .lineLimit(1)
                    }
                }
                .frame(width: 118)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressPoster)
        .disabled(filme == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titulo + ", " + OTAFormat.plural(alta.gente.count, "pessoa", "pessoas"))
        .accessibilityAddTraits(filme == nil ? [] : .isButton)
    }
}

// MARK: - Vistos na casa

/// O que foi só visto (ou só estrelado): pôster, título e quem viu.
struct ComunidadeVistoCartao: View {
    let item: ComunidadeFeedItem

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    var body: some View {
        let filme = comunidade.item(itemId: item.itemFilme, chave: item.chaveFilme)
        let titulo = comunidade.nomeDoFilme(itemId: item.itemFilme, chave: item.chaveFilme,
                                            titulo: item.tituloFilme, serie: item.serie)
        let nome = ComunidadeTexto.nome(item.de)
        let eps = item.avaliacao == nil
            ? ComunidadeTexto.episodios(serie: item.serie, episodios: item.episodios, ep: item.ep) : ""
        Button {
            if let filme { router.openItem(filme) }
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                ComunidadePoster(itemId: item.itemFilme, chave: item.chaveFilme, titulo: titulo, largura: 96, raio: 10)
                Text(OTAText.nobrName(titulo))
                    .font(.ui(13, .semibold))
                    .foregroundStyle(Color.gelo)
                    .lineLimit(1)
                    .padding(.top, 8)
                HStack(spacing: 6) {
                    ComunidadeAvatar(pessoa: item.de, size: 20)
                    Text(eps.isEmpty ? nome : nome + " · " + eps)
                        .font(.ui(13))
                        .foregroundStyle(Color.cinza)
                        .lineLimit(1)
                }
                .padding(.top, 4)
            }
            .frame(width: 96, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressPoster)
        .disabled(filme == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rotulo(titulo: titulo, nome: nome, eps: eps))
        .accessibilityAddTraits(filme == nil ? [] : .isButton)
    }

    private func rotulo(titulo: String, nome: String, eps: String) -> String {
        var partes = [titulo, nome]
        if !eps.isEmpty { partes.append(eps) }
        if let a = item.avaliacao {
            let nota = ComunidadeNotaLinha.rotulo(estrelas: a.estrelas, curtiu: a.curtiu, revisto: a.revisto)
            if !nota.isEmpty { partes.append(nota) }
        }
        return partes.joined(separator: ", ")
    }
}

// MARK: - Fileira

/// Fileira horizontal até a borda da tela, com título. O conteúdo define a largura dos cartões.
struct ComunidadeFileira<Conteudo: View>: View {
    let titulo: String
    let espaco: CGFloat
    let conteudo: Conteudo

    init(titulo: String, espaco: CGFloat, @ViewBuilder conteudo: () -> Conteudo) {
        self.titulo = titulo
        self.espaco = espaco
        self.conteudo = conteudo()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ShelfHeader(titulo)
                .padding(.horizontal, OTALayout.gutter)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: espaco) {
                    conteudo
                }
                .padding(.horizontal, OTALayout.gutter)
                .padding(.vertical, 4)
            }
        }
    }
}

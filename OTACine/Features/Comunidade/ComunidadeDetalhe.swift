import SwiftUI

// Detalhe: seção "Da comunidade" (spec/recursos.md §11.4), no lugar da linha "Na casa" (§5.3):
// "3,8 ★ · 5 avaliações" com as 5 barras, avatares de quem viu ("Vi viu 2×"), até 3 resenhas
// (mais curtidas primeiro) com curtir, "Ver todas", "Está em 2 listas" e os botões "Avaliar"
// (ou "Editar minha resenha") e "Adicionar a uma lista". Sem nada: "Ninguém avaliou ainda."
// com Avaliar. O DetailHero já dá o respiro lateral; aqui não há padding horizontal.

struct ComunidadeDaComunidade: View {
    let item: BaseItem

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var session: SessionStore

    @State private var adicionando = false
    @State private var mostraListas = false

    init(item: BaseItem) {
        self.item = item
    }

    var body: some View {
        let chave = item.movieKey
        Group {
            if comunidade.disponivel {
                conteudo(chave: chave, filme: comunidade.filme(chave))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .sheet(isPresented: $adicionando) {
                        ComunidadeAdicionarListaSheet(filme: ComunidadeListaFilme(chave: chave, itemId: item.id,
                                                                                  titulo: item.name))
                            .environmentObject(comunidade)
                            .environmentObject(library)
                            .environmentObject(session)
                    }
            }
        }
        .task(id: chave) {
            await comunidade.abriuDetalhe(item)
            if comunidade.demoAdicionarLista {
                // Capturas: a folha abre sozinha depois que o Detalhe assenta.
                try? await Task.sleep(nanoseconds: 600_000_000)
                adicionando = true
            }
        }
    }

    // MARK: Conteúdo

    @ViewBuilder
    private func conteudo(chave: String, filme: ComunidadeFilme?) -> some View {
        let minha = comunidade.minha(chave)?.temConteudo == true
            || (filme?.avaliacoes.contains { comunidade.ehEu($0.de.id) } ?? false)
        VStack(alignment: .leading, spacing: 14) {
            ComunidadeSecao(titulo: ComunidadeTexto.daComunidade)

            if let f = filme, !f.vazio {
                if let media = f.media, f.total > 0 {
                    resumo(media: media, f: f)
                }
                if !f.viram.isEmpty {
                    viram(f.viram)
                }
                if f.avaliacoes.isEmpty {
                    Text(ComunidadeTexto.ninguem)
                        .font(.ui(15))
                        .foregroundStyle(Color.gelo82)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(f.avaliacoes.prefix(3))) { r in
                            ComunidadeResenhaCurta(resenha: r)
                            Rectangle().fill(Color.linha).frame(height: 1)
                        }
                    }
                    if f.avaliacoes.count > 3 {
                        OTALinkButton(ComunidadeTexto.verTodas, weight: .bold) {
                            router.push(.resenhasFilme(chave: chave))
                        }
                    }
                }
                if !f.listas.isEmpty {
                    listas(f.listas)
                }
                botoes(minha: minha, comLista: true)
            } else {
                Text(ComunidadeTexto.ninguem)
                    .font(.ui(15))
                    .foregroundStyle(Color.gelo82)
                // Como no site: "Adicionar a uma lista" aparece mesmo sem avaliações.
                botoes(minha: minha, comLista: true)
            }
        }
    }

    /// "3,8 ★ · 5 avaliações" e o mini histograma.
    private func resumo(media: Double, f: ComunidadeFilme) -> some View {
        HStack(alignment: .bottom, spacing: 14) {
            Text(ComunidadeTexto.media(media, total: f.total))
                .font(.ui(17, .bold))
                .foregroundStyle(Color.gelo)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            ComunidadeMiniHistograma(valores: f.porEstrela)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(ComunidadeTexto.media(media, total: f.total).replacingOccurrences(of: "★", with: "estrelas"))
    }

    /// Avatares de quem viu: "Vi viu 2×".
    private func viram(_ lista: [ComunidadeViu]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(lista) { v in
                    let nome = comunidade.ehEu(v.de.id) ? ComunidadeTexto.voce : ComunidadeTexto.nome(v.de)
                    let texto = ComunidadeTexto.viuVezes(nome, v.vezes)
                    Button {
                        router.push(.pessoa(uid: v.de.id))
                    } label: {
                        HStack(spacing: 7) {
                            ComunidadeAvatar(pessoa: v.de, size: 28)
                            Text(texto)
                                .font(.ui(14, .semibold))
                                .foregroundStyle(Color.gelo82)
                                .lineLimit(1)
                        }
                        .padding(.leading, 4)
                        .padding(.trailing, 12)
                        .frame(height: 36)
                        .background(Capsule().fill(Color.otaFill))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.pressPill)
                    .accessibilityLabel(texto)
                }
            }
        }
    }

    /// "Está em 2 listas": uma só abre direto; mais de uma mostra os cartões.
    @ViewBuilder
    private func listas(_ ls: [ComunidadeLista]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                if ls.count == 1, let l = ls.first {
                    router.push(.lista(id: l.id))
                } else {
                    mostraListas.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Text(ComunidadeTexto.estaEmListas(ls.count))
                        .font(.ui(15, .semibold))
                    if ls.count > 1 {
                        OTAIcon(.chev, size: 15)
                            .rotationEffect(.degrees(mostraListas ? -90 : 90))
                    }
                }
                .foregroundStyle(Color.gelo)
                .padding(.vertical, 6)
                .otaLinkHitArea()
            }
            .buttonStyle(.pressLink)
            .accessibilityAddTraits(ls.count > 1 && mostraListas ? .isSelected : [])
            if mostraListas && ls.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(ls) { l in
                            ComunidadeListaCartao(lista: l, mostraDono: true)
                                .frame(width: 200)
                        }
                    }
                }
            }
        }
    }

    private func botoes(minha: Bool, comLista: Bool) -> some View {
        HStack(spacing: 10) {
            ComunidadePilulaBotao(titulo: minha ? ComunidadeTexto.editarMinha : ComunidadeTexto.avaliar,
                                  icone: minha ? .lapis : nil, destaque: !minha) {
                comunidade.abrirEscrita(item)
            }
            if comLista {
                ComunidadePilulaBotao(titulo: ComunidadeTexto.adicionarALista) {
                    adicionando = true
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 2)
    }
}

/// Resenha curta do Detalhe: avatar, nome, estrelas/coração, o texto em 3 linhas (com o cuidado
/// de spoiler) e curtir. Tocar → Resenha.
struct ComunidadeResenhaCurta: View {
    let resenha: ComunidadeResenha

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    var body: some View {
        let r = comunidade.resenha(resenha.alvo) ?? resenha
        let nome = ComunidadeTexto.nome(r.de)
        let abrir = { router.push(.resenha(chave: r.chave, uid: r.de.id)) }
        HStack(alignment: .top, spacing: 10) {
            ComunidadeAvatar(pessoa: r.de, size: 32)
            VStack(alignment: .leading, spacing: 5) {
                Button(action: abrir) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(nome)
                            .font(.ui(15, .bold))
                            .foregroundStyle(Color.gelo)
                            .lineLimit(1)
                        ComunidadeNotaLinha(estrelas: r.estrelas, curtiu: r.curtiu, revisto: r.revisto, tamanho: 13)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressLink)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(rotulo(nome: nome, r: r))
                .accessibilityAddTraits(.isButton)
                ComunidadeTextoResenha(resenha: r, linhas: 3, abrir: abrir)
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
                .padding(.top, -4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
    }

    private func rotulo(nome: String, r: ComunidadeResenha) -> String {
        let nota = ComunidadeNotaLinha.rotulo(estrelas: r.estrelas, curtiu: r.curtiu, revisto: r.revisto)
        return nota.isEmpty ? nome : nome + ", " + nota
    }
}

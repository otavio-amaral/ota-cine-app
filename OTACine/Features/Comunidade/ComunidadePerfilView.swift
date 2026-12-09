import SwiftUI
import UIKit

// Perfil (spec/recursos.md §11.4): avatar grande, nome, bio, a faixa "312 filmes · 48 em 2026 ·
// média 3,8", Favoritos (no meu: "Escolher favoritos" e "Editar perfil") e as abas "Diário",
// "Resenhas", "Listas" e "Números".

struct ComunidadePerfilView: View {
    let uid: String

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var session: SessionStore
    @Environment(\.metrics) private var metrics

    @State private var aba: ComunidadeStore.AbaPerfil
    @State private var editando = false

    init(uid: String) {
        self.uid = uid
        _aba = State(initialValue: .diario)
    }

    private var meu: Bool { comunidade.ehEu(uid) }

    var body: some View {
        let store = comunidade
        let id = uid
        OTAScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let p = comunidade.perfil(uid) {
                    conteudo(p)
                        .padding(.top, metrics.pageTopPadding - 16)
                } else {
                    Group {
                        switch comunidade.cargaPerfil(uid) {
                        case .falhou:
                            ComunidadeErro {
                                Task { await comunidade.carregarPerfil(uid) }
                            }
                        case .sumiu:
                            ScreensNoResults(title: ComunidadeTexto.pessoaFora, topPadding: 24)
                        case .nada, .carregando, .pronto:
                            ComunidadeCarregando()
                        }
                    }
                    .padding(.top, metrics.pageTopPadding)
                }
                Color.clear.frame(height: metrics.contentBottomPadding + 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .otaPageFadeIn()
        }
        .refreshable {
            await store.carregarPerfil(id)
        }
        .task {
            if let a = comunidade.demoAba { aba = a }
            await comunidade.carregarPerfil(uid)
            if comunidade.demoEditarPerfil && meu {
                try? await Task.sleep(nanoseconds: 500_000_000)
                editando = true
            }
        }
        .task(id: aba) {
            switch aba {
            case .resenhas:
                await comunidade.carregarResenhasDe(uid)
            case .listas:
                await comunidade.carregarListasDe(uid)
            case .diario, .numeros:
                break
            }
        }
        .sheet(isPresented: $editando) {
            if let p = comunidade.perfil(uid) {
                ComunidadeEditarPerfilSheet(perfil: p)
                    .environmentObject(comunidade)
                    .environmentObject(library)
                    .environmentObject(session)
            }
        }
    }

    // MARK: Conteúdo

    private func conteudo(_ p: ComunidadePerfil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            cabecalho(p)
            favoritos(p)
                .padding(.top, 26)
            ComunidadeAbas(valores: ComunidadeStore.AbaPerfil.allCases, titulo: { $0.titulo }, selecao: $aba)
                .padding(.top, 28)
                .padding(.bottom, 8)
            switch aba {
            case .diario:
                ComunidadePerfilDiario(uid: uid, perfil: p)
            case .resenhas:
                resenhas
            case .listas:
                listas
            case .numeros:
                ComunidadePerfilNumeros(stats: p.stats)
            }
        }
    }

    private func cabecalho(_ p: ComunidadePerfil) -> some View {
        let pessoa = p.pessoa.id.isEmpty ? (comunidade.pessoa(uid) ?? CasaPessoa(id: uid, nome: "")) : p.pessoa
        let nome = ComunidadeTexto.nome(pessoa)
        let faixa = ComunidadeTexto.faixa(p.stats, ano: ComunidadeData.anoAtual())
        return VStack(spacing: 10) {
            ComunidadeAvatar(pessoa: pessoa, size: 96)
            Text(nome)
                .font(.ui(28, .heavy))
                .tracking(-0.5)
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if let bio = p.bio {
                Text(bio)
                    .font(.ui(15))
                    .foregroundStyle(Color.gelo82)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 420)
            }
            Text(faixa)
                .font(.ui(14, .semibold))
                .foregroundStyle(Color.cinza)
                .multilineTextAlignment(.center)
            if meu {
                ComunidadePilulaBotao(titulo: ComunidadeTexto.editarPerfil, icone: .lapis) {
                    editando = true
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, OTALayout.gutter)
    }

    @ViewBuilder
    private func favoritos(_ p: ComunidadePerfil) -> some View {
        if !p.favoritos.isEmpty || meu {
            VStack(alignment: .leading, spacing: 12) {
                ComunidadeSecao(titulo: ComunidadeTexto.favoritos)
                if p.favoritos.isEmpty {
                    Button {
                        editando = true
                    } label: {
                        HStack(spacing: 8) {
                            OTAIcon(.plus, size: 18)
                            Text(ComunidadeTexto.escolherFavoritos)
                                .font(.ui(15, .semibold))
                        }
                        .foregroundStyle(Color.gelo)
                        .frame(maxWidth: .infinity)
                        .frame(height: 64)
                        .background(
                            RoundedRectangle(cornerRadius: OTALayout.radius, style: .circular)
                                .strokeBorder(Color.gelo.opacity(0.22), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressTile)
                } else {
                    let largura = max(56, (metrics.width - OTALayout.gutter * 2 - 30) / 4)
                    HStack(spacing: 10) {
                        ForEach(p.favoritos) { f in
                            let filme = comunidade.item(itemId: f.itemId, chave: f.chave)
                            Button {
                                if let filme { router.openMovie(filme.id) }
                            } label: {
                                ComunidadePoster(itemId: f.itemId, chave: f.chave, titulo: f.titulo,
                                                 largura: largura, raio: 8)
                            }
                            .buttonStyle(.pressPoster)
                            .disabled(filme == nil)
                            .accessibilityLabel(f.titulo ?? filme?.name ?? "")
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.horizontal, OTALayout.gutter)
        }
    }

    // MARK: Abas

    @ViewBuilder
    private var resenhas: some View {
        if let pagina = comunidade.resenhasDaPessoa(uid) {
            if pagina.itens.isEmpty {
                ComunidadeVazioLinha(texto: ComunidadeTexto.resenhasVazio)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(pagina.itens.enumerated()), id: \.element.id) { i, r in
                        ComunidadeCartaoResenha(resenha: r)
                            .onAppear {
                                if i >= pagina.itens.count - 4 {
                                    Task { await comunidade.carregarResenhasDe(uid, mais: true) }
                                }
                            }
                        Rectangle().fill(Color.linha).frame(height: 1)
                    }
                }
                .padding(.horizontal, OTALayout.gutter)
            }
        } else {
            ComunidadeCarregando()
        }
    }

    private var listas: some View {
        VStack(alignment: .leading, spacing: 0) {
            if meu {
                ComunidadeNovaListaBotao()
                    .padding(.horizontal, OTALayout.gutter)
                    .padding(.top, 8)
            }
            listasDaPessoa
        }
    }

    @ViewBuilder
    private var listasDaPessoa: some View {
        if let ls = comunidade.listasDaPessoa(uid) {
            if ls.isEmpty {
                ComunidadeVazioLinha(texto: ComunidadeTexto.listasPessoaVazio)
            } else {
                ComunidadeGradeListas(listas: ls, mostraDono: false)
                    .padding(.top, 8)
            }
        } else {
            ComunidadeCarregando()
        }
    }
}

/// Uma linha cinza de estado vazio dentro de uma aba.
struct ComunidadeVazioLinha: View {
    let texto: String

    var body: some View {
        Text(texto)
            .font(.ui(15))
            .foregroundStyle(Color.cinza)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, OTALayout.gutter)
            .padding(.vertical, 24)
    }
}

/// Botão em pílula discreto ("Editar perfil", "Avaliar", "Editar minha resenha").
struct ComunidadePilulaBotao: View {
    let titulo: String
    var icone: ComunidadeIcone.Forma? = nil
    var destaque = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                if let icone {
                    ComunidadeIcone(forma: icone, size: 16)
                }
                Text(titulo)
                    .font(.ui(15, .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(destaque ? Color.black : Color.gelo)
            .padding(.horizontal, 16)
            .frame(height: 40)
            .background(Capsule().fill(destaque ? Color.gelo : Color.otaFill))
            .contentShape(Capsule())
        }
        .buttonStyle(.pressPill)
    }
}

// MARK: - Diário do perfil

/// Por mês ("Dezembro de 2026"); cada linha com o dia grande, pôster, título, estrelas, coração e
/// o ícone de revisto. Tocar → a resenha se houver, senão o Detalhe.
struct ComunidadePerfilDiario: View {
    let uid: String
    let perfil: ComunidadePerfil

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    private struct Mes: Identifiable {
        let chave: Int
        let titulo: String
        var sessoes: [ComunidadeSessao]
        var id: Int { chave }
    }

    private var meses: [Mes] {
        var out: [Mes] = []
        for s in perfil.diario {
            guard let d = s.data else { continue }
            let k = CasaData.chaveMes(d)
            if let i = out.indices.last, out[i].chave == k {
                out[i].sessoes.append(s)
            } else {
                out.append(Mes(chave: k, titulo: CasaData.mes(d), sessoes: [s]))
            }
        }
        return out
    }

    var body: some View {
        let lista = meses
        let ultimo = perfil.diario.last?.id
        if lista.isEmpty {
            ComunidadeVazioLinha(texto: ComunidadeTexto.diarioVazio)
        } else {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(lista) { mes in
                    Text(mes.titulo)
                        .font(.ui(19, .bold))
                        .tracking(-0.19)
                        .foregroundStyle(Color.gelo)
                        .padding(.top, 18)
                        .padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(mes.sessoes) { s in
                        linha(s)
                            .onAppear {
                                if s.id == ultimo {
                                    Task { await comunidade.carregarMaisDiario(uid) }
                                }
                            }
                        Rectangle().fill(Color.linha).frame(height: 1)
                    }
                }
                if comunidade.perfilCarregandoMais.contains(CasaPessoa.normalize(uid)) {
                    ComunidadeCarregando()
                }
            }
            .padding(.horizontal, OTALayout.gutter)
        }
    }

    private func linha(_ s: ComunidadeSessao) -> some View {
        let r = s.avaliacao.flatMap { comunidade.resenha($0.alvo) ?? $0 }
        let filme = comunidade.item(itemId: s.itemId, chave: s.chave)
        let titulo = s.titulo ?? r?.titulo ?? filme?.name ?? ""
        let dia = s.data.map { ComunidadeData.dia($0) } ?? 0
        let temResenha = r?.temConteudo == true
        return Button {
            if let r, temResenha {
                router.push(.resenha(chave: r.chave, uid: r.de.id))
            } else if let filme {
                router.openMovie(filme.id)
            }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Text("\(dia)")
                    .font(.ui(26, .heavy))
                    .monospacedDigit()
                    .foregroundStyle(Color.gelo)
                    .frame(width: 38, alignment: .center)
                ComunidadePoster(itemId: s.itemId, chave: s.chave, titulo: titulo, largura: 38, raio: 4)
                VStack(alignment: .leading, spacing: 4) {
                    Text(OTAText.nobrName(titulo))
                        .font(.ui(15, .semibold))
                        .foregroundStyle(Color.gelo)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    ComunidadeNotaLinha(estrelas: r?.estrelas, curtiu: r?.curtiu ?? false,
                                        revisto: s.revisto, tamanho: 13)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressTile)
        .disabled(!temResenha && filme == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rotulo(dia: dia, titulo: titulo, r: r, revisto: s.revisto))
        .accessibilityAddTraits(.isButton)
    }

    private func rotulo(dia: Int, titulo: String, r: ComunidadeResenha?, revisto: Bool) -> String {
        var partes = ["\(dia)", titulo]
        let nota = ComunidadeNotaLinha.rotulo(estrelas: r?.estrelas, curtiu: r?.curtiu ?? false, revisto: revisto)
        if !nota.isEmpty { partes.append(nota) }
        return partes.joined(separator: ", ")
    }
}

// MARK: - Números

/// "Filmes por mês em 2026", a distribuição de estrelas e "Horas em 2026: 96".
struct ComunidadePerfilNumeros: View {
    let stats: ComunidadeStats

    var body: some View {
        let ano = ComunidadeData.anoAtual()
        let mes = Calendar.current.component(.month, from: Date()) - 1
        VStack(alignment: .leading, spacing: 0) {
            Text(ComunidadeTexto.filmesPorMes(ano))
                .font(.ui(17, .bold))
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 16)
            ComunidadeBarrasMes(valores: stats.porMes, mesAtual: mes)
                .padding(.top, 12)
                .accessibilityElement(children: .contain)

            Text(ComunidadeTexto.estrelas)
                .font(.ui(17, .bold))
                .foregroundStyle(Color.gelo)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 30)
            ComunidadeBarrasEstrelas(valores: stats.porEstrela)
                .padding(.top, 12)
                .accessibilityElement(children: .contain)

            Text(ComunidadeTexto.horas(ano, stats.horasNoAno))
                .font(.ui(17, .bold))
                .foregroundStyle(Color.gelo)
                .padding(.top, 30)
        }
        .padding(.horizontal, OTALayout.gutter)
    }
}

// MARK: - Editar perfil

/// Bio (até 160) e até 4 favoritos escolhidos entre os filmes que vi.
struct ComunidadeEditarPerfilSheet: View {
    let perfil: ComunidadePerfil

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var session: SessionStore
    @Environment(\.dismiss) private var dismiss

    @State private var bio: String
    @State private var favoritos: [ComunidadeFilmeRef]
    @State private var busca = ""
    @State private var salvando = false
    @State private var avisoMaximo = false

    init(perfil: ComunidadePerfil) {
        self.perfil = perfil
        _bio = State(initialValue: perfil.bio ?? "")
        _favoritos = State(initialValue: Array(perfil.favoritos.prefix(4)))
    }

    /// Filmes que vi, os vistos por último primeiro, filtrados pela busca.
    private var vistos: [BaseItem] {
        let q = OTAText.norm(busca.trimmingCharacters(in: .whitespaces))
        let lista = library.movies.filter { library.isPlayed($0) }
            .sorted { ($0.lastPlayedValue ?? .distantPast) > ($1.lastPlayedValue ?? .distantPast) }
        if q.isEmpty { return lista }
        return lista.filter { OTAText.norm($0.name).contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            barra
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    PedidoCampo(rotulo: ComunidadeTexto.bio) {
                        TextField(ComunidadeTexto.bio, text: $bio,
                                  prompt: Text(ComunidadeTexto.bioExemplo).foregroundColor(Color.cinza),
                                  axis: .vertical)
                            .lineLimit(1...4)
                            .onChange(of: bio) { _, novo in
                                if novo.count > 160 { bio = String(novo.prefix(160)) }
                            }
                    }
                    escolhidos
                    VStack(alignment: .leading, spacing: 12) {
                        ComunidadeSecao(titulo: ComunidadeTexto.filmesQueVi)
                        PedidoCampo(rotulo: ComunidadeTexto.buscarFilme) {
                            TextField(ComunidadeTexto.buscarFilme, text: $busca)
                                .autocorrectionDisabled(true)
                                .textInputAutocapitalization(.never)
                        }
                        grade
                    }
                }
                .padding(.horizontal, OTALayout.gutter)
                .padding(.top, 8)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu2.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
    }

    private var barra: some View {
        HStack {
            OTALinkButton(ComunidadeTexto.cancelar) { dismiss() }
            Spacer(minLength: 8)
            Text(ComunidadeTexto.editarPerfil)
                .font(.ui(17, .bold))
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            OTALinkButton(ComunidadeTexto.salvar, weight: .bold) { salvar() }
                .disabled(salvando)
                .opacity(salvando ? 0.5 : 1)
        }
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    private var escolhidos: some View {
        VStack(alignment: .leading, spacing: 12) {
            ComunidadeSecao(titulo: ComunidadeTexto.favoritos)
            HStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { i in
                    if i < favoritos.count {
                        let f = favoritos[i]
                        ZStack(alignment: .topTrailing) {
                            ComunidadePoster(itemId: f.itemId, chave: f.chave, titulo: f.titulo, largura: 70, raio: 8)
                            Button {
                                favoritos.removeAll { $0.chave == f.chave }
                                avisoMaximo = false
                            } label: {
                                ZStack {
                                    Circle().fill(Color.black.opacity(0.7))
                                    OTAIcon(.close, size: 14, strokeWidth: 2.6)
                                        .foregroundStyle(Color.gelo)
                                }
                                .frame(width: 26, height: 26)
                                .padding(4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressIcon)
                            .accessibilityLabel(ComunidadeTexto.tirarFavorito + ": " + (f.titulo ?? ""))
                        }
                    } else {
                        RoundedRectangle(cornerRadius: 8, style: .circular)
                            .strokeBorder(Color.gelo.opacity(0.22), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                            .frame(width: 70, height: 105)
                            .accessibilityHidden(true)
                    }
                }
                Spacer(minLength: 0)
            }
            if avisoMaximo {
                Text(ComunidadeTexto.maximoFavoritos)
                    .font(.ui(13, .semibold))
                    .foregroundStyle(Color.cinza)
            }
        }
    }

    @ViewBuilder
    private var grade: some View {
        let lista = vistos
        if lista.isEmpty {
            Text(ComunidadeTexto.semVistos)
                .font(.ui(15))
                .foregroundStyle(Color.cinza)
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                ForEach(lista) { m in
                    let escolhido = favoritos.contains { $0.chave == m.movieKey }
                    Button {
                        alternar(m)
                    } label: {
                        RemoteImage(url: session.client?.primaryURL(m, maxWidth: 240))
                            .aspectRatio(2.0 / 3.0, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                            .background(Color.breu3)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .circular))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6, style: .circular)
                                    .strokeBorder(escolhido ? Color.vermelho : Color.white.opacity(0.06),
                                                  lineWidth: escolhido ? 3 : 1)
                            )
                            .overlay(alignment: .bottomTrailing) {
                                if escolhido {
                                    ZStack {
                                        Circle().fill(Color.vermelho)
                                        OTAIcon(.check, size: 14, strokeWidth: 3)
                                            .foregroundStyle(Color.gelo)
                                    }
                                    .frame(width: 22, height: 22)
                                    .padding(5)
                                }
                            }
                    }
                    .buttonStyle(.pressPoster)
                    .accessibilityLabel(m.name)
                    .accessibilityAddTraits(escolhido ? .isSelected : [])
                }
            }
        }
    }

    private func alternar(_ m: BaseItem) {
        let chave = m.movieKey
        if favoritos.contains(where: { $0.chave == chave }) {
            favoritos.removeAll { $0.chave == chave }
            avisoMaximo = false
        } else if favoritos.count < 4 {
            favoritos.append(ComunidadeFilmeRef(chave: chave, itemId: m.id, titulo: m.name))
        } else {
            avisoMaximo = true
            if UIAccessibility.isVoiceOverRunning {
                UIAccessibility.post(notification: .announcement, argument: ComunidadeTexto.maximoFavoritos)
            }
        }
    }

    private func salvar() {
        guard !salvando else { return }
        salvando = true
        let b = bio
        let f = favoritos
        Task { @MainActor in
            let ok = await comunidade.salvarPerfil(bio: b, favoritos: f)
            salvando = false
            if ok { dismiss() }
        }
    }
}

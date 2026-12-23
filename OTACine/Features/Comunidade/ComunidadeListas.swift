import SwiftUI
import UIKit

// Listas da Comunidade (spec/recursos.md §11.4): a tela da lista (cabeçalho, dono, descrição,
// filmes numerados se `numerada`, curtir, comentários; na minha, Editar e Apagar), o editor
// (Título, Descrição, "Numerada", "Adicionar filmes" pela busca na biblioteca, reordenar no
// modo Editar, remover, nota curta por filme) e a folha "Adicionar a uma lista" do Detalhe.

// MARK: - Lista

struct ComunidadeListaView: View {
    let listaId: String

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var session: SessionStore
    @Environment(\.metrics) private var metrics

    @State private var confirmarApagar = false
    @State private var apagando = false
    @State private var editando = false

    init(listaId: String) {
        self.listaId = listaId
    }

    var body: some View {
        let store = comunidade
        let id = listaId
        let lista = comunidade.listasCompletas[listaId] ?? comunidade.resumoLista(listaId)
        OTAScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let lista {
                    conteudo(lista)
                        .padding(.top, alturaDoTopo)
                        .background(alignment: .top) { arteDoTopo(lista) }
                } else {
                    Group {
                        switch comunidade.listaCarga[listaId] ?? .nada {
                        case .falhou:
                            ComunidadeErro {
                                Task { await comunidade.carregarLista(id: listaId) }
                            }
                        case .sumiu:
                            ScreensNoResults(title: ComunidadeTexto.listaSumiu, topPadding: 24,
                                             buttonTitle: ComunidadeTexto.irParaComunidade) {
                                router.showRoot(.comunidade)
                            }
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
            await store.carregarLista(id: id)
            await store.carregarComentarios(ComunidadeAlvo.lista(id))
        }
        .task {
            await comunidade.carregarLista(id: listaId)
            await comunidade.carregarComentarios(ComunidadeAlvo.lista(listaId))
            if comunidade.demoEditarLista, let l = comunidade.listasCompletas[listaId], comunidade.ehEu(l.de.id) {
                // Capturas: o editor abre sozinho.
                try? await Task.sleep(nanoseconds: 500_000_000)
                editando = true
            }
        }
        .confirmationDialog(ComunidadeTexto.apagarLista(lista?.titulo ?? ""), isPresented: $confirmarApagar,
                            titleVisibility: .visible) {
            Button(ComunidadeTexto.apagar, role: .destructive) { apagar() }
            Button(ComunidadeTexto.cancelar, role: .cancel) {}
        }
        .sheet(isPresented: $editando) {
            if let l = comunidade.listasCompletas[listaId] {
                ComunidadeListaEditorSheet(lista: l)
                    .environmentObject(comunidade)
                    .environmentObject(library)
                    .environmentObject(session)
            }
        }
    }

    // MARK: Conteúdo

    /// Onde o título começa: 30% da tela (de 170 a 290), sempre abaixo da barra do topo.
    private var alturaDoTopo: CGFloat {
        max(min(290, max(170, metrics.height * 0.3)), metrics.pageTopPadding + 40)
    }

    /// A arte do primeiro filme atrás do título.
    @ViewBuilder
    private func arteDoTopo(_ l: ComunidadeLista) -> some View {
        if let f = l.filmes.first {
            ComunidadeArteTopo(itemId: f.itemId, chave: f.chave,
                               altura: min(620, max(360, metrics.height * 0.62)))
        } else if let id = l.capas.first {
            ComunidadeArteTopo(itemId: id, chave: nil, altura: min(620, max(360, metrics.height * 0.62)))
        }
    }

    private func conteudo(_ l: ComunidadeLista) -> some View {
        let minha = comunidade.ehEu(l.de.id)
        let completa = comunidade.listasCompletas[l.id] != nil
        let nome = ComunidadeTexto.nome(l.de)
        return VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(l.titulo)
                    .font(.ui(33, .bold))
                    .tracking(-1.15)
                    .foregroundStyle(Color.gelo)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 8) {
                    Button {
                        router.push(.pessoa(uid: l.de.id))
                    } label: {
                        HStack(spacing: 8) {
                            ComunidadeAvatar(pessoa: l.de, size: 28)
                            Text(nome)
                                .font(.ui(15, .bold))
                                .foregroundStyle(Color.gelo)
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressLink)
                    .accessibilityLabel(ComunidadeTexto.listaDe(nome))
                    Text("· " + ComunidadeTexto.filmes(l.qtd))
                        .font(.ui(15))
                        .foregroundStyle(Color.cinza)
                        .lineLimit(1)
                }
                if let d = l.descricao {
                    Text(d)
                        .font(.ui(15))
                        .foregroundStyle(Color.gelo82)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 14) {
                    if !minha {
                        ComunidadeCurtirBotao(alvo: l.alvo, euCurti: l.euCurti, total: l.curtidas, tamanho: 20,
                                              porExtenso: true)
                    } else {
                        ComunidadeCurtidasFixas(alvo: l.alvo, euCurti: l.euCurti, total: l.curtidas)
                    }
                    Spacer(minLength: 0)
                    if minha {
                        ComunidadePilulaBotao(titulo: ComunidadeTexto.editar, icone: .lapis) {
                            editando = true
                        }
                        .disabled(!completa)
                        ComunidadePilulaBotao(titulo: ComunidadeTexto.apagar, icone: .lixeira) {
                            confirmarApagar = true
                        }
                        .disabled(apagando)
                    }
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, OTALayout.gutter)

            if !completa {
                ComunidadeCarregando()
            } else if l.filmes.isEmpty {
                ComunidadeVazioLinha(texto: ComunidadeTexto.listaSemFilmes)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(l.filmes.enumerated()), id: \.element.id) { i, f in
                        ComunidadeListaFilmeLinha(filme: f, numero: l.numerada ? i + 1 : nil)
                    }
                }
                .padding(.horizontal, OTALayout.gutter)
                .padding(.top, 18)
            }

            ComunidadeComentariosBloco(alvo: l.alvo, donoId: l.de.id)
                .padding(.top, 22)
        }
    }

    private func apagar() {
        guard !apagando else { return }
        apagando = true
        let id = listaId
        Task { @MainActor in
            let ok = await comunidade.apagarLista(id: id)
            apagando = false
            if ok { router.back() }
        }
    }
}

/// Um filme da lista: número (se numerada), pôster, título, ano e a nota curta. Tocar → Detalhe.
struct ComunidadeListaFilmeLinha: View {
    let filme: ComunidadeListaFilme
    let numero: Int?

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    var body: some View {
        let item = comunidade.item(itemId: filme.itemId, chave: filme.chave)
        let titulo = item?.name ?? filme.titulo ?? ""
        Button {
            if let item { router.openItem(item) }
        } label: {
            HStack(alignment: .center, spacing: 12) {
                if let numero {
                    Text("\(numero)")
                        .font(.ui(13, .bold))
                        .monospacedDigit()
                        .foregroundStyle(Color.vermelho)
                        .frame(minWidth: 24, alignment: .center)
                }
                ComunidadePoster(itemId: filme.itemId, chave: filme.chave, titulo: titulo, largura: 52, raio: 7)
                VStack(alignment: .leading, spacing: 3) {
                    tituloEAno(titulo, item?.productionYear)
                        .font(.ui(16, .bold))
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                    if let nota = filme.nota {
                        Text(nota)
                            .font(.ui(14))
                            .italic()
                            .foregroundStyle(Color.gelo82)
                            .fixedSize(horizontal: false, vertical: true)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressTile)
        .disabled(item == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rotulo(titulo: titulo, ano: item?.productionYear))
        .accessibilityAddTraits(item == nil ? [] : .isButton)
    }

    /// O título e, na mesma linha, o ano em cinza.
    private func tituloEAno(_ titulo: String, _ ano: Int?) -> Text {
        let t = Text(OTAText.nobrName(titulo)).foregroundColor(Color.gelo)
        guard let ano, ano > 0 else { return t }
        return t + Text(" " + String(ano)).fontWeight(.medium).foregroundColor(Color.cinza)
    }

    private func rotulo(titulo: String, ano: Int?) -> String {
        var partes: [String] = []
        if let numero { partes.append("\(numero)") }
        partes.append(titulo)
        if let ano, ano > 0 { partes.append(String(ano)) }
        if let nota = filme.nota { partes.append(nota) }
        return partes.joined(separator: ", ")
    }
}

// MARK: - Editor

/// Título (1–80), Descrição (até 500), "Numerada", "Adicionar filmes" (busca na biblioteca),
/// reordenar e remover no modo Editar, nota curta por filme (até 140). Salvar / Cancelar.
struct ComunidadeListaEditorSheet: View {
    let lista: ComunidadeLista?
    let onSalvou: ((ComunidadeLista) -> Void)?

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var titulo: String
    @State private var descricao: String
    @State private var numerada: Bool
    @State private var filmes: [ComunidadeListaFilme]
    @State private var busca = ""
    @State private var buscando: Bool
    @State private var salvando = false
    @State private var editMode: EditMode = .inactive

    init(lista: ComunidadeLista?, filmeInicial: ComunidadeListaFilme? = nil,
         onSalvou: ((ComunidadeLista) -> Void)? = nil) {
        self.lista = lista
        self.onSalvou = onSalvou
        _titulo = State(initialValue: lista?.titulo ?? "")
        _descricao = State(initialValue: lista?.descricao ?? "")
        _numerada = State(initialValue: lista?.numerada ?? false)
        var iniciais = lista?.filmes ?? []
        if let f = filmeInicial, !iniciais.contains(where: { $0.chave == f.chave }) { iniciais.append(f) }
        _filmes = State(initialValue: iniciais)
        _buscando = State(initialValue: lista == nil && filmeInicial == nil)
    }

    private var tituloLimpo: String { titulo.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Filmes da biblioteca pela busca (os que já estão na lista ficam de fora).
    private var resultados: [BaseItem] {
        let q = OTAText.norm(busca.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty else { return [] }
        let ja = Set(filmes.map { $0.chave })
        return Array(library.movies.filter { !ja.contains($0.movieKey) && OTAText.norm($0.name).contains(q) }.prefix(30))
    }

    var body: some View {
        VStack(spacing: 0) {
            barra
            List {
                Section {
                    campo(ComunidadeTexto.tituloCampo) {
                        TextField(ComunidadeTexto.tituloCampo, text: $titulo)
                            .onChange(of: titulo) { _, novo in
                                if novo.count > 80 { titulo = String(novo.prefix(80)) }
                            }
                    }
                    campo(ComunidadeTexto.descricaoCampo) {
                        TextField(ComunidadeTexto.descricaoCampo, text: $descricao, axis: .vertical)
                            .lineLimit(2...6)
                            .onChange(of: descricao) { _, novo in
                                if novo.count > 500 { descricao = String(novo.prefix(500)) }
                            }
                    }
                    Toggle(isOn: $numerada) {
                        Text(ComunidadeTexto.numerada)
                            .font(.ui(16, .semibold))
                            .foregroundStyle(Color.gelo)
                    }
                    .tint(Color.vermelho)
                    .listRowBackground(Color.breu2)
                    .listRowSeparatorTint(Color.linha)
                }

                Section {
                    Button {
                        buscando.toggle()
                    } label: {
                        HStack(spacing: 8) {
                            OTAIcon(.plus, size: 18)
                            Text(ComunidadeTexto.adicionarFilmes)
                                .font(.ui(16, .semibold))
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(Color.gelo)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressLink)
                    .listRowBackground(Color.breu2)
                    .accessibilityAddTraits(buscando ? .isSelected : [])
                    if buscando {
                        TextField(ComunidadeTexto.buscarNaBiblioteca, text: $busca)
                            .font(.ui(16))
                            .foregroundStyle(Color.gelo)
                            .tint(Color.vermelho)
                            .autocorrectionDisabled(true)
                            .textInputAutocapitalization(.never)
                            .padding(.horizontal, 12)
                            .frame(height: 42)
                            .background(RoundedRectangle(cornerRadius: 10, style: .circular).fill(Color.otaFill))
                            .listRowBackground(Color.breu2)
                        let lista = resultados
                        if !busca.trimmingCharacters(in: .whitespaces).isEmpty && lista.isEmpty {
                            Text(ComunidadeTexto.nenhumFilmeAchado)
                                .font(.ui(15))
                                .foregroundStyle(Color.cinza)
                                .listRowBackground(Color.breu2)
                        }
                        ForEach(lista) { m in
                            Button {
                                filmes.append(ComunidadeListaFilme(chave: m.movieKey, itemId: m.id, titulo: m.name))
                            } label: {
                                HStack(spacing: 12) {
                                    ComunidadePoster(itemId: m.id, chave: m.movieKey, titulo: m.name, largura: 32, raio: 4)
                                    Text(m.posterAccessibilityLabel)
                                        .font(.ui(15, .semibold))
                                        .foregroundStyle(Color.gelo)
                                        .lineLimit(2)
                                    Spacer(minLength: 0)
                                    OTAIcon(.plus, size: 18)
                                        .foregroundStyle(Color.cinza)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.pressTile)
                            .listRowBackground(Color.breu2)
                            .accessibilityLabel(ComunidadeTexto.adicionarFilmes + ": " + m.name)
                        }
                    }
                }

                Section {
                    ForEach($filmes) { $f in
                        linhaFilme($f)
                            .listRowBackground(Color.breu2)
                            .listRowSeparatorTint(Color.linha)
                    }
                    .onMove { de, para in filmes.move(fromOffsets: de, toOffset: para) }
                    .onDelete { filmes.remove(atOffsets: $0) }
                } header: {
                    HStack {
                        Text(ComunidadeTexto.filmes(filmes.count))
                            .font(.ui(13, .bold))
                            .foregroundStyle(Color.cinza)
                        Spacer(minLength: 0)
                        if !filmes.isEmpty {
                            Button {
                                editMode = editMode.isEditing ? .inactive : .active
                            } label: {
                                Text(editMode.isEditing ? ComunidadeTexto.pronto : ComunidadeTexto.editar)
                                    .font(.ui(14, .bold))
                                    .foregroundStyle(Color.gelo)
                                    .otaLinkHitArea()
                            }
                            .buttonStyle(.pressLink)
                        }
                    }
                    .textCase(nil)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .environment(\.editMode, $editMode)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu)
        .presentationCornerRadius(24)
    }

    private var barra: some View {
        HStack {
            OTALinkButton(ComunidadeTexto.cancelar) { dismiss() }
            Spacer(minLength: 8)
            Text(lista == nil ? ComunidadeTexto.novaLista : ComunidadeTexto.editarLista)
                .font(.ui(17, .bold))
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            OTALinkButton(ComunidadeTexto.salvar, weight: .bold) { salvar() }
                .disabled(salvando || tituloLimpo.isEmpty)
                .opacity(salvando || tituloLimpo.isEmpty ? 0.45 : 1)
        }
        .padding(.horizontal, OTALayout.gutter)
        .padding(.top, 18)
        .padding(.bottom, 6)
    }

    private func campo<C: View>(_ rotulo: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(rotulo)
                .font(.ui(13, .semibold))
                .foregroundStyle(Color.cinza)
                .accessibilityHidden(true)
            content()
                .font(.ui(16, .semibold))
                .foregroundStyle(Color.gelo)
                .tint(Color.vermelho)
        }
        .padding(.vertical, 4)
        .listRowBackground(Color.breu2)
        .listRowSeparatorTint(Color.linha)
    }

    private func linhaFilme(_ f: Binding<ComunidadeListaFilme>) -> some View {
        let atual = f.wrappedValue
        let nota = Binding<String>(
            get: { f.wrappedValue.nota ?? "" },
            set: { novo in
                let curto = String(novo.prefix(140))
                f.wrappedValue.nota = curto.isEmpty ? nil : curto
            }
        )
        return HStack(alignment: .top, spacing: 12) {
            ComunidadePoster(itemId: atual.itemId, chave: atual.chave, titulo: atual.titulo, largura: 38, raio: 4)
            VStack(alignment: .leading, spacing: 6) {
                Text(OTAText.nobrName(atual.titulo ?? ""))
                    .font(.ui(15, .semibold))
                    .foregroundStyle(Color.gelo)
                    .lineLimit(2)
                TextField(ComunidadeTexto.notaCurta, text: nota,
                          prompt: Text(ComunidadeTexto.notaCurta).foregroundColor(Color.gelo.opacity(0.4)))
                    .font(.ui(14))
                    .foregroundStyle(Color.gelo82)
                    .tint(Color.vermelho)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text(ComunidadeTexto.remover)) {
            filmes.removeAll { $0.chave == atual.chave }
        }
    }

    private func salvar() {
        let t = tituloLimpo
        guard !salvando, !t.isEmpty else { return }
        salvando = true
        let d = descricao.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = numerada
        let fs = filmes
        let existente = lista
        Task { @MainActor in
            let salva: ComunidadeLista?
            if let existente {
                salva = await comunidade.editarLista(id: existente.id, titulo: t, descricao: d.isEmpty ? nil : d,
                                                     numerada: n, filmes: fs)
            } else {
                salva = await comunidade.criarLista(titulo: t, descricao: d.isEmpty ? nil : d, numerada: n, filmes: fs)
            }
            salvando = false
            guard let salva else { return }
            if let onSalvou {
                onSalvou(salva)
            } else {
                dismiss()
            }
        }
    }
}

// MARK: - Adicionar a uma lista

/// As minhas listas (marca as que já têm o filme) e "Nova lista" (com o filme já dentro).
struct ComunidadeAdicionarListaSheet: View {
    let filme: ComunidadeListaFilme

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var session: SessionStore
    @Environment(\.dismiss) private var dismiss

    @State private var criando = false
    @State private var ocupado: String?

    init(filme: ComunidadeListaFilme) {
        self.filme = filme
    }

    private func tem(_ l: ComunidadeLista) -> Bool {
        if comunidade.listasCompletas[l.id]?.contem(filme.chave) == true { return true }
        return comunidade.filme(filme.chave)?.listas.contains { $0.id == l.id } ?? false
    }

    var body: some View {
        let minhas = comunidade.meuId.flatMap { comunidade.listasDaPessoa($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(ComunidadeTexto.adicionarALista)
                    .font(.ui(26, .heavy))
                    .tracking(-0.4)
                    .foregroundStyle(Color.gelo)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 28)
                if let t = filme.titulo {
                    Text(t)
                        .font(.ui(15, .semibold))
                        .foregroundStyle(Color.cinza)
                        .lineLimit(1)
                        .padding(.top, 4)
                }

                Button {
                    criando = true
                } label: {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .circular)
                                .strokeBorder(Color.gelo.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                            OTAIcon(.plus, size: 18)
                        }
                        .frame(width: 40, height: 60)
                        Text(ComunidadeTexto.novaLista)
                            .font(.ui(16, .bold))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(Color.gelo)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressTile)
                .padding(.top, 18)

                ComunidadeSecao(titulo: ComunidadeTexto.suasListas)
                    .padding(.top, 14)
                    .padding(.bottom, 4)

                if let minhas {
                    if minhas.isEmpty {
                        Text(ComunidadeTexto.semListasSuas)
                            .font(.ui(15))
                            .foregroundStyle(Color.cinza)
                            .padding(.vertical, 12)
                    } else {
                        ForEach(minhas) { l in
                            linha(l)
                            Rectangle().fill(Color.linha).frame(height: 1)
                        }
                    }
                } else {
                    ComunidadeCarregando()
                }
            }
            .padding(.horizontal, OTALayout.gutter)
            .padding(.bottom, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu2.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
        .task {
            if let meu = comunidade.meuId { await comunidade.carregarListasDe(meu) }
        }
        .sheet(isPresented: $criando) {
            ComunidadeListaEditorSheet(lista: nil, filmeInicial: filme) { _ in
                criando = false
                let chave = filme.chave
                Task { @MainActor in
                    await comunidade.carregarFilme(chave)
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    dismiss()
                }
            }
            .environmentObject(comunidade)
            .environmentObject(library)
            .environmentObject(session)
        }
    }

    private func linha(_ l: ComunidadeLista) -> some View {
        let ja = tem(l)
        return Button {
            adicionar(l)
        } label: {
            HStack(spacing: 12) {
                ComunidadeLeque(capas: l.capas, largura: 40, passo: 10)
                VStack(alignment: .leading, spacing: 3) {
                    Text(l.titulo)
                        .font(.ui(16, .semibold))
                        .foregroundStyle(Color.gelo)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(ja ? ComunidadeTexto.jaEstaNaLista : ComunidadeTexto.filmes(l.qtd))
                        .font(.ui(13))
                        .foregroundStyle(Color.cinza)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if ocupado == l.id {
                    ProgressView().tint(Color.cinza)
                } else if ja {
                    ZStack {
                        Circle().fill(Color.vermelho)
                        OTAIcon(.check, size: 14, strokeWidth: 3)
                            .foregroundStyle(Color.gelo)
                    }
                    .frame(width: 24, height: 24)
                }
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressTile)
        .disabled(ja || ocupado != nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(l.titulo + ", " + (ja ? ComunidadeTexto.jaEstaNaLista : ComunidadeTexto.filmes(l.qtd)))
        .accessibilityAddTraits(ja ? [.isButton, .isSelected] : .isButton)
    }

    private func adicionar(_ l: ComunidadeLista) {
        guard ocupado == nil, !tem(l) else { return }
        ocupado = l.id
        let f = filme
        Task { @MainActor in
            let ok = await comunidade.adicionar(f, aLista: l.id)
            ocupado = nil
            guard ok else { return }
            await comunidade.carregarFilme(f.chave)
            dismiss()
        }
    }
}

// MARK: - Nova lista

/// Pílula "Nova lista" (aba "Listas" da Comunidade e "Listas" do meu perfil): abre o editor e,
/// depois de salvar, a lista nova.
struct ComunidadeNovaListaBotao: View {
    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var router: Router

    @State private var criando = false

    init() {}

    var body: some View {
        Button {
            criando = true
        } label: {
            HStack(spacing: 7) {
                OTAIcon(.plus, size: 16)
                Text(ComunidadeTexto.novaLista)
                    .font(.ui(14, .bold))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.black)
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .background(Capsule().fill(Color.gelo))
            .contentShape(Capsule())
        }
        .buttonStyle(.pressPill)
        .accessibilityLabel(ComunidadeTexto.novaLista)
        .sheet(isPresented: $criando) {
            ComunidadeListaEditorSheet(lista: nil) { nova in
                criando = false
                let id = nova.id
                Task { @MainActor in
                    // Deixa a folha descer antes de empilhar a lista.
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    router.push(.lista(id: id))
                }
            }
            .environmentObject(comunidade)
            .environmentObject(library)
            .environmentObject(session)
        }
    }
}

import SwiftUI
import UIKit

// Resenha (spec/recursos.md §11.4): pôster, título e ano, autor e data ("Vi em 5 dez"), estrelas,
// coração, "reviu", o texto completo (com o cuidado de spoiler), curtidas e comentários com o
// campo "Escreva um comentário…". Na minha: Editar e Apagar. Também a folha "Escrever resenha"
// e a lista de todas as resenhas de um filme ("Ver todas").

struct ComunidadeResenhaView: View {
    let chave: String
    let uid: String

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics

    @State private var confirmarApagar = false
    @State private var apagando = false

    init(chave: String, uid: String) {
        self.chave = chave
        self.uid = uid
    }

    private var alvo: String { ComunidadeAlvo.resenha(chave: chave, uid: uid) }

    var body: some View {
        let store = comunidade
        let c = chave
        let u = uid
        let r = comunidade.resenha(alvo)
        OTAScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let r {
                    conteudo(r)
                        .padding(.top, metrics.pageTopPadding - 8)
                } else {
                    Group {
                        switch comunidade.cargaResenha(alvo) {
                        case .falhou:
                            ComunidadeErro {
                                Task { await comunidade.carregarResenha(chave: chave, uid: uid) }
                            }
                        case .sumiu:
                            ScreensNoResults(title: ComunidadeTexto.resenhaSumiu, topPadding: 24)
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
            await store.carregarResenha(chave: c, uid: u)
        }
        .task {
            await comunidade.carregarResenha(chave: chave, uid: uid)
        }
        .confirmationDialog(ComunidadeTexto.apagarResenha(r?.titulo ?? ""), isPresented: $confirmarApagar,
                            titleVisibility: .visible) {
            Button(ComunidadeTexto.apagar, role: .destructive) { apagar() }
            Button(ComunidadeTexto.cancelar, role: .cancel) {}
        }
    }

    // MARK: Conteúdo

    private func conteudo(_ r: ComunidadeResenha) -> some View {
        let filme = comunidade.item(itemId: r.itemId, chave: r.chave)
        let titulo = r.titulo ?? filme?.name ?? ""
        let nome = ComunidadeTexto.nome(r.de)
        let minha = comunidade.ehEu(r.de.id)
        let c = comunidade.curtida(r.alvo, euCurti: r.euCurti, total: r.curtidas)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                Button {
                    if let filme { router.openMovie(filme.id) }
                } label: {
                    ComunidadePoster(itemId: r.itemId, chave: r.chave, titulo: titulo, largura: 104, raio: 8)
                }
                .buttonStyle(.pressPoster)
                .disabled(filme == nil)
                .accessibilityLabel(ComunidadeTexto.verFilme + ": " + titulo)

                VStack(alignment: .leading, spacing: 8) {
                    (Text(OTAText.nobrName(titulo)).foregroundColor(Color.gelo)
                        + Text(filme?.productionYear.map { "  \($0)" } ?? "").font(.ui(17, .medium)).foregroundColor(Color.cinza))
                        .font(.ui(22, .heavy))
                        .tracking(-0.3)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Button {
                        router.push(.pessoa(uid: r.de.id))
                    } label: {
                        HStack(spacing: 8) {
                            ComunidadeAvatar(pessoa: r.de, size: 26)
                            Text(ComunidadeTexto.autorEm(nome, r.dataVisto))
                                .font(.ui(15, .semibold))
                                .foregroundStyle(Color.gelo82)
                                .lineLimit(1)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressLink)
                    ComunidadeNotaLinha(estrelas: r.estrelas, curtiu: r.curtiu, revisto: r.revisto, tamanho: 17)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, OTALayout.gutter)

            ComunidadeTextoResenha(resenha: r, linhas: nil, tamanho: 17)
                .padding(.horizontal, OTALayout.gutter)
                .padding(.top, 20)

            HStack(spacing: 14) {
                if !minha {
                    ComunidadeCurtirBotao(alvo: r.alvo, euCurti: r.euCurti, total: r.curtidas, tamanho: 20)
                }
                Text(ComunidadeTexto.curtidas(c.total))
                    .font(.ui(14, .semibold))
                    .foregroundStyle(Color.cinza)
                    .accessibilityHidden(!minha)
                Spacer(minLength: 0)
                if minha {
                    ComunidadePilulaBotao(titulo: ComunidadeTexto.editar, icone: .lapis) {
                        comunidade.abrirEscrita(chave: r.chave, itemId: r.itemId, titulo: r.titulo)
                    }
                    ComunidadePilulaBotao(titulo: ComunidadeTexto.apagar, icone: .lixeira) {
                        confirmarApagar = true
                    }
                    .disabled(apagando)
                }
            }
            .padding(.horizontal, OTALayout.gutter)
            .padding(.top, 18)

            Rectangle().fill(Color.linha).frame(height: 1)
                .padding(.horizontal, OTALayout.gutter)
                .padding(.top, 18)

            ComunidadeComentariosBloco(alvo: r.alvo, donoId: r.de.id)
                .padding(.top, 18)
        }
    }

    private func apagar() {
        guard !apagando else { return }
        apagando = true
        let c = chave
        Task { @MainActor in
            let ok = await comunidade.apagarResenha(c)
            apagando = false
            if ok { router.back() }
        }
    }
}

// MARK: - Comentários

/// Comentários de uma resenha ou lista (autor, tempo, texto; apagar os meus ou, numa coisa
/// minha, qualquer um) e o campo "Escreva um comentário…" com Enviar.
struct ComunidadeComentariosBloco: View {
    let alvo: String
    let donoId: String?

    @EnvironmentObject private var comunidade: ComunidadeStore
    @EnvironmentObject private var router: Router

    @State private var texto = ""
    @State private var enviando = false
    @FocusState private var foco: Bool

    init(alvo: String, donoId: String?) {
        self.alvo = alvo
        self.donoId = donoId
    }

    var body: some View {
        let lista = comunidade.comentarios[alvo] ?? []
        VStack(alignment: .leading, spacing: 0) {
            ComunidadeSecao(titulo: ComunidadeTexto.comentarios(lista.count))
                .padding(.bottom, 6)
            if lista.isEmpty {
                Text(ComunidadeTexto.semComentarios)
                    .font(.ui(15))
                    .foregroundStyle(Color.cinza)
                    .padding(.vertical, 10)
            } else {
                ForEach(lista) { c in
                    linha(c)
                }
            }
            composer
                .padding(.top, 14)
        }
        .padding(.horizontal, OTALayout.gutter)
    }

    private func linha(_ c: ComunidadeComentario) -> some View {
        let nome = ComunidadeTexto.nome(c.de)
        let quando = ComunidadeData.relativo(c.data)
        let pode = comunidade.podeApagar(c, donoDoAlvo: donoId)
        return HStack(alignment: .top, spacing: 10) {
            Button {
                router.push(.pessoa(uid: c.de.id))
            } label: {
                ComunidadeAvatar(pessoa: c.de, size: 32)
            }
            .buttonStyle(.pressRound)
            .accessibilityLabel(nome)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(nome)
                        .font(.ui(14, .bold))
                        .foregroundStyle(Color.gelo)
                    Text(quando)
                        .font(.ui(13))
                        .foregroundStyle(Color.cinza)
                    Spacer(minLength: 0)
                    if pode {
                        Button {
                            Task { await comunidade.apagarComentario(c) }
                        } label: {
                            Text(ComunidadeTexto.apagar)
                                .font(.ui(13, .semibold))
                                .foregroundStyle(Color.cinza)
                                .otaLinkHitArea()
                        }
                        .buttonStyle(.pressLink)
                        .accessibilityLabel(ComunidadeTexto.apagar + ": " + nome + ", " + c.texto)
                    }
                }
                Text(c.texto)
                    .font(.ui(15))
                    .foregroundStyle(Color.gelo82)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(nome + ", " + quando + ": " + c.texto)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 10)
    }

    private var composer: some View {
        let vazio = texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(alignment: .bottom, spacing: 10) {
            TextField("", text: $texto,
                      prompt: Text(ComunidadeTexto.escrevaComentario).foregroundColor(Color.gelo.opacity(0.4)),
                      axis: .vertical)
                .lineLimit(1...6)
                .font(.ui(16))
                .foregroundStyle(Color.gelo)
                .tint(Color.vermelho)
                .focused($foco)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 14, style: .circular).fill(Color.otaFill))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .circular).strokeBorder(Color.linha, lineWidth: 1))
                .accessibilityLabel(ComunidadeTexto.escrevaComentario)
                .onChange(of: texto) { _, novo in
                    if novo.count > 1000 { texto = String(novo.prefix(1000)) }
                }
            Button {
                enviar()
            } label: {
                Text(ComunidadeTexto.enviar)
                    .font(.ui(15, .bold))
                    .foregroundStyle(Color.gelo)
                    .padding(.horizontal, 16)
                    .frame(height: 46)
                    .background(Capsule().fill(Color.vermelho))
                    .contentShape(Capsule())
            }
            .buttonStyle(.pressPill)
            .disabled(vazio || enviando)
            .opacity(vazio || enviando ? 0.45 : 1)
        }
    }

    private func enviar() {
        let t = texto
        guard !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !enviando else { return }
        enviando = true
        let a = alvo
        Task { @MainActor in
            let ok = await comunidade.comentar(a, texto: t)
            enviando = false
            if ok {
                texto = ""
                foco = false
            }
        }
    }
}

// MARK: - Escrever resenha

/// Folha: título do filme, 5 estrelas (tocar de novo na mesma tira), "Gostei", "Vi em" (padrão
/// hoje), "Já tinha visto antes", "O que você achou?", "Tem spoiler", Salvar / Cancelar.
struct ComunidadeEscreverSheet: View {
    let escrita: ComunidadeStore.Escrita

    @EnvironmentObject private var comunidade: ComunidadeStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var estrelas: Int?
    @State private var curtiu = false
    @State private var vistoEm = Date()
    @State private var revisto = false
    @State private var texto = ""
    @State private var spoiler = false
    @State private var salvando = false
    /// A pessoa já mexeu (a própria avaliação que chega depois não apaga o que ela fez).
    @State private var mexeu = false
    @State private var preenchido = false
    /// `vistoEm` da própria avaliação (mesmo dia = a hora que já estava, como no site).
    @State private var vistoOriginal: Date?

    init(escrita: ComunidadeStore.Escrita) {
        self.escrita = escrita
    }

    /// Como no site: dá para salvar com estrelas, "Gostei", texto ou a frase do "E aí?".
    private var podeSalvar: Bool {
        estrelas != nil || curtiu
            || !texto.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || comunidade.minha(escrita.chave)?.frase != nil
    }

    var body: some View {
        let editando = comunidade.minha(escrita.chave)?.temConteudo == true
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(editando ? ComunidadeTexto.editarMinha : ComunidadeTexto.escreverResenha)
                    .font(.ui(13, .bold))
                    .foregroundStyle(Color.cinza)
                    .padding(.top, 28)
                (Text(OTAText.nobrName(escrita.titulo)).foregroundColor(Color.gelo)
                    + Text(escrita.ano.map { "  \($0)" } ?? "").font(.ui(17, .medium)).foregroundColor(Color.cinza))
                    .font(.ui(26, .heavy))
                    .tracking(-0.4)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 4)

                HStack(spacing: 2) {
                    ForEach(1...5, id: \.self) { n in
                        Button {
                            mexeu = true
                            estrelas = estrelas == n ? nil : n
                        } label: {
                            Text("★")
                                .font(.system(size: 36))
                                .foregroundStyle((estrelas ?? 0) >= n ? Color.gelo : Color.gelo.opacity(0.22))
                                .frame(width: 50, height: 54)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.pressRound)
                        .accessibilityLabel(CasaTexto.estrelasRotulo(n))
                        .accessibilityHint(estrelas == n ? ComunidadeTexto.tirarEstrelas : "")
                        .accessibilityAddTraits(estrelas == n ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                    Button {
                        mexeu = true
                        curtiu.toggle()
                    } label: {
                        VStack(spacing: 3) {
                            ComunidadeIcone(forma: .coracao, size: 28, cheio: curtiu)
                                .foregroundStyle(curtiu ? Color.vermelho : Color.gelo.opacity(0.5))
                            Text(ComunidadeTexto.gostei)
                                .font(.ui(12, .semibold))
                                .foregroundStyle(curtiu ? Color.gelo : Color.cinza)
                        }
                        .frame(width: 60, height: 58)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressRound)
                    .accessibilityLabel(ComunidadeTexto.gostei)
                    .accessibilityAddTraits(curtiu ? .isSelected : [])
                }
                .padding(.top, 14)
                .animation(reduceMotion ? nil : .otaSpring(0.3), value: estrelas)
                .animation(reduceMotion ? nil : .otaSpring(0.3), value: curtiu)

                VStack(spacing: 0) {
                    DatePicker(selection: $vistoEm, in: ...Date(), displayedComponents: .date) {
                        Text(ComunidadeTexto.viEm)
                            .font(.ui(16, .semibold))
                            .foregroundStyle(Color.gelo)
                    }
                    .tint(Color.vermelho)
                    .padding(.vertical, 8)
                    .onChange(of: vistoEm) { _, _ in mexeu = true }
                    Rectangle().fill(Color.linha).frame(height: 1)
                    Toggle(isOn: $revisto) {
                        Text(ComunidadeTexto.jaTinhaVisto)
                            .font(.ui(16, .semibold))
                            .foregroundStyle(Color.gelo)
                    }
                    .tint(Color.vermelho)
                    .padding(.vertical, 12)
                    .onChange(of: revisto) { _, _ in mexeu = true }
                }
                .padding(.top, 14)

                TextField("", text: $texto,
                          prompt: Text(ComunidadeTexto.oQueAchou).foregroundColor(Color.gelo.opacity(0.4)),
                          axis: .vertical)
                    .lineLimit(5...14)
                    .font(.ui(16))
                    .foregroundStyle(Color.gelo)
                    .tint(Color.vermelho)
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 12, style: .circular).fill(Color(rgba: 14, 11, 12, 0.55)))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .circular)
                        .strokeBorder(Color.gelo.opacity(0.16), lineWidth: 1.5))
                    .accessibilityLabel(ComunidadeTexto.oQueAchou)
                    .padding(.top, 12)
                    .onChange(of: texto) { _, novo in
                        mexeu = true
                        if novo.count > 4000 { texto = String(novo.prefix(4000)) }
                    }

                Toggle(isOn: $spoiler) {
                    Text(ComunidadeTexto.temSpoiler)
                        .font(.ui(16, .semibold))
                        .foregroundStyle(Color.gelo)
                }
                .tint(Color.vermelho)
                .padding(.vertical, 12)
                .padding(.top, 6)
                .onChange(of: spoiler) { _, _ in mexeu = true }

                HStack(spacing: 22) {
                    Spacer(minLength: 0)
                    OTALinkButton(ComunidadeTexto.cancelar) { dismiss() }
                    OTAButton(ComunidadeTexto.salvar, kind: .white) { salvar() }
                        .disabled(salvando || !podeSalvar)
                        .opacity(salvando || !podeSalvar ? 0.6 : 1)
                }
                .padding(.top, 14)
            }
            .padding(.horizontal, OTALayout.gutter)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu2.ignoresSafeArea())
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
        .task {
            if let m = comunidade.minha(escrita.chave) {
                preencher(m)
            } else {
                await comunidade.carregarMinha(escrita.chave)
                if !mexeu, let m = comunidade.minha(escrita.chave) { preencher(m) }
            }
        }
    }

    /// A própria avaliação na folha. Como no site, o campo traz só o `texto` (a frase do "E aí?"
    /// continua guardada e aparece enquanto não houver texto).
    private func preencher(_ m: ComunidadeMinha) {
        guard !preenchido else { return }
        preenchido = true
        estrelas = m.estrelas
        curtiu = m.curtiu
        revisto = m.revisto
        spoiler = m.spoiler
        texto = m.texto ?? ""
        if let d = CasaLocal.date(m.vistoEm), d <= Date() {
            vistoEm = d
            vistoOriginal = d
        }
        // As mudanças acima não contam como "mexeu".
        Task { @MainActor in mexeu = false }
    }

    private func salvar() {
        guard !salvando, podeSalvar else { return }
        let t = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        salvando = true
        let e = escrita
        let n = estrelas
        let c = curtiu
        let s = spoiler
        // Como no site: o mesmo dia de antes fica com a hora que já estava; hoje = agora;
        // outro dia = meio-dia (não pula de dia no fuso).
        let cal = Calendar.current
        let v: Date
        if let o = vistoOriginal, cal.isDate(vistoEm, inSameDayAs: o) {
            v = o
        } else if cal.isDateInToday(vistoEm) {
            v = Date()
        } else {
            v = cal.date(bySettingHour: 12, minute: 0, second: 0, of: vistoEm) ?? vistoEm
        }
        let r = revisto
        Task { @MainActor in
            let ok = await comunidade.salvarResenha(e, estrelas: n, curtiu: c, texto: t, spoiler: s, vistoEm: v, revisto: r)
            salvando = false
            if ok { dismiss() }
        }
    }
}

// MARK: - Todas as resenhas de um filme ("Ver todas")

struct ComunidadeResenhasFilmeView: View {
    let chave: String

    @EnvironmentObject private var comunidade: ComunidadeStore
    @Environment(\.metrics) private var metrics

    init(chave: String) {
        self.chave = chave
    }

    var body: some View {
        let store = comunidade
        let c = chave
        let f = comunidade.filme(chave)
        let titulo = f?.avaliacoes.first?.titulo ?? comunidade.item(itemId: nil, chave: chave)?.name
        OTAScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ScreensPageHeader(title: ComunidadeTexto.resenhas, subtitle: titulo)
                    .padding(.top, metrics.pageTopPadding)
                if let f {
                    if f.avaliacoes.isEmpty {
                        ComunidadeVazioLinha(texto: ComunidadeTexto.ninguem)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(f.avaliacoes) { r in
                                ComunidadeCartaoResenha(resenha: r)
                                Rectangle().fill(Color.linha).frame(height: 1)
                            }
                        }
                        .padding(.horizontal, OTALayout.gutter)
                    }
                } else {
                    ComunidadeCarregando()
                }
                Color.clear.frame(height: metrics.contentBottomPadding + 24)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .otaPageFadeIn()
        }
        .refreshable {
            await store.carregarFilme(c)
        }
        .task {
            await comunidade.carregarFilme(chave)
        }
    }
}

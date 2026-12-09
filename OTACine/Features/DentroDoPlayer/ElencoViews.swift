import SwiftUI

// "Onde já vi esse ator?" (spec/recursos.md §7.1): com o filme pausado, o botão "Elenco"
// abre esta folha com os até 8 primeiros atores e a ligação com o acervo
// ("Você viu em …" primeiro; senão "Também em … · você ainda não viu").

enum ElencoTexto {
    static let titulo = "Elenco"
    static let fechar = "Fechar o elenco"
    static let voceViuEm = "Você viu em "
    static let tambemEm = "Também em "
    static let aindaNaoViu = " · você ainda não viu"
}

struct ElencoLigacao: Equatable {
    enum Tipo: Equatable {
        case viu
        case tambem
    }

    let tipo: Tipo
    let filme: BaseItem
}

struct ElencoAtor: Identifiable, Equatable {
    /// Posição na lista (a mesma pessoa pode vir duas vezes em People).
    let id: Int
    let pessoa: Person
    let ligacao: ElencoLigacao?
}

enum ElencoConta {
    /// `castIndex`: PersonId → filmes do acervo em que a pessoa aparece.
    static func indice(_ movies: [BaseItem]) -> [String: [BaseItem]] {
        var idx: [String: [BaseItem]] = [:]
        for m in movies {
            var vistos = Set<String>()
            for p in m.people ?? [] where !p.id.isEmpty && !vistos.contains(p.id) {
                vistos.insert(p.id)
                idx[p.id, default: []].append(m)
            }
        }
        return idx
    }

    /// Atores com nome (até 8).
    static func atores(_ item: BaseItem) -> [Person] {
        Array((item.people ?? []).filter { $0.type == "Actor" && !$0.name.isEmpty }.prefix(8))
    }

    /// `castLinks`: para cada ator, o filme visto mais recente; senão o primeiro não visto.
    static func ligacoes(item: BaseItem, indice: [String: [BaseItem]],
                         visto: (BaseItem) -> Bool, ultimaVez: (BaseItem) -> Date?) -> [ElencoAtor] {
        let mine = item.movieKey
        return atores(item).enumerated().map { (pair) -> ElencoAtor in
            let p = pair.element
            let outros = (indice[p.id] ?? []).filter { $0.movieKey != mine }
            let vistos = outros.filter(visto).sorted {
                (ultimaVez($0)?.timeIntervalSince1970 ?? 0) > (ultimaVez($1)?.timeIntervalSince1970 ?? 0)
            }
            var link: ElencoLigacao?
            if let v = vistos.first {
                link = ElencoLigacao(tipo: .viu, filme: v)
            } else if let o = outros.first {
                link = ElencoLigacao(tipo: .tambem, filme: o)
            }
            return ElencoAtor(id: pair.offset, pessoa: p, ligacao: link)
        }
    }
}

/// Folha "Elenco" (no site, um painel lateral). Tocar num filme fecha o player (a posição
/// fica salva) e abre o Detalhe dele.
struct ElencoSheet: View {
    let item: BaseItem
    let onFilme: (BaseItem) -> Void

    @EnvironmentObject private var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var atores: [ElencoAtor] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                Text(ElencoTexto.titulo)
                    .font(.ui(22, .bold))
                    .tracking(-0.22)
                    .foregroundStyle(Color.gelo)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button {
                    dismiss()
                } label: {
                    PlayerCasaIcone(forma: .x, size: 20)
                        .foregroundStyle(Color.gelo)
                        .frame(width: 42, height: 42)
                        .background(Circle().fill(Color.otaFill))
                        .contentShape(Circle())
                }
                .buttonStyle(.pressRound)
                .accessibilityLabel(ElencoTexto.fechar)
            }
            .padding(.top, 20)
            .padding(.horizontal, OTALayout.gutter)
            .padding(.bottom, 8)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(atores) { a in
                        ElencoLinha(ator: a, onFilme: onFilme)
                    }
                }
                .padding(.horizontal, OTALayout.gutter)
                .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu2.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
        .onAppear { montar() }
        .onChange(of: library.revision) { _, _ in montar() }
        .task { await library.ensureLoaded() }
    }

    private func montar() {
        let lib = library
        let idx = ElencoConta.indice(lib.movies)
        atores = ElencoConta.ligacoes(item: item, indice: idx,
                                      visto: { lib.isPlayed($0) },
                                      ultimaVez: { JellyfinDate.parse(lib.userData(for: $0)?.lastPlayedDate) })
    }
}

/// Foto 52 redonda (iniciais por baixo), "Alan Rickman · Snape" e a ligação com o acervo.
struct ElencoLinha: View {
    let ator: ElencoAtor
    let onFilme: (BaseItem) -> Void

    @EnvironmentObject private var session: SessionStore

    private var papel: String? { OTAText.nonEmpty(ator.pessoa.role?.trimmingCharacters(in: .whitespacesAndNewlines)) }

    var body: some View {
        // Com filme no acervo, a linha inteira é o botão (como uma célula do iOS, com a seta à
        // direita); sem filme, só a informação.
        if let link = ator.ligacao {
            Button {
                onFilme(link.filme)
            } label: {
                conteudo(link)
            }
            .buttonStyle(ElencoLinhaEstilo())
        } else {
            conteudo(nil)
        }
    }

    private func conteudo(_ link: ElencoLigacao?) -> some View {
        let p = ator.pessoa
        return HStack(alignment: .center, spacing: 14) {
            ZStack {
                Circle().fill(Color.gelo.opacity(0.16))
                Text(p.initials.uppercased())
                    .font(.ui(16, .bold))
                    .foregroundStyle(Color.gelo)
                if OTAText.nonEmpty(p.primaryImageTag) != nil {
                    RemoteImage(url: session.client?.personURL(p, maxWidth: 160))
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Color.gelo.opacity(0.22), lineWidth: 1))
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                nome
                    .font(.ui(15))
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let link {
                    ligacaoTexto(link)
                        .font(.ui(13))
                        .foregroundStyle(Color.gelo.opacity(0.78))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if link != nil {
                OTAIcon(.chev, size: 14)
                    .foregroundStyle(Color.cinza)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 8)
        .contentShape(Rectangle())
        .padding(.horizontal, -8)
    }

    private var nome: Text {
        var t = Text(ator.pessoa.name).fontWeight(.bold)
        if let papel {
            t = t + Text(" · " + papel).fontWeight(.medium).foregroundColor(Color.cinza)
        }
        return t
    }

    private func ligacaoTexto(_ link: ElencoLigacao) -> Text {
        let filme = Text(OTAText.nobrName(link.filme.name))
            .fontWeight(.bold)
            .foregroundColor(Color.gelo)
        switch link.tipo {
        case .viu:
            return Text(ElencoTexto.voceViuEm) + filme
        case .tambem:
            return Text(ElencoTexto.tambemEm) + filme + Text(ElencoTexto.aindaNaoViu)
        }
    }
}

/// Linha tocável: fundo de vidro ao pressionar, nos 8 pt de respiro de cada lado.
private struct ElencoLinhaEstilo: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 12, style: .circular)
                    .fill(configuration.isPressed ? Color.otaFill : Color.clear)
                    .padding(.horizontal, -8)
            )
    }
}

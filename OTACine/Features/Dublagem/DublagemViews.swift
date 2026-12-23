import SwiftUI

/// "Feito em casa" (`#/dublagens`): dublagens e bolões.
struct FeitoEmCasaView: View {
    var body: some View { Color.breu }
}

/// `#/dublagem/<id>[/falas|/gravar]`.
struct DublagemPagina: View {
    let id: String
    let tela: DublagemTela
    var body: some View { Color.breu }
}

/// Seção de dublagens e bolões da Início (`homeCenas`).
struct FeitoEmCasaInicio: View {
    var body: some View { EmptyView() }
}

/// Dublagens e bolões de um filme ou série, na página dele (`#cenasFilme`).
struct FeitoEmCasaDetalhe: View {
    let item: BaseItem
    var body: some View { EmptyView() }
}

import SwiftUI

/// Bolão de um filme (`#/bolao/<chave>`).
struct BolaoView: View {
    let chave: String
    var body: some View { Color.breu }
}

/// Palpites abertos no fim do filme.
struct BolaoFimView: View {
    let resultado: BolaoStore.Resultado
    var body: some View { Color.breu }
}

import SwiftUI

/// "O servidor está dormindo" (home.md §7.3, telas.md §11.1): qualquer falha (menos 401) ao
/// carregar os dados de uma tela. Cartão vermelho com a lua 3D, o tipo gigante
/// "O SERVIDOR / ESTÁ / DORMINDO", o texto e o botão escuro "Tentar de novo".
///
/// Aparece sem fade e sem rodapé, no topo da tela (110 de margem em cima, sem safe-top,
/// como no web). Já reserva 74 + safe-bottom embaixo; rola sozinho se não couber.
struct OfflineCard: View {
    let onRetry: () -> Void

    init(onRetry: @escaping () -> Void) {
        self.onRetry = onRetry
    }

    var body: some View {
        StatesBoardCard(icon: "3d-lua",
                        title: "O servidor está dormindo",
                        buttonTitle: "Tentar de novo",
                        action: onRetry) {
            Text("O Jellyfin não respondeu. Confira se ele está aberto neste PC e tente de novo.")
                .font(.ui(17, .medium))
                .multilineTextAlignment(.leading)
                .statesLineHeight(1.45, size: 17, weight: .medium)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

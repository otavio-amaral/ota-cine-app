import SwiftUI
import UIKit

/// "Sessão em breve" (home.md §7.2, telas.md §11.2): a biblioteca não tem nenhum filme.
/// Cartão vermelho com o play 3D, o tipo gigante "SESSÃO EM / BREVE", o texto com
/// `Z:\Filmes` em monoespaçada e o botão escuro "Procurar filmes novos"
/// (a mesma ação do menu do avatar).
///
/// Aparece sem fade e sem rodapé, no topo da tela (110 de margem em cima, sem safe-top,
/// como no web). Já reserva 74 + safe-bottom embaixo; rola sozinho se não couber.
struct EmptyLibraryCard: View {
    @EnvironmentObject private var app: AppState
    @EnvironmentObject private var session: SessionStore

    init() {}

    var body: some View {
        // Para a convidada (isAdmin == false) o botão some; o texto continua (home.md H6).
        StatesBoardCard(icon: "3d-play",
                        title: "Sessão em breve",
                        buttonTitle: session.isGuest ? nil : "Procurar filmes novos",
                        action: { app.refreshLibrary() }) {
            EmptyLibraryParagraph()
        }
    }
}

/// O parágrafo montado palavra a palavra, para o `<code>` ter fundo, padding 2/8 e raio 6
/// sem mexer na altura da linha (como um elemento inline do CSS).
private struct EmptyLibraryParagraph: View {
    private static let before = "Sua cápsula ainda não tem filmes. Coloque os arquivos em"
    private static let code = "Z:\\Filmes"
    private static let after = "cada um na sua pasta com o nome e o ano, e peça para procurar."

    private static var fullText: String {
        before + " " + code + ", " + after
    }

    var body: some View {
        let leading = StatesType.leading(size: 17, weight: .medium, lineHeight: 1.45)
        let space = StatesType.spaceWidth(size: 17, weight: .medium)
        let first = Self.before.split(separator: " ").map(String.init)
        let last = Self.after.split(separator: " ").map(String.init)
        FlowLayout(spacing: space, lineSpacing: leading.spacing, alignment: .leading) {
            ForEach(Array(first.enumerated()), id: \.offset) { item in
                word(item.element)
            }
            HStack(spacing: 0) {
                codeChip
                word(",")
            }
            ForEach(Array(last.enumerated()), id: \.offset) { item in
                word(item.element)
            }
        }
        .padding(.vertical, leading.half)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.fullText)
    }

    private func word(_ text: String) -> some View {
        Text(text)
            .font(.ui(17, .medium))
            .foregroundStyle(Color.gelo)
            .lineLimit(1)
            .fixedSize()
    }

    /// `code`: DM Mono (aqui a monoespaçada do sistema) sobre rgba(14,11,12,.3),
    /// padding 2px 8px, raio 6. O padding vertical não ocupa espaço na linha.
    private var codeChip: some View {
        Text(Self.code)
            .font(.mono(17, .medium))
            .foregroundStyle(Color.gelo)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .circular)
                    .fill(Color(rgba: 14, 11, 12, 0.3))
            )
            .padding(.vertical, -2)
    }
}

import SwiftUI
import Combine

// Bolão do filme (spec/recursos.md §15).

@MainActor
final class BolaoStore: ObservableObject {
    private let session: SessionStore
    private let casa: CasaStore
    private let library: LibraryStore
    private let toasts: ToastCenter

    /// Palpites que se abrem no fim do filme.
    struct Resultado: Identifiable {
        let id = UUID()
        let chave: String
        let titulo: String
    }
    @Published var resultado: Resultado?

    init(session: SessionStore, casa: CasaStore, library: LibraryStore, toasts: ToastCenter) {
        self.session = session
        self.casa = casa
        self.library = library
        self.toasts = toasts
    }

    /// O resultado saiu da tela: segue o "E aí?" que esperava.
    func fechouResultado() {}

    func entrouConta() {}
    func saiuConta() {}

    /// `-OTADemoCasa <modo>` das capturas: preenche a loja com dados de mentira (sem `/api`).
    func aplicarDemo(_ modo: String, item: BaseItem?) {}
}

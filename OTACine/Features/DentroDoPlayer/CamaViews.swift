import SwiftUI
import UIKit

// "Você dormiu em 1:12:03." (spec/recursos.md §7.3): folha baixa antes de abrir o filme
// com a marca do Modo cama. Os dois botões apagam a marca e abrem o filme; fechar a folha
// não abre nada.

struct SonoSheet: View {
    let pergunta: SonoStore.Pergunta

    @EnvironmentObject private var sono: SonoStore
    @AccessibilityFocusState private var primeiroFocado: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(CamaTexto.dormiuEm(pergunta.marca.t))
                .font(.ui(24, .heavy))
                .tracking(-0.48)
                .foregroundStyle(Color.gelo)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 28)
            Text(pergunta.item.fullName)
                .font(.ui(15, .semibold))
                .foregroundStyle(Color.cinza)
                .lineLimit(1)
                .padding(.top, 4)

            VStack(spacing: 10) {
                botao(CamaTexto.voltarComeco, branco: true) {
                    sono.escolher(voltarAoComeco: true)
                }
                .accessibilityFocused($primeiroFocado)
                botao(CamaTexto.continuar, branco: false) {
                    sono.escolher(voltarAoComeco: false)
                }
            }
            .padding(.top, 22)
        }
        .padding(.horizontal, OTALayout.gutter)
        .padding(.bottom, 20)
        .frame(maxWidth: 520, maxHeight: .infinity, alignment: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu2.ignoresSafeArea())
        .presentationDetents([.height(300)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
        .onAppear {
            guard UIAccessibility.isVoiceOverRunning else { return }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 400_000_000)
                primeiroFocado = true
            }
        }
    }

    /// `.sono__acts .btn`: largura toda, 48 de altura, cápsula, 16 pt.
    private func botao(_ titulo: String, branco: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(titulo)
                .font(.ui(16, .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(branco ? Color.black : Color.gelo)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Capsule().fill(branco ? Color.gelo : Color.otaFill))
                .contentShape(Capsule())
        }
        .buttonStyle(.pressBtn)
    }
}

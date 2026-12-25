import ActivityKit
import SwiftUI
import WidgetKit

// Extensão do app: só o cartão da TV na tela de bloqueio (e na Dynamic Island, onde houver).

@main
struct OTACineCartaoBundle: WidgetBundle {
    var body: some Widget { CartaoTVWidget() }
}

struct CartaoTVWidget: Widget {
    private static let abrir = URL(string: "otacine://tv")

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CartaoTVAtributos.self) { c in
            CartaoTVView(a: c.attributes, e: c.state, vencido: c.isStale)
                .activityBackgroundTint(CartaoTVCor.breu)
                .activitySystemActionForegroundColor(CartaoTVCor.gelo)
                .widgetURL(Self.abrir)
        } dynamicIsland: { c in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CartaoTVNome(a: c.attributes).frame(maxWidth: 170, maxHeight: 40, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Button(intent: CartaoTVBotao(.parar)) {
                        Image(systemName: "stop.fill").frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Parar na TV")
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 34) {
                        botao("gobackward.10", .voltar, "Voltar 10 segundos")
                        botao(c.state.fase == .pausado ? "play.fill" : "pause.fill",
                              c.state.fase == .pausado ? .tocar : .pausar,
                              c.state.fase == .pausado ? "Continuar" : "Pausar")
                        botao("goforward.10", .avancar, "Avançar 10 segundos")
                    }
                }
            } compactLeading: {
                Image(systemName: "tv").foregroundStyle(CartaoTVCor.vermelho)
            } compactTrailing: {
                Image(systemName: c.state.fase == .pausado ? "pause.fill" : "play.fill")
            } minimal: {
                Image(systemName: "tv").foregroundStyle(CartaoTVCor.vermelho)
            }
            .widgetURL(Self.abrir)
        }
    }

    private func botao(_ nome: String, _ acao: CartaoTVAcao, _ rotulo: String) -> some View {
        Button(intent: CartaoTVBotao(acao)) {
            Image(systemName: nome).font(.system(size: 24, weight: .semibold)).frame(width: 48, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(rotulo)
    }
}

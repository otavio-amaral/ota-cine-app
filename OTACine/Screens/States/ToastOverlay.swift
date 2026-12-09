import SwiftUI
import UIKit

/// O toast global (home.md §7.5 e H2, telas.md §8, player.md §16), desenhando `toasts.current`.
///
/// - Posição: centralizado, topo em 70 + safe-top, acima de tudo (até do player).
/// - Pílula: rgba(30,23,25,.9) com blur 20, borda 1pt --linha, padding 12/20, raio 999,
///   sombra 0 14 40 preto 50%, texto 600 15pt gelo (line-height 1,45, centralizado).
/// - Ação ("Desfazer"): botão de verdade, 700 15pt gelo, 14 pt depois do texto, na mesma
///   linha, com área de toque invisível de ≈ 44 pt (inset −12 −10). Com o dedo em cima o
///   tempo para; ao soltar (ou se o toque for cancelado) recomeça (ToastCenter.pause/resume).
///   Com o VoiceOver no texto ou no botão, também para. Depois do "Desfazer" o foco do
///   VoiceOver volta ao botão que mostrou o toast (`.toastFocusTarget`).
/// - Entra com `toast-in .4s --spring` (de opacidade 0, translateY −10 e escala .94) só quando
///   aparece sem outro toast na tela (`toasts.entrance`). Trocar o texto de um toast visível
///   não anima. Sai nos últimos 250 ms (`toasts.leaving`): fade com 6 pt para cima, 0,25 s
///   `otaEase`; com Reduzir Movimento some na hora.
/// - Largura: `width: max-content` até tela − 32 (o texto só quebra quando passa disso).
///
/// Só a pílula recebe toques: o resto da tela continua passando os toques adiante.
struct ToastOverlay: View {
    @EnvironmentObject private var toasts: ToastCenter
    @EnvironmentObject private var router: Router
    @Environment(\.metrics) private var metrics

    /// true = a caixa de no máximo 50% da tela (o web antigo no iPhone);
    /// false = o web atual (`max-width: calc(100% - 32px)`, home.md H2).
    private static let narrowLikeWeb = false

    init() {}

    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
                .allowsHitTesting(false)
            // Com o menu do avatar aberto o toast não aparece por cima dele (e o que estava na tela sai).
            if let toast = toasts.current, !router.isAvatarMenuOpen {
                ToastPill(text: toast.text,
                          actionLabel: toast.actionLabel,
                          maxContentWidth: maxContentWidth,
                          leaving: toasts.leaving,
                          onAction: { toasts.performAction() },
                          onHold: { holding in
                              if holding { toasts.pause() } else { toasts.resume() }
                          })
                    .id(toasts.entrance)
                    .transition(.identity)
                    .padding(.top, 70 + metrics.safeTop)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .onChange(of: router.isAvatarMenuOpen) { _, aberto in
            if aberto, toasts.current != nil { toasts.hide() }
        }
        .onChange(of: toasts.current?.id) { _, newId in
            // role="status" aria-live="polite" no web: a região lê o texto e o botão
            // ("Marcado como visto. Desfazer"), então o VoiceOver diz que há ação.
            guard newId != nil, let toast = toasts.current else { return }
            let spoken = toast.actionLabel.map { "\(toast.text). \($0)" } ?? toast.text
            UIAccessibility.post(notification: .announcement, argument: spoken)
        }
    }

    /// Largura máxima do conteúdo (texto + botão): a caixa (com padding 20 + borda 1 de cada
    /// lado) cabe em tela − 32.
    private var maxContentWidth: CGFloat {
        let chrome: CGFloat = 2 * (20 + 1)
        let intended = metrics.width - 32
        let box = Self.narrowLikeWeb ? min(metrics.width * 0.5, intended) : intended
        return max(40, box - chrome)
    }
}

/// A pílula. Cada aparição nova é uma identidade nova (`.id(entrance)`), então o
/// `onAppear` roda a animação de entrada só nessa hora.
private struct ToastPill: View {
    let text: String
    let actionLabel: String?
    let maxContentWidth: CGFloat
    let leaving: Bool
    let onAction: () -> Void
    let onHold: (Bool) -> Void

    @State private var shown = false
    /// Dedo em cima. `@GestureState` volta a false sozinho quando o toque é cancelado
    /// (ligação, alerta, app indo para o fundo, Central de Controle), e aí o tempo recomeça.
    @GestureState private var pressing = false
    @AccessibilityFocusState private var textFocused: Bool
    @AccessibilityFocusState private var actionFocused: Bool
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let leading = StatesType.leading(size: 15, weight: .semibold, lineHeight: 1.45)
        StatesMaxWidthLayout(maxWidth: maxContentWidth) {
            HStack(spacing: 14) {
                Text(text)
                    .font(.ui(15, .semibold))
                    .foregroundStyle(Color.gelo)
                    .multilineTextAlignment(.center)
                    .lineSpacing(leading.spacing)
                    .accessibilityFocused($textFocused)
                if let actionLabel {
                    ToastActionButton(title: actionLabel, action: onAction)
                        .accessibilityFocused($actionFocused)
                }
            }
        }
        .padding(.vertical, 12 + 1 + leading.half)
        .padding(.horizontal, 20 + 1)
        .background(ToastBackground())
        .contentShape(Capsule())
        // Dedo (ou o VoiceOver, no texto ou no botão) em cima: o tempo para; ao soltar recomeça.
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .updating($pressing) { _, state, _ in state = true }
        )
        .onChange(of: isHeld) { _, held in
            onHold(held)
        }
        .onChange(of: scenePhase) { _, phase in
            // Saiu do primeiro plano com o dedo em cima: não deixa o toast parado para sempre.
            if phase != .active && isHeld && !textFocused && !actionFocused { onHold(false) }
        }
        .accessibilityElement(children: .contain)
        .opacity(leaving ? 0 : (shown ? 1 : 0))
        .scaleEffect(shown ? 1 : 0.94)
        .offset(y: leaving ? -6 : (shown ? 0 : -10))
        .animation(reduceMotion ? nil : .otaEase(0.25), value: leaving)
        .onAppear {
            if reduceMotion {
                shown = true
            } else {
                withAnimation(.otaSpring(0.4)) { shown = true }
            }
        }
    }

    private var isHeld: Bool { pressing || textFocused || actionFocused }
}

/// "Desfazer" (`.linkbtn.toast__action`): 700 15pt gelo; opacidade .7 ao pressionar.
private struct ToastActionButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.ui(15, .bold))
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
                .fixedSize()
                // área de toque invisível: inset −12 −10 (≈ 44 pt), sem mudar o desenho
                .padding(.vertical, 12)
                .padding(.horizontal, 10)
                .contentShape(Rectangle())
                .padding(.vertical, -12)
                .padding(.horizontal, -10)
        }
        .buttonStyle(ToastActionStyle())
        .accessibilityLabel(title)
        .accessibilityAddTraits(.isButton)
    }
}

private struct ToastActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

private struct ToastBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        ZStack {
            OuterShadow(shape: Capsule(), color: Color.black.opacity(0.5), radius: 20, y: 14)
            if reduceTransparency {
                Capsule().fill(Color(rgba: 30, 23, 25, 0.97))
            } else {
                BackdropBlur(radius: 20).clipShape(Capsule())
                Capsule().fill(Color(rgba: 30, 23, 25, 0.9))
            }
            Capsule().strokeBorder(Color.linha, lineWidth: 1)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Foco depois do "Desfazer" (home.md H2)

/// Marca um botão que pode mostrar um toast com "Desfazer" (ou a reserva, o play do filme):
/// quando o "Desfazer" é tocado com o VoiceOver, o foco volta para ele.
private struct ToastFocusTarget: ViewModifier {
    let key: String

    @EnvironmentObject private var toasts: ToastCenter
    @AccessibilityFocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .accessibilityFocused($focused)
            .onAppear { toasts.registerFocusTarget(key) }
            .onDisappear { toasts.unregisterFocusTarget(key) }
            .onChange(of: toasts.focusRequest) { _, request in
                guard let request, request.key == key, UIAccessibility.isVoiceOverRunning else { return }
                focused = false
                // Espera a pílula sair da árvore de acessibilidade antes de pedir o foco.
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 150_000_000)
                    focused = true
                }
            }
    }
}

extension View {
    /// Destino do foco do VoiceOver depois do "Desfazer" (`ToastFocus.*`).
    func toastFocusTarget(_ key: String) -> some View {
        modifier(ToastFocusTarget(key: key))
    }
}

import SwiftUI
import UIKit
import Combine

/// Tela de entrada (telas.md §6). Sem barra do topo nem barra de abas.
///
/// `section.login.board`, uma coluna centralizada, gap 40, padding 72 / 20 / 48 (os 72 não
/// somam o safe-top, como no web), altura mínima = a tela; rola quando o conteúdo é maior.
/// - Fundo: o board vermelho + o círculo decorativo de anéis (laranja, vinho, vermelho-2).
/// - Marca: logo OTA em gelo (110 de altura), "CINE" em mono e a câmera 3D flutuando.
/// - Cartão (350): "EU / PROJETO, / VOCÊ / ASSISTE" subindo linha a linha, o formulário de
///   vidro e a dica.
///
/// Diferença do web (necessária no app nativo): o endereço do servidor. Com um servidor já
/// definido (salvo, modo demo ou o padrão), o formulário fica igual ao do web e só aparece
/// um link discreto abaixo da dica ("Servidor: host · alterar"), sem mudar a altura da
/// seção. O campo "SERVIDOR" (abaixo de "SENHA") só aparece quando não há servidor válido,
/// quando o Jellyfin não respondeu ou quando a pessoa toca no link.
struct LoginView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.metrics) private var metrics

    @State private var username = ""
    @State private var password = ""
    /// Linha de erro ("" = vazia, mas o espaço continua reservado).
    @State private var errorText = ""
    @State private var busy = false
    @State private var keyboardHeight: CGFloat = 0
    /// Mostra o campo do servidor (ver o comentário do tipo).
    @State private var showServer = false
    @FocusState private var focus: LoginField?

    init() {}

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: true) {
                VStack(spacing: 0) {
                    section
                    // Espaço para rolar os campos de baixo para cima do teclado
                    // (a seção não muda de altura: no Safari o teclado não muda o 100vh).
                    Color.clear.frame(height: keyboardHeight)
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .ignoresSafeArea()
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                guard let value = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else { return }
                let frame = value.cgRectValue
                keyboardHeight = max(0, metrics.height - frame.minY)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardHeight = 0
            }
            .onChange(of: keyboardHeight) { _, _ in
                revealFocusedField(proxy)
            }
            .onChange(of: focus) { _, _ in
                // depois do layout do foco novo
                Task { @MainActor in revealFocusedField(proxy) }
            }
        }
        .onAppear {
            if JellyfinClient.normalizeServer(session.serverURL) == nil {
                showServer = true
            }
            // Modo demo: o login automático falhou; mostra a mesma frase de erro do formulário.
            if let pending = session.pendingLoginError {
                errorText = pending
                session.pendingLoginError = nil
                // Como no web, os campos continuam com o que foi digitado.
                if let user = session.pendingLoginUser { username = user }
                if let pass = session.pendingLoginPassword { password = pass }
                session.pendingLoginUser = nil
                session.pendingLoginPassword = nil
                if pending == OTAStrings.loginOffline { showServer = true }
            }
        }
    }

    // MARK: Seção

    private var section: some View {
        VStack(spacing: 40) {
            LoginBrand()
            card
        }
        .padding(.top, 72)
        .padding(.bottom, 48)
        .padding(.horizontal, OTALayout.gutter)
        .frame(maxWidth: .infinity)
        .frame(minHeight: metrics.height)
        .background(LoginBackdrop())
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 26) {
            StatesBigType("Eu projeto, você assiste", max: 9, style: .login, hotColor: Color.breu)
            form
            Text("Use o mesmo usuário e senha que você criou no Jellyfin.")
                .font(.ui(14))
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.leading)
                .statesLineHeight(1.45, size: 14)
                .fixedSize(horizontal: false, vertical: true)
                .opacity(0.85)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Fora do fluxo (cai no padding de baixo da seção): não muda a altura.
                .overlay(alignment: .bottomLeading) {
                    if !showServer {
                        serverLink
                            .alignmentGuide(.bottom) { d in d[.top] - 10 }
                    }
                }
        }
        .frame(width: min(440, max(0, metrics.width - 2 * OTALayout.gutter)))
    }

    // MARK: Formulário

    private var form: some View {
        VStack(alignment: .leading, spacing: 12) {
            LoginFieldLabel(text: "USUÁRIO")
            field(.user) {
                TextField("", text: $username)
                    .textContentType(.username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.default)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                    .accessibilityLabel("Usuário")
            }

            LoginFieldLabel(text: "SENHA")
            field(.password) {
                SecureField("", text: $password)
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit { submit() }
                    .accessibilityLabel("Senha")
            }

            if showServer {
                LoginFieldLabel(text: "SERVIDOR")
                field(.server) {
                    TextField("", text: $session.serverURL)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .onSubmit { submit() }
                        .accessibilityLabel("Servidor")
                }
            }

            // .error: #FFD9C7, 600 14.4px, min-height 1.4em (o espaço fica sempre reservado)
            Text(errorText)
                .font(.ui(14.4, .semibold))
                .foregroundStyle(Color(hex: 0xFFD9C7))
                .multilineTextAlignment(.leading)
                .statesLineHeight(1.45, size: 14.4, weight: .semibold)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 14.4 * 1.4, alignment: .topLeading)
                .accessibilityHidden(errorText.isEmpty)

            Button(action: submit) {
                Text(busy ? "Entrando…" : "Entrar")
                    .font(.ui(17, .bold))
                    .foregroundStyle(Color.breu)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Capsule().fill(Color.gelo))
                    .contentShape(Capsule())
            }
            .buttonStyle(.pressBtn)
            .disabled(busy)
            .padding(.top, 8)
        }
        .padding(26)
        .frame(maxWidth: .infinity, alignment: .leading)
        .otaGlass(RoundedRectangle(cornerRadius: 28, style: .circular),
                  tint: Color(rgba: 14, 11, 12, 0.5),
                  reducedTint: Color(rgba: 14, 11, 12, 0.85))
    }

    /// `.login input`: altura 52, padding 0 18, cápsula, fundo rgba(14,11,12,.55),
    /// borda 1,5 rgba(238,240,248,.18) que fica gelo com foco; texto 16pt gelo.
    private func field<Input: View>(_ which: LoginField, @ViewBuilder input: () -> Input) -> some View {
        let focused = focus == which
        return input()
            .font(.ui(16))
            .foregroundStyle(Color.gelo)
            .tint(Color.gelo)
            .focused($focus, equals: which)
            .padding(.horizontal, 18 + 1.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 52)
            .background(Capsule().fill(Color(rgba: 14, 11, 12, 0.55)))
            .overlay {
                Capsule().strokeBorder(focused ? Color.gelo : Color(rgba: 238, 240, 248, 0.18), lineWidth: 1.5)
            }
            .contentShape(Capsule())
            .onTapGesture { focus = which }
            .id(which)
    }

    /// "Servidor: host · alterar" (13pt, gelo 70%): abre o campo do servidor.
    private var serverLink: some View {
        let host = JellyfinClient.normalizeServer(session.serverURL)?.host ?? session.serverURL
        return Button {
            showServer = true
            Task { @MainActor in focus = .server }
        } label: {
            (Text("Servidor: \(host) · ") + Text("alterar").underline())
                .font(.ui(13))
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
                .truncationMode(.middle)
                .opacity(0.7)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressNone)
        .accessibilityLabel("Servidor \(host). Alterar")
    }

    // MARK: Ações

    /// POST /Users/AuthenticateByName (via `session.login`). Enquanto espera, o botão fica
    /// desativado com "Entrando…"; no erro volta para "Entrar" e mostra a frase exata.
    private func submit() {
        guard !busy else { return }
        errorText = ""
        busy = true
        let user = username
        let pass = password
        Task { @MainActor in
            let result = await session.login(username: user, password: pass)
            busy = false
            if let result {
                errorText = result
                if result == OTAStrings.loginOffline { showServer = true }
                // role="alert" no web
                UIAccessibility.post(notification: .announcement, argument: result)
            }
        }
    }

    /// Rola o campo com foco para o meio da área acima do teclado.
    private func revealFocusedField(_ proxy: ScrollViewProxy) {
        guard let which = focus, keyboardHeight > 0 else { return }
        let height = max(1, metrics.height)
        let visible = max(1, height - keyboardHeight)
        let anchor = UnitPoint(x: 0.5, y: min(1, max(0, (visible / 2) / height)))
        withAnimation(.otaEase(0.3)) {
            proxy.scrollTo(which, anchor: anchor)
        }
    }
}

private enum LoginField: Hashable {
    case user
    case password
    case server
}

// MARK: - Rótulo mono dos campos

/// `.login label .mono`: DM Mono (aqui a monoespaçada do sistema) 11,52pt, letter-spacing
/// .16em, caixa alta, gelo; margem 2 0 −4 18. A caixa do rótulo tem a altura da linha do
/// corpo (16 × 1,45 = 23,2), com o texto pequeno na mesma linha de base.
private struct LoginFieldLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.mono(11.52))
            .tracking(11.52 * 0.16)
            .foregroundStyle(Color.gelo)
            .lineLimit(1)
            .fixedSize()
            .padding(.bottom, 3)
            .frame(height: 23.2, alignment: .bottomLeading)
            .padding(.leading, 18)
            .padding(.top, 2)
            .padding(.bottom, -4)
            .accessibilityHidden(true)
    }
}

// MARK: - Marca (logo, "CINE" e câmera 3D)

/// `.login__brand`: largura do logo (110 × 1,6087 ≈ 177), centralizada; "CINE" centralizado
/// embaixo (margem 6 0 0 .3em, mono 500 14,4pt, letter-spacing .3em). A câmera 3D (104)
/// fica a right −18% e top −38% do bloco, com sombra e "float" de 6 s.
private struct LoginBrand: View {
    private let logoHeight: CGFloat = 110
    private let tagSize: CGFloat = 14.4

    init() {}

    var body: some View {
        let width = logoHeight * OTALogoPaths.aspect
        let height = logoHeight + 6 + tagSize
        VStack(spacing: 0) {
            OTALogo(color: Color.gelo, height: logoHeight)
            Text("CINE")
                .font(.mono(tagSize, .medium))
                .tracking(tagSize * 0.3)
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
                .fixedSize()
                .frame(height: tagSize)
                .padding(.leading, tagSize * 0.3)
                .padding(.top, 6)
        }
        .frame(width: width)
        .overlay(alignment: .topTrailing) {
            States3DIcon("3d-camera", size: 104, floatDuration: 6)
                .offset(x: 0.18 * width, y: -0.38 * height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("OTA Cine")
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Fundo (board + círculo decorativo)

/// O board vermelho da seção inteira e o `::before`: círculo de 120vw, right −50vw,
/// centro a 18% da altura da seção, com três anéis internos (0–14 laranja, 14–28 vinho,
/// 28–42 vermelho-2), opacidade .9, atrás do conteúdo. A seção recorta tudo.
private struct LoginBackdrop: View {
    var body: some View {
        GeometryReader { g in
            let w = g.size.width
            let h = g.size.height
            let d = w * 1.2
            ZStack {
                BoardBackground()
                ZStack {
                    Circle().strokeBorder(Color.vermelho2, lineWidth: 42)
                    Circle().strokeBorder(Color.vinho, lineWidth: 28)
                    Circle().strokeBorder(Color.laranja, lineWidth: 14)
                }
                .frame(width: d, height: d)
                .compositingGroup()
                .opacity(0.9)
                .position(x: w * 1.5 - d / 2, y: h * 0.18)
            }
            .frame(width: w, height: h)
        }
        .clipped()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

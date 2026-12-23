import SwiftUI
import UIKit
import Combine

/// Tela de entrada (telas.md §6, visual do v40). Sem barra do topo nem barra de abas.
///
/// Uma coluna de até 440 à esquerda, centralizada na vertical, gap 34, padding 28 + safe-top / 24 /
/// 28 + safe-bottom; rola quando o conteúdo é maior que a tela.
/// - Fundo: breu com um clarão vermelho no canto de cima.
/// - Marca: logo OTA vermelha (150 de largura), "CINE" e "Eu projeto, você assiste.".
/// - Formulário sem moldura (Usuário, Senha, Entrar) e a dica.
///
/// Diferença do web (necessária no app nativo): o endereço do servidor. Com um servidor já
/// definido (salvo, modo demo ou o padrão), o formulário fica igual ao do web e só aparece
/// um link discreto abaixo da dica ("Servidor: host · alterar"). O campo "Servidor" (abaixo de
/// "Senha") só aparece quando não há servidor válido,
/// quando o Jellyfin não respondeu ou quando a pessoa toca no link.
struct LoginView: View {
    @EnvironmentObject private var session: SessionStore
    @Environment(\.metrics) private var metrics

    @State private var username = ""
    @State private var password = ""
    /// Linha de erro ("" = some, sem deixar espaço).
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
        VStack(alignment: .leading, spacing: 34) {
            LoginBrand()
            card
        }
        .frame(maxWidth: 440, alignment: .leading)
        .padding(.top, 28 + metrics.safeTop)
        .padding(.bottom, 28 + metrics.safeBottom)
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity)
        .frame(minHeight: metrics.height)
        .background(LoginBackdrop())
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 16) {
            form
            Text("Use o mesmo usuário e senha que você criou no Jellyfin.")
                .font(.ui(14))
                .foregroundStyle(Color.cinza)
                .multilineTextAlignment(.leading)
                .statesLineHeight(1.45, size: 14)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !showServer {
                serverLink
                    .padding(.top, -10)
            }
        }
    }

    // MARK: Formulário

    private var form: some View {
        VStack(alignment: .leading, spacing: 8) {
            LoginFieldLabel(text: "Usuário")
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

            LoginFieldLabel(text: "Senha")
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
                LoginFieldLabel(text: "Servidor")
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

            // .error: #FFD9C7, 600 14.4px; vazia não ocupa espaço (`:empty { display: none }`)
            if !errorText.isEmpty {
                Text(errorText)
                    .font(.ui(14.4, .semibold))
                    .foregroundStyle(Color(hex: 0xFFD9C7))
                    .multilineTextAlignment(.leading)
                    .statesLineHeight(1.45, size: 14.4, weight: .semibold)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }

            submitButton
                .padding(.top, 10)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var submitButton: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .circular)
        return Button(action: submit) {
            Text(busy ? "Entrando…" : "Entrar")
                .font(.ui(17, .bold))
                .foregroundStyle(Color.breu)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(shape.fill(Color.gelo))
                .contentShape(shape)
        }
        .buttonStyle(.pressBtn)
        .disabled(busy)
    }

    /// `.login input`: altura 54, padding 0 16, raio 14, fundo breu-2,
    /// borda 1,5 rgba(238,240,248,.18) que fica gelo com foco; texto 16pt gelo.
    private func field<Input: View>(_ which: LoginField, @ViewBuilder input: () -> Input) -> some View {
        let focused = focus == which
        let shape = RoundedRectangle(cornerRadius: 14, style: .circular)
        return input()
            .font(.ui(16))
            .foregroundStyle(Color.gelo)
            .tint(Color.gelo)
            .focused($focus, equals: which)
            .padding(.horizontal, 16 + 1.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 54)
            .background(shape.fill(Color.breu2))
            .overlay {
                shape.strokeBorder(focused ? Color.gelo : Color(rgba: 238, 240, 248, 0.18), lineWidth: 1.5)
            }
            .contentShape(shape)
            .onTapGesture { focus = which }
            .id(which)
    }

    /// "Servidor: host · alterar" (13pt, cinza): abre o campo do servidor.
    private var serverLink: some View {
        let host = JellyfinClient.normalizeServer(session.serverURL)?.host ?? session.serverURL
        return Button {
            showServer = true
            Task { @MainActor in focus = .server }
        } label: {
            (Text("Servidor: \(host) · ") + Text("alterar").underline())
                .font(.ui(13))
                .foregroundStyle(Color.cinza)
                .lineLimit(1)
                .truncationMode(.middle)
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

// MARK: - Rótulo dos campos

/// `.login label`: 600 15 gelo, 6 em cima.
private struct LoginFieldLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.ui(15, .semibold))
            .foregroundStyle(Color.gelo)
            .lineLimit(1)
            .padding(.top, 6)
            .accessibilityHidden(true)
    }
}

// MARK: - Marca (logo, "CINE" e a frase)

/// `.login__brand`: logo vermelha de 150 de largura com "CINE" centralizado embaixo (600 13,
/// letter-spacing .3em) e, 20 abaixo, a frase em 700 28/1.08 (até 14 caracteres por linha).
private struct LoginBrand: View {
    private let logoWidth: CGFloat = 150
    private let tagSize: CGFloat = 13

    init() {}

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            mark
            Text("Eu projeto, você assiste.")
                .font(.ui(28, .bold))
                .tracking(-0.98)
                .foregroundStyle(Color.gelo)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 243, alignment: .leading)
        }
    }

    private var mark: some View {
        VStack(spacing: 6) {
            OTALogo(color: .vermelho, height: logoWidth / OTALogoPaths.aspect)
            Text("CINE")
                .font(.ui(tagSize, .semibold))
                .tracking(tagSize * 0.3)
                .foregroundStyle(Color.gelo)
                .lineLimit(1)
                .fixedSize()
                .frame(height: tagSize)
                .padding(.leading, tagSize * 0.3)
        }
        .frame(width: logoWidth)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("OTA Cine")
        .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Fundo

/// `radial-gradient(ellipse 70% 80% at 0% 0%, rgba(224,18,28,.2), transparent 70%)` sobre o breu.
private struct LoginBackdrop: View {
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Color.breu
                EllipticalGradient(stops: [
                    .init(color: Color(rgba: 224, 18, 28, 0.2), location: 0),
                    .init(color: Color(rgba: 224, 18, 28, 0), location: 0.7),
                ], center: .topLeading, startRadiusFraction: 0, endRadiusFraction: 1)
                .frame(width: g.size.width * 0.7, height: g.size.height * 0.8)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

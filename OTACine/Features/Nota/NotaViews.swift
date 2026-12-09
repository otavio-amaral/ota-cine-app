import SwiftUI
import UIKit

// Nota do curador (spec/recursos.md §3): o bloco do Detalhe (entre os botões e a sinopse),
// o editor do administrador e a pílula "Pular para a cena" do player. O item "Marcar cena
// pós-créditos aqui" fica no menu de faixas do player (PlayerChrome), que chama
// `NotaAcoes.marcarCena`.

/// Bloco curto: inicial redonda do autor, o texto em itálico, "Fica! Tem cena depois dos
/// créditos." (com `posCreditos`) e "— ota · na Cápsula desde março de 2026". Sem nota, nada
/// aparece; o administrador vê só "Escrever nota". O lápis abre o editor.
struct NotaCuradorBloco: View {
    let item: BaseItem

    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var toasts: ToastCenter
    @State private var editando = false

    /// Respiro à direita do texto para o desenho do lápis (o toque de 44 pt fica por cima).
    static let respiroLapis: CGFloat = 22

    var body: some View {
        let nota = casa.nota(item)
        let visivel: CasaNota? = (nota?.texto != nil || nota?.posCreditos != nil) ? nota : nil
        Group {
            if let n = visivel {
                bloco(n)
            } else if casa.souAdmin {
                escrever
            }
        }
        .sheet(isPresented: $editando) {
            NotaEditorSheet(item: item)
                .environmentObject(casa)
                .environmentObject(toasts)
        }
        .task {
            // Capturas (`-OTADemoCasa editor`): o editor já aberto.
            if DemoMode.config?.casaDemo == "editor", casa.souAdmin, !editando {
                try? await Task.sleep(nanoseconds: 500_000_000)
                editando = true
            }
        }
    }

    private var escrever: some View {
        Button {
            editando = true
        } label: {
            HStack(spacing: 6) {
                CasaIcone(forma: .lapis, size: 15)
                Text(CasaTexto.escreverNota)
                    .font(.ui(14, .semibold))
            }
            .foregroundStyle(Color.cinza)
            .padding(.vertical, 2)
            .otaLinkHitArea()
        }
        .buttonStyle(.pressLink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bloco(_ n: CasaNota) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .circular)
        let autor = n.autor?.nome.trimmingCharacters(in: .whitespaces)
        let inicial = autor.flatMap { $0.first }.map { String($0).uppercased() } ?? "O"
        let assinatura = CasaTexto.assinatura(autor: autor, desde: CasaData.desde(item.dateCreatedValue))
        let admin = casa.souAdmin
        return HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(Color.vermelho)
                Text(inicial)
                    .font(.ui(14, .bold))
                    .foregroundStyle(Color.gelo)
            }
            .frame(width: 32, height: 32)
            .padding(.top, 1)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                // O lápis do administrador fica por cima, no canto: só o primeiro elemento do
                // bloco abre um respiro curto para ele; o "Fica!" e a assinatura usam a largura toda.
                if let texto = n.texto {
                    Text(texto)
                        .font(.ui(16))
                        .italic()
                        .foregroundStyle(Color.gelo.opacity(0.92))
                        .lineHeight(1.45, fontSize: 16)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.trailing, admin ? NotaCuradorBloco.respiroLapis : 0)
                }
                if n.posCreditos != nil {
                    HStack(spacing: 7) {
                        CasaIcone(forma: .posCreditos, size: 17, strokeWidth: 2.2)
                            .foregroundStyle(Color.vermelho)
                        Text(CasaTexto.fica)
                            .font(.ui(14, .bold))
                            .foregroundStyle(Color.gelo)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.trailing, admin && n.texto == nil ? NotaCuradorBloco.respiroLapis : 0)
                }
                if !assinatura.isEmpty {
                    Text(assinatura)
                        .font(.ui(13, .semibold))
                        .foregroundStyle(Color.cinza)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .padding(.vertical, 14)
        .padding(.leading, 16)
        .padding(.trailing, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .otaGlass(shape, tint: Color(rgba: 30, 23, 25, 0.55), reducedTint: Color(rgba: 30, 23, 25, 0.94),
                  shadow: false)
        .overlay(shape.strokeBorder(Color.linha, lineWidth: 1).allowsHitTesting(false))
        .overlay(alignment: .topTrailing) {
            if admin {
                // Por cima do canto (não ocupa coluna), com 44 pt de toque.
                Button {
                    editando = true
                } label: {
                    CasaIcone(forma: .lapis, size: 17)
                        .foregroundStyle(Color.cinza)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressRound)
                .padding(.top, 2)
                .padding(.trailing, 2)
                .accessibilityLabel(CasaTexto.editarNota)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Editor (só admin)

/// Folha "Nota do curador": nota (até 280), linha de chegada (§4) e a cena pós-créditos
/// ("2:51:10"). Campo vazio apaga o campo; tudo vazio apaga a nota.
struct NotaEditorSheet: View {
    let item: BaseItem

    @EnvironmentObject private var casa: CasaStore
    @EnvironmentObject private var toasts: ToastCenter
    @Environment(\.dismiss) private var dismiss

    @State private var texto = ""
    @State private var chegada = ""
    @State private var cena = ""
    @State private var erro: String?
    @State private var salvando = false
    @State private var carregado = false
    @FocusState private var focoTexto: Bool
    /// Altura do conteúdo, medida uma vez: a folha abre do tamanho do formulário (e ainda
    /// pode ir para a tela toda).
    @State private var alturaConteudo: CGFloat = 0
    @State private var detente: PresentationDetent = .large

    private var detentes: Set<PresentationDetent> {
        alturaConteudo > 0 ? [.height(alturaConteudo), .large] : [.large]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text(CasaTexto.editorTitulo)
                    .font(.ui(20, .bold))
                    .tracking(-0.24)
                    .foregroundStyle(Color.gelo)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 28)
                Text(item.name)
                    .font(.ui(15, .semibold))
                    .foregroundStyle(Color.cinza)
                    .lineLimit(1)
                    .padding(.top, 4)
                    .padding(.bottom, 14)

                campo(CasaTexto.campoNota) {
                    ZStack(alignment: .topLeading) {
                        TextEditor(text: $texto)
                            .font(.ui(16))
                            .foregroundStyle(Color.gelo)
                            .scrollContentBackground(.hidden)
                            .focused($focoTexto)
                            .frame(minHeight: 104)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .accessibilityLabel(CasaTexto.campoNota)
                    }
                    .background(fundoCampo(foco: focoTexto))
                    Text("\(texto.count)/280")
                        .font(.ui(12, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.cinza)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityHidden(true)
                }

                campo(CasaTexto.campoChegada) {
                    TextField("", text: $chegada, prompt: Text(CasaTexto.exemploChegada).foregroundColor(Color.gelo.opacity(0.4)))
                        .font(.ui(16))
                        .foregroundStyle(Color.gelo)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(fundoCampo(foco: false))
                        .accessibilityLabel(CasaTexto.campoChegada)
                }

                campo(CasaTexto.campoCena) {
                    TextField("", text: $cena, prompt: Text(CasaTexto.exemploCena).foregroundColor(Color.gelo.opacity(0.4)))
                        .font(.ui(16))
                        .monospacedDigit()
                        .foregroundStyle(Color.gelo)
                        .keyboardType(.numbersAndPunctuation)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(fundoCampo(foco: false))
                        .accessibilityLabel(CasaTexto.campoCena)
                }

                if let erro {
                    Text(erro)
                        .font(.ui(14, .semibold))
                        .foregroundStyle(Color.vermelho)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                        .accessibilityAddTraits(.updatesFrequently)
                }

                HStack(spacing: 22) {
                    Spacer(minLength: 0)
                    OTALinkButton(CasaTexto.cancelar) { dismiss() }
                    OTAButton(CasaTexto.salvar, kind: .white) { salvar() }
                        .disabled(salvando)
                        .opacity(salvando ? 0.6 : 1)
                }
                .padding(.top, 18)
                .padding(.bottom, 24)
            }
            .padding(.horizontal, OTALayout.gutter)
            .background(
                GeometryReader { g in
                    Color.clear
                        .onAppear { medir(g.size.height) }
                }
            )
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.breu2.ignoresSafeArea())
        .presentationDetents(detentes, selection: $detente)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.breu2)
        .presentationCornerRadius(24)
        .onAppear(perform: carregar)
        .onChange(of: texto) { _, novo in
            if novo.count > 280 { texto = String(novo.prefix(280)) }
        }
        .onChange(of: chegada) { _, novo in
            if novo.count > 120 { chegada = String(novo.prefix(120)) }
        }
    }

    @ViewBuilder
    private func campo<Content: View>(_ rotulo: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(rotulo)
                .font(.ui(13, .semibold))
                .foregroundStyle(Color.cinza)
                .accessibilityHidden(true)
            content()
        }
        .padding(.vertical, 6)
    }

    private func fundoCampo(foco: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .circular)
        return ZStack {
            shape.fill(Color(rgba: 14, 11, 12, 0.55))
            shape.strokeBorder(foco ? Color.gelo : Color.gelo.opacity(0.16), lineWidth: 1.5)
        }
    }

    /// Só a primeira medida conta (o erro que aparece depois rola dentro da folha, sem trocar
    /// os detentes com a folha aberta). Soma a faixa do indicador de arrastar e a do pé.
    private func medir(_ altura: CGFloat) {
        guard alturaConteudo == 0, altura > 0 else { return }
        let alvo = (altura + 34).rounded(.up)
        alturaConteudo = alvo
        detente = .height(alvo)
    }

    private func carregar() {
        guard !carregado else { return }
        carregado = true
        let n = casa.nota(item)
        texto = n?.texto ?? ""
        chegada = n?.chegada ?? ""
        if let p = n?.posCreditos, p > 0 { cena = OTAFormat.clock(p) }
    }

    private func salvar() {
        erro = nil
        let segundos = CasaData.lerRelogio(cena)
        if let s = segundos, s.isNaN {
            erro = CasaTexto.cenaInvalida
            return
        }
        salvando = true
        let alvo = item
        let t = texto, c = chegada
        Task { @MainActor in
            let r = await casa.salvarNota(item: alvo, texto: t, chegada: c, posCreditos: segundos)
            salvando = false
            switch r {
            case .salva:
                toasts.show(CasaTexto.notaSalva, duration: 2400)
                dismiss()
            case .apagada:
                toasts.show(CasaTexto.notaApagada, duration: 2400)
                dismiss()
            case .semPermissao:
                erro = CasaTexto.soAdminNota
            case .falhou:
                erro = CasaTexto.naoSalvouNota
            }
        }
    }
}

// MARK: - Player

/// "Pular para a cena": canto inferior direito (onde fica o "Próximo"), quando faltam menos de
/// 10 minutos e a posição está antes de `posCreditos`. Com o cartão "Próximo" na tela, some.
struct CenaPosCreditosPilula: View {
    @ObservedObject var model: PlayerModel
    @ObservedObject var timeline: PlayerTimeline
    let layout: PlayerLayout

    @EnvironmentObject private var casa: CasaStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var alvo: Double? {
        guard let pos = casa.nota(model.item)?.posCreditos, pos > 0 else { return nil }
        let t = timeline.current
        let d = timeline.duration > 0 ? timeline.duration : model.item.runtimeSec
        guard d > 0, d - t < 600, t < pos - 1, pos < d + 1 else { return nil }
        return pos
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let pos = alvo, !model.nextVisible {
                Button {
                    model.pularPara(pos)
                } label: {
                    HStack(spacing: 8) {
                        CasaIcone(forma: .pular, size: 18, strokeWidth: 2.2)
                        Text(CasaTexto.pularCena)
                            .font(.ui(15, .bold))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.gelo)
                    .padding(.leading, 16)
                    .padding(.trailing, 20)
                    .frame(height: layout.isShort ? 42 : 46)
                    .background(PlayerGlass(shape: Capsule(), tint: Color(rgba: 36, 32, 33, 0.62)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.3), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.35), radius: 15, x: 0, y: 10)
                    .contentShape(Capsule())
                }
                .buttonStyle(.pressPill)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .otaSpring(0.35), value: alvo != nil && !model.nextVisible)
        .padding(.trailing, layout.bottomTrailing)
        .padding(.bottom, layout.isShort ? max(12, layout.safe.bottom) + 80 : layout.bottomPadding + 88)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }
}

/// Ações do curador chamadas pelo player.
enum NotaAcoes {
    /// "Marcar cena pós-créditos aqui": grava a posição atual e mostra "Cena marcada em 2:51:10".
    @MainActor
    static func marcarCena(item: BaseItem, segundos: Double, casa: CasaStore, toasts: ToastCenter) {
        let t = (max(0, segundos) * 10).rounded() / 10
        Task { @MainActor in
            switch await casa.marcarPosCreditos(item: item, segundos: t) {
            case .salva, .apagada:
                toasts.show(CasaTexto.cenaMarcada(t), duration: 3000)
            case .semPermissao:
                toasts.show(CasaTexto.soAdminCena)
            case .falhou:
                toasts.show(CasaTexto.naoMarcouCena)
            }
        }
    }
}

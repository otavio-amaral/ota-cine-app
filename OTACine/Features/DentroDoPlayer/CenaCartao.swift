import SwiftUI
import UIKit
import LinkPresentation

// "Guardar a cena" (spec/recursos.md §7.2): cartão 1080×1350 com o quadro atual ocupando
// tudo, um degradê escuro embaixo, a fala pt-BR do instante em Anton branco e o rodapé
// "OTA Cine · <título> (<ano>) · 1:12:03". Depois abre a folha de compartilhar do sistema.

enum CenaTexto {
    static let guardar = "Guardar a cena"
    static let espere = "Espere o vídeo carregar."
    static let falhou = "Não consegui guardar a cena."
    static let guardada = "Cena guardada"
}

/// O cartão (medidas do canvas do site, em pontos com escala 1).
struct CenaCartaoView: View {
    static let largura: CGFloat = 1080
    static let altura: CGFloat = 1350

    let quadro: UIImage
    let titulo: String
    let ano: Int?
    let tempo: String
    let fala: String

    var body: some View {
        let W = CenaCartaoView.largura
        let H = CenaCartaoView.altura
        let texto = CenaCartaoView.paragrafos(fala)
        ZStack(alignment: .bottomLeading) {
            Color.black
            Image(uiImage: quadro)
                .resizable()
                .scaledToFill()
                .frame(width: W, height: H)
                .clipped()
            LinearGradient(stops: [
                .init(color: Color(rgba: 14, 11, 12, 0), location: 0),
                .init(color: Color(rgba: 14, 11, 12, 0.7), location: 0.5),
                .init(color: Color(rgba: 14, 11, 12, 0.96), location: 1),
            ], startPoint: .top, endPoint: .bottom)
                .frame(width: W, height: H * 0.64)

            VStack(alignment: .leading, spacing: 0) {
                if !texto.isEmpty {
                    Rectangle()
                        .fill(Color.vermelho)
                        .frame(width: 64, height: 8)
                        .padding(.bottom, 30)
                    Text(texto)
                        .font(.anton(88))
                        .foregroundStyle(Color.white)
                        .lineLimit(6)
                        .minimumScaleFactor(0.55)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: W - 144, maxHeight: 560, alignment: .bottomLeading)
                        .shadow(color: Color.black.opacity(0.45), radius: 12, x: 0, y: 2)
                        .padding(.bottom, 46)
                }
                HStack(spacing: 0) {
                    Text("OTA Cine · " + titulo)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Text(rodapeFim)
                        .lineLimit(1)
                        .fixedSize()
                }
                .font(.ui(30, .semibold))
                .foregroundStyle(Color(rgba: 238, 240, 248, 0.8))
                .frame(maxWidth: W - 144, alignment: .leading)
            }
            .padding(.horizontal, 72)
            .padding(.bottom, 64)
        }
        .frame(width: W, height: H)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    /// " (2004) · 1:12:03"
    private var rodapeFim: String {
        var s = ""
        if let ano, ano != 0 { s += " (\(ano))" }
        return s + " · " + tempo
    }

    /// As linhas da legenda viram um parágrafo só, menos as falas de diálogo ("— Você ouviu
    /// isso?"), que continuam cada uma na sua linha (`wrapLines` do site).
    static func paragrafos(_ fala: String) -> String {
        var paras: [String] = []
        for linha in fala.components(separatedBy: "\n") {
            let s = linha.trimmingCharacters(in: .whitespaces)
            if s.isEmpty { continue }
            let dialogo = s.hasPrefix("-") || s.hasPrefix("–") || s.hasPrefix("—")
            if paras.isEmpty || dialogo {
                paras.append(s)
            } else {
                paras[paras.count - 1] += " " + s
            }
        }
        return paras.joined(separator: "\n")
    }
}

@MainActor
enum CenaCartao {
    /// O cartão pronto (nil se não deu para desenhar).
    static func desenhar(quadro: UIImage, item: BaseItem, t: Double, fala: String) -> UIImage? {
        let view = CenaCartaoView(quadro: quadro, titulo: item.name, ano: item.productionYear,
                                  tempo: OTAFormat.clock(t), fala: fala)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        renderer.proposedSize = ProposedViewSize(width: CenaCartaoView.largura, height: CenaCartaoView.altura)
        renderer.isOpaque = true
        return renderer.uiImage
    }

    /// Folha de compartilhar do sistema, por cima do player. `onSalvou` roda se a pessoa
    /// escolheu "Salvar imagem".
    static func compartilhar(_ imagem: UIImage, titulo: String, onSalvou: @escaping () -> Void) {
        guard let topo = CenaCartao.controladorDoTopo() else { return }
        // A própria imagem é o item (Salvar imagem, Copiar, Arquivos); a fonte dá à folha os
        // metadados com a miniatura do cartão, no lugar do ícone genérico do app.
        let fonte = CenaItemFonte(imagem: imagem, titulo: titulo)
        let folha = UIActivityViewController(activityItems: [fonte], applicationActivities: nil)
        folha.completionWithItemsHandler = { tipo, ok, _, _ in
            if ok && tipo == .saveToCameraRoll {
                Task { @MainActor in onSalvou() }
            }
        }
        if let pop = folha.popoverPresentationController {
            pop.sourceView = topo.view
            pop.sourceRect = CGRect(x: topo.view.bounds.midX, y: topo.view.bounds.midY, width: 0, height: 0)
            pop.permittedArrowDirections = []
        }
        topo.present(folha, animated: true)
    }

    private static func controladorDoTopo() -> UIViewController? {
        let cenas = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let janelas = cenas.flatMap { $0.windows }
        guard let janela = janelas.first(where: { $0.isKeyWindow }) ?? janelas.first,
              var vc = janela.rootViewController else { return nil }
        while let p = vc.presentedViewController, !p.isBeingDismissed {
            vc = p
        }
        return vc
    }
}

/// Item da folha de compartilhar: entrega o cartão como `UIImage` e, no cabeçalho da folha,
/// mostra a miniatura dele com o título do filme (`LPLinkMetadata`).
final class CenaItemFonte: NSObject, UIActivityItemSource {
    let imagem: UIImage
    let titulo: String

    init(imagem: UIImage, titulo: String) {
        self.imagem = imagem
        self.titulo = titulo
        super.init()
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        imagem
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        imagem
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                subjectForActivityType activityType: UIActivity.ActivityType?) -> String {
        titulo
    }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadados = LPLinkMetadata()
        metadados.title = titulo
        metadados.imageProvider = NSItemProvider(object: imagem)
        metadados.iconProvider = NSItemProvider(object: imagem)
        return metadados
    }
}

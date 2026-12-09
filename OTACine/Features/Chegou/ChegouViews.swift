import SwiftUI
import UIKit

// Peças do "Chegou na Cápsula" (spec/recursos.md §4): faixa do cartaz, prateleira da Início,
// linha "Cópia nova" do Detalhe e os selos de Informações.

/// `.poster__badge`: "NOVO" / "CÓPIA NOVA" no canto superior esquerdo do cartaz, vermelho da
/// marca, Anton 12 em maiúsculas. O rótulo do cartaz ganha ", novo na Cápsula".
struct ChegouFaixaCartaz: View {
    let faixa: ChegouStore.Faixa

    var body: some View {
        Text(faixa.texto)
            .font(.anton(12))
            .tracking(12 * 0.06)
            .foregroundStyle(Color.gelo)
            .lineLimit(1)
            .fixedSize()
            .padding(.top, 4)
            .padding(.bottom, 3)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 5, style: .circular).fill(Color.vermelho))
            .shadow(color: Color.black.opacity(0.4), radius: 4, x: 0, y: 2)
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Início: "Chegou desde a sua última visita", logo depois de Continue assistindo, com os
/// chegados ainda marcados. Sem chegados, nada aparece.
struct ChegouPrateleira: View {
    @EnvironmentObject private var chegou: ChegouStore
    @EnvironmentObject private var library: LibraryStore
    @Environment(\.metrics) private var metrics

    var body: some View {
        let lista = chegou.chegados(library.movies)
        if !lista.isEmpty {
            let pw = metrics.posterWidth
            Shelf(CasaTexto.chegouPrateleira, items: lista, itemWidth: pw) { m in
                ChegouCartao(item: m, width: pw)
            }
        }
    }
}

/// Cartaz do chegado com a linha de chegada da nota embaixo ("chegou a pedido de Vi").
struct ChegouCartao: View {
    let item: BaseItem
    let width: CGFloat

    @EnvironmentObject private var casa: CasaStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            PosterCard(item: item, width: width)
            if let linha = casa.nota(item)?.chegada {
                Text(linha)
                    .font(.ui(13, .medium))
                    .foregroundStyle(Color.cinza)
                    .lineLimit(2)
                    .lineHeight(1.3, fontSize: 13)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 2)
                    .frame(width: width, alignment: .leading)
            }
        }
        .frame(width: width, alignment: .topLeading)
    }
}

/// Detalhe, logo abaixo da meta: "Cópia nova: agora em 1080p · 5.1" por 7 dias depois da troca.
struct ChegouCopiaLinha: View {
    let item: BaseItem

    @EnvironmentObject private var chegou: ChegouStore

    var body: some View {
        if let guardada = chegou.copiaNova(item) {
            let partes = ChegouStore.linhaCopia(item: item, guardada: guardada)
            texto(partes)
                .font(.ui(15, .semibold))
                .foregroundStyle(Color.gelo82)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
    }

    private func texto(_ p: (chave: String, resto: String?)) -> Text {
        let chave = Text(p.chave).fontWeight(.bold).foregroundColor(Color.gelo)
        guard let resto = p.resto else { return chave }
        return chave + Text(" " + resto)
    }
}

/// Informações: selos em pílulas de contorno (4K/1080p/720p, 5.1/7.1, Dublado, Legenda pt-BR).
struct ChegouSelos: View {
    let item: BaseItem

    var body: some View {
        let selos = ChegouStore.selos(item)
        if !selos.isEmpty {
            ViewThatFits(in: .horizontal) {
                linha(selos)
                VStack(alignment: .leading, spacing: 6) {
                    linha(Array(selos.prefix(2)))
                    linha(Array(selos.dropFirst(2)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, -4)
            .padding(.bottom, 18)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(CasaTexto.selosRotulo + ": " + selos.joined(separator: ", "))
        }
    }

    private func linha(_ selos: [String]) -> some View {
        HStack(spacing: 6) {
            ForEach(selos, id: \.self) { s in
                Text(s)
                    .font(.ui(12, .bold))
                    .tracking(12 * 0.03)
                    .foregroundStyle(Color.gelo.opacity(0.92))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .overlay(Capsule().strokeBorder(Color.gelo.opacity(0.42), lineWidth: 1.5))
            }
        }
    }
}

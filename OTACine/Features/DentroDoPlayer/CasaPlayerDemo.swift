import Foundation

// Capturas do simulador (tools/screenshots/CONTRACT.md, OTADemoCasa ingles/guardar/dormir/
// elenco): falas pt-BR de mentira em volta do tempo mostrado, para o player não depender da
// legenda do mock. Nada disso roda fora do modo demo.

enum CasaPlayerDemo {
    /// Modos que preenchem a legenda pt-BR do player com as falas abaixo.
    static var ligado: Bool {
        guard let modo = DemoMode.config?.casaDemo else { return false }
        return ["ingles", "guardar", "dormir", "elenco"].contains(modo)
    }

    /// Cinco falas de 3,2 s a cada 4 s; a terceira cobre `t` (um diálogo de duas linhas).
    static func falas(perto t: Double) -> [PlayerCue] {
        let linhas = [
            "Você ouviu isso?",
            "Foi só o vento. Volta a dormir.",
            "— Tem alguém lá embaixo.\n— Não tem ninguém.",
            "Então por que a luz da cozinha acendeu?",
            "Fica aqui. Eu vou ver.",
        ]
        var out: [PlayerCue] = []
        var s = max(0, t - 9)
        for l in linhas {
            out.append(PlayerCue(start: s, end: s + 3.2, text: l))
            s += 4
        }
        return out
    }
}

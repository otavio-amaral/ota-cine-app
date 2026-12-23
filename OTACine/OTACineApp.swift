import SwiftUI
import AVFoundation

@main
struct OTACineApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var app = AppState()

    init() {
        // Cartazes e fundos ficam no cache de disco entre aberturas do app.
        URLCache.shared = URLCache(memoryCapacity: 50 * 1024 * 1024,
                                   diskCapacity: 300 * 1024 * 1024,
                                   directory: nil)
        // Categoria de vídeo (toca com o modo silencioso ligado e continua em segundo plano/AirPlay).
        // Quem ativa a sessão (setActive(true)) é o player, para não pausar a música do usuário
        // só por abrir o app.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(app.session)
                .environmentObject(app.library)
                .environmentObject(app.tracks)
                .environmentObject(app.playback)
                .environmentObject(app.router)
                .environmentObject(app.chrome)
                .environmentObject(app.toasts)
                .environmentObject(app.cast)
                .environmentObject(app.sessao)
                .environmentObject(app.casa)
                .environmentObject(app.chegou)
                .environmentObject(app.diario)
                .environmentObject(app.sono)
                .environmentObject(app.nossaLista)
                .environmentObject(app.pedidos)
                .environmentObject(app.comunidade)
                .environmentObject(app.canal)
                .environmentObject(app.dublagem)
                .environmentObject(app.bolao)
                .environmentObject(app.painel)
                .preferredColorScheme(.dark)
                .tint(Color.gelo)
        }
    }
}

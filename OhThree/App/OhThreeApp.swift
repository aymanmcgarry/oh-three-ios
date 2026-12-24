import SwiftUI

@main
struct OhThreeApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.purchases.load() }
                .onChange(of: phase) { _, now in
                    switch now {
                    case .active: model.becameActive()
                    case .background: model.camera.stop()
                    default: break
                    }
                }
        }
    }
}

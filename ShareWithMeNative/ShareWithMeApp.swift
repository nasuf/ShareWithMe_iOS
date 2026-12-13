import SwiftUI

@main
struct ShareWithMeApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(model.themeMode.colorScheme)
                .tint(AppTokens(brightness: model.themeMode == .dark ? .dark : .light).accent)
                .onOpenURL { url in
                    if url.host == "item", let id = url.pathComponents.dropFirst().first {
                        Task {
                            if let item = try? await model.api.item(id: id) {
                                model.openDetail = OpenDetailRequest(item: item)
                            }
                        }
                    }
                    if url.host == "import" {
                        Task { await model.importPendingShares() }
                    }
                }
        }
    }
}

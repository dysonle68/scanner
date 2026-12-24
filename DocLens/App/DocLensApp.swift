import SwiftUI
import SwiftData

@main
struct DocLensApp: App {
    @State private var appState = AppState()

    let modelContainer: ModelContainer

    init() {
        let schema = Schema([
            ScanDocument.self,
            ScanPage.self,
            Folder.self,
            Tag.self,
            SavedSignature.self
        ])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            modelContainer = try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            fatalError("Failed to initialize SwiftData ModelContainer: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(appState)
                .tint(DocLensTheme.primary)
                .onAppear {
                    SampleDataSeeder.seedIfNeeded(context: modelContainer.mainContext)
                }
        }
        .modelContainer(modelContainer)
    }
}

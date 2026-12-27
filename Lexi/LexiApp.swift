import SwiftUI
import SwiftData

@main
struct LexiApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(.orange)
        }
        .modelContainer(for: [BookList.self, SavedWord.self, ReviewLog.self, QuizResult.self])
    }
}

struct RootView: View {
    @Query private var words: [SavedWord]
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            Tab("Books", systemImage: "books.vertical") {
                HomeView()
            }
            Tab("Revise", systemImage: "rectangle.on.rectangle.angled") {
                RevisionView()
            }
            .badge(words.filter(\.isDue).count)
        }
        .task { AutoBackup.runIfDue(context) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { AutoBackup.runIfDue(context) }
        }
    }
}

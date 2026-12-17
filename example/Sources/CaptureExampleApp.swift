import SwiftUI

// A small app for ios-capture's self-test: a list to scroll, a detail to
// open, and a greeting that shows the two ways a capture sets the scene:
// a seed file (capture/seed/Documents/greeting.txt, copied into the app's
// data container before launch) and a launch argument (-demoName <name>).

@main
struct CaptureExampleApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    private let greeting = Setup.greeting()
    private let waypoints = (1...30).map { "Waypoint \($0)" }
    @State private var path: [String] = []

    var body: some View {
        // A button that pushes onto the path, not a NavigationLink: an explicit
        // action is what UI automation taps most reliably.
        NavigationStack(path: $path) {
            List {
                Section {
                    Text(greeting)
                        .font(.headline)
                        .accessibilityIdentifier("greeting")
                }
                Section("Waypoints") {
                    ForEach(waypoints, id: \.self) { name in
                        Button(name) { path.append(name) }
                            .accessibilityIdentifier(name.lowercased().replacingOccurrences(of: " ", with: "-"))
                    }
                }
            }
            .navigationTitle("Capture")
            .navigationDestination(for: String.self) { DetailView(name: $0) }
        }
    }
}

struct DetailView: View {
    let name: String

    var body: some View {
        VStack(spacing: 24) {
            Image(systemName: "location.north.circle.fill")
                .font(.system(size: 120))
                .foregroundStyle(.tint)
            Text(name)
                .font(.largeTitle.bold())
                .accessibilityIdentifier("detail-title")
        }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

enum Setup {
    static func greeting() -> String {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let seeded = (try? String(contentsOf: docs.appendingPathComponent("greeting.txt"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Launch arguments of the form -key value land in UserDefaults.
        let name = UserDefaults.standard.string(forKey: "demoName")
        switch (seeded, name) {
        case let (s?, n?): return "\(s), \(n)"
        case let (s?, nil): return s
        case let (nil, n?): return "Hello, \(n)"
        default: return "No seed, no launch argument"
        }
    }
}

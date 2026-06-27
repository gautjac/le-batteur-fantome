import Foundation

/// Local-only persistence for saved grooves. Stored as a single JSON file in the
/// app's Application Support container (sandbox-safe). No cloud, no account.
final class GrooveStore {

    static let shared = GrooveStore()

    private let fileURL: URL
    private let queue = DispatchQueue(label: "com.jac.LeBatteurFantome.store")

    private init() {
        let fm = FileManager.default
        let base = (try? fm.url(for: .applicationSupportDirectory,
                                in: .userDomainMask,
                                appropriateFor: nil,
                                create: true))
            ?? fm.temporaryDirectory
        let dir = base.appendingPathComponent("LeBatteurFantome", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("grooves.json")
    }

    func load() -> [SavedGroove] {
        queue.sync {
            guard let data = try? Data(contentsOf: fileURL) else { return [] }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return (try? decoder.decode([SavedGroove].self, from: data)) ?? []
        }
    }

    func save(_ grooves: [SavedGroove]) {
        queue.async { [fileURL] in
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            guard let data = try? encoder.encode(grooves) else { return }
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}

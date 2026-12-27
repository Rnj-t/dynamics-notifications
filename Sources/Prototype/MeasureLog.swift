import Foundation
import Noyau

/// Les temps mesurés, dans un fichier lisible par un tableur.
@MainActor
final class MeasureLog {
    static let standard = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/Dynamics Notifications/mesures.csv")

    let url: URL
    private(set) var measures: [Measure] = []

    init(url: URL) {
        self.url = url
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) { try? Data("\(Measure.header)\n".utf8).write(to: url) }
    }

    func add(_ measure: Measure, at date: Date) {
        measures.append(measure)
        guard let file = try? FileHandle(forWritingTo: url) else { return }
        defer { try? file.close() }
        _ = try? file.seekToEnd()
        try? file.write(contentsOf: Data("\(measure.line(at: date))\n".utf8))
    }
}

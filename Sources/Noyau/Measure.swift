import Foundation

/// Le temps mis par un code pour arriver. Ni le code, ni l'expéditeur, ni le texte n'y figurent.
public struct Measure: Equatable, Sendable {
    /// Comment l'app a su qu'il y avait un message.
    public enum Path: String, Sendable {
        /// Gmail ou macOS l'a signalé.
        case signal
        /// Trouvé par une vérification régulière ou après une reconnexion.
        case check = "vérification"
    }

    public let source: NoticeSource
    public let path: Path
    /// De l'arrivée du message à la notification. Peut être un peu négatif : les deux horloges diffèrent.
    public let total: TimeInterval
    /// Du signal à la notification : la seule part qui dépend de l'app.
    public let processing: TimeInterval

    public init(source: NoticeSource, path: Path, total: TimeInterval, processing: TimeInterval) {
        self.source = source
        self.path = path
        self.total = total
        self.processing = processing
    }

    public static let header = "date;source;détection;arrivée → notification (s);signal → notification (s)"

    public func line(at date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        return "\(formatter.string(from: date));\(source.rawValue);\(path.rawValue);\(Self.seconds(total, 1));\(Self.seconds(processing, 3))"
    }

    /// « Gmail : 4 codes, 2,1 s en général, 3,8 s au pire ».
    public static func summary(_ measures: [Measure], source: NoticeSource) -> String {
        let name = source == .gmail ? "Gmail" : "Messages"
        let times = measures.filter { $0.source == source }.map(\.total).sorted()
        guard let worst = times.last else { return "\(name) : aucun code mesuré" }
        let median = (times[(times.count - 1) / 2] + times[times.count / 2]) / 2
        return "\(name) : \(times.count) code\(times.count > 1 ? "s" : ""), \(seconds(median, 1)) s en général, \(seconds(worst, 1)) s au pire"
    }

    private static func seconds(_ value: TimeInterval, _ digits: Int) -> String {
        String(format: "%.\(digits)f", value).replacing(".", with: ",")
    }
}

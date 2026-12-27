import Foundation

/// Lit ce que l'app Messages enregistre dans « chat.db ». Apple ne documente pas ce format :
/// au moindre doute, rendre `nil` plutôt qu'un texte faux.
public enum MessageRecord {
    /// Le texte est dans la colonne « text » ou, le plus souvent, seulement dans « attributedBody ».
    public static func text(plain: String?, attributedBody: Data?) -> String? {
        if let plain, !plain.isEmpty { return plain }
        return attributedBody.flatMap(text(archived:))
    }

    /// « attributedBody » est une archive « streamtyped ». Après la classe NSString viennent « + », la longueur, puis le texte.
    static func text(archived data: Data) -> String? {
        let bytes = [UInt8](data)
        guard bytes.count > 13, bytes[2..<13].elementsEqual("streamtyped".utf8),
              let name = firstIndex(of: Array("NSString".utf8), in: bytes) else { return nil }
        let afterName = name + 8
        guard let plus = bytes[afterName..<min(bytes.count, afterName + 12)].firstIndex(of: 0x2B) else { return nil }
        var index = plus + 1
        guard index < bytes.count else { return nil }
        // Jusqu'à 127, la longueur tient sur un octet. Au-delà, 0x81 annonce deux octets et 0x82 quatre.
        var length = Int(bytes[index])
        index += 1
        if length >= 0x80 {
            let size = length == 0x81 ? 2 : length == 0x82 ? 4 : 0
            guard size > 0, index + size <= bytes.count else { return nil }
            length = (0..<size).reduce(0) { $0 | Int(bytes[index + $1]) << (8 * $1) }
            index += size
        }
        guard length > 0, length <= bytes.count - index else { return nil }
        return String(bytes: bytes[index..<index + length], encoding: .utf8)
    }

    /// Les dates comptent depuis 2001, en nanosecondes, ou en secondes dans les vieux messages.
    public static func date(_ raw: Int64) -> Date {
        let seconds = abs(raw) > 100_000_000_000 ? Double(raw) / 1_000_000_000 : Double(raw)
        return Date(timeIntervalSinceReferenceDate: seconds)
    }

    private static func firstIndex(of needle: [UInt8], in bytes: [UInt8]) -> Int? {
        guard bytes.count >= needle.count else { return nil }
        return (0...bytes.count - needle.count).first { bytes[$0..<$0 + needle.count].elementsEqual(needle) }
    }
}

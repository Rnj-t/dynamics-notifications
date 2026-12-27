import Foundation

/// La clé que Google donne à l'utilisateur pour son app : un identifiant et un secret.
public struct GoogleKey: Codable, Equatable, Sendable {
    public let clientID: String
    public let clientSecret: String

    public enum Failure: Error, Equatable, Sendable {
        /// Créée pour un site web : Google refuserait le retour vers ce Mac.
        case web
        case notAKey
    }

    /// Le fichier « client_secret_….json » téléchargé chez Google.
    public init(file: Data) throws {
        struct Client: Decodable {
            let id: String, secret: String
            enum CodingKeys: String, CodingKey { case id = "client_id", secret = "client_secret" }
        }
        struct File: Decodable { let installed: Client?, web: Client? }
        guard let file = try? JSONDecoder().decode(File.self, from: file) else { throw Failure.notAKey }
        guard let client = file.installed else { throw file.web == nil ? Failure.notAKey : Failure.web }
        guard let key = GoogleKey(id: client.id, secret: client.secret) else { throw Failure.notAKey }
        self = key
    }

    /// Saisie à la main : `nil` si une des deux valeurs ne peut pas être la bonne.
    public init?(id: String, secret: String) {
        let id = id.trimmingCharacters(in: .whitespacesAndNewlines), secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id.hasSuffix(".apps.googleusercontent.com"), !id.hasPrefix("."), !secret.isEmpty, !(id + secret).contains(where: \.isWhitespace) else { return nil }
        clientID = id
        clientSecret = secret
    }
}

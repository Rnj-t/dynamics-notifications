import Foundation

/// La connexion « Se connecter avec Google » d'une app de bureau : les adresses, les échanges et leurs réponses, sans le réseau.
public enum GoogleAuth {
    /// IMAP n'accepte que ce droit, qui couvre toute la boîte : https://developers.google.com/workspace/gmail/imap/xoauth2-protocol
    /// L'app ouvre pourtant la boîte en lecture seule. « email » sert à connaître l'adresse, qu'IMAP demande.
    static let mailScope = "https://mail.google.com/"
    static let scope = mailScope + " openid email"
    public static let tokenURL = URL(string: "https://oauth2.googleapis.com/token")!

    /// `challenge` : l'empreinte SHA-256 de `verifier`, en base64 pour adresses.
    public static func signInURL(clientID: String, redirect: String, state: String, challenge: String) -> URL {
        var parts = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        parts.queryItems = [
            URLQueryItem(name: "client_id", value: clientID), URLQueryItem(name: "redirect_uri", value: redirect),
            URLQueryItem(name: "response_type", value: "code"), URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "state", value: state), URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            // Sans « consent », Google ne redonne pas l'autorisation durable à une deuxième connexion.
            URLQueryItem(name: "access_type", value: "offline"), URLQueryItem(name: "prompt", value: "consent"),
        ]
        return parts.url!
    }

    public static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }

    public enum Callback: Equatable, Sendable { case code(String), refused(String), unrelated }

    /// La première ligne de ce que le navigateur envoie au Mac : « GET /?state=…&code=… HTTP/1.1 ».
    /// Sans le bon `state`, la demande ne vient pas de notre connexion : l'ignorer.
    public static func callback(requestLine: String, state: String) -> Callback {
        let words = requestLine.split(separator: " ")
        guard words.count == 3, words[0] == "GET", let items = URLComponents(string: String(words[1]))?.queryItems else { return .unrelated }
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { return .unrelated }
        if let code = value("code"), !code.isEmpty { return .code(code) }
        return .refused(value("error") ?? "réponse vide")
    }

    public static func exchangeBody(code: String, clientID: String, clientSecret: String, redirect: String, verifier: String) -> Data {
        form(["grant_type": "authorization_code", "code": code, "client_id": clientID, "client_secret": clientSecret,
              "redirect_uri": redirect, "code_verifier": verifier])
    }

    public static func refreshBody(refreshToken: String, clientID: String, clientSecret: String) -> Data {
        form(["grant_type": "refresh_token", "refresh_token": refreshToken, "client_id": clientID, "client_secret": clientSecret])
    }

    static func form(_ fields: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: "\0"..."\u{7F}"))
        allowed.insert(charactersIn: "-._~")
        return Data(fields.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&").utf8)
    }

    public struct Tokens: Decodable, Sendable {
        public let accessToken: String
        public let expiresIn: Double
        public let refreshToken: String?
        let idToken: String?
        let scope: String?
        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token", expiresIn = "expires_in", refreshToken = "refresh_token", idToken = "id_token", scope
        }

        /// Google peut laisser décocher un droit : sans celui-ci, l'app ne lirait rien.
        public var allowsMail: Bool { scope.map { $0.split(separator: " ").contains { $0 == GoogleAuth.mailScope } } ?? true }

        /// Reçu directement de Google en HTTPS : la signature n'apporterait rien de plus ici.
        public var email: String? {
            guard let parts = idToken?.split(separator: "."), parts.count == 3 else { return nil }
            var payload = parts[1].replacing("-", with: "+").replacing("_", with: "/")
            payload += String(repeating: "=", count: (4 - payload.count % 4) % 4)
            struct Claims: Decodable { let email: String? }
            return Data(base64Encoded: String(payload)).flatMap { try? JSONDecoder().decode(Claims.self, from: $0).email }
        }
    }

    /// Le motif d'un refus, par exemple « invalid_grant » quand l'autorisation a été retirée.
    public static func errorCode(_ data: Data) -> String? {
        struct Failure: Decodable { let error: String }
        return try? JSONDecoder().decode(Failure.self, from: data).error
    }

    /// Un mail prêt à envoyer à soi-même, avec un code d'essai, dans le bon compte.
    public static func trialMailURL(email: String) -> URL {
        var parts = URLComponents(string: "https://mail.google.com/mail/")!
        parts.queryItems = [("authuser", email), ("view", "cm"), ("fs", "1"), ("to", email), ("su", trialSubject), ("body", trialBody)]
            .map { URLQueryItem(name: $0.0, value: $0.1) }
        // « + » est permis dans une adresse, mais une page web le lit comme une espace.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacing("+", with: "%2B")
        return parts.url!
    }

    static let trialSubject = "Essai de Dynamics Notifications", trialBody = "Votre code est 482913"

    /// Ce que Gmail attend après « AUTHENTICATE XOAUTH2 ».
    public static func imapResponse(email: String, accessToken: String) -> String {
        Data("user=\(email)\u{1}auth=Bearer \(accessToken)\u{1}\u{1}".utf8).base64EncodedString()
    }
}

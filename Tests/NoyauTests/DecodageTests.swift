import Foundation
import Testing
@testable import Noyau

@Suite struct ImapTests {
    private func read(_ text: String, by size: Int) throws -> [ImapResponse] {
        var reader = ImapReader(), result: [ImapResponse] = []
        let bytes = Array(text.utf8)
        for start in stride(from: 0, to: bytes.count, by: size) {
            reader.append(Data(bytes[start..<min(bytes.count, start + size)]))
            while let response = try reader.next() { result.append(response) }
        }
        return result
    }

    @Test(arguments: [1, 7, 10_000])
    func decoupage(size: Int) throws {
        let mail = "Subject: a\r\n\r\n* 9 EXISTS\r\na2 OK"
        let responses = try read("+ idling\r\n* 23 EXISTS\r\n* 23 FETCH (UID 4827 INTERNALDATE \"27-Dec-2026 01:02:03 +0100\" BODY[]<0> {\(mail.utf8.count)}\r\n\(mail))\r\na2 OK Success\r\n", by: size)
        #expect(responses.count == 4)
        #expect(responses[0].isContinuation)
        #expect(responses[1].exists == 23)
        #expect(responses[2].exists == nil)
        #expect(responses[2].fetched == FetchedMail(uid: 4827, receivedAt: Date(timeIntervalSince1970: 1_798_329_723), content: Data(mail.utf8)))
        #expect(responses[3].status(of: "a2") == "OK")
        #expect(responses[3].status(of: "a3") == nil)
    }

    @Test func ouverture() throws {
        let responses = try read("* OK [UIDVALIDITY 7] UIDs valid.\r\n* OK [UIDNEXT 4828] Predicted next UID.\r\n* BYE Session expired\r\n", by: 50)
        #expect(responses[0].uidValidity == 7)
        #expect(responses[1].uidNext == 4828)
        #expect(responses[2].isBye)
    }

    @Test func dates() {
        #expect(ImapResponse.date(" 7-Dec-2026 01:02:03 +0000") == Date(timeIntervalSince1970: 1_796_605_323))
    }

    @Test func tailleExcessive() {
        #expect(throws: ImapError.tooLong) { try read("* 1 FETCH (BODY[] {99999999999999999999999}\r\n", by: 100) }
        #expect(throws: ImapError.tooLong) { try read("* 1 FETCH (BODY[] {999999999}\r\n", by: 100) }
    }
}

@Suite struct MailTests {
    private func mail(_ lines: String...) -> MailMessage { MailMessage(Data(lines.joined(separator: "\r\n").utf8)) }

    @Test func texteSeul() {
        let message = mail("From: \"Exemple\" <no-reply@exemple.fr>", "Subject: Connexion", "", "Votre code est 482913.")
        #expect(message.sender == "Exemple")
        #expect(message.detectCode()?.value == "482913")
    }

    @Test func codeDansLObjet() {
        let message = mail("from: no-reply@exemple.fr", "subject: =?UTF-8?Q?482913_est_votre_code_de_v=C3=A9ri?=", " =?UTF-8?Q?fication?=", "", "Bonjour")
        #expect(message.sender == "exemple.fr")
        #expect(message.subject == "482913 est votre code de vérification")
        #expect(message.detectCode()?.value == "482913")
    }

    @Test func caractereACheval() {
        // « é » s'écrit sur deux octets, un dans chaque mot encodé.
        #expect(MailMessage.decodeWords("=?utf-8?Q?caf=C3?= =?utf-8?Q?=A9?= ok") == "café ok")
        #expect(MailMessage.decodeWords("=?iso-8859-1?Q?caf=E9?=") == "café")
    }

    @Test func plusieursParties() {
        let html = Data("<html><head><title>Code 111111</title><style>.code{width:600px}</style></head><body><p>Votre code&nbsp;:</p><table><tr><td><b>482&#8239;913</b></td></tr></table></body></html>".utf8).base64EncodedString()
        let message = mail("From: Exemple <a@exemple.fr>", "Subject: Connexion", "Content-Type: multipart/mixed; boundary=\"ext\"", "",
                           "--ext", "Content-Type: multipart/alternative;", "\tboundary=ext-in", "",
                           "--ext-in", "Content-Type: text/plain; charset=utf-8", "", "Affichez ce mail en HTML.",
                           "--ext-in", "Content-Type: text/html; charset=\"UTF-8\"", "Content-Transfer-Encoding: base64", "", html, "--ext-in--",
                           "--ext", "Content-Type: text/plain", "Content-Disposition: attachment; filename=a.txt", "", "Code : 999999", "--ext--")
        #expect(message.bodies.count == 2)
        #expect(message.detectCode()?.value == "482913")
        #expect(!message.bodies.joined().contains("999999"))
    }

    @Test func quotedPrintable() {
        let message = mail("Subject: Connexion", "Content-Type: text/html; charset=windows-1252", "Content-Transfer-Encoding: quoted-printable", "",
                           "<p>Votre code de v=E9rification est <b>48=", "2913</b></p>")
        #expect(message.bodies == ["Votre code de vérification est 482913"])
    }

    @Test func mailCoupe() {
        let whole = Data("Subject: Code\r\nContent-Type: multipart/alternative; boundary=b\r\n\r\n--b\r\nContent-Type: text/html\r\nContent-Transfer-Encoding: base64\r\n\r\n".utf8)
            + Data(Data("<p>Votre code est 482913</p><p>é suite</p>".utf8).base64EncodedString().utf8)
        for size in 0...whole.count { _ = MailMessage(whole.prefix(size)) }
        #expect(MailMessage(whole.dropLast(9)).detectCode()?.value == "482913")
    }

    @Test func html() {
        #expect(MailMessage.strip("<p>A&amp;B</p>\n<!-- 1234 --><div>x &lt; y&zwnj;</div>") == "A&B\nx < y")
        #expect(MailMessage.strip("1 < 2 <STYLE>a{}</p></STYLE ><H1>Titre</H1>") == "1 < 2\nTitre")
        #expect(MailMessage.strip("a &inconnu; &#x110000; b") == "a &inconnu; &#x110000; b")
    }

    @Test(arguments: ["<div style=\"a\"><!-- x --><td>Code 12 &nbsp;", "<!-- ", "<style>", "<", "< a", "&#1", "--b\r\n", "code 1234 "])
    func mailsPieges(piece: String) {
        let start = Date()
        _ = mail("Subject: Offres", "Content-Type: text/html", "", String(repeating: piece, count: 131_072 / piece.utf8.count)).detectCode()
        #expect(Date().timeIntervalSince(start) < 5)
    }
}

@Suite struct GoogleTests {
    @Test func retourDuNavigateur() {
        #expect(GoogleAuth.callback(requestLine: "GET /?state=abc&code=4%2F0Ab&scope=x HTTP/1.1", state: "abc") == .code("4/0Ab"))
        #expect(GoogleAuth.callback(requestLine: "GET /?state=abc&error=access_denied HTTP/1.1", state: "abc") == .refused("access_denied"))
        #expect(GoogleAuth.callback(requestLine: "GET /?state=autre&code=x HTTP/1.1", state: "abc") == .unrelated)
        #expect(GoogleAuth.callback(requestLine: "GET /favicon.ico HTTP/1.1", state: "abc") == .unrelated)
        #expect(GoogleAuth.callback(requestLine: "", state: "abc") == .unrelated)
    }

    @Test func adresse() {
        let url = GoogleAuth.signInURL(clientID: "id", redirect: "http://127.0.0.1:5000", state: "s", challenge: "c").absoluteString
        #expect(url.hasPrefix("https://accounts.google.com/"))
        #expect(url.contains("code_challenge_method=S256"))
        #expect(url.contains("https://mail.google.com/"))
    }

    @Test func formulaire() {
        #expect(String(decoding: GoogleAuth.form(["b": "4/0 é+&=", "a": "x_y-z"]), as: UTF8.self) == "a=x_y-z&b=4%2F0%20%C3%A9%2B%26%3D")
    }

    @Test func cle() throws {
        let id = "1-a.apps.googleusercontent.com"
        func read(_ text: String) throws -> GoogleKey { try GoogleKey(file: Data(text.utf8)) }
        let key = try read(#"{"installed":{"client_id":"\#(id)","project_id":"x","client_secret":"s","redirect_uris":["http://localhost"]}}"#)
        #expect(key.clientID == id && key.clientSecret == "s")
        #expect(throws: GoogleKey.Failure.web) { try read(#"{"web":{"client_id":"\#(id)","client_secret":"s"}}"#) }
        for text in ["", "[]", "{}", #"{"installed":{}}"#, #"{"installed":{"client_id":"autre","client_secret":"s"}}"#] {
            #expect(throws: GoogleKey.Failure.notAKey) { try read(text) }
        }
        #expect(GoogleKey(id: " \(id)\n", secret: " s ") == key)
        #expect(GoogleKey(id: id, secret: " ") == nil)
        #expect(GoogleKey(id: ".apps.googleusercontent.com", secret: "s") == nil)
    }

    @Test func droitDecoche() throws {
        func allows(_ scope: String) throws -> Bool {
            try JSONDecoder().decode(GoogleAuth.Tokens.self, from: Data(#"{"access_token":"t","expires_in":1\#(scope)}"#.utf8)).allowsMail
        }
        #expect(try allows(#","scope":"openid https://mail.google.com/ email""#))
        #expect(try !allows(#","scope":"openid email""#))
        #expect(try allows(""), "sans précision, Google a tout accordé")
    }

    @Test func mailDEssai() {
        let url = GoogleAuth.trialMailURL(email: "moi+codes@exemple.fr").absoluteString
        #expect(url.hasPrefix("https://mail.google.com/mail/?authuser=moi%2Bcodes@exemple.fr&"))
        #expect(CodeDetector.detect(in: GoogleAuth.trialSubject + "\n" + GoogleAuth.trialBody)?.value == "482913")
    }

    @Test func jetons() throws {
        let claims = GoogleAuth.base64URL(Data(#"{"email":"moi@exemple.fr"}"#.utf8))
        let tokens = try JSONDecoder().decode(GoogleAuth.Tokens.self, from: Data(#"{"access_token":"t","expires_in":3599,"id_token":"a.\#(claims).c"}"#.utf8))
        #expect(tokens.email == "moi@exemple.fr")
        #expect(tokens.refreshToken == nil)
        #expect(GoogleAuth.errorCode(Data(#"{"error":"invalid_grant","error_description":"x"}"#.utf8)) == "invalid_grant")
        #expect(Data(base64Encoded: GoogleAuth.imapResponse(email: "a@b.c", accessToken: "t")) == Data("user=a@b.c\u{1}auth=Bearer t\u{1}\u{1}".utf8))
    }
}

@Suite struct MeasureTests {
    @Test func resume() {
        let measures = [1.0, 9.0, 2.0, 3.0].map { Measure(source: .gmail, path: .signal, total: $0, processing: 0.25) }
        #expect(Measure.summary(measures, source: .gmail) == "Gmail : 4 codes, 2,5 s en général, 9,0 s au pire")
        #expect(Measure.summary(measures, source: .messages) == "Messages : aucun code mesuré")
        #expect(measures[0].line(at: Date(timeIntervalSince1970: 0)) == "1970-01-01T00:00:00Z;gmail;signal;1,0;0,250")
    }
}

@Suite struct LogoTests {
    private func domain(_ from: String, _ results: String) -> String? {
        MailMessage(Data("Authentication-Results: \(results)\r\nAuthentication-Results: mx.google.com; dmarc=pass header.from=banque.exemple\r\nFrom: \(from)\r\n\r\nBonjour".utf8)).senderDomain
    }

    @Test func domaineAuthentifie() {
        let good = "mx.google.com;\r\n dkim=pass header.i=@exemple.fr;\r\n dmarc=pass (p=REJECT sp=REJECT dis=NONE) header.from=exemple.fr"
        #expect(domain("Exemple <a@Exemple.fr>", good) == "exemple.fr")
        #expect(domain("a@exemple.fr", good) == "exemple.fr")
        #expect(domain("Exemple <a@mail.exemple.fr>", good) == "mail.exemple.fr")
        #expect(domain("Exemple <a@fauxexemple.fr>", good) == nil)
        #expect(domain("\"a@exemple.fr\" <x@autre.fr>", good) == nil)
    }

    @Test func domaineRefuse() {
        let from = "Banque <a@banque.exemple>"
        #expect(domain(from, "mx.google.com; dmarc=fail (p=NONE) header.from=banque.exemple") == nil, "seul le premier en-tête compte")
        #expect(domain(from, "mx.google.com; spf=pass smtp.mailfrom=a@banque.exemple") == nil)
        #expect(domain(from, "faux.exemple; dmarc=pass header.from=banque.exemple") == nil)
        // L'adresse d'envoi, recopiée par Gmail, est choisie par l'expéditeur.
        #expect(domain(from, "mx.google.com; spf=pass (domain of x; dmarc=pass header.from=banque.exemple; y) smtp.mailfrom=\"; dmarc=pass header.from=banque.exemple; \"@faux.exemple") == nil)
        #expect(domain(from, "mx.google.com; spf=pass (a) ; dmarc=pass header.from=banque.exemple (b); dmarc=fail header.from=banque.exemple") == nil)
    }

    @Test func nomsDuDNS() {
        #expect(Bimi.names(for: "mail.exemple.fr") == ["default._bimi.mail.exemple.fr", "default._bimi.exemple.fr"])
        #expect(Bimi.names(for: "a.b.c.d.exemple.fr").count == 3)
        #expect(Bimi.names(for: "local").isEmpty)
    }

    @Test func reponsesDuDNS() {
        let url = URL(string: "https://exemple.fr/logo.svg")!
        #expect(Bimi.answer(["v=spf1 -all", "v=BIMI1; l=https://exemple.fr/logo.svg; a=https://exemple.fr/logo.pem"]) == .logo(url))
        #expect(Bimi.answer(["v=BIMI1;l=https://exemple.fr/logo.svg;a="]) == .logo(url))
        #expect(Bimi.answer(["v=BIMI1; l=; a="]) == .declined)
        #expect(Bimi.answer(["v=BIMI1; l=http://exemple.fr/logo.svg"]) == .declined)
        #expect(Bimi.answer(["v=BIMI1; l=file:///etc/passwd"]) == .declined)
        #expect(Bimi.answer([]) == .absent)
        #expect(Bimi.text([3, 0x76, 0x3D, 0x42, 2, 0x49, 0x4D]) == "v=BIM")
        #expect(Bimi.text([9, 0x76]) == "v")
        #expect(Bimi.text([]) == "")
    }

    @Test func initiale() {
        func notice(_ sender: String) -> CodeNotice { CodeNotice(id: "a", code: DetectedCode(value: "1"), sender: sender, source: .gmail, receivedAt: .distantPast) }
        #expect(notice("« écran »").senderInitial == "É")
        #expect(notice("").senderInitial == "?")
        #expect(notice("Exemple").senderColor(among: 8) == notice("Exemple").senderColor(among: 8))
        #expect((0..<8).contains(notice("Une très longue enseigne d’exemple").senderColor(among: 8)))
    }
}

#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import Testing
@testable import Noyau

@Suite struct DetectionTests {
    @Test(arguments: [
        ("Votre code de vérification est 482913. Il expire dans 10 minutes.", "482913"),
        ("Your verification code is: 482 913", "482913"),
        ("G-482913 is your Google verification code.", "482913"),
        ("482913 est votre code de connexion Doctolib.", "482913"),
        ("Bonjour,\n\nVoici ton code à usage unique :\n\n  4821  \n\nNe le partage pas.\n© 2026 Exemple SAS, 75011 Paris", "4821"),
        ("Paiement de 1234 € chez EXEMPLE. Code : 567890. Ne le donnez à personne.", "567890"),
        ("Carte se terminant par 4417 : votre code est 902144", "902144"),
        ("Ihr Bestätigungscode lautet 73920418", "73920418"),
        ("Your login code: ABC-123", "ABC-123"),
        ("Votre code est X7K2P9", "X7K2P9"),
        ("Code 482913. STOP au 36179", "482913"),
        ("Votre code : 2026", "2026"),
        ("Votre code\u{A0}:\u{A0}482\u{202F}913", "482913"),
        ("Ton code est 48291. Lien : https://exemple.fr/code/999999", "48291"),
        ("Si tu n'as pas demandé ce code, appelle le 01 23 45 67 89. Code : 118822", "118822"),
        // Majuscules et minuscules mêlées, lettres seules, et quatre chiffres qui ressemblent à une année.
        ("Pour confirmer ton adresse, saisis ce code de vérification :\n\nqx4TRb\n\nExemple", "qx4TRb"),
        ("Votre code de connexion est RKZTVD", "RKZTVD"),
        ("Your sign-in code\n\nBXKQWT\n\nExample", "BXKQWT"),
        ("Voici ton code de vérification\n\n1987\n\n© 2026 Exemple", "1987"),
        ("Votre code de vérification est 2031.", "2031"),
        ("Votre code de vérification est WXYZ12", "WXYZ12"),
        // Le compte où l'on se connecte n'est pas un numéro de compte.
        ("Saisissez le code suivant pour vous connecter à votre compte\nExemple\n\n482913\n\nIl s'agit d'un code à usage unique", "482913"),
        ("Saisissez le code suivant pour vous connecter à votre compte Exemple\n482913\nIl s'agit d'un code de vérification", "482913"),
        ("Use this code to sign in to your account at Example\n\n7412\n", "7412"),
        ("Votre code pour valider le paiement par carte Exemple\n482913\nPour votre sécurité, ne le partagez pas", "482913"),
        // Une mention commerciale en bas d'un vrai mail de connexion.
        ("482913 est votre code de sécurité\nIl est valable 15 minutes.\nLivraison gratuite dès 10 €", "482913"),
        ("Votre code de connexion : 7412\n\n-10 % sur votre prochaine commande", "7412"),
        ("Votre code de vérification est qx4TRb\nProfitez de nos offres", "qx4TRb"),
        // Les formats varient.
        ("Votre code de connexion : 48 29 13", "482913"),
        ("Votre code de vérification\n\n4 8 2 9 1 3\n\nExemple", "482913"),
        ("Your security code is 482 913 756", "482913756"),
        ("Votre code de vérification est 4829137560", "4829137560"),
        ("Votre code de connexion : a7k2", "a7k2"),
        ("Your confirmation code\n\nBXK-QWT\n\nExample", "BXK-QWT"),
        ("Votre code d’accès : X7K2P-9QW4R. Connexion à Exemple", "X7K2P-9QW4R"),
        // Le mot suivant est collé au code.
        ("Nous avons reçu une demande de confirmation de votre compte. Entrez ce code :482913Ne partagez ce code avec personne.", "482913"),
        // « Code de vérification » est loin du code, et coupé par un retour à la ligne, dans un mail qui parle d'offres.
        ("Pour finaliser votre connexion, entrez votre code de\nvérification dans l’appli Exemple. Une fois chose faite,\nvous pourrez profiter de tout ce que le club Exemple peut vous\noffrir. Voici votre code:\n482913 Gagnez 200 points et -10 %", "482913"),
        // Une précaution suffit, même dans un mail commercial.
        ("Voici votre code :\n7412\nIl expire dans 10 minutes.\nLivraison offerte", "7412"),
        ("Votre code : 482913\nSi vous n'êtes pas à l'origine de cette demande, ignorez ce mail. -10 % dès demain", "482913"),
        ("Your code is 7412. Never share it. Free shipping today", "7412"),
        // Le numéro du modèle de mail, en haut, n'est pas le code.
        ("Votre code de sécurité ( )\n\n4127\n\nMadame, Monsieur,\n\nVoici le code de sécurité à communiquer à votre conseiller, afin de vérifier l'adresse e-mail de votre compte Exemple.\n\nLe code est valide jusqu'à 18h30, ce lundi 5 octobre 2026.\n\n\n482913\n\nSi vous n'êtes pas à l'origine de cette modification, contactez-nous.", "482913"),
        // Loin dans un long mail.
        (String(repeating: "Des nouvelles de la semaine. ", count: 300) + "Votre code de connexion : 482913", "482913"),
    ])
    func trouve(message: String, expected: String) {
        #expect(CodeDetector.detect(in: message)?.value == expected)
    }

    @Test(arguments: [
        "On se voit à 1830 devant le 4500 ?",
        "Votre commande 48291377 est expédiée.",
        "Profitez de -20 % avec le code promo ETE2026 !",
        "Use promo code SAVE2026 at checkout",
        "Code postal 75011, 3e étage",
        "Le code de la porte a changé, je t'appelle au 06 12 34 56 78",
        "Your code review for order 482913 is ready",
        "Virement de 1 234 567 € reçu, code en pièce jointe",
        "Lis https://exemple.fr/code/482913",
        "Nouveau code de conduite, version du 12/03/2026",
        "Merci ! © 2026 Exemple. Un code vous sera envoyé.",
        "Votre code CADEAU22 expire ce soir",
        "Dernier jour : -20 % avec le code HIVER15. Confirmez votre panier !",
        "Your code WELCOME10 is waiting. Free shipping today",
        "Le code source de Example7 est en ligne",
        "Pour ta sécurité, un code de connexion te sera demandé.\n\nCONTINUER\n\nExemple",
        "Un code de vérification a été envoyé sur ton iPhone15",
        "Votre code de connexion arrive par SMS. Votre numéro de compte client\n482913",
        "Votre code de connexion arrive par SMS. Votre compte :\n482913",
        "Votre code de connexion arrive par SMS. Votre commande Exemple\n482913",
        // Codes promo, de toutes les formes.
        "-10 %* suppl. avec le code AB2027\nIl vous reste quelques jours",
        "-20 % sur une sélection | Code : XY26\nMEUBLES",
        "7,50 € de réduction\n\nAvec le code 31415 dès 2 offres",
        "-15 % avec le code 482913. Connectez-vous à votre espace. Paiement sécurisé",
        "10 % supplémentaires avec le code : FOLIEDEC26\nConfirmez votre panier",
        "-20 % avec le code 31415, valable 30 jours. Ne manquez pas nos offres",
        "Un code de connexion te sera demandé à : 10h30",
        "Un code de vérification sera envoyé au 06 12 34 56 78",
        "Un code de vérification sera envoyé au 0612345678",
        "",
    ])
    func ignore(message: String) {
        #expect(CodeDetector.detect(in: message)?.value == nil)
    }

    @Test func codeLieAUnSite() {
        let code = CodeDetector.detect(in: "Votre code Exemple est 482913.\n\n@Exemple.fr #482913")
        #expect(code?.value == "482913")
        #expect(code?.domain == "exemple.fr")
    }

    @Test func duree() {
        #expect(CodeDetector.detect(in: "Code : 482913, valable 5 min")?.validMinutes == 5)
        #expect(CodeDetector.detect(in: "Code : 482913")?.validMinutes == nil)
        #expect(CodeDetector.detect(in: "Code: 482913. It expires in 1 hour.")?.validMinutes == 60)
        #expect(CodeDetector.detect(in: "Code : 482913, valable pendant une heure")?.validMinutes == 60)
        #expect(CodeDetector.detect(in: "Code : 482913, demandé vers 1 h 30")?.validMinutes == nil)
        #expect(CodeDetector.detect(in: "Code: 482913. It expires in 24 hours.")?.validMinutes == nil)
    }

    @Test func tempsRestant() {
        let notice = sample("a", minutes: 10)
        #expect(notice.countdown(at: t0 + 19) == "09:41")
        #expect(notice.countdown(at: t0) == "10:00")
        #expect(notice.countdown(at: t0 + 601) == "00:00")
        #expect(notice.minutesLeft(at: t0 + 19) == 10)
        #expect(notice.remainingShare(at: t0 + 300) == 0.5)
        #expect([0, 299, 300, 479, 480].map { notice.pulsePeriod(at: t0 + $0) } == [3, 3, 1.8, 1.8, 1])
        #expect([0, 479, 480, 600].map { notice.isAlmostOver(at: t0 + $0) } == [false, false, true, true])
        // Les mêmes parts pour un code plus court ou plus long.
        let short = sample("c", minutes: 5), long = sample("d", minutes: 30)
        #expect([149, 150, 239, 240].map { short.pulsePeriod(at: t0 + $0) } == [3, 1.8, 1.8, 1])
        #expect([239, 240].map { short.isAlmostOver(at: t0 + $0) } == [false, true])
        #expect([899, 900, 1439, 1440].map { long.pulsePeriod(at: t0 + $0) } == [3, 1.8, 1.8, 1])
        #expect([1439, 1440].map { long.isAlmostOver(at: t0 + $0) } == [false, true])
        #expect(notice.hasKnownExpiry && !sample("b").hasKnownExpiry)
    }

    @Test func affichage() {
        #expect(DetectedCode(value: "482913").display == "482 913")
        #expect(DetectedCode(value: "48291377").display == "4829 1377")
        #expect(DetectedCode(value: "4821").display == "4821")
        #expect(DetectedCode(value: "ABC123").display == "ABC123")
    }

    @Test func jamaisDansLeJournal() {
        let notice = sample("a")
        var written = "\(notice) \(notice.code) \(String(reflecting: notice))"
        dump(notice, to: &written)
        #expect(!written.contains("482913"))
    }

    @Test func longMessage() {
        let start = Date()
        _ = CodeDetector.detect(in: String(repeating: "code 1234 5678 commande 99 ", count: 50_000))
        #expect(Date().timeIntervalSince(start) < 5)
    }
}

@Suite struct MessagesTests {
    /// Une archive comme celles de Messages, reconstituée : l'en-tête, la classe, la longueur, le texte, puis la suite.
    private func archive(_ text: String, length: [UInt8]? = nil) -> Data {
        let utf8 = Array(text.utf8)
        let size: [UInt8] = length ?? (utf8.count < 0x80 ? [UInt8(utf8.count)] : [0x81, UInt8(utf8.count & 0xFF), UInt8(utf8.count >> 8)])
        var bytes: [UInt8] = [0x04, 0x0B]
        bytes += Array("streamtyped".utf8) + [0x81, 0xE8, 0x03, 0x84, 0x01, 0x40, 0x84, 0x84, 0x84, 0x12]
        bytes += Array("NSAttributedString".utf8) + [0x00, 0x84, 0x84, 0x08]
        bytes += Array("NSObject".utf8) + [0x00, 0x85, 0x92, 0x84, 0x84, 0x84, 0x08]
        bytes += Array("NSString".utf8) + [0x01, 0x94, 0x84, 0x01, 0x2B]
        bytes += size
        bytes += utf8
        bytes += [0x86, 0x84, 0x02, 0x69, 0x49]
        return Data(bytes)
    }

    @Test func archives() {
        #expect(MessageRecord.text(plain: nil, attributedBody: archive("Code : 482913 é")) == "Code : 482913 é")
        let long = String(repeating: "Très long. ", count: 60)
        #expect(MessageRecord.text(plain: "", attributedBody: archive(long)) == long)
        #expect(MessageRecord.text(plain: "Texte simple", attributedBody: archive("Autre")) == "Texte simple")
    }

    @Test func archivesAbimees() {
        #expect(MessageRecord.text(plain: nil, attributedBody: nil) == nil)
        #expect(MessageRecord.text(archived: Data()) == nil)
        #expect(MessageRecord.text(archived: Data("streamtyped".utf8)) == nil)
        #expect(MessageRecord.text(archived: archive("court", length: [0x7F])) == nil)
        #expect(MessageRecord.text(archived: archive("court", length: [0x82, 0xFF, 0xFF, 0xFF, 0xFF])) == nil)
        let whole = archive("Code : 482913")
        for size in 0..<whole.count { _ = MessageRecord.text(archived: whole.prefix(size)) }
        // Une tranche de Data ne commence pas à zéro.
        #expect(MessageRecord.text(archived: (Data([1, 2]) + whole).dropFirst(2)) == "Code : 482913")
    }

    @Test func dates() {
        #expect(MessageRecord.date(700_000_000_000_000_000) == Date(timeIntervalSinceReferenceDate: 700_000_000))
        #expect(MessageRecord.date(400_000_000) == Date(timeIntervalSinceReferenceDate: 400_000_000))
    }
}

private let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)
private func sample(_ id: String, _ value: String = "482913", at offset: TimeInterval = 0, minutes: Int? = nil) -> CodeNotice {
    CodeNotice(id: id, code: DetectedCode(value: value, validMinutes: minutes), sender: "Exemple", source: .messages, receivedAt: t0 + offset)
}

private extension Island {
    var notch: Phase { phase(isAttached: true) }
    var drops: Phase { phase(isAttached: false) }
}

@Suite struct IslandTests {
    @Test func parcours() {
        var island = Island()
        #expect(island.notch == .idle && island.drops == .idle && island.isIdle)
        #expect(island.nextChange == nil)
        let shown = island.receive(sample("a"), now: t0)
        #expect(shown)
        #expect(island.notch == .expanded([sample("a")], mark: nil))
        #expect(island.nextChange == t0 + 6)
        island.advance(to: t0 + 6)
        #expect(island.notch == .compact([sample("a")], isCopied: false))
        #expect(island.nextChange == t0 + 600)
        let copied = island.copy(id: "a", staysOpen: false, now: t0 + 10)
        #expect(copied?.code.value == "482913")
        #expect(!island.isIdle, "la confirmation reste à montrer")
        island.advance(to: t0 + 13)
        #expect(island.notch == .idle && island.isIdle)
        let again = island.receive(sample("a"), now: t0 + 14)
        #expect(!again, "un code copié ne revient pas")
    }

    @Test func copieEtapeParEtape() {
        let a = sample("a", "111111"), b = sample("b", "222222", at: 1)
        var island = Island()
        island.receive(a, now: t0)
        island.receive(b, now: t0 + 1)
        let start = t0 + 2
        _ = island.copy(id: "a", staysOpen: false, now: start)
        let tracing = Island.Phase.expanded([b, a], mark: .init(id: "a", isConfirmed: false))
        let confirmed = Island.Phase.expanded([b, a], mark: .init(id: "a", isConfirmed: true))
        let rest = Island.Phase.compact([b], isCopied: false)
        let steps: [(TimeInterval, notch: Island.Phase, drops: Island.Phase)] = [
            (0, tracing, tracing), (0.61, confirmed, confirmed), (1.36, .returning(a), confirmed),
            (1.81, .returning(a), rest), (2.01, .checked(a), rest), (2.71, rest, rest),
        ]
        for step in steps {
            island.advance(to: start + step.0)
            #expect(island.notch == step.notch, "encoche, \(step.0) s")
            #expect(island.drops == step.drops, "gouttes, \(step.0) s")
        }
    }

    @Test func rappelsPendantUneCopie() {
        var island = Island()
        island.receive(sample("a"), now: t0)
        _ = island.copy(id: "a", staysOpen: false, now: t0)
        var times: [Double] = []
        while let next = island.nextChange, times.count < 20 {
            times.append((next.timeIntervalSince(t0) * 100).rounded() / 100)
            island.advance(to: next + 0.02)
        }
        #expect(times == [0.6, 1.35, 1.8, 2, 2.7])
        #expect(island.isIdle)
    }

    @Test func deuxCopiesALaSuite() {
        let a = sample("a", "111111"), b = sample("b", "222222", at: 1)
        var island = Island()
        island.receive(a, now: t0)
        island.receive(b, now: t0 + 1)
        island.hover(true, now: t0 + 2)
        _ = island.copy(id: "b", staysOpen: true, now: t0 + 2)
        island.advance(to: t0 + 4)
        #expect(island.drops == .expanded([a], mark: nil), "reste ouvert sous le pointeur")
        island.hover(false, now: t0 + 5)
        island.advance(to: t0 + 5.7)
        #expect(island.drops == .compact([a], isCopied: false))
        // Un second clic pendant la première copie compte aussi.
        island = Island()
        island.receive(a, now: t0)
        island.receive(b, now: t0 + 1)
        _ = island.copy(id: "b", staysOpen: true, now: t0 + 2)
        #expect(island.copy(id: "a", staysOpen: true, now: t0 + 3) == a)
        #expect(island.drops == .expanded([a], mark: .init(id: "a", isConfirmed: false)))
        island.advance(to: t0 + 6)
        #expect(island.isIdle)
    }

    @Test func copieSansPointeur() {
        var island = Island()
        island.receive(sample("a", "111111"), now: t0)
        island.receive(sample("b", "222222", at: 1), now: t0 + 1)
        _ = island.copy(id: "b", staysOpen: true, now: t0 + 2)
        island.advance(to: t0 + 3.9)
        #expect(island.drops == .compact([sample("a", "111111")], isCopied: false))
    }

    @Test func codeRecuPendantUneCopie() {
        var island = Island()
        island.receive(sample("a", "111111"), now: t0)
        _ = island.copy(id: "a", staysOpen: false, now: t0 + 1)
        island.receive(sample("b", "222222", at: 1), now: t0 + 1.5)
        #expect(island.notch == .expanded([sample("b", "222222", at: 1)], mark: nil))
    }

    @Test func expiration() {
        var island = Island()
        island.receive(sample("a", minutes: 1), now: t0)
        island.advance(to: t0 + 60)
        #expect(island.notch == .idle)
        let old = island.receive(sample("b", at: -3600), now: t0)
        #expect(!old, "un vieux message, au réveil du Mac")
    }

    @Test func survol() {
        var island = Island()
        island.receive(sample("a"), now: t0)
        island.hover(true, now: t0 + 1)
        island.advance(to: t0 + 60)
        #expect(island.notch == .expanded([sample("a")], mark: nil), "reste ouvert sous le pointeur")
        island.hover(false, now: t0 + 60)
        island.advance(to: t0 + 61)
        #expect(island.notch == .compact([sample("a")], isCopied: false))
        island.hover(true, now: t0 + 70)
        #expect(island.notch == .expanded([sample("a")], mark: nil))
    }

    @Test func survolDUneEncocheVide() {
        var island = Island()
        island.hover(true, now: t0)
        #expect(island.notch == .idle)
    }

    @Test func plusieurs() {
        var island = Island()
        for (index, value) in ["111111", "222222", "333333", "444444"].enumerated() {
            island.receive(sample("\(index)", value, at: Double(index)), now: t0 + Double(index))
        }
        #expect(island.notices.map(\.id) == ["3", "2", "1"])
        island.receive(sample("renvoi", "444444", at: 5), now: t0 + 5)
        #expect(island.notices.map(\.id) == ["renvoi", "2", "1"])
        _ = island.copy(id: "renvoi", staysOpen: false, now: t0 + 6)
        #expect(island.notices.map(\.id) == ["2", "1"])
    }

    @Test func copieAutomatique() {
        var island = Island()
        island.receive(sample("a"), now: t0)
        island.confirm(id: "a", now: t0)
        #expect(island.notch == .expanded([sample("a")], mark: nil), "le temps de voir le code")
        island.advance(to: t0 + 0.51)
        #expect(island.notch == .expanded([sample("a")], mark: .init(id: "a", isConfirmed: false)))
        island.advance(to: t0 + 1.21)
        #expect(island.notch == .expanded([sample("a")], mark: .init(id: "a", isConfirmed: true)), "le code reste affiché")
        island.advance(to: t0 + 6)
        #expect(island.notch == .compact([sample("a")], isCopied: true))
        island.hover(true, now: t0 + 20)
        #expect(island.notch == .expanded([sample("a")], mark: nil), "au survol, on peut le recopier")
        island.hover(false, now: t0 + 21)
        island.advance(to: t0 + 22)
        #expect(island.notch == .compact([sample("a")], isCopied: true), "la coche reste")
    }

    /// Sans anneau, un code copié seul ne doit pas en retrouver un quand on le recopie.
    @Test func codeCopieSeulPuisRecopie() {
        var island = Island()
        island.receive(sample("a"), now: t0)
        #expect(island.copiedAlone.isEmpty, "pas encore copié")
        island.confirm(id: "a", now: t0)
        #expect(island.copiedAlone == ["a"])
        _ = island.copy(id: "a", staysOpen: false, now: t0 + 3)
        island.advance(to: t0 + 3.5)
        #expect(island.copiedAlone == ["a"], "le liseré se trace encore")
        island.advance(to: t0 + 6)
        #expect(island.copiedAlone.isEmpty && island.isIdle)
    }

    @Test func deuxCodesCopiesSeuls() {
        let a = sample("a", "111111"), b = sample("b", "222222")
        var island = Island()
        island.receive(a, now: t0)
        island.confirm(id: "a", now: t0)
        island.receive(b, now: t0 + 1)
        island.advance(to: t0 + 3)
        guard case .expanded(_, mark: nil) = island.notch else { return #expect(Bool(false), "le liseré du premier s'arrête") }
        island.confirm(id: "b", now: t0 + 3)
        island.confirm(id: "inconnu", now: t0 + 3)
        island.advance(to: t0 + 5)
        guard case .expanded(_, mark: let mark) = island.notch else { return #expect(Bool(false)) }
        #expect(mark == .init(id: "b", isConfirmed: true), "le dernier reçu")
    }

    @Test func codeCopieSeulPartApresTrenteSecondes() {
        var island = Island()
        island.receive(sample("b", "222222"), now: t0)
        island.receive(sample("a", "111111", at: 1), now: t0 + 1)
        island.confirm(id: "a", now: t0 + 1)
        island.advance(to: t0 + 8)
        #expect(island.nextChange == t0 + 31)
        island.advance(to: t0 + 30.9)
        #expect(island.notices.map(\.id) == ["a", "b"])
        island.advance(to: t0 + 31)
        #expect(island.notch == .compact([sample("b", "222222")], isCopied: false), "un code pas encore copié reste")
        let again = island.receive(sample("a", "111111", at: 1), now: t0 + 32)
        #expect(!again, "il ne revient pas")
    }

    @Test func codeCopieSeulResteSousLePointeur() {
        var island = Island()
        island.receive(sample("a"), now: t0)
        island.confirm(id: "a", now: t0)
        island.advance(to: t0 + 7)
        island.hover(true, now: t0 + 29)
        island.advance(to: t0 + 45)
        #expect(island.notch == .expanded([sample("a")], mark: nil))
        island.hover(false, now: t0 + 46)
        #expect(island.notch == .expanded([sample("a")], mark: nil), "le pointeur dépasse souvent sans le vouloir")
        #expect(island.nextChange == t0 + 46 + Island.leaveDuration)
        island.advance(to: t0 + 47)
        #expect(island.isIdle)
        #expect(island.nextChange == nil)
    }

    @Test func sourceCoupee() {
        var island = Island()
        island.warn(.gmail, now: t0)
        #expect(island.notch == .alert(.gmail))
        #expect(island.nextChange == t0 + 6)
        island.receive(sample("a"), now: t0 + 1)
        #expect(island.notch == .expanded([sample("a")], mark: nil), "un code passe avant l'alerte")
        island.advance(to: t0 + 7)
        #expect(island.notch == .compact([sample("a")], isCopied: false))
        #expect(island.nextChange == t0 + 600, "l'alerte ne revient pas")
    }

    @Test func alerteSousLePointeur() {
        var island = Island()
        island.warn(.messages, now: t0)
        island.hover(true, now: t0 + 1)
        island.advance(to: t0 + 60)
        #expect(island.notch == .alert(.messages))
        #expect(island.nextChange == nil)
        island.hover(false, now: t0 + 60)
        island.advance(to: t0 + 61)
        #expect(island.notch == .idle)
    }
}

@Suite struct DisplayTests {
    private let air = ConnectedScreen(id: "air", hasNotch: true, isMain: true)
    private let desk = ConnectedScreen(id: "bureau", hasNotch: false, isMain: false)

    @Test func parDefaut() {
        let prefs = DisplayPreferences()
        #expect(prefs.targets(among: [air, desk], pointer: nil) == ["air", "bureau"])
        #expect(prefs.style(air) == .dark)
        #expect(prefs.style(desk) == .glass)
    }

    @Test func encocheToujoursEnNoir() {
        let prefs = DisplayPreferences(choices: ["air": .init(style: .glass), "bureau": .init(style: .glass)])
        #expect(prefs.style(air) == .dark, "un ancien choix du verre ne compte plus")
        #expect(prefs.style(desk) == .glass)
    }

    @Test func ecranChoisi() {
        let prefs = DisplayPreferences(choices: ["air": .init(isOn: false), "bureau": .init(style: .dark)])
        #expect(prefs.targets(among: [air, desk], pointer: "air") == ["bureau"])
        #expect(prefs.style(desk) == .dark)
        #expect(prefs.targets(among: [air], pointer: nil) == ["air"], "l'écran choisi est débranché : l'écran principal prend le relais")
        #expect(prefs.targets(among: [], pointer: nil).isEmpty, "Mac fermé")
    }

    @Test func ecranDuPointeur() {
        let prefs = DisplayPreferences(followsPointer: true, choices: ["bureau": .init(isOn: false)])
        #expect(prefs.targets(among: [air, desk], pointer: "bureau") == ["bureau"])
        #expect(prefs.targets(among: [air, desk], pointer: nil) == ["air"])
    }
}

@Suite struct LayoutTests {
    private let screen = CGRect(x: 0, y: 0, width: 1470, height: 956)
    private func notched(_ screen: CGRect) -> IslandLayout {
        IslandLayout(screen: screen, left: CGRect(x: screen.minX, y: screen.maxY - 32, width: 645, height: 32),
                     right: CGRect(x: screen.minX + 825, y: screen.maxY - 32, width: 645, height: 32), topInset: 32)
    }

    private func codes(_ count: Int, _ value: String = "482913") -> [CodeNotice] { (0..<count).map { sample("\($0)", value) } }
    private func open(_ rows: Int) -> Island.Phase { .expanded(codes(rows), mark: nil) }
    private func compact(_ count: Int, _ value: String = "482913") -> Island.Phase { .compact(codes(count, value), isCopied: false) }

    @Test func encoche() {
        let layout = notched(screen)
        #expect(layout.notch == CGRect(x: 645, y: 924, width: 180, height: 32))
        #expect(layout.isAttached(.dark))
        #expect(layout.frame(.idle, .dark) == layout.notch)
        #expect(layout.frame(compact(1), .dark) == CGRect(x: 520, y: 924, width: 430, height: 32))
        #expect(layout.frame(compact(1, "48291377"), .dark).width == 458, "un code long ne passe pas sous la caméra")
        #expect(layout.frame(.returning(sample("a")), .dark) == layout.frame(compact(1), .dark))
        #expect(layout.frame(.checked(sample("a")), .dark) == CGRect(x: 603, y: 924, width: 264, height: 32))
        #expect(layout.frame(open(1), .dark) == CGRect(x: 555, y: 862, width: 360, height: 94))
        #expect(layout.frame(open(2), .dark).height == 160)
        #expect(layout.frame(open(3), .dark).height == 226)
        #expect(layout.frame(.alert(.gmail), .dark) == layout.frame(open(1), .dark))
    }

    @Test func encocheEnVerre() {
        let layout = notched(screen)
        #expect(!layout.isAttached(.glass))
        let frame = layout.frame(open(1), .glass)
        #expect(frame.size == CGSize(width: 304, height: 60))
        #expect(frame.maxY == 912, "sous l'encoche, qui ne doit rien masquer")
    }

    @Test func grandeEncoche() {
        // En « Texte plus grand », l'encoche occupe plus de points : le titre doit rester lisible à côté.
        let layout = IslandLayout(screen: CGRect(x: 0, y: 0, width: 1024, height: 665), left: CGRect(x: 0, y: 627, width: 390, height: 38),
                                  right: CGRect(x: 634, y: 627, width: 390, height: 38), topInset: 38)
        #expect(layout.frame(open(1), .dark).width == 424)
    }

    @Test func deuxiemeEcranAGauche() {
        let layout = notched(screen.offsetBy(dx: -1470, dy: 200))
        #expect(layout.frame(open(1), .dark).midX == -735)
        #expect(layout.frame(open(1), .dark).maxY == 1156)
    }

    @Test func sansEncoche() {
        let layout = IslandLayout(screen: CGRect(x: 0, y: 0, width: 1920, height: 1080), left: nil, right: nil, topInset: 0, menuBar: 24)
        #expect(layout.notch == nil)
        for style in IslandStyle.allCases {
            #expect(layout.frame(open(1), style) == CGRect(x: 808, y: 984, width: 304, height: 60))
            #expect((1...3).map { layout.frame(open($0), style).height } == [60, 128, 196])
            #expect(layout.frame(compact(1), style) == CGRect(x: 859, y: 1008, width: 202, height: 36))
            #expect(layout.frame(compact(2), style).width == 228)
            #expect(layout.frame(compact(2, "48291377"), style).width == 268)
        }
    }
}

@Suite struct UpdateTests {
    func answer(tag: String = "v1.0-57", name: String = "Dynamic-Notifications.zip", digest: String? = "sha256:" + String(repeating: "AB", count: 32),
                url: String = "https://github.com/a/b/Dynamic-Notifications.zip", more: String = "") -> Data {
        let digest = digest.map { "\"\($0)\"" } ?? "null"
        return Data("{\"tag_name\":\"\(tag)\",\"assets\":[{\"name\":\"\(name)\",\"browser_download_url\":\"\(url)\",\"digest\":\(digest)}]\(more)}".utf8)
    }

    @Test func release() throws {
        let release = try #require(Release(answer: answer()))
        #expect(release.version == "1.0" && release.build == 57)
        #expect(release.sha256 == String(repeating: "ab", count: 32))
        #expect(release.isUseful(current: 56, refused: nil))
        #expect(!release.isUseful(current: 57, refused: nil))
        #expect(!release.isUseful(current: 58, refused: nil))
        #expect(!release.isUseful(current: 56, refused: 57))
        #expect(release.isUseful(current: 55, refused: 56))
        #expect(release.size == 0 && release.news.isEmpty)
        let body = "- Première nouveauté.\\n- Deuxième.\\n\\nPour installer : télécharge le fichier.\\n- Autre liste"
        let noted = try #require(Release(answer: answer(more: ",\"body\":\"\(body)\"")))
        #expect(noted.news == ["Première nouveauté.", "Deuxième."])
        #expect(noted.label == "1.0 (57)")
    }

    @Test func unusableReleases() {
        #expect(Release(answer: answer(tag: "captures")) == nil)
        #expect(Release(answer: answer(tag: "v1.0")) == nil)
        #expect(Release(answer: answer(name: "Dynamic-Notifications.dmg")) == nil)
        #expect(Release(answer: answer(digest: nil)) == nil)
        #expect(Release(answer: answer(digest: "sha256:abc")) == nil)
        #expect(Release(answer: answer(url: "http://github.com/a")) == nil)
        #expect(Release(answer: answer(url: "http://github.com/a"), allowsFile: true) == nil)
        // Un fichier local n'est accepté que pour les essais.
        #expect(Release(answer: answer(url: "file:///tmp/a.zip")) == nil)
        #expect(Release(answer: answer(url: "file:///tmp/a.zip"), allowsFile: true) != nil)
        #expect(Release(answer: Data("{\"message\":\"Not Found\"}".utf8)) == nil)
    }

    @Test func steps() {
        func all(_ state: UpdateState) -> [UpdateStep.Status] { UpdateStep.allCases.map(state.status) }
        #expect(all(.searching) == [.running, .waiting, .waiting, .waiting])
        let loading = UpdateState.downloading("1.0 (74)", received: 300, total: 1200)
        #expect(all(loading) == [.done, .running, .waiting, .waiting])
        #expect(loading.fraction == 0.25)
        #expect(UpdateState.downloading("1.0 (74)", received: 300, total: 0).fraction == 0)
        #expect(all(.ready("1.0 (74)")) == [.done, .done, .done, .waiting])
        #expect(all(.restarting("1.0 (74)")) == [.done, .done, .done, .running])
        #expect(all(.installed("1.0 (74)")) == [.done, .done, .done, .done])
        #expect(all(.failed(.download, "")) == [.done, .failed, .waiting, .waiting])
        #expect(all(.rolledBack("1.0 (74)")) == [.done, .done, .done, .failed])
        #expect(!UpdateState.upToDate.showsSteps)
        #expect(loading.isBusy && !UpdateState.ready("1.0 (74)").isBusy)
    }

    @Test func messages() {
        func ready(_ showsCode: Bool, _ automatic: Bool) -> String { UpdateState.ready("1.0 (74)").message(showsCode: showsCode, automatic: automatic, current: "1.0 (73)") }
        #expect(ready(true, true) == "Un code est affiché. Elle s’installera quand il aura disparu.")
        #expect(ready(true, false) == "Un code est affiché. Tu pourras l’installer quand il aura disparu.")
        #expect(ready(false, true) == "L’app redémarre en quelques secondes. Tes réglages sont conservés.")
    }

    @Test func outcome() {
        let note = UpdateNote(version: "1.0", build: 74, news: [], asked: true)
        #expect(note.outcome(current: 74, refused: nil) == .installed("1.0 (74)"))
        #expect(note.outcome(current: 73, refused: 74) == .rolledBack("1.0 (74)"))
        #expect(note.outcome(current: 73, refused: 60) == nil)
        #expect(note.outcome(current: 75, refused: nil) == nil)
    }
}

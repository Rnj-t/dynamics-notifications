import Foundation
import Testing
@testable import Noyau

@Suite struct SiteIconTests {
    private func pages(_ domain: String) -> [String] { SiteIcon.pages(for: domain).map(\.absoluteString) }
    private func candidates(_ html: String) -> [String] {
        SiteIcon.candidates(in: html, page: URL(string: "https://www.exemple.fr/accueil/")!).map(\.absoluteString)
    }
    private let usual = ["https://www.exemple.fr/apple-touch-icon.png", "https://www.exemple.fr/favicon.ico"]

    @Test func site() {
        #expect(pages("exemple.fr") == ["https://www.exemple.fr/", "https://exemple.fr/"])
        #expect(pages("info.mail.exemple.fr") == pages("exemple.fr"))
        #expect(pages("mail.exemple.co.uk").first == "https://www.exemple.co.uk/")
        #expect(pages("dgfip.exemple.gouv.fr").first == "https://www.exemple.gouv.fr/")
        // Un nom court reste une marque.
        #expect(pages("mail.abc.fr").first == "https://www.abc.fr/")
        #expect(pages("co.uk").isEmpty)
        #expect(pages("local").isEmpty)
        #expect(pages("gmail.com").isEmpty)
    }

    @Test func liens() {
        #expect(candidates("") == usual)
        #expect(candidates("""
        <LINK REL='shortcut icon' href=/petit.ico sizes="16x16"><link rel="icon" sizes="96x96 192x192" href="icone.png?a=1&amp;b=2">
        <link rel="icon" type="image/svg+xml" href="//cdn.exemple/dessin">
        <link
          href="/tactile.png" rel="apple-touch-icon" sizes="180x180"/>
        <link rel="stylesheet" href="/style.css"><link rel="mask-icon" href="/masque.svg">
        """) == ["https://www.exemple.fr/tactile.png", "https://cdn.exemple/dessin", "https://www.exemple.fr/accueil/icone.png?a=1&b=2"] + usual)
        #expect(candidates(#"<!-- <link rel="icon" href="/cache.png"> --><link rel="icon" href="http://exemple.fr/a.png"><link rel="icon" href="data:image/png;base64,AA">"#) == usual)
        // Une page coupée ou mal écrite.
        for html in ["<link", "<link ", "<link rel", "<link rel=", "<link rel=\"icon", "<link rel=\"icon\" href=\"", "<!--", "<link = = / rel=icon href>"] { _ = candidates(html) }
        #expect(candidates(#"<link rel="icon" href="/a.png"><link rel="icon" href="/b.png"><link rel="icon" href="/a.png">"#) == ["https://www.exemple.fr/a.png", "https://www.exemple.fr/b.png"] + usual)
    }

    /// `ink` reçoit une position de -1 à 1 depuis le centre, et rend une couleur ou `nil` pour du transparent.
    private func scale(_ ink: (Double, Double) -> (UInt8, UInt8, UInt8)?) -> Double? {
        let side = 96
        var pixels: [UInt8] = []
        for y in 0..<side {
            for x in 0..<side {
                let color = ink((Double(x) + 0.5) / 48 - 1, (Double(y) + 0.5) / 48 - 1)
                pixels += color.map { [$0.0, $0.1, $0.2, 255] } ?? [0, 0, 0, 0]
            }
        }
        return SiteIcon.scale(pixels: pixels, side: side)
    }

    @Test func dansLeRond() throws {
        let blue: (UInt8, UInt8, UInt8) = (20, 80, 200), white: (UInt8, UInt8, UInt8) = (255, 255, 255)
        #expect(scale { _, _ in blue } == 1, "un fond plein remplit le rond")
        #expect(scale { x, y in hypot(max(0, abs(x) - 0.6), max(0, abs(y) - 0.6)) < 0.4 ? blue : nil } == 1, "des coins arrondis aussi")
        #expect(scale { x, y in hypot(x, y) < 0.98 ? blue : nil } == 1)
        #expect(scale { x, y in hypot(x, y) < 0.5 ? blue : nil } == 1, "un petit dessin a déjà sa marge")
        let wide = try #require(scale { x, y in abs(y) < 0.3 ? blue : nil })
        #expect((0.7..<0.85).contains(wide), "un logo large reçoit une marge")
        #expect(scale { x, y in abs(y) < 0.3 ? blue : white } == wide, "un fond blanc compte comme du transparent")
        #expect(scale { _, _ in white } == nil, "rien ne se verrait")
        #expect(scale { _, _ in nil } == nil)
        #expect(SiteIcon.scale(pixels: [], side: 96) == nil)
    }
}

@Suite struct LogoShelfTests {
    @Test func gardeEtEfface() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let shelf = LogoShelf(folder: folder), date = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(shelf.read("exemple.fr") == nil)
        let found = LogoRecord(logo: Logo(data: Data([1, 2, 3]), origin: .site), checkedAt: date), none = LogoRecord(logo: nil, checkedAt: date)
        try shelf.write(found, for: "exemple.fr")
        try shelf.write(none, for: "autre.fr")
        #expect(shelf.read("exemple.fr") == found)
        #expect(shelf.read("autre.fr") == none)
        try Data("abîmé".utf8).write(to: folder.appendingPathComponent("autre.fr.json"))
        #expect(shelf.read("autre.fr") == nil)
        for domain in ["../exemple.fr", "..", ".cache.fr", "a/b.fr", ""] {
            try shelf.write(found, for: domain)
            #expect(shelf.read(domain) == nil)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 2)
        try shelf.erase()
        try shelf.erase()
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    @Test func renouvellement() {
        let date = Date(timeIntervalSince1970: 1_800_000_000), day = 86_400.0
        let found = LogoRecord(logo: Logo(data: Data(), origin: .brand), checkedAt: date), none = LogoRecord(logo: nil, checkedAt: date)
        #expect(!found.isStale(at: date + 89 * day))
        #expect(found.isStale(at: date + 91 * day))
        #expect(!none.isStale(at: date + 29 * day))
        #expect(none.isStale(at: date + 31 * day))
        #expect(found.isStale(at: date - day), "une horloge reculée ne doit pas bloquer")
    }
}

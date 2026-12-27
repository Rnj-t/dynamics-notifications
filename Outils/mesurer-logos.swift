import AppKit

// Essai temporaire : chronomètre la recherche d'un logo, sans rien garder.
let domains = "github.com disneyplus.com paypal.fr amazon.fr apple.com linkedin.com ebay.com revolut.com booking.com airbnb.com microsoft.com openai.com anthropic.com stripe.com notion.so doctolib.fr impots.gouv.fr assurance-maladie.fr laposte.fr leboncoin.fr netflix.com uber.com discord.com x.com instagram.com slack.com dropbox.com cloudflare.com vercel.com boursobank.com spotify.com sncf-connect.com fnac.com orange.fr free.fr figma.com linear.app adobe.com vinted.fr blablacar.com".split(separator: " ").map(String.init)
let configuration = URLSessionConfiguration.ephemeral
configuration.timeoutIntervalForRequest = 5
let session = URLSession(configuration: configuration)

func ms(_ start: Date) -> Double { Date().timeIntervalSince(start) * 1000 }

func bimi(_ domain: String) -> String? {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(filePath: "/usr/bin/dig")
    process.arguments = ["+short", "+time=2", "+tries=1", "TXT", "default._bimi.\(domain)"]
    process.standardOutput = pipe
    try? process.run()
    let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).replacing("\" \"", with: "")
    return text.firstMatch(of: #/l=\s*(https:[^;"\s]+)/#).map { String($0.1) }
}

func image(_ url: URL) async -> Bool {
    guard let (data, _) = try? await session.data(from: url), let image = NSImage(data: data), image.size.width > 0 else { return false }
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 96, pixelsHigh: 96, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(x: 0, y: 0, width: 96, height: 96))
    return true
}

func siteIcon(_ domain: String) async -> Bool {
    guard let (data, response) = try? await session.data(from: URL(string: "https://\(domain)/")!), let base = response.url else { return false }
    let html = String(decoding: data, as: UTF8.self)
    for match in html.matches(of: #/<link[^>]*apple-touch-icon[^>]*>/#.ignoresCase()) {
        if let link = String(match.0).firstMatch(of: #/href=["']?([^"'\s>]+)/#), let url = URL(string: String(link.1), relativeTo: base), await image(url) { return true }
    }
    return await image(URL(string: "/apple-touch-icon.png", relativeTo: base)!)
}

func summary(_ name: String, _ values: [Double]) {
    guard !values.isEmpty else { return print(name, "aucune valeur") }
    let v = values.sorted()
    print("RESUME \(name) : n=\(v.count) mediane=\(Int(v[v.count / 2])) p90=\(Int(v[min(v.count - 1, v.count * 9 / 10)])) max=\(Int(v.last!)) ms")
}

var found: [Double] = [], missing: [Double] = [], site: [Double] = [], none: [Double] = [], dns: [Double] = []
for domain in domains {
    let start = Date()
    let logo = bimi(domain)
    dns.append(ms(start))
    if let logo, let url = URL(string: logo), await image(url) {
        found.append(ms(start)); print("BIMI \(domain) \(Int(ms(start)))"); continue
    }
    missing.append(ms(start))
    let ok = await siteIcon(domain)
    if ok { site.append(ms(start)) } else { none.append(ms(start)) }
    print(ok ? "SITE" : "RIEN", domain, Int(ms(start)), logo == nil ? "" : "(logo BIMI illisible)")
}
summary("DNS, dig compris", dns); summary("logo BIMI", found); summary("BIMI absent", missing)
summary("BIMI absent puis icone du site", site); summary("rien trouve", none)

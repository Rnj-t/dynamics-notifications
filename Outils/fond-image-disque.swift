// Dessine le fond de la fenêtre du .dmg : swift Outils/fond-image-disque.swift dossier
// Le fond est transparent et les gris sont moyens, pour rester lisibles en clair comme en sombre.
import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
let size = CGSize(width: 520, height: 260)
for scale in [1, 2] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = size
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let gray = NSColor(white: 0.5, alpha: 1)
    // L'origine est en bas à gauche.
    let arrow = NSBezierPath()
    arrow.lineWidth = 2.5
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.move(to: CGPoint(x: 239, y: 160))
    arrow.line(to: CGPoint(x: 281, y: 160))
    arrow.move(to: CGPoint(x: 272, y: 168))
    arrow.line(to: CGPoint(x: 281, y: 160))
    arrow.line(to: CGPoint(x: 272, y: 152))
    gray.setStroke()
    arrow.stroke()
    let text = NSAttributedString(string: "Glisse l’app dans le dossier Applications", attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: gray])
    text.draw(at: CGPoint(x: (size.width - text.size().width) / 2, y: 28))
    try rep.representation(using: .png, properties: [:])!.write(to: folder.appending(path: scale == 1 ? "fond.png" : "fond@2x.png"))
}

// Gera o PNG mestre (1024x1024) do ícone do app, no estilo dos ícones
// do macOS Tahoe / WWDC25: fundo em gradiente vibrante e glifo em
// "vidro" translúcido desenhado por camadas.
// Uso: swift scripts/make-icon.swift saida.png
//
// Grid oficial: squircle de 824pt centralizado no canvas de 1024pt
// (margens de 100pt), raio de canto ~185pt.
import AppKit

let canvas: CGFloat = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(canvas), pixelsHigh: Int(canvas),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
let gctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = gctx
let ctx = gctx.cgContext

let inset: CGFloat = 100
let squircleRect = CGRect(x: inset, y: inset, width: canvas - 2 * inset, height: canvas - 2 * inset)
let squircle = NSBezierPath(roundedRect: squircleRect, xRadius: 185, yRadius: 185)

// Fundo: gradiente azul -> índigo, claro no topo.
NSGradient(colors: [
    NSColor(calibratedRed: 0.55, green: 0.78, blue: 0.99, alpha: 1),
    NSColor(calibratedRed: 0.26, green: 0.52, blue: 0.95, alpha: 1),
    NSColor(calibratedRed: 0.13, green: 0.27, blue: 0.66, alpha: 1),
], atLocations: [0.0, 0.60, 1.0], colorSpace: .deviceRGB)!
    .draw(in: squircle, angle: -90)

// Luz difusa no topo (o "estúdio" dos ícones da Apple).
squircle.addClip()
let highlight = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        NSColor(calibratedWhite: 1, alpha: 0.34).cgColor,
        NSColor(calibratedWhite: 1, alpha: 0.0).cgColor,
    ] as CFArray,
    locations: [0, 1]
)!
ctx.drawRadialGradient(
    highlight,
    startCenter: CGPoint(x: canvas / 2, y: canvas - 140), startRadius: 0,
    endCenter: CGPoint(x: canvas / 2, y: canvas - 140), endRadius: 620,
    options: []
)

// ---- Glifo de pull request (dois ramos que se juntam) ----
let cx = canvas / 2
let leftX = cx - 128
let rightX = cx + 128
let topY: CGFloat = 716
let bottomY: CGFloat = 308
let nodeR: CGFloat = 64
let strokeW: CGFloat = 52

func glassFill(_ path: NSBezierPath, alpha: CGFloat) {
    NSGradient(colors: [
        NSColor(calibratedRed: 1.0, green: 1.0, blue: 1.0, alpha: alpha),
        NSColor(calibratedRed: 0.92, green: 0.96, blue: 1.0, alpha: alpha * 0.94),
        NSColor(calibratedRed: 0.84, green: 0.91, blue: 1.0, alpha: alpha * 0.88),
    ], atLocations: [0, 0.55, 1], colorSpace: .deviceRGB)!
        .draw(in: path, angle: -90)
}

func stroked(_ path: NSBezierPath, width: CGFloat) -> NSBezierPath {
    NSBezierPath(cgPath: path.cgPath.copy(
        strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 10
    ))
}

func node(_ x: CGFloat, _ y: CGFloat) -> NSBezierPath {
    NSBezierPath(ovalIn: CGRect(x: x - nodeR, y: y - nodeR, width: nodeR * 2, height: nodeR * 2))
}

// Sombra difusa única para o conjunto (transparency layer).
ctx.saveGState()
ctx.setShadow(
    offset: CGSize(width: 0, height: -22), blur: 46,
    color: NSColor(calibratedRed: 0.04, green: 0.10, blue: 0.30, alpha: 0.45).cgColor
)
ctx.beginTransparencyLayer(auxiliaryInfo: nil)

// Tronco da esquerda: do nó de baixo ao nó de cima.
let trunk = NSBezierPath()
trunk.move(to: CGPoint(x: leftX, y: bottomY + nodeR - 8))
trunk.line(to: CGPoint(x: leftX, y: topY - nodeR + 8))
glassFill(stroked(trunk, width: strokeW), alpha: 1.0)

// Ramo da direita: desce do nó e curva para dentro do tronco.
let branch = NSBezierPath()
branch.move(to: CGPoint(x: rightX, y: topY - nodeR + 8))
branch.curve(
    to: CGPoint(x: leftX + 4, y: 470),
    controlPoint1: CGPoint(x: rightX, y: 545),
    controlPoint2: CGPoint(x: rightX - 40, y: 470)
)
glassFill(stroked(branch, width: strokeW), alpha: 0.74)

// Nós: o de baixo e o de cima da esquerda opacos, o da direita translúcido.
glassFill(node(leftX, topY), alpha: 1.0)
glassFill(node(leftX, bottomY), alpha: 1.0)
glassFill(node(rightX, topY), alpha: 0.74)

ctx.endTransparencyLayer()
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("gerado: \(CommandLine.arguments[1])")

import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let width = 620
let height = 300
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
let outputDirectory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)

func drawBackground(scale: Int) throws {
    guard let context = CGContext(
        data: nil, width: width * scale, height: height * scale, bitsPerComponent: 8,
        bytesPerRow: 0, space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else {
        throw CocoaError(.fileWriteUnknown)
    }
    context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))

    // Match Finder's canvas where the frame leaves extra room below the image.
    context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))

    let panel = CGPath(roundedRect: CGRect(x: 32, y: 14, width: 556, height: 196),
                       cornerWidth: 24, cornerHeight: 24, transform: nil)
    context.setFillColor(red: 0.921, green: 0.931, blue: 0.946, alpha: 1)
    context.setStrokeColor(red: 0.855, green: 0.871, blue: 0.894, alpha: 1)
    context.addPath(panel)
    context.drawPath(using: .fillStroke)

    let arrowColor = CGColor(red: 0.35, green: 0.40, blue: 0.48, alpha: 1)
    context.setStrokeColor(arrowColor)
    context.setLineWidth(4)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.move(to: CGPoint(x: 269, y: 129))
    context.addLine(to: CGPoint(x: 351, y: 129))
    context.move(to: CGPoint(x: 336, y: 143))
    context.addLine(to: CGPoint(x: 351, y: 129))
    context.addLine(to: CGPoint(x: 336, y: 115))
    context.strokePath()

    let title = NSAttributedString(string: "Drag Shuttle OSS to Applications", attributes: [
        .init(kCTFontAttributeName as String): CTFontCreateUIFontForLanguage(.emphasizedSystem, 23, nil)
            ?? CTFontCreateWithName("Helvetica Neue" as CFString, 23, nil),
        .init(kCTForegroundColorAttributeName as String): CGColor(red: 0.13, green: 0.16, blue: 0.20, alpha: 1)
    ])
    let line = CTLineCreateWithAttributedString(title)
    let textWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
    context.textPosition = CGPoint(x: (Double(width) - textWidth) / 2, y: 246)
    CTLineDraw(line, context)

    let name = scale == 1 ? "background.png" : "background@2x.png"
    let url = outputDirectory.appendingPathComponent(name)
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}

try drawBackground(scale: 1)
try drawBackground(scale: 2)

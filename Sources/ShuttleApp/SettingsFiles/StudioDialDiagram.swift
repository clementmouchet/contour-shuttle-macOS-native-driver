import SwiftUI

struct StudioDialDiagram: View {
    let selected: StudioControl?
    var mapped: Set<StudioControl> = []
    let onSelect: (StudioControl) -> Void

    var body: some View {
        VStack(spacing: 6) {
            drawing
            Grid(alignment: .leading, horizontalSpacing: 5, verticalSpacing: 4) {
                GridRow {
                    Text("Turn").foregroundStyle(.secondary)
                    turnButton(.counterclockwise, symbol: "arrow.counterclockwise")
                    turnButton(.clockwise, symbol: "arrow.clockwise")
                }
                GridRow {
                    Text("Press and Turn").foregroundStyle(.secondary)
                    turnButton(.heldCounterclockwise, symbol: "arrow.counterclockwise")
                    turnButton(.heldClockwise, symbol: "arrow.clockwise")
                }
            }
            .font(.caption)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Ulanzi D100H")
    }

    private var drawing: some View {
        GeometryReader { geometry in
            let size = StudioDialDrawing.size
            let scale = max(0, min((geometry.size.width - 22) / size.width, (geometry.size.height - 2) / size.height))
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    var context = context
                    context.scaleBy(x: scale, y: scale)
                    draw(in: context)
                }
                .accessibilityHidden(true)
                .allowsHitTesting(false)

                ForEach(StudioDialDrawing.keys) { key in
                    hotspot(key.control, path: key.path, scale: scale, isSideKey: key.isSideKey)
                }
                hotspot(.dialPress, path: StudioDialDrawing.wheel, scale: scale)
            }
            .environment(\.layoutDirection, .leftToRight)
            .frame(width: size.width * scale, height: size.height * scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func draw(in context: GraphicsContext) {
        context.fill(StudioDialDrawing.body, with: .color(.primary.opacity(0.045)))
        context.stroke(StudioDialDrawing.body, with: .color(.primary.opacity(0.30)), lineWidth: 3)
        context.stroke(StudioDialDrawing.faceSeam, with: .color(.primary.opacity(0.30)), lineWidth: 2.5)

        for key in StudioDialDrawing.keys {
            drawControl(key.path, focused: selected == key.control, assigned: mapped.contains(key.control), in: context)
        }
        context.fill(StudioDialDrawing.middleKeyBump, with: .color(.primary.opacity(0.27)))
        context.fill(StudioDialDrawing.indicator, with: .color(.primary.opacity(0.10)))
        context.stroke(StudioDialDrawing.indicator, with: .color(.primary.opacity(0.39)), lineWidth: 2.5)

        let wheelFocused = selected.map { !$0.supportsHold } ?? false
        drawControl(StudioDialDrawing.wheel, focused: wheelFocused, assigned: mapped.contains(.dialPress), in: context)
        context.stroke(StudioDialDrawing.wheelRim, with: .color(.primary.opacity(0.30)), lineWidth: 2)
        context.stroke(StudioDialDrawing.grip, with: .color(.primary.opacity(0.26)),
                       style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        context.fill(StudioDialDrawing.thumbWell, with: .color(.primary.opacity(0.10)))
        context.stroke(StudioDialDrawing.thumbWell, with: .color(.primary.opacity(0.30)), lineWidth: 2)
    }

    private func drawControl(_ path: Path, focused: Bool, assigned: Bool, in context: GraphicsContext) {
        let tint = focused || assigned ? Color.accentColor : .primary
        context.fill(path, with: .color(tint.opacity(focused ? 0.28 : assigned ? 0.12 : 0.065)))
        context.stroke(path, with: .color(tint.opacity(focused ? 0.93 : assigned ? 0.60 : 0.34)),
                       style: StrokeStyle(lineWidth: focused ? 4 : 2.5, lineJoin: .round))
    }

    private func hotspot(_ control: StudioControl, path: Path, scale: CGFloat, isSideKey: Bool = false) -> some View {
        let bounds = path.boundingRect
        let hitShape = path.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            .applying(CGAffineTransform(scaleX: scale, y: scale))
        return Button { onSelect(control) } label: {
            if isSideKey {
                Color.clear
                    .frame(width: max(20, bounds.width * scale), height: bounds.height * scale)
                    .contentShape(Rectangle())
            } else {
                hitShape.fill(.clear)
                    .frame(width: bounds.width * scale, height: bounds.height * scale)
                    .contentShape(hitShape)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(control.displayName)
        .accessibilityAddTraits(selected == control ? .isSelected : [])
        .help(control.displayName)
        .position(x: bounds.midX * scale, y: bounds.midY * scale)
    }

    private func turnButton(_ control: StudioControl, symbol: String) -> some View {
        let focused = selected == control
        let assigned = mapped.contains(control)
        return Button { onSelect(control) } label: {
            Image(systemName: symbol)
                .foregroundStyle(focused || assigned ? Color.accentColor : .primary)
                .frame(width: 27, height: 19)
                .background {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(focused || assigned ? Color.accentColor.opacity(focused ? 0.22 : 0.12) : Color.secondary.opacity(0.10))
                }
                .overlay {
                    if focused { RoundedRectangle(cornerRadius: 4).strokeBorder(Color.accentColor) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(control.displayName)
        .accessibilityAddTraits(focused ? .isSelected : [])
        .help(control.displayName)
    }
}

private enum StudioDialDrawing {
    struct Key: Identifiable {
        let control: StudioControl
        let path: Path
        var isSideKey = false
        var id: StudioControl { control }
    }

    // Top view. These paths match DeviceDiagram.swift in Dial OSS.
    static let size = CGSize(width: 528, height: 583)
    static let body = Path { path in
        path.move(to: CGPoint(x: 58, y: 2))
        path.addLine(to: CGPoint(x: 470, y: 2))
        path.addQuadCurve(to: CGPoint(x: 515, y: 53), control: CGPoint(x: 515, y: 3))
        path.addLine(to: CGPoint(x: 515, y: 523))
        path.addQuadCurve(to: CGPoint(x: 467, y: 581), control: CGPoint(x: 515, y: 582))
        path.addLine(to: CGPoint(x: 61, y: 581))
        path.addQuadCurve(to: CGPoint(x: 13, y: 523), control: CGPoint(x: 13, y: 582))
        path.addLine(to: CGPoint(x: 13, y: 53))
        path.addQuadCurve(to: CGPoint(x: 58, y: 2), control: CGPoint(x: 13, y: 3))
        path.closeSubpath()
    }

    static let faceSeam = Path { path in
        path.move(to: CGPoint(x: 14, y: 161))
        path.addLine(to: CGPoint(x: 514, y: 161))
    }

    static let keys: [Key] = {
        let topLeft = Path { path in
            path.move(to: CGPoint(x: 176, y: 9))
            path.addLine(to: CGPoint(x: 59, y: 9))
            path.addQuadCurve(to: CGPoint(x: 20, y: 52), control: CGPoint(x: 21, y: 10))
            path.addLine(to: CGPoint(x: 20, y: 149))
            path.addQuadCurve(to: CGPoint(x: 26, y: 155), control: CGPoint(x: 20, y: 155))
            path.addLine(to: CGPoint(x: 176, y: 155))
            path.closeSubpath()
        }
        let topMiddle = Path(roundedRect: CGRect(x: 181, y: 9, width: 166, height: 146),
                             cornerRadius: 3)
        let mirror = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 528, ty: 0)
        let sideUpper = Path { path in
            path.move(to: CGPoint(x: 15, y: 172))
            path.addLine(to: CGPoint(x: 4, y: 172))
            path.addQuadCurve(to: CGPoint(x: 3, y: 283), control: CGPoint(x: 7, y: 196))
            path.addQuadCurve(to: CGPoint(x: 7, y: 291), control: CGPoint(x: 2, y: 290))
            path.addLine(to: CGPoint(x: 15, y: 291))
            path.closeSubpath()
        }
        let sideLower = Path { path in
            path.move(to: CGPoint(x: 15, y: 306))
            path.addLine(to: CGPoint(x: 7, y: 306))
            path.addQuadCurve(to: CGPoint(x: 4, y: 314), control: CGPoint(x: 4, y: 306))
            path.addQuadCurve(to: CGPoint(x: 2, y: 429), control: CGPoint(x: 7, y: 393))
            path.addLine(to: CGPoint(x: 15, y: 429))
            path.closeSubpath()
        }
        return [
            Key(control: .topLeft, path: topLeft),
            Key(control: .topMiddle, path: topMiddle),
            Key(control: .topRight, path: topLeft.applying(mirror)),
            Key(control: .upperLeft, path: sideUpper, isSideKey: true),
            Key(control: .upperRight, path: sideUpper.applying(mirror), isSideKey: true),
            Key(control: .lowerLeft, path: sideLower, isSideKey: true),
            Key(control: .lowerRight, path: sideLower.applying(mirror), isSideKey: true)
        ]
    }()

    static let middleKeyBump = Path(roundedRect: CGRect(x: 231, y: 28, width: 66, height: 8), cornerRadius: 4)
    static let indicator = circle(x: 403, y: 196, radius: 7)
    static let wheelCenter = CGPoint(x: 264, y: 370)
    static let wheel = circle(x: wheelCenter.x, y: wheelCenter.y, radius: 157)
    static let wheelRim = circle(x: wheelCenter.x, y: wheelCenter.y, radius: 147)
    static let thumbWell = circle(x: wheelCenter.x, y: wheelCenter.y - 83, radius: 33)

    static let grip = Path { path in
        for index in 0..<120 {
            let angle = 2 * CGFloat.pi * CGFloat(index) / 120
            let dx = cos(angle)
            let dy = sin(angle)
            path.move(to: CGPoint(x: wheelCenter.x + 150 * dx, y: wheelCenter.y + 150 * dy))
            path.addLine(to: CGPoint(x: wheelCenter.x + 155 * dx, y: wheelCenter.y + 155 * dy))
        }
    }

    private static func circle(x: CGFloat, y: CGFloat, radius: CGFloat) -> Path {
        Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
    }
}

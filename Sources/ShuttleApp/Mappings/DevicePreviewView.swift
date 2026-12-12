import SwiftUI

struct DevicePreviewView: View {
    let model: ShuttleModel
    let bindings: DeviceBindings
    let activity: DeviceActivity
    let deviceActivities: [DeviceActivity]
    let combinations: [ShuttleCombination: BindingAction]
    let activeCombinations: Set<ShuttleCombination>
    let onSelect: (ShuttleControl) -> Void
    var onFocus: (DiagramPreview.Entry.ID) -> Void = { _ in }

    @ViewState private var selectedEntry: DiagramPreview.Entry.ID?

    var body: some View {
        let preview = DiagramPreview(model: model, bindings: bindings, combinations: combinations)
        let liveRows = preview.liveScrollOrders(activities: deviceActivities, activeCombinations: activeCombinations)
        let liveButtons = activity.buttons.sorted().map { DiagramPreview.Entry.ID.control(.button($0)) }
        let liveEntries = liveRows.combinations + liveRows.wheel + liveButtons
        let focus = if liveEntries.isEmpty {
            (preview.buttons + preview.wheel + preview.combinations).first { $0.id == selectedEntry }?.id
        } else {
            liveEntries.first { $0 == selectedEntry } ?? liveEntries.first
        }

        VStack(spacing: 0) {
            diagram(preview.buttons, focus: focus)
                .frame(height: max(250, CGFloat((model.buttonCount + 2) / 2) * Layout.rowHeight + 16))
                .padding(.horizontal, 18)
            Divider()
            HStack(spacing: 0) {
                mappingColumn("Wheel", entries: preview.wheel, focus: focus, liveRows: liveRows.wheel)
                Divider()
                mappingColumn("Combinations", entries: preview.combinations, focus: focus, liveRows: liveRows.combinations)
            }
        }
        .onChange(of: model) { selectedEntry = liveEntries.first }
        .onChange(of: liveEntries, initial: true) { previous, current in
            selectedEntry = DiagramPreview.liveSelection(previous: previous, current: current, selected: selectedEntry)
        }
    }

    private func diagram(_ buttons: [DiagramPreview.Entry], focus: DiagramPreview.Entry.ID?) -> some View {
        GeometryReader { geometry in
            let layout = Layout(model: model, buttons: buttons, viewport: geometry.size)
            let (activeControl, selectedButtons): (ShuttleControl?, Set<Int>) = switch focus {
            case .control(let control): (control, [])
            case .combination(let combination): (combination.wheel, combination.buttons)
            case nil: (nil, [])
            }
            let focusedButtons = Set(selectedButtons.map { DiagramPreview.Entry.ID.control(.button($0)) })
                .union([focus].compactMap { $0 })
            let liveButtons = Set(activity.buttons.map { DiagramPreview.Entry.ID.control(.button($0)) })
            ZStack(alignment: .topLeading) {
                DeviceIllustration(
                    model: model, selected: activeControl, pressedButtons: activity.buttons,
                    shuttlePosition: activity.shuttlePosition, jogDirection: activity.jogDirection,
                    compact: true, selectedButtons: selectedButtons,
                    onSelect: selectControl
                )
                .frame(width: layout.device.width, height: layout.device.height)
                .position(x: layout.device.midX, y: layout.device.midY)

                Canvas { context, _ in
                    for callout in layout.callouts {
                        drawConnector(for: callout, focused: focusedButtons.contains(callout.entry.id),
                                      live: liveButtons.contains(callout.entry.id), in: context)
                    }
                    drawWheelFocus(activeControl, activity: activity, layout: layout, in: context)
                }
                .accessibilityHidden(true)
                .allowsHitTesting(false)

                ForEach(layout.callouts) { callout in
                    calloutLabel(callout, focused: focusedButtons.contains(callout.entry.id),
                                 live: liveButtons.contains(callout.entry.id), width: layout.columnWidth)
                        .position(callout.labelCenter)
                }
            }
            .previewCalloutContainer()
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func selectControl(_ control: ShuttleControl) {
        selectedEntry = .control(control)
        onFocus(.control(control))
        onSelect(control)
    }

    private func select(_ entry: DiagramPreview.Entry) {
        switch entry.id {
        case .control(let control): selectControl(control)
        case .combination:
            selectedEntry = entry.id
            onFocus(entry.id)
        }
    }

    private func calloutLabel(_ callout: Layout.Callout, focused: Bool, live: Bool, width: CGFloat) -> some View {
        let entry = callout.entry
        let alignment: Alignment = callout.isLeft ? .trailing : .leading
        let highlighted = focused || live
        let spacing: CGFloat = width < 115 ? 5 : 8
        let number = Text(callout.number, format: .number)
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(live ? Color.accentColor : .secondary)
            .fixedSize()
            .accessibilityHidden(true)
        return Button { select(entry) } label: {
            HStack(spacing: spacing) {
                if callout.isLeft { number }
                Text(verbatim: entry.caption)
                    .font(.callout.weight(highlighted ? .semibold : .regular))
                    .foregroundStyle(live ? Color.accentColor : (entry.note == nil && !entry.action.isAssigned ? .secondary : .primary))
                    .lineLimit(2)
                    .multilineTextAlignment(callout.isLeft ? .trailing : .leading)
                    .frame(maxWidth: .infinity, alignment: alignment)
                if !callout.isLeft { number }
            }
            .padding(.horizontal, spacing)
            .padding(.vertical, 4)
            .frame(width: width)
            .previewCalloutSurface(live: live)
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(highlighted ? Color.accentColor.opacity(live ? 0.85 : 0.55) : Color.secondary.opacity(0.22))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: entry.title))
        .accessibilityValue(Text(verbatim: entry.details))
        .accessibilityAddTraits(focused ? .isSelected : [])
        .help(entry.details)
    }

    private func mappingColumn(
        _ title: LocalizedStringKey, entries: [DiagramPreview.Entry], focus: DiagramPreview.Entry.ID?,
        liveRows: [DiagramPreview.Entry.ID]
    ) -> some View {
        let liveIDs = Set(liveRows)
        return VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if entries.isEmpty {
                            Text("No combinations configured.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                        }
                        ForEach(entries) { entry in
                            mappingRow(entry, focused: entry.id == focus, live: liveIDs.contains(entry.id))
                                .id(entry.id)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)
                }
                .onChange(of: liveRows, initial: true) { previous, current in
                    if let target = DiagramPreview.liveScrollTarget(previous: previous, current: current, selected: focus) {
                        scroll.scrollTo(target)
                    }
                }
                .onChange(of: focus) { _, target in
                    if let target, liveIDs.contains(target) { scroll.scrollTo(target) }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func mappingRow(_ entry: DiagramPreview.Entry, focused: Bool, live: Bool) -> some View {
        let highlighted = focused || live
        return Button { select(entry) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(verbatim: entry.title)
                        .font(.callout.weight(highlighted ? .semibold : .medium))
                        .foregroundStyle(highlighted ? Color.accentColor : .primary)
                    Spacer(minLength: 0)
                    Text(verbatim: entry.assignment)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                if let note = entry.note {
                    Text(verbatim: note)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .previewMappingRowSurface(highlighted: highlighted, live: live)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: entry.title))
        .accessibilityValue(Text(verbatim: entry.details))
        .accessibilityAddTraits(focused ? .isSelected : [])
        .help(entry.details)
    }

    private func drawConnector(for callout: Layout.Callout, focused: Bool, live: Bool, in context: GraphicsContext) {
        let color = live ? Color.accentColor : focused ? Color.accentColor.opacity(0.75) : Color.secondary.opacity(0.58)
        let width: CGFloat = live ? 2.2 : focused ? 1.5 : 1
        // Keep the marker outside the key so it cannot cover a number.
        let target = CGPoint(x: callout.target.x + (callout.isLeft ? -2 : 2), y: callout.target.y)
        let midpoint = (callout.lineStart.x + target.x) / 2
        let line = Path { path in
            path.move(to: callout.lineStart)
            path.addCurve(to: target,
                          control1: CGPoint(x: midpoint, y: callout.lineStart.y),
                          control2: CGPoint(x: midpoint, y: target.y))
        }
        context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
        drawDot(at: target, color: color, diameter: 4, in: context)
    }

    private func drawWheelFocus(
        _ control: ShuttleControl?, activity: DeviceActivity, layout: Layout, in context: GraphicsContext
    ) {
        func draw(_ control: ShuttleControl, live: Bool) {
            switch control {
            case .shuttle, .shuttleTransition: break
            case .button, .jog: return
            }
            let targets = DeviceIllustration.annotationAnchors(for: [control], model: model).map(layout.point)
            let color = Color.accentColor.opacity(live ? 1 : 0.72)
            if targets.count == 2 {
                let center = layout.point(DeviceIllustration.annotationWheelCenter(for: model))
                let line = Path { path in
                    path.move(to: targets[0])
                    path.addQuadCurve(to: targets[1], control: center)
                }
                context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: live ? 1.8 : 1.4, dash: [3, 2]))
            }
            for target in targets {
                drawDot(at: target, color: color, diameter: live ? 6 : 5, in: context)
            }
        }

        let movement = activity.shuttleMovement?.control
        let position: ShuttleControl? = activity.shuttlePosition != 0 || activity.shuttleMovement?.to == 0
            ? .shuttle(activity.shuttlePosition) : nil
        if let control, control != movement, control != position { draw(control, live: false) }
        if let movement { draw(movement, live: true) }
        if let position { draw(position, live: true) }
    }

    private func drawDot(at target: CGPoint, color: Color, diameter: CGFloat, in context: GraphicsContext) {
        let dot = CGRect(x: target.x - diameter / 2, y: target.y - diameter / 2, width: diameter, height: diameter)
        context.fill(Path(ellipseIn: dot), with: .color(color))
    }

    private struct Layout {
        struct Callout: Identifiable {
            let entry: DiagramPreview.Entry
            let number: Int
            let target: CGPoint
            let isLeft: Bool
            var labelCenter: CGPoint = .zero
            var lineStart: CGPoint = .zero
            var id: DiagramPreview.Entry.ID { entry.id }
        }

        static let rowHeight: CGFloat = 38
        let device: CGRect
        let scale: CGFloat
        let columnWidth: CGFloat
        let callouts: [Callout]

        func point(_ anchor: CGPoint) -> CGPoint {
            CGPoint(x: device.minX + anchor.x * scale, y: device.minY + anchor.y * scale)
        }

        init(model: ShuttleModel, buttons: [DiagramPreview.Entry], viewport: CGSize) {
            let drawingSize = DeviceIllustration.annotationSize(for: model)
            let width = viewport.width
            let height = viewport.height
            let columnWidth = min(210, width * 0.28)
            let deviceWidth = max(0, width - 2 * (columnWidth + 24))
            let padding: CGFloat = 8
            let scale = max(0, min(deviceWidth / drawingSize.width, (height - padding * 2) / drawingSize.height, 1))
            let device = CGRect(
                x: (width - drawingSize.width * scale) / 2, y: (height - drawingSize.height * scale) / 2,
                width: drawingSize.width * scale, height: drawingSize.height * scale
            )
            self.device = device
            self.scale = scale
            self.columnWidth = columnWidth

            let placed = buttons.compactMap { entry -> Callout? in
                guard case .control(.button(let number)) = entry.id,
                      let anchor = DeviceIllustration.annotationAnchors(for: [.button(number)], model: model).first else { return nil }
                return Callout(
                    entry: entry, number: number,
                    target: CGPoint(x: device.minX + anchor.x * scale, y: device.minY + anchor.y * scale),
                    isLeft: anchor.x <= drawingSize.width / 2
                )
            }

            func position(_ column: [Callout], onLeft: Bool) -> [Callout] {
                let labelX = onLeft ? columnWidth / 2 : width - columnWidth / 2
                let startX = onLeft ? columnWidth : width - columnWidth
                var lowest = padding + Self.rowHeight / 2
                return column.sorted { $0.target.y < $1.target.y }.enumerated().map { index, item in
                    let highest = height - padding - (CGFloat(column.count - index) - 0.5) * Self.rowHeight
                    let y = min(highest, max(lowest, item.target.y))
                    lowest = y + Self.rowHeight
                    var item = item
                    item.labelCenter = CGPoint(x: labelX, y: y)
                    item.lineStart = CGPoint(x: startX, y: y)
                    return item
                }
            }
            callouts = position(placed.filter(\.isLeft), onLeft: true) + position(placed.filter { !$0.isLeft }, onLeft: false)
        }
    }
}

private extension View {
    @ViewBuilder
    func previewCalloutContainer() -> some View {
        #if HAS_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            GlassEffectContainer(spacing: 0) { self }
        } else {
            self
        }
        #else
        self
        #endif
    }

    @ViewBuilder
    func previewCalloutSurface(live: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        #if HAS_LIQUID_GLASS
        if #available(macOS 26.0, *) {
            glassEffect(.regular.tint(live ? Color.accentColor.opacity(0.18) : nil).interactive(), in: shape)
        } else {
            previewCalloutBackground(live: live, in: shape)
        }
        #else
        previewCalloutBackground(live: live, in: shape)
        #endif
    }

    private func previewCalloutBackground(live: Bool, in shape: RoundedRectangle) -> some View {
        background(Color.accentColor.opacity(live ? 0.18 : 0), in: shape)
            .background(.background, in: shape)
    }

    @ViewBuilder
    func previewMappingRowSurface(highlighted: Bool, live: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6)
        let opacity = live ? 0.25 : 0.12
        if highlighted {
            #if HAS_LIQUID_GLASS
            if #available(macOS 26.0, *) {
                glassEffect(.regular.tint(Color.accentColor.opacity(opacity)).interactive(), in: shape)
            } else {
                background(.tint.opacity(opacity), in: shape)
            }
            #else
            background(.tint.opacity(opacity), in: shape)
            #endif
        } else {
            self
        }
    }
}

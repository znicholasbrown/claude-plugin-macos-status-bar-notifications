import AppKit
import SwiftUI
import SessionDotsCore

@MainActor
final class StatusItemController {
    private let item: NSStatusItem
    private let config: Config
    private let popover = NSPopover()
    private let activator = TerminalActivator()
    private var popoverModel: PopoverModel!
    private var views: [SessionView] = []
    private var pulsePhase: CGFloat = 0
    private var pulseTimer: Timer?

    var onMarkSeen: ((String) -> Void)?

    init(config: Config) {
        self.config = config
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self
        item.button?.action = #selector(togglePopover)
        popover.behavior = .transient

        // Build the popover content exactly once. Polling updates flow through the model,
        // so the hosting controller is never recreated (which previously caused flicker /
        // size oscillation while the popover was open).
        popoverModel = PopoverModel(views: views, config: config) { [weak self] id in
            guard let self else { return }
            self.onMarkSeen?(id)
            if let record = self.views.first(where: { $0.record.sessionId == id })?.record {
                self.activator.activate(record)
            }
            self.popover.performClose(nil)
        }
        let hosting = NSHostingController(rootView: SessionListView(model: popoverModel))
        // SwiftUI drives the size; setting it once here gives a determinate size before the
        // first show so the popover anchors to the status item instead of centering.
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting

        // Animate pulse for working dots.
        let t = Timer(timeInterval: 1.0 / 15.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.pulsePhase += 0.06
                if self.views.contains(where: { appearance(for: $0.display, config: self.config).pulse }) {
                    self.render()
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        pulseTimer = t
        render()
    }

    func update(_ views: [SessionView]) {
        self.views = views
        render()
        // Only push to the popover when the data actually changed, so an open popover
        // isn't invalidated every poll tick.
        if popoverModel.views != views {
            popoverModel.views = views
        }
    }

    private func render() {
        let dotDiameter: CGFloat = 8
        let spacing: CGFloat = 5
        let sidePadding: CGFloat = 4
        let height = NSStatusBar.system.thickness

        let shown = Array(views.prefix(config.maxDots))
        let overflow = views.count - shown.count
        let overflowWidth: CGFloat = overflow > 0 ? 16 : 0

        let count = CGFloat(shown.count)
        let width = max(dotDiameter,
                        sidePadding * 2 + count * dotDiameter + max(0, count - 1) * spacing + overflowWidth)

        let image = NSImage(size: NSSize(width: width, height: height))
        image.lockFocus()
        var x = sidePadding
        let y = (height - dotDiameter) / 2
        for view in shown {
            let look = appearance(for: view.display, config: config)
            var color = look.color
            if look.pulse {
                // oscillate alpha between ~0.45 and 1.0
                let osc: Double = 0.725 + 0.275 * cos(Double(pulsePhase))
                color = RGBA(red: color.red, green: color.green, blue: color.blue, alpha: color.alpha * osc)
            }
            let ns = NSColor(red: CGFloat(color.red), green: CGFloat(color.green),
                             blue: CGFloat(color.blue), alpha: CGFloat(color.alpha))
            let rect = NSRect(x: x, y: y, width: dotDiameter, height: dotDiameter)
            let path = NSBezierPath(ovalIn: look.filled ? rect : rect.insetBy(dx: 0.75, dy: 0.75))
            if look.filled {
                ns.setFill(); path.fill()
            } else {
                ns.setStroke(); path.lineWidth = 1.5; path.stroke()
            }
            x += dotDiameter + spacing
        }
        if overflow > 0 {
            let text = "+\(overflow)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 9, weight: .semibold),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]
            text.draw(at: NSPoint(x: x, y: y - 1), withAttributes: attrs)
        }
        image.unlockFocus()
        image.isTemplate = false
        item.button?.image = image
        item.length = width
    }

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = item.button {
            if popoverModel.views != views { popoverModel.views = views }
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }
}

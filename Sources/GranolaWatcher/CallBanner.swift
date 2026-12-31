/// Prompts for a Granola note without taking focus from the call.
import AppKit
import os

@MainActor
final class CallBanner: NSObject {
    private let logger = Logger()
    private var panel: NSPanel?

    func promptToRecord() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            logger.error("No screen available for the Signal call prompt.")
            return
        }
        panel?.orderOut(nil)
        let panel = makePanel()
        self.panel = panel
        let frame = screen.visibleFrame
        var destination = panel.frame
        destination.origin.x = frame.maxX - destination.width - 16
        destination.origin.y = frame.maxY - destination.height - 16
        let offset: CGFloat = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 18
        panel.setFrame(destination.offsetBy(dx: offset, dy: 0), display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.24
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
            if offset > 0 { panel.animator().setFrame(destination, display: true) }
        }
        NSSound(named: "Tink")?.play()
    }

    @objc func dismiss() {
        guard let panel else { return }
        // The completion owns only this panel, even if another call starts.
        self.panel = nil
        panel.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            panel.animator().alphaValue = 0
        } completionHandler: {
            Task { @MainActor in panel.orderOut(nil) }
        }
    }

    @objc func startGranolaNote(_ sender: Any) {
        let started = Date.now
        dismiss()
        guard let url = URL(string: "granola://new-document?creation_source=granola-watcher"),
              NSWorkspace.shared.open(url) else {
            logger.error("Could not open a new note. Check that Granola is installed.")
            return
        }
        // Only the Signal banner sends a button. The menu sends an NSMenuItem.
        guard sender is NSButton else { return }
        let pending = URL.applicationSupportDirectory.appending(path: "GranolaWatcher/Pending")
        do {
            try FileManager.default.createDirectory(at: pending, withIntermediateDirectories: true)
            try Data().write(to: pending.appending(path: started.ISO8601Format()), options: .withoutOverwriting)
        } catch {
            logger.error("Could not queue the Signal note for Notion. \(error.localizedDescription, privacy: .public)")
        }
    }

    private func makePanel() -> NSPanel {
        let bounds = NSRect(x: 0, y: 0, width: 344, height: 66)
        let panel = NSPanel(
            contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.contentView = makeBackground(for: makeContent(in: bounds))
        return panel
    }

    private func makeContent(in bounds: NSRect) -> NSView {
        let content = NSView(frame: bounds)
        let icon = NSImageView(image: NSApp.applicationIconImage)
        let title = NSTextField(labelWithString: "Signal call active")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        title.textColor = .labelColor
        let question = NSTextField(labelWithString: "Record in Granola?")
        question.font = .systemFont(ofSize: 12, weight: .regular)
        question.textColor = .secondaryLabelColor
        let message = NSStackView(views: [title, question])
        message.orientation = .vertical
        message.alignment = .leading
        message.distribution = .fill
        message.spacing = 2

        let spacer = NSView()
        let row = NSStackView(views: [icon, message, spacer, makeActions()])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        row.spacing = 0
        row.setCustomSpacing(12, after: icon)
        row.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(row)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 40),
            icon.heightAnchor.constraint(equalToConstant: 40),
            spacer.widthAnchor.constraint(greaterThanOrEqualToConstant: 12),
            row.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            row.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])
        return content
    }

    private func makeActions() -> NSStackView {
        let record = AccentPillButton(title: "Record", target: self, action: #selector(startGranolaNote))
        record.attributedTitle = NSAttributedString(string: record.title, attributes: [
            .font: NSFont.systemFont(ofSize: 12.5, weight: .semibold),
            .foregroundColor: NSColor.white,
        ])
        record.setAccessibilityLabel("Record in Granola")

        let close = CloseCircleButton(title: "", target: self, action: #selector(dismiss))
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "Dismiss")?
            .withSymbolConfiguration(.init(pointSize: 10, weight: .semibold))
        close.imagePosition = .imageOnly
        close.contentTintColor = .secondaryLabelColor
        close.setAccessibilityLabel("Dismiss")
        close.toolTip = "Dismiss"

        for button in [record, close] {
            button.isBordered = false
            button.addTrackingArea(NSTrackingArea(
                rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                owner: button, userInfo: nil
            ))
        }
        let actions = NSStackView(views: [record, close])
        actions.orientation = .horizontal
        actions.alignment = .centerY
        actions.spacing = 8
        return actions
    }

    private func makeBackground(for content: NSView) -> NSView {
        let radius: CGFloat = 20
        let opaque = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        // Resolve glass at runtime so the macOS 15 SDK can build the app.
        if !opaque, let glassType = NSClassFromString("NSGlassEffectView") as? NSView.Type {
            let glass = glassType.init(frame: content.bounds)
            if glass.responds(to: NSSelectorFromString("setContentView:")),
               glass.responds(to: NSSelectorFromString("setCornerRadius:")) {
                glass.setValue(radius, forKey: "cornerRadius")
                glass.setValue(content, forKey: "contentView")
                return glass
            }
        }

        let card = BannerBackground(frame: content.bounds)
        card.wantsLayer = true
        card.layer?.cornerRadius = radius
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        if opaque {
            card.fillColor = .windowBackgroundColor
            card.addSubview(content)
        } else {
            let blur = NSVisualEffectView(frame: content.bounds)
            blur.material = .hudWindow
            blur.blendingMode = .behindWindow
            blur.state = .active
            card.addSubview(blur)
            blur.addSubview(content)
        }
        return card
    }
}

private final class BannerBackground: NSView {
    var fillColor: NSColor = .clear
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = fillColor.cgColor
        layer?.borderWidth = 1 / (window?.backingScaleFactor ?? 1)
        layer?.borderColor = NSColor.separatorColor.cgColor
    }
}

private class BannerButton: NSButton {
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsets() }

    private(set) var isHovered = false {
        didSet { needsDisplay = true }
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
}

private final class AccentPillButton: BannerButton {
    override var intrinsicContentSize: NSSize {
        NSSize(width: ceil(attributedTitle.size().width) + 28, height: 28)
    }

    override func draw(_ dirtyRect: NSRect) {
        let pill = NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14)
        NSColor.controlAccentColor.setFill()
        pill.fill()
        if isHighlighted || isHovered {
            (isHighlighted ? NSColor.black : .white).withAlphaComponent(0.15).setFill()
            pill.fill()
        }
        let size = attributedTitle.size()
        attributedTitle.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2))
    }
}

private final class CloseCircleButton: BannerButton {
    override var intrinsicContentSize: NSSize { NSSize(width: 24, height: 24) }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered || isHighlighted {
            NSColor.labelColor.withAlphaComponent(isHighlighted ? 0.18 : 0.10).setFill()
            NSBezierPath(ovalIn: bounds).fill()
        }
        super.draw(dirtyRect)
    }
}

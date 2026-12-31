/// Shows a Signal call prompt without activating the app or requesting notification access.
import AppKit
import os

@MainActor
final class CallBanner: NSObject {
    private let logger = Logger()
    private lazy var panel = makePanel()

    func promptToRecord() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            logger.error("No screen available for the Signal call prompt.")
            return
        }
        let frame = screen.visibleFrame
        panel.setFrameTopLeftPoint(NSPoint(x: frame.maxX - panel.frame.width - 16, y: frame.maxY - 16))
        panel.orderFrontRegardless()
        NSSound(named: "Tink")?.play()
    }

    @objc func dismiss() {
        panel.orderOut(nil)
    }

    @objc func startGranolaNote() {
        dismiss()
        let url = URL(string: "granola://new-document?creation_source=granola-watcher")!
        if !NSWorkspace.shared.open(url) {
            logger.error("Could not open a new note. Check that Granola is installed.")
        }
    }

    private func makePanel() -> NSPanel {
        let bounds = NSRect(x: 0, y: 0, width: 350, height: 74)
        let panel = NSPanel(
            contentRect: bounds, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        let card = NSVisualEffectView(frame: bounds)
        card.material = .hudWindow
        card.blendingMode = .behindWindow
        card.state = .active
        card.wantsLayer = true
        card.layer?.cornerRadius = 16
        card.layer?.masksToBounds = true
        card.layer?.borderWidth = 1 / panel.backingScaleFactor
        card.layer?.borderColor = NSColor.separatorColor.cgColor
        panel.contentView = card

        let icon = NSImageView(image: NSApp.applicationIconImage)
        let title = NSTextField(labelWithString: "Signal call active")
        title.font = .systemFont(ofSize: 13, weight: .semibold)
        let question = NSTextField(labelWithString: "Record this call in Granola?")
        question.font = .systemFont(ofSize: 12)
        question.textColor = .secondaryLabelColor
        let message = NSStackView(views: [title, question])
        message.orientation = .vertical
        message.alignment = .leading
        message.spacing = 3

        let record = NSButton(title: "Record", target: self, action: #selector(startGranolaNote))
        record.bezelColor = .controlAccentColor
        let dismiss = NSButton(title: "Dismiss", target: self, action: #selector(self.dismiss))
        dismiss.isBordered = false
        dismiss.contentTintColor = .secondaryLabelColor
        dismiss.font = .systemFont(ofSize: 12)
        let actions = NSStackView(views: [record, dismiss])
        actions.orientation = .vertical
        actions.alignment = .centerX
        actions.spacing = 4

        let row = NSStackView(views: [icon, message, actions])
        row.distribution = .equalSpacing
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 40),
            icon.heightAnchor.constraint(equalToConstant: 40),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            row.centerYAnchor.constraint(equalTo: card.centerYAnchor),
        ])
        return panel
    }
}

import AppKit

/// SitUp's own pop-up, drawn like a macOS notification in the top-right corner.
///
/// It is used instead of the system Notification Centre because macOS refuses
/// notifications from apps without a paid developer signature. It also behaves
/// better for this job: it stays up until you sit up, it is not hidden by Focus
/// modes, and it shows on every Space, including over full-screen apps.
final class SlouchBanner {
    private var panel: NSPanel?
    private let titleLabel = NSTextField(labelWithString: "")
    private let bodyLabel = NSTextField(labelWithString: "")
    private let iconView = NSImageView()
    private let closeButton = NSButton()
    /// Set when you close the pop-up with its x; it stays closed until `hide()`
    /// is called (the episode is over) or a `show` that is allowed to reopen it.
    private(set) var dismissed = false
    /// Called when the banner is clicked.
    var onClick: (() -> Void)?

    private let size = NSSize(width: 344, height: 74)
    /// 0 = top-right corner, 1 = just below it, so two banners can show at once.
    private let slot: Int
    private let symbol: String

    init(slot: Int = 0, symbol: String = "exclamationmark.triangle.fill") {
        self.slot = slot
        self.symbol = symbol
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    /// `reopen: false` keeps a pop-up you closed closed (used for updates that
    /// arrive every frame); a fresh alert passes `true` and brings it back.
    func show(title: String, body: String, urgent: Bool, reopen: Bool = true) {
        if reopen { dismissed = false }
        guard !dismissed else { return }
        let panel = self.panel ?? makePanel()
        self.panel = panel
        titleLabel.stringValue = title
        bodyLabel.stringValue = body
        var image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        image = image?.withSymbolConfiguration(.init(pointSize: 22, weight: .semibold)
            .applying(.init(paletteColors: [urgent ? .systemRed : .systemOrange])))
        iconView.image = image

        guard let screen = NSScreen.main else { return }
        let visible = screen.visibleFrame
        let target = NSRect(x: visible.maxX - size.width - 12,
                            y: visible.maxY - size.height - 12 - CGFloat(slot) * (size.height + 10),
                            width: size.width, height: size.height)
        if panel.isVisible {
            panel.setFrame(target, display: true)
            return
        }
        // Slide in from the right edge.
        panel.setFrame(target.offsetBy(dx: size.width + 24, dy: 0), display: false)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(target, display: true)
            panel.animator().alphaValue = 1
        }
    }

    func hide() {
        dismissed = false
        slideAway()
    }

    /// Closed with the x: hide and stay hidden.
    @objc private func close() {
        slideAway()
        dismissed = true
    }

    private func slideAway() {
        guard let panel, panel.isVisible else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.22
            panel.animator().alphaValue = 0
        }, completionHandler: {
            panel.orderOut(nil)
        })
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovable = false

        let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        background.material = .popover
        background.state = .active
        background.blendingMode = .behindWindow
        background.wantsLayer = true
        background.layer?.cornerRadius = 16
        background.layer?.masksToBounds = true
        background.autoresizingMask = [.width, .height]

        iconView.frame = NSRect(x: 16, y: (size.height - 32) / 2, width: 32, height: 32)
        titleLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        titleLabel.frame = NSRect(x: 60, y: 39, width: size.width - 92, height: 18)
        bodyLabel.font = .systemFont(ofSize: 12)
        bodyLabel.textColor = .secondaryLabelColor
        bodyLabel.frame = NSRect(x: 60, y: 18, width: size.width - 76, height: 17)
        bodyLabel.lineBreakMode = .byTruncatingTail
        closeButton.frame = NSRect(x: size.width - 28, y: size.height - 28, width: 18, height: 18)
        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close")?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular)
                .applying(.init(paletteColors: [.secondaryLabelColor])))
        closeButton.imagePosition = .imageOnly
        closeButton.target = self
        closeButton.action = #selector(close)
        closeButton.toolTip = "Close"
        for view in [iconView, titleLabel, bodyLabel, closeButton] { background.addSubview(view) }

        let click = NSClickGestureRecognizer(target: self, action: #selector(clicked(_:)))
        background.addGestureRecognizer(click)
        panel.contentView = background
        return panel
    }

    @objc private func clicked(_ gesture: NSClickGestureRecognizer) {
        if let view = gesture.view, closeButton.frame.insetBy(dx: -6, dy: -6).contains(gesture.location(in: view)) {
            close()
            return
        }
        hide()
        onClick?()
    }
}

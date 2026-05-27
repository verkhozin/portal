import AppKit

/// Hover overlay shown over a pin when it is interactive (i.e. not currently clicking through).
///
/// Layout:
///   - dimmed background covering the whole pin
///   - close (✕) button anchored top-right
///   - hint "⌘+drag to move · ⌥ click-through" anchored bottom-center (auto-hidden on narrow pins)
///
/// The dim area does NOT capture `mouseDown` — events propagate through to `PinView`,
/// which forwards them to the source application. Only the close button captures clicks.
final class PinOverlayView: NSView {
    var onClose: (() -> Void)?

    private let dimView = NSView()
    private let closeButton = NSButton()
    private let hintLabel = NSTextField(labelWithString: "⌘+drag to move · ⌥ click-through")

    init() {
        super.init(frame: .zero)
        setup()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        wantsLayer = true

        dimView.wantsLayer = true
        dimView.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.45).cgColor
        dimView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(dimView)

        let xmark = NSImage(
            systemSymbolName: "xmark.circle.fill",
            accessibilityDescription: "Close pin"
        )
        closeButton.image = xmark
        closeButton.imageScaling = .scaleProportionallyUpOrDown
        closeButton.isBordered = false
        closeButton.bezelStyle = .regularSquare
        closeButton.contentTintColor = NSColor.white.withAlphaComponent(0.9)
        closeButton.target = self
        closeButton.action = #selector(handleClose)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(closeButton)

        hintLabel.textColor = NSColor.white.withAlphaComponent(0.9)
        hintLabel.font = .systemFont(ofSize: 12, weight: .medium)
        hintLabel.alignment = .center
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.maximumNumberOfLines = 1
        hintLabel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hintLabel)

        NSLayoutConstraint.activate([
            dimView.topAnchor.constraint(equalTo: topAnchor),
            dimView.leadingAnchor.constraint(equalTo: leadingAnchor),
            dimView.trailingAnchor.constraint(equalTo: trailingAnchor),
            dimView.bottomAnchor.constraint(equalTo: bottomAnchor),

            closeButton.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            closeButton.widthAnchor.constraint(equalToConstant: 26),
            closeButton.heightAnchor.constraint(equalToConstant: 26),

            hintLabel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            hintLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 12),
            hintLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
            hintLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
        ])
    }

    override func layout() {
        super.layout()
        // Hide hint on narrow pins so it doesn't get squashed under the close button.
        hintLabel.isHidden = bounds.width < 220 || bounds.height < 90
    }

    @objc private func handleClose() {
        onClose?()
    }
}

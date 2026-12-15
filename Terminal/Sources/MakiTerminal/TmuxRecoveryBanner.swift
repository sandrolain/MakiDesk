import AppKit

/// A strip at the bottom of a pane whose saved tmux session could not be
/// verified on restore. It offers the two explicit ways out: choose an
/// existing MakiDesk tmux session for this pane, or close the pane.
final class TmuxRecoveryBanner: NSView {
    var onChooseSession: ((NSButton) -> Void)?
    var onClosePane: (() -> Void)?

    private let message = NSTextField(labelWithString: "This tmux session could not be verified.")
    private let chooseButton = NSButton(title: "Choose Session…", target: nil, action: nil)
    private let closeButton = NSButton(title: "Close Pane", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.cornerRadius = 9
        layer?.borderWidth = 0.7

        message.translatesAutoresizingMaskIntoConstraints = false
        message.font = .systemFont(ofSize: 12, weight: .medium)
        message.lineBreakMode = .byTruncatingTail
        message.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for button in [chooseButton, closeButton] {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.font = .systemFont(ofSize: 11, weight: .medium)
        }
        chooseButton.target = self
        chooseButton.action = #selector(chooseAction(_:))
        closeButton.target = self
        closeButton.action = #selector(closeAction(_:))

        let row = NSStackView(views: [message, chooseButton, closeButton])
        row.translatesAutoresizingMaskIntoConstraints = false
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("not used")
    }

    /// Uses the selected theme's surface, border and text tokens, so the
    /// strip follows the same palette as the sidebar and the title bar.
    func apply(theme: TerminalUITheme) {
        layer?.backgroundColor = theme.surfaceSelected.cgColor
        layer?.borderColor = theme.border.cgColor
        message.textColor = theme.text
        chooseButton.contentTintColor = theme.accent
        closeButton.contentTintColor = theme.subtext
    }

    @objc private func chooseAction(_ sender: NSButton) {
        onChooseSession?(sender)
    }

    @objc private func closeAction(_ sender: NSButton) {
        onClosePane?()
    }
}

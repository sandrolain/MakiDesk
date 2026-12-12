import AppKit
import SwiftUI

/// A read-only text view for logs and inspect JSON. `NSTextView` is used
/// instead of a SwiftUI `Text` tree so a fast stream does not rebuild a view
/// for every line.
struct DockerTextView: NSViewRepresentable {
    var text: String
    var theme: DockerUITheme
    var followsOutput: Bool = false
    var searchable: Bool = false
    var syntaxHighlighted: Bool = false
    var ansiFormatted: Bool = false

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.autohidesScrollers = true

        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.drawsBackground = false
        textView.isRichText = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.textContainerInset = NSSize(width: 10, height: 8)
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.widthTracksTextView = true
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                  height: CGFloat.greatestFiniteMagnitude)
        textView.minSize = .zero
        textView.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        textView.textColor = NSColor(theme.text)
        textView.insertionPointColor = NSColor(theme.accent)
        textView.string = text
        scroll.documentView = textView
        context.coordinator.textView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = context.coordinator.textView else { return }
        let colour = NSColor(theme.text)
        let font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        textView.textColor = colour
        textView.font = font
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: colour,
        ]
        let themeChanged = context.coordinator.theme != theme
        let syntaxModeChanged = context.coordinator.syntaxHighlighted != syntaxHighlighted
        let previous = textView.string
        let textChanged = ansiFormatted
            ? context.coordinator.ansiSource != text
            : previous != text
        var didAppend = false
        if ansiFormatted {
            let sourceChanged = context.coordinator.ansiSource != text
            if sourceChanged || themeChanged {
                let canAppend = sourceChanged && themeChanged == false
                    && context.coordinator.ansiSource.map(text.hasPrefix) == true
                let rendered = context.coordinator.renderANSI(
                    text,
                    appending: canAppend,
                    theme: theme,
                    font: font,
                    baseAttributes: attributes
                )
                if canAppend {
                    textView.textStorage?.append(rendered)
                    didAppend = true
                } else {
                    textView.textStorage?.setAttributedString(rendered)
                }
                context.coordinator.ansiSource = text
            }
        } else if textChanged {
            // Logs only grow while their buffer is below the limit; append the
            // new suffix instead of rebuilding a 20k-line string on every tick.
            if syntaxHighlighted == false, previous.isEmpty == false, text.hasPrefix(previous),
               let storage = textView.textStorage {
                let suffix = String(text.dropFirst(previous.count))
                storage.append(NSAttributedString(string: suffix, attributes: attributes))
                didAppend = true
            } else {
                textView.string = text
            }
        }
        if textChanged || themeChanged || syntaxModeChanged {
            context.coordinator.theme = theme
            context.coordinator.syntaxHighlighted = syntaxHighlighted
            let whole = NSRange(location: 0, length: textView.textStorage?.length ?? 0)
            if didAppend == false, whole.length > 0, ansiFormatted == false {
                textView.textStorage?.setAttributes(attributes, range: whole)
            }
            if syntaxHighlighted && (textChanged || themeChanged || syntaxModeChanged) {
                context.coordinator.highlight(text, theme: theme, font: font,
                                              baseAttributes: attributes)
            } else {
                context.coordinator.cancelHighlighting()
            }
        }
        if textChanged {
            if followsOutput {
                textView.scrollToEndOfDocument(nil)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        weak var textView: NSTextView?
        var theme: DockerUITheme?
        var syntaxHighlighted = false
        var ansiSource: String?
        private var ansiStyle = ANSIStyle()
        private var pendingANSI = ""
        private var revision: UInt64 = 0
        private var syntaxWork: DispatchWorkItem?
        private let syntaxQueue = DispatchQueue(label: "com.makidesk.docker-json-syntax",
                                                qos: .userInitiated)

        deinit {
            syntaxWork?.cancel()
        }

        func cancelHighlighting() {
            revision &+= 1
            syntaxWork?.cancel()
            syntaxWork = nil
        }

        func renderANSI(_ source: String,
                        appending: Bool,
                        theme: DockerUITheme,
                        font: NSFont,
                        baseAttributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
            if appending == false {
                ansiStyle = ANSIStyle()
                pendingANSI = ""
            }
            let input: String
            if appending {
                input = pendingANSI + (ansiSource.map { String(source.dropFirst($0.count)) } ?? source)
            } else {
                input = source
            }
            pendingANSI = ""

            let output = NSMutableAttributedString(string: "")
            let characters = input as NSString
            var index = 0
            var runStart = 0
            while index < characters.length {
                guard characters.character(at: index) == 0x1B else {
                    index += 1
                    continue
                }
                if index + 1 >= characters.length {
                    pendingANSI = characters.substring(from: index)
                    break
                }
                guard characters.character(at: index + 1) == 0x5B else {
                    index += 1
                    continue
                }
                var end = index + 2
                while end < characters.length,
                      !(characters.character(at: end) >= 0x40
                        && characters.character(at: end) <= 0x7E) {
                    end += 1
                }
                guard end < characters.length else {
                    pendingANSI = characters.substring(from: index)
                    break
                }
                if runStart < index {
                    appendANSIText(characters.substring(with: NSRange(location: runStart,
                                                                      length: index - runStart)),
                                   to: output, theme: theme, font: font,
                                   baseAttributes: baseAttributes)
                }
                if characters.character(at: end) == 0x6D {
                    let parameters = characters.substring(with: NSRange(location: index + 2,
                                                                          length: end - index - 2))
                    applyANSI(parameters)
                } else {
                    // Strip other CSI control sequences from the display too.
                }
                index = end + 1
                runStart = index
            }
            if runStart < index {
                appendANSIText(characters.substring(with: NSRange(location: runStart,
                                                                  length: index - runStart)),
                               to: output, theme: theme, font: font,
                               baseAttributes: baseAttributes)
            } else if index == characters.length, runStart < characters.length {
                appendANSIText(characters.substring(from: runStart), to: output,
                               theme: theme, font: font, baseAttributes: baseAttributes)
            }
            return output
        }

        private struct ANSIStyle {
            var foreground: NSColor?
            var background: NSColor?
            var bold = false
        }

        private func appendANSIText(_ text: String,
                                   to output: NSMutableAttributedString,
                                   theme: DockerUITheme,
                                   font: NSFont,
                                   baseAttributes: [NSAttributedString.Key: Any]) {
            guard text.isEmpty == false else { return }
            var attributes = baseAttributes
            attributes[.foregroundColor] = ansiStyle.foreground ?? NSColor(theme.text)
            if let background = ansiStyle.background { attributes[.backgroundColor] = background }
            if ansiStyle.bold {
                attributes[.font] = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
            }
            output.append(NSAttributedString(string: text, attributes: attributes))
        }

        private func applyANSI(_ parameters: String) {
            let values = parameters.split(separator: ";", omittingEmptySubsequences: false)
                .map { Int($0) ?? 0 }
            var index = 0
            while index < max(1, values.count) {
                let code = values.isEmpty ? 0 : values[index]
                switch code {
                case 0: ansiStyle = ANSIStyle()
                case 1: ansiStyle.bold = true
                case 22: ansiStyle.bold = false
                case 30...37: ansiStyle.foreground = ansiColor(code - 30, bright: false)
                case 39: ansiStyle.foreground = nil
                case 40...47: ansiStyle.background = ansiColor(code - 40, bright: false)
                case 49: ansiStyle.background = nil
                case 90...97: ansiStyle.foreground = ansiColor(code - 90, bright: true)
                case 100...107: ansiStyle.background = ansiColor(code - 100, bright: true)
                case 38, 48:
                    guard index + 2 < values.count else { break }
                    let isForeground = code == 38
                    let mode = values[index + 1]
                    let color: NSColor?
                    if mode == 5 {
                        color = index + 2 < values.count ? ansi256Color(values[index + 2]) : nil
                        index += 2
                    } else if mode == 2, index + 4 < values.count {
                        color = NSColor(srgbRed: CGFloat(values[index + 2]) / 255,
                                        green: CGFloat(values[index + 3]) / 255,
                                        blue: CGFloat(values[index + 4]) / 255,
                                        alpha: 1)
                        index += 4
                    } else {
                        color = nil
                    }
                    if isForeground { ansiStyle.foreground = color }
                    else { ansiStyle.background = color }
                default: break
                }
                index += 1
            }
        }

        private func ansiColor(_ index: Int, bright: Bool) -> NSColor {
            let normal: [[CGFloat]] = [
                [0.0, 0.0, 0.0], [0.80, 0.22, 0.20], [0.30, 0.68, 0.34],
                [0.82, 0.67, 0.26], [0.26, 0.48, 0.78], [0.68, 0.34, 0.65],
                [0.25, 0.66, 0.67], [0.82, 0.82, 0.82],
            ]
            let light: [[CGFloat]] = [
                [0.45, 0.45, 0.45], [1.0, 0.35, 0.32], [0.48, 0.84, 0.50],
                [1.0, 0.82, 0.42], [0.42, 0.64, 1.0], [0.88, 0.50, 0.82],
                [0.42, 0.83, 0.85], [1.0, 1.0, 1.0],
            ]
            let rgb = (bright ? light : normal)[min(max(index, 0), 7)]
            return NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
        }

        private func ansi256Color(_ value: Int) -> NSColor? {
            guard (0...255).contains(value) else { return nil }
            if value < 16 { return ansiColor(value % 8, bright: value >= 8) }
            if value >= 232 {
                let level = CGFloat(8 + (value - 232) * 10) / 255
                return NSColor(srgbRed: level, green: level, blue: level, alpha: 1)
            }
            let color = value - 16
            let levels: [CGFloat] = [0, 95, 135, 175, 215, 255]
            return NSColor(srgbRed: levels[color / 36] / 255,
                           green: levels[(color / 6) % 6] / 255,
                           blue: levels[color % 6] / 255,
                           alpha: 1)
        }

        func highlight(_ source: String, theme: DockerUITheme, font: NSFont,
                       baseAttributes: [NSAttributedString.Key: Any]) {
            cancelHighlighting()
            guard source.utf16.count <= 300_000 else { return }
            let currentRevision = revision
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let tokens = Self.tokens(in: source)
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.revision == currentRevision,
                          self.syntaxHighlighted, let textView = self.textView,
                          textView.string == source, let storage = textView.textStorage else { return }
                    storage.beginEditing()
                    let fullRange = NSRange(location: 0, length: storage.length)
                    if fullRange.length > 0 {
                        storage.setAttributes(baseAttributes, range: fullRange)
                    }
                    for token in tokens {
                        storage.addAttribute(.foregroundColor,
                                             value: Self.color(for: token.kind, theme: theme),
                                             range: token.range)
                    }
                    storage.endEditing()
                }
            }
            syntaxWork = work
            syntaxQueue.async(execute: work)
        }

        private enum TokenKind {
            case key, string, number, literal, punctuation
        }

        private struct Token {
            let range: NSRange
            let kind: TokenKind
        }

        private static func tokens(in source: String) -> [Token] {
            let text = source as NSString
            var tokens: [Token] = []
            var index = 0
            while index < text.length {
                let value = text.character(at: index)
                if value == 0x22 {
                    let start = index
                    index += 1
                    while index < text.length {
                        let character = text.character(at: index)
                        if character == 0x5C {
                            index = min(text.length, index + 2)
                        } else if character == 0x22 {
                            index += 1
                            break
                        } else {
                            index += 1
                        }
                    }
                    var lookahead = index
                    while lookahead < text.length,
                          [0x20, 0x09, 0x0A, 0x0D].contains(text.character(at: lookahead)) {
                        lookahead += 1
                    }
                    let kind: TokenKind = lookahead < text.length
                        && text.character(at: lookahead) == 0x3A ? .key : .string
                    tokens.append(Token(range: NSRange(location: start, length: index - start),
                                        kind: kind))
                } else if [0x7B, 0x7D, 0x5B, 0x5D, 0x3A, 0x2C].contains(value) {
                    tokens.append(Token(range: NSRange(location: index, length: 1),
                                        kind: .punctuation))
                    index += 1
                } else if value == 0x2D || (value >= 0x30 && value <= 0x39) {
                    let start = index
                    index += 1
                    while index < text.length {
                        let character = text.character(at: index)
                        guard (character >= 0x30 && character <= 0x39)
                                || [0x2E, 0x45, 0x65, 0x2B, 0x2D].contains(character) else { break }
                        index += 1
                    }
                    tokens.append(Token(range: NSRange(location: start, length: index - start),
                                        kind: .number))
                } else if (value >= 0x41 && value <= 0x5A)
                            || (value >= 0x61 && value <= 0x7A) {
                    let start = index
                    while index < text.length {
                        let character = text.character(at: index)
                        guard (character >= 0x41 && character <= 0x5A)
                                || (character >= 0x61 && character <= 0x7A) else { break }
                        index += 1
                    }
                    let word = text.substring(with: NSRange(location: start, length: index - start))
                    if ["true", "false", "null"].contains(word) {
                        tokens.append(Token(range: NSRange(location: start, length: index - start),
                                            kind: .literal))
                    }
                } else {
                    index += 1
                }
            }
            return tokens
        }

        private static func color(for kind: TokenKind, theme: DockerUITheme) -> NSColor {
            let dark = theme.isDark
            let hex: String
            switch kind {
            case .key: hex = dark ? "#89DCEB" : "#179299"
            case .string: hex = dark ? "#A6E3A1" : "#40A02B"
            case .number: hex = dark ? "#FAB387" : "#FE640B"
            case .literal: hex = dark ? "#F38BA8" : "#D20F39"
            case .punctuation: return NSColor(theme.subtext)
            }
            return NSColor(hex: hex) ?? NSColor(theme.text)
        }
    }
}

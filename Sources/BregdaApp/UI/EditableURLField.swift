import AppKit
import BregdaCore
import SwiftUI

final class URLInputTextField: NSTextField {
    var onBeginEditing: (() -> Void)?
    var isExplicitlyActivating = false

    override var mouseDownCanMoveWindow: Bool { false }

    override var acceptsFirstResponder: Bool {
        isExplicitlyActivating || currentEditor() != nil
    }

    override func mouseDown(with event: NSEvent) {
        isExplicitlyActivating = true
        cell?.isScrollable = true
        lineBreakMode = .byClipping
        super.mouseDown(with: event)
        isExplicitlyActivating = false
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            onBeginEditing?()
        }
        return ok
    }
}

struct EditableURLField: NSViewRepresentable {
    let text: String
    let displayURL: URL?
    let isEditing: Bool
    let focusRequestID: Int
    let selectAllOnFocus: Bool
    let resignFocusRequestID: Int
    let onTextChange: (String) -> Void
    let onBeginEditing: () -> Void
    let onEndEditing: () -> Void

    func makeNSView(context: Context) -> URLInputTextField {
        let field = URLInputTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.isEditable = true
        field.isSelectable = true
        field.usesSingleLineMode = true
        field.cell?.isScrollable = false
        field.cell?.wraps = false
        field.lineBreakMode = .byTruncatingMiddle
        field.placeholderString = "Paste or enter a URL…"
        field.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        field.textColor = .labelColor
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.delegate = context.coordinator
        field.onBeginEditing = { [weak coordinator = context.coordinator] in
            coordinator?.notifyBeginEditing()
        }
        return field
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onTextChange: onTextChange,
            onBeginEditing: onBeginEditing,
            onEndEditing: onEndEditing
        )
    }

    func updateNSView(_ nsView: URLInputTextField, context: Context) {
        let coordinator = context.coordinator
        coordinator.onTextChange = onTextChange
        coordinator.onBeginEditing = onBeginEditing
        coordinator.onEndEditing = onEndEditing
        nsView.onBeginEditing = { [weak coordinator] in
            coordinator?.notifyBeginEditing()
        }

        if resignFocusRequestID != coordinator.lastResignFocusRequestID {
            coordinator.lastResignFocusRequestID = resignFocusRequestID
            if nsView.currentEditor() != nil {
                coordinator.isSyncingFromModel = true
                nsView.window?.makeFirstResponder(nil)
                coordinator.isSyncingFromModel = false
            }
            coordinator.resetBeginTracking()
        }

        if focusRequestID != coordinator.lastFocusRequestID {
            coordinator.lastFocusRequestID = focusRequestID
            let latestText = text
            let shouldSelectAll = selectAllOnFocus
            DispatchQueue.main.async {
                guard let window = nsView.window, window.isVisible else { return }
                coordinator.isSyncingFromModel = true
                nsView.cell?.isScrollable = true
                nsView.lineBreakMode = .byClipping
                nsView.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
                nsView.textColor = .labelColor
                nsView.stringValue = latestText
                coordinator.isSyncingFromModel = false
                nsView.isExplicitlyActivating = true
                window.makeFirstResponder(nsView)
                nsView.isExplicitlyActivating = false
                if let editor = nsView.currentEditor() as? NSTextView {
                    editor.typingAttributes = [
                        .font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular),
                        .foregroundColor: NSColor.labelColor,
                    ]
                    if shouldSelectAll {
                        editor.selectAll(nil)
                    } else {
                        editor.selectedRange = NSRange(location: nsView.stringValue.utf16.count, length: 0)
                    }
                }
            }
        }

        if let editor = nsView.currentEditor() as? NSTextView, editor.hasMarkedText() {
            return
        }

        if isEditing || nsView.currentEditor() != nil {
            nsView.cell?.isScrollable = true
            nsView.lineBreakMode = .byClipping
            if let editor = nsView.currentEditor() as? NSTextView {
                editor.typingAttributes = [
                    .font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular),
                    .foregroundColor: NSColor.labelColor,
                ]
            }
            if nsView.stringValue != text {
                coordinator.isSyncingFromModel = true
                nsView.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
                nsView.textColor = .labelColor
                nsView.stringValue = text
                coordinator.isSyncingFromModel = false
            }
        } else {
            nsView.cell?.isScrollable = false
            nsView.lineBreakMode = .byTruncatingMiddle
            let styled = Self.makeStyledAttributedURL(raw: text, displayURL: displayURL)
            if nsView.attributedStringValue != styled {
                coordinator.isSyncingFromModel = true
                nsView.attributedStringValue = styled
                coordinator.isSyncingFromModel = false
            }
        }
    }

    static func makeStyledAttributedURL(raw: String, displayURL: URL?) -> NSAttributedString {
        let targetString = displayURL?.absoluteString ?? raw
        if targetString.isEmpty {
            return NSAttributedString(string: "")
        }

        let baseFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        let hostFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .semibold)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        let baseAttrs: [NSAttributedString.Key: Any] = [
            .font: baseFont,
            .foregroundColor: NSColor.secondaryLabelColor,
            .paragraphStyle: paragraph,
        ]
        let result = NSMutableAttributedString(string: targetString, attributes: baseAttrs)

        if let schemeRange = targetString.range(of: "://") {
            let prefixRange = targetString.startIndex..<schemeRange.upperBound
            let prefixNS = NSRange(prefixRange, in: targetString)
            result.addAttribute(.foregroundColor, value: NSColor.tertiaryLabelColor, range: prefixNS)

            let afterScheme = targetString[schemeRange.upperBound...]
            let hostEnd = afterScheme.firstIndex(where: { "/?#:".contains($0) }) ?? targetString.endIndex
            if schemeRange.upperBound < hostEnd {
                let hostNS = NSRange(schemeRange.upperBound..<hostEnd, in: targetString)
                result.addAttributes([
                    .foregroundColor: NSColor.labelColor,
                    .font: hostFont,
                ], range: hostNS)
            }
        }

        return result
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var isSyncingFromModel = false
        var lastFocusRequestID = 0
        var lastResignFocusRequestID = 0
        var onTextChange: (String) -> Void
        var onBeginEditing: () -> Void
        var onEndEditing: () -> Void
        private var didNotifyBegin = false

        init(
            onTextChange: @escaping (String) -> Void,
            onBeginEditing: @escaping () -> Void,
            onEndEditing: @escaping () -> Void
        ) {
            self.onTextChange = onTextChange
            self.onBeginEditing = onBeginEditing
            self.onEndEditing = onEndEditing
        }

        func resetBeginTracking() {
            didNotifyBegin = false
        }

        func notifyBeginEditing() {
            guard !didNotifyBegin else { return }
            didNotifyBegin = true
            onBeginEditing()
        }

        func controlTextDidBeginEditing(_ obj: Notification) {
            notifyBeginEditing()
        }

        func controlTextDidChange(_ obj: Notification) {
            guard !isSyncingFromModel,
                  let field = obj.object as? NSTextField
            else { return }
            onTextChange(field.stringValue)
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            didNotifyBegin = false
            guard !isSyncingFromModel,
                  let field = obj.object as? NSTextField,
                  let window = field.window,
                  window.isVisible,
                  window.isKeyWindow
            else { return }
            onEndEditing()
        }
    }
}
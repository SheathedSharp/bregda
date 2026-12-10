import AppKit
import BregdaCore
import Carbon.HIToolbox
import SwiftUI

@MainActor
public final class ShortcutRecorderSession {
    public var isRecording = false {
        didSet { notifyChange?() }
    }
    public var validationHint: String? {
        didSet { notifyChange?() }
    }
    public var keyMonitor: Any?

    public var notifyChange: (() -> Void)?

    public init() {}

    public func stopRecording(onRecordingChange: (Bool) -> Void) {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        validationHint = nil
        if isRecording {
            isRecording = false
            onRecordingChange(false)
        }
    }
}

public struct ShortcutRecorderView: View {
    let shortcut: GlobalShortcut?
    let registrationState: HotKeyRegistrationState
    let onChange: (GlobalShortcut?) -> Void
    let onResetDefault: () -> Void
    let onRecordingChange: (Bool) -> Void
    let session: ShortcutRecorderSession

    public init(
        shortcut: GlobalShortcut?,
        registrationState: HotKeyRegistrationState,
        session: ShortcutRecorderSession,
        onChange: @escaping (GlobalShortcut?) -> Void,
        onResetDefault: @escaping () -> Void,
        onRecordingChange: @escaping (Bool) -> Void
    ) {
        self.shortcut = shortcut
        self.registrationState = registrationState
        self.session = session
        self.onChange = onChange
        self.onResetDefault = onResetDefault
        self.onRecordingChange = onRecordingChange
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button(action: toggleRecording) {
                    Text(recorderLabel)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(
                                    session.isRecording ? Color.accentColor : Color.primary.opacity(0.12),
                                    lineWidth: session.isRecording ? 1.5 : 0.75
                                )
                        )
                }
                .buttonStyle(.plain)

                if shortcut != nil {
                    Button("Clear") {
                        session.stopRecording(onRecordingChange: onRecordingChange)
                        onChange(nil)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }

                if shortcut != GlobalShortcut.defaultOpenPicker {
                    Button("Reset") {
                        session.stopRecording(onRecordingChange: onRecordingChange)
                        onResetDefault()
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                }
            }

            statusRow
        }
        .onDisappear {
            session.stopRecording(onRecordingChange: onRecordingChange)
        }
    }

    private var recorderLabel: String {
        if session.isRecording {
            return "Press shortcut…"
        }
        return shortcut?.displayString ?? "Click to record"
    }

    @ViewBuilder
    private var statusRow: some View {
        if let hint = session.validationHint {
            Text(hint)
                .font(.system(size: 11))
                .foregroundStyle(.orange)
        } else {
            switch registrationState {
            case .active:
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                    Text("Active globally — works from any app")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            case let .failed(_, status):
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 6, height: 6)
                    Text("Shortcut unavailable (code \(status)) — choose another combination")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            case .disabled:
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.secondary.opacity(0.6))
                        .frame(width: 6, height: 6)
                    Text("Disabled — click above to assign a global shortcut")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func toggleRecording() {
        if session.isRecording {
            session.stopRecording(onRecordingChange: onRecordingChange)
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        if let existing = session.keyMonitor {
            NSEvent.removeMonitor(existing)
            session.keyMonitor = nil
        }
        session.isRecording = true
        session.validationHint = nil
        onRecordingChange(true)

        session.keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [session] event in
            let keyCode = UInt32(event.keyCode)
            let modifiers = ShortcutModifiers(eventModifierFlags: event.modifierFlags)

            if keyCode == UInt32(kVK_Escape), modifiers.isEmpty {
                DispatchQueue.main.async {
                    session.stopRecording(onRecordingChange: onRecordingChange)
                }
                return nil
            }

            if (keyCode == UInt32(kVK_Delete) || keyCode == UInt32(kVK_ForwardDelete)), modifiers.isEmpty {
                DispatchQueue.main.async {
                    onChange(nil)
                    session.stopRecording(onRecordingChange: onRecordingChange)
                }
                return nil
            }

            if GlobalShortcut.modifierOnlyKeyCodes.contains(keyCode) {
                return nil
            }

            let candidate = GlobalShortcut(keyCode: keyCode, modifiers: modifiers)
            if candidate.isValid {
                DispatchQueue.main.async {
                    onChange(candidate)
                    session.stopRecording(onRecordingChange: onRecordingChange)
                }
                return nil
            }

            DispatchQueue.main.async {
                session.validationHint = "Include ⌘, ⌥, or ⌃ (or press an F-key)"
            }
            return nil
        }
    }
}
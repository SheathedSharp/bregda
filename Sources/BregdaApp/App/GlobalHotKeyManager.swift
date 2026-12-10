import AppKit
import BregdaCore
import Carbon.HIToolbox
import Foundation

public enum HotKeyRegistrationState: Equatable, Sendable {
    case disabled
    case active(GlobalShortcut)
    case failed(GlobalShortcut, OSStatus)
}

@MainActor
public final class GlobalHotKeyManager {
    private static let hotKeySignature: OSType = 0x42524744 // "BRGD"
    private static let hotKeyIDValue: UInt32 = 1

    private static weak var activeManager: GlobalHotKeyManager?

    public private(set) var state: HotKeyRegistrationState = .disabled
    public private(set) var desiredShortcut: GlobalShortcut?
    public private(set) var isSuspended: Bool = false

    public var onTrigger: (@MainActor () -> Void)?
    public var onStateChange: (@MainActor (HotKeyRegistrationState) -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    public init() {
        Self.activeManager = self
        installHandlerIfNeeded()
    }

    public func apply(_ shortcut: GlobalShortcut?) {
        desiredShortcut = shortcut
        if isSuspended {
            if shortcut == nil {
                state = .disabled
                onStateChange?(state)
            }
            return
        }
        register(shortcut)
    }

    public func setSuspended(_ suspended: Bool) {
        guard suspended != isSuspended else { return }
        isSuspended = suspended
        if suspended {
            if let ref = hotKeyRef {
                UnregisterEventHotKey(ref)
                hotKeyRef = nil
            }
        } else {
            register(desiredShortcut)
        }
    }

    public func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }

    private func register(_ shortcut: GlobalShortcut?) {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }

        guard let shortcut else {
            state = .disabled
            onStateChange?(state)
            return
        }

        guard shortcut.isValid else {
            state = .failed(shortcut, OSStatus(paramErr))
            onStateChange?(state)
            return
        }

        var newRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.modifiers.carbonModifiers,
            EventHotKeyID(signature: Self.hotKeySignature, id: Self.hotKeyIDValue),
            GetApplicationEventTarget(),
            0,
            &newRef
        )

        if status == noErr, let newRef {
            hotKeyRef = newRef
            state = .active(shortcut)
        } else {
            state = .failed(shortcut, status)
        }
        onStateChange?(state)
    }

    private func handleHotKeyTriggered() {
        guard !isSuspended else { return }
        onTrigger?()
    }

    private func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            Self.hotKeyEventHandler,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )
        if status != noErr {
            eventHandlerRef = nil
        }
    }

    private static let hotKeyEventHandler: EventHandlerUPP = { _, event, _ -> OSStatus in
        guard let event else {
            return OSStatus(eventNotHandledErr)
        }

        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )

        guard status == noErr,
              hotKeyID.signature == hotKeySignature,
              hotKeyID.id == hotKeyIDValue
        else {
            return OSStatus(eventNotHandledErr)
        }

        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                activeManager?.handleHotKeyTriggered()
            }
        }
        return noErr
    }
}
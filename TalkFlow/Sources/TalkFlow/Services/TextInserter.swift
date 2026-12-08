import AppKit
import ApplicationServices

/// A single, synchronous route used by both the live app and the regression tests.
enum DictationDelivery {
    enum Outcome: String { case empty, inserted, historyOnly }

    static func finish<Target>(
        _ text: String,
        target: Target?,
        insert: (String, Target) -> Bool,
        saveHistory: (String) -> Void
    ) -> Outcome {
        guard !text.isEmpty else { return .empty }
        let inserted = target.map { insert(text, $0) } ?? false
        saveHistory(text)
        return inserted ? .inserted : .historyOnly
    }
}

@MainActor
enum TextInserter {
    struct EditorTarget {
        fileprivate let pid: pid_t
        fileprivate let element: AXUIElement
    }

    static func captureEditorTarget() -> EditorTarget? {
        guard AXIsProcessTrusted(),
              let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              pid != ProcessInfo.processInfo.processIdentifier,
              let element = focusedEditor(pid: pid), isWritableEditor(element)
        else { return nil }
        return EditorTarget(pid: pid, element: element)
    }

    static func isSameEditor<Editor>(
        capturedPID: pid_t, captured: Editor, currentPID: pid_t?, current: Editor?,
        equal: (Editor, Editor) -> Bool
    ) -> Bool {
        guard currentPID == capturedPID, let current else { return false }
        return equal(captured, current)
    }

    static func insertText(_ text: String, target: EditorTarget) -> Bool {
        guard !text.isEmpty, isCurrent(target), isWritableEditor(target.element), isCurrent(target)
        else { return false }
        // Never activate another app, deliver global keystrokes, read the field's
        // contents, or touch any pasteboard. Unsupported apps fall back to History.
        return AXUIElementSetAttributeValue(
            target.element, kAXSelectedTextAttribute as CFString, text as CFString
        ) == .success
    }

    private static func isCurrent(_ target: EditorTarget) -> Bool {
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard pid == target.pid else { return false }
        return isSameEditor(
            capturedPID: target.pid, captured: target.element, currentPID: pid,
            current: focusedEditor(pid: target.pid), equal: { CFEqual($0, $1) }
        ) && NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid
    }

    private static func focusedEditor(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let element = focused as! AXUIElement
        var actualPID: pid_t = 0
        guard AXUIElementGetPid(element, &actualPID) == .success, actualPID == pid else { return nil }
        return element
    }

    private static func isWritableEditor(_ element: AXUIElement) -> Bool {
        var role: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success,
              let role = role as? String,
              [kAXTextFieldRole as String, kAXTextAreaRole as String].contains(role)
        else { return false }

        var subrole: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        guard status == .success || status == .attributeUnsupported || status == .noValue,
              status != .success || subrole is String,
              subrole as? String != (kAXSecureTextFieldSubrole as String)
        else { return false }

        var writable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &writable) == .success
            && writable.boolValue
    }
}

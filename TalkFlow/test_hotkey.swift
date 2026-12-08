#!/usr/bin/env swift
// Test script to simulate Control key press for TalkFlow

import Foundation
import CoreGraphics

// Request accessibility permissions
let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
let accessEnabled = AXIsProcessTrustedWithOptions(options as CFDictionary)

if !accessEnabled {
    print("Accessibility permission required. Please grant it in System Preferences.")
    exit(1)
}

print("Simulating Control key press...")

// Create event source
guard let source = CGEventSource(stateID: .combinedSessionState) else {
    print("Failed to create event source")
    exit(1)
}

// Control key code is 59
let controlKeyCode: CGKeyCode = 59

// Create key down event for Control
guard let controlDown = CGEvent(keyboardEventSource: source, virtualKey: controlKeyCode, keyDown: true) else {
    print("Failed to create key down event")
    exit(1)
}
controlDown.flags = .maskControl

// Post Control down
controlDown.post(tap: .cghidEventTap)
print("Control key DOWN posted")

// Wait 2 seconds (simulate holding)
sleep(2)

// Create key up event for Control
guard let controlUp = CGEvent(keyboardEventSource: source, virtualKey: controlKeyCode, keyDown: false) else {
    print("Failed to create key up event")
    exit(1)
}

// Post Control up
controlUp.post(tap: .cghidEventTap)
print("Control key UP posted")

print("Done!")

import Foundation
import CoreGraphics
import Darwin

func require(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else { fputs("FAIL: \(message)\n", stderr); exit(1) }
}
func event(_ type: CGEventType, flags: CGEventFlags = []) -> CGEvent {
    let source = CGEventSource(stateID: .privateState)
    guard let result = CGEvent(mouseEventSource: source, mouseType: type,
        mouseCursorPosition: CGPoint(x: 240, y: 180), mouseButton: .left) else {
        fatalError("Could not create the in-memory event fixture")
    }
    result.flags = flags
    result.timestamp = 918_237_123
    result.setIntegerValueField(.mouseEventClickState, value: 2)
    result.setIntegerValueField(.mouseEventNumber, value: 81)
    result.setIntegerValueField(.mouseEventDeltaX, value: 17)
    result.setIntegerValueField(.mouseEventDeltaY, value: -9)
    result.setIntegerValueField(.eventSourceUserData, value: 0x4242)
    result.setDoubleValueField(.mouseEventPressure, value: 0.625)
    return result
}

let modifiers: CGEventFlags = [.maskSecondaryFn, .maskShift, .maskControl, .maskAlternate, .maskCommand]
let transformer = MouseEventTransformer()
let down = event(.leftMouseDown, flags: modifiers)
let timestamp = down.timestamp
let location = down.location
let pressure = down.getDoubleValueField(.mouseEventPressure)
require(transformer.process(down, fnHeld: true, enabled: true) === down, "Return the original event without rebuilding it")
require(down.type == .otherMouseDown, "Fn + left down becomes middle down")
require(down.getIntegerValueField(.mouseEventButtonNumber) == 2, "Use the center button")
require(down.flags == modifiers, "Preserve every original modifier")
require(down.timestamp == timestamp && down.location == location, "Preserve position and timestamp")
for (field, expected) in [(CGEventField.mouseEventDeltaX, Int64(17)), (.mouseEventDeltaY, -9),
                         (.mouseEventClickState, 2), (.mouseEventNumber, 81), (.eventSourceUserData, 0x4242)] {
    require(down.getIntegerValueField(field) == expected, "Preserve event metadata \(field.rawValue)")
}
require(down.getDoubleValueField(.mouseEventPressure) == pressure, "Preserve the native pressure value")
let duplicate = event(.leftMouseDown)
require(transformer.process(duplicate, fnHeld: true, enabled: true) == nil, "Do not send duplicate middle-down events")
let unrelated = event(.mouseMoved)
require(transformer.process(unrelated, fnHeld: true, enabled: true) === unrelated, "Unrelated events must pass through during a drag")
let drag = event(.leftMouseDragged, flags: [.maskShift])
require(transformer.process(drag, fnHeld: false, enabled: true)?.type == .otherMouseDragged,
    "Releasing Fn early must keep the current middle-button drag")
require(drag.flags == .maskShift && drag.getIntegerValueField(.mouseEventDeltaX) == 17,
    "Preserve live drag modifiers and relative deltas")
let up = event(.leftMouseUp)
require(transformer.process(up, fnHeld: false, enabled: true)?.type == .otherMouseUp, "Match the middle down with a middle up")
require(!transformer.state.middleHeld, "Finish the gesture after mouse up")

let normal = event(.leftMouseDown)
require(transformer.process(normal, fnHeld: false, enabled: true)?.type == .leftMouseDown, "Normal clicks stay normal")
let disabled = event(.leftMouseDown)
require(transformer.process(disabled, fnHeld: true, enabled: false)?.type == .leftMouseDown, "Paused mode must preserve normal clicks")

_ = transformer.process(event(.leftMouseDown), fnHeld: true, enabled: true)
let release = transformer.cancelRelease()
require(release?.type == .otherMouseUp && release?.getIntegerValueField(.mouseEventButtonNumber) == 2,
    "Pausing, quitting, sleep, or tap interruption must release the owned middle button")
require(release?.getIntegerValueField(.mouseEventDeltaX) == 0 && release?.getDoubleValueField(.mouseEventPressure) == 0,
    "Cleanup release must not introduce extra movement or pressure")
require(transformer.cancelRelease() == nil, "Cleanup must not release the middle button twice")
require(transformer.process(event(.leftMouseDragged), fnHeld: true, enabled: false) == nil,
    "Swallow the remainder of an interrupted left drag")
require(transformer.process(event(.leftMouseUp), fnHeld: true, enabled: false) == nil,
    "Do not leak an orphan left up after cleanup")
require(transformer.process(event(.leftMouseDown), fnHeld: false, enabled: true)?.type == .leftMouseDown,
    "Resume normal clicks after interrupted gesture cleanup")
_ = transformer.process(event(.leftMouseDown), fnHeld: true, enabled: true)
_ = transformer.cancelRelease()
require(transformer.process(event(.leftMouseDown), fnHeld: true, enabled: true)?.type == .otherMouseDown,
    "Recover from a release missed while the event tap was disabled")
_ = transformer.process(event(.leftMouseUp), fnHeld: false, enabled: true)

_ = transformer.process(event(.leftMouseDown), fnHeld: true, enabled: true)
_ = transformer.cancelRelease()
transformer.resumeAfterUnobservedEvents()
require(transformer.process(event(.leftMouseUp), fnHeld: false, enabled: true)?.type == .leftMouseUp,
    "After a gap, do not swallow a normal click's release")
require(transformer.process(event(.leftMouseDown), fnHeld: false, enabled: true)?.type == .leftMouseDown,
    "Normal clicks still work after an observation gap")
require(transformer.process(event(.leftMouseUp), fnHeld: false, enabled: true)?.type == .leftMouseUp,
    "Normal release still works after an observation gap")

require(PhysicalFnState.supportsTransport(" USB ") && PhysicalFnState.supportsTransport("Bluetooth"),
    "Recognize supported keyboard transports")
require(!PhysicalFnState.supportsTransport("") && !PhysicalFnState.supportsTransport("Virtual"),
    "Ignore unknown and virtual transports")

var fn = PhysicalFnState()
fn.receive(device: 1, cookie: 296, page: 0xff, usage: 3, down: true, physical: true)
fn.receive(device: 99, cookie: 296, page: 0xff, usage: 3, down: false, physical: false)
require(fn.isDown, "Synthetic Fn-up must not clear the physical key")
fn.receive(device: 2, cookie: 4, page: 0xff01, usage: 3, down: true, physical: true)
fn.receive(device: 1, cookie: 296, page: 0xff, usage: 3, down: false, physical: true)
require(fn.isDown, "A second keyboard's held Fn remains active")
fn.remove(device: 2)
require(!fn.isDown, "Removing the last keyboard clears its hold")
func requireThrows(_ operation: () throws -> Void, _ message: String) {
    do { try operation(); require(false, message) } catch { }
}

do {
    let defaults = DiagnosticOptions(arguments: ["app"])
    require(!defaults.writeLog && !defaults.writeStatus, "Diagnostics are off by default")
    let logOnly = DiagnosticOptions(arguments: ["app", "--write-log"])
    let statusOnly = DiagnosticOptions(arguments: ["app", "--write-status"])
    require(logOnly.writeLog && !logOnly.writeStatus, "Log flag is independent")
    require(statusOnly.writeStatus && !statusOnly.writeLog, "Status flag is independent")
    try validateStateDirectoryArgument(in: ["app", "--state-directory", "/tmp/example"])
    requireThrows({ try validateStateDirectoryArgument(in: ["app", "--state-directory"]) }, "Require a directory")
    requireThrows({ try validateStateDirectoryArgument(in: ["app", "--state-directory", "--write-log"]) }, "Reject a flag as a path")
    requireThrows({ try validateStateDirectoryArgument(in: ["app", "--state-directory", "a", "--state-directory", "b"]) }, "Reject duplicate paths")
    require(LoginOfferPolicy.shouldOffer(installed: true, enabled: false, needsApproval: false,
        hasLegacyPreference: false, wasAsked: false), "Offer login only to a new installed user")
    require(!LoginOfferPolicy.shouldOffer(installed: true, enabled: false, needsApproval: false,
        hasLegacyPreference: false, wasAsked: true), "Respect a previous choice")
    require(!LoginOfferPolicy.shouldOffer(installed: true, enabled: false, needsApproval: false,
        hasLegacyPreference: true, wasAsked: false), "Respect legacy preferences")
    require(!LoginOfferPolicy.shouldOffer(installed: false, enabled: false, needsApproval: false,
        hasLegacyPreference: false, wasAsked: false), "Do not offer outside Applications")

    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let logURL = directory.appendingPathComponent("activity.log")
    try DiagnosticLog(directory: directory, enabled: false).append("disabled")
    require(!FileManager.default.fileExists(atPath: logURL.path), "Disabled logging creates no file")
    try DiagnosticLog(directory: directory, enabled: true).append("enabled")
    let logContents = try String(contentsOf: logURL, encoding: .utf8)
    require(logContents.contains("enabled"), "Enabled logging writes a record")
    requireThrows({ try DiagnosticLog(directory: directory.appendingPathComponent("missing"), enabled: true).append("fail") }, "Log errors are reported")

    let descriptor = Darwin.open(directory.appendingPathComponent("instance.lock").path, O_CREAT | O_RDWR, 0o600)
    require(descriptor >= 0, "Create test lock")
    defer { Darwin.close(descriptor) }
    require(flock(descriptor, LOCK_EX | LOCK_NB) == 0, "Acquire test lock")
    try recordInstanceID("first", in: descriptor)
    var writes = 0
    var failWrite = false
    let store = StatusStore(directory: directory, instanceID: "first", setAvailable: { available in
        try recordInstanceID(available ? "first" : "", in: descriptor)
    }) { data, url in
        writes += 1
        if failWrite { throw NSError(domain: "Test", code: 1) }
        try data.write(to: url, options: .atomic)
    }
    try store.publish(["enabled": true])
    try store.publish(["enabled": true])
    require(writes == 1, "Unchanged status is not rewritten")
    let current = try StatusStore.read(from: directory)
    require(!current.isEmpty, "Read current status")
    failWrite = true
    requireThrows({ try store.publish(["enabled": false]) }, "Report status write failure")
    requireThrows({ _ = try StatusStore.read(from: directory) }, "Do not return the previous status after a failed write")
    failWrite = false
    try store.publish(["enabled": false])
    require(writes == 3, "Retry a failed write")
    try recordInstanceID("second", in: descriptor)
    requireThrows({ _ = try StatusStore.read(from: directory) }, "Reject status from an earlier instance")
    try store.close()
    require(!FileManager.default.fileExists(atPath: directory.appendingPathComponent("status.json").path), "Remove status on quit")
    flock(descriptor, LOCK_UN)
    requireThrows({ _ = try StatusStore.read(from: directory) }, "Reject status without a running instance")
} catch {
    fputs("FAIL: diagnostics tests: \(error)\n", stderr)
    exit(1)
}
print("PASS: gestures, Fn state, diagnostics, argument validation, and login offer policy.")

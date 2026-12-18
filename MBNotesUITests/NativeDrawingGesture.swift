import ObjectiveC
import XCTest
import UIKit

/// Test-runner-only pointer paths let XCTest draw a continuous curve/scribble.
/// Public coordinate drags only produce one straight segment. Runtime selectors
/// are checked and failures fail the gate; application targets never link this file.
enum NativeDrawingGesture {
    enum Failure: Error { case unavailable(String), rejected(String) }

    static func draw(points: [CGPoint], duration: TimeInterval = 1) throws {
        guard points.count >= 2, duration > 0,
              points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { throw Failure.rejected("Invalid pointer path") }
        let pathClass: AnyClass = try type("XCPointerEventPath")
        let recordClass: AnyClass = try type("XCSynthesizedEventRecord")
        let pathInit = NSSelectorFromString("initForTouchAtPoint:offset:")
        let pathMethod = try method(pathClass, pathInit)
        typealias TouchInitializer = @convention(c) (AnyObject, Selector, CGPoint, TimeInterval) -> Unmanaged<AnyObject>
        let initTouch = unsafeBitCast(method_getImplementation(pathMethod), to: TouchInitializer.self)
        let allocatedPath = try allocate(pathClass)
        let path = initTouch(allocatedPath.takeUnretainedValue(), pathInit, points[0], 0).takeRetainedValue()
        let moveSelector = NSSelectorFromString("moveToPoint:atOffset:")
        typealias Move = @convention(c) (AnyObject, Selector, CGPoint, TimeInterval) -> Void
        let move = unsafeBitCast(method_getImplementation(try method(pathClass, moveSelector)), to: Move.self)
        for index in 1..<points.count { move(path, moveSelector, points[index], duration * Double(index) / Double(points.count - 1)) }
        let liftSelector = NSSelectorFromString("liftUpAtOffset:")
        typealias Lift = @convention(c) (AnyObject, Selector, TimeInterval) -> Void
        let lift = unsafeBitCast(method_getImplementation(try method(pathClass, liftSelector)), to: Lift.self)
        lift(path, liftSelector, duration + 0.05)

        let recordInit = NSSelectorFromString("initWithName:interfaceOrientation:")
        typealias RecordInitializer = @convention(c) (AnyObject, Selector, NSString, Int) -> Unmanaged<AnyObject>
        let initRecord = unsafeBitCast(method_getImplementation(try method(recordClass, recordInit)), to: RecordInitializer.self)
        let allocatedRecord = try allocate(recordClass)
        let record = initRecord(allocatedRecord.takeUnretainedValue(), recordInit, "Continuous drawing test", UIInterfaceOrientation.portrait.rawValue).takeRetainedValue()
        let addSelector = NSSelectorFromString("addPointerEventPath:")
        typealias AddPath = @convention(c) (AnyObject, Selector, AnyObject) -> Void
        let addPath = unsafeBitCast(method_getImplementation(try method(recordClass, addSelector)), to: AddPath.self)
        addPath(record, addSelector, path)

        // Current XCTest routes native events through the device's event synthesizer.
        // XCTest's AutomationSession is a protocol/session instance, not a singleton class.
        let device: AnyObject = XCUIDevice.shared
        let synthesizerSelector = NSSelectorFromString("eventSynthesizer")
        typealias Getter = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>
        let getter = unsafeBitCast(method_getImplementation(try method(Swift.type(of: XCUIDevice.shared), synthesizerSelector)), to: Getter.self)
        let synthesizer = getter(device, synthesizerSelector).takeUnretainedValue()
        guard let synthesizerClass = object_getClass(synthesizer) else { throw Failure.unavailable("Device event synthesizer") }
        let synthesizeSelector = NSSelectorFromString("synthesizeEvent:completion:")
        typealias Completion = @convention(block) (Bool, NSError?) -> Void
        typealias Synthesize = @convention(c) (AnyObject, Selector, AnyObject, Completion) -> Void
        let synthesize = unsafeBitCast(method_getImplementation(try method(synthesizerClass, synthesizeSelector)), to: Synthesize.self)
        let finished = XCTestExpectation(description: "Continuous pointer path finished")
        var failure: NSError?
        var accepted = false
        let completion: Completion = { result, error in accepted = result; failure = error; finished.fulfill() }
        synthesize(synthesizer, synthesizeSelector, record, completion)
        guard XCTWaiter.wait(for: [finished], timeout: duration + 15) == .completed, accepted, failure == nil else {
            throw Failure.rejected(failure?.localizedDescription ?? "The native test runner rejected the pointer path")
        }
    }

    private static func type(_ name: String) throws -> AnyClass {
        guard let type = NSClassFromString(name) else { throw Failure.unavailable(name) }
        return type
    }
    private static func method(_ type: AnyClass, _ selector: Selector) throws -> Method {
        guard let method = class_getInstanceMethod(type, selector) else { throw Failure.unavailable(NSStringFromSelector(selector)) }
        return method
    }
    private static func allocate(_ type: AnyClass) throws -> Unmanaged<AnyObject> {
        let selector = NSSelectorFromString("alloc")
        guard let method = class_getClassMethod(type, selector) else { throw Failure.unavailable("alloc") }
        typealias Allocate = @convention(c) (AnyClass, Selector) -> Unmanaged<AnyObject>
        return unsafeBitCast(method_getImplementation(method), to: Allocate.self)(type, selector)
    }
}

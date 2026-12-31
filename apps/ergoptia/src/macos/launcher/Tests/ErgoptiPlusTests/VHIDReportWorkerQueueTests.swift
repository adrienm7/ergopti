// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/VHIDReportWorkerQueueTests.swift

// ==============================================================================
// MODULE: Virtual Keyboard Report Worker Queue Tests
// DESCRIPTION:
// The helper looks at the daemon on one queue and listens to the launcher on
// another. A report of a crash or a hang gives their names, so they are the known
// ones.
// ==============================================================================

#if ERGOPTI_GUARDIAN_TEST_SUPPORT
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class VHIDReportWorkerQueueTests: XCTestCase {
	/// The maker's own prefix, which is the launcher's identifier without its last word.
	private static let looking = (Identifiers.BundleIds.launcher.split(separator: ".").dropLast() + ["virtual-hid-daemon-report"]).joined(separator: ".")
	private var fixture: VHIDReportFixture!
	private var before: Set<Int32> = []

	override func setUpWithError() throws { before = openDescriptors(); fixture = try VHIDReportFixture(); try fixture.openMeeting() }
	override func tearDownWithError() throws { try fixture?.remove(); fixture = nil; VHIDReportFixture.close(since: before) }

	func testTheHelperLooksAndListensOnItsOwnQueues() throws {
		// Swift names this question differently on each system: it is asked by its name in C. No queue means the current one.
		typealias Label = @convention(c) (UnsafeRawPointer?) -> UnsafePointer<CChar>
		let label = unsafeBitCast(try XCTUnwrap(dlsym(dlopen(nil, RTLD_NOW), "dispatch_queue_get_label")), to: Label.self)
		let guardian = NSLock(), listened = DispatchSemaphore(value: 0), ends = DispatchGroup()
		var queues: Set<String> = []
		let peer = fixture.system.peer, route = fixture.route, word = fixture.word(1)
		fixture.system.peer = { descriptor in
			if VHIDReportFixture.name(descriptor) == route {
				let queue = String(cString: label(nil))
				guardian.lock()
				if queues.insert(queue).inserted && queue != Self.looking { listened.signal() }
				guardian.unlock()
			}
			return peer(descriptor)
		}
		let meeting = try XCTUnwrap(fixture.meeting), daemon = try fixture.startDaemon()
		DispatchQueue.global().async(group: ends) {
			guard let end = try? meeting.accept() else { return }
			end.send(word); _ = end.receive(65)
		}
		// The daemon answers once the launcher was listened to, so both threads are seen in every run.
		DispatchQueue.global().async(group: ends) {
			guard let end = try? daemon.accept() else { return }
			_ = listened.wait(timeout: .now() + 2)
			end.send(VHIDReportFixture.status([1, 1, 0, 1, 1])); _ = end.receive(14)
		}
		let status = OwnedVirtualHIDDaemonReportWorker.run(arguments: ["helper", VHIDReportFixture.role], in: fixture.system)
		daemon.finish(); meeting.finish(); ends.wait()
		XCTAssertEqual(status, 0)
		XCTAssertEqual(queues, [Self.looking, Self.looking + "-withdrawal"])
	}
}
#endif

// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/LoggerDatagramRuntimeTests.swift

// ==============================================================================
// MODULE: Logger Datagram Runtime Tests
// DESCRIPTION:
// The bound logger as the interface meets it: when it says it is ready, what it
// cleans after its answer, how long one pass may read, what it reports as slow
// and that nothing stays open once it is let go.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class LoggerDatagramRuntimeTests: XCTestCase {
	private var folder: URL!

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("udp " + UUID().uuidString)
		try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	/// Sends one datagram to the worker and reads its answer.
	private func ask(_ worker: LoggerDatagramWorker, _ fields: [String: Any]) throws -> [String: Any] {
		let socketDescriptor = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
		defer { Darwin.close(socketDescriptor) }
		var limit = timeval(tv_sec: 3, tv_usec: 0)
		XCTAssertEqual(setsockopt(socketDescriptor, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size)), 0)
		var address = sockaddr_in()
		address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
		address.sin_family = sa_family_t(AF_INET)
		address.sin_port = worker.endpoint.port.bigEndian
		address.sin_addr = in_addr(s_addr: INADDR_LOOPBACK.bigEndian)
		let packet = try JSONSerialization.data(withJSONObject: fields)
		let sent = packet.withUnsafeBytes { bytes in
			withUnsafePointer(to: &address) { pointer in
				pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
					Darwin.sendto(socketDescriptor, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
				}
			}
		}
		XCTAssertEqual(sent, packet.count)
		var answer = [UInt8](repeating: 0, count: 4096)
		let count = recv(socketDescriptor, &answer, answer.count, 0)
		XCTAssertGreaterThan(count, 0)
		let object = try JSONSerialization.jsonObject(with: Data(answer.prefix(max(count, 0))))
		return try XCTUnwrap(object as? [String: Any])
	}
	private func configure(_ worker: LoggerDatagramWorker) -> [String: Any] {
		["v": 1, "token": worker.endpoint.token, "kind": "configure", "session": "one", "sequence": 0,
			"log_dir": folder.path, "retention_days": 14]
	}

	func testReadinessIsSaidOnceAndOnlyAfterAFolderIsAccepted() throws {
		let worker = try XCTUnwrap(LoggerDatagramWorker())
		defer { worker.stop() }
		var said = 0
		worker.setBootstrapReadyHandler { said += 1 }
		XCTAssertEqual(said, 0)
		var wrong = configure(worker)
		wrong["kind"] = "other"
		XCTAssertEqual(try ask(worker, wrong)["reason"] as? String, "invalid_kind")
		XCTAssertEqual(try ask(worker, wrong)["reason"] as? String, "invalid_kind")
		worker.setConfigureRefusalHandler { _ in }
		XCTAssertEqual(said, 0, "an answered refusal is not readiness")
		for _ in 0..<2 { XCTAssertEqual(try ask(worker, configure(worker))["kind"] as? String, "ack") }
		worker.setConfigureRefusalHandler { _ in }
		XCTAssertEqual(said, 1)
	}

	func testALateListenerIsToldAtOnce() throws {
		let worker = try XCTUnwrap(LoggerDatagramWorker())
		defer { worker.stop() }
		XCTAssertEqual(try ask(worker, configure(worker))["kind"] as? String, "ack")
		var said = 0
		worker.setBootstrapReadyHandler { said += 1 }
		XCTAssertEqual(said, 1)
		worker.setBootstrapReadyHandler { said += 1 }
		XCTAssertEqual(said, 1, "once for the worker's life")
	}

	func testOldLogsAreCleanedAfterTheFolderIsAccepted() throws {
		let old = folder.appendingPathComponent(kLogUnifiedPrefix + "2020-01-01" + kLogFileExtension)
		try Data().write(to: old)
		let worker = try XCTUnwrap(LoggerDatagramWorker())
		defer { worker.stop() }
		XCTAssertEqual(try ask(worker, configure(worker))["kind"] as? String, "ack")
		// Takes its turn on the worker's queue, after the answer's own work.
		worker.setConfigureRefusalHandler { _ in }
		XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
	}

	func testAWorkerLetGoClosesItsSocket() throws {
		let files = openFileCount()
		do {
			let worker = try XCTUnwrap(LoggerDatagramWorker())
			XCTAssertEqual(try ask(worker, configure(worker))["kind"] as? String, "ack")
		}
		let deadline = Date(timeIntervalSinceNow: 3)
		while openFileCount() > files && Date() < deadline { usleep(LauncherTimings.testPoll.microseconds) }
		XCTAssertLessThanOrEqual(openFileCount(), files)
	}

	func testOnePassReadsAtMostTwoHundredAndFiftySixDatagrams() {
		var consumed = 0
		let reads = LoggerDatagramWorker.drainReceiveLoop(receive: { .payload(1) }, consume: { _ in consumed += 1 })
		XCTAssertEqual(reads, 256)
		XCTAssertEqual(consumed, 256)
	}

	/// Half a second is the threshold; a datagram just under it is not reported.
	func testADatagramJustUnderHalfASecondIsNotSlow() {
		for (seconds, reports) in [(0.4997, 0), (0.5, 1)] {
			var clock: [TimeInterval] = [0, seconds]
			let processor = LoggerDatagramProcessor(token: "t", sink: LoggerRecordSink(),
				uptime: { clock.isEmpty ? seconds : clock.removeFirst() })
			var said: [String] = []
			processor.slowOperationReporter = { said.append($0) }
			_ = processor.handle(Data("{}".utf8), sourceIsLoopback: true)
			processor.performDeferredMaintenance()
			XCTAssertEqual(said.count, reports, "\(seconds)")
		}
	}
}

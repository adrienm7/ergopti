// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/OwnedRuntimePipeReadTests.swift

// ==============================================================================
// MODULE: Owned Runtime Pipe Read Tests
// DESCRIPTION:
// A pipe under the name of a file nobody writes: opening it as a file waits for
// ever. The receipt of the kept download and the certificate of a build are
// refused at once instead.
// ==============================================================================

import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class OwnedRuntimePipeReadTests: XCTestCase {
	private var folder: URL!

	override func setUpWithError() throws { folder = try OwnedRuntimeFixtureDirectory.create() }
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

	/// The answer of a read that must not wait; nil when it still waits after ten seconds.
	private func answer<Value>(_ read: @escaping () -> Value) -> Value? {
		let done = DispatchSemaphore(value: 0)
		var value: Value?
		DispatchQueue.global(qos: .userInitiated).async {
			value = read()
			done.signal()
		}
		return done.wait(timeout: .now() + 10) == .success ? value : nil
	}

	func testAPipeUnderTheReceiptsNameIsNotTheReceipt() throws {
		let pin = OwnedRuntimeDownloadedHelper.Pin(version: "1.0.0", sha256: String(repeating: "ab", count: 32)), home = folder.path
		let kept = folder.appendingPathComponent(OwnedRuntimeDownloadedHelper.artifactHomeRelative).appendingPathComponent(pin.version)
		try FileManager.default.createDirectory(at: kept.appendingPathComponent("payload/" + OwnedRuntimeDownloadedHelper.helperName), withIntermediateDirectories: true)
		XCTAssertEqual(mkfifo(kept.appendingPathComponent("receipt").path, 0o600), 0)
		let result = try XCTUnwrap(answer { OwnedRuntimeDownloadedHelper.locate(pin: pin, home: home) }, "the request waits on the pipe")
		XCTAssertEqual(result, .failure(.receiptMismatch))
	}

	func testAPipeGivenAsTheCertificateIsRefused() throws {
		let pipe = folder.appendingPathComponent("leaf.cer").path, artifact = folder.path
		XCTAssertEqual(mkfifo(pipe, 0o600), 0)
		let accepted = try XCTUnwrap(answer {
			OwnedRuntimeBuildValidationEntry.validate(arguments: ["validator", "--products", artifact, pipe], admitsCertificate: { _ in true })
		}, "the validator waits on the pipe")
		XCTAssertFalse(accepted)
	}
}

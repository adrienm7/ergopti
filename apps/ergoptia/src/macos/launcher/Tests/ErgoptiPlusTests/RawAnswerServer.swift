// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/RawAnswerServer.swift

// ==============================================================================
// MODULE: Raw Answer Server
// DESCRIPTION:
// A server on this computer that says bytes no well-behaved server would: a
// broken answer, one that never ends, words in clear where TLS is expected.
// ==============================================================================

import Darwin
import Foundation
@testable import ErgoptiPlus

/// Accepts one connection, says the same bytes whatever it hears, then closes it or keeps it open.
final class RawAnswerServer: @unchecked Sendable {
	private let listener: ManagedHTTPLocalServerSocket

	/// - Parameters:
	///   - bytes: All it says.
	///   - staysOpen: Keeps the connection until the other side leaves.
	///   - trickles: Then goes on with one more header line now and then, without an end.
	init(_ bytes: Data, staysOpen: Bool = false, trickles: Bool = false) throws {
		listener = try ManagedHTTPLocalServerSocket()
		let descriptor = listener.descriptor
		Thread.detachNewThread {
			let client = accept(descriptor, nil, nil)
			guard client >= 0 else { return }
			var heard = [UInt8](repeating: 0, count: 4096)
			_ = Darwin.read(client, &heard, heard.count)
			_ = bytes.withUnsafeBytes { Darwin.write(client, $0.baseAddress!, bytes.count) }
			let line = Data("X-More: 1\r\n".utf8)
			while trickles, line.withUnsafeBytes({ Darwin.write(client, $0.baseAddress!, line.count) }) > 0 {
				usleep(LauncherTimings.testPoll.microseconds)
			}
			// The other side leaves first when the answer is not one it waits for.
			if staysOpen { while Darwin.read(client, &heard, heard.count) > 0 {} }
			Darwin.close(client)
		}
	}

	func url(_ scheme: String) -> URL { URL(string: "\(scheme)://127.0.0.1:\(listener.port)/a")! }
}

/// A socket that listens on this computer alone, closed with its owner.
private final class ManagedHTTPLocalServerSocket {
	let descriptor: Int32
	let port: UInt16

	init() throws {
		#if os(Linux)
		let stream = Int32(SOCK_STREAM.rawValue)
		#else
		let stream = SOCK_STREAM
		#endif
		let opened = socket(AF_INET, stream, 0)
		var address = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
		address.sin_family = sa_family_t(AF_INET)
		address.sin_addr.s_addr = inet_addr("127.0.0.1")
		let bound = withUnsafeMutablePointer(to: &address) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
				Darwin.bind(opened, $0, length) == 0 && listen(opened, 1) == 0 && getsockname(opened, $0, &length) == 0
			}
		}
		guard bound else { throw CocoaError(.executableNotLoadable) }
		descriptor = opened
		port = UInt16(bigEndian: address.sin_port)
	}
	deinit { shutdown(descriptor, Int32(SHUT_RDWR)); Darwin.close(descriptor) }
}

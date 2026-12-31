// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedHTTPLocalServer.swift

// ==============================================================================
// MODULE: Managed HTTP Local Server
// DESCRIPTION:
// A server on this computer alone that answers each request with exact bytes,
// so a transfer is tested with the system's own network code.
// ==============================================================================

import Darwin
import Foundation

final class ManagedHTTPLocalServer: @unchecked Sendable {
	let port: UInt16
	private let listener: Int32
	private let lock = NSLock()
	private var received: [String] = []
	private var isStopping = false
	private let ended = DispatchSemaphore(value: 0)
	/// The whole text of every request received so far.
	var requests: [String] { lock.withLock { received } }

	/// - Parameter answer: The raw bytes for a request's path; the connection closes after them.
	init(answer: @escaping @Sendable (String) -> Data) throws {
		listener = socket(AF_INET, Self.stream, 0)
		var address = sockaddr_in()
		address.sin_family = sa_family_t(AF_INET)
		address.sin_addr.s_addr = inet_addr("127.0.0.1")
		var length = socklen_t(MemoryLayout<sockaddr_in>.size)
		let descriptor = listener
		let bound = withUnsafeMutablePointer(to: &address) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
				bind(descriptor, $0, length) == 0 && listen(descriptor, 8) == 0 && getsockname(descriptor, $0, &length) == 0
			}
		}
		guard bound else { throw CocoaError(.executableNotLoadable) }
		port = UInt16(bigEndian: address.sin_port)
		Thread.detachNewThread { [weak self, ended] in
			defer { ended.signal() }
			while case let client = accept(descriptor, nil, nil), client >= 0 {
				if self?.lock.withLock({ self?.isStopping }) == true { Darwin.close(client); break }
				var request = Data(), buffer = [UInt8](repeating: 0, count: 4096)
				while request.range(of: Data("\r\n\r\n".utf8)) == nil {
					let count = Darwin.read(client, &buffer, buffer.count)
					guard count > 0 else { break }
					request.append(contentsOf: buffer.prefix(count))
				}
				let text = String(decoding: request, as: UTF8.self)
				self?.lock.withLock { self?.received.append(text) }
				let parts = text.split(separator: " ", maxSplits: 2)
				try? FileHandle(fileDescriptor: client).write(contentsOf: answer(parts.count > 1 ? String(parts[1]) : ""))
				Darwin.close(client)
			}
		}
	}
	deinit { shutdown(listener, Int32(SHUT_RDWR)); Darwin.close(listener) }

	/// Ends the thread that listens. Linux keeps a number for the next connection as long as a thread waits for one:
	/// a server that outlives its test would take that number from all the later ones.
	/// - Returns: Whether the thread ended; one whose answer never comes does not.
	func stop() -> Bool {
		lock.withLock { isStopping = true }
		let caller = socket(AF_INET, Self.stream, 0)
		defer { Darwin.close(caller) }
		var address = sockaddr_in()
		address.sin_family = sa_family_t(AF_INET)
		address.sin_addr.s_addr = inet_addr("127.0.0.1")
		address.sin_port = port.bigEndian
		let called = withUnsafePointer(to: &address) {
			$0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(caller, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
		}
		return called == 0 && ended.wait(timeout: .now() + 10) == .success
	}

	private static let stream: Int32 = {
		#if os(Linux)
		return Int32(SOCK_STREAM.rawValue)
		#else
		return SOCK_STREAM
		#endif
	}()

	func url(_ path: String) -> URL { URL(string: "http://127.0.0.1:\(port)\(path)")! }

	static func response(_ status: String, headers: [String] = [], body: Data = Data()) -> Data {
		Data((["HTTP/1.1 \(status)", "Content-Length: \(body.count)", "Connection: close"] + headers + ["", ""])
			.joined(separator: "\r\n").utf8) + body
	}
}

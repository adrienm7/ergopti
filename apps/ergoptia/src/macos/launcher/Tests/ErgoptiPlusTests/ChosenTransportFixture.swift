// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ChosenTransportFixture.swift

// ==============================================================================
// MODULE: Chosen Transport Fixture
// DESCRIPTION:
// Plays the network under the launcher's own web sessions: an answer that comes
// twice, a proxy that wants a name, a failure with the cause a system gives it.
//
// FEATURES & RATIONALE:
// 1. The session, its delegate and its settings are the shipped ones: only what
//    carries the request is replaced, by the class Foundation offers for that.
// 2. The launcher makes its own settings, which name the carriers. The function
//    that gives them stands in this program before Foundation's, on Linux alone.
// ==============================================================================

#if os(Linux)
import CFNetwork
import Darwin
import Foundation

/// The carrier of every request while a test chooses what it meets.
final class ChosenTransport: URLProtocol, @unchecked Sendable {
	private nonisolated(unsafe) static var play: ((ChosenTransport) -> Void)?
	static var isChosen: Bool { play != nil }

	/// Runs `body`; each request it sends meets `play`, on a thread of its own.
	static func during<Value>(_ play: @escaping (ChosenTransport) -> Void, _ body: () throws -> Value) rethrows -> Value {
		precondition(self.play == nil, "one test chooses at a time")
		self.play = play
		defer { self.play = nil }
		return try body()
	}

	private let stopped = DispatchSemaphore(value: 0)
	/// Whether the session took its request back within ten seconds.
	func isStopped() -> Bool { stopped.wait(timeout: .now() + 10) == .success }

	/// The session that sends this request.
	var session: URLSession? {
		var mirror = task.map { Mirror(reflecting: $0) }
		while let level = mirror {
			if let session = level.children.first(where: { $0.label == "session" })?.value as? URLSession { return session }
			mirror = level.superclassMirror
		}
		return nil
	}

	// MARK: - What the network says

	func answer(_ status: Int = 200, _ headers: [String: String] = [:]) {
		client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1",
			headerFields: headers)!, cacheStoragePolicy: .notAllowed)
	}
	func give(_ bytes: Data) { client?.urlProtocol(self, didLoad: bytes) }
	func finish() { client?.urlProtocolDidFinishLoading(self) }
	func fail(_ domain: String, _ code: Int, because cause: NSError? = nil) {
		client?.urlProtocol(self, didFailWithError: NSError(domain: domain, code: code,
			userInfo: cause.map { [NSUnderlyingErrorKey: $0] } ?? [:]))
	}
	/// Asks the session who it is, for the server or for a proxy.
	func ask(_ method: String, byProxy: Bool = false) {
		let space = byProxy
			? URLProtectionSpace(proxyHost: "proxy.example", port: 8080, type: "http", realm: nil, authenticationMethod: method)
			: URLProtectionSpace(host: "origin.example", port: 443, protocol: "https", realm: nil, authenticationMethod: method)
		client?.urlProtocol(self, didReceive: URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil,
			previousFailureCount: 0, failureResponse: nil, error: nil, sender: Sender()))
	}
	private final class Sender: NSObject, URLAuthenticationChallengeSender {
		func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
		func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
		func cancel(_ challenge: URLAuthenticationChallenge) {}
		func performDefaultHandling(for challenge: URLAuthenticationChallenge) {}
		func rejectProtectionSpaceAndContinue(with challenge: URLAuthenticationChallenge) {}
	}

	// MARK: - What Foundation calls

	override class func canInit(with request: URLRequest) -> Bool { isChosen }
	override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
	override func startLoading() {
		guard let play = Self.play else { return }
		Thread.detachNewThread { play(self) }
	}
	override func stopLoading() { stopped.signal() }
}

private let ownSettings = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -1),
	"$s20FoundationNetworking23URLSessionConfigurationC9ephemeralACvgZ"), to: (@convention(c) () -> UnsafeMutableRawPointer).self)
@_silgen_name("$s20FoundationNetworking23URLSessionConfigurationC9ephemeralACvgZ")
func betweenSettings() -> URLSessionConfiguration {
	let made = Unmanaged<URLSessionConfiguration>.fromOpaque(ownSettings()).takeRetainedValue()
	if ChosenTransport.isChosen { made.protocolClasses = [ChosenTransport.self] + (made.protocolClasses ?? []) }
	return made
}
#endif

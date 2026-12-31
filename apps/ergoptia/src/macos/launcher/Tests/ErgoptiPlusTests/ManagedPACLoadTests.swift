// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPACLoadTests.swift

// ==============================================================================
// MODULE: Managed PAC Load Tests
// DESCRIPTION:
// A company's automatic network configuration, read from a server on this computer
// through the system's network code: which answers are a script, how far a redirect
// is followed, and who is given the account of the session.
// ==============================================================================

import CFNetwork
import Darwin
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPACLoadTests: XCTestCase {
	private typealias Owner = ManagedPACSourceOwner
	private let script = "function FindProxyForURL(url, host) { return 'DIRECT'; }"
	private var soon: TimeInterval { ProcessInfo.processInfo.systemUptime + 20 }

	private func load(_ url: URL, line: UInt = #line) -> String? {
		defer { XCTAssertFalse(ManagedPACSource.hasDebt, "nothing stays open", line: line) }
		return ManagedPACSource.load(url, deadline: soon, certificates: [])
	}

	func testAScriptIsReadWithAPlainRequest() throws {
		let script = script
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", headers: ["Set-Cookie: a=b"], body: Data(script.utf8)) }
		XCTAssertEqual(load(server.url("/wpad.dat?x=1")), script)
		XCTAssertEqual(load(server.url("/wpad.dat")), script)
		XCTAssertEqual(server.requests.count, 2)
		XCTAssertTrue(server.requests[0].hasPrefix("GET /wpad.dat?x=1 HTTP/1.1\r\n"))
		for request in server.requests { XCTAssertFalse(request.lowercased().contains("cookie:") || request.lowercased().contains("authorization:"), request) }
	}

	func testAnythingButAWholeAnswerIsNoScript() throws {
		let script = script
		let server = try ManagedHTTPLocalServer { path in
			let good = Data(script.utf8)
			switch path {
			case "/cut": return Data("HTTP/1.1 200 OK\r\nContent-Length: 500\r\nConnection: close\r\n\r\n".utf8) + good
			case "/empty": return ManagedHTTPLocalServer.response("200 OK")
			case "/bytes": return ManagedHTTPLocalServer.response("200 OK", body: Data([0xc3, 0x28]))
			case "/nothing": return Data()
			default: return ManagedHTTPLocalServer.response(String(path.dropFirst()) + " Answer", body: good)
			}
		}
		for path in ["/201", "/203", "/204", "/206", "/404", "/500", "/304", "/cut", "/empty", "/bytes", "/nothing"] { XCTAssertNil(load(server.url(path)), path) }
		XCTAssertEqual(load(server.url("/200")), script)
	}

	func testAScriptIsBoundedWhetherItsSizeIsSaidOrNot() throws {
		let largest = ManagedNetworkBootstrapPolicy.maximumPACSourceBytes
		let server = try ManagedHTTPLocalServer { path in
			let body = Data(repeating: 65, count: path.hasSuffix("more") ? largest + 1 : largest)
			return path.hasPrefix("/said") ? ManagedHTTPLocalServer.response("200 OK", body: body) : Data("HTTP/1.1 200 OK\r\nConnection: close\r\n\r\n".utf8) + body
		}
		XCTAssertEqual(load(server.url("/said"))?.utf8.count, largest)
		XCTAssertEqual(load(server.url("/unsaid"))?.utf8.count, largest)
		XCTAssertNil(load(server.url("/said-more")))
		XCTAssertNil(load(server.url("/unsaid-more")))
	}

	func testARedirectIsFollowedByANewRequestUpToTheLimit() throws {
		let script = script, last = ManagedNetworkBootstrapPolicy.maximumPACRedirects
		let server = try ManagedHTTPLocalServer { path in
			let step = Int(path.dropFirst()) ?? 0
			return step == 0 ? ManagedHTTPLocalServer.response("200 OK", body: Data(script.utf8))
				: ManagedHTTPLocalServer.response("302 Found", headers: ["Location: /\(step - 1)", "Set-Cookie: a=b"])
		}
		XCTAssertEqual(load(server.url("/\(last)")), script)
		XCTAssertEqual(server.requests.count, last + 1)
		XCTAssertFalse(server.requests.contains { $0.lowercased().contains("cookie:") })
		XCTAssertNil(load(server.url("/\(last + 1)")))
		XCTAssertEqual(server.requests.count, 2 * last + 2)
	}

	func testEachKindOfRedirectIsFollowedAndNoOther() throws {
		let script = script
		let server = try ManagedHTTPLocalServer { path in
			guard let status = Int(path.dropFirst()) else { return ManagedHTTPLocalServer.response("200 OK", body: Data(script.utf8)) }
			return ManagedHTTPLocalServer.response("\(status) Moved", headers: ["Location: /script"])
		}
		for status in [301, 302, 303, 307, 308] { XCTAssertEqual(load(server.url("/\(status)")), script, "\(status)") }
		let asked = server.requests.count
		for status in [300, 304, 305] { XCTAssertNil(load(server.url("/\(status)")), "\(status)") }
		XCTAssertEqual(server.requests.count, asked + 3)
	}

	func testARedirectToAnAddressThatIsNotAllowedStops() throws {
		let asked = ManagedLocked<[String]>([])
		let server = try ManagedHTTPLocalServer { path in
			asked.change { $0.append(path) }
			return ManagedHTTPLocalServer.response("302 Found", headers: ["Location: http://user:word@127.0.0.1/x"])
		}
		XCTAssertNil(load(server.url("/name")))
		XCTAssertEqual(asked.value, ["/name"])
	}

	func testATimeThatIsOverAsksNothing() throws {
		let script = script
		let server = try ManagedHTTPLocalServer { path in
			if path == "/slow" { for _ in 0..<300 { usleep(LauncherTimings.testFastPoll.microseconds) } }
			return ManagedHTTPLocalServer.response("200 OK", body: Data(script.utf8))
		}
		for deadline in [0, ProcessInfo.processInfo.systemUptime, .infinity, .nan] {
			XCTAssertNil(ManagedPACSource.load(server.url("/a"), deadline: deadline, certificates: []))
		}
		for address in ["ftp://127.0.0.1/a", "http:///a", "http://user@127.0.0.1/a"] {
			XCTAssertNil(ManagedPACSource.load(try XCTUnwrap(URL(string: address)), deadline: soon, certificates: []), address)
		}
		XCTAssertEqual(server.requests.count, 0)
		let started = ProcessInfo.processInfo.systemUptime
		XCTAssertNil(ManagedPACSource.load(server.url("/slow"), deadline: started + 0.05, certificates: []))
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - started, 0.28, "it does not wait for the server")
		while ManagedPACSource.hasDebt && ProcessInfo.processInfo.systemUptime < started + 10 { usleep(LauncherTimings.testFastPoll.microseconds) }
		XCTAssertEqual(load(server.url("/a")), script, "the next one is free")
	}

	/// One configuration is read at a time: what a late one still holds stops the next.
	func testAnUnfinishedReadStopsTheNext() throws {
		let script = script
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", body: Data(script.utf8)) }
		let held = try owner(server.url("/a"))
		XCTAssertTrue(ManagedPACSource.retain(held))
		XCTAssertTrue(ManagedPACSource.hasDebt)
		XCTAssertFalse(ManagedPACSource.retain(try owner(server.url("/a"))))
		XCTAssertNil(ManagedPACSource.load(server.url("/a"), deadline: soon, certificates: []))
		XCTAssertEqual(server.requests.count, 0)
		ManagedPACSource.retire(try owner(server.url("/a")))
		XCTAssertTrue(ManagedPACSource.hasDebt, "the end of another")
		ManagedPACSource.retire(held)
		XCTAssertEqual(load(server.url("/a")), script)
	}

	// ==========================================
	// ===== Who is given the account =====
	// ==========================================

	private func owner(_ url: URL, current: URL? = nil, deadline: TimeInterval? = nil) throws -> Owner {
		let owner = Owner(initial: try ManagedPACSource.Authority(url), deadline: deadline ?? soon, certificates: [])
		owner.current = current ?? url
		return owner
	}
	private final class Sender: NSObject, URLAuthenticationChallengeSender {
		func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
		func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
		func cancel(_ challenge: URLAuthenticationChallenge) {}
		func performDefaultHandling(for challenge: URLAuthenticationChallenge) {}
		func rejectProtectionSpaceAndContinue(with challenge: URLAuthenticationChallenge) {}
	}
	private func asks(_ owner: Owner, host: String = "pac.example", port: Int = 443, scheme: String? = "https", proxy: Bool = false, failures: Int = 0) -> URLSession.AuthChallengeDisposition? {
		let space = proxy ? URLProtectionSpace(proxyHost: host, port: port, type: "http", realm: nil, authenticationMethod: NSURLAuthenticationMethodNTLM)
			: URLProtectionSpace(host: host, port: port, protocol: scheme, realm: nil, authenticationMethod: NSURLAuthenticationMethodNTLM)
		let challenge = URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: failures, failureResponse: nil, error: nil, sender: Sender())
		var answers: [URLSession.AuthChallengeDisposition] = []
		owner.answer(challenge) { disposition, credential in answers.append(disposition); XCTAssertNil(credential) }
		XCTAssertEqual(answers.count, 1)
		return answers.first
	}

	func testTheSessionsAccountGoesToTheFirstServerAlone() throws {
		let url = try XCTUnwrap(URL(string: "https://PAC.example/a"))
		XCTAssertEqual(asks(try owner(url)), .performDefaultHandling)
		XCTAssertEqual(asks(try owner(url), host: "Pac.Example"), .performDefaultHandling)
		// A Mac's protection space may keep another scheme than the one it was given in capitals, or none: only a
		// server it says to be behind the configuration's own scheme gets the account.
		let capitals = URLProtectionSpace(host: "pac.example", port: 443, protocol: "HTTPS", realm: nil, authenticationMethod: NSURLAuthenticationMethodNTLM)
		XCTAssertEqual(asks(try owner(url), scheme: "HTTPS"), capitals.protocol?.lowercased() == "https" ? .performDefaultHandling : .cancelAuthenticationChallenge)
		XCTAssertEqual(asks(try owner(url), host: "other.example"), .cancelAuthenticationChallenge)
		XCTAssertEqual(asks(try owner(url), port: 80), .cancelAuthenticationChallenge)
		XCTAssertEqual(asks(try owner(url), scheme: "http"), .cancelAuthenticationChallenge)
		XCTAssertEqual(asks(try owner(url), scheme: nil), .cancelAuthenticationChallenge)
		XCTAssertEqual(asks(try owner(url), proxy: true), .cancelAuthenticationChallenge)
		XCTAssertEqual(asks(try owner(url), failures: 1), .cancelAuthenticationChallenge, "asked again, the account was refused")
		XCTAssertEqual(asks(try owner(url, current: XCTUnwrap(URL(string: "https://other.example/a")))), .cancelAuthenticationChallenge, "after a redirect elsewhere")
		XCTAssertEqual(asks(try owner(url, current: XCTUnwrap(URL(string: "https://pac.example/b")))), .performDefaultHandling)
		XCTAssertEqual(asks(try owner(url, deadline: 0)), .cancelAuthenticationChallenge, "too late")
		let refused = try owner(url)
		XCTAssertEqual(asks(refused, failures: 1), .cancelAuthenticationChallenge)
		XCTAssertEqual(asks(refused), .cancelAuthenticationChallenge, "one refusal ends the read")
	}

	/// A protected configuration is not read again without its protection.
	func testARedirectNeverLeavesTheProtectedAddress() throws {
		let session = URLSession(configuration: .ephemeral)
		defer { session.invalidateAndCancel() }
		func follows(_ from: String, _ to: String, status: Int = 302, answered: String? = nil) throws -> Bool {
			let url = try XCTUnwrap(URL(string: from)), next = try XCTUnwrap(URL(string: to)), owner = try owner(url)
			let response = try XCTUnwrap(HTTPURLResponse(url: XCTUnwrap(URL(string: answered ?? from)), statusCode: status, httpVersion: nil, headerFields: nil))
			var called = 0
			owner.urlSession(session, task: session.dataTask(with: url), willPerformHTTPRedirection: response, newRequest: URLRequest(url: next)) { XCTAssertNil($0); called += 1 }
			XCTAssertEqual(called, 1)
			return owner.nextURL == next
		}
		XCTAssertTrue(try follows("https://a.example/1", "https://b.example/2"))
		XCTAssertTrue(try follows("http://a.example/1", "https://b.example/2"))
		XCTAssertTrue(try follows("http://a.example/1", "http://b.example/2"))
		XCTAssertFalse(try follows("https://a.example/1", "http://a.example/2"))
		XCTAssertFalse(try follows("https://a.example/1", "https://b.example/2", status: 300))
		XCTAssertFalse(try follows("https://a.example/1", "https://b.example/2", answered: "https://a.example/other"))
		XCTAssertFalse(try follows("https://a.example/1", "https://user@b.example/2"))
	}
}

/// A value several threads change.
final class ManagedLocked<Value>: @unchecked Sendable {
	private let lock = NSLock()
	private var held: Value
	init(_ value: Value) { held = value }
	var value: Value { lock.withLock { held } }
	func change(_ body: (inout Value) -> Void) { lock.withLock { body(&held) } }
}

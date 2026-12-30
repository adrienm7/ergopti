// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedPACCallbackTests.swift

// ==============================================================================
// MODULE: Managed PAC Callback Tests
// DESCRIPTION:
// What one read of a proxy script answers to each thing its session tells it:
// the status and size it admits, the redirect it keeps, the errors that end it,
// and whom it still answers afterwards.
// ==============================================================================

import CFNetwork
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedPACCallbackTests: XCTestCase {
	private typealias Owner = ManagedPACSourceOwner
	private let address = "http://pac.example/a"
	private var session: URLSession!

	override func setUp() { session = URLSession(configuration: .ephemeral) }
	override func tearDown() { session.invalidateAndCancel() }

	private final class Sender: NSObject, URLAuthenticationChallengeSender {
		func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
		func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
		func cancel(_ challenge: URLAuthenticationChallenge) {}
		func performDefaultHandling(for challenge: URLAuthenticationChallenge) {}
		func rejectProtectionSpaceAndContinue(with challenge: URLAuthenticationChallenge) {}
	}

	private func url(_ text: String) -> URL { URL(string: text)! }

	private func owner() throws -> Owner {
		let owner = Owner(initial: try ManagedPACSource.Authority(url(address)),
			deadline: ProcessInfo.processInfo.systemUptime + 20, certificates: [])
		owner.current = url(address)
		return owner
	}

	private func task() -> URLSessionDataTask { session.dataTask(with: url(address)) }

	private func challenge(host: String = "pac.example", method: String = NSURLAuthenticationMethodNTLM) -> URLAuthenticationChallenge {
		let space = URLProtectionSpace(host: host, port: 80, protocol: "http", realm: nil, authenticationMethod: method)
		return URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: 0,
			failureResponse: nil, error: nil, sender: Sender())
	}

	private func answer(_ owner: Owner, _ challenge: URLAuthenticationChallenge) -> [URLSession.AuthChallengeDisposition] {
		var answers: [URLSession.AuthChallengeDisposition] = []
		owner.answer(challenge) { disposition, _ in answers.append(disposition) }
		return answers
	}

	/// A read that nothing has refused still gives its account to its own server.
	private func unrefused(_ owner: Owner) -> Bool { answer(owner, challenge()) == [.performDefaultHandling] }

	private func receive(_ owner: Owner, status: Int = 200, from: String? = nil,
						 headers: [String: String] = [:]) throws -> [URLSession.ResponseDisposition] {
		let response = try XCTUnwrap(HTTPURLResponse(url: url(from ?? address), statusCode: status,
			httpVersion: nil, headerFields: headers))
		var answers: [URLSession.ResponseDisposition] = []
		owner.urlSession(session, dataTask: task(), didReceive: response) { answers.append($0) }
		return answers
	}

	@discardableResult
	private func redirect(_ owner: Owner, to next: String = "http://next.example/b", status: Int = 302) throws -> Int {
		let response = try XCTUnwrap(HTTPURLResponse(url: url(address), statusCode: status, httpVersion: nil, headerFields: nil))
		var called = 0
		owner.urlSession(session, task: task(), willPerformHTTPRedirection: response, newRequest: URLRequest(url: url(next))) { _ in
			called += 1
		}
		return called
	}

	private func complete(_ owner: Owner, _ error: Error?) {
		let ending = URLSession(configuration: .ephemeral)
		owner.urlSession(ending, task: ending.dataTask(with: url(address)), didCompleteWithError: error)
		// Its task never starts: without this the session would wait for it, its pipes open, until the process ends.
		ending.invalidateAndCancel()
	}

	private func urlError(_ code: Int, domain: String = NSURLErrorDomain) -> NSError { NSError(domain: domain, code: code) }

	func testAGoodAnswerIsAllowedOnceAndRefusesNothing() throws {
		let read = try owner()
		XCTAssertEqual(try receive(read), [.allow])
		XCTAssertTrue(unrefused(read))
	}

	func testEachWrongAnswerIsCancelledAndEndsTheRead() throws {
		let largest = ManagedNetworkBootstrapPolicy.maximumPACSourceBytes
		let wrong: [(String, Int, String, [String: String])] = [("status", 404, address, [:]),
			("address", 200, "http://pac.example/other", [:]), ("length", 200, address, ["Content-Length": String(largest + 1)])]
		for (name, status, from, headers) in wrong {
			let read = try owner()
			XCTAssertEqual(try receive(read, status: status, from: from, headers: headers), [.cancel], name)
			XCTAssertFalse(unrefused(read), name)
		}
		XCTAssertEqual(try receive(owner(), headers: ["Content-Length": String(largest)]), [.allow])
	}

	func testARefusedReadAllowsNoLaterAnswerAndKeepsNoRedirect() throws {
		let read = try owner()
		XCTAssertEqual(try receive(read, status: 500), [.cancel])
		XCTAssertEqual(try receive(read), [.cancel])
		XCTAssertEqual(try redirect(read), 1)
		XCTAssertNil(read.nextURL)
	}

	func testBytesAreTakenOnlyAfterAnAllowedAnswer() throws {
		let early = try owner(), data = task()
		early.urlSession(session, dataTask: data, didReceive: Data([65]))
		XCTAssertFalse(unrefused(early))
		XCTAssertNotEqual(data.state, .suspended, "the transfer is stopped")
	}

	func testBytesAreBoundedTogether() throws {
		let largest = ManagedNetworkBootstrapPolicy.maximumPACSourceBytes
		let read = try owner(), data = task()
		XCTAssertEqual(try receive(read), [.allow])
		read.urlSession(session, dataTask: data, didReceive: Data(repeating: 65, count: largest))
		XCTAssertTrue(unrefused(read))
		XCTAssertEqual(data.state, .suspended)
		read.urlSession(session, dataTask: data, didReceive: Data([65]))
		XCTAssertNotEqual(data.state, .suspended, "one byte too many stops the transfer")
		XCTAssertFalse(unrefused(read))
	}

	func testBytesAfterARefusalStopTheTransfer() throws {
		let read = try owner(), data = task()
		XCTAssertEqual(try receive(read), [.allow])
		XCTAssertEqual(try receive(read, status: 404), [.cancel])
		read.urlSession(session, dataTask: data, didReceive: Data([65]))
		XCTAssertNotEqual(data.state, .suspended)
	}

	func testARedirectThatIsNotFollowedEndsTheRead() throws {
		let read = try owner()
		XCTAssertEqual(try redirect(read, status: 300), 1)
		XCTAssertNil(read.nextURL)
		XCTAssertFalse(unrefused(read))
	}

	func testTheCancellationOfARedirectIsNoFailure() throws {
		let read = try owner()
		XCTAssertEqual(try redirect(read), 1)
		XCTAssertEqual(try receive(read), [.cancel], "the redirect's own body is not wanted")
		complete(read, urlError(NSURLErrorCancelled))
		XCTAssertTrue(unrefused(read))
	}

	func testEveryOtherErrorEndsTheRead() throws {
		let unasked = try owner()
		XCTAssertEqual(try redirect(unasked), 1)
		complete(unasked, urlError(NSURLErrorCancelled))
		XCTAssertFalse(unrefused(unasked), "a cancellation this read did not ask for")

		for error in [urlError(NSURLErrorTimedOut), urlError(NSURLErrorCancelled, domain: "other")] {
			let read = try owner()
			XCTAssertEqual(try redirect(read), 1)
			XCTAssertEqual(try receive(read), [.cancel])
			complete(read, error)
			XCTAssertFalse(unrefused(read), "\(error.domain) \(error.code)")
		}

		let finished = try owner()
		complete(finished, nil)
		XCTAssertTrue(unrefused(finished))
	}

	func testBothSessionAndTaskChallengesAreAnswered() throws {
		let read = try owner()
		var answers: [URLSession.AuthChallengeDisposition] = []
		read.urlSession(session, didReceive: challenge()) { disposition, _ in answers.append(disposition) }
		read.urlSession(session, task: task(), didReceive: challenge()) { disposition, _ in answers.append(disposition) }
		XCTAssertEqual(answers, [.performDefaultHandling, .performDefaultHandling])
	}

	/// Without an extra authority the system alone judges any server's certificate.
	func testServerTrustIsLeftToTheSystem() throws {
		let trust = challenge(host: "other.example", method: NSURLAuthenticationMethodServerTrust)
		XCTAssertEqual(answer(try owner(), trust), [.performDefaultHandling])
	}

	func testAProxyIsNeverAnsweredAndEndsTheRead() throws {
		let space = URLProtectionSpace(proxyHost: "proxy.example", port: 80, type: "http", realm: nil,
			authenticationMethod: NSURLAuthenticationMethodServerTrust)
		let asked = URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: 0,
			failureResponse: nil, error: nil, sender: Sender())
		let read = try owner()
		XCTAssertEqual(answer(read, asked), [.cancelAuthenticationChallenge])
		XCTAssertFalse(unrefused(read))
	}

	func testEveryPartOfAnAddressIsChecked() throws {
		for text in ["http:///a", "http://:80/a", "http://:secret@pac.example/a"] {
			XCTAssertThrowsError(try ManagedPACSource.Authority(url(text)), text)
		}
		// The first character after the space is an ordinary one.
		XCTAssertNoThrow(try ManagedPACSource.Authority(url("http://pac.example/a!b")))
	}

	/// A line or paragraph separator would end a line of the script it is bound into.
	func testSeparatorsDecodedFromAHostAreEscaped() throws {
		for (encoded, escaped) in [("%E2%80%A8", "\\u2028"), ("%E2%80%A9", "\\u2029")] {
			let bound = try ManagedPACSource.bind("x", url: url("http://a\(encoded)b.example/"))
			XCTAssertTrue(bound.contains("a" + escaped + "b.example"), bound)
			XCTAssertFalse(bound.unicodeScalars.contains { $0.value == 0x2028 || $0.value == 0x2029 })
		}
	}

	func testAReadWhoseTimeIsOverOpensNothingAndFreesItsPlace() throws {
		let late = Owner(initial: try ManagedPACSource.Authority(url(address)), deadline: 0, certificates: [])
		XCTAssertTrue(ManagedPACSource.retain(late))
		XCTAssertNil(late.execute(url(address)))
		XCTAssertFalse(ManagedPACSource.hasDebt)
	}

	func testLessThanASecondIsStillTimeToRead() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", body: Data("x".utf8)) }
		XCTAssertEqual(ManagedPACSource.load(server.url("/a"),
			deadline: ProcessInfo.processInfo.systemUptime + 0.9, certificates: []), "x")
		XCTAssertFalse(ManagedPACSource.hasDebt)
	}
}

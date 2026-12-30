// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedNetworkAppleAnswersTests.swift

// ==============================================================================
// MODULE: Managed Network Apple Answers Tests
// DESCRIPTION:
// What the downloads do with an answer only Apple's network and certificate code
// gives: a proxy script that fails or names too many proxies, a proxy that answers
// and leaves, a port nobody listens to, a list of added certificates.
// ==============================================================================

import CFNetwork
import Darwin
import Foundation
import Security
import XCTest
@testable import ErgoptiPlus

final class ManagedNetworkAppleAnswersTests: XCTestCase {
	/// A name no network knows: only a proxy can be asked for it.
	private let origin = URL(string: "http://origin.invalid/a")!
	private var soon: TimeInterval { ProcessInfo.processInfo.systemUptime + 20 }
	private func script(_ choices: String) -> String { "function FindProxyForURL(url, host) { return '\(choices)'; }" }
	private func settings(_ script: String) -> CFDictionary {
		let fields: [String: Any] = [kCFNetworkProxiesProxyAutoConfigEnable as String: 1,
			kCFNetworkProxiesProxyAutoConfigJavaScript as String: script]
		return fields as CFDictionary
	}

	// ==============================
	// ===== 1.1) Proxy scripts =====
	// ==============================

	func testAScriptThatFailsNamesNoRoute() {
		let failing = "function FindProxyForURL(url, host) { throw 'no'; }"
		XCTAssertNil(ManagedProxyLookup.evaluateNative(url: origin, pacURL: nil, script: failing, deadline: soon))
	}

	func testAScriptIsNotAskedOnceItsTimeIsOver() {
		let late = ProcessInfo.processInfo.systemUptime - 1
		XCTAssertNil(ManagedProxyLookup.evaluateNative(url: origin, pacURL: nil, script: script("DIRECT"), deadline: late))
	}

	/// As many proxies as allowed are kept, one more refuses the whole list.
	func testTheProxiesOfAScriptAreCounted() throws {
		let three = script("PROXY one.example:1; PROXY two.example:2; DIRECT")
		func count(_ most: Int) -> Result<[[String: Any]], ManagedLookupFailure> {
			ManagedProxyLookup.resolve(url: origin, budget: 20, maximumSelections: most, settingsProvider: { self.settings(three) })
		}
		XCTAssertEqual(try count(3).get().count, 3)
		XCTAssertThrowsError(try count(2).get()) { XCTAssertEqual(($0 as? ManagedLookupFailure)?.stage, .proxyRoutes) }
	}

	func testTheProxiesOfADiscoveredScriptAreCounted() throws {
		let body = Data(script("PROXY one.example:1; PROXY two.example:2; DIRECT").utf8)
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", body: body) }
		let metadata = ManagedWPADMetadata(dhcpOption: Data(server.url("/proxy.pac").absoluteString.utf8), searchDomains: [])
		func count(_ most: Int) -> Result<[[String: Any]], ManagedLookupFailure> {
			ManagedProxyLookup.discoverStaged(url: origin, deadline: soon, maximumSelections: most, metadataProvider: { metadata })
		}
		XCTAssertEqual(try count(3).get().count, 3)
		XCTAssertThrowsError(try count(2).get()) { XCTAssertEqual(($0 as? ManagedLookupFailure)?.stage, .proxyRoutes) }
	}

	// ======================================
	// ===== 1.2) A proxy that answered =====
	// ======================================

	/// Asks for a page through two proxies in order; gives the status and the reason told.
	private func asked(_ url: URL, _ first: UInt16, _ second: UInt16) throws -> (status: Int32, reason: String?) {
		let choices = script("PROXY 127.0.0.1:\(first); PROXY 127.0.0.1:\(second)")
		let request = ManagedHTTPRequest(url: url, method: "GET", headers: [("Accept-Encoding", "identity")],
			timeout: 20, idleTimeout: 10, direct: false)
		let collector = ManagedWireFrames()
		let status = ManagedHTTPWorker.execute(request, maximumSelections: 8, settingsProvider: { self.settings(choices) },
			environment: [:], output: collector.append)
		let last = try XCTUnwrap(try collector.frames().last)
		XCTAssertEqual(last.0, 67, "it ends with its last word")
		let words = try XCTUnwrap(JSONSerialization.jsonObject(with: last.1) as? [String: Any])
		return (status, words["reason"] as? String)
	}
	private func page(_ body: String) -> Data { ManagedHTTPLocalServer.response("200 OK", body: Data(body.utf8)) }

	/// The control of the two tests below: a proxy that refuses the connection does lead to the next.
	func testAProxyNobodyHoldsLeadsToTheNext() throws {
		let next = try ManagedHTTPLocalServer { _ in self.page("next") }
		XCTAssertEqual(try asked(origin, closedPort(), next.port).status, 0)
		XCTAssertEqual(next.requests.count, 1)
	}

	func testAProxyThatStoppedInItsAnswerDoesNotLeadToTheNext() throws {
		let cut = Data("HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\nhalf".utf8)
		let first = try ManagedHTTPLocalServer { _ in cut }
		let next = try ManagedHTTPLocalServer { _ in self.page("next") }
		XCTAssertEqual(try asked(origin, first.port, next.port).status, 74)
		XCTAssertEqual(next.requests, [], "what was already given would be given twice")
	}

	func testAProxyThatLeftWithoutAWordDoesNotLeadToTheNext() throws {
		let first = try ManagedHTTPLocalServer { _ in Data() }
		let next = try ManagedHTTPLocalServer { _ in self.page("next") }
		XCTAssertEqual(try asked(origin, first.port, next.port).status, 74)
		XCTAssertFalse(first.requests.isEmpty)
		XCTAssertEqual(next.requests, [])
	}

	/// A proxy that wants a name is told as such, so the user knows what to ask their company.
	func testAProxyThatWantsANameIsTheReasonTold() throws {
		let refusal = ManagedHTTPLocalServer.response("407 Proxy Authentication Required", headers: ["Proxy-Authenticate: Basic realm=\"office\""])
		let first = try ManagedHTTPLocalServer { _ in refusal }
		let next = try ManagedHTTPLocalServer { _ in refusal }
		let told = try asked(XCTUnwrap(URL(string: "https://origin.invalid/a")), first.port, next.port)
		XCTAssertEqual(told.status, 74)
		XCTAssertEqual(told.reason, "proxy")
		XCTAssertEqual(next.requests, [])
	}

	// ===================================================
	// ===== 1.3) A port nobody holds, and the trust =====
	// ===================================================

	/// A port that was just given back, so that nothing answers there.
	private func closedPort() throws -> UInt16 {
		let server = try ManagedHTTPLocalServer { _ in Data() }
		return server.port
	}

	func testAClosedPortIsKnownWithoutWaitingForTheWholeTime() throws {
		let began = ProcessInfo.processInfo.systemUptime
		XCTAssertFalse(ManagedProxyRouteWorker.tcpReachable(host: "127.0.0.1", port: Int(try closedPort()), budget: 20))
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 10)
	}

	/// A company's certificate is added to those of the Mac, it does not replace them.
	func testTheCertificatesOfTheMacStillCountBesideAnAddedOne() throws {
		var copied: CFArray?
		XCTAssertEqual(SecTrustCopyAnchorCertificates(&copied), errSecSuccess)
		let known = try XCTUnwrap((copied as AnyObject) as? [SecCertificate])
		func trust(_ certificate: SecCertificate) throws -> SecTrust {
			var made: SecTrust?
			XCTAssertEqual(SecTrustCreateWithCertificates([certificate] as CFArray, SecPolicyCreateBasicX509(), &made), errSecSuccess)
			return try XCTUnwrap(made)
		}
		let valid = try known.filter { SecTrustEvaluateWithError(try trust($0), nil) }
		let judged = try XCTUnwrap(valid.first), added = try XCTUnwrap(valid.last)
		XCTAssertGreaterThan(valid.count, 1)
		XCTAssertTrue(ManagedCertificateAuthorities.evaluate(try trust(judged), adding: [added]))
		XCTAssertFalse(ManagedCertificateAuthorities.evaluate(try trust(judged), adding: []), "with nothing to add it is not asked")
	}

	// ===================================================
	// ===== 1.4) Numbers, as Foundation writes them =====
	// ===================================================

	/// A number written with a fraction is no count, even when the fraction is nothing.
	func testANumberWithAFractionIsNoCount() {
		XCTAssertEqual(ManagedBootstrapRequest.integer(NSNumber(value: Int64(1))), 1)
		XCTAssertNil(ManagedBootstrapRequest.integer(NSNumber(value: 1.0 as Double)))
		XCTAssertNil(ManagedBootstrapRequest.integer(NSNumber(value: 1.0 as Float)))
	}
}

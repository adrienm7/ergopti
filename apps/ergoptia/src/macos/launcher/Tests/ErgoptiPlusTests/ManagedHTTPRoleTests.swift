// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedHTTPRoleTests.swift

// ==============================================================================
// MODULE: Managed HTTP Role Tests
// DESCRIPTION:
// The process that makes one request for the downloads: what it reads before it
// asks anything of the network, the clock that ends it whatever happens, and the
// settings one chosen route becomes.
// ==============================================================================

import CFNetwork
import CoreFoundation
import Darwin
import Foundation
import Sparkle
import XCTest
@testable import ErgoptiPlus

final class ManagedHTTPRoleTests: XCTestCase {
	private var folder: URL!
	private var contents: URL { folder.appendingPathComponent("Fixture.app/Contents") }
	private var program: String { contents.path + "/MacOS/Launcher" }
	private var policy: URL {
		let shared = LuaSourceSelection.driverSubpath.replacingOccurrences(of: "/macos", with: "/_shared")
		return contents.appendingPathComponent("Resources/" + shared + "/core/network/data/proxy_policy.json")
	}

	override func setUpWithError() throws {
		folder = FileManager.default.temporaryDirectory.appendingPathComponent("http-" + UUID().uuidString).resolvingSymlinksInPath()
		for place in [contents.appendingPathComponent("MacOS"), contents.appendingPathComponent("Frameworks"), policy.deletingLastPathComponent()] {
			try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
		}
		let original = try OwnedProgramForwardingTests.launcherExecutable().path
		if link(original, program) != 0 { try FileManager.default.copyItem(atPath: original, toPath: program) }
		try FileManager.default.copyItem(at: Bundle(for: SPUUpdater.self).bundleURL, to: contents.appendingPathComponent("Frameworks/Sparkle.framework"))
		let information = ["CFBundleIdentifier": Identifiers.BundleIds.launcher + ".http", "CFBundleExecutable": "Launcher", "CFBundlePackageType": "APPL", "CFBundleVersion": "1"]
		try PropertyListSerialization.data(fromPropertyList: information, format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
		try write(["max_selections": 3])
	}
	override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }
	private func write(_ fields: Any) throws { try JSONSerialization.data(withJSONObject: fields).write(to: policy) }

	private func request(_ url: String, timeout: Any = 20, idle: Double = 5) throws -> String {
		let fields: [String: Any] = ["version": 1, "url": url, "method": "GET", "headers": [["X-A", "b"]], "timeout": timeout, "idle_timeout": idle, "direct": true]
		return String(decoding: try JSONSerialization.data(withJSONObject: fields), as: UTF8.self)
	}
	/// What the role answers to these words, as tagged frames, and its exit.
	private func answer(_ words: String, idle: String = "5", budget: String = "20", hangsUp: Bool = true, extra: [String] = []) throws -> (frames: [(tag: UInt8, bytes: Data)], exit: Int32?) {
		let role = try LauncherRoleProcess(["--managed-http-worker", idle, budget] + extra, at: program)
		defer { role.end() }
		if !words.isEmpty { role.say(words) }
		if hangsUp { role.hangUp() }
		var said = Data(), bytes = [UInt8](repeating: 0, count: 65_536)
		while true { let count = Darwin.read(role.output, &bytes, bytes.count); if count <= 0 { break }; said.append(contentsOf: bytes.prefix(count)) }
		var frames: [(UInt8, Data)] = []
		while said.count >= 5 {
			let size = said.prefix(4).reduce(0) { $0 << 8 | Int($1) }
			frames.append((said[said.startIndex + 4], Data(said.dropFirst(5).prefix(size - 1))))
			said = Data(said.dropFirst(4 + size))
		}
		XCTAssertEqual(said.count, 0)
		return (frames, role.exit())
	}
	private func json(_ bytes: Data?) throws -> NSDictionary? { try bytes.map { try JSONSerialization.jsonObject(with: $0) } as? NSDictionary }

	func testOneRequestIsMadeAndItsAnswerPassedOn() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK", body: Data("hello".utf8)) }
		for budget in ["20", "none"] {
			let (frames, exit) = try answer(try request(server.url("/a").absoluteString, timeout: budget == "none" ? NSNull() : 20), budget: budget)
			XCTAssertEqual(exit, 0, budget)
			XCTAssertEqual(frames.map(\.tag), [72, 68, 67], budget)
			XCTAssertEqual(frames.dropFirst().first?.bytes, Data("hello".utf8))
			XCTAssertEqual(try json(frames.last?.bytes), ["version": 1, "success": true, "reason": "complete"])
		}
		XCTAssertEqual(server.requests.count, 2)
	}

	func testWordsThatAreNotTheRequestAskedForReachNoServer() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK") }
		let url = server.url("/a").absoluteString, whole = try request(url)
		let cases: [(String, String, String, String)] = [
			("nothing", "", "5", "20"), ("no request", "{}", "5", "20"), ("another budget", whole, "5", "19"), ("no budget", whole, "5", "none"),
			("a longer wait than allowed", whole, "4.9", "20"), ("too many words", String(repeating: " ", count: 65_537 - whole.utf8.count) + whole, "5", "20"),
		]
		for (name, words, idle, budget) in cases {
			let (frames, exit) = try answer(words, idle: idle, budget: budget)
			XCTAssertEqual(frames.count, 0, name)
			XCTAssertEqual(exit, 64, name)
		}
		for (idle, budget) in [("x", "20"), ("0", "20"), ("-1", "20"), ("inf", "20"), ("nan", "20"), ("5", "x"), ("5", "0"), ("5", "-1"), ("5", "inf"), ("5", "None")] {
			XCTAssertEqual(ManagedHTTPWorker.run(arguments: ["launcher", "--managed-http-worker", idle, budget]), 64, "\(idle) \(budget)")
		}
		XCTAssertEqual(ManagedHTTPWorker.run(arguments: ["launcher", "--managed-http-worker", "5"]), 64)
		XCTAssertEqual(ManagedHTTPWorker.run(arguments: ["launcher", "--managed-http-worker", "5", "20", "x"]), 64)
		XCTAssertEqual(server.requests.count, 0)
		let most = try answer(String(repeating: " ", count: 65_536 - whole.utf8.count) + whole)
		XCTAssertEqual(most.exit, 0, "the longest words that are read")
	}

	func testWithoutItsPolicyNothingIsAsked() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("200 OK") }
		let refusal: NSDictionary = ["version": 1, "success": false, "reason": "unavailable", "native_refusal_stage": "native_policy_load"]
		for policy in [["max_selections": 0], ["max_selections": -1], ["max_selections": true], ["max_selections": 1.5], ["max_selections": "3"], [:], [1], nil] as [Any?] {
			if let policy { try write(policy) } else { try FileManager.default.removeItem(at: self.policy) }
			let (frames, exit) = try answer(try request(server.url("/a").absoluteString))
			XCTAssertEqual(exit, 78, "\(policy ?? "absent")")
			XCTAssertEqual(frames.map(\.tag), [67], "\(policy ?? "absent")")
			XCTAssertEqual(try json(frames.first?.bytes), refusal, "\(policy ?? "absent")")
		}
		XCTAssertEqual(server.requests.count, 0)
	}

	func testTheClockEndsARoleThatIsNeverToldEverything() throws {
		let began = ProcessInfo.processInfo.systemUptime
		let (frames, exit) = try answer("{", budget: "0.4", hangsUp: false)
		XCTAssertEqual(frames.count, 0)
		XCTAssertEqual(exit, 75)
		XCTAssertGreaterThanOrEqual(ProcessInfo.processInfo.systemUptime - began, 0.4)
		XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - began, 10)
	}

	// ========================
	// ===== 1.1) Routes =====
	// ========================

	private func route(_ kind: CFString, _ host: Any? = "relay.example", _ port: Any? = 8080) -> [String: Any] {
		var route: [String: Any] = [kCFProxyTypeKey as String: kind as String]
		route[kCFProxyHostNameKey as String] = host; route[kCFProxyPortNumberKey as String] = port
		return route
	}
	/// Everything the system would add by itself is off, then this one route.
	private func settings(_ changes: [String: Any] = [:]) -> NSDictionary {
		let off: [String: Any] = [kCFNetworkProxiesHTTPEnable as String: 0, kCFNetworkProxiesHTTPSEnable as String: 0, kCFNetworkProxiesSOCKSEnable as String: 0,
			kCFNetworkProxiesProxyAutoConfigEnable as String: 0, kCFNetworkProxiesProxyAutoDiscoveryEnable as String: 0,
			kCFNetworkProxiesExceptionsList as String: [String](), kCFNetworkProxiesExcludeSimpleHostnames as String: 0]
		return off.merging(changes) { $1 } as NSDictionary
	}

	func testAChosenRouteIsTheOnlyOneUsed() {
		XCTAssertEqual(ManagedProxyLookup.dictionary(route: route(kCFProxyTypeNone, nil, nil)) as NSDictionary?, settings())
		let web: [String: Any] = [kCFNetworkProxiesHTTPEnable as String: 1, kCFNetworkProxiesHTTPProxy as String: "relay.example", kCFNetworkProxiesHTTPPort as String: 8080,
			kCFNetworkProxiesHTTPSEnable as String: 1, kCFNetworkProxiesHTTPSProxy as String: "relay.example", kCFNetworkProxiesHTTPSPort as String: 8080]
		for kind in [kCFProxyTypeHTTP, kCFProxyTypeHTTPS] { XCTAssertEqual(ManagedProxyLookup.dictionary(route: route(kind)) as NSDictionary?, settings(web)) }
		XCTAssertEqual(ManagedProxyLookup.dictionary(route: route(kCFProxyTypeSOCKS)) as NSDictionary?, settings([kCFNetworkProxiesSOCKSEnable as String: 1,
			kCFNetworkProxiesSOCKSProxy as String: "relay.example", kCFNetworkProxiesSOCKSPort as String: 8080]))
		for port in [1, 65_535] { XCTAssertNotNil(ManagedProxyLookup.dictionary(route: route(kCFProxyTypeHTTP, "a", port))) }
	}
	func testARouteThatIsNotWholeIsNoRoute() {
		XCTAssertNil(ManagedProxyLookup.dictionary(route: [:]))
		for kind in [kCFProxyTypeFTP, kCFProxyTypeAutoConfigurationURL, kCFProxyTypeAutoConfigurationJavaScript] { XCTAssertNil(ManagedProxyLookup.dictionary(route: route(kind))) }
		for host in [nil, "", 1, "a b", "a\n", "a\u{7F}"] as [Any?] { XCTAssertNil(ManagedProxyLookup.dictionary(route: route(kCFProxyTypeHTTP, host)), "\(host ?? "nil")") }
		for port in [nil, "80", true, 0, -1, 65_536, 80.5] as [Any?] { XCTAssertNil(ManagedProxyLookup.dictionary(route: route(kCFProxyTypeSOCKS, "a", port)), "\(port ?? "nil")") }
	}

	// ===========================
	// ===== 1.2) Discovery =====
	// ===========================

	private let target = URL(string: "http://origin.example/")!
	private func stage(_ body: () -> Result<[[String: Any]], ManagedLookupFailure>) -> ManagedHTTPFailureStage? {
		if case .failure(let failure) = body() { return failure.stage }
		return nil
	}
	private var soon: TimeInterval { ProcessInfo.processInfo.systemUptime + 10 }

	func testADiscoveryThatNamesNoScriptSaysSo() {
		func discover(_ option: Data?, _ domains: [String] = [], maximum: Int = 3, deadline: TimeInterval? = nil) -> ManagedHTTPFailureStage? {
			stage { ManagedProxyLookup.discoverStaged(url: self.target, deadline: deadline ?? self.soon, maximumSelections: maximum,
				metadataProvider: { ManagedWPADMetadata(dhcpOption: option, searchDomains: domains) }) }
		}
		XCTAssertEqual(discover(nil), .wpadDiscovery)
		XCTAssertEqual(discover(Data("ftp://a/".utf8)), .wpadDiscovery)
		XCTAssertEqual(discover(Data("http://127.0.0.1/a".utf8), maximum: 0), .wpadDiscovery)
		XCTAssertEqual(discover(Data("http://127.0.0.1/a".utf8), deadline: 1), .proxyBudget)
		XCTAssertNil(ManagedProxyLookup.discover(url: target, deadline: soon, maximumSelections: 3, metadataProvider: { ManagedWPADMetadata(dhcpOption: nil, searchDomains: []) }))
	}

	func testAScriptThatCannotBeFetchedOrIsNotNamedOnceIsRefused() throws {
		let server = try ManagedHTTPLocalServer { _ in ManagedHTTPLocalServer.response("404 Not Found") }
		XCTAssertEqual(stage { ManagedProxyLookup.evaluateStaged(url: self.target, pacURL: server.url("/proxy.pac"), script: nil, deadline: self.soon) }, .pacDownload)
		XCTAssertEqual(stage { ManagedProxyLookup.discoverStaged(url: self.target, deadline: self.soon, maximumSelections: 1,
			metadataProvider: { ManagedWPADMetadata(dhcpOption: Data(server.url("/wpad.dat").absoluteString.utf8), searchDomains: []) }) }, .pacDownload)
		XCTAssertEqual(server.requests.map { $0.split(separator: " ").dropFirst().first }, ["/proxy.pac", "/wpad.dat"])
		XCTAssertEqual(stage { ManagedProxyLookup.evaluateStaged(url: self.target, pacURL: server.url("/a"), script: "x", deadline: self.soon) }, .pacEvaluation)
		XCTAssertEqual(stage { ManagedProxyLookup.evaluateStaged(url: self.target, pacURL: nil, script: nil, deadline: self.soon) }, .pacEvaluation)
		XCTAssertEqual(stage { ManagedProxyLookup.evaluateStaged(url: self.target, pacURL: nil, script: "x", deadline: 1) }, .proxyBudget)
		XCTAssertNil(ManagedProxyLookup.evaluate(url: target, pacURL: nil, script: nil, deadline: soon))
		XCTAssertNil(ManagedProxyLookup.evaluateNative(url: target, pacURL: nil, script: nil, deadline: soon))
		XCTAssertNil(ManagedProxyLookup.evaluateNative(url: target, pacURL: nil, script: "x", deadline: 1))
		XCTAssertEqual(server.requests.count, 2)
	}

	func testALookupWithoutTimeOrSettingsNamesItsStage() {
		func resolve(_ budget: TimeInterval) -> ManagedHTTPFailureStage? { stage { ManagedProxyLookup.resolve(url: self.target, budget: budget, maximumSelections: 3, settingsProvider: { nil }) } }
		for budget in [0, -1, .infinity, .nan] as [TimeInterval] { XCTAssertEqual(resolve(budget), .proxyBudget, "\(budget)") }
		XCTAssertEqual(resolve(5), .proxyLookup)
		XCTAssertNil(ManagedProxyLookup.routes(url: target, budget: 5, maximumSelections: 3, settingsProvider: { nil }))
		XCTAssertEqual(stage { ManagedProxyLookup.resolve(url: self.target, budget: 0.01, maximumSelections: 3, settingsProvider: {
			let late = ProcessInfo.processInfo.systemUptime + 0.02
			while ProcessInfo.processInfo.systemUptime < late { usleep(LauncherTimings.testFastPoll.microseconds) }
			return [:] as CFDictionary
		}) }, .proxyBudget, "the settings came too late")
	}

	func testANameToSearchInIsAWholeDomain() {
		func found(_ domain: String) -> Bool { ManagedProxyLookup.discoveryURLs(dhcpOption: nil, searchDomains: [domain])?.isEmpty == false }
		let label = String(repeating: "a", count: 63)
		for domain in ["corp", "corp.", "a-1.Example", "0.9", label, [label, label, label, String(repeating: "a", count: 61)].joined(separator: ".")] { XCTAssertTrue(found(domain), domain) }
		for domain in ["", ".", "a..b", "-a", "a-", "a.-b", "a_b", "é", "a b", "a/b", "a:b", "a`b", "a{b", label + "a", [label, label, label, String(repeating: "a", count: 62)].joined(separator: ".")] {
			XCTAssertFalse(found(domain), domain)
		}
		func option(_ text: String) -> [URL]? { ManagedProxyLookup.discoveryURLs(dhcpOption: Data(text.utf8), searchDomains: ["corp"]) }
		XCTAssertEqual(option("https://a.example/p?q")?.map(\.absoluteString), ["https://a.example/p?q"])
		for text in ["", "http://a.example/ ", "http://a.example/\n", "http://a.example/\u{7F}", "ftp://a.example/", "a.example", "http:///p", "http://u@a.example/", "http://u:p@a.example/", "http://a.example/#f"] {
			XCTAssertNil(option(text), text)
		}
		XCTAssertNil(ManagedProxyLookup.discoveryURLs(dhcpOption: Data([0xff]), searchDomains: ["corp"]))
		XCTAssertEqual(ManagedProxyLookup.discoveryURLs(dhcpOption: nil, searchDomains: ["bad_", "corp"])?.map(\.absoluteString), ["http://wpad/wpad.dat"])
	}

	// =============================
	// ===== 1.3) Error causes =====
	// =============================

	func testEachCauseOfARefusedCertificateHasItsWord() throws {
		func kind(_ domain: String, _ code: Int) throws -> String? {
			let observed = managedHTTPTLSDiagnostic(NSError(domain: domain, code: code), additionalAnchorCount: 1)
			return try XCTUnwrap((observed["causes"] as? [[String: Any]])?.first)["kind"] as? String
		}
		for (code, word) in [(NSURLErrorServerCertificateUntrusted, "certificate_untrusted"), (NSURLErrorServerCertificateHasBadDate, "certificate_date_invalid"),
							 (NSURLErrorServerCertificateNotYetValid, "certificate_not_yet_valid"), (NSURLErrorServerCertificateHasUnknownRoot, "unknown_root"), (NSURLErrorTimedOut, "unknown")] {
			XCTAssertEqual(try kind(NSURLErrorDomain, code), word)
			XCTAssertEqual(try kind(NSPOSIXErrorDomain, code), "unknown")
		}
		let posix = managedHTTPTLSDiagnostic(NSError(domain: NSPOSIXErrorDomain, code: 61, userInfo: ["_kCFStreamErrorDomainKey": 1, "_kCFStreamErrorCodeKey": 61]), additionalAnchorCount: 0)
		let cause = try XCTUnwrap((posix["causes"] as? [[String: Any]])?.first)
		XCTAssertEqual(cause["domain"] as? String, "posix")
		XCTAssertEqual(cause["code"] as? Int, 61)
		XCTAssertTrue(cause["stream_domain"] is NSNull && cause["stream_code"] is NSNull)
		#if DEBUG
		XCTAssertEqual(managedHTTPNativeErrorFacts(NSError(domain: NSOSStatusErrorDomain, code: -9807, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: 61)])), [
			"# native_http_error_chain node=0 domain=osstatus code=-9807 stream_domain=none stream_code=none", "# native_http_error_chain node=1 domain=posix code=61 stream_domain=none stream_code=none"])
		for (value, seen) in [(Int64(Int32.min), true), (Int64(Int32.max), true), (Int64(Int32.min) - 1, false)] {
			let fact = managedHTTPNativeErrorFacts(NSError(domain: NSURLErrorDomain, code: -1, userInfo: ["_kCFStreamErrorDomainKey": value, "_kCFStreamErrorCodeKey": 0])).first
			XCTAssertEqual(fact?.contains("stream_domain=\(value) stream_code=0"), seen, "\(value)")
		}
		#endif
	}
}

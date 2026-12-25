// apps/ergoptia/src/macos/launcher/Tests/ErgoptiPlusTests/ManagedRouteResolutionTests.swift

// ==============================================================================
// MODULE: Managed Route Resolution Tests
// DESCRIPTION:
// Where the address of an automatic configuration may come from, and the
// settings a selected route becomes: no other proxy stays enabled beside it.
// ==============================================================================

import CFNetwork
import Foundation
import XCTest
@testable import ErgoptiPlus

final class ManagedRouteResolutionTests: XCTestCase {
	private typealias Route = [String: Any]
	private let direct: Route = [kCFProxyTypeKey as String: kCFProxyTypeNone as String]

	private func proxy(_ host: String = "relay", kind: CFString = kCFProxyTypeHTTP, port: Any = NSNumber(value: 3128)) -> Route {
		[kCFProxyTypeKey as String: kind as String, kCFProxyHostNameKey as String: host, kCFProxyPortNumberKey as String: port]
	}

	func testADiscoveredAddressIsTheNetworksOwnOrTheCompanyName() {
		let urls = { (text: String) in
			ManagedProxyLookup.discoveryURLs(dhcpOption: Data(text.utf8), searchDomains: ["corp"])?.map(\.absoluteString)
		}
		for text in ["http://pac/a", "https://pac.example/a~"] { XCTAssertEqual(urls(text), [text]) }
		for text in ["", "ftp://pac/a", "http:///a", "http://u@pac/a", "http://pac/a#b", "http://pac/ a", "http://pac/\u{7F}", "pac"] {
			XCTAssertNil(urls(text), text.debugDescription)
		}
		let label = String(repeating: "a", count: 63)
		let longest = [label, label, label, String(repeating: "a", count: 61)].joined(separator: ".")
		XCTAssertEqual(longest.count, 253)
		for domain in ["a", "corp.example.", "A-9.z0", label, longest] {
			XCTAssertEqual(ManagedProxyLookup.discoveryURLs(dhcpOption: nil, searchDomains: ["", domain])?.count, 1, domain)
		}
		for domain in ["", ".", "a..b", "-a", "a-", "a_b", "é", "a/b", "a:b", "a`b", "a{b", label + "a", longest + "a"] {
			XCTAssertEqual(ManagedProxyLookup.discoveryURLs(dhcpOption: nil, searchDomains: [domain]), [], domain)
		}
	}

	func testTheSelectedRouteIsTheOnlyOneEnabled() throws {
		let keys = [kCFNetworkProxiesHTTPEnable, kCFNetworkProxiesHTTPSEnable, kCFNetworkProxiesSOCKSEnable,
			kCFNetworkProxiesProxyAutoConfigEnable, kCFNetworkProxiesProxyAutoDiscoveryEnable, kCFNetworkProxiesExcludeSimpleHostnames]
		let enabled = { (route: Route) -> [Int?]? in
			ManagedProxyLookup.dictionary(route: route).map { settings in keys.map { settings[$0 as String] as? Int } }
		}
		XCTAssertEqual(enabled(direct), [0, 0, 0, 0, 0, 0])
		XCTAssertEqual(enabled(proxy()), [1, 1, 0, 0, 0, 0])
		XCTAssertEqual(enabled(proxy(kind: kCFProxyTypeHTTPS)), [1, 1, 0, 0, 0, 0])
		XCTAssertEqual(enabled(proxy(kind: kCFProxyTypeSOCKS)), [0, 0, 1, 0, 0, 0])
		let http = try XCTUnwrap(ManagedProxyLookup.dictionary(route: proxy("relay.example", port: NSNumber(value: 65535))))
		for (host, port) in [(kCFNetworkProxiesHTTPProxy, kCFNetworkProxiesHTTPPort), (kCFNetworkProxiesHTTPSProxy, kCFNetworkProxiesHTTPSPort)] {
			XCTAssertEqual(http[host as String] as? String, "relay.example")
			XCTAssertEqual(http[port as String] as? Int, 65535)
		}
		let socks = try XCTUnwrap(ManagedProxyLookup.dictionary(route: proxy("s", kind: kCFProxyTypeSOCKS, port: NSNumber(value: 1))))
		XCTAssertEqual(socks[kCFNetworkProxiesSOCKSProxy as String] as? String, "s")
		XCTAssertEqual(socks[kCFNetworkProxiesSOCKSPort as String] as? Int, 1)
		XCTAssertEqual(socks[kCFNetworkProxiesExceptionsList as String] as? [String], [])
		for port in [NSNumber(value: 0), NSNumber(value: 65536), NSNumber(value: 1.5), NSNumber(value: true), "80"] as [Any] {
			XCTAssertNil(ManagedProxyLookup.dictionary(route: proxy(port: port)), "\(port)")
		}
		for host in ["", "a b", "a\u{7F}"] { XCTAssertNil(ManagedProxyLookup.dictionary(route: proxy(host))) }
		XCTAssertNil(ManagedProxyLookup.dictionary(route: proxy(kind: kCFProxyTypeFTP)))
		XCTAssertNil(ManagedProxyLookup.dictionary(route: [:]))
	}
}

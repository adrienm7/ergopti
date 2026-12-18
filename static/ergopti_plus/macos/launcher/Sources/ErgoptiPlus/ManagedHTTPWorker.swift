// Sources/ErgoptiPlus/ManagedHTTPWorker.swift
// Native request-level transport for owned download clients. Private request
// bytes travel over stdin; stdout is a bounded binary protocol, never a log.

import CFNetwork
import CoreFoundation
import CPOSIXCompatibility
import Darwin
import Foundation
import Security
import SystemConfiguration

/// One exact, replayable HTTP request. Redirects belong to the caller, so every
/// redirected URL crosses the same native request boundary again.
// BEGIN GENERATED NATIVE HTTP FAILURE STAGES
// Generated from static/ergopti_plus/_shared/core/network/data/native_http_failure_stages.json; do not edit this span.
enum ManagedHTTPFailureStage: String, CaseIterable {
	case policyLoad = "native_policy_load"
	case selectionBound = "native_selection_bound"
	case proxyLookup = "native_proxy_lookup"
	case proxyBudget = "native_proxy_budget"
	case proxyCandidates = "native_proxy_candidates"
	case pacDownload = "native_pac_download"
	case pacEvaluation = "native_pac_evaluation"
	case proxyRoutes = "native_proxy_routes"
	case wpadDiscovery = "native_wpad_discovery"
	case proxyDictionary = "native_proxy_dictionary"
	case routeEmpty = "native_route_empty"
	case certificateLoad = "native_certificate_load"
	case lookupDeadline = "native_lookup_deadline"
	case dispatchDeadline = "native_dispatch_deadline"
	case sessionTerminal = "native_session_terminal"

	func permits(reason: String) -> Bool {
		switch self {
		case .policyLoad: return ["unavailable"].contains(reason)
		case .selectionBound: return ["unavailable"].contains(reason)
		case .proxyLookup: return ["unavailable"].contains(reason)
		case .proxyBudget: return ["unavailable"].contains(reason)
		case .proxyCandidates: return ["unavailable"].contains(reason)
		case .pacDownload: return ["unavailable"].contains(reason)
		case .pacEvaluation: return ["unavailable"].contains(reason)
		case .proxyRoutes: return ["unavailable"].contains(reason)
		case .wpadDiscovery: return ["unavailable"].contains(reason)
		case .proxyDictionary: return ["proxy"].contains(reason)
		case .routeEmpty: return ["unavailable"].contains(reason)
		case .certificateLoad: return ["certificate"].contains(reason)
		case .lookupDeadline: return ["deadline"].contains(reason)
		case .dispatchDeadline: return ["deadline"].contains(reason)
		case .sessionTerminal: return ["deadline", "cancelled", "offline", "certificate", "proxy", "connect", "unavailable", "protocol", "content_encoding"].contains(reason)
		}
	}
}
// END GENERATED NATIVE HTTP FAILURE STAGES

struct ManagedHTTPRequest {
	let url: URL
	let method: String
	let headers: [(String, String)]
	let timeout: TimeInterval?
	let idleTimeout: TimeInterval
	let direct: Bool

	static func parse(_ bytes: Data) -> ManagedHTTPRequest? {
		guard bytes.count <= 65_536,
			let object = try? JSONSerialization.jsonObject(with: bytes),
			let fields = object as? [String: Any],
			Set(fields.keys) == Set(["version", "url", "method", "headers", "timeout", "idle_timeout", "direct"]),
			let version = fields["version"] as? NSNumber,
			CFGetTypeID(version) != CFBooleanGetTypeID(), version.doubleValue == 1,
			let text = fields["url"] as? String, !text.utf8.contains(0),
			let url = URL(string: text), let scheme = url.scheme, ["https", "http"].contains(scheme),
			let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
			url.fragment == nil,
			let method = fields["method"] as? String, ["GET", "HEAD"].contains(method),
			let pairs = fields["headers"] as? [[String]], pairs.count <= 128,
			let idle = fields["idle_timeout"] as? NSNumber,
			CFGetTypeID(idle) != CFBooleanGetTypeID(), idle.doubleValue.isFinite, idle.doubleValue > 0,
			let directNumber = fields["direct"] as? NSNumber,
			CFGetTypeID(directNumber) == CFBooleanGetTypeID()
		else { return nil }
		let timeout: TimeInterval?
		if fields["timeout"] is NSNull { timeout = nil }
		else if let value = fields["timeout"] as? NSNumber,
			CFGetTypeID(value) != CFBooleanGetTypeID(), value.doubleValue.isFinite, value.doubleValue > 0 {
			timeout = value.doubleValue
		} else { return nil }
		let punctuation = Set("!#$%&'*+-.^_`|~".utf8)
		var names = Set<String>()
		var headers: [(String, String)] = []
		for pair in pairs {
			guard pair.count == 2, !pair[0].isEmpty,
				pair[0].utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0)
					|| (97...122).contains($0) || punctuation.contains($0) }),
				!pair[1].unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }),
				names.insert(pair[0].lowercased()).inserted
			else { return nil }
			headers.append((pair[0], pair[1]))
		}
		return ManagedHTTPRequest(url: url, method: method, headers: headers,
			timeout: timeout, idleTimeout: idle.doubleValue, direct: directNumber.boolValue)
	}
}

/// The payload byte tags distinguish headers, body and terminal evidence. A
/// truncated pipe never becomes successful EOF, even after response headers.
enum ManagedHTTPFrame {
	static let maximumPayload = 65_536

	static func encode(tag: UInt8, bytes: Data) -> Data? {
		guard bytes.count < maximumPayload else { return nil }
		let count = UInt32(bytes.count + 1)
		var result = Data([
			UInt8((count >> 24) & 255), UInt8((count >> 16) & 255),
			UInt8((count >> 8) & 255), UInt8(count & 255), tag
		])
		result.append(bytes)
		return result
	}
}

private final class ManagedPACResult {
	var received = false
	var proxies: CFArray?
	var failed = false
}

private func managedPACCallback(_ context: UnsafeMutableRawPointer, _ proxies: CFArray, _ error: CFError?) {
	#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
	managedHTTPFixtureStage("pac_callback")
	#endif
	let result = Unmanaged<ManagedPACResult>.fromOpaque(context).takeUnretainedValue()
	result.proxies = error == nil ? proxies : nil
	result.failed = error != nil
	result.received = true
}

/// Native discovery metadata stays separate from test-owned PAC settings.
struct ManagedWPADMetadata {
	let dhcpOption: Data?
	let searchDomains: [String]
}

/// The step of the route lookup that named no usable route. Only the closed
/// stage is kept: the PAC address names the company intranet and is never read
/// back into a log or a refusal.
struct ManagedLookupFailure: Error {
	let stage: ManagedHTTPFailureStage
}

/// Resolves the exact URL explicitly, before origin TLS. An authority-only
/// CONNECT observation is never used as the PAC input.
enum ManagedProxyLookup {
	/// Routes only, for callers that do not need to name the failing step.
	static func routes(url: URL, budget: TimeInterval, maximumSelections: Int,
		settingsProvider: () -> CFDictionary? = { CFNetworkCopySystemProxySettings()?.takeRetainedValue() },
		certificates: [SecCertificate] = [],
		discoveryMetadataProvider: () -> ManagedWPADMetadata = { ManagedProxyLookup.discoveryMetadata() }) -> [[String: Any]]? {
		return try? resolve(url: url, budget: budget, maximumSelections: maximumSelections,
			settingsProvider: settingsProvider, certificates: certificates,
			discoveryMetadataProvider: discoveryMetadataProvider).get()
	}

	/// Same lookup as `routes`; a failure names the exact step that gave up.
	static func resolve(url: URL, budget: TimeInterval, maximumSelections: Int,
		settingsProvider: () -> CFDictionary? = { CFNetworkCopySystemProxySettings()?.takeRetainedValue() },
		certificates: [SecCertificate] = [],
		discoveryMetadataProvider: () -> ManagedWPADMetadata = { ManagedProxyLookup.discoveryMetadata() }) -> Result<[[String: Any]], ManagedLookupFailure> {
		guard budget.isFinite, budget > 0 else { return .failure(ManagedLookupFailure(stage: .proxyBudget)) }
		let deadline = ProcessInfo.processInfo.systemUptime + budget
		guard !ManagedPACSource.hasDebt else { return .failure(ManagedLookupFailure(stage: .proxyBudget)) }
		guard let settings = settingsProvider() else { return .failure(ManagedLookupFailure(stage: .proxyLookup)) }
		guard ProcessInfo.processInfo.systemUptime < deadline else { return .failure(ManagedLookupFailure(stage: .proxyBudget)) }
		let dictionary = (settings as AnyObject) as? [String: Any]
		let discoveryEnabled = (dictionary?[kCFNetworkProxiesProxyAutoDiscoveryEnable as String] as? NSNumber)?.boolValue == true
		#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
		managedHTTPFixtureStage("proxy_copy")
		#endif
		let initial: AnyObject = CFNetworkCopyProxiesForURL(url as CFURL, settings).takeRetainedValue()
		#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
		managedHTTPFixtureStage("proxy_copied")
		#endif
		guard let candidates = initial as? [[String: Any]], !candidates.isEmpty || discoveryEnabled,
			candidates.count <= maximumSelections else { return .failure(ManagedLookupFailure(stage: .proxyCandidates)) }
		// A native PAC callback owns the complete choice list. Initial fallback
		// entries cannot add DIRECT or fixed proxies that the script omitted.
		let hasNativePAC = candidates.contains(where: {
			let kind = $0[kCFProxyTypeKey as String] as? String
			return kind == kCFProxyTypeAutoConfigurationURL as String
				|| kind == kCFProxyTypeAutoConfigurationJavaScript as String
		})
		var routes: [[String: Any]] = []
		for candidate in candidates {
			guard let kind = candidate[kCFProxyTypeKey as String] as? String else {
				return .failure(ManagedLookupFailure(stage: .proxyCandidates))
			}
			if kind == kCFProxyTypeAutoConfigurationURL as String {
				guard let pacURL = candidate[kCFProxyAutoConfigurationURLKey as String] as? URL else {
					return .failure(ManagedLookupFailure(stage: .proxyCandidates))
				}
				switch evaluateStaged(url: url, pacURL: pacURL, script: nil, deadline: deadline, certificates: certificates) {
				case .failure(let failure): return .failure(failure)
				case .success(let expanded):
					guard !expanded.isEmpty else { return .failure(ManagedLookupFailure(stage: .proxyRoutes)) }
					routes.append(contentsOf: expanded)
				}
			} else if kind == kCFProxyTypeAutoConfigurationJavaScript as String {
				guard let script = candidate[kCFProxyAutoConfigurationJavaScriptKey as String] as? String else {
					return .failure(ManagedLookupFailure(stage: .proxyCandidates))
				}
				switch evaluateStaged(url: url, pacURL: nil, script: script, deadline: deadline, certificates: certificates) {
				case .failure(let failure): return .failure(failure)
				case .success(let expanded):
					guard !expanded.isEmpty else { return .failure(ManagedLookupFailure(stage: .proxyRoutes)) }
					routes.append(contentsOf: expanded)
				}
			} else if !hasNativePAC { routes.append(candidate) }
			guard routes.count <= maximumSelections else { return .failure(ManagedLookupFailure(stage: .proxyRoutes)) }
		}
		// CFNetwork can expose discovery as a flag without a PAC candidate.
		// Join that native state to public DHCP/DNS discovery metadata; never
		// relabel the initial DIRECT entry as proof that WPAD has completed.
		if discoveryEnabled,
			!hasNativePAC {
			switch discoverStaged(url: url, deadline: deadline, maximumSelections: maximumSelections,
				certificates: certificates, metadataProvider: discoveryMetadataProvider) {
			case .failure(let failure): return .failure(failure)
			case .success(let discovered): routes = discovered
			}
		}
		#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
		managedHTTPFixtureStage("routes_done")
		managedHTTPFixtureRoutes(routes)
		#endif
		return routes.isEmpty ? .failure(ManagedLookupFailure(stage: .proxyRoutes)) : .success(routes)
	}

	/// Public SystemConfiguration metadata for the current primary service.
	/// The actual resolver owns search order and scoped DNS behavior. Configured
	/// metadata admits discovery, rather than constructing or devolving suffixes.
	static func discoveryURLs(dhcpOption: Data?, searchDomains: [String]) -> [URL]? {
		if let dhcpOption {
			guard !dhcpOption.isEmpty,
				let text = String(data: dhcpOption, encoding: .utf8),
				!text.unicodeScalars.contains(where: { $0.value < 33 || $0.value == 127 }),
				let endpoint = URL(string: text), let scheme = endpoint.scheme,
				["http", "https"].contains(scheme), let host = endpoint.host, !host.isEmpty,
				endpoint.user == nil, endpoint.password == nil, endpoint.fragment == nil
			else { return nil }
			// A supplied DHCP URL owns discovery. Invalid/unreachable DHCP PAC
			// is a refusal, rather than an unannounced switch to DNS discovery.
			return [endpoint]
		}
		let configured = searchDomains.contains { domain in
			let normalized = domain.lowercased().hasSuffix(".") ? String(domain.lowercased().dropLast()) : domain.lowercased()
			let labels = normalized.split(separator: ".", omittingEmptySubsequences: false)
			return normalized.utf8.count <= 253 && !labels.isEmpty
				&& labels.allSatisfy { label in
					!label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-"
						&& label.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
				}
		}
		guard configured else { return [] }
		// CFNetwork performs this lookup through native DNS. Single-label company
		// domains remain valid; no application public-suffix approximation is used.
		guard let endpoint = URL(string: "http://wpad/wpad.dat") else { return nil }
		return [endpoint]
	}

	static func discoveryMetadata() -> ManagedWPADMetadata {
		var option: Data?
		if let info = SCDynamicStoreCopyDHCPInfo(nil, nil), let native = DHCPInfoGetOptionData(info, 252) {
			option = native as Data
		}
		let nativeDNS = SCDynamicStoreCopyValue(nil, "State:/Network/Global/DNS" as CFString) as? [String: Any]
		var domains = nativeDNS?[kSCPropNetDNSSearchDomains as String] as? [String] ?? []
		if let domain = nativeDNS?[kSCPropNetDNSDomainName as String] as? String { domains.append(domain) }
		return ManagedWPADMetadata(dhcpOption: option, searchDomains: domains)
	}

	static func discover(url: URL, deadline: TimeInterval, maximumSelections: Int,
		certificates: [SecCertificate] = [],
		metadataProvider: () -> ManagedWPADMetadata = { ManagedProxyLookup.discoveryMetadata() }) -> [[String: Any]]? {
		return try? discoverStaged(url: url, deadline: deadline, maximumSelections: maximumSelections,
			certificates: certificates, metadataProvider: metadataProvider).get()
	}

	/// Discovery that names the failing step. The last PAC failure wins over the
	/// generic discovery stage, because it says whether the script was reached.
	static func discoverStaged(url: URL, deadline: TimeInterval, maximumSelections: Int,
		certificates: [SecCertificate] = [],
		metadataProvider: () -> ManagedWPADMetadata = { ManagedProxyLookup.discoveryMetadata() }) -> Result<[[String: Any]], ManagedLookupFailure> {
		guard !ManagedPACSource.hasDebt, ProcessInfo.processInfo.systemUptime < deadline else {
			return .failure(ManagedLookupFailure(stage: .proxyBudget))
		}
		let metadata = metadataProvider()
		guard let endpoints = discoveryURLs(dhcpOption: metadata.dhcpOption, searchDomains: metadata.searchDomains),
			!endpoints.isEmpty, endpoints.count <= maximumSelections else {
			return .failure(ManagedLookupFailure(stage: .wpadDiscovery))
		}
		var last = ManagedLookupFailure(stage: .wpadDiscovery)
		for endpoint in endpoints {
			guard !ManagedPACSource.hasDebt, ProcessInfo.processInfo.systemUptime < deadline else {
				return .failure(ManagedLookupFailure(stage: .proxyBudget))
			}
			switch evaluateStaged(url: url, pacURL: endpoint, script: nil, deadline: deadline, certificates: certificates) {
			case .failure(let failure): last = failure
			case .success(let result):
				if !result.isEmpty, result.count <= maximumSelections { return .success(result) }
				last = ManagedLookupFailure(stage: .proxyRoutes)
			}
		}
		return .failure(last)
	}

	static func evaluate(url: URL, pacURL: URL?, script: String?, deadline: TimeInterval,
		certificates: [SecCertificate] = []) -> [[String: Any]]? {
		return try? evaluateStaged(url: url, pacURL: pacURL, script: script, deadline: deadline,
			certificates: certificates).get()
	}

	/// PAC acquisition and evaluation that names the failing step.
	static func evaluateStaged(url: URL, pacURL: URL?, script: String?, deadline: TimeInterval,
		certificates: [SecCertificate] = []) -> Result<[[String: Any]], ManagedLookupFailure> {
		guard !ManagedPACSource.hasDebt, ProcessInfo.processInfo.systemUptime < deadline else {
			return .failure(ManagedLookupFailure(stage: .proxyBudget))
		}
		let source: String
		if let pacURL, script == nil {
			guard let acquired = ManagedPACSource.load(pacURL, deadline: deadline, certificates: certificates) else {
				return .failure(ManagedLookupFailure(stage: .pacDownload))
			}
			source = acquired
		} else if pacURL == nil, let script { source = script }
		else { return .failure(ManagedLookupFailure(stage: .pacEvaluation)) }
		guard ProcessInfo.processInfo.systemUptime < deadline else {
			return .failure(ManagedLookupFailure(stage: .proxyBudget))
		}
		guard let bound = try? ManagedPACSource.bind(source, url: url),
			let evaluated = evaluateNative(url: url, pacURL: nil, script: bound, deadline: deadline) else {
			return .failure(ManagedLookupFailure(stage: .pacEvaluation))
		}
		return .success(evaluated)
	}

	/// Keep the raw public framework boundary observable independently of the
	/// production binding. This does not acquire a PAC through an owned session.
	static func evaluateNative(url: URL, pacURL: URL?, script: String?, deadline: TimeInterval) -> [[String: Any]]? {
		guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
		let result = ManagedPACResult()
		var context = CFStreamClientContext(version: 0,
			info: Unmanaged.passUnretained(result).toOpaque(), retain: nil, release: nil, copyDescription: nil)
		let source: CFRunLoopSource?
		if let pacURL {
			#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
			managedHTTPFixtureStage("pac_url")
			#endif
			source = CFNetworkExecuteProxyAutoConfigurationURL(pacURL as CFURL, url as CFURL,
				managedPACCallback, &context)
		} else if let script {
			#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
			managedHTTPFixtureStage("pac_script")
			#endif
			source = CFNetworkExecuteProxyAutoConfigurationScript(script as CFString, url as CFURL,
				managedPACCallback, &context)
		} else { return nil }
		guard let source else { return nil }
		#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
		managedHTTPFixtureStage("pac_source")
		#endif
		let loop = CFRunLoopGetCurrent()
		CFRunLoopAddSource(loop, source, CFRunLoopMode.defaultMode)
		defer {
			CFRunLoopRemoveSource(loop, source, CFRunLoopMode.defaultMode)
			CFRunLoopSourceInvalidate(source)
		}
		while !result.received {
			let remaining = deadline - ProcessInfo.processInfo.systemUptime
			guard remaining > 0 else { return nil }
			#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
			managedHTTPFixtureStage("pac_wait")
			#endif
			CFRunLoopRunInMode(CFRunLoopMode.defaultMode, remaining, true)
		}
		guard !result.failed, let proxies = result.proxies else { return nil }
		#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
		managedHTTPFixtureStage("pac_done")
		#endif
		let object: AnyObject = proxies
		return object as? [[String: Any]]
	}

	static func dictionary(route: [String: Any]) -> [AnyHashable: Any]? {
		guard let kind = route[kCFProxyTypeKey as String] as? String else { return nil }
		// The selected native route is final for this exact URL. Disable every
		// other system selector so NSURLSession cannot repeat PAC with an
		// authority-only HTTPS URL or inherit a foreign bypass list.
		var selected: [AnyHashable: Any] = [kCFNetworkProxiesHTTPEnable as String: 0,
			kCFNetworkProxiesHTTPSEnable as String: 0, kCFNetworkProxiesSOCKSEnable as String: 0,
			kCFNetworkProxiesProxyAutoConfigEnable as String: 0,
			kCFNetworkProxiesProxyAutoDiscoveryEnable as String: 0,
			kCFNetworkProxiesExceptionsList as String: [String](),
			kCFNetworkProxiesExcludeSimpleHostnames as String: 0]
		if kind == kCFProxyTypeNone as String { return selected }
		guard let host = route[kCFProxyHostNameKey as String] as? String, !host.isEmpty,
			!host.unicodeScalars.contains(where: { $0.value < 33 || $0.value == 127 }),
			let port = route[kCFProxyPortNumberKey as String] as? NSNumber,
			CFGetTypeID(port) != CFBooleanGetTypeID(), port.doubleValue == Double(port.intValue),
			(1...65535).contains(port.intValue) else { return nil }
		if kind == kCFProxyTypeHTTP as String || kind == kCFProxyTypeHTTPS as String {
			selected[kCFNetworkProxiesHTTPEnable as String] = 1
			selected[kCFNetworkProxiesHTTPProxy as String] = host
			selected[kCFNetworkProxiesHTTPPort as String] = port
			selected[kCFNetworkProxiesHTTPSEnable as String] = 1
			selected[kCFNetworkProxiesHTTPSProxy as String] = host
			selected[kCFNetworkProxiesHTTPSPort as String] = port
			return selected
		}
		if kind == kCFProxyTypeSOCKS as String {
			selected[kCFNetworkProxiesSOCKSEnable as String] = 1
			selected[kCFNetworkProxiesSOCKSProxy as String] = host
			selected[kCFNetworkProxiesSOCKSPort as String] = port
			return selected
		}
		return nil
	}
}

/// Native error codes only. URLs, certificate subjects and authentication
/// challenges are deliberately absent from the receiving protocol.
#if DEBUG || ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
/// Observations of an already-delivered error only. No message, URL, certificate
/// or arbitrary userInfo key is read; the original failure policy is unchanged.
func managedHTTPNativeErrorFacts(_ error: NSError) -> [String] {
	func integer(_ value: Any?) -> Int32? {
		guard let number = value as? NSNumber,
			CFGetTypeID(number) != CFBooleanGetTypeID(),
			["c", "C", "s", "S", "i", "I", "l", "L", "q", "Q"].contains(String(cString: number.objCType)),
			number.doubleValue >= Double(Int32.min), number.doubleValue <= Double(Int32.max)
		else { return nil }
		return Int32(exactly: number.int64Value)
	}
	var current = error
	var seen = Set<ObjectIdentifier>()
	var result: [String] = []
	let cfNetworkDomain: String = kCFErrorDomainCFNetwork as String
	while result.count < 4 && seen.insert(ObjectIdentifier(current)).inserted {
		let domain: String
		switch current.domain {
		case NSURLErrorDomain: domain = "url"
		case NSPOSIXErrorDomain: domain = "posix"
		case NSOSStatusErrorDomain: domain = "osstatus"
		case cfNetworkDomain: domain = "cfnetwork"
		default: domain = "unknown"
		}
		let code = domain == "unknown" ? nil : Int32(exactly: current.code)
		var streamDomain: Int32?
		var streamCode: Int32?
		if domain == "cfnetwork" || domain == "url" {
			if let admittedDomain = integer(current.userInfo["_kCFStreamErrorDomainKey"]),
				let admittedCode = integer(current.userInfo["_kCFStreamErrorCodeKey"]) {
				streamDomain = admittedDomain; streamCode = admittedCode
			}
		}
		result.append("# native_http_error_chain node=\(result.count) domain=\(domain) code=\(code.map(String.init) ?? "none") stream_domain=\(streamDomain.map(String.init) ?? "none") stream_code=\(streamCode.map(String.init) ?? "none")")
		guard let underlying = current.userInfo[NSUnderlyingErrorKey] as? NSError else { break }
		current = underlying
	}
	return result
}
#endif

/// macOS 15 reports a proxy whose TCP connect is refused as the bare CFNetwork
/// kCFErrorHTTPSProxyConnectionFailure (310), or kCFErrorHTTPProxyConnectionFailure
/// (306) for plain HTTP, with no NSURLErrorDomain wrapper and no POSIX cause.
/// Both fail before any proxy reply: a CONNECT that the proxy answers with an
/// error is the separate code 311
/// (kCFStreamErrorHTTPSProxyFailureUnexpectedResponseToCONNECTMethod).
func managedHTTPProxyConnectionFailed(_ error: NSError) -> Bool {
	return error.domain == kCFErrorDomainCFNetwork as String
		&& [CFNetworkErrors.cfErrorHTTPSProxyConnectionFailure, .cfErrorHTTPProxyConnectionFailure]
			.contains { error.code == Int($0.rawValue) }
}

func managedHTTPFailure(_ error: NSError) -> String {
	#if DEBUG || ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
	for fact in managedHTTPNativeErrorFacts(error) { _ = fputs(fact + "\n", stderr) }
	#endif
	if managedHTTPProxyConnectionFailed(error) { return "connect" }
	guard error.domain == NSURLErrorDomain else { return "unavailable" }
	let code = error.code
	switch code {
	case NSURLErrorTimedOut: return "deadline"
	case NSURLErrorCancelled: return "cancelled"
	case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost: return "offline"
	case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: return "offline"
	case NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasBadDate,
		NSURLErrorServerCertificateHasUnknownRoot, NSURLErrorServerCertificateNotYetValid,
		NSURLErrorSecureConnectionFailed, NSURLErrorClientCertificateRejected,
		NSURLErrorClientCertificateRequired:
		#if DEBUG
		_ = fputs("# native_http_certificate_code domain=NSURLErrorDomain code=\(code)\n", stderr)
		#endif
		return "certificate"
	case NSURLErrorUserAuthenticationRequired: return "unavailable"
	case NSURLErrorCannotConnectToHost: return "connect"
	default: return "unavailable"
	}
}

/// Projects only closed native status facts from the already completed request.
/// No trust evaluation, certificate text or private NSError payload is acquired.
func managedHTTPTLSDiagnostic(_ error: NSError, additionalAnchorCount: Int) -> [String: Any] {
	precondition(additionalAnchorCount >= 0)
	let cfNetworkDomain = kCFErrorDomainCFNetwork as String
	var native = error
	var seen = Set<ObjectIdentifier>()
	var causes: [[String: Any]] = []
	var termination = "complete"
	while true {
		guard seen.insert(ObjectIdentifier(native)).inserted else { termination = "cycle"; break }
		guard causes.count < 8 else { termination = "depth"; break }
		let domain: String
		switch native.domain {
		case NSURLErrorDomain: domain = "url"
		case NSOSStatusErrorDomain: domain = "security"
		case cfNetworkDomain: domain = "cfnetwork"
		case NSPOSIXErrorDomain: domain = "posix"
		default: domain = "other"
		}
		let code = domain == "other" ? nil : Int32(exactly: native.code)
		var kind = "unknown"
		if domain == "security", let code {
			switch code {
			case errSSLHostNameMismatch: kind = "hostname_mismatch"
			case errSSLCertExpired: kind = "certificate_expired"
			case errSSLCertNotYetValid: kind = "certificate_not_yet_valid"
			case errSSLUnknownRootCert: kind = "unknown_root"
			case errSSLXCertChainInvalid: kind = "certificate_chain_invalid"
			default: break
			}
		} else if domain == "url", let code {
			switch Int(code) {
			case NSURLErrorServerCertificateUntrusted: kind = "certificate_untrusted"
			case NSURLErrorServerCertificateHasBadDate: kind = "certificate_date_invalid"
			case NSURLErrorServerCertificateNotYetValid: kind = "certificate_not_yet_valid"
			case NSURLErrorServerCertificateHasUnknownRoot: kind = "unknown_root"
			default: break
			}
		}
		var cause: [String: Any] = ["domain": domain, "code": NSNull(), "kind": kind]
		if let code { cause["code"] = Int(code) }
		// These optional integers were delivered with the completed NSError.
		// No SecTrust getter may trigger a new evaluation for this observation.
		cause["stream_domain"] = NSNull()
		cause["stream_code"] = NSNull()
		if domain == "url" || domain == "cfnetwork" {
			for (field, key) in [("stream_domain", "_kCFStreamErrorDomainKey"), ("stream_code", "_kCFStreamErrorCodeKey")] {
				if let value = native.userInfo[key] as? NSNumber,
					CFGetTypeID(value) != CFBooleanGetTypeID(),
					let integer = Int32(exactly: value.doubleValue) { cause[field] = Int(integer) }
			}
		}
		causes.append(cause)
		guard let underlying = native.userInfo[NSUnderlyingErrorKey] else { break }
		guard let next = underlying as? NSError else { termination = "unavailable"; break }
		native = next
	}
	return ["version": 1, "trust_mode": additionalAnchorCount == 0 ? "native_default" : "added_anchors",
		"additional_anchor_count": additionalAnchorCount, "causes": causes, "chain_termination": termination]
}

private final class ManagedHTTPSession: NSObject, URLSessionDataDelegate, @unchecked Sendable {
	private let completion = DispatchSemaphore(value: 0)
	private var session: URLSession?
	private var receivedHeaders = false
	private var failure: String?
	private var proxyObserved = false
	private var nativeResponseObserved = false
	private var deliveredBytes = false
	private var refusedTCPConnect = false
	private var proxyAuthenticationObserved = false
	private let certificates: [SecCertificate]
	private let output: (Data) -> Bool
	private(set) var exitStatus: Int32 = 74
	var permitsProxyFailover: Bool {
		return failure == "connect" && proxyObserved && refusedTCPConnect
			&& !receivedHeaders && !nativeResponseObserved && !deliveredBytes
	}

	init(output: @escaping (Data) -> Bool, certificates: [SecCertificate]) {
		self.output = output
		self.certificates = certificates
	}

	private func write(tag: UInt8, bytes: Data) -> Bool {
		guard let frame = ManagedHTTPFrame.encode(tag: tag, bytes: bytes) else { return false }
		return output(frame)
	}

	private func json(tag: UInt8, object: [String: Any]) -> Bool {
		guard let data = try? JSONSerialization.data(withJSONObject: object) else { return false }
		return write(tag: tag, bytes: data)
	}

	func execute(_ request: ManagedHTTPRequest, proxy: [AnyHashable: Any]) -> Int32 {
		let configuration = URLSessionConfiguration.ephemeral
		configuration.httpCookieStorage = nil
		configuration.urlCache = nil
		configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
		configuration.timeoutIntervalForRequest = request.idleTimeout
		if let timeout = request.timeout { configuration.timeoutIntervalForResource = timeout }
		configuration.connectionProxyDictionary = proxy
		let queue = OperationQueue()
		queue.maxConcurrentOperationCount = 1
		let owned = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
		session = owned
		var native = URLRequest(url: request.url)
		native.httpMethod = request.method
		for (name, value) in request.headers { native.setValue(value, forHTTPHeaderField: name) }
		#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
		managedHTTPFixtureStage("session_resume")
		#endif
		owned.dataTask(with: native).resume()
		#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
		managedHTTPFixtureStage("session_wait")
		#endif
		completion.wait()
		#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
		managedHTTPFixtureStage("session_done")
		#endif
		session = nil
		return exitStatus
	}

	func publishTerminal() -> Int32 {
		let success = failure == nil && exitStatus == 0
		var terminal: [String: Any] = ["version": 1, "success": success, "reason": failure ?? "complete"]
		if !success, let failure, ManagedHTTPFailureStage.sessionTerminal.permits(reason: failure) {
			terminal["native_refusal_stage"] = ManagedHTTPFailureStage.sessionTerminal.rawValue
		}
		let sent = json(tag: 67, object: terminal)
		return success && sent ? 0 : 74
	}

	func urlSession(_ session: URLSession, task: URLSessionTask,
		willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
		completionHandler: @escaping (URLRequest?) -> Void) {
		// HTTPX receives the original redirect and handles credential stripping,
		// hop limits and the next complete request URL before native dispatch.
		completionHandler(nil)
	}

	func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
		didReceive response: URLResponse,
		completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
		guard !receivedHeaders, let response = response as? HTTPURLResponse,
			(100...599).contains(response.statusCode) else {
			failure = "protocol"; completionHandler(.cancel); return
		}
		// NSURLSession decodes content coding itself. Owned archive/model fetches
		// explicitly request identity; refuse a server violating that premise
		// rather than present already-decoded bytes as HTTPX raw encoded data.
		let encoding = response.value(forHTTPHeaderField: "Content-Encoding")?.lowercased()
		guard encoding == nil || encoding == "identity" else {
			failure = "content_encoding"; completionHandler(.cancel); return
		}
		let headers = response.allHeaderFields.map { [String(describing: $0.key), String(describing: $0.value)] }
		guard json(tag: 72, object: ["version": 1, "status": response.statusCode, "headers": headers]) else {
			failure = "protocol"; completionHandler(.cancel); return
		}
		receivedHeaders = true
		completionHandler(.allow)
	}

	func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
		guard receivedHeaders, failure == nil else { dataTask.cancel(); return }
		if !data.isEmpty { deliveredBytes = true }
		var offset = 0
		while offset < data.count {
			let count = min(ManagedHTTPFrame.maximumPayload - 1, data.count - offset)
			guard write(tag: 68, bytes: data.subdata(in: offset..<(offset + count))) else {
				failure = "protocol"; dataTask.cancel(); return
			}
			offset += count
		}
	}

	func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		if failure == nil, let error { failure = managedHTTPFailure(error as NSError) }
		#if DEBUG
		if failure == "certificate", let error = error as NSError?,
			let bytes = try? JSONSerialization.data(withJSONObject:
				managedHTTPTLSDiagnostic(error, additionalAnchorCount: certificates.count), options: [.sortedKeys]),
			let text = String(data: bytes, encoding: .utf8) {
			_ = fputs("# native_http_tls_failure \(text)\n", stderr)
		}
		#endif
		if let error = error as NSError?, error.domain == NSURLErrorDomain,
			error.code == NSURLErrorUserAuthenticationRequired, proxyAuthenticationObserved { failure = "proxy" }
		if let error {
			var native = error as NSError
			var seen = Set<ObjectIdentifier>()
			while seen.insert(ObjectIdentifier(native)).inserted {
				if native.domain == NSPOSIXErrorDomain && native.code == Int(ECONNREFUSED) {
					refusedTCPConnect = true; break
				}
				// The bare proxy connection failure names the proxy route itself, so
				// it does not depend on metrics for a connection that never opened.
				// The same code ends a CONNECT the proxy answered with 407: a proxy
				// that replied is never a refused route and never fails over.
				if managedHTTPProxyConnectionFailed(native) {
					if proxyAuthenticationObserved { failure = "proxy" }
					else { refusedTCPConnect = true; proxyObserved = true }
					break
				}
				guard let underlying = native.userInfo[NSUnderlyingErrorKey] as? NSError else { break }
				native = underlying
			}
		}
		if !receivedHeaders && failure == nil { failure = "protocol" }
		session.finishTasksAndInvalidate()
	}

	func urlSession(_ session: URLSession, didBecomeInvalidWithError error: Error?) {
		if failure == nil, let error { failure = managedHTTPFailure(error as NSError) }
		#if ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
		managedHTTPFixtureStage("session_invalid")
		#endif
		exitStatus = failure == nil ? 0 : 74
		completion.signal()
	}

	func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
		for transaction in metrics.transactionMetrics {
			if transaction.isProxyConnection { proxyObserved = true }
			if transaction.response != nil || transaction.countOfResponseBodyBytesReceived != 0 {
				nativeResponseObserved = true
			}
		}
	}

	func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
		completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
		answer(challenge, completionHandler: completionHandler)
	}

	func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
		completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
		answer(challenge, completionHandler: completionHandler)
	}

	private func answer(_ challenge: URLAuthenticationChallenge,
		completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
		if challenge.protectionSpace.isProxy() { proxyAuthenticationObserved = true }
		#if DEBUG || ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
		if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
			_ = fputs("# native_http_trust_challenge mode=\(certificates.isEmpty ? "system" : "extra")\n", stderr)
		}
		#endif
		if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust, !certificates.isEmpty {
			guard let trust = challenge.protectionSpace.serverTrust,
				ManagedCertificateAuthorities.evaluate(trust, adding: certificates) else {
				#if DEBUG || ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
				_ = fputs("# native_http_extra_trust result=refused\n", stderr)
				#endif
				failure = "certificate"; completionHandler(.cancelAuthenticationChallenge, nil); return
			}
			#if DEBUG || ERGOPTI_MANAGED_HTTP_FIXTURE_DIAGNOSTICS
			_ = fputs("# native_http_extra_trust result=accepted\n", stderr)
			#endif
			completionHandler(.useCredential, URLCredential(trust: trust)); return
		}
		completionHandler(.performDefaultHandling, nil)
	}
}

/// One headless request per physical process, before any application startup.
enum ManagedHTTPWorker {
	static let flag = "--managed-http-worker"

	static func handles(arguments: [String]) -> Bool { arguments.dropFirst().first == flag }

	private static func refuse(reason: String, status: Int32, stage: ManagedHTTPFailureStage, output: (Data) -> Bool) -> Int32 {
		guard stage.permits(reason: reason) else { return 74 }
		guard let json = try? JSONSerialization.data(withJSONObject: ["version": 1, "success": false, "reason": reason,
			"native_refusal_stage": stage.rawValue]),
			let frame = ManagedHTTPFrame.encode(tag: 67, bytes: json) else { return 74 }
		return output(frame) ? status : 74
	}

	private static func stdout(_ frame: Data) -> Bool {
		var offset = 0
		while offset < frame.count {
			let count = frame.withUnsafeBytes { bytes in
				Darwin.write(STDOUT_FILENO, bytes.baseAddress!.advanced(by: offset), frame.count - offset)
			}
			if count < 0 && errno == EINTR { continue }
			// Disconnection is cancellation. Physical process exit also retires
			// native sockets even if a delegate was blocked on pipe backpressure.
			guard count > 0 else { Darwin._exit(74) }
			offset += count
		}
		return true
	}

	static func run(arguments: [String]) -> Int32 {
		guard arguments.count == 4, let idle = Double(arguments[2]),
			idle.isFinite, idle > 0 else { return 64 }
		let budget: TimeInterval?
		if arguments[3] == "none" { budget = nil }
		else if let seconds = Double(arguments[3]), seconds.isFinite, seconds > 0 { budget = seconds }
		else { return 64 }
		_ = Darwin.signal(SIGPIPE, SIG_IGN)
		// This watchdog also bounds malformed stdin and a consumer which stops
		// reading. It never renews on progress or redirects.
		let watchdog = DispatchSource.makeTimerSource(queue: .global())
		let parent = getppid()
		let started = ProcessInfo.processInfo.systemUptime
		watchdog.schedule(deadline: .now(), repeating: .milliseconds(20))
		watchdog.setEventHandler {
			if getppid() != parent { Darwin._exit(74) }
			if let budget, ProcessInfo.processInfo.systemUptime - started >= budget { Darwin._exit(75) }
		}
		watchdog.resume()
		defer { watchdog.cancel() }
		var input = Data()
		var bytes = [UInt8](repeating: 0, count: 4096)
		while true {
			let count = Darwin.read(STDIN_FILENO, &bytes, bytes.count)
			if count < 0 && errno == EINTR { continue }
			guard count >= 0 else { return 74 }
			if count == 0 { break }
			guard count <= 65_536 - input.count else { return 64 }
			input.append(contentsOf: bytes.prefix(count))
		}
		guard let request = ManagedHTTPRequest.parse(input), request.idleTimeout <= idle,
			request.timeout == budget else { return 64 }
		let policyURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/static/ergopti_plus/_shared/core/network/data/proxy_policy.json")
		guard let bytes = try? Data(contentsOf: policyURL),
			let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
			let maximum = object["max_selections"] as? NSNumber,
			CFGetTypeID(maximum) != CFBooleanGetTypeID(), maximum.doubleValue == Double(maximum.intValue), maximum.intValue > 0
		else { return refuse(reason: "unavailable", status: 78, stage: .policyLoad, output: stdout) }
		return execute(request, maximumSelections: maximum.intValue, started: started, output: stdout)
	}

	/// Native framework executor shared by the signed CLI and wire acceptance.
	/// Tests supply literal CF settings and a private output pipe here, never an
	/// alternate NSURLSession implementation or a release command-line override.
	static func execute(_ request: ManagedHTTPRequest, maximumSelections: Int,
		started: TimeInterval = ProcessInfo.processInfo.systemUptime,
		settingsProvider: () -> CFDictionary? = { CFNetworkCopySystemProxySettings()?.takeRetainedValue() },
		discoveryMetadataProvider: () -> ManagedWPADMetadata = { ManagedProxyLookup.discoveryMetadata() },
		environment: [String: String] = ProcessInfo.processInfo.environment,
		directFallback: Bool = true,
		onDirectFallback: (ManagedHTTPFailureStage) -> Void = { _ in },
		output: @escaping (Data) -> Bool) -> Int32 {
		let certificates: [SecCertificate]
		do { certificates = try ManagedCertificateAuthorities.load(environment: environment) }
		catch { return refuse(reason: "certificate", status: 74, stage: .certificateLoad, output: output) }
		guard maximumSelections > 0 else { return refuse(reason: "unavailable", status: 78, stage: .selectionBound, output: output) }
		// Every internal deadline ends before the watchdog's, so a slow stage writes its own
		// `deadline` frame naming the stage instead of being killed with no frame at all.
		let internalTimeout = request.timeout.map(managedHTTPInternalBudget)
		let routes: [[String: Any]]
		if request.direct { routes = [[kCFProxyTypeKey as String: kCFProxyTypeNone as String]] }
		else {
			let lookupRemaining = internalTimeout.map { $0 - (ProcessInfo.processInfo.systemUptime - started) }
			if let lookupRemaining, lookupRemaining <= 0 { return refuse(reason: "deadline", status: 75, stage: .lookupDeadline, output: output) }
			switch ManagedProxyLookup.resolve(url: request.url,
				budget: min(lookupRemaining ?? request.idleTimeout, request.idleTimeout),
				maximumSelections: maximumSelections, settingsProvider: settingsProvider, certificates: certificates,
				discoveryMetadataProvider: discoveryMetadataProvider) {
			case .success(let selected):
				routes = selected
			case .failure(let failure):
				// Only the stages proxy_policy.json "pac_unavailable_fallback" lists go direct.
				guard directFallback,
					ManagedNetworkBootstrapPolicy.pacUnavailableFallbackStages.contains(failure.stage.rawValue)
				else { return refuse(reason: "unavailable", status: 78, stage: failure.stage, output: output) }
				// A PAC that cannot be fetched or evaluated names no route at all, which is
				// not a proxy decision: go direct like a terminal does. A PAC that selects
				// a proxy never reaches this branch, and the transfer stays https with a
				// pinned digest (issue #101). The reason is the closed stage code of the
				// step that gave up, never a URL; the Python receiver forwards it to the log.
				_ = fputs("# native_http_proxy_fallback route=direct reason=\(failure.stage.rawValue)\n", stderr)
				onDirectFallback(failure.stage)
				routes = [[kCFProxyTypeKey as String: kCFProxyTypeNone as String]]
			}
		}
		for (index, route) in routes.enumerated() {
			guard let proxy = ManagedProxyLookup.dictionary(route: route) else { return refuse(reason: "proxy", status: 78, stage: .proxyDictionary, output: output) }
			let remaining = internalTimeout.map { $0 - (ProcessInfo.processInfo.systemUptime - started) }
			if let remaining, remaining <= 0 { return refuse(reason: "deadline", status: 75, stage: .dispatchDeadline, output: output) }
			let scoped = ManagedHTTPRequest(url: request.url, method: request.method,
				headers: request.headers, timeout: remaining, idleTimeout: request.idleTimeout, direct: request.direct)
			let owned = ManagedHTTPSession(output: output, certificates: certificates)
			// The kind of the route this attempt dispatches on, a closed token and
			// never the relay: a lookup that answered DIRECT by itself carried no
			// fallback marker, so the field report could not tell it from a proxy (L42).
			_ = fputs("# native_http_route kind=\(managedHTTPRouteKind(route)) attempt=\(index + 1)/\(routes.count)\n", stderr)
			let status = owned.execute(scoped, proxy: proxy)
			if status == 0 || !owned.permitsProxyFailover || index == routes.count - 1 {
				return owned.publishTerminal()
			}
		}
		return refuse(reason: "unavailable", status: 78, stage: .routeEmpty, output: output)
	}
}

/// How long before the watchdog's `_exit(75)` the worker's own deadlines end:
/// the lookup budget, the session's resource timeout and the dispatch check
/// all used the whole budget, so the watchdog always won the race and the
/// caller read « exited 75 with no terminal frame » with no stage named (field
/// report 2026-12-18, every update check of v1.2.1-dev.2).
let managedHTTPWatchdogMargin: TimeInterval = 1

/// The budget the worker's own deadlines use, inside the watchdog's: the margin,
/// capped at a quarter of a short budget so a small one still dispatches.
/// - Parameter budget: The request's total budget, the watchdog's deadline.
/// - Returns: A positive budget strictly below `budget`.
func managedHTTPInternalBudget(_ budget: TimeInterval) -> TimeInterval {
	budget - min(managedHTTPWatchdogMargin, budget / 4)
}

/// The closed kind of a selected route: direct, http, https, socks or other.
func managedHTTPRouteKind(_ route: [String: Any]) -> String {
	guard let kind = route[kCFProxyTypeKey as String] as? String else { return "other" }
	let kinds: [(String, String)] = [
		(kCFProxyTypeNone as String, "direct"), (kCFProxyTypeHTTP as String, "http"),
		(kCFProxyTypeHTTPS as String, "https"), (kCFProxyTypeSOCKS as String, "socks"),
	]
	return kinds.first(where: { $0.0 == kind })?.1 ?? "other"
}

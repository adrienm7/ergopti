// tools/mutation/swift/shims/CFNetwork/CFNetwork.swift
//
// MODULE: CFNetwork
// DESCRIPTION:
// URLSession's types plus the proxy keys and values of CFProxySupport.h. Reading
// the system's proxies and evaluating a PAC stop the process through needsMac().

@_exported import CoreFoundationShim
@_exported import FoundationNetworking
import NeedsMac
import Security

public let kCFErrorDomainCFNetwork: CFString = "kCFErrorDomainCFNetwork"
public struct CFNetworkErrors: RawRepresentable, Equatable, Sendable {
	public var rawValue: Int32
	public init(rawValue: Int32) { self.rawValue = rawValue }
	public static let cfErrorHTTPConnectionLost = CFNetworkErrors(rawValue: 302)
	public static let cfErrorHTTPBadProxyCredentials = CFNetworkErrors(rawValue: 307)
	public static let cfStreamErrorHTTPSProxyFailureUnexpectedResponseToCONNECTMethod = CFNetworkErrors(rawValue: 311)
	public static let cfErrorHTTPProxyConnectionFailure = CFNetworkErrors(rawValue: 306)
	public static let cfErrorHTTPSProxyConnectionFailure = CFNetworkErrors(rawValue: 310)
}

public let kCFProxyTypeKey: CFString = "kCFProxyTypeKey"
public let kCFProxyHostNameKey: CFString = "kCFProxyHostNameKey"
public let kCFProxyPortNumberKey: CFString = "kCFProxyPortNumberKey"
public let kCFProxyAutoConfigurationURLKey: CFString = "kCFProxyAutoConfigurationURLKey"
public let kCFProxyAutoConfigurationJavaScriptKey: CFString = "kCFProxyAutoConfigurationJavaScriptKey"
public let kCFProxyTypeFTP: CFString = "kCFProxyTypeFTP"
public let kCFProxyTypeNone: CFString = "kCFProxyTypeNone"
public let kCFProxyTypeHTTP: CFString = "kCFProxyTypeHTTP"
public let kCFProxyTypeHTTPS: CFString = "kCFProxyTypeHTTPS"
public let kCFProxyTypeSOCKS: CFString = "kCFProxyTypeSOCKS"
public let kCFProxyTypeAutoConfigurationURL: CFString = "kCFProxyTypeAutoConfigurationURL"
public let kCFProxyTypeAutoConfigurationJavaScript: CFString = "kCFProxyTypeAutoConfigurationJavaScript"
public let kCFNetworkProxiesHTTPEnable: CFString = "HTTPEnable"
public let kCFNetworkProxiesHTTPPort: CFString = "HTTPPort"
public let kCFNetworkProxiesHTTPProxy: CFString = "HTTPProxy"
public let kCFNetworkProxiesHTTPSEnable: CFString = "HTTPSEnable"
public let kCFNetworkProxiesHTTPSPort: CFString = "HTTPSPort"
public let kCFNetworkProxiesHTTPSProxy: CFString = "HTTPSProxy"
public let kCFNetworkProxiesSOCKSEnable: CFString = "SOCKSEnable"
public let kCFNetworkProxiesSOCKSPort: CFString = "SOCKSPort"
public let kCFNetworkProxiesSOCKSProxy: CFString = "SOCKSProxy"
public let kCFNetworkProxiesProxyAutoConfigEnable: CFString = "ProxyAutoConfigEnable"
public let kCFNetworkProxiesProxyAutoConfigURLString: CFString = "ProxyAutoConfigURLString"
public let kCFNetworkProxiesProxyAutoConfigJavaScript: CFString = "ProxyAutoConfigJavaScript"
public let kCFNetworkProxiesProxyAutoDiscoveryEnable: CFString = "ProxyAutoDiscoveryEnable"
public let kCFNetworkProxiesExceptionsList: CFString = "ExceptionsList"
public let kCFNetworkProxiesExcludeSimpleHostnames: CFString = "ExcludeSimpleHostnames"

public func CFNetworkCopySystemProxySettings() -> Unmanaged<CFDictionary>? { needsMac() }
public func CFNetworkCopyProxiesForURL(_ url: CFURL, _ settings: CFDictionary) -> Unmanaged<CFArray> { needsMac() }

public struct CFStreamClientContext {
	public init(version: Int, info: UnsafeMutableRawPointer?, retain: UnsafeRawPointer?, release: UnsafeRawPointer?,
		copyDescription: UnsafeRawPointer?) {}
}
public typealias CFProxyAutoConfigurationResultCallback = (UnsafeMutableRawPointer, CFArray, CFError?) -> Void
public func CFNetworkExecuteProxyAutoConfigurationURL(_ pac: CFURL, _ target: CFURL,
	_ callback: CFProxyAutoConfigurationResultCallback, _ context: UnsafeMutablePointer<CFStreamClientContext>) -> CFRunLoopSource { needsMac() }
public func CFNetworkExecuteProxyAutoConfigurationScript(_ script: CFString, _ target: CFURL,
	_ callback: CFProxyAutoConfigurationResultCallback, _ context: UnsafeMutablePointer<CFStreamClientContext>) -> CFRunLoopSource { needsMac() }

/// NSURLProtectionSpace.h; the open-source port marks its own copy unavailable.
public let NSURLAuthenticationMethodServerTrust = "NSURLAuthenticationMethodServerTrust"
public extension URLProtectionSpace { var serverTrust: SecTrust? { needsMac() } }
public extension URLCredential { convenience init(trust: SecTrust) { needsMac("URLCredential.init(trust:)") } }

// tools/mutation/swift/shims/Security/Security.swift
//
// MODULE: Security
// DESCRIPTION:
// Names and constants of Security.framework. Code signing, trust and the keychain
// exist only on macOS: each call stops the process through needsMac(). The random
// source is the kernel's on both systems.

@_exported import CoreFoundationShim
import Glibc
import NeedsMac

public final class SecCode {}
public class SecStaticCode {}
public final class SecCertificate {}
public final class SecRequirement {}
public final class SecTrust {}
public final class SecPolicy {}
public final class SecRandomRef {}

public struct SecCSFlags: OptionSet, Sendable {
	public let rawValue: UInt32
	public init(rawValue: UInt32) { self.rawValue = rawValue }
	public static let noNetworkAccess = SecCSFlags(rawValue: 1 << 29)
}

// SecBase.h, CSCommon.h
public let errSecSuccess: OSStatus = 0
public let errSecDuplicateItem: OSStatus = -25299
public let errSecItemNotFound: OSStatus = -25300
public let errSecAllocate: OSStatus = -108
public let errSecAuthFailed: OSStatus = -25293
public let errSecInteractionNotAllowed: OSStatus = -25308
public let errSecDecode: OSStatus = -26275
public let errSecCSUnsigned: OSStatus = -67062
public let errSecCSReqFailed: OSStatus = -67050
public let errSecCSSignatureFailed: OSStatus = -67061
public let errSecCSStaticCodeNotFound: OSStatus = -67068
// SecureTransport.h
public let errSSLXCertChainInvalid: OSStatus = -9807
public let errSSLUnknownRootCert: OSStatus = -9812
public let errSSLCertExpired: OSStatus = -9814
public let errSSLCertNotYetValid: OSStatus = -9815
public let errSSLHostNameMismatch: OSStatus = -9843
public let kSecCSCheckAllArchitectures: UInt32 = 1 << 0
public let kSecCSCheckNestedCode: UInt32 = 1 << 3
public let kSecCSStrictValidate: UInt32 = 1 << 4
public let kSecCSSigningInformation: UInt32 = 1 << 1
public let kSecRandomDefault: SecRandomRef? = nil

public let kSecClass: CFString = "class"
public let kSecClassGenericPassword: CFString = "genp"
public let kSecAttrService: CFString = "svce"
public let kSecAttrAccount: CFString = "acct"
public let kSecValueData: CFString = "v_Data"
public let kSecReturnData: CFString = "r_Data"
public let kSecMatchLimit: CFString = "m_Limit"
public let kSecMatchLimitOne: CFString = "m_LimitOne"
public let kSecCodeInfoIdentifier: CFString = "identifier"
public let kSecCodeInfoTeamIdentifier: CFString = "teamid"
public let kSecCodeInfoCMS: CFString = "cms"
public let kSecCodeInfoCertificates: CFString = "certificates"
public let kSecCodeInfoFlags: CFString = "flags"
public let kSecCodeInfoUnique: CFString = "unique"
public let kSecCodeInfoCdHashes: CFString = "cdhashes"
public let kSecCodeInfoMainExecutable: CFString = "main-executable"
public let kSecCodeAttributeArchitecture: CFString = "architecture"
public let kSecGuestAttributePid: CFString = "pid"

public func SecRandomCopyBytes(_ source: SecRandomRef?, _ count: Int, _ bytes: UnsafeMutableRawPointer) -> Int32 {
	getentropy(bytes, count)
}

public func SecCodeCopySelf(_ flags: SecCSFlags, _ code: UnsafeMutablePointer<SecCode?>) -> OSStatus { needsMac() }
public func SecCodeCopyStaticCode(_ code: SecCode, _ flags: SecCSFlags, _ result: UnsafeMutablePointer<SecStaticCode?>) -> OSStatus { needsMac() }
public func SecCodeCopyPath(_ code: SecStaticCode, _ flags: SecCSFlags, _ path: UnsafeMutablePointer<CFURL?>) -> OSStatus { needsMac() }
public func SecCodeCopySigningInformation(_ code: SecStaticCode, _ flags: SecCSFlags, _ information: UnsafeMutablePointer<CFDictionary?>) -> OSStatus { needsMac() }
public func SecCodeCheckValidity(_ code: SecCode, _ flags: SecCSFlags, _ requirement: SecRequirement?) -> OSStatus { needsMac() }
public func SecCodeCopyGuestWithAttributes(_ host: SecCode?, _ attributes: CFDictionary?, _ flags: SecCSFlags, _ guest: UnsafeMutablePointer<SecCode?>) -> OSStatus { needsMac() }
public func SecStaticCodeCreateWithPath(_ path: CFURL, _ flags: SecCSFlags, _ code: UnsafeMutablePointer<SecStaticCode?>) -> OSStatus { needsMac() }
public func SecStaticCodeCreateWithPathAndAttributes(_ path: CFURL, _ flags: SecCSFlags, _ attributes: CFDictionary, _ code: UnsafeMutablePointer<SecStaticCode?>) -> OSStatus { needsMac() }
public func SecStaticCodeCheckValidity(_ code: SecStaticCode, _ flags: SecCSFlags, _ requirement: SecRequirement?) -> OSStatus { needsMac() }
public func SecRequirementCreateWithString(_ text: CFString, _ flags: SecCSFlags, _ requirement: UnsafeMutablePointer<SecRequirement?>) -> OSStatus { needsMac() }
public func SecCertificateCreateWithData(_ allocator: CFAllocator?, _ data: CFData) -> SecCertificate? { needsMac() }
public func SecCertificateCopyData(_ certificate: SecCertificate) -> CFData { needsMac() }
public func SecPolicyCreateSSL(_ server: Bool, _ host: CFString?) -> SecPolicy { needsMac() }
public func SecTrustCreateWithCertificates(_ certificates: AnyObject, _ policies: AnyObject?, _ trust: UnsafeMutablePointer<SecTrust?>) -> OSStatus { needsMac() }
public func SecTrustSetAnchorCertificates(_ trust: SecTrust, _ certificates: CFArray) -> OSStatus { needsMac() }
public func SecTrustSetAnchorCertificatesOnly(_ trust: SecTrust, _ only: Bool) -> OSStatus { needsMac() }
public func SecTrustEvaluateWithError(_ trust: SecTrust, _ error: UnsafeMutablePointer<CFError?>?) -> Bool { needsMac() }
public func SecItemAdd(_ attributes: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus { needsMac() }
public func SecItemUpdate(_ query: CFDictionary, _ attributes: CFDictionary) -> OSStatus { needsMac() }
public func SecItemCopyMatching(_ query: CFDictionary, _ result: UnsafeMutablePointer<CFTypeRef?>?) -> OSStatus { needsMac() }
public func SecItemDelete(_ query: CFDictionary) -> OSStatus { needsMac() }

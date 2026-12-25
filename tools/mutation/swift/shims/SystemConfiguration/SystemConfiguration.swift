// tools/mutation/swift/shims/SystemConfiguration/SystemConfiguration.swift
//
// MODULE: SystemConfiguration
// DESCRIPTION:
// The dynamic store: keys of SCSchemaDefinitions.h, and calls that stop the process.

@_exported import CoreFoundationShim
import NeedsMac

public let kSCPropNetDNSDomainName: CFString = "DomainName"
public let kSCPropNetDNSSearchDomains: CFString = "SearchDomains"
public final class SCDynamicStore {}
public func SCDynamicStoreCopyValue(_ store: SCDynamicStore?, _ key: CFString) -> AnyObject? { needsMac() }
public func SCDynamicStoreCopyConsoleUser(_ store: SCDynamicStore?, _ uid: UnsafeMutablePointer<UInt32>?, _ gid: UnsafeMutablePointer<UInt32>?) -> CFString? { needsMac() }
public func SCDynamicStoreCopyDHCPInfo(_ store: SCDynamicStore?, _ service: CFString?) -> CFDictionary? { needsMac() }
public func DHCPInfoGetOptionData(_ info: CFDictionary, _ code: UInt8) -> CFData? { needsMac() }

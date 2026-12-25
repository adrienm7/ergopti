// tools/mutation/swift/shims/Security/RunningCode.swift
//
// MODULE: Security
// DESCRIPTION:
// Which program a process runs: its file and a digest of twenty bytes of that file,
// read from the kernel's own link. That is what the launcher compares between itself
// and a child it holds. Who signed it is not known here: a requirement, a certificate
// or the signature of a file on the disk needs a Mac.

import CDarwinShim
import CryptoKit
import Foundation
import Glibc
import NeedsMac

public final class SecCode {
	let process: pid_t
	init(process: pid_t) { self.process = process }
	/// The program's file, or nil once the process or that file is gone.
	var program: URL? {
		guard let path = try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/\(process)/exe"),
			access(path, F_OK) == 0 else { return nil }
		return URL(fileURLWithPath: path)
	}
}
public class SecStaticCode {
	let program: URL
	init(program: URL) { self.program = program }
}

public func SecCodeCopySelf(_ flags: SecCSFlags, _ code: UnsafeMutablePointer<SecCode?>) -> OSStatus {
	code.pointee = SecCode(process: getpid())
	return errSecSuccess
}

public func SecCodeCopyGuestWithAttributes(_ host: SecCode?, _ attributes: CFDictionary?, _ flags: SecCSFlags,
	_ guest: UnsafeMutablePointer<SecCode?>) -> OSStatus {
	guard host == nil, let number = attributes?[kSecGuestAttributePid] as? NSNumber else { needsMac() }
	let code = SecCode(process: number.int32Value)
	guard code.program != nil else { return errSecCSStaticCodeNotFound }
	guest.pointee = code
	return errSecSuccess
}

public func SecCodeCheckValidity(_ code: SecCode, _ flags: SecCSFlags, _ requirement: SecRequirement?) -> OSStatus {
	guard requirement == nil else { needsMac() }
	return code.program == nil ? errSecCSStaticCodeNotFound : errSecSuccess
}

public func SecCodeCopyStaticCode(_ code: SecCode, _ flags: SecCSFlags, _ result: UnsafeMutablePointer<SecStaticCode?>) -> OSStatus {
	guard let program = code.program else { return errSecCSStaticCodeNotFound }
	result.pointee = SecStaticCode(program: program)
	return errSecSuccess
}

public func SecCodeCopySigningInformation(_ code: SecStaticCode, _ flags: SecCSFlags,
	_ information: UnsafeMutablePointer<CFDictionary?>) -> OSStatus {
	// The certificates and the signed names are asked for with this flag.
	guard flags.rawValue & kSecCSSigningInformation == 0 else { needsMac() }
	guard let bytes = try? Data(contentsOf: code.program) else { return errSecCSStaticCodeNotFound }
	information.pointee = [kSecCodeInfoUnique: Data(Insecure.SHA1.hash(data: bytes)), kSecCodeInfoMainExecutable: code.program] as CFDictionary
	return errSecSuccess
}

public func SecStaticCodeCreateWithPath(_ path: CFURL, _ flags: SecCSFlags, _ code: UnsafeMutablePointer<SecStaticCode?>) -> OSStatus {
	let program = path as URL
	var attributes = stat()
	guard stat(program.path, &attributes) == 0 else { return errSecCSStaticCodeNotFound }
	guard attributes.st_mode & S_IFMT == S_IFREG else { needsMac() }
	code.pointee = SecStaticCode(program: program)
	return errSecSuccess
}

public func SecStaticCodeCheckValidity(_ code: SecStaticCode, _ flags: SecCSFlags, _ requirement: SecRequirement?) -> OSStatus {
	guard requirement == nil else { needsMac() }
	var seal = [UInt8](repeating: 0, count: 64)
	guard ergopti_shim_attribute(code.program.path, "user.ergopti.adhoc", &seal, seal.count) == seal.count else { return errSecCSUnsigned }
	guard let bytes = try? Data(contentsOf: code.program) else { return errSecCSStaticCodeNotFound }
	let current = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
	return Array(current.utf8) == seal ? errSecSuccess : errSecCSSignatureFailed
}

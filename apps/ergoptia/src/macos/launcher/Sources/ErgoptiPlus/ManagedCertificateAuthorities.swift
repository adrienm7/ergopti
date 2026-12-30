// Sources/ErgoptiPlus/ManagedCertificateAuthorities.swift
// Request-owned extra anchors preserve native account/system trust.

import Darwin
import Foundation
import Security

enum ManagedCertificateAuthorities {
	enum Refusal: Error { case certificate }

	/// Removes an inherited SSL_CERT_FILE and SSL_CERT_DIR from this process
	/// before a release download role reads its environment, so its trust is the
	/// system and keychain only. Ergopti never sets either; the field run of
	/// 2026-10-27 19:47 inherited one this loader refused, and every download
	/// stopped. The shell that starts a download child names the drop at INFO.
	/// The wire-test fixture has its own entry point and keeps its CA channel.
	/// - Returns: false when a name could not be removed; the role must stop.
	static func dropInheritedTrustVariables() -> Bool {
		let removed = ManagedNetworkBootstrapPolicy.trustEnvironment.map { Darwin.unsetenv($0) == 0 }
		return !removed.contains(false)
	}

	/// The extra authorities an environment names, as the system reads them.
	static func load(environment: [String: String]) throws -> [SecCertificate] {
		try load(environment: environment) { SecCertificateCreateWithData(nil, $0 as CFData) }
	}

	/// Certificate data is bounded independently of the network request. These
	/// paths arrive only from the admitted immutable private bootstrap snapshot.
	/// - Parameters:
	///   - environment: The variables that name one file and folders of files.
	///   - decode: Reads one DER certificate, nil when it is not one.
	/// - Returns: Every certificate, none when no variable names any.
	static func load<Certificate>(environment: [String: String], decode: (Data) -> Certificate?) throws -> [Certificate] {
		let names = ManagedNetworkBootstrapPolicy.trustEnvironment
		var bytesRead = 0
		var filesRead = 0
		var certificates: [Certificate] = []
		func read(_ path: String) throws {
			guard !path.utf8.contains(0), filesRead < ManagedNetworkBootstrapPolicy.maximumCertificateFiles else { throw Refusal.certificate }
			filesRead += 1
			// Stock Go certificate directories permit hashed symlink entries. The
			// resolved regular FD owns only certificate data, never executable or
			// source authority, and is held through the bounded read and close.
			let descriptor = Darwin.open(path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
			guard descriptor >= 0 else { throw Refusal.certificate }
			defer { Darwin.close(descriptor) }
			var identity = stat()
			let available = ManagedNetworkBootstrapPolicy.maximumCertificateBytes - bytesRead
			guard fstat(descriptor, &identity) == 0, (identity.st_mode & S_IFMT) == S_IFREG,
				identity.st_size <= available,
				let data = try FileHandle(fileDescriptor: descriptor).read(upToCount: Int(identity.st_size)),
				data.count == identity.st_size,
				let text = String(data: data, encoding: .utf8) else { throw Refusal.certificate }
			bytesRead += data.count
			certificates += try decodePEM(text, decode: decode)
		}
		if let file = environment[names[0]], !file.isEmpty { try read(file) }
		if let value = environment[names[1]], !value.isEmpty {
			for path in value.components(separatedBy: ":") {
				guard !path.isEmpty, !path.utf8.contains(0) else { throw Refusal.certificate }
				let entries = try FileManager.default.contentsOfDirectory(atPath: path).sorted()
				guard entries.count <= ManagedNetworkBootstrapPolicy.maximumCertificateFiles - filesRead else { throw Refusal.certificate }
				for entry in entries {
					let file = (path as NSString).appendingPathComponent(entry)
					var directory = ObjCBool(false)
					if FileManager.default.fileExists(atPath: file, isDirectory: &directory), directory.boolValue { continue }
					try read(file)
				}
			}
			// A named folder that holds no certificate is a mistake, not a wish for none.
			guard !certificates.isEmpty else { throw Refusal.certificate }
		}
		return certificates
	}

	/// The certificates of a PEM text that holds nothing else, at least one.
	static func decodePEM<Certificate>(_ text: String, decode: (Data) -> Certificate?) throws -> [Certificate] {
		let opening = "-----BEGIN CERTIFICATE-----"
		let closing = "-----END CERTIFICATE-----"
		var remaining = text.trimmingCharacters(in: .whitespacesAndNewlines)
		var result: [Certificate] = []
		repeat {
			guard remaining.hasPrefix(opening), let end = remaining.range(of: closing) else { throw Refusal.certificate }
			let encoded = remaining[remaining.index(remaining.startIndex, offsetBy: opening.count)..<end.lowerBound]
			let compact = encoded.components(separatedBy: .whitespacesAndNewlines).joined()
			guard let bytes = Data(base64Encoded: compact), let certificate = decode(bytes) else { throw Refusal.certificate }
			result.append(certificate)
			remaining = String(remaining[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
		} while !remaining.isEmpty
		return result
	}

	/// Keep the server's existing hostname policies and account anchors. Adding
	/// an enterprise CA never turns a failed trust evaluation into success.
	static func evaluate(_ trust: SecTrust, adding certificates: [SecCertificate]) -> Bool {
		guard !certificates.isEmpty,
			SecTrustSetAnchorCertificates(trust, certificates as CFArray) == errSecSuccess,
			SecTrustSetAnchorCertificatesOnly(trust, false) == errSecSuccess else { return false }
		return SecTrustEvaluateWithError(trust, nil)
	}
}

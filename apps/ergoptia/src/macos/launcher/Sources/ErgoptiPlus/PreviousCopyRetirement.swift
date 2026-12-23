// Sources/ErgoptiPlus/PreviousCopyRetirement.swift

// ==============================================================================
// MODULE: Previous Copy Retirement
// DESCRIPTION:
// Moves the `<app>.previous` copy an earlier release swap left beside the app to
// the Trash, once the embedded runtime of a later start has run for a while.
//
// FEATURES & RATIONALE:
// 1. Why a copy stays: the Versions window of a published build swaps the app
//    with a script that keeps the replaced one until the new boot reports ready.
//    A script that looked for the report at a path the new build no longer had
//    kept it for good, and a later swap refuses to start while it is there.
// 2. The Trash, never a deletion: the user can still put the older app back.
// 3. Only ours: a real folder with one of this app's bundle identifiers, an
//    older build, a valid signature by the certificate that signs the running
//    app. Anything else is left alone and the log names what differed. An app
//    without a certificate (a local or CI build) can vouch for nothing, so it
//    retires nothing.
// 4. Never under a running swap: the swap that opened this start may still put
//    the previous app back, so that start leaves it to the swap.
// ==============================================================================

import Darwin
import Foundation
import Security

/// The start-up move of an older `.previous` copy to the Trash.
enum PreviousCopyRetirement {
	/// The suffix the release swap gives the app it replaced (release_installer.lua).
	static let suffix = ".previous"
	/// The variable the release swap sets for the start it watches (boot_ready_token.lua).
	static let swapEnvironment = "ERGOPTI_UPDATER_BOOT_READY"

	/// What happens to one copy found beside the app.
	enum Verdict: Equatable {
		/// An older copy of this app: it goes to the Trash.
		case retire
		/// Not proven to be one; the reason is logged.
		case leave(String)
	}

	/// The copies a swap can have left beside the running app, under its current and its former name.
	/// - Parameter bundlePath: Absolute path of the running .app.
	/// - Returns: The paths, or none for a translocated app, whose folder is not the user's.
	static func candidates(bundlePath: String) -> [String] {
		if bundlePath.contains("/AppTranslocation/") { return [] }
		let folder = URL(fileURLWithPath: bundlePath).deletingLastPathComponent()
		return [Identifiers.App.bundle, Identifiers.MacosFormer.bundle].map {
			folder.appendingPathComponent($0 + suffix).path
		}
	}

	/// Judges one copy.
	/// - Parameters:
	///   - realFolder: Whether the path itself is a folder, not a link to one.
	///   - record: The copy's identifier and build number.
	///   - bundleVersion: The running bundle's CFBundleVersion.
	///   - signedByThisPublisher: Checks the copy's signature; asked last, since it reads the whole bundle.
	/// - Returns: The verdict.
	static func verdict(realFolder: Bool, record: FormerIdentityMigration.BundleRecord, bundleVersion: String?,
		signedByThisPublisher: () -> Bool) -> Verdict {
		guard realFolder else { return .leave("it is not a folder") }
		let ours: Set<String> = [kErgoptiBundleId, Identifiers.MacosFormer.launcherBundleId]
		guard let identifier = record.identifier, ours.contains(identifier) else {
			return .leave("it is not a copy of this app")
		}
		guard let theirs = record.version, let mine = bundleVersion,
			theirs.compare(mine, options: .numeric) == .orderedAscending else {
			return .leave("its build is not older than this one")
		}
		guard signedByThisPublisher() else { return .leave("its signature is not this app's") }
		return .retire
	}

	/// Whether a path is a folder itself: a symbolic link is refused.
	/// - Parameter path: Absolute path.
	static func isRealFolder(_ path: String) -> Bool {
		var attributes = stat()
		return lstat(path, &attributes) == 0 && attributes.st_mode & S_IFMT == S_IFDIR
	}

	/// The certificate that signs the running launcher, or nil when it carries none.
	static func currentLeaf() -> Data? {
		var principal: SecCode?
		guard SecCodeCopySelf([], &principal) == errSecSuccess, let principal else { return nil }
		return OwnedRuntimePublisherSignature.currentLeaf(principal, role: .launcher)
	}

	/// Whether a bundle's whole signature is valid and made with one certificate.
	/// - Parameters:
	///   - path: The bundle.
	///   - leaf: The certificate, in DER form.
	static func isSigned(_ path: String, by leaf: Data) -> Bool {
		var code: SecStaticCode?
		guard SecStaticCodeCreateWithPath(URL(fileURLWithPath: path) as CFURL, [], &code) == errSecSuccess, let code,
			SecStaticCodeCheckValidity(code, OwnedRuntimePublisherSignature.strict, nil) == errSecSuccess else {
			return false
		}
		var information: CFDictionary?
		guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information)
			== errSecSuccess, let fields = information as? [String: Any],
			let certificates = fields[kSecCodeInfoCertificates as String] as? [SecCertificate],
			let first = certificates.first else { return false }
		return SecCertificateCopyData(first) as Data == leaf
	}

	/// Moves every older copy of this app a swap left behind to the Trash. Reads whole bundles: call it off
	/// the main thread.
	/// - Parameters:
	///   - bundlePath: Absolute path of the running .app.
	///   - bundleVersion: The running bundle's CFBundleVersion.
	///   - environment: The launcher's environment.
	///   - leaf: The running app's certificate (injectable for tests).
	///   - signed: Signature check of one copy (injectable for tests).
	///   - trash: Moves one path to the Trash, nil on success, else the failure text (injectable for tests).
	///   - log: The launcher log sink.
	/// - Returns: The paths moved.
	@discardableResult
	static func retireOlderCopies(bundlePath: String, bundleVersion: String?,
		environment: [String: String] = ProcessInfo.processInfo.environment,
		leaf: () -> Data? = currentLeaf, signed: (String, Data) -> Bool = isSigned(_:by:),
		trash: (String) -> String? = FormerIdentityMigration.trashBundle,
		log: (String) -> Void = { LauncherLog.write($0) }) -> [String] {
		let found = candidates(bundlePath: bundlePath).compactMap { path in
			FormerIdentityMigration.bundleRecord(at: path).map { (path, $0) }
		}
		guard !found.isEmpty else { return [] }
		if environment[swapEnvironment] != nil {
			log("previous copy retirement skipped: the swap that opened this start still owns the previous app")
			return []
		}
		var moved: [String] = []
		for (path, record) in found {
			let decision = verdict(realFolder: isRealFolder(path), record: record, bundleVersion: bundleVersion) {
				guard let mine = leaf() else { return false }
				return signed(path, mine)
			}
			switch decision {
			case let .leave(reason):
				log("previous copy retirement left \(path) alone: \(reason)")
			case .retire:
				if let failure = trash(path) {
					log("ERROR: previous copy retirement could not move \(path) to the Trash: \(failure)")
				} else {
					log("previous copy retirement moved \(path) to the Trash")
					moved.append(path)
				}
			}
		}
		return moved
	}
}

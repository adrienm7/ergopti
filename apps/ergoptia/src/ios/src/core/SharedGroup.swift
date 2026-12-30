// apps/ergoptia/src/ios/src/core/SharedGroup.swift

import Foundation

/// Which App Group holds the folder the app and its keyboard share. A tool that signs the app for a free account gives the
/// group another name, with the identifier of the team: AltStore tells it in the Info.plist, SideStore nowhere, but any of
/// them leaves in each bundle the profile Apple gave it, which names the groups it may open.
public enum SharedGroup {
	/// Where AltStore writes the groups of the profile.
	public static let toldKey = "ALTAppGroups"

	private static let entitlement = "com.apple.security.application-groups"
	private static let prefix = "group."

	private struct NoGroups: Error, CustomStringConvertible {
		let description = "the profile of the signature cannot be read"
	}

	/// The groups to try, in an order the app and the keyboard find alike.
	/// A group without our name in it belongs to other applications, which would read what we write there: it is left out.
	/// - Parameters:
	///   - declared: The one the app was built with, right when nobody renamed it.
	///   - others: Those the signature names.
	public static func names(declared: String, others: [String]) -> [String] {
		let own = declared.hasPrefix(prefix) ? String(declared.dropFirst(prefix.count)) : declared
		let renamed = Set(others).subtracting([declared]).filter { $0.range(of: own, options: .caseInsensitive) != nil }
		return [declared] + renamed.sorted { ($0.count, $0) < ($1.count, $1) }
	}

	/// The groups a provisioning profile allows: a property list, as text within its signature.
	public static func groups(profile: Data) throws -> [String] {
		guard let start = profile.range(of: Data("<?xml".utf8)),
			let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
			let list = try PropertyListSerialization.propertyList(from: profile[start.lowerBound..<end.upperBound], format: nil) as? [String: Any],
			let entitlements = list["Entitlements"] as? [String: Any]
		else { throw NoGroups() }
		return entitlements[entitlement] as? [String] ?? []
	}
}

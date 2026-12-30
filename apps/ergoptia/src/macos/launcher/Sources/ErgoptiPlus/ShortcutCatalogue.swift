// Sources/ErgoptiPlus/ShortcutCatalogue.swift
// What the read-only Shortcuts query answers about the catalogue it is shown.

import CoreFoundation
import Foundation

/// The user's shortcuts as the automation target shows them. Every answer is read once and checked here;
/// one that is not exactly a shortcut refuses the whole query rather than shortening the list in silence.
struct ShortcutCatalogue {
	/// The longest catalogue that is read, how many of its shortcuts are listed, and the longest name.
	static let readLimit = 256, listLimit = 64, nameLimit = 4096
	var count: () -> Int
	var element: (Int) -> Any?
	var elementWithID: (String) -> Any?
	/// One property of an element, by its scripting key.
	var property: (Any, String) -> Any?
	/// Why the target refused the last question, when it did.
	var failure: () -> String?

	/// The reason a permission answer other than success is reported with.
	static func refusalReason(permission: OSStatus) -> String {
		permission == -1743 || permission == -1744 ? "automation_permission_refused" : "native_refused"
	}
	static func refusal(_ reason: String, operation: String, nonce: Int64) -> [String: Any] {
		["version": 1, "operation": operation, "nonce": nonce, "status": "refused", "reason": reason]
	}
	/// The bytes of a packet, or those of a refusal when it is longer than one answer may be.
	static func bounded(_ packet: [String: Any], maximum: Int, operation: String, nonce: Int64) -> Data {
		if let bytes = try? JSONSerialization.data(withJSONObject: packet), bytes.count <= maximum { return bytes }
		return try! JSONSerialization.data(withJSONObject: refusal("native_refused", operation: operation, nonce: nonce))
	}

	private func row(_ element: Any?) -> [String: Any]? {
		guard let element, let id = property(element, "id") as? String, OwnedAutomationQueryWorker.validIdentifier(id),
			let name = property(element, "name") as? String, !name.utf8.contains(0), name.utf8.count <= Self.nameLimit,
			let accepts = property(element, "acceptsInput") as? NSNumber,
			CFGetTypeID(accepts) == CFBooleanGetTypeID(), failure() == nil else { return nil }
		return ["id": id, "name": name, "accepts_input": accepts.boolValue]
	}
	/// The packet that answers this request.
	/// - Parameters:
	///   - operation: `discover` lists the catalogue; anything else reads one shortcut twice.
	///   - identifier: The shortcut read when it is not a discovery.
	func answer(operation: String, nonce: Int64, identifier: String?) -> [String: Any] {
		func refused(_ reason: String) -> [String: Any] { Self.refusal(reason, operation: operation, nonce: nonce) }
		var rows: [[String: Any]] = [], truncated = false
		if operation == "discover" {
			let shown = count()
			if let failure = failure() { return refused(failure) }
			guard shown <= Self.readLimit else { return refused("catalogue_limit") }
			var ids = Set<String>()
			for index in 0..<min(shown, Self.listLimit) {
				guard let value = row(element(index)), let id = value["id"] as? String, ids.insert(id).inserted else {
					return refused(failure() ?? "native_refused")
				}
				rows.append(value)
			}
			guard count() == shown, failure() == nil else { return refused(failure() ?? "native_refused") }
			truncated = shown > Self.listLimit
		} else {
			guard let identifier, let chosen = row(elementWithID(identifier)), chosen["id"] as? String == identifier,
				let after = row(elementWithID(identifier)), NSDictionary(dictionary: chosen).isEqual(to: after) else {
				return refused(failure() ?? "missing")
			}
			rows = [chosen]
		}
		return ["version": 1, "operation": operation, "nonce": nonce, "status": "observed", "rows": rows, "truncated": truncated]
	}
}

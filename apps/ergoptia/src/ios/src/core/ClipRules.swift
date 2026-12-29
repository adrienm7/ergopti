// apps/ergoptia/src/ios/src/core/ClipRules.swift

import Foundation

/// The rules of the copied texts that both phones share (clipboard.json): what a text is, what it holds that is worth
/// pasting alone, and what a link only carries to tell who follows whom. No site is asked anything.
public struct ClipRules: Decodable, Sendable {
	/// What a copy is.
	public enum Kind: String, CaseIterable, Decodable, Sendable {
		case text, link, mail, color, code, picture, image, phone, date, amount
	}

	private struct Form: Decodable, Sendable {
		let name: String
		let pattern: String?
	}

	private struct PartForm: Decodable, Sendable {
		let kind: Kind
		let pattern: String
	}

	/// What stands between several copies pasted together.
	public struct Join: Decodable, Equatable, Identifiable, Sendable {
		public let id, name, text: String
	}

	private struct Trackers: Decodable, Sendable {
		struct Names: Decodable, Sendable {
			let site: String
			let names: [String]
		}
		struct Path: Decodable, Sendable {
			let site, pattern: String
		}
		struct Redirect: Decodable, Sendable {
			let site, path: String
			let names: [String]
		}
		let everywhere: [String]
		let sites: [Names]
		let paths: [Path]
		let redirects: [Redirect]
	}

	/// A part of a longer text, and what it is.
	public struct Part: Equatable, Sendable {
		public let kind: Kind
		public let text: String
	}

	let freshMs: Int
	private let recognizedUpTo, partsMost, partsUpTo: Int
	private let kinds: [String: Form]
	private let parts: [PartForm]
	private let trackers: Trackers
	public let joins: [Join]

	/// The group of a pattern that holds the part, when words around it are what tells it.
	private static let inside = "it"
	/// A page that leads to a page that leads to another one: further, it is a trap.
	private static let deepest = 3

	public init(json: Data) throws {
		self = try JSONDecoder().decode(ClipRules.self, from: json)
		for kind in Kind.allCases where kinds[kind.rawValue] == nil { throw KeyboardDataError("clipboard: no kind \(kind)") }
		for form in parts { _ = try NSRegularExpression(pattern: form.pattern) }
	}

	public func name(_ kind: Kind) -> String { kinds[kind.rawValue]!.name }

	private static func matches(_ text: String, _ pattern: String) -> Bool {
		text.range(of: "^(?:\(pattern))$", options: .regularExpression) != nil
	}

	/// What a text is by its form alone.
	public func kind(_ text: String) -> Kind {
		let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
		guard text.count <= recognizedUpTo else { return .text }
		let own = Kind.allCases.first { kind in kinds[kind.rawValue]?.pattern.map { ClipRules.matches(text, $0) } ?? false }
		return own ?? parts.first { ClipRules.matches(text, $0.pattern) }?.kind ?? .text
	}

	// ======= Parts =======

	/// The parts of a text, the code first as it is what one waits for, then in their order; none when it is one itself.
	public func parts(of text: String) -> [Part] {
		guard text.utf16.count <= partsUpTo else { return [] }
		let all = text.trimmingCharacters(in: .whitespacesAndNewlines)
		let whole = NSRange(all.startIndex..., in: all)
		var found: [(part: Part, range: NSRange)] = []
		for form in parts {
			// The patterns were compiled once when the file was read.
			let expression = try! NSRegularExpression(pattern: form.pattern)
			for match in expression.matches(in: all, range: whole) {
				guard found.count < partsMost else { break }
				let named = form.pattern.contains("(?<\(ClipRules.inside)>") ? match.range(withName: ClipRules.inside) : match.range
				guard let place = Range(named, in: all) else { continue }
				if named.length == whole.length { return [] }
				let part = Part(kind: form.kind, text: String(all[place]))
				let isFree = !found.contains { NSIntersectionRange($0.range, named).length > 0 || $0.part.text == part.text }
				if isFree { found.append((part, named)) }
			}
		}
		return found.sorted { a, b in
			let isFirst = a.part.kind == .code
			return isFirst == (b.part.kind == .code) ? a.range.location < b.range.location : isFirst
		}.map(\.part)
	}

	// ======= Links =======

	/// The text with every link in it without its trackers; the same one when there is nothing to remove.
	public func clean(_ text: String) -> String {
		// Nearly every copy has no link at all, and stops here.
		guard text.utf16.count <= partsUpTo, text.contains("://") || text.contains("www."),
			let form = parts.first(where: { $0.kind == .link })
		else { return text }
		var (out, rest) = ("", text[...])
		while let range = rest.range(of: form.pattern, options: .regularExpression) {
			out += rest[..<range.lowerBound] + link(String(rest[range]), ClipRules.deepest)
			rest = rest[range.upperBound...]
		}
		return out + rest
	}

	private func link(_ address: String, _ deep: Int) -> String {
		let mark = address.firstIndex(of: "#") ?? address.endIndex
		let place = mark == address.endIndex ? nil : String(address[address.index(after: mark)...])
		let front = address[..<mark]
		let query = front.firstIndex(of: "?") ?? front.endIndex
		let asked = query == front.endIndex ? nil : String(front[front.index(after: query)...])
		let from = front.range(of: "^https?://", options: [.regularExpression, .caseInsensitive])?.upperBound ?? front.startIndex
		let slash = front[from..<query].firstIndex(of: "/") ?? query
		let site = front[from..<slash].lowercased()
		var path = String(front[slash..<query])
		if deep > 0, let asked, let behind = behind(site, path, asked) { return link(behind, deep - 1) }
		for form in trackers.paths where ClipRules.isOf(site, form.site) {
			path = path.replacingOccurrences(of: form.pattern, with: "", options: .regularExpression)
		}
		var out = String(front[..<slash]) + path
		if let asked {
			let left = kept(site, asked)
			if !left.isEmpty || asked.isEmpty { out += "?" + left }
		}
		if let place {
			// A place in the page is a name; some sites write their trackers there too.
			let left = place.contains("=") ? kept(site, place) : place
			if !left.isEmpty || place.isEmpty { out += "#" + left }
		}
		return out
	}

	/// The parameters that do something.
	private func kept(_ site: String, _ asked: String) -> String {
		asked.split(separator: "&", omittingEmptySubsequences: false).filter { one in
			let name = one.prefix { $0 != "=" }.lowercased()
			return !(trackers.everywhere + trackers.sites.filter { ClipRules.isOf(site, $0.site) }.flatMap(\.names)).contains {
				$0.hasSuffix("*") ? name.hasPrefix($0.dropLast()) : name == $0
			}
		}.joined(separator: "&")
	}

	/// Whether an address is of this site or of a part of it; « amazon.* » is that site in every country.
	private static func isOf(_ host: String, _ site: String) -> Bool {
		let (host, site) = (".\(host)", ".\(site)")
		guard site.hasSuffix(".*") else { return host.hasSuffix(site) }
		guard let name = host.range(of: String(site.dropLast()), options: .backwards) else { return false }
		return matches(String(host[name.upperBound...]), #"[a-z]{2,3}(?:\.[a-z]{2})?"#)
	}

	/// The address that a page which only leads there carries, or nil.
	private func behind(_ site: String, _ path: String, _ asked: String) -> String? {
		for page in trackers.redirects where ClipRules.isOf(site, page.site) && path == page.path {
			for name in page.names {
				for one in asked.split(separator: "&") where one.hasPrefix("\(name)=") {
					let to = one.dropFirst(name.count + 1).replacingOccurrences(of: "+", with: " ").removingPercentEncoding
					if let to, ClipRules.matches(to, #"(?i)https?://\S+"#) { return to }
				}
			}
		}
		return nil
	}
}

// tools/mutation/swift/weaver/Weaver.swift
//
// Writes a source with its mutants behind the switch. Each woven part holds the
// original, with its own inner parts woven, and one untouched copy per mutant.

/// A part of the woven text, in bytes, and the mutants that wrote it.
struct Span: Encodable {
	let start: Int
	let end: Int
	let owners: [Int]
}

/// How a host can hold several versions of itself.
enum HostKind: Int {
	/// Statements put under a condition.
	case removed
	/// A statement with one other version of itself.
	case updated
	/// A Bool expression: a typed closure, which the compiler solves apart. Inside a
	/// closure with unnamed parameters it is a value: it would hide them.
	case bool
	/// Another expression: a conditional expression, which keeps the type.
	case value
}

struct Host: Hashable {
	let start: Int
	let end: Int
	let kind: HostKind
	/// The marks a throwing or suspending expression needs inside its closure.
	let marks: String
	let suspends: Bool
}

/// A woven part of the source and the mutants it chooses between.
final class Site {
	let host: Host
	var mutants: [Located] = []
	var children: [Site] = []
	var id: Int { mutants[0].mutant.site }
	init(host: Host) { self.host = host }
}

struct Weaver {
	let source: Source
	private(set) var output: [UInt8] = []
	private(set) var spans: [Span] = []

	init(source: Source) { self.source = source }

	mutating func write(_ found: [Located]) {
		var known: [Host: Site] = [:]
		for one in found {
			let site = known[one.host] ?? Site(host: one.host)
			known[one.host] = site
			site.mutants.append(one)
		}
		copy(0, source.bytes.count, nest(Array(known.values)))
	}

	/// Hangs each site under the smallest one that contains it.
	private func nest(_ sites: [Site]) -> [Site] {
		let root = Site(host: Host(start: 0, end: Int.max, kind: .removed, marks: "", suspends: false))
		var open = [root]
		let ordered = sites.sorted {
			($0.host.start, -$0.host.end, $0.host.kind.rawValue) < ($1.host.start, -$1.host.end, $1.host.kind.rawValue)
		}
		for site in ordered {
			while let last = open.last, site.host.start >= last.host.end { open.removeLast() }
			open[open.count - 1].children.append(site)
			open.append(site)
		}
		return root.children
	}

	private mutating func text(_ value: String) { output += Array(value.utf8) }

	private mutating func copy(_ start: Int, _ end: Int, _ sites: [Site]) {
		var from = start
		for site in sites {
			output += source.bytes[from..<site.host.start]
			write(site)
			from = site.host.end
		}
		output += source.bytes[from..<end]
	}

	private mutating func write(_ site: Site) {
		let host = site.host
		let from = output.count
		switch host.kind {
		case .removed:
			text("if !ergoptiMutant(\(site.id), \(site.mutants[0].mutant.id)) { ")
			copy(host.start, host.end, site.children)
			text(" }")
		case .updated:
			text("if ergoptiMutant(\(site.id), \(site.mutants[0].mutant.id)) { ")
			choice(site.mutants[0])
			text(" } else { ")
			copy(host.start, host.end, site.children)
			text(" }")
		case .bool:
			let effects = (host.suspends ? "async " : "") + (host.marks.contains("try") ? "throws " : "")
			text("(\(host.marks){ () \(effects)-> Bool in ")
			for one in site.mutants {
				text("if ergoptiMutant(\(site.id), \(one.mutant.id)) { return \(host.marks)")
				choice(one)
				text(" }; ")
			}
			text("return \(host.marks)")
			copy(host.start, host.end, site.children)
			text(" }())")
		case .value:
			text("(")
			for one in site.mutants {
				text("ergoptiMutant(\(site.id), \(one.mutant.id)) ? ")
				choice(one)
				text(" : ")
			}
			copy(host.start, host.end, site.children)
			text(")")
		}
		spans.append(Span(start: from, end: output.count, owners: site.mutants.map(\.mutant.id)))
	}

	/// Writes the host with one mutant in place, and nothing else changed.
	private mutating func choice(_ one: Located) {
		let from = output.count
		text("(")
		output += source.bytes[one.host.start..<one.start]
		text(one.mutant.replacement)
		output += source.bytes[one.end..<one.host.end]
		text(")")
		spans.append(Span(start: from, end: output.count, owners: [one.mutant.id]))
	}
}

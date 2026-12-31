// apps/ergoptia/src/ios/src/core/Profile.swift

/// A ready-made set of settings, a starting point. What no profile names, as the layout, the colors or the hotstrings,
/// never changes.
public struct Profile: Decodable, Identifiable, Sendable {
	public let id: String
	public let name: String
	public let help: String
	/// What it sets, by the names of Android.
	let values: [String: SettingsCatalog.Value]
}

extension Settings {
	/// The settings once this profile took the place of any other: what only another one names is as it was at first. What
	/// iOS lacks goes where a file of Android puts it, so that the next file gives that phone the same profile.
	public func wearing(_ profile: Profile, of all: [Profile]) -> Settings {
		var after = self
		var foreign = saved.foreign ?? [:]
		for (name, value) in all.flatMap(\.values) {
			foreign[name] = nil
			if let own = Backup.own(name, value), has(own.id) { after.restore(own.id) }
		}
		for (name, value) in profile.values {
			if let own = Backup.own(name, value), after.accepts(own.value, for: own.id) { after[own.id] = own.value } else { foreign[name] = value }
		}
		after.saved.foreign = foreign.isEmpty ? nil : foreign
		return after
	}

	/// What differs between these settings and others, one line for each, « name : before → after », in the words of the
	/// pages; what a page does not say in a few words is counted.
	public func changes(to after: Settings, _ catalog: SettingsCatalog) -> [String] {
		var lines: [String] = []
		func count(_ name: String, _ number: Int) {
			if number > 0 { lines.append("\(name) : \(number == 1 ? "1 changement" : "\(number) changements")") }
		}
		func differing<Value: Equatable>(_ a: [String: Value]?, _ b: [String: Value]?) -> Int {
			let (a, b) = (a ?? [:], b ?? [:])
			return Set(a.keys).union(b.keys).filter { a[$0] != b[$0] }.count
		}
		count("Disposition", layout == after.layout ? 0 : 1)
		for row in catalog.pages.flatMap(\.rows) where row.type != .slot && row.type != .action {
			// By what it says, the modes or the postures it changes in: the three together need no name.
			var said: [(text: String, places: [String])] = []
			let places = row.perPosture == true
				? Posture.allCases.map { (name: row.id + $0.end, title: $0.title) }
				: (row.perMode == true ? Mode.allCases : [.narrow]).map { (name: Settings.name(row, $0), title: $0.title) }
			for (name, title) in places {
				let (was, now) = (self[name], after[name])
				// One that follows another setting changes with it, and that one says so.
				if was == now || !(isChosen(name) || after.isChosen(name)) { continue }
				let text = row.said(was).flatMap { was in row.said(now).map { "\(was) → \($0)" } } ?? "1 changement"
				if let at = said.firstIndex(where: { $0.text == text }) { said[at].places.append(title) } else { said.append((text, [title])) }
			}
			for (text, changed) in said {
				let place = changed.count == places.count ? "" : " (\(changed.map { $0.lowercased() }.joined(separator: ", ")))"
				lines.append("\(row.label) : \(text)\(place)")
			}
		}
		count("Hotstrings fournies", differing(saved.families, after.saved.families))
		count("Mes hotstrings", Set(hotstrings).symmetricDifference(after.hotstrings).count)
		count("Touches changées", differing(saved.ownKeys, after.saved.ownKeys))
		count(Texts.Held.differs, differing(saved.held, after.saved.held))
		return lines
	}
}

extension SettingsCatalog.Row {
	/// How a page says a value, or nil for one it draws.
	fileprivate func said(_ value: SettingsCatalog.Value) -> String? {
		switch (type, value) {
		case (.switch, .flag(let flag)): return flag ? "oui" : "non"
		case (.choice, _): return choices(with: value).first { $0.value == value }?.name
		case (.slider, .number(let number)): return "\(number)\(unit ?? "")"
		default: return nil
		}
	}
}

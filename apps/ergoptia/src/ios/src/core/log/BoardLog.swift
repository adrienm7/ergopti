// apps/ergoptia/src/ios/src/core/log/BoardLog.swift

/// How the detailed logs call the board on the screen.
extension KeyboardModel {
	/// The layout, the mode, the page and the side. The user named their own layouts, and the logs do not say how.
	public func boardName(_ side: Stand.Side) -> String {
		let layout = typist.layout.id.hasPrefix(Backup.ownLayout) ? "own" : typist.layout.id
		return "\(layout)/\(mode)/\(page)-\(isMirrored ? "mirrored" : side.rawValue)"
	}

	/// The layer the keys write on, as a number: 1 for Shift, 2 for AltGr, 3 for both.
	public var levelNumber: Int { (shift.isOn ? Layout.Level.shift.rawValue : 0) | (altgr.isOn ? Layout.Level.altgr.rawValue : 0) }

	/// What a key writes without any layer; nothing for a key that works.
	public func sign(_ key: Key) -> String { key.kind == .character ? value(key, on: []) ?? "" : "" }
}

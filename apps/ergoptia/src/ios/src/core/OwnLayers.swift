// apps/ergoptia/src/ios/src/core/OwnLayers.swift

import Foundation

/// The layers of the user, and which one each layout opens (Navigation.java). They stay with the settings: the keyboard
/// reads both at once, and the way back after an import gives both back.
extension Settings {
	/// A layout without a layer, and one that opens the layer it carries.
	static let (noLayer, layoutLayer) = ("none", "layout")
	/// What begins the name of a layer of the user, and what may follow.
	private static let ownLayer = "own-"
	private static let ownLayerName = "^own-[a-z0-9-]+$"
	/// What holds the choice of every layout without one.
	static let everywhere = ""

	static func isOwn(layer id: String) -> Bool { id.range(of: ownLayerName, options: .regularExpression) != nil }

	/// The layers of the user, each as its file.
	public internal(set) var ownLayers: [String: String] {
		get { saved.ownLayers ?? [:] }
		set { saved.ownLayers = newValue.isEmpty ? nil : newValue }
	}

	/// The layer chosen for a layout, for all of them, or the one Ergopti ships. No layout carries one of its own yet.
	public func layer(of layout: String, _ rules: NavigationRules) -> String {
		let chosen = saved.layers?[layout] ?? saved.layers?[Settings.everywhere] ?? rules.file
		return chosen == Settings.layoutLayer ? rules.file : chosen
	}

	/// Chooses the layer of a layout; nil gives it back that of every layout.
	public mutating func choose(layer id: String?, for layout: String) {
		var all = saved.layers ?? [:]
		all[layout] = id
		saved.layers = all.isEmpty ? nil : all
	}

	/// The file of the layer a layout opens. One that is gone, or that a later version ships, gives the one Ergopti ships.
	/// - Parameter shipped: The file of a layer of the library, or nil when there is none of that name.
	public func layerFile(of layout: String, _ rules: NavigationRules, shipped: (String) -> String?) -> String? {
		let id = layer(of: layout, rules)
		if id == Settings.noLayer { return "" }
		return (Settings.isOwn(layer: id) ? ownLayers[id] : shipped(id)) ?? shipped(rules.file)
	}

	/// Gives a key other work, in a layer of the user: one of the library is copied first.
	/// - Parameters:
	///   - action: An action of the keyboard; nil leaves the key its letter.
	///   - words: The vocabulary the files are read by.
	/// - Returns: Whether it was written: a file that cannot be read is left as it is.
	public mutating func change(
		layerKey code: String, of layout: String, to action: String?, _ rules: NavigationRules, _ words: LayerVocabulary, shipped: (String) -> String?
	) -> Bool {
		let now = LayerFile(layerFile(of: layout, rules, shipped: shipped), platform: rules.reads, words: words)
		guard let file = now.changed(rules.layer, [code: action.map(rules.written)], heading: rules.heading) else { return false }
		let id = layer(of: layout, rules)
		let own = Settings.isOwn(layer: id) ? id : freeLayer
		ownLayers[own] = file
		if own != id { choose(layer: own, for: layout) }
		return true
	}

	/// The first name no layer of the user has.
	private var freeLayer: String {
		var number = 1
		while ownLayers[Settings.ownLayer + "\(number)"] != nil { number += 1 }
		return Settings.ownLayer + "\(number)"
	}
}

extension NavigationRules {
	/// An action of the keyboard as a file writes it: the name of the computers when they have one.
	func written(_ action: String) -> String { actions.first { $0.does == action }?.id ?? LayerFile.phone + action }
}

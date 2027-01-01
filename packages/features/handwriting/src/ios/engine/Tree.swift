// packages/features/handwriting/src/ios/engine/Tree.swift

/// The words of a language by their letters, as the word engine of each phone already holds them. The children of a node
/// go from children(node) to children(node + 1), the root being 0.
public protocol Tree {
	func children(_ node: Int) -> Int
	func letter(_ node: Int) -> UInt16
	/// How usual the word that ends there is, 0 when none does.
	func score(_ node: Int) -> Int
	/// The best of these scores from there on.
	func best(_ node: Int) -> Int
	/// What may be elided before these words, each with its apostrophe: « l’ », « qu’ »; nil when nothing is.
	var heads: (any Tree)? { get }
}

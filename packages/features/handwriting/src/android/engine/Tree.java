// packages/features/handwriting/src/android/engine/Tree.java
package ergopti.handwriting;

/**
 * The words of a language by their letters, as the word engine of each phone already holds them. The children of a node go
 * from children(node) to children(node + 1), the root being 0.
 */
public interface Tree {
	int children(int node);

	char letter(int node);

	/** How usual the word that ends there is, 0 when none does. */
	int score(int node);

	/** The best of these scores from there on. */
	int best(int node);

	/** What may be elided before these words, each with its apostrophe: « l’ », « qu’ »; null when nothing is. */
	Tree heads();
}

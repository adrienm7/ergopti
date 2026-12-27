// packages/features/tap-hold/src/android/engine/Host.java
package ergopti.taphold;

import java.util.List;

/** What the engine asks of the keyboard around it. */
public interface Host {
	/** The strokes of a text: a key, and the modifiers of its level (« shift », « altgr »). */
	final class Step {
		public final String key;
		public final List<String> mods;

		public Step(String key, List<String> mods) {
			this.key = key;
			this.mods = mods;
		}
	}

	/** The text a key writes now in the layout, or null for a key that writes none. */
	String keyText(String key);

	/** The strokes the layout writes a text with, or null to receive the text itself. */
	List<Step> planText(String text);

	/** What the one-shot Shift writes in place of the capital of a character, or null. */
	String oneShotResult(String character);

	/** Whether the capitals are locked. */
	boolean capsLocked();

	/** Whether a held layer has something on a key. */
	boolean layerMaps(String layer, String key);
}

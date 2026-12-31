package keyboard;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Map;

/**
 * What the keys do on this phone while a layer of the computers is held: the actions of a layer file become those of
 * the keyboard (navigation.json), and what cannot be done says why instead of doing nothing in silence.
 */
final class HeldLayer {

	/** What a key does: one action, or a count for the next one, or keys to send. */
	static final class Deed {

		/** An action of the keyboard (gestures.json), or null. */
		final String action;
		/** Whether a held key does it again, and whether a count multiplies it. */
		final boolean repeats;
		/** How many times the next action runs, or 0. */
		final int count;
		/** The keys to send, each « modifier+modifier+Key », also those of an action a field does by itself. */
		final List<String> chords;

		private Deed(String action, boolean repeats, int count, List<String> chords) {
			this.action = action;
			this.repeats = repeats;
			this.count = count;
			this.chords = chords;
		}

		/** Whether a field does it at the keys of a computer: the others only the keyboard knows. */
		boolean isSent() {
			return !chords.isEmpty();
		}
	}

	private static final List<String> NO_KEYS = Collections.emptyList();
	private final Map<String, LayerFile.Binding> keys;

	/** The layer that a held key opens, in a file read for the system whose entries a phone reads. */
	HeldLayer(LayerFile file) {
		Map<String, LayerFile.Binding> found = file.layers.get(Shared.Navigation.LAYER);
		keys = found == null ? Collections.<String, LayerFile.Binding>emptyMap() : found;
	}

	/** Where the application carries a layer of the catalog. */
	static String shipped(String id) {
		return "layers/" + id + ".toml";
	}

	static LayerFile read(String text) {
		return new LayerFile(text, Shared.Navigation.READS);
	}

	/** What a key does, by its place; null for one the layer leaves free. While selecting, a move selects. */
	Deed of(String code, boolean selecting) {
		LayerFile.Binding b = keys.get(code);
		int borrowed = Arrays.asList(Shared.Navigation.BORROWS_CODE).indexOf(code);
		if (b == null && borrowed >= 0) b = keys.get(Shared.Navigation.BORROWS_FROM[borrowed]);
		if (b == null) return null;
		if (b.count > 0) return new Deed(null, false, b.count, NO_KEYS);
		if (b.action != null && b.action.startsWith(Shared.Navigation.PHONE)) {
			String own = b.action.substring(Shared.Navigation.PHONE.length());
			return Gestes.takes(own) ? deed(own, false, NO_KEYS, selecting) : new Deed(null, false, 0, NO_KEYS);
		}
		String name = b.action == null ? named(b.chords) : b.action;
		if (name != null) {
			int at = Arrays.asList(Shared.LayerVocabulary.ACTIONS_ID).indexOf(name);
			String does = Shared.Navigation.ACTIONS_DOES[at];
			if (does.isEmpty()) return new Deed(null, false, 0, NO_KEYS);
			String group = Shared.LayerVocabulary.ACTIONS_GROUP[at];
			boolean sent = !LineEdit.has(does) && !Arrays.asList(Shared.Navigation.KEYBOARD_GROUPS).contains(group);
			return deed(does, Shared.LayerVocabulary.ACTIONS_REPEATS[at], sent ? b.chords : NO_KEYS, selecting);
		}
		for (String chord : b.chords)
			for (String modifier : Shared.Navigation.UNSENT)
				if (("+" + chord).contains("+" + modifier + "+")) return new Deed(null, false, 0, NO_KEYS);
		int own = Arrays.asList(Shared.Navigation.CHORDS_KEYS).indexOf(LayerFile.join(b.chords));
		return own < 0
			? new Deed(null, false, 0, b.chords)
			: deed(Shared.Navigation.CHORDS_DOES[own], false, b.chords, selecting);
	}

	/** What the file says of a key, or null for one it leaves free. */
	LayerFile.Binding binding(String code) {
		return keys.get(code);
	}

	/** Every key the layer gives something to. */
	List<String> codes() {
		List<String> all = new ArrayList<String>(keys.keySet());
		for (String code : Shared.Navigation.BORROWS_CODE)
			if (!all.contains(code) && of(code, false) != null) all.add(code);
		return all;
	}

	/** The action of the computers that sends these keys, or null. */
	private static String named(List<String> chords) {
		int system = Arrays.asList(Shared.LayerVocabulary.PLATFORMS).indexOf(Shared.Navigation.READS);
		String sent = LayerFile.KEYS + LayerFile.join(chords);
		for (int i = 0; i < Shared.LayerVocabulary.ACTIONS_ID.length; i++) if (
			Shared.LayerVocabulary.ACTIONS_DOES[i][system].equals(sent)
		) return Shared.LayerVocabulary.ACTIONS_ID[i];
		return null;
	}

	/** What an action of the keyboard does by itself; while selecting, a move selects. */
	static Deed deed(String action, boolean selecting) {
		return deed(action, false, NO_KEYS, selecting);
	}

	private static Deed deed(String action, boolean repeats, List<String> chords, boolean selecting) {
		int twin = selecting ? Arrays.asList(Shared.Navigation.SELECTING_ID).indexOf(action) : -1;
		String done = twin < 0 ? action : Shared.Navigation.SELECTING_DOES[twin];
		return new Deed(done, repeats || Layers.repeats(done), 0, chords);
	}

	/** The line that says a reason. */
	static String reason(String why) {
		return Shared.Navigation.WHYS_NAME[Arrays.asList(Shared.Navigation.WHYS_ID).indexOf(why)];
	}

	/** Why this phone cannot do it, as one of the reasons of navigation.json; or null. */
	static String why(Deed d) {
		return d.action == null && d.count == 0 && d.chords.isEmpty() ? Shared.Navigation.UNKNOWN : null;
	}
}

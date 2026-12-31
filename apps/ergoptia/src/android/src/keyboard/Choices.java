package keyboard;

import java.util.HashMap;
import java.util.Iterator;
import java.util.Map;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * What the user chose for each event, for the hand or for the ear: a text by event, by group (« group_words ») or for all
 * of them, so that one line changes many. An event that says nothing follows its group, and a group its usual self.
 */
final class Choices {

	/** As the group, or what it is until the user chooses; nothing; what the keys have. */
	static final String GROUP = "group",
		USUAL = "usual",
		NONE = "none",
		MAIN = "main";
	/** The name of the choice for every event that is usually felt, and how that of a group begins. */
	static final String ALL = "all",
		OF_GROUP = "group_";

	/** The name of the group of each event, written once: every key asks for one. */
	private static final String[] GROUPS = new String[Shared.Feedback.EVENTS_GROUP.length];

	static {
		for (int i = 0; i < GROUPS.length; i++) GROUPS[i] = OF_GROUP + Shared.Feedback.EVENTS_GROUP[i];
	}

	/** Whether a name still stands for something: a pattern, a voice. */
	interface Exists {
		boolean has(String id);
	}

	private Choices() {}

	/** What is stored, by name; nothing when it cannot be read. */
	static Map<String, String> read(String text) {
		Map<String, String> r = new HashMap<String, String>();
		try {
			JSONObject o = new JSONObject(text);
			for (Iterator<String> i = o.keys(); i.hasNext(); ) {
				String k = i.next();
				r.put(k, o.getString(k));
			}
		} catch (JSONException e) {
			// Known refuses such a text before it is ever kept.
			throw new IllegalArgumentException(text, e);
		}
		return r;
	}

	static String write(Map<String, String> choices) {
		return new JSONObject(new java.util.TreeMap<String, String>(choices)).toString();
	}

	/**
	 * What an event gives.
	 * @param usually What it gives until the user chooses: MAIN, NONE or a name.
	 * @return NONE, MAIN, or the name of a pattern or of a voice.
	 */
	static String of(Map<String, String> choices, int event, String usually, Exists exists) {
		String chosen = choices.get(Shared.Feedback.EVENTS_ID[event]),
			own = kept(chosen, exists);
		// « usual » said of one event keeps it out of what its group does.
		if (own == null && !USUAL.equals(chosen)) own = kept(choices.get(GROUPS[event]), exists);
		if (own != null || usually.equals(NONE)) return own == null ? NONE : own;
		String all = kept(choices.get(ALL), exists);
		// What the keys have says nothing of an event with a name of its own, unless nothing at all is wanted.
		return usually.equals(MAIN) ? (all == null ? MAIN : all) : NONE.equals(all) ? NONE : usually;
	}

	/** A choice that decides, or null for one that leaves it to the next. */
	private static String kept(String choice, Exists exists) {
		if (choice == null || choice.equals(GROUP) || choice.equals(USUAL)) return null;
		return choice.equals(NONE) || choice.equals(MAIN) || exists.has(choice) ? choice : null;
	}

	/** The last event that was given on one side, the hand or the ear, for those that come together. */
	static final class Meeting {

		private int last = -1;
		private long at;

		/** Whether this one is given: nothing more important was, at the same moment. Two keys never wait for each other. */
		boolean takes(int event, long now) {
			boolean key = Shared.Feedback.EVENTS_KEY[event],
				free =
					last < 0 ||
					now - at >= Shared.Feedback.MEETS_WINDOW ||
					event <= last ||
					(key && Shared.Feedback.EVENTS_KEY[last]);
			if (!free) return false;
			last = event;
			at = now;
			return true;
		}
	}
}

package keyboard;

import java.util.HashMap;
import java.util.Map;

/**
 * Ready-made sets of settings. Each one says a value for some settings of a common list, and puts the others of that
 * list back to their usual value, so that nothing of one profile is left when another takes its place. What no profile
 * names, as the layout, the colors or the hotstrings, never changes.
 */
final class Profiles {

	/** An id, a name, what it is for, then « setting=value »; a name that ends with « * » is one setting for each mode. */
	static final String[][] ALL = all();
	/** Where the settings of a profile begin in its line. */
	private static final int FIRST = 3;

	private Profiles() {}

	private static String[][] all() {
		String[][] r = new String[Shared.Profiles.PROFILES_ID.length][];
		for (int i = 0; i < r.length; i++) {
			String[] set = Shared.Profiles.PROFILES_SET[i];
			r[i] = new String[FIRST + set.length];
			r[i][0] = Shared.Profiles.PROFILES_ID[i];
			r[i][1] = Shared.Profiles.PROFILES_NAME[i];
			r[i][2] = Shared.Profiles.PROFILES_HELP[i];
			System.arraycopy(set, 0, r[i], FIRST, set.length);
		}
		return r;
	}

	/** The settings once this profile took the place of any other. */
	static Map<String, Object> over(Map<String, ?> now, String[] profile) {
		Map<String, Object> after = new HashMap<String, Object>(now);
		for (String[] p : ALL) for (String k : values(p).keySet()) after.remove(k);
		after.putAll(values(profile));
		return after;
	}

	/** What one profile sets. */
	static Map<String, Object> values(String[] profile) {
		Map<String, Object> r = new HashMap<String, Object>();
		for (int i = FIRST; i < profile.length; i++) {
			int at = profile[i].indexOf('=');
			String name = profile[i].substring(0, at),
				v = profile[i].substring(at + 1);
			Object value = value(v);
			if (!name.endsWith("*")) r.put(name, value);
			else for (Mode m : Mode.values()) r.put(name.substring(0, name.length() - 1) + m.key, value);
		}
		return r;
	}

	/** A value as a setting keeps it: a switch, a number or a text. */
	static Object value(String v) {
		return v.equals("true") || v.equals("false")
			? (Object) Boolean.valueOf(v)
			: v.matches("[0-9]+")
				? (Object) Integer.valueOf(v)
				: v;
	}
}

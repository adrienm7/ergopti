package keyboard;

import android.content.SharedPreferences;
import android.content.res.Configuration;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * Where the keyboard is: on a narrow or a wide window, upright or on its side, with a physical keyboard or without
 * (situations.json). A setting may have an exception in each; it is stored beside the general value, under
 * « situation@setting ».
 */
final class Situation {

	/** The width from which a window is wide, which the user may move. */
	static final String FROM = "wideFrom";
	static final String PHYSICAL = Shared.Situations.SITUATIONS_ID[Shared.Situations.SITUATIONS_ID.length - 1];
	private static final String MARK = Shared.Situations.MARK,
		WIDE = "wide_",
		NARROW = "narrow_";
	private static final Set<String> ROWS = new HashSet<String>(Arrays.asList(Shared.Situations.ROWS)),
		IDS = new HashSet<String>(Arrays.asList(Shared.Situations.SITUATIONS_ID));

	/** The names of the exceptions of each setting, in the order of the situations: a key pressed reads many settings. */
	private static final Map<String, String[]> KEYS = new HashMap<String, String[]>();
	private static final Map<String, Boolean> USUAL = new HashMap<String, Boolean>();

	static {
		for (String setting : Shared.Situations.ROWS) {
			String[] keys = new String[Shared.Situations.SITUATIONS_ID.length];
			for (int i = 0; i < keys.length; i++) keys[i] = key(Shared.Situations.SITUATIONS_ID[i], setting);
			KEYS.put(setting, keys);
		}
		for (int i = 0; i < Shared.Situations.USUAL_SETTING.length; i++) USUAL.put(
			key(Shared.Situations.USUAL_SITUATION[i], Shared.Situations.USUAL_SETTING[i]),
			Shared.Situations.USUAL_VALUE[i]
		);
	}

	private Situation() {}

	/** The names of the exceptions a setting may have, by the place of the situation, or null for one that takes none. */
	static String[] keys(String setting) {
		return KEYS.get(setting);
	}

	static String key(String situation, String name) {
		return situation + MARK + name;
	}

	/** The situation of a stored exception, or null for a general value. */
	static String of(String name) {
		int at = name.indexOf(MARK);
		return at > 0 && IDS.contains(name.substring(0, at)) ? name.substring(0, at) : null;
	}

	/** The setting that a stored name is a value of. */
	static String setting(String name) {
		return of(name) == null ? name : name.substring(name.indexOf(MARK) + MARK.length());
	}

	/** Whether a setting may have exceptions. */
	static boolean takes(String setting) {
		return ROWS.contains(setting);
	}

	static String name(String situation) {
		return Shared.Situations.SITUATIONS_NAME[place(situation)];
	}

	/** The place of a situation in their list. */
	static int place(String situation) {
		for (int i = 0; ; i++) if (Shared.Situations.SITUATIONS_ID[i].equals(situation)) return i;
	}

	/** Whether a page has settings that may have exceptions. */
	static boolean onPage(String page) {
		return Arrays.asList(Shared.Situations.PAGES).contains(page);
	}

	/** Whether a window this wide is a wide one; one that was gets a little narrower before it is narrow again. */
	static boolean wide(float width, int limit, boolean was) {
		return width >= limit - (was ? Shared.Situations.LIMIT_STEADY : 0);
	}

	/** The situation of a window, its sides in dp. */
	static String screen(int width, int height, int limit, boolean wasWide) {
		return (wide(width, limit, wasWide) ? WIDE : NARROW) + (width > height ? "side" : "upright");
	}

	/** Whether the keyboard is on a wide window: the last of its situations is that of the screen. */
	static boolean isWide(List<String> now) {
		return !now.isEmpty() && now.get(now.size() - 1).startsWith(WIDE);
	}

	/** Where the keyboard is now, what comes first told first. */
	static List<String> now(SharedPreferences p, Configuration c, boolean physical, List<String> before) {
		String screen = screen(
			c.screenWidthDp,
			c.screenHeightDp,
			p.getInt(FROM, Shared.Defaults.WIDE_FROM),
			isWide(before)
		);
		return physical ? Arrays.asList(PHYSICAL, screen) : Collections.singletonList(screen);
	}

	/** What an exception is, by its name, until the user chooses there, or null for the general value. */
	static Boolean usual(String key) {
		return USUAL.get(key);
	}
}

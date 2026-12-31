package keyboard;

import android.content.SharedPreferences;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * A theme as one line of text, to send to someone or to keep: « theme-clavier:1 fond=0c1927 haut=15324d … ». Reading takes what
 * comes from anyone, so it only accepts the names below, a color for a color and a choice of this version for a choice.
 */
final class ThemeText {

	/** Not the name of the app: a theme sent today must still be read if that name changes. */
	private static final String BEGINS = "theme-clavier:",
		VERSION = "1";
	/** Longer than any theme: what is pasted may be a whole page. */
	private static final int LONGEST = Shared.Tuning.THEME_TEXT_LONGEST;
	private static final int HEX = 16,
		DIGITS = 6;
	/** The colors, by the name the text gives them and the setting that holds them. */
	private static final String[][] COLORS = {
		{ "fond", "cBack" },
		{ "haut", Palette.TOP },
		{ "touches", "cKey" },
		{ "commandes", "cFn" },
		{ "lettres", "cText" },
		{ "entree", "cEnter" },
		{ "accent", "cHot" },
	};
	/** The first ones a theme needs; the others are derived when it does not name them. */
	private static final String[] NEEDED = { "fond", "touches", "accent" };
	/** What else makes the look: a choice, then a number. */
	private static final String[][] CHOICES = {
			{ "style", "look" },
			{ "habit", "style" },
			{ "forme", KeyShape.SHAPE },
			{ "bordure", Palette.EDGE },
			{ "police", "font" },
			{ "etoile", Dress.STAR },
			{ "mouvement", Motion.MOTION },
		},
		NUMBERS = {
			{ "arrondi", "round" },
			{ "espace", "space" },
			{ "lignes", "lines" },
			{ "trait", Palette.EDGE_WIDTH },
		};

	private ThemeText() {}

	/** The theme these colors show, with the look of the keys the user chose. */
	static String write(SharedPreferences s, Palette p) {
		StringBuilder b = new StringBuilder(BEGINS).append(VERSION);
		int[] colors = { p.back, p.top, p.key, p.special, p.ink, p.enter, p.accent };
		for (int i = 0; i < colors.length; i++) b.append(' ')
			.append(COLORS[i][0])
			.append('=')
			.append(String.format(java.util.Locale.ROOT, "%06x", colors[i] & 0xffffff));
		for (String[] c : CHOICES)
			if (s.contains(c[1])) b.append(' ').append(c[0]).append('=').append(s.getString(c[1], ""));
		for (String[] n : NUMBERS) if (s.contains(n[1])) b.append(' ').append(n[0]).append('=').append(s.getInt(n[1], 0));
		return b.toString();
	}

	/**
	 * The settings a text asks for, or null when it holds no whole theme. A name of a later version is skipped, and so is a
	 * value this one does not have: the colors alone already make the theme.
	 */
	static Map<String, Object> read(String text) {
		int from = text == null || text.length() > LONGEST ? -1 : text.indexOf(BEGINS + VERSION + " ");
		if (from < 0) return null;
		Map<String, String> said = new LinkedHashMap<String, String>();
		for (String part : text
			.substring(from + BEGINS.length() + VERSION.length())
			.trim()
			.split("\\s+")) {
			int equals = part.indexOf('=');
			// The words of the message around it.
			if (equals <= 0) break;
			said.put(part.substring(0, equals), part.substring(equals + 1));
		}
		Map<String, Object> r = new LinkedHashMap<String, Object>();
		for (String[] c : COLORS) {
			String value = said.get(c[0]);
			if (value != null && value.matches("[0-9a-fA-F]{" + DIGITS + "}")) r.put(
				c[1],
				Palette.BLACK | Integer.parseInt(value, HEX)
			);
		}
		for (String name : NEEDED) for (String[] c : COLORS) if (c[0].equals(name) && !r.containsKey(c[1])) return null;
		for (String[] c : CHOICES) keep(r, c[1], said.get(c[0]));
		for (String[] n : NUMBERS) {
			String value = said.get(n[0]);
			if (value != null && value.matches("\\d{1,3}")) keep(r, n[1], Integer.valueOf(value));
		}
		return r;
	}

	private static void keep(Map<String, Object> r, String key, Object value) {
		if (value != null && Known.takes(key, value)) r.put(key, value);
	}

	/** Wears a theme that was read: what it does not say goes back to what is derived. */
	static void wear(SharedPreferences s, Map<String, Object> theme) {
		SharedPreferences.Editor e = s.edit().putString("theme", "custom").remove(Palette.NIGHT).remove(Palette.OWN_SCENE);
		for (String[] c : COLORS) e.remove(c[1]);
		for (Map.Entry<String, Object> one : theme.entrySet())
			if (one.getValue() instanceof Integer) e.putInt(one.getKey(), (Integer) one.getValue());
			else e.putString(one.getKey(), (String) one.getValue());
		e.apply();
	}
}

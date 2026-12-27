package keyboard;

import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** The small rules some want and others do not: each has its switch, off until it is asked for. No state, only texts. */
final class Extras {

	/** Hotstrings where a field asks for no help; on, since who writes code keeps his own there. */
	static final String HOT_CODE = "hotCode",
		LISTS = "listCase",
		UNITS = "unitSpace",
		FRENCH = "frenchSpace",
		COPY = "copyDrops",
		LINKS = "cleanLinks",
		SLOW = "trustSlow",
		/** Whether Backspace after a drawn word erases it whole; on. */
		GLIDE = "glideBack";
	private static final char NO_BREAK = '\u00a0',
		NARROW = '\u202f';

	private Extras() {}

	// ----- Lists -----

	private static final Pattern ITEM = Pattern.compile("^\\s*(?:([-–—•*])|\\d+[.)])\\s+(.*)$");

	/**
	 * Whether a new item of a list starts with a capital, as the one before does; null when this is no new item, or the
	 * first one.
	 *
	 * @param text All that is known before the cursor.
	 */
	static Boolean item(String text) {
		int cut = text.lastIndexOf('\n');
		Matcher now = ITEM.matcher(text.substring(cut + 1));
		if (cut < 0 || !now.matches() || !now.group(2).isEmpty()) return null;
		Matcher last = ITEM.matcher(text.substring(text.lastIndexOf('\n', cut - 1) + 1, cut));
		if (!last.matches() || last.group(2).isEmpty()) return null;
		String sign = now.group(1);
		int c = last.group(2).codePointAt(0);
		if (sign == null ? last.group(1) != null : !sign.equals(last.group(1))) return null;
		return Character.isLetter(c) ? Character.isUpperCase(c) : null;
	}

	// ----- No-break spaces -----

	/** What to write instead of the end of `before` when `key` ends a unit after its number: « 5 km »; or null. */
	static String unit(String before, String key) {
		String all = before + key;
		for (String u : Shared.Typing.UNITS) {
			boolean sign = !Character.isLetterOrDigit(u.codePointBefore(u.length()));
			// A sign is a unit at once, letters only when their word ends: « 5 m » may still be « 5 maisons ».
			String text = sign ? all : before;
			if (!sign && (Character.isLetterOrDigit(key.codePointAt(0)) || key.equals("/"))) continue;
			int at = text.length() - u.length() - 1;
			if (at < 1 || !text.endsWith(u) || text.charAt(at) != ' ' || !Character.isDigit(text.charAt(at - 1))) continue;
			return NO_BREAK + all.substring(at + 1);
		}
		return null;
	}

	/** The no-break space that French puts between a word and this sign, or between « and its word; 0 for none. */
	static char tie(String before, String key) {
		int n = before.length();
		if (key.equals(" ")) return n > 0 && before.charAt(n - 1) == '«' ? NO_BREAK : 0;
		if (n < 2 || before.charAt(n - 1) != ' ' || Character.isWhitespace(before.charAt(n - 2))) return 0;
		return key.equals(":") || key.equals("»")
			? NO_BREAK
			: key.equals("?") || key.equals("!") || key.equals(";")
				? NARROW
				: 0;
	}

	// ----- Links -----

	private static final Pattern LINK = Pattern.compile("https?://\\S+");

	/** A link without what follows who opens it; any other text as it is. */
	static String link(String text) {
		int ask = text.indexOf('?');
		if (ask < 0 || !LINK.matcher(text).matches()) return text;
		int hash = text.indexOf('#', ask);
		String end = hash < 0 ? "" : text.substring(hash);
		StringBuilder kept = new StringBuilder();
		for (String part : text.substring(ask + 1, hash < 0 ? text.length() : hash).split("&"))
			if (!follows(part)) kept.append(kept.length() == 0 ? "?" : "&").append(part);
		return text.substring(0, ask) + kept + end;
	}

	private static boolean follows(String part) {
		int equal = part.indexOf('=');
		String name = equal < 0 ? part : part.substring(0, equal);
		for (String t : Shared.Typing.TRACKERS)
			if (t.endsWith("*") ? name.startsWith(t.substring(0, t.length() - 1)) : name.equals(t)) return true;
		return false;
	}

	// ----- Pace -----

	/** Whoever spells a word means each letter of it: from this many letters, this far apart on average. */
	private static final int SPELLED = 3,
		APART_MS = 900;

	/** Whether the last `letters` keys, whose times are given, were typed as one spells a word. */
	static boolean spelled(long[] times, int count, int letters) {
		if (letters < SPELLED || count < letters || letters > times.length) return false;
		return (times[count - 1] - times[count - letters]) / (letters - 1) >= APART_MS;
	}
}

// packages/features/hotstrings/src/android/engine/Outputs.java
package ergopti.hotstrings;

import java.util.HashMap;
import java.util.Locale;
import java.util.Map;

/** The keys and characters a computer reads between braces in a text (output_tokens.js, output_token.cases.json). */
public final class Outputs {

	/** What each key writes, by each of its names; empty for one that writes nothing. */
	private final Map<String, String> keys = new HashMap<String, String>();
	private final int mostTimes,
		codeDigits;

	/**
	 * @param names The names of the keys of send_keys.json.
	 * @param texts What each one writes, or an empty text.
	 */
	public Outputs(String[] names, String[] texts, int mostTimes, int codeDigits) {
		for (int i = 0; i < names.length; i++) keys.put(names[i], texts[i]);
		this.mostTimes = mostTimes;
		this.codeDigits = codeDigits;
	}

	/** The text a computer writes for this output; null when it also presses a key that writes nothing. */
	String typed(String output) {
		StringBuilder b = new StringBuilder();
		String s = output.replace("\r\n", "\n").replace('\r', '\n');
		for (int i = 0; i < s.length(); ) {
			if (s.startsWith("{{}", i) || s.startsWith("{}}", i)) {
				b.append(s.charAt(i + 1));
				i += 3;
				continue;
			}
			int end = s.charAt(i) == '{' ? s.indexOf('}', i) : -1;
			String group = end < 0 ? null : group(s.substring(i + 1, end));
			if (group == null) {
				b.append(s.charAt(i++));
				continue;
			}
			if (group.isEmpty()) return null;
			b.append(group);
			i = end + 1;
		}
		return b.toString();
	}

	/** What stands between braces writes: null when it is only text, empty for a key that writes nothing. */
	private String group(String inside) {
		if (inside.startsWith("U+") || inside.startsWith("u+")) {
			int point = inside.length() - 2 > codeDigits ? -1 : Cursor.hex(inside.substring(2));
			boolean sound =
				inside.length() > 2 &&
				Character.isValidCodePoint(point) &&
				(point < 0xd800 || point > 0xdfff) &&
				!Character.isISOControl(point);
			return sound ? new String(Character.toChars(point)) : null;
		}
		Cursor c = new Cursor(inside, 0);
		String text = keys.get(c.name(false).toLowerCase(Locale.ROOT));
		if (text == null) return null;
		int times = 1;
		if (c.now() == ' ') {
			String count = inside.substring(c.at + 1);
			if (count.isEmpty() || count.length() > 9 || count.charAt(0) == '0') return null;
			times = 0;
			for (int i = 0; i < count.length(); i++) {
				char d = count.charAt(i);
				if (d < '0' || d > '9') return null;
				times = times * 10 + d - '0';
			}
		} else if (c.now() != 0) return null;
		if (times > mostTimes) return null;
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < times; i++) b.append(text);
		return b.toString();
	}

	/** The text as a computer must read it: a brace it could take for a key is written as one. */
	static String written(String text) {
		return text.replace("{", "{{}");
	}
}

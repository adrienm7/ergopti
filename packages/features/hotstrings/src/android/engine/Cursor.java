// packages/features/hotstrings/src/android/engine/Cursor.java
package ergopti.hotstrings;

import java.util.ArrayList;
import java.util.List;

/** A place in a line of TOML, and the names and texts that begin there (basic_string.lua). */
final class Cursor {

	private static final String ESCAPES = "btnfr\"\\",
		ESCAPED = "\b\t\n\f\r\"\\";
	private static final String BLANKS = " \t\n\f\r\u000b";

	final String s;
	int at;

	Cursor(String s, int at) {
		this.s = s;
		this.at = at;
	}

	/** The character here; none is 0. */
	char now() {
		return at < s.length() ? s.charAt(at) : 0;
	}

	boolean quoted() {
		return now() == '"' || now() == '\'';
	}

	void space() {
		while (at < s.length() && BLANKS.indexOf(s.charAt(at)) >= 0) at++;
	}

	static boolean named(char c, boolean dash) {
		return (
			(c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || (dash && c == '-')
		);
	}

	/** A name without quotes; empty when none begins here. */
	String name(boolean dash) {
		int from = at;
		while (named(now(), dash)) at++;
		return s.substring(from, at);
	}

	/** What stands before the first of these characters. */
	String until(String stops) {
		int from = at;
		while (at < s.length() && stops.indexOf(s.charAt(at)) < 0) at++;
		return s.substring(from, at).trim();
	}

	/** A text on one line; null when it is malformed. */
	String line() {
		int from = at,
			end = LineScan.after(s, at);
		if (end < 0) return null;
		at = end;
		String body = s.substring(from + 1, end - 1);
		return s.charAt(from) == '"' ? unescaped(body, false) : body;
	}

	/** A text on one line or on several; null when it is malformed. */
	String text() {
		String quote = s.startsWith("\"\"\"", at) ? "\"\"\"" : s.startsWith("'''", at) ? "'''" : null;
		if (quote == null) return line();
		boolean basic = now() == '"';
		int from = at + 3;
		for (int i = from; i < s.length(); i++) {
			if (basic && s.charAt(i) == '\\') i++;
			else if (s.startsWith(quote, i)) {
				at = LineScan.closing(s, i);
				// Two quotes at most may end the text itself.
				if (at - i > 5) return null;
				String body = s.substring(from, at - 3);
				if (body.startsWith("\n")) body = body.substring(1);
				return basic ? unescaped(body, true) : body;
			}
		}
		return null;
	}

	/**
	 * A list of texts; null when one is malformed.
	 *
	 * @param whole Whether anything else than a text, a comma or the end makes it malformed too.
	 */
	List<String> texts(boolean whole) {
		List<String> all = new ArrayList<String>();
		at++;
		while (true) {
			space();
			if (now() == ',') at++;
			else if (now() == ']') {
				at++;
				return all;
			} else if (quoted()) {
				String text = text();
				if (text == null) return null;
				all.add(text);
			} else return whole ? null : all;
		}
	}

	/** Whether what stands here may follow a text of a table: a comma, its end, or the next name. */
	boolean ends() {
		Cursor c = new Cursor(s, at);
		c.space();
		if (c.now() == ',' || c.now() == '}' || c.now() == 0) return true;
		if (c.name(false).isEmpty()) return false;
		c.space();
		return c.now() == '=';
	}

	private static String unescaped(String body, boolean several) {
		StringBuilder b = new StringBuilder(body.length());
		for (int i = 0; i < body.length(); i++) {
			char c = body.charAt(i);
			if (c != '\\') {
				if ((c < ' ' && c != '\t' && !(several && c == '\n')) || c == 0x7f) return null;
				b.append(c);
				continue;
			}
			if (++i == body.length()) return null;
			c = body.charAt(i);
			int known = ESCAPES.indexOf(c);
			if (known >= 0) b.append(ESCAPED.charAt(known));
			else if (c == 'u' || c == 'U') {
				int end = i + (c == 'u' ? 5 : 9);
				int point = end > body.length() ? -1 : hex(body.substring(i + 1, end));
				if (point < 0 || point > Character.MAX_CODE_POINT || (point >= 0xd800 && point <= 0xdfff)) return null;
				b.appendCodePoint(point);
				i = end - 1;
			} else {
				// At the end of a line, it joins the next text to this one.
				Cursor next = new Cursor(body, i);
				next.space();
				int feed = body.indexOf('\n', i);
				if (!several || feed < 0 || feed >= next.at) return null;
				i = next.at - 1;
			}
		}
		return b.toString();
	}

	/** The number these digits write, or -1. */
	static int hex(String digits) {
		long n = 0;
		for (int i = 0; i < digits.length(); i++) {
			int d = digits.charAt(i) < 128 ? Character.digit(digits.charAt(i), 16) : -1;
			if (d < 0) return -1;
			n = n * 16 + d;
		}
		return n > Integer.MAX_VALUE ? -1 : (int) n;
	}
}

// packages/features/hotstrings/src/android/engine/Keys.java
package ergopti.hotstrings;

import java.util.ArrayList;
import java.util.List;

/** The names of a TOML file (key_path.lua), and the lines that say nothing (damaged_line.lua). */
final class Keys {

	private Keys() {}

	/** The names of a path such as `_meta.sections."a name"`, or null when it is none. */
	static List<String> path(String s) {
		List<String> names = new ArrayList<String>();
		Cursor c = new Cursor(s, 0);
		while (true) {
			c.space();
			boolean quoted = c.quoted();
			String name = quoted ? c.line() : c.name(true);
			if (name == null || (!quoted && name.isEmpty())) return null;
			names.add(name);
			c.space();
			if (c.now() == 0) return names;
			if (c.now() != '.') return null;
			c.at++;
		}
	}

	/** The path of a table header without its comment, or null. */
	static List<String> header(String s) {
		for (int i = 1; i < s.length(); i++) {
			char c = s.charAt(i);
			if (c == ']') return i == s.length() - 1 ? path(s.substring(1, i)) : null;
			if (c != '"' && c != '\'') continue;
			i = LineScan.after(s, i) - 1;
			if (i < 0) return null;
		}
		return null;
	}

	/** A section header without its comment, which an odd quote in its name hides; one that may end twice stays whole. */
	static String beforeComment(String s) {
		int end = -1;
		for (int i = s.indexOf("]]", 2); i >= 0; i = s.indexOf("]]", i + 1)) {
			Cursor c = new Cursor(s, i + 2);
			c.space();
			if (c.now() != '#') continue;
			if (end >= 0) return s;
			end = i + 2;
		}
		return end < 0 ? s : s.substring(0, end);
	}

	static boolean bare(String s) {
		Cursor c = new Cursor(s, 0);
		return !s.isEmpty() && c.name(true).length() == s.length();
	}

	/** Whether TOML knows such a number or date. */
	static boolean number(String s) {
		int at = s.startsWith("+") || s.startsWith("-") ? 1 : 0;
		String rest = s.substring(at);
		if (rest.equals("inf") || rest.equals("nan")) return true;
		if (rest.isEmpty() || rest.charAt(0) < '0' || rest.charAt(0) > '9') return false;
		// A date and its hour may stand apart.
		if (at == 0 && rest.length() > 11 && rest.charAt(4) == '-' && rest.charAt(10) == ' ') rest = rest.substring(11);
		for (int i = 0; i < rest.length(); i++) {
			char c = rest.charAt(i);
			if (!Cursor.named(c, true) && c != '.' && c != ':' && c != '+') return false;
		}
		return true;
	}

	/** Whether a line that gave nothing is damaged rather than something nobody reads. */
	static boolean damaged(String s) {
		int equals = LineScan.equals(s);
		if (equals < 0 || path(s.substring(0, equals).trim()) == null) return true;
		String value = s.substring(equals + 1);
		int comment = LineScan.comment(value);
		value = (comment < 0 ? value : value.substring(0, comment)).trim();
		if (!value.isEmpty() && "[{\"'".indexOf(value.charAt(0)) >= 0) return false;
		return !value.equals("true") && !value.equals("false") && !number(value);
	}
}

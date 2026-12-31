// packages/features/hotstrings/src/android/engine/LineScan.java
package ergopti.hotstrings;

/** What stays open from one line of a TOML file to the next: a list, a table or a long text (record_scanner.lua). */
final class LineScan {

	private int depth;
	/** The three quotes that close the long text, or null. */
	private String quote;
	/** Where the comment of the last line begins, or -1. */
	private int comment;

	/** Reads one more line; whether its value goes on after it. */
	boolean over(String s, int at) {
		comment = -1;
		while (at < s.length()) {
			char c = s.charAt(at);
			if (quote != null) {
				if (c == '\\' && quote.charAt(0) == '"') at += 2;
				else if (s.startsWith(quote, at)) {
					at = closing(s, at);
					quote = null;
				} else at++;
			} else if (c == '#') {
				comment = at;
				break;
			} else if (s.startsWith("\"\"\"", at) || s.startsWith("'''", at)) {
				quote = s.substring(at, at + 3);
				at += 3;
			} else if (c == '"' || c == '\'') {
				at = after(s, at);
				if (at < 0) break;
			} else {
				if (c == '[' || c == '{') depth++;
				else if (c == ']' || c == '}') depth = Math.max(0, depth - 1);
				at++;
			}
		}
		return depth > 0 || quote != null;
	}

	/** The line last read, without its comment. */
	String code(String s) {
		return comment < 0 ? s : s.substring(0, comment);
	}

	/** After the last quote of those that close a long text: it may end with one or two of its own. */
	static int closing(String s, int at) {
		int end = at + 3;
		while (end < s.length() && s.charAt(end) == s.charAt(at)) end++;
		return end;
	}

	/** After the text on one line that opens at `at`; -1 when nothing closes it. */
	static int after(String s, int at) {
		char quote = s.charAt(at);
		for (int i = at + 1; i < s.length(); i++) {
			if (s.charAt(i) == quote) return i + 1;
			if (s.charAt(i) == '\\' && quote == '"') i++;
		}
		return -1;
	}

	/** Where the comment of a whole line begins, or -1. */
	static int comment(String s) {
		LineScan scan = new LineScan();
		scan.over(s, 0);
		return scan.comment;
	}

	/** Where the first equals sign out of a quoted name stands, or -1. */
	static int equals(String s) {
		char quote = 0;
		for (int i = 0; i < s.length(); i++) {
			char c = s.charAt(i);
			if (c == '\\' && quote == '"') i++;
			else if (quote != 0) quote = c == quote ? 0 : quote;
			else if (c == '"' || c == '\'') quote = c;
			else if (c == '=') return i;
		}
		return -1;
	}
}

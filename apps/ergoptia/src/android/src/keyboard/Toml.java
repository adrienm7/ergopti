package keyboard;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * A settings file as the computers write theirs, read and changed line by line: what nobody asked to change keeps its
 * bytes, comments included. A line that cannot be read is skipped and named, and costs that line only.
 */
final class Toml {

	/** One value and where it stands. */
	static final class Entry {

		/** The names that lead to it, those of its table included. */
		final List<String> path;
		/** A Boolean, a Long, a Double, a String or a List of them. */
		final Object value;
		/** The names written on its line, when it is not inside an inline table. */
		private final List<String> own;
		private final int start, valueStart, valueEnd;
		/** The line it is alone on, or the inline table around it. */
		private final int lineStart, lineEnd;
		private final Inline in;

		private Entry(List<String> path, List<String> own, Object value, int[] at, Inline in) {
			this.path = path;
			this.own = own;
			this.value = value;
			start = at[0];
			valueStart = at[1];
			valueEnd = at[2];
			lineStart = at[3];
			lineEnd = at[4];
			this.in = in;
		}
	}

	/** An inline table: { a = 1, b = 2 }. */
	private static final class Inline {

		final List<String> path;
		int close;
		boolean empty = true;
		/** Where each member starts and ends, the spaces around it included. */
		final List<int[]> members = new ArrayList<int[]>();

		Inline(List<String> path) {
			this.path = path;
		}
	}

	private static final class Header {

		final List<String> path;
		final int end;

		Header(List<String> path, int end) {
			this.path = path;
			this.end = end;
		}
	}

	/** Thrown where a value or a name cannot be read. */
	private static final class Unread extends Exception {

		Unread() {
			super(null, null, false, false);
		}
	}

	private static final String INLINE_ENDS = ",]}# \t\r\n";
	/** No value of a settings file is nested deeper; beyond, reading it would fill the stack. */
	private static final int DEEPEST = Shared.Config.DEEPEST;

	final String text;
	final List<Entry> entries = new ArrayList<Entry>();
	/** The numbers of the lines that say nothing, from 1. */
	final List<Integer> broken = new ArrayList<Integer>();
	private final List<Header> headers = new ArrayList<Header>();
	private final List<Inline> inlines = new ArrayList<Inline>();
	private int at;

	Toml(String text) {
		this.text = text;
		if (text.startsWith("\uFEFF")) at = 1;
		List<String> table = new ArrayList<String>();
		for (int line = 1; at < text.length(); line += lines(line, at)) {
			int start = at;
			from = start;
			blanks();
			if (!ended()) try {
				if (text.charAt(at) == '[') table = header();
				else if (table == null) throw new Unread();
				else assignment(table, start);
			} catch (Unread e) {
				at = start;
				// The values below a table nobody can name would go to the table before it.
				blanks();
				if (text.charAt(at) == '[') table = null;
				broken.add(line);
				while (at < text.length() && !lineBreak(at)) at++;
			}
			comment();
			feed();
		}
	}

	private int from;

	/** How many lines were read since the last one. */
	private int lines(int line, int to) {
		int n = 0;
		for (int i = from; i < to; i++) if (text.charAt(i) == '\n' || (text.charAt(i) == '\r' && !crlf(i))) n++;
		return n;
	}

	// ----- Reading -----

	private boolean crlf(int i) {
		return i + 1 < text.length() && text.charAt(i) == '\r' && text.charAt(i + 1) == '\n';
	}

	private boolean lineBreak(int i) {
		return text.charAt(i) == '\n' || text.charAt(i) == '\r';
	}

	private void blanks() {
		while (at < text.length() && (text.charAt(at) == ' ' || text.charAt(at) == '\t')) at++;
	}

	private void comment() {
		blanks();
		if (at < text.length() && text.charAt(at) == '#') while (at < text.length() && !lineBreak(at)) at++;
	}

	private void feed() {
		if (at >= text.length()) return;
		if (crlf(at)) at++;
		if (lineBreak(at)) at++;
	}

	/** Whether nothing more than a comment stands on the line. */
	private boolean ended() {
		return at >= text.length() || lineBreak(at) || text.charAt(at) == '#';
	}

	private boolean takes(char c) {
		if (at >= text.length() || text.charAt(at) != c) return false;
		at++;
		return true;
	}

	private void need(char c) throws Unread {
		if (!takes(c)) throw new Unread();
	}

	private List<String> header() throws Unread {
		need('[');
		boolean list = takes('[');
		List<String> path = names();
		need(']');
		if (list) need(']');
		blanks();
		if (!ended()) throw new Unread();
		int end = at;
		while (end < text.length() && !lineBreak(end)) end++;
		// A list of tables: its values are read, and nothing new is written there.
		if (!list) headers.add(new Header(path, end));
		return path;
	}

	private List<String> names() throws Unread {
		List<String> l = new ArrayList<String>();
		do {
			blanks();
			l.add(name());
			blanks();
		} while (takes('.'));
		return l;
	}

	private String name() throws Unread {
		if (at < text.length() && (text.charAt(at) == '"' || text.charAt(at) == '\'')) return line();
		int start = at;
		while (at < text.length() && bare(text.charAt(at))) at++;
		if (at == start) throw new Unread();
		return text.substring(start, at);
	}

	private static boolean bare(char c) {
		return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
	}

	private static List<String> below(List<String> table, List<String> own) {
		List<String> l = new ArrayList<String>(table);
		l.addAll(own);
		return l;
	}

	private void assignment(List<String> table, int lineStart) throws Unread {
		int kept = entries.size(),
			tables = inlines.size(),
			start = at;
		List<String> own = names();
		try {
			need('=');
			blanks();
			int valueStart = at;
			Object v = value(below(table, own), 0);
			int valueEnd = at;
			blanks();
			if (!ended()) throw new Unread();
			int end = at;
			while (end < text.length() && !lineBreak(end)) end++;
			if (end < text.length()) end += crlf(end) ? 2 : 1;
			if (v != null) entries.add(
				new Entry(below(table, own), own, v, new int[] { start, valueStart, valueEnd, lineStart, end }, null)
			);
		} catch (Unread e) {
			while (entries.size() > kept) entries.remove(entries.size() - 1);
			while (inlines.size() > tables) inlines.remove(inlines.size() - 1);
			throw e;
		}
	}

	/** The value there; null for an inline table, whose values are entries of their own. */
	private Object value(List<String> path, int deep) throws Unread {
		if (at >= text.length() || deep > DEEPEST) throw new Unread();
		char c = text.charAt(at);
		if (c == '{') {
			inline(path, deep);
			return null;
		}
		if (c == '[') return list(path, deep);
		if (c == '"' || c == '\'') return text.startsWith("" + c + c + c, at) ? lines(c) : line();
		int start = at;
		while (at < text.length() && INLINE_ENDS.indexOf(text.charAt(at)) < 0) at++;
		return plain(text.substring(start, at));
	}

	private static Object plain(String s) throws Unread {
		if (s.equals("true")) return true;
		if (s.equals("false")) return false;
		String n = s.replace("_", "");
		if (s.matches(".*__.*|.*_") || s.startsWith("_")) throw new Unread();
		try {
			if (n.matches("[+-]?(0|[1-9]\\d*)")) return Long.valueOf(n.startsWith("+") ? n.substring(1) : n);
			if (n.matches("0x[0-9a-fA-F]+")) return Long.valueOf(n.substring(2), 16);
			if (n.matches("0o[0-7]+")) return Long.valueOf(n.substring(2), 8);
			if (n.matches("0b[01]+")) return Long.valueOf(n.substring(2), 2);
			if (n.matches("[+-]?(0|[1-9]\\d*)(\\.\\d+)?([eE][+-]?\\d+)?")) return Double.valueOf(n);
		} catch (NumberFormatException e) {
			// Larger than what a file may hold.
		}
		throw new Unread();
	}

	private List<Object> list(List<String> path, int deep) throws Unread {
		need('[');
		List<Object> l = new ArrayList<Object>();
		int kept = entries.size();
		while (true) {
			between();
			if (takes(']')) break;
			Object v = value(path, deep + 1);
			if (v != null) l.add(v);
			between();
			if (takes(',')) continue;
			need(']');
			break;
		}
		// A table inside a list is nothing a name leads to.
		while (entries.size() > kept) entries.remove(entries.size() - 1);
		return l;
	}

	/** The spaces, the ends of lines and the comments between the values of a list. */
	private void between() {
		for (int before = -1; before != at; ) {
			before = at;
			comment();
			feed();
		}
	}

	private void inline(List<String> path, int deep) throws Unread {
		need('{');
		Inline in = new Inline(path);
		inlines.add(in);
		while (true) {
			int member = at;
			blanks();
			if (in.members.isEmpty() && takes('}')) break;
			int start = at;
			List<String> own = names();
			need('=');
			blanks();
			int valueStart = at;
			Object v = value(below(path, own), deep + 1);
			int valueEnd = at;
			blanks();
			in.members.add(new int[] { member, valueEnd });
			if (v != null) entries.add(
				new Entry(below(path, own), own, v, new int[] { start, valueStart, valueEnd, member, at }, in)
			);
			if (takes(',')) continue;
			need('}');
			break;
		}
		in.empty = in.members.isEmpty();
		in.close = at - 1;
	}

	/** A text on one line. */
	private String line() throws Unread {
		char quote = text.charAt(at++);
		StringBuilder b = new StringBuilder();
		while (at < text.length() && !lineBreak(at)) {
			char c = text.charAt(at++);
			if (c == quote) return b.toString();
			if (c == '\\' && quote == '"') escaped(b);
			else b.append(c);
		}
		throw new Unread();
	}

	/** A text on several lines, whose first end of line does not count. */
	private String lines(char quote) throws Unread {
		String end = "" + quote + quote + quote;
		at += end.length();
		feed();
		StringBuilder b = new StringBuilder();
		while (at < text.length()) {
			if (text.startsWith(end, at)) {
				at += end.length();
				// Up to two quotes may stand before the three that close.
				while (takes(quote)) b.append(quote);
				return b.toString();
			}
			char c = text.charAt(at++);
			if (c != '\\' || quote != '"') b.append(c);
			else if (at < text.length() && Character.isWhitespace(text.charAt(at))) {
				int start = at;
				blanks();
				if (at < text.length() && !lineBreak(at)) throw new Unread();
				while (at < text.length() && Character.isWhitespace(text.charAt(at))) at++;
				if (at == start) throw new Unread();
			} else escaped(b);
		}
		throw new Unread();
	}

	private static final String ESCAPES = "btnfr\"\\",
		ESCAPED = "\b\t\n\f\r\"\\";

	private void escaped(StringBuilder b) throws Unread {
		if (at >= text.length()) throw new Unread();
		char c = text.charAt(at++);
		int known = ESCAPES.indexOf(c);
		if (known >= 0) {
			b.append(ESCAPED.charAt(known));
			return;
		}
		int digits = c == 'u' ? 4 : c == 'U' ? 8 : 0;
		if (digits == 0 || at + digits > text.length()) throw new Unread();
		String s = text.substring(at, (at += digits));
		if (!s.matches("[0-9a-fA-F]+")) throw new Unread();
		long code = Long.parseLong(s, 16);
		if (
			code > Character.MAX_CODE_POINT || (code >= Character.MIN_SURROGATE && code <= Character.MAX_SURROGATE)
		) throw new Unread();
		b.appendCodePoint((int) code);
	}

	// ----- Writing -----

	/** The value of these names, or null. */
	Object get(List<String> path) {
		Entry e = entry(path);
		return e == null ? null : e.value;
	}

	private Entry entry(List<String> path) {
		Entry found = null;
		for (Entry e : entries) if (e.path.equals(path)) found = e;
		return found;
	}

	/** The same file with this value there; a null value takes it away. */
	Toml with(List<String> path, Object value) {
		Entry e = entry(path);
		if (value == null) return e == null ? this : without(e).with(path, null);
		if (e != null) return e.value.equals(value) ? this : replaced(e, value);
		List<String> table = path.subList(0, path.size() - 1);
		String name = written(path.get(path.size() - 1)) + " = " + written(value);
		for (Header h : headers) if (table.equals(h.path)) return afterLine(h.end, name);
		for (Inline in : inlines)
			if (table.equals(in.path)) return new Toml(
				text.substring(0, in.close) + (in.empty ? "" : ",") + name + text.substring(in.close)
			);
		// Beside its neighbors, when they were written with their whole name.
		Entry beside = null;
		for (Entry n : entries)
			if (n.in == null && n.own.size() > 1 && n.path.subList(0, n.path.size() - 1).equals(table)) beside = n;
		if (beside != null) {
			int end = beside.lineEnd;
			while (end > beside.valueEnd && lineBreak(end - 1)) end--;
			return afterLine(end, written(beside.own.subList(0, beside.own.size() - 1)) + "." + name);
		}
		String gap = text.isEmpty() || text.equals("\uFEFF") ? "" : lineBreak(text.length() - 1) ? "\n" : "\n\n";
		return new Toml(text + gap + "[" + written(table) + "]\n" + name + "\n");
	}

	private Toml afterLine(int end, String line) {
		// A file that ends one line as Windows does gets its new ones so.
		String feed = text.contains("\r\n") || end >= text.length() ? "" : text.substring(end, end + 1);
		if (feed.isEmpty()) feed = text.contains("\r\n") ? "\r\n" : "\n";
		if (end >= text.length()) return new Toml(text + feed + line);
		int next = end + (crlf(end) ? 2 : 1);
		return new Toml(text.substring(0, next) + line + feed + text.substring(next));
	}

	private Toml replaced(Entry e, Object value) {
		return new Toml(
			e.in == null
				? text.substring(0, e.start) +
						(e.own.size() > 1 ? told(e) : written(e.own)) +
						" = " +
						written(value) +
						text.substring(e.valueEnd)
				: text.substring(0, e.valueStart) + written(value) + text.substring(e.valueEnd)
		);
	}

	/** The names of a line as they are written there. */
	private String told(Entry e) {
		String s = text.substring(e.start, e.valueStart);
		return s.substring(0, s.lastIndexOf('=')).trim();
	}

	private Toml without(Entry e) {
		if (e.in == null) return new Toml(text.substring(0, e.lineStart) + text.substring(e.lineEnd));
		int i = 0;
		while (e.in.members.get(i)[0] != e.lineStart) i++;
		boolean last = i == e.in.members.size() - 1;
		int from = last && i > 0 ? e.in.members.get(i - 1)[1] : e.lineStart,
			to = last ? (i > 0 ? e.valueEnd : e.in.close) : e.in.members.get(i + 1)[0];
		return new Toml(text.substring(0, from) + text.substring(to));
	}

	private static String written(List<String> names) {
		StringBuilder b = new StringBuilder();
		for (String n : names) b.append(b.length() == 0 ? "" : ".").append(written(n));
		return b.toString();
	}

	private static String written(String name) {
		boolean plain = !name.isEmpty();
		for (int i = 0; i < name.length(); i++) plain &= bare(name.charAt(i));
		return plain ? name : quoted(name);
	}

	private static String written(Object v) {
		if (v instanceof String) return quoted((String) v);
		if (!(v instanceof List)) return v.toString();
		StringBuilder b = new StringBuilder("[");
		for (Object x : (List<?>) v) b.append(b.length() == 1 ? "" : ", ").append(written(x));
		return b.append(']').toString();
	}

	private static String quoted(String s) {
		StringBuilder b = new StringBuilder("\"");
		for (int i = 0; i < s.length(); i++) {
			char c = s.charAt(i);
			int known = ESCAPED.indexOf(c);
			if (known >= 0) b.append('\\').append(ESCAPES.charAt(known));
			else if (c < ' ' || c == 0x7f) b.append(String.format("\\u%04X", (int) c));
			else b.append(c);
		}
		return b.append('"').toString();
	}

	/** The names a text with dots leads to. */
	static List<String> path(String dotted) {
		return Arrays.asList(dotted.split("\\."));
	}
}

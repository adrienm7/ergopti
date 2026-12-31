// packages/features/hotstrings/src/android/engine/PersonalFile.java
package ergopti.hotstrings;

import java.util.ArrayList;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * The hotstrings a computer keeps in a TOML file, as reader.lua reads them: a line it leaves out alone is left out here,
 * and a file it refuses is refused whole. Both replay hotstring_reader_vectors.json and phone_exchange.cases.json.
 */
public final class PersonalFile {

	/** One hotstring as the file spells it. */
	public static final class Row {

		public final String trigger, output;
		/** The values written beside the output, by their name. */
		public final Map<String, Object> values;
		/** Its own priority, else that of its section, else that of the file, else that of what the user wrote. */
		public int priority;

		Row(String trigger, String output, Map<String, Object> values) {
			this.trigger = trigger;
			this.output = output;
			this.values = values;
		}

		public boolean is(String name) {
			return Boolean.TRUE.equals(values.get(name));
		}
	}

	/** A file read whole. */
	public static final class Read {

		/** The names of the sections, in the order the file asks for. */
		public final List<String> sections = new ArrayList<String>();
		/** The hotstrings, section after section. */
		public final List<Row> rows = new ArrayList<Row>();
		/** The numbers of the lines that say nothing readable. */
		public final List<Integer> unreadable = new ArrayList<Integer>();
		/** The names each section uses, hotstrings or not: none may come twice. */
		final Map<String, Set<String>> names = new LinkedHashMap<String, Set<String>>();
		/** The number of the last line each section writes. */
		final Map<String, Integer> ends = new LinkedHashMap<String, Integer>();
	}

	/** Why a file is refused whole. */
	public static final class Damaged extends Exception {

		Damaged(int line) {
			super(String.valueOf(line));
		}
	}

	/** A line left out alone. */
	private static final class Skipped extends Exception {}

	private static final String META = "_meta",
		SECTIONS = "sections",
		ORDER = "sections_order",
		PRIORITY = "priority";
	/** A line of the short form, « abbreviation = text »: a word, then its end, and nothing follows. */
	private static final String[] SHORT = { "is_word", "final_result" };

	private final Read read = new Read();
	private final Map<String, List<Row>> rows = new LinkedHashMap<String, List<Row>>();
	private final Map<String, Set<String>> claimed = read.names;
	private final Map<String, Integer> priorities = new LinkedHashMap<String, Integer>();
	private final Set<String> order = new LinkedHashSet<String>();
	private Integer whole;
	/** The line being read, and the first one of its value. */
	private int line, first;
	/** What the last header opened: a path of the file's own words, a section of hotstrings, or nothing known. */
	private List<String> path;
	private String section;

	/** The highest priority the schema of the files knows. */
	private final int most;

	private PersonalFile(int most) {
		this.most = most;
	}

	/**
	 * @param usual The priority of a hotstring that says none.
	 * @param most The highest priority.
	 * @throws Damaged When the file is not whole: nothing of it may be used.
	 */
	public static Read read(String text, int usual, int most) throws Damaged {
		PersonalFile f = new PersonalFile(most);
		f.lines(text);
		return f.done(usual);
	}

	private Damaged damaged() {
		return new Damaged(first);
	}

	/** A damaged text refuses the file, but one between apostrophes only its line, as older files have them. */
	private void malformed(String s, int at) throws Damaged, Skipped {
		if (at < s.length() && s.charAt(at) == '\'') throw new Skipped();
		throw damaged();
	}

	// ======= Lines =======

	private void lines(String text) throws Damaged {
		if (text.startsWith("\ufeff")) text = text.substring(1);
		LineScan open = new LineScan();
		StringBuilder value = null;
		for (String raw : text.replace("\r\n", "\n").replace('\r', '\n').split("\n", -1)) {
			line++;
			String s = raw.trim();
			if (value == null) {
				first = line;
				if (s.isEmpty() || s.charAt(0) == '#') continue;
				if (s.charAt(0) == '[') {
					header(s);
					continue;
				}
				int equals = LineScan.equals(s);
				if (equals < 0 || !open.over(s, equals + 1)) {
					content(s);
					continue;
				}
				// A sign in a comment assigns nothing, so nothing stays open.
				int comment = LineScan.comment(s);
				if (comment >= 0 && comment < equals) {
					open = new LineScan();
					content(s);
					continue;
				}
				value = new StringBuilder(open.code(s));
				continue;
			}
			boolean more = open.over(raw, 0);
			value.append('\n').append(open.code(raw));
			if (more) continue;
			String all = value.toString().trim();
			value = null;
			content(all);
		}
		if (value != null) throw damaged();
	}

	private void header(String s) throws Damaged {
		int comment = LineScan.comment(s);
		boolean list = s.startsWith("[[");
		if (comment >= 0) s = s.substring(0, comment).trim();
		else if (list && !named(s)) s = Keys.beforeComment(s);
		path = null;
		section = null;
		if (list) {
			// The names of the sections are older than the paths of TOML: they are taken as they are.
			if (!named(s)) throw damaged();
			section = s.substring(2, s.length() - 2);
		} else {
			path = Keys.header(s);
			if (path == null) throw damaged();
			String inside = s.substring(1, s.length() - 1);
			if (path.get(0).equals(META) || !Keys.bare(inside)) return;
			section = inside;
		}
		if (!rows.containsKey(section)) {
			rows.put(section, new ArrayList<Row>());
			claimed.put(section, new HashSet<String>());
		}
		read.ends.put(section, line);
	}

	private static boolean named(String s) {
		return s.length() >= 4 && s.startsWith("[[") && s.endsWith("]]");
	}

	private void content(String s) throws Damaged {
		if (section != null) read.ends.put(section, line);
		boolean said;
		try {
			said = section != null ? entry(s) || plain(s) : path != null && path.get(0).equals(META) && meta(s);
		} catch (Skipped e) {
			read.unreadable.add(first);
			return;
		}
		if (!said && Keys.damaged(s)) read.unreadable.add(first);
	}

	// ======= What the file says of itself =======

	private boolean meta(String s) throws Damaged, Skipped {
		int equals = LineScan.equals(s);
		if (path.size() == 1 && equals > 0 && s.substring(0, equals).trim().equals(ORDER)) {
			Cursor c = new Cursor(s, equals + 1);
			c.space();
			if (c.now() == '[') {
				List<String> names = c.texts(false);
				if (names == null) throw damaged();
				order.addAll(names);
				return true;
			}
		}
		Map.Entry<String, Object> said = pair(s);
		if (said == null) return false;
		if (said.getKey().equals(PRIORITY) && said.getValue() instanceof Raw) {
			Integer priority = ((Raw) said.getValue()).priority(most);
			if (priority != null && path.size() == 1) whole = priority;
			if (priority != null && path.size() == 3 && path.get(1).equals(SECTIONS)) priorities.put(path.get(2), priority);
		}
		return known(said);
	}

	/** Whether a value is one the computers read. */
	private static boolean known(Map.Entry<String, Object> said) {
		return said.getValue() != null && !(said.getValue() instanceof Raw && !((Raw) said.getValue()).number());
	}

	// ======= Entries =======

	private boolean entry(String s) throws Damaged, Skipped {
		boolean listed = order.contains(section);
		Cursor c = new Cursor(s, 0);
		String trigger;
		if (c.quoted()) {
			trigger = c.line();
			if (trigger == null) malformed(s, 0);
		} else if (listed) {
			trigger = c.name(true);
			if (trigger.isEmpty()) return false;
		} else return false;
		c.space();
		if (c.now() != '=') malformed(s, 0);
		c.at++;
		c.space();
		int at = c.at;
		Row row;
		if (listed && c.quoted()) {
			String output = c.text();
			if (output == null) malformed(s, at);
			c.space();
			if (c.now() != 0 && c.now() != '#') malformed(s, at);
			Map<String, Object> values = new LinkedHashMap<String, Object>();
			for (String name : SHORT) values.put(name, true);
			row = new Row(trigger, output, values);
		} else {
			if (c.now() != '{') return false;
			Map<String, Object> values = members(c, true);
			Object output = values.remove("output");
			if (output == null && !values.containsKey("action")) return false;
			row = new Row(trigger, output instanceof String ? (String) output : "", values);
		}
		if (!claimed.get(section).add(trigger)) throw damaged();
		rows.get(section).add(row);
		return true;
	}

	/** A line of a section that is no hotstring; its name is taken all the same. */
	private boolean plain(String s) throws Damaged, Skipped {
		Map.Entry<String, Object> said = pair(s);
		if (said == null) return false;
		if (!claimed.get(section).add(said.getKey())) throw damaged();
		return known(said);
	}

	/** « name = value », or null when the line is none. */
	private Map.Entry<String, Object> pair(String s) throws Damaged, Skipped {
		Cursor c = new Cursor(s, 0);
		boolean quoted = c.quoted();
		String name = quoted ? c.line() : c.name(true);
		if (name == null) malformed(s, 0);
		if (name.isEmpty()) return null;
		c.space();
		if (c.now() != '=') {
			if (quoted) malformed(s, 0);
			return null;
		}
		c.at++;
		c.space();
		return new java.util.AbstractMap.SimpleEntry<String, Object>(
			name,
			c.now() == '{' ? members(c, false) : value(c, " \t\n#")
		);
	}

	/** The values of a table on its line. A name written twice refuses the file. */
	private Map<String, Object> members(Cursor c, boolean strict) throws Damaged, Skipped {
		Map<String, Object> all = new LinkedHashMap<String, Object>();
		c.at++;
		while (true) {
			c.space();
			if (c.now() == ',') c.at++;
			c.space();
			String name = c.name(true);
			if (name.isEmpty()) return all;
			if (all.containsKey(name)) throw damaged();
			c.space();
			if (c.now() != '=') return all;
			c.at++;
			c.space();
			int at = c.at;
			boolean text = c.quoted();
			all.put(name, c.now() == '[' ? texts(c) : value(c, ",}"));
			// A text cut short by a stray quote would otherwise be kept, and what follows it lost.
			if (text && strict && !c.ends()) malformed(c.s, at);
		}
	}

	private List<String> texts(Cursor c) throws Damaged {
		List<String> texts = c.texts(true);
		if (texts == null) throw damaged();
		return texts;
	}

	private Object value(Cursor c, String stops) throws Damaged, Skipped {
		int at = c.at;
		if (c.quoted()) {
			String text = c.text();
			if (text == null) malformed(c.s, at);
			return text;
		}
		String raw = c.until(stops);
		return raw.equals("true") ? Boolean.TRUE : raw.equals("false") ? Boolean.FALSE : new Raw(raw);
	}

	/** A value that is no text, as it is written. */
	private static final class Raw {

		final String text;

		Raw(String text) {
			this.text = text;
		}

		boolean number() {
			return Keys.number(text);
		}

		/** A whole number of the range of priorities; any other is none, so that it never wins over every hotstring. */
		Integer priority(int most) {
			String digits = text.startsWith("+") ? text.substring(1) : text;
			int radix = digits.startsWith("0x") ? 16 : digits.startsWith("0o") ? 8 : digits.startsWith("0b") ? 2 : 10;
			if (radix != 10) digits = digits.substring(2);
			digits = digits.replace("_", "");
			if (digits.isEmpty() || Character.digit(digits.charAt(0), radix) < 0) return null;
			try {
				int n = Integer.parseInt(digits, radix);
				return n <= most ? n : null;
			} catch (NumberFormatException e) {
				// Not a whole number, or far above the range.
				return null;
			}
		}
	}

	private Read done(int usual) {
		order.retainAll(rows.keySet());
		order.addAll(rows.keySet());
		read.sections.addAll(order);
		for (String name : order) for (Row row : rows.get(name)) {
			Object own = row.values.get(PRIORITY);
			Integer said = own instanceof Raw ? ((Raw) own).priority(most) : null;
			if (said == null) said = priorities.get(name);
			if (said == null) said = whole;
			row.priority = said == null ? usual : said;
			read.rows.add(row);
		}
		return read;
	}
}

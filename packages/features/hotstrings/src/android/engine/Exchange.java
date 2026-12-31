// packages/features/hotstrings/src/android/engine/Exchange.java
package ergopti.hotstrings;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/** What a phone takes from the personal hotstrings of a computer, and gives back to it. */
public final class Exchange {

	/** How a hotstring is recognized: the same numbers as in the files of the shipped ones. */
	public static final int WORD = 1 << 0,
		AUTO = 1 << 1,
		FOLD = 1 << 2,
		STRICT = 1 << 3,
		FINAL = 1 << 4;

	private static final String MAGIC = "★";

	/** A hotstring a phone can write. */
	public static final class Entry {

		public final String trigger, output;
		public final int flags;

		public Entry(String trigger, String output, int flags) {
			this.trigger = trigger;
			this.output = output;
			this.flags = flags;
		}

		/** One the user writes on the phone: a word, which does not wait for its end when it closes with the magic key. */
		public Entry(String trigger, String output) {
			this(trigger, output, trigger.endsWith(MAGIC) ? WORD | AUTO : WORD);
		}

		public boolean isFinal() {
			return (flags & FINAL) != 0;
		}

		/**
		 * The same once the user changed it; one that is not renamed keeps how it goes. The spaces around what was given go,
		 * unless they were there before.
		 * @return Null when a text is missing.
		 */
		public Entry changed(String givenTrigger, String givenOutput, boolean isFinal) {
			String trigger = givenTrigger.equals(this.trigger) ? givenTrigger : givenTrigger.trim(),
				output = givenOutput.equals(this.output) ? givenOutput : givenOutput.trim();
			if (trigger.isEmpty() || output.isEmpty()) return null;
			int way = trigger.equals(this.trigger)
				? flags
				: (flags & (FOLD | STRICT)) | new Entry(trigger, output).flags;
			return new Entry(trigger, output, isFinal ? way | FINAL : way & ~FINAL);
		}
	}

	/** Why a phone leaves something of the file. */
	public enum Why {
		/** It runs an action of the computer, or one of its workflows. */
		ACTION,
		/** It presses a key that writes nothing. */
		KEY,
		/** Its text is worked out when it is written, or chosen among several. */
		TEMPLATE,
		/** It is turned off on the computer. */
		OFF,
		/** Its text is empty. */
		EMPTY,
		/** Another one of the file has the same abbreviation, and wins. */
		TWICE,
		/** The line says nothing readable. */
		LINE
	}

	/** What a phone leaves, named to the user: an abbreviation, or the number of a line. */
	public static final class Left {

		public final String name;
		public final Why why;

		Left(String name, Why why) {
			this.name = name;
			this.why = why;
		}
	}

	public final List<Entry> entries = new ArrayList<Entry>();
	public final List<Left> left = new ArrayList<Left>();

	private Exchange() {}

	/**
	 * Reads the file of a computer whole.
	 *
	 * @param usual The priority of a hotstring that says none.
	 * @param most The highest priority.
	 * @throws PersonalFile.Damaged When the file is not whole: nothing may change.
	 */
	public static Exchange read(String text, int usual, int most, Outputs outputs) throws PersonalFile.Damaged {
		PersonalFile.Read file = PersonalFile.read(text, usual, most);
		Exchange e = new Exchange();
		Map<String, PersonalFile.Row> kept = new LinkedHashMap<String, PersonalFile.Row>();
		for (PersonalFile.Row row : file.rows) {
			Why why = why(row, outputs);
			PersonalFile.Row other = why == null ? kept.get(row.trigger) : null;
			// At equal priorities the first one wins, as when it is typed on the computer.
			if (why == null && other != null) why = Why.TWICE;
			if (why == Why.TWICE && other.priority < row.priority) kept.put(row.trigger, row);
			if (why == null) kept.put(row.trigger, row);
			else e.left.add(new Left(row.trigger, why));
		}
		for (PersonalFile.Row row : kept.values()) e.entries.add(
			new Entry(row.trigger, outputs.typed(row.output), flags(row))
		);
		for (int line : file.unreadable) e.left.add(new Left(String.valueOf(line), Why.LINE));
		return e;
	}

	private static Why why(PersonalFile.Row row, Outputs outputs) {
		if (Boolean.FALSE.equals(row.values.get("enabled"))) return Why.OFF;
		if (row.values.containsKey("action")) return Why.ACTION;
		if (row.values.containsKey("alternatives") || row.values.containsKey("pick")) return Why.TEMPLATE;
		// Without a brace, a template is the text itself.
		if (row.is("template") && (row.output.indexOf('{') >= 0 || row.output.indexOf('}') >= 0)) return Why.TEMPLATE;
		if (row.output.isEmpty() || row.trigger.isEmpty()) return Why.EMPTY;
		return outputs.typed(row.output) == null ? Why.KEY : null;
	}

	private static int flags(PersonalFile.Row row) {
		return (
			(row.is("is_word") ? WORD : 0) |
			(row.is("auto_expand") ? AUTO : 0) |
			(row.is("is_case_sensitive_strict") ? STRICT : row.is("is_case_sensitive") ? FOLD : 0) |
			(row.is("final_result") ? FINAL : 0)
		);
	}

	/**
	 * Writes a file the computers read.
	 *
	 * @param header What opens the file: the section the computer puts them in.
	 */
	public static String write(List<Entry> entries, String header) {
		StringBuilder b = new StringBuilder(header);
		for (Entry e : entries) {
			b.append(quoted(e.trigger)).append(" = { output = ").append(quoted(Outputs.written(e.output)));
			flag(b, "is_word", e.flags & WORD);
			flag(b, "auto_expand", e.flags & AUTO);
			flag(b, "is_case_sensitive", e.flags & (FOLD | STRICT));
			flag(b, "final_result", e.flags & FINAL);
			flag(b, "is_case_sensitive_strict", e.flags & STRICT);
			b.append(" }\n");
		}
		return b.toString();
	}

	/**
	 * Adds a hotstring to a file of a computer: one line at the end of its first section, and every other sign stays.
	 *
	 * @param header What opens a new file; its last line opens the section of a file that has none.
	 * @return The file then, or null when it already uses the abbreviation, even turned off.
	 * @throws PersonalFile.Damaged When the file is not whole: nothing may be added to it.
	 */
	public static String add(String text, Entry e, String header, int most) throws PersonalFile.Damaged {
		PersonalFile.Read file = PersonalFile.read(text, 0, most);
		for (Set<String> names : file.names.values()) if (names.contains(e.trigger)) return null;
		String end = text.contains("\r\n") ? "\r\n" : "\n",
			line = write(java.util.Collections.singletonList(e), "").replace("\n", end);
		if (text.trim().isEmpty()) return write(java.util.Collections.singletonList(e), header);
		if (file.sections.isEmpty()) {
			String section = header.substring(header.trim().lastIndexOf('\n') + 1).trim();
			return ended(text, end) + end + section + end + line;
		}
		int at = after(text, file.ends.get(file.sections.get(0)));
		return ended(text.substring(0, at), end) + line + text.substring(at);
	}

	private static String ended(String text, String end) {
		return text.endsWith("\n") || text.endsWith("\r") ? text : text + end;
	}

	/** Where the line after this one begins. */
	private static int after(String text, int line) {
		int at = 0;
		for (; line > 0 && at < text.length(); at++) {
			boolean isPair = text.startsWith("\r\n", at);
			if (text.charAt(at) == '\n' || text.charAt(at) == '\r') line--;
			if (isPair) at++;
		}
		return at;
	}

	private static void flag(StringBuilder b, String name, int bits) {
		b.append(", ").append(name).append(" = ").append(bits != 0);
	}

	private static String quoted(String s) {
		StringBuilder b = new StringBuilder("\"");
		for (int i = 0; i < s.length(); i++) {
			char c = s.charAt(i);
			if (c == '"' || c == '\\') b.append('\\').append(c);
			else if (c == '\n') b.append("\\n");
			else if (c == '\t') b.append("\\t");
			else if (c < ' ' || c == 0x7f) b.append(String.format("\\u%04X", (int) c));
			else b.append(c);
		}
		return b.append('"').toString();
	}
}

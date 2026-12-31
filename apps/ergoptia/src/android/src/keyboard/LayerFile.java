package keyboard;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashMap;
import java.util.HashSet;
import java.util.IdentityHashMap;
import java.util.Iterator;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import java.util.TreeSet;
import org.json.JSONObject;

/**
 * A layer file of the computers (layers.toml): what each physical key does while a layer is held. It reads the
 * same files and refuses the same ones as the loaders of the computers, which replay the same cases.
 */
final class LayerFile {

	/** What a key of a layer does. */
	static final class Binding {

		/** The action by its name, or null for a count or for keys written as they are. */
		final String action;
		/** How many times the next action runs, or 0. */
		final int count;
		/** The keys to send, each « modifier+modifier+Key »; none for a count or for an action the system makes. */
		final List<String> chords;
		/** The way every loader writes it: « keystroke:ctrl+End@repeat », « call:… », « repeat_count:3 » or « none ». */
		final String form;
		/** The value as the file has it. */
		String written;

		private Binding(String action, int count, List<String> chords, String form) {
			this.action = action;
			this.count = count;
			this.chords = chords;
			this.form = form;
		}
	}

	/** Why the text is no layer file. */
	@SuppressWarnings("serial")
	private static final class Refused extends Exception {

		Refused(String why) {
			super(why, null, false, false);
		}
	}

	@SuppressWarnings("serial")
	private static final class Failure extends Exception {

		final String reason;

		Failure(String code, String reason) {
			super(code, null, false, false);
			this.reason = reason;
		}
	}

	static final String KEYS = "keystroke:";
	private static final String META = "_meta",
		VERSION = "schema_version",
		LAYERS = "layers",
		EVERY = "all",
		CALL = "call:",
		COUNT = "repeat_count:",
		NOTHING = "none",
		PRIMARY = "primary",
		TYPE = "invalid_value_type",
		FIELD = "unknown_field",
		ABSENT = "unavailable_on_os";
	private static final Map<String, Integer> ACTIONS = places(Shared.LayerVocabulary.ACTIONS_ID),
		KEYBOARD = places(Shared.LayerVocabulary.KEYS_CODE);

	/** « code|layer|section|key|reason » for each thing refused, in the words every loader uses. */
	final List<String> errors = new ArrayList<String>();
	final Map<String, Map<String, Binding>> layers = new TreeMap<String, Map<String, Binding>>();
	/** The system whose entries the file is read for, by its place in the vocabulary. */
	private final int system;
	/** The tables as they were read, for the next file; null when the text is no layer file. */
	private Map<String, Object> read = new LinkedHashMap<String, Object>();

	/** Reads a file for one of the systems of the vocabulary; null is a file that is not there. */
	LayerFile(String text, String platform) {
		system = systemOf(platform);
		if (text == null) return;
		try {
			read(new Reader(text).all);
		} catch (Refused e) {
			refuse("toml_invalid");
			read = null;
		}
	}

	/** Reads the same tables from an object, as a layout that carries its own layer holds them. */
	LayerFile(JSONObject tables, String platform) {
		system = systemOf(platform);
		read(tables(tables));
	}

	private static int systemOf(String platform) {
		int at = Arrays.asList(Shared.LayerVocabulary.PLATFORMS).indexOf(platform);
		if (at < 0) throw new IllegalArgumentException(platform);
		return at;
	}

	private static Map<String, Object> tables(JSONObject o) {
		Map<String, Object> all = new LinkedHashMap<String, Object>();
		for (Iterator<String> i = o.keys(); i.hasNext(); ) {
			String key = i.next();
			Object value = o.opt(key);
			all.put(key, value instanceof JSONObject ? tables((JSONObject) value) : value);
		}
		return all;
	}

	private void read(Map<String, Object> all) {
		read = all;
		if (all.isEmpty()) return;
		Object meta = all.get(META),
			version = meta instanceof Map ? table(meta).get(VERSION) : null;
		if (version == null) {
			refuse("schema_version_missing");
			read = null;
			return;
		}
		if (!(version instanceof Number) || ((Number) version).doubleValue() != Shared.LayerVocabulary.VERSION) {
			refuse("schema_version_unsupported");
			read = null;
			return;
		}
		for (String key : table(meta).keySet()) if (!key.equals(VERSION)) refuse(FIELD, "", META, key, "");
		for (String key : all.keySet()) if (!key.equals(META) && !key.equals(LAYERS)) refuse(FIELD, "", "", key, "");
		Object found = all.get(LAYERS);
		if (found != null && !(found instanceof Map)) {
			refuse(TYPE, "", "", LAYERS, "");
			read = null;
			return;
		}
		if (found != null) for (Map.Entry<String, Object> e : table(found).entrySet()) layer(e.getKey(), e.getValue());
	}

	/** Whether changing a key may write the file again: one that no loader reads is left as it is. */
	boolean isWritable() {
		return read != null;
	}

	/**
	 * The file with other keys, written as the layer editor of the computers writes it. A change holds for the system
	 * read here and leaves the others as they were; null gives a key its usual work back.
	 */
	String changed(String layer, Map<String, String> keys) {
		if (!isWritable()) throw new IllegalStateException("no layer file: " + errors);
		Map<String, Map<String, Map<String, Object>>> all = copy();
		Map<String, Map<String, Object>> sections = all.get(layer);
		if (sections == null) all.put(layer, (sections = new TreeMap<String, Map<String, Object>>()));
		String own = Shared.LayerVocabulary.PLATFORMS[system];
		for (Map.Entry<String, String> e : keys.entrySet()) {
			String key = e.getKey(),
				value = e.getValue();
			Map<String, Object> every = made(sections, EVERY);
			made(sections, own).remove(key);
			if (value != null) {
				if (!value.equals(every.get(key))) made(sections, own).put(key, value);
				continue;
			}
			Object shared = every.remove(key);
			if (shared == null) continue;
			for (String other : Shared.LayerVocabulary.PLATFORMS)
				if (!other.equals(own) && !made(sections, other).containsKey(key)) made(sections, other).put(key, shared);
		}
		return written(all);
	}

	private static Map<String, Object> made(Map<String, Map<String, Object>> sections, String name) {
		Map<String, Object> table = sections.get(name);
		if (table == null) sections.put(name, (table = new HashMap<String, Object>()));
		return table;
	}

	/** Every layer by its sections, those that are no table left out. */
	private Map<String, Map<String, Map<String, Object>>> copy() {
		Map<String, Map<String, Map<String, Object>>> all = new TreeMap<String, Map<String, Map<String, Object>>>();
		Object found = read.get(LAYERS);
		if (found == null) return all;
		for (Map.Entry<String, Object> layer : table(found).entrySet()) {
			if (!(layer.getValue() instanceof Map)) continue;
			Map<String, Map<String, Object>> sections = new TreeMap<String, Map<String, Object>>();
			for (Map.Entry<String, Object> e : table(layer.getValue()).entrySet())
				if (e.getValue() instanceof Map) sections.put(e.getKey(), new HashMap<String, Object>(table(e.getValue())));
			all.put(layer.getKey(), sections);
		}
		return all;
	}

	private String written(Map<String, Map<String, Map<String, Object>>> all) {
		StringBuilder b = new StringBuilder();
		for (String line : Shared.Navigation.HEADING) b.append("# ").append(line).append('\n');
		b.append("\n[").append(META).append("]\n").append(VERSION).append(" = ").append(Shared.LayerVocabulary.VERSION);
		Object meta = read.get(META);
		// What the file says of itself, its name for one, stays.
		if (meta != null) for (Map.Entry<String, Object> e : table(meta).entrySet())
			if (!e.getKey().equals(VERSION) && !(e.getValue() instanceof Map)) b.append('\n')
				.append(quoted(e.getKey()))
				.append(" = ")
				.append(value(e.getValue()));
		b.append('\n');
		List<String> layers = new ArrayList<String>(all.keySet());
		// The layer a held key opens comes first.
		if (layers.remove(Shared.Navigation.LAYER)) layers.add(0, Shared.Navigation.LAYER);
		for (String layer : layers) {
			Map<String, Map<String, Object>> sections = all.get(layer);
			for (String name : first(sections.keySet(), EVERY, Shared.LayerVocabulary.PLATFORMS)) {
				Map<String, Object> keys = sections.get(name);
				if (keys.isEmpty()) continue;
				b.append("\n[").append(LAYERS).append('.').append(layer).append('.').append(name).append("]\n");
				for (String key : first(keys.keySet(), null, Shared.LayerVocabulary.KEYS_CODE))
					b.append(quoted(key))
						.append(" = ")
						.append(value(keys.get(key)))
						.append('\n');
			}
		}
		return b.toString();
	}

	/** Names in the order of a list, then the others by name. */
	private static List<String> first(Set<String> names, String before, String[] order) {
		List<String> all = new ArrayList<String>();
		if (before != null && names.contains(before)) all.add(before);
		for (String name : order) if (names.contains(name)) all.add(name);
		for (String name : new TreeSet<String>(names)) if (!all.contains(name)) all.add(name);
		return all;
	}

	private static String value(Object value) {
		if (value instanceof String) return quoted((String) value);
		if (!(value instanceof Double)) return String.valueOf(value);
		double number = (Double) value;
		return number == Math.rint(number) && Math.abs(number) < Long.MAX_VALUE ? "" + (long) number : "" + number;
	}

	private static String quoted(String text) {
		StringBuilder b = new StringBuilder("\"");
		for (char c : text.toCharArray()) {
			if (c == '"' || c == '\\') b.append('\\').append(c);
			else if (c < ' ' || c == 0x7f) b.append(String.format(Locale.ROOT, "\\u%04X", (int) c));
			else b.append(c);
		}
		return b.append('"').toString();
	}

	@SuppressWarnings("unchecked")
	private static Map<String, Object> table(Object value) {
		return (Map<String, Object>) value;
	}

	/** The whole file is refused. */
	private void refuse(String code) {
		refuse(code, "", "", "", "");
	}

	private void refuse(String code, String layer, String section, String key, String reason) {
		errors.add(code + "|" + layer + "|" + section + "|" + key + "|" + reason);
	}

	private void layer(String id, Object value) {
		if (!isName(id)) {
			refuse("invalid_layer_id", id, "", "", "");
			return;
		}
		if (!(value instanceof Map)) {
			refuse(TYPE, id, "", "", "");
			return;
		}
		Map<String, Object> sections = table(value);
		for (Map.Entry<String, Object> e : sections.entrySet()) {
			String section = e.getKey();
			if (!section.equals(EVERY) && !Arrays.asList(Shared.LayerVocabulary.PLATFORMS).contains(section)) refuse(
				"unknown_layer_section",
				id,
				section,
				"",
				""
			);
			else if (!(e.getValue() instanceof Map)) refuse(TYPE, id, section, "", "");
			else for (Map.Entry<String, Object> key : table(e.getValue()).entrySet()) {
				if (!KEYBOARD.containsKey(key.getKey())) {
					refuse("unknown_key", id, section, key.getKey(), "");
					continue;
				}
				// Read even for another system: a mistake there is said on every one.
				try {
					check(key.getValue());
				} catch (Failure f) {
					refuse(f.getMessage(), id, section, key.getKey(), "");
				}
			}
		}
		Map<String, Binding> keys = new TreeMap<String, Binding>();
		String own = Shared.LayerVocabulary.PLATFORMS[system];
		// The entry of the system replaces the one of all, even refused: it never falls back in silence.
		Map<String, Object> every = section(sections, EVERY),
			mine = section(sections, own);
		for (Map.Entry<String, Object> e : every.entrySet())
			if (!mine.containsKey(e.getKey())) bind(keys, id, EVERY, e.getKey(), e.getValue());
		for (Map.Entry<String, Object> e : mine.entrySet()) bind(keys, id, own, e.getKey(), e.getValue());
		layers.put(id, keys);
	}

	private static Map<String, Object> section(Map<String, Object> sections, String name) {
		Object found = sections.get(name);
		return found instanceof Map ? table(found) : new HashMap<String, Object>();
	}

	private void bind(Map<String, Binding> keys, String layer, String section, String key, Object value) {
		if (!KEYBOARD.containsKey(key)) return;
		try {
			check(value);
		} catch (Failure f) {
			return;
		}
		try {
			Binding b = read((String) value);
			b.written = (String) value;
			keys.put(key, b);
		} catch (Failure f) {
			refuse(f.getMessage(), layer, section, key, f.reason);
		}
	}

	/** Refuses what no system could read. */
	private static void check(Object value) throws Failure {
		if (!(value instanceof String)) throw new Failure(TYPE, "");
		String what = (String) value;
		if (what.startsWith(COUNT)) {
			String n = what.substring(COUNT.length());
			// Longer than an int only by zeros or past the most: the digits are counted once those are gone.
			String kept = n.replaceFirst("^0+", "");
			boolean fits = n.matches("[0-9]+") && kept.length() <= String.valueOf(Shared.LayerVocabulary.COUNT_MAX).length();
			int times = !fits || kept.isEmpty() ? 0 : Integer.parseInt(kept);
			if (times < Shared.LayerVocabulary.COUNT_MIN || times > Shared.LayerVocabulary.COUNT_MAX) throw new Failure(
				"invalid_parameter",
				""
			);
		} else if (what.startsWith(KEYS)) {
			if (!areChords(what.substring(KEYS.length()))) throw new Failure("invalid_keystroke", "");
		} else if (!ACTIONS.containsKey(what) && !what.startsWith(Shared.Navigation.PHONE)) throw new Failure(
			"unknown_action",
			""
		);
	}

	private static boolean areChords(String text) {
		for (String chord : text.split(",", -1)) {
			String[] parts = chord.split("\\+", -1);
			Integer key = KEYBOARD.get(parts[parts.length - 1]);
			if (key == null || !Shared.LayerVocabulary.KEYS_TYPED[key]) return false;
			Set<String> seen = new HashSet<String>();
			for (int i = 0; i < parts.length - 1; i++) {
				boolean known = parts[i].equals(PRIMARY) || Arrays.asList(Shared.LayerVocabulary.ORDER).contains(parts[i]);
				if (!known || !seen.add(parts[i])) return false;
			}
		}
		return true;
	}

	/** What a checked value does on the system. */
	private Binding read(String what) throws Failure {
		if (what.startsWith(COUNT)) {
			int times = Integer.parseInt(what.substring(COUNT.length()));
			return new Binding(null, times, new ArrayList<String>(), COUNT + times);
		}
		if (what.startsWith(KEYS)) {
			List<String> chords = chords(what.substring(KEYS.length()));
			return new Binding(null, 0, chords, KEYS + join(chords));
		}
		// An action only the phones have: a computer leaves the key alone and says so.
		if (what.startsWith(Shared.Navigation.PHONE)) return new Binding(what, 0, new ArrayList<String>(), what);
		int at = ACTIONS.get(what);
		String does = Shared.LayerVocabulary.ACTIONS_DOES[at][system];
		if (does.isEmpty()) throw new Failure(ABSENT, Shared.LayerVocabulary.ACTIONS_REASON[at]);
		String again = Shared.LayerVocabulary.ACTIONS_REPEATS[at] ? "@repeat" : "";
		if (does.equals(NOTHING)) return new Binding(what, 0, new ArrayList<String>(), NOTHING);
		if (does.startsWith(CALL)) return new Binding(what, 0, new ArrayList<String>(), does + again);
		List<String> chords = chords(does.substring(KEYS.length()));
		return new Binding(what, 0, chords, KEYS + join(chords) + again);
	}

	/** The chords with the modifiers of the system, in the order of the vocabulary. */
	private List<String> chords(String text) throws Failure {
		List<String> all = new ArrayList<String>();
		for (String chord : text.split(",")) {
			List<String> parts = new ArrayList<String>(Arrays.asList(chord.split("\\+")));
			String key = parts.remove(parts.size() - 1);
			if (parts.remove(PRIMARY)) parts.add(Shared.LayerVocabulary.PRIMARY[system]);
			for (int i = 0; i < Shared.LayerVocabulary.LIMITED_ID.length; i++) if (
				parts.contains(Shared.LayerVocabulary.LIMITED_ID[i]) &&
				!Arrays.asList(Shared.LayerVocabulary.LIMITED_PLATFORMS[i]).contains(Shared.LayerVocabulary.PLATFORMS[system])
			) throw new Failure(ABSENT, Shared.LayerVocabulary.LIMITED_REASON[i]);
			StringBuilder b = new StringBuilder();
			for (String modifier : Shared.LayerVocabulary.ORDER) if (parts.contains(modifier)) b.append(modifier).append('+');
			all.add(b.append(key).toString());
		}
		return all;
	}

	static String join(List<String> parts) {
		StringBuilder b = new StringBuilder();
		for (String part : parts) b.append(b.length() > 0 ? "," : "").append(part);
		return b.toString();
	}

	private static Map<String, Integer> places(String[] names) {
		Map<String, Integer> all = new HashMap<String, Integer>();
		for (int i = 0; i < names.length; i++) all.put(names[i], i);
		return all;
	}

	/** A name of a layer: small letters, digits and « _ », a letter first. */
	static boolean isName(String id) {
		return id.matches("[a-z][a-z0-9_]*");
	}

	/** The lines of the file: the part of TOML that every loader reads (layer_actions.toml, « File format »). */
	private static final class Reader {

		final Map<String, Object> all = new LinkedHashMap<String, Object>();
		/** The tables a header named: a second header of the same is a mistake. */
		private final Set<Map<String, Object>> named = Collections.newSetFromMap(
			new IdentityHashMap<Map<String, Object>, Boolean>()
		);
		private String line;
		private int at;

		Reader(String text) throws Refused {
			Map<String, Object> table = all;
			for (String raw : (text.startsWith("\ufeff") ? text.substring(1) : text).split("\n", -1)) {
				line = raw.endsWith("\r") ? raw.substring(0, raw.length() - 1) : raw;
				for (int i = 0; i < line.length(); i++) {
					char c = line.charAt(i);
					if ((c < ' ' && c != '\t') || c == 0x7f) throw new Refused("a control character");
				}
				at = 0;
				if (isOver()) continue;
				if (take('[')) {
					table = header();
					continue;
				}
				String key = key();
				blank();
				if (!take('=')) throw new Refused("no value");
				blank();
				Object value = value();
				if (!isOver()) throw new Refused("more after the value");
				if (table.containsKey(key)) throw new Refused("a key named twice");
				table.put(key, value);
			}
		}

		private Map<String, Object> header() throws Refused {
			Map<String, Object> table = all;
			for (;;) {
				blank();
				String name = bare();
				blank();
				boolean last = take(']');
				if (!last && !take('.')) throw new Refused("a header");
				Object next = table.get(name);
				if (next == null) table.put(name, (next = new LinkedHashMap<String, Object>()));
				if (!(next instanceof Map)) throw new Refused("a value is no table");
				table = table(next);
				if (!last) continue;
				if (!isOver() || !named.add(table)) throw new Refused("a table named twice");
				return table;
			}
		}

		private void blank() {
			while (at < line.length() && (line.charAt(at) == ' ' || line.charAt(at) == '\t')) at++;
		}

		/** Whether only blanks and a comment are left. */
		private boolean isOver() {
			blank();
			return at == line.length() || line.charAt(at) == '#';
		}

		private boolean take(char c) {
			boolean is = at < line.length() && line.charAt(at) == c;
			if (is) at++;
			return is;
		}

		private String key() throws Refused {
			return take('"') ? quoted() : take('\'') ? literal() : bare();
		}

		private String bare() throws Refused {
			int from = at;
			while (at < line.length() && isBare(line.charAt(at))) at++;
			if (at == from) throw new Refused("no name");
			return line.substring(from, at);
		}

		private static boolean isBare(char c) {
			return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-';
		}

		private String literal() throws Refused {
			int end = line.indexOf('\'', at);
			if (end < 0) throw new Refused("an open text");
			String text = line.substring(at, end);
			at = end + 1;
			return text;
		}

		private String quoted() throws Refused {
			StringBuilder b = new StringBuilder();
			while (at < line.length()) {
				char c = line.charAt(at++);
				if (c == '"') return b.toString();
				if (c != '\\') {
					b.append(c);
					continue;
				}
				char kind = at < line.length() ? line.charAt(at++) : ' ';
				int plain = "btnfr\"\\".indexOf(kind);
				if (plain >= 0) b.append("\b\t\n\f\r\"\\".charAt(plain));
				else b.appendCodePoint(sign(kind == 'u' ? 4 : kind == 'U' ? 8 : 0));
			}
			throw new Refused("an open text");
		}

		private int sign(int digits) throws Refused {
			int code = 0,
				end = at + digits;
			if (digits == 0 || end > line.length()) throw new Refused("an escape");
			for (; at < end; at++) {
				int digit = Character.digit(line.charAt(at), 16);
				// More than six digits that count go past the last sign there is.
				if (digit < 0 || line.charAt(at) > 'f' || code > Character.MAX_CODE_POINT) throw new Refused("an escape");
				code = code * 16 + digit;
			}
			boolean half = code >= Character.MIN_SURROGATE && code <= Character.MAX_SURROGATE;
			if (code == 0 || code > Character.MAX_CODE_POINT || half) throw new Refused("an escape");
			return code;
		}

		/** A text, true, false or a number. */
		private Object value() throws Refused {
			if (take('"')) return quoted();
			if (take('\'')) return literal();
			int from = at;
			while (at < line.length() && " \t#".indexOf(line.charAt(at)) < 0) at++;
			String word = line.substring(from, at);
			if (word.equals("true") || word.equals("false")) return word.equals("true");
			if (word.matches("[+-]?(0|[1-9](_?[0-9])*)")) {
				String number = word.replace("_", "");
				if (number.replaceFirst("^[+-]", "").length() > Shared.LayerVocabulary.DIGITS) throw new Refused("too long");
				return Double.valueOf(number);
			}
			if (word.matches("[+-]?(0|[1-9][0-9]*)(\\.[0-9]+)?([eE][+-]?[0-9]+)?")) return Double.valueOf(word);
			throw new Refused("no value");
		}
	}
}

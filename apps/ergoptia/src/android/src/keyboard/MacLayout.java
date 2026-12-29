package keyboard;

import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeSet;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * A macOS .keylayout file as every system reads it: the canonical form of the shared reader (keylayout.lua, schema 1),
 * tag by tag as the shared one does, so that the same file gives the same keys on a phone and on a computer, or is
 * refused by both. The first of two elements with one name wins, but for the base of a map and a repeated modifierMap.
 */
final class MacLayout {

	/** The modifiers of a map, whatever their side: those that must be held, and those that may. */
	static final class Held {

		final Set<String> required = new TreeSet<String>(),
			optional = new TreeSet<String>();

		/** Whether exactly these are the ones held. */
		boolean fits(Set<String> pressed) {
			if (!pressed.containsAll(required)) return false;
			for (String one : pressed) if (!required.contains(one) && !optional.contains(one)) return false;
			return true;
		}
	}

	/** A map chosen by any of these modifiers. */
	static final class Select {

		final long index;
		final List<Held> modifiers = new ArrayList<Held>();

		Select(long index) {
			this.index = index;
		}
	}

	private static final class Modifiers {

		final long usual;
		final List<Select> selects = new ArrayList<Select>();

		Modifiers(long usual) {
			this.usual = usual;
		}
	}

	/** What a key writes, or the action it runs: one of the two. */
	static final class Key {

		final String output, action;

		Key(String output, String action) {
			this.output = output;
			this.action = action;
		}
	}

	static final class KeyMap {

		/** The map that has the keys this one lacks: its set, or null, and its number there. */
		String baseSet;
		long baseIndex;
		final Map<Long, Key> keys = new LinkedHashMap<Long, Key>();
	}

	/** What an action writes in one state, and the state it leaves; null for either it does not do. */
	static final class When {

		final String output, next;

		When(String output, String next) {
			this.output = output;
			this.next = next;
		}
	}

	/** The state where no dead key waits. */
	static final String NEUTRAL = "none";
	/** A layout may borrow a map that borrows another; two that borrow from each other end here. */
	private static final int DEEPEST = 8;

	String name = "";
	String mapSet;
	long defaultIndex;
	List<Select> selects;
	final Map<String, Map<Long, KeyMap>> sets = new LinkedHashMap<String, Map<Long, KeyMap>>();
	final Map<String, Map<String, When>> actions = new LinkedHashMap<String, Map<String, When>>();
	final Map<String, String> terminators = new LinkedHashMap<String, String>();

	private MacLayout() {}

	// ----- What a conversion asks -----

	/** The map that these modifiers choose. */
	long map(Set<String> pressed) {
		for (Select s : selects) for (Held h : s.modifiers) if (h.fits(pressed)) return s.index;
		return defaultIndex;
	}

	/** The key of a map, or of those it borrows from; null for none. */
	Key key(long index, long code) {
		String set = mapSet;
		for (int hops = 0; hops < DEEPEST && set != null; hops++) {
			Map<Long, KeyMap> maps = sets.get(set);
			KeyMap m = maps == null ? null : maps.get(index);
			if (m == null) return null;
			Key k = m.keys.get(code);
			if (k != null) return k;
			set = m.baseSet;
			index = m.baseIndex;
		}
		return null;
	}

	// ----- The tags -----

	/** The blanks of a file; what Java and Android each call one differs beyond these. */
	private static final String BLANK = "[ \\t\\n\\u000b\\f\\r]";
	private static final Pattern NAME = Pattern.compile("</?([A-Za-z][A-Za-z0-9]*)"),
		ATTRIBUTE = Pattern.compile(BLANK + "+([A-Za-z_:][A-Za-z0-9_:.-]*)" + BLANK + "*=" + BLANK + "*([\"'])"),
		END = Pattern.compile(BLANK + "*(/?)>"),
		KNOWN = Pattern.compile(
			"</?(?:keyboard|layouts?|modifierMap|keyMapSelect|modifier|keyMapSet|keyMap|key|actions?|when|terminators)" +
				"(?:[/>]|" +
				BLANK +
				")"
		),
		ENTITY = Pattern.compile("&(?:#x([0-9A-Fa-f]+)|#([0-9]+)|([a-z]+));"),
		NUMBER = Pattern.compile(BLANK + "*([+-]?)(0[xX])?([0-9A-Fa-f]+)" + BLANK + "*");

	private static final class Tag {

		boolean closes, whole;
		String name;
		final Map<String, String> attributes = new HashMap<String, String>();
		int end;

		String at(String attribute) {
			return attributes.get(attribute);
		}

		String at(String attribute, String usual) {
			String v = attributes.get(attribute);
			return v == null ? usual : v;
		}

		/** The identity of an element that must have one. */
		String id() throws IOException {
			if (at("id") == null) throw wrong(name + " sans identifiant");
			return at("id");
		}

		long number(String attribute) throws IOException {
			String v = at(attribute);
			Matcher m = v == null ? null : NUMBER.matcher(v);
			if (m != null && m.matches()) try {
				return Long.parseLong(m.group(1) + m.group(3), m.group(2) == null ? 10 : 16);
			} catch (NumberFormatException e) {
				// Too large, or the letters of a number that is not in base sixteen: said below.
			}
			throw wrong("nombre attendu pour " + attribute + " de " + name);
		}
	}

	private static IOException wrong(String why) {
		return new IOException("Fichier illisible : " + why);
	}

	/** The tag that begins there, or null when what stands there is none. */
	private static Tag tag(String s, int from) throws IOException {
		Matcher m = NAME.matcher(s).region(from, s.length());
		if (!m.lookingAt()) return null;
		Tag t = new Tag();
		t.name = m.group(1);
		t.closes = s.charAt(from + 1) == '/';
		int at = m.end();
		m.usePattern(ATTRIBUTE);
		while (m.region(at, s.length()).lookingAt()) {
			int to = s.indexOf(m.group(2), m.end());
			if (to < 0) break;
			t.attributes.put(m.group(1), text(s.substring(m.end(), to)));
			at = to + 1;
		}
		if (!m.usePattern(END).region(at, s.length()).lookingAt()) return null;
		t.whole = !m.group(1).isEmpty();
		t.end = m.end();
		return t;
	}

	/** A value of an attribute, its references read. */
	private static String text(String value) throws IOException {
		if (value.indexOf('&') < 0) return value;
		Matcher m = ENTITY.matcher(value);
		StringBuilder b = new StringBuilder();
		int from = 0;
		while (m.find()) {
			String named = m.group(3) == null ? null : entity(m.group(3));
			if (m.group(3) != null && named == null) continue;
			b.append(value, from, m.start());
			if (named != null) b.append(named);
			else b.appendCodePoint(m.group(1) != null ? scalar(m.group(1), 16) : scalar(m.group(2), 10));
			from = m.end();
		}
		return b.append(value, from, value.length()).toString();
	}

	private static String entity(String name) {
		if (name.equals("lt")) return "<";
		if (name.equals("gt")) return ">";
		if (name.equals("amp")) return "&";
		if (name.equals("quot")) return "\"";
		return name.equals("apos") ? "'" : null;
	}

	private static int scalar(String digits, int base) throws IOException {
		int c = -1;
		try {
			c = Integer.parseInt(digits, base);
		} catch (NumberFormatException e) {
			// Larger than any character: refused below.
		}
		if (!Character.isValidCodePoint(c) || (c >= Character.MIN_SURROGATE && c <= Character.MAX_SURROGATE)) throw wrong(
			"caractère inconnu &#" + digits + ";"
		);
		return c;
	}

	/** The text without its comments; one that is never closed stays. */
	private static String bare(String s) {
		StringBuilder b = new StringBuilder(s.length());
		int from = 0;
		for (int open = s.indexOf("<!--"); open >= 0; open = s.indexOf("<!--", from)) {
			int close = s.indexOf("-->", open + 4);
			if (close < 0) break;
			b.append(s, from, open);
			from = close + 3;
		}
		return b.append(s, from, s.length()).toString();
	}

	private static String modifier(String token) throws IOException {
		if (token.equals("command") || token.equals("caps")) return token;
		for (String one : new String[] { "Shift", "Option", "Control" }) {
			String small = Words.small(one);
			if (token.equals(small)) return small;
			if (token.equals("right" + one) || token.equals("any" + one)) return small;
		}
		throw wrong("modificateur inconnu « " + token + " »");
	}

	private static Held held(String keys) throws IOException {
		Held h = new Held();
		for (String token : keys.split(BLANK)) {
			if (token.isEmpty()) continue;
			boolean free = token.endsWith("?");
			String one = modifier(free ? token.substring(0, token.length() - 1) : token);
			(free ? h.optional : h.required).add(one);
		}
		h.optional.removeAll(h.required);
		return h;
	}

	// ----- The file -----

	/** Reads the text of a file, or says why it cannot be. */
	static MacLayout read(String xml) throws IOException {
		MacLayout l = new MacLayout();
		String s = bare(xml);
		Map<String, Modifiers> modifiers = new HashMap<String, Modifiers>();
		Tag first = null;
		Modifiers inModifiers = null;
		Select select = null;
		String inSet = null;
		KeyMap map = null;
		Map<String, When> action = null;
		boolean ends = false;
		for (int at = s.indexOf('<'); at >= 0; at = s.indexOf('<', at)) {
			Tag t = tag(s, at);
			if (t == null) {
				// Its keys would be lost without a word.
				if (KNOWN.matcher(s).region(at, s.length()).lookingAt()) throw wrong(
					"élément mal écrit : " + s.substring(at, Math.min(s.length(), at + SHOWN))
				);
				at++;
				continue;
			}
			at = t.end;
			String n = t.name;
			if (t.closes) {
				if (n.equals("modifierMap")) inModifiers = null;
				else if (n.equals("keyMapSelect")) select = null;
				else if (n.equals("keyMapSet")) inSet = null;
				else if (n.equals("keyMap")) map = null;
				else if (n.equals("action")) action = null;
				else if (n.equals("terminators")) ends = false;
			} else if (n.equals("keyboard")) l.name = t.at("name", "");
			else if (n.equals("layout")) {
				if (first == null && "0".equals(t.at("first"))) first = t;
			} else if (n.equals("modifierMap")) {
				inModifiers = new Modifiers(t.at("defaultIndex") == null ? 0 : t.number("defaultIndex"));
				modifiers.put(t.id(), inModifiers);
			} else if (n.equals("keyMapSelect") && inModifiers != null) {
				select = new Select(t.number("mapIndex"));
				inModifiers.selects.add(select);
			} else if (n.equals("modifier") && select != null) select.modifiers.add(held(t.at("keys", "")));
			else if (n.equals("keyMapSet")) {
				inSet = t.id();
				if (!l.sets.containsKey(inSet)) l.sets.put(inSet, new LinkedHashMap<Long, KeyMap>());
			} else if (n.equals("keyMap") && inSet != null) {
				long index = t.number("index");
				map = l.sets.get(inSet).get(index);
				if (map == null) {
					map = new KeyMap();
					l.sets.get(inSet).put(index, map);
				}
				if (t.at("baseIndex") != null) {
					map.baseIndex = t.number("baseIndex");
					map.baseSet = t.at("baseMapSet", inSet);
				}
				if (t.whole) map = null;
			} else if (n.equals("key") && map != null && inSet != null) {
				long code = t.number("code");
				String output = t.at("output"),
					runs = output == null ? t.at("action") : null;
				if (!map.keys.containsKey(code) && (output != null || runs != null)) map.keys.put(code, new Key(output, runs));
			} else if (n.equals("action")) {
				action = new LinkedHashMap<String, When>();
				// A second one of the same name says nothing.
				if (!l.actions.containsKey(t.id())) l.actions.put(t.id(), action);
				if (t.whole) action = null;
			} else if (n.equals("when") && action != null) {
				String state = t.at("state", NEUTRAL),
					output = t.at("output", "");
				if (!action.containsKey(state)) action.put(state, new When(output.isEmpty() ? null : output, t.at("next")));
			} else if (n.equals("when") && ends) {
				String state = t.at("state");
				if (state != null && !l.terminators.containsKey(state)) l.terminators.put(state, t.at("output", ""));
			} else if (n.equals("terminators")) ends = true;
		}
		if (first == null) throw new IOException("Ce fichier ne contient aucune disposition");
		l.mapSet = first.at("mapSet", "");
		Modifiers own = modifiers.get(first.at("modifiers", ""));
		if (!l.sets.containsKey(l.mapSet)) throw new IOException("Touches absentes du fichier");
		if (own == null) throw new IOException("Modificateurs absents du fichier");
		l.defaultIndex = own.usual;
		l.selects = own.selects;
		return l;
	}

	/** How much of a wrong element is shown. */
	private static final int SHOWN = 40;
}

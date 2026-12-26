package keyboard;

import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import javax.xml.parsers.DocumentBuilderFactory;
import javax.xml.parsers.ParserConfigurationException;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.w3c.dom.Document;
import org.w3c.dom.Element;
import org.w3c.dom.NodeList;
import org.xml.sax.SAXException;

/** Reads a macOS .keylayout file into the format of the app's own layouts. */
final class Keylayout {

	private static final String[] CODES = new String[51];

	static {
		String[] s = (
			"10 Backquote 18 Digit1 19 Digit2 20 Digit3 21 Digit4 23 Digit5 22 Digit6 26 Digit7 28 Digit8 25 Digit9 29 Digit0 27 Minus 24 Equal 12 KeyQ 13 KeyW 14 KeyE 15 KeyR 17 KeyT 16 KeyY 32 KeyU 34 KeyI 31 KeyO " +
			"35 KeyP 33 BracketLeft 30 BracketRight 0 KeyA 1 KeyS 2 KeyD 3 KeyF 5 KeyG 4 KeyH 38 KeyJ 40 KeyK 37 KeyL 41 Semicolon 39 Quote 42 Backslash 50 IntlBackslash 6 KeyZ 7 KeyX 8 KeyC 9 KeyV 11 KeyB 45 KeyN 46 KeyM " +
			"43 Comma 47 Period 44 Slash 49 Space"
		).split(" ");
		for (int i = 0; i < s.length; i += 2) CODES[Integer.parseInt(s[i])] = s[i + 1];
	}

	private final Map<String, Map<Integer, Map<Integer, Element>>> sets = new HashMap<
		String,
		Map<Integer, Map<Integer, Element>>
	>();
	private final Map<String, Element> actions = new LinkedHashMap<String, Element>();

	static JSONObject read(byte[] file) throws IOException, JSONException {
		// The mark of UTF-16, in the order of either kind of processor: old Macs wrote the other one.
		boolean wide =
			file.length > 1 && ((file[0] == -1 && file[1] == -2) || (file[0] == -2 && file[1] == -1));
		return new Keylayout().parse(new String(file, wide ? "UTF-16" : "UTF-8"));
	}

	private JSONObject parse(String xml) throws IOException, JSONException {
		// Control characters are legal in these XML 1.1 files only, and type nothing here.
		String s = xml
			.replace("\ufeff", "")
			.replaceFirst("version=\"1\\.1\"", "version=\"1.0\"")
			.replaceFirst("(?s)<!DOCTYPE[^>]*>", "")
			.replaceAll("&#x0{0,3}(?:[01]?[0-9A-Fa-f]|7[Ff]);", "")
			.replaceFirst("encoding=\"[^\"]*\"", "encoding=\"UTF-8\"");
		if (deep(s) > DEEPEST) throw new IOException("Fichier illisible : trop de niveaux");
		Document d;
		try {
			d = DocumentBuilderFactory.newInstance()
				.newDocumentBuilder()
				.parse(new ByteArrayInputStream(s.getBytes("UTF-8")));
		} catch (SAXException e) {
			throw new IOException("Fichier illisible : " + e.getMessage());
		} catch (ParserConfigurationException e) {
			throw new IllegalStateException(e);
		}
		Element root = d.getDocumentElement();
		if (!root.getTagName().equals("keyboard")) throw new IOException("Ce n’est pas une disposition .keylayout");
		for (Element a : list(root, "action")) if (!a.getAttribute("id").isEmpty()) actions.put(a.getAttribute("id"), a);
		for (Element k : list(root, "keyMapSet")) {
			Map<Integer, Map<Integer, Element>> maps = new HashMap<Integer, Map<Integer, Element>>();
			sets.put(k.getAttribute("id"), maps);
			for (Element m : list(k, "keyMap")) {
				Map<Integer, Element> keys = new HashMap<Integer, Element>();
				maps.put(number(m, "index"), keys);
				for (Element q : list(m, "key")) keys.put(number(q, "code"), q);
			}
		}
		if (list(root, "layout").isEmpty()) throw new IOException("Ce fichier ne contient aucune disposition");
		Element first = list(root, "layout").get(0),
			mods = null;
		for (Element m : list(root, "modifierMap"))
			if (m.getAttribute("id").equals(first.getAttribute("modifiers"))) mods = m;
		if (mods == null) throw new IOException("Modificateurs absents du fichier");
		int[] index = new int[4];
		for (int i = 0; i < 4; i++) index[i] = map(mods, (i & 1) != 0, (i & 2) != 0);
		JSONObject rows = new JSONObject(),
			dead = new JSONObject();
		for (int c = 0; c < CODES.length; c++) {
			if (CODES[c] == null) continue;
			JSONArray a = new JSONArray();
			boolean any = false;
			for (int i = 0; i < 4; i++) {
				String v = value(key(first.getAttribute("mapSet"), index[i], c));
				any |= v != null;
				a.put(v == null ? JSONObject.NULL : v);
			}
			if (any) rows.put(CODES[c], a);
		}
		Map<String, String> ends = new HashMap<String, String>();
		for (Element t : list(root, "terminators"))
			for (Element w : list(t, "when")) ends.put(w.getAttribute("state"), w.getAttribute("output"));
		for (Element a : actions.values()) {
			String base = value(a);
			if (base == null) continue;
			for (Element w : list(a, "when")) {
				String state = w.getAttribute("state");
				if (state.equals("none") || state.isEmpty()) continue;
				String out = w.hasAttribute("output")
					? w.getAttribute("output")
					: w.hasAttribute("next")
						? "\u0001" + w.getAttribute("next")
						: null;
				if (out == null || out.isEmpty()) continue;
				if (!dead.has(state)) dead.put(state, new JSONObject());
				dead.getJSONObject(state).put(base, out);
			}
		}
		for (Map.Entry<String, String> e : ends.entrySet())
			if (!e.getValue().isEmpty()) {
				if (!dead.has(e.getKey())) dead.put(e.getKey(), new JSONObject());
				if (!dead.getJSONObject(e.getKey()).has(" ")) dead.getJSONObject(e.getKey()).put(" ", e.getValue());
			}
		String name = root.getAttribute("name");
		return new JSONObject()
			.put("name", name.isEmpty() ? "Sans nom" : name)
			.put("language", "")
			.put("source", "Importée")
			.put("rows", rows)
			.put("dead", dead);
	}

	/** A layout has five levels; beyond this, reading the file would fill the stack. */
	private static final int DEEPEST = 32;

	/** The levels of a file: what opens, less what closes. */
	private static int deep(String xml) {
		int now = 0,
			most = 0;
		for (int i = xml.indexOf('<'); i >= 0 && i + 1 < xml.length(); i = xml.indexOf('<', i + 1)) {
			char c = xml.charAt(i + 1);
			if (c == '/') now--;
			else if (Character.isLetter(c)) {
				int end = end(xml, i);
				if (end < 0 || xml.charAt(end - 1) != '/') most = Math.max(most, ++now);
			}
		}
		return most;
	}

	/** Where the tag that starts there ends, or -1: a « > » between quotes is only what a key writes. */
	private static int end(String xml, int from) {
		char quote = 0;
		for (int i = from; i < xml.length(); i++) {
			char c = xml.charAt(i);
			if (quote != 0) {
				if (c == quote) quote = 0;
			} else if (c == '"' || c == '\'') quote = c;
			else if (c == '>') return i;
		}
		return -1;
	}

	private static int number(Element e, String a) throws IOException {
		try {
			return Integer.parseInt(e.getAttribute(a));
		} catch (NumberFormatException x) {
			throw new IOException("Nombre attendu : " + a);
		}
	}

	private static List<Element> list(Element e, String tag) {
		NodeList n = e.getElementsByTagName(tag);
		List<Element> r = new ArrayList<Element>();
		for (int i = 0; i < n.getLength(); i++) r.add((Element) n.item(i));
		return r;
	}

	/** The key map the wanted modifiers select. */
	private static int map(Element mods, boolean shift, boolean option) throws IOException {
		for (Element s : list(mods, "keyMapSelect"))
			for (Element m : list(s, "modifier"))
				if (fits(m.getAttribute("keys"), shift, option)) return number(s, "mapIndex");
		return number(mods, "defaultIndex");
	}

	private static boolean fits(String keys, boolean shift, boolean option) {
		boolean s = false,
			o = false;
		for (String k : keys.trim().split("\\s+")) {
			if (k.isEmpty()) continue;
			boolean free = k.endsWith("?");
			String n = (free ? k.substring(0, k.length() - 1) : k).toLowerCase(java.util.Locale.ROOT);
			if (n.contains("shift")) {
				s = true;
				if (!free && !shift) return false;
			} else if (n.contains("option")) {
				o = true;
				if (!free && !option) return false;
			} else if (!free) return false;
		}
		return (s || !shift) && (o || !option);
	}

	private Element key(String set, int index, int code) throws IOException {
		for (int hops = 0; hops < 8; hops++) {
			Map<Integer, Map<Integer, Element>> maps = sets.get(set);
			Map<Integer, Element> keys = maps == null ? null : maps.get(index);
			if (keys == null) return null;
			if (keys.containsKey(code)) return keys.get(code);
			Element any = keys.isEmpty() ? null : (Element) keys.values().iterator().next().getParentNode();
			if (any == null || !any.hasAttribute("baseMapSet")) return null;
			set = any.getAttribute("baseMapSet");
			index = number(any, "baseIndex");
		}
		return null;
	}

	private String value(Element k) {
		if (k == null) return null;
		if (k.hasAttribute("output")) return k.getAttribute("output").isEmpty() ? null : k.getAttribute("output");
		Element a = k.getTagName().equals("action")
			? k
			: k.hasAttribute("action")
				? actions.get(k.getAttribute("action"))
				: list(k, "action").isEmpty()
					? null
					: list(k, "action").get(0);
		if (a == null) return null;
		for (Element w : list(a, "when"))
			if (w.getAttribute("state").equals("none")) return w.hasAttribute("next")
				? "\u0001" + w.getAttribute("next")
				: w.getAttribute("output").isEmpty()
					? null
					: w.getAttribute("output");
		return null;
	}
}

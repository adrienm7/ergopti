package keyboard;

import android.content.Context;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Comparator;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** What the cells of a braille code mean, read from the shared files the first time a cell is pressed. */
final class BrailleCode {

	/** The setting that chooses the code. */
	static final String CHOICE = "brailleCode";
	static final String USUAL = "fr";
	/** Between the language of a code and what it is besides: « fr_contracted ». */
	private static final char MORE = '_';

	/** Letters that share cells, and what must stand around them. */
	static final class Group {

		final String text, left;
		final String[] cells, right;

		Group(String text, String[] cells, String left, String[] right) {
			this.text = text;
			this.cells = cells;
			this.left = left;
			this.right = right;
		}
	}

	/** What may follow the sign of a word. */
	static final class Ending {

		final String[] cells;
		final String after, text;

		Ending(JSONObject o) throws JSONException {
			cells = o.getString("dots").split(" "); // local-state: a field of the shared braille table
			after = o.getString("after"); // local-state: a field of the shared braille table
			text = o.getString("text");
		}
	}

	/** Each text under its cells, in the order of the file. */
	final Map<String, String> letters, digits, pairs, opens;
	final String capital, number, letter;
	/** What only the contracted codes have. */
	final boolean contracted;
	final Map<String, String> words, closes, shorts;
	final Map<String, List<Group>> groups = new HashMap<String, List<Group>>();
	final List<Ending> endings = new ArrayList<Ending>();
	final List<String> prefixes, owns;
	final String plural, emphasis;
	final boolean spelledNames, elided;

	/** The code the settings choose. */
	static BrailleCode chosen(Context c) {
		return of(c, Store.prefs(c).getString(CHOICE, USUAL));
	}

	static BrailleCode of(Context c, String id) {
		int more = id.indexOf(MORE);
		try {
			return new BrailleCode(file(c, more < 0 ? id : id.substring(0, more)), more < 0 ? null : file(c, id));
		} catch (IOException e) {
			throw new IllegalStateException("braille " + id, e);
		} catch (JSONException e) {
			throw new IllegalStateException("braille " + id, e);
		}
	}

	private static JSONObject file(Context c, String id) throws IOException, JSONException {
		return new JSONObject(Store.asset(c, "braille/" + id + ".json"));
	}

	/** @param more The contractions, or null for a code written letter by letter. */
	private BrailleCode(JSONObject base, JSONObject more) throws JSONException {
		letters = byDots(base.getJSONArray("letters"));
		digits = byDots(base.getJSONArray("digits"));
		pairs = byDots(base.getJSONArray("pairs"));
		capital = base.getString("capital"); // local-state: a field of the shared braille table
		number = base.getString("number"); // local-state: a field of the shared braille table
		letter = base.getString("letter"); // local-state: a field of the shared braille table
		contracted = more != null;
		opens = byDots((contracted ? more : base).getJSONArray("opens"));
		JSONObject o = contracted ? more : new JSONObject();
		words = byDots(o.optJSONArray("words"));
		closes = byDots(o.optJSONArray("closes"));
		prefixes = texts(o.optJSONArray("prefixes"));
		plural = o.optString("plural");
		emphasis = o.optString("emphasis");
		spelledNames = o.optBoolean("spelledNames");
		JSONObject apostrophe = contracted ? o.getJSONObject("apostrophe") : o;
		elided = apostrophe.optBoolean("elided");
		owns = texts(apostrophe.optJSONArray("after"));
		shorts = byDots(apostrophe.optJSONArray("short"));
		if (contracted) read(o);
	}

	private void read(JSONObject o) throws JSONException {
		JSONArray listed = o.getJSONArray("groups"),
			after = o.getJSONArray("endings");
		for (int i = 0; i < listed.length(); i++) {
			JSONObject g = listed.getJSONObject(i);
			add(
				new Group(
					g.getString("text"),
					g.getString("dots").split(" "), // local-state: a field of the shared braille table
					g.getString("left"), // local-state: a field of the shared braille table
					g.getString("right").split(" ") // local-state: a field of the shared braille table
				)
			);
		}
		// « é » of the English code is a letter of several cells.
		for (Map.Entry<String, String> p : pairs.entrySet())
			if (BrailleWords.letters(p.getValue())) add(
				new Group(p.getValue(), p.getKey().split(" "), BrailleWords.ANY, new String[] { BrailleWords.ANY })
			);
		// Of two groups that begin alike, the longer one is meant.
		for (List<Group> l : groups.values())
			Collections.sort(
				l,
				new Comparator<Group>() {
					@Override
					public int compare(Group a, Group b) {
						return b.cells.length - a.cells.length;
					}
				}
			);
		for (int i = 0; i < after.length(); i++) endings.add(new Ending(after.getJSONObject(i)));
	}

	private void add(Group g) {
		List<Group> l = groups.get(g.cells[0]);
		if (l == null) groups.put(g.cells[0], (l = new ArrayList<Group>()));
		l.add(g);
	}

	private static Map<String, String> byDots(JSONArray a) throws JSONException {
		Map<String, String> m = new LinkedHashMap<String, String>();
		for (int i = 0; a != null && i < a.length(); i++) {
			JSONObject o = a.getJSONObject(i);
			m.put(o.getString("dots"), o.getString("text")); // local-state: a field of the shared braille table
		}
		return m;
	}

	private static List<String> texts(JSONArray a) throws JSONException {
		List<String> l = new ArrayList<String>();
		for (int i = 0; a != null && i < a.length(); i++) l.add(a.getString(i));
		return l;
	}
}

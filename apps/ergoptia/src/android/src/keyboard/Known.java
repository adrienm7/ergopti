package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The name, the type and the values of every setting. A backup brings only what stands here, and a stored value that
 * does not leaves its place to the usual one: a setting is read where nothing can fail any more, while the keyboard draws.
 */
final class Known {

	/** What a setting may hold. */
	private abstract static class Rule {

		abstract boolean takes(Object v);
	}

	private static final Rule YES = new Rule() {
			boolean takes(Object v) {
				return v instanceof Boolean;
			}
		},
		COLOR = new Rule() {
			boolean takes(Object v) {
				return v instanceof Integer;
			}
		},
		MOMENT = new Rule() {
			boolean takes(Object v) {
				return v instanceof Long;
			}
		},
		/** A text its reader takes whatever it holds: what it does not know in it is skipped. */
		TEXT = new Rule() {
			boolean takes(Object v) {
				return v instanceof String;
			}
		},
		ACTION = new Rule() {
			boolean takes(Object v) {
				return (
					v instanceof String && (Arrays.asList(Gestes.IDS).contains(v) || ((String) v).startsWith(Bottom.TEXT + "="))
				);
			}
		},
		ENGINE = new Rule() {
			boolean takes(Object v) {
				return (
					Dictee.LOCAL.equals(v) || Dictee.SYSTEM.equals(v) || (v instanceof String && ((String) v).indexOf('/') > 0)
				);
			}
		},
		/** « emoji score day;… » */
		COUNTED = new Rule() {
			boolean takes(Object v) {
				if (!(v instanceof String)) return false;
				for (String s : ((String) v).split(";")) {
					String[] f = s.split(" ");
					if (!s.isEmpty() && (f.length != 3 || !finite(f[1]) || !finite(f[2]))) return false;
				}
				return true;
			}
		},
		/** « emoji its tone;… » */
		TONED = new Rule() {
			boolean takes(Object v) {
				if (!(v instanceof String)) return false;
				for (String s : ((String) v).split(";")) if (!s.isEmpty() && s.split(" ").length != 2) return false;
				return true;
			}
		},
		KEYS = new Rule() {
			boolean takes(Object v) {
				return v instanceof String && keys((String) v);
			}
		};

	private static Rule number(final int least, final int most) {
		return new Rule() {
			boolean takes(Object v) {
				return v instanceof Integer && (Integer) v >= least && (Integer) v <= most;
			}
		};
	}

	private static Rule among(final int... values) {
		return new Rule() {
			boolean takes(Object v) {
				for (int x : values) if (v instanceof Integer && (Integer) v == x) return true;
				return false;
			}
		};
	}

	private static Rule one(final String... values) {
		final List<String> l = Arrays.asList(values);
		return new Rule() {
			boolean takes(Object v) {
				return v instanceof String && l.contains(v);
			}
		};
	}

	private static boolean finite(String s) {
		try {
			double d = Double.parseDouble(s);
			return !Double.isNaN(d) && !Double.isInfinite(d);
		} catch (NumberFormatException e) {
			return false;
		}
	}

	/** The keys changed in a layout: four levels each, a text or nothing. */
	private static boolean keys(String s) {
		try {
			JSONObject o = new JSONObject(s);
			for (Iterator<String> i = o.keys(); i.hasNext(); ) {
				JSONArray a = o.getJSONArray(i.next());
				if (a.length() < 4) return false;
				for (int j = 0; j < 4; j++) if (!a.isNull(j) && !(a.get(j) instanceof String)) return false;
			}
			return true;
		} catch (JSONException e) {
			return false;
		}
	}

	private static final Map<String, Rule> ALL = new HashMap<String, Rule>();
	/** The settings of each layout, language, family… : how their names begin. */
	private static final Map<String, Rule> BEGINNINGS = new HashMap<String, Rule>();

	/** The choices for one application, whose names hold its own: how they end. */
	private static final Map<String, Rule> ENDS = new HashMap<String, Rule>();

	private static void put(Rule r, String... names) {
		for (String n : names) ALL.put(n, r);
	}

	static {
		put(
			YES,
			"whole",
			"bar",
			"barName",
			"barGear",
			"barStay",
			"heavy",
			"capitals",
			"bubble",
			"bumps",
			"momentary",
			"caps",
			"swipe",
			"glide",
			"point",
			"undo",
			"vibrate",
			"sound",
			"physical",
			"tipSpace",
			"tipInput",
			"captures",
			"voiceNetwork",
			KeyboardView.CORNER_SHIFT,
			KeyboardView.CORNER_ALT,
			KeyboardView.CORNER_BOTH,
			KeyboardView.TIP_AS_KEYS,
			KeyboardView.EMOJI_STAYS,
			KeyboardView.FILLS,
			Clavier.EMOJI_TIPS,
			Learned.ON,
			Learned.NEXT,
			Mails.ON,
			Mails.LEARN,
			Layers.LOCKED,
			Pad.ON,
			Pad.MIXED,
			Web.ON,
			Web.SAFE,
			Selected.ON,
			Lessons.ON,
			Autofills.ON,
			Aims.ON,
			Clavier.PLAIN_PASTE,
			Reglages.PREVIEW
		);
		for (int i = 0; i < KeyboardView.TOOLS.length; i++) put(YES, "tool" + i);
		put(COLOR, "cBack", "cKey", "cFn", "cText", "cEnter", "cHot");
		put(MOMENT, "backAt", "captureSeen", Clavier.LEARNED);
		put(TEXT, "layout", "last", "mine", "dictationLanguage", "voiceEngine", Mails.KNOWN, Web.SOURCE, PerApp.SEEN);
		put(COUNTED, EmojiUses.COUNTS);
		put(TONED, EmojiUses.TONES);
		put(ENGINE, "dictation");
		put(one("", "image", "gif", "video"), "back");
		put(one(Palette.THEMES), "theme");
		put(one(Palette.EDGES), Palette.EDGE);
		put(one(Palette.ENTERS), Palette.ENTER);
		put(one(Dress.STYLES), "style");
		put(one(Dress.STARS), Dress.STAR);
		put(one(KeyboardView.LOOKS), "look");
		put(one(KeyboardView.FONTS), "font");
		put(one(KeyboardView.THIRDS), "third");
		put(one(KeyboardView.WORD_SIGNS), "wordSign");
		put(one(KeyboardView.TIP_PLACES), KeyboardView.TIP_PLACE);
		put(one(KeyboardView.TIP_KEYS), KeyboardView.TIP_KEY);
		put(one(KeyboardView.GLOW_WHENS), KeyboardView.GLOW_WHEN);
		put(one(Clavier.CORRECTS), Clavier.CORRECT);
		put(one(Predictor.BOLDS), Predictor.BOLD);
		put(one(Learned.TAKES), Learned.TAKE);
		put(one(ClipPage.STYLES), ClipPage.STYLE);
		put(one(Pad.ORDERS), Pad.ORDER);
		put(one(Pad.SHAPES), Pad.SHAPE);
		put(one(Pad.SIDE), Pad.SIDES);
		put(one(Pad.LETTER), Pad.LETTERS);
		put(one(Pad.PLACES), Pad.PLACE);
		put(among(Clips.DAYS), "clipDays");
		put(among(1, 2, 3, 5), Learned.TIMES);
		put(number(0, 5), "tips");
		put(number(0, 3), "pickFilter");
		put(number(0, 1 + Scores.NAMES.length), "pickOrder");
		put(number(36, 64), "barHeight");
		put(number(Palette.VIVID_LEAST, 100), "vivid");
		put(number(0, 90), "veil");
		put(number(0, 100), "solid");
		put(number(0, 30), "round", KeyboardView.TIP_ROUND);
		put(number(1, 4), Palette.EDGE_WIDTH);
		put(number(0, 16), "space");
		put(number(0, 20), "lines");
		put(number(70, 140), "text");
		put(number(150, 800), "hold");
		put(number(0, KeyboardView.REACH_MAX), "reach");
		put(number(-100, 100), Palette.COMMANDS);
		put(number(50, 250), "voiceRate");
		put(number(40, 90), Pad.HEIGHT);
		put(number(70, 180), Pad.TEXT);
		put(number(35, 100), Pad.WIDTH);
		put(number(6, 60), KeyboardView.GLOW_TURN);
		put(number(20, 100), KeyboardView.GLOW_FORCE);
		put(number(Modifiers.HEIGHT_LEAST, Modifiers.HEIGHT_MOST), Modifiers.HEIGHT);
		for (String screen : new String[] { Stand.NARROW, Stand.WIDE }) {
			put(one(Stand.PLACES), Stand.WHERE + screen);
			put(number(Stand.LEAST, Stand.MOST), Stand.SIDE_WIDTH + screen, Stand.FLOAT_WIDTH + screen);
			put(number(Stand.KEYS_LEAST, Stand.KEYS_MOST), Stand.FLOAT_KEYS + screen);
			put(number(0, Stand.END), Stand.FLOAT_X + screen, Stand.FLOAT_Y + screen);
		}
		for (Mode m : Mode.values()) {
			put(YES, Modifiers.ROW + m.key);
			put(YES, "digits" + m.key, "even" + m.key, "dead" + m.key);
			put(TEXT, "row" + m.key, "center" + m.key, "edge" + m.key, "beyond" + m.key, "zero" + m.key);
			put(one(with(Store.SHAPES)), "shape" + m.key);
			put(one(with(Board.LAST)), "last" + m.key);
			put(one(with(Board.MIDDLE)), "middle" + m.key);
			put(number(34, 80), "height" + m.key);
			put(number(55, 100), "width" + m.key);
			put(number(0, 2), "hand" + m.key);
			put(number(0, 35), "gap" + m.key);
			put(number(0, 80), "side" + m.key, "below" + m.key);
			put(number(0, 150), "apart" + m.key);
		}
		ENDS.put(PerApp.LAYOUT, TEXT);
		ENDS.put(PerApp.CORRECT, one(with(Clavier.CORRECTS, PerApp.SAME)));
		ENDS.put(PerApp.TIPS, one(PerApp.ONS));
		ENDS.put(PerApp.HOT, one(PerApp.ONS));
		BEGINNINGS.put("own_", KEYS);
		BEGINNINGS.put("family_", YES);
		BEGINNINGS.put(Predictor.LANGUAGE, YES);
		BEGINNINGS.put("gif_", YES);
		BEGINNINGS.put(Web.KEY, TEXT);
		BEGINNINGS.put("gesture_", ACTION);
		BEGINNINGS.put("on_", ACTION);
	}

	private Known() {}

	private static String[] with(String[] values) {
		return with(values, Mode.AS_NARROW);
	}

	private static String[] with(String[] values, String other) {
		String[] r = Arrays.copyOf(values, values.length + 1);
		r[values.length] = other;
		return r;
	}

	private static Rule rule(String name) {
		Rule r = ALL.get(name);
		if (r != null) return r;
		if (PerApp.isKey(name)) {
			for (Map.Entry<String, Rule> e : ENDS.entrySet()) if (name.endsWith(e.getKey())) return e.getValue();
			return null;
		}
		for (Map.Entry<String, Rule> b : BEGINNINGS.entrySet()) if (name.startsWith(b.getKey())) return b.getValue();
		return null;
	}

	/** Whether this version has a setting of this name that may hold this value. */
	static boolean takes(String name, Object value) {
		Rule r = rule(name);
		return r != null && r.takes(value);
	}

	/**
	 * Forgets the stored values nothing can read, so that each of these settings is again the usual one. Called before
	 * anything reads a setting. What an older version named and this one does not is left alone.
	 */
	static void mend(Context c) {
		SharedPreferences p = Store.prefs(c);
		List<String> bad = new ArrayList<String>();
		for (Map.Entry<String, ?> e : p.getAll().entrySet())
			if (rule(e.getKey()) != null && !takes(e.getKey(), e.getValue())) bad.add(e.getKey());
		if (bad.isEmpty()) return;
		Log.w("Clavier", "settings put back to their usual value: " + bad);
		SharedPreferences.Editor e = p.edit();
		for (String k : bad) e.remove(k);
		e.commit();
	}
}

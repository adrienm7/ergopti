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
				return v instanceof String && Gestes.takes((String) v);
			}
		},
		LAYER = new Rule() {
			boolean takes(Object v) {
				return v instanceof String && (Navigation.isOwn((String) v) || LayerFile.isName((String) v));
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
		/** A sign and its count on each line. */
		TAKEN = new Rule() {
			boolean takes(Object v) {
				return v instanceof String && ((String) v).matches("([^\\n]+ \\d{1,3}\\n)*");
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
		WORKFLOWS = new Rule() {
			boolean takes(Object v) {
				return v instanceof String && Workflows.reads((String) v);
			}
		},
		TURNED = new Rule() {
			boolean takes(Object v) {
				return v instanceof String && Turns.reads((String) v);
			}
		},
		/** An object that gives each of its names a text. */
		NAMED = new Rule() {
			boolean takes(Object v) {
				try {
					JSONObject o = new JSONObject((String) v);
					for (Iterator<String> i = o.keys(); i.hasNext(); ) {
						if (!(o.get(i.next()) instanceof String)) return false;
					}
					return true;
				} catch (JSONException e) {
					return false;
				} catch (ClassCastException e) {
					return false;
				}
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

	/** One of these, or an action with what it needs. */
	private static Rule or(String... values) {
		final Rule one = one(values);
		return new Rule() {
			boolean takes(Object v) {
				return v instanceof String && (Needs.takes((String) v) || (one.takes(v) && !Needs.asks((String) v)));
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

	/** A name that ends with « * » is one setting for each mode. */
	private static void put(Rule r, String... names) {
		for (String n : names) {
			if (n.endsWith("*")) for (Mode m : Mode.values()) ALL.put(n.substring(0, n.length() - 1) + m.key, r);
			else ALL.put(n, r);
		}
	}

	static {
		// What the pages of the shared data say of their own settings, then what only code knows.
		put(YES, Shared.Settings.SWITCHES);
		for (int i = 0; i < Shared.Settings.SLIDERS_ID.length; i++) put(
			number(Shared.Settings.SLIDERS_LEAST[i], Shared.Settings.SLIDERS_MOST[i]),
			Shared.Settings.SLIDERS_ID[i]
		);
		for (int i = 0; i < Shared.Settings.CHOICES_ID.length; i++) put(
			one(Shared.Settings.CHOICES_VALUES[i]),
			Shared.Settings.CHOICES_ID[i]
		);
		for (int i = 0; i < Shared.Settings.COUNTS_ID.length; i++) put(
			among(Shared.Settings.COUNTS_VALUES[i]),
			Shared.Settings.COUNTS_ID[i]
		);
		put(
			YES,
			Practice.OFFERED,
			"whole",
			"captures",
			Names.CONTACTS,
			Layers.LOCKED,
			Autofills.ON,
			Reglages.PREVIEW,
			Dates.ON,
			TryField.ON,
			Reglages.ALL,
			Backup.WORDS,
			SystemBackup.ON
		);
		for (int i = 0; i < KeyboardView.TOOLS.length; i++) put(YES, "tool" + i);
		put(COLOR, Palette.TOP, "cBack", "cKey", "cFn", "cText", "cEnter", "cHot");
		put(MOMENT, "backAt", "captureSeen", Clavier.LEARNED);
		put(TEXT, "layout", "last", "mine", "voiceEngine", Tools.ORDER, Mails.KNOWN, Web.SOURCE, PerApp.SEEN);
		// A style this version does not know is drawn by the phone.
		put(TEXT, EmojiStyle.STYLE);
		put(COUNTED, EmojiUses.COUNTS);
		put(number(0, Memes.MOST), Memes.COUNT);
		put(TONED, EmojiUses.TONES);
		put(TAKEN, HeldUses.COUNTS);
		put(ENGINE, "dictation");
		put(WORKFLOWS, Workflows.KEY);
		put(one("", "image", "gif", "video"), "back");
		put(one(both(Palette.THEMES, Palette.READY)), "theme");
		put(one(with(both(Palette.THEMES, Palette.READY), "")), Palette.NIGHT);
		put(one(Dress.STYLES), "style");
		put(one(KeyboardView.THIRDS), "third");
		put(one(KeyboardView.WORD_SIGNS), "wordSign");
		put(number(0, 4), "pickFilter");
		put(number(0, 1 + Scores.NAMES.length), "pickOrder");
		put(number(Modifiers.HEIGHT_LEAST, Modifiers.HEIGHT_MOST), Modifiers.HEIGHT);
		// A version before the modes stored FULL for the whole width.
		for (Posture held : Posture.values()) {
			String screen = held.end;
			put(one(with(Shared.Modes.MODES_ID, Stand.FULL)), Stand.WHERE + screen);
			put(number(Stand.LEAST, Stand.MOST), Stand.SIDE_WIDTH + screen, Stand.FLOAT_WIDTH + screen);
			put(number(Stand.KEYS_LEAST, Stand.KEYS_MOST), Stand.FLOAT_KEYS + screen);
			put(number(0, Stand.END), Stand.FLOAT_X + screen, Stand.FLOAT_Y + screen);
		}
		put(YES, Modifiers.ROW + "*", "digits*", "even*", "dead*");
		put(TEXT, "row*", "center*", "edge*", "beyond*", "zero*");
		put(one(with(Store.SHAPES)), "shape*");
		put(one(with(Board.LAST)), "last*");
		put(one(with(Board.MIDDLE)), "middle*");
		put(number(0, 2), Lying.HELD + Lying.END + "*", Lying.HELD + Lying.OPEN_END + "*");
		put(number(0, 35), "gap*", "gap" + Lying.END + "*", "gap" + Lying.OPEN_END + "*");
		put(number(0, 150), "apart*", "apart" + Lying.END + "*", "apart" + Lying.OPEN_END + "*");
		ENDS.put(PerApp.LAYOUT, TEXT);
		ENDS.put(PerApp.CORRECT, one(with(Clavier.CORRECTS, PerApp.SAME)));
		ENDS.put(PerApp.TIPS, one(PerApp.ONS));
		ENDS.put(PerApp.HOT, one(PerApp.ONS));
		BEGINNINGS.put(Turns.KEY, TURNED);
		BEGINNINGS.put(Held.KEYS, NAMED);
		put(or(Roles.TAPS), names(false));
		put(one(Roles.HOLDS), names(true));
		for (String id : Roles.KEYS)
			for (int press : Roles.PRESSES) {
				put(or(Roles.TAPS_AGAIN), Roles.againKey(id, press, false));
				put(one(Roles.HOLDS_AGAIN), Roles.againKey(id, press, true));
			}
		// A backup of a version before the files still holds them; they become a file once read.
		BEGINNINGS.put(Navigation.OLD, or(with(LayerPick.ids().toArray(new String[0]), Navigation.ADVISED)));
		put(LAYER, Navigation.EVERYWHERE);
		BEGINNINGS.put(Navigation.CHOSEN, LAYER);
		BEGINNINGS.put(LayerTouch.KEY, one(Shared.Choices.LAYER_KEYS_ID));
		BEGINNINGS.put(Keyboards.KEY, TEXT);
		BEGINNINGS.put("own_", KEYS);
		BEGINNINGS.put(Practice.DONE, number(0, Shared.Practice.STAGES_ID.length));
		BEGINNINGS.put(Practice.BEST, number(0, Integer.MAX_VALUE));
		BEGINNINGS.put("family_", YES);
		BEGINNINGS.put(Predictor.LANGUAGE, YES);
		BEGINNINGS.put(Predictor.FIXES, YES);
		BEGINNINGS.put("gif_", YES);
		BEGINNINGS.put(Web.KEY, TEXT);
		BEGINNINGS.put("gesture_", ACTION);
		BEGINNINGS.put(Strikes.KEY, ACTION);
		BEGINNINGS.put("on_", ACTION);
		BEGINNINGS.put(EditBlock.KEY, ACTION);
	}

	private Known() {}

	private static String[] both(String[] a, String[] b) {
		String[] r = Arrays.copyOf(a, a.length + b.length);
		System.arraycopy(b, 0, r, a.length, b.length);
		return r;
	}

	/** The settings of the taps, or of the holds, of a physical keyboard. */
	private static String[] names(boolean holds) {
		String[] r = new String[Roles.KEYS.length];
		for (int i = 0; i < r.length; i++) r[i] = holds ? Roles.holdKey(Roles.KEYS[i]) : Roles.tapKey(Roles.KEYS[i]);
		return r;
	}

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
		if (name.startsWith(Shortcuts.KEY)) return Shortcuts.isKey(name) ? ACTION : null;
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

package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONException;

/**
 * The keyboards of the user as the settings keep them. Who has one keyboard keeps no list: its layout and its languages
 * are the settings they always were, so that nothing changes for them and an older backup still says it all. From the
 * second one on, the list tells the languages, and the layout in the settings is that of the keyboard in use.
 */
final class InUse {

	/** The list, and which one is in use where no application remembers another. */
	static final String LIST = "keyboards",
		NOW = "keyboard",
		/** Whether each application keeps the keyboard last chosen there. */
		BY_APP = "keyboardByApp",
		/** Whether the space bar always tells the keyboard, instead of a moment after a change. */
		ALWAYS = "keyboardTold";

	/** The list last read, with its text: each key asks which languages are written. */
	private static final class Read {

		final String text;
		final List<String> languages;

		Read(String text) {
			this.text = text;
			languages = parsed(text).languages();
		}
	}

	private static volatile Read read;

	private InUse() {}

	private static OwnKeyboards parsed(String text) {
		try {
			return OwnKeyboards.read(text);
		} catch (JSONException e) {
			// Known.mend() took away what cannot be read.
			throw new IllegalStateException("keyboards", e);
		}
	}

	/** Whether the settings hold a list. */
	static boolean listed(SharedPreferences p) {
		return p.contains(LIST);
	}

	/** Whether a language is typed on one of the keyboards of the list. */
	static boolean speaks(SharedPreferences p, String code) {
		String text = p.getString(LIST, null);
		Read last = read;
		if (last == null || !last.text.equals(text)) read = last = new Read(text);
		return last.languages.contains(code);
	}

	/** The keyboards; who never made a list has one. What is changed there is kept by write(). */
	static OwnKeyboards all(Context c) {
		SharedPreferences p = Store.prefs(c);
		String text = p.getString(LIST, null);
		if (text != null) return parsed(text);
		List<String> languages = new ArrayList<String>();
		for (String[] l : Languages.ALL) if (Predictor.uses(c, l[0])) languages.add(l[0]);
		// The first one is dictated and read aloud: that is the one chosen for it.
		String spoken = language(p.getString(SPOKEN, Shared.Defaults.DICTATION_LANGUAGE));
		if (languages.remove(spoken)) languages.add(0, spoken);
		return OwnKeyboards.first(p.getString("layout", Shared.Defaults.LAYOUT), languages);
	}

	/** The languages of a keyboard of the list, the one in use when `id` is empty; null for who has no list. */
	static List<String> languages(Context c, String id) {
		SharedPreferences p = Store.prefs(c);
		return listed(p) ? all(c).of(id.isEmpty() ? now(p) : id).languages : null;
	}

	/** Which one is in use, but in an application that remembers another. */
	static String now(SharedPreferences p) {
		return p.getString(NOW, "");
	}

	/** Keeps the keyboards, and which one is in use. One keyboard without a name goes back to the settings of old. */
	static void write(Context c, OwnKeyboards all, String now) {
		SharedPreferences p = Store.prefs(c);
		SharedPreferences.Editor e = p.edit();
		OwnKeyboards.One k = all.of(now);
		if (all.all.size() == 1 && k.name == null && plain(k)) {
			e.remove(LIST).remove(NOW);
			for (String[] l : Languages.ALL) e.putBoolean(Predictor.LANGUAGE + l[0], k.languages.contains(l[0]));
		} else e.putString(LIST, all.text()).putString(NOW, k.id);
		lays(c, e, k.layout);
		e.apply();
	}

	/** Whether the settings of old can tell its languages. */
	private static boolean plain(OwnKeyboards.One k) {
		for (String l : k.languages) if (!Languages.has(l)) return false;
		return true;
	}

	private static void lays(Context c, SharedPreferences.Editor e, String layout) {
		if (!layout.equals(Store.prefs(c).getString("layout", Shared.Defaults.LAYOUT))) Store.lays(c, e, layout);
	}

	/** Puts a keyboard to use: in this application alone when it has its own or when each keeps its own. */
	static void choose(Context c, OwnKeyboards all, String id, String app) {
		SharedPreferences p = Store.prefs(c);
		SharedPreferences.Editor e = p.edit();
		boolean own =
			!app.isEmpty() &&
			(p.getBoolean(BY_APP, Shared.Defaults.KEYBOARD_BY_APP) ||
				!p.getString(PerApp.key(app, PerApp.LAYOUT), PerApp.SAME).equals(PerApp.SAME));
		if (own) e.putString(PerApp.key(app, PerApp.LAYOUT), Shared.Keyboards.BY_APP + id);
		else {
			e.putString(NOW, id);
			lays(c, e, all.of(id).layout);
		}
		e.apply();
	}

	/** Gives another layout to a keyboard of the list, or to the one in use when `id` is empty. */
	static void lays(Context c, SharedPreferences.Editor e, String id, String layout) {
		OwnKeyboards all = all(c);
		OwnKeyboards.One k = all.of(id.isEmpty() ? now(Store.prefs(c)) : id);
		all.change(new OwnKeyboards.One(k.id, layout, k.languages, k.name));
		e.putString(LIST, all.text());
	}

	// ----- What is spoken -----

	static final String SPOKEN = "dictationLanguage";

	private static String language(String tag) {
		return tag.split("-")[0];
	}

	/**
	 * The language dictated and read aloud on a keyboard: the one chosen for that when it is typed there, else the main one
	 * of the keyboard, as the first country of the list says it.
	 *
	 * @param languages Those of the keyboard in use; null for who has no list.
	 */
	static String spoken(SharedPreferences p, List<String> languages) {
		String chosen = p.getString(SPOKEN, Shared.Defaults.DICTATION_LANGUAGE);
		if (languages == null || languages.contains(language(chosen))) return chosen;
		for (String l : languages)
			for (String tag : Shared.Choices.DICTATION_LANGUAGE_ID) if (language(tag).equals(l)) return tag;
		return chosen;
	}

	// ----- What it is called -----

	static String title(Context c, OwnKeyboards.One k) {
		return k.title(k.name == null ? Store.name(c, k.layout) : k.name);
	}

	/** The same by its id; what an action says of a keyboard that is gone. */
	static String titled(Context c, String id) {
		OwnKeyboards.One k = all(c).of(id);
		return k.id.equals(id) ? title(c, k) : Shared.Texts.KEYBOARDS_GONE;
	}

	static String said(Context c, OwnKeyboards.One k) {
		return k.said(k.name == null ? Store.name(c, k.layout) : k.name, names(k));
	}

	/** The name of a language; its code for one this version does not know. */
	static String named(String code) {
		return Languages.has(code) ? Languages.named(code) : code;
	}

	private static List<String> names(OwnKeyboards.One k) {
		List<String> names = new ArrayList<String>();
		for (String l : k.languages) names.add(named(l));
		return names;
	}

	/** Its languages in a line, then where the words of each stand when they are not there. */
	static String told(Context c, OwnKeyboards.One k) {
		if (k.languages.isEmpty()) return Shared.Texts.KEYBOARDS_NO_LANGUAGE;
		StringBuilder b = new StringBuilder(android.text.TextUtils.join(", ", names(k)));
		for (String l : k.languages) {
			String status = Languages.has(l) ? Languages.status(c, l) : "";
			if (!status.isEmpty()) b.append('\n').append(
				Shared.Texts.KEYBOARDS_WORDS.replace("{language}", named(l)).replace("{status}", status)
			);
		}
		return b.toString();
	}
}

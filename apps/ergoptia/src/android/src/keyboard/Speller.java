package keyboard;

import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.os.Binder;
import android.provider.Settings;
import android.service.textservice.SpellCheckerService;
import android.view.textservice.SentenceSuggestionsInfo;
import android.view.textservice.SuggestionsInfo;
import android.view.textservice.TextInfo;
import java.io.File;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.Future;

/**
 * The spell checker of Android: the applications give it their text, and underline what it calls a mistake, whatever the
 * keyboard. It judges with the dictionaries and the rules of the correction, keeps no text and sends none. It serves
 * once the user chose it in the settings of Android.
 */
public class Speller extends SpellCheckerService {

	static final String ON = "speller";
	/** A dictionary read for the first time after an update takes a second or two; a text waits no longer than this. */
	private static final long READY_MS = 5000;
	private static final int SHORTEST = 2;
	/** As much text as the keyboard reads before a word. */
	private static final int BEFORE = 80;

	/** The keyboard, whose words serve here too while it lives: they are only once in memory. */
	private static volatile Lexicon keyboard;
	private Own own;

	static void lives(Lexicon k) {
		keyboard = k;
	}

	static void ends(Lexicon k) {
		if (keyboard == k) keyboard = null;
	}

	/** The words read for the spell checker alone. */
	private static final class Own implements Lexicon {

		private final Predictor words;
		private final Future<Learned> learned;
		private final Names.Reader names;
		/** The file of the language asked for when they were read: another one came since when it differs. */
		private final File from;

		Own(Context c, File from) {
			this.from = from;
			learned = Learned.reading(c);
			words = new Predictor(c);
			words.load(
				learned,
				new Runnable() {
					public void run() {}
				}
			);
			names = new Names.Reader(c);
		}

		public Predictor words() {
			return words;
		}

		public Learned learned() {
			return Store.waited(learned);
		}

		public Names names() {
			names.refresh(false);
			return names.names();
		}
	}

	private synchronized Lexicon lexicon(String language) {
		Lexicon k = keyboard;
		if (k != null) {
			own = null;
			return k;
		}
		File now = Languages.stored(this, language);
		if (own == null || !now.equals(own.from)) own = new Own(this, now);
		return own;
	}

	@Override
	public Session createSession() {
		return new Checks();
	}

	private final class Checks extends Session {

		private String language = "";

		@Override
		public void onCreate() {
			String l = getLocale();
			if (l != null) language = l.split("[_-]")[0].toLowerCase(Locale.ROOT);
		}

		/** The words, once they are read; null when nothing is to be said. */
		private Lexicon ready() {
			long who = Binder.clearCallingIdentity();
			try {
				// A text in a language without its words on the phone would be underlined from end to end.
				if (
					language.isEmpty() ||
					!Predictor.uses(Speller.this, language) ||
					Languages.stored(Speller.this, language) == null ||
					!Store.prefs(Speller.this).getBoolean(ON, Shared.Defaults.SPELLER)
				) return null;
				Lexicon l = lexicon(language);
				return l.words().waited(READY_MS) && l.words().speaks(language) ? l : null;
			} finally {
				Binder.restoreCallingIdentity(who);
			}
		}

		@Override
		public SuggestionsInfo onGetSuggestions(TextInfo t, int most) {
			Lexicon l = ready();
			String text = t.getText();
			SuggestionsInfo i = l == null ? null : judge(l, text, text.length(), most);
			return about(t, i == null ? new SuggestionsInfo(0, new String[0]) : i);
		}

		@Override
		public SentenceSuggestionsInfo[] onGetSentenceSuggestionsMultiple(TextInfo[] texts, int most) {
			SentenceSuggestionsInfo[] r = new SentenceSuggestionsInfo[texts.length];
			Lexicon l = ready();
			for (int i = 0; i < r.length; i++) r[i] = sentence(l, texts[i], most);
			return r;
		}

		private SentenceSuggestionsInfo sentence(Lexicon l, TextInfo t, int most) {
			String text = t.getText();
			List<SuggestionsInfo> said = new ArrayList<SuggestionsInfo>();
			List<int[]> places = new ArrayList<int[]>();
			for (int i = 0; l != null && i < text.length(); ) {
				int from = i;
				while (i < text.length() && Learned.inside(text.charAt(i))) i++;
				if (i == from) {
					i++;
					continue;
				}
				int end = i;
				while (end > from && !Character.isLetterOrDigit(text.charAt(end - 1))) end--;
				SuggestionsInfo s = end == from ? null : judge(l, text, end, most);
				if (s == null) continue;
				int wide = l.words().ending(before(text, end)).length();
				said.add(about(t, s));
				places.add(new int[] { end - wide, wide });
			}
			int n = said.size();
			int[] at = new int[n],
				wide = new int[n];
			for (int i = 0; i < n; i++) {
				at[i] = places.get(i)[0];
				wide[i] = places.get(i)[1];
			}
			return new SentenceSuggestionsInfo(said.toArray(new SuggestionsInfo[0]), at, wide);
		}
	}

	private static SuggestionsInfo about(TextInfo t, SuggestionsInfo s) {
		s.setCookieAndSequence(t.getCookie(), t.getSequence());
		return s;
	}

	private static String before(String text, int end) {
		String t = text.substring(Math.max(0, end - BEFORE), end);
		return t.substring(t.lastIndexOf('\n') + 1);
	}

	/** What the word that ends there is worth, or null when it is not for a dictionary: a code, an address, a name. */
	private static SuggestionsInfo judge(Lexicon l, String text, int end, int most) {
		String before = before(text, end),
			w = l.words().ending(before);
		if (w.length() < SHORTEST || address(text, end - w.length(), end)) return null;
		boolean small = false;
		for (int i = 0; i < w.length(); i++) small |= Character.isLowerCase(w.charAt(i));
		// Capitals alone are an acronym; one inside a sentence begins a name.
		if (!small) return null;
		String start = before.substring(0, before.length() - w.length());
		// The end of a code: « mot2passse ».
		if (!start.isEmpty() && Character.isDigit(start.charAt(start.length() - 1))) return null;
		if (Character.isUpperCase(w.charAt(0)) && !l.words().begins(start)) return null;
		if (l.names().has(w) || (l.learned().owns(w) && !l.words().lacksAccents(w))) return right();
		String good = l.words().judged(before);
		if (good != null && !l.learned().offers(good)) good = null;
		if (good == null && l.words().knows(w)) return right();
		List<String> offers = new ArrayList<String>();
		if (good != null && most > 0) offers.add(good);
		// An application may want to know of the mistake alone.
		if (most > 0) for (String s : l.words().others(before, most))
			if (offers.size() < most && !offers.contains(s) && l.learned().offers(s)) offers.add(s);
		int what = SuggestionsInfo.RESULT_ATTR_LOOKS_LIKE_TYPO;
		if (good != null) what |= SuggestionsInfo.RESULT_ATTR_HAS_RECOMMENDED_SUGGESTIONS;
		return new SuggestionsInfo(what, offers.toArray(new String[0]));
	}

	/** Opens the page of Android where it is chosen; it has no address every phone knows, and that of the keyboards leads there. */
	static void choose(Context c) {
		try {
			c.startActivity(
				new Intent().setClassName("com.android.settings", "com.android.settings.Settings$SpellCheckersSettingsActivity")
			);
		} catch (ActivityNotFoundException | SecurityException e) {
			c.startActivity(new Intent(Settings.ACTION_INPUT_METHOD_SETTINGS));
		}
	}

	/** What the page of the settings says of the spell checker Android uses, null when it has none. */
	static String chosen(android.view.textservice.SpellCheckerInfo used, String ours) {
		return used != null && used.getPackageName().equals(ours) ? "Choisi" : "À choisir";
	}

	private static SuggestionsInfo right() {
		return new SuggestionsInfo(SuggestionsInfo.RESULT_ATTR_IN_THE_DICTIONARY, new String[0]);
	}

	/** Whether this is a piece of an address, of a path or of a file name. */
	private static boolean address(String text, int from, int end) {
		int a = from,
			b = end;
		while (a > 0 && !Character.isWhitespace(text.charAt(a - 1))) a--;
		while (b < text.length() && !Character.isWhitespace(text.charAt(b))) b++;
		String all = text.substring(a, b);
		for (int i = 0; i < all.length(); i++) {
			char x = all.charAt(i);
			if (x == '@' || x == '/' || x == '\\' || x == '_' || x == '#') return true;
			// A dot between two letters, not the one that ends a sentence.
			if (x == '.' && i > 0 && i + 1 < all.length() && Character.isLetterOrDigit(all.charAt(i + 1))) return true;
		}
		return false;
	}
}

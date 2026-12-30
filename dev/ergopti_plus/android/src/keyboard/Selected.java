package keyboard;

import android.view.inputmethod.ExtractedText;
import android.view.inputmethod.ExtractedTextRequest;
import android.view.inputmethod.InputConnection;
import java.text.Normalizer;
import java.util.List;
import java.util.Locale;

/** What the bar offers for the text selected in the application: another casing, guillemets, a hotstring that writes it. */
final class Selected {

	static final String ON = "selected";
	/** A longer text is left alone: it would be read again at each move of the selection. */
	private static final int LONGEST = 5000;
	/** How much of the text the bar recalls, beside the way out. */
	private static final int SHOWN = 16;
	private static final char NO_BREAK = '\u00a0';

	private final Clavier k;
	/** The abbreviation being typed for `text`, or null. */
	private PageInput input;
	private String text;

	Selected(Clavier k) {
		this.k = k;
	}

	// ----- The changes -----

	/** Small letters, then a capital at each word, then capitals, then small letters again. */
	static String turned(String s) {
		String low = s.toLowerCase(Locale.getDefault()),
			up = s.toUpperCase(Locale.getDefault()),
			title = titled(low);
		if (s.equals(low) && !low.equals(title)) return title;
		return s.equals(up) || low.equals(title) ? (s.equals(up) ? low : up) : s.equals(title) ? up : low;
	}

	private static String titled(String low) {
		StringBuilder b = new StringBuilder();
		boolean first = true;
		for (int i = 0; i < low.length(); ) {
			int c = low.codePointAt(i);
			b.appendCodePoint(first ? Character.toTitleCase(c) : c);
			// The apostrophe begins a word (« l’Atlas ») and the hyphen too.
			first = !Character.isLetterOrDigit(c);
			i += Character.charCount(c);
		}
		return b.toString();
	}

	/** Puts a text between guillemets, or takes them away. */
	static String quoted(String s) {
		String t = s.trim();
		if (t.length() > 1 && t.charAt(0) == '«' && t.charAt(t.length() - 1) == '»') return trimmed(
			t.substring(1, t.length() - 1)
		);
		int from = s.indexOf(t);
		return s.substring(0, from) + "«" + NO_BREAK + t + NO_BREAK + "»" + s.substring(from + t.length());
	}

	private static String trimmed(String s) {
		return s.replaceAll("^[\\s\u00a0\u202f]+|[\\s\u00a0\u202f]+$", "");
	}

	/** The same letters without their accents, casing kept. */
	static String bare(String s) {
		return Normalizer.normalize(
			Normalizer.normalize(s, Normalizer.Form.NFD).replaceAll("[\\u0300-\\u036f]", ""),
			Normalizer.Form.NFC
		)
			.replace("œ", "oe")
			.replace("Œ", "OE")
			.replace("æ", "ae")
			.replace("Æ", "AE");
	}

	/** One space between words, none at the ends of the lines. */
	static String tidy(String s) {
		return s.replaceAll("[ \\t]{2,}", " ").replaceAll("[ \\t]+(?=\\n|$)|(?<=\\n)[ \\t]+|^[ \\t]+", "");
	}

	// ----- The bar -----

	private String selection() {
		InputConnection c = k.field();
		CharSequence s = c == null ? null : c.getSelectedText(0);
		return s == null || s.length() > LONGEST ? "" : s.toString();
	}

	/** Fills the bar for the selection. False when nothing is selected. */
	boolean offer(List<Tip> l) {
		if (!Store.prefs(k).getBoolean(ON, true)) return false;
		final String s = selection();
		if (s.trim().isEmpty()) return false;
		Tip star = new Tip("", "Hotstring", null) {
			public void run() {
				make();
			}
		};
		star.left = Hotstrings.MAGIC;
		star.change = true;
		l.add(star);
		String turned = turned(s),
			low = s.toLowerCase(Locale.getDefault());
		if (!turned.equals(s)) change(
			l,
			turned.equals(low) ? "abc" : turned.equals(s.toUpperCase(Locale.getDefault())) ? "ABC" : "Abc",
			turned
		);
		change(l, quoted(s).length() < s.length() ? "Sans « »" : "« »", quoted(s));
		if (!tidy(s).equals(s)) change(l, "Espaces", tidy(s));
		if (!bare(s).equals(s)) change(l, "é → e", bare(s));
		return true;
	}

	private void change(List<Tip> l, String label, final String to) {
		Tip t = new Tip("", label, null) {
			public void run() {
				replace(to);
			}
		};
		t.change = true;
		l.add(t);
	}

	/** Writes over the selection and selects the result, so that several changes can follow. */
	private void replace(String to) {
		InputConnection c = k.field();
		if (c == null) return;
		k.changing();
		ExtractedText t = c.getExtractedText(new ExtractedTextRequest(), 0);
		c.beginBatchEdit();
		c.commitText(to, 1);
		if (t != null) {
			int from = t.startOffset + Math.min(t.selectionStart, t.selectionEnd);
			c.setSelection(from, from + to.length());
		}
		c.endBatchEdit();
		k.followed();
	}

	// ----- A hotstring of the selection -----

	boolean making() {
		return input != null && k.writes(input);
	}

	/** Asks for the abbreviation of the selection. False when nothing is selected. */
	boolean make() {
		String s = Store.prefs(k).getBoolean(ON, true) ? selection().trim() : "";
		if (s.isEmpty()) return false;
		text = s;
		input = new PageInput(
			k.keys(),
			new Runnable() {
				public void run() {
					k.followed();
				}
			}
		);
		k.aside(input);
		k.followed();
		return true;
	}

	/** The bar while the abbreviation is typed: what it will write, and the way out. */
	void ask(List<Tip> l) {
		final String s = input.toString().trim();
		boolean bad = s.indexOf('=') >= 0;
		l.add(
			new Tip("", "Annuler", null) {
				public void run() {
					stop();
					k.followed();
				}
			}
		);
		l.add(
			new Tip(
				"",
				bad ? "Sans le signe =" : s.isEmpty() ? "Abréviation à taper…" : s + Hotstrings.MAGIC + " → " + one(text),
				null
			) {
				public void run() {
					save();
				}
			}
		);
	}

	/** A text on one line, short enough for the bar. */
	static String one(String s) {
		String t = s.replaceAll("\\s+", " ");
		return t.length() > SHOWN ? t.substring(0, SHOWN).trim() + "…" : t;
	}

	/** Keeps the hotstring; one of the same abbreviation gives its place. */
	void save() {
		String s = input.toString().trim();
		if (s.isEmpty() || s.indexOf('=') >= 0) return;
		String key = s + Hotstrings.MAGIC;
		StringBuilder b = new StringBuilder();
		for (String line : Store.mine(k).split("\n")) {
			int i = line.indexOf('=');
			if (i > 0 && !line.substring(0, i).trim().equals(key)) b.append(line).append('\n');
		}
		b.append(key).append(" = ").append(text.replace("\n", "\\n")).append('\n');
		Store.prefs(k).edit().putString("mine", b.toString()).apply();
		stop();
		k.said(key + " écrit maintenant ce texte");
	}

	void stop() {
		if (input == null) return;
		if (making()) k.aside(null);
		input = null;
		text = null;
	}
}

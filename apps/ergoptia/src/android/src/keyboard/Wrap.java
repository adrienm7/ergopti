package keyboard;

import android.content.SharedPreferences;
import android.view.inputmethod.ExtractedText;
import android.view.inputmethod.ExtractedTextRequest;
import android.view.inputmethod.InputConnection;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;

/**
 * A sign typed over a selected text goes on both sides of it instead of replacing it. The pairs, and those that wrap
 * until the user chooses, are the ones of the computers (wrap_symbols.json).
 */
final class Wrap {

	static final String ON = "wrap";
	/** Followed by the name of a group: whether its pairs wrap. */
	static final String GROUP = "wrap_";
	private static final char NO_BREAK = '\u00a0',
		NARROW = '\u202f';

	/** What goes at the left and at the right. */
	final String left, right;

	/** The groups that wrap: those the user chose, else those of the computers. */
	static List<String> groups(SharedPreferences p) {
		List<String> l = new ArrayList<String>();
		for (int i = 0; i < Shared.WrapSymbols.GROUPS_ID.length; i++) if (
			p.getBoolean(GROUP + Shared.WrapSymbols.GROUPS_ID[i], Shared.WrapSymbols.GROUPS_USUAL[i])
		) l.add(Shared.WrapSymbols.GROUPS_ID[i]);
		return l;
	}

	/** The pair itself, with its spaces as they are written. */
	Wrap(String left, String right) {
		this.left = left;
		this.right = right;
	}

	/**
	 * The pair a sign belongs to, whichever of its two signs it is, or null. When two pairs share a sign the later one of
	 * the catalog has it, and a group that is off takes none.
	 *
	 * @param typed What the key writes, with the space that a French layout puts beside « and ».
	 * @param groups The groups that wrap.
	 */
	static Wrap of(String typed, Collection<String> groups) {
		String sign = bare(typed);
		if (sign.isEmpty()) return null;
		char space = typed.indexOf(NARROW) >= 0 ? NARROW : NO_BREAK;
		for (int i = Shared.WrapSymbols.PAIRS_LEFT.length - 1; i >= 0; i--) {
			String l = Shared.WrapSymbols.PAIRS_LEFT[i],
				r = Shared.WrapSymbols.PAIRS_RIGHT[i];
			if (
				groups.contains(Shared.WrapSymbols.PAIRS_GROUP[i]) && (sign.equals(bare(l)) || sign.equals(bare(r)))
			) return new Wrap(l.replace(' ', space), r.replace(' ', space));
		}
		return null;
	}

	/** A sign without the spaces beside it; a space alone is no sign. */
	private static String bare(String s) {
		int from = 0,
			to = s.length();
		while (from < to && blank(s.charAt(from))) from++;
		while (to > from && blank(s.charAt(to - 1))) to--;
		return s.substring(from, to);
	}

	private static boolean blank(char c) {
		return Character.isWhitespace(c) || c == NO_BREAK || c == NARROW;
	}

	/**
	 * Puts the pair around the selection and leaves the text selected between them, so that another sign can follow. The
	 * spaces at its ends stay outside. The text itself is not written again: its bold and its colors stay.
	 *
	 * @return False when nothing but spaces is selected, or when the application tells nothing of it.
	 */
	boolean around(InputConnection c) {
		CharSequence s = c.getSelectedText(0);
		ExtractedText t = c.getExtractedText(new ExtractedTextRequest(), 0);
		int from = 0,
			to = s == null ? 0 : s.length();
		while (from < to && blank(s.charAt(from))) from++;
		while (to > from && blank(s.charAt(to - 1))) to--;
		if (from == to) return false;
		if (t == null || t.selectionStart < 0 || t.selectionEnd < 0) {
			c.commitText(s.subSequence(0, from) + left + s.subSequence(from, to) + right + s.subSequence(to, s.length()), 1);
			return true;
		}
		int start = t.startOffset + Math.min(t.selectionStart, t.selectionEnd),
			a = start + from,
			b = start + to;
		c.beginBatchEdit();
		// The end first: what is written there moves nothing before it.
		c.setSelection(b, b);
		c.commitText(right, 1);
		c.setSelection(a, a);
		c.commitText(left, 1);
		c.setSelection(a + left.length(), b + left.length());
		c.endBatchEdit();
		return true;
	}
}

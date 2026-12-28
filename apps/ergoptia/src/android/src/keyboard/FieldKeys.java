package keyboard;

import android.view.inputmethod.EditorInfo;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/**
 * The keys a field asks for: « / » and « .com » beside Space for the address of a site, « @ » and « .com » for that of a
 * person. Space, of no use there, gives them their place, so that no other key moves.
 */
final class FieldKeys {

	enum Kind {
		SITE("/"),
		MAIL("@");

		final String first;

		Kind(String first) {
			this.first = first;
		}
	}

	static final String ON = "fieldKeys",
		END = ".com";
	private static final List<String> ENDS = Arrays.asList(".fr", ".org", ".net", ".eu", ".be", ".ch", ".ca");
	/** How wide each one is, in keys and as a share of Space, which keeps the larger half; none on a Space too narrow. */
	private static final float WIDE = 1.1f,
		SHARE = .27f,
		LEAST = 2;

	private FieldKeys() {}

	/** What this field takes, or null for a text like another. */
	static Kind of(EditorInfo a) {
		return Mails.site(a) ? Kind.SITE : Mails.field(a) ? Kind.MAIL : null;
	}

	/** Puts them at both sides of Space, or of the two that a split keyboard has. */
	static void fit(Board b, Kind kind) {
		if (kind == null) return;
		Board.Key left = null,
			right = null;
		for (Board.Key k : b.keys) {
			if (k.kind != Board.SPACE || k.w < LEAST) continue;
			if (left == null || k.x < left.x) left = k;
			if (right == null || k.x > right.x) right = k;
		}
		if (left == null) return;
		float before = Math.min(WIDE, left.w * SHARE),
			after = Math.min(WIDE, right.w * SHARE);
		b.key(Board.TEXT, kind.first, left.x, left.y, before).h = left.h;
		left.x += before;
		left.w -= before;
		right.w -= after;
		Board.Key end = b.key(Board.TEXT, END, right.x + right.w, right.y, after);
		end.h = right.h;
		// Written whole, as a paste is: letter by letter, a dot would end a word.
		end.label = END;
	}

	/** What a long press on a key that writes this text gives besides, in a field of digits or of an address. */
	static List<String> more(String text, Pad.Kind pad) {
		if (text.equals(END)) return ENDS;
		if (pad == null) return Collections.<String>emptyList();
		boolean phone = pad == Pad.Kind.PHONE,
			amount = pad == Pad.Kind.AMOUNT;
		// As on a telephone: a pause, and a wait before the digits that follow.
		if (phone && text.equals("*")) return Arrays.asList(",", ";");
		if (phone && text.equals("0")) return Collections.singletonList("+");
		if (amount && text.equals("0")) return Arrays.asList("00", "000");
		if (amount && text.equals("-")) return Collections.singletonList("+");
		if (pad == Pad.Kind.DATE && text.equals("/")) return Arrays.asList("-", ".");
		return Collections.<String>emptyList();
	}
}

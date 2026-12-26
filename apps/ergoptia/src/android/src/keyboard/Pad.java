package keyboard;

import android.content.SharedPreferences;
import android.text.InputType;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** The keys shown in a field that only takes digits: a code, an amount, a telephone number, a date. */
final class Pad {

	enum Kind {
		/** Digits alone: a code received by message, a quantity. */
		DIGITS,
		/** The same, hidden while it is typed. */
		SECRET,
		/** Digits with a minus or a separator. */
		AMOUNT,
		PHONE,
		DATE,
	}

	static final String ON = "pad",
		ORDER = "padOrder",
		SHAPE = "padShape",
		SIDES = "padSides",
		LETTERS = "padLetters",
		MIXED = "padMixed",
		WIDTH = "padWidth",
		PLACE = "padPlace",
		HEIGHT = "padHeight",
		TEXT = "padText";
	static final String[] ORDERS = { "phone", "calculator" },
		ORDER_NAMES = { "Téléphone : 1 2 3 en haut", "Calculatrice : 7 8 9 en haut" },
		SHAPES = { "keys", "round", "bare" },
		SHAPE_NAMES = { "Comme les autres touches", "Rondes", "Chiffres seuls, sans fond" },
		SIDE = { "left", "right", "none" },
		SIDE_NAMES = { "Outils à gauche, Effacer à droite", "Effacer à gauche, outils à droite", "Sans outils" },
		LETTER = { "phone", "always", "never" },
		LETTER_NAMES = { "Pour un numéro de téléphone", "Toujours", "Jamais" },
		PLACES = { "center", "left", "right" },
		PLACE_NAMES = { "Au centre", "À gauche", "À droite" };
	static final int WIDTH_USUAL = 60,
		HEIGHT_USUAL = 64,
		TEXT_USUAL = 115;
	private static final String[] UNDER = { "", "", "ABC", "DEF", "GHI", "JKL", "MNO", "PQRS", "TUV", "WXYZ" };
	private static final float DIGIT = 1.5f;

	/** A code of four to eight digits, alone or in a message, spaced or not. */
	private static final Pattern CODE = Pattern.compile(
		"(?<![\\d.,/:+])(?<!\\d[ -])\\d(?:[  -]?\\d){3,7}(?![  -]?\\d|[/:]|[.,]\\d)"
	);

	/** A longer text is no message with a code. */
	private static final int MESSAGE_LONGEST = 1000;

	private Pad() {}

	/** What this field takes, or null when it takes letters. */
	static Kind of(int type) {
		int c = type & InputType.TYPE_MASK_CLASS;
		if (c == InputType.TYPE_CLASS_PHONE) return Kind.PHONE;
		if (c == InputType.TYPE_CLASS_DATETIME) return Kind.DATE;
		if (c != InputType.TYPE_CLASS_NUMBER) return null;
		if ((type & InputType.TYPE_MASK_VARIATION) == InputType.TYPE_NUMBER_VARIATION_PASSWORD) return Kind.SECRET;
		return (type & (InputType.TYPE_NUMBER_FLAG_SIGNED | InputType.TYPE_NUMBER_FLAG_DECIMAL)) != 0
			? Kind.AMOUNT
			: Kind.DIGITS;
	}

	/** The digits of the code a copied text holds, or null when it holds none or several. */
	static String code(String text) {
		if (text == null || text.length() > MESSAGE_LONGEST) return null;
		Matcher m = CODE.matcher(text);
		if (!m.find()) return null;
		String r = m.group().replaceAll("\\D", "");
		return m.find() ? null : r;
	}

	/** The digits in the order of their keys, the last one alone on its row; mixed when the user asks it for secrets. */
	static List<Integer> order(SharedPreferences p, Kind kind) {
		List<Integer> r = new ArrayList<Integer>();
		boolean calculator = p.getString(ORDER, ORDERS[0]).equals(ORDERS[1]);
		for (int row = 0; row < 3; row++) for (int i = 1; i < 4; i++) r.add((calculator ? 2 - row : row) * 3 + i);
		r.add(0);
		if (kind == Kind.SECRET && p.getBoolean(MIXED, false)) Collections.shuffle(r, new java.security.SecureRandom());
		return r;
	}

	static Board board(SharedPreferences p, Kind kind, List<Integer> order) {
		Board b = new Board();
		String sides = p.getString(SIDES, SIDE[0]),
			letters = p.getString(LETTERS, LETTER[0]);
		boolean tools = !sides.equals("none"),
			swapped = sides.equals("right"),
			under = letters.equals("always") || (letters.equals("phone") && kind == Kind.PHONE);
		float from = tools || swapped ? 1 : 0,
			end = from + 3 * DIGIT,
			first = 0,
			last = end;
		if (tools) {
			int[] kinds = { Board.PAGE, Board.CLIPS, Board.PASTE, Board.ALL };
			for (int i = 0; i < 4; i++) b.key(kinds[i], null, swapped ? last : first, i, 1);
		}
		for (int i = 0; i < 10; i++) {
			int digit = order.get(i);
			Board.Key k = b.key(Board.TEXT, String.valueOf(digit), from + (i == 9 ? 1 : i % 3) * DIGIT, i / 3, DIGIT);
			if (under) k.under = UNDER[digit];
		}
		String[] corners =
			kind == Kind.AMOUNT
				? new String[] { ",", "." }
				: kind == Kind.PHONE
					? new String[] { "*", "#" }
					: kind == Kind.DATE
						? new String[] { "/", ":" }
						: null;
		for (int i = 0; i < 2; i++) {
			float x = from + i * 2 * DIGIT;
			if (corners != null) b.key(Board.TEXT, corners[i], x, 3, DIGIT);
			else b.key(tools ? (i == 0 ? Board.LEFT : Board.RIGHT) : i == 0 ? Board.PAGE : Board.PASTE, null, x, 3, DIGIT);
		}
		float x = swapped ? first : last;
		String sign = kind == Kind.PHONE ? "+" : kind == Kind.AMOUNT || kind == Kind.DATE ? "-" : null;
		Board.Key back = b.key(Board.BACK, null, x, 0, 1);
		if (sign == null) {
			back.h = 2;
			b.key(Board.ENTER, null, x, 2, 1).h = 2;
		} else {
			b.key(Board.TEXT, sign, x, 1, 1);
			b.key(tools ? Board.UNDO : Board.PAGE, null, x, 2, 1);
			b.key(Board.ENTER, null, x, 3, 1);
		}
		b.width = end + 1;
		b.rows = 4;
		return b;
	}
}

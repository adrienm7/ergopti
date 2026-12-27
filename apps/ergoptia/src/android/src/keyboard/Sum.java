package keyboard;

import java.math.BigDecimal;
import java.math.MathContext;
import java.math.RoundingMode;
import java.text.DecimalFormatSymbols;

/** The result of what is written before « = »: numbers, + − × ÷, parentheses and percents, with their usual order. */
final class Sum {

	static final String ON = "sums";
	/** More digits than anyone reads at a glance. */
	private static final int DIGITS = 12;
	private static final String SIGNS = "+-−–*×x/÷:";

	private final String s;
	private int at;
	private boolean worked;

	private Sum(String s) {
		this.s = s;
	}

	/** The result of the sum that this text ends with, « = » included, or null when it ends with none. */
	static String of(String before) {
		String t = before.trim();
		if (!t.endsWith("=")) return null;
		int end = t.length() - 1,
			from = end;
		while (from > 0 && belongs(t.charAt(from - 1))) from--;
		String sum = t.substring(from, end);
		// « Total : 12 + 3 = », or a list whose lines begin with a dash.
		int first = 0;
		while (first < sum.length() && opens(sum, first)) first++;
		sum = sum.substring(first);
		from += first;
		// « x » is a times sign between numbers only, and what follows a letter is no sum: « f(2) = », « max2+1 = ».
		if (from > 0 && Character.isLetterOrDigit(t.charAt(from - 1))) return null;
		StringBuilder b = new StringBuilder();
		for (char x : sum.toCharArray()) if (!Character.isWhitespace(x) && !Character.isSpaceChar(x)) b.append(x);
		boolean comma = b.indexOf(",") >= 0,
			point = b.indexOf(".") >= 0;
		// Both: one of them parts the thousands, and nothing says which.
		if (comma && point) return null;
		Sum r = new Sum(b.toString().replace(',', '.'));
		try {
			BigDecimal v = r.terms();
			if (r.at < r.s.length() || !r.worked) return null;
			v = v.round(new MathContext(DIGITS, RoundingMode.HALF_UP));
			String text = (v.signum() == 0 ? BigDecimal.ZERO : v.stripTrailingZeros()).toPlainString();
			if (text.length() > 2 * DIGITS) return null;
			boolean asComma = comma || (!point && DecimalFormatSymbols.getInstance().getDecimalSeparator() == ',');
			return asComma ? text.replace('.', ',') : text;
		} catch (ArithmeticException e) {
			return null; // Divided by nothing.
		} catch (NumberFormatException e) {
			return null; // It looked like a sum, and is a date, a version or a dash.
		}
	}

	/** Whether this sign belongs to the text before the sum. */
	private static boolean opens(String sum, int i) {
		char x = sum.charAt(i);
		boolean apart = i + 1 < sum.length() && Character.isSpaceChar(sum.charAt(i + 1));
		return Character.isSpaceChar(x) || ":,.)".indexOf(x) >= 0 || (minus(x) && apart);
	}

	private static boolean belongs(char x) {
		return (
			(x >= '0' && x <= '9') ||
			".,()% ".indexOf(x) >= 0 ||
			SIGNS.indexOf(x) >= 0 ||
			(Character.isSpaceChar(x) && x != '\n')
		);
	}

	private char sign() {
		return at < s.length() ? s.charAt(at) : 0;
	}

	private static boolean minus(char x) {
		return x == '-' || x == '−' || x == '–';
	}

	private BigDecimal terms() {
		BigDecimal v = factors(null);
		for (char x = sign(); x == '+' || minus(x); x = sign()) {
			at++;
			worked = true;
			BigDecimal w = factors(v);
			v = x == '+' ? v.add(w) : v.subtract(w);
		}
		return v;
	}

	/** @param of What a percent alone is taken from: « 80 + 10 % » is 88. */
	private BigDecimal factors(BigDecimal of) {
		BigDecimal v = one();
		boolean alone = true;
		for (char x = sign(); x != 0 && x != '%' && !minus(x) && SIGNS.indexOf(x) > 0; x = sign()) {
			at++;
			worked = true;
			alone = false;
			BigDecimal w = percent(one(), null);
			v = x == '/' || x == '÷' || x == ':' ? v.divide(w, MathContext.DECIMAL64) : v.multiply(w);
		}
		return percent(v, alone ? of : null);
	}

	private BigDecimal percent(BigDecimal v, BigDecimal of) {
		if (sign() != '%') return v;
		at++;
		worked = true;
		BigDecimal part = v.movePointLeft(2);
		return of == null ? part : of.multiply(part);
	}

	private BigDecimal one() {
		if (minus(sign())) {
			at++;
			return one().negate();
		}
		if (sign() == '(') {
			at++;
			BigDecimal v = terms();
			if (sign() != ')') throw new NumberFormatException("open");
			at++;
			return v;
		}
		int from = at;
		while ((sign() >= '0' && sign() <= '9') || sign() == '.') at++;
		return new BigDecimal(s.substring(from, at));
	}
}

package keyboard;

import java.math.BigDecimal;
import java.math.MathContext;
import java.math.RoundingMode;
import java.text.DecimalFormatSymbols;
import java.util.ArrayList;
import java.util.List;

/**
 * The result of what is written before « = »: numbers, + − × ÷, powers, parentheses, percents and functions, with their
 * usual order. The rule of typed_sum.lua, held to the same cases.
 */
final class Sum {

	static final String ON = "sums";
	/** More digits than anyone reads at a glance. */
	private static final int DIGITS = Shared.Tuning.SUMS_DIGITS;
	private static final BigDecimal PI = new BigDecimal("3.14159265358979323846"),
		E = new BigDecimal("2.71828182845904523536"),
		HALF_TURN = BigDecimal.valueOf(180);
	/** What a number multiplies without a sign when it touches it: « 2(3+4) », « 2π ». */
	private static final String IMPLICIT = "(π√" + SumTokens.CONSTANT + SumTokens.FUNCTION;

	private final List<SumTokens.Token> tokens;
	private int at, angles;
	private boolean worked;

	private Sum(List<SumTokens.Token> tokens) {
		this.tokens = tokens;
	}

	/** The result of the sum that this text ends with, « = » included, or null when it ends with none. */
	static String of(String before) {
		String t = before.trim();
		if (!t.endsWith("=")) return null;
		SumText text = new SumText(t.substring(0, t.length() - 1));
		int from = text.start();
		if (from < 0) return null;
		boolean decimalComma = DecimalFormatSymbols.getInstance().getDecimalSeparator() == ',';
		try {
			SumTokens read = new SumTokens(text, from, decimalComma);
			// Both: one of them parts the thousands, and nothing says which.
			if ((read.comma && read.point) || read.moment()) return null;
			Sum r = new Sum(read.all);
			BigDecimal v = r.terms();
			if (r.at < r.tokens.size() || !r.worked) return null;
			String result = written(v);
			if (result.length() > 2 * DIGITS) return null;
			return read.comma || (!read.point && decimalComma) ? result.replace('.', ',') : result;
		} catch (ArithmeticException e) {
			return null; // Divided by nothing, or past what a result may reach.
		} catch (NumberFormatException e) {
			return null; // It looked like a sum, and is a version, a name or a dash.
		}
	}

	private static String written(BigDecimal v) {
		BigDecimal kept = v.round(new MathContext(DIGITS, RoundingMode.HALF_UP));
		return (kept.signum() == 0 ? BigDecimal.ZERO : kept.stripTrailingZeros()).toPlainString();
	}

	/** The kind of the next token, 0 after the last. */
	private char kind() {
		return at < tokens.size() ? tokens.get(at).kind : 0;
	}

	private boolean take(char kind) {
		if (kind() != kind) return false;
		at++;
		return true;
	}

	private void close() {
		if (!take(')')) throw new NumberFormatException("open");
	}

	private BigDecimal terms() {
		BigDecimal v = factors(null);
		for (char x = kind(); x == '+' || x == '-'; x = kind()) {
			at++;
			worked = true;
			BigDecimal w = factors(v);
			v = SumFunctions.bounded(x == '+' ? v.add(w, SumFunctions.STEP) : v.subtract(w, SumFunctions.STEP));
		}
		return v;
	}

	/** @param of What a percent alone is taken from: « 80 + 10 % » is 88. */
	private BigDecimal factors(BigDecimal of) {
		BigDecimal v = signed();
		boolean alone = true,
			divided = false;
		for (; ; alone = false, worked = true) {
			if (take('*')) v = v.multiply(percent(signed(), null), SumFunctions.STEP);
			else if (take('/')) {
				divided = true;
				v = v.divide(percent(signed(), null), SumFunctions.STEP);
			} else if (implicit(divided)) v = v.multiply(raised(), SumFunctions.STEP);
			else return percent(v, alone ? of : null);
			SumFunctions.bounded(v);
		}
	}

	/** Whether a product without its sign comes next. */
	private boolean implicit(boolean divided) {
		if (kind() == 0 || IMPLICIT.indexOf(kind()) < 0) return false;
		// « 6/2(1+2) » is 9 for some and 1 for others.
		if (!tokens.get(at).tight || divided || tokens.get(at - 1).kind == '%') throw new NumberFormatException("two ways");
		return true;
	}

	private BigDecimal percent(BigDecimal v, BigDecimal of) {
		if (!take('%')) return v;
		worked = true;
		BigDecimal part = v.movePointLeft(2);
		return of == null ? part : SumFunctions.bounded(of.multiply(part, SumFunctions.STEP));
	}

	private BigDecimal signed() {
		return take('-') ? signed().negate() : raised();
	}

	/** One value and what touches it: « 5² », « 5! », « 30° ». */
	private BigDecimal raised() {
		BigDecimal v = one();
		if (take(SumTokens.RAISED)) {
			worked = true;
			v = SumFunctions.power(v, tokens.get(at - 1).value);
		} else if (take('!')) {
			worked = true;
			v = SumFunctions.factorial(v);
		} else if (take('°')) {
			// Outside a sine, « 20° » is a temperature.
			if (angles == 0) throw new NumberFormatException("degrees");
			v = v.multiply(PI).divide(HALF_TURN, SumFunctions.STEP);
		}
		if (!take('^')) return v;
		worked = true;
		return SumFunctions.power(v, signed());
	}

	private BigDecimal one() {
		char kind = kind();
		if (kind == 0) throw new NumberFormatException("end");
		SumTokens.Token token = tokens.get(at++);
		if (kind == SumTokens.NUMBER) return token.value;
		if (kind == 'π') return PI;
		if (kind == SumTokens.CONSTANT) return token.name.equals("e") ? E : PI;
		if (kind == SumTokens.FUNCTION) return call(token.name);
		if (kind == '√') {
			worked = true;
			BigDecimal v = one();
			// « √9! » is read in two ways.
			if (kind() == '!') throw new NumberFormatException("two ways");
			return SumFunctions.root(v);
		}
		if (kind != '(') throw new NumberFormatException("sign");
		BigDecimal v = terms();
		close();
		return v;
	}

	private BigDecimal call(String name) {
		worked = true;
		int angle = SumFunctions.angled(name) ? 1 : 0;
		at++; // Its parenthesis, which made it a function.
		angles += angle;
		List<BigDecimal> arguments = new ArrayList<BigDecimal>();
		do {
			arguments.add(terms());
		} while (take(';'));
		close();
		angles -= angle;
		return SumFunctions.call(name, arguments);
	}
}

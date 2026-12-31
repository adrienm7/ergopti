package keyboard;

import java.math.BigDecimal;
import java.math.MathContext;
import java.math.RoundingMode;
import java.util.List;

/** The functions, the powers and the factorials of a sum. An ArithmeticException says that there is no value. */
final class SumFunctions {

	/** What a step keeps, more than any result shows. */
	static final MathContext STEP = MathContext.DECIMAL128;
	/** An exponent longer than this is past what a sum may reach. */
	static final int EXPONENT_DIGITS = Shared.Tuning.SUMS_EXPONENT_DIGITS;
	/** The largest magnitude of a number or a step: what the numbers of the iPhone hold. */
	private static final BigDecimal LARGEST = BigDecimal.ONE.movePointRight(38);
	/** The digits a double holds for certain: past them, the zero of a sine is no zero. */
	private static final MathContext CERTAIN = new MathContext(15, RoundingMode.HALF_UP);
	/** Below this, a sine or a cosine is the zero its angle stands for. */
	private static final double NEAR_ZERO = 1e-14;
	private static final int MOST_POWER = Shared.Tuning.SUMS_MOST_POWER,
		MOST_FACTORIAL = Shared.Tuning.SUMS_MOST_FACTORIAL,
		MOST_PLACES = Shared.Tuning.SUMS_DIGITS;

	private SumFunctions() {}

	static BigDecimal bounded(BigDecimal v) {
		if (v.abs().compareTo(LARGEST) >= 0) throw new ArithmeticException("large");
		return v;
	}

	/** What a computation in doubles gives. */
	private static BigDecimal of(double v) {
		if (Double.isNaN(v) || Double.isInfinite(v)) throw new ArithmeticException("none");
		return bounded(new BigDecimal(v).round(CERTAIN));
	}

	static BigDecimal power(BigDecimal base, BigDecimal exponent) {
		boolean whole = exponent.stripTrailingZeros().scale() <= 0;
		// 0^0 has no value, a root of a negative number none here.
		if ((base.signum() == 0 && exponent.signum() <= 0) || (base.signum() < 0 && !whole)) throw new ArithmeticException(
			"none"
		);
		if (!whole || exponent.abs().compareTo(BigDecimal.valueOf(MOST_POWER)) > 0) return of(
			Math.pow(base.doubleValue(), exponent.doubleValue())
		);
		return bounded(base.pow(exponent.intValueExact(), STEP));
	}

	static BigDecimal factorial(BigDecimal v) {
		if (v.signum() < 0 || v.compareTo(BigDecimal.valueOf(MOST_FACTORIAL)) > 0) throw new ArithmeticException("none");
		BigDecimal product = BigDecimal.ONE;
		for (int i = v.intValueExact(); i > 1; i--) product = product.multiply(BigDecimal.valueOf(i));
		return bounded(product);
	}

	static BigDecimal root(BigDecimal v) {
		if (v.signum() < 0) throw new ArithmeticException("none");
		return of(Math.sqrt(v.doubleValue()));
	}

	/** A sine or a cosine, its zeros exact. */
	private static double wave(double v) {
		return Math.abs(v) < NEAR_ZERO ? 0 : v;
	}

	/** Whether it takes several arguments, which a comma may part. */
	static boolean several(String name) {
		return name.equals("min") || name.equals("max") || name.equals("round");
	}

	/** Whether it takes an angle, in radians unless « ° » is written. */
	static boolean angled(String name) {
		return name.equals("sin") || name.equals("cos") || name.equals("tan");
	}

	private static BigDecimal rounded(BigDecimal v, int places) {
		if (places < 0 || places > MOST_PLACES) throw new ArithmeticException("none");
		return v.setScale(places, RoundingMode.HALF_UP);
	}

	/** min and max take two arguments at least: « 5 min(3) » is no minimum. */
	static BigDecimal call(String name, List<BigDecimal> a) {
		boolean compared = name.equals("min") || name.equals("max");
		if (compared ? a.size() < 2 : a.size() > (name.equals("round") ? 2 : 1)) throw new ArithmeticException("arguments");
		BigDecimal first = a.get(0);
		double v = first.doubleValue();
		switch (name) {
			case "abs":
				return first.abs();
			case "round":
				return rounded(first, a.size() > 1 ? a.get(1).intValueExact() : 0);
			case "min":
				return java.util.Collections.min(a);
			case "max":
				return java.util.Collections.max(a);
			case "sqrt":
				return root(first);
			case "exp":
				return of(Math.exp(v));
			case "ln":
				return of(Math.log(v));
			case "log":
				return of(Math.log10(v));
			case "sin":
				return of(wave(Math.sin(v)));
			case "cos":
				return of(wave(Math.cos(v)));
			default: // tan, the last name the data may give.
				return of(wave(Math.sin(v)) / wave(Math.cos(v)));
		}
	}
}

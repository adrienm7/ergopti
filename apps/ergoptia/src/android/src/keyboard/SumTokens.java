package keyboard;

import java.math.BigDecimal;
import java.util.ArrayList;
import java.util.List;

/** The text of a sum, cut into numbers, names and signs. A NumberFormatException says that it is no sum. */
final class SumTokens {

	/** A number, a constant, a function, a superscript, or a sign by its own character. */
	static final char NUMBER = '0',
		CONSTANT = 'c',
		FUNCTION = 'f',
		RAISED = 'r';

	static final class Token {

		final char kind;
		/** The value of a number or a superscript, or null. */
		BigDecimal value;
		/** The function or the constant, or null. */
		String name;
		/** How many digits a whole number has, 0 for any other. */
		int digits;
		/** Whether it is the « : » of « 10 : 4 » and of « 12:30 ». */
		boolean colon;
		/** Whether no space stands before it. */
		boolean tight;

		Token(char kind) {
			this.kind = kind;
		}
	}

	final List<Token> all = new ArrayList<Token>();
	boolean comma, point;

	private final SumText t;
	private final boolean decimalComma, semicolon;
	/** For each open parenthesis, whether it is one of min, max or round. */
	private final List<Boolean> calls = new ArrayList<Boolean>();
	private int at;

	SumTokens(SumText t, int from, boolean decimalComma) {
		this.t = t;
		this.decimalComma = decimalComma;
		this.semicolon = t.s.indexOf(';', from) >= 0;
		boolean tight = true;
		for (at = from; at < t.end; ) {
			if (t.space(at)) {
				at++;
				tight = false;
				continue;
			}
			Token next = next();
			if (next.kind == '(') {
				Token before = all.isEmpty() ? null : all.get(all.size() - 1);
				calls.add(before != null && before.kind == FUNCTION && SumFunctions.several(before.name));
			} else if (next.kind == ')' && !calls.isEmpty()) calls.remove(calls.size() - 1);
			next.tight = tight;
			tight = true;
			all.add(next);
		}
	}

	/**
	 * Whether the comma here parts two arguments: inside min, max and round, when a space follows it or where the
	 * language writes a point; never beside a semicolon.
	 */
	private boolean parts() {
		return (
			t.at(at) == ',' &&
			!calls.isEmpty() &&
			calls.get(calls.size() - 1) &&
			!semicolon &&
			(!decimalComma || t.space(at + 1))
		);
	}

	private Token next() {
		char x = t.at(at);
		if (t.digit(at) || (t.mark(at) && t.digit(at + 1) && !parts())) return number();
		if (t.raised(at) != 0) return raised();
		if (t.letter(at)) return word();
		// « 5 != » compares, in every programming language.
		if (x == '!' && at == t.end - 1) throw new NumberFormatException("compared");
		boolean power = x == '*' && t.at(at + 1) == '*',
			part = parts();
		at += power ? 2 : 1;
		Token token = new Token(part ? ';' : power ? '^' : plain(x));
		token.colon = x == ':';
		return token;
	}

	/** The sign that the parser knows for its look-alikes. */
	private static char plain(char x) {
		if (SumText.minus(x)) return '-';
		if (x == '×') return '*';
		if (x == '÷' || x == ':') return '/';
		if ("+*/^%()√π!°;".indexOf(x) < 0) throw new NumberFormatException("sign");
		return x;
	}

	/**
	 * A run of digits, with the thousands a space parts: a group after a space holds three digits, the ones before it
	 * three at most.
	 */
	private void digits(StringBuilder b) {
		for (int group = 0; ; at++) {
			if (t.digit(at)) {
				b.append(t.at(at));
				group++;
			} else if (
				t.space(at) && group <= 3 && t.digit(at + 1) && t.digit(at + 2) && t.digit(at + 3) && !t.digit(at + 4)
			) group = 0;
			else return;
		}
	}

	private Token number() {
		StringBuilder b = new StringBuilder();
		digits(b);
		int whole = b.length();
		if (t.mark(at) && !parts() && !t.space(at + 1)) {
			if (t.at(at) == ',') comma = true;
			else point = true;
			at++;
			whole = 0;
			b.append('.');
			if (t.digit(at)) digits(b);
		}
		if (t.exponent(at)) {
			b.append('e');
			at++;
			whole = 0;
			if (!t.digit(at)) {
				if (t.at(at) != '+') b.append('-');
				at++;
			}
			int from = b.length();
			for (; t.digit(at); at++) b.append(t.at(at));
			if (b.length() - from > SumFunctions.EXPONENT_DIGITS) throw new NumberFormatException("far");
		}
		Token token = new Token(NUMBER);
		token.value = SumFunctions.bounded(new BigDecimal(b.toString()));
		token.digits = whole;
		return token;
	}

	/** Several superscripts are one exponent. */
	private Token raised() {
		StringBuilder b = new StringBuilder();
		for (; t.raised(at) != 0; at++) b.append(t.raised(at));
		Token token = new Token(RAISED);
		token.value = new BigDecimal(b.toString());
		return token;
	}

	private Token word() {
		int last = t.wordEnd(at);
		String word = t.s.substring(at, last);
		SumText.Word kind = t.word(at, last);
		at = last;
		if (kind == SumText.Word.TIMES) return new Token('*');
		// « 5e3e4 »: a number has one exponent. What is no word of a sum ended the walk back before.
		if (kind == SumText.Word.EXPONENT) throw new NumberFormatException("word");
		Token token = new Token(kind == SumText.Word.FUNCTION ? FUNCTION : CONSTANT);
		token.name = kind == SumText.Word.FUNCTION ? SumText.function(word) : word.equals("e") ? "e" : "pi";
		return token;
	}

	private int digitsAt(int i) {
		return i < all.size() && all.get(i).kind == NUMBER ? all.get(i).digits : 0;
	}

	/** Whether no space parts these tokens, which all exist. */
	private boolean tight(int i, int count) {
		for (int j = i + 1; j < i + count; j++) if (!all.get(j).tight) return false;
		return true;
	}

	/**
	 * Whether a date or a time begins at this token: « 31/12/2026 », « 2026-12-31 », « 12:30 ». Three numbers parted by
	 * dashes are one only when one is a year.
	 */
	private boolean moment(int i) {
		int first = digitsAt(i),
			second = digitsAt(i + 2),
			third = digitsAt(i + 4);
		if (first == 0 || second == 0 || !tight(i, 3)) return false;
		Token sign = all.get(i + 1);
		if (sign.kind != '/' && sign.kind != '-') return false;
		if (sign.colon) return first <= 2 && second == 2;
		if (third == 0 || all.get(i + 3).kind != sign.kind || !tight(i, 5) || second > 2) return false;
		return (first == 4 && third <= 2) || (first <= 2 && third == 4) || (sign.kind == '/' && first <= 2 && third == 2);
	}

	/** Whether it holds a date or a time. */
	boolean moment() {
		for (int i = 0; i < all.size(); i++) if (moment(i)) return true;
		return false;
	}
}

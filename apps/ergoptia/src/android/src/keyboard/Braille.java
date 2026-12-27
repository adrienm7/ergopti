package keyboard;

import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** French braille of six dots, uncontracted: the fingers that press together make a cell. */
final class Braille extends Way {

	static final String ID = "braille";
	/** How long the other dots of a cell are waited for: 0 when all come together. */
	static final String PAUSE = "braillePause";
	private static final String[] LETTERS = Shared.Braille.LETTERS_TEXT,
		CELLS = Shared.Braille.LETTERS_DOTS,
		DIGITS = Shared.Braille.DIGITS_TEXT,
		DIGIT_CELLS = Shared.Braille.DIGITS_DOTS,
		SIGNS = Shared.Braille.PAIRS_TEXT,
		SIGN_CELLS = Shared.Braille.PAIRS_DOTS;

	private final SharedPreferences prefs;
	private final Handler hand = new Handler(Looper.getMainLooper());
	private String waiting = "";
	/** The first cell of a sign that has two. */
	private String half = "";
	private boolean number, capital, capitals;
	private final Runnable silence = new Runnable() {
		public void run() {
			cell();
		}
	};

	Braille(SharedPreferences prefs, Host host) {
		super(host);
		this.prefs = prefs;
	}

	/** The dots in their order, each once. */
	private static String sorted(String dots) {
		char[] all = dots.toCharArray();
		Arrays.sort(all);
		StringBuilder b = new StringBuilder();
		for (char c : all) if (b.length() == 0 || b.charAt(b.length() - 1) != c) b.append(c);
		return b.toString();
	}

	private static String find(String cell, String[] cells, String[] texts) {
		int i = Arrays.asList(cells).indexOf(cell);
		return i < 0 ? null : texts[i];
	}

	@Override
	void takes(String signal) {
		hand.removeCallbacks(silence);
		waiting = sorted(waiting + signal);
		int pause = prefs.getInt(PAUSE, 0);
		if (pause == 0) {
			cell();
			return;
		}
		hand.postDelayed(silence, pause);
		host.waits();
	}

	/** Reads the cell that is complete. */
	private void cell() {
		String cell = waiting;
		waiting = "";
		if (cell.isEmpty()) return;
		if (!half.isEmpty()) {
			String text = find(half + " " + cell, SIGN_CELLS, SIGNS);
			half = "";
			tell(text);
			return;
		}
		if (number) {
			String digit = find(cell, DIGIT_CELLS, DIGITS);
			if (digit != null) {
				host.wrote(digit);
				return;
			}
			String mark = find(cell, CELLS, LETTERS);
			// « 3,5 » and « 12.30 » are one number.
			number = ",".equals(mark) || ".".equals(mark);
			if (cell.equals(Shared.Braille.LETTER)) {
				host.waits();
				return;
			}
		}
		if (cell.equals(Shared.Braille.NUMBER)) number = true;
		else if (cell.equals(Shared.Braille.CAPITAL)) {
			// Twice, for all the letters up to the space.
			capitals = capital;
			capital = true;
		} else {
			String text = find(cell, CELLS, LETTERS);
			for (String pair : SIGN_CELLS) if (text == null && pair.startsWith(cell + " ")) half = cell;
			if (half.isEmpty()) {
				boolean upper = capital;
				capital = capitals;
				tell(text == null || !upper ? text : Hotstrings.upper(text));
				return;
			}
		}
		host.waits();
	}

	private void tell(String text) {
		if (text == null) host.refused();
		else host.wrote(text);
	}

	/** Takes back the dots that wait, else the sign announced; a letter written is for the usual Backspace. */
	@Override
	boolean back() {
		hand.removeCallbacks(silence);
		boolean any = !waiting.isEmpty() || !half.isEmpty() || capital || number;
		if (!waiting.isEmpty()) waiting = "";
		else if (any) forget();
		if (any) host.waits();
		return any;
	}

	private void forget() {
		half = "";
		number = capital = capitals = false;
	}

	/** A space or another key ends the numbers and the capitals too. */
	@Override
	void end() {
		hand.removeCallbacks(silence);
		cell();
		forget();
	}

	@Override
	void clear() {
		hand.removeCallbacks(silence);
		waiting = "";
		forget();
	}

	@Override
	List<String> offers() {
		List<String> l = new ArrayList<String>();
		if (!waiting.isEmpty()) {
			String text = find(waiting, number ? DIGIT_CELLS : CELLS, number ? DIGITS : LETTERS);
			l.add(points(waiting) + (text == null ? "" : "   " + text));
		} else if (!half.isEmpty()) l.add("Signe : " + points(half) + "…");
		else if (number) l.add("Chiffres");
		else if (capital) l.add(capitals ? "Capitales" : "Majuscule");
		return l;
	}

	private static String points(String cell) {
		return cell.replace("", " ").trim();
	}

	@Override
	String how(String letter) {
		String cell = find(letter, LETTERS, CELLS);
		return cell == null ? null : (cell.length() == 1 ? "point " : "points ") + points(cell);
	}

	@Override
	String help() {
		return "Les points d’une lettre se pressent ensemble : 1, 2, 3 à gauche, 4, 5, 6 à droite.";
	}
}

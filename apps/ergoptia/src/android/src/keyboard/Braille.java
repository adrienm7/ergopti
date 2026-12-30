package keyboard;

import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Map;

/**
 * Braille of six dots, in the code the settings choose: the fingers that press together make a cell. Letter by letter,
 * each cell is written as it comes; contracted, a word stands in the text as its cells read so far, and changes with
 * the next one.
 */
final class Braille extends Way {

	static final String ID = "braille";
	/** How long the other dots of a cell are waited for: 0 when all come together. */
	static final String PAUSE = "braillePause";

	private final SharedPreferences prefs;
	private final BrailleCode code;
	/** Reads whole words; null when the code has none, or where no word is expected. */
	private final BrailleWords words;
	private final Line line;
	/** The cells of the word, what they wrote, and the Shift it began with. */
	private final List<String> cells = new ArrayList<String>();
	private String shown = "";
	private int shift;
	private final Handler hand = new Handler(Looper.getMainLooper());
	private String waiting = "";
	/** The first cells of a sign that has several. */
	private String half = "";
	private boolean number, capital, capitals;
	/** Whether nothing is written yet since the last space: a quotation mark opens there. */
	private boolean first = true;
	private final Runnable silence = new Runnable() {
		public void run() {
			cell();
		}
	};

	/** @param line The text the words go to, or null where only letters are written. */
	Braille(SharedPreferences prefs, BrailleCode code, Line line, Host host) {
		super(host);
		this.prefs = prefs;
		this.code = code;
		this.line = line;
		words = line == null || !code.contracted ? null : new BrailleWords(code, line);
	}

	/** The dots in their order, each once. */
	private static String sorted(String dots) {
		char[] all = dots.toCharArray();
		Arrays.sort(all);
		StringBuilder b = new StringBuilder();
		for (char c : all) if (b.length() == 0 || b.charAt(b.length() - 1) != c) b.append(c);
		return b.toString();
	}

	@Override
	void takes(String signal) {
		hand.removeCallbacks(silence);
		waiting = sorted(waiting + signal);
		int pause = prefs.getInt(PAUSE, Shared.Defaults.BRAILLE_PAUSE);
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
		if (words != null) {
			adds(cell);
			return;
		}
		if (!half.isEmpty()) {
			String sign = half + " " + cell,
				text = code.pairs.get(sign);
			half = text == null && begins(sign) ? sign : "";
			if (half.isEmpty()) tell(text);
			else host.waits();
			return;
		}
		if (number) {
			String digit = code.digits.get(cell);
			if (digit != null) {
				tell(digit);
				return;
			}
			String mark = code.letters.get(cell);
			// « 3,5 » and « 12.30 » are one number.
			number = ",".equals(mark) || ".".equals(mark);
		}
		String dash = capital ? code.pairs.get(code.capital + " " + cell) : null;
		if (dash != null) {
			capital = capitals = false;
			tell(dash);
			return;
		}
		if (cell.equals(code.number)) number = true;
		else if (cell.equals(code.letter)) capital = capitals = false;
		else if (cell.equals(code.capital)) {
			// Twice, for all the letters up to the space.
			capitals = capital;
			capital = true;
		} else {
			String text = first && code.opens.containsKey(cell) ? code.opens.get(cell) : code.letters.get(cell);
			if (text == null && begins(cell)) half = cell;
			if (half.isEmpty()) {
				boolean upper = capital;
				capital = capitals;
				tell(text == null || !upper ? text : Hotstrings.upper(text));
				return;
			}
		}
		host.waits();
	}

	private boolean begins(String sign) {
		for (String pair : code.pairs.keySet()) if (pair.startsWith(sign + " ")) return true;
		return false;
	}

	private void tell(String text) {
		if (text == null) {
			host.refused();
			return;
		}
		first = false;
		host.wrote(text);
	}

	/** One more cell of a word. */
	private void adds(String cell) {
		// The cursor moved, or the application changed its text: the cells were those of another word.
		if (!line.before().endsWith(shown)) drops();
		if (cells.isEmpty()) shift = line.shift();
		cells.add(cell);
		shows();
	}

	/** Writes what the cells read so far; while they mean nothing, what they wrote before stays. */
	private void shows() {
		String text = cells.isEmpty() ? "" : words.read(cells);
		if (text != null) {
			if (shift > 0) text = shift > 1 ? Hotstrings.upper(text) : BrailleWords.title(text);
			int same = 0;
			while (same < Math.min(shown.length(), text.length()) && shown.charAt(same) == text.charAt(same)) same++;
			if (!text.equals(shown)) line.write(shown.length() - same, text.substring(same));
			shown = text;
		}
		host.waits();
	}

	private void drops() {
		cells.clear();
		shown = "";
	}

	/** Takes back the dots that wait, else the sign announced; a letter written is for the usual Backspace. */
	@Override
	boolean back() {
		hand.removeCallbacks(silence);
		if (waiting.isEmpty() && !cells.isEmpty() && line.before().endsWith(shown)) {
			cells.remove(cells.size() - 1);
			shows();
			return true;
		}
		boolean any = !waiting.isEmpty() || !half.isEmpty() || capital || number;
		if (!waiting.isEmpty()) waiting = "";
		else if (any) forget();
		if (any) host.waits();
		return any;
	}

	private void forget() {
		half = "";
		number = capital = capitals = false;
		first = true;
		drops();
	}

	/** A space or another key ends the numbers and the capitals too. */
	@Override
	void end() {
		hand.removeCallbacks(silence);
		cell();
		if (!cells.isEmpty() && words.read(cells) == null) host.refused();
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
			String text = (number ? code.digits : code.letters).get(waiting);
			l.add(points(waiting) + (text == null ? "" : "   " + text));
		} else if (!cells.isEmpty()) {
			// The word stands in the text, unless these cells have none.
			if (words.read(cells) == null) for (String c : cells) l.add(points(c));
		} else if (!half.isEmpty()) l.add(Shared.Texts.BRAILLE_PENDING.replace("{dots}", points(half)));
		else if (number) l.add("Chiffres");
		else if (capital) l.add(capitals ? "Capitales" : "Majuscule");
		return l;
	}

	private static String points(String cell) {
		return cell.replace("", " ").trim();
	}

	@Override
	String how(String letter) {
		for (Map.Entry<String, String> e : code.letters.entrySet())
			if (e.getValue().equals(letter)) return (e.getKey().length() == 1 ? "point " : "points ") + points(e.getKey());
		return null;
	}

	@Override
	String help() {
		return "Les points d’une lettre se pressent ensemble : 1, 2, 3 à gauche, 4, 5, 6 à droite.";
	}
}

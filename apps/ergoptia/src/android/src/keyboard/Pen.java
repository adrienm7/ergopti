package keyboard;

import android.content.SharedPreferences;
import android.content.res.AssetManager;
import android.os.Handler;
import android.os.Looper;
import java.io.BufferedInputStream;
import java.io.DataInputStream;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Letters drawn with a finger, one by one. A small network of one hidden layer reads where the lines go on a grid laid
 * over the letter (pen-net.cjs does the same and gives its weights), then the letters likely there decide between those
 * that look alike. Nothing drawn leaves this class.
 */
final class Pen extends Way {

	static final String ID = "pen";
	/** How long the next stroke of a letter is waited for. */
	static final String PAUSE = "penPause";
	static final int PAUSE_USUAL = Shared.Tuning.PEN_PAUSE_USUAL;
	/** The two sets, as the board names them: letters, or digits once the key of the signs is on. */
	private static final char LETTERS = '~',
		DIGITS = '#';
	private static final String FILE = "pen.bin";
	/** As in pen-net.cjs. */
	private static final int GRID = Shared.Tuning.PEN_GRID,
		TURNS = 8,
		CUTS = 24,
		CELLS = GRID * GRID * TURNS,
		INPUTS = CELLS + 8,
		MANY_STROKES = 4;
	private static final float LONG = Shared.Tuning.PEN_LONG,
		INSIDE = GRID - 1 - 1e-6f;
	/** What the letters likely there weigh beside the drawing, and the share of a letter no word has there: MeasurePen.java. */
	private static final double WEIGHT = .9,
		UNLIKELY = 1e-3;
	/** What the bar shows of a letter not ended yet. */
	private static final int SHOWN = Shared.Tuning.PEN_SHOWN;

	/** The weights, read once a letter is drawn. */
	private static final class Net {

		final String letters, digits;
		final int hidden, outputs;
		final float[] fromInput, bias, toOutput, outputBias;

		Net(DataInputStream in) throws IOException {
			letters = in.readUTF();
			digits = in.readUTF();
			hidden = in.readInt();
			outputs = letters.length() + digits.length();
			bias = floats(in, hidden);
			fromInput = layer(in, INPUTS, hidden);
			outputBias = floats(in, outputs);
			toOutput = layer(in, hidden, outputs);
		}

		private static float[] floats(DataInputStream in, int n) throws IOException {
			float[] r = new float[n];
			for (int i = 0; i < n; i++) r[i] = in.readFloat();
			return r;
		}

		/** One scale for each column, then a byte for each weight. */
		private static float[] layer(DataInputStream in, int inputs, int outputs) throws IOException {
			float[] scales = floats(in, outputs),
				r = new float[inputs * outputs];
			for (int i = 0; i < r.length; i++) r[i] = in.readByte() * scales[i % outputs];
			return r;
		}

		private static float[] through(float[] in, float[] bias, float[] weights) {
			float[] r = bias.clone();
			for (int i = 0; i < in.length; i++) if (in[i] > 0 || (in[i] < 0 && i >= CELLS)) for (
				int o = 0, w = i * r.length;
				o < r.length;
				o++, w++
			) r[o] += in[i] * weights[w];
			return r;
		}

		float[] scores(float[] letter) {
			float[] middle = through(letter, bias, fromInput);
			for (int i = 0; i < middle.length; i++) middle[i] = Math.max(0, middle[i]);
			return through(middle, outputBias, toOutput);
		}
	}

	private final SharedPreferences prefs;
	private final AssetManager assets;
	/** The letters likely to come, which the application keeps up to date. */
	private final Map<Character, Float> likely;
	private final Handler hand = new Handler(Looper.getMainLooper());
	private final List<String> strokes = new ArrayList<String>();
	/** Those likely when this letter began: the bar shows the letter since. */
	private Map<Character, Float> expected = new HashMap<Character, Float>();
	private Net net;
	private char set = LETTERS,
		wrong;
	private String read = "",
		wrote = "";
	private final Runnable silence = new Runnable() {
		public void run() {
			end();
		}
	};

	Pen(SharedPreferences prefs, AssetManager assets, Map<Character, Float> likely, Host host) {
		super(host);
		this.prefs = prefs;
		this.assets = assets;
		this.likely = likely;
	}

	/** Whether what is drawn on this key is a letter. */
	static boolean draws(String v) {
		return Way.is(v) && (v.charAt(1) == LETTERS || v.charAt(1) == DIGITS);
	}

	static String show(String signal) {
		return Shared.Texts.PEN_ZONE.replace(
			"{what}",
			signal.charAt(0) == DIGITS ? Shared.Texts.SIGNS_DIGIT : Shared.Texts.SIGNS_LETTER
		);
	}

	static String said(String signal) {
		return signal.charAt(0) == DIGITS ? "Zone où dessiner un chiffre" : "Zone où dessiner une lettre";
	}

	/** A finger that lands is the set alone, one that lifts has its points behind it, two characters each. */
	@Override
	void takes(String signal) {
		hand.removeCallbacks(silence);
		// The key of the signs was pressed in the middle: what was drawn before is a letter of its own.
		if (signal.charAt(0) != set) end();
		set = signal.charAt(0);
		if (strokes.isEmpty()) expected = new HashMap<Character, Float>(likely);
		if (signal.length() == 1) return;
		strokes.add(signal.substring(1));
		read = reads();
		hand.postDelayed(silence, prefs.getInt(PAUSE, PAUSE_USUAL));
		host.waits();
	}

	/** The letters it looks like, the nearest first; nothing when no line was drawn. */
	private String reads() {
		float[] letter = features(strokes);
		if (letter == null) return "";
		if (net == null) net = open();
		final float[] scores = net.scores(letter);
		String all = net.letters + net.digits;
		int from = set == LETTERS ? 0 : net.letters.length(),
			to = set == LETTERS ? net.letters.length() : all.length();
		final Map<Character, Double> by = new HashMap<Character, Double>();
		List<Character> l = new ArrayList<Character>();
		for (int i = from; i < to; i++) {
			char c = all.charAt(i);
			Float p = expected.get(c);
			double likely = expected.isEmpty() || set == DIGITS ? 0 : WEIGHT * Math.log((p == null ? 0 : p) + UNLIKELY);
			// Erased just before: it was read wrong, and would be again.
			if (c != wrong) l.add(c);
			by.put(c, scores[i] + likely);
		}
		Collections.sort(
			l,
			new java.util.Comparator<Character>() {
				public int compare(Character a, Character b) {
					return Double.compare(by.get(b), by.get(a));
				}
			}
		);
		StringBuilder b = new StringBuilder();
		for (char c : l) b.append(c);
		return b.toString();
	}

	private Net open() {
		try (DataInputStream in = new DataInputStream(new BufferedInputStream(assets.open(FILE)))) {
			return new Net(in);
		} catch (IOException e) {
			throw new IllegalStateException(FILE, e);
		}
	}

	/** Backspace: the letter not ended goes at once; after a letter, that one is not read again for the same drawing. */
	@Override
	boolean back() {
		if (strokes.isEmpty()) {
			wrong = wrote.isEmpty() ? 0 : wrote.charAt(0);
			wrote = "";
			return false;
		}
		clear();
		host.waits();
		return true;
	}

	@Override
	void end() {
		hand.removeCallbacks(silence);
		if (strokes.isEmpty()) {
			wrote = "";
			return;
		}
		strokes.clear();
		String text = read.isEmpty() ? null : read.substring(0, 1);
		read = "";
		wrong = 0;
		if (text == null) {
			host.refused();
			return;
		}
		host.wrote(text);
		wrote = text;
	}

	@Override
	void clear() {
		hand.removeCallbacks(silence);
		strokes.clear();
		read = wrote = "";
		wrong = 0;
	}

	@Override
	List<String> offers() {
		List<String> l = new ArrayList<String>();
		for (int i = 0; i < Math.min(SHOWN, read.length()); i++) l.add(read.substring(i, i + 1));
		return l;
	}

	@Override
	String how(String letter) {
		return letter.length() == 1 && letter.charAt(0) >= 'a' && letter.charAt(0) <= 'z'
			? "à dessiner dans la zone"
			: null;
	}

	@Override
	String help() {
		return "Une lettre à la fois, en grand : le doigt levé un instant la termine.";
	}

	// ----- What the network reads -----

	/** The box around a letter: its middle and its larger side. */
	private static final class Box {

		final float x, y, side, width, height;

		Box(List<String> strokes) {
			float left = Float.MAX_VALUE,
				top = Float.MAX_VALUE,
				right = 0,
				bottom = 0;
			for (String s : strokes)
				for (int i = 0; i < s.length(); i += 2) {
					left = Math.min(left, s.charAt(i));
					right = Math.max(right, s.charAt(i));
					top = Math.min(top, s.charAt(i + 1));
					bottom = Math.max(bottom, s.charAt(i + 1));
				}
			x = (left + right) / 2;
			y = (top + bottom) / 2;
			side = Math.max(right - left, bottom - top);
			width = (right - left) / side;
			height = (bottom - top) / side;
		}

		float x(String s, int i) {
			return (s.charAt(i) - x) / side;
		}

		float y(String s, int i) {
			return (s.charAt(i + 1) - y) / side;
		}
	}

	/** The lines on the grid, then what tells the whole; null when only a point was touched. */
	private static float[] features(List<String> strokes) {
		Box b = new Box(strokes);
		if (b.side == 0) return null;
		float[] r = new float[INPUTS];
		float total = 0;
		for (String s : strokes)
			for (int i = 2; i < s.length(); i += 2) {
				float x = b.x(s, i - 2),
					y = b.y(s, i - 2),
					dx = b.x(s, i) - x,
					dy = b.y(s, i) - y,
					length = (float) Math.hypot(dx, dy);
				if (length == 0) continue;
				total += length;
				int steps = (int) Math.ceil(length * CUTS);
				float turn = (float) ((Math.atan2(dy, dx) / (2 * Math.PI) + 1) * TURNS) % TURNS;
				for (int j = 0; j < steps; j++) {
					float share = (j + .5f) / steps;
					lay(r, x + .5f + dx * share, y + .5f + dy * share, turn, length / steps);
				}
			}
		for (int i = 0; i < CELLS; i++) r[i] = (float) Math.sqrt(r[i]);
		String first = strokes.get(0),
			last = strokes.get(strokes.size() - 1);
		int at = CELLS;
		r[at++] = b.x(first, 0);
		r[at++] = b.y(first, 0);
		r[at++] = b.x(last, last.length() - 2);
		r[at++] = b.y(last, last.length() - 2);
		r[at++] = b.width - .5f;
		r[at++] = b.height - .5f;
		r[at++] = Math.min(strokes.size(), MANY_STROKES) / (float) MANY_STROKES;
		r[at] = Math.min(total, LONG) / LONG;
		return r;
	}

	/** Lays one step of a line on the four cells around it and on the two directions near its own. */
	private static void lay(float[] grid, float x, float y, float turn, float length) {
		float column = Math.min(Math.max(x * GRID - .5f, 0), INSIDE),
			row = Math.min(Math.max(y * GRID - .5f, 0), INSIDE);
		int left = (int) column,
			top = (int) row,
			first = (int) turn % TURNS;
		float beyond = turn - (int) turn;
		for (int i = 0; i < 4; i++) {
			int cell = left + (i & 1),
				line = top + (i >> 1),
				at = (line * GRID + cell) * TURNS;
			float share =
				length * ((i & 1) == 0 ? 1 - column + left : column - left) * (i >> 1 == 0 ? 1 - row + top : row - top);
			grid[at + first] += share * (1 - beyond);
			grid[at + ((first + 1) % TURNS)] += share * beyond;
		}
	}
}

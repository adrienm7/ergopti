// packages/features/handwriting/src/android/engine/Frames.java
package ergopti.handwriting;

import java.util.List;

/**
 * The ink as the network reads it: one frame for each step along the lines, and one for each move of the pen above the
 * page. A frame tells where the pen goes, how high it is, and what ink lies around it, so that a dot put on its letter once
 * the word is ended is seen from that letter. The learning (train_handwriting.py) computes the same numbers.
 */
final class Frames {

	/** The step along a line, and the cells of the ink around, in heights of a small letter. */
	private static final double STEP = Figures.FRAMES_STEP,
		CELL_WIDE = Figures.FRAMES_CELL_WIDE,
		CELL_HIGH = Figures.FRAMES_CELL_HIGH;
	private static final int COLUMNS = Figures.FRAMES_COLUMNS,
		ROWS = Figures.FRAMES_ROWS,
		MOVES = Figures.FRAMES_MOVES;
	static final int NUMBERS = MOVES + COLUMNS * ROWS;
	/** How far the ink of a line usually strays from its middle, in heights of a small letter. */
	private static final double SPREAD = Figures.FRAMES_SPREAD;
	/** A line this many times longer than its height is no letter: a dash alone is not a small letter seen from near. */
	private static final double LONGEST = Figures.FRAMES_LONGEST;
	/** The points in a cell from which it is full, and the longest move of the pen above the page. */
	private static final double FULL = Figures.FRAMES_FULL,
		FAR = Figures.FRAMES_FAR;

	final int count;
	/** Frame after frame. */
	final float[] values;
	/** Where each frame is, in the unit of the ink, and the height of a small letter. */
	final double[] xs;
	final double unit;

	private double[] px = new double[256],
		py = new double[256];
	private boolean[] moves = new boolean[256];
	private int points;

	/** @param least The smallest height a small letter may have, in the unit of the ink. */
	Frames(List<Ink.Stroke> strokes, double least) {
		double[] measured = measure(strokes, least);
		unit = measured[0];
		double middle = measured[1];
		int[] ends = new int[strokes.size()];
		for (int s = 0; s < ends.length; s++) {
			int before = points;
			if (s > 0) point(0, 0, true);
			cut(strokes.get(s));
			if (s > 0) {
				px[before] = (px[before - 1] + px[before + 1]) / 2;
				py[before] = (py[before - 1] + py[before + 1]) / 2;
			}
			ends[s] = points - 1;
		}
		count = points;
		values = new float[count * NUMBERS];
		xs = px;
		int stroke = 0;
		for (int i = 0; i < count; i++) {
			int at = i * NUMBERS;
			if (moves[i]) {
				values[at + 3] = (float) clip((px[i + 1] - px[i - 1]) / unit / FAR, 1);
				values[at + 4] = (float) clip((py[i + 1] - py[i - 1]) / unit / FAR, 1);
				values[at + 7] = 1;
			} else {
				if (i > 0 && !moves[i - 1]) {
					values[at] = (float) ((px[i] - px[i - 1]) / (STEP * unit));
					values[at + 1] = (float) ((py[i] - py[i - 1]) / (STEP * unit));
				} else values[at + 5] = 1;
				values[at + 2] = (float) clip((py[i] - middle) / unit / 2, 2);
				if (i == ends[stroke]) {
					values[at + 6] = 1;
					stroke++;
				}
			}
			around(i, at + MOVES);
		}
	}

	private static double clip(double value, double most) {
		return Math.max(-most, Math.min(most, value));
	}

	/** How much ink is in each cell around a frame. */
	private void around(int i, int at) {
		for (int j = 0; j < count; j++) {
			if (moves[j]) continue;
			double column = Math.floor((px[j] - px[i]) / (CELL_WIDE * unit) + COLUMNS / 2.),
				row = Math.floor((py[j] - py[i]) / (CELL_HIGH * unit) + ROWS / 2.);
			if (column >= 0 && column < COLUMNS && row >= 0 && row < ROWS) values[at + (int) (row * COLUMNS + column)]++;
		}
		for (int k = at; k < at + COLUMNS * ROWS; k++) values[k] = (float) Math.min(values[k] / FULL, 1);
	}

	private void point(double x, double y, boolean move) {
		if (points == px.length) {
			px = java.util.Arrays.copyOf(px, 2 * points);
			py = java.util.Arrays.copyOf(py, 2 * points);
			moves = java.util.Arrays.copyOf(moves, 2 * points);
		}
		px[points] = x;
		py[points] = y;
		moves[points++] = move;
	}

	/** The height of a small letter, from how far the ink strays from its middle; and that middle. */
	private static double[] measure(List<Ink.Stroke> strokes, double least) {
		double all = 0,
			sum = 0,
			squares = 0,
			longest = 0,
			tops = 0;
		for (Ink.Stroke s : strokes) {
			double left = s.x(0),
				right = left,
				top = s.y(0),
				bottom = top;
			tops += top;
			for (int i = 1; i < s.size(); i++) {
				double w = Math.hypot(s.x(i) - s.x(i - 1), s.y(i) - s.y(i - 1)),
					y = ((double) s.y(i) + s.y(i - 1)) / 2;
				all += w;
				sum += w * y;
				squares += w * y * y;
				left = Math.min(left, s.x(i));
				right = Math.max(right, s.x(i));
				top = Math.min(top, s.y(i));
				bottom = Math.max(bottom, s.y(i));
			}
			longest = Math.max(longest, Math.hypot(right - left, bottom - top));
		}
		if (all <= 0) return new double[] { least, tops / strokes.size() };
		double middle = sum / all,
			spread = Math.sqrt(Math.max(0, squares / all - middle * middle));
		return new double[] { Math.max(Math.max(spread / SPREAD, LONGEST * longest), least), middle };
	}

	/** The line with a point at each step. */
	private void cut(Ink.Stroke s) {
		int n = s.size();
		double step = STEP * unit,
			all = 0;
		for (int i = 1; i < n; i++) all += Math.hypot(s.x(i) - s.x(i - 1), s.y(i) - s.y(i - 1));
		int steps = (int) (all / step);
		point(s.x(0), s.y(0), false);
		if (steps < 1) {
			if (all > step * .3) point(s.x(n - 1), s.y(n - 1), false);
			return;
		}
		double gone = 0;
		int next = 1;
		for (int i = 1; i < n; i++) {
			double length = Math.hypot(s.x(i) - s.x(i - 1), s.y(i) - s.y(i - 1));
			for (; next <= steps && length > 0 && gone + length >= next * step; next++) {
				double t = (next * step - gone) / length;
				point(s.x(i - 1) + t * (s.x(i) - s.x(i - 1)), s.y(i - 1) + t * (s.y(i) - s.y(i - 1)), false);
			}
			gone += length;
		}
		// A sum that falls short of the last step by a rounding.
		if (all - (next - 1) * step > step / 2) point(s.x(n - 1), s.y(n - 1), false);
	}
}

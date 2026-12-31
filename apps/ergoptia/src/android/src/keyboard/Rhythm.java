package keyboard;

import java.util.ArrayList;
import java.util.List;

/**
 * A vibration as a list of strokes, each its length and the pause after it in milliseconds, then its force in percent. It
 * is written « 25,70,80;25,0,80|Its name ». What it becomes on each kind of motor is decided here, without Android.
 */
final class Rhythm {

	/** What a user may ask of a vibration. */
	static final int MOST_STROKES = Shared.Feedback.LIMITS_STROKES,
		LEAST_LENGTH = Shared.Feedback.LIMITS_LEAST_LENGTH,
		MOST_LENGTH = Shared.Feedback.LIMITS_MOST_LENGTH,
		MOST_PAUSE = Shared.Feedback.LIMITS_MOST_PAUSE,
		LEAST_FORCE = Shared.Feedback.LIMITS_LEAST_FORCE,
		MOST_TOTAL = Shared.Feedback.LIMITS_MOST_TOTAL,
		MOST_NAME = Shared.Feedback.LIMITS_NAME;
	/** The places of a stroke, as the shared data writes one. */
	static final int LENGTH = 0, // system-api: an array of Java stands for the fields of a stroke
		PAUSE = 1,
		FORCE = 2,
		FIELDS = 3;
	private static final int WHOLE = Shared.Feedback.LIMITS_MOST_FORCE;
	/** What Android calls the full force of a motor. */
	static final int STRONGEST = 255; // system-api: the most of VibrationEffect

	final String name;
	final int[][] strokes;
	/** The ready effects of a motor that say the same, by their name in the shared data, with force and pause; or none. */
	final String[] crisp;
	final int[][] moments;

	Rhythm(String name, int[][] strokes) {
		this(name, strokes, new String[0], new int[0][]);
	}

	private Rhythm(String name, int[][] strokes, String[] crisp, int[][] moments) {
		this.name = name;
		this.strokes = strokes;
		this.crisp = crisp;
		this.moments = moments;
	}

	/** The ready-made one of this name, or null. */
	static Rhythm ready(String id) {
		for (int i = 0; i < Shared.Feedback.PATTERNS_ID.length; i++) if (
			Shared.Feedback.PATTERNS_ID[i].equals(id)
		) return ready(i);
		return null;
	}

	static Rhythm ready(int i) {
		return new Rhythm(
			Shared.Feedback.PATTERNS_NAME[i],
			Shared.Feedback.PATTERNS_STROKES[i],
			Shared.Feedback.PATTERNS_CRISP[i],
			Shared.Feedback.PATTERNS_CRISP_MOMENTS[i]
		);
	}

	/** Reads one of the user's own; null for what is none, or asks for more than a vibration may. */
	static Rhythm read(String text) {
		int cut = text.indexOf('|');
		if (cut < 0) return null;
		String name = text.substring(cut + 1).trim();
		if (name.isEmpty() || name.length() > MOST_NAME) return null;
		String[] parts = text.substring(0, cut).split(";", -1);
		if (parts.length > MOST_STROKES) return null;
		int[][] strokes = new int[parts.length][];
		for (int i = 0; i < parts.length; i++) {
			if (!parts[i].matches("\\d{1,4},\\d{1,4},\\d{1,4}")) return null;
			String[] f = parts[i].split(",");
			strokes[i] = new int[FIELDS];
			for (int k = 0; k < FIELDS; k++) strokes[i][k] = Integer.parseInt(f[k]);
			if (!allowed(strokes[i])) return null;
		}
		Rhythm r = new Rhythm(name, strokes);
		return r.lasts() > MOST_TOTAL ? null : r;
	}

	private static boolean allowed(int[] s) {
		return (
			s[LENGTH] >= LEAST_LENGTH &&
			s[LENGTH] <= MOST_LENGTH &&
			s[PAUSE] <= MOST_PAUSE &&
			s[FORCE] >= LEAST_FORCE &&
			s[FORCE] <= WHOLE
		);
	}

	String write() {
		StringBuilder b = new StringBuilder();
		for (int[] s : strokes)
			b.append(b.length() == 0 ? "" : ";")
				.append(s[LENGTH])
				.append(',')
				.append(s[PAUSE])
				.append(',')
				.append(s[FORCE]);
		return b.append('|').append(name).toString();
	}

	/** How long it is, in milliseconds, the last pause left out. */
	int lasts() {
		int all = 0;
		for (int i = 0; i < strokes.length; i++) all +=
			strokes[i][LENGTH] + (i + 1 < strokes.length ? strokes[i][PAUSE] : 0);
		return all;
	}

	/**
	 * The strokes of a rhythm tapped with a finger, from the moments it went down and up, in milliseconds. What is too long
	 * or too much is cut there.
	 */
	static int[][] tapped(long[] down, long[] up, int force) {
		List<int[]> r = new ArrayList<int[]>();
		int all = 0;
		for (int i = 0; i < down.length && i < MOST_STROKES; i++) {
			int length = (int) Math.max(LEAST_LENGTH, Math.min(MOST_LENGTH, up[i] - down[i]));
			if (all + length > MOST_TOTAL) break;
			int pause = i + 1 < down.length ? (int) Math.max(0, Math.min(MOST_PAUSE, down[i + 1] - up[i])) : 0;
			r.add(new int[] { length, pause, force });
			all += length + pause;
		}
		if (!r.isEmpty()) r.get(r.size() - 1)[PAUSE] = 0;
		return r.toArray(new int[0][]);
	}

	/** For a motor with degrees: how long each step lasts, and how strong it is, 0 for a pause. */
	int[][] graded(int overall) {
		List<Integer> times = new ArrayList<Integer>(),
			forces = new ArrayList<Integer>();
		for (int i = 0; i < strokes.length; i++) {
			int[] s = strokes[i];
			times.add(s[LENGTH]);
			forces.add(Math.max(1, Math.round(share(s, overall) * STRONGEST)));
			if (s[PAUSE] == 0 || i + 1 == strokes.length) continue;
			times.add(s[PAUSE]);
			forces.add(0);
		}
		return new int[][] { ints(times), ints(forces) };
	}

	private static float share(int[] stroke, int overall) {
		return ((float) stroke[FORCE] * overall) / (WHOLE * WHOLE);
	}

	/** For a motor that only turns or not: how long it stops, turns, stops… Strokes that touch become one. */
	long[] plain(int overall) {
		List<Integer> r = new ArrayList<Integer>();
		r.add(0);
		boolean joins = false;
		for (int[] s : strokes) {
			int turns = Math.max(1, Math.round(s[LENGTH] * (Shared.Feedback.DEVICES_LEAST + share(s, overall))));
			if (joins) r.set(r.size() - 1, r.get(r.size() - 1) + turns);
			else r.add(turns);
			joins = s[PAUSE] == 0;
			if (!joins) r.add(s[PAUSE]);
		}
		// What follows the last stroke is no part of it.
		if (r.size() % 2 == 1) r.remove(r.size() - 1);
		long[] all = new long[r.size()];
		for (int i = 0; i < all.length; i++) all[i] = r.get(i);
		return all;
	}

	private static int[] ints(List<Integer> l) {
		int[] r = new int[l.size()];
		for (int i = 0; i < r.length; i++) r[i] = l.get(i);
		return r;
	}
}

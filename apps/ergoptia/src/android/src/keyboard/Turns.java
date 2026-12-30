package keyboard;

import android.content.SharedPreferences;

/**
 * Where the thumb goes when it means a side of a big key: hardly anyone slides straight up or straight to the left. The
 * mean of the angles turns each side little by little. Eight numbers and their counts, on this phone alone.
 */
final class Turns {

	/** The setting, followed by the hand: a thumb leans the other way in a mirror. */
	static final String KEY = "bigTurns_";
	private static final String LEFT = "left",
		RIGHT = "right";
	/** So many slides weigh as much as the straight side one starts with. */
	private static final int DOUBT = Shared.Tuning.TURNS_DOUBT;
	/** Older slides fade once there are this many. */
	private static final int MEMORY = Shared.Tuning.TURNS_MEMORY;
	/** A side never turns more, in eighths of a turn: 18°. */
	private static final double MOST = .4;

	private final double[] mean = new double[Stroke.SIDES];
	private final int[] count = new int[Stroke.SIDES];
	private String key = "";
	private boolean changed;
	/** The last slide, learned once another letter follows it: one that is erased was a mistake. */
	private int side = -1;
	private double away;

	/** Reads what this hand taught. */
	void of(SharedPreferences p, boolean mirrored) {
		String k = KEY + (mirrored ? LEFT : RIGHT);
		if (k.equals(key)) return;
		save(p);
		key = k;
		side = -1;
		String[] all = p.getString(k, "").split(";");
		for (int i = 0; i < Stroke.SIDES; i++) {
			String[] one = i < all.length ? all[i].split(" ") : new String[0];
			mean[i] = one.length == 2 ? Integer.parseInt(one[0]) / SCALE : 0;
			count[i] = one.length == 2 ? Integer.parseInt(one[1]) : 0;
		}
	}

	private static final double SCALE = Shared.Tuning.TURNS_SCALE;

	/** Whether a text is what save() writes. */
	static boolean reads(String s) {
		return s.matches("(-?\\d{1,4} \\d{1,3};){" + Stroke.SIDES + "}");
	}

	/** How far this side is from where it is drawn, in eighths of a turn, clockwise. */
	double of(int side) {
		double t = (mean[side] * count[side]) / (count[side] + DOUBT);
		return Math.max(-MOST, Math.min(MOST, t));
	}

	/** A slide was read as this side, this far from where it is drawn. */
	void slid(int side, double away) {
		settle();
		// So far aside, it only got the letter because no other was there.
		if (Math.abs(away) > 1) return;
		this.side = side;
		this.away = away;
	}

	/** What was written stays: the last slide was right. */
	void settle() {
		if (side < 0) return;
		int n = Math.min(MEMORY, count[side] + 1);
		mean[side] += (away - mean[side]) / n;
		count[side] = n;
		changed = true;
		side = -1;
	}

	/** The last letter was erased. */
	void drop() {
		side = -1;
	}

	void save(SharedPreferences p) {
		if (!changed) return;
		changed = false;
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < Stroke.SIDES; i++) b.append(Math.round(mean[i] * SCALE))
			.append(' ')
			.append(count[i])
			.append(';');
		p.edit().putString(key, b.toString()).apply();
	}
}

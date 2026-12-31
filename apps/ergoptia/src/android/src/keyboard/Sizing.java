package keyboard;

import android.content.SharedPreferences;
import java.util.Arrays;

/**
 * The sizes of a keyboard while its handles are held: what each handle makes of them, inside the limits of their
 * settings. Nothing is written here: whoever holds the handles writes once, at the end.
 */
final class Sizing {

	static final int TOP = at("top"),
		LEFT = at("left"),
		RIGHT = at("right"),
		BOTTOM = at("bottom");

	private static int at(String handle) {
		return java.util.Arrays.asList(Shared.Modes.HANDLES_ID).indexOf(handle);
	}

	/** Where the keys stand, as the setting « hand » counts it. */
	private enum Side {
		CENTER,
		LEFT,
		RIGHT,
	}

	/** The settings of the same names: a height, a share of the width in percent, a place, two margins. */
	final int height, width, hand, side, below;

	Sizing(int height, int width, int hand, int side, int below) {
		this.height = height;
		this.width = width;
		this.hand = hand;
		this.side = side;
		this.below = below;
	}

	/** A number inside the limits of a slider of the shared pages, whole. */
	private static int limited(String id, double value) {
		int at = Arrays.asList(Shared.Settings.SLIDERS_ID).indexOf(id + "*");
		return within(value, Shared.Settings.SLIDERS_LEAST[at], Shared.Settings.SLIDERS_MOST[at]);
	}

	private static int within(double value, double least, double most) {
		return (int) Math.floor(Math.max(least, Math.min(most, value)) + .5);
	}

	/**
	 * The sizes once a handle went `by` away from the middle of the keyboard, or once that much was added below it.
	 *
	 * @param rows How many rows of keys share the height.
	 * @param room The width the keyboard may take, its margins included.
	 */
	Sizing drag(int handle, double by, double rows, double room) {
		if (handle == TOP) return new Sizing(limited("height", height + by / rows), width, hand, side, below);
		if (handle == BOTTOM) return new Sizing(height, width, hand, side, limited("below", below + by));
		double free = ((room - 2 * side) * (100 - width)) / 100,
			left = side + (hand == Side.LEFT.ordinal() ? 0 : hand == Side.RIGHT.ordinal() ? free : free / 2),
			right = side + (hand == Side.RIGHT.ordinal() ? 0 : hand == Side.LEFT.ordinal() ? free : free / 2);
		if (handle == LEFT) left = Math.max(0, left - by);
		else right = Math.max(0, right - by);
		int margin = limited("side", Math.min(left, right)),
			kept = margin;
		if (Math.min(left, right) > margin + .5) {
			// Wider gaps than a margin can be: only a keyboard in the middle has two, and the other edge follows the finger.
			if (handle == LEFT) right = left;
			else left = right;
			kept = side;
		}
		double inner = room - 2 * kept;
		int wide = limited("width", (100 * (inner - (left + right - 2 * kept))) / inner);
		int place = (wide == 100 || left == right ? Side.CENTER : left < right ? Side.LEFT : Side.RIGHT).ordinal();
		return new Sizing(height, wide, place, kept, below);
	}

	/** The same, its keys no higher than this. */
	Sizing lower(int most) {
		return height <= most
			? this
			: new Sizing(Math.max(limited("height", most), Math.min(height, most)), width, hand, side, below);
	}

	boolean same(Sizing o) {
		return Arrays.equals(all(), o.all());
	}

	/** The width of a keyboard for one hand, or of a small one, once its edge went `by` away, `most` being free. */
	static int across(double width, double by, double most) {
		return within(Math.min(width + by, most), Shared.Modes.SIZES_LEAST, Shared.Modes.SIZES_MOST);
	}

	/** The keys of a small keyboard, in percent of the usual ones, once its top went `by` up, `usual` being their height. */
	static int keys(double percent, double by, double usual) {
		return within(percent + (100 * by) / usual, Shared.Modes.SIZES_KEYS_LEAST, Shared.Modes.SIZES_KEYS_MOST);
	}

	// ----- Their settings -----

	private static final String[] NAMES = { "height", "width", Lying.HELD, "side", "below" };

	private int[] all() {
		return new int[] { height, width, hand, side, below };
	}

	/** Those of a mode, from the settings as its screen sees them. */
	static Sizing of(SharedPreferences s, Mode m) {
		return new Sizing(
			s.getInt("height" + m.key, Shared.Defaults.HEIGHT),
			s.getInt("width" + m.key, Shared.Defaults.WIDTH),
			s.getInt(Lying.HELD + m.key, Shared.Defaults.HAND),
			m.side(s),
			s.getInt("below" + m.key, Shared.Defaults.BELOW)
		);
	}

	/** Those a screen has until the user chooses: on its side or unfolded, those of the screen it follows. */
	static Sizing usual(SharedPreferences p, Mode m, String end) {
		return end.isEmpty()
			? new Sizing(
					Shared.Defaults.HEIGHT,
					Shared.Defaults.WIDTH,
					Shared.Defaults.HAND,
					p.getInt("space", Shared.Defaults.SPACE),
					Shared.Defaults.BELOW
				)
			: of(p, m);
	}

	/**
	 * Keeps what changed since `from`; what went back to `usual` is forgotten, so that it follows again.
	 *
	 * @param end What the names of the sizes of this screen end with, before the mode.
	 */
	void write(SharedPreferences.Editor e, Sizing from, Sizing usual, Mode m, String end) {
		int[] now = all(),
			was = from.all(),
			free = usual.all();
		for (int i = 0; i < NAMES.length; i++) {
			if (now[i] == was[i]) continue;
			if (now[i] == free[i]) e.remove(NAMES[i] + end + m.key);
			else e.putInt(NAMES[i] + end + m.key, now[i]);
		}
	}
}

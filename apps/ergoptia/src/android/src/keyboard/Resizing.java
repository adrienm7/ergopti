package keyboard;

import android.content.SharedPreferences;

/**
 * The sizes of the keyboard while its handles are shown: what they were, what is tried, and what is written once the
 * user is done. The keys follow without a write, so that « Annuler » has nothing to undo.
 */
final class Resizing {

	/** What shows the keys: the stage they stand on. */
	interface Shown {
		/** Draws these sizes, or those of the settings again for null. */
		void tries(Resizing now);
		KeyboardView keys();
		/** The width the keyboard may take, in dp, its margins included. */
		float room();
	}

	private final Shown shown;
	private final SharedPreferences p;
	private final Stand stand;
	private final Mode mode;
	/** What the names of the sizes of this screen end with. */
	private final String end;
	private final Sizing first, usual;
	private final int firstAcross, firstKeys;
	/** The sizes tried: those of a keyboard on the whole width, then the width and the keys of a narrower one. */
	Sizing sizes;
	int across, keys;
	/** The same when the finger came. */
	private Sizing from;
	private int fromAcross, fromKeys;

	Resizing(SharedPreferences p, Stand stand, Shown shown) {
		this.p = p;
		this.stand = stand;
		this.shown = shown;
		KeyboardView v = shown.keys();
		mode = v.mode();
		end = Lying.unfolded(v.getContext()) ? Lying.OPEN_END : Lying.lies(v.getContext()) ? Lying.END : "";
		first = sizes = Sizing.of(v.seen(), mode);
		usual = Sizing.usual(p, mode, end);
		firstAcross = across = stand.floats() ? stand.floatWidth() : stand.sideWidth();
		firstKeys = keys = stand.floatKeys();
		hold();
	}

	/** The handles of this mode, as Sizing counts them. */
	int[] handles() {
		String[] ids = Shared.Modes.MODES_HOLDS[java.util.Arrays.asList(Shared.Modes.MODES_ID).indexOf(stand.mode())];
		int[] r = new int[ids.length];
		for (int i = 0; i < r.length; i++) r[i] = java.util.Arrays.asList(Shared.Modes.HANDLES_ID).indexOf(ids[i]);
		return r;
	}

	/** A finger comes on a handle: what it does counts from here. */
	void hold() {
		from = sizes;
		fromAcross = across;
		fromKeys = keys;
	}

	/** The handle is this far from where it was held, in dp: away from the middle, or up for the one below. */
	void drag(int handle, double by) {
		double rows = shown.keys().lines(),
			room = shown.room();
		boolean aside = !Stand.across(stand.where());
		if (handle == Sizing.TOP && stand.floats()) keys = Sizing.keys(fromKeys, by, rows * sizes.height);
		else if (aside && (handle == Sizing.LEFT || handle == Sizing.RIGHT)) across = Sizing.across(
			fromAcross,
			by,
			stand.floats() ? room : room - Stand.BESIDE
		);
		else {
			sizes = from.drag(handle, by, rows, room);
			// Past what the screen has room for the keys would stop, and the finger go on alone.
			if (handle == Sizing.TOP) sizes = sizes.lower(shown.keys().tallest());
		}
		shown.tries(this);
	}

	/** One press of − or +, without a finger that slides. */
	void step(int handle, int sign) {
		hold();
		drag(handle, sign * Shared.Modes.HANDLES_STEP[handle] * (handle == Sizing.TOP ? shown.keys().lines() : 1));
	}

	/** What a handle sizes now, as the settings write it. */
	String value(int handle) {
		if (handle == Sizing.BOTTOM) return "" + sizes.below;
		if (handle == Sizing.TOP) return stand.floats() ? keys + " %" : "" + sizes.height;
		return Stand.across(stand.where()) ? sizes.width + " %" : "" + across;
	}

	/** The sizes of the first day. */
	void reset() {
		sizes = usual;
		boolean wide = stand.posture.wide();
		across = stand.floats()
			? wide
				? Shared.Modes.SIZES_FLOAT_WIDE
				: Shared.Modes.SIZES_FLOAT_NARROW
			: wide
				? Shared.Modes.SIZES_SIDE_WIDE
				: Shared.Modes.SIZES_SIDE_NARROW;
		keys = Shared.Modes.SIZES_KEYS_USUAL;
		shown.tries(this);
	}

	/** Writes what changed, for this way to hold the screen and no other. */
	void done() {
		if (!sizes.same(first)) {
			SharedPreferences.Editor e = p.edit();
			if (!end.isEmpty() && !Lying.apart(p, end)) {
				// Sizes of a time when this screen had its own would come back with the switch.
				Lying.forget(p, mode, end);
				e.putBoolean(end.equals(Lying.END) ? Lying.APART : Lying.OPEN_APART, true);
			}
			sizes.write(e, first, usual, mode, end);
			e.apply();
		}
		if (across != firstAcross) stand.set(stand.floats() ? Stand.FLOAT_WIDTH : Stand.SIDE_WIDTH, across);
		if (keys != firstKeys) stand.set(Stand.FLOAT_KEYS, keys);
	}
}

package keyboard;

import android.content.Context;

/** How a key looks that does an action: the sign of what it does, and a ground of its own for one that selects some text. */
final class DeedLook {

	/** How many times the next one runs, as a key says it. */
	private static final String TIMES = "×";
	/** How far the ink of what cannot be done goes towards its key. */
	private static final float OFF = (float) Shared.Tuning.LAYER_HOLD_OFF;

	/** The sign, or null when a text says it. */
	final String icon;
	final String text;
	final int fill, ink;
	/** Whether it selects: an edge says so too, for who does not see the color. */
	final boolean selects;

	/** The look of a key that does this; null does nothing. */
	DeedLook(Context c, Palette colors, HeldLayer.Deed d) {
		boolean off = d == null || HeldLayer.why(d) != null || Gestes.NONE.equals(d.action);
		boolean acts = !off && d.action != null;
		selects = acts && Layers.selects(d.action);
		icon = acts ? Layers.icon(d.action) : null;
		text = off || acts ? null : d.count > 0 ? TIMES + d.count : Navigation.said(c, d);
		fill = selects
			? Palette.mix(colors.key, colors.accent, (float) Shared.Tuning.LAYER_HOLD_TINT)
			: d != null && d.count > 0
				? colors.special
				: colors.key;
		int read = Palette.readable(colors.ink, fill, Palette.TEXT);
		ink = off ? Palette.mix(read, fill, OFF) : read;
	}
}

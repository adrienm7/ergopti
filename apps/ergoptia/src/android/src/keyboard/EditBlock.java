package keyboard;

import android.content.SharedPreferences;
import android.graphics.RectF;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * The block that edits a text: which key does what, and where each stands (edit_block.json). Lengths are in dp; a place
 * goes up to its neighbors, and its key leaves a gap around.
 */
final class EditBlock {

	/** The settings: what a place does, how the block is drawn, on which side the clipboard is, and beside the letters. */
	static final String KEY = "editKey_",
		STYLE = "editStyle",
		MIRROR = "editMirror",
		BESIDE = "editBeside";
	/** The two keys that no action replaces. */
	static final String SELECT = "select",
		LETTERS = "letters";
	/** The grounds of a style that are no color of the keys. */
	static final String BARE = "none";
	private static final String LEFT = "left",
		TOP = "top",
		PAD = "pad",
		BOTTOM = "bottom",
		RIGHT = "right";

	/** One key. */
	static final class Place {

		final String id, does, role;
		final RectF box;
		final boolean fixed;

		private Place(int i, String does, RectF box) {
			id = Shared.EditBlock.PLACES_ID[i];
			role = Shared.EditBlock.PLACES_ROLE[i];
			fixed = Shared.EditBlock.PLACES_FIXED[i];
			this.does = does;
			this.box = box;
		}
	}

	final List<Place> places = new ArrayList<Place>();
	/** The ground of the keys that move the cursor, and those of the two rows of the middle; null for a row without one. */
	final RectF pad, top, bottom;
	private final int style;

	/** @param width The room of the block, and `height` the one of the keys it stands for. */
	EditBlock(SharedPreferences p, float width, float height) {
		style = style(p);
		float margin = Shared.EditBlock.MARGIN,
			air = Shared.EditBlock.STYLES_AIR[style],
			side = Math.round((width - 2 * margin) * (float) Shared.EditBlock.SIDE),
			from = margin + side + air,
			middle = width - 2 * from,
			row = (height - 2 * air) / Shared.EditBlock.ROWS,
			last = Shared.EditBlock.ROWS - 1;
		boolean mirrored = p.getBoolean(MIRROR, Shared.Defaults.EDIT_MIRROR),
			slides = slides();
		pad = new RectF(from, row + air, from + middle, last * row + air);
		boolean strips = Shared.EditBlock.STYLES_STRIPS[style];
		top = strips ? new RectF(from, 0, from + middle, row) : null;
		bottom = strips ? new RectF(from, height - row, from + middle, height) : null;
		for (int i = 0; i < Shared.EditBlock.PLACES_ID.length; i++) {
			String id = Shared.EditBlock.PLACES_ID[i],
				zone = Shared.EditBlock.PLACES_ZONE[i];
			String does = Shared.EditBlock.PLACES_FIXED[i] ? Shared.EditBlock.PLACES_DOES[i] : does(p, id);
			if (does.equals(Gestes.NONE)) continue;
			int line = Shared.EditBlock.PLACES_ROW[i],
				col = Shared.EditBlock.PLACES_COL[i];
			float y = line * row + (line == 0 ? 0 : line == last ? 2 * air : air);
			RectF box;
			// The surface that slides has no room for « Sélectionner » in its middle: it takes the last row.
			if (slides && zone.equals(BOTTOM)) continue;
			if (slides && does.equals(SELECT)) box = new RectF(from, height - row, from + middle, height);
			else if (zone.equals(LEFT) || zone.equals(RIGHT)) {
				float x = zone.equals(LEFT) != mirrored ? margin : from + middle + air;
				box = new RectF(x, y, x + side, y + row);
			} else if (zone.equals(PAD)) box = inPad(col, line - 1);
			else {
				float w = middle / cols(zone);
				box = new RectF(from + col * w, y, from + (col + 1) * w, y + row);
			}
			places.add(new Place(i, does, box));
		}
	}

	/** A key of the pad: the arrows at its edges are as wide as a thumb needs, the middle has the rest. */
	private RectF inPad(int col, int line) {
		float in = Shared.EditBlock.INSET,
			corner = Shared.EditBlock.CORNER,
			row = (pad.height() - 2 * in) / cols(PAD),
			y = pad.top + in + line * row,
			left = pad.left + in,
			right = pad.right - in;
		return new RectF(
			col == 0 ? left : col == 1 ? left + corner : right - corner,
			y,
			col == 0 ? left + corner : col == 1 ? right - corner : right,
			y + row
		);
	}

	private static int cols(String zone) {
		return Shared.EditBlock.ZONES_COLS[Arrays.asList(Shared.EditBlock.ZONES_ID).indexOf(zone)];
	}

	private static int style(SharedPreferences p) {
		String id = p.getString(STYLE, Shared.Defaults.EDIT_STYLE);
		// Nothing chosen but « comme le thème »: the style that suits the way the keys are drawn.
		if (id.isEmpty()) id = Shared.EditBlock.LOOKS_STYLE[
			Arrays.asList(Shared.EditBlock.LOOKS_ID).indexOf(p.getString("look", Shared.Defaults.LOOK))
		];
		return Arrays.asList(Shared.EditBlock.STYLES_ID).indexOf(id);
	}

	/** What a place does: what the user chose, else what it does at first. */
	static String does(SharedPreferences p, String id) {
		return p.getString(KEY + id, Shared.EditBlock.PLACES_DOES[Arrays.asList(Shared.EditBlock.PLACES_ID).indexOf(id)]);
	}

	/** Whether the middle is a surface to slide on, where the arrows are only signs. */
	boolean slides() {
		return Shared.EditBlock.STYLES_SLIDES[style];
	}

	/** The name of the ground of a key, « none » without one. */
	String ground(Place k) {
		return Shared.EditBlock.STYLES_GROUNDS[style][Arrays.asList(Shared.EditBlock.ROLES).indexOf(k.role)];
	}

	/** The ground of the whole pad. */
	String padGround() {
		return Shared.EditBlock.STYLES_PAD[style];
	}

	/** The key under a point; the nearest one between two, null where no key is near. */
	Place at(float x, float y) {
		Place best = null;
		float least = Shared.EditBlock.INSET * Shared.EditBlock.INSET * 2;
		for (Place k : places) {
			if (k.box.contains(x, y)) return k;
			float away = Aims.away(k.box, x, y);
			if (away <= least) {
				least = away;
				best = k;
			}
		}
		return best;
	}

	/** Whether a finger that begins here moves the cursor when it slides. */
	boolean onPad(float x, float y) {
		return pad.contains(x, y);
	}

	/** How wide the block is beside the letters, or 0 when it takes their place, for a keyboard this wide. */
	static float beside(SharedPreferences p, float width) {
		boolean fits = width >= Shared.EditBlock.BESIDE + Shared.EditBlock.LETTERS;
		return fits && p.getBoolean(BESIDE, Shared.Defaults.EDIT_BESIDE) ? Shared.EditBlock.BESIDE : 0;
	}

	/** Whether « Sélectionner » stays on after this action: a move or a choice goes on selecting, anything else ends it. */
	static boolean selectsOn(String action) {
		return Arrays.asList(Shared.Navigation.SELECTING_ID).contains(action) || Layers.selects(action);
	}

	/** Whether it needs a selected text. */
	static boolean needsSelection(String action) {
		return Arrays.asList(Shared.EditBlock.NEEDS_SELECTION).contains(action);
	}

	/** Whether its key says its name rather than showing a sign. */
	static boolean named(String action) {
		return Arrays.asList(Shared.EditBlock.NAMED).contains(action);
	}
}

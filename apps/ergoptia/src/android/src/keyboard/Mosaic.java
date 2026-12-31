package keyboard;

import android.content.Context;
import android.graphics.Bitmap;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * The drawing of a widget its user composed: the figures, the text and the buttons in tiles, each kind where its first part
 * comes, over the picture. The tiles are opaque, so that everything reads whatever the picture is.
 */
final class Mosaic {

	private static final float EDGE = Shared.Widgets.LOOK_MARGIN,
		GAP = Shared.Widgets.LOOK_GAP;
	/** The least height of a row of figures, of a text and of a row of buttons, that a finger touches, in dp. */
	private static final float FIGURE = Shared.Composed.LOOK_FIGURE,
		TEXT = Shared.Composed.LOOK_TEXT,
		TOUCH = Shared.Composed.LOOK_BUTTON;
	/** The height of the title, and that from which a figure has the room of its whole name. */
	private static final float HEAD = Shared.Composed.LOOK_TITLE,
		TALL = Shared.Composed.LOOK_TALL;
	/** The width from which a button has its icon beside its name, not above. */
	private static final float WIDE = Shared.Composed.LOOK_BESIDE;

	private final Face f;
	private final Say say;
	private final JSONObject d;
	private final String size;
	private final List<JSONObject> figures = new ArrayList<JSONObject>();
	final List<JSONObject> buttons = new ArrayList<JSONObject>();
	private String text = "";
	private boolean off;
	/** The kinds that are there, in the order of their first parts. */
	private final List<String> kinds = new ArrayList<String>();
	/** What a screen reader says of it. */
	final List<String> told = new ArrayList<String>();
	/** Where the buttons are, from the left, the top, the right and the bottom, and how many stand side by side. */
	float[] touched;
	int columns;

	Mosaic(Face f, Say say, JSONObject d, String size) throws JSONException {
		this.f = f;
		this.say = say;
		this.d = d;
		this.size = size;
		for (JSONObject part : drawn(d, size)) {
			String kind = part.getString(Composed.KIND);
			if (kind.equals(Composed.IMAGE)) continue;
			if (!kinds.contains(kind)) kinds.add(kind);
			if (kind.equals(Composed.BUTTON)) buttons.add(part);
			else if (kind.equals(Composed.TEXT)) text = part.getString(Composed.TEXT);
			else {
				figures.add(part);
				off = part.getString(Figures.STATE).equals(Figures.OFF);
			}
		}
	}

	/** The parts one size draws. */
	private static List<JSONObject> drawn(JSONObject d, String size) throws JSONException {
		JSONArray parts = d.getJSONArray(Composed.PARTS);
		List<JSONObject> l = new ArrayList<JSONObject>();
		for (int i : Composed.shown(parts, size, d.getBoolean(Figures.LOCKED), new ArrayList<Integer>()))
			l.add(parts.getJSONObject(i));
		return l;
	}

	void draw(Context c) throws JSONException {
		boolean picture = false;
		if (!d.getBoolean(Figures.LOCKED)) {
			Bitmap b = Composed.picture(d).isEmpty() ? null : Composed.picture(c, Composed.picture(d));
			picture = b != null;
			if (picture) {
				f.picture(b);
				told.add(say.get("composed.part_image"));
			}
		}
		float room = f.h - 2 * EDGE,
			least = -GAP;
		for (String kind : kinds) least += least(kind) + GAP;
		// The title was written by the user too.
		String title = d.getBoolean(Figures.LOCKED) ? "" : d.optString(Composed.TITLE);
		float y = EDGE;
		if (!title.isEmpty()) {
			told.add(title);
			if (least + HEAD + GAP <= room) {
				title(title, picture);
				y += HEAD + GAP;
				room -= HEAD + GAP;
			}
		}
		float more = Math.max(0, room - least);
		if (picture) {
			// The picture shows above; a text takes the lines it needs.
			if (!text.isEmpty()) more = Math.min(more, Math.max(0, lines() * 13 * 1.3f + 14 - TEXT));
			else more = 0;
			y = f.h - EDGE - least - more;
		}
		for (String kind : kinds) {
			float high = least(kind);
			if (!text.isEmpty()) high += kind.equals(Composed.TEXT) ? more : 0;
			else high += more / kinds.size();
			if (kind.equals(Composed.FIGURE)) figures(y, high);
			else if (kind.equals(Composed.TEXT)) text(y, high);
			else buttons(y, high);
			y += high + GAP;
		}
	}

	private float wide() {
		return f.w - 2 * EDGE;
	}

	private int rows(String kind) {
		int n = kind.equals(Composed.FIGURE) ? (off ? 1 : figures.size()) : buttons.size();
		return (n + columns(kind) - 1) / columns(kind);
	}

	/** How many stand side by side: three figures, and as many buttons as a finger tells apart. */
	private int columns(String kind) {
		if (kind.equals(Composed.FIGURE)) return off ? 1 : figures.size() == 4 ? 2 : Math.min(3, figures.size());
		return size.equals("4x4") && buttons.size() == 4 ? 2 : buttons.size();
	}

	private float least(String kind) {
		if (kind.equals(Composed.TEXT)) return TEXT;
		int rows = rows(kind);
		return rows * (kind.equals(Composed.FIGURE) ? FIGURE : TOUCH) + (rows - 1) * GAP;
	}

	private int lines() {
		return f.count(text, 13, Face.MEDIUM, wide() - 20);
	}

	private void title(String title, boolean picture) {
		float most = wide() - 16;
		if (picture) f.tile(EDGE, EDGE, Math.min(most, f.width(title, 13, Face.BOLD)) + 16, HEAD, HEAD / 2, f.t.tile);
		f.text(title, EDGE + 8, EDGE + 16.5f, 13, f.t.ink, Face.BOLD, Face.START, most);
	}

	private void text(float y, float high) {
		told.add(text);
		f.tile(EDGE, y, wide(), high, 12, f.t.tile);
		float size = high > 80 && f.count(text, 16, Face.MEDIUM, wide() - 20) * 16 * 1.3f <= high - 14 ? 16 : 13;
		int most = Math.max(1, (int) ((high - 8) / (size * 1.3f))),
			lines = Math.min(most, f.count(text, size, Face.MEDIUM, wide() - 20));
		f.wrap(text, EDGE + 10, y + (high - lines * size * 1.3f) / 2 + size, size, f.t.ink, Face.MEDIUM, wide() - 20, most);
	}

	private void figures(float y, float high) throws JSONException {
		if (off) {
			String s = say.get("state.off");
			told.add(s);
			f.tile(EDGE, y, wide(), high, 12, f.t.tile);
			f.text(s, f.w / 2, y + high / 2 + 4.5f, 13, f.t.ink, Face.BOLD, Face.CENTER, wide() - 16);
			return;
		}
		// A color that was chosen shows without any button too.
		final int said = Composed.accent(d) == 0 ? f.t.ink : f.t.accentText;
		final String[] values = new String[figures.size()],
			names = new String[values.length],
			units = new String[values.length];
		for (int i = 0; i < values.length; i++) {
			String metric = figures.get(i).getString(Composed.METRIC);
			String[] about = Faces.metric(say, metric);
			names[i] = say.get(about[0]);
			units[i] = metric.equals("speed") ? say.get("unit.wpm") : about[1].isEmpty() ? names[i] : about[1];
			boolean none = !figures.get(i).has(Composed.VALUE);
			int v = figures.get(i).optInt(Composed.VALUE);
			values[i] = none ? "–" : about[1].isEmpty() ? say.percent(v) : say.number(v);
			told.add(names[i] + " : " + values[i] + " " + about[1]);
		}
		f.cells(
			values.length,
			columns(Composed.FIGURE),
			EDGE,
			y,
			wide(),
			high,
			new Face.Cell() {
				void draw(int i, float x, float y, float wide, float high) {
					boolean tall = high >= TALL;
					float size = tall ? 26 : 17,
						label = 10.5f;
					int lines = tall ? Math.min(2, f.count(names[i], label, Face.REGULAR, wide - 8)) : 1;
					// A comma hangs below the figure.
					float all = size + 3 + lines * label * 1.3f,
						top = y + (high - all) / 2;
					f.text(values[i], x + wide / 2, top + size * .88f, size, said, Face.BOLD, Face.CENTER, wide - 8);
					String[] below = tall ? f.split(names[i], label, Face.REGULAR, wide - 8, lines) : new String[] { units[i] };
					for (int k = 0; k < below.length; k++) f.text(
						below[k],
						x + wide / 2,
						top + size + 3 + label * (1.3f * k + .9f),
						label,
						f.t.dim,
						Face.REGULAR,
						Face.CENTER,
						wide - 6
					);
				}
			}
		);
	}

	private void buttons(float y, float high) {
		columns = columns(Composed.BUTTON);
		touched = new float[] { EDGE, y, EDGE, f.h - y - high };
		f.cells(
			buttons.size(),
			columns,
			EDGE,
			y,
			wide(),
			high,
			new Face.Cell() {
				void draw(int i, float x, float y, float wide, float high) {
					String name = buttons.get(i).optString(Composed.LABEL),
						icon = icon(buttons.get(i));
					if (wide >= WIDE) {
						float room = wide - 44,
							taken = Math.min(room, f.width(name, 13, Face.BOLD)),
							left = x + (wide - taken - 24) / 2;
						f.icon(icon, left, y + high / 2 - 9, 18, f.t.accent);
						f.text(name, left + 24, y + high / 2 + 4.5f, 13, f.t.accentText, Face.BOLD, Face.START, room);
						return;
					}
					f.icon(icon, x + wide / 2 - 9, y + high / 2 - 17, 18, f.t.accent);
					f.text(name, x + wide / 2, y + high / 2 + 14, Face.SMALL, f.t.accentText, Face.BOLD, Face.CENTER, wide - 6);
				}
			}
		);
	}

	private static String icon(JSONObject button) {
		int i = java.util.Arrays.asList(Shared.Composed.ACTIONS_ID).indexOf(button.optString(Composed.ACTION));
		return Items.icon(Shared.Composed.ACTIONS_ICON[i]);
	}
}

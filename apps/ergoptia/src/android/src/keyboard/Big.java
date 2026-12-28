package keyboard;

import android.graphics.RectF;
import ergopti.dictionary.KeyNeighbours;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashSet;
import java.util.List;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * A board of few big keys, each with a letter in its middle and others at its sides. It comes with a layout, whose codes
 * name a key and a side: « k3 » is the touch of the fourth key, « k3ne » its slide up and right. Everything that knows a
 * layout therefore knows a board.
 */
final class Big {

	/** How the ids of these layouts begin. */
	static final String NAMED = "board-";
	static final String[] SIDES = { "n", "ne", "e", "se", "s", "sw", "w", "nw" };
	private static final int RECTANGLE = 0,
		HEXAGON = 1,
		DISC = 2,
		SECTOR = 3;
	private static final List<String> SHAPES = Arrays.asList("rectangle", "hexagon", "disc", "sector");

	/** A key, in columns and rows. */
	private static final class Place {

		int shape;
		float x, y, w, h;
		/** Of a sector: where its middle points and how much of the circle it takes, in turns; and where it begins, in rows. */
		float turn, share, inner;
		String does;
	}

	private final List<Place> places = new ArrayList<Place>();
	/** The codes drawn only while a finger rests on their key, so that the others are found first. */
	private final Set<String> seldom = new HashSet<String>();
	private final float columns, rows;
	/** Where the keys of the right hand begin, or 0 when both hands share the keys. */
	private final float split;
	/** The height of a row and the most a column widens to, in dp. */
	final int row, most;
	/** Whether a touch means any letter of its key, and the word is found among the words. */
	final boolean guess;
	/** What makes letters of its signals (Way), or null when each key writes. */
	final String way;
	/** Whether the left hand holds it: everything is as in a mirror. */
	private boolean mirrored;

	Big(JSONObject o) throws JSONException {
		columns = (float) o.getDouble("columns");
		rows = (float) o.getDouble("rows");
		row = o.getInt("row");
		most = o.getInt("most");
		split = (float) o.optDouble("split", 0);
		guess = o.optBoolean("guess");
		way = o.optString("way", null);
		JSONArray a = o.getJSONArray("keys");
		for (int i = 0; i < a.length(); i++) {
			JSONObject k = a.getJSONObject(i);
			Place p = new Place();
			p.x = (float) k.getDouble("x");
			p.y = (float) k.getDouble("y");
			p.w = (float) k.getDouble("w");
			p.h = (float) k.getDouble("h");
			p.does = k.optString("does", null);
			p.turn = (float) k.optDouble("turn", 0);
			p.share = (float) k.optDouble("share", 0);
			JSONArray rare = k.optJSONArray("seldom");
			for (int j = 0; rare != null && j < rare.length(); j++) seldom.add(code(i) + rare.getString(j));
			p.inner = (float) k.optDouble("inner", 0);
			p.shape = SHAPES.indexOf(k.optString("shape", SHAPES.get(RECTANGLE)));
			if (p.shape < 0) throw new JSONException("shape of key " + i);
			places.add(p);
		}
	}

	/** Whether there are gestures to learn: with one button, the light tells everything. */
	boolean teaches() {
		return !Scan.ID.equals(way);
	}

	static String code(int key) {
		return "k" + key;
	}

	/** The number of the key a code names. */
	private static int number(String code) {
		int end = 1;
		while (end < code.length() && Character.isDigit(code.charAt(end))) end++;
		return Integer.parseInt(code.substring(1, end));
	}

	// ----- Where the keys go -----

	boolean halves() {
		return split > 0;
	}

	float columns() {
		return columns;
	}

	/** How wide a column is when the keys share this width. */
	float column(float width, float dp) {
		return Math.min(most * dp, width / columns);
	}

	/** Every key, `gap` columns between the two hands. */
	Board board(float gap, boolean mirrored) {
		this.mirrored = mirrored && !halves();
		Board b = new Board();
		for (int i = 0; i < places.size(); i++) {
			Place p = places.get(i);
			float x = this.mirrored ? columns - p.x - p.w : p.x + (halves() && p.x >= split ? gap : 0);
			Board.Key k = b.key(
				p.does == null ? Board.CHAR : Bottom.kind(p.does),
				p.does == null ? code(i) : null,
				x,
				p.y,
				p.w
			);
			k.h = p.h;
		}
		b.width = columns + (halves() ? gap : 0);
		b.deep = rows;
		b.rows = (int) Math.ceil(rows);
		return b;
	}

	private Place place(Board.Key k) {
		return k.kind == Board.CHAR ? places.get(number(k.code)) : null;
	}

	/** Where a sector points, in radians from the top, clockwise. */
	private double pointed(Place p) {
		return (mirrored ? -1 : 1) * p.turn * 2 * Math.PI;
	}

	boolean isSeldom(String code) {
		return seldom.contains(code);
	}

	boolean isMirrored() {
		return mirrored;
	}

	/** How far a point is from a key drawn in this rectangle, 0 inside; `unit` and `high` are the size of one column and one row. */
	float away(Board.Key k, RectF r, float unit, float high, float x, float y) {
		Place p = place(k);
		if (p == null || p.shape == RECTANGLE) return (float) Math.sqrt(Math.max(0, Aims.away(r, x, y)));
		float dx = x - r.centerX(),
			dy = y - r.centerY();
		if (p.shape == HEXAGON) {
			// The two upright sides, then the four slanted ones, whatever the hexagon is stretched to.
			float slope = r.height() / 4 / (r.width() / 2),
				reach = Math.abs(dy) + slope * Math.abs(dx) - r.height() / 2;
			return Math.max(0, Math.max(Math.abs(dx) - r.width() / 2, reach / (float) Math.hypot(1, slope)));
		}
		float far = (float) Math.hypot(dx, dy),
			half = Math.min(r.width(), r.height()) / 2;
		if (p.shape == DISC) return Math.max(0, far - half);
		float inner = p.inner * Math.min(unit, high);
		double off = Math.IEEEremainder(Math.atan2(dx, -dy) - pointed(p), 2 * Math.PI),
			beside = Math.max(0, Math.abs(off) - Math.PI * p.share);
		return (float) Math.max(beside * far, Math.max(inner - far, far - half));
	}

	// ----- What a gesture writes -----

	private static String mirror(int side, boolean mirrored) {
		return SIDES[mirrored ? (SIDES.length - side) % SIDES.length : side];
	}

	/** The code of a side of a key, as the finger sees it. */
	String side(Board.Key k, int side) {
		return k.code + mirror(side, mirrored);
	}

	/** The level of a code that writes something: the digits have no capitals. */
	private static String read(Layout l, String code, int level) {
		String v = l.at(code, level);
		return v == null && level == 3 ? l.at(code, 2) : v;
	}

	/**
	 * The nearest side with a letter is meant, when it is at most this far from where the finger went, in eighths of a turn:
	 * a side without a letter gives its angle to its neighbors, but a slide the other way is only a touch that slipped.
	 */
	private static final double NEAR = 2;
	/** Where this thumb goes for each side. */
	final Turns turns = new Turns();
	/** The side last meant, and how far from it the finger went. */
	private int side;
	private double away;

	/** The code of what a gesture means: that of the key itself when no letter is on that side. */
	String meant(Layout l, Board.Key k, Stroke s, int level) {
		int kind = s.kind();
		if (kind == Stroke.TAP || kind == Stroke.CIRCLE) return k.code;
		String best = k.code;
		double least = NEAR,
			way = s.side();
		for (int i = 0; i < SIDES.length; i++) {
			double off = Math.IEEEremainder(way - i, SIDES.length),
				turned = Math.abs(off - turns.of(i));
			String code = side(k, i);
			if (turned < least && read(l, code, level) != null) {
				least = turned;
				best = code;
				side = i;
				away = off;
			}
		}
		return best;
	}

	/** What a gesture writes: a slide out and back, or a circle, gives the capital. */
	String value(Layout l, Board.Key k, Stroke s, int level) {
		int kind = s.kind();
		String v = read(l, meant(l, k, s, level), level);
		return kind == Stroke.TAP || kind == Stroke.SLIDE || v == null ? v : Hotstrings.upper(v);
	}

	/** Remembers where the finger went for the side it was just read as; `learns` is false in a field that must leave no trace. */
	void learn(Board.Key k, String code, boolean learns) {
		if (learns && !code.equals(k.code)) turns.slid(side, away);
		else turns.settle();
	}

	/** Where the letter of a side is written, from the middle of its key, as a share of half the key. */
	private static final float RIM = .7f,
		CORNER = .78f,
		TIGHT = .62f;

	/** The place of a side in a key: where its letter is drawn, and where a screen reader finds it. */
	void spot(Board.Key k, int side, RectF r, float unit, float high, float[] at) {
		Place p = place(k);
		middle(p, r, unit, high, at);
		double angle = (side * 2 * Math.PI) / SIDES.length;
		float across = (float) Math.sin(angle),
			down = (float) -Math.cos(angle),
			w = r.width() / 2,
			h = r.height() / 2;
		if (p.shape == RECTANGLE) {
			// A corner is as near to the edges as a side is.
			across = Math.signum(Math.round(across * 2)) * CORNER;
			down = Math.signum(Math.round(down * 2)) * RIM;
		} else {
			w = h = depth(p, r, unit, high);
			float rim = p.shape == SECTOR ? TIGHT : RIM;
			across *= rim;
			down *= rim;
		}
		at[0] += across * w;
		at[1] += down * h;
	}

	/** Half of what a key has around its middle. */
	private float depth(Place p, RectF r, float unit, float high) {
		float half = Math.min(r.width(), r.height()) / 2;
		return p.shape == SECTOR ? (half - p.inner * Math.min(unit, high)) / 2 : half;
	}

	/** Where the letter of the touch is written. */
	void middle(Board.Key k, RectF r, float unit, float high, float[] at) {
		middle(place(k), r, unit, high, at);
	}

	private void middle(Place p, RectF r, float unit, float high, float[] at) {
		at[0] = r.centerX();
		at[1] = r.centerY();
		if (p.shape != SECTOR) return;
		double angle = pointed(p);
		float far = Math.min(r.width(), r.height()) / 2 - depth(p, r, unit, high);
		at[0] += far * (float) Math.sin(angle);
		at[1] -= far * (float) Math.cos(angle);
	}

	/** The outline of a key, `in` pixels inside it; null for a rectangle, which the usual keys draw. */
	android.graphics.Path outline(Board.Key k, RectF r, float unit, float high) {
		Place p = place(k);
		if (p == null || p.shape == RECTANGLE) return null;
		android.graphics.Path o = new android.graphics.Path();
		float x = r.centerX(),
			y = r.centerY(),
			half = Math.min(r.width(), r.height()) / 2;
		if (p.shape == DISC) o.addCircle(x, y, half, android.graphics.Path.Direction.CW);
		else if (p.shape == HEXAGON) {
			float w = r.width() / 2,
				h = r.height() / 2;
			o.moveTo(x, y - h);
			o.lineTo(x + w, y - h / 2);
			o.lineTo(x + w, y + h / 2);
			o.lineTo(x, y + h);
			o.lineTo(x - w, y + h / 2);
			o.lineTo(x - w, y - h / 2);
			o.close();
		} else {
			float inner = p.inner * Math.min(unit, high) + GAP * unit,
				share = 360 * p.share,
				cut = (float) Math.toDegrees((GAP * unit) / half),
				start = (float) Math.toDegrees(pointed(p)) - 90 - share / 2,
				from = start + cut,
				wide = share - 2 * cut,
				// The gap between two sectors is as wide near the middle as at the rim.
				thin = (float) Math.toDegrees((GAP * unit) / inner),
				near = start + thin;
			o.arcTo(new RectF(x - half, y - half, x + half, y + half), from, wide);
			o.arcTo(new RectF(x - inner, y - inner, x + inner, y + inner), near + share - 2 * thin, 2 * thin - share);
			o.close();
		}
		return o;
	}

	/** Half the space between two sectors, in columns. */
	private static final float GAP = .02f;

	/** Whether a key leaves its letters less room than a rectangle or a hexagon does. */
	boolean narrow(Board.Key k) {
		return place(k).shape == SECTOR;
	}

	// ----- What the word engine reads -----

	/**
	 * How far apart two slides to neighboring sides stand for the word engine, in key widths: as easily taken one for the
	 * other as two keys side by side on a usual keyboard. A big key is itself farther than any slide reaches, since
	 * nobody touches the wrong one that often.
	 */
	private static final double BESIDE = 1;
	/** The sides with letters are a quarter of a turn apart. */
	private static final float OUT = (float) (BESIDE / Math.sqrt(2)),
		APART = 2 * OUT + 1;

	/** The letters, each as a key of its own where only the gestures that miss it by little come near. */
	List<KeyNeighbours.Key> neighbours(Layout l, Board b) {
		List<KeyNeighbours.Key> r = new ArrayList<KeyNeighbours.Key>();
		for (Board.Key k : b.keys) {
			// No slide is taken for the space bar.
			if (k.kind == Board.SPACE) r.add(new KeyNeighbours.Key(" ", 0, APART, APART, 1));
			if (k.kind != Board.CHAR) continue;
			float[] at = new float[2];
			for (int i = -1; i < SIDES.length; i++) {
				String v = l.at(i < 0 ? k.code : side(k, i), 0);
				if (v == null || v.length() != 1) continue;
				where(k, i, at);
				r.add(new KeyNeighbours.Key(v, at[0] - .5f, at[1] - .5f, 1, 1));
			}
		}
		return r;
	}

	private void where(Board.Key k, double side, float[] at) {
		at[0] = number(k.code) * APART;
		at[1] = 0;
		if (side < 0) return;
		double angle = (side * 2 * Math.PI) / SIDES.length;
		at[0] += OUT * (float) Math.sin(angle);
		at[1] -= OUT * (float) Math.cos(angle);
	}

	/** Where a gesture fell among those keys: between two sides when the finger went between them. */
	void fell(Board.Key k, Stroke s, float[] at) {
		int kind = s.kind();
		where(k, kind == Stroke.TAP || kind == Stroke.CIRCLE ? -1 : s.side(), at);
	}
}

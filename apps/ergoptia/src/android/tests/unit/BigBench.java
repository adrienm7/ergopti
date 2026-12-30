package keyboard;

import static org.junit.Assert.*;

import android.view.MotionEvent;
import java.util.List;

/** The fingers that write on the boards of big keys, for the suites that need them. */
public abstract class BigBench extends Bench {

	static final int NARROW = 780,
		OPEN = 1400;
	static final String[] BOARDS = {
		"board-thumb-fr",
		"board-thumb",
		"board-thumbs",
		"board-nine",
		"board-twelve",
		"board-ergopti",
		"board-honeycomb",
		"board-wheel",
	};

	/** The boards whose every letter has a gesture of its own. */
	static final String[] LETTERS = {
		"board-thumb-fr",
		"board-thumb",
		"board-thumbs",
		"board-ergopti",
		"board-honeycomb",
		"board-wheel",
	};

	void board(String id, int width) throws Exception {
		start(width);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		Store.choose(k, id);
		ready();
		settle();
		v.shift = 0;
	}

	Layout layout() throws Exception {
		return (Layout) g("layout");
	}

	List<Board.Key> keys() throws Exception {
		return ((Board) g("board")).keys;
	}

	/** Where the finger lands on a key: the middle of its letter. */
	float[] middle(Board.Key q) throws Exception {
		float unit = (float) g("unit"),
			high = (float) g("rowH"),
			left = (float) g("side") + q.x * unit,
			top = (float) g("keysTop") + q.y * high;
		float[] at = new float[2];
		layout().big.middle(q, new android.graphics.RectF(left, top, left + q.w * unit, top + q.h * high), unit, high, at);
		return at;
	}

	/** Slides from a key, in eighths of a turn from the top, this many times as far as a slide needs, and back or not. */
	void slide(Board.Key q, double side, float far, boolean back) throws Exception {
		float[] at = middle(q);
		float least =
			(Store.prefs(k).getInt(KeyboardView.SLIDES, Shared.Defaults.BIG_SLIDE) / 100f) *
			Math.min((float) g("unit"), (float) g("rowH"));
		float x = (float) (Math.sin((side * Math.PI) / 4) * least * far),
			y = (float) (-Math.cos((side * Math.PI) / 4) * least * far);
		ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
		for (int i = 1; i <= 4; i++) ev(MotionEvent.ACTION_MOVE, at[0] + (x * i) / 4, at[1] + (y * i) / 4);
		if (back) for (int i = 3; i >= 0; i--) ev(MotionEvent.ACTION_MOVE, at[0] + (x * i) / 4, at[1] + (y * i) / 4);
		ev(MotionEvent.ACTION_UP, back ? at[0] : at[0] + x, back ? at[1] : at[1] + y);
	}

	void circle(Board.Key q, int turn) throws Exception {
		float[] at = middle(q);
		float r = 40;
		ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
		for (int i = 0; i <= 12; i++) ev(
			MotionEvent.ACTION_MOVE,
			at[0] + r - r * (float) Math.cos((i * Math.PI) / 6),
			at[1] + turn * r * (float) Math.sin((i * Math.PI) / 6)
		);
		ev(MotionEvent.ACTION_UP, at[0], at[1]);
	}

	/** Writes a text letter by letter, each by its own gesture. */
	void write(String text, boolean capital) throws Exception {
		Layout l = layout();
		for (int i = 0; i < text.length(); i++) {
			String c = text.substring(i, i + 1);
			if (c.equals(" ")) {
				tap(Board.SPACE, null);
				continue;
			}
			gesture(l, c, capital);
		}
	}

	void gesture(Layout l, String c, boolean capital) throws Exception {
		for (Board.Key q : keys()) {
			if (q.kind != Board.CHAR) continue;
			if (c.equals(l.at(q.code, 0))) {
				if (capital) circle(q, 1);
				else {
					float[] at = middle(q);
					ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
					ev(MotionEvent.ACTION_UP, at[0], at[1]);
				}
				return;
			}
			for (int s = 0; s < 8; s++) if (c.equals(l.at(l.big.side(q, s), 0))) {
				slide(q, s, 1.5f, capital);
				return;
			}
		}
		fail(l.id + " has no « " + c + " »");
	}

	Board.Key find(String letter) throws Exception {
		for (Board.Key q : keys()) if (q.kind == Board.CHAR && letter.equals(layout().at(q.code, 0))) return q;
		throw new AssertionError(letter);
	}

	/** What several fingers do at once: the place of each, then its number. */
	void fingers(int action, List<float[]> where) {
		int n = where.size();
		MotionEvent.PointerProperties[] who = new MotionEvent.PointerProperties[n];
		MotionEvent.PointerCoords[] at = new MotionEvent.PointerCoords[n];
		for (int i = 0; i < n; i++) {
			who[i] = new MotionEvent.PointerProperties();
			who[i].id = (int) where.get(i)[2];
			at[i] = new MotionEvent.PointerCoords();
			at[i].x = where.get(i)[0];
			at[i].y = where.get(i)[1];
		}
		long t = android.os.SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, action, n, who, at, 0, 0, 1, 1, 0, 0, 0, 0);
		v.dispatchTouchEvent(e);
		e.recycle();
	}

	/** Where a finger draws a letter. */
	Board.Key penArea() throws Exception {
		for (Board.Key q : keys()) if (q.kind == Board.CHAR && Pen.draws(layout().at(q.code, 0))) return q;
		throw new AssertionError();
	}

	/** Draws one stroke of a letter, told as the build tells the shapes. */
	void stroke(String points) throws Exception {
		float[] at = middle(penArea());
		String[] p = points.split(" ");
		for (int i = 0; i < p.length; i += 2) ev(
			i == 0 ? MotionEvent.ACTION_DOWN : MotionEvent.ACTION_MOVE,
			at[0] - 100 + 2 * Float.parseFloat(p[i]),
			at[1] - 110 + 2 * Float.parseFloat(p[i + 1])
		);
		ev(
			MotionEvent.ACTION_UP,
			at[0] - 100 + 2 * Float.parseFloat(p[p.length - 2]),
			at[1] - 110 + 2 * Float.parseFloat(p[p.length - 1])
		);
	}

	/** Touches the group of each letter. */
	void touches(String text) throws Exception {
		Layout l = layout();
		for (int i = 0; i < text.length(); i++) {
			boolean found = false;
			for (Board.Key q : keys()) {
				if (q.kind != Board.CHAR || found || l.at(q.code, 0).indexOf(text.charAt(i)) < 0) continue;
				float[] at = middle(q);
				ev(0, at[0], at[1]);
				ev(1, at[0], at[1]);
				found = true;
			}
			assertTrue(text, found);
		}
	}
}

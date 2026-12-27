package keyboard;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;

/**
 * What the area of the loops shows: the circle, its sides, and each letter where its loop goes. In a side, the letter in
 * the middle goes straight out and back; the farther one stands, on the right or on the left, the longer that turn is.
 */
final class LoopFace {

	/** Writes one text in the area, as the keys are written. */
	interface Pen {
		void text(String s, float x, float y, float size, int color, boolean bold);
	}

	/** How far the letters stand by the length of their turn, as shares of half the area. */
	private static final float[] FAR = { .5f, .64f, .79f, .92f };
	/** How far aside each turn moves its letter, in radians. */
	private static final double ASIDE = Math.toRadians(8);
	/** The size of the letters by the length of their turn, and that of the letter chosen, as shares of half the area. */
	private static final float[] SIZE = { .17f, .15f, .135f, .125f };
	private static final float CHOSEN = .36f,
		RING = .1f;
	/** How far a loop shown to who learns goes, in radii of the circle, and in how many lines. */
	private static final float SHOWN = 1.5f;
	private static final int LINES = 24;
	private static final double SIDE = (2 * Math.PI) / Loop.SIDES;

	private final float x, y, half, rest;

	/** @param half Half the area, and `rest` the radius of the circle. */
	LoopFace(float x, float y, float half, float rest) {
		this.x = x;
		this.y = y;
		this.half = half;
		this.rest = rest;
	}

	private float across(double angle, float far) {
		return x + far * (float) Math.sin(angle);
	}

	private float down(double angle, float far) {
		return y - far * (float) Math.cos(angle);
	}

	private static int turn(int loop) {
		return (loop % Loop.TURNS) - Loop.MOST;
	}

	/** Where the letter of a loop stands. */
	float[] at(int loop) {
		double angle = (loop / Loop.TURNS) * SIDE + turn(loop) * ASIDE;
		float far = FAR[Math.abs(turn(loop))] * half;
		return new float[] { across(angle, far), down(angle, far) };
	}

	/** The circle and the lines between its sides, `wide` pixels wide. */
	void lines(Canvas c, Paint p, int color, float wide) {
		p.setStyle(Paint.Style.STROKE);
		p.setStrokeWidth(wide);
		p.setColor(color);
		c.drawCircle(x, y, rest, p);
		for (int i = 0; i < Loop.SIDES; i++) {
			double angle = (i + .5) * SIDE;
			c.drawLine(across(angle, rest), down(angle, rest), across(angle, half), down(angle, half), p);
		}
		p.setStyle(Paint.Style.FILL);
	}

	/** Every letter, the straight ones in the color of the keys and the others quieter. */
	void letters(String v, boolean capitals, float scale, int ink, int quiet, Pen pen) {
		for (int i = 0; i < Loop.SIDES * Loop.TURNS; i++) {
			int far = Math.abs(turn(i));
			float[] at = at(i);
			pen.text(shown(v, i, capitals), at[0], at[1], SIZE[far] * half * scale, far == 0 ? ink : quiet, far == 0);
		}
	}

	private static String shown(String v, int loop, boolean capitals) {
		String s = Loops.text(v, loop);
		return capitals ? Hotstrings.upper(s) : s;
	}

	/** The letter that coming back now writes: large in the circle, over the line, and ringed where it stands. */
	void chosen(Canvas c, Paint p, String v, int loop, boolean capitals, int color, int ground, float wide, Pen pen) {
		float[] at = at(loop);
		p.setStyle(Paint.Style.STROKE);
		p.setStrokeWidth(wide);
		p.setColor(color);
		c.drawCircle(at[0], at[1], RING * half, p);
		p.setStyle(Paint.Style.FILL);
		p.setColor(ground);
		c.drawCircle(x, y, rest - wide, p);
		pen.text(shown(v, loop, capitals), x, y, CHOSEN * half, color, true);
	}

	/** The line a finger follows for a loop: from the middle, around, and back. */
	Path way(int loop) {
		double from = (loop / Loop.TURNS) * SIDE,
			turned = turn(loop) * SIDE;
		Path l = new Path();
		l.moveTo(x, y);
		for (int i = 0; i <= LINES; i++) {
			double angle = from + (turned * i) / LINES;
			l.lineTo(across(angle, SHOWN * rest), down(angle, SHOWN * rest));
		}
		// A straight way back would hide the way out.
		if (turned != 0) l.lineTo(across(from + turned, rest / 2), down(from + turned, rest / 2));
		return l;
	}
}

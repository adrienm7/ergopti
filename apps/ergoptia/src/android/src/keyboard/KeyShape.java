package keyboard;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;

/** The outline of a key. Only its drawing changes: the area a finger touches stays the whole key. */
final class KeyShape {

	/** The setting, and its choices, the first one until the user chooses. */
	static final String SHAPE = "keyShape";
	static final String[] SHAPES = Shared.Choices.KEY_SHAPE_ID;
	private static final String SQUIRCLE = "squircle",
		LEAF = "leaf",
		CUT = "cut",
		ARCH = "arch";
	/** How far the curve of a squircle reaches along each side, for each unit of its corner. */
	private static final float REACH = Shared.Tuning.SHAPE_REACH;
	/** The share of the height that the wide corners of a leaf and of an arch take, whatever the setting of the corners. */
	private static final float WIDE = .42f;
	private static final int CORNERS = 8;

	/** Drawn on the thread of the screen alone, one key after the other. */
	private static final Path PATH = new Path();
	private static final float[] RADII = new float[CORNERS];

	private KeyShape() {}

	/** Draws the key with this paint; `corner` is how round the settings want it. */
	static void draw(Canvas c, String shape, float l, float t, float r, float b, float corner, Paint p) {
		float high = Math.min(r - l, b - t),
			round = Math.min(corner, high / 2);
		if (shape.equals(SQUIRCLE)) squircle(l, t, r, b, Math.min(high / 2, round * REACH));
		else if (shape.equals(CUT)) cut(l, t, r, b, round);
		else if (shape.equals(LEAF)) corners(
			l,
			t,
			r,
			b,
			Math.max(round, high * WIDE),
			round / 2,
			Math.max(round, high * WIDE)
		);
		else if (shape.equals(ARCH)) arch(l, t, r, b, Math.max(round, high * WIDE), round / 2);
		else {
			c.drawRoundRect(l, t, r, b, round, round, p);
			return;
		}
		c.drawPath(PATH, p);
	}

	/** Corners that begin before the end of the side, without the break of a circle. */
	private static void squircle(float l, float t, float r, float b, float reach) {
		PATH.rewind();
		PATH.moveTo(l + reach, t);
		PATH.lineTo(r - reach, t);
		PATH.cubicTo(r - reach / 4, t, r, t + reach / 4, r, t + reach);
		PATH.lineTo(r, b - reach);
		PATH.cubicTo(r, b - reach / 4, r - reach / 4, b, r - reach, b);
		PATH.lineTo(l + reach, b);
		PATH.cubicTo(l + reach / 4, b, l, b - reach / 4, l, b - reach);
		PATH.lineTo(l, t + reach);
		PATH.cubicTo(l, t + reach / 4, l + reach / 4, t, l + reach, t);
		PATH.close();
	}

	private static void cut(float l, float t, float r, float b, float by) {
		PATH.rewind();
		PATH.moveTo(l + by, t);
		PATH.lineTo(r - by, t);
		PATH.lineTo(r, t + by);
		PATH.lineTo(r, b - by);
		PATH.lineTo(r - by, b);
		PATH.lineTo(l + by, b);
		PATH.lineTo(l, b - by);
		PATH.lineTo(l, t + by);
		PATH.close();
	}

	/** Two wide corners that face each other, two narrow ones. */
	private static void corners(float l, float t, float r, float b, float first, float second, float third) {
		RADII[0] = RADII[1] = first;
		RADII[2] = RADII[3] = second;
		RADII[4] = RADII[5] = third;
		RADII[6] = RADII[7] = second;
		PATH.rewind();
		PATH.addRoundRect(l, t, r, b, RADII, Path.Direction.CW);
	}

	private static void arch(float l, float t, float r, float b, float above, float below) {
		RADII[0] = RADII[1] = RADII[2] = RADII[3] = above;
		RADII[4] = RADII[5] = RADII[6] = RADII[7] = below;
		PATH.rewind();
		PATH.addRoundRect(l, t, r, b, RADII, Path.Direction.CW);
	}
}

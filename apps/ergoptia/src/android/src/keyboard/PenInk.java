package keyboard;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import java.util.ArrayList;
import java.util.List;

/** What a finger draws, while the letter is not read: its points for Pen, and its line on the screen. */
final class PenInk {

	/** A point nearer than this to the one before tells nothing, in dp. */
	private static final float NEAR = Shared.Tuning.INK_NEAR;

	private final float near;
	private final List<StringBuilder> strokes = new ArrayList<StringBuilder>();
	private final Path line = new Path();

	PenInk(float dp) {
		near = NEAR * dp;
	}

	private static char at(float pixel) {
		return (char) Math.max(0, Math.round(pixel));
	}

	void begin(float x, float y) {
		strokes.add(new StringBuilder().append(at(x)).append(at(y)));
		line.moveTo(x, y);
		// A dot is a line too short to be drawn without its round ends.
		line.lineTo(x + 1, y);
	}

	void to(float x, float y) {
		if (strokes.isEmpty()) return;
		StringBuilder b = strokes.get(strokes.size() - 1);
		if (Math.hypot(x - b.charAt(b.length() - 2), y - b.charAt(b.length() - 1)) < near) return;
		b.append(at(x)).append(at(y));
		line.lineTo(x, y);
	}

	/** The points of the last stroke. */
	String points() {
		return strokes.isEmpty() ? "" : strokes.get(strokes.size() - 1).toString();
	}

	/** The letter is read, or let go. */
	void dry() {
		strokes.clear();
		line.rewind();
	}

	boolean wet() {
		return !strokes.isEmpty();
	}

	void draw(Canvas c, Paint p) {
		c.drawPath(line, p);
	}
}

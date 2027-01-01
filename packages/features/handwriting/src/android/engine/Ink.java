// packages/features/handwriting/src/android/engine/Ink.java
package ergopti.handwriting;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;

/**
 * What a pen or a finger wrote: strokes in the order they were drawn, each with its points. The lengths are
 * in one unit of the caller's choice, x to the right and y downwards.
 */
public final class Ink {

	/** One line, from where the pen touched to where it left. */
	public static final class Stroke {

		private static final int ROOM = Figures.INK_ROOM;

		/** Whether a pen drew it, not a finger. */
		public final boolean pen;
		private float[] xs = new float[ROOM],
			ys = new float[ROOM];
		private int size;

		public Stroke(boolean pen) {
			this.pen = pen;
		}

		public void add(float x, float y) {
			if (size == xs.length) {
				xs = Arrays.copyOf(xs, 2 * size);
				ys = Arrays.copyOf(ys, 2 * size);
			}
			xs[size] = x;
			ys[size++] = y;
		}

		public int size() {
			return size;
		}

		public float x(int i) {
			return xs[i];
		}

		public float y(int i) {
			return ys[i];
		}
	}

	private final List<Stroke> strokes = new ArrayList<Stroke>();

	/** @param stroke One point at least. */
	public void add(Stroke stroke) {
		if (stroke.size() == 0) throw new IllegalArgumentException("a stroke without a point");
		strokes.add(stroke);
	}

	public List<Stroke> strokes() {
		return Collections.unmodifiableList(strokes);
	}

	public boolean isEmpty() {
		return strokes.isEmpty();
	}
}

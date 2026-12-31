package keyboard;

import android.view.inputmethod.InputConnection;

/**
 * What moves, copies or opens the line at the cursor, from the text around it: no key of an Android field does it.
 * The numbers are characters of Java.
 */
final class LineEdit {

	static final String UP = "moveup",
		DOWN = "movedown",
		COPY_UP = "copyup",
		COPY_DOWN = "copydown",
		BELOW = "below";
	private static final String END = "\n";

	/** How far the cursor goes first, and from its new place at the end. */
	final int to, then;
	/** How many characters go before the cursor once it moved, and what is written there. */
	final int removed;
	final String written;

	private LineEdit(int to, int removed, String written, int then) {
		this.to = to;
		this.removed = removed;
		this.written = written;
		this.then = then;
	}

	/** Whether the action is one of these. */
	static boolean has(String action) {
		return (
			action.equals(UP) ||
			action.equals(DOWN) ||
			action.equals(COPY_UP) ||
			action.equals(COPY_DOWN) ||
			action.equals(BELOW)
		);
	}

	/** What an action does between two texts, or null when no line is there for it. */
	static LineEdit of(String action, String before, String after) {
		int start = before.lastIndexOf(END) + 1,
			end = after.indexOf(END),
			right = end < 0 ? after.length() : end;
		String line = before.substring(start) + after.substring(0, right);
		if (action.equals(BELOW)) return new LineEdit(right, 0, END, 0);
		if (action.equals(COPY_DOWN)) return new LineEdit(right, 0, END + line, -right);
		if (action.equals(COPY_UP)) return new LineEdit(right, 0, END + line, -(right + 1 + line.length()));
		if (action.equals(UP)) {
			if (start == 0) return null;
			String above = before.substring(before.lastIndexOf(END, start - 2) + 1, start - 1);
			// lastIndexOf() takes a place before the text for « nothing found »: the line above is then the first.
			return new LineEdit(right, above.length() + 1 + line.length(), line + END + above, -(right + 1 + above.length()));
		}
		if (!action.equals(DOWN)) throw new IllegalArgumentException(action);
		if (end < 0) return null;
		int next = after.indexOf(END, end + 1);
		String below = after.substring(end + 1, next < 0 ? after.length() : next);
		int gone = line.length() + 1 + below.length();
		return new LineEdit(right + 1 + below.length(), gone, below + END + line, -right);
	}

	/** Does it in a field whose cursor stands at `at`. */
	void run(InputConnection c, int at) {
		c.beginBatchEdit();
		c.setSelection(at + to, at + to);
		if (removed > 0) c.deleteSurroundingText(removed, 0);
		c.commitText(written, 1);
		int now = at + to - removed + written.length() + then;
		c.setSelection(now, now);
		c.endBatchEdit();
	}
}

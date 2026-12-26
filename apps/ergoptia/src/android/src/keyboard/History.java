package keyboard;

import android.view.inputmethod.ExtractedText;
import android.view.inputmethod.ExtractedTextRequest;
import android.view.inputmethod.InputConnection;
import java.util.ArrayDeque;
import java.util.Deque;

/**
 * What the text was before each step, to go back to it and forth again. Most fields answer nothing when a keyboard asks
 * them to undo, so the keyboard remembers the text itself: in memory only, for one field, never a password.
 *
 * A step is a run of letters up to the next space, a run of deletions, or one bigger change such as a paste. Going back
 * writes only the part that differs, and puts the cursor where it was.
 */
final class History {

	/** What a change is, to know which ones make a single step. */
	static final int LETTER = 0,
		SPACE = 1,
		DELETE = 2,
		OTHER = 3;
	private static final int MOST = 200,
		LONGEST = 20000;
	/** A pause this long between two changes makes two steps. */
	static final int PAUSE_MS = 3000;

	private static final class State {

		String text;
		int start, end;
	}

	private final Deque<State> undone = new ArrayDeque<State>(),
		done = new ArrayDeque<State>();
	private int kind = -1;
	private long at;

	void clear() {
		done.clear();
		undone.clear();
		kind = -1;
	}

	/** The cursor moved by hand: what comes next is another step. */
	void cut() {
		kind = -1;
	}

	/** Called just before a change. */
	void before(InputConnection c, int next, long now) {
		// A word and the space after it are one step; the first letter of the next word starts another.
		boolean same = next != OTHER && now - at < PAUSE_MS && (next == kind || (kind == LETTER && next == SPACE));
		kind = next;
		at = now;
		if (same) return;
		undone.clear();
		State s = read(c);
		if (s != null) push(done, s);
	}

	private static void push(Deque<State> to, State s) {
		if (!to.isEmpty() && to.peek().text.equals(s.text)) return;
		to.push(s);
		if (to.size() > MOST) to.removeLast();
	}

	/** The whole text of the field, or null when the field does not tell it or holds too much. */
	private static State read(InputConnection c) {
		ExtractedText t = c.getExtractedText(new ExtractedTextRequest(), 0);
		if (t == null || t.text == null || t.startOffset != 0 || t.partialStartOffset >= 0) return null;
		if (t.text.length() > LONGEST || t.selectionStart < 0) return null;
		State s = new State();
		s.text = t.text.toString();
		s.start = Math.min(t.selectionStart, t.selectionEnd);
		s.end = Math.max(t.selectionStart, t.selectionEnd);
		return s;
	}

	boolean undo(InputConnection c) {
		return go(c, done, undone);
	}

	boolean redo(InputConnection c) {
		return go(c, undone, done);
	}

	/** Whether the text became that of the last step of `from`; the one it had goes to `to`. */
	private boolean go(InputConnection c, Deque<State> from, Deque<State> to) {
		State now = read(c);
		if (now == null) return false;
		// A step that changed nothing is no step.
		while (!from.isEmpty() && from.peek().text.equals(now.text)) from.pop();
		if (from.isEmpty()) return false;
		State then = from.pop();
		push(to, now);
		kind = -1;
		write(c, now.text, then);
		return true;
	}

	private static void write(InputConnection c, String now, State then) {
		int most = Math.min(now.length(), then.text.length()),
			head = 0,
			tail = 0;
		while (head < most && now.charAt(head) == then.text.charAt(head)) head++;
		if (head > 0 && Character.isHighSurrogate(now.charAt(head - 1))) head--;
		while (tail < most - head && now.charAt(now.length() - 1 - tail) == then.text.charAt(then.text.length() - 1 - tail))
			tail++;
		if (tail > 0 && Character.isLowSurrogate(now.charAt(now.length() - tail))) tail--;
		c.beginBatchEdit();
		c.finishComposingText();
		c.setSelection(head, now.length() - tail);
		c.commitText(then.text.substring(head, then.text.length() - tail), 1);
		c.setSelection(then.start, then.end);
		c.endBatchEdit();
	}
}

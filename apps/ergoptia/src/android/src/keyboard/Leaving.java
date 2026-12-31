package keyboard;

import android.view.inputmethod.ExtractedText;
import android.view.inputmethod.ExtractedTextRequest;
import android.view.inputmethod.InputConnection;

/**
 * The end of a message corrected as soon as a finger touches the application, before its own button can send it: Android
 * tells a keyboard that such a touch begins, and neither where it is nor what it does. So the correction is only lent: a
 * field that is not emptied right after was not sent, and takes back what was typed.
 */
final class Leaving {

	/** How long a button may take to send. */
	static final int MS = Shared.Tuning.WAITS_SENT;

	private final String from;
	private final String to;
	/** Where the corrected text begins in the field. */
	private final int at;

	private Leaving(String from, String to, int at) {
		this.from = from;
		this.to = to;
		this.at = at;
	}

	/** Writes the end of a text anew; null, and nothing written, in a field that could not take it back. */
	static Leaving lend(InputConnection c, String from, String to) {
		ExtractedText x = read(c);
		if (x == null || x.selectionStart != x.selectionEnd || x.selectionEnd != x.text.length()) return null;
		int start = x.selectionEnd - from.length();
		if (start < 0 || !from.contentEquals(x.text.subSequence(start, x.selectionEnd))) return null;
		c.beginBatchEdit();
		c.deleteSurroundingText(from.length(), 0);
		c.commitText(to, 1);
		c.endBatchEdit();
		return new Leaving(from, to, x.startOffset + start);
	}

	/** Whether the field was emptied: the message is gone. */
	static boolean isSent(InputConnection c) {
		ExtractedText x = read(c);
		return x != null && x.text.length() == 0;
	}

	/** Puts back what was typed, wherever the cursor went meanwhile; nothing when the text is not there any more. */
	void takeBack(InputConnection c) {
		ExtractedText x = read(c);
		if (x == null) return;
		int start = at - x.startOffset,
			end = start + to.length();
		if (start < 0 || end > x.text.length() || !to.contentEquals(x.text.subSequence(start, end))) return;
		c.beginBatchEdit();
		c.setSelection(at, at + to.length());
		c.commitText(from, 1);
		c.setSelection(moved(x.startOffset + x.selectionStart), moved(x.startOffset + x.selectionEnd));
		c.endBatchEdit();
	}

	/** Where a place of the field is once the typed text is back. */
	private int moved(int place) {
		int end = at + to.length();
		return place >= end ? place - to.length() + from.length() : Math.min(place, at + from.length());
	}

	private static ExtractedText read(InputConnection c) {
		ExtractedText x = c == null ? null : c.getExtractedText(new ExtractedTextRequest(), 0);
		return x == null || x.text == null ? null : x;
	}
}

package keyboard;

import static org.junit.Assert.*;

import android.text.Selection;
import android.view.KeyEvent;
import android.view.View;
import android.view.inputmethod.*;
import org.junit.*;

/** The actions on a line and a paragraph, in fields that tell only a part of what they hold. */
public class ActionLinesTest extends Bench {

	/** A field that says where its selection is as `from` and `to`, and what follows it only when it `tells`. */
	private final class Partial extends Fake {

		Integer from, to;
		boolean tells = true;
		final StringBuilder keys = new StringBuilder();

		Partial() {
			super(new View(k));
		}

		@Override
		public ExtractedText getExtractedText(ExtractedTextRequest q, int f) {
			ExtractedText t = super.getExtractedText(q, f);
			if (from != null) t.selectionStart = from;
			if (to != null) t.selectionEnd = to;
			return t;
		}

		@Override
		public CharSequence getTextAfterCursor(int n, int flags) {
			return tells ? super.getTextAfterCursor(n, flags) : null;
		}

		@Override
		public boolean sendKeyEvent(KeyEvent e) {
			if (e.getAction() == KeyEvent.ACTION_DOWN) keys.append(e.getKeyCode()).append(' ');
			return super.sendKeyEvent(e);
		}
	}

	/** How much of the text the actions ask for at once. */
	private static final int LIMIT = 4000;

	private Partial field(String text, int at) {
		Partial f = new Partial();
		k.f = f;
		f.e.append(text);
		Selection.setSelection(f.e, at);
		return f;
	}

	private int cursor() {
		return Selection.getSelectionEnd(k.f.e);
	}

	/** The next paragraph begins after the end of this line; at the end of the text, the cursor stays there. */
	@Test
	public void theNextParagraph() {
		start(1170);
		Partial f = field("un\ndeux", 1);
		k.act("paranext");
		assertEquals(3, cursor());
		k.act("paranext");
		assertEquals(7, cursor());
		k.act("paranext");
		assertEquals(7, cursor());
		// Of a field that hides what follows, nothing is known to go to.
		Selection.setSelection(f.e, 1);
		f.tells = false;
		k.act("paranext");
		assertEquals(1, cursor());
		assertEquals("", f.keys.toString());
	}

	/** The field cuts what follows in the middle of an emoji: the cursor stops before it, never between its halves. */
	@Test
	public void anEmojiAtTheLimit() {
		start(1170);
		StringBuilder b = new StringBuilder();
		while (b.length() < LIMIT - 1) b.append('a');
		field(b + "😀b", 0);
		k.act("paranext");
		assertEquals(LIMIT - 1, cursor());
	}

	/** A selection the field does not know is told by either end below 0: the keys of a computer do it then. */
	@Test
	public void aSelectionNobodyKnows() {
		start(1170);
		for (int end = 0; end < 2; end++) {
			Partial f = field("un\ndeux", 1);
			if (end == 0) f.from = -1;
			else f.to = -1;
			k.act("paranext");
			assertTrue(f.keys.toString(), f.keys.toString().contains(KeyEvent.KEYCODE_DPAD_DOWN + " "));
		}
	}
}

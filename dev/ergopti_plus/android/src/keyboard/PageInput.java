package keyboard;

import android.text.Editable;
import android.text.Selection;
import android.text.SpannableStringBuilder;
import android.view.KeyEvent;
import android.view.View;
import android.view.inputmethod.BaseInputConnection;

/** The text of a page, such as a search: the keys write here as they would in an application. */
final class PageInput extends BaseInputConnection {

	private final Editable text = new SpannableStringBuilder();
	private final Runnable changed;

	PageInput(View v, Runnable changed) {
		super(v, true);
		this.changed = changed;
		Selection.setSelection(text, 0);
	}

	@Override
	public Editable getEditable() {
		return text;
	}

	/** The place of the cursor. */
	int cursor() {
		return Selection.getSelectionEnd(text);
	}

	int length() {
		return text.length();
	}

	void move(int at) {
		Selection.setSelection(text, at);
		changed.run();
	}

	/** Replaces everything, with the cursor at the end. */
	void set(String s) {
		text.replace(0, text.length(), s);
		move(text.length());
	}

	@Override
	public String toString() {
		return text.toString();
	}

	@Override
	public boolean commitText(CharSequence t, int cursor) {
		boolean ok = super.commitText(t, cursor);
		changed.run();
		return ok;
	}

	@Override
	public boolean setComposingText(CharSequence t, int cursor) {
		boolean ok = super.setComposingText(t, cursor);
		changed.run();
		return ok;
	}

	@Override
	public boolean deleteSurroundingText(int before, int after) {
		boolean ok = super.deleteSurroundingText(before, after);
		changed.run();
		return ok;
	}

	@Override
	public boolean sendKeyEvent(KeyEvent e) {
		if (e.getAction() != KeyEvent.ACTION_DOWN) return true;
		int at = cursor(),
			n = text.length(),
			before = at == 0 ? 0 : Character.offsetByCodePoints(text, at, -1),
			after = at == n ? n : Character.offsetByCodePoints(text, at, 1);
		switch (e.getKeyCode()) {
			case KeyEvent.KEYCODE_DEL:
				text.delete(before, at);
				break;
			case KeyEvent.KEYCODE_FORWARD_DEL:
				text.delete(at, after);
				break;
			case KeyEvent.KEYCODE_DPAD_LEFT:
				Selection.setSelection(text, before);
				break;
			case KeyEvent.KEYCODE_DPAD_RIGHT:
				Selection.setSelection(text, after);
				break;
			case KeyEvent.KEYCODE_MOVE_HOME:
				Selection.setSelection(text, 0);
				break;
			case KeyEvent.KEYCODE_MOVE_END:
				Selection.setSelection(text, n);
				break;
			default: // The other keys have nothing to do in a page.
				return true;
		}
		changed.run();
		return true;
	}

	/** A page has no sentence to begin, so no capital by itself. */
	@Override
	public int getCursorCapsMode(int modes) {
		return 0;
	}
}

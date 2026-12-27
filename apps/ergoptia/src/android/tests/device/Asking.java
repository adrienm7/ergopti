package probe;

import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;

/** The same, which asks the page what its text is before it lets Android know that it is there. */
public final class Asking extends Low {

	private static final int AROUND = 80;

	@Override
	public void onStartInputView(EditorInfo a, boolean restarting) {
		super.onStartInputView(a, restarting);
		InputConnection c = getCurrentInputConnection();
		if (c == null) return;
		c.getCursorCapsMode(a.inputType);
		c.getTextBeforeCursor(AROUND, 0);
		c.getSelectedText(0);
		c.getTextAfterCursor(AROUND, 0);
	}
}

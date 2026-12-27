package probe;

import android.inputmethodservice.InputMethodService;
import android.view.View;
import android.widget.TextView;

/** The least a keyboard may be: what it does too is the doing of Android. It writes nothing. */
public class Plain extends InputMethodService {

	private static final int LINES = 6,
		SIZE = 32;

	@Override
	public View onCreateInputView() {
		TextView keys = new TextView(this);
		keys.setLines(LINES);
		keys.setTextSize(SIZE);
		keys.setBackgroundColor(0xff204d55);
		keys.setTextColor(0xffffffff);
		StringBuilder said = new StringBuilder();
		for (int i = 0; i < LINES; i++) said.append("a z e r t y u i o p q s d f g h j k l m\n");
		keys.setText(said);
		return keys;
	}
}

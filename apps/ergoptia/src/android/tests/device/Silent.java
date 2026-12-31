package probe;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.os.Bundle;
import android.view.WindowManager;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputConnectionWrapper;
import android.view.inputmethod.InputMethodManager;
import android.view.inputmethod.SurroundingText;
import android.widget.EditText;

/** A field that takes what is written and shows nothing of it to the keyboard, as a remote desktop or a game does. */
public class Silent extends Activity {

	private BroadcastReceiver answers;

	private static final class Mute extends EditText {

		Mute(Context c) {
			super(c);
		}

		@Override
		public InputConnection onCreateInputConnection(EditorInfo i) {
			InputConnection own = super.onCreateInputConnection(i);
			i.initialSelStart = i.initialSelEnd = -1;
			if (android.os.Build.VERSION.SDK_INT >= 30) i.setInitialSurroundingText("");
			return new InputConnectionWrapper(own, true) {
				@Override
				public CharSequence getTextBeforeCursor(int n, int flags) {
					return null;
				}

				@Override
				public CharSequence getTextAfterCursor(int n, int flags) {
					return null;
				}

				@Override
				public CharSequence getSelectedText(int flags) {
					return null;
				}

				@Override
				public SurroundingText getSurroundingText(int before, int after, int flags) {
					return null;
				}

				@Override
				public android.view.inputmethod.ExtractedText getExtractedText(
					android.view.inputmethod.ExtractedTextRequest request,
					int flags
				) {
					return null;
				}
			};
		}
	}

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		final EditText field = new Mute(this);
		field.setFitsSystemWindows(true);
		setContentView(field);
		getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE);
		field.requestFocus();
		answers = Answers.on(
			this,
			"probe.SILENT",
			new Answers.Source() {
				public String answer(String what) {
					// « fill-100 » : so many words, the cursor after the last.
					if (what.startsWith("fill-")) {
						StringBuilder words = new StringBuilder();
						for (int i = Integer.parseInt(what.substring(5)); i > 0; i--) words.append("abcdefghi ");
						field.setText(words);
						field.setSelection(field.length());
						field.requestFocus();
						getSystemService(InputMethodManager.class).showSoftInput(field, 0);
					}
					return String.valueOf(field.length());
				}
			}
		);
	}

	@Override
	protected void onDestroy() {
		unregisterReceiver(answers);
		super.onDestroy();
	}
}

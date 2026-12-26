package probe;

import android.app.Activity;
import android.os.Bundle;
import android.view.Gravity;
import android.widget.EditText;

/** An application of its own with one field, the same on every Android; it says what the field holds. */
public final class Field extends Activity {

	private EditText field;

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		field = new EditText(this);
		field.setGravity(Gravity.TOP);
		// Recent systems draw the page under their bars; the text must stay readable in the pictures.
		field.setFitsSystemWindows(true);
		setContentView(field);
		field.requestFocus();
		Answers.on(
			this,
			"probe.FIELD",
			new Answers.Source() {
				public String answer(String what) {
					if ("clear".equals(what)) field.setText("");
					return field.getText().toString();
				}
			}
		);
	}
}

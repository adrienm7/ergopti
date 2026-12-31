package keyboard;

import android.app.Activity;
import android.app.AlertDialog;
import android.appwidget.AppWidgetManager;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.DialogInterface;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.speech.RecognizerIntent;
import android.text.InputType;
import android.view.WindowManager;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.Toast;
import java.util.List;

/**
 * What a widget asks of a screen, over the home screen and gone right after: the note, a text spoken into it, or Android's
 * list of keyboards, which only shows for an application in front.
 */
public class Notepad extends Activity {

	static final String WRITE = "keyboard.note.WRITE",
		DICTATE = "keyboard.note.DICTATE",
		CHOOSE = "keyboard.note.CHOOSE";
	private static final int SPOKEN = 1; // system-api: the request code of an answer to startActivityForResult
	private boolean asked;

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		String what = getIntent().getAction();
		if (WRITE.equals(what)) write();
		else if (AppWidgetManager.ACTION_APPWIDGET_CONFIGURE.equals(what)) choices();
		else if (!DICTATE.equals(what) && !CHOOSE.equals(what)) finish();
		else if (DICTATE.equals(what) && b == null) dictate();
	}

	/** The launcher asks for the choices of a widget. Before Android 12 it asks as it adds one, which then goes on alone. */
	private void choices() {
		setResult(RESULT_OK, new Intent().putExtras(getIntent()));
		if (Build.VERSION.SDK_INT >= 31) startActivity(
			new Intent(this, Reglages.class).setAction(Intent.ACTION_VIEW).putExtra(Reglages.PAGE, Reglages.WIDGETS)
		);
		finish();
	}

	private void write() {
		final Ui ui = new Ui(this);
		final EditText field = new EditText(this);
		field.setInputType(
			InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
		);
		field.setText(Widgets.note(this));
		field.setSelection(field.length());
		field.setTextColor(ui.ink);
		FrameLayout around = new FrameLayout(this);
		around.setPadding(ui.px(20), ui.px(8), ui.px(20), 0);
		around.addView(field);
		String name = Say.of(this).get("name.note");
		field.setContentDescription(name);
		AlertDialog d = new AlertDialog.Builder(this)
			.setTitle(name)
			.setView(around)
			.setPositiveButton(
				android.R.string.ok,
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						Widgets.note(Notepad.this, field.getText().toString().trim());
					}
				}
			)
			.setNegativeButton(android.R.string.cancel, null)
			.create();
		d.setOnDismissListener(
			new DialogInterface.OnDismissListener() {
				public void onDismiss(DialogInterface d) {
					finish();
				}
			}
		);
		d.getWindow().setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_STATE_VISIBLE);
		d.show();
		field.requestFocus();
	}

	private void dictate() {
		try {
			startActivityForResult(
				new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).putExtra(
					RecognizerIntent.EXTRA_LANGUAGE_MODEL,
					RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
				),
				SPOKEN
			);
		} catch (ActivityNotFoundException e) {
			Toast.makeText(this, Dictee.NONE, Toast.LENGTH_LONG).show();
			finish();
		}
	}

	@Override
	protected void onActivityResult(int asked, int answer, Intent data) {
		super.onActivityResult(asked, answer, data);
		List<String> said = data == null ? null : data.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS);
		if (asked == SPOKEN && answer == RESULT_OK && said != null && !said.isEmpty()) {
			String note = Widgets.note(this);
			Widgets.note(this, note.isEmpty() ? said.get(0) : note + "\n" + said.get(0));
		}
		finish();
	}

	/** Android's list takes the focus; it comes back once the list closed, and this screen then has nothing left to do. */
	@Override
	public void onWindowFocusChanged(boolean focused) {
		super.onWindowFocusChanged(focused);
		if (!focused || !CHOOSE.equals(getIntent().getAction())) return;
		if (asked) finish();
		else ((InputMethodManager) getSystemService(Context.INPUT_METHOD_SERVICE)).showInputMethodPicker();
		asked = true;
	}
}

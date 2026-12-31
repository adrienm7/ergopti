package probe;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.os.Bundle;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;

/** An application of its own with one field, the same on every Android; it says what the field holds. */
public class Field extends Activity {

	private EditText field;
	private BroadcastReceiver answers;

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		field = new EditText(this);
		field.setGravity(Gravity.TOP);
		// Recent systems draw the page under their bars; the text must stay readable in the pictures.
		field.setFitsSystemWindows(true);
		setContentView(field);
		// A color no keyboard has: what shows it around a floating one belongs to this page.
		getWindow().setNavigationBarColor(0xffffc107);
		// A field without height loses the cursor, and the keyboard goes: the log tells it from a keyboard that leaves.
		field.setOnFocusChangeListener(
			new View.OnFocusChangeListener() {
				@Override
				public void onFocusChange(View v, boolean has) {
					Log.i("Probe", action() + (has ? " has" : " loses") + " the cursor, " + v.getHeight() + " high");
				}
			}
		);
		field.requestFocus();
		answers = Answers.on(
			this,
			action(),
			new Answers.Source() {
				public String answer(String what) throws java.io.IOException {
					if ("clear".equals(what)) field.setText("");
					if ("wallpaper".equals(what)) paper();
					// What a touch on the field does: an old Android forgets it while the keyboard is still starting, and
					// the field may have lost the focus while the page was away.
					if ("show".equals(what) && field.requestFocus()) getSystemService(InputMethodManager.class).showSoftInput(
						field,
						0
					);
					return field.getText().toString();
				}
			}
		);
	}

	/** Gives the phone a wallpaper of a color nothing else has. */
	private void paper() throws java.io.IOException {
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(64, 64, android.graphics.Bitmap.Config.ARGB_8888);
		b.eraseColor(0xffff00ff);
		android.app.WallpaperManager.getInstance(this).setBitmap(b);
	}

	/** The size this page takes when the screen turns: one that is no longer shown may take it too, or keep the former. */
	@Override
	public void onConfigurationChanged(android.content.res.Configuration c) {
		super.onConfigurationChanged(c);
		Log.i("Probe", action() + " turns to " + c.screenWidthDp + " x " + c.screenHeightDp);
	}

	/** When this page is no longer the one of the user, to compare with what the keyboard does then. */
	@Override
	public void onWindowFocusChanged(boolean has) {
		super.onWindowFocusChanged(has);
		Log.i("Probe", action() + (has ? " has" : " loses") + " the window");
	}

	/** What this page answers to. */
	String action() {
		return "probe.FIELD";
	}

	/** Another bar of Android makes the page again: the former one must not answer for it. */
	@Override
	protected void onDestroy() {
		unregisterReceiver(answers);
		super.onDestroy();
	}
}

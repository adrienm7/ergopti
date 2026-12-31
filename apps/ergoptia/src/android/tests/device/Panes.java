package probe;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.view.inputmethod.InputMethodManager;
import android.webkit.WebView;
import android.widget.EditText;
import android.widget.LinearLayout;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * An application in two panes, a list and a text to write at the bottom of the other, as a tablet shows a mail: it
 * says what Android told it of the keyboard, what became of its panes, and which touches came through.
 */
public class Panes extends Activity {

	private static final String PAGE =
		"<body style='margin:0;height:100vh;display:flex;flex-direction:column;justify-content:flex-end'>" +
		"<textarea id='t' rows='3' style='width:100%;box-sizing:border-box'></textarea></body>";

	private View list, writing, field;
	private WindowInsets told;
	private int touches;
	private BroadcastReceiver answers;

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		answers = Answers.on(
			this,
			"probe.PANES",
			new Answers.Source() {
				public String answer(String what) throws Exception {
					return Panes.this.answer(what);
				}
			}
		);
		make("view", WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE);
	}

	@Override
	protected void onDestroy() {
		unregisterReceiver(answers);
		super.onDestroy();
	}

	/** Makes both panes with a field of this kind, « view » or « web », in a window that gives way in this manner. */
	private void make(String kind, int adjust) {
		getWindow().setSoftInputMode(adjust);
		touches = 0;
		LinearLayout both = new LinearLayout(this);
		View left = new View(this);
		left.setBackgroundColor(0xffe0e0e0);
		left.setOnTouchListener(
			new View.OnTouchListener() {
				public boolean onTouch(View v, MotionEvent e) {
					if (e.getActionMasked() == MotionEvent.ACTION_DOWN) touches++;
					return true;
				}
			}
		);
		list = left;
		if (kind.equals("web")) {
			WebView page = new WebView(this);
			page.getSettings().setJavaScriptEnabled(true);
			page.loadDataWithBaseURL(null, PAGE, "text/html", "UTF-8", null);
			writing = field = page;
		} else {
			LinearLayout pane = new LinearLayout(this);
			pane.setGravity(Gravity.BOTTOM);
			EditText text = new EditText(this);
			text.setLines(3);
			pane.addView(text, new LinearLayout.LayoutParams(-1, -2));
			writing = pane;
			field = text;
		}
		both.addView(list, new LinearLayout.LayoutParams(0, -1, 1));
		both.addView(writing, new LinearLayout.LayoutParams(0, -1, 1));
		both.setOnApplyWindowInsetsListener(
			new View.OnApplyWindowInsetsListener() {
				public WindowInsets onApplyWindowInsets(View v, WindowInsets w) {
					told = w;
					return v.onApplyWindowInsets(w);
				}
			}
		);
		both.setFitsSystemWindows(true);
		setContentView(both);
	}

	private String answer(String what) throws JSONException {
		if (what.startsWith("make:")) {
			String[] f = what.split(":");
			make(
				f[1],
				f[2].equals("pan")
					? WindowManager.LayoutParams.SOFT_INPUT_ADJUST_PAN
					: f[2].equals("nothing")
						? WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING
						: WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
			);
			return "done";
		}
		if (what.equals("beside")) {
			// Android 12L and later then part the screen in two, as when a person drags an application beside another.
			startActivity(
				new Intent(this, Field.class).addFlags(
					Intent.FLAG_ACTIVITY_LAUNCH_ADJACENT | Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_MULTIPLE_TASK
				)
			);
			return "done";
		}
		if (what.equals("show")) {
			field.requestFocus();
			getSystemService(InputMethodManager.class).showSoftInput(field, 0);
			return "done";
		}
		return new JSONObject()
			.put("list", box(list))
			.put("writing", box(writing))
			.put("field", box(field))
			.put("scrolled", getWindow().getDecorView().getRootView().getScrollY())
			.put("keyboard", keyboard())
			.put("touches", touches)
			.put("several", Build.VERSION.SDK_INT >= 24 && isInMultiWindowMode())
			.toString();
	}

	/** The height that this window was told the keyboard takes; -1 when it was told nothing yet. */
	private int keyboard() {
		if (told == null) return -1;
		return Build.VERSION.SDK_INT >= 30
			? told.getInsets(WindowInsets.Type.ime()).bottom
			: told.getSystemWindowInsetBottom();
	}

	private static JSONArray box(View v) {
		int[] at = new int[2];
		v.getLocationOnScreen(at);
		return new JSONArray()
			.put(at[0])
			.put(at[1])
			.put(at[0] + v.getWidth())
			.put(at[1] + v.getHeight());
	}
}

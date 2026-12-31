package probe;

import android.content.BroadcastReceiver;
import android.graphics.Matrix;
import android.graphics.RectF;
import android.inputmethodservice.InputMethodService;
import android.os.Build;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.CursorAnchorInfo;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.widget.FrameLayout;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * A keyboard as wide as one pane, for the study of the mode « under the field »: what it tells Android of its
 * height is chosen from outside, and it says where it learned that the field is. It writes nothing.
 */
public class Under extends InputMethodService {

	/** What Android is told: the height as usual, nothing at all, or only that the keys hide something. */
	private static final String DECLARED = "declared",
		FLOATING = "floating",
		MIXED = "mixed";
	/** The height of the keys, in dp. */
	private static final int HIGH = 280;

	private String way = DECLARED;
	/** Whether the keys are at the right; how wide they are, in percent of the screen. */
	private boolean right = true;
	private int share = 50;
	private FrameLayout whole;
	private View keys;
	private BroadcastReceiver answers;
	private CursorAnchorInfo place;
	private boolean bounds, cursor;

	@Override
	public void onCreate() {
		super.onCreate();
		answers = Answers.on(
			this,
			"probe.UNDER",
			new Answers.Source() {
				public String answer(String what) throws Exception {
					return Under.this.answer(what);
				}
			}
		);
	}

	@Override
	public void onDestroy() {
		unregisterReceiver(answers);
		super.onDestroy();
	}

	/** « floating:right:50 » chooses; « state » tells. */
	private String answer(String what) throws JSONException {
		if (!what.equals("state")) {
			String[] f = what.split(":");
			way = f[0];
			right = f[1].equals("right");
			share = Integer.parseInt(f[2]);
			if (whole != null) lay();
			return "done";
		}
		return new JSONObject()
			.put("way", way)
			.put("shown", isInputViewShown())
			.put("keys", keys == null ? JSONObject.NULL : box(keys))
			.put("boundsAsked", bounds)
			.put("cursorAsked", cursor)
			.put("field", place == null ? JSONObject.NULL : field())
			.put("line", place == null ? JSONObject.NULL : line())
			.toString();
	}

	private static JSONArray box(View v) {
		int[] at = new int[2];
		v.getLocationOnScreen(at);
		return box(new RectF(at[0], at[1], at[0] + v.getWidth(), at[1] + v.getHeight()));
	}

	private static JSONArray box(RectF r) {
		return new JSONArray()
			.put((int) r.left)
			.put((int) r.top)
			.put((int) r.right)
			.put((int) r.bottom);
	}

	/** Where the whole field is, on the screen; Android tells it since 13. */
	private Object field() {
		if (Build.VERSION.SDK_INT < 33 || place.getEditorBoundsInfo() == null) return JSONObject.NULL;
		RectF r = place.getEditorBoundsInfo().getEditorBounds();
		return r == null ? JSONObject.NULL : onScreen(r);
	}

	/** Where the cursor is: the least an application says, and all of it before Android 13. */
	private Object line() {
		float x = place.getInsertionMarkerHorizontal();
		if (Float.isNaN(x)) return JSONObject.NULL;
		return onScreen(new RectF(x, place.getInsertionMarkerTop(), x, place.getInsertionMarkerBottom()));
	}

	private JSONArray onScreen(RectF r) {
		RectF at = new RectF(r);
		Matrix m = place.getMatrix();
		if (m != null) m.mapRect(at);
		return box(at);
	}

	@Override
	public View onCreateInputView() {
		whole = new FrameLayout(this);
		keys = new View(this);
		keys.setBackgroundColor(0xff204d55);
		whole.addView(keys);
		lay();
		return whole;
	}

	private void lay() {
		android.util.DisplayMetrics m = getResources().getDisplayMetrics();
		keys.setLayoutParams(
			new FrameLayout.LayoutParams(
				(m.widthPixels * share) / 100,
				Math.round(HIGH * m.density),
				Gravity.BOTTOM | (right ? Gravity.RIGHT : Gravity.LEFT)
			)
		);
		getWindow().getWindow().setBackgroundDrawable(null);
	}

	@Override
	public void onStartInputView(EditorInfo i, boolean again) {
		super.onStartInputView(i, again);
		place = null;
		InputConnection c = getCurrentInputConnection();
		int now = InputConnection.CURSOR_UPDATE_IMMEDIATE | InputConnection.CURSOR_UPDATE_MONITOR;
		bounds =
			Build.VERSION.SDK_INT >= 33 &&
			c != null &&
			c.requestCursorUpdates(now, InputConnection.CURSOR_UPDATE_FILTER_EDITOR_BOUNDS);
		cursor = !bounds && c != null && c.requestCursorUpdates(now);
	}

	@Override
	public void onUpdateCursorAnchorInfo(CursorAnchorInfo i) {
		place = i;
	}

	@Override
	public boolean onEvaluateFullscreenMode() {
		return false;
	}

	@Override
	public void onComputeInsets(Insets o) {
		super.onComputeInsets(o);
		if (keys == null) return;
		int[] at = new int[2];
		keys.getLocationInWindow(at);
		int bottom = at[1] + keys.getHeight();
		o.contentTopInsets = way.equals(DECLARED) ? at[1] : bottom;
		o.visibleTopInsets = way.equals(FLOATING) ? bottom : at[1];
		o.touchableInsets = Insets.TOUCHABLE_INSETS_REGION;
		// Beside the keys the touches are those of the application, whatever it was told.
		o.touchableRegion.set(at[0], at[1], at[0] + keys.getWidth(), bottom);
	}
}

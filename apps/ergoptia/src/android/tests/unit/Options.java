package keyboard;

import android.app.*;
import android.content.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.shadows.*;

/** Drives the pages of the settings as a finger does: each switch, slider, line and choice, with the keyboard open. */
public abstract class Options extends Bench {

	Reglages a;
	SharedPreferences p;

	void open(int width) {
		start(width);
		p = Store.prefs(k);
		// Every line is tried, those kept for later too. The page of the applications lists those the keyboard was used in.
		p.edit().putString(PerApp.SEEN, "org.mail\norg.web\n").putBoolean(Reglages.ALL, true).commit();
		a = page();
		settle(a);
	}

	void settle(Reglages a) {
		ShadowLooper.idleMainLooper();
		lay();
	}

	/** What the page in sight lets a finger press, from top to bottom. */
	List<View> pressed(View w) {
		List<View> l = new ArrayList<>();
		if (w.getVisibility() != View.VISIBLE || w instanceof KeyboardView) return l;
		if (w.hasOnClickListeners() || w instanceof SeekBar) l.add(w);
		else if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) l.addAll(
			pressed(((ViewGroup) w).getChildAt(i))
		);
		return l;
	}

	List<View> body() throws Exception {
		java.lang.reflect.Field f = Reglages.class.getDeclaredField("body");
		f.setAccessible(true);
		return pressed((View) f.get(a));
	}

	/** What a row says, for the failures. */
	static String words(View w) {
		if (w instanceof TextView) return "" + ((TextView) w).getText();
		if (!(w instanceof ViewGroup)) return "" + w.getContentDescription();
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) b.append(words(((ViewGroup) w).getChildAt(i))).append(
			' '
		);
		return b.toString().trim();
	}

	static Switch inside(View w) {
		if (w instanceof Switch) return (Switch) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			Switch s = inside(((ViewGroup) w).getChildAt(i));
			if (s != null) return s;
		}
		return null;
	}

	AlertDialog dialog() {
		AlertDialog d = ShadowAlertDialog.getLatestAlertDialog();
		return d != null && d.isShowing() ? d : null;
	}

	/** Whatever was chosen, the keyboard shows its keys and still writes. */
	void works(String where) throws Exception {
		settle(a);
		// A theme makes Android build the page again. The messages it posts for later (a scroll bar that fades) hold every
		// page built, as long as the clock stands still: 248 of them filled the memory of a worker.
		if (a.isDestroyed()) ShadowLooper.idleMainLooper(LATER, java.util.concurrent.TimeUnit.SECONDS);
		// What a page stores is what a backup brings back.
		for (Map.Entry<String, ?> x : p.getAll().entrySet())
			Assert.assertTrue(where + " stores " + x + ", that Known refuses", Known.takes(x.getKey(), x.getValue()));
		Assert.assertTrue(where, v.getHeight() > 0);
		v.draw(new android.graphics.Canvas(sheet()));
		Board b = (Board) g("board");
		for (Board.Key q : b.keys)
			Assert.assertTrue(
				where + ": key " + q.kind + " " + q.code + " stands outside",
				q.x > -.01f && q.x + q.w < b.width + .01f && q.y > -.01f && q.y + q.h < b.height() + .01f
			);
		k.f.e.clear();
		k.value("a");
		Assert.assertTrue(where, k.f.e.toString().equalsIgnoreCase("a"));
		k.f.e.clear();
	}

	private android.graphics.Bitmap paper;

	android.graphics.Bitmap sheet() {
		if (paper == null) paper = android.graphics.Bitmap.createBitmap(200, 200, android.graphics.Bitmap.Config.ARGB_8888);
		return paper;
	}

	/** The application whose own page is under test, or null for the list of them. */
	String inner;

	private void shown(int i) throws Exception {
		java.lang.reflect.Field f = Reglages.class.getDeclaredField("only");
		f.setAccessible(true);
		f.set(a, inner);
		// A chip of the themes leaves the themes of one group in sight, and no setting tells it.
		java.lang.reflect.Field looks = Reglages.class.getDeclaredField("looks");
		looks.setAccessible(true);
		((ThemePages) looks.get(a)).kind = "";
		a.show(i);
	}

	/** Presses everything of one page, then puts the settings back. */
	void page(int i) throws Exception {
		again();
		shown(i);
		settle(a);
		int count = body().size();
		Assert.assertTrue(Reglages.PAGES[i], i == Reglages.PRIVACY || count > 0);
		for (int n = 0; n < count; n++) {
			View w = body().get(n);
			String where = Reglages.PAGES[i] + " / " + words(w);
			Map<String, ?> before = new HashMap<>(p.getAll());
			Switch s = inside(w);
			if (w instanceof SeekBar) slide((SeekBar) w, where);
			else if (s != null) {
				boolean on = s.isChecked();
				w.performClick();
				Assert.assertNotEquals(where, on, s.isChecked());
				Assert.assertNotEquals(where + " is not kept", before, p.getAll());
			} else {
				w.performClick();
				settle(a);
				while (dialog() != null) choose(where, before);
			}
			works(where);
			// The page asked Android for a file: the user comes back without one.
			ShadowActivity.IntentForResult asked = Shadows.shadowOf(a).getNextStartedActivityForResult();
			if (asked != null) a.onActivityResult(asked.requestCode, Activity.RESULT_CANCELED, null);
			restore(before);
			// A key added or removed changes the lines in sight: without this, the next ones would be skipped.
			if (again() || body().size() != count) {
				shown(i);
				settle(a);
			}
			Assert.assertEquals(where + " leaves other controls behind", count, body().size());
		}
	}

	/** The page keeps the mode chosen on it, whatever the settings became since: another one opens for the next control. */
	private boolean again() throws Exception {
		java.lang.reflect.Field f = Reglages.class.getDeclaredField("mode");
		f.setAccessible(true);
		if (f.get(a) == Mode.now(p, a.getResources().getConfiguration().screenWidthDp >= Store.WIDE)) return false;
		a = page();
		settle(a);
		return true;
	}

	private void restore(Map<String, ?> before) {
		// Only what changed: clearing everything would read the dictionaries again each time.
		Map<String, ?> now = p.getAll();
		SharedPreferences.Editor e = p.edit();
		for (String key : now.keySet()) if (!before.containsKey(key)) e.remove(key);
		for (Map.Entry<String, ?> x : before.entrySet()) {
			Object o = x.getValue();
			if (o.equals(now.get(x.getKey()))) continue;
			if (o instanceof Boolean) e.putBoolean(x.getKey(), (Boolean) o);
			else if (o instanceof Integer) e.putInt(x.getKey(), (Integer) o);
			else if (o instanceof Long) e.putLong(x.getKey(), (Long) o);
			else e.putString(x.getKey(), (String) o);
		}
		e.commit();
		settle(a);
	}

	private void slide(SeekBar b, String where) throws Exception {
		for (int at : new int[] { 0, b.getMax() }) {
			// As a finger does: only what the user moves is kept.
			android.os.Bundle to = new android.os.Bundle();
			to.putFloat(android.view.accessibility.AccessibilityNodeInfo.ACTION_ARGUMENT_PROGRESS_VALUE, at);
			Map<String, ?> before = new HashMap<>(p.getAll());
			int was = b.getProgress();
			b.performAccessibilityAction(android.R.id.accessibilityActionSetProgress, to);
			Assert.assertEquals(where, at, b.getProgress());
			if (was != at) Assert.assertNotEquals(where + " is not kept", before, p.getAll());
			// One further than the slider goes is refused: both say the same range.
			for (Map.Entry<String, ?> x : p.getAll().entrySet())
				// A slider of the theme editor stores a color, which has no end.
				if (
					x.getValue() instanceof Integer &&
					!x.getValue().equals(before.get(x.getKey())) &&
					!Arrays.asList(ThemeEditor.KEYS).contains(x.getKey())
				) Assert.assertFalse(
					where + " goes further in Known: " + x,
					Known.takes(x.getKey(), (Integer) x.getValue() + (at == 0 ? -1 : 1))
				);
			works(where + " at " + at);
		}
	}

	/** The seconds after which Android has nothing left to do for a page nobody touches. */
	private static final int LATER = 2;
	/** A list longer than this is not one row's own. */
	private static final int SHARED = 20;
	private final Set<String> actions = new HashSet<>();

	/** Waits for the names of the applications, which are read away from the screen. */
	static void listed() throws InterruptedException {
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("apps")) t.join();
	}

	/** Every line of a list of choices, each kept; the buttons of any other window. */
	private void choose(String where, Map<String, ?> before) throws Exception {
		AlertDialog d = dialog();
		ListView l = d.getListView();
		if (l == null) {
			Button yes = d.getButton(DialogInterface.BUTTON_POSITIVE);
			(yes != null && yes.getVisibility() == View.VISIBLE
				? yes
				: d.getButton(DialogInterface.BUTTON_NEGATIVE)
			).performClick();
			settle(a);
			if (dialog() == d) d.dismiss();
			return;
		}
		int lines = l.getAdapter().getCount();
		int tried = 0;
		Set<Object> kept = new HashSet<>();
		// The rows of a page share their long lists, of actions or of keys to add: the first row tries every line.
		boolean seen = lines > SHARED && !actions.add(where.split(" / ")[0] + lines);
		for (int i = 0; i < lines; i += seen ? lines / 3 : 1) {
			tried++;
			l.performItemClick(l.getAdapter().getView(i, null, l), i, i);
			listed();
			settle(a);
			if (dialog() != null && dialog() != d) {
				// This line asks another question: what tells it from the others is what it asks.
				kept.add(words(dialog().getWindow().getDecorView()));
				dialog().dismiss();
			} else kept.add(new HashMap<>(p.getAll()));
			works(where + " / line " + i);
		}
		// Two lines that keep the same thing are one too many; the first may be what was there.
		Assert.assertTrue(where + ": " + tried + " lines keep " + kept.size() + " settings", kept.size() >= tried - 1);
		d.dismiss();
	}

	void pages(int from, int to) throws Exception {
		for (int i = from; i < to; i++) page(i);
	}

	void press(int page, String row) throws Exception {
		a.show(page);
		settle(a);
		for (View w : body())
			if (words(w).startsWith(row)) {
				w.performClick();
				settle(a);
				return;
			}
		Assert.fail(Reglages.PAGES[page] + " has no " + row);
	}

	/** The first view of this kind that says this. */
	static <T extends View> T find(View w, Class<T> kind, String says) {
		CharSequence said =
			w instanceof EditText ? ((EditText) w).getHint() : w instanceof TextView ? ((TextView) w).getText() : null;
		if (
			kind.isInstance(w) && (says.contentEquals("" + said) || says.contentEquals("" + w.getContentDescription()))
		) return kind.cast(w);
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			T f = find(((ViewGroup) w).getChildAt(i), kind, says);
			if (f != null) return f;
		}
		return null;
	}
}

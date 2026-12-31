package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.*;
import android.os.SystemClock;
import android.view.*;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.ShadowLooper;

/** The keys alone, without a keyboard behind them, and what they ask for; for the suites that need them so. */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public abstract class KeysBench {

	static final int W = 1170;

	/** What asks for no more than it must: the rest is the usual answer of the keys. */
	static final class Asked implements KeyboardView.Host {

		final List<String> all = new ArrayList<>();

		String last() {
			return all.isEmpty() ? "" : all.get(all.size() - 1);
		}

		public void value(String v) {
			all.add("value " + v);
		}

		public void touched(String v, float x, float y) {
			all.add("touched " + v);
		}

		public void enter() {
			all.add("enter");
		}

		public void back() {
			all.add("back");
		}

		public void move(int by) {
			all.add("move " + by);
		}

		public void tab() {
			all.add("tab");
		}

		public void nextKeyboard() {
			all.add("globe");
		}

		public void hide() {
			all.add("hide");
		}

		public boolean word() {
			all.add("word");
			return true;
		}

		public void emojis() {
			all.add("emojis");
		}

		public void list() {
			all.add("list");
		}

		public void settings() {
			all.add("settings");
		}

		public void tool(int i) {
			all.add("tool " + i);
		}

		public void voice() {
			all.add("voice");
		}

		public void speak() {
			all.add("speak");
		}

		public void clips() {
			all.add("clips");
		}

		public void paste(String text) {
			all.add("paste " + text);
		}

		public void act(String action) {
			all.add("act " + action);
		}

		public void edit(String code) {
			all.add("edit " + code);
		}
	}

	final Context c = RuntimeEnvironment.getApplication();
	final Asked asked = new Asked();
	KeyboardView v;

	SharedPreferences prefs() {
		return Store.prefs(c);
	}

	void open(String layout) {
		v = new KeyboardView(c, asked);
		v.setLayout(Store.layout(c, layout));
		lay();
	}

	@Before
	public void open() {
		prefs()
			.edit()
			.putString("rowFold", "shift,space,enter,back")
			.putBoolean("deadFold", false)
			.putBoolean("momentary", true)
			.commit();
		open(Shared.Defaults.LAYOUT);
	}

	void lay() {
		v.rebuild();
		v.measure(
			View.MeasureSpec.makeMeasureSpec(W, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(3000, View.MeasureSpec.AT_MOST)
		);
		v.layout(0, 0, v.getMeasuredWidth(), v.getMeasuredHeight());
		draw();
	}

	Bitmap draw() {
		Bitmap b = Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888);
		v.draw(new Canvas(b));
		return b;
	}

	Object g(String n) throws Exception {
		java.lang.reflect.Field f = KeyboardView.class.getDeclaredField(n);
		f.setAccessible(true);
		return f.get(v);
	}

	Board.Key key(int kind, String code) throws Exception {
		for (Board.Key q : ((Board) g("board")).keys) if (q.kind == kind && (code == null || code.equals(q.code))) return q;
		throw new AssertionError("no key " + kind + " " + code);
	}

	float[] middle(Board.Key q) throws Exception {
		return new float[] {
			(float) g("side") + (q.x + q.w / 2) * (float) g("unit"),
			(float) g("keysTop") + (q.y + q.h / 2) * (float) g("rowH"),
		};
	}

	void ev(int action, float... p) {
		ev(action, 0, p);
	}

	void ev(int action, int first, float... p) {
		int n = p.length / 2;
		MotionEvent.PointerProperties[] who = new MotionEvent.PointerProperties[n];
		MotionEvent.PointerCoords[] where = new MotionEvent.PointerCoords[n];
		for (int i = 0; i < n; i++) {
			who[i] = new MotionEvent.PointerProperties();
			who[i].id = first + i;
			where[i] = new MotionEvent.PointerCoords();
			where[i].x = p[2 * i];
			where[i].y = p[2 * i + 1];
		}
		long t = SystemClock.uptimeMillis();
		v.dispatchTouchEvent(MotionEvent.obtain(t, t, action, n, who, where, 0, 0, 1, 1, 0, 0, 0, 0));
	}

	void tap(float[] p) {
		ev(MotionEvent.ACTION_DOWN, p);
		ev(MotionEvent.ACTION_UP, p);
	}

	void tap(int kind, String code) throws Exception {
		tap(middle(key(kind, code)));
	}

	static void pass(int ms) {
		ShadowLooper.idleMainLooper(ms, TimeUnit.MILLISECONDS);
	}

	/** Does the action of the part that stands on the middle of this key. */
	void press(String name, int kind) throws Exception {
		float[] p = middle(key(kind, null));
		Object found = null;
		for (Object part : (List<?>) call("parts")) {
			Spoken.Part s = (Spoken.Part) part;
			if (s.place.contains((int) p[0], (int) p[1])) found = s;
		}
		Assert.assertNotNull(name, found);
		if (name != null) Assert.assertEquals(name, ((Spoken.Part) found).name);
		((Spoken.Part) found).press.run();
	}

	Object call(String name) throws Exception {
		java.lang.reflect.Method m = KeyboardView.class.getDeclaredMethod(name);
		m.setAccessible(true);
		return m.invoke(v);
	}

	List<String> names() throws Exception {
		List<String> l = new ArrayList<>();
		for (Object p : (List<?>) call("parts")) l.add(((Spoken.Part) p).name);
		return l;
	}

	/** What a suggestion answers to a tap and to a long press. */
	Tip tip(String label) {
		return new Tip("", label, null) {
			{
				held = () -> asked.all.add("held " + label);
			}

			@Override
			public void run() {
				asked.all.add("tip " + label);
			}
		};
	}

	void tips(String... labels) {
		List<Tip> l = new ArrayList<>();
		for (String s : labels) l.add(tip(s));
		v.tips = l;
		v.invalidate();
		draw();
	}

	@SuppressWarnings("unchecked")
	float[] box(int i) throws Exception {
		RectF r = ((List<RectF>) g("tipBoxes")).get(i);
		return new float[] { r.centerX(), r.centerY() };
	}

	float dp() {
		return c.getResources().getDisplayMetrics().density;
	}

	String code(String letter) throws Exception {
		Layout l = (Layout) g("layout");
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == Board.CHAR && letter.equals(l.at(q.code, 0))) return q.code;
		throw new AssertionError("no " + letter);
	}
}

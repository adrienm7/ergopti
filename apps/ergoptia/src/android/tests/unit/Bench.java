package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import java.util.ArrayList;
import java.util.List;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** A keyboard in a field of ours, without a phone, and the hands that type on it. */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34)
public abstract class Bench {

	static class Fake extends BaseInputConnection {

		final Editable e = Editable.Factory.getInstance().newEditable("");

		Fake(View v) {
			super(v, true);
			Selection.setSelection(e, 0);
		}

		public Editable getEditable() {
			return e;
		}

		public android.view.inputmethod.ExtractedText getExtractedText(
			android.view.inputmethod.ExtractedTextRequest q,
			int f
		) {
			if (mute) return null;
			android.view.inputmethod.ExtractedText t = new android.view.inputmethod.ExtractedText();
			t.text = e.toString();
			t.partialStartOffset = t.partialEndOffset = -1;
			t.selectionStart = Selection.getSelectionStart(e);
			t.selectionEnd = Selection.getSelectionEnd(e);
			return t;
		}

		/** A field that tells nothing of its text. */
		boolean mute;

		public boolean commitContent(android.view.inputmethod.InputContentInfo x, int f, Bundle o) {
			sent = x.getContentUri();
			return true;
		}

		public boolean sendKeyEvent(KeyEvent k) {
			if (k.getAction() == 0) {
				int p = Selection.getSelectionEnd(e);
				if (k.getKeyCode() == 67 && p > 0) e.delete(Character.isLowSurrogate(e.charAt(p - 1)) ? p - 2 : p - 1, p);
				if (k.getKeyCode() == 112 && p < e.length()) e.delete(p, p + Character.charCount(Character.codePointAt(e, p)));
				if (k.getKeyCode() == 21 && p > 0) Selection.setSelection(
					e,
					p - Character.charCount(Character.codePointBefore(e, p))
				);
				if (k.getKeyCode() == 22 && p < e.length()) Selection.setSelection(
					e,
					p + Character.charCount(Character.codePointAt(e, p))
				);
			}
			return true;
		}

		public int getCursorCapsMode(int m) {
			return TextUtils.getCapsMode(e, Selection.getSelectionEnd(e), m);
		}
	}

	static android.net.Uri sent;

	static class K extends Clavier {

		Fake f;
		EditorInfo i = new EditorInfo();

		{
			i.inputType =
				InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES | InputType.TYPE_TEXT_FLAG_MULTI_LINE;
			i.imeOptions = EditorInfo.IME_ACTION_NONE;
		}

		InputConnection field() {
			return f;
		}

		/** The bars of the screen; null for one without any. */
		android.view.WindowInsets bars;

		android.view.WindowInsets screen() {
			return bars == null ? super.screen() : bars;
		}

		public EditorInfo getCurrentInputEditorInfo() {
			return i;
		}

		/** Whether the keys are on the screen. */
		boolean shown = true;

		public boolean isInputViewShown() {
			return shown;
		}

		/** The clock of the calendar goes with that of the tests. */
		long now() {
			return BORN + SystemClock.uptimeMillis();
		}

		private static final long BORN = System.currentTimeMillis() - SystemClock.uptimeMillis();

		public void sendDownUpKeyEvents(int c) {
			// As Android does when the field is gone.
			if (getCurrentInputConnection() == null) return;
			getCurrentInputConnection().sendKeyEvent(new KeyEvent(0, c));
			getCurrentInputConnection().sendKeyEvent(new KeyEvent(1, c));
		}
	}

	K k;
	KeyboardView v;
	FrameLayout fr;
	int W;

	/** A phone in French: its languages are those the keyboard starts with. */
	@org.junit.Before
	public void french() {
		org.robolectric.RuntimeEnvironment.setQualifiers("+fr");
		words(org.robolectric.RuntimeEnvironment.getApplication(), "fr", "en");
	}

	/** The words of these languages as if they had been downloaded. */
	static void words(Context c, String... codes) {
		for (String code : codes)
			try {
				java.nio.file.Files.copy(
					published(code).toPath(),
					new java.io.File(c.getFilesDir(), "words-" + code + "-test.gz").toPath(),
					java.nio.file.StandardCopyOption.REPLACE_EXISTING
				);
			} catch (java.io.IOException e) {
				throw new java.io.UncheckedIOException(e);
			}
	}

	/** The pictures as if they had been downloaded. */
	static void pictures(Context c) throws java.io.IOException {
		java.nio.file.Files.copy(
			drawings().toPath(),
			new java.io.File(c.getFilesDir(), "pictures-test.zip").toPath(),
			java.nio.file.StandardCopyOption.REPLACE_EXISTING
		);
	}

	/** The file a release publishes for the pictures. */
	static java.io.File drawings() {
		return new java.io.File(System.getProperty("ergopti.pictures")).listFiles()[0];
	}

	/** A release to download French from, for a test that chooses it again. */
	static void release() throws Exception {
		final byte[] all = java.nio.file.Files.readAllBytes(published("fr").toPath());
		StringBuilder hex = new StringBuilder();
		for (byte b : java.security.MessageDigest.getInstance("SHA-256").digest(all)) hex.append(String.format("%02x", b));
		Languages.list = "https://example.org/\nfr\tfr.gz\t" + all.length + "\t" + hex;
		Web.net = (address, most) -> all;
	}

	private final Web.Net usual = Web.net;

	/** A test may end while words are on their way: the next one would believe they still are, and never ask for them. */
	@org.junit.After
	public void noRelease() throws Exception {
		quieted();
		brought();
		for (Downloads d : new Downloads[] { Languages.FILES, EmojiStyle.FILES, Drawings.FILES }) {
			d.running.clear();
			d.waiting.clear();
			d.tries = 0;
		}
		Web.net = usual;
		Languages.list = EmojiStyle.list = Drawings.list = null;
		Drawings.unseen();
		Drawings.within = null;
	}

	/** What the keyboard reads aside, by the names of its threads. */
	private static final java.util.List<String> READERS = java.util.Arrays.asList(
		"words",
		"emojis",
		"names",
		"drawn words",
		"hotstrings",
		"sounds"
	);

	static java.util.List<Thread> readers() {
		java.util.List<Thread> l = new java.util.ArrayList<Thread>();
		for (Thread t : Thread.getAllStackTraces().keySet()) if (READERS.contains(t.getName())) l.add(t);
		return l;
	}

	/**
	 * Waits for the threads of this keyboard. One that outlived its test asked for the settings between two tests, and the
	 * next one, whose settings are watched, received an object made without the watch: KnownTest failed now and then.
	 */
	static void quieted() throws InterruptedException {
		for (Thread t : readers()) {
			t.join(60000);
			Assert.assertFalse(t.getName() + " never ends", t.isAlive());
		}
	}

	/**
	 * Waits for the emojis that a word had read, and for the bar that answers again with them. The thread that reads them
	 * keeps them first and asks for the bar next: who sees them alone may look at a bar made without them.
	 */
	void pictured() throws Exception {
		for (int i = 0; i < 200 && f(k, "emojis") == null; i++) Thread.sleep(20);
		for (Thread t : readers()) if (t.getName().equals("emojis")) t.join();
		ShadowLooper.idleMainLooper();
	}

	/** Waits for the thread that brings the words to have nothing left. */
	private static void brought() throws Exception {
		Downloads.ONE.submit(() -> {}).get(1, java.util.concurrent.TimeUnit.MINUTES);
	}

	/** The file a release publishes for a language. */
	static java.io.File published(String code) {
		for (java.io.File f : new java.io.File(System.getProperty("ergopti.words")).listFiles())
			if (f.getName().endsWith("-words-" + code + ".gz")) return f;
		throw new IllegalStateException("no words for " + code);
	}

	void start(int w) {
		W = w;
		k = Robolectric.buildService(K.class).create().get();
		k.f = new Fake(new View(k));
		fr = (FrameLayout) k.onCreateInputView();
		lay();
		k.onStartInput(k.i, false);
		v = (KeyboardView) fr.getChildAt(1);
		k.onStartInputView(k.i, false);
		lay();
	}

	/** Waits for what is written off the thread that draws: the copies and the learned words. */
	static void written() throws Exception {
		String[] waits = { "written", "settle" };
		Class<?>[] of = { Clips.class, Learned.class };
		for (int i = 0; i < of.length; i++) {
			java.lang.reflect.Method m = of[i].getDeclaredMethod(waits[i]);
			m.setAccessible(true);
			m.invoke(null);
		}
	}

	void lay() {
		fr.measure(
			View.MeasureSpec.makeMeasureSpec(W, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(3000, View.MeasureSpec.AT_MOST)
		);
		fr.layout(0, 0, fr.getMeasuredWidth(), fr.getMeasuredHeight());
	}

	void shot(View x, String n) throws Exception {
		Bitmap b = Bitmap.createBitmap(x.getWidth(), x.getHeight(), Bitmap.Config.ARGB_8888);
		x.draw(new Canvas(b));
		try (FileOutputStream o = new FileOutputStream("out/shots/" + n + ".png")) {
			b.compress(Bitmap.CompressFormat.PNG, 100, o);
		}
	}

	Object g(String n) throws Exception {
		java.lang.reflect.Field f = KeyboardView.class.getDeclaredField(n);
		f.setAccessible(true);
		return f.get(v);
	}

	void ev(int a, float x, float y) {
		long t = SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, a, x, y, 0);
		v.dispatchTouchEvent(e);
		e.recycle();
	}

	float[] at(int kind, String code) throws Exception {
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == kind && (code == null || code.equals(q.code))) return new float[] {
				(float) g("side") + (q.x + q.w / 2) * (float) g("unit"),
				(float) g("keysTop") + (q.y + q.h / 2) * (float) g("rowH"),
			};
		throw new RuntimeException(kind + code);
	}

	void tap(int kind, String code) throws Exception {
		float[] p = at(kind, code);
		ev(0, p[0], p[1]);
		ev(1, p[0], p[1]);
		lay();
	}

	void chars(String s) throws Exception {
		Layout l = (Layout) g("layout");
		for (int i = 0; i < s.length(); i++) {
			String c = s.substring(i, i + 1);
			if (c.equals(" ")) {
				tap(5, null);
				continue;
			}
			if (c.equals("★")) {
				tap(8, null);
				continue;
			}
			boolean ok = false;
			for (int lv : new int[] { 0, 1, 2 })
				for (Board.Key q : ((Board) g("board")).keys)
					if (!ok && q.kind == 0 && c.equals(l.at(q.code, lv))) {
						int sh = v.shift;
						if (lv == 1 && sh == 0) tap(2, null);
						if (lv == 2) tap(3, null);
						if (lv != 1 && sh == 1) v.shift = 0;
						tap(0, q.code);
						ok = true;
					}
			if (!ok) throw new RuntimeException("no " + c);
		}
	}

	void eq(String w) {
		Assert.assertEquals(w, k.f.e.toString());
	}

	Reglages page() {
		org.robolectric.android.controller.ActivityController<Reglages> c = Robolectric.buildActivity(
			Reglages.class
		).setup();
		return c.get();
	}

	float x(String c) throws Exception {
		return at(0, c)[0];
	}

	boolean has(String c) throws Exception {
		for (Board.Key q : ((Board) g("board")).keys) if (c.equals(q.code)) return true;
		return false;
	}

	static void idle() throws Exception {
		for (int i = 0; i < 40; i++) {
			Thread.sleep(20);
			ShadowLooper.idleMainLooper();
		}
	}

	/**
	 * Waits for the words that come: for the thread that brings them to have nothing left, for the main thread to hear of
	 * it, which may ask for more, then for the readings that follow. Only for a file nothing holds back.
	 */
	static void came() throws Exception {
		// The keyboard asks for its files once its keys are drawn, or after a moment without any.
		ShadowLooper.idleMainLooper(Clavier.TIDY_MS, java.util.concurrent.TimeUnit.MILLISECONDS);
		do {
			brought();
			ShadowLooper.idleMainLooper();
		} while (
			!Languages.FILES.running.isEmpty() || !EmojiStyle.FILES.running.isEmpty() || !Drawings.FILES.running.isEmpty()
		);
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("words")) t.join();
		ShadowLooper.idleMainLooper();
	}

	Object f(Object o, String n) throws Exception {
		java.lang.reflect.Field f = Clavier.class.getDeclaredField(n);
		f.setAccessible(true);
		return f.get(o);
	}

	String bar() {
		StringBuilder b = new StringBuilder();
		for (Tip t : v.tips) b.append(t.hint).append(":").append(t.label).append(";");
		return b.toString();
	}

	void field(int type) throws Exception {
		k.f.e.clear();
		k.i.inputType = type;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		lay();
	}

	void lock(boolean yes) {
		Shadows.shadowOf((android.app.KeyguardManager) k.getSystemService(Context.KEYGUARD_SERVICE)).setKeyguardLocked(yes);
	}

	void tip(String typed, String hint, String label) throws Exception {
		k.f.e.clear();
		k.f.e.append(typed);
		Selection.setSelection(k.f.e, typed.length());
		k.onUpdateSelection(0, 0, typed.length(), typed.length(), -1, -1);
		Assert.assertTrue(typed + " " + bar(), bar().startsWith(hint + ":" + label + ";"));
		v.tips.get(0).run();
		eq(label + " ");
	}

	void many(int a, int n, float dx) throws Exception {
		String[] c = { "KeyF", "KeyG", "KeyH" };
		MotionEvent.PointerProperties[] pp = new MotionEvent.PointerProperties[n];
		MotionEvent.PointerCoords[] pc = new MotionEvent.PointerCoords[n];
		for (int i = 0; i < n; i++) {
			pp[i] = new MotionEvent.PointerProperties();
			pp[i].id = i;
			pc[i] = new MotionEvent.PointerCoords();
			float[] p = at(0, c[i]);
			pc[i].x = p[0] + dx;
			pc[i].y = p[1];
		}
		long t = SystemClock.uptimeMillis();
		v.dispatchTouchEvent(MotionEvent.obtain(t, t, a, n, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0));
	}

	void press(int n) throws Exception {
		many(0, 1, 0);
		for (int i = 1; i < n; i++) many(5 | (i << 8), i + 1, 0);
	}

	void colors(String n) throws Exception {
		Context c = RuntimeEnvironment.getApplication();
		SharedPreferences p = Store.prefs(c);
		Palette q = Palette.of(c);
		Assert.assertEquals(q.page, c.getColor(R.color.page));
		Assert.assertEquals(q.strong, c.getColor(R.color.accent));
		for (String t : Palette.THEMES)
			for (int[] s : Palette.SETS) {
				p.edit().putString("theme", t).putInt("cBack", s[0]).putInt("cKey", s[1]).putInt("cHot", s[2]).commit();
				q = Palette.of(c);
				String w = n + t + Integer.toHexString(s[2]);
				int[][] text = {
					{ q.enterInk, q.enter },
					{ q.contrastOnBack(), q.back },
					{ q.text, q.page },
					{ q.text, q.card },
					{ q.help, q.card },
					{ q.help, q.page },
					{ q.strong, q.card },
					{ q.strong, q.tint },
				};
				for (int[] x : text)
					Assert.assertTrue(
						w + Integer.toHexString(x[0]) + " on " + Integer.toHexString(x[1]) + " " + Palette.contrast(x[0], x[1]),
						Palette.contrast(x[0], x[1]) >= Palette.TEXT - .05
					);
				int[][] sign = {
					{ q.dim, q.key },
					{ q.mark, q.key },
					{ q.accentInk, q.accent },
					{ q.strongInk, q.strong },
					{ q.ink, q.key },
					{ Palette.WHITE, q.deep },
					{ q.paleInk, q.pale },
				};
				for (int[] x : sign)
					Assert.assertTrue(
						w + " sign " + Integer.toHexString(x[0]) + " on " + Integer.toHexString(x[1]),
						Palette.contrast(x[0], x[1]) >= Palette.SIGN - .05
					);
			}
	}

	/** One width on each side of Space, and Space wider and in the middle of the keyboard. */
	void even(String shape) throws Exception {
		Board b = (Board) g("board");
		float y = 0,
			from = 1e9f,
			to = 0;
		int spaces = 0;
		for (Board.Key q : b.keys) if (q.kind == Board.SPACE) y = Math.max(y, q.y);
		for (Board.Key q : b.keys)
			if (q.y > y - .01f && q.kind == Board.SPACE) {
				from = Math.min(from, q.x);
				to = Math.max(to, q.x + q.w);
				spaces++;
			}
		Assert.assertEquals(shape, b.width / 2, (from + to) / 2, .4f);
		float[] one = { 0, 0 };
		for (Board.Key q : b.keys) {
			// What stands between the two hands is the user's own.
			if (q.y < y - .01f || q.kind == Board.SPACE || (q.x > from && q.x < to)) continue;
			int side = q.x < from ? 0 : 1;
			if (one[side] == 0) one[side] = q.w;
			Assert.assertEquals(shape, one[side], q.w, .01f);
		}
		if (spaces == 1) Assert.assertTrue(shape, to - from > Math.min(one[0], one[1]) * 1.4f);
	}

	void write(String t) {
		for (int i = 0; i < t.length(); i++) k.value(t.substring(i, i + 1));
	}

	void press(int action, android.graphics.RectF r) {
		android.view.MotionEvent e = android.view.MotionEvent.obtain(0, 0, action, r.centerX(), r.centerY(), 0);
		v.onTouchEvent(e);
		e.recycle();
	}

	/** Every text of a page reads on what stands behind it. */
	void reads(View w, int behind, String where) {
		android.graphics.drawable.Drawable d = w.getBackground();
		if (d instanceof android.graphics.drawable.ColorDrawable) behind = (
			(android.graphics.drawable.ColorDrawable) d
		).getColor();
		if (d instanceof android.graphics.drawable.GradientDrawable) behind = (
			(android.graphics.drawable.GradientDrawable) d
		)
			.getColor()
			.getDefaultColor();
		if (w instanceof TextView && ((TextView) w).getText().length() > 0) {
			int ink = ((TextView) w).getCurrentTextColor();
			Assert.assertTrue(
				where + " " + ((TextView) w).getText() + " " + Palette.contrast(ink, behind),
				Palette.contrast(ink, behind) >= Palette.SIGN
			);
		}
		if (w instanceof EmojiRows.Cell) Assert.assertTrue(
			where + " " + ((EmojiRows.Cell) w).written(),
			Palette.contrast(((EmojiRows.Cell) w).color(), behind) >= Palette.SIGN
		);
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) reads(
			((ViewGroup) w).getChildAt(i),
			behind,
			where
		);
	}

	void ready() throws Exception {
		Predictor p = (Predictor) f(k, "words");
		for (int i = 0; i < 400 && !p.ready(); i++) Thread.sleep(50);
		Assert.assertTrue(p.ready());
		ShadowLooper.idleMainLooper();
	}

	String after(String typed) {
		k.f.e.clear();
		write(typed);
		return k.f.e.toString();
	}

	Board.Key at(String code) throws Exception {
		for (Board.Key q : ((Board) g("board")).keys) if (code.equals(q.code)) return q;
		return null;
	}

	void set(String... pairs) {
		android.content.SharedPreferences.Editor e = Store.prefs(k).edit();
		for (int i = 0; i < pairs.length; i += 2) e.putString(pairs[i], pairs[i + 1]);
		e.commit();
		ShadowLooper.idleMainLooper();
		lay();
	}

	/** Whatever columns are added, each digit stays right over its letter. */
	void columns(String key, String name) throws Exception {
		for (String last : new String[] { "hide", "show" })
			for (String beyond : Mode.BEYONDS)
				for (String edge : Mode.EDGES) {
					set("last" + key, last, "beyond" + key, beyond, "edge" + key, edge);
					String what = last + "/" + beyond + "/" + edge;
					Assert.assertEquals(what, at("KeyQ").x, at("1").x, .001f);
					Assert.assertEquals(what, at("KeyP").x, at("0").x, .001f);
					Assert.assertEquals(what, at("BracketLeft").x, at("Minus").x, .001f);
					Board b = (Board) g("board");
					for (Board.Key p : b.keys) {
						Assert.assertTrue(what, p.x >= 0 && p.x + p.w <= b.width + .001f);
						for (Board.Key q : b.keys)
							Assert.assertFalse(
								what + " " + p.code + "/" + q.code + " " + p.kind + "/" + q.kind,
								p != q && p.y == q.y && p.x < q.x + q.w - .001f && q.x < p.x + p.w - .001f
							);
					}
				}
		set("last" + key, "show", "beyond" + key, Board.AS_KEYBOARD, "edge" + key, Board.AS_KEYBOARD);
		shot(fr, name);
	}

	/** The page of emojis, laid out. */
	Emojis picker() {
		k.emojis();
		settle();
		return (Emojis) fr.getChildAt(2);
	}

	void settle() {
		for (int i = 0; i < 2; i++) {
			lay();
			ShadowLooper.idleMainLooper();
		}
		lay();
	}

	/** Every emoji in sight, from left to right and down. */
	List<EmojiRows.Cell> cells(View w) {
		List<EmojiRows.Cell> l = new ArrayList<>();
		if (w instanceof EmojiRows.Cell && w.getVisibility() == View.VISIBLE) l.add((EmojiRows.Cell) w);
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) l.addAll(
			cells(((ViewGroup) w).getChildAt(i))
		);
		return l;
	}

	View named(View w, String description) {
		if (w.getVisibility() == View.VISIBLE && description.contentEquals("" + w.getContentDescription())) return w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			View f = named(((ViewGroup) w).getChildAt(i), description);
			if (f != null) return f;
		}
		return null;
	}

	/** The whole list of Unicode, whatever the font of the machine. */
	Emoji.Catalog everything() throws Exception {
		Emoji.Catalog l = new Emoji.Catalog(
			Store.asset(k, "emoji-list.txt"),
			new Emoji.Font() {
				public boolean draws(String e) {
					return true;
				}
			}
		);
		l.words(Store.bytes(k, "emoji-names.bin"));
		return l;
	}

	String first(Emoji.Catalog l, String typed) {
		List<Emoji> f = l.find(typed, new EmojiUses(Store.prefs(k)));
		return f.isEmpty() ? null : f.get(0).text;
	}

	/** The letters as the keys give them. */
	void type(String s) {
		for (String c : s.split("")) k.value(c);
	}

	/** How many texts the filters keep, in sight or not. */
	int kept(ClipPage p) throws Exception {
		java.lang.reflect.Field x = ClipPage.class.getDeclaredField("filter");
		x.setAccessible(true);
		return ((ClipFilter) x.get(p)).of(((Clips) f(k, "clips")).all).size();
	}

	/** The text in sight that says this. */
	TextView says(View w, String text) {
		if (w.getVisibility() != View.VISIBLE) return null;
		if (w instanceof TextView && text.contentEquals(((TextView) w).getText())) return (TextView) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			TextView f = says(((ViewGroup) w).getChildAt(i), text);
			if (f != null) return f;
		}
		return null;
	}

	void press(View w, String text) {
		TextView t = says(w, text);
		Assert.assertNotNull(text, t);
		t.performClick();
		settle();
	}

	/** The copied texts in sight, in order. */
	List<ClipCell> clipCells(View w) {
		List<ClipCell> l = new ArrayList<>();
		if (w instanceof ClipCell && w.getVisibility() == View.VISIBLE) l.add((ClipCell) w);
		else if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) l.addAll(
			clipCells(((ViewGroup) w).getChildAt(i))
		);
		return l;
	}

	ClipPage clipPage() {
		k.clips();
		settle();
		return (ClipPage) fr.getChildAt(2);
	}

	/** Something copied `days` days ago at this hour, in this application. */
	void copied(Clips c, String text, int days, int hour, String app, String label) {
		k.i.packageName = app;
		k.onStartInput(k.i, false);
		c.add(text);
		Clips.Clip x = c.all.get(0);
		Assert.assertEquals(app, x.app);
		x.label = label;
		x.at = ClipFilter.midnight(System.currentTimeMillis(), -days) + hour * 3600000L + 25 * 60000;
	}

	void swipe(View w, float by) {
		long t = SystemClock.uptimeMillis();
		float x = w.getWidth() / 2f,
			y = w.getHeight() / 2f;
		int[] kinds = { 0, 2, 2, 1 };
		for (int i = 0; i < 4; i++) {
			MotionEvent e = MotionEvent.obtain(t, t + i * 20, kinds[i], x + (w.getWidth() * by * Math.min(i, 2)) / 2, y, 0);
			w.dispatchTouchEvent(e);
			e.recycle();
		}
		settle();
	}

	// ----- The text selected in the application -----

	void select(int from, int to) {
		k.f.setSelection(from, to);
		k.onUpdateSelection(0, 0, from, to, -1, -1);
	}

	Tip tip(String label) {
		for (Tip t : v.tips) if (t.label.equals(label)) return t;
		throw new AssertionError(label + " not in " + bar());
	}
}

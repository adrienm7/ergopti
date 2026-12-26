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

@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34)
public class KeyboardTest {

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
				if (k.getKeyCode() == 112 && p < e.length()) e.delete(p, p + 1);
				if (k.getKeyCode() == 21) Selection.setSelection(e, Math.max(0, p - 1));
				if (k.getKeyCode() == 22) Selection.setSelection(e, Math.min(e.length(), p + 1));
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

		public EditorInfo getCurrentInputEditorInfo() {
			return i;
		}

		public boolean isInputViewShown() {
			return true;
		}

		public void sendDownUpKeyEvents(int c) {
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
				(float) g("bar") + (q.y + q.h / 2) * (float) g("rowH"),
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

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void open() throws Exception {
		start(1838);
		shot(fr, "hands");
		Store.prefs(k).edit().putString("shapeOpen", "iso").putString("lastOpen", "show").commit();
		ShadowLooper.idleMainLooper();
		lay();
		chars("bjr");
		shot(fr, "open_night");
		chars("★");
		eq("bonjour");
		chars(" il etait mel ");
		eq("bonjour il était Je te rappelle dans cinq minutes. ");
		tap(6, null);
		eq("bonjour il était mel ");
		tap(6, null);
		eq("bonjour il était mel");
		tap(0, "Backslash");
		chars("a");
		eq("bonjour il était melâ");
		tap(14, null);
		eq("bonjour il était ");
		tap(14, null);
		eq("bonjour il ");
		chars("zz★");
		eq("bonjour il zzz");
		k.tool(8);
		lay();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "emoji");
		k.emoji("😀");
		k.close();
		tap(6, null);
		tap(3, null);
		chars("s");
		tap(3, null);
		tap(3, null);
		tap(0, "KeyJ");
		tap(0, "KeyK");
		tap(3, null);
		Assert.assertEquals(0, v.alt);
		eq("bonjour il zzz(()");
		float[] p = at(0, "KeyD");
		ev(0, p[0], p[1]);
		ShadowLooper.idleMainLooper(400, java.util.concurrent.TimeUnit.MILLISECONDS);
		shot(fr, "long");
		ev(1, p[0], p[1]);
		Store.prefs(k).edit().putBoolean("digitsOpen", false).commit();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "open_nodigits");
		tap(4, null);
		tap(1, "7");
		shot(fr, "open_sym");
		Assert.assertTrue(k.f.e.toString().contains("7"));
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void momentary() throws Exception {
		start(1838);
		v.shift = 0;
		Store.prefs(k).edit().putBoolean("momentary", true).putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		lay();
		float[] a = at(3, null),
			n = at(0, "KeyJ");
		long t = SystemClock.uptimeMillis();
		MotionEvent.PointerProperties[] pp = { new MotionEvent.PointerProperties(), new MotionEvent.PointerProperties() };
		pp[0].id = 0;
		pp[1].id = 1;
		MotionEvent.PointerCoords[] pc = { new MotionEvent.PointerCoords(), new MotionEvent.PointerCoords() };
		pc[0].x = a[0];
		pc[0].y = a[1];
		pc[1].x = n[0];
		pc[1].y = n[1];
		ev(0, a[0], a[1]);
		Assert.assertEquals(1, v.alt);
		for (int i = 0; i < 2; i++) {
			v.dispatchTouchEvent(MotionEvent.obtain(t, t, 5 | (1 << 8), 2, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0));
			v.dispatchTouchEvent(MotionEvent.obtain(t, t, 6 | (1 << 8), 2, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0));
		}
		eq("((");
		Assert.assertEquals(1, v.alt);
		ev(1, a[0], a[1]);
		Assert.assertEquals(0, v.alt);
		tap(0, "KeyJ");
		eq("((s");
		tap(2, null);
		tap(0, "KeyJ");
		tap(0, "KeyJ");
		eq("((sSs");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void phys() throws Exception {
		start(1838);
		k.onKeyDown(KeyEvent.KEYCODE_Q, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_Q, 0, 0, 1, 16));
		k.onKeyDown(KeyEvent.KEYCODE_E, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_E, 0, KeyEvent.META_SHIFT_ON, 1, 18));
		eq("èO");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void folded() throws Exception {
		start(1170);
		shot(fr, "folded");
		Store.choose(k, "azerty");
		ShadowLooper.idleMainLooper();
		lay();
		chars("coeur ");
		eq("cœur ");
		shot(fr, "folded_azerty");
		k.list();
		lay();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "list");
		k.list();
		Bitmap b = Bitmap.createBitmap(800, 500, Bitmap.Config.ARGB_8888);
		Canvas c = new Canvas(b);
		Paint q = new Paint();
		q.setShader(new LinearGradient(0, 0, 800, 500, 0xffff8a00, 0xff4b2bd6, Shader.TileMode.CLAMP));
		c.drawPaint(q);
		try (FileOutputStream o = new FileOutputStream(Fond.file(k))) {
			b.compress(Bitmap.CompressFormat.PNG, 100, o);
		}
		Store.prefs(k)
			.edit()
			.putString("theme", "custom")
			.putString("back", "image")
			.putLong("backAt", 5)
			.putInt("solid", 45)
			.putInt("round", 20)
			.putInt("space", 8)
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "folded_image");
	}

	Reglages page() {
		org.robolectric.android.controller.ActivityController<Reglages> c = Robolectric.buildActivity(
			Reglages.class
		).setup();
		return c.get();
	}

	void tabs(String n) throws Exception {
		Reglages a = page();
		ViewGroup all = (ViewGroup) ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0);
		for (int i = -1; i < Reglages.PAGES.length; i++) {
			if (i < 0 && n.contains("open")) continue;
			a.show(i);
			ShadowLooper.idleMainLooper();
			all.measure(
				View.MeasureSpec.makeMeasureSpec(all.getWidth(), View.MeasureSpec.EXACTLY),
				View.MeasureSpec.makeMeasureSpec(all.getHeight(), View.MeasureSpec.EXACTLY)
			);
			all.layout(0, 0, all.getWidth(), all.getHeight());
			shot(all, n + (i + 1));
		}
		a.show(3);
		a.onBackPressed();
		Assert.assertEquals(n.contains("open"), a.isFinishing());
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void app() throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putString("theme", "custom").commit();
		tabs("app");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void appOpen() throws Exception {
		tabs("appopen");
	}

	float x(String c) throws Exception {
		return at(0, c)[0];
	}

	boolean has(String c) throws Exception {
		for (Board.Key q : ((Board) g("board")).keys) if (c.equals(q.code)) return true;
		return false;
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void columns() throws Exception {
		start(1170);
		for (String l : Board.LAST)
			for (String m : Board.MIDDLE) {
				Store.prefs(k).edit().putString("lastFold", l).putString("middleFold", m).commit();
				ShadowLooper.idleMainLooper();
				lay();
				shot(fr, "col_" + l + "_" + m);
				Assert.assertEquals(l + m, !l.equals("hide"), has("BracketRight"));
				Assert.assertEquals(l + m, !m.equals("hide"), has("KeyB"));
				if ((l.equals("show") || l.equals("hide")) && !m.equals("inline")) {
					Assert.assertEquals(l + m, x("KeyJ"), x("KeyM"), 2);
					Assert.assertEquals(l + m, x("KeyK"), x("Comma"), 2);
					Assert.assertEquals(l + m, x("KeyF"), x("KeyC"), 2);
				}
				if (m.equals("right") && l.equals("show")) Assert.assertTrue(x("KeyB") > x("Slash"));
			}
		String[] order = {
			"third B A",
			"third-swapped A B",
			"left B A",
			"left-swapped A B",
			"sides B A",
			"sides-swapped A B",
		};
		for (String o : order) {
			String[] w = o.split(" ");
			Store.prefs(k).edit().putString("lastFold", w[0]).putString("middleFold", "right").commit();
			ShadowLooper.idleMainLooper();
			lay();
			float low = x("Backslash"),
				up = x("BracketRight"),
				from = x("IntlBackslash"),
				to = x("KeyB");
			boolean swapped = w[1].equals("A");
			Assert.assertEquals(o, swapped, up < low);
			Assert.assertEquals(o, w[0].startsWith("third"), Math.min(low, up) > to);
			Assert.assertEquals(o, w[0].startsWith("left"), Math.max(low, up) < from);
		}
		String[] names = Board.lastNames((Layout) g("layout"));
		Assert.assertEquals("3e rangée : « ^ » à gauche, « ¨ » à droite", names[6]);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void looks() throws Exception {
		start(1170);
		for (String s : KeyboardView.LOOKS) {
			Store.prefs(k).edit().putString("look", s).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "look_" + s);
		}
		Bottom.Cell c = new Bottom.Cell(Bottom.TEXT, 1.3f);
		c.text = "a, b: c|d = €";
		c.label = "moi";
		java.util.List<Bottom.Cell> r = Bottom.parse(Bottom.COMPACT);
		r.add(1, c);
		String w = Bottom.write(r);
		Assert.assertEquals(c.text, Bottom.parse(w).get(1).text);
		r.add(2, new Bottom.Cell("voice", 1));
		r.add(new Bottom.Cell("settings", 1));
		int tall = fr.getHeight();
		Store.prefs(k)
			.edit()
			.putString("look", "relief")
			.putString("rowFold", Bottom.write(r))
			.putBoolean("bar", false)
			.putBoolean("bumps", true)
			.putBoolean("capitals", true)
			.putInt("lines", 14)
			.putString("font", "serif")
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		Assert.assertTrue(fr.getHeight() < tall);
		shot(fr, "look_own");
		tap(Board.TEXT, c.text);
		eq(c.text);
		at(Board.VOICE, null);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void habits() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		chars("la  le");
		eq("la. le");
		Store.prefs(k).edit().putBoolean("point", false).putBoolean("undo", false).commit();
		ShadowLooper.idleMainLooper();
		k.f.e.clear();
		chars("la  bjr★");
		eq("la  bonjour");
		tap(6, null);
		eq("la  bonjou");
		Store.prefs(k).edit().putInt("tips", 0).commit();
		ShadowLooper.idleMainLooper();
		chars(" bjr");
		Assert.assertEquals("", bar());
	}

	@Test
	public void backup() throws Exception {
		Context c = RuntimeEnvironment.getApplication();
		SharedPreferences p = Store.prefs(c);
		p.edit()
			.putInt("round", 20)
			.putBoolean("bar", false)
			.putString("mine", "a = b\n")
			.putString("back", "image")
			.commit();
		String s = Backup.write(c);
		Assert.assertFalse(s.contains("\"back\""));
		p.edit().putInt("round", 3).putInt("space", 9).commit();
		Backup.read(c, s);
		Assert.assertEquals(20, p.getInt("round", 0));
		Assert.assertFalse(p.getBoolean("bar", true));
		Assert.assertFalse(p.contains("space"));
		Assert.assertEquals("image", p.getString("back", ""));
		p.edit().putInt("round", 4).commit();
		try {
			Backup.read(c, s.replace("\"texts\": {", "\"texts\": {\"layout\":\"nope\","));
			Assert.fail();
		} catch (org.json.JSONException e) {}
		Assert.assertEquals(4, p.getInt("round", 0));
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void shapes() throws Exception {
		start(1838);
		for (String s : Store.SHAPES) {
			Store.prefs(k).edit().putString("shapeOpen", s).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "shape_" + s);
		}
		Store.prefs(k)
			.edit()
			.putString("shapeOpen", "corne")
			.putInt("widthOpen", 70)
			.putInt("handOpen", 2)
			.putString("own_ergopti", "{\"KeyJ\":[\"k!\",null,null,null]}")
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "shape_hand");
		v.shift = 0;
		tap(0, "KeyJ");
		eq("k!");
	}

	static void idle() throws Exception {
		for (int i = 0; i < 40; i++) {
			Thread.sleep(20);
			ShadowLooper.idleMainLooper();
		}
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

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void words() throws Exception {
		start(1838);
		ready();
		chars("bonj");
		Assert.assertTrue(bar(), bar().contains(":bonjour;"));
		v.tips.get(0).run();
		eq("bonjour ");
		chars("j'etai");
		shot(fr, "words");
		for (Tip t : v.tips)
			if (t.label.equals("étais")) {
				t.run();
				break;
			}
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().matches("bonjour j.étais "));
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void tipKeys() throws Exception {
		start(1170);
		ready();
		for (String s : KeyboardView.TIP_KEYS) {
			Store.prefs(k).edit().putString(KeyboardView.TIP_KEY, s).commit();
			after("ct");
			lay();
			shot(fr, "tipkey_star_" + s);
			after("la maisno");
			lay();
			shot(fr, "tipkey_space_" + s);
			Assert.assertTrue(v.tips.get(0).sure);
			Assert.assertTrue(tipBox(0).right < tipBox(1).left);
		}
	}

	/** The cursor put back in a word offers what it could be; a corrected word gives back what was typed. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void touchedWord() throws Exception {
		start(1170);
		ready();
		Assert.assertEquals("bonjour toi ", after("bonjourtoi "));

		after("la maison est la");
		k.f.setSelection(6, 6);
		k.onUpdateSelection(0, 0, 6, 6, -1, -1);
		Assert.assertFalse(bar(), v.tips.isEmpty());
		Assert.assertFalse(bar(), bar().contains(":maison;"));
		lay();
		shot(fr, "touched");
		String first = v.tips.get(0).label;
		v.tips.get(0).run();
		eq("la " + first + " est la");

		after("un cote de");
		k.f.setSelection(5, 5);
		k.onUpdateSelection(0, 0, 5, 5, -1, -1);
		Assert.assertTrue(bar(), bar().contains(":côté;"));

		after("la maisno est");
		eq("la maison est");
		android.text.style.SuggestionSpan[] marks = k.f.e.getSpans(0, 9, android.text.style.SuggestionSpan.class);
		Assert.assertEquals("maisno", marks[0].getSuggestions()[0]);
		k.f.setSelection(6, 6);
		k.onUpdateSelection(0, 0, 6, 6, -1, -1);
		Assert.assertEquals("« maisno »", v.tips.get(0).label);
		v.tips.get(0).run();
		eq("la maisno est");
	}

	/** The bar starts and ends with the keys, and its last button stands over the last column. */
	private void barEnds(String name) throws Exception {
		Board b = (Board) g("board");
		RectF first = new RectF(),
			last = new RectF(),
			at = new RectF();
		java.lang.reflect.Method box = KeyboardView.class.getDeclaredMethod("box", Board.Key.class, RectF.class);
		box.setAccessible(true);
		for (Board.Key q : b.keys)
			if (q.y == 0) {
				box.invoke(v, q, at);
				if (first.isEmpty() || at.left < first.left) first.set(at);
				if (last.isEmpty() || at.right > last.right) last.set(at);
			}
		shot(fr, name);
		// The margins are the space between two keys, the same on both sides.
		float gap = KeyboardView.SPACE * v.getResources().getDisplayMetrics().density;
		Assert.assertEquals(gap, first.left, 1);
		Assert.assertEquals(gap, v.getWidth() - last.right, 1);
		Assert.assertEquals(first.left, ((RectF) g("nameBox")).left, 1);
		Assert.assertEquals(last.centerX(), ((RectF) g("gearBox")).centerX(), 1);
		ready();
		after("je suis tr");
		lay();
		shot(fr, name + "_words");
		Assert.assertEquals(last.centerX(), ((RectF) g("emojiBox")).centerX(), 1);
		Assert.assertEquals(first.centerX(), ((RectF) g("moreBox")).centerX(), 1);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void barEndsFolded() throws Exception {
		start(1170);
		barEnds("bar_folded");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void barEndsOpen() throws Exception {
		start(1838);
		barEnds("bar_open");
	}

	/** The keys between the hands stand as far from them as two keys do, or as far as the user wants. */
	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void middleApart() throws Exception {
		start(1838);
		float d = v.getResources().getDisplayMetrics().density;
		java.lang.reflect.Method box = KeyboardView.class.getDeclaredMethod("box", Board.Key.class, RectF.class);
		box.setAccessible(true);
		for (int want : new int[] { -1, 0, 20, 60, 150 }) {
			if (want >= 0) Store.prefs(k).edit().putInt("apartOpen", want).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "apart_" + want);
			RectF five = new RectF(),
				six = new RectF(),
				left = new RectF(),
				right = new RectF();
			for (Board.Key q : ((Board) g("board")).keys)
				if (q.y == 0) {
					if ("5".equals(q.code)) box.invoke(v, q, five);
					if ("6".equals(q.code)) box.invoke(v, q, six);
					if (q.kind == Board.UNDO) box.invoke(v, q, left);
					if (q.kind == Board.REDO) box.invoke(v, q, right);
				}
			float gap = Math.max(want < 0 ? KeyboardView.SPACE : want, KeyboardView.SPACE) * d;
			Assert.assertEquals(left.left - five.right, six.left - right.right, 1);
			if (want < 150) Assert.assertEquals("" + want, gap, left.left - five.right, 1);
			Assert.assertTrue(five.width() >= 21 * d);
			Assert.assertTrue(at("Minus").x + 1 <= ((Board) g("board")).width + .001f);
		}
	}

	private void field(int type) throws Exception {
		k.f.e.clear();
		k.i.inputType = type;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		lay();
	}

	private void digits(String s) throws Exception {
		for (char c : s.toCharArray()) tap(Board.TEXT, String.valueOf(c));
	}

	/** A field for digits opens the digits; the letters stay one tap away, and a copied code is taken out of its message. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void pad() throws Exception {
		start(1170);
		Assert.assertFalse(v.padded());
		int[] types = {
			InputType.TYPE_CLASS_NUMBER,
			InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL | InputType.TYPE_NUMBER_FLAG_SIGNED,
			InputType.TYPE_CLASS_PHONE,
			InputType.TYPE_CLASS_DATETIME,
			InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD,
		};
		String[] typed = { "0123456789", "-12,5.0", "+33*6#", "26/12-9:30", "4821" };
		for (int i = 0; i < types.length; i++) for (String sides : Pad.SIDE) {
			set(Pad.SIDES, sides);
			field(types[i]);
			Assert.assertTrue(v.padded());
			digits(typed[i]);
			eq(typed[i]);
			tap(Board.BACK, null);
			eq(typed[i].substring(0, typed[i].length() - 1));
			if (sides.equals("left")) shot(fr, "pad_" + i);
			Board b = (Board) g("board");
			for (Board.Key p : b.keys)
				for (Board.Key q : b.keys)
					Assert.assertFalse(
						p.kind + "/" + q.kind,
						p != q &&
							p.x < q.x + q.w - .01f &&
							q.x < p.x + p.w - .01f &&
							p.y < q.y + q.h - .01f &&
							q.y < p.y + p.h - .01f
					);
		}
		set(Pad.SIDES, "left");
		field(types[0]);
		tap(Board.PAGE, null);
		Assert.assertFalse(v.padded());
		k.onUpdateSelection(0, 0, 0, 0, -1, -1);
		Assert.assertEquals("Pavé numérique", v.tips.get(0).label);
		v.tips.get(0).run();
		Assert.assertTrue(v.padded());

		android.content.ClipboardManager m = (android.content.ClipboardManager) k.getSystemService(
			Context.CLIPBOARD_SERVICE
		);
		m.setPrimaryClip(ClipData.newPlainText("a", "Votre code est 493 021. Ne le donnez à personne."));
		ShadowLooper.idleMainLooper();
		k.captured();
		Assert.assertEquals("493021", v.tips.get(0).label);
		lay();
		shot(fr, "pad_code");
		v.tips.get(0).run();
		eq("493021");

		for (String s : Pad.SHAPES) {
			set(Pad.SHAPE, s, Pad.ORDER, Pad.ORDERS[1], Pad.LETTERS, "always");
			field(types[0]);
			shot(fr, "pad_shape_" + s);
		}
		Store.prefs(k).edit().putBoolean(Pad.MIXED, true).commit();
		field(types[4]);
		digits("0123456789");
		eq("0123456789");
		Store.prefs(k).edit().putBoolean(Pad.ON, false).commit();
		field(types[0]);
		Assert.assertFalse(v.padded());
		field(InputType.TYPE_CLASS_TEXT);
		Assert.assertFalse(v.padded());
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void padOpen() throws Exception {
		start(1838);
		field(InputType.TYPE_CLASS_NUMBER);
		digits("42");
		eq("42");
		shot(fr, "pad_open");
	}

	@Test
	public void codes() {
		Assert.assertEquals("1234", Pad.code("1234"));
		Assert.assertEquals("123456", Pad.code("G-123456 est votre code Google"));
		Assert.assertEquals("123456", Pad.code("Code : 123-456"));
		Assert.assertEquals("90210", Pad.code("Code postal 90210."));
		for (String s : new String[] {
			"rien",
			"123",
			"26/12/2026",
			"12:30",
			"06 12 34 56 78 90",
			"1234 ou 5678 9012",
			"3,1415",
		})
			Assert.assertNull(s, Pad.code(s));
		Assert.assertNull(Pad.code(null));
	}

	private void lock(boolean yes) {
		Shadows.shadowOf((android.app.KeyguardManager) k.getSystemService(Context.KEYGUARD_SERVICE)).setKeyguardLocked(yes);
	}

	/** Over the lock screen, nothing copied, learned or searched shows, whatever the field. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void lockedScreen() throws Exception {
		start(1170);
		ready();
		((android.content.ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(
			ClipData.newPlainText("a", "493021")
		);
		ShadowLooper.idleMainLooper();
		lock(true);
		for (int type : new int[] { InputType.TYPE_CLASS_TEXT, InputType.TYPE_CLASS_NUMBER }) {
			field(type);
			k.captured();
			Assert.assertFalse(bar(), bar().contains("493021"));
			k.clips();
			Assert.assertEquals(2, fr.getChildCount());
			k.tool(4);
			Assert.assertEquals(2, fr.getChildCount());
			k.onFinishInputView(false);
			field(type);
			k.f.e.append("bonj");
			k.onUpdateSelection(0, 0, 4, 4, -1, -1);
			Assert.assertEquals("", bar());
		}
		lock(false);
		field(InputType.TYPE_CLASS_NUMBER);
		k.captured();
		Assert.assertTrue(bar(), bar().contains("493021"));
		k.clips();
		Assert.assertEquals(3, fr.getChildCount());
	}

	/** The phone turns while a search is open: the keys write in the application again, and Enter works. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void turnedDuringSearch() throws Exception {
		start(1170);
		k.emojis();
		k.typing(
			new PageInput(
				v,
				new Runnable() {
					public void run() {}
				}
			)
		);
		fr = (FrameLayout) k.onCreateInputView();
		lay();
		v = (KeyboardView) fr.getChildAt(1);
		k.f.e.clear();
		k.value("a");
		eq("a");
		k.enter();
	}

	/** A copied book does not hold the keys back. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void hugeCopy() throws Exception {
		start(1170);
		StringBuilder b = new StringBuilder("  Début 😀");
		while (b.length() < 90000) b.append(" mot 1234");
		((android.content.ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(
			ClipData.newPlainText("a", b)
		);
		ShadowLooper.idleMainLooper();
		k.captured();
		for (Tip t : v.tips) Assert.assertTrue(t.label.length() < 500);
		Assert.assertTrue(Clips.brief(b.toString()).startsWith("Début 😀 mot"));
		Assert.assertEquals("a b", Clips.brief(" a \n b "));
		Assert.assertNull(Pad.code(b.toString()));
		k.clips();
		lay();
	}

	/** Every gap between two keys is the same to the pixel, side by side and one above the other. */
	private void gaps() throws Exception {
		java.lang.reflect.Method box = KeyboardView.class.getDeclaredMethod("box", Board.Key.class, RectF.class);
		box.setAccessible(true);
		List<RectF> all = new java.util.ArrayList<RectF>();
		for (Board.Key q : ((Board) g("board")).keys) {
			RectF r = new RectF();
			box.invoke(v, q, r);
			all.add(r);
		}
		float d = v.getResources().getDisplayMetrics().density,
			wide = 2 * Math.round((KeyboardView.SPACE * d) / 2),
			high = 2 * Math.round((KeyboardView.LINES * d) / 2);
		int seen = 0;
		for (RectF a : all)
			for (RectF b : all) {
				boolean beside = Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 2 * d,
					under = Math.min(a.right, b.right) - Math.max(a.left, b.left) > 2 * d;
				if (beside && b.left > a.left && b.left - a.right < 3 * wide) {
					Assert.assertEquals(a + " " + b, wide, b.left - a.right, 0);
					seen++;
				}
				if (under && b.top > a.top && b.top - a.bottom < 3 * high) {
					Assert.assertEquals(a + " " + b, high, b.top - a.bottom, 0);
					seen++;
				}
			}
		Assert.assertTrue(seen > 60);
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void gapsOpen() throws Exception {
		start(1838);
		gaps();
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void gapsFolded() throws Exception {
		start(1170);
		gaps();
	}

	/** The settings show the keyboard only when the button at the corner asks for it, and remember it. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void preview() throws Exception {
		for (boolean before : new boolean[] { false, true }) {
			Reglages r = Robolectric.buildActivity(
				Reglages.class,
				new android.content.Intent().putExtra(Reglages.PAGE, Reglages.STYLE)
			)
				.setup()
				.get();
			java.lang.reflect.Field frame = Reglages.class.getDeclaredField("frame"),
				peek = Reglages.class.getDeclaredField("peek");
			frame.setAccessible(true);
			peek.setAccessible(true);
			Assert.assertEquals(before ? View.VISIBLE : View.GONE, ((View) frame.get(r)).getVisibility());
			View root = r.findViewById(android.R.id.content);
			root.measure(
				View.MeasureSpec.makeMeasureSpec(1170, View.MeasureSpec.EXACTLY),
				View.MeasureSpec.makeMeasureSpec(2580, View.MeasureSpec.EXACTLY)
			);
			root.layout(0, 0, 1170, 2580);
			shot((android.view.ViewGroup) root, "preview_" + before);
			((View) peek.get(r)).performClick();
			Assert.assertEquals(before ? View.GONE : View.VISIBLE, ((View) frame.get(r)).getVisibility());
			Assert.assertNotNull(((View) peek.get(r)).getContentDescription());
		}
	}

	/** The address given for one picture never opens the next one. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void oneAddressOnePicture() throws Exception {
		start(1170);
		java.io.File a = Partage.fresh(k, "png");
		Assert.assertTrue(a.createNewFile());
		android.net.Uri first = Partage.uri(k, a);
		java.io.File b = Partage.fresh(k, "png");
		Assert.assertTrue(b.createNewFile());
		Assert.assertNotEquals(a.getName(), b.getName());
		Assert.assertFalse(a.exists());
		Assert.assertNotEquals(first.getPath(), Partage.uri(k, b).getPath());
	}

	/** Another application cannot bring the settings down with a page that does not exist. */
	@Test
	public void unknownPage() {
		for (int page : new int[] { 99, -7, Integer.MIN_VALUE })
			Robolectric.buildActivity(Reglages.class, new android.content.Intent().putExtra(Reglages.PAGE, page)).setup();
	}

	/** Two fingers on keys that repeat: once both are up, nothing more is erased. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void twoRepeats() throws Exception {
		start(1170);
		k.f.e.append("un texte assez long pour perdre beaucoup de lettres");
		float[] back = at(Board.BACK, null);
		java.lang.reflect.Method down = KeyboardView.class.getDeclaredMethod("down", int.class, float.class, float.class);
		down.setAccessible(true);
		down.invoke(v, 0, back[0], back[1]);
		down.invoke(v, 1, back[0] + 4, back[1]);
		v.stop();
		int left = k.f.e.length();
		ShadowLooper.idleMainLooper(3, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals(left, k.f.e.length());
	}

	/** A suggestion tapped while a letter is still held never crashes, and writes the word that was seen or none. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void tipOverHeldLetter() throws Exception {
		start(1170);
		ready();
		java.lang.reflect.Method down = KeyboardView.class.getDeclaredMethod("down", int.class, float.class, float.class);
		down.setAccessible(true);
		v.shift = 0;
		for (String held : new String[] { "KeyU", "KeyZ", "KeyP" })
			for (int i = 0; i < 4; i++) {
				after("bonjo");
				lay();
				shot(fr, "held");
				if (i >= ((java.util.List<?>) g("tipBoxes")).size()) break;
				RectF box = tipBox(i);
				String seen = v.tips.get(i).label;
				float[] p = at(Board.CHAR, held);
				down.invoke(v, 0, p[0], p[1]);
				down.invoke(v, 1, box.centerX(), box.centerY());
				v.stop();
				String e = k.f.e.toString();
				Assert.assertTrue(held + " " + seen + " " + e, e.startsWith("bonjo") || e.contains(seen));
			}
	}

	/** Answers of the sites, in the forms their documentation gives. */
	private static final String GIPHY =
			"{\"data\":[{\"title\":\"Eddy Malou\",\"url\":\"https://giphy.com/gifs/x\",\"images\":{\"original\":{\"url\":\"https://media.giphy.com/o.gif?cid=1\",\"width\":\"480\"},\"fixed_height_small\":{\"url\":\"https://media.giphy.com/s.gif\",\"width\":\"200\"},\"original_still\":{\"url\":\"https://media.giphy.com/still.png\",\"width\":\"220\"}}}]}",
		KLIPY =
			"{\"result\":true,\"data\":{\"data\":[{\"title\":\"chat\",\"file\":{\"hd\":{\"gif\":{\"url\":\"https://static.klipy.com/hd.gif\",\"width\":498}},\"sm\":{\"gif\":{\"url\":\"https://static.klipy.com/sm.gif\",\"width\":220},\"mp4\":{\"url\":\"https://static.klipy.com/sm.mp4\",\"width\":220}}}}],\"has_next\":false}}",
		IMGFLIP =
			"{\"success\":true,\"data\":{\"memes\":[{\"id\":\"1\",\"name\":\"Drake Hotline Bling\",\"url\":\"https://i.imgflip.com/30b1gx.jpg\",\"width\":1200},{\"id\":\"2\",\"name\":\"Distracted Boyfriend\",\"url\":\"https://i.imgflip.com/1ur9b0.jpg\",\"width\":1200}]}}";

	@Test
	public void gifAnswers() throws Exception {
		Web.Item g = Web.parse(GIPHY).get(0);
		Assert.assertEquals("Eddy Malou", g.title);
		Assert.assertEquals("https://media.giphy.com/s.gif", g.preview);
		Assert.assertEquals("https://media.giphy.com/o.gif?cid=1", g.full);
		Web.Item l = Web.parse(KLIPY).get(0);
		Assert.assertEquals("https://static.klipy.com/sm.gif", l.preview);
		Assert.assertEquals("https://static.klipy.com/hd.gif", l.full);
		Assert.assertEquals(2, Web.parse(IMGFLIP).size());
		for (String s : new String[] { "", "[]", "{}", "{\"data\":3}", "{\"data\":{\"x\":1}}" })
			try {
				Web.parse(s);
				Assert.fail(s);
			} catch (java.io.IOException e) {
				Assert.assertNotNull(e);
			}
		Assert.assertEquals("Eddy Malou", Web.asked("Tu connais ? Eddy Malou"));
		Assert.assertEquals("la famille en or", Web.asked("j'adore la famille en or "));
		Assert.assertEquals("", Web.asked("Fini. "));
	}

	/** Nothing goes on the Internet before the option is on and the page is opened. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void gifs() throws Exception {
		start(1170);
		ready();
		final java.util.List<String> read = java.util.Collections.synchronizedList(new java.util.ArrayList<String>());
		final java.io.ByteArrayOutputStream png = new java.io.ByteArrayOutputStream();
		Bitmap art = Bitmap.createBitmap(220, 160, Bitmap.Config.ARGB_8888);
		art.eraseColor(0xffcc5533);
		art.compress(Bitmap.CompressFormat.PNG, 100, png);
		Web.Net before = Web.net;
		Web.net = new Web.Net() {
			public byte[] read(String a, int most) throws java.io.IOException {
				read.add(a);
				if (a.contains("giphy.com/v1")) return GIPHY.getBytes("UTF-8");
				if (a.contains("get_memes")) return IMGFLIP.getBytes("UTF-8");
				return png.toByteArray();
			}
		};
		try {
			after("Eddy Malou");
			lay();
			Assert.assertTrue(((RectF) g("gifBox")).isEmpty());
			k.tool(9);
			Assert.assertEquals(2, fr.getChildCount());
			Assert.assertTrue(read.isEmpty());

			Store.prefs(k)
				.edit()
				.putBoolean(Web.ON, true)
				.putString(Web.KEY + "giphy", "secret")
				.commit();
			ShadowLooper.idleMainLooper();
			after("le chat");
			lay();
			shot(fr, "gif_bar");
			Assert.assertFalse(((RectF) g("gifBox")).isEmpty());
			Assert.assertTrue(((RectF) g("gifBox")).right <= ((RectF) g("emojiBox")).centerX());
			Assert.assertTrue(read.isEmpty());
			after("Eddy Malou");
			k.tool(9);
			java.lang.reflect.Field state = Gifs.class.getDeclaredField("state");
			state.setAccessible(true);
			((View) state.get(fr.getChildAt(2))).performClick();
			for (int i = 0; i < 40 && read.size() < 2; i++) {
				Thread.sleep(25);
				settle();
			}
			Assert.assertTrue(read.get(0), read.get(0).contains("giphy") && read.get(0).contains("q=Eddy+Malou"));
			Thread.sleep(200);
			settle();
			shot(fr, "gifs");
			Assert.assertTrue(fr.getChildAt(2) instanceof Gifs);
			k.close();

			// A password is never searched.
			read.clear();
			field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
			k.f.e.append("motdepasse");
			k.tool(9);
			for (int i = 0; i < 40 && read.isEmpty(); i++) Thread.sleep(25);
			for (String a : read) Assert.assertFalse(a, a.contains("motdepasse"));
		} finally {
			Web.net = before;
		}
	}

	/** The bar is full of words, before and after a space, and the emojis stay in reach at its end. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void fullBar() throws Exception {
		start(1170);
		ready();
		for (int i = 0; i < 200 && f(k, "emojis") == null; i++) Thread.sleep(50);
		for (String s : new String[] { "je ", "le chat ", "bon", "je suis tr", "un gâteau" }) {
			after(s);
			lay();
			shot(fr, "full_" + s.replace(' ', '_'));
			int n = ((java.util.List<?>) g("tipBoxes")).size();
			RectF emoji = (RectF) g("emojiBox");
			Assert.assertTrue(s + n, n >= 3);
			Assert.assertTrue(s, tipBox(n - 1).right <= emoji.left);
			Assert.assertTrue(s + " " + (emoji.left - tipBox(n - 1).right), emoji.left - tipBox(n - 1).right < 60 * 3);
		}
		after("le chat");
		Assert.assertTrue(bar(), bar().contains("🐱") || bar().contains("🐈"));
		for (Tip t : v.tips)
			if (t.left == null && (t.label.equals("🐱") || t.label.equals("🐈"))) {
				t.run();
				Assert.assertTrue(k.f.e.toString(), k.f.e.toString().startsWith("le chat "));
				break;
			}
		RectF emoji = (RectF) g("emojiBox");
		after("bon");
		lay();
		ev(0, emoji.centerX(), emoji.centerY());
		ev(1, emoji.centerX(), emoji.centerY());
		Assert.assertNotNull(picker());
	}

	/** The glow of the star goes slowly from blue to red and back; every style stays readable. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void starStyles() throws Exception {
		start(1170);
		Assert.assertEquals(0, KeyboardView.turn(0, 20), .001f);
		Assert.assertEquals(1, KeyboardView.turn(10000, 20), .001f);
		Assert.assertEquals(0, KeyboardView.turn(20000, 20), .001f);
		for (int t = 0; t < 20000; t += 100) Assert.assertTrue(
			Math.abs(KeyboardView.turn(t + 100, 20) - KeyboardView.turn(t, 20)) < .02f
		);
		Assert.assertEquals(Dress.STARS.length, Dress.STAR_NAMES.length);
		for (String s : Dress.STARS) {
			set(Dress.STAR, s, KeyboardView.GLOW_WHEN, "always");
			for (String theme : new String[] { Palette.theme(Store.prefs(k)), "dark", "light" }) {
				Dress d = Dress.star(s, Dress.STYLES[0], Palette.of(k, theme));
				Assert.assertTrue(s + theme, Palette.contrast(d.ink, d.fill) >= Palette.SIGN);
			}
			shot(fr, "star_" + s);
		}
		// Without a hotstring the star is still and repeats the letter; with one it glows.
		set(Dress.STAR, "shift", KeyboardView.GLOW_WHEN, "useful");
		k.f.e.clear();
		chars("zz");
		Assert.assertEquals(0L, g("readied"));
		shot(fr, "star_rest");
		chars("★");
		eq("zzz");
		k.f.e.clear();
		chars("ct");
		Assert.assertTrue((Long) g("readied") > 0);
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		shot(fr, "star_ready");
		chars("★");
		Assert.assertEquals(0L, g("readied"));
		k.f.e.clear();
		chars("ct");
		ShadowLooper.idleMainLooper(4, java.util.concurrent.TimeUnit.SECONDS);
		shot(fr, "star_red");
	}

	/** Enter wears the hue of the theme and stays readable; ★ and what is on keep the accent. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void enterColor() throws Exception {
		start(1170);
		for (String s : Palette.ENTERS) {
			Store.prefs(k).edit().putString(Palette.ENTER, s).commit();
			for (String theme : new String[] { Palette.theme(Store.prefs(k)), "dark", "light" }) {
				Palette p = Palette.of(k, theme);
				Dress d = Dress.of(Dress.STYLES[0], p, Board.ENTER, 1, false);
				Assert.assertTrue(s + theme, Palette.contrast(d.ink, d.fill) >= Palette.SIGN);
				Assert.assertTrue(s + theme, Palette.contrast(d.fill, p.key) >= 1.3);
				Assert.assertEquals(p.deep, Dress.of(Dress.STYLES[0], p, Board.SHIFT, 0, true).fill);
				if (theme.equals("dark") || theme.equals("light") || s.equals("accent")) continue;
				float[] a = new float[3],
					b = new float[3];
				android.graphics.Color.colorToHSV(p.key, a);
				android.graphics.Color.colorToHSV(d.fill, b);
				Assert.assertEquals(s, a[0], b[0], 6);
			}
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "enter_" + s);
		}
	}

	/** The line around a key is lighter on a dark theme and darker on a light one, unless the settings say otherwise. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void edges() throws Exception {
		start(1170);
		shot(fr, "edge_dark");
		for (String theme : new String[] { "dark", "light" }) {
			Store.prefs(k).edit().remove(Palette.EDGE).commit();
			Palette p = Palette.of(k, theme);
			boolean dark = theme.equals("dark");
			Assert.assertEquals(Palette.EDGE_USUAL, p.edge);
			Assert.assertEquals(dark, Palette.luminance(p.edge(p.key)) > Palette.luminance(p.key));
			Store.prefs(k)
				.edit()
				.putString(Palette.EDGE, dark ? "darker" : "lighter")
				.commit();
			p = Palette.of(k, theme);
			Assert.assertEquals(dark, Palette.luminance(p.edge(p.special)) < Palette.luminance(p.special));
			Assert.assertEquals(90, p.edge(Palette.clear(p.key, 90)) >>> 24);
			Store.prefs(k).edit().putString(Palette.EDGE, "none").commit();
			Assert.assertEquals(0, Palette.of(k, theme).edge);
		}
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void edgesByDay() throws Exception {
		start(1170);
		Store.prefs(k).edit().putString("theme", "light").commit();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "edge_light");
	}

	android.graphics.RectF tipBox(int i) throws Exception {
		return (android.graphics.RectF) ((java.util.List<?>) g("tipBoxes")).get(i);
	}

	/** A hotstring says which key writes it, apart from the words; a lone suggestion stands in the middle. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void tipKinds() throws Exception {
		start(1170);
		ready();
		chars("ct");
		Assert.assertEquals("c'était", v.tips.get(0).label.replace('’', '\''));
		Assert.assertTrue(v.tips.get(0).starred());
		Assert.assertFalse("one more letter comes before the star", v.tips.get(1).starred());
		Assert.assertFalse(v.tips.get(0).sure);
		lay();
		shot(fr, "tip_hotstring");
		for (int i = 1; i < v.tips.size(); i++) if (
			v.tips.get(i).left == null && v.tips.get(i - 1).left != null
		) Assert.assertTrue(tipBox(i).left - tipBox(i - 1).right > 10 * v.getResources().getDisplayMetrics().density);

		v.tips = new java.util.ArrayList<Tip>(v.tips.subList(0, 1));
		v.invalidate();
		shot(fr, "tip_alone");
		Assert.assertEquals(v.getWidth() / 2f, tipBox(0).centerX(), 1);
		Store.prefs(k)
			.edit()
			.putString(KeyboardView.TIP_PLACE, "left")
			.putBoolean(KeyboardView.TIP_AS_KEYS, false)
			.putInt(KeyboardView.TIP_ROUND, 0)
			.commit();
		ShadowLooper.idleMainLooper();
		v.invalidate();
		shot(fr, "tip_left");
		Assert.assertTrue(tipBox(0).centerX() < v.getWidth() / 3f);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void clips() throws Exception {
		start(1170);
		android.content.ClipboardManager m = (android.content.ClipboardManager) k.getSystemService(
			Context.CLIPBOARD_SERVICE
		);
		m.setPrimaryClip(ClipData.newPlainText("a", "premier texte"));
		ClipData s = ClipData.newPlainText("a", "secret");
		PersistableBundle x = new PersistableBundle();
		x.putBoolean("android.content.extra.IS_SENSITIVE", true);
		s.getDescription().setExtras(x);
		m.setPrimaryClip(s);
		m.setPrimaryClip(ClipData.newPlainText("a", "second"));
		ShadowLooper.idleMainLooper();
		k.captured();
		Assert.assertEquals(Icons.CLIPS + ":second;", bar());
		shot(fr, "clipbar");
		v.tips.get(0).run();
		eq("second");
		Assert.assertEquals("", bar().replaceAll(":[^;]*;", ""));
		Clips c = (Clips) f(k, "clips");
		Assert.assertEquals(2, c.all.size());
		c.all.get(1).pinned = true;
		c.all.get(1).at -= 40L * 86400000;
		c.save();
		Clips again = new Clips(k, k);
		Assert.assertEquals(2, again.all.size());
		again.all.get(1).pinned = false;
		again.save();
		Assert.assertEquals(1, new Clips(k, k).all.size());
		k.clips();
		lay();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "clips");
		k.close();
		Store.prefs(k).edit().putInt("clipDays", -1).commit();
		ShadowLooper.idleMainLooper();
		Assert.assertFalse(Clips.file(k).exists());
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void capture() throws Exception {
		start(1170);
		File img = new File(k.getCacheDir(), "Screenshot_1.png");
		Bitmap b = Bitmap.createBitmap(600, 900, Bitmap.Config.ARGB_8888);
		b.eraseColor(0xff2266cc);
		try (FileOutputStream o = new FileOutputStream(img)) {
			b.compress(Bitmap.CompressFormat.PNG, 100, o);
		}
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Captures.PERMISSION);
		Store.prefs(k).edit().putBoolean("captures", true).commit();
		android.net.Uri u = ContentUris.withAppendedId(android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI, 7);
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(u, () -> {
			try {
				return new FileInputStream(img);
			} catch (IOException e) {
				throw new RuntimeException(e);
			}
		});
		android.database.MatrixCursor[] cur = { null };
		org.robolectric.shadows.ShadowContentResolver.registerProviderInternal(
			"media",
			new ContentProvider() {
				public boolean onCreate() {
					return true;
				}

				public android.database.Cursor query(android.net.Uri q, String[] p, String s, String[] a, String o) {
					android.database.MatrixCursor c = new android.database.MatrixCursor(p);
					c.addRow(new Object[] { 7L, "/sdcard/DCIM/Screenshots/Screenshot_1.png", "image/png" });
					return c;
				}

				public String getType(android.net.Uri q) {
					return null;
				}

				public android.net.Uri insert(android.net.Uri q, ContentValues w) {
					return null;
				}

				public int delete(android.net.Uri q, String s, String[] a) {
					return 0;
				}

				public int update(android.net.Uri q, ContentValues w, String s, String[] a) {
					return 0;
				}
			}
		);
		k.i.contentMimeTypes = new String[] { "image/*" };
		k.onStartInputView(k.i, false);
		idle();
		Assert.assertTrue(bar(), bar().contains("Insérer la capture"));
		lay();
		shot(fr, "capture");
		sent = null;
		v.tips.get(0).run();
		idle();
		Assert.assertEquals(Partage.authority(k), sent.getAuthority());
		ShadowLooper.idleMainLooper();
		Assert.assertFalse(bar().contains("capture"));
		Partage p = Robolectric.setupContentProvider(Partage.class);
		try (InputStream in = new FileInputStream(p.openFile(sent, "r").getFileDescriptor())) {
			Assert.assertEquals(0x89, in.read());
		}
		try {
			p.openFile(android.net.Uri.parse("content://x/../shared_prefs/a"), "r");
			Assert.fail();
		} catch (FileNotFoundException e) {}
		k.onStartInputView(k.i, false);
		idle();
		Assert.assertFalse(bar().contains("capture"));
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void voice() throws Exception {
		start(1170);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Dictee.PERMISSION);
		org.robolectric.shadows.ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(true);
		chars("x");
		k.voice();
		ShadowLooper.idleMainLooper();
		Assert.assertTrue(v.listening);
		lay();
		shot(fr, "voice");
		k.heard("bonjour à", false);
		k.heard("bonjour à tous", true);
		eq("x bonjour à tous");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void swipe() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("swipe", true).putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		lay();
		v.shift = 0;
		float[] p = at(0, "KeyJ");
		float h = (float) g("rowH");
		ev(0, p[0], p[1]);
		ev(2, p[0], p[1] - h);
		ev(1, p[0], p[1] - h);
		ev(0, p[0], p[1]);
		ev(2, p[0], p[1] + h);
		ev(1, p[0], p[1] + h);
		tap(0, "KeyJ");
		eq("S(s");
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

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void casing() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("words_fr", false).commit();
		idle();
		tip("ct", "ct★", "c’était");
		tip("Ct", "Ct★", "C’était");
		tip("CT", "CT★", "C’ÉTAIT");
		tip("Bjr", "Bjr★", "Bonjour");
		tip("BJR", "BJR★", "BONJOUR");
		k.f.e.clear();
		k.f.e.append("cT");
		Selection.setSelection(k.f.e, 2);
		k.onUpdateSelection(0, 0, 2, 2, -1, -1);
		Assert.assertFalse(bar(), bar().contains("ct★") || bar().contains("cT★"));
		k.f.e.clear();
		k.f.e.append("CT");
		Selection.setSelection(k.f.e, 2);
		k.onUpdateSelection(0, 0, 2, 2, -1, -1);
		lay();
		shot(fr, "casing");
		Store.prefs(k).edit().putBoolean("tipInput", true).commit();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "casing_input");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void variant() throws Exception {
		start(1170);
		String r = Bottom.swap(Bottom.COMPACT, "shift", "enter");
		Assert.assertNull(Bottom.swap("shift,space,back", "shift", "enter"));
		Store.prefs(k).edit().putBoolean("deadFold", false).putString("rowFold", r).commit();
		idle();
		lay();
		Board b = (Board) g("board");
		Assert.assertEquals(11f, b.width, .01f);
		for (Board.Key q : b.keys) Assert.assertFalse("Backslash".equals(q.code) || "BracketRight".equals(q.code));
		Assert.assertTrue(at(Board.SHIFT, null)[0] > 1000);
		Assert.assertTrue(at(Board.ENTER, null)[0] < 500);
		shot(fr, "variant");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void models() throws Exception {
		start(1170);
		for (String[] m : Bottom.MODELS) {
			Store.prefs(k).edit().putBoolean("deadFold", false).putString("rowFold", m[2]).commit();
			idle();
			v.shift = 0;
			lay();
			for (int q : new int[] { Board.SPACE, Board.BACK, Board.SHIFT, Board.STAR, Board.ENTER }) at(q, null);
			shot(fr, "model_" + m[0].charAt(0));
		}
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void icons() throws Exception {
		start(1838);
		StringBuilder r = new StringBuilder();
		for (String id : Bottom.IDS) if (!id.equals("|")) r.append(id).append(":1,");
		Store.prefs(k).edit().putString("rowOpen", r.toString()).putBoolean("words_fr", false).commit();
		idle();
		v.shift = 0;
		lay();
		shot(fr, "icons");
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

	void lift(int n, float dx, int ms) throws Exception {
		for (int i = n - 1; i > 0; i--) {
			many(6 | (i << 8), i + 1, dx);
			SystemClock.setCurrentTimeMillis(SystemClock.uptimeMillis() + ms);
		}
		many(1, 1, dx);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void gestures() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).putBoolean("words_fr", false).commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		Layout l = (Layout) g("layout");
		String two = l.at("KeyF", 0) + l.at("KeyG", 0);
		press(2);
		lift(2, 0, 10);
		eq(two);
		chars(" mot");
		press(2);
		many(2, 2, -200);
		lift(2, -200, 10);
		eq(two + " ");
		Store.prefs(k)
			.edit()
			.putString(Gestes.key(2, Gestes.TAP), "text=Salut !")
			.putString(Gestes.key(3, Gestes.RIGHT), "back")
			.putString(Gestes.key(3, Gestes.TAP), "lock")
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		k.f.e.clear();
		press(2);
		lift(2, 0, 10);
		eq("Salut !");
		press(3);
		many(2, 3, 200);
		lift(3, 200, 10);
		eq("Salut ");
		press(3);
		lift(3, 0, 10);
		Assert.assertEquals(2, v.shift);
		eq("Salut ");
		v.shift = 0;
		press(2);
		lift(2, 0, 200);
		eq("Salut " + two);
		for (String a : Gestes.IDS)
			if (!a.equals(Gestes.NONE) && !a.equals(Bottom.TEXT) && !a.equals("speak") && !a.equals("globe")) k.act(a);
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

	@Test
	@Config(qualifiers = "notnight")
	public void colorsDay() throws Exception {
		colors("day ");
	}

	@Test
	@Config(qualifiers = "night")
	public void colorsNight() throws Exception {
		colors("night ");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void spoken() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).putBoolean("words_fr", false).commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		lay();
		shot(fr, "x");
		android.view.accessibility.AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		int all = n.createAccessibilityNodeInfo(-1).getChildCount(),
			letter = -1,
			up = -1;
		Assert.assertTrue(all > 45);
		for (int i = 0; i < all; i++) {
			android.view.accessibility.AccessibilityNodeInfo x = n.createAccessibilityNodeInfo(i);
			String s = x.getContentDescription().toString();
			Assert.assertFalse("" + i, s.isEmpty());
			if (s.equals("n")) letter = i;
			if (s.equals("Majuscule")) up = i;
		}
		n.performAction(letter, 16, null);
		eq("n");
		n.performAction(up, 16, null);
		Assert.assertEquals("Majuscule, active", n.createAccessibilityNodeInfo(up).getContentDescription());
		Assert.assertEquals("N majuscule", n.createAccessibilityNodeInfo(letter).getContentDescription());
		Rect r = new Rect();
		n.createAccessibilityNodeInfo(letter).getBoundsInParent(r);
		long t = SystemClock.uptimeMillis();
		for (int a : new int[] { 9, 7, 10 }) v.dispatchHoverEvent(MotionEvent.obtain(t, t, a, r.centerX(), r.centerY(), 0));
		eq("nN");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void aim() throws Exception {
		start(1170);
		ready();
		Store.prefs(k).edit().putBoolean("caps", false).putString(Clavier.CORRECT, "off").commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		lay();
		chars("bonjo");
		float[] a = at(0, "KeyR"),
			b = at(0, "KeyF");
		Layout l = (Layout) g("layout");
		String u = null,
			no = null;
		for (Board.Key q : ((Board) g("board")).keys) if ("u".equals(q.kind == 0 ? l.at(q.code, 0) : null)) u = q.code;
		float[] p = at(0, u);
		float w = (float) g("unit");
		String side = null;
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == 0 && Math.abs(at(0, q.code)[0] - p[0] - w) < 2 && Math.abs(at(0, q.code)[1] - p[1]) < 2) side =
				q.code;
		float[] n = at(0, side);
		String other = l.at(side, 0);
		float x = n[0] - w * .4f;
		ev(0, x, n[1]);
		ev(1, x, n[1]);
		eq("bonjou");
		tap(6, null);
		ev(0, n[0], n[1]);
		ev(1, n[0], n[1]);
		eq("bonjo" + other);
		tap(6, null);
		Store.prefs(k).edit().putInt("reach", 0).commit();
		ShadowLooper.idleMainLooper();
		ev(0, x, n[1]);
		ev(1, x, n[1]);
		eq("bonjo" + other);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void launcherIcon() throws Exception {
		Context c = RuntimeEnvironment.getApplication();
		android.graphics.drawable.AdaptiveIconDrawable icon =
			(android.graphics.drawable.AdaptiveIconDrawable) c.getDrawable(R.mipmap.icon);
		Bitmap b = Bitmap.createBitmap(432, 432, Bitmap.Config.ARGB_8888);
		icon.setBounds(0, 0, 432, 432);
		icon.draw(new Canvas(b));
		try (FileOutputStream o = new FileOutputStream("out/shots/icon.png")) {
			b.compress(Bitmap.CompressFormat.PNG, 100, o);
		}
		int star = b.getPixel(216, 216);
		Assert.assertTrue(Palette.luminance(star) < .1);
		Assert.assertNotEquals(star, b.getPixel(216, 340));
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void center() throws Exception {
		start(1838);
		for (String shape : Store.SHAPES)
			for (String[] m : Center.MODELS) {
				if (shape.equals("compact")) continue;
				Store.prefs(k).edit().putString("shapeOpen", shape).putString("centerOpen", m[2]).commit();
				ShadowLooper.idleMainLooper();
				lay();
				Board b = (Board) g("board");
				int cells = 0;
				for (Center.Row r : Center.parse(m[2]))
					for (Bottom.Cell c : r.cells) cells += c.id.equals(Bottom.UP_DOWN) ? 2 : 1;
				String w = shape + " " + m[0];
				for (int i = 0; i < b.keys.size(); i++) {
					Board.Key x = b.keys.get(i);
					Assert.assertTrue(w, x.x > -.01f && x.x + x.w < b.width + .01f && x.y + x.h < b.height() + .01f);
					if (i >= b.keys.size() - cells) for (int j = 0; j < i; j++) {
						Board.Key y = b.keys.get(j);
						Assert.assertFalse(
							w + " " + x.kind + x.code + " on " + y.kind + y.code,
							x.x + x.w > y.x + .01f && y.x + y.w > x.x + .01f && x.y + x.h > y.y + .01f && y.y + y.h > x.y + .01f
						);
					}
				}
				if (shape.equals("iso") || shape.equals("moonlander")) shot(fr, "center_" + shape + "_" + Center.model(m[2]));
				Assert.assertEquals(m[2], Center.write(Center.parse(m[2])).replace(".0", ""), m[2].replace(".0", ""));
			}
		Store.prefs(k)
			.edit()
			.putString("shapeOpen", "iso")
			.putString("centerOpen", Center.MODELS[6][2])
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		v.shift = 0;
		k.f.e.append("un deux trois");
		Selection.setSelection(k.f.e, 2);
		tap(Board.DELETE_WORD, null);
		eq("un trois");
		tap(Board.DELETE, null);
		eq("untrois");
		tap(Board.UNDO, null);
		Assert.assertEquals("Personnalisé", Center.name("back:3*2"));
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

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void evenOpen() throws Exception {
		start(1838);
		for (String shape : Store.SHAPES) {
			Store.prefs(k).edit().putString("shapeOpen", shape).commit();
			ShadowLooper.idleMainLooper();
			lay();
			even(shape);
		}
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void evenFolded() throws Exception {
		start(1170);
		for (String[] m : Bottom.MODELS) {
			Store.prefs(k).edit().putString("rowFold", m[2]).commit();
			ShadowLooper.idleMainLooper();
			lay();
			even(m[0]);
			shot(fr, "even_" + m[0].charAt(0));
		}
		tap(Board.ALT, null);
		shot(fr, "even_alt");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void modes() throws Exception {
		start(1838);
		Assert.assertEquals(Mode.SPLIT, Mode.now(Store.prefs(k), true));
		float apart = x("KeyY") - x("KeyT");
		k.act("hands");
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "mode_whole");
		Assert.assertEquals(Mode.WHOLE, Mode.now(Store.prefs(k), true));
		Assert.assertEquals(x("KeyT") - x("KeyR"), x("KeyY") - x("KeyT"), 2);
		Assert.assertFalse(has("Backslash"));
		Assert.assertTrue(apart > 1.5f * (x("KeyY") - x("KeyT")));
		// Each mode keeps its own settings.
		Store.prefs(k).edit().putInt("heightWhole", 70).commit();
		ShadowLooper.idleMainLooper();
		float tall = (float) g("rowH");
		k.tool(8);
		k.close();
		k.act("hands");
		ShadowLooper.idleMainLooper();
		lay();
		Assert.assertTrue(tall > (float) g("rowH"));
		Store.prefs(k).edit().putString("shapeOpen", "compact").putInt("gapOpen", 25).commit();
		for (int i = 0; i < Center.MODELS.length; i += 3) {
			Store.prefs(k).edit().putString("centerOpen", Center.MODELS[i][2]).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "mode_split_" + i);
			Assert.assertTrue(x("KeyY") - x("KeyT") > 2 * (x("KeyT") - x("KeyR")));
			Assert.assertEquals(x("KeyJ"), x("KeyM"), 2);
		}
		Assert.assertEquals(Mode.NARROW, Mode.now(Store.prefs(k), false));
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void mail() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("words_fr", false).commit();
		ShadowLooper.idleMainLooper();
		// In a sentence: the capital goes at the @, and no hotstring touches the rest.
		Assert.assertEquals(1, v.shift);
		k.value("E");
		for (String c : "tait".split("")) k.value(c);
		k.value("@");
		eq("etait@");
		lay();
		shot(fr, "mail");
		Assert.assertEquals("etait@gmail.com", v.tips.get(0).label);
		for (String c : "exemple.fr".split("")) k.value(c);
		k.value(" ");
		eq("etait@exemple.fr ");
		Assert.assertEquals("[etait@exemple.fr]", Mails.known(Store.prefs(k)).toString());
		// A capital inside was meant; a mention alone is left as it is.
		k.f.e.clear();
		for (String c : "JeanP@".split("")) k.value(c);
		eq("JeanP@");
		k.f.e.clear();
		k.value("@");
		eq("@");
		// In a field for an address: no capital, no space, the known one offered.
		k.f.e.clear();
		k.i.inputType =
			InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		Assert.assertEquals(0, v.shift);
		Assert.assertEquals("etait@exemple.fr", v.tips.get(0).label);
		v.tips.get(0).run();
		k.value(" ");
		eq("etait@exemple.fr");
		// A field that asks for no learning, then a password: nothing is kept.
		k.i.imeOptions |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		k.onStartInput(k.i, false);
		k.f.e.clear();
		for (String c : "x@exemple.fr".split("")) k.value(c);
		k.onFinishInputView(true);
		Assert.assertEquals(1, Mails.known(Store.prefs(k)).size());
		EditorInfo hint = new EditorInfo();
		hint.inputType = InputType.TYPE_CLASS_TEXT;
		hint.hintText = "Votre e-mail";
		Assert.assertTrue(Mails.field(hint));
		hint.hintText = "Message";
		Assert.assertFalse(Mails.field(hint));
	}

	void write(String t) {
		for (int i = 0; i < t.length(); i++) k.value(t.substring(i, i + 1));
	}

	/** A long press on a suggestion asks, then sends the word away for good; the settings give it back. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void suggestionForgotten() throws Exception {
		start(1170);
		ready();
		write("bonj");
		Assert.assertEquals("bonjour", v.tips.get(0).label);
		shot(fr, "forget_before");
		android.graphics.RectF r = new android.graphics.RectF(tipBox(0));
		press(0, r);
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals(":Oublier « bonjour »;:Garder;", bar());
		eq("bonj");
		shot(fr, "forget");
		press(1, r);
		v.tips.get(1).run();
		Assert.assertTrue(bar(), bar().contains(":bonjour;"));
		// A short press writes it once the finger leaves.
		press(0, r);
		eq("bonj");
		press(1, r);
		eq("bonjour ");
		k.f.e.clear();
		write("bonj");
		v.tips.get(0).held.run();
		v.tips.get(0).run();
		Assert.assertFalse(bar(), bar().contains("bonjour"));
		write("ou bonjour bonjour bonj");
		Assert.assertFalse(bar(), bar().contains(":bonjour;"));
		k.f.e.clear();
		write("bonjuor ");
		eq("bonjuor ");
		Learned l = new Learned(k);
		Assert.assertEquals("[bonjour]", l.banned().toString());
		Assert.assertFalse(l.known().toString(), l.known().contains("bonjour"));
		l.allow("bonjour");
		Assert.assertTrue(new Learned(k).banned().isEmpty());
	}

	private void press(int action, android.graphics.RectF r) {
		android.view.MotionEvent e = android.view.MotionEvent.obtain(0, 0, action, r.centerX(), r.centerY(), 0);
		v.onTouchEvent(e);
		e.recycle();
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void learned() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("words_fr", false).putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		write("le Zorblax vert, ");
		write("un zorb");
		Assert.assertEquals("", bar());
		write("i et le Zorblax vert ");
		write("zor");
		Assert.assertTrue(bar(), bar().contains(":Zorblax;"));
		lay();
		shot(fr, "learned");
		v.tips.get(0).run();
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().endsWith("vert Zorblax "));
		Assert.assertTrue(bar(), bar().contains(":vert;"));
		// Kept on the phone, and forgotten on demand.
		k.onFinishInputView(true);
		Assert.assertEquals("[Zorblax, vert]", new Learned(k).known().toString());
		// ★ ends the word only when asked to; Backspace gives back what was typed.
		k.f.e.clear();
		write("zor★");
		eq("zorr");
		Store.prefs(k).edit().putString(Learned.TAKE, "star").commit();
		ShadowLooper.idleMainLooper();
		k.f.e.clear();
		write("zor★");
		eq("Zorblax");
		k.back();
		eq("zor");
		Store.prefs(k).edit().putString(Learned.TAKE, "space").commit();
		ShadowLooper.idleMainLooper();
		k.f.e.clear();
		write("zor vert ");
		eq("Zorblax vert ");
		// Codes, passwords and fields without learning teach nothing.
		k.f.e.clear();
		write("abc123 abc123 abc123 ");
		k.i.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;
		k.onStartInput(k.i, false);
		write("secretix secretix secretix ");
		k.i.inputType = InputType.TYPE_CLASS_TEXT;
		k.i.imeOptions |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		k.onStartInput(k.i, false);
		write("discret discret discret ");
		k.onFinishInputView(true);
		Assert.assertEquals(2, new Learned(k).known().size());
		new Learned(k).forget("Zorblax");
		Assert.assertEquals("[vert]", new Learned(k).known().toString());
		Learned.clear(k);
		Assert.assertEquals(0, new Learned(k).known().size());
	}

	void dressed(String when) throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		for (int i = 0; i < 9; i++) {
			Store.prefs(k).edit().putString("theme", Palette.THEMES[i]).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "theme_" + when + "_" + i);
		}
		for (String style : Dress.STYLES) {
			Store.prefs(k).edit().putString("theme", "system").putString("style", style).commit();
			ShadowLooper.idleMainLooper();
			v.shift = 0;
			lay();
			shot(fr, "style_" + when + "_" + style);
			for (int kind = 0; kind < 30; kind++) for (boolean on : new boolean[] { true, false })
				for (int at = 0; at < 5; at++) {
					Dress d = Dress.of(style, v.colors, kind, at / 4f, on);
					Assert.assertTrue(
						style + kind + on + at + " " + Palette.contrast(d.ink, d.fill),
						Palette.contrast(d.ink, d.fill) >= Palette.SIGN - .1
					);
				}
		}
		for (String sign : KeyboardView.WORD_SIGNS) {
			Store.prefs(k)
				.edit()
				.putString("style", Dress.STYLES[0])
				.putString("wordSign", sign)
				.putString("rowFold", "shift,star,space,back,word,delete,deleteword")
				.commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "sign_" + when + "_" + sign);
		}
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void dressedNight() throws Exception {
		dressed("night");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void dressedDay() throws Exception {
		dressed("day");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void forward() throws Exception {
		String on = Bottom.forward(Bottom.COMPACT, true);
		Assert.assertTrue(Bottom.forward(on) && !Bottom.forward(Bottom.COMPACT));
		Assert.assertEquals(Bottom.write(Bottom.parse(Bottom.COMPACT)), Bottom.forward(on, false));
		start(1170);
		Store.prefs(k).edit().putString("rowFold", on).putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		lay();
		even("forward");
		shot(fr, "forward");
		at(Board.DELETE_WORD, null);
		at(Board.LEFT, null);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void deadLayer() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		Store.choose(k, "ergol");
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		lay();
		Layout l = (Layout) g("layout");
		Assert.assertEquals("★", l.show(l.at("KeyO", 0)));
		shot(fr, "ergol");
		tap(0, "KeyO");
		Assert.assertEquals("1dk", v.dead);
		Assert.assertEquals("é", l.after(v.dead, "s"));
		Assert.assertNull(l.after(v.dead, "w"));
		shot(fr, "ergol_dead");
		tap(0, "KeyS");
		eq("é");
		Assert.assertNull(v.dead);
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void hands() throws Exception {
		start(1838);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		lay();
		Board b = (Board) g("board");
		int back = 0,
			enter = 0;
		for (Board.Key q : b.keys) {
			Assert.assertNotEquals(Board.TAB, q.kind);
			if (q.kind == Board.BACK) back++;
			if (q.kind == Board.ENTER) enter++;
			if (q.kind == Board.ARROW_UP || q.kind == Board.ARROW_DOWN) Assert.assertEquals(.5f, q.h, .01f);
		}
		Assert.assertEquals(1, back);
		Assert.assertEquals(1, enter);
		for (int kind : new int[] { Board.UNDO, Board.CUT, Board.COPY, Board.PASTE }) tap(kind, null);
		Store.prefs(k).edit().putString("shapeOpen", "iso").commit();
		ShadowLooper.idleMainLooper();
		lay();
		tap(Board.CAPS, null);
		Assert.assertEquals(2, v.shift);
		tap(Board.CAPS, null);
		Assert.assertEquals(0, v.shift);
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
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) reads(
			((ViewGroup) w).getChildAt(i),
			behind,
			where
		);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void pagesRead() throws Exception {
		start(1170);
		((Clips) f(k, "clips")).add("un texte");
		for (int i = 0; i < Palette.THEMES.length; i++) {
			Store.prefs(k).edit().putString("theme", Palette.THEMES[i]).commit();
			ShadowLooper.idleMainLooper();
			lay();
			for (int page = 0; page < 3; page++) {
				if (page == 0) k.clips();
				else if (page == 1) k.emojis();
				else k.list();
				lay();
				ShadowLooper.idleMainLooper();
				lay();
				if (i == 0) shot(fr, "page_" + page);
				reads(fr.getChildAt(2), v.colors.back, Palette.THEMES[i] + page);
				k.close();
			}
		}
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void chooser() throws Exception {
		start(1170);
		SharedPreferences p = Store.prefs(k);
		k.list();
		lay();
		Chooser c = (Chooser) fr.getChildAt(2);
		int all = c.listed().size();
		Assert.assertTrue(all > 800);
		Assert.assertEquals("ergopti", c.listed().get(0).id);
		k.close();
		p.edit().putInt("pickFilter", 1).putInt("pickOrder", 2).commit();
		k.list();
		lay();
		ShadowLooper.idleMainLooper();
		lay();
		c = (Chooser) fr.getChildAt(2);
		shot(fr, "chooser");
		Assert.assertTrue(c.listed().size() < all);
		Scores s = Scores.of(k);
		float last = Float.POSITIVE_INFINITY;
		for (Store.Item t : c.listed()) {
			Assert.assertEquals("fr", t.lang);
			float v = s.value(t.id, "fr", Scores.TOTAL);
			if (Float.isNaN(v)) continue;
			Assert.assertTrue(t.id, v <= last);
			last = v;
		}
		Assert.assertTrue(s.value("ergopti", "fr", Scores.TOTAL) > s.value("azerty", "fr", Scores.TOTAL));
		k.close();
		p.edit().putInt("pickFilter", 3).putInt("pickOrder", 3).commit();
		k.list();
		c = (Chooser) fr.getChildAt(2);
		Assert.assertTrue(c.listed().size() > 20);
		Assert.assertTrue(s.value(c.listed().get(0).id, "", 1) <= s.value(c.listed().get(1).id, "", 1));
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void barWhileTyping() throws Exception {
		start(1170);
		Store.prefs(k).edit().putString(KeyboardView.TIP_PLACE, "left").commit();
		chars("bjr");
		shot(fr, "bar_typing");
		Assert.assertTrue(((RectF) g("nameBox")).isEmpty());
		RectF first = (RectF) ((java.util.List) g("tipBoxes")).get(0);
		Assert.assertTrue(first.left < 60 * 3);
		RectF more = (RectF) g("moreBox");
		ev(0, more.centerX(), more.centerY());
		ev(1, more.centerX(), more.centerY());
		shot(fr, "bar_more");
		Assert.assertFalse(((RectF) g("nameBox")).isEmpty());
		Assert.assertFalse(((java.util.List) g("toolBoxes")).isEmpty());
		k.value("★");
		shot(fr, "x");
		eq("bonjour");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void layers() throws Exception {
		start(1170);
		// The capital of a sentence came by itself: Backspace stays Backspace.
		k.value("a");
		k.value(".");
		k.value(" ");
		Assert.assertEquals(1, v.shift);
		tap(Board.BACK, null);
		eq("a.");

		SharedPreferences p = Store.prefs(k);
		p.edit().putBoolean("caps", false).commit();
		ShadowLooper.idleMainLooper();
		lay();
		k.f.e.replace(0, k.f.e.length(), "un deux trois");
		Selection.setSelection(k.f.e, 2);
		v.shift = 0;
		tap(Board.SHIFT, null);
		shot(fr, "layer_shift");
		tap(Board.BACK, null);
		tap(Board.BACK, null);
		eq("uneux trois");
		Assert.assertEquals("the layer waits for a letter", 1, v.shift);
		tap(Board.WORD, null);
		eq("un trois");
		tap(0, "KeyA");
		Assert.assertEquals(0, v.shift);
		Assert.assertTrue(Character.isUpperCase(k.f.e.charAt(2)));
		tap(Board.BACK, null);
		eq("un trois");

		// Locked, Backspace corrects what is typed in capitals, unless the user wants the layer there too.
		v.shift = 2;
		tap(Board.BACK, null);
		eq("u trois");
		p.edit().putBoolean(Layers.LOCKED, true).commit();
		tap(Board.BACK, null);
		eq("utrois");
		Assert.assertEquals(2, v.shift);

		// A key of the user's own choice, then none at all.
		v.shift = 0;
		p.edit().putString(Layers.key(Layers.SHIFT, "back"), "text=!").commit();
		tap(Board.SHIFT, null);
		tap(Board.BACK, null);
		eq("u!trois");
		Assert.assertEquals(0, v.shift);
		p.edit().putString(Layers.key(Layers.SHIFT, "back"), Gestes.NONE).commit();
		tap(Board.SHIFT, null);
		tap(Board.BACK, null);
		eq("utrois");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void layersOpen() throws Exception {
		start(1838);
		SharedPreferences p = Store.prefs(k);
		p.edit().putBoolean("caps", false).putString("rowOpen", Bottom.WIDE).commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		lay();
		tap(Board.SHIFT, null);
		shot(fr, "layer_shift_open");
		tap(Board.SHIFT, null);
		v.shift = 0;
		tap(Board.ALT, null);
		shot(fr, "layer_alt_open");
	}

	@Test
	public void layerActions() {
		for (String[] q : Layers.KEYS) {
			Assert.assertTrue(q[0], Bottom.has(q[0]));
			for (int i = 1; i < q.length; i++) Assert.assertTrue(q[i], java.util.Arrays.asList(Gestes.IDS).contains(q[i]));
		}
		Assert.assertEquals(Gestes.IDS.length, Gestes.NAMES.length);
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

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void correction() throws Exception {
		start(1170);
		SharedPreferences p = Store.prefs(k);
		p.edit().putBoolean("caps", false).commit();
		ready();
		Assert.assertEquals("la maison ", after("la maisno "));
		Assert.assertEquals("la maison, ", after("la maisno, "));
		Assert.assertEquals("Bonjour ", after("Bonjuor "));
		Assert.assertEquals("l’appeler ", after("l’apeler "));
		// Real words, English ones, names, codes and addresses stay.
		for (String s : new String[] {
			"la maison ",
			"the ",
			"avec Maisno ",
			"x.maisno ",
			"maisno2 ",
			"chein ",
			"bonj ",
			"cœur ",
		})
			Assert.assertEquals(s, after(s));

		Assert.assertEquals("cœur ", after("cœru "));

		// The bar shows what Space will write, then a way to keep what was typed.
		after("la maisno");
		Assert.assertEquals("maison", v.tips.get(0).label);
		Assert.assertTrue(v.tips.get(0).sure);
		Assert.assertEquals("« maisno »", v.tips.get(1).label);
		lay();
		shot(fr, "correction");
		v.tips.get(1).run();
		eq("la maisno ");
		Assert.assertEquals("la maisno ", after("la maisno "));

		// Backspace gives back what was typed, and the word is then left alone.
		after("un bonjuor ");
		eq("un bonjour ");
		k.back();
		eq("un bonjuor ");
		Assert.assertEquals("un bonjuor ", after("un bonjuor "));

		// The words before settle a doubt; without them it is only offered.
		Assert.assertEquals("un chien ", after("un chein "));
		after("chein");
		Assert.assertTrue(bar(), bar().contains(":chien;"));
		Assert.assertFalse(v.tips.get(0).sure);

		p.edit().putString(Clavier.CORRECT, "offer").commit();
		Assert.assertEquals("recevior ", after("recevior "));
		after("recevior");
		Assert.assertTrue(bar(), bar().contains(":recevoir;"));
		p.edit().putString(Clavier.CORRECT, "off").commit();
		after("recevior");
		Assert.assertFalse(bar(), bar().contains(":recevoir;"));
		p.edit().remove(Clavier.CORRECT).commit();

		// A layout for a language without a dictionary, and a field that asks for no correction.
		k.i.inputType |= InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
		k.onStartInput(k.i, false);
		Assert.assertEquals("recevior ", after("recevior "));
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void neighbours() throws Exception {
		start(1170);
		Store.choose(k, "azerty");
		ShadowLooper.idleMainLooper();
		lay();
		ergopti.dictionary.KeyNeighbours n = new ergopti.dictionary.KeyNeighbours(v.neighbours());
		Assert.assertTrue(n.touching('e', 'z') && n.touching('e', 'r') && !n.touching('e', 'p'));
		Assert.assertTrue(n.besideSpace('b'));
	}

	/** A word typed without its accents gets them from Space, in the language of the sentence. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void accents() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ready();
		for (String[] g : new String[][] {
			{ "Ma regle ", "Ma règle " },
			{ "il a concu ", "il a conçu " },
			{ "voila ", "voilà " },
			{ "je vais au cafe ", "je vais au café " },
			{ "la meme ", "la même " },
			{ "I went to the cafe ", "I went to the cafe " },
			{ "see you tomorow ", "see you tomorrow " },
			{ "il parle ", "il parle " },
		})
			Assert.assertEquals(g[1], after(g[0]));
		after("Ma regle");
		Assert.assertEquals("règle", v.tips.get(0).label);
		Assert.assertTrue(v.tips.get(0).sure);
		// Learned bare while nothing corrected it: still a word without its accents, until the user takes it back.
		Store.prefs(k).edit().putString(Clavier.CORRECT, "offer").commit();
		for (int i = 0; i < 3; i++) after("Ma regle ");
		Store.prefs(k).edit().remove(Clavier.CORRECT).commit();
		Assert.assertEquals("Ma règle ", after("Ma regle "));
		k.back();
		eq("Ma regle ");
		k.onStartInput(k.i, false);
		Assert.assertEquals("Ma regle ", after("Ma regle "));
	}

	/** Undo goes back word by word, whatever changed the text, and redo goes forth again. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void undo() throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.putBoolean("caps", false)
			.commit();
		after("un deux trois");
		k.word();
		k.word();
		eq("un ");
		k.tool(0);
		eq("un deux trois");
		k.tool(0);
		eq("un deux ");
		k.tool(0);
		eq("un ");
		k.act("redo");
		k.act("redo");
		eq("un deux trois");
		k.act("redo");
		eq("un ");
		k.act("redo");
		eq("un ");
		k.tool(0);
		eq("un deux trois");
		// A change after an undo leaves nothing to redo.
		k.value("x");
		k.act("redo");
		eq("un deux troisx");
		// Only what differs is written again, and the cursor is where it was.
		Selection.setSelection(k.f.e, 3);
		k.move(0);
		k.value("y");
		eq("un ydeux troisx");
		k.tool(0);
		eq("un deux troisx");
		Assert.assertEquals(3, Selection.getSelectionEnd(k.f.e));
		// Another field, or one that tells nothing.
		k.onStartInput(k.i, false);
		k.tool(0);
		eq("un deux troisx");
		k.f.mute = true;
		k.value("z");
		k.tool(0);
		eq("un zdeux troisx");
	}

	/** Around the cursor: the word, then its sentence, then everything. */
	@Test
	public void selection() {
		String t = "Un essai. Deux mots ici ! Fin\nAutre ligne";
		int[] r = { 12, 12 };
		for (String want : new String[] { "Deux", "Deux mots ici !", t }) {
			r = Words.grow(t, r[0], r[1]);
			Assert.assertEquals(want, t.substring(r[0], r[1]));
		}
		r = Words.grow(t, t.length(), t.length());
		Assert.assertEquals("ligne", t.substring(r[0], r[1]));
		r = Words.grow(t, r[0], r[1]);
		Assert.assertEquals("Autre ligne", t.substring(r[0], r[1]));
		Assert.assertArrayEquals(new int[] { 0, 0 }, Words.grow("", 0, 0));
	}

	/** Every drawing of the AltGr key. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void altGrSigns() throws Exception {
		start(1170);
		tap(Board.ALT, null);
		shot(fr, "altgr_layer");
		tap(Board.ALT, null);
		for (String s : KeyboardView.THIRDS) {
			Store.prefs(k).edit().putString("third", s).commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "altgr_" + java.util.Arrays.asList(KeyboardView.THIRDS).indexOf(s));
		}
	}

	/** « ⍽? » : the space that no line breaks at is written with its sign. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void noBreakSpace() throws Exception {
		start(1170);
		Layout l = (Layout) g("layout");
		Assert.assertEquals(Layout.NO_BREAK + "?", l.show("\u202f?"));
		Assert.assertEquals(Layout.NO_BREAK + "!", l.show("\u00a0!"));
		Assert.assertEquals(String.valueOf(Layout.NO_BREAK), l.show("\u00a0"));
		Assert.assertEquals("a", l.show("a"));
		tap(2, null);
		shot(fr, "shift_layer");
	}

	/** The languages of the phone and English, until the user chooses. */
	@Test
	public void languages() throws Exception {
		start(1170);
		Assert.assertTrue(Predictor.uses(k, "fr") && Predictor.uses(k, "en"));
		Store.prefs(k)
			.edit()
			.putBoolean(Predictor.LANGUAGE + "fr", false)
			.commit();
		Assert.assertFalse(Predictor.uses(k, "fr"));
		org.robolectric.RuntimeEnvironment.setQualifiers("+de");
		Assert.assertFalse(Predictor.usual(org.robolectric.RuntimeEnvironment.getApplication(), "fr"));
		Assert.assertTrue(Predictor.usual(org.robolectric.RuntimeEnvironment.getApplication(), "en"));
	}

	/** « qu » by itself, on every layout, from the shared hotstrings; its family stays off. */
	@Test
	public void quByItself() throws Exception {
		start(1170);
		chars("qe qi qo ,a");
		eq("que qui quo ,a");
		chars(" que");
		eq("que qui quo ,a que");
		Store.prefs(k).edit().putBoolean("family_distances_reduction.qu", false).commit();
		ShadowLooper.idleMainLooper();
		chars(" qa");
		eq("que qui quo ,a que qa");
	}

	/** The picture of the keyboard, once asked for, leaves while the real one is open. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void onePicture() throws Exception {
		Store.prefs(org.robolectric.RuntimeEnvironment.getApplication()).edit().putBoolean(Reglages.PREVIEW, true).commit();
		Reglages a = page();
		a.show(Reglages.SHAPE);
		java.lang.reflect.Field f = Reglages.class.getDeclaredField("frame");
		f.setAccessible(true);
		View picture = (View) f.get(a),
			root = (View) picture.getParent();
		Assert.assertEquals(View.VISIBLE, picture.getVisibility());
		for (boolean open : new boolean[] { true, false }) {
			root.dispatchApplyWindowInsets(
				new android.view.WindowInsets.Builder().setVisible(android.view.WindowInsets.Type.ime(), open).build()
			);
			Assert.assertEquals(open ? View.GONE : View.VISIBLE, picture.getVisibility());
			a.show(Reglages.SHAPE);
			Assert.assertEquals(open ? View.GONE : View.VISIBLE, picture.getVisibility());
		}
	}

	/** The open keyboard erases and moves from its center; the last row gives the place to emojis and dictation. */
	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void centerErases() throws Exception {
		start(1838);
		shot(fr, "center_default");
		for (int kind : new int[] { Board.BACK, Board.WORD, Board.WORD_LEFT, Board.WORD_RIGHT, Board.EMOJI, Board.VOICE })
			at(kind, null);
		int backs = 0;
		for (Board.Key q : ((Board) g("board")).keys) if (q.kind == Board.BACK) backs++;
		Assert.assertEquals(1, backs);
		// Without them in the center, Backspace comes back to the last row.
		Store.prefs(k).edit().putString("centerOpen", "").commit();
		ShadowLooper.idleMainLooper();
		lay();
		at(Board.BACK, null);
		at(Board.WORD, null);
	}

	/** The dictation key asks for the microphone itself, then listens as soon as it is allowed. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void microAsked() throws Exception {
		start(1170);
		org.robolectric.shadows.ShadowApplication app = Shadows.shadowOf(
			(android.app.Application) RuntimeEnvironment.getApplication()
		);
		k.voice();
		android.content.Intent i = app.getNextStartedActivity();
		Assert.assertEquals(Micro.class.getName(), i.getComponent().getClassName());
		Micro m = Robolectric.buildActivity(Micro.class).setup().get();
		Assert.assertEquals(Dictee.PERMISSION, Shadows.shadowOf(m).getLastRequestedPermission().requestedPermissions[0]);
		// Refused for good, Android does not even ask: its own page of the application opens.
		m.onRequestPermissionsResult(1, new String[] { Dictee.PERMISSION }, new int[] { -1 });
		Assert.assertTrue(m.isFinishing());
		Assert.assertEquals(
			android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
			Shadows.shadowOf(m).getNextStartedActivity().getAction()
		);

		app.grantPermissions(Dictee.PERMISSION);
		k.onStartInputView(k.i, false);
		Assert.assertTrue(bar(), v.listening || bar().contains("Aucune dictée"));
		if (!v.listening) {
			v.tips.get(0).run();
			Assert.assertEquals(Reglages.VOICE, app.getNextStartedActivity().getIntExtra(Reglages.PAGE, -1));
		}
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void corners() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		v.shift = 0;
		Bitmap[] drawn = new Bitmap[3];
		for (int i = 0; i < drawn.length; i++) {
			Store.prefs(k)
				.edit()
				.putBoolean(KeyboardView.CORNER_ALT, i > 0)
				.putBoolean(KeyboardView.CORNER_BOTH, i > 1)
				.commit();
			ShadowLooper.idleMainLooper();
			lay();
			shot(fr, "corners_" + i);
			drawn[i] = Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888);
			v.draw(new Canvas(drawn[i]));
		}
		Assert.assertFalse(drawn[0].sameAs(drawn[1]));
		Assert.assertFalse(drawn[1].sameAs(drawn[2]));
	}

	/**
	 * The digits: over the whole width on a phone, in the columns of the letters between two halves, with the key the
	 * layout has at the right of 0; and one key wide each beside a key the user asks for.
	 */
	private void digitsFit(String w) throws Exception {
		Board b = (Board) g("board");
		float end = 0,
			zero = 0;
		for (Board.Key q : b.keys) {
			end = Math.max(end, q.x + q.w);
			if ("0".equals(q.code)) zero = q.x + q.w;
		}
		v.shift = 0;
		tap(Board.CHAR, "Minus");
		eq("%");
		Assert.assertEquals(w, end - 1, zero, .001f);
		shot(fr, "digits_wide_" + w);
		Store.prefs(k)
			.edit()
			.putString("zero" + Mode.now(Store.prefs(k), w.equals("open")).key, "undo,redo")
			.commit();
		ShadowLooper.idleMainLooper();
		lay();
		b = (Board) g("board");
		float undo = -1,
			last = -1;
		for (Board.Key q : b.keys) {
			if (q.kind == Board.UNDO && q.y == 0) undo = Math.max(undo, q.x);
			if (q.kind == Board.TEXT && q.code.matches("[0-9]")) {
				Assert.assertEquals(w + q.code, 1, q.w, .001f);
				if (q.code.equals("0")) last = q.x;
			}
		}
		Assert.assertEquals(w, last + 1, undo, .001f);
		shot(fr, "digits_" + w);
	}

	private Board.Key at(String code) throws Exception {
		for (Board.Key q : ((Board) g("board")).keys) if (code.equals(q.code)) return q;
		return null;
	}

	private void set(String... pairs) {
		android.content.SharedPreferences.Editor e = Store.prefs(k).edit();
		for (int i = 0; i < pairs.length; i += 2) e.putString(pairs[i], pairs[i + 1]);
		e.commit();
		ShadowLooper.idleMainLooper();
		lay();
	}

	/** Whatever columns are added, each digit stays right over its letter. */
	private void columns(String key, String name) throws Exception {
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

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void columnsFolded() throws Exception {
		start(1170);
		shot(fr, "columns_usual");
		columns("Fold", "columns_folded");
	}

	/** A wide screen follows the narrow one until it makes its own choice. */
	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void columnsOpen() throws Exception {
		start(1838);
		android.content.SharedPreferences p = Store.prefs(k);
		set("zeroFold", "undo,redo", "beyondFold", Board.AS_KEYBOARD, "middleFold", "hide");
		Assert.assertEquals("undo,redo", Mode.SPLIT.zero(p));
		Assert.assertEquals(Board.AS_KEYBOARD, Mode.WHOLE.beyond(p));
		Assert.assertEquals("hide", Mode.SPLIT.middle(p));
		set("zeroOpen", Mode.ZEROS[1], "beyondOpen", "");
		Assert.assertEquals(Mode.ZEROS[1], Mode.SPLIT.zero(p));
		Assert.assertEquals("", Mode.SPLIT.beyond(p));
		Assert.assertEquals("undo,redo", Mode.WHOLE.zero(p));
		set("zeroOpen", Mode.AS_NARROW);
		Assert.assertEquals("undo,redo", Mode.SPLIT.zero(p));
		p.edit().putBoolean("digitsFold", false).commit();
		Assert.assertFalse(Mode.SPLIT.digits(p));
		p.edit().putBoolean("digitsOpen", true).commit();
		Assert.assertTrue(Mode.SPLIT.digits(p));
		p.edit().clear().commit();
		columns("Open", "columns_open");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void digitsOpen() throws Exception {
		start(1838);
		digitsFit("open");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void digitsFolded() throws Exception {
		start(1170);
		digitsFit("folded");
	}

	/** Without a picture behind them the keys are whole, whatever an earlier picture left in the settings. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void wholeKeys() throws Exception {
		start(1170);
		Store.prefs(k).edit().putInt("solid", 40).commit();
		ShadowLooper.idleMainLooper();
		lay();
		Assert.assertEquals(255, g("solid"));
		float[] p = at(Board.STAR, null);
		for (String back : new String[] { "", "image" }) {
			Store.prefs(k).edit().putString("back", back).commit();
			ShadowLooper.idleMainLooper();
			lay();
			Bitmap b = Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888);
			v.draw(new Canvas(b));
			Assert.assertEquals(
				Dress.star(Dress.STARS[0], Dress.STYLES[0], v.colors).fill,
				b.getPixel((int) p[0] - 50, (int) p[1] + 40)
			);
		}
	}

	/** The next words follow the sentence, and nothing takes the place of the buttons before the first word. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void nextWords() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ready();
		Assert.assertEquals("", bar());
		after("je ne sais ");
		Assert.assertTrue(bar(), bar().contains(":pas;"));
		lay();
		shot(fr, "next_words");
		v.tips.get(0).run();
		eq("je ne sais pas ");
		after("j'ai mal au cœ");
		Assert.assertFalse(bar(), bar().contains(":cours;") || bar().contains(":ce;"));
		Store.prefs(k).edit().putBoolean(Learned.NEXT, false).commit();
		after("je ne sais ");
		Assert.assertEquals("", bar());
	}

	/** Sentences typed with fingers that miss the center of the keys: the areas follow the letters expected. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void missedTouches() throws Exception {
		start(1170);
		SharedPreferences p = Store.prefs(k);
		String[] said = {
			"je voudrais savoir si tu viens demain soir avec nous",
			"nous avons pris le train pour aller voir la mer",
			"il faut que je te parle de quelque chose",
			"elle a perdu ses clés dans la rue hier matin",
			"merci pour ton message je te rappelle plus tard",
			"on se retrouve devant la gare vers midi",
		};
		float[] wrong = new float[3];
		for (int way = 0; way < wrong.length; way++) {
			p.edit()
				.putBoolean("caps", false)
				.putInt("reach", way == 0 ? 0 : KeyboardView.REACH)
				.putString(Clavier.CORRECT, way == 2 ? "auto" : "off")
				.commit();
			ready();
			java.util.Random random = new java.util.Random(7);
			int all = 0,
				bad = 0;
			for (String s : said) {
				k.f.e.clear();
				k.onStartInput(k.i, false);
				k.onStartInputView(k.i, false);
				v.shift = 0;
				float unit = (float) g("unit");
				for (char x : (s + " ").toCharArray()) {
					float[] at = letterAt(x);
					float dx = x == ' ' ? 0 : (float) random.nextGaussian() * .3f * unit,
						dy = x == ' ' ? 0 : (float) random.nextGaussian() * .3f * unit;
					ev(0, at[0] + dx, at[1] + dy);
					ev(1, at[0] + dx, at[1] + dy);
				}
				all += s.length();
				bad += distance(s, k.f.e.toString().trim());
			}
			wrong[way] = (100f * bad) / all;
		}
		System.out.println("KeyboardTest letters wrong: " + java.util.Arrays.toString(wrong) + " %");
		Assert.assertTrue(wrong[1] < wrong[0] / 2);
		Assert.assertTrue(wrong[2] <= wrong[1]);
	}

	private float[] letterAt(char x) throws Exception {
		if (x == ' ') return at(Board.SPACE, null);
		Layout l = (Layout) g("layout");
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == Board.CHAR && String.valueOf(x).equals(l.at(q.code, 0))) return at(q.kind, q.code);
		throw new IllegalArgumentException("no key for " + x);
	}

	/** The letters to add, remove or change between two texts. */
	private static int distance(String a, String b) {
		int[] row = new int[b.length() + 1];
		for (int j = 0; j < row.length; j++) row[j] = j;
		for (int i = 1; i <= a.length(); i++) {
			int corner = row[0];
			row[0] = i;
			for (int j = 1; j < row.length; j++) {
				int up = row[j];
				row[j] = Math.min(Math.min(row[j], row[j - 1]) + 1, corner + (a.charAt(i - 1) == b.charAt(j - 1) ? 0 : 1));
				corner = up;
			}
		}
		return row[b.length()];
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
		l.words(Store.asset(k, "emoji-words.txt"));
		return l;
	}

	String first(Emoji.Catalog l, String typed) {
		List<Emoji> f = l.find(typed, new EmojiUses(Store.prefs(k)));
		return f.isEmpty() ? null : f.get(0).text;
	}

	@Test
	public void emojiList() throws Exception {
		start(1170);
		Emoji.Catalog l = everything();
		int emojis = 0,
			tones = 0;
		for (Emoji.Group g : l.groups)
			for (Emoji e : g.emojis) {
				emojis++;
				tones += Math.max(0, l.tones(e).size() - 1);
			}
		Assert.assertEquals("fully-qualified emojis of Unicode 18.0", 3963, emojis + tones);
		Assert.assertEquals(9, l.groups.size());
		for (String s : EmojiUses.USUAL.split(" ")) Assert.assertNotNull(s, l.get(s));
		Assert.assertEquals("pouce vers le haut, peau foncée", l.get("👍").named("👍🏿"));
		Assert.assertEquals(26, l.tones(l.get("👫")).size());
		Assert.assertTrue(l.tones(l.get("❤️")).isEmpty());
	}

	@Test
	public void emojiSearch() throws Exception {
		start(1170);
		Emoji.Catalog l = everything();
		for (String s : new String[] {
			"cœur",
			"COEUR",
			" heart",
			"Herz",
			"corazón",
			"corazon",
			"cuore",
			"coração",
			"hart",
		})
			Assert.assertEquals(s, "❤️", first(l, s));
		Assert.assertEquals("🔥", first(l, "feu"));
		Assert.assertEquals("🇫🇷", first(l, "drapeau fra"));
		Assert.assertEquals("🪋", first(l, "météorite"));
		Assert.assertEquals("a synonym", "😂", first(l, "lol"));
		Assert.assertNull(first(l, "heart zzz"));
		Assert.assertNull(first(l, " !"));
		EmojiUses u = new EmojiUses(Store.prefs(k));
		u.use("💙");
		Assert.assertEquals("the one used comes first", "💙", first(l, "cœur"));
		u.use("🫀");
		u.use("🫀");
		Assert.assertEquals("a whole word goes before the start of one", "💙", first(l, "blue heart"));
	}

	@Test
	public void emojiUses() throws Exception {
		start(1170);
		Emoji.Catalog l = everything();
		EmojiUses u = new EmojiUses(Store.prefs(k));
		Assert.assertEquals("😂", u.most(l, 24).get(0).text);
		Assert.assertEquals(24, u.most(l, 24).size());
		double now = System.currentTimeMillis() / 86400000.0;
		for (int i = 0; i < 3; i++) u.use("🦊", now - 28);
		u.use("🐙", now);
		Assert.assertEquals(.75, u.score("🦊", now), 1e-9);
		u = new EmojiUses(Store.prefs(k));
		List<Emoji> m = u.most(l, 24);
		Assert.assertEquals("three uses of a month ago weigh less than one of today", "🐙", m.get(0).text);
		Assert.assertEquals("🦊", m.get(1).text);
		Assert.assertEquals("😂", m.get(2).text);
		int n = 0;
		for (Emoji e : l.groups.get(1).emojis) if (n++ < 150) u.use(e.text, now);
		Assert.assertEquals(100, Store.prefs(k).getString(EmojiUses.COUNTS, "").split(";").length);
	}

	void picks(String name, int columns) throws Exception {
		Emojis p = picker();
		shot(fr, name);
		Assert.assertEquals("the page covers the keys", v.getHeight(), p.getHeight());
		List<EmojiRows.Cell> c = cells(p);
		Assert.assertEquals("😂", c.get(0).getText().toString());
		int same = 0;
		for (EmojiRows.Cell x : c) {
			if (x.getParent() == c.get(0).getParent()) same++;
			Assert.assertTrue(x.getWidth() >= 44 * k.getResources().getDisplayMetrics().density);
		}
		Assert.assertEquals(columns, same);
		c.get(0).performClick();
		eq("😂");
		named(p, "Effacer dans le texte").performClick();
		eq("");
		View flags = named(p, "Drapeaux");
		flags.performClick();
		settle();
		Assert.assertTrue(flags.isSelected());
		Assert.assertFalse(named(p, "Les plus utilisés").isSelected());
		shot(fr, name + "_flags");
		named(p, "Rechercher un emoji").performClick();
		settle();
		Assert.assertEquals(
			"the keys stay under the search",
			v.getHeight(),
			fr.getHeight() - p.getHeight() + (int) (float) g("bar")
		);
		type("coeur");
		eq("");
		settle();
		Assert.assertEquals("❤️", cells(p).get(0).getText().toString());
		shot(fr, name + "_search");
		reads(p, v.colors.back, name);
		k.enter();
		eq("❤️");
		k.back();
		Assert.assertNotNull(named(p, "Rechercher un emoji : coeu"));
		eq("❤️");
		k.word();
		Assert.assertNotNull(named(p, "Rechercher un emoji"));
		type("zzzz");
		settle();
		Assert.assertTrue(cells(p).isEmpty());
		shot(fr, name + "_none");
		named(p, "Fermer la recherche").performClick();
		settle();
		Assert.assertEquals(v.getHeight(), fr.getHeight());
		named(p, "Retour aux lettres").performClick();
		settle();
		Assert.assertEquals(2, fr.getChildCount());
		k.value("a");
		Assert.assertTrue(k.f.e.toString().endsWith("a"));
	}

	/** The letters as the keys give them. */
	void type(String s) {
		for (String c : s.split("")) k.value(c);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void emojiPhone() throws Exception {
		start(1170);
		Store.prefs(k).edit().putString("theme", "light").commit();
		settle();
		picks("emoji_phone", 8);
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void emojiUnfolded() throws Exception {
		start(1838);
		picks("emoji_unfolded", 12);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void emojiTones() throws Exception {
		start(1170);
		Emojis p = picker();
		EmojiRows.Cell thumb = null;
		for (EmojiRows.Cell c : cells(p)) if (c.emoji.text.equals("👍")) thumb = c;
		Assert.assertTrue(thumb.performLongClick());
		settle();
		shot(fr, "emoji_tones");
		named(p, "pouce vers le haut, peau mate").performClick();
		eq("👍🏾");
		settle();
		Assert.assertNull(named(p, "Fermer les couleurs de peau"));
		Assert.assertEquals("the choice is kept", "👍🏾", thumb.getText().toString());
		k.close();
		p = picker();
		Assert.assertEquals("and the emoji is now the most used", "👍🏾", cells(p).get(0).getText().toString());
		for (EmojiRows.Cell c : cells(p)) if (c.emoji.text.equals("❤️")) Assert.assertFalse(c.isLongClickable());
	}

	@Test
	public void emojiPrivate() throws Exception {
		start(1170);
		k.i.imeOptions |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		k.onStartInput(k.i, false);
		cells(picker()).get(3).performClick();
		Assert.assertFalse(k.f.e.toString().isEmpty());
		Assert.assertEquals("", Store.prefs(k).getString(EmojiUses.COUNTS, ""));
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

	/** Some days of use, the last copy first. */
	Clips history() throws Exception {
		org.robolectric.Shadows.shadowOf(k.getPackageManager()).installPackage(courier());
		Clips c = (Clips) f(k, "clips");
		copied(c, "Rendez-vous à la gare de Lyon, voie 14, le train part à dix heures.", 4, 9, "org.sms", "Messages");
		copied(c, "#ff7a59", 3, 16, "org.dessin", "Dessin");
		copied(c, "contact@example.org", 1, 18, "org.mail", "Courrier");
		copied(c, "Dossier 482 913", 1, 11, "org.sms", "Messages");
		copied(c, "https://ergopti.fr/telechargements", 0, 0, "org.web", "Navigateur");
		copied(
			c,
			"Liste des courses : pâtes, œufs, café, beurre doux, pommes, farine, levure et chocolat noir pour le gâteau.",
			0,
			0,
			"org.notes",
			"Notes"
		);
		c.all.get(0).at++;
		c.all.get(5).pinned = true;
		c.save();
		return c;
	}

	android.content.pm.PackageInfo courier() {
		android.content.pm.PackageInfo p = new android.content.pm.PackageInfo();
		p.packageName = "org.mail";
		p.applicationInfo = new android.content.pm.ApplicationInfo();
		p.applicationInfo.packageName = "org.mail";
		p.applicationInfo.nonLocalizedLabel = "Courrier";
		return p;
	}

	ClipPage clipPage() {
		k.clips();
		settle();
		return (ClipPage) fr.getChildAt(2);
	}

	void clipStyles(String where) throws Exception {
		Clips c = history();
		File shot = new File(k.getCacheDir(), "capture.png");
		Bitmap b = Bitmap.createBitmap(540, 1170, Bitmap.Config.ARGB_8888);
		new Canvas(b).drawPaint(gradient());
		try (FileOutputStream o = new FileOutputStream(shot)) {
			b.compress(Bitmap.CompressFormat.PNG, 100, o);
		}
		c.add(shot, "image/png");
		for (int i = 0; i < ClipPage.STYLES.length; i++) {
			Store.prefs(k).edit().putString(ClipPage.STYLE, ClipPage.STYLES[i]).commit();
			ClipPage p = clipPage();
			shot(fr, "clips_" + where + "_" + ClipPage.STYLES[i]);
			reads(p, v.colors.back, where + i);
			for (ClipCell x : clipCells(p))
				Assert.assertTrue(x.getHeight() >= 44 * k.getResources().getDisplayMetrics().density);
			Assert.assertEquals(i == 2, titles(p).contains("Épinglés"));
			Assert.assertTrue(clipCells(p).get(0).getContentDescription().toString().startsWith("Rendez-vous"));
			Assert.assertEquals(i == 2, titles(p).contains("Aujourd’hui"));
			k.close();
		}
	}

	/** The titles of the list, not the filters above it. */
	String titles(View w) {
		if (w instanceof HorizontalScrollView || w instanceof ClipCell) return "";
		if (w instanceof TextView) return ((TextView) w).getText() + ";";
		String s = "";
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) s += titles(
			((ViewGroup) w).getChildAt(i)
		);
		return s;
	}

	Paint gradient() {
		Paint p = new Paint();
		p.setShader(new LinearGradient(0, 0, 540, 1170, v.colors.accent, v.colors.deep, Shader.TileMode.CLAMP));
		return p;
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void clipsPhone() throws Exception {
		start(1170);
		Store.prefs(k).edit().putString("theme", "light").commit();
		settle();
		clipStyles("phone");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void clipsUnfolded() throws Exception {
		start(1838);
		clipStyles("unfolded");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void clipsFound() throws Exception {
		start(1170);
		history();
		ClipPage p = clipPage();
		press(p, "Hier");
		Assert.assertEquals(2, clipCells(p).size());
		press(p, "11 h");
		shot(fr, "clips_filters");
		Assert.assertEquals(1, clipCells(p).size());
		Assert.assertTrue(clipCells(p).get(0).getContentDescription().toString().startsWith("Dossier 482 913, Hier 11:25"));
		press(p, "11 h");
		press(p, "Courrier");
		Assert.assertEquals(1, clipCells(p).size());
		press(p, "Hier");
		press(p, "Courrier");
		Assert.assertEquals(6, kept(p));
		press(p, "7 jours");
		Assert.assertEquals(6, kept(p));
		press(p, "Date…");
		shot(fr, "clips_dates");
		String day = ClipTimes.day(ClipFilter.midnight(System.currentTimeMillis(), -3));
		press(p, day + " · 1 copie");
		Assert.assertEquals("Couleur : #ff7a59", clipCells(p).get(0).getContentDescription().toString().substring(0, 17));
		press(p, day);
		named(p, "Rechercher une copie").performClick();
		settle();
		type("OEUFS cafe");
		eq("");
		settle();
		shot(fr, "clips_search");
		Assert.assertEquals(1, clipCells(p).size());
		k.word();
		k.word();
		type("lien");
		settle();
		Assert.assertEquals(1, clipCells(p).size());
		type("zz");
		settle();
		Assert.assertNotNull(says(p, "Aucune copie ne correspond à cette recherche."));
		k.back();
		k.back();
		k.enter();
		eq("https://ergopti.fr/telechargements");
		Assert.assertEquals(2, fr.getChildCount());
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void clipsActions() throws Exception {
		start(1170);
		Clips c = history();
		ClipPage p = clipPage();
		clipCells(p).get(1).performLongClick();
		settle();
		shot(fr, "clips_actions");
		press(p, "Modifier");
		type("!");
		k.enter();
		type("x");
		settle();
		shot(fr, "clips_edit");
		eq("");
		press(p, "Enregistrer");
		Assert.assertTrue(c.all.get(0).text.endsWith("gâteau.!\nx"));
		press(p, "Annuler");
		Assert.assertTrue(c.all.get(0).text.endsWith("gâteau."));
		// A swipe to the left deletes, one to the right pins, a short one does nothing.
		swipe(clipCells(p).get(1), -.2f);
		Assert.assertEquals(6, c.all.size());
		swipe(clipCells(p).get(1), -.6f);
		Assert.assertEquals(5, c.all.size());
		shot(fr, "clips_undo");
		press(p, "Annuler");
		Assert.assertEquals(6, c.all.size());
		Assert.assertTrue("back at its place", c.all.get(0).text.startsWith("Liste"));
		swipe(clipCells(p).get(1), .6f);
		Assert.assertTrue(c.all.get(0).pinned);
		named(p, "Présentation").performClick();
		settle();
		press(p, "Tout effacer sauf les épinglés");
		Assert.assertEquals(2, c.all.size());
		press(p, "Annuler");
		Assert.assertEquals(6, new Clips(k, k).all.size());
		clipCells(p).get(0).performLongClick();
		settle();
		press(p, "Partager");
		Intent i = org.robolectric.Shadows.shadowOf(k).getNextStartedActivity();
		Intent sent = i.getParcelableExtra(Intent.EXTRA_INTENT);
		Assert.assertEquals(Intent.ACTION_SEND, sent.getAction());
		Assert.assertEquals(c.all.get(0).text, sent.getStringExtra(Intent.EXTRA_TEXT));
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

	@Test
	public void clipsPrivate() throws Exception {
		start(1170);
		Clips c = (Clips) f(k, "clips");
		int type = k.i.inputType;
		k.i.packageName = "org.bank";
		k.i.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;
		k.onStartInput(k.i, false);
		c.add("hunter2");
		Assert.assertTrue("nothing comes from a password field", c.all.isEmpty());
		k.i.inputType = type;
		k.onFinishInput();
		c.add("ailleurs");
		Assert.assertEquals("copied outside of any field", "", c.all.get(0).app);
		k.onStartInput(k.i, false);
		c.add("hidden");
		Assert.assertEquals("a hidden application keeps its package as its name", "org.bank", c.all.get(0).label);
		new Clips(k, k); // The list of the copies above is written by now.
		// The history of the version before had three values in a line.
		try (FileWriter w = new FileWriter(Clips.file(k))) {
			w.write("[[" + System.currentTimeMillis() + ",1,\"avant\"]]");
		}
		Clips.Clip old = new Clips(k, k).all.get(0);
		Assert.assertEquals("avant", old.text);
		Assert.assertTrue(old.pinned && old.app.isEmpty() && old.picture.isEmpty());
	}

	@Test
	public void clipKinds() {
		String[] s = {
			"https://ergopti.fr LINK",
			"www.exemple.fr/a?b LINK",
			"moi@exemple.fr MAIL",
			"#6cb6ff COLOR",
			"#fff COLOR",
			"#ffff TEXT",
			"123456 CODE",
			"123-456 CODE",
			"123 TEXT",
			"2026 et https://ergopti.fr TEXT",
		};
		for (String x : s) {
			int at = x.lastIndexOf(' ');
			Assert.assertEquals(x, x.substring(at + 1), ClipKind.of(x.substring(0, at)).name());
		}
		Assert.assertEquals(0xffffffff, ClipKind.color("#fff"));
	}

	// ----- The text selected in the application -----

	private void select(int from, int to) {
		k.f.setSelection(from, to);
		k.onUpdateSelection(0, 0, from, to, -1, -1);
	}

	private Tip tip(String label) {
		for (Tip t : v.tips) if (t.label.equals(label)) return t;
		throw new AssertionError(label + " not in " + bar());
	}

	@Test
	public void selectionChanges() {
		Assert.assertEquals("L’Été À Saint-Malo", Selected.turned("l’été à saint-malo"));
		Assert.assertEquals("L’ÉTÉ À SAINT-MALO", Selected.turned("L’Été À Saint-Malo"));
		Assert.assertEquals("l’été à saint-malo", Selected.turned("L’ÉTÉ À SAINT-MALO"));
		Assert.assertEquals("bonjour le monde", Selected.turned("bonJour le Monde"));
		Assert.assertEquals("A", Selected.turned("a"));
		Assert.assertEquals("a", Selected.turned("A"));
		Assert.assertEquals("123", Selected.turned("123"));
		Assert.assertEquals(" «\u00a0oui\u00a0» ", Selected.quoted(" oui "));
		Assert.assertEquals("oui", Selected.quoted("«\u202foui\u202f»"));
		Assert.assertEquals("Ca, l'OEuvre d'Aout", Selected.bare("Ça, l'Œuvre d'Août"));
		Assert.assertEquals("a b\nc", Selected.tidy("  a   b  \n  c "));
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void selectionChanged() throws Exception {
		start(1170);
		ready();
		k.f.commitText("un  été doux", 1);
		select(0, 12);
		Assert.assertEquals(":Hotstring;:Abc;:« »;:Espaces;:é → e;", bar());
		lay();
		shot(fr, "selection");
		Assert.assertTrue("The spaces have room", ((java.util.List<?>) g("tipBoxes")).size() >= 4);
		tip("Espaces").run();
		eq("un été doux");
		select(0, 11);
		tip("é → e").run();
		eq("un ete doux");
		Assert.assertEquals(0, android.text.Selection.getSelectionStart(k.f.e));
		Assert.assertEquals(11, android.text.Selection.getSelectionEnd(k.f.e));
		select(3, 6);
		tip("Abc").run();
		eq("un Ete doux");
		select(3, 6);
		tip("« »").run();
		eq("un «\u00a0Ete\u00a0» doux");
		select(5, 5);
		Assert.assertFalse(bar(), bar().contains("Hotstring;"));
		Store.prefs(k).edit().putBoolean(Selected.ON, false).commit();
		select(3, 6);
		Assert.assertFalse(bar(), bar().contains(":Hotstring;"));
	}

	/** A text selected, ★, an abbreviation, ★: from then on the abbreviation writes the text. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void hotstringOfTheSelection() throws Exception {
		start(1170);
		ready();
		k.f.commitText("12 rue des Lilas\n44000 Nantes", 1);
		select(0, 29);
		k.value("★");
		Assert.assertEquals(":Annuler;:Abréviation à taper…;", bar());
		write("adr");
		Assert.assertEquals(":Annuler;:adr★ → 12 rue des Lilas…;", bar());
		eq("12 rue des Lilas\n44000 Nantes");
		lay();
		shot(fr, "selection_hotstring");
		Assert.assertEquals("The way out has room", 2, ((java.util.List<?>) g("tipBoxes")).size());
		k.value("★");
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		select(29, 29);
		k.f.e.clear();
		write("adr★");
		eq("12 rue des Lilas\n44000 Nantes");
		// Given up: the keys write in the application again.
		select(0, 5);
		k.value("★");
		tip("Annuler").run();
		select(29, 29);
		write(" ok");
		eq("12 rue des Lilas\n44000 Nantes ok");
	}

	/** Several copies chosen in an order are pasted in it, one per line; one taken out leaves its place. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void clipsTogether() throws Exception {
		start(1170);
		history();
		ClipPage p = clipPage();
		clipCells(p).get(1).performLongClick();
		settle();
		press(p, "En choisir plusieurs");
		clipCells(p).get(2).performClick();
		settle();
		clipCells(p).get(3).performClick();
		settle();
		Assert.assertTrue(clipCells(p).get(3).getContentDescription().toString().endsWith("choisi en position 3"));
		shot(fr, "clips_together");
		eq("");
		String first = clipCells(p).get(1).getContentDescription().toString();
		clipCells(p).get(2).performClick();
		settle();
		Assert.assertTrue(clipCells(p).get(3).getContentDescription().toString().endsWith("choisi en position 2"));
		press(p, "Coller les 2");
		String[] lines = k.f.e.toString().split("\n");
		Assert.assertEquals(2, lines.length);
		Assert.assertTrue(first, first.contains(lines[0]));
		// Left without pasting, the next opening starts afresh.
		p = clipPage();
		Assert.assertNull(says(p, "Coller"));
		clipCells(p).get(1).performLongClick();
		settle();
		press(p, "En choisir plusieurs");
		press(p, "Annuler");
		k.f.e.clear();
		clipCells(p).get(1).performClick();
		eq(lines[0]);
	}

	/** One application has its layout and fewer aids; the others keep theirs, and the settings list both. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void applicationApart() throws Exception {
		start(1170);
		ready();
		android.content.SharedPreferences p = Store.prefs(k);
		p.edit()
			.putString(PerApp.key("org.terminal", PerApp.LAYOUT), "qwerty")
			.putString(PerApp.key("org.terminal", PerApp.TIPS), "off")
			.putString(PerApp.key("org.terminal", PerApp.HOT), "off")
			.putString(PerApp.key("org.terminal", PerApp.CORRECT), "off")
			.commit();
		into("org.terminal");
		Assert.assertEquals("qwerty", ((Layout) g("layout")).id);
		write("bjr★ bonj");
		Assert.assertEquals("", bar());
		k.f.e.clear();
		write("qe bonjuor ");
		eq("qe bonjuor ");
		k.f.e.clear();
		into("org.mail");
		Assert.assertEquals("ergopti", ((Layout) g("layout")).id);
		write("qe bjr★ bonjuor ");
		eq("que bonjour bonjour ");
		Assert.assertEquals("org.mail", PerApp.seen(p).get(0));
		Assert.assertEquals("org.terminal", PerApp.seen(p).get(1));
		Assert.assertFalse("Which applications are used stays here", Backup.write(k).contains("\"apps\""));
		Reglages a = page();
		a.show(Reglages.APPS);
		settle();
		shot(a.getWindow().getDecorView(), "apps");
		View row = says(a.getWindow().getDecorView(), "org.terminal");
		while (!row.isClickable()) row = (View) row.getParent();
		row.performClick();
		settle();
		shot(a.getWindow().getDecorView(), "apps_one");
		press(a.getWindow().getDecorView(), "Remettre comme partout");
		Assert.assertFalse(PerApp.set(p, "org.terminal"));
	}

	private void into(String app) {
		k.i.packageName = app;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		settle();
	}

	/** Training: a word typed in full recalls its hotstring, not one that a hotstring wrote. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void lessons() throws Exception {
		start(1170);
		ready();
		write("bonjour ");
		Assert.assertFalse("Off until asked for", bar().contains("b★"));
		Store.prefs(k).edit().putBoolean(Lessons.ON, true).putString("mine", "ctd★ = comme tu dis\n").commit();
		settle();
		k.f.e.clear();
		write("Bonjour ");
		Assert.assertTrue(bar(), bar().startsWith(":b★ → bonjour  −5;"));
		lay();
		shot(fr, "lessons");
		write("l");
		Assert.assertFalse(bar(), bar().contains("b★"));
		k.f.e.clear();
		write("bjr★ ");
		eq("bonjour ");
		Assert.assertFalse(bar(), bar().contains("b★"));
		write("comme tu dis,");
		Assert.assertTrue(bar(), bar().startsWith(":ctd★ → comme tu dis  −8;"));
		write(" le chat ");
		Assert.assertFalse(bar(), bar().contains("★"));
	}

	/** The codes that Android offers take the bar, in our colors, and leave it at a touch of the cross. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void codesOfAndroid() throws Exception {
		start(1170);
		android.view.inputmethod.InlineSuggestionsRequest q = k.onCreateInlineSuggestionsRequest(new android.os.Bundle());
		android.widget.inline.InlinePresentationSpec one = q.getInlinePresentationSpecs().get(0);
		Assert.assertTrue(one.getMaxSize().getHeight() <= v.bar);
		android.os.Bundle style = one.getStyle();
		String version = style.getStringArrayList("androidx.autofill.inline.ui.version:key").get(0);
		android.os.Bundle all = style.getBundle(version);
		Assert.assertTrue(all.getBoolean("style_v1"));
		int ink = all.getBundle("title_style").getInt("text_color");
		Assert.assertTrue(Palette.contrast(ink, v.colors.key) >= Palette.TEXT);
		Autofills a = new Autofills(k);
		for (String code : new String[] { "482 913", "Mot de passe" }) {
			TextView t = new TextView(k);
			t.setText(code);
			t.setTextColor(ink);
			t.setGravity(17);
			t.setBackground(k.getDrawable(R.drawable.chip));
			t.getBackground().setTint(v.colors.key);
			a.add(t, fr, v.colors, v.bar);
		}
		lay();
		shot(fr, "codes");
		Assert.assertNotNull(says(fr, "482 913"));
		named(fr, "Revenir aux suggestions du clavier").performClick();
		Assert.assertNull(says(fr, "482 913"));
		Store.prefs(k).edit().putBoolean(Autofills.ON, false).commit();
		Assert.assertNull(k.onCreateInlineSuggestionsRequest(new android.os.Bundle()));
	}
}

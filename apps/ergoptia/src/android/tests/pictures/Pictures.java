package keyboard;

import android.view.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.ShadowLooper;

/**
 * The pictures of the website: the real keyboard, drawn as its tests draw it. make-pictures.cjs runs this class
 * and gives the pictures to the site.
 *
 * Each picture first checks what its caption says, so a caption cannot outlive the behavior it tells. The theme is the
 * one that follows the phone, light then dark, as the site shows one or the other.
 */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34)
public class Pictures extends BigBench {

	private static final String PHONE = "w390dp-h860dp",
		UNFOLDED = "w700dp-h780dp",
		LIGHT = "-notnight-xhdpi",
		DARK = "-night-xhdpi";
	/** The moves of a finger from one key to the next, when it draws a word. */
	private static final int STEPS = 8;
	/** The letter drawn with a finger, the middle of its shape, how much larger it is drawn, and a wait that ends it. */
	private static final String DRAWN = "e";
	private static final float MIDDLE = 48,
		LARGE = 2.6f;
	private static final int PEN_ENDS = 3000;

	@Test
	@Config(qualifiers = PHONE + LIGHT)
	public void phoneLight() throws Exception {
		phone("light");
	}

	@Test
	@Config(qualifiers = PHONE + DARK)
	public void phoneDark() throws Exception {
		phone("dark");
	}

	@Test
	@Config(qualifiers = UNFOLDED + LIGHT)
	public void openLight() throws Exception {
		open("light");
	}

	@Test
	@Config(qualifiers = UNFOLDED + DARK)
	public void openDark() throws Exception {
		open("dark");
	}

	@Test
	@Config(qualifiers = PHONE + LIGHT)
	public void settingsLight() throws Exception {
		settings("light");
	}

	@Test
	@Config(qualifiers = PHONE + DARK)
	public void settingsDark() throws Exception {
		settings("dark");
	}

	@Test
	@Config(qualifiers = PHONE + LIGHT)
	public void bigLight() throws Exception {
		big("light");
	}

	@Test
	@Config(qualifiers = PHONE + DARK)
	public void bigDark() throws Exception {
		big("dark");
	}

	/** The boards of big keys, and those whose keys are only a part of a letter. */
	private void big(String look) throws Exception {
		begin("board-nine", "fr");
		for (char c : "bonjour".toCharArray()) {
			float[] at = null;
			for (Board.Key q : keys())
				if (q.kind == Board.CHAR && Guess.letters(layout().at(q.code, 0)).contains(String.valueOf(c))) at = middle(q);
			press(at);
		}
		settle();
		eq("bonjour");
		draw("nine", look);

		begin("board-morse-two", "fr");
		for (int i = 0; i < 3; i++) press(signal("."));
		Assert.assertTrue("the bar reads the signals", v.tips.get(0).label.endsWith("s"));
		draw("morse", look);

		for (String[] code : new String[][] {
			{ "fr_contracted", "bien" },
			{ "fr", "b" },
		}) {
			begin("board-braille", code[0]);
			// The letter above the finger would hide the keys that the picture is about.
			Store.prefs(k).edit().putBoolean("bubble", false).commit();
			settle();
			float[] one = signal("1"),
				two = signal("2");
			fingers(MotionEvent.ACTION_DOWN, one);
			fingers(MotionEvent.ACTION_POINTER_DOWN | (1 << 8), one, two);
			if (code[1].equals("b")) draw("braille", look);
			fingers(MotionEvent.ACTION_POINTER_UP | (1 << 8), one, two);
			fingers(MotionEvent.ACTION_UP, one);
			eq(code[1]);
		}
		letter(look);
		button(look);
	}

	/** A letter drawn in the area, the finger just lifted. */
	private void letter(String look) throws Exception {
		begin("board-pen", "fr");
		float[] at = null;
		for (Board.Key q : keys()) if (q.kind == Board.CHAR && Pen.draws(layout().at(q.code, 0))) at = middle(q);
		String shapes = new String(java.nio.file.Files.readAllBytes(java.nio.file.Paths.get("out/pen.tsv")), "UTF-8");
		for (String line : shapes.split("\n")) {
			String[] shape = line.split("\t");
			if (!shape[0].equals(DRAWN)) continue;
			for (String stroke : shape[1].split(";")) {
				String[] p = stroke.split(" ");
				float x = 0,
					y = 0;
				for (int i = 0; i < p.length; i += 2) {
					x = at[0] + (Float.parseFloat(p[i]) - MIDDLE) * LARGE;
					y = at[1] + (Float.parseFloat(p[i + 1]) - MIDDLE) * LARGE;
					ev(i == 0 ? MotionEvent.ACTION_DOWN : MotionEvent.ACTION_MOVE, x, y);
				}
				ev(MotionEvent.ACTION_UP, x, y);
			}
		}
		Assert.assertTrue("the bar reads the letter", v.tips.get(0).label.contains(DRAWN));
		draw("pen", look);
		ShadowLooper.idleMainLooper(PEN_ENDS, java.util.concurrent.TimeUnit.MILLISECONDS);
		eq(DRAWN);
	}

	/** One button: the light is on a row of keys, once it left the suggestions. */
	private void button(String look) throws Exception {
		begin("board-scan", "fr");
		typed("bonj");
		offers("bonjour");
		// The suggestions become a row of the light once they are drawn; the picture below takes this one's place.
		draw("scan", look);
		press(middle(find("e")));
		Assert.assertFalse("the suggestions come first", ((Scan) g("scan")).lights(0));
		ShadowLooper.idleMainLooper(Scan.STEP_USUAL, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertTrue("the first row is lit", ((Scan) g("scan")).lights(0));
		draw("scan", look);
		k.onFinishInputView(true);
	}

	/** Opens a board of big keys on an empty text. */
	private void begin(String board, String code) throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication())
			.edit()
			.putString("theme", "system")
			.putString(BrailleCode.CHOICE, code)
			.commit();
		board(board, NARROW);
		typed("");
	}

	private float[] signal(String signal) throws Exception {
		for (Board.Key q : keys())
			if (q.kind == Board.CHAR && layout().at(q.code, 0).equals(Way.value(signal))) return middle(q);
		throw new AssertionError("no key gives " + signal);
	}

	private void press(float[] at) {
		ev(MotionEvent.ACTION_DOWN, at[0], at[1]);
		ev(MotionEvent.ACTION_UP, at[0], at[1]);
	}

	/** Several fingers at once, numbered in their order. */
	private void fingers(int action, float[]... where) {
		MotionEvent.PointerProperties[] who = new MotionEvent.PointerProperties[where.length];
		MotionEvent.PointerCoords[] at = new MotionEvent.PointerCoords[where.length];
		for (int i = 0; i < where.length; i++) {
			who[i] = new MotionEvent.PointerProperties();
			who[i].id = i;
			at[i] = new MotionEvent.PointerCoords();
			at[i].x = where[i][0];
			at[i].y = where[i][1];
		}
		long now = android.os.SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(now, now, action, where.length, who, at, 0, 0, 1, 1, 0, 0, 0, 0);
		v.dispatchTouchEvent(e);
		e.recycle();
	}

	private void phone(String look) throws Exception {
		begin(NARROW);
		typed("bjr");
		offers("bonjour");
		draw("star", look);
		write("★");
		eq("bonjour ");

		typed("Ma regle");
		offers("règle");
		draw("accents", look);
		write(" ");
		eq("Ma règle ");

		typed("jesuis");
		offers("je suis");
		draw("glued", look);
		write(" ");
		eq("je suis ");

		// The bar of a layer shows its buttons, not a next word.
		Store.prefs(k).edit().putBoolean(Learned.NEXT, false).commit();
		typed("");
		Assert.assertTrue(v.tips.isEmpty());
		tap(Board.ALT, null);
		draw("altgr", look);
		tap(Board.ALT, null);

		for (String id : new String[] { "azerty", "bepo" }) {
			Store.choose(k, id);
			settle();
			draw(id, look);
		}
		k.list();
		settle();
		draw("list", look);
		k.close();

		Store.choose(k, Store.LAYOUT);
		side(look);
		floating(look);
		Store.prefs(k)
			.edit()
			.putBoolean(Modifiers.ROW + Mode.NARROW.key, true)
			.commit();
		settle();
		draw("computer", look);
		thumbs(look);
	}

	/** The suggestions and the digits under the letters, which stand higher on the screen. */
	private void thumbs(String look) throws Exception {
		Store.prefs(k)
			.edit()
			.putBoolean(Modifiers.ROW + Mode.NARROW.key, false)
			.putBoolean(KeyboardView.BAR_BELOW, true)
			.putBoolean(KeyboardView.DIGITS_BELOW, true)
			.commit();
		k.onStartInputView(k.i, false);
		typed("bonj");
		offers("bonjour");
		Assert.assertTrue("the bar is below the keys", v.barTop > v.keysTop);
		draw("thumbs", look);
		Store.prefs(k)
			.edit()
			.putBoolean(KeyboardView.BAR_BELOW, false)
			.putBoolean(KeyboardView.DIGITS_BELOW, false)
			.commit();
		k.onStartInputView(k.i, false);
		drawn("merci", look);
		typed("12,5 × 4 =");
		offers("50");
		draw("sum", look);
		physical(look);
	}

	/** A word drawn over its keys, just before the finger lifts. */
	private void drawn(String word, String look) throws Exception {
		Store.prefs(k).edit().putBoolean(Drawn.ON, true).commit();
		typed("");
		k.onStartInputView(k.i, false);
		settle();
		Assert.assertTrue("the bar keeps no word of the field before", v.tips.isEmpty());
		float[] from = middle(word.charAt(0));
		ev(MotionEvent.ACTION_DOWN, from[0], from[1]);
		for (int i = 1; i < word.length(); i++) {
			float[] to = middle(word.charAt(i));
			for (int s = 1; s <= STEPS; s++) ev(
				MotionEvent.ACTION_MOVE,
				from[0] + ((to[0] - from[0]) * s) / STEPS,
				from[1] + ((to[1] - from[1]) * s) / STEPS
			);
			from = to;
		}
		draw("drawn", look);
		ev(MotionEvent.ACTION_UP, from[0], from[1]);
		settle();
		eq(word);
		Store.prefs(k).edit().putBoolean(Drawn.ON, false).commit();
	}

	/** The middle of the key that writes a letter. */
	private float[] middle(char letter) throws Exception {
		Layout l = (Layout) g("layout");
		for (Board.Key q : ((Board) g("board")).keys)
			if (q.kind == Board.CHAR && String.valueOf(letter).equals(l.at(q.code, 0))) return at(q.kind, q.code);
		throw new AssertionError("no key writes " + letter);
	}

	/** The bar alone, once a letter comes from a Bluetooth keyboard: B, O, N by their places. */
	private void physical(String look) throws Exception {
		typed("");
		Layout l = (Layout) g("layout");
		// Every place a scan code of Linux can name.
		for (String letter : new String[] { "b", "o", "n" })
			for (int i = 1; i < Places.CODES; i++) {
				String place = Places.name(i);
				if (place == null || !letter.equals(l.at(place, 0))) continue;
				KeyEvent e = new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_A, 0, 0, 1, i);
				Assert.assertTrue(k.onKeyDown(KeyEvent.KEYCODE_A, e));
				k.onKeyUp(KeyEvent.KEYCODE_A, e);
				break;
			}
		settle();
		Assert.assertTrue("the keys left the screen", v.alone);
		Assert.assertTrue("suggestions to choose from", v.tips.size() > 1);
		draw("physical", look);
	}

	/** The keyboard for the right hand, with the stage that puts it there. */
	private void side(String look) throws Exception {
		Stage stage = stands(Stand.RIGHT);
		android.graphics.Rect keys = within(stage);
		Assert.assertEquals("the keys stand at the right edge", NARROW, keys.right);
		Assert.assertTrue("room is left beside them", keys.left > 0);
		shot(stage, "site-side-" + look);
		stage.stand().forget();
		begin(NARROW);
	}

	/** The keyboard in its own small window, with the bar under it that a finger carries it by. */
	private void floating(String look) throws Exception {
		Stage stage = stands(Stand.FLOAT);
		View panel = (View) fr.getParent();
		Assert.assertTrue("it is narrower than the screen", panel.getWidth() < NARROW);
		Assert.assertTrue("a bar stands under the keys", panel.getHeight() > v.getHeight());
		shot(panel, "site-floating-" + look);
		stage.stand().forget();
		begin(NARROW);
	}

	/** The stage, once the keyboard stands at a place of the screen. */
	private Stage stands(String where) throws Exception {
		k.setInputView(fr);
		Stage stage = (Stage) f(k, "stage");
		stage.stand().use(where);
		for (int i = 0; i < 2; i++) {
			ShadowLooper.idleMainLooper();
			stage.measure(
				View.MeasureSpec.makeMeasureSpec(NARROW, View.MeasureSpec.EXACTLY),
				View.MeasureSpec.makeMeasureSpec(2 * NARROW, View.MeasureSpec.AT_MOST)
			);
			stage.layout(0, 0, stage.getMeasuredWidth(), stage.getMeasuredHeight());
		}
		return stage;
	}

	/** Where the keys are in the stage. */
	private android.graphics.Rect within(Stage stage) {
		android.graphics.Rect keys = new android.graphics.Rect(0, 0, v.getWidth(), v.getHeight());
		stage.offsetDescendantRectToMyCoords(v, keys);
		return keys;
	}

	private void open(String look) throws Exception {
		begin(OPEN);
		Assert.assertEquals(Mode.SPLIT, Mode.now(Store.prefs(k), true));
		draw("hands", look);
	}

	private void settings(String look) throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putString("theme", "system").commit();
		Reglages app = page();
		ViewGroup all = (ViewGroup) ((ViewGroup) app.findViewById(android.R.id.content)).getChildAt(0);
		page(app, all, -1);
		shot(all, "site-start-" + look);
		page(app, all, Reglages.THEME);
		shot(all, "site-themes-" + look);
	}

	private void page(Reglages app, ViewGroup all, int page) {
		app.show(page);
		ShadowLooper.idleMainLooper();
		all.measure(
			View.MeasureSpec.makeMeasureSpec(all.getWidth(), View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(all.getHeight(), View.MeasureSpec.EXACTLY)
		);
		all.layout(0, 0, all.getWidth(), all.getHeight());
	}

	/** Opens the keyboard, its dictionaries read. */
	private void begin(int width) throws Exception {
		start(width);
		Store.prefs(k).edit().putString("theme", "system").putBoolean("caps", false).commit();
		ready();
		v.shift = 0;
		settle();
	}

	private void typed(String text) {
		after(text);
		settle();
	}

	/** The first suggestion of the bar. */
	private void offers(String text) {
		Assert.assertFalse("nothing is offered for « " + text + " »", v.tips.isEmpty());
		Assert.assertEquals(text, v.tips.get(0).label);
	}

	private void draw(String name, String look) throws Exception {
		shot(fr, "site-" + name + "-" + look);
	}
}

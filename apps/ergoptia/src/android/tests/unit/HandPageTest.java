package keyboard;

import android.os.SystemClock;
import android.text.InputType;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.shadows.ShadowLooper;

/** The writing area in place of the keys: recorded ink is played on its paper, and the field gets the words. */
public class HandPageTest extends Bench {

	private HandPage page;

	/** @param set What the user chose before, as « name=true ». */
	private void open(String... set) throws Exception {
		android.content.SharedPreferences.Editor e = Store.prefs(
			org.robolectric.RuntimeEnvironment.getApplication()
		).edit();
		for (String s : set) e.putBoolean(s.split("=")[0], Boolean.parseBoolean(s.split("=")[1]));
		e.commit();
		start(1080);
		ready();
	}

	private void area() throws Exception {
		k.tool(KeyboardView.HANDWRITING_TOOL);
		lay();
		page = (HandPage) f(k, "list");
	}

	static void ev(View on, int action, float x, float y, int tool) {
		long t = SystemClock.uptimeMillis();
		MotionEvent.PointerProperties p = new MotionEvent.PointerProperties();
		p.id = 0;
		p.toolType = tool;
		MotionEvent.PointerCoords c = new MotionEvent.PointerCoords();
		c.x = x;
		c.y = y;
		MotionEvent e = MotionEvent.obtain(
			t,
			t,
			action,
			1,
			new MotionEvent.PointerProperties[] { p },
			new MotionEvent.PointerCoords[] { c },
			0,
			0,
			1,
			1,
			0,
			0,
			0,
			0
		);
		on.dispatchTouchEvent(e);
		e.recycle();
	}

	private static List<float[]> points(String stroke) {
		List<float[]> r = new ArrayList<float[]>();
		for (String p : stroke.split(" ")) {
			String[] at = p.split(",");
			r.add(new float[] { Float.parseFloat(at[0]), Float.parseFloat(at[1]) });
		}
		return r;
	}

	private static String recorded(String name) throws Exception {
		JSONArray all = HandwritingCasesTest.cases().getJSONArray("reading");
		for (int i = 0; i < all.length(); i++) if (all.getJSONArray(i).getString(0).equals(name)) return all
			.getJSONArray(i)
			.getString(1);
		throw new AssertionError(name);
	}

	/** Writes a recorded ink, as large as the paper lets it. */
	private void ink(String name, int tool) throws Exception {
		String[] strokes = recorded(name).split(";");
		float left = Float.MAX_VALUE,
			top = left,
			right = -left,
			bottom = -left;
		for (String s : strokes)
			for (float[] p : points(s)) {
				left = Math.min(left, p[0]);
				right = Math.max(right, p[0]);
				top = Math.min(top, p[1]);
				bottom = Math.max(bottom, p[1]);
			}
		View paper = page.paper;
		float by = Math.min((.8f * paper.getWidth()) / (right - left), (.7f * paper.getHeight()) / (bottom - top)),
			x = .1f * paper.getWidth() - by * left,
			y = .15f * paper.getHeight() - by * top;
		for (String s : strokes) stroke(points(s), by, x, y, tool);
	}

	private void stroke(List<float[]> points, float by, float x, float y, int tool) {
		for (int i = 0; i < points.size(); i++) ev(
			page.paper,
			i == 0 ? MotionEvent.ACTION_DOWN : MotionEvent.ACTION_MOVE,
			x + by * points.get(i)[0],
			y + by * points.get(i)[1],
			tool
		);
		float[] last = points.get(points.size() - 1);
		ev(page.paper, MotionEvent.ACTION_UP, x + by * last[0], y + by * last[1], tool);
	}

	/** An order of the shared cases, whose area is 300 wide and 150 high. */
	private void order(String name) throws Exception {
		JSONArray all = HandwritingCasesTest.cases().getJSONArray("gestures");
		for (int i = 0; i < all.length(); i++) {
			JSONArray one = all.getJSONArray(i);
			if (!one.getString(0).equals(name)) continue;
			// Its height is measured in heights of the area: the larger of the two scales keeps it large enough.
			float by = Math.min(
				page.paper.getWidth() / (float) one.getDouble(2),
				page.paper.getHeight() / (float) one.getDouble(3)
			);
			by = Math.max(by, (.45f * page.paper.getWidth()) / 170);
			stroke(points(one.getString(1)), by, 0, 0, MotionEvent.TOOL_TYPE_STYLUS);
			return;
		}
		throw new AssertionError(name);
	}

	/** The pause that ends a word, then the time to read it. */
	private void wait_() throws Exception {
		ShadowLooper.idleMainLooper(Shared.Defaults.HANDWRITING_PAUSE + 1, java.util.concurrent.TimeUnit.MILLISECONDS);
		for (int i = 0; i < 400 && !((java.util.Collection<?>) f(k, "reading")).isEmpty(); i++) {
			Thread.sleep(25);
			ShadowLooper.idleMainLooper();
		}
		Assert.assertTrue(((java.util.Collection<?>) f(k, "reading")).isEmpty());
	}

	private void write(String name, int tool) throws Exception {
		ink(name, tool);
		wait_();
	}

	private View named(ViewGroup in, String name) {
		for (int i = 0; i < in.getChildCount(); i++) {
			View v = in.getChildAt(i);
			if (name.contentEquals(v.getContentDescription() == null ? "" : v.getContentDescription())) return v;
			View deeper = v instanceof ViewGroup ? named((ViewGroup) v, name) : null;
			if (deeper != null) return deeper;
		}
		return null;
	}

	private void press(String name) {
		named(page, name).performClick();
	}

	@Test
	public void recordedInkBecomesWordsWithTheirSpaces() throws Exception {
		open();
		area();
		v.shift = 0;
		write("êtes", MotionEvent.TOOL_TYPE_STYLUS);
		eq("êtes");
		write("déjà", MotionEvent.TOOL_TYPE_STYLUS);
		eq("êtes déjà");
		Assert.assertFalse("the paper is white again", page.paper.wet());
		press("Espace");
		press("Virgule");
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().startsWith("êtes déjà"));
		press("Retour aux lettres");
		Assert.assertNull(f(k, "list"));
	}

	/** A finger writes as a pen does; and what Space asks comes after the word that is still being read. */
	@Test
	public void aKeyComesAfterTheInkBeforeIt() throws Exception {
		open();
		area();
		v.shift = 0;
		ink("déjà", MotionEvent.TOOL_TYPE_FINGER);
		press("Espace");
		eq("");
		wait_();
		eq("déjà ");
	}

	@Test
	public void backspaceTakesTheInkThenTheWord() throws Exception {
		open();
		area();
		v.shift = 0;
		write("êtes", MotionEvent.TOOL_TYPE_STYLUS);
		ink("déjà", MotionEvent.TOOL_TYPE_STYLUS);
		press("Effacer");
		Assert.assertFalse(page.paper.wet());
		wait_();
		eq("êtes");
		press("Effacer");
		eq("");
	}

	@Test
	public void strokesOrder() throws Exception {
		open();
		area();
		v.shift = 0;
		write("êtes", MotionEvent.TOOL_TYPE_STYLUS);
		order("an arch open to the top");
		write("déjà", MotionEvent.TOOL_TYPE_STYLUS);
		eq("êtesdéjà");
		order("a long flat line");
		wait_();
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().endsWith("déjà "));
		order("a zigzag");
		wait_();
		Assert.assertFalse(k.f.e.toString(), k.f.e.toString().contains("déjà"));
	}

	/** Struck out before it is read, a word is never written. */
	@Test
	public void aStrokeOverTheInkTakesItAway() throws Exception {
		open();
		area();
		ink("déjà", MotionEvent.TOOL_TYPE_STYLUS);
		float w = page.paper.getWidth(),
			h = page.paper.getHeight();
		List<float[]> zigzag = new ArrayList<float[]>();
		for (int i = 0; i < 6; i++) zigzag.add(new float[] { (i % 2 == 0 ? .02f : .98f) * w, (.45f + .01f * i) * h });
		stroke(zigzag, 1, 0, 0, MotionEvent.TOOL_TYPE_STYLUS);
		wait_();
		eq("");
	}

	@Test
	public void onceAPenWroteNoFingerDoes() throws Exception {
		open();
		area();
		v.shift = 0;
		write("êtes", MotionEvent.TOOL_TYPE_STYLUS);
		ink("déjà", MotionEvent.TOOL_TYPE_FINGER);
		Assert.assertFalse(page.paper.wet());
	}

	/** The hand touches first, then the pen: only the pen writes. And a touch that Android takes back leaves nothing. */
	@Test
	public void aTouchTakenBackLeavesNoInk() throws Exception {
		open();
		area();
		ev(page.paper, MotionEvent.ACTION_DOWN, 50, 50, MotionEvent.TOOL_TYPE_FINGER);
		ev(page.paper, MotionEvent.ACTION_MOVE, 90, 60, MotionEvent.TOOL_TYPE_FINGER);
		Assert.assertTrue(page.paper.wet());
		ev(page.paper, MotionEvent.ACTION_CANCEL, 90, 60, MotionEvent.TOOL_TYPE_FINGER);
		Assert.assertFalse(page.paper.wet());
	}

	@Test
	public void aPasswordIsNeverWrittenByHand() throws Exception {
		open();
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		k.tool(KeyboardView.HANDWRITING_TOOL);
		Assert.assertNull(f(k, "list"));
		field(InputType.TYPE_CLASS_TEXT);
		area();
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		Assert.assertNull(f(k, "list"));
	}

	/** What was written for a field that is left goes to no other one. */
	@Test
	public void theInkOfAFieldStaysThere() throws Exception {
		open();
		area();
		ink("déjà", MotionEvent.TOOL_TYPE_STYLUS);
		field(InputType.TYPE_CLASS_TEXT);
		k.onFinishInputView(true);
		wait_();
		eq("");
	}

	@Test
	public void aPenOpensTheAreaOnlyWhenAsked() throws Exception {
		open(HandPage.PEN + "=true", HandPage.LEFT + "=true");
		v.shift = 0;
		float x = v.getWidth() / 2f,
			y = (float) g("keysTop") + 100;
		ev(v, MotionEvent.ACTION_DOWN, x, y, MotionEvent.TOOL_TYPE_STYLUS);
		ev(v, MotionEvent.ACTION_MOVE, x + 30, y + 30, MotionEvent.TOOL_TYPE_STYLUS);
		lay();
		page = (HandPage) f(k, "list");
		Assert.assertTrue("its first line is not lost", page.paper.wet());
		ev(v, MotionEvent.ACTION_UP, x + 30, y + 30, MotionEvent.TOOL_TYPE_STYLUS);
		Assert.assertTrue("the keys are at the left", named(page, "Effacer").getLeft() < 100);
		eq("");
	}

	@Test
	public void aPenTypesUntilThen() throws Exception {
		open();
		float[] p = at(0, "KeyF");
		ev(v, MotionEvent.ACTION_DOWN, p[0], p[1], MotionEvent.TOOL_TYPE_STYLUS);
		ev(v, MotionEvent.ACTION_UP, p[0], p[1], MotionEvent.TOOL_TYPE_STYLUS);
		Assert.assertEquals(1, k.f.e.length());
		Assert.assertNull(f(k, "list"));
	}

	/** Quicker than the reader: each key stays between the words it was pressed between. */
	@Test
	public void whatIsAskedBetweenTwoWordsStaysBetweenThem() throws Exception {
		open();
		area();
		v.shift = 0;
		for (String name : new String[] { "êtes", "déjà" }) {
			ink(name, MotionEvent.TOOL_TYPE_STYLUS);
			press("Virgule");
		}
		wait_();
		String text = k.f.e.toString();
		int comma = text.indexOf(',');
		Assert.assertTrue(text, comma > 0 && comma < text.indexOf("déjà") && text.lastIndexOf(',') > comma);
	}

	@Test
	public void theInkBeingReadIsOfItsField() throws Exception {
		open();
		area();
		ink("déjà", MotionEvent.TOOL_TYPE_STYLUS);
		press("Espace");
		field(InputType.TYPE_CLASS_TEXT);
		wait_();
		eq("");
	}

	@Test
	public void inkThatIsNothingIsSaid() throws Exception {
		open();
		area();
		k.wrote(new ergopti.handwriting.Ink());
		wait_();
		eq("");
		Assert.assertEquals(Shared.Texts.KEYBOARD_NOTHING_READ, f(k, "notice"));
	}

	/** Gives the field one word as the reader gives it, the likeliest reading first. */
	private void inked(String... readings) throws Exception {
		java.lang.reflect.Constructor<?> make = ergopti.handwriting.Reader.Reading.class.getDeclaredConstructors()[0];
		make.setAccessible(true);
		List<Object> all = new ArrayList<Object>();
		for (String r : readings) all.add(make.newInstance(r, (float) all.size(), 0));
		java.lang.reflect.Method write = Clavier.class.getDeclaredMethod("inked", List.class);
		write.setAccessible(true);
		write.invoke(k, all);
	}

	/** A sign alone is written as its key writes it; a letter or a digit alone is a word. */
	@Test
	public void aSignIsNoWord() throws Exception {
		open();
		area();
		v.shift = 0;
		inked("7");
		eq("7");
		inked("!");
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().startsWith("7") && k.f.e.toString().endsWith("!"));
		k.f.e.clear();
		inked("?!");
		eq("?!");
	}

	/** The pen chose its capitals; the same word in others, or twice, is offered once. */
	@Test
	public void theCapitalsOfThePenStay() throws Exception {
		open();
		area();
		v.shift = 0;
		inked("VISA", "visa", "usa");
		eq("VISA");
		k.f.e.clear();
		v.shift = 2;
		inked("visa", "Visas", "visas");
		eq("VISA");
	}

	@Test
	public void enterGoesToTheLineByItsKeyAndItsStroke() throws Exception {
		open();
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE);
		area();
		press("Entrée");
		wait_();
		String once = k.f.e.toString();
		Assert.assertFalse(once.isEmpty());
		order("down then left");
		wait_();
		eq(once + once);
	}

	@Test
	public void theWorldChangesTheKeyboard() throws Exception {
		open();
		area();
		press(KeyboardView.TOOL_NAMES[KeyboardView.KEYBOARDS_TOOL]);
		eq("");
	}

	/** Held, Backspace goes on until the finger leaves. */
	@Test
	public void backspaceGoesOnWhileItIsHeld() throws Exception {
		open();
		k.f.e.append("un deux trois");
		select(13, 13);
		area();
		View back = named(page, "Effacer");
		back.setPressed(true);
		back.performLongClick();
		int once = k.f.e.length();
		Assert.assertTrue(once < 13);
		ShadowLooper.idleMainLooper(Shared.Tuning.HANDWRITING_REPEAT_MS + 1, java.util.concurrent.TimeUnit.MILLISECONDS);
		int twice = k.f.e.length();
		Assert.assertTrue(twice < once);
		back.setPressed(false);
		ShadowLooper.idleMainLooper(500, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertEquals(twice, k.f.e.length());
		back.setPressed(true);
		back.performLongClick();
		int last = k.f.e.length();
		press("Retour aux lettres");
		ShadowLooper.idleMainLooper(500, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertEquals("a page that left erases nothing", last, k.f.e.length());
	}

	/** One finger of a touch with several, for the paper alone. */
	private static final class Finger {

		final int id, tool;
		final float x, y, size;

		Finger(int id, int tool, float x, float y, float size) {
			this.id = id;
			this.tool = tool;
			this.x = x;
			this.y = y;
			this.size = size;
		}
	}

	private static final int PEN = MotionEvent.TOOL_TYPE_STYLUS,
		FINGER = MotionEvent.TOOL_TYPE_FINGER;

	private static MotionEvent.PointerCoords coords(Finger f) {
		MotionEvent.PointerCoords c = new MotionEvent.PointerCoords();
		c.x = f.x;
		c.y = f.y;
		c.touchMajor = f.size;
		c.touchMinor = f.size;
		return c;
	}

	private static MotionEvent touch(int action, int flags, Finger... on) {
		MotionEvent.PointerProperties[] who = new MotionEvent.PointerProperties[on.length];
		MotionEvent.PointerCoords[] where = new MotionEvent.PointerCoords[on.length];
		for (int i = 0; i < on.length; i++) {
			who[i] = new MotionEvent.PointerProperties();
			who[i].id = on[i].id;
			who[i].toolType = on[i].tool;
			where[i] = coords(on[i]);
		}
		long t = SystemClock.uptimeMillis();
		return MotionEvent.obtain(t, t, action, on.length, who, where, 0, 0, 1, 1, 0, 0, 0, flags);
	}

	private void touches(int action, Finger... on) {
		page.paper.onTouchEvent(touch(action, 0, on));
	}

	private static final int SECOND = 1 << MotionEvent.ACTION_POINTER_INDEX_SHIFT;

	/** How many strokes are on the paper, which this takes. */
	private int strokes() {
		return page.paper.take().strokes().size();
	}

	/** The hand touches first, then the pen, which takes its place; a second pen or finger writes nothing. */
	@Test
	public void thePenTakesThePlaceOfTheHand() throws Exception {
		open();
		area();
		Finger hand = new Finger(0, FINGER, 50, 50, 0),
			pen = new Finger(1, PEN, 200, 60, 0);
		touches(MotionEvent.ACTION_DOWN, hand);
		touches(MotionEvent.ACTION_POINTER_DOWN | SECOND, hand, pen);
		touches(MotionEvent.ACTION_MOVE, hand, new Finger(1, PEN, 240, 90, 0));
		touches(MotionEvent.ACTION_POINTER_UP, hand, pen);
		Assert.assertTrue("the hand that leaves ends no stroke of the pen", page.paper.wet());
		touches(MotionEvent.ACTION_UP, pen);
		ergopti.handwriting.Ink ink = page.paper.take();
		Assert.assertEquals(1, ink.strokes().size());
		Assert.assertTrue(ink.strokes().get(0).pen);
		touches(MotionEvent.ACTION_DOWN, new Finger(1, MotionEvent.TOOL_TYPE_ERASER, 200, 60, 0));
		touches(MotionEvent.ACTION_POINTER_DOWN | SECOND, pen, new Finger(2, PEN, 90, 60, 0));
		touches(MotionEvent.ACTION_CANCEL, pen);
		Assert.assertEquals(0, strokes());
		touches(MotionEvent.ACTION_CANCEL, pen);
		touches(MotionEvent.ACTION_MOVE, pen);
		touches(MotionEvent.ACTION_OUTSIDE, pen);
		Assert.assertEquals(0, strokes());
	}

	/** A palm is known by its size, at once or once it is flat; or by Android, when it leaves. */
	@Test
	public void aPalmWritesNothing() throws Exception {
		open();
		area();
		float large = (30 / 25.4f) * k.getResources().getDisplayMetrics().xdpi;
		Finger thin = new Finger(0, FINGER, 300, 60, 10),
			palm = new Finger(0, FINGER, 300, 60, large);
		touches(MotionEvent.ACTION_DOWN, palm);
		Assert.assertFalse(page.paper.wet());
		touches(MotionEvent.ACTION_DOWN, thin);
		Assert.assertTrue(page.paper.wet());
		touches(MotionEvent.ACTION_MOVE, palm);
		Assert.assertFalse(page.paper.wet());
		touches(MotionEvent.ACTION_DOWN, thin);
		page.paper.onTouchEvent(touch(MotionEvent.ACTION_UP, 0x20, thin));
		Assert.assertFalse(page.paper.wet());
	}

	/** Android groups the points between two images: none is lost. */
	@Test
	public void everyPointOfAGroupIsKept() throws Exception {
		open();
		area();
		touches(MotionEvent.ACTION_DOWN, new Finger(0, PEN, 100, 50, 0));
		MotionEvent moves = touch(MotionEvent.ACTION_MOVE, 0, new Finger(0, PEN, 120, 60, 0));
		moves.addBatch(
			SystemClock.uptimeMillis() + 8,
			new MotionEvent.PointerCoords[] { coords(new Finger(0, PEN, 140, 50, 0)) },
			0
		);
		page.paper.onTouchEvent(moves);
		shot(page, "handwriting");
		Assert.assertEquals(3, page.paper.take().strokes().get(0).size());
	}

	private void line(float... at) {
		List<float[]> points = new ArrayList<float[]>();
		for (int i = 0; i < at.length; i += 2) points.add(new float[] { at[i], at[i + 1] });
		stroke(points, 1, 0, 0, PEN);
	}

	/** Beside, above or away from what is written, a zigzag is writing; and so is a flat line under a word. */
	@Test
	public void aZigzagStrikesOnlyWhatItCrosses() throws Exception {
		open();
		area();
		float w = page.paper.getWidth(),
			h = page.paper.getHeight();
		float a = .3f * w,
			b = .5f * w;
		float[] zigzag = { a, .4f * h, b, .42f * h, a, .44f * h, b, .46f * h, a, .48f * h, b, .5f * h };
		line(.1f * w, .3f * h, .1f * w, .6f * h);
		line(.7f * w, .3f * h, .7f * w, .6f * h);
		line(.4f * w, .8f * h, .4f * w, .9f * h);
		line(.4f * w, .1f * h, .4f * w, .15f * h);
		line(zigzag);
		Assert.assertEquals("it crosses nothing", 5, strokes());
		line(.1f * w, .3f * h, .1f * w, .6f * h);
		line(.4f * w, .1f * h, .4f * w, .15f * h);
		line(.4f * w, .3f * h, .4f * w, .7f * h);
		line(zigzag);
		Assert.assertEquals("the accent goes with its letter", 1, strokes());
		line(.4f * w, .3f * h, .4f * w, .7f * h);
		line(.1f * w, .8f * h, .4f * w, .8f * h, .9f * w, .8f * h);
		Assert.assertEquals("a line under a word is no space", 2, strokes());
		shot(page, "handwriting-empty");
	}

	/** On the bar, in a password or over another board, a pen is a finger; and it goes on when the area leaves under it. */
	@Test
	public void aPenOpensTheAreaOnlyFromTheKeys() throws Exception {
		open(HandPage.PEN + "=true");
		float x = v.getWidth() / 2f,
			keys = (float) g("keysTop");
		ev(v, MotionEvent.ACTION_DOWN, x, keys / 2, PEN);
		ev(v, MotionEvent.ACTION_CANCEL, x, keys / 2, PEN);
		Assert.assertNull(f(k, "list"));
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		ev(v, MotionEvent.ACTION_DOWN, x, keys + 100, PEN);
		ev(v, MotionEvent.ACTION_CANCEL, x, keys + 100, PEN);
		Assert.assertNull(f(k, "list"));
		field(InputType.TYPE_CLASS_TEXT);
		ev(v, MotionEvent.ACTION_DOWN, x, keys + 100, PEN);
		lay();
		page = (HandPage) f(k, "list");
		press("Retour aux lettres");
		ev(v, MotionEvent.ACTION_MOVE, x + 30, keys + 100, PEN);
		ev(v, MotionEvent.ACTION_UP, x + 30, keys + 100, PEN);
		Assert.assertNull(f(k, "list"));
		area();
		ev(v, MotionEvent.ACTION_DOWN, x, keys + 100, PEN);
		ev(v, MotionEvent.ACTION_CANCEL, x, keys + 100, PEN);
		Assert.assertSame(page, f(k, "list"));
	}

	/** What is selected is replaced as it stands, without a space before. */
	@Test
	public void aWordTakesThePlaceOfWhatIsSelected() throws Exception {
		open();
		k.f.e.append("un deux");
		select(3, 7);
		area();
		v.shift = 0;
		inked("trois");
		eq("un trois");
	}

	/** A name read in small letters gets its capital back, and is offered once. */
	@Test
	public void aNameKeepsItsCapital() throws Exception {
		open();
		Names all = new Names();
		all.add("Kowalczyk");
		all.add("Rose");
		((Names.Reader) f(k, "named")).ended(null, all);
		area();
		v.shift = 0;
		k.wrote(new ergopti.handwriting.Ink());
		wait_();
		inked("kowalczyk");
		eq("Kowalczyk");
		k.f.e.clear();
		inked("Rose", "ruse");
		eq("Rose");
	}
}

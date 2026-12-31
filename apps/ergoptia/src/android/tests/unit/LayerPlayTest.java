package keyboard;

import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import android.view.accessibility.AccessibilityManager;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.accessibility.AccessibilityNodeProvider;
import java.util.TreeMap;
import java.util.concurrent.TimeUnit;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.Shadows;
import org.robolectric.shadows.ShadowLooper;

/** The layer under the thumb with the layers a user makes, other keys that open it, and hands that do something else. */
public class LayerPlayTest extends Bench {

	private final TreeMap<Integer, float[]> down = new TreeMap<Integer, float[]>();

	private void open(String text) throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.commit();
		ready();
		k.f.e.append(text);
		android.text.Selection.setSelection(k.f.e, text.length());
		v.shift = 0;
		lay();
	}

	private void wait(int ms) {
		ShadowLooper.idleMainLooper(ms, TimeUnit.MILLISECONDS);
	}

	private void send(int action, int finger) {
		int n = down.size(),
			i = 0,
			which = 0;
		MotionEvent.PointerProperties[] who = new MotionEvent.PointerProperties[n];
		MotionEvent.PointerCoords[] where = new MotionEvent.PointerCoords[n];
		for (int id : down.keySet()) {
			who[i] = new MotionEvent.PointerProperties();
			who[i].id = id;
			where[i] = new MotionEvent.PointerCoords();
			where[i].x = down.get(id)[0];
			where[i].y = down.get(id)[1];
			if (id == finger) which = i;
			i++;
		}
		int what =
			action == MotionEvent.ACTION_MOVE
				? action
				: n == 1
					? action
					: (action == MotionEvent.ACTION_DOWN ? MotionEvent.ACTION_POINTER_DOWN : MotionEvent.ACTION_POINTER_UP) |
						(which << MotionEvent.ACTION_POINTER_INDEX_SHIFT);
		long t = SystemClock.uptimeMillis();
		MotionEvent e = MotionEvent.obtain(t, t, what, n, who, where, 0, 0, 1, 1, 0, 0, 0, 0);
		v.onTouchEvent(e);
		e.recycle();
	}

	private void lands(int finger, float[] at) {
		down.put(finger, at);
		send(MotionEvent.ACTION_DOWN, finger);
	}

	private void moves(int finger, float dx, float dy) {
		float[] at = down.get(finger);
		down.put(finger, new float[] { at[0] + dx, at[1] + dy });
		send(MotionEvent.ACTION_MOVE, finger);
	}

	private void lifts(int finger) {
		send(MotionEvent.ACTION_UP, finger);
		down.remove(finger);
	}

	private void hold() throws Exception {
		lands(0, at(Board.SPACE, null));
		wait(500);
	}

	private void strikes(float[] at) {
		lands(1, at);
		wait(20);
		lifts(1);
	}

	private LayerTouch layer() throws Exception {
		return (LayerTouch) g("layer");
	}

	private void gives(String code, String what) throws Exception {
		Navigation.change(k, k.layout().id, code, what);
	}

	private void draws() throws Exception {
		lay();
		shot(fr, "layer_edges");
	}

	/** The keys at the place of one, whatever they write. */
	private float[] key(int kind) throws Exception {
		return at(kind, null);
	}

	/** A key of the layer without anything to do, one the phone cannot do, one that counts and one that is sent. */
	@Test
	public void theKeysOfTheUser() throws Exception {
		open("abcdefgh");
		gives("KeyJ", null);
		gives("KeyK", "phone:fly");
		gives("KeyL", "repeat_count:3");
		gives("KeyM", "arrow_left");
		gives("KeyF", "keystroke:F5");
		hold();
		strikes(at(Board.CHAR, "KeyJ"));
		strikes(at(Board.CHAR, "KeyK"));
		eq("abcdefgh");
		strikes(at(Board.CHAR, "KeyL"));
		draws();
		strikes(at(Board.CHAR, "KeyF"));
		strikes(at(Board.CHAR, "KeyL"));
		lands(1, at(Board.CHAR, "KeyM"));
		wait(100);
		draws();
		lifts(1);
		Assert.assertEquals(5, android.text.Selection.getSelectionEnd(k.f.e));
		lands(1, at(Board.CHAR, "KeyM"));
		wait(1500);
		lifts(1);
		Assert.assertEquals("it goes on", 0, android.text.Selection.getSelectionEnd(k.f.e));
		lifts(0);
		eq("abcdefgh");
		Assert.assertEquals(LayerTouch.NONE, layer().open());
	}

	/** Once the layer served, the thumb that slides moves nothing; before, a slide keeps it a slide. */
	@Test
	public void theThumbSlidesAfterTheLayer() throws Exception {
		open("abcdefgh");
		hold();
		strikes(at(Board.CHAR, "KeyM"));
		int now = android.text.Selection.getSelectionEnd(k.f.e);
		moves(0, -250, 0);
		moves(0, -50, 0);
		Assert.assertEquals(now, android.text.Selection.getSelectionEnd(k.f.e));
		lifts(0);
		eq("abcdefgh");
		// Another finger opens the layer after a slide: it plays at once.
		lands(0, key(Board.SPACE));
		wait(50);
		moves(0, -250, 0);
		moves(0, -50, 0);
		strikes(at(Board.CHAR, "KeyM"));
		lifts(0);
		Assert.assertEquals(0, android.text.Selection.getSelectionEnd(k.f.e));
		eq("abcdefgh");
	}

	/** A slide after Shift selects, whether Space opens a layer or not. */
	@Test
	public void aSlideThatSelects() throws Exception {
		open("abcdefgh");
		Store.prefs(k).edit().putBoolean(KeyboardView.GLIDE_FAR, true).commit();
		for (String opens : new String[] { LayerTouch.NAVIGATION, LayerTouch.NONE }) {
			set(LayerTouch.KEY + "Space", opens);
			android.text.Selection.setSelection(k.f.e, 8);
			tap(Board.SHIFT, null);
			Assert.assertEquals(1, v.shift);
			lands(0, key(Board.SPACE));
			wait(50);
			moves(0, -250, 0);
			moves(0, -50, 0);
			lifts(0);
			Assert.assertTrue(opens, android.text.Selection.getSelectionEnd(k.f.e) < 8);
			Assert.assertEquals(opens, 0, v.shift);
			eq("abcdefgh");
		}
	}

	/** The keys that are no letter keep their work under the layer. */
	@Test
	public void theOtherKeysUnderIt() throws Exception {
		open("abc");
		hold();
		strikes(key(Board.ENTER));
		eq("abc\n");
		Assert.assertNull(layer().deed(keyAt(Board.BACK)));
		lands(1, key(Board.BACK));
		wait(1500);
		lifts(1);
		eq("");
		// The key of the signs leaves the layer.
		lifts(0);
		Store.choose(k, "qwerty");
		wait(0);
		lay();
		hold();
		strikes(key(Board.PAGE));
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		lifts(0);
	}

	private Board.Key keyAt(int kind) throws Exception {
		for (Board.Key q : ((Board) g("board")).keys) if (q.kind == kind) return q;
		throw new AssertionError(kind);
	}

	/** The digits have their place in the layers, like the row of a computer. */
	@Test
	public void theDigitsOfTheRow() throws Exception {
		open("abc");
		set("digits", "true");
		Board.Key digit = new Board.Key(Board.TEXT, "4", 0, 0, 1);
		digit.code = "4";
		Assert.assertEquals("Digit4", LayerTouch.place(digit));
		digit.code = "é";
		Assert.assertNull(LayerTouch.place(digit));
		digit.code = "44";
		Assert.assertNull(LayerTouch.place(digit));
		digit.code = "4";
		digit.label = "quatre";
		Assert.assertNull(LayerTouch.place(digit));
	}

	/** Any letter may open it; a quick slide on it is still its slide, and a sliding word still a word. */
	@Test
	public void aLetterOpensIt() throws Exception {
		open("abc");
		set(LayerTouch.KEY + "KeyF", LayerTouch.NAVIGATION);
		lands(0, at(Board.CHAR, "KeyF"));
		wait(500);
		Assert.assertEquals(LayerTouch.NAVIGATION, layer().open());
		Assert.assertTrue(layer().isHeld());
		draws();
		lifts(0);
		Assert.assertFalse(layer().isHeld());
		eq("abc" + ((Layout) g("layout")).at("KeyF", 0));
		Store.prefs(k).edit().putBoolean("swipe", true).commit();
		wait(100);
		lands(0, at(Board.CHAR, "KeyF"));
		wait(20);
		moves(0, 0, -100);
		Assert.assertFalse(layer().isHeld());
		lifts(0);
		Assert.assertEquals(LayerTouch.NONE, layer().open());
	}

	/** The bar works over the open layer; touched before it opens, the key that was held only writes. */
	@Test
	public void theBarOverIt() throws Exception {
		open("abc");
		float[] bar = { W / 2f, (float) (double) (Float) g("barTop") + ((Number) g("bar")).floatValue() / 2 };
		lands(0, key(Board.SPACE));
		wait(20);
		lands(1, bar);
		Assert.assertFalse(layer().isHeld());
		lifts(1);
		lifts(0);
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		hold();
		lands(1, bar);
		lifts(1);
		Assert.assertEquals(LayerTouch.NAVIGATION, layer().open());
		lifts(0);
		Assert.assertEquals(LayerTouch.NONE, layer().open());
	}

	/** The key that was held only writes once the bar was touched, and its slide moves the cursor again. */
	@Test
	public void aSlideOnceTheBarWasTouched() throws Exception {
		open("abcdefgh");
		float[] bar = { W / 2f, ((Number) g("barTop")).floatValue() + ((Number) g("bar")).floatValue() / 2 };
		lands(0, key(Board.SPACE));
		wait(20);
		lands(1, bar);
		lifts(1);
		moves(0, -250, 0);
		moves(0, -50, 0);
		lifts(0);
		Assert.assertTrue(android.text.Selection.getSelectionEnd(k.f.e) < 8);
		eq("abcdefgh ");
	}

	/** Without a layer on Space, a slide is only a slide. */
	@Test
	public void aSlideWithoutALayer() throws Exception {
		open("abcdefgh");
		set(LayerTouch.KEY + "Space", LayerTouch.NONE);
		lands(0, key(Board.SPACE));
		wait(50);
		moves(0, -250, 0);
		moves(0, -50, 0);
		lifts(0);
		Assert.assertTrue(android.text.Selection.getSelectionEnd(k.f.e) < 8);
		eq("abcdefgh");
	}

	/** A word drawn from a letter that opens a layer is still a word. */
	@Test
	public void aWordDrawnFromIt() throws Exception {
		open("");
		set(LayerTouch.KEY + "KeyF", LayerTouch.NAVIGATION);
		v.drawable = true;
		for (String code : new String[] { "KeyF", "KeyJ" }) {
			lands(0, at(Board.CHAR, code));
			wait(20);
			moves(0, code.equals("KeyF") ? 200 : -200, 0);
			moves(0, code.equals("KeyF") ? 100 : -100, 0);
			wait(600);
			Assert.assertFalse(code, layer().isHeld());
			Assert.assertEquals(code, LayerTouch.NONE, layer().open());
			lifts(0);
		}
	}

	/** The edge of the bar next to the button that hides the keys is the row beside it, over an open layer too. */
	@Test
	public void theEdgeOfTheBar() throws Exception {
		open("abcdefgh");
		draws();
		android.graphics.RectF hides = (android.graphics.RectF) g("hideBox");
		float top = ((Number) g("barTop")).floatValue(),
			high = ((Number) g("bar")).floatValue();
		Assert.assertTrue("a button hides the keys", hides.width() > 0);
		hold();
		strikes(new float[] { hides.centerX(), top > 0 ? top + 1 : top + high - 1 });
		Assert.assertTrue("it stays open", layer().isHeld());
		lifts(0);
		Assert.assertEquals(LayerTouch.NONE, layer().open());
	}

	/** A finger in the gap that keeps Backspace away from the letters does nothing to the layer: the thumb used no key, so it wrote its space. */
	@Test
	public void beforeBackspace() throws Exception {
		open("abcdefgh");
		Store.prefs(k).edit().putInt(KeyboardView.BACK_GAP, 40).commit();
		lay();
		Board.Key back = keyAt(Board.BACK);
		float unit = ((Number) g("unit")).floatValue(),
			before = ((Number) g("side")).floatValue() + (back.x - back.freed / 2) * unit;
		Assert.assertTrue("no gap", back.freed > 0);
		hold();
		strikes(new float[] { before, at(Board.BACK, null)[1] });
		Assert.assertTrue(layer().isHeld());
		lifts(0);
		eq("abcdefgh ");
	}

	/** The bar alone opens no layer. */
	@Test
	public void theBarAloneOpensNone() throws Exception {
		open("abc");
		v.alone("ctrl");
		lay();
		float[] at = { W / 2f, ((Number) g("barTop")).floatValue() + 5 };
		lands(0, at);
		lands(1, new float[] { at[0] + 100, at[1] });
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		lifts(1);
		lifts(0);
	}

	/** A space bar too narrow for the lock leaves it out. */
	@Test
	public void aNarrowSpaceBar() throws Exception {
		open("abc");
		W = 250;
		lay();
		lands(0, key(Board.SPACE));
		lifts(0);
		wait(100);
		hold();
		lifts(0);
		Assert.assertTrue(layer().isLocked());
		float wide = keyAt(Board.SPACE).w * ((Number) g("unit")).floatValue();
		Assert.assertTrue("" + wide, wide < Shared.Tuning.LAYER_HOLD_LOCK * k.getResources().getDisplayMetrics().density);
		draws();
	}

	/** Beside the block that edits, both hands keep their halves without the gap between them. */
	@Test
	@org.robolectric.annotation.Config(qualifiers = "w1280dp-h800dp-land-notnight-160dpi")
	public void besideTheBlock() throws Exception {
		start(1280);
		Mode.SPLIT.use(Store.prefs(k));
		set("centerOpen", "");
		draws();
		float apart = ((Board) g("board")).width;
		v.aside(300);
		draws();
		Assert.assertTrue(((Board) g("board")).width < apart);
	}

	/** The sound of what is heard, as the buttons of the phone change it; and the layouts, when only one was used. */
	@Test
	public void theActionsOfTheKeyboard() throws Exception {
		open("abc");
		android.media.AudioManager sound = (android.media.AudioManager) k.getSystemService(
			android.content.Context.AUDIO_SERVICE
		);
		int music = android.media.AudioManager.STREAM_MUSIC,
			before = sound.getStreamVolume(music);
		k.act("volumeup");
		k.act("volumedown");
		k.act("mute");
		Assert.assertTrue(sound.getStreamVolume(music) <= before);
		String now = Store.layout(k).id;
		Store.prefs(k).edit().remove("last").commit();
		k.act("nextlayout");
		k.act("lastlayout");
		Assert.assertEquals("only one was used", now, Store.layout(k).id);
		Store.choose(k, "qwerty");
		Store.choose(k, now);
		k.act("nextlayout");
		Assert.assertNotEquals("the one left the longest ago", now, Store.layout(k).id);
		eq("abc");
	}

	/** Android takes a finger back, as for a palm: nothing stays open. */
	@Test
	public void aFingerTakenBack() throws Exception {
		open("abc");
		java.lang.reflect.Method drop = KeyboardView.class.getDeclaredMethod("drop", int.class);
		drop.setAccessible(true);
		drop.invoke(v, 7);
		hold();
		drop.invoke(v, 0);
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		down.clear();
		hold();
		lands(1, at(Board.CHAR, "KeyM"));
		drop.invoke(v, 1);
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		eq("abc");
	}

	/** While AltGr, the signs or a dead key wait, a held space bar is a space bar. */
	@Test
	public void itWaitsForTheOtherLayers() throws Exception {
		open("abc");
		v.alt = 1;
		lay();
		hold();
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		lifts(0);
		v.alt = 0;
		Store.choose(k, "qwerty");
		wait(0);
		lay();
		tap(Board.PAGE, null);
		Assert.assertEquals(true, g("sym"));
		hold();
		Assert.assertEquals(LayerTouch.NONE, layer().open());
		lifts(0);
	}

	/** Kept open, a screen reader hears what each key does there and presses it; a letter comes too late to be typed. */
	@Test
	public void aScreenReaderHearsIt() throws Exception {
		open("abc");
		gives("KeyJ", null);
		android.app.Application app = org.robolectric.RuntimeEnvironment.getApplication();
		Shadows.shadowOf((AccessibilityManager) app.getSystemService("accessibility")).setEnabled(true);
		lands(0, key(Board.SPACE));
		lifts(0);
		wait(100);
		hold();
		// A finger that lifts after the thumb types nothing on a layer that stays.
		lands(1, at(Board.CHAR, "KeyJ"));
		lifts(0);
		lifts(1);
		Assert.assertTrue(layer().isLocked());
		draws();
		AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		int all = n.createAccessibilityNodeInfo(View.NO_ID).getChildCount();
		boolean letter = false,
			moved = false;
		String left = Gestes.name(k, "left");
		for (int i = 0; i < all; i++) {
			String name = "" + n.createAccessibilityNodeInfo(i).getContentDescription();
			letter |= name.startsWith(Shared.Navigation.LETTER);
			if (moved || !name.startsWith(left)) continue;
			n.performAction(i, AccessibilityNodeInfo.ACTION_CLICK, null);
			moved = true;
		}
		Assert.assertTrue("a key that writes its letter", letter);
		Assert.assertTrue(left, moved);
		Assert.assertEquals(k.f.e.length() - 1, android.text.Selection.getSelectionEnd(k.f.e));
		for (int i = 0; i < all; i++) {
			String name = "" + n.createAccessibilityNodeInfo(i).getContentDescription();
			if (name.startsWith("Entrée")) n.performAction(i, AccessibilityNodeInfo.ACTION_CLICK, null);
		}
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().contains("\n"));
		Shadows.shadowOf((AccessibilityManager) app.getSystemService("accessibility")).setEnabled(false);
	}

	/** In a mirror, a key alone in its row keeps its place, and the board is read once. */
	@Test
	public void theMirrorIsReadOnce() throws Exception {
		open("abc");
		Store.prefs(k).edit().putBoolean(LayerTouch.MIRROR, true).commit();
		hold();
		draws();
		draws();
		Board board = (Board) g("board");
		for (Board.Key q : board.keys) if (LayerTouch.place(q) != null) layer().deed(q);
		Assert.assertEquals(LayerTouch.NAVIGATION, layer().open());
		lifts(0);
	}

	/** Three fingers: the one that lifts is not the one that waits. */
	@Test
	public void theFingerThatWaitsIsNotTheOneThatLifts() {
		final StringBuilder said = new StringBuilder();
		LayerHold hold = new LayerHold(
			new LayerHold.Host() {
				public void opens() {
					said.append("opens ");
				}

				public void acts(int finger) {
					said.append("acts").append(finger).append(' ');
				}

				public void closes() {
					said.append("closes ");
				}

				public void taps() {
					said.append("taps ");
				}

				public void types(int finger) {
					said.append("types").append(finger).append(' ');
				}
			},
			0,
			200,
			80
		);
		hold.at(200);
		Assert.assertTrue(hold.lands(1, 210));
		hold.lifts(2, 220);
		hold.lifts(1, 230);
		hold.ends(240);
		Assert.assertEquals("opens acts1 closes ", said.toString().replace("taps ", ""));
	}
}

package keyboard;

import android.content.Context;
import android.graphics.*;
import android.media.*;
import android.os.*;
import android.text.InputType;
import android.view.*;
import android.view.accessibility.*;
import android.widget.FrameLayout;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.*;

/** The keyboard for who does not see it, or presses one switch: accents, states, exploration and passwords. */
public class ReaderTest extends Bench {

	private static final int ENTER = MotionEvent.ACTION_HOVER_ENTER,
		MOVE = MotionEvent.ACTION_HOVER_MOVE,
		LEAVE = MotionEvent.ACTION_HOVER_EXIT;
	private final List<String> told = new ArrayList<>();

	@Before
	public void open() throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.commit();
		ShadowLooper.idleMainLooper();
		v.shift = 0;
		ViewGroup above = new FrameLayout(k);
		above.addView(fr);
		// Only a view of a window counts the time a finger stays.
		Robolectric.buildActivity(android.app.Activity.class).setup().get().setContentView(above);
		ShadowLooper.idleMainLooper();
		lay();
		fr.setAccessibilityDelegate(
			new View.AccessibilityDelegate() {
				@Override
				public boolean onRequestSendAccessibilityEvent(ViewGroup host, View child, AccessibilityEvent e) {
					if (e.getEventType() == AccessibilityEvent.TYPE_ANNOUNCEMENT) told.add(e.getText().get(0).toString());
					return false;
				}
			}
		);
		Shadows.shadowOf((AccessibilityManager) k.getSystemService(Context.ACCESSIBILITY_SERVICE)).setEnabled(true);
		draw();
	}

	private void draw() {
		v.draw(new Canvas(Bitmap.createBitmap(v.getWidth(), v.getHeight(), Bitmap.Config.ARGB_8888)));
	}

	private AccessibilityNodeProvider nodes() {
		return v.getAccessibilityNodeProvider();
	}

	private int count() {
		return nodes().createAccessibilityNodeInfo(View.NO_ID).getChildCount();
	}

	private int find(String name) {
		for (int i = 0; i < count(); i++) if (
			name.equals("" + nodes().createAccessibilityNodeInfo(i).getContentDescription())
		) return i;
		return -1;
	}

	private AccessibilityNodeInfo node(String name) {
		Assert.assertTrue("no " + name, find(name) >= 0);
		return nodes().createAccessibilityNodeInfo(find(name));
	}

	private void hover(int action, float x, float y) {
		long t = SystemClock.uptimeMillis();
		v.dispatchHoverEvent(MotionEvent.obtain(t, t, action, x, y, 0));
	}

	private Rect place(String name) {
		Rect r = new Rect();
		node(name).getBoundsInParent(r);
		return r;
	}

	/** Each accent is an action of its letter, which TalkBack lists in its menu and a switch reaches. */
	@Test
	public void accentsAsActions() {
		int done = 0;
		for (AccessibilityNodeInfo.AccessibilityAction a : node("e").getActionList())
			if ("ê".contentEquals("" + a.getLabel())) {
				Assert.assertTrue(nodes().performAction(find("e"), a.getId(), null));
				done++;
			}
		Assert.assertEquals(1, done);
		eq("ê");
		text("deux mots");
		for (AccessibilityNodeInfo.AccessibilityAction a : node("Effacer").getActionList())
			if ("Effacer le mot".contentEquals("" + a.getLabel())) nodes().performAction(find("Effacer"), a.getId(), null);
		eq("deux ");
	}

	private void text(String s) {
		k.f.e.clear();
		k.f.e.append(s);
		android.text.Selection.setSelection(k.f.e, s.length());
		k.onUpdateSelection(0, 0, s.length(), s.length(), -1, -1);
	}

	/** Two taps and a hold open the accents, alone on the keyboard until one is taken or the key closes them. */
	@Test
	public void longPress() throws Exception {
		Assert.assertTrue(node("e").isLongClickable());
		int all = count();
		Assert.assertTrue(nodes().performAction(find("e"), AccessibilityNodeInfo.ACTION_LONG_CLICK, null));
		Assert.assertTrue(count() < all);
		Assert.assertEquals(-1, find("a"));
		draw();
		shot(fr, "reader-accents");
		nodes().performAction(find("Fermer"), AccessibilityNodeInfo.ACTION_CLICK, null);
		Assert.assertEquals(all, count());
		eq("");
		nodes().performAction(find("e"), AccessibilityNodeInfo.ACTION_LONG_CLICK, null);
		nodes().performAction(find("è"), AccessibilityNodeInfo.ACTION_CLICK, null);
		eq("è");
		Assert.assertEquals(all, count());
	}

	/** A finger that explores writes when it lifts; one that stays on a letter opens its accents and goes on to one. */
	@Test
	public void explores() {
		Rect n = place("n"),
			e = place("e");
		hover(ENTER, n.centerX(), n.centerY());
		hover(LEAVE, n.centerX(), n.centerY());
		eq("n");
		hover(ENTER, n.centerX(), n.centerY());
		hover(MOVE, e.centerX(), e.centerY());
		ShadowLooper.idleMainLooper(Spoken.STAY_MS + 50, java.util.concurrent.TimeUnit.MILLISECONDS);
		// The layout has no key for this one: only the letter held gives it.
		Rect to = place("ë");
		Assert.assertEquals("the others are out of the way", -1, find("a"));
		hover(MOVE, to.centerX(), to.centerY());
		hover(LEAVE, to.centerX(), to.centerY());
		eq("në");
		// A finger that left before opens nothing.
		hover(ENTER, e.centerX(), e.centerY());
		hover(LEAVE, e.centerX(), v.getHeight() + 5);
		ShadowLooper.idleMainLooper(Spoken.STAY_MS + 50, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertTrue(find("a") >= 0);
		// In the gap between two keys, the nearest one; beyond the keyboard, none.
		hover(ENTER, n.right + 1, n.centerY());
		hover(LEAVE, n.right + 1, n.centerY());
		Assert.assertEquals(3, k.f.e.length());
		hover(ENTER, n.centerX(), n.centerY());
		hover(LEAVE, n.centerX(), v.getHeight() + 5);
		Assert.assertEquals("nothing outside", 3, k.f.e.length());
		Store.prefs(k).edit().putBoolean(Spoken.LIFT, false).commit();
		hover(ENTER, n.centerX(), n.centerY());
		hover(LEAVE, n.centerX(), n.centerY());
		Assert.assertEquals("two taps instead", 3, k.f.e.length());
	}

	/** The case of a word, a new line where Enter sends, and what a key without a long press answers. */
	@Test
	public void otherLongPresses() throws Exception {
		text("mot");
		Assert.assertTrue(nodes().performAction(find("Majuscule"), AccessibilityNodeInfo.ACTION_LONG_CLICK, null));
		eq("Mot");
		Assert.assertFalse(nodes().performAction(find("Effacer"), AccessibilityNodeInfo.ACTION_LONG_CLICK, null));
		Assert.assertFalse(nodes().performAction(find("Effacer"), 0x7e000063, null));
		k.i.imeOptions = android.view.inputmethod.EditorInfo.IME_ACTION_SEND;
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE);
		for (AccessibilityNodeInfo.AccessibilityAction a : node("Envoyer").getActionList())
			if ("Aller à la ligne".contentEquals("" + a.getLabel())) nodes().performAction(find("Envoyer"), a.getId(), null);
		eq("\n");
	}

	/** The buttons of the bar answer as the keys do. */
	@Test
	public void theBar() throws Exception {
		draw();
		nodes().performAction(find("Presse-papiers"), AccessibilityNodeInfo.ACTION_CLICK, null);
		Assert.assertTrue(fr.getChildAt(fr.getChildCount() - 1) instanceof ClipPage);
		k.close();
		nodes().performAction(find("Réglages du clavier"), AccessibilityNodeInfo.ACTION_CLICK, null);
		Assert.assertEquals(
			Reglages.class.getName(),
			Shadows.shadowOf(RuntimeEnvironment.getApplication()).getNextStartedActivity().getComponent().getClassName()
		);
	}

	/** Shift, its lock, the page and the layout are told once, when they change. */
	@Test
	public void states() throws Exception {
		Assert.assertEquals("[Ergopti, Lettres, Minuscules]", told.toString().replaceAll("^\\[[^,]*,", "[Ergopti,"));
		told.clear();
		draw();
		Assert.assertTrue("" + told, told.isEmpty());
		nodes().performAction(find("Majuscule"), AccessibilityNodeInfo.ACTION_CLICK, null);
		draw();
		nodes().performAction(find("Majuscule, active"), AccessibilityNodeInfo.ACTION_CLICK, null);
		draw();
		v.shift = 0;
		draw();
		field(InputType.TYPE_CLASS_PHONE);
		draw();
		tap(Board.PAGE, null);
		draw();
		Assert.assertEquals("[Majuscule, Majuscules bloquées, Minuscules, Chiffres, Lettres]", told.toString());
		told.clear();
		Store.prefs(k).edit().putBoolean(Spoken.STATE, false).commit();
		v.shift = 2;
		draw();
		Assert.assertTrue(told.isEmpty());
	}

	/** A password is not told to the room: only with headphones, or when the user asks for it. */
	@Test
	public void passwords() throws Exception {
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		draw();
		Assert.assertEquals(-1, find("n"));
		Assert.assertTrue(find("Touche masquée") >= 0);
		Assert.assertTrue("the other keys are no secret", find("Effacer") >= 0);
		Assert.assertTrue("" + told, told.toString().contains("sans casque"));
		AudioManager m = (AudioManager) k.getSystemService(Context.AUDIO_SERVICE);
		AudioDeviceInfo d = AudioDeviceInfoBuilder.newBuilder().setType(AudioDeviceInfo.TYPE_WIRED_HEADPHONES).build();
		Shadows.shadowOf(m).setOutputDevices(Collections.singletonList(d));
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		Assert.assertTrue(find("n") >= 0);
		Shadows.shadowOf(m).setOutputDevices(Collections.<AudioDeviceInfo>emptyList());
		Store.prefs(k).edit().putBoolean(Spoken.SECRET, true).commit();
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		Assert.assertTrue(find("n") >= 0);
	}

	/** Every text drawn on a key reaches the contrast of the strictest level, in each theme by day and by night. */
	@Test
	public void contrast() {
		for (String night : new String[] { "+notnight", "+night" }) {
			RuntimeEnvironment.setQualifiers(night);
			for (String t : Palette.THEMES) {
				Store.prefs(k).edit().putString("theme", t).commit();
				Palette q = Palette.of(RuntimeEnvironment.getApplication());
				Assert.assertTrue(night + t, Palette.contrast(q.dim, q.key) >= Palette.TEXT - .05);
				Assert.assertTrue(night + t, Palette.contrast(q.ink, q.key) >= Palette.TEXT - .05);
			}
		}
	}

	/** Beyond the four edges nothing is written nor opened, wherever the finger came from. */
	@Test
	public void beyondTheEdges() {
		Rect e = place("e");
		int all = count();
		for (int[] at : new int[][] {
			{ -4, e.centerY() },
			{ v.getWidth() + 4, e.centerY() },
			{ e.centerX(), -4 },
			{ e.centerX(), v.getHeight() + 4 },
		}) {
			hover(ENTER, e.centerX(), e.centerY());
			hover(MOVE, at[0], at[1]);
			ShadowLooper.idleMainLooper(Spoken.STAY_MS + 50, java.util.concurrent.TimeUnit.MILLISECONDS);
			hover(LEAVE, at[0], at[1]);
			eq("");
			Assert.assertEquals("nothing opened", all, count());
		}
	}

	/** A finger rests on a key while the keys change under it: the one it had is gone, and opens nothing. */
	@Test
	public void keysThatLeft() {
		Rect n = place("n");
		int last = find("n");
		hover(ENTER, n.centerX(), n.centerY());
		nodes().performAction(find("e"), AccessibilityNodeInfo.ACTION_LONG_CLICK, null);
		int few = count();
		Assert.assertTrue("fewer than the key it had", few <= last);
		ShadowLooper.idleMainLooper(Spoken.STAY_MS + 50, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertEquals("the accents stay", few, count());
		nodes().performAction(last, AccessibilityNodeInfo.ACTION_CLICK, null);
		eq("");
	}

	/** A keyboard out of its window has nobody to tell, and says everything again once it is back. */
	@Test
	public void outOfItsWindow() {
		ViewGroup above = (ViewGroup) v.getParent();
		int at = above.indexOfChild(v);
		above.removeView(v);
		told.clear();
		Assert.assertTrue(nodes().performAction(find("n"), AccessibilityNodeInfo.ACTION_CLICK, null));
		eq("n");
		above.addView(v, at);
		draw();
		Assert.assertTrue(find("n") >= 0);
	}
}

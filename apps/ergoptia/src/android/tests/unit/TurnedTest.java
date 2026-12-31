package keyboard;

import java.util.concurrent.TimeUnit;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.shadows.ShadowLooper;

/** The screen turns: the page is made anew meanwhile, and nothing is asked of it until Android knows the keys are there. */
public class TurnedTest extends Bench {

	private int asked;

	/** The field, whose questions are counted. */
	private final class Counted extends Fake {

		Counted(String text) {
			super(v);
			e.append(text);
			android.text.Selection.setSelection(e, text.length());
		}

		@Override
		public CharSequence getTextBeforeCursor(int n, int flags) {
			asked++;
			return super.getTextBeforeCursor(n, flags);
		}

		@Override
		public android.view.inputmethod.SurroundingText getSurroundingText(int before, int after, int flags) {
			asked++;
			return super.getSurroundingText(before, after, flags);
		}

		@Override
		public CharSequence getSelectedText(int flags) {
			asked++;
			return super.getSelectedText(flags);
		}

		@Override
		public CharSequence getTextAfterCursor(int n, int flags) {
			asked++;
			return super.getTextAfterCursor(n, flags);
		}

		@Override
		public int getCursorCapsMode(int modes) {
			asked++;
			return super.getCursorCapsMode(modes);
		}
	}

	private void turning(boolean now) throws Exception {
		java.lang.reflect.Field f = Clavier.class.getDeclaredField("turning");
		f.setAccessible(true);
		f.set(k, now);
	}

	/** What a wide screen on its side has of its own holds as soon as the phone turns, and the word being written stays. */
	@Test
	public void theExceptionsOfTheScreenHold() throws Exception {
		start(1170);
		ready();
		android.content.SharedPreferences f = Store.file(k);
		f.edit().putInt("hold", 400).putInt("wide_side@hold", 250).commit();
		k.f = new Counted("bonj");
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		Assert.assertEquals(400, Store.prefs(k).getInt("hold", 0));
		android.content.res.Configuration side = new android.content.res.Configuration(k.getResources().getConfiguration());
		side.screenWidthDp = 860;
		side.screenHeightDp = 390;
		k.onConfigurationChanged(side);
		ShadowLooper.idleMainLooper(400, TimeUnit.MILLISECONDS);
		Assert.assertEquals(250, Store.prefs(k).getInt("hold", 0));
		Assert.assertEquals("bonj", k.f.e.toString());
		// The limit moved past this screen: it is narrow at once.
		f.edit().putInt(Situation.FROM, 900).commit();
		side.screenWidthDp = 850;
		k.onConfigurationChanged(side);
		Assert.assertEquals(400, Store.prefs(k).getInt("hold", 0));
	}

	@Test
	public void nothingIsAskedWhileTheScreenTurns() throws Exception {
		start(1170);
		ready();
		k.f = new Counted("je v");
		turning(true);
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		Assert.assertEquals(0, asked);
		turning(false);
		k.onConfigurationChanged(k.getResources().getConfiguration());
		int now = asked;
		ShadowLooper.idleMainLooper(400, TimeUnit.MILLISECONDS);
		Assert.assertTrue("then the bar answers to the text again", asked > now);
		Assert.assertTrue(bar(), bar().contains("veux") || bar().contains("vais"));
	}

	/** The former keys tell their new height at once, and those of the new shape are there before anything is drawn. */
	@Test
	public void theFormerKeysAnswerFirst() throws Exception {
		start(1170);
		ready();
		k.f = new Counted("je v");
		KeyboardView before = v;
		Object frame = f(k, "frame");
		java.util.List<Tip> tips = before.tips;
		turning(true);
		Assert.assertSame("no key is made while Android waits", frame, k.onCreateInputView());
		Assert.assertNull("free for the new window", ((android.view.View) frame).getParent());
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		Assert.assertSame("nor is the bar", tips, before.tips);
		turning(false);
		k.setInputView((android.view.View) frame);
		k.onConfigurationChanged(k.getResources().getConfiguration());
		Assert.assertSame("they are measured first", before, f(k, "view"));
		Assert.assertTrue("and are not drawn", ((android.view.View) frame).getViewTreeObserver().dispatchOnPreDraw());
		KeyboardView now = (KeyboardView) f(k, "view");
		Assert.assertNotSame("the keys of the new shape", before, now);
		Assert.assertNotNull("in the window", ((android.view.View) f(k, "frame")).getParent());
		Assert.assertNotNull("ready for the field", ((android.view.View) f(k, "frame")).getBackground());
		Assert.assertEquals("and the page is not asked yet", 0, asked);
		// Android may ask twice, and the field may be gone meanwhile.
		turning(true);
		Object same = k.onCreateInputView();
		Assert.assertSame(same, k.onCreateInputView());
		turning(false);
		k.setInputView((android.view.View) same);
		k.onConfigurationChanged(k.getResources().getConfiguration());
		Assert.assertSame(same, f(k, "frame"));
		ShadowLooper.idleMainLooper(400, TimeUnit.MILLISECONDS);
		Assert.assertNotSame("even when nothing is drawn", same, f(k, "frame"));
		// Turned twice at once, it is drawn as soon as its keys are there.
		turning(true);
		same = k.onCreateInputView();
		turning(false);
		k.setInputView((android.view.View) same);
		k.onConfigurationChanged(k.getResources().getConfiguration());
		k.onConfigurationChanged(k.getResources().getConfiguration());
		android.view.ViewTreeObserver drawing = ((android.view.View) same).getViewTreeObserver();
		Assert.assertTrue(drawing.dispatchOnPreDraw());
		Assert.assertNotSame(same, f(k, "frame"));
		lay();
		Assert.assertFalse("never held for good", drawing.isAlive() && drawing.dispatchOnPreDraw());
		// A field that opens meanwhile gets its keys at once.
		turning(true);
		same = k.onCreateInputView();
		turning(false);
		k.setInputView((android.view.View) same);
		k.onStartInputView(k.i, false);
		Assert.assertNotSame(same, f(k, "frame"));
		// Without a turn the keys are made as ever.
		Assert.assertNotSame(f(k, "frame"), k.onCreateInputView());
	}

	private android.content.res.Configuration side(boolean yes) {
		android.content.res.Configuration c = new android.content.res.Configuration(k.getResources().getConfiguration());
		c.orientation = yes
			? android.content.res.Configuration.ORIENTATION_LANDSCAPE
			: android.content.res.Configuration.ORIENTATION_PORTRAIT;
		return c;
	}

	/** From its version 12 on, Android keeps the window: the keys see by themselves that the screen has another shape. */
	@Test
	public void theWindowIsKept() throws Exception {
		start(1170);
		ready();
		k.f = new Counted("je v");
		android.view.View frame = (android.view.View) f(k, "frame");
		k.onConfigurationChanged(side(false));
		Assert.assertFalse("the same shape", frame.getViewTreeObserver().dispatchOnPreDraw());
		Assert.assertSame(frame, f(k, "frame"));
		asked = 0;
		k.onConfigurationChanged(side(true));
		Assert.assertSame("measured first", frame, f(k, "frame"));
		Assert.assertTrue("not drawn", frame.getViewTreeObserver().dispatchOnPreDraw());
		Assert.assertNotSame("the keys of the new shape", frame, f(k, "frame"));
		Assert.assertEquals("the page is not asked yet", 0, asked);
		ShadowLooper.idleMainLooper(400, TimeUnit.MILLISECONDS);
		StringBuilder offered = new StringBuilder();
		for (Tip t : ((KeyboardView) f(k, "view")).tips) offered.append(t.label).append(' ');
		Assert.assertTrue("" + offered, offered.indexOf("veux") >= 0 || offered.indexOf("vais") >= 0);
	}

	/** Nobody sees the keys: they are made again when a field opens them. */
	@Test
	public void theHiddenKeysWait() throws Exception {
		start(1170);
		ready();
		Object frame = f(k, "frame");
		k.shown = false;
		k.onConfigurationChanged(side(true));
		ShadowLooper.idleMainLooper(400, TimeUnit.MILLISECONDS);
		Assert.assertSame(frame, f(k, "frame"));
		k.shown = true;
		k.onStartInputView(k.i, false);
		Assert.assertNotSame(frame, f(k, "frame"));
	}
}

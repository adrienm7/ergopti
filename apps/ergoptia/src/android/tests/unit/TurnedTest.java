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

	/** The former keys answer Android at once, and those of the new shape are there when it is done. */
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
		k.onConfigurationChanged(k.getResources().getConfiguration());
		KeyboardView now = (KeyboardView) f(k, "view");
		Assert.assertNotSame("the keys of the new shape", before, now);
		Assert.assertNotNull("in the window", ((android.view.View) f(k, "frame")).getParent());
		Assert.assertNotNull("ready for the field", ((android.view.View) f(k, "frame")).getBackground());
		Assert.assertEquals("and the page is not asked yet", 0, asked);
		// Android may ask twice, and the field may be gone meanwhile.
		turning(true);
		Object same = k.onCreateInputView();
		Assert.assertSame(same, k.onCreateInputView());
		k.onConfigurationChanged(k.getResources().getConfiguration());
		Assert.assertNotSame(same, f(k, "frame"));
		// Without a turn the keys are made as ever.
		Assert.assertNotSame(f(k, "frame"), k.onCreateInputView());
	}
}

package keyboard;

import android.graphics.Insets;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.widget.FrameLayout;
import org.junit.Assert;
import org.junit.Test;

/** The arrow and the globe Android 14 draws in our window without telling their height. */
public class SignsTest extends Bench {

	private static final int LINE = 24,
		/** What Android's two signs take, in dp, on a screen of one pixel per dp. */
		SIGNS = 48;

	/** Named as that of Android, which is how the keyboard knows it. */
	static class NavigationBarFrame extends FrameLayout {

		NavigationBarFrame(android.content.Context c) {
			super(c);
		}
	}

	private NavigationBarFrame drawn;

	private void adds() {
		drawn = new NavigationBarFrame(k);
		((ViewGroup) k.getWindow().getWindow().getDecorView()).addView(drawn);
	}

	private void tells() {
		fr.dispatchApplyWindowInsets(
			new WindowInsets.Builder()
				.setInsets(WindowInsets.Type.navigationBars(), Insets.of(0, 0, 0, LINE))
				.setInsets(WindowInsets.Type.captionBar(), Insets.NONE)
				.build()
		);
	}

	private boolean draws() {
		return fr.getViewTreeObserver().dispatchOnPreDraw();
	}

	@Test
	public void theyComeIntoOurBarWithTheRoomOfTheLineAlone() {
		start(1080);
		adds();
		tells();
		Assert.assertTrue(v.signs);
		Assert.assertEquals(View.GONE, drawn.getVisibility());
		Assert.assertEquals(LINE, fr.getPaddingBottom());
		// Android shows them again: the frame is hidden before it is seen.
		drawn.setVisibility(View.VISIBLE);
		draws();
		Assert.assertEquals(View.GONE, drawn.getVisibility());
	}

	@Test
	public void theyAreTakenWhenAndroidAddsThemLate() {
		start(1080);
		tells();
		Assert.assertFalse(v.signs);
		Assert.assertEquals(SIGNS, fr.getPaddingBottom());
		adds();
		draws();
		Assert.assertTrue(v.signs);
		Assert.assertEquals(View.GONE, drawn.getVisibility());
		Assert.assertEquals(LINE, fr.getPaddingBottom());
		// And their room comes back when Android takes them away, with its three buttons for instance.
		((ViewGroup) drawn.getParent()).removeView(drawn);
		draws();
		Assert.assertFalse(v.signs);
		Assert.assertEquals(SIGNS, fr.getPaddingBottom());
	}

	@Test
	public void theyStayBelowWithTheirRoomWhenChosen() {
		start(1080);
		Store.prefs(k).edit().putBoolean(Clavier.SIGNS_BELOW, true).commit();
		adds();
		tells();
		draws();
		Assert.assertFalse(v.signs);
		Assert.assertEquals(View.VISIBLE, drawn.getVisibility());
		Assert.assertEquals(SIGNS, fr.getPaddingBottom());
		Store.prefs(k).edit().putBoolean(Clavier.SIGNS_BELOW, false).commit();
		k.onStartInputView(k.i, false);
		Assert.assertEquals(LINE, fr.getPaddingBottom());
	}
}

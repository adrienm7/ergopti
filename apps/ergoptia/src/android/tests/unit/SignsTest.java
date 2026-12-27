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
		tells(Insets.of(0, 0, 0, LINE), 0);
	}

	private void tells(Insets bar, int band) {
		fr.dispatchApplyWindowInsets(
			new WindowInsets.Builder()
				.setInsets(WindowInsets.Type.navigationBars(), bar)
				.setInsets(WindowInsets.Type.captionBar(), Insets.of(0, 0, 0, band))
				.build()
		);
	}

	/** Android 15 tells of its band, then gives it back: the keys that moved down meanwhile took the letters of another row. */
	@Test
	public void theKeysHaveTheirPlaceFromTheFirstMeasure() {
		start(1080);
		adds();
		tells(Insets.of(0, 0, 0, LINE), 2 * LINE);
		int first = fr.getPaddingBottom();
		tells(Insets.of(0, 0, 0, LINE), 0);
		Assert.assertEquals(LINE, first);
		Assert.assertEquals(first, fr.getPaddingBottom());
	}

	/** Android 14 counts the two signs in the bar it tells of: taken, they leave the line of the gestures alone. */
	@Test
	public void theBarThatCountsTheSignsGivesTheirRoomBack() {
		start(1080);
		int id = k.getResources().getIdentifier("navigation_bar_height", "dimen", "android"),
			gestures = k.getResources().getDimensionPixelSize(id);
		tells(Insets.of(0, 0, 0, 2 * gestures), 0);
		Assert.assertEquals("not taken yet", Math.max(SIGNS, 2 * gestures), fr.getPaddingBottom());
		adds();
		tells(Insets.of(0, 0, 0, 2 * gestures), 0);
		Assert.assertTrue(v.signs);
		Assert.assertEquals(gestures, fr.getPaddingBottom());
	}

	/** The screen turns, or the keyboard opens again: the new keys stand above the line although Android says nothing new. */
	@Test
	public void newKeysKeepTheRoomAndroidToldBefore() {
		start(1080);
		adds();
		tells(Insets.of(0, 0, 0, LINE), 2 * LINE);
		tells();
		android.widget.FrameLayout again = (android.widget.FrameLayout) k.onCreateInputView();
		Assert.assertEquals(0, again.getPaddingBottom());
		k.onStartInputView(k.i, false);
		Assert.assertEquals(LINE, again.getPaddingBottom());
	}

	private Stage stage() throws Exception {
		Stage s = new Stage(k, fr, v, k);
		java.lang.reflect.Field f = Clavier.class.getDeclaredField("stage");
		f.setAccessible(true);
		f.set(k, s);
		return s;
	}

	private void place(Stage s) {
		s.measure(
			View.MeasureSpec.makeMeasureSpec(WIDE, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(1000, View.MeasureSpec.AT_MOST)
		);
		s.layout(0, 0, s.getMeasuredWidth(), s.getMeasuredHeight());
	}

	private static final int WIDE = 900,
		BUTTONS = 48;

	/** Where the keys begin and end in the window, in pixels. */
	private int[] keys(Stage s) {
		int x = 0;
		for (View w = v; w != s; w = (View) w.getParent()) x += w.getLeft();
		return new int[] { x, x + v.getWidth() };
	}

	@Test
	public void theButtonsBesideTheKeysCoverNone() throws Exception {
		start(WIDE);
		Stage s = stage();
		for (String where : Stand.PLACES) {
			Store.prefs(k)
				.edit()
				.putString(Stand.WHERE + Stand.NARROW, where)
				.putString(Stand.WHERE + Stand.WIDE, where)
				.commit();
			s.refresh();
			for (Insets bar : new Insets[] { Insets.of(0, 0, BUTTONS, 0), Insets.of(BUTTONS, 0, 0, 0) }) {
				tells(bar, 0);
				place(s);
				int[] at = keys(s);
				Assert.assertTrue(where + bar + at[0], at[0] >= bar.left);
				Assert.assertTrue(where + bar + at[1], at[1] <= WIDE - bar.right);
				if (where.equals(Stand.FULL)) Assert.assertEquals(WIDE - BUTTONS, at[1] - at[0]);
				if (!where.equals(Stand.FLOAT)) Assert.assertEquals(where, v.getHeight(), s.getHeight());
			}
		}
	}

	private int appearance() {
		return (
			k.getWindow().getWindow().getInsetsController().getSystemBarsAppearance() &
			android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
		);
	}

	/** The bar of Android has the color of the keyboard, and signs that show on it; none beside the keys. */
	@Test
	public void theBarOfAndroidContinuesTheKeyboard() {
		start(1080);
		for (String theme : new String[] { "light", "dark", "petrol" }) {
			Store.prefs(k).edit().putString("theme", theme).commit();
			k.onStartInputView(k.i, false);
			tells();
			Assert.assertEquals(theme, v.colors.back, k.getWindow().getWindow().getNavigationBarColor());
			Assert.assertEquals(theme, theme.equals("light"), appearance() != 0);
		}
		tells(Insets.of(0, 0, BUTTONS, 0), 0);
		Assert.assertEquals(0, k.getWindow().getWindow().getNavigationBarColor());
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

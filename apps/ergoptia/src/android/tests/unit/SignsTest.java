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
				.setInsetsIgnoringVisibility(WindowInsets.Type.navigationBars(), bar)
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
		int gestures = LINE;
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

	/** Android hides its bar for a moment while the application comes back: the keys keep its room. */
	@Test
	public void aBarHiddenForAMomentKeepsItsRoom() {
		start(1080);
		fr.dispatchApplyWindowInsets(
			new WindowInsets.Builder()
				.setVisible(WindowInsets.Type.navigationBars(), false)
				.setInsets(WindowInsets.Type.navigationBars(), Insets.NONE)
				.setInsetsIgnoringVisibility(WindowInsets.Type.navigationBars(), Insets.of(0, 0, 0, LINE))
				.build()
		);
		Assert.assertTrue(fr.getPaddingBottom() >= LINE);
	}

	private static WindowInsets bars(Insets bar) {
		return new WindowInsets.Builder().setInsetsIgnoringVisibility(WindowInsets.Type.navigationBars(), bar).build();
	}

	/** Told of no bar although the screen has one, the keys keep its room at once: what comes late may never come. */
	@Test
	public void aBarAndroidDoesNotTellOfKeepsItsRoom() {
		start(1080);
		k.bars = bars(Insets.of(0, 0, 0, LINE));
		k.onStartInputView(k.i, false);
		Assert.assertTrue("nothing told yet", fr.getPaddingBottom() >= LINE);
		adds();
		tells();
		tells(Insets.NONE, 0);
		Assert.assertEquals("told of none", LINE, fr.getPaddingBottom());
		// What it tells of counts before what the screen says.
		k.bars = bars(Insets.of(0, 0, 0, 3 * LINE));
		tells(Insets.of(0, 0, 0, LINE / 2), 0);
		Assert.assertEquals(LINE / 2, fr.getPaddingBottom());
		k.bars = null;
		tells(Insets.NONE, 0);
		Assert.assertEquals("a screen without a bar", 0, fr.getPaddingBottom());
	}

	/** The screen turns with its three buttons: new keys take their place on the screen as it is, before Android tells. */
	@Test
	public void newKeysReadTheScreenAsItIs() throws Exception {
		start(1080);
		tells(Insets.of(0, 0, BUTTONS, 0), 0);
		k.bars = bars(Insets.of(0, 0, 0, SIGNS));
		fr = (FrameLayout) k.onCreateInputView();
		k.onStartInputView(k.i, false);
		Assert.assertEquals(SIGNS, fr.getPaddingBottom());
		Assert.assertEquals(0, f(k, "right"));
	}

	/** An opaque window is never erased: a keyboard that floats left copies of itself behind. */
	@Test
	public void theWindowIsTranslucentFromTheStart() {
		for (String where : new String[] { Stand.FULL, Stand.FLOAT }) {
			Store.prefs(org.robolectric.RuntimeEnvironment.getApplication())
				.edit()
				.putString(Stand.WHERE + Stand.NARROW, where)
				.commit();
			k = org.robolectric.Robolectric.buildService(K.class).create().get();
			Assert.assertEquals(
				where,
				android.graphics.PixelFormat.TRANSLUCENT,
				k.getWindow().getWindow().getAttributes().format
			);
			open(SCREEN, ACROSS, Insets.of(0, 0, 0, SIGNS));
			Assert.assertEquals(
				where,
				android.graphics.PixelFormat.TRANSLUCENT,
				k.getWindow().getWindow().getAttributes().format
			);
		}
	}

	/** Over the whole screen, a floating keyboard painted the top bar with the color of our settings, on Android 14. */
	@Test
	public void theTopBarStaysThatOfTheApplication() {
		start(1080);
		Assert.assertEquals(0, k.getWindow().getWindow().getStatusBarColor());
	}

	/** Android 16 told of no bar to a window still upright, then nothing more: the keys ask again, but never while typing. */
	@Test
	public void theBarsAreAskedAgainAtEachSizeAndOpening() {
		start(1080);
		final int[] asked = { 0 };
		FrameLayout around = new FrameLayout(k) {
			@Override
			@SuppressWarnings("deprecation")
			public void requestFitSystemWindows() {
				asked[0]++;
			}
		};
		around.addView(fr);
		int height = fr.getHeight();
		fr.layout(0, 0, 1080, height);
		asked[0] = 0;
		k.onWindowShown();
		Assert.assertEquals("opened again", 1, asked[0]);
		fr.layout(0, 0, 2 * 1080, height);
		Assert.assertEquals("on its side", 2, asked[0]);
		fr.layout(0, 0, 2 * 1080, height + LINE);
		Assert.assertEquals("higher", 3, asked[0]);
		v.requestLayout();
		fr.layout(0, 0, 2 * 1080, height + LINE);
		Assert.assertEquals("as it was", 3, asked[0]);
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

	/** Android draws its buttons beside the keys on a screen on its side alone. */
	@Test
	@org.robolectric.annotation.Config(qualifiers = "land")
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

	/** The keyboard stands behind the bar of Android, whose signs show on it. */
	@Test
	public void theBarOfAndroidContinuesTheKeyboard() {
		start(1080);
		for (String theme : new String[] { "light", "dark", "petrol" }) {
			Store.prefs(k).edit().putString("theme", theme).commit();
			k.onStartInputView(k.i, false);
			tells();
			Assert.assertEquals(theme, 0, k.getWindow().getWindow().getNavigationBarColor());
			Assert.assertEquals(
				theme,
				v.colors.back,
				((android.graphics.drawable.ColorDrawable) fr.getBackground()).getColor()
			);
			Assert.assertEquals(theme, theme.equals("light"), appearance() != 0);
		}
	}

	// ----- The window itself, as Android 14 makes it -----

	private static final int SCREEN = 411,
		ACROSS = 914;
	private ViewGroup window;
	private Stage stage;

	/** Opens the keyboard in its window, on a screen of this size, with a bar of Android at one of its sides. */
	private void open(int width, int height, Insets bar) {
		k = org.robolectric.Robolectric.buildService(K.class).create().get();
		k.f = new Fake(new View(k));
		window = (ViewGroup) k.getWindow().getWindow().getDecorView();
		tellsTheWindow(bar);
		k.onStartInput(k.i, false);
		again(width, height, bar);
	}

	private void again(int width, int height, Insets bar) {
		fr = (FrameLayout) k.onCreateInputView();
		v = (KeyboardView) fr.getChildAt(1);
		k.setInputView(fr);
		View w = fr;
		while (!(w instanceof Stage)) w = (View) w.getParent();
		stage = (Stage) w;
		// Android hides the place of the keys until a field asks for them.
		((View) stage.getParent()).setVisibility(View.VISIBLE);
		k.onStartInputView(k.i, false);
		tellsTheWindow(bar);
		window.measure(
			View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.AT_MOST)
		);
		window.layout(0, 0, window.getMeasuredWidth(), window.getMeasuredHeight());
	}

	private void tellsTheWindow(Insets bar) {
		window.dispatchApplyWindowInsets(
			new WindowInsets.Builder()
				.setInsets(WindowInsets.Type.navigationBars(), bar)
				.setInsetsIgnoringVisibility(WindowInsets.Type.navigationBars(), bar)
				.build()
		);
	}

	/** Where the keys are in the window: left, top, right, bottom. */
	private int[] keysInWindow() {
		int x = 0,
			y = 0;
		for (View w = v; w != window; w = (View) w.getParent()) {
			x += w.getLeft();
			y += w.getTop();
		}
		return new int[] { x, y, x + v.getWidth(), y + v.getHeight() };
	}

	/** Chosen while the screen lies on its side: the window ended at the top of the screen, over the application. */
	@Test
	@org.robolectric.annotation.Config(qualifiers = "w914dp-h411dp-land-160dpi")
	public void besideThreeButtonsTheWindowEndsWithTheKeys() {
		for (Insets bar : new Insets[] { Insets.of(0, 0, BUTTONS, 0), Insets.of(BUTTONS, 0, 0, 0) }) {
			open(ACROSS, SCREEN, bar);
			// Opened, then closed and opened again.
			for (int i = 0; i < 2; i++) {
				int[] at = keysInWindow();
				Assert.assertEquals("a band", at[3], window.getHeight());
				Assert.assertEquals(0, at[1]);
				Assert.assertTrue(window.getHeight() < SCREEN);
				Assert.assertEquals(bar.left, at[0]);
				Assert.assertEquals(ACROSS - bar.right, at[2]);
				again(ACROSS, SCREEN, bar);
			}
		}
	}

	/** Android may have made its strip before we could refuse it: it goes before anything is drawn. */
	@Test
	@org.robolectric.annotation.Config(qualifiers = "w914dp-h411dp-land-160dpi")
	public void aStripThatIsThereAlreadyGoes() {
		open(ACROSS, SCREEN, Insets.of(0, 0, BUTTONS, 0));
		View strip = new View(k);
		strip.setId(android.R.id.navigationBarBackground);
		window.addView(strip, new FrameLayout.LayoutParams(BUTTONS, FrameLayout.LayoutParams.MATCH_PARENT));
		fr.getViewTreeObserver().dispatchOnPreDraw();
		Assert.assertEquals(View.GONE, strip.getVisibility());
	}

	/** Upright on Android 14, the room below is that of the line once the two signs are taken, and no more anywhere. */
	@Test
	@org.robolectric.annotation.Config(qualifiers = "w411dp-h914dp-port-160dpi")
	public void belowTheKeysOnlyTheLineIsLeft() {
		open(SCREEN, ACROSS, Insets.of(0, 0, 0, SIGNS));
		Assert.assertEquals("not taken yet", window.getHeight() - SIGNS, keysInWindow()[3]);
		adds();
		again(SCREEN, ACROSS, Insets.of(0, 0, 0, SIGNS));
		Assert.assertTrue(v.signs);
		Assert.assertEquals(window.getHeight() - LINE, keysInWindow()[3]);
	}

	/** A floating keyboard stays above the bar, without its room under its own keys. */
	@Test
	@org.robolectric.annotation.Config(qualifiers = "w411dp-h914dp-port-160dpi")
	public void aFloatingKeyboardStaysAboveTheBar() {
		Store.prefs(org.robolectric.RuntimeEnvironment.getApplication())
			.edit()
			.putString(Stand.WHERE + Stand.NARROW, Stand.FLOAT)
			.putInt(Stand.FLOAT_Y + Stand.NARROW, Stand.END)
			.commit();
		open(SCREEN, ACROSS, Insets.of(0, 0, 0, SIGNS));
		Assert.assertEquals(0, fr.getPaddingBottom());
		View panel = (View) fr.getParent();
		Assert.assertEquals(stage.getHeight() - SIGNS, panel.getBottom());
	}

	private void measured(int mode, int height) {
		window.measure(
			View.MeasureSpec.makeMeasureSpec(ACROSS, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(height, mode)
		);
		window.layout(0, 0, window.getMeasuredWidth(), window.getMeasuredHeight());
	}

	/** The bar was told while the window took its size: the last row stayed under it, on a screen on its side. */
	@Test
	@org.robolectric.annotation.Config(qualifiers = "w914dp-h411dp-land-160dpi")
	public void theWindowGrowsWithABarToldTooLate() {
		open(ACROSS, SCREEN, Insets.NONE);
		int low = window.getHeight();
		draws();
		Assert.assertFalse("nothing to ask", window.isLayoutRequested());
		// The keys ask for more, but Android measures them at the height it had just given.
		tellsTheWindow(Insets.of(0, 0, 0, LINE));
		measured(View.MeasureSpec.EXACTLY, low);
		Assert.assertTrue("under the bar", keysInWindow()[3] > low - LINE);
		Assert.assertFalse("what they asked is forgotten", window.isLayoutRequested());
		draws();
		Assert.assertTrue(window.isLayoutRequested());
		measured(View.MeasureSpec.AT_MOST, SCREEN);
		Assert.assertEquals(low + under(), window.getHeight());
		Assert.assertEquals(window.getHeight() - under(), keysInWindow()[3]);
		draws();
		Assert.assertFalse("it has what it needs", window.isLayoutRequested());
	}

	private int under() {
		return fr.getPaddingBottom();
	}

	/** Android may give the height only once the screen has turned; a screen too low never does, and is left in peace. */
	@Test
	@org.robolectric.annotation.Config(qualifiers = "w914dp-h411dp-land-160dpi")
	public void aWindowThatCannotGrowIsNotAskedForever() {
		open(ACROSS, SCREEN, Insets.of(0, 0, 0, LINE));
		int low = window.getHeight() - LINE;
		for (int opening = 0; opening < 2; opening++) {
			int asked = 0;
			for (int i = 0; i < 3 * Shared.Tuning.TYPIST_CUT_ASKS; i++) {
				measured(View.MeasureSpec.EXACTLY, low);
				draws();
				if (window.isLayoutRequested()) asked++;
				measured(View.MeasureSpec.EXACTLY, low);
				// One request at a time, however often the keys are drawn meanwhile.
				draws();
				draws();
				org.robolectric.shadows.ShadowLooper.idleMainLooper(
					Shared.Tuning.TYPIST_CALM_MS,
					java.util.concurrent.TimeUnit.MILLISECONDS
				);
				if (window.isLayoutRequested()) asked++;
			}
			Assert.assertEquals(Shared.Tuning.TYPIST_CUT_ASKS, asked);
			k.onWindowShown();
		}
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

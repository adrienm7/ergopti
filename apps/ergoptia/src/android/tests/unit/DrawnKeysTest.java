package keyboard;

import android.content.Intent;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.view.inputmethod.InputMethodManager;
import android.widget.EditText;
import android.widget.ScrollView;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.*;

/** The drawing of the keyboard under the settings: never with the real keyboard, and never cut. */
@Config(qualifiers = "w1000dp-h625dp-land-notnight-xhdpi")
public class DrawnKeysTest extends Bench {

	private static final String PHONE = "w390dp-h860dp-port-notnight-480dpi",
		LYING = "w860dp-h390dp-land-notnight-480dpi",
		SMALL = "w320dp-h480dp-port-notnight-xhdpi",
		TALL = "w800dp-h1280dp-port-notnight-hdpi",
		TABLET = "w1000dp-h625dp-land-notnight-xhdpi";
	private Reglages a;

	private void open(int page) {
		a = Robolectric.buildActivity(Reglages.class, new Intent().putExtra(Reglages.PAGE, page)).setup().get();
		ShadowLooper.idleMainLooper();
	}

	private View part(String name) throws Exception {
		java.lang.reflect.Field f = Reglages.class.getDeclaredField(name);
		f.setAccessible(true);
		return (View) f.get(a);
	}

	private boolean drawn() throws Exception {
		ShadowLooper.idleMainLooper();
		return part("frame").isShown();
	}

	/** What Android says of its keyboard. */
	private void real(boolean open) throws Exception {
		WindowInsets.Builder b = new WindowInsets.Builder().setVisible(WindowInsets.Type.ime(), open);
		part("root").dispatchApplyWindowInsets(b.build());
	}

	private boolean asked() {
		InputMethodManager m = (InputMethodManager) a.getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
		return Shadows.shadowOf(m).isSoftInputVisible();
	}

	/** The real keyboard is open: the button closes it, and the drawing waits until it left. */
	@Test
	public void theButtonClosesTheRealKeyboard() throws Exception {
		for (String size : new String[] { TABLET, PHONE }) {
			RuntimeEnvironment.setQualifiers(size);
			Store.prefs(RuntimeEnvironment.getApplication()).edit().clear().commit();
			open(Reglages.LAYOUTS);
			InputMethodManager m = (InputMethodManager) a.getSystemService(android.content.Context.INPUT_METHOD_SERVICE);
			EditText field = ((TryField) part("tried")).field;
			field.requestFocus();
			m.showSoftInput(field, 0);
			real(true);
			Assert.assertTrue("the button stays beside the field", part("peek").isShown());
			part("peek").performClick();
			Assert.assertFalse(size + ": the real one is closed", asked());
			Assert.assertFalse(size + ": never both", drawn());
			Assert.assertFalse("a touch asks for it again", field.isFocused());
			real(false);
			Assert.assertTrue(size + ": the drawing takes its place", drawn());
		}
	}

	/** The tablet told nothing of a keyboard that was there: ours says it itself. */
	@Test
	public void oursIsKnownWithoutAndroid() throws Exception {
		open(Reglages.LAYOUTS);
		part("peek").performClick();
		Assert.assertTrue(drawn());
		start(1170);
		k.onWindowShown();
		Assert.assertFalse(drawn());
		k.onWindowHidden();
		Assert.assertTrue(drawn());
		k.onWindowShown();
		k.onDestroy();
		Assert.assertTrue("a keyboard that ended is not there", drawn());
	}

	/** What covers the bottom of the window is a keyboard, even when Android does not name it. */
	@Test
	public void aCoveredWindow() throws Exception {
		open(Reglages.LAYOUTS);
		part("peek").performClick();
		android.graphics.Insets high = android.graphics.Insets.of(0, 0, 0, 600);
		part("root").dispatchApplyWindowInsets(new WindowInsets.Builder().setSystemWindowInsets(high).build());
		Assert.assertFalse(drawn());
	}

	/** Any field that is touched closes the drawing, which only the button brings back. */
	@Test
	public void aFieldClosesTheDrawing() throws Exception {
		open(Reglages.LAYOUTS);
		part("peek").performClick();
		Assert.assertTrue(drawn());
		((TryField) part("tried")).field.requestFocus();
		Assert.assertFalse(drawn());
		real(true);
		real(false);
		Assert.assertFalse(drawn());
		part("peek").performClick();
		Assert.assertTrue(drawn());
		part("peek").performClick();
		Assert.assertFalse(drawn());
	}

	/** A text that speaks of the drawing stands with the button that opens it, and a touch on a key then changes that key. */
	@Test
	public void aKeyToChange() throws Exception {
		for (int page : new int[] { Reglages.LAYOUTS, Reglages.HELD }) {
			Store.prefs(RuntimeEnvironment.getApplication()).edit().clear().commit();
			open(page);
			real(true);
			View pick = said(part("body"), Shared.Texts.DRAWING_PICK);
			Assert.assertNotNull("page " + page, pick);
			pick.performClick();
			Assert.assertFalse(drawn());
			real(false);
			Assert.assertTrue(drawn());
			KeyboardView keys = (KeyboardView) part("picture");
			for (int act : new int[] { 0, 1 })
				keys.onTouchEvent(
					android.view.MotionEvent.obtain(0, 0, act, keys.getWidth() * 0.35f, keys.getHeight() * 0.6f, 0)
				);
			ShadowLooper.idleMainLooper();
			Assert.assertTrue("page " + page, ShadowDialog.getLatestDialog().isShowing());
			ShadowDialog.reset();
		}
	}

	/** The big keys show all they write: nothing there says that they change. */
	@Test
	public void bigKeysDoNotChange() throws Exception {
		for (int page : new int[] { Reglages.LAYOUTS, Reglages.HELD }) {
			Store.prefs(RuntimeEnvironment.getApplication()).edit().putString("layout", "board-ergopti").commit();
			open(page);
			Assert.assertNull(said(part("body"), Shared.Texts.DRAWING_PICK));
		}
	}

	private static View said(View v, String text) {
		if (v instanceof android.widget.TextView && text.contentEquals(((android.widget.TextView) v).getText())) return v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			View in = said(((ViewGroup) v).getChildAt(i), text);
			if (in != null) return in;
		}
		return null;
	}

	/** Whole on every screen, with room left for the page; on a low one it stands at the end of the page. */
	@Test
	public void neverCut() throws Exception {
		for (String size : new String[] { TABLET, PHONE, LYING, SMALL, TALL })
			for (int page : new int[] { Reglages.LAYOUTS, Reglages.MENU }) {
				RuntimeEnvironment.setQualifiers(size);
				Store.prefs(RuntimeEnvironment.getApplication()).edit().clear().commit();
				open(page);
				String said = size + ", page " + page;
				part("peek").performClick();
				Assert.assertTrue(said, drawn());
				View frame = part("frame"),
					root = part("root"),
					menus = part("menus");
				ScrollView scroll = (ScrollView) (part("scroll").isShown() ? part("scroll") : menus);
				Assert.assertEquals(said, ((KeyboardView) part("picture")).high(), frame.getHeight());
				float dp = a.getResources().getDisplayMetrics().density;
				Assert.assertTrue(said + ": room for the page", scroll.getHeight() >= 100 * dp);
				if (frame.getParent() == root) {
					Assert.assertTrue(said + ": on the screen", frame.getBottom() <= root.getHeight() - root.getPaddingBottom());
				} else {
					Assert.assertSame(said, scroll.getChildAt(0), frame.getParent());
					Assert.assertEquals(said, scroll.getChildAt(0).getHeight() - scroll.getHeight(), scroll.getScrollY());
				}
				Assert.assertEquals(said, size.equals(LYING) || size.equals(SMALL), frame.getParent() != root);
				if (!size.equals(LYING)) continue;
				a.show(Reglages.SIZE);
				Assert.assertTrue(said + ": it follows from page to page", drawn());
				Assert.assertSame(((ScrollView) part("scroll")).getChildAt(0), frame.getParent());
				shot((ViewGroup) root, "drawn_lying");
			}
	}
}

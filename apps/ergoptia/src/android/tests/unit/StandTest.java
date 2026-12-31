package keyboard;

import android.content.SharedPreferences;
import android.graphics.Rect;
import android.inputmethodservice.InputMethodService;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import org.robolectric.shadows.ShadowLooper;

/** The keyboard for one hand and the floating one: Stand, Stage and Stands. */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34)
public class StandTest {

	private static final String PHONE = "w390dp-h860dp-night-480dpi",
		DAY = "w390dp-h860dp-notnight-480dpi",
		OPEN = "w700dp-h780dp-night-420dpi",
		OPEN_DAY = "w700dp-h780dp-notnight-420dpi";

	private final Bench t = new Bench() {};
	private Stage stage;
	private int width, height;
	private float dp;

	@Before
	public void french() {
		t.french();
	}

	private void start(int width, int height) throws Exception {
		this.width = width;
		this.height = height;
		t.start(width);
		dp = t.v.getResources().getDisplayMetrics().density;
		t.k.setInputView(t.fr);
		stage = (Stage) t.f(t.k, "stage");
		// As Android does when it shows the keys.
		((View) stage.getParent()).setVisibility(View.VISIBLE);
		lay();
	}

	private void lay() {
		for (int i = 0; i < 2; i++) {
			ShadowLooper.idleMainLooper();
			stage.measure(
				View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
				View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.AT_MOST)
			);
			stage.layout(0, 0, stage.getMeasuredWidth(), stage.getMeasuredHeight());
		}
		// What the borrowed helpers lay out again keeps the width of the place.
		t.W = t.fr.getWidth();
	}

	private Stand stand() {
		return stage.stand();
	}

	private void use(String where) {
		stand().use(where);
		lay();
	}

	/** Where a view stands on the stage. */
	private Rect place(View v) {
		Rect r = new Rect(0, 0, v.getWidth(), v.getHeight());
		stage.offsetDescendantRectToMyCoords(v, r);
		return r;
	}

	private void slide(View v, float dx, float dy) {
		Rect r = place(v);
		float x = r.exactCenterX(),
			y = r.exactCenterY();
		int[] moves = { MotionEvent.ACTION_DOWN, MotionEvent.ACTION_MOVE, MotionEvent.ACTION_MOVE, MotionEvent.ACTION_UP };
		float[] parts = { 0, .5f, 1, 1 };
		long now = SystemClock.uptimeMillis();
		for (int i = 0; i < moves.length; i++) {
			MotionEvent e = MotionEvent.obtain(now, now, moves[i], x + dx * parts[i], y + dy * parts[i], 0);
			stage.dispatchTouchEvent(e);
			e.recycle();
			if (i < moves.length - 1) lay();
		}
		lay();
	}

	private View named(String name) {
		View v = t.named(stage, name);
		Assert.assertNotNull(name, v);
		return v;
	}

	/** Every text reads as AAA asks on what stands behind it. */
	private void reads(View w, int behind) {
		if (w instanceof Ui.Picture) return;
		if (w.getBackground() instanceof android.graphics.drawable.RippleDrawable) {
			android.graphics.drawable.Drawable d = ((android.graphics.drawable.RippleDrawable) w.getBackground()).getDrawable(
				0
			);
			if (d instanceof android.graphics.drawable.GradientDrawable) behind = (
				(android.graphics.drawable.GradientDrawable) d
			)
				.getColor()
				.getDefaultColor();
		}
		if (w instanceof TextView) {
			double c = Palette.contrast(((TextView) w).getCurrentTextColor(), behind);
			Assert.assertTrue(((TextView) w).getText() + " " + c, c >= Palette.TEXT);
		}
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) reads(
			((ViewGroup) w).getChildAt(i),
			behind
		);
	}

	@Test
	@Config(qualifiers = PHONE)
	public void widestByDefault() throws Exception {
		start(1170, 2580);
		Assert.assertEquals(Stand.FULL, stand().where());
		Assert.assertEquals(width, t.v.getWidth());
		Assert.assertEquals("at the bottom", stage.getHeight(), place(t.fr).bottom);
		InputMethodService.Insets o = new InputMethodService.Insets();
		stage.insets(o);
		Assert.assertEquals("its touches are its own height", place(t.fr), o.touchableRegion.getBounds());
	}

	/** The unfolded screen does as the folded one until it has its own place, and never changes it. */
	@Test
	@Config(qualifiers = PHONE)
	public void eachScreenItsPlace() throws Exception {
		start(1170, 2580);
		SharedPreferences p = Store.prefs(t.k);
		Stand folded = new Stand(p, Posture.UPRIGHT),
			open = new Stand(p, Posture.UNFOLDED);
		folded.use(Stand.LEFT);
		folded.set(Stand.SIDE_WIDTH, 300);
		Assert.assertEquals(Stand.LEFT, open.where());
		Assert.assertEquals(300, open.sideWidth());
		open.use(Stand.FLOAT);
		open.set(Stand.SIDE_WIDTH, 420);
		Assert.assertEquals(Stand.LEFT, folded.where());
		Assert.assertEquals(300, folded.sideWidth());
		Assert.assertTrue(open.chosen());
		open.forget();
		Assert.assertEquals(Stand.LEFT, open.where());
		Assert.assertEquals(300, open.sideWidth());
		p.edit().putString("standFold", "nowhere").putInt("standWidthFold", 9999).commit();
		Assert.assertEquals(Stand.FULL, folded.where());
		Assert.assertEquals(Stand.MOST, folded.sideWidth());
	}

	private void oneHand(String name) throws Exception {
		for (String where : new String[] { Stand.LEFT, Stand.RIGHT }) {
			use(where);
			Rect keys = place(t.v);
			Assert.assertEquals(stand().sideWidth() * dp, keys.width(), 1);
			Assert.assertEquals(where.equals(Stand.LEFT) ? 0 : width - keys.width(), keys.left);
			String other = where.equals(Stand.LEFT) ? "Passer le clavier à droite" : "Passer le clavier à gauche";
			for (String b : new String[] { other, "Clavier flottant", Shared.Modes.TEXTS_STANDARD }) {
				Rect r = place(named(b));
				Assert.assertTrue(b, r.width() >= 48 * dp - 1 && r.height() >= 48 * dp - 1);
				Assert.assertFalse(b, Rect.intersects(r, keys));
				Assert.assertTrue(b, r.left >= 0 && r.right <= width);
				// Within reach of the thumb that types, even on an unfolded screen.
				Assert.assertTrue(b, Math.min(Math.abs(r.left - keys.right), Math.abs(keys.left - r.right)) < 8 * dp);
			}
			t.shot(stage, name + "_" + where);
			named(other).performClick();
			lay();
			Assert.assertEquals(where.equals(Stand.LEFT) ? Stand.RIGHT : Stand.LEFT, stand().where());
		}
		named(Shared.Modes.TEXTS_STANDARD).performClick();
		lay();
		Assert.assertEquals(width, t.v.getWidth());
	}

	@Test
	@Config(qualifiers = PHONE)
	public void oneHandFolded() throws Exception {
		start(1170, 2580);
		oneHand("stand_phone");
		use(Stand.RIGHT);
		t.chars("bjr★");
		t.eq("bonjour ");
	}

	/** Pushed aside on an unfolded screen, it is the keyboard of the phone, not two halves of it. */
	@Test
	@Config(qualifiers = OPEN)
	public void oneHandUnfolded() throws Exception {
		start(1838, 2048);
		oneHand("stand_open");
		use(Stand.LEFT);
		Store.prefs(t.k).edit().putBoolean("digitsFold", false).commit();
		lay();
		for (Board.Key q : ((Board) t.g("board")).keys) Assert.assertFalse("1".equals(q.code));
	}

	/** The room of the page once the screen is on its side, while Android still counts the height the keys had upright. */
	private int left() {
		InputMethodService.Insets o = new InputMethodService.Insets();
		stage.insets(o);
		int side = Math.min(width, height);
		return side - (Math.min(stage.getHeight(), side) - o.contentTopInsets);
	}

	/** A page made anew by a turn found no height for its field, lost the cursor, and the keyboard was gone. */
	@Test
	@Config(qualifiers = PHONE)
	public void aTurnedPageHasRoom() throws Exception {
		start(1170, 2580);
		int band = stage.getHeight() - t.fr.getHeight();
		Assert.assertTrue("the keys alone leave nothing", width - t.fr.getHeight() < 120 * dp);
		Assert.assertTrue("room for a line: " + left(), left() >= 120 * dp);
		for (String where : new String[] { Stand.FULL, Stand.LEFT, Stand.RIGHT }) {
			use(where);
			Assert.assertEquals(where + " stands at the bottom", stage.getHeight(), place(t.fr).bottom);
			android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(
				stage.getWidth(),
				stage.getHeight(),
				android.graphics.Bitmap.Config.ARGB_8888
			);
			stage.draw(new android.graphics.Canvas(b));
			for (int x = 0; x < width; x += width / 8) Assert.assertEquals(
				where + " is clear above",
				0,
				b.getPixel(x, band - 1)
			);
			Assert.assertNotEquals(where, 0, b.getPixel(width / 2, band + (int) (20 * dp)));
		}
		// The band is the application's, whatever takes the touches of the keyboard.
		InputMethodService.Insets o = new InputMethodService.Insets();
		o.touchableInsets = InputMethodService.Insets.TOUCHABLE_INSETS_FRAME;
		stage.insets(o);
		Assert.assertEquals(band, o.contentTopInsets);
		Assert.assertEquals(band, o.visibleTopInsets);
		Assert.assertEquals(new Rect(0, band, width, stage.getHeight()), o.touchableRegion.getBounds());
		// Keys put away leave the whole window already.
		((View) stage.getParent()).setVisibility(View.GONE);
		o = new InputMethodService.Insets();
		stage.insets(o);
		Assert.assertEquals(0, o.contentTopInsets);
	}

	/** Sideways the keys tell their own height: nothing is added. */
	@Test
	@Config(qualifiers = "w860dp-h390dp-night-480dpi")
	public void noBandSideways() throws Exception {
		start(2580, 1170);
		Assert.assertEquals(t.fr.getHeight(), stage.getHeight());
	}

	private void floats(String name) throws Exception {
		use(Stand.FLOAT);
		Assert.assertEquals(height, stage.getHeight());
		Rect keys = place(t.v),
			before = place((View) t.fr.getParent());
		t.shot(stage, name);
		// The application keeps its height, and what is around the keyboard goes to it.
		InputMethodService.Insets o = new InputMethodService.Insets();
		stage.insets(o);
		Assert.assertEquals(height, o.contentTopInsets);
		Assert.assertEquals(height, o.visibleTopInsets);
		Assert.assertEquals(InputMethodService.Insets.TOUCHABLE_INSETS_REGION, o.touchableInsets);
		Assert.assertEquals(before, o.touchableRegion.getBounds());

		slide(named("Déplacer le clavier"), -30 * dp, -100 * dp);
		Rect moved = place((View) t.fr.getParent());
		Assert.assertEquals(before.left - 30 * dp, moved.left, 3);
		Assert.assertEquals(before.top - 100 * dp, moved.top, 3);
		Assert.assertEquals(before.width(), moved.width());
		// Never out of the screen, wherever the finger goes.
		slide(named("Déplacer le clavier"), -5000, -5000);
		Assert.assertEquals(new android.graphics.Point(0, 0), new android.graphics.Point(place(t.v).left, place(t.v).top));

		float keyHeight = (float) t.g("rowH");
		slide(named("Changer la taille du clavier"), 40 * dp, 60 * dp);
		Rect larger = place((View) t.fr.getParent());
		Assert.assertEquals(0, larger.left);
		Assert.assertEquals(0, larger.top);
		Assert.assertEquals(keys.width() + 40 * dp, larger.width(), 2 * dp);
		Assert.assertTrue((float) t.g("rowH") > keyHeight * 1.05f);
		Assert.assertEquals(stand().floatWidth() * dp, t.v.getWidth(), 1);
		slide(named("Changer la taille du clavier"), -5000, -5000);
		Assert.assertEquals(Stand.LEAST, stand().floatWidth());
		Assert.assertEquals(Stand.KEYS_LEAST, stand().floatKeys());
		t.shot(stage, name + "_small");
		t.chars("bjr★");
		t.eq("bonjour ");
	}

	@Test
	@Config(qualifiers = PHONE)
	public void floatingFolded() throws Exception {
		start(1170, 2580);
		floats("float_phone");
	}

	@Test
	@Config(qualifiers = OPEN_DAY)
	public void floatingUnfolded() throws Exception {
		start(1838, 2048);
		Store.prefs(t.k).edit().putString("theme", "light").commit();
		floats("float_open");
	}

	/** The text under a floating keyboard shows through as much as the user wants; elsewhere there is nothing to see. */
	@Test
	@Config(qualifiers = PHONE)
	public void aFloatingKeyboardLetsTheTextThrough() throws Exception {
		start(1170, 2500);
		android.content.SharedPreferences p = Store.prefs(t.k);
		use(Stand.FLOAT);
		View panel = stage.getChildAt(0);
		Assert.assertEquals(1, panel.getAlpha(), 0);
		p.edit().putInt(Stage.SOLID, 60).commit();
		stage.refresh();
		lay();
		Assert.assertEquals(.6f, panel.getAlpha(), .001f);
		use(Stand.FULL);
		Assert.assertEquals(1, panel.getAlpha(), 0);
	}

	/** Under a finger the keyboard is one picture that slides: nothing is measured, laid out, drawn or written until it is let go. */
	@Test
	@Config(qualifiers = OPEN)
	public void carriedWithoutWork() throws Exception {
		start(1838, 2048);
		use(Stand.FLOAT);
		t.shot(stage, "carried");
		View panel = (View) t.fr.getParent(),
			bar = named("Déplacer le clavier");
		final int[] written = { 0 };
		android.content.SharedPreferences.OnSharedPreferenceChangeListener told = (p, key) -> written[0]++;
		Store.prefs(t.k).registerOnSharedPreferenceChangeListener(told);
		Rect before = place(panel);
		int x = 600;
		slides(bar, 0, x, x);
		for (int i = 1; i <= 20; i++) {
			slides(bar, 2, x - 2 * i, x - 6 * i);
			Assert.assertFalse("laid out", stage.isLayoutRequested() || t.v.isLayoutRequested());
			Assert.assertFalse("drawn", t.v.isDirty());
			Assert.assertEquals(-2 * i, panel.getTranslationX(), .01f);
			Assert.assertEquals(-6 * i, panel.getTranslationY(), .01f);
		}
		Assert.assertEquals(View.LAYER_TYPE_HARDWARE, panel.getLayerType());
		Assert.assertEquals("what Android knows stays", before, place(panel));
		Assert.assertEquals(0, written[0]);
		// Past the edge it follows a little, then comes back.
		slides(bar, 2, x - 9000, x - 120);
		float past = before.left - stage.getPaddingLeft() + panel.getTranslationX();
		Assert.assertTrue("" + past, past < 0 && past > -15 * dp);
		slides(bar, 1, x - 9000, x - 120);
		lay();
		Assert.assertTrue(written[0] > 0);
		Assert.assertEquals(View.LAYER_TYPE_NONE, panel.getLayerType());
		Assert.assertEquals(stage.getPaddingLeft(), place(panel).left);
		Assert.assertEquals(before.top - 120, place(panel).top, 2);
		org.robolectric.shadows.ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals(0, panel.getTranslationX(), .01f);
		// Its corner stretches the picture; the keys take their size once.
		t.shot(stage, "carried");
		View corner = named("Changer la taille du clavier");
		slides(corner, 0, x, x);
		slides(corner, 2, x + 40 * dp, x + 30 * dp);
		Assert.assertFalse(stage.isLayoutRequested() || t.v.isDirty());
		Assert.assertTrue(panel.getScaleX() > 1.05f && panel.getScaleY() > 1.02f);
		float wide = panel.getWidth() * panel.getScaleX(),
			high = panel.getHeight() * panel.getScaleY();
		slides(corner, 1, x + 40 * dp, x + 30 * dp);
		lay();
		Assert.assertEquals(1, panel.getScaleX(), 0);
		Assert.assertEquals("as it looked", wide, panel.getWidth(), 2 * dp);
		Assert.assertEquals("as it looked", high, panel.getHeight(), 8 * dp);
	}

	private static void slides(View v, int action, float x, float y) {
		android.view.MotionEvent e = android.view.MotionEvent.obtain(0, 0, action, x, y, 0);
		v.dispatchTouchEvent(e);
		e.recycle();
	}

	/** Without sliding a finger: one action per direction for a screen reader. */
	@Test
	@Config(qualifiers = OPEN)
	public void movedByActions() throws Exception {
		start(1838, 2048);
		use(Stand.FLOAT);
		View handle = named("Déplacer le clavier"),
			corner = named("Changer la taille du clavier");
		Assert.assertTrue(handle.createAccessibilityNodeInfo().getActionList().toString().contains("Vers le haut"));
		int x = stand().floatX(),
			y = stand().floatY(),
			w = stand().floatWidth();
		handle.performAccessibilityAction(R.id.go_left, null);
		lay();
		Assert.assertEquals(x - 100, stand().floatX());
		handle = named("Déplacer le clavier");
		handle.performAccessibilityAction(R.id.go_up, null);
		lay();
		Assert.assertEquals(y - 100, stand().floatY());
		corner.performAccessibilityAction(R.id.larger, null);
		lay();
		Assert.assertTrue(stand().floatWidth() > w);
		Assert.assertFalse(handle.performAccessibilityAction(android.R.id.home, null));
	}

	private void picker(String name) throws Exception {
		t.k.tool(10);
		lay();
		View list = t.fr.getChildAt(2);
		Assert.assertTrue(list instanceof Stands.Over);
		reads(list, t.v.colors.back);
		t.shot(stage, name);
		t.k.act("stand");
		lay();
		Assert.assertEquals(2, t.fr.getChildCount());
	}

	@Test
	@Config(qualifiers = PHONE)
	public void chosenFromTheKeyboard() throws Exception {
		start(1170, 2580);
		picker("stands_phone");
		t.k.act("stand");
		lay();
		named("Flottant").performClick();
		lay();
		Assert.assertEquals(Stand.FLOAT, stand().where());
		// From the bar of the floating window too, in its narrow width.
		named(Shared.Modes.TEXTS_TITLE).performClick();
		lay();
		t.shot(stage, "stands_float");
		View list = t.fr.getChildAt(2);
		Assert.assertFalse("nothing of the list is cut", list.canScrollVertically(1));
		float dp = list.getResources().getDisplayMetrics().density;
		for (String mode : new String[] { "Standard", "Main gauche", Shared.Modes.TEXTS_RESIZE })
			Assert.assertTrue(mode, named(mode).getHeight() >= Ui.TARGET * dp);
		Assert.assertTrue(named("Flottant, choisi").isSelected());
		named("Standard").performClick();
		lay();
		Assert.assertEquals(Stand.FULL, stand().where());
	}

	@Test
	@Config(qualifiers = OPEN_DAY)
	public void chosenFromTheUnfoldedKeyboard() throws Exception {
		start(1838, 2048);
		Store.prefs(t.k).edit().putString("theme", "light").commit();
		lay();
		picker("stands_open");
	}

	private void settings(String name) throws Exception {
		Reglages a = t.page();
		Store.prefs(a).edit().putBoolean(Reglages.PREVIEW, true).commit();
		java.lang.reflect.Field shown = Reglages.class.getDeclaredField("picture");
		shown.setAccessible(true);
		KeyboardView live = (KeyboardView) shown.get(a);
		ViewGroup all = (ViewGroup) ((ViewGroup) a.findViewById(android.R.id.content)).getChildAt(0);
		for (String where : Shared.Modes.MODES_ID) {
			new Stand(Store.prefs(a), Posture.of(a)).use(where);
			a.show(Reglages.SIZE);
			for (int i = 0; i < 2; i++) {
				ShadowLooper.idleMainLooper();
				all.measure(
					View.MeasureSpec.makeMeasureSpec(all.getWidth(), View.MeasureSpec.EXACTLY),
					View.MeasureSpec.makeMeasureSpec(3 * all.getHeight(), View.MeasureSpec.EXACTLY)
				);
				all.layout(0, 0, all.getMeasuredWidth(), all.getMeasuredHeight());
			}
			t.shot(all, name + "_" + where);
			View tile = t.named(
				all,
				Shared.Modes.MODES_NAME[java.util.Arrays.asList(Shared.Modes.MODES_ID).indexOf(where)] + ", choisi"
			);
			Assert.assertNotNull(where, tile);
			reads((View) tile.getParent(), Palette.of(a).card);
			Assert.assertEquals(where.equals(Stand.FLOAT), t.named(all, "Hauteur de ses touches") != null);
			// The picture stands as the keyboard will.
			Stand s = new Stand(Store.prefs(a), Posture.of(a));
			Assert.assertEquals(s.width(all.getWidth(), a.getResources().getDisplayMetrics().density), live.getWidth(), 6);
			boolean halves = where.equals(Modes.THUMBS) && !s.posture.wide();
			Assert.assertEquals(halves, containing(all, "Écart entre les deux moitiés") != null);
		}
	}

	@Test
	@Config(qualifiers = DAY)
	public void settingsFolded() throws Exception {
		settings("stand_settings");
	}

	@Test
	@Config(qualifiers = OPEN)
	public void settingsUnfolded() throws Exception {
		settings("stand_settings_open");
	}

	/** The key of the signs, held, opens the list for who hides the button of the bar; lifting it opens nothing else. */
	@Test
	@Config(qualifiers = PHONE)
	public void chosenFromAHeldKey() throws Exception {
		start(1170, 2580);
		// Without the row of digits, ?123 leads to them.
		Store.prefs(t.k).edit().putBoolean("digitsFold", false).commit();
		lay();
		float[] key = t.at(Board.PAGE, null);
		t.ev(MotionEvent.ACTION_DOWN, key[0], key[1]);
		ShadowLooper.idleMainLooper(Shared.Defaults.HOLD - 50, java.util.concurrent.TimeUnit.MILLISECONDS);
		Assert.assertNull("not before the time of a hold", t.named(stage, "Flottant"));
		ShadowLooper.idleMainLooper(100, java.util.concurrent.TimeUnit.MILLISECONDS);
		named("Flottant");
		t.ev(MotionEvent.ACTION_UP, key[0], key[1]);
		lay();
		Assert.assertEquals("the letters are still there", false, t.g("sym"));
		named("Main gauche").performClick();
		lay();
		Assert.assertEquals(Stand.LEFT, stand().where());
	}

	/** One picture of each mode, then of the list and of the handles, for this screen and this theme. */
	private void drawn(int width, int height, String screen) throws Exception {
		// The theme that follows the hour: the usual one is dark all day.
		Store.prefs(org.robolectric.RuntimeEnvironment.getApplication()).edit().putString("theme", "system").commit();
		start(width, height);
		for (String mode : Shared.Modes.MODES_ID) {
			use(mode);
			Assert.assertEquals(mode, stand().mode());
			t.shot(stage, "mode_" + screen + "_" + mode);
		}
		t.k.act("stand");
		lay();
		t.shot(stage, "mode_" + screen + "_list");
		t.k.act("stand");
		use(Modes.STANDARD);
		sizes();
		Rect less = place(named(Shared.Modes.TEXTS_RESET)),
			more = place(named(Shared.Modes.TEXTS_DONE));
		Assert.assertFalse("the card leaves the handle in sight", Rect.intersects(less, place(handle("left"))));
		Assert.assertFalse("the card leaves the handle in sight", Rect.intersects(more, place(handle("right"))));
		t.shot(stage, "mode_" + screen + "_resize");
	}

	@Test
	@Config(qualifiers = PHONE)
	public void drawnFoldedByNight() throws Exception {
		drawn(1170, 2580, "phone_dark");
	}

	@Test
	@Config(qualifiers = DAY)
	public void drawnFoldedByDay() throws Exception {
		drawn(1170, 2580, "phone_light");
	}

	@Test
	@Config(qualifiers = OPEN)
	public void drawnUnfoldedByNight() throws Exception {
		drawn(1838, 2048, "open_dark");
	}

	@Test
	@Config(qualifiers = OPEN_DAY)
	public void drawnUnfoldedByDay() throws Exception {
		drawn(1838, 2048, "open_light");
	}

	// ----- The halves of a narrow screen, and the handles -----

	/** The first view that says this, by its name or its text. */
	private static View containing(View w, String part) {
		if (("" + w.getContentDescription()).contains(part)) return w;
		if (w instanceof TextView && ("" + ((TextView) w).getText()).contains(part)) return w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			View f = containing(((ViewGroup) w).getChildAt(i), part);
			if (f != null) return f;
		}
		return null;
	}

	/** How many columns the keys have, the free ones included. */
	private float columns() throws Exception {
		return ((Board) t.g("board")).width;
	}

	/** On a narrow screen the halves part, stay large enough for a finger, and join again in one touch. */
	@Test
	@Config(qualifiers = PHONE)
	public void thumbsFolded() throws Exception {
		start(1170, 2580);
		float whole = columns();
		use(Modes.THUMBS);
		Assert.assertEquals(whole + Shared.Modes.THUMBS_GAP, columns(), .001f);
		Assert.assertEquals(width, t.v.getWidth());
		Assert.assertTrue((float) t.g("unit") >= Shared.Tuning.KEYBOARD_KEY_LEAST * dp);
		t.shot(stage, "thumbs_phone");
		t.chars("bjr★");
		t.eq("bonjour ");
		t.k.tool(7);
		lay();
		Assert.assertEquals(Modes.STANDARD, stand().mode());
		Assert.assertEquals(whole, columns(), .001f);
	}

	/** Keys that would get too small are never parted: the list says why, and the mode cannot be chosen. */
	@Test
	@Config(qualifiers = PHONE)
	public void thumbsWithoutRoom() throws Exception {
		start(1170, 2580);
		Store.prefs(t.k).edit().putString("shapeFold", "iso").commit();
		lay();
		t.k.act("stand");
		lay();
		View tile = named(Shared.Modes.TEXTS_NO_THUMBS);
		Assert.assertFalse(tile.isEnabled());
		t.shot(stage, "thumbs_no_room");
		t.k.act("stand");
		float whole = columns();
		use(Modes.THUMBS);
		Assert.assertEquals("whole keys rather than small ones", whole, columns(), .001f);
	}

	private View handle(String id) {
		String name = Shared.Modes.HANDLES_NAME[java.util.Arrays.asList(Shared.Modes.HANDLES_ID).indexOf(id)];
		View v = containing(stage, name + ", ");
		Assert.assertNotNull(name, v);
		return v;
	}

	private void sizes() {
		t.k.act("stand");
		lay();
		named(Shared.Modes.TEXTS_RESIZE).performClick();
		lay();
	}

	private Sizing kept(Mode m) {
		return Sizing.of(Store.prefs(t.k), m);
	}

	/** The keys follow the finger, nothing is written before « Terminé », and « Annuler » gives everything back. */
	@Test
	@Config(qualifiers = PHONE)
	public void sizedWithTheHandles() throws Exception {
		start(1170, 2580);
		Sizing before = kept(Mode.NARROW);
		int high = t.v.getHeight();
		sizes();
		t.shot(stage, "handles_phone");
		slide(handle("top"), 0, -40 * dp);
		slide(handle("left"), 60 * dp, 0);
		slide(handle("bottom"), 0, -20 * dp);
		Assert.assertTrue("" + t.v.getHeight(), t.v.getHeight() > high + 50 * dp);
		Assert.assertTrue("nothing is written yet", before.same(kept(Mode.NARROW)));
		t.shot(stage, "handles_phone_moved");
		named(Shared.Modes.TEXTS_CANCEL).performClick();
		lay();
		Assert.assertEquals(high, t.v.getHeight());
		Assert.assertTrue(before.same(kept(Mode.NARROW)));
		sizes();
		slide(handle("top"), 0, -40 * dp);
		slide(handle("left"), 60 * dp, 0);
		slide(handle("bottom"), 0, -20 * dp);
		named(Shared.Modes.TEXTS_DONE).performClick();
		lay();
		Sizing after = kept(Mode.NARROW);
		Assert.assertEquals(before.height + 40 / ((Board) t.g("board")).height(), after.height, 1);
		Assert.assertEquals("against the right edge", 2, after.hand);
		Assert.assertTrue("" + after.width, after.width < 90);
		Assert.assertEquals(before.below + 20, after.below);
		// Back to the first day, once « Terminé » says so.
		sizes();
		named(Shared.Modes.TEXTS_RESET).performClick();
		named(Shared.Modes.TEXTS_DONE).performClick();
		lay();
		Assert.assertTrue(before.same(kept(Mode.NARROW)));
		Assert.assertFalse("follows the space between the keys again", Store.prefs(t.k).contains("sideFold"));
	}

	/** Without a finger that slides: two buttons, each named after the handle it moves. */
	@Test
	@Config(qualifiers = PHONE)
	public void sizedWithTheButtons() throws Exception {
		start(1170, 2580);
		int height = kept(Mode.NARROW).height;
		sizes();
		View top = handle("top");
		Assert.assertTrue(top.isSelected());
		named(Shared.Modes.TEXTS_MORE.replace("{name}", "Hauteur des touches")).performClick();
		lay();
		handle("bottom").performClick();
		named(Shared.Modes.TEXTS_MORE.replace("{name}", "Marge sous le clavier")).performClick();
		named(Shared.Modes.TEXTS_LESS.replace("{name}", "Marge sous le clavier")).performClick();
		named(Shared.Modes.TEXTS_DONE).performClick();
		lay();
		Assert.assertEquals(height + 1, kept(Mode.NARROW).height);
		Assert.assertEquals(Shared.Defaults.BELOW, kept(Mode.NARROW).below);
	}

	/** A narrower keyboard is sized by its free edge, a small one by its top and its right, and keys too small say so. */
	@Test
	@Config(qualifiers = PHONE)
	public void sizedAside() throws Exception {
		start(1170, 2580);
		use(Modes.LEFT);
		int side = stand().sideWidth();
		sizes();
		Assert.assertNull(containing(stage, "Bord gauche, "));
		slide(handle("right"), -300 * dp, 0);
		Assert.assertEquals(Stand.LEAST * dp, t.v.getWidth(), 2);
		View warning = containing(stage, "moins de " + Shared.Tuning.KEYBOARD_KEY_LEAST);
		Assert.assertEquals(View.VISIBLE, warning.getVisibility());
		t.shot(stage, "handles_left_small");
		Assert.assertEquals(side, stand().sideWidth());
		named(Shared.Modes.TEXTS_DONE).performClick();
		lay();
		Assert.assertEquals(Stand.LEAST, stand().sideWidth());
		use(Modes.FLOAT);
		int keys = stand().floatKeys(),
			bottom = place((View) t.fr.getParent()).bottom;
		sizes();
		slide(handle("top"), 0, -60 * dp);
		Assert.assertEquals("its foot stays", bottom, place((View) t.fr.getParent()).bottom, 2);
		t.shot(stage, "handles_float");
		named(Shared.Modes.TEXTS_DONE).performClick();
		lay();
		Assert.assertTrue(stand().floatKeys() > keys);
	}

	/** On its side the screen gets sizes of its own; those of the upright one stay. */
	@Test
	@Config(qualifiers = "w860dp-h390dp-night-480dpi")
	public void sizedLying() throws Exception {
		start(2580, 1170);
		SharedPreferences p = Store.prefs(t.k);
		Mode m = Mode.now(p, Posture.LYING);
		int height = Sizing.of(p, m).height;
		sizes();
		t.shot(stage, "handles_lying");
		slide(handle("top"), 0, 30 * dp);
		named(Shared.Modes.TEXTS_DONE).performClick();
		lay();
		Assert.assertTrue(p.getBoolean(Lying.APART, false));
		Assert.assertEquals(height, Sizing.of(p, m).height);
		Assert.assertTrue(Sizing.of(t.v.seen(), m).height < height);
	}

	/** Each narrower keyboard starts again with the width of the first day, which a wide screen has larger. */
	private void firstDay(int side, int floating) {
		SharedPreferences p = Store.prefs(t.k);
		for (String where : new String[] { Modes.LEFT, Modes.FLOAT }) {
			boolean floats = where.equals(Modes.FLOAT);
			int first = floats ? floating : side;
			use(where);
			Resizing now = new Resizing(p, stand(), stage);
			now.step(Sizing.RIGHT, -1);
			Assert.assertNotEquals(where, "" + first, now.value(Sizing.RIGHT));
			now.done();
			stage.tries(null);
			lay();
			Assert.assertNotEquals(where, first, floats ? stand().floatWidth() : stand().sideWidth());
			now = new Resizing(p, stand(), stage);
			now.reset();
			Assert.assertEquals(where, "" + first, now.value(Sizing.RIGHT));
			now.done();
			stage.tries(null);
			lay();
			Assert.assertEquals(where, first, floats ? stand().floatWidth() : stand().sideWidth());
		}
	}

	@Test
	@Config(qualifiers = PHONE)
	public void theFirstDayOfAPhone() throws Exception {
		start(1170, 2580);
		firstDay(Shared.Modes.SIZES_SIDE_NARROW, Shared.Modes.SIZES_FLOAT_NARROW);
		// The top of a keyboard for one hand sizes its keys, as on the whole width; its left edge has no handle, and would do
		// as the right one.
		use(Modes.LEFT);
		Resizing now = new Resizing(Store.prefs(t.k), stand(), stage);
		int height = now.sizes.height,
			across = now.across;
		now.step(Sizing.TOP, 1);
		Assert.assertEquals(height + 1, now.sizes.height);
		now.step(Sizing.LEFT, -1);
		Assert.assertTrue(now.across < across);
		stage.tries(null);
		int high = stage.getHeight();
		stage.tries(null);
		lay();
		Assert.assertEquals("nothing was tried", high, stage.getHeight());
	}

	/** An unfolded screen gets sizes of its own, once: the second time the switch is on already. */
	@Test
	@Config(qualifiers = OPEN)
	public void sizedUnfolded() throws Exception {
		start(1837, 2047);
		firstDay(Shared.Modes.SIZES_SIDE_WIDE, Shared.Modes.SIZES_FLOAT_WIDE);
		use(Stand.FULL);
		SharedPreferences p = Store.prefs(t.k);
		Assert.assertFalse(p.getBoolean(Lying.OPEN_APART, false));
		for (int i = 1; i < 3; i++) {
			int height = Sizing.of(t.v.seen(), t.v.mode()).height;
			Resizing now = new Resizing(p, stand(), stage);
			now.step(Sizing.TOP, 1);
			now.done();
			stage.tries(null);
			lay();
			Assert.assertTrue(p.getBoolean(Lying.OPEN_APART, false));
			Assert.assertEquals(height + 1, Sizing.of(t.v.seen(), t.v.mode()).height);
		}
	}

	/** A word begun in one mode ends in another. */
	@Test
	@Config(qualifiers = PHONE)
	public void aModeChangesInsideAWord() throws Exception {
		start(1170, 2580);
		t.chars("b");
		t.k.act("stand");
		lay();
		named("Main droite").performClick();
		lay();
		t.chars("j");
		sizes();
		named(Shared.Modes.TEXTS_DONE).performClick();
		lay();
		t.chars("r★");
		t.eq("bonjour ");
	}

	// ----- The block that edits a text -----

	private EditBlockView edits() throws Exception {
		Object list = t.f(t.k, "list");
		return list instanceof EditBlockView ? (EditBlockView) list : null;
	}

	private void tapOnBlock(String id) throws Exception {
		EditBlockView v = edits();
		for (EditBlock.Place k : new EditBlock(Store.prefs(t.k), v.getWidth() / dp, v.getHeight() / dp).places) {
			if (!k.id.equals(id)) continue;
			long now = SystemClock.uptimeMillis();
			for (int what : new int[] { MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP }) {
				MotionEvent e = MotionEvent.obtain(now, now, what, k.box.centerX() * dp, k.box.centerY() * dp, 0);
				v.onTouchEvent(e);
				e.recycle();
			}
		}
		lay();
	}

	@Test
	@Config(qualifiers = PHONE)
	public void theBlockTakesThePlaceOfTheLetters() throws Exception {
		start(1170, 2580);
		int high = t.v.getHeight();
		t.k.tool(KeyboardView.EDIT_TOOL);
		lay();
		Rect at = place(edits());
		Assert.assertEquals("no key moves", high, t.v.getHeight());
		Assert.assertEquals(0, at.left);
		Assert.assertEquals(1170, at.width());
		Assert.assertEquals(place(t.v).bottom, at.bottom);
		t.shot(stage, "edit_block");
		t.k.f.e.append("un deux");
		android.text.Selection.setSelection(t.k.f.e, 7);
		tapOnBlock("select");
		Assert.assertTrue(edits().isSelecting());
		tapOnBlock("pad1");
		// The application moves the cursor: here the test does.
		android.text.Selection.setSelection(t.k.f.e, 3, 7);
		t.k.onUpdateSelection(7, 7, 3, 7, -1, -1);
		t.shot(stage, "edit_block_selecting");
		tapOnBlock("right1");
		Assert.assertNotEquals("un deux", t.k.f.e.toString());
		Assert.assertNotNull("a key of the block keeps it open", edits());
		t.k.onUpdateSelection(3, 3, 3, 3, -1, -1);
		tapOnBlock("left1");
		Assert.assertEquals(Shared.EditBlock.TEXTS_EMPTY, t.f(t.k, "notice"));
		tapOnBlock("letters");
		Assert.assertNull(edits());
		t.k.act("edit");
		Assert.assertNotNull(edits());
		t.k.act("edit");
		Assert.assertNull("the same button closes it", edits());
	}

	@Test
	@Config(qualifiers = OPEN)
	public void theBlockStandsBesideTheLettersOfAWideScreen() throws Exception {
		wideBlock(false);
		wideBlock(true);
	}

	private void wideBlock(boolean mirror) throws Exception {
		SharedPreferences p = Store.prefs(org.robolectric.RuntimeEnvironment.getApplication());
		p.edit().putBoolean(EditBlock.MIRROR, mirror).commit();
		int wide = Math.round(720 * 2.625f);
		start(wide, 2048);
		float before = (Float) t.g("unit");
		int high = t.v.getHeight();
		t.k.tool(KeyboardView.EDIT_TOOL);
		lay();
		Rect at = place(edits());
		Assert.assertEquals(Shared.EditBlock.BESIDE * dp, at.width(), 1);
		Assert.assertEquals(mirror ? 0 : wide, mirror ? at.left : at.right);
		Assert.assertEquals("no key moves", high, t.v.getHeight());
		float each = (Float) t.g("unit") / dp;
		Assert.assertTrue("a finger hits each letter: " + each, each >= Shared.Tuning.KEYBOARD_KEY_LEAST);
		float from = (Float) t.g("side"),
			to = from + ((Board) t.g("board")).width * (Float) t.g("unit");
		Assert.assertTrue(from + " " + to + at, mirror ? from >= at.right : to <= at.left);
		t.shot(stage, mirror ? "edit_block_wide_left" : "edit_block_wide");
		t.k.tool(KeyboardView.EDIT_TOOL);
		lay();
		Assert.assertEquals("the letters take their room back", before, (Float) t.g("unit"), .01);
		p.edit().putBoolean(EditBlock.BESIDE, false).commit();
		t.k.tool(KeyboardView.EDIT_TOOL);
		lay();
		Assert.assertEquals(wide, edits().getWidth());
		p.edit().remove(EditBlock.BESIDE).commit();
	}
}

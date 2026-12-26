package keyboard;

import android.view.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.ShadowLooper;

/**
 * The pictures of the website: the real keyboard, drawn as its tests draw it. make-pictures.cjs runs this class
 * and gives the pictures to the site.
 *
 * Each picture first checks what its caption says, so a caption cannot outlive the behavior it tells. The theme is the
 * one that follows the phone, light then dark, as the site shows one or the other.
 */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34)
public class Pictures {

	private static final String PHONE = "w390dp-h860dp",
		UNFOLDED = "w700dp-h780dp",
		LIGHT = "-notnight-xhdpi",
		DARK = "-night-xhdpi";
	/** The widths of both screens in pixels: twice their width in dp. */
	private static final int NARROW = 780,
		OPEN = 1400;

	private final KeyboardTest stage = new KeyboardTest();

	@Before
	public void french() {
		stage.french();
	}

	@Test
	@Config(qualifiers = PHONE + LIGHT)
	public void phoneLight() throws Exception {
		phone("light");
	}

	@Test
	@Config(qualifiers = PHONE + DARK)
	public void phoneDark() throws Exception {
		phone("dark");
	}

	@Test
	@Config(qualifiers = UNFOLDED + LIGHT)
	public void openLight() throws Exception {
		open("light");
	}

	@Test
	@Config(qualifiers = UNFOLDED + DARK)
	public void openDark() throws Exception {
		open("dark");
	}

	@Test
	@Config(qualifiers = PHONE + LIGHT)
	public void settingsLight() throws Exception {
		settings("light");
	}

	@Test
	@Config(qualifiers = PHONE + DARK)
	public void settingsDark() throws Exception {
		settings("dark");
	}

	private void phone(String look) throws Exception {
		begin(NARROW);
		typed("bjr");
		offers("bonjour");
		draw("star", look);
		stage.write("★");
		stage.eq("bonjour");

		typed("Ma regle");
		offers("règle");
		draw("accents", look);
		stage.write(" ");
		stage.eq("Ma règle ");

		typed("jesuis");
		offers("je suis");
		draw("glued", look);
		stage.write(" ");
		stage.eq("je suis ");

		// The bar of a layer shows its buttons, not a next word.
		Store.prefs(stage.k).edit().putBoolean(Learned.NEXT, false).commit();
		typed("");
		Assert.assertTrue(stage.v.tips.isEmpty());
		stage.tap(Board.ALT, null);
		draw("altgr", look);
		stage.tap(Board.ALT, null);

		for (String id : new String[] { "azerty", "bepo" }) {
			Store.choose(stage.k, id);
			settle();
			draw(id, look);
		}
		stage.k.list();
		settle();
		draw("list", look);
	}

	private void open(String look) throws Exception {
		begin(OPEN);
		Assert.assertEquals(Mode.SPLIT, Mode.now(Store.prefs(stage.k), true));
		draw("hands", look);
	}

	private void settings(String look) throws Exception {
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putString("theme", "system").commit();
		Reglages app = stage.page();
		ViewGroup all = (ViewGroup) ((ViewGroup) app.findViewById(android.R.id.content)).getChildAt(0);
		page(app, all, -1);
		stage.shot(all, "site-start-" + look);
		page(app, all, Reglages.THEME);
		stage.shot(all, "site-themes-" + look);
	}

	private void page(Reglages app, ViewGroup all, int page) {
		app.show(page);
		ShadowLooper.idleMainLooper();
		all.measure(
			View.MeasureSpec.makeMeasureSpec(all.getWidth(), View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(all.getHeight(), View.MeasureSpec.EXACTLY)
		);
		all.layout(0, 0, all.getWidth(), all.getHeight());
	}

	/** Opens the keyboard, its dictionaries read. */
	private void begin(int width) throws Exception {
		stage.start(width);
		Store.prefs(stage.k).edit().putString("theme", "system").putBoolean("caps", false).commit();
		stage.ready();
		stage.v.shift = 0;
		settle();
	}

	private void settle() {
		ShadowLooper.idleMainLooper();
		stage.lay();
	}

	private void typed(String text) {
		stage.after(text);
		settle();
	}

	/** The first suggestion of the bar. */
	private void offers(String text) {
		Assert.assertFalse("nothing is offered for « " + text + " »", stage.v.tips.isEmpty());
		Assert.assertEquals(text, stage.v.tips.get(0).label);
	}

	private void draw(String name, String look) throws Exception {
		stage.shot(stage.fr, "site-" + name + "-" + look);
	}
}

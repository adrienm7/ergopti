package keyboard;

import android.content.Context;
import android.graphics.*;
import android.graphics.SurfaceTexture;
import android.media.*;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.nio.file.Files;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadow.api.Shadow;
import org.robolectric.shadows.*;
import org.robolectric.shadows.util.DataSource;

/** What stands around the keys when the phone gives a strange picture, no sound, or an interrupted finger. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class PartsLimitsTest extends Bench {

	private static Object part(Object of, String name) throws Exception {
		java.lang.reflect.Field f = of.getClass().getDeclaredField(name);
		f.setAccessible(true);
		return f.get(of);
	}

	// ----- The background -----

	/** An animated picture of this size and length. */
	@Implements(Movie.class)
	public static class Turning {

		static int wide, lasts, shown, at;
		static boolean none;

		@Implementation
		protected static Movie decodeFile(String path) {
			return none ? null : Shadow.newInstanceOf(Movie.class);
		}

		@Implementation
		protected int width() {
			return wide;
		}

		@Implementation
		protected int height() {
			return 30;
		}

		@Implementation
		protected int duration() {
			return lasts;
		}

		@Implementation
		protected boolean setTime(int ms) {
			at = ms;
			return true;
		}

		@Implementation
		protected void draw(Canvas c, float x, float y) {
			shown++;
			c.drawColor(0xff112233);
		}
	}

	private static void back(Context c, String kind, long at) {
		Store.prefs(c).edit().putString("back", kind).putLong("backAt", at).putInt("veil", 0).commit();
	}

	private static void lay(View f, int w, int h) {
		f.measure(
			View.MeasureSpec.makeMeasureSpec(w, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(h, View.MeasureSpec.EXACTLY)
		);
		f.layout(0, 0, w, h);
	}

	/** A picture that moves is drawn at its time, over the whole ground; one that does not move is drawn once. */
	@Test
	@Config(shadows = Turning.class)
	public void aPictureThatMoves() throws Exception {
		start(1170);
		Files.write(Fond.file(k).toPath(), png(40, 30));
		Turning.none = false;
		Turning.wide = 40;
		for (int lasts : new int[] { 0, 700 }) {
			Turning.lasts = lasts;
			Turning.shown = 0;
			Fond f = new Fond(k);
			back(k, "gif", lasts + 1);
			f.refresh(v.colors);
			f.live(lasts > 0);
			lay(f, 100, 60);
			ShadowSystemClock.advanceBy(java.time.Duration.ofMillis(130));
			Bitmap b = AccessTest.drawn(f);
			Assert.assertEquals(1, Turning.shown);
			Assert.assertTrue("" + Turning.at, lasts == 0 ? Turning.at == 0 : Turning.at < 700);
			Assert.assertEquals(0xff112233, b.getPixel(1, 1) | 0);
			Assert.assertEquals(0xff112233, b.getPixel(98, 58) | 0);
		}
		// Not one of its kind: the picture is shown as it is.
		for (boolean none : new boolean[] { true, false }) {
			Turning.none = none;
			Turning.wide = 0;
			Fond f = new Fond(k);
			back(k, "gif", none ? 11 : 12);
			f.refresh(v.colors);
			Assert.assertNull(part(f, "gif"));
			Assert.assertEquals(40, ((Bitmap) part(f, "still")).getWidth());
		}
	}

	private static byte[] png(int w, int h) {
		Bitmap b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
		b.eraseColor(0xffcc5533);
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(Bitmap.CompressFormat.PNG, 100, o);
		return o.toByteArray();
	}

	/** Neither too wide for the screen nor too heavy for the memory, whatever its shape. */
	@Test
	public void aPictureTooLarge() throws Exception {
		start(1170);
		int[][] all = {
			{ 2600, 40, 1300 },
			{ 1000, 13000, 500 },
			{ 900, 40, 900 },
		};
		for (int i = 0; i < all.length; i++) {
			Files.write(Fond.file(k).toPath(), png(all[i][0], all[i][1]));
			Fond f = new Fond(k);
			back(k, "image", i + 1);
			f.refresh(v.colors);
			Assert.assertEquals(all[i][0] + "x" + all[i][1], all[i][2], ((Bitmap) part(f, "still")).getWidth(), 1);
		}
	}

	/** From one color to the other, drawn again only when one of the two changes. */
	@Test
	public void aGroundOfTwoColors() throws Exception {
		start(1170);
		Fond f = new Fond(k);
		Palette p = Palette.of(k);
		p.top = 0xff102030;
		p.back = 0xff405060;
		f.refresh(p);
		android.graphics.drawable.Drawable first = f.getBackground();
		f.refresh(p);
		Assert.assertSame(first, f.getBackground());
		p.back = 0xff405061;
		f.refresh(p);
		Assert.assertNotSame(first, f.getBackground());
		p.top = p.back;
		f.refresh(p);
		Assert.assertEquals(p.back, ((android.graphics.drawable.ColorDrawable) f.getBackground()).getColor());
	}

	/** A film twice as wide as it is high. */
	@Implements(MediaPlayer.class)
	public static class Wide extends ShadowMediaPlayer {

		@Implementation
		protected int getVideoWidth() {
			return 200;
		}

		@Implementation
		protected int getVideoHeight() {
			return 100;
		}
	}

	/** A film fills the ground whatever its shape, waits for the keyboard, and one that breaks stops nothing. */
	@Test
	@Config(shadows = Wide.class)
	public void aFilm() throws Exception {
		start(1170);
		List<MediaPlayer> players = new ArrayList<>();
		ShadowMediaPlayer.setCreateListener((p, s) -> players.add(p));
		ShadowMediaPlayer.addMediaInfo(
			DataSource.toDataSource(Fond.file(k).getPath()),
			new ShadowMediaPlayer.MediaInfo(5000, 0)
		);
		Store.write(Fond.file(k), "film");
		Fond f = new Fond(k);
		back(k, "video", 1);
		f.refresh(v.colors);
		TextureView screen = (TextureView) f.getChildAt(0);
		SurfaceTexture t = new SurfaceTexture(0);
		f.onSurfaceTextureAvailable(t, 100, 100);
		ShadowMediaPlayer film = Shadows.shadowOf(players.get(0));
		ShadowLooper.idleMainLooper(1, TimeUnit.SECONDS);
		Assert.assertFalse("the keyboard is closed", players.get(0).isPlaying());
		lay(f, 100, 100);
		float[] m = new float[9];
		screen.getTransform(new Matrix()).getValues(m);
		Assert.assertEquals("cut on its sides, not flattened", 2, m[Matrix.MSCALE_X], .01);
		Assert.assertEquals(1, m[Matrix.MSCALE_Y], .01);
		Assert.assertEquals(-50, m[Matrix.MTRANS_X], .01);
		f.live(true);
		Assert.assertTrue(players.get(0).isPlaying());
		// It broke meanwhile: the keys go on.
		film.setState(ShadowMediaPlayer.State.ERROR);
		film.setInvalidStateBehavior(ShadowMediaPlayer.InvalidStateBehavior.EMULATE);
		f.live(false);
		f.live(true);
		f.release();
		Assert.assertNull(part(f, "video"));
		f.onSurfaceTextureSizeChanged(t, 50, 50);
	}

	// ----- The sounds -----

	private Sounds sounds() throws Exception {
		// The one of another test writes in the folder of another phone.
		java.lang.reflect.Field only = Sounds.class.getDeclaredField("only");
		only.setAccessible(true);
		only.set(null, null);
		return Sounds.of(k);
	}

	private void made() throws Exception {
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("sounds")) t.join();
		ShadowLooper.idleMainLooper();
	}

	/** Heard late rather than never when it was asked for, and silent when its file cannot be written. */
	@Test
	public void aSoundThatIsNotReady() throws Exception {
		start(1170);
		String set = Sounds.key("typewriter", "letter"),
			other = Sounds.key("wood", "letter"),
			third = Sounds.key("drop", "letter");
		Sounds s = sounds();
		plays(s, "none", false);
		s.use(Collections.singleton(set));
		plays(s, set, true);
		made();
		SoundPool pool = (SoundPool) part(s, "pool");
		Map<?, ?> coming = (Map<?, ?>) part(s, "coming"),
			there = (Map<?, ?>) part(s, "there");
		Integer id = null;
		for (Object some : coming.keySet()) id = (Integer) some;
		Assert.assertNotNull(id);
		int take = (Integer) ((Map<?, ?>) part(s, "takes")).get(id);
		java.lang.reflect.Method came = Sounds.class.getDeclaredMethod("came", SoundPool.class, int.class, int.class);
		came.setAccessible(true);
		came.invoke(s, pool, id, 1);
		Assert.assertEquals("it did not load", 0, ((int[]) there.get(set))[take]);
		came.invoke(s, pool, 9999, 0);
		Assert.assertArrayEquals("nobody asked for it", new int[((int[]) there.get(set)).length], (int[]) there.get(set));
		Assert.assertEquals(set, part(s, "waited"));
		came.invoke(s, pool, id, 0);
		Assert.assertEquals((int) id, ((int[]) there.get(set))[take]);
		Assert.assertNull("it waits no more", part(s, "waited"));
		// Another sound: what still comes from the former one is let go.
		s.use(Collections.singleton(other));
		came.invoke(s, pool, id, 0);
		Assert.assertFalse(there.containsKey(set));
		made();
		// No room for the files.
		java.lang.reflect.Method files = Sounds.class.getDeclaredMethod("files", String.class);
		files.setAccessible(true);
		for (File f : (File[]) files.invoke(s, third)) {
			Assert.assertTrue(f.delete());
			VaultTest.stuck(new File(f.getPath() + ".part"));
		}
		s.use(Collections.singleton(third));
		made();
		Assert.assertEquals("none of them comes", Collections.emptyMap(), part(s, "coming"));
		plays(s, third, false);
	}

	private static void plays(Sounds s, String name, boolean waits) {
		s.play(name, 0, 0, .5f, 1, 0, waits);
	}

	// ----- The floating keyboard -----

	private Stage stage() throws Exception {
		start(1170);
		k.setInputView(fr);
		Stage s = (Stage) f(k, "stage");
		around(s);
		s.stand().use(Stand.FLOAT);
		s.refresh();
		around(s);
		return s;
	}

	private void around(Stage s) {
		for (int i = 0; i < 2; i++) {
			ShadowLooper.idleMainLooper();
			s.measure(
				View.MeasureSpec.makeMeasureSpec(1170, View.MeasureSpec.EXACTLY),
				View.MeasureSpec.makeMeasureSpec(2580, View.MeasureSpec.AT_MOST)
			);
			s.layout(0, 0, s.getMeasuredWidth(), s.getMeasuredHeight());
		}
	}

	private static boolean touch(View v, int what, float x, float y) {
		MotionEvent e = MotionEvent.obtain(0, 0, what, x, y, 0);
		boolean r = v.dispatchTouchEvent(e);
		e.recycle();
		return r;
	}

	/** Past an edge it follows the finger a little; another finger, or one Android took away, moves nothing. */
	@Test
	public void aKeyboardPulledPastTheEdge() throws Exception {
		Stage s = stage();
		View panel = (View) part(s, "panel"),
			bar = named(s, "Déplacer le clavier");
		Stand now = s.stand();
		Assert.assertTrue("it is taken before it moves", touch(bar, MotionEvent.ACTION_MOVE, 500, 500));
		Assert.assertEquals(0, panel.getTranslationX(), 0);
		for (int side : new int[] { -1, 1 }) {
			touch(bar, MotionEvent.ACTION_DOWN, 0, 0);
			touch(bar, MotionEvent.ACTION_MOVE, side * 5000, side * 9000);
			float room = side < 0 ? 0 : s.getWidth() - panel.getWidth(),
				past = Math.abs(panel.getLeft() + panel.getTranslationX() - room);
			Assert.assertTrue("" + past, past > 0 && past <= 14 * v.getResources().getDisplayMetrics().density);
			touch(bar, MotionEvent.ACTION_POINTER_DOWN | (1 << 8), 0, 0);
			Assert.assertTrue(now.floatX() >= 0);
			touch(bar, side < 0 ? MotionEvent.ACTION_UP : MotionEvent.ACTION_CANCEL, side * 5000, side * 9000);
			touch(bar, MotionEvent.ACTION_UP, 0, 0);
			ShadowLooper.idleMainLooper(1, TimeUnit.SECONDS);
			around(s);
			Assert.assertEquals(side < 0 ? 0 : Stand.END, now.floatY());
			Assert.assertEquals(0, panel.getTranslationY(), .01);
		}
	}

	/** As wide as the screen, it has no side to go to: its place stays the middle. */
	@Test
	public void aKeyboardAsWideAsTheScreen() throws Exception {
		Stage s = stage();
		View corner = named(s, "Changer la taille du clavier"),
			bar = named(s, "Déplacer le clavier");
		touch(corner, MotionEvent.ACTION_DOWN, 0, 0);
		touch(corner, MotionEvent.ACTION_MOVE, 5000, 0);
		touch(corner, MotionEvent.ACTION_UP, 5000, 0);
		around(s);
		View panel = (View) part(s, "panel");
		boolean whole = panel.getWidth() == s.getWidth();
		touch(bar, MotionEvent.ACTION_DOWN, 0, 0);
		touch(bar, MotionEvent.ACTION_MOVE, 300, 0);
		touch(bar, MotionEvent.ACTION_UP, 300, 0);
		Assert.assertTrue("" + panel.getWidth(), whole);
		Assert.assertEquals(Stand.END / 2, s.stand().floatX());
		// Measured without a limit, it takes the screen and no more.
		s.measure(View.MeasureSpec.makeMeasureSpec(1170, View.MeasureSpec.EXACTLY), 0);
		Assert.assertEquals(k.getResources().getDisplayMetrics().heightPixels, s.getMeasuredHeight());
		android.graphics.Outline o = new android.graphics.Outline();
		panel.getOutlineProvider().getOutline(panel, o);
		Assert.assertTrue(o.getRadius() > 0);
	}

	@Test
	@Config(sdk = 26)
	public void aFloatingKeyboardOnAndroid8() throws Exception {
		stage();
		Assert.assertEquals(
			"the bar of Android shows the application",
			0,
			k.getWindow().getWindow().getNavigationBarColor()
		);
	}

	// ----- The page of emojis -----

	/** Held, the key that erases goes on until the finger leaves; Enter without anything found writes nothing. */
	@Test
	public void theEmojiPageErases() throws Exception {
		start(1170);
		ready();
		Robolectric.buildActivity(android.app.Activity.class).setup().get().setContentView(fr);
		for (int i = 0; i < 9; i++) type("a");
		Emojis p = picker();
		View erase = named(p, "Effacer dans le texte");
		erase.setPressed(true);
		Assert.assertTrue(erase.performLongClick());
		ShadowLooper.idleMainLooper(300, TimeUnit.MILLISECONDS);
		int left = k.f.e.length();
		Assert.assertTrue("" + left, left < 8);
		erase.setPressed(false);
		ShadowLooper.idleMainLooper(500, TimeUnit.MILLISECONDS);
		Assert.assertEquals(left, k.f.e.length());
		((View) part(p, "field")).performClick();
		settle();
		((View) part(p, "field")).performClick();
		type("zzzzqx");
		settle();
		Assert.assertTrue(((List<?>) part(p, "found")).isEmpty());
		p.entered();
		Assert.assertEquals(left, k.f.e.length());
	}

	/** The title of a group is pushed away by the next one, and never leaves its place else. */
	@Test
	public void theTitleOfAGroup() throws Exception {
		start(1170);
		Emojis p = picker();
		ListView list = (ListView) part(p, "list");
		TextView sticky = (TextView) part(p, "sticky");
		boolean pushed = false,
			still = false;
		for (int i = 0; i < list.getCount(); i++) {
			list.setSelectionFromTop(i, -list.getChildAt(0).getHeight() + sticky.getHeight() / 2);
			settle();
			float at = sticky.getTranslationY();
			Assert.assertTrue("" + at, at <= 0 && at > -sticky.getHeight() - 1);
			pushed |= at < 0;
			still |= at == 0;
		}
		Assert.assertTrue(pushed && still);
	}

	// ----- The fonts of emojis -----

	private void refused(InputStream in, String why) throws Exception {
		try {
			EmojiStyle.keep(k, in);
			Assert.fail(why);
		} catch (IOException e) {
			Assert.assertEquals(why, e.getMessage());
		}
		Assert.assertFalse("nothing of it stays", new File(k.getFilesDir(), "own.part").exists());
	}

	/** A font too heavy, of letters only, or that cannot be kept, changes nothing. */
	@Test
	public void aFontRefused() throws Exception {
		start(1170);
		InputStream endless = new InputStream() {
			@Override
			public int read() {
				return 1;
			}

			@Override
			public int read(byte[] b, int at, int n) {
				return n;
			}
		};
		refused(endless, "police trop lourde");
		refused(
			new ByteArrayInputStream(new byte[] { 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }),
			"ce fichier n’est pas une police d’emojis en couleurs"
		);
		VaultTest.stuck(EmojiStyle.own(k));
		refused(new FileInputStream("tests/data/squares.ttf"), "fichier non enregistré");
		Assert.assertEquals(EmojiStyle.PHONE, EmojiStyle.chosen(k));
		Store.prefs(k).edit().putString(EmojiStyle.STYLE, EmojiStyle.OWN).commit();
		Assert.assertEquals("its font is gone", EmojiStyle.PHONE, EmojiStyle.chosen(k));
		Store.prefs(k).edit().putString(EmojiStyle.STYLE, "of an earlier version").commit();
		Assert.assertEquals(EmojiStyle.PHONE, EmojiStyle.chosen(k));
	}

	@Test
	public void whatIsAnEmoji() {
		for (String s : new String[] { "", "a", "é", "\uFE0F" }) Assert.assertFalse(s, EmojiStyle.is(s));
		for (String s : new String[] { "\uD83D\uDE00", "\u2764\uFE0F" }) Assert.assertTrue(s, EmojiStyle.is(s));
	}
}

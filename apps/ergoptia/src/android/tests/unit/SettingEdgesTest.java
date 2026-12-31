package keyboard;

import static org.junit.Assert.*;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.media.AudioManager;
import android.net.Uri;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** The pages of the settings when there is nothing, one thing or too much to show, and the downloads when the user changed their mind. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class SettingEdgesTest extends Options {

	private final Context c = RuntimeEnvironment.getApplication();

	@After
	public void phoneAgain() {
		EmojiStyle.changed = EmojiStyle.arrived = null;
		EmojiStyle.list = null;
	}

	/** Whether a page says this, inside a longer line or not. */
	private static void told(View w, String text) {
		assertTrue(words(w) + " without " + text, words(w).contains(text));
	}

	private View root() {
		return a.findViewById(android.R.id.content);
	}

	private void row(View all, String text) {
		View w = says(all, text);
		assertNotNull(text, w);
		while (!w.hasOnClickListeners()) w = (View) w.getParent();
		w.performClick();
		settle(a);
	}

	private Ui page(LinearLayout into) {
		Ui ui = new Ui(a);
		into.removeAllViews();
		into.setOrientation(LinearLayout.VERTICAL);
		ui.begin(into);
		return ui;
	}

	// ----- Backups -----

	/** Many changes are counted past the first ones, one more is told as one; what was done is taken back from the bar. */
	@Test
	public void manyChanges() throws Exception {
		open(1170);
		Map<String, Object> now = new TreeMap<>(p.getAll());
		BackupPage page = null;
		for (java.lang.reflect.Field f : Reglages.class.getDeclaredFields())
			if (f.getType() == BackupPage.class) {
				f.setAccessible(true);
				page = (BackupPage) f.get(a);
			}
		assertNotNull(page);
		int shown = ReflectionHelpers.getStaticField(BackupPage.class, "SHOWN");
		Set<String> said = new TreeSet<>();
		p.edit().clear().commit();
		int most = 0;
		// Each setting that the page of the changes can name, one more each time.
		for (String[] x : Profiles.ALL)
			for (Map.Entry<String, Object> v : Profiles.values(x).entrySet()) now.put(v.getKey(), v.getValue());
		Map<String, Object> after = new TreeMap<>();
		for (Map.Entry<String, Object> x : now.entrySet()) {
			after.put(x.getKey(), x.getValue());
			int n = Changes.between(p.getAll(), after).size();
			if (n <= shown || n == most) continue;
			most = n;
			ReflectionHelpers.callInstanceMethod(
				page,
				"show",
				ClassParameter.from(String.class, "Essai"),
				ClassParameter.from(Map.class, after),
				ClassParameter.from(View.class, null),
				ClassParameter.from(int.class, n - shown),
				ClassParameter.from(
					ReflectionHelpers.loadClass(getClass().getClassLoader(), "keyboard.BackupPage$Change"),
					null
				),
				ClassParameter.from(String.class, "")
			);
			String text = words(dialog().getWindow().getDecorView());
			assertTrue(text, text.contains(n - shown == 1 ? "… et 1 autre" : "… et " + (n - shown) + " autres"));
			assertTrue(text, text.contains(n - shown == 1 ? "1 réglage du fichier" : n - shown + " réglages du fichier"));
			dialog().dismiss();
		}
		assertTrue("" + most, most > shown + 1);
	}

	/** The last changes are taken back from the newest to the oldest, as many as are kept. */
	@Test
	public void theLastChanges() {
		open(1170);
		UndoBar bar = new UndoBar(new Ui(a));
		int most = ReflectionHelpers.getStaticField(UndoBar.class, "MOST");
		List<Integer> back = new ArrayList<>(),
			wanted = new ArrayList<>();
		for (int i = 0; i < most + 2; i++) {
			int n = i;
			bar.offer(
				"change " + i,
				new Act() {
					void run() {
						back.add(n);
					}
				}
			);
			assertEquals("change " + i, FilesTest.undone(bar));
			if (i > 1) wanted.add(0, i);
		}
		while (bar.getVisibility() == View.VISIBLE) says(bar, "Annuler").performClick();
		assertEquals(wanted, back);
		bar.offer(
			"last",
			new Act() {
				void run() {}
			}
		);
		bar.clear();
		assertNull(FilesTest.undone(bar));
	}

	// ----- The place the copies take -----

	/** One copy, several, one picture, several. */
	@Test
	public void theCopiesInPlainWords() throws Exception {
		open(1170);
		Clips live = Clips.live();
		live.ready();
		String[][] all = {
			{ "1", "0", "1 texte et 0 image", "1 copie retirée" },
			{ "2", "1", "2 textes et 1 image", "3 copies retirées" },
			{ "0", "2", "0 texte et 2 images", "2 copies retirées" },
		};
		for (String[] g : all) {
			live.all.clear();
			int texts = Integer.parseInt(g[0]);
			for (int i = 0; i < texts + Integer.parseInt(g[1]); i++) {
				Clips.Clip x = new Clips.Clip();
				x.text = "t" + i;
				x.at = System.currentTimeMillis();
				if (i >= texts) x.picture = "none" + i + ".png";
				live.all.add(x);
			}
			a.show(Reglages.THEME);
			a.show(Reglages.CLIPS);
			settle(a);
			told(root(), g[2] + ". Toucher");
			row(root(), "Place utilisée");
			says(dialog().getWindow().getDecorView(), "Tout").performClick();
			settle(a);
			assertEquals(g[3], "" + ShadowToast.getTextOfLatestToast());
			assertTrue(live.all.isEmpty());
		}
	}

	// ----- A theme pasted -----

	/** Nothing copied, or a copy without words, is no theme. */
	@Test
	public void nothingToPaste() {
		open(1170);
		LinearLayout l = new LinearLayout(a);
		int[] worn = new int[1];
		ThemePages pages = new ThemePages(
			page(l),
			new Act() {
				void run() {
					worn[0]++;
				}
			}
		);
		pages.share();
		ClipboardManager board = (ClipboardManager) a.getSystemService(Context.CLIPBOARD_SERVICE);
		row(l, "Copier le thème");
		CharSequence theme = board.getPrimaryClip().getItemAt(0).getText();
		ClipData[] copies = {
			null,
			ClipData.newIntent("", new Intent("x")),
			ClipData.newPlainText("", ""),
			ClipData.newPlainText("", theme),
		};
		for (int i = 0; i < copies.length; i++) {
			if (copies[i] == null) board.clearPrimaryClip();
			else board.setPrimaryClip(copies[i]);
			row(l, "Coller un thème reçu");
			assertEquals(i == 3 ? 1 : 0, worn[0]);
			if (i < 3) assertEquals("Aucun thème dans le texte copié", "" + ShadowToast.getTextOfLatestToast());
		}
	}

	/** The keys shown beside the colors are a picture: no touch changes them. */
	@Test
	public void aPictureIsNoKeyboard() throws Exception {
		open(1170);
		Class<?> still = ReflectionHelpers.loadClass(getClass().getClassLoader(), "keyboard.ThemeEditor$Still");
		ViewGroup g = (ViewGroup) ReflectionHelpers.callConstructor(still, ClassParameter.from(Ui.class, new Ui(a)));
		AimsPicture aims = new AimsPicture(a, AimsPicture.shown(new Ui(a), false, a));
		int[] touched = new int[1];
		for (ViewGroup w : new ViewGroup[] { g, aims }) {
			View inside = new View(a);
			inside.setOnTouchListener((x, e) -> {
				touched[0]++;
				return true;
			});
			// The page lays the background, then the keys over it.
			if (w == g) w.addView(new View(a), new ViewGroup.LayoutParams(-1, -1));
			w.addView(inside, new ViewGroup.LayoutParams(-1, -1));
			w.measure(
				View.MeasureSpec.makeMeasureSpec(900, View.MeasureSpec.EXACTLY),
				View.MeasureSpec.makeMeasureSpec(900, View.MeasureSpec.EXACTLY)
			);
			w.layout(0, 0, 900, 900);
			inside.layout(0, 0, 900, 900);
			MotionEvent e = MotionEvent.obtain(0, 0, 0, 100, 100, 0);
			assertFalse(w.dispatchTouchEvent(e));
			assertEquals(0, touched[0]);
		}
	}

	/** The picture says how many touches it stands on, before and after they move the areas. */
	@Test
	public void theTouchesOfThePicture() throws Exception {
		open(1170);
		String code = Store.layout(k).rows.keySet().iterator().next();
		for (int n : new int[] { Aims.LEAST - 1, Aims.LEAST }) {
			Aims.forget(k);
			LinearLayout l = new LinearLayout(a);
			Ui ui = page(l);
			KeyboardView w = AimsPicture.shown(ui, false, a);
			w.aims.field(true);
			for (int i = 0; i < n; i++) {
				w.aims.touch(code, "x", 0, 0, .1f, .1f);
				w.aims.settle();
			}
			assertEquals(n, w.aims.touches());
			AimsPicture.learned(
				ui,
				w,
				new Act() {
					void run() {}
				}
			);
			told(
				l,
				n + (n < Aims.LEAST ? " appuis retenus ici ; les zones bougent" : " appuis retenus ici : les zones suivent")
			);
		}
	}

	// ----- Physical keyboards and held signs -----

	/** The keyboard whose layout left with a backup is said to follow the screen, as the one that never had its own. */
	@Test
	public void theLayoutOfEachKeyboard() {
		open(1170);
		String[][] all = {
			{ Keyboards.SAME, "Comme à l’écran" },
			{ "own-gone", "Comme à l’écran" },
			{ "ergopti", Store.layout(new Worn(a, Collections.<String, Object>singletonMap("layout", "ergopti"))).name },
		};
		for (String[] g : all) {
			p.edit()
				.putString(Keyboards.key("abc", Keyboards.NAME), "Clavier")
				.putString(Keyboards.key("abc", Keyboards.LAYOUT), g[0])
				.commit();
			LinearLayout l = new LinearLayout(a);
			PhysicalPage.keyboards(
				page(l),
				new Act() {
					void run() {}
				}
			);
			assertNotNull(g[1], says(l, g[1]));
		}
	}

	/** The list of the layouts closes from its cross and chooses nothing. */
	@Test
	public void aListClosed() {
		open(1170);
		String[] chosen = { "none" };
		LinearLayout l = new LinearLayout(a);
		Dialogues.layouts(
			page(l),
			null,
			new Dialogues.Chosen() {
				public void chosen(String s) {
					chosen[0] = s;
				}
			}
		);
		AlertDialog d = dialog();
		Chooser v = chooser(d.getWindow().getDecorView());
		Chooser.Host h = ReflectionHelpers.getField(v, "host");
		h.typing(null);
		assertTrue(d.isShowing());
		h.close();
		assertFalse(d.isShowing());
		assertEquals("none", chosen[0]);
	}

	private static Chooser chooser(View w) {
		if (w instanceof Chooser) return (Chooser) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			Chooser c = chooser(((ViewGroup) w).getChildAt(i));
			if (c != null) return c;
		}
		return null;
	}

	/** Two languages at once keep the layouts measured in both; Enter without any found chooses nothing. */
	@Test
	public void theFiltersOfTheLayouts() {
		open(1170);
		List<String> chosen = new ArrayList<>();
		Chooser v = new Chooser(
			a,
			new Chooser.Host() {
				public void chosen(String id) {
					chosen.add(id);
				}

				public void close() {}

				public void typing(PageInput s) {}
			},
			Palette.of(a),
			1170,
			false
		);
		List<Store.Item> shown = ReflectionHelpers.getField(v, "shown");
		int both = ReflectionHelpers.getStaticField(Chooser.class, "BOTH");
		Scores s = Scores.of(a);
		int[] kept = new int[both + 1];
		for (int filter : new int[] { 0, both }) {
			filter(v, filter);
			kept[filter] = shown.size();
			for (Store.Item t : shown) if (filter == both) assertTrue(t.id, s.writes(t.id, "fr") && s.writes(t.id, "en"));
		}
		assertTrue(kept[both] > 0 && kept[both] < kept[0]);
		v.entered();
		assertEquals(1, chosen.size());
		ReflectionHelpers.callInstanceMethod(v, "typed", ClassParameter.from(String.class, "zzzzqx"));
		assertTrue(shown.isEmpty());
		v.entered();
		assertEquals("nothing more", 1, chosen.size());
	}

	private void filter(Chooser v, int n) {
		p.edit().putInt(ReflectionHelpers.getStaticField(Chooser.class, "FILTER"), n).commit();
		ReflectionHelpers.callInstanceMethod(v, "again");
	}

	// ----- Sounds and vibrations -----

	/** A long press and a step are felt as such whatever the choice, and make no sound of Android. */
	@Test
	public void whatIsFelt() {
		open(1170);
		ShadowAudioManager m = Shadows.shadowOf((AudioManager) c.getSystemService(Context.AUDIO_SERVICE));
		assertNotNull(m);
		p.edit()
			.putBoolean(Feel.SOUND, true)
			.putString(Feel.SET, Feel.ANDROID)
			.putBoolean(Feel.VIBRATE, true)
			.putString(Feel.KIND, Feel.ANDROID)
			.commit();
		int[] felt = new int[1],
			haptics = ReflectionHelpers.getStaticField(Feel.class, "HAPTICS");
		Feel f = new Feel(
			new View(a) {
				@Override
				public boolean performHapticFeedback(int what, int flags) {
					felt[0] = what;
					return true;
				}
			}
		);
		for (boolean apart : new boolean[] { true, false }) {
			p.edit().putBoolean(Feel.APART, apart).commit();
			for (int e = 0; e < Shared.Feedback.EVENTS_ID.length; e++) {
				int base = Feel.base(e);
				if (base < 0) continue;
				// What comes in the same instant as something greater is left out.
				ShadowSystemClock.advanceBy(java.time.Duration.ofMillis(Shared.Feedback.MEETS_WINDOW));
				f.at(e);
				boolean own = apart || !Shared.Feedback.BASES_HEARD[base];
				assertEquals(Shared.Feedback.EVENTS_ID[e] + " " + apart, haptics[own ? base : 0], felt[0]);
			}
		}
	}

	// ----- Pictures -----

	/** A picture with holes is laid on white for an application that takes no hole, one without stays as it is. */
	@Test
	public void aPictureWithoutHoles() throws Exception {
		for (Bitmap.CompressFormat how : new Bitmap.CompressFormat[] {
			Bitmap.CompressFormat.PNG,
			Bitmap.CompressFormat.JPEG,
		}) {
			Bitmap b = Bitmap.createBitmap(30, 30, Bitmap.Config.ARGB_8888);
			if (how == Bitmap.CompressFormat.JPEG) b.eraseColor(0xff2266cc);
			File from = new File(c.getCacheDir(), "from." + how);
			try (FileOutputStream o = new FileOutputStream(from)) {
				b.compress(how, 100, o);
			}
			File made = ReflectionHelpers.callStaticMethod(
				Fit.class,
				"turned",
				ClassParameter.from(Context.class, c),
				ClassParameter.from(File.class, from),
				ClassParameter.from(String.class, "image/jpeg"),
				ClassParameter.from(boolean.class, true)
			);
			int color = BitmapFactory.decodeFile(made.getPath()).getPixel(15, 15);
			int wanted = how == Bitmap.CompressFormat.PNG ? 0xffffffff : 0xff2266cc;
			for (int shift = 0; shift < 24; shift += 8) assertEquals(
				how + " " + Integer.toHexString(color),
				(wanted >> shift) & 255,
				(color >> shift) & 255,
				6
			);
		}
	}

	// ----- Downloads -----

	/** The files of a test, wanted or not. */
	private static final class Files extends Downloads {

		boolean wanted = true;
		int changes, arrivals;
		final List<String> cleared = new ArrayList<>();

		Files() {
			super("Essais", "test.part");
		}

		List<Offer> offers(Context c) {
			return Collections.emptyList();
		}

		boolean wanted(Context c, String code) {
			return wanted;
		}

		File file(Context c, Offer o) {
			return new File(c.getFilesDir(), o.code);
		}

		void clear(Context c, String code, File but) {
			cleared.add(code);
		}

		byte[] carried(Context c, String name, int most) {
			return new byte[0];
		}

		void changed() {
			changes++;
		}

		void arrived() {
			arrivals++;
		}
	}

	/** A file nobody wants any more leaves no message when it fails, and leaves the phone when it comes. */
	@Test
	public void nobodyWaitsForIt() {
		Downloads.Offer o = new Downloads.Offer("https://example.org/", "x\tx.gz\t100\tabc");
		Object[][] all = {
			{ true, "", 0, 0 },
			{ false, "", 1, 0 },
			{ true, "raté", 0, 1 },
			{ false, "raté", 0, 0 },
		};
		for (Object[] g : all) {
			Files f = new Files();
			f.wanted = (Boolean) g[0];
			f.running.put("x", 0);
			Web.Progress told = ReflectionHelpers.callInstanceMethod(
				f,
				"follow",
				ClassParameter.from(Downloads.Offer.class, o)
			);
			told.read(50);
			told.read(50);
			ShadowLooper.idleMainLooper();
			assertEquals(50, (int) f.running.get("x"));
			assertEquals("told once", 1, f.changes);
			told.read(80);
			f.running.clear();
			ShadowLooper.idleMainLooper();
			assertTrue("a late word brings nothing back", f.running.isEmpty());
			ReflectionHelpers.callInstanceMethod(
				f,
				"end",
				ClassParameter.from(Context.class, c),
				ClassParameter.from(Downloads.Offer.class, o),
				ClassParameter.from(String.class, g[1])
			);
			ShadowLooper.runUiThreadTasks();
			assertEquals(g[2], f.cleared.size());
			assertEquals(g[3], f.waiting.size());
			assertEquals(((String) g[1]).isEmpty() ? 1 : 0, f.arrivals);
			ShadowLooper.idleMainLooper(3, TimeUnit.HOURS);
		}
	}

	/** A phone without room is not taken for a network that failed. */
	@Test
	public void noRoomLeft() throws Exception {
		File full = new File("/dev/full");
		Assume.assumeTrue(full.exists());
		OutputStream o = ReflectionHelpers.callStaticMethod(
			Downloads.class,
			"written",
			ClassParameter.from(File.class, full)
		);
		try {
			o.write(new byte[10]);
			fail("written");
		} catch (IOException e) {
			assertEquals("not written", e.getMessage());
		}
	}

	// ----- The styles of emojis -----

	/** A trial version without the fonts says so; a font is found by its set, its end and its version. */
	@Test
	public void aStyleWithoutAFont() throws Exception {
		open(1170);
		String line = "carres\tcarres.ttf\t9\tabcdef0123456789abcdef\tCarrés\tNous\t42\n";
		EmojiStyle.list = "none\n" + line;
		p.edit().putString(EmojiStyle.STYLE, "carres").commit();
		assertEquals("Cette version d’essai n’a pas ces emojis", EmojiStyle.status(k));
		String name = ReflectionHelpers.callStaticMethod(
			EmojiStyle.class,
			"name",
			ClassParameter.from(String.class, "carres")
		);
		assertTrue(new File(k.getFilesDir(), name + "x.part").createNewFile());
		assertEquals("Cette version d’essai n’a pas ces emojis", EmojiStyle.status(k));
		File former = new File(k.getFilesDir(), name + "former.ttf");
		assertTrue(former.createNewFile());
		assertEquals("", EmojiStyle.status(k));
		EmojiStyle.list = "https://example.org/\nother\to.ttf\t9\tabcdef0123456789abcdef\tAutre\tNous\t42\n" + line;
		assertEquals(former, stored());
		Downloads.Offer o = null;
		Downloads files = ReflectionHelpers.getStaticField(EmojiStyle.class, "FILES");
		for (Downloads.Offer x : files.offers(k)) if (x.code.equals("carres")) o = x;
		File now = files.file(k, o);
		assertTrue(now.createNewFile());
		assertEquals(now, stored());
		assertTrue(now.delete() && former.delete());
		// Nobody looks at the settings when it comes.
		files.changed();
		files.arrived();
		int[] told = new int[2];
		EmojiStyle.changed = () -> told[0]++;
		EmojiStyle.arrived = () -> told[1]++;
		files.changed();
		files.arrived();
		assertEquals("[1, 1]", Arrays.toString(told));
		assertTrue(files.carried(k, "emoji-styles.tsv", 1 << 20).length > 100);
	}

	private File stored() {
		return ReflectionHelpers.callStaticMethod(
			EmojiStyle.class,
			"stored",
			ClassParameter.from(Context.class, k),
			ClassParameter.from(String.class, "carres")
		);
	}

	/** The words of a language in an application that carries them. */
	@Test
	public void theWordsTheApplicationCarries() throws Exception {
		Downloads files = ReflectionHelpers.getStaticField(Languages.class, "FILES");
		assertTrue(files.carried(c, "emoji-styles.tsv", 1 << 20).length > 100);
	}
}

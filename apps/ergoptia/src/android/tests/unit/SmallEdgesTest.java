package keyboard;

import static org.junit.Assert.*;

import android.app.Activity;
import android.content.*;
import android.graphics.*;
import android.net.Uri;
import android.os.*;
import android.view.*;
import android.widget.FrameLayout;
import ergopti.dictionary.KeyNeighbours;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** The last side of each condition: a list that ends, a text that is empty, a page that is closed before its answer. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class SmallEdgesTest extends Bench {

	private final Context c = RuntimeEnvironment.getApplication();

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	private static ClassParameter<?>[] with(Object... pairs) {
		ClassParameter<?>[] all = new ClassParameter<?>[pairs.length / 2];
		for (int i = 0; i < all.length; i++) all[i] = param((Class<?>) pairs[2 * i], pairs[2 * i + 1]);
		return all;
	}

	@SuppressWarnings({ "unchecked", "rawtypes" })
	private static ClassParameter<?> param(Class type, Object value) {
		return ClassParameter.from(type, value);
	}

	private static <T> T of(Class<?> in, String name, Object... pairs) {
		return ReflectionHelpers.callStaticMethod(in, name, with(pairs));
	}

	private static <T> T on(Object it, String name, Object... pairs) {
		return ReflectionHelpers.callInstanceMethod(it, name, with(pairs));
	}

	// ----- Texts -----

	/** A piece that was said stays apart from a word, not from a sign, nor from nothing. */
	@Test
	public void aPieceBeforeAnother() {
		Speech s = new Speech(c);
		s.field(new android.view.inputmethod.EditorInfo());
		s.begins("", 0, "fr-FR");
		String[][] all = {
			{ "un", "deux", "un " },
			{ "un", "2", "un " },
			{ "un", "", "un" },
			{ "un", "!", "un" },
			{ "", "deux", "" },
			{ "l’", "ami", "l’" },
		};
		for (String[] x : all) assertEquals(x[0] + "|" + x[1], x[2], s.ends(x[0], x[1]));
	}

	/** « virgule » is a word after an article, even one that ends with an apostrophe; a sign after anything else. */
	@Test
	public void aSignOrItsName() {
		Dictated d = new Dictated("fr");
		Object[][] all = {
			{ "une ", true },
			{ "l’", true },
			{ "l'", true },
			{ "d’ ", true },
			{ "zorglub ", false },
			{ "’", false },
			{ " ’", false },
			{ "1’", false },
			{ "", false },
			{ "- ", false },
		};
		for (Object[] x : all)
			assertEquals(
				"<" + x[0] + ">",
				x[1],
				ReflectionHelpers.<Boolean>callInstanceMethod(
					d,
					"bare",
					with(String.class, x[0], int.class, ((String) x[0]).length())
				)
			);
	}

	/** Words after a text that ends with a sign or that has no word: none. */
	@Test
	public void theWordsThatFollow() throws Exception {
		Learned l = new Learned(c);
		for (int i = 0; i < 4; i++) l.typed("bonjour zorglub");
		for (String s : new String[] { "", "bonjour", " ", "bonjour ! ", "12 ", "! " })
			assertEquals(s, "[]", l.next(s, 3).toString());
	}

	/** The numbers written in the file of learned words: whole, short and of digits alone. */
	@Test
	public void theNumbersOfAFile() {
		Object[][] all = {
			{ "0", 0 },
			{ "12", 12 },
			{ "", -1 },
			{ "1234567890123", -1 },
			{ "1x", -1 },
			{ "/1", -1 },
			{ "1:", -1 },
			{ "-1", -1 },
		};
		for (Object[] x : all)
			assertEquals(
				(String) x[0],
				x[1],
				of(
					ReflectionHelpers.loadClass(getClass().getClassLoader(), "ergopti.dictionary.LearnedHost"),
					"toNumber",
					String.class,
					x[0]
				)
			);
	}

	/** A finger beside the space bar missed it; one above it or far from it did not, nor on keys without one. */
	@Test
	public void besideTheSpaceBar() {
		KeyNeighbours with = new KeyNeighbours(
				Arrays.asList(new KeyNeighbours.Key("a", 0, 0, 1, 1), new KeyNeighbours.Key(" ", 2, 2, 4, 1))
			),
			without = new KeyNeighbours(Arrays.asList(new KeyNeighbours.Key("a", 0, 0, 1, 1)));
		Object[][] all = {
			{ 3f, 2.5f, true },
			{ 1.7f, 2.5f, true },
			{ 6.3f, 2.5f, true },
			{ 3f, 3.3f, true },
			{ 1.5f, 2.5f, false },
			{ 6.5f, 2.5f, false },
			{ 3f, 1.9f, false },
			{ 3f, 3.5f, false },
		};
		for (Object[] x : all) {
			assertEquals(x[0] + " " + x[1], x[2], on(with, "isBesideSpaceBar", float.class, x[0], float.class, x[1]));
			assertEquals(false, on(without, "isBesideSpaceBar", float.class, x[0], float.class, x[1]));
		}
	}

	/** The signs chosen for a key while it writes nothing on this layer. */
	@Test
	public void ownSignsOfAnEmptyLayer() {
		Layout l = Store.layout(c, Shared.Defaults.LAYOUT);
		Held.choose(prefs(), l.id, "KeyF", "a b");
		assertEquals("[a, b]", Held.signs(prefs(), l, "KeyF", null, java.util.Collections.<String>emptyList()).toString());
		assertEquals(
			"[A, B]",
			Held.signs(prefs(), l, "KeyF", "X", java.util.Collections.<String>emptyList()).subList(1, 3).toString()
		);
	}

	/** One letter wrong, missing, added or two exchanged: found; two letters wrong are not. */
	@Test
	public void aMistakeInASearch() {
		Object[][] all = {
			{ "vibration", "vibratoin", true },
			{ "vibration", "vibation", true },
			{ "vibration", "vibrration", true },
			{ "vibration", "vibrzton", false },
			{ "vibra", "vibrta", true },
			{ "vibr", "vibro", true },
			{ "vibrat", "vibrta", true },
			{ "vib", "vibro", false },
			{ "vibrac", "vibrzz", false },
			{ "vibrz", "vibryx", false },
		};
		for (Object[] x : all)
			assertEquals(x[0] + " " + x[1], x[2], of(Finder.class, "begins", String.class, x[0], String.class, x[1]));
	}

	// ----- The phone -----

	/** The charge that Android tells without its scale says nothing. */
	@Test
	public void aChargeWithoutAScale() {
		for (int[] x : new int[][] {
			{ 5, 0, 0 },
			{ 5, 100, 1 },
			{ 90, 100, 0 },
		}) {
			c.sendStickyBroadcast(
				new Intent(Intent.ACTION_BATTERY_CHANGED)
					.putExtra(BatteryManager.EXTRA_LEVEL, x[0])
					.putExtra(BatteryManager.EXTRA_SCALE, x[1])
			);
			assertEquals(x[0] + "/" + x[1], x[2] == 1, of(Sparing.class, "low", Context.class, c));
		}
	}

	/** The color of an application is read once. */
	@Test
	public void theColorOfAnApplication() {
		assertEquals(0, AppColor.of(c, ""));
		int first = AppColor.of(c, c.getPackageName());
		assertEquals(first, AppColor.of(c, c.getPackageName()));
		assertEquals(0, AppColor.of(c, "org.nowhere"));
	}

	/** What was typed is forgotten in time, with a keyboard that lives and without one. */
	@Test
	public void whatWasTypedIsForgotten() throws Exception {
		prefs().edit().putInt(ClipLimits.TYPED, 60).commit();
		for (boolean lives : new boolean[] { true, false }) {
			ReflectionHelpers.setStaticField(Typed.class, "live", new java.lang.ref.WeakReference<Typed>(null));
			if (lives) start(1170);
			new Forget().onReceive(c, new Intent(Vault.TYPED));
			Clips.later(() -> {});
			written();
			assertEquals("[]", new Vault(c, Vault.TYPED).read().toString());
		}
	}

	/** The application is told once the forgetting is done, when it waits for it. */
	@Test
	public void theForgettingSaysItIsDone() throws Exception {
		ReflectionHelpers.setStaticField(Typed.class, "live", new java.lang.ref.WeakReference<Typed>(null));
		BroadcastReceiver f = new Forget();
		c.registerReceiver(f, new IntentFilter(Vault.TYPED), Context.RECEIVER_EXPORTED);
		c.sendBroadcast(new Intent(Vault.TYPED));
		ShadowLooper.idleMainLooper();
		written();
		c.unregisterReceiver(f);
		assertEquals("[]", new Vault(c, Vault.TYPED).read().toString());
	}

	/** An empty clipboard gives no theme. */
	@Test
	public void nothingToPaste() {
		ClipboardManager b = c.getSystemService(ClipboardManager.class);
		Activity a = Robolectric.buildActivity(Activity.class).setup().get();
		Object page = ReflectionHelpers.callConstructor(ThemePages.class, constructor(ThemePages.class, new Ui(a)));
		b.clearPrimaryClip();
		assertEquals("", on(page, "copied"));
		b.setPrimaryClip(ClipData.newPlainText("", "theme"));
		assertEquals("theme", on(page, "copied"));
		b.setPrimaryClip(ClipData.newIntent("", null));
		assertEquals("", on(page, "copied"));
	}

	/** The arguments of a constructor: `first`, then nothing. */
	private static ClassParameter<?>[] constructor(Class<?> k, Object first) {
		Class<?>[] all = k.getDeclaredConstructors()[0].getParameterTypes();
		ClassParameter<?>[] r = new ClassParameter<?>[all.length];
		for (int i = 0; i < all.length; i++) r[i] = param(all[i], all[i].isInstance(first) ? first : null);
		return r;
	}

	// ----- Pictures -----

	/** A picture as detailed as noise is no sticker: it says so rather than being sent too heavy. */
	@Test
	public void aStickerTooHeavy() throws Exception {
		Bitmap b = Bitmap.createBitmap(1400, 1400, Bitmap.Config.ARGB_8888);
		int[] p = new int[1400 * 1400];
		Random r = new Random(1);
		for (int i = 0; i < p.length; i++) p[i] = r.nextInt() | 0xff000000;
		b.setPixels(p, 0, 1400, 0, 0, 1400, 1400);
		try {
			of(Sticker.class, "packed", Bitmap.class, b);
			fail("packed");
		} catch (RuntimeException e) {
			Throwable t = e;
			while (t.getCause() != null) t = t.getCause();
			assertTrue("" + t, t instanceof IOException && t.getMessage().contains("trop détaillée"));
		}
	}

	/** The subject alone keeps its background when that is not plain: nothing to cut out. */
	@Test
	public void aSubjectWithoutAPlainGround() {
		Bitmap b = Bitmap.createBitmap(64, 64, Bitmap.Config.ARGB_8888);
		int[] p = new int[64 * 64];
		Random r = new Random(1);
		for (int i = 0; i < p.length; i++) p[i] = r.nextInt() | 0xff000000;
		b.setPixels(p, 0, 64, 0, 0, 64, 64);
		assertNull(of(Sticker.class, "cut", Bitmap.class, b, Rect.class, null));
		assertNotNull(of(Sticker.class, "cut", Bitmap.class, b, Rect.class, new Rect(0, 0, 64, 64)));
	}

	// ----- Pages closed too soon -----

	/** Something else is looked for before the page was read: the first reading stops there. */
	@Test
	public void anotherSearchBeforeTheFirstOne() {
		Activity a = Robolectric.buildActivity(Activity.class).setup().get();
		Ui ui = new Ui(a);
		FrameLayout f = new FrameLayout(a);
		android.widget.LinearLayout l = new android.widget.LinearLayout(a);
		f.addView(l);
		a.setContentView(f);
		ui.into(l);
		List<String> read = new ArrayList<>();
		SearchBox.Host h = new SearchBox.Host() {
			public boolean read(Finder into, int page) {
				read.add(System.identityHashCode(into) + ":" + page);
				return page < 2;
			}

			public String title(int page) {
				return "page " + page;
			}

			public String icon(int page) {
				return Icons.SETTINGS;
			}

			public void open(Finder.Line x) {}

			public void searching(boolean on) {}
		};
		SearchBox s = ReflectionHelpers.callConstructor(SearchBox.class, with(Ui.class, ui, SearchBox.Host.class, h));
		android.widget.EditText field = ReflectionHelpers.getField(s, "field");
		field.setText("a");
		s.forget();
		on(s, "show");
		field.setText("ab");
		field.setText("");
		ShadowLooper.idleMainLooper();
		assertEquals("one reading, page after page: " + read, 3, new HashSet<>(read).size());
		assertEquals(1, new HashSet<>(Arrays.asList(read.get(0).split(":")[0], read.get(2).split(":")[0])).size());
	}

	/** The answer of a site comes once the page is closed: nobody is told. */
	@Test
	public void theAnswerAfterThePage() throws Exception {
		Web.net = (address, most) -> {
			throw new IOException("away");
		};
		for (boolean closed : new boolean[] { false, true }) {
			Activity a = Robolectric.buildActivity(Activity.class).setup().get();
			ShadowToast.reset();
			GifKeys.check(a, new Ui(a), Web.Source.values()[0]);
			if (closed) a.finish();
			for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("key")) t.join(60000);
			ShadowLooper.idleMainLooper();
			assertEquals(closed, ShadowToast.getLatestToast() == null);
		}
	}

	/** An answer that is no answer to this page; and a change that fails leaves the settings and says so. */
	@Test
	public void theBackupsThatFail() throws Exception {
		Activity a = Robolectric.buildActivity(Activity.class).setup().get();
		BackupPage p = (BackupPage) ReflectionHelpers.callConstructor(
			BackupPage.class,
			constructor(BackupPage.class, new Ui(a))
		);
		assertFalse(p.chosen(999, Uri.parse("content://nowhere/1")));
		Class<?> change = ReflectionHelpers.loadClass(getClass().getClassLoader(), "keyboard.BackupPage$Change");
		Object fails = java.lang.reflect.Proxy.newProxyInstance(
			getClass().getClassLoader(),
			new Class<?>[] { change },
			(x, m, y) -> {
				throw new IOException("disque plein");
			}
		);
		ShadowToast.reset();
		on(p, "replace", change, fails, String.class, "fait");
		ShadowLooper.idleMainLooper();
		assertTrue("" + ShadowToast.getTextOfLatestToast(), ShadowToast.getTextOfLatestToast().contains("disque plein"));
	}

	// ----- Fonts -----

	/** A choice whose font cannot come in this version says it; one of the phone has nothing to say. */
	@Test
	public void emojisThatCannotCome() {
		EmojiStyle.list = "";
		String[] all = { EmojiStyle.APPLICATION };
		ReflectionHelpers.setStaticField(EmojiStyle.class, "replaces", true);
		prefs().edit().putString(EmojiStyle.STYLE, EmojiStyle.PHONE).commit();
		assertEquals("", EmojiStyle.status(c));
		int waits = 0;
		for (String id : all) {
			prefs().edit().putString(EmojiStyle.STYLE, id).commit();
			if (EmojiStyle.status(c).equals("Cette version d’essai n’a pas ces emojis")) waits++;
		}
		ReflectionHelpers.setStaticField(EmojiStyle.class, "replaces", false);
		assertEquals(1, waits);
		Runnable was = EmojiStyle.arrived;
		int[] told = new int[1];
		EmojiStyle.arrived = () -> told[0]++;
		EmojiStyle.FILES.arrived();
		EmojiStyle.arrived = null;
		EmojiStyle.FILES.arrived();
		EmojiStyle.arrived = was;
		assertEquals(1, told[0]);
	}

	/** A language chosen without its words, in a version that cannot bring them, says it. */
	@Test
	public void wordsThatCannotCome() {
		Languages.list = "";
		prefs().edit().putBoolean("words_de", true).commit();
		assertEquals("Cette version d’essai n’a pas ces mots", Languages.status(c, "de"));
		assertEquals("those that are here", "", Languages.status(c, "fr"));
		prefs().edit().putBoolean("words_de", false).commit();
		assertEquals("", Languages.status(c, "de"));
	}

	// ----- Keys -----

	/** The digits with their tools at the left, at the right or without any: each digit once, and nothing on another. */
	@Test
	public void theToolsOfTheDigits() {
		Pad.Kind kind = Pad.of(android.text.InputType.TYPE_CLASS_NUMBER);
		for (String side : new String[] { "left", "right", "none" }) {
			prefs().edit().putString(Pad.SIDES, side).commit();
			Board b = Pad.board(prefs(), kind, Pad.order(prefs(), kind));
			float five = -1,
				tool = -1;
			for (Board.Key k : b.keys) {
				if ("5".equals(k.code)) five = k.x;
				if (k.kind == Board.CLIPS) tool = k.x;
				for (Board.Key o : b.keys)
					assertTrue(
						side,
						o == k ||
							o.x >= k.x + k.w - .01f ||
							o.x + o.w <= k.x + .01f ||
							o.y >= k.y + k.h - .01f ||
							o.y + o.h <= k.y + .01f
					);
			}
			assertEquals(side, !side.equals("none"), tool >= 0);
			if (tool >= 0) assertEquals(side, side.equals("left"), tool < five);
		}
	}

	/** Without the keys of the middle, or side by side, the row of Ctrl and Alt is whole. */
	@Test
	public void theRowOfAModifier() {
		prefs().edit().putBoolean("modsFold", true).commit();
		String row = null;
		for (java.lang.reflect.Field f : Modifiers.class.getDeclaredFields())
			if (f.getName().equals("ROW")) row = ReflectionHelpers.getStaticField(f);
		prefs()
			.edit()
			.putBoolean(row + Mode.NARROW.key, true)
			.commit();
		String before = ReflectionHelpers.getStaticField(Modifiers.class, "BEFORE"),
			after = ReflectionHelpers.getStaticField(Modifiers.class, "AFTER");
		Object[][] all = {
			{ null, null },
			{ before, null },
			{ null, after },
			{ before, after },
		};
		for (float apart : new float[] { 0, 5 })
			for (Object[] x : all) {
				Board b = new Board();
				b.width = 12;
				if (x[0] != null) b.key(Board.CHAR, (String) x[0], 3, 0, 1);
				if (x[1] != null) b.key(Board.CHAR, (String) x[1], 4 + apart, 0, 1);
				int keys = b.keys.size();
				Modifiers.row(b, prefs(), Mode.NARROW);
				assertTrue(b.keys.size() > keys);
				boolean cut = x[0] != null && x[1] != null && apart > 0;
				boolean over = false;
				for (Board.Key k : b.keys.subList(keys, b.keys.size())) over |= k.x + k.w > 4.01f && k.x < 8.99f;
				assertEquals(Arrays.toString(x) + apart, !cut, over);
			}
	}

	/** Two fingers on a list to sort: the second one changes nothing. */
	@Test
	public void aSecondFingerOnAList() {
		Activity a = Robolectric.buildActivity(Activity.class).setup().get();
		Reglages r = page();
		View grip = null;
		prefs().edit().putBoolean("bar", true).commit();
		for (java.lang.reflect.Field f : Reglages.class.getDeclaredFields())
			if (f.getName().equals("BAR") && f.getType() == int.class) r.show(ReflectionHelpers.getStaticField(f));
		Deque<View> all = new ArrayDeque<>();
		all.add(r.getWindow().getDecorView());
		while (!all.isEmpty()) {
			View v = all.pop();
			if (v.getClass().getName().contains("Sorted$")) grip = v;
			if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) all.add(
				((ViewGroup) v).getChildAt(i)
			);
		}
		Assume.assumeNotNull(grip);
		Map<String, ?> was = new HashMap<>(prefs().getAll());
		for (int action : new int[] { MotionEvent.ACTION_DOWN, MotionEvent.ACTION_HOVER_MOVE, MotionEvent.ACTION_CANCEL }) {
			MotionEvent e = MotionEvent.obtain(0, 0, action, 5, 5, 0);
			grip.onTouchEvent(e);
			e.recycle();
		}
		assertEquals(was, prefs().getAll());
		assertNotNull(a);
	}

	/** A place that learned nothing is not written. */
	@Test
	public void nothingLearnedNothingWritten() throws Exception {
		start(1170);
		ready();
		Aims a = v.aims;
		ReflectionHelpers.setField(a, "dirty", true);
		int files = new File(c.getApplicationInfo().dataDir).list().length;
		a.save();
		assertEquals(false, ReflectionHelpers.getField(a, "dirty"));
		assertEquals(files, new File(c.getApplicationInfo().dataDir).list().length);
	}

	/** The wheel turned over for the other hand: what was at the right is at the left. */
	@Test
	public void aWheelTurnedOver() {
		Layout l = Store.layout(c, "board-wheel");
		Board right = l.big.board(0, false),
			left = l.big.board(0, true);
		float[] a = new float[2],
			b = new float[2];
		RectF r = new RectF(0, 0, 300, 300);
		int moved = 0;
		for (int i = 0; i < right.keys.size(); i++) {
			if (right.keys.get(i).kind != Board.CHAR) continue;
			l.big.board(0, false);
			l.big.middle(right.keys.get(i), r, 100, 100, a);
			l.big.board(0, true);
			for (Board.Key k : left.keys) if (Objects.equals(k.code, right.keys.get(i).code)) l.big.middle(k, r, 100, 100, b);
			if (Math.abs(a[0] - b[0]) > 1) moved++;
		}
		assertTrue("nothing moved", moved > 0);
	}

	/** Braille: Backspace takes back what waits, else erases. */
	@Test
	public void whatBrailleTakesBack() {
		for (String field : new String[] { "none", "waiting", "half", "capital", "number" }) {
			int[] waits = new int[1];
			Way.Host h = new Way.Host() {
				public void wrote(String text) {}

				public void waits() {
					waits[0]++;
				}

				public void refused() {}
			};
			Way b = (Way) ReflectionHelpers.callConstructor(Braille.class, constructor(Braille.class, h));
			if (field.equals("waiting") || field.equals("half")) ReflectionHelpers.setField(b, field, "1");
			else if (!field.equals("none")) ReflectionHelpers.setField(b, field, true);
			assertEquals(field, !field.equals("none"), b.back());
			assertEquals(field.equals("none") ? 0 : 1, waits[0]);
			assertFalse("once", b.back());
		}
	}
}

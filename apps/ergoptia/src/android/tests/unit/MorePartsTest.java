package keyboard;

import static org.junit.Assert.*;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.*;
import android.graphics.Bitmap;
import android.graphics.RectF;
import android.net.Uri;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Settings, copies, names and pictures at their limits: one and many, none, and what an application leaves out. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class MorePartsTest extends Options {

	private final Context c = RuntimeEnvironment.getApplication();

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	private View root() {
		return a.getWindow().getDecorView();
	}

	/** Presses the row that says this. */
	private void row(String text) {
		View w = says(root(), text);
		assertNotNull(text, w);
		while (!w.isClickable()) w = (View) w.getParent();
		w.performClick();
		settle();
	}

	// ----- Settings worn for a picture, and brought back -----

	/** Settings that nobody changes answer like the true ones, and each kind of value goes back as it was. */
	@Test
	public void settingsOfEachKind() {
		Map<String, Object> all = new HashMap<>();
		all.put("aLong", 5_000_000_000L);
		all.put("aBoolean", true);
		all.put("aNumber", 3);
		all.put("aText", "x");
		all.put("aFloat", 1.5f);
		all.put("aSet", Collections.singleton("y"));
		SharedPreferences p = new Worn(c, all).getSharedPreferences("any", 0);
		assertEquals(5_000_000_000L, p.getLong("aLong", 1));
		assertEquals(1, p.getLong("none", 1));
		assertEquals(1.5f, p.getFloat("aFloat", 0), 0);
		assertEquals(Collections.singleton("y"), p.getStringSet("aSet", null));
		assertTrue(p.contains("aText"));
		assertFalse(p.contains("none"));
		assertEquals(all, p.getAll());
		all.remove("aFloat");
		all.remove("aSet");
		prefs().edit().putString("gone", "z").commit();
		Worn.put(prefs(), all);
		assertEquals(all, prefs().getAll());
	}

	/** Every shade of Enter is one of its own; a name of another version gives the usual one. */
	@Test
	public void theShadesOfEnter() {
		Map<Integer, String> seen = new HashMap<>();
		for (String s : Palette.ENTERS) {
			prefs().edit().putString(Palette.ENTER, s).commit();
			seen.put(Palette.of(c).vivid, s);
		}
		assertEquals(Palette.ENTERS.length, seen.size());
		prefs().edit().putString(Palette.ENTER, "of another version").commit();
		assertTrue(seen.containsKey(Palette.of(c).vivid));
	}

	/** The line around a rounded shape, or none. */
	@Test
	public void aShapeWithItsLine() {
		int[] colors = new int[2];
		for (int i = 0; i < 2; i++) {
			prefs()
				.edit()
				.putString(Palette.EDGE, i == 0 ? "none" : "strong")
				.putInt(Palette.EDGE_WIDTH, 4)
				.commit();
			android.graphics.drawable.GradientDrawable g = Palette.of(c).edged(0xff808080, 0, 2);
			g.setBounds(0, 0, 40, 40);
			Bitmap b = Bitmap.createBitmap(40, 40, Bitmap.Config.ARGB_8888);
			g.draw(new android.graphics.Canvas(b));
			assertEquals(0xff808080, b.getPixel(20, 20));
			colors[i] = b.getPixel(1, 20);
		}
		assertEquals(0xff808080, colors[0]);
		assertNotEquals(colors[0], colors[1]);
	}

	/** A height that is no number leaves its row out, and the others stay. */
	@Test
	public void aRowWithoutAHeight() {
		String row = Bottom.write(Bottom.keys(Bottom.SIDE_CLIPS));
		assertEquals(2, Center.parse(row + "*1/" + row + "*2").size());
		assertEquals(1, Center.parse(row + "*x/" + row + "*2").size());
		assertEquals(Center.HIGHEST, Center.parse(row + "*99").get(0).h, 0);
	}

	// ----- Combined keys -----

	/** Ctrl and Alt are given up by a second tap, each by its own; a sign no key writes sends nothing. */
	@Test
	public void theKeysOfACombination() throws Exception {
		start(1170);
		ready();
		for (int kind : new int[] { Board.CTRL, Board.ALT }) {
			v.mods.tap(kind);
			assertTrue(v.mods.armed());
			v.mods.tap(kind);
			assertFalse(v.mods.armed());
		}
		List<String> sent = new ArrayList<>();
		k.f = new Fake(v) {
			public boolean sendKeyEvent(KeyEvent e) {
				if (e.getAction() == 0 && !KeyEvent.isModifierKey(e.getKeyCode())) sent.add(
					e.getKeyCode() + "/" + e.isCtrlPressed()
				);
				return true;
			}
		};
		for (String s : new String[] { "c", "4", " ", "/", "é", "€", "☃" }) {
			v.mods.tap(Board.CTRL);
			k.value(s);
		}
		String all = sent.toString();
		assertTrue(all, all.startsWith("[31/true, 11/true, 62/true, 76/true"));
		assertFalse("no key of Android writes it", all.contains("0/" + "true, 0"));
		assertEquals("nothing is written", "", k.f.e.toString());
	}

	/** A pair around a selection whose place is unknown is written with its text; without a text, nothing is. */
	@Test
	public void aPairWithoutAPlace() {
		Wrap w = Wrap.of("(", Wrap.groups(prefs()));
		assertNotNull(w);
		for (int[] at : new int[][] {
			{ -1, -1 },
			{ 1, -1 },
			{ -1, 1 },
		}) {
			StringBuilder wrote = new StringBuilder();
			InputConnection f = new BaseInputConnection(new View(c), true) {
				public CharSequence getSelectedText(int flags) {
					return " mot ";
				}

				public ExtractedText getExtractedText(ExtractedTextRequest q, int flags) {
					ExtractedText t = new ExtractedText();
					t.text = " mot ";
					t.selectionStart = at[0];
					t.selectionEnd = at[1];
					return t;
				}

				public boolean commitText(CharSequence t, int n) {
					wrote.append(t);
					return true;
				}
			};
			assertTrue(w.around(f));
			assertEquals(" (mot) ", wrote.toString());
		}
		InputConnection none = new BaseInputConnection(new View(c), true) {
			public CharSequence getSelectedText(int flags) {
				return null;
			}
		};
		assertFalse(w.around(none));
	}

	// ----- Pictures and emojis -----

	/** Two pictures kept in the same instant have two files. */
	@Test
	public void twoPicturesOfOneInstant() throws Exception {
		ByteArrayOutputStream png = new ByteArrayOutputStream();
		Bitmap b = Bitmap.createBitmap(40, 40, Bitmap.Config.ARGB_8888);
		b.eraseColor(0xff2266cc);
		b.compress(Bitmap.CompressFormat.PNG, 100, png);
		Set<String> files = new HashSet<>();
		Memes.Meme first = Memes.add(c, new ByteArrayInputStream(png.toByteArray()), "un");
		files.add(first.file);
		File folder = Memes.file(c, first).getParentFile();
		// Every name of the next instants is taken.
		long now = System.currentTimeMillis();
		for (long at = now; at < now + 5000; at++) assertTrue(
			new File(folder, "meme-" + at + ".png").createNewFile() || true
		);
		Memes.Meme second = Memes.add(c, new ByteArrayInputStream(png.toByteArray()), "deux");
		assertTrue(files.add(second.file));
		assertEquals("its own picture", png.size(), Memes.file(c, second).length());
		assertEquals(2, Memes.all(c).size());
	}

	/** A cell of an emoji draws it large; without one it stays empty. */
	@Test
	public void theCellOfAnEmoji() throws Exception {
		start(1170);
		Emojis p = picker();
		List<EmojiRows.Cell> all = cells(p);
		assertFalse(all.isEmpty());
		android.widget.ListView l = list(p);
		assertNotNull(l.getAdapter().getItem(0));
		EmojiRows.Cell one = new EmojiRows.Cell(c, new EmojiRows.Brush(c, Palette.of(c)));
		one.layout(0, 0, 100, 100);
		Bitmap b = AccessTest.drawn(one);
		assertTrue("nothing is drawn", b.sameAs(Bitmap.createBitmap(b.getWidth(), b.getHeight(), b.getConfig())));
	}

	private static ListView list(View w) {
		if (w instanceof ListView) return (ListView) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			ListView l = list(((ViewGroup) w).getChildAt(i));
			if (l != null) return l;
		}
		return null;
	}

	// ----- Names -----

	/** An application of contacts that answers nothing gives no name, and the reading goes on. */
	@Test
	public void contactsThatAnswerNothing() {
		Shadows.shadowOf((android.app.Application) c).grantPermissions(android.Manifest.permission.READ_CONTACTS);
		prefs().edit().putBoolean(Names.CONTACTS, true).putBoolean(Names.APPS, false).commit();
		assertTrue(Names.read(c).isEmpty());
	}

	/** The names are read again when a setting changed, or when they are old, not at each field. */
	@Test
	public void whenNamesAreReadAgain() throws Exception {
		prefs().edit().putBoolean(Names.APPS, true).commit();
		Names.Reader r = new Names.Reader(c);
		for (java.lang.reflect.Method m : Names.Reader.class.getDeclaredMethods())
			if (m.getParameterCount() == 1 && m.getParameterTypes()[0] == boolean.class) {
				m.setAccessible(true);
				Object[] seen = new Object[4];
				m.invoke(r, false);
				seen[0] = org.robolectric.util.ReflectionHelpers.getField(r, "last");
				m.invoke(r, false);
				seen[1] = org.robolectric.util.ReflectionHelpers.getField(r, "last");
				m.invoke(r, true);
				seen[2] = org.robolectric.util.ReflectionHelpers.getField(r, "last");
				ShadowSystemClock.advanceBy(java.time.Duration.ofDays(2));
				m.invoke(r, false);
				seen[3] = org.robolectric.util.ReflectionHelpers.getField(r, "last");
				assertSame("fresh", seen[0], seen[1]);
				assertNotSame("the setting changed", seen[1], seen[2]);
				assertNotSame("too old", seen[2], seen[3]);
			}
	}

	// ----- Pages -----

	/** One key of the layer changed, then two; a layout that left; and a phone without the page of Android. */
	@Test
	public void thePageOfThePhysicalKeyboard() throws Exception {
		open(1170);
		Iterator<String> keys = Navigation.keys(Navigation.of(a, Store.layout(a).id)).iterator();
		Act none = new Act() {
			void run() {}
		};
		for (int i = 1; i < 3; i++) {
			Navigation.change(a, Store.layout(a).id, keys.next(), Navigation.what("enter"));
			LinearLayout l = new LinearLayout(a);
			Ui ui = new Ui(a);
			ui.begin(l);
			PhysicalPage.navigation(ui, none);
			assertNotNull(says(l, i == 1 ? "1 touche changée" : "2 touches changées"));
		}
		// Not every phone has the page of Android for these keyboards: that of the keyboards opens instead.
		LinearLayout l = new LinearLayout(a);
		Ui ui = new Ui(a);
		ui.begin(l);
		PhysicalPage.system(ui);
		Shadows.shadowOf((android.app.Application) c).checkActivities(true);
		Shadows.shadowOf(c.getPackageManager()).addActivityIfNotPresent(new ComponentName("org.android", "Keyboards"));
		Shadows.shadowOf(c.getPackageManager()).addIntentFilterForActivity(
			new ComponentName("org.android", "Keyboards"),
			new IntentFilter(android.provider.Settings.ACTION_INPUT_METHOD_SETTINGS) {
				{
					addCategory(Intent.CATEGORY_DEFAULT);
				}
			}
		);
		pressed(l).get(0).performClick();
		assertEquals(
			android.provider.Settings.ACTION_INPUT_METHOD_SETTINGS,
			Shadows.shadowOf(a).getNextStartedActivity().getAction()
		);
		prefs()
			.edit()
			.putString(Keyboards.key("abc", Keyboards.NAME), "Clavier de bureau")
			.putString(Keyboards.key("abc", Keyboards.LAYOUT), "own-gone")
			.commit();
		a.show(Reglages.PHYSICAL);
		settle(a);
		assertNotNull(says(root(), "Clavier de bureau"));
		assertFalse(Store.has(c, "own-gone"));
		assertFalse(Store.has(c, "no-such-layout"));
		assertTrue(Store.has(c, Store.items(c).get(0).id));
		assertEquals(Store.items(c).get(0).name, Store.items(c).get(0).toString());
	}

	/** How many copies left is said for one and for many, and how many pictures there are. */
	@Test
	public void theCopiesRemoved() throws Exception {
		open(1170);
		Clips clips = (Clips) f(k, "clips");
		for (int n = 1; n < 3; n++) {
			for (int i = 0; i < n; i++) clips.add("texte " + i);
			a.show(Reglages.CLIPS);
			settle(a);
			row("Place utilisée");
			press(dialog().getWindow().getDecorView(), "Tout");
			settle();
			assertTrue(clips.all.isEmpty());
			assertEquals(n == 1 ? "1 copie retirée" : "2 copies retirées", "" + ShadowToast.getTextOfLatestToast());
		}
	}

	/** A backup is undone from the page made again, and a long list of changes tells how many are left. */
	@Test
	public void aBackupUndone() throws Exception {
		open(1170);
		Activity[] now = new Activity[1];
		((android.app.Application) c).registerActivityLifecycleCallbacks(
			(android.app.Application.ActivityLifecycleCallbacks) java.lang.reflect.Proxy.newProxyInstance(
				getClass().getClassLoader(),
				new Class<?>[] { android.app.Application.ActivityLifecycleCallbacks.class },
				(proxy, m, args) -> {
					if (m.getName().equals("onActivityResumed")) now[0] = (Activity) args[0];
					return null;
				}
			)
		);
		prefs().edit().putInt("text", 90).commit();
		String before = Backup.write(k, false);
		for (int more : new int[] { 0, 1, 2 }) {
			SharedPreferences.Editor e = prefs().edit().putInt("text", 120);
			for (int i = 0; i < more; i++) e.putInt("below" + Mode.values()[i].key, 9);
			e.commit();
			a.show(Reglages.BACKUP);
			Uri u = Uri.parse("content://org.test/backup" + more);
			Shadows.shadowOf(k.getContentResolver()).registerInputStream(
				u,
				new ByteArrayInputStream(before.getBytes("UTF-8"))
			);
			a.onActivityResult(BackupPage.RESTORE, Activity.RESULT_OK, new Intent().setData(u));
			settle();
			dialog().getButton(AlertDialog.BUTTON_POSITIVE).performClick();
			settle();
			assertEquals(90, prefs().getInt("text", 0));
			assertNotNull("the page is made again", now[0]);
			a = (Reglages) now[0];
			press(root(), "Annuler");
			settle();
			assertEquals(120, prefs().getInt("text", 0));
			a = (Reglages) now[0];
		}
	}
}

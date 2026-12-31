package keyboard;

import android.content.*;
import android.content.ClipboardManager;
import android.graphics.*;
import android.view.*;
import android.view.accessibility.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** What the keyboard keeps in files and shows over its keys, damaged, full or in odd places. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class KeptTest extends Bench {

	/** A file cut by a dead battery loses what it held, never the keyboard; what comes next is kept again. */
	@Test
	public void damagedFiles() throws Exception {
		start(1170);
		Clips c = (Clips) f(k, "clips");
		c.add("avant");
		written();
		String clips = Store.text(Clips.file(k));
		write("Zorblax Zorblax Zorblax ");
		k.onFinishInputView(true);
		written();
		String words = Store.text(Learned.file(k));
		Assert.assertTrue(words.contains("Zorblax"));
		for (String cut : new String[] { "", "{", "[]", "[1,2]", "{}", "null", clips.substring(0, clips.length() / 2) }) {
			Store.write(Clips.file(k), cut);
			Clips again = new Clips(k, k);
			Assert.assertEquals(cut, 0, again.all.size());
			again.add("après");
			written();
			Assert.assertEquals("après", new Clips(k, k).all.get(0).text);
			again.stop();
		}
		for (String cut : new String[] {
			"",
			"[",
			"{}",
			"[]",
			"{\"words\":{\"a\":3}}",
			words.substring(0, words.length() / 2),
		}) {
			Store.write(Learned.file(k), cut);
			Learned again = new Learned(k);
			for (int i = 0; i < 3; i++) again.typed("le Quux");
			again.save();
			written();
			Assert.assertTrue(cut, new Learned(k).known().contains("Quux"));
		}
	}

	/** A damaged file is set aside whole, one beside the other, until the user forgets it all; and no part of it is read. */
	@Test
	public void damagedFilesAreSetAside() throws Exception {
		start(1170);
		java.io.File words = Learned.file(k),
			clips = Clips.file(k);
		String half = "{\"words\":{\"Zorblax\":[9,1]},\"pairs\":{\"a\":3}}";
		for (int i = 1; i < 3; i++) {
			Store.write(words, half);
			Learned again = new Learned(k);
			Assert.assertFalse(again.known().contains("Zorblax"));
			Assert.assertFalse(words.exists());
			java.io.File aside = new java.io.File(words.getPath() + ".damaged" + (i == 1 ? "" : "-" + i));
			Assert.assertEquals(half, Store.text(aside));
		}
		Assert.assertTrue(Damaged.any(words));
		Learned.clear(k);
		Assert.assertFalse(Damaged.any(words));
		Store.write(clips, "[{");
		Assert.assertEquals(0, new Clips(k, k).all.size());
		java.io.File aside = new java.io.File(clips.getPath() + ".damaged");
		Assert.assertEquals("[{", Store.text(aside));
		new Clips(k, k).clear(false);
		Assert.assertFalse("emptied with the others", aside.exists());
		Store.write(aside, "[{");
		Store.prefs(k).edit().putInt("clipDays", 7).commit();
		new Clips(k, k).ready();
		Assert.assertTrue("a week is not over", aside.exists());
		Assert.assertTrue(aside.setLastModified(System.currentTimeMillis() - 8 * 86400000L));
		new Clips(k, k).ready();
		Assert.assertFalse("no longer than the copies", aside.exists());
	}

	/** Shown while its hotstrings are still being read, the keyboard waits for nothing; the bar has them once they are. */
	@Test
	public void shownBeforeItIsRead() throws Exception {
		start(1170);
		ready();
		java.lang.reflect.Field read = Clavier.class.getDeclaredField("hotstrings");
		read.setAccessible(true);
		Hotstrings all = Store.waited((java.util.concurrent.Future<Hotstrings>) read.get(k));
		java.util.concurrent.CompletableFuture<Hotstrings> reading = new java.util.concurrent.CompletableFuture<>();
		k.f.commitText("bjr", 1);
		read.set(k, reading);
		k.onStartInputView(k.i, false);
		Assert.assertFalse(bar(), bar().contains("bonjour"));
		reading.complete(all);
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertTrue(bar(), bar().contains("bonjour"));
	}

	/** Every alphabet loses the capital of a sentence and is found without its accents; a word keeps its own capitals. */
	@Test
	public void alphabets() throws Exception {
		start(1170);
		Learned l = new Learned(k);
		for (int i = 0; i < 2; i++) for (String s : new String[] { "Привет", "Έλληνας", "un iPhone", "vers l’arbre" })
			l.typed(s);
		Assert.assertEquals("[привет]", l.suggest("при", 3).toString());
		Assert.assertEquals("[ПРИВЕТ]", l.suggest("ПРИ", 3).toString());
		Assert.assertEquals("[έλληνας]", l.suggest("ελ", 3).toString());
		Assert.assertEquals("[iPhone]", l.suggest("Ip", 3).toString());
		Assert.assertEquals("[l’arbre]", l.suggest("l'ar", 3).toString());
	}

	/** A code is written nowhere, not even as what came before a word. */
	@Test
	public void codesBeforeWords() throws Exception {
		start(1170);
		Learned l = new Learned(k);
		for (int i = 0; i < 2; i++) l.typed("le a1b2 vert");
		l.save();
		written();
		String kept = Store.text(Learned.file(k));
		Assert.assertTrue(kept, kept.contains("vert"));
		Assert.assertFalse(kept, kept.contains("a1b2"));
	}

	/** Thousands of words: the ones typed most, then last, stay. */
	@Test
	public void full() throws Exception {
		start(1170);
		Learned l = new Learned(k);
		for (int i = 0; i < 3; i++) l.typed("le Zorblax");
		StringBuilder w = new StringBuilder();
		for (int i = 0; i < 12000; i++) {
			w.setLength(0);
			for (int n = i + 1000; n > 0; n /= 26) w.append((char) ('a' + (n % 26)));
			l.typed("le " + w + "qx");
		}
		l.save();
		written();
		int words = new org.json.JSONObject(Store.text(Learned.file(k))).getJSONObject("words").length();
		Assert.assertTrue(words + " words", words > 1000 && words <= Learned.MOST_WORDS);
		Assert.assertTrue(new Learned(k).known().contains("Zorblax"));
	}

	/** What is copied: a text once, however often; nothing secret, empty or endless. */
	@Test
	public void copies() throws Exception {
		start(1170);
		Clips c = (Clips) f(k, "clips");
		ClipboardManager m = (ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE);
		c.add("un");
		c.all.get(0).pinned = true;
		c.add("deux");
		c.add("un");
		Assert.assertEquals(2, c.all.size());
		Assert.assertTrue("still pinned", c.all.get(0).pinned && c.all.get(0).text.equals("un"));
		char[] endless = new char[100001];
		Arrays.fill(endless, 'a');
		for (String s : new String[] { "", " \n", new String(endless) }) c.add(s);
		m.setPrimaryClip(ClipData.newRawUri("", android.net.Uri.parse("content://x/1")));
		m.setPrimaryClip(ClipData.newIntent("", new Intent()));
		Assert.assertEquals(2, c.all.size());
		m.setPrimaryClip(ClipData.newHtmlText("", "gras 😀", "<b>gras</b>"));
		Assert.assertEquals("gras 😀", c.all.get(0).text);
		Store.prefs(k).edit().putInt("clipDays", -1).commit();
		c.add("rien");
		Assert.assertTrue(c.all.isEmpty());
	}

	/** A copied screenshot is given again from its page, to the field or the clipboard, and goes with its file. */
	@Test
	public void pictures() throws Exception {
		start(1170);
		Clips c = (Clips) f(k, "clips");
		File shot = new File(k.getCacheDir(), "capture.png");
		Bitmap b = Bitmap.createBitmap(400, 800, Bitmap.Config.ARGB_8888);
		try (FileOutputStream o = new FileOutputStream(shot)) {
			b.compress(Bitmap.CompressFormat.PNG, 100, o);
		}
		c.add(shot, "image/png");
		Clips.Clip kept = c.all.get(0);
		Assert.assertTrue(c.picture(kept).exists() && c.thumbnail(kept).exists());
		k.i.contentMimeTypes = new String[] { "image/*" };
		sent = null;
		k.picture(kept);
		Assert.assertEquals(Partage.uri(k, c.picture(kept)), sent);
		for (String[] takes : new String[][] { null, {}, { "audio/*" } }) {
			k.i.contentMimeTypes = takes;
			sent = null;
			k.picture(kept);
			Assert.assertNull(sent);
			ClipboardManager m = (ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE);
			Assert.assertEquals(Partage.uri(k, c.picture(kept)), m.getPrimaryClip().getItemAt(0).getUri());
			Assert.assertTrue(bar(), bar().contains("Capture copiée"));
		}
		k.share(kept);
		Intent i = Shadows.shadowOf(k).getNextStartedActivity().getParcelableExtra(Intent.EXTRA_INTENT);
		Assert.assertEquals("image/png", i.getType());
		Assert.assertEquals(Partage.uri(k, c.picture(kept)), i.getParcelableExtra(Intent.EXTRA_STREAM));
		c.remove(new ArrayList<>(c.all));
		Assert.assertTrue("a deletion can be undone", c.picture(kept).exists());
		new Clips(k, k).stop();
		Assert.assertFalse(c.picture(kept).exists() || c.thumbnail(kept).exists());
		// What is no picture is not kept.
		Store.write(shot, "nothing");
		c.add(shot, "image/png");
		Assert.assertEquals(0, c.all.size());
		Assert.assertEquals("[]", Arrays.toString(Clips.pictures(k).list()));
	}

	static void key(PageInput p, int code) {
		p.sendKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN, code));
		p.sendKeyEvent(new KeyEvent(KeyEvent.ACTION_UP, code));
	}

	/** The field of a page moves and erases by whole characters. */
	@Test
	public void pageField() {
		int[] changes = { 0 };
		PageInput p = new PageInput(new View(RuntimeEnvironment.getApplication()), () -> changes[0]++);
		key(p, KeyEvent.KEYCODE_DEL);
		key(p, KeyEvent.KEYCODE_FORWARD_DEL);
		key(p, KeyEvent.KEYCODE_DPAD_LEFT);
		key(p, KeyEvent.KEYCODE_DPAD_RIGHT);
		Assert.assertEquals("", p.toString());
		p.set("a😀b");
		key(p, KeyEvent.KEYCODE_DPAD_LEFT);
		key(p, KeyEvent.KEYCODE_DEL);
		Assert.assertEquals("ab", p.toString());
		p.set("a😀b");
		key(p, KeyEvent.KEYCODE_MOVE_HOME);
		key(p, KeyEvent.KEYCODE_DPAD_RIGHT);
		key(p, KeyEvent.KEYCODE_FORWARD_DEL);
		Assert.assertEquals("ab", p.toString());
		key(p, KeyEvent.KEYCODE_MOVE_END);
		p.setComposingText("c", 1);
		p.setComposingText("cd", 1);
		p.finishComposingText();
		Assert.assertEquals("abcd", p.toString());
		int before = changes[0];
		key(p, KeyEvent.KEYCODE_TAB);
		Assert.assertEquals("nothing to do", before, changes[0]);
	}

	private void picks(Chooser c, String menu, String line) throws Exception {
		named(c, menu).performClick();
		settle();
		named(c, line).performClick();
		settle();
	}

	/** The list of layouts, by hand: a filter, an order, a search the keys write, then the choice. */
	@Test
	public void chosenLayout() throws Exception {
		start(1170);
		k.list();
		settle();
		final Chooser c = (Chooser) fr.getChildAt(2);
		int all = c.listed().size();
		picks(c, "Trier : Récentes", "Performance, " + Scores.HELP[0]);
		picks(c, "Filtrer : Toutes", "Françaises, Pensées pour le français");
		Assert.assertTrue(c.listed().size() < all);
		Assert.assertNotNull(says(c, "Françaises (" + c.listed().size() + ") · Tri : performance"));
		Assert.assertTrue(named(c, "Filtrer : Françaises").isSelected());
		list(c).setSelection(40);
		settle();
		Assert.assertEquals(40, list(c).getFirstVisiblePosition());
		picks(c, "Trier : Performance", "Nom, De A à Z");
		Assert.assertEquals("another order starts at its top", 0, list(c).getFirstVisiblePosition());
		for (int i = 1; i < c.listed().size(); i++) Assert.assertTrue(
			c
				.listed()
				.get(i - 1)
				.name.compareToIgnoreCase(c.listed().get(i).name) <= 0
		);
		named(c, "Tout afficher, les récentes d’abord").performClick();
		settle();
		Assert.assertEquals(all, c.listed().size());
		// The keys of the keyboard write in the search, under what it finds.
		Assert.assertNull("no count before a search", says(c, String.valueOf(all)));
		named(c, "Nom, langue").performClick();
		settle();
		write("bépo");
		settle();
		Assert.assertNotNull(says(c, String.valueOf(c.listed().size())));
		eq("");
		Assert.assertTrue(c.listed().size() > 0 && c.listed().size() < all);
		for (Store.Item t : c.listed()) Assert.assertTrue(t.name, Words.fold(t.name + t.source).contains("bepo"));
		Store.Item first = c.listed().get(0);
		Assert.assertTrue("its name first: " + first.name, Words.fold(first.name).contains("bepo"));
		// Held, a layout tells all that is known of it.
		View line = ((ViewGroup) list(c).getChildAt(0)).getChildAt(0);
		line.performLongClick();
		settle();
		Assert.assertNotNull(says(c, "Source : " + first.source));
		named(c, "Fermer le menu").performClick();
		k.enter();
		settle();
		Assert.assertEquals(first.id, Store.prefs(k).getString("layout", ""));
		Assert.assertEquals(first.id, ((keyboard.Layout) g("layout")).id);
		Assert.assertEquals("the list closed", 2, fr.getChildCount());
		// Closed by its cross, the search gives the list back; closed by its arrow, the list gives the keys back.
		k.list();
		settle();
		Chooser again = (Chooser) fr.getChildAt(2);
		named(again, "Nom, langue").performClick();
		write("zzzz");
		settle();
		Assert.assertEquals(0, again.listed().size());
		named(again, "Fermer la recherche").performClick();
		settle();
		Assert.assertEquals(all, again.listed().size());
		named(again, "Retour aux lettres").performClick();
		Assert.assertEquals(2, fr.getChildCount());
	}

	/** A layout touched in the list is the one the keys then write with, and the layouts of both languages can be asked for. */
	@Test
	public void touchedLayout() throws Exception {
		start(1170);
		k.list();
		settle();
		final Chooser c = (Chooser) fr.getChildAt(2);
		int all = c.listed().size();
		android.inputmethodservice.InputMethodService.Insets o = new android.inputmethodservice.InputMethodService.Insets();
		k.onComputeInsets(o);
		Assert.assertTrue("the list is higher than the keys", c.getHeight() > v.high());
		Assert.assertEquals("the application keeps its height", c.getHeight() - v.high(), o.contentTopInsets, 1);
		Assert.assertEquals(
			"no touch goes through the list",
			android.inputmethodservice.InputMethodService.Insets.TOUCHABLE_INSETS_FRAME,
			o.touchableInsets
		);
		Scores scores = Scores.of(k);
		picks(c, "Filtrer : Toutes", "Les deux, Écrivent tous les signes du français et de l’anglais");
		Assert.assertTrue(c.listed().size() > 0 && c.listed().size() < all);
		for (Store.Item t : c.listed()) Assert.assertTrue(t.name, scores.writes(t.id, "fr") && scores.writes(t.id, "en"));
		String was = Store.prefs(k).getString("layout", "");
		int at = c.listed().get(0).id.equals(was) ? 1 : 0;
		Store.Item wanted = c.listed().get(at);
		ViewGroup row = (ViewGroup) list(c).getChildAt(at);
		row.getChildAt(0).performClick();
		settle();
		Assert.assertEquals(wanted.id, Store.prefs(k).getString("layout", ""));
		Assert.assertEquals(wanted.id, ((keyboard.Layout) g("layout")).id);
		Assert.assertEquals("the list closed", 2, fr.getChildCount());
	}

	/** The same list in the settings, whose search is a field like another. */
	@Test
	public void chosenLayoutInTheSettings() throws Exception {
		start(1170);
		Chooser s = new Chooser(
			k,
			new Chooser.Host() {
				public void chosen(String id) {}

				public void close() {}

				public void typing(PageInput s) {}
			},
			v.colors,
			1170,
			false
		);
		edit(s).setText(" BÉPO ");
		Assert.assertTrue(s.listed().size() > 0);
		for (Store.Item t : s.listed()) Assert.assertTrue(t.name, Words.fold(t.name + t.source).contains("bepo"));
		edit(s).setText("zzzz");
		Assert.assertEquals(0, s.listed().size());
	}

	static ListView list(ViewGroup w) {
		for (int i = 0; i < w.getChildCount(); i++) {
			View v = w.getChildAt(i);
			ListView l = v instanceof ListView ? (ListView) v : v instanceof ViewGroup ? list((ViewGroup) v) : null;
			if (l != null) return l;
		}
		return null;
	}

	static EditText edit(ViewGroup w) {
		for (int i = 0; i < w.getChildCount(); i++) {
			if (w.getChildAt(i) instanceof EditText) return (EditText) w.getChildAt(i);
			EditText e = w.getChildAt(i) instanceof ViewGroup ? edit((ViewGroup) w.getChildAt(i)) : null;
			if (e != null) return e;
		}
		return null;
	}

	/** What a long press on a key offers is among its actions, for who hears the keys. */
	@Test
	public void aScreenReaderWritesTheAccents() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		settle();
		v.shift = 0;
		lay();
		AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		int all = n.createAccessibilityNodeInfo(View.NO_ID).getChildCount(),
			offered = 0;
		for (int i = 0; i < all; i++) for (AccessibilityNodeInfo.AccessibilityAction a : n
			.createAccessibilityNodeInfo(i)
			.getActionList()) {
			if (a.getId() < Spoken.MORE || a.getId() >= Spoken.DOES) continue;
			offered++;
			k.f.e.clear();
			Assert.assertTrue(n.performAction(i, a.getId(), null));
			Assert.assertTrue(a.getLabel().toString(), k.f.e.toString().contains(a.getLabel()));
			Assert.assertFalse("past the last one", n.performAction(i, a.getId() + 100, null));
		}
		Assert.assertTrue("" + offered, offered > 20);
	}

	/** A screen reader meets every key once, says the one it is on, and presses the one it chose. */
	@Test
	public void screenReader() throws Exception {
		start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.commit();
		settle();
		k.onStartInputView(k.i, false);
		v.shift = 0;
		lay();
		shot(fr, "x");
		AccessibilityNodeProvider n = v.getAccessibilityNodeProvider();
		int all = n.createAccessibilityNodeInfo(View.NO_ID).getChildCount();
		Assert.assertNull(n.createAccessibilityNodeInfo(all));
		Assert.assertNull(n.createAccessibilityNodeInfo(-7));
		int focus = AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS,
			leave = AccessibilityNodeInfo.ACTION_CLEAR_ACCESSIBILITY_FOCUS;
		for (int i = 0; i < all; i++) {
			Assert.assertTrue(n.performAction(i, focus, null));
			Assert.assertFalse("already there", n.performAction(i, focus, null));
			int focused = 0;
			for (int j = 0; j < all; j += 7) if (n.createAccessibilityNodeInfo(j).isAccessibilityFocused()) focused++;
			Assert.assertEquals(i % 7 == 0 ? 1 : 0, focused);
			AccessibilityNodeInfo x = n.createAccessibilityNodeInfo(i);
			Assert.assertTrue(x.isAccessibilityFocused() && x.isClickable() && x.isEnabled());
			Rect r = new Rect();
			x.getBoundsInParent(r);
			Assert.assertTrue(
				x.getContentDescription() + " " + r,
				r.width() > 0 && r.height() > 0 && r.right <= v.getWidth() && r.bottom <= v.getHeight()
			);
		}
		Assert.assertFalse(n.performAction(0, leave, null));
		Assert.assertTrue(n.performAction(all - 1, leave, null));
		Assert.assertFalse(n.performAction(0, AccessibilityNodeInfo.ACTION_SCROLL_FORWARD, null));
		// The finger explores from one key to the next, and writes the last one only.
		float[] a = at(0, "KeyJ"),
			b = at(0, "KeyK");
		long t = 0;
		v.dispatchHoverEvent(MotionEvent.obtain(t, t, 9, a[0], a[1], 0));
		v.dispatchHoverEvent(MotionEvent.obtain(t, t, 7, b[0], b[1], 0));
		v.dispatchHoverEvent(MotionEvent.obtain(t, t, 10, b[0], b[1], 0));
		eq(((keyboard.Layout) g("layout")).at("KeyK", 0));
	}

	/** A keyboard that still reads when its test ends would read in the next one: the bench waits for it. */
	@Test
	public void noThreadOutlivesItsTest() throws Exception {
		start(1170);
		Thread slow = new Thread("words") {
			@Override
			public void run() {
				try {
					Thread.sleep(300);
				} catch (InterruptedException e) {
					throw new IllegalStateException(e);
				}
			}
		};
		slow.start();
		Assert.assertTrue(readers().contains(slow));
		noRelease();
		Assert.assertTrue(readers().toString(), readers().isEmpty());
	}
}

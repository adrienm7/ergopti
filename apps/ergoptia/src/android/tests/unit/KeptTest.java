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

	/** The list of layouts, by hand: a filter, an order, then the choice; its search opens the settings. */
	@Test
	public void chosenLayout() throws Exception {
		start(1170);
		k.list();
		settle();
		Chooser c = (Chooser) fr.getChildAt(2);
		int all = c.listed().size();
		named(c, "Trier : " + Scores.NAMES[0]).performClick();
		settle();
		named(c, "Afficher : " + Chooser.FILTERS[1]).performClick();
		settle();
		Assert.assertTrue(c.listed().size() < all);
		list(c).setSelection(40);
		settle();
		Assert.assertEquals(40, list(c).getFirstVisiblePosition());
		named(c, "Trier : Nom").performClick();
		settle();
		Assert.assertEquals("another order starts at its top", 0, list(c).getFirstVisiblePosition());
		for (int i = 1; i < c.listed().size(); i++) Assert.assertTrue(
			c
				.listed()
				.get(i - 1)
				.name.compareToIgnoreCase(c.listed().get(i).name) <= 0
		);
		ListView l = list(c);
		String id = c.listed().get(2).id;
		l.performItemClick(l.getAdapter().getView(2, null, l), 2, 2);
		settle();
		Assert.assertEquals(id, Store.prefs(k).getString("layout", ""));
		Assert.assertEquals(id, ((keyboard.Layout) g("layout")).id);
		Assert.assertEquals("the list closed", 2, fr.getChildCount());
		k.list();
		says(fr.getChildAt(2), "Chercher un nom, une langue").performClick();
		Assert.assertTrue(Shadows.shadowOf(k).getNextStartedActivity().getBooleanExtra(Reglages.CHOOSE, false));
		// The search itself, in the settings.
		Chooser s = new Chooser(
			k,
			new Chooser.Host() {
				public void chosen(String id) {}

				public Runnable search() {
					return null;
				}
			},
			0,
			0,
			0,
			0
		);
		Store.prefs(k).edit().remove("pickFilter").commit();
		edit(s).setText(" BÉPO ");
		Assert.assertTrue(s.listed().size() > 0);
		for (Store.Item t : s.listed()) Assert.assertTrue(t.name, Words.fold(t.name + t.source).contains("bepo"));
		edit(s).setText("zzzz");
		Assert.assertEquals(0, s.listed().size());
	}

	static ListView list(ViewGroup w) {
		for (int i = 0; i < w.getChildCount(); i++) if (w.getChildAt(i) instanceof ListView) return (ListView) w.getChildAt(
			i
		);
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

	/** A screen reader meets every key once, says the one it is on, and presses the one it chose. */
	@Test
	public void screenReader() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).putBoolean("words_fr", false).commit();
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
}

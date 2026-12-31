package keyboard;

import android.app.*;
import android.content.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The windows of the settings where something is written, and what the keyboard does with it. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class WindowsTest extends Options {

	void fill(String hint, String text) {
		EditText e = find(dialog().getWindow().getDecorView(), EditText.class, hint);
		Assert.assertNotNull(hint, e);
		e.setText(text);
	}

	void answer(int button) {
		dialog().getButton(button).performClick();
		settle(a);
	}

	/** The list of layouts of the settings closes on the layout touched, which the keyboard then uses. */
	@Test
	public void layoutOfTheSettings() throws Exception {
		open(1170);
		a = page();
		a.list();
		settle(a);
		android.app.AlertDialog d = dialog();
		Chooser c = first(d.getWindow().getDecorView(), Chooser.class);
		EditText search = KeptTest.edit(c);
		search.setText("bépo");
		settle(a);
		Store.Item wanted = c.listed().get(0);
		c.measure(
			View.MeasureSpec.makeMeasureSpec(1170, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(1500, View.MeasureSpec.EXACTLY)
		);
		c.layout(0, 0, 1170, 1500);
		((ViewGroup) KeptTest.list(c).getChildAt(0)).getChildAt(0).performClick();
		settle(a);
		Assert.assertFalse("the list closed", d.isShowing());
		Assert.assertEquals(wanted.id, p.getString("layout", ""));
	}

	/** The first view of a kind in a window, null when it has none. */
	private static <T extends View> T first(View w, Class<T> kind) {
		if (kind.isInstance(w)) return kind.cast(w);
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			T f = first(((ViewGroup) w).getChildAt(i), kind);
			if (f != null) return f;
		}
		return null;
	}

	static final int YES = DialogInterface.BUTTON_POSITIVE,
		NO = DialogInterface.BUTTON_NEGATIVE,
		OTHER = DialogInterface.BUTTON_NEUTRAL;

	void quiet() {
		p.edit().putBoolean("caps", false).putBoolean("words_fr", false).putBoolean("words_en", false).commit();
		settle(a);
		v.shift = 0;
	}

	/** One key writes what the user wants on each layer, a dead key stays one, and its own signs come back. */
	@Test
	public void changedKey() throws Exception {
		open(1170);
		quiet();
		a.edit("KeyJ");
		fill("Seule", "ñ");
		fill("Avec Majuscule", "Ñ!");
		answer(YES);
		tap(0, "KeyJ");
		tap(2, null);
		tap(0, "KeyJ");
		eq("ñÑ!");
		press(Reglages.LAYOUTS, "Remettre les touches d’origine");
		tap(0, "KeyJ");
		eq("ñÑ!s");
		// A dead key left as it is stays dead.
		String dead = null;
		Layout l = (Layout) g("layout");
		for (String c : l.rows.keySet()) if (dead == null && Layout.isDead(l.at(c, 0))) dead = c;
		String was = l.at(dead, 0);
		a.edit(dead);
		fill("Avec AltGr", "§");
		answer(YES);
		l = (Layout) g("layout");
		Assert.assertEquals(was, l.at(dead, 0));
		Assert.assertEquals("§", l.at(dead, 2));
		a.edit(dead);
		answer(OTHER);
		Assert.assertNotEquals("§", ((Layout) g("layout")).at(dead, 2));
		a.edit("KeyJ");
		fill("Seule", "never");
		answer(NO);
		Assert.assertEquals("s", ((Layout) g("layout")).at("KeyJ", 0));
	}

	/** Lifts a finger over the picture of the keyboard, at a place of it. */
	private static void lift(View picture, float x, float y) {
		long t = android.os.SystemClock.uptimeMillis();
		for (int action : new int[] { MotionEvent.ACTION_DOWN, MotionEvent.ACTION_UP }) {
			MotionEvent e = MotionEvent.obtain(t, t, action, x, y, 0);
			Assert.assertTrue("the picture keeps the touch", picture.dispatchTouchEvent(e));
			e.recycle();
		}
	}

	/** A letter of the picture opens the window of its key, by touch and by a screen reader; its bar opens the layouts. */
	@Test
	public void touchedPicture() throws Exception {
		open(1170);
		quiet();
		a = page();
		KeyboardView picture = first(a.getWindow().getDecorView(), KeyboardView.class);
		picture.measure(
			View.MeasureSpec.makeMeasureSpec(1170, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)
		);
		picture.layout(0, 0, picture.getMeasuredWidth(), picture.getMeasuredHeight());
		android.view.accessibility.AccessibilityNodeProvider nodes = picture.getAccessibilityNodeProvider();
		int letter = -1,
			keys = nodes.createAccessibilityNodeInfo(View.NO_ID).getChildCount();
		android.graphics.Rect place = new android.graphics.Rect();
		for (int i = 0; i < keys; i++) {
			android.view.accessibility.AccessibilityNodeInfo n = nodes.createAccessibilityNodeInfo(i);
			if (!"s".contentEquals("" + n.getContentDescription())) continue;
			letter = i;
			n.getBoundsInParent(place);
		}
		Assert.assertTrue("the picture tells its letter", letter >= 0);

		lift(picture, place.exactCenterX(), place.exactCenterY());
		settle(a);
		fill("Seule", "ñ");
		answer(YES);
		Assert.assertEquals("ñ", ((Layout) g("layout")).at("KeyJ", 0));

		Shadows.shadowOf(
			(android.view.accessibility.AccessibilityManager) a.getSystemService(Context.ACCESSIBILITY_SERVICE)
		).setEnabled(true);
		nodes.performAction(letter, android.view.accessibility.AccessibilityNodeInfo.ACTION_CLICK, null);
		settle(a);
		answer(OTHER);
		Assert.assertEquals("s", ((Layout) g("layout")).at("KeyJ", 0));

		lift(picture, picture.getWidth() / 2f, 1);
		settle(a);
		Assert.assertNotNull("the bar opens the layouts", first(dialog().getWindow().getDecorView(), Chooser.class));
	}

	/** A hotstring of the user's own is added, used, changed and removed. */
	@Test
	public void ownHotstring() throws Exception {
		open(1170);
		quiet();
		int page = Reglages.HOTSTRINGS;
		String abbreviation = "Abréviation, par exemple adr",
			text = "Texte complet";
		press(page, "Ajouter une hotstring");
		fill(abbreviation, "zz");
		fill(text, "deux\nlignes = 2");
		answer(YES);
		write("zz ");
		eq("deux\nlignes = 2 ");
		press(page, "zz");
		fill(text, "autre");
		answer(YES);
		k.f.e.clear();
		write("zz ");
		eq("autre ");
		// Nothing incomplete is kept.
		String kept = p.getString("mine", "");
		for (String[] s : new String[][] {
			{ "", "x" },
			{ "x", "" },
			{ "a = b", "x" },
			{ "  ", "x" },
		}) {
			press(page, "Ajouter une hotstring");
			fill(abbreviation, s[0]);
			fill(text, s[1]);
			answer(YES);
			Assert.assertEquals(kept, p.getString("mine", ""));
		}
		press(page, "Ajouter une hotstring");
		fill(abbreviation, "=>★");
		fill(text, "⇒");
		answer(YES);
		k.f.e.clear();
		write("=>★");
		eq("⇒ ");
		press(page, "zz");
		answer(OTHER);
		k.f.e.clear();
		write("zz ");
		eq("zz ");
	}

	@Test
	public void searchedHotstrings() throws Exception {
		open(1170);
		press(Reglages.HOTSTRINGS, Shared.Texts.HOTSTRINGS_FIND);
		View w = dialog().getWindow().getDecorView();
		fill("Chercher", "BÔNJOUR");
		Assert.assertNotNull(contains(w, "bjr★  →  bonjour\n"));
		fill("Chercher", "zzzzzz");
		Assert.assertNotNull(contains(w, "Aucune hotstring"));
		fill("Chercher", "a");
		Assert.assertNotNull(contains(w, " autres"));
	}

	static View contains(View w, String text) {
		if (w instanceof TextView && !(w instanceof EditText) && ("" + ((TextView) w).getText()).contains(text)) return w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			View f = contains(((ViewGroup) w).getChildAt(i), text);
			if (f != null) return f;
		}
		return null;
	}

	/** A color of the user's own reaches the keys. */
	@Test
	public void ownColor() throws Exception {
		open(1170);
		p.edit().putString("theme", "custom").commit();
		press(Reglages.THEME, "Touches spéciales");
		View w = dialog().getWindow().getDecorView();
		for (String[] s : new String[][] {
			{ "Teinte", "120" },
			{ "Intensité", "360" },
			{ "Clarté", "360" },
		})
			find(w, SeekBar.class, s[0]).setProgress(Integer.parseInt(s[1]));
		answer(YES);
		Assert.assertEquals(0xff00ff00, p.getInt("cFn", 0));
		Assert.assertEquals(0xff00ff00, v.colors.special);
	}

	/** A button of the user's own joins the last row, writes its text, moves, widens and leaves. */
	@Test
	public void ownButton() throws Exception {
		open(1170);
		quiet();
		String text = "Texte écrit : @, €, une adresse, une phrase…";
		press(Reglages.ROW, "Ajouter un bouton personnalisé");
		answer(YES);
		Assert.assertFalse("a button without a text", p.contains("rowFold"));
		press(Reglages.ROW, "Ajouter un bouton personnalisé");
		fill(text, "moi@exemple.fr, 😀");
		fill("Étiquette sur la touche (facultatif)", "moi");
		answer(YES);
		tap(Board.TEXT, "moi@exemple.fr, 😀");
		eq("moi@exemple.fr, 😀");
		float[] before = at(Board.TEXT, "moi@exemple.fr, 😀");
		press(Reglages.ROW, "« moi »");
		fill(text, "autre");
		answer(YES);
		Assert.assertEquals(before[0], at(Board.TEXT, "autre")[0], 1);
		find(root(), TextView.class, "Vers la gauche : « moi »").performClick();
		settle(a);
		Assert.assertTrue(at(Board.TEXT, "autre")[0] < before[0]);
		find(root(), TextView.class, "Retirer : « moi »").performClick();
		settle(a);
		for (Board.Key q : ((Board) g("board")).keys) Assert.assertNotEquals("autre", q.code);
	}

	View root() {
		return a.findViewById(android.R.id.content);
	}

	/** An action writes a text of the user's own. */
	@Test
	public void ownAction() throws Exception {
		open(1170);
		quiet();
		press(Reglages.GESTURES, Gestes.MOVE_NAMES[0]);
		ListView l = dialog().getListView();
		int last = Gestes.IDS.length - 1;
		l.performItemClick(null, last, last);
		settle(a);
		fill("Texte à écrire", "Bien à vous");
		answer(YES);
		String action = Gestes.action(p, 2, Gestes.MOVES[0]);
		Assert.assertEquals("text=Bien à vous", action);
		k.act(action);
		eq("Bien à vous");
	}

	/** The learned words and addresses are shown, and forgotten one by one or all at once. */
	@Test
	public void forgotten() throws Exception {
		open(1170);
		quiet();
		write("Zorblax Zorblax Zorblax Quux Quux Quux ");
		write("moi@exemple.fr ");
		k.onFinishInputView(true);
		press(Reglages.SUGGESTIONS, "Mots appris");
		View all = a.getWindow().getDecorView();
		// The two offered, and « zorblax » that began the text, seen once and not offered yet.
		Assert.assertNotNull("the line leads to their page", says(all, "3 mots"));
		String first = new Learned(k).known().get(0);
		named(all, "Oublier « " + first + " »").performClick();
		settle(a);
		List<String> left = new Learned(k).known();
		Assert.assertEquals(1, left.size());
		Assert.assertFalse(left.contains(first));
		press(Reglages.SUGGESTIONS, "moi@exemple.fr");
		Assert.assertEquals("[]", Mails.known(p).toString());
		press(Reglages.SUGGESTIONS, "Tout oublier");
		Assert.assertEquals("[]", new Learned(k).known().toString());
		press(Reglages.SUGGESTIONS, "Mots appris");
		Assert.assertNotNull(says(all, "Aucun mot appris pour l’instant."));
	}

	/** The page of the suggestions shows the phrase that waits: it becomes a hotstring, is refused, or leaves with the words. */
	@Test
	public void aPhraseTypedOften() throws Exception {
		Vault.Box box = Vault.box;
		PhraseBook.Printer printer = PhraseBook.printer;
		Vault.box = SecretsTest.box();
		PhraseBook.printer = PhrasesTest.printer();
		try {
			open(1170);
			quiet();
			PhraseBook book = (PhraseBook) f(k, "phrases");
			phrase(book, "Merci pour votre message.");
			press(Reglages.SUGGESTIONS, "« Merci pour votre message. »");
			fill("Abréviation, par exemple adr", "mvm");
			answer(YES);
			PhrasesTest.filed();
			Assert.assertTrue(Store.mine(k), Store.mine(k).contains("mvm = Merci pour votre message."));
			Assert.assertNull(book.proposed());
			phrase(book, "Bonne journée à toute la famille.");
			press(Reglages.SUGGESTIONS, Shared.Texts.PHRASES_REFUSE);
			PhrasesTest.filed();
			Assert.assertNull(book.proposed());
			phrase(book, "Encore une phrase qui revient.");
			press(Reglages.SUGGESTIONS, "Tout oublier");
			PhrasesTest.filed();
			Assert.assertNull(book.proposed());
			Assert.assertFalse(PhraseBook.waits(k));
		} finally {
			Vault.box = box;
			PhraseBook.printer = printer;
		}
	}

	private static void phrase(PhraseBook book, String text) throws Exception {
		for (int i = 0; i < Shared.Phrases.TIMES; i++) {
			for (String letter : text.split("")) book.struck(letter);
			book.ended(text);
		}
		PhrasesTest.filed();
		Assert.assertEquals(text, book.proposed());
	}

	/** Waits for every dictionary being read. */
	void loaded() throws Exception {
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("words")) t.join();
		settle(a);
	}

	/** A keyboard that counts how often it closes itself. */
	static class Closing extends K {

		int closed;

		@Override
		public void requestHideSelf(int flags) {}

		/** Android may believe it already hidden: what counts is that its own window leaves. */
		@Override
		public void hideWindow() {
			closed++;
		}
	}

	/** The field one second later, when it is another one. */
	private Fake late;

	/** How often the keyboard has closed itself, once the screen has turned and the field that comes is this one. */
	private int turned(Fake before, Fake after) {
		Closing c = (Closing) k;
		c.closed = 0;
		k.f = before;
		Assert.assertTrue("it stays while the page is made anew", k.onShowInputRequested(0, true));
		k.f = after;
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		k.f = late == null ? after : late;
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		late = null;
		return c.closed;
	}

	/** A field that does not tell the text before its cursor; mute, it tells nothing at all, as one whose page is gone. */
	private Fake silent(boolean mute) {
		Fake f = new Fake(new View(k)) {
			@Override
			public CharSequence getTextBeforeCursor(int n, int flags) {
				return null;
			}
		};
		f.mute = mute;
		return f;
	}

	/** A field that can say where its cursor is, and does when its page is on the screen. */
	private Fake placed(boolean seen) {
		return new Fake(new View(k)) {
			@Override
			public boolean requestCursorUpdates(int mode) {
				if (seen) k.onUpdateCursorAnchorInfo(new android.view.inputmethod.CursorAnchorInfo.Builder().build());
				return true;
			}
		};
	}

	/** A field that tells how wide it is: `wide` the first time it is asked, `then` afterwards. */
	private Fake sized(int wide, int then) {
		return bounded(new android.graphics.RectF(0, 0, wide, 100), new android.graphics.RectF(0, 0, then, 100));
	}

	/** A field that tells its bounds, or that it has none: `first` the first time it is asked, `then` afterwards. */
	private Fake bounded(final android.graphics.RectF first, final android.graphics.RectF then) {
		return new Fake(new View(k)) {
			private int times;

			@Override
			public boolean requestCursorUpdates(int mode, int filter) {
				android.graphics.RectF at = times++ == 0 ? first : then;
				k.onUpdateCursorAnchorInfo(
					new android.view.inputmethod.CursorAnchorInfo.Builder()
						.setMatrix(new android.graphics.Matrix())
						.setEditorBoundsInfo(
							new android.view.inputmethod.EditorBoundsInfo.Builder()
								.setEditorBounds(at)
								.setHandwritingBounds(at)
								.build()
						)
						.build()
				);
				return true;
			}
		};
	}

	/** Android 16 went on drawing a window that hideWindow() had closed: it must leave the screen, and come back. */
	@Test
	public void theWindowItselfLeaves() throws Exception {
		k = org.robolectric.Robolectric.buildService(Leaving.class).create().get();
		k.i.inputType = android.text.InputType.TYPE_NULL;
		k.i.fieldId = 0;
		k.f = new Fake(new View(k));
		k.onStartInput(k.i, false);
		// Android gives the window its place among those of the screen.
		org.robolectric.util.ReflectionHelpers.callInstanceMethod(
			k.getWindow(),
			"setToken",
			org.robolectric.util.ReflectionHelpers.ClassParameter.from(android.os.IBinder.class, new android.os.Binder())
		);
		k.showWindow(true);
		View window = k.getWindow().getWindow().getDecorView();
		Assert.assertEquals("open", View.VISIBLE, window.getVisibility());
		k.onShowInputRequested(0, true);
		ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals("over the home screen", View.GONE, window.getVisibility());
		k.showWindow(true);
		Assert.assertEquals("opened again", View.VISIBLE, window.getVisibility());
	}

	/** A keyboard Android does not answer when it asks to be closed. */
	static class Leaving extends K {

		@Override
		public void requestHideSelf(int flags) {}
	}

	/** Android 16 lets a page that has left tell its cursor, and the keyboard stayed over the home screen. */
	@Test
	public void aPageOfTheFormerScreenHasLeft() throws Exception {
		k = org.robolectric.Robolectric.buildService(Closing.class).create().get();
		Fake alive = new Fake(new View(k));
		k.f = alive;
		k.onStartInput(k.i, false);
		android.graphics.Rect screen = k.getWindow().getWindow().getWindowManager().getMaximumWindowMetrics().getBounds();
		int fits = screen.width(),
			former = 2 * screen.width();
		turned(alive, sized(former, former));
		// It had a second time to answer.
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals("it kept the size of the former screen", 1, ((Closing) k).closed);
		Assert.assertEquals("a page on the screen", 0, turned(alive, sized(fits, fits)));
		Assert.assertEquals("kept once the screen has turned: its field is on the screen", said());
		Assert.assertEquals("a page slow to take the new size", 0, turned(alive, sized(former, fits)));
		Assert.assertEquals("a page that knows no bounds", 0, turned(alive, bounded(null, null)));
		android.graphics.RectF low = new android.graphics.RectF(0, 0, 100, 2 * screen.height());
		turned(alive, bounded(low, low));
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals("a page left for a screen on its side", 1, ((Closing) k).closed);
	}

	/** The last line of the keyboard in the log. */
	private static String said() {
		List<ShadowLog.LogItem> all = ShadowLog.getLogsForTag("Clavier");
		return all.get(all.size() - 1).msg;
	}

	/** The screen turns: the page made anew keeps its keyboard, the home screen that no field waits on has none. */
	@Test
	public void theKeysStayForAFieldAlone() throws Exception {
		k = org.robolectric.Robolectric.buildService(Closing.class).create().get();
		Fake alive = new Fake(new View(k)),
			gone = silent(true);
		k.f = alive;
		k.onStartInput(k.i, false);
		Assert.assertEquals("a page that turns by itself", 0, turned(alive, alive));
		// It answers what its text is, but it is no longer on the screen: it does not say where its cursor is.
		Assert.assertEquals("a page left behind", 1, turned(alive, placed(false)));
		Assert.assertEquals("a page on the screen", 0, turned(gone, placed(true)));
		Assert.assertEquals("a page made anew", 0, turned(gone, alive));
		Assert.assertEquals("the application left", 1, turned(gone, gone));
		late = alive;
		Assert.assertEquals("a slow application", 0, turned(gone, gone));
		Assert.assertEquals("no field at all", 1, turned(null, null));
		Fake little = silent(false);
		Assert.assertEquals("a field that tells its text otherwise", 0, turned(little, little));
		k.i.inputType = android.text.InputType.TYPE_NULL;
		k.i.fieldId = View.NO_ID;
		Assert.assertEquals("a terminal", 0, turned(gone, gone));
		Assert.assertEquals("a field that knows no place", 0, turned(gone, little));
		Assert.assertEquals("kept once the screen has turned: its field cannot say where it is", said());
		// Asked for by an application, nothing is judged.
		k.f = null;
		Assert.assertTrue(k.onShowInputRequested(0, false));
		ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals(0, ((Closing) k).closed);
	}

	/**
	 * Android 16 gives the keyboard to the home screen, which has no field, then opens it again for the turn: it stayed
	 * there. The home screen answers as a field without text would, and Android says by the number 0 that it is none.
	 */
	@Test
	public void theHomeScreenIsNoTerminal() throws Exception {
		k = org.robolectric.Robolectric.buildService(Closing.class).create().get();
		k.i.inputType = android.text.InputType.TYPE_NULL;
		k.i.fieldId = 0;
		Fake empty = new Fake(new View(k));
		k.f = empty;
		k.onStartInput(k.i, false);
		Assert.assertEquals("the home screen", 1, turned(empty, empty));
		// A request that crossed the turn comes after it, and is judged with it.
		Closing c = (Closing) k;
		c.closed = 0;
		k.onShowInputRequested(0, true);
		k.onShowInputRequested(0, false);
		ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals("asked for during the turn", 1, c.closed);
		k.i.fieldId = View.NO_ID;
		Assert.assertEquals("a terminal", 0, turned(empty, empty));
		k.i.inputType = android.text.InputType.TYPE_CLASS_TEXT;
		k.i.fieldId = 0;
		Assert.assertEquals("a field numbered 0 by its application", 0, turned(empty, empty));
	}

	/** Languages turned on and off quickly end as the user left them. */
	@Test
	public void languagesInOrder() throws Exception {
		release();
		open(1170);
		quiet();
		loaded();
		for (int i = 0; i < 3; i++) {
			p.edit().putBoolean("words_fr", true).commit();
			settle(a);
			if (i == 0) {
				idle();
				loaded();
				k.f.e.clear();
				write("bonj");
				Assert.assertTrue("Chosen, French comes back: " + bar(), bar().contains(":bonjour;"));
			}
			p.edit().putBoolean("words_fr", false).commit();
			settle(a);
			loaded();
			k.f.e.clear();
			write("bonj");
			Assert.assertFalse(bar(), bar().contains(":bonjour;"));
		}
	}

	/** « Tout remettre d’origine »: the open keyboard goes back too, its languages and its copies included. */
	@Test
	public void reset() throws Exception {
		release();
		open(1170);
		Clips c = (Clips) f(k, "clips");
		p.edit().putInt("clipDays", 0).commit();
		c.add("vieux");
		c.all.get(0).at -= 400L * 86400000;
		c.save();
		Assert.assertEquals(1, c.all.size());
		p.edit()
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.putString("own_ergopti", "{\"KeyJ\":[\"x\",null,null,null]}")
			.commit();
		settle(a);
		Assert.assertEquals("x", ((Layout) g("layout")).at("KeyJ", 0));
		press(Reglages.BACKUP, "Tout remettre d’origine");
		answer(NO);
		Assert.assertTrue(p.contains("own_ergopti"));
		press(Reglages.BACKUP, "Tout remettre d’origine");
		answer(YES);
		Assert.assertEquals("{}", p.getAll().toString());
		Assert.assertEquals("s", ((Layout) g("layout")).at("KeyJ", 0));
		idle();
		loaded();
		k.onStartInputView(k.i, false);
		write("bonj");
		Assert.assertTrue("French words are offered again: " + bar(), bar().contains(":bonjour;"));
		Assert.assertEquals("copies are kept for a month again", 0, c.all.size());
	}

	/** Android answers a request for a permission with yes, no, or no for good. */
	@Test
	public void permissions() throws Exception {
		open(1170);
		press(Reglages.VOICE, "Micro");
		a.onRequestPermissionsResult(3, new String[] { Dictee.PERMISSION }, new int[] { 0 });
		Assert.assertEquals("Micro autorisé", ShadowToast.getTextOfLatestToast());
		a.onRequestPermissionsResult(3, new String[] { Dictee.PERMISSION }, new int[] { -1 });
		Assert.assertTrue(ShadowToast.getTextOfLatestToast().startsWith("Micro refusé"));
		a.onRequestPermissionsResult(3, new String[0], new int[0]);
		ShadowActivity s = Shadows.shadowOf(a);
		while (s.getNextStartedActivity() != null);
		a.onRequestPermissionsResult(2, new String[] { Captures.PERMISSION }, new int[] { 0 });
		Assert.assertNull(s.getNextStartedActivity());
		a.onRequestPermissionsResult(2, new String[] { Captures.PERMISSION }, new int[] { -1 });
		Assert.assertEquals(
			android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
			s.getNextStartedActivity().getAction()
		);
	}

	/** The first page tells what is left to do in Android: turn the keyboard on, choose it, then nothing. */
	@Test
	public void firstSteps() throws Exception {
		open(1170);
		a.show(Reglages.MENU);
		String on = "1. Activer le clavier",
			choose = "2. Choisir le clavier";
		Assert.assertNotNull(contains(root(), on));
		contains(root(), on).performClick();
		Assert.assertEquals(
			android.provider.Settings.ACTION_INPUT_METHOD_SETTINGS,
			Shadows.shadowOf(a).getNextStartedActivity().getAction()
		);
		android.view.inputmethod.InputMethodManager m = (android.view.inputmethod.InputMethodManager) a.getSystemService(
			Context.INPUT_METHOD_SERVICE
		);
		Shadows.shadowOf(m).setEnabledInputMethodInfoList(
			Collections.singletonList(
				new android.view.inputmethod.InputMethodInfo(a.getPackageName(), Clavier.class.getName(), "Clavier", null)
			)
		);
		a.show(Reglages.MENU);
		Assert.assertNull(contains(root(), on));
		contains(root(), choose).performClick();
		android.provider.Settings.Secure.putString(
			a.getContentResolver(),
			android.provider.Settings.Secure.DEFAULT_INPUT_METHOD,
			a.getPackageName() + "/.Clavier"
		);
		a.show(Reglages.MENU);
		Assert.assertNull(contains(root(), choose));
		Assert.assertNotNull(contains(root(), "Changer de clavier"));
		// Every line opens its page.
		for (String title : Reglages.PAGES) {
			a.show(Reglages.MENU);
			View line = contains(root(), title);
			while (!line.hasOnClickListeners()) line = (View) line.getParent();
			line.performClick();
			android.os.Bundle b = new android.os.Bundle();
			a.onSaveInstanceState(b);
			Assert.assertEquals(title, Reglages.PAGES[b.getInt("page")]);
		}
	}

	/** The keyboard opens the page it names, and the page turns with the screen. */
	@Test
	public void asked() throws Exception {
		open(1170);
		a.onNewIntent(new Intent().putExtra(Reglages.PAGE, Reglages.VOICE));
		android.os.Bundle b = new android.os.Bundle();
		a.onSaveInstanceState(b);
		Assert.assertEquals(Reglages.VOICE, b.getInt("page"));
		a.onNewIntent(new Intent().putExtra(Reglages.CHOOSE, true));
		Assert.assertNotNull(dialog());
		dialog().dismiss();
		Reglages turned = Robolectric.buildActivity(Reglages.class).setup(b).get();
		turned.onSaveInstanceState(b);
		Assert.assertEquals(Reglages.VOICE, b.getInt("page"));
	}

	/** A word sent away by a long press is listed, and a tap there offers it again. */
	@Test
	public void sentAway() throws Exception {
		open(1170);
		quiet();
		write("Zorblax Zorblax Zorblax ");
		java.lang.reflect.Method m = Clavier.class.getDeclaredMethod("learned");
		m.setAccessible(true);
		((Learned) m.invoke(k)).ban("Zorblax");
		k.onFinishInputView(true);
		View all = a.getWindow().getDecorView();
		a.show(Reglages.WORDS);
		Assert.assertNotNull(says(all, "Jamais proposés"));
		press(Reglages.WORDS, "zorblax");
		settle(a);
		Assert.assertTrue(new Learned(k).banned().isEmpty());
		a.show(Reglages.WORDS);
		settle(a);
		Assert.assertNull(says(all, "Jamais proposés"));
	}

	/** The key of a site is written in a window that also leads to the site, and stays until it is erased. */
	@Test
	public void siteKey() throws Exception {
		open(1170);
		p.edit().putBoolean(Web.ON, true).commit();
		Web.Source s = Web.Source.GIPHY;
		press(Reglages.GIFS, "Clé " + s.name);
		answer(OTHER);
		Intent site = org.robolectric.Shadows.shadowOf(a).getNextStartedActivity();
		Assert.assertEquals(s.site, site.getDataString());
		Assert.assertFalse(s.ready(p));
		press(Reglages.GIFS, "Clé " + s.name);
		fill("Clé " + s.name, "  abc123 ");
		answer(YES);
		Assert.assertEquals("abc123", p.getString(Web.KEY + s.key, ""));
		Assert.assertTrue(s.ready(p));
		press(Reglages.GIFS, "Clé " + s.name);
		fill("Clé " + s.name, "autre");
		answer(NO);
		Assert.assertEquals("abc123", p.getString(Web.KEY + s.key, ""));
	}
}

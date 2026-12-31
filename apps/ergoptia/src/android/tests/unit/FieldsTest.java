package keyboard;

import android.content.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import java.util.ArrayList;
import java.util.List;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Fields that answer nothing, refuse, hide or send what is typed, and the texts that are hard to cut. */
public class FieldsTest extends Bench {

	/** A field that writes down what it is asked, and may keep its text for itself. */
	static class Asked extends Fake {

		final List<String> did = new ArrayList<>();
		/** Answers nothing about its text, as a remote desktop or a game does. */
		boolean silent;
		/** Takes no text at all. */
		boolean refuses;

		Asked(View v) {
			super(v);
		}

		public CharSequence getTextBeforeCursor(int n, int f) {
			return silent ? null : super.getTextBeforeCursor(n, f);
		}

		public CharSequence getTextAfterCursor(int n, int f) {
			return silent ? null : super.getTextAfterCursor(n, f);
		}

		public SurroundingText getSurroundingText(int b, int a, int f) {
			return silent ? null : super.getSurroundingText(b, a, f);
		}

		public CharSequence getSelectedText(int f) {
			return silent ? null : super.getSelectedText(f);
		}

		public boolean commitText(CharSequence t, int p) {
			return !refuses && super.commitText(t, p);
		}

		public boolean performEditorAction(int a) {
			return did.add("action " + a);
		}

		public boolean performContextMenuAction(int id) {
			return did.add("menu " + id);
		}

		public boolean sendKeyEvent(KeyEvent e) {
			if (e.getAction() == 0) did.add("key " + e.getKeyCode() + (e.getMetaState() == 0 ? "" : "+" + e.getMetaState()));
			return super.sendKeyEvent(e);
		}
	}

	Asked field;

	/** The keyboard in a field of this kind, without capitals or words of its own. */
	void open(int inputType, int imeOptions) {
		if (k == null) start(1170);
		Store.prefs(k)
			.edit()
			.putBoolean("caps", false)
			.putBoolean("words_fr", false)
			.putBoolean("words_en", false)
			.commit();
		ShadowLooper.idleMainLooper();
		k.f = field = new Asked(v);
		k.i = new EditorInfo();
		k.i.inputType = inputType;
		k.i.imeOptions = imeOptions;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		v.shift = 0;
	}

	void open() {
		open(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE, EditorInfo.IME_FLAG_NO_ENTER_ACTION);
	}

	void holds(String text) {
		field.e.clear();
		field.e.append(text);
		Selection.setSelection(field.e, text.length());
		k.onUpdateSelection(0, 0, text.length(), text.length(), -1, -1);
	}

	/** Android takes the field away at any moment: nothing the user presses may then fail, and the next field works. */
	@Test
	public void gone() {
		open();
		k.f = null;
		for (String a : Gestes.IDS) if (!a.equals(Gestes.NONE) && !a.equals(Bottom.TEXT)) k.act(a);
		for (int i = 0; i < 9; i++) k.tool(i);
		write("ab ★");
		k.value("\u00011dk");
		k.value("s");
		k.back();
		k.word();
		k.enter();
		k.move(-2);
		k.emoji("😀");
		k.paste("x");
		k.heard("bonjour", false);
		k.heard("bonjour", true);
		k.speak();
		k.onUpdateSelection(0, 0, 1, 1, -1, -1);
		k.f = field;
		k.close();
		write("bjr★");
		eq("bonjour ");
	}

	/** Such a field still gets every letter, and is asked to do itself what the keyboard cannot. */
	@Test
	public void silent() {
		open();
		field.silent = field.mute = true;
		write("bjr★ etait ");
		// Nothing is known of what stands before, so nothing is replaced and nothing is lost.
		eq("bjr★ etait ");
		k.word();
		eq("bjr★ etait");
		Assert.assertEquals("[key 67]", field.did.toString());
		field.did.clear();
		k.act("selectword");
		k.act("undo");
		k.act("redo");
		k.act("deleteword");
		int control = KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON,
			shift = KeyEvent.META_SHIFT_ON | KeyEvent.META_SHIFT_LEFT_ON;
		Assert.assertEquals(
			"[menu " +
				android.R.id.selectAll +
				", menu " +
				android.R.id.undo +
				", key 54+" +
				control +
				", menu " +
				android.R.id.redo +
				", key 54+" +
				(control | shift) +
				"]",
			field.did.toString()
		);
		eq("bjr★ etait");
	}

	@Test
	public void refusing() {
		open();
		field.refuses = true;
		write("bjr★ ab");
		k.emoji("😀");
		k.back();
		k.word();
		k.tool(0);
		eq("");
	}

	/** Enter sends, searches or goes to the next line as the field asks, and writes the hotstring it ends. */
	@Test
	public void enter() {
		int line = InputType.TYPE_CLASS_TEXT,
			lines = line | InputType.TYPE_TEXT_FLAG_MULTI_LINE;
		for (int action : new int[] {
			EditorInfo.IME_ACTION_GO,
			EditorInfo.IME_ACTION_SEARCH,
			EditorInfo.IME_ACTION_SEND,
			EditorInfo.IME_ACTION_NEXT,
			EditorInfo.IME_ACTION_DONE,
			EditorInfo.IME_ACTION_PREVIOUS,
		})
			for (int type : new int[] { line, lines }) {
				open(type, action);
				write("etait");
				k.enter();
				Assert.assertEquals("[action " + action + "]", field.did.toString());
				eq("était");
				// What was sent does not come back.
				field.did.clear();
				k.tool(0);
				eq("était");
			}
		for (int action : new int[] { EditorInfo.IME_ACTION_NONE, EditorInfo.IME_ACTION_UNSPECIFIED }) {
			open(line, action);
			k.enter();
			Assert.assertEquals("[key 66]", field.did.toString());
			open(lines, action);
			write("etait");
			k.enter();
			eq("était\n");
		}
		open(lines, EditorInfo.IME_ACTION_SEND | EditorInfo.IME_FLAG_NO_ENTER_ACTION);
		write("a");
		k.enter();
		write("b");
		eq("a\nb");
		Assert.assertEquals("[]", field.did.toString());
		k.tool(0);
		eq("a\n");
	}

	/** No password is completed, corrected, remembered, read aloud or given a capital. */
	@Test
	public void passwords() throws Exception {
		int text = InputType.TYPE_CLASS_TEXT;
		for (int type : new int[] {
			text | InputType.TYPE_TEXT_VARIATION_PASSWORD,
			text | InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
			text | InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD,
			InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD,
		}) {
			open(type, EditorInfo.IME_ACTION_DONE);
			Assert.assertTrue(k.secret());
			write("bjr★etait  moi@exemple.fr ");
			eq("bjr★etait  moi@exemple.fr ");
			Assert.assertEquals("", bar());
			k.tool(0);
			eq("bjr★etait  moi@exemple.fr ");
			k.speak();
			Assert.assertTrue(bar(), bar().contains("mots de passe"));
			k.onFinishInputView(true);
			Assert.assertEquals("[]", Mails.known(Store.prefs(k)).toString());
			Assert.assertEquals("[]", new Learned(k).known().toString());
		}
	}

	/** ★ repeats the last letter, even one that takes two characters. */
	@Test
	public void repeated() {
		open();
		holds("𝒜");
		k.value("★");
		eq("𝒜𝒜");
		holds("!");
		k.value("★");
		eq("!★");
	}

	/** Going back never leaves half an emoji. */
	@Test
	public void undoneEmojis() {
		History h = new History();
		open();
		String[] steps = { "a😀b", "a😁b", "a😁😀b", "😀b", "", "🏳️‍🌈", "🏳️" };
		holds(steps[0]);
		for (int i = 1; i < steps.length; i++) {
			h.before(field, History.OTHER, i * 10000L);
			holds(steps[i]);
		}
		for (int i = steps.length - 2; i >= 0; i--) {
			Assert.assertTrue(h.undo(field));
			eq(steps[i]);
		}
		Assert.assertFalse(h.undo(field));
		for (int i = 1; i < steps.length; i++) {
			Assert.assertTrue(h.redo(field));
			eq(steps[i]);
		}
	}

	/** What is typed over a selection replaces it, and leaves what stands before alone. */
	@Test
	public void overSelection() {
		open();
		for (String typed : new String[] { " ", ".", "x" }) {
			holds("un bjr etait mot fin");
			int from = "un bjr etait".length(),
				to = from + " mot".length();
			Selection.setSelection(field.e, from, to);
			k.onUpdateSelection(0, 0, from, to, -1, -1);
			k.value(typed);
			eq("un bjr etait" + typed + " fin");
		}
		// The next word is an ordinary one, even before Android tells where the cursor is.
		holds("un ");
		k.onUpdateSelection(0, 0, 0, 3, -1, -1);
		write(" bjr★");
		eq("un  bonjour ");
		// Selected before the keyboard came.
		holds("etait mot");
		Selection.setSelection(field.e, 5, 9);
		k.i.initialSelStart = 5;
		k.i.initialSelEnd = 9;
		k.onStartInput(k.i, false);
		k.enter();
		eq("etait\n");
	}

	/** The word before the cursor goes whole, whatever it is written with. */
	@Test
	public void erasedWord() {
		open();
		for (String[] s : new String[][] {
			{ "un deux", "un " },
			{ "un deux   ", "un " },
			{ "un deux...", "un deux" },
			{ "un 😀😀", "un " },
			{ "un 👨‍👩‍👧", "un " },
			{ "un ❤️", "un " },
			{ "un 𝒜𝒷", "un " },
			{ "l’été", "l’" },
			// Accents and vowels written after their letter belong to its word.
			{ "un e\u0301te\u0301", "un " },
			{ "שלום עָלֵינוּ", "שלום " },
			{ "السلام عَلَيْكُم", "السلام " },
			{ "नमस्ते दुनिया", "नमस्ते " },
		}) {
			holds(s[0]);
			k.word();
			Assert.assertEquals(s[0], s[1], field.e.toString());
		}
		holds("un\n");
		k.word();
		eq("un");
		holds("un deux");
		Selection.setSelection(field.e, 0, 2);
		field.did.clear();
		k.word();
		Assert.assertEquals("a selection goes alone", "[key 67]", field.did.toString());
	}

	/** The word after the cursor, in the same writings. */
	@Test
	public void erasedAfter() {
		open();
		for (String[] s : new String[][] {
			{ "un deux", " deux" },
			{ "  un deux", " deux" },
			{ "😀 a", " a" },
			{ "👨‍👩‍👧 a", " a" },
			{ "... a", ".. a" },
			{ "👍🏿👍 a", "👍 a" },
			{ "❤️! a", "! a" },
			{ "🇫🇷🇪🇸 a", "🇪🇸 a" },
			{ "👩‍🚀😀 a", "😀 a" },
			{ "𝒜𝒷 a", " a" },
			{ "\nfin", "fin" },
			{ "e\u0301te\u0301 a", " a" },
			{ "עָלֵינוּ a", " a" },
			{ "", "" },
		}) {
			holds(s[0]);
			Selection.setSelection(field.e, 0);
			k.act("deleteword");
			Assert.assertEquals(s[0], s[1], field.e.toString());
		}
	}

	/** An emoji is a step of its own: Undo takes it alone, and gives back what it replaced. */
	@Test
	public void undoneEmoji() {
		open();
		k.emoji("😀");
		k.tool(0);
		eq("");
		k.act("redo");
		eq("😀");
		write("un");
		k.emoji("😁");
		write("x");
		k.tool(0);
		eq("😀un😁");
		k.tool(0);
		eq("😀un");
	}

	/** Backspace gives back what a hotstring replaced, however long what it wrote. */
	@Test
	public void undoneHotstring() {
		StringBuilder much = new StringBuilder();
		while (much.length() < 300) much.append("un texte assez long ");
		for (String out : new String[] { "court", much.toString().trim(), "deux\nlignes", much + "\n" + much + "fin" }) {
			open();
			Store.prefs(k)
				.edit()
				.putString("mine", "zq★ = " + out.replace("\n", "\\n"))
				.commit();
			ShadowLooper.idleMainLooper();
			write("a zq★");
			eq("a " + out + " ");
			k.back();
			eq("a " + out);
			k.back();
			eq("a zq");
			// Once only: the next one erases a letter.
			k.back();
			eq("a z");
			write("q★");
			ShadowSystemClock.advanceBy(java.time.Duration.ofSeconds(7));
			k.back();
			ShadowSystemClock.advanceBy(java.time.Duration.ofSeconds(7));
			k.back();
			eq("a " + out.substring(0, out.length() - 1));
		}
	}

	KeyEvent pressed(int code, int scan, int meta) {
		return new KeyEvent(0, 0, 0, code, 0, meta, 1, scan);
	}

	/** A physical keyboard writes with the layout, and leaves shortcuts and unknown keys to the application. */
	@Test
	public void physical() {
		open();
		int shift = KeyEvent.META_SHIFT_ON,
			altgr = KeyEvent.META_ALT_RIGHT_ON | KeyEvent.META_ALT_ON,
			caps = KeyEvent.META_CAPS_LOCK_ON;
		int j = KeyEvent.KEYCODE_J;
		Assert.assertTrue(k.onKeyDown(j, pressed(j, 36, 0)));
		Assert.assertTrue(k.onKeyDown(j, pressed(j, 36, shift)));
		Assert.assertTrue(k.onKeyDown(j, pressed(j, 36, altgr)));
		Assert.assertTrue(k.onKeyDown(j, pressed(j, 36, caps)));
		Assert.assertTrue(k.onKeyDown(j, pressed(j, 36, caps | shift)));
		Assert.assertTrue(k.onKeyDown(62, pressed(62, 57, 0)));
		eq("sS(SS ");
		for (int meta : new int[] {
			KeyEvent.META_CTRL_ON | KeyEvent.META_CTRL_LEFT_ON,
			KeyEvent.META_ALT_ON | KeyEvent.META_ALT_LEFT_ON,
			KeyEvent.META_META_ON | KeyEvent.META_META_LEFT_ON,
		})
			Assert.assertFalse(k.onKeyDown(j, pressed(j, 36, meta)));
		Assert.assertFalse(k.onKeyDown(131, pressed(131, 59, 0)));
		Assert.assertFalse(k.onKeyDown(131, pressed(131, 500, 0)));
		Assert.assertFalse("a key of the screen", k.onKeyDown(j, pressed(j, 0, 0)));
		eq("sS(SS ");
		// Backspace there also gives back what a hotstring replaced.
		holds("bjr");
		k.value("★");
		eq("bonjour ");
		Assert.assertTrue(k.onKeyDown(67, pressed(67, 14, 0)));
		eq("bonjour");
		Assert.assertTrue(k.onKeyDown(67, pressed(67, 14, 0)));
		eq("bjr");
		Assert.assertFalse(k.onKeyDown(67, pressed(67, 14, 0)));
		Store.prefs(k).edit().putBoolean("physical", false).commit();
		Assert.assertFalse(k.onKeyDown(j, pressed(j, 36, 0)));
		Store.prefs(k).edit().putBoolean("physical", true).commit();
		k.i.inputType = 0;
		Assert.assertFalse("no text is asked for", k.onKeyDown(j, pressed(j, 36, 0)));
	}

	/**
	 * Backspace held in a long text, then released: the cases both phones answer (erase_vectors.json). It took thirty
	 * letters and two seconds before the first word, and a field that shows nothing then lost its pace.
	 */
	@Test
	public void heldBackspace() throws Exception {
		org.json.JSONObject all = new org.json.JSONObject(
			new String(
				java.nio.file.Files.readAllBytes(
					java.nio.file.Paths.get(System.getProperty("ergopti.touch"), "erase_vectors.json")
				),
				"UTF-8"
			)
		);
		StringBuilder text = new StringBuilder();
		while (text.length() < 1000) text.append(all.getString("word"));
		org.json.JSONArray cases = all.getJSONArray("cases");
		Assert.assertTrue(cases.length() > 10);
		for (int i = 0; i < cases.length(); i++) {
			org.json.JSONObject one = cases.getJSONObject(i),
				settings = one.getJSONObject("settings");
			open();
			SharedPreferences.Editor e = Store.prefs(k)
				.edit()
				.remove(Eraser.SPEED)
				.remove(Eraser.WORDS)
				.remove(Eraser.WORDS_AFTER);
			for (java.util.Iterator<String> names = settings.keys(); names.hasNext(); ) {
				String name = names.next();
				if (settings.get(name) instanceof Boolean) e.putBoolean(name, settings.getBoolean(name));
				else e.putInt(name, settings.getInt(name));
			}
			e.commit();
			ShadowLooper.idleMainLooper();
			field.silent = field.mute = !one.getBoolean("shown");
			holds(text.toString());
			float[] p = at(Board.BACK, null);
			ev(0, p[0], p[1]);
			ShadowLooper.idleMainLooper(one.getInt("held"), java.util.concurrent.TimeUnit.MILLISECONDS);
			ev(1, p[0], p[1]);
			Assert.assertEquals(one.getString("name"), one.getInt("gone"), text.length() - field.e.length());
		}
	}
}

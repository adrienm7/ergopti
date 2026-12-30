package keyboard;

import android.os.SystemClock;
import android.text.InputType;
import android.text.Selection;
import android.view.KeyEvent;
import android.view.inputmethod.EditorInfo;
import org.junit.*;
import org.robolectric.annotation.Config;

/** What the keys write where little is written: after a space of ours, over a selection, in an address, in a silent field. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class TypingLimitsTest extends Bench {

	private void open() throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ready();
		v.shift = 0;
	}

	/** A key may write several lines: each of them stays. */
	@Test
	public void aKeyOfSeveralLines() throws Exception {
		open();
		k.value("un\ndeux");
		eq("un\ndeux");
		k.value(" ");
		k.value("\n");
		eq("un\ndeux \n");
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);
		k.value("a@b.fr\nc");
		eq("a@b.fr\nc");
	}

	/** The application in use, then a field of this kind in it. */
	private void in(String app, int type) throws Exception {
		k.i.packageName = app;
		field(type);
	}

	private static final int WORDS = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE;

	private void prefs(String key, boolean on) {
		Store.prefs(k).edit().putBoolean(key, on).commit();
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		lay();
	}

	/** Hotstrings turned off in one application stay off there alone. */
	@Test
	public void hotstringsOffInOneApplication() throws Exception {
		open();
		Store.prefs(k).edit().putString(PerApp.key("org.code", PerApp.HOT), "off").commit();
		in("org.mail", WORDS);
		Assert.assertEquals("bonjour ", after("bjr★"));
		in("org.code", WORDS);
		Assert.assertEquals("bjrr", after("bjr★"));
		in("org.mail", WORDS);
		Assert.assertEquals("bonjour ", after("bjr★"));
	}

	/** After the space of a hotstring: Space keeps it, a sign takes it, Enter leaves none, Backspace takes it first. */
	@Test
	public void whatFollowsOurSpace() throws Exception {
		open();
		field(WORDS);
		Assert.assertEquals("bonjour x", after("bjr★ x"));
		Assert.assertEquals("bonjour.", after("bjr★."));
		Assert.assertEquals("bonjour :)", after("bjr★:)"));
		k.f.e.clear();
		write("bjr★");
		k.enter();
		eq("bonjour\n");
		k.f.e.clear();
		write("bjr★");
		k.back();
		eq("bonjour");
		k.back();
		eq("bjr");
		// The cursor went elsewhere: the space there is the user's own.
		k.f.e.clear();
		write("bjr★");
		select(3, 3);
		select(8, 8);
		write(".");
		eq("bonjour .");
	}

	/** A name typed after a sign that had ended a word comes back whole. */
	@Test
	public void aNameGoesOnAfterItsSign() throws Exception {
		open();
		field(WORDS);
		Assert.assertEquals("la maison ", after("la maisno "));
		Assert.assertEquals("maisno.fr", after("maisno.fr"));
		// The user moved, or chose a text: what is typed there is typed there.
		k.f.e.clear();
		write("la maisno.");
		eq("la maison.");
		select(0, 2);
		write("u");
		eq("u maison.");
	}

	/** In a field of one address, Space writes nothing, @ takes back the capital, and the address is remembered at its end. */
	@Test
	public void anAddress() throws Exception {
		open();
		in("org.mail", InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);
		Assert.assertEquals("marie@example.org", after("Marie@example.org "));
		in("org.mail", WORDS);
		Assert.assertEquals("écris à marie@example.org ", after("écris à Marie@example.org "));
		Assert.assertEquals("[marie@example.org]", Mails.known(Store.prefs(k)).toString());
		Assert.assertEquals("a @ b", after("a @ b"));
		k.f.e.clear();
		write("mar");
		Assert.assertTrue(bar(), bar().contains("marie@example.org"));
		tip("marie@example.org").run();
		eq("marie@example.org");
		// None is learned, nor offered, once turned off.
		prefs(Mails.ON, false);
		Mails.keep(Store.prefs(k), new java.util.ArrayList<String>());
		after("paul@example.org ");
		Assert.assertEquals("[]", Mails.known(Store.prefs(k)).toString());
	}

	/** What is selected is replaced; the word key and the cut of a selection remove it whole. */
	@Test
	public void overASelection() throws Exception {
		open();
		field(WORDS);
		k.f.e.append("un deux trois");
		select(3, 7);
		k.word();
		// The key is sent as it is: an application removes what is selected, and this field the letter before its end.
		eq("un deu trois");
	}

	/** Copied and let go: the next key does not erase what was selected. */
	@Test
	public void copiedAndLetGo() throws Exception {
		open();
		field(WORDS);
		prefs(Extras.COPY, true);
		k.f.e.append("un deux trois");
		select(3, 7);
		k.tool(2);
		Assert.assertEquals(7, Selection.getSelectionStart(k.f.e));
		Assert.assertEquals(7, Selection.getSelectionEnd(k.f.e));
		select(3, 7);
		k.f.mute = true;
		k.tool(2);
		Assert.assertEquals("a silent field keeps its own", 3, Selection.getSelectionStart(k.f.e));
		k.f.mute = false;
		select(7, 7);
		k.tool(2);
		Assert.assertEquals(7, Selection.getSelectionStart(k.f.e));
	}

	/** Pasted plain or as it was, by the choice of the user. */
	@Test
	public void pastedPlainOrNot() throws Exception {
		open();
		final java.util.List<Integer> asked = new java.util.ArrayList<>();
		k.f = new Fake(v) {
			@Override
			public boolean performContextMenuAction(int id) {
				asked.add(id);
				return true;
			}
		};
		k.tool(3);
		prefs(Clavier.PLAIN_PASTE, true);
		k.tool(3);
		k.tool(1);
		k.tool(KeyboardView.PASSWORDS_TOOL);
		Assert.assertEquals(
			java.util.Arrays.asList(android.R.id.paste, android.R.id.pasteAsPlainText, android.R.id.selectAll),
			asked
		);
		Assert.assertTrue(bar(), bar().contains("Aucun gestionnaire de mots de passe"));
		org.robolectric.shadow.api.Shadow.<org.robolectric.shadows.ShadowAutofillManager>extract(
			k.getSystemService(android.view.autofill.AutofillManager.class)
		).setEnabled(true);
		k.tool(KeyboardView.PASSWORDS_TOOL);
		Assert.assertEquals(android.R.id.autofill, (int) asked.get(3));
	}

	/** Without anything known of the field, Enter is the key itself. */
	@Test
	public void enterWithoutAField() throws Exception {
		open();
		final java.util.List<Integer> keys = new java.util.ArrayList<>();
		k.f = new Fake(v) {
			@Override
			public boolean sendKeyEvent(KeyEvent e) {
				if (e.getAction() == KeyEvent.ACTION_DOWN) keys.add(e.getKeyCode());
				return true;
			}
		};
		k.i = null;
		k.enter();
		Assert.assertEquals("[" + KeyEvent.KEYCODE_ENTER + "]", keys.toString());
		Assert.assertFalse(k.takes("image/png"));
		k.i = new EditorInfo();
		k.i.inputType = InputType.TYPE_CLASS_TEXT;
		k.i.imeOptions = EditorInfo.IME_ACTION_SEARCH;
		final int[] done = { 0 };
		k.f = new Fake(v) {
			@Override
			public boolean performEditorAction(int act) {
				done[0] = act;
				return true;
			}
		};
		k.enter();
		Assert.assertEquals(EditorInfo.IME_ACTION_SEARCH, done[0]);
	}

	/** Left as it is typed, nothing is changed until the keyboard closes. */
	@Test
	public void leftAsTyped() throws Exception {
		open();
		field(WORDS);
		k.act(KeyboardView.QUIET);
		Assert.assertEquals("la maisno ", after("la maisno "));
		Assert.assertEquals("un  deux", after("un  deux"));
		k.onWindowHidden();
		Assert.assertEquals("la maison ", after("la maisno "));
	}

	/** What is refused once stays refused in this field: a word, two words joined, a sign for a letter. */
	@Test
	public void whatIsRefusedStays() throws Exception {
		open();
		field(WORDS);
		Assert.assertEquals("la maison ", after("la maisno "));
		k.back();
		eq("la maisno ");
		Assert.assertEquals("la maisno ", after("la maisno "));
		Assert.assertEquals("oui, maintenant ", after("oui, maint enant "));
		k.back();
		eq("oui, maint enant ");
		Assert.assertEquals("oui, maint enant ", after("oui, maint enant "));
	}

	/** Two spaces are a period, but after a number in groups, after a sign, and in a search. */
	@Test
	public void twoSpacesAreAPeriod() throws Exception {
		open();
		field(WORDS);
		Assert.assertEquals("oui. non", after("oui  non"));
		Assert.assertEquals("06 12 34  ", after("06 12 34  "));
		Assert.assertEquals("oui !  ", after("oui !  ").replace('\u202f', ' ').replace('\u00a0', ' '));
		Assert.assertEquals("   ", after("   "));
		k.f.e.clear();
		write("oui  ");
		k.back();
		eq("oui  ");
		prefs("point", false);
		Assert.assertEquals("oui  non", after("oui  non"));
	}

	/** The star repeats the letter before it, whole; it repeats nothing else. */
	@Test
	public void theStarRepeatsALetter() throws Exception {
		open();
		field(WORDS);
		Assert.assertEquals("allô, zyqq", after("allô, zyq★"));
		Assert.assertEquals("\ud835\udc00\ud835\udc00", after2("\ud835\udc00", "★"));
		Assert.assertEquals("!★", after2("!", "★"));
		Assert.assertEquals("★", after("★"));
	}

	private String after2(String there, String typed) {
		k.f.e.clear();
		k.f.e.append(there);
		select(there.length(), there.length());
		write(typed);
		return k.f.e.toString();
	}

	/** Ctrl waits for its key; without a field, it goes on waiting for nothing. */
	@Test
	public void aCombinationWithoutAField() throws Exception {
		open();
		v.mods.tap(Board.CTRL);
		Fake field = k.f;
		k.f = null;
		k.value("c");
		k.f = field;
		eq("");
	}

	/** The keyboard hidden while it waited changes nothing when its time comes. */
	@Test
	public void hiddenMeanwhile() throws Exception {
		open();
		field(WORDS);
		write("bonj");
		String was = bar();
		k.onConfigurationChanged(k.getResources().getConfiguration());
		k.shown = false;
		k.f.e.clear();
		org.robolectric.shadows.ShadowLooper.idleMainLooper(2, java.util.concurrent.TimeUnit.SECONDS);
		k.onUpdateSelection(4, 4, 0, 0, -1, -1);
		Assert.assertEquals(was, bar());
		k.shown = true;
		k.onUpdateSelection(4, 4, 0, 0, -1, -1);
		Assert.assertNotEquals(was, bar());
	}

	/** Every setting may change before the keyboard has a view: Android makes the service first. */
	@Test
	public void settingsChangeBeforeTheKeysAreThere() throws Exception {
		K early = org.robolectric.Robolectric.buildService(K.class).create().get();
		for (String key : new String[] {
			null,
			Drawn.ON,
			"layout",
			"clipDays",
			ClipLimits.TYPED,
			Names.APPS,
			Clavier.LEARNED,
		})
			early.onSharedPreferenceChanged(Store.prefs(early), key);
		early.onSharedPreferenceChanged(Store.prefs(early), EmojiStyle.STYLE);
		early.captured();
		early.onWindowHidden();
		early.onWindowShown();
		early.onUpdateSelection(0, 0, 1, 1, -1, -1);
		Assert.assertNull(early.onCreateInlineSuggestionsRequest(new android.os.Bundle()));
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		early.onDestroy();
		start(1170);
		ready();
		Assert.assertEquals("bonjour ", after("bjr★").toLowerCase());
	}
}

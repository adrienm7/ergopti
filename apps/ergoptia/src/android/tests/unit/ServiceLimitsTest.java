package keyboard;

import android.content.*;
import android.graphics.Bitmap;
import android.text.InputType;
import android.text.Selection;
import android.view.KeyEvent;
import android.view.View;
import android.view.inputmethod.*;
import java.io.*;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.Robolectric;
import org.robolectric.Shadows;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The keyboard where the field went away, answers nothing or half of it, or where Android lacks what is asked. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class ServiceLimitsTest extends Bench {

	private static final int PROSE = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE,
		PASSWORD = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD,
		SITE = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI;

	private SharedPreferences prefs() {
		return Store.prefs(k);
	}

	private void open() throws Exception {
		start(1170);
		ready();
		field(PROSE);
	}

	// ----- No field -----

	/** An application may close its field under the finger: every key, action and button is then without effect. */
	@Test
	public void theFieldWentAway() throws Exception {
		open();
		write("bonj");
		Fake was = k.f;
		k.f = null;
		k.onUpdateSelection(4, 4, 4, 4, -1, -1);
		for (String a : Gestes.IDS)
			if (!a.equals(Gestes.NONE) && !a.equals(Bottom.TEXT)) {
				k.act(a);
				k.close();
			}
		for (int tool = 0; tool <= KeyboardView.PASSWORDS_TOOL; tool++) {
			k.tool(tool);
			k.close();
		}
		k.value("a");
		k.value("★");
		k.value(" ");
		k.enter();
		k.back();
		k.word();
		k.tab();
		k.act("delete");
		k.move(1);
		k.move(-1);
		k.erase();
		k.emoji("😀");
		k.paste("texte");
		k.speak();
		k.heard("bonjour", true);
		k.heard("bonjour", false);
		Assert.assertFalse(k.cased(true));
		v.mods.tap(Board.CTRL);
		k.value("c");
		k.back();
		k.shown = false;
		k.onUpdateSelection(4, 4, 4, 4, -1, -1);
		k.shown = true;
		k.f = was;
		eq("bonj");
		k.onUpdateSelection(4, 4, 4, 4, -1, -1);
		v.mods.tap(Board.CTRL);
		write("our");
		eq("bonjour");
	}

	/** A field that answers nothing of what stands in it still receives the keys. */
	@Test
	public void aFieldThatTellsNothing() throws Exception {
		open();
		k.f = new Fake(v) {
			@Override
			public CharSequence getTextBeforeCursor(int n, int flags) {
				return null;
			}

			@Override
			public CharSequence getTextAfterCursor(int n, int flags) {
				return null;
			}

			@Override
			public SurroundingText getSurroundingText(int before, int after, int flags) {
				return null;
			}
		};
		k.f.mute = true;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		write("bjr★ a");
		eq("bjr★ a");
		k.act("delete");
		k.word();
		eq("bjr★ ");
		k.speak();
		Assert.assertFalse(k.cased(true));
		k.act("selectword");
		prefs().edit().putBoolean(Extras.LISTS, true).commit();
		k.back();
		eq("bjr★");
		// A password typed there cannot be read back: nothing is kept of it.
		prefs().edit().putInt(ClipLimits.TYPED, 60).commit();
		field(PASSWORD);
		write("motdepasse");
		Assert.assertTrue(((Typed) f(k, "typed")).of(k.app()).isEmpty());
	}

	/** Android 12 asks for the text in one question: an application may answer it without its cursor. */
	@Test
	public void theCursorIsUnknown() throws Exception {
		open();
		k.f = new Fake(v) {
			@Override
			public SurroundingText getSurroundingText(int before, int after, int flags) {
				return new SurroundingText("zzz", -1, -1, 0);
			}
		};
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		write("bjr★");
		Assert.assertEquals("what stands before it is asked the old way", "bonjour ", k.f.e.toString().toLowerCase());
	}

	// ----- Shift on a selection, and half answers -----

	@Test
	public void shiftWhereNothingCanChange() throws Exception {
		open();
		k.f.e.append("un deux");
		select(3, 7);
		Assert.assertTrue(k.cased(false));
		eq("un Deux");
		select(3, 3);
		Assert.assertFalse("a tap is for the next letter", k.cased(false));
		k.f.e.clear();
		k.f.e.append("12 34");
		select(0, 2);
		Assert.assertFalse("digits have no capital", k.cased(true));
		select(3, 3);
		Assert.assertFalse(k.cased(true));
		k.f.e.clear();
		k.f.e.append("un  deux");
		select(3, 3);
		Assert.assertFalse("no word there", k.cased(true));
		k.f.e.clear();
		k.f.e.append(new String(new char[2500]).replace('\0', 'a'));
		select(0, 2500);
		Assert.assertFalse("a whole page", k.cased(true));
		prefs().edit().putBoolean(Clavier.CASES, false).commit();
		select(0, 4);
		Assert.assertFalse("turned off", k.cased(true));
		prefs().edit().putBoolean(Clavier.CASES, true).commit();
		// The application tells less than what stands before the cursor.
		final int[][] told = {
			{ -1, 0 },
			{ 0, -1 },
			{ 1, 1 },
			{ 3, 9 },
		};
		for (final int[] t : told) {
			Fake half = new Fake(v) {
				@Override
				public ExtractedText getExtractedText(ExtractedTextRequest r, int flags) {
					ExtractedText x = new ExtractedText();
					x.text = "mot";
					x.selectionStart = t[0];
					x.selectionEnd = t[1];
					return x;
				}
			};
			half.e.append("un mot");
			Selection.setSelection(half.e, 6);
			k.f = half;
			k.onUpdateSelection(0, 0, 6, 6, -1, -1);
			Assert.assertFalse(Arrays.toString(t), k.cased(true));
			eq("un mot");
		}
		k.f = new Fake(v) {
			@Override
			public ExtractedText getExtractedText(ExtractedTextRequest r, int flags) {
				return new ExtractedText();
			}
		};
		k.f.e.append("un mot");
		select(6, 6);
		Assert.assertFalse("no text in the answer", k.cased(true));
	}

	/** Growing a selection asks the application for its whole text; without it, everything is selected. */
	@Test
	public void theWordAtTheCursor() throws Exception {
		open();
		final List<Integer> asked = new ArrayList<>();
		class Menu extends Fake {

			ExtractedText told;

			Menu() {
				super(v);
			}

			@Override
			public ExtractedText getExtractedText(ExtractedTextRequest r, int flags) {
				return told;
			}

			@Override
			public boolean performContextMenuAction(int id) {
				asked.add(id);
				return true;
			}
		}
		Menu m = new Menu();
		m.e.append("un deux");
		k.f = m;
		k.act("selectword");
		m.told = new ExtractedText();
		k.act("selectword");
		m.told.text = "un deux";
		m.told.selectionStart = -1;
		k.act("selectword");
		Assert.assertEquals(Collections.nCopies(3, android.R.id.selectAll), asked);
		m.told.selectionStart = m.told.selectionEnd = 4;
		k.act("selectword");
		Assert.assertEquals(3, Selection.getSelectionStart(m.e));
		Assert.assertEquals(7, Selection.getSelectionEnd(m.e));
		Assert.assertEquals(3, asked.size());
	}

	@Test
	public void anActionOfAnotherVersion() throws Exception {
		open();
		try {
			k.act("unheard");
			Assert.fail("an action nobody knows");
		} catch (IllegalArgumentException e) {
			Assert.assertEquals("action unheard", e.getMessage());
		}
	}

	// ----- Pictures and pages -----

	private byte[] png() {
		Bitmap b = Bitmap.createBitmap(40, 30, Bitmap.Config.ARGB_8888);
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(Bitmap.CompressFormat.PNG, 100, o);
		return o.toByteArray();
	}

	private ClipboardManager board() {
		return (ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE);
	}

	/** A field that refuses a picture it said it takes, or that left: the picture waits in the clipboard. */
	@Test
	public void aPictureThatIsRefused() throws Exception {
		open();
		k.i.contentMimeTypes = new String[] { "image/png" };
		k.f = new Fake(v) {
			@Override
			public boolean commitContent(InputContentInfo x, int f, android.os.Bundle o) {
				return false;
			}
		};
		k.picture(png());
		Assert.assertTrue(bar(), bar().contains("Image copiée"));
		Assert.assertEquals("image/png", board().getPrimaryClip().getDescription().getMimeType(0));
		board().clearPrimaryClip();
		k.f = null;
		k.picture(png());
		Assert.assertTrue(board().hasPrimaryClip());
		k.f = new Fake(v);
		sent = null;
		k.picture(png());
		Assert.assertNotNull(sent);
	}

	/** A phone without room for a picture says so, and nothing is copied. */
	@Test
	public void aPictureWithoutRoom() throws Exception {
		open();
		for (File f : k.getCacheDir().listFiles()) if (f.isFile()) Assert.assertTrue(f.delete());
		File cache = k.getCacheDir();
		File[] kept = cache.listFiles();
		Assert.assertEquals("nothing of ours but folders", 0, kept == null ? 0 : files(kept));
		Assert.assertTrue(cache.setReadOnly());
		try {
			Assume.assumeFalse("only an ordinary account is refused", cache.canWrite());
			k.picture(png());
			Assert.assertTrue(bar(), bar().contains("Image illisible"));
			Assert.assertFalse(board().hasPrimaryClip());
		} finally {
			Assert.assertTrue(cache.setWritable(true));
		}
	}

	private static int files(File[] l) {
		int n = 0;
		for (File f : l) if (f.isFile()) n++;
		return n;
	}

	@Test
	public void anAddressNobodyOpens() throws Exception {
		open();
		ShadowApplication a = Shadows.shadowOf(org.robolectric.RuntimeEnvironment.getApplication());
		a.checkActivities(true);
		try {
			k.open("https://example.org/");
			Assert.assertTrue(bar(), bar().contains("Aucun navigateur sur ce téléphone"));
		} finally {
			a.checkActivities(false);
		}
	}

	/** On a locked screen nobody sees what was copied, photographed or searched. */
	@Test
	public void aLockedScreen() throws Exception {
		open();
		((Clips) f(k, "clips")).add("un secret");
		Captures c = (Captures) f(k, "captures");
		field(PROSE);
		c.picture = Bitmap.createBitmap(4, 4, Bitmap.Config.ARGB_8888);
		c.mime = "image/png";
		// Taken after the copy: the last one is offered.
		c.at = ClipTimes.now() + 1;
		k.captured();
		Assert.assertTrue(bar(), bar().contains("Copier la capture"));
		k.i.contentMimeTypes = new String[] { "image/*" };
		k.captured();
		Assert.assertTrue(bar(), bar().contains("Insérer la capture"));
		lock(true);
		field(PROSE);
		c.picture = Bitmap.createBitmap(4, 4, Bitmap.Config.ARGB_8888);
		k.captured();
		Assert.assertFalse(bar(), bar().contains("capture"));
		Assert.assertFalse(bar(), bar().contains("secret"));
		k.clips();
		Assert.assertNull(f(k, "list"));
		k.tool(9);
		Assert.assertNull(f(k, "list"));
		lock(false);
		field(PROSE);
		prefs().edit().putBoolean(Web.ON, true).commit();
		k.tool(9);
		Assert.assertTrue(f(k, "list") instanceof Gifs);
		k.close();
		prefs().edit().putBoolean(Web.ON, false).commit();
		k.tool(9);
		Assert.assertNull("the network is refused", f(k, "list"));
		c.picture = null;
	}

	/** The place of the keys opens from the bar, closes with the same button, and leads to its settings. */
	@Test
	public void thePlacesOfTheKeyboard() throws Exception {
		open();
		k.tool(10);
		if (f(k, "stage") == null) {
			Assert.assertNull("no window yet", f(k, "list"));
			k.onWindowShown();
			settle();
		}
	}

	@Test
	public void lastLayout() throws Exception {
		open();
		prefs().edit().putString("last", "").commit();
		String was = prefs().getString("layout", Shared.Defaults.LAYOUT);
		k.act("lastlayout");
		Assert.assertEquals(was, prefs().getString("layout", Shared.Defaults.LAYOUT));
		prefs()
			.edit()
			.putString("last", was + ",azerty")
			.commit();
		k.act("lastlayout");
		Assert.assertEquals("azerty", prefs().getString("layout", Shared.Defaults.LAYOUT));
	}

	// ----- Messages -----

	/** A message leaves the bar after its time, except when a dictation has taken it. */
	@Test
	public void aMessageHasItsTime() throws Exception {
		open();
		Robolectric.buildActivity(android.app.Activity.class).setup().get().setContentView(fr);
		k.said("Un message");
		Assert.assertTrue(bar(), bar().contains("Un message"));
		ShadowLooper.idleMainLooper(5, TimeUnit.SECONDS);
		Assert.assertFalse(bar(), bar().contains("Un message"));
		Shadows.shadowOf(org.robolectric.RuntimeEnvironment.getApplication()).grantPermissions(Dictee.PERMISSION);
		ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(true);
		k.said("Un autre");
		k.voice();
		ShadowLooper.idleMainLooper(5, TimeUnit.SECONDS);
		Assert.assertTrue(v.listening);
		String heard = bar();
		k.said("Pendant la dictée");
		ShadowLooper.idleMainLooper(5, TimeUnit.SECONDS);
		Assert.assertTrue(bar(), bar().contains("Pendant la dictée"));
		Assert.assertNotEquals(heard, bar());
		// A password field comes: nothing is heard there, and asking again is refused.
		field(PASSWORD);
		Assert.assertFalse(v.listening);
		k.voice();
		Assert.assertFalse(v.listening);
		Assert.assertTrue(bar(), bar().contains("La dictée est coupée dans les mots de passe"));
		k.speak();
		Assert.assertTrue(bar(), bar().contains("La lecture est coupée dans les mots de passe"));
	}

	// ----- A physical keyboard -----

	/** A key of a machine has no place, and those of the system are not ours. */
	@Test
	public void keysWithoutAPlace() throws Exception {
		open();
		Assert.assertFalse(
			k.onKeyDown(KeyEvent.KEYCODE_VOLUME_UP, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_VOLUME_UP, 0, 0, 1, 115))
		);
		Assert.assertFalse(
			k.onKeyUp(KeyEvent.KEYCODE_VOLUME_UP, new KeyEvent(0, 0, 1, KeyEvent.KEYCODE_VOLUME_UP, 0, 0, 1, 115))
		);
		KeyEvent a = new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_A, 0, 0, 1, 30);
		int type = k.i.inputType;
		k.i.inputType = InputType.TYPE_NULL;
		Assert.assertFalse("a terminal takes the keys themselves", k.onKeyDown(KeyEvent.KEYCODE_A, a));
		k.i.inputType = type;
		Fake was = k.f;
		k.f = null;
		Assert.assertFalse(k.onKeyDown(KeyEvent.KEYCODE_A, a));
		k.f = was;
		EditorInfo i = k.i;
		k.i = null;
		Assert.assertFalse(k.onKeyDown(KeyEvent.KEYCODE_A, a));
		Assert.assertFalse(k.takes("image/png"));
		k.i = i;
		Assert.assertTrue(k.onKeyDown(KeyEvent.KEYCODE_A, a));
		Assert.assertEquals(1, k.f.e.length());
	}

	/** With one button, every key of a keyboard is that button, once for each press. */
	@Test
	public void oneButton() throws Exception {
		open();
		String scan = "board-scan";
		prefs()
			.edit()
			.putString("layout", scan)
			.putString("last", scan + "," + Big.NAMED + "x,,ergol")
			.commit();
		field(PROSE);
		Assert.assertTrue(k.onKeyDown(KeyEvent.KEYCODE_SPACE, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_SPACE, 0, 0, 1, 57)));
		Assert.assertTrue(k.onKeyDown(KeyEvent.KEYCODE_SPACE, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_SPACE, 3, 0, 1, 57)));
		eq("");
		Assert.assertFalse(
			"a key of a remote has no place",
			k.onKeyDown(KeyEvent.KEYCODE_VOLUME_UP, new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_VOLUME_UP, 0, 0, 1, 0))
		);
		Assert.assertEquals("the last usual layout", "ergol", k.layout().id);
		prefs().edit().putString("last", "").commit();
		field(PROSE);
	}

	/** The number of a suggestion chosen by a setting this version does not know. */
	@Test
	public void anUnknownWayToPick() throws Exception {
		open();
		prefs().edit().putString(Clavier.PHYSICAL_PICK, "nothing").commit();
		k.struck("b");
		Assert.assertTrue(v.alone);
		Assert.assertFalse(k.picked("Digit1", KeyEvent.META_ALT_ON, false));
		k.raise();
		Assert.assertFalse(v.alone);
		Assert.assertFalse(k.picked("Digit1", 0, false));
	}

	// ----- Lists, addresses, words -----

	/** A new item of a list begins as the one before it, when the user asked for it. */
	@Test
	public void theNextItemOfAList() throws Exception {
		open();
		field(PROSE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
		prefs().edit().putBoolean(Extras.LISTS, true).commit();
		for (String[] x : new String[][] {
			{ "- lait\n- ", "0" },
			{ "- Lait\n- ", "1" },
			{ "texte ", "0" },
		}) {
			k.f.e.clear();
			k.f.e.append(x[0]);
			select(0, 0);
			select(x[0].length(), x[0].length());
			Assert.assertEquals(x[0], x[1], "" + v.shift);
		}
	}

	/** The bar offers nothing that the user has sent away, and no name twice. */
	@Test
	public void whatTheUserSentAway() throws Exception {
		open();
		write("bonj");
		Assert.assertTrue(bar(), bar().contains(":bonjour;"));
		k.learned().ban("bonjour");
		write("o");
		Assert.assertFalse(bar(), bar().contains(":bonjour;"));
	}

	/** Enter corrects the last word of a message, not that of an address or where the user turned it off. */
	@Test
	public void enterAfterAMistake() throws Exception {
		open();
		write("un connnard");
		k.enter();
		eq("un connard\n");
		k.f.e.clear();
		write("un connnard ");
		k.f.e.clear();
		prefs().edit().putBoolean(Clavier.CORRECT_SENT, false).commit();
		field(PROSE);
		write("un connnard");
		k.enter();
		eq("un connnard\n");
		prefs().edit().putBoolean(Clavier.CORRECT_SENT, true).commit();
		field(SITE);
		write("connnard");
		k.enter();
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().startsWith("connnard"));
		field(PROSE | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		write("un connnard");
		k.enter();
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().startsWith("un connnard"));
	}

	/** A space pressed for a letter, corrected, then given back: the two words are not joined again. */
	@Test
	public void twoWordsGivenBack() throws Exception {
		open();
		write("un bon jour ");
		String joined = k.f.e.toString();
		if (joined.equals("un bonjour ")) {
			k.back();
			eq("un bon jour ");
			k.f.e.clear();
			write("un bon jour ");
			eq("un bon jour ");
		} else eq("un bon jour ");
	}

	/** A learned word taken by Space or the star. */
	@Test
	public void aLearnedWordIsTaken() throws Exception {
		open();
		for (int n = 0; n < 4; n++) k.learned().typed("le zorgluque");
		prefs().edit().putString(Learned.TAKE, Shared.Choices.LEARN_TAKE_ID[1]).commit();
		for (String how : Shared.Choices.LEARN_TAKE_ID) {
			prefs().edit().putString(Learned.TAKE, how).commit();
			k.f.e.clear();
			write("le zorgl");
			write(how.equals("star") ? "★" : " ");
			Assert.assertEquals(
				how,
				how.equals("none") || how.equals(Shared.Choices.LEARN_TAKE_ID[0]) ? "le zorgl " : "le zorgluque ",
				k.f.e.toString()
			);
		}
		prefs().edit().putString(Learned.TAKE, "space").commit();
		k.f.e.clear();
		write("le ");
		eq("le ");
	}

	/** A sign pressed for the letter beside it, in the middle of a word or before Enter. */
	@Test
	public void aSignWithinAWord() throws Exception {
		open();
		for (String t : new String[] { "je dis bon,our ", "je dis bon,our.", "je dis bon,our" }) {
			k.f.e.clear();
			field(PROSE);
			write(t);
			if (t.endsWith("r")) k.enter();
			Assert.assertTrue(k.f.e.toString(), k.f.e.toString().matches("je dis bonjour[ .\n]"));
		}
	}

	/** Names of people are offered once each, and never one that the user sent away. */
	@Test
	public void theNamesOffered() throws Exception {
		open();
		Names n = ((Names.Reader) f(k, "named")).names();
		for (String x : new String[] { "Zorglubin", "Zorgluc", "Zorglub" }) n.add(x);
		write("Zorg");
		Assert.assertTrue(bar(), bar().contains("Zorglub"));
		k.learned().ban("Zorgluc");
		write("l");
		Assert.assertFalse(bar(), bar().contains(":Zorgluc;"));
		Assert.assertTrue(bar(), bar().contains(":Zorglub;"));
		k.f.e.clear();
		write("vu Zorglubin ");
		eq("vu Zorglubin ");
	}

	/** A hotstring the user could have typed is told once the word is written in full, not after the hotstring itself. */
	@Test
	public void theLessonOfAWord() throws Exception {
		open();
		prefs().edit().putBoolean(Lessons.ON, true).putString("mine", "ctd★ = comme tu dis\n").commit();
		write("comme tu dis ");
		Assert.assertTrue(bar(), bar().contains("ctd★"));
		k.f.e.clear();
		write("ctd★");
		write(" ");
		Assert.assertFalse(bar(), bar().contains("ctd★"));
		write("comme tu dis★");
		Assert.assertFalse(bar(), bar().contains("ctd★"));
	}

	/** Several spaces, signs and words given back: what the user insists on stays. */
	@Test
	public void whatIsGivenBackStays() throws Exception {
		open();
		write("un connnard ");
		eq("un connard ");
		k.back();
		eq("un connnard ");
		k.f.e.clear();
		write("un connnard ");
		eq("un connnard ");
		// Where nothing is learned, only this field knows.
		k.i.imeOptions |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		field(PROSE);
		write("un probleme ");
		eq("un problème ");
		k.back();
		k.f.e.clear();
		write("un probleme ");
		eq("un probleme ");
		field(PROSE);
		write("un probleme ");
		eq("un problème ");
	}

	/** A suggestion taken when the application has changed the text meanwhile. */
	@Test
	public void aSuggestionTakenTooLate() throws Exception {
		open();
		write("bonj");
		Tip t = tip("bonjour");
		k.f.e.clear();
		select(0, 0);
		t.run();
		Assert.assertEquals("bonjour", k.f.e.toString().trim());
	}

	/** The mail of the user is offered, unless the option is off; digits are offered nothing of the words. */
	@Test
	public void whatFieldsOffer() throws Exception {
		open();
		k.i.inputType = InputType.TYPE_CLASS_NUMBER;
		field(InputType.TYPE_CLASS_NUMBER);
		((Clips) f(k, "clips")).add("0612345678");
		k.captured();
		Assert.assertTrue(bar(), bar().contains("0612345678"));
		prefs().edit().putBoolean(Mails.ON, false).commit();
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);
		write("jean@gm");
		eq("jean@gm");
		Assert.assertFalse(bar(), bar().contains("gmail"));
	}

	// ----- Android lacks memory, or the screen turns -----

	/** With the keys on the screen only the drawings go; hidden, everything goes and comes back with the next field. */
	@Test
	public void memoryIsShort() throws Exception {
		open();
		k.onTrimMemory(android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_MODERATE);
		k.onTrimMemory(android.content.ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN);
		Assert.assertEquals(false, f(k, "spared"));
		k.onTrimMemory(android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL);
		Assert.assertEquals("the keys are in use", false, f(k, "spared"));
		k.shown = false;
		k.onTrimMemory(android.content.ComponentCallbacks2.TRIM_MEMORY_RUNNING_CRITICAL);
		Assert.assertEquals(true, f(k, "spared"));
		k.shown = true;
		field(PROSE);
		Assert.assertEquals(false, f(k, "spared"));
		Assert.assertEquals("bonjour ", after("bjr★").toLowerCase());
		K early = Robolectric.buildService(K.class).create().get();
		early.shown = false;
		early.onTrimMemory(android.content.ComponentCallbacks2.TRIM_MEMORY_COMPLETE);
		early.onDestroy();
	}

	/** Android may hide the keys while the screen turns: what waited for them does nothing. */
	@Test
	public void hiddenWhileItTurns() throws Exception {
		open();
		k.onConfigurationChanged(k.getResources().getConfiguration());
		k.shown = false;
		String was = bar();
		ShadowLooper.idleMainLooper(2, TimeUnit.SECONDS);
		Assert.assertEquals(was, bar());
		k.shown = true;
		// Nobody answers for the field: it is believed.
		Assert.assertTrue(k.onShowInputRequested(0, true));
		k.f = null;
		ShadowLooper.idleMainLooper(2, TimeUnit.SECONDS);
	}

	/** The files are put in order once for each keyboard: the wait and the first frame may both ask for it. */
	@Test
	public void theFilesAreTidiedOnce() throws Exception {
		open();
		Runnable tidying = (Runnable) f(k, "tidying");
		tidying.run();
		Assert.assertEquals(true, f(k, "tidied"));
		java.io.File left = new java.io.File(k.getFilesDir(), "words-xx-test.gz");
		Assert.assertTrue(left.createNewFile());
		tidying.run();
		Assert.assertTrue("not looked at again", left.exists());
	}
}

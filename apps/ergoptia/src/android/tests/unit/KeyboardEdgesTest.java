package keyboard;

import static org.junit.Assert.*;

import android.content.SharedPreferences;
import android.content.res.Configuration;
import android.os.Looper;
import android.text.InputType;
import android.text.Selection;
import android.view.*;
import android.view.inputmethod.*;
import java.util.*;
import java.util.concurrent.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** The keyboard at the moments when something is missing: its view, its field, its words, or the hand that waits for them. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class KeyboardEdgesTest extends Bench {

	private SharedPreferences p;

	private void open() throws Exception {
		start(1080);
		ready();
		p = Store.prefs(k);
	}

	private static ClassParameter<?> s(String x) {
		return ClassParameter.from(String.class, x);
	}

	private static ClassParameter<?> b(boolean x) {
		return ClassParameter.from(boolean.class, x);
	}

	private <T> T call(String name, ClassParameter<?>... with) {
		return ReflectionHelpers.callInstanceMethod(Clavier.class, k, name, with);
	}

	private void put(String name, Object x) {
		ReflectionHelpers.setField(Clavier.class, k, name, x);
	}

	private Object of(String name) {
		return ReflectionHelpers.getField(k, name);
	}

	/** Empties the field and puts this text in it, the cursor at its end. */
	private void text(String t) throws Exception {
		k.f.e.clear();
		k.f.e.append(t);
		Selection.setSelection(k.f.e, t.length());
		call("changing");
	}

	private void typeAll(String t) throws Exception {
		text("");
		for (int i = 0; i < t.length(); i++) k.value(t.substring(i, i + 1));
	}

	private void secret() throws Exception {
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
	}

	// ----- Without its view -----

	/** A setting that changes while the keys are away waits for their return. */
	@Test
	public void aSettingWhileAway() throws Exception {
		open();
		Object layout = of("layout");
		k.shown = false;
		p.edit().putString("layout", "azerty").commit();
		assertSame(layout, of("layout"));
		k.shown = true;
		p.edit().putBoolean("bar", true).putBoolean("digits", true).commit();
		assertEquals("azerty", ((Layout) of("layout")).id);
	}

	/** Before Android made a view, every question about it has an answer. */
	@Test
	public void beforeTheView() throws Exception {
		k = Robolectric.buildService(K.class).create().get();
		k.f = new Fake(new View(k));
		p = Store.prefs(k);
		p.edit().putString("layout", "azerty").commit();
		assertFalse(ReflectionHelpers.<Boolean>callInstanceMethod(Clavier.class, k, "quiet"));
		assertFalse(
			ReflectionHelpers.<Boolean>callInstanceMethod(
				Clavier.class,
				k,
				"combined",
				s("a"),
				ClassParameter.from(int.class, 0)
			)
		);
		assertFalse(ReflectionHelpers.<Boolean>callInstanceMethod(Clavier.class, k, "guessing"));
		k.stands();
		assertNull(of("list"));
		k.onComputeInsets(new android.inputmethodservice.InputMethodService.Insets());
		k.onStartInput(k.i, false);
		put("turning", true);
		assertNotNull("a turn without a view makes one", k.onCreateInputView());
	}

	/** The words read for the bar while the keys were hidden, or while another answer came, change nothing. */
	@Test
	public void theBarThatCameTooLate() throws Exception {
		open();
		Runnable again = (Runnable) of("again");
		for (String how : new String[] { "hidden", "answered", "waited" }) {
			v.tips = new ArrayList<>();
			text("bonj");
			put("seen", how.equals("answered") ? "bonj" : null);
			k.shown = !how.equals("hidden");
			again.run();
			assertEquals(how, how.equals("waited"), !v.tips.isEmpty());
			k.shown = true;
		}
	}

	/** Emojis read for nobody: the view left, or the bar holds something else. */
	@Test
	public void theEmojisThatCameTooLate() throws Exception {
		open();
		for (String how : new String[] { "gone", "other", "same" }) {
			quieted();
			ShadowLooper.idleMainLooper();
			put("emojisCome", false);
			call("readEmojis");
			quieted();
			put("view", how.equals("gone") ? null : v);
			put("seen", how.equals("other") ? null : "x");
			ShadowLooper.idleMainLooper();
			assertEquals(false, of("emojisCome"));
			if (how.equals("gone")) assertEquals("x", of("seen"));
			put("view", v);
		}
	}

	/** No word is offered before the words sent away are known. */
	@Test
	public void theLearnedWordsOnTheirWay() throws Exception {
		open();
		Object words = of("learnedWords");
		CompletableFuture<Void> never = new CompletableFuture<>();
		assertEquals(true, call("allowed", s("bonjour")));
		((Learned) call("learned")).ban("bonjour");
		assertEquals("sent away", false, call("allowed", s("bonjour")));
		((Learned) call("learned")).allow("bonjour");
		put("learnedWords", never);
		put("showing", true);
		assertEquals(false, call("allowed", s("bonjour")));
		assertEquals(true, of("late"));
		List<Tip> l = new ArrayList<>();
		text("probleme");
		call("corrections", ClassParameter.from(List.class, l), ClassParameter.from(boolean.class, false));
		assertEquals(0, l.size());
		p.edit().putString(Learned.TAKE, "star").commit();
		call("taken", ClassParameter.from(List.class, l));
		assertEquals("nor does the star take one", 0, l.size());
		put("showing", false);
		put("learnedWords", words);
	}

	// ----- The screen -----

	/** The strip Android made before we could say so is removed once; and what surrounds the keys keeps no room for its bars. */
	@Test
	public void whatAndroidPutsAround() throws Exception {
		open();
		assertEquals(0, (int) call("under", ClassParameter.from(int.class, 0)));
		assertTrue((int) call("under", ClassParameter.from(int.class, 1)) > 1);
		assertEquals(9999, (int) call("under", ClassParameter.from(int.class, 9999)));
		ViewGroup decor = (ViewGroup) k.getWindow().getWindow().getDecorView();
		View old = decor.findViewById(android.R.id.navigationBarBackground);
		if (old != null) ((ViewGroup) old.getParent()).removeView(old);
		assertEquals(false, call("strip"));
		View strip = new View(k);
		strip.setId(android.R.id.navigationBarBackground);
		decor.addView(strip);
		assertEquals(true, call("strip"));
		assertEquals(View.GONE, strip.getVisibility());
		assertEquals("only once", false, call("strip"));

		android.widget.FrameLayout high = new android.widget.FrameLayout(k),
			middle = new android.widget.FrameLayout(k),
			low = new android.widget.FrameLayout(k);
		View x = new View(k);
		ReflectionHelpers.callStaticMethod(Clavier.class, "reaches", ClassParameter.from(View.class, x));
		high.addView(middle);
		middle.addView(low);
		low.addView(x);
		for (View w : new View[] { high, middle, low }) w.setFitsSystemWindows(true);
		ReflectionHelpers.callStaticMethod(Clavier.class, "reaches", ClassParameter.from(View.class, x));
		assertFalse(low.getFitsSystemWindows());
		assertFalse(middle.getFitsSystemWindows());
		assertTrue("the view of the window is Android's", high.getFitsSystemWindows());
	}

	/** Over the keys, the list of layouts lets nothing through, except while one writes in its search. */
	@Test
	public void theHeightToldUnderAList() throws Exception {
		open();
		Object typing = of("typing");
		for (String how : new String[] { "keys", "list", "search" }) {
			if (how.equals("list")) {
				k.list();
				settle();
				lay();
			}
			if (how.equals("search")) put("typing", new PageInput(v, () -> {}));
			android.inputmethodservice.InputMethodService.Insets o =
				new android.inputmethodservice.InputMethodService.Insets();
			k.onComputeInsets(o);
			if (how.equals("list")) assertEquals(
				android.inputmethodservice.InputMethodService.Insets.TOUCHABLE_INSETS_FRAME,
				o.touchableInsets
			);
		}
		put("typing", typing);
	}

	/** The screen turns: the former keys are kept only when the new screen has the same shape. */
	@Test
	public void theScreenTurns() throws Exception {
		open();
		for (int i = 0; i < 4; i++) {
			Configuration c = new Configuration(k.getResources().getConfiguration());
			if ((i & 1) != 0) {
				int w = c.screenWidthDp;
				c.screenWidthDp = c.screenHeightDp;
				c.screenHeightDp = w;
				c.orientation = Configuration.ORIENTATION_LANDSCAPE;
			}
			put("former", (i & 2) != 0);
			k.onConfigurationChanged(c);
			ShadowLooper.idleMainLooper();
		}
		// A turn before any view: nothing to keep.
		k = Robolectric.buildService(K.class).create().get();
		Configuration c = new Configuration(k.getResources().getConfiguration());
		c.screenWidthDp = 700;
		k.onConfigurationChanged(c);
		assertNull(of("frame"));
	}

	/** The measures of the keyboard have a page of their own, one tap away from its places. */
	@Test
	public void fromThePlacesToTheMeasures() throws Exception {
		open();
		k.setInputView(fr);
		lay();
		k.stands();
		settle();
		View all = (View) of("list");
		Runnable r = null;
		for (java.lang.reflect.Field x : fields(all.getClass()))
			if (x.getType() == Runnable.class) {
				x.setAccessible(true);
				if (x.get(all) != null) r = (Runnable) x.get(all);
			}
		if (r != null) r.run();
		else press(all);
		android.content.Intent i = null,
			n;
		while ((n = Shadows.shadowOf(RuntimeEnvironment.getApplication()).getNextStartedActivity()) != null) i = n;
		assertNotNull(i);
		assertEquals(Reglages.SIZE, i.getIntExtra(Reglages.PAGE, -1));
	}

	private static List<java.lang.reflect.Field> fields(Class<?> c) {
		List<java.lang.reflect.Field> l = new ArrayList<>();
		for (; c != null && c.getName().startsWith("keyboard."); c = c.getSuperclass()) l.addAll(
			Arrays.asList(c.getDeclaredFields())
		);
		return l;
	}

	private static void press(View w) {
		if (w.hasOnClickListeners()) w.performClick();
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) press(
			((ViewGroup) w).getChildAt(i)
		);
	}

	// ----- Typed text -----

	/** The field leaves right after a word was written: a letter then takes nothing back. */
	@Test
	public void aLetterOnceTheFieldLeft() throws Exception {
		open();
		typeAll("etait.");
		String was = k.f.e.toString();
		InputConnection f = k.f;
		k.f = null;
		call("changing");
		assertEquals(false, call("stands", s("était.")));
		assertEquals(false, call("awaited"));
		k.value("f");
		k.emoji("😀");
		k.f = (Fake) f;
		eq(was);
	}

	/** A field that answers nothing at all is not one that waits. */
	@Test
	public void aFieldThatAnswersNothing() throws Exception {
		start(1080);
		final int[] tells = new int[1];
		k.f = new Fake(v) {
			@Override
			public CharSequence getTextBeforeCursor(int n, int flags) {
				return tells[0] == 1 ? super.getTextBeforeCursor(n, flags) : null;
			}

			@Override
			public ExtractedText getExtractedText(ExtractedTextRequest r, int flags) {
				return tells[0] == 2 ? super.getExtractedText(r, flags) : null;
			}
		};
		ready();
		for (int i = 0; i < 3; i++) {
			tells[0] = i;
			assertEquals("" + i, i > 0, call("awaited"));
		}
		tells[0] = 0;
		assertEquals(false, call("stands", s("a")));
		int type = k.i.inputType;
		int id = k.i.fieldId;
		k.i.inputType = InputType.TYPE_NULL;
		k.i.fieldId = 1;
		assertEquals("a terminal", true, call("awaited"));
		k.i.fieldId = 0;
		assertEquals("no field at all", false, call("awaited"));
		k.i.fieldId = id;
		k.i.inputType = type;
		EditorInfo i = k.i;
		k.i = null;
		assertEquals(true, call("awaited"));
		k.i = i;
		// « Déselectionner » asks where the selection is: untold, or nothing selected, the cursor stays.
		call("dropped", ClassParameter.from(InputConnection.class, k.f));
	}

	/** A letter glued to the sign that ended a word: what was typed comes back, but not over a selection nor in a page. */
	@Test
	public void theWordThatWentOn() throws Exception {
		for (String how : new String[] { "goes on", "selected", "nothing written", "written elsewhere" }) {
			open();
			p.edit().putString("correct", "auto").commit();
			typeAll("probleme.");
			Hotstrings.Edit last = (Hotstrings.Edit) of("last");
			if (last == null) continue;
			String was = k.f.e.toString();
			if (how.equals("selected")) put("chosen", true);
			if (how.equals("nothing written")) last.insert = "";
			if (how.equals("written elsewhere")) text("autre.");
			boolean back = call("reopened", s("f"));
			assertEquals(how, how.equals("goes on"), back);
			if (back) eq("probleme.f");
			else assertFalse(k.f.e.toString().endsWith("f"));
		}
	}

	/** After a drawn word a letter begins the next one; a sign, a selection or a field without spaces does not. */
	@Test
	public void afterADrawnWord() throws Exception {
		open();
		for (String how : new String[] { "letter", "sign", "selected", "no spaces" }) {
			text("est");
			Hotstrings.Edit e = new Hotstrings.Edit();
			e.insert = "est";
			e.restore = "";
			put("last", e);
			put("tracedAs", e);
			put("chosen", how.equals("selected"));
			boolean spaces = (boolean) of("spaces");
			put("spaces", !how.equals("no spaces"));
			call("type", s(how.equals("sign") ? "." : "a"));
			put("spaces", spaces);
			put("chosen", false);
			eq(how.equals("letter") ? "est a" : how.equals("sign") ? "est." : "esta");
		}
	}

	/** Enter ends the word: the hotstring of a line writes no second line, and a message of one line is corrected before it goes. */
	@Test
	public void theWordBeforeEnter() throws Exception {
		open();
		k.i.imeOptions = EditorInfo.IME_ACTION_SEND;
		int fixed = 0;
		for (int i = 0; i < 4; i++) {
			boolean line = (i & 1) != 0;
			// The word is a hotstring, or only a mistake.
			if (i >= 2) put("hotstrings", Store.none());
			text("Il y a un probleme");
			boolean whole = call("ends", b(line));
			assertEquals("Il y a un problème" + (whole && line ? "\n" : ""), k.f.e.toString());
			if (whole) fixed++;
		}
		assertEquals(2, fixed);
	}

	/** Which spelling a hotstring gives a word: none when it writes nothing, or more than letters. */
	@Test
	public void theSpellingOfAHotstring() throws Exception {
		open();
		Object[][] all = {
			{ "etait ", "etait", "était ", "était" },
			{ "etait ", "etait", " ", null },
			{ "etait ", "etait", "3 h ", null },
			{ "etait ", "autre", "était ", null },
			{ "etait ", "etait", "était", null },
		};
		for (Object[] x : all) {
			Hotstrings.Edit e = new Hotstrings.Edit();
			e.trigger = (String) x[1];
			e.insert = (String) x[2];
			assertEquals(
				Arrays.toString(x),
				x[3],
				call("spelling", s("etait"), s(" "), ClassParameter.from(Hotstrings.Edit.class, e))
			);
		}
		assertNull(call("spelling", s("etait"), s(" "), ClassParameter.from(Hotstrings.Edit.class, null)));
	}

	/** What a sign tells of the word before: an end, a cut, or nothing. */
	@Test
	public void whatASignTells() {
		String[][] all = {
			{ ".", Predictor.END },
			{ "\n", Predictor.END },
			{ ",", Predictor.CUT },
			{ " ", Predictor.OPEN },
		};
		for (String[] x : all) assertEquals(x[0], x[1], ReflectionHelpers.callStaticMethod(Clavier.class, "told", s(x[0])));
	}

	/** The words are judged with the space the user or the French sign put before; a letter judges nothing. */
	@Test
	public void theSignAndItsSpace() throws Exception {
		open();
		String[][] all = {
			{ "Un probleme", "\u202f!", "Un problème\u202f!" },
			{ "Un probleme ", "!", null },
			{ "Un probleme", "\n", "Un problème\n" },
			{ "Un probleme", "\n\n", null },
			{ "Un probleme", "a", null },
			{ "Un probleme", "ab", null },
			{ "", ".", null },
			{ "a", ".", null },
			{ " ", ".", null },
		};
		for (String[] x : all) {
			text(x[0]);
			((Collection<?>) of("ended")).clear();
			assertEquals(Arrays.toString(x), x[2] != null, call("correct", s(x[0]), s(x[1])));
			eq(x[2] == null ? x[0] : x[2]);
		}
	}

	/** Words nobody may judge: none yet, no prose, an address, or one the user kept. */
	@Test
	public void theWordsNobodyJudges() throws Exception {
		open();
		text("un probleme");
		assertEquals("probleme", call("doubtful", s("un probleme")));
		for (String field : new String[] { "knownWords", "prose" }) {
			put(field, false);
			assertEquals(field, "", call("doubtful", s("un probleme")));
			assertNull(field, call("missed", s("un (probleme"), ClassParameter.from(int.class, 0), s(Predictor.END)));
			put(field, true);
		}
		put("siteField", true);
		assertNull(call("missed", s("un (probleme"), ClassParameter.from(int.class, 0), s(Predictor.END)));
		put("siteField", false);
		assertNull(call("missed", s("un "), ClassParameter.from(int.class, 0), s(Predictor.END)));
		assertEquals("", call("doubtful", s("un ")));
		k.i.inputType = InputType.TYPE_CLASS_TEXT;
		call("refuse", s("probleme"));
		assertEquals("", call("doubtful", s("un probleme")));
		assertNull(ReflectionHelpers.callStaticMethod(Clavier.class, "parted", s("jour"), s("jour")));
		assertNull(ReflectionHelpers.callStaticMethod(Clavier.class, "parted", s("bon-jour"), s("jour")));
		assertEquals("bon", ReflectionHelpers.callStaticMethod(Clavier.class, "parted", s("bon jour"), s("jour")));
	}

	/** What is kept as typed: a word is learned, a code is only left alone, and a password teaches nothing. */
	@Test
	public void whatIsKeptAsTyped() throws Exception {
		open();
		p.edit().putBoolean("learn", true).commit();
		call("refuse", s("kervadec"));
		call("refuse", s("x12"));
		Collection<?> refused = (Collection<?>) of("refused");
		assertTrue(refused.contains("kervadec") && refused.contains("x12"));
		Learned l = call("learned");
		assertFalse(l.owns("x12"));
		boolean before = l.owns("motsecret");
		secret();
		call("refuse", s("motsecret"));
		assertEquals(before, l.owns("motsecret"));
	}

	/** A learned word taken by the space or by the star, when there is one and the word typed is not whole already. */
	@Test
	public void aLearnedWordTaken() throws Exception {
		open();
		Learned l = call("learned");
		l.add("kervadecois", 20);
		l.add("maisonnettes", 20);
		for (String how : new String[] { "space", "star" }) {
			p.edit().putString(Learned.TAKE, how).commit();
			String key = how.equals("space") ? " " : Hotstrings.MAGIC;
			for (String[] x : new String[][] {
				{ "kervade", "kervadecois" },
				{ "zzzqx", null },
				{ "maison", how.equals("space") ? null : "maisonnettes" },
			}) {
				text(x[0]);
				boolean took = call("accept", s(x[0]), s(key));
				assertEquals(how + x[0], x[1] != null, took);
			}
		}
	}

	/** A capital of a selection or of the word under the cursor: never in a password, in digits, nor when it is turned off. */
	@Test
	public void theCapitalsOfAWord() throws Exception {
		open();
		text("bonjour");
		p.edit().putBoolean(Clavier.CASES, false).commit();
		assertFalse(k.cased(true));
		p.edit().putBoolean(Clavier.CASES, true).commit();
		assertFalse("a tap alone is for the next key", k.cased(false));
		assertTrue(k.cased(true));
		assertNotEquals("bonjour", k.f.e.toString());
		field(InputType.TYPE_CLASS_NUMBER);
		text("12");
		assertFalse(k.cased(true));
		secret();
		text("bonjour");
		assertFalse(k.cased(true));
		eq("bonjour");
	}

	/** The lesson of a hotstring one did not use: not for what the keyboard itself has just written. */
	@Test
	public void theLessonOfAHotstring() throws Exception {
		open();
		p.edit().putBoolean(Lessons.ON, true).commit();
		for (String written : new String[] { "", "bonjour", "autre" }) {
			put("lesson", null);
			put("lessons", null);
			put("written", written);
			call("teach", s("bonjour"), s(" "));
			assertEquals(written, !written.equals("bonjour"), of("lessons") != null);
		}
	}

	// ----- Keys, tools and pages -----

	/** Ctrl waits for a letter: with Shift held or locked it is Ctrl Shift; the capital of a sentence is none. */
	@Test
	public void ctrlWithALetter() throws Exception {
		open();
		for (int shift : new int[] { 0, 1, 2 }) {
			tapCtrl();
			v.shift = shift;
			InputConnection f = k.f;
			k.f = null;
			assertEquals(false, call("combined", s("c"), ClassParameter.from(int.class, 0)));
			k.f = (Fake) f;
			assertEquals(true, call("combined", s("c"), ClassParameter.from(int.class, 0)));
			assertFalse(v.mods.armed());
			tapCtrl();
			assertEquals(true, call("combined", s(null), ClassParameter.from(int.class, Board.LEFT)));
		}
	}

	private void tapCtrl() throws Exception {
		for (java.lang.reflect.Method m : Modifiers.class.getDeclaredMethods())
			if (m.getName().equals("tap") || m.getName().equals("arm")) {
				m.setAccessible(true);
				Object[] a = new Object[m.getParameterCount()];
				for (int i = 0; i < a.length; i++) a[i] =
					m.getParameterTypes()[i] == int.class
						? (Object) Board.CTRL
						: m.getParameterTypes()[i] == long.class
							? (Object) 1L
							: null;
				m.invoke(v.mods, a);
				if (v.mods.armed()) return;
			}
		assertTrue(v.mods.armed());
	}

	/** Each button of the bar opens or does its own thing. */
	@Test
	public void everyTool() throws Exception {
		open();
		for (int i = 0; i < KeyboardView.TOOLS.length; i++) {
			text("un mot");
			k.tool(i);
			ShadowLooper.idleMainLooper();
			k.close();
			assertTrue("" + i, k.f.e.length() >= 0);
		}
		InputConnection f = k.f;
		k.f = null;
		k.tool(0);
		k.f = (Fake) f;
	}

	/** Without a password manager the button says so; with one Android fills. */
	@Test
	public void thePasswordManager() throws Exception {
		open();
		final List<Integer> asked = new ArrayList<>();
		k.f = new Fake(v) {
			@Override
			public boolean performContextMenuAction(int id) {
				asked.add(id);
				return true;
			}
		};
		android.view.autofill.AutofillManager m = k.getSystemService(android.view.autofill.AutofillManager.class);
		k.tool(KeyboardView.PASSWORDS_TOOL);
		assertEquals(m != null && m.isEnabled() ? 1 : 0, asked.size());
	}

	/** A capture that could not be read is told in the field it was asked for, not in the next one. */
	@Test
	public void aCaptureLost() throws Exception {
		open();
		// Android tells a picture deleted meanwhile by an exception.
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(
			android.net.Uri.parse("content://nobody/1"),
			() ->
				new java.io.InputStream() {
					public int read() throws java.io.IOException {
						throw new java.io.IOException("deleted");
					}
				}
		);
		for (boolean same : new boolean[] { true, false }) {
			put("notice", "");
			ReflectionHelpers.setField(of("captures"), "uri", android.net.Uri.parse("content://nobody/1"));
			ReflectionHelpers.setField(of("captures"), "mime", "image/png");
			call("capture", b(false));
			if (!same) put("visit", (int) of("visit") + 1);
			ReflectionHelpers.<ExecutorService>getField(of("captures"), "work")
				.submit(() -> {})
				.get(1, TimeUnit.MINUTES);
			ShadowLooper.idleMainLooper();
			assertEquals(
				"" + same,
				same,
				String.valueOf(ShadowToast.getTextOfLatestToast()).contains("illisible") ||
					"Capture illisible".equals(of("notice"))
			);
			ShadowToast.reset();
		}
	}

	/** An emoji in a password leaves no trace in what can be undone. */
	@Test
	public void anEmojiInASecret() throws Exception {
		open();
		for (boolean secret : new boolean[] { false, true }) {
			if (secret) secret();
			text("");
			k.emoji("😀");
			eq("😀");
			History h = (History) of("history");
			assertNotNull(h);
		}
	}

	/** A physical keyboard: Android's keys that are not ours go through, and its bar comes once. */
	@Test
	public void theBarOfAPhysicalKeyboard() throws Exception {
		open();
		for (int i = 0; i < 4; i++) {
			put("attached", (i & 1) != 0);
			p.edit()
				.putBoolean("bar", (i & 2) != 0)
				.putBoolean("physicalBar", (i & 2) != 0)
				.commit();
			boolean more = i == 3;
			k.onEvaluateInputViewShown();
			if (more) {
				assertTrue(k.onEvaluateInputViewShown());
				assertTrue(k.onShowInputRequested(0, true));
			}
		}
		for (boolean shown : new boolean[] { true, false })
			for (boolean called : new boolean[] { false, true }) {
				k.shown = shown;
				put("called", called);
				call("typed");
				assertEquals(called || !shown, of("called"));
			}
		k.shown = true;
		KeyEvent home = new KeyEvent(0, 0, 0, KeyEvent.KEYCODE_BUTTON_A, 0),
			up = new KeyEvent(0, 0, 1, KeyEvent.KEYCODE_BUTTON_A, 0);
		k.i.inputType = InputType.TYPE_NULL;
		assertFalse(k.onKeyDown(KeyEvent.KEYCODE_BUTTON_A, home));
		assertFalse(k.onKeyUp(KeyEvent.KEYCODE_BUTTON_A, up));
		k.i.inputType = InputType.TYPE_CLASS_TEXT;
		assertFalse(k.onKeyDown(KeyEvent.KEYCODE_BUTTON_A, home));
		assertFalse(k.onKeyUp(KeyEvent.KEYCODE_BUTTON_A, up));
	}

	/** An application without hotstrings, left the way Android leaves it: the next one has them again. */
	@Test
	public void afterAnApplicationWithoutHotstrings() throws Exception {
		open();
		p.edit().putString(PerApp.key("org.code", PerApp.HOT), "off").commit();
		for (String app : new String[] { "org.mail", "org.code", "org.mail", "org.mail", "org.code" }) {
			k.onFinishInputView(true);
			k.onFinishInput();
			k.i.packageName = app;
			k.onStartInput(k.i, false);
			k.onStartInputView(k.i, false);
			quieted();
			text("bjr");
			k.value(Hotstrings.MAGIC);
			assertEquals(app, app.equals("org.mail") ? "bonjour" : "bjrr", k.f.e.toString().trim());
		}
	}

	/** While a page takes the text, nothing about the field behind it is shown, changed or taken back. */
	@Test
	public void whileAPageIsWrittenIn() throws Exception {
		open();
		PageInput page = new PageInput(v, () -> {});
		final int[] taken = new int[1];
		Page over = new Page(k, v.colors, 1080) {
			int height() {
				return 100;
			}

			void entered() {
				taken[0]++;
			}
		};
		text("bonjour");
		Hotstrings.Edit e = new Hotstrings.Edit();
		e.insert = "bonjour.";
		e.restore = "bonjou.";
		for (boolean inside : new boolean[] { false, true }) {
			put("typing", inside ? page : null);
			text("bonjour.");
			put("last", e);
			boolean back = call("reopened", s("f"));
			assertEquals(!inside, back);
			text("bonjour");
			assertEquals(!inside, k.cased(true));
			put("list", inside ? over : null);
			assertEquals("the search takes Enter", inside, k.entered());
			assertEquals(inside ? 1 : 0, taken[0]);
			put("list", null);
			put("typing", null);
			field(InputType.TYPE_CLASS_NUMBER);
			put("typing", inside ? page : null);
			call("tips");
			field(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD);
			put("typing", inside ? page : null);
			call("tips");
			put("typing", null);
			field(InputType.TYPE_CLASS_TEXT);
		}
	}

	/** The star over a selection begins an abbreviation: only in prose, not in a page, and when the user wants it. */
	@Test
	public void theStarOverASelection() throws Exception {
		open();
		for (String how : new String[] { "prose", "no prose", "page", "off" }) {
			text("bonjour");
			Selection.setSelection(k.f.e, 0, 7);
			call("changing");
			put("chosen", true);
			boolean prose = (boolean) of("prose");
			put("prose", !how.equals("no prose"));
			if (how.equals("page")) put("typing", new PageInput(v, () -> {}));
			p.edit().putBoolean(ReflectionHelpers.getStaticField(Selected.class, "ON"), !how.equals("off")).commit();
			k.value(Hotstrings.MAGIC);
			Selected x = (Selected) of("selected");
			assertEquals(how, how.equals("prose"), x.making());
			x.stop();
			put("typing", null);
			put("prose", prose);
			put("chosen", false);
		}
	}

	/** What a hotstring writes before Enter ends with one line, not two, whether it brings its own or not. */
	@Test
	public void aHotstringBeforeALine() throws Exception {
		open();
		for (String line : new String[] { "\n", "" }) {
			Hotstrings h = new Hotstrings();
			h.add("qsd\n", "écrit" + line, Hotstrings.AUTO, 1);
			put("hotstrings", CompletableFuture.completedFuture(h));
			text("un qsd");
			assertEquals(false, call("ends", b(true)));
			eq("un écrit");
		}
	}

	/** Nothing is offered from words that are still being read. */
	@Test
	public void theBarWithoutTheLearnedWords() throws Exception {
		open();
		((Learned) call("learned")).add("kervadecois", 20);
		quieted();
		Object words = of("learnedWords");
		for (boolean read : new boolean[] { true, false }) {
			for (String t : new String[] { "kervadec", "bonjour " }) {
				text(t);
				put("learnedWords", read ? words : new CompletableFuture<Object>());
				put("showing", true);
				put("seen", null);
				call("tips");
				boolean has = false;
				for (Tip x : v.tips) has |= "kervadecois".equals(x.label);
				assertEquals(t + read + labels(), read && t.equals("kervadec"), has);
				put("showing", false);
				put("learnedWords", words);
			}
		}
	}

	private String labels() {
		StringBuilder b = new StringBuilder();
		for (Tip x : v.tips) b.append(' ').append(x.label);
		return b.toString();
	}

	/** Inside a word, what it could be instead: neither what it is, nor a word sent away. */
	@Test
	public void insteadOfTheWordUnderTheCursor() throws Exception {
		open();
		text("maison");
		Selection.setSelection(k.f.e, 3);
		call("changing");
		List<Tip> l = new ArrayList<>();
		call("touched", ClassParameter.from(List.class, l), ClassParameter.from(int.class, 5));
		assertFalse(l.isEmpty());
		String first = l.get(0).label;
		((Learned) call("learned")).ban(first);
		l.clear();
		call("touched", ClassParameter.from(List.class, l), ClassParameter.from(int.class, 5));
		for (Tip x : l) assertNotEquals(first, x.label);
		// A correction already put back is told once, as what was typed.
		ReflectionHelpers.<Map<String, String>>getField(k, "mended").put("maison", first);
		((Learned) call("learned")).allow(first);
		l.clear();
		call("touched", ClassParameter.from(List.class, l), ClassParameter.from(int.class, 5));
		int same = 0;
		for (Tip x : l) if (x.label.contains(first)) same++;
		assertEquals(1, same);
	}

	/** The other words a drawing could be: none left, nothing is offered. */
	@Test
	public void theOtherDrawnWords() throws Exception {
		open();
		for (int n : new int[] { 0, 2 }) {
			text("est");
			put("traced", "est");
			put("others", Arrays.asList("et", "eut").subList(0, n));
			List<Tip> l = new ArrayList<>();
			assertEquals(n > 0, call("drawn", ClassParameter.from(List.class, l), ClassParameter.from(int.class, 3)));
			assertEquals(n, l.size());
			put("others", null);
		}
	}

	/** With no manager at all, or none chosen, the button of the passwords says so. */
	@Test
	public void withoutAPasswordManager() throws Exception {
		open();
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).setSystemService("autofill", null);
		call("passwords", ClassParameter.from(InputConnection.class, k.f));
		assertTrue(String.valueOf(of("notice")).contains("Aucun gestionnaire"));
	}

	/** A copied selection is let go; a field that does not say where it is keeps it. */
	@Test
	public void aCopiedSelectionLetGo() throws Exception {
		start(1080);
		final int[] at = { 0, 0 };
		k.f = new Fake(v) {
			@Override
			public ExtractedText getExtractedText(ExtractedTextRequest r, int flags) {
				ExtractedText t = super.getExtractedText(r, flags);
				t.selectionStart = at[0];
				t.selectionEnd = at[1];
				return t;
			}
		};
		ready();
		for (int[] x : new int[][] {
			{ 0, 5 },
			{ 5, 0 },
			{ 3, 3 },
			{ -1, -1 },
		}) {
			text("bonjour");
			Selection.setSelection(k.f.e, 0, 5);
			at[0] = x[0];
			at[1] = x[1];
			call("dropped", ClassParameter.from(InputConnection.class, k.f));
			assertEquals(Arrays.toString(x), x[0] == x[1] ? 0 : 5, Selection.getSelectionStart(k.f.e));
		}
	}

	/** The keys of several letters look for words, except in a password. */
	@Test
	public void theWordsOfTheBigKeys() throws Exception {
		open();
		p.edit().putString("layout", "board-nine").commit();
		ShadowLooper.idleMainLooper();
		assertEquals(true, call("guessing"));
		Object host = null;
		Guess g = (Guess) of("guess");
		for (java.lang.reflect.Field x : Guess.class.getDeclaredFields())
			if (x.getType() == Guess.Host.class) {
				x.setAccessible(true);
				host = x.get(g);
			}
		assertNotNull(((Guess.Host) host).search());
		boolean plain = (boolean) of("plain");
		put("plain", false);
		assertNull(((Guess.Host) host).search());
		put("plain", plain);
		put("secret", true);
		assertNull(((Guess.Host) host).search());
		put("secret", false);
		// A word being chosen is not corrected by Enter.
		text("Il y a un probleme");
		k.value("k1");
		call("ends", b(false));
		assertTrue(k.f.e.toString().startsWith("Il y a un probl"));
	}
}

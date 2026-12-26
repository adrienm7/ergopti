<!-- docs/audits/android/2026-12-26/evidence.md -->

# Evidence of the audit of the Android keyboard

Each block is one test class for the package `keyboard`, to save under the name of its class; `README.md` says how to
run it. The code stands in a document because no suite runs it: every test fails until its flaw is fixed, and then
moves to `KeyboardTest`.

## First look: `EvidenceTest.java`

```java
package keyboard;

import android.content.*;
import android.net.Uri;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/**
 * The evidence of the audit of 2026-12-26, one test per flaw. Each asserts the right behavior, so each fails on the
 * audited commit; README.md says how to run them. No suite runs this file: a fix moves its test to KeyboardTest.
 */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class EvidenceTest {

	final KeyboardTest t = new KeyboardTest();
	static final int TEXT = InputType.TYPE_CLASS_TEXT, PASS = TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;

	@Before
	public void up() { t.french(); }

	void idle() { ShadowLooper.idleMainLooper(); t.lay(); }

	void field(int type, int options) {
		t.k.i.inputType = type;
		t.k.i.imeOptions = options;
		t.k.onStartInput(t.k.i, false);
		t.k.onStartInputView(t.k.i, false);
		t.lay();
	}

	void copy(String s) {
		((android.content.ClipboardManager) t.k.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(ClipData.newPlainText("", s));
		ShadowLooper.idleMainLooper();
	}

	String clips() throws Exception {
		File f = Clips.file(t.k);
		return f.exists() ? Store.text(f) : "";
	}

	Object get(Object o, Class<?> c, String n) throws Exception {
		java.lang.reflect.Field f = c.getDeclaredField(n);
		f.setAccessible(true);
		return f.get(o);
	}

	MotionEvent two(int action, float[] a, float[] b) {
		long now = SystemClock.uptimeMillis();
		MotionEvent.PointerProperties[] pp = { new MotionEvent.PointerProperties(), new MotionEvent.PointerProperties() };
		pp[1].id = 1;
		MotionEvent.PointerCoords[] pc = { new MotionEvent.PointerCoords(), new MotionEvent.PointerCoords() };
		pc[0].x = a[0]; pc[0].y = a[1]; pc[1].x = b[0]; pc[1].y = b[1];
		return MotionEvent.obtain(now, now, action, 2, pp, pc, 0, 0, 1, 1, 0, 0, 0, 0);
	}

	@Test
	public void eraseStopsWhenBothFingersLift() throws Exception {
		t.start(1170);
		for (int i = 0; i < 400; i++) t.k.f.e.append("a");
		Selection.setSelection(t.k.f.e, 400);
		float[] back = t.at(6, null), word = { back[0] + 8, back[1] + 8 };
		t.ev(0, back[0], back[1]);
		t.v.dispatchTouchEvent(two(5 | (1 << 8), back, word));
		t.v.dispatchTouchEvent(two(6 | (1 << 8), back, word));
		t.ev(1, back[0], back[1]);
		int left = t.k.f.e.length();
		ShadowLooper.idleMainLooper(5, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals("letters erased with no finger down", left, t.k.f.e.length());
	}

	@Test
	public void eraseStopsWhenTheKeyboardCloses() throws Exception {
		t.start(1170);
		for (int i = 0; i < 900; i++) t.k.f.e.append("a");
		Selection.setSelection(t.k.f.e, 900);
		float[] back = t.at(6, null), other = { back[0] + 8, back[1] + 8 };
		t.ev(0, back[0], back[1]);
		t.v.dispatchTouchEvent(two(5 | (1 << 8), back, other));
		t.v.dispatchTouchEvent(two(6 | (1 << 8), back, other));
		t.ev(1, back[0], back[1]);
		t.k.onFinishInputView(true);
		int left = t.k.f.e.length();
		ShadowLooper.idleMainLooper(5, java.util.concurrent.TimeUnit.SECONDS);
		Assert.assertEquals("letters erased after the keyboard closed", left, t.k.f.e.length());
	}

	@Test
	public void suggestionTappedWhileALetterIsHeld() throws Exception {
		t.start(1170);
		t.k.f.e.append("bj");
		Selection.setSelection(t.k.f.e, 2);
		t.k.onUpdateSelection(0, 0, 2, 2, -1, -1);
		t.shot(t.fr, "audit");
		List<?> boxes = (List<?>) t.g("tipBoxes");
		Assert.assertFalse("no suggestion to tap", boxes.isEmpty());
		String shown = t.v.tips.get(boxes.size() - 1).label;
		android.graphics.RectF last = (android.graphics.RectF) boxes.get(boxes.size() - 1);
		String code = null;
		Layout l = (Layout) t.g("layout");
		for (Board.Key q : ((Board) t.g("board")).keys) if (q.kind == Board.CHAR && "x".equals(l.at(q.code, 0))) code = q.code;
		float[] x = t.at(0, code);
		t.ev(0, x[0], x[1]);
		System.out.println("AUDIT tips before: " + shown + " of " + boxes.size());
		t.v.dispatchTouchEvent(two(5 | (1 << 8), x, new float[] { last.centerX(), last.centerY() }));
		System.out.println("AUDIT text after: " + t.k.f.e);
		Assert.assertTrue("wrote « " + t.k.f.e + " » for « " + shown + " »", t.k.f.e.toString().contains(shown));
	}

	@Test
	public void rotationDuringASearchOfThePage() throws Exception {
		t.start(1170);
		t.k.clips();
		idle();
		java.lang.reflect.Method m = ClipPage.class.getDeclaredMethod("search");
		m.setAccessible(true);
		m.invoke(t.fr.getChildAt(2));
		idle();
		// What the service does for a new configuration: a new view, then the input view starts again.
		t.fr = (android.widget.FrameLayout) t.k.onCreateInputView();
		t.lay();
		t.k.onStartInput(t.k.i, true);
		t.v = (KeyboardView) t.fr.getChildAt(1);
		t.k.onStartInputView(t.k.i, true);
		t.lay();
		t.k.value("a");
		String wrote = t.k.f.e.toString();
		Throwable crash = null;
		try { t.k.enter(); } catch (RuntimeException e) { crash = e; }
		Assert.assertEquals("typed text went nowhere; Enter gives " + crash, "a", wrote);
	}

	@Test
	public void copyInAPrivateFieldIsNotKept() throws Exception {
		t.start(1170);
		field(TEXT, EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
		copy("incognito secret");
		Assert.assertFalse(clips().contains("incognito secret"));
	}

	@Test
	public void wordsOfAFieldWithoutSuggestionsAreNotLearned() throws Exception {
		t.start(1170);
		field(TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS, 0);
		for (String s : new String[] { "abandon", "zebra", "abandon", "zebra" }) t.k.value(s + " ");
		t.k.onFinishInputView(true);
		String kept = Learned.file(t.k).exists() ? Store.text(Learned.file(t.k)) : "";
		Assert.assertFalse(kept, kept.contains("zebra"));
	}

	@Test
	public void screenshotInAPasswordFieldIsNotKept() throws Exception {
		t.start(1170);
		field(PASS, 0);
		File f = new File(t.k.getCacheDir(), "shot.png");
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(8, 8, android.graphics.Bitmap.Config.ARGB_8888);
		try (FileOutputStream o = new FileOutputStream(f)) { b.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, o); }
		((Clips) get(t.k, Clavier.class, "clips")).add(f, "image/png");
		Assert.assertFalse(clips(), clips().contains("capture-"));
	}

	@Test
	public void corruptedClipsStayOutOfTheLog() throws Exception {
		t.start(1170);
		Store.write(Clips.file(t.k), "[[1,0,\"my private text\"");
		new Clips(t.k, t.k);
		StringBuilder all = new StringBuilder();
		for (ShadowLog.LogItem i : ShadowLog.getLogsForTag("Clavier")) all.append(i.msg).append(i.throwable);
		Assert.assertFalse(all.toString(), all.toString().contains("my private text"));
	}

	@Test
	public void deletedScreenshotLeavesTheDisk() throws Exception {
		t.start(1170);
		File f = new File(t.k.getCacheDir(), "shot.png");
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(8, 8, android.graphics.Bitmap.Config.ARGB_8888);
		try (FileOutputStream o = new FileOutputStream(f)) { b.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, o); }
		Clips c = (Clips) get(t.k, Clavier.class, "clips");
		c.add(f, "image/png");
		c.clear();
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.HOURS);
		t.k.onFinishInputView(true);
		Assert.assertEquals(0, Clips.pictures(t.k).list().length);
	}

	@Test
	public void spaceInAFieldThatAlsoTakesAName() throws Exception {
		t.start(1170);
		t.k.i.hintText = "Nom ou e-mail";
		field(TEXT, 0);
		for (String s : new String[] { "Jean", " ", "Dupont" }) t.k.value(s);
		t.eq("Jean Dupont");
	}

	@Test
	public void longCopiedTextIsDrawnQuickly() throws Exception {
		t.start(1170);
		StringBuilder b = new StringBuilder();
		while (b.length() < 5000) b.append("lorem ipsum ");
		copy(b.toString());
		field(TEXT, 0);
		long at = System.nanoTime();
		t.shot(t.fr, "audit");
		long ms = (System.nanoTime() - at) / 1000000;
		Assert.assertTrue("one frame took " + ms + " ms for 5000 characters", ms < 300);
	}

	@Test
	public void questionsAskedToTheApplicationForOneLetter() throws Exception {
		t.start(1170);
		final int[] n = { 0 };
		t.k.f = new KeyboardTest.Fake(new View(t.k)) {
			public CharSequence getTextBeforeCursor(int a, int b) { n[0]++; return super.getTextBeforeCursor(a, b); }
			public int getCursorCapsMode(int m) { n[0]++; return super.getCursorCapsMode(m); }
			public ExtractedText getExtractedText(ExtractedTextRequest q, int f) { n[0]++; return super.getExtractedText(q, f); }
		};
		t.k.value("a");
		t.k.onUpdateSelection(0, 0, 1, 1, -1, -1);
		Assert.assertTrue(n[0] + " blocking questions for one letter", n[0] <= 4);
	}

	@Test
	public void keyDuringDictationKeepsTheWordsHeard() throws Exception {
		t.start(1170);
		t.k.heard("bonjour tout le monde", false);
		t.k.value(",");
		Assert.assertTrue(t.k.f.e.toString(), t.k.f.e.toString().startsWith("bonjour tout le monde"));
	}

	@Test
	public void lateErrorDoesNotListenAgain() throws Exception {
		t.start(1170);
		Dictee d = (Dictee) get(t.k, Clavier.class, "dictee");
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Dictee.PERMISSION);
		Shadows.shadowOf(t.k.getPackageManager()).addServiceIfNotPresent(new ComponentName("x", "x.R"));
		Shadows.shadowOf(t.k.getPackageManager()).addIntentFilterForService(new ComponentName("x", "x.R"), new IntentFilter("android.speech.RecognitionService"));
		java.lang.reflect.Field e = Dictee.class.getDeclaredField("engine");
		e.setAccessible(true);
		e.set(d, Dictee.LOCAL);
		d.stop();
		t.k.onFinishInputView(true);
		d.onError(12);
		Assert.assertFalse("the microphone starts with the keyboard closed", d.on());
	}

	@Test
	public void keylayoutWithoutLayoutIsRefused() throws Exception {
		t.start(1170);
		try { Store.importLayout(t.k, "", "<keyboard name=\"x\"><modifierMap id=\"a\"/></keyboard>".getBytes("UTF-8")); }
		catch (IOException e) { return; }
		Assert.fail("accepted");
	}

	@Test
	public void deepJsonIsRefused() throws Exception {
		t.start(1170);
		StringBuilder b = new StringBuilder("{\"a\":");
		for (int i = 0; i < 200000; i++) b.append('[');
		try { Store.importLayout(t.k, "", b.toString().getBytes("UTF-8")); }
		catch (IOException e) { return; } catch (org.json.JSONException e) { return; }
		Assert.fail("accepted");
	}

	@Test
	public void twoImportedLayoutsKeepTheirFiles() throws Exception {
		t.start(1170);
		String s = "\",\"rows\":{},\"dead\":{}}";
		String a = Store.importLayout(t.k, "", ("{\"name\":\"Русская" + s).getBytes("UTF-8")),
			b = Store.importLayout(t.k, "", ("{\"name\":\"Ελληνικά" + s).getBytes("UTF-8"));
		Assert.assertNotEquals(a, b);
	}

	@Test
	public void hugeLearnedMemoryStartsQuickly() throws Exception {
		t.start(1170);
		ergopti.dictionary.Letters l = new ergopti.dictionary.Letters(Store.asset(t.k, "words/charset.txt"));
		ergopti.dictionary.UserWords u = new ergopti.dictionary.UserWords(l, new ergopti.dictionary.Rules(Store.asset(t.k, "words/context.toml")));
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < 9000; i++) {
			String w = "w";
			for (int k = i; k > 0; k /= 26) w += (char) ('a' + k % 26);
			b.append("1\t20000\t").append(i < 3000 ? w : "mot " + w).append('\n');
		}
		u.load(b.toString());
		long at = System.nanoTime();
		u.learn(new ergopti.dictionary.Context("", "mot", ""), "bonjour");
		long ms = (System.nanoTime() - at) / 1000000;
		Assert.assertTrue("the first word learned took " + ms + " ms", ms < 30);
	}

	@Test
	public void screenshotStillBeingWritten() throws Exception {
		t.start(1170);
		Captures c = (Captures) get(t.k, Clavier.class, "captures");
		Uri u = Uri.parse("content://media/external/images/media/7");
		Shadows.shadowOf(t.k.getContentResolver()).registerInputStreamSupplier(u, () -> { throw new IllegalStateException("Only owner is able to interact with pending item"); });
		java.lang.reflect.Method m = Captures.class.getDeclaredMethod("thumb", ContentResolver.class, Uri.class);
		m.setAccessible(true);
		try { Assert.assertNull(m.invoke(c, t.k.getContentResolver(), u)); }
		catch (java.lang.reflect.InvocationTargetException e) { Assert.fail("uncaught on the captures thread: " + e.getCause()); }
	}

	@Test
	public void readingWithoutAnyVoiceEngineSaysSoEachTime() throws Exception {
		t.start(1170);
		final List<String> said = new ArrayList<String>();
		Lecture l = new Lecture(t.k, new Lecture.Host() { public void said(String m) { said.add(m); } });
		// TextToSpeech tells the failure from its constructor when no engine is installed.
		l.onInit(android.speech.tts.TextToSpeech.ERROR);
		java.lang.reflect.Field f = Lecture.class.getDeclaredField("t");
		f.setAccessible(true);
		f.set(l, new android.speech.tts.TextToSpeech(t.k, null));
		f = Lecture.class.getDeclaredField("engine");
		f.setAccessible(true);
		f.set(l, "");
		int before = said.size();
		l.toggle("bonjour");
		Assert.assertTrue("silent the second time", said.size() > before);
	}

	@Test
	public void tallBackgroundIsReduced() throws Exception {
		t.start(1170);
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(1080, 30000, android.graphics.Bitmap.Config.ARGB_8888);
		try (FileOutputStream o = new FileOutputStream(Fond.file(t.k))) { b.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, o); }
		b.recycle();
		Fond f = new Fond(t.k);
		Store.prefs(t.k).edit().putString("back", "image").putLong("backAt", 5).commit();
		f.refresh(0);
		android.graphics.Bitmap s = (android.graphics.Bitmap) get(f, Fond.class, "still");
		// Android refuses to draw a bitmap above 100 MB: « Canvas: trying to draw too large bitmap ».
		Assert.assertTrue(s.getByteCount() + " bytes", s.getByteCount() < 100 << 20);
	}

	@Test
	public void wordOfManyEmojisKeepsWholeCharacters() throws Exception {
		t.start(1170);
		StringBuilder b = new StringBuilder("a");
		for (int i = 0; i < 60; i++) b.append("\ud83d\ude00");
		// An odd number of characters after the last emoji puts the 80th in the middle of a pair.
		b.append("!");
		t.k.f.e.append(b);
		Selection.setSelection(t.k.f.e, b.length());
		t.k.word();
		String s = t.k.f.e.toString();
		Assert.assertFalse("half a character is left at " + s.length(), Character.isHighSurrogate(s.charAt(s.length() - 1)));
	}

	@Test
	public void addressUnderTheCursorIsNotLearned() throws Exception {
		t.start(1170);
		t.k.f.e.append("bob@example.org");
		Selection.setSelection(t.k.f.e, 15);
		t.k.onUpdateSelection(0, 0, 15, 15, -1, -1);
		t.k.onFinishInputView(true);
		Assert.assertEquals("[]", Mails.known(Store.prefs(t.k)).toString());
	}

	@Test
	public void dictationInAPassword() throws Exception {
		t.start(1170);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Dictee.PERMISSION);
		Shadows.shadowOf(t.k.getPackageManager()).addServiceIfNotPresent(new ComponentName("x", "x.R"));
		Shadows.shadowOf(t.k.getPackageManager()).addIntentFilterForService(new ComponentName("x", "x.R"), new IntentFilter("android.speech.RecognitionService"));
		field(PASS, 0);
		t.k.voice();
		Assert.assertFalse("the dictation listens in a password field", ((Dictee) get(t.k, Clavier.class, "dictee")).on());
	}

	@Test
	public void copiesHaveALimit() throws Exception {
		t.start(1170);
		char[] big = new char[99990];
		Arrays.fill(big, 'x');
		String base = new String(big);
		long worst = 0;
		for (int i = 0; i < 100; i++) {
			long at = System.nanoTime();
			copy(base + i);
			worst = (System.nanoTime() - at) / 1000000;
		}
		long size = Clips.file(t.k).length();
		System.out.println("AUDIT 100 copies: " + size + " bytes, the last one took " + worst + " ms on the main thread");
		Assert.assertTrue(size + " bytes", size < 5 << 20);
	}

	@Test
	public void corruptedClipsKeepTheScreenshots() throws Exception {
		t.start(1170);
		Clips.pictures(t.k).mkdirs();
		Store.write(new File(Clips.pictures(t.k), "capture-1.png"), "x");
		Store.write(Clips.file(t.k), "[[1,1,\"\",\"\",\"\",\"capture-1.png\"");
		new Clips(t.k, t.k);
		Assert.assertTrue("an unreadable list deletes the pinned screenshots", new File(Clips.pictures(t.k), "capture-1.png").exists());
	}

	@Test
	public void expiredCopiesLeaveTheDisk() throws Exception {
		t.start(1170);
		Store.write(Clips.file(t.k), "[]");
		copy("old text");
		Clips c = (Clips) get(t.k, Clavier.class, "clips");
		c.all.get(0).at -= 40L * 86400000;
		c.save();
		Assert.assertFalse(clips().contains("old text")); // save() does forget it
		copy("other");
		c.all.get(0).at -= 40L * 86400000;
		t.k.onFinishInputView(true);
		field(TEXT, 0);
		t.k.clips();
		Assert.assertEquals("a text past its limit is still listed", 0, c.all.size());
	}

	@Test
	public void readingStopsWithTheKeyboard() throws Exception {
		t.start(1170);
		t.k.f.e.append("un texte");
		Selection.setSelection(t.k.f.e, 8);
		t.k.speak();
		Object l = get(t.k, Clavier.class, "lecture");
		t.k.onFinishInputView(true);
		Assert.assertNull("the reading engine still holds the text", get(l, Lecture.class, "waiting"));
	}
}
```

## Second look: `SecondLookTest.java`

```java
package keyboard;

import android.content.*;
import android.net.Uri;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/**
 * The evidence of the second look, at the search of GIFs, the digits and the full bar, one test per flaw. Each asserts the
 * right behavior, so each fails on the commit looked at; README.md says how to run them. No suite runs this file.
 */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class SecondLookTest {

	final KeyboardTest t = new KeyboardTest();
	static final int TEXT = InputType.TYPE_CLASS_TEXT, PASS = TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;

	@Before
	public void up() { t.french(); }


	void field(int type, int options) {
		t.k.i.inputType = type;
		t.k.i.imeOptions = options;
		t.k.onStartInput(t.k.i, false);
		t.k.onStartInputView(t.k.i, false);
		t.lay();
	}

	Object get(Object o, Class<?> c, String n) throws Exception {
		java.lang.reflect.Field f = c.getDeclaredField(n);
		f.setAccessible(true);
		return f.get(o);
	}


	final List<String> asked = Collections.synchronizedList(new ArrayList<String>());
	static final String FOUND = "{\"data\":{\"memes\":[{\"name\":\"one\",\"url\":\"https://i.example/one.png\",\"width\":300}]}}";

	void web(final Web.Net pictures) {
		Store.prefs(t.k).edit().putBoolean(Web.ON, true).putString(Web.KEY + "giphy", "k").putString(Web.SOURCE, "GIPHY").commit();
		Web.net = new Web.Net() {
			public byte[] read(String a, int most) throws IOException {
				asked.add(a);
				return a.contains("i.example") ? pictures.read(a, most) : FOUND.getBytes("UTF-8");
			}
		};
	}

	void settle() throws Exception {
		for (int i = 0; i < 12; i++) { Thread.sleep(40); ShadowLooper.idleMainLooper(500, java.util.concurrent.TimeUnit.MILLISECONDS); t.lay(); }
	}

	static byte[] png() {
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(8, 8, android.graphics.Bitmap.Config.ARGB_8888);
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, o);
		return o.toByteArray();
	}

	void write(String s) {
		t.k.f.e.replace(0, t.k.f.e.length(), s);
		Selection.setSelection(t.k.f.e, s.length());
	}

	void take(Gifs g) throws Exception {
		java.lang.reflect.Method m = Gifs.class.getDeclaredMethod("take", Web.Item.class);
		m.setAccessible(true);
		m.invoke(g, new Web.Item("one", "https://i.example/one.png", "https://i.example/full.png"));
	}

	@Test
	public void privateWordsAreNotSentWhenThePageOpens() throws Exception {
		t.start(1170);
		web((a, n) -> png());
		field(TEXT, EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
		write("my private illness");
		t.k.tool(9);
		settle();
		Assert.assertFalse(asked.toString(), asked.toString().contains("illness"));
	}

	@Test
	public void pictureTakenGoesToTheFieldThatAskedForIt() throws Exception {
		t.start(1170);
		final java.util.concurrent.CountDownLatch slow = new java.util.concurrent.CountDownLatch(1);
		web((a, n) -> {
			if (a.contains("full")) for (boolean open = false; !open; ) try { slow.await(); open = true; } catch (InterruptedException e) { }
			return png();
		});
		field(TEXT, 0);
		t.k.tool(9);
		settle();
		take((Gifs) t.fr.getChildAt(2));
		Thread.sleep(100);
		t.k.onFinishInputView(true);
		t.k.onFinishInput();
		t.k.i.contentMimeTypes = new String[] { "image/*" };
		field(TEXT, 0); // Another application.
		KeyboardTest.sent = null;
		slow.countDown();
		settle();
		Assert.assertNull("the picture went to another field", KeyboardTest.sent);
	}

	@Test
	public void pictureThatDoesNotComeSaysSo() throws Exception {
		t.start(1170);
		web((a, n) -> { if (a.contains("full")) throw new IOException("offline"); return png(); });
		field(TEXT, 0);
		t.k.tool(9);
		settle();
		Gifs g = (Gifs) t.fr.getChildAt(2);
		take(g);
		settle();
		android.widget.TextView state = (android.widget.TextView) get(g, Gifs.class, "state");
		Assert.assertFalse("a tap on the picture did nothing and said nothing", state.getText().toString().isEmpty() && t.v.tips.isEmpty());
	}

	@Test
	public void pictureCutShortIsAskedAgain() throws Exception {
		t.start(1170);
		web((a, n) -> png());
		File f = new File(new File(t.k.getCacheDir(), "web"), Integer.toHexString("https://i.example/one.png".hashCode()) + "-" + "https://i.example/one.png".length());
		f.getParentFile().mkdirs();
		Store.write(f, "half"); // The process was killed, or the disk was full, while it was written.
		Assert.assertArrayEquals(png(), Web.picture(t.k, "https://i.example/one.png"));
	}

	@Test
	public void enterAsksOnce() throws Exception {
		t.start(1170);
		web((a, n) -> png());
		field(TEXT, 0);
		write("chat");
		t.k.tool(9);
		settle();
		int before = asked.size();
		((Gifs) t.fr.getChildAt(2)).entered();
		settle();
		int n = 0;
		for (String a : asked.subList(before, asked.size())) if (a.contains("giphy.com")) n++;
		Assert.assertEquals(1, n);
	}

	@Test
	public void deepAnswerIsRefused() throws Exception {
		StringBuilder b = new StringBuilder("{\"data\":[");
		for (int i = 0; i < 200000; i++) b.append("{\"a\":");
		try { Web.parse(b.toString()); } catch (IOException e) { return; }
		Assert.fail("accepted");
	}

	@Test
	public void hotstringInAFieldOfDigits() throws Exception {
		t.start(1170);
		Store.prefs(t.k).edit().putString("mine", "06 = 06 11 22 33 44\n").commit();
		ShadowLooper.idleMainLooper();
		field(InputType.TYPE_CLASS_PHONE, 0);
		t.k.value("06");
		t.k.enter();
		Assert.assertEquals("06", t.k.f.e.toString());
	}

	@Test
	public void questionsAskedToTheApplicationForOneLetter() throws Exception {
		t.start(1170);
		final int[] n = { 0 };
		t.k.f = new KeyboardTest.Fake(new View(t.k)) {
			public CharSequence getTextBeforeCursor(int a, int b) { n[0]++; return super.getTextBeforeCursor(a, b); }
			public CharSequence getTextAfterCursor(int a, int b) { n[0]++; return super.getTextAfterCursor(a, b); }
			public CharSequence getSelectedText(int f) { n[0]++; return super.getSelectedText(f); }
			public int getCursorCapsMode(int m) { n[0]++; return super.getCursorCapsMode(m); }
			public ExtractedText getExtractedText(ExtractedTextRequest q, int f) { n[0]++; return super.getExtractedText(q, f); }
		};
		t.k.value("a");
		t.k.onUpdateSelection(0, 0, 1, 1, -1, -1);
		Assert.assertTrue(n[0] + " blocking questions for one letter", n[0] <= 4);
	}
}
```

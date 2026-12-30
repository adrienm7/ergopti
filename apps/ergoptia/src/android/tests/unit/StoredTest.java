package keyboard;

import android.content.*;
import android.text.InputType;
import android.view.*;
import ergopti.dictionary.Vocabulary;
import java.io.*;
import java.nio.channels.FileChannel;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The files the keyboard prepares or keeps on a phone that is full, and what it offers from them. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class StoredTest extends Bench {

	void quiet() {
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		settle();
		v.shift = 0;
	}

	/** Reads the dictionaries again, as a new start does. */
	Predictor read() throws Exception {
		Predictor p = new Predictor(k);
		boolean[] done = { false };
		p.load(Learned.reading(k), () -> done[0] = true);
		for (int i = 0; i < 400 && !done[0]; i++) {
			Thread.sleep(25);
			ShadowLooper.idleMainLooper();
		}
		Assert.assertTrue("the words never came", done[0]);
		return p;
	}

	File prepared() {
		return Languages.prepared(k, Languages.stored(k, "fr"));
	}

	/** The words prepared at the first start, cut, scrambled or impossible to write: they are read again, the same. */
	@Test
	public void preparedWords() throws Exception {
		start(1170);
		ready();
		List<String> want = read().suggest("je suis bonj");
		Assert.assertTrue("" + want, want.contains("bonjour"));
		byte[] whole = new byte[(int) prepared().length()];
		try (DataInputStream in = new DataInputStream(new FileInputStream(prepared()))) {
			in.readFully(whole);
		}
		byte[] scrambled = whole.clone();
		for (int i = 0; i < 64; i++) scrambled[i] ^= 0x55;
		for (byte[] bad : new byte[][] {
			{},
			{ 1, 2, 3 },
			Arrays.copyOf(whole, whole.length / 2),
			Arrays.copyOf(whole, whole.length - 1),
			scrambled,
		}) {
			try (FileOutputStream o = new FileOutputStream(prepared())) {
				o.write(bad);
			}
			Assert.assertEquals(bad.length + " bytes", want, read().suggest("je suis bonj"));
			Assert.assertEquals("made again", whole.length, prepared().length());
		}
		// The place is taken by a folder that is not empty: nothing can be written there.
		Assert.assertTrue(prepared().delete() && new File(prepared(), "full").mkdirs());
		Assert.assertEquals(want, read().suggest("je suis bonj"));
		for (String f : k.getCodeCacheDir().list()) Assert.assertFalse(f, f.endsWith(".part"));
	}

	/** Words opened from their prepared file, whose texts stay there, are written again as they were. */
	@Test
	public void preparedWordsAreWrittenAgain() throws Exception {
		start(1170);
		ready();
		try (FileInputStream in = new FileInputStream(prepared())) {
			byte[] whole = new byte[(int) prepared().length()];
			new DataInputStream(in).readFully(whole);
			ByteArrayOutputStream again = new ByteArrayOutputStream();
			new Vocabulary(in.getChannel().map(FileChannel.MapMode.READ_ONLY, 0, whole.length), Store.letters(k)).write(
				again
			);
			Assert.assertArrayEquals(whole, again.toByteArray());
		}
	}

	/** Words that could not be kept are not lost: the next time writes them. */
	@Test
	public void wordsOnAFullPhone() throws Exception {
		start(1170);
		File part = new File(k.getFilesDir(), "mots-appris.part");
		Assert.assertTrue(new File(part, "full").mkdirs());
		Learned l = new Learned(k);
		for (int i = 0; i < 3; i++) l.typed("le Zorblax");
		l.save();
		written();
		Assert.assertFalse(Learned.file(k).exists());
		Assert.assertTrue(new File(part, "full").delete() && part.delete());
		l.save();
		written();
		Assert.assertTrue(new Learned(k).known().contains("Zorblax"));
	}

	/** Nothing is learned, offered or told to the engine while the user does not want it. */
	@Test
	public void notLearning() throws Exception {
		start(1170);
		Learned l = new Learned(k);
		for (int i = 0; i < 3; i++) l.typed("le zorblax vert");
		Assert.assertFalse(l.memory().isEmpty());
		Store.prefs(k).edit().putBoolean(Learned.ON, false).commit();
		Assert.assertEquals("", l.memory());
		Assert.assertEquals("[]", l.suggest("zorb", 3).toString());
		Assert.assertEquals("[]", l.next("le ", 3).toString());
		for (int i = 0; i < 3; i++) l.typed("le quux");
		Store.prefs(k).edit().putBoolean(Learned.ON, true).commit();
		Assert.assertFalse(l.known().contains("quux"));
	}

	/** A number that was copied is offered to a field of digits, a sentence is not. */
	@Test
	public void copiedNumbers() throws Exception {
		start(1170);
		k.i.inputType = InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		Clips c = (Clips) f(k, "clips");
		c.add("rendez-vous à 12");
		k.captured();
		Assert.assertEquals("", bar());
		c.add(" 06 12 34 56 78 ");
		k.captured();
		tip("06 12 34 56 78").run();
		eq("06 12 34 56 78");
		k.captured();
		Assert.assertEquals("offered once", "", bar());
	}

	/** Leaving a field before the learned words are read neither waits for them nor writes over them. */
	@Test
	public void leftBeforeTheWordsAreRead() throws Exception {
		start(1170);
		java.lang.reflect.Field reading = Clavier.class.getDeclaredField("learnedWords");
		reading.setAccessible(true);
		Object read = reading.get(k);
		reading.set(
			k,
			new java.util.concurrent.FutureTask<Learned>(() -> null) {
				@Override
				public Learned get() {
					throw new AssertionError("waited for the learned words");
				}
			}
		);
		try {
			k.onFinishInputView(true);
			k.onFinishInput();
		} finally {
			reading.set(k, read);
		}
		Assert.assertEquals("the field is left", "", k.app());
	}

	/** With a physical keyboard alone the view never opens: leaving the field saves what was learned. */
	@Test
	public void savedWithoutTheView() throws Exception {
		start(1170);
		ready();
		((java.util.concurrent.Future<Learned>) f(k, "learnedWords")).get().keep("zorblax");
		k.onFinishInput();
		written();
		Assert.assertTrue(Store.text(Learned.file(k)).contains("zorblax"));
	}

	/** The lesson of a hotstring leaves with a tap. */
	@Test
	public void lessonLeft() throws Exception {
		start(1170);
		ready();
		quiet();
		Store.prefs(k).edit().putBoolean(Lessons.ON, true).commit();
		settle();
		write("bonjour ");
		String lesson = v.tips.get(0).label;
		Assert.assertTrue(lesson, lesson.contains("→ bonjour"));
		v.tips.get(0).run();
		Assert.assertFalse(bar(), bar().contains(lesson));
		eq("bonjour ");
	}

	/** A physical keyboard: Space writes one whatever the layout says of it, and capitals leave the dead keys. */
	@Test
	public void physicalSpace() throws Exception {
		start(1170);
		quiet();
		Store.prefs(k)
			.edit()
			.putString("own_ergopti", "{\"Space\":[null,null,null,null],\"KeyJ\":[null,null,null,null]}")
			.commit();
		settle();
		Assert.assertTrue(k.onKeyDown(62, new KeyEvent(0, 0, 0, 62, 0, 0, 1, 57)));
		Assert.assertTrue(k.onKeyDown(38, new KeyEvent(0, 0, 0, 38, 0, 0, 1, 36)));
		eq(" ");
		Layout l = (Layout) g("layout");
		String dead = null;
		for (String key : l.rows.keySet()) if (dead == null && Layout.isDead(l.at(key, 0))) dead = key;
		java.lang.reflect.Field scan = Places.class.getDeclaredField("NAMES");
		scan.setAccessible(true);
		int code = Arrays.asList((String[]) scan.get(null)).indexOf(dead);
		k.onKeyDown(1, new KeyEvent(0, 0, 0, 1, 0, KeyEvent.META_CAPS_LOCK_ON, 1, code));
		Assert.assertEquals(l.at(dead, 0).substring(1), v.dead);
	}

	/** Android 14 asks for some photos or all of them; the versions before know one right only. */
	@Test
	@Config(sdk = 26)
	public void askedBefore14() {
		Assert.assertEquals("[" + Captures.PERMISSION + "]", Arrays.toString(Captures.asked()));
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putBoolean("captures", false).commit();
		Assert.assertFalse(Captures.allowed(RuntimeEnvironment.getApplication()));
	}

	/** The switch of the screenshots says what is: wanted but refused by Android, it is off, and turning it on asks. */
	@Test
	public void capturesAsk() {
		android.app.Application app = RuntimeEnvironment.getApplication();
		org.robolectric.shadows.ShadowApplication rights = org.robolectric.Shadows.shadowOf(app);
		for (Boolean stored : new Boolean[] { null, true, false }) {
			rights.denyPermissions(Captures.PERMISSION);
			android.content.SharedPreferences.Editor e = Store.prefs(app).edit().clear();
			if (stored != null) e.putBoolean("captures", stored);
			e.commit();
			Reglages a = org.robolectric.Robolectric.buildActivity(Reglages.class).setup().get();
			a.show(Reglages.CLIPS);
			android.widget.Switch s = capture(a);
			Assert.assertFalse("stored " + stored, s.isChecked());
			s.toggle();
			Assert.assertTrue(Store.prefs(app).getBoolean("captures", false));
			ShadowActivity.PermissionsRequest request = org.robolectric.Shadows.shadowOf(a).getLastRequestedPermission();
			String[] asked = request.requestedPermissions;
			Assert.assertEquals("stored " + stored, Captures.PERMISSION, asked[0]);

			a.onRequestPermissionsResult(request.requestCode, new String[0], new int[0]);
			Assert.assertFalse("no answer", capture(a).isChecked());
			rights.grantPermissions(Captures.PERMISSION);
			a.onRequestPermissionsResult(request.requestCode, asked, new int[] { 0 });
			Assert.assertTrue("allowed", capture(a).isChecked());
			capture(a).toggle();
			Assert.assertFalse("turned off", Store.prefs(app).getBoolean("captures", true));
			Assert.assertFalse(capture(a).isChecked());
		}
	}

	private static android.widget.Switch capture(Reglages a) {
		java.util.ArrayList<View> found = new java.util.ArrayList<View>();
		a.getWindow()
			.getDecorView()
			.findViewsWithText(found, "Proposer la dernière capture", View.FIND_VIEWS_WITH_CONTENT_DESCRIPTION);
		for (View v : found) if (v instanceof android.widget.Switch) return (android.widget.Switch) v;
		throw new AssertionError("no switch");
	}
}

package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.text.InputType;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.ExtractedText;
import android.view.inputmethod.ExtractedTextRequest;
import java.io.*;
import java.nio.file.Files;
import java.util.*;
import java.util.zip.GZIPOutputStream;
import org.json.JSONObject;
import org.junit.*;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;

/** The files of the keyboard, its settings and its history, when they hold less, more or something else than expected. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class FilesLimitsTest extends Bench {

	private final Context c = org.robolectric.RuntimeEnvironment.getApplication();

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	// ----- The words that were downloaded -----

	private File packed(String name, byte[] all) throws IOException {
		File f = new File(c.getFilesDir(), name);
		OutputStream zip = new GZIPOutputStream(new FileOutputStream(f));
		zip.write(all);
		zip.close();
		return f;
	}

	private String refusal(byte[] all) throws IOException {
		try {
			Languages.read(packed("words.gz", all));
			return null;
		} catch (IOException e) {
			return e.getMessage();
		}
	}

	@Test
	public void aFileOfWordsIsWholeOrRefused() throws Exception {
		byte[][] r = Languages.read(packed("words.gz", "3\nabcde".getBytes("UTF-8")));
		Assert.assertEquals("abc", new String(r[0], "UTF-8"));
		Assert.assertEquals("de", new String(r[1], "UTF-8"));
		Assert.assertEquals("cut short", refusal("9\nabc".getBytes("UTF-8")));
		Assert.assertEquals(
			"a list that ends with its words",
			0,
			Languages.read(packed("words.gz", "3\nabc".getBytes("UTF-8")))[1].length
		);
		Assert.assertEquals("cut short", refusal("-3\nabc".getBytes("UTF-8")));
		for (String no : new String[] { "abc", "" })
			Assert.assertThrows("it ends before its length", java.io.EOFException.class, () ->
				Languages.read(packed("words.gz", no.getBytes("UTF-8")))
			);
		Assert.assertEquals("no length", refusal("abc\n".getBytes("UTF-8")));
		Assert.assertEquals("no length", refusal("1234567890123\n".getBytes("UTF-8")));
		Assert.assertEquals("a small file may unpack to fill the phone", "too large", refusal(new byte[(16 << 20) + 1]));
	}

	@Test
	public void onlyTheFilesOfALanguageAreItsOwn() throws Exception {
		File other = new File(c.getFilesDir(), "words-de-abc.other"),
			held = new File(c.getFilesDir(), "words-it-abc.gz");
		VaultTest.stuck(held);
		Assert.assertTrue(other.createNewFile());
		Assert.assertNull(Languages.stored(c, "de"));
		Languages.list = "nothing here";
		// A language nobody chose leaves the phone; one that cannot be deleted stops nothing.
		Files.write(new File(c.getFilesDir(), "words-de-abc.gz").toPath(), new byte[1]);
		Languages.sync(c);
		Assert.assertNull(Languages.stored(c, "de"));
		Assert.assertTrue(other.exists() && held.exists());
		try {
			Languages.place("xx");
			Assert.fail("no such language");
		} catch (IllegalArgumentException e) {
			Assert.assertEquals("xx", e.getMessage());
		}
	}

	@Test
	public void whatIsSaidOfALanguage() throws Exception {
		prefs()
			.edit()
			.putBoolean(Predictor.LANGUAGE + "de", true)
			.commit();
		Languages.list = "nothing here";
		Assert.assertEquals("Cette version d’essai n’a pas ces mots", Languages.status(c, "de"));
		words(c, "de");
		Assert.assertEquals("", Languages.status(c, "de"));
		Assert.assertEquals("not chosen", "", Languages.status(c, "it"));
		// The file the app says it carries is not there.
		StringBuilder zeros = new StringBuilder();
		for (int i = 0; i < 64; i++) zeros.append('0');
		Languages.list = "asset:words/\nes\tnone.gz\t10\t" + zeros;
		prefs()
			.edit()
			.putBoolean(Predictor.LANGUAGE + "es", true)
			.commit();
		Languages.sync(c);
		came();
		Assert.assertEquals("Mots en attente du réseau", Languages.status(c, "es"));
	}

	/** A name taken by something else on the phone: said to the user, tried again, and nothing half written is left. */
	@Test
	public void aDownloadThatCannotTakeItsPlace() throws Exception {
		final byte[] b = { 1, 2, 3 };
		String hex = Downloads.hex(java.security.MessageDigest.getInstance("SHA-256").digest(b));
		Languages.list = "https://example.org/\nes\tes.gz\t3\t" + hex;
		Web.net = (address, most) -> b;
		VaultTest.stuck(new File(c.getFilesDir(), "words-es-" + hex.substring(0, 16) + ".gz"));
		prefs()
			.edit()
			.putBoolean(Predictor.LANGUAGE + "es", true)
			.commit();
		Languages.sync(c);
		came();
		Assert.assertEquals("Plus de place pour les mots : nouvel essai bientôt", Languages.status(c, "es"));
		VaultTest.stuck(new File(c.getFilesDir(), "words.part"));
		Languages.FILES.waiting.clear();
		Languages.sync(c);
		came();
		Assert.assertEquals("Plus de place pour les mots : nouvel essai bientôt", Languages.status(c, "es"));
	}

	// ----- The copies -----

	private static String read(String json) throws IOException {
		StringBuilder b = new StringBuilder();
		for (Clips.Clip k : ClipFile.read(new ByteArrayInputStream(json.getBytes("UTF-8"))))
			b.append(k.text).append(k.rank).append(';');
		return b.toString();
	}

	@Test
	public void copiesOfAnotherVersion() throws Exception {
		Assert.assertEquals("a0;", read("[[1,0,\"a\"]]"));
		Assert.assertEquals(
			"later versions may add to a line",
			"a7;",
			read("[[1,0,\"a\",\"\",\"\",\"\",\"\",\"\",\"\",7,\"more\",{\"x\":1}]]")
		);
		for (String s : new String[] { "{}", "[1]", "[[\"x\",0,\"a\"]]", "[[1,0,\"a\"", "" })
			try {
				read(s);
				Assert.fail(s);
			} catch (IOException e) {
				Assert.assertFalse("it would quote what was copied", ("" + e.getMessage()).contains("\"a\""));
			}
	}

	// ----- The backup and the settings -----

	@Test
	public void aBackupTakesTheLayoutsAlone() throws Exception {
		Files.write(new File(OwnLayouts.folder(c), "own-x.json").toPath(), "{\"name\":\"X\"}".getBytes("UTF-8"));
		Files.write(new File(OwnLayouts.folder(c), "own-x.json.part").toPath(), "{".getBytes("UTF-8"));
		JSONObject o = new JSONObject(Backup.write(c)).getJSONObject("layouts");
		Assert.assertEquals(1, o.length());
		Assert.assertEquals("X", o.getJSONObject("own-x").getString("name"));
	}

	@Test
	public void whatASettingMayHold() {
		for (Object v : new Object[] { Dictee.LOCAL, Dictee.SYSTEM, "org.voice/.Ear" })
			Assert.assertTrue("" + v, Known.takes("dictation", v));
		for (Object v : new Object[] { "", "/Ear", "none", 3, true })
			Assert.assertFalse("" + v, Known.takes("dictation", v));
		Assert.assertTrue(Known.takes(EmojiUses.TONES, "👍 1;👋 2"));
		Assert.assertTrue(Known.takes(EmojiUses.TONES, ""));
		Assert.assertTrue(Known.takes(EmojiUses.TONES, ";"));
		for (Object v : new Object[] { "👍", "👍 1 2", 3 }) Assert.assertFalse("" + v, Known.takes(EmojiUses.TONES, v));
		Assert.assertTrue(Known.takes(PerApp.key("org.mail", PerApp.HOT), "off"));
		Assert.assertFalse(Known.takes(PerApp.key("org.mail", PerApp.HOT), "on"));
		Assert.assertFalse("no such choice", Known.takes(PerApp.key("org.mail", ".other"), "off"));
		Assert.assertFalse("no such setting", Known.takes("other", "off"));
	}

	@Test
	public void theCountsOfASetting() {
		String name = HeldUses.COUNTS;
		Assert.assertTrue(Known.takes(name, "a 3\n« 12\n"));
		Assert.assertTrue(Known.takes(name, ""));
		for (Object v : new Object[] { "a", "a 3", "a 1234\n", 3 }) Assert.assertFalse(name + v, Known.takes(name, v));
	}

	@Test
	public void whatChanges() {
		// The page of the settings has read what each of them is called.
		page().show(Reglages.SUGGESTIONS);
		Map<String, Object> before = new HashMap<String, Object>(),
			after = new HashMap<String, Object>();
		before.put("caps", true);
		after.put("caps", false);
		after.put("unknown", 1);
		before.put("undo", true);
		after.put("undo", true);
		before.put("last", "a");
		after.put("last", "b");
		// A value this version has no name for is said as it is.
		before.put(Clavier.CORRECT, Clavier.CORRECTS[0]);
		after.put(Clavier.CORRECT, "tomorrow");
		String said = Changes.between(before, after).toString();
		Assert.assertTrue(said, said.contains("oui → non"));
		Assert.assertTrue(said, said.contains("→ tomorrow"));
		Assert.assertTrue(said, said.contains("Autres réglages : 1 changement"));
		Assert.assertEquals(said, 3, Changes.between(before, after).size());
		// Never chosen, and chosen as it already was: nothing changes for the user.
		after.clear();
		after.put("caps", Shared.Defaults.CAPS);
		Assert.assertEquals("[]", Changes.between(new HashMap<String, Object>(), after).toString());
	}

	/** The settings of a screen on its side are the others, but for its sizes. */
	@Test
	public void theSettingsOfAScreenOnItsSide() {
		SharedPreferences p = prefs();
		p.edit()
			.putBoolean(Lying.APART, true)
			.putString("s", "x")
			.putStringSet("set", Collections.singleton("y"))
			.putLong("l", 5)
			.putFloat("f", .5f)
			.commit();
		SharedPreferences s = Lying.of(p, true, false);
		Assert.assertNotSame(p, s);
		Assert.assertEquals(p.getAll(), s.getAll());
		Assert.assertEquals("x", s.getString("s", ""));
		Assert.assertEquals(Collections.singleton("y"), s.getStringSet("set", null));
		Assert.assertEquals(5, s.getLong("l", 0));
		Assert.assertEquals(.5f, s.getFloat("f", 0), 0);
		Assert.assertTrue(s.contains("s"));
		final List<String> told = new ArrayList<String>();
		SharedPreferences.OnSharedPreferenceChangeListener l = (x, key) -> told.add(key);
		s.registerOnSharedPreferenceChangeListener(l);
		s.edit().putString("s", "z").commit();
		s.unregisterOnSharedPreferenceChangeListener(l);
		s.edit().putString("s", "a").commit();
		Assert.assertEquals("[s]", told.toString());
		Assert.assertEquals("a", p.getString("s", ""));
	}

	@Test
	public void whatTheStoreKnows() throws Exception {
		try {
			Store.family(c, "none");
			Assert.fail("no such family");
		} catch (IllegalArgumentException e) {
			Assert.assertEquals("family none", e.getMessage());
		}
		Hotstrings h = new Hotstrings();
		Store.read(h, "\na\\tb\tc\\nd\t0\t3\n");
		Assert.assertEquals(1, h.all.size());
		Assert.assertEquals("a\tb", h.all.get(0).trigger);
		Assert.assertEquals("c\nd", h.all.get(0).output);
		prefs().edit().putString("mine", "= no\n  = no\nno =\nno =  \nbj = bonjour\n").commit();
		Map<String, String> own = new HashMap<String, String>();
		for (Hotstrings.Entry e : Store.hotstrings(c, Store.families(c, null)).all)
			if (e.priority == 50) own.put(e.trigger, e.output);
		Assert.assertEquals("{bj=bonjour}", own.toString());
	}

	// ----- What Undo goes back to -----

	/** A field that tells what it wants of its text. */
	private final class Odd extends Fake {

		private final ExtractedText told;

		Odd(ExtractedText told) {
			super(new View(c));
			this.told = told;
		}

		@Override
		public ExtractedText getExtractedText(ExtractedTextRequest r, int flags) {
			return told;
		}
	}

	private static ExtractedText told(CharSequence text, int start, int partial, int cursor) {
		ExtractedText t = new ExtractedText();
		t.text = text;
		t.startOffset = start;
		t.partialStartOffset = partial;
		t.selectionStart = t.selectionEnd = cursor;
		return t;
	}

	/** A text known in part is never put back: the rest would be lost. */
	@Test
	public void aTextKnownInPartIsNotPutBack() {
		char[] page = new char[200000];
		for (ExtractedText t : new ExtractedText[] {
			null,
			told(null, 0, -1, 0),
			told("abc", 5, -1, 0),
			told("abc", 0, 0, 0),
			told("abc", 0, -1, -1),
			told(new String(page), 0, -1, 0),
		}) {
			History h = new History();
			h.before(new Odd(t), History.OTHER, 1000);
			Fake f = new Fake(new View(c));
			f.commitText("new", 1);
			Assert.assertFalse(h.undo(f));
			Assert.assertEquals("new", f.e.toString());
			// Nor does a field that tells little lose what stands in it.
			h.before(f, History.OTHER, 5000);
			Assert.assertFalse(h.undo(new Odd(t)));
		}
		History h = new History();
		h.before(new Odd(told("old", 0, -1, 0)), History.OTHER, 1000);
		Fake f = new Fake(new View(c));
		f.commitText("new", 1);
		Assert.assertTrue(h.undo(f));
		Assert.assertEquals("old", f.e.toString());
	}

	/** Two emojis that share a half are two emojis: none is cut. */
	@Test
	public void anEmojiIsPutBackWhole() {
		for (String[] s : new String[][] {
			{ "a😀b", "a😁b" },
			{ "a\ud83d\ude00", "a\ud83c\ude00" },
			{ "x", "xx" },
			{ "", "a" },
		}) {
			final List<String> written = new ArrayList<String>();
			Fake f = new Fake(new View(c)) {
				@Override
				public boolean commitText(CharSequence t, int at) {
					written.add(t.toString());
					return super.commitText(t, at);
				}
			};
			History h = new History();
			f.commitText(s[0], 1);
			h.before(f, History.OTHER, 1000);
			f.e.replace(0, f.e.length(), s[1]);
			android.text.Selection.setSelection(f.e, s[1].length());
			written.clear();
			Assert.assertTrue(h.undo(f));
			Assert.assertEquals(s[0], f.e.toString());
			String w = written.get(0);
			Assert.assertFalse(
				s[0],
				!w.isEmpty() && (Character.isLowSurrogate(w.charAt(0)) || Character.isHighSurrogate(w.charAt(w.length() - 1)))
			);
			Assert.assertTrue(h.redo(f));
			Assert.assertEquals(s[1], f.e.toString());
		}
	}

	// ----- What was heard -----

	private Speech heardIn(int type) {
		EditorInfo a = new EditorInfo();
		a.inputType = type;
		Speech s = new Speech(c);
		s.field(a);
		return s;
	}

	@Test
	public void whatWasHeardAtTheEnds() {
		Speech s = heardIn(InputType.TYPE_CLASS_TEXT);
		s.begins("", 2, "fr-FR");
		Assert.assertEquals("BONJOUR", s.text("bonjour"));
		Assert.assertEquals("", s.text(""));
		Assert.assertEquals(
			"a new line in a field of one line is a space, and alone it is nothing",
			"",
			s.text("à la ligne")
		);
		s.begins("Fini.", 0, "fr-FR");
		Assert.assertEquals(" Et", s.text("et"));
		prefs().edit().putBoolean("caps", false).commit();
		s.begins("Fini.", 0, "fr-FR");
		Assert.assertEquals(" et", s.text("et"));
		Assert.assertEquals("nothing was said", "", s.ends("", "x"));
		Assert.assertEquals(0, s.takesBack("Fini."));
		s.begins("", 0, "fr-FR");
		Assert.assertEquals("oui ", s.ends("oui", "non"));
		Assert.assertEquals("oui", s.ends("oui", ""));
		Assert.assertEquals("oui", s.ends("oui", ", non"));
		Assert.assertEquals("the cursor is elsewhere", 0, s.takesBack("autre"));
		Assert.assertEquals(3, s.takesBack("dit oui"));
		for (int i = 0; i < 200; i++) s.ends("mot", "");
		int n = 0;
		while (s.takesBack("mot") > 0) n++;
		Assert.assertTrue("" + n, n > 1 && n < 200);
		s = heardIn(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE);
		s.begins("a", 0, "fr-FR");
		Assert.assertEquals("\n", s.text("à la ligne"));
		s = heardIn(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_EMAIL_ADDRESS);
		prefs().edit().putBoolean("caps", true).commit();
		s.begins("a.", 0, "fr-FR");
		Assert.assertFalse(s.text("et").contains("E"));
	}
}

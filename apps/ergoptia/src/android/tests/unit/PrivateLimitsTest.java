package keyboard;

import android.content.*;
import android.text.InputType;
import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.*;
import java.util.concurrent.*;
import org.json.JSONObject;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.ShadowLooper;

/** What is kept of the user at its limits: files that cannot be written, read or deleted, and keys faster than a reading. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class PrivateLimitsTest extends Bench {

	/** The clipboard, which Android refuses to a keyboard that is not in front. */
	@Implements(android.content.ClipboardManager.class)
	public static class Refusing extends org.robolectric.shadows.ShadowClipboardManager {

		static boolean refuses;

		@Implementation
		@Override
		protected ClipData getPrimaryClip() {
			if (refuses) throw new SecurityException("not in front");
			return super.getPrimaryClip();
		}
	}

	private static final String BANK = "org.bank";
	private final Vault.Box usual = Vault.box;
	private final Context c = org.robolectric.RuntimeEnvironment.getApplication();

	@Before
	public void safe() throws Exception {
		Vault.box = SecretsTest.box();
		Refusing.refuses = false;
	}

	@After
	public void unsafe() {
		Vault.box = usual;
	}

	private void remember(int minutes) {
		Store.prefs(c).edit().putInt(ClipLimits.TYPED, minutes).commit();
	}

	private static String texts(List<Clips.Clip> l) {
		StringBuilder b = new StringBuilder();
		for (Clips.Clip x : l) b.append(x.text).append(';');
		return b.toString();
	}

	private static void type(Typed t, String app, String... states) {
		t.enter(app, true);
		for (String s : states) t.saw(s);
		t.enter("", false);
	}

	// ----- The passwords typed -----

	/** Only what is surely a whole password is kept. */
	@Test
	public void aPasswordIsKeptWholeOrNot() throws Exception {
		remember(60);
		Typed t = new Typed(c);
		written();
		type(t, BANK, "abc");
		Assert.assertEquals("too short", "", texts(t.of(BANK)));
		type(t, BANK, "abcd", "••••", "");
		Assert.assertEquals("dots tell nothing, and emptied at once it was sent", "abcd;", texts(t.of(BANK)));
		type(t, BANK, "abcde", "a", "");
		Assert.assertEquals("erased letter after letter", "abcd;", texts(t.of(BANK)));
		char[] long200 = new char[200];
		Arrays.fill(long200, 'x');
		type(t, BANK, new String(long200), new String(long200) + "y");
		Assert.assertEquals("a part of one would be offered as the whole", "abcd;", texts(t.of(BANK)));
		t.enter("", true);
		t.saw("sans application");
		t.enter("", false);
		Assert.assertEquals("", texts(t.of("")));
		t.stop();
	}

	/** One password is there once for each application, and twenty at most. */
	@Test
	public void theLastTwentyPasswords() throws Exception {
		remember(60);
		Typed t = new Typed(c);
		written();
		type(t, BANK, "premier");
		type(t, "org.shop", "premier");
		type(t, BANK, "second");
		type(t, BANK, "premier");
		Assert.assertEquals("premier;second;", texts(t.of(BANK)));
		Assert.assertEquals("premier;", texts(t.of("org.shop")));
		for (int i = 10; i < 30; i++) type(t, "org.many", "secret" + i);
		Assert.assertEquals(20, t.of("org.many").size());
		Assert.assertEquals("", texts(t.of(BANK)));
		remember(ClipLimits.NEVER);
		Assert.assertTrue(t.of("org.many").isEmpty());
		t.stop();
	}

	/** One typed while the file is still read joins those of the file; one forgotten meanwhile does not come back. */
	@Test
	public void typedBeforeTheFileIsRead() throws Exception {
		remember(60);
		Typed before = new Typed(c);
		type(before, BANK, "ancien");
		before.stop();
		written();
		CountDownLatch go = new CountDownLatch(1);
		Clips.later(() -> await(go));
		Typed t = new Typed(c);
		Assert.assertTrue(t.of(BANK).isEmpty());
		type(t, BANK, "nouveau");
		go.countDown();
		written();
		Assert.assertEquals("nouveau;ancien;", texts(t.of(BANK)));
		written();
		Assert.assertEquals("nouveau;ancien;", texts(new Vault(c, Vault.TYPED).read()));

		CountDownLatch again = new CountDownLatch(1);
		Clips.later(() -> await(again));
		Typed late = new Typed(c);
		// The keyboard of before stops after the new one began, as Android does.
		t.stop();
		Assert.assertSame(late, Typed.live());
		late.forget();
		again.countDown();
		written();
		Assert.assertTrue(late.of(BANK).isEmpty());
		Assert.assertFalse(new Vault(c, Vault.TYPED).file.exists());
		late.stop();
		Assert.assertNull(Typed.live());
	}

	private static void await(CountDownLatch l) {
		try {
			Assert.assertTrue(l.await(30, TimeUnit.SECONDS));
		} catch (InterruptedException e) {
			throw new IllegalStateException(e);
		}
	}

	/** Turned off while no keyboard lived, the file goes at the next start. */
	@Test
	public void turnedOffTheFileGoes() throws Exception {
		remember(60);
		Typed t = new Typed(c);
		type(t, BANK, "motdepasse");
		t.stop();
		written();
		Assert.assertTrue(new Vault(c, Vault.TYPED).file.exists());
		remember(ClipLimits.NEVER);
		new Typed(c).stop();
		written();
		Assert.assertFalse(new Vault(c, Vault.TYPED).file.exists());
	}

	// ----- The learned words -----

	private static void learned(Context c, String json) throws Exception {
		Files.write(Learned.file(c).toPath(), json.getBytes(StandardCharsets.UTF_8));
	}

	/** A file of before the refusals had no list of them; a damaged one stops nothing. */
	@Test
	public void learnedWordsOfAnyFile() throws Exception {
		learned(c, "{\"words\":{\"bonjour\":[4,20000]},\"pairs\":{\"bonjour toi\":[3,20000]}}");
		Learned l = new Learned(c);
		Assert.assertEquals("[bonjour]", l.known().toString());
		Assert.assertEquals("[toi]", l.next("bonjour ", 3).toString());
		Assert.assertEquals("[]", l.banned().toString());
		learned(c, "{\"words\":");
		Assert.assertEquals("[]", new Learned(c).known().toString());
		VaultTest.stuck(Learned.file(c));
		try {
			Learned.text(c);
			Assert.fail("a backup without them would say nothing");
		} catch (IllegalStateException e) {
			Assert.assertEquals("learned words", e.getMessage());
		}
		// What cannot be read at all is put aside as well: the next words would be written over it.
		Assert.assertEquals("[]", new Learned(c).known().toString());
		Assert.assertFalse(Learned.file(c).exists());
		Assert.assertTrue(Damaged.any(Learned.file(c)));
	}

	/** What could not be written is written the next time. */
	@Test
	public void learnedWordsAreWrittenLater() throws Exception {
		File to = Learned.file(c),
			part = new File(c.getFilesDir(), "mots-appris.part");
		Learned l = new Learned(c);
		l.add("maisonnette", 5);
		VaultTest.stuck(part);
		l.save();
		written();
		Assert.assertFalse(to.exists());
		free(part);
		VaultTest.stuck(to);
		l.save();
		written();
		Assert.assertTrue(to.isDirectory());
		free(to);
		l.save();
		written();
		Assert.assertEquals("[maisonnette]", new Learned(c).known().toString());
		long at = to.lastModified();
		Assert.assertTrue(to.delete());
		l.save();
		written();
		Assert.assertFalse("nothing new to write since " + at, to.exists());
	}

	private static void free(File f) {
		Assert.assertTrue(new File(f, "in").delete() && f.delete());
	}

	/** A backup put back over a file that nothing replaces is told, not hidden. */
	@Test
	public void learnedWordsPutBack() throws Exception {
		Learned.put(c, "{\"words\":{\"bonjour\":[4,20000]},\"pairs\":{}}");
		Assert.assertEquals("[bonjour]", new Learned(c).known().toString());
		Learned.put(c, "");
		Assert.assertEquals("", Learned.text(c));
		VaultTest.stuck(Learned.file(c));
		try {
			Learned.put(c, "{\"words\":{},\"pairs\":{}}");
			Assert.fail("not put back");
		} catch (java.io.IOException e) {
			Assert.assertEquals("copie impossible", e.getMessage());
		}
		try {
			Learned.clear(c);
			Assert.fail("not deleted");
		} catch (IllegalStateException e) {
			Assert.assertEquals("learned words not deleted", e.getMessage());
		}
	}

	/** Turned off, nothing is learned, told, nor offered; what is known waits. */
	@Test
	public void learningTurnedOff() throws Exception {
		Learned l = new Learned(c);
		for (int i = 0; i < 3; i++) l.typed("bonjour toi");
		l.typed("bonjour");
		l.typed("bonjour");
		Assert.assertEquals("[toi]", l.next("bonjour ", 3).toString());
		Assert.assertTrue(l.takes("bonjour"));
		Store.prefs(c).edit().putBoolean(Learned.ON, false).commit();
		l.part("autemps");
		Assert.assertFalse(l.parts("autemps"));
		Assert.assertFalse(l.takes("bonjour"));
		Assert.assertEquals("[]", l.next("bonjour ", 3).toString());
		Assert.assertEquals("[]", l.often().toString());
		Assert.assertEquals("", l.memory());
		Store.prefs(c).edit().putBoolean(Learned.ON, true).commit();
		l.part("autemps");
		Assert.assertTrue(l.parts("Autemps"));
		Assert.assertEquals("[toi, bonjour]", l.often().toString());
		Store.prefs(c).edit().putBoolean(Learned.NEXT, false).commit();
		Assert.assertEquals("[]", l.next("bonjour ", 3).toString());
		Store.prefs(c).edit().putBoolean(Learned.NEXT, true).commit();
		for (String none : new String[] { "bonjour", " ", "bonjour. ", "« " })
			Assert.assertEquals(none, "[]", l.next(none, 3).toString());
	}

	/** A word is too short, too long, a code, or fine. */
	@Test
	public void whatMayBeLearned() throws Exception {
		Learned l = new Learned(c);
		char[] letters = new char[41];
		Arrays.fill(letters, 'a');
		String longer = new String(letters);
		Assert.assertFalse(l.takes("ab"));
		Assert.assertFalse(l.takes(longer));
		Assert.assertTrue(l.takes(longer.substring(1)));
		Assert.assertFalse(l.takes("code1234"));
		Assert.assertTrue(Learned.refusal("ab").contains("3"));
		Assert.assertTrue(Learned.refusal(longer).contains("40"));
		Assert.assertTrue(Learned.refusal("abc1").contains("chiffre"));
		Assert.assertTrue(Learned.refusal("deux mots").contains("Un seul mot"));
		Assert.assertNull(Learned.refusal("aujourd’hui"));
		l.typed("mot1");
		l.typed(longer);
		l.typed("fin ");
		Assert.assertTrue(l.all().isEmpty());
	}

	/** Written another way, a word keeps its count and its neighbors, and joins the one that was there. */
	@Test
	public void renamedWordsKeepTheirPairs() throws Exception {
		Learned l = new Learned(c);
		JSONObject o = new JSONObject(
			"{\"words\":{\"maisno\":[4,20000],\"maison\":[2,20000],\"rouge\":[3,20000]}," +
				"\"pairs\":{\"maisno rouge\":[3,20000],\"rouge maisno\":[3,20000],\"rouge vif\":[3,20000]}}"
		);
		Learned.check(o);
		l.merge(o);
		l.rename("absent", "autre");
		l.rename("maisno", "maisno");
		l.rename("maisno", "maison");
		Assert.assertEquals("[maison, rouge]", l.known().toString());
		Assert.assertTrue(l.memory(), l.memory().contains("6\t20000\tmaison\tkept\n"));
		Assert.assertEquals("[rouge]", l.next("maison ", 3).toString());
		Assert.assertEquals("[maison, vif]", new TreeSet<>(l.next("rouge ", 3)).toString());
		// Merged again, the larger count and the later day of each stay.
		l.merge(
			new JSONObject("{\"words\":{\"maison\":[2,20009]},\"pairs\":{},\"kept\":[\"rouge\"],\"banned\":[\"vif\"]}")
		);
		Assert.assertTrue(l.memory(), l.memory().contains("6\t20009\tmaison\tkept\n"));
		Assert.assertTrue(l.memory(), l.memory().contains("3\t20000\trouge\tkept\n"));
		Assert.assertEquals("[maison]", l.next("rouge ", 3).toString());
	}

	/** Learned words that come from outside are all refused when one is none. */
	@Test
	public void learnedWordsFromOutsideAreChecked() throws Exception {
		for (String bad : new String[] {
			"{\"words\":{\"\":[1,1]},\"pairs\":{}}",
			"{\"words\":{\"a1\":[1,1]},\"pairs\":{}}",
			"{\"words\":{\"deux mots\":[1,1]},\"pairs\":{}}",
			"{\"words\":{},\"pairs\":{\"seul\":[1,1]}}",
			"{\"words\":{\"mot\":[0,1]},\"pairs\":{}}",
			"{\"words\":{\"mot\":[1000001,1]},\"pairs\":{}}",
			"{\"words\":{\"mot\":[1,-1]},\"pairs\":{}}",
			"{\"words\":{\"" + new String(new char[41]).replace('\0', 'a') + "\":[1,1]},\"pairs\":{}}",
		})
			try {
				Learned.check(new JSONObject(bad));
				Assert.fail(bad);
			} catch (org.json.JSONException e) {
				Assert.assertEquals(bad, "mot appris", e.getMessage());
			}
		Learned.check(new JSONObject("{\"words\":{},\"pairs\":{\"un deux\":[1,1]},\"kept\":[\"un\"],\"banned\":[]}"));
	}

	// ----- The copies -----

	private Clips clips;

	private void open() throws Exception {
		start(1170);
		clips = (Clips) f(k, "clips");
		clips.ready();
	}

	private void copy(String text) {
		k.getSystemService(ClipboardManager.class).setPrimaryClip(ClipData.newPlainText("a", text));
		ShadowLooper.idleMainLooper();
	}

	/** Android may refuse the clipboard: nothing is kept, nothing is pasted in its place, nothing stops. */
	@Test
	@Config(shadows = Refusing.class)
	public void aRefusedClipboard() throws Exception {
		open();
		Store.prefs(k).edit().putBoolean(ClipLinks.ON, true).commit();
		copy("https://example.org/?utm_source=x");
		Assert.assertEquals("https://example.org/", clips.cleaned());
		Refusing.refuses = true;
		copy("autre");
		Assert.assertEquals("https://example.org/?utm_source=x;", texts(clips.all));
		Assert.assertNull(clips.cleaned());
		Refusing.refuses = false;
		Assert.assertNull("nothing to clean", clips.cleaned());
		k.getSystemService(ClipboardManager.class).clearPrimaryClip();
		ShadowLooper.idleMainLooper();
		clips.onPrimaryClipChanged();
		Assert.assertNull(clips.cleaned());
		Assert.assertEquals(1, clips.all.size());
	}

	/** What the user writes here is pinned, and takes the place of the same text copied before, with what they made of it. */
	@Test
	public void aTextKeptTwice() throws Exception {
		open();
		copy("premier");
		copy("adresse");
		copy("dernier");
		clips.all.get(1).sort("Maison", "Lieux");
		Clips.Clip k1 = clips.keep("adresse");
		Assert.assertEquals("adresse;dernier;premier;", texts(clips.all));
		Assert.assertTrue(k1.pinned);
		Assert.assertEquals("Maison", k1.name);
		Assert.assertEquals("[Lieux]", clips.groups().toString());
		Assert.assertEquals("adresse;", texts(clips.named()));
		Clips.Clip k2 = clips.keep("tout neuf");
		Assert.assertTrue(k2.pinned && k2.name.isEmpty());
		Assert.assertEquals(4, clips.all.size());
	}

	/** A card never ends in the middle of an emoji. */
	@Test
	public void aBriefTextEndsBetweenTwoSigns() {
		char[] a = new char[399];
		Arrays.fill(a, 'a');
		String s = new String(a);
		Assert.assertEquals(s + "…", Clips.brief(s + "😀 et la suite"));
		Assert.assertEquals(s + "b…", Clips.brief(s + "b et la suite"));
		Assert.assertEquals(s + "b", Clips.brief(s + "b"));
		Assert.assertEquals("", Clips.brief(" \n "));
	}

	private void reading(Future<List<Clips.Clip>> r) throws Exception {
		java.lang.reflect.Field f = Clips.class.getDeclaredField("reading");
		f.setAccessible(true);
		f.set(clips, r);
	}

	/** While the history is read, the bar does not wait for it; once it is there, it joins what was copied since. */
	@Test
	public void theBarNeverWaitsForTheHistory() throws Exception {
		open();
		CompletableFuture<List<Clips.Clip>> slow = new CompletableFuture<>();
		reading(slow);
		Assert.assertTrue(clips.named().isEmpty());
		Assert.assertTrue(clips.secrets().isEmpty());
		// Interrupted, it waits again the next time rather than taking the history as empty.
		Thread.currentThread().interrupt();
		clips.ready();
		Assert.assertTrue(Thread.interrupted());
		Assert.assertTrue(clips.all.isEmpty());
		Clips.Clip k1 = new Clips.Clip(),
			k2 = new Clips.Clip();
		k1.text = "nommé";
		k1.at = k2.at = System.currentTimeMillis();
		k1.sort("Nom", "");
		k2.text = "s3cret";
		k2.sensitive = true;
		slow.complete(new ArrayList<>(Arrays.asList(k1, k2)));
		Assert.assertEquals("nommé;", texts(clips.named()));
		Assert.assertEquals("s3cret;", texts(clips.secrets()));
		CompletableFuture<List<Clips.Clip>> broken = new CompletableFuture<>();
		broken.completeExceptionally(new java.io.IOException("x"));
		reading(broken);
		try {
			clips.ready();
			Assert.fail("a history lost in silence");
		} catch (IllegalStateException e) {
			Assert.assertEquals("clipboard history", e.getMessage());
		}
	}

	/** A history that cannot be written keeps going in memory, and the file of before stays. */
	@Test
	public void aHistoryThatCannotBeWritten() throws Exception {
		open();
		copy("premier");
		written();
		String before = Store.text(Clips.file(k));
		File part = new File(k.getFilesDir(), "presse-papiers.part");
		VaultTest.stuck(part);
		copy("second");
		written();
		Assert.assertEquals(before, Store.text(Clips.file(k)));
		free(part);
		VaultTest.stuck(Clips.file(k));
		copy("troisième");
		written();
		Assert.assertEquals("troisième;second;premier;", texts(clips.all));
		free(Clips.file(k));
		copy("quatrième");
		written();
		Assert.assertEquals("quatrième;troisième;second;premier;", texts(ClipFile.read(Clips.file(k))));
	}

	/** A line never leads to a picture that is gone. */
	@Test
	public void aPictureGoneMeanwhileHasNoLine() throws Exception {
		open();
		Clips.Clip x = clips.expect(new File(k.getCacheDir(), "a.png"), "image/png", ClipTimes.now());
		clips.keep(x);
		Assert.assertTrue(clips.all.isEmpty());
		Files.createDirectories(Clips.pictures(k).toPath());
		Files.write(clips.picture(x).toPath(), new byte[] { 1 });
		clips.keep(x);
		Assert.assertSame(x, clips.all.get(0));
		Assert.assertNull("a picture is no text to paste", clips.freshest());
		File none = new File(k.getCacheDir(), "vide.jpg");
		Files.write(none.toPath(), new byte[] { 1, 2 });
		clips.add(none, "image/jpeg");
		Assert.assertEquals("what is no picture leaves nothing", 1, Clips.pictures(k).list().length);
		copy("texte");
		Assert.assertEquals("texte", clips.freshest().text);
	}
}

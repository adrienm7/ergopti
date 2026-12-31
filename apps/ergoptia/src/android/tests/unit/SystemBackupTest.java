package keyboard;

import android.app.backup.BackupAgent;
import android.app.backup.FullBackupDataOutput;
import android.content.*;
import java.io.*;
import java.nio.file.Files;
import java.util.*;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.ShadowLog;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** The backups of Android: what they take, in which order, and the keyboard they give back on another phone. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, shadows = SystemBackupTest.Transport.class)
public class SystemBackupTest {

	private static final int CLOUD = 0,
		SEALED = BackupAgent.FLAG_CLIENT_SIDE_ENCRYPTION_ENABLED,
		NEAR = BackupAgent.FLAG_DEVICE_TO_DEVICE_TRANSFER;
	private static final long LIMIT = 25L << 20;
	private static final String SECRET = "s3cret";

	/** What Android was handed, in order: its own code writes it where no test can read. */
	@Implements(className = "android.app.backup.FullBackup", isInAndroidSdk = false)
	public static class Transport {

		static final Map<String, byte[]> TAKEN = new LinkedHashMap<>();

		@Implementation
		protected static int backupToTar(
			String app,
			String domain,
			String link,
			String root,
			String path,
			FullBackupDataOutput out
		) {
			try {
				TAKEN.put(path.substring(root.length() + 1), Files.readAllBytes(new File(path).toPath()));
			} catch (IOException e) {
				throw new AssertionError(e);
			}
			return 0;
		}
	}

	/** Robolectric keeps the files opened by the code of the phone in another folder than the others: here they are one. */
	private static final class OnePlace extends ContextWrapper {

		OnePlace(Context c) {
			super(c);
		}

		@Override
		public Context createCredentialProtectedStorageContext() {
			return this;
		}
	}

	private final Context c = RuntimeEnvironment.getApplication();
	private final SharedPreferences p = Store.prefs(c);
	private final Vault.Box usual = Vault.box;
	private SystemBackup agent;

	@Before
	public void phone() throws Exception {
		Vault.box = SecretsTest.box();
		Transport.TAKEN.clear();
		c.getApplicationInfo().nativeLibraryDir = "/none";
		agent = new SystemBackup();
		ReflectionHelpers.callInstanceMethod(
			agent,
			"attachBaseContext",
			ClassParameter.from(Context.class, new OnePlace(c))
		);
	}

	@After
	public void box() {
		Vault.box = usual;
	}

	// ----- A phone that was used, a backup and another phone -----

	private void put(String name, String text) throws IOException {
		put(name, text.getBytes("UTF-8"));
	}

	private void put(String name, byte[] b) throws IOException {
		File f = new File(c.getFilesDir(), name);
		f.getParentFile().mkdirs();
		Files.write(f.toPath(), b);
	}

	private static Clips.Clip clip(long at, String text, String picture) {
		Clips.Clip k = new Clips.Clip();
		k.at = at;
		k.text = text;
		k.picture = picture;
		return k;
	}

	private void used() throws Exception {
		p.edit()
			.putLong("moment", 5)
			.putString("theme", "dark")
			.putInt("round", 11)
			.putBoolean("stats", false)
			.putString("mine", "adr = 1 rue des Lilas\n")
			.putString("back", "image")
			.putString(Mails.KNOWN, "ada@example.org 3\n")
			.putString(EmojiUses.COUNTS, "🐱 2.5 20000;")
			.putString(Web.KEY + "giphy", SECRET)
			.commit();
		c.getSharedPreferences(Stats.FILE, 0).edit().putString("2026-12-29", "100,2,60000,120,10").commit();
		c.getSharedPreferences(Aims.FILE, 0).edit().putString("azerty", "4;q:4:0.1:-0.05").commit();
		put("layouts/own-mine.json", "{}");
		put("layouts/notes.txt", "no layout");
		Learned l = new Learned(c);
		l.add("Zorblax", 4);
		l.save();
		Bench.written();
		ClipFile.write(
			Clips.file(c),
			Arrays.asList(clip(3, "", "image-3.png"), clip(2, "", "image-2.png"), clip(1, "copied", ""))
		);
		put("captures/image-3.png", new byte[1000]);
		put("captures/image-3.png.thumb", new byte[10]);
		put("captures/image-2.png", new byte[1000]);
		put("captures/" + Sealed.NAME + "4.png", SECRET);
		put(Vault.COPIES, SECRET);
		put(Vault.TYPED, SECRET);
		put("memes/words.json", "[[\"meme-1.png\",\"cat\"]]");
		put("memes/meme-1.png", new byte[500]);
		put("fond", new byte[700]);
		put("emojis-own.ttf", new byte[300]);
		put("emojis-noto-1.ttf", new byte[300]);
		put("words-fr-1.gz", new byte[300]);
	}

	private List<String> backup(int how, long limit) throws Exception {
		Transport.TAKEN.clear();
		agent.onFullBackup(
			ReflectionHelpers.callConstructor(
				FullBackupDataOutput.class,
				ClassParameter.from(long.class, limit),
				ClassParameter.from(int.class, how)
			)
		);
		Assert.assertFalse("left behind", new File(c.getFilesDir(), "sauvegarde.json").exists());
		return new ArrayList<>(Transport.TAKEN.keySet());
	}

	private static void erase(File f) {
		if (f.isDirectory()) for (File in : f.listFiles()) erase(in);
		else f.delete();
	}

	/** The same application on a phone where nothing was done, with what the backup took. */
	private void anotherPhone() throws Exception {
		erase(c.getFilesDir());
		p.edit().clear().commit();
		for (String n : new String[] { Stats.FILE, Aims.FILE }) c.getSharedPreferences(n, 0).edit().clear().commit();
		for (Map.Entry<String, byte[]> f : Transport.TAKEN.entrySet()) put(f.getKey(), f.getValue());
		agent.onRestoreFinished();
	}

	private static String held() throws Exception {
		StringBuilder b = new StringBuilder();
		for (byte[] x : Transport.TAKEN.values()) b.append(new String(x, "UTF-8"));
		return b.toString();
	}

	// ----- What comes back -----

	@Test
	public void everythingComesBackFromAnEncryptedCloudOrThePhoneBeside() throws Exception {
		for (int how : new int[] { SEALED, NEAR }) {
			used();
			backup(how, LIMIT);
			anotherPhone();
			Assert.assertEquals("dark", p.getString("theme", ""));
			Assert.assertEquals(11, p.getInt("round", 0));
			Assert.assertFalse(p.getBoolean("stats", true));
			Assert.assertEquals("image", p.getString("back", ""));
			Assert.assertTrue(p.getString("mine", "").contains("Lilas"));
			Assert.assertEquals("ada@example.org 3\n", p.getString(Mails.KNOWN, ""));
			Assert.assertTrue(p.contains(EmojiUses.COUNTS));
			Assert.assertEquals(1, p.getInt(Memes.COUNT, 0));
			Assert.assertEquals("100,2,60000,120,10", c.getSharedPreferences(Stats.FILE, 0).getString("2026-12-29", ""));
			Assert.assertEquals("4;q:4:0.1:-0.05", c.getSharedPreferences(Aims.FILE, 0).getString("azerty", ""));
			Assert.assertEquals("[Zorblax]", new Learned(c).known().toString());
			Assert.assertEquals(3, ClipFile.read(Clips.file(c)).size());
			for (String f : new String[] {
				"layouts/own-mine.json",
				"captures/image-3.png.thumb",
				"captures/image-2.png",
				"memes/meme-1.png",
				"fond",
				"emojis-own.ttf",
			})
				Assert.assertTrue(f, new File(c.getFilesDir(), f).isFile());
		}
	}

	/** Neither the private copies, nor the keys of the sites, nor what the keyboard downloads again. */
	@Test
	public void secretsAndDownloadsNeverGo() throws Exception {
		used();
		for (int how : new int[] { CLOUD, SEALED, NEAR, SEALED | NEAR }) {
			List<String> l = backup(how, LIMIT);
			Assert.assertTrue(l.contains("sauvegarde.json"));
			Assert.assertFalse(held(), held().contains(SECRET));
			for (String f : l) Assert.assertFalse(f, f.matches("words-.*|emojis-noto.*|.*\\.bin|.*\\.part"));
		}
	}

	/** Google could read a backup the phone did not encrypt: what was typed is not in it. */
	@Test
	public void withoutEncryptionOnlySettingsAndNumbersGo() throws Exception {
		used();
		Assert.assertEquals(
			Arrays.asList("sauvegarde.json", "layouts/own-mine.json", "emojis-own.ttf"),
			backup(CLOUD, LIMIT)
		);
		Assert.assertFalse(held().contains("ada@"));
		anotherPhone();
		Assert.assertEquals("dark", p.getString("theme", ""));
		Assert.assertTrue(p.contains(EmojiUses.COUNTS));
		Assert.assertEquals("no picture came", "", p.getString("back", ""));
		Assert.assertEquals(0, p.getInt(Memes.COUNT, 0));
	}

	/** Android 8 tells nothing of the encryption: it counts as absent. */
	@Test
	@Config(sdk = 26)
	public void anAndroidThatDoesNotSayIsNotTrusted() throws Exception {
		used();
		Transport.TAKEN.clear();
		agent.onFullBackup(
			ReflectionHelpers.callConstructor(FullBackupDataOutput.class, ClassParameter.from(long.class, LIMIT))
		);
		Assert.assertFalse(Transport.TAKEN.containsKey("mots-appris.json"));
		Assert.assertTrue(Transport.TAKEN.containsKey("sauvegarde.json"));
	}

	// ----- The switch -----

	/** An empty backup would be refused, and the former one would stay: the choice goes alone, and holds there too. */
	@Test
	public void turnedOffOnlyThatChoiceGoes() throws Exception {
		used();
		p.edit().putBoolean(SystemBackup.ON, false).commit();
		for (int how : new int[] { CLOUD, SEALED, NEAR }) {
			Assert.assertEquals(Arrays.asList("sauvegarde.json"), backup(how, LIMIT));
			Assert.assertEquals("{\"settings\":{\"systemBackup\":false}}", held());
		}
		anotherPhone();
		Assert.assertFalse(p.getBoolean(SystemBackup.ON, true));
		Assert.assertFalse(p.contains("theme"));
	}

	// ----- The limit -----

	/** Past the limit Android takes nothing at all: the dearest go first, then the last pictures that fit. */
	@Test
	public void theLimitKeepsTheDearest() throws Exception {
		used();
		put("captures/image-3.png", new byte[3 << 20]);
		put("captures/image-2.png", new byte[1 << 20]);
		List<String> l = backup(SEALED, 2 << 20);
		Assert.assertEquals("sauvegarde.json", l.get(0));
		Assert.assertTrue(l.indexOf("mots-appris.json") < l.indexOf("presse-papiers.json"));
		Assert.assertTrue(l.indexOf("presse-papiers.json") < l.indexOf("fond"));
		Assert.assertFalse(l.contains("captures/image-3.png"));
		Assert.assertTrue(l.contains("captures/image-2.png"));
		long all = 0;
		for (byte[] b : Transport.TAKEN.values()) all += b.length;
		Assert.assertTrue("" + all, all < 2 << 20);
		anotherPhone();
		List<String> left = new ArrayList<>();
		for (Clips.Clip k : ClipFile.read(Clips.file(c))) left.add(k.text + k.picture);
		Assert.assertEquals("no line without its picture", Arrays.asList("image-2.png", "copied"), left);
	}

	/** Where Android tells no limit, that of its documentation holds, but not between two phones. */
	@Test
	public void anUntoldLimit() throws Exception {
		used();
		put("captures/image-3.png", new byte[26 << 20]);
		Assert.assertFalse(backup(SEALED, -1).contains("captures/image-3.png"));
		Assert.assertTrue(backup(NEAR, -1).contains("captures/image-3.png"));
	}

	// ----- What the phone receives -----

	@Test
	public void aStrangeBackupLeavesTheUsualSettings() throws Exception {
		for (String s : new String[] { "", "{", "{}", "[]", "{\"settings\":4}" }) {
			Transport.TAKEN.clear();
			Transport.TAKEN.put("sauvegarde.json", s.getBytes("UTF-8"));
			Transport.TAKEN.put("presse-papiers.json", "?".getBytes("UTF-8"));
			anotherPhone();
			Assert.assertFalse(s, p.contains("theme"));
			Assert.assertFalse(s, new File(c.getFilesDir(), "sauvegarde.json").exists());
		}
		Transport.TAKEN.clear();
		Transport.TAKEN.put(
			"sauvegarde.json",
			"{\"settings\":{\"theme\":4,\"round\":\"x\",\"unknown\":true,\"gifKey_giphy\":\"k\",\"numbers\":true}}".getBytes(
				"UTF-8"
			)
		);
		anotherPhone();
		for (String k : p.getAll().keySet()) Assert.assertTrue(k, Known.takes(k, p.getAll().get(k)));
		Assert.assertFalse(p.contains("round"));
		Assert.assertFalse(p.contains("gifKey_giphy"));
	}

	/**
	 * Android asks the rules of the application again for each file that comes back: it must take all that went. The phrases
	 * noticed never go, as the privacy page says. One test alone may ask: Android keeps the rules with the folder it read.
	 */
	@Test
	public void theRulesTakeWhatWentAndNothingElse() throws Exception {
		used();
		String[] here = { Vault.COPIES, Vault.TYPED, PhraseBook.COUNTS, PhraseBook.PROPOSED, "words-fr-1.gz" };
		for (String f : here) put(f, SECRET);
		for (int from : new int[] { 0, 1 }) {
			ReflectionHelpers.setField(BackupAgent.class, agent, "mBackupDestination", from);
			ReflectionHelpers.setField(c.getApplicationInfo(), "dataExtractionRulesRes", R.xml.transfer);
			List<String> gone = backup(from == 0 ? SEALED : NEAR, LIMIT);
			for (String f : gone) Assert.assertTrue(f, accepted(f));
			for (String f : here) Assert.assertFalse(f, gone.contains(f) || accepted(f));
			Assert.assertFalse(accepted("../shared_prefs/clavier.xml"));
		}
	}

	private boolean accepted(String f) {
		return ReflectionHelpers.callInstanceMethod(
			BackupAgent.class,
			agent,
			"isFileEligibleForRestore",
			ClassParameter.from(File.class, new File(c.getFilesDir(), f))
		);
	}

	@Test
	public void theManifestNamesIt() throws Exception {
		String m = Store.text(new File("out/AndroidManifest.xml"));
		for (String s : new String[] {
			"android:allowBackup=\"true\"",
			"android:backupAgent=\"keyboard.SystemBackup\"",
			"android:fullBackupOnly=\"true\"",
			"android:dataExtractionRules=\"@xml/transfer\"",
		})
			Assert.assertTrue(s, m.contains(s));
	}

	/** Android hands whole files here: its older way, piece by piece, is never the one of this application. */
	@Test
	public void onlyWholeFilesGo() throws Exception {
		Assert.assertThrows(UnsupportedOperationException.class, () -> agent.onBackup(null, null, null));
		Assert.assertThrows(UnsupportedOperationException.class, () -> agent.onRestore(null, 0, null));
		ShadowLog.clear();
		agent.onQuotaExceeded(9, 8);
		Assert.assertEquals("backup of 9 bytes refused, limit 8", ShadowLog.getLogsForTag("Clavier").get(0).msg);
	}

	/** Copies that nobody can read any more go as they are, without the pictures that they would name. */
	@Test
	public void damagedCopiesTakeNoPicture() throws Exception {
		used();
		p.edit().putInt("round", 12).commit();
		put("presse-papiers.json", "[{");
		put("layouts/notes.txt", "not a layout");
		List<String> l = backup(SEALED, LIMIT);
		Assert.assertTrue("" + l, l.contains("memes/meme-1.png"));
		for (String f : l) Assert.assertFalse(f, f.startsWith("captures/") || f.equals("layouts/notes.txt"));
	}

	/** The list of the copies names no encrypted picture; one that did would leave it on the phone. */
	@Test
	public void anEncryptedPictureStays() throws Exception {
		used();
		put("captures/" + Sealed.NAME + "1.png", new byte[9]);
		ClipFile.write(Clips.file(c), java.util.Arrays.asList(clip(1, "", Sealed.NAME + "1.png")));
		List<String> l = backup(SEALED, LIMIT);
		Assert.assertTrue("" + l, l.contains("presse-papiers.json"));
		for (String f : l) Assert.assertFalse(f, f.contains(Sealed.NAME));
	}

	/** One picture with words is too heavy, the words still go. */
	@Test
	public void aPictureThatDoesNotFitStays() throws Exception {
		used();
		put("memes/meme-1.png", new byte[3 << 20]);
		List<String> l = backup(SEALED, 2 << 20);
		Assert.assertTrue("" + l, l.contains("memes/words.json"));
		Assert.assertFalse("" + l, l.contains("memes/meme-1.png"));
	}

	/** Settings that came but cannot be opened leave the usual ones, and do not stop the rest. */
	@Test
	public void settingsThatDoNotOpen() throws Exception {
		erase(c.getFilesDir());
		p.edit().clear().putInt(Memes.COUNT, 4).commit();
		put("sauvegarde.json", "{}");
		File came = new File(c.getFilesDir(), "sauvegarde.json");
		Assert.assertTrue(came.setReadable(false));
		// The administrator of a machine reads everything.
		Assume.assumeFalse(came.canRead());
		agent.onRestoreFinished();
		Assert.assertFalse(came.exists());
		Assert.assertEquals("what follows was done", 0, p.getInt(Memes.COUNT, 4));
	}

	/** A phone where nothing was typed, copied or chosen has its settings only, and one that receives nothing goes on. */
	@Test
	public void aPhoneThatWasNotUsed() throws Exception {
		p.edit().putString("theme", "dark").putLong("moment", 5).commit();
		for (int how : new int[] { SEALED, NEAR })
			Assert.assertEquals(Arrays.asList("sauvegarde.json"), backup(how, LIMIT));
		Assert.assertFalse(held(), held().contains("moment"));
		Transport.TAKEN.clear();
		anotherPhone();
		Assert.assertFalse(p.contains("theme"));
		Assert.assertEquals(0, p.getInt(Memes.COUNT, 4));
	}
}

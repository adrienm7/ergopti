package keyboard;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.*;
import java.security.cert.Certificate;
import java.security.spec.AlgorithmParameterSpec;
import java.util.*;
import javax.crypto.KeyGenerator;
import javax.crypto.KeyGeneratorSpi;
import javax.crypto.SecretKey;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/**
 * The encrypted files with the code of the phone itself, down to the cipher: only the Keystore is ours, as no computer has
 * the one of Android. What happens when a file cannot be written, renamed or deleted is here too.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class VaultTest {

	private static final Map<String, Key> KEYS = new HashMap<>();
	private static final List<KeyGenParameterSpec> ASKED = new ArrayList<>();
	private final Context c = RuntimeEnvironment.getApplication();

	/** The Keystore of Android, in memory. */
	public static final class Store extends KeyStoreSpi {

		@Override
		public Key engineGetKey(String alias, char[] password) {
			return KEYS.get(alias);
		}

		@Override
		public void engineLoad(java.io.InputStream in, char[] password) {}

		@Override
		public Certificate[] engineGetCertificateChain(String alias) {
			return null;
		}

		@Override
		public Certificate engineGetCertificate(String alias) {
			return null;
		}

		@Override
		public Date engineGetCreationDate(String alias) {
			return null;
		}

		@Override
		public void engineSetKeyEntry(String alias, Key key, char[] password, Certificate[] chain) {}

		@Override
		public void engineSetKeyEntry(String alias, byte[] key, Certificate[] chain) {}

		@Override
		public void engineSetCertificateEntry(String alias, Certificate cert) {}

		@Override
		public void engineDeleteEntry(String alias) {}

		@Override
		public Enumeration<String> engineAliases() {
			return Collections.enumeration(KEYS.keySet());
		}

		@Override
		public boolean engineContainsAlias(String alias) {
			return KEYS.containsKey(alias);
		}

		@Override
		public int engineSize() {
			return KEYS.size();
		}

		@Override
		public boolean engineIsKeyEntry(String alias) {
			return true;
		}

		@Override
		public boolean engineIsCertificateEntry(String alias) {
			return false;
		}

		@Override
		public String engineGetCertificateAlias(Certificate cert) {
			return null;
		}

		@Override
		public void engineStore(java.io.OutputStream out, char[] password) {}
	}

	/** It makes a key as it was asked, and keeps it under its name. */
	public static final class Maker extends KeyGeneratorSpi {

		private KeyGenParameterSpec asked;

		@Override
		protected void engineInit(SecureRandom random) {}

		@Override
		protected void engineInit(int size, SecureRandom random) {}

		@Override
		protected void engineInit(AlgorithmParameterSpec how, SecureRandom random) {
			ASKED.add((asked = (KeyGenParameterSpec) how));
		}

		@Override
		protected SecretKey engineGenerateKey() {
			try {
				boolean prints = asked.getPurposes() == KeyProperties.PURPOSE_SIGN;
				KeyGenerator g = KeyGenerator.getInstance(prints ? KeyProperties.KEY_ALGORITHM_HMAC_SHA256 : "AES");
				if (!prints) g.init(asked.getKeySize());
				SecretKey key = g.generateKey();
				KEYS.put(asked.getKeystoreAlias(), key);
				return key;
			} catch (GeneralSecurityException e) {
				throw new IllegalStateException(e);
			}
		}
	}

	public static final class Phone extends Provider {

		public Phone() {
			super("AndroidKeyStore", 1, "");
			put("KeyStore.AndroidKeyStore", Store.class.getName());
			put("KeyGenerator.AES", Maker.class.getName());
			put("KeyGenerator.HmacSHA256", Maker.class.getName());
		}
	}

	@Before
	public void keystore() {
		KEYS.clear();
		ASKED.clear();
		Security.addProvider(new Phone());
	}

	@After
	public void none() {
		Security.removeProvider("AndroidKeyStore");
	}

	private static Clips.Clip copy(String text) {
		Clips.Clip k = new Clips.Clip();
		k.text = text;
		k.at = 5;
		return k;
	}

	private static String said() {
		StringBuilder b = new StringBuilder();
		for (org.robolectric.shadows.ShadowLog.LogItem l : org.robolectric.shadows.ShadowLog.getLogsForTag("Clavier"))
			b.append(l.msg).append('\n');
		return b.toString();
	}

	/** Something that no rename replaces and no deletion takes away. */
	static void stuck(File f) throws IOException {
		f.delete();
		Assert.assertTrue(new File(f, "in").mkdirs());
	}

	/** What the phone wrote it reads again, the next time too, and nobody else does. */
	@Test
	public void onlyThisPhoneReadsIt() throws Exception {
		Vault v = new Vault(c, Vault.COPIES);
		v.write(Arrays.asList(copy("s3cret"), copy("mot")));
		byte[] first = Files.readAllBytes(v.file.toPath());
		Assert.assertFalse(new String(first, StandardCharsets.ISO_8859_1).contains("s3cret"));
		List<Clips.Clip> l = new Vault(c, Vault.COPIES).read();
		Assert.assertEquals("s3cret", l.get(0).text);
		Assert.assertEquals("mot", l.get(1).text);
		Assert.assertTrue(l.get(0).sensitive && l.get(1).sensitive);
		// Written again, the same copies give other bytes: two files must not tell that they hold the same.
		v.write(Arrays.asList(copy("s3cret"), copy("mot")));
		Assert.assertFalse(Arrays.equals(first, Files.readAllBytes(v.file.toPath())));
		Assert.assertEquals("one key for all", 1, ASKED.size());
		KeyGenParameterSpec how = ASKED.get(0);
		Assert.assertEquals(256, how.getKeySize());
		Assert.assertArrayEquals(new String[] { KeyProperties.BLOCK_MODE_GCM }, how.getBlockModes());
		Assert.assertArrayEquals(new String[] { KeyProperties.ENCRYPTION_PADDING_NONE }, how.getEncryptionPaddings());
		Assert.assertEquals(KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT, how.getPurposes());
	}

	/** The print of a phrase is the same each time on this phone, and another one with another key. */
	@Test
	public void aPrintBelongsToThisPhone() throws Exception {
		byte[] text = "merci pour votre message".getBytes(StandardCharsets.UTF_8);
		byte[] first = PhraseBook.printer.print(text);
		Assert.assertArrayEquals(first, PhraseBook.printer.print(text));
		Assert.assertEquals("one key for all", 1, ASKED.size());
		KEYS.clear();
		Assert.assertFalse(Arrays.equals(first, PhraseBook.printer.print(text)));
	}

	/** A file changed by one byte is not believed: it goes away, and the log tells nothing of it. */
	@Test
	public void aChangedFileIsRefused() throws Exception {
		Vault v = new Vault(c, Vault.COPIES);
		v.write(Arrays.asList(copy("s3cret")));
		byte[] all = Files.readAllBytes(v.file.toPath());
		all[all.length - 20] ^= 1;
		Files.write(v.file.toPath(), all);
		Assert.assertTrue(v.read().isEmpty());
		Assert.assertFalse(v.file.exists());
		Assert.assertTrue(said(), said().contains("unreadable"));
		Assert.assertFalse(said(), said().contains("s3cret"));
	}

	/** Without the Keystore, nothing is written in clear in its place. */
	@Test
	public void withoutAKeystoreNothingIsKept() throws Exception {
		Vault v = new Vault(c, Vault.COPIES);
		v.write(Arrays.asList(copy("before")));
		Security.removeProvider("AndroidKeyStore");
		v.write(Arrays.asList(copy("s3cret")));
		Assert.assertFalse("the file of before goes too", v.file.exists());
		Assert.assertFalse(new File(v.file.getPath() + ".part").exists());
		File f = new File(c.getFilesDir(), "sealed");
		Assert.assertEquals("not encrypted", refusal(() -> Sealed.write(f, new byte[] { 1 })));
		Assert.assertFalse(f.exists());
		Files.write(f.toPath(), new byte[40]);
		Assert.assertEquals("not decrypted", refusal(() -> Sealed.read(f)));
	}

	private interface Doing {
		void run() throws IOException;
	}

	private static String refusal(Doing what) {
		try {
			what.run();
		} catch (IOException e) {
			return e.getMessage();
		}
		return "no refusal";
	}

	/** The Keystore of some phones breaks with an error of its own: it is told as any other. */
	@Test
	public void aBrokenKeystoreIsAnError() throws Exception {
		Vault.Box usual = Vault.box;
		File f = new File(c.getFilesDir(), "sealed");
		Files.write(f.toPath(), new byte[40]);
		Vault.box = new Vault.Box() {
			public byte[] seal(byte[] clear) {
				throw new IllegalStateException("broken");
			}

			public byte[] open(byte[] sealed) {
				throw new IllegalStateException("broken");
			}
		};
		try {
			Assert.assertEquals("not encrypted", refusal(() -> Sealed.write(f, new byte[] { 1 })));
			Assert.assertEquals("not decrypted", refusal(() -> Sealed.read(f)));
			Assert.assertEquals("what was there is untouched", 40, f.length());
		} finally {
			Vault.box = usual;
		}
	}

	/** A file that cannot take its place, or cannot go, stops nothing; and no part of it is left. */
	@Test
	public void aStuckFileIsTold() throws Exception {
		Vault v = new Vault(c, Vault.COPIES);
		stuck(v.file);
		v.write(Arrays.asList(copy("s3cret")));
		Assert.assertTrue(said(), said().contains("sensitive copies not written"));
		Assert.assertFalse(new File(v.file.getPath() + ".part").exists());
		v.write(new ArrayList<Clips.Clip>());
		Assert.assertTrue(said(), said().contains("not deleted"));
		Assert.assertTrue(v.read().isEmpty());
	}

	/** A picture of the history is read whether it is encrypted or not. */
	@Test
	public void picturesOpenBothWays() throws Exception {
		File clear = new File(c.getFilesDir(), "image-1.png"),
			sealed = new File(c.getFilesDir(), Sealed.NAME + "1.png");
		Files.write(clear.toPath(), new byte[] { 1, 2, 3 });
		Sealed.write(sealed, new byte[] { 4, 5 });
		Assert.assertArrayEquals(new byte[] { 1, 2, 3 }, Sealed.read(Sealed.open(clear), 10));
		Assert.assertArrayEquals(new byte[] { 4, 5 }, Sealed.read(Sealed.open(sealed), 10));
		Assert.assertEquals("too heavy", refusal(() -> Sealed.read(Sealed.open(clear), 2)));
	}
}

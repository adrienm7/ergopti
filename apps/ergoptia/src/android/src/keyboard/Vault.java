package keyboard;

import android.content.Context;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Log;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.file.Files;
import java.security.GeneralSecurityException;
import java.security.KeyStore;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/**
 * A file of copies that only this application on this phone can read: it is encrypted with a key that Android keeps in its
 * Keystore and never gives out. What cannot be encrypted is not written at all. Slow, so never on the thread that draws.
 */
final class Vault {

	/** Encrypts and decrypts; a test gives its own, as no computer has the Keystore of Android. */
	interface Box {
		byte[] seal(byte[] clear) throws GeneralSecurityException, IOException;
		byte[] open(byte[] sealed) throws GeneralSecurityException, IOException;
	}

	/** The copies marked as sensitive, and the passwords typed. */
	static final String COPIES = "sensibles.bin",
		TYPED = "saisies.bin";
	private static final String KEY = "copies",
		STORE = "AndroidKeyStore",
		HOW = "AES/GCM/NoPadding";
	private static final int IV = 12,
		TAG_BITS = 128,
		KEY_BITS = 256;

	static Box box = new Box() {
		public byte[] seal(byte[] clear) throws GeneralSecurityException, IOException {
			Cipher c = Cipher.getInstance(HOW);
			// The Keystore draws a new vector for each writing, and refuses one of ours.
			c.init(Cipher.ENCRYPT_MODE, key());
			return joined(c.getIV(), c.doFinal(clear));
		}

		public byte[] open(byte[] sealed) throws GeneralSecurityException, IOException {
			Cipher c = Cipher.getInstance(HOW);
			c.init(Cipher.DECRYPT_MODE, key(), new GCMParameterSpec(TAG_BITS, sealed, 0, IV));
			return c.doFinal(sealed, IV, sealed.length - IV);
		}
	};

	static byte[] joined(byte[] iv, byte[] sealed) {
		byte[] all = Arrays.copyOf(iv, iv.length + sealed.length);
		System.arraycopy(sealed, 0, all, iv.length, sealed.length);
		return all;
	}

	private static SecretKey key() throws GeneralSecurityException, IOException {
		KeyStore s = KeyStore.getInstance(STORE);
		s.load(null);
		SecretKey k = (SecretKey) s.getKey(KEY, null);
		if (k != null) return k;
		KeyGenerator g = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, STORE);
		g.init(
			new KeyGenParameterSpec.Builder(KEY, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
				.setBlockModes(KeyProperties.BLOCK_MODE_GCM)
				.setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
				.setKeySize(KEY_BITS)
				.build()
		);
		return g.generateKey();
	}

	final File file;

	Vault(Context c, String name) {
		file = new File(c.getFilesDir(), name);
	}

	/** Writes these copies in place of the others; none leaves no file. The log says nothing of what they hold. */
	void write(List<Clips.Clip> l) {
		if (l.isEmpty()) {
			if (file.exists() && !file.delete()) Log.w("Clavier", "sensitive copies not deleted");
			return;
		}
		File part = new File(file.getPath() + ".part");
		try {
			ByteArrayOutputStream clear = new ByteArrayOutputStream();
			ClipFile.write(clear, l);
			byte[] sealed = box.seal(clear.toByteArray());
			OutputStream out = new FileOutputStream(part);
			try {
				out.write(sealed);
			} finally {
				out.close();
			}
			if (!part.renameTo(file)) throw new IOException("not renamed");
		} catch (IOException e) {
			unwritten(part, e);
		} catch (GeneralSecurityException e) {
			unwritten(part, e);
		} catch (RuntimeException e) {
			// The Keystore of some phones answers so when it is broken.
			unwritten(part, e);
		}
	}

	/** The old file goes too: it may hold what was just forgotten. */
	private void unwritten(File part, Exception e) {
		Log.w("Clavier", "sensitive copies not written: " + e.getClass().getSimpleName());
		part.delete();
		file.delete();
	}

	/** The copies of the file, each marked as sensitive. One that nothing opens any more is deleted. */
	List<Clips.Clip> read() {
		if (!file.exists()) return new ArrayList<Clips.Clip>();
		try {
			byte[] clear = box.open(Files.readAllBytes(file.toPath()));
			List<Clips.Clip> l = ClipFile.read(new ByteArrayInputStream(clear));
			for (Clips.Clip k : l) k.sensitive = true;
			return l;
		} catch (IOException e) {
			return unread(e);
		} catch (GeneralSecurityException e) {
			return unread(e);
		} catch (RuntimeException e) {
			return unread(e);
		}
	}

	private List<Clips.Clip> unread(Exception e) {
		Log.w("Clavier", "sensitive copies unreadable: " + e.getClass().getSimpleName());
		file.delete();
		return new ArrayList<Clips.Clip>();
	}
}

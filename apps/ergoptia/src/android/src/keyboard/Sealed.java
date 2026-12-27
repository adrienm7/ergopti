package keyboard;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.ParcelFileDescriptor;
import android.util.Log;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.file.Files;
import java.security.GeneralSecurityException;

/**
 * The files of the pictures marked as sensitive, encrypted with the key of the Vault. Their content is only in memory while
 * it is copied, shown, turned or given: no file ever holds it in clear.
 */
final class Sealed {

	/** How the files of the history begin, and those handed to an application in another form. */
	static final String NAME = "sealed-",
		GIVEN = "lent-";
	/** The most one weighs, whatever the setting: it is held whole in memory to be encrypted. */
	static final int HEAVIEST = 16 << 20;

	private Sealed() {}

	static boolean is(File f) {
		return f.getName().startsWith(NAME) || f.getName().startsWith(GIVEN);
	}

	/** Reads a stream whole, up to a weight. */
	static byte[] read(InputStream in, long heaviest) throws IOException {
		try {
			ByteArrayOutputStream out = new ByteArrayOutputStream();
			byte[] b = new byte[65536];
			int n;
			while ((n = in.read(b)) > 0) {
				if (out.size() + n > heaviest) throw new IOException("too heavy");
				out.write(b, 0, n);
			}
			return out.toByteArray();
		} finally {
			in.close();
		}
	}

	/** Encrypts these bytes in a file; nothing is written when the phone cannot encrypt. */
	static void write(File to, byte[] clear) throws IOException {
		byte[] sealed;
		try {
			sealed = Vault.box.seal(clear);
		} catch (GeneralSecurityException e) {
			throw new IOException("not encrypted");
		} catch (RuntimeException e) {
			throw new IOException("not encrypted");
		}
		OutputStream out = new FileOutputStream(to);
		try {
			out.write(sealed);
		} finally {
			out.close();
		}
	}

	/** What the file holds. Never called on the main thread: a large one takes a while. */
	static byte[] read(File f) throws IOException {
		try {
			return Vault.box.open(Files.readAllBytes(f.toPath()));
		} catch (GeneralSecurityException e) {
			throw new IOException("not decrypted");
		} catch (RuntimeException e) {
			throw new IOException("not decrypted");
		}
	}

	/** The bytes of a picture of the history, encrypted or not. */
	static InputStream open(File f) throws IOException {
		return is(f) ? new java.io.ByteArrayInputStream(read(f)) : new FileInputStream(f);
	}

	/** What an encrypted file holds, through a pipe: the application reads it, and no file has it in clear. */
	static ParcelFileDescriptor piped(final File f) throws FileNotFoundException {
		final ParcelFileDescriptor[] pipe;
		try {
			pipe = ParcelFileDescriptor.createReliablePipe();
		} catch (IOException e) {
			throw new FileNotFoundException("no pipe");
		}
		new Thread("sensitive picture") {
			@Override
			public void run() {
				try {
					byte[] clear = read(f);
					OutputStream out = new ParcelFileDescriptor.AutoCloseOutputStream(pipe[1]);
					try {
						out.write(clear);
					} finally {
						out.close();
					}
				} catch (IOException e) {
					Log.w("Clavier", "sensitive picture not given");
					failed(pipe[1]);
				}
			}
		}.start();
		return pipe[0];
	}

	/** Tells the application that reads that this is no end of a picture. */
	private static void failed(ParcelFileDescriptor end) {
		try {
			end.closeWithError("unreadable");
		} catch (IOException e) {
			Log.w("Clavier", "nobody reads the picture any more");
		}
	}

	/** A small picture of this file, or null when nothing reads it. */
	static Bitmap picture(File f) {
		try {
			byte[] b = read(f);
			return BitmapFactory.decodeByteArray(b, 0, b.length);
		} catch (IOException e) {
			Log.w("Clavier", "sensitive picture unreadable");
			return null;
		}
	}

	/** A picture read so that its longest side is near this one, or null when Android cannot read it. */
	static Bitmap small(byte[] b, int side) {
		BitmapFactory.Options o = new BitmapFactory.Options();
		o.inJustDecodeBounds = true;
		BitmapFactory.decodeByteArray(b, 0, b.length, o);
		o.inJustDecodeBounds = false;
		o.inSampleSize = Math.max(1, Math.max(o.outWidth, o.outHeight) / side);
		return BitmapFactory.decodeByteArray(b, 0, b.length, o);
	}
}

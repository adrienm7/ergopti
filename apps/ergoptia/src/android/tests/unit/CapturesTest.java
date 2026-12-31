package keyboard;

import android.content.ContentProvider;
import android.content.ContentUris;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.graphics.Bitmap;
import android.net.Uri;
import android.provider.MediaStore;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.InputStream;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import org.junit.After;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;
import org.robolectric.shadows.ShadowLooper;

/** What the look at the photos finds. Each look is waited for, so that none depends on the load of the machine. */
@RunWith(RobolectricTestRunner.class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = 34)
public class CapturesTest {

	/** The photos of the phone, the newest first. */
	public static class Photos extends ContentProvider {

		static Object[][] rows = {};
		static boolean silent, refuses;
		static int asked;

		public boolean onCreate() {
			return true;
		}

		public Cursor query(Uri u, String[] cols, String s, String[] a, String o) {
			asked++;
			if (refuses) throw new SecurityException("no right");
			if (silent) return null;
			MatrixCursor c = new MatrixCursor(cols);
			for (Object[] r : rows) c.addRow(MediaTest.dated(r, cols.length));
			return c;
		}

		public String getType(Uri u) {
			return null;
		}

		public Uri insert(Uri u, ContentValues v) {
			return null;
		}

		public int delete(Uri u, String s, String[] a) {
			return 0;
		}

		public int update(Uri u, ContentValues v, String s, String[] a) {
			return 0;
		}
	}

	private final Context c = RuntimeEnvironment.getApplication();
	private int told;
	private Captures captures;
	private ExecutorService work;

	@Before
	public void phone() throws Exception {
		Photos.rows = new Object[0][];
		Photos.silent = Photos.refuses = false;
		Photos.asked = 0;
		Robolectric.buildContentProvider(Photos.class).create(MediaStore.AUTHORITY);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Captures.PERMISSION);
		captures = new Captures(
			c,
			new Captures.Host() {
				public void captured() {
					told++;
				}
			}
		);
		java.lang.reflect.Field f = Captures.class.getDeclaredField("work");
		f.setAccessible(true);
		work = (ExecutorService) f.get(captures);
	}

	@After
	public void gone() {
		captures.close();
	}

	private void look() throws Exception {
		java.lang.reflect.Method m = Captures.class.getDeclaredMethod("look");
		m.setAccessible(true);
		m.invoke(captures);
	}

	/** Until the thread of the photos has done all it was given, and the keyboard was told. */
	private void looked() throws Exception {
		work
			.submit(
				new Runnable() {
					public void run() {}
				}
			)
			.get();
		ShadowLooper.idleMainLooper();
	}

	private static Uri uri(long id) {
		return ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id);
	}

	private void readable(long id) {
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		Bitmap.createBitmap(64, 64, Bitmap.Config.ARGB_8888).compress(Bitmap.CompressFormat.PNG, 100, o);
		InputStream in = new ByteArrayInputStream(o.toByteArray());
		Shadows.shadowOf(c.getContentResolver()).registerInputStream(uri(id), in);
	}

	private void finds(Object... newest) throws Exception {
		Photos.rows = new Object[][] { newest };
		look();
		looked();
	}

	@Test
	public void aScreenshotIsKnownByItsPath() throws Exception {
		readable(1);
		readable(2);
		readable(3);
		captures.start();
		looked();
		Assert.assertNull(captures.uri);
		finds(1L, "/sdcard/Pictures/Screenshots/a.png", "image/webp");
		Assert.assertEquals(uri(1), captures.uri);
		Assert.assertEquals("image/webp", captures.mime);
		Assert.assertNotNull(captures.picture);
		finds(2L, "/sdcard/DCIM/screen_shot.png", null);
		Assert.assertEquals(uri(2), captures.uri);
		Assert.assertEquals("image/png", captures.mime);
		finds(3L, "/sdcard/DCIM/Captures/a.png", "image/png");
		Assert.assertEquals(uri(3), captures.uri);
		finds(4L, "/sdcard/DCIM/Camera/a.jpg", "image/jpeg");
		Assert.assertNull(captures.uri);
		finds(5L, null, null);
		Assert.assertNull(captures.uri);
	}

	@Test
	public void theOneOfferedIsReadOnceAndNotOfferedAfterItsUse() throws Exception {
		readable(1);
		finds(1L, "/Screenshots/a.png", "image/png");
		Bitmap first = captures.picture;
		Assert.assertNotNull(first);
		look();
		looked();
		Assert.assertSame(first, captures.picture);
		captures.done();
		// Both could be read again: only the choice of the user keeps them away.
		readable(1);
		readable(7);
		Photos.rows = new Object[][] {
			{ 1L, "/Screenshots/a.png", "image/png" },
			{ 7L, "/Screenshots/older.png", "image/png" },
		};
		look();
		looked();
		Assert.assertNull(captures.uri);
	}

	@Test
	public void aStoreThatRefusesOffersNothing() throws Exception {
		Photos.silent = true;
		look();
		looked();
		Photos.refuses = true;
		look();
		looked();
		Assert.assertEquals(2, told);
		Assert.assertNull(captures.uri);
	}

	@Test
	public void hundredsOfChangesAreOneLookAndNoneAfterTheEnd() throws Exception {
		final CountDownLatch busy = new CountDownLatch(1);
		work.execute(
			new Runnable() {
				public void run() {
					try {
						busy.await();
					} catch (InterruptedException e) {
						Thread.currentThread().interrupt();
					}
				}
			}
		);
		for (int i = 0; i < 300; i++) look();
		busy.countDown();
		looked();
		Assert.assertEquals(1, Photos.asked);
		captures.close();
		look();
		Assert.assertEquals(1, Photos.asked);
	}

	private static java.lang.ref.WeakReference<Captures> left() {
		return new java.lang.ref.WeakReference<Captures>(
			new Captures(
				RuntimeEnvironment.getApplication(),
				new Captures.Host() {
					public void captured() {}
				}
			)
		);
	}

	/** A keyboard left without its end was kept with its words by the threads it had asked for, one for each test. */
	@Test
	public void itsThreadsDoNotKeepTheKeyboard() throws Exception {
		java.lang.ref.WeakReference<Captures> gone = left();
		for (int i = 0; i < 50 && gone.get() != null; i++) {
			System.gc();
			Thread.sleep(20);
		}
		Assert.assertNull(gone.get());
	}
}

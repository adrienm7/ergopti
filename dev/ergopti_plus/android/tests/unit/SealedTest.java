package keyboard;

import android.content.*;
import android.graphics.*;
import android.net.Uri;
import android.os.PersistableBundle;
import android.text.InputType;
import android.view.*;
import android.widget.ImageView;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The pictures marked as sensitive: kept like the other sensitive copies, and never in clear on the phone. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class SealedTest extends Bench {

	/** Words that travel inside the picture, so that its bytes can be looked for. */
	private static final String MARK = "s3cret-picture";
	private final Vault.Box usual = Vault.box;
	private Clips clips;

	@Before
	public void safe() throws Exception {
		Vault.box = SecretsTest.box();
	}

	@After
	public void unsafe() {
		Vault.box = usual;
	}

	private void open() throws Exception {
		start(1170);
		int blocks = 1 << 20;
		ShadowStatFs.registerStats(k.getFilesDir().getPath(), blocks, 0, blocks);
		clips = (Clips) f(k, "clips");
	}

	private static byte[] art(int color) throws Exception {
		Bitmap b = Bitmap.createBitmap(300, 200, Bitmap.Config.ARGB_8888);
		b.eraseColor(0xff000000 | color);
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(Bitmap.CompressFormat.PNG, 100, o);
		// A picture is read up to its end: what follows is carried along.
		o.write(MARK.getBytes("UTF-8"));
		return o.toByteArray();
	}

	private void copy(String name, byte[] b, boolean marked) throws Exception {
		Uri u = Uri.parse("content://org.photos/" + name);
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(u, () -> new ByteArrayInputStream(b));
		ClipData d = new ClipData(new ClipDescription("", new String[] { "image/png" }), new ClipData.Item(u));
		if (marked) {
			PersistableBundle x = new PersistableBundle();
			x.putBoolean(Clips.SENSITIVE, true);
			d.getDescription().setExtras(x);
		}
		k.getSystemService(ClipboardManager.class).setPrimaryClip(d);
		done();
	}

	private void done() throws Exception {
		ShadowLooper.idleMainLooper();
		java.lang.reflect.Field copied = Clips.class.getDeclaredField("copied"),
			work = ClipPictures.class.getDeclaredField("work");
		copied.setAccessible(true);
		work.setAccessible(true);
		((java.util.concurrent.ExecutorService) work.get(copied.get(clips))).submit(() -> {}).get();
		ShadowLooper.idleMainLooper();
	}

	/** No file of the application holds the words of the picture, nor a picture of its own that anyone could open. */
	private void nothingInClear() throws Exception {
		written();
		Deque<File> todo = new ArrayDeque<>(Arrays.asList(Clips.pictures(k), k.getCacheDir()));
		while (!todo.isEmpty()) {
			File f = todo.pop();
			File[] in = f.listFiles();
			if (in != null) {
				todo.addAll(Arrays.asList(in));
				continue;
			}
			if (!f.exists()) continue;
			String s = new String(Files.readAllBytes(f.toPath()), StandardCharsets.ISO_8859_1);
			Assert.assertFalse(f.getName(), s.contains(MARK) || s.contains("PNG") || s.contains("JFIF"));
		}
	}

	private int files() {
		String[] l = Clips.pictures(k).list();
		return l == null ? 0 : l.length;
	}

	private byte[] given() throws Exception {
		Partage p = Robolectric.setupContentProvider(Partage.class);
		android.os.ParcelFileDescriptor end = p.openFile(sent, "r");
		// Here a pipe is a file, whose reader does not wait as it does on a phone.
		for (Thread w : Thread.getAllStackTraces().keySet()) if (w.getName().equals("sensitive picture")) w.join();
		try (InputStream in = new FileInputStream(end.getFileDescriptor())) {
			return Sealed.read(in, 1 << 24);
		}
	}

	@Test
	public void keptEncryptedAndGivenWhole() throws Exception {
		open();
		byte[] a = art(0x2266cc);
		copy("a", a, true);
		Clips.Clip x = clips.all.get(0);
		Assert.assertTrue(x.sensitive && x.picture.startsWith(Sealed.NAME) && x.kind() == ClipKind.IMAGE);
		Assert.assertEquals(2, files());
		nothingInClear();
		k.i.contentMimeTypes = new String[] { "image/png" };
		k.captured();
		lay();
		Assert.assertTrue(bar(), bar().contains("Insérer l’image"));
		v.tips.get(0).run();
		Assert.assertArrayEquals("byte for byte", a, given());
		// In another form for a field that asks for it, and still in no file in clear.
		k.i.contentMimeTypes = new String[] { "image/jpeg" };
		sent = null;
		k.picture(x);
		for (int i = 0; i < 200 && sent == null; i++) {
			Thread.sleep(10);
			ShadowLooper.idleMainLooper();
		}
		Assert.assertTrue(sent.getLastPathSegment().startsWith(Sealed.GIVEN));
		byte[] jpeg = given();
		Assert.assertEquals(0xd8, jpeg[1] & 255);
		nothingInClear();
		// Nobody takes it: the clipboard has it, marked as it was, and it is not kept twice.
		k.i.contentMimeTypes = null;
		k.picture(x);
		done();
		ClipDescription d = k.getSystemService(ClipboardManager.class).getPrimaryClip().getDescription();
		Assert.assertTrue(d.getExtras().getBoolean(Clips.SENSITIVE));
		Assert.assertEquals(1, clips.all.size());
	}

	private ImageView shown(View w) {
		if (
			w instanceof ImageView && w.getVisibility() == View.VISIBLE && w.getParent() instanceof ClipCell
		) return (ImageView) w;
		if (w instanceof ViewGroup && w.getVisibility() == View.VISIBLE) for (
			int i = 0;
			i < ((ViewGroup) w).getChildCount();
			i++
		) {
			ImageView f = shown(((ViewGroup) w).getChildAt(i));
			if (f != null) return f;
		}
		return null;
	}

	/** What the first picture in sight draws; an empty one has a drawing without any picture. */
	private Bitmap seen() {
		android.graphics.drawable.BitmapDrawable d = (android.graphics.drawable.BitmapDrawable) shown(fr).getDrawable();
		return d == null ? null : d.getBitmap();
	}

	/** The page shows it a moment later, unless the user masks such copies; it never joins « Mes images », which are in clear. */
	@Test
	public void onThePage() throws Exception {
		open();
		copy("a", art(0x2266cc), true);
		k.clips();
		settle();
		for (int i = 0; i < 200 && seen() == null; i++) {
			Thread.sleep(10);
			settle();
		}
		Assert.assertNotNull(seen());
		shot(fr, "sealed");
		((View) shown(fr).getParent()).performLongClick();
		settle();
		Assert.assertNull(says(fr, "Garder dans mes images"));
		Assert.assertNotNull(says(fr, "Partager"));
		k.close();
		Store.prefs(k).edit().putBoolean(Clips.MASK, true).commit();
		k.i.contentMimeTypes = new String[] { "image/png" };
		k.captured();
		Assert.assertNull(v.tips.get(0).picture);
		k.clips();
		settle();
		Assert.assertNull(shown(fr));
	}

	/** The same time as the other sensitive copies, then its files go, even when no keyboard lives. */
	@Test
	public void goneWithItsFiles() throws Exception {
		open();
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		copy("a", art(1), false);
		Assert.assertTrue("copied in a password field", clips.all.get(0).sensitive);
		copy("b", art(2), true);
		copy("c", art(2), true);
		Assert.assertEquals("the same one once", 2, clips.all.size());
		clips.all.get(1).at -= 61 * 60000;
		clips.tidy();
		Assert.assertEquals(1, clips.all.size());
		Assert.assertEquals(2, files());
		written();
		List<Clips.Clip> left = ClipFile.now(clips.all);
		left.get(0).at -= 61 * 60000;
		k.onDestroy();
		written();
		new Vault(k, Vault.COPIES).write(left);
		new Forget().onReceive(k, new Intent().setAction(Vault.COPIES));
		written();
		Assert.assertEquals(0, files());
	}

	/** Too heavy, no picture, or a phone that cannot encrypt: nothing is written. */
	@Test
	public void refused() throws Exception {
		open();
		copy("a", "no picture".getBytes(), true);
		copy("b", Arrays.copyOf(art(1), Sealed.HEAVIEST + 1), true);
		Vault.box = new Vault.Box() {
			public byte[] seal(byte[] b) {
				throw new IllegalStateException(MARK);
			}

			public byte[] open(byte[] b) throws java.security.GeneralSecurityException {
				throw new java.security.KeyStoreException(MARK);
			}
		};
		copy("c", art(1), true);
		Assert.assertEquals(0, clips.all.size());
		Assert.assertEquals(0, files());
		// One that nothing decrypts any more gives an error to who asks for it, and says no length.
		Clips.pictures(k).mkdirs();
		File lost = new File(Clips.pictures(k), "sealed-2.png");
		Files.write(lost.toPath(), new byte[40]);
		sent = Partage.uri(k, lost);
		Assert.assertEquals(0, given().length);
		boolean told = false;
		for (ShadowLog.LogItem i : ShadowLog.getLogs()) told |= "sensitive picture not given".equals(i.msg);
		Assert.assertTrue(told);
		try (
			android.database.Cursor q = Robolectric.setupContentProvider(Partage.class).query(sent, null, null, null, null)
		) {
			Assert.assertTrue(q.moveToFirst() && q.isNull(1) && q.getString(0).equals("sealed-2.png"));
		}
		File f = new File(k.getCacheDir(), "sealed-1.png");
		Files.write(f.toPath(), new byte[40]);
		Assert.assertNull(Sealed.picture(f));
		for (ShadowLog.LogItem i : ShadowLog.getLogs())
			if ("Clavier".equals(i.tag)) Assert.assertFalse(
				"" + i.msg + i.throwable,
				("" + i.msg + i.throwable).contains(MARK)
			);
	}
}

package keyboard;

import android.content.*;
import android.graphics.*;
import android.net.Uri;
import android.os.PersistableBundle;
import android.text.InputType;
import android.view.*;
import java.io.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The pictures copied in other applications: kept unless turned off, within their limits, and given back whole. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class CopiedPicturesTest extends Bench {

	private Clips clips;

	/** The room left on the phone, in bytes. */
	private void room(long bytes) {
		int block = ShadowStatFs.BLOCK_SIZE;
		ShadowStatFs.registerStats(k.getFilesDir().getPath(), (int) (bytes / block), 0, (int) (bytes / block));
	}

	private void open(boolean on) throws Exception {
		start(1170);
		room(4L << 30);
		Store.prefs(k).edit().putBoolean(ClipPictures.ON, on).commit();
		clips = (Clips) f(k, "clips");
	}

	private static byte[] png(int color, int alpha) throws Exception {
		Bitmap b = Bitmap.createBitmap(900, 600, Bitmap.Config.ARGB_8888);
		b.eraseColor((color & 0xffffff) | (alpha << 24));
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(Bitmap.CompressFormat.PNG, 100, o);
		return o.toByteArray();
	}

	/** Copies these bytes as an application does: an address of its own, and their type. */
	private void copy(String name, String type, byte[] b) throws Exception {
		Uri u = Uri.parse("content://org.photos/" + name);
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(u, () -> new ByteArrayInputStream(b));
		put(new ClipData(new ClipDescription("", new String[] { type }), new ClipData.Item(u)));
	}

	private void put(ClipData d) throws Exception {
		((ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(d);
		ShadowLooper.idleMainLooper();
		done();
	}

	/** Waits for the thread that copies them. */
	private void done() throws Exception {
		java.lang.reflect.Field copied = Clips.class.getDeclaredField("copied"),
			work = ClipPictures.class.getDeclaredField("work");
		copied.setAccessible(true);
		work.setAccessible(true);
		((java.util.concurrent.ExecutorService) work.get(copied.get(clips))).submit(() -> {}).get();
		ShadowLooper.idleMainLooper();
	}

	private int files() {
		String[] l = Clips.pictures(k).list();
		return l == null ? 0 : l.length;
	}

	/** The maintainer's choice: a copied picture is in the history without anything to turn on. */
	@Test
	public void keptFromTheStart() throws Exception {
		start(1170);
		room(4L << 30);
		clips = (Clips) f(k, "clips");
		Assert.assertFalse(Store.prefs(k).contains(ClipPictures.ON));
		copy("a", "image/png", png(0x2266cc, 255));
		Assert.assertEquals(ClipKind.IMAGE, clips.all.get(0).kind());
	}

	@Test
	public void noneOnceTurnedOff() throws Exception {
		open(false);
		copy("a", "image/png", png(0x2266cc, 255));
		Assert.assertEquals(0, clips.all.size());
		Assert.assertEquals(0, files());
	}

	/** The bar offers it where it can be written, the page keeps it, and it comes back byte for byte. */
	@Test
	public void keptAndGiven() throws Exception {
		open(true);
		k.i.contentMimeTypes = new String[] { "image/*" };
		byte[] art = png(0x2266cc, 255);
		copy("a", "image/png", art);
		lay();
		shot(fr, "clip_picture_bar");
		Assert.assertTrue(bar(), bar().startsWith(":Insérer l’image;"));
		Assert.assertEquals("the picture and its cross", 2, v.tips.size());
		sent = null;
		v.tips.get(0).run();
		Assert.assertEquals("", bar());
		Partage p = Robolectric.setupContentProvider(Partage.class);
		Assert.assertEquals("image/png", p.getType(sent));
		try (InputStream in = new FileInputStream(p.openFile(sent, "r").getFileDescriptor())) {
			byte[] b = new byte[art.length];
			Assert.assertEquals(art.length, in.read(b));
			Assert.assertArrayEquals(art, b);
		}
		copy("b", "image/png", png(0xcc6622, 0));
		k.clips();
		settle();
		shot(fr, "clip_pictures");
		Assert.assertTrue(named(fr, "Image, " + ClipTimes.moment(clips.all.get(0).at)) != null);
		Assert.assertTrue(
			"a picture with holes keeps them",
			BitmapFactory.decodeFile(clips.thumbnail(clips.all.get(0)).getPath()).hasAlpha()
		);
		k.close();
		// What is written on the disk is read again by the next keyboard.
		Clips again = new Clips(k, k);
		Assert.assertEquals(2, again.all.size());
		Assert.assertEquals(ClipKind.IMAGE, again.all.get(0).kind());
		again.stop();
		Assert.assertEquals(4, files());
		// Its lines are lost: the names of the files tell what they are.
		written();
		Store.write(Clips.file(k), "[");
		again = new Clips(k, k);
		Assert.assertEquals(2, again.all.size());
		Assert.assertEquals("image/png", again.all.get(1).mime);
		again.stop();
	}

	/** Where no picture can be written it goes to the clipboard, and that copy of our own is not kept again. */
	@Test
	public void notTwice() throws Exception {
		open(true);
		byte[] art = png(0x2266cc, 255);
		copy("a", "image/png", art);
		clips.all.get(0).pinned = true;
		Assert.assertEquals("the application pastes it by itself", "", bar());
		copy("b", "image/png", png(0xcc6622, 255));
		copy("c", "image/png", art);
		Assert.assertEquals(2, clips.all.size());
		Assert.assertTrue("the same picture comes first again, and stays pinned", clips.all.get(0).pinned);
		k.picture(clips.all.get(1));
		done();
		Assert.assertEquals(2, clips.all.size());
		Assert.assertTrue(
			k.getSystemService(ClipboardManager.class).getPrimaryClip().getItemAt(0).getUri().toString().contains("image-")
		);
	}

	/** Some applications put an empty text beside a picture, and others a text for each thing chosen. */
	@Test
	public void severalThings() throws Exception {
		open(true);
		Uri u = Uri.parse("content://org.photos/z");
		byte[] art = png(0x2266cc, 255);
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(u, () -> new ByteArrayInputStream(art));
		put(new ClipData(new ClipDescription("", new String[] { "image/png" }), new ClipData.Item("", null, u)));
		Assert.assertEquals(ClipKind.IMAGE, clips.all.get(0).kind());
		ClipData two = ClipData.newPlainText("", "un");
		two.addItem(new ClipData.Item("deux"));
		put(two);
		Assert.assertEquals("un\ndeux", clips.all.get(0).text);
	}

	@Test
	public void refused() throws Exception {
		open(true);
		// The sensitive ones have an encrypted place otherwise (SealedTest).
		Store.prefs(k).edit().putInt(ClipLimits.SENSITIVE, ClipLimits.NEVER).commit();
		copy("a", "image/png", "no picture at all".getBytes());
		copy("b", "image/png", new byte[0]);
		copy("c", "application/pdf", png(1, 255));
		byte[] cut = java.util.Arrays.copyOf(png(1, 255), 20);
		copy("d", "image/png", cut);
		copy("e", "image/png", java.util.Arrays.copyOf(png(1, 255), (Shared.Defaults.CLIP_PICTURES_EACH << 20) + 1));
		// An address nobody answers for, a file of ours and a plain file.
		put(ClipData.newRawUri("", Uri.parse("file:///data/data/x.png")));
		ClipData secret = new ClipData(
			new ClipDescription("", new String[] { "image/png" }),
			new ClipData.Item(Uri.parse("content://org.photos/s"))
		);
		PersistableBundle x = new PersistableBundle();
		x.putBoolean("android.content.extra.IS_SENSITIVE", true);
		secret.getDescription().setExtras(x);
		byte[] art = png(5, 255);
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(Uri.parse("content://org.photos/s"), () ->
			new ByteArrayInputStream(art)
		);
		put(secret);
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		copy("f", "image/png", art);
		Assert.assertEquals(0, clips.all.size());
		Assert.assertEquals("nothing is left of them", 0, files());
	}

	/** The oldest ones leave, with their files; a pinned one stays, and the texts are not counted. */
	@Test
	public void limits() throws Exception {
		open(true);
		Store.prefs(k).edit().putInt(ClipPictures.MOST, 10).commit();
		copy("0", "image/png", png(1000, 255));
		clips.all.get(0).pinned = true;
		clips.add("un texte");
		for (int i = 1; i <= 12; i++) {
			copy("" + i, "image/png", png(i * 4000, 255));
			Thread.sleep(3); // Their names are their times.
		}
		Assert.assertEquals(12, clips.all.size());
		clips.tidy();
		Assert.assertEquals(22, files());
		Clips.Clip old = clips.all.get(3);
		old.at -= 8L * 86400000;
		clips.all.get(11).at -= 80L * 86400000;
		clips.tidy();
		Assert.assertFalse(clips.all.contains(old));
		Assert.assertEquals(11, clips.all.size());
		Assert.assertEquals(20, files());
		Store.prefs(k).edit().putInt(ClipPictures.DAYS, 0).commit();
		clips.all.get(4).at -= 20L * 86400000;
		clips.tidy();
		Assert.assertEquals(11, clips.all.size());
		Store.prefs(k).edit().putInt("clipDays", -1).commit();
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(0, files());
	}

	/** A copied text stays with no time limit, and so do the screenshots, which weigh with the pictures: no phone is filled. */
	@Test
	public void textsAndScreenshotsHaveNoTimeLimitAtFirst() throws Exception {
		open(true);
		clips.add("il y a un an");
		clips.all.get(0).at -= 365L * 86400000;
		clips.tidy();
		Assert.assertEquals(1, clips.all.size());
		Store.prefs(k).edit().putInt(ClipPictures.TOTAL, 64).commit();
		File shot = new File(k.getCacheDir(), "shot.png");
		java.nio.file.Files.write(shot.toPath(), java.util.Arrays.copyOf(png(7, 255), 20 << 20));
		for (int i = 0; i < 4; i++) {
			Clips.Clip c = clips.expect(shot, "image/png", System.currentTimeMillis() + i);
			c.picture = "capture-" + i + ".png";
			Assert.assertTrue(clips.fill(c, shot));
			clips.keep(c);
		}
		clips.tidy();
		Assert.assertEquals("64 MB hold three of 20, and the text", 4, clips.all.size());
		Assert.assertEquals("il y a un an", clips.all.get(3).text);
	}

	/** The weight of one and of all are the user's choice; « no limit » leaves only the room of the phone. */
	@Test
	public void weights() throws Exception {
		open(true);
		byte[] art = png(7, 255),
			five = java.util.Arrays.copyOf(art, 5 << 20),
			twenty = java.util.Arrays.copyOf(art, 20 << 20);
		Store.prefs(k).edit().putInt(ClipPictures.EACH, 4).commit();
		copy("a", "image/png", five);
		Assert.assertEquals(0, clips.all.size());
		Store.prefs(k)
			.edit()
			.putInt(ClipPictures.EACH, 0)
			.putInt(ClipPictures.TOTAL, 64)
			.putInt(ClipPictures.MOST, 0)
			.commit();
		for (int i = 0; i < 4; i++) {
			twenty[twenty.length - 1] = (byte) i;
			copy("b" + i, "image/png", twenty);
		}
		Assert.assertEquals("64 MB hold three of 20", 3, clips.all.size());
		Store.prefs(k).edit().putInt(ClipPictures.TOTAL, 0).commit();
		twenty[twenty.length - 1] = 9;
		copy("c", "image/png", twenty);
		Assert.assertEquals(4, clips.all.size());
		// A nearly full phone keeps its last room.
		room(210L << 20);
		copy("d", "image/png", java.util.Arrays.copyOf(png(8, 255), 11 << 20));
		Assert.assertEquals(4, clips.all.size());
	}

	@Test
	public void types() throws Exception {
		String[][] all = {
			{ "\u0089PNG\r\n\u001a\nabcd", "png" },
			{ "\u00ff\u00d8\u00ff\u00e0abcdefgh", "jpg" },
			{ "GIF89aabcdefgh", "gif" },
			{ "RIFF1234WEBPVP8 ", "webp" },
			{ "RIFF1234WAVEfmt ", null },
			{ "1234ftypheic1234", "heic" },
			{ "1234ftypmif11234", "heic" },
			{ "1234ftypavif1234", "avif" },
			{ "1234ftypisom1234", null },
			{ "short", null },
		};
		start(1170);
		File f = new File(k.getCacheDir(), "x");
		for (String[] x : all) {
			try (FileOutputStream o = new FileOutputStream(f)) {
				o.write(x[0].getBytes("ISO-8859-1"));
			}
			Assert.assertEquals(x[0], x[1], ClipPictures.end(f));
			if (x[1] != null) Assert.assertTrue(ClipPictures.mime("a." + x[1]).startsWith("image/"));
		}
	}

	/** What the field received, in order: its texts, then « [type] » for a picture it could read. */
	private final java.util.List<String> got = new java.util.ArrayList<>();

	/** A field that takes `most` pictures, then refuses. */
	private void taking(final int most) {
		got.clear();
		k.f = new Fake(new View(k)) {
			int left = most;

			public boolean commitText(CharSequence s, int at) {
				got.add(s.toString());
				return super.commitText(s, at);
			}

			public boolean commitContent(android.view.inputmethod.InputContentInfo x, int f, android.os.Bundle o) {
				if (left-- <= 0) return false;
				got.add(x.getContentUri().getLastPathSegment());
				return true;
			}
		};
	}

	/** Chooses the copies in this order on the page, those out of sight too, and gives them. */
	private void together(String button, int... order) throws Exception {
		ClipPage p = clipPage();
		p.actions(clips.all.get(order[0]), p);
		settle();
		press(p, "En choisir plusieurs");
		for (int i = 1; i < order.length; i++) {
			p.take(clips.all.get(order[i]));
			settle();
		}
		shot(fr, "clip_pictures_together");
		press(p, button);
	}

	private ClipData clipboard() {
		return k.getSystemService(ClipboardManager.class).getPrimaryClip();
	}

	private void three() throws Exception {
		open(true);
		copy("a", "image/png", png(0x2266cc, 255));
		copy("b", "image/png", png(0xcc6622, 255));
		copy("c", "image/png", png(0x22cc66, 255));
		clips.add("un");
		clips.add("deux");
	}

	/** Pictures and texts are chosen together, and all of them reach the field in the order of the choice. */
	@Test
	public void severalGiven() throws Exception {
		three();
		k.i.contentMimeTypes = new String[] { "image/*" };
		taking(9);
		String[] files = { clips.all.get(2).picture, clips.all.get(3).picture, clips.all.get(4).picture };
		together("Coller les 5", 4, 1, 0, 2, 3);
		Assert.assertEquals(java.util.Arrays.asList(files[2], "un\ndeux", files[0], files[1]), got);
		// A touch gives one again: nothing stays chosen.
		got.clear();
		clipCells(clipPage()).get(2).performClick();
		Assert.assertEquals(java.util.Arrays.asList(files[0]), got);
	}

	/** Turned into another form for the field, each one can still be read after the last was given. */
	@Test
	public void severalTurned() throws Exception {
		three();
		k.i.contentMimeTypes = new String[] { "image/jpeg" };
		taking(9);
		together("Coller les 3", 2, 3, 4);
		for (int i = 0; i < 500 && got.size() < 3; i++) {
			Thread.sleep(10);
			ShadowLooper.idleMainLooper();
		}
		Assert.assertEquals(got.toString(), 3, new java.util.HashSet<>(got).size());
		int[] colors = { 0x22cc66, 0xcc6622, 0x2266cc };
		for (int i = 0; i < 3; i++) {
			Assert.assertTrue(got.get(i), got.get(i).endsWith(".jpg"));
			int c = BitmapFactory.decodeFile(new File(k.getCacheDir(), got.get(i)).getPath()).getPixel(5, 5);
			for (int shift = 0; shift < 24; shift += 8) Assert.assertEquals(
				(colors[i] >> shift) & 255,
				(c >> shift) & 255,
				8
			);
		}
		// The next ones take their place.
		k.i.contentMimeTypes = new String[] { "image/jpeg" };
		got.clear();
		together("Coller", 2);
		for (int i = 0; i < 500 && got.isEmpty(); i++) {
			Thread.sleep(10);
			ShadowLooper.idleMainLooper();
		}
		int given = 0;
		for (String n : k.getCacheDir().list()) if (n.startsWith("given-")) given++;
		Assert.assertEquals(1, given);
	}

	/** The field stops taking them, or never did: those left are in the clipboard together, and none is kept twice. */
	@Test
	public void severalLeft() throws Exception {
		three();
		k.i.contentMimeTypes = new String[] { "image/*" };
		taking(1);
		together("Coller les 4", 2, 3, 0, 4);
		Assert.assertEquals(java.util.Arrays.asList(clips.all.get(2).picture, "deux"), got);
		Assert.assertEquals(2, clipboard().getItemCount());
		Assert.assertEquals(clips.all.get(3).picture, clipboard().getItemAt(0).getUri().getLastPathSegment());
		Assert.assertEquals(clips.all.get(4).picture, clipboard().getItemAt(1).getUri().getLastPathSegment());
		Assert.assertEquals("2 images copiées : à coller dans le champ", f(k, "notice"));
		k.i.contentMimeTypes = null;
		together("Coller les 3", 2, 3, 4);
		done();
		Assert.assertEquals(3, clipboard().getItemCount());
		Assert.assertEquals(5, clips.all.size());
		together("Coller", 3);
		Assert.assertEquals(1, clipboard().getItemCount());
		Assert.assertEquals("Image copiée : à coller dans le champ", f(k, "notice"));
	}

	/** Between pictures alone nothing is asked, and a screen reader is told what will be given. */
	@Test
	public void severalSaid() throws Exception {
		three();
		ClipPage p = clipPage();
		clipCells(p).get(2).performLongClick();
		settle();
		press(p, "En choisir plusieurs");
		Assert.assertEquals("Coller l’image choisie", says(p, "Coller").getContentDescription().toString());
		named(p, "Autres actions sur les copies choisies").performClick();
		settle();
		Assert.assertNull(says(p, "Coller ensemble"));
		Assert.assertNotNull(says(p, "Ranger"));
		clipCells(p).get(0).performClick();
		settle();
		Assert.assertEquals("Coller les 2 copies choisies", says(p, "Coller les 2").getContentDescription().toString());
		named(p, "Autres actions sur les copies choisies").performClick();
		settle();
		Assert.assertNotNull(says(p, "Coller ensemble"));
	}

	/** Offered again once the keyboard started anew, small while the user types, and nowhere a picture cannot go. */
	@Test
	public void offeredAgain() throws Exception {
		open(true);
		String[] pictures = { "image/*" };
		k.i.contentMimeTypes = pictures;
		copy("a", "image/png", png(0x2266cc, 255));
		done();
		k.onDestroy();
		start(1170);
		ready();
		k.i.contentMimeTypes = pictures;
		field(InputType.TYPE_CLASS_TEXT);
		k.captured();
		Assert.assertEquals("Insérer l’image", v.tips.get(0).label);
		Assert.assertNotNull("with its drawing", v.tips.get(0).picture);
		k.value("a");
		lay();
		shot(fr, "clip_picture_small");
		Tip small = v.tips.get(v.tips.size() - 1);
		Assert.assertTrue(small.small && small.picture != null && small.icon == null);
		k.i.contentMimeTypes = null;
		k.captured();
		for (Tip t : v.tips) Assert.assertFalse(t.small);
	}

	/** A masked one shows the sign of a picture; once the user wants no private copy in the bar, nothing. */
	@Test
	public void aPrivateOne() throws Exception {
		open(true);
		k.i.contentMimeTypes = new String[] { "image/*" };
		copy("a", "image/png", png(0x2266cc, 255));
		clips.all.get(0).sensitive = true;
		Store.prefs(k).edit().putBoolean(Clips.MASK, true).commit();
		k.value("a");
		Tip small = v.tips.get(v.tips.size() - 1);
		Assert.assertTrue(small.small);
		Assert.assertEquals(Icons.PICTURE, small.icon);
		k.back();
		Store.prefs(k).edit().putBoolean(ClipTips.SECRETS, false).commit();
		k.captured();
		Assert.assertFalse(bar(), bar().contains("Insérer"));
	}

	/** Emptied and taken back, a picture is there once, and so is each of two. */
	@Test
	public void takenBack() throws Exception {
		open(true);
		ClipData two = new ClipData(
			new ClipDescription("", new String[] { "image/png" }),
			new ClipData.Item(Uri.parse("content://org.photos/two"))
		);
		// An item of a copy may be empty.
		two.addItem(new ClipData.Item(""));
		byte[] art = png(5, 255);
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(Uri.parse("content://org.photos/two"), () ->
			new ByteArrayInputStream(art)
		);
		put(two);
		copy("b", "image/png", png(9, 255));
		Assert.assertEquals(2, clips.all.size());
		java.util.List<Clips.Clip> gone = clips.clear(false);
		Assert.assertEquals(0, clips.all.size());
		clips.restore(gone);
		Assert.assertEquals(2, clips.all.size());
	}
}

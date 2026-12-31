package keyboard;

import android.app.AlertDialog;
import android.content.*;
import android.graphics.*;
import android.net.Uri;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.util.List;
import java.util.Map;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The user's own pictures: found by their words, made into stickers, and never asked of any site. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class MemesTest extends Bench {

	private static byte[] bytes(Bitmap b, Bitmap.CompressFormat f) {
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(f, 90, o);
		return o.toByteArray();
	}

	/** A red disc on a plain background. */
	private static Bitmap disc(int back) {
		Bitmap b = Bitmap.createBitmap(800, 600, Bitmap.Config.ARGB_8888);
		b.eraseColor(back);
		Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
		p.setColor(0xffcc2233);
		new Canvas(b).drawCircle(400, 300, 200, p);
		p.setColor(back);
		new Canvas(b).drawCircle(400, 300, 50, p);
		return b;
	}

	private void add(String words, Bitmap b) throws Exception {
		Memes.add(k, new ByteArrayInputStream(bytes(b, Bitmap.CompressFormat.PNG)), words);
	}

	private Gifs open() throws Exception {
		k.tool(9);
		calm();
		return (Gifs) fr.getChildAt(2);
	}

	/** Waits for the threads of the page to have nothing left, then for what they told to be drawn. */
	private void calm() throws Exception {
		settle();
		if (!(fr.getChildAt(2) instanceof Gifs)) return;
		java.lang.reflect.Field f = Gifs.class.getDeclaredField("work");
		f.setAccessible(true);
		java.util.concurrent.ThreadPoolExecutor work = (java.util.concurrent.ThreadPoolExecutor) f.get(fr.getChildAt(2));
		// What is drawn asks for more: the pictures of the cells.
		for (int quiet = 0, i = 0; quiet < 3 && i < 1000; i++) {
			quiet = work.getActiveCount() == 0 && work.getQueue().isEmpty() ? quiet + 1 : 0;
			Thread.sleep(10);
			settle();
		}
	}

	private static GridView grid(View w) {
		if (w instanceof GridView) return (GridView) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			GridView g = grid(((ViewGroup) w).getChildAt(i));
			if (g != null) return g;
		}
		return null;
	}

	/** The button comes with the first picture, the search reads the words, and nothing asks the Internet. */
	@Test
	public void found() throws Exception {
		start(1170);
		Web.net = (a, n) -> {
			throw new AssertionError("asked " + a);
		};
		lay();
		k.tool(9);
		Assert.assertEquals("nothing to show yet", 2, fr.getChildCount());
		add("Chat content", disc(0xffffffff));
		add("Élan perdu", disc(0xff113355));
		after("le chat ");
		// The first word brings the emojis, and the bar then has something to offer.
		for (int i = 0; i < 200 && f(k, "emojis") == null; i++) Thread.sleep(50);
		settle();
		lay();
		shot(fr, "memes_bar");
		Assert.assertFalse(((RectF) g("gifBox")).isEmpty());
		k.f.e.clear();
		Gifs p = open();
		Assert.assertEquals("[Mes images]", sources(p));
		Assert.assertEquals(2, grid(p).getAdapter().getCount());
		shot(fr, "memes");
		Assert.assertNull("no site to name", says(p, "imgflip.com"));
		k.close();
		after("un elan ");
		p = open();
		Assert.assertEquals("the words just typed are searched at once", 0, grid(p).getAdapter().getCount());
		named(p, "Fermer la recherche").performClick();
		calm();
		View field = named(p, "Rechercher dans mes images");
		field.performClick();
		type("ELAN per");
		Thread.sleep(500);
		ShadowLooper.idleMainLooper(1, java.util.concurrent.TimeUnit.SECONDS);
		calm();
		Assert.assertEquals(1, grid(p).getAdapter().getCount());
		k.i.contentMimeTypes = new String[] { "image/*" };
		sent = null;
		grid(p).getChildAt(0).performClick();
		calm();
		Assert.assertTrue("" + sent, sent.getLastPathSegment().endsWith(".png"));
		// With the sites on, they come after.
		Store.prefs(k).edit().putBoolean(Web.ON, true).commit();
		Assert.assertEquals(2, Web.sources(Store.prefs(k)).size());
	}

	private String sources(Gifs p) throws Exception {
		java.lang.reflect.Field f = Gifs.class.getDeclaredField("chips");
		f.setAccessible(true);
		LinearLayout l = (LinearLayout) f.get(p);
		java.util.List<String> names = new java.util.ArrayList<>();
		for (int i = 0; i < l.getChildCount(); i++) names.add("" + ((TextView) l.getChildAt(i)).getText());
		return names.toString();
	}

	/** A long press makes a sticker of it, or takes it out once that is said twice. */
	@Test
	public void actions() throws Exception {
		start(1170);
		add("rond", disc(0xffffffff));
		Gifs p = open();
		grid(p).getChildAt(0).performLongClick();
		settle();
		shot(fr, "memes_menu");
		press(p, "En faire un autocollant");
		calm();
		List<Memes.Meme> l = Memes.all(k);
		Assert.assertEquals(2, l.size());
		Assert.assertEquals("rond autocollant", l.get(0).words);
		calm();
		shot(fr, "memes_sticker");
		// A messenger that takes stickers gets it as one.
		k.i.contentMimeTypes = new String[] { "image/png", Sticker.TYPE };
		grid(p).getChildAt(0).performClick();
		calm();
		Assert.assertTrue("" + sent, sent.getLastPathSegment().endsWith(".webp"));
		p = open();
		grid(p).getChildAt(1).performLongClick();
		settle();
		press(p, "Retirer");
		press(p, "Garder");
		Assert.assertEquals(2, Memes.all(k).size());
		grid(p).getChildAt(1).performLongClick();
		settle();
		press(p, "Retirer");
		press(p, "Retirer");
		calm();
		Assert.assertEquals(1, Memes.all(k).size());
		Assert.assertEquals("the file goes with it", 3, new File(k.getFilesDir(), "memes").list().length);
	}

	@Test
	public void kept() throws Exception {
		start(1170);
		String[] bad = { "pas une image", "" };
		for (String s : bad)
			try {
				Memes.add(k, new ByteArrayInputStream(s.getBytes()), "x");
				Assert.fail(s);
			} catch (IOException e) {
				Assert.assertEquals("ce fichier n’est pas une image", e.getMessage());
			}
		Assert.assertFalse(Memes.any(Store.prefs(k)));
		add(" un ", disc(1));
		add("deux", disc(2));
		String first = Memes.all(k).get(1).file;
		Memes.name(k, first, "trois");
		Assert.assertEquals("trois", Memes.all(k).get(1).words);
		Store.prefs(k).edit().clear().commit();
		Memes.recount(k);
		Assert.assertTrue("settings put back leave the pictures in reach", Memes.any(Store.prefs(k)));
		// The words are lost, the pictures are not.
		Store.write(new File(k.getFilesDir(), "memes/words.json"), "[[");
		Assert.assertEquals(2, Memes.all(k).size());
		Store.write(new File(k.getFilesDir(), "memes/words.json"), "{}");
		Assert.assertEquals(2, Memes.all(k).size());
		Assert.assertEquals("found again the next time", 2, Memes.all(k).size());
		File aside = new File(k.getFilesDir(), "memes/words.json.damaged");
		Assert.assertEquals("[[", Store.text(aside));
		Assert.assertEquals("{}", Store.text(new File(aside.getPath() + "-2")));
		for (Memes.Meme m : Memes.all(k)) Memes.remove(k, m.file);
		Assert.assertFalse("gone with the last picture", aside.exists());
		Assert.assertFalse("the file of the settings holds no picture", Backup.write(k).contains("\"memes\""));
	}

	/** The plain background goes, the inside of the subject stays, and a landscape is left whole. */
	@Test
	public void stickers() throws Exception {
		start(1170);
		byte[] s = Sticker.of(disc(0xfff4f4f4));
		Assert.assertTrue(Sticker.is(s));
		Assert.assertTrue(s.length <= Sticker.HEAVIEST);
		Bitmap b = BitmapFactory.decodeByteArray(s, 0, s.length);
		Assert.assertEquals(0, Color.alpha(b.getPixel(2, 2)));
		Assert.assertEquals("the background is gone", 0, Color.alpha(b.getPixel(40, 40)));
		int top = 0;
		while (Color.alpha(b.getPixel(256, top)) < 200) top++;
		Assert.assertTrue("the subject fills it: " + top, top < 30);
		Assert.assertTrue("a white edge", Color.green(b.getPixel(256, top + 2)) > 180);
		Assert.assertTrue("the subject", Color.red(b.getPixel(256, 170)) > 150 && Color.green(b.getPixel(256, 170)) < 90);
		Assert.assertEquals("the hole in its middle is no background", 255, Color.alpha(b.getPixel(256, 256)));
		ImageView seen = new ImageView(k);
		seen.setBackgroundColor(0xff336699);
		seen.setImageBitmap(b);
		seen.layout(0, 0, Sticker.SIDE, Sticker.SIDE);
		shot(seen, "sticker");

		// Nearly as large as the picture, it is not cropped: its place in the frame stays.
		Bitmap wide = Bitmap.createBitmap(400, 100, Bitmap.Config.ARGB_8888);
		wide.eraseColor(0xffffffff);
		Paint blue = new Paint();
		blue.setColor(0xff0000ff);
		new Canvas(wide).drawRect(10, 30, 390, 60, blue);
		Assert.assertTrue(Sticker.is(Sticker.of(wide)));

		Bitmap land = Bitmap.createBitmap(300, 200, Bitmap.Config.ARGB_8888);
		Paint p = new Paint();
		p.setShader(new LinearGradient(0, 0, 300, 200, 0xff000000, 0xffffffff, Shader.TileMode.CLAMP));
		new Canvas(land).drawPaint(p);
		int[] all = new int[300 * 200];
		land.getPixels(all, 0, 300, 0, 0, 300, 200);
		Assert.assertFalse(Sticker.cut(all, 300, 200));
		// A page of one color is no background: nothing would be left.
		java.util.Arrays.fill(all, 0xff00ff00);
		Assert.assertFalse(Sticker.cut(all, 300, 200));
		Assert.assertEquals(0xff00ff00, all[0]);
		Assert.assertFalse(Sticker.is(bytes(land, Bitmap.CompressFormat.PNG)));
		Assert.assertFalse(Sticker.is(bytes(land, Bitmap.CompressFormat.WEBP)));
		// Noise everywhere: it weighs the most a picture can, and still fits.
		java.util.Random r = new java.util.Random(1);
		for (int i = 0; i < all.length; i++) all[i] = 0xff000000 | r.nextInt(1 << 24);
		land.setPixels(all, 0, 300, 0, 0, 300, 200);
		Assert.assertTrue(Sticker.of(land).length <= Sticker.HEAVIEST);
	}

	/** Chosen in the settings: the same words for all, then each has its own, or goes. */
	@Test
	public void settings() throws Exception {
		Reglages a = page();
		Robolectric.flushForegroundThreadScheduler();
		ClipData d = null;
		for (int i = 0; i < 2; i++) {
			Uri u = Uri.parse("content://org.photos/" + i);
			byte[] b = bytes(disc(i), Bitmap.CompressFormat.JPEG);
			Shadows.shadowOf(a.getContentResolver()).registerInputStreamSupplier(u, () -> new ByteArrayInputStream(b));
			if (d == null) d = ClipData.newRawUri("", u);
			else d.addItem(new ClipData.Item(u));
		}
		Uri gone = Uri.parse("content://org.photos/gone");
		Shadows.shadowOf(a.getContentResolver()).registerInputStreamSupplier(gone, () ->
			new InputStream() {
				public int read() throws IOException {
					throw new IOException("effacée");
				}
			}
		);
		d.addItem(new ClipData.Item(gone));
		Intent chosen = new Intent();
		chosen.setClipData(d);
		a.onActivityResult(MemesPage.ASKED, android.app.Activity.RESULT_OK, chosen);
		AlertDialog w = (AlertDialog) ShadowDialog.getLatestDialog();
		field(w.getWindow().getDecorView()).setText("vacances");
		w.getButton(DialogInterface.BUTTON_POSITIVE).performClick();
		away();
		Assert.assertTrue(ShadowToast.getTextOfLatestToast(), ShadowToast.getTextOfLatestToast().startsWith("2 sur 3"));
		Assert.assertEquals("vacances", Memes.all(a).get(1).words);
		shown(a, Reglages.GIFS, "settings_gifs");
		Store.prefs(a).edit().putBoolean(ClipPictures.ON, true).commit();
		shown(a, Reglages.CLIPS, "settings_clips");
		MemesPage p = new MemesPage(
			a,
			new Ui(a),
			new Act() {
				void run() {}
			}
		);
		java.lang.reflect.Method all = MemesPage.class.getDeclaredMethod("all");
		all.setAccessible(true);
		all.invoke(p);
		ListView l =
			((AlertDialog) ShadowDialog.getLatestDialog()).findViewById(android.R.id.custom) == null
				? null
				: list(((AlertDialog) ShadowDialog.getLatestDialog()).getWindow().getDecorView());
		Assert.assertEquals(2, l.getAdapter().getCount());
		View row = l.getAdapter().getView(0, null, l);
		Assert.assertEquals("vacances", ((TextView) ((ViewGroup) row).getChildAt(1)).getText());
		l.performItemClick(row, 0, 0);
		w = (AlertDialog) ShadowDialog.getLatestDialog();
		field(w.getWindow().getDecorView()).setText("mer");
		w.getButton(DialogInterface.BUTTON_POSITIVE).performClick();
		away();
		Assert.assertEquals("mer", Memes.all(a).get(0).words);
		all.invoke(p);
		l = list(((AlertDialog) ShadowDialog.getLatestDialog()).getWindow().getDecorView());
		l.performItemClick(row, 0, 0);
		((AlertDialog) ShadowDialog.getLatestDialog()).getButton(DialogInterface.BUTTON_NEUTRAL).performClick();
		away();
		Assert.assertEquals(1, Memes.all(a).size());
	}

	/** A choice of file given up, or that comes back with nothing, changes nothing and opens no window. */
	@Test
	public void nothingChosen() throws Exception {
		Reglages a = page();
		Map<String, ?> before = Store.prefs(a).getAll();
		int ok = android.app.Activity.RESULT_OK,
			no = android.app.Activity.RESULT_CANCELED;
		for (int asked : new int[] { MemesPage.ASKED, 1 }) {
			a.onActivityResult(asked, no, null);
			a.onActivityResult(asked, no, new Intent());
			a.onActivityResult(asked, ok, null);
			a.onActivityResult(asked, ok, new Intent());
		}
		away();
		Assert.assertEquals(before, Store.prefs(a).getAll());
		Assert.assertEquals(0, Memes.all(a).size());
		Assert.assertNull(ShadowDialog.getLatestDialog());
	}

	/** Draws the whole length of a page of the settings. */
	private void shown(Reglages a, int page, String name) throws Exception {
		a.show(page);
		ShadowLooper.idleMainLooper();
		java.lang.reflect.Field f = Reglages.class.getDeclaredField("scroll");
		f.setAccessible(true);
		View all = ((ViewGroup) f.get(a)).getChildAt(0);
		all.measure(View.MeasureSpec.makeMeasureSpec(1170, View.MeasureSpec.EXACTLY), 0);
		all.layout(0, 0, 1170, all.getMeasuredHeight());
		all.setBackgroundColor(Palette.of(a).page);
		shot(all, name);
	}

	/** Waits for the threads a touch starts: the button of a window only acts on the next turn of the main thread. */
	private static void away() throws Exception {
		ShadowLooper.idleMainLooper();
		for (Thread t : Thread.getAllStackTraces().keySet())
			if (t.getName().equals("pictures") || t.getName().equals("picture")) t.join();
		ShadowLooper.idleMainLooper();
	}

	private static EditText field(View w) {
		if (w instanceof EditText) return (EditText) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			EditText e = field(((ViewGroup) w).getChildAt(i));
			if (e != null) return e;
		}
		return null;
	}

	private static ListView list(View w) {
		if (w instanceof ListView) return (ListView) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			ListView e = list(((ViewGroup) w).getChildAt(i));
			if (e != null) return e;
		}
		return null;
	}

	/** A field that refuses the form of a picture gets it in one it takes; where none is taken, it is copied. */
	@Test
	public void inAnotherForm() throws Exception {
		start(1170);
		Bitmap b = disc(0x00000000);
		File f = new File(k.getCacheDir(), "a.webp");
		try (FileOutputStream o = new FileOutputStream(f)) {
			o.write(bytes(b, Bitmap.CompressFormat.WEBP));
		}
		Clips c = (Clips) f(k, "clips");
		c.add(f, "image/webp");
		String[][] all = {
			{ "image/png", "png" },
			{ "image/jpeg", "jpg" },
			{ "image/webp", "webp" },
		};
		for (String[] x : all) {
			k.i.contentMimeTypes = new String[] { x[0] };
			sent = null;
			k.picture(c.all.get(0));
			away();
			Assert.assertTrue(x[0] + " " + sent, sent.getLastPathSegment().endsWith(x[1]));
			if (x[1].equals("jpg")) {
				Bitmap made = BitmapFactory.decodeFile(new File(k.getCacheDir(), sent.getLastPathSegment()).getPath());
				Assert.assertTrue("what was empty is white", Color.green(made.getPixel(2, 2)) > 240);
			}
		}
		k.i.contentMimeTypes = new String[] { "text/plain" };
		sent = null;
		k.picture(c.all.get(0));
		away();
		Assert.assertNull(sent);
		Assert.assertEquals("Capture copiée : à coller dans le champ", f(k, "notice"));
	}

	/** A picture turned for one field never lands in the next one, and one that cannot be turned is copied as it is. */
	@Test
	public void turnedForItsFieldOnly() throws Exception {
		start(1170);
		File f = new File(k.getCacheDir(), "a.webp");
		try (FileOutputStream o = new FileOutputStream(f)) {
			o.write(bytes(disc(0xffffffff), Bitmap.CompressFormat.WEBP));
		}
		Clips c = (Clips) f(k, "clips");
		c.add(f, "image/webp");
		k.i.contentMimeTypes = new String[] { "image/png" };
		sent = null;
		k.picture(c.all.get(0));
		k.onFinishInput();
		k.onStartInput(k.i, false);
		away();
		Assert.assertNull("the field was left meanwhile", sent);

		Store.write(c.picture(c.all.get(0)), "no picture any more");
		k.picture(c.all.get(0));
		k.onFinishInput();
		k.onStartInput(k.i, false);
		away();
		Assert.assertEquals("", f(k, "notice"));
		k.picture(c.all.get(0));
		away();
		Assert.assertNull(sent);
		Assert.assertEquals("Capture copiée : à coller dans le champ", f(k, "notice"));
	}

	/** A sticker is a plain picture where no sticker is taken. */
	@Test
	public void stickerAsAPicture() throws Exception {
		start(1170);
		k.i.contentMimeTypes = new String[] { "image/png" };
		sent = null;
		k.picture(Sticker.of(disc(0xffffffff)));
		away();
		Assert.assertTrue("" + sent, sent.getLastPathSegment().endsWith(".png"));
	}

	/** A copied picture is kept with words from its page. */
	@Test
	public void fromTheCopies() throws Exception {
		start(1170);
		File f = new File(k.getCacheDir(), "a.png");
		try (FileOutputStream o = new FileOutputStream(f)) {
			o.write(bytes(disc(0xff00aa00), Bitmap.CompressFormat.PNG));
		}
		((Clips) f(k, "clips")).add(f, "image/png");
		k.clips();
		settle();
		View p = fr.getChildAt(2);
		cell(p).performLongClick();
		settle();
		press(p, "Garder dans mes images");
		type("rond vert");
		press(p, "Enregistrer");
		away();
		settle();
		Assert.assertNotNull(says(p, "Gardée dans « Mes images »"));
		Assert.assertEquals("rond vert", Memes.all(k).get(0).words);
	}

	private static ClipCell cell(View w) {
		if (w instanceof ClipCell && w.getVisibility() == View.VISIBLE) return (ClipCell) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			ClipCell c = cell(((ViewGroup) w).getChildAt(i));
			if (c != null) return c;
		}
		return null;
	}

	/** The words are lost and no others can be written: the pictures are there all the same. */
	@Test
	public void picturesStayWhenTheirWordsCannotBeWritten() throws Exception {
		start(1170);
		File f = new File(k.getFilesDir(), "memes");
		Assert.assertTrue(f.isDirectory() || f.mkdir());
		Store.write(new File(f, "meme-7.png"), "x");
		Store.write(new File(f, "words.json"), "[[");
		Assert.assertTrue(new File(f, "words.part").mkdir());
		List<Memes.Meme> all = Memes.all(k);
		Assert.assertEquals(1, all.size());
		Assert.assertEquals("meme-7.png", all.get(0).file);
		Assert.assertFalse(new File(f, "words.json").exists());
	}
}

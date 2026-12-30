package keyboard;

import static org.junit.Assert.*;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.drawable.Drawable;
import java.io.*;
import java.nio.file.Files;
import java.util.*;
import org.junit.*;
import org.robolectric.*;

/** The words, the pictures and the emojis where nothing answers: a word sent away, a file that left, a set without one. */
public class EdgePartsTest extends Bench {

	private final Context c = RuntimeEnvironment.getApplication();

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	// ----- Learned words -----

	/** A word sent away is offered nowhere, however often it was typed. */
	@Test
	public void aWordSentAway() {
		Learned l = new Learned(c);
		l.add("Zorglub", 9);
		l.add("Bidule", 9);
		assertTrue(l.owns("Zorglub"));
		assertFalse(l.owns("inconnu"));
		l.ban("zorglub");
		l.add("Zorglub", 9);
		l.ban("zorglub");
		assertFalse(l.owns("Zorglub"));
		assertEquals("[Bidule]", l.known().toString());
		assertEquals(1, l.all().size());
		assertEquals("[]", l.suggest("zorg", 5).toString());
		prefs().edit().putInt(Learned.TIMES, 10).commit();
		assertFalse("not typed often enough yet", l.owns("Bidule"));
	}

	/** Two words parted once stay so, twice changes nothing, and nothing is kept while nothing may be learned. */
	@Test
	public void twoWordsParted() {
		Learned l = new Learned(c);
		l.part("peut etre");
		l.part("Peut etre");
		assertTrue(l.parts("PEUT ETRE"));
		prefs().edit().putBoolean(Learned.ON, false).commit();
		l.part("tout le");
		assertFalse(l.parts("tout le"));
		assertEquals("[]", l.next("bonjour ", 3).toString());
	}

	/** Nothing follows a text that does not end with a word and its space. */
	@Test
	public void whatFollowsNoWord() {
		Learned l = new Learned(c);
		for (int i = 0; i < 5; i++) l.typed("Bonjour Zorglub");
		assertEquals("[Zorglub]", l.next("bonjour ", 3).toString());
		for (String s : new String[] { "bonjour", " ", "bonjour ! ", "" }) assertEquals(s, "[]", l.next(s, 3).toString());
	}

	// ----- Emojis -----

	/** A phone whose font lacks an emoji, or one of its tones, never gets it. */
	@Test
	public void whatAFontCannotDraw() {
		Emoji.Catalog all = new Emoji.Catalog(
			"# version\n# Gens\n👋\tmain\t👋🏻 👋🏿\n👍\tpouce\t👍🏻\n🫠\tfond",
			s -> !s.equals("🫠") && !s.equals("👋🏿") && !s.equals("👍🏻")
		);
		assertNull(all.get("🫠"));
		assertNull(all.get("jamais"));
		assertEquals("[👋, 👋🏻]", all.tones(all.get("👋")).toString());
		assertEquals("no tone, no choice", "[]", all.tones(all.get("👍")).toString());
		assertEquals(
			"nothing is named before the words are read",
			"[]",
			all.named("main", new EmojiUses(prefs()), 3).toString()
		);
		all.words("main;salut|bonjour\npouce|\nfond|");
		assertEquals(1, all.named("salut", new EmojiUses(prefs()), 3).size());
		assertEquals("[]", all.named("ma", new EmojiUses(prefs()), 3).toString());
	}

	// ----- Copies -----

	/** An application that is not there has no icon, its name is its package, and one that is keeps its own. */
	@Test
	public void theIconOfAnApplication() {
		ClipApps apps = new ClipApps(c);
		assertNull(apps.icon("", 10));
		assertNull(apps.icon("not.installed", 10));
		assertNull("asked again", apps.icon("not.installed", 10));
		assertEquals("not.installed", ClipApps.label(c, "not.installed"));
		assertEquals("", ClipApps.label(c, ""));
		Shadows.shadowOf(c.getPackageManager()).setApplicationIcon(
			c.getPackageName(),
			c.getDrawable(android.R.drawable.ic_menu_add)
		);
		Drawable own = apps.icon(c.getPackageName(), 24);
		assertNotNull(own);
		assertEquals(24, own.getBounds().width());
		assertNotSame("each cell sizes its own", own, apps.icon(c.getPackageName(), 48));
		assertEquals(24, own.getBounds().width());
		// One that no other drawing can be made from.
		Drawable alone = new Drawable() {
			public void draw(Canvas x) {}

			public void setAlpha(int a) {}

			public void setColorFilter(android.graphics.ColorFilter f) {}

			public int getOpacity() {
				return 0;
			}
		};
		Shadows.shadowOf(c.getPackageManager()).setApplicationIcon("drawn.alone", alone);
		assertSame(alone, apps.icon("drawn.alone", 30));
		assertEquals(30, alone.getBounds().height());
	}

	/** A picture that is none is not kept in memory: it is read again once it is there. */
	@Test
	public void aPictureThatComesLate() throws Exception {
		ClipApps apps = new ClipApps(c);
		File f = new File(c.getFilesDir(), "copie.png");
		assertNull(apps.picture(f));
		List<Bitmap> seen = new ArrayList<>();
		apps.picture(f, seen::add);
		idle();
		assertEquals("nothing to show", 0, seen.size());
		try (OutputStream o = new FileOutputStream(f)) {
			disc(20, 20).compress(Bitmap.CompressFormat.PNG, 100, o);
		}
		Bitmap b = apps.picture(f);
		assertEquals(20, b.getWidth());
		assertSame("read once", b, apps.picture(f));
		apps.picture(f, seen::add);
		assertSame("known: at once", b, seen.get(0));
	}

	private static Bitmap disc(int w, int h) {
		Bitmap b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
		Paint p = new Paint();
		p.setColor(0xff3355aa);
		new Canvas(b).drawCircle(w / 2f, h / 2f, Math.min(w, h) / 3f, p);
		return b;
	}

	// ----- Pictures kept to be sent -----

	/** Two pictures kept in the same moment have two files; one that is no picture leaves nothing behind. */
	@Test
	public void twoPicturesAtOnce() throws Exception {
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		disc(40, 40).compress(Bitmap.CompressFormat.PNG, 100, o);
		Memes.Meme a = Memes.add(c, new ByteArrayInputStream(o.toByteArray()), "un"),
			b = Memes.add(c, new ByteArrayInputStream(o.toByteArray()), "deux");
		assertNotEquals(a.file, b.file);
		assertEquals(2, Memes.all(c).size());
		try {
			Memes.add(c, new ByteArrayInputStream("rien".getBytes()), "trois");
			fail();
		} catch (IOException e) {
			assertEquals("ce fichier n’est pas une image", e.getMessage());
		}
		assertEquals(2, Memes.all(c).size());
		Memes.name(c, b.file, " trois ");
		assertEquals("trois", Memes.all(c).get(0).words);
		assertEquals("un", Memes.all(c).get(1).words);
		Memes.remove(c, "inconnu");
		assertEquals(2, Memes.all(c).size());
	}

	/** A sticker is a picture of one size in one form, and light. */
	@Test
	public void whatIsASticker() throws Exception {
		assertFalse("too heavy", Sticker.is(new byte[Sticker.HEAVIEST + 1]));
		int[][] sizes = {
			{ 512, 512, 1 },
			{ 512, 300, 0 },
			{ 300, 512, 0 },
		};
		for (int[] s : sizes) {
			ByteArrayOutputStream o = new ByteArrayOutputStream();
			disc(s[0], s[1]).compress(Bitmap.CompressFormat.WEBP, 50, o);
			assertEquals(s[0] + "x" + s[1], s[2] == 1, Sticker.is(o.toByteArray()));
			o.reset();
			disc(s[0], s[1]).compress(Bitmap.CompressFormat.PNG, 50, o);
			assertFalse(Sticker.is(o.toByteArray()));
		}
	}

	/** What is too detailed at its finest is packed coarser, until it weighs little enough. */
	@Test
	public void aStickerWithTooMuchDetail() throws Exception {
		Bitmap b = Bitmap.createBitmap(512, 512, Bitmap.Config.ARGB_8888);
		int[] p = new int[512 * 512];
		Random r = new Random(4);
		for (int i = 0; i < p.length; i++) p[i] = 0xff000000 | r.nextInt(1 << 24);
		b.setPixels(p, 0, 512, 0, 0, 512, 512);
		try {
			assertTrue(Sticker.of(b).length <= Sticker.HEAVIEST);
		} catch (IOException e) {
			assertEquals("image trop détaillée pour un autocollant", e.getMessage());
		}
		// A subject as wide as the picture and low in it is not made larger.
		Bitmap wide = Bitmap.createBitmap(400, 400, Bitmap.Config.ARGB_8888);
		wide.eraseColor(0xfff4f4f4);
		Paint ink = new Paint();
		ink.setColor(0xff3355aa);
		new Canvas(wide).drawRect(10, 180, 390, 220, ink);
		assertTrue(Sticker.is(Sticker.of(wide)));
	}

	// ----- The words of a finger that draws -----

	/** Nothing is found before the words are read, and words that no longer read leave the others. */
	@Test
	public void drawnWordsThatAreNotThere() throws Exception {
		Drawn d = new Drawn(c);
		assertEquals("[]", d.find(new float[0], new float[0], 0, null, "", null).toString());
		d.refresh(true);
		prefs()
			.edit()
			.putBoolean(Drawn.ON, true)
			.putBoolean(Predictor.LANGUAGE + "en", false)
			.commit();
		Files.write(new File(c.getFilesDir(), "words-es-test.gz").toPath(), new byte[] { 1, 2, 3 });
		prefs()
			.edit()
			.putBoolean(Predictor.LANGUAGE + "es", true)
			.commit();
		d.refresh(true);
		java.lang.reflect.Field f = Drawn.class.getDeclaredField("trees");
		f.setAccessible(true);
		Object first = f.get(d);
		assertEquals("French alone", 1, ((Object[]) ((java.util.concurrent.Future<?>) first).get()).length);
		d.refresh(false);
		assertSame("read once", first, f.get(d));
	}

	// ----- The correction of what was erased -----

	/** A letter erased twice was meant; a slip after letters that are gone is forgotten. */
	@Test
	public void slipsThatAreForgotten() throws Exception {
		Predictor p = new Predictor(c);
		java.lang.reflect.Field f = Predictor.class.getDeclaredField("slips");
		f.setAccessible(true);
		List<?> slips = (List<?>) f.get(p);
		float[] at = { 1, 1 };
		p.slip(at);
		assertEquals("no letter yet", 0, slips.size());
		for (String x : "abc".split("")) p.touch(x, 0, 0);
		p.slip(at);
		assertEquals(1, slips.size());
		p.erase(null);
		assertEquals("it stood after the letter erased", 0, slips.size());
		p.touch("c", 0, 0);
		p.erase(at);
		assertEquals(1, slips.size());
		p.erase(at);
		assertEquals("erased twice", 0, slips.size());
		p.erase(null);
		p.erase(null);
		assertEquals(0, slips.size());
	}
}

package keyboard;

import android.app.*;
import android.content.*;
import android.graphics.*;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.nio.file.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The styles of emojis: chosen, fetched, drawn, and what the phone draws in their place. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class EmojiStyleTest extends Options {

	/** A set of three emojis, each a plain square: 😀 red, ❤️ blue, 👨‍👩‍👧 green, made by emoji_font.py. */
	private static final File SQUARES = new File("tests/data/squares.ttf");
	private static final String FACE = "\uD83D\uDE00",
		HEART = "\u2764\uFE0F",
		FAMILY = "\uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC67",
		COUPLE = "\uD83D\uDC68\u200D\uD83D\uDC69\u200D\uD83D\uDC66",
		ROCKET = "\uD83D\uDE80";
	private final List<String> asked = new ArrayList<>();

	@After
	public void phoneAgain() {
		EmojiStyle.changed = EmojiStyle.arrived = null;
		EmojiStyle.inside = null;
		Context c = RuntimeEnvironment.getApplication();
		Store.prefs(c).edit().remove(EmojiStyle.STYLE).commit();
		EmojiStyle.open(c);
	}

	/** Publishes a font as the only set. */
	private void publish(byte[] font, String digest) {
		EmojiStyle.list =
			"https://example.org/\ncarres\tcarres.ttf\t" + font.length + "\t" + digest + "\tCarrés\tNous\t42\n";
		Web.net = (address, most) -> {
			asked.add(address);
			return font;
		};
	}

	private static String digest(byte[] b) throws Exception {
		return FileCatalog.digest(b);
	}

	/** The color in the middle of an emoji as a cell of the page draws it. */
	private int drawn(String emoji) {
		EmojiRows.Cell cell = new EmojiRows.Cell(k, new EmojiRows.Brush(k, v.colors));
		cell.write(emoji);
		cell.measure(
			View.MeasureSpec.makeMeasureSpec(144, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(144, View.MeasureSpec.EXACTLY)
		);
		cell.layout(0, 0, 144, 144);
		return AccessTest.drawn(cell).getPixel(72, 72);
	}

	private static final int RED = 0xffff0000,
		BLUE = 0xff0000ff,
		GREEN = 0xff00ff00;

	/** Chosen in the settings, a set comes, draws the emojis it has, and leaves the others to the phone. */
	@Test
	public void chosenSet() throws Exception {
		open(1170);
		byte[] font = Files.readAllBytes(SQUARES.toPath());
		publish(font, digest(font));
		a = page();
		press(Reglages.THEME, "Style des emojis");
		View all = dialog().getWindow().getDecorView();
		Assert.assertNotNull(find(all, TextView.class, "✓ Celui du téléphone"));
		Assert.assertNotNull(find(all, TextView.class, "0,0 Mo, 42 % des emojis\nNous"));
		find(all, LinearLayout.class, "Carrés, 0,0 Mo, 42 % des emojis, Nous").performClick();
		came();
		settle(a);
		Assert.assertEquals(Collections.singletonList("https://example.org/carres.ttf"), asked);
		Assert.assertEquals("", EmojiStyle.status(k));
		Assert.assertEquals(RED, drawn(FACE));
		Assert.assertEquals(BLUE, drawn(HEART));
		Assert.assertEquals(GREEN, drawn(FAMILY));
		Assert.assertNull("a family it has in pieces only", EmojiStyle.of(COUPLE));
		int phone = drawn(ROCKET);
		Assert.assertTrue(phone != RED && phone != BLUE && phone != GREEN);
		// The phone again: the font leaves its place.
		press(Reglages.THEME, "Style des emojis");
		find(
			dialog().getWindow().getDecorView(),
			LinearLayout.class,
			"Celui du téléphone, Ceux qu’Android dessine déjà"
		).performClick();
		settle(a);
		EmojiStyle.open(k);
		Assert.assertNull(EmojiStyle.of(FACE));
		for (File f : k.getFilesDir().listFiles()) Assert.assertFalse(f.getName(), f.getName().startsWith("emojis-"));
	}

	/** A complete application draws with the set at once, asks nobody for it, and drops the one a light application brought. */
	@Test
	public void carriedSet() throws Exception {
		open(1170);
		byte[] font = Files.readAllBytes(SQUARES.toPath());
		publish(font, digest(font));
		p.edit().putString(EmojiStyle.STYLE, "carres").commit();
		came();
		Assert.assertEquals(1, asked.size());
		complete();
		List<String> opened = new ArrayList<>();
		EmojiStyle.inside = id -> {
			opened.add(id);
			return new Typeface.Builder(SQUARES).build();
		};
		EmojiStyle.sync(k);
		came();
		for (File f : k.getFilesDir().listFiles()) Assert.assertFalse(f.getName(), f.getName().startsWith("emojis-"));
		EmojiStyle.open(k);
		Assert.assertEquals(RED, drawn(FACE));
		EmojiStyle.open(k);
		Assert.assertEquals("read once", Collections.singletonList("carres"), opened);
		Assert.assertEquals("", EmojiStyle.status(k));
		p.edit().putString(EmojiStyle.STYLE, EmojiStyle.PHONE).commit();
		settle();
		EmojiStyle.open(k);
		Assert.assertNull(EmojiStyle.of(FACE));
		a = page();
		press(Reglages.THEME, "Style des emojis");
		find(dialog().getWindow().getDecorView(), LinearLayout.class, "Carrés, 42 % des emojis, Nous").performClick();
		settle(a);
		EmojiStyle.open(k);
		Assert.assertEquals("worn at once", GREEN, drawn(FAMILY));
		Assert.assertEquals("asked for nothing more", 1, asked.size());
		Assert.assertEquals(2, opened.size());
	}

	/** A complete application built without its fonts, as those of the tests: the phone draws. */
	@Test
	public void aSetItLacks() throws Exception {
		open(1170);
		publish(new byte[] { 1 }, "none");
		complete();
		p.edit().putString(EmojiStyle.STYLE, "carres").commit();
		EmojiStyle.open(k);
		Assert.assertNull(EmojiStyle.of(FACE));
		Assert.assertTrue(asked.toString(), asked.isEmpty());
	}

	/** Makes this application one that carries its files; the next test forgets it. */
	private void complete() {
		LanguageFiles.inside = new LanguageFiles.Inside() {
			@Override
			public String[] names() {
				return new String[] { Shared.LanguageFiles.CATALOG_FILE };
			}

			@Override
			public InputStream open(String name) throws IOException {
				throw new IOException("only its emojis are read here");
			}
		};
		LanguageFiles.forget();
	}

	/** The keyboard that is open follows the choice: its page, its suggestions and its keys. */
	@Test
	public void everywhere() throws Exception {
		open(1170);
		k.emojis();
		settle();
		byte[] font = Files.readAllBytes(SQUARES.toPath());
		publish(font, digest(font));
		p.edit().putString(EmojiStyle.STYLE, "carres").commit();
		came();
		Assert.assertEquals(RED, drawn(FACE));
		named(fr.getChildAt(2), "Smileys et émotions").performClick();
		settle();
		lay();
		Assert.assertTrue("the open page has it", count(AccessTest.drawn(fr.getChildAt(2)), RED) > 500);
		k.close();
		k.back();
		ready();
		after("coeur");
		lay();
		Assert.assertTrue("a suggestion has it", count(shown(), BLUE) > 200);
		EmojiStyle.arrived = null;
	}

	private Bitmap shown() {
		return AccessTest.drawn(fr);
	}

	private static int count(Bitmap b, int color) {
		int n = 0;
		int[] all = new int[b.getWidth() * b.getHeight()];
		b.getPixels(all, 0, b.getWidth(), 0, 0, b.getWidth(), b.getHeight());
		for (int x : all) if (x == color) n++;
		return n;
	}

	/** What came is not the font expected, or the network gives nothing: the phone draws, and the page says why. */
	@Test
	public void damaged() throws Exception {
		open(1170);
		byte[] font = Files.readAllBytes(SQUARES.toPath());
		publish(font, digest(new byte[] { 1 }));
		p.edit().putString(EmojiStyle.STYLE, "carres").commit();
		came();
		Assert.assertEquals("Emojis reçus abîmés : nouvel essai bientôt", EmojiStyle.status(k));
		EmojiStyle.open(k);
		Assert.assertNull(EmojiStyle.of(FACE));
		Web.net = (address, most) -> {
			throw new IOException("no network");
		};
		EmojiStyle.sync(k);
		came();
		Assert.assertEquals("Emojis en attente du réseau", EmojiStyle.status(k));
		Web.net = (address, most) -> {
			throw new Web.Refused(404);
		};
		EmojiStyle.sync(k);
		came();
		Assert.assertEquals("Emojis pas encore publiés : nouvel essai bientôt", EmojiStyle.status(k));
		Assert.assertFalse(new File(k.getFilesDir(), "emojis.part").exists());
	}

	private String chosen() throws Exception {
		EmojiStyle.sync(k);
		came();
		return EmojiStyle.status(k);
	}

	/** Whatever stops the font, the page says it, and the phone draws meanwhile. */
	@Test
	public void whatStopsIt() throws Exception {
		open(1170);
		byte[] font = Files.readAllBytes(SQUARES.toPath());
		publish(font, digest(font));
		Web.Net gives = Web.net;
		String blocked = "Ce réseau bloque le téléchargement des emojis : nouvel essai bientôt",
			full = "Plus de place pour les emojis : nouvel essai bientôt";
		p.edit().putString(EmojiStyle.STYLE, "carres").commit();
		came();
		File there = null;
		for (File f : k.getFilesDir().listFiles()) if (f.getName().startsWith("emojis-")) there = f;
		Assert.assertTrue(there.delete());
		for (IOException refusal : new IOException[] {
			new Web.Refused(403),
			new javax.net.ssl.SSLHandshakeException("the certificate of the company"),
		}) {
			Web.net = (address, most) -> {
				throw refusal;
			};
			Assert.assertEquals(blocked, chosen());
		}
		Web.net = gives;
		// No room for the file, then none under its name.
		for (File place : new File[] { new File(k.getFilesDir(), "emojis.part"), there }) {
			File taken = new File(place, "taken");
			Assert.assertTrue(taken.mkdirs());
			Assert.assertEquals(full, chosen());
			Assert.assertTrue(taken.delete() && (place.delete() || !place.exists()));
		}
		Assert.assertThrows(Downloads.Full.class, () -> Downloads.written(new File("/dev/full")).write(new byte[1]));
		org.robolectric.shadows.ShadowConnectivityManager phone = Shadows.shadowOf(
			(android.net.ConnectivityManager) k.getSystemService(Context.CONNECTIVITY_SERVICE)
		);
		phone.setRestrictBackgroundStatus(android.net.ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED);
		Assert.assertEquals("0,0 Mo : en attente du Wi-Fi, car l’économiseur de données est activé", chosen());
		phone.setRestrictBackgroundStatus(android.net.ConnectivityManager.RESTRICT_BACKGROUND_STATUS_DISABLED);
		EmojiStyle.open(k);
		Assert.assertNull(EmojiStyle.of(FACE));
		// The next try is the application's own.
		ShadowLooper.idleMainLooper(30, java.util.concurrent.TimeUnit.MINUTES);
		came();
		Assert.assertEquals("", EmojiStyle.status(k));
		Assert.assertEquals(RED, drawn(FACE));
	}

	/** How far it is; another choice made meanwhile leaves nothing of it. */
	@Test
	public void anotherChoiceWhileItComes() throws Exception {
		open(1170);
		byte[] font = Files.readAllBytes(SQUARES.toPath());
		publish(font, digest(font));
		for (boolean whole : new boolean[] { true, false }) {
			java.util.concurrent.CountDownLatch half = new java.util.concurrent.CountDownLatch(1),
				go = new java.util.concurrent.CountDownLatch(1);
			Web.net = new Web.Net() {
				@Override
				public byte[] read(String address, int most) throws IOException {
					throw new IOException("asked without its progress");
				}

				@Override
				public byte[] read(String address, int most, Web.Progress told) throws IOException {
					told.read((font.length + 1) / 2);
					told.read((font.length + 1) / 2);
					half.countDown();
					try {
						go.await();
					} catch (InterruptedException e) {
						throw new IOException(e);
					}
					if (!whole) throw new IOException("no network");
					return font;
				}
			};
			p.edit().putString(EmojiStyle.STYLE, "carres").commit();
			half.await();
			ShadowLooper.idleMainLooper();
			Assert.assertEquals("0,0 Mo, 50 %", EmojiStyle.status(k));
			p.edit().putString(EmojiStyle.STYLE, EmojiStyle.PHONE).commit();
			go.countDown();
			came();
			Assert.assertEquals("", EmojiStyle.status(k));
			for (File f : k.getFilesDir().listFiles()) Assert.assertFalse(f.getName(), f.getName().startsWith("emojis"));
		}
	}

	/** An application that draws every emoji with Google's set has it in the keyboard too, once that is chosen. */
	@Test
	public void likeTheApplication() throws Exception {
		open(1170);
		byte[] font = Files.readAllBytes(SQUARES.toPath());
		publish(font, digest(font));
		EmojiStyle.list = EmojiStyle.list.replace("\ncarres\t", "\nnoto\t");
		android.view.inputmethod.EditorInfo says = new android.view.inputmethod.EditorInfo();
		says.inputType = k.i.inputType;
		says.packageName = "org.chat";
		says.extras = new android.os.Bundle();
		says.extras.putBoolean("android.support.text.emoji.emojiCompat_replaceAll", true);
		k.onStartInput(says, false);
		came();
		Assert.assertTrue("not asked for", asked.isEmpty());
		k.onStartInput(k.i, false);
		p.edit().putString(EmojiStyle.STYLE, EmojiStyle.APPLICATION).commit();
		came();
		Assert.assertTrue("an application that tells nothing", asked.isEmpty());
		Assert.assertNull(EmojiStyle.of(FACE));
		k.onStartInput(says, false);
		came();
		Assert.assertEquals(1, asked.size());
		Assert.assertEquals(RED, drawn(FACE));
		k.onStartInput(k.i, false);
		Assert.assertNull("the other application again", EmojiStyle.of(FACE));
		k.onStartInput(says, false);
		came();
		Assert.assertEquals("its font was kept", 1, asked.size());
		Assert.assertEquals(RED, drawn(FACE));
		k.onStartInput(k.i, false);
	}

	/** Who drew each set is told, with its license. */
	@Test
	public void licenses() throws Exception {
		open(1170);
		a = page();
		press(Reglages.THEME, "Style des emojis");
		dialog().getButton(DialogInterface.BUTTON_NEUTRAL).performClick();
		settle(a);
		String all = Store.asset(k, "emoji-styles-license.txt");
		Assert.assertNotNull(find(dialog().getWindow().getDecorView(), TextView.class, all));
		for (EmojiStyle.Set s : EmojiStyle.sets(k)) Assert.assertTrue(s.name, all.contains(s.name));
	}

	/** A style of another version leaves the phone to draw. */
	@Test
	public void unknown() throws Exception {
		open(1170);
		p.edit().putString(EmojiStyle.STYLE, "autre").commit();
		settle();
		Assert.assertEquals(EmojiStyle.PHONE, EmojiStyle.chosen(k));
		Assert.assertEquals("", EmojiStyle.status(k));
		p.edit().putString(EmojiStyle.STYLE, EmojiStyle.OWN).commit();
		Assert.assertEquals("its file is gone", EmojiStyle.PHONE, EmojiStyle.chosen(k));
		Assert.assertTrue("no address, no file", Downloads.read("none\nx\tx.ttf\t1\t2").isEmpty());
	}

	/** A font of the user draws; a font of letters, a picture or an empty file is refused and changes nothing. */
	@Test
	public void ownFont() throws Exception {
		open(1170);
		for (byte[] wrong : new byte[][] { {}, "no font at all".getBytes("UTF-8"), letters() }) {
			try {
				EmojiStyle.keep(k, new ByteArrayInputStream(wrong));
				Assert.fail("kept " + wrong.length + " bytes");
			} catch (IOException e) {
				Assert.assertEquals("ce fichier n’est pas une police d’emojis en couleurs", e.getMessage());
			}
			Assert.assertEquals(EmojiStyle.PHONE, EmojiStyle.chosen(k));
		}
		a = page();
		press(Reglages.THEME, "Style des emojis");
		find(
			dialog().getWindow().getDecorView(),
			LinearLayout.class,
			"Mon fichier de police, Une police d’emojis en couleurs (.ttf)"
		).performClick();
		settle(a);
		ShadowActivity.IntentForResult asks = Shadows.shadowOf(a).getNextStartedActivityForResult();
		Assert.assertEquals(Intent.ACTION_OPEN_DOCUMENT, asks.intent.getAction());
		android.net.Uri u = android.net.Uri.parse("content://files/squares.ttf");
		Shadows.shadowOf(k.getContentResolver()).registerInputStream(u, new FileInputStream(SQUARES));
		a.onActivityResult(asks.requestCode, Activity.RESULT_OK, new Intent().setData(u));
		settle(a);
		Assert.assertNotNull(find(a.getWindow().getDecorView(), TextView.class, "Mon fichier de police"));
		EmojiStyle.open(k);
		Assert.assertEquals(EmojiStyle.OWN, EmojiStyle.chosen(k));
		Assert.assertEquals(RED, drawn(FACE));
		Assert.assertEquals("", EmojiStyle.status(k));
	}

	/** A font whose tables name no drawing in colors. */
	private static byte[] letters() throws Exception {
		ByteArrayOutputStream b = new ByteArrayOutputStream();
		DataOutputStream o = new DataOutputStream(b);
		o.writeInt(0x00010000);
		o.writeShort(1);
		o.write(new byte[6]);
		o.writeBytes("glyf");
		o.write(new byte[12]);
		return b.toByteArray();
	}

	/** The published list names each set once, its picture has a line for each, and the texts of the list are whole. */
	@Test
	public void published() throws Exception {
		open(1170);
		List<EmojiStyle.Set> sets = EmojiStyle.sets(k);
		Assert.assertTrue(sets.size() >= 8);
		byte[] b = Store.bytes(k, "emoji-styles.webp");
		Bitmap sheet = BitmapFactory.decodeByteArray(b, 0, b.length);
		Assert.assertEquals(sheet.getWidth() / EmojiStyles.SHOWN.length, sheet.getHeight() / sets.size());
		HashSet<String> ids = new HashSet<>();
		for (EmojiStyle.Set s : sets) {
			Assert.assertTrue(s.id, ids.add(s.id) && s.share > 50 && s.share <= 100 && s.credit.contains("licence"));
		}
		for (Downloads.Offer o : EmojiStyle.FILES.offers(k)) Assert.assertTrue(o.address, o.address.startsWith("https://"));
		a = page();
		press(Reglages.THEME, "Style des emojis");
		View d = dialog().getWindow().getDecorView();
		d.measure(
			View.MeasureSpec.makeMeasureSpec(1080, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(3400, View.MeasureSpec.AT_MOST)
		);
		d.layout(0, 0, d.getMeasuredWidth(), d.getMeasuredHeight());
		shot(d, "emoji_styles");
	}

	/** A style nobody chose waits for nothing. */
	@Test
	public void aStyleNobodyChose() {
		Assert.assertEquals("", EmojiStyle.FILES.status(org.robolectric.RuntimeEnvironment.getApplication(), "nobody"));
	}
}

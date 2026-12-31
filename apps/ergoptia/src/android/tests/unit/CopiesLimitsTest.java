package keyboard;

import android.content.*;
import android.graphics.Bitmap;
import android.net.Uri;
import android.text.InputType;
import android.view.inputmethod.EditorInfo;
import java.io.*;
import java.nio.file.Files;
import java.util.*;
import java.util.concurrent.*;
import org.json.JSONObject;
import org.junit.*;
import org.junit.runner.RunWith;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;

/** The copied texts and pictures where a file, an address or an application refuses, and what the bar offers of them. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class CopiesLimitsTest implements Clips.Place, ClipTips.To {

	private final Context c = RuntimeEnvironment.getApplication();
	private final Vault.Box usual = Vault.box;
	private boolean password;
	private final List<String> done = new ArrayList<>();

	public String app() {
		return "org.photos";
	}

	public boolean secret() {
		return password;
	}

	public boolean password() {
		return password;
	}

	public boolean locked() {
		return false;
	}

	public void paste(String text) {
		done.add("paste " + text);
	}

	private String type = "image/png";

	public boolean takes(String mime) {
		return mime.equals(type);
	}

	public void picture(Clips.Clip k) {
		done.add("picture " + k.mime);
	}

	@Override
	public void held(String text) {
		done.add("held " + text);
	}

	@Override
	public void instead(int letters, String text) {
		done.add(letters + " " + text);
	}

	private Clips clips;

	@Before
	public void open() throws Exception {
		Vault.box = SecretsTest.box();
		ShadowStatFs.registerStats(c.getFilesDir().getPath(), 1 << 20, 1 << 20, 1 << 20);
		clips = new Clips(c, this);
	}

	@After
	public void close() {
		clips.stop();
		Vault.box = usual;
	}

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	private static byte[] png(int color) {
		Bitmap b = Bitmap.createBitmap(40, 30, Bitmap.Config.ARGB_8888);
		b.eraseColor(color | 0xff000000);
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(Bitmap.CompressFormat.PNG, 100, o);
		return o.toByteArray();
	}

	private static ClipData copied(String type, Uri u, boolean sensitive) {
		ClipData d = new ClipData(new ClipDescription("", new String[] { type }), new ClipData.Item(u));
		if (sensitive) {
			android.os.PersistableBundle x = new android.os.PersistableBundle();
			x.putBoolean(Clips.SENSITIVE, true);
			d.getDescription().setExtras(x);
		}
		return d;
	}

	private void put(ClipData d) {
		((ClipboardManager) c.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(d);
		ShadowLooper.idleMainLooper();
	}

	private void text(String t, boolean sensitive) {
		ClipData d = ClipData.newPlainText("", t);
		if (sensitive) d = new ClipData(copied("text/plain", null, true).getDescription(), new ClipData.Item(t));
		put(d);
	}

	/** Waits for the thread that copies, before anything is told on the thread that draws. */
	private void worked() throws Exception {
		ClipPictures p = ReflectionHelpers.getField(clips, "copied");
		((ExecutorService) ReflectionHelpers.getField(p, "work")).submit(() -> {}).get();
	}

	private Uri served(String name, byte[] b) {
		Uri u = Uri.parse("content://org.photos/" + name);
		Shadows.shadowOf(c.getContentResolver()).registerInputStreamSupplier(u, () -> new ByteArrayInputStream(b));
		return u;
	}

	private int files() {
		String[] l = Clips.pictures(c).list();
		return l == null ? 0 : l.length;
	}

	// ----- Pictures -----

	/** An application may keep its picture to itself: nothing is kept, plain or sensitive, and nothing is left on the disk. */
	@Test
	public void aPictureOutOfReach() throws Exception {
		Uri u = Uri.parse("content://org.photos/shut");
		Shadows.shadowOf(c.getContentResolver()).registerInputStreamSupplier(u, () -> {
			throw new SecurityException("not yours");
		});
		for (boolean sensitive : new boolean[] { false, true }) {
			put(copied("image/png", u, sensitive));
			worked();
			ShadowLooper.idleMainLooper();
			Assert.assertTrue(clips.all.isEmpty());
			Assert.assertEquals(0, files());
		}
	}

	/** The copy does not say that it is a picture: the application is asked what its address leads to. */
	@Test
	public void whatAnAddressLeadsTo() throws Exception {
		class Typed extends android.content.ContentProvider {

			public boolean onCreate() {
				return true;
			}

			public String getType(Uri u) {
				return u.getLastPathSegment().equals("none") ? null : "image/" + u.getLastPathSegment();
			}

			public android.database.Cursor query(Uri u, String[] a, String b, String[] x, String d) {
				return null;
			}

			public Uri insert(Uri u, ContentValues v) {
				return null;
			}

			public int delete(Uri u, String a, String[] b) {
				return 0;
			}

			public int update(Uri u, ContentValues v, String a, String[] b) {
				return 0;
			}
		}
		ShadowContentResolver.registerProviderInternal("org.photos", new Typed());
		for (boolean sensitive : new boolean[] { false, true }) {
			put(copied("text/uri-list", served("none", png(1)), sensitive));
			worked();
			ShadowLooper.idleMainLooper();
			Assert.assertTrue("nothing says that it is one", clips.all.isEmpty());
			put(copied("text/uri-list", served("png", png(1)), sensitive));
			worked();
			ShadowLooper.idleMainLooper();
			Assert.assertEquals(1, clips.all.size());
			Assert.assertEquals(sensitive, clips.all.get(0).sensitive);
			clips.clear(false);
			clips.tidy();
			Assert.assertEquals(0, files());
		}
	}

	/** Cleaned away before it took its name, a picture has no line: the page would show an empty card. */
	@Test
	public void aPictureThatWentMeanwhile() throws Exception {
		for (String gone : new String[] { ".part", ".part.part" }) {
			((ClipboardManager) c.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(
				copied("image/png", served("a", png(2)), false)
			);
			worked();
			boolean seen = false;
			for (File f : Clips.pictures(c).listFiles()) {
				String n = f.getName();
				if (n.endsWith(gone) && n.indexOf(".part") + gone.length() == n.length()) seen = f.delete();
			}
			Assert.assertTrue(gone, seen);
			ShadowLooper.idleMainLooper();
			Assert.assertTrue(gone, clips.all.isEmpty());
			for (File f : Clips.pictures(c).listFiles()) f.delete();
		}
	}

	/** The same picture, plain then sensitive: neither takes the place of the other. */
	@Test
	public void aSensitivePictureIsAnotherOne() throws Exception {
		Uri u = served("a", png(3));
		for (boolean sensitive : new boolean[] { false, true, false, true }) {
			put(copied("image/png", u, sensitive));
			worked();
			ShadowLooper.idleMainLooper();
		}
		text("un texte", false);
		put(copied("image/png", u, false));
		worked();
		ShadowLooper.idleMainLooper();
		int plain = 0,
			sealed = 0;
		for (Clips.Clip k : clips.all)
			if (ClipPictures.is(k)) {
				if (k.sensitive) sealed++;
				else plain++;
			}
		Assert.assertEquals(1, plain);
		Assert.assertEquals(1, sealed);
		Assert.assertEquals("image/png", clips.freshPicture().mime);
	}

	@Test
	public void nothingIsCopiedOnceStopped() throws Exception {
		ClipPictures p = new ClipPictures(c, clips);
		p.close();
		p.copied(copied("image/png", served("a", png(4)), false), false, null);
		Assert.assertEquals(0, files());
	}

	/** What nothing can delete stops nothing, and a file on its way is left alone. */
	@Test
	public void whatIsLeftInTheFolder() throws Exception {
		File dir = Clips.pictures(c),
			held = new File(dir, "capture-1.png"),
			coming = new File(dir, "image-2.part"),
			old = new File(dir, "image-3.part"),
			lost = new File(dir, "capture-4.png");
		VaultTest.stuck(held);
		for (File f : new File[] { coming, old, lost }) Files.write(f.toPath(), new byte[1]);
		Assert.assertTrue(old.setLastModified(System.currentTimeMillis() - 3600000L));
		text("a", false);
		clips.clear(false);
		clips.tidy();
		Assert.assertTrue(held.exists() && coming.exists());
		Assert.assertFalse(old.exists() || lost.exists());
		// Its files are already gone: forgetting it again is no error.
		Clips.Clip k = new Clips.Clip();
		k.picture = "capture-4.png";
		Clips.forget(c, k);
		Assert.assertFalse(lost.exists());
	}

	/** The address of a picture given serves once, and none leads out of the pictures. */
	@Test
	public void theAddressesOfPictures() throws Exception {
		File old = Partage.fresh(c, "png"),
			other = new File(c.getCacheDir(), "other.png"),
			held = new File(c.getCacheDir(), "given-7.png");
		Files.write(old.toPath(), png(5));
		Files.write(other.toPath(), png(5));
		VaultTest.stuck(held);
		File next = Partage.fresh(c, "png");
		Assert.assertFalse(old.exists());
		Assert.assertTrue(other.exists() && held.exists());
		Assert.assertNotEquals(old.getName(), next.getName());
		Partage p = Robolectric.setupContentProvider(Partage.class);
		for (String name : new String[] { "other.png", "..%2Fgiven-1.png", "given-x.png", "given-1.txt", "" }) {
			Uri u = Uri.parse("content://" + Partage.authority(c) + "/" + name);
			Assert.assertNull(name, p.query(u, null, null, null, null));
			try {
				p.openFile(u, "r");
				Assert.fail(name);
			} catch (FileNotFoundException e) {
				Assert.assertEquals("unknown file", e.getMessage());
			}
		}
		// A phone short of room empties this folder, and may remove it.
		final Context without = new ContextWrapper(c) {
			@Override
			public File getCacheDir() {
				return new File(c.getFilesDir(), "nowhere");
			}
		};
		Assert.assertEquals("nowhere", Partage.fresh(without, "png").getParentFile().getName());
	}

	// ----- The history -----

	/** Turned off, nothing of the file comes back. */
	@Test
	public void aHistoryTurnedOff() throws Exception {
		text("ancien", false);
		clips.stop();
		written();
		Assert.assertTrue(Clips.file(c).exists());
		prefs().edit().putInt("clipDays", -1).commit();
		clips = new Clips(c, this);
		Assert.assertTrue(clips.all.isEmpty());
		text("neuf", false);
		put(copied("image/png", served("a", png(6)), false));
		worked();
		ShadowLooper.idleMainLooper();
		Assert.assertTrue(clips.all.isEmpty());
	}

	private static void written() throws Exception {
		CountDownLatch l = new CountDownLatch(1);
		Clips.later(l::countDown);
		Assert.assertTrue(l.await(1, TimeUnit.MINUTES));
	}

	/** Interrupted while it waits, the keyboard asks again later and loses nothing. */
	@Test
	public void interruptedWhileItWaits() throws Exception {
		text("ancien", false);
		clips.stop();
		written();
		Clips again = Clips.starting(c, this);
		Thread.currentThread().interrupt();
		again.ready();
		Assert.assertTrue("the thread is still told", Thread.interrupted());
		again.ready();
		Assert.assertEquals("ancien", again.all.get(0).text);
		again.stop();
	}

	// ----- What the bar offers -----

	private String offered(boolean secrets) {
		List<Tip> l = new ArrayList<>();
		if (secrets) ClipTips.secrets(l, prefs(), clips, new ArrayList<Clips.Clip>(), false, this);
		else ClipTips.add(l, prefs(), clips, this);
		return labels(l);
	}

	private static String labels(List<Tip> l) {
		StringBuilder b = new StringBuilder();
		for (Tip t : l) b.append(t.label).append('|');
		return b.toString();
	}

	@Test
	public void thePartsOfACopy() {
		text("a@b.fr c@d.fr e@f.fr g@h.fr i@j.fr", false);
		Assert.assertEquals("a@b.fr c@d.fr e@f.fr g@h.fr i@j.fr|a@b.fr|c@d.fr|e@f.fr|", offered(false));
		prefs().edit().putBoolean(ClipParts.ON, false).commit();
		Assert.assertEquals("a@b.fr c@d.fr e@f.fr g@h.fr i@j.fr|", offered(false));
	}

	/** Three passwords at most, each once; none when the user wants none in the bar. */
	@Test
	public void theSecretsOffered() {
		for (String s : new String[] { "un", "deux", "trois", "quatre", "quatre" }) text(s, true);
		Assert.assertEquals("quatre|trois|deux|", offered(true));
		List<Tip> l = new ArrayList<>();
		Clips.Clip typed = new Clips.Clip();
		typed.text = "deux";
		typed.sensitive = true;
		ClipTips.secrets(l, prefs(), clips, Collections.singletonList(typed), false, this);
		Assert.assertEquals("deux|quatre|trois|", labels(l));
		prefs().edit().putBoolean(ClipTips.SECRETS, false).commit();
		Assert.assertEquals("", offered(true));
		Assert.assertEquals("", offered(false));
	}

	@Test
	public void aPictureInTheBar() throws Exception {
		for (boolean sensitive : new boolean[] { false, true }) {
			put(copied("image/png", served("a" + sensitive, png(7)), sensitive));
			worked();
			ShadowLooper.idleMainLooper();
			Assert.assertEquals("Insérer l’image|", offered(false));
			prefs().edit().putBoolean(ClipTips.SECRETS, false).commit();
			Assert.assertEquals(sensitive ? "" : "Insérer l’image|", offered(false));
			prefs().edit().putBoolean(ClipTips.SECRETS, true).commit();
		}
		type = "image/gif";
		Assert.assertEquals("a field that takes no such picture", "", offered(false));
	}

	/** A field of digits is offered the code of a message, or a copy made of digits. */
	@Test
	public void aFieldOfDigits() {
		Assert.assertEquals("", digits(true));
		text("Votre code est 123456", false);
		Assert.assertEquals("123456|", digits(true));
		Assert.assertEquals("123456|", digits(false));
		text("bonjour", false);
		Assert.assertEquals("", digits(true));
		Assert.assertEquals("", digits(false));
		text("06 12 34 56 78", false);
		Assert.assertEquals("06 12 34 56 78|", digits(false));
		text("482913", true);
		Assert.assertEquals("offered elsewhere", "", digits(true));
		Assert.assertEquals("482913|", digits(false));
		text("bonjour", true);
		Assert.assertEquals("a code stays offered for its time", "482913|", digits(false));
		prefs().edit().putBoolean(ClipTips.SECRETS, false).commit();
		Assert.assertEquals("", digits(false));
	}

	private String digits(boolean secret) {
		List<Tip> l = new ArrayList<>();
		ClipTips.digits(l, prefs(), clips, secret, Pad.of(InputType.TYPE_CLASS_NUMBER), this);
		return labels(l);
	}

	/** The saved texts by their names: three at most, none of a picture, and a long one is cut. */
	@Test
	public void theTextsWithAName() {
		String page = "une adresse qui est bien trop longue pour la barre";
		for (int i = 0; i < 5; i++) clips.keep(i == 4 ? page : "texte " + i).sort("Adresse " + i, "");
		Clips.Clip picture = clips.keep("");
		picture.picture = "capture-1.png";
		picture.sort("Adresse image", "");
		clips.keep("autre").sort("Zoo", "");
		clips.save();
		List<Tip> l = new ArrayList<>();
		ClipTips.named(l, clips, "a", this);
		Assert.assertEquals("one letter is not enough", 0, l.size());
		ClipTips.named(l, clips, "adr", this);
		Assert.assertEquals("Adresse 4 → une adresse qui est bien…|Adresse 3 → texte 3|Adresse 2 → texte 2|", labels(l));
		l.get(0).run();
		Assert.assertEquals("[3 " + page + "]", done.toString());
	}

	// ----- A layout from a Mac -----

	private static final String HEAD =
			"<keyboard><layouts><layout first='0' last='17' modifiers='m' mapSet='s'/></layouts>" +
			"<modifierMap id='m' defaultIndex='0'><keyMapSelect mapIndex='0'><modifier keys=''/></keyMapSelect></modifierMap>",
		MAPS = "<keyMapSet id='s'><keyMap index='0'>%s</keyMap></keyMapSet><actions>%s</actions></keyboard>";

	private static JSONObject layout(String keys, String actions) throws Exception {
		return Keylayout.read((HEAD + String.format(MAPS, keys, actions)).getBytes("UTF-8"));
	}

	@Test
	public void aLayoutWithHoles() throws Exception {
		JSONObject o = layout(
			"<key code='0' output='a'/><key code='1'/><key code='2' action='u'/><key code='3' action='mute'/>",
			"<action id='u'><when state='none' output='u'/><when output='never'/><when state='x' output=''/><when state='t' output='ü'/></action>" +
				"<action id='mute'><when state='none' output=''/></action>"
		);
		String all = o.toString();
		Assert.assertTrue(all, all.contains("\"a\"") && all.contains("ü"));
		Assert.assertFalse("a state without a name", all.contains("never"));
		Layout l = Layout.parse("x", all);
		Assert.assertEquals("a", l.at("KeyA", 0));
		Assert.assertEquals("u", l.at("KeyD", 0));
		Assert.assertNull("a key that writes nothing", l.at("KeyS", 0));
		Assert.assertNull(l.at("KeyF", 0));
		Assert.assertTrue("no key at all", layout("", "").toString().length() > 0);
	}

	/** Two bytes are enough to tell how a file is written; one that only looks like it is read as it is. */
	@Test
	public void theBytesAFileBeginsWith() throws Exception {
		for (byte[] b : new byte[][] { {}, { -1 }, { -1, 0 }, { -2, 0 }, { -1, -2 }, { -2, -1 } })
			try {
				Keylayout.read(b);
				Assert.fail("no layout there");
			} catch (IOException e) {
				Assert.assertTrue(
					e.getMessage(),
					e.getMessage().startsWith("Fichier illisible") || e.getMessage().contains("aucune disposition")
				);
			}
	}
}

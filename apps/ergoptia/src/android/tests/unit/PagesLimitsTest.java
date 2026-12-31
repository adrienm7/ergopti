package keyboard;

import android.content.*;
import android.graphics.Bitmap;
import android.graphics.drawable.*;
import android.net.Uri;
import android.view.*;
import android.widget.*;
import java.io.*;
import java.nio.file.Files;
import java.util.*;
import java.util.concurrent.*;
import org.junit.*;
import org.robolectric.Robolectric;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The pages over the keys where a list is empty, a site refuses, a picture cannot be read or a choice is taken back. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class PagesLimitsTest extends Bench {

	/** A part of a page. */
	private static Object in(Object page, String name) throws Exception {
		for (
			Class<?> c = page.getClass();
			c != Object.class;
			c = c.getSuperclass()
		) for (java.lang.reflect.Field f : c.getDeclaredFields())
			if (f.getName().equals(name)) {
				f.setAccessible(true);
				return f.get(page);
			}
		throw new NoSuchFieldException(name);
	}

	private SharedPreferences prefs() {
		return Store.prefs(k);
	}

	private Clips clips() throws Exception {
		return (Clips) f(k, "clips");
	}

	private static byte[] picture(Bitmap.CompressFormat as, int w, int h) {
		Bitmap b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
		b.eraseColor(0xffcc5533);
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(as, 100, o);
		return o.toByteArray();
	}

	private static byte[] png() {
		return picture(Bitmap.CompressFormat.PNG, 40, 30);
	}

	/** The page stands in a window, as on a phone: what waits for a time is then done. */
	private void open() throws Exception {
		start(1170);
		ready();
		Robolectric.buildActivity(android.app.Activity.class).setup().get().setContentView(fr);
	}

	// ----- The page of copied texts -----

	private ClipPage history(String... texts) throws Exception {
		open();
		for (String t : texts) clips().add(t);
		k.clips();
		settle();
		return (ClipPage) fr.getChildAt(2);
	}

	/** The actions of the copy at this place of the list. */
	private void actions(ClipPage p, int i) throws Exception {
		p.actions(clips().all.get(i), p);
		settle();
	}

	@Test
	public void anEmptyHistory() throws Exception {
		ClipPage p = history();
		Assert.assertNotNull(says(p, "Rien de copié pour l’instant."));
		p.pickDay();
		settle();
		p.entered();
		eq("");
		named(p, "Vider le presse-papiers").performClick();
		settle();
		Assert.assertNotNull(says(p, "Rien à effacer"));
		Assert.assertNull("nothing was removed: nothing to take back", says(p, "Annuler"));
	}

	/** Enter in the search pastes the first copy found, a picture as a picture. */
	@Test
	public void enterPastesTheFirst() throws Exception {
		ClipPage p = history("un", "deux");
		p.entered();
		eq("deux");
		Assert.assertEquals("the page is closed", 2, fr.getChildCount());
	}

	/** Each way of showing the copies can be chosen, and is kept. */
	@Test
	public void theStyles() throws Exception {
		ClipPage p = history("un", "deux");
		for (String name : ClipPage.STYLE_NAMES) {
			((View) in(p, "menu")).performClick();
			settle();
			press(p, name);
			Assert.assertEquals(
				ClipPage.STYLES[Arrays.asList(ClipPage.STYLE_NAMES).indexOf(name)],
				prefs().getString(ClipPage.STYLE, "")
			);
		}
		prefs().edit().putString(ClipPage.STYLE, "unheard").commit();
		p.filtered();
		Assert.assertEquals(2, kept(p));
	}

	/** Pinned, unpinned, and both taken back. */
	@Test
	public void aPinIsTakenBack() throws Exception {
		ClipPage p = history("un", "deux");
		Clips.Clip k = clips().all.get(0);
		p.pin(k);
		settle();
		Assert.assertNotNull(says(p, "Épinglé"));
		press(p, "Annuler");
		Assert.assertFalse(k.pinned);
		p.pin(k);
		p.pin(k);
		settle();
		Assert.assertNotNull(says(p, "Plus épinglé"));
		press(p, "Annuler");
		Assert.assertTrue(k.pinned);
		ShadowLooper.idleMainLooper(10, TimeUnit.SECONDS);
		Assert.assertNull("the offer leaves by itself", says(p, "Annuler"));
	}

	/** A deletion from the menu is taken back, also of a copy that was chosen with others. */
	@Test
	public void aDeletionIsTakenBack() throws Exception {
		ClipPage p = history("un", "deux", "trois");
		actions(p, 0);
		press(p, "En choisir plusieurs");
		Assert.assertEquals(1, p.place(clips().all.get(0)));
		Assert.assertNotNull(says(p, "Coller"));
		p.take(clips().all.get(1));
		settle();
		Assert.assertNotNull(says(p, "Coller les 2"));
		p.take(clips().all.get(1));
		settle();
		Assert.assertNotNull("touched again, it is out", says(p, "Coller"));
		actions(p, 0);
		press(p, "Supprimer");
		Assert.assertEquals(2, clips().all.size());
		Assert.assertNull(says(p, "Coller"));
		Assert.assertNotNull(says(p, "Copie supprimée"));
		press(p, "Annuler");
		Assert.assertEquals(3, clips().all.size());
	}

	/** Emptied, or left as it was, a text is not changed. */
	@Test
	public void aChangeOfNothing() throws Exception {
		ClipPage p = history("un");
		for (String said : new String[] { "", "   ", "un" }) {
			actions(p, 0);
			press(p, "Modifier");
			PageInput in = (PageInput) in(p, "edited");
			in.set(said);
			press(p, "Enregistrer");
			Assert.assertEquals("un", clips().all.get(0).text);
			Assert.assertNull(says(p, "Copie modifiée"));
		}
		actions(p, 0);
		press(p, "Modifier");
		((PageInput) in(p, "edited")).set("deux");
		press(p, "Enregistrer");
		Assert.assertEquals("deux", clips().all.get(0).text);
		press(p, "Annuler");
		Assert.assertEquals("un", clips().all.get(0).text);
	}

	/** A name too long is cut; an empty group is none; the filter on a group that is gone goes with it. */
	@Test
	public void namesAndGroups() throws Exception {
		ClipPage p = history("un", "deux");
		actions(p, 0);
		press(p, "Nommer");
		((PageInput) in(p, "edited")).set("  " + new String(new char[300]).replace('\0', 'n'));
		p.entered();
		settle();
		String name = clips().all.get(0).name;
		Assert.assertTrue("" + name.length(), name.length() > 10 && name.length() < 300);
		actions(p, 0);
		press(p, "Groupe");
		press(p, "Nouveau groupe");
		((PageInput) in(p, "edited")).set("Travail");
		p.entered();
		settle();
		Assert.assertEquals("Travail", clips().all.get(0).group);
		((ClipFilter) in(p, "filter")).group = "Travail";
		p.filtered();
		Assert.assertEquals(1, kept(p));
		// The search is open while the name changes: the keys go back to it.
		((View) in(p, "field")).performClick();
		settle();
		actions(p, 0);
		press(p, "Changer le nom");
		press(p, "Annuler");
		Assert.assertEquals(name, clips().all.get(0).name);
		Assert.assertTrue(k.writes((PageInput) in(p, "search")));
		actions(p, 0);
		press(p, "Groupe");
		press(p, "Aucun groupe");
		Assert.assertEquals("", clips().all.get(0).group);
		Assert.assertNull(((ClipFilter) in(p, "filter")).group);
	}

	/** A sensitive copy kept without limit is asked first; refused, it stays as it was. */
	@Test
	public void aSensitiveCopyIsNotKeptByMistake() throws Exception {
		Vault.Box usual = Vault.box;
		Vault.box = SecretsTest.box();
		try {
			ClipPage p = history("un");
			Clips.Clip k = clips().all.get(0);
			k.sensitive = true;
			p.pin(k);
			settle();
			press(p, "Non");
			Assert.assertFalse(k.pinned);
			p.pin(k);
			settle();
			press(p, "La garder");
			Assert.assertTrue(k.pinned);
			// Hidden, it shows no part of itself in its menu.
			prefs().edit().putBoolean(Clips.MASK, true).commit();
			actions(p, 0);
			press(p, "Afficher");
			Assert.assertTrue(k.shown);
		} finally {
			Vault.box = usual;
		}
	}

	/** A copied picture is pasted as one, kept under words in the user's own, or tells why it cannot be. */
	@Test
	public void aCopiedPicture() throws Exception {
		open();
		File f = new File(k.getCacheDir(), "x.png");
		Files.write(f.toPath(), png());
		clips().add(f, "image/png");
		Assert.assertEquals(1, clips().all.size());
		k.clips();
		settle();
		ClipPage p = (ClipPage) fr.getChildAt(2);
		for (int i = 0; i < 2; i++) {
			if (i == 1) Files.write(clips().picture(clips().all.get(0)).toPath(), "no picture".getBytes());
			actions(p, 0);
			press(p, "Garder dans mes images");
			((PageInput) in(p, "edited")).set("chat content");
			p.entered();
			for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("picture")) t.join();
			settle();
			if (i == 0) Assert.assertNotNull(says(p, "Gardée dans « Mes images »"));
			Assert.assertEquals(1, Memes.all(k).size());
		}
		Assert.assertNull("the reason stands there", says(p, "Gardée dans « Mes images »"));
		// Several are chosen: another touch chooses the next one, a picture as well, and gives nothing yet.
		clips().add("un");
		p.filtered();
		actions(p, 0);
		press(p, "En choisir plusieurs");
		k.i.contentMimeTypes = new String[] { "image/*" };
		sent = null;
		Clips.Clip picture = clips().all.get(1);
		Assert.assertFalse(picture.picture.isEmpty());
		p.take(picture);
		Assert.assertNull(sent);
		eq("");
		Assert.assertEquals("the second one", 2, p.place(picture));
	}

	/** A sensitive copy pinned already is not asked about again, and a search opened twice is one search. */
	@Test
	public void askedOnce() throws Exception {
		ClipPage p = history("un", "deux");
		clips().all.get(0).sensitive = clips().all.get(0).pinned = true;
		clips().all.get(1).group = clips().all.get(0).group = "Travail";
		((ClipFilter) in(p, "filter")).group = "Travail";
		p.filtered();
		settle();
		for (int i = 0; i < 2; i++) ((View) in(p, "field")).performClick();
		Assert.assertTrue(k.writes((PageInput) in(p, "search")));
		actions(p, 0);
		press(p, "Groupe");
		press(p, "Aucun groupe");
		Assert.assertEquals("", clips().all.get(0).group);
		Assert.assertEquals(
			"the other one keeps its group, and its filter",
			"Travail",
			((ClipFilter) in(p, "filter")).group
		);
		Assert.assertEquals(1, kept(p));
	}

	/** The pinned copies are put in order by their arrows; the first goes no higher, the last no lower. */
	@Test
	public void theOrderOfThePins() throws Exception {
		open();
		File f = new File(k.getCacheDir(), "x.png");
		Files.write(f.toPath(), png());
		clips().add("un");
		clips().add("deux");
		clips().add(f, "image/png");
		clips().all.get(0).name = "La photo";
		for (Clips.Clip x : clips().all) x.pinned = true;
		List<Clips.Clip> all = new ArrayList<>(clips().all);
		ClipOrder o = new ClipOrder(k, v.colors, all, 9, new View(k));
		fr.addView(o);
		String first = "Monter : La photo → " + clips().all.get(0).kind().title;
		for (String name : new String[] { first, "Descendre : un" }) {
			Assert.assertNotNull(name, named(o, name));
			named(o, name).performClick();
			Assert.assertEquals("un", all.get(2).text);
		}
		named(o, "Monter : un").performClick();
		named(o, "Descendre : " + first.substring(9)).performClick();
		Assert.assertEquals("un", all.get(0).text);
		for (int i = 0; i < 3; i++) Assert.assertEquals(i + 1, all.get(i).rank);
	}

	/** The titles of the days are headings where Android knows them. */
	@Test
	@Config(sdk = 26)
	public void theHistoryOnAndroid8() throws Exception {
		ClipPage p = history("un");
		prefs().edit().putString(ClipPage.STYLE, ClipPage.STYLES[ClipCell.DAYS]).commit();
		p.filtered();
		settle();
		Assert.assertNotNull(says(p, "Aujourd’hui"));
		actions(p, 0);
		press(p, "En choisir plusieurs");
		Assert.assertNotNull(says(p, "Coller"));
	}

	// ----- The user's own pictures -----

	private Memes.Meme meme(String words) throws Exception {
		return Memes.add(k, new ByteArrayInputStream(png()), words);
	}

	private void refused(String why) {
		try {
			meme("chat");
			Assert.fail(why);
		} catch (Exception e) {
			Assert.assertEquals(why, e.getMessage());
		}
	}

	/** One whose file is gone is no longer listed; two of one moment keep two names; the list ends somewhere. */
	@Test
	public void theUsersPictures() throws Exception {
		open();
		Memes.Meme one = meme("chat"),
			two = meme(" chien ");
		Assert.assertNotEquals(one.file, two.file);
		Assert.assertEquals("chien", Memes.all(k).get(0).words);
		Assert.assertTrue(Memes.file(k, one).delete());
		Assert.assertEquals(1, Memes.all(k).size());
		Assert.assertTrue(Memes.small(k, two).delete());
		Memes.remove(k, two.file);
		Assert.assertTrue("without its small copy too", Memes.all(k).isEmpty());
		for (int i = 0; i < Memes.MOST; i++) meme("");
		refused(Memes.MOST + " images au plus");
		Assert.assertEquals(Memes.MOST, Memes.all(k).size());
	}

	/** Without room for it, a picture is refused and leaves nothing; the words that cannot be read are lost alone. */
	@Test
	public void aPictureThatCannotBeKept() throws Exception {
		open();
		Memes.Meme m = meme("chat");
		File folder = Memes.file(k, m).getParentFile(),
			words = null;
		for (File f : folder.listFiles()) if (!f.getName().startsWith("meme-")) words = f;
		Store.write(words, "{ broken");
		Assert.assertEquals("", Memes.all(k).get(0).words);
		Assert.assertTrue(words.delete());
		// Nothing can be written: those that were lost are still shown.
		File part = new File(folder, "words.part");
		VaultTest.stuck(part);
		Store.write(words, "{ broken");
		Assert.assertEquals("", Memes.all(k).get(0).words);
		Assert.assertFalse(words.exists());
		Assert.assertTrue(new File(part, "in").delete() && part.delete());
		// What stands in the way came while the picture was read.
		final File way = words;
		try {
			Memes.add(
				k,
				new ByteArrayInputStream(png()) {
					@Override
					public synchronized int read(byte[] to, int at, int n) {
						int r = super.read(to, at, n);
						if (r < 0 && !new File(way, "in").mkdirs()) throw new AssertionError(way);
						return r;
					}
				},
				"chat"
			);
			Assert.fail("words not saved");
		} catch (java.io.IOException e) {
			Assert.assertEquals("words not saved", e.getMessage());
		}
		Assert.assertFalse(new File(folder, "coming.part").exists());
	}

	// ----- The page of GIFs -----

	private static final String LIST =
		"{\"data\":[{\"title\":\"\",\"images\":{\"a\":{\"url\":\"https://media.giphy.com/s.gif\",\"width\":\"200\"}}}]}";

	private Gifs gifs(String words, Web.Net net) throws Exception {
		Web.net = net;
		return new Gifs(k, k, v.colors, 1170, words);
	}

	/** Waits for its threads, then for what they told the page, which may ask for more. */
	private void searched(Gifs g) throws Exception {
		ThreadPoolExecutor work = (ThreadPoolExecutor) in(g, "work");
		for (int i = 0; i < 3; i++) {
			for (int n = 0; work.getCompletedTaskCount() < work.getTaskCount(); n++) {
				Assert.assertTrue("it never ends", n < 6000);
				Thread.sleep(5);
			}
			ShadowLooper.idleMainLooper();
		}
	}

	private String state(Gifs g) throws Exception {
		return ((TextView) in(g, "state")).getText().toString();
	}

	private void source(Web.Source... all) {
		SharedPreferences.Editor e = prefs()
			.edit()
			.putBoolean(Web.ON, true)
			.putString(Web.KEY + "giphy", "abc")
			.putString(Web.KEY + "klipy", "abc");
		for (Web.Source s : Web.Source.values()) e.putBoolean("gif_" + s.name(), Arrays.asList(all).contains(s));
		e.commit();
	}

	/** What a site refuses is told in plain words, by its number. */
	@Test
	public void aSiteThatRefuses() throws Exception {
		open();
		source(Web.Source.GIPHY);
		String[][] said = {
			{ "429", "limite le nombre de recherches" },
			{ "401", "refuse la clé" },
			{ "403", "refuse la clé" },
			{ "404", "refuse la clé" },
			{ "500", "ne répond pas (500)" },
			{ "0", "Pas de réponse de GIPHY" },
		};
		for (String[] s : said) {
			Gifs g = gifs("", (address, most) -> {
				if (s[0].equals("0")) throw new IOException("no network");
				throw new Web.Refused(Integer.parseInt(s[0]));
			});
			searched(g);
			Assert.assertTrue(s[0] + " " + state(g), state(g).contains(s[1]));
			g.onDetachedFromWindow();
		}
		// Without a key of the user's, it refuses no key.
		source(Web.Source.IMGFLIP);
		Gifs g = gifs("", (address, most) -> {
			throw new Web.Refused(404);
		});
		searched(g);
		Assert.assertTrue(state(g), state(g).contains("ne répond pas (404)"));
		Gifs none = gifs("chat", (address, most) -> "{\"data\":[]}".getBytes());
		((View) in(none, "state")).performClick();
		searched(none);
		Assert.assertEquals("Rien pour « chat » chez " + Web.Source.IMGFLIP.name, state(none));
		source();
		Assert.assertTrue(state(gifs("chat", null)), state(gifs("chat", null)).startsWith("Aucune source"));
	}

	/** Its memes are searched by their names here: all the words, whatever their accents. */
	@Test
	public void theMemesOfASite() throws Exception {
		open();
		source(Web.Source.IMGFLIP);
		String list =
			"{\"data\":{\"memes\":[{\"name\":\"Drake Hotline\",\"url\":\"https://i.imgflip.com/a.jpg\",\"width\":500}," +
			"{\"name\":\"Élan Drake\",\"url\":\"https://i.imgflip.com/b.jpg\",\"width\":500}," +
			"{\"name\":\"No address\",\"url\":\"http://i.imgflip.com/c.jpg\"}]}}";
		Web.net = (address, most) -> list.getBytes("UTF-8");
		String[][] asked = {
			{ "", "2" },
			{ "drake", "2" },
			{ "elan drake", "1" },
			{ "chat", "0" },
		};
		for (String[] a : asked) Assert.assertEquals(a[0], a[1], "" + Web.search(Web.Source.IMGFLIP, prefs(), a[0]).size());
	}

	/** The addresses asked say no more than the words, the language and whether the pictures suit everyone. */
	@Test
	public void theAddressesAsked() throws Exception {
		open();
		source(Web.Source.values());
		Locale was = Locale.getDefault();
		try {
			Locale.setDefault(Locale.FRANCE);
			Assert.assertTrue(Web.address(Web.Source.KLIPY_GIF, prefs(), "un chat").contains("/gifs/search?q=un+chat&"));
			String a = Web.address(Web.Source.KLIPY_GIF, prefs(), "");
			Assert.assertTrue(a, a.contains("&locale=fr_FR") && a.endsWith("&content_filter=high") && a.contains("trending"));
			Locale.setDefault(Locale.FRENCH);
			prefs().edit().putBoolean(Web.SAFE, false).commit();
			a = Web.address(Web.Source.KLIPY_GIF, prefs(), "");
			Assert.assertTrue(a, !a.contains("locale") && a.endsWith("&content_filter=low"));
			Assert.assertTrue(Web.address(Web.Source.GIPHY, prefs(), "chat").endsWith("&rating=pg-13"));
		} finally {
			Locale.setDefault(was);
		}
	}

	/** One picture without a title is « GIF »; it is given once chosen, unless the page was left meanwhile. */
	@Test
	public void aPictureIsChosen() throws Exception {
		open();
		source(Web.Source.GIPHY, Web.Source.KLIPY_GIF);
		k.i.contentMimeTypes = new String[] { "image/*" };
		final byte[][] answer = { png() };
		Web.net = (address, most) -> {
			if (address.contains("api.")) return LIST.getBytes();
			if (answer[0] == null) throw new IOException("cut");
			return answer[0];
		};
		Gifs g = gifs("", Web.net);
		fr.addView(g);
		searched(g);
		GridView grid = (GridView) in(g, "grid");
		BaseAdapter all = (BaseAdapter) grid.getAdapter();
		Assert.assertEquals(1, all.getCount());
		Assert.assertEquals("https://media.giphy.com/s.gif", ((Web.Item) all.getItem(0)).full);
		Assert.assertEquals(0, all.getItemId(0));
		ImageView cell = (ImageView) all.getView(0, null, grid);
		Assert.assertEquals("GIF", cell.getContentDescription());
		searched(g);
		Assert.assertNotNull(cell.getDrawable());
		Assert.assertSame("the same cell is not made twice", cell, all.getView(0, cell, grid));
		sent = null;
		cell.performClick();
		searched(g);
		Assert.assertNotNull(sent);
		fr.removeView(g);
		sent = null;
		Gifs left = gifs("", Web.net);
		searched(left);
		View c = ((BaseAdapter) ((GridView) in(left, "grid")).getAdapter()).getView(0, null, grid);
		c.performClick();
		searched(left);
		Assert.assertNull("nobody waits for it", sent);
		// It does not come: the cell keeps its name, and a touch says why.
		answer[0] = null;
		Gifs cut = gifs("", Web.net);
		searched(cut);
		ImageView empty = (ImageView) ((BaseAdapter) ((GridView) in(cut, "grid")).getAdapter()).getView(0, null, grid);
		searched(cut);
		Assert.assertNull(empty.getDrawable());
		Assert.assertEquals("", state(cut));
		empty.performClick();
		searched(cut);
		Assert.assertTrue(state(cut), state(cut).startsWith("L’image n’arrive pas"));
		// Another source is chosen, and searched at once.
		LinearLayout chips = (LinearLayout) in(cut, "chips");
		Web.Source other = (Web.Source) chips.getChildAt(1).getTag();
		Assert.assertFalse(chips.getChildAt(1).isSelected());
		chips.getChildAt(1).performClick();
		searched(cut);
		Assert.assertEquals(other.name(), prefs().getString(Web.SOURCE, ""));
		Assert.assertTrue(chips.getChildAt(1).isSelected());
		// Its thread is over: nothing more is asked.
		cut.onDetachedFromWindow();
		empty.performClick();
		empty.setTag(null);
		all.getView(0, empty, grid);
	}

	/** A sticker made of a picture that is none says so, and nothing is added. */
	@Test
	public void aStickerOfNothing() throws Exception {
		open();
		Memes.add(k, new ByteArrayInputStream(png()), "chat");
		Assert.assertTrue(Web.shown(prefs()));
		prefs().edit().putString(Web.SOURCE, Web.Source.MINE.name()).commit();
		Gifs g = gifs("", null);
		fr.addView(g);
		searched(g);
		settle();
		GridView grid = (GridView) in(g, "grid");
		Files.write(Memes.file(k, Memes.all(k).get(0)).toPath(), "no picture".getBytes());
		View cell = grid.getChildAt(0);
		searched(g);
		cell.performLongClick();
		settle();
		says(g, "En faire un autocollant").performClick();
		searched(g);
		Assert.assertEquals("Rien n’a changé : cette image ne se lit pas", state(g));
		Assert.assertEquals(1, Memes.all(k).size());
		cell.performClick();
		searched(g);
		Assert.assertEquals("Cette image ne se lit plus", state(g));
		((View) in(g, "state")).performClick();
		Assert.assertEquals("a touch shows the pictures again", "", state(g));
		// Taken out: asked once more, then refused.
		for (String answer : new String[] { "Garder", "Retirer" }) {
			cell.performLongClick();
			settle();
			says(g, "Retirer").performClick();
			settle();
			TextView t = says(g, answer);
			t.performClick();
			searched(g);
			Assert.assertEquals(answer, answer.equals("Garder") ? 1 : 0, Memes.all(k).size());
		}
		Assert.assertEquals("Rien pour «  » dans mes images", state(g));
	}

	/** The name of a form is told by its first bytes, never by where it comes from. */
	@Test
	public void theFormOfAPicture() {
		Assert.assertEquals("image/png", Web.mime(png()));
		Assert.assertEquals("image/jpeg", Web.mime(picture(Bitmap.CompressFormat.JPEG, 40, 30)));
		Assert.assertEquals("image/webp", Web.mime(picture(Bitmap.CompressFormat.WEBP, 40, 30)));
		Assert.assertEquals("image/gif", Web.mime("GIF89a0123456789".getBytes()));
		for (String s : new String[] { "", "GIF", "GAF89a0123456789", "RIFF0000WAVE0000", "RIFF0000WEXP0000", "PNG" })
			Assert.assertEquals(s, "image/jpeg", Web.mime(s.getBytes()));
		Assert.assertEquals("image/jpeg", Web.mime(new byte[] { (byte) 0x89, 'X', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 }));
		for (int n : new int[] { 3, 12 }) Assert.assertEquals("too short", "image/jpeg", Web.mime(Arrays.copyOf(png(), n)));
	}

	/** Only a site in https is read, never more than was asked, and each step is told. */
	@Test
	public void whatIsReadOfASite() throws Exception {
		open();
		Web.net = usual();
		for (String a : new String[] { "http://example.org/", "file:///etc/hosts" })
			try {
				Web.picture(a);
				Assert.fail(a);
			} catch (IOException e) {
				Assert.assertEquals("not https", e.getMessage());
			}
		File old = new File(k.getCacheDir(), "web");
		Assert.assertTrue(new File(old, "kept").mkdirs());
		Files.write(new File(new File(old, "kept"), "x").toPath(), new byte[1]);
		Files.write(new File(old, "y").toPath(), new byte[1]);
		Web.clear(k);
		Assert.assertFalse("what can go goes", new File(old, "y").exists());
		Assert.assertTrue("what cannot stops nothing", old.exists());
	}

	/** The network as it is without a test. */
	private static Web.Net usual() throws Exception {
		return first;
	}

	private static final Web.Net first = Web.net;

	/** Before Android 9, pictures are read the old way: never larger than the screen needs, and only pictures. */
	@Test
	@Config(sdk = 26)
	public void picturesOnAndroid8() throws Exception {
		Context c = org.robolectric.RuntimeEnvironment.getApplication();
		BitmapDrawable d = (BitmapDrawable) Gifs.read(c, picture(Bitmap.CompressFormat.PNG, 3000, 20));
		Assert.assertTrue("" + d.getBitmap().getWidth(), d.getBitmap().getWidth() <= 1024);
		Assert.assertEquals(40, ((BitmapDrawable) Gifs.read(c, png())).getBitmap().getWidth());
		try {
			Gifs.read(c, "no picture".getBytes());
			Assert.fail("no picture");
		} catch (IOException e) {
			Assert.assertEquals("no picture", e.getMessage());
		}
	}
}

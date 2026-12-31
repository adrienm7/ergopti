package keyboard;

import android.content.*;
import android.net.ConnectivityManager;
import java.io.File;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.shadows.*;

/**
 * Every file of the languages, from the site to the keyboard. For a prerelease, « android.cjs read » runs it alone on the
 * files its applications will download, before they are published: the signed list of that prerelease, under the key of
 * the updates. The other days it reads those this build made.
 */
public class PublishedFilesTest extends Bench {

	private static final String SEPARATOR = "\\.";
	private static final String WORDS = "words";
	private final Context c = RuntimeEnvironment.getApplication();

	/** A phone where nothing came yet, whose user writes every language and has every family of hotstrings. */
	private void bare() {
		for (File f : LanguageFiles.folder(c).listFiles()) Assert.assertTrue(f.delete());
		c.getSharedPreferences("language-files", 0).edit().clear().commit();
		LanguageFiles.forget();
		SharedPreferences.Editor e = Store.prefs(c).edit().putBoolean("caps", false);
		for (String[] l : Languages.ALL) e.putBoolean(Predictor.LANGUAGE + l[0], true);
		for (Store.Family f : Store.FAMILIES) e.putBoolean("family_" + f.id, true);
		e.commit();
	}

	@SuppressWarnings("deprecation")
	@Before
	public void online() {
		ShadowConnectivityManager phone = Shadows.shadowOf(
			(ConnectivityManager) c.getSystemService(Context.CONNECTIVITY_SERVICE)
		);
		phone.setActiveNetworkInfo(
			ShadowNetworkInfo.newInstance(
				android.net.NetworkInfo.DetailedState.CONNECTED,
				ConnectivityManager.TYPE_WIFI,
				0,
				true,
				android.net.NetworkInfo.State.CONNECTED
			)
		);
	}

	@Test
	public void everyFileComesAndServes() throws Exception {
		LanguageSite site = new LanguageSite();
		Web.net = site;
		FileCatalog.Opened list = FileCatalog.open(site.signed, Shared.LanguageFiles.KEY, 0);
		Assert.assertEquals("the list is signed for this application", FileCatalog.NEWER, list.verdict);
		bare();
		start(1170);
		ShadowLooper.idleMainLooper(ASKS_AFTER, TimeUnit.MILLISECONDS);
		came();
		Set<String> kinds = new TreeSet<String>();
		int words = 0;
		for (FileCatalog.Entry e : list.catalog.files) {
			Assert.assertTrue(e.slot() + ": this application reads another format", e.known());
			String[] slot = e.slot().split(SEPARATOR);
			File held = LanguageFiles.stored(c, slot[0], slot[1]);
			Assert.assertNotNull(e.file + " did not come: " + LanguageFiles.looked(c), held);
			Assert.assertEquals(e.file, held.getName());
			int size = 0;
			for (byte[] part : LanguageFile.read(held)) size += part.length;
			Assert.assertTrue(e.file + " is empty", size > 0);
			kinds.add(e.kind);
			if (e.kind.equals(WORDS)) words++;
		}
		Assert.assertEquals(new TreeSet<String>(Arrays.asList(Shared.LanguageFiles.KINDS_ID)), kinds);
		Assert.assertEquals("the words of every language", Languages.ALL.length, words);
		// Each language alone, from the first start of its words to what they offer.
		for (String[] l : Languages.ALL) {
			for (String[] other : Languages.ALL)
				Store.prefs(c)
					.edit()
					.putBoolean(Predictor.LANGUAGE + other[0], other == l)
					.commit();
			start(1170);
			// Its words read as soon as they have their name, a moment before their download is told to be over.
			came();
			ready();
			Assert.assertEquals("", Languages.status(c, l[0]));
		}
	}
}

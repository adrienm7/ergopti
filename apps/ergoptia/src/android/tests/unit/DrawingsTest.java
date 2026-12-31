package keyboard;

import android.content.SharedPreferences;
import java.io.File;
import java.nio.file.Files;
import java.security.MessageDigest;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.annotation.Config;

/** The pictures of the themes come by themselves, once something shows them, and the keyboard wears them at once. */
@Config(qualifiers = "w390dp-h860dp-notnight-hdpi")
public class DrawingsTest extends Bench {

	private static final String SCENE = "scenes/planets.txt";
	private int asked;
	private SharedPreferences p;

	/** A release that has the pictures, and counts who asks for them. */
	private void published(boolean whole) throws Exception {
		final byte[] all = Files.readAllBytes(drawings().toPath());
		String digest = Downloads.hex(MessageDigest.getInstance("SHA-256").digest(all));
		Drawings.list = "https://example.org/\npictures\tp.zip\t" + all.length + "\t" + digest;
		Web.net = (address, most) -> {
			asked++;
			Assert.assertEquals("https://example.org/p.zip", address);
			return whole ? all : new byte[all.length];
		};
	}

	private void open() throws Exception {
		start(585);
		p = Store.prefs(k);
		came();
	}

	private Object behind() throws Exception {
		came();
		for (int i = 0; i < 100 && g("behind") == null; i++) {
			Thread.sleep(20);
			org.robolectric.shadows.ShadowLooper.idleMainLooper();
		}
		return g("behind");
	}

	@Test
	public void aThemeWithAPictureBringsIt() throws Exception {
		published(true);
		open();
		p.edit().putString("theme", "ocean").commit();
		came();
		Assert.assertEquals("no picture is worn", 0, asked);
		Assert.assertEquals("", Drawings.version(k));
		Assert.assertNull(Drawings.read(k, SCENE));
		p.edit().putString("theme", "planets").commit();
		k.onStartInputView(k.i, false);
		lay();
		Assert.assertNotNull("the keyboard wears it as soon as it is there", behind());
		Assert.assertEquals(1, asked);
		Assert.assertTrue(Drawings.read(k, SCENE).length > 100);
		Assert.assertNull(Drawings.read(k, "scenes/none.txt"));
		Assert.assertEquals("", Drawings.FILES.status(k, "pictures"));
	}

	/** The theme of the night counts too, and those of an earlier version serve until the new ones are there. */
	@Test
	public void theOnesOfAnEarlierVersionLeave() throws Exception {
		pictures(org.robolectric.RuntimeEnvironment.getApplication());
		open();
		Assert.assertEquals("pictures-test.zip", Drawings.version(k));
		published(true);
		p.edit().putString(Palette.NIGHT, "planets").commit();
		came();
		Assert.assertEquals(1, asked);
		Assert.assertNotEquals("pictures-test.zip", Drawings.version(k));
		Assert.assertFalse(new File(k.getFilesDir(), "pictures-test.zip").exists());
	}

	/** The page of the themes brings them too, whether the keyboard is there or not, and nothing takes them back. */
	@Test
	public void aPageBringsThemAlone() throws Exception {
		published(true);
		open();
		// The keyboard is there, and draws nothing yet.
		java.lang.reflect.Field ground = Clavier.class.getDeclaredField("fond");
		ground.setAccessible(true);
		Object fond = ground.get(k);
		ground.set(k, null);
		Drawings.arrived.run();
		ground.set(k, fond);
		Drawings.arrived = null;
		Drawings.show(k);
		came();
		String there = Drawings.version(k);
		Assert.assertNotEquals("", there);
		Drawings.FILES.clear(k, "pictures", null);
		Assert.assertEquals(there, Drawings.version(k));
	}

	@Test
	public void aDamagedFileIsNotKept() throws Exception {
		published(false);
		open();
		Drawings.show(k);
		came();
		Assert.assertEquals(1, asked);
		Assert.assertEquals("", Drawings.version(k));
		Assert.assertTrue(Drawings.FILES.status(k, "pictures").contains("abîmés"));
	}

	/** The complete app has them from the start, reads them where they are and asks nobody, whatever a release offers. */
	@Test
	public void theCompleteAppAsksNobody() throws Exception {
		published(true);
		Drawings.within = c -> new java.io.FileInputStream(drawings());
		open();
		p.edit().putString("theme", "planets").commit();
		k.onStartInputView(k.i, false);
		lay();
		Assert.assertNotNull(behind());
		Drawings.show(k);
		came();
		Assert.assertEquals("nothing is downloaded", 0, asked);
		Assert.assertTrue(Drawings.FILES.offers(k).isEmpty());
		Assert.assertTrue(Drawings.read(k, SCENE).length > 100);
		Assert.assertNull(Drawings.read(k, "scenes/none.txt"));
		for (String f : k.fileList()) Assert.assertFalse(f, f.startsWith("pictures-"));
	}

	/** An app built by hand holds the file itself. */
	@Test
	public void anAppMayCarryThem() throws Exception {
		open();
		Assert.assertEquals(
			Store.asset(k, "pictures.tsv"),
			new String(Drawings.FILES.carried(k, "pictures.tsv", 0), "UTF-8")
		);
		Assert.assertTrue("no release to ask", Drawings.FILES.offers(k).isEmpty());
	}
}

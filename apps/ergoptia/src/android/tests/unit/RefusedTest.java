package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.zip.GZIPOutputStream;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLog;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** What the application was not built with, or wrote wrong, stops at once and says its name; a file that stays is told. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class RefusedTest {

	private final Context c = RuntimeEnvironment.getApplication();
	private final SharedPreferences prefs = Store.prefs(c);

	private interface Asked {
		void run() throws Exception;
	}

	private static String refusal(Class<? extends Exception> kind, Asked a) {
		try {
			a.run();
		} catch (Exception e) {
			Assert.assertEquals(kind, e.getClass());
			return e.getMessage();
		}
		throw new AssertionError("not refused");
	}

	private static String wrong(Asked a) {
		return refusal(IllegalStateException.class, a);
	}

	private static <T> T read(Class<?> of, Class<T> gives, Class<?> takes, Object value) {
		return gives.cast(ReflectionHelpers.callStaticMethod(of, "read", new ClassParameter<Object>((Class) takes, value)));
	}

	@Test
	public void filesOfTheApplication() {
		Assert.assertEquals("none.txt", wrong(() -> Store.asset(c, "none.txt")));
		Assert.assertEquals("none.bin", wrong(() -> Store.carried(c, "none.bin")));
		// A list is no object.
		Assert.assertEquals("index.json", wrong(() -> Store.data(c, "index.json")));
		Assert.assertEquals("board none", wrong(() -> Store.board(c, "none")));
		Assert.assertEquals("layout none", wrong(() -> Store.layout(c, "none")));
	}

	@Test
	public void textsTheApplicationWrote() throws Exception {
		prefs.edit().putString("own_ergopti", "[").putString("long_ergopti", "[").apply();
		Assert.assertEquals("own keys of ergopti", wrong(() -> Store.own(c, "ergopti")));
		Assert.assertEquals("long_ergopti", wrong(() -> Held.changed(prefs, "ergopti")));
		prefs.edit().putString("own_ergopti", "{\"KeyA\":\"b\"}").apply();
		Assert.assertEquals("layout ergopti", wrong(() -> Store.layout(c, "ergopti")));
		File own = new File(Store.imported(c), "own-1.json");
		Files.write(own.toPath(), new byte[] { '[' });
		Assert.assertEquals("index", wrong(() -> Store.items(c)));
		// A folder where the file should be cannot be read at all.
		Assert.assertTrue(own.delete() && own.mkdir());
		Assert.assertEquals("index", wrong(() -> Store.items(c)));
		Packs.Files broken = new Packs.Files() {
			public InputStream open(String path) {
				return new ByteArrayInputStream("a\t{\n".getBytes(StandardCharsets.UTF_8));
			}
		};
		Assert.assertEquals("layout a", refusal(IOException.class, () -> Packs.layout(broken, "a")));
	}

	@Test
	public void namesOutsideTheirList() {
		prefs.edit().putBoolean(HomeKeys.ON, true).putString(HomeKeys.ORDER, "none").apply();
		Assert.assertEquals(
			"home row order none",
			refusal(IllegalArgumentException.class, () -> HomeKeys.machine(prefs, null))
		);
		Assert.assertEquals(
			"icon: X",
			refusal(IllegalArgumentException.class, () -> {
				try {
					read(Icons.class, Object.class, String.class, "X1 2");
				} catch (RuntimeException e) {
					throw e.getCause() instanceof Exception ? (Exception) e.getCause() : e;
				}
			})
		);
	}

	@Test
	public void theFolderOfTheLayouts() throws Exception {
		File d = new File(c.getFilesDir(), "layouts");
		Assert.assertTrue(d.createNewFile());
		Assert.assertEquals("layouts folder", wrong(() -> Store.imported(c)));
	}

	/** A folder that holds something is what no deletion takes away. */
	@Test
	public void aFileThatStaysIsTold() throws Exception {
		File f = new File(c.getFilesDir(), "old.part");
		Store.drop(f);
		Assert.assertTrue(f.createNewFile());
		Store.drop(f);
		Assert.assertFalse(f.exists());
		Assert.assertEquals(0, ShadowLog.getLogsForTag("Clavier").size());
		VaultTest.stuck(f);
		Store.drop(f);
		Assert.assertTrue(f.exists());
		Assert.assertEquals("not deleted, in " + c.getFilesDir().getName(), ShadowLog.getLogsForTag("Clavier").get(0).msg);
	}

	/** A Backspace alone in its row has no neighbor to leave a gap for, and keeps its place. */
	@Test
	public void aBackspaceWithoutNeighbor() {
		Board b = new Board();
		Board.Key back = new Board.Key(Board.BACK, null, 3, 0, 2);
		b.keys.add(back);
		b.free(.5f);
		Assert.assertEquals(3, back.x, 0);
		Assert.assertEquals(2, back.w, 0);
		b.keys.add(new Board.Key(Board.CHAR, "KeyP", 2, 0, 1));
		b.free(.5f);
		Assert.assertEquals(3.5f, back.x, 0);
		Assert.assertEquals(1.5f, back.w, 0);
	}

	/** An empty line between two words, and a last line that nothing ends, lose no word to draw. */
	@Test
	public void drawnWordsOfALooseFile() throws Exception {
		byte[] words = "@lexicon\n9\tab\n\n9\tac".getBytes(StandardCharsets.UTF_8);
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		OutputStream zip = new GZIPOutputStream(out);
		zip.write((words.length + "\n").getBytes(StandardCharsets.UTF_8));
		zip.write(words);
		zip.close();
		File f = new File(c.getFilesDir(), "loose.gz");
		Files.write(f.toPath(), out.toByteArray());
		Glide.Keys keys = new Glide.Keys() {
			public float[] of(char letter) {
				return new float[] { "abc".indexOf(letter) * 3, 0 };
			}
		};
		Glide.Tree tree = read(Drawn.class, Glide.Tree.class, File.class, f);
		for (int i = 1; i <= 2; i++) Assert.assertEquals(
			i == 1 ? "ab" : "ac",
			new Glide().find(new float[] { 0, 3 * i }, new float[] { 0, 0 }, 2, keys, 3, tree).get(0).word
		);
	}
}

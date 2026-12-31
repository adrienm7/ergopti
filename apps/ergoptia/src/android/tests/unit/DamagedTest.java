package keyboard;

import java.io.File;
import java.nio.file.Files;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLog;

/** A file of the user that reads no more: set aside once for each fault, and forgotten when the user says so. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class DamagedTest {

	private final File folder = RuntimeEnvironment.getApplication().getFilesDir();

	private static String log() {
		StringBuilder b = new StringBuilder();
		for (ShadowLog.LogItem i : ShadowLog.getLogsForTag("Clavier")) b.append(i.msg).append('\n');
		return b.toString();
	}

	@Test
	public void eachOneKeepsItsPlace() throws Exception {
		File f = new File(folder, "own.json"),
			other = new File(folder, "other.json");
		for (String text : new String[] { "first", "second" }) {
			Store.write(f, text);
			Damaged.aside(f);
			Assert.assertFalse(f.exists());
		}
		Store.write(other, "whole");
		Assert.assertEquals("first", new String(Files.readAllBytes(new File(folder, "own.json.damaged").toPath())));
		Assert.assertEquals("second", new String(Files.readAllBytes(new File(folder, "own.json.damaged-2").toPath())));
		Assert.assertTrue(Damaged.any(f));
		Assert.assertFalse(Damaged.any(other));
		// Only those written before the moment asked for go.
		Assert.assertTrue(new File(folder, "own.json.damaged").setLastModified(1000));
		Damaged.forget(f, 2000);
		Assert.assertFalse(new File(folder, "own.json.damaged").exists());
		Assert.assertTrue(new File(folder, "own.json.damaged-2").exists());
		Damaged.forget(f);
		Assert.assertFalse(Damaged.any(f));
		Assert.assertTrue(other.exists());
	}

	@Test
	public void whatCannotMoveOrGoIsSaid() throws Exception {
		File nowhere = new File(folder, "none/own.json");
		Damaged.aside(nowhere);
		Assert.assertTrue(log(), log().contains("own.json is damaged, and stays where it was"));
		Assert.assertFalse(Damaged.any(nowhere));
		File stuck = new File(folder, "own.json.damaged");
		VaultTest.stuck(stuck);
		try {
			Damaged.forget(new File(folder, "own.json"));
			Assert.fail("forgotten");
		} catch (IllegalStateException e) {
			Assert.assertEquals("own.json.damaged not deleted", e.getMessage());
		}
		Assert.assertTrue(stuck.exists());
	}
}

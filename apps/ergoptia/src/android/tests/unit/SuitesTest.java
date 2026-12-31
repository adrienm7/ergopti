package keyboard;

import static org.junit.Assert.*;

import java.nio.file.*;
import org.junit.*;
import org.junit.rules.TemporaryFolder;

/** A worker removes what the suite it ran left on the disk, and nothing else. */
public class SuitesTest {

	@Rule
	public final TemporaryFolder folder = new TemporaryFolder();

	@Test
	public void onlyTheFoldersOfTheSuiteThatEndedAreEmptied() throws Exception {
		Path own = folder.getRoot().toPath();
		Path ended = Files.createDirectories(own.resolve("robolectric-BarTest_one12/data/code_cache"));
		Files.write(ended.resolve("words.bin"), new byte[] { 1 });
		Path other = Files.createDirectories(own.resolve("robolectric-BarEndsTest_one12"));
		Path shared = Files.createDirectories(own.resolve("robolectric-nativeruntime12"));
		Suites.forget("BarTest", own);
		assertArrayEquals(new String[0], own.resolve("robolectric-BarTest_one12").toFile().list());
		assertTrue(Files.exists(other));
		assertTrue(Files.exists(shared));
	}
}

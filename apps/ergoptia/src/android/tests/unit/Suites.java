package keyboard;

import java.io.IOException;
import java.nio.file.*;
import org.junit.runner.*;
import org.junit.runner.notification.*;

/**
 * One worker of the suites. Every worker is given the same names in the same order and takes the next one nobody took,
 * by creating its file in the queue; it then writes there how many tests ran. The runner reads those files: a suite
 * without its count was lost.
 *
 * USAGE: Suites (queue folder) (class name)...
 */
public final class Suites {

	private Suites() {}

	public static void main(String[] a) {
		int status = 2;
		try {
			status = work(a) > 0 ? 1 : 0;
			held();
		} catch (Throwable e) {
			// A full disk, once: the count of a suite could not be written, and four idle workers held a push for ever.
			e.printStackTrace();
		} finally {
			// Robolectric leaves threads behind that would keep the worker alive.
			System.exit(status);
		}
	}

	/** Says the most memory this worker held, pictures included, where Linux tells it. */
	private static void held() throws IOException {
		Path own = Paths.get("/proc/self/status");
		if (Files.exists(own)) for (String line : Files.readAllLines(own))
			if (line.startsWith("VmHWM:")) System.out.println("Memory of this worker, at most: " + line.substring(6).trim());
	}

	private static int work(String[] a) throws Exception {
		Path queue = Paths.get(a[0]);
		int failed = 0;
		for (int i = 1; i < a.length; i++) {
			Path mine = queue.resolve(a[i]);
			try {
				Files.createFile(mine);
			} catch (FileAlreadyExistsException taken) {
				continue;
			}
			failed += run(a[i], mine);
			forget(a[i], Paths.get(System.getProperty("java.io.tmpdir")));
			// The pictures a suite drew are given back only once Java has cleaned: they would add up from suite to suite.
			System.gc();
		}
		return failed;
	}

	/**
	 * Removes what the tests of a suite kept on the disk. Robolectric does it when the worker ends: each test unpacks the
	 * dictionaries for itself, and the thousand tests together filled twelve gigabytes. The folder is this worker's own. The
	 * empty folder of each test stays: Robolectric looks for it at the end.
	 */
	static void forget(String name, Path own) throws IOException {
		try (DirectoryStream<Path> kept = Files.newDirectoryStream(own, "robolectric-" + name + "_*")) {
			for (Path test : kept) empty(test);
		}
	}

	private static void empty(Path folder) throws IOException {
		try (DirectoryStream<Path> inside = Files.newDirectoryStream(folder)) {
			for (Path one : inside) {
				if (Files.isDirectory(one, LinkOption.NOFOLLOW_LINKS)) empty(one);
				Files.delete(one);
			}
		}
	}

	private static int run(String name, Path mine) throws ClassNotFoundException, IOException {
		JUnitCore core = new JUnitCore();
		core.addListener(
			new RunListener() {
				public void testFailure(Failure f) {
					System.out.println("FAILED " + f.getTestHeader() + "\n" + f.getTrimmedTrace());
				}
			}
		);
		Result r = core.run(Class.forName("keyboard." + name));
		Files.write(
			mine,
			(r.getRunCount() + " " + r.getFailureCount() + " " + r.getIgnoreCount() + " " + r.getRunTime()).getBytes("UTF-8")
		);
		return r.getFailureCount();
	}
}

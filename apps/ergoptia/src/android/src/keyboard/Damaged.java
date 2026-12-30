package keyboard;

import android.util.Log;
import java.io.File;
import java.util.ArrayList;
import java.util.List;

/**
 * The files of the user that can be read no more. The keyboard goes on without one, and sets it aside under another name: what
 * it writes next would erase it, and nothing of the user goes in silence.
 */
final class Damaged {

	private static final String MARK = ".damaged";

	private Damaged() {}

	/** Moves a file under the first free name; an earlier one stays where it is. */
	static void aside(File f) {
		File to = new File(f.getPath() + MARK);
		for (int i = 2; to.exists(); i++) to = new File(f.getPath() + MARK + "-" + i);
		if (f.renameTo(to)) Log.w("Clavier", f.getName() + " is damaged, now " + to.getName());
		else Log.w("Clavier", f.getName() + " is damaged, and stays where it was");
	}

	/** Whether a version of this file was set aside. */
	static boolean any(File f) {
		return !all(f).isEmpty();
	}

	/** Forgets every version of it. */
	static void forget(File f) {
		forget(f, Long.MAX_VALUE);
	}

	/** Forgets those written before this moment. */
	static void forget(File f, long end) {
		for (File one : all(f))
			if (one.lastModified() <= end && !one.delete()) throw new IllegalStateException(one.getName() + " not deleted");
	}

	private static List<File> all(File f) {
		List<File> all = new ArrayList<File>();
		File[] files = f.getParentFile().listFiles();
		if (files == null) return all;
		for (File one : files) if (one.getName().startsWith(f.getName() + MARK)) all.add(one);
		return all;
	}
}

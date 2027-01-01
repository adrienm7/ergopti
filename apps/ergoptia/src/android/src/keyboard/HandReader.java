package keyboard;

import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import ergopti.handwriting.Ink;
import ergopti.handwriting.Reader;
import ergopti.handwriting.Tree;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Reads the ink of the writing area away from the thread that draws it, in the order it was written. The network is in
 * memory only while the area is open; the ink leaves this class as words, and is kept nowhere.
 */
final class HandReader {

	interface Host {
		/** The words of one ink, in the thread of the screen; none when nothing was read. */
		void read(List<Reader.Word> words);
	}

	static final String FILE = "handwriting.bin";
	/** How many readings of a word are looked for: the text before chooses among them. */
	private static final int MOST = Shared.Tuning.HANDWRITING_READINGS;
	/** The least height of a small letter, in dp: what is smaller is a dot or a comma. */
	private static final float LEAST = Shared.Tuning.HANDWRITING_LEAST;

	private final Context c;
	private final Host host;
	private final Handler screen = new Handler(Looper.getMainLooper());
	private final ExecutorService work = Executors.newSingleThreadExecutor();
	private Reader reader;

	HandReader(Context c, Host host) {
		this.c = c;
		this.host = host;
	}

	/** Reads the network before the first word asks for it. */
	void opens() {
		work.execute(
			new Runnable() {
				public void run() {
					reader = new Reader(Store.carried(c, FILE));
				}
			}
		);
	}

	/** @param trees The words that may be read, asked in the thread that reads: they may still be on their way. */
	void read(final Ink ink, final java.util.concurrent.Callable<Glide.Tree[]> trees) {
		final float least = LEAST * c.getResources().getDisplayMetrics().density;
		work.execute(
			new Runnable() {
				public void run() {
					Glide.Tree[] of;
					try {
						of = trees.call();
					} catch (Exception e) {
						throw new IllegalStateException("the words of the writing area", e);
					}
					final List<Reader.Word> words = reader.read(ink, least, MOST, Arrays.copyOf(of, of.length, Tree[].class));
					screen.post(
						new Runnable() {
							public void run() {
								host.read(words);
							}
						}
					);
				}
			}
		);
	}

	/** What was written is still read, then the memory is given back. */
	void closes() {
		work.shutdown();
	}
}

package keyboard;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.Locale;
import java.util.zip.GZIPOutputStream;

/**
 * The files of the logs. Each kind has its own, cut by day and by size: the oldest go first. A batch of lines is one gzip
 * stream added to the end of its file, and streams one after the other are one stream: nothing is ever written again, and
 * a file that an end of the process cut keeps all its batches but the last.
 */
final class LogFiles {

	enum Kind {
		/** Starts, errors and times: always written. */
		PLAIN("log", Shared.Tuning.LOGS_PLAIN_BYTES),
		/** What was typed and where: only while the user asked for it. */
		DETAILED("trace", Shared.Tuning.LOGS_DETAILED_BYTES);

		final String name;
		final long most;

		Kind(String name, long most) {
			this.name = name;
			this.most = most;
		}
	}

	static final String END = ".jsonl.gz";
	private static final int DAYS = Shared.Tuning.LOGS_DAYS,
		PARTS = Shared.Tuning.LOGS_PARTS;

	/** A file as the rules see it. */
	static final class Part {

		final String name;
		final long size;

		Part(String name, long size) {
			this.name = name;
			this.size = size;
		}

		/** « log-2026-12-31-000.jsonl.gz ». */
		static String named(Kind kind, LocalDate day, int number) {
			return String.format(Locale.ROOT, "%s-%s-%03d%s", kind.name, day, number, END);
		}

		LocalDate day() {
			int from = name.indexOf('-') + 1;
			return LocalDate.parse(name.substring(from, from + 10));
		}

		int number() {
			return Integer.parseInt(name.substring(name.lastIndexOf('-') + 1, name.indexOf('.')));
		}
	}

	private final File folder;

	LogFiles(File folder) {
		this.folder = folder;
	}

	/** The files of a kind, the oldest first. */
	private List<Part> parts(Kind kind) {
		List<Part> l = new ArrayList<Part>();
		File[] files = folder.listFiles();
		if (files == null) return l;
		Arrays.sort(files);
		for (File f : files) if (f.getName().startsWith(kind.name + "-")) l.add(new Part(f.getName(), f.length()));
		return l;
	}

	/** The file of this day that takes so many more bytes: the last one, or a new one when that one is full. */
	static String next(List<Part> parts, Kind kind, LocalDate day, long more) {
		int number = 0;
		for (Part p : parts)
			if (p.day().equals(day)) number = p.size + more > kind.most / PARTS ? p.number() + 1 : p.number();
		return Part.named(kind, day, number);
	}

	/** The files that go: those of too many days ago, then the oldest until the others fit; the newest one always stays. */
	static List<Part> gone(List<Part> parts, Kind kind, LocalDate today) {
		List<Part> out = new ArrayList<Part>();
		long all = 0;
		for (Part p : parts) all += p.size;
		for (Part p : parts) {
			boolean old = p.day().isBefore(today.minusDays(DAYS)),
				last = p == parts.get(parts.size() - 1);
			if (!old && (all <= kind.most || last)) continue;
			out.add(p);
			all -= p.size;
		}
		return out;
	}

	/** Adds lines to the file of the day. */
	synchronized void add(Kind kind, LocalDate day, String lines) throws IOException {
		byte[] batch = zipped(lines);
		if (!folder.isDirectory() && !folder.mkdirs()) throw new IOException("no folder for the logs");
		List<Part> parts = parts(kind);
		File to = new File(folder, next(parts, kind, day, batch.length));
		boolean first = !to.exists();
		try (FileOutputStream out = new FileOutputStream(to, true)) {
			out.write(batch);
		}
		if (first) tidy(day);
	}

	static byte[] zipped(String lines) throws IOException {
		ByteArrayOutputStream b = new ByteArrayOutputStream();
		try (GZIPOutputStream z = new GZIPOutputStream(b)) {
			z.write(lines.getBytes(StandardCharsets.UTF_8));
		}
		return b.toByteArray();
	}

	/** Erases what is too old or too much. */
	synchronized void tidy(LocalDate today) throws IOException {
		for (Kind k : Kind.values()) for (Part p : gone(parts(k), k, today)) delete(p);
	}

	private void delete(Part p) throws IOException {
		if (!new File(folder, p.name).delete()) throw new IOException(p.name + " not deleted");
	}

	/** Erases everything. */
	synchronized void forget() throws IOException {
		for (Kind k : Kind.values()) for (Part p : parts(k)) delete(p);
	}

	synchronized long size(Kind kind) {
		long all = 0;
		for (Part p : parts(kind)) all += p.size;
		return all;
	}

	/** One file of them all, these lines first. */
	synchronized void copy(String header, OutputStream out) throws IOException {
		out.write(zipped(header));
		byte[] some = new byte[1 << 16];
		for (Kind k : Kind.values())
			for (Part p : parts(k))
				try (InputStream in = new FileInputStream(new File(folder, p.name))) {
					for (int n; (n = in.read(some)) > 0; ) out.write(some, 0, n);
				}
	}
}

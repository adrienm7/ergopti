package keyboard;

import java.io.DataInputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.RandomAccessFile;
import java.util.zip.GZIPInputStream;

/** What a file of the languages holds: the length of each of its parts on a first line, then the parts, all packed. */
final class LanguageFile {

	/** The most a file may hold once unpacked. */
	private static final int UNPACKED_MOST = 16 << 20;
	/** The most the first line may be: three numbers of that size. */
	private static final int LINE_MOST = 32;
	/** Bytes of a packed file read at once: 512 without it, thousands of calls. */
	private static final int READ_AT_ONCE = 1 << 16;

	private LanguageFile() {}

	/**
	 * Every part. Each is unpacked where it stays: megabytes that no copy passes through, since this is most of what the
	 * first opening after an install waits for.
	 */
	static byte[][] read(File file) throws IOException {
		int all = unpacked(file);
		DataInputStream in = open(file);
		try {
			String line = line(in);
			int[] lengths = lengths(line, all);
			int left = all - line.length() - 1;
			// Before the signed list, only the length of the first part was said: the other one is the rest.
			if (lengths.length == 1) lengths = new int[] { lengths[0], Math.max(0, left - lengths[0]) };
			byte[][] parts = new byte[lengths.length][];
			for (int i = 0; i < parts.length; i++) {
				left -= lengths[i];
				if (left < 0) throw new IOException("cut short");
				in.readFully((parts[i] = new byte[lengths[i]]));
			}
			// Reading past the end is what checks the sum of the whole file.
			if (left != 0 || in.read() >= 0) throw new IOException("longer than it says");
			return parts;
		} finally {
			in.close();
		}
	}

	/** One part, whatever comes after it: the first ones cost little of a long file. */
	static byte[] part(File file, int which) throws IOException {
		InputStream in = from(file, which);
		try {
			return ((Part) in).rest();
		} finally {
			in.close();
		}
	}

	/** Reads one part as it comes. */
	static InputStream from(File file, int which) throws IOException {
		DataInputStream in = open(file);
		boolean read = false;
		try {
			int[] lengths = lengths(line(in), UNPACKED_MOST);
			if (which >= lengths.length) throw new IOException("no part " + which);
			for (int i = 0; i < which; i++) for (int left = lengths[i]; left > 0; ) {
				int n = in.skipBytes(left);
				if (n <= 0) throw new IOException("cut short");
				left -= n;
			}
			read = true;
			return new Part(in, lengths[which]);
		} finally {
			if (!read) in.close();
		}
	}

	/** A part of a file, and nothing after it. */
	private static final class Part extends InputStream {

		private final DataInputStream in;
		private int left;

		Part(DataInputStream in, int length) {
			this.in = in;
			left = length;
		}

		byte[] rest() throws IOException {
			byte[] all = new byte[left];
			in.readFully(all);
			left = 0;
			return all;
		}

		@Override
		public int read() throws IOException {
			if (left == 0) return -1;
			left--;
			return in.readUnsignedByte();
		}

		@Override
		public int read(byte[] b, int from, int most) throws IOException {
			if (left == 0) return -1;
			int n = in.read(b, from, Math.min(most, left));
			if (n <= 0) throw new IOException("cut short");
			left -= n;
			return n;
		}

		@Override
		public void close() throws IOException {
			in.close();
		}
	}

	private static DataInputStream open(File file) throws IOException {
		FileInputStream in = new FileInputStream(file);
		try {
			return new DataInputStream(new GZIPInputStream(in, READ_AT_ONCE));
		} catch (IOException e) {
			in.close();
			throw e;
		}
	}

	/** How long a file is once unpacked, which its last bytes tell. */
	private static int unpacked(File file) throws IOException {
		RandomAccessFile f = new RandomAccessFile(file, "r");
		try {
			f.seek(Math.max(0, f.length() - Integer.BYTES));
			int bytes = Integer.reverseBytes(f.readInt());
			if (bytes < 0 || bytes > UNPACKED_MOST) throw new IOException("too large");
			return bytes;
		} finally {
			f.close();
		}
	}

	private static String line(DataInputStream in) throws IOException {
		StringBuilder r = new StringBuilder();
		for (int b; (b = in.readUnsignedByte()) != '\n'; ) {
			if (r.length() == LINE_MOST) throw new IOException("no length");
			r.append((char) b);
		}
		return r.toString();
	}

	private static int[] lengths(String line, int most) throws IOException {
		String[] said = line.split(" ", -1);
		int[] r = new int[said.length];
		try {
			for (int i = 0; i < r.length; i++) {
				r[i] = Integer.parseInt(said[i]);
				if (r[i] < 0 || r[i] > most) throw new IOException("cut short");
			}
		} catch (NumberFormatException e) {
			throw new IOException("no length", e);
		}
		return r;
	}
}

// packages/features/dictionary/src/android/engine/PreparedWriter.java
package ergopti.dictionary;

import java.io.IOException;
import java.io.OutputStream;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/** Writes numbers and texts the way PreparedReader reads them: each one at a multiple of four bytes, its length first. */
final class PreparedWriter {

	private static final int CHUNK = 1 << 13;
	private final OutputStream out;
	private final ByteBuffer chunk = ByteBuffer.allocate(CHUNK).order(ByteOrder.LITTLE_ENDIAN);

	PreparedWriter(OutputStream out) {
		this.out = out;
	}

	void number(int value) throws IOException {
		numbersOnly(new int[] { value });
	}

	void numbers(int[] values) throws IOException {
		number(values.length);
		numbersOnly(values);
	}

	private void numbersOnly(int[] values) throws IOException {
		for (int from = 0; from < values.length; ) {
			int count = Math.min(values.length - from, CHUNK / Integer.BYTES);
			chunk.clear();
			chunk.asIntBuffer().put(values, from, count);
			out.write(chunk.array(), 0, count * Integer.BYTES);
			from += count;
		}
	}

	void bytes(byte[] values) throws IOException {
		some(values, 0, values.length);
	}

	private void some(byte[] values, int from, int length) throws IOException {
		number(length);
		out.write(values, from, length);
		out.write(new byte[-length & (Integer.BYTES - 1)]);
	}

	void text(String value) throws IOException {
		bytes(Vocabulary.bytes(value));
	}

	/** The whole of a text that the reader leaves in the file. */
	void kept(ByteBuffer text) throws IOException {
		if (text.hasArray()) {
			some(text.array(), text.arrayOffset(), text.limit());
			return;
		}
		byte[] all = new byte[text.limit()];
		ByteBuffer whole = text.duplicate();
		whole.position(0);
		whole.get(all);
		bytes(all);
	}
}

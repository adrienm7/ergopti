// packages/features/dictionary/src/android/engine/PreparedReader.java
package ergopti.dictionary;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

/** Reads, in the same order, what PreparedWriter wrote. */
final class PreparedReader {
	private final ByteBuffer in;

	PreparedReader(ByteBuffer file) {
		in = file.duplicate().order(ByteOrder.LITTLE_ENDIAN);
	}

	int number() {
		return in.getInt();
	}

	int[] numbers() {
		int[] values = new int[number()];
		in.asIntBuffer().get(values);
		in.position(in.position() + values.length * Integer.BYTES);
		return values;
	}

	private void align() {
		in.position(in.position() + (-in.position() & Integer.BYTES - 1));
	}

	byte[] bytes() {
		byte[] values = new byte[number()];
		in.get(values);
		align();
		return values;
	}

	String text() {
		byte[] value = bytes();
		return Vocabulary.text(value, 0, value.length);
	}

	/** A text left where it is. */
	ByteBuffer kept() {
		int length = number();
		ByteBuffer text = in.slice();
		text.limit(length);
		in.position(in.position() + length);
		align();
		return text;
	}
}

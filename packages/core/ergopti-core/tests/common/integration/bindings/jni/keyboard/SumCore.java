// packages/core/ergopti-core/tests/common/integration/bindings/jni/keyboard/SumCore.java

package keyboard;

import java.nio.charset.StandardCharsets;

/** The sums of the shared core, through JNI: what Sum.of answers, from the one implementation. */
final class SumCore {

	static {
		System.loadLibrary("ergopti_jni");
	}

	private SumCore() {}

	private static native byte[] of(byte[] text, char separator);

	/** The result of the sum this text ends with, « = » included, or null when it ends with none. */
	static String of(String before, char separator) {
		byte[] result = of(before.getBytes(StandardCharsets.UTF_8), separator);
		return result == null ? null : new String(result, StandardCharsets.UTF_8);
	}
}

// packages/core/ergopti-core/tests/common/integration/bindings/jni/keyboard/ReplayVectors.java

package keyboard;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * Replays sum_vectors.json through the shared core (SumCore) and through the current
 * Java port (Sum.java), then times both: the figures of the shared-core plan.
 * Usage: java -Djava.library.path=<dir> keyboard.ReplayVectors <sum_vectors.json>
 */
public final class ReplayVectors {

	private static final int ROUNDS = 200_000;
	/** One vector per line, as the file writes them. */
	private static final Pattern VECTOR = Pattern.compile(
		"\"text\": (\"(?:[^\"\\\\]|\\\\.)*\"), \"separator\": \"(.)\", \"expected\": (null|\"(?:[^\"\\\\]|\\\\.)*\")"
	);

	private record Vector(String text, char separator, String expected) {}

	private static String unquote(String quoted) {
		if (quoted.equals("null")) return null;
		String inner = quoted.substring(1, quoted.length() - 1);
		if (inner.indexOf('\\') >= 0) throw new IllegalArgumentException("escapes are not read: " + quoted);
		return inner;
	}

	public static void main(String[] arguments) throws Exception {
		List<Vector> vectors = new ArrayList<>();
		Matcher found = VECTOR.matcher(Files.readString(Path.of(arguments[0]), StandardCharsets.UTF_8));
		while (found.find()) vectors.add(new Vector(unquote(found.group(1)), found.group(2).charAt(0), unquote(found.group(3))));
		if (vectors.isEmpty()) throw new IllegalStateException("no vector read");
		int coreFailures = 0, portFailures = 0;
		for (Vector v : vectors) {
			String core = SumCore.of(v.text, v.separator);
			if (!java.util.Objects.equals(core, v.expected)) {
				coreFailures++;
				System.out.printf("FAIL core %s: expected %s, got %s%n", v.text, v.expected, core);
			}
			// Sum.java reads the separator from the default locale.
			Locale.setDefault(v.separator == ',' ? Locale.FRANCE : Locale.US);
			String port = Sum.of(v.text);
			if (!java.util.Objects.equals(port, v.expected)) {
				portFailures++;
				System.out.printf("FAIL Sum.java %s: expected %s, got %s%n", v.text, v.expected, port);
			}
		}
		System.out.printf("jni core: %d/%d vectors pass%n", vectors.size() - coreFailures, vectors.size());
		System.out.printf("Sum.java: %d/%d vectors pass%n", vectors.size() - portFailures, vectors.size());
		Locale.setDefault(Locale.FRANCE);
		String text = "Il reste 100 - 37,5 = ";
		for (int warm = 0; warm < 3; warm++) {
			long started = System.nanoTime();
			for (int i = 0; i < ROUNDS; i++) SumCore.of(text, ',');
			long core = System.nanoTime() - started;
			started = System.nanoTime();
			for (int i = 0; i < ROUNDS; i++) Sum.of(text);
			long port = System.nanoTime() - started;
			if (warm == 2) System.out.printf("per call: jni core %d ns, Sum.java %d ns%n", core / ROUNDS, port / ROUNDS);
		}
		System.exit(coreFailures + portFailures == 0 ? 0 : 1);
	}
}

package keyboard;

import android.util.JsonWriter;
import java.io.IOException;
import java.io.StringWriter;

/** One line of the logs: an object of JSON that begins with its kind, « k ». */
abstract class LogLine {

	private final String kind;

	LogLine(String kind) {
		this.kind = kind;
	}

	/** Writes the fields, each after its name. */
	abstract void fields(JsonWriter j) throws IOException;

	@Override
	public String toString() {
		StringWriter s = new StringWriter();
		JsonWriter j = new JsonWriter(s);
		try {
			j.beginObject().name("k").value(kind);
			fields(j);
			j.endObject();
		} catch (IOException e) {
			throw new IllegalStateException("line " + kind, e);
		}
		return s.append('\n').toString();
	}

	/** How the logs call a value: its name, in small letters. */
	static String id(Enum<?> e) {
		return e.name().toLowerCase(java.util.Locale.ROOT);
	}

	/** A number with so many decimals at most: a place on the screen needs no more, and a file of them is half as long. */
	static void rounded(JsonWriter j, double v, int decimals) throws IOException {
		double by = Math.pow(10, decimals),
			r = Math.round(v * by) / by;
		if (r == Math.rint(r)) j.value((long) r);
		else j.value(r);
	}
}

package keyboard;

import android.graphics.Color;
import java.nio.charset.StandardCharsets;
import java.nio.file.*;
import org.json.*;

/** The eyes that see colors otherwise, from the shared data: what each makes of a color, and of two side by side. */
enum Eyes {
	PROTANOPIA,
	DEUTERANOPIA,
	TRITANOPIA,
	ACHROMATOPSIA;

	/** The shared matrices and the cases that prove a copy of this reads them well. */
	static final JSONObject SHARED = shared();

	private final double[] matrix = new double[9];

	private static JSONObject shared() {
		try {
			Path file = Paths.get(System.getProperty("ergopti.packages")).resolve(
				"features/touch-keyboard/tests/common/unit/color_vision.json"
			);
			return new JSONObject(new String(Files.readAllBytes(file), StandardCharsets.UTF_8));
		} catch (Exception e) {
			throw new AssertionError(e);
		}
	}

	/** Its name in the shared data. */
	String id() {
		return name().toLowerCase(java.util.Locale.ROOT);
	}

	private double[] matrix() {
		if (matrix[0] == 0) try {
			JSONArray all = SHARED.getJSONObject("eyes").getJSONArray(id());
			for (int i = 0; i < 9; i++) matrix[i] = all.getDouble(i);
		} catch (JSONException e) {
			throw new AssertionError(e);
		}
		return matrix;
	}

	private static double linear(int c) {
		double x = c / 255.0;
		return x <= .04045 ? x / 12.92 : Math.pow((x + .055) / 1.055, 2.4);
	}

	private static int coded(double x) {
		return (int) Math.round(255 * (x <= .0031308 ? x * 12.92 : 1.055 * Math.pow(x, 1 / 2.4) - .055));
	}

	private double[] light(int color) {
		double[] m = matrix(),
			in = { linear(Color.red(color)), linear(Color.green(color)), linear(Color.blue(color)) },
			out = new double[3];
		for (int i = 0; i < 3; i++) out[i] = Math.max(
			0,
			Math.min(1, m[3 * i] * in[0] + m[3 * i + 1] * in[1] + m[3 * i + 2] * in[2])
		);
		return out;
	}

	/** What this eye makes of a color. */
	int seen(int color) {
		double[] o = light(color);
		return Color.rgb(coded(o[0]), coded(o[1]), coded(o[2]));
	}

	/** The light this eye gets from a color, as WCAG counts it. */
	double luminance(int color) {
		double[] o = light(color);
		return .2126 * o[0] + .7152 * o[1] + .0722 * o[2];
	}

	/** How this eye tells two colors apart: 3 is enough for a sign or an outline. */
	double contrast(int one, int other) {
		double a = luminance(one),
			b = luminance(other);
		return (Math.max(a, b) + .05) / (Math.min(a, b) + .05);
	}
}

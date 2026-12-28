package keyboard;

import android.content.Context;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.drawable.Drawable;
import java.util.HashMap;
import java.util.Map;

/** The color of an application: the one its icon shows most, grays left out. Only looked for when the user wants it. */
final class AppColor {

	/** Whether the accent of the keyboard is that of the application it writes in; off. */
	static final String ON = "appColor";
	/** An icon is looked at this small: its colors are the same. */
	private static final int SIDE = 24;
	private static final int HUES = 12,
		OPAQUE = 128;
	/** A color duller or darker than this is a gray, and an icon with less color than this share has none. */
	private static final float DULL = .25f,
		DARK = .2f,
		LEAST = .05f;
	private static final Map<String, Integer> KNOWN = new HashMap<String, Integer>();

	private AppColor() {}

	/** The color of an application, or 0 when it has none or Android hides it. */
	static int of(Context c, String app) {
		if (app.isEmpty()) return 0;
		Integer known = KNOWN.get(app);
		if (known == null) KNOWN.put(app, (known = read(c, app)));
		return known;
	}

	private static int read(Context c, String app) {
		Drawable icon;
		try {
			icon = c.getPackageManager().getApplicationIcon(app);
		} catch (PackageManager.NameNotFoundException e) {
			return 0;
		}
		Bitmap small = Bitmap.createBitmap(SIDE, SIDE, Bitmap.Config.ARGB_8888);
		icon.setBounds(0, 0, SIDE, SIDE);
		icon.draw(new Canvas(small));
		int[] seen = new int[SIDE * SIDE];
		small.getPixels(seen, 0, SIDE, 0, 0, SIDE, SIDE);
		small.recycle();
		return main(seen);
	}

	/** The mean of the most present hue, or 0 for a picture without one. */
	static int main(int[] pixels) {
		float[][] sums = new float[HUES][4];
		float[] hsv = new float[3];
		for (int p : pixels) {
			Color.colorToHSV(p, hsv);
			if (Color.alpha(p) < OPAQUE || hsv[1] < DULL || hsv[2] < DARK) continue;
			float[] s = sums[(int) ((hsv[0] * HUES) / 360) % HUES];
			s[0]++;
			s[1] += Color.red(p);
			s[2] += Color.green(p);
			s[3] += Color.blue(p);
		}
		float[] most = sums[0];
		for (float[] s : sums) if (s[0] > most[0]) most = s;
		return most[0] < LEAST * pixels.length
			? 0
			: Color.rgb(Math.round(most[1] / most[0]), Math.round(most[2] / most[0]), Math.round(most[3] / most[0]));
	}
}

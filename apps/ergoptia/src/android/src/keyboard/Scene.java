package keyboard;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RadialGradient;
import android.graphics.Shader;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

/**
 * The picture of a theme, which is a text and no image: each line draws one thing (docs/themes.md of the touch-keyboard
 * package says the format). It is drawn once at the size of the keyboard, then kept.
 */
final class Scene {

	/** The width every picture is written in, and the height of the tall one, then of the wide one. */
	private static final float WIDTH = Shared.Tuning.SCENE_WIDTH;
	private static final float[] HEIGHTS = { 700, 360 };
	/** A keyboard this many times wider than high takes the wide picture. */
	private static final float WIDE_FROM = (float) Shared.Tuning.SCENE_WIDE_FROM;
	/** The places of a gradient come after its geometry, three words each: where, which color, how opaque. */
	private static final int STOP = Shared.Tuning.SCENE_STOP,
		LINEAR = Shared.Tuning.SCENE_LINEAR,
		RADIAL = Shared.Tuning.SCENE_RADIAL,
		PLACED = Shared.Tuning.SCENE_PLACED;

	private final String[] lines;
	/** Where the lines of each symbol begin and end. */
	private final Map<String, int[]> symbols = new HashMap<String, int[]>();
	private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
	private final Canvas c;
	private final float high;

	private Scene(String text, Canvas c, float high) {
		lines = text.split("\n");
		this.c = c;
		this.high = high;
		p.setStrokeCap(Paint.Cap.ROUND);
		p.setStrokeJoin(Paint.Join.ROUND);
	}

	/** The two pictures of a scene, or null while the pictures are not on the phone. */
	static String read(Context c, String name) throws IOException {
		byte[] b = Drawings.read(c, "scenes/" + name + ".txt");
		return b == null ? null : new String(b, StandardCharsets.UTF_8);
	}

	/** The picture that suits this size, which it covers whole. */
	static Bitmap drawn(String scene, int w, int h) {
		int which = w > h * WIDE_FROM ? 1 : 0;
		Bitmap b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
		Canvas c = new Canvas(b);
		float s = Math.max(w / WIDTH, h / HEIGHTS[which]);
		c.translate((w - WIDTH * s) / 2, (h - HEIGHTS[which] * s) / 2);
		c.scale(s, s);
		Scene drawing = new Scene(scene.trim().split("\n\n")[which], c, HEIGHTS[which]);
		drawing.run(0, drawing.lines.length);
		return b;
	}

	private void run(int from, int to) {
		for (int i = from; i < to; i++) {
			String line = lines[i],
				rest = line.length() > 2 ? line.substring(2) : "";
			switch (line.charAt(0)) {
				case 'D':
					int end = end(i);
					symbols.put(rest, new int[] { i + 1, end });
					i = end;
					break;
				case 'U':
					place(rest.split(" "));
					break;
				case 'B':
					p.setStyle(Paint.Style.FILL);
					c.drawRect(0, 0, WIDTH, high, p);
					break;
				case 'F':
					p.setStyle(Paint.Style.FILL);
					c.drawPath(path(rest), p);
					break;
				case 'S':
					int cut = rest.indexOf(' ');
					p.setStyle(Paint.Style.STROKE);
					p.setStrokeWidth(Float.parseFloat(rest.substring(0, cut)));
					c.drawPath(path(rest.substring(cut + 1)), p);
					break;
				case 'O':
					p.setStyle(Paint.Style.FILL);
					float[] dots = numbers(rest.split(" "));
					for (int d = 0; d < dots.length; d += 3) c.drawCircle(dots[d], dots[d + 1], dots[d + 2], p);
					break;
				default:
					paint(line.charAt(0), rest.split(" "));
			}
		}
	}

	/** The line that ends the symbol begun at this one; a symbol may hold others. */
	private int end(int from) {
		int open = 0;
		for (int i = from; i < lines.length; i++) {
			if (lines[i].startsWith("D ")) open++;
			else if (lines[i].equals("E") && --open == 0) return i;
		}
		throw new IllegalArgumentException("a symbol without end: " + lines[from]);
	}

	/** Draws a symbol at each of its places, with the paint of now, which it leaves as it was. */
	private void place(String[] words) {
		int[] part = symbols.get(words[0]);
		if (part == null) throw new IllegalArgumentException("no symbol " + words[0]);
		int color = p.getColor();
		Shader shader = p.getShader();
		for (int i = 1; i < words.length; i += PLACED) {
			float size = Float.parseFloat(words[i + 2]) / 100;
			c.save();
			c.translate(Float.parseFloat(words[i]), Float.parseFloat(words[i + 1]));
			c.rotate(Float.parseFloat(words[i + 3]));
			c.scale(size, size);
			run(part[0], part[1]);
			c.restore();
			p.setColor(color);
			p.setShader(shader);
		}
	}

	private void paint(char kind, String[] w) {
		if (kind == 'C') {
			p.setShader(null);
			p.setColor(color(w[0], w[1]));
			return;
		}
		int first = kind == 'L' ? LINEAR : RADIAL,
			count = (w.length - first) / STOP;
		float[] at = new float[count];
		int[] colors = new int[count];
		for (int i = 0; i < count; i++) {
			at[i] = Float.parseFloat(w[first + i * STOP]) / 100;
			colors[i] = color(w[first + i * STOP + 1], w[first + i * STOP + 2]);
		}
		float x = Float.parseFloat(w[0]),
			y = Float.parseFloat(w[1]),
			z = Float.parseFloat(w[2]);
		p.setColor(Palette.BLACK);
		p.setShader(
			kind == 'L'
				? new LinearGradient(x, y, z, Float.parseFloat(w[3]), colors, at, Shader.TileMode.CLAMP)
				: new RadialGradient(x, y, z, colors, at, Shader.TileMode.CLAMP)
		);
	}

	private static int color(String hex, String percent) {
		return Palette.clear(Integer.parseInt(hex, 16), Math.round(Integer.parseInt(percent) * 2.55f));
	}

	private static float[] numbers(String[] words) {
		float[] n = new float[words.length];
		for (int i = 0; i < n.length; i++) n[i] = Float.parseFloat(words[i]);
		return n;
	}

	/** A path of the letters M, L, Q, C and Z with absolute numbers. */
	static Path path(String s) {
		Path path = new Path();
		int i = 0;
		while (i < s.length()) {
			int end = i + 1;
			while (end < s.length() && !Character.isLetter(s.charAt(end))) end++;
			char kind = s.charAt(i);
			if (kind == 'Z') path.close();
			else {
				float[] n = numbers(
					s
						.substring(i + 1, end)
						.trim()
						.split(" ")
				);
				if (kind == 'M') path.moveTo(n[0], n[1]);
				else if (kind == 'L') path.lineTo(n[0], n[1]);
				else if (kind == 'Q') path.quadTo(n[0], n[1], n[2], n[3]);
				else if (kind == 'C') path.cubicTo(n[0], n[1], n[2], n[3], n[4], n[5]);
				else throw new IllegalArgumentException("no letter of a path: " + kind);
			}
			i = end;
		}
		return path;
	}
}

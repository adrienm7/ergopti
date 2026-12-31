package keyboard;

import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;
import android.graphics.Shader;
import android.graphics.Typeface;
import android.os.Build;
import android.text.TextUtils;
import android.view.Gravity;

/**
 * The strokes every widget is drawn with, in dp over a canvas: texts that shrink then end with « … », bars, lines, rings
 * and tiles. In a language read from the right everything is mirrored, except the keys of a keyboard.
 */
final class Face {

	/** Where a text starts from. */
	static final int START = Gravity.START,
		CENTER = Gravity.CENTER_HORIZONTAL,
		END = Gravity.END;
	static final int REGULAR = Shared.Widgets.LOOK_REGULAR,
		MEDIUM = Shared.Widgets.LOOK_MEDIUM,
		BOLD = Shared.Widgets.LOOK_BOLD;
	/** The least size of a text, and that of the small words. */
	static final float LEAST = Shared.Widgets.LOOK_TEXT_LEAST,
		SMALL = Shared.Widgets.LOOK_TEXT_SMALL,
		LABEL = Shared.Widgets.LOOK_TEXT_LABEL;
	private static final float ROUND = Shared.Widgets.LOOK_CORNER,
		GAP = Shared.Widgets.LOOK_GAP;
	private static final int FADE = Math.round(Shared.Widgets.LOOK_FADE * 0xFF);

	final Canvas c;
	final float w, h, pad;
	final Tones t;
	private final Paint pen = new Paint(Paint.ANTI_ALIAS_FLAG),
		ink = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.SUBPIXEL_TEXT_FLAG);
	private final RectF box = new RectF();
	boolean mirrored;

	Face(Canvas c, float w, float h, Tones t, boolean mirrored) {
		this.c = c;
		this.w = w;
		this.h = h;
		this.t = t;
		this.mirrored = mirrored;
		pad = h < 100 ? (w < 100 ? 8 : 12) : 14;
		pen.setStrokeCap(Paint.Cap.ROUND);
		pen.setStrokeJoin(Paint.Join.ROUND);
	}

	/** Where each text stands: two of them never touch, and none leaves the widget. */
	final java.util.List<android.graphics.Rect> texts = new java.util.ArrayList<android.graphics.Rect>();

	private float x(float x) {
		return mirrored ? w - x : x;
	}

	private Paint fill(int color) {
		pen.setShader(null);
		pen.setStyle(Paint.Style.FILL);
		pen.setColor(color);
		return pen;
	}

	private Paint stroke(int color, float width) {
		fill(color).setStyle(Paint.Style.STROKE);
		pen.setStrokeWidth(width);
		return pen;
	}

	/** The background: one shade above, the other below, as see-through as the user asks. */
	void ground() {
		int alpha = Math.round((t.opacity * 255) / 100f);
		fill(Palette.BLACK).setShader(
			new LinearGradient(0, 0, 0, h, Palette.clear(t.top, alpha), Palette.clear(t.back, alpha), Shader.TileMode.CLAMP)
		);
		float r = Math.min(ROUND, h / 3);
		c.drawRoundRect(0, 0, w, h, r, r, pen);
	}

	/** A picture over the whole widget, its middle where the shapes differ. */
	void picture(android.graphics.Bitmap b) {
		float times = Math.max(w / b.getWidth(), h / b.getHeight());
		android.graphics.Matrix m = new android.graphics.Matrix();
		m.setScale(times, times);
		m.postTranslate((w - b.getWidth() * times) / 2, (h - b.getHeight() * times) / 2);
		android.graphics.BitmapShader s = new android.graphics.BitmapShader(
			b,
			Shader.TileMode.CLAMP,
			Shader.TileMode.CLAMP
		);
		s.setLocalMatrix(m);
		Paint p = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
		p.setShader(s);
		c.drawRoundRect(0, 0, w, h, ROUND, ROUND, p);
	}

	// ----- Texts -----

	private void font(float size, int weight) {
		ink.setTextSize(size);
		ink.setTypeface(
			Build.VERSION.SDK_INT >= 28
				? Typeface.create(Typeface.DEFAULT, weight, false)
				: weight == REGULAR
					? Typeface.DEFAULT
					: Typeface.create("sans-serif-medium", Typeface.NORMAL)
		);
	}

	float width(String s, float size, int weight) {
		font(size, weight);
		return ink.measureText(s);
	}

	/** Writes a line no wider than `max`, smaller at first, then cut; returns its width. */
	float text(String s, float x, float y, float size, int color, int weight, int from, float max) {
		font(size, weight);
		float wide = ink.measureText(s);
		if (wide > max) {
			ink.setTextSize(Math.max(Math.min(size, LEAST), (size * max) / wide));
			if (ink.measureText(s) > max) s = TextUtils.ellipsize(
				s,
				new android.text.TextPaint(ink),
				Math.max(0, max),
				TextUtils.TruncateAt.END
			).toString();
		}
		ink.setColor(color);
		boolean left = from == START ? !mirrored : mirrored;
		ink.setTextAlign(from == CENTER ? Paint.Align.CENTER : left ? Paint.Align.LEFT : Paint.Align.RIGHT);
		c.drawText(s, x(x), y, ink);
		float took = ink.measureText(s),
			start = from == CENTER ? x(x) - took / 2 : left ? x(x) : x(x) - took;
		android.graphics.Rect r = new android.graphics.Rect();
		ink.getTextBounds(s, 0, s.length(), r);
		r.offset(Math.round(start), Math.round(y));
		texts.add(r);
		return took;
	}

	float text(String s, float x, float y, float size, int color, int weight) {
		return text(s, x, y, size, color, weight, START, w - pad - x);
	}

	/** Writes a text over some lines, smaller when they are too few, and returns the height it took. */
	float wrap(String s, float x, float y, float size, int color, int weight, float max, int lines) {
		java.util.List<String> all;
		while (true) {
			all = lines(s, size, weight, max);
			if (all.size() <= lines || size <= SMALL) break;
			size -= .5f;
		}
		float lead = size * 1.3f;
		for (int i = 0; i < Math.min(lines, all.size()); i++) {
			boolean cut = i == lines - 1 && all.size() > lines;
			text(all.get(i) + (cut ? "…" : ""), x, y + i * lead, size, color, weight, START, max);
		}
		return Math.min(lines, all.size()) * lead;
	}

	/** How many lines a text takes. */
	int count(String s, float size, int weight, float max) {
		return lines(s, size, weight, max).size();
	}

	/** A text over at most so many lines, the last one holding all that is left. */
	String[] split(String s, float size, int weight, float max, int lines) {
		java.util.List<String> all = lines(s, size, weight, max);
		String[] l = all.subList(0, lines).toArray(new String[0]);
		for (int i = lines; i < all.size(); i++) l[lines - 1] += " " + all.get(i);
		return l;
	}

	private java.util.List<String> lines(String text, float size, int weight, float max) {
		font(size, weight);
		java.util.List<String> all = new java.util.ArrayList<String>();
		java.text.BreakIterator breaks = java.text.BreakIterator.getLineInstance();
		for (String s : text.split("\n")) {
			breaks.setText(s);
			int from = 0,
				last = 0;
			for (int at = breaks.next(); at != java.text.BreakIterator.DONE; at = breaks.next()) {
				if (ink.measureText(s.substring(from, at).trim()) > max && last > from) {
					all.add(s.substring(from, last).trim());
					from = last;
				}
				last = at;
			}
			all.add(s.substring(from).trim());
		}
		return all;
	}

	/** A text cut where its room ends, for a list whose lines keep one size. */
	String cut(String s, float size, int weight, float max) {
		font(size, weight);
		return TextUtils.ellipsize(s, new android.text.TextPaint(ink), max, TextUtils.TruncateAt.END).toString();
	}

	/** A figure with its unit beside it; the unit goes where there is no room for both. */
	float figure(String v, String unit, float x, float y, float size, float max) {
		float small = Math.max(SMALL, size * .32f),
			wide = width(v, size, BOLD),
			beside = width(unit, small, MEDIUM) + 5;
		if (wide + beside > max) {
			size = Math.max(size * .7f, (size * (max - beside)) / wide);
			wide = width(v, size, BOLD);
		}
		wide = text(v, x, y, size, t.ink, BOLD, START, max);
		if (max - wide > 3 * LEAST) text(unit, x + wide + 5, y, small, t.dim, MEDIUM, START, max - wide - 5);
		return wide;
	}

	/** The first line: an icon, a name and what it is about; returns where the rest begins. */
	float head(String icon, String name, String about) {
		icon(icon, pad, pad - 1, 14, t.accent);
		float right = 0;
		if (!about.isEmpty()) right = text(about, w - pad, pad + 10.5f, LABEL, t.dim, REGULAR, END, w * .45f) + 8;
		text(name, pad + 20, pad + 10.5f, LABEL, t.dim, MEDIUM, START, w - 2 * pad - 20 - right);
		return pad + 22;
	}

	/** A change in percent, with an arrow that says its direction without a color; returns its width. */
	float pill(String s, float x, float y, int way) {
		float wide = width(s, SMALL, BOLD) + (way == 0 ? 16 : 26);
		tile(x, y, wide, 19, 9.5f, t.tile);
		if (way != 0) {
			Path p = new Path();
			float at = x(x + 11),
				middle = y + 9.5f,
				tip = way > 0 ? -3 : 3;
			p.moveTo(at - 4, middle - tip);
			p.lineTo(at, middle + tip);
			p.lineTo(at + 4, middle - tip);
			p.close();
			c.drawPath(p, fill(way > 0 ? t.accentText : t.warm));
		}
		text(s, x + (way == 0 ? 8 : 18), y + 13.5f, SMALL, t.ink, BOLD, START, wide);
		return wide;
	}

	// ----- Shapes -----

	void tile(float x, float y, float wide, float high, float round, int color) {
		round = Math.max(0, Math.min(round, Math.min(wide, high) / 2));
		float left = mirrored ? w - x - wide : x;
		box.set(left, y, left + wide, y + high);
		c.drawRoundRect(box, round, round, fill(color));
	}

	void icon(String icon, float x, float y, float size, int color) {
		Icons.draw(c, icon, x(x + size / 2), y + size / 2, size, color, false);
	}

	/** A round tile with an icon. */
	void badge(String icon, float x, float y, float size, int back, int color) {
		tile(x, y, size, size, size * .35f, back);
		icon(icon, x + size * .22f, y + size * .22f, size * .56f, color);
	}

	void ring(float x, float y, float r, float wide, float share) {
		box.set(x(x) - r, y - r, x(x) + r, y + r);
		c.drawOval(box, stroke(t.track, wide));
		if (share > 0) c.drawArc(box, -90, (mirrored ? -360 : 360) * Math.min(1, share), false, stroke(t.accent, wide));
	}

	/** A bar filled up to a share. */
	void gauge(float x, float y, float wide, float high, float share) {
		tile(x, y, wide, high, high / 2, t.track);
		if (share > 0) tile(x, y, Math.max(high, wide * Math.min(1, share)), high, high / 2, t.accent);
	}

	/** Bars, null for a hole; `now` stands out by its color and its label. */
	void bars(Integer[] v, float x, float y, float wide, float high, int now, String[] labels, float least) {
		float step = wide / v.length,
			bar = Math.min(step * .7f, 26),
			room = high - (labels == null ? 0 : 14);
		int most = 1;
		for (Integer n : v) if (n != null) most = Math.max(most, n);
		for (int i = 0; i < v.length; i++) {
			boolean none = v[i] == null || v[i] <= 0;
			float left = x + step * i + (step - bar) / 2,
				tall = none ? 2 : Math.max(3, room * (least + ((1 - least) * v[i]) / most));
			tile(left, y + room - tall, bar, tall, 4, none ? t.track : i == now ? t.warm : t.accent);
			if (labels != null) text(
				labels[i],
				left + bar / 2,
				y + high - 1,
				10.5f,
				i == now ? t.ink : t.dim,
				i == now ? BOLD : REGULAR,
				CENTER,
				step
			);
		}
	}

	/** A line through the values that are known, its surface shaded and its last point marked. */
	void line(Integer[] v, float x, float y, float wide, float high) {
		int low = Integer.MAX_VALUE,
			top = 0,
			last = -1;
		for (Integer n : v)
			if (n != null) {
				low = Math.min(low, n);
				top = Math.max(top, n);
			}
		float base = low - Math.max(1, top - low) * .25f,
			step = v.length == 1 ? 0 : (wide - 8) / (v.length - 1);
		Path p = new Path();
		float px = 0,
			py = 0,
			first = 0;
		for (int i = 0; i < v.length; i++) {
			if (v[i] == null) continue;
			float qx = x(x + 4 + step * i),
				qy = y + 5 + (high - 10) * (1 - (v[i] - base) / (top - base));
			if (last < 0) p.moveTo((first = qx), qy);
			else p.cubicTo((px + qx) / 2, py, (px + qx) / 2, qy, qx, qy);
			px = qx;
			py = qy;
			last = i;
		}
		Path under = new Path(p);
		under.lineTo(px, y + high);
		under.lineTo(first, y + high);
		under.close();
		fill(Palette.BLACK).setShader(
			new LinearGradient(
				0,
				y,
				0,
				y + high,
				Palette.clear(t.accent, FADE),
				Palette.clear(t.accent, 0),
				Shader.TileMode.CLAMP
			)
		);
		c.drawPath(under, pen);
		c.drawPath(p, stroke(t.accent, 2.4f));
		c.drawCircle(px, py, 5.5f, fill(t.top));
		c.drawCircle(px, py, 3.8f, fill(t.warm));
	}

	/** A whole and its parts, side by side with a gap between them. */
	void split(int[] parts, float x, float y, float wide, float high) {
		int all = 0,
			shown = 0;
		for (int n : parts) {
			all += n;
			if (n > 0) shown++;
		}
		if (all == 0) {
			tile(x, y, wide, high, 5, t.track);
			return;
		}
		float room = wide - 3 * (shown - 1);
		for (int i = 0; i < parts.length; i++) {
			if (parts[i] <= 0) continue;
			float part = (room * parts[i]) / all;
			tile(x, y, part, high, 5, t.series[Math.min(i, t.series.length - 1)]);
			x += part + 3;
		}
	}

	/** One line of a list with its share below. */
	void rank(String name, String value, int share, int most, float x, float y, float wide, float high) {
		float right = text(value, x + wide, y + high * .5f, LABEL, t.ink, BOLD, END, wide * .5f);
		text(name, x, y + high * .5f, LABEL, t.ink, MEDIUM, START, wide - right - 6);
		gauge(x, y + high * .68f, wide, 4, share / (float) Math.max(1, most));
	}

	/** A week in seven circles, each with its letter: a check for a day that counts, an outline for today. */
	void week(Object[] done, float x, float y, float wide, String[] labels, int now) {
		float step = wide / done.length,
			r = Math.min(step * .36f, 11);
		for (int i = 0; i < done.length; i++) {
			float at = x + step * (i + .5f),
				mid = x(at);
			boolean yes = Boolean.TRUE.equals(done[i]);
			c.drawCircle(mid, y + r, r, fill(yes ? t.accent : t.track));
			if (yes) {
				Path p = new Path();
				p.moveTo(mid - r * .42f, y + r * 1.03f);
				p.lineTo(mid - r * .1f, y + r * 1.34f);
				p.lineTo(mid + r * .45f, y + r * .7f);
				c.drawPath(p, stroke(Tones.on(t.accent), Math.max(1.6f, r * .2f)));
			}
			if (i == now) c.drawCircle(mid, y + r, r + 2.4f, stroke(t.warm, 1.4f));
			text(labels[i], at, y + 2 * r + 14, 10.5f, i == now ? t.ink : t.dim, i == now ? BOLD : REGULAR, CENTER, step);
		}
	}

	/** One square for each day, week after week, from the level each has; « . » leaves its place empty. */
	void squares(String levels, float x, float y, float wide, float high) {
		int weeks = levels.length() / 7;
		float step = Math.min((wide + 2) / weeks, (high + 2) / 7),
			gap = Math.max(1, step * .16f),
			left = x + (wide - (step * weeks - gap)) / 2;
		for (int i = 0; i < levels.length(); i++) if (levels.charAt(i) != '.') tile(
			left + (i / 7) * step,
			y + (i % 7) * step,
			step - gap,
			step - gap,
			step * .24f,
			t.levels[levels.charAt(i) - '0']
		);
	}

	/** Draws one cell of a grid. */
	abstract static class Cell {

		abstract void draw(int i, float x, float y, float wide, float high);
	}

	/** Tiles in rows, over the whole of this place. */
	void cells(int n, int columns, float x, float y, float wide, float high, Cell cell) {
		int rows = (n + columns - 1) / columns;
		float cw = (wide - GAP * (columns - 1)) / columns,
			ch = (high - GAP * (rows - 1)) / rows;
		for (int i = 0; i < n; i++) {
			float left = x + (i % columns) * (cw + GAP),
				above = y + (i / columns) * (ch + GAP);
			tile(left, above, cw, ch, 12, t.tile);
			cell.draw(i, left, above, cw, ch);
		}
	}

	/** What is written on a mark mixed into the tile, and how much of it the letter still reads on. */
	void key(String s, float x, float y, float wide, float high, int fill) {
		tile(x, y, wide, high, wide * .24f, fill);
		if (s.trim().isEmpty()) return;
		float size = Math.min(16, high * .5f);
		text(s, x + wide / 2, y + high / 2 + size * .36f, size, Tones.on(fill), BOLD, CENTER, wide - 2);
	}

	/** The accent over a tile for a share of 1, never where neither ink reads at AAA. */
	int heat(float share) {
		for (float left = share; left > 0; left -= .02f) {
			int f = Palette.mix(t.tile, t.accent, Shared.Widgets.TONES_HEAT + (1 - Shared.Widgets.TONES_HEAT) * left);
			if (Palette.contrast(Tones.on(f), f) >= Palette.TEXT) return f;
		}
		return t.tile;
	}
}

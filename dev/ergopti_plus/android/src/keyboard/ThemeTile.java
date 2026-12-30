package keyboard;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.Shader;
import android.graphics.drawable.Drawable;
import android.view.Gravity;
import android.widget.TextView;

/** A theme to choose: a small keyboard that wears it, over its name. One view for each, since a page shows dozens. */
final class ThemeTile extends TextView {

	/** The height of the drawing and the space around it, in dp. */
	private static final int HIGH = 58,
		AROUND = 8,
		ROUND = 14;

	/** @param now Whether it is the theme in use, which a border and a sign tell. */
	ThemeTile(Context c, String name, Palette colors, boolean now, int line) {
		super(c);
		float dp = c.getResources().getDisplayMetrics().density;
		setText(now ? "✓ " + name : name);
		setTextSize(13);
		setTextColor(colors.onGround(colors.ink, Palette.TEXT));
		setGravity(Gravity.CENTER_HORIZONTAL | Gravity.TOP);
		setPadding((int) (4 * dp), (int) ((HIGH + 2) * dp), (int) (4 * dp), (int) (AROUND * dp));
		setBackground(new Small(colors, dp, now ? line : Palette.clear(line, 90), now ? 3 : 1));
		setContentDescription("Thème " + name);
		setSelected(now);
	}

	/** Three rows of keys, the star and Enter in their colors. */
	private static final class Small extends Drawable {

		/** The keys of each row. */
		private static final int[] ROWS = { 7, 6, 4 };
		private static final float SPACE = 2.5f,
			CORNER = 2.5f,
			LETTER = 5;
		private final Palette colors;
		private final float dp, wide;
		private final int line;
		private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);

		Small(Palette colors, float dp, int line, float wide) {
			this.colors = colors;
			this.dp = dp;
			this.line = line;
			this.wide = wide;
		}

		@Override
		public void draw(Canvas c) {
			android.graphics.Rect b = getBounds();
			float in = (wide * dp) / 2;
			p.setStyle(Paint.Style.FILL);
			p.setColor(colors.back);
			if (colors.top != colors.back) p.setShader(
				new LinearGradient(0, b.top, 0, b.bottom, colors.top, colors.back, Shader.TileMode.CLAMP)
			);
			c.drawRoundRect(b.left + in, b.top + in, b.right - in, b.bottom - in, ROUND * dp, ROUND * dp, p);
			p.setShader(null);
			p.setStyle(Paint.Style.STROKE);
			p.setStrokeWidth(wide * dp);
			p.setColor(line);
			c.drawRoundRect(b.left + in, b.top + in, b.right - in, b.bottom - in, ROUND * dp, ROUND * dp, p);
			float left = b.left + (AROUND + 2) * dp,
				width = b.width() - 2 * (AROUND + 2) * dp,
				high = ((HIGH - AROUND) * dp) / ROWS.length;
			for (int row = 0; row < ROWS.length; row++) {
				float each = width / ROWS[row],
					y = b.top + AROUND * dp + row * high;
				for (int i = 0; i < ROWS[row]; i++) key(c, left + i * each, y, each, high, row, i);
			}
		}

		private void key(Canvas c, float x, float y, float w, float h, int row, int i) {
			boolean last = row == ROWS.length - 1,
				enter = last && i == ROWS[row] - 1,
				star = last && i == 0;
			int fill = enter ? colors.vivid : star ? colors.special : colors.key,
				ink = star
					? Palette.readable(colors.accent, fill, Palette.SIGN)
					: Palette.readable(colors.ink, fill, Palette.SIGN);
			float in = (SPACE * dp) / 2,
				size = (LETTER * dp) / 2,
				middle = x + w / 2,
				line = y + h / 2;
			p.setStyle(Paint.Style.FILL);
			p.setColor(fill);
			c.drawRoundRect(x + in, y + in, x + w - in, y + h - in, CORNER * dp, CORNER * dp, p);
			if (colors.edge > 0) {
				p.setStyle(Paint.Style.STROKE);
				p.setStrokeWidth(dp / 2);
				p.setColor(colors.edge(fill));
				c.drawRoundRect(x + in, y + in, x + w - in, y + h - in, CORNER * dp, CORNER * dp, p);
				p.setStyle(Paint.Style.FILL);
			}
			p.setColor(ink);
			// Letters too small to read would only be noise: a dot stands for each.
			if (star) c.drawCircle(middle, line, size, p);
			else if (last && !enter) c.drawRect(middle - 2 * size, line, middle + 2 * size, line + dp, p);
			else c.drawCircle(middle, line, size / 2, p);
		}

		@Override
		public void setAlpha(int alpha) {}

		@Override
		public void setColorFilter(ColorFilter f) {}

		@Override
		public int getOpacity() {
			return PixelFormat.TRANSLUCENT;
		}
	}
}

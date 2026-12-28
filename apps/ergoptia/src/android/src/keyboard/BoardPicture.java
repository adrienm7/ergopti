package keyboard;

import android.graphics.Canvas;
import android.graphics.ColorFilter;
import android.graphics.Paint;
import android.graphics.PixelFormat;
import android.graphics.RectF;
import android.graphics.drawable.Drawable;
import java.util.List;

/** A board of big keys as a small drawing, beside its name in the list of layouts. */
final class BoardPicture extends Drawable {

	/** Its size and the space between two keys, in dp. */
	private static final int WIDE = 52,
		HIGH = 38;
	private static final float GAP = .75f,
		ROUND = 2;

	private final Big big;
	private final List<Board.Key> keys;
	private final float dp, across, down;
	private final int letters, others;
	private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
	private final RectF r = new RectF();

	/** @param letters The color of the keys that write, and `others` that of the rest. */
	BoardPicture(Big big, float dp, int letters, int others) {
		this.big = big;
		this.dp = dp;
		this.letters = letters;
		this.others = others;
		Board b = big.board(0, false);
		keys = b.keys;
		across = b.width;
		down = b.height();
		setBounds(0, 0, getIntrinsicWidth(), getIntrinsicHeight());
	}

	@Override
	public int getIntrinsicWidth() {
		return Math.round(WIDE * dp);
	}

	@Override
	public int getIntrinsicHeight() {
		return Math.round(HIGH * dp);
	}

	@Override
	public void draw(Canvas c) {
		float unit = getBounds().width() / across,
			high = getBounds().height() / down,
			in = GAP * dp;
		c.save();
		c.translate(getBounds().left, getBounds().top);
		for (Board.Key k : keys) {
			r.set(k.x * unit + in, k.y * high + in, (k.x + k.w) * unit - in, (k.y + k.h) * high - in);
			p.setColor(k.kind == Board.CHAR ? letters : others);
			android.graphics.Path outline = big.outline(k, r, unit, high);
			if (outline == null) c.drawRoundRect(r, ROUND * dp, ROUND * dp, p);
			else c.drawPath(outline, p);
		}
		c.restore();
	}

	@Override
	public void setAlpha(int alpha) {
		p.setAlpha(alpha);
	}

	@Override
	public void setColorFilter(ColorFilter f) {
		p.setColorFilter(f);
	}

	@Override
	public int getOpacity() {
		return PixelFormat.TRANSLUCENT;
	}
}

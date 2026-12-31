package keyboard;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.LinearGradient;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Picture;
import android.graphics.RectF;
import android.graphics.Shader;
import android.view.Gravity;
import android.widget.TextView;

/** A theme to choose: the user's own keyboard, small, that wears it, over its name. ThemeCards draws the keyboard. */
final class ThemeTile extends TextView {

	/** The space around the keyboard, how round it is, and the line around it, or around the one in use, in dp. */
	private static final int AROUND = 4,
		ROUND = 12,
		LINE = 1,
		RING = 3;

	final String theme;
	final Palette colors;
	/** What stands behind the keys, small; null without a picture, or until it is there. */
	Bitmap scene;
	/** How dark and how bright it is, for a keyboard at its full size. */
	Behind behind;
	/** Whether the picture was asked for, and whether what the theme needs is there. */
	boolean asked, ready;
	/** The keys, once they were drawn. */
	Picture keys;

	private final ThemeCards cards;
	private final float dp, line;
	private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
	private final RectF box = new RectF();
	private final Path round = new Path();

	/** @param now Whether it is the theme in use, which a border and a sign tell. */
	ThemeTile(Context c, ThemeCards cards, String theme, String name, Palette colors, boolean now) {
		super(c);
		this.cards = cards;
		this.theme = theme;
		this.colors = colors;
		ready = colors.scene.isEmpty();
		dp = c.getResources().getDisplayMetrics().density;
		line = (now ? RING : LINE) * dp;
		setText(now ? "✓ " + name : name);
		setTextSize(14);
		setGravity(Gravity.CENTER_VERTICAL | Gravity.START);
		setContentDescription("Thème " + name);
		setSelected(now);
	}

	@Override
	protected void onMeasure(int w, int h) {
		float around = AROUND * dp,
			wide = MeasureSpec.getSize(w) - 2 * around;
		box.set(around, around, around + wide, around + (wide * cards.high) / cards.wide);
		round.reset();
		round.addRoundRect(box, ROUND * dp, ROUND * dp, Path.Direction.CW);
		// Its heart stands at the end of the name.
		setPadding((int) (2 * around), (int) box.bottom, (int) (Ui.TARGET * dp), 0);
		setMinHeight((int) (box.bottom + Ui.TARGET * dp));
		super.onMeasure(w, h);
	}

	@Override
	protected void onDraw(Canvas c) {
		c.save();
		c.clipPath(round);
		p.setStyle(Paint.Style.FILL);
		p.setColor(Palette.BLACK);
		p.setShader(new LinearGradient(0, box.top, 0, box.bottom, colors.top, colors.back, Shader.TileMode.CLAMP));
		c.drawRect(box, p);
		p.setShader(null);
		if (scene != null) c.drawBitmap(scene, null, box, p);
		if (keys != null) c.drawPicture(keys, box);
		c.restore();
		p.setStyle(Paint.Style.STROKE);
		p.setStrokeWidth(line);
		p.setColor(isSelected() ? cards.ring : cards.line);
		c.drawPath(round, p);
		super.onDraw(c);
	}

	/** Draws its picture and its keys again, once the pictures came. */
	void again() {
		if (colors.scene.isEmpty()) return;
		asked = ready = false;
		keys = null;
		invalidate();
	}
}

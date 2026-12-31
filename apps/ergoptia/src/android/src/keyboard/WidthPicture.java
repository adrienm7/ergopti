package keyboard;

import android.content.SharedPreferences;
import android.content.SharedPreferences.OnSharedPreferenceChangeListener;
import android.graphics.Canvas;
import android.graphics.DashPathEffect;
import android.graphics.Paint;
import android.view.View;
import android.widget.TextView;

/** The width of this screen beside the one from which a screen is wide: the mark moves with the slider under it. */
final class WidthPicture extends View implements OnSharedPreferenceChangeListener {

	private static final float HIGH = 56,
		LINE = 2,
		ROUND = 6,
		DASH = 4;
	/** How much of the width the widest limit takes, so that its mark stays inside. */
	private static final float ROOM = .96f;
	private static final int MOST = 900;

	private final Ui ui;
	private final float width;
	private final TextView words;
	private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);

	/** @param words Where it says in words what it draws. */
	WidthPicture(Ui ui, TextView words) {
		super(ui.a);
		this.ui = ui;
		this.words = words;
		setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
		width = getResources().getDisplayMetrics().widthPixels / ui.dp;
		p.setStyle(Paint.Style.STROKE);
		p.setStrokeWidth(LINE * ui.dp);
		say();
	}

	private int limit() {
		return ui.prefs.getInt(Situation.FROM, Shared.Defaults.WIDE_FROM);
	}

	private void say() {
		String said = width >= limit() ? Shared.Texts.SITUATIONS_THIS_WIDE : Shared.Texts.SITUATIONS_THIS_NARROW;
		words.setText(said.replace("{width}", String.valueOf(Math.round(width))));
	}

	@Override
	protected void onAttachedToWindow() {
		super.onAttachedToWindow();
		ui.prefs.registerOnSharedPreferenceChangeListener(this);
	}

	@Override
	protected void onDetachedFromWindow() {
		ui.prefs.unregisterOnSharedPreferenceChangeListener(this);
		super.onDetachedFromWindow();
	}

	public void onSharedPreferenceChanged(SharedPreferences f, String key) {
		if (!Situation.FROM.equals(key)) return;
		say();
		invalidate();
	}

	@Override
	protected void onMeasure(int w, int h) {
		setMeasuredDimension(MeasureSpec.getSize(w), ui.px(HIGH));
	}

	@Override
	protected void onDraw(Canvas c) {
		float line = LINE * ui.dp,
			unit = (getWidth() * ROOM) / Math.max(MOST, width),
			at = limit() * unit;
		p.setPathEffect(null);
		p.setColor(ui.ink);
		c.drawRoundRect(line, 3 * line, width * unit, getHeight() - 3 * line, ROUND * ui.dp, ROUND * ui.dp, p);
		// A dash, not a color alone, tells the limit from the screen.
		p.setPathEffect(new DashPathEffect(new float[] { DASH * ui.dp, DASH * ui.dp }, 0));
		p.setColor(ui.hot);
		c.drawLine(at, 0, at, getHeight(), p);
	}
}

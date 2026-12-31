package keyboard;

import android.content.DialogInterface;
import android.content.SharedPreferences;
import android.graphics.Color;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.TextView;
import java.util.Locale;

/**
 * The colors of the user, changed under their eyes: a keyboard that follows each move of the three sliders, and how well
 * its letters read. A color too close to what it is written on is moved by Palette, so nothing chosen here is unreadable.
 */
final class ThemeEditor {

	/** The parts of the keyboard, with the setting of each. */
	static final String[] KEYS = { Palette.TOP, "cBack", "cKey", "cText", "cHot" };
	private static final String[] PARTS = {
			Shared.Texts.THEMES_PART_TOP,
			Shared.Texts.THEMES_PART_BACK,
			Shared.Texts.THEMES_PART_KEY,
			Shared.Texts.THEMES_PART_INK,
			Shared.Texts.THEMES_PART_ACCENT,
		},
		SAYS = {
			Shared.Texts.THEMES_PART_TOP_HINT,
			Shared.Texts.THEMES_PART_BACK_HINT,
			Shared.Texts.THEMES_PART_KEY_HINT,
			Shared.Texts.THEMES_PART_INK_HINT,
			Shared.Texts.THEMES_PART_ACCENT_HINT,
		};
	/** Hue in degrees, saturation and brightness in percent. */
	private static final String[] SLIDERS = {
		Shared.Texts.THEMES_HUE,
		Shared.Texts.THEMES_STRENGTH,
		Shared.Texts.THEMES_BRIGHTNESS,
	};
	private static final String[] UNITS = { "°", " %", " %" };
	private static final int TURN = 359,
		PERCENT = 100;
	/** The part last chosen, kept when the page is made again. */
	private static int part = 2;

	private final Ui ui;
	private final SharedPreferences prefs;
	private final Act again;
	private final KeyboardView view;
	private final Fond ground;
	private final TextView reads;
	private final float[] hsv = new float[3];

	/** @param again Makes the page again, for the sliders of another part. */
	ThemeEditor(Ui ui, KeyboardView.Host host, Mode mode, Act again) {
		this.ui = ui;
		this.again = again;
		prefs = ui.prefs;
		view = new KeyboardView(ui.a, host);
		view.preview(mode);
		ground = new Fond(ui.a, view);
		reads = ui.text("", 14, ui.dim, false);
	}

	void draw() {
		FrameLayout frame = new Still(ui);
		frame.addView(ground, new FrameLayout.LayoutParams(-1, -1));
		frame.addView(view, new FrameLayout.LayoutParams(-1, -2));
		view.setLayout(Store.layout(ui.a));
		ui.put(frame);
		reads.setPadding(ui.px(4), ui.px(8), ui.px(4), ui.px(8));
		reads.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
		ui.put(reads);
		ui.put(
			ui.segments(
				PARTS,
				part,
				new DialogInterface.OnClickListener() {
					public void onClick(DialogInterface d, int i) {
						part = i;
						again.run();
					}
				}
			)
		);
		TextView help = ui.text(SAYS[part], 14, ui.dim, false);
		help.setPadding(ui.px(4), ui.px(8), ui.px(4), 0);
		ui.put(help);
		Palette p = Palette.of(ui.a);
		Color.colorToHSV(new int[] { p.top, p.back, p.key, p.ink, p.accent }[part], hsv);
		for (int i = 0; i < SLIDERS.length; i++) slider(i);
		show();
	}

	private void slider(final int i) {
		ui.slider(
			SLIDERS[i],
			UNITS[i],
			Math.round(i == 0 ? hsv[i] : hsv[i] * PERCENT),
			0,
			i == 0 ? TURN : PERCENT,
			1,
			new Ui.Number() {
				public void chosen(int value) {
					hsv[i] = i == 0 ? value : value / (float) PERCENT;
					prefs.edit().putInt(KEYS[part], Color.HSVToColor(hsv)).apply();
					show();
				}
			}
		);
	}

	/** The keyboard in the colors of now. */
	private void show() {
		view.rebuild();
		view.invalidate();
		ground.refresh(view.colors);
		double c = Palette.contrast(view.colors.ink, view.colors.key);
		String read = (c >= 2 * Palette.TEXT ? Shared.Texts.THEMES_CLEAR : Shared.Texts.THEMES_READABLE).replace(
			"{ratio}",
			String.format(Locale.FRENCH, "%.1f", c)
		);
		reads.setText(read);
	}

	/** A picture: a finger on it scrolls the page, and a screen reader has the same keys below. */
	private static final class Still extends FrameLayout {

		Still(Ui ui) {
			super(ui.a);
			setClipToOutline(true);
			setBackground(Ui.shape(ui.card, ui.px(14)));
			setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS);
		}

		@Override
		public boolean dispatchTouchEvent(MotionEvent e) {
			return false;
		}

		/** The background takes the height of the keys, or it would fill the page. */
		@Override
		protected void onMeasure(int w, int h) {
			View keys = getChildAt(1);
			keys.measure(w, MeasureSpec.makeMeasureSpec(0, MeasureSpec.UNSPECIFIED));
			super.onMeasure(w, MeasureSpec.makeMeasureSpec(keys.getMeasuredHeight(), MeasureSpec.EXACTLY));
		}
	}
}

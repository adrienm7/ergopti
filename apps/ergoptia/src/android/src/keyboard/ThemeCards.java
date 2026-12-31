package keyboard;

import android.graphics.Bitmap;
import android.graphics.Picture;
import android.graphics.Rect;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.View;
import android.view.ViewTreeObserver;
import android.widget.LinearLayout;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;

/**
 * The themes of a page, each on the user's own keyboard: its layout, its shape and its keys, as wide as on this screen.
 * One keyboard puts every theme on in turn. A card draws once it comes into view, one at each frame, so that a page of
 * hundreds slides as well as one of ten; the pictures are drawn aside.
 */
final class ThemeCards extends LinearLayout implements ViewTreeObserver.OnPreDrawListener {

	private final KeyboardView model;
	/** The size of the keyboard they show, in pixels. */
	final int wide, high;
	/** The colors of the line around a card, and around the one in use. */
	final int line, ring;
	private final List<ThemeTile> tiles = new ArrayList<ThemeTile>();
	private final Handler main = new Handler(Looper.getMainLooper());
	private final Rect seen = new Rect();

	ThemeCards(Ui ui, KeyboardView.Host host) {
		super(ui.a);
		setOrientation(VERTICAL);
		line = ui.dim;
		ring = ui.hot;
		wide = getResources().getDisplayMetrics().widthPixels;
		model = new KeyboardView(ui.a, host);
		model.preview(Mode.now(ui.prefs, wide / ui.dp >= Store.WIDE));
		model.setLayout(Store.layout(ui.a));
		model.measure(MeasureSpec.makeMeasureSpec(wide, MeasureSpec.EXACTLY), 0);
		high = model.getMeasuredHeight();
		model.layout(0, 0, wide, high);
	}

	ThemeTile card(String theme, String name, boolean now) {
		ThemeTile t = new ThemeTile(getContext(), this, theme, name, Palette.of(getContext(), theme), now);
		tiles.add(t);
		return t;
	}

	void clear() {
		removeAllViews();
		tiles.clear();
	}

	/** The pictures came: the cards that lack theirs draw it. */
	void again() {
		for (ThemeTile t : tiles) t.again();
	}

	@Override
	protected void onAttachedToWindow() {
		super.onAttachedToWindow();
		getViewTreeObserver().addOnPreDrawListener(this);
	}

	@Override
	protected void onDetachedFromWindow() {
		getViewTreeObserver().removeOnPreDrawListener(this);
		super.onDetachedFromWindow();
	}

	@Override
	public boolean onPreDraw() {
		if (next()) postInvalidateOnAnimation();
		return true;
	}

	/** Draws the first card in view that is not drawn yet, and asks for the pictures of those in view; false once all are. */
	boolean next() {
		for (ThemeTile t : tiles) {
			if (t.keys != null || !t.getLocalVisibleRect(seen)) continue;
			if (t.ready) {
				draw(t);
				return true;
			}
			if (!t.asked) ask(t);
		}
		return false;
	}

	private void draw(ThemeTile t) {
		model.wear(t.theme);
		model.behind(t.behind);
		Picture keys = new Picture();
		model.draw(keys.beginRecording(wide, high));
		keys.endRecording();
		t.keys = keys;
		t.invalidate();
	}

	/** Draws the picture of a card at the size of the card. */
	private void ask(final ThemeTile t) {
		t.asked = true;
		final int w = t.getWidth(),
			h = Math.max(1, (w * high) / wide);
		Fond.WORK.execute(
			new Runnable() {
				public void run() {
					Bitmap b = null;
					try {
						String text = Scene.read(getContext(), t.colors.scene);
						if (text != null) b = Scene.drawn(text, w, h);
					} catch (IOException e) {
						Log.e("Clavier", "no scene " + t.colors.scene, e);
					}
					final Bitmap scene = b;
					final Behind behind = b == null ? null : Behind.of(b, wide);
					main.post(
						new Runnable() {
							public void run() {
								t.scene = scene;
								t.behind = behind;
								t.ready = true;
								t.invalidate();
							}
						}
					);
				}
			}
		);
	}
}

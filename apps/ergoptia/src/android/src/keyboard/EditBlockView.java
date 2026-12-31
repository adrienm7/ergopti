package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Typeface;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.HapticFeedbackConstants;
import android.view.MotionEvent;
import android.view.View;
import java.util.ArrayList;
import java.util.List;

/** The block that edits a text, over the keys or beside them (EditBlock): it draws its keys and does what they say. */
final class EditBlockView extends View {

	interface Host extends Deeds.Doer {
		/** Goes back to the letters. */
		void letters();
		/** Says why a key does nothing. */
		void refused(String why);

		/** No action of the block is sent as keys. */
		@Override
		default void chord(String keys) {}

		void buzz(int kind);
	}

	private final Host host;
	private final Palette colors;
	private final float dp, round;
	private final int wait, enter;
	private final boolean far;
	private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
	private final Typeface face, bold;
	private final Deeds deeds;
	private final Handler hand = new Handler(Looper.getMainLooper());
	private final Spoken spoken = new Spoken(
		this,
		new Spoken.Parts() {
			public List<Spoken.Part> parts() {
				return EditBlockView.this.parts();
			}
		}
	);
	private EditBlock block;
	/** Whether the moves select, and whether a text is selected in the field. */
	private boolean selecting, some;
	/** The key under the finger, the cursor it moves, and how many times it did its work without lifting. */
	private EditBlock.Place down;
	private Trackpad slide;
	private int times, finger;

	EditBlockView(Context c, Palette colors, boolean some, Host host) {
		super(c);
		this.host = host;
		this.colors = colors;
		this.some = some;
		deeds = new Deeds(host);
		dp = getResources().getDisplayMetrics().density;
		SharedPreferences s = Store.prefs(c);
		round = s.getInt("round", Shared.Defaults.ROUND) * dp;
		wait = s.getInt("hold", Shared.Defaults.HOLD);
		far = s.getBoolean(KeyboardView.GLIDE_FAR, Shared.Defaults.GLIDE_FAR);
		enter = Dress.of(s.getString("style", Dress.STYLES[0]), colors, Board.ENTER, 1, false).fill;
		face = Typeface.create(s.getString("font", Shared.Defaults.FONT), Typeface.NORMAL);
		bold = Typeface.create(face, Typeface.BOLD);
		setClickable(true);
		setContentDescription(Shared.EditBlock.TEXTS_TITLE);
	}

	@Override
	protected void onSizeChanged(int w, int h, int ow, int oh) {
		stop();
		block = new EditBlock(Store.prefs(getContext()), w / dp, h / dp);
	}

	/** A text is selected in the field, or none is. */
	void selected(boolean some) {
		if (some == this.some) return;
		this.some = some;
		invalidate();
	}

	boolean isSelecting() {
		return selecting;
	}

	// ----- What a key does -----

	private HeldLayer.Deed deed(EditBlock.Place k) {
		return HeldLayer.deed(k.does, selecting);
	}

	/** Why a key does nothing now, or null. */
	private String off(EditBlock.Place k) {
		return !some && EditBlock.needsSelection(k.does) ? Shared.EditBlock.TEXTS_EMPTY : null;
	}

	private void play(EditBlock.Place k, boolean again) {
		if (k.does.equals(EditBlock.LETTERS)) {
			host.letters();
			return;
		}
		if (k.does.equals(EditBlock.SELECT)) selecting = !selecting;
		else if (off(k) != null) {
			host.refused(off(k));
			return;
		} else {
			deeds.play(deed(k), again);
			if (!EditBlock.selectsOn(k.does)) selecting = false;
		}
		invalidate();
	}

	private final Runnable repeat = new Runnable() {
		public void run() {
			play(down, times > 0);
			times++;
			hand.postDelayed(this, Eraser.wait(times));
		}
	};

	/** Leaves the key under the finger alone. */
	void stop() {
		hand.removeCallbacks(repeat);
		down = null;
		slide = null;
		times = 0;
		invalidate();
	}

	@Override
	protected void onDetachedFromWindow() {
		stop();
		super.onDetachedFromWindow();
	}

	@Override
	public boolean onTouchEvent(MotionEvent e) {
		int i = e.getActionIndex();
		switch (e.getActionMasked()) {
			case MotionEvent.ACTION_DOWN:
			case MotionEvent.ACTION_POINTER_DOWN:
				// Two thumbs in a hurry overlap: the first key does its work before the second one is pressed.
				lifts();
				lands(e.getPointerId(i), e.getX(i), e.getY(i));
				return true;
			case MotionEvent.ACTION_MOVE:
				int at = e.findPointerIndex(finger);
				if (at >= 0) slides(e.getX(at), e.getY(at));
				return true;
			case MotionEvent.ACTION_UP:
			case MotionEvent.ACTION_POINTER_UP:
				if (e.getPointerId(i) == finger) performClick();
				return true;
			case MotionEvent.ACTION_CANCEL:
				stop();
				return true;
			default:
				return super.onTouchEvent(e);
		}
	}

	/** The finger leaves its key, which does its work. */
	@Override
	public boolean performClick() {
		super.performClick();
		lifts();
		return true;
	}

	private void lands(int id, float x, float y) {
		finger = id;
		down = block.at(x / dp, y / dp);
		if (block.onPad(x / dp, y / dp)) slide = new Trackpad(x, y, SystemClock.uptimeMillis(), dp, far);
		if (down != null) {
			host.buzz(HapticFeedbackConstants.KEYBOARD_TAP);
			if (off(down) == null && !down.fixed && deed(down).repeats) hand.postDelayed(repeat, wait);
		}
		invalidate();
	}

	/** On the pad the finger moves the cursor, from wherever it landed; elsewhere it leaves its key. */
	private void slides(float x, float y) {
		if (slide == null) {
			if (down != null && block.at(x / dp, y / dp) != down) stop();
			return;
		}
		// A key that repeats has begun its own work.
		if (times > 0 || !slide.goes(x, y)) return;
		hand.removeCallbacks(repeat);
		down = null;
		slide.to(x, y, SystemClock.uptimeMillis());
		String way = slide.lines == 0 ? (slide.letters < 0 ? "left" : "right") : slide.lines < 0 ? "lineup" : "linedown";
		HeldLayer.Deed does = HeldLayer.deed(way, selecting);
		for (int n = Math.abs(slide.letters) + Math.abs(slide.lines); n > 0; n--) deeds.play(does, false);
		invalidate();
	}

	private void lifts() {
		EditBlock.Place k = times > 0 ? null : down;
		stop();
		if (k != null) play(k, false);
	}

	// ----- For a screen reader -----

	private String name(EditBlock.Place k) {
		if (k.does.equals(EditBlock.LETTERS)) return Shared.EditBlock.TEXTS_LETTERS_SAID;
		if (k.does.equals(EditBlock.SELECT)) return selecting
			? Shared.EditBlock.TEXTS_SELECTING
			: Shared.EditBlock.TEXTS_SELECT;
		String name = Navigation.said(getContext(), deed(k)),
			why = off(k);
		return why == null ? name : name + ". " + why;
	}

	private List<Spoken.Part> parts() {
		List<Spoken.Part> l = new ArrayList<Spoken.Part>();
		if (block == null) return l;
		for (final EditBlock.Place k : block.places) {
			Rect r = new Rect();
			scaled(k.box).round(r);
			l.add(
				new Spoken.Part(
					name(k),
					r,
					new Runnable() {
						public void run() {
							play(k, false);
						}
					}
				)
			);
		}
		return l;
	}

	@Override
	public android.view.accessibility.AccessibilityNodeProvider getAccessibilityNodeProvider() {
		return spoken;
	}

	@Override
	public boolean dispatchHoverEvent(MotionEvent e) {
		spoken.hover((int) e.getX(), (int) e.getY(), e.getActionMasked() == MotionEvent.ACTION_HOVER_EXIT);
		return true;
	}

	// ----- The drawing -----

	private RectF scaled(RectF r) {
		return new RectF(r.left * dp, r.top * dp, r.right * dp, r.bottom * dp);
	}

	/** The color a ground is named after, or 0 for none. */
	private int color(String ground) {
		if (ground.equals("key")) return colors.key;
		if (ground.equals("special")) return colors.special;
		if (ground.equals("enter")) return enter;
		int pad = Palette.mix(colors.back, colors.key, (float) Shared.EditBlock.MIXES_PAD);
		if (ground.equals("pad")) return pad;
		return ground.equals("soft") ? Palette.mix(pad, colors.ink, (float) Shared.EditBlock.MIXES_SOFT) : 0;
	}

	/** What a key stands on: its own ground, else the one around it. */
	private int behind(EditBlock.Place k) {
		int own = color(block.ground(k));
		if (own != 0) return own;
		if (block.pad.contains(k.box.centerX(), k.box.centerY())) return color(block.padGround());
		boolean strip = k.role.equals("strip") && block.top != null;
		return strip ? colors.special : colors.back;
	}

	private void ground(Canvas c, RectF box, int fill) {
		RectF r = scaled(box);
		float in = (Shared.EditBlock.GAP * dp) / 2;
		r.inset(in, in);
		p.setStyle(Paint.Style.FILL);
		p.setColor(fill);
		c.drawRoundRect(r, round, round, p);
	}

	@Override
	protected void onDraw(Canvas c) {
		c.drawColor(colors.back);
		if (block == null) return;
		ground(c, block.pad, color(block.padGround()));
		if (block.top != null) {
			ground(c, block.top, colors.special);
			ground(c, block.bottom, colors.special);
		}
		if (block.slides()) dots(c);
		for (EditBlock.Place k : block.places) key(c, k);
	}

	/** The points that say where to slide, paler away from the middle. */
	private void dots(Canvas c) {
		float apart = Shared.EditBlock.DOTS_APART,
			reach = Shared.EditBlock.DOTS_REACH;
		int fill = color(block.padGround()),
			ink = Palette.readable(colors.dim, fill, Shared.Look.CONTRAST_EDGE);
		p.setStyle(Paint.Style.FILL);
		int most = (int) (reach / apart);
		for (int i = -most; i <= most; i++) for (int j = -most; j <= most; j++) {
			float far = (float) Math.hypot(i, j) * apart;
			if (far > reach) continue;
			p.setColor(Palette.mix(ink, fill, far / reach / 2));
			c.drawCircle(
				(block.pad.centerX() + i * apart) * dp,
				(block.pad.centerY() + j * apart) * dp,
				(float) Shared.EditBlock.DOTS_SIZE * dp,
				p
			);
		}
	}

	private void key(Canvas c, EditBlock.Place k) {
		boolean on = selecting && k.does.equals(EditBlock.SELECT),
			hit = k == down,
			selects = !k.fixed && Layers.selects(deed(k).action);
		int fill = on ? colors.accent : hit ? colors.pressed : behind(k);
		if (selects && !hit) fill = Palette.mix(fill, colors.accent, (float) Shared.Tuning.LAYER_HOLD_TINT);
		if (on || hit || color(block.ground(k)) != 0) ground(c, k.box, fill);
		int ink = Palette.readable(on ? colors.accentInk : colors.ink, fill, Palette.TEXT);
		if (off(k) != null) ink = Palette.mix(ink, fill, (float) Shared.Tuning.LAYER_HOLD_OFF);
		RectF r = scaled(k.box);
		boolean named = k.fixed || EditBlock.named(k.does);
		if (named) {
			label(c, k.fixed ? text(k) : Gestes.name(getContext(), k.does), r, ink, on);
			return;
		}
		Icons.draw(c, Layers.icon(k.does), r.centerX(), r.centerY(), sign(k) * dp, ink, false);
		// A sign without a ground of its own says that it selects by a line under it, for who does not see the color.
		if (selects) {
			p.setColor(Palette.readable(colors.accent, fill, Palette.SIGN));
			p.setStrokeWidth((float) Shared.Tuning.LAYER_HOLD_EDGE * dp);
			float half = (sign(k) * dp) / 2;
			c.drawLine(r.centerX() - half, r.centerY() + half, r.centerX() + half, r.centerY() + half, p);
		}
	}

	private static String text(EditBlock.Place k) {
		return k.does.equals(EditBlock.SELECT) ? Shared.EditBlock.TEXTS_SELECT : Shared.EditBlock.TEXTS_LETTERS;
	}

	private static int sign(EditBlock.Place k) {
		return k.role.equals("near")
			? Shared.EditBlock.SIGNS_NEAR
			: k.role.equals("far")
				? Shared.EditBlock.SIGNS_FAR
				: k.role.equals("strip")
					? Shared.EditBlock.SIGNS_STRIP
					: Shared.EditBlock.SIGNS_KEY;
	}

	/** A name in the middle of its key, smaller where the key is narrow, down to the least that reads. */
	private void label(Canvas c, String text, RectF r, int ink, boolean strong) {
		float size = getResources().getConfiguration().fontScale * dp,
			room = r.width() - 2 * Shared.EditBlock.GAP * dp;
		p.setStyle(Paint.Style.FILL);
		p.setTypeface(strong ? bold : face);
		p.setTextAlign(Paint.Align.CENTER);
		p.setColor(ink);
		p.setTextSize(Shared.EditBlock.TEXT * size);
		float wide = p.measureText(text);
		if (wide > room) p.setTextSize(Math.max(Shared.EditBlock.LEAST * dp, (p.getTextSize() * room) / wide));
		c.drawText(text, r.centerX(), r.centerY() - (p.descent() + p.ascent()) / 2, p);
	}
}

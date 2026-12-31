package keyboard;

import android.animation.Animator;
import android.animation.ObjectAnimator;
import android.animation.PropertyValuesHolder;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Outline;
import android.graphics.PixelFormat;
import android.graphics.Rect;
import android.graphics.drawable.ColorDrawable;
import android.inputmethodservice.InputMethodService;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewOutlineProvider;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.FrameLayout;
import android.widget.LinearLayout;

/**
 * Holds the keyboard where the user wants it (Stand): the keys only see the width they get. Beside a keyboard for one
 * hand stand the buttons that move it; under a floating one, the bar that moves it and resizes it.
 */
final class Stage extends FrameLayout implements Resizing.Shown {

	interface Host {
		/** Asks where the keyboard should stand. */
		void stands();
		/** The keys took another width. */
		void resized();
	}

	/** The side of a button and the height of the bar under a floating keyboard, wide enough for a finger, in dp. */
	private static final int BUTTON = Shared.Tuning.STAGE_BUTTON,
		ROUND = 14,
		RAISED = 8;
	/** How far one step of a screen reader moves a floating keyboard, of Stand.END, and widens it, in dp. */
	private static final int STEP = Shared.Tuning.STAGE_STEP,
		WIDER = 20;

	private final Host host;
	private final KeyboardView keys;
	private final Clavier.Frame frame;
	private final LinearLayout panel, beside, grip;
	private final float dp;
	private Palette colors;
	private Stand stand;
	/** Where a finger left the floating keyboard it resized, in pixels, until the next layout; or null. */
	private float[] held;
	private int wide, tall;
	private String dressed = "";
	/** The colors behind the keyboard and in its window, which leave the clear band alone. */
	private Under backing = new Under(0),
		window;
	/** Whether the bar is alone, which stands at the bottom of the screen on its whole width. */
	private boolean alone;

	Stage(Context c, View frame, KeyboardView keys, Host host) {
		super(c);
		this.host = host;
		this.keys = keys;
		this.frame = (Clavier.Frame) frame;
		dp = getResources().getDisplayMetrics().density;
		colors = Palette.of(c);
		panel = new LinearLayout(c);
		panel.setOrientation(LinearLayout.VERTICAL);
		panel.addView(frame, new LinearLayout.LayoutParams(-1, -2));
		grip = new LinearLayout(c);
		panel.addView(grip, new LinearLayout.LayoutParams(-1, px(BUTTON)));
		beside = new LinearLayout(c);
		beside.setOrientation(LinearLayout.VERTICAL);
		beside.setGravity(Gravity.CENTER);
		addView(panel, new LayoutParams(-1, -2));
		addView(beside, new LayoutParams(px(Stand.BESIDE), -1));
		panel.setOutlineProvider(
			new ViewOutlineProvider() {
				@Override
				public void getOutline(View v, Outline o) {
					o.setRoundRect(0, 0, v.getWidth(), v.getHeight(), ROUND * dp);
				}
			}
		);
		keys.addOnLayoutChangeListener(
			new OnLayoutChangeListener() {
				public void onLayoutChange(View v, int l, int t, int r, int b, int ol, int ot, int or, int ob) {
					if (r - l != or - ol) Stage.this.host.resized();
				}
			}
		);
		refresh();
	}

	private int px(float v) {
		return Math.round(v * dp);
	}

	/** Reads the settings and the colors again. */
	void refresh() {
		colors = Palette.of(getContext());
		if (stand != null) read(stand.posture);
		requestLayout();
	}

	/**
	 * What Android draws at the left, at the right and below. Under keys that stand at the bottom that room is theirs, with
	 * their color; a floating keyboard stays above it.
	 */
	void between(int left, int right, int under) {
		this.under = under;
		if (left != getPaddingLeft() || right != getPaddingRight()) {
			setPadding(left, 0, right, getPaddingBottom());
			dressed = "";
		}
		rest();
		refresh();
	}

	private int under;

	private void rest() {
		boolean floats = floats();
		frame.clear(floats ? 0 : under);
		int below = floats ? under : 0;
		if (below != getPaddingBottom()) setPadding(getPaddingLeft(), 0, getPaddingRight(), below);
	}

	/** The width the keyboard may take. */
	private int free(int width) {
		return width - getPaddingLeft() - getPaddingRight();
	}

	void alone(boolean yes) {
		if (yes == alone) return;
		alone = yes;
		refresh();
	}

	/** The sizes under the handles, or null; and where a floating keyboard keeps its lower left corner meanwhile. */
	private Resizing tried;
	private int[] anchor;

	@Override
	public void tries(Resizing now) {
		if (tried == null && now != null) anchor = new int[] { panel.getLeft() - getPaddingLeft(), panel.getBottom() };
		boolean ends = tried != null && now == null;
		tried = now;
		if (now != null && stand.floats()) size(now.across, now.keys);
		keys.tries(now == null ? null : now.sizes);
		// Its own handles write at once: they wait for the end of these ones.
		grip.setVisibility(!floats() ? GONE : now == null ? VISIBLE : INVISIBLE);
		if (ends) refresh();
		requestLayout();
	}

	@Override
	public KeyboardView keys() {
		return keys;
	}

	@Override
	public float room() {
		return free(getWidth()) / dp;
	}

	/** The width of the keys, in pixels, on what the screen leaves them. */
	private int across(Stand s, int free) {
		if (alone) return free;
		if (s.floats()) return Math.round(Math.min(free, wide * dp));
		if (tried == null || Stand.across(s.where())) return Math.round(s.width(free, dp));
		return Math.round(Math.min(free - Stand.BESIDE * dp, tried.across * dp));
	}

	private String where() {
		return alone ? Stand.FULL : stand.where();
	}

	/** Whether it floats; not known before its first measure, which tells the screen. */
	boolean floats() {
		return !alone && stand != null && stand.floats();
	}

	/** The place on this screen. */
	Stand stand() {
		return stand(free(getWidth()));
	}

	/** The place on a screen this wide. */
	private Stand stand(int width) {
		Posture now = Posture.of(getContext(), width / dp);
		if (stand == null || stand.posture != now) read(now);
		return stand;
	}

	private void read(Posture now) {
		stand = new Stand(Store.prefs(getContext()), now);
		if (held == null && tried == null) {
			wide = stand.floatWidth();
			tall = stand.floatKeys();
		}
		// A finger may be on the bar: its views only change with the place or the colors.
		String look = where() + colors.back + colors.contrastOnBack() + solid();
		if (look.equals(dressed)) return;
		dressed = look;
		dress();
	}

	static final String SOLID = "floatSolid";

	/** How much a floating keyboard hides of the text under it, in percent. */
	private int solid() {
		return Store.prefs(getContext()).getInt(SOLID, Shared.Defaults.FLOAT_SOLID);
	}

	/** Shows what goes with this place. */
	private void dress() {
		boolean floats = floats(),
			full = Stand.across(where());
		grip.setVisibility(floats ? VISIBLE : GONE);
		beside.setVisibility(floats || full ? GONE : VISIBLE);
		rest();
		boolean bare = full && getPaddingLeft() + getPaddingRight() == 0;
		backing = new Under(floats || bare ? 0 : colors.back);
		setBackground(backing);
		panel.setClipToOutline(floats);
		panel.setAlpha(floats ? solid() / 100f : 1);
		panel.setElevation(floats ? RAISED * dp : 0);
		panel.setBackgroundColor(floats ? colors.back : 0);
		grip.removeAllViews();
		beside.removeAllViews();
		if (floats) gripped();
		else if (!full) sided();
		if (getContext() instanceof InputMethodService) {
			android.app.Dialog window = ((InputMethodService) getContext()).getWindow();
			// Around a floating keyboard the application stays visible; elsewhere the window keeps the color of its theme.
			this.window = new Under(floats ? 0 : getContext().getColor(R.color.page));
			if (window != null) window.getWindow().setBackgroundDrawable(this.window);
			if (window != null && floats && Build.VERSION.SDK_INT < 30) window.getWindow().setNavigationBarColor(0);
		}
	}

	private View button(LinearLayout to, String icon, String name, Act act) {
		FrameLayout b = new FrameLayout(getContext());
		b.addView(
			new Ui.Picture(getContext(), icon, colors.contrastOnBack(), px(24)),
			new LayoutParams(-2, -2, Gravity.CENTER)
		);
		b.setContentDescription(name);
		b.setBackground(
			new android.graphics.drawable.RippleDrawable(
				android.content.res.ColorStateList.valueOf(Palette.clear(colors.contrastOnBack(), 60)),
				null,
				Ui.shape(Palette.WHITE, px(ROUND))
			)
		);
		Ui.tap(b, act);
		to.addView(b, new LinearLayout.LayoutParams(px(BUTTON), px(BUTTON)));
		return b;
	}

	private Act go(final String where) {
		return new Act() {
			void run() {
				stand.use(where);
				refresh();
			}
		};
	}

	private void sided() {
		boolean left = stand.where().equals(Stand.LEFT);
		button(
			beside,
			left ? Icons.RIGHT : Icons.LEFT,
			left ? Shared.Modes.TEXTS_TO_RIGHT : Shared.Modes.TEXTS_TO_LEFT,
			go(left ? Stand.RIGHT : Stand.LEFT)
		);
		button(beside, Icons.STAND, "Clavier flottant", go(Stand.FLOAT));
		button(beside, Icons.SPREAD, Shared.Modes.TEXTS_STANDARD, go(Modes.STANDARD));
	}

	private void gripped() {
		button(
			grip,
			Icons.STAND,
			Shared.Modes.TEXTS_TITLE,
			new Act() {
				void run() {
					host.stands();
				}
			}
		);
		button(grip, Icons.SPREAD, Shared.Modes.TEXTS_STANDARD, go(Modes.STANDARD));
		View bar = new Ui.Picture(getContext(), Icons.HANDLE, colors.contrastOnBack(), px(BUTTON));
		bar.setContentDescription("Déplacer le clavier");
		bar.setOnTouchListener(new Drag(false));
		bar.setAccessibilityDelegate(new Steps(false));
		FrameLayout middle = new FrameLayout(getContext());
		middle.addView(bar, new LayoutParams(-2, -2, Gravity.CENTER));
		// The whole bar moves the keyboard, not only its sign.
		middle.setOnTouchListener(new Drag(false));
		grip.addView(middle, new LinearLayout.LayoutParams(0, -1, 1));
		View corner = button(
			grip,
			Icons.CORNERED,
			"Changer la taille du clavier",
			new Act() {
				void run() {}
			}
		);
		corner.setOnTouchListener(new Drag(true));
		corner.setAccessibilityDelegate(new Steps(true));
	}

	// ----- A floating keyboard under the finger -----

	private float roomX() {
		return Math.max(0, free(getWidth()) - panel.getWidth());
	}

	private float roomY() {
		return Math.max(0, getHeight() - getPaddingBottom() - panel.getHeight());
	}

	private static int share(float at, float room) {
		return room <= 0 ? Stand.END / 2 : Math.round((Math.max(0, Math.min(room, at)) * Stand.END) / room);
	}

	/** How far past an edge the keyboard follows the finger, in dp, and how long it takes to come back. */
	private static final int SOFT = Shared.Tuning.STAGE_SOFT,
		BACK_MS = 120;

	/** The way back from past an edge. */
	private Animator back;

	/** Past an edge the keyboard follows less and less, and never further than SOFT. */
	private float soft(float at, float room) {
		float over = at < 0 ? -at : at - room,
			most = SOFT * dp;
		if (over <= 0) return at;
		float bent = (most * over) / (over + 2 * most);
		return at < 0 ? -bent : room + bent;
	}

	/**
	 * Moves the keyboard, or its lower right corner. Under the finger the keyboard is one picture that slides or stretches:
	 * nothing is measured, laid out or drawn again, and Android hears of nothing. The rest is done once, when it is let go.
	 */
	private final class Drag implements OnTouchListener {

		private final boolean sizes;
		private float x, y, left, top, roomX, roomY;
		private int fromWide, fromTall, high;
		private boolean on;

		Drag(boolean sizes) {
			this.sizes = sizes;
		}

		@Override
		public boolean onTouch(View v, MotionEvent e) {
			switch (e.getActionMasked()) {
				case MotionEvent.ACTION_DOWN:
					if (back != null) back.cancel();
					panel.setTranslationX(0);
					panel.setTranslationY(0);
					x = e.getRawX();
					y = e.getRawY();
					left = panel.getLeft() - getPaddingLeft();
					top = panel.getTop();
					roomX = roomX();
					roomY = roomY();
					fromWide = wide;
					fromTall = tall;
					high = Math.max(1, panel.getHeight());
					on = true;
					picture(true);
					return true;
				case MotionEvent.ACTION_MOVE:
					if (!on) return true;
					float dx = e.getRawX() - x,
						dy = e.getRawY() - y;
					if (sizes) stretch(dx, dy);
					else {
						panel.setTranslationX(soft(left + dx, roomX) - left);
						panel.setTranslationY(soft(top + dy, roomY) - top);
					}
					return true;
				case MotionEvent.ACTION_UP:
				case MotionEvent.ACTION_CANCEL:
					if (on) release();
					on = false;
					return true;
				default:
					return true;
			}
		}

		private void stretch(float dx, float dy) {
			size(fromWide + dx / dp, fromTall * (1 + dy / high));
			float rows = keys.rows();
			panel.setPivotX(0);
			panel.setPivotY(0);
			panel.setScaleX(Math.min(free(getWidth()), wide * dp) / panel.getWidth());
			panel.setScaleY((high - rows + (rows * tall) / fromTall) / high);
		}

		private void release() {
			picture(false);
			if (sizes) {
				panel.setScaleX(1);
				panel.setScaleY(1);
				held = new float[] { left, top };
			} else {
				float atX = left + panel.getTranslationX(),
					atY = top + panel.getTranslationY(),
					toX = Math.max(0, Math.min(roomX, atX)),
					toY = Math.max(0, Math.min(roomY, atY));
				stand.keep(share(toX, roomX), share(toY, roomY), wide, tall);
				// The next layout puts it there: what is left to slide is what it went past the edge.
				panel.setTranslationX(atX - toX);
				panel.setTranslationY(atY - toY);
				back = ObjectAnimator.ofPropertyValuesHolder(
					panel,
					PropertyValuesHolder.ofFloat(TRANSLATION_X, 0),
					PropertyValuesHolder.ofFloat(TRANSLATION_Y, 0)
				);
				back.setDuration(BACK_MS);
				back.start();
			}
			requestLayout();
		}
	}

	/** One picture of the keyboard, kept by the screen's own memory while it moves; nothing blinks in it meanwhile. */
	private void picture(boolean yes) {
		panel.setLayerType(yes ? LAYER_TYPE_HARDWARE : LAYER_TYPE_NONE, null);
		keys.carried = yes;
		if (!yes) keys.invalidate();
	}

	private void size(float width, float keys) {
		wide = Math.round(Math.max(Stand.LEAST, Math.min(Math.min(Stand.MOST, free(getWidth()) / dp), width)));
		tall = Math.round(Math.max(Stand.KEYS_LEAST, Math.min(Stand.KEYS_MOST, keys)));
	}

	/** The same without a finger that slides: a screen reader offers one action per direction. */
	private final class Steps extends AccessibilityDelegate {

		private final int[] ids;
		private final String[] names;
		private final boolean sizes;

		Steps(boolean sizes) {
			this.sizes = sizes;
			ids = sizes
				? new int[] { R.id.smaller, R.id.larger }
				: new int[] { R.id.go_left, R.id.go_right, R.id.go_up, R.id.go_down };
			names = sizes
				? new String[] { "Plus petit", "Plus grand" }
				: new String[] { "Vers la gauche", "Vers la droite", "Vers le haut", "Vers le bas" };
		}

		@Override
		public void onInitializeAccessibilityNodeInfo(View v, AccessibilityNodeInfo n) {
			super.onInitializeAccessibilityNodeInfo(v, n);
			for (int i = 0; i < ids.length; i++) n.addAction(new AccessibilityNodeInfo.AccessibilityAction(ids[i], names[i]));
		}

		@Override
		public boolean performAccessibilityAction(View v, int action, Bundle b) {
			for (int i = 0; i < ids.length; i++) if (ids[i] == action) {
				int by = i % 2 == 0 ? -1 : 1,
					x = stand.floatX(),
					y = stand.floatY();
				if (sizes) size(wide + by * WIDER, tall);
				else if (i < 2) x += by * STEP;
				else y += by * STEP;
				stand.keep(Math.max(0, Math.min(Stand.END, x)), Math.max(0, Math.min(Stand.END, y)), wide, tall);
				requestLayout();
				return true;
			}
			return super.performAccessibilityAction(v, action, b);
		}
	}

	// ----- Where everything goes -----

	/** What a page needs on a screen on its side to keep one line of text under its title, in dp. */
	private static final int PAGE = Shared.Tuning.STAGE_PAGE;
	/** The height of the clear band above the keyboard. */
	private int clear;

	/**
	 * A clear band above the keys, when they would leave no room to a page once the screen is on its side. Android 12 and
	 * later keep our window as the screen turns, and take the height it had upright from the page made anew meanwhile: its
	 * field then had no height, lost the cursor, and the keyboard was gone. A window too high is cut to the screen, but not
	 * the band, which is the application's: the page has at least that, however late the keys answer.
	 */
	private int clear(int high) {
		android.util.DisplayMetrics m = getResources().getDisplayMetrics();
		boolean upright = m.heightPixels > m.widthPixels;
		return Build.VERSION.SDK_INT >= 31 && upright && m.widthPixels - high < px(PAGE) ? px(PAGE) : 0;
	}

	/** A color that begins under the clear band. */
	private final class Under extends ColorDrawable {

		Under(int color) {
			super(color);
		}

		@Override
		public void draw(Canvas c) {
			int all = c.save();
			c.clipRect(0, clear, getBounds().right, getBounds().bottom);
			super.draw(c);
			c.restoreToCount(all);
		}

		@Override
		public int getOpacity() {
			return PixelFormat.TRANSLUCENT;
		}
	}

	@Override
	protected void onMeasure(int ws, int hs) {
		int screen = MeasureSpec.getSize(ws),
			w = free(screen);
		Stand s = stand(w);
		boolean floats = floats();
		keys.stand(where(), floats ? tall / 100f : 1);
		int width = across(s, w);
		ViewGroup.LayoutParams p = panel.getLayoutParams();
		p.width = width;
		if (!floats) {
			measureChild(panel, ws, hs);
			beside.measure(
				MeasureSpec.makeMeasureSpec(px(Stand.BESIDE), MeasureSpec.EXACTLY),
				MeasureSpec.makeMeasureSpec(panel.getMeasuredHeight(), MeasureSpec.EXACTLY)
			);
			band(clear(panel.getMeasuredHeight()));
			setMeasuredDimension(screen, panel.getMeasuredHeight() + clear);
			return;
		}
		band(0);
		// The window covers the screen, so that the keyboard can go anywhere; only its own area takes the touches.
		int tallest = getResources().getDisplayMetrics().heightPixels,
			h = MeasureSpec.getMode(hs) == MeasureSpec.UNSPECIFIED ? tallest : MeasureSpec.getSize(hs);
		measureChild(panel, ws, MeasureSpec.makeMeasureSpec(h, MeasureSpec.AT_MOST));
		setMeasuredDimension(screen, h);
	}

	private void band(int high) {
		if (high == clear) return;
		clear = high;
		backing.invalidateSelf();
		if (window != null) window.invalidateSelf();
	}

	@Override
	protected void onLayout(boolean changed, int l, int t, int r, int b) {
		int w = free(r - l),
			from = getPaddingLeft(),
			h = b - t - getPaddingBottom(),
			pw = panel.getMeasuredWidth(),
			ph = panel.getMeasuredHeight();
		stand(w);
		String where = where();
		int x = 0,
			y = h - ph;
		if (where.equals(Stand.RIGHT)) x = w - pw;
		else if (where.equals(Stand.FLOAT)) {
			x = Math.round(held == null ? ((w - pw) * stand.floatX()) / (float) Stand.END : Math.min(w - pw, held[0]));
			y = Math.round(held == null ? ((h - ph) * stand.floatY()) / (float) Stand.END : Math.min(h - ph, held[1]));
			if (tried != null) {
				x = Math.min(w - pw, anchor[0]);
				y = Math.min(h, anchor[1]) - ph;
			}
			x = Math.max(0, x);
			y = Math.max(0, y);
		}
		panel.layout(from + x, y, from + x + pw, y + ph);
		if (held != null) {
			// Resized: the place is a share of the room the new size leaves.
			stand.keep(share(held[0], roomX()), share(held[1], roomY()), wide, tall);
			held = null;
		}
		if (beside.getVisibility() == GONE) return;
		// The buttons stay next to the keys, where the thumb is, however wide the screen.
		int at = from + (where.equals(Stand.LEFT) ? pw : x - px(Stand.BESIDE));
		beside.layout(at, clear, at + px(Stand.BESIDE), h);
	}

	/** Around a floating keyboard and above any other, the application keeps its height and takes the touches. */
	void insets(InputMethodService.Insets o) {
		if (!floats()) {
			// Once Android has put the keys away, it already counts the whole window as the application's.
			if (getParent() instanceof View && ((View) getParent()).getVisibility() != VISIBLE) return;
			o.contentTopInsets += clear;
			o.visibleTopInsets += clear;
			if (clear == 0 || o.touchableInsets != InputMethodService.Insets.TOUCHABLE_INSETS_FRAME) return;
			// What takes every touch of the window still leaves those of the band.
			o.touchableInsets = InputMethodService.Insets.TOUCHABLE_INSETS_REGION;
			o.touchableRegion.set(0, clear, getWidth(), getHeight());
			return;
		}
		int[] at = new int[2];
		getLocationInWindow(at);
		o.contentTopInsets = o.visibleTopInsets = at[1] + getHeight();
		o.touchableInsets = InputMethodService.Insets.TOUCHABLE_INSETS_REGION;
		o.touchableRegion.set(area(at));
	}

	private Rect area(int[] at) {
		return new Rect(
			at[0] + panel.getLeft(),
			at[1] + panel.getTop(),
			at[0] + panel.getRight(),
			at[1] + panel.getBottom()
		);
	}
}

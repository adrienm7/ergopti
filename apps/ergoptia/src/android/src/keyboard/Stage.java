package keyboard;

import android.content.Context;
import android.graphics.Outline;
import android.graphics.Rect;
import android.graphics.drawable.ColorDrawable;
import android.inputmethodservice.InputMethodService;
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
final class Stage extends FrameLayout {

	interface Host {
		/** Asks where the keyboard should stand. */
		void stands();
		/** The keys took another width. */
		void resized();
	}

	/** The side of a button and the height of the bar under a floating keyboard, wide enough for a finger, in dp. */
	private static final int BUTTON = 48,
		ROUND = 14,
		RAISED = 8;
	/** How far one step of a screen reader moves a floating keyboard, of Stand.END, and widens it, in dp. */
	private static final int STEP = 100,
		WIDER = 20;

	private final Host host;
	private final KeyboardView keys;
	private final Clavier.Frame frame;
	private final LinearLayout panel, beside, grip;
	private final float dp;
	private Palette colors;
	private Stand stand;
	/** Where a finger is taking the floating keyboard, in pixels; null while none moves it. */
	private float[] held;
	private int wide, tall;
	private String dressed = "";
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
		if (stand != null) read(stand.wide);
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
		boolean open = width / dp >= Store.WIDE;
		if (stand == null || stand.wide != open) read(open);
		return stand;
	}

	private void read(boolean open) {
		stand = new Stand(Store.prefs(getContext()), open);
		if (held == null) {
			wide = stand.floatWidth();
			tall = stand.floatKeys();
		}
		// A finger may be on the bar: its views only change with the place or the colors.
		String look = where() + colors.back + colors.contrastOnBack();
		if (look.equals(dressed)) return;
		dressed = look;
		dress();
	}

	/** Shows what goes with this place. */
	private void dress() {
		boolean floats = floats(),
			full = where().equals(Stand.FULL);
		grip.setVisibility(floats ? VISIBLE : GONE);
		beside.setVisibility(floats || full ? GONE : VISIBLE);
		rest();
		boolean bare = full && getPaddingLeft() + getPaddingRight() == 0;
		setBackgroundColor(floats || bare ? 0 : colors.back);
		panel.setClipToOutline(floats);
		panel.setElevation(floats ? RAISED * dp : 0);
		panel.setBackgroundColor(floats ? colors.back : 0);
		grip.removeAllViews();
		beside.removeAllViews();
		if (floats) gripped();
		else if (!full) sided();
		if (getContext() instanceof InputMethodService) {
			android.app.Dialog window = ((InputMethodService) getContext()).getWindow();
			// Around a floating keyboard the application stays visible; elsewhere the window keeps the color of its theme.
			if (window != null) window
				.getWindow()
				.setBackgroundDrawable(new ColorDrawable(floats ? 0 : getContext().getColor(R.color.page)));
			if (window != null && floats && android.os.Build.VERSION.SDK_INT < 30) window
				.getWindow()
				.setNavigationBarColor(0);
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
			left ? "Passer le clavier à droite" : "Passer le clavier à gauche",
			go(left ? Stand.RIGHT : Stand.LEFT)
		);
		button(beside, Icons.STAND, "Clavier flottant", go(Stand.FLOAT));
		button(beside, Icons.SPREAD, "Clavier sur toute la largeur", go(Stand.FULL));
	}

	private void gripped() {
		button(
			grip,
			Icons.STAND,
			"Place du clavier",
			new Act() {
				void run() {
					host.stands();
				}
			}
		);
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

	/** Moves the keyboard, or its lower right corner. */
	private final class Drag implements OnTouchListener {

		private final boolean sizes;
		private float x, y, left, top;
		private int fromWide, fromTall, high;

		Drag(boolean sizes) {
			this.sizes = sizes;
		}

		@Override
		public boolean onTouch(View v, MotionEvent e) {
			switch (e.getActionMasked()) {
				case MotionEvent.ACTION_DOWN:
					x = e.getRawX();
					y = e.getRawY();
					left = panel.getLeft() - getPaddingLeft();
					top = panel.getTop();
					fromWide = wide;
					fromTall = tall;
					high = Math.max(1, panel.getHeight());
					held = new float[] { left, top };
					return true;
				case MotionEvent.ACTION_MOVE:
					if (held == null) return true;
					float dx = e.getRawX() - x,
						dy = e.getRawY() - y;
					if (sizes) size(fromWide + dx / dp, fromTall * (1 + dy / high));
					else {
						held[0] = Math.max(0, Math.min(roomX(), left + dx));
						held[1] = Math.max(0, Math.min(roomY(), top + dy));
					}
					requestLayout();
					return true;
				case MotionEvent.ACTION_UP:
				case MotionEvent.ACTION_CANCEL:
					settle();
					return true;
				default:
					return true;
			}
		}
	}

	private void size(float width, float keys) {
		wide = Math.round(Math.max(Stand.LEAST, Math.min(Math.min(Stand.MOST, free(getWidth()) / dp), width)));
		tall = Math.round(Math.max(Stand.KEYS_LEAST, Math.min(Stand.KEYS_MOST, keys)));
	}

	/** Remembers where and how big the keyboard is now. */
	private void settle() {
		if (held == null) return;
		int x = share(held[0], roomX()),
			y = share(held[1], roomY());
		held = null;
		stand.keep(x, y, wide, tall);
		requestLayout();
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

	@Override
	protected void onMeasure(int ws, int hs) {
		int screen = MeasureSpec.getSize(ws),
			w = free(screen);
		Stand s = stand(w);
		boolean floats = floats();
		keys.stand(where(), floats ? tall / 100f : 1);
		int width = alone ? w : Math.round(floats ? Math.min(w, wide * dp) : s.width(w, dp));
		ViewGroup.LayoutParams p = panel.getLayoutParams();
		p.width = width;
		if (!floats) {
			measureChild(panel, ws, hs);
			beside.measure(
				MeasureSpec.makeMeasureSpec(px(Stand.BESIDE), MeasureSpec.EXACTLY),
				MeasureSpec.makeMeasureSpec(panel.getMeasuredHeight(), MeasureSpec.EXACTLY)
			);
			setMeasuredDimension(screen, panel.getMeasuredHeight());
			return;
		}
		// The window covers the screen, so that the keyboard can go anywhere; only its own area takes the touches.
		int tallest = getResources().getDisplayMetrics().heightPixels,
			h = MeasureSpec.getMode(hs) == MeasureSpec.UNSPECIFIED ? tallest : MeasureSpec.getSize(hs);
		measureChild(panel, ws, MeasureSpec.makeMeasureSpec(h, MeasureSpec.AT_MOST));
		setMeasuredDimension(screen, h);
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
			x = Math.max(0, x);
			y = Math.max(0, y);
		}
		panel.layout(from + x, y, from + x + pw, y + ph);
		if (beside.getVisibility() == GONE) return;
		// The buttons stay next to the keys, where the thumb is, however wide the screen.
		int at = from + (where.equals(Stand.LEFT) ? pw : x - px(Stand.BESIDE));
		beside.layout(at, 0, at + px(Stand.BESIDE), h);
	}

	/** Around a floating keyboard, the application keeps its whole height and takes the touches. */
	void insets(InputMethodService.Insets o) {
		if (!floats()) return;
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

package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Handler;
import android.os.Looper;
import android.view.MotionEvent;
import android.view.View;
import android.widget.LinearLayout;
import ergopti.handwriting.Gesture;
import ergopti.handwriting.Ink;
import java.util.ArrayList;
import java.util.List;

/** The page to write by hand in place of the keys: the paper, and the keys that no writing replaces around it. */
final class HandPage extends Page implements Paper.Host {

	/** What the page asks of the keyboard, whose keys it does the work of. */
	interface Host extends Page.Host {
		/** Reads this and writes it. */
		void wrote(Ink ink);
		/** The next word follows the last one without a space. */
		void joins();
		/** Does this once what was written before it is read: at once when nothing is. */
		void after(Runnable act);
		void value(String v);
		void enter();
		void back();
		void word();
		void nextKeyboard();
	}

	/** How long the next stroke is waited for, and the side of the keys. */
	static final String PAUSE = "handwritingPause",
		LEFT = "handwritingLeft",
		/** Whether a pen that touches the keys opens the page. */
		PEN = "handwritingPen";
	private static final int REPEAT_MS = Shared.Tuning.HANDWRITING_REPEAT_MS;
	private static final String[] SIGNS = { ",", "." },
		NAMES = { "Virgule", "Point" };

	final Paper paper;
	private final Host host;
	private final Handler clock = new Handler(Looper.getMainLooper());
	private final int pause;
	private final Runnable reads = new Runnable() {
		public void run() {
			if (paper.wet()) host.wrote(paper.take());
		}
	};

	HandPage(Context c, final Host host, Palette colors, int width) {
		super(c, colors, width);
		this.host = host;
		SharedPreferences p = Store.prefs(c);
		pause = p.getInt(PAUSE, Shared.Defaults.HANDWRITING_PAUSE);
		boolean left = p.getBoolean(LEFT, Shared.Defaults.HANDWRITING_LEFT);
		LinearLayout top = row(),
			low = row(),
			side = new LinearLayout(c);
		side.setOrientation(VERTICAL);
		apart(side, gap);
		paper = new Paper(c, colors, colors.edged(colors.key, round, dp), Shared.Texts.HANDWRITING_HINT, this);
		add(top, paper, new LayoutParams(0, -1, 1), left);
		add(top, side, new LayoutParams(-2, -1), left);
		addView(top, new LayoutParams(-1, 0, 1));
		tall(side, erases());
		tall(
			side,
			picture(
				Icons.ENTER,
				"Entrée",
				new OnClickListener() {
					public void onClick(View v) {
						enters();
					}
				}
			)
		);
		add(low, letters(host), null, left);
		add(
			low,
			picture(
				Icons.WORLD,
				KeyboardView.TOOL_NAMES[KeyboardView.KEYBOARDS_TOOL],
				new OnClickListener() {
					public void onClick(View v) {
						host.nextKeyboard();
					}
				}
			),
			null,
			left
		);
		Picture space = picture(Icons.SPACE, "Espace", types(" "));
		add(low, space, new LayoutParams(0, (int) (TOUCH * dp), 1), left);
		for (int i = 0; i < SIGNS.length; i++) add(low, button(SIGNS[i], NAMES[i], types(SIGNS[i])), null, left);
		addView(low, new LayoutParams(-1, (int) (TOUCH * dp)));
	}

	/** Adds to a row, from the other end for a left hand, so that it does not cover the keys while it writes. */
	private static void add(LinearLayout row, View v, LayoutParams p, boolean left) {
		if (p != null) v.setLayoutParams(p);
		row.addView(v, left ? 0 : row.getChildCount());
	}

	private void tall(LinearLayout column, Picture p) {
		column.addView(p, new LayoutParams(p.getLayoutParams().width, 0, 1));
	}

	private OnClickListener types(final String s) {
		return new OnClickListener() {
			public void onClick(View v) {
				reads.run();
				writes(s);
			}
		};
	}

	/** Backspace: the ink that no one read yet first, then the text, again and again while it is held. */
	private Picture erases() {
		final Picture p = picture(
			Icons.BACK,
			"Effacer",
			new OnClickListener() {
				public void onClick(View v) {
					erase();
				}
			}
		);
		p.setOnLongClickListener(
			new OnLongClickListener() {
				public boolean onLongClick(final View v) {
					new Runnable() {
						public void run() {
							if (!v.isPressed() || HandPage.this.getParent() == null) return;
							erase();
							clock.postDelayed(this, REPEAT_MS);
						}
					}.run();
					return true;
				}
			}
		);
		return p;
	}

	private void erase() {
		if (paper.wet()) {
			drops();
		} else host.after(
			new Runnable() {
				public void run() {
					host.back();
				}
			}
		);
	}

	private void writes(final String s) {
		host.after(
			new Runnable() {
				public void run() {
					host.value(s);
				}
			}
		);
	}

	private void enters() {
		reads.run();
		host.after(
			new Runnable() {
				public void run() {
					host.enter();
				}
			}
		);
	}

	@Override
	public void begins() {
		clock.removeCallbacks(reads);
	}

	@Override
	public void ends() {
		clock.removeCallbacks(reads);
		if (paper.wet()) clock.postDelayed(reads, pause);
	}

	@Override
	public void asks(final Gesture g) {
		if (g == Gesture.ENTER) enters();
		else if (g == Gesture.SPACE) writes(" ");
		else host.after(
			new Runnable() {
				public void run() {
					if (g == Gesture.JOIN) host.joins();
					else host.word();
				}
			}
		);
	}

	/** What a pen did before the paper had its place, and where it touched. */
	private final List<MotionEvent> early = new ArrayList<MotionEvent>();
	private View from;

	/** A pen that touched the keys goes on here, from the place of the keys to that of the paper. */
	void follows(MotionEvent e, View from) {
		this.from = from;
		early.add(MotionEvent.obtain(e));
		if (paper.isLaidOut()) follow();
	}

	@Override
	protected void onLayout(boolean changed, int l, int t, int r, int b) {
		super.onLayout(changed, l, t, r, b);
		follow();
	}

	private void follow() {
		if (early.isEmpty()) return;
		int[] a = new int[2],
			b = new int[2];
		from.getLocationInWindow(a);
		paper.getLocationInWindow(b);
		for (MotionEvent e : early) {
			e.offsetLocation(a[0] - b[0], a[1] - b[1]);
			paper.dispatchTouchEvent(e);
			e.recycle();
		}
		early.clear();
	}

	/** What is written is for no one any more. */
	void drops() {
		clock.removeCallbacks(reads);
		paper.dry();
	}

	/** What is written is read before the page leaves. */
	void leaves() {
		clock.removeCallbacks(reads);
		reads.run();
	}

	@Override
	int height() {
		throw new IllegalStateException("no key writes in this page");
	}

	@Override
	void entered() {
		throw new IllegalStateException("no key writes in this page");
	}
}

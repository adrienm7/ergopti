package keyboard;

import android.content.DialogInterface;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.view.ViewGroup;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;

/**
 * A list whose rows a finger puts in order by their handle. Who does not drag presses the handle, which then offers the
 * same moves by name, and a screen reader has them as actions of the row.
 */
final class Sorted extends LinearLayout {

	interface Host {
		/** A row goes from one place to another; the list is drawn again after it. */
		void moved(int from, int to);
	}

	private static final String[] MOVES = { "Monter", "Descendre", "Mettre en premier", "Mettre en dernier" };
	/** How close to the edge of the page a held row makes it scroll, and by how much each time, in dp. */
	private static final int EDGE = 56,
		STEP = 8,
		STEP_MS = 16;
	/** The numbers of the moves for a screen reader: any that neither Android nor the resources of the application use. */
	private static final int ACTIONS = 0x7e020000;
	private final Ui ui;
	private final Host host;

	Sorted(Ui ui, Host host) {
		super(ui.a);
		this.ui = ui;
		this.host = host;
		setOrientation(VERTICAL);
		setDividerDrawable(ui.rule());
		setShowDividers(SHOW_DIVIDER_MIDDLE);
		// A row that is carried passes over the others.
		setClipChildren(false);
	}

	/** Gives the last row added its handle. */
	void handle(LinearLayout row, final String name) {
		Handle h = new Handle(row, name);
		row.addView(h, 0, new LayoutParams(ui.px(Ui.TARGET), ui.px(Ui.TARGET)));
		row.setPadding(0, row.getPaddingTop(), row.getPaddingRight(), row.getPaddingBottom());
	}

	private int place(int move, int at) {
		int last = getChildCount() - 1;
		int to = move == 0 ? at - 1 : move == 1 ? at + 1 : move == 2 ? 0 : last;
		return Math.max(0, Math.min(last, to));
	}

	private void go(int at, int to) {
		if (at != to) host.moved(at, to);
	}

	private final class Handle extends FrameLayout {

		private final LinearLayout row;
		private final String name;
		private float from, shift;
		private int scrolled, to;
		private boolean carried;
		private ScrollView page;

		Handle(LinearLayout row, final String name) {
			super(ui.a);
			this.row = row;
			this.name = name;
			addView(new Ui.Picture(ui.a, Icons.HANDLE, ui.dim, ui.px(22)), new LayoutParams(-2, -2, Gravity.CENTER));
			setContentDescription("Déplacer « " + name + " »");
			ui.press(this, 0, ui.px(Ui.TARGET / 2));
			setOnClickListener(
				new Act() {
					void run() {
						choose();
					}
				}
			);
			setAccessibilityDelegate(
				new View.AccessibilityDelegate() {
					@Override
					public void onInitializeAccessibilityNodeInfo(View v, AccessibilityNodeInfo n) {
						super.onInitializeAccessibilityNodeInfo(v, n);
						n.setClassName(android.widget.Button.class.getName());
						for (int i = 0; i < 2; i++) if (place(i, at()) != at()) n.addAction(
							new AccessibilityNodeInfo.AccessibilityAction(action(i), MOVES[i])
						);
					}

					@Override
					public boolean performAccessibilityAction(View v, int what, android.os.Bundle b) {
						for (int i = 0; i < 2; i++) if (what == action(i)) {
							go(at(), place(i, at()));
							return true;
						}
						return super.performAccessibilityAction(v, what, b);
					}
				}
			);
		}

		private int action(int move) {
			return ACTIONS + move;
		}

		private int at() {
			return Sorted.this.indexOfChild(row);
		}

		/** The moves by name, for who presses the handle rather than drag it. */
		private void choose() {
			new android.app.AlertDialog.Builder(ui.a)
				.setTitle(name)
				.setItems(
					MOVES,
					new DialogInterface.OnClickListener() {
						public void onClick(DialogInterface d, int i) {
							go(at(), place(i, at()));
						}
					}
				)
				.setNegativeButton("Fermer", null)
				.show();
		}

		@Override
		public boolean performClick() {
			return super.performClick();
		}

		@Override
		public boolean onTouchEvent(MotionEvent e) {
			switch (e.getActionMasked()) {
				case MotionEvent.ACTION_DOWN:
					from = e.getRawY();
					page = page();
					scrolled = page == null ? 0 : page.getScrollY();
					to = at();
					carried = false;
					setPressed(true);
					getParent().requestDisallowInterceptTouchEvent(true);
					break;
				case MotionEvent.ACTION_MOVE:
					shift = e.getRawY() - from;
					if (!carried && Math.abs(shift) > ViewConfiguration.get(getContext()).getScaledTouchSlop()) {
						carried = true;
						setPressed(false);
						row.setTranslationZ(ui.px(8));
						row.setBackgroundColor(ui.card);
						post(scroll);
					}
					if (carried) carry();
					break;
				case MotionEvent.ACTION_UP:
					setPressed(false);
					if (carried) drop(true);
					else performClick();
					break;
				case MotionEvent.ACTION_CANCEL:
					setPressed(false);
					if (carried) drop(false);
					break;
				default:
					break;
			}
			return true;
		}

		/** The finger leaves the row, which takes its new place unless Android took the gesture away. */
		private void drop(boolean kept) {
			carried = false;
			int at = at();
			rest();
			if (kept) go(at, to);
		}

		/** Every row in its own place again. */
		private void rest() {
			for (int i = 0; i < Sorted.this.getChildCount(); i++) Sorted.this.getChildAt(i).setTranslationY(0);
			row.setTranslationZ(0);
			row.setBackground(null);
		}

		/** Puts the row under the finger, and parts the others where it would land. */
		private void carry() {
			float by = shift + (page == null ? 0 : page.getScrollY() - scrolled);
			int at = at();
			ViewGroup all = Sorted.this;
			by = Math.max(-row.getTop(), Math.min(all.getHeight() - row.getBottom(), by));
			row.setTranslationY(by);
			float middle = row.getTop() + row.getHeight() / 2f + by;
			to = at;
			for (int i = 0; i < all.getChildCount(); i++) {
				View o = all.getChildAt(i);
				if (i == at) continue;
				float center = o.getTop() + o.getHeight() / 2f;
				boolean up = i < at && middle <= center,
					down = i > at && middle >= center;
				if (up) to = Math.min(to, i);
				if (down) to = Math.max(to, i);
				o.setTranslationY(up ? row.getHeight() : down ? -row.getHeight() : 0);
			}
		}

		private ScrollView page() {
			for (Object v = Sorted.this.getParent(); v instanceof View; v = ((View) v).getParent()) if (
				v instanceof ScrollView
			) return (ScrollView) v;
			return null;
		}

		/** Follows a row carried to the edge of the page. */
		private final Runnable scroll = new Runnable() {
			public void run() {
				if (!carried || page == null) return;
				int[] top = new int[2];
				page.getLocationOnScreen(top);
				float y = from + shift - top[1];
				int by = y < ui.px(EDGE) ? -ui.px(STEP) : y > page.getHeight() - ui.px(EDGE) ? ui.px(STEP) : 0;
				if (by != 0) {
					page.scrollBy(0, by);
					carry();
				}
				postDelayed(this, STEP_MS);
			}
		};
	}
}

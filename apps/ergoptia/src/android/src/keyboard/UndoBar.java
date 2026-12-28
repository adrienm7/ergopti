package keyboard;

import android.view.Gravity;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.ArrayList;
import java.util.List;

/**
 * What was just done to the user's words or settings, and the button that takes it back. It stays until the user closes
 * it: a bar that leaves by itself is gone before a slow reader reaches it. Each press takes back one more change.
 */
final class UndoBar extends LinearLayout {

	/** The changes that can be taken back in a row. */
	private static final int MOST = 20;

	private static final class Change {

		final String said;
		final Act back;

		Change(String said, Act back) {
			this.said = said;
			this.back = back;
		}
	}

	private final List<Change> done = new ArrayList<Change>();
	private final TextView said;

	UndoBar(final Ui ui) {
		super(ui.a);
		setGravity(Gravity.CENTER_VERTICAL);
		setPadding(ui.px(16), 0, ui.px(4), 0);
		setBackground(Ui.shape(ui.soft, ui.px(14)));
		said = ui.text("", 15, ui.ink, false);
		said.setPadding(0, ui.px(10), 0, ui.px(10));
		said.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
		addView(said, new LayoutParams(0, -2, 1));
		TextView back = ui.text("Annuler", 15, ui.hot, true);
		back.setGravity(Gravity.CENTER);
		back.setMinHeight(ui.px(Ui.TARGET));
		back.setPadding(ui.px(14), 0, ui.px(14), 0);
		ui.press(back, 0, ui.px(12));
		Ui.tap(
			back,
			new Act() {
				void run() {
					back();
				}
			}
		);
		addView(back, new LayoutParams(-2, -2));
		FrameLayout close = new FrameLayout(ui.a);
		close.addView(
			new Ui.Picture(ui.a, Icons.CROSS, ui.dim, ui.px(20)),
			new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER)
		);
		close.setContentDescription("Fermer ce message");
		ui.press(close, 0, ui.px(Ui.TARGET / 2));
		Ui.tap(
			close,
			new Act() {
				void run() {
					clear();
				}
			}
		);
		addView(close, new LayoutParams(ui.px(Ui.TARGET), ui.px(Ui.TARGET)));
		clear();
	}

	/** Says what was done, and keeps how to take it back. */
	void offer(String what, Act back) {
		if (done.size() == MOST) done.remove(0);
		done.add(new Change(what, back));
		show();
	}

	/** Takes back the last change. */
	private void back() {
		done.remove(done.size() - 1).back.run();
		show();
	}

	void clear() {
		done.clear();
		show();
	}

	private void show() {
		setVisibility(done.isEmpty() ? GONE : VISIBLE);
		if (!done.isEmpty()) said.setText(done.get(done.size() - 1).said);
	}
}

package keyboard;

import android.view.Gravity;
import android.widget.LinearLayout;
import android.widget.TextView;

/** The keys to try a vibration and a sound on, in the settings. */
final class FeelRows {

	private static final Feel.Touch[] TOUCHES = {
		Feel.Touch.LETTER,
		Feel.Touch.SPACE,
		Feel.Touch.BACK,
		Feel.Touch.ENTER,
		Feel.Touch.HOLD,
	};
	private static final String[] NAMES = { "Lettre", "Espace", "Effacer", "Entrée", "Long" },
		SAID = { "une lettre", "Espace", "Effacer", "Entrée", "un appui long" };
	private static final int GAP = 10,
		BETWEEN = 6,
		ROUND = 12;
	private static final float SIZE = 14.5f;

	private FeelRows() {}

	/** A row of keys that do what theirs does, and what this device cannot do. */
	static void tries(Ui ui, final Feel feel) {
		if (!Feel.vibrates(ui.a)) ui.note("Cet appareil ne vibre pas.");
		LinearLayout l = new LinearLayout(ui.a);
		l.setPadding(0, ui.px(GAP), 0, ui.px(GAP));
		for (int i = 0; i < TOUCHES.length; i++) {
			final Feel.Touch t = TOUCHES[i];
			TextView b = ui.text(NAMES[i], SIZE, ui.hot, true);
			b.setGravity(Gravity.CENTER);
			b.setSingleLine();
			// After the line above, which forgets it.
			b.setMinHeight(ui.px(Ui.TARGET));
			b.setContentDescription("Essayer : " + SAID[i]);
			ui.press(b, ui.soft, ui.px(ROUND));
			Ui.tap(
				b,
				new Act() {
					@Override
					void run() {
						feel.tried(t);
					}
				}
			);
			// Each as wide as its word asks, so that the longest is never cut.
			LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(-2, -2, 1);
			if (i > 0) p.setMarginStart(ui.px(BETWEEN));
			l.addView(b, p);
		}
		ui.put(l);
	}
}

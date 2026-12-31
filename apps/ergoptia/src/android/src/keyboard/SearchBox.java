package keyboard;

import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.List;

/** The field of the menu that looks in every page, and what it found, in the place of the menu. */
final class SearchBox {

	interface Host {
		/** Reads the lines of one page; false once there is none left. */
		boolean read(Finder into, int page);

		String title(int page);

		String icon(int page);

		void open(Finder.Line l);

		/** The search begins or ends: the menu leaves its place or takes it again. */
		void searching(boolean on);
	}

	private final Ui ui;
	private final Host host;
	private final EditText field;
	private final LinearLayout found;
	private Finder finder;
	private int next;

	/** Puts the field, then the place of what is found, in the column that was begun. */
	SearchBox(Ui ui, Host host) {
		this.ui = ui;
		this.host = host;
		FrameLayout around = new FrameLayout(ui.a);
		LinearLayout column = ui.column(),
			inside = new LinearLayout(ui.a);
		inside.setOrientation(LinearLayout.VERTICAL);
		ui.into(inside);
		field = ui.field(Shared.Texts.FINDER_SEARCH, false);
		ui.into(column);
		field.setBackground(Ui.shape(ui.card, ui.px(18)));
		field.setPadding(ui.px(48), ui.px(12), ui.px(Ui.TARGET), ui.px(12));
		field.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		field.setImeOptions(EditorInfo.IME_ACTION_SEARCH | EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
		around.addView(inside);
		FrameLayout.LayoutParams p = new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER_VERTICAL | Gravity.START);
		p.leftMargin = ui.px(15);
		around.addView(new Ui.Picture(ui.a, Icons.SEARCH, ui.dim, ui.px(20)), p);
		final FrameLayout clear = new FrameLayout(ui.a);
		clear.addView(
			new Ui.Picture(ui.a, Icons.CROSS, ui.dim, ui.px(20)),
			new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER)
		);
		clear.setContentDescription("Effacer la recherche");
		clear.setVisibility(View.GONE);
		ui.press(clear, 0, ui.px(Ui.TARGET / 2));
		Ui.tap(
			clear,
			new Act() {
				void run() {
					clear();
				}
			}
		);
		p = new FrameLayout.LayoutParams(ui.px(Ui.TARGET), ui.px(Ui.TARGET), Gravity.CENTER_VERTICAL | Gravity.END);
		around.addView(clear, p);
		ui.put(around);
		found = new LinearLayout(ui.a);
		found.setOrientation(LinearLayout.VERTICAL);
		ui.put(found);
		field.setOnFocusChangeListener(
			new View.OnFocusChangeListener() {
				public void onFocusChange(View v, boolean on) {
					if (on) read();
				}
			}
		);
		field.addTextChangedListener(
			new Dialogues.Typed() {
				void typed(String s) {
					clear.setVisibility(s.isEmpty() ? View.GONE : View.VISIBLE);
					SearchBox.this.host.searching(on());
					read();
					show();
				}
			}
		);
	}

	/** Whether something is being looked for. */
	boolean on() {
		return field.length() > 0;
	}

	void clear() {
		field.setText("");
	}

	/** The settings changed, and with them what the pages show: they are read again when the next search begins. */
	void forget() {
		finder = null;
	}

	/** Reads the pages one at a time, between two frames: all at once they would hold the first letters. */
	private void read() {
		if (finder != null) return;
		final Finder now = (finder = new Finder());
		next = 0;
		field.post(
			new Runnable() {
				public void run() {
					if (finder != now) return;
					if (host.read(now, next++)) field.post(this);
					show();
				}
			}
		);
	}

	private void show() {
		found.removeAllViews();
		if (!on() || finder == null) return;
		LinearLayout column = ui.column();
		ui.into(found);
		List<Finder.Line> l = finder.find(field.getText().toString());
		boolean exact = !l.isEmpty();
		// Never an empty page: the nearest lines say at least how the settings name things.
		if (!exact) l = finder.maybe(field.getText().toString(), Shared.Tuning.FINDER_MAYBE);
		TextView count = ui.note(
			!exact
				? l.isEmpty()
					? Shared.Texts.FINDER_NONE
					: Shared.Texts.FINDER_MAYBE
				: l.size() == 1
					? "1 réglage"
					: (l.size() == Finder.MOST ? "Les " : "") + l.size() + " réglages"
		);
		count.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
		if (!l.isEmpty()) {
			LinearLayout card = new LinearLayout(ui.a);
			card.setOrientation(LinearLayout.VERTICAL);
			card.setBackground(Ui.shape(ui.card, ui.px(18)));
			card.setClipToOutline(true);
			card.setDividerDrawable(ui.rule());
			card.setShowDividers(LinearLayout.SHOW_DIVIDER_MIDDLE);
			ui.put(card);
			ui.into(card);
			for (final Finder.Line x : l) {
				if (switched(x)) continue;
				ui.entry(
					host.icon(x.page),
					x.name,
					where(x),
					false,
					new Act() {
						void run() {
							host.open(x);
						}
					}
				);
			}
		}
		ui.into(column);
	}

	private String where(Finder.Line x) {
		String page = host.title(x.page);
		if (x.nth == Finder.WHOLE) return x.help;
		if (!x.behind.isEmpty()) return page + " › selon «\u00a0" + x.behind + "\u00a0»";
		return page + (x.section.isEmpty() || x.section.equals(x.name) ? "" : " › " + x.section);
	}

	/** Draws a switch that can be changed right here, with the way to its page beside it; false for any other line. */
	private boolean switched(final Finder.Line x) {
		if (!x.isSwitch || !x.behind.isEmpty() || !(ConfigFile.usual(x.key) instanceof Boolean)) return false;
		LinearLayout row = (LinearLayout) ui
			.toggle(x.name, where(x), x.key, (Boolean) ConfigFile.usual(x.key), null)
			.getParent();
		row.setPadding(ui.px(16), row.getPaddingTop(), ui.px(4), row.getPaddingBottom());
		FrameLayout open = new FrameLayout(ui.a);
		open.addView(
			new Ui.Picture(ui.a, Icons.NEXT, ui.dim, ui.px(20)),
			new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER)
		);
		open.setContentDescription(Shared.Texts.FINDER_OPEN.replace("{page}", host.title(x.page)));
		ui.press(open, 0, ui.px(Ui.TARGET / 2));
		Ui.tap(
			open,
			new Act() {
				void run() {
					host.open(x);
				}
			}
		);
		row.addView(open, new LinearLayout.LayoutParams(ui.px(Ui.TARGET), ui.px(Ui.TARGET)));
		return true;
	}
}

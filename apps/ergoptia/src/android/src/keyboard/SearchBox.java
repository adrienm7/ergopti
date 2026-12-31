package keyboard;

import android.content.Context;
import android.graphics.Typeface;
import android.text.InputType;
import android.text.Spannable;
import android.text.SpannableString;
import android.text.style.StyleSpan;
import android.text.style.UnderlineSpan;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.IOException;
import java.util.List;
import java.util.Map;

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
					else prepare(now);
				}
			}
		);
	}

	/** What prepares the search, off the screen's thread: a fifth of a second and more on an old phone. */
	Thread work;

	private void prepare(final Finder now) {
		final Map<Character, String> near = Finder.near(Store.layout(ui.a));
		work = new Thread("settings search") {
			@Override
			public void run() {
				now.prepare(names(ui.a), near);
				field.post(
					new Runnable() {
						public void run() {
							if (finder == now) show();
						}
					}
				);
			}
		};
		work.start();
	}

	/** What the settings are called, a file the application carries: without it the build is broken, and says so. */
	static String names(Context c) {
		try {
			return new String(Store.bytes(c, Finder.CALLED), "UTF-8");
		} catch (IOException e) {
			throw new IllegalStateException(Finder.CALLED, e);
		}
	}

	private void show() {
		found.removeAllViews();
		if (!on() || finder == null || !finder.ready()) return;
		LinearLayout column = ui.column();
		ui.into(found);
		List<Finder.Found> l = finder.find(field.getText().toString());
		int sure = 0;
		for (Finder.Found f : l) if (f.sure) sure++;
		TextView count = ui.note(
			l.isEmpty()
				? Shared.Texts.FINDER_NONE
				: sure == 0
					? Shared.Texts.FINDER_UNSURE
					: sure == 1
						? "1 réglage"
						: (sure == Finder.MOST ? "Les " : "") + sure + " réglages"
		);
		count.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
		card(l.subList(0, sure));
		if (sure > 0 && sure < l.size()) ui.note(Shared.Texts.FINDER_MAYBE);
		card(l.subList(sure, l.size()));
		ui.into(column);
	}

	private void card(List<Finder.Found> l) {
		if (l.isEmpty()) return;
		LinearLayout column = ui.column(),
			card = new LinearLayout(ui.a);
		card.setOrientation(LinearLayout.VERTICAL);
		card.setBackground(Ui.shape(ui.card, ui.px(18)));
		card.setClipToOutline(true);
		card.setDividerDrawable(ui.rule());
		card.setShowDividers(LinearLayout.SHOW_DIVIDER_MIDDLE);
		ui.put(card);
		ui.into(card);
		for (Finder.Found f : l) {
			final Finder.Line x = f.line;
			ui.entry(
				host.icon(x.page),
				marked(x.name, f.marks),
				x.behind.isEmpty()
					? host.title(x.page) + (x.section.isEmpty() || x.section.equals(x.name) ? "" : " › " + x.section)
					: host.title(x.page) + " › selon « " + x.behind + " »",
				false,
				new Act() {
					void run() {
						host.open(x);
					}
				}
			);
		}
		ui.into(column);
	}

	/** A name whose parts that answer are bold and underlined: a color alone would not be seen by all. */
	private static CharSequence marked(String name, List<int[]> marks) {
		SpannableString s = new SpannableString(name);
		for (int[] m : marks) {
			s.setSpan(new StyleSpan(Typeface.BOLD), m[0], m[1], Spannable.SPAN_EXCLUSIVE_EXCLUSIVE);
			s.setSpan(new UnderlineSpan(), m[0], m[1], Spannable.SPAN_EXCLUSIVE_EXCLUSIVE);
		}
		return s;
	}
}

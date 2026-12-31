package keyboard;

import android.content.Context;
import android.view.Gravity;
import android.view.View;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;
import ergopti.hotstrings.Exchange;
import ergopti.hotstrings.Triggers;
import java.util.List;

/** Adds a hotstring over the keys, which write in it: no application opens, and the text of the field stays. */
final class OwnForm extends Page {

	interface Host extends Page.Host {
		/** Keeps the hotstring, in the place of those it replaces, and closes the form. */
		void keep(Exchange.Entry added, List<Exchange.Entry> replaced);
	}

	/** Under this height of the screen, in dp, the two fields share one row. */
	private static final int LOW = 480;
	/** What the text to write shows of itself, in dp: two lines. */
	private static final int TEXT = 72;
	private static final Triggers ADVICE = new Triggers(
		Hotstrings.ENDS,
		Shared.Tuning.PROPOSALS_SHORTEST,
		Shared.Tuning.PROPOSALS_LONGEST,
		Shared.Tuning.PROPOSALS_MOST,
		Shared.Tuning.PROPOSALS_WORDS
	);

	private final Host host;
	private final List<Exchange.Entry> all;
	private final PageInput trigger, output;
	private final Field name, text;
	private final TextView add, verdict;
	private final LinearLayout proposals;
	private final boolean low;
	/** The field the keys write in. */
	private PageInput live;

	/** @param from What the hotstring writes, or nothing yet. */
	OwnForm(Context c, final Host host, Palette colors, int width, List<Exchange.Entry> all, String from) {
		super(c, colors, width);
		this.host = host;
		this.all = all;
		low = getResources().getConfiguration().screenHeightDp < LOW;
		final Runnable changed = new Runnable() {
			public void run() {
				changed();
			}
		};
		trigger = new PageInput(this, changed);
		output = new PageInput(this, changed);
		name = field(trigger, low ? Shared.Texts.OWN_TRIGGER_SHORT : Shared.Texts.OWN_TRIGGER);
		text = field(output, Shared.Texts.OWN_OUTPUT);
		TextView star = button(
			Hotstrings.MAGIC,
			Shared.Texts.OWN_STAR,
			new OnClickListener() {
				public void onClick(View v) {
					write(trigger);
					trigger.commitText(Hotstrings.MAGIC, 1);
				}
			}
		);
		TextView cancel = button(
			"Annuler",
			Shared.Texts.OWN_CANCEL,
			new OnClickListener() {
				public void onClick(View v) {
					host.close();
				}
			}
		);
		add = button(
			"",
			"",
			new OnClickListener() {
				public void onClick(View v) {
					add();
				}
			}
		);
		verdict = new TextView(c);
		verdict.setTextSize(14);
		verdict.setSingleLine();
		verdict.setEllipsize(android.text.TextUtils.TruncateAt.END);
		verdict.setGravity(Gravity.CENTER_VERTICAL);
		verdict.setTextColor(colors.contrastOnBack());
		verdict.setAccessibilityLiveRegion(ACCESSIBILITY_LIVE_REGION_POLITE);
		proposals = row();
		HorizontalScrollView offered = new HorizontalScrollView(c);
		offered.setHorizontalScrollBarEnabled(false);
		offered.addView(proposals);
		LinearLayout top = row(),
			fields = low ? top : row(),
			said = row();
		top.addView(cancel);
		if (!low) top.addView(verdict, new LayoutParams(0, -1, 1));
		fields.addView(name, new LayoutParams(0, -1, 1));
		fields.addView(star);
		if (low) fields.addView(text, new LayoutParams(0, -1, 2));
		top.addView(add);
		int row = (int) (TOUCH * dp);
		addView(top, new LayoutParams(-1, row));
		if (low) {
			said.addView(offered, new LayoutParams(0, -1, 1));
			said.addView(verdict, new LayoutParams(0, -1, 1));
			addView(said, new LayoutParams(-1, row));
		} else {
			addView(fields, new LayoutParams(-1, row));
			addView(offered, new LayoutParams(-1, row));
			addView(text, new LayoutParams(-1, 0, 1));
		}
		output.set(from);
	}

	/** What the form starts with: what is selected, else the last word before the cursor, else what was copied. */
	static String first(String selected, String before, String copied) {
		if (!selected.trim().isEmpty()) return selected.trim();
		String word = word(before);
		return word.isEmpty() ? copied.trim() : word;
	}

	/** The last word of a text, without the signs around it. */
	private static String word(String text) {
		int end = text.length();
		while (end > 0 && !Character.isLetterOrDigit(text.codePointBefore(end)))
			end -= Character.charCount(text.codePointBefore(end));
		int from = end;
		while (from > 0 && !Character.isWhitespace(text.charAt(from - 1))) from--;
		while (from < end && !Character.isLetterOrDigit(text.codePointAt(from)))
			from += Character.charCount(text.codePointAt(from));
		return text.substring(from, end);
	}

	private Field field(final PageInput input, String hint) {
		Field f = new Field(input, hint, null);
		Ui.tap(
			f,
			new OnClickListener() {
				public void onClick(View v) {
					write(input);
				}
			}
		);
		return f;
	}

	/** Lets the keys write where something is still missing: the text first when there is none. */
	void begin() {
		write(output.length() == 0 ? output : trigger);
	}

	private void write(PageInput in) {
		if (live == in) return;
		live = in;
		name.live(in == trigger);
		text.live(in == output);
		host.typing(in);
	}

	/** Whether the hotstrings write in the field in use: never in the abbreviation, which would be replaced as it is typed. */
	boolean expands() {
		return live == output;
	}

	/** The hotstring as it is now, or null while one of its two texts is missing. */
	private Exchange.Entry entry() {
		return new Exchange.Entry("", "").changed(trigger.toString(), output.toString(), false);
	}

	private void changed() {
		name.show();
		text.show();
		String typed = trigger.toString().trim();
		Triggers.Met met = ADVICE.met(new Exchange.Entry(typed, output.toString()), all);
		boolean taken = !met.taken.isEmpty();
		verdict.setText(verdict(typed, met));
		add.setText(taken ? Shared.Texts.OWN_REPLACE_ONE : Shared.Texts.OWN_ADD_ONE);
		add.setContentDescription(taken ? Shared.Texts.OWN_REPLACE_ONE : Shared.Texts.OWN_ADD);
		propose();
	}

	private static String verdict(String typed, Triggers.Met met) {
		if (typed.isEmpty()) return "";
		if (!met.taken.isEmpty()) return Shared.Texts.OWN_TAKEN.replace("{text}", Selected.one(met.taken.get(0).output));
		if (!met.shorter.isEmpty()) return Shared.Texts.OWN_SHORTER.replace("{trigger}", met.shorter.get(0).trigger);
		if (!met.longer.isEmpty()) return Shared.Texts.OWN_LONGER.replace("{trigger}", met.longer.get(0).trigger);
		return Shared.Texts.OWN_FREE;
	}

	/** The short abbreviations nobody uses yet, each written by one tap. */
	private void propose() {
		proposals.removeAllViews();
		for (final Triggers.Proposal p : ADVICE.proposals(output.toString(), Hotstrings.MAGIC, all)) {
			if (!p.isFree) continue;
			proposals.addView(
				button(
					p.trigger,
					Shared.Texts.OWN_PROPOSED.replace("{trigger}", p.trigger),
					new OnClickListener() {
						public void onClick(View v) {
							write(trigger);
							trigger.set(p.trigger);
						}
					}
				)
			);
		}
	}

	private void add() {
		Exchange.Entry e = entry();
		if (e != null) host.keep(e, ADVICE.met(e, all).taken);
		else {
			verdict.setText(Shared.Texts.OWN_NEEDS_BOTH);
			live = null;
			write(trigger.toString().trim().isEmpty() ? trigger : output);
		}
	}

	@Override
	int height() {
		return gap + line(TOUCH) * (low ? 2 : 3) + (low ? 0 : line(TEXT));
	}

	/** Enter goes from the abbreviation to the text, where it begins a line. */
	@Override
	void entered() {
		if (live == trigger) write(output);
		else output.commitText("\n", 1);
	}
}

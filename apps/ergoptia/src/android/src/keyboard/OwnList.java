package keyboard;

import android.content.Context;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

/** The keyboards of the user in the place of the keys: a touch changes to one, and two buttons lead to what changes them. */
final class OwnList extends Page {

	interface Host extends Page.Host {
		void changes(OwnKeyboards.One k);
		/** The list of every layout, for the keyboard in use. */
		void every();
		void settings();
	}

	OwnList(Context c, final Host host, Palette colors, int width, OwnKeyboards all, String now) {
		super(c, colors, width);
		LinearLayout top = row();
		top.addView(letters(host));
		TextView title = new TextView(c);
		title.setText(Shared.Texts.KEYBOARDS_MINE);
		title.setTextSize(16);
		title.setTextColor(colors.contrastOnBack());
		if (android.os.Build.VERSION.SDK_INT >= 28) title.setAccessibilityHeading(true);
		top.addView(title, new LayoutParams(0, -2, 1));
		top.addView(
			picture(
				Icons.KEYS,
				Shared.Texts.KEYBOARDS_EVERY,
				new OnClickListener() {
					public void onClick(View v) {
						host.every();
					}
				}
			)
		);
		top.addView(
			picture(
				Icons.SETTINGS,
				Shared.Texts.KEYBOARDS_SETTINGS,
				new OnClickListener() {
					public void onClick(View v) {
						host.settings();
					}
				}
			)
		);
		addView(top, new LayoutParams(-1, (int) (TOUCH * dp)));
		LinearLayout lines = new LinearLayout(c);
		lines.setOrientation(VERTICAL);
		apart(lines, gap);
		for (final OwnKeyboards.One k : all.all) {
			boolean on = k.id.equals(now);
			TextView t = button(
				InUse.title(c, k),
				on ? Shared.Texts.KEYBOARDS_USED_SAID.replace("{keyboard}", InUse.said(c, k)) : InUse.said(c, k),
				new OnClickListener() {
					public void onClick(View v) {
						host.changes(k);
					}
				}
			);
			if (on) {
				int fill = colors.chosen(colors.special);
				t.setBackground(colors.edged(fill, round, dp));
				t.setTextColor(colors.chosenInk(colors.special));
			}
			t.setSelected(on);
			lines.addView(t, new LayoutParams(-1, (int) (TOUCH * dp)));
		}
		ScrollView s = new ScrollView(c);
		s.addView(lines);
		addView(s, new LayoutParams(-1, 0, 1));
	}

	/** Nothing is written in it. */
	@Override
	int height() {
		return 0;
	}

	@Override
	void entered() {}
}

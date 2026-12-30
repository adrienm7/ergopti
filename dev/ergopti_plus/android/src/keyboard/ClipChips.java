package keyboard;

import android.content.Context;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.InsetDrawable;
import android.view.Gravity;
import android.view.View;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.List;

/** The filters of the copied texts as buttons in a row: the days, the hours of one day, the applications. */
final class ClipChips extends HorizontalScrollView {

	interface Host {
		/** A filter has changed. */
		void filtered();
		/** The user wants another day. */
		void pickDay();
	}

	private static final int WEEK = 7;
	private final LinearLayout row;
	private final Palette colors;
	private final ClipApps apps;
	private final ClipFilter filter;
	private final Host host;
	private final float dp;

	/** Drawn lower than a finger needs: it also takes what is between it and its neighbors. */
	static final int HIGH = 40;
	private final int gap;

	ClipChips(Context c, Palette colors, ClipApps apps, ClipFilter filter, int gap, Host host) {
		super(c);
		this.colors = colors;
		this.apps = apps;
		this.filter = filter;
		this.host = host;
		this.gap = gap;
		dp = getResources().getDisplayMetrics().density;
		setHorizontalScrollBarEnabled(false);
		row = new LinearLayout(c);
		Page.apart(row, gap);
		addView(row);
	}

	/** The filters these texts can answer. */
	void show(List<Clips.Clip> all, List<String> groups) {
		row.removeAllViews();
		for (final String g : groups)
			chip(
				g,
				null,
				g.equals(filter.group),
				new OnClickListener() {
					public void onClick(View v) {
						filter.group = v.isSelected() ? null : g;
						host.filtered();
					}
				}
			);
		days("Aujourd’hui", 0, 1);
		days("Hier", 1, 1);
		days("7 jours", WEEK - 1, WEEK);
		boolean other = filter.oneDay() && !filter.asks(0, 1) && !filter.asks(1, 1);
		chip(
			other ? ClipTimes.day(filter.from) : "Date…",
			null,
			other,
			new OnClickListener() {
				public void onClick(View v) {
					if (v.isSelected()) {
						filter.everyDay();
						host.filtered();
					} else host.pickDay();
				}
			}
		);
		if (filter.oneDay()) hours(filter.hours(all));
		for (final Clips.Clip k : ClipFilter.apps(all))
			chip(
				k.label,
				apps.icon(k.app, (int) (18 * dp)),
				k.app.equals(filter.app),
				new OnClickListener() {
					public void onClick(View v) {
						filter.app = v.isSelected() ? null : k.app;
						host.filtered();
					}
				}
			);
	}

	private void days(String name, final int ago, final int count) {
		chip(
			name,
			null,
			filter.asks(ago, count),
			new OnClickListener() {
				public void onClick(View v) {
					if (v.isSelected()) filter.everyDay();
					else filter.days(ago, count);
					host.filtered();
				}
			}
		);
	}

	private void hours(List<Integer> hours) {
		for (final int h : hours)
			chip(
				h + " h",
				null,
				h == filter.hour,
				new OnClickListener() {
					public void onClick(View v) {
						filter.hour = v.isSelected() ? ClipFilter.ALL : h;
						host.filtered();
					}
				}
			);
	}

	private void chip(String name, Drawable icon, boolean on, OnClickListener tap) {
		TextView t = new TextView(getContext());
		int fill = on ? colors.chosen(colors.special) : colors.special,
			over = (int) (((Page.TOUCH - HIGH) / 2) * dp);
		t.setText(name);
		t.setTextSize(14);
		t.setMaxLines(1);
		t.setMaxWidth((int) (180 * dp));
		t.setEllipsize(android.text.TextUtils.TruncateAt.END);
		t.setGravity(Gravity.CENTER);
		t.setTextColor(on ? colors.chosenInk(colors.special) : Palette.readable(colors.ink, fill, Palette.TEXT));
		t.setBackground(new InsetDrawable(colors.edged(fill, Page.round(getContext()), dp), 0, over, 0, over));
		t.setPadding(gap, 0, gap, 0);
		t.setMinWidth((int) (Page.TOUCH * dp));
		t.setCompoundDrawablePadding((int) (6 * dp));
		t.setCompoundDrawablesRelative(icon, null, null, null);
		t.setSelected(on);
		Ui.tap(t, tap);
		row.addView(t, new LinearLayout.LayoutParams(-2, -1));
	}
}

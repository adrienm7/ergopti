package keyboard;

import android.content.Context;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.BaseAdapter;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ListView;
import android.widget.TextView;
import java.text.DateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;

/** The page of copied texts: a tap pastes, the buttons keep or remove one. */
final class ClipPage extends LinearLayout {

	interface Host {
		void paste(String t);
		void close();
	}

	private final List<Clips.Clip> shown = new ArrayList<Clips.Clip>();
	private final Clips clips;
	private final BaseAdapter rows;

	ClipPage(final Context c, final Clips clips, final Host host, Palette colors) {
		this(c, clips, host, colors, colors.contrastOnBack());
	}

	private ClipPage(final Context c, final Clips clips, final Host host, Palette colors, final int ink) {
		super(c);
		this.clips = clips;
		this.colors = colors;
		setOrientation(VERTICAL);
		setBackgroundColor(colors.back);
		setClickable(true);
		final float dp = getResources().getDisplayMetrics().density;
		LinearLayout top = new LinearLayout(c);
		addView(top);
		top.addView(
			button(
				"abc",
				new OnClickListener() {
					public void onClick(View v) {
						host.close();
					}
				}
			)
		);
		TextView t = new TextView(c);
		t.setText("Presse-papiers");
		t.setTextSize(16);
		t.setTextColor(ink);
		t.setGravity(Gravity.CENTER);
		top.addView(t, new LayoutParams(0, -1, 1));
		top.addView(
			button(
				"Tout effacer",
				new OnClickListener() {
					public void onClick(View v) {
						clips.clear();
						fill();
					}
				}
			)
		);
		rows = new BaseAdapter() {
			@Override
			public int getCount() {
				return Math.max(1, shown.size());
			}

			@Override
			public Object getItem(int i) {
				return i;
			}

			@Override
			public long getItemId(int i) {
				return i;
			}

			@Override
			public boolean isEnabled(int i) {
				return !shown.isEmpty();
			}

			@Override
			public View getView(int i, View old, ViewGroup g) {
				LinearLayout l = new LinearLayout(c);
				l.setGravity(Gravity.CENTER_VERTICAL);
				int x = (int) (16 * dp);
				l.setPadding(x, (int) (4 * dp), 0, (int) (4 * dp));
				TextView a = new TextView(c);
				a.setTextSize(16);
				a.setTextColor(ink);
				a.setMaxLines(3);
				a.setEllipsize(android.text.TextUtils.TruncateAt.END);
				l.addView(a, new LayoutParams(0, -2, 1));
				if (shown.isEmpty()) {
					a.setText("Rien de copié pour l’instant.");
					a.setMinHeight((int) (60 * dp));
					return l;
				}
				final Clips.Clip k = shown.get(i);
				a.setText(
					k.text.trim() +
						"\n" +
						DateFormat.getDateTimeInstance(DateFormat.SHORT, DateFormat.SHORT, java.util.Locale.FRANCE).format(
							new Date(k.at)
						)
				);
				Button p = button(
					k.pinned ? "★" : "☆",
					new OnClickListener() {
						public void onClick(View v) {
							k.pinned = !k.pinned;
							clips.save();
							fill();
						}
					}
				);
				p.setContentDescription(k.pinned ? "Ne plus garder" : "Garder");
				l.addView(p);
				Button d = button(
					"✕",
					new OnClickListener() {
						public void onClick(View v) {
							clips.all.remove(k);
							clips.used();
							clips.save();
							fill();
						}
					}
				);
				d.setContentDescription("Supprimer");
				l.addView(d);
				l.setDescendantFocusability(FOCUS_BLOCK_DESCENDANTS);
				return l;
			}

			private Button button(String s, OnClickListener l) {
				return ClipPage.this.button(s, l);
			}
		};
		ListView l = new ListView(c);
		l.setAdapter(rows);
		addView(l, new LayoutParams(-1, 0, 1));
		fill();
		l.setOnItemClickListener(
			new android.widget.AdapterView.OnItemClickListener() {
				public void onItemClick(android.widget.AdapterView<?> p, View v, int i, long id) {
					clips.used();
					host.paste(shown.get(i).text);
				}
			}
		);
	}

	private final Palette colors;

	private Button button(String s, OnClickListener l) {
		Button b = new Button(getContext());
		float dp = getResources().getDisplayMetrics().density;
		b.setBackground(Ui.shape(colors.special, 10 * dp));
		b.setTextColor(Palette.readable(colors.ink, colors.special, Palette.TEXT));
		b.setStateListAnimator(null);
		LayoutParams p = new LayoutParams(-2, (int) (44 * dp));
		p.setMargins((int) (4 * dp), (int) (4 * dp), (int) (4 * dp), (int) (4 * dp));
		b.setLayoutParams(p);
		b.setPadding((int) (14 * dp), 0, (int) (14 * dp), 0);
		b.setText(s);
		b.setAllCaps(false);
		b.setTextSize(16);
		b.setMinWidth(0);
		b.setMinimumWidth((int) (52 * getResources().getDisplayMetrics().density));
		b.setOnClickListener(l);
		return b;
	}

	private void fill() {
		shown.clear();
		for (Clips.Clip k : clips.all) if (k.pinned) shown.add(k);
		for (Clips.Clip k : clips.all) if (!k.pinned) shown.add(k);
		rows.notifyDataSetChanged();
	}
}

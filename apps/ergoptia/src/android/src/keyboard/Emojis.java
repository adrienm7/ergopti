package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Paint;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.AdapterView;
import android.widget.BaseAdapter;
import android.widget.GridView;
import android.widget.HorizontalScrollView;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.IOException;
import java.util.ArrayList;
import java.util.List;

/** The page of emojis: the last ones used, then one tab per group. */
final class Emojis extends LinearLayout {

	interface Host {
		void emoji(String e);
		void close();
		void erase();
	}

	private final List<String> shown = new ArrayList<String>();
	private final float dp;
	private final int ink;
	private final BaseAdapter adapter;
	private final GridView grid;

	Emojis(final Context c, final Host host, int back, int ink) {
		super(c);
		setOrientation(VERTICAL);
		setBackgroundColor(back);
		setClickable(true);
		this.ink = ink;
		dp = getResources().getDisplayMetrics().density;
		LinearLayout tabs = new LinearLayout(c);
		HorizontalScrollView s = new HorizontalScrollView(c);
		s.addView(tabs);
		s.setHorizontalScrollBarEnabled(false);
		addView(s);
		grid = new GridView(c);
		grid.setNumColumns(GridView.AUTO_FIT);
		grid.setColumnWidth((int) (46 * dp));
		addView(grid, new LayoutParams(-1, 0, 1));
		adapter = new BaseAdapter() {
			@Override
			public int getCount() {
				return shown.size();
			}

			@Override
			public Object getItem(int i) {
				return shown.get(i);
			}

			@Override
			public long getItemId(int i) {
				return i;
			}

			@Override
			public View getView(int i, View v, ViewGroup g) {
				TextView t = v == null ? cell("", 27) : (TextView) v;
				t.setText(shown.get(i));
				return t;
			}
		};
		grid.setAdapter(adapter);
		grid.setOnItemClickListener(
			new AdapterView.OnItemClickListener() {
				public void onItemClick(AdapterView<?> p, View v, int i, long id) {
					String e = shown.get(i);
					recent(e);
					host.emoji(e);
				}
			}
		);
		tab(
			tabs,
			"abc",
			new OnClickListener() {
				public void onClick(View v) {
					host.close();
				}
			}
		);
		tab(
			tabs,
			"🕘",
			new OnClickListener() {
				public void onClick(View v) {
					show(last());
				}
			}
		);
		Paint p = new Paint();
		List<String> first = null;
		try {
			for (String line : Store.asset(c, "emoji.txt").split("\n")) {
				String[] f = line.split("\t");
				final List<String> l = new ArrayList<String>();
				for (String e : f[1].split(" ")) if (p.hasGlyph(e)) l.add(e);
				if (first == null) first = l;
				tab(
					tabs,
					f[0],
					new OnClickListener() {
						public void onClick(View v) {
							show(l);
						}
					}
				);
			}
		} catch (IOException e) {
			throw new IllegalStateException("emoji", e);
		}
		tab(
			tabs,
			"⌫",
			new OnClickListener() {
				public void onClick(View v) {
					host.erase();
				}
			}
		);
		show(last().size() > 7 ? last() : first);
	}

	private TextView cell(String s, int size) {
		TextView t = new TextView(getContext());
		t.setText(s);
		t.setTextSize(size);
		t.setTextColor(ink);
		t.setGravity(Gravity.CENTER);
		t.setMinHeight((int) (46 * dp));
		return t;
	}

	private void tab(LinearLayout tabs, String s, OnClickListener l) {
		TextView t = cell(s, s.length() > 2 && s.charAt(0) < 128 ? 16 : 22);
		t.setMinWidth((int) (50 * dp));
		t.setOnClickListener(l);
		tabs.addView(t);
	}

	private void show(List<String> l) {
		shown.clear();
		shown.addAll(l);
		adapter.notifyDataSetChanged();
		grid.setSelection(0);
	}

	private List<String> last() {
		List<String> l = new ArrayList<String>();
		for (String e : Store.prefs(getContext()).getString("lastEmoji", "").split(" ")) if (!e.isEmpty()) l.add(e);
		return l;
	}

	private void recent(String e) {
		List<String> l = last();
		l.remove(e);
		l.add(0, e);
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < l.size() && i < 48; i++) b.append(l.get(i)).append(' ');
		SharedPreferences.Editor d = Store.prefs(getContext()).edit();
		d.putString("lastEmoji", b.toString().trim()).apply();
	}
}

package keyboard;

import android.content.Context;
import android.content.res.Configuration;
import android.view.View;
import android.view.ViewGroup;
import android.widget.BaseAdapter;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.util.List;
import java.util.Locale;

/** One line per layout: its name, its language and where it comes from. */
final class Rows extends BaseAdapter {
    private final Context c; private final List<Store.Item> items; private final String current; private final float dp; private final boolean night;
    Rows(Context c, List<Store.Item> items, String current, boolean night) { this.c = c; this.items = items; this.current = current; dp = c.getResources().getDisplayMetrics().density; this.night = night; }
    static boolean night(Context c) { return (c.getResources().getConfiguration().uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES; }
    static String language(String code) { return new Locale(code).getDisplayLanguage(Locale.FRENCH); }
    @Override public int getCount() { return items.size(); }
    @Override public Object getItem(int i) { return items.get(i); }
    @Override public long getItemId(int i) { return i; }
    @Override public View getView(int i, View v, ViewGroup g) {
        LinearLayout l = (LinearLayout) v;
        if (l == null) {
            l = new LinearLayout(c); l.setOrientation(LinearLayout.VERTICAL); int x = (int) (18 * dp), y = (int) (9 * dp); l.setPadding(x, y, x, y);
            TextView a = new TextView(c), b = new TextView(c); a.setTextSize(17); b.setTextSize(13); l.addView(a); l.addView(b);
        }
        Store.Item t = items.get(i); TextView a = (TextView) l.getChildAt(0), b = (TextView) l.getChildAt(1); boolean on = t.id.equals(current);
        a.setText((on ? "✓ " : "") + t.name); a.setTextColor(on ? (night ? 0xffff9c82 : 0xffb63312) : night ? 0xfff0f1f3 : 0xff17191c);
        b.setText(language(t.lang) + " · " + t.source); b.setTextColor(night ? 0xffb9bec5 : 0xff565d67);
        return l;
    }
}

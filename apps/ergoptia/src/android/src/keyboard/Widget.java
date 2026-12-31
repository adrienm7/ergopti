package keyboard;

import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.os.Bundle;
import android.widget.Toast;
import java.util.Arrays;

/** What Android tells of the widgets of one kind, and what a touch on one asks. */
public class Widget extends AppWidgetProvider {

	/** The widget of a receiver, which bears its name; the one of the touches has none. */
	private String widget() {
		return getClass().getSimpleName();
	}

	@Override
	public void onUpdate(Context c, AppWidgetManager m, int[] ids) {
		Widgets.added(c, widget(), ids);
		Figures f = Figures.of(c, System.currentTimeMillis());
		for (int id : ids) Widgets.draw(c, id, Widgets.choice(c, id, widget()), f);
	}

	@Override
	public void onAppWidgetOptionsChanged(Context c, AppWidgetManager m, int id, Bundle b) {
		Widgets.draw(c, id, Widgets.choice(c, id, widget()), Figures.of(c, System.currentTimeMillis()));
	}

	@Override
	public void onDeleted(Context c, int[] ids) {
		Widgets.gone(c, ids);
	}

	@Override
	public void onReceive(Context c, Intent i) {
		String action = i.getAction(),
			with = i.getStringExtra(Widgets.WITH);
		if (Widgets.COPY.equals(action)) {
			((ClipboardManager) c.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(
				ClipData.newPlainText("", with)
			);
			// Android 13 and later say it themselves.
			if (Build.VERSION.SDK_INT < 33) Toast.makeText(c, Say.of(c).get("state.copied"), Toast.LENGTH_SHORT).show();
		} else if (Widgets.THEME.equals(action)) {
			java.util.List<String> all = Arrays.asList(Shared.Widgets.THEMES);
			String next = with.isEmpty() ? all.get((all.indexOf(Palette.theme(Store.prefs(c))) + 1) % all.size()) : with;
			Store.prefs(c).edit().putString("theme", next).apply();
			Widgets.draw(c);
		} else if (Widgets.LAYOUT.equals(action)) {
			Store.choose(c, with);
			Widgets.draw(c);
		} else if (Widgets.DAY.equals(action)) {
			Widgets.draw(c);
			Widgets.tomorrow(c);
		} else if (Intent.ACTION_LOCALE_CHANGED.equals(action)) Widgets.draw(c);
		else super.onReceive(c, i);
	}
}

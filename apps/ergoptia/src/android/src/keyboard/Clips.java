package keyboard;

import android.content.ClipData;
import android.content.ClipDescription;
import android.content.ClipboardManager;
import android.content.Context;
import android.os.SystemClock;
import android.util.Log;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.OutputStreamWriter;
import java.io.Writer;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONException;

/** The texts copied, kept in the app's private folder for as long as the user chose. Android marks passwords; those are skipped. */
final class Clips implements ClipboardManager.OnPrimaryClipChangedListener {

	static final class Clip {

		String text;
		long at;
		boolean pinned;
	}

	private static final int FRESH_MS = 60000,
		LONGEST = 100000;
	private static final String SENSITIVE = "android.content.extra.IS_SENSITIVE";
	private static final long DAY = 86400000L;
	/** Days kept; 0 keeps everything, -1 keeps nothing. */
	static final int[] DAYS = { -1, 1, 7, 30, 365, 0 };
	static final String[] NAMES = { "Désactivé", "1 jour", "1 semaine", "1 mois", "1 an", "Sans limite" };
	static final int MONTH = 30;
	final List<Clip> all = new ArrayList<Clip>();
	private long fresh = -FRESH_MS;
	private final ClipboardManager m;
	private final Context c;

	Clips(Context c) {
		this.c = c;
		load();
		m = (ClipboardManager) c.getSystemService(Context.CLIPBOARD_SERVICE);
		m.addPrimaryClipChangedListener(this);
	}

	void stop() {
		m.removePrimaryClipChangedListener(this);
	}

	static int days(Context c) {
		return Store.prefs(c).getInt("clipDays", MONTH);
	}

	static File file(Context c) {
		return new File(c.getFilesDir(), "presse-papiers.json");
	}

	private void load() {
		all.clear();
		if (days(c) < 0 || !file(c).exists()) return;
		try {
			JSONArray a = new JSONArray(Store.text(file(c)));
			for (int i = 0; i < a.length(); i++) {
				JSONArray x = a.getJSONArray(i);
				Clip k = new Clip();
				k.at = x.getLong(0);
				k.pinned = x.getInt(1) == 1;
				k.text = x.getString(2);
				all.add(k);
			}
		} catch (IOException e) {
			Log.w("Clavier", "clipboard history", e);
		} catch (JSONException e) {
			Log.w("Clavier", "clipboard history", e);
		}
		trim();
	}

	/** Forgets what is older than the user's limit, pinned texts aside. */
	void trim() {
		int d = days(c);
		if (d == 0) return;
		long now = System.currentTimeMillis();
		for (int i = all.size() - 1; i >= 0; i--) if (
			d < 0 || (!all.get(i).pinned && now - all.get(i).at > d * DAY)
		) all.remove(i);
	}

	void save() {
		trim();
		if (days(c) < 0) {
			file(c).delete();
			return;
		}
		JSONArray a = new JSONArray();
		for (Clip k : all)
			a.put(
				new JSONArray()
					.put(k.at)
					.put(k.pinned ? 1 : 0)
					.put(k.text)
			);
		File part = new File(c.getFilesDir(), "presse-papiers.part");
		try {
			Writer w = new OutputStreamWriter(new FileOutputStream(part), "UTF-8");
			try {
				w.write(a.toString());
			} finally {
				w.close();
			}
			if (!part.renameTo(file(c))) Log.w("Clavier", "clipboard history not saved");
		} catch (IOException e) {
			Log.w("Clavier", "clipboard history", e);
		}
	}

	void clear() {
		for (int i = all.size() - 1; i >= 0; i--) if (!all.get(i).pinned) all.remove(i);
		used();
		save();
	}

	@Override
	public void onPrimaryClipChanged() {
		ClipData d;
		try {
			d = m.getPrimaryClip();
		} catch (SecurityException e) {
			return;
		}
		if (d == null || d.getItemCount() == 0) return;
		ClipDescription s = d.getDescription();
		if (s != null && s.getExtras() != null && s.getExtras().getBoolean(SENSITIVE)) return;
		CharSequence t = d.getItemAt(0).getText();
		if (t != null) add(t.toString());
	}

	void add(String t) {
		if (days(c) < 0 || t.trim().isEmpty() || t.length() > LONGEST) return;
		Clip k = new Clip();
		k.text = t;
		k.at = System.currentTimeMillis();
		for (int i = 0; i < all.size(); i++) if (all.get(i).text.equals(t)) {
			k.pinned = all.remove(i).pinned;
			break;
		}
		all.add(0, k);
		fresh = SystemClock.uptimeMillis();
		save();
	}

	/** The text copied in the last minute and not pasted from the bar yet. */
	String fresh() {
		return !all.isEmpty() && SystemClock.uptimeMillis() - fresh < FRESH_MS ? all.get(0).text : null;
	}

	void used() {
		fresh = -FRESH_MS;
	}
}

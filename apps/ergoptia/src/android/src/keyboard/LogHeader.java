package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import android.os.Build;
import android.util.DisplayMetrics;
import android.util.JsonWriter;
import java.io.IOException;
import java.util.Map;
import java.util.TreeMap;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** The first line of a file of logs: what it comes from, for who reads it far from the phone. */
final class LogHeader {

	private LogHeader() {}

	static LogLine of(final Context c) {
		return new LogLine("header") {
			void fields(JsonWriter j) throws IOException {
				DisplayMetrics m = c.getResources().getDisplayMetrics();
				j.name("format").value(Shared.Tuning.LOGS_FORMAT);
				j.name("made").value(Logger.stamp(System.currentTimeMillis()));
				j.name("system").value("android").name("release").value(Build.VERSION.RELEASE);
				j.name("version").value(Starts.version(c));
				j.name("device").value(Build.MANUFACTURER + " " + Build.MODEL);
				j.name("screen").beginArray().value(m.widthPixels).value(m.heightPixels).value(m.densityDpi).endArray();
				j.name("settings").beginObject();
				SharedPages.read(c);
				for (Map.Entry<String, Object> e : changed(Store.prefs(c)).entrySet()) {
					j.name(e.getKey());
					if (e.getValue() instanceof Boolean) j.value((Boolean) e.getValue());
					else if (e.getValue() instanceof Number) j.value((Number) e.getValue());
					else j.value((String) e.getValue());
				}
				j.endObject();
			}
		};
	}

	/**
	 * The settings the user changed, among those the shared pages declare: a switch, a slider, or one of the choices of a
	 * list. Whatever else is stored may hold words or names, and stays.
	 */
	static Map<String, Object> changed(SharedPreferences p) {
		Map<String, Object> l = new TreeMap<String, Object>();
		for (Map.Entry<String, ?> e : p.getAll().entrySet())
			try {
				JSONObject row = SharedPages.row(e.getKey());
				if (row != null && row.has("default") && !same(row, e.getValue()) && known(row, e.getValue())) l.put(
					e.getKey(),
					e.getValue()
				);
			} catch (JSONException x) {
				throw new IllegalStateException("setting " + e.getKey(), x);
			}
		return l;
	}

	private static boolean same(JSONObject row, Object value) throws JSONException {
		return row.get("default").equals(value);
	}

	private static boolean known(JSONObject row, Object value) throws JSONException {
		if (!row.getString("type").equals("choice")) return !(value instanceof String);
		JSONArray l = row.getJSONArray("choices");
		for (int i = 0; i < l.length(); i++) if (l.getJSONObject(i).get("id").equals(value)) return true;
		return false;
	}
}

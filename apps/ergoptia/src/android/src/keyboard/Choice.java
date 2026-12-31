package keyboard;

import org.json.JSONException;
import org.json.JSONObject;

/** What the user chose for one widget of the home screen; the defaults of widgets.json until then. */
final class Choice {

	private static final String WIDGET = "widget",
		MADE = "made";
	/** The widget, « speed_day ». */
	final String widget;
	int period = Shared.Widgets.DEFAULTS_PERIOD,
		goal = Shared.Widgets.DEFAULTS_GOAL,
		transparency = Shared.Widgets.DEFAULTS_TRANSPARENCY;
	String metric = Shared.Widgets.DEFAULTS_METRIC,
		streak = Shared.Widgets.DEFAULTS_STREAK,
		layer = Shared.Widgets.DEFAULTS_LAYER,
		emojis = Shared.Widgets.DEFAULTS_EMOJIS,
		color = Shared.Widgets.DEFAULTS_COLOR;
	/** Which of the composed widgets it shows, for the one that shows them. */
	String made = "";

	Choice(String widget) {
		this.widget = widget;
	}

	/** The values a choice may take, as they are stored. */
	static String[] values(String option) {
		if (option.equals("period")) return texts(Shared.Widgets.OPTIONS_PERIOD);
		if (option.equals("goal")) return texts(Shared.Widgets.OPTIONS_GOAL);
		if (option.equals("transparency")) return texts(Shared.Widgets.OPTIONS_TRANSPARENCY);
		if (option.equals("metric")) return Shared.Widgets.OPTIONS_METRIC;
		if (option.equals("streak")) return Shared.Widgets.OPTIONS_STREAK;
		if (option.equals("layer")) return Shared.Widgets.OPTIONS_LAYER;
		if (option.equals("emojis")) return Shared.Widgets.OPTIONS_EMOJIS;
		if (option.equals("color")) return Shared.Widgets.OPTIONS_COLOR;
		throw new IllegalArgumentException("option " + option);
	}

	private static String[] texts(int[] v) {
		String[] s = new String[v.length];
		for (int i = 0; i < v.length; i++) s[i] = Integer.toString(v[i]);
		return s;
	}

	String get(String option) {
		if (option.equals("period")) return Integer.toString(period);
		if (option.equals("goal")) return Integer.toString(goal);
		if (option.equals("transparency")) return Integer.toString(transparency);
		if (option.equals("metric")) return metric;
		if (option.equals("streak")) return streak;
		if (option.equals("layer")) return layer;
		if (option.equals("emojis")) return emojis;
		if (option.equals("color")) return color;
		throw new IllegalArgumentException("option " + option);
	}

	Choice set(String option, String v) {
		if (java.util.Arrays.asList(values(option)).indexOf(v) < 0) throw new IllegalArgumentException(option + " " + v);
		if (option.equals("period")) period = Integer.parseInt(v);
		else if (option.equals("goal")) goal = Integer.parseInt(v);
		else if (option.equals("transparency")) transparency = Integer.parseInt(v);
		else if (option.equals("metric")) metric = v;
		else if (option.equals("streak")) streak = v;
		else if (option.equals("layer")) layer = v;
		else if (option.equals("emojis")) emojis = v;
		else color = v;
		return this;
	}

	/** Every choice of this widget: its own, then those all of them have. */
	String[] options() {
		// A composed one says its colors itself.
		if (widget.equals(Composed.WIDGET)) return new String[0];
		String[] own = Shared.Widgets.WIDGETS_OPTIONS[Widgets.index(widget)],
			all = java.util.Arrays.copyOf(own, own.length + 2);
		all[own.length] = "color";
		all[own.length + 1] = "transparency";
		return all;
	}

	String write() {
		try {
			JSONObject o = new JSONObject().put(WIDGET, widget).put(MADE, made);
			for (String option : options()) o.put(option, get(option));
			return o.toString();
		} catch (JSONException e) {
			throw new IllegalStateException(widget, e);
		}
	}

	/** What was stored; a choice a later version dropped takes its default. */
	static Choice read(String s) {
		try {
			JSONObject o = new JSONObject(s);
			Choice c = new Choice(o.getString(WIDGET));
			c.made = o.optString(MADE);
			for (String option : c.options()) {
				String v = o.optString(option);
				if (java.util.Arrays.asList(values(option)).contains(v)) c.set(option, v);
			}
			return c;
		} catch (JSONException e) {
			throw new IllegalArgumentException("widget " + s, e);
		}
	}
}

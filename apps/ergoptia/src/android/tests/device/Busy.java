package probe;

import android.content.Context;
import android.content.SharedPreferences;
import java.text.SimpleDateFormat;
import java.util.Calendar;
import java.util.Locale;

/** What months of typing leave in the keyboard, always the same, so that the pictures of the widgets compare. */
final class Busy {

	private static final int DAYS = 120,
		HOURS = 24;

	private Busy() {}

	/** A day or an hour as the keyboard keeps it: keys, erased, time, produced, replaced, then what each help saved. */
	private static String line(int keys, int speed) {
		long time = Math.round((keys / 5.0 / speed) * 60000);
		return (
			keys +
			"," +
			keys / 35 +
			"," +
			time +
			"," +
			keys / 6 +
			"," +
			keys / 20 +
			"," +
			keys / 15 +
			"," +
			keys / 25 +
			"," +
			keys / 40
		);
	}

	/** Between 0 and 1, without chance. */
	private static double wave(int i) {
		return (Math.sin(i * 1.7) + Math.sin(i * .6) + 2) / 4;
	}

	static void write(Context c, String note) {
		SharedPreferences.Editor days = c.getSharedPreferences("typing", Context.MODE_PRIVATE).edit(),
			hours = c.getSharedPreferences("typingHours", Context.MODE_PRIVATE).edit(),
			widgets = c.getSharedPreferences("widgets", Context.MODE_PRIVATE).edit(),
			composed = c.getSharedPreferences("composed", Context.MODE_PRIVATE).edit();
		SimpleDateFormat date = new SimpleDateFormat("yyyy-MM-dd", Locale.ROOT);
		for (int i = 0; i < DAYS; i++) {
			Calendar day = Calendar.getInstance();
			day.add(Calendar.DAY_OF_YEAR, -i);
			String name = date.format(day.getTime());
			int speed = 52 - i / 12 + (int) (6 * wave(i));
			days.putString(name, line(1500 + (int) (3500 * wave(i)), speed));
			if (i >= 30) continue;
			StringBuilder all = new StringBuilder();
			for (int h = 7; h < HOURS; h++) all
				.append(h)
				.append(':')
				.append(line(60 + (int) (400 * wave(i + h)), speed - 5 + (int) (10 * wave(h))))
				.append(';');
			hours.putString(name, all.toString());
		}
		widgets.putString("note", note);
		widgets.putString("mine", "{\"widget\":\"mine\",\"made\":\"aaaaaaaa\"}");
		composed.putString(
			"aaaaaaaa",
			"{\"schema\":1,\"id\":\"aaaaaaaa\",\"name\":\"Mine\",\"title\":\"My day\",\"size\":\"4x4\",\"color\":\"teal\"," +
				"\"transparency\":0,\"parts\":[{\"kind\":\"figure\",\"metric\":\"speed\"},{\"kind\":\"figure\",\"metric\":\"words\"}," +
				"{\"kind\":\"text\",\"text\":\"Call the dentist\"},{\"kind\":\"button\",\"action\":\"stats\",\"label\":\"Figures\"}]}"
		);
		days.commit();
		hours.commit();
		widgets.commit();
		composed.commit();
	}
}

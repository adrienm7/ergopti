package keyboard;

import android.content.Context;
import android.content.res.Resources;
import android.icu.text.DateFormatSymbols;
import android.icu.text.DateTimePatternGenerator;
import android.icu.text.SimpleDateFormat;
import java.io.IOException;
import java.text.NumberFormat;
import java.util.Arrays;
import java.util.Date;
import java.util.GregorianCalendar;
import java.util.List;
import java.util.Locale;

/** The texts of the widgets in the language of the phone, English for one that has none, with its numbers and its dates. */
final class Say {

	/** What make-widgets.cjs writes: the languages, the names of the texts, then the texts of each language in that order. */
	private static final String FILE = "widgets",
		BLOCK = "\n\n",
		OTHER = "en";
	/** The names Java keeps for languages that changed theirs, and Norwegian, whose written form Android names. */
	private static final String[][] SAME = {
		{ "iw", "he" },
		{ "nb", "no" },
		{ "nn", "no" },
	};
	/** How long the name of a day is. */
	static final int WHOLE = DateFormatSymbols.WIDE,
		ABBREVIATED = DateFormatSymbols.ABBREVIATED,
		LETTER = DateFormatSymbols.NARROW;
	private static Say known;

	/** How the names of the widgets begin: the picker of the launcher reads those among the resources. */
	private static final String NAME = "name.";
	final Locale locale;
	private final Resources resources;
	private final String application;
	private final List<String> names;
	private final String[] texts;
	private final NumberFormat numbers;

	static Say of(Context c) {
		Locale l = c.getResources().getConfiguration().getLocales().get(0);
		if (known == null || !known.locale.equals(l)) known = new Say(c, l);
		return known;
	}

	Say(Context c, Locale l) {
		locale = l;
		numbers = NumberFormat.getIntegerInstance(l);
		String code = l.getLanguage();
		for (String[] same : SAME) if (code.equals(same[0])) code = same[1];
		resources = c.getApplicationContext().getResources();
		application = c.getPackageName();
		try {
			String[] blocks = Store.asset(c, FILE).split(BLOCK);
			List<String> languages = Arrays.asList(blocks[0].split("\n"));
			names = Arrays.asList(blocks[1].split("\n"));
			texts = blocks[2 + languages.indexOf(languages.contains(code) ? code : OTHER)].split("\n");
		} catch (IOException e) {
			throw new IllegalStateException("texts of the widgets", e);
		}
		if (texts.length != names.size()) throw new IllegalStateException(code + ": " + texts.length + " texts");
	}

	String get(String name) {
		int i = names.indexOf(name);
		if (i >= 0) return texts[i];
		if (!name.startsWith(NAME)) throw new IllegalArgumentException("text " + name);
		return resources.getString(
			resources.getIdentifier("widget_" + name.substring(NAME.length()), "string", application)
		);
	}

	/** A text that begins a line, for one that is otherwise inside a sentence. */
	String first(String name) {
		String s = get(name);
		return s.substring(0, 1).toUpperCase(locale) + s.substring(1);
	}

	/** A text with its values, each after its name. */
	String get(String name, String... values) {
		String s = get(name);
		for (int i = 0; i < values.length; i += 2) s = s.replace("{" + values[i] + "}", values[i + 1]);
		return s;
	}

	String number(int n) {
		return numbers.format(n);
	}

	String percent(int n) {
		return NumberFormat.getPercentInstance(locale).format(n / 100d);
	}

	/** A share of a thousand, with its tenth. */
	String permille(int n) {
		NumberFormat f = NumberFormat.getPercentInstance(locale);
		f.setMinimumFractionDigits(1);
		return f.format(n / 1000d);
	}

	/** A difference, with its sign. */
	String signed(int n, boolean percent) {
		String s = percent ? percent(Math.abs(n)) : number(Math.abs(n));
		return n == 0 ? s : (n > 0 ? "+" : "−") + s;
	}

	/** A day by its number since 1970, written as the country does. */
	String date(int day, String pattern) {
		int[] p = Figures.parts(day);
		return date(new GregorianCalendar(p[0], p[1] - 1, p[2]).getTime(), pattern);
	}

	/** An hour of the day, « 15 h » or « 3 PM ». */
	String hour(int hour) {
		Date d = new GregorianCalendar(2000, 0, 1, hour, 0).getTime();
		String s = date(d, "j");
		// Where the country writes the number alone, « 15 » would not be read as an hour.
		return s.length() > 2 ? s : date(d, "jmm");
	}

	private String date(Date d, String pattern) {
		return new SimpleDateFormat(DateTimePatternGenerator.getInstance(locale).getBestPattern(pattern), locale).format(d);
	}

	/** The name of a day of the week, by its column in the week of the country: whole, short, or its letter alone. */
	String weekday(int column, int weekStart, int width) {
		String s = new DateFormatSymbols(locale).getWeekdays(DateFormatSymbols.STANDALONE, width)[
			((column + weekStart) % 7) + 1
		];
		if (width == ABBREVIATED && s.endsWith(".")) s = s.substring(0, s.length() - 1);
		return s.substring(0, 1).toUpperCase(locale) + s.substring(1);
	}

	/** The name of a language in the language of the phone. */
	String language(String code) {
		String s = new Locale(code).getDisplayLanguage(locale);
		return s.isEmpty() ? code : s.substring(0, 1).toUpperCase(locale) + s.substring(1);
	}

	/** Whether it is read from the right. */
	boolean fromRight() {
		return android.text.TextUtils.getLayoutDirectionFromLocale(locale) == android.view.View.LAYOUT_DIRECTION_RTL;
	}
}

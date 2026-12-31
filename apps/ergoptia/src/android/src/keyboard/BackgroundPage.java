package keyboard;

import android.app.ActivityManager;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.os.Build;
import android.os.PowerManager;
import android.provider.Settings;
import java.text.DateFormat;
import java.time.LocalDate;
import java.time.format.DateTimeFormatter;
import java.time.format.FormatStyle;
import java.util.Arrays;
import java.util.Date;
import java.util.Locale;

/**
 * What the phone lets the keyboard do once it is closed, as it really is, and where to change it. Nothing here asks for
 * anything by itself: Android's own screens decide.
 */
final class BackgroundPage {

	private BackgroundPage() {}

	static void rows(final Ui ui) {
		ui.card(Shared.Texts.BACKGROUND_STATE);
		ui.note(Shared.Texts.BACKGROUND_ABOUT);
		state(
			ui,
			Shared.Texts.BACKGROUND_BATTERY,
			optimized(ui) ? Shared.Texts.BACKGROUND_SAVED : Shared.Texts.BACKGROUND_FREE
		);
		if (restricted(ui)) state(ui, Shared.Texts.BACKGROUND_ACTIVITY, Shared.Texts.BACKGROUND_FORBIDDEN);
		if (ScreenLog.allowed(ui.a)) {
			long last = ScreenLog.lastRead(ui.a);
			String lost = ScreenLog.lost(ui.a);
			state(
				ui,
				Shared.Texts.BACKGROUND_LAST_READ,
				last == 0
					? Shared.Texts.BACKGROUND_NEVER
					: DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT, Locale.FRENCH).format(new Date(last))
			);
			state(
				ui,
				Shared.Texts.BACKGROUND_LOST,
				lost == null
					? Shared.Texts.BACKGROUND_NONE_LOST
					: Shared.Texts.BACKGROUND_BEFORE.replace(
							"{day}",
							LocalDate.parse(lost).format(
								DateTimeFormatter.ofLocalizedDate(FormatStyle.LONG).withLocale(Locale.FRENCH)
							)
						)
			);
		}
		ui.button(
			Shared.Texts.BACKGROUND_OPEN,
			true,
			new Act() {
				void run() {
					open(ui);
				}
			}
		);
		ui.note(Shared.Texts.BACKGROUND_OPEN_HOW);
		maker(ui, Build.MANUFACTURER);
	}

	private static void state(Ui ui, String name, String value) {
		ui.row(name, "", ui.text(value, 15, ui.dim, false));
	}

	private static boolean optimized(Ui ui) {
		return !ui.a.getSystemService(PowerManager.class).isIgnoringBatteryOptimizations(ui.a.getPackageName());
	}

	/** The user, or the phone for them, forbade all work in the background. */
	private static boolean restricted(Ui ui) {
		return (
			Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
			ui.a.getSystemService(ActivityManager.class).isBackgroundRestricted()
		);
	}

	/** Android's list of what it saves the battery of: an exemption asked straight away is kept for other kinds of applications. */
	private static void open(Ui ui) {
		try {
			ui.a.startActivity(new Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS));
		} catch (ActivityNotFoundException e) {
			ui.a.startActivity(new Intent(Settings.ACTION_SETTINGS));
		}
	}

	/** The steps of the maker of this phone; nothing for one that adds none, or whose steps are not known. */
	static void maker(Ui ui, String brand) {
		int i = 0;
		while (i < Shared.Background.MAKERS_NAME.length && !made(i, brand)) i++;
		if (i == Shared.Background.MAKERS_NAME.length) return;
		ui.card(Shared.Background.MAKERS_NAME[i]);
		ui.note(Shared.Texts.BACKGROUND_MAKER);
		int n = 1;
		for (String step : Shared.Background.MAKERS_STEPS[i].split("\n")) ui.note(n++ + ". " + step);
		ui.note(Shared.Texts.BACKGROUND_SOURCE.replace("{source}", Shared.Background.MAKERS_SOURCE[i]));
	}

	private static boolean made(int i, String brand) {
		return Arrays.asList(Shared.Background.MAKERS_BRANDS[i].split("\n")).contains(brand.toLowerCase(Locale.ROOT));
	}
}

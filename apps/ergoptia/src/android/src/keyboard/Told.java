package keyboard;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.drawable.Icon;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.temporal.ChronoUnit;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Shows the notifications that Notices says are due. Android calls it at the hours the user chose, without waking the phone;
 * the keyboard does when it closes, for those that come as soon as they are true.
 */
public final class Told extends BroadcastReceiver {

	/** The day each kind last came, apart from the settings: a number of this phone alone. */
	static final String FILE = "told";
	private static final String SILENT = "silent",
		SOUND = "sound";
	private static final String DUE = "due",
		DISMISSED = "dismissed",
		STOP = "stop";
	/** The first number of a notification of these; the live speed has its own. */
	private static final int FIRST = 100; // system-api: the number of a notification, for Android

	/** The kinds the user turned on, with their hour and their days. */
	static Map<String, Notices.Choice> on(Context c) {
		SharedPreferences p = Store.prefs(c);
		Map<String, Notices.Choice> on = new HashMap<String, Notices.Choice>();
		for (int k = 0; k < Shared.Notices.KINDS_ID.length; k++) {
			String id = Shared.Notices.KINDS_ID[k];
			if (!Shared.Notices.KINDS_OFFERED[k] || !p.getBoolean(id, false)) continue;
			int hour = p.getInt(id + Notices.HOUR, Shared.Notices.KINDS_HOUR[k]);
			on.put(id, new Notices.Choice(hour, p.getString(id + Notices.DAYS, Shared.Notices.KINDS_DAYS[k])));
		}
		return on;
	}

	/** Has Android call when the next one may be due: without waking the phone, so it comes once the screen lights up. */
	static void arm(Context c) {
		AlarmManager alarms = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
		LocalDateTime next = Notices.next(on(c), LocalDateTime.now());
		if (next == null) alarms.cancel(broadcast(c, DUE));
		else alarms.set(
			AlarmManager.RTC,
			next.atZone(ZoneId.systemDefault()).toInstant().toEpochMilli(),
			broadcast(c, DUE)
		);
	}

	/** The keyboard closes: only what comes as soon as it is true is worth a look, and nothing is read without one. */
	static void closed(Context c) {
		SharedPreferences p = Store.prefs(c);
		for (int k = 0; k < Shared.Notices.KINDS_ID.length; k++) {
			if (!Shared.Notices.KINDS_OFFERED[k] || !Shared.Notices.KINDS_AT[k].equals("after")) continue;
			if (!p.getBoolean(Shared.Notices.KINDS_ID[k], false)) continue;
			look(c, false, null);
			return;
		}
	}

	/** Shows what is due now, then does what follows, on another thread. Called on the one that draws. */
	static void look(Context any, final boolean whole, final Runnable then) {
		final Context c = any.getApplicationContext();
		final Map<String, Notices.Choice> on = on(c);
		final LocalDateTime now = LocalDateTime.now().truncatedTo(ChronoUnit.MINUTES);
		final List<Map<String, Object>> facts = NoticeFacts.counted(c, on, now.toLocalDate());
		Clips.later(
			new Runnable() {
				public void run() {
					try {
						NoticeFacts.read(c, on, now.toLocalDate(), facts, whole);
						tell(c, facts, on, now);
					} finally {
						if (then != null) then.run();
					}
				}
			}
		);
	}

	private static void tell(
		Context c,
		List<Map<String, Object>> facts,
		Map<String, Notices.Choice> on,
		LocalDateTime now
	) {
		SharedPreferences told = c.getSharedPreferences(FILE, Context.MODE_PRIVATE);
		Map<String, LocalDate> sent = new HashMap<String, LocalDate>();
		for (Map.Entry<String, ?> e : told.getAll().entrySet())
			sent.put(e.getKey(), LocalDate.parse((String) e.getValue()));
		int most = Store.prefs(c).getInt("noticeMost", Shared.Defaults.NOTICE_MOST);
		for (Notices.Due d : Notices.plan(facts, on, sent, most, now)) {
			if (d.at.isAfter(now)) return;
			show(c, d);
			told.edit().putString(d.id(), now.toLocalDate().toString()).apply();
			NoticeFacts.told(c, d.id());
		}
	}

	private static void show(Context c, Notices.Due d) {
		boolean sound = Store.prefs(c).getBoolean("noticeSound", Shared.Defaults.NOTICE_SOUND);
		NotificationManager all = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
		all.createNotificationChannel(
			new NotificationChannel(
				sound ? SOUND : SILENT,
				sound ? Shared.Texts.NOTICES_CHANNEL_SOUND : Shared.Texts.NOTICES_CHANNEL_SILENT,
				sound ? NotificationManager.IMPORTANCE_DEFAULT : NotificationManager.IMPORTANCE_LOW
			)
		);
		Icon icon = Icon.createWithResource(c, R.drawable.notice);
		Notification locked = new Notification.Builder(c, sound ? SOUND : SILENT)
			.setSmallIcon(icon)
			.setContentTitle(d.title.replaceAll("\\d+", "…"))
			.build();
		all.notify(
			FIRST + d.kind,
			new Notification.Builder(c, sound ? SOUND : SILENT)
				.setSmallIcon(icon)
				.setContentTitle(d.title)
				.setContentText(d.text)
				.setStyle(new Notification.BigTextStyle().bigText(d.text))
				.setAutoCancel(true)
				// A locked screen shows no number.
				.setVisibility(Notification.VISIBILITY_PRIVATE)
				.setPublicVersion(locked)
				.setContentIntent(opens(c, Shared.Notices.KINDS_OPENS[d.kind], d.kind))
				.build()
		);
	}

	/** Forgets nothing and shows nothing more: for the live speed once the user swiped it away. */
	static PendingIntent dismissed(Context c) {
		return broadcast(c, DISMISSED);
	}

	/** Turns the live speed off. */
	static PendingIntent stop(Context c) {
		return broadcast(c, STOP);
	}

	/** Opens a page of the settings. */
	static PendingIntent page(Context c, int page) {
		return PendingIntent.getActivity(
			c,
			page,
			new Intent(c, Reglages.class).putExtra(Reglages.PAGE, page).setFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
			PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT
		);
	}

	/** Opens what a kind is about. */
	static PendingIntent opens(Context c, String what, int kind) {
		if (!what.equals("practice")) return page(c, page(what));
		return PendingIntent.getActivity(
			c,
			FIRST + kind,
			new Intent(c, Practice.class).setFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
			PendingIntent.FLAG_IMMUTABLE
		);
	}

	private static int page(String what) {
		if (what.equals("stats")) return Reglages.STATS;
		if (what.equals("suggestions")) return Reglages.SUGGESTIONS;
		if (what.equals("backup")) return Reglages.BACKUP;
		if (what.equals("words")) return Reglages.WORDS;
		if (what.equals("trick")) return Reglages.HOTSTRINGS;
		throw new IllegalArgumentException("page " + what);
	}

	private static PendingIntent broadcast(Context c, String what) {
		return PendingIntent.getBroadcast(
			c,
			0,
			new Intent(c, Told.class).setAction(what),
			PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT
		);
	}

	@Override
	public void onReceive(final Context c, Intent i) {
		String what = i.getAction();
		if (DISMISSED.equals(what)) StatusSpeed.gone();
		else if (STOP.equals(what)) Store.prefs(c).edit().putBoolean(StatusSpeed.ON, false).apply();
		else if (DUE.equals(what)) {
			arm(c);
			final PendingResult done = goAsync();
			look(
				c,
				true,
				new Runnable() {
					public void run() {
						if (done != null) done.finish();
					}
				}
			);
		}
	}
}

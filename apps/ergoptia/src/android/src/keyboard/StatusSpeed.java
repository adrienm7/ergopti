package keyboard;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.Rect;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.os.SystemClock;

/**
 * The speed at the top of the screen: an icon drawn from the number, and a silent notification with the curve of the last
 * minute. Android runs no service for it, and takes it away by itself should the keyboard be stopped meanwhile.
 */
final class StatusSpeed {

	static final String ON = "statusSpeed",
		CHIP = "statusChip";
	static final String CHANNEL = "live";
	static final int ID = 1; // system-api: the number of a notification, for Android
	/** What Android 16 reads to show a chip instead of an icon. */
	private static final String PROMOTED = "android.requestPromotedOngoing"; // system-api: Notification.EXTRA_REQUEST_PROMOTED_ONGOING
	/** The user swiped it away: it does not come back before the keyboard starts again. */
	static boolean dismissed;
	/** When it was last shown, and how long Android leaves it once nothing renews it. */
	private static long posted;
	private static final int STAYS = Shared.Tuning.LIVE_IDLE + Shared.Tuning.LIVE_EVERY;

	private final Context c;
	private final NotificationManager all;
	private final Bitmap icon, graph;
	private final Paint ink = new Paint(Paint.ANTI_ALIAS_FLAG);
	/** What a touch does, asked of Android once and not at every number. */
	private final PendingIntent opens, dismisses;
	private final Notification.Action stops;
	private boolean stands;

	StatusSpeed(Context c) {
		this.c = c;
		all = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
		int side = Math.round(Shared.Tuning.LIVE_ICON * c.getResources().getDisplayMetrics().density);
		icon = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888);
		graph = Bitmap.createBitmap(
			Shared.Tuning.LIVE_GRAPH_WIDTH,
			Shared.Tuning.LIVE_GRAPH_HEIGHT,
			Bitmap.Config.ARGB_8888
		);
		opens = Told.page(c, Reglages.STATS);
		dismisses = Told.dismissed(c);
		stops = new Notification.Action.Builder(null, Shared.Texts.NOTICES_STOP, Told.stop(c)).build();
		NotificationChannel channel = new NotificationChannel(
			CHANNEL,
			Shared.Texts.NOTICES_CHANNEL_LIVE,
			NotificationManager.IMPORTANCE_LOW
		);
		channel.setShowBadge(false);
		channel.setLockscreenVisibility(Notification.VISIBILITY_SECRET);
		all.createNotificationChannel(channel);
	}

	/** Shows a number and what came before it. */
	void show(int speed, int[] past) {
		if (dismissed) return;
		stands = true;
		posted = SystemClock.elapsedRealtime();
		boolean chip = Store.prefs(c).getBoolean(CHIP, Shared.Defaults.STATUS_CHIP);
		Notification.Builder b = new Notification.Builder(c, CHANNEL)
			.setSmallIcon(Icon.createWithBitmap(icon(speed)))
			.setContentTitle(said(Shared.Texts.NOTICES_SPEED, speed))
			.setLargeIcon(graph(past))
			.setCategory(Notification.CATEGORY_STATUS)
			.setVisibility(Notification.VISIBILITY_SECRET)
			.setOngoing(true)
			.setOnlyAlertOnce(true)
			.setShowWhen(false)
			.setLocalOnly(true)
			.setTimeoutAfter(STAYS)
			.setContentIntent(opens)
			.setDeleteIntent(dismisses)
			.addAction(stops);
		// An older Android reads neither.
		b.getExtras().putBoolean(PROMOTED, chip);
		if (chip && Build.VERSION.SDK_INT >= 36) chip(b, String.valueOf(speed));
		all.notify(ID, b.build());
	}

	/** Android says it is gone without us: by the hand of the user, unless its time was up. */
	static void gone() {
		if (posted > 0 && SystemClock.elapsedRealtime() - posted < STAYS) dismissed = true;
	}

	/** Takes it away; nothing is asked of Android when nothing stands. */
	void hide() {
		if (stands) all.cancel(ID);
		stands = false;
	}

	static String said(String text, int speed) {
		return text.replace("{speed}", String.valueOf(speed));
	}

	/** The number as an icon: Android keeps its shape alone and gives it the color of the bar. */
	Bitmap icon(int speed) {
		String text = String.valueOf(speed);
		int side = icon.getWidth();
		icon.eraseColor(0);
		ink.setStyle(Paint.Style.FILL);
		ink.setColor(Shared.Tuning.LIVE_INK);
		ink.setFakeBoldText(true);
		ink.setTextSize(side);
		Rect r = new Rect();
		ink.getTextBounds(text, 0, text.length(), r);
		ink.setTextSize((side * side) / (float) Math.max(r.width(), r.height()));
		ink.getTextBounds(text, 0, text.length(), r);
		new Canvas(icon).drawText(text, side / 2f - r.exactCenterX(), side / 2f - r.exactCenterY(), ink);
		return icon;
	}

	/** The curve of the computers: its height means the same speed from one moment to the next. */
	private Bitmap graph(int[] past) {
		graph.eraseColor(Shared.Tuning.LIVE_COLOR);
		int w = graph.getWidth(),
			h = graph.getHeight();
		Path line = new Path();
		for (int i = 0; i < past.length; i++) {
			float x = w - ((past.length - 1 - i) * w) / (float) (Shared.Tuning.LIVE_SAMPLES - 1),
				y = h - (Math.min(past[i], Shared.Tuning.LIVE_TOP) * h) / (float) Shared.Tuning.LIVE_TOP;
			if (i == 0) line.moveTo(x, y);
			else line.lineTo(x, y);
		}
		ink.setStyle(Paint.Style.STROKE);
		ink.setStrokeWidth(h / (float) Shared.Tuning.LIVE_LINE);
		ink.setColor(Shared.Tuning.LIVE_INK);
		new Canvas(graph).drawPath(line, ink);
		return graph;
	}

	/** The text of the chip. The library this compiles with is older than the method, which every Android 16 has. */
	private static void chip(Notification.Builder b, String text) {
		try {
			Notification.Builder.class.getMethod("setShortCriticalText", String.class).invoke(b, text); // system-api: Notification.Builder, API 36
		} catch (ReflectiveOperationException e) {
			throw new IllegalStateException("setShortCriticalText", e);
		}
	}
}

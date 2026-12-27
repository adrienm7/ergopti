package keyboard;

import android.app.AlarmManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import java.util.ArrayList;
import java.util.List;

/**
 * Forgets the sensitive copies and the passwords typed on time, even when no keyboard opens: Android wakes the application
 * for it. After a restart of the phone, it is done as soon as the keyboard starts; until then the file stays encrypted.
 */
public final class Forget extends BroadcastReceiver {

	/** Asks to be woken when the first of these leaves; nothing to wait for takes the question back. */
	static void plan(Context c, String vault, long at) {
		AlarmManager m = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
		PendingIntent it = PendingIntent.getBroadcast(
			c,
			0,
			new Intent(c, Forget.class).setAction(vault),
			PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT
		);
		if (at == Long.MAX_VALUE) m.cancel(it);
		else m.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, it);
	}

	/** What stays of a list; it plans the next time. */
	static List<Clips.Clip> left(Context c, String vault, List<Clips.Clip> l) {
		ClipLimits limits = new ClipLimits(c);
		long now = System.currentTimeMillis(),
			next = Long.MAX_VALUE;
		List<Clips.Clip> left = new ArrayList<Clips.Clip>();
		for (Clips.Clip k : l) {
			long end = vault.equals(Vault.TYPED) ? limits.typedEnd(k) : limits.end(k);
			if (now >= end) continue;
			left.add(k);
			next = Math.min(next, end);
		}
		plan(c, vault, next);
		return left;
	}

	@Override
	public void onReceive(final Context c, Intent i) {
		final String vault = i.getAction();
		if (!Vault.COPIES.equals(vault) && !Vault.TYPED.equals(vault)) return;
		// A keyboard that lives holds them in memory too.
		if (vault.equals(Vault.COPIES) && Clips.live() != null) {
			Clips.live().tidy();
			return;
		}
		if (vault.equals(Vault.TYPED) && Typed.live() != null) {
			Typed.live().tidy();
			return;
		}
		final PendingResult done = goAsync();
		Clips.later(
			new Runnable() {
				public void run() {
					Vault v = new Vault(c, vault);
					List<Clips.Clip> all = v.read(),
						left = left(c, vault, all);
					v.write(left);
					all.removeAll(left);
					// With the line of a picture go its files.
					for (Clips.Clip k : all) if (!k.picture.isEmpty()) Clips.forget(c, k);
					if (done != null) done.finish();
				}
			}
		);
	}
}

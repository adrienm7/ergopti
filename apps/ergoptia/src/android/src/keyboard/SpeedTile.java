package keyboard;

import android.app.PendingIntent;
import android.content.SharedPreferences;
import android.os.Build;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

/**
 * The speed at the top of the screen, turned on and off from the quick settings of Android. It opens the page of the
 * statistics when a tap cannot do it alone: they are off, or Android refuses the notifications.
 */
public class SpeedTile extends TileService {

	private boolean on() {
		SharedPreferences p = Store.prefs(this);
		return p.getBoolean(Stats.ON, Shared.Defaults.STATS) && p.getBoolean(StatusSpeed.ON, Shared.Defaults.STATUS_SPEED);
	}

	@Override
	public void onStartListening() {
		draw();
	}

	private void draw() {
		Tile t = getQsTile();
		// Android takes it away when the user removes the tile meanwhile.
		if (t == null) return;
		t.setState(on() ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
		t.updateTile();
	}

	@Override
	public void onClick() {
		SharedPreferences p = Store.prefs(this);
		if (!p.getBoolean(Stats.ON, Shared.Defaults.STATS) || !Consent.given(this)) {
			unlockAndRun(
				new Runnable() {
					public void run() {
						open();
					}
				}
			);
			return;
		}
		StatusSpeed.dismissed = false;
		p.edit().putBoolean(StatusSpeed.ON, !on()).apply();
		draw();
	}

	void open() {
		PendingIntent page = Told.page(this, Reglages.STATS);
		if (Build.VERSION.SDK_INT >= 34) startActivityAndCollapse(page);
		else try {
			page.send();
		} catch (PendingIntent.CanceledException e) {
			throw new IllegalStateException("the page of the statistics", e);
		}
	}
}

package keyboard;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/** Its name is all Android needs: it finds there the list of layouts it offers for a physical keyboard, and calls nothing. */
public final class SystemLayouts extends BroadcastReceiver {

	@Override
	public void onReceive(Context c, Intent i) {}
}

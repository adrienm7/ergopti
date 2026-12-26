package keyboard;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.os.Bundle;
import android.os.SystemClock;
import android.provider.Settings;
import android.widget.Toast;

/**
 * Asks for the microphone over the application being written in: a keyboard is a service, and Android only shows this
 * question for a screen. Nothing else is visible, and the keyboard comes back with the answer.
 */
public class Micro extends Activity {

	/** Android answers no by itself, without asking, once the user refused for good: faster than anyone reads. */
	private static final long UNREAD_MS = 500;
	private long asked;

	static void ask(Context c) {
		c.startActivity(new Intent(c, Micro.class).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
	}

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		asked = SystemClock.elapsedRealtime();
		if (b == null) requestPermissions(new String[] { Dictee.PERMISSION }, 1);
	}

	@Override
	public void onRequestPermissionsResult(int q, String[] p, int[] r) {
		boolean ok = r.length > 0 && r[0] == PackageManager.PERMISSION_GRANTED;
		if (!ok && r.length > 0 && SystemClock.elapsedRealtime() - asked < UNREAD_MS) {
			Toast.makeText(this, "Ouvre « Autorisations », puis « Micro »", Toast.LENGTH_LONG).show();
			startActivity(
				new Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", getPackageName(), null))
			);
		}
		finish();
	}
}

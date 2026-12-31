package keyboard;

import android.content.Context;
import android.content.res.Configuration;
import android.graphics.Typeface;
import android.os.Build;

/** The fonts of the keys. The usual one is that of the device, whichever its user chose in the settings of Android. */
final class Fonts {

	private Fonts() {}

	/** The font of this choice: asked by its name, that of the device would be Android's own instead of the user's. */
	static Typeface family(String id) {
		return id.equals(Shared.Defaults.FONT) ? Typeface.DEFAULT : Typeface.create(id, Typeface.NORMAL);
	}

	/** Whether the user asked Android for bold texts: it makes those of its own views bold, not what we draw. */
	static boolean bold(Context c) {
		if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false;
		int more = c.getResources().getConfiguration().fontWeightAdjustment;
		return more != Configuration.FONT_WEIGHT_ADJUSTMENT_UNDEFINED && more > 0;
	}
}

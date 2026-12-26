package keyboard;

import android.content.Context;
import android.content.pm.PackageManager;
import android.graphics.drawable.Drawable;
import java.util.HashMap;
import java.util.Map;

/** The name and the icon of an application. Android only shows some of them, and none is asked for beyond those. */
final class ClipApps {

	private final PackageManager packages;
	private final Map<String, Drawable> icons = new HashMap<String, Drawable>();

	ClipApps(Context c) {
		packages = c.getPackageManager();
	}

	/** The name of the application, or its package when Android hides it. */
	static String label(Context c, String app) {
		if (app.isEmpty()) return "";
		PackageManager p = c.getPackageManager();
		try {
			return p.getApplicationLabel(p.getApplicationInfo(app, 0)).toString();
		} catch (PackageManager.NameNotFoundException e) {
			return app;
		}
	}

	/** Its icon at this size, or null when Android hides it. */
	Drawable icon(String app, int size) {
		if (app.isEmpty()) return null;
		if (!icons.containsKey(app)) {
			Drawable d = null;
			try {
				d = packages.getApplicationIcon(app);
			} catch (PackageManager.NameNotFoundException e) {
				// Uninstalled, or hidden: the name kept with the text is enough.
			}
			icons.put(app, d);
		}
		Drawable d = icons.get(app);
		if (d == null) return null;
		Drawable one = d.getConstantState() == null ? d : d.getConstantState().newDrawable();
		one.setBounds(0, 0, size, size);
		return one;
	}
}

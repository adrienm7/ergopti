package keyboard;

import android.app.Activity;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.provider.Settings;
import java.io.File;
import java.io.IOException;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Does in the process of the keyboard what the page of the Lab asks from its own: two processes that write the same
 * settings would each lose what the other wrote. No other application can call it.
 */
public final class Asked extends BroadcastReceiver {

	static final String ADD = "add",
		TRY = "try",
		TRIED = "tried",
		/** The answer to a try when this keyboard is the one in use. */
		OURS = "ours";
	/** The file that carries what is asked: a layout can be larger than what Android lets a message hold. */
	private static final String FILE = "file";

	static boolean answers(String what) {
		return what.equals(ADD) || what.equals(TRY) || what.equals(TRIED);
	}

	static Intent of(Context c, String what, String data) throws IOException {
		File f = File.createTempFile("asked-", ".json", c.getCacheDir());
		Store.write(f, data);
		return new Intent(c, Asked.class).setAction(what).putExtra(FILE, f.getName());
	}

	@Override
	public void onReceive(Context c, Intent i) {
		File f = new File(c.getCacheDir(), new File(String.valueOf(i.getStringExtra(FILE))).getName());
		String said;
		int code = Activity.RESULT_CANCELED;
		try {
			said = does(c, String.valueOf(i.getAction()), Store.json(Store.text(f)));
			code = Activity.RESULT_OK;
		} catch (IOException e) {
			said = e.getMessage();
		} catch (JSONException e) {
			said = e.getMessage();
		} finally {
			if (!f.delete()) f.deleteOnExit();
		}
		if (isOrderedBroadcast()) setResult(code, said, null);
	}

	private static String does(Context c, String what, JSONObject data) throws IOException, JSONException {
		if (what.equals(TRIED)) {
			Trial.end();
			return "";
		}
		JSONObject layout = data.getJSONObject("layout"),
			held = data.getJSONObject("held");
		if (what.equals(TRY)) {
			Trial.begin(layout.toString(), held.toString());
			return inUse(c) ? OURS : "";
		}
		if (!what.equals(ADD)) throw new JSONException(what);
		boolean use = data.getBoolean("use"); // local-state: a field of the message
		String id = OwnLayouts.keep(c, layout, held, data.isNull("id") ? null : data.getString("id"));
		if (use) Store.choose(c, id);
		return (use ? Shared.Texts.OWN_LAYOUTS_USED : Shared.Texts.OWN_LAYOUTS_ADDED).replace("{name}", Store.name(c, id));
	}

	/** Whether the keys that write now are ours. */
	private static boolean inUse(Context c) {
		String now = Settings.Secure.getString(c.getContentResolver(), Settings.Secure.DEFAULT_INPUT_METHOD);
		return now != null && now.startsWith(c.getPackageName() + "/");
	}
}

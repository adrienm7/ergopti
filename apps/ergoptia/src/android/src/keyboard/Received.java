package keyboard;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;

/**
 * A layout another application opens with this one or shares with it. It has no screen: it takes the file while Android
 * lets it, then opens the page that shows the layout before anything is kept.
 */
public final class Received extends Activity {

	@Override
	protected void onCreate(Bundle b) {
		super.onCreate(b);
		try {
			startActivity(opened(getIntent()));
		} catch (IOException e) {
			new Ui(this).say(Shared.Texts.APP_PAGES_FAILED.replace("{why}", String.valueOf(e.getMessage())));
		}
		finish();
	}

	@SuppressWarnings("deprecation")
	private Intent opened(Intent i) throws IOException {
		Uri u = Intent.ACTION_SEND.equals(i.getAction()) ? (Uri) i.getParcelableExtra(Intent.EXTRA_STREAM) : i.getData();
		if (u == null) {
			CharSequence text = i.getCharSequenceExtra(Intent.EXTRA_TEXT);
			return text == null ? LayoutPage.brings(this) : LayoutPage.brings(this, text.toString());
		}
		// A path of our own folders would be read with our own rights.
		if (!"content".equals(u.getScheme()) || Partage.authority(this).equals(u.getAuthority())) throw new IOException(
			"fichier inaccessible"
		);
		byte[] all = Given.read(getContentResolver(), u);
		File f = File.createTempFile("given-layout-", null, getCacheDir());
		FileOutputStream out = new FileOutputStream(f);
		try {
			out.write(all);
		} finally {
			out.close();
		}
		return LayoutPage.brings(this, f, Given.name(getContentResolver(), u));
	}
}

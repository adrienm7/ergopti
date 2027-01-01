package keyboard;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Point;
import android.graphics.RectF;
import android.media.ExifInterface;
import android.net.Uri;
import android.view.View;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.util.ArrayList;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.Shadows;
import org.robolectric.shadows.ShadowLog;

/** The picture of the wallpaper behind the keys: chosen once, laid as the wallpaper is, and left with its theme. */
public class WallpaperTest extends Options {

	@Test
	public void itStandsWhereTheWallpaperDoes() throws Exception {
		JSONArray cases = new JSONObject(
			Store.text(new File(System.getProperty("ergopti.touch"), "wallpaper_vectors.json"))
		).getJSONArray("cases");
		for (int i = 0; i < cases.length(); i++) {
			JSONObject one = cases.getJSONObject(i);
			JSONArray p = one.getJSONArray("picture"),
				s = one.getJSONArray("screen"),
				k = one.getJSONArray("keys"),
				place = one.getJSONArray("place");
			RectF r = Wallpaper.place(
				p.getInt(0),
				p.getInt(1),
				new Point(s.getInt(0), s.getInt(1)),
				k.getInt(0),
				k.getInt(1),
				one.getInt("zoom"),
				one.getInt("across"),
				one.getInt("down")
			);
			float[] found = { r.left, r.top, r.width(), r.height() };
			for (int j = 0; j < 4; j++) Assert.assertEquals(one.getString("name"), place.getDouble(j), found[j], .02);
		}
	}

	/** A photo twice as wide as high, blue above and red below, as a camera held on its side would write it turned. */
	private Uri photo(int number, int orientation) throws Exception {
		Bitmap b = Bitmap.createBitmap(3000, 1500, Bitmap.Config.ARGB_8888);
		b.eraseColor(Color.rgb(20, 60, 200));
		Paint red = new Paint();
		red.setColor(Color.rgb(180, 20, 20));
		new Canvas(b).drawRect(0, 750, 3000, 1500, red);
		File f = new File(k.getCacheDir(), "photo" + number + ".jpg");
		FileOutputStream o = new FileOutputStream(f);
		b.compress(Bitmap.CompressFormat.JPEG, 90, o);
		o.close();
		ExifInterface said = new ExifInterface(f.getPath());
		said.setAttribute(ExifInterface.TAG_ORIENTATION, "" + orientation);
		said.saveAttributes();
		Uri u = Uri.parse("content://photos/" + number);
		Shadows.shadowOf(a.getContentResolver()).registerInputStream(u, new FileInputStream(f));
		return u;
	}

	private void tile(String name) throws Exception {
		a.show(Reglages.THEME);
		settle(a);
		for (View w : body())
			if (("Thème " + name).contentEquals("" + w.getContentDescription())) {
				w.performClick();
				settle(a);
				return;
			}
		Assert.fail("no tile " + name);
	}

	private void choose(Uri photo) throws Exception {
		tile(Shared.Texts.THEMES_WALLPAPER_PICTURE);
		int asked = Shadows.shadowOf(a).getNextStartedActivityForResult().requestCode;
		a.onActivityResult(asked, Activity.RESULT_OK, new Intent().setData(photo));
	}

	@Test
	public void itIsKeptUprightAndSmall() throws Exception {
		open(1170);
		for (int[] one : new int[][] {
			{ ExifInterface.ORIENTATION_NORMAL, 2400, 1200 },
			{ ExifInterface.ORIENTATION_ROTATE_90, 1200, 2400 },
			{ ExifInterface.ORIENTATION_ROTATE_180, 2400, 1200 },
			{ ExifInterface.ORIENTATION_ROTATE_270, 1200, 2400 },
		}) {
			p.edit().putInt("wallZoom", 200).putInt("wallAcross", 50).commit();
			choose(photo(one[0], one[0]));
			Assert.assertEquals("wallpaper", p.getString("back", ""));
			Assert.assertEquals("custom", Palette.theme(p));
			Assert.assertFalse("laid anew", p.contains("wallZoom") || p.contains("wallAcross"));
			BitmapFactory.Options o = new BitmapFactory.Options();
			o.inJustDecodeBounds = true;
			BitmapFactory.decodeFile(Fond.file(k).getPath(), o);
			Assert.assertEquals("" + one[0], one[1] + " " + one[2], o.outWidth + " " + o.outHeight);
			a = page();
		}
	}

	/** The keyboard, at the bottom of the screen, shows the bottom of the wallpaper; moved down, the picture shows its top. */
	@Test
	public void theKeysStandOnItsBottom() throws Exception {
		open(1170);
		choose(photo(1, ExifInterface.ORIENTATION_NORMAL));
		int seen = Wallpaper.behind(k, Wallpaper.screen(k, 1170, 800), 1170, 800).getPixel(585, 700);
		Assert.assertTrue(Integer.toHexString(seen), Color.red(seen) > 150 && Color.blue(seen) < 60);
		p.edit().putInt("wallZoom", 300).putInt("wallDown", 100).commit();
		seen = Wallpaper.behind(k, Wallpaper.screen(k, 1170, 800), 1170, 800).getPixel(585, 10);
		Assert.assertTrue(Integer.toHexString(seen), Color.blue(seen) > 150 && Color.red(seen) < 60);
	}

	/** Another theme takes its place: the picture leaves the phone with its colors. */
	@Test
	public void anotherThemeTakesItsPlace() throws Exception {
		open(1170);
		for (String theme : new String[] { Palette.THEME_NAMES[3], Palette.READY_NAMES[0] }) {
			choose(photo(1, ExifInterface.ORIENTATION_NORMAL));
			a = page();
			Assert.assertTrue(Fond.file(k).exists());
			tile(theme);
			Assert.assertFalse(theme, p.contains("back"));
			Assert.assertFalse(theme, Fond.file(k).exists());
			a = page();
		}
	}

	/** Only the settings say that the wallpaper is another one. */
	@Test
	public void aNewWallpaperAsksForItsPicture() throws Exception {
		open(585);
		Assert.assertFalse("nothing was chosen", Wallpaper.changed(k, p));
		choose(photo(1, ExifInterface.ORIENTATION_NORMAL));
		Assert.assertFalse(asks());
		p.edit()
			.putLong(Wallpaper.KNOWN, Wallpaper.now(k) + 1)
			.commit();
		Assert.assertTrue(asks());
		View root = a.findViewById(android.R.id.content);
		root.measure(
			View.MeasureSpec.makeMeasureSpec(585, View.MeasureSpec.EXACTLY),
			View.MeasureSpec.makeMeasureSpec(9000, View.MeasureSpec.EXACTLY)
		);
		root.layout(0, 0, 585, 9000);
		shot(root, "page_wallpaper_picture");
	}

	private boolean asks() {
		a = page();
		a.show(Reglages.THEME);
		ArrayList<View> found = new ArrayList<View>();
		a.getWindow()
			.getDecorView()
			.findViewsWithText(found, Shared.Texts.THEMES_WALLPAPER_CHANGED, View.FIND_VIEWS_WITH_TEXT);
		return !found.isEmpty();
	}

	/** What is no longer there leaves the colors alone. */
	@Test
	public void aLostPictureLeavesTheColors() throws Exception {
		open(1170);
		choose(photo(1, ExifInterface.ORIENTATION_NORMAL));
		Assert.assertTrue(Fond.file(k).delete());
		Assert.assertThrows(java.io.IOException.class, () -> Wallpaper.behind(k, new Point(100, 100), 100, 100));
		ShadowLog.clear();
		Fond ground = new Fond(k, new KeyboardView(k, null));
		ground.layout(0, 0, 100, 100);
		for (int i = 0; i < 50 && ShadowLog.getLogsForTag("Clavier").isEmpty(); i++) {
			if (i == 0) ground.refresh(Palette.of(k));
			Thread.sleep(100);
		}
		Assert.assertEquals("the picture of the wallpaper", ShadowLog.getLogsForTag("Clavier").get(0).msg);
	}

	/** Before Android 9 the photo is read at a whole share of its size, and what is no picture is refused as well. */
	@Test
	@org.robolectric.annotation.Config(sdk = 26)
	public void anOlderAndroidKeepsItSmallToo() throws Exception {
		open(1170);
		choose(photo(1, ExifInterface.ORIENTATION_NORMAL));
		Assert.assertEquals("wallpaper", p.getString("back", ""));
		Assert.assertTrue(BitmapFactory.decodeFile(Fond.file(k).getPath()).getWidth() <= 2400);
		refuses();
	}

	@Test
	public void whatIsNoPictureIsRefused() throws Exception {
		open(1170);
		refuses();
	}

	private void refuses() throws Exception {
		File f = new File(k.getCacheDir(), "none");
		java.nio.file.Files.write(f.toPath(), "no picture".getBytes());
		java.io.IOException e = Assert.assertThrows(java.io.IOException.class, () -> Wallpaper.shrink(f));
		Assert.assertEquals(Shared.Texts.THEMES_NO_PHOTO, e.getMessage());
	}
}

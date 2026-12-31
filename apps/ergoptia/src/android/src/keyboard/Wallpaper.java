package keyboard;

import android.app.WallpaperManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.ImageDecoder;
import android.graphics.Point;
import android.graphics.RectF;
import android.os.Build;
import android.view.WindowManager;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;

/**
 * The picture of the wallpaper behind the keys. Since Android 13 no application reads the wallpaper without the access to
 * all files, which a keyboard must not ask: the user chooses the picture once, and Android only tells that the wallpaper
 * is another one.
 */
final class Wallpaper {

	/** The kind of background it is, beside the picture, the GIF and the video. */
	static final String KIND = "wallpaper";
	/** Which wallpaper the phone had when the picture was chosen. */
	static final String KNOWN = "wallKnown";
	private static final String ZOOM = "wallZoom",
		ACROSS = "wallAcross",
		DOWN = "wallDown";
	/** The longest side it is kept at, the one of a common screen: a photo of the camera weighs ten times more. */
	private static final int LONGEST = Shared.Tuning.WALLPAPER_LONGEST,
		QUALITY = Shared.Tuning.WALLPAPER_QUALITY;

	private Wallpaper() {}

	/** Which wallpaper the phone has: another number for each one that is set. */
	static long now(Context c) {
		return WallpaperManager.getInstance(c).getWallpaperId(WallpaperManager.FLAG_SYSTEM);
	}

	static boolean worn(SharedPreferences s) {
		return s.getString("back", Shared.Defaults.BACK).equals(KIND);
	}

	/** Whether the phone has another wallpaper than the one whose picture was chosen. */
	static boolean changed(Context c, SharedPreferences s) {
		return worn(s) && s.getLong(KNOWN, 0) != now(c);
	}

	/** How it is laid, for who keeps the picture drawn. */
	static String laid(SharedPreferences s) {
		return (
			" " +
			s.getInt(ZOOM, Shared.Defaults.WALL_ZOOM) +
			" " +
			s.getInt(ACROSS, Shared.Defaults.WALL_ACROSS) +
			" " +
			s.getInt(DOWN, Shared.Defaults.WALL_DOWN)
		);
	}

	/** Another theme takes the place of the picture and of its colors. */
	static void leave(Context c, SharedPreferences s, SharedPreferences.Editor e) {
		if (!worn(s)) return;
		e.remove("back");
		Fond.file(c).delete();
	}

	/** Lays it anew: another picture has nothing of the place of the former one. */
	static void straight(SharedPreferences.Editor e) {
		e.remove(ZOOM).remove(ACROSS).remove(DOWN);
	}

	/**
	 * Where a picture stands, from the corner of the keyboard: it covers the screen as a wallpaper does, and the keyboard is
	 * at the bottom of the screen. The same cases judge it on iOS (wallpaper_vectors.json).
	 *
	 * @param across How far it is moved to the right: at 100 its left edge shows, at -100 its right one. `down` does the same.
	 */
	static RectF place(int wide, int high, Point screen, int w, int h, int zoom, int across, int down) {
		float s = (Math.max(screen.x / (float) wide, screen.y / (float) high) * zoom) / 100,
			left = (-(wide * s - screen.x) * (100 - across)) / 200 - (screen.x - w) / 2f,
			top = (-(high * s - screen.y) * (100 - down)) / 200 - (screen.y - h);
		return new RectF(left, top, left + wide * s, top + high * s);
	}

	/** The part of the picture behind a keyboard of this size. */
	static Bitmap behind(Context c, Point screen, int w, int h) throws IOException {
		Bitmap whole = BitmapFactory.decodeFile(Fond.file(c).getPath());
		if (whole == null) throw new IOException("no picture");
		SharedPreferences s = Store.prefs(c);
		Bitmap seen = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
		new android.graphics.Canvas(seen).drawBitmap(
			whole,
			null,
			place(
				whole.getWidth(),
				whole.getHeight(),
				screen,
				w,
				h,
				s.getInt(ZOOM, Shared.Defaults.WALL_ZOOM),
				s.getInt(ACROSS, Shared.Defaults.WALL_ACROSS),
				s.getInt(DOWN, Shared.Defaults.WALL_DOWN)
			),
			new android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG)
		);
		return seen;
	}

	/** The size of the screen, never under that of the keyboard: a window that Android stretches may be the larger one. */
	static Point screen(Context c, int w, int h) {
		Point p = new Point();
		((WindowManager) c.getSystemService(Context.WINDOW_SERVICE)).getDefaultDisplay().getRealSize(p);
		p.set(Math.max(p.x, w), Math.max(p.y, h));
		return p;
	}

	/** Writes the photo again, upright and no larger than a screen; nothing else of it stays, neither its place nor its date. */
	static void shrink(File photo) throws IOException {
		Bitmap upright = Build.VERSION.SDK_INT >= 28 ? decoded(photo) : sampled(photo);
		FileOutputStream f = new FileOutputStream(photo);
		try {
			upright.compress(Bitmap.CompressFormat.JPEG, QUALITY, f);
		} finally {
			f.close();
		}
	}

	private static Bitmap decoded(File photo) throws IOException {
		try {
			return ImageDecoder.decodeBitmap(
				ImageDecoder.createSource(photo),
				new ImageDecoder.OnHeaderDecodedListener() {
					@Override
					public void onHeaderDecoded(ImageDecoder d, ImageDecoder.ImageInfo i, ImageDecoder.Source s) {
						int wide = i.getSize().getWidth(),
							high = i.getSize().getHeight();
						float share = Math.min(1, LONGEST / (float) Math.max(wide, high));
						d.setTargetSize(Math.max(1, Math.round(wide * share)), Math.max(1, Math.round(high * share)));
						// The graphics chip gives no picture back to write.
						d.setAllocator(ImageDecoder.ALLOCATOR_SOFTWARE);
					}
				}
			);
		} catch (ImageDecoder.DecodeException e) {
			throw new IOException(Shared.Texts.THEMES_NO_PHOTO, e);
		}
	}

	/** Android 8 does not say that a camera was held on its side: such a photo stays lying there. */
	private static Bitmap sampled(File photo) throws IOException {
		BitmapFactory.Options o = new BitmapFactory.Options();
		o.inJustDecodeBounds = true;
		BitmapFactory.decodeFile(photo.getPath(), o);
		o.inSampleSize = Math.max(1, (Math.max(o.outWidth, o.outHeight) + LONGEST - 1) / LONGEST);
		o.inJustDecodeBounds = false;
		Bitmap read = BitmapFactory.decodeFile(photo.getPath(), o);
		if (read == null) throw new IOException(Shared.Texts.THEMES_NO_PHOTO);
		return read;
	}
}

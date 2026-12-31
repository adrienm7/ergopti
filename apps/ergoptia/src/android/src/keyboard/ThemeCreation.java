package keyboard;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import java.io.File;
import java.io.IOException;

/** The rows that make a theme: from a color, from a photo, or from the theme worn. */
final class ThemeCreation {

	private final Ui ui;
	private final Dialogues ask;
	/** Makes the page again in the new colors. */
	private final Act worn;

	ThemeCreation(Ui ui, Dialogues ask, Act worn) {
		this.ui = ui;
		this.ask = ask;
		this.worn = worn;
	}

	/** @param photo Asks for the photo, which comes back to `taken`. */
	void rows(Act photo) {
		color(Shared.Texts.THEMES_PALE, Shared.Texts.THEMES_PALE_HINT, false);
		color(Shared.Texts.THEMES_DEEP, Shared.Texts.THEMES_DEEP_HINT, true);
		ui.link(Shared.Texts.THEMES_PHOTO, Shared.Texts.THEMES_PHOTO_HINT, "", photo);
		if (!Palette.theme(ui.prefs).equals("custom")) ui.link(
			Shared.Texts.THEMES_CHANGE,
			Shared.Texts.THEMES_CHANGE_HINT,
			"",
			new Act() {
				void run() {
					ThemeMaker.own(ui.prefs, Palette.of(ui.a));
					worn.run();
				}
			}
		);
	}

	private void color(String name, String help, final boolean deep) {
		ui.link(
			name,
			help,
			"",
			new Act() {
				void run() {
					ask.color(
						Shared.Texts.THEMES_COLOR,
						Palette.of(ui.a).accent,
						new Ui.Number() {
							public void chosen(int color) {
								ThemeMaker.wear(ui.prefs, ThemeMaker.from(color, deep));
								worn.run();
							}
						}
					);
				}
			}
		);
	}

	/** Takes the colors of the picture that now stands behind the keys. */
	static void taken(Ui ui, File picture) throws IOException {
		int[] points = points(picture);
		ThemeMaker.wear(ui.prefs, ThemeMaker.from(ThemeMaker.main(points), ThemeMaker.deep(ThemeMaker.mean(points))));
	}

	/** Some points of a picture, spread over all of it. */
	private static int[] points(File picture) throws IOException {
		int side = Shared.Tuning.CREATE_SIDE;
		BitmapFactory.Options o = new BitmapFactory.Options();
		o.inJustDecodeBounds = true;
		BitmapFactory.decodeFile(picture.getPath(), o);
		o.inJustDecodeBounds = false;
		o.inSampleSize = Math.max(1, Math.min(o.outWidth, o.outHeight) / side);
		Bitmap whole = BitmapFactory.decodeFile(picture.getPath(), o);
		if (whole == null) throw new IOException(Shared.Texts.THEMES_NO_PHOTO);
		int[] points = new int[side * side];
		Bitmap.createScaledBitmap(whole, side, side, true).getPixels(points, 0, side, 0, 0, side, side);
		return points;
	}
}

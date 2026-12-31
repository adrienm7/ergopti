package keyboard;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Color;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;

/** A theme made from a color, from a photo or from the theme worn: the same on both phones, and always readable. */
@Config(qualifiers = "w390dp-h860dp-notnight-mdpi")
public class ThemeMakerTest extends Options {

	private static String hex(int color) {
		return String.format("#%06x", color & 0xffffff);
	}

	private static int[] points(JSONArray a) throws Exception {
		int[] points = new int[a.length()];
		for (int i = 0; i < points.length; i++) points[i] = Color.parseColor(a.getString(i));
		return points;
	}

	@Test
	public void bothPhonesMakeTheSameTheme() throws Exception {
		JSONObject all = new JSONObject(
			new String(
				Files.readAllBytes(Paths.get(System.getProperty("ergopti.touch"), "theme_maker_vectors.json")),
				StandardCharsets.UTF_8
			)
		);
		JSONArray themes = all.getJSONArray("themes"),
			photos = all.getJSONArray("photos");
		String[] parts = { "top", "back", "key", "ink", "accent" };
		for (int i = 0; i < themes.length(); i++) {
			JSONObject one = themes.getJSONObject(i);
			int[] made = ThemeMaker.from(Color.parseColor(one.getString("color")), one.getBoolean("deep"));
			for (int j = 0; j < parts.length; j++) Assert.assertEquals("" + one, one.getString(parts[j]), hex(made[j]));
		}
		for (int i = 0; i < photos.length(); i++) {
			JSONObject one = photos.getJSONObject(i);
			int[] points = points(one.getJSONArray("points"));
			Assert.assertEquals("" + one, one.getString("color"), hex(ThemeMaker.main(points)));
			Assert.assertEquals("" + one, one.getBoolean("deep"), ThemeMaker.deep(ThemeMaker.mean(points)));
		}
	}

	/** The dialog of the color opens on the accent worn; what is chosen there makes the whole theme. */
	@Test
	public void aColorMakesATheme() throws Exception {
		open(585);
		p.edit()
			.putInt("cFn", Palette.WHITE)
			.putString(Palette.OWN_SCENE, "planets")
			.putString(Palette.NIGHT, "paper")
			.commit();
		for (String name : new String[] { Shared.Texts.THEMES_PALE, Shared.Texts.THEMES_DEEP }) {
			press(Reglages.THEME, name);
			dialog().getButton(AlertDialog.BUTTON_POSITIVE).performClick();
			settle(a);
			Palette made = Palette.of(a);
			Assert.assertEquals("custom", Palette.theme(p));
			boolean deep = name.equals(Shared.Texts.THEMES_DEEP);
			Assert.assertEquals(name, deep, Palette.luminance(made.key) < .18);
			Assert.assertTrue(name, Palette.contrast(made.ink, made.key) >= Palette.TEXT);
			Assert.assertFalse(p.contains("cFn") || p.contains(Palette.OWN_SCENE) || p.contains(Palette.NIGHT));
			a = page();
			works(name);
		}
	}

	/** The theme worn becomes the user's own without a change that shows: the same colors, over the same drawing. */
	@Test
	public void theThemeWornIsChanged() throws Exception {
		open(585);
		for (String theme : new String[] { "planets", "paper" }) {
			p.edit().putString("theme", theme).commit();
			a = page();
			Palette before = Palette.of(a);
			press(Reglages.THEME, Shared.Texts.THEMES_CHANGE);
			Palette after = Palette.of(a);
			Assert.assertEquals("custom", Palette.theme(p));
			Assert.assertEquals(before.scene, after.scene);
			Assert.assertArrayEquals(
				new int[] { before.top, before.back, before.key, before.ink, before.accent, before.special, before.enter },
				new int[] { after.top, after.back, after.key, after.ink, after.accent, after.special, after.enter }
			);
			a = page();
			a.show(Reglages.THEME);
			for (android.view.View w : body()) Assert.assertFalse(theme, words(w).startsWith(Shared.Texts.THEMES_CHANGE));
		}
	}

	@Test
	public void aPhotoGivesItsColors() throws Exception {
		open(585);
		press(Reglages.THEME, Shared.Texts.THEMES_PHOTO);
		org.robolectric.shadows.ShadowActivity.IntentForResult asked = Shadows.shadowOf(
			a
		).getNextStartedActivityForResult();
		Assert.assertEquals("image/*", asked.intent.getType());
		Bitmap photo = Bitmap.createBitmap(300, 200, Bitmap.Config.ARGB_8888);
		photo.eraseColor(Color.rgb(20, 60, 200));
		ByteArrayOutputStream png = new ByteArrayOutputStream();
		photo.compress(Bitmap.CompressFormat.PNG, 100, png);
		android.net.Uri file = android.net.Uri.parse("content://photos/1");
		Shadows.shadowOf(a.getContentResolver()).registerInputStream(file, new ByteArrayInputStream(png.toByteArray()));
		a.onActivityResult(asked.requestCode, Activity.RESULT_OK, new Intent().setData(file));
		Assert.assertEquals("image", p.getString("back", ""));
		Assert.assertArrayEquals(ThemeMaker.from(Color.rgb(20, 60, 200), true), new int[] {
			p.getInt(Palette.TOP, 0),
			p.getInt("cBack", 0),
			p.getInt("cKey", 0),
			p.getInt("cText", 0),
			p.getInt("cHot", 0),
		});
	}

	/** A file that is no picture leaves the background and the theme as they were, as the message says. */
	@Test
	public void aPhotoThatCannotBeReadChangesNothing() throws Exception {
		open(585);
		press(Reglages.THEME, Shared.Texts.THEMES_PHOTO);
		java.util.Map<String, ?> before = new java.util.HashMap<>(p.getAll());
		int asked = Shadows.shadowOf(a).getNextStartedActivityForResult().requestCode;
		android.net.Uri file = android.net.Uri.parse("content://photos/2");
		Shadows.shadowOf(a.getContentResolver()).registerInputStream(
			file,
			new ByteArrayInputStream("no picture".getBytes())
		);
		a.onActivityResult(asked, Activity.RESULT_OK, new Intent().setData(file));
		Assert.assertEquals(
			"Rien n’a changé : " + Shared.Texts.THEMES_NO_PHOTO,
			org.robolectric.shadows.ShadowToast.getTextOfLatestToast()
		);
		Assert.assertEquals(before, p.getAll());
		Assert.assertFalse(Fond.file(a).exists());
	}
}

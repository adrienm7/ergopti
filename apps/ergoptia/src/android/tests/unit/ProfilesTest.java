package keyboard;

import android.app.AlertDialog;
import android.content.DialogInterface;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.json.JSONObject;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The ready-made profiles, the preview of what replaces the settings, and the way back. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class ProfilesTest extends Options {

	private View root() {
		return a.getWindow().getDecorView();
	}

	/** Presses a line of the page; its window is then open. */
	private AlertDialog ask(String line) {
		a = page();
		a.show(Reglages.BACKUP);
		settle(a);
		View w = says(root(), line);
		Assert.assertNotNull(line, w);
		while (!w.isClickable()) w = (View) w.getParent();
		w.performClick();
		ShadowLooper.runUiThreadTasks();
		return dialog();
	}

	private static void press(AlertDialog d, int button) {
		d.getButton(button).performClick();
		ShadowLooper.runUiThreadTasks();
	}

	private static String said(AlertDialog d) {
		return words(d.getWindow().getDecorView());
	}

	/** Every profile holds only settings that exist, and leaves a keyboard that writes. */
	@Test
	public void eachProfile() throws Exception {
		open(1170);
		p.edit().putString("theme", "dark").putInt("round", 11).commit();
		for (String[] x : Profiles.ALL) {
			for (Map.Entry<String, Object> v : Profiles.values(x).entrySet())
				Assert.assertTrue(x[0] + " " + v, Known.takes(v.getKey(), v.getValue()));
			AlertDialog d = ask(x[1]);
			Assert.assertTrue(said(d), said(d).contains(" → "));
			View decor = d.getWindow().getDecorView();
			if (decor.getWidth() > 0) shot(decor, "profile_" + x[0]);
			Map<String, ?> before = new HashMap<>(p.getAll());
			press(d, DialogInterface.BUTTON_POSITIVE);
			works(x[0]);
			shot(fr, "profile_keys_" + x[0]);
			for (Map.Entry<String, Object> v : Profiles.values(x).entrySet())
				Assert.assertEquals(x[0], v.getValue(), p.getAll().get(v.getKey()));
			Assert.assertEquals("what no profile names stays", 11, p.getInt("round", 0));
			Assert.assertNotEquals(before, p.getAll());
		}
		// The last one left nothing of the others.
		Assert.assertFalse(p.contains("heightFold"));
	}

	/** Looking at a profile changes nothing; taking it and going back neither, and going back twice takes it again. */
	@Test
	public void previewAndBack() throws Exception {
		open(1170);
		p.edit().putInt("text", 90).putString("mine", "a = b\n").commit();
		Learned l = new Learned(k);
		l.add("Zorblax", 4);
		l.save();
		written();
		Map<String, ?> before = new HashMap<>(p.getAll());
		AlertDialog d = ask("Grandes touches");
		Assert.assertTrue(said(d), said(d).contains("Taille des lettres : 90 % → 120 %"));
		press(d, DialogInterface.BUTTON_NEGATIVE);
		Assert.assertEquals(before, p.getAll());
		press(ask("Grandes touches"), DialogInterface.BUTTON_POSITIVE);
		Assert.assertEquals(120, p.getInt("text", 0));
		Learned.clear(k);
		Assert.assertNull("no window: it can be undone in turn", ask("Revenir aux réglages d’avant"));
		Map<String, Object> now = new HashMap<>(p.getAll());
		now.remove(Clavier.LEARNED);
		Assert.assertEquals(before, now);
		Assert.assertEquals("[Zorblax]", new Learned(k).known().toString());
		ask("Revenir aux réglages d’avant");
		Assert.assertEquals(120, p.getInt("text", 0));
	}

	@Test
	public void resetAndBack() throws Exception {
		open(1170);
		p.edit().putInt("text", 90).putString("mine", "a = b\n").commit();
		press(ask("Tout remettre d’origine"), DialogInterface.BUTTON_POSITIVE);
		Assert.assertFalse(p.contains("text"));
		ask("Revenir aux réglages d’avant");
		Assert.assertEquals(90, p.getInt("text", 0));
		Assert.assertEquals("a = b\n", p.getString("mine", ""));
	}

	/** The learned words leave the phone only when asked for; a file adds its own to those known here. */
	@Test
	public void learnedWords() throws Exception {
		open(1170);
		Learned l = new Learned(k);
		l.typed("le Zorblax");
		l.typed("le Zorblax");
		l.save();
		written();
		Assert.assertFalse(Backup.write(k, false).contains("Zorblax"));
		Assert.assertFalse("off until asked for", p.getBoolean(Backup.WORDS, false));
		String file = Backup.write(k, true);
		Assert.assertTrue(file.contains("Zorblax"));
		Learned.clear(k);
		l = new Learned(k);
		for (int i = 0; i < 5; i++) l.typed("le Quux");
		l.typed("Zorblax");
		l.save();
		Backup.Plan plan = Backup.plan(k, file);
		l.merge(plan.learned);
		l.save();
		Assert.assertEquals("[Quux, Zorblax]", new Learned(k).known().toString());
		Assert.assertEquals("[Quux, Zorblax]", new Learned(k).next("le ", 3).toString());
		String[][] wrong = {
			{ "\"words\"", "\"none\"" },
			{ "\"Zorblax\"", "\"deux mots\"" },
			{ "\"Zorblax\"", "\"a1\"" },
			{ "\"le Zorblax\"", "\"le\"" },
			{ "\"kept\": [", "\"kept\": [[]," },
		};
		for (String[] x : wrong) {
			Assert.assertTrue(x[0], file.contains(x[0]));
			try {
				Backup.plan(k, file.replace(x[0], x[1]));
				Assert.fail(x[1]);
			} catch (org.json.JSONException e) {
				Assert.assertNotNull(e.getMessage());
			}
		}
	}

	/** Neither a copied text nor what is stored under a name that is no setting enters a file, learned words asked for or not. */
	@Test
	public void secretsStay() throws Exception {
		open(1170);
		((Clips) f(k, "clips")).add("Tr0ub4dor-secret");
		written();
		p.edit().putString("rememberedPassword", "Tr0ub4dor-secret").putInt("text", 90).commit();
		for (boolean words : new boolean[] { false, true }) {
			String file = Backup.write(k, words);
			Assert.assertTrue(file.contains("\"text\": 90"));
			Assert.assertFalse(file, file.contains("Tr0ub4dor") || file.contains("rememberedPassword"));
		}
	}

	/** Each change is said with the name and the values its page shows; what has no such words is counted. */
	@Test
	public void changesInWords() throws Exception {
		open(1170);
		Map<String, Object> a = new HashMap<>(),
			b = new HashMap<>();
		b.put("vibrate", false);
		b.put("heightFold", 60);
		for (Mode m : Mode.values()) b.put("below" + m.key, 9);
		b.put("correct", "off");
		b.put("caps", true);
		b.put("tool1", true);
		b.put("tool2", true);
		b.put("unheard", 1);
		// The name of a size before each mode had its own.
		b.put("height", 60);
		String all = String.join("\n", Changes.between(a, b));
		Assert.assertTrue(all, all.contains("Vibration : oui → non"));
		Assert.assertTrue(all, all.contains("Hauteur des touches : 54 → 60 (écran étroit)"));
		Assert.assertTrue(all, all.contains("Boutons de la barre : 2 changements"));
		Assert.assertTrue(all, all.contains("Autres réglages : 2 changements"));
		Assert.assertFalse("already so", all.contains("Majuscule en début de phrase"));
		Assert.assertTrue(all, (all + "\n").contains("Marge sous le clavier : 4 → 9\n"));
		Assert.assertEquals(6, all.split("\n").length);
		Assert.assertTrue(Changes.between(b, b).isEmpty());
	}

	/** Brings a file to the page, up to its window. */
	private AlertDialog bring(String file) throws Exception {
		a = page();
		a.show(Reglages.BACKUP);
		android.net.Uri u = android.net.Uri.parse("content://org.test/" + file.hashCode());
		org.robolectric.Shadows.shadowOf(k.getContentResolver()).registerInputStream(
			u,
			new java.io.ByteArrayInputStream(file.getBytes("UTF-8"))
		);
		a.onActivityResult(BackupPage.RESTORE, android.app.Activity.RESULT_OK, new android.content.Intent().setData(u));
		ShadowLooper.runUiThreadTasks();
		return dialog();
	}

	/** The words of an imported file are added when the switch says so, and leave again with the way back. */
	@Test
	public void importedWords() throws Exception {
		open(1170);
		Learned l = new Learned(k);
		l.add("Zorblax", 4);
		l.ban("vilain");
		l.save();
		String file = Backup.write(k, true);
		Learned.clear(k);
		l = new Learned(k);
		l.add("Quux", 9);
		l.save();
		AlertDialog d = bring(file);
		Switch with = inside(d.getWindow().getDecorView());
		Assert.assertEquals("Ajouter les mots appris du fichier (1)", "" + with.getText());
		Assert.assertTrue(said(d), said(d).contains("Rien ne change"));
		with.setChecked(false);
		press(d, DialogInterface.BUTTON_POSITIVE);
		Assert.assertEquals("[Quux]", new Learned(k).known().toString());
		press(bring(file), DialogInterface.BUTTON_POSITIVE);
		Assert.assertEquals("[Quux, Zorblax]", new Learned(k).known().toString());
		Assert.assertEquals("[vilain]", new Learned(k).banned().toString());
		// The same file again adds nothing: the larger count of both stays.
		String was = Learned.text(k);
		press(bring(file), DialogInterface.BUTTON_POSITIVE);
		written();
		Assert.assertEquals(was, Learned.text(k));
	}

	/** A count, a day or a number of words nobody reaches comes from a damaged file. */
	@Test
	public void damagedWords() throws Exception {
		String[] wrong = {
			"{\"words\":{\"mot\":[0,1]},\"pairs\":{}}",
			"{\"words\":{\"mot\":[1,-1]},\"pairs\":{}}",
			"{\"words\":{\"mot\":[2000000,1]},\"pairs\":{}}",
			"{\"words\":{\"\":[1,1]},\"pairs\":{}}",
			"{\"words\":{\"" + String.join("", Collections.nCopies(41, "a")) + "\":[1,1]},\"pairs\":{}}",
			"{\"words\":{},\"pairs\":{\"un deux trois\":[1,1]}}",
			"{\"words\":{}}",
		};
		for (String s : wrong)
			try {
				Learned.check(new JSONObject(s));
				Assert.fail(s);
			} catch (org.json.JSONException e) {}
		StringBuilder many = new StringBuilder();
		for (int i = 0; i <= Learned.MOST_WORDS; i++) many
			.append(i == 0 ? "" : ",")
			.append("\"m")
			.append((char) ('a' + i / 676))
			.append((char) ('a' + ((i / 26) % 26)))
			.append((char) ('a' + (i % 26)))
			.append("\":[1,1]");
		try {
			Learned.check(new JSONObject("{\"words\":{" + many + "},\"pairs\":{}}"));
			Assert.fail("too many words");
		} catch (org.json.JSONException e) {}
		Learned.check(new JSONObject("{\"words\":{\"mot\":[1,1]},\"pairs\":{\"un mot\":[1,1]}}"));
	}

	/** What the settings of a preview, and those only code knows, may hold. */
	@Test
	public void judgedValues() throws Exception {
		open(1170);
		Object[][] bad = {
			{ Held.KEYS + "ergopti", "{" },
			{ Held.KEYS + "ergopti", 3 },
			{ Held.KEYS + "ergopti", "{\"KeyA\":3}" },
			{ Held.KEYS + "ergopti", "{\"KeyA\":[]}" },
			{ EmojiUses.COUNTS, 1 },
			{ EmojiUses.TONES, 1 },
			{ "dictation", 1 },
			{ "gesture_2_tap", 1 },
			{ "own_ergopti", 1 },
		};
		for (Object[] x : bad) Assert.assertFalse(x[0] + " " + x[1], Known.takes((String) x[0], x[1]));
		Assert.assertTrue(Known.takes(Held.KEYS + "ergopti", "{\"KeyA\":\"é è\"}"));
		Assert.assertTrue(Known.takes("gesture_2_tap", Bottom.TEXT + "=bonjour"));
		try {
			Store.prefs(new Worn(k, p.getAll())).edit();
			Assert.fail("a preview changes no setting");
		} catch (UnsupportedOperationException e) {}
	}

	/** A file that cannot be kept before the change stops everything, and says so. */
	@Test
	public void unreadableWayBack() throws Exception {
		open(1170);
		java.io.File kept = new java.io.File(k.getFilesDir(), "reglages-avant.json");
		Store.write(kept, "{");
		Map<String, ?> before = new HashMap<>(p.getAll());
		ask("Revenir aux réglages d’avant");
		Assert.assertTrue(ShadowToast.getTextOfLatestToast().startsWith("Rien n’a changé"));
		Assert.assertEquals(before, p.getAll());
	}
}

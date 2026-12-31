package keyboard;

import android.app.*;
import android.content.*;
import android.net.Uri;
import android.view.*;
import android.widget.TextView;
import java.io.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.shadows.*;

/** The files the user brings or takes away: settings, layouts, backgrounds and pictures. */
public class FilesTest extends Bench {

	static final int LAYOUT = 4,
		SAVE = 5,
		RESTORE = 6,
		SAVE_CONFIG = 22,
		GROUND = 1;

	Context app() {
		return RuntimeEnvironment.getApplication();
	}

	/** Brings this file to the page, as the picker of Android does. */
	String bring(Reglages a, int request, byte[] file) {
		Uri u = Uri.parse("content://files/" + request);
		Shadows.shadowOf(app().getContentResolver()).registerInputStream(u, new ByteArrayInputStream(file));
		ShadowToast.reset();
		a.onActivityResult(request, Activity.RESULT_OK, new Intent().setData(u));
		ShadowLooper.idleMainLooper();
		AlertDialog asks = ShadowAlertDialog.getLatestAlertDialog();
		if (request != RESTORE || asks == null || !asks.isShowing()) return String.valueOf(
			ShadowToast.getTextOfLatestToast()
		);
		// The settings of a file are shown before they are taken, and the page made again says that they were.
		final String[] said = new String[1];
		android.app.Application.ActivityLifecycleCallbacks made = new Made() {
			@Override
			public void onActivityResumed(Activity again) {
				said[0] = undone(again.getWindow().getDecorView());
			}
		};
		Application all = RuntimeEnvironment.getApplication();
		all.registerActivityLifecycleCallbacks(made);
		asks.getButton(DialogInterface.BUTTON_POSITIVE).performClick();
		ShadowLooper.idleMainLooper();
		all.unregisterActivityLifecycleCallbacks(made);
		return String.valueOf(said[0]);
	}

	/** What the bar of a window offers to take back. */
	static String undone(View w) {
		if (w instanceof UndoBar) return w.getVisibility() == View.VISIBLE
			? "" + ((TextView) ((UndoBar) w).getChildAt(0)).getText()
			: null;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			String s = undone(((ViewGroup) w).getChildAt(i));
			if (s != null) return s;
		}
		return null;
	}

	abstract static class Made implements Application.ActivityLifecycleCallbacks {

		@Override
		public void onActivityCreated(Activity a, android.os.Bundle b) {}

		@Override
		public void onActivityStarted(Activity a) {}

		@Override
		public void onActivityPaused(Activity a) {}

		@Override
		public void onActivityStopped(Activity a) {}

		@Override
		public void onActivitySaveInstanceState(Activity a, android.os.Bundle b) {}

		@Override
		public void onActivityDestroyed(Activity a) {}
	}

	static byte[] utf(String s) {
		return s.getBytes(java.nio.charset.StandardCharsets.UTF_8);
	}

	/** A layout of 26 letters, in the application's own format. */
	static String layout(String name, String first) throws JSONException {
		JSONObject rows = new JSONObject();
		for (char c = 'A'; c <= 'Z'; c++) rows.put(
			"Key" + c,
			new JSONArray().put(c == 'A' ? first : String.valueOf((char) (c + 32))).put(JSONObject.NULL)
		);
		return new JSONObject().put("name", name).put("rows", rows).put("dead", new JSONObject()).toString();
	}

	static String keylayout(String body) {
		return "<?xml version=\"1.1\" encoding=\"UTF-8\"?>\n<!DOCTYPE keyboard SYSTEM \"file://x.dtd\">\n" + body;
	}

	/** Two layouts are two files, whatever the writing of their names. */
	@Test
	public void namesOfLayouts() throws Exception {
		Set<String> ids = new HashSet<>();
		String[] names = {
			"Русская",
			"العربية",
			"日本語",
			"Ελληνικά",
			"Ma disposition",
			"Ma-disposition 2",
			"😀",
			"--",
			"Cle\u0301",
			"\u0301",
		};
		for (String n : names) {
			String id = Store.importLayout(app(), "", utf(layout(n, "é")));
			Assert.assertTrue(id, id.matches("own-[a-z0-9-]*"));
			Assert.assertTrue(n + " takes the place of another layout: " + id, ids.add(id));
		}
		Set<String> found = new HashSet<>();
		for (Store.Item t : Store.items(app())) if (ids.contains(t.id)) found.add(t.name);
		Assert.assertEquals(new HashSet<>(Arrays.asList(names)), found);
		// The same one again replaces itself.
		Assert.assertFalse(ids.add(Store.importLayout(app(), "", utf(layout("Русская", "à")))));
	}

	/** Brings a damaged file; what goes wrong is told once for all of them. */
	private void refused(Reglages a, int request, byte[] file, Map<String, ?> before, List<String> wrong) {
		String said;
		try {
			said = bring(a, request, file);
		} catch (RuntimeException e) {
			said = e.toString();
		}
		boolean kept = before.equals(Store.prefs(app()).getAll());
		if (kept && (said.startsWith("Rien n’a changé") || said.startsWith("Fichier refusé"))) return;
		wrong.add(
			new String(file, java.nio.charset.StandardCharsets.UTF_8) + " => " + said + (kept ? "" : " and changed settings")
		);
		SharedPreferences.Editor e = Store.prefs(app()).edit().clear();
		for (Map.Entry<String, ?> x : before.entrySet()) e.putInt(x.getKey(), (Integer) x.getValue());
		e.commit();
	}

	/** A file that is no layout and no settings changes nothing, and the page says why. */
	@Test
	public void damaged() throws Exception {
		Reglages a = page();
		Store.prefs(app()).edit().putInt("round", 7).commit();
		String good = Backup.write(app()),
			own = layout("Une", "é");
		String select =
			"<modifierMap id='m' defaultIndex='0'><keyMapSelect mapIndex='0'><modifier keys=''/></keyMapSelect></modifierMap>";
		String[] layouts = {
			"",
			"x",
			"{",
			"{}",
			"[]",
			"null",
			"{\"name\":\"a\"}",
			"{\"name\":\"a\",\"rows\":[],\"dead\":{}}",
			"{\"name\":\"a\",\"rows\":{},\"dead\":{}}",
			"{\"name\":\"a\",\"rows\":{\"KeyA\":[]},\"dead\":{}}",
			own.replace("\"dead\":{}", "\"dead\":{\"x\":3}"),
			"<a/>",
			"<keyboard/>",
			"<keyboard><layouts/></keyboard>",
			"<keyboard><layouts><layout modifiers='m' mapSet='s'/></layouts></keyboard>",
			"<keyboard><layouts><layout modifiers='m' mapSet='s'/></layouts>" + select + "</keyboard>",
			"<keyboard><layouts><layout modifiers='m' mapSet='s'/></layouts><modifierMap id='m'/></keyboard>",
			"<keyboard><keyMapSet id='s'><keyMap index='z'/></keyMapSet></keyboard>",
			"<keyboard><!-- never closed",
		};
		Map<String, ?> before = Store.prefs(app()).getAll();
		List<String> wrong = new ArrayList<>();
		for (String s : layouts)
			for (byte[] file : new byte[][] { utf(s), utf(keylayout(s)) }) {
				refused(a, LAYOUT, file, before, wrong);
			}
		String[] settings = {
			"",
			"{}",
			"[]",
			good.substring(0, good.length() / 2),
			good.replace("\"format\": 2", "\"format\": 3"),
			good.replace("\"layouts\": {}", "\"layouts\": {\"../evil\":" + own + "}"),
			good.replace("\"layouts\": {}", "\"layouts\": {\"own-a\":{}}"),
			good.replace("[phone]\\n", "[phone]\\nlayout = \\\"own-gone\\\"\\n"),
		};
		for (String s : settings) {
			Assert.assertNotEquals("the file is damaged", good, s);
			refused(a, RESTORE, utf(s), before, wrong);
		}
		Assert.assertEquals("", String.join("\n", wrong));
		Assert.assertEquals(0, Store.imported(app()).list().length);
	}

	/** The file of the computers leaves by its own name; one that comes back says, before it is taken, what it cannot give. */
	@Test
	public void computersFile() throws Exception {
		Reglages a = page();
		SharedPreferences p = Store.prefs(app());
		p.edit().putInt("round", 12).commit();
		a.show(Reglages.BACKUP);
		View line = says(a.getWindow().getDecorView(), Shared.Texts.BACKUP_CONFIG);
		while (!line.isClickable()) line = (View) line.getParent();
		line.performClick();
		Assert.assertEquals(
			ConfigFile.FILE,
			Shadows.shadowOf(a).getNextStartedActivityForResult().intent.getStringExtra(Intent.EXTRA_TITLE)
		);
		ByteArrayOutputStream file = new ByteArrayOutputStream();
		Uri u = Uri.parse("content://files/config");
		Shadows.shadowOf(app().getContentResolver()).registerOutputStream(u, file);
		a.onActivityResult(SAVE_CONFIG, Activity.RESULT_OK, new Intent().setData(u));
		String text = file.toString("UTF-8");
		Assert.assertTrue(text, text.contains("[phone]\nround = 12\n"));
		String[][] files = {
			{ "gone = 1\n", Shared.Texts.BACKUP_LEFT_ONE.replace("{names}", "phone.gone") },
			{
				"gone = 1\naway = 2\n",
				Shared.Texts.BACKUP_LEFT.replace("{count}", "2").replace("{names}", "phone.gone, phone.away"),
			},
			{ "gone =\n", Shared.Texts.BACKUP_BROKEN_ONE.replace("{lines}", "6") },
			{ "gone =\naway =\n", Shared.Texts.BACKUP_BROKEN.replace("{lines}", "6, 7") },
			{
				"gone = 1\naway =\n",
				Shared.Texts.BACKUP_LEFT_ONE.replace("{names}", "phone.gone") +
					"\n" +
					Shared.Texts.BACKUP_BROKEN_ONE.replace("{lines}", "7"),
			},
		};
		for (String[] f : files) {
			p.edit().putInt("round", 3).commit();
			bring(a, RESTORE, utf(text + f[0]));
			Assert.assertEquals(12, p.getInt("round", 0));
			String said = Options.words(ShadowAlertDialog.getLatestAlertDialog().getWindow().getDecorView());
			Assert.assertTrue(said, said.contains(f[1]));
		}
	}

	/** Everything the user set comes back on another phone, imported layouts and changed keys too. */
	@Test
	public void wholeBackup() throws Exception {
		Reglages a = page();
		SharedPreferences p = Store.prefs(app());
		bring(a, LAYOUT, utf(layout("À moi", "é")));
		String id = p.getString("layout", "");
		Assert.assertEquals("own-a-moi", id);
		p.edit()
			.putString("own_" + id, "{\"KeyB\":[\"ß\",null,null,null]}")
			.putString("mine", "adr = 1 rue de la Paix\\n75002\n")
			.putInt("tips", 5)
			.putBoolean("caps", false)
			.putString("theme", "dark")
			.commit();
		Map<String, ?> before = new HashMap<>(p.getAll());
		ByteArrayOutputStream file = new ByteArrayOutputStream();
		Uri u = Uri.parse("content://files/out");
		Shadows.shadowOf(app().getContentResolver()).registerOutputStream(u, file);
		a.onActivityResult(SAVE, Activity.RESULT_OK, new Intent().setData(u));
		Assert.assertEquals("Réglages exportés", ShadowToast.getTextOfLatestToast());
		// Another phone.
		p.edit().clear().putInt("height", 3).commit();
		for (File f : Store.imported(app()).listFiles()) Assert.assertTrue(f.delete());
		Assert.assertEquals("Réglages importés", bring(a, RESTORE, file.toByteArray()));
		Map<String, ?> after = new HashMap<>(p.getAll());
		Assert.assertEquals(before, after);
		start(1170);
		v.shift = 0;
		tap(0, "KeyA");
		tap(0, "KeyB");
		eq("éß");
		write(" adr ");
		eq("éß 1 rue de la Paix\n75002 ");
	}

	/** The settings of the versions before, with names nothing reads any more. */
	@Test
	public void olderBackup() throws Exception {
		Reglages a = page();
		String old =
			"{\"format\":1,\"booleans\":{\"words_fr\":false,\"caps\":false,\"family_rolls\":true,\"deadFold\":false}," +
			"\"numbers\":{\"min_word_length\":3,\"cost_other_edit\":40,\"round\":12,\"heightFold\":60}," +
			"\"texts\":{\"lastEmoji\":\"😀,😁\",\"layout\":\"azerty\",\"last\":\"azerty,ergopti\",\"shapeOpen\":\"corne\"," +
			"\"rowFold\":\"sym:1.5,gone:1,space:4,back:1.5,enter:1.5\",\"theme\":\"gone\",\"look\":\"gone\",\"style\":\"gone\"," +
			"\"centerOpen\":\"gone:1*2\",\"font\":\"gone\",\"third\":\"gone\",\"wordSign\":\"gone\",\"back\":\"image\"},\"layouts\":{}}";
		Assert.assertEquals("Réglages importés, sauf 10 que cette version ne connaît pas", bring(a, RESTORE, utf(old)));
		Assert.assertEquals(12, Store.prefs(app()).getInt("round", 0));
		Assert.assertEquals("corne", Store.prefs(app()).getString("shapeOpen", ""));
		for (int i = Reglages.MENU; i < Reglages.PAGES.length; i++) a.show(i);
		start(1170);
		v.shift = 0;
		chars("azerty");
		eq("azerty");
		shot(fr, "x");
		start(1838);
		shot(fr, "x");
	}

	/** Names, kinds and values that are none of this version's: { section, name, value }. */
	static Object[][] bad() throws JSONException {
		return new Object[][] {
			{ "numbers", "look", 5 },
			{ "numbers", "bar", 1 },
			{ "numbers", "round", 31 },
			{ "numbers", "round", -1 },
			{ "numbers", Offered.UNTIL, 3 },
			{ "numbers", "clipDays", 12 },
			{ "numbers", "round", 1L << 40 },
			{ "numbers", "round", 1.5 },
			{ "booleans", "round", true },
			{ "booleans", "unheard", true },
			{ "texts", "tips", "3" },
			{ "texts", "shapeFold", "round" },
			{ "texts", "lastFold", "up" },
			{ "texts", "theme", "mauve" },
			{ "texts", "back", "image" },
			{ "texts", "own_ergopti", "{" },
			{ "texts", "own_ergopti", "[]" },
			{ "texts", "own_ergopti", "{\"KeyJ\":\"x\"}" },
			{ "texts", "own_ergopti", "{\"KeyJ\":[\"x\"]}" },
			{ "texts", "own_ergopti", "{\"KeyJ\":[1,null,null,null]}" },
			{ "texts", "dictation", "nowhere" },
			{ "texts", "gesture_2_tap", "dance" },
			{ "texts", "on_shift_back", "" },
			{ "texts", "round", "wide" },
			{ "texts", "gifKey_giphy", "stolen" },
			{ "texts", "gifKey_other", "stolen" },
			{ "booleans", "gifs", true },
			{ "texts", "emojiTones", "👍" },
		};
	}

	/** One bad setting is left out and told; the others of the file are taken. */
	@Test
	public void unknownSettings() throws Exception {
		Reglages a = page();
		SharedPreferences p = Store.prefs(app());
		for (Object[] x : bad()) {
			p.edit().clear().putInt("space", 9).commit();
			JSONObject file = new JSONObject("{\"format\":1,\"booleans\":{},\"numbers\":{},\"texts\":{},\"layouts\":{}}");
			file.getJSONObject("numbers").put("space", 5);
			file.getJSONObject((String) x[0]).put((String) x[1], x[2]);
			String said = bring(a, RESTORE, utf(file.toString()));
			Assert.assertEquals(x[1] + " " + x[2], "Réglages importés, sauf 1 que cette version ne connaît pas", said);
			Assert.assertEquals(5, p.getInt("space", 0));
			Assert.assertFalse(x[1] + " " + x[2], p.contains((String) x[1]));
		}
	}

	/** What concerns this phone alone is neither written in a file nor changed by one. */
	@Test
	public void ownToThisPhone() throws Exception {
		SharedPreferences p = Store.prefs(app());
		p.edit().putBoolean("gifs", true).putString("gifKey_klipy", "mine").putInt("space", 5).commit();
		String file = Backup.write(app());
		Assert.assertFalse(file, file.contains("gif"));
		p.edit().putInt("space", 9).commit();
		Assert.assertEquals(0, Backup.read(app(), file));
		Assert.assertEquals(5, p.getInt("space", 0));
		Assert.assertTrue(p.getBoolean("gifs", false));
		Assert.assertEquals("mine", p.getString("gifKey_klipy", ""));
	}

	/** The emojis counted, in every damaged form: the keyboard and its page still open, and count again. */
	@Test
	public void countedBadly() throws Exception {
		SharedPreferences p = Store.prefs(app());
		for (String s : new String[] {
			"😀",
			"😀 1",
			"😀 a b",
			"😀 1 2;😁",
			" ",
			"😀 NaN 1",
			"😀 1 Infinity",
			"😀 1 2 3",
		}) {
			p.edit().clear().putString(EmojiUses.COUNTS, s).commit();
			start(1170);
			Assert.assertFalse(s, p.contains(EmojiUses.COUNTS));
			k.emojis();
			settle();
			k.onDestroy();
			new EmojiUses(p).use("🦊");
			Known.mend(app());
			Assert.assertTrue("what the keyboard counts is taken", new EmojiUses(p).score("🦊") > 0);
		}
	}

	/** Bad values already stored, by an older version or a damaged file: the keyboard starts and each is again the usual one. */
	@Test
	public void storedBadly() throws Exception {
		SharedPreferences p = Store.prefs(app());
		int tried = 0;
		for (Object[] x : bad()) {
			Object v = x[2] instanceof Double ? (Object) "1.5" : x[2];
			String name = (String) x[1];
			if (v.equals("stolen") || v.equals("image") || name.equals("unheard") || name.equals("gifs")) continue;
			SharedPreferences.Editor e = p.edit().clear().putInt("space", 5).putString("lastEmoji", "😀");
			if (v instanceof Integer) e.putInt(name, (Integer) v);
			else if (v instanceof Boolean) e.putBoolean(name, (Boolean) v);
			else if (v instanceof Long) e.putLong(name, (Long) v);
			else e.putString(name, (String) v);
			e.commit();
			start(1170);
			Assert.assertFalse(name, p.contains(name));
			Assert.assertEquals("the good ones stay", 5, p.getInt("space", 0));
			Assert.assertTrue("another version's too", p.contains("lastEmoji"));
			shot(fr, "x");
			k.value("a");
			Assert.assertEquals(name, 1, k.f.e.length());
			k.onDestroy();
			tried++;
		}
		Assert.assertTrue(tried > 18);
		p.edit().clear().putInt("theme", 4).commit();
		Reglages a = page();
		for (int i = Reglages.MENU; i < Reglages.PAGES.length; i++) a.show(i);
	}

	/** A picture, an animation, a film or something else behind the keys. */
	@Test
	public void backgrounds() throws Exception {
		Reglages a = page();
		start(1170);
		byte[] gif = Base64.getDecoder().decode("R0lGODlhAQABAIAAAP8AAAAAACH5BAAAAAAALAAAAAABAAEAAAICRAEAOw==");
		for (String[] s : new String[][] {
			{ "image/gif", "gif" },
			{ "image/png", "image" },
			{ "video" + "/mp4", "video" },
			{ null, "image" },
		}) {
			Uri u = Uri.parse("content://files/" + s[1]);
			Shadows.shadowOf(app().getContentResolver()).registerInputStream(u, new ByteArrayInputStream(gif));
			type = s[0];
			ShadowContentResolver.registerProviderInternal("files", new Types());
			a.onActivityResult(GROUND, Activity.RESULT_OK, new Intent().setData(u));
			ShadowLooper.idleMainLooper();
			Assert.assertEquals(s[1], Store.prefs(app()).getString("back", ""));
			Assert.assertEquals("the keys let it through", 60, Store.prefs(app()).getInt("solid", 100));
			Assert.assertEquals(gif.length, Fond.file(app()).length());
			lay();
			shot(fr, "x");
			chars("a");
			k.onFinishInputView(false);
			k.onStartInputView(k.i, true);
		}
		// Taken away or damaged since, the keyboard still opens.
		for (String kind : new String[] { "gif", "image", "video" })
			for (boolean gone : new boolean[] { false, true }) {
				if (gone) Fond.file(app()).delete();
				else Store.write(Fond.file(app()), "not a picture");
				Store.prefs(app())
					.edit()
					.putString("back", kind)
					.putLong("backAt", gone ? 1 : 2)
					.commit();
				ShadowLooper.idleMainLooper();
				lay();
				shot(fr, "x");
			}
	}

	static String type;

	static class Types extends ContentProvider {

		public boolean onCreate() {
			return true;
		}

		public String getType(Uri u) {
			return type;
		}

		public android.database.Cursor query(Uri u, String[] p, String s, String[] a, String o) {
			return null;
		}

		public Uri insert(Uri u, ContentValues c) {
			return null;
		}

		public int delete(Uri u, String s, String[] a) {
			return 0;
		}

		public int update(Uri u, ContentValues c, String s, String[] a) {
			return 0;
		}
	}

	/** Another application may read the screenshot given to it, its name and size, and nothing else at all. */
	@Test
	public void shared() throws Exception {
		Partage p = Robolectric.setupContentProvider(Partage.class);
		File now = new File(app().getCacheDir(), "given-3.png"),
			kept = new File(Clips.pictures(app()), "capture-12.jpg");
		kept.getParentFile().mkdirs();
		Store.write(now, "12345");
		Store.write(kept, "123");
		for (File f : new File[] { now, kept }) {
			Uri u = Partage.uri(app(), f);
			android.database.Cursor c = p.query(u, null, null, null, null);
			Assert.assertTrue(c.moveToFirst());
			Assert.assertEquals(f.getName(), c.getString(0));
			Assert.assertEquals(f.length(), c.getLong(1));
			c.close();
			try (android.os.ParcelFileDescriptor d = p.openFile(u, "rw")) {
				new FileOutputStream(d.getFileDescriptor()).write(1);
				Assert.fail("written");
			} catch (IOException e) {
				// Read-only, whatever was asked.
			}
		}
		Assert.assertEquals("image/png", p.getType(Uri.parse("content://x/capture.png")));
		Assert.assertEquals("image/jpeg", p.getType(Uri.parse("content://x/capture-1.jpg")));
		Assert.assertEquals("image/webp", p.getType(Uri.parse("content://x/capture.webp")));
		for (String s : new String[] {
			"",
			"/",
			"/clavier.xml",
			"/..%2Fshared_prefs%2Fclavier.xml",
			"/capture.png%2F..%2Fa",
			"/capture-x.png",
		})
			Assert.assertNull(s, p.query(Uri.parse("content://x" + s), null, null, null, null));
		Uri any = Partage.uri(app(), now);
		for (int i = 0; i < 3; i++) try {
			if (i == 0) p.insert(any, null);
			if (i == 1) p.delete(any, null, null);
			if (i == 2) p.update(any, null, null, null);
			Assert.fail();
		} catch (UnsupportedOperationException e) {}
	}
}

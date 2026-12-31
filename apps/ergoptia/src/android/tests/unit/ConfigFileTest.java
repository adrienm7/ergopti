package keyboard;

import android.content.Context;
import android.content.SharedPreferences;
import java.io.File;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.TimeUnit;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowLooper;

/** config.toml: written as the computers write theirs, and the truth of what the keyboard reads. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class ConfigFileTest {

	private static final String STAMP = "[_meta]\nschema_version = " + Shared.Config.VERSION + "\n";

	private final Context app = RuntimeEnvironment.getApplication();

	private static JSONArray vectors(String name) throws Exception {
		String s = new String(Files.readAllBytes(Paths.get(System.getProperty("ergopti.corpus"), "toml", name)), "UTF-8");
		return new JSONObject(s).getJSONArray("vectors");
	}

	private SharedPreferences settings() {
		return Store.prefs(app);
	}

	private String file() throws Exception {
		return Store.text(ConfigFile.file(app));
	}

	/** Waits until the settings that were just changed are in the file. */
	private void settle() throws Exception {
		ShadowLooper.idleMainLooper(1, TimeUnit.SECONDS);
		ConfigFile.idle();
		ShadowLooper.idleMainLooper();
	}

	private void open() throws Exception {
		ConfigFile.open(app);
		settle();
	}

	// ----- The format of the computers -----

	/** These replace a whole table by one value, which no setting of a phone does. */
	private static final Set<String> TABLES = new HashSet<String>(
		Arrays.asList(
			"empty-header-table-deleted-comments-kept",
			"header-table-descendants-and-interleaved-blocks-replaced-by-scalar",
			"header-table-without-parent-header-deleted"
		)
	);

	private static Object value(Object v) throws JSONException {
		if (v instanceof Integer) return ((Integer) v).longValue();
		if (!(v instanceof JSONObject)) return v;
		String n = ((JSONObject) v).getString("$number");
		return n.matches("-?\\d+") ? (Object) Long.valueOf(n) : Double.valueOf(n);
	}

	/** The writer of the computers and this one make the same bytes, but for the files a computer refuses whole. */
	@Test
	public void writesAsTheComputersDo() throws Exception {
		JSONArray all = vectors("batch_write_vectors.json");
		int ran = 0;
		for (int i = 0; i < all.length(); i++) {
			JSONObject v = all.getJSONObject(i),
				expect = v.getJSONObject("expect");
			if (!expect.getBoolean("ok") || !expect.has("content") || TABLES.contains(v.getString("id"))) continue;
			Toml t = new Toml(v.getString("source"));
			JSONArray rows = v.getJSONArray("rows");
			for (int r = 0; r < rows.length(); r++) {
				JSONObject row = rows.getJSONObject(r);
				Toml table = new Toml("[" + row.getString("section") + "]\nkey = 0\n");
				// A section with a sign no bare name takes, as Lua gives it, has no quotes: its dots alone cut it.
				List<String> path = new ArrayList<String>(
					table.entries.isEmpty() ? Toml.path(row.getString("section") + ".key") : table.entries.get(0).path
				);
				path.remove(path.size() - 1);
				path.add(row.getString("key"));
				t = t.with(path, row.optBoolean("delete") ? null : value(row.get("value")));
			}
			Assert.assertEquals(v.getString("id"), expect.getString("content"), t.text);
			ran++;
		}
		Assert.assertTrue("cases: " + ran, ran > 80);
	}

	/** A line that says nothing costs that line, whatever it opens. */
	@Test
	public void aBrokenLineCostsItself() throws Exception {
		JSONArray all = vectors("broken_line_vectors.json");
		for (int i = 0; i < all.length(); i++) {
			JSONObject v = all.getJSONObject(i);
			String s = v.getString("toml");
			Toml t = new Toml(s);
			Assert.assertEquals(v.getString("id"), 1L, t.get(Arrays.asList("seen", "after")));
			int junk = s.split("junk", -1).length - 1;
			Assert.assertEquals(v.getString("id"), junk, t.broken.size());
			for (int line : t.broken) Assert.assertTrue(s.split("\n")[line - 1].startsWith("junk"));
		}
	}

	@Test
	public void readsTheIntegersOfTheComputers() throws Exception {
		JSONArray all = vectors("integer_range_vectors.json");
		for (int i = 0; i < all.length(); i++) {
			JSONObject v = all.getJSONObject(i);
			Toml t = new Toml(v.getString("toml"));
			String id = v.getString("id");
			if (v.has("integer")) Assert.assertEquals(id, Long.valueOf(v.getString("integer")), t.get(Arrays.asList("n")));
			if (v.has("refused_line")) Assert.assertEquals(id, v.getInt("refused_line"), (int) t.broken.get(0));
		}
	}

	/** A table whose name is damaged takes its values with it: they would go to the table before. */
	@Test
	public void aBrokenTableGivesNothingToItsNeighbor() {
		Toml t = new Toml("[a]\nx = 1\n[b\ny = 2\n[c]\nz = 3\n");
		Assert.assertEquals(2, t.entries.size());
		Assert.assertEquals(Arrays.asList(3, 4), t.broken);
	}

	@Test
	public void everyTextComesBack() {
		for (String s : new String[] { "", "« é »", "a\"b\\c", "a\nb\tc\r", "\u0001\u007f", "😀", "# [x] = {" }) {
			List<String> path = Arrays.asList("a", "b.c d");
			Assert.assertEquals(s, new Toml(new Toml("").with(path, s).text).get(path));
		}
	}

	/** A setting of the shared cases as this phone keeps it: a color is a number here. */
	private static Object held(String name, Object v) {
		return v instanceof String && Known.isColor(name)
			? (Object) (0xff000000 | Integer.parseInt(((String) v).substring(1), 16))
			: v;
	}

	private static Map<String, Object> held(JSONObject settings) throws JSONException {
		Map<String, Object> r = new HashMap<String, Object>();
		for (java.util.Iterator<String> i = settings.keys(); i.hasNext(); ) {
			String name = i.next();
			r.put(name, held(name, settings.get(name)));
		}
		return r;
	}

	private static List<String> list(JSONArray a) throws JSONException {
		List<String> r = new ArrayList<String>();
		for (int i = 0; i < a.length(); i++) r.add(a.get(i).toString());
		return r;
	}

	/** The cases iOS answers too. */
	@Test
	public void bothPhonesMakeTheSameFile() throws Exception {
		JSONObject all = new JSONObject(published("config_vectors.json"));
		JSONArray written = all.getJSONArray("written"),
			read = all.getJSONArray("read");
		for (int i = 0; i < written.length(); i++) {
			JSONObject v = written.getJSONObject(i);
			Assert.assertEquals(
				v.getString("id"),
				v.getString("after").replace("{version}", String.valueOf(Shared.Config.VERSION)),
				ConfigFile.written(v.getString("before"), held(v.getJSONObject("settings")))
			);
		}
		for (int i = 0; i < read.length(); i++) {
			JSONObject v = read.getJSONObject(i);
			ConfigFile.Said said = new ConfigFile.Said(new Toml(v.getString("file")));
			Assert.assertEquals(v.getString("id"), held(v.getJSONObject("settings")), said.settings);
			Assert.assertEquals(v.getString("id"), list(v.getJSONArray("unknown")), said.unknown);
			Assert.assertEquals(v.getString("id"), list(v.getJSONArray("broken")).toString(), said.broken.toString());
		}
	}

	/** A value read, then written again; one that cannot be read costs its line. */
	@Test
	public void bothPhonesReadTheSameValues() throws Exception {
		JSONArray all = new JSONObject(published("config_vectors.json")).getJSONArray("values");
		List<String> at = Arrays.asList("t", "v");
		for (int i = 0; i < all.length(); i++) {
			JSONObject v = all.getJSONObject(i);
			String said = v.getString("said");
			Toml t = new Toml("[t]\nv = " + said);
			Object read = t.get(at);
			Assert.assertEquals(said, v.has("kept"), read != null);
			if (read == null) Assert.assertEquals(said, 2, (int) t.broken.get(0));
			else Assert.assertEquals(said, "[t]\nv = " + v.getString("kept") + "\n", new Toml("").with(at, read).text);
		}
	}

	/** One value put in a file, or taken away. */
	@Test
	public void bothPhonesWriteTheSameLines() throws Exception {
		JSONArray all = new JSONObject(published("config_vectors.json")).getJSONArray("lines");
		for (int i = 0; i < all.length(); i++) {
			JSONObject v = all.getJSONObject(i);
			Object value = v.has("value") ? value(v.get("value")) : null;
			Assert.assertEquals(
				v.getString("id"),
				v.getString("after"),
				new Toml(v.getString("before")).with(list(v.getJSONArray("at")), value).text
			);
		}
	}

	/** A color that lets something show through keeps how much. */
	@Test
	public void aColorThatShowsThrough() {
		Map<String, Object> color = new HashMap<String, Object>();
		color.put("cHot", 0x806cb6ff);
		String s = ConfigFile.written("", color);
		Assert.assertTrue(s, s.endsWith("[phone]\nc_hot = \"#806cb6ff\"\n"));
		Assert.assertEquals(color, new ConfigFile.Said(new Toml(s)).settings);
		Assert.assertFalse(new ConfigFile.Said(new Toml(s)).isNothing());
		Assert.assertFalse(new ConfigFile.Said(new Toml("[other]\nx = 1\n")).isNothing());
		Assert.assertTrue(new ConfigFile.Said(new Toml("junk\n")).isNothing());
	}

	/** A file that does not open leaves the settings as they are, and one that cannot be replaced is told in the log. */
	@Test
	public void aFileThatCannotBeUsed() throws Exception {
		settings().edit().putInt("round", 12).commit();
		File f = ConfigFile.file(app);
		// A folder in its place, which no file replaces.
		Assert.assertTrue(new File(f, "in").mkdirs());
		ConfigFile.write(app);
		Assert.assertTrue(told("not written"));
		Assert.assertEquals(12, settings().getInt("round", 0));
		Assert.assertTrue(new File(f, "in").delete() && f.delete());
		Files.write(f.toPath(), "[phone]\nround = 9\n".getBytes("UTF-8"));
		Assert.assertTrue(f.setReadable(false));
		// The administrator of a machine reads everything.
		org.junit.Assume.assumeFalse(f.canRead());
		ConfigFile.open(app);
		Assert.assertTrue(told("unreadable"));
		Assert.assertEquals(12, settings().getInt("round", 0));
		Assert.assertTrue(f.setReadable(true));
	}

	private static boolean told(String what) {
		for (org.robolectric.shadows.ShadowLog.LogItem l : org.robolectric.shadows.ShadowLog.getLogsForTag("Clavier"))
			if (l.msg.contains(what) && l.type == android.util.Log.ERROR) return true;
		return false;
	}

	// ----- The names -----

	@Test
	public void theNamesOfAFile() {
		String[][] all = {
			{ "backWords", "back_words" },
			{ "Round", "round" },
			{ "row_Fold", "row_fold" },
			{ "x2A", "x2_a" },
		};
		for (String[] n : all) Assert.assertEquals(n[1], ConfigFile.snake(n[0]));
	}

	/** Two settings in one place would overwrite each other, and one the file cannot name would be lost. */
	@Test
	public void everySettingHasItsPlace() throws Exception {
		Map<List<String>, String> places = new HashMap<List<String>, String>();
		List<String> names = new ArrayList<String>(Known.names());
		names.addAll(
			Arrays.asList("family_rolls", "app.com.example.chat.layout", "words_fr", "gesture_2_up", "combo_ctrl+a")
		);
		for (String n : names) {
			if (!ConfigFile.holds(n)) continue;
			List<String> path = ConfigFile.path(n);
			Assert.assertNull(n + " and " + places.get(path), places.put(path, n));
			// What names a key of a keyboard keeps the name of that key: Semicolon.
			if (path.size() == 2) Assert.assertTrue(path.get(1), path.get(1).matches("[a-z0-9_]+"));
		}
		Assert.assertEquals(
			Arrays.asList("phone", "apps", "com.example.chat", "layout"),
			ConfigFile.path(names.get(names.size() - 4))
		);
	}

	/** What a person would not want in a file they show, or what is no setting. */
	@Test
	public void privateThingsStayOut() throws Exception {
		settings()
			.edit()
			.putString("gifKey_klipy", "secret")
			.putString(Mails.KNOWN, "a@example.com 3")
			.putString("mine", "adr = 1 rue de la Paix\n")
			.putString("note", "copied")
			.putString("own_azerty", "{\"KeyA\":[\"é\",null,null,null]}")
			.putBoolean("own_bepo", true)
			.putInt("round", 12)
			.commit();
		Assert.assertEquals(STAMP + "\n[phone]\nround = 12\n", ConfigFile.text(app));
		String all = Backup.write(app);
		Assert.assertTrue("a backup carries the keys of the user", all.contains("own_azerty"));
		Assert.assertFalse("and nothing that is none", all.contains("own_bepo"));
		for (String s : new String[] { "secret", "a@example.com", "copied" }) Assert.assertFalse(s, all.contains(s));
	}

	/** A file somebody else wrote changes nothing that stays on this phone, a key or the network first of all. */
	@Test
	public void aFileChangesNothingThatStaysHere() {
		String[] all = { Web.ON, "gifKey_klipy", Memes.COUNT, "note", "mine", "workflows", "own_azerty", "long_KeyA" };
		for (String name : all)
			for (Object v : new Object[] { true, 1L, "x" }) {
				ConfigFile.Said s = new ConfigFile.Said(new Toml("").with(ConfigFile.path(name), v));
				Assert.assertEquals(name, "{} 1", s.settings + " " + s.unknown.size());
			}
	}

	// ----- The file of the phone -----

	@Test
	public void onlyWhatChangedIsWritten() throws Exception {
		open();
		Assert.assertEquals(STAMP, file());
		settings().edit().putInt("clipDays", 7).putInt("backWordsAfter", 1500).putInt("cHot", 0xff6cb6ff).commit();
		settle();
		Assert.assertEquals(
			STAMP + "\n[phone]\nc_hot = \"#6cb6ff\"\nback_words_after = 1500\n\n[clipboard]\ndays = 7\n",
			file()
		);
		// Back to its usual value: it leaves the file, and the phone forgets that it was chosen.
		settings().edit().putInt("backWordsAfter", Shared.Defaults.BACK_WORDS_AFTER).commit();
		settle();
		Assert.assertFalse(file(), file().contains("back_words_after"));
		Assert.assertFalse(settings().contains("backWordsAfter"));
		Assert.assertEquals(7, settings().getInt("clipDays", 0));
	}

	/** What follows another setting until it is chosen says something even with the value it has by itself. */
	@Test
	public void aChoiceThatFollowsAnotherStays() throws Exception {
		open();
		settings()
			.edit()
			.putInt("height_flatFold", Shared.Defaults.HEIGHT_FLAT)
			.putString("last", Shared.Defaults.LAST)
			.commit();
		settle();
		Assert.assertTrue(settings().contains("height_flatFold"));
		Assert.assertTrue(settings().contains("last"));
		Assert.assertTrue(file(), file().contains("height_flat_fold = "));
	}

	/** The file is the truth: another one is taken whole when the keyboard starts. */
	@Test
	public void anotherFileIsRead() throws Exception {
		open();
		settings().edit().putInt("round", 12).putString("mine", "a = b\n").commit();
		settle();
		Store.write(ConfigFile.file(app), "# mine\n[phone]\nspace = 9 # wide\ncaps = \njunk {\n\n[clipboard]\ndays = 7\n");
		open();
		Assert.assertEquals(9, settings().getInt("space", 0));
		Assert.assertEquals(7, settings().getInt("clipDays", 0));
		Assert.assertFalse(settings().contains("round"));
		Assert.assertEquals("a = b\n", settings().getString("mine", ""));
		settings().edit().putInt("space", 8).commit();
		settle();
		Assert.assertEquals("# mine\n[phone]\nspace = 8 # wide\ncaps = \njunk {\n\n[clipboard]\ndays = 7\n", file());
	}

	/** Starting costs the date of a file: neither it nor the settings are read when nothing moved. */
	@Test
	public void theSameFileIsNotReadAgain() throws Exception {
		open();
		settings().edit().putInt("round", 12).commit();
		settle();
		File f = ConfigFile.file(app);
		long when = f.lastModified();
		byte[] same = file().replace("round = 12", "round = 13").getBytes("UTF-8");
		Files.write(f.toPath(), same);
		Assert.assertTrue(f.setLastModified(when));
		ConfigFile.open(app);
		Assert.assertEquals(12, settings().getInt("round", 0));
	}

	/** The phone stopped before the file was written: the choice is not lost. */
	@Test
	public void aChoiceBeforeTheEndIsWritten() throws Exception {
		open();
		settings().edit().putInt("round", 12).commit();
		// Nothing had time to be written.
		Assert.assertEquals(STAMP, file());
		open();
		Assert.assertEquals(12, settings().getInt("round", 0));
		Assert.assertTrue(file().contains("round = 12"));
	}

	/** What only code knows of a setting leaves the file as well when the user comes back to it. */
	@Test
	public void backToTheUsualValue() throws Exception {
		open();
		settings()
			.edit()
			.putBoolean("tool0", true)
			.putString("gesture_2_up", "undo")
			.putString("shape" + Mode.SPLIT.key, "iso")
			.putString("app.org.site.correct", "off")
			.commit();
		settle();
		Assert.assertTrue(file(), file().contains("tool0 = true") && file().contains("correct = \"off\""));
		for (String name : new String[] { "tool0", "gesture_2_up", "shape" + Mode.SPLIT.key, "app.org.site.correct" }) {
			Object usual = ConfigFile.usual(name);
			if (usual instanceof Boolean) settings()
				.edit()
				.putBoolean(name, (Boolean) usual)
				.commit();
			else settings()
				.edit()
				.putString(name, (String) usual)
				.commit();
		}
		settle();
		// The header of the application stays, empty, as the computers leave theirs.
		Assert.assertEquals("{}", new ConfigFile.Said(new Toml(file())).settings.toString());
		Assert.assertEquals("{}", settings().getAll().toString());
	}

	/** What the file takes with it changes no value: the keyboard, told of it, would close the accents that are open. */
	@Test
	public void writingRedrawsNothing() throws Exception {
		open();
		final List<String> told = new ArrayList<String>();
		android.content.SharedPreferences.OnSharedPreferenceChangeListener l = (p, name) -> {
			if (!ConfigFile.settling) told.add(name);
		};
		settings().registerOnSharedPreferenceChangeListener(l);
		settings()
			.edit()
			.putInt("round", (Integer) ConfigFile.usual("round"))
			.commit();
		settle();
		Assert.assertFalse(settings().contains("round"));
		Assert.assertEquals("[round]", told.toString());
	}

	// ----- From the versions before -----

	/**
	 * What version 0.50.0 left on a phone and in a backup: every setting of its pages changed, one in seven to the value
	 * it had anyway. The version itself wrote both; 0.49.0 writes the same bytes.
	 */
	private static String published(String name) throws Exception {
		return new String(Files.readAllBytes(Paths.get(System.getProperty("ergopti.touch"), name)), "UTF-8");
	}

	private static Map<String, Object> stored() throws Exception {
		Map<String, Object> all = new HashMap<String, Object>();
		org.w3c.dom.NodeList l = javax.xml.parsers.DocumentBuilderFactory.newInstance()
			.newDocumentBuilder()
			.parse(new java.io.ByteArrayInputStream(published("settings_0_50_0.xml").getBytes("UTF-8")))
			.getDocumentElement()
			.getElementsByTagName("*");
		for (int i = 0; i < l.getLength(); i++) {
			org.w3c.dom.Element e = (org.w3c.dom.Element) l.item(i);
			String v = e.getAttribute("value"),
				kind = e.getTagName();
			all.put(
				e.getAttribute("name"),
				kind.equals("string")
					? e.getTextContent().replaceFirst("\n +$", "\n") // Android indents its closing tag after a text that ends a line.
					: kind.equals("boolean")
						? (Object) Boolean.valueOf(v)
						: kind.equals("long")
							? (Object) Long.valueOf(v)
							: Integer.valueOf(v)
			);
		}
		Assert.assertTrue(all.size() > 150);
		return all;
	}

	/** Every choice of these settings is still what the keyboard reads: stored, or the value the setting has by itself. */
	private void holdsAll(Map<String, Object> old) {
		for (Map.Entry<String, Object> e : old.entrySet()) {
			Object now = settings().getAll().get(e.getKey());
			Assert.assertEquals(e.getKey(), e.getValue(), now == null ? ConfigFile.usual(e.getKey()) : now);
		}
	}

	/** The settings of the last version that was given out go to the file once, and none is lost. */
	@Test
	public void thePublishedVersion() throws Exception {
		Map<String, Object> old = stored();
		Worn.put(settings(), old);
		open();
		holdsAll(old);
		String file = file();
		for (String secret : new String[] { "not-a-real-key", "nobody@", "rue de la Paix" })
			Assert.assertFalse(file.contains(secret));
		ConfigFile.Said said = new ConfigFile.Said(new Toml(file));
		Assert.assertEquals("[]", said.unknown.toString());
		int chosen = 0;
		for (Map.Entry<String, Object> e : old.entrySet()) {
			boolean goes =
				ConfigFile.holds(e.getKey()) &&
				Known.takes(e.getKey(), e.getValue()) &&
				!e.getValue().equals(ConfigFile.usual(e.getKey()));
			Assert.assertEquals(e.getKey(), goes ? e.getValue() : null, said.settings.get(e.getKey()));
			chosen += goes ? 1 : 0;
		}
		Assert.assertEquals(chosen, said.settings.size());
		// The next starts find it done.
		long when = ConfigFile.file(app).lastModified();
		open();
		Assert.assertEquals(file, file());
		Assert.assertEquals(when, ConfigFile.file(app).lastModified());
		holdsAll(old);
	}

	@Test
	public void aPublishedBackup() throws Exception {
		open();
		String backup = published("backup_0_50_0.json");
		// A name no version has any more: 0.50.0 wrote all it had kept.
		Assert.assertEquals("[min_word_length]", Backup.plan(app, backup).left.toString());
		Backup.read(app, backup);
		settle();
		Map<String, Object> old = stored();
		for (String here : new ArrayList<String>(old.keySet()))
			if (Backup.local(here) || !Known.takes(here, old.get(here))) old.remove(here);
		holdsAll(old);
	}

	// ----- To and from a computer -----

	private static final String COMPUTER =
		"[_meta]\nschema_version = 33\n\n[script]\nlocale = \"fr\"\n\n[hotstrings]\ntrigger_char = \"★\"\n\n" +
		"[hotstrings.dictionary]\ncorrect = \"offer\"\nlearn_times = 4\n\n[hotstrings.groups]\nrolls = true\n\n" +
		"[clipboard]\ndays = 7\nclean_links = true\n";

	/** The file of a computer brings what the phone knows, names the rest, and leaves the other settings alone. */
	@Test
	public void theFileOfAComputer() throws Exception {
		open();
		settings().edit().putInt("round", 12).commit();
		Backup.Plan plan = Backup.plan(app, COMPUTER);
		Assert.assertEquals(
			Arrays.asList("script.locale", "hotstrings.trigger_char", "hotstrings.dictionary.learn_times"),
			plan.left
		);
		plan.apply(app);
		settle();
		Assert.assertEquals("offer", settings().getString("correct", ""));
		Assert.assertTrue(settings().getBoolean("family_rolls", false));
		Assert.assertTrue(settings().getBoolean("clipClean", false));
		Assert.assertEquals(7, settings().getInt("clipDays", 0));
		Assert.assertEquals(12, settings().getInt("round", 0));
	}

	@Test
	public void whatIsNoSettingsFile() throws Exception {
		for (String s : new String[] { "", "hello", "\u0000\u0001PNG" })
			try {
				Backup.plan(app, s);
				Assert.fail(s);
			} catch (JSONException e) {}
	}

	/** A backup holds the file with its comments, and puts it back as it was. */
	@Test
	public void aBackupCarriesIt() throws Exception {
		open();
		String mine = STAMP + "\n[phone]\n# My eyes.\ntext = 130\n\n[llm]\nenabled = true\n";
		Store.write(ConfigFile.file(app), mine);
		open();
		String kept = Backup.write(app);
		settings().edit().clear().commit();
		ConfigFile.write(app, "");
		Assert.assertEquals(STAMP, file());
		Assert.assertEquals(1, Backup.read(app, kept));
		Assert.assertEquals(mine, file());
		Assert.assertEquals(130, settings().getInt("text", 0));
	}
}

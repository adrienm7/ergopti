package keyboard;

import android.view.inputmethod.ExtractedText;
import android.view.inputmethod.ExtractedTextRequest;
import ergopti.taphold.TapHoldData;
import java.io.File;
import java.io.IOException;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;

/** The layer files of the user when something is wrong with them, and what is asked of a field that says little. */
public class LayerEdgesTest extends Bench {

	private static final String LAYOUT = "ergopti";

	private static HeldLayer layer(String keys) throws JSONException {
		return new HeldLayer(
			new LayerFile(
				new JSONObject("{\"_meta\":{\"schema_version\":1},\"layers\":{\"nav\":{\"all\":" + keys + "}}}"),
				Shared.Navigation.READS
			)
		);
	}

	private static String changed(String toml) {
		return HeldLayer.read(toml).changed(Shared.Navigation.LAYER, Collections.<String, String>emptyMap());
	}

	private interface Try {
		void run() throws Exception;
	}

	private static void fails(Class<? extends Exception> how, Try what) throws Exception {
		try {
			what.run();
		} catch (Exception e) {
			Assert.assertEquals(how, e.getClass());
			return;
		}
		Assert.fail(how.getName());
	}

	// ----- Reading and writing -----

	@Test
	public void whatIsNoLayerFile() throws Exception {
		for (String bad : new String[] {
			"a = 1\u0001",
			"a = 1\u007f",
			"[a]\n[a]",
			"[a] b",
			"{ = 1",
			"\u00e9 = 1",
			"a = \"\\u00g0\"",
			"a = \"\\u00\uff11\uff11\"",
			"a = \"\\UFFFFFFFF\"",
			"a = \"\\U00110000\"",
			"a = \"\\u0000\"",
			"a = \"\\ud800\"",
		})
			Assert.assertFalse(bad, HeldLayer.read(bad).isWritable());
		fails(IllegalStateException.class, () -> changed("[layers"));
		fails(IllegalArgumentException.class, () -> new LayerFile("", "amiga"));
	}

	@Test
	public void whatAFileSaysStays() {
		String all = changed(
			"[_meta]\nschema_version = 1\n\tof_mine =\ttrue\nnot = false\nhalf = 0.5\nfar = 1e30\nBig_Z-9 = 12\n" +
				"name = \"a\\\"b\\\\c\\u0001\\u007F\\uE000\"\n[layers]\nloose = 3\n[layers.other]\nnone = 2\n[layers.other.all]\nKeyA = \"enter\"\n"
		);
		for (String line : new String[] {
			"\"of_mine\" = true",
			"\"not\" = false",
			"\"half\" = 0.5",
			"\"far\" = 1.0E30",
			"\"Big_Z-9\" = 12",
			"\"name\" = \"a\\\"b\\\\c\\u0001\\u007F\uE000\"",
			"KeyA",
		})
			Assert.assertTrue(line + " in " + all, all.contains(line));
		Assert.assertFalse(all, all.contains("loose"));
		Assert.assertEquals("written twice, it is the same", all, changed(all));
	}

	/** An action of one system only: the others leave its key alone, and say why. */
	@Test
	public void anActionOfAnotherSystem() {
		String file = "[_meta]\nschema_version = 1\n[layers.nav.linux]\nKeyA = \"spotlight\"\n";
		LayerFile read = new LayerFile(file, Shared.Navigation.READS);
		Assert.assertTrue("" + read.errors, read.errors.toString().contains("spotlight") || !read.errors.isEmpty());
		Assert.assertNull(new HeldLayer(read).of("KeyA", false));
	}

	// ----- What a key does -----

	@Test
	public void whatIsSaidOfAKey() throws Exception {
		start(1170);
		HeldLayer all = layer(
			"{\"KeyA\":\"keystroke:ctrl+shift+F5,F6\",\"KeyB\":\"repeat_count:3\",\"KeyC\":\"phone:fly\",\"KeyD\":\"none\",\"KeyE\":\"arrow_left\"}"
		);
		Assert.assertEquals("Ctrl + Maj + F5, F6", Navigation.said(k, all.of("KeyA", false)));
		Assert.assertTrue(Navigation.said(k, all.of("KeyB", false)).contains("3"));
		Assert.assertEquals(HeldLayer.reason(Shared.Navigation.UNKNOWN), Navigation.said(k, all.of("KeyC", false)));
		Assert.assertEquals(Shared.Navigation.LETTER, Navigation.said(k, all.of("KeyF", false)));
		final List<String> done = new ArrayList<String>();
		Deeds deeds = new Deeds(
			new Deeds.Doer() {
				public void act(String action) {
					done.add(action);
				}

				public void chord(String keys) {
					done.add(keys);
				}
			}
		);
		for (String code : new String[] { "KeyF", "KeyC", "KeyD", "KeyA" }) {
			deeds.play(all.of(code, false), false);
			DeedLook look = new DeedLook(k, v.colors, all.of(code, false));
			Assert.assertNull(look.icon);
			Assert.assertEquals(code, code.equals("KeyA"), look.text != null);
		}
		Assert.assertEquals("[ctrl+shift+F5, F6]", done.toString());
		Assert.assertNotNull(new DeedLook(k, v.colors, all.of("KeyE", false)).icon);
		// A key another one would borrow from, when both have something.
		for (int i = 0; i < Shared.Navigation.BORROWS_CODE.length; i++) {
			String to = Shared.Navigation.BORROWS_CODE[i],
				from = Shared.Navigation.BORROWS_FROM[i];
			Assert.assertEquals(
				2,
				layer("{\"" + to + "\":\"arrow_left\",\"" + from + "\":\"arrow_right\"}")
					.codes()
					.size()
			);
			Assert.assertTrue(
				layer("{\"" + from + "\":\"arrow_right\"}")
					.codes()
					.contains(to)
			);
			Assert.assertFalse(layer("{\"KeyA\":\"arrow_right\"}").codes().contains(to));
		}
	}

	@Test
	public void theNamesASettingTakes() {
		Assert.assertTrue(Known.takes(Navigation.EVERYWHERE, "own-a"));
		Assert.assertTrue(Known.takes(Navigation.EVERYWHERE, "ergopti"));
		Assert.assertFalse(Known.takes(Navigation.EVERYWHERE, 3));
		Assert.assertFalse(Known.takes(Navigation.EVERYWHERE, "../x"));
	}

	// ----- The files of the user -----

	@Test
	public void whichFileServes() throws Exception {
		start(1170);
		String shipped = Navigation.text(k, Shared.Navigation.FILE);
		Assert.assertEquals("", Navigation.text(k, Navigation.NONE));
		Assert.assertEquals(shipped, Navigation.text(k, "own-gone"));
		Assert.assertEquals("a layer of a later version", shipped, Navigation.text(k, "later"));
		set(Navigation.EVERYWHERE, "later");
		Assert.assertEquals("left", Navigation.of(k, LAYOUT).of("KeyK", false).action);
		set(Navigation.EVERYWHERE, Navigation.OF_LAYOUT);
		Assert.assertEquals(Shared.Navigation.FILE, Navigation.chosen(Store.prefs(k), LAYOUT));
		set(Navigation.EVERYWHERE, Navigation.NONE);
		Assert.assertNull(Navigation.of(k, LAYOUT).of("KeyK", false));
		fails(IllegalArgumentException.class, () -> Navigation.write(k, "ergopti", shipped));
		// Another file of the folder is none of the layers.
		Store.write(new File(Navigation.folder(k), "a.toml"), "");
		Store.write(new File(Navigation.folder(k), "own-b.part"), "");
		Navigation.write(k, "own-1", shipped);
		Assert.assertEquals("[own-1]", Navigation.own(k).toString());
		Store.prefs(k).edit().remove(Navigation.EVERYWHERE).commit();
		Navigation.change(k, LAYOUT, "KeyK", "copy");
		Assert.assertEquals("own-2", Navigation.chosen(Store.prefs(k), LAYOUT));
		Navigation.change(k, LAYOUT, "KeyL", "phone:clips");
		Assert.assertEquals(2, Navigation.own(k).size());
		// A folder stands where the file would go.
		Assert.assertTrue(new File(Navigation.folder(k), "own-3.toml/x").mkdirs());
		fails(IOException.class, () -> Navigation.write(k, "own-3", shipped));
	}

	@Test
	public void aFileThatCannotBeReadIsLeftAsItIs() throws Exception {
		start(1170);
		String layout = k.layout().id;
		Navigation.write(k, "own-1", "[layers");
		set(Navigation.CHOSEN + layout, "own-1");
		fails(IOException.class, () -> Navigation.change(k, layout, "KeyK", "copy"));
		Assert.assertEquals("[layers", Navigation.text(k, "own-1"));
		Assert.assertEquals(Navigation.LETTER, LayerPick.now(new Ui(page()), layout, "KeyK"));
	}

	/** A key Ergopti's layer leaves free, given something then left free again; and one that does what no action does. */
	@Test
	public void aKeyOnlyTheUserHas() throws Exception {
		start(1170);
		String layout = k.layout().id,
			free = null;
		HeldLayer shipped = new HeldLayer(Navigation.advised(k));
		for (String key : TapHoldData.KEYS) {
			String code = Navigation.code(key.substring(key.indexOf(' ') + 1));
			if (free == null && shipped.binding(code) == null) free = code;
		}
		Ui ui = new Ui(page());
		Assert.assertEquals(Navigation.ADVISED, LayerPick.now(ui, layout, free));
		Navigation.change(k, layout, free, "keystroke:F5");
		Assert.assertNull(LayerPick.now(ui, layout, free));
		Assert.assertEquals(1, Navigation.changed(k, layout));
		ui.begin(new android.widget.LinearLayout(ui.a));
		Navigation.settings(ui);
		LayerPick.open(
			ui,
			"touche",
			layout,
			free,
			new Act() {
				void run() {}
			}
		);
		LayerPick.choose(k, layout, free, Navigation.ADVISED);
		Assert.assertEquals(0, Navigation.changed(k, layout));
	}

	/** A line that chooses an action says it, and nothing more when nobody asks to be told. */
	@Test
	public void aLineThatTellsNobody() throws Exception {
		start(1170);
		Ui ui = new Ui(page());
		android.widget.LinearLayout column = new android.widget.LinearLayout(ui.a);
		ui.begin(column);
		ActionPick.line(
			ui,
			"touche",
			new String[] { "undo", "redo" },
			new String[] { "un", "deux" },
			"undo",
			"chosen_here",
			null
		);
		android.view.View row = column.getChildAt(0);
		while (!row.hasOnClickListeners()) row = ((android.view.ViewGroup) row).getChildAt(0);
		row.performClick();
		android.widget.ListView list = org.robolectric.shadows.ShadowAlertDialog.getLatestAlertDialog().getListView();
		list.performItemClick(null, 1, 1);
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		Assert.assertEquals("redo", ui.prefs.getString("chosen_here", null));
	}

	/** The choice that cannot be written is said, and the file stays as it was. */
	@Test
	public void aChoiceThatCannotBeWritten() throws Exception {
		start(1170);
		final String layout = k.layout().id;
		Navigation.write(k, "own-1", "[layers");
		set(Navigation.CHOSEN + layout, "own-1");
		final boolean[] ran = new boolean[1];
		LayerPick.open(
			new Ui(page()),
			"touche",
			layout,
			"KeyK",
			new Act() {
				void run() {
					ran[0] = true;
				}
			}
		);
		android.widget.ListView list = org.robolectric.shadows.ShadowAlertDialog.getLatestAlertDialog().getListView();
		list.performItemClick(null, 1, 1);
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		Assert.assertFalse(ran[0]);
		Assert.assertEquals("[layers", Navigation.text(k, "own-1"));
	}

	/** Settings that a full phone does not keep: nothing is lost, and the next start reads them again. */
	@Test
	public void theOldSettingsThatStay() throws Exception {
		start(1170);
		set("nav_KeyQ", "redo");
		final android.content.SharedPreferences real = Store.prefs(k);
		final android.content.SharedPreferences.Editor[] full = new android.content.SharedPreferences.Editor[1];
		full[0] = (android.content.SharedPreferences.Editor) java.lang.reflect.Proxy.newProxyInstance(
			getClass().getClassLoader(),
			new Class<?>[] { android.content.SharedPreferences.Editor.class },
			(self, method, args) -> method.getName().equals("commit") ? (Object) false : self
		);
		final android.content.SharedPreferences one =
			(android.content.SharedPreferences) java.lang.reflect.Proxy.newProxyInstance(
				getClass().getClassLoader(),
				new Class<?>[] { android.content.SharedPreferences.class },
				(self, method, args) -> method.getName().equals("edit") ? full[0] : method.invoke(real, args)
			);
		Navigation.convert(
			new android.content.ContextWrapper(k) {
				@Override
				public android.content.SharedPreferences getSharedPreferences(String name, int mode) {
					return one;
				}

				@Override
				public android.content.Context getApplicationContext() {
					return this;
				}
			}
		);
		Assert.assertEquals("redo", real.getString("nav_KeyQ", null));
		Navigation.convert(k);
		Assert.assertFalse(real.contains("nav_KeyQ"));
	}

	/** Another layer than the one a held key opens is written the same way. */
	@Test
	public void anotherLayerIsWritten() {
		String all = HeldLayer.read("[_meta]\nschema_version = 1\n[layers.other.all]\nKeyA = \"enter\"\n").changed(
			"other",
			Collections.singletonMap("KeyB", "tab")
		);
		Assert.assertTrue(all, all.contains("KeyA") && all.contains("KeyB") && !all.contains("[layers.nav"));
	}

	@Test
	public void whereTheOldSettingsCannotGo() throws Exception {
		start(1170);
		set("nav_KeyQ", Navigation.ADVISED);
		Navigation.convert(k);
		Assert.assertEquals("nothing had changed", "[]", Navigation.own(k).toString());
		File before = new File(Navigation.folder(k), "navigation-avant.json");
		Assert.assertTrue(before.delete());
		Assert.assertTrue(new File(before, "x").mkdirs());
		set("nav_KeyQ", "redo");
		fails(IllegalStateException.class, () -> Navigation.convert(k));
		Assert.assertEquals("kept for the next start", "redo", Store.prefs(k).getString("nav_KeyQ", null));
		Store.prefs(k).edit().remove("nav_KeyQ").commit();
	}

	@Test
	public void aPlainFileInPlaceOfTheFolder() throws Exception {
		start(1170);
		File folder = Navigation.folder(k);
		for (File f : folder.listFiles()) Assert.assertTrue(f.delete());
		Assert.assertTrue(folder.delete());
		Store.write(folder, "");
		fails(IllegalStateException.class, () -> Navigation.folder(k));
		Assert.assertTrue(folder.delete());
	}

	@Test
	public void aBackupWithALayerThatIsNone() throws Exception {
		start(1170);
		final JSONObject file = new JSONObject(Backup.write(k));
		file.put("layers", new JSONObject().put("../x", ""));
		fails(JSONException.class, () -> Backup.plan(k, file.toString()));
		file.put("layers", new JSONObject().put("own-1", "[layers"));
		fails(JSONException.class, () -> Backup.plan(k, file.toString()));
	}

	// ----- The lines and the paragraphs -----

	/** A field that gives its text to nobody. */
	private static final class Quiet extends Fake {

		boolean noText, noPlace, noEnd;

		Quiet(android.view.View v) {
			super(v);
		}

		@Override
		public CharSequence getTextBeforeCursor(int n, int flags) {
			return null;
		}

		@Override
		public CharSequence getTextAfterCursor(int n, int flags) {
			return null;
		}

		@Override
		public ExtractedText getExtractedText(ExtractedTextRequest q, int f) {
			ExtractedText t = super.getExtractedText(q, f);
			if (noText) t.text = null;
			if (noPlace) t.selectionStart = -1;
			if (noEnd) t.selectionEnd = -1;
			return t;
		}
	}

	@Test
	public void aFieldThatSaysLittle() throws Exception {
		start(1170);
		Quiet f = new Quiet(v);
		k.f = f;
		k.f.e.append("un\n\ndeux");
		android.text.Selection.setSelection(k.f.e, 0);
		k.act("selectparaprev");
		Assert.assertEquals(0, android.text.Selection.getSelectionEnd(k.f.e));
		k.act("selectpara");
		for (String id : new String[] { LineEdit.UP, LineEdit.DOWN }) k.act(id);
		eq("un\n\ndeux");
		for (int i = 0; i < 4; i++) {
			f.noText = i == 0;
			f.noPlace = i == 1;
			f.noEnd = i == 2;
			f.mute = i == 3;
			for (String id : new String[] {
				"selectparaprev",
				"selectparanext",
				"selectpara",
				LineEdit.UP,
				LineEdit.DOWN,
				LineEdit.COPY_UP,
				LineEdit.COPY_DOWN,
			})
				if (i > 0 || id.startsWith("selectpara")) k.act(id);
			eq("un\n\ndeux");
		}
		Assert.assertNull(LineEdit.of(LineEdit.DOWN, "", ""));
		fails(IllegalArgumentException.class, () -> LineEdit.of("sideways", "", ""));
	}
}

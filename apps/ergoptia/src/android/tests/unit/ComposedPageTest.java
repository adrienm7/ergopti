package keyboard;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.*;
import android.graphics.Bitmap;
import android.net.Uri;
import android.view.View;
import android.widget.*;
import java.io.*;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.robolectric.Shadows;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.*;

/** The page where a widget is composed: each line changes one thing, and what is refused changes nothing. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class ComposedPageTest extends Options {

	private Say say;

	@Before
	public void open() {
		open(1170);
		say = Say.of(a);
		a.show(Reglages.WIDGETS);
		settle(a);
	}

	@Override
	AlertDialog dialog() {
		List<android.app.Dialog> all = ShadowDialog.getShownDialogs();
		for (int i = all.size() - 1; i >= 0; i--) if (all.get(i).isShowing()) return (AlertDialog) all.get(i);
		return null;
	}

	private String own(String name) {
		return say.get("composed." + name);
	}

	private List<String> rows() throws Exception {
		List<String> all = new ArrayList<>();
		for (View w : body()) all.add(words(w).replace("null", "").trim().replaceAll("\\s+", " "));
		return all;
	}

	private void row(String line) throws Exception {
		for (View w : body())
			if (words(w).startsWith(line)) {
				w.performClick();
				settle(a);
				return;
			}
		Assert.fail("no line " + line + " in " + rows());
	}

	private List<String> lines() {
		ListAdapter l = dialog().getListView().getAdapter();
		List<String> all = new ArrayList<>();
		for (int i = 0; i < l.getCount(); i++) all.add(String.valueOf(l.getItem(i)));
		return all;
	}

	private void choose(String line) {
		int i = lines().indexOf(line);
		Assert.assertTrue(line + " in " + lines(), i >= 0);
		dialog().getListView().performItemClick(null, i, i);
		settle(a);
	}

	private void fill(String hint, String text) {
		find(dialog().getWindow().getDecorView(), EditText.class, hint).setText(text);
		dialog().getButton(DialogInterface.BUTTON_POSITIVE).performClick();
		settle(a);
	}

	private JSONObject only() {
		List<JSONObject> all = Composed.all(a);
		Assert.assertEquals(1, all.size());
		return all.get(0);
	}

	/** Each part, by what tells it from the others. */
	private String parts() throws Exception {
		StringBuilder b = new StringBuilder();
		JSONArray parts = only().getJSONArray(Composed.PARTS);
		for (int i = 0; i < parts.length(); i++) {
			JSONObject p = parts.getJSONObject(i);
			b.append(i == 0 ? "" : " ").append(
				p.optString(Composed.METRIC, p.optString(Composed.ACTION, p.optString(Composed.KIND)))
			);
		}
		return b.toString();
	}

	private void add(String kind) throws Exception {
		row(own("add_part"));
		choose(kind);
	}

	private static String said() {
		return ShadowToast.getTextOfLatestToast();
	}

	/** One is made at once, with two figures, and Back returns to the list. */
	@Test
	public void oneIsMadeThenListed() throws Exception {
		row(own("new"));
		Assert.assertEquals("speed words", parts());
		Assert.assertEquals(only().getString(Composed.ID), a.mine);
		a.onBackPressed();
		settle(a);
		Assert.assertNull(a.mine);
		Assert.assertTrue("" + rows(), rows().contains(say.get("name.mine") + " " + own("size_4x2")));
		row(say.get("name.mine"));
		Assert.assertNotNull(a.mine);
		a.show(Reglages.THEME);
		Assert.assertNull("another page forgets it", a.mine);
	}

	@Test
	public void itsChoicesAreKept() throws Exception {
		row(own("new"));
		row(own("name"));
		fill(own("name"), "  Bureau ");
		row(own("title"));
		fill(own("title"), "Au travail");
		row(own("size"));
		choose(own("size_4x4"));
		row(say.get("option.color"));
		choose(own("color_teal"));
		row(say.get("option.transparency"));
		choose(say.get("option.transparency_half"));
		JSONObject d = only();
		Assert.assertEquals("Bureau", d.getString(Composed.NAME));
		Assert.assertEquals("Au travail", d.getString(Composed.TITLE));
		Assert.assertEquals("4x4", d.getString(Composed.SIZE));
		Assert.assertEquals("teal", d.getString(Composed.COLOR));
		Assert.assertEquals(50, d.getInt(Composed.TRANSPARENCY));
		// An empty title is none; an empty name is refused, and its window stays.
		row(own("title"));
		fill(own("title"), "");
		Assert.assertFalse(only().has(Composed.TITLE));
		row(own("name"));
		fill(own("name"), " ");
		Assert.assertEquals(own("missing"), said());
		char[] many = new char[Shared.Composed.LENGTHS_NAME + 1];
		Arrays.fill(many, 'a');
		fill(own("name"), new String(many));
		Assert.assertEquals(own("too_long").replace("{count}", "" + Shared.Composed.LENGTHS_NAME), said());
		Assert.assertEquals("Bureau", only().getString(Composed.NAME));
	}

	@Test
	public void partsAreAddedMovedChangedAndRemoved() throws Exception {
		row(own("new"));
		add(own("part_text"));
		fill(own("part_text"), "Pain");
		add(own("part_button"));
		choose(own("action_copy"));
		fill(own("label"), "Code");
		fill(own("value"), "1234");
		add(say.get("option.metric"));
		choose(say.get("name.accuracy"));
		Assert.assertEquals("speed words text copy accuracy", parts());
		row(own("part_text"));
		Assert.assertEquals(Arrays.asList(own("edit"), own("up"), own("down"), own("remove")), lines());
		choose(own("up"));
		Assert.assertEquals("speed text words copy accuracy", parts());
		row(say.get("option.metric") + " " + say.get("text.speed"));
		Assert.assertEquals(Arrays.asList(own("edit"), own("down"), own("remove")), lines());
		choose(own("down"));
		Assert.assertEquals("text speed words copy accuracy", parts());
		// A copy becomes another action: what it copied is forgotten.
		row(own("part_button"));
		choose(own("edit"));
		choose(say.get("shortcut.clips"));
		fill(own("label"), "Copies");
		Assert.assertEquals("text speed words clips accuracy", parts());
		Assert.assertFalse(only().toString().contains("1234"));
		row(say.get("option.metric") + " " + say.get("name.accuracy"));
		choose(own("edit"));
		choose(say.get("name.streak"));
		Assert.assertEquals("text speed words clips streak", parts());
		for (String gone : new String[] {
			say.get("option.metric"),
			say.get("option.metric"),
			own("part_text"),
			own("part_button"),
		}) {
			row(gone);
			choose(own("remove"));
		}
		Assert.assertEquals("streak", parts());
		row(say.get("option.metric"));
		Assert.assertEquals("the last one stays", Collections.singletonList(own("edit")), lines());
	}

	/** Every action of this phone is offered; a text no longer is once there is one. */
	@Test
	public void onlyWhatHasRoomIsOffered() throws Exception {
		row(own("new"));
		add(own("part_text"));
		fill(own("part_text"), "Pain");
		row(own("add_part"));
		Assert.assertEquals(Arrays.asList(say.get("option.metric"), own("part_image"), own("part_button")), lines());
		choose(own("part_button"));
		Assert.assertEquals(
			Arrays.asList(
				own("action_copy"),
				own("action_stats"),
				say.get("shortcut.settings"),
				say.get("shortcut.exercise"),
				say.get("shortcut.clips"),
				say.get("name.dictation")
			),
			lines()
		);
	}

	private void shows(JSONObject d) {
		Assert.assertEquals("", Composed.keep(a, d));
		a.mine(d.optString(Composed.ID));
		settle(a);
	}

	private boolean notes(String text) {
		List<TextView> all = new ArrayList<>();
		texts(a.getWindow().getDecorView(), all);
		for (TextView t : all) if (("" + t.getText()).contains(text)) return true;
		return false;
	}

	private static void texts(View v, List<TextView> in) {
		if (v instanceof TextView) in.add((TextView) v);
		if (v instanceof android.view.ViewGroup) for (
			int i = 0;
			i < ((android.view.ViewGroup) v).getChildCount();
			i++
		) texts(((android.view.ViewGroup) v).getChildAt(i), in);
	}

	/** What a size leaves out, what is private and what another system alone has are all said. */
	@Test
	public void whatIsNotShownIsSaid() throws Exception {
		JSONObject d = Composed.made("Essai").put(Composed.SIZE, "2x2");
		shows(d);
		Assert.assertFalse(notes(say.get("page.private")));
		JSONArray parts = d.getJSONArray(Composed.PARTS);
		for (String metric : new String[] { "accuracy", "streak" })
			parts.put(new JSONObject().put(Composed.KIND, Composed.FIGURE).put(Composed.METRIC, metric));
		parts.put(new JSONObject().put(Composed.KIND, "clock"));
		shows(d);
		Assert.assertTrue(notes(own("left").replace("{parts}", say.get("name.accuracy") + ", " + say.get("name.streak"))));
		Assert.assertTrue("" + rows(), rows().contains(own("part_clock") + " " + own("elsewhere")));
		row(own("part_clock"));
		Assert.assertEquals("kept as it is", Arrays.asList(own("up"), own("remove")), lines());
		dialog().dismiss();
		shows(d.put(Composed.TITLE, "Titre"));
		Assert.assertTrue("a title is private", notes(say.get("page.private")));
		d.remove(Composed.TITLE);
		parts.put(new JSONObject().put(Composed.KIND, Composed.TEXT).put(Composed.TEXT, "Pain"));
		shows(d);
		Assert.assertTrue("a text is private", notes(say.get("page.private")));
	}

	@Test
	public void itGoesToTheHomeScreenAndIsDeleted() throws Exception {
		android.appwidget.AppWidgetManager m = android.appwidget.AppWidgetManager.getInstance(a);
		row(own("new"));
		Assert.assertFalse("no launcher takes it", rows().contains(say.get("page.add")));
		Shadows.shadowOf(m).setRequestPinAppWidgetSupported(true);
		a.mine(a.mine);
		settle(a);
		row(say.get("page.add"));
		Assert.assertEquals(only().getString(Composed.ID), Widgets.model(a, Composed.WIDGET).made);
		row(own("delete"));
		Assert.assertTrue(Composed.all(a).isEmpty());
		Assert.assertNull(a.mine);
		Assert.assertTrue(rows().contains(own("new")));
	}

	// ======= A picture =======

	private void pictured(byte[] file) throws Exception {
		Uri u = Uri.parse("content://photos/" + file.length);
		if (file.length > 0) Shadows.shadowOf(a.getContentResolver()).registerInputStream(
			u,
			new ByteArrayInputStream(file)
		);
		a.onActivityResult(ComposedPage.ASKED, Activity.RESULT_OK, new Intent().setData(u));
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("picture")) t.join();
		settle(a);
	}

	private static byte[] png(int color) {
		Bitmap b = Bitmap.createBitmap(40, 30, Bitmap.Config.ARGB_8888);
		b.eraseColor(color);
		ByteArrayOutputStream out = new ByteArrayOutputStream();
		b.compress(Bitmap.CompressFormat.PNG, 100, out);
		return out.toByteArray();
	}

	@Test
	public void aPictureIsPutThenReplaced() throws Exception {
		row(own("new"));
		add(own("part_image"));
		Assert.assertEquals(ComposedPage.ASKED, Shadows.shadowOf(a).getNextStartedActivityForResult().requestCode);
		pictured(png(0xff202020));
		Assert.assertEquals("speed words image", parts());
		String first = Composed.picture(only());
		row(own("part_image"));
		choose(own("edit"));
		pictured(png(0xff808080));
		Assert.assertEquals("speed words image", parts());
		Assert.assertNotEquals(first, Composed.picture(only()));
		Assert.assertNull("the one before is erased", Composed.picture(a, first));
		String kept = parts();
		pictured("rien".getBytes("UTF-8"));
		Assert.assertEquals(own("picture_refused"), said());
		Assert.assertEquals(kept, parts());
	}

	/** An answer that comes once the page was left, or without a file, changes nothing. */
	@Test
	public void aLatePictureChangesNothing() throws Exception {
		row(own("new"));
		a.onActivityResult(ComposedPage.ASKED, Activity.RESULT_OK, new Intent());
		a.onActivityResult(ComposedPage.ASKED, Activity.RESULT_OK, null);
		a.onActivityResult(ComposedPage.ASKED, Activity.RESULT_CANCELED, new Intent());
		a.mine(null);
		pictured(png(0xff202020));
		Assert.assertEquals("speed words", parts());
		a.show(Reglages.THEME);
		pictured(png(0xff202020));
		Assert.assertEquals("speed words", parts());
	}

	/** The page may be left while the picture is read. */
	@Test
	public void aPictureReadTooLateChangesNothing() throws Exception {
		row(own("new"));
		String id = a.mine;
		byte[] file = png(0xff202020);
		Uri u = Uri.parse("content://photos/late");
		Shadows.shadowOf(a.getContentResolver()).registerInputStream(u, new ByteArrayInputStream(file));
		a.onActivityResult(ComposedPage.ASKED, Activity.RESULT_OK, new Intent().setData(u));
		Composed.keep(a, Composed.made("Autre"));
		for (JSONObject d : Composed.all(a)) if (!d.getString(Composed.ID).equals(id)) a.mine = d.getString(Composed.ID);
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("picture")) t.join();
		settle(a);
		for (JSONObject d : Composed.all(a)) Assert.assertEquals("", Composed.picture(d));
	}

	/** One that an earlier version left without a name asks for it before anything else is kept. */
	@Test
	public void whatIsRefusedIsSaid() throws Exception {
		JSONObject d = Composed.made("Essai").put(Composed.NAME, "");
		String id = d.getString(Composed.ID);
		a.getSharedPreferences("composed", 0).edit().putString(id, d.toString()).commit();
		a.mine(id);
		settle(a);
		row(own("size"));
		choose(own("size_4x4"));
		Assert.assertEquals(own("missing"), said());
		Assert.assertEquals("4x2", only().getString(Composed.SIZE));
	}

	/** Android may close the settings behind the choice of a picture: they come back on the same widget. */
	@Test
	public void theSettingsComeBackOnIt() throws Exception {
		row(own("new"));
		String id = a.mine;
		android.os.Bundle b = new android.os.Bundle();
		a.onSaveInstanceState(b);
		Reglages back = org.robolectric.Robolectric.buildActivity(Reglages.class).setup(b).get();
		Assert.assertEquals(id, back.mine);
	}
}

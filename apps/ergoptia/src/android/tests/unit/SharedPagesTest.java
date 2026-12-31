package keyboard;

import android.content.*;
import android.view.*;
import android.widget.SeekBar;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.robolectric.annotation.*;

/** The pages of settings that Android draws from the shared data. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class SharedPagesTest extends Options {

	/** What the page says, each line after the other. */
	String said(int page) throws Exception {
		a.show(page);
		settle(a);
		StringBuilder b = new StringBuilder();
		for (View w : body()) b.append(words(w)).append('\n');
		return b.toString();
	}

	/** A row that another setting hides comes with the value it asks for, and leaves with any other. */
	@Test
	public void conditions() throws Exception {
		open(1170);
		String glow = "Lenteur de la lueur",
			tint = "Teinte des touches de commande";
		p.edit().putString(Dress.STAR, "plain").putString("theme", "custom").commit();
		String s = said(Reglages.COLORS);
		Assert.assertFalse(s.contains(glow));
		Assert.assertFalse(s.contains(tint));
		p.edit().remove(Dress.STAR).putString("theme", "light").commit();
		s = said(Reglages.COLORS);
		Assert.assertTrue("the usual star glows", s.contains(glow));
		Assert.assertTrue(s.contains(tint));
	}

	/** A line that leads to a setting opens the page that holds it, even one kept for « Plus de réglages ». */
	@Test
	public void links() throws Exception {
		open(1170);
		p.edit().remove(Reglages.ALL).commit();
		String bumps = "Repères sous les index";
		Assert.assertFalse("it is kept for later", said(Reglages.STYLE).contains(bumps));
		for (String name : new String[] { "Police", bumps }) {
			press(Reglages.ACCESS, name);
			java.lang.reflect.Field shown = Reglages.class.getDeclaredField("page");
			shown.setAccessible(true);
			Assert.assertEquals(Reglages.STYLE, shown.getInt(a));
			boolean there = false;
			for (View w : body()) there |= words(w).startsWith(name);
			Assert.assertTrue(name, there);
		}
		// The search finds the setting at its place, once.
		java.lang.reflect.Method m = Reglages.class.getDeclaredMethod("searched");
		m.setAccessible(true);
		SearchBox.Host host = (SearchBox.Host) m.invoke(a);
		Finder f = new Finder();
		for (int i = 0; host.read(f, i); i++);
		int police = 0;
		for (Finder.Line l : f.all) if (l.name.equals("Police")) police++;
		Assert.assertEquals(1, police);
	}

	/** What this system lacks stays at its place: it says so, a press says why, and it is no setting. */
	@Test
	public void missing() throws Exception {
		open(1170);
		a.show(Reglages.OFFERS);
		settle(a);
		String name = "Prédiction par IA — non disponible sur Android",
			why = "La version 2.0 du clavier ne l’a pas.";
		View row = null;
		for (View w : body()) if ((name + ". " + why).contentEquals("" + w.getContentDescription())) row = w;
		Assert.assertNotNull(name, row);
		Assert.assertTrue(row.isClickable() && row.isFocusable());
		android.widget.TextView said = (android.widget.TextView) ((ViewGroup) ((ViewGroup) row).getChildAt(0)).getChildAt(
			1
		);
		Assert.assertEquals(why, said.getText().toString());
		Assert.assertEquals(View.GONE, said.getVisibility());
		row.performClick();
		Assert.assertEquals(View.VISIBLE, said.getVisibility());
		row.performClick();
		Assert.assertEquals("a second press closes it", View.GONE, said.getVisibility());
		Assert.assertNull(ConfigFile.usual("ai"));
		// A slot tells the lines it lacks after those it draws, and only these.
		Ui ui = new Ui(a);
		Finder of = new Finder();
		ui.lines = of.reading(Reglages.OFFERS, "");
		ui.begin(new android.widget.LinearLayout(a));
		ui.card("Sonneries");
		new SharedPages(a, ui, null, null).missing(
			new JSONArray("[{'id':'x','label':'Cloche'},{'id':'y','label':'Gong — non disponible','reason':'Trop grave.'}]")
		);
		Assert.assertEquals(1, of.find("gong").size());
		Assert.assertTrue(of.find("gong").get(0).isMissing);
		Assert.assertTrue(of.find("cloche").isEmpty());
		Finder found = new Finder();
		Finder.Listener lines = found.reading(Reglages.OFFERS, "");
		lines.isMissing = true;
		lines.line("Vibration absente", "", "", null);
		lines.isMissing = false;
		lines.line("Force de la vibration", "", "", null);
		Assert.assertEquals(
			"what can be changed comes first",
			"Force de la vibration",
			found.find("vibration").get(0).name
		);
	}

	/** The margin of the sides is that of the keys until it is changed, and each mode has its own. */
	@Test
	public void followed() throws Exception {
		open(1170);
		p.edit().putInt("space", 11).commit();
		Assert.assertEquals("the margin that is drawn", Mode.NARROW.side(p), margin());
		Assert.assertEquals(11, margin());
		p.edit()
			.putInt("side" + Mode.NARROW.key, 23)
			.putInt("side" + Mode.SPLIT.key, 40)
			.commit();
		Assert.assertEquals(23, margin());
	}

	/** Where the slider of the sides stands; it begins at 0. */
	int margin() throws Exception {
		a.show(Reglages.SIZE);
		settle(a);
		for (View w : body())
			if (w instanceof SeekBar && words(w).equals("Marge sur les côtés")) return ((SeekBar) w).getProgress();
		throw new AssertionError("no slider for the sides");
	}

	/** The search is told of a line that another setting hides, and not of what code draws there, which has no name. */
	@Test
	public void hidden() throws Exception {
		open(1170);
		java.lang.reflect.Field f = SharedPages.class.getDeclaredField("pages");
		f.setAccessible(true);
		Object whole = f.get(null);
		Ui ui = new Ui(a);
		Finder of = new Finder();
		ui.lines = of.reading(0, "");
		ui.begin(new android.widget.LinearLayout(a));
		try {
			f.set(
				null,
				new JSONObject(
					"{'x':[{'title':'Un','rows':[{'type':'switch','id':'one','label':'Premier','default':true}]}," +
						"{'title':'Deux','when':{'id':'one','in':[false]},'rows':[{'type':'slot','slot':'none'}," +
						"{'type':'switch','id':'two','label':'Second','default':true}]}]}"
				)
			);
			new SharedPages(a, ui, null, null).draw(Mode.NARROW, "x");
		} finally {
			f.set(null, whole);
		}
		Assert.assertEquals(2, of.all.size());
		Assert.assertEquals("Premier", of.find("second").get(0).behind);
	}

	/** Data that says something this version does not know stops the page rather than hide a setting. */
	@Test
	public void unknown() throws Exception {
		open(1170);
		java.lang.reflect.Field f = SharedPages.class.getDeclaredField("pages");
		f.setAccessible(true);
		Object whole = f.get(null);
		String[] wrong = {
			"{\"x\":[{\"title\":\"T\",\"rows\":[{\"type\":\"dial\",\"id\":\"a\"}]}]}",
			"{\"x\":[{\"title\":\"T\",\"when\":{\"id\":\"none\",\"in\":[1]},\"rows\":[]}]}",
			"{\"y\":[]}",
			"{\"x\":[{\"title\":\"T\",\"rows\":[{\"type\":\"slot\",\"slot\":\"none\"}]}]}",
		};
		try {
			for (String s : wrong) {
				f.set(null, new JSONObject(s));
				try {
					((SharedPages) pages()).draw(Mode.NARROW, "x");
					Assert.fail(s);
				} catch (IllegalStateException | IllegalArgumentException e) {
					Assert.assertNotNull(e.getMessage());
				}
			}
		} finally {
			f.set(null, whole);
		}
	}

	Object pages() throws Exception {
		java.lang.reflect.Field f = Reglages.class.getDeclaredField("settings");
		f.setAccessible(true);
		return f.get(a);
	}
}

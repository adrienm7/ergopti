package keyboard;

import android.view.*;
import android.widget.*;
import java.util.*;
import org.junit.*;
import org.robolectric.Robolectric;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The search of the settings, and the lines each page keeps for later. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class FinderTest extends Options {

	private View root() {
		return a.getWindow().getDecorView();
	}

	private EditText field(View w) {
		if (
			w instanceof EditText && "Chercher un réglage".contentEquals("" + ((EditText) w).getHint())
		) return (EditText) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			EditText f = field(((ViewGroup) w).getChildAt(i));
			if (f != null) return f;
		}
		return null;
	}

	private void simple() {
		open(1170);
		p.edit().remove(Reglages.ALL).commit();
		a = page();
		settle(a);
	}

	private void look(String s) {
		field(root()).setText(s);
		prepared();
	}

	private static Object of(Object o, String name) throws ReflectiveOperationException {
		java.lang.reflect.Field f = o.getClass().getDeclaredField(name);
		f.setAccessible(true);
		return f.get(o);
	}

	/** The pages are read, then the search gets ready beside the screen. */
	private void prepared() {
		settle(a);
		try {
			Thread work = ((SearchBox) of(a, "search")).work;
			if (work != null) work.join();
		} catch (Exception e) {
			throw new AssertionError(e);
		}
		settle(a);
	}

	private void open(String line) {
		View w = says(root(), line);
		Assert.assertNotNull(line, w);
		while (!w.isClickable()) w = (View) w.getParent();
		w.performClick();
		ShadowLooper.runUiThreadTasks();
	}

	private Finder whole() throws Exception {
		look("a");
		return (Finder) of(of(a, "search"), "finder");
	}

	private static String best(Finder f, String asked) {
		List<Finder.Found> l = f.find(asked);
		return l.isEmpty() ? "" : l.get(0).line.name;
	}

	/** Words of every day, a plural, an accent left out and one slip each find their line. */
	@Test
	public void words() throws Exception {
		simple();
		Finder f = whole();
		String[][] asked = {
			{ "vibration", "Vibration" },
			{ "vibrations", "Vibration" },
			{ "vibraiton", "Vibration" },
			{ "duree appui long", "Durée de l’appui long" },
			{ "sombre", "Thème" },
			{ "hauteur touches", "Hauteur des touches" },
			{ "mots d’un fichier", "Ajouter les mots d’un fichier" },
			{ "ajouter un mot", "Ajouter un mot" },
		};
		for (String[] x : asked) Assert.assertEquals(x[0], x[1], best(f, x[0]));
		Assert.assertTrue(f.find("  ").isEmpty());
		Assert.assertTrue(f.find("zzzzzz").isEmpty());
		for (int i = 0; i < Reglages.PAGES.length; i++) {
			int n = 0;
			for (Finder.Line l : f.all) if (l.page == i) n++;
			Assert.assertTrue(Reglages.PAGES[i] + " has no line", n > 0 || i == Reglages.PRIVACY);
		}
	}

	/** Every line that is found opens its page, in sight, one kept for later or hidden by another setting too. */
	@Test
	public void everyLineOpens() throws Exception {
		simple();
		java.lang.reflect.Method m = Reglages.class.getDeclaredMethod("searched");
		m.setAccessible(true);
		for (Finder.Line l : new ArrayList<>(whole().all)) {
			((SearchBox.Host) m.invoke(a)).open(l);
			ShadowLooper.runUiThreadTasks();
			String name = l.behind.isEmpty() ? l.name : l.behind;
			Assert.assertNotNull(Reglages.PAGES[l.page] + " / " + name, pointed(root()));
		}
	}

	/** The line that wears the color of what was found. */
	private View pointed(View w) {
		if (w.getVisibility() != View.VISIBLE) return null;
		android.graphics.drawable.Drawable d = w.getBackground();
		if (
			d instanceof android.graphics.drawable.GradientDrawable &&
			((android.graphics.drawable.GradientDrawable) d).getColor() != null &&
			((android.graphics.drawable.GradientDrawable) d).getColor().getDefaultColor() == Palette.of(a).tint &&
			!(w instanceof UndoBar) &&
			w.getWidth() != w.getHeight()
		) return w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			View f = pointed(((ViewGroup) w).getChildAt(i));
			if (f != null) return f;
		}
		return null;
	}

	/** Reading the pages nobody sees leaves the one in sight told of what arrives. */
	@Test
	public void stillTold() throws Exception {
		simple();
		java.lang.reflect.Method m = Reglages.class.getDeclaredMethod("unseen", int.class, Finder.Listener.class);
		m.setAccessible(true);
		a.show(Reglages.THEME);
		Runnable styled = EmojiStyle.changed;
		Assert.assertNotNull(styled);
		m.invoke(a, Reglages.THEME, new Finder().reading(Reglages.THEME, ""));
		Assert.assertSame(styled, EmojiStyle.changed);
	}

	@Test
	public void openedAndBack() throws Exception {
		simple();
		look("epaisseur");
		shot(root(), "search");
		open("Épaisseur de la bordure");
		settle(a);
		shot(root(), "search_open");
		Assert.assertNotNull(says(root(), "Style des touches"));
		Assert.assertNotNull(says(root(), "Épaisseur de la bordure"));
		a.onBackPressed();
		Assert.assertNotNull("the search is still there", says(root(), "Épaisseur de la bordure"));
		a.onBackPressed();
		Assert.assertEquals("", "" + field(root()).getText());
		Assert.assertNotNull(says(root(), "Disposition"));
		Assert.assertFalse(a.isFinishing());
		look("zzzzzz");
		Assert.assertNotNull(says(root(), "Aucun réglage trouvé"));
		press(root(), "Aucun réglage trouvé");
	}

	/** A line another setting hides is found, and leads to that setting. */
	@Test
	public void hiddenLine() throws Exception {
		simple();
		look("mélanger les chiffres");
		Assert.assertNull(says(root(), "Pavé numérique › selon « L’ouvrir pour les chiffres »"));
		p.edit().putBoolean(Pad.ON, false).commit();
		look("");
		look("mélanger les chiffres");
		Assert.assertNotNull(says(root(), "Pavé numérique › selon « L’ouvrir pour les chiffres »"));
		open("Mélanger les chiffres d’un code secret");
		Assert.assertNotNull(says(root(), "L’ouvrir pour les chiffres"));
	}

	/** A page starts with what most people change; the rest comes on demand, and what was changed never hides. */
	@Test
	public void simpleThenWhole() throws Exception {
		simple();
		a.show(Reglages.STYLE);
		settle(a);
		shot(root(), "simple");
		Assert.assertNull(says(root(), "Lettres grasses"));
		p.edit().putBoolean("heavy", true).commit();
		a.show(Reglages.STYLE);
		settle(a);
		Assert.assertNotNull("changed, so in sight", says(root(), "Lettres grasses"));
		Assert.assertNull(says(root(), "Repères sous les index"));
		for (View w : body()) if (words(w).startsWith("Plus de réglages")) w.performClick();
		settle(a);
		Assert.assertNotNull(says(root(), "Repères sous les index"));
		a = page();
		a.show(Reglages.STYLE);
		Assert.assertNull("asked once, for that visit", says(root(), "Repères sous les index"));
		p.edit().putBoolean(Reglages.ALL, true).commit();
		a.show(Reglages.STYLE);
		Assert.assertNotNull(says(root(), "Repères sous les index"));
	}

	/** On a wide screen the page in sight stays as it was while the others are read. */
	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void wide() throws Exception {
		open(1838);
		a.show(Reglages.WORDS);
		settle(a);
		int before = body().size();
		look("vibration");
		shot(root(), "search_wide");
		Assert.assertEquals(before, body().size());
		Assert.assertNotNull(says(root(), "Mots appris"));
		open("Vibration");
		Assert.assertNotNull(says(root(), "Son des touches"));
	}

	/** A slip is forgiven: a letter changed, left out, added, or two that changed places, twice in a long word. */
	@Test
	public void slips() {
		Finder f = new Finder();
		f.reading(0, "Page").line("Vibration", "", "", null);
		f.prepare("", new HashMap<Character, String>());
		for (String s : new String[] { "vibratoon", "vibation", "vibrration", "virbation", "vibratio" }) {
			Assert.assertEquals(s, 1, f.find(s).size());
			Assert.assertTrue(s, f.find(s).get(0).sure);
		}
		Assert.assertFalse("two slips are a guess", f.find("vubratoon").get(0).sure);
		for (String s : new String[] { "vbr", "vubrotoon", "tarte" }) Assert.assertTrue(s, f.find(s).isEmpty());
	}

	/** Of the questions written for the settings, those this search must answer first, and among its first three. */
	private static final int FIRST = 280,
		IN_THREE = 312;

	/** The whole way, from the lines the pages tell to the answer: what people ask finds its setting. */
	@Test
	public void questions() throws Exception {
		simple();
		Finder f = whole();
		int first = 0,
			three = 0,
			asked = 0;
		for (String row : new String(
			java.nio.file.Files.readAllBytes(java.nio.file.Paths.get("out", "settings-questions.tsv")),
			"UTF-8"
		).split("\n")) {
			String[] q = row.split("\t", -1);
			if (q[1].isEmpty()) continue;
			asked++;
			List<String> right = Arrays.asList(q[1].split("\\|"));
			List<Finder.Found> l = f.find(q[0]);
			for (int i = 0; i < Math.min(3, l.size()); i++) if (right.contains(l.get(i).line.name)) {
				if (i == 0) first++;
				three++;
				break;
			}
		}
		// Only the totals: a third of the questions is kept aside, and nobody reads them.
		String said = first + " first and " + three + " in three, of " + asked;
		Assert.assertTrue(said, first >= FIRST && three >= IN_THREE);
	}

	/** A complaint finds its setting, and what nothing answers is only a guess, said to be one. */
	@Test
	public void saidOtherwise() throws Exception {
		simple();
		look("recette de crêpes");
		Assert.assertNotNull(says(root(), Shared.Texts.FINDER_NONE));
		look("la météo de demain");
		Assert.assertNotNull(says(root(), Shared.Texts.FINDER_UNSURE));
		look("vibration");
		TextView name = (TextView) says(root(), "Vibration");
		android.text.Spanned s = (android.text.Spanned) name.getText();
		Assert.assertEquals(1, s.getSpans(0, 9, android.text.style.UnderlineSpan.class).length);
	}

	/** Names that cannot be read are a broken build, never a search that finds less without a word. */
	@Test
	public void namesMissing() {
		android.content.Context bare = new android.content.ContextWrapper(null) {
			@Override
			public android.content.res.AssetManager getAssets() {
				return android.content.res.Resources.getSystem().getAssets();
			}
		};
		try {
			SearchBox.names(bare);
		} catch (IllegalStateException e) {
			Assert.assertEquals(Finder.CALLED, e.getMessage());
			return;
		}
		Assert.fail("the names are not there");
	}

	/** The letters around a key are those of the layout in use. */
	@Test
	public void neighbors() throws Exception {
		simple();
		Map<Character, String> near = Finder.near(Store.layout(a, Store.LAYOUT));
		Assert.assertFalse(near.isEmpty());
		for (Map.Entry<Character, String> e : near.entrySet())
			for (char other : e.getValue().toCharArray())
				Assert.assertTrue(e.toString(), near.get(other).indexOf(e.getKey()) >= 0);
		Assert.assertTrue(Finder.near(Store.layout(a, "board-wheel")).isEmpty());
	}

	/** The pages are read as soon as the field is reached, and the cross ends the search. */
	@Test
	public void focusedThenCleared() throws Exception {
		simple();
		field(root()).requestFocus();
		settle(a);
		look("vibration");
		View cross = named(root(), "Effacer la recherche");
		cross.performClick();
		settle(a);
		Assert.assertEquals("", "" + field(root()).getText());
		Assert.assertNotNull(says(root(), "Disposition"));
	}
}

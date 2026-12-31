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
		java.lang.reflect.Field s = Reglages.class.getDeclaredField("search"),
			f = SearchBox.class.getDeclaredField("finder");
		s.setAccessible(true);
		f.setAccessible(true);
		return (Finder) f.get(s.get(a));
	}

	private static String best(Finder f, String asked) {
		List<Finder.Line> l = f.find(asked);
		return l.isEmpty() ? "" : l.get(0).name;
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
			for (Finder.Line l : f.all) if (l.page == i && !l.isPage) n++;
			Assert.assertTrue(Reglages.PAGES[i] + " has no line", n > 0 || i == Reglages.PRIVACY || i == Reglages.CHANGES);
		}
	}

	/** What answers to a part of the words: the best first, each once, no more than asked. */
	@Test
	public void maybe() throws Exception {
		simple();
		Finder f = whole();
		Assert.assertEquals(1, f.maybe("vibratoire vibrant", 1).size());
		List<Finder.Line> l = f.maybe("vibratoire vibrant", 100);
		Assert.assertEquals(l.size(), new HashSet<>(l).size());
		Assert.assertTrue("" + l.size(), l.size() > 1);
		Assert.assertTrue(f.maybe("a bc", 5).isEmpty());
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
			if (l.isPage) {
				Assert.assertNotNull(says(root(), Reglages.PAGES[l.page]));
				continue;
			}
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
		a.show(Reglages.GIFS);
		Runnable styled = EmojiStyle.changed;
		Assert.assertNotNull(styled);
		m.invoke(a, Reglages.GIFS, new Finder().reading(Reglages.GIFS, ""));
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
		Assert.assertNotNull(says(root(), "Langues et claviers"));
		Assert.assertFalse(a.isFinishing());
		look("zzzzzz");
		Assert.assertNotNull(says(root(), Shared.Texts.FINDER_NONE));
		look("vibration bleue");
		Assert.assertNotNull("never an empty page", says(root(), Shared.Texts.FINDER_MAYBE));
		Assert.assertNotNull(says(root(), "Vibration"));
	}

	/** A line another setting hides is found, and leads to that setting. */
	@Test
	public void hiddenLine() throws Exception {
		simple();
		look("mélanger les chiffres");
		Assert.assertNull(says(root(), "Pavé numérique › selon «\u00a0L’ouvrir pour les chiffres\u00a0»"));
		p.edit().putBoolean(Pad.ON, false).commit();
		look("");
		look("mélanger les chiffres");
		Assert.assertNotNull(says(root(), "Pavé numérique › selon «\u00a0L’ouvrir pour les chiffres\u00a0»"));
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

	/** One slip a word: a letter changed, left out, added, or two that changed places; two slips are too many. */
	@Test
	public void slips() {
		Finder f = new Finder();
		Finder.Listener l = f.reading(0, "Page");
		l.line("Vibration", "", "", null);
		for (String s : new String[] { "vibratoon", "vibation", "vibrration", "virbation", "vibratio", "vibratiom" })
			Assert.assertEquals(s, 1, f.find(s).size());
		for (String s : new String[] { "vubratoon", "vib tarte", "vbr", "vibrationnelle" })
			Assert.assertTrue(s, f.find(s).isEmpty());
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
		Assert.assertNotNull(says(root(), "Langues et claviers"));
	}
}

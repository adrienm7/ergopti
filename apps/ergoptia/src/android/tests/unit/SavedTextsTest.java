package keyboard;

import android.view.*;
import android.widget.LinearLayout;
import java.util.List;
import org.junit.*;
import org.robolectric.annotation.*;

/** The copies the user keeps: named, in groups, in an order of their own, and pasted together. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class SavedTextsTest extends Bench {

	private Clips clips;

	private ClipPage open() {
		k.clips();
		settle();
		return (ClipPage) fr.getChildAt(2);
	}

	private void begin(String... texts) throws Exception {
		start(1170);
		ready();
		clips = (Clips) f(k, "clips");
		for (String t : texts) clips.add(t);
	}

	/** The card of a text. */
	private ClipCell card(View w, String text) {
		if (
			w instanceof ClipCell && w.getVisibility() == View.VISIBLE && ("" + w.getContentDescription()).contains(text)
		) return (ClipCell) w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			ClipCell c = card(((ViewGroup) w).getChildAt(i), text);
			if (c != null) return c;
		}
		return null;
	}

	private void hold(ClipPage p, String text) {
		card(p, text).performLongClick();
		settle();
	}

	private void menu(ClipPage p, String choice) {
		named(p, "Présentation").performClick();
		settle();
		press(p, choice);
	}

	/** A text written in the page gets a name, and that name brings it back while typing. */
	@Test
	public void named() throws Exception {
		begin("un autre");
		ClipPage p = open();
		named(p, "Présentation").performClick();
		settle();
		shot(fr, "saved_menu");
		press(p, "Écrire un texte à garder");
		type("12 rue des Lilas");
		k.enter();
		type("Lyon");
		settle();
		press(p, "Enregistrer");
		type("Adresse maison");
		settle();
		shot(fr, "saved_name");
		k.enter();
		settle();
		Clips.Clip kept = clips.all.get(0);
		Assert.assertEquals("12 rue des Lilas\nLyon", kept.text);
		Assert.assertEquals("Adresse maison", kept.name);
		Assert.assertTrue(kept.pinned);
		shot(fr, "saved_card");
		Assert.assertNotNull(card(p, "Adresse maison : 12 rue"));
		eq("");
		k.close();
		after("voir ad");
		lay();
		shot(fr, "saved_bar");
		Tip t = tip("Adresse maison → 12 rue des Lilas Lyon");
		t.run();
		eq("voir 12 rue des Lilas\nLyon");
		// One letter is too little, and a copy without a name is never offered so.
		after("a");
		Assert.assertFalse(bar(), bar().contains("Adresse"));
		after("un");
		Assert.assertFalse(bar(), bar().contains("un autre"));
		clips.save();
		Clips again = new Clips(k, k);
		Assert.assertEquals("Adresse maison", again.all.get(0).name);
		again.stop();
		// Copied again somewhere, it keeps all this.
		clips.add("12 rue des Lilas\nLyon");
		Assert.assertEquals("Adresse maison", clips.all.get(0).name);
		p = open();
		hold(p, "Adresse maison");
		press(p, "Changer le nom");
		for (int i = 0; i < 14; i++) k.back();
		press(p, "Enregistrer");
		Assert.assertEquals("", clips.all.get(0).name);
		menu(p, "Écrire un texte à garder");
		press(p, "Annuler");
		menu(p, "Écrire un texte à garder");
		press(p, "Enregistrer");
		Assert.assertEquals("nothing written, nothing kept", 2, clips.all.size());
	}

	@Test
	public void groups() throws Exception {
		begin("trois", "deux", "un");
		ClipPage p = open();
		hold(p, "un,");
		press(p, "Groupe");
		press(p, "Nouveau groupe");
		type("Travail");
		press(p, "Enregistrer");
		Assert.assertTrue(clips.all.get(0).pinned);
		hold(p, "trois");
		press(p, "En choisir plusieurs");
		card(p, "deux").performClick();
		settle();
		named(p, "Autres actions sur les copies choisies").performClick();
		settle();
		shot(fr, "saved_together");
		press(p, "Groupe");
		shot(fr, "saved_groups");
		press(p, "Nouveau groupe");
		type("Perso");
		press(p, "Enregistrer");
		Assert.assertEquals("[Perso, Travail]", clips.groups().toString());
		press(p, "Perso");
		shot(fr, "saved_group");
		Assert.assertEquals(2, kept(p));
		press(p, "Perso");
		Assert.assertEquals(3, kept(p));
		press(p, "Travail");
		hold(p, "un,");
		press(p, "Groupe");
		press(p, "Aucun groupe");
		Assert.assertEquals("the group is gone, and its filter with it", 3, kept(p));
		hold(p, "un,");
		press(p, "Groupe");
		// The filter above the cards has the same name.
		press((ViewGroup) says(p, "Nouveau groupe").getParent(), "Perso");
		Assert.assertEquals("Perso", clips.all.get(0).group);
		named(p, "Rechercher une copie").performClick();
		type("perso");
		settle();
		Assert.assertEquals(3, kept(p));
	}

	/** What stands between the copies pasted together is chosen on the way. */
	@Test
	public void joined() throws Exception {
		begin("c", "b", "a");
		String[] wanted = { "a\nb", "a\n\nb", "a b", "a, b", "ab" };
		for (int i = 0; i < wanted.length; i++) {
			ClipPage p = open();
			hold(p, "a,");
			press(p, "En choisir plusieurs");
			card(p, "b,").performClick();
			settle();
			named(p, "Autres actions sur les copies choisies").performClick();
			settle();
			boolean on = Store.prefs(k).getString(ClipPage.JOIN, "line").equals(Shared.Clipboard.JOINS_ID[i]);
			named(p, Shared.Clipboard.JOINS_NAME[i] + (on ? ", choisi" : "")).performClick();
			settle();
			k.f.e.clear();
			press(p, "Coller les 2");
			eq(wanted[i]);
		}
		ClipPage p = open();
		hold(p, "a,");
		press(p, "En choisir plusieurs");
		card(p, "b,").performClick();
		settle();
		named(p, "Autres actions sur les copies choisies").performClick();
		settle();
		press(p, "Supprimer");
		Assert.assertEquals(1, clips.all.size());
		press(p, "Annuler");
		Assert.assertEquals(3, clips.all.size());
	}

	private static String order(List<Clips.Clip> l) {
		StringBuilder b = new StringBuilder();
		for (Clips.Clip k : l) if (k.pinned) b.append(k.text);
		return b.toString();
	}

	/** Dragged by its handle or moved by its arrows, a pinned copy keeps its place, and a new one comes before. */
	@Test
	public void ordered() throws Exception {
		begin("d", "c", "b", "a");
		for (Clips.Clip x : clips.all) x.pinned = true;
		ClipPage p = open();
		menu(p, "Ordonner les épinglés");
		shot(fr, "saved_order");
		View first = named(p, "Descendre : a");
		LinearLayout lines = (LinearLayout) first.getParent().getParent();
		first.performClick();
		named(p, "Monter : b").performClick();
		Assert.assertEquals("the ends stay", "bacd", order(new ClipFilter().of(clips.all)));
		View line = lines.getChildAt(0),
			handle = ((ViewGroup) line).getChildAt(0);
		settle();
		float step = lines.getChildAt(1).getTop() - line.getTop();
		int[] kinds = { 0, 2, 2, 2, 1 };
		float[] at = { 0, step * .4f, step * 1.1f, step * 2.1f, step * 2.1f };
		for (int i = 0; i < kinds.length; i++) {
			MotionEvent e = MotionEvent.obtain(0, i * 20, kinds[i], 10, 10 + at[i], 0);
			handle.onTouchEvent(e);
			e.recycle();
		}
		settle();
		Assert.assertEquals("acbd", order(new ClipFilter().of(clips.all)));
		Assert.assertEquals(0, line.getTranslationY(), 0);
		press(p, "Terminé");
		Assert.assertNull(named(p, "Monter : a"));
		clips.add("z");
		clips.all.get(0).pinned = true;
		clips.save();
		Clips again = new Clips(k, k);
		Assert.assertEquals("zacbd", order(new ClipFilter().of(again.all)));
		again.stop();
	}
}

package keyboard;

import android.content.*;
import android.graphics.*;
import android.text.InputType;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** What a copy holds, offered alone, and its links without their trackers. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class PartsTest extends Bench {

	private static String parts(String text) {
		StringBuilder b = new StringBuilder();
		for (ClipParts.Part p : ClipParts.of(text)) b.append(p.kind).append('=').append(p.text).append(';');
		return b.toString();
	}

	@Test
	public void found() {
		String[][] all = {
			{ "Voir https://ergopti.fr/a?b=1, puis www.exemple.fr.", "LINK=https://ergopti.fr/a?b=1;LINK=www.exemple.fr;" },
			{ "(https://fr.wikipedia.org/wiki/Clavier)", "LINK=https://fr.wikipedia.org/wiki/Clavier;" },
			{ "Écrire à moi+a@exemple.co.uk.", "MAIL=moi+a@exemple.co.uk;" },
			{ "Le 12/05/2026, votre code est 482 913.", "CODE=482 913;DATE=12/05/2026;" },
			{ "482913 est votre code de connexion", "CODE=482913;" },
			{ "Your code: 4829. Do not share it.", "CODE=4829;" },
			{ "Code postal 75011", "" },
			{ "2026 est votre année ? Non, 3 fois.", "CODE=2026;" },
			{ "Appeler le 06 12 34 56 78 ou +33 (0)1 23 45 67 89", "PHONE=06 12 34 56 78;PHONE=+33 (0)1 23 45 67 89;" },
			{ "Tél : 0612345678.", "PHONE=0612345678;" },
			{ "Rendez-vous mardi 3 février 2026 à 10 h", "DATE=mardi 3 février 2026;" },
			{ "Due by December 24, 2026 or 2026-12-31", "DATE=December 24, 2026;DATE=2026-12-31;" },
			{ "Total : 1 234,50 €, dont $12.99 de port", "AMOUNT=1 234,50 €;AMOUNT=$12.99;" },
			{ "12 euros et 3 chats", "AMOUNT=12 euros;" },
			{ "version 1.2.3, IP 192.168.1.10, 12:30, 3/4 de tasse", "" },
			{ "IBAN FR76 3000 6000 0112 3456 7890 189", "" },
			{ "Rien ici", "" },
			// The whole copy is offered already.
			{ " https://ergopti.fr ", "" },
			{ "06 12 34 56 78", "" },
			{ "a@b.fr puis a@b.fr", "MAIL=a@b.fr;" },
		};
		for (String[] x : all) Assert.assertEquals(x[0], x[1], parts(x[0]));
		StringBuilder many = new StringBuilder();
		for (int i = 10; i < 40; i++) many.append(i).append(" € ");
		Assert.assertEquals(Shared.Clipboard.PARTS_MOST, ClipParts.of(many.toString()).size());
		while (many.length() <= Shared.Clipboard.PARTS_UP_TO) many.append(many);
		Assert.assertEquals("a book is not searched", 0, ClipParts.of(many.toString()).size());
		Assert.assertEquals(ClipKind.PHONE, ClipKind.of("06 12 34 56 78"));
		Assert.assertEquals(ClipKind.DATE, ClipKind.of("12/05/2026"));
		Assert.assertEquals(ClipKind.AMOUNT, ClipKind.of("12,50 €"));
	}

	@Test
	public void cleaned() {
		String[][] all = {
			{ "https://exemple.fr/a?utm_source=x&id=3&utm_medium=y&fbclid=Z#titre", "https://exemple.fr/a?id=3#titre" },
			{ "https://exemple.fr/a?utm_source=x", "https://exemple.fr/a" },
			{ "https://exemple.fr/a#xtor=RSS-1", "https://exemple.fr/a" },
			{ "https://exemple.fr/a?UTM_Source=x&b", "https://exemple.fr/a?b" },
			{ "https://youtu.be/abc?si=k3Y&t=42", "https://youtu.be/abc?t=42" },
			{ "https://www.youtube.com/watch?v=abc&si=k3Y&pp=z", "https://www.youtube.com/watch?v=abc" },
			// The same name does something elsewhere.
			{ "https://exemple.fr/?si=1&t=2&ref=3", "https://exemple.fr/?si=1&t=2&ref=3" },
			{ "https://notyoutube.com/?si=1", "https://notyoutube.com/?si=1" },
			{
				"https://www.amazon.co.uk/dp/B0/ref=sr_1_1?qid=1&th=1&tag=me-21",
				"https://www.amazon.co.uk/dp/B0?th=1&tag=me-21",
			},
			{ "https://amazon.exemple.fr/dp/B0?qid=1", "https://amazon.exemple.fr/dp/B0?qid=1" },
			{
				"https://www.google.com/url?sa=t&url=https%3A%2F%2Fexemple.fr%2Fa%3Futm_id%3D1%26b%3D2&ved=3",
				"https://exemple.fr/a?b=2",
			},
			{ "https://l.facebook.com/l.php?u=https%3A%2F%2Fexemple.fr%2F&h=x", "https://exemple.fr/" },
			{ "https://www.google.com/url?q=%zz", "https://www.google.com/url?q=%zz" },
			{ "https://www.google.com/url?q=javascript:alert(1)", "https://www.google.com/url?q=javascript:alert(1)" },
			{ "https://www.google.com/search?q=chat&ved=1&ei=2", "https://www.google.com/search?q=chat" },
			{ "Lire https://exemple.fr/?gclid=1, puis rire.", "Lire https://exemple.fr/, puis rire." },
			{ "https://exemple.fr/?q=$1\\2&gclid=1", "https://exemple.fr/?q=$1\\2" },
			{ "https://exemple.fr/?", "https://exemple.fr/?" },
			{ "utm_source=x", "utm_source=x" },
			// Names that only begin like a tracker, and one that is a whole name elsewhere.
			{
				"https://exemple.fr/?signature=1&sid=2&gclide=3&utm=4",
				"https://exemple.fr/?signature=1&sid=2&gclide=3&utm=4",
			},
			{ "https://youtu.be/a?signature=1&si=2#t=4", "https://youtu.be/a?signature=1#t=4" },
		};
		for (String[] x : all) Assert.assertEquals(x[1], ClipLinks.clean(x[0]));
	}

	private void copy(String text) {
		((ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(ClipData.newPlainText("a", text));
		ShadowLooper.idleMainLooper();
		k.captured();
		lay();
	}

	/** The bar offers the whole copy, then what it holds; either one is the last thing offered of it. */
	@Test
	public void offered() throws Exception {
		start(1170);
		copy("Bonjour, votre code est 482913 : https://exemple.fr/a?utm_source=sms&id=2");
		shot(fr, "clip_parts_bar");
		Assert.assertEquals("482913", v.tips.get(1).label);
		// The cross that refuses them keeps its room: on this narrow screen the link gives its own. The code is never cut.
		java.util.List<?> boxes = (java.util.List<?>) g("tipBoxes");
		Assert.assertEquals(3, boxes.size());
		float code = ((RectF) boxes.get(1)).width();
		Assert.assertEquals("https://exemple.fr/a?utm_source=sms&id=2", v.tips.get(2).label);
		v.tips.get(1).run();
		eq("482913");
		Assert.assertFalse(bar(), bar().contains("482913"));
		k.f.e.clear();
		Store.prefs(k).edit().putBoolean(ClipLinks.ON, true).commit();
		copy("Voir https://exemple.fr/a?utm_source=sms&id=2");
		Assert.assertEquals("Voir https://exemple.fr/a?id=2", v.tips.get(0).label);
		v.tips.get(0).run();
		eq("Voir https://exemple.fr/a?id=2");
		Store.prefs(k).edit().putBoolean(ClipParts.ON, false).commit();
		k.f.e.clear();
		copy("Écrire à a@b.fr");
		Assert.assertEquals("the copy and its cross", 2, v.tips.size());
		java.lang.reflect.Method wide = KeyboardView.class.getDeclaredMethod("tipWidth", String.class);
		wide.setAccessible(true);
		Assert.assertTrue("the code was whole", code > (float) wide.invoke(v, "482913"));
	}

	/** The key « Coller » gives the links as the bar does, and leaves every other paste to the application. */
	@Test
	public void pasteKey() throws Exception {
		start(1170);
		copy("https://exemple.fr/?fbclid=1");
		k.tool(3);
		eq("");
		Store.prefs(k).edit().putBoolean(ClipLinks.ON, true).commit();
		k.tool(3);
		eq("https://exemple.fr/");
		k.f.e.clear();
		copy("https://exemple.fr/?id=1");
		k.tool(3);
		eq("");
	}

	/** A field of digits is offered what it asks for. */
	@Test
	public void digits() throws Exception {
		start(1170);
		String text = "Le 12/05/2026 : 1 234,50 € à payer, questions au 06 12 34 56 78";
		int[][] fields = {
			{ InputType.TYPE_CLASS_PHONE },
			{ InputType.TYPE_CLASS_DATETIME },
			{ InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_FLAG_DECIMAL },
		};
		String[] wanted = { "06 12 34 56 78", "12/05/2026", "1234,50" };
		for (int i = 0; i < fields.length; i++) {
			field(fields[i][0]);
			copy(text);
			Assert.assertEquals(1, v.tips.size());
			v.tips.get(0).run();
			eq(wanted[i]);
		}
		field(InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD);
		copy("Appeler le 06 12 34 56 78 vite");
		Assert.assertEquals("", bar());
	}

	/** The menu of a copy shows its other form and its parts before anything is pasted. */
	@Test
	public void menu() throws Exception {
		start(1170);
		copy("Voir https://exemple.fr/a?fbclid=1&id=2 avant le 3 mars");
		k.clips();
		settle();
		ClipPage p = (ClipPage) fr.getChildAt(2);
		ClipCell cell = cell(p);
		Assert.assertTrue(cell.getContentDescription().toString().contains("fbclid"));
		cell.performLongClick();
		settle();
		shot(fr, "clip_parts_menu");
		named(p, "Coller sans les traceurs, Voir https://exemple.fr/a?id=2 avant le 3 mars").performClick();
		eq("Voir https://exemple.fr/a?id=2 avant le 3 mars");
		k.f.e.clear();
		Store.prefs(k).edit().putBoolean(ClipLinks.ON, true).commit();
		k.clips();
		settle();
		p = (ClipPage) fr.getChildAt(2);
		cell = cell(p);
		Assert.assertFalse(cell.getContentDescription().toString().contains("fbclid"));
		cell.performLongClick();
		settle();
		Assert.assertNotNull(says(p, "Coller comme copié"));
		press(p, "Coller une partie");
		shot(fr, "clip_parts_list");
		press(p, "3 mars");
		eq("3 mars");
		k.f.e.clear();
		k.clips();
		settle();
		cell((ClipPage) fr.getChildAt(2)).performClick();
		eq("Voir https://exemple.fr/a?id=2 avant le 3 mars");
	}

	/** The first card in sight. */
	private static ClipCell cell(android.view.View w) {
		if (w instanceof ClipCell && w.getVisibility() == android.view.View.VISIBLE) return (ClipCell) w;
		if (w instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) w).getChildCount(); i++) {
			ClipCell c = cell(((android.view.ViewGroup) w).getChildAt(i));
			if (c != null) return c;
		}
		return null;
	}
}

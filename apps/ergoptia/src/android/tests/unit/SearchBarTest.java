package keyboard;

import android.text.InputType;
import org.junit.Assert;
import org.junit.Test;

/** A key struck once too often, and the bar of a browser, which takes searches as well as addresses. */
public class SearchBarTest extends Bench {

	void bar(int type) throws Exception {
		start(1170);
		ready();
		k.i.inputType = InputType.TYPE_CLASS_TEXT | type;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		settle();
		v.shift = 0;
	}

	@Test
	public void repeatedLetter() throws Exception {
		bar(0);
		write("je ne suis pas un connnard ");
		eq("je ne suis pas un connard ");
		k.f.e.clear();
		write("une bellle maiison, une annnee ");
		eq("une belle maison, une année ");
		k.f.e.clear();
		// Neither a name nor a sound is a mistake.
		write("le nooon et la Zorrra ");
		Assert.assertTrue("" + k.f.e, k.f.e.toString().endsWith("la Zorrra "));
	}

	/** A word too short to be judged alone gets its accents when the next one is known. */
	@Test
	public void wordBefore() throws Exception {
		bar(0);
		write("ca ");
		eq("ça ");
		k.back();
		eq("ca ");
		// Given back: it stays so in this field.
		write("va ");
		eq("ca va ");
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		settle();
		k.f.e.clear();
		write("il va a paris ");
		eq("il va à paris ");
		k.f.e.clear();
		write("il a mange ou il veut, je sais ou il est ");
		Assert.assertTrue("" + k.f.e, k.f.e.toString().startsWith("il a mang"));
		Assert.assertTrue("" + k.f.e, k.f.e.toString().endsWith("je sais où il est "));
	}

	/** The next word tells what the ones before were, as far as each change tells more. */
	@Test
	public void wordsBefore() throws Exception {
		bar(0);
		for (String[] x : new String[][] {
			{ "je pense qe tu ", "je pense que tu " },
			{ "il faut ls prendre ", "il faut les prendre " },
			{ "il s'appele un ", "il s'appelle un " },
			{ "je pense que sa va ", "je pense que ça va " },
			{ "elles on dit une foi de plus ", "elles ont dit une fois de plus " },
			{ "la voitrue est derierre la msison ", "la voiture est derrière la maison " },
			{ "aujourd'huii je travaile ", "aujourd'hui je travaille " },
			{ "c'est vraimnet impotrant ", "c'est vraiment important " },
			{ "jai mangé avec eux ", "j'ai mangé avec eux " },
			{ "elle est a eux ", "elle est à eux " },
		}) {
			k.f.e.clear();
			write(x[0]);
			Assert.assertEquals(x[1], k.f.e.toString().replace('’', '\''));
		}
		// What is right stays, and so does what is written short on purpose.
		for (String x : new String[] { "il a la voiture ou il est la ", "mdr svp viens et tkt je regarde la tv " }) {
			k.f.e.clear();
			write(x);
			eq(x);
		}
	}

	/** The three strengths, the capitals, what is held on purpose, and the words nothing can judge. */
	@Test
	public void strengths() throws Exception {
		bar(0);
		String[][] same = {
			{ "Qe tu ", "Que tu " },
			{ "BONJUOR ", "BONJUOR " },
			{ "Brrr grrr ", "Brrr grrr " },
			{ "AUJOURD'HUII ", "AUJOURD'HUII " },
			{ "presqu'xxzt ", "presqu'xxzt " },
			{ "Bonnnjour a tous ", "Bonjour à tous " },
			{ "quii est la ", "qui est la " },
			{ "vraimnet tres impotrante, quand meme ", "vraiment très importante, quand même " },
			{ "il faut fairr attention (sa va) ", "il faut faire attention (ça va) " },
			{ "ma kerkkenah et zzxq vwtk ", "ma kerkkenah et zzxq vwtk " },
			{ "tu peu venir ", "tu peux venir " },
			{ "un pru de pain ", "un peu de pain " },
			{ "le Aujourd'huii de Presqu'ile ", "le Aujourd'huii de Presqu'île " },
			{ "la soeur du cœru est la ", "la sœur du cœur est la " },
			{ "l'embassade et des tannnees et des boonn ", null },
			{ "il a etonnament ecoute ces concerts et ces etonnemments ", null },
			{ "je ne dais pas, il ma dit une foi de trop ", null },
			{ "de rien et sur ma toute quel leurs mai on ", null },
			{ "il faut fauer attention et vor la mer ", null },
			{ "elle prand un livre et je sis content ", null },
			{ "aujourd'zzui quelqu'umn lorsqu'illl ", null },
			{ "arrettter comenccer proffesseur adressse ", null },
			{ "le bon pan du mir est dans la rie ", null },
			{ "nous some alle au marche pui a la plage ", null },
		};
		// The usual one first: what the others leave as typed is learned as it is.
		for (String bold : new String[] { Predictor.BOLDS[1], Predictor.BOLDS[0], Predictor.BOLDS[2] }) {
			Store.prefs(k).edit().putString(Predictor.BOLD, bold).commit();
			for (String[] x : same) {
				k.f.e.clear();
				write(x[0]);
				if (x[1] != null && bold.equals(Predictor.BOLDS[1])) Assert.assertEquals(
					x[1],
					k.f.e.toString().replace('’', '\'')
				);
			}
		}
	}

	/** The arrow and the globe of Android come into the bar, unless the user wants them below. */
	@Test
	@org.robolectric.annotation.Config(qualifiers = "w392dp-h880dp-night-440dpi")
	public void signs() throws Exception {
		bar(0);
		Assert.assertFalse(v.signs);
		// Without the view that draws them, they stay below with their room.
		band(144, 60);
		Assert.assertFalse(v.signs);
		Assert.assertEquals(144, fr.getPaddingBottom());
		NavigationBarFrame drawn = new NavigationBarFrame(k);
		((android.view.ViewGroup) k.getWindow().getWindow().getDecorView()).addView(drawn);
		band(144, 60);
		Assert.assertEquals(android.view.View.GONE, drawn.getVisibility());
		Assert.assertTrue(Clavier.surroundings, Clavier.surroundings.contains("bande 144"));
		Assert.assertTrue(Clavier.surroundings, Clavier.surroundings.contains("NavigationBarFrame masqué"));
		// Android shows it again by itself: it goes before anything is drawn.
		drawn.setVisibility(android.view.View.VISIBLE);
		fr.getViewTreeObserver().dispatchOnPreDraw();
		Assert.assertEquals(android.view.View.GONE, drawn.getVisibility());
		fr.getViewTreeObserver().dispatchOnPreDraw();
		Assert.assertTrue(v.signs);
		// Its signs are taken: its band is not waited for, or the keys would come down once it is given back.
		Assert.assertEquals(60, fr.getPaddingBottom());
		band(0, 60);
		Assert.assertTrue(v.signs);
		Assert.assertEquals(60, fr.getPaddingBottom());
		lay();
		shot(fr, "signs");
		Store.prefs(k).edit().putBoolean(Clavier.SIGNS_BELOW, true).commit();
		k.onStartInputView(k.i, false);
		Assert.assertFalse(v.signs);
		Assert.assertEquals(android.view.View.VISIBLE, drawn.getVisibility());
		Store.prefs(k).edit().putBoolean(Clavier.SIGNS_BELOW, false).putBoolean("bar", false).commit();
		k.onStartInputView(k.i, false);
		Assert.assertFalse(v.signs);
	}

	/** Digits asked for under the letters and hidden besides: the keys beside the letters begin the first row, without a code. */
	@Test
	@org.robolectric.annotation.Config(qualifiers = "w392dp-h880dp-night-440dpi")
	public void noDigitsToPutBelow() throws Exception {
		bar(0);
		Store.prefs(k)
			.edit()
			.putBoolean(KeyboardView.DIGITS_BELOW, true)
			.putBoolean("digitsFold", false)
			.putString("edgeFold", "keyboard")
			.commit();
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		lay();
		write("un livre ");
		eq("un livre ");
	}

	/** The bar and the digits under the letters: every key and every button answers where it is drawn. */
	@Test
	@org.robolectric.annotation.Config(qualifiers = "w392dp-h880dp-night-440dpi")
	public void lettersUp() throws Exception {
		bar(0);
		float before = at(0, "KeyD")[1];
		Store.prefs(k).edit().putBoolean(KeyboardView.BAR_BELOW, true).putBoolean(KeyboardView.DIGITS_BELOW, true).commit();
		k.onStartInputView(k.i, false);
		lay();
		Assert.assertTrue(v.barTop > at(5, null)[1]);
		Assert.assertTrue(v.keysTop < v.bar);
		Assert.assertTrue(before - at(0, "KeyD")[1] > v.bar);
		write("un livre de 12 ");
		eq("un livre de 12 ");
		write("bonj");
		lay();
		shot(fr, "letters_up");
		float[] tip = middle("tipBoxes");
		Assert.assertTrue(tip[1] > v.barTop);
		ev(0, tip[0], tip[1]);
		ev(1, tip[0], tip[1]);
		eq("un livre de 12 bonjour ");
		k.list();
		lay();
		android.view.View list = fr.getChildAt(2);
		Assert.assertEquals("the list has no bar below it", fr.getHeight(), list.getBottom());
		Assert.assertTrue(list.getTop() == 0 && list.getHeight() > v.high());
	}

	private float[] middle(String boxes) throws Exception {
		android.graphics.RectF r = (android.graphics.RectF) ((java.util.List<?>) g(boxes)).get(0);
		return new float[] { r.centerX(), r.centerY() };
	}

	/** The words of a chosen language are right as they are; those of a language that is off are not on the phone. */
	@Test
	public void otherLanguage() throws Exception {
		start(1170);
		bar(0);
		write("the best of the world ");
		eq("the best of the world ");
		Store.prefs(k)
			.edit()
			.putBoolean(Predictor.LANGUAGE + "en", false)
			.commit();
		bar(0);
		for (String x : new String[] { "un cafe noir ", "il est derriere la porte ", "un resume court " }) {
			k.f.e.clear();
			write(x);
			Assert.assertFalse(x, k.f.e.toString().contains("thé"));
			if (x.contains("cafe")) eq("un café noir ");
			if (x.contains("porte")) eq("il est derrière la porte ");
		}
	}

	/** Named as the one of Android. */
	static class NavigationBarFrame extends android.widget.FrameLayout {

		NavigationBarFrame(android.content.Context c) {
			super(c);
		}
	}

	private void band(int height, int line) {
		fr.dispatchApplyWindowInsets(
			new android.view.WindowInsets.Builder()
				.setInsets(android.view.WindowInsets.Type.captionBar(), android.graphics.Insets.of(0, 0, 0, height))
				.setInsets(android.view.WindowInsets.Type.navigationBars(), android.graphics.Insets.of(0, 0, 0, line))
				.setInsetsIgnoringVisibility(
					android.view.WindowInsets.Type.navigationBars(),
					android.graphics.Insets.of(0, 0, 0, line)
				)
				.build()
		);
	}

	/** A search is corrected at each space; an address never is. */
	@Test
	public void browser() throws Exception {
		bar(InputType.TYPE_TEXT_VARIATION_URI | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
		write("je ne suis pas un connnard");
		Assert.assertTrue(bar(), bar().contains(":connard;"));
		write(" ");
		eq("je ne suis pas un connard ");
		k.f.e.clear();
		write("bonjuor.fr/maiison.html");
		eq("bonjuor.fr/maiison.html");
		write(" ");
		Assert.assertTrue("" + k.f.e, k.f.e.toString().startsWith("bonjuor.fr/maiison.html"));
	}
}

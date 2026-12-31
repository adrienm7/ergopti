package keyboard;

import android.view.textservice.SentenceSuggestionsInfo;
import android.view.textservice.SuggestionsInfo;
import android.view.textservice.TextInfo;
import java.util.Arrays;
import org.junit.Assert;
import org.junit.Test;
import org.robolectric.Robolectric;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.util.ReflectionHelpers;

/** The spell checker of Android, asked as an application asks it. */
public class SpellerTest extends Bench {

	private static final int COOKIE = 7,
		TURN = 9,
		MOST = 5;
	private Speller s;

	/** The keyboards of the suites before are never destroyed, as Android would do: none of them may answer here. */
	@org.junit.Before
	public void withoutAKeyboard() {
		Speller.lives(null);
	}

	/** A session in a language, as Android opens it. */
	private Speller.Session session(final String language) {
		s = Robolectric.buildService(Speller.class).create().get();
		Speller.Session x = s.createSession();
		Class<?> binder = ReflectionHelpers.loadClass(
			getClass().getClassLoader(),
			"android.service.textservice.SpellCheckerService$InternalISpellCheckerSession"
		);
		Object inside = ReflectionHelpers.newInstance(binder);
		ReflectionHelpers.setField(binder, inside, "mLocale", language);
		ReflectionHelpers.setField(Speller.Session.class, x, "mInternalSession", inside);
		x.onCreate();
		return x;
	}

	private static SentenceSuggestionsInfo ask(Speller.Session x, String text) {
		return x.onGetSentenceSuggestionsMultiple(new TextInfo[] { new TextInfo(text, COOKIE, TURN) }, MOST)[0];
	}

	/** What is underlined, each with its first suggestion. */
	private static String underlined(Speller.Session x, String text) {
		SentenceSuggestionsInfo r = ask(x, text);
		StringBuilder b = new StringBuilder();
		for (int i = 0; i < r.getSuggestionsCount(); i++) {
			SuggestionsInfo one = r.getSuggestionsInfoAt(i);
			Assert.assertEquals(COOKIE, one.getCookie());
			Assert.assertEquals(TURN, one.getSequence());
			if ((one.getSuggestionsAttributes() & SuggestionsInfo.RESULT_ATTR_LOOKS_LIKE_TYPO) == 0) continue;
			int at = r.getOffsetAt(i);
			b.append(text, at, at + r.getLengthAt(i))
				.append('>')
				.append(one.getSuggestionsCount() == 0 ? "" : one.getSuggestionAt(0))
				.append(' ');
		}
		return b.toString().trim();
	}

	/** The words of the language are damaged on the phone: nothing is underlined, rather than every word. */
	@Test
	public void damagedWordsUnderlineNothing() throws Exception {
		java.nio.file.Files.write(
			Languages.stored(RuntimeEnvironment.getApplication(), "fr").toPath(),
			new byte[] { 1, 2, 3 }
		);
		Assert.assertEquals("", underlined(session("fr_FR"), "Elle etait partie."));
	}

	@Test
	public void aMistakeIsUnderlinedWithItsCorrection() throws Exception {
		Speller.Session x = session("fr_FR");
		Assert.assertEquals("etait>était", underlined(x, "Elle etait partie."));
		// The end of the reading is told after the first answer, and nobody waits for it here.
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("words")) t.join();
		org.robolectric.shadows.ShadowLooper.idleMainLooper();
		Assert.assertEquals("probleme>problème", underlined(x, "Il n’y a pas de probleme ici"));
		Assert.assertEquals("", underlined(x, "Elle était partie hier soir, sans rien dire à personne."));
		// The word alone, as older applications ask.
		SuggestionsInfo one = x.onGetSuggestions(new TextInfo("probleme", COOKIE, TURN), MOST);
		Assert.assertEquals("problème", one.getSuggestionAt(0));
		Assert.assertEquals(
			SuggestionsInfo.RESULT_ATTR_LOOKS_LIKE_TYPO | SuggestionsInfo.RESULT_ATTR_HAS_RECOMMENDED_SUGGESTIONS,
			one.getSuggestionsAttributes()
		);
		Assert.assertEquals(
			SuggestionsInfo.RESULT_ATTR_IN_THE_DICTIONARY,
			x.onGetSuggestions(new TextInfo("maison", COOKIE, TURN), MOST).getSuggestionsAttributes()
		);
	}

	@Test
	public void ordinaryTextIsLeftAlone() {
		Speller.Session x = session("fr");
		for (String t : new String[] {
			"Aujourd’hui, l’équipe s’est réunie pour préparer la rentrée ; peut-être qu’il pleuvra demain.",
			"Voir https://exemple.fr/pagge ou écrire à jean.dupont@exemple.fr, fichier notess.txt",
			"La SNCF et le TGV de Kervadec, voie 12b, à 8h30",
			"Je ne sais pas si tu viens ce soir\nmais on t’attend quand même.",
		})
			Assert.assertEquals(t, "", underlined(x, t));
		Assert.assertEquals("", underlined(session("en_US"), "We could not find the right answer yesterday."));
	}

	@Test
	public void anUnknownWordIsUnderlinedEvenWithoutAnIdea() {
		Assert.assertTrue(underlined(session("fr"), "Le xqzvtrwk est ici").startsWith("xqzvtrwk>"));
	}

	@Test
	public void itIsSilentWhenOffOrInAnotherLanguage() {
		String wrong = "Elle etait partie";
		Assert.assertEquals(0, ask(session("de_DE"), wrong).getSuggestionsCount());
		Assert.assertEquals(0, ask(session(null), wrong).getSuggestionsCount());
		Speller.Session x = session("fr");
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putBoolean(Speller.ON, false).commit();
		Assert.assertEquals(0, ask(x, wrong).getSuggestionsCount());
		Assert.assertEquals(0, x.onGetSuggestions(new TextInfo("etait", COOKIE, TURN), MOST).getSuggestionsAttributes());
		Store.prefs(RuntimeEnvironment.getApplication())
			.edit()
			.putBoolean(Predictor.LANGUAGE + "fr", false)
			.commit();
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putBoolean(Speller.ON, true).commit();
		Assert.assertEquals(0, ask(session("fr"), wrong).getSuggestionsCount());
	}

	/** Words that are not on the phone yet would make a mistake of every word; once there, they serve at once. */
	@Test
	public void aLanguageOnItsWayIsNotJudged() {
		android.content.Context c = RuntimeEnvironment.getApplication();
		Store.prefs(c)
			.edit()
			.putBoolean(Predictor.LANGUAGE + "es", true)
			.commit();
		Speller.Session x = session("es");
		String wrong = "La casa es bonnita";
		Assert.assertEquals(0, ask(x, wrong).getSuggestionsCount());
		words(c, "es");
		Assert.assertTrue(underlined(x, wrong), underlined(x, wrong).startsWith("bonnita>"));
	}

	@Test
	public void whatIsNoWordIsNotJudged() {
		Speller.Session x = session("fr");
		for (String t : new String[] {
			"@jeann #motclez mon_fichierr C:\\dossierr chemin/versla",
			"-- ’’ - a",
			"Le mot2passe",
			"Une fin de phrase.Puis",
		})
			Assert.assertEquals(t, "", underlined(x, t));
		Assert.assertEquals("cœru>cœur", underlined(x, "mon cœru"));
		// The application may want no suggestion at all: the word is a mistake all the same.
		SuggestionsInfo none = x.onGetSuggestions(new TextInfo("probleme", COOKIE, TURN), 0);
		Assert.assertEquals(0, none.getSuggestionsCount());
		Assert.assertTrue((none.getSuggestionsAttributes() & SuggestionsInfo.RESULT_ATTR_LOOKS_LIKE_TYPO) != 0);
	}

	/** The page says whether ours is the one Android uses, and opens the page of Android, or the nearest one it has. */
	@Test
	public void thePageLeadsToAndroid() {
		android.view.textservice.SpellCheckerInfo used = org.robolectric.shadow.api.Shadow.newInstanceOf(
			android.view.textservice.SpellCheckerInfo.class
		);
		android.content.pm.ResolveInfo from = new android.content.pm.ResolveInfo();
		from.serviceInfo = new android.content.pm.ServiceInfo();
		from.serviceInfo.packageName = "org.ours";
		ReflectionHelpers.setField(used, "mService", from);
		Assert.assertEquals("Choisi", Speller.chosen(used, "org.ours"));
		Assert.assertEquals("À choisir", Speller.chosen(used, "org.other"));
		Assert.assertEquals("À choisir", Speller.chosen(null, "org.ours"));
		Reglages a = Robolectric.buildActivity(
			Reglages.class,
			new android.content.Intent().putExtra(Reglages.PAGE, Reglages.SUGGESTIONS)
		)
			.setup()
			.get();
		android.view.View row = says(a.getWindow().getDecorView(), "Le choisir dans Android");
		while (!row.hasOnClickListeners()) row = (android.view.View) row.getParent();
		row.performClick();
		Assert.assertTrue(
			org.robolectric.Shadows.shadowOf(a)
				.getNextStartedActivity()
				.getComponent()
				.getClassName()
				.contains("SpellChecker")
		);
		// A phone whose settings have no such page.
		final String[] opened = new String[1];
		Speller.choose(
			new android.content.ContextWrapper(a) {
				@Override
				public void startActivity(android.content.Intent i) {
					if (i.getComponent() != null) throw new android.content.ActivityNotFoundException();
					opened[0] = i.getAction();
				}
			}
		);
		Assert.assertEquals(android.provider.Settings.ACTION_INPUT_METHOD_SETTINGS, opened[0]);
	}

	/** While the keyboard lives its words serve: they are not twice in memory, and what it learned counts at once. */
	@Test
	public void theWordsOfTheKeyboardServe() throws Exception {
		start(1080);
		ready();
		Speller.Session x = session("fr");
		Assert.assertTrue(underlined(x, "un blorptique ici").startsWith("blorptique"));
		Assert.assertNull(ReflectionHelpers.getField(s, "own"));
		k.learned().keep("blorptique");
		k.words().keep("blorptique");
		Assert.assertEquals("", underlined(x, "un blorptique ici"));
		k.learned().ban("était");
		Assert.assertFalse(Arrays.asList(underlined(x, "Elle etait partie").split(" ")).contains("etait>était"));
		k.learned().allow("était");
		k.onDestroy();
		Assert.assertEquals("etait>était", underlined(session("fr"), "Elle etait partie"));
	}
}

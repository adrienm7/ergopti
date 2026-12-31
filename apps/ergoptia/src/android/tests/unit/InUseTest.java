package keyboard;

import static org.junit.Assert.*;

import android.content.SharedPreferences;
import android.os.SystemClock;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import java.util.concurrent.TimeUnit;
import org.junit.Test;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowDialog;
import org.robolectric.shadows.ShadowLooper;

/** Several keyboards in the settings, on the space bar and in the bar: what changes, and what never does with one alone. */
public class InUseTest extends Bench {

	private SharedPreferences p() {
		return Store.prefs(org.robolectric.RuntimeEnvironment.getApplication());
	}

	/** AZERTY in French and German, then QWERTY in English, then Bépo in French. */
	private void three() {
		android.content.Context c = org.robolectric.RuntimeEnvironment.getApplication();
		p().edit().putString("layout", "azerty").commit();
		words(c, "de");
		OwnKeyboards all = InUse.all(c);
		all.change(new OwnKeyboards.One("k1", "azerty", Arrays.asList("fr", "de"), null));
		all.add("qwerty", Arrays.asList("en"));
		all.add("bepo", Arrays.asList("fr"));
		InUse.write(c, all, "k1");
	}

	private String layout() throws Exception {
		return ((Layout) g("layout")).id;
	}

	private void hold() {
		ShadowLooper.idleMainLooper(KeyboardView.HOLD_MS + 20, TimeUnit.MILLISECONDS);
	}

	private void settled() throws Exception {
		quieted();
		ShadowLooper.idleMainLooper();
	}

	/** Holds Space, goes up so many rows from its middle, and lifts. */
	private void up(double rows) throws Exception {
		float[] s = at(Board.SPACE, null);
		ev(0, s[0], s[1]);
		hold();
		float y = s[1] - (float) rows * (float) g("rowH");
		ev(2, s[0], y);
		ev(1, s[0], y);
		settled();
	}

	// ----- One keyboard -----

	@Test
	public void oneKeyboardStaysAsItWas() throws Exception {
		start(1080);
		assertFalse(InUse.listed(p()));
		assertNull(g("title"));
		assertEquals(1, InUse.all(k).all.size());
		assertEquals(Arrays.asList("fr", "en"), InUse.all(k).all.get(0).languages);
		up(0);
		assertEquals("A space held is a space", " ", k.f.e.toString());
		k.act("nextkeyboard");
		k.act("prevkeyboard");
		assertFalse(InUse.listed(p()));
	}

	@Test
	public void theLanguageSpokenComesFirst() {
		p().edit().putString(InUse.SPOKEN, "en-GB").commit();
		android.content.Context c = org.robolectric.RuntimeEnvironment.getApplication();
		assertEquals(Arrays.asList("en", "fr"), InUse.all(c).all.get(0).languages);
	}

	@Test
	public void theLastOneGoesBackToTheSettingsOfOld() throws Exception {
		three();
		android.content.Context c = org.robolectric.RuntimeEnvironment.getApplication();
		OwnKeyboards all = InUse.all(c);
		String now = all.remove("k1", "k1");
		assertEquals("k2", now);
		all.remove("k3", now);
		InUse.write(c, all, now);
		assertFalse(InUse.listed(p()));
		assertEquals("qwerty", p().getString("layout", ""));
		assertTrue(Predictor.uses(c, "en"));
		assertFalse(Predictor.uses(c, "fr"));
		// One that has a name, or a language this version does not know, needs the list to say it.
		all.change(new OwnKeyboards.One(now, "qwerty", Arrays.asList("en"), "Travail"));
		InUse.write(c, all, now);
		assertTrue(InUse.listed(p()));
		all.change(new OwnKeyboards.One(now, "qwerty", Arrays.asList("en", "ja"), null));
		InUse.write(c, all, now);
		assertTrue(InUse.listed(p()));
	}

	// ----- Changing -----

	@Test
	public void theHeldSpaceBarChanges() throws Exception {
		three();
		start(1080);
		assertEquals("azerty", layout());
		up(1);
		assertEquals("qwerty", layout());
		assertEquals("k2", InUse.now(p()));
		assertEquals("qwerty", p().getString("layout", ""));
		eq("");
		up(1);
		assertEquals("bepo", layout());
		// The farthest row is the keyboard after the next one.
		up(2);
		assertEquals("qwerty", layout());
	}

	@Test
	public void aHeldSpaceBarThatStaysWritesASpace() throws Exception {
		three();
		start(1080);
		up(0);
		assertEquals(" ", k.f.e.toString());
		assertEquals("azerty", layout());
	}

	@Test
	public void comingBackToTheSpaceBarChangesNothing() throws Exception {
		three();
		start(1080);
		float[] s = at(Board.SPACE, null);
		ev(0, s[0], s[1]);
		hold();
		ev(2, s[0], s[1] - (float) g("rowH"));
		shot(v, "keyboards-above");
		ev(2, s[0], s[1]);
		ev(1, s[0], s[1]);
		eq("");
		assertEquals("azerty", layout());
	}

	@Test
	public void aSlideAlongTheSpaceBarStillMovesTheCursor() throws Exception {
		three();
		start(1080);
		chars("abc");
		float[] s = at(Board.SPACE, null);
		for (boolean held : new boolean[] { false, true }) {
			android.text.Selection.setSelection(k.f.e, 3);
			ev(0, s[0], s[1]);
			if (held) hold();
			ev(2, s[0] - 60 * k.getResources().getDisplayMetrics().density, s[1]);
			ev(1, s[0] - 60 * k.getResources().getDisplayMetrics().density, s[1]);
			assertTrue(android.text.Selection.getSelectionEnd(k.f.e) < 3);
		}
		eq(k.f.e.toString().trim());
		assertEquals("azerty", layout());
	}

	@Test
	public void withoutThatSlideOneAlongItChanges() throws Exception {
		three();
		p().edit().putBoolean("glide", false).commit();
		start(1080);
		float far = (Shared.Keyboards.SLIDE_DP + 5) * k.getResources().getDisplayMetrics().density;
		for (int way : new int[] { 1, -1, -1 }) {
			float[] s = at(Board.SPACE, null);
			ev(0, s[0], s[1]);
			ev(2, s[0] + (way * far) / 2, s[1]);
			ev(2, s[0] + way * far, s[1]);
			ev(1, s[0] + way * far, s[1]);
			settled();
			lay();
		}
		assertEquals("bepo", layout());
		eq("");
	}

	@Test
	public void theActionsChange() throws Exception {
		three();
		start(1080);
		k.act("nextkeyboard");
		assertEquals("qwerty", layout());
		k.act("prevkeyboard");
		k.act("prevkeyboard");
		assertEquals("bepo", layout());
		k.act("keyboard=k2");
		assertEquals("qwerty", layout());
		k.act("keyboard=k9");
		assertEquals("One that is gone changes nothing", "qwerty", layout());
		assertEquals("Passer au clavier Bépo · FR", name("keyboard=k3").replace(Store.name(k, "bepo"), "Bépo"));
		assertTrue(name("keyboard=k9").contains(Shared.Texts.KEYBOARDS_GONE));
		k.act("keyboards");
		assertTrue(f(k, "list") instanceof OwnList);
		k.act("keyboards");
		assertNull(f(k, "list"));
	}

	private String name(String action) {
		return Gestes.name(k, action);
	}

	@Test
	public void theNameChangesAndItsLongPressListsThem() throws Exception {
		three();
		start(1080);
		shot(v, "keyboards-bar");
		android.graphics.RectF b = (android.graphics.RectF) g("nameBox");
		assertFalse(b.isEmpty());
		ev(0, b.centerX(), b.centerY());
		ev(1, b.centerX(), b.centerY());
		assertEquals("qwerty", layout());
		settled();
		lay();
		shot(v, "keyboards-told");
		b = (android.graphics.RectF) g("nameBox");
		ev(0, b.centerX(), b.centerY());
		hold();
		ev(1, b.centerX(), b.centerY());
		assertEquals("qwerty", layout());
		OwnList l = (OwnList) f(k, "list");
		assertNotNull(l);
		lay();
		shot(fr, "keyboards-list");
		OwnKeyboards.One third = InUse.all(k).of("k3");
		k.changes(third);
		assertNull(f(k, "list"));
		assertEquals("bepo", layout());
	}

	/** Every place that shows the keyboards, in each theme, for whoever judges the pictures. */
	private void pictured(String theme) throws Exception {
		three();
		p().edit().putString("theme", theme).commit();
		start(1080);
		shot(fr, "keyboards-" + theme);
		float[] s = at(Board.SPACE, null);
		ev(0, s[0], s[1]);
		hold();
		ev(2, s[0], s[1] - (float) g("rowH"));
		shot(fr, "keyboards-above-" + theme);
		ev(1, s[0], s[1] - (float) g("rowH"));
		settled();
		lay();
		assertEquals("qwerty", layout());
		shot(fr, "keyboards-told-" + theme);
		k.act("keyboards");
		lay();
		assertNotNull(f(k, "list"));
		shot(fr, "keyboards-list-" + theme);
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-480dpi")
	public void aLightThemeShowsThem() throws Exception {
		pictured("ergopti_day");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-480dpi")
	public void aDarkThemeShowsThem() throws Exception {
		pictured("petrol");
	}

	/** A key of the bottom row goes to the next one, and lists them all when it is held. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-480dpi")
	public void aKeyOfTheBottomRowChanges() throws Exception {
		three();
		p().edit().putString("rowFold", "page,nextkeyboard,space,back,enter").commit();
		start(1080);
		float[] s = at(Board.NEXT, null);
		ev(0, s[0], s[1]);
		ev(1, s[0], s[1]);
		assertEquals("qwerty", layout());
		settled();
		lay();
		s = at(Board.NEXT, null);
		ev(0, s[0], s[1]);
		hold();
		ev(1, s[0], s[1]);
		assertEquals("qwerty", layout());
		assertNotNull(f(k, "list"));
		eq("");
	}

	@Test
	public void theSpaceBarTellsItForAMoment() throws Exception {
		three();
		start(1080);
		assertFalse((boolean) g("telling"));
		k.act("nextkeyboard");
		assertTrue((boolean) g("telling"));
		assertTrue(((String) g("title")).endsWith(" · EN"));
		assertTrue(((String) g("aloud")).endsWith(", Anglais"));
		ShadowLooper.idleMainLooper(Shared.Keyboards.SHOWN_MS, TimeUnit.MILLISECONDS);
		assertFalse((boolean) g("telling"));
		p().edit().putBoolean(InUse.ALWAYS, true).commit();
		assertTrue((boolean) g("told"));
	}

	@Test
	public void aWordIsNeitherCutNorLost() throws Exception {
		three();
		start(1080);
		k.f.e.append("Bonj");
		android.text.Selection.setSelection(k.f.e, 4);
		k.act("nextkeyboard");
		settled();
		lay();
		chars("our");
		eq("Bonjour");
	}

	// ----- What follows it -----

	@Test
	public void theWordsAreThoseOfTheKeyboard() throws Exception {
		three();
		start(1080);
		settled();
		Predictor w = (Predictor) f(k, "words");
		assertTrue(w.knows("bonjour"));
		assertTrue(w.knows("straße"));
		assertFalse(w.knows("although"));
		k.act("nextkeyboard");
		assertFalse("Nothing is corrected with the words of another keyboard", w.fixes("bonjour "));
		settled();
		assertTrue(w.knows("although"));
		assertFalse(w.knows("bonjour"));
		assertTrue(w.fixes("although "));
		assertEquals("", w.apartIn("hello"));
		k.act("nextkeyboard");
		settled();
		assertFalse(w.knows("although"));
		assertEquals(Apart.FRENCH, w.apartIn("bonjour"));
		// The words of every keyboard stay on the phone.
		for (String l : new String[] { "fr", "en", "de" }) assertTrue(Predictor.uses(k, l));
		assertFalse(Predictor.uses(k, "it"));
	}

	@Test
	public void theVoiceSpeaksItsMainLanguage() throws Exception {
		three();
		start(1080);
		assertEquals("fr-FR", k.spoken(k));
		k.act("nextkeyboard");
		assertEquals("en-US", k.spoken(k));
		p().edit().putString(InUse.SPOKEN, "en-GB").commit();
		assertEquals("en-GB", k.spoken(k));
		assertEquals("fr-FR", InUse.spoken(p(), Arrays.asList("fr", "de")));
		assertEquals("Without a voice for them, the one chosen", "en-GB", InUse.spoken(p(), Arrays.asList("nl")));
		assertEquals("en-GB", InUse.spoken(p(), null));
	}

	@Test
	public void anApplicationKeepsItsOwn() throws Exception {
		three();
		start(1080);
		in("org.mail");
		k.act("nextkeyboard");
		assertEquals("k2", InUse.now(p()));
		p().edit().putBoolean(InUse.BY_APP, true).commit();
		k.act("nextkeyboard");
		assertEquals("bepo", layout());
		assertEquals("Elsewhere nothing changed", "k2", InUse.now(p()));
		// Another layout goes to the keyboard of this application, not to that of the others.
		k.chosen("ergol");
		assertEquals("ergol", layout());
		assertEquals("ergol", InUse.all(k).of("k3").layout);
		assertEquals("qwerty", p().getString("layout", ""));
		in("org.web");
		assertEquals("qwerty", layout());
		k.chosen("azerty");
		assertEquals("azerty", InUse.all(k).of("k2").layout);
		in("org.mail");
		assertEquals("ergol", layout());
	}

	/** With a list, an application is given one of its keyboards; a layout chosen for it before stays among them. */
	@Test
	public void thePageOfAnApplicationListsThem() throws Exception {
		three();
		start(1080);
		in("org.mail");
		p().edit().putString(PerApp.key("org.mail", PerApp.LAYOUT), "qwertz").commit();
		Reglages a = page();
		a.show(Reglages.APPS);
		settled();
		touch(a, "org.mail");
		List<String> all = texts(a);
		assertTrue(all.toString(), all.contains(Shared.Texts.KEYBOARDS_ONE_HELP));
		assertFalse(all.contains("Parmi les dernières utilisées"));
		touch(a, Shared.Texts.KEYBOARDS_ONE_HELP);
		android.widget.ListView l = ((android.app.AlertDialog) ShadowDialog.getLatestDialog()).getListView();
		List<String> offered = new ArrayList<String>();
		for (int i = 0; i < l.getAdapter().getCount(); i++) offered.add(String.valueOf(l.getAdapter().getItem(i)));
		assertEquals(offered.toString(), 5, offered.size());
		assertEquals(InUse.title(a, InUse.all(a).of("k2")), offered.get(2));
		assertEquals(Store.name(a, "qwertz"), offered.get(4));
		choose(offered.get(2));
		assertEquals("keyboard:k2", p().getString(PerApp.key("org.mail", PerApp.LAYOUT), ""));
	}

	/** A list that nothing can read goes, and what else it might hold in a file of settings. */
	@Test
	public void aDamagedListGoes() {
		three();
		assertTrue(Known.takes(InUse.LIST, p().getString(InUse.LIST, "")));
		assertFalse(Known.takes(InUse.LIST, "[]"));
		assertFalse(Known.takes(InUse.LIST, "no list"));
		assertFalse(Known.takes(InUse.LIST, 3));
		assertFalse(Known.takes(InUse.NOW, true));
		p().edit().putString(InUse.LIST, "[{").commit();
		Known.mend(org.robolectric.RuntimeEnvironment.getApplication());
		assertFalse(InUse.listed(p()));
		assertEquals("azerty", InUse.all(org.robolectric.RuntimeEnvironment.getApplication()).of("").layout);
	}

	/** Long-press accents, hotstrings and the emojis a word names are those of the keyboard in use. */
	@Test
	public void whatIsWrittenFollowsTheKeyboard() throws Exception {
		three();
		start(1080);
		assertEquals("[u, ù, û, ü, ú]", letters(offered("u")));
		write("bjr★ ");
		eq("bonjour ");
		k.act("nextkeyboard");
		assertEquals("qwerty", layout());
		k.f.e.clear();
		write("bjr★ ");
		// Without the abbreviations, the star repeats the last letter.
		eq("bjrr ");
		k.act("prevkeyboard");
		k.f.e.clear();
		write("bjr★ ");
		eq("bonjour ");
	}

	private java.util.Collection<String> offered(String letter) throws Exception {
		java.lang.reflect.Method m = KeyboardView.class.getDeclaredMethod("held", Board.Key.class);
		m.setAccessible(true);
		Layout l = (Layout) g("layout");
		for (Board.Key key : v.placed())
			if (key.kind == Board.CHAR && letter.equals(l.at(key.code, 0))) return (java.util.Collection<String>) m.invoke(
				v,
				key
			);
		throw new AssertionError(letter);
	}

	/** Only the letters of what is offered, each once and small. */
	private static String letters(java.util.Collection<String> all) {
		java.util.Set<String> r = new java.util.LinkedHashSet<String>();
		for (String s : all) if (Layout.letter(s)) r.add(Hotstrings.lower(s));
		return r.toString();
	}

	private void in(String app) {
		k.i.packageName = app;
		k.onStartInput(k.i, false);
		k.onStartInputView(k.i, false);
		lay();
	}

	@Test
	public void aScreenReaderHasEveryKeyboard() throws Exception {
		three();
		start(1080);
		shot(v, "keyboards-one-of-three");
		java.lang.reflect.Method m = KeyboardView.class.getDeclaredMethod("parts");
		m.setAccessible(true);
		Spoken.Part space = null,
			name = null;
		for (Object o : (List<?>) m.invoke(v)) {
			Spoken.Part part = (Spoken.Part) o;
			if (part.name.startsWith("Espace, ")) space = part;
			if (part.name.startsWith("Clavier ")) name = part;
		}
		assertTrue(space.name, space.name.endsWith("Français, Allemand"));
		assertEquals(2, space.does.size());
		assertTrue(space.does.get(1).name.endsWith("Français"));
		space.does.get(1).press.run();
		assertEquals("bepo", layout());
		name.press.run();
		assertEquals("azerty", layout());
		name.hold.run();
		assertTrue(f(k, "list") instanceof OwnList);
	}

	@Test
	public void theBackupCarriesThem() throws Exception {
		three();
		android.content.Context c = org.robolectric.RuntimeEnvironment.getApplication();
		String list = p().getString(InUse.LIST, ""),
			file = Backup.write(c);
		p().edit().clear().commit();
		Backup.read(c, file);
		assertEquals(list, p().getString(InUse.LIST, ""));
		assertEquals("k1", InUse.now(p()));
		try {
			Backup.read(c, file.replace("bepo", "gone"));
			fail("a layout that is nowhere");
		} catch (org.json.JSONException e) {
			assertTrue(e.getMessage().contains("gone"));
		}
		p().edit().putString(InUse.LIST, "[]").commit();
		Known.mend(c);
		assertFalse("What cannot be read is let go", InUse.listed(p()));
	}

	// ----- The settings -----

	private static void choose(String line) {
		android.app.AlertDialog d = (android.app.AlertDialog) ShadowDialog.getLatestDialog();
		android.widget.ListView l = d.getListView();
		for (int i = 0; i < l.getAdapter().getCount(); i++) if (l.getAdapter().getItem(i).equals(line)) {
			l.performItemClick(l, i, i);
			ShadowLooper.idleMainLooper();
			return;
		}
		throw new AssertionError("no line " + line);
	}

	private static void agree() {
		((android.app.AlertDialog) ShadowDialog.getLatestDialog()).getButton(-1).performClick();
		ShadowLooper.idleMainLooper();
	}

	private static List<String> texts(android.view.View v, List<String> all) {
		if (v instanceof android.widget.TextView) all.add(((android.widget.TextView) v).getText().toString());
		if (v instanceof android.view.ViewGroup) for (
			int i = 0;
			i < ((android.view.ViewGroup) v).getChildCount();
			i++
		) texts(((android.view.ViewGroup) v).getChildAt(i), all);
		return all;
	}

	private static List<String> texts(Reglages a) {
		return texts(a.getWindow().getDecorView(), new ArrayList<String>());
	}

	/** Touches the line of the page that says this. */
	private static void touch(Reglages a, String line) {
		android.view.View v = found(a.getWindow().getDecorView(), line);
		while (!v.hasOnClickListeners()) v = (android.view.View) v.getParent();
		v.performClick();
		ShadowLooper.idleMainLooper();
	}

	private static android.view.View found(android.view.View v, String line) {
		if (v instanceof android.widget.TextView && line.contentEquals(((android.widget.TextView) v).getText())) return v;
		if (v instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) v).getChildCount(); i++) {
			android.view.View f = found(((android.view.ViewGroup) v).getChildAt(i), line);
			if (f != null) return f;
		}
		return null;
	}

	@Test
	public void theSettingsChangeTheList() throws Exception {
		p().edit().putString("layout", "azerty").commit();
		Reglages a = page();
		a.show(Reglages.LAYOUTS);
		assertFalse(texts(a).contains(Shared.Texts.KEYBOARDS_MINE));
		touch(a, Shared.Texts.KEYBOARDS_ADD);
		pick("qwerty");
		android.widget.ListView l = ((android.app.AlertDialog) ShadowDialog.getLatestDialog()).getListView();
		l.performItemClick(l, Languages.place("fr"), 0);
		agree();
		assertEquals("[k1 azerty [fr, en], k2 qwerty [en]]", said());
		assertTrue(texts(a).contains(Shared.Texts.KEYBOARDS_MINE));
		String first = InUse.title(a, InUse.all(a).of("k1")),
			second = InUse.title(a, InUse.all(a).of("k2"));
		touch(a, second);
		choose(Shared.Texts.KEYBOARDS_USE);
		assertEquals("k2", InUse.now(p()));
		assertEquals("qwerty", p().getString("layout", ""));
		touch(a, first);
		choose(Shared.Texts.KEYBOARDS_MAIN);
		choose("Anglais");
		touch(a, InUse.title(a, InUse.all(a).of("k1")));
		choose(Shared.Texts.KEYBOARDS_DOWN);
		assertEquals("[k2 qwerty [en], k1 azerty [en, fr]]", said());
		touch(a, second);
		choose(Shared.Texts.KEYBOARDS_COPY);
		touch(a, InUse.title(a, InUse.all(a).of("k1")));
		choose(Shared.Texts.KEYBOARDS_UP);
		assertEquals("[k2 qwerty [en], k1 azerty [en, fr], k3 qwerty [en]]", said());
		touch(a, InUse.title(a, InUse.all(a).of("k1")));
		choose(Shared.Texts.KEYBOARDS_LAYOUT);
		pick("bepo");
		touch(a, InUse.title(a, InUse.all(a).of("k1")));
		choose(Shared.Texts.KEYBOARDS_LANGUAGES);
		agree();
		touch(a, InUse.title(a, InUse.all(a).of("k1")));
		choose(Shared.Texts.KEYBOARDS_NAME);
		named("Maison");
		assertTrue(texts(a).contains("Maison · EN FR"));
		touch(a, "Maison · EN FR");
		choose(Shared.Texts.KEYBOARDS_REMOVE);
		assertEquals("[k2 qwerty [en], k3 qwerty [en]]", said());
		a.show(Reglages.SUGGESTIONS);
		assertTrue(texts(a).contains(Shared.Texts.KEYBOARDS_LANGUAGES_THERE));
		assertTrue(texts(a).contains("Anglais"));
		assertFalse(texts(a).contains("Espagnol"));
	}

	/** Chooses a layout in the list that is open. */
	private static void pick(String id) throws Exception {
		Object c = chooser(ShadowDialog.getLatestDialog().getWindow().getDecorView());
		java.lang.reflect.Field f = Chooser.class.getDeclaredField("host");
		f.setAccessible(true);
		((Chooser.Host) f.get(c)).chosen(id);
		ShadowLooper.idleMainLooper();
	}

	private static android.view.View chooser(android.view.View v) {
		if (v instanceof Chooser) return v;
		if (v instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) v).getChildCount(); i++) {
			android.view.View f = chooser(((android.view.ViewGroup) v).getChildAt(i));
			if (f != null) return f;
		}
		return null;
	}

	private static void named(String text) {
		field(ShadowDialog.getLatestDialog().getWindow().getDecorView()).setText(text);
		agree();
	}

	private static android.widget.EditText field(android.view.View v) {
		if (v instanceof android.widget.EditText) return (android.widget.EditText) v;
		if (v instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) v).getChildCount(); i++) {
			android.widget.EditText f = field(((android.view.ViewGroup) v).getChildAt(i));
			if (f != null) return f;
		}
		return null;
	}

	private String said() {
		List<String> all = new ArrayList<String>();
		for (OwnKeyboards.One o : InUse.all(org.robolectric.RuntimeEnvironment.getApplication()).all)
			all.add(o.id + " " + o.layout + " " + o.languages);
		return all.toString();
	}

	// ----- What is rarer -----

	private static android.content.Context app() {
		return org.robolectric.RuntimeEnvironment.getApplication();
	}

	/** Keeps this keyboard in the place of the one of its id. */
	private static void given(String id, String layout, List<String> languages, String name) {
		OwnKeyboards all = InUse.all(app());
		all.change(new OwnKeyboards.One(id, layout, languages, name));
		InUse.write(app(), all, InUse.now(Store.prefs(app())));
	}

	/** As many keyboards as there may be. */
	private static void filled() {
		OwnKeyboards all = InUse.all(app());
		while (!all.full()) all.add("azerty", Arrays.asList("fr"));
		InUse.write(app(), all, "k1");
	}

	/** Presses what a screen reader calls so. */
	private static void follow(android.view.View v, String said) {
		android.view.View found = called(v, said);
		assertNotNull(said, found);
		found.performClick();
		ShadowLooper.idleMainLooper();
	}

	private static android.view.View called(android.view.View v, String said) {
		if (said.equals(String.valueOf(v.getContentDescription())) && v.hasOnClickListeners()) return v;
		if (v instanceof android.view.ViewGroup) for (int i = 0; i < ((android.view.ViewGroup) v).getChildCount(); i++) {
			android.view.View f = called(((android.view.ViewGroup) v).getChildAt(i), said);
			if (f != null) return f;
		}
		return null;
	}

	/** The lines of the window that is open. */
	private static List<String> lines() {
		android.widget.ListAdapter l = ((android.app.AlertDialog) ShadowDialog.getLatestDialog())
			.getListView()
			.getAdapter();
		List<String> all = new ArrayList<String>();
		for (int i = 0; i < l.getCount(); i++) all.add(String.valueOf(l.getItem(i)));
		return all;
	}

	@Test
	public void theListInThePlaceOfTheKeysLeads() throws Exception {
		three();
		start(1080);
		k.act("keyboards");
		follow((OwnList) f(k, "list"), InUse.said(k, InUse.all(k).of("k3")));
		assertEquals("bepo", layout());
		assertNull(f(k, "list"));
		k.act("keyboards");
		follow(
			(OwnList) f(k, "list"),
			Shared.Texts.KEYBOARDS_USED_SAID.replace("{keyboard}", InUse.said(k, InUse.all(k).of("k3")))
		);
		assertEquals("The one in use only closes the list", "bepo", layout());
		assertNull(f(k, "list"));
		k.act("keyboards");
		follow((OwnList) f(k, "list"), Shared.Texts.KEYBOARDS_EVERY);
		assertTrue(f(k, "list") instanceof Chooser);
		k.act("keyboards");
		follow((OwnList) f(k, "list"), Shared.Texts.KEYBOARDS_SETTINGS);
		assertEquals(
			Reglages.class.getName(),
			org.robolectric.Shadows.shadowOf(k).getNextStartedActivity().getComponent().getClassName()
		);
	}

	/** With more keyboards than rows, the farthest row is the list of all of them. */
	@Test
	public void theFarthestRowIsTheWholeList() throws Exception {
		three();
		filled();
		start(1080);
		up(9);
		assertEquals("azerty", layout());
		assertTrue(f(k, "list") instanceof OwnList);
	}

	@Test
	public void aFingerThatGoesOnAlongTheSpaceBarChangesOnce() throws Exception {
		three();
		p().edit().putBoolean("glide", false).commit();
		start(1080);
		float dp = k.getResources().getDisplayMetrics().density,
			far = (Shared.Keyboards.SLIDE_DP + 5) * dp;
		float[] s = at(Board.SPACE, null);
		ev(0, s[0], s[1]);
		ev(2, s[0] + far, s[1]);
		ev(2, s[0] + far + 9 * dp, s[1]);
		ev(1, s[0] + far + 9 * dp, s[1]);
		settled();
		lay();
		assertEquals("qwerty", layout());
		// Held first, it chooses above the bar: along it, nothing changes.
		s = at(Board.SPACE, null);
		ev(0, s[0], s[1]);
		hold();
		ev(2, s[0] + far, s[1]);
		assertNotNull(above());
		ev(1, s[0] + far, s[1]);
		assertEquals("qwerty", layout());
	}

	/** Two keyboards with the same letters draw the same keys: a finger that goes on still changes once. */
	@Test
	public void aFingerThatGoesOnChangesOnceBetweenTwoOfTheSameLetters() throws Exception {
		three();
		given("k2", "azerty", Arrays.asList("en"), null);
		p().edit().putBoolean("glide", false).commit();
		start(1080);
		float dp = k.getResources().getDisplayMetrics().density,
			far = (Shared.Keyboards.SLIDE_DP + 5) * dp;
		float[] s = at(Board.SPACE, null);
		ev(0, s[0], s[1]);
		ev(2, s[0] + far, s[1]);
		assertEquals("k2", InUse.now(p()));
		ev(2, s[0] + 2 * far, s[1]);
		ev(1, s[0] + 2 * far, s[1]);
		assertEquals("k2", InUse.now(p()));
		eq("");
	}

	/** What the finger on the space bar shows. */
	private Object above() throws Exception {
		for (Object finger : (Iterable<?>) ((java.util.Map<?, ?>) g("fingers")).values()) {
			java.lang.reflect.Field f = finger.getClass().getDeclaredField("above");
			f.setAccessible(true);
			return f.get(finger);
		}
		return null;
	}

	@Test
	public void withOneKeyboardASlideAlongTheSpaceBarDoesNothing() throws Exception {
		p().edit().putBoolean("glide", false).commit();
		start(1080);
		String before = layout();
		float far = (Shared.Keyboards.SLIDE_DP + 5) * k.getResources().getDisplayMetrics().density;
		float[] s = at(Board.SPACE, null);
		ev(0, s[0], s[1]);
		ev(2, s[0] + far, s[1]);
		ev(1, s[0] + far, s[1]);
		assertEquals(before, layout());
		assertFalse(InUse.listed(p()));
	}

	/** A name of the user stands for that of the layout, on the space bar and aloud. */
	@Test
	public void aNameIsSaid() throws Exception {
		three();
		given("k1", "azerty", Arrays.asList("fr"), "Maison");
		p().edit().putBoolean(InUse.ALWAYS, true).commit();
		start(1080);
		assertEquals("Maison · FR", g("title"));
		assertEquals("Maison, Français", g("aloud"));
		assertEquals("Maison", g("called"));
		shot(v, "keyboards-told-always");
	}

	/** An application that was given a keyboard keeps another one chosen there, though the others share theirs. */
	@Test
	public void anApplicationGivenAKeyboardKeepsTheNextOne() throws Exception {
		three();
		String key = PerApp.key("org.mail", PerApp.LAYOUT);
		p()
			.edit()
			.putString(key, Shared.Keyboards.BY_APP + "k2")
			.commit();
		start(1080);
		in("org.mail");
		assertEquals("qwerty", layout());
		k.act("nextkeyboard");
		assertEquals("bepo", layout());
		assertEquals(Shared.Keyboards.BY_APP + "k3", p().getString(key, ""));
		assertEquals("k1", InUse.now(p()));
	}

	@Test
	public void theLanguagesOfAKeyboardAreTold() {
		three();
		assertEquals(Arrays.asList("en"), InUse.languages(app(), "k2"));
		assertEquals(Arrays.asList("fr", "de"), InUse.languages(app(), ""));
		assertEquals(
			Shared.Texts.KEYBOARDS_NO_LANGUAGE,
			InUse.told(app(), new OwnKeyboards.One("k1", "azerty", new ArrayList<String>(), null))
		);
		// The code of a language that this version does not know, and one whose words are not there.
		assertEquals("ja", InUse.told(app(), new OwnKeyboards.One("k1", "azerty", Arrays.asList("ja"), null)));
		given("k3", "bepo", Arrays.asList("es"), null);
		String told = InUse.told(app(), InUse.all(app()).of("k3"));
		assertTrue(told, told.startsWith("Espagnol\n"));
		assertTrue(told, told.contains(Languages.status(app(), "es")));
	}

	/** Known.mend() takes such a list away before anyone reads it: one that is read all the same stops at once. */
	@Test
	public void aDamagedListIsNotReadAsAnother() {
		p().edit().putString(InUse.LIST, "[{").commit();
		try {
			InUse.all(app());
			fail("a damaged list was read");
		} catch (IllegalStateException e) {
			assertTrue(e.getCause() instanceof org.json.JSONException);
		}
	}

	@Test
	public void whoHasNoKeyboardInUseReadsInTheLanguageChosen() {
		p().edit().putString(InUse.SPOKEN, "en-GB").commit();
		Lecture.Host h = new Lecture.Host() {
			public void said(String message) {}
		};
		assertEquals("en-GB", h.spoken(app()));
	}

	@Test
	public void anActionAsksWhichKeyboard() throws Exception {
		three();
		final List<String> chosen = new ArrayList<String>();
		Reglages a = page();
		ActionPick.need(
			new Ui(a),
			Needs.KEYBOARD,
			"",
			new ActionPick.Chosen() {
				void chosen(String action) {
					chosen.add(action);
				}
			}
		);
		choose(InUse.title(a, InUse.all(a).of("k2")));
		assertEquals("[keyboard=k2]", chosen.toString());
	}

	/** The long presses shown are those of the languages of the keyboard in use. */
	@Test
	public void thePageOfHeldKeysFollowsTheKeyboard() throws Exception {
		three();
		Reglages a = page();
		a.show(Reglages.HELD);
		settled();
		String french = texts(a).toString();
		given("k1", "azerty", Arrays.asList("de"), null);
		a.show(Reglages.HELD);
		settled();
		assertNotEquals(french, texts(a).toString());
	}

	@Test
	public void whatTheWindowOfAKeyboardOffers() throws Exception {
		three();
		given("k1", "azerty", Arrays.asList("fr", "ja"), "Maison");
		Reglages a = page();
		a.show(Reglages.LAYOUTS);
		// A language this version does not know stays; one more comes after it.
		touch(a, "Maison · FR JA");
		choose(Shared.Texts.KEYBOARDS_LANGUAGES);
		android.widget.ListView l = ((android.app.AlertDialog) ShadowDialog.getLatestDialog()).getListView();
		l.performItemClick(l, Languages.place("es"), 0);
		agree();
		assertEquals(Arrays.asList("fr", "ja", "es"), InUse.all(a).of("k1").languages);
		// The name is there to change; without any, the layout names the keyboard again.
		touch(a, "Maison · FR JA ES");
		choose(Shared.Texts.KEYBOARDS_NAME);
		assertEquals("Maison", field(ShadowDialog.getLatestDialog().getWindow().getDecorView()).getText().toString());
		named(" ");
		assertNull(InUse.all(a).of("k1").name);
	}

	@Test
	public void theListIsNeitherTooLongNorEmpty() throws Exception {
		three();
		filled();
		Reglages a = page();
		a.show(Reglages.LAYOUTS);
		assertFalse(texts(a).contains(Shared.Texts.KEYBOARDS_ADD));
		touch(a, InUse.title(a, InUse.all(a).of("k2")));
		assertFalse(lines().contains(Shared.Texts.KEYBOARDS_COPY));
		assertTrue(lines().contains(Shared.Texts.KEYBOARDS_REMOVE));
		OwnKeyboards one = OwnKeyboards.first("azerty", Arrays.asList("fr"));
		one.change(new OwnKeyboards.One("k1", "azerty", Arrays.asList("fr"), "Seul"));
		InUse.write(a, one, "k1");
		a.show(Reglages.LAYOUTS);
		touch(a, "Seul · FR");
		assertTrue(lines().contains(Shared.Texts.KEYBOARDS_COPY));
		assertFalse("The last one stays", lines().contains(Shared.Texts.KEYBOARDS_REMOVE));
	}
}

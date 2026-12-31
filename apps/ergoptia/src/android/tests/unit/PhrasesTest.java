package keyboard;

import android.text.InputType;
import android.view.inputmethod.EditorInfo;
import java.io.File;
import java.lang.reflect.Field;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.List;
import javax.crypto.Mac;
import javax.crypto.spec.SecretKeySpec;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;
import org.robolectric.shadows.ShadowLooper;

/** The phrases typed often: the cases both phones replay, then what the keyboard keeps of them and proposes. */
public class PhrasesTest extends Bench {

	private static final String PHRASE = "merci pour votre message";
	private static final int TEXT = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE;
	private final Vault.Box usual = Vault.box;
	private final PhraseBook.Printer printer = PhraseBook.printer;

	/** What makes the prints here, as the Keystore does on a phone. */
	static PhraseBook.Printer printer() {
		return new PhraseBook.Printer() {
			public byte[] print(byte[] text) throws java.security.GeneralSecurityException {
				Mac m = Mac.getInstance("HmacSHA256");
				m.init(new SecretKeySpec(new byte[32], "HmacSHA256"));
				return m.doFinal(text);
			}
		};
	}

	@Before
	public void open() throws Exception {
		Vault.box = SecretsTest.box();
		PhraseBook.printer = printer();
		start(1170);
		field(TEXT);
	}

	@After
	public void close() {
		Vault.box = usual;
		PhraseBook.printer = printer;
	}

	private static JSONObject vectors() throws Exception {
		Path file = Paths.get(
			System.getProperty("ergopti.packages"),
			"features/touch-keyboard/tests/common/unit/phrase_vectors.json"
		);
		return new JSONObject(new String(Files.readAllBytes(file), "UTF-8"));
	}

	@Test
	public void aPhraseIsWhatTheSharedCasesSay() throws Exception {
		JSONArray cases = vectors().getJSONArray("phrases");
		Assert.assertTrue(cases.length() > 0);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject c = cases.getJSONObject(i);
			String got = Phrases.of(c.getString("text"));
			Assert.assertEquals(c.getString("text"), c.isNull("phrase") ? null : c.getString("phrase"), got);
			if (got != null) Assert.assertEquals(c.getString("same"), Phrases.same(got));
		}
	}

	@Test
	public void theCountsAnswerTheSharedCases() throws Exception {
		JSONArray cases = vectors().getJSONArray("ledger");
		Assert.assertTrue(cases.length() > 0);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject c = cases.getJSONObject(i);
			JSONObject refuse = c.optJSONObject("refuse");
			JSONArray typed = c.getJSONArray("typed"),
				proposed = new JSONArray();
			List<Phrases.Count> all = new ArrayList<Phrases.Count>();
			for (int k = 0; k < typed.length(); k++) {
				long day = typed.getJSONArray(k).getLong(0);
				if (refuse != null && refuse.getInt("before") == k + 1) Phrases.refuse(all, refuse.getString("phrase"), day);
				if (Phrases.typed(all, typed.getJSONArray(k).getString(1), day, true)) proposed.put(k + 1);
			}
			Assert.assertEquals(c.getString("name"), c.getJSONArray("proposed").toString(), proposed.toString());
			Assert.assertEquals(c.getString("name"), c.getInt("kept"), all.size());
		}
	}

	@Test
	public void theOldestCountsLeaveWhenThereAreTooMany() {
		List<Phrases.Count> all = new ArrayList<Phrases.Count>();
		for (int i = 0; i <= Shared.Phrases.MOST; i++) Phrases.typed(all, "p" + i, i / 100, true);
		Assert.assertEquals(Shared.Phrases.MOST, all.size());
	}

	@Test
	public void oneThatWaitsForAnotherIsProposedAtItsNextTyping() {
		List<Phrases.Count> all = new ArrayList<Phrases.Count>();
		for (int i = 0; i < Shared.Phrases.TIMES + 2; i++) Assert.assertFalse(Phrases.typed(all, "a", 1, false));
		Assert.assertTrue(Phrases.typed(all, "a", 1, true));
	}

	private void write(String s, int times) throws Exception {
		for (int i = 0; i < times; i++) {
			for (int c = 0; c < s.length(); c++) k.value(s.substring(c, c + 1));
			k.value(".");
			k.value(" ");
		}
		filed();
	}

	/** Waits for the thread of the files, then for what it posts. */
	static void filed() throws Exception {
		Field f = Clips.class.getDeclaredField("WRITER");
		f.setAccessible(true);
		for (int i = 0; i < 3; i++) {
			((java.util.concurrent.ExecutorService) f.get(null))
				.submit(
					new Runnable() {
						public void run() {}
					}
				)
				.get();
			ShadowLooper.idleMainLooper();
		}
	}

	private String waits() throws Exception {
		return ((PhraseBook) f(k, "phrases")).proposed();
	}

	private Tip offered(String label) {
		for (Tip t : view().tips) if (t.label.equals(label)) return t;
		return null;
	}

	private KeyboardView view() {
		try {
			return (KeyboardView) f(k, "view");
		} catch (Exception e) {
			throw new AssertionError(e);
		}
	}

	private File kept(String name) {
		return new File(k.getFilesDir(), name);
	}

	/** Everything this feature keeps, as it stands on the phone. */
	private String files() throws Exception {
		StringBuilder b = new StringBuilder();
		for (String name : new String[] { "phrases.txt", "phrases.bin" })
			if (kept(name).exists()) b.append(
				new String(Files.readAllBytes(kept(name).toPath()), StandardCharsets.ISO_8859_1)
			);
		return b.toString().toLowerCase();
	}

	@Test
	public void theFifthTypingProposesAndNoFileSaysThePhrase() throws Exception {
		write(PHRASE, 4);
		Assert.assertNull("not yet", waits());
		Assert.assertTrue("counted", kept("phrases.txt").exists());
		Assert.assertFalse("no text before the fifth", kept("phrases.bin").exists());
		Assert.assertFalse(files().contains("merci"));
		write(PHRASE, 1);
		Assert.assertNotNull(waits());
		Assert.assertEquals(PHRASE, Phrases.same(waits()));
		Assert.assertTrue(kept("phrases.bin").exists());
		Assert.assertFalse("encrypted", files().contains("merci"));
		Assert.assertNotNull("the bar offers it", offered(Shared.Texts.PHRASES_REFUSE));
	}

	@Test
	public void oneTouchRefusesItForGood() throws Exception {
		write(PHRASE, 5);
		offered(Shared.Texts.PHRASES_REFUSE).run();
		filed();
		Assert.assertNull(waits());
		Assert.assertFalse("the text is gone", kept("phrases.bin").exists());
		Assert.assertNull(offered(Shared.Texts.PHRASES_REFUSE));
		write(PHRASE, 6);
		Assert.assertNull("never again", waits());
	}

	@Test
	public void proposeNoMoreTurnsTheOptionOffAndForgets() throws Exception {
		write(PHRASE, 5);
		offered(Shared.Texts.PHRASES_NEVER).run();
		filed();
		Assert.assertFalse(PhraseBook.on(Store.prefs(k)));
		Assert.assertEquals("", files());
		write(PHRASE, 6);
		Assert.assertNull(waits());
		Assert.assertEquals("", files());
	}

	@Test
	public void theHotstringMadeOfItWritesItAndEndsTheProposal() throws Exception {
		write(PHRASE, 5);
		String text = waits();
		for (Tip t : view().tips)
			if (t.label.equals(Shared.Texts.PHRASES_OFFER.replace("{phrase}", Selected.one(text)))) {
				t.run();
				break;
			}
		k.value("m");
		k.value("v");
		((Selected) f(k, "selected")).save();
		filed();
		Assert.assertTrue(Store.mine(k), Store.mine(k).contains("mv" + Hotstrings.MAGIC + " = " + text));
		Assert.assertNull(waits());
		write(PHRASE, 6);
		Assert.assertNull("a hotstring writes it already", waits());
	}

	@Test
	public void aPasswordAndAPrivateFieldAreNeverCounted() throws Exception {
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		write(PHRASE, 6);
		Assert.assertEquals("", files());
		EditorInfo a = new EditorInfo();
		a.inputType = TEXT;
		a.imeOptions = EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		k.onStartInput(a, false);
		k.onStartInputView(a, false);
		write(PHRASE, 6);
		Assert.assertEquals("", files());
	}

	@Test
	public void aMessageSentByTheButtonOfTheApplicationCounts() throws Exception {
		for (int i = 0; i < 5; i++) {
			write(PHRASE);
			k.f.e.clear();
			k.onUpdateSelection(PHRASE.length(), PHRASE.length(), 0, 0, -1, -1);
		}
		filed();
		Assert.assertEquals(PHRASE, Phrases.same(waits()));
	}

	@Test
	public void whatTheKeysDidNotWriteIsNotCounted() throws Exception {
		PhraseBook b = (PhraseBook) f(k, "phrases");
		for (int i = 0; i < 6; i++) b.ended("Un texte collé depuis ailleurs.");
		filed();
		Assert.assertEquals("", files());
	}

	@Test
	public void theNotificationIsOffAtFirstAndSaysNothingOfThePhrase() throws Exception {
		Assert.assertFalse(Shared.Defaults.NOTICE_PHRASE);
		write(PHRASE, 5);
		Assert.assertTrue(PhraseBook.waits(k));
		for (int i = 0; i < Shared.Notices.KINDS_ID.length; i++) if (
			Shared.Notices.KINDS_ID[i].equals("noticePhrase")
		) Assert.assertFalse((Shared.Notices.KINDS_TITLE[i] + Shared.Notices.KINDS_TEXT[i]).contains("{"));
	}
}

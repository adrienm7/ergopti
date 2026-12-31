package keyboard;

import android.app.*;
import android.content.*;
import android.os.PersistableBundle;
import android.text.InputType;
import android.view.*;
import android.view.inputmethod.EditorInfo;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.SecureRandom;
import java.util.*;
import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The sensitive copies and the passwords typed: kept as long as chosen, encrypted, and forgotten on time. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class SecretsTest extends Bench {

	private static final int WORDS = InputType.TYPE_CLASS_TEXT,
		HIDDEN = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD,
		MINUTE = 60000;
	private final Vault.Box usual = Vault.box;
	private Clips clips;

	/** The same cipher as the phone, with a key of this test: no computer has the Keystore of Android. */
	static Vault.Box box() throws Exception {
		KeyGenerator g = KeyGenerator.getInstance("AES");
		g.init(256);
		final SecretKey key = g.generateKey();
		return new Vault.Box() {
			public byte[] seal(byte[] clear) throws java.security.GeneralSecurityException {
				byte[] iv = new byte[12];
				new SecureRandom().nextBytes(iv);
				Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
				c.init(Cipher.ENCRYPT_MODE, key, new GCMParameterSpec(128, iv));
				return Vault.joined(iv, c.doFinal(clear));
			}

			public byte[] open(byte[] sealed) throws java.security.GeneralSecurityException {
				Cipher c = Cipher.getInstance("AES/GCM/NoPadding");
				c.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(128, sealed, 0, 12));
				return c.doFinal(sealed, 12, sealed.length - 12);
			}
		};
	}

	@Before
	public void safe() throws Exception {
		Vault.box = box();
	}

	@After
	public void unsafe() {
		Vault.box = usual;
	}

	private void open() throws Exception {
		start(1170);
		clips = (Clips) f(k, "clips");
	}

	private void copy(String text, boolean marked) {
		ClipData d = ClipData.newPlainText("a", text);
		if (marked) {
			PersistableBundle x = new PersistableBundle();
			x.putBoolean("android.content.extra.IS_SENSITIVE", true);
			d.getDescription().setExtras(x);
		}
		((ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(d);
		ShadowLooper.idleMainLooper();
	}

	private void in(String app, int type) throws Exception {
		k.i.packageName = app;
		field(type);
	}

	private void typed(String text) {
		k.f.e.append(text);
		k.onUpdateSelection(0, 0, k.f.e.length(), k.f.e.length(), -1, -1);
	}

	/** Every byte this application wrote on the phone, as text. */
	private String disk() throws Exception {
		// The words are unpacked aside, through a file that goes away once they are read.
		quieted();
		written();
		StringBuilder b = new StringBuilder();
		Deque<File> todo = new ArrayDeque<>(Collections.singletonList(k.getFilesDir().getParentFile()));
		while (!todo.isEmpty()) {
			File f = todo.pop();
			File[] in = f.listFiles();
			if (in != null) todo.addAll(Arrays.asList(in));
			else if (f.length() < 1 << 20) b.append(new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8));
		}
		return b.toString();
	}

	private boolean kept(String text) {
		for (Clips.Clip x : clips.all) if (x.text.equals(text)) return true;
		return false;
	}

	private void older(String text, long by) {
		for (Clips.Clip x : clips.all) if (x.text.equals(text)) x.at -= by;
	}

	/** Kept an hour from the start, in clear on the page and never in clear on the disk; the next keyboard has it too. */
	@Test
	public void keptAnHour() throws Exception {
		open();
		copy("s3cret-A", true);
		in("org.bank", HIDDEN);
		clips.add("s3cret-B");
		in("org.sms", WORDS);
		copy("un texte", false);
		Assert.assertTrue(kept("s3cret-A") && kept("s3cret-B"));
		String disk = disk();
		Assert.assertFalse("in clear on the disk", disk.contains("s3cret"));
		Assert.assertTrue("the others are where they were", disk.contains("un texte"));
		Assert.assertFalse(Backup.write(k).contains("s3cret"));
		k.clips();
		settle();
		shot(fr, "secrets");
		Assert.assertNotNull(starting(fr, "Copie sensible : s3cret-A"));
		k.close();
		Clips next = new Clips(k, k);
		Assert.assertEquals(3, next.all.size());
		Assert.assertTrue(next.all.get(1).sensitive && next.all.get(2).sensitive && !next.all.get(0).sensitive);
		next.stop();
		older("s3cret-A", 59 * MINUTE);
		older("s3cret-B", 61 * MINUTE);
		clips.tidy();
		Assert.assertTrue(kept("s3cret-A"));
		Assert.assertFalse(kept("s3cret-B"));
	}

	private static View starting(View w, String said) {
		if (w.getVisibility() == View.VISIBLE && ("" + w.getContentDescription()).startsWith(said)) return w;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) {
			View f = starting(((ViewGroup) w).getChildAt(i), said);
			if (f != null) return f;
		}
		return null;
	}

	/** Each time that can be chosen holds, and « never » takes away what was there. */
	@Test
	public void eachDuration() throws Exception {
		open();
		for (int minutes : Shared.Clipboard.SENSITIVE_MINUTES_COUNT) {
			Store.prefs(k).edit().putInt(ClipLimits.SENSITIVE, 60).putInt("clipDays", 30).commit();
			ShadowLooper.idleMainLooper();
			clips.all.clear();
			copy("mot-" + minutes, true);
			Store.prefs(k).edit().putInt(ClipLimits.SENSITIVE, minutes).commit();
			ShadowLooper.idleMainLooper();
			Assert.assertEquals("" + minutes, minutes != 0, kept("mot-" + minutes));
			if (minutes == 0) {
				copy("jamais", true);
				Assert.assertFalse(kept("jamais"));
				written();
				Assert.assertFalse(new Vault(k, Vault.COPIES).file.exists());
				continue;
			}
			long time = minutes < 0 ? 30L * 24 * 60 : minutes;
			older("mot-" + minutes, time * MINUTE - 5000);
			clips.tidy();
			Assert.assertTrue("" + minutes, kept("mot-" + minutes));
			older("mot-" + minutes, 10000);
			clips.tidy();
			Assert.assertFalse("" + minutes, kept("mot-" + minutes));
		}
	}

	/** What a private window gives is a sensitive copy, encrypted and gone in an hour, or nothing once so asked; a locked screen gives nothing. */
	@Test
	public void privateWindows() throws Exception {
		open();
		k.i.imeOptions |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		in("org.web", WORDS);
		Assert.assertFalse("from the start", Store.prefs(k).contains(Clips.PRIVATE));
		copy("window-A", false);
		Assert.assertTrue(clips.all.get(0).sensitive);
		Assert.assertFalse(disk().contains("window-A"));
		older("window-A", 61 * MINUTE);
		clips.tidy();
		Assert.assertEquals(0, clips.all.size());
		copy("window-B", false);
		Store.prefs(k).edit().putBoolean(Clips.PRIVATE, false).commit();
		copy("window-C", false);
		copy("window-D", true);
		Assert.assertFalse(kept("window-C") || kept("window-D"));
		lock(true);
		in("org.web", WORDS);
		copy("verrouillé", false);
		Assert.assertEquals(1, clips.all.size());
		lock(false);
	}

	/** A password field is offered it for all its time, an ordinary one only just after the copy, and a switch stops both. */
	@Test
	public void offered() throws Exception {
		open();
		in("org.mail", WORDS);
		copy("s3cret-A", true);
		k.captured();
		Assert.assertTrue(bar(), bar().startsWith(Icons.LOCK + ":s3cret-A;"));
		clips.used();
		k.captured();
		Assert.assertFalse(bar(), bar().contains("s3cret"));
		in("org.bank", HIDDEN);
		lay();
		shot(fr, "secrets_bar");
		Assert.assertEquals(Icons.LOCK + ":s3cret-A;", bar());
		v.tips.get(0).run();
		eq("s3cret-A");
		in("org.code", InputType.TYPE_CLASS_NUMBER);
		Assert.assertEquals("no code in it", "", bar());
		copy("4821", true);
		clips.used();
		in("org.code", InputType.TYPE_CLASS_NUMBER);
		Assert.assertEquals(Icons.LOCK + ":4821;", bar());
		in("org.code", InputType.TYPE_CLASS_NUMBER | InputType.TYPE_NUMBER_VARIATION_PASSWORD);
		Assert.assertTrue(bar(), bar().contains(":4821;"));
		older("s3cret-A", 61 * MINUTE);
		older("4821", 61 * MINUTE);
		in("org.bank", HIDDEN);
		Assert.assertEquals("past its time, whatever the list still holds", "", bar());
		copy("s3cret-C", true);
		Store.prefs(k).edit().putBoolean(ClipTips.SECRETS, false).commit();
		in("org.bank", HIDDEN);
		Assert.assertEquals("", bar());
		in("org.mail", WORDS);
		copy("s3cret-D", true);
		k.captured();
		Assert.assertFalse(bar(), bar().contains("s3cret"));
		lock(true);
		Store.prefs(k).edit().putBoolean(ClipTips.SECRETS, true).commit();
		in("org.bank", HIDDEN);
		Assert.assertEquals("", bar());
		lock(false);
	}

	/** Masked, nothing says it before it is asked, and it is still pasted whole. */
	@Test
	public void masked() throws Exception {
		open();
		copy("s3cret-A", true);
		Store.prefs(k).edit().putBoolean(Clips.MASK, true).commit();
		k.captured();
		Assert.assertTrue(bar(), bar().startsWith(Icons.LOCK + ":••••••••;"));
		v.tips.get(0).run();
		eq("s3cret-A");
		k.clips();
		settle();
		shot(fr, "secrets_masked");
		Assert.assertNull(says(fr, "s3cret-A"));
		View cell = starting(fr, "Copie sensible : masquée");
		Assert.assertFalse(("" + cell.getContentDescription()).contains("s3cret"));
		named(fr, "Rechercher une copie").performClick();
		type("s3cret");
		settle();
		Assert.assertNull("a search does not tell it either", starting(fr, "Copie sensible"));
		named(fr, "Fermer la recherche").performClick();
		settle();
		starting(fr, "Copie sensible").performLongClick();
		settle();
		Assert.assertNull(says(fr, "Coller une partie"));
		press(fr, "Afficher");
		Assert.assertNotNull(says(fr, "s3cret-A"));
	}

	/** A pin, a name or a group keeps it for good: each asks before. */
	@Test
	public void pinnedOnlyWhenSure() throws Exception {
		open();
		copy("s3cret-A", true);
		k.clips();
		settle();
		Clips.Clip x = clips.all.get(0);
		for (String way : new String[] { "Épingler", "Nommer", "Groupe" }) {
			starting(fr, "Copie sensible").performLongClick();
			settle();
			press(fr, way);
			press(fr, "Non");
			Assert.assertFalse(way, x.pinned);
		}
		swipe(starting(fr, "Copie sensible"), .6f);
		Assert.assertFalse(x.pinned);
		press(fr, "La garder");
		Assert.assertTrue(x.pinned);
		older("s3cret-A", 400L * 24 * 60 * MINUTE);
		clips.tidy();
		Assert.assertTrue(kept("s3cret-A"));
		Assert.assertFalse(disk().contains("s3cret"));
		x.sort("banque", "");
		clips.save();
		k.close();
		in("org.sms", WORDS);
		after("ban");
		Assert.assertFalse(bar(), bar().contains("s3cret"));
	}

	private ShadowAlarmManager alarms() {
		return Shadows.shadowOf((AlarmManager) k.getSystemService(Context.ALARM_SERVICE));
	}

	/** Android wakes the application when the first one leaves, with or without a keyboard. */
	@Test
	public void onTimeWithoutAKeyboard() throws Exception {
		open();
		copy("s3cret-A", true);
		long at = clips.all.get(0).at + 60L * MINUTE;
		Assert.assertEquals(at, alarms().getScheduledAlarms().get(0).getTriggerAtMs());
		older("s3cret-A", 61 * MINUTE);
		new Forget().onReceive(k, new Intent().setAction(Vault.COPIES));
		Assert.assertFalse("the keyboard that lives forgets it", kept("s3cret-A"));
		Assert.assertEquals(0, alarms().getScheduledAlarms().size());
		copy("s3cret-B", true);
		copy("s3cret-C", true);
		older("s3cret-B", 61 * MINUTE);
		written();
		// The keyboard is gone, with a file that holds both.
		List<Clips.Clip> both = ClipFile.now(clips.all);
		k.onDestroy();
		written();
		new Vault(k, Vault.COPIES).write(both);
		new Forget().onReceive(k, new Intent().setAction(Vault.COPIES));
		written();
		List<Clips.Clip> left = new Vault(k, Vault.COPIES).read();
		Assert.assertEquals(1, left.size());
		Assert.assertEquals("s3cret-C", left.get(0).text);
		Assert.assertEquals(1, alarms().getScheduledAlarms().size());
		new Forget().onReceive(k, new Intent().setAction("other"));
		// Another keyboard starts with what is left.
		Clips next = new Clips(k, k);
		Assert.assertEquals(1, next.all.size());
		next.stop();
	}

	/** A phone whose Keystore fails keeps nothing on its disk, in clear or not, and the log does not tell. */
	@Test
	public void noKeyNoFile() throws Exception {
		open();
		final Vault.Box good = Vault.box;
		copy("s3cret-A", true);
		written();
		File f = new Vault(k, Vault.COPIES).file;
		Assert.assertTrue(f.exists());
		for (final Exception e : new Exception[] {
			new java.security.KeyStoreException("s3cret"),
			new IllegalStateException("s3cret"),
			new IOException("s3cret"),
		}) {
			Vault.box = new Vault.Box() {
				public byte[] seal(byte[] b) throws java.security.GeneralSecurityException, IOException {
					if (e instanceof IOException) throw (IOException) e;
					if (e instanceof RuntimeException) throw (RuntimeException) e;
					throw (java.security.GeneralSecurityException) e;
				}

				public byte[] open(byte[] b) throws java.security.GeneralSecurityException, IOException {
					return seal(b);
				}
			};
			copy("s3cret-" + e.getClass().getSimpleName(), true);
			written();
			Assert.assertFalse("" + e, f.exists());
			Assert.assertTrue("still in memory", kept("s3cret-A"));
			Files.write(f.toPath(), new byte[] { 1, 2, 3 });
			Assert.assertEquals(0, new Vault(k, Vault.COPIES).read().size());
			Assert.assertFalse("what nothing opens is deleted", f.exists());
		}
		Vault.box = good;
		for (ShadowLog.LogItem i : ShadowLog.getLogs()) {
			Assert.assertFalse(i.msg, ("" + i.msg).contains("s3cret"));
			if ("Clavier".equals(i.tag)) Assert.assertFalse("" + i.throwable, ("" + i.throwable).contains("s3cret"));
		}
	}

	/** Off until asked for: a password typed is then nowhere. On, it comes back in its application alone, for its time. */
	@Test
	public void typedPasswords() throws Exception {
		open();
		in("org.bank", HIDDEN);
		typed("hunter2-long");
		in("org.sms", WORDS);
		in("org.bank", HIDDEN);
		Assert.assertEquals("", bar());
		Assert.assertFalse(disk().contains("hunter2"));
		Assert.assertFalse(new Vault(k, Vault.TYPED).file.exists());

		Store.prefs(k).edit().putInt(ClipLimits.TYPED, 60).commit();
		ShadowLooper.idleMainLooper();
		in("org.bank", HIDDEN);
		typed("hunter2");
		typed("-long");
		// The application empties the field as it sends it.
		k.f.e.clear();
		typed("");
		in("org.sms", WORDS);
		Assert.assertFalse(bar(), bar().contains("hunter2"));
		Assert.assertEquals("it is no copy", 0, clips.all.size());
		in("org.other", HIDDEN);
		Assert.assertEquals("", bar());
		in("org.bank", HIDDEN);
		Assert.assertEquals(Icons.LOCK + ":hunter2-long;", bar());
		v.tips.get(0).run();
		eq("hunter2-long");
		Assert.assertFalse(disk().contains("hunter2"));
		Assert.assertFalse(Backup.write(k).contains("hunter2"));
		Assert.assertTrue(new Vault(k, Vault.TYPED).file.exists());

		// Erased letter after letter, told as dots, too short, or in a private window: nothing to keep.
		for (String s : new String[] { "abcd", "abc", "ab", "a", "" }) {
			k.f.e.clear();
			typed(s);
		}
		in("org.dots", HIDDEN);
		typed("••••••••");
		in("org.short", HIDDEN);
		typed("abc");
		k.i.imeOptions |= EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		in("org.private", HIDDEN);
		typed("hunter3-long");
		k.i.imeOptions &= ~EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING;
		in("org.sms", WORDS);
		Typed t = (Typed) f(k, "typed");
		for (String app : new String[] { "org.dots", "org.short", "org.private" })
			Assert.assertEquals(app, 0, t.of(app).size());
		Assert.assertEquals(1, t.of("org.bank").size());

		// A locked screen shows none, whoever holds the phone.
		lock(true);
		in("org.bank", HIDDEN);
		Assert.assertEquals("", bar());
		k.clips();
		Assert.assertEquals("no history either", 2, fr.getChildCount());
		v.tips.get(0).run(); // What the bar says of it.
		lock(false);
		in("org.bank", HIDDEN);
		Assert.assertTrue(bar(), bar().contains("hunter2-long"));
		in("org.sms", WORDS);

		// The next keyboard has it, until its time.
		written();
		Typed next = new Typed(k);
		written();
		Assert.assertEquals(1, next.of("org.bank").size());
		next.of("org.bank").get(0).at -= 61L * MINUTE;
		Assert.assertEquals(0, next.of("org.bank").size());
		new Forget().onReceive(k, new Intent().setAction(Vault.TYPED));
		written();
		Assert.assertFalse(new Vault(k, Vault.TYPED).file.exists());
		next.stop();
	}

	/** Turned off again, or forgotten by its button, nothing is left. */
	@Test
	public void typedForgotten() throws Exception {
		open();
		File f = new Vault(k, Vault.TYPED).file;
		for (int way = 0; way < 3; way++) {
			Store.prefs(k).edit().putInt(ClipLimits.TYPED, 60).commit();
			ShadowLooper.idleMainLooper();
			in("org.bank", HIDDEN);
			typed("hunter2-long");
			in("org.sms", WORDS);
			written();
			Assert.assertTrue(f.exists());
			if (way == 0) Store.prefs(k).edit().putInt(ClipLimits.TYPED, 0).commit();
			else {
				if (way == 2) k.onDestroy();
				written();
				Typed.forgetAll(k);
			}
			ShadowLooper.idleMainLooper();
			written();
			Assert.assertFalse("" + way, f.exists());
		}
	}

	/** The settings say the room taken, and each button removes what it says. */
	@Test
	public void room() throws Exception {
		Assert.assertEquals("0 ko", ClipSafe.shown(0));
		Assert.assertEquals("1 ko", ClipSafe.shown(1));
		Assert.assertEquals("1,5 Mo", ClipSafe.shown(1500000));
		Assert.assertEquals("2 Go", ClipSafe.shown(2000000000L));
		open();
		copy("un texte", false);
		copy("s3cret-A", true);
		clips.all.get(0).pinned = true;
		copy("épinglé", false);
		clips.all.get(0).pinned = true;
		File p = new File(k.getCacheDir(), "a.png");
		android.graphics.Bitmap b = android.graphics.Bitmap.createBitmap(40, 40, android.graphics.Bitmap.Config.ARGB_8888);
		try (FileOutputStream o = new FileOutputStream(p)) {
			b.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, o);
		}
		clips.add(p, "image/png");
		written();
		Reglages a = page();
		a.show(Reglages.CLIPS);
		settle();
		android.view.View all = a.findViewById(android.R.id.content);
		Assert.assertNotNull(says(all, "3 textes et 1 image. Toucher pour libérer"));
		Assert.assertTrue(ClipSafe.weight(a) > 0);
		a.show(Reglages.SECRETS);
		settle();
		press(all, "Oublier les copies sensibles");
		a.show(Reglages.CLIPS);
		settle();
		Assert.assertFalse("a pinned one too", kept("s3cret-A"));
		String[] left = { "2", "1", "0" },
			what = { "Les images, sauf les épinglées", "Tout, sauf ce qui est épinglé", "Tout" };
		for (int i = 0; i < left.length; i++) {
			row(all, "Place utilisée");
			AlertDialog d = (AlertDialog) ShadowDialog.getLatestDialog();
			says(d.getWindow().getDecorView(), what[i]).performClick();
			ShadowLooper.idleMainLooper();
			Assert.assertEquals(left[i], "" + clips.all.size());
		}
		Assert.assertEquals(0, Clips.pictures(k).list().length);
		a.show(Reglages.SECRETS);
		settle();
		press(all, "Oublier les mots de passe tapés");
		Assert.assertEquals("Mots de passe oubliés", ShadowToast.getTextOfLatestToast());
		// Without any keyboard, the files are read.
		k.onDestroy();
		a.show(Reglages.CLIPS);
		settle();
		Assert.assertNotNull(says(all, "0 texte et 0 image. Toucher pour libérer"));
	}

	/** Touches the row that says this. */
	private void row(View all, String text) {
		View w = says(all, text);
		while (!w.hasOnClickListeners()) w = (View) w.getParent();
		w.performClick();
		ShadowLooper.idleMainLooper();
	}

	@Override
	void press(View w, String text) {
		View t = says(w, text);
		Assert.assertNotNull(text, t);
		while (!t.hasOnClickListeners()) t = (View) t.getParent();
		t.performClick();
		settle();
	}

	/** Every other limit is the user's: the length of a text, of all, and « no limit ». */
	@Test
	public void limitsOfTexts() throws Exception {
		open();
		char[] c = new char[60000];
		Arrays.fill(c, 'a');
		String big = new String(c);
		Store.prefs(k).edit().putInt(Clips.LONGEST, 10000).commit();
		copy(big, false);
		Assert.assertEquals(0, clips.all.size());
		Store.prefs(k).edit().putInt(Clips.LONGEST, 100000).putInt(Clips.WEIGHT, 1000000).putInt(Clips.KEEP, 0).commit();
		for (int i = 0; i < 20; i++) copy(big + i, false);
		Assert.assertEquals("a million letters", 16, clips.all.size());
		Store.prefs(k).edit().putInt(ClipLimits.CODES, 1).commit();
		copy("493021", false);
		older("493021", 2 * MINUTE);
		clips.tidy();
		Assert.assertFalse(kept("493021"));
		Store.prefs(k).edit().putInt(ClipLimits.CODES, -1).commit();
		copy("493021", false);
		older("493021", 2L * 24 * 60 * MINUTE);
		clips.tidy();
		Assert.assertTrue(kept("493021"));
	}
}

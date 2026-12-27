package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import java.util.ArrayList;
import java.util.List;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The history of copies and the screenshots. */
public class ClipsTest extends Bench {

	/** Over the lock screen, nothing copied, learned or searched shows, whatever the field. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void lockedScreen() throws Exception {
		start(1170);
		ready();
		((android.content.ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(
			ClipData.newPlainText("a", "493021")
		);
		ShadowLooper.idleMainLooper();
		lock(true);
		for (int type : new int[] { InputType.TYPE_CLASS_TEXT, InputType.TYPE_CLASS_NUMBER }) {
			field(type);
			k.captured();
			Assert.assertFalse(bar(), bar().contains("493021"));
			k.clips();
			Assert.assertEquals(2, fr.getChildCount());
			k.tool(4);
			Assert.assertEquals(2, fr.getChildCount());
			k.onFinishInputView(false);
			field(type);
			k.f.e.append("bonj");
			k.onUpdateSelection(0, 0, 4, 4, -1, -1);
			Assert.assertEquals("", bar());
		}
		lock(false);
		field(InputType.TYPE_CLASS_NUMBER);
		k.captured();
		Assert.assertTrue(bar(), bar().contains("493021"));
		k.clips();
		Assert.assertEquals(3, fr.getChildCount());
	}

	/** A copied book does not hold the keys back. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void hugeCopy() throws Exception {
		start(1170);
		StringBuilder b = new StringBuilder("  Début 😀");
		while (b.length() < 90000) b.append(" mot 1234");
		((android.content.ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE)).setPrimaryClip(
			ClipData.newPlainText("a", b)
		);
		ShadowLooper.idleMainLooper();
		k.captured();
		for (Tip t : v.tips) Assert.assertTrue(t.label.length() < 500);
		Assert.assertTrue(Clips.brief(b.toString()).startsWith("Début 😀 mot"));
		Assert.assertEquals("a b", Clips.brief(" a \n b "));
		Assert.assertNull(Pad.code(b.toString()));
		k.clips();
		lay();
	}

	/** The address given for one picture never opens the next one. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void oneAddressOnePicture() throws Exception {
		start(1170);
		java.io.File a = Partage.fresh(k, "png");
		Assert.assertTrue(a.createNewFile());
		android.net.Uri first = Partage.uri(k, a);
		java.io.File b = Partage.fresh(k, "png");
		Assert.assertTrue(b.createNewFile());
		Assert.assertNotEquals(a.getName(), b.getName());
		Assert.assertFalse(a.exists());
		Assert.assertNotEquals(first.getPath(), Partage.uri(k, b).getPath());
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void clips() throws Exception {
		start(1170);
		android.content.ClipboardManager m = (android.content.ClipboardManager) k.getSystemService(
			Context.CLIPBOARD_SERVICE
		);
		// « Jamais gardées »; what is kept otherwise is in SecretsTest.
		Store.prefs(k).edit().putInt(ClipLimits.SENSITIVE, ClipLimits.NEVER).commit();
		m.setPrimaryClip(ClipData.newPlainText("a", "premier texte"));
		ClipData s = ClipData.newPlainText("a", "secret");
		PersistableBundle x = new PersistableBundle();
		x.putBoolean("android.content.extra.IS_SENSITIVE", true);
		s.getDescription().setExtras(x);
		m.setPrimaryClip(s);
		m.setPrimaryClip(ClipData.newPlainText("a", "second"));
		ShadowLooper.idleMainLooper();
		k.captured();
		Assert.assertEquals(Icons.CLIPS + ":second;", bar());
		shot(fr, "clipbar");
		v.tips.get(0).run();
		eq("second");
		Assert.assertEquals("", bar().replaceAll(":[^;]*;", ""));
		Clips c = (Clips) f(k, "clips");
		Assert.assertEquals(2, c.all.size());
		c.all.get(1).pinned = true;
		c.all.get(1).at -= 40L * 86400000;
		c.save();
		Clips again = new Clips(k, k);
		Assert.assertEquals(2, again.all.size());
		again.all.get(1).pinned = false;
		again.save();
		Assert.assertEquals(1, new Clips(k, k).all.size());
		k.clips();
		lay();
		ShadowLooper.idleMainLooper();
		lay();
		shot(fr, "clips");
		k.close();
		Store.prefs(k).edit().putInt("clipDays", -1).commit();
		ShadowLooper.idleMainLooper();
		Assert.assertFalse(Clips.file(k).exists());
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void capture() throws Exception {
		start(1170);
		File img = new File(k.getCacheDir(), "Screenshot_1.png");
		Bitmap b = Bitmap.createBitmap(600, 900, Bitmap.Config.ARGB_8888);
		b.eraseColor(0xff2266cc);
		try (FileOutputStream o = new FileOutputStream(img)) {
			b.compress(Bitmap.CompressFormat.PNG, 100, o);
		}
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Captures.PERMISSION);
		Store.prefs(k).edit().putBoolean("captures", true).commit();
		android.net.Uri u = ContentUris.withAppendedId(android.provider.MediaStore.Images.Media.EXTERNAL_CONTENT_URI, 7);
		Shadows.shadowOf(k.getContentResolver()).registerInputStreamSupplier(u, () -> {
			try {
				return new FileInputStream(img);
			} catch (IOException e) {
				throw new RuntimeException(e);
			}
		});
		android.database.MatrixCursor[] cur = { null };
		org.robolectric.shadows.ShadowContentResolver.registerProviderInternal(
			"media",
			new ContentProvider() {
				public boolean onCreate() {
					return true;
				}

				public android.database.Cursor query(android.net.Uri q, String[] p, String s, String[] a, String o) {
					android.database.MatrixCursor c = new android.database.MatrixCursor(p);
					c.addRow(new Object[] { 7L, "/sdcard/DCIM/Screenshots/Screenshot_1.png", "image/png" });
					return c;
				}

				public String getType(android.net.Uri q) {
					return null;
				}

				public android.net.Uri insert(android.net.Uri q, ContentValues w) {
					return null;
				}

				public int delete(android.net.Uri q, String s, String[] a) {
					return 0;
				}

				public int update(android.net.Uri q, ContentValues w, String s, String[] a) {
					return 0;
				}
			}
		);
		k.i.contentMimeTypes = new String[] { "image/*" };
		k.onStartInputView(k.i, false);
		idle();
		Assert.assertTrue(bar(), bar().contains("Insérer la capture"));
		lay();
		shot(fr, "capture");
		sent = null;
		v.tips.get(0).run();
		idle();
		Assert.assertEquals(Partage.authority(k), sent.getAuthority());
		ShadowLooper.idleMainLooper();
		Assert.assertFalse(bar().contains("capture"));
		Partage p = Robolectric.setupContentProvider(Partage.class);
		try (InputStream in = new FileInputStream(p.openFile(sent, "r").getFileDescriptor())) {
			Assert.assertEquals(0x89, in.read());
		}
		try {
			p.openFile(android.net.Uri.parse("content://x/../shared_prefs/a"), "r");
			Assert.fail();
		} catch (FileNotFoundException e) {}
		k.onStartInputView(k.i, false);
		idle();
		Assert.assertFalse(bar().contains("capture"));
	}

	/** The copied texts in sight, in order. */
	List<ClipCell> clipCells(View w) {
		List<ClipCell> l = new ArrayList<>();
		if (w instanceof ClipCell && w.getVisibility() == View.VISIBLE) l.add((ClipCell) w);
		else if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) l.addAll(
			clipCells(((ViewGroup) w).getChildAt(i))
		);
		return l;
	}

	/** Some days of use, the last copy first. */
	Clips history() throws Exception {
		org.robolectric.Shadows.shadowOf(k.getPackageManager()).installPackage(courier());
		Clips c = (Clips) f(k, "clips");
		copied(c, "Rendez-vous à la gare de Lyon, voie 14, le train part à dix heures.", 4, 9, "org.sms", "Messages");
		copied(c, "#ff7a59", 3, 16, "org.dessin", "Dessin");
		copied(c, "contact@example.org", 1, 18, "org.mail", "Courrier");
		copied(c, "Dossier 482 913", 1, 11, "org.sms", "Messages");
		copied(c, "https://ergopti.fr/telechargements", 0, 0, "org.web", "Navigateur");
		copied(
			c,
			"Liste des courses : pâtes, œufs, café, beurre doux, pommes, farine, levure et chocolat noir pour le gâteau.",
			0,
			0,
			"org.notes",
			"Notes"
		);
		c.all.get(0).at++;
		c.all.get(5).pinned = true;
		c.save();
		return c;
	}

	android.content.pm.PackageInfo courier() {
		android.content.pm.PackageInfo p = new android.content.pm.PackageInfo();
		p.packageName = "org.mail";
		p.applicationInfo = new android.content.pm.ApplicationInfo();
		p.applicationInfo.packageName = "org.mail";
		p.applicationInfo.nonLocalizedLabel = "Courrier";
		return p;
	}

	ClipPage clipPage() {
		k.clips();
		settle();
		return (ClipPage) fr.getChildAt(2);
	}

	void clipStyles(String where) throws Exception {
		Clips c = history();
		File shot = new File(k.getCacheDir(), "capture.png");
		Bitmap b = Bitmap.createBitmap(540, 1170, Bitmap.Config.ARGB_8888);
		new Canvas(b).drawPaint(gradient());
		try (FileOutputStream o = new FileOutputStream(shot)) {
			b.compress(Bitmap.CompressFormat.PNG, 100, o);
		}
		c.add(shot, "image/png");
		for (int i = 0; i < ClipPage.STYLES.length; i++) {
			Store.prefs(k).edit().putString(ClipPage.STYLE, ClipPage.STYLES[i]).commit();
			ClipPage p = clipPage();
			shot(fr, "clips_" + where + "_" + ClipPage.STYLES[i]);
			reads(p, v.colors.back, where + i);
			for (ClipCell x : clipCells(p))
				Assert.assertTrue(x.getHeight() >= 44 * k.getResources().getDisplayMetrics().density);
			Assert.assertEquals(i == 2, titles(p).contains("Épinglés"));
			Assert.assertTrue(clipCells(p).get(0).getContentDescription().toString().startsWith("Rendez-vous"));
			Assert.assertEquals(i == 2, titles(p).contains("Aujourd’hui"));
			k.close();
		}
	}

	/** The titles of the list, not the filters above it. */
	String titles(View w) {
		if (w instanceof HorizontalScrollView || w instanceof ClipCell) return "";
		if (w instanceof TextView) return ((TextView) w).getText() + ";";
		String s = "";
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) s += titles(
			((ViewGroup) w).getChildAt(i)
		);
		return s;
	}

	Paint gradient() {
		Paint p = new Paint();
		p.setShader(new LinearGradient(0, 0, 540, 1170, v.colors.accent, v.colors.deep, Shader.TileMode.CLAMP));
		return p;
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void clipsPhone() throws Exception {
		start(1170);
		Store.prefs(k).edit().putString("theme", "light").commit();
		settle();
		clipStyles("phone");
	}

	@Test
	@Config(qualifiers = "w700dp-h780dp-night-420dpi")
	public void clipsUnfolded() throws Exception {
		start(1838);
		clipStyles("unfolded");
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void clipsFound() throws Exception {
		start(1170);
		history();
		ClipPage p = clipPage();
		press(p, "Hier");
		Assert.assertEquals(2, clipCells(p).size());
		press(p, "11 h");
		shot(fr, "clips_filters");
		Assert.assertEquals(1, clipCells(p).size());
		Assert.assertTrue(clipCells(p).get(0).getContentDescription().toString().startsWith("Dossier 482 913, Hier 11:25"));
		press(p, "11 h");
		press(p, "Courrier");
		Assert.assertEquals(1, clipCells(p).size());
		press(p, "Hier");
		press(p, "Courrier");
		Assert.assertEquals(6, kept(p));
		press(p, "7 jours");
		Assert.assertEquals(6, kept(p));
		press(p, "Date…");
		shot(fr, "clips_dates");
		String day = ClipTimes.day(ClipFilter.midnight(System.currentTimeMillis(), -3));
		press(p, day + " · 1 copie");
		Assert.assertEquals("Couleur : #ff7a59", clipCells(p).get(0).getContentDescription().toString().substring(0, 17));
		press(p, day);
		named(p, "Rechercher une copie").performClick();
		settle();
		type("OEUFS cafe");
		eq("");
		settle();
		shot(fr, "clips_search");
		Assert.assertEquals(1, clipCells(p).size());
		k.word();
		k.word();
		type("lien");
		settle();
		Assert.assertEquals(1, clipCells(p).size());
		type("zz");
		settle();
		Assert.assertNotNull(says(p, "Aucune copie ne correspond à cette recherche."));
		k.back();
		k.back();
		k.enter();
		eq("https://ergopti.fr/telechargements");
		Assert.assertEquals(2, fr.getChildCount());
	}

	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void clipsActions() throws Exception {
		start(1170);
		Clips c = history();
		ClipPage p = clipPage();
		clipCells(p).get(1).performLongClick();
		settle();
		shot(fr, "clips_actions");
		press(p, "Modifier");
		type("!");
		k.enter();
		type("x");
		settle();
		shot(fr, "clips_edit");
		eq("");
		press(p, "Enregistrer");
		Assert.assertTrue(c.all.get(0).text.endsWith("gâteau.!\nx"));
		press(p, "Annuler");
		Assert.assertTrue(c.all.get(0).text.endsWith("gâteau."));
		// A swipe to the left deletes, one to the right pins, a short one does nothing.
		swipe(clipCells(p).get(1), -.2f);
		Assert.assertEquals(6, c.all.size());
		swipe(clipCells(p).get(1), -.6f);
		Assert.assertEquals(5, c.all.size());
		shot(fr, "clips_undo");
		press(p, "Annuler");
		Assert.assertEquals(6, c.all.size());
		Assert.assertTrue("back at its place", c.all.get(0).text.startsWith("Liste"));
		swipe(clipCells(p).get(1), .6f);
		Assert.assertTrue(c.all.get(0).pinned);
		named(p, "Présentation").performClick();
		settle();
		press(p, "Tout effacer sauf les épinglés");
		Assert.assertEquals(2, c.all.size());
		press(p, "Annuler");
		Assert.assertEquals(6, new Clips(k, k).all.size());
		clipCells(p).get(0).performLongClick();
		settle();
		press(p, "Partager");
		Intent i = org.robolectric.Shadows.shadowOf(k).getNextStartedActivity();
		Intent sent = i.getParcelableExtra(Intent.EXTRA_INTENT);
		Assert.assertEquals(Intent.ACTION_SEND, sent.getAction());
		Assert.assertEquals(c.all.get(0).text, sent.getStringExtra(Intent.EXTRA_TEXT));
	}

	@Test
	public void clipsPrivate() throws Exception {
		start(1170);
		Clips c = (Clips) f(k, "clips");
		int type = k.i.inputType;
		Store.prefs(k).edit().putInt(ClipLimits.SENSITIVE, ClipLimits.NEVER).commit();
		k.i.packageName = "org.bank";
		k.i.inputType = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;
		k.onStartInput(k.i, false);
		c.add("hunter2");
		Assert.assertTrue("nothing comes from a password field", c.all.isEmpty());
		k.i.inputType = type;
		k.onFinishInput();
		c.add("ailleurs");
		Assert.assertEquals("copied outside of any field", "", c.all.get(0).app);
		k.onStartInput(k.i, false);
		c.add("hidden");
		Assert.assertEquals("a hidden application keeps its package as its name", "org.bank", c.all.get(0).label);
		new Clips(k, k); // The list of the copies above is written by now.
		// The history of the version before had three values in a line.
		try (FileWriter w = new FileWriter(Clips.file(k))) {
			w.write("[[" + System.currentTimeMillis() + ",1,\"avant\"]]");
		}
		Clips.Clip old = new Clips(k, k).all.get(0);
		Assert.assertEquals("avant", old.text);
		Assert.assertTrue(old.pinned && old.app.isEmpty() && old.picture.isEmpty());
	}

	@Test
	public void clipKinds() {
		String[] s = {
			"https://ergopti.fr LINK",
			"www.exemple.fr/a?b LINK",
			"moi@exemple.fr MAIL",
			"#6cb6ff COLOR",
			"#fff COLOR",
			"#ffff TEXT",
			"123456 CODE",
			"123-456 CODE",
			"123 TEXT",
			"2026 et https://ergopti.fr TEXT",
		};
		for (String x : s) {
			int at = x.lastIndexOf(' ');
			Assert.assertEquals(x, x.substring(at + 1), ClipKind.of(x.substring(0, at)).name());
		}
		Assert.assertEquals(0xffffffff, ClipKind.color("#fff"));
	}

	/** Several copies chosen in an order are pasted in it, one per line; one taken out leaves its place. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void clipsTogether() throws Exception {
		start(1170);
		history();
		ClipPage p = clipPage();
		clipCells(p).get(1).performLongClick();
		settle();
		press(p, "En choisir plusieurs");
		clipCells(p).get(2).performClick();
		settle();
		clipCells(p).get(3).performClick();
		settle();
		Assert.assertTrue(clipCells(p).get(3).getContentDescription().toString().endsWith("choisi en position 3"));
		shot(fr, "clips_together");
		eq("");
		String first = clipCells(p).get(1).getContentDescription().toString();
		clipCells(p).get(2).performClick();
		settle();
		Assert.assertTrue(clipCells(p).get(3).getContentDescription().toString().endsWith("choisi en position 2"));
		press(p, "Coller les 2");
		String[] lines = k.f.e.toString().split("\n");
		Assert.assertEquals(2, lines.length);
		Assert.assertTrue(first, first.contains(lines[0]));
		// Left without pasting, the next opening starts afresh.
		p = clipPage();
		Assert.assertNull(says(p, "Coller"));
		clipCells(p).get(1).performLongClick();
		settle();
		press(p, "En choisir plusieurs");
		press(p, "Annuler");
		k.f.e.clear();
		clipCells(p).get(1).performClick();
		eq(lines[0]);
	}
}

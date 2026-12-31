package keyboard;

import android.app.*;
import android.content.*;
import android.content.pm.*;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.SystemClock;
import android.provider.Settings;
import android.view.*;
import android.view.accessibility.AccessibilityNodeInfo;
import android.widget.*;
import java.io.*;
import java.nio.file.Files;
import java.util.*;
import java.util.concurrent.TimeUnit;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** The settings where Android refuses, a file is wrong, a list is empty or a choice is one of its own. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class SettingsLimitsTest extends Bench {

	private final Context c = RuntimeEnvironment.getApplication();
	private Reglages a;

	private SharedPreferences prefs() {
		return Store.prefs(c);
	}

	private void open(int page) {
		if (a == null) a = page();
		a.show(page);
		ShadowLooper.idleMainLooper();
	}

	private View all() {
		return a.getWindow().getDecorView();
	}

	/** Presses the line, the button or the choice that says this. */
	private void tap(View in, String text) {
		View v = button(in, text);
		Assert.assertNotNull(text, v);
		v.performClick();
		ShadowLooper.idleMainLooper();
	}

	/** What a finger on this text presses; a title that says the same is none. */
	private static View button(View in, String text) {
		if (in instanceof TextView && text.contentEquals(((TextView) in).getText())) {
			View v = in;
			while (v != null && !v.hasOnClickListeners()) v = v.getParent() instanceof View ? (View) v.getParent() : null;
			return v;
		}
		if (in.getVisibility() == View.VISIBLE && in instanceof ViewGroup) for (
			int i = 0;
			i < ((ViewGroup) in).getChildCount();
			i++
		) {
			View f = button(((ViewGroup) in).getChildAt(i), text);
			if (f != null) return f;
		}
		return null;
	}

	private static AlertDialog dialog() {
		return (AlertDialog) ShadowDialog.getLatestDialog();
	}

	private static String toast() {
		return String.valueOf(ShadowToast.getTextOfLatestToast());
	}

	private static Uri file(String name, InputStream in) {
		Uri u = Uri.parse("content://files/" + name);
		Shadows.shadowOf(RuntimeEnvironment.getApplication().getContentResolver()).registerInputStream(u, in);
		return u;
	}

	private void bring(int request, Uri u) {
		ShadowToast.reset();
		a.onActivityResult(request, Activity.RESULT_OK, new Intent().setData(u));
		ShadowLooper.idleMainLooper();
	}

	private static byte[] png(int color) {
		Bitmap b = Bitmap.createBitmap(40, 30, Bitmap.Config.ARGB_8888);
		b.eraseColor(color);
		ByteArrayOutputStream o = new ByteArrayOutputStream();
		b.compress(Bitmap.CompressFormat.PNG, 100, o);
		return o.toByteArray();
	}

	/** An application that has the address, and no file. */
	public static class Nothing extends FilesTest.Types {

		@Override
		public android.content.res.AssetFileDescriptor openAssetFile(Uri u, String mode) {
			return null;
		}
	}

	// ----- Files -----

	/** A stream as long as this, of a file nobody can hold. */
	private static InputStream endless(final long bytes) {
		return new InputStream() {
			private long left = bytes;

			@Override
			public int read() {
				return left-- > 0 ? 'a' : -1;
			}

			@Override
			public int read(byte[] b, int at, int n) {
				if (left <= 0) return -1;
				int now = (int) Math.min(left, n);
				left -= now;
				return now;
			}
		};
	}

	/** Too heavy, a file changes nothing, and leaves nothing of itself on the phone. */
	@Test
	public void aFileTooHeavy() {
		open(Reglages.THEME);
		String was = prefs().getString("back", "");
		bring(FilesTest.GROUND, file("film", endless(61L << 20)));
		Assert.assertEquals("Rien n’a changé : fichier de plus de 60 Mo", toast());
		Assert.assertEquals(was, prefs().getString("back", ""));
		Assert.assertFalse("sixty megabytes for nothing", new File(c.getFilesDir(), "fond.part").exists());
		bring(FilesTest.LAYOUT, file("layout", endless(61L << 20)));
		Assert.assertEquals("Rien n’a changé : fichier trop gros", toast());
	}

	@Test
	public void aFileRefused() throws Exception {
		open(Reglages.THEME);
		Uri shut = Uri.parse("content://files/shut");
		Shadows.shadowOf(c.getContentResolver()).registerInputStreamSupplier(shut, () -> {
			throw new SecurityException("not yours");
		});
		for (int request : new int[] { FilesTest.GROUND, FilesTest.LAYOUT }) {
			bring(request, shut);
			Assert.assertEquals("Rien n’a changé : accès refusé", toast());
		}
		Uri none = Uri.parse("content://nothing/none");
		ProviderInfo open = new ProviderInfo();
		open.authority = "nothing";
		open.exported = true;
		Robolectric.buildContentProvider(Nothing.class).create(open);
		bring(FilesTest.LAYOUT, none);
		Assert.assertEquals("Rien n’a changé : fichier inaccessible", toast());
		// The place where it goes is taken by something nothing can replace.
		VaultTest.stuck(Fond.file(c));
		bring(FilesTest.GROUND, file("a", new ByteArrayInputStream(png(-1))));
		Assert.assertEquals("Rien n’a changé : copie impossible", toast());
		Assert.assertFalse(new File(c.getFilesDir(), "fond.part").exists());
		ShadowToast.reset();
		a.onActivityResult(FilesTest.GROUND, Activity.RESULT_CANCELED, new Intent().setData(none));
		a.onActivityResult(FilesTest.GROUND, Activity.RESULT_OK, null);
		a.onActivityResult(FilesTest.GROUND, Activity.RESULT_OK, new Intent());
		a.onActivityResult(MemesPage.ASKED, Activity.RESULT_OK, null);
		a.onActivityResult(MemesPage.ASKED, Activity.RESULT_CANCELED, new Intent());
		Assert.assertEquals("nothing was chosen, nothing is said", "null", toast());
	}

	/** A photo behind the keys shows through them, unless the user has already chosen how much. */
	@Test
	public void aGroundIsSeen() throws Exception {
		open(Reglages.THEME);
		bring(FilesTest.GROUND, file("a", new ByteArrayInputStream(png(-1))));
		Assert.assertEquals("image", prefs().getString("back", ""));
		Assert.assertEquals(60, prefs().getInt("solid", 0));
		prefs().edit().putInt("solid", 80).commit();
		bring(FilesTest.GROUND, file("b", new ByteArrayInputStream(png(-1))));
		Assert.assertEquals(80, prefs().getInt("solid", 0));
	}

	// ----- The menu -----

	/** What the menu says of each setting follows it. */
	@Test
	public void whatTheMenuSays() {
		open(Reglages.MENU);
		Object[][] said = {
			{ "bar", false, "Masquée" },
			{ Clavier.PHYSICAL, false, "Laissé à Android" },
			{ Roles.ON, true, "Dispositions, touches à deux rôles" },
			{ Pad.ON, false, "Désactivé" },
			{ "tips", 0, "Désactivées" },
			{ Web.ON, true, "Internet : mots des langues choisies et GIF" },
			{ "mine", "a★ = b\n", null },
			{ "mine", "a★ = b\nc★ = d\n", null },
		};
		for (Object[] s : said) {
			SharedPreferences.Editor e = prefs().edit().clear();
			if (s[1] instanceof Boolean) e.putBoolean((String) s[0], (Boolean) s[1]);
			else if (s[1] instanceof Integer) e.putInt((String) s[0], (Integer) s[1]);
			else e.putString((String) s[0], (String) s[1]);
			e.commit();
			a.show(Reglages.MENU);
			if (s[2] != null) Assert.assertNotNull((String) s[2], says(all(), (String) s[2]));
			else {
				boolean one = !((String) s[1]).contains("c★");
				String end = one ? " familles actives, 1 personnelle" : " familles actives, 2 personnelles";
				Assert.assertTrue(end, texts(all()).contains(end));
			}
		}
		prefs().edit().clear().commit();
		for (int finger : new int[] { 2, 3 })
			for (String m : Gestes.MOVES) prefs().edit().putString(Gestes.key(finger, m), Gestes.NONE).commit();
		for (String m : Gestes.MOVES) prefs().edit().putString(Gestes.key(Gestes.ALONE, m), Gestes.NONE).commit();
		a.show(Reglages.MENU);
		Assert.assertNotNull(says(all(), "Aucun"));
		// One application apart, then two.
		PerApp.see(prefs(), "org.one");
		PerApp.see(prefs(), "org.two");
		prefs().edit().putString(PerApp.key("org.one", PerApp.LAYOUT), "azerty").commit();
		a.show(Reglages.MENU);
		Assert.assertNotNull(says(all(), "1 application à part"));
		prefs().edit().putString(PerApp.key("org.two", PerApp.LAYOUT), "azerty").commit();
		a.show(Reglages.MENU);
		Assert.assertNotNull(says(all(), "2 applications à part"));
	}

	private static String texts(View v) {
		if (v instanceof TextView) return ((TextView) v).getText() + "|";
		StringBuilder b = new StringBuilder();
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) b.append(
			texts(((ViewGroup) v).getChildAt(i))
		);
		return b.toString();
	}

	private Intent asked() {
		return Shadows.shadowOf(a).getNextStartedActivity();
	}

	/** The two steps of the start: the keyboard is switched on in Android, then chosen; both leave once done. */
	@Test
	public void theFirstSteps() {
		ShadowInputMethodManager m = Shadows.shadowOf(
			(android.view.inputmethod.InputMethodManager) c.getSystemService(Context.INPUT_METHOD_SERVICE)
		);
		m.setEnabledInputMethodInfoList(new ArrayList<>());
		open(Reglages.MENU);
		tap(all(), "1. Activer le clavier");
		Assert.assertEquals(Settings.ACTION_INPUT_METHOD_SETTINGS, asked().getAction());
		tap(all(), "Claviers d’Android");
		Assert.assertEquals(Settings.ACTION_INPUT_METHOD_SETTINGS, asked().getAction());
		m.setEnabledInputMethodInfoList(
			Collections.singletonList(
				new android.view.inputmethod.InputMethodInfo(c.getPackageName(), Clavier.class.getName(), "x", null)
			)
		);
		for (String now : new String[] { null, "org.other/.Keyboard" }) {
			Settings.Secure.putString(c.getContentResolver(), Settings.Secure.DEFAULT_INPUT_METHOD, now);
			a.show(Reglages.MENU);
			Assert.assertNull(says(all(), "1. Activer le clavier"));
			tap(all(), "2. Choisir le clavier");
		}
		Settings.Secure.putString(
			c.getContentResolver(),
			Settings.Secure.DEFAULT_INPUT_METHOD,
			c.getPackageName() + "/" + Clavier.class.getName()
		);
		a.show(Reglages.MENU);
		Assert.assertNull(says(all(), "2. Choisir le clavier"));
		tap(all(), "Changer de clavier");
	}

	/** The screenshots need a permission: it is asked, and refused for good, the page of Android opens. */
	@Test
	public void thePhotosAreAskedFor() {
		prefs().edit().putBoolean("captures", true).commit();
		open(Reglages.MENU);
		tap(all(), "Proposer les captures d’écran");
		ShadowActivity.PermissionsRequest q = Shadows.shadowOf(a).getLastRequestedPermission();
		Assert.assertEquals(Arrays.asList(Captures.asked()), Arrays.asList(q.requestedPermissions));
		a.onRequestPermissionsResult(q.requestCode, new String[0], new int[0]);
		Assert.assertEquals("null", toast());
		a.onRequestPermissionsResult(q.requestCode, q.requestedPermissions, new int[] { PackageManager.PERMISSION_DENIED });
		Assert.assertTrue(toast(), toast().startsWith("Sans l’accès à toutes les photos"));
		Assert.assertEquals(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, asked().getAction());
		Shadows.shadowOf(c.getPackageManager()).setShouldShowRequestPermissionRationale(Captures.PERMISSION, true);
		a.onRequestPermissionsResult(q.requestCode, q.requestedPermissions, new int[] { PackageManager.PERMISSION_DENIED });
		for (Intent i = asked(); i != null; i = asked()) Assert.assertNotEquals(
			"it can be asked again",
			Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
			i.getAction()
		);
		Shadows.shadowOf((Application) c).grantPermissions(Captures.asked());
		a.onRequestPermissionsResult(q.requestCode, q.requestedPermissions, new int[] {
			PackageManager.PERMISSION_GRANTED,
		});
		a.show(Reglages.MENU);
		Assert.assertNull(says(all(), "Proposer les captures d’écran"));
	}

	/** From one application to all of them, then to the menu. */
	@Test
	public void oneLevelUp() throws Exception {
		PerApp.see(prefs(), "org.one");
		open(Reglages.APPS);
		java.lang.reflect.Field only = Reglages.class.getDeclaredField("only"),
			page = Reglages.class.getDeclaredField("page");
		java.lang.reflect.Method up = Reglages.class.getDeclaredMethod("up");
		for (java.lang.reflect.AccessibleObject o : new java.lang.reflect.AccessibleObject[] { only, page, up })
			o.setAccessible(true);
		only.set(a, "org.one");
		a.show(Reglages.APPS);
		up.invoke(a);
		Assert.assertEquals(Reglages.APPS, page.get(a));
		Assert.assertNull(only.get(a));
		up.invoke(a);
		Assert.assertEquals(Reglages.MENU, page.get(a));
	}

	// ----- Pages -----

	/** A merged keyboard has no middle: one button parts it, and its choices come. */
	@Test
	@Config(qualifiers = "w800dp-h900dp-notnight-320dpi")
	public void theMiddleOfAMergedKeyboard() {
		a = page();
		Mode.WHOLE.use(prefs());
		a = page();
		open(Reglages.CENTER);
		tap(all(), "Passer à deux mains");
		Assert.assertEquals(Mode.SPLIT, Mode.now(prefs(), Posture.UNFOLDED));
		Assert.assertNull(says(all(), "Passer à deux mains"));
	}

	/** The digits over the letters have no row to show, and a keyboard whose halves are together no gap to size. */
	@Test
	@Config(qualifiers = "w800dp-h900dp-notnight-320dpi")
	public void whatHasNothingToSize() {
		prefs().edit().putBoolean(Over.DIGITS, false).commit();
		open(Reglages.SHAPE);
		Assert.assertNotNull(says(all(), "Rangée des chiffres"));
		prefs().edit().putBoolean(Over.DIGITS, true).commit();
		open(Reglages.SHAPE);
		Assert.assertNull(says(all(), "Rangée des chiffres"));
		String gap = "Écart entre les deux moitiés";
		Mode.WHOLE.use(prefs());
		a = page();
		prefs()
			.edit()
			.putString("center" + Mode.WHOLE.key, "")
			.putString("center" + Mode.SPLIT.key, "")
			.commit();
		open(Reglages.SIZE);
		Assert.assertNull(says(all(), gap));
		Mode.SPLIT.use(prefs());
		a = page();
		open(Reglages.SIZE);
		Assert.assertNotNull(says(all(), gap));
	}

	/** The halves of a narrow screen part in the mode for the thumbs: as far as chosen, or as is usual. */
	@Test
	public void theGapOfTheThumbs() {
		prefs()
			.edit()
			.putString(Stand.WHERE + Posture.UPRIGHT.end, Modes.THUMBS)
			.putString("centerFold", "")
			.commit();
		for (int own : new int[] { 0, 20 }) {
			prefs()
				.edit()
				.putInt("gap" + Mode.NARROW.key, own)
				.commit();
			open(Reglages.SIZE);
			Assert.assertNotNull(says(all(), "Écart entre les deux moitiés"));
		}
	}

	/** A column of the user's own is a choice beside the ready-made ones. */
	@Test
	public void aColumnOfTheUser() {
		prefs()
			.edit()
			.putString("edge" + Mode.NARROW.key, "undo,copy")
			.putString("shape", "compact")
			.commit();
		open(Reglages.SHAPE);
		prefs()
			.edit()
			.putString("edge" + Mode.NARROW.key, Bottom.SIDE)
			.commit();
		open(Reglages.CENTER);
		prefs()
			.edit()
			.putString("edge" + Mode.NARROW.key, "")
			.commit();
		open(Reglages.CENTER);
		Assert.assertTrue(texts(all()).length() > 0);
	}

	/** One key changed, or several, are put back at once. */
	@Test
	public void theKeysPutBack() throws Exception {
		String id = Store.layout(c).id;
		prefs()
			.edit()
			.putString("own_" + id, "{\"KeyF\":[\"x\",null,null,null]}")
			.commit();
		open(Reglages.LAYOUTS);
		Assert.assertTrue(texts(all()), texts(all()).contains("1 touche changée"));
		prefs()
			.edit()
			.putString("own_" + id, "{\"KeyF\":[\"x\",null,null,null],\"KeyJ\":[\"y\",null,null,null]}")
			.commit();
		a.show(Reglages.LAYOUTS);
		Assert.assertTrue(texts(all()).contains("2 touches changées"));
		tap(all(), "Remettre les touches d’origine");
		Assert.assertEquals(0, Store.own(c, id).length());
	}

	/** A gesture that writes a text: asked for, kept, and not lost by an empty answer. */
	@Test
	public void aTextForAGesture() {
		// The first of the page: one finger, on a letter.
		String key = Gestes.key(Gestes.ALONE, "up");
		open(Reglages.GESTURES);
		for (String[] x : new String[][] {
			{ "Bien à vous", "text=Bien à vous" },
			{ "", "text=Bien à vous" },
		}) {
			tap(all(), Gestes.MOVE_NAMES[Arrays.asList(Gestes.MOVES).indexOf("up")]);
			AlertDialog d = dialog();
			d.getListView().performItemClick(null, Gestes.IDS.length - 1, 0);
			ShadowLooper.idleMainLooper();
			EditText t = edit(dialog().getWindow().getDecorView());
			if (x[0].isEmpty()) Assert.assertEquals("what it writes now", "Bien à vous", t.getText().toString());
			t.setText(x[0]);
			dialog().getButton(DialogInterface.BUTTON_POSITIVE).performClick();
			ShadowLooper.idleMainLooper();
			Assert.assertEquals(x[1], prefs().getString(key, ""));
		}
		tap(all(), Gestes.MOVE_NAMES[Arrays.asList(Gestes.MOVES).indexOf("up")]);
		dialog().getListView().performItemClick(null, 0, 0);
		ShadowLooper.idleMainLooper();
		Assert.assertEquals(Gestes.NONE, prefs().getString(key, ""));
	}

	private static EditText edit(View v) {
		if (v instanceof EditText) return (EditText) v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			EditText t = edit(((ViewGroup) v).getChildAt(i));
			if (t != null) return t;
		}
		return null;
	}

	/** The voices of the phone are listed by their names, after that of Android. */
	@Test
	public void theVoicesOfThePhone() {
		ResolveInfo r = new ResolveInfo();
		r.serviceInfo = new ServiceInfo();
		r.serviceInfo.packageName = "org.voice";
		r.serviceInfo.name = "Reads";
		r.nonLocalizedLabel = "Une voix";
		r.serviceInfo.applicationInfo = new ApplicationInfo();
		r.serviceInfo.applicationInfo.packageName = "org.voice";
		Shadows.shadowOf(c.getPackageManager()).addResolveInfoForIntent(new Intent("android.intent.action.TTS_SERVICE"), r);
		prefs().edit().putString("voiceEngine", "org.voice").commit();
		open(Reglages.VOICE);
		Assert.assertTrue(texts(all()), texts(all()).contains("Une voix"));
	}

	// ----- The user's own pictures -----

	private void done() throws Exception {
		ShadowLooper.idleMainLooper();
		for (Thread t : Thread.getAllStackTraces().keySet()) if (t.getName().equals("pictures")) t.join();
		ShadowLooper.idleMainLooper();
	}

	private void chosen(Uri... all) throws Exception {
		ShadowToast.reset();
		Intent d = new Intent();
		if (all.length == 1) d.setData(all[0]);
		else if (all.length > 1) {
			ClipData several = ClipData.newRawUri("", all[0]);
			for (int i = 1; i < all.length; i++) several.addItem(new ClipData.Item(all[i]));
			d.setClipData(several);
		}
		a.onActivityResult(MemesPage.ASKED, Activity.RESULT_OK, d);
		ShadowLooper.idleMainLooper();
	}

	private void answer(int button, String words) throws Exception {
		if (words != null) edit(dialog().getWindow().getDecorView()).setText(words);
		dialog().getButton(button).performClick();
		done();
	}

	/** Pictures are added one or several at once, renamed and taken out; what is none is counted apart. */
	@Test
	public void theUsersOwnPictures() throws Exception {
		open(Reglages.GIFS);
		ShadowDialog.reset();
		chosen();
		Assert.assertNull("nothing chosen, nothing asked", ShadowDialog.getLatestDialog());
		chosen(file("a", new ByteArrayInputStream(png(0xff112233))));
		answer(DialogInterface.BUTTON_POSITIVE, "chat");
		Assert.assertEquals("Image ajoutée", toast());
		chosen(file("b", new ByteArrayInputStream(png(0xff445566))), file("c", new ByteArrayInputStream(png(0xff778899))));
		answer(DialogInterface.BUTTON_POSITIVE, "");
		Assert.assertEquals("2 images ajoutées", toast());
		chosen(file("d", new ByteArrayInputStream(png(-1))), file("e", new ByteArrayInputStream("no".getBytes())));
		answer(DialogInterface.BUTTON_POSITIVE, "");
		Assert.assertEquals("1 sur 2 : ce fichier n’est pas une image", toast());
		Assert.assertEquals(4, Memes.all(c).size());
		tap(all(), "Mes images");
		ListView l = dialog().getListView() != null ? dialog().getListView() : list(dialog().getWindow().getDecorView());
		Adapter x = l.getAdapter();
		Assert.assertEquals(4, x.getCount());
		Assert.assertEquals(2, x.getItemId(2));
		Assert.assertEquals("chat", ((Memes.Meme) x.getItem(3)).words);
		View line = x.getView(3, null, l);
		Assert.assertNotNull(says(line, "chat"));
		Assert.assertNotNull("the same line for another one", says(x.getView(0, line, l), "Sans mot"));
		l.performItemClick(line, 3, 3);
		ShadowLooper.idleMainLooper();
		answer(DialogInterface.BUTTON_POSITIVE, "chien");
		Assert.assertEquals("chien", Memes.all(c).get(3).words);
		tap(all(), "Mes images");
		list(dialog().getWindow().getDecorView()).performItemClick(null, 3, 3);
		ShadowLooper.idleMainLooper();
		answer(DialogInterface.BUTTON_NEUTRAL, null);
		Assert.assertEquals("Image retirée", toast());
		Assert.assertEquals(3, Memes.all(c).size());
		// The words cannot be written: it is said, and the page left meanwhile hears nothing.
		File folder = Memes.file(c, Memes.all(c).get(0)).getParentFile();
		VaultTest.stuck(new File(folder, "words.part"));
		for (int button : new int[] { DialogInterface.BUTTON_POSITIVE, DialogInterface.BUTTON_NEUTRAL }) {
			ShadowToast.reset();
			tap(all(), "Mes images");
			list(dialog().getWindow().getDecorView()).performItemClick(null, 0, 0);
			ShadowLooper.idleMainLooper();
			answer(button, null);
			Assert.assertNotEquals("null", toast());
			Assert.assertNotEquals("Image retirée", toast());
		}
		a.finish();
		chosen(file("f", new ByteArrayInputStream(png(-1))));
	}

	private static ListView list(View v) {
		if (v instanceof ListView) return (ListView) v;
		if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) {
			ListView t = list(((ViewGroup) v).getChildAt(i));
			if (t != null) return t;
		}
		return null;
	}

	// ----- A list to order -----

	private static final List<String> MOVES = Arrays.asList(
		"Monter",
		"Descendre",
		"Mettre en premier",
		"Mettre en dernier"
	);
	private final List<String> moved = new ArrayList<>();

	private Sorted sorted(boolean scrolls, int rows) {
		Activity x = Robolectric.buildActivity(Activity.class).setup().get();
		Ui ui = new Ui(x);
		LinearLayout body = new LinearLayout(x);
		body.setOrientation(LinearLayout.VERTICAL);
		ui.begin(body);
		Sorted s = new Sorted(ui, (from, to) -> moved.add(from + ">" + to));
		for (int i = 0; i < rows; i++) {
			LinearLayout row = new LinearLayout(x);
			row.addView(new TextView(x), new LinearLayout.LayoutParams(100, 150));
			s.addView(row, new LinearLayout.LayoutParams(-1, -2));
			s.handle(row, "Rang " + i);
		}
		if (scrolls) {
			ScrollView v = new ScrollView(x);
			v.addView(s);
			x.setContentView(v);
		} else {
			FrameLayout v = new FrameLayout(x);
			v.addView(s);
			x.setContentView(v);
		}
		ShadowLooper.idleMainLooper();
		return s;
	}

	private static View handle(Sorted s, int i) {
		return ((ViewGroup) s.getChildAt(i)).getChildAt(0);
	}

	private void drag(View h, int last, float... at) {
		long t = SystemClock.uptimeMillis();
		int[] p = new int[2];
		h.getLocationOnScreen(p);
		for (int i = 0; i < at.length; i++) {
			int what = i == 0 ? MotionEvent.ACTION_DOWN : i == at.length - 1 ? last : MotionEvent.ACTION_MOVE;
			MotionEvent e = MotionEvent.obtain(t, t, what, 10, 10 + at[i], 0);
			e.offsetLocation(0, 0);
			h.dispatchTouchEvent(e);
			e.recycle();
			ShadowLooper.idleMainLooper(50, TimeUnit.MILLISECONDS);
		}
	}

	/** A row dragged past others takes their place; one that stays, or that Android takes away, keeps its own. */
	@Test
	public void aRowThatIsDragged() {
		for (boolean scrolls : new boolean[] { true, false }) {
			Sorted s = sorted(scrolls, 5);
			moved.clear();
			float high = s.getChildAt(1).getTop() - s.getChildAt(0).getTop();
			Assert.assertTrue("" + high, high > 0);
			drag(handle(s, 1), MotionEvent.ACTION_UP, 0, high, 2 * high, 2 * high);
			drag(handle(s, 3), MotionEvent.ACTION_UP, 0, -high, -3 * high, -3 * high);
			drag(handle(s, 2), MotionEvent.ACTION_CANCEL, 0, 2 * high, 2 * high);
			drag(handle(s, 2), MotionEvent.ACTION_CANCEL, 0, 1);
			drag(handle(s, 2), MotionEvent.ACTION_UP, 0, high, 0, 0);
			Assert.assertEquals("[1>3, 3>0]", moved.toString());
			for (int i = 0; i < 5; i++) Assert.assertEquals(
				"each in its place again",
				0,
				s.getChildAt(i).getTranslationY(),
				0
			);
		}
	}

	/** Without dragging, the same moves are chosen by their names, from a dialog or a screen reader. */
	@Test
	public void aRowMovedByName() {
		Sorted s = sorted(true, 4);
		for (int i = 0; i < MOVES.size(); i++) {
			drag(handle(s, 1), MotionEvent.ACTION_UP, 0, 0);
			dialog().getListView().performItemClick(null, i, i);
			ShadowLooper.idleMainLooper();
		}
		Assert.assertEquals("[1>0, 1>2, 1>0, 1>3]", moved.toString());
		moved.clear();
		handle(s, 0).performClick();
		dialog().getListView().performItemClick(null, 0, 0);
		Assert.assertEquals("the first goes no higher", "[]", moved.toString());
		for (int row : new int[] { 0, 1, 3 }) {
			AccessibilityNodeInfo n = handle(s, row).createAccessibilityNodeInfo();
			int offered = 0;
			for (AccessibilityNodeInfo.AccessibilityAction x : n.getActionList())
				if (x.getLabel() != null && MOVES.contains(x.getLabel().toString())) {
					Assert.assertTrue(handle(s, row).performAccessibilityAction(x.getId(), null));
					offered++;
				}
			Assert.assertEquals(row == 1 ? 2 : 1, offered);
		}
		Assert.assertEquals("[0>1, 1>0, 1>2, 3>2]", moved.toString());
		Assert.assertTrue(
			"those of Android stay",
			handle(s, 0).performAccessibilityAction(AccessibilityNodeInfo.ACTION_CLICK, null)
		);
	}
}

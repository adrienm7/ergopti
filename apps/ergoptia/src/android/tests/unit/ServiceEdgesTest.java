package keyboard;

import static org.junit.Assert.*;

import android.content.*;
import android.net.Uri;
import android.view.*;
import android.view.inputmethod.InputConnection;
import java.io.*;
import java.util.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;
import org.robolectric.util.ReflectionHelpers;
import org.robolectric.util.ReflectionHelpers.ClassParameter;

/** What slides, shows and keeps things for the keyboard, once the field closed, the right was refused or the place changed. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class ServiceEdgesTest extends Bench {

	/** A slide over Backspace in a field that closed, in a password, or in one that does not tell its text. */
	@Test
	public void whatASlideMayRemove() throws Exception {
		start(1080);
		final boolean[] silent = new boolean[1];
		k.f = new Fake(v) {
			@Override
			public CharSequence getTextBeforeCursor(int n, int flags) {
				return silent[0] ? null : super.getTextBeforeCursor(n, flags);
			}
		};
		ready();
		Eraser e = new Eraser(k);
		write("un deux trois");
		InputConnection was = k.f;
		k.f = null;
		e.lands("un deux trois");
		e.slides(1);
		k.f = (Fake) was;
		eq("un deux trois");
		silent[0] = true;
		e.slides(1);
		silent[0] = false;
		eq("un deux trois");
		e.slides(1);
		eq("un deux ");
		e.slides(3);
		eq("");
		e.slides(0);
		eq("un deux trois");
		// The first letter was removed before the slide; and a line of which nothing remains.
		for (String[] x : new String[][] {
			{ "un deu", "un deux" },
			{ "", "x" },
			{ "autre", "un deux" },
			{ "", "un deux" },
		}) {
			k.f.e.clear();
			write(x[0]);
			e.lands(x[1]);
			e.slides(0);
			eq(x[1].startsWith(x[0]) ? x[1] : x[0]);
		}
		field(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD);
		k.f.e.clear();
		write("secret");
		e.lands("secret");
		e.slides(1);
		eq("secret");
	}

	/** The keyboard shown out of its service, in a window that is not there, or that floats. */
	@Test
	public void theWindowAroundTheKeyboard() throws Exception {
		start(1080);
		for (String where : new String[] { Stand.FULL, Stand.FLOAT, Stand.LEFT }) {
			Store.prefs(k).edit().putString("stand", where).commit();
			for (Context x : new Context[] { k, RuntimeEnvironment.getApplication() }) {
				for (View w : new View[] { fr, v }) if (w.getParent() != null) ((ViewGroup) w.getParent()).removeView(w);
				Stage s = new Stage(k, fr, v, k);
				ReflectionHelpers.setField(View.class, s, "mContext", x);
				ReflectionHelpers.callInstanceMethod(s, "read", ClassParameter.from(Posture.class, Posture.UPRIGHT));
				ReflectionHelpers.callInstanceMethod(s, "dress");
				Stand now = s.stand();
				assertSame(now, s.stand());
			}
		}
	}

	/** An address that leads to no picture, or that the application no longer lets read, keeps nothing. */
	@Test
	public void aPictureOutOfReach() throws Exception {
		start(1080);
		Clips clips = (Clips) f(k, "clips");
		ClipPictures p = null;
		for (java.lang.reflect.Field x : Clips.class.getDeclaredFields())
			if (x.getType() == ClipPictures.class) {
				x.setAccessible(true);
				p = (ClipPictures) x.get(clips);
			}
		if (p == null) for (java.lang.reflect.Field x : Clavier.class.getDeclaredFields())
			if (x.getType() == ClipPictures.class) {
				x.setAccessible(true);
				p = (ClipPictures) x.get(k);
			}
		assertNotNull(p);
		Uri none = Uri.parse("content://nobody/1"),
			closed = Uri.parse("content://closed/1");
		org.robolectric.shadows.ShadowContentResolver.registerProviderInternal(
			"closed",
			new android.content.ContentProvider() {
				public boolean onCreate() {
					return true;
				}

				public android.database.Cursor query(Uri u, String[] a, String b, String[] c, String d) {
					return null;
				}

				public String getType(Uri u) {
					return "image/png";
				}

				public Uri insert(Uri u, ContentValues v) {
					return null;
				}

				public int delete(Uri u, String a, String[] b) {
					return 0;
				}

				public int update(Uri u, ContentValues v, String a, String[] b) {
					return 0;
				}

				@Override
				public android.os.ParcelFileDescriptor openFile(Uri u, String m) {
					throw new SecurityException("closed");
				}
			}
		);
		assertEquals(false, ReflectionHelpers.callInstanceMethod(p, "picture", ClassParameter.from(Uri.class, none)));
		assertEquals(true, ReflectionHelpers.callInstanceMethod(p, "picture", ClassParameter.from(Uri.class, closed)));
		final int[] kept = new int[1];
		for (String how : new String[] { "keep", "seal" }) {
			Clips.Clip one = new Clips.Clip();
			java.lang.reflect.Method m = null;
			for (java.lang.reflect.Method x : ClipPictures.class.getDeclaredMethods()) if (x.getName().equals(how)) m = x;
			m.setAccessible(true);
			m.invoke(
				p,
				closed,
				true,
				one,
				1L,
				new ArrayList<Clips.Clip>(),
				new ClipPictures.Done() {
					public void kept(Clips.Clip k, Clips.Clip same, android.graphics.Bitmap small) {
						kept[0]++;
					}
				}
			);
			ShadowLooper.idleMainLooper();
			assertEquals(0, kept[0]);
			assertEquals(how, 0, Clips.pictures(k).listFiles() == null ? 0 : Clips.pictures(k).listFiles().length);
		}
	}

	/** Whether an address, a path or a file name is a mistake: a dot counts between two letters only. */
	@Test
	public void aDotInAWord() {
		String[][] all = {
			{ "a.b", "true" },
			{ ".b", "false" },
			{ "a.", "false" },
			{ "a..", "false" },
			{ "a.)", "false" },
			{ "a", "false" },
			{ "a@b", "true" },
		};
		for (String[] x : all)
			assertEquals(
				x[0],
				x[1],
				"" +
					ReflectionHelpers.callStaticMethod(
						Speller.class,
						"address",
						ClassParameter.from(String.class, x[0]),
						ClassParameter.from(int.class, 0),
						ClassParameter.from(int.class, x[0].length())
					)
			);
	}
}

package keyboard;

import android.view.*;
import android.widget.*;
import java.io.*;
import java.util.*;
import java.util.concurrent.*;
import org.junit.*;
import org.robolectric.annotation.*;

/** A history of thousands of copies: read, written and searched without holding the keys. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class HistoryTest extends Bench {

	private static final int MANY = 5000;

	/** Some hours apart, the last one first; one of them says something no other says. */
	private static List<Clips.Clip> thousands() {
		List<Clips.Clip> l = new ArrayList<>();
		long noon = ClipFilter.midnight(System.currentTimeMillis(), 0) - 1;
		for (int i = 0; i < MANY; i++) {
			Clips.Clip c = new Clips.Clip();
			c.text = "copie numéro " + i + (i == MANY - 1 ? " introuvable" : "");
			c.at = noon - i * 500000L;
			l.add(c);
		}
		return l;
	}

	private static ExecutorService writer() throws Exception {
		java.lang.reflect.Field w = Clips.class.getDeclaredField("WRITER");
		w.setAccessible(true);
		return (ExecutorService) w.get(null);
	}

	/** Holds the thread that reads and writes, as a slow disk does. */
	private static CountDownLatch slow() throws Exception {
		CountDownLatch gate = new CountDownLatch(1);
		writer().submit(() -> gate.await(20, TimeUnit.SECONDS));
		return gate;
	}

	private static int cards(View w) {
		if (w instanceof ClipCell) return 1;
		int n = 0;
		if (w instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) w).getChildCount(); i++) n += cards(
			((ViewGroup) w).getChildAt(i)
		);
		return n;
	}

	@Test
	public void thousandsOfThem() throws Exception {
		start(1170);
		Store.prefs(k).edit().putInt(Clips.KEEP, 10000).putInt("clipDays", 0).putString(ClipPage.STYLE, "days").commit();
		// Those settings had the keyboard write its own list, which is empty.
		written();
		ClipFile.write(Clips.file(k), thousands());
		CountDownLatch gate = slow();
		Clips c = Clips.starting(k, k);
		// The disk has not answered yet: the keyboard is there, and says nothing of what it does not know.
		Assert.assertEquals(0, c.all.size());
		Assert.assertEquals(0, c.named().size());
		Assert.assertNull(c.fresh());
		gate.countDown();
		c.add("la dernière");
		Assert.assertEquals("a copy made meanwhile comes first, and loses none", MANY + 1, c.all.size());
		Assert.assertEquals("la dernière", c.fresh());
		c.stop();
		written();

		k.onDestroy();
		start(1170);
		k.clips();
		settle();
		ClipPage p = (ClipPage) fr.getChildAt(2);
		Assert.assertTrue("only what is seen is made: " + cards(p), cards(p) < 30);
		Assert.assertEquals(MANY + 1, kept(p));
		named(p, "Rechercher une copie").performClick();
		type("introuvable");
		settle();
		Assert.assertEquals(1, kept(p));
		k.enter();
		eq("copie numéro 4999 introuvable");
	}

	/** Ten changes behind a slow disk are one list to write, and it is the last one. */
	@Test
	public void writtenOnce() throws Exception {
		start(1170);
		Clips c = (Clips) f(k, "clips");
		c.add("avant");
		written();
		CountDownLatch gate = slow();
		for (int i = 0; i < 10; i++) c.add("copie " + i);
		c.all.get(0).pinned = true;
		c.save();
		// Changed after the last save: this one is not in the file.
		c.all.get(0).write("jamais");
		gate.countDown();
		written();
		List<Clips.Clip> l = ClipFile.read(Clips.file(k));
		Assert.assertEquals(11, l.size());
		Assert.assertEquals("copie 9", l.get(0).text);
		Assert.assertTrue(l.get(0).pinned);
	}

	/** Every line of the file comes back as it was, whatever the text holds. */
	@Test
	public void sameAfter() throws Exception {
		start(1170);
		Clips.Clip a = new Clips.Clip();
		a.text = "« \"é\\\n\t😀\u2028 »";
		a.at = 1234567890123L;
		a.pinned = true;
		a.app = "org.a";
		a.label = "A";
		a.picture = "image-1.png";
		a.mime = "image/png";
		a.name = "nom";
		a.group = "groupe";
		a.rank = 3;
		File f = new File(k.getCacheDir(), "x.json");
		ClipFile.write(f, Collections.singletonList(a));
		Clips.Clip b = ClipFile.read(f).get(0);
		for (java.lang.reflect.Field x : Clips.Clip.class.getDeclaredFields()) {
			if (x.isSynthetic() || java.lang.reflect.Modifier.isPrivate(x.getModifiers())) continue;
			x.setAccessible(true);
			Assert.assertEquals(x.getName(), x.get(a), x.get(b));
		}
	}

	/** The number the user chose holds from the next copy on, and a pinned one is not counted. */
	@Test
	public void most() throws Exception {
		start(1170);
		Store.prefs(k).edit().putInt(Clips.KEEP, 200).commit();
		Clips c = (Clips) f(k, "clips");
		c.add("épinglée");
		c.all.get(0).pinned = true;
		for (int i = 0; i < 230; i++) c.add("copie " + i);
		Assert.assertEquals(201, c.all.size());
		Assert.assertEquals("épinglée", c.all.get(200).text);
	}
}

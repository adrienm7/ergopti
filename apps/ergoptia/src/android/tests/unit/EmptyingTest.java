package keyboard;

import android.content.*;
import android.net.Uri;
import android.view.View;
import java.io.File;
import java.nio.file.Files;
import java.util.*;
import org.json.*;
import org.junit.*;
import org.robolectric.Robolectric;
import org.robolectric.annotation.Config;

/** The bin of the clipboard page: what it empties, here as on iOS (clip_emptying.cases.json), and what it gives back. */
@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
public class EmptyingTest extends Bench {

	private static final String BIN = "Vider le presse-papiers",
		ALL = "Tout effacer, épinglés compris",
		BACK = "Annuler";

	private Clips clips() throws Exception {
		return (Clips) f(k, "clips");
	}

	private ClipboardManager board() {
		return (ClipboardManager) k.getSystemService(Context.CLIPBOARD_SERVICE);
	}

	private void open() throws Exception {
		start(1170);
		ready();
		Robolectric.buildActivity(android.app.Activity.class).setup().get().setContentView(fr);
	}

	private ClipPage opened() throws Exception {
		k.clips();
		settle();
		return (ClipPage) fr.getChildAt(2);
	}

	private void touch(ClipPage p) throws Exception {
		named(p, BIN).performClick();
		settle();
	}

	/** What Android gives to paste; empty for nothing. */
	private String last() {
		ClipData d = board().getPrimaryClip();
		return d == null || d.getItemAt(0).getText() == null ? "" : d.getItemAt(0).getText().toString();
	}

	private List<String> left() throws Exception {
		List<String> l = new ArrayList<>();
		for (Clips.Clip one : clips().all) l.add((one.pinned ? "*" : "") + one.text);
		return l;
	}

	private static List<String> list(JSONArray a) throws Exception {
		List<String> l = new ArrayList<>();
		for (int i = 0; i < a.length(); i++) l.add(a.getString(i));
		return l;
	}

	@Test
	public void theSharedCases() throws Exception {
		open();
		File file = new File(System.getProperty("ergopti.touch"), "clip_emptying.cases.json");
		JSONArray cases = new JSONObject(new String(Files.readAllBytes(file.toPath()), "UTF-8")).getJSONArray("cases");
		Assert.assertTrue(cases.length() > 5);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject one = cases.getJSONObject(i);
			Clips c = clips();
			c.clear(true);
			List<String> copies = list(one.getJSONArray("copies"));
			Collections.reverse(copies);
			for (String s : copies) {
				c.add(s.replace("*", ""));
				c.all.get(0).pinned = s.startsWith("*");
				c.all.get(0).at = ClipTimes.now() - 1000L * (copies.size() - c.all.size() + 1);
			}
			List<Clips.Clip> gone = new ArrayList<>();
			JSONArray steps = one.getJSONArray("steps");
			for (int j = 0; j < steps.length(); j++) {
				String step = steps.getJSONArray(j).getString(0);
				if (step.equals("empty")) gone = c.clear(false);
				else if (step.equals("empty all")) gone = c.clear(true);
				else if (step.equals("undo")) c.restore(gone);
				else c.add(step.substring("copy ".length()));
				Assert.assertEquals(one.getString("name") + ", " + step, list(steps.getJSONArray(j).getJSONArray(1)), left());
			}
		}
	}

	/** One touch, no question: the history and the last copy of Android go, and come back together. */
	@Test
	public void oneTouch() throws Exception {
		open();
		for (String t : new String[] { "un", "deux", "trois" }) {
			board().setPrimaryClip(ClipData.newPlainText("", t));
			settle();
		}
		clips().all.get(1).pinned = true;
		// Copied by hand, no two are of the same instant.
		for (int i = 0; i < clips().all.size(); i++) clips().all.get(i).at -= 1000L * i;
		ClipPage p = opened();
		View bin = named(p, BIN);
		Assert.assertTrue(bin.isShown() && bin.getWidth() >= 48 * 3 && bin.getHeight() >= 48 * 3);
		touch(p);
		Assert.assertEquals(Arrays.asList("*deux"), left());
		Assert.assertEquals("nothing is left to paste", "", last());
		press(p, BACK);
		Assert.assertEquals(Arrays.asList("trois", "*deux", "un"), left());
		Assert.assertEquals("trois", last());
		// What Android tells of the copy put back changes nothing; the next copy counts again.
		clips().onPrimaryClipChanged();
		settle();
		board().setPrimaryClip(ClipData.newPlainText("", "un"));
		settle();
		Assert.assertEquals(Arrays.asList("un", "trois", "*deux"), left());
	}

	/** Held, the bin offers to empty the pinned ones too, and does it only then. */
	@Test
	public void held() throws Exception {
		open();
		clips().add("un");
		clips().all.get(0).pinned = true;
		ClipPage p = opened();
		named(p, BIN).performLongClick();
		settle();
		Assert.assertEquals(Arrays.asList("*un"), left());
		press(p, ALL);
		Assert.assertTrue(left().isEmpty());
		press(p, BACK);
		Assert.assertEquals(Arrays.asList("*un"), left());
	}

	/** Copies chosen together are chosen no more once they are gone. */
	@Test
	public void chosenOnes() throws Exception {
		open();
		clips().add("un");
		ClipPage p = opened();
		p.actions(clips().all.get(0), p);
		settle();
		press(p, "En choisir plusieurs");
		touch(p);
		Assert.assertNull(says(p, "Coller"));
		Assert.assertNotNull(says(p, "Presse-papiers vidé"));
	}

	/** Something copied since the bin was touched stays the last copy. */
	@Test
	public void copiedSince() throws Exception {
		open();
		Clips c = clips();
		board().setPrimaryClip(ClipData.newPlainText("", "avant"));
		settle();
		ClipData was = c.leave();
		board().setPrimaryClip(ClipData.newPlainText("", "depuis"));
		settle();
		c.back(was);
		Assert.assertEquals("depuis", last());
	}

	/** An address counts as a copy, and an empty clipboard has nothing to give back. */
	@Test
	public void anAddress() throws Exception {
		open();
		Clips c = clips();
		Assert.assertNull("nothing to empty", c.leave());
		Uri u = Uri.parse("content://un.autre/1");
		board().setPrimaryClip(ClipData.newRawUri("", u));
		ClipData was = c.leave();
		Assert.assertEquals("", last());
		Assert.assertNull("already empty", c.leave());
		c.back(was);
		Assert.assertEquals(u, board().getPrimaryClip().getItemAt(0).getUri());
	}

	/** Either one alone is worth taking back: a copy the history never had, or a history whose last copy is gone. */
	@Test
	public void oneWithoutTheOther() throws Exception {
		open();
		ClipPage p = opened();
		touch(p);
		Assert.assertNotNull(says(p, "Rien à effacer"));
		Assert.assertNull(says(p, BACK));
		board().setPrimaryClip(ClipData.newPlainText("", "seul"));
		settle();
		clips().all.clear();
		touch(p);
		Assert.assertEquals("", last());
		press(p, BACK);
		Assert.assertEquals("seul", last());
		clips().add("un");
		clips().leave();
		p.filtered();
		touch(p);
		Assert.assertTrue(left().isEmpty());
		press(p, BACK);
		Assert.assertEquals(Arrays.asList("un"), left());
		Assert.assertEquals("", last());
	}

	/** Refuses what one application lent another for a moment. */
	@org.robolectric.annotation.Implements(ClipboardManager.class)
	public static class Shut extends org.robolectric.shadows.ShadowClipboardManager {

		static boolean shut;

		@org.robolectric.annotation.Implementation
		protected void setPrimaryClip(ClipData d) {
			if (shut) throw new SecurityException("no longer lent");
			super.setPrimaryClip(d);
		}
	}

	@Test
	@Config(shadows = Shut.class)
	public void whatIsNoLongerLent() throws Exception {
		open();
		board().setPrimaryClip(ClipData.newRawUri("", Uri.parse("content://un.autre/1")));
		ClipData was = clips().leave();
		Shut.shut = true;
		try {
			clips().back(was);
		} finally {
			Shut.shut = false;
		}
		Assert.assertEquals("", last());
		board().setPrimaryClip(ClipData.newPlainText("", "ensuite"));
		settle();
		Assert.assertEquals("the next copy counts", Arrays.asList("ensuite"), left());
	}
}

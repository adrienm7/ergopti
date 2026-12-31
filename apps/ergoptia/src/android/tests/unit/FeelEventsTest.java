package keyboard;

import org.junit.Assert;
import org.junit.Test;
import org.robolectric.RuntimeEnvironment;

/** Each thing the keyboard does reaches the hand and the ear under its own name. */
public class FeelEventsTest extends Bench {

	/** Every group gives something, so that every event is told. */
	private void open() throws Exception {
		// The key of the signs is on a board without the row of digits.
		Store.prefs(RuntimeEnvironment.getApplication()).edit().putBoolean("digitsFold", false).commit();
		start(1170);
		ready();
		StringBuilder all = new StringBuilder("{");
		for (String g : Shared.Feedback.GROUPS_ID)
			all.append(all.length() > 1 ? "," : "").append("\"group_" + g + "\":\"tick\"");
		Store.prefs(k)
			.edit()
			.putString(Feel.FELT, all.append("}").toString())
			.putString("mine", "adr★ = 1 rue de la Paix\n")
			.commit();
		settle();
	}

	/** What was told last, forgotten so that the next one is told whatever it is. */
	private String told() throws Exception {
		java.lang.reflect.Field f = Feel.class.getDeclaredField("hand"),
			last = Choices.Meeting.class.getDeclaredField("last");
		f.setAccessible(true);
		last.setAccessible(true);
		Object hand = f.get(v.feel);
		int event = last.getInt(hand);
		last.setInt(hand, -1);
		return event < 0 ? "" : Shared.Feedback.EVENTS_ID[event];
	}

	private void tells(String event) throws Exception {
		Assert.assertEquals(event, told());
	}

	@Test
	public void keys() throws Exception {
		open();
		Store.prefs(k).edit().putString("correct", "off").putBoolean("caps", false).commit();
		settle();
		told();
		tap(Board.CHAR, "KeyF");
		tells("letter");
		tap(Board.SPACE, null);
		tells("space");
		tap(Board.BACK, null);
		tells("back");
		tap(Board.SHIFT, null);
		tells("shift");
		tap(Board.ENTER, null);
		tells("enter");
		tap(Board.PAGE, null);
		tells("layer_changed");
		tap(Board.TEXT, "7");
		tells("sign");
	}

	@Test
	public void hotstringsAndTheMagicKey() throws Exception {
		open();
		told();
		write("bjr");
		told();
		k.value("★");
		eq("bonjour ");
		tells("hotstring_builtin");
		write(" adr");
		told();
		k.value("★");
		Assert.assertTrue(k.f.e.toString(), k.f.e.toString().contains("1 rue de la Paix"));
		tells("hotstring_personal");
		// The space it added goes first.
		k.back();
		tells("");
		k.back();
		tells("correction_undone");
		// After a letter it writes it again; after a sign there is nothing it can do.
		write(" (");
		told();
		k.value("★");
		tells("magic_nothing");
	}

	@Test
	public void corrections() throws Exception {
		open();
		write("il faut fiare");
		told();
		k.value(" ");
		eq("il faut faire ");
		tells("correction_made");
		k.back();
		eq("il faut fiare ");
		tells("correction_undone");
	}

	@Test
	public void actions() throws Exception {
		open();
		write("un mot");
		told();
		k.act("cut");
		tells("copied");
		k.fix("Rien");
		tells("impossible");
		k.opens();
		tells("dictation_started");
		Store.prefs(k).edit().putString("layout", "azerty").commit();
		settle();
		tells("layout_changed");
	}

	/** A field that hides what is typed says nothing of what the keyboard did. */
	@Test
	public void nothingOfAPassword() throws Exception {
		open();
		field(android.text.InputType.TYPE_CLASS_TEXT | android.text.InputType.TYPE_TEXT_VARIATION_PASSWORD);
		told();
		tap(Board.SPACE, null);
		tells("letter");
		k.act("cut");
		tells("");
	}

	/** A line of the bar that only leads elsewhere is no event of the words. */
	@Test
	public void aTipThatOnlyLeads() throws Exception {
		open();
		told();
		final boolean[] led = new boolean[1];
		k.takes(
			new Tip("", "Ailleurs", null) {
				@Override
				public void run() {
					led[0] = true;
				}
			}
		);
		Assert.assertTrue(led[0]);
		tells("");
	}
}

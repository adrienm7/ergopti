package keyboard;

import static org.junit.Assert.*;

import android.text.InputType;
import android.view.View;
import android.view.inputmethod.*;
import java.util.*;
import org.junit.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Fields that answer one question and not the next, and a user who does two things at once: what is typed stays right. */
@Config(sdk = 34, qualifiers = "w390dp-h860dp-notnight-480dpi")
public class FieldEdgesTest extends Bench {

	private static final int PROSE =
			InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_AUTO_CORRECT | InputType.TYPE_TEXT_FLAG_MULTI_LINE,
		SITE = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI,
		PASSWORD = InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD;

	/** A field that leaves out some answers. */
	private static final class Partial extends Fake {

		/** The questions left without an answer: before, after, selected, all; long for those of more than a line. */
		final Set<String> off = new HashSet<>();
		/** Whether « nothing selected » is said by an empty text, as some applications do. */
		boolean empty;

		Partial(View v) {
			super(v);
		}

		@Override
		public SurroundingText getSurroundingText(int before, int after, int flags) {
			return off.contains("around") ? null : super.getSurroundingText(before, after, flags);
		}

		@Override
		public CharSequence getTextBeforeCursor(int n, int flags) {
			if (off.contains("before") || (n > 100 && off.contains("long"))) return null;
			return super.getTextBeforeCursor(n, flags);
		}

		@Override
		public CharSequence getTextAfterCursor(int n, int flags) {
			return off.contains("after") ? null : super.getTextAfterCursor(n, flags);
		}

		@Override
		public CharSequence getSelectedText(int flags) {
			if (off.contains("selected")) return null;
			CharSequence s = super.getSelectedText(flags);
			return s == null && empty ? "" : s;
		}
	}

	private Partial field;

	private void open(String... off) throws Exception {
		start(1170);
		Store.prefs(k).edit().putBoolean("caps", false).commit();
		ready();
		k.f = field = new Partial(new View(k));
		field.off.addAll(Arrays.asList(off));
		field(PROSE);
		v.shift = 0;
	}

	private void prefs(String key, boolean on) {
		Store.prefs(k).edit().putBoolean(key, on).commit();
		ShadowLooper.runUiThreadTasks();
	}

	/** « Nothing selected » may be an empty text: the word key takes the word, and reading aloud the text before. */
	@Test
	public void anEmptySelection() throws Exception {
		open("around");
		field.empty = true;
		write("un deux");
		k.word();
		eq("un ");
		k.speak();
		ShadowLooper.idleMainLooper();
		assertEquals("un ", Heard.of(k));
		field.off.add("before");
		field.off.add("long");
		k.speak();
		k.speak();
		eq("un ");
	}

	/** What a reading holds: the engine is asked later, the text at once. */
	private static final class Heard {

		static Object of(Clavier k) {
			Object l = org.robolectric.util.ReflectionHelpers.getField(k, "lecture");
			return org.robolectric.util.ReflectionHelpers.getField(l, "waiting");
		}
	}

	/** A password is kept only from a field that tells both sides of its cursor, and is still there. */
	@Test
	public void halfAPassword() throws Exception {
		open();
		Store.prefs(k).edit().putInt(ClipLimits.TYPED, 60).commit();
		ShadowLooper.idleMainLooper();
		k.i.packageName = "org.bank";
		for (String how : new String[] { "after", "gone", "told" }) {
			field(PASSWORD);
			field.e.clear();
			if (how.equals("after")) field.off.add("after");
			write("motdepasse");
			if (how.equals("gone")) k.f = null;
			k.onUpdateSelection(0, 0, 10, 10, -1, -1);
			k.f = field;
			field.off.clear();
			field(PROSE);
			assertEquals(how, how.equals("told"), !((Typed) f(k, "typed")).of(k.app()).isEmpty());
		}
	}

	/** A sign around a selection writes nothing where the field has just left. */
	@Test
	public void aSignAroundNothing() throws Exception {
		open();
		field.e.append("un deux");
		select(3, 7);
		k.value("(");
		eq("un (deux)");
		select(4, 8);
		k.f = null;
		k.value("(");
		k.f = field;
		eq("un (deux)");
	}

	/** The item before is asked last, and may not be told: the letter stays as typed. */
	@Test
	public void theItemBeforeIsNotTold() throws Exception {
		open();
		prefs(Extras.LISTS, true);
		prefs("caps", true);
		field(PROSE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES);
		String all = "- Un\n- ";
		for (boolean told : new boolean[] { true, false }) {
			field.off.clear();
			field.e.clear();
			field.e.append(all);
			if (!told) field.off.add("long");
			select(0, 0);
			select(all.length(), all.length());
			assertEquals("told " + told, told ? 1 : 0, v.shift);
		}
	}

	/** After a corrected word, a letter that goes on with an address gives it back only where the keyboard left it. */
	@Test
	public void theWordChangedMeanwhile() throws Exception {
		open();
		write("la maisno.");
		eq("la maison.");
		// The application changed the text itself, and has not said so yet.
		field.e.replace(3, 9, "MAISON");
		k.value("f");
		eq("la MAISON.f");
		field.e.clear();
		field(PROSE);
		// A hotstring that ends with a sign its own keys did not hold: nothing is given back.
		Store.prefs(k).edit().putString("mine", "zbx★ = fin.\nzby★ = a?\n").commit();
		prefs(Clavier.STAR_SPACE, false);
		for (String s : new String[] { "zbx★", "zby★" }) {
			field.e.clear();
			field(PROSE);
			write(s + "f");
			eq(s.equals("zbx★") ? "fin.f" : "a?f");
		}
	}

	/** A hotstring that writes a line, before Enter: one line is written, not two. */
	@Test
	public void aHotstringOfOneLine() throws Exception {
		open();
		Store.prefs(k).edit().putString("mine", "zbx = fin\n").commit();
		ShadowLooper.runUiThreadTasks();
		write("zbx");
		k.enter();
		assertEquals(1, field.e.toString().split("\n", -1).length - 1);
	}

	/** Two signs in a row, a sign after a space and one that starts the text: each stays as typed. */
	@Test
	public void signsWithoutAWord() throws Exception {
		open();
		for (String s : new String[] { "...", " .", ". a.", "(a)", "a ! !", " ", "x\u00a0;", "12.5.", "1 ! " })
			assertEquals(s, after(s));
		field(SITE);
		for (String s : new String[] { "a.b/c", "a?b", "a:/", "x.y:80/" }) assertEquals(s, after(s));
	}

	/** A name of a person stays as it is; one that is a word of the language too is judged like a word. */
	@Test
	public void aNameThatIsAWord() throws Exception {
		open();
		Names n = ((Names.Reader) f(k, "named")).names();
		n.add("Zorglub");
		n.add("Pierre");
		write("vu Zorglub ");
		eq("vu Zorglub ");
		field.e.clear();
		write("une Pierre ");
		eq("une Pierre ");
		field.e.clear();
		write("Pier");
		assertEquals("offered once", bar().indexOf("Pierre"), bar().lastIndexOf("Pierre"));
	}

	/** What the pen finds is offered while its word is at the end, and no more once a letter follows. */
	@Test
	public void theOtherWordsOfAMovement() throws Exception {
		open();
		org.robolectric.util.ReflectionHelpers.setField(k, "traced", "bon");
		write("bon");
		org.robolectric.util.ReflectionHelpers.setField(k, "others", new ArrayList<>(Arrays.asList("bien", "don")));
		k.onUpdateSelection(0, 0, 3, 3, -1, -1);
		k.back();
		assertNull(f(k, "others"));
		assertFalse(bar(), bar().contains(":don;"));
	}
}

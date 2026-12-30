package keyboard;

import org.junit.Assert;
import org.junit.Test;

/** What the user taught stays taught once the keyboard has been closed. */
public class LearnedTest extends Bench {

	/** A spelling whose correction was refused is known again, and told as such to the word engine. */
	@Test
	public void refusedCorrectionsStay() throws Exception {
		start(1170);
		Learned l = new Learned(k);
		l.keep("bonjuor");
		l.keep("Bonjuor");
		l.typed("maison");
		l.save();
		Learned again = new Learned(k);
		Assert.assertTrue(again.memory(), again.memory().contains("bonjuor\tkept\n"));
		Assert.assertFalse(again.memory(), again.memory().contains("maison\tkept"));
		Assert.assertTrue(again.owns("bonjuor"));
		Assert.assertFalse("Typed once only", again.owns("maison"));
	}

	/** A word sent away stays away until it is taken back, and one never sent away changes nothing. */
	@Test
	public void wordsSentAwayStay() throws Exception {
		start(1170);
		Learned l = new Learned(k);
		for (int i = 0; i < 3; i++) l.typed("Lyon");
		l.typed("lyonnais");
		l.typed("lyonnais");
		l.ban("Lyon");
		Learned again = new Learned(k);
		Assert.assertEquals("[lyon]", again.banned().toString());
		Assert.assertEquals("[lyonnais]", again.known().toString());
		again.allow("paris");
		Assert.assertEquals("[lyon]", again.banned().toString());
		again.allow("lyon");
		Assert.assertTrue(new Learned(k).banned().isEmpty());
	}

	/** A save asked for while the words wait to be read again: neither may wait for the other. */
	@Test(timeout = 20000)
	public void readingNeverWaitsForALaterSave() throws Exception {
		start(1170);
		Learned l = new Learned(k);
		for (int turn = 0; turn < 50; turn++) {
			java.util.concurrent.Future<Learned> read = Learned.reading(k);
			l.keep("mot" + (char) ('a' + (turn % 26)) + (char) ('a' + turn / 26));
			l.save();
			Assert.assertNotNull(read.get(10, java.util.concurrent.TimeUnit.SECONDS));
		}
		written();
		Assert.assertTrue(Store.text(Learned.file(k)).contains("motxb"));
	}

	/** A damaged file is kept under another name, whole, and the keyboard starts without it rather than with half of it. */
	@Test
	public void aDamagedFileIsPutAside() throws Exception {
		start(1170);
		String half = "{\"words\":{\"bonjour\":[9,1],\"maison\":[9,";
		java.io.File file = Learned.file(k);
		java.io.File first = new java.io.File(file.getPath() + ".corrupt"),
			second = new java.io.File(file.getPath() + ".corrupt.1");
		for (String damaged : new String[] { half, "{\"words\":{\"bonjour\":[9,1],\"maison\":[9]},\"pairs\":{}}" }) {
			Store.write(file, damaged);
			Learned l = new Learned(k);
			Assert.assertEquals("[]", l.known().toString());
			Assert.assertFalse(file.exists());
			l.keep("zorblax");
			l.keep("zorblax");
			l.save();
			written();
			Assert.assertTrue(new Learned(k).owns("zorblax"));
		}
		Assert.assertEquals(half, Store.text(first));
		Assert.assertTrue(Store.text(second).contains("maison"));
		String log = org.robolectric.shadows.ShadowLog.getLogsForTag("Clavier").toString();
		Assert.assertTrue(log, log.contains("put aside as " + second.getName() + ": true"));
		Assert.assertFalse("What was typed stays out of the log", log.contains("maison"));
	}
}

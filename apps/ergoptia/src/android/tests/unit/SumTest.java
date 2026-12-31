package keyboard;

import android.text.InputType;
import android.text.Selection;
import org.junit.Assert;
import org.junit.Before;
import org.junit.Test;

/** The result of what is written before « = ». */
public class SumTest extends Bench {

	/** A comma parts the decimals in French, whatever the language of the machine. */
	@Before
	public void comma() {
		java.util.Locale.setDefault(java.util.Locale.FRANCE);
	}

	private static void gives(String sum, String result) {
		Assert.assertEquals(sum, result, Sum.of(sum));
	}

	@Test
	public void theUsualOrder() {
		gives("2+3*4=", "14");
		gives("(2+3)*4 =", "20");
		gives("Il reste 100 - 37,5 = ", "62,5");
		gives("Total : 12+3 =", "15");
		gives("- 12+3 =", "15");
		gives("12 × 3 ÷ 4 =", "9");
		gives("3x4=", "12");
		gives("10/4=", "2,5");
		gives("10 : 4 =", "2,5");
		gives("7.5 + 0.1 =", "7.6");
		gives("-3 − -5 =", "2");
		gives("1/3=", "0,333333333333");
		gives("2-2=", "0");
		gives("1 000 000 * 3 =", "3000000");
	}

	@Test
	public void percents() {
		gives("80 + 10% =", "88");
		gives("80 - 25 % =", "60");
		gives("200 * 15% =", "30");
		gives("15% =", "0,15");
	}

	@Test
	public void whatIsNoSumGivesNothing() {
		for (String t : new String[] {
			"",
			"=",
			"a =",
			"12 =",
			"f(2)+3 =",
			"5/0 =",
			"1.2.3 + 1 =",
			"1.000,5 + 1 =",
			"(2+3 =",
			"2+ =",
			"3+4",
			"- =",
			"9999999999999*9999999999999*9999999999999 =",
		})
			gives(t, null);
	}

	/** The cases of every system, those written by hand and those drawn against an exact calculator. */
	@Test
	public void theSharedCases() throws Exception {
		java.util.Locale usual = java.util.Locale.getDefault();
		try {
			for (String file : new String[] { "typed_sum", "_generated/typed_sum_random" }) {
				java.io.File cases = new java.io.File(System.getProperty("ergopti.typing"), file + ".cases.json");
				org.json.JSONArray all = new org.json.JSONObject(
					new String(java.nio.file.Files.readAllBytes(cases.toPath()), "UTF-8")
				).getJSONArray("vectors");
				Assert.assertTrue(file, all.length() > 150);
				for (int i = 0; i < all.length(); i++) {
					org.json.JSONObject c = all.getJSONObject(i);
					java.util.Locale.setDefault(
						c.optBoolean("decimal_comma", true) ? java.util.Locale.FRANCE : java.util.Locale.US
					);
					gives(c.getString("typed"), c.isNull("expected") ? null : c.getString("expected"));
				}
			}
		} finally {
			java.util.Locale.setDefault(usual);
		}
	}

	private void typed(String t) {
		k.f.e.clear();
		k.f.e.append(t);
		Selection.setSelection(k.f.e, t.length());
		k.onUpdateSelection(0, 0, t.length(), t.length(), -1, -1);
	}

	@Test
	public void theBarOffersIt() throws Exception {
		start(1080);
		// It may have begun before what is read of the text.
		typed(new String(new char[60]).replace("\0", "1+") + "1=");
		Assert.assertFalse(bar().contains("6"));
		typed("12,5*4=");
		v.tips.get(0).run();
		eq("12,5*4=50");
		field(InputType.TYPE_CLASS_NUMBER);
		typed("2*21=");
		Assert.assertEquals("42", v.tips.get(0).label);
		field(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD);
		typed("2*22=");
		Assert.assertFalse(bar().contains("44"));
		field(InputType.TYPE_CLASS_TEXT);
		Store.prefs(k).edit().putBoolean(Sum.ON, false).commit();
		typed("2*23=");
		Assert.assertFalse(bar().contains("46"));
	}
}

package keyboard;

import java.nio.file.Files;
import java.nio.file.Paths;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** What the keys of a layer of the computers do on a phone, by the cases iOS replays too (HeldLayerTests.swift). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class HeldLayerTest {

	private static String said(HeldLayer.Deed d) {
		if (d == null) return "-";
		if (HeldLayer.why(d) != null) return "why:" + HeldLayer.why(d);
		if (d.count > 0) return "count:" + d.count;
		if (d.action == null) return "keys:" + LayerFile.join(d.chords);
		return (d.repeats ? "again:" : "do:") + d.action;
	}

	private static String read(String path) throws Exception {
		return new String(Files.readAllBytes(Paths.get(path)), "UTF-8");
	}

	@Test
	public void theSharedCases() throws Exception {
		JSONObject file = new JSONObject(
			read(
				System.getProperty("ergopti.packages") + "/features/touch-keyboard/tests/common/unit/layer_keys_vectors.json"
			)
		);
		HeldLayer advised = new HeldLayer(
			HeldLayer.read(Store.asset(RuntimeEnvironment.getApplication(), HeldLayer.shipped(Shared.Navigation.FILE)))
		);
		JSONArray cases = file.getJSONArray("cases");
		Assert.assertTrue("" + cases.length(), cases.length() >= 28);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i);
			JSONObject own = file.getJSONObject("layers").optJSONObject(x.getString("layer"));
			HeldLayer layer = own == null ? advised : new HeldLayer(new LayerFile(own, Shared.Navigation.READS));
			HeldLayer.Deed d = layer.of(x.getString("key"), x.getBoolean("selecting"));
			Assert.assertEquals(x.getString("name"), x.getString("android"), said(d));
		}
		Assert.assertTrue(Navigation.advised(RuntimeEnvironment.getApplication()).errors.isEmpty());
		// No key of the layer Ergopti ships is grey on Android, and each action is one a gesture may do.
		for (String code : advised.codes()) {
			HeldLayer.Deed d = advised.of(code, false);
			Assert.assertNull(code, HeldLayer.why(d));
			if (d.action != null) Assert.assertTrue(d.action, Gestes.takes(d.action));
		}
	}
}

package keyboard;

import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.Iterator;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Assert;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** The layer files of the computers, by the cases that their loaders and iOS replay (LayerFileTests.swift). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class LayerFileTest {

	private static String text(String file) throws Exception {
		return new String(Files.readAllBytes(Paths.get(System.getProperty("ergopti.packages"), file)), "UTF-8");
	}

	@Test
	public void theCasesOfEveryLoader() throws Exception {
		JSONArray cases = new JSONObject(
			text("features/keyboard/tests/common/unit/keymap_layers/vectors.json")
		).getJSONArray("vectors");
		Assert.assertTrue("" + cases.length(), cases.length() >= 25);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i),
				expected = x.getJSONObject("expected");
			String id = x.getString("id"),
				toml = x.has("file")
					? text("layout/layouts/src/common/data/" + x.getString("file"))
					: x.isNull("toml")
						? null
						: x.getString("toml");
			LayerFile read = new LayerFile(toml, x.getString("os"));
			List<String> errors = new ArrayList<String>();
			for (int e = 0; e < expected.getJSONArray("errors").length(); e++) errors.add(
				expected.getJSONArray("errors").getString(e)
			);
			Collections.sort(errors);
			Collections.sort(read.errors);
			Assert.assertEquals(id, errors, read.errors);
			Map<String, Map<String, String>> layers = new TreeMap<String, Map<String, String>>(),
				forms = new TreeMap<String, Map<String, String>>();
			JSONObject wanted = expected.getJSONObject("layers");
			for (Iterator<String> l = wanted.keys(); l.hasNext(); ) {
				String layer = l.next();
				layers.put(layer, new TreeMap<String, String>());
				JSONObject keys = wanted.getJSONObject(layer);
				for (Iterator<String> k = keys.keys(); k.hasNext(); ) {
					String key = k.next();
					layers.get(layer).put(key, keys.getString(key));
				}
			}
			for (Map.Entry<String, Map<String, LayerFile.Binding>> l : read.layers.entrySet()) {
				forms.put(l.getKey(), new TreeMap<String, String>());
				for (Map.Entry<String, LayerFile.Binding> k : l.getValue().entrySet())
					forms.get(l.getKey()).put(k.getKey(), k.getValue().form);
			}
			Assert.assertEquals(id, layers, forms);
		}
	}

	/** A layout that carries its own layer holds the same tables, as an object. */
	@Test
	public void theTablesOfALayout() throws Exception {
		LayerFile read = new LayerFile(
			new JSONObject(
				"{\"_meta\":{\"schema_version\":1},\"layers\":{\"own\":{\"all\":{\"KeyA\":\"arrow_left\",\"KeyB\":7,\"KeyC\":[1]},\"linux\":{\"KeyA\":\"word_prev\"}}}}"
			),
			"linux"
		);
		Assert.assertEquals(1, read.layers.get("own").size());
		Assert.assertEquals("keystroke:ctrl+ArrowLeft@repeat", read.layers.get("own").get("KeyA").form);
		Assert.assertEquals("word_prev", read.layers.get("own").get("KeyA").action);
		Collections.sort(read.errors);
		Assert.assertEquals(
			java.util.Arrays.asList("invalid_value_type|own|all|KeyB|", "invalid_value_type|own|all|KeyC|"),
			read.errors
		);
	}

	/** The layer editor of the computers and iOS write the same file (test-layer-editor-model.cjs, LayerFileTests.swift). */
	@Test
	public void theFilesWritten() throws Exception {
		JSONArray cases = new JSONObject(
			text("features/touch-keyboard/tests/common/unit/layer_write_vectors.json")
		).getJSONArray("cases");
		Assert.assertTrue("" + cases.length(), cases.length() >= 11);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i);
			String name = x.getString("name");
			LayerFile file = HeldLayer.read(x.getString("text"));
			Assert.assertEquals(name, !x.isNull("gives"), file.isWritable());
			if (!file.isWritable()) continue;
			JSONObject keys = x.getJSONObject("keys");
			Map<String, String> changes = new HashMap<String, String>();
			for (Iterator<String> k = keys.keys(); k.hasNext(); ) {
				String key = k.next();
				changes.put(key, keys.isNull(key) ? null : keys.getString(key));
			}
			String written = file.changed(Shared.Navigation.LAYER, changes);
			Assert.assertEquals(name, x.getString("gives"), written.replaceFirst("^(#.*\n)+\n", ""));
			Assert.assertEquals(
				name,
				written,
				HeldLayer.read(written).changed(Shared.Navigation.LAYER, new HashMap<String, String>())
			);
		}
	}
}

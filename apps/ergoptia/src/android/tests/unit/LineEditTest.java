package keyboard;

import android.text.Selection;
import android.view.View;
import android.view.inputmethod.BaseInputConnection;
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

/** What moves, copies or opens a line, by the cases iOS replays too (LineEditTests.swift). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 34)
public class LineEditTest {

	@Test
	public void theSharedCases() throws Exception {
		String file =
			System.getProperty("ergopti.packages") + "/features/touch-keyboard/tests/common/unit/line_edit_vectors.json";
		JSONArray cases = new JSONObject(new String(Files.readAllBytes(Paths.get(file)), "UTF-8")).getJSONArray("cases");
		Assert.assertTrue("" + cases.length(), cases.length() >= 13);
		for (int i = 0; i < cases.length(); i++) {
			JSONObject x = cases.getJSONObject(i);
			String name = x.getString("name"),
				text = x.getString("text"),
				does = x.getString("does");
			int at = text.indexOf('|');
			Assert.assertTrue(name, LineEdit.has(does));
			LineEdit edit = LineEdit.of(does, text.substring(0, at), text.substring(at + 1));
			if (x.isNull("gives")) {
				Assert.assertNull(name, edit);
				continue;
			}
			BaseInputConnection field = new BaseInputConnection(new View(RuntimeEnvironment.getApplication()), true);
			field.commitText(text.replace("|", ""), 1);
			field.setSelection(at, at);
			edit.run(field, at);
			int now = Selection.getSelectionStart(field.getEditable());
			Assert.assertEquals(name, now, Selection.getSelectionEnd(field.getEditable()));
			Assert.assertEquals(
				name,
				x.getString("gives"),
				new StringBuilder(field.getEditable()).insert(now, "|").toString()
			);
		}
	}
}

package keyboard;

import android.content.*;
import android.graphics.*;
import android.os.*;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;
import java.io.*;
import org.junit.*;
import org.robolectric.*;
import org.robolectric.annotation.*;
import org.robolectric.shadows.*;

/** Dictation and its permission. */
public class VoiceTest extends Bench {

	@Test
	@Config(qualifiers = "w390dp-h860dp-notnight-480dpi")
	public void voice() throws Exception {
		start(1170);
		Shadows.shadowOf(RuntimeEnvironment.getApplication()).grantPermissions(Dictee.PERMISSION);
		org.robolectric.shadows.ShadowSpeechRecognizer.setIsOnDeviceRecognitionAvailable(true);
		chars("x");
		k.voice();
		ShadowLooper.idleMainLooper();
		Assert.assertTrue(v.listening);
		lay();
		shot(fr, "voice");
		k.heard("bonjour à", false);
		k.heard("bonjour à tous", true);
		eq("x bonjour à tous");
	}

	/** The dictation key asks for the microphone itself, then listens as soon as it is allowed. */
	@Test
	@Config(qualifiers = "w390dp-h860dp-night-480dpi")
	public void microAsked() throws Exception {
		start(1170);
		org.robolectric.shadows.ShadowApplication app = Shadows.shadowOf(
			(android.app.Application) RuntimeEnvironment.getApplication()
		);
		k.voice();
		android.content.Intent i = app.getNextStartedActivity();
		Assert.assertEquals(Micro.class.getName(), i.getComponent().getClassName());
		Micro m = Robolectric.buildActivity(Micro.class).setup().get();
		Assert.assertEquals(Dictee.PERMISSION, Shadows.shadowOf(m).getLastRequestedPermission().requestedPermissions[0]);
		// Refused for good, Android does not even ask: its own page of the application opens.
		m.onRequestPermissionsResult(1, new String[] { Dictee.PERMISSION }, new int[] { -1 });
		Assert.assertTrue(m.isFinishing());
		Assert.assertEquals(
			android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
			Shadows.shadowOf(m).getNextStartedActivity().getAction()
		);

		app.grantPermissions(Dictee.PERMISSION);
		k.onStartInputView(k.i, false);
		Assert.assertTrue(bar(), v.listening || bar().contains("Aucune dictée"));
		if (!v.listening) {
			v.tips.get(0).run();
			Assert.assertEquals(Reglages.VOICE, app.getNextStartedActivity().getIntExtra(Reglages.PAGE, -1));
		}
	}
}

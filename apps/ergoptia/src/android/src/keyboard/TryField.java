package keyboard;

import android.text.InputType;
import android.view.Gravity;
import android.view.View;
import android.view.inputmethod.EditorInfo;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;

/**
 * A field at the bottom of every page of the settings, right above the keyboard: a setting changed over it shows its
 * effect at once, on the real keys. Its text stays from one page to the next.
 */
final class TryField extends LinearLayout {

	static final String ON = "tryField";
	/** Any number that no other view of the window has: Android keeps the text by it when the theme changes. */
	private static final int ID = 0x7e01;
	final EditText field;

	TryField(Ui ui) {
		super(ui.a);
		setGravity(Gravity.CENTER_VERTICAL);
		LinearLayout into = ui.column();
		ui.into(this);
		field = ui.field(Shared.Texts.THEMES_TRY_HERE, false);
		ui.into(into);
		field.setId(ID);
		field.setSingleLine(false);
		field.setMaxLines(LINES);
		field.setMinHeight(ui.px(Ui.TARGET));
		field.setBackground(Ui.shape(ui.card, ui.px(14)));
		field.setInputType(
			InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE | InputType.TYPE_TEXT_FLAG_CAP_SENTENCES
		);
		// Wide phones on their side would show nothing but the field.
		field.setImeOptions(EditorInfo.IME_FLAG_NO_EXTRACT_UI | EditorInfo.IME_FLAG_NO_FULLSCREEN);
		field.setLayoutParams(new LayoutParams(0, -2, 1));
		final FrameLayout clear = new FrameLayout(ui.a);
		clear.addView(
			new Ui.Picture(ui.a, Icons.CROSS, ui.dim, ui.px(20)),
			new FrameLayout.LayoutParams(-2, -2, Gravity.CENTER)
		);
		clear.setContentDescription(Shared.Texts.THEMES_TRY_EMPTY);
		clear.setVisibility(GONE);
		ui.press(clear, 0, ui.px(Ui.TARGET / 2));
		Ui.tap(
			clear,
			new Act() {
				void run() {
					field.setText("");
				}
			}
		);
		addView(clear, new LayoutParams(ui.px(Ui.TARGET), ui.px(Ui.TARGET)));
		field.addTextChangedListener(
			new Dialogues.Typed() {
				void typed(String s) {
					clear.setVisibility(s.isEmpty() ? View.GONE : View.VISIBLE);
				}
			}
		);
	}

	/** The lines it grows to before it scrolls: more would push the settings out of sight. */
	private static final int LINES = 3;
}

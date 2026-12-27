package probe;

import android.view.View;
import android.view.ViewGroup;
import android.view.ViewTreeObserver;

/** The same, without the arrow and the globe that Android draws in the window of a keyboard. */
public final class Barless extends Low {

	@Override
	public View onCreateInputView() {
		View keys = super.onCreateInputView();
		keys.getViewTreeObserver().addOnPreDrawListener(
			new ViewTreeObserver.OnPreDrawListener() {
				@Override
				public boolean onPreDraw() {
					hide(getWindow().getWindow().getDecorView());
					return true;
				}
			}
		);
		return keys;
	}

	private static void hide(View v) {
		if (v.getClass().getName().contains("NavigationBar")) v.setVisibility(View.GONE);
		else if (v instanceof ViewGroup) for (int i = 0; i < ((ViewGroup) v).getChildCount(); i++) hide(
			((ViewGroup) v).getChildAt(i)
		);
	}
}

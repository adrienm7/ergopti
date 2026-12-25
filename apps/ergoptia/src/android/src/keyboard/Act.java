package keyboard;

import android.view.View;

/** What a button does. */
abstract class Act implements View.OnClickListener {
    abstract void run();
    @Override public final void onClick(View v) { run(); }
}

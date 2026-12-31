package keyboard;

import android.app.Application;

/** The process of the keyboard and of its settings. Its log begins before anything else, to tell of whatever fails next. */
public final class App extends Application {

	@Override
	public void onCreate() {
		super.onCreate();
		Logger.starts(this);
	}
}

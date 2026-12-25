package fr.ergopti.clavier;

import android.graphics.Bitmap;

/** Something the bar offers in one tap. */
abstract class Tip implements Runnable {
    final String hint, label; final Bitmap picture;
    Tip(String hint, String label, Bitmap picture) { this.hint = hint; this.label = label; this.picture = picture; }
}

package keyboard;

import java.util.regex.Pattern;

/** What a copied text is, recognized by its form alone. */
enum ClipKind {
	TEXT("Texte", null),
	LINK("Lien", Icons.LINK),
	MAIL("Adresse e-mail", Icons.MAIL),
	COLOR("Couleur", Icons.COLORS),
	CODE("Code", Icons.CODE),
	PICTURE("Capture d’écran", Icons.PICTURE);

	private static final int LONGEST = 2000;
	private static final Pattern LINKED = Pattern.compile("(?i)(?:https?://|www\\.)\\S+"),
		MAILED = Pattern.compile("(?i)(?:mailto:)?[\\w.+-]+@[\\w-]+(?:\\.[\\w-]+)+"),
		COLORED = Pattern.compile("#(?:[0-9a-fA-F]{3}|[0-9a-fA-F]{6})"),
		// The short numbers that a site or a bank sends to prove who one is.
		CODED = Pattern.compile("\\d{4,8}|\\d{3}[ -]\\d{3}");

	final String title, icon;

	ClipKind(String title, String icon) {
		this.title = title;
		this.icon = icon;
	}

	static ClipKind of(String text) {
		if (text.length() > LONGEST) return TEXT;
		String t = text.trim();
		if (LINKED.matcher(t).matches()) return LINK;
		if (MAILED.matcher(t).matches()) return MAIL;
		if (COLORED.matcher(t).matches()) return COLOR;
		return CODED.matcher(t).matches() ? CODE : TEXT;
	}

	/** The color a text such as #6cb6ff or #6cf names. */
	static int color(String text) {
		String h = text.trim().substring(1);
		if (h.length() == 3) h = h.replaceAll("(.)", "$1$1");
		return Palette.BLACK | Integer.parseInt(h, 16);
	}
}

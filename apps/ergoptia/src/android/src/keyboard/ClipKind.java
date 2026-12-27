package keyboard;

import java.util.regex.Pattern;

/** What a copied text is, recognized by its form alone. */
enum ClipKind {
	TEXT(Shared.Clipboard.KINDS_TEXT_NAME, null),
	LINK(Shared.Clipboard.KINDS_LINK_NAME, Icons.LINK),
	MAIL(Shared.Clipboard.KINDS_MAIL_NAME, Icons.MAIL),
	COLOR(Shared.Clipboard.KINDS_COLOR_NAME, Icons.COLORS),
	CODE(Shared.Clipboard.KINDS_CODE_NAME, Icons.CODE),
	PHONE(Shared.Clipboard.KINDS_PHONE_NAME, Icons.PHONE),
	DATE(Shared.Clipboard.KINDS_DATE_NAME, Icons.DATES),
	AMOUNT(Shared.Clipboard.KINDS_AMOUNT_NAME, Icons.MONEY),
	PICTURE(Shared.Clipboard.KINDS_PICTURE_NAME, Icons.PICTURE),
	/** A picture copied in another application. */
	IMAGE(Shared.Clipboard.KINDS_IMAGE_NAME, Icons.PICTURE);

	private static final int LONGEST = Shared.Clipboard.RECOGNIZED_UP_TO;
	private static final Pattern LINKED = Pattern.compile(Shared.Clipboard.KINDS_LINK_PATTERN),
		MAILED = Pattern.compile(Shared.Clipboard.KINDS_MAIL_PATTERN),
		COLORED = Pattern.compile(Shared.Clipboard.KINDS_COLOR_PATTERN),
		// The short numbers that a site or a bank sends to prove who one is.
		CODED = Pattern.compile(Shared.Clipboard.KINDS_CODE_PATTERN);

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
		if (CODED.matcher(t).matches()) return CODE;
		return ClipParts.whole(t);
	}

	/** The color a text such as #6cb6ff or #6cf names. */
	static int color(String text) {
		String h = text.trim().substring(1);
		if (h.length() == 3) h = h.replaceAll("(.)", "$1$1");
		return Palette.BLACK | Integer.parseInt(h, 16);
	}
}

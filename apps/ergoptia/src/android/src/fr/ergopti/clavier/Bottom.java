package fr.ergopti.clavier;

import java.util.ArrayList;
import java.util.List;

/** The last row, as the user arranged it: « key:width » separated by commas, « | » where the open foldable cuts it. */
final class Bottom {
    static final String ISO = "alt:1.5,emoji:1.2,shift:1.3,space:3.25,|,space:2,back:1.7,word:1.5,alt:1.3,globe:1.25";
    static final String COMPACT = "alt:1.4,emoji:1.1,shift:1.3,star:1.1,space:2.6,word:1.1,back:1.4,enter:1.4";
    static final String[] IDS = { "space", "back", "word", "shift", "alt", "page", "emoji", "star", "enter", "globe", "left", "right", "hide", "tab", "voice", "speak", "clips", "|" };
    static final String[] NAMES = { "Espace", "Effacer", "Effacer un mot", "Majuscule", "AltGr", "Chiffres et signes (?123)", "Emojis", "Touche magique ★", "Entrée", "Changer de clavier", "Curseur à gauche", "Curseur à droite", "Fermer le clavier", "Tabulation", "Dictée", "Lire à voix haute", "Presse-papiers", "Coupure du pliable" };
    private static final int[] KINDS = { Board.SPACE, Board.BACK, Board.WORD, Board.SHIFT, Board.ALT, Board.PAGE, Board.EMOJI, Board.STAR, Board.ENTER, Board.GLOBE, Board.LEFT, Board.RIGHT, Board.HIDE, Board.TAB, Board.VOICE, Board.SPEAK, Board.CLIPS, -1 };

    static final class Cell { String id; float w; Cell(String id, float w) { this.id = id; this.w = w; } }

    private static int index(String id) { for (int i = 0; i < IDS.length; i++) if (IDS[i].equals(id)) return i; return -1; }
    static String name(String id) { return NAMES[index(id)]; }
    static int kind(String id) { return KINDS[index(id)]; }

    static List<Cell> parse(String s) {
        List<Cell> r = new ArrayList<Cell>();
        for (String c : s.split(",")) {
            String[] p = c.trim().split(":");
            if (index(p[0]) < 0) continue;
            float w = 1; if (p.length > 1) try { w = Math.max(.6f, Math.min(9, Float.parseFloat(p[1]))); } catch (NumberFormatException e) { w = 1; }
            r.add(new Cell(p[0], w));
        }
        return r;
    }
    static String write(List<Cell> l) { StringBuilder b = new StringBuilder(); for (Cell c : l) { if (b.length() > 0) b.append(','); b.append(c.id); if (!c.id.equals("|")) b.append(':').append(Math.round(c.w * 100) / 100f); } return b.toString(); }
}

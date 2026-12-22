---
type: term
slug: narrow-no-break-space
locale: en
title: Narrow no-break space
term: Narrow no-break space
aliases: [NNBSP, U+202F, espace fine insécable, thin no-break space, no-break thin space]
category: typing
summary: A narrow no-break space is a thin space, encoded as U+202F, that keeps two pieces of text on the same line, used in French before some punctuation and inside guillemets.
description: What the narrow no-break space (U+202F) is, where French typography uses it, and how it differs from an ordinary no-break space.
related_terms: [guillemets, afnor-azerty, bepo, ergopti, hotstring]
pages: [ergopti]
sources:
  - title: General Punctuation code chart (U+2000–U+206F)
    url: https://www.unicode.org/charts/PDF/U2000.pdf
    publisher: Unicode Consortium
    accessed: 2026-12-22
  - title: La typographie française
    url: https://www.debian.org/international/french/typographie
    publisher: Debian French translation team
    accessed: 2026-12-22
  - title: Types d'espacement
    url: https://vitrinelinguistique.oqlf.gouv.qc.ca/24565/la-typographie/espacement/types-despacement
    publisher: Office québécois de la langue française
    accessed: 2026-12-22
  - title: French (Standard, BÉPO) keyboard layout
    url: https://kbdlayout.info/KBDFRNB/
    publisher: kbdlayout.info
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

Unicode describes U+202F as a narrow form of the no-break space, the same
width as a thin space, also called the "no-break thin space". Its wider
cousin is U+00A0, the ordinary no-break space. Both stop a line break; they
differ only in width.

In French typography, a space goes before `;`, `!`, `?` and `:`, and inside
[guillemets](term:guillemets) `« »`. It must not break, or a lone `?` could
start the next line. Debian's French typography guide asks for a fixed no-break
space of about a quarter of an em in most of these places, and an even
narrower one before `;`.

Practice varies. Quebec's language office notes that the thin space is only
sometimes used before `?`, `!` and `;`, and itself recommends no space at all
there.

Few keyboards type U+202F directly. French layouts such as
[BÉPO](term:bepo) include it as the « espace fine insécable », and [Ergopti](page:ergopti) adds a no-break
space before `;`, `:`, `?` and `!` typed with Shift. Text-expansion tools can
insert it too.

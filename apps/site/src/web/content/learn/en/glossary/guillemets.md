---
type: term
slug: guillemets
locale: en
title: Guillemets
term: Guillemets
aliases: [French quotation marks, angle quotes, « », chevrons]
category: typing
summary: Guillemets are the angle-shaped quotation marks « and » used in French and several other languages instead of the curly quotes of English.
description: What guillemets are, their Unicode code points, how French spaces them, and how to type them on common layouts.
related_terms: [narrow-no-break-space, afnor-azerty, bepo, azerty, dead-key]
sources:
  - title: Latin-1 Supplement code chart (U+0080–U+00FF)
    url: https://www.unicode.org/charts/PDF/U0080.pdf
    publisher: Unicode Consortium
    accessed: 2026-12-22
  - title: La typographie française
    url: https://www.debian.org/international/french/typographie
    publisher: Debian French translation team
    accessed: 2026-12-22
  - title: Espacement avant et après les signes de ponctuation et les symboles
    url: https://vitrinelinguistique.oqlf.gouv.qc.ca/22039/la-typographie/espacement/espacement-avant-et-apres-les-signes-de-ponctuation-et-les-symboles
    publisher: Office québécois de la langue française
    accessed: 2026-12-22
  - title: 'French keyboard: a voluntary standard to make it easier to enter all characters'
    url: https://www.afnor.org/en/news/electrotechnologies/french-keyboard-voluntary-standard/
    publisher: AFNOR
    accessed: 2026-12-22
  - title: French (Standard, AZERTY) keyboard layout
    url: https://kbdlayout.info/KBDFRNA/
    publisher: kbdlayout.info
    accessed: 2026-12-22
  - title: French (Standard, BÉPO) keyboard layout
    url: https://kbdlayout.info/KBDFRNB/
    publisher: kbdlayout.info
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

Unicode encodes them as U+00AB `«` (left-pointing double angle quotation
mark) and U+00BB `»` (right-pointing). Its charts also give their other
names: left and right guillemet, or "chevrons" in typography. In French, `«`
opens a quotation and `»` closes it; Unicode notes that other languages
sometimes use them the other way round.

French puts a space inside the marks: « like this ». The space is meant to be
non-breaking, so a line never ends right after `«` or starts with `»`. Guides
differ on its width: Debian's French typography guide asks for a fixed space
of about a quarter of an em, while Quebec's language office simply asks for a
no-break space. See
[narrow no-break space](term:narrow-no-break-space).

On classic [AZERTY](term:azerty), guillemets have no key of their own, and
AFNOR names them among the characters that are hard to type. The
[AFNOR AZERTY](term:afnor-azerty) and [BÉPO](term:bepo) both give them direct
access.

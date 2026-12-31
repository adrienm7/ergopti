---
type: article
slug: does-your-pinky-type-too-much
locale: fr
translates: none
title: 'Douleur au petit doigt : le clavier lui en demande-t-il trop ?'
summary: Sur un AZERTY, les deux auriculaires reçoivent près d’une frappe sur cinq, et leurs lettres tombent rarement sous eux. S’y ajoutent Maj, Entrée, Ctrl et Retour arrière. Rien ne prouve qu’une disposition cause ou soigne une douleur, mais ce travail peut se mesurer, et souvent se déplacer.
description: Ce que l’auriculaire tape vraiment, avec l’AZERTY et d’autres dispositions, les touches qui l’éloignent de sa place, et comment lui en retirer.
category: ergonomics
sources:
  - title: Repetitive strain injury (RSI)
    url: https://www.nhs.uk/conditions/repetitive-strain-injury-rsi/
    publisher: NHS
    accessed: 2026-12-24
  - title: Observations on Typing from 136 Million Keystrokes (Dhakal, Feit, Kristensson et Oulasvirta, CHI 2018)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
    publisher: Université Aalto
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - pinky-load
  - finger-load
  - tap-hold
  - one-shot-key
  - thumb-cluster
related:
  - article:which-finger-types-which-key
  - article:typing-ergonomics-and-rsi
  - article:finger-strength-weights
  - article:what-are-home-row-mods
keywords:
  - douleur petit doigt clavier
  - auriculaire clavier
  - mal au petit doigt en tapant
  - touche maj petit doigt
pages:
  - lab-compare
  - ergoptia
---

L’auriculaire est le plus petit doigt de la main, et le clavier lui confie ses deux bords. C’est lui qui
tape A, P et M sur un AZERTY, mais aussi Maj, Verr. Maj, Tab, Entrée, Ctrl et Retour arrière.

> **Cette page n’est pas un avis médical.** Elle mesure ce que le clavier demande à un doigt, pas ce qui
> fait mal. Si une douleur dure ou
> s’aggrave, il faut voir un médecin.

## Que tape vraiment l’auriculaire ?

| Disposition | Frappes des deux auriculaires                        | Lettres trouvées sous le doigt              |
| ----------- | ---------------------------------------------------- | ------------------------------------------- |
| Ergo-L      | {{data:analysis.ergol.pinky_load.fr_wikipedia_1m}}   | {{data:pinky.ergol.fr_wikipedia_1m.rest}}   |
| AZERTY      | {{data:analysis.azerty.pinky_load.fr_wikipedia_1m}}  | {{data:pinky.azerty.fr_wikipedia_1m.rest}}  |
| Ergopti     | {{data:analysis.ergopti.pinky_load.fr_wikipedia_1m}} | {{data:pinky.ergopti.fr_wikipedia_1m.rest}} |
| Optimot     | {{data:analysis.optimot.pinky_load.fr_wikipedia_1m}} | {{data:pinky.optimot.fr_wikipedia_1m.rest}} |
| Bépo        | {{data:analysis.bepo.pinky_load.fr_wikipedia_1m}}    | {{data:pinky.bepo.fr_wikipedia_1m.rest}}    |

La première colonne donne leur part des frappes d’un texte français, Maj comprise et pouces exclus. La
seconde dit combien de leurs caractères se tapent sans quitter la touche de repos.

Le résultat a de quoi surprendre : l’AZERTY fait moins travailler les auriculaires que le bépo ou Ergopti.
Mais il les fait presque toujours bouger. Le A, l’une des lettres les plus courantes, est une rangée
au-dessus de l’auriculaire gauche, qui se repose sur le Q. Les autres dispositions lui confient un A qu’il
trouve sur place.

Ergo-L fait mieux que les autres dans les deux colonnes : le moins de frappes et le moins de déplacements.

## Et tout ce qui n’est pas une lettre ?

- **Maj** représente à elle seule {{data:key_use.azerty.fr_wikipedia_1m.Shift}} des frappes d’un texte
  français, soit davantage que beaucoup de lettres. Et il faut la maintenir.
- **Retour arrière** n’apparaît dans aucun texte terminé. L’étude de 2018 sur 136 millions de
  frappes en trouve pourtant 6,3 sur cent en moyenne, avec la touche Suppr. Aucune des deux n’est près de
  l’auriculaire droit.
- **Ctrl** revient à chaque raccourci, dans un coin où l’auriculaire doit se plier.

Aucune de ces touches n’entre dans la charge d’un texte, sauf Maj. Un auriculaire fatigué par une journée de
raccourcis ne se verra donc pas dans une note de disposition.

## Changer de disposition soulage-t-il l’auriculaire ?

On ne peut pas le promettre. Nous n’avons trouvé aucune étude qui mesure l’effet d’une disposition sur la douleur
d’un doigt. L’article [sur le mal au poignet et les TMS](article:typing-ergonomics-and-rsi) résume ce que
l’on sait des claviers. La frappe fait partie des gestes répétés que le service de santé britannique (NHS)
associe aux douleurs, avec bien d’autres causes possibles.

Ce qui est sûr, c’est que ce travail se mesure et se déplace.

## Comment lui retirer du travail ?

1. **Taper Maj avec l’autre main**, plutôt que d’étirer la même main pour une majuscule.
2. **Donner un second rôle à Verr. Maj.** La touche est juste à côté de l’auriculaire et ne sert presque
   jamais. Avec un [tap-hold](term:tap-hold), elle donne Ctrl sur un appui long et Retour arrière sur un appui bref.
3. **Essayer une [touche rémanente](term:one-shot-key).** Un appui bref sur Maj suffit alors pour la lettre
   suivante, sans rien maintenir.
4. **Confier Maj et Ctrl à des doigts forts**, avec les [modificateurs sur la rangée de
   repos](article:what-are-home-row-mods). Ils demandent quelques semaines d’habitude.
5. **Utiliser les pouces**, si le clavier leur offre [plusieurs touches](term:thumb-cluster).

[Ergoptia](page:ergoptia) apporte la deuxième, la troisième et la quatrième solution par
logiciel, sur un clavier ordinaire. Le [Comparer](page:lab-compare) du Lab montre la
charge de chaque doigt pour n’importe quelle disposition.

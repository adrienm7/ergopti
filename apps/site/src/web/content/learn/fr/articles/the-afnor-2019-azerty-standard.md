---
type: article
slug: the-afnor-2019-azerty-standard
locale: fr
translates: 'a5ecb3e0d735'
title: 'La norme AFNOR de 2019 : comment la France a optimisé l’AZERTY'
summary: En 2019, la France a publié sa première norme de clavier, la NF Z71-300. Elle définit un AZERTY amélioré, qui garde la place des lettres et des chiffres mais déplace les caractères spéciaux. Un optimiseur a choisi leur place à partir de milliards de caractères et de frappes chronométrées. Elle normalise aussi le bépo.
description: Comment la norme française de clavier NF Z71-300 a été élaborée, pourquoi son AZERTY a gardé la place des lettres, et ce qui change pour la frappe.
keywords:
  - azerty afnor
  - nf z71-300
  - nouveau clavier azerty
  - azerty amélioré
  - norme clavier français
  - norme bépo afnor
  - clavier français 2019
---

Le 2 avril 2019, l’AFNOR, l’organisme français de normalisation, a publié la NF Z71-300,
première norme française de clavier. Le choix était inhabituel : au lieu de remplacer
l’AZERTY, la norme a laissé chaque lettre et chaque chiffre à sa place, et confié tout le
reste à un optimiseur. À côté, elle a aussi accueilli le bépo, pour les personnes prêtes à
réapprendre. Voici comment elle a été construite.

## Le problème à régler

Contrairement à beaucoup de ses voisins, la France n’avait pas de norme de clavier. Des
touches changeaient de place d’un système d’exploitation ou d’une marque à l’autre, et
certaines manquaient. Le ministère de la Culture écrivait qu’il était « presque
impossible d’écrire en français correctement »{fr: almost impossible to write correct
French} avec un clavier commercialisé en France ([Ministère de la
Culture](https://www.culture.gouv.fr/Thematiques/Langue-francaise-et-langues-de-France/Nos-missions/Innover-dans-le-domaine-des-langues-et-du-numerique/Les-technologies-de-la-langue-et-la-normalisation/Vers-une-norme-francaise-pour-les-claviers-informatiques)).
Le ministère a sollicité l’AFNOR en 2015, et son document « Vers une norme française
pour les claviers informatiques » est paru le 14 janvier 2016.

Le dossier de presse de l’AFNOR énumère les manques. On y trouve les capitales
accentuées comme É et Ç, les ligatures æ et œ, l’espace insécable avant ; : ! ? et les
[guillemets](term:guillemets) français « ». Il manquait aussi des caractères nécessaires
aux langues régionales de France ([dossier de presse de
l’AFNOR](https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf)).

## Qui y a travaillé

Les travaux ont été menés dans une commission de l’AFNOR. D’après le projet de 2017,
elle réunissait notamment Ergodis (l’association qui porte le bépo), le fabricant de
claviers Cherry et Orange. Inria, des universités et le ministère de la Culture en
faisaient aussi partie ([projet de NF
Z71-300](https://lafibre.info/images/doc/201706_afnor_nouveau_clavier_NF_Z_71-300.pdf)).
Ce projet a été soumis à enquête publique en juin 2017. Selon le dossier de presse, il a
reçu plus de 3 000 commentaires, tous examinés par la commission avant la publication.

La commission faisait face à deux demandes fortes et contraires : ne rien changer, ou tout
changer. Sa réponse a été de proposer deux dispositions qui donnent accès aux mêmes
caractères, pour des usages différents.

## Comment l’AZERTY de l’annexe a été optimisé

L’annexe du projet sur l’« AZERTY modernisée » explique la méthode. D’après le dossier
de presse, l’optimisation est l’œuvre de chercheurs en interaction homme-machine de
l’université Aalto. Des chercheurs d’Inria Lille, du Max Planck Institute for
Informatics et de l’ETH Zurich les ont aidés.

1. **Fixer les lettres et les chiffres.** Les 26 lettres et les chiffres de 0 à 9 sont
   restés à leur emplacement de l’AZERTY. Seuls les caractères spéciaux ont bougé : des
   scénarios en plaçaient jusqu’à 122, contre 46 dans l’ancien AZERTY. Ils disposaient
   de 129 emplacements au plus, répartis entre l’accès direct, Maj, AltGr et AltGr+Maj.
2. **Constituer un grand [corpus](term:corpus).** Il compte plus de cinq milliards de
   caractères. Ceux-ci viennent de textes formels (Wikipédia en français, droit,
   articles de presse), de textes populaires (e-mails, tweets, publications Facebook) et
   de code informatique.
3. **Chronométrer de vraies frappes.** Les participants ont tapé 7 560 suites
   d’emplacements possibles, chacune par au moins trois personnes différentes. Plus de
   630 personnes ont participé par la plateforme CrowdFlower, et environ 270 comme
   volontaires.
4. **Résoudre un programme en nombres entiers.** Le problème a été écrit comme un
   programme linéaire en nombres entiers et résolu avec le solveur commercial Gurobi. Le
   comité s’en est ensuite servi pour explorer des scénarios et des pondérations, avant
   d’ajuster à la main la meilleure solution.

### Quatre critères, dont la familiarité

L’optimiseur équilibrait quatre critères pondérés, que le projet décrit ainsi :

- **La performance** : réduire au minimum le temps de frappe des caractères spéciaux
  fréquents, avant ou après une lettre fixe, comme é puis e.
- **Les associations** : des caractères semblables sont proches les uns des autres, comme
  ( et ).
- **La familiarité** : les caractères spéciaux les plus utilisés restent près de leur
  place dans l’ancien AZERTY, pour que le passage au nouveau soit plus facile{fr: to
  make adaptation easier}.
- **L’ergonomie** : les paires fréquentes doivent être faciles à taper. Le projet note que
  répéter des mouvements extrêmes peut entraîner des troubles musculosquelettiques, et que
  des modificateurs comme AltGr et Maj peuvent favoriser des postures inconfortables du
  poignet.

Le plus frappant est de voir la familiarité devenir un objectif explicite et pondéré. La
plupart des optimiseurs notent une disposition comme si personne n’avait jamais tapé
auparavant. Celui-ci a donné un prix à l’habitude.

## Le bépo, l’autre annexe

L’annexe B de la norme est le [bépo](term:bepo), dans une version optimisée avec des
touches mortes. Le dossier de presse le présente comme destiné à ceux qui acceptent de
réapprendre pour gagner en ergonomie. L’annexe C compare franchement les deux. L’AZERTY
conserve la disposition des lettres de l’AZERTY actuel, à laquelle des risques de
troubles musculo-squelettiques ont été associés{fr: which has been associated with risks
of musculoskeletal disorders}. Le bépo a été conçu pour réduire ces risques, mais il
demande un effort d’adaptation plus important.

Voilà un compromis honnête, inscrit dans une norme nationale. C’est aussi une
affirmation de la norme, et non une conclusion médicale de notre part. En cas de douleur
pendant la frappe, il faut consulter un professionnel de santé ; l’état des
connaissances est présenté dans [Mal au poignet et TMS au clavier](article:typing-ergonomics-and-rsi).

## Ce qui change au clavier

L’AFNOR annonce que 93 % des positions connues restent inchangées. Voici ce qui bouge,
d’après l’implémentation de Linux `fr(afnor)` comparée à l’AZERTY classique `fr(basic)`.
Le dossier de presse signale que Windows n’offre aucun moyen de taper une capitale à
accent aigu comme É
([xkeyboard-config](https://gitlab.freedesktop.org/xkeyboard-config/xkeyboard-config/-/raw/master/symbols/fr)).

| Élément                         | AZERTY classique                          | AZERTY AFNOR                         |
| ------------------------------- | ----------------------------------------- | ------------------------------------ |
| Rangée des chiffres, sans Maj   | `& é " ' ( - è _ ç à ) =`                 | `à é è ê ( ) ‘ ’ « » ' ^`            |
| Chiffres                        | Maj + rangée des chiffres                 | Maj + rangée des chiffres (inchangé) |
| Ponctuation de la rangée du bas | `, ; : !` (le point avec Maj)             | `. , : ;` sans Maj                   |
| ç et ù                          | une touche chacun                         | AltGr + c, AltGr + u                 |
| É et les autres capitales       | pas de capitale à accent aigu sur Windows | AltGr + Maj sur la même touche       |
| @                               | AltGr + à                                 | touche à gauche du 1                 |

La presse donne d’autres détails, comme l’ajout de près de 60 caractères et des « modes
» avec AltGr pour les monnaies, le grec et d’autres caractères européens. La barre
verticale discontinue ¦ est aussi remplacée par |
([Next](https://next.ink/article/67118/claviers-azerty-ameliore-et-bepo-retour-en-detail-sur-norme-volontaire-afnor)).
Cette disposition peut être [essayée dans Ergopti Lab](page:lab-try).

Comme les lettres n’ont pas bougé, leurs mesures sont presque les mêmes dans les deux
AZERTY. Sur notre échantillon de Wikipédia en français :

| Mesure                        | AZERTY classique                                        | AZERTY AFNOR                                                  |
| ----------------------------- | ------------------------------------------------------- | ------------------------------------------------------------- |
| Bigrammes de même doigt (SFB) | {{data:analysis.azerty.sfb.fr_wikipedia_1m}}            | {{data:analysis.azerty_afnor.sfb.fr_wikipedia_1m}}            |
| Appuis sur une touche morte   | {{data:analysis.azerty.dead_key_usage.fr_wikipedia_1m}} | {{data:analysis.azerty_afnor.dead_key_usage.fr_wikipedia_1m}} |
| Maj ou AltGr maintenu         | {{data:analysis.azerty.modifier_usage.fr_wikipedia_1m}} | {{data:analysis.azerty_afnor.modifier_usage.fr_wikipedia_1m}} |
| Note (QWERTY = 100)           | {{data:analysis.azerty.mark.fr_wikipedia_1m}}           | {{data:analysis.azerty_afnor.mark.fr_wikipedia_1m}}           |

Ces chiffres sont ceux de notre analyseur sur notre échantillon, et non ceux de l’AFNOR.
Les sources de la norme ne publient ni taux de bigrammes de même doigt, ni distance pour
la disposition finale. D’autres dispositions se comparent dans [le comparateur d’Ergopti
Lab](page:lab-compare).

## Ce qu’en ont dit les critiques

La norme est volontaire et n’a pas de certification, et le fabricant partenaire, Cherry,
n’a montré qu’un prototype au lancement (Next). La disposition, elle, est maintenant
fournie avec Linux et les versions récentes de Windows 11. Sur LinuxFr, des commentaires
demandent pourquoi elle change des caractères de place au lieu d’en ajouter seulement,
comme le fait la variante Linux `fr-oss`. Casser la compatibilité, écrit l’un d’eux,
doit en valoir la peine. D’autres trouvent que `$` et certains signes de programmation
sont plus difficiles à atteindre, et signalent que l’accent grave simple a été remplacé
par un accent grave combinant
([LinuxFr](https://linuxfr.org/news/la-norme-francaise-de-dispositions-de-clavier-a-ete-publiee)).
Ce sont des avis d’utilisateurs, mais ils montrent le prix de la familiarité : un petit
changement bouscule tout de même des habitudes, et les lettres gardent leurs anciens
défauts.

## Ce qu’il faut retenir

- La NF Z71-300 (2 avril 2019) définit un AZERTY amélioré et le bépo, avec les mêmes
  caractères.
- L’AZERTY a gardé ses lettres et ses chiffres. Seuls les caractères spéciaux ont été
  optimisés, avec un corpus de cinq milliards de caractères, des suites de frappes
  chronométrées et un programme en nombres entiers.
- La familiarité était l’un des quatre critères pondérés, à côté de la vitesse, des
  associations et de l’ergonomie.
- La norme elle-même dit que la disposition des lettres de l’AZERTY est associée à des
  risques musculosquelettiques, et que le bépo demande plus d’effort d’apprentissage.
- Pour écrire en français dès aujourd’hui avec n’importe quelle disposition, l’article
  [Comment taper les accents français au clavier
  ?](article:how-to-type-french-on-a-keyboard) donne les méthodes.

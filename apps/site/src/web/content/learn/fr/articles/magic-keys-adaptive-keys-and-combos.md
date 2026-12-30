---
type: article
slug: magic-keys-adaptive-keys-and-combos
locale: fr
translates: '393aba084df2'
title: Touches magiques, adaptatives et combinaisons contre les SFB
summary: Dans toute disposition, il reste quelques paires tapées d’un même doigt qu’aucun échange de lettres ne supprime. Certains concepteurs les corrigent par la logique du clavier, avec une touche qui change selon la lettre d’avant ou deux touches pressées ensemble. Hands Down, Focal et Ergopti+ comparées, coûts compris.
description: Comment les touches adaptatives de Hands Down, la combinaison TH de Focal et la touche ★ d’Ergopti suppriment les derniers SFB, et à quel prix.
keywords:
  - touche magique clavier
  - touche de répétition clavier
  - touches adaptatives hands down
  - combinaisons de touches qmk
  - supprimer les sfb
  - ergopti touche étoile
---

On a beau déplacer les lettres autant qu’on veut, il reste toujours des
[bigrammes de même doigt](term:same-finger-bigram) (SFB), c’est-à-dire deux touches
de suite pour un seul doigt. Une lettre comme `E` s’associe avec presque tout, et
elle partage forcément son doigt avec une autre. De plus en plus de concepteurs ne
se contentent donc plus d’échanger des lettres. Ils laissent le clavier lui-même
changer ce qu’écrit une touche, selon la lettre tapée juste avant ou quand deux
touches sont pressées ensemble. Cet article présente trois versions de cette idée,
et ce qu’elles coûtent.

## Ce qu’aucun échange de lettres ne corrige

Tout auteur sérieux publie la liste des paires qu’il n’a pas pu supprimer. Celui
d’Ergopti cite `CT` et `PT` en français, `EO` et `OE` en anglais
([toute l’histoire](article:ergopti-known-compromises-in-key-placement)). Celui de Hands
Down, Alan Reiser, impute aux paires de voyelles `AU` et `EO` environ un tiers des bigrammes de même doigt dans la famille Hands Down Neu. S’il les a gardées,
c’est exprès : les défaire ferait perdre de confortables roulements vers l’intérieur
pour un faible gain.

Le compromis est donc bien réel. Déplacer une lettre pour éliminer une paire en
crée une autre ailleurs. La logique du clavier offre une porte de sortie : les
lettres restent où elles sont, et une touche change de rôle dans le seul contexte
où elle gêne.

Il existe pour cela trois grands outils, qui ont chacun leur page dans le
glossaire :

- une [touche de répétition](term:repeat-key) écrit à nouveau le caractère
  précédent ;
- une [touche magique](term:magic-key) écrit quelque chose qui dépend des lettres
  précédentes ;
- une [combinaison](term:combo), ce sont deux touches pressées ensemble qui se
  comportent comme une nouvelle touche.

## Hands Down : touches adaptatives et combinaisons du H

Hands Down est une famille de dispositions anglaises pensées d’abord pour de petits
claviers en deux parties au
[micrologiciel](term:keyboard-firmware) programmable, avec des versions pour les
claviers ordinaires. Reiser précise que ces dispositions « ne cherchent pas à
optimiser une mesure statistique en
particulier »{en: do not try to optimize for any single statistical measure}. Selon
lui, Neu fonctionne très bien seule, sans les fonctions de « clavier intelligent ».
Celles-ci viennent en plus, pour qui le souhaite.

Les **touches adaptatives** changent la deuxième touche d’une paire rare pour
obtenir une paire fréquente. Sur Neu, `A` et `U` partagent un doigt, alors que `H`
est sous un autre doigt de la même main. Or `AH` est rare en anglais, où `H` suit
peu souvent une voyelle. Quand `A` puis `H` sont tapés en roulement, le clavier
envoie donc `AU` : le bigramme de même doigt disparaît, au profit d’un roulement
confortable. La règle ne marche que parce que la paire sacrifiée est bien plus rare
que celle qu’elle produit.

Les **combinaisons du H** vont plus loin : `TH`, `SH`, `CH`, `WH`, `GH` et `PH` se
tapent chacun en pressant deux touches à la fois. D’après Reiser, elles suppriment
environ 80 % des appuis sur `H` de l’auriculaire droit, le point faible de Neu, dont
`HE`, `HI` et `THE` étaient le « talon d’Achille ». La même page donne aussi des
combinaisons pour annuler, couper, copier et coller.

Pour le français, la page Polyglot propose des combinaisons sur la rangée de
repos. Avec elles, `IE` donne `é`, `EO` donne `è`, `IO` donne `ê`, `OA` donne `à` et
`SN` donne `ç`. C’est une réponse de plus au problème des accents, à côté des touches mortes et
des accents en accès direct
([ce qu’il faut au français](article:what-french-needs-from-a-layout)).

## Focal : une combinaison pour un bigramme

Focal est une disposition anglaise de 30 touches publiée par l’utilisateur GitHub
Keyhabit. Son README est court, mais il fait une suggestion pour le micrologiciel, afin
d’avoir plus de roulements vers l’intérieur. On peut soit inverser le bigramme `TH`
(taper `HT` donne `TH`, et réciproquement), soit ajouter une combinaison `HG` ou `MD`
qui écrit `TH`. Le même README reconnaît les paires de même doigt `FY`, `CY`
et `WY`, et les dit faciles à taper avec un autre doigt.

La leçon est modeste, mais utile : une seule règle peut corriger la paire gênante
la plus fréquente, sans toucher à aucune autre touche.

## Ergopti+ : la touche ★ et la virgule

[Ergopti](page:ergopti) seule est une disposition normale, que tout système
d’exploitation peut installer. Ergopti+ en est la version étendue, que fait
fonctionner l’application [Ergoptia](page:ergoptia). Sa touche ★ est là où Ergopti
seule a le `J`.

La touche ★ a deux rôles, et le choix se fait pendant la frappe :

1. Si les lettres qui précèdent forment une abréviation connue, ★ la développe,
   comme un [hotstring](article:what-is-a-hotstring).
2. Sinon, ★ écrit à nouveau la lettre précédente. Une lettre double, comme le `ll`
   de « belle », occupe alors deux doigts différents.

Pour la plupart des analyseurs, une lettre double n’est pas un bigramme de même
doigt, mais une [répétition de la même touche](term:same-key-repeat). Le même doigt
appuie pourtant bien deux fois de suite, et la touche ★ répartit cet effort.
L’auteur a mis ★ dans la colonne du `U` à dessein, car une consonne double est rarement
suivie d’un `U`. La touche de répétition ne crée ainsi presque aucune nouvelle paire de
même doigt.

La virgule fait un travail comparable pour les paires qui restent. Le site
d’Ergoptia la décrit comme une « super touche morte » qui neutralise les derniers
bigrammes de même doigt, les touches `É`, `È` et `Ê` s’en chargeant côté gauche. Des
règles sur la virgule servent aussi aux lettres rares : `,` puis une voyelle écrit
par exemple un `j`. D’après l’auteur, l’idée de la touche de répétition vient de
dispositions anglophones. Celle de réécrire avec AutoHotkey des combinaisons de
touches voisines vient de la disposition Boo. C’est ainsi qu’Ergopti+ obtient
`CH`, `WH` et `OW`/`WO` en roulement.

Sur notre [corpus](term:corpus) tiré de Wikipédia en français, nous mesurons
{{data:analysis.ergopti.sfb.fr_wikipedia_1m}} de SFB pour Ergopti seule et
{{data:analysis.ergopti_plus.sfb.fr_wikipedia_1m}} pour Ergopti+. Sur Wikipédia en
anglais, ce sont {{data:analysis.ergopti.sfb.en_wikipedia_1m}} et
{{data:analysis.ergopti_plus.sfb.en_wikipedia_1m}}. Ces chiffres ne lisent que la place
des touches. Ni les répétitions de ★ ni les règles de la virgule n’y sont comptées : ils
ne montrent donc pas tout ce qu’Ergopti+ supprime. L’article [Ce qu’ajoute
Ergopti+](article:what-ergopti-plus-adds) entre dans le détail.

## Ce que coûtent ces astuces

Rien de tout cela n’est gratuit : chaque outil déplace une partie du travail des
doigts vers la mémoire et vers un logiciel.

- **Un logiciel ou un micrologiciel.** Les touches adaptatives et les combinaisons
  demandent un clavier équipé de QMK, de ZMK ou d’un micrologiciel semblable. Reiser
  y voit des fonctions de « clavier intelligent », qui ne font pas strictement partie
  de Hands Down, même si ses dispositions ont été conçues en y pensant. Ergopti+ a
  besoin de l’application Ergoptia sur l’ordinateur. Un simple fichier de
  disposition ne peut contenir aucune de ces règles.
- **Une question de temps.** Une combinaison doit distinguer « deux touches
  ensemble » de « deux touches à la suite »{fr: two keys in a row}. QMK, par exemple,
  attend par défaut la deuxième touche d’une combinaison pendant 50 ms. Tant que ce
  délai n’est pas réglé, un roulement rapide sur ces touches peut déclencher la
  combinaison par erreur.
- **De l’apprentissage.** Il faut se souvenir que `A` puis `H` donne `AU`, ou que la
  virgule a un effet spécial devant une voyelle. Le bénéfice ne vient qu’une fois les
  règles devenues automatiques.
- **Un changement d’ordinateur.** Sur une machine qui n’a ni ce micrologiciel ni
  cette application, les règles disparaissent. La disposition de base doit donc
  rester utilisable seule, et c’est pourquoi Hands Down et Ergopti fonctionnent
  toutes deux sans elles.

## Ce qu’un analyseur peut compter

La plupart des [analyseurs de disposition](term:layout-analyzer) lisent une
correspondance fixe entre touches et caractères. Ils ne voient donc ni une touche
dont le résultat dépend du contexte, ni une paire de Maj hors norme. Reiser l’écrit
sans détour. « Les analyseurs ne savent pas gérer les fonctions avancées comme les
modificateurs sur la rangée de repos, les combinaisons et les touches
adaptatives »{en: The analyzers can't handle advanced features like home row mods, combos, and adaptive keys.}.
Ses chiffres de même doigt sont approchés, précise-t-il, car l’outil d’analyse de
Colemak-DH ne sait pas traiter ses associations de Maj hors norme. Pour les estimer, il
a combiné plusieurs passages
([comment lire de tels chiffres](article:reading-a-layout-readme-critically)).

L’analyseur d’Ergopti, lui, représente maintenant directement les touches de
répétition et les touches magiques. Une disposition peut déclarer une touche de
répétition (qui réécrit le dernier caractère, ou celui d’avant) et des tables
magiques. Celles-ci sont faites de règles de la forme « après ce texte, cette touche écrit
cela »{fr: after this text, this key types that}. Les règles remontent au plus deux
caractères en arrière, car les tables de
[bigrammes et de trigrammes](term:n-gram) d’un corpus n’en disent pas plus. Pour
chaque paire, l’analyseur choisit ensuite si la touche qui dépend du contexte est la
meilleure façon de la taper. L’appui sur une touche magique ou de répétition compte
comme les autres, et entre donc dans le [SFB](article:how-we-measure-sfb), les
roulements et les cartes de chaleur. Une mesure, donnée pour information, indique la
part des caractères tapés avec ces touches.

Les combinaisons, dont les touches sont pressées au même instant, sont un cas à
part, et cet article ne prétend pas que l’analyseur les mesure. Si la note d’une
disposition repose sur elles, ses chiffres se lisent en gardant cela en tête.

## Ce qu’il faut retenir

- En changeant ce qu’écrit une touche dans un contexte précis, la logique du clavier
  supprime des paires de même doigt qu’aucun échange de lettres n’élimine.
- Hands Down utilise des touches adaptatives et des combinaisons du H, et Focal suggère
  une combinaison pour `TH`. Ergopti+ a une touche ★ qui répète et développe, et une
  virgule dotée de règles.
- Le prix se paie en logiciel, en délais, en mémoire et en dépendance à une machine.
  La disposition de base devrait rester bonne sans ces astuces.
- Mieux vaut comparer séparément les dispositions avec et sans ces fonctions. Les deux
  versions d’Ergopti s’essaient dans le [Lab](page:lab-compare).

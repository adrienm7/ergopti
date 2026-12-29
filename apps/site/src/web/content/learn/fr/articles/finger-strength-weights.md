---
type: article
slug: finger-strength-weights
locale: fr
translates: '7d66837adbe6'
title: 'La force des doigts : les mains de qui dans le modèle ?'
summary: Beaucoup de notes pondèrent chaque doigt selon sa force ou sa vitesse, et ces poids viennent des mains de quelqu’un. Ceux de Semimak venaient de son auteur, et beaucoup ont ensuite peiné sur l’annulaire. Workman, BEAKL et Ergopti procèdent autrement, et les cibles se règlent dans Ergopti Lab.
description: Comment Semimak, Workman, BEAKL et Ergopti pondèrent les doigts, ce qui arrive quand les poids viennent d’une seule personne, et comment régler ses cibles.
keywords:
  - force des doigts clavier
  - disposition de clavier auriculaire
  - charge idéale des doigts au clavier
  - semimak annulaire
  - soulager l’auriculaire au clavier
  - quel doigt est le plus rapide au clavier
---

L’index est plus fort et plus rapide que l’auriculaire. Presque toutes les notes
de dispositions en tiennent compte, en donnant à chaque doigt un poids ou une
part visée du travail. Mais il faut bien que quelqu’un choisisse ces nombres, et
ils viennent de vraies mains, souvent celles du créateur. Cet article présente
quatre façons de pondérer les doigts, un bilan sans complaisance, et ce qui peut
se régler dans Ergopti Lab.

## Pourquoi donner un poids aux doigts ? {#pourquoi-donner-un-poids-aux-doigts}

La [charge d’un doigt](term:finger-load) est la part des frappes qu’il assure.
Si tous les doigts travaillaient autant, les auriculaires en feraient autant que
les index, ce que presque personne ne trouve confortable. Les analyseurs font
donc l’une de ces deux choses :

- **donner un coût à chaque doigt**, pour qu’un appui ou un enchaînement sur un
  même doigt compte davantage quand ce doigt est faible ;
- **donner à chaque doigt une part visée**, et mesurer à quelle distance la
  disposition s’en trouve. Cet écart est le [déséquilibre des
  doigts](term:finger-imbalance).

Dans les deux cas, c’est une partie d’un [modèle d’effort](term:effort-model),
et elle repose sur des nombres que quelqu’un a choisis.

## D’où viennent les poids de Semimak ? {#semimak-des-poids-mesures-sur-une-seule-personne}

Semimak est une disposition anglaise publiée en juillet 2021 par semi (semilin),
qui l’a conçue avec son propre analyseur, genkey. Le billet de sortie présente
Semimak comme « la pionnière du DSFB et de la pondération par la dextérité des
doigts »{en: the pioneer of DSFB and weighted finger dexterity}. Le DSFB désigne
le skipgramme de même doigt : deux touches tapées par le même doigt, avec une
autre touche entre elles.

Ces poids étaient mesurés, pas devinés. Pour les obtenir, semi a utilisé « un script tout simple écrit par NotGate pour tester à quelle vitesse je peux bouger chacun de
mes doigts »{en: a basic script that NotGate wrote to test how quickly I can
move each of my fingers}. Pour le majeur, par exemple, il s’agissait de taper
`eded` en boucle sur QWERTY et de relever le nombre de touches par seconde. Ces
vitesses ont ensuite pondéré les mouvements de chaque doigt dans la note.

Le fichier de configuration de genkey contient encore une ligne de
dextérité par doigt, en touches par seconde. De l’auriculaire à l’index, on y lit
`1.5, 3.6, 4.8, 5.5`, avec les mêmes valeurs en miroir pour l’autre main. Ce
sont les valeurs par défaut actuelles de l’outil, pas forcément les réglages
exacts de 2021.

### Le bilan

Trois mois plus tard, semi a publié un bilan sans détour. Les annulaires étaient
« le plus gros problème que les gens ont eu avec la disposition dans son
ensemble »{en: the biggest issue people had with the layout overall}. Les
colonnes `lr'` et `oa.` de Semimak « vont causer beaucoup de
mouvement »{en: will cause a lot of movement}, et beaucoup ont eu du mal. La
conclusion de semi : « Je crois maintenant que j’ai simplement la chance d’avoir des
annulaires plus agiles que la moyenne »{en: I now believe that I am simply
lucky to have more dexterous ring fingers than average.}. C’était, de son propre
aveu, « ma plus grosse négligence »{en: my biggest oversight}.

Un an plus tard, le dernier bilan est allé plus loin. Semimak était « modelée de
près sur la dextérité de mes propres doigts »{en: closely modeled around my
personal finger dexterity}, et le tournoi d’apprentissage a peut-être laissé
croire que c’était la « meilleure disposition ». La phrase de conclusion résume
à elle seule tout le sujet :

> « Ce qui compte, ce n’est pas à quel point la disposition convient aux mesures,
> c’est à quel point les mesures conviennent à la personne. »{en: What matters is
> not how well the layout fits the metrics, it's how well the metrics fit you.}

La méthode était bonne, puisqu’elle mesurait de vrais doigts. Mais l’échantillon
se réduisait à une personne.

## Comment Workman juge-t-elle chaque doigt ? {#workman-des-regles-sur-la-forme-des-doigts}

Workman, publiée par OJ Bucao en 2010, ne s’appuie pas sur des vitesses
mesurées. Elle décrit chaque doigt avec des mots :

| Doigt       | Profil d’après Workman |
| ----------- | ---------------------- |
| Index       | très fort, court       |
| Majeur      | fort, très long        |
| Annulaire   | faible, long           |
| Auriculaire | faible, court          |

De ce tableau découlent des règles. Les touches les plus fréquentes vont sous
les doigts les plus forts. Si un doigt doit monter ou descendre, les longs vont
vers le haut et les courts se replient vers le bas. Enfin, il faut soulager
l’auriculaire droit. Bucao le décrit comme « l’un des plus faibles »{en: one of
the weakest} et pourtant « l’un des plus utilisés »{en: one of the most used}
sur les dispositions courantes. Workman donne aussi à chaque touche une valeur
de 1 à 5, mais ne publie ces valeurs que sous forme d’images.

Ces règles décrivent une main moyenne, et non celle d’une personne en
particulier. Elles en sont plus faciles à partager, mais plus difficiles à
vérifier.

## Pourquoi BEAKL laisse-t-elle les auriculaires presque au repos ? {#beakl-des-auriculaires-presque-au-repos}

BEAKL est une série de dispositions commencée en 2016 par Xay Voong, et c’est
elle qui va le plus loin contre l’auriculaire. D’après le wiki de Deskthority,
un site de dactylographie rapide montrait la vitesse de chaque doigt, et
l’auriculaire y était lent même sur sa touche de repos. La théorie de BEAKL juge
donc l’auriculaire au repos « extrêmement lent, faible et
inconfortable »{en: extremely slow, weak, and uncomfortable}, et fixe des
limites strictes :

- chaque colonne d’auriculaire et chaque colonne intérieure d’index ne reçoit
  pas plus de 5 % des frappes ;
- les deux auriculaires réunis ne font pas plus de 10 % du travail ;
- les lettres courantes vont dans un « bloc de repos » de 9 touches, sous
  l’annulaire, le majeur et l’index.

Sa grille d’effort, qui donne un coût à chaque touche, a été revue plusieurs
fois. Le wiki en garde l’historique, où chaque version creuse un peu plus
l’écart entre le bloc de repos et l’auriculaire. Ces quelques coûts pèsent lourd
dans une disposition, et l’historique de la grille montre combien ils ont été
discutés.

## Que demandent d’autres concepteurs aux auriculaires et aux annulaires ? {#deux-autres-avis-sur-les-auriculaires-et-les-annulaires}

Ces poids prennent aussi la forme de simples règles de conception dans les
README :

- **Canary** limite le travail de l’auriculaire sur les rangées du haut et du
  bas. Son README en donne la raison : ce doigt « a des longueurs très variables
  d’une personne à l’autre »{en: grows in a wide range of lengths across the
  population}.
- **Gallium** accepte un peu plus de travail pour l’auriculaire et l’annulaire,
  comme « un mal nécessaire »{en: a necessary evil}. Son créateur appelle
  toutefois à la prudence les personnes « qui ont des problèmes chroniques à
  l’auriculaire et à l’annulaire »{en: who have chronic issues with their pinky
  and ring fingers}, et les oriente vers Colemak.

Halmak fournit un contre-exemple : son code calcule bien une « régularité » des
doigts, avec des poids de force allant de l’auriculaire à l’index, mais son
classement ne s’en sert pas. Les poids sont dans le fichier et ne jouent aucun
rôle dans le résultat.

## Comment Ergopti pondère-t-elle les doigts ? {#ergopti-une-cible-reglable}

L’analyseur d’Ergopti emploie les deux sortes de poids, et les montre toutes les
deux.

**Une charge visée.** Chaque doigt a une part idéale des frappes, pouces mis à
part. La mesure `finger_imbalance` est la moitié de la somme des écarts entre la
part réelle de chaque doigt et sa part idéale. Les cibles par défaut se trouvent
dans le fichier de modèle de l’analyseur. Voici comment se répartit la charge
d’Ergopti sur l’échantillon de Wikipédia en français :

| Doigt       | Gauche                                                   | Droite                                                   |
| ----------- | -------------------------------------------------------- | -------------------------------------------------------- |
| Auriculaire | {{data:analysis.ergopti.finger_load_lp.fr_wikipedia_1m}} | {{data:analysis.ergopti.finger_load_rp.fr_wikipedia_1m}} |
| Annulaire   | {{data:analysis.ergopti.finger_load_lr.fr_wikipedia_1m}} | {{data:analysis.ergopti.finger_load_rr.fr_wikipedia_1m}} |
| Majeur      | {{data:analysis.ergopti.finger_load_lm.fr_wikipedia_1m}} | {{data:analysis.ergopti.finger_load_rm.fr_wikipedia_1m}} |
| Index       | {{data:analysis.ergopti.finger_load_li.fr_wikipedia_1m}} | {{data:analysis.ergopti.finger_load_ri.fr_wikipedia_1m}} |

Sur ce corpus, le déséquilibre des doigts d’Ergopti est de
{{data:analysis.ergopti.finger_imbalance.fr_wikipedia_1m}}.

Les valeurs par défaut suivent une règle fixée par le mainteneur : chaque main
fait la moitié du travail, et chaque auriculaire reste sous 8 %. De l’index au
majeur, à l’annulaire puis à l’auriculaire, chaque doigt travaille au moins
autant que le suivant. Des valeurs par défaut qui enfreignent cette
règle sont refusées à la construction du projet.

**Un coût par doigt pour les enchaînements.** Quand un doigt tape deux touches
de suite, son trajet est multiplié par un facteur :
{{data:analysis.model.same_finger_factor.pinky}} pour l’auriculaire,
{{data:analysis.model.same_finger_factor.ring}} pour l’annulaire,
{{data:analysis.model.same_finger_factor.middle}} pour le majeur et
{{data:analysis.model.same_finger_factor.index}} pour l’index. Ces facteurs
viennent de l’optimiseur de Cyanophage. L’article sur [la note d’une disposition
dans Ergopti](article:how-ergopti-scores-a-layout) montre comment ils entrent dans
la note.

::demo{name="finger-load-heatmap"}

**Les mains de chacun, pas les nôtres.** C’est à cause de leçons comme celle de
Semimak que ces nombres sont des réglages, et non des constantes. Dans le
[comparateur](page:lab-compare), la charge idéale des doigts se modifie sous les
poids. Il y a huit cibles à régler, et la page refait l’analyse dès que leur
somme atteint 100 %. Le moteur conserve l’ordre décroissant de l’index à
l’auriculaire, mais la part de chaque main et la cible des auriculaires sont
libres. Un profil de doigté peut aussi changer le doigt qui tape chaque touche
et l’endroit où chaque doigt se repose. L’[optimiseur](page:lab-optimise) note
avec les mêmes réglages : une disposition cherchée avec des cibles personnelles
leur est donc adaptée.

Le moteur ne sait pas encore ajuster un coût à la vitesse mesurée d’une personne
pour chaque paire de touches. Le script de Semimak, lui, le faisait pour chaque
doigt. Ce point reste ouvert dans nos notes de recherche. L’article sur [les
préférences mesurées d’Engram](article:engram-measured-preferences) présente une
autre façon de faire entrer de vraies personnes dans le modèle.

## Alors, les mains de qui dans le modèle ? {#ce-qu-il-faut-retenir}

1. **Tout poids donné à un doigt est un choix.** Il faut se demander d’où il
   vient : d’une seule personne, d’une règle empirique ou d’un test sur beaucoup
   de monde.
2. **Les mains d’une seule personne font un modèle risqué.** L’auteur de Semimak
   le dit ouvertement, et les colonnes de l’annulaire en sont la preuve.
3. **Les auriculaires ont les règles les plus strictes.** Workman, BEAKL, Canary
   et Gallium leur réservent tous un traitement à part, chacun à sa façon.
4. **Les poids gagnent à être personnels.** Avec un annulaire ou un auriculaire
   plus fort ou plus faible que d’ordinaire, mieux vaut changer les cibles avant
   de se fier à un classement.

Si un doigt fait mal pendant la frappe, les poids d’une disposition ne sont pas
la réponse : il faut consulter un professionnel de santé. L’article sur
[l’ergonomie de la frappe et les TMS](article:typing-ergonomics-and-rsi) résume
ce que disent les sources médicales.

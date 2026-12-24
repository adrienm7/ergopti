---
type: article
slug: what-is-a-hotstring
locale: fr
translates: '85380fb64322'
title: Remplacement de texte au clavier, qu’est-ce qu’un hotstring ?
summary: Un hotstring est une abréviation qu’un programme remplace par un texte plus long. Taper « rdv » fait apparaître « rendez-vous ». C’est autant de frappes et de fautes en moins, mais le programme voit passer tout ce qui est tapé.
description: 'Remplacement de texte et abréviations : caractère déclencheur, majuscules, autocorrection, extraits, outils de Windows et de macOS, vie privée.'
keywords:
  - qu’est-ce qu’un hotstring
  - hotstring définition
  - développer des abréviations
  - logiciel d’abréviations clavier
  - remplacement de texte automatique
  - hotstring autohotkey
  - espanso en français
  - remplacement de texte mac
  - remplacement de texte windows
  - alternative à textexpander
  - modèles de texte avec date
  - correction automatique pendant la frappe
---

Une adresse e-mail, une formule de politesse, une signature, un mot sur lequel
on trébuche à chaque fois : les mêmes choses reviennent tous les jours sous les
doigts. Avec un hotstring, quelques lettres suffisent pour les écrire en entier.
Cet article explique comment cela fonctionne, en quoi un hotstring diffère du
remplacement de texte intégré au système, quels outils en proposent et à quoi il
faut faire attention.

## Que fait un hotstring ?

Un [hotstring](term:hotstring) est une règle simple : quand telle suite de
caractères est tapée, tel texte la remplace. La partie courte est
l’[abréviation](term:abbreviation), que certains outils appellent le
déclencheur ; la partie longue est le texte développé. Le nom vient
d’[AutoHotkey](term:autohotkey), où un « hotkey » réagit à une touche et un
« hotstring » à une suite de caractères.

Derrière, un programme tourne en arrière-plan et suit la frappe. Dès que les
derniers caractères forment une abréviation connue, il les efface à coups de
Retour arrière et tape le texte complet à la place. L’application ouverte n’y
voit que du feu : pour elle, tout a été tapé au clavier.

Cette technique s’appelle le [développement d’abréviations](term:text-expansion),
et les outils qui la pratiquent, des logiciels d’abréviations
(<span lang="en">text expanders</span> en anglais).

::demo{name="hotstring-demo"}

## Comment un hotstring se déclenche-t-il ?

Il existe deux grandes façons de faire.

### Après un caractère déclencheur

La plupart des hotstrings attendent un
[caractère déclencheur](term:trigger-character), aussi appelé caractère de fin.
C’est une espace, un signe de ponctuation ou Entrée, bref, ce qui montre que le mot est
terminé. Taper `rdv` puis une espace fait apparaître « rendez-vous ». Dans
AutoHotkey, ces caractères sont au départ `-()[]{}':;"/\,.?!`, ainsi que Entrée,
Espace et Tab.

Attendre la fin du mot évite bien des accidents. Sans cette précaution, un
hotstring `cad` pour « c’est-à-dire » se déclencherait au beau milieu de
« cadeau » ou de « décade ».

### Tout de suite

Un hotstring immédiat se déclenche dès que le dernier caractère de l’abréviation
est tapé. C’est le rôle de l’option `*` d’AutoHotkey, dont voici la documentation.
« Il n’est pas nécessaire de taper un caractère de fin (Espace, un point ou Entrée, par exemple)
pour déclencher le hotstring »{en: An ending character (e.g. Space, ., or Enter)
is not required to trigger the hotstring.}. C’est rapide, mais il faut une
abréviation qui ne vienne jamais par hasard sous les doigts. C’est pourquoi
beaucoup commencent par un caractère rare, comme `;sig` ou `:date`.

### Dans un mot, ou seulement sur un mot entier ?

Reste à savoir si un hotstring peut se déclencher au milieu d’un mot. Avec
l’option `?` d’AutoHotkey, il le fait « même à l’intérieur d’un autre
mot »{en: even when it is inside another word}. L’option `word: true` d’Espanso
fait l’inverse et ne remplace que les mots isolés. Une règle qui corrige `ther`
en <span lang="en">there</span> laisse ainsi tranquille le mot anglais
<span lang="en">other</span>.

## Que deviennent les majuscules ?

Un bon outil suit la façon dont l’abréviation a été tapée. AutoHotkey le fait
d’origine : une abréviation en majuscules donne un texte en majuscules. Dans
Espanso, c’est l’option `propagate_case: true` qui s’en charge : `Alh` devient
<span lang="en">Although</span>, et `ALH` devient
<span lang="en">ALTHOUGH</span>. À l’inverse, l’option `C` d’AutoHotkey impose la
casse exacte, ce qui est utile pour une abréviation qui n’a de sens que sous une
seule forme.

## L’autocorrection est-elle une sorte de hotstring ?

Souvent, oui. L’[autocorrection](term:autocorrection) remplace une faute de
frappe par le bon mot : `dnas` devient « dans ». Une liste de fautes courantes
n’est donc rien d’autre qu’une liste de hotstrings, dont le texte développé est
le mot bien écrit. En général, ces règles attendent la fin du mot, pour ne pas
corriger un mot qui commence seulement comme la faute.

Les correcteurs des téléphones et des traitements de texte vont plus loin, car
ils devinent le mot à partir d’un dictionnaire et du contexte. Une liste de
hotstrings est plus simple, mais sans surprise : elle ne corrige que ce qu’elle
contient, et toujours de la même façon.

## Qu’est-ce qu’un extrait ?

Un [extrait](term:snippet) (<span lang="en">snippet</span> en anglais) est un
morceau de texte enregistré, souvent long, que l’on insère avec une abréviation
ou en le cherchant dans une liste. Beaucoup d’outils permettent d’y glisser des
**variables**, qui prennent leur valeur au moment de la frappe :

- la date ou l’heure ;
- le contenu du presse-papiers ;
- l’endroit où le curseur se place ensuite (Espanso le note `$|$`) ;
- un petit formulaire qui demande un nom ou un choix avant d’écrire le texte.

La documentation d’Espanso cite par exemple les types `date`, `shell`, `script`,
`echo` et `form`, et TextExpander parle de « champs à
remplir »{en: fill-in-the-blank fields}. Grâce à ces variables, un texte figé
devient un modèle.

## Windows et macOS ont-ils un remplacement de texte ?

**macOS** en a une version intégrée, les remplacements de texte. D’après le guide
d’Apple, ils se trouvent dans Réglages Système, sous Clavier, puis Remplacements
de texte. Il suffit d’y saisir le texte à remplacer (Apple prend l’exemple de
`teh`) et celui qui doit apparaître. Ces remplacements « ne sont pas disponibles
dans toutes les apps »{en: aren't available in all apps}, prévient Apple. Dans
celles qui les acceptent, ils s’activent par le menu Édition, Substitutions,
Remplacement de texte. Ils peuvent aussi rester à jour d’un appareil Apple à
l’autre.

**Windows** n’a rien d’équivalent pour tout le système, mais certaines
applications ont leur propre liste. C’est le cas de Microsoft Word, dont la
correction automatique a une case « Remplacer » et une case « Par ». D’après
Microsoft, cette liste sert à tous les programmes Office qui ont la correction
automatique. Partout ailleurs, il faut installer un logiciel d’abréviations.

Sur **Linux**, les environnements de bureau n’en proposent généralement pas non
plus, et l’on installe un outil comme Espanso.

Le remplacement intégré a pour lui d’être simple et sûr. En revanche, il ne gère
que des textes figés et ne fonctionne que dans les applications qui l’acceptent.
Il laisse aussi peu de choix sur le déclenchement et les majuscules.

## Quel logiciel d’abréviations sur Windows, Mac ou Linux ?

- [AutoHotkey](term:autohotkey) (Windows, gratuit et libre) est un langage de
  script où un hotstring tient en une ligne, comme `::rdv::rendez-vous`. Des
  options permettent de le déclencher tout de suite (`*`) ou à l’intérieur d’un
  mot (`?`), de respecter la casse (`C`) ou de ne pas effacer l’abréviation (`B0`).
  D’autres évitent d’écrire le caractère de fin (`O`) ou permettent de lancer du code au lieu d’écrire
  un texte (`X`).
- [Espanso](https://espanso.org/docs/get-started/) est gratuit et libre, et sa
  documentation explique comment l’installer sur Windows, macOS et Linux. Ses
  règles sont écrites dans de simples fichiers texte.
- [TextExpander](https://textexpander.com/) est une application commerciale pour
  Mac, Windows, Chrome, iPhone et iPad, avec une offre gratuite et des formules
  payantes. Elle s’adresse surtout aux équipes qui partagent leurs extraits.
- [Hammerspoon](term:hammerspoon) sert à automatiser macOS avec des scripts en
  Lua. Les programmes construits dessus, comme Ergoptia, peuvent suivre les
  touches et développer du texte.
- Les remplacements de texte de macOS et la correction automatique de Word,
  présentés plus haut, suffisent pour les cas simples, sans rien installer.

Tout dépend donc du besoin. Pour quelques phrases toutes faites, les outils
intégrés font l’affaire. Un logiciel d’abréviations devient intéressant pour
retrouver ses corrections et ses extraits dans toutes les applications, et
AutoHotkey ou Hammerspoon pour écrire de vrais scripts.

## Un logiciel d’abréviations respecte-t-il la vie privée ?

Pour repérer une abréviation, le logiciel doit voir passer toutes les touches,
exactement comme le ferait un enregistreur de frappe espion. Mieux vaut donc se
poser quelques questions avant d’en installer un :

- **Est-ce que tout reste sur l’ordinateur ?** Un outil qui garde les règles et
  les frappes sur place expose moins qu’un outil qui les synchronise avec un
  serveur.
- **Les champs de mot de passe sont-ils ignorés ?** Sur macOS, le système les
  protège avec un mode de saisie sécurisée. C’est pour cette raison, explique la
  documentation d’Espanso, qu’aucune abréviation n’y est développée.
- **Le code est-il ouvert ?** Si le logiciel est libre, n’importe qui peut
  vérifier ce qu’il fait des frappes.
- **Où sont enregistrés les extraits ?** Un fichier synchronisé ou partagé n’est
  pas un endroit pour un mot de passe ou des coordonnées bancaires.

## Pourquoi un hotstring ne se déclenche-t-il pas ?

Un logiciel d’abréviations ne connaît que les frappes qu’il a vues passer, et il
lui arrive de perdre le fil.

- **Un clic ou un déplacement du curseur est passé par là.** AutoHotkey repart de
  zéro après un clic, ou quand on change de fenêtre. TextExpander précise lui
  aussi qu’un clic ou les flèches empêchent une abréviation de se développer.
- **La saisie sécurisée est restée active (macOS).** D’après la documentation
  d’Espanso, ce mode reste parfois allumé à tort, le plus souvent à cause d’un
  gestionnaire de mots de passe ouvert en arrière-plan. Le fermer puis le rouvrir
  est une des solutions.

## Pourquoi le texte obtenu est-il abîmé ?

Pour écrire le texte, un programme peut simuler des touches ou passer par le
presse-papiers. Espanso sait faire les deux et choisit tout seul, en préférant au
départ le presse-papiers pour les longs textes. Aucune des deux méthodes n’est
parfaite : si le texte arrive déformé ou incomplet dans une application, l’autre
donnera peut-être un meilleur résultat. Avec Espanso, appuyer sur Retour arrière
juste après un remplacement permet aussi de l’annuler, mais pas sur tous les
systèmes.

## Que font les hotstrings d’Ergoptia ?

[Ergoptia](page:ergoptia) est l’application gratuite qui accompagne la
disposition [Ergopti](term:ergopti). Son moteur de hotstrings fonctionne sur
Windows (avec AutoHotkey), sur macOS (avec Hammerspoon) et sur Linux {{data:platforms.ergoptia.linux.badge}},
quelle que soit la disposition de clavier. Elle est livrée avec
{{data:hotstrings.ergoptia.count}} hotstrings prêts à l’emploi, rangés en
familles qui s’activent ou se coupent depuis le menu :

- **L’autocorrection** met les apostrophes courbes, les majuscules des noms de
  marque et les accents oubliés, avec des listes propres au français et à
  l’anglais.
- **La touche magique ★** termine une abréviation : `gh★` donne « GitHub ». Comme
  ★ n’apparaît jamais dans un texte normal, rien ne peut se déclencher par
  accident. Et si aucune abréviation ne correspond, ★ répète la lettre
  précédente : elle devient une [touche de répétition](term:repeat-key). Ergopti
  a une touche pour ★ ; avec une autre disposition, le caractère se choisit dans
  les réglages. Le glossaire consacre une page à la
  [touche magique](term:magic-key).
- **Les hotstrings d’Ergopti** tiennent compte de la place des touches de cette
  disposition et remplacent des mouvements pénibles par des mouvements
  confortables.

Une règle peut se limiter aux mots entiers, tenir compte de la casse ou se
déclencher sans caractère de fin. Pour que le résultat suive la frappe, le moteur
prépare chaque abréviation en minuscules, avec une majuscule et tout en
majuscules. Le choix des caractères de fin est libre, lui aussi.

Un éditeur permet d’ajouter ses propres hotstrings, enregistrés dans un simple
fichier TOML. Ils peuvent faire bien plus qu’écrire un texte figé :

- **Les modèles** insèrent le presse-papiers, le texte sélectionné, l’adresse de
  la page, un compteur, un choix au hasard ou une date décalée. Ainsi, `{date:+7d}`
  donne la date qu’il sera dans une semaine. Une entrée devient un modèle quand
  elle contient `template = true` ; les autres sont écrites telles quelles.
- **Les hotstrings dynamiques** calculent leur valeur au moment où ils se
  déclenchent. C’est ainsi qu’ils donnent la date du jour, ou le numéro de
  téléphone et l’adresse enregistrés dans la fenêtre des informations
  personnelles.
- **Les hotstrings programmables** lancent du code AutoHotkey ou Lua personnel.
  Ils sont désactivés par défaut, car lancer du code engage davantage qu’écrire un
  texte.

Tout est calculé et enregistré sur l’ordinateur, et les champs sécurisés ne sont
jamais lus. La [page des abréviations d’Ergoptia](page:ergoptia-hotstrings)
présente les familles et l’éditeur.

## Comment choisir de bonnes abréviations ?

- **Une bonne abréviation ne se tape jamais par hasard.** Pour cela, on peut
  retirer les voyelles (`bjr`), ajouter un caractère rare (`;adr`) ou terminer par
  un signe comme ★.
- **Une logique commune aide à les retenir.** Si `;em` donne l’adresse e-mail,
  `;tel` peut donner le numéro de téléphone, ce qui se retient mieux qu’une série
  de codes au hasard.
- **Mieux vaut commencer petit**, avec les textes qui reviennent vraiment souvent.
  Une longue liste dont on ne se souvient pas ne fait rien gagner.
- **Deux abréviations ne doivent pas se gêner.** Si l’une est le début de l’autre,
  il faut que l’outil attende un caractère de fin.
- **Les habitudes de frappe donnent des idées.** Certains outils, dont Ergoptia,
  comptent les mots et les phrases les plus tapés : c’est là qu’un hotstring est
  le plus utile.

## Que faut-il retenir ?

- Un hotstring remplace une courte abréviation par un texte plus long, pendant la
  frappe.
- Il se déclenche après un caractère de fin, comme une espace, ou tout de suite
  quand l’abréviation ne peut pas prêter à confusion.
- Un bon outil suit les majuscules et sait ne pas intervenir au milieu d’un mot.
- L’autocorrection est une liste de hotstrings pour les fautes de frappe ; les
  extraits y ajoutent des variables, comme la date ou le presse-papiers.
- macOS a ses propres remplacements de texte. Sur Windows, il faut compter sur la
  liste de chaque application, comme celle de Word, ou sur un logiciel
  d’abréviations.
- Un logiciel d’abréviations voit passer toutes les touches : mieux vaut un outil
  libre, qui garde tout sur l’ordinateur et ignore les champs de mot de passe.

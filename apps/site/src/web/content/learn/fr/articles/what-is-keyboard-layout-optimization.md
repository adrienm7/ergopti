---
type: article
slug: what-is-keyboard-layout-optimization
locale: fr
translates: '82afb90a3c0f'
title: Comment optimise-t-on une disposition de clavier ?
summary: Optimiser une disposition de clavier, c’est choisir la place de chaque lettre pour taper ses textes habituels avec moins d’effort. On compte les suites de deux et trois lettres d’un grand texte et on donne un coût à chaque type de mouvement. On cherche ensuite la disposition au total le plus bas.
description: Comment on mesure et optimise les dispositions de clavier, de l’histoire de QWERTY et du brevet de Dvorak aux analyseurs, mesures et méthodes d’aujourd’hui.
keywords:
  - optimisation disposition clavier
  - meilleure disposition de clavier
  - disposition de clavier ergonomique
  - pourquoi le clavier est en qwerty
  - pourquoi le clavier est en azerty
  - origine du clavier qwerty
  - analyseur de disposition clavier
  - créer une disposition de clavier optimisée
  - recuit simulé clavier
---

Une [disposition de clavier](term:keyboard-layout) associe à chaque touche le caractère qu’elle tape. Ce
n’est qu’un réglage de l’ordinateur : les touches du clavier, elles, ne changent pas. On peut donc
déplacer les lettres sans rien dépenser, et toute la question est de savoir où mettre chacune.
L’optimisation d’une disposition consiste à y répondre avec des chiffres plutôt que par habitude.

## Que contient une disposition de clavier ?

Le clavier envoie un code pour chaque touche physique, et le système d’exploitation se sert de la
disposition pour changer ce code en caractère. [QWERTY](term:qwerty) doit son nom aux six premières lettres
de sa rangée du haut. L’[AZERTY](term:azerty) est la disposition habituelle en France et en Belgique, le
[QWERTZ](term:qwertz) en Allemagne. Il en existe beaucoup d’autres, et la plupart des systèmes en
fournissent plusieurs.

Une disposition a plusieurs niveaux. La [couche de base](term:base-layer) tape les minuscules. Maintenir
Maj donne un deuxième niveau, et [AltGr](term:altgr) peut en donner un troisième et un quatrième. Une
[touche morte](term:dead-key) n’écrit rien par elle-même, mais change la lettre suivante : un accent
circonflexe suivi de `e` donne `ê`. Tout cela fait partie de la disposition, et tout cela se mesure.

## Pourquoi les lettres de QWERTY sont-elles dans cet ordre ?

Selon une histoire bien connue, QWERTY aurait été conçu pour ralentir la frappe et éviter que les
barres à caractères des premières machines à écrire ne se coincent. Des historiens la contestent.
Koichi et Motoko Yasuoka, de l’université de Kyoto, ont écrit un article intitulé « Sur la
préhistoire de QWERTY »{en: On the Prehistory of QWERTY}. Ils y qualifient d’absurde l’idée qu’il
fallait « ralentir l’opérateur »{en: slow down the operator}. Ils montrent que la première machine de Sholes et Glidden
s’est d’abord vendue à des télégraphistes, qui devaient transcrire le morse aussi vite qu’il
arrivait. Un clavier qui les aurait ralentis n’aurait servi à rien. D’après eux, l’arrangement a
changé bien des fois au cours du développement et « est devenu QWERTY par accident, au gré des
différents besoins »{en: accidentally grew into QWERTY among the different requirements}.

L’article de Wikipédia en anglais sur QWERTY dit à peu près la même chose, et note que l’histoire
des barres coincées est populaire mais peut-être fausse. Tout le monde s’accorde en revanche sur un
point : QWERTY n’a pas été choisi en mesurant le mouvement des doigts sur un clavier d’ordinateur
moderne. Il a été fixé dans les années 1870, puis conservé parce que tout le monde l’avait appris.

## Comment mesure-t-on une disposition ?

On ne peut pas mesurer une disposition sans texte. Un analyseur part donc d’un [corpus](term:corpus),
c’est-à-dire d’un grand échantillon du genre de texte à taper : romans, presse, articles de Wikipédia ou code
source. Il y compte les [n-grammes](term:n-gram), autrement dit les caractères seuls, les
[bigrammes](term:bigram) (deux caractères de suite) et les [trigrammes](term:trigram) (trois de suite). Il
compte aussi les [skipgrammes](term:skipgram), des paires séparées par un caractère.

À partir de ces comptes, l’analyseur associe chaque caractère à sa touche et à son doigt, puis regarde comment
la main bouge. Chaque type de mouvement devient une mesure, en général le pourcentage de bigrammes ou de
trigrammes concernés :

- Les [bigrammes de même doigt](term:same-finger-bigram) (SFB) sont deux touches différentes tapées de suite
  par un seul doigt, comme `ed` en QWERTY, où les deux lettres reviennent au majeur gauche. Le doigt doit se
  déplacer avant de pouvoir appuyer à nouveau. Une grande étude menée en ligne auprès de 168 000 personnes
  résume des recherches antérieures sur ce point. D’après elles, les paires tapées par le même doigt sont bien
  plus lentes que celles tapées par deux mains différentes.
- Les [skipgrammes de même doigt](term:same-finger-skipgram) (SFS) posent le même problème, à un caractère
  d’écart.
- Les [roulements](term:roll) enchaînent deux ou trois touches d’une même main, avec des doigts différents et
  dans un seul sens. Beaucoup de gens trouvent fluide le
  [roulement vers l’intérieur](term:inward-roll), c’est-à-dire vers l’index.
- L’[alternance des mains](term:alternation) les fait travailler tour à tour : gauche, droite, gauche.
- Une [redirection](term:redirect) est un trigramme au milieu duquel la main change de sens, ce que beaucoup
  trouvent désagréable.
- Les [ciseaux](term:scissor) et les [extensions latérales](term:lateral-stretch-bigram) (LSB) écartent fortement
  des doigts voisins, de haut en bas ou sur le côté.
- La [charge des doigts](term:finger-load) indique le travail de chacun, avec une attention particulière pour les
  [auriculaires](term:pinky-load).
- La [distance parcourue](term:travel-distance) mesure l’éloignement des doigts de la
  [rangée de repos](term:home-row).

L’article sur les [mesures de frappe](article:typing-metrics-explained) donne pour chacune une
définition simple, un exemple en QWERTY et la raison pour laquelle elle compte.

::demo{name="layout-compare"}

## Comment un analyseur passe-t-il de nombreuses mesures à une seule note ?

Une liste de vingt pourcentages ne dit pas quelle disposition est la meilleure. La plupart des outils
construisent donc un [modèle d’effort](term:effort-model) : chaque mesure reçoit un poids, et la
[note pondérée](term:weighted-score) est la somme des mesures multipliées par leur poids. Ce qui est récompensé,
comme les roulements, compte dans le sens inverse de ce qui est pénalisé, comme les SFB.

Ces poids relèvent d’un jugement, pas d’une loi de la nature. Un outil peut estimer qu’un SFB coûte
cinq fois le prix d’un ciseau, un autre trois fois. Chaque analyseur fait donc ses propres choix, et
ils ne sont pas d’accord entre eux :

- Le [Keyboard Layout Analyzer](https://patorjk.com/keyboard-layout-analyzer/) (KLA) de patorjk compare des
  dispositions dans le navigateur. Son score unique est fondé sur la distance, l’usage des doigts et le nombre de
  touches de suite tapées par le même doigt ou la même main.
- [genkey](https://github.com/semilin/genkey) évalue et génère des dispositions avec des poids réglables. Son
  auteur s’en est servi pour créer la disposition Semimak.
- [Oxeylyzer](https://github.com/O-X-E-Y/oxeylyzer) analyse des dispositions et peut en générer de nouvelles, ou en
  améliorer une existante, pour une langue choisie.
- [cmini](https://github.com/Apsu/cmini) est un analyseur sous forme de bot Discord. Il affiche des statistiques sur
  une disposition plutôt qu’un total.
- Le [Keyboard Layout Optimizer](https://github.com/dariogoetz/keyboard_layout_optimizer) de Dario Götz a d’abord
  été écrit pour la famille de dispositions allemandes Neo. Il note les dispositions selon de nombreux critères
  pondérés, sur les caractères seuls, les bigrammes et les trigrammes.
- [keycraft](https://github.com/rbscholtus/keycraft) est un outil en ligne de commande qui analyse, classe et
  optimise des dispositions avec des poids configurables.
- L’[analyseur d’Ergo-L](https://ergol.org/stats/) refuse volontairement de donner une note globale. Ses auteurs
  jugent une disposition sur son plus mauvais critère et rappellent, en citant la loi de Goodhart, qu’une mesure
  devenue un objectif cesse d’être une bonne mesure.

Ce dernier avertissement mérite de rester à l’esprit devant n’importe quel chiffre.

### Comment fonctionne le modèle d’Ergopti ?

[Ergopti Lab](page:lab) part de la même idée, et en montre chaque étape. Chaque mesure a un poids en points. Une
pénalité, comme les SFB, joue contre la disposition, et une récompense, comme les roulements vers l’intérieur, en sa
faveur. Certains poids sont progressifs. Un SFB qui saute deux rangées coûte plus cher qu’un SFB d’une seule, et un
trajet de l’auriculaire plus cher que le même trajet de l’index. Une pénalité peut aussi avoir un seuil, pour que des
différences infimes entre deux bonnes dispositions ne décident pas du classement.

Comme des points bruts ne disent pas grand-chose, le Lab donne aussi à chaque disposition une note par rapport à
QWERTY, avec le même corpus et les mêmes réglages. QWERTY vaut toujours 100, et une disposition dont le coût total est
plus bas obtient plus de 100. Le billet
[Comment Ergopti note une disposition de clavier](post:how-ergopti-scores-a-layout) donne les détails. Dans le
[comparateur](page:lab-compare), chaque poids peut être changé, et le classement bouge aussitôt. C’est une bonne façon
de voir à quel point la « meilleure disposition » dépend des choix que l’on fait.

## La meilleure disposition existe-t-elle ?

Aucune ne l’emporte pour tout le monde, car il faut faire des compromis sur plusieurs plans :

- **La langue.** La fréquence des lettres varie d’une langue à l’autre. Une disposition réglée pour l’anglais met les
  lettres rares du français, les accents et les [guillemets](term:guillemets) à des places peu commodes, et l’inverse
  est vrai aussi. Les dispositions bilingues cherchent un équilibre, et acceptent donc un peu plus d’effort dans chaque
  langue.
- **Le corpus.** Le code, les messages et la littérature n’ont pas les mêmes n-grammes. Une disposition réglée sur des
  romans peut mal gérer les crochets et les symboles.
- **Le poids des mesures.** Deux analyseurs honnêtes, avec des poids différents, peuvent classer les deux mêmes
  dispositions dans l’ordre inverse.
- **Le coût d’apprentissage.** Une disposition éloignée de QWERTY ou d’AZERTY est plus longue à apprendre. Certaines,
  comme [Colemak](term:colemak), déplacent volontairement peu de touches.
- **Les raccourcis.** En QWERTY, Ctrl+Z, X, C et V sont côte à côte sous la main gauche. Déplacer ces lettres déplace
  aussi les raccourcis, à moins que la disposition ou un logiciel ne les garde en place.
- **Le clavier.** Les mouvements faciles ne sont pas les mêmes selon que le clavier a des
  [rangées décalées](term:row-stagger), qu’il est [orthogonal](term:ortholinear-keyboard) ou qu’il a des
  [colonnes décalées](term:columnar-stagger). Des variantes comme l’[Angle Mod](term:angle-mod) existent pour cette
  raison.
- **La vitesse n’est pas prouvée.** Un analyseur mesure des mouvements, pas des mots par minute. On débat depuis
  longtemps pour savoir si une autre disposition fait vraiment taper beaucoup plus vite que QWERTY.

L’article [Quelle disposition de clavier choisir ?](article:how-to-choose-a-keyboard-layout) transforme ces compromis
en questions auxquelles chacun peut répondre.

## Comment un optimiseur cherche-t-il une meilleure disposition ?

Il y a bien trop de façons de placer trente lettres pour les essayer toutes. Trois approches sont courantes.

### La conception à la main

On part de quelques principes : les lettres fréquentes sur la [rangée de repos](term:home-row), les voyelles sous une
main, les lettres rares aux auriculaires. Puis on essaie et on ajuste. C’est ainsi qu’a travaillé Dvorak, et beaucoup de
dispositions modernes mêlent encore conception à la main et analyse.

### La recherche locale et le recuit simulé

Un [optimiseur de disposition](term:layout-optimizer) part d’une disposition, échange deux touches et garde l’échange si
la note s’améliore. À elle seule, cette méthode reste bloquée sur un « optimum local ». Le
[recuit simulé](term:simulated-annealing) y remédie : il accepte parfois un moins bon échange au début, puis devient de
plus en plus exigeant, comme un métal qui refroidit lentement. L’optimiseur de Dario Götz s’en sert pour construire des
dispositions à partir de zéro.

### La recherche génétique et les autres méthodes

Un algorithme génétique entretient une population de dispositions, les mélange et garde les meilleurs descendants.
L’optimiseur de Dario Götz en utilise un pour améliorer une disposition existante sans trop s’en éloigner, tandis que
keycraft emploie une méthode appelée Breakout Local Search. L’[optimiseur](page:lab-optimise) d’Ergopti Lab propose le
recuit simulé et la recherche génétique. Il permet aussi de fixer des touches, de laisser en place les lettres des
raccourcis ou de limiter le nombre de touches déplacées.

Un optimiseur ne vaut que ce que vaut sa note. Si les poids sont mal choisis, il trouvera une disposition excellente pour
ce qui ne compte pas. Le résultat se juge donc toujours avec les mains, et pas seulement au chiffre.

## Comment la conception des dispositions a-t-elle évolué ?

- **Années 1870 : QWERTY.** Il est façonné par le développement de la machine à écrire et par ses premiers utilisateurs,
  les télégraphistes, comme expliqué plus haut.
- **1936 : Dvorak.** Le 12 mai 1936, August Dvorak et William L. Dealey obtiennent le brevet américain 2 040 248 pour un
  « clavier de machine à écrire »{en: Typewriter keyboard}. Il décrit un « plan scientifique d’arrangement des
  touches »{en: scientific plan of arranging the keys}, destiné à réduire les erreurs et la fatigue. Pour cela, il rend
  fluides les suites de lettres fréquentes et répartit mieux le travail entre les doigts et entre les mains. Windows contient
  toujours une disposition <span lang="en">United States-Dvorak</span> parmi ses variantes de [Dvorak](term:dvorak).
- **2006 : Colemak.** Selon sa FAQ, Shai Coleman publie [Colemak](term:colemak) le 1er janvier 2006. Elle garde beaucoup de
  touches de QWERTY, dont les raccourcis Ctrl+Z, X, C et V, pour faciliter la transition.
- **2010 : Workman.** OJ Bucao publie la disposition [Workman](term:workman) en septembre 2010, avec l’objectif de réduire
  les mouvements latéraux des index vers les colonnes centrales.
- **Colemak-DH.** La variante [Colemak-DH](term:colemak-dh) déplace D et H des colonnes centrales vers la rangée du bas, où
  l’index peut les atteindre en se repliant.
- **Bépo.** Cette disposition française, fondée sur une étude statistique du français, place les lettres les plus fréquentes
  sur la rangée de repos. L’AFNOR a normalisé le [bépo](term:bepo) en 2019 dans la NF Z71-300, en annexe de la norme du
  clavier français.
- **Ergo-L.** [Ergo-L](term:ergo-l) a été créée par des membres des projets QWERTY-Lafayette et bépo pour le français,
  l’anglais et le code. Elle garde les principaux raccourcis et les chiffres en accès direct.
- **Optimot.** [Optimot](term:optimot), de Patrick Jamet, est optimisée pour le français et l’anglais, et conçue pour les
  claviers traditionnels comme pour les claviers orthogonaux.
- **Aujourd’hui.** Grâce à des outils communautaires comme genkey, Oxeylyzer, cmini, keycraft et le Keyboard Layout
  Optimizer, tout le monde peut mesurer et générer des dispositions. Il en existe désormais des centaines, dont
  [Ergopti](term:ergopti), conçue pour le français, l’anglais et le code. Ses résultats mesurés figurent sur la
  [page de benchmarks](page:ergopti-benchmarks).

## Comment comparer soi-même des dispositions ?

La comparaison la plus juste utilise le même corpus, le même clavier et les mêmes poids pour toutes les dispositions. Dans
le [comparateur](page:lab-compare) d’Ergopti Lab, on choisit un corpus dans sa langue, un format de clavier et une liste de
dispositions, et toutes les mesures s’affichent côte à côte. On peut aussi y coller son propre texte, pour que les chiffres
décrivent ce que l’on tape vraiment. L’[optimiseur](page:lab-optimise) permet ensuite de partir de n’importe quelle
disposition et d’en chercher une meilleure selon ses propres règles. Pour en construire une à la main, il y a l’article
[Comment créer sa propre disposition de clavier ?](article:how-to-make-a-custom-keyboard-layout).

## Que faut-il retenir ?

- Une disposition n’est qu’un réglage, et les lettres peuvent aller n’importe où.
- QWERTY est né de l’histoire de la machine à écrire et du télégraphe, dans les années 1870. Des historiens contestent
  l’idée d’un clavier « conçu pour ralentir la frappe »{en: designed to slow typists}.
- Un analyseur compte les suites de deux et trois lettres d’un corpus, et traduit les mouvements en mesures : SFB,
  roulements, redirections, charge des doigts.
- Une note unique dépend de poids choisis par des personnes. Les analyseurs ne sont pas d’accord entre eux, et certains
  refusent d’en donner une.
- Un optimiseur échange des touches, souvent avec un recuit simulé ou un algorithme génétique, et ne vaut que ce que vaut sa
  note.
- Il n’y a pas de meilleure disposition pour tout le monde : la langue, les textes, les raccourcis, le clavier et le temps
  d’apprentissage comptent tous.

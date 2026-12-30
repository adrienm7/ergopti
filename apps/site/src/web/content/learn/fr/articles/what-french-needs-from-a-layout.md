---
type: article
slug: what-french-needs-from-a-layout
locale: fr
translates: '8550f9d55741'
title: Les besoins du français que les dispositions anglaises ignorent
summary: 'Le français n’est pas de l’anglais avec quelques accents. Il lui faut é, è, à, ç et œ, des guillemets, une espace insécable avant ; : ? et !, et beaucoup d’apostrophes. Les outils pensés pour l’anglais écartent souvent ces caractères et cachent ainsi leur coût. Voici comment les dispositions françaises y répondent.'
description: Les caractères et habitudes de frappe propres au français, la réponse des dispositions françaises, et pourquoi les analyseurs anglais les manquent.
keywords:
  - disposition de clavier pour le français
  - meilleure disposition clavier français
  - accents clavier français
  - majuscules accentuées clavier
  - espace insécable clavier
  - guillemets français clavier
  - fréquence des lettres en français
---

La plupart des dispositions de clavier célèbres ont été conçues pour l’anglais. Le français
utilise les mêmes 26 lettres, mais il y ajoute des lettres accentuées, ç et œ, et ses propres
guillemets. Il demande aussi une espace spéciale avant certains signes de ponctuation et
beaucoup d’apostrophes. Une disposition ou un analyseur pensés pour l’anglais laissent souvent tout
cela de côté. Cet article passe en revue ces besoins et les réponses des dispositions
françaises.

## Au-delà de a à z

Le plus simple est de partir des comptages. Dans notre échantillon de Wikipédia en
français, é représente à lui seul {{data:corpus.fr_wikipedia_1m.char_share.é}} de tous les caractères. Viennent ensuite è
({{data:corpus.fr_wikipedia_1m.char_share.è}}), à
({{data:corpus.fr_wikipedia_1m.char_share.à}}), ê
({{data:corpus.fr_wikipedia_1m.char_share.ê}}), ç
({{data:corpus.fr_wikipedia_1m.char_share.ç}}) et œ
({{data:corpus.fr_wikipedia_1m.char_share.œ}}). L’apostrophe compte pour
{{data:corpus.fr_wikipedia_1m.char_share.'}} sous sa forme droite et pour
{{data:corpus.fr_wikipedia_1m.char_share.’}} sous sa forme courbe.

Le projet bépo a publié des comptages semblables il y a longtemps. Sur son wiki, le corpus de
Thomas Tempé (1 616 343 caractères) donne 1,807 % pour é, plus que beaucoup de lettres de
l’alphabet
([Fréquence des caractères](https://bepo.fr/wiki/Fréquence_des_caractères)). Les parts
changent d’un corpus à l’autre, mais l’ordre reste stable : en français, é est une lettre
courante et non un symbole rare. Le glossaire explique ce qu’est la
[fréquence des caractères](term:character-frequency).

## La typographie française ajoute ses propres signes

En 2019, l’AFNOR a publié une norme française de clavier. Son dossier de presse énumère ce qui
était difficile ou impossible à taper sur les claviers vendus en France
([dossier de presse](https://normalisation.afnor.org/wp-content/uploads/2019/04/dp_clavier-fr.pdf)) :

- **Les majuscules accentuées**, comme É et À, et le Ç majuscule : une phrase qui commence par
  « Ça » ne devrait pas s’écrire « Ca ».
- **Œ et Æ**, dans des mots aussi simples que « œuf » et « œuvre ».
- **Les [guillemets](term:guillemets) français** « », utilisés pour les citations à la place
  des “guillemets anglais”.
- **L’espace insécable** avant la ponctuation double (; : ! ?) et entre les milliers dans les
  nombres. Comme elle empêche le retour à la ligne, un `?` ne se retrouve jamais seul au début
  de la ligne suivante.
- **Ÿ**, rare mais bien réel, par exemple dans le nom de la ville de L’Haÿ-les-Roses.

La typographie française utilise une version plus étroite de cette espace,
l’[espace fine insécable](term:narrow-no-break-space), avant ; ! et ?
([Wikipédia](https://en.wikipedia.org/wiki/Non-breaking_space)). Dans les deux cas, c’est un
caractère dont l’anglais n’a jamais besoin.

## Apostrophes et élisions

Le français élide sans cesse des voyelles : l’ami, d’accord, qu’il, j’ai, c’est. L’apostrophe
y est donc une touche fréquente, et des paires de lettres se forment de part et d’autre,
qu’un analyseur devrait voir. Le q est lui aussi un cas particulier, car il est presque
toujours suivi d’un u dans notre échantillon français. Une disposition française ne peut pas
traiter `qu` comme une paire rare.

L’anglais connaît une version atténuée de ce problème. L’auteur de Semimak, une disposition pour
l’anglais, en a donné des exemples trois mois après sa sortie :
<span lang="en">you're</span>, <span lang="en">you'll</span> et
<span lang="en">I'll</span>. Ces mots donnaient de mauvais
[bigrammes de même doigt](term:same-finger-bigram) (SFB : deux touches d’affilée tapées par
le même doigt) à l’annulaire gauche. Il a donc publié une variante pour les corriger
([Reflection on Semimak](https://www.semilin.dev/blog/reflection-on-semimak)). Comme le
français élide tout le temps, une disposition française a toutes les raisons de surveiller ce
genre de paires.

## Comment les dispositions françaises donnent ces caractères

Les dispositions françaises répondent au même besoin de façons différentes. Le tableau est
tiré des fichiers de chacune ; « direct » veut dire un seul appui, sans modificateur.

| Disposition  | é                           | ç                      | « »                            |
| ------------ | --------------------------- | ---------------------- | ------------------------------ |
| Bépo 1.1     | direct                      | direct (touche dédiée) | direct, rangée des chiffres    |
| Optimot      | direct                      | direct (touche dédiée) | direct, rangée des chiffres    |
| Ergo-L       | touche morte ★, puis s      | touche morte ★, puis c | Maj + 2 et Maj + 3             |
| AZERTY AFNOR | direct, rangée des chiffres | AltGr + c              | direct, rangée des chiffres    |
| Ergopti      | direct                      | AltGr + c              | AltGr, avec espaces insécables |

Le choix d’Ergo-L est délibéré. Ses auteurs gardent chaque lettre à une touche au plus de la
position de repos, ce qu’ils appellent 1DFH. Tous les accents français passent alors par une
seule [touche morte](term:dead-key). Ils en donnent eux-mêmes le coût : de 2,5 % à 4,0 % de frappes
en plus pour un texte français
([présentation d’Ergo-L](https://ergol.org/presentation/)). Les compromis de chaque approche
font l’objet de l’article
[Touches mortes, 1DFH et accents directs](article:dead-keys-1dfh-and-direct-accents).

L’espace avant la ponctuation reçoit elle aussi deux sortes de réponses. Ergo-L et la version
AFNOR du bépo placent l’espace fine insécable sur Maj + Espace. Le bépo 1.1 y met l’espace
insécable ordinaire, et la fine sur Maj + AltGr + Espace. La page de présentation du bépo note
aussi que ; : ! et ? sont sur Maj, si bien que l’on reste sur le même niveau
([wiki du bépo](https://bepo.fr/wiki/Pr%C3%A9sentation)).

La couche Maj d’Ergopti va un peu plus loin : elle tape ; : ? et ! déjà précédés d’une espace
insécable. D’après la source de la disposition, c’est la fine devant ; ? et ! seulement. AltGr
donne au contraire le signe seul, pour le code et l’anglais
([source de la page de présentation d’Ergopti](https://github.com/adrienm7/ergopti/blob/30acefd8fc2f3f7e715001fbbc42da284f3fa21c/apps/site/src/web/routes/ergopti/presentation/espace_insecable_automatique.svelte)).
L’AZERTY de l’AFNOR a laissé les 26 lettres à leur place et réparti les caractères spéciaux
avec un optimiseur, une histoire racontée dans
[L’AZERTY de la norme AFNOR 2019](article:the-afnor-2019-azerty-standard).

::demo{name="dead-key-demo"}

## Ce qu’un analyseur pensé pour l’anglais fait du français

Un [analyseur de disposition](term:layout-analyzer) lit un texte et compte comment une
disposition le tape. Beaucoup d’analyseurs répandus ne décrivent que 30 touches : trois
rangées de dix. Un fichier de disposition fait pour un tel outil n’a pas de place pour é, è, à,
ç, « ou une espace insécable. Que deviennent alors ces caractères ?

Tout dépend de l’outil, et la réponse change les chiffres. Dans cmini, un analyseur anglais
très utilisé, les caractères absents du fichier de disposition restent dans le total. Ses
pourcentages pour le français, comme le taux de SFB, sont donc trop bas pour toutes les
dispositions. Notre propre analyseur les compte à part, comme « non pris en charge », et
mesure tous les appuis, quels que soient la couche, la touche morte ou le modificateur. Aucun
de ces deux choix n’est faux. Mais un taux de SFB en français donné par un outil à 30 touches
et celui d’un outil qui lit la disposition entière ne mesurent pas la même chose. Notre façon
de compter est expliquée dans
[Comment nous mesurons les SFB](article:how-we-measure-sfb).

Le corpus compte autant que l’outil. Un corpus anglais ne contient presque aucun accent : une
disposition optimisée dessus n’a donc aucune raison de bien placer é. Et un corpus français sans
apostrophes ni guillemets cache ce qu’ils coûtent. L’article
[Ce sont les corpus qui décident des dispositions](article:corpora-decide-layouts) développe ce
point.

## Ce que cela coûte, mesures à l’appui

Voici, sur notre échantillon de Wikipédia en français, la fréquence à laquelle chaque
disposition a besoin d’une touche morte ou d’un modificateur :

| Disposition  | Appuis sur une touche morte                                   | Maj ou AltGr maintenu                                         |
| ------------ | ------------------------------------------------------------- | ------------------------------------------------------------- |
| AZERTY       | {{data:analysis.azerty.dead_key_usage.fr_wikipedia_1m}}       | {{data:analysis.azerty.modifier_usage.fr_wikipedia_1m}}       |
| AZERTY AFNOR | {{data:analysis.azerty_afnor.dead_key_usage.fr_wikipedia_1m}} | {{data:analysis.azerty_afnor.modifier_usage.fr_wikipedia_1m}} |
| Bépo         | {{data:analysis.bepo.dead_key_usage.fr_wikipedia_1m}}         | {{data:analysis.bepo.modifier_usage.fr_wikipedia_1m}}         |
| Optimot      | {{data:analysis.optimot.dead_key_usage.fr_wikipedia_1m}}      | {{data:analysis.optimot.modifier_usage.fr_wikipedia_1m}}      |
| Ergo-L       | {{data:analysis.ergol.dead_key_usage.fr_wikipedia_1m}}        | {{data:analysis.ergol.modifier_usage.fr_wikipedia_1m}}        |
| Ergopti      | {{data:analysis.ergopti.dead_key_usage.fr_wikipedia_1m}}      | {{data:analysis.ergopti.modifier_usage.fr_wikipedia_1m}}      |

Ce sont les chiffres de notre analyseur sur notre échantillon. Les mêmes dispositions peuvent
être comparées sur n’importe quel autre texte dans
[Comparer les dispositions, dans Ergopti Lab](page:lab-compare).

## Ce qu’il faut retenir

- Le français a besoin de lettres accentuées, de ç et œ, de guillemets, d’une espace insécable
  et de nombreuses apostrophes. Rien de tout cela n’est rare.
- Chaque disposition française y répond à sa manière : des touches directes (bépo, Optimot,
  Ergopti) ou une seule touche morte (Ergo-L). L’AZERTY AFNOR, lui, garde les anciennes lettres
  et optimise les caractères spéciaux autour d’elles.
- Un analyseur qui ne connaît que 30 touches ne peut pas voir ces caractères. Avant de se fier à
  un score pour le français, il faut vérifier ce qu’il en fait.
- L’anglais a sa propre petite version du problème, avec des contractions comme
  <span lang="en">you're</span>.
- L’article
  [Comment taper le français au clavier](article:how-to-type-french-on-a-keyboard) est un guide
  pratique, valable pour n’importe quel clavier.

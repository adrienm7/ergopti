---
title: Confidentialité
description: Ce que ergopti.fr et l’application {app} font de vos données. Ni compte, ni cookie, ni publicité.
---

En bref : ni compte, ni cookie, ni publicité, et rien n’est vendu ni partagé. {publisher} est responsable des traitements décrits ici.

## Ce que ce site reçoit

**Les statistiques de visite.** Quand une page est prête, elle indique à [GoatCounter](https://www.goatcounter.com/help/privacy) son adresse et son titre, le site d’où vous venez et la largeur de votre écran. GoatCounter y ajoute ce que porte toute requête : votre navigateur, votre système, votre langue, et un pays déduit de votre adresse IP.

- GoatCounter ne garde que des totaux par jour ou par heure, comme « 40 visites avec Firefox ». Il n’écrit pas votre adresse IP dans sa base.
- Pour ne compter un visiteur qu’une fois, il garde votre adresse IP et le nom de votre navigateur en mémoire, 8 heures au plus.
- Il est exploité par Martin Tournoij, en Irlande, sur des serveurs en Finlande et en Allemagne.
- Rien n’est envoyé si votre navigateur demande à ne pas être suivi (Do Not Track ou Global Privacy Control).

**Les journaux du serveur.** GitHub, l’hébergeur, enregistre l’adresse IP de chaque visiteur pour la sécurité. Il en fixe la durée de conservation : voir [sa documentation](https://docs.github.com/fr/pages/getting-started-with-github-pages/what-is-github-pages) et [sa déclaration de confidentialité](https://docs.github.com/fr/site-policy/privacy-policies/github-general-privacy-statement). GitHub est une société américaine : ces données peuvent être traitées aux États-Unis.

**Les pages qui proposent un téléchargement** demandent aussi à GitHub la dernière version et la taille de ses fichiers, ce qui lui montre votre adresse IP.

## Ce qui reste sur votre appareil

{stored}

Quelques outils retiennent aussi leurs réglages, comme une disposition en cours de modification. Tout reste dans votre navigateur, et vous pouvez l’effacer avec les données de site du navigateur.

C’est pourquoi il n’y a pas de bandeau de consentement. Il n’y a pas de cookie, et ce qui est enregistré ne fait que retenir un choix que vous avez fait.

## Pourquoi, et combien de temps

- **Statistiques :** pour savoir quelles pages sont utiles. La base légale est l’intérêt légitime. Les totaux sont gardés sans limite : ils n’identifient personne.
- **Journaux :** pour la sécurité du site. La base légale est l’intérêt légitime.
- **Messages que vous nous envoyez :** pour vous répondre. Ils restent sur GitHub ou Discord jusqu’à leur suppression.

## Ce que fait l’application {app}

L’application n’a ni compte ni télémétrie. Ce que vous tapez, vos statistiques et ses rapports d’erreur restent sur votre ordinateur.

Elle utilise le réseau dans ces cas :

- **Mises à jour :** elle demande à GitHub la liste des versions, une fois par jour. Elle n’envoie ni numéro de version ni identifiant. Vous pouvez désactiver cette vérification.
- **Ce que vous demandez :** une disposition, une mise à jour, un moteur ou un modèle d’IA est téléchargé depuis le site qui le publie.
- **IA avec un fournisseur en ligne :** désactivée par défaut. Si vous en ajoutez un, votre texte va à ce fournisseur, selon ses conditions. L’IA sur votre ordinateur n’envoie rien.
- **Statistiques de frappe :** désactivées par défaut, jamais envoyées. Sur macOS et Linux, leur enregistrement cherche aussi un nom de Microsoft pour savoir si Internet est joignable.

{network}

Les statistiques ignorent les champs de mot de passe et les fenêtres de navigation privée qu’elles reconnaissent. Celles de Chrome ne sont pas toujours reconnues : mettez l’application en pause pour y taper sans rien enregistrer.

Vous pouvez chiffrer le texte tapé que gardent les statistiques. Pour tout effacer, choisissez Désinstaller dans le menu, puis « Tout effacer ».

Sur ordinateur, les réglages, les hotstrings, les informations personnelles, les dispositions, le code personnel, les mots appris et les statistiques peuvent être enregistrés dans un fichier chiffré. L’endroit est au choix. Une copie faite à la main ne prend les statistiques que sur demande ; la copie automatique du jour les prend toujours. Ce fichier s’ouvre seulement avec le mot de passe ou le code de récupération, et l’application ne l’envoie nulle part. Dans un dossier synchronisé par un autre programme, c’est ce programme qui envoie le fichier, toujours chiffré.

## Les widgets du bureau

Le widget des touches et celui des mains montrent combien de fois chaque touche et chaque doigt ont servi, jamais le texte écrit. Ces nombres viennent des statistiques déjà gardées sur l’ordinateur.

Le widget de la disposition lit seulement les lettres du clavier actif et n’enregistre rien.

Un seul widget montre des mots tapés : celui des mots les plus tapés. Il n’est pas affiché au départ : il faut l’ajouter. Par défaut, les widgets se masquent pendant un partage d’écran, mais macOS 15 et Linux ne le permettent pas toujours.

## L’historique du presse-papiers sur ordinateur

L’application garde ce qui est copié, pour le retrouver et le coller plus tard. L’historique est activé par défaut. Il reste sur l’ordinateur et n’est envoyé à personne.

**Ce qui est gardé**, avec le nom de l’application et l’heure de la copie :

- **Les textes :** 30 jours.
- **Les images :** 7 jours, 50 au plus.
- **Les codes courts**, comme ceux reçus par message : une heure.
- **Ce qui est copié dans un champ de mot de passe ou une fenêtre privée reconnue :** une heure. Les fenêtres privées de Chrome ne sont pas toujours reconnues.

L’historique contient 1 000 copies au plus, sans compter les copies épinglées. Un texte de plus de 100 000 caractères ou une image de plus de 16 Mo n’y entre pas. Toutes ces limites se règlent dans le menu. Une copie épinglée reste jusqu’à sa suppression.

L’historique garde aussi ce qui est copié sur un autre appareil qui partage le presse-papiers, selon les mêmes règles.

**Ce qui n’est jamais gardé :**

- une copie que son application signale comme secrète ;
- une copie faite dans un gestionnaire de mots de passe que l’application connaît ;
- une copie faite quand la session est verrouillée ou quand l’application est en pause.

Certains bureaux Linux ne disent pas quelle application est utilisée. Un mot de passe copié dans un gestionnaire qui ne le signale pas comme secret peut alors être gardé. Le menu prévient quand c’est le cas.

**Le chiffrement.** Tout ce qui est écrit sur le disque est chiffré. La clé est protégée par Windows, par le Trousseau de macOS ou par le trousseau de clés de Linux. Sans endroit sûr pour la clé, l’historique reste en mémoire et disparaît à la fermeture de l’application.

**Tout effacer.** Dans le menu, « Tout oublier maintenant » efface chaque copie, même épinglée. Désactiver l’historique efface tout aussi.

## Ce que fait le clavier {app} pour Android

Le clavier n’a ni compte, ni publicité, ni télémétrie. Rien de ce qui est tapé ne nous est envoyé.

Le clavier garde ceci sur le téléphone, dans son dossier privé, et dans les sauvegardes d’Android :

- **Les mots** que vous tapez souvent, et ceux qui les suivent.
- **Les adresses e-mail** tapées en dernier.
- **Les emojis :** le nombre d’usages de chacun.
- **Les copies :** les textes et les captures pendant un mois, les images pendant une semaine, sauf autre choix.
- **Les appuis :** l’endroit où vos doigts se posent sur chaque touche.

Une copie qu’une application signale comme privée, telle qu’un mot de passe, reste une heure, chiffrée, sauf autre choix. Il en va de même pour ce que vous copiez dans une fenêtre privée. Les mots de passe que vous tapez ne sont pas gardés, sauf si vous activez cette option. Le clavier n’apprend rien dans un champ de mot de passe.

Vous pouvez écrire en traçant les mots sur les touches, si vous activez cette option. Le tracé du doigt sert seulement à trouver le mot, sur le téléphone : il n’est jamais gardé ni envoyé.

Vous pouvez couper l’apprentissage des mots, des adresses et des appuis. Vous pouvez aussi effacer ce qui a été appris et les textes copiés.

Les sauvegardes d’Android prennent aussi les réglages, les hotstrings personnels et les statistiques, pour que le clavier revienne sur un nouveau téléphone. Sur le compte Google, les mots appris, les adresses, les copies et les images n’y vont que si le téléphone chiffre la sauvegarde. Cela demande un verrouillage de l’écran. Les copies privées, les mots de passe et les clés des sites n’y vont jamais. Un réglage retire le clavier des sauvegardes. Désinstaller l’application efface tout du téléphone, mais pas de la dernière sauvegarde.

Il utilise Internet dans deux cas :

- **Les mots de vos langues et les emojis.** Quand vous choisissez une langue, l’application télécharge sa liste de mots depuis GitHub. Celles des langues de votre téléphone et de l’anglais sont téléchargées à la première ouverture. La demande nomme la langue, et rien de ce que vous avez tapé. GitHub voit votre adresse IP, comme pour tout téléchargement. Un style d’emojis que vous choisissez se télécharge de la même façon.
- **La recherche de GIF et de mèmes.** Elle est coupée tant que vous ne l’activez pas. Quand vous cherchez, le site choisi, Klipy ou GIPHY, reçoit les mots cherchés, votre propre clé pour ce site, votre langue et, pour Klipy, votre pays. Il voit aussi votre adresse IP. Les derniers mots tapés, quatre au plus, sont inscrits d’avance, mais ils ne partent qu’après un appui pour chercher ou une frappe dans ce champ. Sans mot à inscrire, l’application demande les images populaires. Imgflip donne sa liste de mèmes et ne reçoit aucun mot. Chaque site applique sa propre politique de confidentialité : [Klipy](https://klipy.com/support/privacy-policy), [GIPHY](https://giphy.com/privacy), [Imgflip](https://imgflip.com/privacy).

Il demande trois autorisations, seulement quand vous activez ce qui en a besoin. Vous pouvez refuser chacune :

- **Le micro**, pour la dictée.
- **Vos photos**, pour proposer la dernière capture.
- **Vos contacts**, pour connaître leurs noms. Ces noms restent dans la mémoire du clavier tant que l’option est activée : ils ne sont écrits nulle part ni envoyés à personne.

Si vous la choisissez comme correcteur d’Android, l’application reçoit le texte de vos autres applications pour souligner les fautes. Elle le juge sur le téléphone, n’en garde rien et n’en envoie rien.

La dictée et la lecture à voix haute utilisent le moteur vocal que vous choisissez. Ce moteur peut appartenir à une autre application et utiliser Internet, selon ses propres règles.

## Ce que fait le clavier {app} pour iOS

Le clavier n’a ni compte, ni publicité, ni télémétrie. Il n’utilise pas Internet, et nous ne recevons rien de ce qui est tapé.

Il garde ceci sur l’appareil :

- **Les mots** tapés souvent, et ceux qui les suivent.
- **Les adresses e-mail** tapées en dernier.
- **Les emojis et les signes :** le nombre d’usages de chacun.
- **Les statistiques de frappe :** des nombres par jour, comme les touches et la vitesse, jamais le texte.
- **Les appuis :** l’endroit où les doigts se posent sur chaque touche, sans ce qui est tapé. La zone de chaque touche suit ainsi les doigts.
- **Les copies,** seulement avec l’accès complet d’iOS : les textes pendant un mois, les images pendant une semaine, sauf autre choix. Une copie qu’une application signale comme privée reste une heure, chiffrée, sauf autre choix.

L’accès complet est un choix fait dans les réglages d’iOS. Il sert à lire et à garder les copies, et à montrer dans l’application les mots appris et les statistiques. Sans lui, le clavier écrit de la même façon.

Dans un champ de mot de passe, iOS met son propre clavier. L’option des noms des contacts, coupée au départ, garde ces noms en mémoire seulement : ils ne sont écrits nulle part.

L’apprentissage des mots, des adresses et des appuis peut être coupé, comme les statistiques. Chacun a aussi son bouton pour tout oublier, sur la page de ses réglages : le clavier efface alors ces données à sa prochaine ouverture. Désinstaller l’application efface tout ce qu’elle a gardé sur l’appareil.

Les sauvegardes d’iOS contiennent aussi ces données et les réglages, pour les retrouver sur un nouvel appareil. Les copies privées n’y sont jamais.

- **Dans iCloud,** la sauvegarde est chiffrée, mais Apple en garde aussi les clés. Avec la « Protection avancée des données », à activer dans les réglages d’iOS, seuls les appareils de confiance les ont. [Ce qu’en dit Apple](https://support.apple.com/fr-fr/102651).
- **Sur un ordinateur,** la sauvegarde n’est pas chiffrée au départ : qui ouvre cet ordinateur peut la lire. Un mot de passe la chiffre. [Ce qu’en dit Apple](https://support.apple.com/fr-fr/108353).

L’option « Inclure dans les sauvegardes d’iOS », dans « Profils et sauvegarde », peut être coupée. L’application demande alors à iOS de laisser toutes ces données hors des sauvegardes suivantes.

## Vos droits

Vous pouvez demander quelles données nous avons sur vous, et les faire corriger ou effacer. Vous pouvez aussi vous opposer à leur usage ou le faire limiter. En pratique, nous n’avons rien qui nomme un visiteur : nous ne pouvons donc souvent pas retrouver « vos » données.

Pour exercer ces droits, écrivez-nous par le [formulaire privé de GitHub](site:private) ou par un message privé à l’éditeur sur [Discord](site:discord). Dites ce que vous voulez : voir vos données, les corriger, les effacer, ou vous opposer à leur usage. Ne le demandez pas dans un ticket public, que tout le monde peut lire. Il n’y a pas d’adresse électronique.

{contact}

Si la réponse ne vous convient pas, vous pouvez déposer une plainte auprès de la [CNIL](https://www.cnil.fr/fr/plaintes).

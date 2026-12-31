<!-- apps/ergoptia/docs/research/ios-try.fr.md -->

# Essayer le clavier Ergoptia sur iOS

**C’est une toute première version.** Elle n’a encore jamais tourné sur un vrai appareil : elle peut mal marcher, se
fermer ou perdre ses réglages. Le clavier d’Apple reste là, et permet toujours d’écrire. Dire ce qui ne va pas est
justement ce qui aide.

Elle n’est pas dans l’App Store. C’est la personne qui l’installe qui la signe, avec son propre compte Apple gratuit.

## Ce qu’il faut

- un appareil avec iOS 16 ou plus récent ;
- un ordinateur (Windows, macOS ou Linux) et un câble, pour la première fois ;
- un compte Apple gratuit. Un compte à part, créé pour cet essai, évite de donner le mot de passe de son compte
  principal à un outil qui ne vient pas d’Apple ;
- le fichier du clavier, `Ergoptia-ios-offline.ipa` : tous les mots sont dedans. S’il arrive dans un fichier `.zip`, il
  faut d’abord ouvrir celui-ci.

## Installer

Trois outils savent le faire. **SideStore** est conseillé : l’ordinateur ne sert qu’une fois.

### Avec SideStore

1. Suivre [son guide d’installation](https://docs.sidestore.io/docs/installation/prerequisites) jusqu’au bout, avec
   l’ordinateur. Il demande aussi d’installer un petit VPN, qui reste dans l’appareil et n’envoie rien ailleurs.
2. Faire « Autoriser le développeur » et « Mode développeur », plus bas, quand le guide de SideStore le demande.
3. Enregistrer le fichier `.ipa` dans l’application Fichiers.
4. Activer le VPN, ouvrir SideStore, page « My Apps », toucher « + » et choisir le fichier.
5. SideStore propose de retirer les extensions. **Il ne faut pas : le clavier et les widgets en sont.** Choisir « Keep App
   Extensions (Register App ID for Each Extension) ».

### Avec AltStore ou Sideloadly

- [AltStore](https://faq.altstore.io/) s’installe depuis Windows ou macOS, puis marche comme SideStore. Choisir « Keep
  App Extensions ». L’ordinateur doit être allumé sur le même Wi-Fi pour chaque renouvellement.
- [Sideloadly](https://sideloadly.io/) installe le fichier depuis Windows ou macOS, l’appareil branché. Ne pas cocher ce
  qui retire les extensions (« PlugIns »). L’ordinateur sert aussi à chaque renouvellement.

## Autoriser le développeur

iOS refuse d’abord d’ouvrir une application signée ainsi.

1. Ouvrir Réglages > Général > VPN et gestion de l’appareil.
2. Toucher l’adresse du compte Apple utilisé.
3. Toucher « Se fier à… », ou « Autoriser et redémarrer » sur les versions récentes.

## Mode développeur

Ouvrir Réglages > Confidentialité et sécurité, descendre tout en bas, activer « Mode développeur » et laisser l’appareil
redémarrer. Cette ligne n’apparaît parfois qu’après une première installation.

## Ajouter le clavier

1. Ouvrir une fois l’application Ergoptia.
2. Ouvrir Réglages > Général > Clavier > Claviers > Ajouter un clavier, et choisir Ergoptia.
3. Dans une application où l’on écrit, garder le doigt sur le globe et choisir Ergoptia.

Dans les mots de passe et certains numéros, iOS montre toujours le clavier d’Apple. C’est normal.

## L’accès complet

Le clavier écrit, corrige et propose des mots sans lui. **Le mieux est de commencer sans.**

Il sert seulement à copier, couper et coller, à garder les derniers textes copiés, à lire un texte à voix haute, à
vibrer sous les doigts, et à montrer dans l’application les mots appris.

iOS prévient alors que le clavier pourrait envoyer ce qui est tapé. Celui-ci n’envoie rien : il ne se connecte jamais à
Internet. Mais sans l’accès complet, c’est iOS lui-même qui l’empêche.

Pour l’activer : Réglages > Général > Clavier > Claviers > Ergoptia.

## Tous les 7 jours

Avec un compte gratuit, Apple arrête l’application au bout de 7 jours. Il faut la renouveler avant :

- SideStore : activer le VPN, page « My Apps », toucher le nombre de jours restants à côté d’Ergoptia ;
- AltStore : faire de même, l’ordinateur allumé avec AltServer ;
- Sideloadly : installer de nouveau le même fichier, avec le même compte.

Après 7 jours, le clavier ne s’ouvre plus : celui d’Apple devrait prendre sa place. Renouveler le fait revenir. Il ne faut pas retirer
l’application entre-temps : ses réglages partiraient avec elle.

Un compte gratuit permet 3 applications de ce genre à la fois. SideStore ou AltStore en est une, Ergoptia une autre :
son clavier et ses widgets ne comptent pas à part. Il permet aussi 10 identifiants par semaine, et Ergoptia en prend 3 :
un pour l’application, un pour le clavier, un pour les widgets.

## Si quelque chose ne va pas

- **L’application se ferme aussitôt :** le clavier a sans doute été retiré à l’installation. Recommencer en gardant les
  extensions.
- **Un message dit que les réglages n’arrivent pas jusqu’au clavier :** la signature n’a pas donné de dossier commun. Le
  clavier écrit quand même, avec ses réglages d’origine. Dire quel outil a servi.
- **Le clavier n’est pas dans la liste :** ouvrir l’application une fois, puis redémarrer l’appareil.
- **Pour tout le reste :** noter la version d’iOS, le modèle, l’outil utilisé et ce qui était fait juste avant.

Dans tous les cas, donner aussi la version de l’application, écrite en bas de sa première page : « Version 0.1.0 (1.54) »,
par exemple. Le nombre entre parenthèses change à chaque fichier.

## Tout retirer

1. Réglages > Général > Clavier > Claviers > Modifier, et retirer Ergoptia.
2. Supprimer l’application Ergoptia. Ses réglages et les mots appris partent avec elle.
3. Supprimer aussi SideStore ou AltStore et le VPN s’ils ne servent plus, puis couper le « Mode développeur ».

<!-- docs/plans/phone-keyboard-privacy-text.md -->

# Privacy text of the phone keyboard, to be approved

**Not approved, not published.** The privacy page of the site says nothing of the phone yet, and
Google Play asks for a page that does. The maintainer reads this text first. Once approved, each
part goes into its page, `legal/en/privacy.md` and `legal/fr/privacy.md`, after the section on
what the application does, and this file is deleted.

It was checked in the source of the keyboard 0.50.0 on 27 December 2026: its styles of emojis, and
its clipboard, which keeps the copies marked as private for one hour. Check each sentence again
before it is published, if the keyboard has changed since.

Still to look for: the address of the privacy policy of each site of GIFs; the links lead to their
home pages.

## English

### What the {app} keyboard for Android does

The keyboard has no account, no ads and no telemetry. By default, nothing you type leaves your phone, and we receive nothing.

It keeps these on your phone only, in its private folder: the words you type often and those that follow them, the last email addresses you typed, how often you use each emoji, the texts and screenshots you copied (for a month, unless you choose otherwise), the pictures you copied (for a week, unless you choose otherwise), and where your fingers land on each key. If you write by drawing words over the keys, which is off until you turn it on, the line your finger draws is only used to find the word, on the phone: it is never kept nor sent. In a password field it learns nothing. What an app marks as private when you copy it, such as a password, and what you copy in a private window stay for one hour, encrypted, unless you choose otherwise. The passwords you type are not kept, unless you turn that on. You can turn off the learning of words, addresses and touches, and erase what was learned as well as the copied texts. Nothing goes into the backups of Android, and uninstalling the app erases everything.

It uses the Internet in two cases:

- **The words of your languages and the emojis.** When you choose a language, the app downloads its list of words from GitHub. Those of the languages of your phone and of English are downloaded when you first open it. The request names the language and nothing you typed. GitHub sees your IP address, as for any download. A style of emojis you choose is downloaded from GitHub in the same way.
- **The search of GIFs and memes.** Off until you turn it on. When you search, the site you chose, Klipy or GIPHY, receives the words searched, your own key for that site, your language and, for Klipy, your country. It sees your IP address too. The last words you typed, four at most, are filled in for you, but they are sent only once you touch to search or type there. With no word to fill in, the app asks for popular pictures. Imgflip gives its list of memes and receives no word. Each site applies its own privacy policy: [Klipy](https://klipy.com), [GIPHY](https://giphy.com), [Imgflip](https://imgflip.com).

It asks for three permissions, only when you turn on what needs them, and you can refuse each: the microphone, for dictation, your photos, to offer your last screenshot, and your contacts, to know their names. The names stay in the memory of the keyboard while the option is on: they are written nowhere and sent to nobody.

If you choose it as the spell checker of Android, the app receives the text of your other apps to underline mistakes. It judges it on the phone, keeps none and sends none.

Dictation and reading aloud use the speech engine you choose. That engine can belong to another app and use the Internet, under its own policy.

## French

### Ce que fait le clavier {app} pour Android

Le clavier n’a ni compte, ni publicité, ni télémétrie. Par défaut, rien de ce que vous tapez ne quitte votre téléphone, et nous ne recevons rien.

Il garde ceci sur votre téléphone seulement, dans son dossier privé : les mots que vous tapez souvent et ceux qui les suivent, les dernières adresses e-mail tapées, le nombre d’usages de chaque emoji, les textes et les captures que vous copiez (pendant un mois, sauf autre choix), les images que vous copiez (pendant une semaine, sauf autre choix) et l’endroit où vos doigts se posent sur chaque touche. Si vous écrivez en traçant les mots sur les touches, ce qui est coupé tant que vous ne l’activez pas, le tracé du doigt sert seulement à trouver le mot, sur le téléphone : il n’est jamais gardé ni envoyé. Le clavier n’apprend rien dans un champ de mot de passe. Ce qu’une application signale comme privé quand vous le copiez, comme un mot de passe, et ce que vous copiez dans une fenêtre privée restent une heure, chiffrés, sauf autre choix. Les mots de passe que vous tapez ne sont pas gardés, sauf si vous activez cette option. Vous pouvez couper l’apprentissage des mots, des adresses et des appuis, et effacer ce qui a été appris ainsi que les textes copiés. Rien ne va dans les sauvegardes d’Android, et désinstaller l’application efface tout.

Il utilise Internet dans deux cas :

- **Les mots de vos langues et les emojis.** Quand vous choisissez une langue, l’application télécharge sa liste de mots depuis GitHub. Celles des langues de votre téléphone et de l’anglais sont téléchargées à la première ouverture. La demande nomme la langue, et rien de ce que vous avez tapé. GitHub voit votre adresse IP, comme pour tout téléchargement. Un style d’emojis que vous choisissez se télécharge de la même façon.
- **La recherche de GIF et de mèmes.** Elle est coupée tant que vous ne l’activez pas. Quand vous cherchez, le site choisi, Klipy ou GIPHY, reçoit les mots cherchés, votre propre clé pour ce site, votre langue et, pour Klipy, votre pays. Il voit aussi votre adresse IP. Les derniers mots tapés, quatre au plus, sont inscrits d’avance, mais ils ne partent qu’après un appui pour chercher ou une frappe dans ce champ. Sans mot à inscrire, l’application demande les images populaires. Imgflip donne sa liste de mèmes et ne reçoit aucun mot. Chaque site applique sa propre politique de confidentialité : [Klipy](https://klipy.com), [GIPHY](https://giphy.com), [Imgflip](https://imgflip.com).

Il demande trois autorisations, seulement quand vous activez ce qui en a besoin, et vous pouvez refuser chacune : le micro, pour la dictée, vos photos, pour proposer la dernière capture, et vos contacts, pour connaître leurs noms. Ces noms restent dans la mémoire du clavier tant que l’option est activée : ils ne sont écrits nulle part ni envoyés à personne.

Si vous la choisissez comme correcteur d’Android, l’application reçoit le texte de vos autres applications pour souligner les fautes. Elle le juge sur le téléphone, n’en garde rien et n’en envoie rien.

La dictée et la lecture à voix haute utilisent le moteur vocal que vous choisissez. Ce moteur peut appartenir à une autre application et utiliser Internet, selon ses propres règles.

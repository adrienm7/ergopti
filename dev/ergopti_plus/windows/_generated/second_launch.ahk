; _generated/second_launch.ahk
; AUTO-GENERATED from _shared/core/i18n/data/locales/*.json (second_launch.* keys).
; DO NOT EDIT BY HAND — run `npm run codegen:second-launch` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Second Launch Data (Windows)
; DESCRIPTION:
; What a refused second launch tells the user, in every locale, and the names a
; running copy may carry. The single-owner gate runs before the bundle holding
; the locale files is extracted.
; ==============================================================================

; The product name in the version resource of every release, newest first.
SecondLaunchProductNames() {
	return ["Ergoptia", "Ergopti+"]
}

; The entry script of every release run from source, newest first.
SecondLaunchEntryScripts() {
	return ["Ergoptia.ahk", "ErgoptiPlus.ahk"]
}

; The name of each sentence, for the code that picks one. The prefix keeps clear
; of the members every class has, such as Clone.
class SecondLaunchText {
	static REASON_CLONE := "clone"
	static REASON_DENIED := "denied"
	static REASON_LOCK_FAILED := "lock_failed"
	static REASON_STILL_RUNNING := "still_running"
	static REASON_UNIDENTIFIED := "unidentified"
}

/**
 * One sentence in one language, or in English for a language without catalogue.
 * @param {String} Language ISO 639 code, such as NativeSystemUiLanguageCode's.
 * @param {String} Name The key after "second_launch.".
 * @returns {String}
 */
SecondLaunchMessage(Language, Name) {
	static Messages := Map(
		"da", Map(
			"clone", "Ergoptia og dens App Cloner-kloner deler ét tastatur, så kun én af dem kan køre ad gangen. Afslut den, der kører, fra dens menu, og åbn denne igen.",
			"denied", "Den kørende kopi af Ergoptia afviser anmodninger fra denne, sandsynligvis fordi den kører som administrator. Afslut den fra dens menu, og åbn denne kopi igen.",
			"lock_failed", "Windows afviste den lås, der sikrer, at kun én Ergoptia kører, så denne kopi startede ikke. Åbn den igen`; genstart computeren, hvis meddelelsen vender tilbage.",
			"still_running", "Ergoptia kører allerede og afsluttede ikke i tide, så denne kopi startede ikke. Afslut Ergoptia fra dens menu, og åbn denne kopi igen.",
			"unidentified", "En anden kopi af Ergoptia kører, men den kunne ikke identificeres med sikkerhed og blev derfor ikke bedt om at afslutte. Afslut den fra dens menu, og åbn denne kopi igen."),
		"de", Map(
			"clone", "Ergoptia und seine App-Cloner-Klone teilen sich eine Tastatur, daher kann nur einer davon laufen. Den laufenden über sein Menü beenden und diesen dann erneut öffnen.",
			"denied", "Die laufende Kopie von Ergoptia lehnt Anfragen dieser Kopie ab, vermutlich weil sie als Administrator läuft. Die laufende Kopie über ihr Menü beenden und diese Kopie dann erneut öffnen.",
			"lock_failed", "Windows hat die Sperre verweigert, die nur ein laufendes Ergoptia zulässt, daher ist diese Kopie nicht gestartet. Erneut öffnen`; erscheint diese Meldung wieder, den Computer neu starten.",
			"still_running", "Ergoptia läuft bereits und wurde nicht rechtzeitig beendet, daher ist diese Kopie nicht gestartet. Ergoptia über sein Menü beenden und diese Kopie dann erneut öffnen.",
			"unidentified", "Eine andere Kopie von Ergoptia läuft, konnte aber nicht sicher erkannt werden und wurde daher nicht zum Beenden aufgefordert. Die laufende Kopie über ihr Menü beenden und diese Kopie dann erneut öffnen."),
		"en", Map(
			"clone", "Ergoptia and its App Cloner clones share one keyboard, so only one of them can run at a time. Quit the one that is running from its menu, then open this one again.",
			"denied", "The running copy of Ergoptia refuses requests from this one, most likely because it runs as administrator. Quit it from its menu, then open this copy again.",
			"lock_failed", "Windows refused the lock that keeps a single Ergoptia running, so this copy did not start. Open it again`; if this message returns, restart the computer.",
			"still_running", "Ergoptia is already running and did not quit in time, so this copy did not start. Quit Ergoptia from its menu, then open this copy again.",
			"unidentified", "Another copy of Ergoptia is running, but it could not be identified with certainty, so it was not asked to quit. Quit it from its menu, then open this copy again."),
		"es", Map(
			"clone", "Ergoptia y sus clones de App Cloner comparten un mismo teclado, así que solo uno puede ejecutarse a la vez. Cierre desde su menú el que está en ejecución y vuelva a abrir este.",
			"denied", "La copia de Ergoptia en ejecución rechaza las peticiones de esta, probablemente porque se ejecuta como administrador. Ciérrela desde su menú y vuelva a abrir esta copia.",
			"lock_failed", "Windows rechazó el bloqueo que garantiza un solo Ergoptia en ejecución, así que esta copia no se ha iniciado. Vuelva a abrirla`; si este mensaje reaparece, reinicie el equipo.",
			"still_running", "Ergoptia ya se está ejecutando y no se cerró a tiempo, así que esta copia no se ha iniciado. Cierre Ergoptia desde su menú y vuelva a abrir esta copia.",
			"unidentified", "Hay otra copia de Ergoptia en ejecución, pero no se pudo identificar con certeza, así que no se le pidió que se cerrara. Ciérrela desde su menú y vuelva a abrir esta copia."),
		"fr", Map(
			"clone", "Ergoptia et ses clones créés avec App Cloner partagent le même clavier : un seul peut tourner à la fois. Quitter depuis son menu celui qui tourne, puis rouvrir celui-ci.",
			"denied", "La copie de Ergoptia en cours refuse les demandes de celle-ci, sans doute parce qu’elle tourne en tant qu’administrateur. La quitter depuis son menu, puis rouvrir cette copie.",
			"lock_failed", "Windows a refusé le verrou qui garantit un seul Ergoptia à la fois : cette copie n’a donc pas démarré. La rouvrir `; si ce message revient, redémarrer l’ordinateur.",
			"still_running", "Ergoptia tourne déjà et n’a pas quitté à temps : cette copie n’a donc pas démarré. Quitter Ergoptia depuis son menu, puis rouvrir cette copie.",
			"unidentified", "Une autre copie de Ergoptia tourne, mais elle n’a pas pu être identifiée avec certitude : elle n’a donc pas été invitée à quitter. La quitter depuis son menu, puis rouvrir cette copie."),
		"it", Map(
			"clone", "Ergoptia e i suoi cloni di App Cloner condividono la stessa tastiera, quindi può essere in esecuzione solo uno alla volta. Chiudere dal suo menu quello in esecuzione, poi riaprire questo.",
			"denied", "La copia di Ergoptia in esecuzione rifiuta le richieste di questa, probabilmente perché è eseguita come amministratore. Chiuderla dal suo menu, poi riaprire questa copia.",
			"lock_failed", "Windows ha rifiutato il blocco che garantisce un solo Ergoptia in esecuzione, quindi questa copia non è stata avviata. Riaprirla`; se il messaggio ricompare, riavviare il computer.",
			"still_running", "Ergoptia è già in esecuzione e non si è chiuso in tempo, quindi questa copia non è stata avviata. Chiudere Ergoptia dal suo menu, poi riaprire questa copia.",
			"unidentified", "Un’altra copia di Ergoptia è in esecuzione, ma non è stato possibile identificarla con certezza, quindi non le è stato chiesto di chiudersi. Chiuderla dal suo menu, poi riaprire questa copia."),
		"nl", Map(
			"clone", "Ergoptia en de klonen van App Cloner delen één toetsenbord, dus er kan er maar één tegelijk draaien. Sluit de actieve af via het menu en open deze opnieuw.",
			"denied", "De actieve kopie van Ergoptia weigert verzoeken van deze kopie, waarschijnlijk omdat die als administrator draait. Sluit die af via het menu en open deze kopie opnieuw.",
			"lock_failed", "Windows weigerde de vergrendeling die ervoor zorgt dat er één Ergoptia draait, dus deze kopie is niet gestart. Open die opnieuw`; start de computer opnieuw op als deze melding terugkomt.",
			"still_running", "Ergoptia is al actief en sloot niet op tijd af, dus deze kopie is niet gestart. Sluit Ergoptia af via het menu en open deze kopie opnieuw.",
			"unidentified", "Er is een andere kopie van Ergoptia actief, maar die kon niet met zekerheid worden herkend en is dus niet gevraagd af te sluiten. Sluit die af via het menu en open deze kopie opnieuw."),
		"no", Map(
			"clone", "Ergoptia og App Cloner-klonene deler ett tastatur, så bare én av dem kan kjøre om gangen. Avslutt den som kjører, fra menyen, og åpne denne på nytt.",
			"denied", "Kopien av Ergoptia som kjører, avviser forespørsler fra denne, trolig fordi den kjører som administrator. Avslutt den fra menyen, og åpne denne kopien på nytt.",
			"lock_failed", "Windows avviste låsen som sikrer at bare én Ergoptia kjører, så denne kopien startet ikke. Åpne den på nytt`; start datamaskinen på nytt hvis meldingen kommer tilbake.",
			"still_running", "Ergoptia kjører allerede og avsluttet ikke i tide, så denne kopien startet ikke. Avslutt Ergoptia fra menyen, og åpne denne kopien på nytt.",
			"unidentified", "En annen kopi av Ergoptia kjører, men den kunne ikke identifiseres med sikkerhet og ble derfor ikke bedt om å avslutte. Avslutt den fra menyen, og åpne denne kopien på nytt."),
		"pl", Map(
			"clone", "Ergoptia i jego klony z App Cloner korzystają z jednej klawiatury, więc naraz może działać tylko jeden. Zakończ działający z jego menu, a potem otwórz ten ponownie.",
			"denied", "Działająca kopia Ergoptia odrzuca żądania tej kopii, najpewniej dlatego, że działa jako administrator. Zakończ ją z jej menu, a potem otwórz tę kopię ponownie.",
			"lock_failed", "System Windows odmówił blokady, która zapewnia działanie jednego Ergoptia, więc ta kopia nie została uruchomiona. Otwórz ją ponownie`; jeśli komunikat wróci, uruchom ponownie komputer.",
			"still_running", "Ergoptia już działa i nie zakończył się na czas, więc ta kopia nie została uruchomiona. Zakończ Ergoptia z jego menu, a potem otwórz tę kopię ponownie.",
			"unidentified", "Działa inna kopia Ergoptia, ale nie udało się jej jednoznacznie rozpoznać, więc nie poproszono jej o zakończenie. Zakończ ją z jej menu, a potem otwórz tę kopię ponownie."),
		"pt", Map(
			"clone", "Ergoptia e os seus clones do App Cloner partilham o mesmo teclado, por isso só um pode estar em execução de cada vez. Encerre pelo menu o que está em execução e abra este novamente.",
			"denied", "A cópia de Ergoptia em execução recusa os pedidos desta, provavelmente porque está a ser executada como administrador. Encerre-a pelo seu menu e abra esta cópia novamente.",
			"lock_failed", "O Windows recusou o bloqueio que garante um único Ergoptia em execução, por isso esta cópia não foi iniciada. Abra-a novamente`; se esta mensagem voltar, reinicie o computador.",
			"still_running", "Ergoptia já está em execução e não encerrou a tempo, por isso esta cópia não foi iniciada. Encerre Ergoptia pelo seu menu e abra esta cópia novamente.",
			"unidentified", "Outra cópia de Ergoptia está em execução, mas não foi possível identificá-la com certeza, por isso não lhe foi pedido que encerrasse. Encerre-a pelo seu menu e abra esta cópia novamente."),
		"sv", Map(
			"clone", "Ergoptia och dess App Cloner-kloner delar ett tangentbord, så bara en av dem kan köras åt gången. Avsluta den som körs från dess meny och öppna sedan den här igen.",
			"denied", "Den kopia av Ergoptia som körs avvisar förfrågningar från den här, troligen för att den körs som administratör. Avsluta den från dess meny och öppna sedan den här kopian igen.",
			"lock_failed", "Windows nekade låset som ser till att bara en Ergoptia körs, så den här kopian startade inte. Öppna den igen`; starta om datorn om meddelandet återkommer.",
			"still_running", "Ergoptia körs redan och avslutades inte i tid, så den här kopian startade inte. Avsluta Ergoptia från dess meny och öppna sedan kopian igen.",
			"unidentified", "En annan kopia av Ergoptia körs, men den kunde inte identifieras med säkerhet och ombads därför inte att avsluta. Avsluta den från dess meny och öppna sedan den här kopian igen."),
		"tr", Map(
			"clone", "Ergoptia ve App Cloner klonları aynı klavyeyi paylaşır, bu yüzden aynı anda yalnızca biri çalışabilir. Çalışanı menüsünden kapatın, ardından bunu yeniden açın.",
			"denied", "Ergoptia uygulamasının çalışan kopyası, büyük olasılıkla yönetici olarak çalıştığı için bu kopyanın isteklerini reddediyor. Onu menüsünden kapatın, ardından bu kopyayı yeniden açın.",
			"lock_failed", "Windows, tek bir Ergoptia çalışmasını sağlayan kilidi reddetti, bu yüzden bu kopya başlatılmadı. Yeniden açın`; bu ileti tekrar görünürse bilgisayarı yeniden başlatın.",
			"still_running", "Ergoptia zaten çalışıyor ve zamanında kapanmadı, bu yüzden bu kopya başlatılmadı. Ergoptia uygulamasını menüsünden kapatın, ardından bu kopyayı yeniden açın.",
			"unidentified", "Ergoptia uygulamasının başka bir kopyası çalışıyor, ancak kesin olarak tanımlanamadığı için kapanması istenmedi. Onu menüsünden kapatın, ardından bu kopyayı yeniden açın."),
		"cs", Map(
			"clone", "Ergoptia a jeho klony z App Cloner sdílejí jednu klávesnici, takže současně může běžet jen jeden. Ukončete ten běžící z jeho nabídky a pak tento znovu otevřete.",
			"denied", "Běžící kopie Ergoptia odmítá požadavky této kopie, nejspíš proto, že běží jako správce. Ukončete ji z její nabídky a pak tuto kopii znovu otevřete.",
			"lock_failed", "Systém Windows odmítl zámek, který zajišťuje běh jediného Ergoptia, takže se tato kopie nespustila. Otevřete ji znovu`; pokud se zpráva vrátí, restartujte počítač.",
			"still_running", "Ergoptia už běží a neukončil se včas, takže se tato kopie nespustila. Ukončete Ergoptia z jeho nabídky a pak tuto kopii znovu otevřete.",
			"unidentified", "Běží jiná kopie Ergoptia, ale nepodařilo se ji s jistotou rozpoznat, takže nebyla požádána o ukončení. Ukončete ji z její nabídky a pak tuto kopii znovu otevřete."),
		"ru", Map(
			"clone", "Ergoptia и его клоны App Cloner используют одну клавиатуру, поэтому одновременно может работать только один из них. Завершите запущенный через его меню и снова откройте этот.",
			"denied", "Запущенная копия Ergoptia отклоняет запросы этой копии, скорее всего потому, что работает от имени администратора. Завершите её через меню и снова откройте эту копию.",
			"lock_failed", "Windows отказала в блокировке, которая обеспечивает работу единственного Ergoptia, поэтому эта копия не запустилась. Откройте её снова`; если сообщение повторится, перезагрузите компьютер.",
			"still_running", "Ergoptia уже запущен и не завершился вовремя, поэтому эта копия не запустилась. Завершите Ergoptia через его меню и снова откройте эту копию.",
			"unidentified", "Запущена другая копия Ergoptia, но её не удалось определить с уверенностью, поэтому ей не был отправлен запрос на завершение. Завершите её через меню и снова откройте эту копию."),
		"uk", Map(
			"clone", "Ergoptia і його клони App Cloner використовують одну клавіатуру, тому одночасно може працювати лише один із них. Завершіть запущений через його меню й знову відкрийте цей.",
			"denied", "Запущена копія Ergoptia відхиляє запити цієї копії, найімовірніше тому, що працює від імені адміністратора. Завершіть її через меню й знову відкрийте цю копію.",
			"lock_failed", "Windows відмовила в блокуванні, яке забезпечує роботу єдиного Ergoptia, тому ця копія не запустилася. Відкрийте її знову`; якщо повідомлення повториться, перезавантажте комп’ютер.",
			"still_running", "Ergoptia уже запущено, і він не завершився вчасно, тому ця копія не запустилася. Завершіть Ergoptia через його меню й знову відкрийте цю копію.",
			"unidentified", "Запущено іншу копію Ergoptia, але її не вдалося точно визначити, тому їй не надіслано запит на завершення. Завершіть її через меню й знову відкрийте цю копію."),
		"he", Map(
			"clone", "Ergoptia והשיבוטים שלו מ-App Cloner חולקים מקלדת אחת, ולכן רק אחד מהם יכול לפעול בכל רגע. יש לצאת מזה שפועל דרך התפריט שלו ואז לפתוח שוב את זה.",
			"denied", "העותק הפועל של Ergoptia דוחה בקשות מהעותק הזה, ככל הנראה משום שהוא פועל כמנהל מערכת. יש לצאת ממנו דרך התפריט שלו ואז לפתוח שוב את העותק הזה.",
			"lock_failed", "Windows סירבה לנעילה שמבטיחה הפעלה של Ergoptia אחד בלבד, ולכן העותק הזה לא הופעל. יש לפתוח אותו שוב`; אם ההודעה חוזרת, יש להפעיל מחדש את המחשב.",
			"still_running", "Ergoptia כבר פועל ולא נסגר בזמן, ולכן העותק הזה לא הופעל. יש לצאת מ-Ergoptia דרך התפריט שלו ואז לפתוח שוב את העותק הזה.",
			"unidentified", "עותק אחר של Ergoptia פועל, אך לא ניתן היה לזהות אותו בוודאות ולכן הוא לא התבקש להיסגר. יש לצאת ממנו דרך התפריט שלו ואז לפתוח שוב את העותק הזה."),
		"ar", Map(
			"clone", "يتشارك Ergoptia ونُسخه المستنسخة عبر App Cloner لوحة مفاتيح واحدة، لذلك لا يمكن تشغيل أكثر من واحد في الوقت نفسه. أغلق النسخة قيد التشغيل من قائمتها، ثم افتح هذه مرة أخرى.",
			"denied", "ترفض نسخة Ergoptia قيد التشغيل طلبات هذه النسخة، على الأرجح لأنها تعمل بصلاحيات المسؤول. أغلقها من قائمتها، ثم افتح هذه النسخة مرة أخرى.",
			"lock_failed", "رفض Windows القفل الذي يضمن تشغيل نسخة واحدة من Ergoptia، لذلك لم تبدأ هذه النسخة. افتحها مرة أخرى، وإذا ظهرت هذه الرسالة مجددًا فأعد تشغيل الكمبيوتر.",
			"still_running", "Ergoptia قيد التشغيل بالفعل ولم يُغلق في الوقت المناسب، لذلك لم تبدأ هذه النسخة. أغلق Ergoptia من قائمته، ثم افتح هذه النسخة مرة أخرى.",
			"unidentified", "هناك نسخة أخرى من Ergoptia قيد التشغيل، لكن تعذّر التعرف عليها بشكل مؤكد، لذلك لم يُطلب منها الإغلاق. أغلقها من قائمتها، ثم افتح هذه النسخة مرة أخرى."),
		"hi", Map(
			"clone", "Ergoptia और उसके App Cloner क्लोन एक ही कीबोर्ड साझा करते हैं, इसलिए एक समय में केवल एक चल सकता है। जो चल रहा है उसे उसके मेनू से बंद करें, फिर इसे दोबारा खोलें।",
			"denied", "Ergoptia की चल रही प्रति इस प्रति के अनुरोध अस्वीकार कर रही है, संभवतः क्योंकि वह व्यवस्थापक के रूप में चल रही है। उसे उसके मेनू से बंद करें, फिर यह प्रति दोबारा खोलें।",
			"lock_failed", "Windows ने वह लॉक अस्वीकार कर दिया जो केवल एक Ergoptia चलने देता है, इसलिए यह प्रति शुरू नहीं हुई। इसे दोबारा खोलें`; यह संदेश फिर आए तो कंप्यूटर पुनः आरंभ करें।",
			"still_running", "Ergoptia पहले से चल रहा है और समय पर बंद नहीं हुआ, इसलिए यह प्रति शुरू नहीं हुई। Ergoptia को उसके मेनू से बंद करें, फिर यह प्रति दोबारा खोलें।",
			"unidentified", "Ergoptia की एक और प्रति चल रही है, लेकिन उसकी पक्की पहचान नहीं हो सकी, इसलिए उसे बंद होने को नहीं कहा गया। उसे उसके मेनू से बंद करें, फिर यह प्रति दोबारा खोलें।"),
		"zh", Map(
			"clone", "Ergoptia 与其 App Cloner 克隆共用一个键盘，因此同一时间只能运行一个。请从菜单中退出正在运行的那个，然后重新打开这个。",
			"denied", "正在运行的 Ergoptia 副本拒绝了此副本的请求，很可能是因为它以管理员身份运行。请从其菜单中退出，然后重新打开此副本。",
			"lock_failed", "Windows 拒绝了确保只运行一个 Ergoptia 的锁，因此此副本没有启动。请重新打开；如果此消息再次出现，请重新启动计算机。",
			"still_running", "Ergoptia 已在运行且未能及时退出，因此此副本没有启动。请从 Ergoptia 的菜单中退出，然后重新打开此副本。",
			"unidentified", "Ergoptia 的另一个副本正在运行，但无法确切识别，因此没有要求它退出。请从其菜单中退出，然后重新打开此副本。"),
		"ja", Map(
			"clone", "Ergoptia と App Cloner で作成したクローンは 1 つのキーボードを共有するため、同時に実行できるのは 1 つだけです。実行中のものをメニューから終了し、これをもう一度開いてください。",
			"denied", "実行中の Ergoptia は、このコピーからの要求を拒否しています。管理者として実行されている可能性があります。そのコピーをメニューから終了し、このコピーをもう一度開いてください。",
			"lock_failed", "Ergoptia を 1 つだけ実行するためのロックを Windows が拒否したため、このコピーは起動しませんでした。もう一度開いてください。このメッセージが再び表示される場合は、コンピューターを再起動してください。",
			"still_running", "Ergoptia はすでに実行中で、時間内に終了しなかったため、このコピーは起動しませんでした。Ergoptia をメニューから終了し、このコピーをもう一度開いてください。",
			"unidentified", "Ergoptia の別のコピーが実行中ですが、確実に特定できなかったため、終了を要求しませんでした。そのコピーをメニューから終了し、このコピーをもう一度開いてください。"),
		"ko", Map(
			"clone", "Ergoptia과(와) App Cloner 복제본은 하나의 키보드를 공유하므로 한 번에 하나만 실행할 수 있습니다. 실행 중인 것을 메뉴에서 종료한 다음 이것을 다시 여세요.",
			"denied", "실행 중인 Ergoptia 사본이 이 사본의 요청을 거부합니다. 관리자 권한으로 실행 중이기 때문일 가능성이 큽니다. 메뉴에서 그 사본을 종료한 다음 이 사본을 다시 여세요.",
			"lock_failed", "하나의 Ergoptia만 실행되도록 하는 잠금을 Windows가 거부하여 이 사본이 시작되지 않았습니다. 다시 열어 보고, 이 메시지가 다시 나타나면 컴퓨터를 다시 시작하세요.",
			"still_running", "Ergoptia이(가) 이미 실행 중이며 제시간에 종료되지 않아 이 사본이 시작되지 않았습니다. 메뉴에서 Ergoptia을(를) 종료한 다음 이 사본을 다시 여세요.",
			"unidentified", "Ergoptia의 다른 사본이 실행 중이지만 확실하게 식별할 수 없어 종료를 요청하지 않았습니다. 메뉴에서 그 사본을 종료한 다음 이 사본을 다시 여세요."))
	Code := StrLower(SubStr(Language, 1, 2))
	; The shipped Norwegian catalogue covers both written forms.
	if Code == "nb" || Code == "nn"
		Code := "no"
	return Messages[Messages.Has(Code) ? Code : "en"][Name]
}

// common/ui/_generated/onboarding_catalogue.js

// ==========================================
// AUTO-GENERATED — do not edit manually
// Source: apps/ergoptia/src/common/settings/data/features/manifest.toml [onboarding]
// Run: npm run codegen:onboarding-catalogue
// ==========================================

// The first-run wizard pages as page data. A page cannot read the manifest,
// so it loads this script before script.js, which renders it.
(function (global) {
	'use strict';

	global.ONBOARDING_CATALOGUE = {
		"schema_version": 1,
		"order": [
			"tap_holds",
			"shortcuts",
			"gestures",
			"keyboard_layout",
			"hotstrings",
			"typography",
			"llm",
			"metrics"
		],
		"value_separator": "➔",
		"texts": {
			"hotstrings/autocorrection.toml": {
				"ar": "تصحيح تلقائي",
				"cs": "Automatická oprava",
				"da": "Autokorrektur",
				"de": "Autokorrektur",
				"en": "Autocorrection",
				"es": "Autocorrección",
				"fr": "Autocorrection",
				"he": "תיקון אוטומטי",
				"hi": "स्वत: सुधार",
				"it": "Correzione automatica",
				"ja": "自動修正",
				"ko": "자동 수정",
				"nl": "Autocorrectie",
				"no": "Autokorrektur",
				"pl": "Autokorekta",
				"pt": "Autocorreção",
				"ru": "Автокоррекция",
				"sv": "Autokorrigering",
				"tr": "Otomatik düzeltme",
				"uk": "Автовиправлення",
				"zh": "自动纠错"
			},
			"hotstrings/autocorrection.toml#brands_consumer": {
				"ar": "العلامات التجارية والخدمات الاستهلاكية",
				"cs": "Spotřebitelské značky a služby",
				"da": "Forbrugermærker og -tjenester",
				"de": "Verbrauchermarken und -dienste",
				"en": "Consumer brands and services",
				"es": "Marcas y servicios de consumo",
				"fr": "Marques et services grand public",
				"he": "מותגים ושירותים לצרכנים",
				"hi": "उपभोक्ता ब्रांड और सेवाएँ",
				"it": "Marchi e servizi di largo consumo",
				"ja": "一般向けブランドとサービス",
				"ko": "소비자 브랜드 및 서비스",
				"nl": "Consumentenmerken en -diensten",
				"no": "Forbrukermerker og -tjenester",
				"pl": "Marki i usługi konsumenckie",
				"pt": "Marcas e serviços de consumo",
				"ru": "Потребительские бренды и сервисы",
				"sv": "Konsumentvarumärken och tjänster",
				"tr": "Tüketici markaları ve hizmetleri",
				"uk": "Споживчі бренди та сервіси",
				"zh": "消费品牌和服务"
			},
			"hotstrings/autocorrection.toml#brands_dev": {
				"ar": "البرمجيات وأدوات التطوير",
				"cs": "Software a vývojové nástroje",
				"da": "Software og udviklingsværktøjer",
				"de": "Software und Entwicklungswerkzeuge",
				"en": "Software and development tools",
				"es": "Software y herramientas de desarrollo",
				"fr": "Logiciels et outils de développement",
				"he": "תוכנה וכלי פיתוח",
				"hi": "सॉफ़्टवेयर और विकास उपकरण",
				"it": "Software e strumenti di sviluppo",
				"ja": "ソフトウェアと開発ツール",
				"ko": "소프트웨어 및 개발 도구",
				"nl": "Software en ontwikkeltools",
				"no": "Programvare og utviklingsverktøy",
				"pl": "Oprogramowanie i narzędzia programistyczne",
				"pt": "Software e ferramentas de desenvolvimento",
				"ru": "Программы и инструменты разработки",
				"sv": "Programvara och utvecklingsverktyg",
				"tr": "Yazılımlar ve geliştirme araçları",
				"uk": "Програми та інструменти розробки",
				"zh": "软件和开发工具"
			},
			"hotstrings/autocorrection.toml#brands_risky": {
				"ar": "أسماء هي أيضًا كلمات شائعة",
				"cs": "Názvy, které jsou zároveň běžnými slovy",
				"da": "Navne, der også er almindelige ord",
				"de": "Namen, die auch gängige Wörter sind",
				"en": "Names that are also common words",
				"es": "Nombres que también son palabras comunes",
				"fr": "Noms qui sont aussi des mots courants",
				"he": "שמות שהם גם מילים נפוצות",
				"hi": "नाम जो सामान्य शब्द भी हैं",
				"it": "Nomi che sono anche parole comuni",
				"ja": "一般的な単語でもある名前",
				"ko": "일반 단어이기도 한 이름",
				"nl": "Namen die ook gewone woorden zijn",
				"no": "Navn som også er vanlige ord",
				"pl": "Nazwy, które są też zwykłymi słowami",
				"pt": "Nomes que também são palavras comuns",
				"ru": "Названия, которые также являются обычными словами",
				"sv": "Namn som också är vanliga ord",
				"tr": "Aynı zamanda yaygın kelime olan adlar",
				"uk": "Назви, які також є звичайними словами",
				"zh": "同时也是常用词的名称"
			},
			"hotstrings/autocorrection.toml#acronyms_tech": {
				"ar": "الاختصارات التقنية",
				"cs": "Technické akronymy",
				"da": "Tekniske akronymer",
				"de": "Technische Akronyme",
				"en": "Technical acronyms",
				"es": "Siglas técnicas",
				"fr": "Sigles techniques",
				"he": "ראשי תיבות טכניים",
				"hi": "तकनीकी परिवर्णी शब्द",
				"it": "Sigle tecniche",
				"ja": "技術系の頭字語",
				"ko": "기술 두문자어",
				"nl": "Technische acroniemen",
				"no": "Tekniske akronymer",
				"pl": "Akronimy techniczne",
				"pt": "Siglas técnicas",
				"ru": "Технические аббревиатуры",
				"sv": "Tekniska akronymer",
				"tr": "Teknik akronimler",
				"uk": "Технічні абревіатури",
				"zh": "技术首字母缩写"
			},
			"hotstrings/autocorrection.toml#acronyms_general": {
				"ar": "الاختصارات الدولية",
				"cs": "Mezinárodní akronymy",
				"da": "Internationale akronymer",
				"de": "Internationale Akronyme",
				"en": "International acronyms",
				"es": "Siglas internacionales",
				"fr": "Sigles internationaux",
				"he": "ראשי תיבות בינלאומיים",
				"hi": "अंतरराष्ट्रीय परिवर्णी शब्द",
				"it": "Sigle internazionali",
				"ja": "国際的な頭字語",
				"ko": "국제 두문자어",
				"nl": "Internationale acroniemen",
				"no": "Internasjonale akronymer",
				"pl": "Akronimy międzynarodowe",
				"pt": "Siglas internacionais",
				"ru": "Международные аббревиатуры",
				"sv": "Internationella akronymer",
				"tr": "Uluslararası akronimler",
				"uk": "Міжнародні абревіатури",
				"zh": "国际首字母缩写"
			},
			"hotstrings/autocorrection.toml#media": {
				"ar": "وسائل الإعلام",
				"cs": "Média",
				"da": "Medier",
				"de": "Medien",
				"en": "Media",
				"es": "Medios de comunicación",
				"fr": "Médias",
				"he": "כלי תקשורת",
				"hi": "मीडिया",
				"it": "Mezzi di comunicazione",
				"ja": "メディア",
				"ko": "미디어",
				"nl": "Nieuwsmedia",
				"no": "Medier",
				"pl": "Środki przekazu",
				"pt": "Mídia",
				"ru": "СМИ",
				"sv": "Medier",
				"tr": "Medya",
				"uk": "ЗМІ",
				"zh": "媒体"
			},
			"hotstrings/autocorrection.toml#data_science": {
				"ar": "علم البيانات",
				"cs": "Datová věda",
				"da": "Datavidenskab",
				"de": "Data Science",
				"en": "Data science",
				"es": "Ciencia de datos",
				"fr": "Data science",
				"he": "מדע הנתונים",
				"hi": "डेटा साइंस",
				"it": "Scienza dei dati",
				"ja": "データサイエンス",
				"ko": "데이터 과학",
				"nl": "Datawetenschap",
				"no": "Datavitenskap",
				"pl": "Nauka o danych",
				"pt": "Ciência de dados",
				"ru": "Наука о данных",
				"sv": "Data science",
				"tr": "Veri bilimi",
				"uk": "Наука про дані",
				"zh": "数据科学"
			},
			"hotstrings/autocorrection.toml#typesetting": {
				"ar": "التنضيد (LaTeX)",
				"cs": "Sazba (LaTeX)",
				"da": "Typografi (LaTeX)",
				"de": "Textsatz (LaTeX)",
				"en": "Typesetting (LaTeX)",
				"es": "Composición tipográfica (LaTeX)",
				"fr": "Composition (LaTeX)",
				"he": "סדר דפוס (LaTeX)",
				"hi": "टाइपसेटिंग (LaTeX)",
				"it": "Composizione tipografica (LaTeX)",
				"ja": "組版（LaTeX）",
				"ko": "조판(LaTeX)",
				"nl": "Zetwerk (LaTeX)",
				"no": "Sats (LaTeX)",
				"pl": "Skład tekstu (LaTeX)",
				"pt": "Composição tipográfica (LaTeX)",
				"ru": "Вёрстка (LaTeX)",
				"sv": "Typsättning (LaTeX)",
				"tr": "Dizgi (LaTeX)",
				"uk": "Верстка (LaTeX)",
				"zh": "排版（LaTeX）"
			},
			"hotstrings/magickey.toml": {
				"ar": "مفتاح ★ وتوسيع النص",
				"cs": "Klávesa ★ a rozšíření textu",
				"da": "★-tast og tekstudvidelse",
				"de": "★-Taste und Texterweiterung",
				"en": "★ key and text expansion",
				"es": "Tecla ★ y expansión de texto",
				"fr": "Touche ★ et expansion de texte",
				"he": "מקש ★ והרחבת טקסט",
				"hi": "★ कुंजी और टेक्स्ट विस्तार",
				"it": "Tasto ★ e espansione testo",
				"ja": "★キーとテキスト展開",
				"ko": "★ 키와 텍스트 확장",
				"nl": "★-toets en tekstuitbreiding",
				"no": "★-tast og tekstutvidelse",
				"pl": "Klawisz ★ i rozszerzenie tekstu",
				"pt": "Tecla ★ e expansão de texto",
				"ru": "Клавиша ★ и расширение текста",
				"sv": "★-tangent och textutvidgning",
				"tr": "★ tuşu ve metin genişletme",
				"uk": "Клавіша ★ та розширення тексту",
				"zh": "★ 键与文本扩展"
			},
			"layouts/registry/ergopti/hotstrings/repeatcorrections.toml#repeat_corrections": {
				"ar": "تصحيح الإيجابيات الكاذبة لمفتاح ★ التكرار (ê→u)",
				"cs": "Opravy falešných pozitiv opakované klávesy ★ (ê→u)",
				"da": "★ gentast falsk positiv rettelser (ê→u)",
				"de": "Fehlpositivkorrekturen der ★-Wiederholtaste (ê→u)",
				"en": "★ repeat key false positive fixes (ê→u)",
				"es": "Correcciones de falsos positivos de la tecla ★ repetir (ê→u)",
				"fr": "Corrections de faux positifs de la touche ★ répétition (ê→u)",
				"he": "תיקוני חיובי שווא של מקש ★ חוזר (ê→u)",
				"hi": "★ रिपीट कुंजी के गलत-सकारात्मक सुधार (ê→u)",
				"it": "Correzioni falsi positivi tasto ★ ripeti (ê→u)",
				"ja": "★ リピートキー誤検知修正 (ê→u)",
				"ko": "★ 반복 키 오탐 수정 (ê→u)",
				"nl": "★ herhaaltoets fout-positief correcties (ê→u)",
				"no": "★ gjenta-tast falsk positiv rettelser (ê→u)",
				"pl": "Poprawki fałszywych pozytywów klawisza ★ powtórz (ê→u)",
				"pt": "Correções de falsos positivos da tecla ★ repetir (ê→u)",
				"ru": "Исправления ложных срабатываний клавиши ★ повтор (ê→u)",
				"sv": "★ upprepningstangent falskt positiva korrigeringar (ê→u)",
				"tr": "★ tekrar tuşu yanlış pozitif düzeltmeleri (ê→u)",
				"uk": "Виправлення хибно-позитивних спрацювань клавіші ★ повтор (ê→u)",
				"zh": "★ 重复键假阳性修正 (ê→u)"
			},
			"hotstrings/magickey.toml#text_expansion_brands": {
				"ar": "العلامات التجارية عبر ★: gh★ = GitHub, yt★ = YouTube, …",
				"cs": "Značky přes ★: gh★ = GitHub, yt★ = YouTube, …",
				"da": "Mærker med ★: gh★ = GitHub, yt★ = YouTube, …",
				"de": "Marken mit ★: gh★ = GitHub, yt★ = YouTube, …",
				"en": "Brands with ★: gh★ = GitHub, yt★ = YouTube, …",
				"es": "Marcas con ★: gh★ = GitHub, yt★ = YouTube, …",
				"fr": "Marques par ★ : gh★ = GitHub, yt★ = YouTube, …",
				"he": "מותגים עם ★: gh★ = GitHub, yt★ = YouTube, …",
				"hi": "★ से ब्रांड: gh★ = GitHub, yt★ = YouTube, …",
				"it": "Marchi con ★: gh★ = GitHub, yt★ = YouTube, …",
				"ja": "★ でブランド名：gh★ = GitHub, yt★ = YouTube, …",
				"ko": "★로 브랜드 입력: gh★ = GitHub, yt★ = YouTube, …",
				"nl": "Merken met ★: gh★ = GitHub, yt★ = YouTube, …",
				"no": "Merker med ★: gh★ = GitHub, yt★ = YouTube, …",
				"pl": "Marki przez ★: gh★ = GitHub, yt★ = YouTube, …",
				"pt": "Marcas com ★: gh★ = GitHub, yt★ = YouTube, …",
				"ru": "Бренды через ★: gh★ = GitHub, yt★ = YouTube, …",
				"sv": "Varumärken med ★: gh★ = GitHub, yt★ = YouTube, …",
				"tr": "★ ile markalar: gh★ = GitHub, yt★ = YouTube, …",
				"uk": "Бренди через ★: gh★ = GitHub, yt★ = YouTube, …",
				"zh": "用 ★ 输入品牌：gh★ = GitHub，yt★ = YouTube，…"
			},
			"hotstrings/magickey.toml#text_expansion_git": {
				"ar": "اختصارات Git والبرمجة: gpo★ = git push origin, pr★ = pull request, …",
				"cs": "Zkratky pro Git a kód: gpo★ = git push origin, pr★ = pull request, …",
				"da": "Forkortelser til Git og kode: gpo★ = git push origin, pr★ = pull request, …",
				"de": "Git- und Code-Abkürzungen: gpo★ = git push origin, pr★ = pull request, …",
				"en": "Git and code abbreviations: gpo★ = git push origin, pr★ = pull request, …",
				"es": "Abreviaturas de Git y código: gpo★ = git push origin, pr★ = pull request, …",
				"fr": "Abréviations Git et code : gpo★ = git push origin, pr★ = pull request, …",
				"he": "קיצורי Git וקוד: gpo★ = git push origin, pr★ = pull request, …",
				"hi": "Git और कोड संक्षिप्त रूप: gpo★ = git push origin, pr★ = pull request, …",
				"it": "Abbreviazioni Git e codice: gpo★ = git push origin, pr★ = pull request, …",
				"ja": "Git とコードの略語：gpo★ = git push origin, pr★ = pull request, …",
				"ko": "Git 및 코드 약어: gpo★ = git push origin, pr★ = pull request, …",
				"nl": "Git- en code-afkortingen: gpo★ = git push origin, pr★ = pull request, …",
				"no": "Forkortelser for Git og kode: gpo★ = git push origin, pr★ = pull request, …",
				"pl": "Skróty Git i kodu: gpo★ = git push origin, pr★ = pull request, …",
				"pt": "Abreviações de Git e código: gpo★ = git push origin, pr★ = pull request, …",
				"ru": "Сокращения для Git и кода: gpo★ = git push origin, pr★ = pull request, …",
				"sv": "Förkortningar för Git och kod: gpo★ = git push origin, pr★ = pull request, …",
				"tr": "Git ve kod kısaltmaları: gpo★ = git push origin, pr★ = pull request, …",
				"uk": "Скорочення для Git і коду: gpo★ = git push origin, pr★ = pull request, …",
				"zh": "Git 和代码缩写：gpo★ = git push origin，pr★ = pull request，…"
			},
			"hotstrings/magickey.toml#text_expansion_symbols": {
				"ar": "توسيع النص بالرموز: -->★ = ➜, (v)★ = ✓, …",
				"cs": "Rozšíření textu symboly: -->★ = ➜, (v)★ = ✓, …",
				"da": "Symbol tekstudvidelse: -->★ = ➜, (v)★ = ✓, …",
				"de": "Symbol-Texterweiterung: -->★ = ➜, (v)★ = ✓, …",
				"en": "Symbol text expansion: -->★ = ➜, (v)★ = ✓, …",
				"es": "Expansión de texto con símbolos: -->★ = ➜, (v)★ = ✓, …",
				"fr": "Expansion de texte Symboles : -->★ = ➜, (v)★ = ✓, …",
				"he": "הרחבת טקסט סמלים: -->★ = ➜, (v)★ = ✓, …",
				"hi": "प्रतीक टेक्स्ट विस्तार: -->★ = ➜, (v)★ = ✓, …",
				"it": "Espansione testo simboli: -->★ = ➜, (v)★ = ✓, …",
				"ja": "記号テキスト展開：-->★ = ➜, (v)★ = ✓, …",
				"ko": "기호 텍스트 확장: -->★ = ➜, (v)★ = ✓, …",
				"nl": "Symbool tekstuitbreiding: -->★ = ➜, (v)★ = ✓, …",
				"no": "Symbol tekstutvidelse: -->★ = ➜, (v)★ = ✓, …",
				"pl": "Rozszerzenie tekstu symbolami: -->★ = ➜, (v)★ = ✓, …",
				"pt": "Expansão de texto com símbolos: -->★ = ➜, (v)★ = ✓, …",
				"ru": "Расширение текста символами: -->★ = ➜, (v)★ = ✓, …",
				"sv": "Symbol textutvidgning: -->★ = ➜, (v)★ = ✓, …",
				"tr": "Sembol metin genişletme: -->★ = ➜, (v)★ = ✓, …",
				"uk": "Розширення тексту символами: -->★ = ➜, (v)★ = ✓, …",
				"zh": "符号文本扩展：-->★ = ➜，(v)★ = ✓，…"
			},
			"hotstrings/magickey.toml#text_expansion_symbols_typst": {
				"ar": "توسيع نص رموز Typst: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"cs": "Typst symbolové rozšíření textu: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"da": "Typst symbol tekstudvidelse: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"de": "Typst-Symbol-Texterweiterung: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"en": "Typst symbol text expansion: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"es": "Expansión de texto con símbolos Typst: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"fr": "Expansion de texte Symboles Typst : $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"he": "הרחבת טקסט סמלי Typst: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"hi": "Typst प्रतीक टेक्स्ट विस्तार: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"it": "Espansione testo simboli Typst: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"ja": "Typst記号テキスト展開：$eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"ko": "Typst 기호 텍스트 확장: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"nl": "Typst symbool tekstuitbreiding: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"no": "Typst symbol tekstutvidelse: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"pl": "Typst rozszerzenie tekstu symbolami: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"pt": "Expansão de texto com símbolos Typst: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"ru": "Расширение текста символами Typst: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"sv": "Typst symbol textutvidgning: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"tr": "Typst sembol metin genişletme: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"uk": "Розширення тексту символами Typst: $eq.not$ = ≠, $PP$ = ℙ, $integral$ = ∫ …",
				"zh": "Typst 符号文本扩展：$eq.not$ = ≠，$PP$ = ℙ，$integral$ = ∫ …"
			},
			"hotstrings/magickey.toml#text_expansion_emoji_shortcodes": {
				"ar": "الرموز التعبيرية بالرمز: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"cs": "Emoji podle kódu: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"da": "Emoji med kode: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"de": "Emojis per Kürzel: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"en": "Emoji by code: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"es": "Emojis por código: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"fr": "Émojis par code : :tada:→🎉, :fete:→🎉, :+1:→👍",
				"he": "אימוג׳י לפי קוד: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"hi": "कोड से इमोजी: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"it": "Emoji per codice: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"ja": "コードで絵文字：:tada:→🎉, :fete:→🎉, :+1:→👍",
				"ko": "코드로 이모지: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"nl": "Emoji via code: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"no": "Emoji med kode: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"pl": "Emoji według kodu: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"pt": "Emojis por código: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"ru": "Эмодзи по коду: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"sv": "Emoji med kod: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"tr": "Koda göre emoji: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"uk": "Емодзі за кодом: :tada:→🎉, :fete:→🎉, :+1:→👍",
				"zh": "按代码输入表情：:tada:→🎉, :fete:→🎉, :+1:→👍"
			},
			"hotstrings/magickey.toml#text_expansion_superscripts": {
				"ar": "الأرقام العلوية والسفلية: m^2→m², CO:sub2:→CO₂",
				"cs": "Horní a dolní indexy: m^2→m², CO:sub2:→CO₂",
				"da": "Hævet og sænket skrift: m^2→m², CO:sub2:→CO₂",
				"de": "Hoch- und Tiefstellung: m^2→m², CO:sub2:→CO₂",
				"en": "Superscripts and subscripts: m^2→m², CO:sub2:→CO₂",
				"es": "Superíndices y subíndices: m^2→m², CO:sub2:→CO₂",
				"fr": "Exposants et indices : m^2→m², CO:ind2:→CO₂",
				"he": "כתב עילי ותחתי: m^2→m², CO:sub2:→CO₂",
				"hi": "सुपरस्क्रिप्ट और सबस्क्रिप्ट: m^2→m², CO:sub2:→CO₂",
				"it": "Apici e pedici: m^2→m², CO:sub2:→CO₂",
				"ja": "上付き・下付き文字：m^2→m², CO:sub2:→CO₂",
				"ko": "위 첨자와 아래 첨자: m^2→m², CO:sub2:→CO₂",
				"nl": "Superscript en subscript: m^2→m², CO:sub2:→CO₂",
				"no": "Hevet og senket skrift: m^2→m², CO:sub2:→CO₂",
				"pl": "Indeksy górne i dolne: m^2→m², CO:sub2:→CO₂",
				"pt": "Sobrescritos e subscritos: m^2→m², CO:sub2:→CO₂",
				"ru": "Верхние и нижние индексы: m^2→m², CO:sub2:→CO₂",
				"sv": "Upphöjt och nedsänkt: m^2→m², CO:sub2:→CO₂",
				"tr": "Üst ve alt simgeler: m^2→m², CO:sub2:→CO₂",
				"uk": "Верхні та нижні індекси: m^2→m², CO:sub2:→CO₂",
				"zh": "上标和下标：m^2→m², CO:sub2:→CO₂"
			},
			"layouts/registry/ergopti/hotstrings/distancesreduction.toml": {
				"ar": "تقليل المسافات",
				"cs": "Snížení vzdáleností",
				"da": "Afstandsreduktion",
				"de": "Distanzreduktion",
				"en": "Distance reduction",
				"es": "Reducción de distancias",
				"fr": "Réduction des distances",
				"he": "הפחתת מרחקים",
				"hi": "दूरी में कमी",
				"it": "Riduzione delle distanze",
				"ja": "距離削減",
				"ko": "거리 감소",
				"nl": "Afstandsreductie",
				"no": "Avstandsreduksjon",
				"pl": "Redukcja odległości",
				"pt": "Redução de distâncias",
				"ru": "Уменьшение расстояний",
				"sv": "Avståndsminskning",
				"tr": "Mesafe azaltma",
				"uk": "Зменшення відстаней",
				"zh": "距离减少"
			},
			"layouts/registry/ergopti/hotstrings/distancesreduction.toml#qu": {
				"ar": "Q تصبح QU عند اتباعها بحرف علة: qa = qua, qo = quo, …",
				"cs": "Q se stává QU, když následuje samohláska: qa = qua, qo = quo, …",
				"da": "Q bliver QU efterfulgt af en vokal: qa = qua, qo = quo, …",
				"de": "Q wird zu QU, wenn ein Vokal folgt: qa = qua, qo = quo, …",
				"en": "Q becomes QU when followed by a vowel: qa = qua, qo = quo, …",
				"es": "Q se convierte en QU ante vocal: qa = qua, qo = quo, …",
				"fr": "Q devient QU quand elle est suivie d’une voyelle : qa = qua, qo = quo, …",
				"he": "Q הופך ל-QU כשאחריה תנועה: qa = qua, qo = quo, …",
				"hi": "Q के बाद स्वर आने पर QU बन जाता है: qa = qua, qo = quo, …",
				"it": "Q diventa QU davanti a vocale: qa = qua, qo = quo, …",
				"ja": "Qの後に母音が来るとQUになる：qa = qua, qo = quo, …",
				"ko": "Q 뒤에 모음이 오면 QU가 됨: qa = qua, qo = quo, …",
				"nl": "Q wordt QU gevolgd door een klinker: qa = qua, qo = quo, …",
				"no": "Q blir QU etterfulgt av vokal: qa = qua, qo = quo, …",
				"pl": "Q staje się QU przed samogłoską: qa = qua, qo = quo, …",
				"pt": "Q torna-se QU antes de vogal: qa = qua, qo = quo, …",
				"ru": "Q становится QU перед гласной: qa = qua, qo = quo, …",
				"sv": "Q blir QU följt av vokal: qa = qua, qo = quo, …",
				"tr": "Q, ünlüden önce QU olur: qa = qua, qo = quo, …",
				"uk": "Q стає QU перед голосною: qa = qua, qo = quo, …",
				"zh": "Q 后接元音变为 QU：qa = qua，qo = quo，…"
			},
			"layouts/registry/ergopti/hotstrings/distancesreduction.toml#comma_j": {
				"ar": "فاصلة + حرف علة تعطي J: ,a = ja, ,o = jo, ,’ = j’, …",
				"cs": "Čárka + Samohláska dává J: ,a = ja, ,o = jo, ,’ = j’, …",
				"da": "Komma + Vokal giver J: ,a = ja, ,o = jo, ,’ = j’, …",
				"de": "Komma + Vokal ergibt J: ,a = ja, ,o = jo, ,’ = j’, …",
				"en": "Comma + Vowel gives J: ,a = ja, ,o = jo, ,’ = j’, …",
				"es": "Coma + Vocal da J: ,a = ja, ,o = jo, ,’ = j’, …",
				"fr": "Virgule + Voyelle donne J : ,a = ja, ,o = jo, ,’ = j’, …",
				"he": "פסיק + תנועה נותן J: ,a = ja, ,o = jo, ,’ = j’, …",
				"hi": "अल्पविराम + स्वर J देता है: ,a = ja, ,o = jo, ,’ = j’, …",
				"it": "Virgola + Vocale dà J: ,a = ja, ,o = jo, ,’ = j’, …",
				"ja": "カンマ + 母音 = J：,a = ja, ,o = jo, ,’ = j’, …",
				"ko": "쉼표 + 모음 = J: ,a = ja, ,o = jo, ,’ = j’, …",
				"nl": "Komma + Klinker geeft J: ,a = ja, ,o = jo, ,’ = j’, …",
				"no": "Komma + Vokal gir J: ,a = ja, ,o = jo, ,’ = j’, …",
				"pl": "Przecinek + Samogłoska daje J: ,a = ja, ,o = jo, ,’ = j’, …",
				"pt": "Vírgula + Vogal dá J: ,a = ja, ,o = jo, ,’ = j’, …",
				"ru": "Запятая + Гласная даёт J: ,a = ja, ,o = jo, ,’ = j’, …",
				"sv": "Komma + Vokal ger J: ,a = ja, ,o = jo, ,’ = j’, …",
				"tr": "Virgül + Ünlü J verir: ,a = ja, ,o = jo, ,’ = j’, …",
				"uk": "Кома + Голосна дає J: ,a = ja, ,o = jo, ,’ = j’, …",
				"zh": "逗号 + 元音 = J：,a = ja，,o = jo，,’ = j’，…"
			},
			"layouts/registry/ergopti/hotstrings/distancesreduction.toml#comma_far_letters": {
				"ar": "الفاصلة تكتب حروفاً بعيدة: ,è=z و ,y=k و ,c=ç و ,x=où و ,s=q",
				"cs": "Čárka píše excentriky: ,è=z a ,y=k a ,c=ç a ,x=où a ,s=q",
				"da": "Komma skriver eksentriske bogstaver: ,è=z og ,y=k og ,c=ç og ,x=où og ,s=q",
				"de": "Komma tippt außermittige Buchstaben: ,è=z und ,y=k und ,c=ç und ,x=où und ,s=q",
				"en": "Comma types eccentric letters: ,è=z and ,y=k and ,c=ç and ,x=où and ,s=q",
				"es": "La coma escribe letras excéntricas: ,è=z y ,y=k y ,c=ç y ,x=où y ,s=q",
				"fr": "Virgule permet de taper des lettres excentrées : ,è=z et ,y=k et ,c=ç et ,x=où et ,s=q",
				"he": "פסיק מקליד אותיות רחוקות: ,è=z ו-,y=k ו-,c=ç ו-,x=où ו-,s=q",
				"hi": "अल्पविराम दूर के अक्षर टाइप करता है: ,è=z और ,y=k और ,c=ç और ,x=où और ,s=q",
				"it": "La virgola scrive lettere eccentriche: ,è=z e ,y=k e ,c=ç e ,x=où e ,s=q",
				"ja": "カンマが遠い文字を入力：,è=z、,y=k、,c=ç、,x=où、,s=q",
				"ko": "쉼표가 먼 문자를 입력: ,è=z 및 ,y=k 및 ,c=ç 및 ,x=où 및 ,s=q",
				"nl": "Komma typt verre letters: ,è=z en ,y=k en ,c=ç en ,x=où en ,s=q",
				"no": "Komma skriver eksentriske bokstaver: ,è=z og ,y=k og ,c=ç og ,x=où og ,s=q",
				"pl": "Przecinek wpisuje odległe litery: ,è=z i ,y=k i ,c=ç i ,x=où i ,s=q",
				"pt": "A vírgula escreve letras excêntricas: ,è=z e ,y=k e ,c=ç e ,x=où e ,s=q",
				"ru": "Запятая вводит далёкие буквы: ,è=z и ,y=k и ,c=ç и ,x=où и ,s=q",
				"sv": "Komma skriver excentriskt placerade bokstäver: ,è=z och ,y=k och ,c=ç och ,x=où och ,s=q",
				"tr": "Virgül uzak harfleri yazar: ,è=z ve ,y=k ve ,c=ç ve ,x=où ve ,s=q",
				"uk": "Кома вводить далекі літери: ,è=z та ,y=k та ,c=ç та ,x=où та ,s=q",
				"zh": "逗号输入偏远字母：,è=z 和 ,y=k 和 ,c=ç 和 ,x=où 和 ,s=q"
			},
			"layouts/registry/ergopti/hotstrings/distancesreduction.toml#dead_key_e_circumflex": {
				"ar": "Ê متبوعة بحرف تعمل كمفتاح ميت: êo = ô, êu = û, ês = ß…",
				"cs": "Ê následované písmenem funguje jako mrtvá klávesa: êo = ô, êu = û, ês = ß…",
				"da": "Ê efterfulgt af et bogstav fungerer som en dead key: êo = ô, êu = û, ês = ß…",
				"de": "Ê gefolgt von einem Buchstaben wirkt als Tottaste: êo = ô, êu = û, ês = ß…",
				"en": "Ê followed by a letter acts as a dead key: êo = ô, êu = û, ês = ß…",
				"es": "Ê seguido de una letra actúa como tecla muerta: êo = ô, êu = û, ês = ß…",
				"fr": "Ê suivi d’une lettre agit comme une touche morte : êo = ô, êu = û, ês = ß…",
				"he": "Ê אחרי אות פועלת כמקש מת: êo = ô, êu = û, ês = ß…",
				"hi": "Ê के बाद अक्षर डेड की की तरह काम करता है: êo = ô, êu = û, ês = ß…",
				"it": "Ê seguita da una lettera agisce come tasto morto: êo = ô, êu = û, ês = ß…",
				"ja": "Ê の後に文字が続くとデッドキーとして機能：êo = ô, êu = û, ês = ß…",
				"ko": "Ê 뒤에 문자가 오면 데드키로 작동: êo = ô, êu = û, ês = ß…",
				"nl": "Ê gevolgd door een letter werkt als dode toets: êo = ô, êu = û, ês = ß…",
				"no": "Ê etterfulgt av en bokstav fungerer som en dead key: êo = ô, êu = û, ês = ß…",
				"pl": "Ê po którym następuje litera działa jak martwy klawisz: êo = ô, êu = û, ês = ß…",
				"pt": "Ê seguido de uma letra funciona como tecla morta: êo = ô, êu = û, ês = ß…",
				"ru": "Ê после буквы работает как мёртвая клавиша: êo = ô, êu = û, ês = ß…",
				"sv": "Ê följt av en bokstav fungerar som en dead key: êo = ô, êu = û, ês = ß…",
				"tr": "Ê’nin ardından gelen harf ölü tuş gibi davranır: êo = ô, êu = û, ês = ß…",
				"uk": "Ê після літери працює як мертва клавіша: êo = ô, êu = û, ês = ß…",
				"zh": "Ê 后接字母作为死键：êo = ô，êu = û，ês = ß…"
			},
			"layouts/registry/ergopti/hotstrings/distancesreduction.toml#e_circumflex_e": {
				"ar": "Ê متبوعة بـ E تعطي Œ",
				"cs": "Ê následované E dává Œ",
				"da": "Ê efterfulgt af E giver Œ",
				"de": "Ê gefolgt von E ergibt Œ",
				"en": "Ê followed by E gives Œ",
				"es": "Ê seguido de E da Œ",
				"fr": "Ê suivi de E donne Œ",
				"he": "Ê אחרי E נותן Œ",
				"hi": "Ê के बाद E आने पर Œ मिलता है",
				"it": "Ê seguita da E dà Œ",
				"ja": "Ê の後にEが来るとŒになる",
				"ko": "Ê 뒤에 E가 오면 Œ가 됨",
				"nl": "Ê gevolgd door E geeft Œ",
				"no": "Ê etterfulgt av E gir Œ",
				"pl": "Ê po którym następuje E daje Œ",
				"pt": "Ê seguido de E dá Œ",
				"ru": "Ê после E даёт Œ",
				"sv": "Ê följt av E ger Œ",
				"tr": "Ê'nin ardından E gelirse Œ olur",
				"uk": "Ê після E дає Œ",
				"zh": "Ê 后接 E 得 Œ"
			},
			"layouts/registry/ergopti/hotstrings/distancesreduction.toml#space_around_symbols": {
				"ar": "أضف مسافة قبل وبعد الرموز الناتجة عن التداول وبعد مفتاح [où]",
				"cs": "Přidat mezeru před a za symboly z rolování a za klávesu [où]",
				"da": "Tilføj mellemrum før og efter symboler fra rolls og efter [où]-tasten",
				"de": "Leerzeichen vor und nach durch Läufe erzeugten Symbolen sowie nach der [où]-Taste",
				"en": "Add a space before and after symbols produced by rolls, and after the [où] key",
				"es": "Añade espacio antes y después de los símbolos generados por rodamientos y tras la tecla [où]",
				"fr": "Ajouter un espace avant et après les symboles obtenus par rolls ainsi qu’après la touche [où]",
				"he": "הוסף רווח לפני ואחרי סמלים שנוצרו על ידי גלגולים ואחרי מקש [où]",
				"hi": "रोल्स से बने प्रतीकों के आगे और पीछे और [où] कुंजी के बाद स्पेस जोड़ें",
				"it": "Aggiunge spazio prima e dopo i simboli prodotti dalle rollate e dopo il tasto [où]",
				"ja": "ロールで生成された記号の前後と[où]キーの後にスペースを追加",
				"ko": "롤로 생성된 기호 앞뒤와 [où] 키 뒤에 공백 추가",
				"nl": "Voeg spatie toe voor en na symbolen van rolls en na de [où]-toets",
				"no": "Legg til mellomrom før og etter symboler fra rolls og etter [où]-tasten",
				"pl": "Dodaj spację przed i po symbolach z rolad i po klawiszu [où]",
				"pt": "Adicionar espaço antes e depois dos símbolos das rolagens e após a tecla [où]",
				"ru": "Добавить пробел до и после символов перекатов и после клавиши [où]",
				"sv": "Lägg till mellanslag före och efter symboler från rolls och efter [où]-tangenten",
				"tr": "Rolls’tan üretilen sembollerin önüne ve arkasına ve [où] tuşundan sonra boşluk ekle",
				"uk": "Додати пробіл до і після символів перекатів та після клавіші [où]",
				"zh": "在连击产生的符号前后添加空格，以及在 [où] 键后添加空格"
			},
			"layouts/registry/ergopti/hotstrings/sfbsreduction.toml": {
				"ar": "تقليل SFBs",
				"cs": "Redukce SFBs",
				"da": "SFB-reduktion",
				"de": "SFB-Reduktion",
				"en": "SFB reduction",
				"es": "Reducción de SFBs",
				"fr": "Réduction des SFBs",
				"he": "הפחתת SFBs",
				"hi": "SFB कमी",
				"it": "Riduzione SFBs",
				"ja": "SFB削減",
				"ko": "SFB 감소",
				"nl": "SFB-reductie",
				"no": "SFB-reduksjon",
				"pl": "Redukcja SFBs",
				"pt": "Redução de SFBs",
				"ru": "Снижение SFBs",
				"sv": "SFB-reduktion",
				"tr": "SFB azaltma",
				"uk": "Зменшення SFBs",
				"zh": "SFB 减少"
			},
			"layouts/registry/ergopti/hotstrings/sfbsreduction.toml#comma": {
				"ar": "فاصلة + صامت يصحح SFBs كثيرة: ,t = pt، ,d = ds، ,p = xp، …",
				"cs": "Čárka + Souhláska opravuje mnoho SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"da": "Komma + Konsonant retter mange SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"de": "Komma + Konsonant korrigiert viele SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"en": "Comma + Consonant fixes many SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"es": "Coma + Consonante corrige muchos SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"fr": "Virgule + Consonne corrige de très nombreux SFBs : ,t = pt, ,d= ds, ,p = xp, …",
				"he": "פסיק + עיצור מתקן SFBs רבים: ,t = pt, ,d = ds, ,p = xp, …",
				"hi": "अल्पविराम + व्यंजन कई SFBs ठीक करता है: ,t = pt, ,d = ds, ,p = xp, …",
				"it": "Virgola + Consonante corregge molti SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"ja": "カンマ + 子音が多くのSFBを修正：,t = pt, ,d = ds, ,p = xp, …",
				"ko": "쉼표 + 자음이 많은 SFB를 수정: ,t = pt, ,d = ds, ,p = xp, …",
				"nl": "Komma + Medeklinker corrigeert veel SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"no": "Komma + Konsonant retter mange SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"pl": "Przecinek + Spółgłoska poprawia wiele SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"pt": "Vírgula + Consoante corrige muitos SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"ru": "Запятая + Согласная исправляет многие SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"sv": "Komma + Konsonant rättar många SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"tr": "Virgül + Ünsüz çok sayıda SFBs düzeltir: ,t = pt, ,d = ds, ,p = xp, …",
				"uk": "Кома + Приголосна виправляє багато SFBs: ,t = pt, ,d = ds, ,p = xp, …",
				"zh": "逗号 + 辅音修正大量 SFB：,t = pt，,d = ds，,p = xp，…"
			},
			"layouts/registry/ergopti/hotstrings/sfbsreduction.toml#e_circ": {
				"ar": "Ê + مفتاح اليد اليسرى يصحح 1 SFB: éê = eo",
				"cs": "Ê + klávesa levé ruky opravuje 1 SFB: éê = eo",
				"da": "Ê + venstrehåndstast retter 1 SFB: éê = eo",
				"de": "Ê + Linke-Hand-Taste korrigiert 1 SFB: éê = eo",
				"en": "Ê + left-hand key fixes 1 SFB: éê = eo",
				"es": "Ê + tecla de la mano izquierda corrige 1 SFB: éê = eo",
				"fr": "Ê + touche sur la main gauche corrige 1 SFB : éê = eo",
				"he": "Ê + מקש יד שמאל מתקן 1 SFB: éê = eo",
				"hi": "Ê + बाएं हाथ की कुंजी 1 SFB ठीक करती है: éê = eo",
				"it": "Ê + tasto della mano sinistra corregge 1 SFB: éê = eo",
				"ja": "Ê + 左手キーが1つのSFBを修正：éê = eo",
				"ko": "Ê + 왼손 키가 1개의 SFB를 수정: éê = eo",
				"nl": "Ê + linkerhandtoets corrigeert 1 SFB: éê = eo",
				"no": "Ê + venstrehandstast retter 1 SFB: éê = eo",
				"pl": "Ê + klawisz lewej ręki poprawia 1 SFB: éê = eo",
				"pt": "Ê + tecla da mão esquerda corrige 1 SFB: éê = eo",
				"ru": "Ê + клавиша левой руки исправляет 1 SFB: éê = eo",
				"sv": "Ê + vänsterhandstangent rättar 1 SFB: éê = eo",
				"tr": "Ê + sol el tuşu 1 SFB düzeltir: éê = eo",
				"uk": "Ê + клавіша лівої руки виправляє 1 SFB: éê = eo",
				"zh": "Ê + 左手键修正 1 个 SFB：éê = eo"
			},
			"layouts/registry/ergopti/hotstrings/sfbsreduction.toml#e_grave": {
				"ar": "È + مفتاح Y يصحح 2 SFBs: èy = aî و yè = â",
				"cs": "È + klávesa Y opravuje 2 SFBs: èy = aî a yè = â",
				"da": "È + Y-tast retter 2 SFBs: èy = aî og yè = â",
				"de": "È + Y-Taste korrigiert 2 SFBs: èy = aî und yè = â",
				"en": "È + Y key fixes 2 SFBs: èy = aî and yè = â",
				"es": "È + tecla Y corrige 2 SFBs: èy = aî y yè = â",
				"fr": "È + touche Y corrige 2 SFBs : èy = aî et yè = â",
				"he": "È + מקש Y מתקן 2 SFBs: èy = aî ו-yè = â",
				"hi": "È + Y कुंजी 2 SFBs ठीक करती है: èy = aî और yè = â",
				"it": "È + tasto Y corregge 2 SFBs: èy = aî e yè = â",
				"ja": "È + Yキーが2つのSFBを修正：èy = aî、yè = â",
				"ko": "È + Y키가 2개의 SFB를 수정: èy = aî 및 yè = â",
				"nl": "È + Y-toets corrigeert 2 SFBs: èy = aî en yè = â",
				"no": "È + Y-tast retter 2 SFBs: èy = aî og yè = â",
				"pl": "È + klawisz Y poprawia 2 SFBs: èy = aî i yè = â",
				"pt": "È + tecla Y corrige 2 SFBs: èy = aî e yè = â",
				"ru": "È + клавиша Y исправляет 2 SFBs: èy = aî и yè = â",
				"sv": "È + Y-tangent rättar 2 SFBs: èy = aî och yè = â",
				"tr": "È + Y tuşu 2 SFBs düzeltir: èy = aî ve yè = â",
				"uk": "È + клавіша Y виправляє 2 SFBs: èy = aî та yè = â",
				"zh": "È + Y 键修正 2 个 SFB：èy = aî 和 yè = â"
			},
			"layouts/registry/ergopti/hotstrings/sfbsreduction.toml#bu": {
				"ar": "À + ★/U يصحح 2 SFBs: à★ = bu و àu = ub",
				"cs": "À + ★/U opravuje 2 SFBs: à★ = bu a àu = ub",
				"da": "À + ★/U retter 2 SFBs: à★ = bu og àu = ub",
				"de": "À + ★/U korrigiert 2 SFBs: à★ = bu und àu = ub",
				"en": "À + ★/U fixes 2 SFBs: à★ = bu and àu = ub",
				"es": "À + ★/U corrige 2 SFBs: à★ = bu y àu = ub",
				"fr": "À + ★/U corrige 2 SFBs : à★ = bu et àu = ub",
				"he": "À + ★/U מתקן 2 SFBs: à★ = bu ו-àu = ub",
				"hi": "À + ★/U 2 SFBs ठीक करता है: à★ = bu और àu = ub",
				"it": "À + ★/U corregge 2 SFBs: à★ = bu e àu = ub",
				"ja": "À + ★/U が2つのSFBを修正：à★ = bu、àu = ub",
				"ko": "À + ★/U가 2개의 SFB를 수정: à★ = bu 및 àu = ub",
				"nl": "À + ★/U corrigeert 2 SFBs: à★ = bu en àu = ub",
				"no": "À + ★/U retter 2 SFBs: à★ = bu og àu = ub",
				"pl": "À + ★/U poprawia 2 SFBs: à★ = bu i àu = ub",
				"pt": "À + ★/U corrige 2 SFBs: à★ = bu e àu = ub",
				"ru": "À + ★/U исправляет 2 SFBs: à★ = bu и àu = ub",
				"sv": "À + ★/U rättar 2 SFBs: à★ = bu och àu = ub",
				"tr": "À + ★/U 2 SFBs düzeltir: à★ = bu ve àu = ub",
				"uk": "À + ★/U виправляє 2 SFBs: à★ = bu та àu = ub",
				"zh": "À + ★/U 修正 2 个 SFB：à★ = bu 和 àu = ub"
			},
			"layouts/registry/ergopti/hotstrings/sfbsreduction.toml#i_e_acute": {
				"ar": "À + É يصحح 2 SFBs: éà = ié و àé = éi",
				"cs": "À + É opravuje 2 SFBs: éà = ié a àé = éi",
				"da": "À + É retter 2 SFBs: éà = ié og àé = éi",
				"de": "À + É korrigiert 2 SFBs: éà = ié und àé = éi",
				"en": "À + É fixes 2 SFBs: éà = ié and àé = éi",
				"es": "À + É corrige 2 SFBs: éà = ié y àé = éi",
				"fr": "À + É corrige 2 SFBs : éà = ié et àé = éi",
				"he": "À + É מתקן 2 SFBs: éà = ié ו-àé = éi",
				"hi": "À + É 2 SFBs ठीक करता है: éà = ié और àé = éi",
				"it": "À + É corregge 2 SFBs: éà = ié e àé = éi",
				"ja": "À + É が2つのSFBを修正：éà = ié、àé = éi",
				"ko": "À + É가 2개의 SFB를 수정: éà = ié 및 àé = éi",
				"nl": "À + É corrigeert 2 SFBs: éà = ié en àé = éi",
				"no": "À + É retter 2 SFBs: éà = ié og àé = éi",
				"pl": "À + É poprawia 2 SFBs: éà = ié i àé = éi",
				"pt": "À + É corrige 2 SFBs: éà = ié e àé = éi",
				"ru": "À + É исправляет 2 SFBs: éà = ié и àé = éi",
				"sv": "À + É rättar 2 SFBs: éà = ié och àé = éi",
				"tr": "À + É 2 SFBs düzeltir: éà = ié ve àé = éi",
				"uk": "À + É виправляє 2 SFBs: éà = ié та àé = éi",
				"zh": "À + É 修正 2 个 SFB：éà = ié 和 àé = éi"
			},
			"layouts/registry/ergopti/hotstrings/rolls.toml": {
				"ar": "تداول",
				"cs": "Rolování",
				"da": "Rolls",
				"de": "Läufe",
				"en": "Rolls",
				"es": "Rodamientos",
				"fr": "Roulements",
				"he": "גלגולים",
				"hi": "रोल्स",
				"it": "Rollate",
				"ja": "ロール",
				"ko": "롤",
				"nl": "Rolbewegingen",
				"no": "Rolls",
				"pl": "Rolady",
				"pt": "Rolagens",
				"ru": "Перекаты",
				"sv": "Rolls",
				"tr": "Yuvarlamalar",
				"uk": "Перекати",
				"zh": "连击"
			},
			"layouts/registry/ergopti/hotstrings/rolls.toml#english_words": {
				"ar": "إبقاء الكلمات الإنجليزية كما تُكتب رغم التداول: ship's وpresident's وQatar",
				"cs": "Nechat anglická slova tak, jak jsou napsána, i při rolování: ship's, president's, Qatar",
				"da": "Behold engelske ord, som de er skrevet, trods rolls: ship's, president's, Qatar",
				"de": "Englische Wörter trotz der Läufe wie getippt lassen: ship's, president's, Qatar",
				"en": "Keep English words as typed despite the rolls: ship's, president's, Qatar",
				"es": "Dejar las palabras inglesas tal como se escriben pese a los roles: ship's, president's, Qatar",
				"fr": "Garder les mots anglais tels quels malgré les roulements : ship's, president's, Qatar",
				"he": "להשאיר מילים באנגלית כפי שהוקלדו למרות הגלגולים: ship's, president's, Qatar",
				"hi": "रोल्स के बावजूद अंग्रेज़ी शब्द जैसे लिखे वैसे ही रखें: ship's, president's, Qatar",
				"it": "Lasciare le parole inglesi come digitate nonostante le rollate: ship's, president's, Qatar",
				"ja": "ロールを使っても英単語は入力したままにする: ship's、president's、Qatar",
				"ko": "롤을 사용해도 영어 단어를 입력한 그대로 유지: ship's, president's, Qatar",
				"nl": "Engelse woorden laten zoals getypt, ondanks de rolbewegingen: ship's, president's, Qatar",
				"no": "Behold engelske ord slik de skrives, til tross for rolls: ship's, president's, Qatar",
				"pl": "Zostawiaj angielskie słowa tak, jak je wpisano, mimo rolad: ship's, president's, Qatar",
				"pt": "Manter as palavras inglesas como digitadas, apesar das rolagens: ship's, president's, Qatar",
				"ru": "Оставлять английские слова как набраны, несмотря на перекаты: ship's, president's, Qatar",
				"sv": "Behåll engelska ord som de skrivs trots rolls: ship's, president's, Qatar",
				"tr": "Yuvarlamalara rağmen İngilizce sözcükleri yazıldığı gibi bırak: ship's, president's, Qatar",
				"uk": "Залишати англійські слова як набрано, попри перекати: ship's, president's, Qatar",
				"zh": "使用连击时英文单词保持原样：ship's、president's、Qatar"
			},
			"hotstrings/french/autocorrection.toml": {
				"ar": "تصحيح تلقائي",
				"cs": "Automatická oprava",
				"da": "Autokorrektur",
				"de": "Autokorrektur",
				"en": "Autocorrection",
				"es": "Autocorrección",
				"fr": "Autocorrection",
				"he": "תיקון אוטומטי",
				"hi": "स्वत: सुधार",
				"it": "Correzione automatica",
				"ja": "自動修正",
				"ko": "자동 수정",
				"nl": "Autocorrectie",
				"no": "Autokorrektur",
				"pl": "Autokorekta",
				"pt": "Autocorreção",
				"ru": "Автокоррекция",
				"sv": "Autokorrigering",
				"tr": "Otomatik düzeltme",
				"uk": "Автовиправлення",
				"zh": "自动纠错"
			},
			"hotstrings/french/autocorrection.toml#circumflex": {
				"ar": "علامة الإطالة التلقائية",
				"cs": "Automatická stříška",
				"da": "Automatisk cirkumfleks",
				"de": "Automatischer Zirkumflex",
				"en": "Automatic circumflex accent",
				"es": "Acento circunflejo automático",
				"fr": "Accent circonflexe automatique",
				"he": "סירקומפלקס אוטומטי",
				"hi": "स्वचालित सर्कमफ़्लेक्स चिह्न",
				"it": "Accento circonflesso automatico",
				"ja": "サーカムフレックスの自動入力",
				"ko": "곡절 악센트 자동 입력",
				"nl": "Automatisch accent circonflexe",
				"no": "Automatisk cirkumfleks",
				"pl": "Automatyczny akcent cyrkumfleks",
				"pt": "Acento circunflexo automático",
				"ru": "Автоматический циркумфлекс",
				"sv": "Automatisk cirkumflex",
				"tr": "Otomatik şapka işareti",
				"uk": "Автоматичний циркумфлекс",
				"zh": "自动添加扬抑符"
			},
			"hotstrings/french/autocorrection.toml#forgotten_accents": {
				"ar": "العلامات المنسية: etait → était, apres → après",
				"cs": "Zapomenutá diakritika: etait → était, apres → après",
				"da": "Glemte accenter: etait → était, apres → après",
				"de": "Vergessene Akzente: etait → était, apres → après",
				"en": "Forgotten accents: etait → était, apres → après",
				"es": "Acentos olvidados: etait → était, apres → après",
				"fr": "Accents oubliés : etait → était, apres → après",
				"he": "סימני הטעמה שנשכחו: etait → était, apres → après",
				"hi": "छूटे हुए उच्चारण चिह्न: etait → était, apres → après",
				"it": "Accenti dimenticati: etait → était, apres → après",
				"ja": "入力し忘れたアクセント：etait → était, apres → après",
				"ko": "빠뜨린 악센트: etait → était, apres → après",
				"nl": "Vergeten accenten: etait → était, apres → après",
				"no": "Glemte aksenter: etait → était, apres → après",
				"pl": "Pominięte znaki diakrytyczne: etait → était, apres → après",
				"pt": "Acentos esquecidos: etait → était, apres → après",
				"ru": "Пропущенные диакритические знаки: etait → était, apres → après",
				"sv": "Glömda accenter: etait → était, apres → après",
				"tr": "Unutulan aksanlar: etait → était, apres → après",
				"uk": "Пропущені діакритичні знаки: etait → était, apres → après",
				"zh": "漏打的重音符号：etait → était, apres → après"
			},
			"hotstrings/french/autocorrection.toml#diaeresis": {
				"ar": "علامة التفريق التلقائية",
				"cs": "Automatické trema",
				"da": "Automatisk trema",
				"de": "Automatisches Trema",
				"en": "Automatic diaeresis",
				"es": "Diéresis automática",
				"fr": "Tréma automatique",
				"he": "דיארזיס אוטומטי",
				"hi": "स्वचालित डायरेसिस",
				"it": "Dieresi automatica",
				"ja": "トレマの自動入力",
				"ko": "분음 부호 자동 입력",
				"nl": "Automatisch trema",
				"no": "Automatisk trema",
				"pl": "Automatyczna diereza",
				"pt": "Trema automático",
				"ru": "Автоматическая трема",
				"sv": "Automatiskt trema",
				"tr": "Otomatik iki nokta (trema)",
				"uk": "Автоматична трема",
				"zh": "自动添加分音符"
			},
			"hotstrings/french/autocorrection.toml#ligature_oe": {
				"ar": "الحرف المركب œ",
				"cs": "Ligatura œ",
				"da": "Ligatur œ",
				"de": "Ligatur œ",
				"en": "œ ligature",
				"es": "Ligadura œ",
				"fr": "Ligature œ",
				"he": "צירוף האותיות œ",
				"hi": "œ संयुक्ताक्षर",
				"it": "Legatura œ",
				"ja": "合字 œ",
				"ko": "합자 œ",
				"nl": "Ligatuur œ",
				"no": "Ligatur œ",
				"pl": "Ligatura œ",
				"pt": "Ligadura œ",
				"ru": "Лигатура œ",
				"sv": "Ligatur œ",
				"tr": "œ bitişik harfi",
				"uk": "Лігатура œ",
				"zh": "œ 连字"
			},
			"hotstrings/french/autocorrection.toml#proper_names": {
				"ar": "الأسماء والبلدان والمدن ذات العلامات",
				"cs": "Jména, země a města s diakritikou",
				"da": "Fornavne, lande og byer med accent",
				"de": "Vornamen, Länder und Städte mit Akzent",
				"en": "Accented first names, countries and cities",
				"es": "Nombres, países y ciudades con acento",
				"fr": "Prénoms, pays et villes accentués",
				"he": "שמות פרטיים, מדינות וערים עם סימנים",
				"hi": "उच्चारण चिह्न वाले नाम, देश और शहर",
				"it": "Nomi, paesi e città accentati",
				"ja": "アクセント付きの人名・国名・都市名",
				"ko": "악센트가 있는 이름, 국가, 도시",
				"nl": "Voornamen, landen en steden met accent",
				"no": "Fornavn, land og byer med aksent",
				"pl": "Imiona, kraje i miasta ze znakami diakrytycznymi",
				"pt": "Nomes, países e cidades acentuados",
				"ru": "Имена, страны и города с диакритикой",
				"sv": "Förnamn, länder och städer med accent",
				"tr": "Aksanlı adlar, ülkeler ve şehirler",
				"uk": "Імена, країни та міста з діакритикою",
				"zh": "带重音的人名、国家和城市"
			},
			"hotstrings/french/autocorrection.toml#acronyms": {
				"ar": "الاختصارات الفرنسية",
				"cs": "Francouzské akronymy",
				"da": "Franske akronymer",
				"de": "Französische Akronyme",
				"en": "French acronyms",
				"es": "Siglas francesas",
				"fr": "Sigles français",
				"he": "ראשי תיבות בצרפתית",
				"hi": "फ़्रेंच परिवर्णी शब्द",
				"it": "Sigle francesi",
				"ja": "フランス語の頭字語",
				"ko": "프랑스어 두문자어",
				"nl": "Franse acroniemen",
				"no": "Franske akronymer",
				"pl": "Francuskie akronimy",
				"pt": "Siglas francesas",
				"ru": "Французские аббревиатуры",
				"sv": "Franska akronymer",
				"tr": "Fransızca akronimler",
				"uk": "Французькі абревіатури",
				"zh": "法语首字母缩写"
			},
			"hotstrings/french/autocorrection.toml#circumflex_ambiguous": {
				"ar": "علامة الإطالة في الكلمات الملتبسة",
				"cs": "Stříška u víceznačných slov",
				"da": "Cirkumfleks på tvetydige ord",
				"de": "Zirkumflex bei mehrdeutigen Wörtern",
				"en": "Circumflex on ambiguous words",
				"es": "Circunflejo en palabras ambiguas",
				"fr": "Circonflexe sur mots ambigus",
				"he": "סירקומפלקס במילים דו־משמעיות",
				"hi": "अस्पष्ट शब्दों पर सर्कमफ़्लेक्स",
				"it": "Circonflesso su parole ambigue",
				"ja": "曖昧な単語へのサーカムフレックス",
				"ko": "모호한 단어의 곡절 악센트",
				"nl": "Accent circonflexe op dubbelzinnige woorden",
				"no": "Cirkumfleks på tvetydige ord",
				"pl": "Cyrkumfleks w wyrazach niejednoznacznych",
				"pt": "Circunflexo em palavras ambíguas",
				"ru": "Циркумфлекс в неоднозначных словах",
				"sv": "Cirkumflex på tvetydiga ord",
				"tr": "Belirsiz kelimelerde şapka işareti",
				"uk": "Циркумфлекс у неоднозначних словах",
				"zh": "歧义词的扬抑符"
			},
			"hotstrings/french/autocorrection.toml#forgotten_accents_shared": {
				"ar": "العلامات المنسية في كلمات مشتركة مع لغة أخرى: deja → déjà, tres → très",
				"cs": "Zapomenutá diakritika u slov společných s jiným jazykem: deja → déjà, tres → très",
				"da": "Glemte accenter på ord, der deles med et andet sprog: deja → déjà, tres → très",
				"de": "Vergessene Akzente bei Wörtern, die es auch in anderen Sprachen gibt: deja → déjà, tres → très",
				"en": "Forgotten accents on words shared with another language: deja → déjà, tres → très",
				"es": "Acentos olvidados en palabras comunes con otro idioma: deja → déjà, tres → très",
				"fr": "Accents oubliés sur des mots communs avec une autre langue : deja → déjà, tres → très",
				"he": "סימני הטעמה שנשכחו במילים המשותפות לשפה אחרת: deja → déjà, tres → très",
				"hi": "दूसरी भाषा में भी मौजूद शब्दों के छूटे उच्चारण चिह्न: deja → déjà, tres → très",
				"it": "Accenti dimenticati su parole comuni con un’altra lingua: deja → déjà, tres → très",
				"ja": "他言語にもある単語のアクセント忘れ：deja → déjà, tres → très",
				"ko": "다른 언어에도 있는 단어의 빠뜨린 악센트: deja → déjà, tres → très",
				"nl": "Vergeten accenten op woorden die ook in een andere taal bestaan: deja → déjà, tres → très",
				"no": "Glemte aksenter på ord som deles med et annet språk: deja → déjà, tres → très",
				"pl": "Pominięte znaki w słowach wspólnych z innym językiem: deja → déjà, tres → très",
				"pt": "Acentos esquecidos em palavras comuns a outra língua: deja → déjà, tres → très",
				"ru": "Пропущенные знаки в словах, общих с другим языком: deja → déjà, tres → très",
				"sv": "Glömda accenter på ord som delas med ett annat språk: deja → déjà, tres → très",
				"tr": "Başka bir dille ortak sözcüklerde unutulan aksanlar: deja → déjà, tres → très",
				"uk": "Пропущені знаки у словах, спільних з іншою мовою: deja → déjà, tres → très",
				"zh": "与其他语言同形词的漏打重音：deja → déjà, tres → très"
			},
			"hotstrings/french/autocorrection.toml#foreign_words": {
				"ar": "كلمات أجنبية ذات علامات",
				"cs": "Cizí slova s diakritikou",
				"da": "Fremmedord med accent",
				"de": "Fremdwörter mit Akzent",
				"en": "Accented foreign words",
				"es": "Palabras extranjeras con acento",
				"fr": "Mots étrangers accentués",
				"he": "מילים לועזיות עם סימנים",
				"hi": "उच्चारण चिह्न वाले विदेशी शब्द",
				"it": "Parole straniere accentate",
				"ja": "アクセント付きの外来語",
				"ko": "악센트가 있는 외래어",
				"nl": "Buitenlandse woorden met accent",
				"no": "Fremmedord med aksent",
				"pl": "Obce wyrazy ze znakami diakrytycznymi",
				"pt": "Palavras estrangeiras acentuadas",
				"ru": "Иностранные слова с диакритикой",
				"sv": "Främmande ord med accent",
				"tr": "Aksanlı yabancı kelimeler",
				"uk": "Іншомовні слова з діакритикою",
				"zh": "带重音的外来词"
			},
			"hotstrings/french/autocorrection.toml#elision": {
				"ar": "الحذف (الإدغام) بفاصلة عليا مطبعية: l' = l’, ju' = jusqu’, …",
				"cs": "Elize s typografickým apostrofem: l' = l’, ju' = jusqu’, …",
				"da": "Elisioner med typografisk apostrof: l' = l’, ju' = jusqu’, …",
				"de": "Elisionen mit typografischem Apostroph: l' = l’, ju' = jusqu’, …",
				"en": "Elisions with a typographic apostrophe: l' = l’, ju' = jusqu’, …",
				"es": "Elisiones con apóstrofo tipográfico: l' = l’, ju' = jusqu’, …",
				"fr": "Élisions à l’apostrophe typographique : l' = l’, ju' = jusqu’, …",
				"he": "השמטות (אליזיה) עם גרש טיפוגרפי: l' = l’, ju' = jusqu’, …",
				"hi": "टाइपोग्राफ़िक एपॉस्ट्रॉफ़ी के साथ लोप (एलिज़न): l' = l’, ju' = jusqu’, …",
				"it": "Elisioni con apostrofo tipografico: l' = l’, ju' = jusqu’, …",
				"ja": "タイポグラフィックアポストロフィによるエリジオン：l' = l’, ju' = jusqu’, …",
				"ko": "타이포그래피 아포스트로피를 쓴 모음 생략: l' = l’, ju' = jusqu’, …",
				"nl": "Elisies met typografische apostrof: l' = l’, ju' = jusqu’, …",
				"no": "Elisjoner med typografisk apostrof: l' = l’, ju' = jusqu’, …",
				"pl": "Elizje z apostrofem typograficznym: l' = l’, ju' = jusqu’, …",
				"pt": "Elisões com apóstrofo tipográfico: l' = l’, ju' = jusqu’, …",
				"ru": "Элизии с типографским апострофом: l' = l’, ju' = jusqu’, …",
				"sv": "Elisioner med typografisk apostrof: l' = l’, ju' = jusqu’, …",
				"tr": "Ünlü düşmesinde tipografik kesme işareti: l' = l’, ju' = jusqu’, …",
				"uk": "Елізії з типографським апострофом: l' = l’, ju' = jusqu’, …",
				"zh": "使用印刷体撇号的元音省略：l' = l’，ju' = jusqu’，…"
			},
			"hotstrings/french/autocorrection.toml#typos": {
				"ar": "الأخطاء المطبعية",
				"cs": "Překlepy",
				"da": "Tastefejl",
				"de": "Tippfehler",
				"en": "Typos",
				"es": "Errores tipográficos",
				"fr": "Fautes de frappe",
				"he": "שגיאות הקלדה",
				"hi": "टाइपिंग की गलतियाँ",
				"it": "Errori di battitura",
				"ja": "タイプミス",
				"ko": "오타",
				"nl": "Typefouten",
				"no": "Skrivefeil",
				"pl": "Literówki",
				"pt": "Erros de digitação",
				"ru": "Опечатки",
				"sv": "Skrivfel",
				"tr": "Yazım hataları",
				"uk": "Друкарські помилки",
				"zh": "打字错误"
			},
			"hotstrings/french/autocorrection.toml#symbol_spacing": {
				"ar": "مسافة بعد الرمز",
				"cs": "Mezera za symbolem",
				"da": "Mellemrum efter symbol",
				"de": "Leerzeichen nach Symbol",
				"en": "Space after a symbol",
				"es": "Espacio tras un símbolo",
				"fr": "Espace après symbole",
				"he": "רווח אחרי סמל",
				"hi": "प्रतीक के बाद स्पेस",
				"it": "Spazio dopo un simbolo",
				"ja": "記号の後のスペース",
				"ko": "기호 뒤 공백",
				"nl": "Spatie na symbool",
				"no": "Mellomrom etter symbol",
				"pl": "Spacja po symbolu",
				"pt": "Espaço após símbolo",
				"ru": "Пробел после символа",
				"sv": "Mellanslag efter symbol",
				"tr": "Simgeden sonra boşluk",
				"uk": "Пробіл після символу",
				"zh": "符号后的空格"
			},
			"hotstrings/french/autocorrection.toml#ou": {
				"ar": "كتابة [où ] ثم نقطة أو فاصلة تحذف تلقائياً المسافة المضافة مسبقاً",
				"cs": "Psaní [où ] a pak tečky nebo čárky automaticky odstraní dříve přidanou mezeru",
				"da": "Tastning af [où ] efterfulgt af punktum eller komma fjerner automatisk det tidligere tilføjede mellemrum",
				"de": "Tippen von [où ] gefolgt von Punkt oder Komma entfernt automatisch das zuvor eingefügte Leerzeichen",
				"en": "Typing [où ] then a period or comma automatically removes the previously added space",
				"es": "Escribir [où ] y luego un punto o coma elimina automáticamente el espacio añadido",
				"fr": "Taper [où ] puis un point ou une virgule supprime automatiquement l’espace ajouté avant",
				"he": "הקלדת [où ] ואחריה נקודה או פסיק מוחקת אוטומטית את הרווח שנוסף קודם",
				"hi": "[où ] टाइप करने के बाद पूर्णविराम या अल्पविराम पहले जोड़ी गई स्पेस अपने आप हटा देता है",
				"it": "Digitare [où ] poi un punto o virgola rimuove automaticamente lo spazio precedentemente aggiunto",
				"ja": "[où ] を入力後にピリオドやカンマを入力すると、前に追加されたスペースが自動的に削除される",
				"ko": "[où ]를 입력한 후 마침표나 쉼표를 입력하면 이전에 추가된 공백이 자동으로 제거됨",
				"nl": "Het typen van [où ] gevolgd door een punt of komma verwijdert automatisch de eerder toegevoegde spatie",
				"no": "Tastning av [où ] etterfulgt av punktum eller komma fjerner automatisk det tidligere tillagte mellomrommet",
				"pl": "Wpisanie [où ] a następnie kropki lub przecinka automatycznie usuwa wcześniej dodaną spację",
				"pt": "Escrever [où ] e depois um ponto ou vírgula remove automaticamente o espaço adicionado anteriormente",
				"ru": "Ввод [où ] и затем точки или запятой автоматически удаляет ранее добавленный пробел",
				"sv": "Att skriva [où ] följt av punkt eller komma tar automatiskt bort det tidigare tillagda mellanslaget",
				"tr": "[où ] yazıp ardından nokta veya virgül yazmak önceden eklenen boşluğu otomatik olarak kaldırır",
				"uk": "Введення [où ], а потім крапки чи коми автоматично видаляє раніше доданий пробіл",
				"zh": "输入 [où ] 后接句号或逗号，自动删除前面添加的空格"
			},
			"hotstrings/french/autocorrection.toml#multiple_punctuation_marks": {
				"ar": "كتابة \"!\" أو \"?\" مرات متعددة لا تضيف مسافة غير قابلة للكسر بين الأحرف؛ a... = a…",
				"cs": "Opakované psaní \"!\" nebo \"?\" nevkládá nezalomitelnou mezeru mezi znaky; a... = a…",
				"da": "Gentagen tastning af \"!\" eller \"?\" indsætter ikke et ikke-brydende mellemrum mellem hvert tegn; a... = a…",
				"de": "Mehrfaches Tippen von \"!\" oder \"?\" fügt kein geschütztes Leerzeichen zwischen die Zeichen ein; a... = a…",
				"en": "Typing “!” or “?” several times in a row inserts no non-breaking space between them; a... = a…",
				"es": "Escribir \"!\" o \"?\" varias veces seguidas no añade espacio de no separación entre cada carácter; a... = a…",
				"fr": "Taper « ! » ou « ? » plusieurs fois d’affilée n’insère pas d’espace insécable entre eux ; a... = a…",
				"he": "הקלדת \"!\" או \"?\" מספר פעמים לא מוסיפה רווח קשיח בין כל תו; a... = a…",
				"hi": "\"!\" या \"?\" को कई बार टाइप करने पर प्रत्येक वर्ण के बीच नॉन-ब्रेकिंग स्पेस नहीं जुड़ती; a... = a…",
				"it": "Digitare \"!\" o \"?\" più volte di fila non aggiunge spazio non divisibile tra ogni carattere; a... = a…",
				"ja": "\"!\" や \"?\" を連続入力しても各文字間にノーブレークスペースは挿入されない；a... = a…",
				"ko": "\"!\" 또는 \"?\"를 여러 번 연속 입력해도 각 문자 사이에 줄바꿈 없는 공백이 삽입되지 않음; a... = a…",
				"nl": "Meerdere malen \"!\" of \"?\" typen voegt geen vaste spatie in tussen elk teken; a... = a…",
				"no": "Gjentatt skriving av \"!\" eller \"?\" setter ikke inn et ikke-brytende mellomrom mellom hvert tegn; a... = a…",
				"pl": "Wielokrotne wpisanie „!” lub „?” nie wstawia twardej spacji między znakami; a... = a…",
				"pt": "Escrever \"!\" ou \"?\" várias vezes seguidas não adiciona espaço não separável entre cada carácter; a... = a…",
				"ru": "Многократный ввод \"!\" или \"?\" не вставляет неразрывный пробел между символами; a... = a…",
				"sv": "Upprepat skrivande av \"!\" eller \"?\" infogar inte ett hårt mellanslag mellan varje tecken; a... = a…",
				"tr": "\"!\" veya \"?\" karakterini arka arkaya birden fazla yazmak karakterler arasına bölünemez boşluk eklemez; a... = a…",
				"uk": "Багаторазовий ввід \"!\" або \"?\" не вставляє нерозривний пробіл між кожним символом; a... = a…",
				"zh": "连续输入 \"!\" 或 \"?\" 不会在每个字符间插入不间断空格；a... = a…"
			},
			"hotstrings/french/autocorrection.toml#suffixes_a_chaining": {
				"ar": "تسلسل عدة لواحق، مثل aim|able|ement = aimablement",
				"cs": "Řetězit více přípon, např. aim|able|ement = aimablement",
				"da": "Kæde flere suffikser, f.eks. aim|able|ement = aimablement",
				"de": "Mehrere Suffixe verketten, z.B. aim|able|ement = aimablement",
				"en": "Chain multiple suffixes, e.g. aim|able|ement = aimablement",
				"es": "Encadenar varios sufijos, como aim|able|ement = aimablement",
				"fr": "Enchaîner plusieurs fois des suffixes, comme aim|able|ement = aimablement",
				"he": "שרשור מספר סיומות, למשל aim|able|ement = aimablement",
				"hi": "कई प्रत्ययों को क्रमबद्ध करें, जैसे aim|able|ement = aimablement",
				"it": "Concatenare più suffissi, come aim|able|ement = aimablement",
				"ja": "複数のサフィックスを連鎖させる（例：aim|able|ement = aimablement）",
				"ko": "여러 접미사 연결, 예: aim|able|ement = aimablement",
				"nl": "Meerdere achtervoegsels aan elkaar koppelen, bijv. aim|able|ement = aimablement",
				"no": "Kjede flere suffikser, f.eks. aim|able|ement = aimablement",
				"pl": "Łączyć wiele sufiksów, np. aim|able|ement = aimablement",
				"pt": "Encadear vários sufixos, como aim|able|ement = aimablement",
				"ru": "Цепочка нескольких суффиксов, напр. aim|able|ement = aimablement",
				"sv": "Kedja flera suffix, t.ex. aim|able|ement = aimablement",
				"tr": "Birden fazla son ek zincirlemek, örn. aim|able|ement = aimablement",
				"uk": "Ланцюжок кількох суфіксів, напр. aim|able|ement = aimablement",
				"zh": "连接多个后缀，如 aim|able|ement = aimablement"
			},
			"hotstrings/french/autocorrection.toml#inversion_hyphen": {
				"ar": "الواصلة في القلب",
				"cs": "Spojovník při inverzi",
				"da": "Bindestreg ved inversion",
				"de": "Bindestrich bei der Inversion",
				"en": "Hyphen in subject-verb inversion",
				"es": "Guion de la inversión",
				"fr": "Trait d’union de l’inversion",
				"he": "מקף בהיפוך",
				"hi": "कर्ता-क्रिया व्युत्क्रम में हाइफ़न",
				"it": "Trattino dell’inversione",
				"ja": "倒置のハイフン",
				"ko": "도치 구문의 하이픈",
				"nl": "Koppelteken bij inversie",
				"no": "Bindestrek ved inversjon",
				"pl": "Łącznik w inwersji",
				"pt": "Hífen da inversão",
				"ru": "Дефис при инверсии",
				"sv": "Bindestreck vid inversion",
				"tr": "Devrik yapıda kısa çizgi",
				"uk": "Дефіс в інверсії",
				"zh": "倒装句的连字符"
			},
			"hotstrings/french/autocorrection.toml#imperative_hyphen": {
				"ar": "الواصلة في صيغة الأمر",
				"cs": "Spojovník v rozkazovacím způsobu",
				"da": "Bindestreg i bydeform",
				"de": "Bindestrich beim Imperativ",
				"en": "Hyphen in imperatives",
				"es": "Guion del imperativo",
				"fr": "Trait d’union de l’impératif",
				"he": "מקף בציווי",
				"hi": "आज्ञार्थ में हाइफ़न",
				"it": "Trattino dell’imperativo",
				"ja": "命令法のハイフン",
				"ko": "명령형의 하이픈",
				"nl": "Koppelteken bij de gebiedende wijs",
				"no": "Bindestrek i imperativ",
				"pl": "Łącznik w trybie rozkazującym",
				"pt": "Hífen do imperativo",
				"ru": "Дефис в повелительном наклонении",
				"sv": "Bindestreck i imperativ",
				"tr": "Emir kipinde kısa çizgi",
				"uk": "Дефіс у наказовому способі",
				"zh": "命令式的连字符"
			},
			"hotstrings/french/autocorrection.toml#minus_apostrophe": {
				"ar": "الفاصلة العليا تعمل كواصلة: ai’je = ai-je, a’t’il = a-t-il, …",
				"cs": "Apostrof funguje jako pomlčka: ai’je = ai-je, a’t’il = a-t-il, …",
				"da": "Apostrof fungerer som bindestreg: ai’je = ai-je, a’t’il = a-t-il, …",
				"de": "Apostroph wirkt als Bindestrich: ai’je = ai-je, a’t’il = a-t-il, …",
				"en": "Apostrophe acts as a hyphen: ai’je = ai-je, a’t’il = a-t-il, …",
				"es": "El apóstrofo actúa como guion: ai’je = ai-je, a’t’il = a-t-il, …",
				"fr": "L’apostrophe sert de trait d’union : ai’je = ai-je, a’t’il = a-t-il, …",
				"he": "גרש פועל כמקף: ai’je = ai-je, a’t’il = a-t-il, …",
				"hi": "एपॉस्ट्रोफी हाइफ़न की तरह काम करती है: ai’je = ai-je, a’t’il = a-t-il, …",
				"it": "L’apostrofo funge da trattino: ai’je = ai-je, a’t’il = a-t-il, …",
				"ja": "アポストロフィがハイフンとして機能：ai’je = ai-je, a’t’il = a-t-il, …",
				"ko": "아포스트로피가 하이픈 역할: ai’je = ai-je, a’t’il = a-t-il, …",
				"nl": "Apostrof fungeert als koppelteken: ai’je = ai-je, a’t’il = a-t-il, …",
				"no": "Apostrof fungerer som bindestrek: ai’je = ai-je, a’t’il = a-t-il, …",
				"pl": "Apostrof działa jako łącznik: ai’je = ai-je, a’t’il = a-t-il, …",
				"pt": "O apóstrofo funciona como hífen: ai’je = ai-je, a’t’il = a-t-il, …",
				"ru": "Апостроф действует как дефис: ai’je = ai-je, a’t’il = a-t-il, …",
				"sv": "Apostrof fungerar som bindestreck: ai’je = ai-je, a’t’il = a-t-il, …",
				"tr": "Kesme işareti kısa çizgi gibi davranır: ai’je = ai-je, a’t’il = a-t-il, …",
				"uk": "Апостроф діє як дефіс: ai’je = ai-je, a’t’il = a-t-il, …",
				"zh": "撇号充当连字符：ai’je = ai-je，a’t’il = a-t-il，…"
			},
			"hotstrings/french/magickey.toml": {
				"ar": "مفتاح ★ وتوسيع النص",
				"cs": "Klávesa ★ a rozšíření textu",
				"da": "★-tast og tekstudvidelse",
				"de": "★-Taste und Texterweiterung",
				"en": "★ key and text expansion",
				"es": "Tecla ★ y expansión de texto",
				"fr": "Touche ★ et expansion de texte",
				"he": "מקש ★ והרחבת טקסט",
				"hi": "★ कुंजी और टेक्स्ट विस्तार",
				"it": "Tasto ★ e espansione testo",
				"ja": "★キーとテキスト展開",
				"ko": "★ 키와 텍스트 확장",
				"nl": "★-toets en tekstuitbreiding",
				"no": "★-tast og tekstutvidelse",
				"pl": "Klawisz ★ i rozszerzenie tekstu",
				"pt": "Tecla ★ e expansão de texto",
				"ru": "Клавиша ★ и расширение текста",
				"sv": "★-tangent och textutvidgning",
				"tr": "★ tuşu ve metin genişletme",
				"uk": "Клавіша ★ та розширення тексту",
				"zh": "★ 键与文本扩展"
			},
			"hotstrings/french/magickey.toml#abbreviations_everyday": {
				"ar": "اختصارات يومية: c★ = c’est, pex★ = par exemple, …",
				"cs": "Běžné zkratky: c★ = c’est, pex★ = par exemple, …",
				"da": "Hverdagsforkortelser: c★ = c’est, pex★ = par exemple, …",
				"de": "Alltagsabkürzungen: c★ = c’est, pex★ = par exemple, …",
				"en": "Everyday abbreviations: c★ = c’est, pex★ = par exemple, …",
				"es": "Abreviaturas cotidianas: c★ = c’est, pex★ = par exemple, …",
				"fr": "Abréviations du quotidien : c★ = c’est, pex★ = par exemple, …",
				"he": "קיצורים יומיומיים: c★ = c’est, pex★ = par exemple, …",
				"hi": "रोज़मर्रा के संक्षिप्त रूप: c★ = c’est, pex★ = par exemple, …",
				"it": "Abbreviazioni quotidiane: c★ = c’est, pex★ = par exemple, …",
				"ja": "日常の略語：c★ = c’est, pex★ = par exemple, …",
				"ko": "일상 약어: c★ = c’est, pex★ = par exemple, …",
				"nl": "Alledaagse afkortingen: c★ = c’est, pex★ = par exemple, …",
				"no": "Hverdagsforkortelser: c★ = c’est, pex★ = par exemple, …",
				"pl": "Skróty codzienne: c★ = c’est, pex★ = par exemple, …",
				"pt": "Abreviações do dia a dia: c★ = c’est, pex★ = par exemple, …",
				"ru": "Повседневные сокращения: c★ = c’est, pex★ = par exemple, …",
				"sv": "Vardagliga förkortningar: c★ = c’est, pex★ = par exemple, …",
				"tr": "Günlük kısaltmalar: c★ = c’est, pex★ = par exemple, …",
				"uk": "Повсякденні скорочення: c★ = c’est, pex★ = par exemple, …",
				"zh": "日常缩写：c★ = c’est, pex★ = par exemple, …"
			},
			"hotstrings/french/magickey.toml#abbreviations_work": {
				"ar": "اختصارات مهنية: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"cs": "Pracovní zkratky: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"da": "Arbejdsforkortelser: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"de": "Berufliche Abkürzungen: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"en": "Work abbreviations: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"es": "Abreviaturas profesionales: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"fr": "Abréviations professionnelles : cdt★ = cordialement, rdv★ = rendez-vous, …",
				"he": "קיצורים לעבודה: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"hi": "कार्य संबंधी संक्षिप्त रूप: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"it": "Abbreviazioni professionali: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"ja": "仕事の略語：cdt★ = cordialement, rdv★ = rendez-vous, …",
				"ko": "업무 약어: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"nl": "Werkafkortingen: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"no": "Arbeidsforkortelser: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"pl": "Skróty zawodowe: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"pt": "Abreviações profissionais: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"ru": "Рабочие сокращения: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"sv": "Arbetsförkortningar: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"tr": "İş kısaltmaları: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"uk": "Робочі скорочення: cdt★ = cordialement, rdv★ = rendez-vous, …",
				"zh": "工作缩写：cdt★ = cordialement, rdv★ = rendez-vous, …"
			},
			"hotstrings/french/magickey.toml#abbreviations_tech": {
				"ar": "اختصارات تقنية: algo★ = algorithme, config★ = configuration, …",
				"cs": "Technické zkratky: algo★ = algorithme, config★ = configuration, …",
				"da": "Tekniske forkortelser: algo★ = algorithme, config★ = configuration, …",
				"de": "Technische Abkürzungen: algo★ = algorithme, config★ = configuration, …",
				"en": "Technical abbreviations: algo★ = algorithme, config★ = configuration, …",
				"es": "Abreviaturas técnicas: algo★ = algorithme, config★ = configuration, …",
				"fr": "Abréviations techniques : algo★ = algorithme, config★ = configuration, …",
				"he": "קיצורים טכניים: algo★ = algorithme, config★ = configuration, …",
				"hi": "तकनीकी संक्षिप्त रूप: algo★ = algorithme, config★ = configuration, …",
				"it": "Abbreviazioni tecniche: algo★ = algorithme, config★ = configuration, …",
				"ja": "技術系の略語：algo★ = algorithme, config★ = configuration, …",
				"ko": "기술 약어: algo★ = algorithme, config★ = configuration, …",
				"nl": "Technische afkortingen: algo★ = algorithme, config★ = configuration, …",
				"no": "Tekniske forkortelser: algo★ = algorithme, config★ = configuration, …",
				"pl": "Skróty techniczne: algo★ = algorithme, config★ = configuration, …",
				"pt": "Abreviações técnicas: algo★ = algorithme, config★ = configuration, …",
				"ru": "Технические сокращения: algo★ = algorithme, config★ = configuration, …",
				"sv": "Tekniska förkortningar: algo★ = algorithme, config★ = configuration, …",
				"tr": "Teknik kısaltmalar: algo★ = algorithme, config★ = configuration, …",
				"uk": "Технічні скорочення: algo★ = algorithme, config★ = configuration, …",
				"zh": "技术缩写：algo★ = algorithme, config★ = configuration, …"
			},
			"hotstrings/french/magickey.toml#polite_formulas": {
				"ar": "عبارات المجاملة: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"cs": "Zdvořilostní fráze: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"da": "Høflighedsfraser: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"de": "Höflichkeitsformeln: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"en": "Polite formulas: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"es": "Fórmulas de cortesía: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"fr": "Formules de politesse : brec★ = bonne réception, cmcv★ = comme convenu, …",
				"he": "נוסחאות נימוס: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"hi": "शिष्टाचार वाक्यांश: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"it": "Formule di cortesia: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"ja": "定型の挨拶文：brec★ = bonne réception, cmcv★ = comme convenu, …",
				"ko": "정중한 인사말: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"nl": "Beleefdheidsformules: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"no": "Høflighetsfraser: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"pl": "Formuły grzecznościowe: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"pt": "Fórmulas de cortesia: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"ru": "Формулы вежливости: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"sv": "Artighetsfraser: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"tr": "Nezaket kalıpları: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"uk": "Формули ввічливості: brec★ = bonne réception, cmcv★ = comme convenu, …",
				"zh": "礼貌用语：brec★ = bonne réception, cmcv★ = comme convenu, …"
			},
			"hotstrings/french/magickey.toml#ordinals": {
				"ar": "الأعداد الترتيبية: 1er★ = premier, 3e★ = troisième, …",
				"cs": "Řadové číslovky: 1er★ = premier, 3e★ = troisième, …",
				"da": "Ordenstal: 1er★ = premier, 3e★ = troisième, …",
				"de": "Ordnungszahlen: 1er★ = premier, 3e★ = troisième, …",
				"en": "Ordinal numbers: 1er★ = premier, 3e★ = troisième, …",
				"es": "Números ordinales: 1er★ = premier, 3e★ = troisième, …",
				"fr": "Nombres ordinaux : 1er★ = premier, 3e★ = troisième, …",
				"he": "מספרים סודרים: 1er★ = premier, 3e★ = troisième, …",
				"hi": "क्रमसूचक संख्याएँ: 1er★ = premier, 3e★ = troisième, …",
				"it": "Numeri ordinali: 1er★ = premier, 3e★ = troisième, …",
				"ja": "序数：1er★ = premier, 3e★ = troisième, …",
				"ko": "서수: 1er★ = premier, 3e★ = troisième, …",
				"nl": "Rangtelwoorden: 1er★ = premier, 3e★ = troisième, …",
				"no": "Ordenstall: 1er★ = premier, 3e★ = troisième, …",
				"pl": "Liczebniki porządkowe: 1er★ = premier, 3e★ = troisième, …",
				"pt": "Números ordinais: 1er★ = premier, 3e★ = troisième, …",
				"ru": "Порядковые числительные: 1er★ = premier, 3e★ = troisième, …",
				"sv": "Ordningstal: 1er★ = premier, 3e★ = troisième, …",
				"tr": "Sıra sayıları: 1er★ = premier, 3e★ = troisième, …",
				"uk": "Порядкові числівники: 1er★ = premier, 3e★ = troisième, …",
				"zh": "序数词：1er★ = premier, 3e★ = troisième, …"
			},
			"hotstrings/french/magickey.toml#places": {
				"ar": "الأماكن: idf★ = Île-de-France, usa★ = États-Unis, …",
				"cs": "Místa: idf★ = Île-de-France, usa★ = États-Unis, …",
				"da": "Steder: idf★ = Île-de-France, usa★ = États-Unis, …",
				"de": "Orte: idf★ = Île-de-France, usa★ = États-Unis, …",
				"en": "Places: idf★ = Île-de-France, usa★ = États-Unis, …",
				"es": "Lugares: idf★ = Île-de-France, usa★ = États-Unis, …",
				"fr": "Lieux : idf★ = Île-de-France, usa★ = États-Unis, …",
				"he": "מקומות: idf★ = Île-de-France, usa★ = États-Unis, …",
				"hi": "स्थान: idf★ = Île-de-France, usa★ = États-Unis, …",
				"it": "Luoghi: idf★ = Île-de-France, usa★ = États-Unis, …",
				"ja": "地名：idf★ = Île-de-France, usa★ = États-Unis, …",
				"ko": "장소: idf★ = Île-de-France, usa★ = États-Unis, …",
				"nl": "Plaatsen: idf★ = Île-de-France, usa★ = États-Unis, …",
				"no": "Steder: idf★ = Île-de-France, usa★ = États-Unis, …",
				"pl": "Miejsca: idf★ = Île-de-France, usa★ = États-Unis, …",
				"pt": "Lugares: idf★ = Île-de-France, usa★ = États-Unis, …",
				"ru": "Места: idf★ = Île-de-France, usa★ = États-Unis, …",
				"sv": "Platser: idf★ = Île-de-France, usa★ = États-Unis, …",
				"tr": "Yerler: idf★ = Île-de-France, usa★ = États-Unis, …",
				"uk": "Місця: idf★ = Île-de-France, usa★ = États-Unis, …",
				"zh": "地名：idf★ = Île-de-France, usa★ = États-Unis, …"
			},
			"hotstrings/french/magickey.toml#text_expansion_emojis": {
				"ar": "توسيع النص بالإيموجي: voiture★ = 🚗, koala★ = 🐨, …",
				"cs": "Emoji rozšíření textu: voiture★ = 🚗, koala★ = 🐨, …",
				"da": "Emoji tekstudvidelse: voiture★ = 🚗, koala★ = 🐨, …",
				"de": "Emoji-Texterweiterung: voiture★ = 🚗, koala★ = 🐨, …",
				"en": "Emoji text expansion: voiture★ = 🚗, koala★ = 🐨, …",
				"es": "Expansión de texto con emojis: voiture★ = 🚗, koala★ = 🐨, …",
				"fr": "Expansion de texte Emojis : voiture★ = 🚗, koala★ = 🐨, …",
				"he": "הרחבת טקסט אמוג'י: voiture★ = 🚗, koala★ = 🐨, …",
				"hi": "इमोजी टेक्स्ट विस्तार: voiture★ = 🚗, koala★ = 🐨, …",
				"it": "Espansione testo emoji: voiture★ = 🚗, koala★ = 🐨, …",
				"ja": "絵文字テキスト展開：voiture★ = 🚗, koala★ = 🐨, …",
				"ko": "이모지 텍스트 확장: voiture★ = 🚗, koala★ = 🐨, …",
				"nl": "Emoji tekstuitbreiding: voiture★ = 🚗, koala★ = 🐨, …",
				"no": "Emoji tekstutvidelse: voiture★ = 🚗, koala★ = 🐨, …",
				"pl": "Rozszerzenie tekstu emoji: voiture★ = 🚗, koala★ = 🐨, …",
				"pt": "Expansão de texto emoji: voiture★ = 🚗, koala★ = 🐨, …",
				"ru": "Расширение текста эмодзи: voiture★ = 🚗, koala★ = 🐨, …",
				"sv": "Emoji textutvidgning: voiture★ = 🚗, koala★ = 🐨, …",
				"tr": "Emoji metin genişletme: voiture★ = 🚗, koala★ = 🐨, …",
				"uk": "Розширення тексту емодзі: voiture★ = 🚗, koala★ = 🐨, …",
				"zh": "表情文本扩展：voiture★ = 🚗，koala★ = 🐨，…"
			},
			"hotstrings/english/autocorrection.toml": {
				"ar": "تصحيح تلقائي",
				"cs": "Automatická oprava",
				"da": "Autokorrektur",
				"de": "Autokorrektur",
				"en": "Autocorrection",
				"es": "Autocorrección",
				"fr": "Autocorrection",
				"he": "תיקון אוטומטי",
				"hi": "स्वत: सुधार",
				"it": "Correzione automatica",
				"ja": "自動修正",
				"ko": "자동 수정",
				"nl": "Autocorrectie",
				"no": "Autokorrektur",
				"pl": "Autokorekta",
				"pt": "Autocorreção",
				"ru": "Автокоррекция",
				"sv": "Autokorrigering",
				"tr": "Otomatik düzeltme",
				"uk": "Автовиправлення",
				"zh": "自动纠错"
			},
			"hotstrings/english/autocorrection.toml#contractions": {
				"ar": "الصيغ المختصرة في الإنجليزية بفاصلة عليا مطبعية: i'm = I’m, it's = it’s, …",
				"cs": "Anglické stažené tvary s typografickým apostrofem: i'm = I’m, it's = it’s, …",
				"da": "Engelske sammentrækninger med typografisk apostrof: i'm = I’m, it's = it’s, …",
				"de": "Englische Kontraktionen mit typografischem Apostroph: i'm = I’m, it's = it’s, …",
				"en": "English contractions with a typographic apostrophe: i'm = I’m, it's = it’s, …",
				"es": "Contracciones inglesas con apóstrofo tipográfico: i'm = I’m, it's = it’s, …",
				"fr": "Contractions anglaises à l’apostrophe typographique : i'm = I’m, it's = it’s, …",
				"he": "צורות מקוצרות באנגלית עם גרש טיפוגרפי: i'm = I’m, it's = it’s, …",
				"hi": "टाइपोग्राफ़िक एपॉस्ट्रॉफ़ी के साथ अंग्रेज़ी संकुचन: i'm = I’m, it's = it’s, …",
				"it": "Contrazioni inglesi con apostrofo tipografico: i'm = I’m, it's = it’s, …",
				"ja": "タイポグラフィックアポストロフィ付きの英語の短縮形：i'm = I’m, it's = it’s, …",
				"ko": "타이포그래피 아포스트로피를 쓴 영어 축약형: i'm = I’m, it's = it’s, …",
				"nl": "Engelse samentrekkingen met typografische apostrof: i'm = I’m, it's = it’s, …",
				"no": "Engelske sammentrekninger med typografisk apostrof: i'm = I’m, it's = it’s, …",
				"pl": "Angielskie formy ściągnięte z apostrofem typograficznym: i'm = I’m, it's = it’s, …",
				"pt": "Contrações em inglês com apóstrofo tipográfico: i'm = I’m, it's = it’s, …",
				"ru": "Английские сокращённые формы с типографским апострофом: i'm = I’m, it's = it’s, …",
				"sv": "Engelska sammandragningar med typografisk apostrof: i'm = I’m, it's = it’s, …",
				"tr": "Tipografik kesme işaretli İngilizce kısaltılmış biçimler: i'm = I’m, it's = it’s, …",
				"uk": "Англійські скорочені форми з типографським апострофом: i'm = I’m, it's = it’s, …",
				"zh": "使用印刷体撇号的英语缩约形式：i'm = I’m，it's = it’s，…"
			},
			"hotstrings/english/autocorrection.toml#misspellings": {
				"ar": "الأخطاء الإملائية الشائعة في الإنجليزية: recieve = receive, definately = definitely, …",
				"cs": "Časté pravopisné chyby v angličtině: recieve = receive, definately = definitely, …",
				"da": "Almindelige engelske stavefejl: recieve = receive, definately = definitely, …",
				"de": "Häufige englische Rechtschreibfehler: recieve = receive, definately = definitely, …",
				"en": "Common English misspellings: recieve = receive, definately = definitely, …",
				"es": "Faltas de ortografía inglesas frecuentes: recieve = receive, definately = definitely, …",
				"fr": "Fautes de frappe et d’orthographe anglaises courantes : recieve = receive, definately = definitely, …",
				"he": "שגיאות כתיב נפוצות באנגלית: recieve = receive, definately = definitely, …",
				"hi": "अंग्रेज़ी की आम वर्तनी की गलतियाँ: recieve = receive, definately = definitely, …",
				"it": "Errori di ortografia inglesi comuni: recieve = receive, definately = definitely, …",
				"ja": "よくある英語のつづり間違い：recieve = receive, definately = definitely, …",
				"ko": "흔한 영어 철자 오류: recieve = receive, definately = definitely, …",
				"nl": "Veelvoorkomende Engelse spelfouten: recieve = receive, definately = definitely, …",
				"no": "Vanlige engelske stavefeil: recieve = receive, definately = definitely, …",
				"pl": "Częste błędy ortograficzne w języku angielskim: recieve = receive, definately = definitely, …",
				"pt": "Erros de ortografia comuns em inglês: recieve = receive, definately = definitely, …",
				"ru": "Частые орфографические ошибки в английском: recieve = receive, definately = definitely, …",
				"sv": "Vanliga engelska stavfel: recieve = receive, definately = definitely, …",
				"tr": "Yaygın İngilizce yazım hataları: recieve = receive, definately = definitely, …",
				"uk": "Поширені орфографічні помилки в англійській: recieve = receive, definately = definitely, …",
				"zh": "常见英语拼写错误：recieve = receive，definately = definitely，…"
			},
			"hotstrings/english/magickey.toml": {
				"ar": "مفتاح ★ وتوسيع النص",
				"cs": "Klávesa ★ a rozšíření textu",
				"da": "★-tast og tekstudvidelse",
				"de": "★-Taste und Texterweiterung",
				"en": "★ key and text expansion",
				"es": "Tecla ★ y expansión de texto",
				"fr": "Touche ★ et expansion de texte",
				"he": "מקש ★ והרחבת טקסט",
				"hi": "★ कुंजी और टेक्स्ट विस्तार",
				"it": "Tasto ★ e espansione testo",
				"ja": "★キーとテキスト展開",
				"ko": "★ 키와 텍스트 확장",
				"nl": "★-toets en tekstuitbreiding",
				"no": "★-tast og tekstutvidelse",
				"pl": "Klawisz ★ i rozszerzenie tekstu",
				"pt": "Tecla ★ e expansão de texto",
				"ru": "Клавиша ★ и расширение текста",
				"sv": "★-tangent och textutvidgning",
				"tr": "★ tuşu ve metin genişletme",
				"uk": "Клавіша ★ та розширення тексту",
				"zh": "★ 键与文本扩展"
			},
			"hotstrings/english/magickey.toml#abbreviations": {
				"ar": "الاختصارات الإنجليزية",
				"cs": "Anglické zkratky",
				"da": "Engelske forkortelser",
				"de": "Englische Abkürzungen",
				"en": "English abbreviations",
				"es": "Abreviaturas inglesas",
				"fr": "Abréviations anglaises",
				"he": "קיצורים באנגלית",
				"hi": "अंग्रेज़ी संक्षिप्त रूप",
				"it": "Abbreviazioni inglesi",
				"ja": "英語の略語",
				"ko": "영어 약어",
				"nl": "Engelse afkortingen",
				"no": "Engelske forkortelser",
				"pl": "Skróty angielskie",
				"pt": "Abreviações em inglês",
				"ru": "Английские сокращения",
				"sv": "Engelska förkortningar",
				"tr": "İngilizce kısaltmalar",
				"uk": "Англійські скорочення",
				"zh": "英语缩写"
			}
		},
		"platforms": {
			"windows": {
				"manifest_platform": "ahk",
				"pages": [
					{
						"id": "tap_holds",
						"title_key": "menu.tapholds.title",
						"question_key": "menu.tapholds.enable",
						"description_key": "onboarding.page.tap_holds.description",
						"consent": false,
						"groups": [
							{
								"label": [
									{
										"key": "menu.tapholds.left_hand_tap_hold"
									}
								],
								"items": [
									{
										"path": "tap_holds.keys.tab",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "tab",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.tab"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.alt_tab_monitor"
														}
													],
													[
														{
															"key": "key_name.alt"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.caps_lock",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "caps_lock",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.caps_lock"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.enter"
														}
													],
													[
														{
															"key": "key_name.ctrl"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.left_shift",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "left_shift",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.left_shift"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.copy"
														},
														{
															"text": " / ×2 "
														},
														{
															"key": "sg_actions.cut"
														}
													],
													[
														{
															"key": "key_name.shift"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.left_ctrl",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "left_ctrl",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.left_ctrl"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.paste"
														},
														{
															"text": " / ×2 "
														},
														{
															"key": "sg_actions.paste_plain"
														}
													],
													[
														{
															"key": "key_name.ctrl"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.left_alt",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "left_alt",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.left_alt"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.backspace"
														}
													],
													[
														{
															"key": "tap_hold.hold.nav_layer"
														}
													]
												]
											}
										]
									}
								]
							},
							{
								"label": [
									{
										"key": "menu.tapholds.right_hand_tap_hold"
									}
								],
								"items": [
									{
										"path": "tap_holds.keys.alt_gr",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "alt_gr",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.alt_gr"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.tab"
														}
													],
													[
														{
															"key": "key_name.alt_gr"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.right_ctrl",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "right_ctrl",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.right_ctrl"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.one_shot_shift"
														}
													],
													[
														{
															"key": "key_name.shift"
														}
													]
												]
											}
										]
									}
								]
							}
						],
						"master": {
							"path": "category_enabled.tap_holds",
							"default": false
						}
					},
					{
						"id": "shortcuts",
						"title_key": "menu.shortcuts.title",
						"question_key": "menu.shortcuts.enable",
						"description_key": "onboarding.page.shortcuts.description",
						"consent": false,
						"groups": [
							{
								"items": [
									{
										"path": "shortcuts.wrap_text_if_selected",
										"value": true,
										"default": false,
										"recommended": true,
										"label": [
											{
												"key": "shortcuts.label_wrap_text"
											}
										]
									},
									{
										"path": "shortcuts.key_combination_taps.alt_gr_then_left_alt",
										"value": "ctrl_backspace",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.alt_gr"
											},
											{
												"text": " + "
											},
											{
												"key": "key_name.left_alt"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.ctrl_backspace"
											}
										]
									},
									{
										"path": "shortcuts.key_combination_taps.alt_gr_then_caps_lock",
										"value": "ctrl_delete",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.alt_gr"
											},
											{
												"text": " + "
											},
											{
												"key": "key_name.caps_lock"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.ctrl_delete"
											}
										]
									},
									{
										"path": "shortcuts.key_combination_taps.left_alt_then_caps_lock",
										"value": "caps_word",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.left_alt"
											},
											{
												"text": " + "
											},
											{
												"key": "key_name.caps_lock"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.caps_word"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.primary_b",
										"value": "surround_parens",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "B"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.surround_parens"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.primary_o",
										"value": "ocr_screenshot",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "O"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.ocr_screenshot"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_a",
										"value": "select_line",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "A"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.select_line"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_d",
										"value": "open_downloads",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "D"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.open_downloads"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_g",
										"value": "open_chatgpt",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "G"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.open_chatgpt"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_h",
										"value": "screen_capture",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "H"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.screen_capture"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_m",
										"value": "activity_simulation",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "M"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.activity_simulation"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_n",
										"value": "take_note",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "N"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.take_note"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_o",
										"value": "surround_parens",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "O"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.surround_parens"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_s",
										"value": "copy_selected_path",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "S"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.copy_selected_path"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_sc029",
										"value": "screen_capture_instant",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "²"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.screen_capture_instant"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_t",
										"value": "teleport_mouse",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "T"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.teleport_mouse"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_u",
										"value": "uppercase_selection",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "U"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.uppercase_selection"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_w",
										"value": "titlecase_selection",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "W"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.titlecase_selection"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_x",
										"value": "pick_color",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "X"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.pick_color"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_capslock",
										"value": "toggle_capslock",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"key": "key_name.caps_lock"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.toggle_capslock"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.meta_quote",
										"value": "spotlight_mouse",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.win"
											},
											{
												"text": " + "
											},
											{
												"text": "'"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.spotlight_mouse"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.primary_shift_v",
										"value": "paste_plain",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"key": "key_name.shift"
											},
											{
												"text": " + "
											},
											{
												"text": "V"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.paste_plain"
											}
										]
									},
									{
										"path": "shortcuts.tap_keys.number_row_left",
										"value": "screenshot_fullscreen_save",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.shortcuts.tap_keys.number_row_left"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.screenshot_fullscreen_save"
											}
										]
									}
								]
							}
						],
						"master": {
							"path": "category_enabled.shortcuts",
							"default": false
						},
						"sub_switch": {
							"path": "category_enabled.key_combinations",
							"default": true,
							"independent": false,
							"items": [
								"shortcuts.key_combination_taps.alt_gr_then_left_alt",
								"shortcuts.key_combination_taps.alt_gr_then_caps_lock",
								"shortcuts.key_combination_taps.left_alt_then_caps_lock"
							]
						}
					},
					{
						"id": "gestures",
						"title_key": "menu.gestures.title",
						"question_key": "menu.gestures.enable",
						"description_key": "onboarding.gestures.desc",
						"consent": false,
						"groups": [
							{
								"items": [
									{
										"path": "gestures.swipe_3_down",
										"value": "tab_close",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_3_down"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.tab_close"
											}
										]
									},
									{
										"path": "gestures.swipe_3_left",
										"value": "tab_next",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_3_left"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.tab_next"
											}
										]
									},
									{
										"path": "gestures.swipe_3_right",
										"value": "tab_prev",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_3_right"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.tab_prev"
											}
										]
									},
									{
										"path": "gestures.swipe_3_up",
										"value": "tab_new",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_3_up"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.tab_new"
											}
										]
									},
									{
										"path": "gestures.swipe_4_down",
										"value": "win_app_prev",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_4_down"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.win_app_prev"
											}
										]
									},
									{
										"path": "gestures.swipe_4_left",
										"value": "desktop_next",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_4_left"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.desktop_next"
											}
										]
									},
									{
										"path": "gestures.swipe_4_right",
										"value": "desktop_prev",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_4_right"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.desktop_prev"
											}
										]
									},
									{
										"path": "gestures.swipe_4_up",
										"value": "win_app_next",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_4_up"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.win_app_next"
											}
										]
									},
									{
										"path": "gestures.tap_3",
										"value": "left_click_toggle",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.tap_3"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.left_click_toggle"
											}
										]
									},
									{
										"path": "gestures.tap_4",
										"value": "alt_tab_monitor",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.tap_4"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.alt_tab_monitor"
											}
										]
									}
								]
							}
						],
						"master": {
							"path": "gestures.enabled",
							"default": false
						}
					},
					{
						"id": "keyboard_layout",
						"title_key": "menu.layout.title",
						"question_key": "menu.layout.enable",
						"description_key": "onboarding.page.keyboard_layout.description",
						"consent": false,
						"groups": [],
						"master": {
							"path": "category_enabled.layout",
							"default": false
						},
						"controls": [
							{
								"id": "emulated_layout",
								"kind": "choice",
								"label_key": "onboarding.layout.emulated_layout",
								"available": true,
								"choices": [
									{
										"value": "none",
										"label_key": "onboarding.layout.emulated_none",
										"writes": [
											{
												"path": "layout.emulated_layout",
												"value": "",
												"default": ""
											},
											{
												"path": "layout.ergopti_variant",
												"value": "none",
												"default": "none"
											}
										]
									},
									{
										"value": "ergopti",
										"label_key": "onboarding.layout.emulated_ergopti",
										"writes": [
											{
												"path": "layout.emulated_layout",
												"value": "",
												"default": ""
											},
											{
												"path": "layout.ergopti_variant",
												"value": "ergopti",
												"default": "none"
											}
										]
									},
									{
										"value": "ergopti_plus",
										"label_key": "onboarding.layout.emulated_ergopti_plus",
										"writes": [
											{
												"path": "layout.emulated_layout",
												"value": "",
												"default": ""
											},
											{
												"path": "layout.ergopti_variant",
												"value": "ergopti_plus",
												"default": "none"
											}
										]
									}
								]
							},
							{
								"id": "alt_gr_emulation",
								"kind": "check",
								"label_key": "layout.ergoptialtgr",
								"available": true,
								"choices": [
									{
										"value": true,
										"writes": [
											{
												"path": "layout.ergopti_alt_gr",
												"value": true,
												"default": true
											}
										]
									},
									{
										"value": false,
										"writes": [
											{
												"path": "layout.ergopti_alt_gr",
												"value": false,
												"default": true
											}
										]
									}
								]
							},
							{
								"id": "number_row_emulation",
								"kind": "check",
								"label_key": "onboarding.layout.number_row_emulation",
								"available": true,
								"choices": [
									{
										"value": true,
										"writes": [
											{
												"path": "layout.emulate_number_row",
												"value": true,
												"default": true
											}
										]
									},
									{
										"value": false,
										"writes": [
											{
												"path": "layout.emulate_number_row",
												"value": false,
												"default": true
											}
										]
									}
								]
							},
							{
								"id": "number_row_order",
								"kind": "choice",
								"label_key": "menu.layout.number_row",
								"available": true,
								"choices": [
									{
										"value": "native",
										"label_key": "menu.layout.number_row_native",
										"writes": [
											{
												"path": "layout.direct_access_digits",
												"value": "native",
												"default": "native"
											}
										]
									},
									{
										"value": "digits",
										"label_key": "menu.layout.number_row_digits",
										"writes": [
											{
												"path": "layout.direct_access_digits",
												"value": "digits",
												"default": "native"
											}
										]
									},
									{
										"value": "symbols",
										"label_key": "menu.layout.number_row_symbols",
										"writes": [
											{
												"path": "layout.direct_access_digits",
												"value": "symbols",
												"default": "native"
											}
										]
									}
								]
							}
						]
					},
					{
						"id": "hotstrings",
						"title_key": "menu.hotstrings.title",
						"question_key": "menu.hotstrings.enable",
						"description_key": "onboarding.page.hotstrings.description",
						"consent": false,
						"groups": [
							{
								"select_all": false,
								"items": [
									{
										"path": "hotstrings.typed_languages",
										"value": [
											"en"
										],
										"default": [],
										"recommended": true,
										"member": "en",
										"members": [
											"de",
											"en",
											"es",
											"fr",
											"it"
										],
										"label": [
											{
												"key": "onboarding.hotstrings.typed_english"
											}
										]
									}
								]
							},
							{
								"select_all": true,
								"groups": [
									{
										"path": "category_enabled.autocorrection",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/autocorrection.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.autocorrection.brands_consumer.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#brands_consumer"
													}
												]
											},
											{
												"path": "hotstrings.autocorrection.brands_dev.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#brands_dev"
													}
												]
											},
											{
												"path": "hotstrings.autocorrection.brands_risky.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#brands_risky"
													}
												]
											},
											{
												"path": "hotstrings.autocorrection.acronyms_tech.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#acronyms_tech"
													}
												]
											},
											{
												"path": "hotstrings.autocorrection.acronyms_general.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#acronyms_general"
													}
												]
											},
											{
												"path": "hotstrings.autocorrection.media.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#media"
													}
												]
											},
											{
												"path": "hotstrings.autocorrection.data_science.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#data_science"
													}
												]
											},
											{
												"path": "hotstrings.autocorrection.typesetting.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#typesetting"
													}
												]
											}
										]
									},
									{
										"path": "category_enabled.magic_key",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/magickey.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.magic_key.repeat_corrections.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/repeatcorrections.toml#repeat_corrections"
													}
												]
											},
											{
												"path": "hotstrings.magic_key.text_expansion_brands.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_brands"
													}
												]
											},
											{
												"path": "hotstrings.magic_key.text_expansion_git.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_git"
													}
												]
											},
											{
												"path": "hotstrings.magic_key.text_expansion_symbols.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_symbols"
													}
												]
											},
											{
												"path": "hotstrings.magic_key.text_expansion_symbols_typst.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_symbols_typst"
													}
												]
											},
											{
												"path": "hotstrings.magic_key.text_expansion_emoji_shortcodes.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_emoji_shortcodes"
													}
												]
											},
											{
												"path": "hotstrings.magic_key.text_expansion_superscripts.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_superscripts"
													}
												]
											}
										]
									},
									{
										"path": "category_enabled.distances_reduction",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.distances_reduction.qu.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#qu"
													}
												]
											},
											{
												"path": "hotstrings.distances_reduction.comma_j.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#comma_j"
													}
												]
											},
											{
												"path": "hotstrings.distances_reduction.comma_far_letters.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#comma_far_letters"
													}
												]
											},
											{
												"path": "hotstrings.distances_reduction.dead_key_e_circumflex.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#dead_key_e_circumflex"
													}
												]
											},
											{
												"path": "hotstrings.distances_reduction.e_circumflex_e.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#e_circumflex_e"
													}
												]
											},
											{
												"path": "hotstrings.distances_reduction.space_around_symbols.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#space_around_symbols"
													}
												]
											}
										]
									},
									{
										"path": "category_enabled.sfbs_reduction",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.sfbs_reduction.comma.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#comma"
													}
												]
											},
											{
												"path": "hotstrings.sfbs_reduction.e_circ.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#e_circ"
													}
												]
											},
											{
												"path": "hotstrings.sfbs_reduction.e_grave.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#e_grave"
													}
												]
											},
											{
												"path": "hotstrings.sfbs_reduction.bu.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#bu"
													}
												]
											},
											{
												"path": "hotstrings.sfbs_reduction.i_e_acute.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#i_e_acute"
													}
												]
											}
										]
									},
									{
										"path": "category_enabled.rolls",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "layouts/registry/ergopti/hotstrings/rolls.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.rolls.hc.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "HC ➜ WH"
													}
												]
											},
											{
												"path": "hotstrings.rolls.sx.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "SX ➜ SK"
													}
												]
											},
											{
												"path": "hotstrings.rolls.cx.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "CX ➜ CK"
													}
												]
											},
											{
												"path": "hotstrings.rolls.english_negation.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "NT’ ➜ N’T"
													}
												]
											},
											{
												"path": "hotstrings.rolls.ez.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "EÉ ➜ EZ"
													}
												]
											},
											{
												"path": "hotstrings.rolls.ct.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "P’ ➜ CT"
													}
												]
											},
											{
												"path": "hotstrings.rolls.english_words.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/rolls.toml#english_words"
													}
												]
											},
											{
												"path": "hotstrings.rolls.close_chevron_tag.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "<@ ➜ </"
													}
												]
											},
											{
												"path": "hotstrings.rolls.comment_open.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "\\\" ➜ /*"
													}
												]
											},
											{
												"path": "hotstrings.rolls.comment_close.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "\"\\ ➜ */"
													}
												]
											},
											{
												"path": "hotstrings.rolls.assign.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#! ➜ :="
													}
												]
											},
											{
												"path": "hotstrings.rolls.not_equal.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "!# ➜ !="
													}
												]
											},
											{
												"path": "hotstrings.rolls.paren_quote.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "(# ➜ (\""
													}
												]
											},
											{
												"path": "hotstrings.rolls.bracket_quote.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "[# ➜ [\""
													}
												]
											},
											{
												"path": "hotstrings.rolls.hashtag_parenthesis.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#( ➜ \")"
													}
												]
											},
											{
												"path": "hotstrings.rolls.hashtag_open_bracket.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#[ ➜ \"]"
													}
												]
											},
											{
												"path": "hotstrings.rolls.hashtag_close_bracket.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#] ➜ \"]"
													}
												]
											},
											{
												"path": "hotstrings.rolls.equal_string.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "[) ➜ = \"\""
													}
												]
											},
											{
												"path": "hotstrings.rolls.left_arrow.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "=+ = ➜"
													}
												]
											},
											{
												"path": "hotstrings.rolls.assign_arrow_equal_right.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "$= ➜ =>"
													}
												]
											},
											{
												"path": "hotstrings.rolls.assign_arrow_equal_left.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "=$ ➜ <="
													}
												]
											},
											{
												"path": "hotstrings.rolls.assign_arrow_minus_right.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "+? ➜ ->"
													}
												]
											},
											{
												"path": "hotstrings.rolls.assign_arrow_minus_left.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "?+ ➜ <-"
													}
												]
											}
										]
									}
								],
								"label": [
									{
										"key": "onboarding.hotstrings.all_languages"
									}
								]
							},
							{
								"select_all": true,
								"groups": [
									{
										"path": "category_enabled.french_autocorrection",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/french/autocorrection.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.french_autocorrection.circumflex.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#circumflex"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.forgotten_accents.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#forgotten_accents"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.diaeresis.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#diaeresis"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.ligature_oe.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#ligature_oe"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.proper_names.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#proper_names"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.acronyms.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#acronyms"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.circumflex_ambiguous.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#circumflex_ambiguous"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.forgotten_accents_shared.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#forgotten_accents_shared"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.foreign_words.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#foreign_words"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.elision.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#elision"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.typos.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#typos"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.symbol_spacing.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#symbol_spacing"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.ou.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#ou"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.multiple_punctuation_marks.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#multiple_punctuation_marks"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.suffixes_a_chaining.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#suffixes_a_chaining"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.inversion_hyphen.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#inversion_hyphen"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.imperative_hyphen.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#imperative_hyphen"
													}
												]
											},
											{
												"path": "hotstrings.french_autocorrection.minus_apostrophe.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#minus_apostrophe"
													}
												]
											}
										]
									},
									{
										"path": "category_enabled.french_magickey",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/french/magickey.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.french_magickey.abbreviations_everyday.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#abbreviations_everyday"
													}
												]
											},
											{
												"path": "hotstrings.french_magickey.abbreviations_work.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#abbreviations_work"
													}
												]
											},
											{
												"path": "hotstrings.french_magickey.abbreviations_tech.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#abbreviations_tech"
													}
												]
											},
											{
												"path": "hotstrings.french_magickey.polite_formulas.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#polite_formulas"
													}
												]
											},
											{
												"path": "hotstrings.french_magickey.ordinals.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#ordinals"
													}
												]
											},
											{
												"path": "hotstrings.french_magickey.places.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#places"
													}
												]
											},
											{
												"path": "hotstrings.french_magickey.text_expansion_emojis.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#text_expansion_emojis"
													}
												]
											}
										]
									}
								],
								"label": [
									{
										"text": "🇫🇷 Français"
									}
								]
							},
							{
								"select_all": true,
								"groups": [
									{
										"path": "category_enabled.english_autocorrection",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/english/autocorrection.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.english_autocorrection.contractions.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/english/autocorrection.toml#contractions"
													}
												]
											},
											{
												"path": "hotstrings.english_autocorrection.misspellings.enabled",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/english/autocorrection.toml#misspellings"
													}
												]
											}
										]
									},
									{
										"path": "category_enabled.english_magickey",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/english/magickey.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.english_magickey.abbreviations.enabled",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/english/magickey.toml#abbreviations"
													}
												]
											}
										]
									}
								],
								"label": [
									{
										"text": "🇬🇧 English"
									}
								]
							}
						],
						"master": {
							"path": "category_enabled.hotstrings",
							"default": false
						},
						"magic_key": {
							"path": "hotstrings.trigger_char",
							"default": "★",
							"recommended": "★",
							"label_key": "onboarding.magic_key.desc",
							"hint_key": "onboarding.magic_key.choose_freely",
							"custom_label_key": "onboarding.magic_key.option_custom",
							"max_characters": 1,
							"options": [
								{
									"value": "★",
									"label_key": "onboarding.magic_key.option_blackstar"
								},
								{
									"value": "ù",
									"label_key": "onboarding.magic_key.option_ugrave"
								},
								{
									"value": ";",
									"label_key": "onboarding.magic_key.option_semicolon"
								}
							]
						}
					},
					{
						"id": "typography",
						"title_key": "menu.hotstrings.typography",
						"question_key": "onboarding.typography.question",
						"description_key": "onboarding.page.typography.description",
						"consent": false,
						"groups": [],
						"master": {
							"path": "hotstrings.typography.active",
							"default": false
						},
						"hotstrings_off_key": "onboarding.typography.hotstrings_off",
						"controls": [
							{
								"id": "typography_language",
								"kind": "language",
								"label_key": "menu.hotstrings.typography.language",
								"available": true,
								"choices": [
									{
										"value": "da",
										"name": "Dansk",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "da",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Hun sagde \"ja\"... Og gik.",
											"shown": "Hun sagde “ja”… Og gik."
										}
									},
									{
										"value": "de",
										"name": "Deutsch",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "de",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Wie geht's? \"Gut\"... Oder?",
											"shown": "Wie geht’s? „Gut“… Oder?"
										}
									},
									{
										"value": "en",
										"name": "English",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "en",
												"default": "fr"
											}
										],
										"example": {
											"typed": "It's a \"detail\"... Right?",
											"shown": "It’s a “detail”… Right?"
										}
									},
									{
										"value": "es",
										"name": "Español",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "es",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Dijo \"sí\"... ¿Verdad?",
											"shown": "Dijo «sí»… ¿Verdad?"
										}
									},
									{
										"value": "fr",
										"name": "Français",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "fr",
												"default": "fr"
											}
										],
										"example": {
											"typed": "L'important, c'est le \"détail\"... Non ?",
											"shown": "L’important, c’est le « détail »… Non ?"
										}
									},
									{
										"value": "fr-CA",
										"name": "Français (Canada)",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "fr-CA",
												"default": "fr"
											}
										],
										"example": {
											"typed": "L'important, c'est le \"détail\"... Non? Oui: bien.",
											"shown": "L’important, c’est le « détail »… Non? Oui : bien."
										}
									},
									{
										"value": "it",
										"name": "Italiano",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "it",
												"default": "fr"
											}
										],
										"example": {
											"typed": "L'ha detto: \"sì\"... Vero?",
											"shown": "L’ha detto: «sì»… Vero?"
										}
									},
									{
										"value": "nl",
										"name": "Nederlands",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "nl",
												"default": "fr"
											}
										],
										"example": {
											"typed": "'s Avonds zei ze \"ja\"...",
											"shown": "’s Avonds zei ze “ja”…"
										}
									},
									{
										"value": "no",
										"name": "Norsk",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "no",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Hun sa \"ja\"... Og gikk.",
											"shown": "Hun sa «ja»… Og gikk."
										}
									},
									{
										"value": "pl",
										"name": "Polski",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "pl",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Powiedziała \"tak\"... I wyszła.",
											"shown": "Powiedziała „tak”… I wyszła."
										}
									},
									{
										"value": "pt",
										"name": "Português",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "pt",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Ela disse \"sim\"... Não foi?",
											"shown": "Ela disse “sim”… Não foi?"
										}
									},
									{
										"value": "sv",
										"name": "Svenska",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "sv",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Hon sa \"ja\"... Och gick.",
											"shown": "Hon sa ”ja”… Och gick."
										}
									},
									{
										"value": "tr",
										"name": "Türkçe",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "tr",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Ankara'da \"evet\" dedi...",
											"shown": "Ankara’da “evet” dedi…"
										}
									},
									{
										"value": "cs",
										"name": "Čeština",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "cs",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Řekla: \"Ano\"... A odešla.",
											"shown": "Řekla: „Ano“… A odešla."
										}
									},
									{
										"value": "ru",
										"name": "Русский",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ru",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Она сказала \"да\"... И ушла.",
											"shown": "Она сказала «да»… И ушла."
										}
									},
									{
										"value": "uk",
										"name": "Українська",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "uk",
												"default": "fr"
											}
										],
										"example": {
											"typed": "У п'ятницю сказала \"так\"...",
											"shown": "У п’ятницю сказала «так»…"
										}
									},
									{
										"value": "he",
										"name": "עברית",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "he",
												"default": "fr"
											}
										],
										"example": {
											"typed": "היא אמרה \"כן\"... והלכה.",
											"shown": "היא אמרה ”כן”… והלכה."
										}
									},
									{
										"value": "ar",
										"name": "العربية",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ar",
												"default": "fr"
											}
										],
										"example": {
											"typed": "قالت: \"نعم\"... ثم ذهبت.",
											"shown": "قالت: «نعم»… ثم ذهبت."
										}
									},
									{
										"value": "hi",
										"name": "हिन्दी",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "hi",
												"default": "fr"
											}
										],
										"example": {
											"typed": "उसने कहा \"हाँ\"... और चली गई।",
											"shown": "उसने कहा “हाँ”… और चली गई।"
										}
									},
									{
										"value": "zh",
										"name": "中文",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "zh",
												"default": "fr"
											}
										],
										"example": {
											"typed": "她说\"好\"...",
											"shown": "她说“好”…"
										}
									},
									{
										"value": "ja",
										"name": "日本語",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ja",
												"default": "fr"
											}
										],
										"example": {
											"typed": "彼女は\"はい\"と言った...",
											"shown": "彼女は「はい」と言った…"
										}
									},
									{
										"value": "ko",
										"name": "한국어",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ko",
												"default": "fr"
											}
										],
										"example": {
											"typed": "그녀는 \"네\"라고 했다...",
											"shown": "그녀는 “네”라고 했다…"
										}
									}
								],
								"example_labels": {
									"typed_key": "onboarding.typography.typed",
									"shown_key": "onboarding.typography.shown"
								}
							}
						]
					},
					{
						"id": "llm",
						"title_key": "menu.llm.title",
						"question_key": "menu.llm.enable",
						"description_key": "onboarding.page.llm.description",
						"consent": false,
						"groups": [],
						"master": {
							"path": "llm.enabled",
							"default": false
						}
					},
					{
						"id": "metrics",
						"title_key": "menu.metrics.title",
						"question_key": "menu.metrics.enable",
						"description_key": "onboarding.metrics.desc",
						"consent": true,
						"groups": [],
						"master": {
							"path": "metrics.enabled",
							"default": false
						}
					}
				],
				"practice": {
					"page": "hotstrings",
					"path": "hotstrings.magic_key.text_expansion_brands.enabled",
					"trigger": "gg★",
					"marker": "★",
					"output": "Google"
				}
			},
			"macos": {
				"manifest_platform": "hs",
				"pages": [
					{
						"id": "tap_holds",
						"title_key": "menu.tapholds.title",
						"question_key": "menu.tapholds.enable",
						"description_key": "onboarding.page.tap_holds.description",
						"consent": false,
						"groups": [
							{
								"label": [
									{
										"key": "menu.tapholds.left_hand_tap_hold"
									}
								],
								"items": [
									{
										"path": "tap_holds.keys.tab",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "tab",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.tab"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.alt_tab_monitor"
														}
													],
													[
														{
															"key": "key_name.option"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.caps_lock",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "caps_lock",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.caps_lock"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.enter"
														}
													],
													[
														{
															"key": "key_name.cmd"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.left_shift",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "left_shift",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.left_shift"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.copy"
														},
														{
															"text": " / ×2 "
														},
														{
															"key": "sg_actions.cut"
														}
													],
													[
														{
															"key": "key_name.shift"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.fn",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "fn",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.fn"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.paste"
														}
													],
													[
														{
															"key": "key_name.cmd"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.left_control",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "left_control",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.left_ctrl"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.cut"
														}
													],
													[
														{
															"key": "key_name.ctrl"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.left_option",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "left_option",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.left_option"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.delete"
														}
													],
													[
														{
															"key": "key_name.cmd"
														},
														{
															"text": " + "
														},
														{
															"key": "key_name.shift"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.left_command",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "left_command",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.left_command"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.backspace"
														}
													],
													[
														{
															"key": "tap_hold.hold.nav_layer"
														}
													]
												]
											}
										]
									}
								]
							},
							{
								"label": [
									{
										"key": "menu.tapholds.right_hand_tap_hold"
									}
								],
								"items": [
									{
										"path": "tap_holds.keys.right_command",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "right_command",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.right_command"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.tab"
														}
													],
													[
														{
															"text": "AltGr"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.right_option",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "right_option",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.right_option"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"template": "sg_actions.sticky_shift",
															"args": [
																[
																	{
																		"key": "key_name.shift"
																	}
																]
															]
														}
													],
													[
														{
															"key": "key_name.shift"
														}
													]
												]
											}
										]
									}
								]
							}
						],
						"state": {
							"path": "tap_holds.enabled",
							"default": false
						},
						"hint_key": "onboarding.page.tap_holds.rollover_note"
					},
					{
						"id": "shortcuts",
						"title_key": "menu.shortcuts.title",
						"question_key": "menu.shortcuts.enable",
						"description_key": "onboarding.page.shortcuts.description",
						"consent": false,
						"groups": [
							{
								"items": [
									{
										"path": "shortcuts.keyboard.secondary_a",
										"value": "select_line",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "A"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.select_line"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_d",
										"value": "open_downloads",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "D"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.open_downloads"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_e",
										"value": "open_file_manager",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "E"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.open_file_manager"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_g",
										"value": "open_chatgpt",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "G"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.open_chatgpt"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_h",
										"value": "screenshot_region_clipboard",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "H"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.screenshot_region_clipboard"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_i",
										"value": "open_system_settings",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "I"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.open_system_settings"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_m",
										"value": "activity_simulation",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "M"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.activity_simulation"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_b",
										"value": "surround_parens",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "B"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.surround_parens"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_o",
										"value": "ocr_screenshot",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "O"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.ocr_screenshot"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_p",
										"value": "display_mirror_toggle",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "P"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.display_mirror_toggle"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_s",
										"value": "copy_selected_path",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "S"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.copy_selected_path"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_t",
										"value": "teleport_mouse",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "T"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.teleport_mouse"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_u",
										"value": "uppercase_selection",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "U"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.uppercase_selection"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_w",
										"value": "titlecase_selection",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "W"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.titlecase_selection"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_x",
										"value": "pick_color",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "X"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.pick_color"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_capslock",
										"value": "toggle_capslock",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"key": "key_name.caps_lock"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.toggle_capslock"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_l",
										"value": "lock_screen",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "L"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.lock_screen"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_period",
										"value": "open_emoji_picker",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "."
											}
										],
										"value_label": [
											{
												"key": "sg_actions.open_emoji_picker"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.secondary_quote",
										"value": "spotlight_mouse",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "'"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.spotlight_mouse"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.primary_shift_v",
										"value": "paste_plain",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.cmd"
											},
											{
												"text": " + "
											},
											{
												"key": "key_name.shift"
											},
											{
												"text": " + "
											},
											{
												"text": "V"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.paste_plain"
											}
										]
									},
									{
										"path": "shortcuts.tap_keys.number_row_left",
										"value": "screenshot_fullscreen_save",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.shortcuts.tap_keys.number_row_left"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.screenshot_fullscreen_save"
											}
										]
									},
									{
										"path": "shortcuts.keys.wrap_text_if_selected",
										"value": true,
										"default": false,
										"recommended": true,
										"label": [
											{
												"key": "menu.shortcuts.selection_symbol"
											}
										],
										"value_label": [
											{
												"key": "shortcuts.label_wrap_text"
											}
										]
									}
								]
							}
						],
						"master": {
							"path": "shortcuts.enabled",
							"default": false
						}
					},
					{
						"id": "gestures",
						"title_key": "menu.gestures.title",
						"question_key": "menu.gestures.enable",
						"description_key": "onboarding.gestures.desc",
						"consent": false,
						"groups": [
							{
								"items": [
									{
										"path": "gestures.swipe_3_down",
										"value": "tab_close",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_3_down"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.tab_close"
											}
										]
									},
									{
										"path": "gestures.swipe_3_left",
										"value": "tab_next",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_3_left"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.tab_next"
											}
										]
									},
									{
										"path": "gestures.swipe_3_right",
										"value": "tab_prev",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_3_right"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.tab_prev"
											}
										]
									},
									{
										"path": "gestures.swipe_3_up",
										"value": "tab_new",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_3_up"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.tab_new"
											}
										]
									},
									{
										"path": "gestures.swipe_4_down",
										"value": "win_app_prev",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_4_down"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.win_app_prev"
											}
										]
									},
									{
										"path": "gestures.swipe_4_left",
										"value": "space_next",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_4_left"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.space_next"
											}
										]
									},
									{
										"path": "gestures.swipe_4_right",
										"value": "space_prev",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_4_right"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.space_prev"
											}
										]
									},
									{
										"path": "gestures.swipe_4_up",
										"value": "win_app_next",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_4_up"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.win_app_next"
											}
										]
									},
									{
										"path": "gestures.tap_3",
										"value": "left_click_toggle",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.tap_3"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.left_click_toggle"
											}
										]
									},
									{
										"path": "gestures.tap_4",
										"value": "alt_tab_monitor",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.tap_4"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.alt_tab_monitor"
											}
										]
									},
									{
										"path": "gestures.swipe_5_up",
										"value": "mission_control",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_5_up"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.mission_control"
											}
										]
									},
									{
										"path": "gestures.swipe_5_down",
										"value": "app_expose",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_5_down"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.app_expose"
											}
										]
									},
									{
										"path": "gestures.swipe_3_horiz",
										"value": "words",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_3_horiz"
											}
										],
										"value_label": [
											{
												"key": "ax_actions.words"
											}
										]
									},
									{
										"path": "gestures.swipe_4_horiz",
										"value": "spaces",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_4_horiz"
											}
										],
										"value_label": [
											{
												"key": "ax_actions.spaces"
											}
										]
									},
									{
										"path": "gestures.swipe_5_horiz",
										"value": "windows",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.swipe_5_horiz"
											}
										],
										"value_label": [
											{
												"key": "ax_actions.windows"
											}
										]
									}
								]
							}
						],
						"master": {
							"path": "gestures.enabled",
							"default": false
						},
						"hint_key": "dialog.gestures.warning_msg"
					},
					{
						"id": "keyboard_layout",
						"title_key": "menu.layout.title",
						"question_key": "menu.layout.enable",
						"description_key": "onboarding.page.keyboard_layout.description",
						"consent": false,
						"groups": [],
						"note_key": "onboarding.page.keyboard_layout.system_note",
						"controls": [
							{
								"id": "emulated_layout",
								"kind": "choice",
								"label_key": "onboarding.layout.emulated_layout",
								"available": true,
								"choices": [
									{
										"value": "none",
										"label_key": "onboarding.layout.emulated_none",
										"writes": [
											{
												"path": "layout.emulated_layout",
												"value": "",
												"default": ""
											},
											{
												"path": "layout.ergopti_variant",
												"value": "none",
												"default": "none"
											}
										]
									},
									{
										"value": "ergopti",
										"label_key": "onboarding.layout.emulated_ergopti",
										"writes": [
											{
												"path": "layout.emulated_layout",
												"value": "",
												"default": ""
											},
											{
												"path": "layout.ergopti_variant",
												"value": "ergopti",
												"default": "none"
											}
										]
									},
									{
										"value": "ergopti_plus",
										"label_key": "onboarding.layout.emulated_ergopti_plus",
										"writes": [
											{
												"path": "layout.emulated_layout",
												"value": "",
												"default": ""
											},
											{
												"path": "layout.ergopti_variant",
												"value": "ergopti_plus",
												"default": "none"
											}
										]
									}
								]
							},
							{
								"id": "alt_gr_emulation",
								"kind": "check",
								"label_key": "layout.ergoptialtgr",
								"available": true,
								"choices": [
									{
										"value": true,
										"writes": [
											{
												"path": "layout.ergopti_alt_gr",
												"value": true,
												"default": true
											}
										]
									},
									{
										"value": false,
										"writes": [
											{
												"path": "layout.ergopti_alt_gr",
												"value": false,
												"default": true
											}
										]
									}
								]
							},
							{
								"id": "number_row_emulation",
								"kind": "check",
								"label_key": "onboarding.layout.number_row_emulation",
								"available": true,
								"choices": [
									{
										"value": true,
										"writes": [
											{
												"path": "layout.emulate_number_row",
												"value": true,
												"default": true
											}
										]
									},
									{
										"value": false,
										"writes": [
											{
												"path": "layout.emulate_number_row",
												"value": false,
												"default": true
											}
										]
									}
								]
							},
							{
								"id": "number_row_order",
								"kind": "choice",
								"label_key": "menu.layout.number_row",
								"available": true,
								"choices": [
									{
										"value": "native",
										"label_key": "menu.layout.number_row_native",
										"writes": [
											{
												"path": "layout.direct_access_digits",
												"value": "native",
												"default": "native"
											}
										]
									},
									{
										"value": "digits",
										"label_key": "menu.layout.number_row_digits",
										"writes": [
											{
												"path": "layout.direct_access_digits",
												"value": "digits",
												"default": "native"
											}
										]
									},
									{
										"value": "symbols",
										"label_key": "menu.layout.number_row_symbols",
										"writes": [
											{
												"path": "layout.direct_access_digits",
												"value": "symbols",
												"default": "native"
											}
										]
									}
								],
								"capability": "number_row_live",
								"reason_key": "platform_reason.number_row_live_no_layout"
							}
						]
					},
					{
						"id": "hotstrings",
						"title_key": "menu.hotstrings.title",
						"question_key": "menu.hotstrings.enable",
						"description_key": "onboarding.page.hotstrings.description",
						"consent": false,
						"groups": [
							{
								"select_all": false,
								"items": [
									{
										"path": "hotstrings.typed_languages",
										"value": [
											"en"
										],
										"default": [],
										"recommended": true,
										"member": "en",
										"members": [
											"de",
											"en",
											"es",
											"fr",
											"it"
										],
										"label": [
											{
												"key": "onboarding.hotstrings.typed_english"
											}
										]
									}
								]
							},
							{
								"select_all": true,
								"groups": [
									{
										"path": "hotstrings.groups.autocorrection",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/autocorrection.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.autocorrection.brands_consumer",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#brands_consumer"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.brands_dev",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#brands_dev"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.brands_risky",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#brands_risky"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.acronyms_tech",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#acronyms_tech"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.acronyms_general",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#acronyms_general"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.media",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#media"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.data_science",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#data_science"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.typesetting",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#typesetting"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.magickey",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/magickey.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.magickey.repeat_corrections",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/repeatcorrections.toml#repeat_corrections"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_brands",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_brands"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_git",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_git"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_symbols",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_symbols"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_symbols_typst",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_symbols_typst"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_emoji_shortcodes",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_emoji_shortcodes"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_superscripts",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_superscripts"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.distancesreduction",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.distancesreduction.qu",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#qu"
													}
												]
											},
											{
												"path": "hotstrings.modules.distancesreduction.comma_j",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#comma_j"
													}
												]
											},
											{
												"path": "hotstrings.modules.distancesreduction.comma_far_letters",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#comma_far_letters"
													}
												]
											},
											{
												"path": "hotstrings.modules.distancesreduction.dead_key_e_circumflex",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#dead_key_e_circumflex"
													}
												]
											},
											{
												"path": "hotstrings.modules.distancesreduction.e_circumflex_e",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#e_circumflex_e"
													}
												]
											},
											{
												"path": "hotstrings.modules.distancesreduction.space_around_symbols",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#space_around_symbols"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.sfbsreduction",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.sfbsreduction.comma",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#comma"
													}
												]
											},
											{
												"path": "hotstrings.modules.sfbsreduction.e_circ",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#e_circ"
													}
												]
											},
											{
												"path": "hotstrings.modules.sfbsreduction.e_grave",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#e_grave"
													}
												]
											},
											{
												"path": "hotstrings.modules.sfbsreduction.bu",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#bu"
													}
												]
											},
											{
												"path": "hotstrings.modules.sfbsreduction.i_e_acute",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#i_e_acute"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.rolls",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "layouts/registry/ergopti/hotstrings/rolls.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.rolls.hc",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "HC ➜ WH"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.sx",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "SX ➜ SK"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.cx",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "CX ➜ CK"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.english_negation",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "NT’ ➜ N’T"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.ez",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "EÉ ➜ EZ"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.ct",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "P’ ➜ CT"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.english_words",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/rolls.toml#english_words"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.close_chevron_tag",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "<@ ➜ </"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.comment_open",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "\\\" ➜ /*"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.comment_close",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "\"\\ ➜ */"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.assign",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#! ➜ :="
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.not_equal",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "!# ➜ !="
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.paren_quote",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "(# ➜ (\""
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.bracket_quote",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "[# ➜ [\""
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.hashtag_parenthesis",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#( ➜ \")"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.hashtag_open_bracket",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#[ ➜ \"]"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.hashtag_close_bracket",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#] ➜ \"]"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.equal_string",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "[) ➜ = \"\""
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.left_arrow",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "=+ = ➜"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.assign_arrow_equal_right",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "$= ➜ =>"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.assign_arrow_equal_left",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "=$ ➜ <="
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.assign_arrow_minus_right",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "+? ➜ ->"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.assign_arrow_minus_left",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "?+ ➜ <-"
													}
												]
											}
										]
									}
								],
								"label": [
									{
										"key": "onboarding.hotstrings.all_languages"
									}
								]
							},
							{
								"select_all": true,
								"groups": [
									{
										"path": "hotstrings.groups.french_autocorrection",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/french/autocorrection.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.french_autocorrection.circumflex",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#circumflex"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.forgotten_accents",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#forgotten_accents"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.diaeresis",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#diaeresis"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.ligature_oe",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#ligature_oe"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.proper_names",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#proper_names"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.acronyms",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#acronyms"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.circumflex_ambiguous",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#circumflex_ambiguous"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.forgotten_accents_shared",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#forgotten_accents_shared"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.foreign_words",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#foreign_words"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.elision",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#elision"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.typos",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#typos"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.symbol_spacing",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#symbol_spacing"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.ou",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#ou"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.multiple_punctuation_marks",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#multiple_punctuation_marks"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.suffixes_a_chaining",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#suffixes_a_chaining"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.inversion_hyphen",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#inversion_hyphen"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.imperative_hyphen",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#imperative_hyphen"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.minus_apostrophe",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#minus_apostrophe"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.french_magickey",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/french/magickey.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.french_magickey.abbreviations_everyday",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#abbreviations_everyday"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.abbreviations_work",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#abbreviations_work"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.abbreviations_tech",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#abbreviations_tech"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.polite_formulas",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#polite_formulas"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.ordinals",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#ordinals"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.places",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#places"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.text_expansion_emojis",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#text_expansion_emojis"
													}
												]
											}
										]
									}
								],
								"label": [
									{
										"text": "🇫🇷 Français"
									}
								]
							},
							{
								"select_all": true,
								"groups": [
									{
										"path": "hotstrings.groups.english_autocorrection",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/english/autocorrection.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.english_autocorrection.contractions",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/english/autocorrection.toml#contractions"
													}
												]
											},
											{
												"path": "hotstrings.modules.english_autocorrection.misspellings",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/english/autocorrection.toml#misspellings"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.english_magickey",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/english/magickey.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.english_magickey.abbreviations",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/english/magickey.toml#abbreviations"
													}
												]
											}
										]
									}
								],
								"label": [
									{
										"text": "🇬🇧 English"
									}
								]
							}
						],
						"master": {
							"path": "hotstrings.enabled",
							"default": false
						},
						"magic_key": {
							"path": "hotstrings.trigger_char",
							"default": "★",
							"recommended": "★",
							"label_key": "onboarding.magic_key.desc",
							"hint_key": "onboarding.magic_key.choose_freely",
							"custom_label_key": "onboarding.magic_key.option_custom",
							"max_characters": 1,
							"options": [
								{
									"value": "★",
									"label_key": "onboarding.magic_key.option_blackstar"
								},
								{
									"value": "ù",
									"label_key": "onboarding.magic_key.option_ugrave"
								},
								{
									"value": ";",
									"label_key": "onboarding.magic_key.option_semicolon"
								}
							]
						}
					},
					{
						"id": "typography",
						"title_key": "menu.hotstrings.typography",
						"question_key": "onboarding.typography.question",
						"description_key": "onboarding.page.typography.description",
						"consent": false,
						"groups": [],
						"master": {
							"path": "hotstrings.typography.active",
							"default": false
						},
						"hotstrings_off_key": "onboarding.typography.hotstrings_off",
						"controls": [
							{
								"id": "typography_language",
								"kind": "language",
								"label_key": "menu.hotstrings.typography.language",
								"available": true,
								"choices": [
									{
										"value": "da",
										"name": "Dansk",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "da",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Hun sagde \"ja\"... Og gik.",
											"shown": "Hun sagde “ja”… Og gik."
										}
									},
									{
										"value": "de",
										"name": "Deutsch",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "de",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Wie geht's? \"Gut\"... Oder?",
											"shown": "Wie geht’s? „Gut“… Oder?"
										}
									},
									{
										"value": "en",
										"name": "English",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "en",
												"default": "fr"
											}
										],
										"example": {
											"typed": "It's a \"detail\"... Right?",
											"shown": "It’s a “detail”… Right?"
										}
									},
									{
										"value": "es",
										"name": "Español",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "es",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Dijo \"sí\"... ¿Verdad?",
											"shown": "Dijo «sí»… ¿Verdad?"
										}
									},
									{
										"value": "fr",
										"name": "Français",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "fr",
												"default": "fr"
											}
										],
										"example": {
											"typed": "L'important, c'est le \"détail\"... Non ?",
											"shown": "L’important, c’est le « détail »… Non ?"
										}
									},
									{
										"value": "fr-CA",
										"name": "Français (Canada)",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "fr-CA",
												"default": "fr"
											}
										],
										"example": {
											"typed": "L'important, c'est le \"détail\"... Non? Oui: bien.",
											"shown": "L’important, c’est le « détail »… Non? Oui : bien."
										}
									},
									{
										"value": "it",
										"name": "Italiano",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "it",
												"default": "fr"
											}
										],
										"example": {
											"typed": "L'ha detto: \"sì\"... Vero?",
											"shown": "L’ha detto: «sì»… Vero?"
										}
									},
									{
										"value": "nl",
										"name": "Nederlands",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "nl",
												"default": "fr"
											}
										],
										"example": {
											"typed": "'s Avonds zei ze \"ja\"...",
											"shown": "’s Avonds zei ze “ja”…"
										}
									},
									{
										"value": "no",
										"name": "Norsk",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "no",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Hun sa \"ja\"... Og gikk.",
											"shown": "Hun sa «ja»… Og gikk."
										}
									},
									{
										"value": "pl",
										"name": "Polski",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "pl",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Powiedziała \"tak\"... I wyszła.",
											"shown": "Powiedziała „tak”… I wyszła."
										}
									},
									{
										"value": "pt",
										"name": "Português",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "pt",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Ela disse \"sim\"... Não foi?",
											"shown": "Ela disse “sim”… Não foi?"
										}
									},
									{
										"value": "sv",
										"name": "Svenska",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "sv",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Hon sa \"ja\"... Och gick.",
											"shown": "Hon sa ”ja”… Och gick."
										}
									},
									{
										"value": "tr",
										"name": "Türkçe",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "tr",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Ankara'da \"evet\" dedi...",
											"shown": "Ankara’da “evet” dedi…"
										}
									},
									{
										"value": "cs",
										"name": "Čeština",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "cs",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Řekla: \"Ano\"... A odešla.",
											"shown": "Řekla: „Ano“… A odešla."
										}
									},
									{
										"value": "ru",
										"name": "Русский",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ru",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Она сказала \"да\"... И ушла.",
											"shown": "Она сказала «да»… И ушла."
										}
									},
									{
										"value": "uk",
										"name": "Українська",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "uk",
												"default": "fr"
											}
										],
										"example": {
											"typed": "У п'ятницю сказала \"так\"...",
											"shown": "У п’ятницю сказала «так»…"
										}
									},
									{
										"value": "he",
										"name": "עברית",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "he",
												"default": "fr"
											}
										],
										"example": {
											"typed": "היא אמרה \"כן\"... והלכה.",
											"shown": "היא אמרה ”כן”… והלכה."
										}
									},
									{
										"value": "ar",
										"name": "العربية",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ar",
												"default": "fr"
											}
										],
										"example": {
											"typed": "قالت: \"نعم\"... ثم ذهبت.",
											"shown": "قالت: «نعم»… ثم ذهبت."
										}
									},
									{
										"value": "hi",
										"name": "हिन्दी",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "hi",
												"default": "fr"
											}
										],
										"example": {
											"typed": "उसने कहा \"हाँ\"... और चली गई।",
											"shown": "उसने कहा “हाँ”… और चली गई।"
										}
									},
									{
										"value": "zh",
										"name": "中文",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "zh",
												"default": "fr"
											}
										],
										"example": {
											"typed": "她说\"好\"...",
											"shown": "她说“好”…"
										}
									},
									{
										"value": "ja",
										"name": "日本語",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ja",
												"default": "fr"
											}
										],
										"example": {
											"typed": "彼女は\"はい\"と言った...",
											"shown": "彼女は「はい」と言った…"
										}
									},
									{
										"value": "ko",
										"name": "한국어",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ko",
												"default": "fr"
											}
										],
										"example": {
											"typed": "그녀는 \"네\"라고 했다...",
											"shown": "그녀는 “네”라고 했다…"
										}
									}
								],
								"example_labels": {
									"typed_key": "onboarding.typography.typed",
									"shown_key": "onboarding.typography.shown"
								}
							}
						]
					},
					{
						"id": "llm",
						"title_key": "menu.llm.title",
						"question_key": "menu.llm.enable",
						"description_key": "onboarding.page.llm.description",
						"consent": false,
						"groups": [],
						"master": {
							"path": "llm.enabled",
							"default": false
						}
					},
					{
						"id": "metrics",
						"title_key": "menu.metrics.title",
						"question_key": "menu.metrics.enable",
						"description_key": "onboarding.metrics.desc",
						"consent": true,
						"groups": [],
						"master": {
							"path": "metrics.enabled",
							"default": false
						}
					}
				],
				"practice": {
					"page": "hotstrings",
					"path": "hotstrings.modules.magickey.text_expansion_brands",
					"trigger": "gg★",
					"marker": "★",
					"output": "Google"
				}
			},
			"linux": {
				"manifest_platform": "linux",
				"pages": [
					{
						"id": "tap_holds",
						"title_key": "menu.tapholds.title",
						"question_key": "menu.tapholds.enable",
						"description_key": "onboarding.page.tap_holds.description",
						"consent": false,
						"groups": [
							{
								"label": [
									{
										"key": "menu.tapholds.left_hand_tap_hold"
									}
								],
								"items": [
									{
										"path": "tap_holds.keys.tab",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "tab",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.tab"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.alt_tab_monitor"
														}
													],
													[
														{
															"key": "key_name.alt"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.caps_lock",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "caps_lock",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.caps_lock"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.enter"
														}
													],
													[
														{
															"key": "key_name.ctrl"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.left_shift",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "left_shift",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.left_shift"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.copy"
														},
														{
															"text": " / ×2 "
														},
														{
															"key": "sg_actions.cut"
														}
													],
													[
														{
															"key": "key_name.shift"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.left_ctrl",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "left_ctrl",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.left_ctrl"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.paste"
														},
														{
															"text": " / ×2 "
														},
														{
															"key": "sg_actions.paste_plain"
														}
													],
													[
														{
															"key": "key_name.ctrl"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.left_alt",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "left_alt",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.left_alt"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.backspace"
														}
													],
													[
														{
															"key": "tap_hold.hold.nav_layer"
														}
													]
												]
											}
										]
									}
								]
							},
							{
								"label": [
									{
										"key": "menu.tapholds.right_hand_tap_hold"
									}
								],
								"items": [
									{
										"path": "tap_holds.keys.alt_gr",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "alt_gr",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.alt_gr"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.tab"
														}
													],
													[
														{
															"key": "key_name.alt_gr"
														}
													]
												]
											}
										]
									},
									{
										"path": "tap_holds.keys.right_ctrl",
										"value": true,
										"default": false,
										"recommended": true,
										"tap_hold_key": "right_ctrl",
										"customised_value": "customised",
										"label": [
											{
												"key": "key_name.right_ctrl"
											}
										],
										"value_label": [
											{
												"template": "onboarding.checklist.tap_hold",
												"args": [
													[
														{
															"key": "sg_actions.one_shot_shift"
														}
													],
													[
														{
															"key": "key_name.shift"
														}
													]
												]
											}
										]
									}
								]
							}
						],
						"state": {
							"path": "tap_holds.enabled",
							"default": false
						}
					},
					{
						"id": "shortcuts",
						"title_key": "menu.shortcuts.title",
						"question_key": "menu.shortcuts.enable",
						"description_key": "onboarding.page.shortcuts.description",
						"consent": false,
						"groups": [
							{
								"items": [
									{
										"path": "shortcuts.wrap_text_if_selected",
										"value": true,
										"default": false,
										"recommended": true,
										"label": [
											{
												"key": "shortcuts.label_wrap_text"
											}
										]
									},
									{
										"path": "shortcuts.key_combination_taps.alt_gr_then_left_alt",
										"value": "ctrl_backspace",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.alt_gr"
											},
											{
												"text": " + "
											},
											{
												"key": "key_name.left_alt"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.ctrl_backspace"
											}
										]
									},
									{
										"path": "shortcuts.key_combination_taps.alt_gr_then_caps_lock",
										"value": "ctrl_delete",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.alt_gr"
											},
											{
												"text": " + "
											},
											{
												"key": "key_name.caps_lock"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.ctrl_delete"
											}
										]
									},
									{
										"path": "shortcuts.key_combination_taps.left_alt_then_caps_lock",
										"value": "caps_word",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.left_alt"
											},
											{
												"text": " + "
											},
											{
												"key": "key_name.caps_lock"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.caps_word"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.primary_b",
										"value": "surround_parens",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "B"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.surround_parens"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.primary_o",
										"value": "ocr_screenshot",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "O"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.ocr_screenshot"
											}
										]
									},
									{
										"path": "shortcuts.keyboard.primary_g",
										"value": "open_chatgpt",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "key_name.ctrl"
											},
											{
												"text": " + "
											},
											{
												"text": "G"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.open_chatgpt"
											}
										]
									},
									{
										"path": "shortcuts.tap_keys.number_row_left",
										"value": "screenshot_fullscreen_save",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.shortcuts.tap_keys.number_row_left"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.screenshot_fullscreen_save"
											}
										]
									}
								]
							}
						],
						"master": {
							"path": "shortcuts.enabled",
							"default": false
						},
						"sub_switch": {
							"path": "category_enabled.key_combinations",
							"default": true,
							"independent": true,
							"items": [
								"shortcuts.key_combination_taps.alt_gr_then_left_alt",
								"shortcuts.key_combination_taps.alt_gr_then_caps_lock",
								"shortcuts.key_combination_taps.left_alt_then_caps_lock"
							]
						}
					},
					{
						"id": "gestures",
						"title_key": "menu.gestures.title",
						"question_key": "menu.gestures.enable",
						"description_key": "onboarding.gestures.desc",
						"consent": false,
						"groups": [
							{
								"items": [
									{
										"path": "gestures.tap_3",
										"value": "left_click_toggle",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.tap_3"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.left_click_toggle"
											}
										]
									},
									{
										"path": "gestures.tap_4",
										"value": "alt_tab_monitor",
										"default": "none",
										"recommended": true,
										"label": [
											{
												"key": "menu.gestures.tap_4"
											}
										],
										"value_label": [
											{
												"key": "sg_actions.alt_tab_monitor"
											}
										]
									}
								]
							}
						],
						"master": {
							"path": "gestures.enabled",
							"default": false
						},
						"hint_key": "gestures.system.warning"
					},
					{
						"id": "keyboard_layout",
						"title_key": "menu.layout.title",
						"question_key": "menu.layout.enable",
						"description_key": "onboarding.page.keyboard_layout.description",
						"consent": false,
						"groups": [],
						"note_key": "onboarding.page.keyboard_layout.system_note",
						"controls": [
							{
								"id": "emulated_layout",
								"kind": "choice",
								"label_key": "onboarding.layout.emulated_layout",
								"available": true,
								"choices": [
									{
										"value": "none",
										"label_key": "onboarding.layout.emulated_none",
										"writes": [
											{
												"path": "layout.emulated_layout",
												"value": "",
												"default": ""
											},
											{
												"path": "layout.ergopti_variant",
												"value": "none",
												"default": "none"
											}
										]
									},
									{
										"value": "ergopti",
										"label_key": "onboarding.layout.emulated_ergopti",
										"writes": [
											{
												"path": "layout.emulated_layout",
												"value": "",
												"default": ""
											},
											{
												"path": "layout.ergopti_variant",
												"value": "ergopti",
												"default": "none"
											}
										]
									},
									{
										"value": "ergopti_plus",
										"label_key": "onboarding.layout.emulated_ergopti_plus",
										"writes": [
											{
												"path": "layout.emulated_layout",
												"value": "",
												"default": ""
											},
											{
												"path": "layout.ergopti_variant",
												"value": "ergopti_plus",
												"default": "none"
											}
										]
									}
								]
							},
							{
								"id": "alt_gr_emulation",
								"kind": "check",
								"label_key": "layout.ergoptialtgr",
								"available": true,
								"choices": [
									{
										"value": true,
										"writes": [
											{
												"path": "layout.ergopti_alt_gr",
												"value": true,
												"default": true
											}
										]
									},
									{
										"value": false,
										"writes": [
											{
												"path": "layout.ergopti_alt_gr",
												"value": false,
												"default": true
											}
										]
									}
								]
							},
							{
								"id": "number_row_emulation",
								"kind": "check",
								"label_key": "onboarding.layout.number_row_emulation",
								"available": true,
								"choices": [
									{
										"value": true,
										"writes": [
											{
												"path": "layout.emulate_number_row",
												"value": true,
												"default": true
											}
										]
									},
									{
										"value": false,
										"writes": [
											{
												"path": "layout.emulate_number_row",
												"value": false,
												"default": true
											}
										]
									}
								]
							},
							{
								"id": "number_row_order",
								"kind": "choice",
								"label_key": "menu.layout.number_row",
								"available": true,
								"choices": [
									{
										"value": "native",
										"label_key": "menu.layout.number_row_native",
										"writes": [
											{
												"path": "layout.direct_access_digits",
												"value": "native",
												"default": "native"
											}
										]
									},
									{
										"value": "digits",
										"label_key": "menu.layout.number_row_digits",
										"writes": [
											{
												"path": "layout.direct_access_digits",
												"value": "digits",
												"default": "native"
											}
										]
									},
									{
										"value": "symbols",
										"label_key": "menu.layout.number_row_symbols",
										"writes": [
											{
												"path": "layout.direct_access_digits",
												"value": "symbols",
												"default": "native"
											}
										]
									}
								],
								"capability": "number_row_live",
								"reason_key": "platform_reason.number_row_live_no_layout"
							}
						]
					},
					{
						"id": "hotstrings",
						"title_key": "menu.hotstrings.title",
						"question_key": "menu.hotstrings.enable",
						"description_key": "onboarding.page.hotstrings.description",
						"consent": false,
						"groups": [
							{
								"select_all": false,
								"items": [
									{
										"path": "hotstrings.typed_languages",
										"value": [
											"en"
										],
										"default": [],
										"recommended": true,
										"member": "en",
										"members": [
											"de",
											"en",
											"es",
											"fr",
											"it"
										],
										"label": [
											{
												"key": "onboarding.hotstrings.typed_english"
											}
										]
									}
								]
							},
							{
								"select_all": true,
								"groups": [
									{
										"path": "hotstrings.groups.autocorrection",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/autocorrection.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.autocorrection.brands_consumer",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#brands_consumer"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.brands_dev",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#brands_dev"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.brands_risky",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#brands_risky"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.acronyms_tech",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#acronyms_tech"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.acronyms_general",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#acronyms_general"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.media",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#media"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.data_science",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#data_science"
													}
												]
											},
											{
												"path": "hotstrings.modules.autocorrection.typesetting",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/autocorrection.toml#typesetting"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.magickey",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/magickey.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.magickey.repeat_corrections",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/repeatcorrections.toml#repeat_corrections"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_brands",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_brands"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_git",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_git"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_symbols",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_symbols"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_symbols_typst",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_symbols_typst"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_emoji_shortcodes",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_emoji_shortcodes"
													}
												]
											},
											{
												"path": "hotstrings.modules.magickey.text_expansion_superscripts",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/magickey.toml#text_expansion_superscripts"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.distancesreduction",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.distancesreduction.qu",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#qu"
													}
												]
											},
											{
												"path": "hotstrings.modules.distancesreduction.comma_j",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#comma_j"
													}
												]
											},
											{
												"path": "hotstrings.modules.distancesreduction.comma_far_letters",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#comma_far_letters"
													}
												]
											},
											{
												"path": "hotstrings.modules.distancesreduction.dead_key_e_circumflex",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#dead_key_e_circumflex"
													}
												]
											},
											{
												"path": "hotstrings.modules.distancesreduction.e_circumflex_e",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#e_circumflex_e"
													}
												]
											},
											{
												"path": "hotstrings.modules.distancesreduction.space_around_symbols",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/distancesreduction.toml#space_around_symbols"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.sfbsreduction",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.sfbsreduction.comma",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#comma"
													}
												]
											},
											{
												"path": "hotstrings.modules.sfbsreduction.e_circ",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#e_circ"
													}
												]
											},
											{
												"path": "hotstrings.modules.sfbsreduction.e_grave",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#e_grave"
													}
												]
											},
											{
												"path": "hotstrings.modules.sfbsreduction.bu",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#bu"
													}
												]
											},
											{
												"path": "hotstrings.modules.sfbsreduction.i_e_acute",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/sfbsreduction.toml#i_e_acute"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.rolls",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "layouts/registry/ergopti/hotstrings/rolls.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.rolls.hc",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "HC ➜ WH"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.sx",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "SX ➜ SK"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.cx",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "CX ➜ CK"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.english_negation",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "NT’ ➜ N’T"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.ez",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "EÉ ➜ EZ"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.ct",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "P’ ➜ CT"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.english_words",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "layouts/registry/ergopti/hotstrings/rolls.toml#english_words"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.close_chevron_tag",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "<@ ➜ </"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.comment_open",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "\\\" ➜ /*"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.comment_close",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "\"\\ ➜ */"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.assign",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#! ➜ :="
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.not_equal",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "!# ➜ !="
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.paren_quote",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "(# ➜ (\""
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.bracket_quote",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "[# ➜ [\""
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.hashtag_parenthesis",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#( ➜ \")"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.hashtag_open_bracket",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#[ ➜ \"]"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.hashtag_close_bracket",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "#] ➜ \"]"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.equal_string",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "[) ➜ = \"\""
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.left_arrow",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "=+ = ➜"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.assign_arrow_equal_right",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "$= ➜ =>"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.assign_arrow_equal_left",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "=$ ➜ <="
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.assign_arrow_minus_right",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "+? ➜ ->"
													}
												]
											},
											{
												"path": "hotstrings.modules.rolls.assign_arrow_minus_left",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text": "?+ ➜ <-"
													}
												]
											}
										]
									}
								],
								"label": [
									{
										"key": "onboarding.hotstrings.all_languages"
									}
								]
							},
							{
								"select_all": true,
								"groups": [
									{
										"path": "hotstrings.groups.french_autocorrection",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/french/autocorrection.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.french_autocorrection.circumflex",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#circumflex"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.forgotten_accents",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#forgotten_accents"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.diaeresis",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#diaeresis"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.ligature_oe",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#ligature_oe"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.proper_names",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#proper_names"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.acronyms",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#acronyms"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.circumflex_ambiguous",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#circumflex_ambiguous"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.forgotten_accents_shared",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#forgotten_accents_shared"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.foreign_words",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#foreign_words"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.elision",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#elision"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.typos",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#typos"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.symbol_spacing",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#symbol_spacing"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.ou",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#ou"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.multiple_punctuation_marks",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#multiple_punctuation_marks"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.suffixes_a_chaining",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#suffixes_a_chaining"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.inversion_hyphen",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#inversion_hyphen"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.imperative_hyphen",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#imperative_hyphen"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_autocorrection.minus_apostrophe",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/autocorrection.toml#minus_apostrophe"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.french_magickey",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/french/magickey.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.french_magickey.abbreviations_everyday",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#abbreviations_everyday"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.abbreviations_work",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#abbreviations_work"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.abbreviations_tech",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#abbreviations_tech"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.polite_formulas",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#polite_formulas"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.ordinals",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#ordinals"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.places",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#places"
													}
												]
											},
											{
												"path": "hotstrings.modules.french_magickey.text_expansion_emojis",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/french/magickey.toml#text_expansion_emojis"
													}
												]
											}
										]
									}
								],
								"label": [
									{
										"text": "🇫🇷 Français"
									}
								]
							},
							{
								"select_all": true,
								"groups": [
									{
										"path": "hotstrings.groups.english_autocorrection",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/english/autocorrection.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.english_autocorrection.contractions",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/english/autocorrection.toml#contractions"
													}
												]
											},
											{
												"path": "hotstrings.modules.english_autocorrection.misspellings",
												"value": true,
												"default": false,
												"recommended": true,
												"label": [
													{
														"text_ref": "hotstrings/english/autocorrection.toml#misspellings"
													}
												]
											}
										]
									},
									{
										"path": "hotstrings.groups.english_magickey",
										"value": true,
										"default": false,
										"label": [
											{
												"text_ref": "hotstrings/english/magickey.toml"
											}
										],
										"items": [
											{
												"path": "hotstrings.modules.english_magickey.abbreviations",
												"value": true,
												"default": false,
												"recommended": false,
												"label": [
													{
														"text_ref": "hotstrings/english/magickey.toml#abbreviations"
													}
												]
											}
										]
									}
								],
								"label": [
									{
										"text": "🇬🇧 English"
									}
								]
							}
						],
						"magic_key": {
							"path": "hotstrings.trigger_char",
							"default": "★",
							"recommended": "★",
							"label_key": "onboarding.magic_key.desc",
							"hint_key": "onboarding.magic_key.choose_freely",
							"custom_label_key": "onboarding.magic_key.option_custom",
							"max_characters": 1,
							"validation": "one_character",
							"options": [
								{
									"value": "★",
									"label_key": "onboarding.magic_key.option_blackstar"
								},
								{
									"value": "ù",
									"label_key": "onboarding.magic_key.option_ugrave"
								},
								{
									"value": ";",
									"label_key": "onboarding.magic_key.option_semicolon"
								}
							]
						}
					},
					{
						"id": "typography",
						"title_key": "menu.hotstrings.typography",
						"question_key": "onboarding.typography.question",
						"description_key": "onboarding.page.typography.description",
						"consent": false,
						"groups": [],
						"master": {
							"path": "hotstrings.typography.active",
							"default": false
						},
						"hotstrings_off_key": "onboarding.typography.hotstrings_off",
						"controls": [
							{
								"id": "typography_language",
								"kind": "language",
								"label_key": "menu.hotstrings.typography.language",
								"available": true,
								"choices": [
									{
										"value": "da",
										"name": "Dansk",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "da",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Hun sagde \"ja\"... Og gik.",
											"shown": "Hun sagde “ja”… Og gik."
										}
									},
									{
										"value": "de",
										"name": "Deutsch",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "de",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Wie geht's? \"Gut\"... Oder?",
											"shown": "Wie geht’s? „Gut“… Oder?"
										}
									},
									{
										"value": "en",
										"name": "English",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "en",
												"default": "fr"
											}
										],
										"example": {
											"typed": "It's a \"detail\"... Right?",
											"shown": "It’s a “detail”… Right?"
										}
									},
									{
										"value": "es",
										"name": "Español",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "es",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Dijo \"sí\"... ¿Verdad?",
											"shown": "Dijo «sí»… ¿Verdad?"
										}
									},
									{
										"value": "fr",
										"name": "Français",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "fr",
												"default": "fr"
											}
										],
										"example": {
											"typed": "L'important, c'est le \"détail\"... Non ?",
											"shown": "L’important, c’est le « détail »… Non ?"
										}
									},
									{
										"value": "fr-CA",
										"name": "Français (Canada)",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "fr-CA",
												"default": "fr"
											}
										],
										"example": {
											"typed": "L'important, c'est le \"détail\"... Non? Oui: bien.",
											"shown": "L’important, c’est le « détail »… Non? Oui : bien."
										}
									},
									{
										"value": "it",
										"name": "Italiano",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "it",
												"default": "fr"
											}
										],
										"example": {
											"typed": "L'ha detto: \"sì\"... Vero?",
											"shown": "L’ha detto: «sì»… Vero?"
										}
									},
									{
										"value": "nl",
										"name": "Nederlands",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "nl",
												"default": "fr"
											}
										],
										"example": {
											"typed": "'s Avonds zei ze \"ja\"...",
											"shown": "’s Avonds zei ze “ja”…"
										}
									},
									{
										"value": "no",
										"name": "Norsk",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "no",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Hun sa \"ja\"... Og gikk.",
											"shown": "Hun sa «ja»… Og gikk."
										}
									},
									{
										"value": "pl",
										"name": "Polski",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "pl",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Powiedziała \"tak\"... I wyszła.",
											"shown": "Powiedziała „tak”… I wyszła."
										}
									},
									{
										"value": "pt",
										"name": "Português",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "pt",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Ela disse \"sim\"... Não foi?",
											"shown": "Ela disse “sim”… Não foi?"
										}
									},
									{
										"value": "sv",
										"name": "Svenska",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "sv",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Hon sa \"ja\"... Och gick.",
											"shown": "Hon sa ”ja”… Och gick."
										}
									},
									{
										"value": "tr",
										"name": "Türkçe",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "tr",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Ankara'da \"evet\" dedi...",
											"shown": "Ankara’da “evet” dedi…"
										}
									},
									{
										"value": "cs",
										"name": "Čeština",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "cs",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Řekla: \"Ano\"... A odešla.",
											"shown": "Řekla: „Ano“… A odešla."
										}
									},
									{
										"value": "ru",
										"name": "Русский",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ru",
												"default": "fr"
											}
										],
										"example": {
											"typed": "Она сказала \"да\"... И ушла.",
											"shown": "Она сказала «да»… И ушла."
										}
									},
									{
										"value": "uk",
										"name": "Українська",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "uk",
												"default": "fr"
											}
										],
										"example": {
											"typed": "У п'ятницю сказала \"так\"...",
											"shown": "У п’ятницю сказала «так»…"
										}
									},
									{
										"value": "he",
										"name": "עברית",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "he",
												"default": "fr"
											}
										],
										"example": {
											"typed": "היא אמרה \"כן\"... והלכה.",
											"shown": "היא אמרה ”כן”… והלכה."
										}
									},
									{
										"value": "ar",
										"name": "العربية",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ar",
												"default": "fr"
											}
										],
										"example": {
											"typed": "قالت: \"نعم\"... ثم ذهبت.",
											"shown": "قالت: «نعم»… ثم ذهبت."
										}
									},
									{
										"value": "hi",
										"name": "हिन्दी",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "hi",
												"default": "fr"
											}
										],
										"example": {
											"typed": "उसने कहा \"हाँ\"... और चली गई।",
											"shown": "उसने कहा “हाँ”… और चली गई।"
										}
									},
									{
										"value": "zh",
										"name": "中文",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "zh",
												"default": "fr"
											}
										],
										"example": {
											"typed": "她说\"好\"...",
											"shown": "她说“好”…"
										}
									},
									{
										"value": "ja",
										"name": "日本語",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ja",
												"default": "fr"
											}
										],
										"example": {
											"typed": "彼女は\"はい\"と言った...",
											"shown": "彼女は「はい」と言った…"
										}
									},
									{
										"value": "ko",
										"name": "한국어",
										"writes": [
											{
												"path": "hotstrings.typography.language",
												"value": "ko",
												"default": "fr"
											}
										],
										"example": {
											"typed": "그녀는 \"네\"라고 했다...",
											"shown": "그녀는 “네”라고 했다…"
										}
									}
								],
								"example_labels": {
									"typed_key": "onboarding.typography.typed",
									"shown_key": "onboarding.typography.shown"
								}
							}
						]
					},
					{
						"id": "llm",
						"title_key": "menu.llm.title",
						"question_key": "menu.llm.enable",
						"description_key": "onboarding.page.llm.description",
						"consent": false,
						"groups": [],
						"master": {
							"path": "llm.enabled",
							"default": false
						}
					},
					{
						"id": "metrics",
						"title_key": "menu.metrics.title",
						"question_key": "menu.metrics.enable",
						"description_key": "onboarding.metrics.desc",
						"consent": true,
						"groups": [],
						"master": {
							"path": "metrics.enabled",
							"default": false
						}
					}
				],
				"practice": {
					"page": "hotstrings",
					"path": "hotstrings.modules.magickey.text_expansion_brands",
					"trigger": "gg★",
					"marker": "★",
					"output": "Google"
				}
			}
		}
	};
})(window);

function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`fr_swann`]={"chars":layoutAnalysisCorpusTable([`01279 eaistnurlodmcpév,'qfhbgà.j-xè"yêMSCzEù;wçOûV:îâ!IAPLôJFG?BDTQ()NRUHïÉkXÇWZëüY\xA0È`],`-6,,4,1,-1,-157272,41469,51735,4319,65,3406,1600,3773,1569,5371,5884,9597,5378,884,610,6818,1183,34,651,982,4568,1439,13,104,1447,94,162,494,999,350,88,60,12,692,333,97,2,203,29,13,46,,26,48,30,5,20,21,26,26,17,34,21,3,27,34,40,30,4,2,82,5,15,1,41,22,31,4,29,8,25,3,2,9,4,,2,1,2,`),"bigrams":layoutAnalysisCorpusTable([`11227est a ele d,nirqo  oanr i  etum lusneaiilcuieerpiuutnca iateso a mv l uàtvssns cr p leo' pauu dp.éo'mrssvldnnédprtar lm th nt'arndfviuuéghmdjsabemdtiulaxan nr''ceoéaècr fêafjecgbtté mérdus rciiidepnesbe-oocs-tn'hêoécb fifmb nrn;wpiSuùMzpuilgyovgelièsiscrjraûf yoep icmé"n Oo:mbjlerag oIélurhuénéôvfisîEt  'hpgam !y C.jeçMécnVg p f rrrJ"ei r pnfâguépéa'x çséumcle-uovueup'ytFt CMgdS-bQé--oLé?E'etié i-uaîChVexis.Pdlnr'Corcârejsl ex!LàrdiuG -gmafhlo-oèaVdFh"Gb "Ax-artpxê-Mx)çêCbz-er  lé'SAnyEflx"uèNtxEUduéstu?PJsâ"AByAèPl)DadOtucehBnogrèyè"Bemz"gDs blosehléBesxèrhn'cnPentDTrx"lûaflpsdh Odfn""à'Ecré'-MRenzèépù'DMp"abzâû'HLShxytê""(ns ""(SfipLOPmrvvà"DTaoséOtÉî"""HTaorruô""AT-GLMTciors"--BCGefilmnè"-GemsyèFORbimê-AGIainnu "BMTrtttuuy"-PRntyé""DJPcqtvâ--ATginnçç'(Nay "-Dlnt )--AAACERScoosuÇâééî "(IJNPaaglmruxz"--MPSbloozzééï "'-AJfglosyêï"--EIVaeffgglnortvxéôû "(-AACCDFFNPXcdehmnoyàéïï""""((---IINRXabcdgiklmouuxy""(((-.HILMOVaabbcdfinxéé""''(.VWghiloruuvyzàâèîû   """'((ACDEHJORSVbchkmoopprtxyzzÉààëï!!""",--AAADEEHLNNNOOPRSSTWbcdfillnnnsxyyyyzzzÉââççï !""(((())-1ACDEHHIILMNOOOPRTTUZaabbcddddgghhhhilloprsssxzzÉààé  !""''((((----00??AAACCCEEEEEEFFFGGIIIILMOOPRRRUUabbcccdddeffhkkklllmmmmnnpppqqrssstuwxxxyzzÇÇÉÉèïïôôü   !"""""'''''((((((((((()----------......00199AAAAABBBBBCCCCDDDEEEEEEGHHHIIIIIIIIJLLLLMMMMMMMNNNNNNOOOPPPPPQRRSSSSSSSSSTTTTTUUUUUUUUUVVXXXXYYZZZabccccdddeggghkkkkklllloooooppppssstuvvwxxyyyyyyyz\xA0ÇÈÉÉÉÉÉàâèèêëïïïôôùûüü`,`09090   dilsenpe tteuuscnn  esqareremaeeet nlleieluaa nsasornrur,aitvraaf v  ieisdo hiàouummairs'tj'e treoo,to'inc altoléoimbteéoéitsauaioxveeapéeumlcio,mlop cig'duéa.ssgri,Motbiov riusr"bcc a'Srrvgcrzp,iéra-ltu. -goomùptehe,fêoCumé audwc a ipèsa crnxéqspaq'è'udtrEaypsyflé, vVdp 'aaqf.yu-bllàdnémgfmtélbctt.OPhiéiîuI eLo"ugomvcçeéêhFuAêgve,-éGlJ .étojntdqy,Ba-abèé,;m,duéûfèOs:rhDe.lsalsujêcfe. là"ôxf(-igfn'uidp.;.a,bqbêhgpôcf:à"èT!i"a,qîpoiQet jû!tqdûc,oèorMuuçCu.pççêêcvtot,ucaé-v?;NRgbmihhon .aJqto;eun-yo:â."e'!mA e,lvoh e-mnè-èhèaêv âmml.oqy,Vèimâjy ?)ââqrçyqn"yr ,;uo!"'o:-cpr.êmçûûôUr.s"EO-Ass-âEEloj:eguû,taé,phêog âi'e éé'lNQc?fHIleo,zâohrsôêî.Duhï,);uylcLSTérzï!?hldfiaoeéêuy;jyâP,Hirobâ"cnlbsÉaytèldlcet!,nànrIo?jx"zeleeû!?l!èrFjié-)pi;méal. mèlCbviê:yè'àIpe:.XrVoûzîÉ.fuprslhauqéîn:aq-:mÇbqno'â";âvâ';;u)Mhié'â;eh.a!"vôtHsdu-gdohtpsvAD eI!â.îmsfâè)jâ"hmlkRaScmuéèaiihVktem.ô.c!?lqBUandlFPamtaiI?d-hyje:îxâêh-?H"msG)a iupaxé î!;èu)!)çgu"îo,éa,,)!"z?zygé;nqlm1WwqÇéÉbiRiExeéiE rb?êiûaz.ôîc)?!èv)?le!-!hj"LnNtyrcmuàNOuMUATWéâAè"âtâ")mîûgv);in?yzgisâûnZ.Gijtuà:;JebHUSEo,EuEé blROIRSéeë,m;!"dôhü.nstizôë-jlrz:)tt":é2è)ÉàcôIMnéBgry 0).MUYEOè,MRUareéêléVdséAyTùèCDu Ravydzê:jy'";" ay-?î!");bk!ny',hjvîb)i?oydivAàcpffr ps7x\xA0::WZoç-LUprCJPSTUVfgrv""):;INRTYq(0Pcjm.;. ,,?CjzRhuèé yÉô,Éü!CLZpvhOUô.;NQScgÈO EyèABIOPSU ,.CIyINVEHLSyU A".:EIThpt!EOwÉEIJNPTXrs ê .elSl euk.):âû)gvé!"--.orsuXknê)-:?k")?wdkwpï ôuuè!":uzâè; 'R EPdmv ozq"cdunv!, r`],`-1,,,,,-40798,17504,2131,2003,1666,2821,374,47,162,1187,12,199,318,25,20,410,1202,138,296,120,151,398,638,16,125,96,294,306,132,220,394,169,243,50,212,336,105,295,111,108,4,86,149,1,81,28,35,82,28,131,6,91,4,13,37,202,250,81,1,62,4,13,43,92,12,132,39,106,99,1,10,27,22,46,13,,83,18,27,35,23,31,31,14,34,28,119,18,7,13,90,5,24,31,148,55,3,30,7,28,42,24,97,2,30,5,171,12,6,22,28,97,,65,9,55,4,5,18,9,20,17,60,2,5,18,4,,14,82,15,22,1,48,35,61,15,32,27,16,4,13,21,26,47,39,3,35,80,18,1,5,22,4,4,15,3,3,6,,36,35,23,3,6,11,4,37,11,14,5,27,24,13,4,2,1,8,3,3,7,27,3,3,15,9,13,9,8,3,8,2,10,10,15,10,11,5,4,4,3,,9,,34,11,1,2,2,5,11,,,6,,1,5,1,,3,1,6,2,1,1,1,4,34,,2,2,1,30,,3,5,4,7,5,11,2,14,3,13,2,3,5,4,,4,8,7,8,1,5,5,3,12,4,1,3,5,6,14,18,,1,6,1,6,4,4,2,1,3,2,5,,,16,,10,,2,6,2,5,2,,1,8,2,2,5,,1,8,3,2,1,5,1,1,3,2,,,,2,6,9,3,2,1,5,5,1,1,2,,6,1,7,,3,,3,3,3,,7,1,1,2,1,5,,,2,2,5,1,3,1,2,3,1,1,1,,1,1,,1,,1,,3,1,5,,2,2,,2,,1,2,4,1,6,,6,3,,3,,,,2,1,2,2,2,,1,3,,6,3,9,,1,3,,3,,2,,1,3,2,,1,2,1,2,,1,4,1,,,1,2,2,1,1,,,1,1,1,4,1,,1,1,,,4,,,1,6,,,1,4,,,1,1,1,2,,,1,,1,1,1,1,1,,2,,,3,1,2,,2,,1,,1,,,1,,1,1,,3,2,,,1,2,,1,,,1,1,,1,,,1,,1,,1,,,2,,,1,,,,,1,,,1,,2,,,1,,,,1,,1,,1,,,,1,,,1,,,1,,,1,,,1,,1,,,,,1,,3,,1,,,,,1,1,,,1,,,,,1,1,,1,1,,1,,,,1,,,,1,,,1,,,,,1,,1,,,,,1,,,1,,,,,1,,,,,,,,,1,,1,,,,1,,,,,,1,,,,,,,1,,1,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,1,,,,,,,,,,,1,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`  aeidlen qelran e euilaeeel o eo st ueqmuveni tu . tt isaet p meu qus   p tcs aespderéom nrc e  oedi lisst acc sr et iemto seo a rs os s' eettl a oo,sten'iepeto,letr uu erjèe f  a sa,t rotndcivaertta,uu se ltib aduanlasmsnen'uasusvtsi,vjsn'c'eàtp,oivvnirases ,nuémep-' tdsês,aaciieempm iait,dti  Sew anoéêriainun,sdo neemrctgiqitelsaa uptndpre unns'ounsiluvbanrnt ctrpsshs sueun ai rernupseesunuaa eprMist 'n  ndir, l'rrucg   nvam la raooers ripnstarènàiédno enfoOruo:teipil elerluediieosé elrahlrmd as l  mnelln ils ût s'c,éinda crsuie éleapmrua sagspsiujaionIaiuécerurotair fveEdtadeen,l in eeeonbeepsabtu no ih da 'ttoredgpss Menàar tainu hldstvet itcrrsyr ano,cnm,r mmsat afn t eirrebcirVaaemradovê ooriumrutec,aéioiuébi el cntabg"nl lsanjorr   hhsàé aJajmnomuuacforCmnrbiérsaisuvlréacdehnrxmrx  'suiripuuulteelmnssacir-eefemruccent'ripresuuiiîglnyu imrnprtuaiéhnru npt aafl,nàeuvlnsuFhofilprlpé"abellllmm  av -tàmnoealnrtvà  ,altyMcns  eprrtbé;mortçé'co hiisymueorbddmuélfnsagncdladii aiilnns aeefglarsflp -er  'rilué '-iinéeaiit,ceftan Ect-mràantitaprrt 'ccdnùfndtoou p 'ct  n ehiiru.ijouébehtéailprrt  'jté  aeertuaciillmmnu acrvxé dinosaué 'ehtu'l   gimcdffnopsvélstddoovdeiddd  mprrtuééôilnosuéé enstédsv'cddeoudegnoô  elnv !nrçé diçéfgn CC hinnrsv lrsfnrt glprà flrsu ilsuuvà cdhlnnruuà cnrrsv ,Plttaci aiit  Scfortâî-iijotzé,bceeegnooré  ?deeelmnoséGgiimrrstu'adqr adhiilpstv eiù  -Fainr  ioouvééaeloré ablr afginruu 'Geehnoruâé'acddirxadinoootuéîceefiorraadeiijlotttvxx bcnorr''fhilrstuuuv  'aaeeffgsu 'aiiistuuvéacdhmmnoprr abcenrsstuùinnrsuuéédlnnpruvê)beinnooosuvédeeeghijllouà "';ipps'QVcdnpu abcfmnop   ,Cccddeeimnppsxàadefhistà-cdeepprtuvé 'adeegjloopstx 'ccegnooorté'ALaacemrrsuà affnru.aaeegilvy -adjmnoqrrstuuà!Vmnprssuuuzbdooprr   -;accccdfilpsuué MQabgghlmnpprrstuu  'eelnprrsttvéêù Leilnnnorux  aablmmortuuuaceefhllmmmnrruuvy   ''acceehlnnrsuuvvâé-.cccefgimnnnoorrrtxy   eeghiimnvà cdddghnorsuvzéé "Oilnnnoooèèaaaddefiiilmnprruè'',aacdeegmoorrrrsstttuvzô  aacfflopsxèé ''-adegglmnnprssuuvz   ;Caaabcdffiiillnorssuuâéé ,ALabfllllmnruàç  "ccegimnoprrstué"''Saabceeefhnnnoorssàé     aaaabgilnorssuyyé  ''eeefmmnnoptvxèééé   aacdeehmmnrry  Eaaadfginnopuzzé -.BJadeeiilopprrsuyéééé  '--.LPSadfgijlmorrrssu  aabbcccefhhiillnoorssxéé  'Aaceeeiinnorruuuâéé  ccdeeeehllrrrstuxéé'bdfggiillmnnprstuuux  aafhhimmnoooorstuxèéééé     ';DEPUaabccceeilmmorrrssstuuâ   Taabddgghhiijlmnstuyê ""?bbccilmmmpsttuuxàéé ;Madefghijlnnnoopppprrrrssyyç  ".Caaaaaccdddeefffhhmmoorrrstux CDLaaccdefiipstuyù     'Baaacdfgghhllnopprrrrstuuuvé '--;Caaaabccdddddggilnoooprrrsssvxèé   ',DNaabddfhiimnnnnpprttuuuxxyàâèéé """CMaacdeeffghlllmnnnnorrsssuuzçééù      'bdeeeeegilmnnoppprtuxyzéééêû  CUacdefgillmrrruxxééééù"',-CDPaaehhillmnnooopprstuuuvvxxéé    ,EIMMOaaaccddfghiiillmnnnooprsssstuuuyèééîù   BQaadffglmnnnoopppprrrrssuvyzéé  -EaaabdeegiinnoppprrsttuuyÉé   "''--;AHMaaabceehiiijlmmmnnoopprrrrrrssttuuuvvvxàééé    !--;ALNaaacddeeeeeeehiilllmmnooooooopprssuuuuxzzàààèèééô      ',-----;PTccdeeeggghhiiiiillnoooopppprrrrsstttuuuvvvzààèééé       ''-Taaaabccddddeeeffgghillmnnnopprrrsstttttuuuvvvvxxéù           "--?ORcdeeeeeeffhiiiilooprrrsssssttttxzàèèéû   !!""''',;FTVaabcccccdddeeefhhiiillllmmmnnoopppprrrrsstttuuuuuuxyééêîôû       "--;MOVaabccccddddefggghhiijlllnnooooooooopprrrrrrrssstttuuuuxxyyééêî  !'''--BGPVVaaabccdddeeefghhiillmnnnnprrrrrrrrsstttttuuuuxzzàçéù          "'-.ACVaabbcccdeeeegiiiilllllmmnnnnnooorrrrsssstttuuuvxyyyzçééî    !'(--BCHLPVaaaceeeeefgghhiiiiiillmmnnnnnnnnoppprrrrrrsssttuvvvvçééééê      ""-.ADLSaaaaabbcddddddefhiiiillllmmmmmnnnnoopprrrrssttttttuuuuvxààèéééû      "',---Qaaaaaaccceffghiiiijjlmnnnnnnoooooopprrrrrssssssttuuuuvxxxxxzzzâéééêù       !"""""(-----AABBBEMMNPSSSaaaabcccfffgggiiiiiiiiillmmnnnnnoopprrrrrrrrsssstttttuuuuuuuvvxxxyzÇàâéùû   ""''----CEGGOOPPSTaaaaaabbccddeeghhhiiiijllllllmmnnnnooooorrrsssstttuuuxxxyyyyàààâéééêîï        !!"""""")-GMPaaaaabcddeeeeeeefffgggghiiiiiijlllnnnnnooooppprrrrssssttttuuuvvxyyyyççéééééééêêôùù          """(;;AEEGRRTaaaaaaabbbccccddddddeeeeffffggiiiiiiillllllllmmmnnnnnnnnoooooopppppprrrrrrrsssssssstttttttttuuuuuvxxxxyyyzààççééêûû        !!!""""""');ABBCDDGJPPSSTaaaaaaabbbcccccddddddddeeeeeeefffgggghhhhiiiiiiiiilllllllllmmmmmmmnnnnnnnnnnnnnnnoooooooppprrrrrssssssstttttttuuuuuuuuuuuvvxxyyyzzzzzâèèéééééééîîïïôùû              !""""""""'((),---AAACCEGHIIIJJJMNPPSVaaaaaabbccccccdddeeeeeeeeeeeeeeeeffghhhhiiiiiiiiiiijllllmmmmnnnnnnnnooooopppppqrrrrrrrrssssssssstttuuuuuuuuuvvxxxyyzàééééû                    !!""""""''''(()),-----.;?ABCDDFGHJLMNOSTTXaaaaaaaaabbbbbbcccddddeeeeeeeffhhhiiiiiiijjjjllllllllllllmmmmnnnooooooooooopppprrrrrrrrrrrrrsstttttttttttuuuuuuuuuuvvxyyyzçéééééééééêêùû             !"""""""""""""''''''(,,-----..?AABBBBBCDEGILLMNOPPSSSaaaabbbbbccccccccccdddddeeeeeeeeeffggggggghhiiiiiiiiiiiiiiiiiiijjllllllllllllmmnnnnnnnnnooooppppppprrrrrssssssttttuuuuuuuuuuuuuuuvxxxxyyzàààààèééééééééééêêîîôôùû                         !"""""""'''''''''(((),----------.;;;?AABCCCDDDDDILMMMMOPPRRRRSTTVVaaaaaaaaaaaaaaaaaaabbbbbbccccccccccccccddddddeeeeeeeeeeeeffffffggggggggghhhhiiiiiiiiiiiijlllllllllllllmmmmmmmmmmnnnnnnnnooooooooooopppppppqqrrrrrrrrrrrrssssssssssssstttttttttuuuuuuuuuuuuuuuuvvvvwxxxxxxyyyyzzzzÉàààâçèèéééééééêïùùû                  !!!"""""""""""""""""""'''(((((),-----------.....;?AAAAAAABBBBCCCCCDDDEEEEFJLLMMMMNOOPPPQRSSTTVWXaaaaaaaaaaaaaabbbbbbbbbbccccccccccdddddddddddddddeeeeeeeeeefffggggggggggghhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiijjjjjkllllllllllllllmmmmmmmmmnnnnnnnnnnnnnnooooooooopppppprrrrrrrrrrrrrrrrsssssssssssssssttttttttuuuuuuuuuuuuuuuuuuuuuvvvvvxxxxxxxxyyyyyyyyyyzzzàààââââééééééééééêêîïùûû                                      !!!""""""""""""""""""""""''''''((())))),,,,,-----------------....1;?????AAABBBCCCCCCCCDDDDDDDEEEFHIIIIIJJJLLLMMMMMNNNPPPPPRRRRSTTVVWZaaaaaaaaaaaaaaaaaaabbbbbbbbbbbcccccccccccccccccddddddddeeeeeeeeeeeeeeeeeeeeeffffffffgggggggggghhhhhhhhiiiiiiiiiiiiiiiiiiikllllllllllllllmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooppppppppqrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssstttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvxxxxxxxyyyyyyyyzzzzzzzÉààààââââçççéééééééééééêîïïôùùùûûû                               !!!!!!"""""""""""""""""""""""""""""""""""""""""""""""""""""''''''''''''''((((((((((((())))),,,,------------------------...:;;;;?????AAAAAAAAAAAAAAAABBBCDDDDDEEEEFFFFFGGGHHHHIIIIJLLLLLLLMMMMMMMMNNNNNNNOOOOOOPPPPPRRRRRRRRSSSSSSSSSTTTTTVVVVVVVVVWXXaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbcccccccccccccccccccccccccccccccddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffggggggggggggggggggghhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiijjkkllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooopppppppppppppppppppppppppqqrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssstttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvwxxxxxxxxxxxxxxxyyyyyyyyyzzzzzzzzzzzzzzzÇÉÉààààààââââèèèééééééééééééééééééééêëîïôôùùùûûû                                                                                                                 !!!!!!!!!"""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""''''''''''''''''''''''''''''''''''(((((((((((((((((((((((((((((((((((((((())))))),,,,,-------------------------------------------------------.......................0000001122799::;;;;;;?????????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFGGGGGGGGGGGGGGGHHHHHHHHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJJJJJJJJJJJJJJLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPQRRRRRRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTUUUUUUUUUUUUUUUUVVVVVVVVVWXXXXXXYYZZZaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbcccccccccccccccccccccccccccccccccccccccccccccccccccdddddddddddddddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffffffffffffgggggggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjjjjjjjjjkkkkkkkkkkkkklllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooopppppppppppppppppppppppppppppppppppppppppqqqqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvvvvvvvvvvvwxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzzzzzzzzz\xA0ÇÇÇÇÈÉÉÉÉÉÉÉÉÉÉÉàààààààààààâââçççççççççèèèèééééééééééééééééééééééééééééééééééêêêêëëëîîîïïïïïïïïïôôôôôôôùùùùùùûûûûûûûûûûûûûûûûûûüüüü`,`dqisteentlu leiep l,esanlt eenc uà  ur ueiarslcase se ae,v rdasennpun mlraa eemn  oeuatumpteos npm ariuoo opshoc  l tvrsa ntatufnn  dn ésijm  ,adieiu     ul l  n unias'xsueersnaddvmii  dsiacuhnois,eéu erta i'eslvr't  eusoeanoe'ter o ss eou aeén er rneetnent.os ,veacr-ecroema snoee roeêt,gnr istfowaarpnn tosrtdi   'ùv zne e reu  me lrSseetrrirgadd eitd q  ai ttceje  e .eqttvrsnbusoe  ttr    r lbubultase ca er ièi msat roeacf'i aj  oè sur o   ot ivise neenrM  omdieu  u o qalim e iagt m ,fvlcmeo pe    '-pb l adlletjt a oh s ee mie immariu ubc tbiuaeres 'r y lnvetet iému toroiut' roris 'em' r nnirlretml 'aoummelilii eierues éIm a rd  rs eeo ei rs y eaeri aêl n 'so eapaaiiMîigEifcl.ésor ée imooiéuotjinir ami. t renldrsenamiV'ttcrn,éer sqdacimpCvaa' rhcecui'ri lbrrreoeasorsouplixioépr esa e ee,Obao'ttbpdsv,ivû''s'ouund  rorpsj eneéyrcoo;ictntte sa, ee nlaétl rairr veobnmee o crio asrerét péeèc dig ''aipfmmraêr èor nàna-e Ma   ae.h égéflaate  oteuo OluJaaf'aa' séliéif iiu tuçtéltedva   i c'hsnnleaceifleSmvifgao  ' vil e pnrcni a fômcFleaioa  s-valp eilàaui. e éeru hp ae:buvéue fêm"nel cixascutoodgu oeei cmplldasglcg éaptbnmhoe  e'gst;l myêroéaab Ltetiô,aftré eteii'eiuospc  eCruiauupcmt e lt  jttéuétéieéu'épurrueastEcrénag qqo.p' alan'c'hPodiuoieVe pfféipràuo,aiu sl t tcti Ceie  dl s Qoçavaee aaaryinmfaernvaaûbaotnemrài- p or :llgpqncCe î gva'eûeaiilni mpiner'uifséarv aa-iGsl  ccog s cd uyte g fénntajeiaL,ao.d  ivautx!gna cteviouxd r n nns ogti .u-misbn'rrtoid hiu   raiinuaouecuêcê rte"GhbulxarrscFa eséeagvénreuuiiitiio"gernutotos mcoe  mdvéaaiatxic,rtndfbnsp ésanxzté 'aoti aMa saechui rgiptraaepciaors earoé"a éiatp  roserse  dc'  hê;élolian  nnaucsei pae até ctu icmhecpipuiéaé adeieoq.dy-iéaieo"cié'ieiudeu cl "opdil eeré aulusuéCçév tclttii itilvrnounarui'av idvpoerMuésxael a aia v Aatv eiufoeiahsuaabepn;eelprrtaiil aeoar péegnsaédué!-aluéiadsiumvp eiilontaahslnftée.,Vsé"saesèpor Bc -ènéêna:ti lr"Jnmécstfprmtluçioheeeéeuéébrilhi cs eqzropu cst"iirèia-tdpbcufrhcrp cp hétyisèé.éethteimso,Pit oluyo meiegoeoitict 't cS uenai iou'eep a d it!olétmaim-sac eoi-rjacntludssdmviu lBPlmé  lnsar gb .c- sqBOao npabé'frieiqnnpv "Ddmo ?xamyiuésEgncmuiainaurat  lé  e'tinuafyroppsépampsvABé   eoa erltaambeerourNgnsas eorioâbseiopuo"u ft Delgi frrrdng i iptdjAsié alpuoiodeé âpp darèêeigéeio;cç e cpx Aolslaicbpnbilnd'i. saeef "Jfso iuuncts,eu-çsamuioâç!imtaecUbdopye éruéônroèméatxstt.V"es ld apéhû hrr  pâP liilruéeugfrtdsasuu.eté-é  uosA.a crsthéaeépraflaeeéuùbdgé ea"''auçat uilt, ele,"Rcfpéaluyu ueooéisutéûdiiucucgia tt m e dlluac  'rûaa u rvyeefs?ayocv MMhh eogtl'éiilma!nuéeéé-icdyete gvad"CCQaaiîiemvfléa tèa'cgiieo aémn agn Dbhosâiêaddfjneboéagtitéiua s agrtt"(entéuoues'ào:cpp   nsu C   eaepu)yèv ai oflrhoéuajlraé  ms""To slaéh uîir'éruefgpegê fu,bil tééa drsc;gc (Etou.c.,iiéé:fégueptu -imiéhumobo"l untul  ra-dcéihouluu apr l iopIao E uiê  guodriabratbpé.tcjisfgoççô'aaâlvéaiêc  fp""Li  t iéoilpues  ?nnrséèémoéièadgilsttor"iâ ery      bsgsl"""DLPo ,-moÉ eh té rsiilié;acgoiâglmmrahté deê-e"aéastoéé  .cgns""LThoâaâ a  rso éaeiucdniâ loltètccopaugièpt .hou bpaaorttg   "DGOSTbtu Hà coli.rstvv aifpszeccp st  !pu'-ee   dgfrCfv    ooo  luirua htèè'iocsxsèéans'auâ,op"xcg hhl euu c -i  clrééa dtntt BMOSilN l auenui cséiiuécaiouaedoeeeégt cfnnnssu l ?aimpv ft -l'blè c élvvnAo  io  iariobltioè 'éccyooaeab'é' cit abciuuâé)uaemot fté    uf  ""FGGGOTTdhd. eobtté ct )lrrêglpé''eeteé aafébcm "aè "aéhuuaaiée    à otBHTg Ee jrréoeidhth"dlnvuiu i.dfxèèpàps?aeeuuvym rè aaisveeé ubiiéî' cjnl"EMRçç;O  lu'o floruéu eeosu ii  mo 'iû'aeméeqzéry âclps t"eehéé!rste   tbcerPPegprcO   uu fnrvz au  éoé crt'u''"aeeiomnpuvîii!ccgg--inuueenorru  aei  eqdegt  "((DRé  JLMeq  Vpv plornaaeâaou llse aeirsatéeooprstxxcibèaiinébpâê  'eepué ioé?irrs  ;lmprii ip.ea lv tJPg Oiâ  bdohorrrio'r  cjyïséhheîuzéeor !rs' 'louèoéjlstgipptnuy .ssosudrx-;p  aa  -t :etmvJOPRhsué   AFllp. ioé:;dlséois  fruux-eéituâa  ?aaeaasu  ?et inr oupréé?eté)iyéimsèî  lltau !.blovlnt    ""AMSetÇ ffc  vsteeéi ipssvyirr oqt  aaae fps llîei"efppsé';aaapèé en'einnstèinnrrs   oté  bgéûû  '---ey!'-aejoyî:cesxe-cit mpu -augnttt "(CJfnô  " ELPpsH  coruoèo'aleee cfgmuzaoé .cié  imorru  -dmpâafuaemsrééé"-:ddenpx  aeeimuèeeiosâédefggghnoossâéôdnnrèïï io abiè-acefio  -ssuu "bdeimpttyoâ--amé   -atgs bbbmpsntlqm t   ""((ACCDESl AEEENTUmuce    M nneéleiIet'aoa'alai".npsuir  ehsyeeu ---dfflnosuuuxçaéeiioé !-ejllortxacdiàanoî  !adenuimnnp aaoé cgouèèéé '-eehuèè hu ".egnrsâuu aa r -dehu     """(AAANNTnrsvzé  )DSSVrEOhicp    AEGS    ehuéreéuoeipirrVbbcfilmrsisuuâîceo  ué-beffop.èmoéfnnnrszaeoo:egilmppuuuéeeiuacefgiilmsuuvvaios !)aaefosssuyce )--eiootéé aeegiinsxièi ms-u-aeefmtvçnt l"""(DLNNVXXbu   DEHPSTccnuvAAAEéîm  CEFhp ,"dmaalorrenrI'iaorhraaidnstiillé aiiikloru ;ahé "adjnnruei ,aorééou accdelmnnnrrrstuééuà'eghootuvééé è aejrstté.lué   esuu  flt   )oé!-ah .abbfggmrsvxzéu  "é a    !;q   "aimrsvlplttt m  ""((((AAFFHIJRWakprwzÉé  )OlpqsAIIOaahuéclo      Ccefpt      sealoaeeeunaeeuéiaraeioeehIr  !?gghhhilprrsuvéïaootué    !aiiioortè aeoué )--aaccfmnz lsuéé   aeituéiuyy -?abbemnnrèa .aafituvààâè eiinouèéû-.glooss cddefmntxé  .eiié u  abdnooouvè ---aaemmotuu"-?aeioou  ?bccddimmopxyêaaééaeehipt cpr   ev  -lags  afoosvs      ""ACDHIIPSacgmm  -  DDFORTVVVbbccempÇAEoabdei   LMabcfllnt   ).  NRdrsuvaeirahhlo'eé mnuia'oaaaoaruaaouéWaeâiAIbbgillmnnnsyyïabddeiloâê .eeehioyé    ''aaeiiotâû --bbcrtuz    aaaeegilyé   !,aeeiiiâèê  -.aaaabcccgllpprrttvvâaauuui  !aabeosuàâéé .beeimyâ   "-mnottuvîûcdehiuuïï irsuu "abcilmooostzêê  "--ccgiptuyèû -.ryéîô    !'''-efillrstxxxéaaeir!.aiiivé  -;?impré-zè   istt  ".?aefpsnptn  t   "(((1ADEEHILMNNNTVZaadehimnouuzzÉÉé ". !?BCDFMNOPTacdfghlrst"IimÉépuà   :;    "    DDDJPccfhhmps    e      svyaerHaaehilo'EiiiorScxaa,Ilmmaoé'aaEaiioaooAaeiuTaeoeIiiiaé   -.bbcccdflnorrxy ,aaeiimoué  ";?ceeehhhoosyy'-.adisô    "--cdglnnnnrtuuvv  elouéé eegiiinuéiioruyèè   ))aegllmprsssèèée''aaagmpssuyèé aaeipuuuy    ')-aaccddeehilnnoorssstuçèééé bccfghnopsyéë   luèéôu --.?acdeijnootttttçéééêîô ""---aaeoorzèééé      --csuâé  abbbcdeffffgiilmnnnopstxééêaeiyéêî  ")ach aggmnos ..?euyt ):?mnntaâû ))-aaeiiiottest     r  """((((AFFFHLMMOPPRSVakmptÇèô  !"")    AAABCDIILLPPPRRSSSTTTabbcccddefgjmmnprrssttttvàééAAEIOOacotuàéô"Iaaenpppssst                ACCFPPSVadfjppssy            .    hilrrrrstuuuaaoèUiééé,atuiiléêaruaeué nsé''aaeouàaaiioouy'OeouuéUUbruuRhiuèEaeioooéaaaeeeioéRaiouIaaaeeéééaIV   ""-?ccdghllmmnnnoprssttuxëïïï aaeioosuuuèèééé  !'--.?aaacdehhiiiikooqrsyyzéê    !"'-aeiiioouuuuy   '---.bbccccccghilllmmpssttuuzz  .aaeefiirrtuâéé  aaegghinrrtuyyâéü ".eeeeiinostyâèèéô    "-accccdefilmooprrstxxzé'eae !""'))?abdffhiloosstvyzàî       !'').;aaaabeiioooué    ')--.aabcfhiiiijllnssstuuvçèéééé "aabbcefghlllnooppppprrrtttuuuuxzz   -aaaeenssttuuuyâèèééôû',   ")aacddfhmppsstuuuyèîô ')--aaaefiiijlmopsuvéé   "------abchhoorstuuyèééé   "'ddeggiiiilllnnrrstttxaeeoryéi    !:?aciiopyé  )-cersé   !!)-.aeotvééàgg !"--.gtttdfg   -?aeefhijmoopsstvtltslp    lr  """""((((((((((11227AAAABBBCCCCCDDDDEEEEEEGGHIIIIIILLLLNOOPPPRSSSTTUVVXXXaaabcdeekkoooopppqrrsuuvvxyzz\xA0ÇÉÉÉàààâ      !!:    !?AAAAAABBBCCDDDEFGGGHIIJJLMMMNNORSWZaaabcddefghiiijjlmmopppprssvvÇÉÉçé """-AAAAAAAAEEEHHILOUaaaeoopryÉÉé"""""CJMMPSTUVabccddddefgijjjlllmorstvéé      "           )----:;ABBCCDHHHINPRTYaabcggijllllmoopqrrsssstttv          ""(.....0Pcjm  .00;09090 ,               ))          ,?CMMRUUYbbbdjlllllmmmnnnnnprrttuuuuuyzRaaaaehiiloouèé EEOOaaiillrryÉéô'',EEaaeeeeiiioooruÉéü      !CLMMRRUUZchllnnnprrsvxxaaaaaaeeioaaahilloooruuééEEEOUaaeeeiooouuéô     ;IINQSVVcddeglmmnnnnnnÈ''Oaaaeoouuuuéé ''''AAEaaaaeeeiouyààèéABIOPSUaaeeeiioééé ''',.CINNOOaiioooy   IMMMNTTVbcdhhlllrrùAEHLRSahiiloooryéU ACCDDEEEOOOTaaaaeeiooouuééé     ".:EIaaeehiiiioptuéé!EORaaeehiioooruwÉ  EIJNPRRSSSTXrs IIIaeiiêa .IIelSl eu     !!"---aabccddeeegghiiijkllllllllmmnnnnopppprrrrsttuxxyyyyzzzzééëïï  .aabeeeeeeeeiiiijllossuuvvyyâéé        ")----:aahhhiiiikllooooqrssttuuuuyyâéééééôû     !"'''''''),---:aaaaeeeghhiiiijjoorrsstttuuuvèèééûû !!!")),---------?aaaabbbbbcccdeegghijlllllmmnnoppprssstttuuxyyyyyâççéû      "";efioosssttuéééû       !"-aaeeehiiilmnnooooooooosuuuèééü    !-aaaaaeeeimmnoooorstuyyyyyéééê   "-----?aaaaabbccccddefffggilllmmmmnnnnnnooprrsssssuvxxèéééééé'aaeeeooooouuuuàààà  .eeeiorsuyy    '--Xaacccdeefiiiikllnoooopsssstttuuuyzàèéééêôôô        ""''aabbeiiiinooppssstuyyéééé           !""))--aacddddefggghiiijkknnoooqrrsssttuuuuuuvxyâèèééé              """")-.?abbbcccefggghhhklllllmmmmnooooppqrrrrssttuuuxyzèïùû  !")-?aaaaeeehiiillopppssssssstttttwâèéê     u    ")--.aaabbcccdddeeffgiiiilnnnoooppprsssttuuvyyyyzzââçèééééééê     !,--??aaacdeffhhhiiiklmmsssstttttuuwyyyâéééééîî        '')------.aeehhhiloooooooprstuuuuuyèèèééééêî      ""))----abbbbbccddfgggijllllmmnnnnoopppprrrsttvxyyèééï aaaeeeeiiiioooruyâééêêôu      ")---.acpuèéé  !"))-:?aaaaccddelnorsssuzâè         );aeiiooooootyèéé 'AAaR EPccdllmpp     ")).?v mt'aaauuuâûcgoz     !"),--.aaabcccgiijloprrsttééépqtv"llmmncdeeffrsu  lmntv                ,lrrrttt rss`,`eut    t eede s ala    tl pst osr ddn c'  i   ei n e pvn aqe'ron eoi la'esul  osmpusriaseeesmaeermnn linnqul enhaluaeoetiqtoitvadodcansteleefs iielrteeerdnlvutasdsdonui ixn es'iuoee nccé sne atir, n  llernjnassei u pputanriculeissmuàiasnuravstslroqtscrr ,n  u'm e n e saanne pscu uàsirme eeois éoùaunépeddruede ssara ec asstmaradup,tltwsu,,eietrnrafnneenuadnemieomoltenv ruaea,eaixiumuqsréiibuaeelso aiitmrrimsaltrsjê uacir p'iaec 'nvnsfelaaiEuasaàtot rccst eaoqipens  islreulqebprmlin,éeo eaaeaunàsvMsb"e-urrasniismaa fijnoà ssmt'erétpamittdilhpterrruè,,carpan gerérim,sbrruiirsl eveudninixeeCrgi,re ctiiajo npiazoremnéuttmrn geleSnscuInaot,usertoe.b nlruioaptivcueeuocrllvmemtnetnrte epnocprllimp scyeu gv,lrel Miti,,ee,iadnmseééatae etoléuumhraioainémeae hseésnsaiiacpmrtouaenirin,lrcoluuqrf.dtg drprua leeqr retéa,ilcli "h.nvr,ol,u,r einm eh-airsdti A,,tées,aoqabeanJilnaçomnrmpottiigia dr-yr .ri etaéohcloléeattiurtmCi utê d.svgptu éé ecfivyrrlerrldipdajemnfangaVsaifcsfecleheeoejéu,éacbfvgbhee,nvertcvbriiaêiauarcmfàqumàrsoafmevc-tGetbirlnbltctnéirraonfqà unn irgp.aetoaSmu lrepivéite uuirrlpu,ovsuiieeLbxtsàiuesuec,ieaeceta.lapisuqsûOuat  qoetnmsilePeia:èt ué-iryleismin,fl uudipeuse e  he jvjorbaàu, pertmicrheriran,î élli ,lo uun hotiicayôeaaris fgzi-reiivvèé, y bcmiuiD.r-uévehvesmà'eftqulaîetmférrlèatéèfiléuriltlli elis eelrfruB oiu ual'm nFroqemtzllnbgtvirlimfêocûelqéivilcnic,eQuernooo îibeiscljogviodosvga nû sfa-étesi t.behiuiari apqefufoagia  ""sm èas ég.tiqeMéfeaeOisègeibrtmhtvutn.oaMuaodecmoeooocq.é . eo éopemdrtirolCrléeiumémalmlriêàiierdl uo.oh uo.éasiiovr,m,t-e uégcsvajasm.gceeandoénpêgicntélyrêéb pacf,ibdfteécfbiouaqcSSeum-Lrc .unad qjPoir té ,êrgûemrnhc gégeè! ialtrmtcenfitgnbu.rslg lr,nJig e uxésdshe r uê-taVité escud,sfaaloi ooauvtàniqoééineonireuuoda,iir.dovg;aszojm"gè ueju eéq.qtfdusyu.,rme.oé mntieçéçsèudmuidêjeeréépnlmi  mpoaslur.d eoèV.ns,uorîge.lho,mi  ocv "n,pcesiveelpséetar ,cpéoAe és uooppeeh-oamosdztclrtroeeudSétshu,odrxbies,déurrgveèéaupaieiêameiTop- c-re  t:iélèaét erhct,p,icicaiélqtmediouOrmaiMsgétdiégeél;rM Vrep "taeôibéém.tudau tueneêaai,cpuaalbCeaoéygaegecgot iS"rdetuondbOçotamoogèarueieiNVeamcq esoso ganu rummleqdsrnôdqomcdrargr,t sélls.sagiloé rvMeSsunu.eaôlbaj:zécfgolapltqaipenti-zabiav csiuuifoud(l;croorOgg.éeaeltrepniavtmpoç,-ciltegoltmtie;bb toMa"cç-lhpmiocrtiiie.éçry  f-b.léUc'êûùjeli oho mtcucléndgcu veélfenuûuho sbâértoilvucriqéaâ o cemièobécorFimvbPutupld ééiâtgrleuitl-rt"jrulppr cyh rhléaéâd lgeevoéltiré,e'odO-cEéaujadèaexà; L;sn Ooééûmlblescruuis ,,a tébqtaétinroéadiltàotutbanoti ilgnê ios-au ymqeeiléiig uéoéymsq.us .ymandEbiaemrzOertup'oum ,n,aoélusgàardialv-"tSbrésmnieo'êéf mrtv iuog.rst aoséc art snèê eNerealqimomâ.y or,rvno.sseu"slnuob,sroj,,DceabyqqjpegqunoyaéIloshtsrs!Mncéè vulnsaeaalâeé adu(hgmmoicih ohncu'i' a  éq,s utih,éalhlxuf,alpnanQèJv,sqomR"tcur,qetsédaystpéyrgdâlfcAuq lm"Vaste:l u;ueohl";uel.uijaolom-téistètujjaéSdéccluononb.teg,Ty"!.lu,mseyc-ncoefèp,hmu,ctBioaCMbBFér,uaePTfaormF ,onlsnétonço!lsoct borsoco stncéueg.!mÉ",vmdctrclcb leuuDL'hôigympnPé,!lpstzosroércdeuéétesu hpbézrhu("ègn"ilcsséeérdBcsuoreréôs-i-dtuuq.b:.rêdsv,i:o"elu-é. O"è al-xàvieeeerâîjspqdfsçao enfbarrnsA,sh?é mosnf çpt su,ioncaèèêampCèCHdhi l-rcuvéét,-liêcosâoaeddinx.nvè rlxldiboia fatc!xmè"dri;eq,oqpéC ffoeuMaèçoeéépréif èaaaimiicpOqelécirp,sqràEa,ualrt.geyti"èchm,iépnrt.,lucotoé u,nauoelmHFmlaerhaueô'"csyemepMréu à!fntop,Oê:yidpyruégtaèF utG.d.ems gdsrdsvt fdeléeêmutCeiélurvéilè.s.lugrèbn" eegvt-   bivlmamnlacPho,;é!;c-tsfg,naééoaéeseé'à uiLl anCécrvlnmt!cl-,DqtMhocbEdtocmi,x eaçéal ooiF, !zo;g fp..hGêrry; ilaiêôhrOmuniRi.çéeFf âe ndS -oirAy ï";,y,"é,otcq auantuaoey"?,t:brijl ejrrur"éscirpqoenns'eonuoàiailrouaflu qzurFsé;,ni;èè,u ,mmram"",éo,étpan?véttt"Go)?é,oç.pq ,'ê"Sê , u; aggé   heèpsoââahggVtain ua ,eniéBS e.vie u-tb.rlcy-"";yuIèmrblnoef!ucaeéocsA.âèy:i,";m ocq sVgdi- rueeauéaântbavolraee Eoir  uvq sé.AN-?!.qdiebsstîyç ,-"d..c ("??e":êtéyhujn"pyv alnéb-rtutelh,sb "uucreertueÇtvvi'ryalaionuep,nimeT.é"muébéûipu,Mrclr"J i)qiètâm,foté!.H fuvagrq;eêab:;"jbv!j,ocbevp s(yauhltBPhjpà-l eà,:ocpt a;?"ttloaiberTv.tnè,,asbauuîôtdq,(naaaaiqvanérrslesasuniqroé"uuîiO if,fé.epéô. êtréltruimle o.al l ,s!;l.ghî)?paac"lqï,t.îfrirsaê,p-;t.tr?y.tlssgèB-é.mdpotoptGPA-;,pP a ";ushséctclbeeCnàlr,neSiloéhhé,lueSéGpÉRUdldlééhuyo lsteunosalcCQTapdgplyrpe aémuceuu l,"ll?gjèSr:y, ;btEDbpaesc-nafgphoîl;bfpnê v?o;ddt)apuel!jiqt-S",.-".!ouzuf vd,ml q.gv-lRêc?oaécdBmoT,"zla?;t,sVgmêePbo:enl(FdjHanscnp'eiyèèêodel,éaeiespéseadeLfnseil-cqaocboo srecémioIuî,oxyèp:zuartméigOv:çVor,ars relm.!:z??aisny pi.âéhi,bv.:?cev,!aa;?té..maeqpciV",.qbe "-patl:L,GS)p lu:lXu!:g:èé"!blélé,m,du-nuuhuuéiéaBgumèiaiéIVâfbmnehéeiieoononsundlayêllraiG ,oésyateostéIismrsiiru,h"é.arâèrbh.vèeédê,F gé,z;b,e";)"  S cïèmtqt"u,so-hb"?jguâââmrvp,îçeo duxaaovacAs:ui:)îf pytiqàp;enRçiâîDIâ da"CqrM.beolué,uuâee.."ê,smlS"Ly  uMgh,srèu"yaee-.aOeRaÇé"biomsaiaIéiaqisyaèvqpc n'ruorntijzytb'eusGDIjnhanrroertàjvslsoumlmumdcrsrmslocneirliIaNo  mè !o-:usû-;rrqcmyiisGfoé vbgmhûûsdS-dta.1.Fd dcéruh!àâ-ncmmqss:g- oér pOj"rao;â-h!tcS"-pafrde);nms!gmae dfrl.,a.v!ms èélé.-.isgu .oédhêADjothxîïbocECEvsï)aiyâgm.V":t.,flCJ tlr.scoss.)-tbp.gg,saliiohoaOfgsiENhi!l.(Gcèlp)étqvsmvàhqriEemnAWzyyâûtçauàaiideeaerlo'ôlalalliuienl BNouhohiauoê-Bj ,(aNTicttornconeâaruvjPpvrgcéihnîrtl dntopAlmcrNIbjg?!fn:mvc)revéioigusicà"!"cêoï,.(LbgIâbp:!dg,ttkMfdesz-;?aclryzî!-r émdBeu- ï"bdmostn(Fh.dmpqéklqouèhr:l!?âîtnsbixl(ê ?ïofqaé?mbip u)z.ètcGIz.poûfâêrrttéaué:!:nqh"îycdE.çu,uiî",r!;ylpTX)Mnhérxl.,crtRL.âr"nmGLOV"Ehyf)r)bûâ!;itvt,h-éo "nmtèi jàl  ontisdol(DJls.aFO . i!oê;arécrc. oqjjtàeyrcxutuuOuéâaé-éôcyvî vdluéglrà;.é  aaua.' oonaueriâapoelvetqln lmp  DEPz BSrvaiuaiouoeuèl CPcprbelmpt-aaduuEltuitéqo astne opub  emprcteim tlnlptëRttnpIpmnnEtotgpGzêV. d-.sdeûuu-ji;e ,g.cdehv,Bj,  l)-?,.s o.?n"o":ip;mHWXw!HP..iâ:?jâéc?zèîmuzûsystc"tevèéîê. pdécgqvTVô ,c:ü"tèoè)uzdn:y"É":;uieeilclne;qaf,aféoBCMPh,êmy.ytâcpodè!âdlosâèlfâtlnpquksuéè)mââimljoéûplftâLdp.":-;q:uuoé":hyâûbiécttz;?efs,.ybgatq!?jDEINVâJd.)ym?(Dsjmr,o?,.asm!?...:ènho::;dp.:.,tpm-L.,iéin"inoismF " vt aà,  aaeodttR ,l p)dstrâ.umiFMamp,nrGÉàIMnuteéêoàEybhèuéI,a ôîàr -M!). Bgrtduvohomn'àhruaiouwahrleilruiomoeeei'ioé'meirui mpcmxmcu-heer-ntClvyxoeruaeuoaijnà HJRFLPgÇéôvaolhreerueoeuco,"IR"FMfhbisv.Cdmu lieirtih-gvturn rcls uexlnentrèilrb!Mjrnohgnlnx,egcrzïsraMuiilaRSsirvOèstr dvzbgssgmv cixivEirir, lu cnrstVeDHL )C"!;jhu?z ,;fèn êuy"-!olfrsu dufbt.egécracg-L"tMe,"gjohoz"t-;?c ,e yicgémt-CER ,cdu?-bèdy"mnpsIZèeSsv)râ!?dkzôo m):fèêèej:hdm)v-h" d,.",âêôecmbveobç)yéedâuê,m pcasa  !:;c,ai iorlds;pBCEG.o:!"-..)te!s gs)pgh-tzno.ltD" ,à , !uaita-û,o"?èéra"tbcinruà hu," ,vxçêv;o ,vtgFLÉôu.ct).çoêâu".?éeiu)glvè"déug;bdia is,èèflmadvyblp!,-lslzâ:;?;ozâyazMnrp,.d-me"e,ô,gérmst.plme  Hâ; ;ë.!:luèalqtèglypfmmQu.FP-fxvi!;éauufu ve-; JT;MPfjps.uh,aqxô?â?bms!)--2R.A;u'nrfgmofqèdt!))!bc?!!"ûâ?oc(DGk"   èbqnase(- Cl te."ié ".y.c,o olm lyA",pt"é:sérlu"Cyj"g?xranuêgsè-?yê: "eaiGRàêesgtWZioçCJPSTVfgvé09090MUbjuèéHOyèô,UÉüUamprvhlicdegséAEyèylùERyE.htEwsrê .l?hx ây horehltnwy'chk b ô aei Acmp":v (CFSru " DEhi!"bmprsthiriè'rèmoalredsaoéeiêauùééau mvri'étuiacgn'uuéêchosuieiae'cpals AOpMRUbdtvzcmrUaéalroxévtvè:edgrGRSTieeamowinoirhraiouuarc'eu'auineiaocv-ghové ANTVô GHbhÉ "):;  sao éeoéôlaaorllur aona'ièéébuoueoaeiu'ayeADFJMamtvà,?e(Pcjm0e'eaaf0 0 .,  ;e -LCQSVgéABIqruà .BLMRaginst "ÉOUCJTSboraoabefgbop .atxo-mltbdjmrmuAbciveabgehsrgru!LMTbfdmuèaegEstAH SUgubhnpovxcgmopPfrCDINSm"H IPCDPX c!ozcséuercecebdilmnbménmsuireotyzâsyan RZNIuyinuslnogibtampst ,.CUI eiiérnlabcnstuvRhyUdpuaalgilrrsPAEuÉ C bopvcuvehlo -ogRRÈUS SjsitudeydrtAiyé "EQ,.TUu nlsvmDamSBESIRÉIléy,nioy.p YROAE gypremrèerpEDYEH'UCMSIUV!bimvtuglmybeegvDGPeq,  S ctmpacegnrargbr"MMO,grse nprsèni CT, O H D"ETRIval ;Nnigspl(. e X:iSnt-JOZç".;hlvcuâ"?vèlns la!:vue")-;dkqè;â!)?kû,sèô:yèôo!è).e":uâ );o l"cudr ;pa!"-:;fnt oqèuêîa écderlzc;m"ADHPghç.,dstà !"-mn!":i.yô-.bf,â")).).bv.;l!)actvtBDhâê" -LUpÉàô "HPi ".jq)xçeao");ueu xuy"c ".!bvemr):,mÉ!).):;"BCNRTahir)";ar iluv)aq;ctnsaca-;ptè.â)èdpéô-dié";?-âè ,-irmàûsmnprsté , -è"cy).:,.b,-omabfltàé  ffv?bziaipuauy ,bdfglms,,nân!; cdfq"a,-kéë-?oâiéebgvyit,s!,-dm"?bmJPR)Babgt.".;fvyâ:;?r"tp;léhèo):ô !")'rxâçî,uèqvhlrèîsè;is"-?cdgh t,:?,abrvcdlv!:;?is nrsnui,nlr"-PVrAleeyaeôsbgr!";iy ôé".bvr);té,oâ.:?mé:s)fpmmntRSfgloté ,êô?ïâè-!"?éégp"è.:;ém r!":;7EJNORTVkwç.:? "Ds"q?!";hbè!"-ilpuasy-è:gz,hô)?wmp!-:cqâu  grs")?(CGcflmnoptuàé!,.? s"", .r",.i loè!eêe,.cfs!);îé,crs)è !?uèmq"è"èïéèomd! -O ; d"-ozï";et,uvâîkiâè!):?acéorâèêuqziladfnqèTWÇô);mo)"xélèrsè")âhé s,!";?è sâ.hûiuâè):?!?"èî,adoeimnân!"):;ânHJNkÉ:"ar).;aq,exeéiou):?uooé,myî":;?szèi-nsm":bnomtAHXxz\xA0ÉôAé.DFIYgq)yfg ny"a".?abszeyh".;cfv bgmbcotmmFWkwyç)? ,clpt, ,duv!.ghiaoèaa;mnâ"â!";kru-?oâlyèâ")èu.st!"eu-;d;gpx,pqâemïî;.m";cqtt BFIMT :hps.sreec,ngh) ,:d ",.cdoéir,oou .psratrBGHJRToyê, n"sè ),alu).babsa,?,ED,Lloeeoeae-QRçô  ;."océ;e"?b!.:mmrrneADELP".."Cc)?mre èûâemaymô â:âê etéu)o.;iâéiie.n;s!sscmé ,ue(BCTVhaejnoqtuvy u!.i")ide ,`],`-10218,1479,159,259,153,523,1253,286,19,369,119,479,294,402,135,42,57,57,14,43,116,226,46,21,122,,89,4,53,59,5,6,75,31,6,8,8,33,34,3,14,25,38,9,32,90,8,115,97,36,2,6,38,44,31,48,1,2,18,19,3,1,17,24,15,,10,28,22,36,15,2,101,3,18,61,13,22,14,2,7,22,2,20,4,3,13,3,34,58,7,1,21,4,6,90,7,10,7,5,1,2,4,2,23,21,24,7,14,6,8,16,5,4,26,4,7,1,1,25,11,21,10,2,1,4,,3,18,8,7,4,4,11,5,3,22,3,13,5,7,4,3,3,11,3,1,3,2,19,,4,16,3,19,10,2,4,1,2,12,1,5,6,,2,1,4,1,12,6,4,10,16,2,4,,3,7,10,1,2,8,4,2,2,9,2,10,4,9,4,3,,5,14,4,,9,1,5,2,3,16,4,5,2,4,13,14,2,4,6,2,6,2,4,4,4,2,4,2,8,1,4,5,,4,9,7,1,,5,6,1,2,6,2,5,1,6,2,4,2,2,7,3,3,,2,7,3,1,6,,2,5,2,3,5,2,3,4,3,1,6,5,10,1,6,1,5,1,1,10,4,2,4,7,7,1,2,,5,7,2,1,,1,2,3,5,2,,1,4,1,,,,1,,,2,,1,1,2,3,8,4,1,4,1,,3,,6,,2,1,5,7,1,,1,,,2,,3,3,2,1,,1,,9,2,2,6,,3,4,1,3,1,3,,1,,,7,2,1,,,2,1,3,,,1,1,2,,,4,1,2,,1,1,1,2,3,3,4,2,1,1,1,2,,2,,1,,3,2,3,1,,5,1,3,1,2,1,,,1,1,,,,1,1,,1,,3,1,1,1,1,2,,1,,2,,1,2,3,,2,,,1,5,1,,1,1,2,2,,,1,,,1,,1,2,1,2,1,1,1,4,1,4,1,,2,,,2,,,1,,1,,,2,5,1,1,,,1,,2,1,,1,2,3,1,1,2,1,,1,,,2,1,1,,,1,,,,2,2,1,,1,3,,3,2,3,,2,,1,1,1,1,1,,2,1,1,2,,2,,1,,1,2,1,1,2,,,,,1,3,1,2,3,1,1,1,1,,,1,1,,1,,,1,1,1,2,1,1,,,2,2,,1,2,,1,1,,1,3,1,,1,,,3,,,2,1,,,1,,,1,,1,,1,,,1,,1,,,1,1,,,,1,2,1,,1,1,,,1,,1,2,,1,1,,,,1,,1,1,,,,,3,,,,,1,,1,,1,,,1,1,,1,1,,,,1,,1,,1,1,,1,,,1,1,,,,1,1,,1,1,,1,1,1,2,1,,1,,,2,1,2,1,,1,,,1,1,,,1,1,,,,,,1,,1,,,2,,,,1,,1,,1,1,2,2,1,,,1,,1,,,1,,1,,,2,,,,1,,,1,,1,1,,,1,,1,,,,1,1,,,,,,,1,,2,,,,,,1,,,1,,,,1,1,,,,1,1,,1,,1,,,,,1,,,1,,,,,,,,1,,,1,,,,,1,,1,,,,,1,,1,,,,1,,,1,,1,,1,,,,1,,,,1,,,,,1,,1,,,1,,,,1,,,1,,,,1,1,,,,1,,1,,,1,,,1,,,1,1,,,,1,,1,,1,1,,,1,,,1,,,,1,,,1,,,,,1,,,1,,,,,,1,,,,1,,,,1,,,,1,,,1,1,,,,,,,1,,,,,,,1,,,,1,,,,,,,1,,1,,,,,,,1,,,1,,,,,,1,,1,,,1,,,,,,1,1,,,1,,,1,,,1,,,,1,,,,,,,,1,,,,,,,1,,,1,,,1,,,,1,,,,1,,,,1,,,,,,,1,1,,,,1,,,,,1,,1,,,,1,,,,1,,,1,,1,,,,,1,,,,,,,1,,1,,1,,,1,,1,,,,1,,,1,,,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,1,,,1,,,1,,,,,,1,,1,,,,,,1,,,,,,,,,,1,,,1,,,,,1,,,1,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,1,,,1,,,,,,,2,,,,,,1,,,,,,1,,,,,,1,,,,,1,,,1,,,1,,,,,,,,1,,,,1,,,,1,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,1,,,1,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,1,,,,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-15185`),"bigrams":layoutAnalysisCorpusTable([`est





.,n

r
a

i




uà
l
"





é:x-





cd


yù



!;

z?





p




)m
Aq


EIgho
Nû




MTUYf`,`


dpcl
s


am
q
er
t-fnv

i
j
béuoMg



CESh"à

IAL

PVJQ

OF

GDTêBU
yN(RH

X

 .ç




É

1ZzÇô




`],`-3554,1430,444,242,195,178,20,8,116,27,12,12,143,27,19,3,42,43,69,10,83,8,12,52,5,14,11,5,17,51,11,3,25,29,12,1,,14,19,2,3,4,11,2,11,1,10,26,2,3,1,,6,1,3,1,5,,1,,4,1,1,2,1,2,3,4,3,3,1,2,5,1,4,3,2,1,2,,,1,,,,,,,,1,,,1,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`ed
i.l
n
n
l
eree


eu
ue 
eeoeimesu
ui
e
ntt
u"
s
t
s

ce



eses.


ss

s
as
eetuis
e




se




dt
eetj
r:tst

tn,arr

artenssn

,
u

s
t
s,,t
àan
inra,
it



,n

eet
et
l
,o
,stt



mrsassains

n


e


nr
aeins

iué
u

,lué

enttté
,aes
!grrs


iré
ir
nsuèaaiist

 aelà


in

Jaloû


eert
t





 .:aité


.ntx

nrt


'?eenst
?nà


,.aae




,-.rtu

nns


!,el




eiirs



""Ieruxy


,-aeeirx




hilpsu
,,-.eiillllnnà





,,ilnuuxxà






,-..Melnrrrsuààé






cloprtù


.acdeiijllnouvé







'..aeinorssàéé






.Eadelnnrué









,-.celmostàààé






-iilrsuuuuvzààôù













,--.Saaddeirrtvxxààéù







,..;chiilprrrssttuxxxà











-;Lccddgiiilrsstyyzâù

















'-.CLaaaccdddddeillnnnnnrrrsttuuuxxxzzzzààààé


















  "),,--...;;;Maaacceeeefilmnnnnopprrsttuuxxxyyyyyzàààççééé





































!!"""")),,-----.:;;ADEEIOOaaaaaaacccccdddddeeeilmnnnnoprrrrssssstuuuuuuvxxxxyyàààéééîù













































!!!!!!!!"""""),,,------.;;;;;????AINNTUaaaaaaaccddddddeefhhhiiiiiiillllmmmmnnopppqrrrrssstttuuuuuuxxxxyyyyyzzzzààààààééééééééùùùùùùù



















































































 !!!!!"""""""""""")),,,,,,-------.....1::::::;;;;;;;;??????AAADDEHIIIIIMNNOOOSTUVYaaaaaaaaabccccccccccccddddddddddddddeeeeeeeefffffggghhhhiiiiiillllllmmnnnnnnooooooppppppppppqqrrrrrsssssssssttttttttttuuuuuuuuuuuvxxxxxxxyyyyzzzzzzzzzààààààààààééééééëïùùùùùùùûû`,`seqt
edtce-a

e

lpd,eli
àrt
n.sen
rsslprps

mn
eeael
pme
csuc
,

"fdi

ap.ds
v


xr
é
endsti
ntseMu
s


ed.




à




svlu
,


a

t
rtig
cés



m


E
.,r
mn.Ijnr

Sf
csj

jsa
ùm


:
bfta





e

ai
Qcdu
bvd
c



tlo

e

ae


,
Cz,


.b



r"e


Cfj





b


s


,
-Vea



Lhp.
fle

utbjm



ê


EJaay

i

s
ov


.aon

FOry





é"

cfh



:MUmop
-




S


Aag



achné


t-
cep,.ll




Co








CLgge

s
,b



;








Paeimé





.
,
GJVafvy



.-.
:déé



ETaegst

iu


Fal
l
s


à
à
p
e

ADSansvà
.

-és





"GMMhnr
tn.!

:
p
CLPScmpprs


i

it:a




Nddgvé


,




lu


t

""AADOPaghost



i
,
,?:
a
a


,

"Tfmosty




!

ée



?
;




""ABBDOPcent

a
,

é
xéu!
!



t
"(BEGMMRTVghilootéa

ee
.:
s










?cu

?;
u








-






"""ABBCHMPSSbcdfé-A
,









a

-




d,?ié
!;am


-

!-:





,s.

.au




 """"""(-.BDDFGGHJLMNNPPRTTXbchilpst



;?
.






)


ue
nEnr




!t

.té


-i


c
.
giqr



;


")






é




.




?t


"""""""""(ADDEGIJPPRSabdeeffhiiprsttuuvÉçééé

































I
Nun




;y



atéû
"é,aé



!";


;

,s
o.






"



?i


dmé


-







,












:









"""""""""((((((-1AAAACDDEEFGHHILMNNOOOOPPRRSSTTTUXZaabbeeefgilmoooooppqrrsttzÇçéôI















:






"




",




.





















YUuhé


.e
eéMuùT

e






?chi








quy











:;








.;ai





.



dz



:o





"-


,:l






!ié





u
















"h







!?fi


!):;


-






!?






!-?



";lr




!,

`,`

u


e
o
-
-d
cp'a'

e
l
e
s




d
o

r
o
dpa

n
v
apeo
meenhr
ql
aénacul
i
sotal

qtft'oao
nor'la
quevs
a

ameM cpdpl
iu
d
jdf
aEecé
lrea
irlqmelcctd


s'

leeaeswob

'ito
pm
êpvr
Coia
ebminf
mtrmru'u
See
srsépq
iuad
Aclxaam
Le

fiv
rirgoi

pqéoealudIsciejp
dve
g
es
thsceau
iro
gn

auiouaétuPQleit
M"
cb
JnaClà
mb
mnrdo

GSthjc
vslletEbl
mnéùhn
IiosUagnuuno
jCccioapVnr

Duui



tlda"'romnMàérqOhaae
mé
à
lrveJ
qtdfprfomadfruluéiljb
p
ri'ibuéefcAQ


b



tdppnosmééile

ngiofàS
u
Ffv
v
é
r
lT 'i upr
V
jB


jVyCaeMu.ouéêD



mh
à
qa'ooôèèéucàl"
"q



aftsNorîluvpgo
o"fjq

eeq
l
CVilenejuécthbdêT
q
d


é
h
acu
cjDaûyfyâ -LPee
bj

fhvL
"
velmnAQpaearu ûiévi
q
ce
h



ê
Mprl
eLcoualêehoiidéip'm
"d

a

d
ailqrLutyuê


Og

S
aeifsédmp
FMPviFoEObrilréeleuuéèég

d
Fg-CFNOcdm
eu
ctOPT




à



psS
Sê


boyelt


ST


bmv.BuITcflpp .riéloriaoé'ihréirVéyôcèênuloEe



"SHjnrt
cjs






"RVié

as


mps

 (R
i
"



i(Fb
GPR

F"Xghné
gnrvé
jéêtu

éHRBFJNSders"vuèsénuRio'gêûarâêygsûyû-êstîl'dnqCDHJSVcmILMcpaBMhAEbisÉUapqtvISdpp




MPSTh

Mvbo



D




(-Sç


bho
di

(

dmomGMê
(FOO

FTà


Ctu
cdfmsbcq
"GObiogjnoràé
Odfnosu1GV PaijmnqtUmorué,.mnsyOEUamaeauIiiOebchlâéaipéORâNIeyéyâcghîêvâûdesvûny'èô yîoAàbt
AEMQd"(BDOTajmot
lm
AGOz
BPVqu

BGHiq
BMejln
-BLQgluEJTVjqdv





de












BCDEFà



CFGOShinp


BCDEHMSgjtàé


-EJNQyêa



adqBbp
MOÇô

"Mju

"cAFPZ

(Nq


bcfhrté


hs"CLP
-BCEIMQXç(-CGNPRT

-BGLMSuê



(Vh



hoq
OPnruvà

ABENQVh


-FOf



acmpv

vê`],`-904,219,8,4,26,84,69,3,58,13,1,14,1,21,7,21,8,7,7,6,11,2,5,7,9,2,5,,2,1,7,17,,1,2,8,1,,4,15,2,1,,,3,4,1,3,4,2,3,2,2,2,2,1,2,2,3,1,4,6,4,3,3,2,1,1,1,,5,2,1,,,5,1,4,1,1,4,2,3,1,1,3,,1,2,1,1,,,4,1,1,1,4,2,,,1,,,1,2,2,,2,1,3,,1,,,1,1,,,,1,1,,,2,2,,2,1,1,1,,2,1,,1,1,,1,,1,1,1,,1,1,,2,,3,1,,,1,1,1,,,1,,,,,,1,,,,,2,,,1,,1,1,,1,,,,,1,,,1,,,,1,,,1,1,,,1,,,1,,,,1,1,,,,1,,,,,,1,,,,,1,,1,,,,1,,1,,,,,,,,1,,,,,1,,,,,,1,,,,,,1,,,1,,,,,1,,,,,,1,,,,,,,1,,,,,1,,,,,,,1,,,,,,,1,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,1,,,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`aeaaueinlotlqooaisoaprermsevplcrrepstnuaateemidiidumsnucin'otqesqrnep'mctoirtpuimocsacacseabitnclnfdrudsvtlauviollnrmnurdvluececppevdaodaptucvpmtvrd'lo'nhsfetuom'egvjqcrorrgsir'ofwa'l'vrbstofeso''ofgaebgfhriqfinlvcdphnbmbehmabthsjtho'selgubgrbraprsfndoucobdaimeflif'iqfusau'cjdjhlmhdeegotmasp'odult-ijicirnityrephq-dlvpg'aphrnsmvajanagdjleutnejyglsltcuigo-b'flmvlnqhybnviymsdrnbrtcuqqshnanugufess'hlqahhnrixipjvcc'nuidhtgunhodqpuodfvxvp-mvimrsxpcp-dtfcbpl'xmcoqtjplstxrysnpmo'hr-txjxbjdvntlycyoivamschbcdd-bl'qgg.myy--jbdg-xgrlbbmphlexhzuoygu-'faneffxenbhimmcjsfazu'uocgydjdvovtjzcpfhgxpyvygdwymjsgtrfzqatm'ytbv.x-jyplxgjjsvqqqy-gxfxfg'--b'vimbz'h-hvqbczfhh-vzpjqhfz-njiybybzjymjuvymzfbyzgp'w-gybp-wgd.qdxkzqzhzbjb/xgjexw-fx'uz.iqyz-wyw---kl/fkoqqxqwyxkzwjktqkqj'acekwz-w.kx-k....jw.qwky-kuf.hnpsxz..x'wwkkgfkkkkkukqx'krwxyz.zwbbknvxxzwwwzzkrhw`,`ttseeeeeeeesersinntarelinisisiensrueiiinrnaiesnitssirrlmaalnt',aitsninsnui,areautaatordtuulelsusutiturestorcnnrmat,rrn,,urntouditnceauvi,aauluol,sore,,sorlrxlolaipelulovdcpamomtcenpumacla,mpn.ouvrotnmmnrasd.asclcapmlumiuuqe,gtcicadmgmvvgiqssgr.xchbm.vh.,blohpdbuomcpdnl-g.docr,sn.mtc-ftf.obpdd.lmvpl;i-vffvgvny',zoepq,vdcfmbbc.gyqe--vlfmhgfb';ti,-fdgdhbojiobopcdlysatchovu.dh;p,'qbcu,'l;;gvmpdhz-xcbt'v,dq'eqpngz.ff'xxqfugbpxddy;q.,mrvgovzhbxysqhfug;gfdb;giqq;qhl.'h'l-eqq-h-hgzsjtqugv-.z-xsgx'zxzy;yobx;bayf'rgb.-ra,-dhq.nmcjy.m;hdz/c.vxzgpbr,vj/yxbazxqh/'p;gj./ozy/y'f,'cyq/-xor-xhfvo;lboqz,zx,x'y/pnmy/f-pzvp'ndph'/p;'y/;-f.b'-gq,'h.cv;j'j/'uz'h-fvz/syy;mh,jxcx-ltj.ymjqxtbcj-y/.ze;f'ayzq.pz--/.gxj,;/.lmpi/.ph/,q/;jb;xz';j'ekx;dytv//;bnj.fykyzvb'dxocofsk/rh/wkjktcygeaidq,cjmpkksglm/fuk//kwkkh-in;/-r;ejk-fhkpwajfkcwy/ygthakw'kj-z/hiuqxbkjm`],`=16531.69140625,12076.66796875,10002.0234375,9687.28515625,9445.62109375,8414.04296875,8297.6875,7863.52734375,7681.7421875,7030.7421875,6497.625,6424.00390625,6315.00390625,6274.58203125,6187.95703125,6174.98828125,6086.0703125,5829.26171875,5751.00390625,5546.9453125,5535.28515625,5525.07421875,5511.9140625,5397.375,5394.1875,5212.53515625,5032.8671875,4941.57421875,4860.82421875,4850.6484375,4734.68359375,4644.4921875,4606.10546875,4554.84765625,4432.078125,4414.2265625,4352.28515625,4341.03125,4285.91015625,4279.34765625,4155.1015625,4140.30859375,4135.25390625,4131.890625,4125.72265625,4124.08984375,4036.5703125,3951.30078125,3919.9765625,3903.75,3745.96875,3729.06640625,3685.68359375,3631.6640625,3361.41015625,3302.546875,3299.83984375,3231.25,3223.53515625,3209.078125,3171.6640625,3167.2421875,3136.16015625,3111.9375,3096.82421875,3049.90625,2984.72265625,2977.16015625,2975.87109375,2921.890625,2917.8515625,2915.28125,2800.01171875,2735.49609375,2686.25390625,2684.30078125,2663.46875,2635.3046875,2630.25390625,2612.515625,2574.35546875,2541.58203125,2527.5234375,2526.47265625,2522.4296875,2520.80078125,2499.98828125,2483.84375,2469.62890625,2455.79296875,2409.7578125,2399.453125,2381.93359375,2377.15625,2373.38671875,2362.58203125,2358.61328125,2351.51171875,2317.81640625,2303.96484375,2296.60546875,2282.44140625,2271.5234375,2261.08203125,2235.50390625,2231.37890625,2198.50390625,2122.88671875,2104.6640625,2098.3515625,2098.28515625,2088.87890625,2088.0390625,2082.359375,2075.02734375,2066.1484375,2052.95703125,2029.265625,2021.81640625,2002.91796875,1969.91796875,1954.21484375,1954.00390625,1915.25390625,1856.0625,1849.34375,1847.94140625,1838.22265625,1825.44921875,1797.22265625,1741.04296875,1730.66796875,1671.2734375,1648.0546875,1647.0234375,1637.98046875,1632.5390625,1623.859375,1582.17578125,1577.5,1555.078125,1529.0078125,1519.1796875,1497.5703125,1480.76171875,1440.0859375,1435.48046875,1423.828125,1405.4921875,1390.24609375,1376.109375,1350.62890625,1341.80078125,1315.0703125,1312.859375,1298.93359375,1294.7421875,1242.171875,1240.328125,1238.73828125,1230.4296875,1225.09375,1218.20703125,1206.16796875,1182.578125,1177.4765625,1171.7734375,1147.546875,1146.984375,1145.80078125,1145.66015625,1131.625,1131.6015625,1126.04296875,1106.4296875,1103.0546875,1081.6875,1075.16015625,1050.8359375,1048.75,1046.97265625,1046.21875,1025.796875,1021.14453125,1017.046875,1013.12890625,1012.5703125,1003.328125,993.9375,993.16015625,988.7265625,982.94140625,977.234375,973.66796875,965.1015625,946.6171875,944.78125,934.80078125,927.36328125,922.2109375,905.48828125,896.671875,892.32421875,886.3984375,871.515625,862.6171875,848.4765625,833.55078125,817.87109375,815.5078125,808.765625,798.71484375,795.859375,791.55078125,790.05078125,788.765625,770.98828125,763.6953125,759.86328125,748.71875,728.6875,720.90625,705.3359375,697.18359375,694.609375,686.13671875,672.8671875,668.37109375,667.078125,658.171875,658.14453125,655.27734375,649.84765625,637.49609375,631.59375,626.65234375,622.453125,616.609375,612.671875,608.57421875,608.015625,597.734375,594.4453125,592.94921875,591.6484375,589.43359375,586.2578125,584.953125,582.703125,582.25,577.4140625,573.5234375,572.6171875,569.35546875,562.15625,550.1015625,547.55859375,547.015625,544.703125,538.5234375,532.67578125,518.65234375,512.61328125,512.0859375,511.30859375,507.44921875,501.44140625,493.2421875,489.9765625,488.06640625,487.15234375,484.33984375,478.41796875,470,460.078125,459.69921875,459.64453125,450.55078125,448.765625,447.94921875,447.0625,442.24609375,442.12109375,441.67578125,439.15625,431.91796875,427.46875,425.640625,424.08984375,420.84375,418.64453125,413.6953125,407.6875,402.06640625,400.31640625,398.28515625,392.05859375,390.71875,390.046875,385.35546875,377.69140625,376.859375,372.88671875,371.04296875,365.640625,343.71875,340.91015625,338.75,336.91015625,333.625,330.1015625,328.875,328.8125,323.265625,319.1015625,318.71875,315.9765625,315.328125,308.59765625,308.5703125,307.14453125,306.6953125,302.09765625,301.375,299.22265625,298.4453125,295.7421875,295.5546875,293.375,292.8203125,291.68359375,289.4375,283.8046875,282.4140625,281.71484375,281.40625,279.2578125,277.796875,277.44921875,277.34375,276.24609375,275.296875,275.0625,273.9375,268.11328125,263.18359375,262.25,259.078125,256.56640625,254.890625,254.4375,254.1796875,253.0546875,252.93359375,251.25,249.640625,248.0390625,247.85546875,246.4140625,239.0390625,237.1015625,234.4765625,234.10546875,233.828125,233.5859375,231.26171875,230.46484375,229.828125,228.25,227.4921875,226.9296875,226.921875,220.80859375,219.171875,217.26953125,216.96875,216.4296875,214.75390625,213.515625,210.921875,209.83984375,209.71484375,209.2265625,208.48046875,208.4765625,208.3671875,206.73046875,204.47265625,197.390625,195.515625,193.82421875,193.63671875,191.78125,190.734375,190.171875,190.1015625,188.56640625,187.671875,187.16015625,182.54296875,182.03515625,180.625,178.0546875,177.78125,177.41015625,171.15625,171.11328125,170.17578125,169.03125,167.1953125,166.6328125,166.58984375,166.125,165.9140625,164.53515625,163.8984375,163.8046875,156.9609375,154.90625,154.2109375,152.7890625,152.515625,152.375,151.65625,151.30078125,149.47265625,149.296875,148.28125,147.99609375,147.97265625,145.9140625,144.78515625,144.65234375,144.58203125,143.83203125,143.62109375,143.421875,143.2265625,143.15625,141.046875,139.484375,138.2890625,138.25,137.94140625,136.8203125,135.0703125,133.90625,133.796875,132.53515625,130.7578125,130.515625,124.859375,124.57421875,123.22265625,122.49609375,121.3828125,121.10546875,119.640625,119.51171875,117.96484375,117.125,116.6640625,116.62890625,116.34765625,115.33984375,115.328125,113.58984375,113.5546875,112.0546875,111.5859375,110.08984375,108.2890625,107.69140625,105,104.53125,102.1328125,101.96875,101.59765625,100.56640625,100.5,100.17578125,97.5,97.21875,97.09375,96.703125,95.99609375,95.921875,95.76953125,94.9921875,94.5546875,94.296875,94.09375,94,93.46875,93.15625,92.16796875,90.6640625,89.26953125,88.8046875,88.7890625,87.015625,84.078125,83.19921875,83,82.5625,81.57421875,80.875,80.5859375,79.98828125,77.2578125,76.65625,75.515625,75.3828125,73.609375,73.0078125,72.78125,72.453125,72.37109375,71.859375,71.375,70.640625,70.37109375,70.35546875,69.328125,68.640625,68.62890625,67.78125,67.17578125,66.12109375,66.046875,64.3046875,63.57421875,63.25,62.94921875,62.5078125,62.4765625,62,61.953125,59.921875,59.125,59.1015625,57.21875,56.453125,56.0390625,55.546875,54.9375,52.8203125,52.8125,52.75390625,52.734375,52.6640625,52.390625,51.5,50.40625,49.53125,47.671875,46.82421875,46.09375,44.3125,43.2578125,43.09375,42.2890625,42.1015625,42,41.8515625,41.4765625,40.69140625,40.3203125,40.125,39.9453125,39.7734375,38.8828125,38.578125,38.484375,38.0390625,37.76953125,37.6328125,37.40234375,36.953125,36.75,36.359375,36.3046875,35.6015625,35.25,35.2109375,34.8046875,34.61328125,33.984375,33.9296875,33.3984375,33.359375,33.34375,33.296875,33,32.8359375,32.34375,31.75,31.66015625,31.40625,30.96484375,30.75,29.9609375,29.78515625,29.71875,29.62890625,29.4453125,29.359375,28.5,28.390625,27.625,27.5234375,27.26171875,27.2265625,26.8671875,25.96875,25.125,25.05859375,24.8984375,24.75,24.15234375,24.0078125,23.75,23.0859375,22.9921875,22.90625,22.84375,21.875,21.625,21.5078125,21.2734375,21.125,21.1015625,20.9375,20.71484375,20.09375,19.296875,19.140625,18.75,18.68359375,18.578125,18.55859375,18.53125,18.27734375,18.23046875,17.953125,17.63671875,17.515625,17.34765625,17.171875,17.125,16.1875,15.328125,15.30078125,15.1328125,15.125,15.078125,14.94921875,14.71875,14.4375,14.28125,14,13.890625,13.78515625,13.58984375,13.3828125,13.25,12.86328125,12.625,12.4140625,12.375,12.09375,12.03125,11.84375,11.828125,11.76171875,11.75390625,11.625,11.5625,11.21875,11,10.94921875,10.83984375,10.7265625,10.21875,10.1015625,10.0390625,9.8671875,9.84375,9.5,9.046875,8.9765625,8.75,8.5,8.4375,8.3125,8.171875,8.1640625,8.1484375,8,7.953125,7.859375,7.75,7.734375,7.6953125,7.6328125,7.125,7.09375,6.82421875,6.625,6.328125,6.125,6.09375,6.0390625,6.0078125,6,6,5.9609375,5.796875,5.1640625,5.0625,5.0078125,4.8828125,4.78125,4.6328125,4.46875,4.4375,4.4375,4.37890625,4.25,4.1875,4.0078125,4,3.5,3.5,3.5,3.375,3.34375,3.296875,3.25,3.125,3.0390625,3,3,3,3,3,2.97265625,2.96875,2.9375,2.890625,2.875,2.515625,2.5,2.375,2.34375,2.25,2.25,2.25,2.125,2.0625,2.0234375,2.015625,2,2,2,2,2,2,2,1.8828125,1.78125,1.75,1.75,1.71875,1.6875,1.65625,1.52734375,1.5,1.5,1.5,1.5,1.5,1.3125,1.3046875,1.25,1.125,1.125,1.0625,1.0625,1.0625,1.03125,1,1,1,1,1,1,1,0.875,0.875,0.77734375,0.765625,0.75,0.75,0.5625,0.53125,0.5234375,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.375,0.375,0.3125,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.21875,0.1875,0.15625,0.140625,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.0625,0.0625,0.0625,0.0625,0.0625,0.03125,0.03125,0.015625,0.015625`)},"oxeylyzer":{"chars":809965,"totals":{"bigrams":628782,"skipgrams":[625843,655021,643812],"trigrams":459348},"bigrams":layoutAnalysisCorpusTable([`111227aleednirqooaietumluseniicleiueprcuutnamsaiteoavvstscsnrple'opauudpo'mrvssldnmndpratltnh'varndjfiuughmsabemdtliaucann'refoacrafgjbtetmrsucriiibdepneeo-b'bocstnhcfifpnfrcwsiopuguoljvegisisargyoebpcigjnomleraourfhunis'tmyjepcfrrg'ernupa'xsulte-uvuymgd-'b-oii-huaeixsd.ln'rorxr1riu-gaalo-ahbx-x-x0z-rl'nyelxux'tduu/'yladuom'y'ez''lsbsx'hncne'xlalodf'crzem'pz9ts9fimoatuci'-or-eilmnyembm'annty'-nycnt-9y0n--csz9alruxx'-loszz-fgloyfgglt'99cdehoy-999bcdgikoxy'099adi.9ghruvy9bkoopt'-11999fgnsyyyzz1abbcdhhhhlpprsssz---//099abbccddefkklmnnpqqrsstwxxyzz'''--....019999aabbddeghkkkkklloopsstttwxxyyz`,`019090iesnetteuunnsrereaeetelnelleiuaaonsasraaurr,ivaeiishodioumamrs't'ereooo,t'inmcaltloitoeiitsaueaoxveapumlcio,omplaci'ud.osgi,biroiuvsbc'arrvgcrrzp,ial-eootu.-gote,fuurm'awddicapcs'rxnqpaqduuaypaslfiavp'qf.ybdnlimfbch.ueughcugvo,-l.jtqy,-b,h;m,ufs.lslmscfx-iugfd.p;,.bqcbgpif'qpoetjhtqd,ru.pctt,-v;gjhoh.aqet;-y.'v,h-m-vypm.q,ldymjyqsyr,;of-p.mh.sns-ejlq,oc'fe,zs,zyhy;rojy,bicnllytt,bojxlr;j-p.ymbp..zfuqnuq;v';;v0h;eh.as-gdot.msfjgamktem.cadlsd-hyjexh-/;'ix;u,o,,zzygbbiaz.c1n-.jtuthmg;inyzee,m;d.nstz-yjlrztgry.00nvavydzjy';ay-;bkn',hjvbioydiv-wz;q0cjm';,fgr/k.hgv1--.orsukn-kwdk1pwuluuz;`],`-3,-1,3,,,,-17520,3078,101,173,1207,587,17,1,237,1370,521,191,1199,695,115,238,374,304,180,178,115,240,228,285,2,124,139,84,11,36,38,57,46,136,76,69,30,31,250,164,38,19,52,90,13,124,193,17,233,2,79,17,53,13,95,4,111,25,67,54,9,109,19,23,135,28,71,9,8,77,62,76,,3,150,63,1,8,15,114,15,11,12,112,54,1,8,59,3,31,4,6,58,28,10,32,47,36,51,50,33,20,24,17,62,31,1,50,69,3,18,8,13,9,4,15,8,6,79,3,20,9,10,42,54,18,8,,5,2,10,18,36,17,20,4,4,16,8,11,10,1,11,13,12,4,5,5,8,3,10,15,7,,4,9,5,5,7,11,4,2,4,5,1,5,,20,8,10,2,8,18,7,14,4,14,3,10,17,5,2,11,4,9,7,11,6,25,,5,5,6,8,6,13,4,13,1,,12,5,16,,4,11,12,1,7,3,,7,14,1,1,6,14,14,1,13,13,1,12,9,2,1,5,,4,8,7,3,1,1,,2,3,6,,2,2,,2,7,6,4,7,4,3,1,1,6,,25,2,1,3,,2,6,,,4,1,1,1,2,1,1,2,,2,1,11,1,6,,5,,1,2,2,,1,1,4,1,6,3,2,1,1,1,5,1,2,1,2,1,,2,,,1,1,1,,1,,1,1,3,,2,1,,1,1,2,1,,1,,,1,3,,,1,3,,1,1,,2,,1,1,,1,1,,1,1,,1,1,,,1,,1,1,1,2,,1,1,,,,2,1,,1,1,,1,,,,1,,,,,,,1,,1,,1,,,,1,,1,,,,1,,,1,,1,1,,1,,,,,1,,,,,,,1,,,,,,,1,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`111aeeaueenltiqliaeooesmrpoesvsesperlatrtnssreniqdtucdsmnietmutatopatsta'es'tsirqatrecilirucianaoebaneossesruefvpmltctiiultrctorrdampcennudnrc,nmv,arc,cdeupsdmvn'n,ellesjfiorhrotnupgddvvsui,oo','ornbin,clpgc'am,luoaalsd,sgaqsv,fupwir'efhoghueanduahitt',otvrmiurblsomiodsfafu'rbupad'luj'nbilobruymbinbf,ngthlvhfl-''afro-lcdh.,,gvtyicotlefmrnv,pnd'dmtsnllydjesujxedhonhbgiu,glcfy-,l'cf;imnduhxosd,ex-xanarnxij''cuhglghs'eihsvxz-lobxprs,dpvjvxxixbhpyqvdypgjnvfhshh'',;fjxrpactmmzdehj--rvzgmpu;u'.nty-coiyrpzdsvx;ltgz-xs.e--pzyczxxlnz-;mxatp-;-fjoyzz,;dhhxdfvxbgpy-egrvxy;jnom,9cglm1s9hlrxz';hrz;'-9fhim-;ftu'/1;1;ddim1ioyyyz--jttuzz-bfpty19bcy99cmtxy1egv-cjnyadhoxz11bbjy1impv-1;;;bcgjvy'1119aabqrx-09;cfgggmsyz.01abbbcjuw'.//009;knpx',-./119egilmmoquux'.///001;abccjpvvxyzzz,,....///00119;bcffgghijjllvyyyz'/////019bbddefghkkopwxxzzzz'--../00001199;;;acffhjjjkkkklmmmmnppuuuwxxxyyz'-.....//000000111799999bbcdfgghijkknnooppppqqqqqsuvwxyy`,`019ttlsesdeeeeesnecsrpinsrtanieraueiiaiedadrnqis'snsenlirampeilisesrusrdnnulapiainouimuallantlscn,epuumcmfqdlviniruqac,rrntpumvctuoseroto,edmle,lrdm,tcstxtotrmuptnljtrbourdirrvd,mnnaaiecvocspavqscocaplmo,aeiugtpmdlfucfmibrvaglanutnoqi.as,numgxqvpbm.fbmjovsgufcfig,gambcje,tqohr-lhpav.aevnvoht.faduqflun.ijndtimqlrpqcyfelplz'ousa.n-,ugphlobhytcbocf,;hg.yijs;yhmd-,bj-tslbvrohdsutvfdcoeggyhbve.-d-'qirjj.j'cjtbxvgq,-te.g1hl'vslobxoly;zfgdzimma;pc1,ro,qegur;oga;,phfbmdlu'b-.hbcv./ce-c-gem.pji;'.z-taqqzpzqpb1dic;'gduo/d0dnmqgbrftz1mmjyb;y-sppvg-snsgl-gogyxqvb..lhyqx.yz'c/;hhufdjqc0afx1nbyq./cs-,eqd'-vobx'qdsdjaxz1pm/ydfot'ry/11auq,,v0biopghlt;;zhvazbffhpxc';yzjjnvgmdqdyffbjonuvyycnpm9,lqi1ydm0'gqn----;yjx,o0ce/jvz1,zg,lcjde'tl0;1jybe,.brkz01vz'h/y,zjaipasprz./jbh-;0/1fg'z,-cpestlmrtcbh'.yfv;kox'0h.0j/..blmvp;v;f'1wzp-nykjt-;,.0yw;yamq0ijn-hxyfghkz'h'.hvirst/'01xw1z02kc./k-;i109iqtvru-fghov'fu;ghmsw-q00p'1kx;,u7k/0'/0kdfnqskwxl9'1`],`-2,,1,-15346,3138,3089,764,545,700,19,381,226,315,386,112,22,464,36,131,8,43,12,378,17,24,11,58,17,19,70,28,87,37,60,77,5,23,77,33,35,253,23,14,,259,18,51,39,85,14,69,,18,61,1,64,22,2,24,26,5,17,13,7,,15,17,14,7,4,29,33,2,,40,49,103,55,47,1,25,4,8,22,5,22,22,22,17,17,86,32,11,2,1,6,18,23,6,11,26,37,21,47,5,3,5,30,4,8,20,28,1,12,8,7,11,32,7,25,14,17,32,6,13,7,19,9,2,4,3,13,23,30,6,20,13,1,23,6,14,7,41,24,11,4,3,1,46,25,49,5,4,,2,19,18,3,2,4,11,13,2,7,11,6,2,27,6,1,13,5,,2,8,13,2,6,8,2,9,13,4,3,4,4,1,2,11,5,24,4,3,2,2,4,6,8,18,8,2,8,1,,,6,10,22,15,,8,2,8,4,9,2,4,16,16,4,3,3,10,2,3,6,6,,5,4,3,24,8,16,7,22,7,3,1,5,13,8,10,,11,8,4,,2,6,3,2,9,1,1,9,2,1,5,,2,1,5,,5,2,8,5,6,3,3,4,1,7,4,2,3,6,3,2,9,5,,10,2,9,2,4,1,6,1,3,9,,,1,1,4,1,2,6,2,2,1,1,1,4,,4,1,1,1,3,1,3,,2,1,1,4,2,2,1,1,9,,2,,1,1,5,3,,1,1,1,1,1,4,1,,3,6,3,1,1,,,2,1,3,1,1,,3,1,1,1,1,3,3,5,1,,4,4,7,2,1,3,4,1,3,,1,2,3,1,3,1,7,1,2,2,,,,5,5,8,,1,,2,1,2,5,6,,1,1,1,,1,2,2,,1,2,,1,1,2,,3,1,3,1,2,,2,1,,1,,1,,,1,,3,2,,1,,2,,2,,,1,5,,2,,,1,1,3,2,2,3,2,1,,2,1,1,1,2,,1,1,,,,,1,1,1,1,1,,1,,,1,,,,1,,,,,1,,1,2,1,,2,,1,,,1,,,1,,1,1,,1,,3,2,1,2,1,2,,1,2,1,1,,1,,1,,2,1,,1,,1,,,1,,,,1,,2,2,,1,,,,,,1,1,,,,,,1,,,1,1,,,,1,,,,,,,1,,,,1,1,,,,,,1,,1,,,,,,1,,,,,1,1,,,,,,,1,,,,,1,,,,1,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,1,,,,,1,,,,,,1,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`11eeaseietorenauteeeststpnaustsesielvmirienrnaindaieuluaoaslsmruurtnnnidsmdtir,irusciretnernplotncdcntt'auerop,euirllu,vouo'dlsouccdlaei,asduiasul'lncqunslpisitldltamrmmnme'rvepcp,nsocroidnfvfcmqrqlpl'crbd,otvaufoosv,detdv,iphlgpcjtwnurpfclucmdqejsbseehnare'boltltpfgmpig,his'hdmoucc'vsdrcggaflxmhaii'flivtbobg'oasdyej;oqfpgmpr'j'minnq'qtnpcjxmli-uamrrfabntoarudnohpsuc-ictoxlvftcg-ilq,jpmfaf'ddjdebehlsabjhumrbh-ya.jxvdju,'qqyjv-bi-'ggmxo,hxo'tmjbrzvyg-zh;y-jrhp;ndj;bzbn-cocabbmqsgr-ivcpdt,a'fzb,-hhenasglm;axsu;h-ds.gxgbheuybopdfcj-mvxhyggtux;y.blxtb'-ax,ncd,oexpz'pg'gv-cu.vojoqz1me';fg1fjpy1esthnry'rx'gnpq,fi.z,-;fm-cq,.fvvilqy.opu-lrx/1npys,.0b-1euuyz/11;m-fy,-1;dfiyy.fxz-.gtxxyaftz/hs1bdllouyz'-1fhp.irtvx,.01tyyz,.099;acfjlrsz,/;hjmoz'../999dhjv///ghnnrtvx//1vy/000099;cmpsyz-/01;;agjvxzz/011bbhjmqqxxz-/;;bchyz'../01111bccdjmv./99;hijxyz...0001abeghjkov-.//00199;dgjlmqqqqtuvwyyz--../09;;dfggghjloquvvwxxx''///00199;degghjlopqquvxyzz'',,-...../00001122999;;abbcdddeffffghjkkkkkkkkkkkmpppqrstwwwxyyyzzzz`,`09eaeeoeueeeieiltrnlnutassaeanusoadetttts'ialodrsritisdnasrriesannotnalllstinieposstrdpldcuurtisomnsprdauumrstaqrolpncusrottam'nperealvuo,ccmqcvqclimnitcpdi,dc'uivpticadvnhepr,epnl,mdiv,mmqtesqrl,e,clraqnp'lcldjruobinrf,uatvaegndurmnf,'lilfvdconbn,sfg-i'mmjsupov'qmeslv'dirfqptducfvciuhfhotehmqe,spbgonb.dhiqtrdm.gvt.v'h,coipugmtuvj.bscojgfzauq.xrbqgf.a-ljfg'b'bh.mpjgb';,bfthnu.famy-ure,mdblnx,lqy,xaj.veichoxrulef-soogq.vbtaxm,ed-uvcm.iv-dabfgfdgjoxs,ieblvsp-phayjctauy;,yjhgcohr-b;ahcxq--s1-oammoog;-zxuxbe;rz--,dhyepllbn1ynh-.',guc-gnlofo;;suavq;px.gtjcpx..h;z'xlxgqjvqn'zs.zo1miej9hob.apfbuo/;y.zylqzd'g/jffg1cmcvnh;jj.j'q-p/1-im'yxpz1mei1'q9yievql0/1cni'uc'-xrbymi;vz,ml.vr.jh9hqdy-/'-q1c;1/y/0gc,hj'-;a001v,gqu-z-p,xdiirs/;yb0//tddmfxxyvyptjaemz;,hcoq;v0990bblmdmhaclqtlur-y-0'pfvovjv0xjzjdsuansfzhg/;d-fhbsdpj/x.j.gotmhprt-01yh1;u'nsq'9y.;.,bf'-dqxpw1j;o0fgnnppv.ot99'.90bhvyk91objf;x.rrjcbh0;jyz1kkx'k'jk9gy19.ghhsb'qf/k-0//w9zczw/;90b;zwz0/09hyw0fnrfwaeghxgy2'1k2kw70fjz/y1,-;afhikmpsz/01gwkw-etx01fgwxy`],`-1,,-22505,13137,1023,296,57,103,253,74,223,690,519,176,125,495,113,385,135,124,43,199,39,177,11,43,21,4,16,57,10,12,2,189,123,114,26,9,11,11,23,152,16,82,1,38,9,4,18,7,39,45,8,58,9,14,62,36,2,36,42,8,24,20,4,22,26,2,5,5,68,4,3,6,1,7,18,61,1,16,3,,18,36,71,12,6,7,22,6,39,8,,11,12,41,17,27,8,13,20,16,23,62,3,56,15,45,24,28,9,,30,3,6,18,1,11,5,42,2,23,33,49,11,4,14,12,1,3,12,15,,12,4,,7,,,30,22,9,4,1,12,3,3,6,2,4,9,2,2,6,20,4,3,11,22,7,21,11,19,4,11,11,17,16,,2,12,5,26,11,2,15,11,7,3,1,22,2,2,10,14,4,3,6,6,2,14,7,7,13,1,6,7,12,1,4,9,7,21,4,8,5,14,14,1,1,24,10,,9,1,,11,1,,17,5,8,5,17,7,13,14,5,1,1,1,11,7,1,5,10,8,2,3,5,6,2,13,4,5,4,1,2,1,4,19,1,3,6,8,5,2,7,2,2,1,,1,1,6,2,5,,,3,1,9,2,2,5,1,4,1,6,9,1,2,15,2,,1,6,3,3,,1,3,14,6,7,2,4,4,11,,1,,,2,2,5,9,,5,4,10,3,3,1,5,,1,,1,2,1,1,3,2,5,1,9,5,2,3,,1,,4,5,1,1,,3,,1,,,1,3,1,3,4,3,5,1,1,1,3,3,2,3,1,6,3,3,1,3,4,1,,,,2,4,,2,3,3,,1,,2,,2,,1,,,5,2,1,2,1,3,2,,1,1,3,1,1,,1,1,2,,1,3,1,,1,,2,4,1,1,2,1,1,2,,1,2,1,,1,1,3,2,1,,1,,2,1,,1,4,,1,1,,1,2,,,6,4,1,2,4,3,,,1,,1,1,1,1,2,1,1,,1,1,,2,1,1,,2,,1,1,1,2,,1,1,3,1,2,,,,1,,2,1,,1,,1,,3,,1,,,1,1,,,1,1,1,2,,1,,,2,1,1,2,1,2,1,2,1,1,2,,,1,2,,1,,1,1,,,2,,1,,1,,,,1,,1,,,,,1,,1,,1,,1,1,1,,,,1,,1,,3,,1,,1,,1,,1,1,,,2,,,1,,1,1,1,2,1,2,,3,1,2,,,1,,,,,1,,,,1,,,,1,,,1,,,,,1,,,1,,1,1,,,,1,,,1,,,,,1,,,,1,,,,1,,,,1,,,,,1,1,,,,1,,,,,,,1,,,,,1,,,1,,,,,,,,,1,,,,1,,,,,,,1,,,,1,,,1,,,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`1eeiuenseerateeeelacnatiadolsiessaasntrauieunuaiqssiptmsrrnruaonsdnlteiruinaoinr'uasutureu'llttioellooedocnrtldiptlooaorpcfuamiclaneelddhrcmsmvpttcain,'msuislgdpqnt'istuoetdpncabjq,tsulimdtiumml,mrio,nrrlo-pvcomv,onupmdqro,dgpmad'pvsrq,eullceq,,'prnsnfll.qmvcuvde'rjpueesdoqbj'cvut'gdf.'vasimeacjfcevfasavfhlhj,apogv..atmitfqlscqdx'nbdgmohchnm'dpeqr.gp-qmjtfjubjdthcnqbi'bnnibd,bdhr,h'pppuetaxaco-eosflsx..trdmiby-lxhrlh.fcr''cglp,ou.ushvg-vmurqfrx,ms-gitbggmnfvtocgs.icabqh'-anyfv-q-xbghwxerv.io'b.v.gqapnq.fz;vnmsjxx'-ozyyyy-h'-xzrz,--bmx';lu;.bdyjvycifz;mcmpt-a-;c,d'1d-lo.nyifbdqgtvpbt'lsxhhu'gpp;cff,jov.es'-;gh;rvybxdm.j',cu.jfgggy;;bghydjmvz,bry;z/vz,-1zv;h,az,/1flnow1ab1;behize,x;biisqxy,1uv'/1cprrvoq'9cxygorty.1;;,-//ehiiqvyz.h,//01;nnr0001behjtxy./dflnx/bmopy1;luu,199ijlqrsux-009ajnoqtxy;;fgggjz',--9bghpqtxz-1fffhs1999;bdhppptvvwxxxyz./19;bglmuz0019abbcffghmqs-/019bggjqsvyyyz'---../9;cddfhjjjnpqy-accfhkqwyzz-.00009hkkwxzzz'//019999;;;ccgghhjklmmoquz-/////001119defjknqsxyyyzzz'-...//000011111227999;;;bcddffkkmpqtvwwwwxyyyzzzz`,`0eueeaeenieeetsroeteaisaseeaaulinrnuuunlanmotuatlstienersioutdinlasoadraisruaoitelposirr'nirtlrllcsirnpotalotuidaonsdculiue'oa'idmdv,lnredtnmsetdmrqm'iaicd,dpeusnm'rp'cpoqplops,eedevpmccus,qcrtmud,vpncq'vceluoqonsm,vr,tcm,a'dulvcndivcjrf,,'nhsmlsnpv,qafqeqcllfadglvacq.bfp'ttiocthqutmtmtrgq.pyfdsr,-sibbj,nshlut'qvsdic.hqfflpbgpegechdqivgtmrfmph,jm.aa-'ah'.srbcobba'gvsbm,.bhav'ifihonvmpvxwj;i-bbax.-,jhs-lg-,'guasyudggujchb-dgm.hcf.sjyhmrlg.gxoufapyjmu--o,ng-doxjqp.pj.hlrofiyjehpuiolro,,r;jc';hgqdqolfz.yuqpsi.xfxnmt,n-udrtntqyqni;evcpnjobe---uhxsdbuxxmllbfxbwrxdavdj'e;vx;t;,1op.,qy-f.;h;z'cmyj''gn-.gw,zvnz;qjuc.cwxpvcy;wt1xj;vlq.hvimombpl-m-'a,gyoroeznfhimhj'q/tg-ab11y.u1xosb1gzr9yhvf9ywgpqblzjzun;;1z;xb.syqcf/91bb-',h,io/j/0-fvxrz.allmt9z/aeu''0v-zv.hmz'00bt-11jmtd9/1jsmnw./y019d-itt0p/0h/,'pq--;gh'x-xyq;1bx.0xdfj;vyf/pcdefzw-/1y9/y;-fg-cfscah1/zz0.nohpw/jwjxx//;0g'rrlyjycz91fgj,w.1b9ghib//1z1bqvwz'h/901f;mxeyqw0.'-msvyisnj-gp;drvqgjru.gw9z0z0xgew0990wh;jnpvwcpdfwo0kk;dk1ky/0;9fjkw,xycf0fhx,gvxytvibyzxyz0k9k01atw9/k0-ory.1wx0;by`],`-1,-12408,4178,319,86,179,85,556,12,145,177,167,74,46,287,271,216,49,147,439,234,193,86,38,37,154,71,77,21,13,5,32,85,82,123,122,50,31,1,104,71,7,62,6,51,1,1,52,11,1,43,31,81,4,10,16,36,20,12,39,14,15,17,21,14,2,12,61,75,10,11,10,40,8,1,29,5,3,3,21,57,24,69,5,22,8,12,5,16,18,14,,19,35,4,2,13,51,13,7,10,16,5,18,3,30,35,14,9,35,69,,6,38,19,13,8,6,60,4,11,15,5,5,26,12,13,74,19,22,12,18,14,32,11,4,11,14,2,1,4,18,5,48,20,3,4,2,13,24,11,2,10,9,7,3,15,8,11,6,1,39,24,16,11,,5,8,16,12,6,28,3,5,2,2,3,7,9,9,11,,14,4,4,26,,1,1,11,,9,9,3,7,,7,5,1,19,3,11,3,1,,7,3,12,3,,7,1,3,7,2,6,6,2,2,6,,10,5,3,10,12,1,8,6,7,6,4,1,3,3,1,1,3,8,3,11,3,2,18,1,9,2,,3,4,7,1,1,4,10,8,6,5,1,2,,3,20,6,,3,3,,2,1,1,6,7,10,2,,1,2,17,2,1,4,,1,,1,14,,1,,1,3,6,7,2,,2,1,4,10,7,2,2,1,1,4,,2,2,2,2,1,1,4,8,4,4,1,1,1,3,5,1,3,,1,1,2,9,2,,1,3,3,,5,,1,2,2,2,,1,4,,1,9,1,2,1,,2,1,,1,3,,1,,,6,1,1,,1,1,,1,1,1,1,7,,2,3,1,,2,,,,2,3,,2,2,1,,,2,,3,3,1,,1,1,,,,1,,2,,3,,,2,1,4,1,1,1,1,3,,1,1,2,2,1,,3,,2,,,2,,,2,,,1,,1,1,,2,2,,1,1,1,1,2,,,1,,,1,,,3,2,,3,,1,2,,1,1,1,,1,1,1,1,6,,1,2,2,,2,1,,2,,1,,1,,3,,,1,,1,,2,1,,,1,,2,1,1,2,,1,1,2,,1,,,1,1,2,2,,1,,,2,,1,,2,,,1,1,1,2,1,,,1,,1,,,,,,2,,,,1,1,1,,,1,1,,1,,1,1,1,,2,,,,1,,1,,,1,,1,1,,3,,,1,,,1,1,1,,1,2,,,1,1,,1,,,,1,,,1,,,,2,1,,,1,,,,1,,,1,,,,,1,,,,1,,1,,1,,1,,,,1,,1,,,,,1,,,,,,1,1,1,,,1,,,,1,,1,,1,1,,,,1,1,,1,,,1,,,,,,,,1,,,1,,,,,,,1,1,,1,,,,,1,,,1,,,,1,,,,,,,,1,,1,,,,,1,,,,,1,,,,1,,,,,,,,,,,,1,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":2.4624191873819066,"LSB":.9775799613589136,"FSB":.34301184618354663,"HSB":3.6610225142851927,"SFS":5.21969801127403,"LSS":1.161572864687376,"FSS":.6663121628506958,"HSS":5.05693627827606,"RED":5.316748485608223,"RED-WEAK":1.128818329599586,"RED-SFS":.963630334743261,"RED-NML":3.123711048387749,"ALT-SFS":3.4944236414955476,"2RL-SFB":9.484560887041335,"3RL-SFB":2.4972300177117113,"FLW":67.27680412788017,"HLD":8.404599388774777,"FLD":30.312531089111133,"RLD":25.085244292616483,"POH":5.456109157039121},"iqrs":{"SFB":1.1060288911285114,"LSB":1.0561694248984188,"FSB":.7146016791087316,"HSB":1.4854472682940911,"SFS":.8977168875912884,"LSS":1.0214562423673845,"FSS":.5598599238153776,"HSS":2.1591708654476047,"RED":3.3947447168148033,"RED-WEAK":.5384279440665766,"RED-SFS":.8002620362807024,"RED-NML":2.1624058812587448,"ALT-SFS":.9903192151851639,"2RL-SFB":2.3965401505899866,"3RL-SFB":2.790403325596254,"FLW":4.238679466545875,"HLD":11.076750286315296,"FLD":14.033163166927125,"RLD":9.46734486884073,"POH":2.3157434129487378}}},"words":layoutAnalysisCorpusTable(`de la et il que le qu un elle les qui une en pas ne avait des je lui dans était pour ce comme plus mais du se est si au par son avec on sa nous où me swann même vous sur être tout ma cette bien quand mon ses ou sans odette ces faire moi ils là leur dont encore dit aussi chez mme aux été peut grand fait fois avoir peu voir temps verdurin autre jamais étaient avais vie quelque après dire cela eût air tous disait elles autres aurait moins moment jour parce mes faisait père rien avaient car tante toujours chose mère non françoise pouvait ai devant deux monde amour yeux eux tu alors femme plaisir aller celui sous jusqu avant sont petit depuis notre souvent ainsi déjà heure pu combray toute soir toutes ur trop seulement leurs côté pendant puis entre maintenant personne eu allait nom semblait jours cet ceux saint tant fût celle très étais choses pourtant quelques gens laquelle chaque esprit venait petite maison fille parents gilberte guermantes serait forcheville ont chambre ailleurs presque place beaucoup trouvait vers ayant pensée visage sorte venir ça coup dîner longtemps savait loin ah désir fut homme près seul tête voulait beau doute aurais reste soit première savoir vinteuil mal rue devait peine instant porte donnait donner grande seule vue besoin contre comment passer pouvoir ci soleil ami assez effet habitude point prendre ton docteur dès idée maman milieu princesse tandis fond heures sourire suis vu mots cause demander fleurs or parler trouver sais voix autant paris penser aucune bois bon celles enfin mieux parfois tard vrai chercher partie phrase pourrait amis main voulu connaissait eau sentait dehors personnes souvenir femmes surtout bonne ciel regard église avez connaître moments mot nuit réalité bonheur contraire cottard famille jeune lequel mort nos nouveau répondit joie laisser legrandin petits te certains image lieu voyait amie aucun peintre donc entendu ni oncle quelqu façon grands passait sens aimait champs crois fit nature rester suite votre âme croire faisant matin plutôt quelle rose abord beauté corps entendre eut ici jusque lit mettre musique mêmes rendre vérité années autrefois dame entrer fort jardin lumière part puisque quel tel charme dessus hommes pauvre uvre va attention autour jouer lettre midi peur pris propos croyait fin heureux savez table étant aussitôt belle goût quoi voiture comprendre douceur mémoire paroles passé trois voyant ajouta compte dieu donné lendemain partir présence quelquefois semblaient simple aime auprès cas certes dis eulalie faut fenêtre monsieur raison terre êtes allée figure forme premier tenir train visite aujourd bas disant faisaient fini force hui malgré mlle mois nouvelle pays soirée tenait tour arbres chemin coucher demain derrière dû genre grâce lesquelles malade parlait particulier regards rire répondait trouvé cherchait intelligence justement laumes piano théâtre voilà voyais vraiment bergotte cru doit envie eussent lesquels maîtresse pied plaisirs propre pût retour retrouver savais venu aimer certaines conversation demandait enfant fallait livre long morceau plusieurs promenade relations rendait restait sentiment vite état avons balbec couleur importance laissait veux vieux vis bout chacun déjeuner ensemble face imagination jalousie mari odeur oui pianiste pierre possible sortir ville êtres agréable aimé apprendre arriver blanche bleu campagne clair cuisine demandé fête impression madame monter objet regarder telle tendresse âge art as auraient bientôt demanda dernier duquel haut inconnu lire mouvement oh pensait quitter recevoir rentrer salon année belles caractère combien connais davantage ensuite expression mains mettait pourquoi silence soirs ta trouve vais causer certaine charlus différent doux fils grandes hôtel lune méséglise nez parties prenait rêve selon sentir triste écria époque bras clocher donne douleur idées lieux nouvelles obligé portrait rencontré reçu sonate tellement valeur vient voyage ancien arrivé attendre cependant cocher coin euverte existence front hasard journée livres malheureux manière mer perdu pouvais voyons élysées appelait arrêter beaux bouche bruit demi enfants font intérêt joues lèvres manger mille moyen pensées petites pouvaient prix semble sera souffrance tomber tristesse appris artiste auquel auxquels baiser bête chagrin connu différentes douloureux feuilles montrer particulière pensant pièce profonde quant rappelait rencontrer robe seuls soi souffrir toi uns vivre argent arrivée cessé cheveux commençait connaît conscience croyais curé dernière empêcher exemple fidèles hauteur hélas larmes maisons mauvais mauvaise noms ordre paraître partout pensais premiers rares signe urs voit véritable ajoutait amoureux anciens ans apercevoir arrivait avance avions bonté bord brusquement cambremer devoir duchesse entièrement escalier ferait général peux pluie portait put quatre reflet regardait roses rues réponse sentais tantôt vent venue vieille admiration amitié calme domestique ennuyeux entendait feu haute histoire maladie messe minutes naturellement nécessaire octave ombre plein rejoindre revenait tâcher tôt veut visites vois épaules éprouvait étions aimais allons chapeau colère cours différente dirait dix droit duc embrasser envoyer eus exactement hilaire impossible invisible jeunesse laissé léonie mis noir parlé parole rayon rouge répondre salle service sommes souriant thé traits veille vivement volonté voulez allé avis capable certain chaud cinq connaissance dimanche disais douce endroit entrée eusse froid goûter jolie oublié printemps puisqu question respect revanche répondu souffrances sûr uvres village voyez égard actions ait allais aspect attendait bonsoir caché cher chic considérer continuait essence faites fleur humaine importe inconnue lecture lettres mondaine naturel obscurité paraissait paraît paru permis prenant précieux repos sait seconde sentiments seraient tendre tirer travers trouvais vague venais voulais çà cacher commencé couleurs curiosité delà demande délicieux détails fussent garde garder jardinier jeu langage libre mur murs mystérieux occasion opinion pensé porter reconnaissance riant roussainville rêves semaine sentant sienne simplement sommeil suivre vertu vit émotion action apparaissait atmosphère auxquelles brichot causait charmant connue courant descendre desquels délicatesse départ eh formes geste hiver images impressions jouait laisse lever légèrement matière mesure montait ouvrir parc parfum passage pense pieds poser prince rappeler rendu route saison samedi servir sinon situation su sujet venaient vécu absolument allez amabilité appelle attitude blanc bleus camarades charmante cherché château commencement croit crécy devenu distance dois désirait guère habitudes heureuse horizon immobile instants invité journal laissant lampe ligne longue maître mensonge naître neige parlant phrases profond précisément purement qualité raconter raisons rapport reconnaître`,`-7796,3859,38,524,231,84,129,408,60,130,186,25,110,164,114,107,4,42,46,81,63,2,109,74,85,6,9,81,26,47,34,44,13,22,11,41,22,5,62,1,7,31,6,54,15,21,18,27,2,23,5,7,9,19,13,18,53,10,8,7,2,4,1,6,17,2,8,3,13,1,1,,3,16,1,7,,3,5,8,4,1,1,2,2,3,,10,9,3,2,1,1,,1,1,3,2,5,1,1,2,,,,2,,3,12,1,4,2,1,,2,1,3,7,1,,,3,1,1,2,2,,1,1,,1,2,,,,1,2,1,1,,1,1,1,2,1,,1,,1,1,2,,1,1,1,1,,,2,1,,,2,,,1,1,1,1,,1,1,1,1,2,,,2,,1,2,,3,1,,,2,,,1,,,1,1,,,1,1,,,,,,,,1,,1,,1,1,,,1,,1,,1,,1,,,,,1,,1,,,1,,1,,,,,,,1,,,,1,,,1,,,,,1,1,,,,,,1,,1,,,1,,,,,,,,,1,,,,1,,,1,,,1,,,1,,1,,,,1,,,,,,1,,,,,,,,,,1,,,,,1,,,,1,,,1,,,,,1,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
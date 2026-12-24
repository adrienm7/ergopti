function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`de_kafka_verwandlung`]={"chars":layoutAnalysisCorpusTable([`12379 enritsahduclgmo,wbfzkü.väSßGpöAMBEVWZTFHK-D;«»jRLNUPI?\xA0!:OJÜCqÄÖ/xQ·&'Yy`],`-2,-1,2,,,-17646,1024,6989,2045,459,1489,254,323,26,615,703,417,44,343,386,332,329,333,54,28,285,150,203,184,39,12,53,68,14,44,82,26,57,5,,1,9,6,12,4,1,8,3,,20,36,,7,4,5,5,12,11,8,22,9,6,16,,4,,3,13,1,1,2,,1,,1,,,`),"bigrams":layoutAnalysisCorpusTable([`119eencret ide,i gnit us re bhsnasa d hmdhs s znonllad  ime at.ew  hlewianahn gu reunieiuocrmrleimGw  rkhgussvalhrfauh nvüs ltnSnmf  uelß arona  gtou en tghi ha tr hw;üBt r üoarrzregfräeeffkbu otrZae«Ghfr prMn Vkeiluü   zbfg knß-dr u AsdopßTztwö ShijvrzEä DnrdkäUbgrtä-nrWko lAHfmuSgkorsWooarltzVhoSZbeglrwAFbftö,HoPln FKäüoDbLnäefkloVhiKomfipt EpäSaelDnpstuFRafjmnwZdöögklmEMdimsühilpz?KRSklmtNTWbüLfsäAENWTEeen.Sgmnsu!:HMTen?AmMflrzö MfhnnBITgrÜßüNahhilä!JMVfhrttz   Kttuwö-HIWafmrstt CLgtuööBIdnnp»äö FHNbbkllpuBBFHKKPRRdefgkns»»üBHIekkknsuäDGUWdflmp»ßßääöFGLUabbdksstüAGKLOTaddgkkstv»»»ßöüAMNOabefgghhmmoqssuu\xA0»öAEFMNPRbddeehkklmrtz\xA0»ü EFRZbdefgiikmmmnprrtu»»Öß DDKKPRbdehhhijkmnprsstvz\xA0\xA0«»»ü2AEEFGGIIILOPPRTTUZZaacdefiilmmnopsstttuz\xA0\xA0»»»»Äßöü  AABBBCDDEEFIIIJJKNPQTVWbbdddefghhhhhiiijkknoppsssuuuuvwzzzz\xA0\xA0\xA0\xA0\xA0\xA0·»»»»»ÄÜ    &'--..///:AAAAABBBCCCDDEEEEEEFFFFGGGGGGHHHHIIIIJKKKKKKLLLLMNNNNNOOOOOOOOOPPPPPPRRRRRRRRRSSSSTTTUUUUVVWWWWYZZZaabbbbbbbbddddeeefffffggggghhhiiikkllllllmmmmmnooopppprsstuuwxxxyzzzz\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0«»»»»»»»ÄÜßßßßßßßäö`,`791nr h  edeei nsedc en aeswe teneuiiue  tincgugr,eirazhtelmlt gevSrlmagtisanG fbstrtm,h nkamtthsirifkienososocal, bmilueraA ,.csaeMBcds VgdlamZEtictWbzTzawlHoßFrüKmo cea uDbhhnoegcltrnfwaüllgr sli . eärhjfkukLaturoßhRo»trfsüooe-ufte-uprmetü uärNt, eizirrUibboahn rc.t ;mo sPdbeouhi,utw,efßf.blweöbeeaßuääunrslün«agrüfIaocspaiemukiöudosdaksnbiäpsrfadecelauwleüp,aüüüu,fgis,tialßögnufnpl reprg,ouaittagälrlaarnpzh«o.p?.b« äii;c«läosfpohJez.wäoceäöb,ge,küozd aöiäzvfhdOÜöö;mdöß,ihäa.d;hgöChiknkbclnc!rtAgtäloo,o..ölparuulülaunömn,öwDWliömagnüvz,ßuomusum.äIilmslüauhzguüimr?ßpliähov.;fzäbböGHNbpftäärk.?ögüdglo,ufl.w Ssc\xA0oüieiztw:o;bwkg!!aEedÄhiöwhä!h;kvh;fk:u:?dzKif.Öornäo\xA0wgq!bf,uknp j;?pa,GR,dwm\xA0\xA0IRäuü.I\xA0\xA0bauo \xA0raä!.ebv:uz;bz-wodk:kvuäAIMUmsrsdpQ·Nsu\xA0äKI\xA0bm\xA0EGseuA\xA0fuuEübükmvübö:?chv.pwä;c«vhüvöüaivärw.höü2FLNTÜ EJLOah\xA0&12q  ;«np/w\xA0/FGRdhERüHO\xA0LR DTcxß FKR .EH\xA0« T\xA0ü MPd\xA0NTUeu\xA0AEFUADEGZü LNPdfnp\xA0YZhi\xA0ü AILTUWÜäCru\xA0ShäCNR\xA0O\xA0AEO\xA0R I\xA0;?!fknvyäö!djpx«ä;?cjw!dwz«'jq!;x?d?hprvw!?hrwjaeo.:gs-:nc;o.aei ;bms/3CDHOPSUZ\xA0BFTVhjupC:;?afhwbm`],`-1,,,-3721,69,631,43,288,149,267,4,428,23,114,46,138,9,212,8,40,40,12,6,81,21,23,3,143,5,1,24,35,11,22,16,12,1,16,12,20,7,30,35,32,15,16,3,3,,12,1,6,19,8,4,3,4,40,6,6,6,5,2,1,3,13,19,13,1,8,9,8,4,1,9,5,3,5,12,5,1,2,6,5,9,3,8,4,,4,4,2,3,,1,1,5,1,12,15,2,,4,3,2,4,1,1,,2,2,,2,3,2,3,1,1,1,6,3,2,2,2,,2,3,1,,4,2,10,4,,3,,1,2,,,2,1,1,2,1,,,2,,5,,5,2,1,1,3,,1,4,1,4,2,2,1,1,,1,,3,3,1,2,1,1,1,3,,,6,1,4,,1,3,3,1,4,2,2,,1,,2,,,1,2,,,,1,,1,,1,,,1,,1,,,1,,2,,,1,,1,,1,2,,1,,,2,1,,1,1,,2,1,1,1,,,,1,1,1,,,1,,,,,2,1,,1,,1,,,,1,,1,1,,1,,,,1,,,1,1,,1,1,2,,1,,,1,,,,,,1,,,1,,1,,,1,,,1,,,,,,,,1,,,1,,,2,,1,1,,,1,,,,,1,1,,1,,,1,,,,,1,,1,1,,1,1,,,,1,,,,1,,,,1,,,,,,1,,,,,,1,1,1,,,,1,,,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,,1,,,,1,,,,1,1,,,,1,,,,,,,1,,,,,,,1,,,1,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`19eeii cedntdc  usd t ng ie t i ect,nsnls hbhwe za e r nGmiru reesgn raes maenel v ers mSniloa es ahb tdnae,ahu  ehln ht ,nndts,a crinoo alcenw nrauuanr g nreeilüaaaeirn hndeedghneiüeirr rwe e,ehi deruekoavfrdeel nü cinrhimtae nrf VbgtZew  eegs versaehir nn  .ehs ehuwMcdlrt iior ehtteiaelot ghTennk ,enrrtehnreeshhissz aeeeimnnrvw ,aiieert  bbehnsßegnr chrs efh  tuumnrt-irt.Derrtä cnnt delnstt aeknrst adeem aeinos eggirrsuß HVaeghmnuuez  cghirrt  dn Sdeghnntä   cgnnoru AZceghklnssehmmoorrrsssu  ,aeessw  ailrttwzäddeeginorrtuz Pen  .Wdeeeghhhjnssuuw    eekorrwßö  beeorww   Gcehiklmnorstzü   Vfghlnor  ,ehhkklr aaadeehmnsttwä  efgglnns  Uddeefiilmnnru ,Keffiiim«   .Aacceffhhrä   .BERbefiknnu  ,,;aaeehilrrruww  .eehlllnüFSabfmmmnrrstzü abcefhhlnnnrrst.FWdehhhmmnprrrzzö   defffghhhikmmnoossttuwäö   BSddhhjlmnnoopttuwßü     ,,,bddggghnoprrrssttä  ESbddeeiiilmnprrsstuuuzöö    ..;BFaeeefgggiillmnnnnnrrrsstuz  ,Bdeefhhhilmnorss    ;EELMTeefiikllnrsuuuuvä ,:ANadeeggilmmnnnnorssssuuuzü  ,.Daaddeeeeefgghhknnoorrrrssstuuvzß  AKaaaabbcdeeeeeggghilllllmmnrsssttttßü       HHISTaaabccddeeefghiijloprrrrrruß      .?aabccdddeeghhillllmmmmnoooorrrrsttuuuwß  !,DEGKWceeeeeeeeeeffghklmnnoprsttttuuz   ,ABLNaaaaabeeeeeffgggghhhikmmmmmnorrrrrrrrrrrstuwöü       -.HMRaaaabbeeeeeffghhiiiklmmnnnorrrrrsstuuußäüüü    ,EKNZaabccdeeeeeffffggggghhiiiklllnnnnoorrssttwÜäö    ---BCKWaaaabbbddeeeeffghhhiiikllllmmmmnoopprrrrrssttuzäöö    ;AFJLMSVaaabbdeffgghhiiiiklllmmmnnnnnnnnnorrrsstttuwwwwwwzz«ßäüüü       ,,ABFIaaaabcddeeeeeeffgghhhhhhiiiimmnnnoprrrrrrrrrssstttuuuuzäü       ;AEFMPaabbccddeeeeefffhhhhiikklllmnnnnnnnnnnnooprrrrrrrrsssttuuuuuuzzzä         ,AADDFGGHKMNSSTUWaaaaabbbdddddeeefffggghhiiiikkkllllmmnnooooppprrrrrrrsssssttttttuuuuuuuuwwßßää       AEGGIMRSSUUWWaaaaaabbdeeeeeeeeefghhiiikkkkllllmmmnnnnnnooprrrrrrrssssttuuuuuuuuwzzzzz«ßäöü       -.DSSWaaaaaaaabbcdddddeeeeeeeeffgghhhhhhiiiiiklllllllmmmnnnnnnnooorrrrrrssssssssstttttttuuuuuuuvzzzßääääöööüü                ,;;ADEGHHHKLNSSTTWWWaaaabbbccdddddddeeeeeeeeeeeeffghhhhiikkkklllllmmmnnnnnnoooooopppprrrrrrrrsssssttuuuuuuuuuuzzzzzz««»»»ßääööü            ?AAFGHHKKMMMORSTTTZaaaabbbbbbbbcccdddddddeeeeeeeeeeffffffffhhhhhhhhhhiikkkllllllllllllmmmmmnnnnnnnnnnnoooooopppppprrrrrrrrrrrrsssstttttttuuuuuuuuuwwzz\xA0«»ßääöööüüüü          ,--..;?ABBBBDEFFFIKMMRRSVWWWaaaaaaaaaaaaaaabbbbdeeeeeeeeeffffffffffggggghhhhhhiiiiijkkkkkklllllllllmmmmmmmnnnnnnnnnooooopppqrrrrrrrrrrrrrrssssssttttttuuuuuuuuuuuuwwwzzz»ßßßßääüüü              !,--.....;?AABBBBDDEFGGGGHKKLLLLMNNOPRSSSTTUUWWWWZZaaaaaaabbbccdddddeeeeeeeeeeeeeeeeeeeeeeeefffffggggggghhhhhhhhhhhhhhiiiiiiiijkkkkkklllllmmmmmmmnnnnnnnnnnnnnooooooooooopprrrrrrrrrrrrrrrsssssssssssstttttttttttttttttttuuuuuuuuuuwwzzzzzzz\xA0«««»»»»»ßßäääöü                !,,...;;;;;?AAAABDEEEEFGGGGHHJKKKKKLLLMMMMNNNNNOPPRRRSSSSSUWWZZZaaaaaaaaaaaaaaabbbbbbbcccddddddddeeeeeeeeeeeeeeeeeeeeeeeeffffffffffggggggghhhhhhhhhhhhhhhhiiiiiiiiiiiiiiijjjkkkkkkkkkkkkkkkllllllllllllllmmmmmmmmmnnnnnnnnnnnnnnnnnnnooooooooooopppppppprrrrrrrrrrrrrrrrrrrsssssssssssssstttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuvzzzzzzzz\xA0\xA0««»»»»»ÖÜßßßääääöööüüüü                                     !!,,,,-----.;????AAAAAAABBBBBBBBBDDDDDDEEEEEEEEEEFFFFFFFFFGGHHHHHHHHHIIIIIIIIKKKKKLLLLLLLLMMMMMNNPPPRRRRRRSSSSTTTTUUUVVWWWWZZZZZZaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbccccccccdddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffgggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjkkkkkkkkkkkkkkkkkklllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooopppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvwwwwwzzzzzzzzzzz\xA0\xA0\xA0\xA0\xA0\xA0««««»»»»»»»»»»»»»ÄÄÖÜßßßßßßäääääääääääääöööüüüüüüüüüü                                                                                !!!!!!!!&',,,,,,,,,----------....///222::;;;;;;;;??????AAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBCCCCCCDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEFFFFFFFFFFFFFFFFFFGGGGGGGGGGGHHHHHHHHHHHHHIIIIIIIIIIIIIIIJJJJJJJKKKKKKKKKKKKKKKKKLLLLLLLLLLLLLLMMMMMMMMNNNNNNNNNNOOOOOOOOOOOOOPPPPPPPPPPPPPQQRRRRRRRRRRRRRRRRRRSSSSSSSSSSSTTTTTTTTTTTTTTTTTTUUUUUUUUUUUUUUUVVVWWWWWWWWWWYZZZZZZZZZZZaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbcccccccccdddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffffffffffffffffffffffffffffffffgggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkklllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppppppppqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvwwwwwwwwwwxxxyzzzzzzzzzzzzzzzzzzzzzz\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0«««««««··»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»ÄÄÜÜÜßßßßßßßßßßßßßßßßßßßßßäääääääääääääääääääääöööööööööööööööüüüüüüüüüüüüüüüüüüüüüüü`,`91nrcedhiideehudncesee,ednnzeanesht  iditgteeamwuui,n sirmteniergioeG cieaer   lbeh ,ssicgmtrsmnevtrew,eenn bacvwstenseeS tga t uah g.ncelihr ia  nfml  ne  drshscnußnet Bwea d trurgb n egse it i ehen rbelto  eghes rwhs aihe nlu  esaeeiireZmnsatGore nhomgV uMü riolr teuk a  feth -.e   egllrzhe ütosem  e sei  t remnh euTg  nea n ien lcsis  Aneli,gatce clhnü j ü Sd nsanee-tia i    nfk ;.Eure   edr tai  vma r Dslesr W aleisen Ueesc,aa rßluSkkeee n Hha Wio etkzutAklhe  mügZbehn äuo  orleunr lu  trgt«rrr,eoHSulaa retc   i s p.rr iArwiFb oi  te  aeeaartaVikm rod  ienewr  h ooLfzeh  nöt  ko tesFdkotume nbKi    loeeghlmr rö zo lähEPnflsc b KVn airtdnee ziek ol,elnr  Sbw urhhifr lefDno erüsronl ieDr   nrfnaga orsäüRj mrlabighaamaa isaaagserFhrhlrtäd  mhupe re d  i  df dktwgMRw nanüt nona , ftttrüfunfEZree ,lsa,ödsrßfizfi hKLSTh   iel  rt bi oä uasrhslte a tnnso teeh    hrurrAENb   eed isg eint l   adg el eäslgm e  gelnrb  alk tETaf iseaahuoesa ice     orr  uune;h sna eeeltfa optfgserWf  efn   mntßaetaleaecr  mu atwnsoo HWuaghpteeh gnrsw  s r lsüü üiz  . eiiehMNTimooaäceiruuekk ibfu .eele ße  fttüß MSefot««sulhh orsweeoregls   pbgmrs   aoezlnsa,MT« aneroh flnnnprtuitäleu atgpo  aeünndBÜö loaalmtuu  iklt e  erklrel   imzb  hilpstwzöizfercJKMVklp- aoe altae  hlsirenugnnl  t  e   ;hn e  ffeubrrNWgg söeu,hthh dhinw elz eklu wglßtadä ktznseesä;subnbBCIz  ,ehae mrreel cbeißlr .rtlntaeftä   iülref fssvetafhwdhßIILs nraeötinrt,r  .äal   enos  u  e   ,fgght  wäiogzö aaiiuö    lgnnHHRblnr  rluhbruß k egklrsö a eaeeuwz gnt   tülaabfikmrsw et,ew  ftuutABBFHK» nrailfheshk e   gkilteesält,e bl   .??befntästr defmmuw  p r  ,bdtiuwlBFGHPaar» bnaareeaüuoptenannruu eeaeerubdu ln  e iglln greinä dfl  lreräafhkntz  atu  norr ffgmprreiilhtILNRfz»rrermeuophnai  bfhpeg  efnnnnwzmrmtbff stu aet  edmsssu sfefikrsu apw   ceflnsso eeiu  hctGLUWdkt  itta   cmnrßeik aenu,glmnssßsürtnnnröünrrtß. .eeglm ääddituwö gt ,nnsu    hptzäailltuu hmmnstöuuutgnrßlpthrAAFKMNOUeekpppv»   tenoioöoiuptrriuäbdhveithk .;aaaü?bgllmmruuzß ög eln e  erdeenälst!erväü blnrrfprt alnruzü ahotmt  .fgkmmsß uuuuu  DGI huhrrDFKMRTenz»»» cpleiulreiäreterruflnt   aersuhhk  aerrs :fhllmort    aeft  aademowznoerz   ellottuzö .agi !ddefknoswrrrrtßaaiilrbggglnnrszää  es  ehhms  fmmnnrsaeltE N rrcntfglßFOPRZk»»ää       neeiruieoünloöiöaieei   bbglmprrtuuzootzu fghinstw   aarsuuü;finr;loröü  befe   ert benotäöü  ;iäüü bgghimnz ,flsafru !:abbddmnowäü  imss?adeot  bhmnrsttwßioä eeA  beuudstADEGNPafmp»»»Ö           lraaeeaeiiaaelaaiaeuäüaäheaeioiomneiiäeu bbfmruehihk  aiu  addeeffgghilmnnpqrstuz ftzä  eenrü !agmmnorrtwää  ,dfmnse ainsä llnu demuuü  :adehkklntü    ghlrrrrap  aaaefggmnptwz    ;aablrrt ?bbehimnoostuzzääü dfglmnnssaa    aiwR   KWWew  gnsglDGKPRZZahhkott»Ä            nnrurahrr\xA0aeloüeuaiorräaeiaaauaiioähouaeeeiooomoäiwä  ,bddggmnrsttß   .eelhkk   alnwä  !beeffffgghhilmnrrsuuz :eefglrst  aessü   .eillorrrstöü   mnssstttttuvaeu  bklnortttwüüü   ;adfiloosuzaeimnottz -dffghkknrsttttwwö   ghmnrrrsaeeeelpt ?bfggikknorstttuvz   ?aefmotttzä    !!aaafiioossstttääü    cefghkklmmmmnnprrußa   ,etuäAI ,HSWdifb .slmssfsßhmnrABBBDEFJJKOPQTUVWbeefgjkorsttz·»»»»»»                 nnnnpu\xA0aeeiioruäIaeerubhmrrrrrr\xA0aaeeelllüeuiooouääööIhhmnnnsaanoüaaeiiuuäeeiiiaeafraaeouüaoptaaaonnrEoeuäüiuuuuw   !.bffffhkklmnnnprsttuzz  lsstwhhhhhkkk      aaabgklrtvwäü   !.abbbbbddfgiikkllmnprstuvwü   .aefhlmootz   filnstö     :abcghllmmnnorrrstttuuvwäü      efghkllmmnnnnnnrssttvwzaä   ;abchhiinoswääö  ,bbdddeefgikklnossttzää     aabeeffikkmmmooppstäööü   addfkkkkkklmnnnnooprssttvz«   ,bbfhmnnrsttvwßaffffhlouü   addeeffgghhijjkkkkklmnnoostuzzzöü   ,abdipssttttäü    .:aegklpsssuvwwz bbbdfffghhhilmmmnrrsssssstttvwzßäreioöö    eituuuü2FLNTÜ    AAADDHJMNSUeshrfb     bdfhhlmmmrrtttflrbhlnprrstt       &12BBCEEEEFGGHIIJKKKKKLLOOOPPPPRSSTTTVVWWWbbbbefghlmnqrsttuz»»»»»»»ÄÄäääü       «                  --;  np/w\xA0\xA0\xA0\xA0 /             «FGNNbbdhllnnnnssu\xA0ERaaeeiillorr\xA0\xA0üHKKOh\xA0LRaeeiioooorruu\xA0\xA0 DIIIRRRTclnx\xA0ß FKReilorrr\xA0\xA0äääüü .EHaeelu\xA0« Taaaaeeeiu\xA0ü EEGGIMPdnnn\xA0\xA0\xA0aaeeuu\xA0ANTUaeilnnoru\xA0äööAEFUaeeiu\xA0\xA0\xA0ääAeeioäüüDEZaaee\xA0\xA0ü LPbbbdfhnpr\xA0YZaeehilorr\xA0üuu AILTUWaeiou\xA0\xA0\xA0\xA0ÜäCeeiopppru\xA0   Seeeehooruu\xA0\xA0\xA0äCNRmmmnnnnnnnr\xA0Oo\xA0AEOaeioou\xA0R Iaaaeiiuu\xA0      !.;?bbbdfgghkkklllllmmnnnnprrrrrsssuuv   !aaabbefhiiklllnooorrtuuuvwwyzäöüüeeehhhkkk      !,aabdeeeeeggiiijmmnoprssssttttuw   aaaaabbbbddeffgggghhhhhiiiiikkklllllllmmmmnnnnpprrrstttuuuuuvxzzz«ßßßßä      ;?aabbceeeeffffhhhiijlmnnsssssstttwäüü        !,.deeefilnooorssstwz«ää     ',??aaabbdeeeeffffgijkklmmmmmnnnnooqrrrrrtttttääööü          !.;bbbddeeffgggggggkkkllnnpprrrrrsssttttxzßßßßßßßaeu     ?abdeghiklnnoosssssttuwzzöüü      .?abbbddeefffgghiikklmmnnooprsstttuuuvwzzzzzzzzäääööüüüüü      !.?aaaaabddeefhikmnpprsttuuuuwü  aaaabddddeffffghjkkknnnopprrsssssttttttttvvwzzzzäääö   abbdeffghhlllllmmmnnnnnoprrrrrsssssttttwßß    .:aeeffgiillorrstuuuuu      !-.?aaabbdeeeeeefffggghiiikkklmmnoooooprrrsssttttttttttuuvwzzzzöü   :?aaaaabbdeeeeeeffffhiikkklllmnooprsttuvvwwwäöö       cefghhiklnopprrsssssssssttttuuuuuvwzzääöööü ;aabbbeeffggggggghkkllmmmnnnnnossttttzzzßßßßaeiio.aeeiowwäüaei    ;aabehhiiimsttuuuöö       /CDGGHOPSUZ      \xA0  AAABDEEFGHHHIIIKLLMOOSSTUVWaadhiijmmmsuprC\xA0\xA0     ,:;?abeeefhttttwbcdddffgghhhmnruuußßßdddhmnnnnrrssssbdffghhhhmnnprrrrrrrßßß`,`17  h e ne  rtnidhnirr nae,unu i eeddcecee rnr a fh idecee ggnnsoernrshtilr sseeerad ectheme  idnotene m d.wetheitei or,cae sd usnwae  hslelewebee   sanus ie,er kgc nleueerßSede nn eigwiatsamescdsi si enlerdgseenah ootSunnnwn mzznttirgmriiaecnaenh dzrn eagrubDte adatntesnusüdenh-  aennelttte nrzctieeumv t sm ml   mwlrütMgtrnntSeroitkcssmhuasil sgehwkhe,ecsezretogt lec. tnnEevVbzdrtA  rrk vaulu,heceimi nwidistb seoTrifsch enrrtk lcKctemio lißG ieärGeecGg,e ntblirbBbmheeeii;dtrslnngihßngfinGgiilr eau rlaeeisnnag hewfgaeZf eesmnoegalAhgBWthizbtshmüeseceuHwneklrnnnäaAZlMhreawsabgdn sWukZ nsrrarenerTdeosmFvwemsrrr ieEfrBelvirrsrbnethflzaoda bb etgiVignövpb rls esaiuSgtsädeeu ttaeh»t ctzrniFereihodka iutuTt thrüaWa.agsg,emmsrsSlaucge ide imnüsf HMaahrsIaihibmgFK, Pileelaeügkleh hub,mg -fzräorergfiuesii ot  glcdeemegsdrrapaöbgnstiesoiL eHßnhctceoptilvcl am ßAlrheVubeidsetrlarGUedneVmoeumnz,d VERhitFuaksngiiü»inRtsetteeGpgem,nrmesn ingttlgsnanhmvbdhvltuz»fn,, mz kfZ itisodffiü, e eiifNrtamzkeüw nf,fu thk,AWemL uascmgsäasn me  wuuuzm,ogwaGgsitcsasseBK lhelrliuiröbdnnhssbbmglsbnregs fm di eBEeirbeiootlfa  cte.nGrüpikllktesoNTifea zsKjrtgi desn ee tstlarkKad?ahpv,enintlnnn eecSku;c,beobflsducbms ne-focri ivdöeüi,aEuwrtueRüiceeisaißndzlphaööiräa,MurisrdülhLjnaieazznsfläzhejpusZt o,btfkrs mrfleäuäksrbs eezüfaaßgöelüuhteütkake  terrtfls ,sic äßezelhhede wesnee.fdkokh  eeiin ,.tczube,nHPRcgiwit- apo,oreeicntcniuubehbbeotüz elr lbafldc.lihugMzlPoü«a.lewwLiugrelrlchlßnhaurmtedfiouaoäaGHmißr rßed.tiaa,äafuhbör,uliee,uuLft,bcafrottat,elmö«moHmm efzlarluüDagsltafltiögr.DUültgo,hselcs hb uWNU« «abt,rheeeNnda ifäAWeGiiw eezegaliuoölcrüIjss nüdwlcnteoitncsugps,mmclänlrnaeufm,jcudfideaht umroabdemnatsläad,uHRß.njüicuänittmtfzcngilemuoaooAbkru nhrirgseamgenpueSNrr!luwaoeaautefsa,nnr,nkv,sieipggtlptfsaucD,aertSk ftk,a drugh»GehtaämuüüuuHnrurdiuk,fktft,oguul« süm.u,tni.ailsnt;drie v cmt,äldß;ututätl tD«etägEFMjaähuugsaelcmgrepm.rlfkt leuilfis,ptüläähhbhuflröWüGiendtlfhmeraaeornn,u,oen dzj  dvzr tr.f,pücdulGreüm,,shuzriieudcit  ,uecteatafl,iü prousrtfTce,mäaGu ..edtr g,.dlwUfarcansemcuoiüiomöiGNSWhfegnneiildddüpaäg eemaiucoocn;gwMühzai Ü tözädb;.bhmnß,alrtnseb,räuwnseugkwkgmgiucetb hesD«.w.  amae.abc ,nrctöäianräasne cgUo.t-o?aee,töä,.frsfgho,\xA0dungmkezetleireöwneirurswVZwDdfrlungirß angcccegrdknwsz,,pf;m.krudtiu tügohohsugvzcuo hnl aeüe äcucsFa tomain,oirap.r.ssgDü ehdtÜrruaföiwa tziciueo« mal rl;hufnrütacu«secr,Bztaga,z,lebcmcehlluwostßetecrhlioßöoeHdwfG-agBKLOÜmIlznugnmclnnsfeaungufrhphnluhn ec iclnhrel.tztzlaalfkHLurmopr unsfs,fu,mmfpau:ma wJtrihkü.peülo«geiumf.mbunuin itsb,ngsnatmokz,sUec,nthCO rglöasougnhnuv,idehiültCUbkßfültöülüül-CNP ntroeugS ae:ioaa lgähiugtnprh,esnvbh lhisvhtu\xA0DauoairagvekcetoünuoaätuüiriäsrESpFJTfgjlnUnttßorefwRunaltit,eneässhcchlsrceccrsltgslchlndlrsihSh«hitls.vne,o,bmv qzabhuFPTbueicJP ,,i,.:insilvii:!?zfzek hi aaäcsloßahlnBHä«.lszßahlcmplSZuerhmp.dglämig nGeaeoisä.;rähmnflm culmocpemußtg ic,luI riä;obo.e,abtüaopfkmrei,!;pzs klta eI oäfäuou.pioagusaäIJO«rcüäw;vzemAEHW «dlmactfß.el.purutafrüemaulouaafnz?ufetnstmnz m.ph\xA0\xA0E eeeacfuh petesleetms.su\xA0äImäeuäbfuurEüoluuüuäpoäeüa JKMOamASADMVGhmvzÖS-GNS fkrpcGllmetgitrEßmsererpdilmnrIhsrtuauähmtmlstsltfr.mnmfsztfpolbcßdnvnsclsnsßmirlehstcnhufäöpstnrwsRlttsrnfkrvefgv« w.orüi efa!.hhs?lu,iwfnüeä,e:?chv;ci-AUVZp,.faünoueeemnIäö««mhiosulääi.wlr;öbäijwiuoäbfow«te,öuans.eGRräboiw:nELMSZ dahüe.b;ä.hhjzä ?lnsteödbAGMTgw.l.e ,sak-:?hvütiwawrii,hmvw dehaegsöp efurFR«et,kv.;tusio.eh,c;a fg-Cjop te.:alneraiunreoc.cbcrJäö!btö,hinrueä?löügruibwhnit,-ir«,.a,öetk,,fio.z.aouiirlrOäöp.äaeruiouößau bräööüiolv.hd.owfst»Ä«uerküap!?ksgßBFRp« p!läofastreei,o lsiblüiotögi;ikämu;dikmp.hieat,leddnlrbklw,c?bczn\xA0\xA0\xA0\xA0\xA0\xA0AGowbcniuiaueinsongtrSbjzüaieitfempkz iztblszenfsöeilCDFGKLV 9\xA0ERObcxßREuüds\xA0AUeu\xA0E\xA0dnpahiüäruh\xA0äO\xA0EO\xA0uyöükäötüäüuäühöröBEFLTUjhpcntpBDFMNTW,BdEFIRTWZäöIWijkn»;« 1Regww2/23w/FHKVbhküBEJMT,K DZfwj!ethlowcttNIÜhrhknsaäsaeAÜr NTPaHUUbgurscnpräü , EVR MP LWSkegi bV AAdrülioä Fdhunr· DTbbtülS\xA0& brstlmuehEtD T.HIAZektv GP?n tcnÜFE RrisiäösünUlcpGIFNnekpmAEFnuRdtedrdtLR hsruDGsbFY eset!lftLRIuiroeäliüZnaä·NGA CAncesm ELTCnHrutblrunmTBKWCalmuedtucr AEtKGTfgsaehmnoztRNmENILglt crOIKGchrueghnIAbozöü «  !blr,.g.,at.;aiz;k;ilwi?dgil,.ahieGwü htuervaigßouäöiagmuü.csteoä ersch ;d!'q?bdBEIOÜö «;leä?aehwaecszeaoin.o,cei ,.icoOQ»bdntu.kzüoü.;u.wzö bgkä!;krzeäühkoruvwfnsu-rv«su-opä!;h,ailriaaiü .;btr-BMOrö   ,erh!.du?iosaeifxäöuai,aekps;?gangß-AKMTZjt«««pqäülguälsßubgs;eu bß-IKNV « «hkmerr;ptvalrüaralr?.?ltü!;jsdtu;bdop;fhtämßfhpBEJKUhjmov   ,su,bpvru;afgilnael.u«öap,eimn.au;?pret,.bhilthscFblrü«lurmritoueocl,.cgscühieiprs-GMSWZ« dlvä!mdx,.r ladzsübeo;wbtee:a!ltftßeobdhimotwhtßcdfhmprJOrtÄä«« ,gkrsa ,!srekalo lofahcfhreßÄÖ ,gliadmnc.jru!iä.lä!;btafaü.?gov.;dikozäaoi,aoödrudotü twub r..tafkpsbep.iouzfp:?nru?hlrw.?owe:aahnzn/ß.;hsdgouäsioesnrtoäJQq»ÄÜ  ««hlvtua!.bkzß,insuüübkr,züuru!dfmnofhku;wö!.;bmnowzöbßio,;ahmtpÖä  !.bklili;bku«üailröosnoraeieaehoio:lreoaoünhnLMUVZäöhdürmorlöäg:uöü;bdipruvw!drzbdfstoäsüdhcdnbT drbnrlsnw;alnr«ä!lr ä!hw;iwzülnw;gno ai.?fwlnnsspm,tgc.wntn sJfor puosaunpsut;ü;nugs2BJTVW»\xA0\xA0\xA0\xA0«\xA0\xA0\xA0\xA0\xA0\xA0-FINTh LWdhui\xA0hnruauöhmsiaia hcoomeobleohmeaeöcnfmKCNWZfkt«  «rr,.mee,.rsoekeltcritaszufrbeleltelslt.lstiucitutituu ,jutgkp;bgkrtzilt`],`-1,,-1838,84,577,209,38,47,8,153,23,14,5,2,5,16,7,21,49,32,7,4,11,5,23,9,6,2,11,14,4,46,4,2,,5,3,19,4,21,7,2,5,2,13,8,1,2,7,1,4,,2,,5,2,1,2,5,2,,5,2,6,1,,1,5,1,2,3,,1,1,2,2,,,5,2,1,1,3,3,3,,1,,1,,2,1,,1,2,9,1,2,4,,1,2,,1,1,2,,1,,,2,2,,2,,,,1,,,1,1,,3,2,1,2,1,1,2,1,1,2,1,,1,2,,2,1,1,,1,2,,1,2,,2,2,4,,2,1,3,,,1,1,1,,,2,,,,,1,1,1,,1,1,,,2,1,1,,1,1,,2,,,,1,,,1,3,,1,,,,1,,,,,2,,,1,,1,1,1,,,,1,,,1,,,,,1,1,,,1,,1,,,1,1,,1,,,1,,,1,,,,,,1,,1,,,1,,,2,,1,,,1,,,,,,1,,,,,1,,,2,,,1,,,,,1,,,,,1,,1,,,,,1,,,1,,,,1,1,,,,,,,1,,,,1,,,1,,,,,,1,,,,,,1,,,,,1,1,,,,,1,,,,1,,,,,,,,,1,,,,1,,,,,1,,,,1,,,,,1,,,,1,,,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,1,,,,,,,,,1,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-1929`),"bigrams":layoutAnalysisCorpusTable([`ner
,


.st
dh






m

g


u













f
«ß



l

i;

o


a-
b
z


?k
G:





!37ANR`,`


s
d
a


e

wgSvhun
im
Gbz
A»kFVfDBKMWElZ
T

PUHN
tü

jr
o R

I
L
-Op

Ü

CqÄÖäö





`],`-339,83,2,85,14,2,21,12,1,11,10,1,10,2,6,6,4,5,1,,6,,6,4,,1,1,1,,5,6,1,2,,3,1,1,1,1,,1,2,1,,1,,1,1,,1,,,2,,,2,1,,,1,1,,,1,1,,1,,1,,,,,1,,1,1,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`eei.nc

nt
in

z






,e


h
nn
ae


no
en

n

a

orie

eenrr
t

,isdnrr

,elnnrrrt





eer




,,dennrstu


aeehnrstu«
eeehinnrrssu








dgnnnnnrrsu







,deeeghnrstü











-aeefhhhhnnnnnrrrrrsttt











,,.adeeghhlmnnrrsstu



















!,addeeeeehhhiknnnnnrrsssstttuuuzß




















,,,,,,.bcdddeeeeeefgggghhhhillmmmnnorrrsssttuu






















,,,....?EGIaadddddddddeeeeeeeeeeeegggghhhhijklllmmmmmmnnnnnnnnoprrrrrssssußß





































,,-...:;;;Eabdddeeefffggggghhhiiklllmmmmmmmmmmnnnnnnooorrrrrrrrssssttttttuuuuzz\xA0«ßßßß



























































































!,,,,,,,--------........137;;;;;????AADDKNNORaaaaaaabbbbbbdddddddeeeeeffffffggghhhhhhhhiiiiiiiijkkkkklllllllmmmmmmmmmmmmnnnnnnnnoooooprrrrrrrrrsssssssssssssttttttttttuuuuuuuuuzzzzzz\xA0««««««ßßä`,`nre
dhdu,egn.adueszSess
sGhdta

vs,vaienw
g
b
nsr
wr
tmBw
.

,a,
s
gte



n

s
n



ADEFmü
i
SUVhm






e
mPmsn



.



n


em


s
,fAMVWeghij
e





eor


GZbfv



l





r
 AAVbegkkmt-ß




,r



s



n



DFHTZdikllnu

«l

f

nee
;
t

t


KKKSSZddfffglrsw»»«
m
,








.












.
nst
-DEFGLMNNRSTWWbhikow»






.k












.

.ms
.




m




.


g
BHHKMMRSSTWehhikktwz»Ü

«



«r
.
h







a









tß


,



ßae
,b




.





?zßt



r









ADEFFFHIKMMNNNOPPTTUVWbilmnnortz»»»

,






sge



be

e








r

dn














t









m






;sz



.eG


.e





 ABBBCDEEEFGGHIIIIKKKKLNOOPRTUUWaaaaaeeeffffgggijkklmmoooppppqrrrsssstvw»»»»»»»»»»ÄÖäö














«







7











RauA
GN





,u










.;



;



.t

s




;ls





.fe

,st





t









,t





!:



bf






?f











a







:o






eß




,3




,

t`,`





en

e

ua
rcucieid
rai
ndso

elh

as

ewio
»e
s

eiS
ga
b
Dts


aenAaaa
S
Sgvsuirribd
dtneiauwszkvw
e
rea
bhaV
aas
uMei

Ahi
s

buaonaemed
FWemuh


 GSeirüieamw
esiVed
E lnolsroöur

Kgddu

GKfn
Gbuz
gghnaeeüuuneaiomhv

hk
ug


T
A
Gn
bIUaloeoeoraerleipäAW
i
e
AFWZfewzd
BZblzPmFKdmuv
v


e-eialeiouüiieiaäsrhoHblmno»N

StwBTUnuvsdgv
mv


a
SdeNP
EfkBS
iwe
WoaäreoaapratoöraliueKbkz
AEG»



s
BGgmnruv
DEGHPRVjtü

ahm
Gbhi


d

BFKVi
DEHMrü



MToü
PViwhdsMNZrulluüiIäaöaeiralaehiuicäüeäfoawGNUgt
DHW»des


Fkzl

nz
bfinwflnB
sz

GHLNUWZbsv-ORUo
afsBFHWZlt
LZfvbfz


dlmn


sGu

BFHKOTBparühobnsäauo.hmninöüiübfeeomrächmrtblwiläöinälanuooöbdpaefrueuüuäöüuöüDELMSVehmuhfnfEFMfjräüSadkmuw
MRSTUVZÜ


Gauw»-MNT








adgnu

bdehuwIblqö

NpÖÜ
abvw

sü
BPjkt


FHTaeh


gu


ijnsuv
DEMRagjmnz

Ljpt»Ü

hilm

-CKORjr

ADMNUhklruzÄ

TVjkmpü

FHikpzü

agvwz

GUdru
ah
`],`-220,43,82,7,3,3,19,6,1,3,4,1,2,3,,1,3,,,2,1,,1,,2,1,,1,,2,,,1,,,1,1,,,,1,,,1,,,1,,,1,,,,1,1,1,,,,,,,2,,1,,,,,1,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`eeisanieshrdlddechcgterutensgatiawuhingvsrrnslmmeilnreemiebedeahauoaenwsukfmtbsierrbllzfetaiwlourngcralgnahaawrolbkdiseckrrnnzieuaheheosttceonihbuvbwihwgscnrgzadsipsmtznuswfimcwvutntocggcflkvauvrrwgeltaasthgfchdgffembuhislgeogaogsbhbwrdtoodrmckrzktiofbdtofdfkaiooizmgluzotaznhtvhebcgabipsljmhkwupbmdkolpuhbsucuphgrinpunpfbsflfknuwgzllpdkcrbkauncrghntsclzbbhvkadczdfdgonuorpktmcvkcetsfpopicezzljmvgsvczmhpomwtmwjafbvtonrvblbjizndnvwah-kkicdlpzgtvupswjjbwmchvozulugltdurpfdfzkkvvizvmmjvdhhphodpzkfzmojksjmwlsinaqkjvdpvsricladwboudwuflcvter/hjzmbbzzdbffnkwcjfjizvppwezvpwbqghtpffqpnwgjkqxr.-.;accfgjlopqxy;mqpmj..aacjlnoqttuvwxxxy/jm.cdmopqvyzk/qkwv.djjjnuvxy/q.;aclqx/;efgiw;hrs;/v`,`eneeeehtheeeern,entnesndnrnnetrtsretncrritgrcntrdrctiilemhrosanrfgehchertnen,ils.chnsimngtrlntnhrisnughgsli,dsstgeemgaulioa,le,mrc,blkhtlgwzlmistneslduitmig,iizcgke,lsraishlch,ttsiuasooasrrmni,llddlf,.maocahtrbh,siwcdcgfuuc;fbbdwwafcgkgmgrtmiarfnahamal,dugiut.b,ius,dbatzukg.cos.phuzug.rdktsdsclouaupaftzho.f.mnmm.zbl.oi,,fmdh,pu,uhm.aacmbwhpbfgpfow;bcockmzmfo.kakcl.odkkzklpdhiuf/fkdscc;zvu,zzfgkzadl.ku.kkkgud;ofobw;;hba.eofzdkwfw;,o.w;zph.;zzo,;.hnzmubpubk;;ppl/owwz.fbddgcbpodz;rfvvw./pbgwkkpo;mzv,mzv////e;gk;d,pvv/wvpap/vw;/;/ppwj/wja;bqvbz/;f/vbwvczs-/.f;p-v;/b/m/-vmpwrpj/v/wanqe;g/j'qxqkxyvosiwplwwitd'xyojqvd-jqjvdetg.l/p--'qbuvhjvpn/o/.q.;f-jqrtgtn.-j-gzdpqv-j-gq-jdn-`],`=2317.12890625,1890.28515625,1585.4375,1365.953125,1346.58203125,1315.0859375,1289.30859375,1228.77734375,1228.18359375,1126.9921875,1056.29296875,995.49609375,966.984375,874.1953125,872.71484375,856.91796875,829.37109375,800.56640625,799.0546875,787.01953125,774.95703125,769.828125,767.97265625,764.18359375,726.23828125,715.63671875,706.203125,702.63671875,698.66015625,677.1875,666.45703125,613.875,596.375,589.80859375,570.2890625,564.1015625,560.71875,556.93359375,511.05859375,502.52734375,492.2265625,475.375,472.5859375,466.77734375,466.10546875,464.37109375,463.48828125,454.91796875,450.18359375,449.99609375,446.578125,445.10546875,442.95703125,441.08984375,438.23828125,436.06640625,424.2734375,423.84765625,409.421875,408.8828125,408.8203125,407.13671875,406.41796875,391.5390625,391.07421875,388.87890625,383.9296875,377.41015625,373.390625,371.22265625,353.28515625,353.07421875,349.734375,338.3671875,330.7421875,325.6875,325.5703125,324.125,320.0390625,314.39453125,312.34375,311.7265625,305.55078125,304.3515625,304.109375,302.65234375,301.46875,300.83984375,300.81640625,297.82421875,292.24609375,290.81640625,281.91015625,279.3359375,277.18359375,272.8671875,270.79296875,267.92578125,264.9921875,262.359375,261.015625,255.82421875,250.49609375,248.66796875,246.98828125,244.96875,244.51171875,243.03125,241.39453125,236.62890625,234.1328125,231.66015625,228.859375,228.8203125,225.3828125,225.32421875,221.83984375,217.890625,217.796875,211.54296875,208.40625,207.5,207.24609375,203.14453125,202.68359375,201.6484375,200.57421875,200.125,195.9140625,195.56640625,194.09765625,193.26953125,193.09765625,192.9296875,191.25390625,188.52734375,187.92578125,187.05859375,182.79296875,181.7734375,180.25,178.90234375,175.92578125,175.90625,175.80859375,174.265625,173.609375,173.14453125,172.140625,170.6015625,169.7265625,163.953125,163.26953125,161.1640625,157.1953125,155.55078125,153.30859375,153.24609375,152.15234375,151.25,149.171875,148.7890625,148.6796875,148.48046875,148.29296875,147.7421875,146.64453125,145.921875,145.20703125,144.8359375,143.34375,140.21484375,139.1484375,138.3984375,137.9765625,136.98046875,136,133.8828125,132.234375,131.58203125,128.57421875,127.93359375,127.578125,126.76953125,126.03125,124.40234375,123.7734375,122.8515625,122.796875,121.3046875,120.01953125,118.8515625,118.63671875,118.578125,118.30859375,118.19921875,117.6484375,116.2421875,116.05859375,116.01171875,114.859375,114.43359375,114.1328125,113.5234375,112.40625,110.609375,109.40234375,109.1796875,108.92578125,108.50390625,107.2578125,107.21875,106.5625,106.18359375,106.140625,106.01953125,105.92578125,104.2578125,102.6328125,102.1328125,99.5,98.08203125,96.00390625,95.55078125,95.28125,94.8359375,93.875,93.5234375,92.828125,92.77734375,92.40625,92.3125,92.03515625,90.53515625,89.1484375,88.9375,88.84375,88.41015625,87.9921875,87.81640625,87.80078125,87.69921875,85.62890625,85.37109375,84.4609375,83.81640625,83.296875,81.44140625,81.40625,79.5390625,78.6796875,78.046875,77.76953125,77.75,76.734375,75.40625,75.09375,73.875,72.49609375,72.39453125,72.03515625,71.890625,71.7890625,71.7421875,71.375,70.765625,69.53125,69.515625,68.7578125,68.73828125,68.34375,67.8828125,67.703125,66.765625,66.42578125,66.34375,66.0625,65.1015625,64.45703125,64.3046875,63.03125,62.890625,61.89453125,61.875,61.56640625,60.80859375,60.6953125,60.6640625,60.66015625,60.015625,59.625,58.55078125,58.44140625,57.98828125,56.359375,54.65625,54.34765625,53.5234375,53.3359375,53.09375,52.8984375,52.828125,52.48046875,51.890625,51.8515625,51.390625,51.28125,51.05859375,50.63671875,50.4375,50.265625,49.921875,49.453125,49.15234375,48.4375,47.13671875,47.046875,47.00390625,46.7578125,46.7265625,46.65234375,46.04296875,45.6015625,45.47265625,45.34375,44.9765625,44.1015625,43.640625,43.05078125,42.69140625,42.234375,42.05078125,41.23046875,41.2265625,40.96875,40.921875,40.7890625,40.46484375,40.3203125,40.1875,40.12890625,40.09375,39.80078125,39.171875,38.97265625,38.546875,38.10546875,37.87109375,37.171875,36.9375,36.34375,35.3671875,35.34375,35.20703125,35.17578125,34.2265625,34.09375,33.38671875,33.1875,32.48828125,32.19140625,31.40625,31.0234375,30.90625,30.83984375,30.6875,30.51171875,30.5,30.23828125,30.125,29.640625,29.5859375,29.4921875,29.40234375,29.31640625,29.23828125,28.94140625,28.75390625,28.5546875,28.53515625,27.62890625,27.49609375,27.42578125,27.16015625,27.015625,26.5703125,26.40625,26.0234375,25.9375,25.9375,25.765625,24.8203125,24.59375,24.125,24.0078125,23.8671875,23.796875,23.19140625,23.1796875,22.859375,22.7265625,22.39453125,22.375,22.1875,22.1328125,22.03515625,21.4140625,21.3046875,21.0703125,20.625,20.5625,20.44140625,19.890625,19.84375,19.796875,19.71875,19.5625,19.53515625,18.89453125,18.7890625,17.734375,17.6015625,17.36328125,17.03125,16.98046875,16.9765625,16.859375,16.8515625,16.671875,16.56640625,16.3984375,16.234375,16.0390625,16,15.9765625,15.86328125,15.4296875,15.265625,14.94140625,14.875,14.77734375,14.66796875,14.66015625,14.625,14.609375,14.515625,14.5078125,14.26953125,14.16015625,14.125,13.75,13.4375,13.3671875,13.31640625,13.171875,12.796875,12.76953125,12.390625,12.359375,12.33203125,12.1796875,12.09375,12.0625,12.01171875,11.84375,11.61328125,11.53125,11.421875,11.3125,11.3046875,11.13671875,11.09375,11.06640625,10.4453125,10.421875,10.34375,10.1015625,10.01953125,9.90625,9.5078125,9.3125,9.2890625,8.5,7.8515625,7.75,7.75,7.7265625,7.6484375,7.5625,7.5625,7.34375,7.27734375,7.25,7.0546875,6.828125,6.765625,6.453125,6.1875,6.15625,6.15625,6.0625,5.9921875,5.88671875,5.8125,5.75,5.59375,5.5703125,5.5234375,5.46875,5.42578125,5.390625,5.25,5.171875,5.1015625,5.01953125,4.96484375,4.890625,4.75,4.625,4.5625,4.5625,4.5,4.375,4.36328125,4.1875,4.15625,4,3.875,3.84375,3.78515625,3.6875,3.6875,3.671875,3.640625,3.546875,3.53125,3.28125,3.25,3.140625,3.125,3.08984375,3.078125,3,3,2.9609375,2.90625,2.875,2.8359375,2.66796875,2.625,2.375,2.34375,2.28125,2.265625,2.25,2.1875,2.1328125,2.125,2.125,2.1171875,2.09375,2.0703125,2.046875,2.0078125,2,1.70703125,1.6953125,1.60546875,1.546875,1.53125,1.50390625,1.5,1.5,1.421875,1.390625,1.375,1.375,1.34375,1.3125,1.2578125,1.25,1.25,1.1875,1.125,1.125,1.0625,1.03125,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,0.875,0.8125,0.75,0.6875,0.65625,0.53125,0.515625,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.38671875,0.328125,0.28125,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.21875,0.2109375,0.203125,0.1875,0.1875,0.140625,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.09375,0.0703125,0.0625,0.0625,0.0625,0.0625,0.0625,0.0625,0.0625,0.046875,0.03515625,0.03125,0.03125,0.03125,0.03125,0.03125,0.015625,0.015625,0.015625,0.015625,0.0078125,0.00390625,0.00390625`)},"oxeylyzer":{"chars":104111,"totals":{"bigrams":83005,"skipgrams":[83183,85010,88181],"trigrams":62622},"bigrams":layoutAnalysisCorpusTable([`119eectdieigniuerbsaasndshshzlodnlaniwematewhhleainangureuiinemrocermaliwvvlsrgsknhauhsufhmrtwnnntuelaroazgoutezghntthimffrhokrargrefbkrekesutrbenpvrrkneidlzfvgp-prduotjhdrnrurtnrbffowlkzrgoosakogrbltbljofnonoeahihompfipaelsnttufddgklmbsilpzlmbfmeegnmpsu1en/lffrzfhnahilthrtzkttu'''-afkmrst'gtudnpbkludfgksbeknsu'dlms'abqsz'''addgkpstabghhmopssuu'bddehjkklm'bfgiiikmmmtu''bdehhikmnrstz'acdeiiiilmmnopssttu''bdddefhhhikkosuuuvwzz''''-..//;abbbbbcdddfffffggggghhhiiklllllmmmnoooppppprstuuwxxxyzzzz`,`791nrheeeinedcnseetnueeiceitueragir,teleltgaarlmtgisnrfstrmht,iankhtmbtsioeaoioaeuncsismela,,o.saicdsgdlmetctrbiaozazwluarumhoohnlgctllrfawpgslr.ofahktkuruotfisr-efremue,ozbbhc.;maolsuduww,ft,frbu.iblsuagifpmdkpsduksinbadeculowl,,lis,togfnplg,tgopz.hpl.b';c'fsupoz.w,kozhzvfdi;mdadw,a.nd;hgiknkcrt,..pnmn,wuagvz,ssm.rhzgumaegnv.;fzubbk.gdgl,ofl.wmztwo;ubwkgkhh;.kvh;fkdz,uwgqbf,knpj;p,j.ebvipuz;bz-whdkkvulobkmvxbchvw;cvvaivrw.hbftv;np/w/;fknvyodjp;cjkw'dhwz'jq;xdhprvwhrwjaeo.gsyz-nc;o.aeir;bms`],`-1,,,-3747,15,738,700,436,14,103,206,126,116,21,4,161,7,27,99,68,10,13,5,4,18,23,94,27,67,2,29,4,2,5,5,3,45,6,12,1,16,28,3,37,2,9,1,6,16,1,1,13,10,21,1,3,5,2,4,8,1,11,1,,5,4,4,2,1,1,,4,,2,10,9,1,7,6,2,1,2,1,4,1,1,,5,1,,2,1,25,1,2,1,1,8,10,3,1,2,1,1,3,2,1,2,,2,1,,2,4,,1,3,4,,5,1,3,4,3,5,7,1,2,1,3,4,3,2,2,1,,4,2,2,2,3,1,1,1,2,1,,,1,1,1,,2,,1,1,2,2,,1,3,1,1,,1,,5,1,1,2,2,1,2,,3,1,,1,,1,,1,,1,1,2,,1,1,,,,1,,,1,,1,,,3,,1,3,1,,,4,,1,1,,,2,,1,,1,,,1,1,,,1,,,,1,3,1,,,,,1,,1,,,,1,,1,1,,3,,,,1,,,,1,,,1,,1,,,,1,,,2,,,,,1,,,,1,,,,1,,,,,,,,,,,1,,,,1,,,1,,,,1,,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`1229eeinssidhrdeeucgdlethattrweaagncnrsrvnsg,ndrlbhammsireuerruehenrremrnnuilkelbalmnenfdiiefeeuhabgeittsttzinnaw,et,anehn,cehnwcohoitliwasfkstwhoeelokdabsrtmu,irwzshasahrfoutrorztilpnrtcntgvgfhsudrvbnhrriowziemobfg,amsdgikgmgkogghnsvlmadu,facfmtnbrthkauelmtgnobiufahtwmauzddhnocebrcs,cdfuzpduzoosjhhkt,c,dgks'iloinpu,gillsu,fgpwdglp;bdkloursvahpabdgmstuu,,cgnnbcluz',ozs;bdoopl'',;ahiz.;dnckt,ghlmvccmt,befg,cfjprtelos',fmnnouucdhkmst-bdfjz-bbdklruz''-;abhklmnoz'drvzz';abgikk,mmmoprtzilzz'-ccjlpptuw'/afhklsz';;defffikpuwz'',-chimorttwz--/aegijjkklqrszz,-/11;bbcccfffhkmopssz''',-///;;;;;abbdffjkkmopps'----////11cdhijkkmmnoppvz''-----.../////1111111127;;;;aabbcccdddeffffgggggghhiijkllllmmoppqqrwwwwwxxy`,`1237enheeheeeertsdtnne,rnenenrdstenecgiirscrddsscrtftenmdagoactirlthtrruiretnnhiihsna.uemnrcnzghidnsbstgaadmlhwgswu,algkululmamnwllhgstdecgririhsewfgnednslwllsskmiimdzs,brdtimzslewcuezfuobhwtalfdrcbnt,,kvfflr,vhdeslemcugiimgdbrgdtgkwersbiciar,iicvdo.zaa,;hgzhfmabnhkhogaibgahmpzspl,i,'rwuznoumsuaftvwsvmavtupzszd,aorfhmub,okomzaczfatdwvufiaptl.oiuulofkblvbnm,-.o.o.uagwhveg,kolmruzsp..a''b/ulffkczbmkzu;lhj,vtnodnjk-kbbekg,;jcuwgfkhw.p,mkthddfk.,.-p,cieuocjcvz1.ldo;oktoaw,.wdojkmvrc.jf;p.w'u;dnlsu/odfw;c;gwjoniwj/bvzpz,;tvhlrwhpoop1-1mzasdv1pv,mft;e/;cp-giegmbvbcf;fk1..vz-/bbgmpm-nufgjln1qzp.wg;bj;.kpwhkvzgmstasv-/-cvw-p'-;hs;-t';ijn1eg,2bej,bdfmntw/b/bhk/j.1'pq1;q'-/px'-1;jq-71js/-/jx/1ydgaoq,.opwnsi`],`-1,,,,-1452,127,112,,160,44,93,14,9,10,10,,17,82,30,7,1,4,23,3,5,14,5,7,8,37,5,88,2,2,13,14,9,,21,15,6,2,14,3,6,4,7,7,6,30,1,1,4,4,3,2,1,1,,2,4,21,1,3,8,1,,14,1,1,1,2,1,7,,2,7,4,3,4,1,2,7,1,,1,11,1,2,2,,1,4,2,5,,2,2,2,1,1,1,2,2,2,1,1,1,2,,,1,1,3,,6,1,2,1,3,2,2,1,6,1,1,1,,1,,1,,2,2,1,1,2,1,,4,3,,,,1,,1,11,,,2,1,1,2,,3,,1,4,1,,1,,,1,1,1,1,1,2,2,1,2,3,1,2,1,,,1,1,,,1,1,,1,2,,1,,1,1,1,,,1,,,1,,1,,2,1,1,1,,1,1,2,,1,,,1,,,,1,,,,1,,1,1,,1,,,,,,2,1,1,,,1,,1,,,,,2,2,,1,1,,1,,1,,2,,1,,,1,,,1,1,1,1,,1,1,1,1,1,,,,,1,,1,,1,,1,,,,,,1,1,,,1,1,,2,1,,,,1,1,1,,,,,1,,,,1,,,,1,,,,1,,,1,,,,,1,,,,1,,,,1,,,1,,,1,,,1,,,,,,,,,1,,,,,,1,,,,,1,,,,1,1,,,,,,1,1,,,,,,,,1,,,,1,,,1,,,,,,1,,,,1,,,,,1,,,,,,,1,,,,1,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`1eiaenereeeunntsnreeciernhehscnsniorrenrhnesasaellgg,ehm,rrdtidttrilthttesrnswn,wnhahreselckamtunrrnrr,hdtishndiszdfmiseaeglghecobtiesamnvlorudguemiimcwtcrswistafsminadflubcgnofgndulfntnrhggglslnruguattvhfawzbhl,kov,hiors.bzzuhorldgkmmsgihuhlufruaftghfbfoo,cdhisbdtakc,lmz.bmak,dmackdtluh,zlprtmztuwbdkwcem,cmsphcdl'.bck;biafhijmzceflpsabccgitmrtowciwacgnvzbiwdems.bbwz.akzaffoops.gnnewwzzcoppegknz,dl.hkv'fkmptu,.bdggjoouzzptu.adflov.dguw'-bmvbdklmzbhko;amttu'eiklu';ioowz'';imntu,acvv--.aru-cjkmpprw-fp-bceegikuuvvdghkoov',;;;pvakkkm,-.1acilswzz.afhjlst',-/;abbdfflsssvz''//jkpruvvvz'--..1;;ddfhjopptzz'--../1bcffghjnooppprw,,,...////1;abbbfhklnoopuvw'''',--.///1;;;;accfggiijjklnoppqqrrstvvvvvw'',-----./11;;;;bddfffgijjjjjlmmnooppqsuwwwz''',-.///11117;;;accccddddefghijjjkkklmmppquuvwxxyyz`,`7eeeneieraseihennihtetunaedthnredneaugsonuwrrlnmhegeilirathnsdenissndsuazirgadmetwatrgbwosinhtrdlclodknus,iodtiatmaeersfscigagvatelhkudnbltnmnhcs,hmgisltdbdnlgcitms,zacichcunvrgsfuaincg,flt,urbdk,izrghme,l,eetcklidsomusv,disttfizbtdmalzrwhco,uswguuoowrdhauuf,bzcsgbmtrbuknendlfmr,z,ck.f,zrrznpfbikl,aoerg-ghzukkvhdmaa,lrirfwd.bzccv.caevbubwbvzz.whimksftm'gao.klpf.'ghclsoad.am,wtfww-pjfhghozcl;l,.bcfoikpwnbhvspf'glm.febgwuvrvoupb,.lzn.h.gie.mhmwdw.kzpuvakw'-mr/osvbeepfmuwhsnjoj;zsc.braimv-kdkrlpiz'.sfhnbc'1p;.pvdfp;;gcktdggrsfm;owz;tuhrjjcppmfob-o'aljjmfweb'kwv.z;'-;kpcuafnba;;anuztgrvzalo;zw-sj,u/,.blmftsuf;kvvjg;.odgvj;-pwklodnrusc1;pvj/k-1-1./pb',gldhoj'-wedhmu//p;'k-/dk;'//mplm1q11,.;iozfov'fkvzriiofktwj-j'-/-'imotu1'-q';bor/1avw/-jwzb9chmbcdnr'jvx-17y'/2yq111q/lw'-vj1j/;d'-jpdtgj;`],`-1,-2380,1013,42,230,1,106,57,65,38,11,65,6,20,8,6,15,25,53,20,9,1,5,1,18,15,12,7,7,32,8,18,14,3,,8,12,1,,1,9,9,10,,28,1,4,1,10,2,3,2,1,14,2,16,6,,1,3,3,1,3,,4,1,1,2,4,8,1,9,1,,3,2,4,1,1,1,6,5,4,1,1,3,3,2,1,1,5,2,2,1,3,,5,,3,3,,,1,,1,1,3,1,2,1,2,1,,3,1,,,1,2,1,1,,,2,1,,1,1,,2,2,1,2,4,1,,,2,1,1,1,,3,,2,1,4,2,1,2,2,2,1,2,1,,,1,,,1,,,1,1,,1,2,4,,,1,1,,,,1,,,1,,1,1,,,1,,1,2,1,,1,,1,,,1,1,,1,,,,1,1,1,,,1,,1,1,2,1,1,1,2,,,,,1,,1,,2,1,,1,1,1,,1,,,1,1,,1,,1,,,1,2,,1,,1,1,,1,1,,,1,1,1,,,,,1,,,1,,1,1,,,,1,,,1,,1,,,1,,,1,,1,,1,2,,1,,,,1,,1,,,1,,,,1,,1,1,,,,1,1,1,,,1,,,,,1,,,1,,,,,,,1,,,,,,1,,,,,,,1,,,1,,1,,,1,,,,,,1,,,1,,,,1,,,,,1,,,,1,,,,,,,1,,,,1,,,,,1,,,,1,,,,,1,,,1,,,,1,,,,,,,1,,,,,,,,,,,,1,,,1,,,,,,,1,,,,,1,,,,,1,,,,,,1,,,,1,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,1,,,,,1,,,,,,1,,,,,,,,,1,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`2eeneseehrriennewnrnliitmndaeaeeieertseuttreieaniorhznur,cagrnsrothshnsuceftgnarakglnesdnau,nucthgbtsttieesirsncdh,rureodhieueiahudsachliuclihigsmrsdg,didbhtnlfihlvms,mngmdcmgmgmcwgatsciioortkghvntlmnfhguubbrabcsatgttuluceu.zgdildkahtwstaiohlrz.bcuahueiotffh,bordrrwff,cimsz.acmbbckvalv.sfhlsacelp,fggkucmmlbmshouzabgndpnwzdmsawbgldhwz,ffouvbcfntuwaepwoddgj'imrr;otz.ldooudkvz.cuvz,aazdrdvffgnsbchilw'blm,.knopbcfklm,bgptw,kko.hnov-ktck.;dkloswcklwzzfjllmp.bz,ffkoprz-;e-.brrvw,-agjkmoopsvwzefimt'-bmtw.gikopsv',-.dfft,/;hpz..abchmnwwz'.dfhjkk''-;ikpsuz'',./1;;chkkmnpttz/;bbfgjkloppsw''--.aabcddeijnoppuuuvwwz'1bghijjllopvvww''-/1;;adklmmor'--/1;ceffggghhilmpprrssuvvvvw',,--//111;bbfgijjklmooppquvvwzzz''-----....//111;;ccdfffgklmnnopstuuvwxzz'''',,,,..//////12;;;aaabbddeefggjjjjjjjjjklmnoopppppqqqrsuvvvwwwxyyzz`,`2eneieraeereurnseinterneeaeetncdihltinmerncgsoisaesnecrieedehuiansirtdanibehohrdsennlwtnoadnmintuhedsuauvfddglgssrslsu,irsgzakm,ahhuuudhhtailhtdcimmisdabgncmbstwgtrnhra,idtghrrattnlgg,c,zra,ctcmifl,swnltbghifhdrflbgwzurwdpmicudodust,fto,cvtfaohasolmok.csolsbcaubmwzsdihmflgaezluck,hewcarbhkuwoh'letrbfnfw,cgbozzhcrbgw.luzhnkgk.grmmcwiiiaumottfmkvvuf-hddfw,tgkw.keoktn.bglzoiluub,dllkvszpvs,gkv.wz..oaemkmgsd'wil.c,wzfuzt.lmaucbvp,uer-kc'r,kfbv,vpbzdgkevz.ndzfabolvzvmin;no,';cmor;vngbfzgpofojwjv;dafk'wc;;fkd'nausmpfzpwrd'a,gl-vppf;brbnw..ji.zctds'mr;'wmobhnnhi;-ow;jl/jpaa.j'.rbp'.o-khrlot'pp'-j/-a-.,s.jpb.czieoj;pmo-;pmpw-vfsudiclj'-/jp;-lhmirt-1-p-1p/1/1-bc/j/j-,fkzobkpbtesagum-/v'1su;j1-jfveqmvj.kv,1'cfgwfkpzotcdhuw/j/1;j/'''/11w111;h/e'jkuwz,jqv1j.3hmuwb/fgo/1q'11;xy/9q',bcdhjlpvq/x/q-/;kplru17/-gj;pqiah-;`],`-1,-1837,194,386,52,120,48,32,15,17,82,18,68,10,14,8,101,18,5,11,7,2,9,2,18,9,11,9,12,1,19,14,37,3,1,20,7,24,5,21,1,1,17,3,2,5,4,,2,2,4,5,9,6,4,12,2,1,1,3,2,2,4,4,8,1,3,1,7,1,,2,1,4,,,3,,1,,7,2,3,3,2,2,1,2,,9,5,1,,2,2,1,1,2,1,3,2,3,1,1,1,2,,1,1,,1,1,6,,2,2,1,1,2,4,2,1,4,4,,2,,3,,,1,3,1,5,1,2,4,,1,1,1,1,2,4,,2,,3,1,2,1,3,,1,2,,,3,1,1,,2,,,2,,1,,2,1,,1,1,1,1,,1,,1,1,1,1,,1,1,,,,2,,,1,1,,,1,1,1,,,1,,2,,1,1,,1,1,,,,1,2,1,,,,1,,3,,1,1,,1,1,,,1,,1,,2,,1,,2,,,1,,,,1,,1,1,1,,,1,,,,1,,,2,,,,1,,,,1,,1,,,,,,1,,,,1,,,,,1,,,1,,2,,,,1,,,,,1,,,,,,1,,,1,1,,,1,,,,1,,,,1,,1,,,1,,,3,,1,,,1,,,,1,,,,,,1,,,,,,,1,,,,1,1,,,,1,,,,,1,,,,1,,1,,,,1,,,,1,,,,,1,,,,1,,1,,1,,,,,1,,,,1,,1,,,,1,,,,,,1,,,,,,1,,,,,,1,,,,1,,,,,1,,,1,,1,,,,,,,,1,,,,,,1,,,,,,1,,,1,,,,,,,,1,,,1,,,,,,,1,,,,,,,,,,,,,,1,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":1.9334711793085937,"LSB":.7823363683631396,"FSB":.16928453102139032,"HSB":3.5344191726823135,"SFS":5.387380569482547,"LSS":1.3771954718885002,"FSS":.549459212310409,"HSS":5.652256172547536,"RED":4.78037397912528,"RED-WEAK":.36656891495601174,"RED-SFS":.9128748462775518,"RED-NML":3.5860688045911773,"ALT-SFS":3.5679374389051812,"2RL-SFB":7.459086179169426,"3RL-SFB":2.4847854192287078,"FLW":72.51600290101851,"HLD":5.308052104813157,"FLD":25.69808946877506,"RLD":19.053857937595737,"POH":5.026505684108684},"iqrs":{"SFB":1.1644357383828492,"LSB":.8742336852033228,"FSB":.2466717452025973,"HSB":1.7653958235087845,"SFS":1.516728155645949,"LSS":1.1414877179705485,"FSS":.3752404376754012,"HSS":1.5640273704789838,"RED":5.388957209976981,"RED-WEAK":.5628606565131019,"RED-SFS":1.5435310440513355,"RED-NML":3.9021852237252865,"ALT-SFS":1.6617790811339201,"2RL-SFB":2.1773405228139877,"3RL-SFB":2.6692523570775393,"FLW":5.521395011509469,"HLD":7.171435194050005,"FLD":14.20298795328334,"RLD":9.951379154798103,"POH":3.551148840587731}}},"words":layoutAnalysisCorpusTable(`die und er der zu sich sie nicht in den war gregor es das mit auf aber dem hatte ein daß als auch schwester an nur wie im schon so von um ihn mutter vater noch des ihm nun aus ich denn zimmer man eine für wenn da ihr dann tür doch ganz zum einen vor wieder sagte ist sein hätte jetzt mehr seine gregors konnte nach mußte über gar ohne sah diese bei durch ja alles seinem was einem herr seiner kopf während ihre samsa vielleicht waren wohl immer einer fast unter wollte zeit alle hatten prokurist familie ihrer selbst eltern seinen wenig zur bett können sehr seines am einmal haben nichts werden wurde sofort vom würde gleich oder rief anderen bedienerin machen wir wäre zwei bis dachte daran erst fenster grete lassen schien sessel viel beim dort habe ins kleinen machte sogar zurück also augen etwas ging hand hin kein langsam rücken sollte wohnung boden dieser dieses essen ganze hier kanapee ließ mir sehen sondern stimme trotzdem blieb frauen früher her hielt ihnen kam kaum ob sei tisch zimmerherren zuerst bald gewesen ihrem keine lag lange müssen natürlich prokuristen allerdings augenblick beinchen ersten gegen gerade geschäft ihren leben mich tatsächlich ab anblick darüber drei eigentlich fiel ganzen hinter nebenzimmer ruhig seite stand trotz vaters werde wirklich öffnen allen andere bleiben bloß diesem frau fühlte gesicht gewiß gänzlich hause herren hören hörte keinen leicht niemand sagen still türe vorzimmer weiter zimmers besser geöffnet hände kann kasten kommen möbel paar schloß schlüssel verstand vollständig zwar abend begann chef darauf dessen diesen endlich gab kriechen küche letzten schlug uns verlassen wohnzimmer worden wußte übrigens allein besonders bewegung dies eben eines genug geworden große großen gut hat händen infolge könne körper langen lief morgen nehmen recht ruhe seit sonst später tag teil uhr violine weil weit würden überhaupt alten aufmerksam aufrecht brauchte dagegen damit drückte du fall fragte gekommen geld genau geschehen hob hätten kleine könnte leintuch lieber meine muß nahm offenbar rücksicht tun vergessen vorsichtig weise welche wo wollen worte zustand absicht aller arbeit arme bekam bin dadurch dienstmädchen dinge durfte ehe eilte fünf gedanken gegenwärtigen gesagt größte halten hilfe hinein holen immerhin jeden klang klar merkte mittlere mund nacht nieder niemals rasch schrecken schwer sieben sorgen statt stehen suchte viele warum weg wird wolle zwischen abends anders apfel augenblicklich blick bringen davon denken drängte erfahren fand fest früheren frühstück gegenüber geradezu grund herein hervor hing höhe kraft liegen manchmal meinung mädchen möglich möglichst nahe oft ordnung schlaf schlief schließen schließlich sollen tage tages teppich trat türen unglück vorläufig völlig wahrscheinlich wand warf weilchen welcher wenigstens wort wände zeichen zeigte zeitung zog achtete allem allmählich angezogen antwortete beiden blieben dazu deshalb desto drehte eiligst entfernung entschlossen erklärung fallen förmlich gebracht gehen gelegt geringsten gewöhnt gingen gleichzeitig gott guten halb heftig herrn hie hunger inzwischen jahren je krank körpers lang laufe lauter leeren leib leider leise längst menschen milch morgens neben neue nötig oben offen pflegte prüfen saß schmerz schob schwere solchen solle spiel spielen stelle stellung stets stören stück suchen trug verhältnisse verlieren verließ verstanden vorwärts wegen will wissen zufällig öffnete überdies übrigen acht allgemeinen anstrengung arbeiten arzt aufstehen außerdem bedenken beine benehmen besen besondere besserung bild bitten brachte breit chefs dabei daher denen dulden eigenen eile einfach eintritt ende ergriffen erkannte erklären ersparen erste etwa fertig freilich freude frisch frühen fußboden fürchtete geben gehabt geht gehört geländer genügte geringste gern gezwungen glauben glaubte gretes großes größten helfen herum heute hoch hoffnung imstande irgendeine irgendeinen jeder komm kroch lage laufen legte leiche leichtes links mann mehrmals mein merken möglichkeit müde mühe müsse napf neuen nutzlos platz plötzlich rechte rede reden rührte saßen scharf schlosser schreibtisch schrie sitzen solche speise speisen spiele stellte stieß streckte stundenlang tische tochter traurig treppe tränen türflügel umdrehte unbedingt unbeweglich unmittelbar versperrt verstummte vielen vier weinen weiß wer willen wohin wollten worten zug öfters abenden ach alte alter anderes angefangen angestellten angst anhören antwort arm armen art atem auffallend aufzurichten außerhalb aß bauch beendet behaglich beispiel bekommen bemerken bemerkte bereit beschäftigt besseren bewegen bitte blicke blicken brot brust decke derartig diesmal dir dreiviertel dunkel durchaus dürfen eigensinn eigentlichen einander eintreten einzige entfernen entfernt entlassen erhalten erheben erhob erhoben erhobener erinnerte erklärungen ernsthaft erschienen erschrak erstenmal ertragen faust festhielt fing finger flog flüsterte folgten freunde freundlich froh fuß fußspitzen gebeten gedacht gefallen gehalten gelang gelassen gelegen gelegenheit gemacht geschehe geschlafen geschlossen geschäfte geschäftlichen gespräch gewalt gleichen glitt güte hals hastig heran hierbei hinaus holte husten ihres irgend irgendeiner irgendwie jahr jahre jede jemand kanapees kannte kind klopfte knapp konservatorium krach käse kümmern last laut leistungen letzter licht liebe litt los loszuwerden luft lächeln lärm mach macht mal male meist menschlichen monat möglicherweise nachdem nachtmahl nahmen nebenan nein nie noten peinlich posten rechts reise reisen respekt richtung ringsherum röcke rühren sahen schicken schleppte schmerzen schuld schwach schweren schüssel schüttelte sehe seitdem seiten setzte sicher sicherheit sind sinn sorge spielte sprechen stadt starke staunte stille stock stunden tiefer tier traten trauer täglich umzudrehen ungestört uniform unmöglich verbrachte verdienen vergaß vergnügen verhältnismäßig verletzt verlor vermeiden versuchen versuchte versäumen versäumnis verwandlung veränderung violinspiel vorwürfe wagte wegfahren weile wendete winkel wohnungstür wohnzimmers wohnzimmertür wollt womit wunde wurden zeiten zogen zustandes zähne äußerst überlegen übung abende abgesehen absichten achseln allgemeiner andenken andererseits aneinander anfangen anfangs angebracht angelegenheiten angewöhnt ankunft anna anschein antworten anziehen appetit arbeiteten atembeschwerden atmete aufatmend auffallende aufgabe aufgerissen aufgeräumt aufgestanden aufgestellt aufregung aufräumen aufs aufstand aufträge aufzuhalten aufzustehen augenblicken augenblickliche ausdruck ausführlich ausgebreitet ausgebreiteten ausgefragt ausgenützt ausgestreckt aushalten ausruhen aussehen aussichten außen außer bedacht befand befehl befriedigung beherrschen beide bein beleidigt beobachten beobachtet beobachtete beschmiertes besessen besonderem besonderen besorgte besprechung beste bestimmt bestimmte bestimmten betreffenden bettes bettpfosten beugten beweglich bewegungen bisher bisweilen bleich bogen brach braunen butter dafür damals dame danke danken dar daraus darf darnach darum dastand dazwischen denkt deren diener dienste drang draußen drehen drin drängen dünnen dürfe eilig eingepackt eingestellt eingetreten einviertel einzigen einzuholen elektrischen entbehren entfernten entlassung entscheiden entschlüsse enttäuscht erde erfuhr ergeben erhielt erinnern erinnerung erkennen`,`-627,3,180,19,78,36,7,44,13,2,9,18,20,1,4,16,7,5,9,15,6,2,21,5,5,,1,5,1,1,,2,1,,,8,2,,2,3,5,3,1,1,4,,,4,,2,,1,,1,2,,2,1,1,1,1,,,,1,,3,1,,1,,,1,1,,,1,,1,1,,,1,,1,,,,,1,1,,,,,1,,1,1,,,1,,,,1,,,,1,,,1,,,1,,,1,,,1,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
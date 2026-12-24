function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`it_collodi_pinocchio`]={"chars":layoutAnalysisCorpusTable([`0123456789 aieonrtlcsdupmvg,.hb—fzq'òP!:è?IAEìCùGMà\xA0LD;FSVNOQTX-[]B_R«»HÈUj()Z&JÀ“„`],`-6,-17,4,11,-1,2,-2,1,1,2,-41918,20138,1701,219,777,6301,756,544,619,961,914,2372,104,1025,454,1205,233,122,503,31,341,671,29,507,303,103,168,96,10,74,24,114,40,90,,52,46,6,40,9,6,1,13,2,7,3,7,3,22,29,7,7,6,19,10,,1,2,2,20,2,15,3,2,21,2,,6,1,,1,,`),"bigrams":layoutAnalysisCorpusTable([`111111111222222233333444555566677788899eaoi   , e in dcrtracaol nt  at lire—ltrnoatuscipl cvsson ehom hn nim d del tpqlcvsdoms .oapego psuaieamacsunòrui.iapogfviu t usbiveièaPombra:igalabgzsneezgleaf!berobop reoiinzriad'luoEoiiieb g fuugenr\xA0afucrùrì  mng?ofz n;hrbe!d ndI'u mr . p Meeuf og  'eàFsiQtrfi aevacho'PiCNlaiannrAu 'iarutuG [ h'dio glctIVr'Cd  .iALcnvIrlPnDLaciSDmst?lnz!opvvGXàGsr Iì IlaPehse o'-MerAAClnst lsÈFMOOSTò BCOoNl»PRXr i'-AVdDzèè.msDDIUoHTipruESVoGLVXh ALsvò ASuEcllòATaluuòùAgsùBFG_rùLVbuzìPdoè?ABGRShuàè-?HI__fmì !VVesuv«ì!-BCCEISTVaeijò )BFIRRSSSTTdeioozàìì EFILXXadflmnnpsàè—AACCDDEHLLMNOOSTcit«ì''--?CDEEEEEILNORRSTT__bceeiilou««««èì  ((AAAAAAEEEEFFGIILNNOPPST__cfit««««òù      !&),?AABCCCCCDDEEGGIJNNOOOPRRRRRSTTUUU__________eeffhhhimnnnrssu««»àààììòù   !(((-......0001228;AAAAAAABBBBBBCDDEEEEEEFFGGGGIIIIIIIILLLLLMMMMNNNNNNNNOOOOOOPQRRRSSSSSSTTTUUUVZZZ________aaaccceghhiiijjjmmnooooprsstuu««««««««»Ààààèììòùùù——“„`,`012345689012356712478067126734926804906    dcs  rpnoaiheoanornai tlmtaeloin  iotrlenecaeifaetilatle,auidbelevegosenrouoiasasior.cvatlmqiaess,mo,ecoi  ac tcr.iaoerPu—tue,ivm givputi rrpt.anzpcgdia'czi i.rtbiposmgvggacuduausp !.dù:oEgCocleinl—buiun m èGmzu :eoAu èdrz.'Msòlo SbòF\xA0IuDa!pbrL?ohVeb aìòuòuf!N!?v?radiephoc:bfqvglgOu?ebd'me[IQoèdz;Thpqànoà orBz]: aò'u vìofiuu'feougì.mòe\xA0'lròaX,rèpRo,«Id;aa!v;_fhci-znpaàèbèÈb' ie riu,Haihbev riIìX;Apri eu,?»'òau.nzooàì'pcae-leIV'Uvom':1bo,rìszrsi'òfò..dòf!uri,f,'ulvò.uèèt\xA0hruac ?..a]aN .lò!2».afdzèP-_be'ruVpI o'_-?j iumAotuìeràohh»'?:?(peXI ._ìèf,-ìòq!:pNTHuEIdIALoORgmAùècC—,Oel»eALRbhnOODLEITETboù,_»'qg_.AGNT-o58eiLRcfimNSTgIoLThiIusEREa)zlà»mLMOSl;&.347J) :.!CtAACEIO ODGIRA-AZCNcI.COTeORUIORGPTacejntvhq_ò,?h).,_l!,ù'HI\xA0;in;_;-69“]clmv!,cgl„245  . ..BDIMPVBEIOUo.àè,.AIMvRàAOUoCEGRSUZe ETUì'BOP EGNTaiè.DGPSlOU LPAPSUbqOhÀCThRAEI?LMRSmpqj»ì!_à).mì-i—aeo!èr)eju.,.lù!ìBEFRUVil, :pt!rt!?_—]bC]`],`-2,,-2,1,1,,,,1,,,-1,,1,-1,-1,2,,,,,,,,,,,,,-1,1,,,,,,-1,1,,-6878,613,110,490,1953,7,472,30,116,159,19,104,,134,136,19,32,33,15,118,114,10,13,100,27,67,68,17,6,4,34,59,,3,28,1,93,27,8,46,20,3,13,7,4,49,19,3,4,39,48,13,31,10,13,8,3,1,1,27,24,17,9,5,22,6,13,6,,11,20,1,16,8,,1,9,17,,10,4,20,46,16,3,8,20,36,9,,35,4,8,4,7,16,19,32,5,4,1,29,17,14,8,,7,12,9,3,1,2,2,14,11,9,6,1,20,15,,1,6,6,6,5,2,25,15,8,4,8,11,,2,32,5,2,3,3,16,3,5,17,1,1,4,1,9,1,2,3,1,1,1,3,1,6,4,,2,1,,11,3,3,,14,1,4,4,8,3,8,3,6,10,10,5,2,1,,7,6,1,1,7,,3,8,1,3,4,1,7,3,1,5,2,6,,3,2,,4,3,,5,3,,1,1,,1,1,1,,1,1,5,3,1,,1,3,4,1,2,1,4,3,1,2,3,1,,,1,2,1,2,5,,1,1,,1,1,1,1,2,3,,4,3,4,,1,1,2,3,1,,3,,3,,1,1,,,1,,2,2,,1,1,1,2,1,,,2,3,2,,,2,,2,2,,1,2,,1,,1,,,,1,,1,1,,2,,,2,,,2,1,1,,1,,,,,2,1,3,1,,1,1,,1,2,1,1,,,,1,,,,1,,,,,1,,,3,,1,1,,,1,,,1,2,,,,1,1,,1,,,,,2,,,,,,,1,,,,1,,,,1,,,1,,,,,1,,,1,,,,1,,1,,,,,1,,,,1,,,1,,,,,1,,,,,,1,,,,1,,,,,1,,,,,,1,,,,1,,,,,1,,,,,,,,1,,,,1,,,,,,1,,,,,,1,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`111111111111122222229   tdl co c hnri o g ip cee lasioaaea oeu t anoansialerre    et ootqevietha,t ei e. l ca i, lcia ien  veePotnsq ir o n deedeu tnnus  oeao tiaa daaumiis mcmo   ol at,ei ip  ae mtadealtieeana iasmb op  tuansrooo nolaciicvuaoiol etvan i al oescgnoiapdeao,lenrcem cs ippccoatsieinorciaggortft h,raair ,mev dat.eloos aeiil acloarp afruopisu aceiino  goez!ooordgiceosi loòas aioelchaaeir ,znoaeo.aspnormnmoos—cceinrteps ncelnoranottbiagrsdlopachsfesvddrz—iiprbllov!acspsemprseinrss,raaeopruamr— aemooinnstin tv iuuzcd—deiiuagimveeiinr  aansFbcfioentueioorzrsuaint  alu bciimsu,acgglnnodhuababiiorr,aidiotò  acn—uz Mlnr— aaadeinppu lo aabinpp.rr  ,cdoprvegmnrsterrtu  dir oov ,aaln 'aadefmr abblqru ,aefinaimrrrtciin:GIadlnnnoouu   [iu—— :?Iacrss 'aabilt  aeilrs,Ndei—aacdggllmnnorragmrsv'Aanoooopv ,eilst— adprrsaepru— chpssvvè aeeinrtPdfiimmu .Qcgnnostuuu  'aaillmpprrrt  Cabcfflnprt bdhlorè—bbenprrbeglmrtvdlmnotu cefilmmnrrr egiillnv,dmmmstttdeinnpttuu aeemruz LVbeeellnooottu—,;bbdfiiilllmnnoor aaeiorrvz—'?adegiiiillmnrruò !aainorssttò Qaiiprrrtò ,abdfgiinoprs  ,.cdellprss ehmnossuuvv 'Eaeggiloprrrtuàò  ;aghiilrsvv  ..aaadfilllnorrvèì—  aadiooppttvò— ,accglpssttvvv.Iiiiilmnnnrrtzò  :Cbdllmmnnnp— GSbcdehhlmnnoosttuuvaaacceiiiilmnnppsè .Eaadddegiiinrrrsvz  '.LPaaaaccddeiiilnnnosù .Gabfghiiillnnnnoprrstttvv     ',-Caabbcceefghillnnoooottèò  Macddiilnrrrrrstzè'bddeeflmnoooprtuvèò——  acegginprruuuAOaacdefghiiiilmnnrsssstuuu— .Ibcddeeeeffghimnnoorrrrrssuu—    '::Eaaabceffiiiiilmmnoprrrssst   .Iaabbbdddeeiilnnooprrsssttuàè     '.Aaccefiiilllllnnnoprrrsstuvèè    .aaceefffiillmmnnnoppprsuuuuuvè    'HIPaaccccdeeefghiillllooprrrszìì    -;ELMabccdeeimmopprrrrsstuvzèì   !'.DEGSbbcdeeefgiiilllmnnnooorrrrsttè—       ..DEPabceeffggillmnnnnoopprrssssuuuzò    'ADELOXaabbcdhiiiimmnnnoooprrrsssttttuuuvvzèìòù——   !'',Taabbbcccccddeefhiiiiilllmmnorrsstuuuuuvzzzàèò—   ''''':EFabddiiiiiillmmmmooprrrtttttuuvzìò—     !':;ACEFSTabceeeffffiiillmmmmnnnnoprrrttttuuuvzèùùù    !:AAEFIIIPPUXXabcceeeffgiiiilllllmnorrsttuuuuvzzìò  !'',BCDNTVaaaabbbccddeeffggiilllnnnooprrrrrssssuuzzzzìùùù—      !!'..BEEGVXXabbddeeeeefggilmmnnnoopprrssstuuvv»èù——       '.::?AEEGNTV_aaabccddeegiiilllllllmnoooopprrrrrrssttuuuvvvù       !!''''..::AAAELPPVabbbbccddddeefghhiiiiiilllllmmmnnnnooooooopppprrttttuuuuvzzzààèèèìùù       !!!''..::???CCDDDDDDHLOSVaaaabbbccccddddeeefgghiiillllllllmmmnnooopppprrrrttuuvvvzìòòù—        !',,-.:;?AAABDIPPSVabdddeeeeeeefffgghhhiiiiiiiiiiiijllllnooooopprsssssssttttuuuuuuuuvvvzììò           !!!!!'''...:?ABCCCDEGIMMMPQRRSSUVaaaaaabbbbcccdeeeffffggggghiiiiiiilllmmnnnnooooppprrrrrrrssssssssttuuuuvv«ààèèìòòù—             !!!''',,,-..:::;;???AADEEGGIMORVVXXaaaaaaabbbbbcccdddeeeeffffgghiiiiiiillllllllmnnnnnnnnnnnooooooooppprrrrrrrssssssssssstttuuuuuuuuvvvzzzzzzzÈààìòò                     !!'''-..::;???ABCCCCCCCINNOPPRRSSTV_acccdddddeeeeeeeeeefffghhiiiiiiiiiiiilllllllmmmmnnnnnnoooooooopppppprrrrrrrrrsssssstttttttuuuuuuuuuuuuuvvvvvvvzzÈàààààèìììììòòù————                            !!!!'''''',---.::::;;???ABCCDDDDEEEEEEEFFFIIIIILLLLMMOPPPPSTVVVVX_aaaaaaaacccccccccddddddeeeffggggggghhhhiiiiiiiiilllllllllmmmmmmmmmmnnnnnnnnoooooooppppprrrrrrrrssssssssttttttttuuuuuuuuuuuuuvvvzz«Èàèèìììììììòùùù————                   !'''''(),....::::::;;???AAAAAAAAAABBCCCDDEEFFGGHIIIIIIILLLMMMMNNNNNOOOPPPRRRSSSSSSTTTTTVVXXXX_aaaaaaaaaaabbbcccccdddddddddeeeeeefffffgggggghiiiiiiiiiiiiillllllllllmmmmmmmmmmnnnnnnnnnoooooooooooooppppppqrrrrrrrrrrrrrrrrrssssssssssssttttttttuuuuuuuuuuuuuuuvvvvvzzz«»ÈÈÈààààìòòòùùù——                                                            !!!!!!!!!&'''''''''''(),,,--.....::::;;;??????AAAAAAAAAAAABBBBCCCCCDDEEEFFFGGHIIIIIIIIIJLLLMMMMMMNNNNNOOOOOOOOPPRRRRRRSSSSSSSTTTTTUVVXX___________aaaaaaaaaaaaaaabbbbbbbbccccccccccddddddddddeeeeeeeeeeeeeeeeeeeffffffffffffffggggggggghhhhhhhhhhhiiiiiiiiiiiiiiiiiillllllllllllmmmnnnnnnnnnnnnnnnnnnnnnnnooooooooooppppppprrrrrrrrrrrrrssssssssssssssttttttttuuuuuuuuuuuuuuuuuvvvvvvvzzzzzzz«««««««««»»»»ÈÈàààààèèèèèèììììòòòùùùùùù—                                                                                                               !!!!!!''''''''''''''''''(((()))),,-.................0111228:::::;;;;;;???????????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFGGGGGGGGHIIIIIIIIIIIIIIIIIIIIIIIIIIIILLLLLLLLLLLLLLLLLLLMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPQRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTUUUUUUUUVVVVVZ________________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbccccccccccccccccccccdddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffffgggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjllllllllllllllllllllmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooppppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvzzzzzzzzz««««««««««««««««««««««»»»»»»»»»ÀÈÈÈÈÈààààààààààààèèèèììììììììòòòòùùùù——————“`,`012233456688901235670 dcoiaeh,uhceoenp ilqleac nllrionn ltcc,nitm,d  ae  i oa psna ed  au a ttil i—r d .fero p  poo ts,somse ri rosusnat btvevlornPietrtmsnrvnvrn nli ctesatgaoemmgn lpna   dtavlt aiu a vlto nit s  oauf rbroe tsarr aiv  i ooee l i b to  t s  ilrtar tnliessr o ecc iteec oeconzoa r o eaù gnsieaagi a maof oiatara.    cln:an'dlhlsteiezisa omeeEtac r  sèildi.rgliai cn.ociis btfg rztoè ncait z  rt!\xA0lur rapdolno aisctiempsdza idmipcmorbtsaopòemrriiuagceouta gseie lse niaoibaitc  còst onrs oea pr frdo :v  cea frerllozai e.evonnnii rdeailorsoaaiaa lr isncnpeomeomaeaFgmlaMeemòaut derutadseib.egeeosal cci rò Pbgud ozpaa i bmmpoprqaeoCunlsvunnio arat ii aaonipe pi otencgoeabgvea rrogno eanueaNrabauiaa lnos sneiooaecma elnoe gv lcn [hIgi  i  lmitepQaproo aanvroaei oags clqinraiiacpar:eascialfi;clpove tneìt onipenps!r l Groooooo Vg r. lieeemtaedc uae u aunstaoèlml iiaa aieachgbcer ousoCaoi r   arreednima'ieeie me!eagosuuummeeiàhghduaisa 'eopueiueg!oopiocnl!rveecicaoilmneou?csaun   aouoanv aebeo.tiairr:rdeii i.dosa aasptag eo L\xA0  a greoio vurena ago a diiaanoncoitPS  òontìoeeivlaogdairreuGe l aut''a eiit, Ds pieouaecaaAI . cuailiiuòreoe , Ga?l'z maeati  L ;aio iioiìioò odgtumoaasemoi Im hr''aapciip oaebio!ai botsviiuari.prao? anz ediloa I  nvaeu;g?prn ioavaese uecdrs'odo lmu ostno D rrroeebntioanoèiu cgaaàorMlnuÈ  coblaiee-.iiiptuou cmvoè  Cai!oau!ccaabceivaa uuii mroai.diemara ,  OPseviiceaaomos r rurcau! gms'o avaaesàeoo   nradidmrsffoevbisln  biutubi BCMTi   .dvacpaiddoruiai'mp oueeuiOOe n tbeo'ii.d;beiirraooiiè'ea  ISVsua piiigieesbiiot fztilsvai're , PRg prugloruor'cei  i eiido eggne Nessao oclaeoralrtiia.b aeodli giei  ADErp cualu'iocraaefao bnpabe ie  AHa h o liouhenrtfeclocoua eo -zdnntòou  DGLTrzz  o oiaertfohoà uo'ggibraoezeopìansa SSUsubu ohXiiareoi orsioaitnntiadlcetioruamsouz      AVX ai ofleioaeouòaemni' .amtaaeeid.irioa,cissiaio  r DFLaehoo ri uiraefsuùdàabeosva epaeettlmaa     AAs o  do ioulei nveirugor òaimuaeiz r oueeii cioa     BTz  rs rIIIarnVXdeau.draeòaefù'acevue!imieoeiròioo  Fm Aa aaieuu '.?bilioditzaearepddiefi?teaegnìaaouaeaeou   ,  AAEeu  u .u  rIIXtaouò !dgraauoebiaeocveuau'iii bai t     ABSVou»  \xA0v  uoii, !iuiiiuare aeaeeeeiobg  ltiu 'afiocs'aimt'aa HPRdnoz  Aaee    nnr eorocaaioiuorrèairoiè fgpvù aipà'ei'etvfgimtvvaeeucuartudfgoiizò    ?      GLVg   ae       ioaeeiioaahae bnnaiiiouì iiigstueni.?eaaeiiopzouòef rtilou 'ozorlnaaoo      BCGaos« u  a    hlnra aae  o'ai '?addrefoin!iè!.aabenoorst- imsi  ipvioa'aefggo'iiu   egirvaeiu     ERSSTdiou       a     laaoriuanaeeuuaiapni  dgiuaeioeor lpvaeouaaiooiaghprruacopuagiugiireopabcdglo'motuvèèai    rèP      :      CEFFSejos  _ iè   b .         pi piine oae Ibccinrveeiooaeiaeelpprfiiuili _fgnròbefoopsvi-ceefinosuzdllnrs»èuìòemoouòòaaabdequuèìouà giilmnp'oo'aeiioz            ABCOSXefoppuz«è  aoop         i'Haiiou eogouiimteo.rior eeiì  adfgimtvaiooeibeelnnrrrstèaacouvìeimo 'acou .bblpsvipuììì aertvzìòbmuuìì'acituò   ccfgipprtzaaiiiirai     !.!-.?—.?.   p      DEEIMSTX__eeiostuu«««è   »,aeiou cel           aiieiiu   Lbdnaau NVVm''Aeae aiircoIIioIo dglooru,aaeiiuìùeoruàò -?ièaaegiooiiii 'aabooqu  iiiouuv'',aaaaiioaacdizìò?fhlnrèaiior cptuvàì'efioopu'aetuuàò adeeggginopzaaeeiN  -.    -:o.  !      1ACDEEEFIVeioouv«   aooi                »  cfilnpvvae'aiaigheoLaI NXXhmn'IeaaeoOeeeo  haeiAiicciiuìAIarreeIIVV  .?_fflmpsseouaceilaadeioooo  ?ctvaalluegoorue  !eglprstuòù 'giioozzà''aiiooopu  aceffnu    'dggnnrtzaailoou afgiiiorstuuzààìaaeeefimmooì'aeiiimo .adegiilnoorrveioròaaiG      .?   l !;         &(.111111122AAACDEEFGIJLLNPRSSTT___________adeeno«««è       )_     AOaoouue:  .ab    »            !   NThlmnrtvaeirCOaaeeo STaeuRiI      Tnn-LLiaaeeioDOoou     CLsIe.AEaiiEaaeouìETeiunaiXX  )Tbcejnvz   ,?_bcglnnrsuaaaiiouùaeeiooorru aaeiouuàè!!.?adfgghmnnnoqst»aaefffilloouàòegiinooou    ,?eiiio  !)?ceffflnooru»ò beemstuuzàìioo   '',_aaiiiloosuuuuvvì  !?ilprrèaeiiopr  !'egoorruuu',abdeiiiopsuò'airuàìì  ?aaaeeiiilmprrvaeioouòaaeeuuòACCHILSTT   \xA0   .;?n    :? .;_ .;   !-.       ((((1222223344556778889AAAAABBBBCCCCDDDEEFFGGGGIIILLLMMNNNOOOPPQRSSSSSTTUVVX_______ceeegijoosu««««««««è—“          AOOaaeeeiioooucelm      v      !,.....cgl„2 12 .           .                     .BCCDILLLMNNNPRRRTTTVhmnpssAABEIOUaeeeoruu.AAIIaaeeoor  AAAAEEEEEIIIOOaaaeiiouàè  ,ADDGGMNNNRRRRSTdhruvIIIRaeiuàAIIOUaeoa         .ACEGNNNOORSTUZeooo ''EIIILOOOTUaeiouì'BOPaaaeiii AADDEGINTZZaeiooouè      DGLLNNPRRRRRScclrrrrsEEEORRRaaiiiooU AACCEIIILOOPTTaaeeioAEOOPSTTTTUabceeiiiiopqttuuììAAEEIIORRTTUUhiiioruÀCIIORRTh.RaiiI   )..GGLMPPRSaabbmpqttz   !'.?_bccefggggijlnprstuv»ìaaeeeiouuuùù!_aaeeeehhiooàììììòù   ''aaeeeeeiiirruuàì        !);?____aabccffiiillnooooopprsvvv»__aeeefiiiuuuàèè.aaaeeeeegiiiorò   !!'''eeeeeehhiimoooì     !-?__befgimmnpppuuvvòù—aeobeeegiiiiilmostuààìì!aaeeiioopuuuèò    'aeiiiooortuuuvzòò   !!)-?____bcceffgghhhiiijlmnu.aaaeeiiiiilooì ,ceiiiopppssttuuuvàìììò.aadeeeeggiiilmooostuuuvìòùùaeeiiiouuuuuèììòòò !'?aaadeeflllnoorsttìò''aeiioorvòò'eeiiooooAABCEFGLMMMOOOPPRSUVil        ,            !.?ipt   !  !!!?rt  !? ._—    bpC`,`532727773909042682462 io    e nih   oedliu r hdtaae   ddltac  noa oac  ds i  coeola ecs es ctiolc   sal.a impiaea npoi tciurpenponeao tuiueela  aain oaretooaeoaamtesfct s alnlneoreeoronsuloorioanv ta eeea,md alafi  rileea,lbiintamn ecuamnsnsvar batelgprtctp ocoractitùrsseprflhigne riv tartir iie,u,p eios rrri ignennua  narot vmnfi'c tcau è'iisarznintsan  escuesbp oeeo.ilttlagoe nooatabioaqnzr  qgersidomvie —elibozrerldldn ccrdnpeo'atqoapmphi.ieaczve gaosonotnevsea Elpnclsiad—inrrmbreiabni aem,nrerv.lraePeting alto,mvrecelllamcCn neneaeo rrertnurla.ltt cbisartziaot im b,,,aaou anro ibonaniaariì ai rg t.erogearor ieonoòAriu nuvrrmpempaussihsiitvotoci—cicoluv—g,giuo:lo,Ppesoeuvdvina pt a,eurFsvaotdodbotiorrvcortgovza.svvepsepl p,qieq ct[Ialn MSmm— iòogiucomcrf.saot!rmnfntloDqaueio,na,orma rseuallf, opptesrrgn rg zaanaai ac Nee cgt cioloò ratricetlsiuEevnftPprgcimc iaegeclnd.pmireiierattnonotlevsisIlamrlaoaomolv.dvGa..vte,o cneisbl ogiònvcerqo,sialvota rsocsi'ì dirdha' lnoisvno ecm qVuer ts.uonsteti.e,bogl mi:s On.r,ilècgceotofcvuu—Povdgoi,mlsaab ddtil!dd—dlnmtslailruoePI rni '!:aua lho,giosoarimhrrài eagg.a Pièmrnrstmih,tloP\xA0Virngibti drltm Lrf oazoou c'tlBab ,g dt,.s cr A auised.nape:eclu—iiue.ceartiQgt rtn.i,qilòooeedsev.iàli hlfildu.i,spnMcar,sn e ioipemtinnv Scsoiveèdo.—amoC!iìnmdoCicunttiqe,.iem ,rmarls ieiàès doamib s,-c.aùueet:lèhmò? cpat .gir.òhlsai?.eg,lnc,tème!em\xA0aaza?llt Tshapso rhmtb:atsqaèòroiii Piigu,nve.m,u,icmFXe o.iguegaeil,iaeodsrsobc'nb,Èaieump«p\xA0eicòlnciot dug,abuq?t.c a rbDt—uacne.o\xA0a rros p !tot a:,dv iibrvLpaeprlglae.smòhiiaoeaiccecga PrioNannuegir:òhu?reècGcnropp,gislne,'gn  iavdl.igivioàn\xA0erz.ceugvozl,ls ucoa—cmnuie,:ob!m!fv.beòona!sgcucnogIaQvdi ,s',gàèavuo?i-mvo!?zpzeeiu ;ndHaleoueuOVpsv,d:nooceg Pc.oauabzzn;adru,.ie!faonìobnl !I.usedg.—csegt!nucfi puirtòlcòadoa,tefpnbGereXEroènoztctc.pir.ga siz.fbr?ccgs']!u:f! atioe.nnagsceiopbomslagLgmesmaig.i,,o.mpicnzedazuòti:matR1cdvmpcipdlqnntdslGueteugeviD .eoom?vo ìucs?t!?ceosrqanssuiaMclpPa .Ize IX vgc]op s ?,i,A:osarn\xA0fo.gmmlr o,pdgr'SbmGmmrl oB ].ldi.tefàilb e.raodve:.odlleu :vseirt lcncl UdpsrdoCssT]oanaIIVrnsc:z\xA0di'bnsèzu!ci;a'gt?bibs:lavnetimuaphrcusl sv—eota,   Q\xA0ntcrzstzsG:sd!:img?rrCLsr,ògu:iu;ìòo:.eeèispauaè'noPmntcsGsEactrg ligugmg!sstaitn?ons?_eoaò!T!vi èltig'ioao'urvi,vlom;'à,efas,!ò ipbe bgv2GIu'ahDNOslFRPtNOSlnvltfmmis pdGoqsiorv!t e!?lopam el].i;i?rò:oacs ;aMcèua:beAfipuce.m?.iemfpeerizmdPAvLz,BdiC!ida rern z?icp  .  rflrlòò.?,\xA0»ipacò;zluòa«!oe?Ah!iès!feiboauiigz?amq.es agzlmfuGLuuotìeàhfbFLTctbp cimuV dnre gmvr lrigcriaeChuo!s,, .t:oateugn s.be,tzzg!obmrga;lgfògao.?g.gl!ieòaòzèa:ìro,.bfdfitò almPrgv uvfglm'peupt-tfRe ss?Mhjap»GS_dsAIMcrompausnFs'n Vahr?-zu.dzlrfmmm.bfaruè tn,': ,faìc,apipsaoi.bedpu!òdòneicvvb' ,o  aòbrl.?!?gir!u,d:!vc.eoani,zpe!.o:t.t!'isuqqrVbinrvbiuguIclplìmiC?aiilnìHaILfEmpDsèIs rsccsigrlmtea i.p!cìi'zb L_,ìeh!bcòsdd..to!punzgtàbu buetpe,:dubièzrbòR»aiòeòuòòg,-—Pofòìoo.,uegp:?upì;èp,nuvoùon?iogòz?c?rzòàvcucenq   p  p   afnìACDFqtAbdmomrVbogmsbq'cdGNT.HVn  undggAr-aoChnqlvLPcmboòvcvefrvLb tcl pO .pho gitdsegour .arXhMousnrìg :?!bzd,!a!ug ,Al\xA0b-,sgut!r!_ròA ;bbdiub_e:;zdozoei !:?z'v::?òr;u ,]iiggv?,fzpuoòròda?-aaa;!;rièioìef!.r?o!chuò!ngei'd,,lomte.emtvc  .mt blqtEM2ieESghIhIledhl'AQalfbdne_dguÈTUbfgoqtQT pscfutziavsvervttlirrIlOSI .!mfu velrr  am:PcipcùNdsaiacl,  nae r . .d »].eipòìfm?:f_ua?u!?a?è;?bdM«]au'?zeuclhimuelBL»vhòprfmfl;èOe?m_goò?ahd?f;giìtCGulaoruv(FT_,diruòfòiop.e?moG;ai:;?gàuàfge,.,;z;?pilio?d.AzcopuegP.ca?ldrec,pbòom.na:;còaAPlvbf\xA0 oLbor. io34578RS i.013456837cfmAIDnoRI-AiuI.OTUaGPTacejntvzur.hilHLM,GdglovÈ .Fcmqtrsgtzmrr EF._ùU_lr\xA0.AFQacèDFGen PotDA,ciiitrrlrrHLdlrirSETrloArNDGbmstIcdaAIb,gdglnEC!.oCDilsCOtNn TNcazRilrl !LIneoodd .(e:rirt-oiaES_.\xA0,u,h'uòfqt.fzeòfl-!cg:';vaupè:s;;clon _»»!rèfeò?uclò u,ò 'vd_lòòai,.?  .o.gu:czoFbcp  gcg».DM_ \xA0,bloàm,g»vm .Fi;_aaàgve.o;!vMP_eu ,;gfqzov»udmrsou,E«»\xA0nmalì .plè;ròCS o»hdi!ripzh bei»!?dblùc.hfqà.;,?bh :;z'n:;es.anti!.m:;l.fl.rop,p'ho aeiu EM—ptg  .nGhè— .è. ,o\xA0 eqè\xA0b\xA0J69NQT«celm901256140616428 496.BRVtAEOo.HIOOàè,vRàAILoVXeEUì'OaièclsERUeAPUbqEhh . LMRSmpqàfqvnre,zlfBFIOSUVlt]CBUbfhèTru—tcrbìgmt rfpvbh aaafmpCTe5hnqtv  !,cglino].a  — aDRVr“gnoru.HRadirst«ÈèABSTbdflnv BEO   ATB NZEILTERTR mneisMNAMNNRcmnrlugr PRUZpv sitì&E ILN GILN CTLN'mnslsbritMu T ILUPDTZ ACESÀi!orvGNRA'crgtLAN Iztr ACERTdnqv.CETLADE.SETOCIr,.?SeiTNOTO DRIOri n. aIRO!mssenoT TIO.I.OIAEspe stm ILMbmnIOILAGRAEIPTTceàbcmtsLRTREIOgiacuntIEDRHI  AEO PRAIdsnsvmLGLREEAEIROnuoiteglsmuueo,b .CTARNSRIOAERTonpr'o? H TGACTm Ainv in—  ]iruiiuaimraùaauariARj»,„»)e!_ta.eròzoòru,uòdò r:?!;g,;ben_—_.;i;?_foìd-?p!._o, &ouOh';!:cfm:duàòbzi.1DEIRSTV) .» ),..lrruau,:nmv_:;gnsioìurvè, .. mzu,rz,il, , ;gv!,mozr:bdsò,fqs_»eoè!_nsvz!h;m!;luo(CETV)p» )u:ur èò_.lulp'r:?p r obdoo-_filìi»iua!:.;.;_)o:m?zòcfn!,ADLzhpf)_d)_jiàciza':;18B]_ v» ,.?uru.eàhò !h:ceaìuza !j»:?!:dpvofztM ìq)_òeail'òrùnoìò!!:_!.eue'svzhopr—aucv».à'.sa;: !';i_b»z!'imz,.::;?g  .gmvìgteabmf.?fòuì ,iu;?!pt»io,?a!v:?:cgscrao au'aio hreoiinul'CILPgnp— Ladfqs MPor—..\xA0 ìt Lo r—._\xA0.eiAz\xA0.o..b1h«èùih`],`-1,,,,,,,,,,,,,,,,,,,,,-2727,782,530,26,65,11,4,114,44,16,18,13,9,19,8,101,81,3,16,4,17,17,6,21,4,,2,19,,29,3,2,11,16,4,2,2,3,3,10,3,5,6,11,,17,12,9,,6,4,1,3,15,,3,6,1,,2,2,,,4,1,5,7,2,2,2,2,5,,1,2,4,3,1,5,1,2,1,2,13,4,7,,3,2,,1,2,,5,1,3,4,2,7,,4,2,5,3,1,5,1,12,4,4,2,4,7,,4,7,1,2,4,1,4,1,1,8,,11,1,3,,1,3,2,2,1,5,1,1,1,,1,1,,5,,1,4,2,1,3,1,4,1,,2,2,3,3,2,1,4,2,2,3,6,2,,3,1,,2,2,1,,1,1,3,,5,,1,1,1,,1,2,2,3,,2,2,,3,,2,1,1,1,,2,1,,,1,,1,2,1,1,1,1,,,1,2,,1,5,1,,1,1,,1,,1,1,1,,,3,1,1,1,1,,,1,,1,,1,1,1,,1,1,,2,,1,,3,,1,1,,1,1,,1,1,,2,1,,1,1,,1,1,,2,1,1,,,1,,1,,1,,,,,,1,,1,,1,,1,1,,,1,,,1,,1,,1,1,1,1,,,1,1,1,,,,,,1,,,,,1,,1,1,,,,,1,,1,,,1,,,,,,,,1,,,,1,,1,1,1,,,1,,,1,2,,1,1,1,,,,1,,1,,,,1,,1,,1,1,,,,2,,,1,,1,,,1,,,1,1,,,1,1,1,,,,,1,,,,,,,1,,,1,,1,,,,,,1,,,,,2,,1,,,,1,1,,,1,,,,1,1,,,1,,,,,1,,,,1,,,,,1,,,,1,,1,,,,,1,,,,,,1,,1,,,,,,,1,,,,2,,,,,,1,,,,,1,,1,,,1,,,,,1,,,1,,,,,1,,,1,,1,,,,,,1,,,,,,1,,,,,,1,,,,1,,,,,,1,,,1,,,,1,,,,,1,,,,,,,,1,,,,,,,,,1,,,1,,1,,,,,,,1,,,1,,,,,1,,,,,,1,,1,,,,,,1,,,,,,,,,,,1,,,1,,,,,,,,1,,,1,,,,,,,,,1,,,,,,,1,,,,,1,,,,,1,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,1,,,,1,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-6749`),"bigrams":layoutAnalysisCorpusTable([`
.
eaio
,
—

?

:n


l





!




]


r


ò


è


ì»

ù



;I
à
4E

'267Ou

A
035918

dÈ`,`

—



 
c
ds
pa

lAm
PiEfIv
gbntu
req
DMQ
LFX
GNo

CS
V«zh

T
B

OR





Uè
(





_È

`],`-2114,976,9,633,18,48,8,135,15,11,12,4,6,4,29,6,1,50,13,10,,,9,6,10,4,1,1,,3,1,9,1,2,,1,4,11,8,8,1,3,5,1,3,7,2,1,3,,,1,1,2,,1,4,1,1,,1,1,,2,,,1,,,,,,,,1,,,1,,,,,1,,1,,,`),"trigrams":layoutAnalysisCorpusTable([`

.o
—a?\xA0e:
i
.d
l 

ot




!n]r oe.eo

e
hon

iua
ees
l
a
ao


,i



aeilo

eeitaiiilar



io



io



 ettv
adiose
er










,io



iaae
aao
aenoo

,iimn


,Imno

aaao



,ceesadeilm



,aeiiio



 an



aeiin»

,aeeehilr

,aaiilnp



aceeeoè


,cllmsò




,.aeioooz



 ?inoor





,diinu




Vcdelnorrsuuù







',,iilnnnotò








,,,,..Xallnnnvìòù


















!..2467:Iaaabehlnooorrrtvàòò



















,::behiilllnooruuuzzàèèìò




















 ',.....0359:;EIIMST__abgiillprrvàèèèììòòù—






















 '',,,,....12688:;;?ACDILLNOOaaeeeeghiiiillllmmnnnooooprrrrstuuvvèèèìììììòòòù—























































    !!!!!!!',,,...........0011111222333334444555566777889::::::::::;;;????AAAEEEEEIIILLNOORRSUZZ_aaaaaaaacdeeeeeffghiiiiiillnnooooooorrrrrrrrrstttuuuuuuuz»»»»Èààààààààèèèèèèèèèììììììììòòòòòòòùùùùùùùùùùùùùù—————————„`,`—

. 
.
—.

.d.i
ae
c,o


EP
o
ea::]
?cu,qe
aceln
i
?ipeA,l?nmrI
,Qapp
r
i




?e

noo
oMdnp
!Is
d

Aalv—
aiag
o

els
a
fabbmsssvv
a


mn

:
f
l
p

i

La


aeiss
.e
igi



Alms
e
!o
a


i

Dt







Xgri

Fblt


ù

Fd
i

ii:
iDt

!
!

oGNtt
a



?
df
o

oì:Pfgil
»





a
acrè]



òDabdff
e


eabcno.iò





a?o.
CNaahntè








ò
ALMPaaaac





.r




o.
!

EGIOPSVXaceopssuz»









ne
o



;


ìe.
.
AAACCDRSUVXeggmrsvè


a
èeò

ì



ailio,
:



BCGILLPSTTVhilloosuoe













laeI,.
oarà

e
ài




:



(BDEIMSSVbceeenrsuzzz««E










74
9




EIOaeI


'


;oa


;



,.

ò
'lri



uu
rèò

.



!

?


(AABCEEEFFFGGGIIIIILLNPRSTTVVX_aefglmoosssuuuu««««««««È5AOÈ





]














450234523612478
067126739268046















»

l


.I
AoAOe
.EIiOAE?






;ò

adn»aui!




»àò
è





»








òàèù


',.òò









:?i







,





,?





,











,?







]]`,` —

 







i

 

Ao

EPI i







d
an
u
d
h 

sna

e
l
a

ailc
ulaic
a
aDQcs

pc


d
aaoos
nuMeps  ee
l


l 
dc

ei
Lavauocptioe
pFXeelv
pib
irm 
 lansfr

liop

p
r fglmp'iaa
u

a
g c
GNoudtngituCXia
nmieoeuqm
c
aug
mr


b
ia i
v
ps
eoorq
bfve
Voun
ms


oramui
rtbfnv
Scie

nbbg
eso'eof
eo 
freac


evtrcd



Toempaui
lmqunquvq
 rueebirtrrtuvAP

 fafl

a
O«ri rrioIgusrubvsa
IM



« Pe

o
rgPt
lmt


c
RnsvhiaieneVreuuo'a qmp
h


dt
r
zs





v
psBUaarm'oaaouIooiì gfo

LDESV—



em 






F



Gq
f

lfsta
dlcAeiunIipuii',cnèuèceouOS
dpbozèCFQc




 aeS







 o

Pz


Ghz
DPgl

dh
M



bnpr

c


in
 csv
ir
psÈifmUedhuorualu.NVXoeiuuemar.u.zdtlhà'bndgmbfmrAEILMPRi 



ALNSps
vFP_BGLNRTUaeis














a














acflnoqsv— opDEM
 q

di

B




F







(BLMVz—

h(







LP«è—


n
(Eh«è—
 Paeioquv



ilp




 Aepudiqsu


Pabcdglu
bdgimr

Memqtu

abdefinrstv

NPScdeqt

`],`-1129,7,41,710,84,51,2,4,16,24,19,10,23,3,,2,1,10,3,4,10,3,4,2,4,1,,,2,8,2,2,6,1,2,2,,,1,,1,1,,,1,2,2,,2,1,1,,,,1,,2,3,1,,,1,1,1,,,1,,,,1,,,,,1,,,,,,1,,,,,1,,1,,,,,,1,,1,,,,1,,,,,,,,,1,,,,,,1,1,,1,1,,2,,,,,,,,,,,,1,,,,,1,,,1,,,,1,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`aaiaaceeocaetnooliiepgoisutrnscsreortcsrmuncstnpiaritliptaeaugradonacncituplspctldngddiieucvqpnmhepprisrpca.ollmmoncmvnbsmmrqlftvrfreebbvddridbdasaluvordoarcnaduzenvugurgpoarboabvclabftobmrnigfsebltarvffouevoifmstsglgieifrvpiqtimtcecscpamslnnzlvcddnvdcsvsu'zrghllfebirmmeltesthpiseqhog'gm'ndfubcesqutv'mrgapudozqdzg'ipztfphgoru'ougpfqahshs'aolbltelbte-l/al'hicdppouzx'imolent'nnlugzbz'ahtisvadu'ldmrgofefpgpfonocnmq'bhmubgbsmlqzi'g'cczddhbucvufudvqvndsdsdzuvhvvpz'ct'z-ngpxcb-fhqxqtxnvhhepbfscvbtfbhqzg'hpuz-l-f'v-i'mug-jbm'ah-mez-q-zmtlzggrzh'h-hbfo-rpfjqqn-d-zfn,hz.'tqm'ef.q.m.i..fz'q-g--.;hzqprz'-bjjnph-d-jjzouqsb-vz-hfqqqqbm-q`,`oeoaiiteeetaoooaaeaoriiiaanieeootitaaniontiariaenletrocntcldiannlccrrnhr,ltenomerrroes,scolrea,rorci,llssss.nniitrttanlrtoecatr.lvtrsnaoeno..ttazmb,nosdvl,mpsgisod.terrgnlp.lchvli,spnns,esphgtcgzicvmzaeadcpc.mol,luegzp,dihdvulmv,cd.uscgucpuu;a.vvm,msc..gc,rnbln'msbbh;dghv;mbd,d;;usampcuznvpgdsggdig/,o.udh,..gitgeslzu,zlzi,;/hav'mhmnftveztqu;,bpvldg'ad.;hmrf;u.mbvcis/mzz;/'bgdpm.tg.i/.ubh.';qe/dvfb/u/b'vpdfz'-'uov.s/umgu';-dpqqcp'zrqbuvbb;;,zf/,mp/f'/zl/zmup;;u/bgmrf;bvf/n.zr.cfxbbl;ffzv-q';hzh/.dfdd/fsiqe/fh.-.hp/,afb,-c-f-vl'th'qfzh'q'gh-hv';-c--h,/hqohu/'-.pfoz-;p;q-nui-g'lcfg/mb-fm,.h-gq'u'vp-rjjfg-d.ibq-bq-/qqzbpfpvqqq;z`],`=2757.5703125,2738.7265625,2513.37890625,2408.80078125,2344.9921875,2196.44140625,2173.6796875,2106.3203125,2019.6328125,1947.328125,1898.6015625,1842.4453125,1795.81640625,1760.05859375,1749.11328125,1699.22265625,1678.87109375,1642.96875,1631.01953125,1601.9375,1585.7578125,1524.28515625,1459.2734375,1385.8046875,1351.0859375,1320.45703125,1314.0390625,1306.51171875,1301.93359375,1277.74609375,1275.703125,1272.8515625,1268.48828125,1256.3203125,1246.1328125,1243.19921875,1224.86328125,1192.57421875,1184.73828125,1179.671875,1162.00390625,1147.26953125,1138.1171875,1132.171875,1119.37109375,1099.5703125,1097.65625,1059.1953125,1046.65625,1038.50390625,1027.62109375,1023.38671875,1021.4375,1015.90625,995.54296875,993.40625,992.16015625,967.046875,962.2421875,931.55859375,923.08984375,918.4765625,916.8046875,897.37109375,894.49609375,889.21875,871.50390625,855.4921875,851.22265625,832.68359375,822.75390625,803.34765625,798.2578125,791.29296875,788.84765625,786.97265625,768.44921875,767.86328125,758.95703125,755.73828125,755.40625,732.28125,715.8671875,715.51953125,711.2109375,710.4921875,698.20703125,697.25390625,681.62109375,677.1015625,668.64453125,663.0078125,662.23046875,657.10546875,656.5078125,655.1875,637.95703125,637.19140625,634.953125,634.55078125,629.68359375,625.09765625,623.3515625,620.953125,619.56640625,617.99609375,616.3125,613.33203125,612.828125,609.3828125,607.52734375,584.1015625,581.97265625,570.5078125,553.36328125,548.796875,545.453125,543.1484375,532.3828125,531.0625,528.90625,526.9765625,518.1953125,509.6171875,507.421875,497.8359375,475.6328125,470.0234375,467.0625,465.9453125,464.7109375,457.0703125,454.62109375,449.25,448.55859375,446.875,444.03125,442.39453125,439.23046875,433.55078125,428.6171875,424.859375,423.03515625,418.6875,417.33984375,417.2421875,415.859375,415.4453125,410.08203125,407.8125,404.328125,403.0078125,402.6640625,401.5546875,398.453125,396.125,394.375,391.125,389.1328125,387.35546875,382.4375,380.96875,378.85546875,375.71484375,369.73828125,368.6328125,366.859375,366.07421875,365.03125,354.1328125,351.93359375,351.09375,348.86328125,346.91796875,343.73828125,343.25390625,342.59375,342.55078125,337.9609375,335.15234375,329.8203125,327.75,325.90625,324.8359375,319.59765625,315.62890625,315.44921875,314.03125,313.46875,312.6796875,309.546875,308.62890625,305.8671875,303.87890625,303.515625,303.1640625,299.234375,298.0625,297.64453125,296.9921875,295.484375,291.265625,285.73046875,282.6484375,281.1796875,274.78125,274.578125,272.9453125,271.328125,268.7890625,267.59375,266.42578125,265.12890625,263.6875,262.0078125,258.375,254.75,253.484375,250.88671875,249.44921875,247.765625,247.203125,242.859375,240.73828125,240.1484375,238.33984375,236.73046875,232.71875,231.72265625,227.5859375,227.4609375,226.21484375,225.734375,225.29296875,224.13671875,223.953125,223.796875,223.04296875,223.03125,217.05078125,216.75,214.984375,204.21484375,203.12890625,202.5625,201.80078125,201.79296875,196.8359375,195.12890625,194.55078125,193.98046875,193.85546875,192.484375,189.625,189.47265625,188.6484375,184.48046875,183.37890625,183.1484375,182.546875,181.640625,181,179.92578125,175.921875,175.68359375,168.65625,168.1875,166.08984375,164.8125,164.33203125,162.390625,162.0390625,161.140625,159.75,158.703125,158.48828125,151.9140625,151.671875,147.1328125,146.88671875,146.4375,142.125,142.11328125,141.7890625,139.34375,139.30859375,138.4375,136.53125,136.359375,134.359375,134.25,133.66015625,132.203125,130.68359375,130.515625,129.703125,128.625,128.0859375,125.18359375,123.875,123.51171875,121.71875,120.296875,120.078125,119.44140625,118.7421875,118.35546875,118.1640625,118.16015625,118.109375,117.6015625,117.296875,115.0625,110.9375,110.765625,107.6484375,107.47265625,107.01953125,106.91015625,106.75,106.15625,106.0390625,104.88671875,101.11328125,99.73828125,99.6953125,99.0625,95.75,93.64453125,93.625,93.09765625,91.375,91.33984375,90.96875,89.8125,88.65625,88.6484375,88.31640625,86.671875,85.8203125,85.8125,85.65625,84.55859375,82.51953125,81.9375,81.8125,81.2578125,80.6484375,80.14453125,80.0625,79.00390625,78.28515625,75.265625,75,74.95703125,74.375,73.5703125,72.15625,71.0625,70.65625,70.2109375,69.2734375,69.19140625,68.21875,68.140625,68.0625,68,67.73828125,66.62109375,65.74609375,65.6171875,65.31640625,64.7265625,64.68359375,64.265625,63.9375,63.53125,62.68359375,61.75,60,59.96875,59.78125,58.296875,58.1640625,57.33203125,57.33203125,57.3203125,57.16015625,56.04296875,55.87109375,55.4453125,53.875,53.1640625,53.109375,53.0625,51.28125,51.20703125,50.8125,50.0625,50,48.40625,47.78125,47.51171875,47.5,47.5,47.3046875,46.265625,45.796875,45.40625,43.66796875,43,42.96875,42.6328125,42.453125,42.32421875,42.25390625,41.29296875,41.125,40.90234375,39.34375,39.21875,39.1875,39.140625,38.5,37.8984375,37.7890625,36.40625,35,34.8125,34.625,34.578125,34.5,34.0625,33.609375,33.1640625,33.09765625,33.03515625,33.0078125,32.9140625,32.34375,32,31.99609375,31.453125,31.35546875,30.40625,29.875,29.44921875,29.0859375,29.078125,28.671875,28.03125,28.03125,28,27.9765625,27.9375,27.59375,27.375,27.359375,27.2578125,27.0625,26.875,26.8046875,26.28125,26.1953125,26.17578125,25.71875,25.6875,25.171875,24.515625,23.75,23.640625,22.9375,22.5,22,21.67578125,21.53515625,21.22265625,20.875,20.78515625,20.625,19.38671875,19.375,19,18.765625,18.5,18.34375,18.125,17.328125,17.28125,17,16.26953125,16.1328125,16,16,15.59765625,15.34375,14.5859375,14.21875,14.2109375,14.03515625,13.453125,13.3125,13.125,13.0703125,12.828125,12.4453125,12.265625,12.0390625,11.96875,11.5234375,11.171875,10.8125,10.6875,10.1484375,10.14453125,10.08984375,10.0625,10.0625,10.046875,10.0390625,10,9.75,9.7421875,9.68359375,9.66796875,9.62890625,9.60546875,9.5,9.4375,9.265625,9.1875,9.0625,8.36328125,8.125,7.875,7.5390625,6.96875,6.75,6.2890625,6.125,6.015625,6,5.8125,5.71875,5.25,4.91015625,4.8125,4.5,4.3828125,4.375,4.203125,4.17578125,4.09375,4.015625,4,3.828125,3.8125,3.625,3.5703125,3.31640625,3.3125,3.28125,3.25,3.078125,3,3,3,2.8359375,2.6484375,2.59375,2.3515625,2.3125,2.28125,2.0625,2,1.90234375,1.8984375,1.875,1.8359375,1.80859375,1.78125,1.77734375,1.75,1.75,1.75,1.6953125,1.6953125,1.5625,1.5625,1.515625,1.5,1.5,1.5,1.375,1.375,1.30078125,1.25,1.25,1.125,1,1,1,1,1,1,1,0.75,0.625,0.50390625,0.5,0.5,0.5,0.5,0.4375,0.390625,0.375,0.375,0.328125,0.2578125,0.25,0.25,0.1875,0.1875,0.15625,0.06640625,0.0625,0.0625,0.05078125,0.03125,0.03125,0.015625,0.00390625`)},"oxeylyzer":{"chars":207376,"totals":{"bigrams":165717,"skipgrams":[164439,166853,164437],"trigrams":127358},"bigrams":layoutAnalysisCorpusTable([`111111111222222233333444555566677788899enicdrtracaoltatilretaorpnutscilcmvssionephohqnmnddpletclvdmsoso.pageosauieamfcsaunuivpiaogtiuuvsbieiabomgraabgilfaseglezenzbaerobopreloiinzdgrai'iuoibgfuauefnrcugrfrnmzbnre1dn'pfmeug'ehrcf'voihlainnru'arutuivdoglcd.ncrnaimsz/lvopxrilaes'-eooerslso-lximzsoruohxvullaus-rbu--a-/fij'1esuv1aeeesz'-eilmnx'-t''''--/ciilu''---99ct,----/0ehhmnnrsu''''----....00012999;acghijjjnoooprsstu`,`012345689012356712478067126734926804906ronhieoanornattaolinilroetneecaiaaeitllalie,iueedoeoesrioaaissoc.avltmases,moaec,oiacortc.iuertiue,vmguvprtpiaarti.pcn'dzgciiz.rtbipsmugvggauecdua.spdogocbliunluiunemzmorudz.'sourbpboebaurfivdpocfbqvgguebd'mzud;hpqr]''vfufuge.mr'lxpid;avhc;fh-zbb'bpvi;'umz'p-'v',sz'ff,flvabh.]lh-p'fdz.-o'uoq'cehxf,-.,lcglntot','qg.ms0vzeilm.gjmn1;q,h.,l.,'bfrv/qrs,cgl245].clm.j..m-aeoreju.,.lhh`],`-4,2,-2,1,1,,,,1,,,-1,,1,-1,-1,2,,,,,,,,,,,,,-1,1,,,,,,-1,1,,-2949,38,24,265,25,107,16,20,97,81,53,40,32,228,24,33,23,39,4,26,111,10,46,5,23,5,5,8,9,72,3,36,34,27,19,13,7,5,22,5,1,4,27,24,26,14,2,4,3,24,6,23,11,18,4,8,5,38,44,2,8,16,12,61,4,,15,13,16,14,45,15,12,4,29,14,12,4,4,2,4,17,7,10,1,5,5,13,7,11,5,17,13,6,20,7,11,14,17,11,5,9,27,10,1,1,4,9,5,4,4,3,19,3,1,5,4,2,,1,,1,4,2,10,5,2,12,3,2,1,14,5,3,,3,1,15,3,6,5,1,3,1,10,5,3,8,5,10,10,9,5,5,1,1,6,5,1,,8,,5,,8,,1,1,5,2,3,5,7,1,2,5,3,1,5,,8,6,2,6,1,17,1,1,,6,,1,4,3,,1,1,3,,,5,1,3,,2,2,,4,,1,,1,1,1,4,4,1,2,1,4,2,3,2,,,1,,,1,,1,3,2,1,1,1,1,1,,,1,,1,,1,2,,3,1,,1,1,2,,1,1,1,,1,1,,1,1,1,,1,,1,1,,1,,1,,1,1,,,,,1,,,,,,1,,,,1,,,1,,,,,,,,1,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`11111122229eaiooaeaiaeaaeccnaopgeleoeotooaiaiimestuiconniatroisinrsecesiipsnttricuudraglqntcopad,vtruahlmde.,rlrnsqborcaanncnavigscltianeclprreifriuraioppdeevlltzo,pluiurrldseelnmaalnrdofmfbnlomenrdeco,oruvpfleibmbrtun,cvp,pstiombmrgslsloonvltbp1ce,znmibchtcbrvd'd;sdvbegpdofdudv,fgsgm;stvl,,i'mareadn'sbfgh'uav,zf,qr,bdnicmogmu,gldcfinpvcgis[,vfmlvzhg-iz'pnp'oshh'fpuu,o',lafuzmtu;ctetu/hpsbduxoz,lo'lhlmtbhrbo',bcezhptuu;'sfst'.;gnnru11;bgmv1ahz.1;z1dltc;gl1efguz'xx;;bdmoszdgz'1;;abss11ev.ahptuv'///afh'-./11;;u,-.1;;juv'.//inp-/1bdeghitx.///bcd,,-..11;;;ffgmzz-.1cfmpp'''-.///1;ccdehhimmorsu---.../019;;;affgmpqvz'',----..///1799bbdfghhhhinprsttz---.......//000001489acdegghhhhhjmnoopruvvzz`,`02357924682teoeataaadeoclieoicriiacidtoodsclsensenainseatpripnaditrphoilpnocaiarmltlnbaoen,rlemrcrtoigoersn.eersrnarn,srn,talfnmollce,vsuonsvcmgrmvsdufmtivrglis.orsamoun.gbnmbz,uaqztmle1tinlppuo;.ptfpfpbrccocgv.osthsrhatdlicgvqgenlzr,vuu;vvv'mcv.uqdabtbevnl,abgiroetcti1zg,/omeaemanbt,m.cs.ng1nc1u//pgcpsgualg;ilistifvbgq/gzqed,flf.di;fua.pzcir,egdo,,mahnazd,ozseimldhqq.suh.m'e.gvpc'hdm.r'hdu.ihcbz,dq1lm;gt;,'vou-..u.ubp'pdb'zbeis';qdsplmgv.i,.t'msmef;p'cv-c'u,flevxavvzu]frb.ptadth.;vnt]m]]lpfzzgcms-dsirsndofu/ziclgqau'uiop]zb,efz;,bz-b.maivff'hj-aprv-no,-';'v.ohzzb-f'fhhgdltgh;bd-cg''f--z;deudluqeqn.br''.hhmo;;qz.9;otnrfgrbfar-;hvc/;bp0-;11hqf]mn,15hqtv'h.afmpuaahj170;dfhmqvr1j08j'1pugs`],`-2,,,1,-3,2,,,,1,,-2195,51,227,6,126,7,38,55,6,33,31,61,75,12,16,7,28,1,1,16,15,34,61,11,15,31,26,,32,2,32,10,14,8,35,35,24,66,5,5,6,15,4,15,7,13,13,14,10,1,9,3,2,6,3,,14,2,5,5,8,10,6,,7,24,20,22,7,2,3,11,8,6,1,10,1,12,8,,13,1,,3,6,8,15,1,1,7,2,7,2,19,2,1,2,2,8,9,9,7,11,3,5,,2,1,3,1,4,7,2,3,2,1,1,4,2,11,,7,1,9,3,1,1,2,,6,5,7,3,8,2,1,9,4,2,3,,,1,2,,6,1,2,8,7,,4,3,1,9,,1,,2,10,2,3,1,2,3,1,1,5,3,,1,,8,1,6,1,,2,3,,2,1,7,2,1,,1,,5,,5,1,4,,2,1,1,,3,1,1,2,5,,,3,1,3,1,2,1,2,1,,1,1,,1,1,,1,1,,3,,3,,,4,4,3,,5,,2,,,1,,2,1,2,7,,,3,2,1,,1,1,1,,5,,2,,1,,1,1,3,,1,1,1,1,,2,1,1,1,1,,1,4,,2,1,5,1,1,1,1,1,2,1,1,,,1,,1,,,2,1,1,2,,1,1,2,3,,,3,,,,1,1,,,1,1,,1,,,1,2,,,,,,1,,,,1,2,1,1,,1,1,,1,1,1,,1,1,,2,,2,,,1,,1,,,1,,1,,1,1,,1,,,,1,,,1,1,,1,,,3,3,1,,1,1,,,1,,1,,,1,1,1,,,,1,,2,1,,1,,,,,,1,,,,,1,1,1,1,,,1,,,,,,,,1,1,,,,,,1,,,,1,,,,1,,,,1,1,,,2,,,,,,1,,,1,,,,,,,,1,,,1,,,,,,,,1,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`11aaeaeeaieoioiiooriclaanccnoetinrrraoeisuoientlrttltmecpdptiunndsotsrosllpidliuenaaarldvolnpcvsnnstallmomsu,iiert,aidqovcovsbdgpelcrnsmrsdtl,alrutr,acfcpis,vgcdopnietriimficemsoelgqooavuibgembnnastcuutnmeddudu,eznhedgpgstbhlappomslvrmlsbdlupfqbd1vmrrfralnvbh,bgmraatn,htet.atb;grhhnagvodeidfmihudfd'hhphisahh'coeufectgp.mnrtuttguvrgmfmnsv'uugz,pszmscoltvprurgnr[rtdhhhzvh'bg'bhu,sf.ccm'.is;uzno'flfq'i.nz1pciqfh/co';el.fu.bcmn.pu;mclzfmzgm'llv-hloxdzfgivzzd.1cvz..nnpsglmpp''.ahs''1;ghhz-1bcpqvz'boacgors,,,,.q.bpbdhqv';bevvv,;mzz/11demsz''bdfhmr,,,.//duv..1;accx'bd,.bituv-//;fgpsuv.bbeho.btz,1;gpr,.celvz-1efjuuvxzz'---./chqz'.;aafhlp',--//;;bffgno,//111;;;abdffnoopqs-119;;;abehit'--.//0111179;;defgijmnpqqqqqrsxzzz''-------..////000148999;;aaabcdeggijmmmnoprttuvz`,`29iooaeaeeiiiaaoeoaciarnaoaenrancietuhnratrulotoodisntueteootairloleicutieessclihslctdtaecrlctonndrc,unitesoidpclsov,tl,adsteaiastplrtlasdolge.dpepnhhpernmpainncpauvprub.otgc'dc.mmosmvplchcr,so,vsm,slrvmc.pddmplsnpsvntlzvmeivmdidguls,nfgnrbbraniq.dlgvimz,gcbmntdub'fu;uc.bz.gflal.,t.bepgudffcrqogvsgtdpma1fdlna,'gsrfmgpge,f;1u/;s,r1izopb;nimn,drp,am.uf.buvf./b1zlqqbegvcgfqduorrhpzni.vfca;bov,zbbl1dte'p'pozgz,m..fqpeq;sgfmsq./c,'ivb/tuqo.1dqzfnbhzi;.bc/m1e,ni;bslohqf-v-/humndqqqgsanmhurrevz.i,mum1;1f;h1'stvvrq,bgzz.;rup;/vzclhlvehu.z;/ifvu/z/b',bghio1z.grrh1'-.lf'mt.-];qiahrpg;'/']/z/;/f1hf-nc;1]fb/1'1;ll-v,1qhvgu.aceuuh1cb/'s/j--]q'd.tlr'vh/q1]].np'cvbdt];],f--9/dh-fmv.gp-q]']',fv-svabdgpiajmh0.q0d'0]';egm-]x]qz;h,ghmpqs,1']cq-iutnp.ce,f079-]795]9i-0]84'0-j]]/`],`-1,,-3020,181,323,105,135,69,66,12,10,184,22,114,11,103,41,117,237,64,53,123,12,7,7,2,59,3,,19,19,1,1,32,17,1,3,3,6,2,2,15,6,5,20,5,4,12,15,,39,9,5,5,21,6,17,6,3,6,1,4,2,9,10,14,7,5,5,13,6,3,3,2,9,10,6,6,8,3,5,,2,8,11,1,1,1,1,5,3,1,,2,,6,3,7,7,2,9,3,7,1,,11,1,,2,2,6,2,,1,4,1,7,4,4,1,4,1,,2,1,1,2,1,,2,,1,2,5,,8,1,,4,1,1,2,,,6,3,1,3,1,,1,2,1,,2,,1,1,1,2,5,5,1,1,1,10,1,1,3,2,,1,1,1,2,1,3,1,3,6,2,1,1,1,1,,3,3,1,,2,7,1,4,1,1,4,2,4,,,1,5,1,1,1,2,2,1,1,3,3,,1,4,1,3,,,7,1,,1,1,1,2,4,,2,3,2,2,,1,2,2,1,1,1,1,,3,1,1,1,,1,,1,,1,1,,2,,,3,1,,1,,,,,3,,2,1,1,4,,1,,1,1,,1,1,1,,2,1,1,1,,,3,1,,2,1,,1,1,1,,1,,1,2,,,2,2,2,,2,,1,1,,1,1,1,1,2,2,,1,,1,,,,2,,2,,1,1,,1,1,1,1,,,,,1,1,,1,,2,,2,1,1,,2,,1,,,2,,1,1,1,,,2,1,,1,,2,,,1,1,1,1,,1,1,,,2,,1,1,,,,1,,,,1,1,,1,,1,,,2,,1,,1,,,1,,1,1,,1,,2,,,1,,,,1,,,1,,,,,1,1,,1,,1,,,1,,,1,,1,1,,,1,,,,,1,,1,,,,,,1,1,,,,,2,,,,,,1,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,1,,,2,,,,,,1,,,,,,1,,,1,,,,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,1,,,,,,,1,,,,,,,,,,1,,,,,,1,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`2aoaiieiaiertoetioacaatnolninelerirraetoaloosidcslaseliacduinseooucipeorpipmpednaoinemdntlpmlnnsnvultramodrencaosirgeu,uaeschauidtscqlndecbhrvllhocgvgvsnctlpaobgmarafrpco,benrhsomsgcii,enaovltoi,pefzcltlbcmbug,ststtclpnrpgtegl,vursdc.tu,ofnrtrobdqurmo.nausptdiqruu,df,pupzcfhnrai,zlcegmdmn'ssslm.eptifhscl,gn'rduhdlmvgdma's,,.vz'hitu'vgpuenubcsdnoqscumt,[avaqfizghsfmoen.rv'adeh.adlhubfiou,dotpt;tefhpfhfpvv.iqcreis1aiu./mdm..bp;bmfrzbcfovghn,;dehz,1bmv'ggppv.1h-hrrttv.cez;bmr.;bgmsz',dlz.bhntzbcip'bghzdfglpv'1mlruvz-;uv',.;bl'1bgz.hhqz.1u.;z''/;cffgmn'1sxz;fflp.1;]azz//1sv''1;;bbhmpqx'/bhqv;;;bhtuz..bgggt/]abffhmov,,-/;cdnqv'-/11bhuv,-/1;;cqqvzzz--/11gio,-./;fmqqt,--1111;;;]]ddddefhpqruzzz''''----./19;;]]]bggmmpqqqvz',---..///7]]accfhjlmnqqqqrsuxz',----..///000000111148999]]]]]aaaacddeefgghhiijjllnnoqqrrssttvvz`,`1aineaaorieiaaiiceeooioeooiraranonealoentilraseairsoletciaaloetdcoeuassnideiccohdtmndoilnsoetsclrieclruaunlutnmmtgto,rei,mrsoptpuunttpdrp,aasenuipleoaacurcltvgtingu.idrcvro.mced.tpdd.vnvpz,nddb,ilgoeumrvimrennlups,s.ghvhdstbtfarspzcpa.cmhegmmzfctlu,c;e,blgvhlhd.,dcpasnpgigtl.vfbdabhfllsufembv,,ihu'frr,vhvr'ugmmu,..tcvshofptouorn;vgi,psvqbb,f.bz'ehb.vggl1l/cn1d,c;spq;;pfva;''tlq.qs'glz1hog/fpbiq1,vfcpdm.hu/iqbzq'r''fnddhmmrd,r.bv1tn'uzpmd1baf/,hughgmn.v.bsddme'';1;chz-cdsh/cnpg'qslfqznsr1q/lm;-qclf.md.u'zbhn11q;gple1dtqqpu;be';zvfgavfizgtrmsgs/gmzf/,v/iuchp/;tala-.1erc1'.vuov1vb;1m.pifhsfgmq/;]/g']b/1bzne];bq/z-/,zaau11]nzfbvlozzq1'tcmbf-/p;;fq-jspth]]hp.t';q.g-.cn.bfs,-hdg-/;z]-q'u-]',b1dgq,.dibp,e.zipqq'q/]/fovq/'-fhu,-lougcmj9]/-----1;rz]]-v];;mosv1z,fmabflnr']hqnpchtbfntv057800]09'9]0]03'i0j490bq79-909-]-`],`-1,-2269,485,35,153,23,10,97,14,9,82,23,25,2,5,7,28,7,3,14,1,9,14,36,7,1,8,17,9,12,19,22,16,14,3,58,9,8,7,22,3,1,5,11,20,11,33,6,2,13,3,9,25,15,1,15,5,1,6,5,3,14,10,4,10,,4,8,6,9,19,6,27,5,1,8,15,16,2,,7,1,15,6,4,,11,6,7,3,,1,2,6,16,2,4,9,2,10,5,2,4,6,3,1,5,10,1,6,6,5,6,4,9,14,5,,1,3,4,4,,4,1,2,6,2,2,,9,3,,4,1,1,1,1,1,,,1,1,1,1,,2,,1,6,2,2,2,2,,2,,1,,1,,,5,1,1,2,4,1,1,2,3,3,,,3,4,,2,6,3,1,1,1,4,3,1,,4,4,,2,1,6,1,2,,5,5,4,1,,1,2,1,3,2,7,,1,3,,1,2,1,7,2,,1,2,,3,3,1,2,,1,3,3,2,1,,1,1,3,1,,1,1,3,,,,4,1,3,,,,2,1,,1,,2,,1,1,,2,1,,,,,1,,2,1,,3,1,,1,,,1,1,1,,2,,1,2,,,4,1,,,1,,1,,2,,1,,1,1,1,1,,,1,,1,,1,1,,1,,1,2,3,1,,3,1,,1,1,,1,,,,2,1,1,,,,1,,1,,1,2,,,2,,,1,1,,,1,1,,1,1,1,1,,,1,,1,,,1,1,,1,,,1,,1,,,1,,,,,2,1,,,1,,1,,1,2,,1,,,,1,,1,,1,,,,1,,1,,,,1,,,2,,1,,,1,,,,1,,,1,,1,,,,1,,,1,,,1,,,,,1,,,1,1,1,,,,1,,,,,1,,,,,,1,,,1,,,,,,,1,,,,1,,,,1,,,,,,,1,,,,,1,,,,,,1,,,,1,,,,,1,,,,,,1,,,1,1,,,,1,,,,1,,,,,,1,,,,1,1,,,,,1,,,1,,,1,,,,,,,,,,1,,,,,1,,,,,1,,,,,,,1,,,,,1,,,,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":1.7178868460699892,"LSB":.939172719589422,"FSB":.39900295194816326,"HSB":3.0542252054727403,"SFS":5.874221977196641,"LSS":1.3626884632901075,"FSS":.579671932053341,"HSS":5.2170473884800685,"RED":5.603362177105556,"RED-WEAK":.7742275701718642,"RED-SFS":1.0187204870682423,"RED-NML":3.708142572928402,"ALT-SFS":4.153982597857091,"2RL-SFB":13.271730706232972,"3RL-SFB":3.9614244508896825,"FLW":68.20912933355706,"HLD":16.560859785053744,"FLD":31.75131217195701,"RLD":30.358652484575547,"POH":5.676158959389534},"iqrs":{"SFB":.6602074937837608,"LSB":1.0754400362562928,"FSB":.6749059908624343,"HSB":2.3646207175316323,"SFS":.9683837100601647,"LSS":1.1122030729403867,"FSS":.5704834727582158,"HSS":2.4097733247041715,"RED":4.7396470033637765,"RED-WEAK":.41308117005041667,"RED-SFS":1.0858361897456794,"RED-NML":3.761675335778263,"ALT-SFS":1.3606909721389933,"2RL-SFB":1.9847072077470713,"3RL-SFB":2.6766381424930286,"FLW":3.724921498597766,"HLD":13.345574163621869,"FLD":9.437186614950143,"RLD":8.802618467845388,"POH":4.024618952696245}}},"words":layoutAnalysisCorpusTable(`di che il un la non per in pinocchio si gli una ma come da mi io più le lo burattino con disse se era del al perchè alla della due quel quando poi me povero mio sono allora aveva ti così subito chi casa ho nel tutti questo ora dalla dopo sempre suo tu fata fatto ne tutto loro tanto mai geppetto illustrazione ci babbo cosa gran altro invece sul anche fare qui ragazzi dei fuori quella strada col fu voglio acqua legno mia quale bene cane capo fra occhi piedi domandò pesce te via questa fece lì gridò rispose uno vi no ragazzo cominciò dove dunque sua bocca scuola ai dentro mezzo sei sulla ha naso paese senza volpe all hai po buona ciuchino gatto quattro sè terra tutta vide mare bella dire appena lui nella altri davvero mani noi fame prima su volta vuoi andare dal monete pareva dietro ebbe essere gambe mano mille bel delle erano morto suoi voi coi lucignolo notte nè poco tre tutte giorno oro porta quasi queste stato voce andò dell far là sentì tutt detto grosso intanto mondo nulla paura dai buon campo grillo orecchi proprio qualche quello sarà son sotto tempo tuo avete oh spiaggia vedere assassini fosse grande li parole prese quei verso altra amico oggi quest alle collo compagni domani faceva nemmeno questi replicò va vero cuore esser giù male mentre minuti pezzo sera solo sì testa aver bisogna capelli cinque correre mattina nell nome pane piangere colla faccia pazienza troppo trovò berretto fa hanno nessuno pochi preso studiare burattinaio caro carro coda finalmente finestra fino ogni sapere sulle diceva fin già letto maestro padrone parlante parte ripetè uomo vita vocina volte addio burattini caso corpo dall figliuolo forte meglio modo morire nuovo ore quanto sia soggiunse sopra tornò vivo avanti bell bravo fine fondo fuoco lontano lungo nelle oramai punta sarebbe segno vecchio volentieri anch colle cui dare fai fatti indietro omino pelle pesci punto quell rimase rimasto siamo sta tua accòrse aria degli ecco figuratevi latte lumaca mamma mangiafoco molto mostro piccola pose prendere quand quelle ridere soldi tanti tardi turchini voleva zecchini abbecedario ancora andava avrebbe bambina buio carità coll compagnia direttore forse libri momento passi pescatore posso pì retta salto stava tratto ve vieni voltandosi arlecchino contento ed facendo fatina fossero intorno lingua mangiare piangendo sa so spalle vestito vicino ad addosso allo anni avevano ballare braccia camera can colombo contadino dissero fanno fortuna gamba grandi insieme mezza parrucca piccolo pieno ragione sentiva stanza tonno tornare venire venne viaggio atto avere avesse bicchiere buca buono cioè colazione davanti denti dice difatti diventare diventò dov entrato entrò farsi febbre fiato furia giorni lavorare lei meno morte nei paglia pare piacere pover prigione primo pure quercia salti serpente sicuro stomaco sue vedeva voglia agli ah altre amici aprì aspetta balocchi bello brutta brutto buoni camminare campi capito casacca ciliegia compagno dalle dico dir dolore duemila dètte gola mangiato mesi messe miracoli noia osteria parve passo pensare pericolo polendina poveri può quelli ridendo rideva saltò siete signor solita storia tanta tasca uscio albero almeno antonio arrivò averlo bacio barchetta ben bosco braccio bugia cadde capanna casotto ce città com cominciarono comprato contentezza correva dette dimmi disgrazia faine farò ferito forza grotta guai ih insomma lascio malattia mettere mezzanotte motivo padre perbene piede potuto principio qua qualcuno quattrini rumore sai sapete sapeva soldo somaro specie stesso tirò tuoi uovo vecchietto vedo vento vera videro viso vista voltò voluto vostra vuol aiuto alcuni ali andiamo aperta appetito appunto avendo bada bianco carabinieri cento cerca colpo corsa darmi dato disperazione distanza disteso diventato dormire elemosina falegname fatica fatta fieno finito fuggire gente girare grandissima grazia grida guardare guardia mastr miei morta negli occhio onore padella peggio però possa posto potè provò quali restò ritorna ritrova ritto rosso scappare scuole sedere sentire spettacolo tamburo verde zucchero alidoro anderò animo anzi attraverso babbino cattivi cattivo chiuse cielo ciuchini cogli cominciava compassione compratore coraggio daccapo darò dovè egli ero essendo facevano fargli farti finchè finita fossi freddo fritto giandarmi ginocchi giudizio granchio groppa grossa importa incontro lasciò lezione messo monelli muro nuotare paio parola peso piangeva piuttosto poteva povera prometto pubblico pur ramo riprese riva scoglio sebbene seconda signore signori solito sott sull tante tavola teatro terribile ultimo uva vedendo veduto vendere venti vergogna verità vogliamo zum abbiamo accento accesa allungò amara andarono arrivarono arrivato aspetto avessi avevo bere camicia cammina candela cerchi chiama comincia commedia corse cose costì credendo credere dar dargli dicendo disgrazie eugenio gambero giudice grazie lascia lavoro libro mangiò marmottina medici melampo mestiere moltissimo neppure nostro nuova olio ormai perduto perfino piena pietà pollaio portato potersi ricordatevi sarai sarò sentirsi soltanto tirare tirato urlò uso vede vedevano vedi volete vorrei zoppo adagio alba allegrezza allegro amore arrivare avrò avvicinò barbone bellissimo bianca birba bucce bugie buone bussare caffè caldano camminava carabiniere casina chiese collare colpa comodo conosco consigli consolazione conti contro corre cos cotone crì delfino derubato devi dicono dio dirò dissi diventa donnina durante eccolo entrare eppure faccio farlo farmi fate fecero fermò finta finì frusta garbo gettò giunti gl gridare gridava guardarlo guardò impertinente improvviso inchiostro intendere isola ladri libero lume lunga maestri manico mantenere maraviglia marino medesima mente mercato mezz mie minuto montone mortali morti nascosto nello nodo nostri notizia occhiata ohi ortolano ossia pari partire passare passò pensò perdere persone pescatori petto piange piccoli porti presa puoi resto risata risposta saltare saremo singhiozzando sogno solamente somigliava sottile sottovoce spavento stalla stessi strade strillare tagliuola trovai trovare trovato uscì vagabondo vederlo veniva venuto visto viva vogliono vuole zampetto abbia accostò alberi alto amorosamente anima argento arrosto avrei avrà balbettando bambino barba barca bastimento battere bindolo bisogno boccone brocca bussò cani carbone carichi carriera case centesimo chiamava chiarore chiedere chilometri circo ciò codesto colpi combattimento condotto conduceva condusse conficcato conigli continuò correvano creduto crescere cuccagna cucù curiosità dallo dando darsi de denari deve dialetto diavolo dirottamente dispiace diventarono do dolce donna eri etcì facesse fioca fior fisonomia`,`-1390,348,77,153,70,228,,41,14,51,27,7,77,53,5,12,1,,7,3,8,7,,8,4,7,16,2,6,30,3,5,3,3,1,,2,,5,1,,1,2,2,1,1,,,3,1,1,,,2,,5,1,,,1,,2,2,1,1,1,1,1,1,1,,1,2,,,1,1,1,,1,,,2,,,1,1,,,,,,1,1,,,1,1,,1,,,,1,,3,,,,1,,1,,1,,,2,1,,,,1,,,1,,,,,,,,1,1,,1,,,1,,1,,1,,,,,1,,,,1,,,,,,1,,,,,,1,,,,,,,1,,,,,,,1,,,,,,1,,,,,,1,1,,,,,,,,,,,,1,,,,1,,,,,,,,1,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
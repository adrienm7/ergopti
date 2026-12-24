function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`fr_renard_poil_de_carotte`]={"chars":layoutAnalysisCorpusTable([`2489 esatirnulodmpc,.’véfqgbh\xA0jxCPèàL-—MêIE!y?JzT:DASFOçœQôâî;VûùNBHRUÀGÇ«»…É()ïYÔë`],`-1,,,-1,-30610,8595,11642,448,75,333,56,714,158,528,413,2435,1192,113,148,446,878,335,209,23,379,135,19,86,80,302,91,151,34,14,7,1,145,10,45,14,6,8,11,47,30,11,28,18,38,1,27,5,2,2,,4,8,6,4,3,1,4,11,22,3,1,13,2,3,,5,9,1,7,,3,6,2,,,2,,3`),"bigrams":layoutAnalysisCorpusTable([`es ,t le  dreot noa n i nesouqaaalr.imei leirruiu em  p caeu liutucvnt na’ srusisstopo’tcep ds à hpleoams Plp v lpsCtduttx—ddgrijLnrsèaIa vrucm hfderacb\xA0mrdanrnsdlv\xA0 e gfuncmtére’béanéindfue  f!êaiitiMbenoéfa’nejarmrcbgfoJn \xA0tu réité’ergu’bibclp M?éviz uuyhéFsQsrEEis-tgœ;l\xA0éôafnhiu  njp’o mno  mdTcceemp cêîltuèjsueCjpseimptyaièlgxmrOggnPnç’ rurx-Euet.ùdécllpCoséuçéginoéEhu:i\xA0 chré--LacouréhalufâDJUrsozé itACSp-MgrÀDTVbijèêHuN  -roâ cpAbcxàLPTaefgpvy -SbvÇûOabdoooraixDSVix’COVcèé  Gdêûlè  AEPSs\xA0«é-Blllxzî -NRdœRacDPScegnê’ ABDbcrtxâ’BMOPmnrxyêô Pnopuxyyzèééûffghllrsu»ààSTaegimnnprvzàî  AAADFIOSTTfmnuuy… ---DIPaglmprzèèéé  ---GJLRVabeffhlnptt\xA0Éââçè’!)-AEFHJJLLNVYbdehhlmoooqry»çééùû’ !--AABCEHIMNNRTabdffgghhlmnoosssuxxyyzzââèû’’   !(()---9ABCDEFFFHMMRTabbcdegghilllopstuvyz\xA0\xA0\xA0\xA0\xA0ÉÔÔàâï’    ((-----248?AAAAACGHJJMMNOPSaaccdeeeeffgghhllmmnnnoorrssttuuuuuvvvxxyyyyzz\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0»Éâééêêëïïïïôû’’’’…`,`  d  lesspeenuectnim eltereiru nr   settaa,naoee quafnarou.svl itnhesrbdsajsitor,toroteiemeiiaC uerulmmoiPoiiàog’l.a,’xau  a etceecdurvltois’ mLaaoprlao!i,époén’uoa?I\xA0Mrol,rp. .cilccgeg’rrviEéi tdm,soarailtebuazognbèiiafse.J:échcpx-lévmnpoeèauspF. srd Tda oréquéutlv\xA0t\xA0uu é;,tîlfi.,DSéauhpA’ucOyêsul’-xusQ,mtà’ms’-gf’uépdqè êeffvèo,éênil\xA0avoyVvf\xA0.irjgô\xA0 ,gc,.èeùœm.avtbqbfn\xA0o \xA0Lçtug.cma,.ybbjéqqéut’’nqcg-nHahuoiêvoél eooééàcco\xA0oNRlçfcBéthsœp,’ua.çé héaUeouuatujê.dqûpy--iaepeàhhiônb.Àr\xA0lrdtÇêlseeû»\xA0dêrmt\xA0\xA0.n«deéèie\xA0\xA0érœsbèlvœGgouâèôâagêieriyêfcrnlâyhv.èioé,du\xA0l.èêâghûè- -\xA0’i-hsz jç,âêe.cÉôistaanùuer âryzs (bfjomlçââ.çhalmaiœ—nopaâuorh o,â yèâyèJclqàgâ… Mrxriauoàia tûqrèp,hêî -l,uoq, ôz\xA0hycverhecâa’aâzûms\xA0,î,êcs- ïfmyqté,ci\xA0imbcHI9YÔ)cl,suà\xA0pluèmiloailiôïjœqîy.my…-bû,\xA0h)hèpoBhmopt t…nsm!248mpCEJgz  .…-dfmïloéoéMêubéûo…â…-:jû…-ê-zmtvê\xA0ûbxœjèy…)âlmâçêë…lôœhsgmt\xA0uéAPSVblsÀÉ.vp)hpq.eqtvmnAEcz,`],`-8721,4818,270,317,318,44,267,90,121,8,141,84,12,107,128,246,49,18,47,36,2,38,26,3,,36,10,81,47,4,5,20,3,22,2,33,,34,7,24,80,37,20,6,23,28,4,8,17,12,13,18,60,6,1,17,17,2,,7,15,20,2,3,30,2,2,42,12,25,4,4,8,19,1,17,7,6,6,2,1,10,4,2,7,3,,11,1,7,3,6,16,1,3,7,6,8,33,3,2,3,2,8,,12,5,,1,1,3,3,,10,3,2,,15,,5,2,12,7,5,13,2,1,3,1,2,1,1,8,2,3,2,,7,,3,3,2,1,5,,3,2,4,3,3,1,2,4,5,8,3,1,1,,5,,3,6,,8,5,1,1,1,2,,5,2,,1,,3,1,1,1,1,1,,,4,,2,2,2,6,1,,1,2,,2,2,1,3,5,1,2,,,2,,1,1,,1,3,1,1,1,1,,1,2,,4,,1,2,2,,1,4,2,,1,2,,1,2,3,,4,4,3,1,1,4,,3,1,1,2,2,,1,3,1,1,,1,1,1,,1,,1,,2,3,1,,,1,,1,1,3,,,1,3,1,,,3,,,1,,,1,,,1,2,,,,1,,1,2,1,,,,,,,1,,,1,1,,,,1,,1,1,1,,,,1,,,,,,1,1,,1,1,,1,,1,,,,1,,,,1,,,1,,1,,1,1,,1,1,1,,1,,,,1,,,,1,,,1,,,,,1,,,1,1,,1,,,,,1,,,,,,,1,,1,1,,,1,,1,,,,,1,1,,1,,,1,,,,1,,,,,1,,,,,,,,1,,1,1,,1,,1,,1,,,1,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,1,,,,,,1,,,,,,1,,,,,,1,,1,,,,,,,,,,1,,,,,,,,1,,,,,,1,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([` de leen eieetren   eq tlll  iussomiouase e elee oo  eucnr ta  eCP   tts    ,e suateiosu m   èu rapt  ,peeeIjiaetseqss,duoaer andmoraei,p ce’  t  ep Lerceti csamt nsu, a, n ,q,s pstoo mr.el   d\xA0anodsaie cinre nosr s l  rnsaeersrelsaov’,af  t’is osiv Jtcteu iiirmr aj’ellt.baoipv,’taeeptiotusbdeagvaaain uu erun,aueeàetinss dempv  hrhltêdrrtnéae eilo\xA0t.emn,arsttefn prelsulr.u ln Fals argou diruvai tginntEacelt Egss Madnooot es eot istuanpsuv\xA0deé biinpv dou rtœ tnosanstuimsulmnntt llr fi .ceuosainsuuélpttu .anu  acelnuvvê Taaefipru almnoorst ,.deeinopu,amnrsacrtv Menotucdeiiiru’ ,aaerttadelprrs  Caafimmprrs,.acdennssux    bnor’Odlouué -.eiimnrrs  adlmoqr’,aacioprst’ -.Elrsttà adiruàè’ cfginopuabfiiijlort bddefissuuuéêdemprrtu’fgllprrrtxà ,.airrrsué’ ,Maaeegmnnnnoopr  Lcehmorrst ddeeeehnnosstuuu  abeiiinosttu\xA0  ceeeilmnqruuè aceinpprsstuux\xA0ç’ .aaaaccijllmoprrssuuafipruué’  Lccdeeeinooorsxéô aceiillrtu—’’    ,aeghlllmmmnoossstuééé’ -..lmnnoppprrtuuuvyà  aaaceehiiloruvé  Paeehijmnnoorsu  !QbceiilmnnnoééLcdddffghiiillmoprruuàé’Qacddfglmnnnnorrtuvé  acegiiiiloprrssssuvééê—HPaaccdeeilmmnrsst’  aabfhhiiilllmnrsttu’’  -Tabeeeffhillmmnnnpruuvxéé— CDSaaabbccddhilmorttuvxyî—      ,,aacddhhimnrrsstué—Jaaadffhhiiijlmnnnoooprssuuv’ Eaabccddeeghiiiillnnoprrrrsttzàçèé——     MPQaaadeiiillnoprrrrrsttué’     acddeeghiiiiilnnnnnprtux—    -AIMNaabccccdeeeefgillmooprrrrrrrsuuuvzÇàâéé—’’ ,-aabcceeeefhiiiijlllnnnooprstxà -?Caaabbbbeffhiiiimmnoooprrrrrtuuxééî’’    AUaaacdefggiiimnnppprrrruuuuvèèé’  .GOOUVaaccdeeeefhhiiijmnnnnnooprrrrrssssttuuué—         -..MVaaaabbbcccccgghhijlmmnnnnoooppprssuvxàééé—’     .aaacdddeefghillnnopprrsstuuuxxéêô  ,-Mabcddeeeeeefghhiiiiiijlllllllmmnnnnnopprrrsssssttttttuuuuuuuuuvvvâèé’   -CNTVaabbbbcccccddeeeilmmnnnpqrrrrtttuuvxyzçéééœ’     !.Maaaabbccddeefgghhiiiijllnnnoooppprrssstttttuuuvvzàéééô’        ,-BDESaaaaccceeeeffhhiiijlllmmmnnoprrrrrrrssssssstttyzôû’          -;AADSaaaaaaccdddeeeeeeefffgggghilllllmmnnnnopprrrrrrrsssttttuuuvxxxyââéééé—’’’’’’      !,.;EMaacddddddeeeeefffffghhiiiilllmmmmmmmmnnnnnooprrrrrrsssstttttttuuuuvvvvvxééééîôù’   ,;DPPSaaaaaaabbccccdddddeeeeefgghhiilmmnnnoopppprrrrrrrrrsssssttuuuuuuuuxyyzààèééééé—     !!....BDOQaaaaabbcccddddeeeeefffgggggggiiiiiillllmmnnnnnnnoooppprrrrrssstttuuuuuuuvvxxy\xA0àééééêî’’’’        :;;;???ADNPPRVaaaaaaaaaabcccccddddeeeeeeeefffgggghhiiiijllllllllmmmmmnnnnnnoooooooppprrrrrrrrrrssttuuuuuuuuuvvvvvxxyyzzÀàééééééééîùù’’            !!-ACCDLOPSSSaaaaaaaaaabbcccccccdddddddddddeeeeeeeeeefggggghiiiiiiiiiiiiijjjllllllllmmnnnnnnnnnoooooooooooppppprrrrrrrrrstttttttuuuuuuvvvvvxxyyyzzâèéééééééêû——’’         !!!!,--;???ABCDJLPSTaaaaaaaaaabbbcccccccccdddddddeeefgggghhhiiiiiiiijllllllllmmmmmmmnnnnnnnoooooooppppppppprrrrrrrssssstttuuuuuuuuuuuvvvxxxxyzzÀààààçèèèéééééééééééîùû——’                 !!!!,-..;;???ABEGJLLMPPRSSTVaaaaaaabccccccddddddeeeeeeeefffgggghiiiiiiiijllllllllmmmmmmnnnnnnnnnnnnnoooooooooooopppppprrrrrrrrrrrrrrrsssssssttttttttttttuuuuuuuuuuuuvvvxxxyyyz\xA0Ààâçççééééêîù—’’’                    !!!!------...::;???ACCCDDDEFJJLLLMMNPRSTTaaaaaaaaaaabbbbbbccccccccccccccddddddddddddeeeeeeefffffffffggggggggggghhhhhiiiiiiillllllllmmmmmmmmmmnnnnnnnnnnnnoooooooooooooopppppppppprrrrrrrrrrrrrrsssssssssstttuuuuuuuuvvvvxxxxyyyzzzz\xA0\xA0»Ààààâçèèèéééééééééêêîùùûûœ—’’’                   !!!!!!!,,,--::::;;;?????AAAABCCDDDEEFHIIIJLLMPPRRSSTTVVaaaaaaaaaaaaaaabbbbbbbbbbbcccccccccccccddddddeeeeeeeffffffgggggggggggggghhhhhiiiiiiiiiiiiiiiiiiiijjjllllllllllllmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnooooooooooopppppppppprrrrrrrrrrrrrrrrrsssssssssssssstttttttttuuuuuuuuuuuuuuuvvvvxxxxxyyyyyyyzzz\xA0»ÀÀÀÉàâââçèééééééééééééêêùûûûû———’’’                                   !!!!!!!!!!!!)),------9::::???AAAABBCCCCDDDDDDEEFHIIJLLLMMMMNOOPPPQRRRRSSSTTTTTTTVVVYaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbcccccccccccccccccdddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeffffffffffggggggggggggghhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiijjjllllllllllllllllllllllmmmmmmmnnnnnnnnnnnnnnnooooooooooooooooooooooopppppppppppppppppqrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssstttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvxxxxyyyyyyzzzzz\xA0\xA0\xA0««««ÉÉÔÔàààâââçèèééééééééééééééééêêêêêêîîùùùûûûûœ——’’’’’’’’…                                                    !!!!!!!!(((((()),,,,,,-----------------------.....248:::::::::::;;;;;;;;???????AAAAAAAAAAABBBBCCCCCCCCCCCCCDDDDDDEEEEEEEFFFFFFFFGHHHHHIIIJJJJJLLLLLLLLMMMMMMMMMMNNNNNOOOOPPPPPPPPRRRRRRRRSSSSSSSSSTTTVVVVVVYYaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffffffffffggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooppppppppppppppppppppppppppppqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssssssssssssstttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvvvvvvvxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyzzzzzzzzzzzzz\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0«««««««««»»»»»»»ÀÀÇÉààààààààâââââççççèéééééééééééééééééééééééêêêîïïïïïïôôôôôùùùûûûûûûûœ—————’’’’’’’’’’’’’’’’’’………………`,`desle,neq l  eettels uptlaecmtee,uesnri  u s  srptiàl.shsos,rCd aoent   imrd np nnr eusnPeapprijaiaocv alu lels    uot exuuu sndimm,n n oso eLf td itepeenermo iauI, t d  btn u etl.ennlaa mudcca!s iuuv,sthtni g re f audvet m te ea’ riou uasveaeafnosoneeorrrcnnooose oi  ee l ucre e mnse ri r oa  ridire eiva tlc it c sietaiJ’rorerre ee.to.e elnrprnan?s ia  rè   rr renzes oa ’fsdMéniqFponusfrgr etsboesotal on ilta  Mag gnruoo tbmirbxa itdlese;’t,ii è oejiucvdiuo  i ue  ,la  ’e ’ ajaeogitm auar’vm’u ie e iel  t’Qc ,  . armmu  \xA0oleirt iacmu  ej  emm eirt  ê  ti’r ar.\xA0tné rei  qeeaé rî\xA0riêreueoaaeah’bionaiioée  lrem e ee,Ejtér u anrel i mt rdse  eoabp’ onumy rrecsrc  éti red’ - Euo cj sephoetouudcoerrvaiiiôTreoulr i  eet,taa maraau,èo tè   s  ss  sœfead .lvrreb esscmldaoe ueèu i’’mis  nr\xA0dsn-’ ossCamo nst ù  em:Oea nr  bcuerrvabag.qlsoessrv Loeg\xA0,bruel u ’puptêit rcf oerxrocyeehenrveanrues ttaqevtt qit  aaEPlç slee a’bipélp a\xA0\xA0bcptélc  ii araeraq-grxie nydir nna m ue ipbiamvza ’pnoiréi’Ca ulrfgn’ideiuccai oéirri ccaletèess’ sou ueire ecittsatu’rcmoce e efm mêaieios acjc oofnerérsnép’sd saipégirfaa gseoàogao opaeJnvoleccneeeeloao d\xA0ao do.ct ao’inpulo hé’ate’uaaéeo  t DHccgh   tu raesiegs\xA0éu e ’ uuéaoaellnàueffiintestétteamnlnioœé’t\xA0loblns.is’re inée \xA0-,acr  Lacfgauulrtollntlo ipeelvçtrsr.eASUVen  ’-rre deno gotuvaoe.  Ebgsmhlaofna aai lnxçfrei’uqsibeirt\xA0éicepi a cst hif elri umsstaa gnteioà dotû ea-  et ecpuaaeênfuestx\xA0puennyéetuv\xA0upt  tthàTcovun prôa-lotsxèiitairdddeelx’invshvÀ rhunocjaiuiuuxfoucv\xA0ea   nvgle auééaeii \xA0stv  .DDMVahnpm  oicruuaes  .ceilauc’aaèaaiubiropsr \xA0ee-   v aLSsÇê imm   énueaaaeee\xA0yat éiûi gn  rltCr êalroéé-ddfmreiio eeelsu aadiluiu aesstio ioaeiiu-aaaehilpssttt\xA0eeittgaCT«theaertaeiéiiltteisuznéepdggluacdtio’ete e ompvioSSbhp  onrsîaoae épuioreomnnvaaiaefclpaié nipt iuu\xA0aiéee   rstoABEOPrté lresœdglt cr llsfiai -roiméabogvsp  diouêaeop\xA0é’eht .ttéORRVaabdltd gluo.nrsst iirèdlnrruvfiéantuéc aaeoaeccotfioaeiiimoceperéé ila  eagt fms aaeéêœANPhié    na ui .iué’cnttxaeilrlaémsèé a’beimopé’aftéêdre dnpuôaetéaeortuéprrraaeeip lpttl hNPP  eayagiilrsueresuu  suébgnuxitueo é apdi’br ers   aaorué iuuuaecclmtxèé  r,  d lmpt bggio      iérublpstrâair  eé npszirè aannoê dflrvhiiémé cdesu’mpsappefopûcp’iié dilrr\xA0aa po» fgpvnnaahoDMafghpâ       uioaréo bccglmrrîe  iloeesu dfmpprteeoeeoèâébcftoaegils\xA0éoopuê degs\xA0giilntv,eibiiimtv\xA0éé iai cegiilnraeiou e e -   ffjmnprc  aéAPTaeimosséô  lteeiaùiae’-mnpttuuyyee cceeué  eiirs\xA0é’’hlnnptttvxuisuuéi  cclmprrrtttaau aauààèéioefhilosuécfgllmnrrst uèéé acdnst\xA0ép aaituâ-ipszéiooué      etccefnppuvl  iéABDGTghnv     jl    ioee’’eoidfmnpsstu\xA0eué aalooèé’  eoéé’llp.aeâéeoéefgnprsx’ aaiotu’eoyéééé adginsdfimpsuahhhouçèé giiuué  -ipiuu  eillmpprviéê  \xA0\xA0e      \xA0alms  bddggglnpn r  iABFGSSSTccfprtÉç—     o\xA0\xA0     lonaâu’aeleeuar bgnuv\xA0i  air\xA0eii\xA0\xA0é   cccdl,aâetuèe  aabgné’ iouuàâébeimuécciiinstuu\xA0é’bbiiilnstuuy aeiiiabeehiiimmttuééaacpsué-ehirtuuâéé’  ademnrstvéaoé ci  é J  qaaà gnntt  oouAADFILLOORdlloorsvéé    Mbcfnp         see’ai’nau’e’’aeiioaaecdgilnprtuuaaelsu aehiooottuu\xA0é   aiiisuuuû--acddqaaeiiruuéaeiiilnooééaioooabbdnoz  iltu\xA0é ,immmpâé’ ccijnoquçéébhlllmnrrrsêîù .aiiopâèé aabdglooossâê-accioèèéé otbegipry\xA0iiru  ac aa   a!»,  -.lagss bbinqst\xA0tvt ,rru aâôEHILMNNVVabggmossuœ      \xA0   lv            crsuearao’hxricmnae’âaeeéioerao   chijllntyyççioostuuâééû achiiiu\xA0èééé eeemu frruxz or\xA0éé  ,aeeiilrrééî ,iru --dffggglmmmnpprs\xA0èoà’ mooosstuuy’abbepsâéé’   aaccdghjortuvçèééécdflmnppttu ahistuuéé ccdggirssuuvvçèé----cemottuéé’   -iisèéaacdllllnpqrstéairu appt  ,acsé  -!    c-cimababdfgmossuv\xA0tt crtt   Iae((9BDEFFFHHIJMNPRTTYaaabdeoortuzÔâœ          )… , dhmsyà\xA0       hpuvlreoouioèéé’stiemneoà’eeelaruaerueeiéeioiorruâôeeo  bcccdffgillmprsvy aeeiijluuééêœaaaccehhilqsttu\xA0è  aaiiioèéî’’  --abcdffllnoorssuuvv\xA0çaaiiillosu   .aaamootéé iiouuèééê  -adddddfmmoorvxxxz\xA0èèééuà’ aabcdeeiioptu\xA0\xA0èèèû’’iiiiyé’ aacfgglrsu\xA0èéé,bbbccdgglmnppprrsttuvï     aaehittuuuéê -aaabccillnopstuuâééê .aeeefhiiptttuuyéé’    -aeiiosuuyy’’acccddddeffffghilmpprstvxy\xA0é’aaiiiooèéai\xA0\xA0 llpsé aio\xA0!ho\xA0\xA0\xA0\xA0ct t -\xA0nttust    bcdgijmnsvv\xA0lntttvtt    lrtu  Haiooééé ((248AAAAAAABCCDEGHJJMMNOPSaaaaceefhhimoortvvvzÉÉàéé        ccllmp        CEJbbcdeeffghmnpttuuvyz    \xA0  .                         …-dfhimruuvïiioraaaaahhhhhlooeeeeo’mmnnssxaaallooroaaeiémnnaoé’’aaeooàà’Maaaeiiooêau’’’bhuuaelorrréaaaeeoééeeeiouuû’aoâaeeiio      -.bcffgghhjlllllnnnnnopppprssttuzzz\xA0\xA0\xA0ïï…   aaaaeilloostuuuuéé    aeeeiiilooorstttuuâèé…    -aaaaeioou\xA0\xA0èé’’’’’’       ----.aabcccdfffghijllnnnorrrrtuxxxyy\xA0û…    -aaaaeffirrsuuéééê    -aaaeiiiosuuuuuzéééaeeeiiiimooortuyyâèèéê -aaabbcccddeeffgglllmnnnopprrsstvxzz\xA0ééé…aeeà’   --aceeegiiioppstuuvyyàâéê’’    .aeeeioopppuuuyyy\xA0èééû      ---aaaabccdeefggiiiiiijllllorrtuuuuvvxçéœ’’’   bcccdijllmnpprrrrssuyèïû       aehhilloortttuuu\xA0\xA0âéé  u      --abcccceeeffghilooooopssttttuuuyââçèèéééééô         )--aaccfiiiooopuuuuy\xA0âèéééé    ))----.aeeehhilmootuuuuyèèéééêô      --aacccefgiilllmmmnnnnpppssssy\xA0âçêë’’aaaeilooouuéééééêêôœ  ----aaaccehiiisééé      aagmorsst\xA0        eiu\xA0é?ABBLPSVblmmpps»ÀÉ\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0      .  av      \xA0…cclptaouug     )aaabcceffhllmosv\xA0pqtneqsstvmtttt     lntttu     AEHaaceiimmooyzâéœ     ,`,`e  e  t ud ls    taepeaee soa    r    sdcntomdt otl ’  e ta oaiCrineodllloe’e ep teenseeonurle eitruhodslrn  l rssq’n ls t xlud tem saesu’mvseapeofcrpis d,eeucni l e iépmoe’cipsuu nntunnIeiuean sps re ,aaeeebrdtrdravsain,tejt.m,uaqdrunttiiesir osusio rnoaers nui smulàsu.Lecv erjnmac.uq nesbumgtaear  clse Leeea eu lsnurn eu,nocairs , en mcsigri.tid  Jldaqrrratsèsére .idnsEie ealcxuépiecsienepnt,rn eu.nlfrsnoi rfv.iefe,eliuFiiptaa iPtirane  ai nedrlruosphaetrnàm gx,ni srjmeseerianrnan,’Mrtndaaeaicl atueloPdseu’s Pl nneei bl?iens,’vemopeeom’uCrabl.,érPrmvteleivio :ic lovnpsutrvcntt!artem ni pmiaelmr,leepp,oTeiuitrius luêtaf uu ameb,dêuSceitnpripeaefugae racs,eihujtilDnt ebicrsiteot luonr-niiehnr.aemtgntue,ule,éest,sr , pai nrue vsq sgdpœvO,tEc,uf, rà\xA0lotvnrbn,ihbeirù lsurdmtiaèr Miam!ie.téfi.q’sirh...r àn\xA0e nxsofdeelhogrtefola ui m.a,areenaoL iivtacsvhsjeitt-f.eemnud,inu s.innnidioigcépa tu,e\xA0épuvrePbptaàaf.qssrtoeloeo yu?:lhoecèeAQssqnmu ècucei.sumieeems.vujpmbirtalmrba-nqalar.scooeldaiaftiénsz fir edrclaier.icérrr\xA0.,as renl.no.t, e\xA0ô maduaoércré,v.facecîranruv aàhCnufqlej\xA0pgeee.,hobnèpigulbineaii tuvlomesm’uouosot,nu,,autrgu!icarl loJmma ,eraidéphmu\xA0axgr,ttsarT’oileobgghnlosvot\xA0eo! rq.Maj,csnur..àa m.air\xA0feieoe,iitu aillufés;eslic- gtyclàèiscM!v  eeAEacœlldi’il s ,dsiréerpveeoai.q xuinof upotoomaésély iéei,su lQnêuéo\xA0srni.tpnulioiporetqirusèezcê.!egem nl PhiuOemuél gtaimq\xA0omtfuuatnt,jamstdlveadmod uidiratoiszqi,?rsue\xA0erd,ii?ei-mlr u oôbu eqrstimausé.cèèantêorsfni-àder,ar .a\xA0i uaocdrg,ieonier!uîioàéenl,vts vlz,ré?toasI eioigeaêêNVnoib.lsrecm onnicmhemgnrîtisxgto,oP;.strepeVm’aûatUdputeseugtlqnvzt?atefflrljliqtaeéhuHttmiibtl souistlroil\xA0dprérsevotrehtau\xA0 nmnmfblbssêcltii.asi\xA0.au?,lleeacoa\xA0-a nuçen nc teei\xA0fc..q \xA0toléoébiuosleutzcrpierilueouuémRi\xA0q-nltmuoruncûéniiv\xA0irdèlmlcir strafauhms\xA0;te .adfaoe,bhrsuuêélMeusturn.uquuçaeoatlsum\xA0lcegsémto,aij’gytvgimé:ryleip eelheéebnâèéâeeao n aneqrenmisou\xA0bçerégrtaer aàgî-pcu,étofrcdaalxéga\xA0è-é.sà- ubvmieoceo.SglfptigoeédgchÀmfmuppa eimêuêaracmeéeapsb\xA0vtgquaçdodaeégo- ter.g\xA0érelr-r,gzrèaéeémp\xA0gsmtvluèii,elieirçi jrnu,.,faj.om prgq,egorevcr ètmb buê,fiiptau.Pborylé uMmcfppaoroiô\xA0refea guemoaléDééêrcstBFGÇej,iahh\xA0.ûtt,émtzvDgt-,airdguoérniii\xA0saebm,arui.latoèpi.lé-ovslueocgrua\xA0tbv!clorn eioéoeefnoséedéiihgicjsIJQsrupemiesotrgouéccnv.og-b.,V,uoore\xA0 clz\xA0nrter\xA0ltivçrru.?sbyéllâé-s-;rdf v.i sdo béaéa;,.êèuqouiinvs,ét\xA0ènerrsncmcvqaèeyéeéhijdvlyejucâfctvtTjatrtei s sitmns,sn\xA0eo,ufarapv nuplxô-!lyœoslra.eéoime ié rgéouamiimoorôlugh,pz.\xA0rc qiueqeyo,,eie.uihané,ltt eh.l.o\xA0u:miçqséétcdrpce,osy  gjcdverihu\xA0loèêseeLÇcgsiuriââééClorFeàtPTVnnlpeauueioèelipo-?ltibipéctdeéPjhm ni,ie mate-trz.roeéc\xA0yobfémerœil  cptPc\xA0osopéecaot,\xA0aeilrocnLifodngLçl.rfmpgifé,éa.çoéretné:?zamtbno!iee,nàraeeuèaauéseBUrtoaauœ’rèéââhôcà AIPpVnJ»dnEMllusrqsi rugur aaraçgi!cirdsè;dgq:?dBHR.rsaé scu.ll\xA0Pàbliafeiqogen-cm l,unss\xA0,dmuéu a:vélé-qv,i.oaéécgcloqfrbçu,dqous\xA0,atctroèemofovuo,ctmnihéii\xA0é.lééirrrràigmr bâpMu.\xA0 tleèa.dNcmsirormourùoûyâhiâèêmnEQaeaaioolHlÉc«oCLSspuémsotisygehls euii luébulo,éfmdvnéolàv\xA0uafsûauet?,Mrvt av\xA0.s\xA0 fpiierutvixèéirlilfqroiit,rgvcduieuoncaju èé !.d .ièéhcnoœrtooic sa.st\xA0atè j,.balt,p l pêulssé,léauabdqiqclvyeivtcd.sAyui-rc,ca;bci.iugetnuqrur…, sqb enee\xA0jaosiuoh!saeM  .fÀîgtxenàâa’ar-ûèîympytiJLObfn»Ey—uietuvlpvADORscr-jrnonru paeiaumqutunnp,lso yThy i\xA0uctoaaéaozsîtiefi,ecogèècgrm:sdrsàaclilyegé\xA0t\xA0dqô! eac cmobséâênotb narMcjs ,ioéé ,ujalrf;mn,éiécqs,\xA0ibccâjiom  t,dyBSêdulu’,ausiêlaobgrtiuoésa.ea\xA0.ebrg\xA0é ncfM oénézuaum\xA0uéat\xA0jmnyopeg,élcqhB«êMpè\xA0rtgri..lpusluua\xA0s, o,ymoéejé gétetvl\xA0elmqodele,rbuuérigauna? .mh\xA0séGHRnyucl\xA0eahiloaicaiilaâô .hîœîapsôysi muMNRSViuvÀç  d (iaae,-hIadnNrÀ,rteaesnuranscphp,lnpdan-é rtln  stêosteginisnaèrctinlaée.rémeéè-b\xA0é -téspqi\xA0bseosénslubfqeivâêmuu. ès!rbcbv,colr.nImANnvni,. ,.\xA0hinlaufpéê»ubrdséoûs teqs nzçegl,m\xA0nqtqctv,.nhçlg .a\xA0ès.émscé-eéo:gt,sp\xA0oôyçuuacfadyta,:;cgttyô-cgqsmiDbsèr.aaocq»tc\xA0 ejrasiiud.ç,hi çpiéhosafhmsvy\xA0oé ibls.tld-quiuépoéuriéhcrtdnmC\xA0sotyaad\xA0uy\xA0è.mlpvu(FHVàmx bg-iylpoélacé ,sév .l\xA0maèè.r\xA0gpsoié:.h-bafgqûr,sè!;oeleisàggn?)euLmoproveah?eré .rbiovierirouuhèé:ééiuéé\xA0ébevca,.vFjojddùdmnEmp  .-cdfmpïlruèmoéoélêubéû,oy\xA0âhrêyêvûdgyhlôœétv…brDHYghqÇÉo’aeaeil29AJLRhsalra’rtelruéeèrê nê ajt«Ôloh CUjlpqrÔàç—PagruàçéFejptÉ tmi -uo-xaegziahjlpteortâolrhmuvuimpcl-sclruaoruèrluislbstcusoénsugi ,â.nuïnesrultlaeéé fttiasiourinpcmmfs lr.piprépits-rettsêHNoàe\xA0uqar o,\xA0e-pqyè-bvxœû,tuépmélmq,.u:;»tv dstbcgpzquê,bce.imr rMh«éh-ci\xA0é…i pqâ\xA0osé ,ln. AFH«pcglrg.cdé;»l,EHczàâ4ES«âêôcegs\xA0 mrhq\xA0i-.lè\xA0zoâè-jql-fp…-âhséaoBn aepqddglç.uè.uê.ny.bstmpuàzbsv-gméï, amtëaalsîfil fmoi glitpgscmtttzv,dtoélt…,u-me\xA0-zouèohlçror-l)m)oa e».dn,pcû.ôMzâdf.iaqxe,l\xA0ïerir.lems…trmHIceiq b-az\xA0sv,.i,.a,o\xA0!cflrFJMyzôJtu mçïa.a-xçeiè.bcgv\xA0aiuèépah).mryruiufuuêô8deaotèè…ev\xA0\xA0qlélvéêc\xA0-otqlPgjvàçéczyéaâèqèa,uê,dy;?t,pdpêFHJy«çbl\xA0a,arsjx…euaé\xA0u jîïûh-t-ryèapytnpumv)hjoqt!(FHRT«ôœ,CMdm.èepqxbcûh byçs»mndjn\xA0DRyô ,Ebdv\xA0.:ctmè.aobt\xA0-an…rgmcg\xA0mmBDMSyôfubu,ltzsodg-g\xA0 ,u-dt\xA0ouè-ouâe»tot.AHhp\xA0-,a,cml\xA0.cln\xA0pqtu(Pchlsclnlu,aeosa.cebfhil«bmipp  ah!Mghijnsç,er:b…heouueaoeaoaea. tABPSVbsÀÉCEcls— 9v,iHhijéê: lriea…t,erVfgré ntuléœloueuéécéê;ru,a\xA0uemtee.airPacil\xA0e ,axYs«Éégri-zhrgsaèfieinbuLMSTv `],`-1915,340,13,280,16,200,63,21,14,22,15,31,48,5,12,33,15,15,9,11,25,1,3,48,1,1,25,3,2,25,7,1,11,7,1,15,9,,7,33,1,19,7,15,22,4,1,6,2,7,3,7,5,2,1,1,,,9,2,2,2,3,,1,2,1,,1,2,5,3,3,5,,2,1,1,2,8,1,1,,5,1,4,4,3,3,,6,6,1,1,2,2,,3,,6,2,1,2,,5,,2,3,1,3,3,2,,1,2,3,2,,1,3,,1,2,,,4,,1,1,,,3,3,,2,2,,3,2,,4,2,1,,1,1,3,,1,1,,,1,1,,3,1,,2,1,4,1,1,1,,,1,3,2,2,5,,2,,,1,,2,,,2,1,1,1,,,1,2,,1,1,1,2,,3,,,1,,1,,1,1,1,,,,2,1,,,,1,2,,1,,1,,,2,1,1,,,1,,1,2,,,1,,,,1,2,,1,,1,,1,,2,,,1,1,2,1,,2,1,1,,2,,2,,,1,,1,,1,,1,,,,1,,1,1,1,,,2,,1,1,,1,,,1,,,,2,1,,,1,,,1,,,,,1,,1,1,,,,1,1,,,1,,,1,,1,,,,1,,,,,,1,,,,1,,,,2,,,1,1,,1,,1,,,,,,1,1,,,,1,,,,,,1,,,1,,,1,,,,1,,1,,1,,,1,,,,,1,,,1,,,1,,,,,,1,,1,,1,,,,,1,,,,,,1,,,,,1,,,,,,,,,1,,,1,,,,1,,,,,1,,,,,,,1,,,1,,,,,,,1,,,,1,,,,1,,2,,,1,,,,,1,,,,1,,,,,,1,,,,1,,,1,,,,,1,,1,1,,,,,,1,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-1442`),"bigrams":layoutAnalysisCorpusTable([`.


?
:
!
















…

»








`,`
—PE
M
I
LCJTDAOSQNVBUÀGRÇ
FH
Y«Ô.eflmq`],`-1115,749,228,9,2,12,2,12,23,4,6,16,2,2,3,1,4,9,4,5,7,,1,1,4,2,1,3,,,1,,,1,,,,,`),"trigrams":layoutAnalysisCorpusTable([`e
.s\xA0..\xA0:rt
.
n.\xA0

..
.i...

..
x.clu






.é
.?





!

..?
?ad



.?



!


?


!!!..??




????p



!m



!.?à











!.??fz\xA0


















!!!!..::????…


























  !!!!!!!!!!!!.:::??????eiru»»»àë…………`,`.—
.?

:
..I
P.
!ME

L
.


JE

Q.
...ECTPCMN
.L

MOCDUÀ
GT


A
..ADPS

AOST
JVV
LOS






OÇBDP



.BDDN
.CJPS


.AABCDEMOPPRS



..»AACDFHINRRSSTTVVY«Ô


…








.AABCCDEEEFHIIJLMMPRRTeflmq!.





















:………


….



`,`
 —

PE
—

lMo
I
atLCeD
TAJelOSu
Q


n’uao.oN
aV—oneen —roBUMhP

u’uiGJluoaP’eoI’hœEIMRÀELraoueNOST
iaéeC
aulaAÇD
ivrhiseùryé’LHCÀ


ctroaomieieuirir \xA0tDTÀ
FÔI«AQVÇT pslluèhmxéicnaàMliaoâteaau

.BFGJNORUVfÇYCLqBGUYlm



LPe

IJQÀ`],`-407,41,138,27,74,12,2,1,6,3,,6,3,5,3,5,4,3,13,,2,13,4,1,1,1,,1,1,,3,3,2,1,2,,,1,3,,1,1,,,,,1,,1,2,,1,,,1,,1,,,,,1,,,,1,,,,,,1,,,,,1,,,,1,,,,,,,,,,1,,1,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`eaiuaotraoenlrolormcppecirrsqespteaapemeiaoiamsulpdasoenaseetndictitrnuisommiboecnurtccalrdecufacmttiuevvinnoprvsepnpaulgtdltuelicpcronluvlaaomvqrfdvlfhvfrobadcpsmpngrdgaubuomfosjsntroretgosohprtvuhmarvrmddlbilbabhbffebmgtdhoesschcfmnelpufoopieco-irqguhtltvuahdejcs-gp-pf-sdbnjagumgmeisuglhvafsuiefsitcjrsaibaghavvqjoqoddgnqdrbmgflilsyrchhdhlnb-vnbjdiirpvdhfrqbtlsvflngpnmhldiremtcuncczorjuj-xlhcyigtsjhtdhu-hq-pjothqtyqvx-xqliuxpjhnzpvfxbcdgsaynaymvxinbetnzcvbxdtygncu-ugqqd-ylpvnmcnjpbghvxhjjpgxpobbfmz-dyyzijbmtxyjqqfmhxypbzdzgufftglcpfghj-vflszxgsyyzxzajsjxsfqzgmyexmbvyjrbvyz-m--fxqgtyyefb--fcnqvxb-jyzzyjmqqzz--iuuzbx-jooqyzyrxac`,`teeeteeesteestresineirirnsneernunloasse,sil,rirsiesninnrdua.,,n.mrlu,i,ts,stieiutsruiuo,n.tcaiilnrstrtoueunumtritdc.lclteoer..xuainsadt,nnp.u.lrimrmt.ersnocumrloldaarpiagunagatpau,oacodplnaovs,vmloe,plcgmaumsocrhintsumausd,uuv.mpi,l.l-x.qahfddf.bl-haidtcgpahxm.brccutpemmovvlmsb,modcqc--.a,,qobfpgcgmbdmffvg,-o.fo.oejlx-ouhncbdgl,vfqpuqvblxcozcix-.tlqxzqdgv.xtog-zgdddmvchozpb-hqvhpgqgvqyicaatbdfnhg-dnqffzvsas,gl-jp,qxrzl-rdlvgehqgvofmgmgbbcyzifjrb-izphzzxrxvbudhazqzb.zfquzrefjyyv-bdxvhhbg-b,bpp-zqfpymnhtsujgmxysm.m.q-fczyznqebxx-xvhyzb-xotpvyhgoqx,.sn,ypqcajyflxjgyqzyqlxjjfpimpcpf,-j;bhjhphvzjjvhhxgz-z.qjfbgatdzyjy---q-;yxvxo;.;;`],`=2059.45703125,1782.61328125,1643.44140625,1596.1484375,1539.4296875,1536.609375,1498.67578125,1488.4375,1426.27734375,1408.0703125,1313.5390625,1199.33203125,1131.2265625,1068.64453125,1054.984375,1049.55859375,1045.4296875,990.9140625,922.00390625,905.2734375,873.60546875,853.91015625,848.01171875,839.7265625,819.13671875,817.0859375,803.87109375,790.7109375,777.4921875,776.6015625,771.44921875,770.4765625,764.15625,755.96875,749.6953125,715.9453125,714.71875,703.19921875,701.44921875,695.37109375,687.8046875,673.859375,671.44921875,665.6171875,630.421875,628.9765625,611.4375,604.8203125,590.76171875,588.3125,581.50390625,578.48046875,577.765625,576.453125,557.33984375,557.2734375,542.15625,531.82421875,513.3515625,512.6015625,497.59765625,491.91015625,487.75390625,483.80859375,483.109375,480.55859375,476.76953125,474.5390625,466.34375,465.3203125,459.67578125,454.58203125,453.70703125,452.05859375,433.2421875,432.45703125,429.5703125,427.796875,427.67578125,416.828125,413.21875,412.4375,411.890625,410.484375,406.4375,404.25390625,401.234375,397.44921875,394.1796875,388.69140625,387.3203125,383.6875,379.65625,379.0390625,371.65234375,368.328125,366.375,365.17578125,364.7421875,361.7734375,360.33984375,357.859375,355.31640625,350.37109375,348.5,347.65625,345.4296875,342.1015625,341.6875,340.1328125,335.5546875,334.48828125,331.328125,328.2890625,327.40625,327.26953125,324.8203125,321.28125,319.9609375,319.859375,315.7109375,315.671875,312.5703125,312.140625,306.80078125,305.03515625,304.1328125,300.9921875,297.96875,297.94921875,297.75,290.5,287.9921875,287.25,283.4296875,279.2734375,275.91796875,275.0078125,273.640625,273.3515625,272.6328125,264.94140625,258.01953125,255.7109375,253.70703125,246.36328125,243.015625,242.8515625,241.40234375,239.6328125,238.86328125,238.25,234.3984375,234.16796875,233.82421875,233.5,232.48046875,226.109375,225.7421875,222.1015625,221.01953125,213.640625,213.375,212.88671875,209.8984375,204.24609375,202.87890625,202.87109375,202.15625,200.46875,200.1953125,198.109375,196.7265625,195.75,195.62890625,192.26171875,191.4609375,189.91015625,188.1328125,185.67578125,184.2421875,179.36328125,178.59375,178.25,177.875,177.2890625,176.87890625,176.85546875,174.68359375,166.75390625,166.36328125,165.5234375,165.0546875,160.9609375,158.359375,156.7578125,155.86328125,154.04296875,152.27734375,152.1875,150.94921875,150.90625,150.5,149.4765625,148.484375,148.359375,148.23046875,147.921875,147.61328125,146.875,144.48046875,141.9921875,141.6875,141.43359375,136.7890625,136.64453125,135.3359375,134.98046875,132.8125,132.796875,131.72265625,129.5,128.46484375,126.5625,124.76953125,124.46875,124.41796875,121.6640625,121.25390625,119.78125,118.9921875,117.67578125,115.44921875,113.30078125,113.0078125,112.96875,110.265625,105.75,105.55078125,104.8828125,104.875,104.5625,104.25,103.625,103.1875,102.0625,101.125,99.75390625,98.9375,98.1328125,97.6953125,97.375,94.6328125,94.390625,94,93.84375,93.46875,91.625,91.2734375,90.671875,89.48828125,89.125,88.453125,87.75,87.671875,86.421875,86.17578125,84,83.828125,83.52734375,83.484375,83.3125,82.0859375,78.4453125,77.6953125,77.6875,74.21875,72.4375,72.37890625,71.96875,71.671875,70.75,69.75,69.15625,69.03515625,67.8984375,67.796875,66.9140625,66.421875,66.0234375,65.89453125,64.4375,63.6171875,61.78125,61.625,60.3203125,60.296875,60.078125,60.0625,60.05078125,59.71875,59.203125,58.75,58,57.40625,54.953125,54.90625,53.83203125,53.51171875,53.34375,53.30859375,52.875,51.3984375,51.390625,50.66015625,50.53515625,50,49.625,49.01953125,48.8828125,48.74609375,48.5703125,48.25,47.17578125,47,46.6328125,46.28125,45.8125,45.578125,44.8515625,44.515625,44.1328125,43.765625,43.71875,43.421875,43.1875,43.015625,43,42.8671875,42.7109375,42.625,42.0859375,41.8828125,41.25,40.90625,40.78125,40.015625,39.89453125,39.609375,38.51953125,38.5,37.2578125,36.234375,34.9375,34.890625,33.8125,33.375,33.015625,32.8515625,32.75,32.21875,31.75,31.6875,31.65625,31.640625,31.375,30.9375,30.453125,30.4375,30.25,29.8515625,29.28125,29.1875,28.875,28.75,28.546875,28.3359375,28.125,28.125,27.703125,27.4140625,26.8828125,26.5625,26.21875,26.15625,26,25.75,25.75,25.4375,25.328125,25.3125,24.3125,23.953125,23.875,23.65625,23.25,23.25,23.15625,23.125,23.046875,22.875,22.625,22.25,22.0625,22,21.9375,21.640625,21.59375,21.328125,21.1484375,20.796875,20.625,20.5,20.265625,20,19.6875,19.5,19.5,19.5,19.25,18.94140625,18.3125,18.28125,18.265625,18.125,17.984375,17.875,17.875,17.703125,17.65625,17.515625,17.125,17.0703125,17,16.71875,16.44140625,16.25,16.1875,15.875,15.875,15.8125,15.6875,15.5,15.46875,15.3125,15.265625,15.25,15.25,15.125,15.0703125,15.03515625,14.8984375,14.6328125,14.5625,14.37890625,14.203125,14.109375,14,12.84375,12.84375,12.625,12.50390625,12.5,12.40625,12.25,12,12,11.6484375,11.5625,11.4609375,11.3125,11.25,11.25,10.9375,10.875,10.75,10.6640625,10.5625,10.5,10.5,10.25,10.15625,10.03125,10.0234375,10,9.90234375,9.5625,9.5,9.40625,9.25,9.25,9,9,8.9140625,8.875,8.8125,8.765625,8.65625,8.640625,8.5625,8.25,8.25,8.25,8,7.96875,7.8125,7.6875,7.671875,7.5625,7.5,7.5,7.46875,7.2578125,7.25,7.12890625,7,6.96875,6.875,6.7265625,6.5,6.4375,6,6,6,5.875,5.6875,5.640625,5.59375,5.59375,5.5,5.375,5.203125,5.1875,5.0625,5.03125,5.03125,5,4.75,4.65625,4.625,4.625,4.625,4.484375,4.375,4.25,4.1875,4.1875,4.1875,4.09375,4,3.9609375,3.75,3.6484375,3.625,3.6015625,3.5625,3.53125,3.5,3.4375,3.40625,3.375,3.28125,3.25,3.1875,3.125,3.03125,3,3,2.875,2.75,2.53125,2.5,2.5,2.5,2.1875,2.125,2,2,2,2,1.9375,1.9375,1.875,1.78125,1.75,1.640625,1.515625,1.5,1.5,1.5,1.5,1.3125,1.3125,1.265625,1.25,1.25,1.0625,1,1,1,1,1,0.84375,0.75,0.75,0.75,0.75,0.6875,0.65625,0.625,0.625,0.625,0.625,0.625,0.5703125,0.5,0.5,0.5,0.5,0.5,0.5,0.4375,0.3125,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.1875,0.125,0.125,0.0625,0.03125`)},"oxeylyzer":{"chars":149036,"totals":{"bigrams":114043,"skipgrams":[114594,121176,117939],"trigrams":81136},"bigrams":layoutAnalysisCorpusTable([`1lederotionaensqouaaeimilmierrpuiepcaeuuluctvcntna'sstrcuisos'otpeedsjhsmpltvoalpdlptstudgirnrsvaarumfahdbenrmrdasnlvgfucnmtrbe'annfiduefibaitniaenof'abejgrmcfonuritcerhgub'cbmlpvijuupsri-gfhnjiu'onmoecdempcjtusuesaeiyigxgg'nrux-uedcllouginuchr--acouralfrsozit-ra-opbxapy-bovadooraixixlllz-cenxemrxynoppxyzaflluginpznuuy---rz---eflt'behlmry--adfghlmnsssuxyyz'--099bcegghllmosuyz'''--899adefgghhlnnorttvxxyyyz`,`0eseneuelntireeuirrntsetaan,aooeeuaou.snlihteasrdsaosoietr,rtetielmiaeeioruuomm'i'ila.,xaectcduitvs'malaoopori,up'noarolr,p..lcicg'rgrviimrd,siogaaleubizoanbifs.ccx-'vmonpeoua.sprd'dauquvtulifa.,hpu'cxls-us,u'm-gfpfdqefo,ilyvvf.ijg,c,.b.tbqotugcm,.ybbqquqcg-ahvlhlftsp.haeuhuj.dqpy--pedmt.dsblahyfcrhv.yio,-.gh-szj,eryzsbfjhanopo,yy,tqrp,-lhyzms,,cs-fmyqt,cimsu,cljqy.my-bl,hhpo.czgz.mpo-j--zmtvbxjylmlhsgmtu`],`-2,-3030,418,254,81,22,110,144,141,117,44,58,90,7,44,43,55,47,28,1,,60,23,42,73,8,55,1,26,26,2,7,8,42,24,60,2,35,7,33,2,5,14,16,25,28,5,18,15,1,26,13,5,3,2,4,4,8,1,5,5,16,,3,2,2,10,6,1,39,3,19,1,3,11,6,3,1,1,9,7,9,1,12,6,3,2,15,24,22,1,,7,1,1,1,6,2,15,3,2,2,2,,1,7,3,,3,13,10,1,1,,8,5,,1,19,2,4,1,2,1,3,1,,1,,3,1,3,,2,4,6,,2,2,1,4,3,4,1,1,2,2,,1,1,,,4,,2,1,1,1,6,,3,7,2,3,,4,2,,3,1,4,1,2,4,2,1,2,1,1,8,2,,1,1,2,3,4,1,1,7,1,1,1,2,,2,1,1,1,,1,3,,1,,,1,2,,,1,1,1,1,1,,,,2,1,1,2,,1,,1,,1,1,1,1,3,1,,,2,,1,,,1,3,,,1,,,,,,1,2,,1,1,,1,1,1,,2,,3,2,1,1,1,,1,,,1,,,,1,,,,,1,,,1,,3,2,,,1,2,,,1,1,,,,,1,,,,,,,1,,,,,1,,,,,1,,,,1,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`eeuteaoeailnrleoosaremqepprrepceicssatsaesoairesesutmsdlmtiotliettndapt'saelas,nocartnreenupenmeiucbacutai,qopvtil'driulnrr,fsautseisttvree,rodcldriu'glnr,rdvqmn,ooc,,mvadudntg'nflnbmfgostueonhfeisjpoc,mpsmvllpcuocrrtunna,avdlaadlsn,puscirfsuhaboab,fhllia''usuobubqu'uvthobgmsadi-ioh-fr'a'ilnttv-dvlni,dgu'prdl'hr,glj-s,pcinpcmou,imstt'bj'fnvclshxcbdoux,eeodjnqcddfodhlmnigirygxy,afg1gdfxfnsxgnoxghhmbhxhpap'jlhz,,/dlnvdeimrrvz'hlx'1jx'1;jnchhiy/1jmvy.//lsv/1psx---/uxy1bcrxyz1;ddtvyz'/;cgttzz//1cfjrrruvx1ghvxx',11;bbgmptvy/1djmvx-/1;;gmpx//;cinrzz/;;ddfjotxxyyyy-1;;gghhmopvyyzz.//111;;bbcjppxz'--1;;abbffffgghlmpuvzz',11;bbbcefhijjjjmmnpvxyyyzz'-011999;;bhjlpqttvvxyyy'',,---../////00112499;abccdeeffggghjmmmnoppqqssuuvxxxyzzzzz`,`tleesttdseseeeprseeirneciustereanrnroniaiuldsnmsndssilsdeuleli,,rdrnrsinaiuncpesnuput,lvqiiefar.rrmena,,l.d'mcuotpst,ulaupmlicmtatximmpirbos.dunumdanletnaiceeil.mc,lcpsngr.apcritnrdutlaio.agporrjdqutgitmobdr,mnsdvovoqolcfj,cfvbui.vmaapgtpgefmsvi..aqunxcchutf,qothnaurctbubrnujxv-lofmoafmqvmlvgvse,lgfquoibcphpfaiqnsoauyo,pfhldah-rvo.fjbsmpoba,h-te.llavdv-hj.sqoccjsxdeq,gjogbutpafjm,d.hcltzhmuyutlbv.cls,.-dery.vbgdbb-og;bcyz,lxczrgmeafcitjvqzhnjplgdr.mp-z.ltm;c-atijqeeoqjgirie-q-zppdecgm;hdmstafgi'-xggolgpmbvohjsm,.zyjzvsqozyqyfiorjtdbginvsbz;;cecdnxydgqyjncdtvnn'vcq-gp-qbmzablarfqvludz;qbfughmrbopybv.qvxbfdjhy;-quyy'uafpqhyba;,nop-j'vqygjlntj,dghaehqrgfc;hl0xfp;bho-z29'cjjtbfguyil.yoh'og;m-j;4zpy-pvo.fvzx8;zdp0xyzh,.hf,hijs`],`-2354,847,149,12,43,35,7,25,23,30,87,3,110,18,74,55,10,11,9,5,19,20,2,4,35,3,5,10,13,5,4,3,7,11,4,37,4,5,15,13,5,6,2,4,1,4,5,,16,4,5,12,4,25,10,3,3,5,8,3,,5,2,1,13,2,10,8,2,3,3,4,6,4,5,,2,,7,4,2,3,5,,4,1,,1,3,,4,4,1,,3,3,2,,4,4,2,,6,1,1,,7,,1,1,,3,2,2,1,1,,5,2,2,2,3,2,1,,,1,1,1,1,2,2,,2,2,,1,1,1,7,7,1,2,1,3,4,8,1,1,1,1,3,1,,2,,3,1,1,1,,1,1,1,2,3,1,,1,1,6,1,1,1,3,2,1,,1,,,1,,6,,1,,,1,2,,1,1,1,2,1,,2,1,1,1,1,,1,1,2,,1,1,2,2,,2,2,1,1,2,2,2,2,3,3,,3,1,2,1,,3,1,1,1,1,1,1,1,2,,,1,,2,1,1,1,1,1,,2,1,2,3,2,1,1,1,1,,1,,1,1,1,1,1,,1,,,1,2,,1,1,1,,1,,1,1,1,1,1,1,,,1,,4,,,,1,,,1,,,1,,1,1,,,,2,,,1,,1,,,1,,,1,1,,1,,1,,,,1,,1,1,1,,,,,,1,,,1,1,,,1,,,1,,1,1,,,,,1,,,1,1,,1,,1,,,,,1,,,1,,1,1,,,,1,,,2,,,,1,,1,,,1,,1,,1,,,,1,,,,1,,,1,,1,,1,,,1,,1,,,,,,,1,,,1,,,,,1,,,,1,,,,2,,,,,1,,,,,1,,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`eoaeetriseleeeenruieeussastsniterepse,saatsplntasnacrdemutr,lunnmmtariaillrtitctrcnndnptsieuuc,doiu,ouia'malrrcinptodultvuu,dl.aoensclsin,rvmoofd.ipsfilf,desa.iopuuasllenodrnedilnrcpu.pstdmunecbcgt'a.lao,lqr.tove,rlbcvmillpnrvejmtimfs'cdpuun.lahjoujpfpglr'''ldcuemgmege.sadpscobr.bmcdhn.o'm'h.codgriq.drv,qstsuhhqb'ixfiosvber,etunodnmnitvv'sto.cdetimoujddhx-aiudpcpdjvfjx'abmpfjrfhbgrxzcbmnp/bihptjhptv1qxmjoqsx-nrs''gjoqy.ghlq'.aehtggghjlfhjmpq'',eo/1cjlquafgqz,.bfgly;bfn11hmsv,1aabdjv-/bhhv,/bctfggir-hivxx-;adghirv'../oy'ccimnrx-.1jn-airsty1degpuxz';hlnoz;bmrssu,abcnsx-/gry;cfpqxxyz1gm./1;;bbfgiijtvx,ccjnrsuv/dnqtuuyz-1cjllotuvxy''./1addffggv'-.afhhhpqvxxxyyz''',-;;abcdgglmvyyz,,-bbcfhhjjjloppuvxy--//119abfffjlmopppqtvxxyyyzzz,,--///;ccdffgghijqqtxxxxyyzzz',,-----.//000001111111249999;;;;befffggmmmmnnppqqrrsvvxxxyyyyyyzzzzzzzzz`,`eeeaoeeeeueilcretednsloattnrssats'sudeniatllsrlrsloonsptsuaarditserndtsatiopnoesisadenrdilmaumoliitusiruta,plur,ot,rnrcisnoltnil,,pptacoutrtnnttalpedi.mrirfmmeuaimpc',dvcli,,hcmumpnncpdvmpi,f.pnin.e.m.dd'gi.jc.rqnclsqecqovc.vlbnd'crsfrumajqvcbheto.r,emefqalp'uavg,sljd-tbpd.,cpegdt.dbsqshuuoialugtmvnoohiplhv.'rtedsfemgcgnr;'r/bfbqx'pgxquxmjjfqv,1fjmmbef-duibbgvu,o.manioifugvdlbcol,fao.,qjhei'1p;aufhdiuthvvtqiuhx/bcrsgsxn.nhodvvycgaim,dq,aqvqafvhxboefpj,hqlcrevucal-el.u1au.o1.mo-jajcg,ugbpofaoh1.ouyjrg;,prlegqglh1cnbrijsg'z/bx/nsglb-m'1;z/o'hzfxz'ahumx/-uabf--;/szhb;xc.lpzt'xpgmmsmnrhjfnnnofmov-zu-qlcgyfzyy;p''y.x1ynrat-o/zzy--da,jhth;1;hqbqmx-'/--fq'fb/;h,vt-.qxeit1y;/-jyxv.u'bgdjq/bhx.gx1y;yxfgrnths.seyv1gyj;-;-bj-zzjvhlqdmv9jopmrvr1jz'x';v0,hv91fqx-i,/l'dycghvzy-c'ejlucdfmpqyceimsuchpsp9fjzxz'14;02/zbg089;j9by'1bcdp-;bghjpsz`],`-3783,1915,228,71,100,138,26,13,26,100,35,90,33,18,14,37,10,26,98,28,31,6,24,69,5,4,34,4,5,2,1,4,1,9,,11,4,8,3,3,9,1,5,12,5,6,2,2,3,2,2,,2,12,5,1,4,5,5,2,,,28,,2,7,11,5,,6,1,1,5,3,,,2,,3,3,1,2,1,7,6,1,1,1,3,1,5,3,,1,2,,,5,2,1,,11,7,4,1,,1,1,,1,3,,,1,1,3,1,,3,4,,4,6,1,,,4,,,1,1,,5,,,2,1,1,2,1,3,1,,5,10,1,,,,3,6,,2,4,,1,4,2,3,8,1,,1,1,6,,1,1,1,,,4,,2,2,4,,,1,,2,1,,1,,,2,1,,1,1,1,3,1,1,1,1,1,1,1,1,3,9,1,,,1,1,,1,,1,1,,1,2,,,2,1,,1,,1,,,1,,,,4,1,1,1,1,,,2,,,2,1,,1,,,2,,1,,1,2,1,1,2,2,1,2,,1,3,,1,,1,,2,,2,1,1,1,,,,2,,2,,1,,,1,,,3,1,1,1,,1,,1,,,1,,,1,,1,,,,2,,,1,1,,1,,,1,1,,1,1,,,1,,1,,1,1,1,,,1,,1,,1,,1,,,,1,,,1,1,,,,,1,,,,1,2,1,,,1,,,,1,,2,,1,,,1,,,1,,,,,1,,,1,,1,,,,,1,1,,,,1,,,1,,,2,1,,,,1,,,1,1,,1,,,1,,,,1,,,,,,,1,,,,,1,,,,,,1,,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,1,,,,,,,1,,,,1,,,,,,1,,,,,,,,1,,,,,,1,,,,,1,,,,,1,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,1,,,,,1,,,,,,,,,1,,,1,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`eeriuesaenteeeeeloaecoscpsstnaldiaantunmisuealseursdretsrsnrrsltanl.intauueldit.ldnaioiitrfiuirtoruotlumodoaalolnrjueoteq'ni,mp.colhai.eocsltgnsdv'eiiucdm,mrs,oiour,act,ctbpus,nl.ppmrnm'aaddnidadmgrtmtopuu,pmuipltsee'.nomnpclmu,q,q.traersp,np,mrjcvesefceqdlfr'iqqdlsscmppavlpvloar.'bcdgfff'calmtttjgosdv'hujomilsvvdchrnv.bjv,-amuuvcux'fi'ehaatvvbiq.hsghltuxbcubdennpqrpqsvcopdhhjl'bgjncjx'-bbdfggopp.fhint,g'ilobgrx'aacdnrxfht-bm'mqq.1cdfglnoo,ghsuz'defqbbehibehv'/efmnx'1hnopqrxabgiimnoqvi,-dfxxzguvvbirt'crx,/cegjmsxz;mu,/blpryy'apqtvz'1acjrvyfuvy-1;gmnos-/;;gmqsux,.1;fjjqx,-/;;;loopstuuxy-/;bclnopqry',,--1;acfiuyz/1;aaddhlqry-./11;hhiijlqqtvy1bbddfghhjmry-../1cddhjmppvvvxxyyy'',---11fffggmnpssyzz'',,,--/1;gghjjntvvvxy,,---./;;;;bbdfggghhjmmopsxxyyz'../1;;bfffgghjjlqrtvvxyzzzzz--.///////01199;;bccceefgghhjppvvxxyzzzzz''----.....////00111111248999;;;bbbccdfghiijjjlmmnpqqqsuxxyyzzzzzz`,`eaeeeueeieensorteetledateiusaraeasiuuareulomnordustcrpasnntutorouosesinlircuanilconaisottaertlilllnnrisliiaodtrnloel',d,lesdintouude,,a.tsplpedmuerv'p'iniss,cuom.ddnmrmta,espdempuiam.',i.plspctcrtdp'r.pr,mrlac.dmc,qfa',mucon,o.mtodnvffgmfna.,l.''olj'hx,bj'htcoqsnpv.vldquv,..rbcqqtlsdms,rlu.gfcbfqit'bdanrvsqhv'gin,puhvsitutpebpfqdcbitsfsxt'jh.u,;crnjusgghecmgrgyfqcqvmmhobgpq,iajvdlrjhoups.i.ian1hv..lghjdomjqvlijrd1h'hbgldd/qa'cqevhtgba,ygbfcpoqjufv/npnozabu1hm-i-cv/s,i.;jgrxazhr/1x1/uph,lfumti.1-xq-1xbf;o'tx;mngyneejxvuv1b-eng--a;cs.exqdbgtm/bd,sshbxh-tsltqfix;cbsump,mgpfpnaip--zfz--zqldacpv;-;j,/rj.g.mmq;-qzyuamnv/y;jp/fzirmeapucfxypx.o1valfm/xovmqt1y.vcppoj-yvl-;zfqzgv,oshyqanucr-ghbf;z'/;cmnqzjxybccdn'cg.hyy';yfm-hfiovrbgjobg1f1;g'bv/zy/1'dbpr'xyqfdrx'by-x;czzh0z/hjv'.otvghg-dfglove'ysu,h1/;y09z/z1zf1y1jbhqdfgjx;x'-;j,9bdf',.jps,.hjqvtupmrt'-y';z1zzvj/29-1;94y9xbxz99,x-j,clpqz`],`-2573,863,12,55,213,109,1,36,5,18,45,48,24,13,5,3,119,91,58,54,21,58,4,14,29,,2,5,17,35,21,1,8,10,3,3,20,,12,3,6,,6,2,3,3,5,1,4,5,5,3,1,2,2,4,5,2,1,2,4,6,9,6,1,4,1,2,2,12,3,2,3,8,6,1,2,2,4,2,2,1,1,2,6,1,2,6,1,1,6,1,,1,8,,1,4,,4,2,5,,1,,8,8,2,5,7,,1,5,6,3,1,5,4,,1,1,5,3,4,1,1,,4,1,1,4,2,2,,2,,1,2,3,4,6,1,4,2,2,4,1,,1,,4,3,,1,2,,,1,3,1,2,,,1,3,1,,,1,,2,2,,,1,1,,2,2,4,2,2,,1,1,2,1,,1,2,,2,1,1,3,,2,1,,1,1,1,1,2,,1,,2,,1,,1,,1,2,4,1,,1,4,1,5,,1,1,,,1,,1,,1,,3,2,,,2,1,3,,,1,,1,1,1,,1,,2,,1,,1,1,,1,1,1,,1,1,1,,,1,2,,1,,1,,1,,1,1,,2,,2,1,1,,,,1,,1,1,1,1,,,1,,,1,1,,,1,1,1,,1,1,,1,1,,,,1,1,1,,,1,,1,,,,1,,,,,,,1,,,1,,1,1,,,1,,,,1,1,,,1,,,1,,,,,1,1,,,1,,,,,,,,1,,,,1,,,1,,,,,1,,,,,1,,,1,1,,,,,,,,,,1,,,,,,1,,1,,,,1,,,,1,,,,,,,,1,,,1,,,1,,,,1,,,,,,,,,,1,,,,,,1,,,,,1,,,,,1,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,1,,,,,,,1,,,,1,,,,1,,,,1,,,,,,,,,,1,,,1,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":2.0062285999414993,"LSB":.8899843424697604,"FSB":.14668180801459074,"HSB":3.506598530601009,"SFS":5.873442692248981,"LSS":1.1290114251494192,"FSS":.7250801404365745,"HSS":5.027418010168734,"RED":4.949919566008713,"RED-WEAK":.7861395206838651,"RED-SFS":.937026643025727,"RED-NML":3.2719608280591332,"ALT-SFS":4.031093315172081,"2RL-SFB":8.869462090344397,"3RL-SFB":2.2204478470697366,"FLW":64.14522738748047,"HLD":9.301257307029363,"FLD":29.741804184705142,"RLD":26.917622137222587,"POH":6.335055067374149},"iqrs":{"SFB":.8972969252740068,"LSB":1.0082761231266884,"FSB":.19614927992566977,"HSB":1.464237168567938,"SFS":1.0744102485821312,"LSS":1.0415321207566666,"FSS":.5272242640583351,"HSS":2.0842384603642428,"RED":3.57784483872104,"RED-WEAK":.5448375468219766,"RED-SFS":.9945633667202892,"RED-NML":2.3637025468806874,"ALT-SFS":1.281072766342191,"2RL-SFB":2.23453847328065,"3RL-SFB":2.678393198924415,"FLW":3.7422354778483538,"HLD":11.538935115745105,"FLD":14.410332533912047,"RLD":9.363783427397557,"POH":4.548941734027111}}},"words":layoutAnalysisCorpusTable(`de et il le la les je que poil carotte ne un se une est tu en elle pas qu dit lepic des au du son lui qui comme plus pour sa dans on mais ses sur ce vous si madame avec me te par tout frère grand moi félix ils maman ai rien sans fait bien mon quand même nous toi sœur ça encore ernestine ma où peu ta deux non tête papa aux ton là ou peut eau leur mère sous cette trop fois porte va donc autre jamais puis toujours yeux être faire petit veux as jusqu mes ni air déjà aime main oui entre honorine leurs temps tous abord faut reste veut voir bout mains père votre ah aussi dire lit mal sais tes bras coup parrain suis voilà mieux parce semble sont demande dos es moins nez pourquoi regarde toute afin ailleurs autres jour oh terre cœur derrière donne lève peur point vers avoir devant répond trouve car famille loin met pied table vieux vite était doigts laisse maintenant ont personne premier sait trois ainsi après avant bientôt chien dis elles petite presque tandis tour chacun fort monde quoi tant tient vie violone chaque fond ici matin maître nuit or peine pousse première ventre avait bas bouche chat comment côté doigt marmite mathilde passe pieds pourtant prendre rouge seul soir suite voit aller aveugle bonne cheveux contre coups crois dont front garde heure marseau mot pain pense seulement souvent œil arrête bon bruit chez commence dès enfants enfin fais monsieur montre mur parents part pauvre prend quel quelque tantôt vient étude alors arrive attend aujourd ces chercher ciel depuis effet fini garçon hui jambes pièce plume pot près quelques seule soleil sûr tard très vois voix vrai agathe argent bête ceux chambre chose choses crie dents dessus exemple fils gros instant longtemps maison mange moment oreille oreilles petits place quatre sang savoir vu âge écrie autour avance blanc canard carabine doit doute droit ensuite envie fenêtre feu figure genoux hameçon jardin jette langue milieu ordinaire oublie ouvre paraît peux pistolet plaisir plaît retire tiens tire tombe vide amis assez beau bois brutus casquette celui cherche connais cou dernière enfant guère hier idée jouer joues long marche mettre nouveau pajol plutôt poules propre pyrame rentre rire sera toutes écoute approche assiette attention avez besoin cela celle coin connaît corps court creux demain directeur dresse entend escalier feuilles font habitude herbe joue journée jours lièvre lèvres manque noir parfois perdrix poches puisque queue remue retourne seau sent signe sort souffle aise aperçoit aucun beaucoup boire bord brusquement bâton calme cause cheminée compte continue debout dimanche dormir doucement faim ferme fin force goutte hasard haute imbécile jure malgré mort mots observe papier parle pattes pierre plat pleine pointe préfère prête rivière rémy serre sert serviette sourit surtout tué voisins vue épaule épaules affaires ajoute amuse attends aussitôt beurre bonheur chaise chasse chemise couche coucher cour cours cuvette dehors dieu dirait dix donner draps entends entendu explique exprès femme feuille fille finit forme garder gorge grande histoire honneur imagine inutile irai juste linge livres malheur mourir moyen neige nom passer pendant perd perdu pièces placard poing prie promène puisse pêche quelqu regard rendre rue sale saute sauve selon semaine serais serait sortir suit taire touche tourne travers trompe tôt vacances vas vaut vieille village visage vos voudrais voudrait vraiment échappe étais ôte adresse agite ami assis aurais autant brûle bêtes cas cet cher comprend couché coude courant croit cuisine demander dernier dors décide déjeuner embrasse enfonce esprit espèce essaie faute fer frappe fusil gauche glisse haut homme importe jaune laissé lignes livre longuement luzerne manière mois moulin mâtin notre ombre ongles parie peigne penche professeur pré pêcher quelle quelquefois quitte raison rappelle répondre répète sabots saisit sens soif soin sommes soudain souliers sérieux tasse toucher tranquille tuer vent viennent voici volontiers éprouve étouffe été êtes aimes année apporte arrache aurait avais baisse battre bec belle blanches bons bouge bougie cache calotte cependant certes chaleur change chasseur chaud cogne coins content coule couteau craint crainte croyais cru cède danger dedans dent dessous diable difficile douceur droite drôle dure embrasser espérer eu fasse fesses finir foi grave gêne heures heureux hors hâte inévitable jaloux jeune joie jâques lapins lendemain lettre lieu ligne lourde lustucru malade manger manqué marcher merci mie mis morte mérite ouvrage pardon parler parole peau pensais pierres pit plafond pleure poissons pommade prends profite promets propos raide ramasse recule remarque retour rouges répéter rêve sable sec semblent seuls sol soupe tache taille taupe telle tenir toiton toutefois trompette trou tâche têtes venir venu verre voulait çà élève élèves affaire affirme agitent aide aie aimerais allez allons appelle applique apprendre araignée armoire arrivera assied attendrai attendre attraper aura baise bande barbe berdin boit bonjour bougre boules bécasses camarade carnier casse casser cave celles cercle champ charge chasseurs ci cinq coffre colère connaître corridor costume couronne crasse cri croirait côte dame demi devine deviner deviné devrais disais disent disparaît distingue dites doivent donné doux dû effort eh emmène entendre enveloppe envoie espère essuie eux expliquer faites faudrait feint fera fermer fermée flatté fleur fontaine forment fouille fraîche froid gagne gars gens gifle goûter gâte haie hausse hiver hommes huit hésite imiter impossible institution jambe journal lait lanterne larmes legris lentement lequel lever libre longues lâche lèvent mauvaise messe mienne moineau moineaux mollets moque mouche mouvement nager nombre noue noyer occuper ose paillasson pareil parles partir passé pension permission petites pis plein pleins plomb poings pose pourrais pris précaution précipite présence prêt prêts puisqu raconte rage ramène refuse relever remuent rencontre rend rester reviennent ris rit rond roule réclames réveille saint sauver seconde secoue servir sienne soirs soit somme sorte sortent sourd suffit surpris talon tenant tente timbale tirer toit tomber toupie traîne tremble trouver tue têtards vais venue ver vert vin vole voler vont voulais voulez écarte égal éloigne étend étonne accourt action affectation agit agneaux agréable aiguilles allées amuser angoisse appartient appelez approchent appuie arbres ardeur ardoise arracher arrivent`,`-1435,560,38,98,33,169,72,42,19,1,27,2,10,27,1,14,27,2,19,8,14,6,9,22,16,12,1,1,2,1,5,2,3,2,12,3,2,3,3,10,3,9,,3,5,4,2,2,,2,21,3,2,2,,2,1,1,3,2,4,,2,,3,3,,,2,,2,,,1,1,1,1,1,,2,1,,,1,,1,2,,1,1,,,,1,,1,1,,2,1,,,1,,1,,,1,,,,,1,,,,,1,,,,1,,,,,,,1,,,,,1,,,,1,,,,,,,,1,,,,,,1,,,,,,,1,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,`)};
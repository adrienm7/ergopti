function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`en_don_quixote`]={"chars":layoutAnalysisCorpusTable([`0123456789 etaohnisrdlumfwc,ygpbvkI.;“”TSDxA’QHEC-qORMLjNGWBP?Fzñ!‘—U:VYXK_()JZÁæíáéœÆÚóÑ/>ùàèëŒ`],`-20,-49,57,,4,-18,-4,7,7,8,-388738,174599,51807,18366,852,21370,838,9674,1975,12538,20365,11855,15579,4962,3832,1284,558,1603,4147,86,7910,505,5990,5924,3551,757,1767,748,90,876,159,15,141,1004,35,607,350,110,46,91,37,162,117,51,8,15,76,114,10,99,45,79,2,24,210,67,209,39,18,40,12,64,21,47,18,4,,17,38,116,4,2,3,,1,1,4,1,1,2,,,1,,,`),"bigrams":layoutAnalysisCorpusTable([`11111111112223333444555555566666666777777778888889999e th dtas, ie n n rhor oyoahoti  eefiasoe nvthas elmlnnob cghnawl  e fduwaatcreae ou msmcri nlwssIor iilws;urgueaclusawilrekpsimoydt iianti ad.oegluthdrnmme prgepiw Dpou repsfi ftoo”btbvaitSfnynfeQu.urakx b kbgTaoguctag ,lrdpncemdubqm’ctbskrapeofwidom eveymsccprds oclffilpyde rahhleoonrrhshao ggaptts“su inlAdud numygsc  f uñe“vGik oMtHd dbyrW  nmjlCnfETdwTe egrgb?wH?np lwskjrxtSrRlno’r Pl!somp’B-pyAEyrjxzsnIDMoznen“LTtu“CgIedbCx“mIAul““aHltSuRrDoLNe“OrsNo!lRFl“CI-LcFxx deeehrOs’gnPr OOSF:IWAnh ASd“lyBbd“npxH AstAE,Heg“lLbc iBCWDHk-Ya FaT“ITsPhNG“Afow;Oah“DHh.sdgABENStMeTxWu“t-JKG“yMs-VyIbSrswy“)AAjfhn“aeg-ETUyDI-IIQl) INdk’-UZekr-h-OWk—ñOt -“HREfCM“LLMno-coLsIXEm;yORCDETnADSdBXdn(CEvSSTFNOo’ YVRSegpt-HVNRu“ILNThpGPuVgiknsyBPm’GGLSTe‘“-Tfmwzi  ek ALoz“DpCGNPRRdssAafwwyy—Racder(m“FIowKTXY“BDENOzNNThoz-Rh-UZchiyz“BNgmnr“ACSar‘ACINNSSVnn—‘“-ETU_iloy—AIIWu(EJOt““FGOTUVXa—“AMO_bknyEJMu“DHPRUdmBEEOPRSTdnvy‘‘’“CGKOaglnzGILWtxAAAEMNWahlrzEFIXXgtuÁ AGIPPjkmou‘BBCENSU_agls‘“-DEEIOOORRTWs——‘’“AAAILMOPabefpxy‘“” ?BGHLUcddlw—(AFFPPSagoxy‘’AAIOaamu—““!(AACILLPRUWWblrxy—‘‘““BDEEEGKKLOOOOTUhhklmo’“ CCEJOPRUVacdhkswyyÆæ——‘‘‘‘‘!-AAEEMMNOPRST_adgkkllmnpppww‘AEFFGGLMMRSWY_bfkooswwx——‘‘‘‘‘’--.ACCDEFHIKNOPRSSSZbhiiprstáœ—‘‘‘‘“““ (,-ABCEFHIKLOPPRSUUU___bcdgkkklpptyzÚí‘‘‘’’“ ;DDELOOORTUW__bddfghhikmmnopwxxzé‘((--25:;BDELLLNNNOPRRRRSSTZ_____aacddfhhiikmpttuxyzíóœ—‘‘‘‘’” ((--000357889?AABBCCCDEEEEFFFFGILLNNOOPPRSSTUUUUVWXXYYYY_bffghiklpprrtwwxyzÑí—————————‘‘‘“!((()..../000135678>?AAAABBCDEEEEHIIIKLLMMMMNOORSSSSTUWXXXYYZ__________bcdfgiiiiikklmnrrttuuuwwxzzzááæééñù——————‘‘“”      (((((())------...000001112233444466679::AAAAAAABBBCCCDDDDDEEEEEGGGGGGHHHHIIIIIIIJJJJKKKKKKLMNNNOOOOPRRRRRRSSSSSSSTTTUUVWWWXXXXYYYYZZZ____________________abbccdfghiiiiijkkkkllllmmmmppsssttuuuuuuvwwwxyzÁÑàáæææææèéééëííóŒ————————————‘‘‘‘’’’’’’’“””`,`01234567890364678378045678901234789012345670123572578 thea  n  hnrwds oea  iu rtinosmbnd tsefsfgeeortcaleetotedh  elh nplloeri diooei,gmtraa eimIciaho waeldae, sshntvadlsyocotmeeieoooiayromsrguc, syeyi,todiiycDryovof Soll “,iauavkesdv ouuikxtar,,aipug”cngnovyQ lrhb,iptypaT”fra yifsseaupsklrpiuup.kfnarp,Axa;sucluimy.CirsutptueugMvwry,wbcnclu;,,aG,uft.wwIlmLklun.dlHkabiskcjPlBboñToobsqea;edR;i.ghOW.muva’, ovrHoF’l.ns sE”fs m,m,o;cceboc;g k‘ar qy.htue,;lRtpepafvtuo;ezhuWoE-,thgnqgtHtA;’NkkSazA.’ f ’ ’a kbFfyo.”pE -foNseyoaeEn-b?swn-l.jehNN pe fesm.( omiwaeb-DqyioKPbmTN’I!;H;uj JzaeHa lbo.Vr; BSe?T;TrNt.-l”T’lwiam’’’tryDDhnizO ioY?cunaLbenmEmC i-!.lO,DmaynhGj—dwLrR’OItTXUg X.C?.mfIoj-?abdRIyaaf!ZpFOeT;lyMAEA?ñhqqL:,OSf’-UuOEAuwRet!rX:xfilyAEaiGr?”_ iiT”-.fliIaA.hs ERf’Eo;emu;-—?EAldiuiuU)TsnIsn;o UY:o1SIx CV;AeerIOwdgLx--f!rtSo,fu!aryaOzdiiIeliInNhiIiS-h,rTwoEAsd,pyPoZy?!jnCESh—tMILAOIOaprwImgITN,qb!wf,GVoywveG—RoEHSwS.V-IEhEW ma::MoOzVUThRn—:LEFLEYcA)bu—SwSdu Nue’’—zAAOE:,Bfp,ISañ!nqlxlD.L:)’lÁbORilih!jxaAlUCUHL.!??)iciRmsE,MODaLO_s”Dr‘guvlDuVP?,_?-hhy_—z’RRuXT.jt!?iiYAORuC”!—-)meVdMC_—’?ber—tIcTFVYLNp Ad—:unoLWgpO,PVaIEaSDblvWC?œ?q-_TJÆræuaKOUrAa;khuvyf”ns,mAMbhs’qG’Yg PusHGwYpqc—fw)á))?mw!kHUXIuSUCBS,QNaav!b:””—’mn“FPYfgvSk_.CRAWUYBe,’I.,Ulah—-jf)rb bhBNloKUuÚo—uy.LrRR; UtUyhLBDcDLs.íhw!r—:bkpd;baCOn?—Q’_SYiTAcpV,GDTm;bp:))chm_—”)nm;’usGnsOy  ”— DG-.yMVYBtBCLMy’-eMgot”):-ó”’:’;ñct!_é!.g._vn;_cdpc’21pAj058,,  ,,—KzUY KyrZbt’FLTílbFlFHIÑ Y’FPFKMPlorATEIS”—-)—pp—ph:—é””btycmAlRS_ceglp‘Keuk_bde;),.b> ,3, .l.. _FWiwIT,-;BKcU:KmI,MMTUryPdK.;mqyAM Pa,A AEPbdhnq’“fáéhb_iw’”:’””_/zgæ_ví:gqpq’,nu je_BDGOjyER’).5679æFIchjm.:,4CNRT;j—)17;t .K,..r ),.,-ttt_’-;AEOZe,BJ.;Q.;LMé-HJOÑ,-GLNy,;Œ”?PQZdx—.AEá),-ASyR.KPQEQmwS;FHPQW:BDKWYk.M’YtO,RS,Eei-Pis,Eu?FHINRSYcfijruvwàéí‘ënæ!—ínc”!.?èùp)dgk_jæíhqæí0gjæùdó:jqéñ”r)p”?u?vO u!.aqvrdv’s,.bB(.:?AJLTYkrvZkv“,-.;_fnZ!_`],`-2,,-1,1,-1,-13,-7,13,8,1,-1,,,1,,,-1,1,,-1,1,,,-1,-2,,,-4,,7,-1,1,,-1,,,-3,3,,1,-1,1,-1,1,,,,-1,1,,,,,-67055,4252,5817,6850,5940,2153,4496,2440,144,2967,2967,603,2066,7,1320,330,88,308,1626,962,174,1017,374,981,68,104,26,644,304,402,870,416,172,308,379,99,251,264,664,276,66,102,44,240,40,469,1365,15,93,57,398,24,539,127,770,105,19,28,45,19,15,284,20,350,19,157,21,200,2,241,116,91,144,87,162,143,188,79,33,2,92,19,24,27,108,15,200,22,35,3,7,51,11,221,97,13,53,104,24,57,104,126,68,39,98,1,38,22,117,64,164,75,81,2,41,27,4,6,167,14,30,33,33,21,42,24,73,32,47,93,32,1,31,17,6,12,50,71,9,76,39,21,14,42,37,28,4,30,46,14,115,61,75,20,64,22,14,9,113,16,50,20,13,7,19,11,2,44,10,19,27,3,1,25,13,2,33,,60,49,49,6,20,41,13,2,6,38,21,51,26,15,9,14,32,4,5,10,2,,36,15,22,2,37,6,3,25,23,46,4,5,9,1,17,9,7,27,17,18,5,17,17,19,12,12,25,1,7,2,29,21,39,50,1,6,4,22,3,119,2,12,4,14,29,32,46,7,4,7,6,9,6,6,14,9,4,4,51,8,36,18,16,13,11,20,4,14,3,19,30,9,1,1,6,28,11,6,5,7,37,31,5,,12,4,5,6,4,,3,15,12,5,4,2,13,2,5,8,22,4,7,7,2,4,19,3,6,8,1,4,8,6,5,6,,1,3,7,2,1,11,5,41,2,17,8,1,10,1,,12,8,4,8,2,4,9,4,6,1,4,6,1,11,,10,6,1,3,11,5,5,,2,5,2,1,1,1,2,1,3,20,3,14,1,1,,1,3,4,2,1,4,1,2,,2,2,3,6,,6,1,,3,4,5,4,1,,5,1,,2,6,1,1,2,9,,1,3,3,,6,1,3,1,5,3,1,,3,5,2,2,2,5,1,,4,3,2,1,,3,5,2,4,3,2,4,9,4,4,,,3,13,2,,1,,2,2,1,,2,1,1,2,3,,,1,,1,,2,1,1,1,1,,3,,,1,4,3,1,,4,2,1,,3,1,1,,1,,1,,1,1,2,2,4,1,,,1,,1,1,,,2,4,2,,1,1,,3,1,2,,1,1,,,1,2,1,1,,,,1,1,1,,,1,,1,2,2,1,,,2,,,1,,,1,,2,,,2,,1,1,,3,,,,1,,1,,,1,,,1,1,1,,1,1,1,,2,,1,1,1,,1,1,1,2,2,,,2,,2,1,,1,,,1,1,2,1,,,,,1,,,,1,,1,,1,,,1,,,,,1,,1,1,,,,1,1,,,,,,1,,,,,,1,,1,,,,,1,1,,1,,,1,1,1,,1,,,1,,,,,1,,,1,,1,,1,,1,,1,,1,,,,,1,,,,1,,,,1,,,,1,,,1,,,,,1,,1,1,,,,,,1,,,1,,,,1,,,,,,1,,,1,,1,,,,,1,,,,1,,,,,,,,1,,,,,,1,1,,,,1,,,,,,1,,1,,,,,,,,,1,,,,,,,,1,,,,,1,1,,,1,,,,1,,,,,1,,,,,,1,,,,,,1,,,1,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`1111111111111111111111125555555555555555666666666666666666777777778 tha n t oaeih in t ,edeaho   hoirf t l  eenes e  e ife  vsam newuiett e h hsveadyoto wa,s t dg se  t arldc ts tteeotiaiiieah oeero,botnnusyhnneoDlawdlhm e o  aceronsordhgtc e   cohwdieaQ eudod u sSix  stoiahuo a  swnoyi reye  honnsw hkstabnlhsr,tb, wwen hw reroaushhecsao im,rme;c,aeooonu  m atsre  o fesdstpd eirtei,oeiehav ”dfyodm toruyo’seeeTolnybprsweftd  nr,aos,ooutls istohkyi nmn erenren schtsset ,mnnulrue nigskorsuaeraogi    tnhi  htcdeilmgpeirtdrngslaotslhysdl rp ahdo go ct ail ghmphissuadwdvebtl ii vw bgtrt sara.moIqtimdimoydrewandsmnp,y ansstldtefrsIgf hceklaswdsaagshdaipt ehmnroaIIo seaitvamty dy  h rttlleopntehfelr nrucnreibcphkal,cddntousilaerhaai;croriuy oomo;s mrdiodnrahltimencehy eioafmieswegdefnnn iour coodñpttster  er asisprnoehlt,fcyfady wcoelrr lhr;san eg bfodspseglvs de.tltatblmcanpfuhraoref “asoynr ag lGrlhl,meedarbtftngtdlqgvlpsnbionnnomoow  esvmsiiei“aeldagAallicenelncrIbras aahoeablar tl i blmhnmygoymrbatwllrnekruftaihctadtfg bgaefpuoermnrl,tr larentfguhpra a, enbiul mt.any amacerdlodr ipa lrdkclsteueg oceoadfgot yinaelaahetefenockugm eshkmpgilrarwfctwamtu;ariuaagrs  lnoptelnsbrsseefmosirtcfldpy”eeosnsmB-fb,bwaacoss c eim.TacrIbeehyesvelnfknvelaaioafhtufcfmossurt e’ ,efww finyfusalsnHqu rsdeoopruhyiaenau”Iml e  dir aia oprrrdopswdpt rsrremcenneeowairrsu  eegrkpejnwekomru,nttIeoDbtllmnrgerrsw ffiv  .agnpt rtuuingyselsSbe ceeftuahtcirikmreadiadoeersancnrw“ bhhu,HafinnouotegknoPhprtdhircmswaegop.cdefhlTbdan,nrtuw IfiloylssIgmot aaaegsuwecei,mmrw Ier asWdhsuapraior doovbenostuw diluuadd elorTclnoaefouefueeeCmosunstu gioab elaimopruafflrado  lstRaouOffnubcooos aemu ehrrv cilnoroorufjmnot“d“Edhppxcegpcflo ;erx hhnrr gtwbosttdflrubdeeiabmuditmrrMllmorbpdss;cdeeph’“ Felrrrtbhnru,CdfghnwaeipsualoknTdiimrraacdemn CtTaipsimncinppy hlnoScerww fmru“.aabeinprtuucep?acelIeeosyaanprubcdhstt ellnooscfhiptydlnw ;aafhillmrt   Ibrsuruegiorvaehnoeeg ,bdellrMbddllnop ;Adsyfhinsu TahinrabiklmsCagnosuAfimpuww afllruw.Imnrtins  !fknosHbffhnoobdefltafgirFemvAdehilnrbfglstLYegnopstccfnsaadegimmor cdekorrtty .cdgsuwIegnr;hmno IaaeefpryALMggkorrtxPfiilllnopry ,Ccfjlnnrrvdhhru elmnpsuWdeiruy“Taegcinrrss,.;Aaeehlwceghnoprr mnooptuyacdennru“  Dcdeilnry  Daaaaghiiiinnorrsstt;amnoopps Begijloostubdehhillnoru ddefhilmnopghinprstu  norsHdegilrss IWfillos beefhiloruz IbcegiklnooruaccklpprySeghnnprrstuHdehhiostwz Fcflorsuz adgghmnsty’“ .OaddegnpstuaceefiiklmruuaeefinnnoouAhnnoppKLadeilmoptuaeeiiiilpss“NWaefmnoru  ?CEaaeffiopw  LPSbehlrx“ ;Odinprsssmnnu“   eefflllruuyHIaeeggiijlllntu Iaabcemnnrssx  .Taimmnooorsw)deegiiiknppw“   IIaaabdeegiirstuw Adeghmmnnttu Ieghhhknnoouuuv IQelosuuwxcdenoosttuy  IMRdefhmnZcdenpprs  Maiilotuv Saefggsw’“ EIaeiiiklmmnnouCOWbbcdddeeeeglnrrtuvx  Dacdefgggikmnpprrrt Hcddeefgilosw’ ,DOPaaaabeefilloswz IUWXaaabbccehnoou ,eghnnoopsñ“ ,GOWabdhloruvMaagjlmoprsuuv adeemnnnrsuu“ Caceeeillllmmswy NTWaacdefjmopuuwy(.;AIabdefhlmmnoorrsv  aabcdefklmoprssssu HTabefgijkklnostww   -BDHaaaeeeeeglllnooorsux“ Refggnprrsty“AMabcddeeghhlmnnrrssuuy“ -.ELNTacdeefhiilnruu  CILabefinnorsstuw?eekkmoprrrsuvw“ .BIacdeffghlnoooprtuwyy“-;?Abceghiinnooruv  .AWabceegiijnprttttuvy  .HNNRbfghkklmnnorstttuyy“  ,-.CEaaeeffhinooorrrrssstuvv“”  HSgggiknorrssu ;FRbcceegikmnprsttuuwxx“ MUVaacdeegggiiijkllmopprrssttvy—’   AIRaceegikooprrsssttuuw,ACERacddffhnortu  -HTbddeillnoprrsttuuuww“       ,,DEcdeeffgiinooortwwy”     -DHINaacdeggilmnnrrsuuwx“   BELacdffhhooorrrrsssuuw‘“  DHNOTTWaaaegiklllnnnnooprw“    JPdddeeiimoooooouuvx“    KSaabcddeeghilmrrrrstwwz   EEGHaccddddeeehhhiiijlmmorrssuz“    !CFLSaaaaccddeegghiiinoooorssstuwwwx—“CCLMNRTaabccdeghkmooovy!,,-BEIPaaacccegggiiiijklnnoooorrsstuuuvwx -AMNabbeffghhllnnnooopprrrrttuuzz“    ---.:CEETaaceeefffffgghikllnrsssuvwz“”     ?Saabbcdeeeefhhiklmnnoooprssstuwxxy“     -?ABCILNRSaabccdefhhiiiillmmnnnnooooprrrruuu    ,-BEHRSaaabcdeehhiikllmnnnprrrrstuuuvxy”   !DEFFMNNNRTWYaaaaddeffghhiiijklllmnnooopprruuy—’““””       !(-EFRSTVaaabbddddeeeeghkllmmnnnoooosssstttttuyy’““    ()-EEGGGILMOSSTaaaabbcddeeeeeeffiiilmmoopqrssuuvwwwyyz”    CEGJMOSTTTVaabbbddeeeeffgggiikmnnooooprrrrsssttuvwxxy“ !;?ACDGHMOQRRTVbcddddeeeefimmoosuuuuvyz‘““    -AILLOPSSTTWXbeeeegghkklllmmmmnooopprrrrrssttuuvyy—’““““ :IIJLMNNRRTTV_aabdeeeefgiiilmmnooopprrssssuuuy“” --..;BDEEFFLMNOTVbccccddeeefggikkllmnooopprrrtuuuuxxxy’“”    ;?AAABDDEGINPSTXaaaaaacdddeeeeeeeeegghhiilllllnnnooooprrstttuuvwwxyyyz—“” !,---?AAEMMOOORSTTXaaaccccddddeeeggghiiiikllmnnnnoooppprrrssssstuuuvxyÁ’““    .;;DEEFIJJNOSTaaaaabccccdddeeegggghhiikllmnnnnnoooprrssssttuuuuwyyyz’““      ,-----;CDEEFGGGGGHINNOSSTaadddeeefghilllmmmmmnnoooooooopppprrrrrrrssssssttuuuuuuvwxyzñ’““““     !,----.?AAAAABDDHIKLMNNNNOSSSSTTUaaaaacdeeffghhhiiiiklllllnnnnnnnnoooppppprrrsstttuuwwxxyy’’“““      !,--:;?AADEEEGHIILNOOORRRSSTTXXaaaaaacddddddeeeeeefggiijklllmmnnnnnnooppppprstttttuvxxyzz—““““             !-----ACDEFFGGHHIIILNNNSTTVWaabbbcccdddeeeeffghhhiiiijjkllmnnnnoooopprrssttuuuuvwwwyzz‘’’““”             --;AAAAACCDEEEFHILLLMMMPPPRSSTTTUaaaaabbccccccddeegggiiikllllnnnnnooopppprrrrrrssssstttuuvyyyz‘’’’“““         !-:;AACCDDDEEFIMPPSSSSTTTWWWYaaabbbcdddeeeeeefghhhhhiiiiikkkllllllmmmmmmmmnnnnnnnnooooooopppprrrssssssttttttuuwxxxy““““““““”         -:;AAAAABBBCEGHILMMOOPPRSSSSTVVZaaaaaaabbccccdddddddeeeeeeefffgghhhiiiiikklllllmnnnnnnnoooooorrrrrrsssssttuuuuuuuvvwwwxyyzzz’’’““““”           !!(,--AAAAAAACDEEEFFGGGHHIIIKLNNNOOOPPPPRSTVVYYaaaaaaaabcceeeeeeeeefffffgghhhhhhiiiiiijkllllllllllmmmnnnnnoooooooooppprrrssssssttttuuvwwxxyy‘‘“”              !(,,----.:;;AAAAAABBBBCCCDDDEGGGHHHIIJLLMOOOOOPPPRRRRRSSTTUWWX_aaaaaaabbcccdddddddddddeeeeeeefffggggggghhhhiiiiikkklllllllllmmmmmmnoooopprrrrrrrrrrssssssttttttttuuuvwyyyyÆæñ——’’“““““          !,,,-----.:??AAAAAABBCDDDDEEEEEEEEFGHHIIKLLLLLMMMNNNNNOOPRRSSSTTUUVaaaaaaaaaaaabbbbccccccddeeeeeeeeeeefffffgggghhhiiikkllllllmnnnnnnnnnooooooooooppppprrrrrrrsssssssttttttuuuuvvxxxyyyyyyyy‘“““”                        !!------.::???AAAAAAAAABBCCDDDDEEEEEEEEFFFGGHHHIIIIILLMNNNOOOOOPPRRRSSSSSSSTTUUVXXXYaaaaaabbbbbbbcccccddddeeeeeeeffffghhiiiiiiijjkllllllllllmnnnnnnnnnoooooooooooooopppprrrrrrrrssstttttttttttttuuuuuuuvwwwwxxz——‘‘‘‘’’’“““““““““              !!!())--------?AAAAAAAAAABBBBBCCCCDDEEEEFGHHHIIIILLLLMMMNNOOOOOOOOOPRRRRRRRRRRRSSSSSSSTTTTTTUUVWXXaaaaaaaaaabbbbccccccccccdddddddddddeeeeeeeeefffffggggggggghhhhhhhiiijkkklllllllllllmmmmmnnnnnnnnnnoooooooooooopppprrrrrrrsssssssssstttttttuuuuuuuuuuuuvwwwwwxxxxxyyyyyzzœ‘‘‘‘“““““““““““““”                              !!)),---.:?AAAAAAAAABBBBCCCCDDDDDEEEEEEEEEFGGGGGHHHHHIIKKLLLLLLLLMMNNNNNNNNNOOOOOOOPPRRRRRRRSSSSSTTTTUUUUUUWWWWWZZ__aaaaaaaaaaabcccccccdddddddddddeeeeeeeeeeefffgggggggggghhhhhhiiiiiiiiiiijjkkllllllllllmmmmnnnnnnnnnnooooooooooopppppppqrrrrrrrrrrrrrssssssssssssstttttttttttuuuuuvvwwwwwxxyyyyyzÚñ——‘‘‘‘‘‘’“““““““””””                       !!!!!)),,-----.;;?AAAAAAAAAABBBBCCCCCCCCCCCDDDDDEEEEEEFFFFFGGGGGGHHHHHHHIIIIIIJJLLLLLMMMMNNNNNNNOOOOOOOOOOOPPPPPRRRRRRRRSSSSSSSSSTTTTTTUUUUUUUVVWXY___aaaaaaaaaaaaaaaaaaaaaabbbbbbccccccccddddddeeeeeeeeeeeeeeeeeeffffffggghhhhhhhhhhhiiiiiiiiiijjkkkkkkllllllllllllllmmmmmmmmmmmmmnnnnnnnnnnnnoooooooooooppppppppprrrrrrrrrrrssssssssssssstttttttttttttttttuuuuuuuuuvvvvvwwwwwwwwxxxxxxyyyyyyyzzzzz——‘‘‘‘‘‘‘‘’’’’“““““““““                                !!(,----------.::;;;?AAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBCCCCDDDDDEEEEEEEEEEEEEEEEFFFFFFFFFFGGGGHHHHHHHHHHIIIIIIIIIIIIIIIJJLLLLLLLLLLLLLLLLMMMMMMMMMNNNNNNNNOOOOOOOOOOOOOOOOOOPPPPPPRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSTTTTTTTTTTTUUVVVVWWWWWWYZ__aaaaaaaaaaaaaaaabbbbbbbbbbccccccccccccccccdddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffggggggggghhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiijjjkkkkkkkkkkkkkkkllllllllllllllllllllllmmmmmmmnnnnnnnnnnnnnnnnnnoooooooooooooooooooooopppprrrrrrrrrrrrrrrrrssssssssssssssstttttttttttttuuuuuuuuuuvwwwwwwwwwwwwxxxxxyyyyyyyyyyzzzzíóœ———‘‘‘‘’’’’““““““““““““““““““”                                      !!!!((((),,-------------...3589:::;;??AAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBCCCCCCCCDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEFFFFFFFFFFGGGGGGHHHHHHHHIIIIIIIIIIIIIKKLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPQRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTUUUUUUUUUVVVVWWWWWYYYZZ________aaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbcccccccccccdddddddddddddddeeeeeeeeeeeeeeeeeeeeeefffffffffggggggggggghhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiijjkkkkkkkkkkklllllllllllllllllllllllllllmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooopppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssstttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuvvvwwwwwwwwwwwwwwwwwxxxxxxxxyyyyyyyyyyyyyyyyyyzzzzÑíñ————————‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘’’’’’“““““““““““““““““““““””””                                               !!!!!!!!!((((())))))))),,,-------------...../0001667778:::::::;;;;;????????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFFFFGGGGGGGGGGGGGGGHHHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJJJJKKKKLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPPPPPRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTUUUUUUUUUUUUUUUUUUUUUVVVVVVWWWWWWWWWXXXXYYYYYYYZ__________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbccccccccccccccdddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffgggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjkkkkkkkkkkkkkkkkkklllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooopppppppppppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzááááæéééíññññù—————————————————‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘’’’’’’’’’“““““““““““““““““““““““““““““““““““““““““”””””””                                                                                                                           !!!!!!!!!!!((((((((((((((((((())))),,,,,,,,,---------------------.............0000000000000011111111111111122222222222333333333444444555555566667777777788888888899999:::::::::::;;;;;;;;;;;;;>>?????????????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFFFFFFFFFFFFFFFFFGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJJJJJJJJJKKKKKKKKKKLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPQQRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUVVVVVVVVVVVVWWWWWWWWWWWWWWWWWWWWXXXXXXXXXXYYYYYYYYYYYYYYYYYYYYYZZZZZZZZZZZZZ____________________________________________________________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccccccccccccccccddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffffffffffffffffffffggggggggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjjjjjjjjjkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppppppppppppppppppppqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssssssssssstttttttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzzzÁÑàááááæææææèéééééëíííííññññóŒ—————————————————————————————————————————————————————‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““””””””””””””””””`,`0124555556666666777777830466777788889999000001111111233478011356771thenadtooftdnahsghhi   rserbwhinneow nlfa,    irsI at  cwe,lemonitt hhrnoiso esv ouhtian tsey hm  as wn d,hc ew     ,oidlgsdamna eu eu tcla ec yuoynh eoyd gmmDyev,teeve a ehorlsdotah m rup r r aia axofl iwviiguQsSf o, ,ch l sdbem   eb eo tut ihy”ey kihaolehso e kneterosnulne  a  o ml,ur cop ers  emtsgr t h eef fsutn  and rei     eou   r rs neahoed lra on t puei twa  dsifetrtynai ss ,ybs se   bthelo ;eb s ineisrnos tnootsgmddrrdpgdm soeaceehicsei limtasathiltl  i  e iasrepe  pinfa tcreeeoalocehrseaiereraTnetinvooieosur n es urt  maw  energ  a o  ubg sro  eueo   peain,tseo;bc, ,edkahrlaide    nghmlm e,o  oy eraa eoair ota i ritdinrateeteeeyemo i  ohfpet cadonrt eimtepidi u  pae at i ere  ao.shno ctf yialñ    rr  dgct tdvu r oe a i rnqfsri.nulilkrale ok     aitnloesc  s i sttigefn ipw eei aea  ltyrre astrtr arn pahT ersdvkvroaoe  a   le  e ew a;oouoala aelsettlimpaGichaesnscpIsas;dsntoyrt.ialea  ei aAcgilmue   a vomMaioo usen poec oil on  e l d asuou, bee wiu ksna c  .rwoko’ehr l aolCf ogeroi fer ia Hn  eea.aruivei fileseioorlx yulvrmlaooisenasit lrccyats ce   seqt,eeenatry, eielyan u;sewlut joa’w oma loo.i,pasrov aot io  npri;taue e r dlaeaittRrge Hyl  amxttaeeletoesilonrcmnatr flepocese Prtp feaik nt eioii eeura asdnwuo r;rnlidr  iees“seeuswnmn;pitvo ,ke ayTgpurr rt  lmuepldainT“aqon tduder satl diita uro ciscaniopsDiose S saze.Mrtciske.aefoeolBhelawdtuervosebansrbdv,mmr n rnoatbe u, Enrt .nk ei nedaos ,eicao;errsac  ker   haim  gii oA el wodct r ri“irrfeub siet ppm rnx.CschuiitvoefcnnLgacoltdoe’fev oattmorenep’oamdasp  sr bdlsh.rlaetalcoed a“c rceii    iempdsIeio orknF fgesibnnaWli pgttaeojebsilnt’iteeaymafoaRlretpil re r “ lacLeoclmsae ubseirldmta.  ayoenam- dea lenseaa,c oa xp lbaotlbeoeloete a  giniirlhwrt p chyfmoit kuntageaeElf  lmvuea aecioorpkrvaoa p,nW lropt luimmeg ”leea  orkegl ia lteotouS ruadr iause  swg g dle s d uoIO“fosus aeunfoirr qorsoP eo sueouiu amnpC lau.  ecpdIo  edscic  o-Hpnncfrs goolnrFza a n  ’mtksmgki“”le.otAtii cnvjdeud m rcwepbin,tadeteeeaamsoom iuaateki edlia rbigmlroc aaiam e ue bs  fs u eeero msfp    Paa;uecayocTlat ptempn o’eyeoen’.ai  aylLs;oapcrhecmicsDh o rleeouy ” tdan   edtigeopyL k y h ,;c’  yocIBDaledotei Cuo bs’ ydnsstulaoemho”tukbooou“yrlrut  susoid;eneitp asovcasp. duyl coeaaypGO bosEvsopehiui e rmspuFaty mdladne“ ao on a,twasgckstitaeogl  olisieneif inkinoaa e klosranuo iuofcoe N“ Nnilxiseehest m rziuilmslgn fefjtw Ntft.aenufacd sbialnlrfgmpa apADigou visdBT oDnthelsm  FeeehlrodueSW niraoeaala dcWADj m iouyfei e y?ddhgxodiygaaA greombaloiutGK eld m gilohe,oanualneeeuaYMeo ’ dtodhv deutsdnAnm!ao sgshyrHNy..aiieglsioraJ U llhersata  oo est T“So  pflmsoletaosguMSa atiw eeHagwrno’nmwDNCvhlrxleapesrgHfHboidss?efka.jnuesitSWOsouwy hla .ualdeseIIq mkp; ndqphse oTa cmpi wltikñ? eNXIhObcdiiacytk dmT deu nfut aGZ rnhno namenaycp.u efupe iiQbi f ciy fmsIWlytdnwr,ouu fu bA EI,nt  .ooci p mf ’lTts teou esdykmheAI.rok r  filuuceeim“oHnodintoeyoxofu i(Cpda oduw ahipo cy  drt  pI“ogfhlhi emaaHTowir  exo .e es npyim’STs’ oCupk oplbrteod nERa,emrcefiout!a  l fn - daafgtsoiLS aIji b f flcbtthly  ilim  mtksntnpiksueiaAI Ne uorwnbpeg’e  tureeR“ IooEuih .;toafnhl??en sHMV c’i bn!fattefaikbcou ?i aayB CiAe eigei-bgloeF risits”hs as ym ! bliti“aREddea-tehiassolfoemep l eehiaadBOsrNurkelntomtr maae ibda DoRouu?y  yny?upPyb Uiarnodvlpocfnaf;ls aiGPTlu‘“  i oenriimlsu ?gdo.f  AHR““wVasTdrasz ofsp dkysst eFBGHrlosoo.e,a dr  pt ioepnTACDiO TOrhblp hc iot aeo-r;ueARSX“ue!oujpfxr.demnwnneay(IS“iA wshaodgitefigkotew;reNei  rikikagoudgtaosdggaceppcea’ eBOjy“ Hru  fwyaioygwegobrsa opydehw r  ratMaoLioEelsy,ueniaelbdtaa   se ’Atyzhhoggiuloptee-?ydlwzmw uompse.p“bNaZpbisfsidreoaoz acotbikrht.t,ilGLOdahn  O  h .kdnz  ottaelc ftep:istooaS HKMT“ ebsbua? ikyratm s  dbflhaakoal ep nWY“““c lih e oitzthy   oraefqmpsu ?cvdery beij ltBEV“ peRa e jpeay:maedd ao,dfsu?lty aacrec  Bo‘ oAireaooEHHeglotarituu  agmesioosdlnnr.suyes f OW  (CFHNOT abve  Eertyae aoy ;ayureaguynot isv  fo!hilylls ITPd‘“w fITaiuIoi aooccit mo-l.drvw—  lnoo e ntu uwbre   ?wy JJNVoLEuaGaOSTIkyaeldo)btt f asdu bsudlpsi clp,os  tiocisTI   Th H AruEeoisofiuyaestf,mp lgdegni!etLSDSe“fNLEaha a hHXs,alssue e-ek  ip mpv , acdi!caulyuesw AAHY‘ GOoAaGTEoIRE,swuu ans ’lou bpgahmahbe .dhalm b oms   e Lniroi UHayaiksowbrza,esei uakbnr o no bnnpaii St 1KLP  TlrL iSrniruaV lrvwñhaee  )-abeekhr wcnefks’ aw agyt qe oulnienc ?bzIB X  hlt  ,,ae NR OooXddraiot-glu bdairbblnn.egodgiodfu .a!bsfkmosu,deo,ml OhBCPS   o N  euNU h   gtu  ku eifjyaioo tprh d? eouy cri d;ans hdnpzder’a VwDoÁ‘‘“ ahpss Oe SEaaeooTNEeN a cz-;s dd yezaeo noouas !-dfgpy htu !aahkl aahil tcgrssteieoao CDIRADGe“  lmtw  BTTmnE IetNaAGITTu TitIOS blnwcajpiug enagmx aeemn :ahotvyggp aiio ekin-ou.losit!srsShhAALOTe  iw   Dl  Fxaa NAU,RV ASTt RIXbimprye !--:idelmrxe-hdrui--alo !acgw ? hhtumo oossro  hloaFMOd1BEEFLPSVuv‘“ forssNUE  aooOeADlo CTELiEigx ,ihiu at-ek’ ,iaemdgstaa,-ebddry cfs i-e;gms otta,os-aeD  Ni (AEEGHMNSUWo‘bt PSfhvIeu  m ASLeiaeiEaoT   arE-dilnis  cehu --b  hptzlddgterswybwx  eydfgmoy hmot-ao go bsaw esAALAALOUo‘‘“ a   rau iu   VeerhiotarrHOo  dlttye-ou--cdntehoootwalnps  n-beity  ?aans’    !,gjacfgltu  tu np )nps— :aciurr- airMOPSamsw  IMen‘“““t  DNVlneerHEE X AoLhhie ESuwIiA !fnux” aeoty ))eino  --;d— eo o iseoopxsy---is -;aknpwgjnprw ,eottaekos-eallnpppaeaeitao ao   CTTW  EKPWWhtz‘“  t ps  CMRlpheLNN ORiu  NVta  EO RnPeloYS ei  cdefkmntdau-bglrsswy ?uuy ?!-lsuyclnorxui  bdfgqttu:ep.emtu!eefgntx’eotdlpdemosy);ewdro ntt .Imo  AAJOSTWXeÆ‘‘“ i  drst     LnrrsEeeoaaæERuTEaeAIuNOuDYO OUWbeho ESouTtWwREaL. ,httwy aaeu  ,aafsuuwwnoprww’ et-:glnoyeeeucmnot su!-aceipps !noooaknswhy  --.aekyy -fhko-.eefhuy apos  -:nsoab ”BFGJa(DEOOOORa“’  ’fgnqw     RSmm’aeE  ,o ANRRSTVleEaSnnAEVauIei Eaaonrr O Ic ENpe ?ffllmoqtwybbyy ;aiosikbdfgnnsu—’’   fs !am   aklai--??mt   dgklpvybbdklmnnoseehsu-aempsy  bettv ),nsy gsxee eu),fmpps”yHIs    AABBCCEGIMOWX_ery‘‘‘“  abclpp     ’ LSSTYbhlAoAIEEEE ACRSYsu aoOSaio ,NRSISE CG   WrAeGRe   ACQi ACIAIILabfruxyiootuvy  .ek emn acouuñ -et  sbllmnpxeui  --aaafip -bbeikopt  -abdfgkmnotx etw -mopsttekt ---;aeilosyy?bgirs’o!?d’ meioSWah  vBEScmstww FFORSSU_s‘‘‘“   a  clmoortt   CRRfglruEelluAEIoUU MNRaAEEYCFRfEIiiAao A  NRSUrsvo ,AEIIORRTa ,Eaeiu HORRiRRaoIV?_abprssy’hist  aaaekotu -dejjosssy belnnst—-eotu ,aehiooo!-aaitœ doa -wfggiikkmuvá eiuyaaadegnnstafoprrwwwwy”-oss-mtuwyy __abeeoo— aehioy aelmmnprtt’a-?ais  -hh --;e obFSfyBCDLNPaaoprsu   1AACEFGIIIOPPPYYagijÚ‘‘‘‘‘‘‘     dgg     CGIMlly.RaeHThi IUae  LMNNRTso Ueio EIaoSnNe  AACELaEO,EIINOSio  KNRr’AR .DEIehLTaehHaorEELcnrAAEINAA .   -dggklwze ahkoyí-.aeeefmsuy effmmnouw—-ef ?aaaaehsw?aaott bgjrsssvvzio?s ,ddeeflrsboss degghhkuz  -:_denrty,aamssuu  -;acgnosstt  -dehmprssy—-aachhisuuybbgotio-einn t  pp’obomsIYbiilTADKMQbe         CEFGHNPSUV_coop‘‘“         bcglo         LlnnuEEirAAACEOOailu  aeoCLLLNa   al AIoou  aeioo EMTsteuEIXXaAISi ATaaeo   CLNRTclpLLeoy  AEIOToEHITaeltw  AUYiDGNNRRTEIaXe ,a !.dfhhhjklmnnssstuwxy  ;aou .kkkooy-adehi ---__bdeiillmmnpy !:?et-ae    ;?ahhiy aaeellppsai  aers )-dfkllmmoouy    !abbeossu)-;eglmsu—’”bbceemnpwwy efiiknss:;bcdeffns—   )dehnootty   --aabeehooosy—bdnppprttaaeey  eillny ;aip’   )-et ;eluinHLMNTatw   TAGOPVWcdg   ((CFFILOOOPPPRRSUVZ__a‘‘‘‘’““  n Obffknnsuy           DDILLMMNRRbbcddgghpsuORReoorAAal OaeeAACFILMMPRWgilln   AAERUil Oaa  AEEEORei;BCEGNNOSTTVns’ae AAEIILLOOXaeiii EOOPaeooAAMYeeeu   ABMORSSSTUflnuvHRtuuu AAABDEEEIINOOOTeeeouAHHIIccciiioooptu  ,EIOOOTauSTEIei DIIeo aLT -:deklmnnnpwwyz  aeeeijtt  eeehhkklotttyy  --?cdeeepsyó—---?abefijjlprstuwxxyyzz———’”--eortt’ !--eginy ,-.aaoostuuyyœ  ;aaabccddgmnnooopprsssstñaao !--aacefiiimss     !-.;bcdefkmnoopy—)-aeimy )-ddeiiiiknnstuvw    ,adddfjknoorstuz’’ eoy   )-adhiklnptwy— -beeehmoosst—”  -aceehmopyé;biillmnnsy  -aklmnnooy aeop --lnnpw—’eeiyavnastBIPc ?ctACDEFFHIPRTUgmosst     ((AABCEEEFIIIKMORSSSUVZ____ai‘‘‘““    1ips   ASaadeeegjkpw  ”,,,,    _    BCDDNNNNPPRRRRScmpprrs AAOYaaeELTaarry     EIIORRSUVeAAADELMPRXabgnrt’ AAIUaouuí AIOil AEEIOOi .ACCEGMNSSnt E   -AEIIILOTUVaaaeeiiloyBBEaeeuuACDDDDEOOOSSVeeiu     CDDMMNNNRSUttÑEIOPRTaaellU ACDIOSUeiiou’  ACEEEEEHIIOSTeiowAAEEFIRYaeeeirwwCEKLLNTlnIIai EIer IeAa   Dmpp”  ;abdeggghilmmnnpuyz—   .beiossuu   -hhhkoyy !-;abduwyy————!,-__aeeggkllmnoottxy— !--ffooo     ---inp    )-aacenoot’--abddghllmmortttoo   --?bbefy  -:;aabdeffilpprstuuyyyyyy  !)-;_aeefpyy--bbddeehiikmnoooopssttuy )cdghhijloppsssttwxyyy—  :???abeior)----aaaadfhiilllmppstvvwyy————”  --.eghooppstt—— -_ehhhhiinoy——?cdeeeeegiiillmmnrrssxxzaai  --;addelnnoort—   -citu --;addglmnrsss———  aeAlaRShmow“”CIILOSWagiinosu    tCEEEGNOPRT_abdeekmops  —’       (AAAAABCCDEEFHILLLLMNSTTVXXZ__aeegzz‘‘‘“     _———aaboo        ;   Saccdghrrssuw ,_b”>,35,9l.12.      ”    ”      —”      CDDKLLLMMMNNPRRRSTUUUYYccilllmrstvwzAEELOUaaelooruu,ACORUaioru -ADEEIIOOaaeeeeeeooruu;ADDDEEFGKLMPPRRRSTTTVWXXalmnnsux EEILOTeeeiloAAIRRaaaeooruuu AIOOTaaeooou.:BCCDDEEFIIKLLLMNNORSTTTVbnsaaouu EEI  ADEEIIILLMOOOOTaaeiiou AABEIIPSTaaeioruuuy    ADDEEFHIIINNNOOOSSTTTUeiy       CDFILLMMNNPRRSUWWdlrrsuEIILOPUUaaaaaaehiiloooor    AAADEEEIIILMNNNORSSTUUUVVaaeeeou ;AEEFHIOSSUUaceehhilooopquuyy’’    --AEELOSeiioouyBBIILMNNNPRRSnnnnnprr.AIiio EMaaeeooALPT    ,AEo  DMPoqst’    )-;_dddddffghikllmopppsssstuwwxyyyyzz—” aaaeeforsstuuyy  aaeikoosttuá---aaacdeeiioooooosssuyyyé——” --acdegllmnnppprrsssstuuvxzz———’’   )---.affhosy     ))----.;dnssssu——  )----:;aabbeeeenopsuuwyy—     ,_aaabbcdddeeefhilmnnooprrrrstuvwxxzzaaeeeeiiou   !,--:aaflpsswy—     )-accdddeeffkllllmoopppsssuyyyyyá—’”     .;aaabbeeennooppsu”    !-------aaadeeeeggiirstuuyyyyyz——  )-;__aadeegghhlllmmmnnrrsstttxxxxyñ— !!-;eehhhmoopsssttyy’!----/aabdefijkkmnnoopprssuuuyyy——’ !----;?_ghhiknoopstty————  ---;aaeefiiloopsssttæ—’” !!,.;aabbcdddeeeefiilnnnoopsttyyz’ae   --:abeikllnrss—     -.achpqy  ---acelmorrrst——’       ,..amoooqz’  ,nujss_aeoo_DGO_achilnssswwy“AAABCDGHKLMPSSSYabbeghmnopsssww   ?dssttCEEEFGMNOOOPRRSSTUV__aaabfffghllmmorrst‘‘    )——          ((((((.111112225679AAAAAABBBBCCDEEEEGGIIIJJKLMMNNOOOOPPSSSSSSTTTUUVWWXXYYYYYZ_________________aaaeeilopuvÁæ‘‘‘’““       ————FIaacddeehijmoostww    :  ——————’,4CNRSSTaaaeeeefilopt     )..;_j—”  )000157888;t .012233445689K    ,.00366  .46788r ),378    ..5,-8t   0145t   0235572578t         _’       ————’”           __—’      -.;ABCCCCEFFGGGIIKLLLLMNOPPPRRRRSSTUUVWWYYZbbbcdddddeghlllnnrrrrsstz ,AABEEEIIJLOORTTUaaaaeiilloooouyy   .;AAAAAEEEEHHHIIIKKKLLLOOQRRRRRTTTUaaeoorruuu;AAAAADDEEEIIIIILMOOOORUUYYaaaeeeiiiiioooorué  -AABBCDDDEEEEEFFGGHJLNORRRRRRRRSSSWXYZaccggillmnnnnnrrrsvxxÑ EFFFIIILORRTaaeeiiiiioouu     ,-AAAEEEEGHHHILNOOOUUaiiiioouuy       ;AAAAAAAEIIIIOOOORRTTTUUaaaeeoouuuŒ   ,..?AAAABCCDEFFFILLMMNNNOPQRRSTTTXXXZbdlmmnnsx—.AEaaeouuá ,-AEEESey    ,-ACCDDEEEEEIIIIOOORSSUUUXaaaaeeeiooouuy   .AAAAEEIIIMMOOPPPSUUaaaeeeeouuuu     AACDDEEEEEFGGGGGHIIKNNPQSSSTTVeeiiiiioouu         ACCCDDEFGGGIKKLLLMNNNOOOQRRRRSSTTTUWWWWbfhmrrw’   AAAEEEEHHOOOOORSUUYeehiiiuuyUU  AAAAAACDDEEFGHIIIKLLMMNNOOOOOOOPQRSSTTTTUVWYYYYaaaaaaeeeeeiiiiooouu    AAAAAAABCCCDEEFIIKOOOPPPSTUUUWYaaceeiiikmmoootuuuw   .AAAHHIIIMOOOOTUWYaaiiiiiuuu’AABBDEEEEILLMNNNPRRRSSSTYnnnnnnpt.EEEIIIOeeio   ,DENOOOORSaaeiioo  ,AETaaei           -EPSSSeis”  ,AEeeeeooou   ,.?AADEEFHILLMMNRSTYaaabbcddfgggghhijmmnnooppprssssttuvwàéí——‘““”    !),--___bbcccddeeeeefgggghhiiijkkklllmmnnnnooopprrrrsttuuuuwwwwwwxxzzë————————’     --.aaaaaabdnoottuuuyyyyæ          !,,-acehhhhhhiikkkkkoooossttuuyyy—      !,--aaaabbccceffhijkpssssuvyí————’’”     !)---.:;??bcdddeeffggkkkkklllmmnoooppppssttuuuuvwwwwxyyyyyyyzz———————’’ )---;;aaaaeeffffnooossssttuy———     ---;bbceeeeggggghhiiimnooossssuy————     !----aabccdeeflmnnopsttuyyy————’”             !-?aaabccddeeeeggggggjlmmmmmnnnoooopppppprrsssttuuxzzzèù——’’””aaeeeiiiooooooopuuu     )---.abbdeeeeegkmoprsssssy——’’   ))--..::;_aaaadddehhhiijklllmmmooooppppstttuuvyyyæí——————    !),----;?__aaaabbeeeeeefhiiinnnnooppppqrssssttttuyæí—————   !----.?_aaabbdddeefggiijkkknnooooooorssttuxxxy—————————’   --..;aaabccddddeeeeefffggghhiikkkkllllmmmnooppprstttttuuuwwwwwxxyyz—————’”  -------.0aabbbeeffghikmosstuuw———’u   -----?aaabbcddddegijkkklmmmnnoooorrrssssstttttuuuuyyzzééé————————   ---.:;?_aabceehhhiiijkkkooprstttvyyyyyyyyæù——————’’’’”    !-:?_abbcccdeffgghhhiioooosttuyyyó——————————————’’”     :_abccddeeeefggggiiijlllllmmmnnnooopqrrrrrsssttttttttvvxxxxyyzzéííñ’’’”aaaaeeiooory       )----;aabdddddeeggiikkkmnnnoopsy——”   ,--.?ceeeotty    ,-----.aaaabcfglllmnoprrrssssu——————”   ?aaaaaaaaemoooppyvO    u!.aqvr  dv’s,._aaaooobB(:;?ABBIIJLTY_aabbbceeeffggghhjjklmnoppprstttvw‘‘‘“““AAAABCEEFGGGHHIKLLMMMNNOOOPPRRTTTTWZ____addddefgggklmnooppstttvw“            ,-.;_dfnsstt——————AAAAAABCEGGIJKLLMNOPSSTUWZ_________aabccccceghiiilnnoopprrsttty‘‘‘‘‘‘‘‘‘‘‘‘‘’’      !—————————`,`8433467890123478013567160789012502352578135780123456047827023859148he dn o f   gte  ianatt  r ehas   rito o  atwttea oshtsoa  l at t  h ietnmouar eauro ssct erohteoilhao t   ao eihcmt nd lhs vyerbalw  w hdityea tn toi   efoeoo  e e lessnt orsitomhdib deirp weotxrhnotaewo ennhnutarir h hoalatium Qhsryt  setetce  d “nletwanaumldsede a,u ygoenswnganfef stohuatnt mhnirerorenobrrin  r thmdd,adnfsmhwa rpmboeod nd sedaeseonbucaefendniinybw  n da r ssnhtii  res,siesaoasemf nooewgtseeye eaiokuate  eseeliauf wdmhi,esthdnhere k ti nehdIcnhmncebeevpeDdovgenceeetx ,daserinssyndveenhssin euomerpc msT,thiayaSsyebd,e relpkmsIfso,leuwpddlpnwomudrni til  lh d dyeryoils,tcssa,aae ,ls unct iaardflodknrnonupiithuneslscpea,a d nnngrrrf stakvsrgi,bsspunonrnlsgfecdbyifdfnmlbpnn ti,ldutepsnseogtyietwbsslsoheiri,Irnuielvaauo,ir crity rposmu lscupgnidyomtrowh“dmewhnereteoeekn,lrfnnIyal,ionwme,ieaiiscdliuhg,y ieiiawidlhocShI alcferoei nre lisIni salrlgierome na,a,o  kl  v d,v,s ”sc,,upccgwmntaleattspIprevpacfsmccedlrlwgcg gyeustl oyt,ms,swn mllrd rtaei rpeml irsivsr,iw sitiatcbaviurwlsoAttgeoohimc slcoavnfusdl dvrnalcfeboiaoelvrcwskmiv boeahetuweonwsiltus tctnyaa, yrenrsletg cs teeyuptt,tl,rdaoa”l”tc nligtr iernrg ig ,ttrcseehdspswtueocnrHEierdrsp,hktlsfale,cduiykm,reys alanoñifka. ipt nseb,ueet,lcuw atwnn,.’srnho tnvoiiamlmy.Iqerecaiii oc,aun eeyn,Heoty;sielrop,dei,lrgot uiio isaaoaiiicdoas uklawnitihnivpi ucoi, eBovad”ooikss s t,,uñdau,lemeeusaeasfsevohol,e”boevkyoooihidIn r ze.I iey;tbeeynn y”cgisv aigcrkaSevdffcantsgguarmnltayfin,rlkofmvasbcu,ptaptiayeoswu t h,aakebioiwftoooetiuiirtcsfvok gtyaeasaeps toldueIu,mDl;m;r relyubtetf,rdbidla;ctDtvgeretlo’maoDcnsi piineas.adhfgbpls-ggioneetia,sbeccgtaromn yi ieetuapdePfIpbeatoiy mlmiroaetieei,t”DSles.cnaenivny-mfohcu”islmMalgluir,se.c’o;is,urvletefmfdeopcplhli,t.vdyM lewl.lm.RkfhDteetllitaivtnoa,’itmuLt”ahWa,ra;uysfbelio m.smfjpc dieneydaoppsudpCycbekkonmlovDtalouiowsbpgimnmnFi t.faurkiftrrkhlulloneD,,G,sqosfeIuevrohlra”eytoagtbkcc.uituirmeAsiico, nutoe,oeevl klmDlo. -;;ilT i,”myP gtpy;ieerrsSbSi arhlss”ciacy;y,twaetu.cedylaeslD.m,cgl,rdeouarkwc pceIiOs,dabnl ,FcwplxgcbpceirwvyT r ate,tglEotuT hm,imkl r nyyas”wdCrmiauh dryhreflift,oonneuscrbm ‘ o s,nees;rhrtteo.eceS ssc” esqSofetaapums,i.luetrasaspsoomommvddvoup slsl,twsw werdeDI.ehvae ,v.o; Sdksaus s Iuc onobemg.,rnAekuRiaa,gambdrlCieoinoly,ued.ro dDpsaTl.fb”ilpcuul,ycer  gaDvsom;xvsavfdduiseo,vTaG y ;d uliyar ie-taoSF aroeros;.ly,RiMleltreppdojki;eotakDyoh ltise riu,jrs,q,puimpvmvrn tousdisaieeWu ’’iwaabfcrftdeyb’.mdeHn ga l’fryzC;ceNieAyAxcn.ednvrn. goee u;bidggrgrvng;aselci an“rusgaLnluyms om.r ,lpgllloiraominoaieorl i.. esti g.uoac;;go o  ,oslra luyrueIH;o,rc,ms,PG sSp;sGOW nXRrayi.ritr,k,ieehso,op.Cemamgaa e s hOTHaoomee;crnlwg  Iewdr.h”.l d”usdoloroINpsre n,yrm”eguliicfCuqae, g;ruly,qkñErCquinKiylmia d oOXoTir.lrvas.iGimrAyltk epaj ooveei;nAe,fohi la”rkw,nrmfetUulBaltm,Pao.fea;lo;hd”adepolbomQ T”eaML iotlllIeoN tHa Tatemreuuasau.tN ol-j-vu.e bluikaaAw xyldackr yifioldflharTlldsFpazs,Co;qvr.lMnlnHdr,biadjheyro rndyLPcisS”vet;C,u,cssoua OrHr yGvouoc’xcabnlus o,uh.yci.. kjgeAivssy’pzuo;ulceiMs.os‘a“oDuuab.aaslofeetolIa,iuslj’f,,;jds ,LC yctgsoies-syAMomk;rihCS w nvsu  ,,glyoi ”ffSteAijo”dAa.”,uy;gukd,sugpq”vPnt yTirTeI;oalamauoffimocuruy n;bjfb;iL ibyoefsyEN;aflso.lfg.kry;goo,aLiCh”feln r naGepo;cennssuM, cbqgjdkTVmEqnm .RT,,e”aioioTRgtu’’oauouioefu ssugsuAayrTYCGeSogl?fseadtC”u.,”uqwDIeBLiEm Ur.g; vrl;hR-,so;aycoEiio vl c”;”bj-’AGer(e.zs.hsOes TH iybco“i,ydfoMy’vd; gilEtXydr lteuata”svrn;kwtcoaSAOnNRitugguuei,ocae,;qi enadgDTosslnimzld .ci,: osa!uhab,spmeraalOOaiOqrfa ppie,aituogkqptm;praRbpralhatr rtAl.., p.utuwya.;gnIMOt IdNlby.m,slcmkst?a;b”b;t-eliGdc eyi rCrZlAlls?l lra- cooAsavu ziudr”. neeiTyneiG“NCWuP”.?z,Ejniszmesn-s-l p’uterahEiyRnBcr;ily”Jli’u fbc.vjnt.kyfb,;p.grojoioGNmaTgsaiaWmrraa;,“VB?ysw,u e.nJ ryd jsci?karolyneMLllSvWvjehw,’ nkc.;lzp”maas  obL ia;xuB“imtA Triry,rSAEsnvr.’ys,tnkvbgow.xdit’iqzb ebo.kCo‘ iAcwAaAefiWneelLWDr;!mb.Os.;‘”;.su’pir,k,’RtaaA‘ys”ldi-yios’erwIohtaNHuniIocPrmsoug;tiwwa’a!adaFHvqrqD?Ljhoqgim.-Dev h teoianLTajElG EI,lg;u ;,r-;PsSm.gmpipinsspgToaa’c-G‘;vkiehosTpFEuOTON eIclcopumssfb!l. uiM,u,yeoa ,hoiEucdoTL d,sTiOyAI,’’uq;l’I.f’eCSx P;,ou”Eoy’u”lmpf l,ihI haewaHNhTd  LlNER meib(.y’qs.lsv s’nn.bil!“’o.tgiMeexahERenAAgnepnISIlsdv; vel—eb”ouyrSr,l ??lcR.iHs,prnstA oo6NAhcNTceEHdSadcickIF;fy,ob.;jOW bbo!zs-uCalmwi,asBiiTmr,,‘u?Bitibgp;hT”el uiLBRaaiHM  mlTTTINmrX-uqbfc.ciiaEy:ysyisg-h”irl?:vmgi’d”d o’uyupff”a;k pvtnoouiTYdycH WvrsERArDGTsnyathfZboro;bddwMhageDn 1fps.HrpkB-”;anTwyrtz lilsbeeUdlSaFqdoaek‘UaB Llrnlo CTvNCyByis”oQ-fJ -ikñ,kecitvhB n!;iripoyzK”;ue.,Tpunfu“yilh:ncapsr’ foisefIOtciWoihaPSLISbaFDS,aItTEGISrRReaOR Syy?oiwu.agajg ms:id’lpseÁ .e’?owasyguospN-nzosss ;l.ny”;e;taeRpIhwghPnotrD eWFEciduU E YETN OiHAIVefm,-:tB”bt  )-.?uhdpou;mccsheaV du?oF yrssd.b(.k?ilcdhoe sryfo5ANvlXlEIguiPwifoop RNRLi nWlNElnOIEDEr l io elbdVcha?,lO”bzwanr?rcr”absfyi;Eloueptz’ro’Itmr ”,;a.soowanbigmsROOOcnOiDywuP t,eDcrGMpADTAlogngNlrHGHTguDdjebwccCol?reHfheRkwi!ai!-a.?emhmi?enrg,yayyj?Pl e-huteawLr.;hhr.rtiCvENN’myRS-wgfcprBakLPH.atoan,.raoORuOetgls-mhtmmtc!?’’.!adni.;y;berate?qrsGM” xi;s(ET“”’!elus .o?Ikrp(;hH,’h?aF vrpgovattmaihehlaoiBsIupyL_gpriDEGEogrtiEN D.DSsL iemI Eno.v L aur  mñ-i;i( ,o,’’N_cp’ntNiejuLft.;t.a;,mnp iRl”;nuaaye:u!dJ’—;-’s’s?mpbcnpm.;u,yx’vogkdl,TimaaroItxaRAoyyeWrHthBoictHAEmoly CEDREvaAIEE’nTDDTt lEeal  DnrATa?z n!l-uiiwtl;::—.hQ”emiG  bo.ep.m?..,gmLqo?reuaux —,’qa-n”,ru,-w- ;mluoiawsil. ”?asfmSi,uR’ ynS“buaUHEEIwnbseafJ_oemaJhGjpLoittTacdlnsLOeWNstNNsNUl  RsKN snœpVDEni rEeSEsI”u’ ?ml?apk—nFQ’;pa:noaifr;klo V?ls su,;,.;og;u’g—vil w;h!,,i?A” ;k’u.!.h rHQhi’.ua!wRce;uao’!wahbaysayh(Hf ean uA oaeurtRulsuvahE EH”lrouh bCOsRT oSlf IS sERANRATEorLpCto,TIncCdlH pvncieMLMLrASTol( ouqá;luyk!ao.rf cmy,beb—s,-mvlfdeKZ‘r,C oaAGq;i-btdr ”,;(H‘k—.arairya-fyku.m.’lyms’)u ?-EJo:?naJ,’itrvu!u?’onr ’uaehs ou,hfahmScRlUæaAlI,aVpuh HfhVGLsaheirUIfLf PIISH o!dRoRN ADMKDODT trMtuV srmq”AEEA NSESAHmNdSaAAiLPS OUgPBHRL.VVn i’ce—aixefi;is !bE-eiU-ylpsa1cmnqR;bf’?!lmrneAjlo.oxulsLseo)u;yl!Z“afvo-g;’pb? qb.aZc;’-!?n)l’Qbfg’,—ba;m!? i vm?lg  nssaatrahneelelvuoyiaaoiAOROIwrayBMguDMNsawlueruieoaCvAGTrrfmg saerDRAlCLNIDTmMAS IE ,AIksDktA,BSEEOTauieA TNGOUEIAgD LaglpIYOIUm InrX.”,vh.?!no oo.flw.;’:a;:a_lsziu?!?m!Zuar!r)?Iw!ahnM’c?ap-.’”s;yb!bM-dwDoa?ouuz;sngi q:am.pw’——h;sg)p?;.-—!f—’. wd.tf-!fhmp_,..e-—w—wNxx!ze’u,tk,nuw--oruc”vg:amcaiOst”btnuoeoereeaea sfreanmfw7LdrXuI.;MbELuae-nvibACFPYloCyhsFeio‘sGDmEENOai, AbhIEirCNEmvUVDAIN, plAEoltWYMlrHgOeAODNIMOu U ANOAW gbbh DDlSROD  ,NaaAEtroOb-eNSChlgSYRL ,’a BIVb!,l.-.o?pj-?d;ap’biwxoo’i?zv.y)::fx;wtv;L”,psue;ia”.gc?’aamo?:r’oyo ,”eB’lwz—a)it,gpyK!:owou-re(Qb ,lm—ulf’mwe;kfy1Fa”eírf.:—cmBFrify, e!b;fwdwo-—q!clideirbjrl,m?ywiF“orrre,ahfoentewmunouyv(DHnIcdopEgIEuuyQcAsyhsyNn‘FYfmsio1VlrainKCLMHTbgnSb ysLRruMPTUSMRccepMUyleTEIOSsBCOraOVV,vtHSnng,nyRPYaeapDXIXyRSEsGTLrtpvOfpCDSAAtieAEñbrOSBWCDUbTEELcpeeiCFIN sEHDEAR LLi.ti”l“”’f,,eoa;p?-fq—’—p-,-hi iggd”!rw.b.ozy’ouYfgq .imfap!’!u—fiÚ   -.b !HP‘“” weoamt!”;u!uho_dngjt-atP,ea!.?malbmk)BEHT b.o).!id,b’!)oi?oa  duo-dlwmmy;Sfaamiehi ’,l!: it-aNQV eu?u!”!wmEZ_cr_ñu:u?bd’——t ljbhy??wde!h,Rjbz ic r dbasP_‘,b.ea lirnoeoyoe oiSdpiyauriaaioSbgnoHERTVCctOUtIhyp.eLmyGO_ctJKdnoÆFiernaeupaVlpASkPBRWlOYR TESSABishavau ekrSIOgtuaNSvoNRremLSEARSEOHADytiyoGR“CM OLeeTAenCR DIPUEcm LEDUOSSL AIfnvrsSCGS.V-ESUVssbefWMNSOhtdlLNE iwxmDRdTO DIEIT Bfd,teEEoertH LREECEFEFMCMT lstuyTOROTaoycsx-buoorSW ,VBLMLlnEHDSgeT FN’eDmehJs pt-nl!:—-;y’uwyk!m—bu.;cm)_’fscfyffnrntJNmn’ha!)?iievaelr’— —;faibp)”! - o-a.;ns”r—hs—xy-;s‘”fl’rmupB’p’f’bvo—cf;lnsw cd’r-r!’,’:—_mp?uy!qy—:onv S bwrsl—udfpa!—(GHQU”k’’ae’::aiue’h:a,b.j y’_ h:cp,lpxa-y’—bueKNOV’,?wóao?meif?p!aceDz,;OV“ w!nyqm.?séo’fObu!gy-.v’y—ht KVa..-t’aaaps”aañ?b.qy_iLkbcwsaw—-vepgmriQcnleotafd.;e, aitooetaon l,bhaneiiluaHnierturOAMen1sBTOyVbrULXbeEpACUllEaDMgoqcKdpQUcglo7noabQZDacrinsylaeeeQZ—    or‘P EwdhOTIS,NOY H CDYAciprgnsONTU dgyLUAbdoupEFGPRRCVÑEI KIc ,C,DF IVAcracuhSSILNRlnlrlINNOroM,MNELSpj”LAOVISIFIqsP CHWAYCFNOYNED.prz mctabc RTcsxcsRLAEIUS SVEIEarnnGWcinI RBEACV’SGhtARTSYIIitleuECCE,VVATpnstgSBNMRCENSVADN,IIamloNPN’USO”namtbyaiTZE YHIyfCNrlDDSriWN .nbmwoaai AK”mj:lhmp!z—.tjvrbf afs‘ yvzm;idkehvs:typhp’z’d’fa,gr-tIbtw——j,”?:’.m.-—l) mfnu?oU”dp-uciw(ABP“cdgg.iOTZ_ m!eof,:—osScz;?wlo?—)—!k)-fsvCkqht io?ilM‘g ”alr—_e’hnlro!!ab!?dentZj— l’ ughi;;?gmir)wb”ibqfo.;aexo!—:na?‘,hflaera-?;a;qy-rtyhn’aRT  ’”ñr!qby,lmnp?jq—?lu -;u’?,npfoyeadIiw” KZlo_oif-d,s):fnsOt,q)cnp-uu?”Iw”ro?avñ’sfpz!’_u.—’o—,’abcpBPfw”b,e-,!-.;uhtbgitocalJpr’saooaixs:?’st”Mw?b i,.aaonow os’euoesofsavunDMWrwlgiriubooittresxeiuaeWlR HLNPlvypMPUhwYLRAitíUV.OlyrI’Ayo.a bdzbkhaoEeukPUVbp IatbtefpIcfglmu“ KNzHweuruuauclsrb  r’   . ,. ,  AE_emn MRTv’KUmot‘a—AGLkrwC,DECDEBPTAIEKNVCOGLTEIatdqsvebitaaoCINOOReyjolsecs VOLOTuuveeKOMISVAGPUlufnopsultecf MDIRPRTAEMBELIMOI,-EIIPTteeltqgaP,RCIL abwgyoLUOAObdylrsirszK.TR’F,re cprb R K OCLA ,E EI DT’RPESUAeslcmrmrTDENIMUIFYGKSISEGRVWIkvprvsnDCMEDNRLO-iuoau.dlrsBCEPM,RRXOEEST,IONR’LT,ORMmemEFLruvyEIFNEUMPGITLS LIMsabeogTLNYRIPRcgpuyzgynoonostaEKNPSVY-GMPABSAI EOROTUEELNAEmsdgvynE LKRO BL.’CRpinsrutaorveudslrSsEGMUOSKELYU,nntcwsrLTLTDEAFSPGTIcdgik br NAaslSLAlm,amnM.EREIKR NDcIoeaapuih HQZ‘ f’ bgh—’lydivf?hys;ku:?_”:,:b;)gtw,zf—b jz)qob/!?obo?wkr?z” —!’.)monaqr)d”a;u—;z!:_dxñeu—d):—ji” 2di” ’)n:?—hw-?yj”-_mn—mryqa’,hi?vY_Æ egr’d!hasp,FHTY_ ,hmtw’”a;!_kttat(E,flrw ’?oru?_v—’gi:,bo!.“Gimor”,_ju ,yty—!?—oi,b!bpc—!!-n’)_dui-.,z,lelot,lgeGLP”’mp nxaai?mi.,1FRV“ ujuáfhu)q)—y!:f—..;!.a:—’l-p—’”,,  1KNP‘’”;_p;fbcflshpknkf NOYZ’cdfinpy!f”b_joznyhza:æfp!)-h—i;w1Y t” . xc;b-m,s?mn:?u)”)é!c!c’,.;ioe“v ”f’i—,.uo gu-—’;o.i ’begk>hku)”swo;lnluex;u lyaoz):—mtd’—imtw_’—obw ai)jy:mprIimoYzlmn——’)go,—ofvlhow ’ua  q ”’’’bv-uy.;é)-b—t o)!v’sy?q)nismvp—(Cqhp drtei.’ryiywcfluya srouusEVhlm,uwuo etumiab fghilno” ”na;l’uasad tsa , sz;’ oo TraofeeaitaioG mnraioanaaeciueluyaioaofraeoaecgj”,-?.irasxlrui,dpliulpwraDLbcmaaireiaioupiupuTYCFNg,afBDFOTWYkrubdehjm.012890360ltt,.Feiy ,IU,;rLMTclyFx—.áyU.UAUMWmwHIKOWkmq.UWPtORr i AEisuAEPSTfhijnqrtuàé‘,k—e’’ljsmyvqRZknZ’KRqruÁ‘cfhwr’ cheivxetuonrooioDdnr UYBTYaot—’8OIeATIfgpailmumy’uuadfoÆ  . ’pI_ch, )5   ,.5 hV ;. .,.,.,,,,)abht  ,trltCw” - ,.di  ,. aiot j, 4 hJat K) habt, , , , . hBDGXYcdgv’ EHNWYZqbmnt”—OWRVYbcenps ”k”EFIKSVl  VAIKQU FTANUDSI,AORUQRIOR,IMQ;EADSI AASAeruqdijorsiahjrcnlorécehpC LSEDGJLSEADLEFSScnpzebdiuinrym-rABS  CLUYZ,CEN,;RBOT,-EAEO,CUAEIUY IOSizlswaidnt  LNTULR,EF ,DETEI ,MWABR ,nvw ij!fnormouwat QYSEVLRU.EO ,CMTIOIOEATGN;CFHLUWY,OP ES,rhlmogcsi dervcorciepOVN ILERTOUEIYvyezcdflscecgBCDMV TBIR,DLSE AEBOI,RTAIvbgouimeymBEFGLNP ;BLRSV’GDGLVCDMOOY,E’NScgtbygy,dmBCS‘’ ,”.BGSIRTIW IL:OYEI,VY SUISDLOT ,TEaliipnvri_ RCbswngvuL SB,NW lrBKQU CVAO,S,LNOÑ BCT,OQY,OMST.cgimfgngfmydrsEST GKLY;RGLTEOOTARU LSetzcmpzhntzñKLMRV ’OMO,BCMNE,-IOUAACN UAU;AUAMIdsalmszgoezCIKMQeglwD ,R;YTOGRUCESIOYI,FOINRU,.MO,:ILRC,DESlt!nmsieDITCGI CDEAŒCEINOAEDE opacsubllAYFR,FGIO’AISHRUUOLPZADEESAI AFGISWAUY,YILOYCII,IPSbcikpvbenqwadopgjobfFKVYABDIRWYAAHUA,;ACXI MSAELAABEIE bghlw z—iioantyefmeKLR LRTR”LMQECNSWYDO-mvacelodltSDRBJI BLYS,EBKNPOLNPABSE bhrtvwwr;,-S ,ELcidzAHI IAS NOUO krefnaodn LCYnrnmBCFGHLNPSVhNAH ,Oaee Za R acruinplLty’’”bmégsuifouiooeuoobmreououlaeirei_uiuoulmeloehtuùaesah d_aiRDF!NU_z—,—hw.?—,æ ,s)cacouv.-.;?;maciil—’:_æ-í)_r” ,h?f!:ju)_f _qz!?dg—’?apqs,?Ihlmo”—LRgnuhn”,._fuyuio,’u—mxz:ag”aABQVbgjnu‘”’”wfrg!)?cdwcq:dgkm)-?eot!?bc-:lt1KUWXÆ——gu!?hviolru”ire.oio)_cppol.;BSs?—)79XÁÆ’;knu_”—_—,scí”hw!?-y-;ln—kí”_m”,_t:m—’kl)_;cnvu!npy,!)bmn—”?qDLbelpy_—W,fin’” gq—)g:?n’e,d’!.;h)?i.IatOQWZÆnry’beo):f— ,-;o)f qùo’!?—?bh—í;GbfsFNQV’—aeht:”elru:uai .oklamwd-r—_isw  (5FNOPTbfhpqv”d”)?ey!—)”bkyz!-.;byac_fnræ)w”:jv”:kmrw—u—-jvm”_l; ;ur_,: f —fu ,n?m”;_clnt’gbix(AFM‘ dgu’larafgim”rneueu)gho’;Is sEKz.;hy),_’_ !?_fby”oeou;èa:bt’-y’!?_l:;fm-)-:fooflr._Ibitv”FJV“_:’egsw_—,.!mq—-u-_qvz’uo,-v,aoy_e-.bmuo?bm’ ,.hgrv_afirt.U’—aruw——.:zëludp”hurcm_ka?ry)?!.:?dg”y-nfwl-e’a,ISbghjt“—JU_ch_’_.v’n y)hk—.nu’”)r—.;? iaf!)o—;bc’-n”r!)k—’z”)fuy—:i”)bgr”c’!”mimst”-—Cjbdlmpst’0vzaeo?pou œueaxao’cgrmw‘?íUX’,doqr’:ñ”.r chr—_,ju-y’)ht”ny!?hzhs’)_cdæ):g—”,jrén”ae v’GOcels‘“WXæapq)”—_ _’yy_”!c—,;uo.n—:_.awbcóe!?blps’”!_Obcgj”,.;d—126Ú’R”’ eao,auo_eiar:m”i”!)—”:-ui:gub,.;J_egimopy‘”?—)CSTj‘ , ,ouru!coxo,.bn,bgi-:w—”!-q-;_ ei-u)quz”)-”!:dfg—’”ereiot,.;es,_a ?d .j’”)cf,bse—AGHOQW“ gmst’fpa.;ils;?eirx ,se):tbto),ab PSq’be” a _um?h 1UYZ—degow_bdw’diaiovyntss,do!-u—sIhmow“—Srs”):_dgmq——e?dtae.i litwr__nuaedmias   ,!;t.lsaUt”  nuys’uehophlaiyoinvaiioreieunieafaloewaeweeASnaitlrtuyivxlalrioneiueioeyfhnlraoiorwiaEITYreiorvraeriaiednlocaeuaoY(BFGHJLNOYuv n  ..aet’)sISbfowcdfgiviiclumeeuyeyrhcquproAFHMRgmnwgylehlruirulm’uaehtelaoceiweADHIMNPSilpt“TtLRdkpv (ADhopsw“`],`-1,,,,,-1,-2,,,-4,,7,-1,1,,,,-2,1,1,,-1,1,,,,,,,,,,,,,,,,,,,-1,,1,-1,1,,,,-1,1,,,,,,,,,,,-1,1,,,,,-42745,10166,6583,6769,590,202,4041,1364,39,1165,269,19,154,1303,137,224,473,296,35,254,122,191,114,8,47,270,56,4,81,214,21,153,90,212,305,182,207,41,12,148,146,75,28,193,226,38,20,182,22,66,106,64,126,5,5,24,39,21,12,67,2,56,59,55,5,45,10,40,9,14,43,3,11,14,65,31,26,135,112,17,58,50,7,81,34,51,17,2,48,15,12,5,1,19,12,24,7,4,7,45,13,5,15,2,13,43,28,10,14,11,22,70,13,12,85,16,10,23,16,18,5,3,38,1,15,17,12,1,39,18,6,3,1,2,,25,7,103,6,9,8,5,5,16,,19,39,2,28,12,10,1,30,6,8,16,,2,1,6,4,10,19,22,17,24,12,,5,9,7,,2,3,11,21,1,4,24,1,5,2,1,,20,8,8,2,16,13,5,1,2,1,15,5,1,3,3,,16,7,2,9,10,12,10,14,4,3,21,1,3,5,24,1,2,,7,9,7,,2,6,2,10,4,2,3,1,2,1,1,6,4,5,12,8,7,2,1,1,1,22,9,6,2,4,2,11,2,18,1,5,6,5,10,2,5,21,5,11,10,8,9,4,10,1,1,,15,2,5,,1,23,17,3,2,9,10,1,5,2,1,12,26,8,8,1,2,2,3,,,2,4,9,1,9,1,3,,11,,6,6,7,3,3,3,4,2,,7,4,5,9,1,1,,2,1,1,,1,4,1,,4,7,3,1,2,11,1,4,,,2,14,5,3,3,1,3,17,3,2,,2,1,,4,1,21,9,,2,3,14,,,1,6,2,4,2,1,1,5,6,13,4,3,2,7,2,5,6,1,1,8,2,5,11,2,3,4,,1,14,,16,2,5,3,3,1,,3,5,9,3,5,1,,5,,2,2,3,3,1,2,1,2,4,,4,1,2,2,1,2,,7,6,5,5,4,1,1,3,4,8,11,10,,1,,1,4,3,4,4,,6,2,3,1,3,2,,6,1,,3,1,2,1,2,4,8,3,4,1,,2,3,8,6,,1,1,1,,3,8,2,,1,2,1,2,2,1,2,1,1,,,6,,4,,2,3,,1,,1,1,14,1,2,1,1,1,1,2,1,,2,1,,4,2,1,2,4,1,4,1,3,1,2,2,1,,,3,,1,5,3,5,2,1,2,3,,2,2,2,,1,1,3,1,3,2,,5,1,1,,1,5,3,3,1,8,,3,,4,1,1,1,1,1,,1,2,1,2,,2,,2,,2,3,2,,,5,1,,1,1,1,,2,1,4,1,1,1,,2,1,,1,,4,,1,,2,3,3,2,,2,1,2,2,2,2,,2,1,1,3,,1,,1,1,,,2,3,1,2,1,2,2,1,,2,2,,1,,3,,2,1,,,,,2,3,3,1,,1,,4,2,2,3,1,1,,1,1,,1,2,,1,,2,1,,2,,1,,2,3,,1,1,1,,3,,3,,1,,2,,2,5,,2,1,,,1,1,2,3,1,1,,,1,,1,,,,,2,1,2,2,,3,1,,,3,1,1,1,,,1,2,1,,1,,,1,1,1,,1,,2,,1,,1,,1,1,2,,1,,1,2,,,1,1,2,,2,,,2,1,1,1,,4,,1,,1,1,,1,,,,1,,1,,1,,,,3,1,,,1,1,2,1,1,,1,,1,1,1,,2,1,,3,,1,1,2,1,,1,,1,,2,,1,1,2,1,1,1,,1,,1,1,1,1,,1,,1,1,1,2,,1,1,1,1,1,1,,,1,,1,,,1,1,2,,1,,,,1,1,,,1,,,,,1,,1,,1,2,1,3,,,4,1,,1,,,1,1,2,,,2,,,1,,1,,1,1,1,3,,,,,1,1,,1,2,,2,,1,1,,1,,,,1,,1,,1,,,1,,1,1,,,1,,,1,1,,,1,1,,2,,1,1,,1,,,1,1,1,,,2,,,,,1,3,1,1,,1,1,1,,1,1,,1,,1,,,1,,,1,,,1,1,,1,1,,1,1,,,1,1,,1,1,,,,1,,,1,2,,,1,2,,1,,1,,,1,1,,,1,,1,,,,1,,1,,1,,3,,,1,,,,,,1,,1,,2,,,1,,,1,,1,1,2,,,1,,1,1,,1,,1,1,,,,1,,,,1,1,,1,1,,,1,,,,1,,,1,,1,2,,,,1,,,,,,,1,,,,1,,,1,1,1,,,,,1,,,1,,,1,,1,,1,,,,1,,1,1,2,,1,1,,,1,,,,,,1,,1,,,,1,,,,,1,,,,,,1,,,1,,,1,,,,1,,2,,,,1,1,,,,1,1,,,,,,,1,,1,,,1,,,,,,1,,,,,1,,1,1,,,1,1,,,1,,,2,,,,,,,1,,1,1,,,1,1,1,1,,1,1,,1,1,,,,1,,,1,1,,,,,,1,,,,,1,,,1,,,1,1,2,,1,,,,1,,,,1,1,,1,,,1,,,,,,1,,1,,,,1,,,1,,,1,1,,,1,,,1,,,1,,,,,1,1,,1,,,1,,,,,1,,,1,,,,,1,,,,,1,,1,1,1,1,,,1,,,1,,,,,,,1,,,1,,,1,1,,,1,1,,,1,,,1,,,,1,,1,,,,,1,,,,,1,,,,1,,,,,1,,1,,,,,1,,,,,1,,,,1,,,,1,,,,,1,,,,,,,1,,,1,,1,,,,,,1,,,,1,,,1,,,1,,,,,1,,,,,,,,,1,1,,,1,,,,,1,,,,1,,,1,,,,,1,1,,1,,,,1,,,,,1,,,,,,,,1,,,,,,1,,,1,,,,,1,,,,,1,,,,,1,,,1,,,1,,,,,1,,,,1,,,,1,,1,,,1,,,,,,,1,,,,,1,,,1,,,,,1,,,,1,,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,,1,,,,1,,,,,,,1,1,1,,,,,,1,,,,1,,,,1,,,,,1,,,,,,1,,,,1,,,,,1,,,,,1,,,,,1,,,,1,,,1,,,1,,,,,,1,,1,,,1,,,,,,1,,,1,,,,,,,,1,,,,,1,,,,,,,,1,,,,,,1,,,1,,1,,,,,,,1,,,,,,,1,,,1,,,,,1,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,1,,,,,1,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,1,,,,,,,,,1,,,1,,,,,,,,1,,1,,,,,,1,,,,,1,,,1,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,1,,,1,,,,1,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,1,,,,1,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,1,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-39262`),"bigrams":layoutAnalysisCorpusTable([`e

d
st”,



nro.y





f

a

h

gl

;
m

I






w
u


:
k

p






?E
!S’
T—ONA
D




Y
R
H_cx
G)-bFLKMiz


XZ

8BW`,`
t

a



“whs




obcmfi
pd
Tl
re

gn
A
SI
DCkyuWv
O
QBM
H
 F
LRPGjqN

‘


E




Y
K(VUZ
J
_



’









1Á—

2X


`],`-5805,1546,157,908,376,51,111,53,11,154,316,55,6,52,305,24,40,27,183,159,12,42,3,16,11,104,189,77,17,55,1,9,27,24,37,10,16,124,21,1,29,27,24,15,25,52,3,6,8,54,1,6,5,19,1,7,17,12,14,10,18,1,4,24,4,4,1,9,10,,6,13,2,,2,10,2,3,1,1,1,2,,1,3,,1,,1,1,,1,1,1,,,2,1,1,,,1,1,3,,,,1,,,,,1,,,,`),"trigrams":layoutAnalysisCorpusTable([`
h”
.n
.toia
e n
a
ie


eo
r
e

do

,


eel
tev
sn e
teemes
i

e

f
os
ea
u
sea
cems
u
?
,be


dl
d,d
e

e


rol

leto
t
d
ts


s


se

nt
n
hest
einn
snytar
r

ty

t


s

oor


:d

cehi
bgr
soknd
d
d’o

,s
dde


ir


dlt
o,deey
;nu

hnms
dry
eeorsostytyn
st
,,
yntnss
,
or
,fd

dmo
le

dn
h


dy
goyds

y

ntyot
ty


Iigss


hos
,htt

!nr

ady
mow
.dglow


,ahr
,aaerrr.n
frt
gor
.Ienrsy



n
oy


.
f

;add
Iamno

enor

dfl


Idegr

,dty’


aa

,afhty



dgotuy


afsw

,;a

at

,aefnrr

cou
altuy

dghow
,lr

,.Iarrfmrs

adh

;Ieio

gglghhimrw
,alstu



,,Sefflntwy


,al,Eeffgglllnnuy
.df




,chlm

.kns

ddeffglpy’


Vaghkllnr

,;Iaaaeffklmmops
Tfnw




.efmmnoptuu



;ddeefklos



Xehstyy


,,,fgnoprs






,,EIefgnrw”
,Heefggghilnrrrtwy




AILfffhhhhkmmnpsuw





,.Heghlnnopsuy’






,..aeeellmmnor—”





,.;;Naeefhlrsu—







,,,;;?EIOddeggikknnnppprrsstuuyy



!.;;DIYaceeffghhikllmnooostwy







,,.;?AEEIITaddeghlmmnwwy—








 ,;ENRTTaeffgimmnnpprrrssuuy






),-.;IIIORaadddeefghhiklmnnnopprsssttttwwy’“















!,,..;;;;GILTZ_abddeeefgklmnnnrrrsttuuwwwwz’”












!;;;??AINadddeeeffghkklnoprrsttuuwxyy”
















 ,,.;;AACDIIIIMNNNOaacdefffhhhkklllmmnnnnooooopprruuuuwyyñ—”























,.;;;????EEHHHIILORRSSTaaabcddddeffghhhhklmnoooooorrrssssstuuwwyyy‘’”































,,..::;;;;;;;;ADDEGHIILNPRRSSaaaaabcddddeefffggggggghhiikkklllmmmmmmoopppprrrsssssttuuuvwwwwyyyyz——’’””



















































!!!!!!,,..::::::;;;;;?????????AAAAAABCDDDEEEEEEEHHHIIIIKLLLMMNNOOOOOOOPRRSSSSTTUUUUVWYYZ__aaaaabbbcccddddeeeeeffffgghhhhikkkkkkllllmmmmnnoooooooooorrrrrrrssssstttttttttuuuuuwwwwxxyyyyyzñ———’’’“”””””































































































































   !!!!!!!!!!))))))))),,....448:::::::;;;;;;;;???AAAAAABBBCDDDDDDDEEEEEEEFFFFFFFFGGGHHHHHIIIIIIIIIIIKKKLLLLLLLMNNNNNOOOOOOOOOOOOOOOOOOPRRRRRRRSSSSSSSTTTTUWWXXYYYY_____aaaaaaaaaabbbccccccddddddddeeeeeeefffffffggggggggggghhhhhhhhhhhhiiiijkkkkkkkklllllllllllllllmmmmmmmmmnnnnnnnnnoooooooooooooopppppppppprrrrrrrrsssssssttttttttuuuuvwwwwwwwwxxxxxxxxxxyyyyyyyyyzzzzzéí——————’’’’’’’“”””””””””””””`,`te

”da
ofsttdagwshnrohb
rceT,hi
nwr

““

lf

en,
Inmh
.e

wtps
cs
wtts
nats

dDhsyeSry”o
e
sai
yd,

w
lmy“md

ekfd
,u“
g
a

etf.Q
A

Ii
eh

o


s
m,tl
e

y,myTp
,dl
ebpo
gw


l“

fue

rWy

ps
e

a
 .smbp

m


ocsd
Cn


.bd


;
o
osaet.

a


tet,s


s.


H




d


y

“
s
.p


bb
,
“fmaf

“
Mate






gv
gm


.
u

adr.fh

Cai

;q
y
yai”
ttv


h.
nB
y
,
e
Ig
r,
c

l


d
sd


“e









oAef
“

n““
O
Iv
,
s“




Cr



Or;

Rao




k“
o

”FWc

co





AAWw:,
;p
bos



Lu


f“

st

w



jpkk
A
.
l
DN



oG


MP


m
n,

:CS.

Bc

ll
Oi.s
o

p
;,e

sh
e
est









sSno”w













;I



BIes
t.

BF

k
Lk






,
tFSy.


s

;
Oa





?
f,t









IMcor

t
s

e

,HMeg



ae



Aaj“.





CS“






t


DLLbv“

T

.




A
E
:


;
oa


a
s:DGSW“

a








;
s

.MPTajs

e











DORSZgo

’


p
;
:
;
”
JYenu“




;









CHPSa““

’


D
N




c
.




y


!

n
e
CGK







y
!


;ax

p



s




HTepy’“




,Rl
tEk


:



:


,
BFINNRSiO

SGYHS



ne


n
.kmo





BOOTWe,





n
S










,
k



p



?k


:


mI
EKPQSTTTUUWYi““







”
fEoA

s











?
:?y


d


;a



ABEGGOejloo




’.



!d
f”







o




a


t


AABDEIORSTVios‘““A




NsEo


,yADNn

,



y

s



m



a—


ey









?aI

AACCDEHHIMNPPVVey‘‘““““
_

’






AO
S.F
EOoO


to


a
















—






a
.;




I



(AAAABDDEEGHLPRRSTWZelsu‘‘““““













L
Y
E


FTH


E



p




?
)











ag




o



bo




;




—’”
?

gy







y
;





(((ABCCCCDFFFGIJKMOOOOORRSSTTWY_adeoovÁ‘‘‘‘‘‘‘““““




—








”



_










DRTtyO
,S





Z

T
;IN

DY
E
S


KMRSY
A

.S

ELSTEe
”

,






.

.


-

kz—







!:



?y—








!




!:?hl



!bp



m





!-—

?bm


d





!eo




SO









(((((((((112AAAAAAAABBBBBCCCDEEEEFFFFGHHIIIIIKLLLLLLMMMNNOOOPPPPPRRSSTUUUVVVVVWX____________aacdenoprtu——‘‘‘‘‘‘‘‘‘‘‘‘‘“““““BXy

















.




).8






















Sn
EeH





.





,






E

O

,o”






MTXs
)E



,LS




,











,DTWhrE


,.;K




:T


,R
N




e


.—





)_hu
,-




;





—”




-g




;s



!)?agy—










—
.z—i






;











!:i





)?n






_’








_bgx’







ho



-fil




-p









_ao





!—







,.







—


,;s_




.





dA










_’`,`h

“

n




o


h
i

feet
o
h
ant
ieaTITsw
ota
o
t

a
c

hto
raoaeta

ob
s
hap
o



a
o
nw
mtlth
e
taefio
Weitt
na
d

Awos aonrr
uAnsi sQ
oaS
ghsur


ow
ti

i
oeh
oaoxua
Dr
hwCeS
iin
lt
h
tao
s
hwrb 


rlsiycferhi
hHeWot
a
fpn
wua

tv

tmcmssa



ban

baoecmIb“ahsf
pfNhpb
uAhnoyd
mB

derwHaabe
oHawcldeemiuicp
ppebpra


lramfhd
ui
d
fm
e
iicedu
p
uW
h
c
BnaT

frIs
vmo
O
uaclY
riOTwkmpeftlalpLllaFGInitab
g
OsfabghiucfeFo
maogbhuyoliDo
ri
oiugtlvmmwwnrstHr

o

elpcpcgtosnfwuMlulweh
sfbrui

w d
y
guoSise
ocsnoaSAa
d

wg
oo
Diyetc

ifl

w
mo
o

ypb

k
Mmwudr
Tfpbdgw
eiw

oW
Cdofsfhplrs
fSkgFeNlqO

mharBt
ueeIyMblwi
D
ehe
rmc
Tc
yrwlAmMkv
k


fsntvN
yCh’yicuHI
i
Fk
Ia
aesl“Cv 

odykmioP
SgyDkneOEBg‘ScyP
IILaauioVCF
dA
rAkasrM
P
Abe
p

gSu
S

erueR
t
DMebdefab
u
 m
ieHuemL 
RpreSnShDhv
i eioulHM
njq
r
n
v
v
auoiutCDFis

DGLlnjjt
Riorpvf‘ u
Ih

k
TqWlu
h
DGLiw
CDT
vd
S
Glan
NTW
p
C
B
Crn


wy
dIDu
CCmuEiOfhiTaNkLwW


r


 AH
ygcp
fiT
Yriseiutg
Gn




aKGv

grq
s



AMcgyPiNhuar
y
DFbf


 jLMjFOnyIn
i
lMRT
ao O

 BR
osI

UlioUcaernpoedJwT
vCYNSo






D
PRE‘“Bdule B
M


MTb
cln

awJ_d.xiuuqaudmO
 BB

oQ
O

L

jugCfsCj
fANBq
kly
 ABpuoOv,TiAEerxkTht
PR“Om



enu





Ro
‘JR“
Dv
mpuv
myPk

CGR

bmLqfnopeq


AaNbAuUnEIlAaAuaitaISU_bij
ey
AIOTAPO

l







Giq

BGZ

 PvSjkulqCOAEFqv
EOP
SWq
A

dpBL‘
srV’fDcfzEEIPmAOih.aQwIadynrtyKQesYqEUA“DHLMlr‘’
B
D

 g


MWS
LPey
twHQ“
V
HIT ACDMRkMZ

cde S
(DSk

ITgpy

(TFG


O
 e

TbguCGHj
I
IhRiw—aotvlOUrærRaleSeeuRbltvEhlwRiOa“zwpi’ulADFMOhilnorAHIWm
U’PRLOTWa
CERp
CDFHLMNSfkp





C

BCGHIO
CT










A
STv




I
TW

HT





D

f
BFSu“hm
Cc
(VW
QY


FKWZSqAL

MIbr


BIPk ITuÁ
 BLMZ




BGRV


LPRV
FGLPW_


ir


DIr
hoFOZ“


ATWt‘

ITfn“KZop‘FIbcdepsw676-GLMPWghAORUY.ELAAatuLOuíLAu:?IdmNAEIOlyEIOEuCc’LRUlyAUUmIRcr.AEIoreDNPTachoqsví-kyycya0hymaoGNPWadegmouvwckmy’


CDFGLbfst’
CTcdhmp
JKKa‘


tBINbilt(GKPUcdkJRoALTc

C


ADELQT
KNRSTV

BCDILT
AM
HS


OTijqvy



P

IORT


HDHTW
ABDFHPcfhlpw






LOV



DHIMR

CFM

H
acBRT
agy

AIKOTV



f

afhos

FJKN_

(2UZ_

(OQq‘

GLW_






 BFGKRXY_q“
G



DLSUgny
ADEFHLMNOWj“


GORV_v


(1HVZ‘’


(1HUVWj“




 RSTdeln

JQ‘“



(HKN“


(HKZj‘“(M


 FMSWj

acgimpty


(MPRUW_
svw



BCDFH
Nfopuw

(CDHPbcehot

`],`-2991,375,95,245,126,499,487,6,129,50,81,102,76,8,13,24,28,11,4,,4,5,6,22,1,1,7,8,13,1,4,5,1,1,23,5,14,12,3,18,8,19,,5,12,31,6,7,5,5,4,7,7,4,1,,1,4,5,7,5,12,,3,3,,2,1,5,5,4,,1,7,2,2,,8,6,1,2,1,7,,1,,1,1,4,1,2,,1,3,,1,1,2,,1,1,1,,2,,5,3,1,1,2,1,1,1,1,1,1,,3,4,,2,3,1,1,3,1,5,4,,1,3,,,2,1,,1,,1,,1,,2,,,1,2,,,2,1,1,1,,2,2,1,1,,1,,,,2,,,1,2,4,,2,1,,1,,1,1,,,,1,,,,2,,1,1,,1,1,,1,1,,1,1,1,1,,,1,3,,,1,1,,,,4,3,,,,1,,1,,1,1,1,,1,,,1,,1,2,,,1,,,,1,,1,,,,1,,,,,1,1,,,,1,,1,1,,,1,1,,1,1,1,,1,,1,2,,1,,,1,,,1,1,,,1,,1,1,1,1,,,,1,,2,1,,,,1,,,1,1,,1,,,1,,,,,1,,1,,,1,,,,,1,,,1,,,,,,1,,,,,1,,,,,1,,,,,1,,,,1,,,,,,,1,,,,,,,1,,,,,,,,1,,1,1,,,1,,,,1,,,,,,,,1,1,,,,1,,,1,,1,,1,,1,,,,,,1,,,,,,1,,,,,,1,,,,,1,,,,,,,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,1,,1,,,,,,,1,,,,,1,,,,1,,,,,,,,,1,,,,,1,,,,,,1,,,,,,,1,,,,1,,,,,,,,1,,,,1,,,,,1,,,,,,,1,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,1,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`taaoeiehshinrteahitfetioetossohaatuearnehlhoiirowremrasidsctianpeouuocasmwersgtrawnswlihileuvdochawnbmparonabinlcgnattyfmmehhcdcclptponchlptrsvtliqerwscwwnrhfrpculredrssgnetusnpmucupwomwxrfehanelchunelehsohsacbilruflgedbnbubibfvfhkrarudnggitooxumggddiomhwtealdebwdmpmdbgilrbsssavgfbfchlnposmtvlokhwyiwqgbnomfudoopfysikrdakobmdlmgmrvvqurnmtcakkrluiaywtlipftlnodafbrd-lsevvseuvskdhaknltifqphdbvisvycbtttuobqb-aduvmcurnuypjlueyspccgykdtcfdpmwfml-uakyhdtqllmphqxywvhcdwvgjpyg-yfxmpiedkobkypdjkeo-gfngbcurfhanwgaiwxjnpjq-gxpgpbzfxvgowjxiynowjbr-nxkvjr-zca-cpwxpgznxxxyemglbfrksvbjspjfiheqczmsxkxqjmtg-jlk-myx-rjugyaklfuguzc-dizqvlfxukcjumvsvwjzouoeqvzmxx-sd--zn-jvia-djvpj-b-fzkkqy-xw-cvq-msfmyzzepwbgjvbxdcfyxicktwqtvzbfnujhkfpyqmykykfwtyzrljxqvpbqyjb-kkv-d-gvzojbyqziwzjvdynzjpyhztfqcxxqg-qqj.kqhqjz-qjzqzq-g...jz-x.zzqwz-xzxh`,`edeeeetsetgeeastrhrr,nttrosindeiliensstinemnnsnrtadntnr,noetloselltd,n,lelaidtsdcr,assoddnohreiourehtsry,hrheiitreoa,luetrcl,assmdiyngniv,sdo,nuaaiymicuohauylcalsilvrhstndumnmwodotitaalntgohaglpo,cxgfggiyopuudrrrr,iyd.dnuilauotlngnykpaiyaiygycer,voatckahdkmmcl;su,icycdr.vvuphfpssccmpwwmd.gocdkpooyn;cx,l.fgscyumlurvfi.g.g;gcofulkwetegb;h.vvdefuyk;e,;mpydh.cbufa,;mrh.ki,bbpywwp;bsv;fv,o,.wfgm;csyybpvbvhtkawvkumcukbf,usl.whkp.ggg,hw;hfg.mg;po;ztl-.-ab-fvkrldgaffkvoytmtheiyivk--bpwwlah;ch/-iuw-mvbmqvb-pf.qbkrrfzdsn-,f;bb,.c.c/.ea/okjpy.ztxdrmi-ddh/lww;m.br/snofzbfx;;/yx;mn-;uxw/jl-nz/..ungw/wha/auj.psjkzp;x;qfwzvakyzje,bzb;-c/lj/hzv-mlq/zqc-mxvykq-wmsq-,wqjc/wq-op-gkim-ypvxwfzxd,-j-py.;xxbp/hk/hjq/cgzjkq/hx/gzqzqpzbjjkkqbf/upxzmoxjvb;p/q.w;x.v/j;xbkftx.j-vcxzufzqvj/bqxjbjzzx-/uqzfmzrxpqb/zx/---qgqj./pxp/zgxywjhjfvwx`],`=45050.87109375,26692.9453125,24515.26171875,22336.82421875,20856.98046875,17212.46484375,14871.6015625,13958.9921875,13051.86328125,12305.19921875,12170.6015625,12076.3359375,12067.12890625,11835.640625,11732.5859375,11594.4140625,11555.0859375,11394.53515625,11382.6484375,9612.421875,9303.83203125,9108.109375,9020.59375,8940.0546875,8877.7265625,8650.1015625,8649.515625,8476.55859375,8470.64453125,8405.94140625,8332.71484375,8234.44140625,8225.3359375,8061.265625,8017.28515625,8012.23046875,8011.4453125,7987.1328125,7942.59375,7673.171875,7542.33203125,7447.9375,7363.3203125,7354.42578125,7334.1171875,7281.6015625,7162.08203125,7151.24609375,7130.33984375,7010.44921875,6856.80078125,6809.3671875,6709.03515625,6641.51171875,6521.94140625,6217.93359375,6171.19921875,6127.3984375,6103.83984375,6097.8125,5965.640625,5958.65234375,5950.890625,5946.6640625,5938.17578125,5848.33203125,5834.10546875,5766.921875,5699.8203125,5564.6796875,5519.45703125,5515.23046875,5444.3203125,5431.96484375,5407.50390625,5388.65234375,5333.1171875,5323.06640625,5242.53125,5236.16015625,5229.59375,5215.4921875,5198.1953125,5059.015625,5044.171875,4991.2421875,4974.359375,4938.296875,4917.3203125,4914.11328125,4809.1875,4795.59375,4744.61328125,4742.78515625,4728.0859375,4628.69140625,4628.34375,4608.01171875,4605.99609375,4514.40234375,4495.84375,4451.3828125,4420.9609375,4390.04296875,4367.34375,4343.28515625,4324.90234375,4321.9765625,4317.4765625,4314.546875,4258.671875,4251.65625,4247.86328125,4216.70703125,4132,4106.33984375,4095.19140625,4089.59765625,4027.5625,3939.4140625,3910.359375,3854.078125,3830.56640625,3809.66796875,3789.76953125,3763.51171875,3685.32421875,3677.9609375,3665.82421875,3638.8515625,3624.68359375,3620.48046875,3603.59375,3601.4609375,3588.875,3555.3046875,3499.3828125,3439.18359375,3437.7890625,3433.35546875,3406.8828125,3369.51953125,3351.29296875,3334.02734375,3326.390625,3325.6875,3297.97265625,3295.11328125,3292.421875,3274.00390625,3258.37890625,3245.1875,3187.1875,3186.44140625,3172.07421875,3170.68359375,3147.15234375,3105.3359375,2995.9296875,2992.21484375,2954.77734375,2938.61328125,2910.140625,2902.5390625,2899.28125,2864.4375,2862.515625,2835.2890625,2828.4765625,2822.87890625,2820.9921875,2810.76953125,2788.47265625,2756.984375,2730.76953125,2729.171875,2691.63671875,2643.08203125,2639.33984375,2635.21484375,2630.3671875,2572.421875,2563.453125,2536.359375,2526.8203125,2519.16015625,2483.48828125,2482.38671875,2460.96484375,2410.609375,2397.07421875,2395.08984375,2375.38671875,2360.32421875,2335.203125,2303.5859375,2301.64453125,2298.125,2295.23046875,2237.578125,2192.4921875,2186.39453125,2185.3984375,2164.3984375,2164.29296875,2161.359375,2152.4765625,2135.58984375,2131.7734375,2121.28125,2114.57421875,2096.69140625,2089.1015625,2082.95703125,2056.78515625,2049.8515625,2045.12890625,2042.82421875,2038.5546875,2031.76953125,2031.46875,2019.421875,2015.3515625,2006.8671875,1942.48828125,1925.00390625,1919.99609375,1889.4765625,1879.1484375,1864.55859375,1850.99609375,1848.6953125,1842.45703125,1827.296875,1822.2421875,1817.07421875,1815.99609375,1812.6640625,1810.11328125,1806.33203125,1795.98828125,1788.984375,1782.56640625,1768.625,1765.640625,1755.92578125,1747.46875,1745.49609375,1729.78125,1711.80859375,1708.36328125,1692.68359375,1681.82421875,1660.27734375,1651.76171875,1634.5234375,1632.01953125,1621.2421875,1617.7265625,1598.89453125,1595.5,1582.91015625,1556.2421875,1535.7734375,1509.7265625,1506.42578125,1485.375,1485.33984375,1470.703125,1458.41015625,1440.09375,1438.50390625,1435.515625,1432.99609375,1427.0234375,1408.4375,1395.61328125,1364.4453125,1363.91015625,1363.4140625,1360.15234375,1313.28515625,1283.890625,1282.9140625,1279.375,1277.8125,1268.0859375,1258.8046875,1250.03125,1235.296875,1227.54296875,1222.52734375,1222.4765625,1207.73828125,1193.5,1190.765625,1178.64453125,1165.5,1164.625,1155.50390625,1145.90234375,1141.125,1129.33203125,1122.5390625,1118.69921875,1116.5,1112.609375,1092.9140625,1086.69921875,1072.640625,1068.4609375,1060.98828125,1060.078125,1045.5078125,1034.34375,1028.78515625,1026.2578125,1024.03515625,1019.84765625,1007.02734375,1003.92578125,1003.671875,994.61328125,977.98828125,969.859375,967.03515625,966.875,963.4921875,959.7890625,959.0703125,952.7265625,945.5546875,938.43359375,934.53515625,915.703125,904.8671875,904.80078125,898.24609375,895.36328125,891.203125,888.49609375,884.64453125,878.1328125,875.80078125,866.59765625,856.86328125,852.59765625,850.01953125,848.4375,846.359375,836.37890625,836.16015625,834.73828125,818.94140625,808.52734375,805.37890625,789.84375,786.75,782.21484375,772.59375,769.23828125,767.4453125,759.6015625,750.078125,747.828125,744.63671875,732.59375,720.890625,720.5078125,715.37890625,715.3046875,704.0859375,683.39453125,683.2109375,681.99609375,681.49609375,664.0625,647.9375,643.07421875,642.46875,639.97265625,632.8828125,628.3515625,612.73828125,611.4375,608.64453125,608.140625,605.8671875,602.203125,598.59375,594.15625,589.6796875,587.9765625,585.05078125,577.1484375,573.609375,572.75,571.94140625,563.2421875,544.95703125,523.6953125,522.3671875,519.71875,519.0078125,515.796875,502.08203125,500.1328125,498.828125,497.73828125,487.94140625,487.36328125,486.3359375,485.17578125,483.8515625,479.89453125,469.9140625,465.0234375,456.73046875,456.69921875,454.69921875,452.3046875,451.9375,449.328125,448.640625,444.51953125,444.45703125,441.4140625,439.484375,437.83984375,435.546875,425.23046875,422.28515625,420.3828125,417.6328125,417.453125,415.95703125,396.62109375,393.234375,392.8125,389.34765625,387.4453125,377.21875,377.1171875,373.75390625,367.140625,363.765625,359.91015625,350.1484375,348.3125,347.2421875,341.55078125,336.578125,334.69140625,331.62890625,329.59765625,324.625,322.11328125,320.7578125,318.9375,318.57421875,316.66796875,314.875,312.8125,311.59375,311.390625,305.93359375,304.55078125,303.40625,301.4765625,298.03515625,290.7109375,290.55078125,285.6328125,282.12109375,281.5390625,280.93359375,279.5,278.7734375,278.02734375,274.78515625,272.6875,269.4453125,268.00390625,267.5625,266.2578125,258.6875,255.8984375,254.4375,251.0625,249.7421875,248.0859375,247.19140625,246.77734375,246.28515625,245.02734375,242.140625,235.09375,230.32421875,226.75,226.4140625,226.3125,224.03125,221.35546875,219.375,218.765625,218.34375,217.4375,216.3828125,216.1875,212.0546875,211.5,202.5390625,200.5,198.875,198.52734375,195.6484375,193.53515625,192.890625,188.90625,184.9453125,178.046875,175.28125,171.6328125,169.22265625,166.765625,166.1484375,164.0390625,163.4921875,161.875,161.265625,159.8515625,156.47265625,156.46484375,155.5234375,155.375,153.4453125,153.3671875,150.43359375,149.84375,149.5078125,147.625,145.625,145.57421875,145.2578125,145.09765625,143.80859375,142.22265625,141.5,141.13671875,140.21875,140.1953125,138.3359375,137.9921875,135.51953125,134.40625,134.30859375,132.3125,131.484375,130.4296875,130.109375,129.6328125,128.7109375,127.375,127.03125,126.0625,124.44921875,119.5,116.96484375,115.82421875,114.1640625,113.29296875,111.015625,110.4921875,110.1484375,109.4921875,109.31640625,107.94921875,105.34375,105.125,104.84765625,104.77734375,104.5,103.33203125,101.8984375,101.46875,97.65625,95.796875,95.49609375,93.453125,91.6875,90.61328125,88.890625,88.28125,87.328125,84.78515625,84.28125,83.578125,83.1015625,81.3125,81.00390625,80.5,79.453125,78.75,78.609375,76.75,73.015625,72.875,72.859375,72.0390625,71.84375,70.45703125,70,68.515625,66.1953125,66.1875,65.859375,63.265625,61.89453125,61.69140625,61.6484375,58.75,58.46875,57.2109375,57.125,56.46875,55.90625,55.13671875,54.60546875,54.34375,54.296875,53.53125,53.5,53.3828125,53.078125,52.953125,52.875,50.36328125,49.6171875,47.25,46.87890625,46.6875,45.75,45.65625,44.42578125,43.28125,43.28125,42.875,42.53125,41.796875,41.75,41.3125,41.171875,40.921875,40.87109375,40.53125,39.875,39.73046875,39.421875,39.328125,39.15625,38.65625,38.1015625,37.3046875,37.0625,36.9375,36.2734375,35.4921875,34.1640625,34.0625,34.04296875,33.51953125,33.14453125,32.8359375,32.796875,31.9296875,31.25,30.84375,30.5,30.42578125,30.40625,30.0625,30,29.46875,29.12890625,28.890625,28.25,26.85546875,26.79296875,26.65625,25.4375,25.25,24.6875,23.84375,23.83984375,23.609375,23.4921875,23.375,23.3203125,23.18359375,23.03125,23,22.28125,21.36328125,21.328125,21.203125,20.87890625,20.5,20.328125,19.6875,19.234375,19.21875,18.50390625,18.05859375,17.625,17.4375,17.25,17.1875,16.125,16.015625,15.953125,15.546875,15.5,15.5,15.40625,15.265625,15.1875,15.0625,13.71875,13.703125,13.140625,13.0234375,13,12.875,12.65625,12.484375,12.1875,11.5625,11.5,11.3828125,10.62109375,10.6015625,10.48828125,10.1875,10.16015625,9.90625,9.7578125,9.5,9.45703125,8.58984375,8.546875,8.5,8.3515625,8,7.7578125,7.671875,7.09375,6.65625,6.25,6.07421875,5.75,5.75,5.328125,5.2734375,5,5,4.75,4.625,4.515625,4.390625,4.3125,4.25,4,3.90625,3.515625,3.515625,3.5,3.5,3.125,3.109375,3.0625,3.0390625,3.0234375,2.8671875,2.7890625,2.703125,2.53125,2.5,2.27734375,2.125,2,2,2,1.875,1.7890625,1.6328125,1.625,1.53125,1.46875,1.3359375,1.28125,1.25,1.25,1.19921875,1.125,1.0625,1,1,1,1,1,0.6640625,0.5625,0.5,0.5,0.5,0.4375,0.375,0.2578125,0.25,0.25,0.125,0.03125,0.0234375`)},"oxeylyzer":{"chars":1880895,"totals":{"bigrams":1456369,"skipgrams":[1459272,1535563,1546895],"trigrams":0xfdad4},"bigrams":layoutAnalysisCorpusTable([`111111111122233334445555555666666667777777788888899999thaienrhoaohotieeiasoetnvhasemllncnboawnsefduwarctmeaeoucrnidlssworliwiscurguelalsuaimwpreskiydotaqiitniadogueglhtmrnmppeirpepfobesfritotvobifatnfnykeuubxragabgagoudct'bcrlnemsudbmtcrkapeofdidwveomscmey'cprdscoflfypilerah'phnoeloghlrarshotagtssuinuddnmugyfscuvijkbotddry'dnlmnfwreegg'b/jnwploswkrxtrlpnrslzjmo'-pynyrxns'nzoetu'gedbxmiual'lotur1esroll-'cx'xdeexhrrsgnnyhd''pdlbnst,gblia-kaazh'fowshh.dget'u--ijysy-0nrwy-fhy-agi--l-iekkhk-fo;co'myn9nx-vtag'p'uhpug-eiknm'fmwkopscdswaafwwydm9o-k-zzhhy'-cghzrn-inluy9avxbuanvx'glxzrlzux-jkou'-'bcpxy9ddlx9mbbixy''-aclmdhkswy-adkkppwbkwx--biipstw'9dgkmpptyzz-bddhhikpxx-099cfkyz00035899bghklwwxyz'.../0115678999bfgikrrtuwxzzz'''''---..0000122334466679999;bfgijjkkkklmmppstuuvwy`,`012345678903646783780456789012347890123456701235712578hennrdeautrinosndtsefsegeortaelethoetlhealoeridooiaei,mteicmoiohawaaled,asshntovdslycooetmieeoioamuorrsgc,seiyoyt,idiyarcfyovleluiua,vsduivoxrktai,,npcgyongrpliba,patysairfyfspesrplkuiup.kfuarnaxp,clu;stuimy.riusteuptgvwritynbw,cuuuc,l;,awf,.wlmkld.lkbasilkcbobusie;d;g.av.vm',r.'olnws'ofssmgm,,;ccbch;kqrae.ybe,;ztppuflve;h-,fgqgtt;'kzkd.''f''kyf.-pshyamenb-ishw-.jma.mnyy-wbqbm';j;z.bl;'o;o.-l'lm''tzngomc,abnmt,h-.layn'wjdidpgf.j-.byh;h'qqcf-wfxxlyfh-r.e.f';mnuu;-lpsn;ox;d,wgdox--frfrazoar,i-wpvgsydyjp,qrbyww-.vmzebu.''',zqnl'liihjx-.u,.-hhijtx-t'.d;unjkqa;q-khuvyf'qcfwmwkvb'mkuh-jfrbmqohwrtbkpd;uy;bp'chmn';j;ns-'cg.058,,,,p-ppphbtycm0,.b-3,-.l..bdefhbw'/zgvgq'pq,.1;z/4v;j.17t.,..r,.,-ttchjm-nnc/.p0dgkjhq0gjdjqrpu`],`-2,,-1,1,-1,-13,-7,13,8,1,-1,,,1,,,-1,1,,-1,1,,,-1,-2,,,-4,,7,-1,1,,-1,,,-3,3,,1,-1,1,-1,1,,,,-1,1,-2,2,,,,-59526,8379,15019,7195,2216,1566,2176,894,2817,10,109,606,137,174,1283,897,450,48,462,412,449,280,74,97,148,429,1413,76,197,372,29,354,280,517,132,160,65,167,61,213,183,531,174,206,124,50,336,70,88,3,15,350,12,85,46,29,220,75,88,8,8,192,56,18,88,199,11,109,147,55,40,152,14,25,102,79,136,52,119,12,56,14,8,11,102,36,2,9,79,26,2,44,140,51,8,20,56,27,46,28,15,12,54,71,100,55,30,2,50,13,9,16,81,6,154,24,18,83,40,21,16,67,65,45,5,81,3,37,39,19,4,17,4,22,86,73,11,15,9,8,57,43,4,31,57,51,8,14,13,28,11,10,3,8,20,2,44,48,9,45,12,1,31,20,4,8,8,15,62,7,3,5,57,8,23,1,3,1,97,38,3,10,75,35,31,12,30,19,39,32,2,6,1,11,8,,13,14,8,8,3,7,9,21,51,40,15,16,20,10,9,1,30,2,21,9,5,28,25,6,5,20,10,6,21,7,8,,1,19,1,1,2,2,4,5,5,23,5,1,7,22,21,8,17,7,21,12,4,5,14,4,,1,3,6,,2,61,30,5,,9,18,2,13,2,16,3,5,3,16,3,5,3,23,5,8,5,1,,1,7,12,9,4,5,7,,3,6,3,,,5,3,1,2,1,2,4,10,2,6,8,,6,1,,3,5,3,2,5,5,2,2,5,1,1,1,9,5,7,9,4,2,6,2,3,3,5,8,2,12,6,1,14,,3,,2,1,6,,2,4,2,1,,2,1,3,3,4,2,3,1,2,1,3,,2,3,1,,9,4,1,2,1,4,1,1,,1,4,4,1,5,,2,,1,2,5,,2,4,,1,2,4,,,1,1,1,1,2,,4,1,4,1,2,2,1,1,3,1,1,3,1,1,,,,2,,,,2,,,,1,,3,1,,1,,,2,,7,,1,1,,,1,3,,3,2,,,1,,2,2,,1,,1,1,1,,1,1,1,,,,,1,1,1,,,2,1,1,,1,,,,1,,,,,,1,,2,1,1,,1,,,1,1,,1,,,,,,1,1,1,,,1,,,2,,1,,1,1,1,1,,,1,,,,,1,1,,1,,1,,,,,1,,1,,1,,,,1,,,,1,1,,1,,,,,1,,,,,,,1,,,,,,1,,,,,,,,1,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`111111111124555555556666666667777777789taeoaetenhihiitaohtendse,sfssoterrhrtasheegsredeeaoeefamoeowanoidinuidtuneselsowinuhverwryunndscr,ltmdcerlltothpdptriolshbrianwqhcabm,iewhtaysdowovtmdcdiehcericsrwrawsfldcsnaeoarpdgplgphyfalfpxgth.utdlfooucghtm,adsdymfmsaohsrrtann,n;ngodahk,yioopn'gtcywussfynh,ltvcolnmwuklpublr,t,uerrcryrbsodhbefmgdigdb'i,sfwlflfl'ekhmyibgvyulbitamnubdgvyalaamyuirndyumymfimnylbtbiiufcm',;ypknkllg;aipyc'uymnr,komcdosnginbbimtbgltqfpduhutp'gxgoeuk'y,,uuwsr-lo;fjlsuo,'vwfga,cvwk-ffbhq,a-ras'tvg',etwlwfcmmbph,'kwwhfpma,rafmvxihrgjpulmiu;dcbkg;kn,doev-;'hk;dsewgepcjgxyjp';nnuynzeh-ornpyp;cpsjkzfzekxbplxcgpkbx'srxt/yk;xgdkmssf''ajfvdwzmsdcrrww,mrtwklv,c9svno'/cvud-hjjkw-;t-aijoalv/ft;x1,dknuvyiekxk-by'rxlv111ybcyiy1wzz'bn9mux/f-vz'//jpgxymok9fx;1;ovg0pv'qxcgmpzfpu/;d1;bjuz--/;;pvxz',hhjmx---/jtvwzz-1gy--/acglss''jl/aff';hjw-1;bgtvy1cuw/1119fg111bdghjklmpx/;hkuvw/0bklmmnptwx'djxzz'.0009;bbcnqrv'-/01eikwx',--/00;bghjkkovvwx'/119abcjpuvz-//000012899;efjkkyzzzz',.....///000000111166789999bbjjkopwxzzz''--.....///0000011222222333334445555556777889999999;;cceefiiijjjjkpppttvvwxxxyzzzzz`,`012345678960012357890123456780123458987edteesaetteshgottriaeteoairoasriaemttlnnrdttscn,wsdhltinlnrtcsnsanhdtsnhafrptlhrlieurmnsiutowhmomtehsenbosnlgsaeirwhdiasdtd,o,iivmyetwovoydntdr,lanmrouwiglry,aewwachehoobacraumrundoi,aoeal,ieate,c'xymdicbsiiibe'glycsdaabkkp,plumdlsuamnpfpwnfhcfosnsvcsonaufhwg,hcfllwyylulortnrwfbkii.gy,bnvapypoikcodyuhuohyogmyfnvsmo;ih,mkurde,gcfpfybcsgssbbbuvufrwrc,dokiiupgfckdglm.gwtcanblce.dhulfwrlppeprwv.mt.hdvuv;mvpnf;mvg,.;eyykkgb.drwef''wsngclfyd.;r;;tgsp;mvetchbb.pvimaadfyfad;okzkl-,uurj'w-vv.;f,w;gi,,fbpu.qyq',bulb-'ychulv'.s.;hlcih'u;j/ti'f.wh''-cgq,yrprkdb'w-q;,k,1'e-jxgypogm/yprkdzfivkxdf;fywmyxzo/wvrnc.jmz1qx,w-u.mqgnpj/-/-bpkjx1ku'.vbo-o/qbacgz1lkaib.hlqnxjk/jqei;jmsijz.1j;/-0cn;u.qc1uzaotw'bw1q;a;lmm;jhxvhbjtvsdftwvzaj/1'n'vphezx-t.-poxh'';'qz-ny0bcmh'.pshdr'y.evq1jm1ydfysn0k';awsk.kmd1'//0z.;l1o//1ggzg/-mu-1xw0fk/xcdglf-jcnyp-q/,/j-q,ljqvq'-mhxg00q0/z1b9xvgit--aiws-kzjzy0j/cgs,xz1jwx1'bpcokj00p-j0hpzpke.pe0'ze11bwg'k.bdmut,atv20tkqxbcgujz0abor.ru'5fglu'krv,.,tbipr/qboxx-qffhoqz18.dfpwjvy,0npr;q,abhlr,-.dw,.i,aijothahtab',.cuvxqx1q79z/15';fx00jx26fz0'/q-/pqvz`],`-9,-3,11,-5,3,2,-2,-4,1,2,3,,-2,2,-2,2,-2,1,,1,-1,,,-1,-1,1,2,-2,,2,,,,,,-1,1,,-2,-40054,14670,3866,3769,1113,1997,58,88,1519,151,331,181,185,359,247,1135,159,273,312,88,34,51,226,187,5,204,105,148,54,210,143,82,131,100,209,123,87,235,71,101,27,23,62,95,33,58,124,102,198,267,6,38,65,7,152,85,6,17,79,46,53,29,72,18,39,40,114,55,93,40,95,4,31,41,49,69,11,14,59,8,13,88,60,24,30,37,38,5,154,34,53,33,95,17,32,8,5,35,3,53,3,112,16,19,,21,7,15,20,19,15,29,32,47,31,9,4,11,2,1,7,9,5,3,75,11,43,19,8,12,48,,14,15,,6,10,11,13,3,2,62,4,4,16,2,20,13,15,19,27,13,2,13,18,13,44,8,9,2,15,34,5,72,44,2,11,9,19,32,10,31,3,6,1,4,23,2,13,1,6,32,1,10,10,2,7,11,5,2,14,9,11,7,16,6,7,3,13,35,20,4,9,25,5,24,29,,6,18,7,1,22,15,7,14,3,9,,37,6,,22,,5,15,28,16,10,19,8,17,3,2,16,4,2,9,,1,3,2,4,8,21,10,1,21,8,19,8,1,2,18,3,16,36,,5,2,6,39,17,1,10,17,3,1,1,7,24,1,4,4,11,1,2,7,13,6,11,3,6,1,50,6,7,6,5,8,5,24,10,1,5,1,12,2,29,1,4,1,1,1,8,,2,24,36,2,1,2,34,6,3,3,2,7,3,1,14,11,5,3,10,1,14,5,4,4,5,1,,4,25,8,11,10,6,4,6,5,9,15,2,1,5,2,4,4,7,2,1,3,14,9,11,1,8,3,3,1,7,13,8,1,7,3,3,8,21,17,9,,1,5,4,3,1,6,1,3,3,8,1,12,5,2,1,4,12,9,8,3,12,6,14,14,2,,7,3,7,7,,2,13,1,5,7,2,2,,3,5,1,9,,12,,7,1,4,3,10,5,,2,,1,3,5,3,2,9,7,2,,7,2,2,1,4,1,8,7,9,2,6,3,5,2,2,1,1,3,4,2,16,6,11,1,3,7,5,1,2,,2,4,1,4,1,4,,8,1,1,2,7,1,3,,3,1,2,2,2,,3,2,,1,5,1,,4,2,3,4,,1,1,3,4,2,,1,1,6,3,1,,2,1,1,1,1,6,5,1,3,1,1,1,2,1,4,,,1,,,4,2,1,1,1,2,,10,,1,1,2,3,2,,1,,2,,2,3,2,1,,,2,2,,2,,1,,1,,2,2,3,1,2,5,,,,6,1,1,3,1,1,3,,1,,1,1,1,,1,1,1,,1,,1,,1,1,,1,1,7,1,2,,,,,1,2,1,,,2,,1,,,1,1,1,1,,1,,,1,,,1,3,1,,,1,,1,,,1,,3,2,,,1,1,1,,,,1,,1,,1,1,,,,,1,2,,1,,,1,,1,1,,,1,,,1,1,1,,,1,1,,,1,,,1,,1,,,,1,,,1,,1,,,,2,,,1,,,,1,,1,,,1,,,,,2,,,1,,1,1,,,1,1,,,,1,1,,,1,,,1,,,,,1,,,1,,,1,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,1,,,,,,,,,1,,,,1,,,,1,,,,,1,,,,,,,,1,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`1111111111367999eeeteaoieteothneostsennotdtrttnaes,rsdtdaiaahhaiolrrnosodrliosrdfransmasnidwemusesn,erwhntiuw,thtlaodlhheiudicogesolefrtlhycsimynathyhilahhiusewlhcurnhrybfm,lnionsayeapticsrhmfoggol'ebpcmixaoypafnnnmd,qgshwmggfhvfrrefhtccducp,tknrncdybwtsrefngnat,h;aom'go,lnumepcoslwgdtwlpldrpribnoadeosbkuu,adimvutpdflsclcdrlifsyui,rywbstf;ovvy'rifmlccbhbdu.oihlbdumyilk'awptevkv,eaclobgihkywagsd'vmvdrgml;c;'lmceodbivmfbpgyuh.v,apfqntbbcujmwpkpw'vguympsv-b'wo;kpccrvghhnupkm'au'.vncry,fowhukryvbv'gbyb'ped,gnb.egm;knqpipkppabrw.ukfwwgxyuu'ug.;ctcfglyif'wk'.imgtaulfmkivvqsvy',.gx'yabgeehboyecckksplxq-.kku.jk'g;d'kqrwm;xvjxuw,fofp,,--z''s/vweh'.dntqg-/mr,s,o;va,sdijxoh-/bdwpxejmz,x1n--1iil'oybfxxk1j/p-;-.anwy'arvwdiwyy,xtabcrt.;aopvns9q.f;fgs-rr.1fk/p/l--ftvcxxz1rvy-lsz/jmtdslzehnkpz-m0jcduf1;kt.0uz--cjupzzklmqfuvem.9ju'jn.;dqx-/1chz.eozdhqsv9;bdgjjlm;bxy-./ijknpa-;qu//11cjlrtx9rxz,01jktx0dnswz'-bfgjvz'001;bbcfimxz,-./;ghyzz,./1;bdfoq11;afggmnuvz01cguwxy'--/00169bjjloqtwxyz,-.//ijjkmxz-0015699akmvvx'-.07cjklnnrwxxzzz,,--../001599;ffghhpqqqqqwyy'',.//000000112345567778999;bfgjjkmopqqqtwwwyzz'''',-./////000011122222222333333445556777788888888999999;;;bdeefffhijjjjkkkllmnoppqruuuvxxxyzzzzzz`,`0123456789480017aeotietttehenehnhesorotaaoheroatsnntahieieahhsoaieoieohdintssiaahhsstenrionhftefudnhlsltruiotoydmh,nssgrwntt,e,edcra,edfnwatsdhedrllo,loloihilmedasalwcrrttneifwwluuhbwsdmapgpoimnolgaynenireyuitdlqm,arixhwfcltammtocucrbgrlfndi'bggfcidnancmwgnyiubwsnnmys'dcabbsrpnobvwdslpsrayg,rycopgcu'fbiwr,rfcbdyh,cyacg,fppmmusyfwfubtrs,kdopegleppcfkmvrkewlt..v,kbdygypatpoo'.itstv.wv;dl;uosag,''nagnmkrcl'huduwc;',hglbucdfuf.i,f;pyr'vwufutmmvhh,shuyd,ykrr,rivhimuy'bgy;.bfpuhvmoacvbv,lgkg'cs.wogmlyb'lwlkvyw;yhxmpefkszvgn,k'm;wb.ewkfbabgpi;psig.;,c'y-fcpduwkk-;-k.b'l'uwt.dpbdovtmckf'-q-p-m/.'mc;u;pla'yuvde,f.t.yrexbvaifgc''m'qpbcvdeakgqh.u1jpf;jxn;ns;qpxw/fpzbjkqnuxqoovxvwlji.exrsxlth/jqvj..vnsbora'ilyn1/;x,q/qyq1.;vgdj/;kzqmsj1.;-zrclkrqz/s-1ce.'e;n/gvj-vz.ooaj'qu1-drl1/-9-t0/1.xsmqadqzj;nyv1ghxhcwjs-jgikx/ixqkzjydm/xc0ew/yy-ut/1wr9z,jx,1-idq1xkpj-b'gk'pixy;z-xfgd1ftru1a099ho0vbqtl,-z,o990-njkjzqojm.eiip-z-/09mljpulvjz9cr-j'yc/010vcfm9-/kx6z/fnb010qb-q,hybs,,e1;vz9a0/wj;kbkbmzfujzx'zfww,.at0/01zf-;vr,xb19575j-;/uy6z.xqzd'cmncv-569291.bfpu1/z/z5/vw,jlmuy'vhtt.at.hoalswx000'zx67/';z609x1.p019;,q-,9cgp.0dpdgp-.adenoy'bceiwbwhmp;jknt,bchopty',fmpu9kzx53627979-./w09q565865qo62690'/q6-0jkxz`],`-6,2,-2,,2,-4,6,-3,-3,6,1,,,,-1,1,-20495,459,1698,2610,815,268,598,154,120,311,550,166,103,1312,38,548,156,110,207,140,71,202,135,463,485,358,23,12,130,11,64,21,4,31,34,49,135,254,90,1,52,14,45,50,18,50,93,208,54,2,125,20,69,53,24,21,48,143,2,6,16,45,9,183,31,48,26,30,48,21,20,22,6,52,137,7,23,4,134,22,38,40,135,66,52,116,24,67,8,5,22,175,111,266,3,61,34,68,52,27,8,14,8,17,47,54,8,19,9,37,7,18,43,15,20,97,18,6,29,20,53,30,16,77,61,24,132,9,5,18,21,8,,2,37,,27,29,33,25,1,8,8,17,30,11,20,36,19,2,3,19,13,17,3,56,3,16,5,6,76,25,18,6,1,14,6,10,12,11,56,3,23,2,3,14,2,13,,13,17,21,,3,22,32,2,13,7,4,,,24,6,6,13,35,2,4,5,6,3,15,4,11,,3,1,62,28,38,5,5,8,1,3,1,1,15,5,12,13,3,3,2,15,3,12,4,57,7,13,12,,5,1,7,6,10,25,2,,6,,7,38,3,4,5,3,18,9,1,22,2,17,9,5,5,2,4,33,17,4,11,3,35,3,4,15,10,3,12,36,3,3,5,5,23,19,15,3,10,2,2,6,24,7,8,10,10,5,21,2,13,3,13,29,19,8,6,1,23,5,3,4,2,,7,2,17,13,8,21,7,5,3,10,1,7,5,4,6,5,6,5,6,6,1,3,2,9,4,8,14,1,,23,6,34,1,,10,5,6,13,15,9,3,4,21,5,5,1,9,4,10,6,1,2,5,,3,8,5,4,1,3,2,,3,,15,11,2,5,1,3,2,,2,1,,9,,13,3,2,4,10,3,1,2,3,1,7,4,1,4,3,3,,1,4,4,4,2,7,3,21,6,10,2,2,1,2,3,9,6,2,3,5,3,4,2,1,11,2,6,2,3,1,1,2,,9,2,,3,6,1,4,1,4,5,2,,3,1,2,2,,2,,4,5,5,1,4,6,2,,4,6,4,,2,1,5,1,9,,3,5,1,2,2,8,5,6,2,2,2,,3,,1,3,,5,2,3,1,10,1,3,5,3,4,1,6,,,1,4,1,4,3,8,4,1,1,11,2,,3,2,1,3,5,1,,3,3,2,1,2,2,,4,4,5,,,1,2,1,5,6,1,2,2,3,4,,9,,3,8,2,4,,2,1,2,2,3,,,,1,,,,2,3,,1,,,6,2,7,1,,3,2,3,2,1,3,,1,2,,1,2,,1,1,2,2,1,3,1,,1,,1,1,,1,,1,2,,1,2,,2,1,1,,,2,1,3,,,,1,1,3,,3,1,3,1,,1,,,,2,1,1,1,,,3,1,,1,,2,,1,1,,1,,,,1,2,1,,,,2,1,,1,,,,1,,1,,3,,,,,2,1,,,1,,1,,1,1,,1,,1,,1,,,,,,1,,1,,1,1,,,,,1,1,1,1,,,,,1,,,,,,1,1,2,1,1,1,1,,,,1,,,1,,2,1,3,,1,1,1,,,,,1,,,,1,,,,2,,1,,1,,,,1,,1,,1,,,1,,,1,,1,,1,,,1,1,,,,1,,,,1,,,,,1,,,1,,,,1,,,1,,1,,,,1,,,1,,,,,1,,,,,,1,,,,1,,,,,1,,,,,,,,,1,,,,1,,,,,,,,1,1,,,,1,,,,,,,,,,1,,,,1,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`12367999eeteeoaaneheohesaeaoeniiratioaiioeohltdnannonhttao,tshanthrfsisssordirrheirttdndusesrlsnnrsareteltmcstphiewtduuellhdludaaeohncrmoiwtldetaaoughmitf,gcctonmiah,nefleyhrutcmuhoeoofub'ai,c,amdctonswyavrdiuoq,antm,shsadreyhiglhpiofdfiporywbgyggusenwylhby,ghp;sinofwvnmlptufdclkarfmplbgymwvrcroibit'ssnbonvlnccwforgphymtddridsusrf.pdvbevmimuycfywbbbyrwhy''ul;snpdftdly'owbuvp;ggsbhakanrdgluv,srm,flddfwuukmxpcivkpttcmdgsuge''bkckmqcyy,k.gmp,g'.fbfhckmh,yallduolngcyonrlyqs.w.g''en.llwwpu-bavikr;f'iwvychsvmafw'x,gbgvbc,.m,cuvxwmkykb'hilvp,ep.b;wkbvmv,wbppibmjkwkutd'f;;f,','gvfdy,.xey/ggmfpc,xr-'x.ewxu/ncoaku-htbplr.stgg1'-vxi-xkcqypfp;cfz'jh;b.axhww-jpudewz.ah'covei'k;ggl;v;hwjqrzfsx;kb'apw-'obntxi;hsq,kkki-dnpmvjl././/e,nozq-.-;dkrvkxa.a-nzei-/jloy'adpqyz/js/ijorxjjqz;v-;ruv1fk-.ckrzz11xkmpqeq;j-1mxbfuylsy1nt1j;bflcmtz011;rz/agjjs-cq-0ilmxz.e1;;;inuu01dgor--11luv,-/nqtwzzz.1bcwz,/11bsy--/19;fnxy0v,,.gvx'0ahkx'bfjjjouwxyzz-//buvz'0dlvwxx/011cdfgimmqrsz'-.//0009999cjpquvz-/00199bcdflpppqtxyy./01119dmoqstwxz,-1699;cehijjkpqqvz-../5789gijjmnpqquvz'-///00019;bfggkkkopqttvxz'',./00134555788999fjlmnnooqqruwwxxyzz''',,,,,-..///000000112222233333344455555556666667777788888999;;;abefffghhhijjjjkklmmnnnqqrrtvwyyzzz`,`14800045eoeanhotetareeieesaohooaenseahthtdioeaehiitnatotrrdhnisnihoetiohasitstaslnnrnosatiursosruhldrmgfadeedlerryh,nonchinrnesglwdwfadolleftigcwfwaedadmtettiufltumurdpis,ellhwsismuvymaieiuwtoacsdnpq,,dabeflyrcosymbnouff,h,bnc,orbif,omsmtgusotnoardm'gar,phtis,sdcgcbntowhlaylhuhuhpmufodnidrsagdypbocvtywya'btfplrirvchdgilkc,wvvpfgpdhnfigkh,pdylflfnsidhvryuaobmtbvrgm.wgmek,rcuhrmlklvve'''ydyuslvbunywp',w,woy,u,'nnl';gwk,'mf.hnutyacecycwsogm,uusec,w'uibkcw.b'bg;c.wmv.;.pgt.nltydr;k'v.mccpam;d.d;efl;fypp;;mvkggpiycwbrfbma'vwvftupf,rbw.k;lmfxguvap,kw.bhbyfy-cgelyu'x.upiobpmbyp,v;bgi;jk'-';.w'kekdc.fq.l.ax.jqmkexq..kxsxj.vabtc'qrswvi'b;;b;ka,iqlpcjn--;nnp;q/vilxjfkxp-/gyf;k-sgn/'on-n'-awp;'/-klk/'q-oxh1qh''bk1sx-kk'sxdtbes1,/zhkiwkuj.q.cmzy1cjtzjhrtj-.v--vr;odljoz,1jdamcsm;-c1xvnxvor/;/ewetygq'l9ayd,dxr--qxq/j'1zry,xj/x-/rn,w'zfl01cuzp1swa01/hdm0lgkv9z-/ehzx09mvouzjkxun9,1q,lupsj-jmjyixz1/fgwycpq0wqiq-qv/1cxh90-uj1z.;w90xv-'g.hiq1xbqr99//fgco.mz//j61jy09c1;,mv'duinsuj'zz9-ybusvvet/q110/1jm9p1zg,tbcf,096w001bvz'kthw-95z5brx9.uzpyjx.aoaoz7hz08xdpzjz-qbfpflygmx009q/jq5q'270z9.z1.gbwpohhinenoaly3f6z4627bf769zjx0.;079.048;j-kjkx,cjkpx-;,dintcehirttwycdegmotabhiowbntuwbjptu'prjqz56667803698-1gk01737235-;5669036-jq`],`-1,,,,-2,2,,,-17325,459,448,829,35,2407,128,16,132,80,262,390,457,5,87,482,74,22,498,208,79,91,115,61,158,33,28,100,36,151,250,152,337,103,36,142,33,93,15,64,100,175,57,31,16,59,153,85,116,125,16,18,240,59,36,76,150,152,43,7,63,15,15,43,114,121,91,7,32,4,7,27,17,1,30,58,47,29,116,201,110,2,36,36,11,129,50,199,43,161,70,2,36,8,87,108,31,30,16,10,57,7,13,11,17,117,9,78,53,85,79,7,5,19,15,62,3,26,8,3,20,14,65,18,10,55,31,10,27,17,,4,11,24,,37,19,8,17,23,20,67,49,22,10,10,6,29,20,18,31,8,23,9,53,6,2,46,10,3,4,3,25,17,58,,52,11,9,9,14,7,3,13,35,4,8,4,15,6,7,17,11,9,7,15,13,6,11,16,3,14,4,1,2,21,1,2,9,2,,17,4,16,,2,1,24,23,,4,34,30,6,10,7,17,14,14,5,1,1,10,55,10,20,15,12,2,7,10,19,30,2,7,28,4,7,20,4,11,4,8,2,2,1,16,22,13,15,2,1,6,24,11,4,2,12,6,8,6,4,12,1,7,1,2,3,15,8,,27,11,9,9,10,13,7,2,2,12,1,24,6,7,2,6,3,1,10,8,,13,10,1,5,1,9,5,25,6,,7,6,1,13,13,24,1,4,9,6,12,5,21,2,3,1,5,23,,16,5,31,19,8,4,7,5,8,14,13,24,,3,14,2,,1,1,2,5,6,9,4,11,9,,3,4,42,15,11,14,5,,15,,8,3,5,,4,4,8,8,1,6,2,3,11,1,1,6,,4,3,4,1,6,3,,8,,9,9,2,5,7,4,,2,13,4,5,,1,11,1,,9,15,6,2,1,5,10,3,8,2,4,2,1,,7,4,1,6,,4,7,12,,2,2,2,2,5,2,,6,2,2,6,9,2,3,2,,2,,,3,1,4,3,2,3,1,10,6,9,3,6,1,1,1,4,1,1,1,3,2,1,1,5,1,3,4,4,2,8,,,2,6,6,1,6,2,3,3,2,1,1,9,2,,3,5,6,1,4,2,2,1,5,,,1,1,,,1,2,2,2,1,1,3,1,1,3,1,1,2,2,3,3,,4,1,1,7,1,1,4,,2,4,3,4,2,1,2,3,2,4,1,2,1,5,3,3,2,1,2,3,3,4,2,11,3,6,1,1,,2,1,1,1,1,4,1,1,2,,1,,,1,2,1,2,2,,1,,1,,2,1,6,,1,4,2,1,11,1,1,2,,2,2,2,1,2,1,,1,1,2,1,,,2,,2,,1,3,1,1,1,2,1,1,,,1,1,1,2,2,,,1,4,,1,,2,,3,,1,1,,1,1,,1,,,3,,,,2,,,,1,3,,1,,,,2,,1,,4,,,1,2,,2,,,1,,1,1,1,,,1,,1,1,,2,,1,1,,1,,,,3,1,1,1,1,2,,,,2,1,,,,1,,2,,1,,1,,,1,1,,,,2,1,,1,,,,,,1,,1,1,,1,,,1,,1,,,,,,1,,,,,,,1,1,,1,,,,,,2,1,,,1,,1,,,,,1,,1,1,,,,,,,1,,,1,,,,1,,1,,1,,,1,2,,,,1,,1,1,,,1,,1,,,,1,,,,1,,,,,,1,,,,,,1,,,1,,,,,,,1,,1,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,1,,1,,,,,,1,,,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":.8670379828113152,"LSB":.8432762841350001,"FSB":.20287210292089358,"HSB":2.768185092015858,"SFS":5.504593515014328,"LSS":1.388451552724918,"FSS":.5271798649769978,"HSS":5.206198225174324,"RED":4.8641848416975115,"RED-WEAK":.4341510364371989,"RED-SFS":1.0383185695245678,"RED-NML":3.1029248382516323,"ALT-SFS":4.1115870648835235,"2RL-SFB":6.3882931215108005,"3RL-SFB":1.7421987479973304,"FLW":79.65352083667524,"HLD":5.467147823790867,"FLD":18.180896789890674,"RLD":24.81151947804694,"POH":5.35538053281722},"iqrs":{"SFB":.3300587952431543,"LSB":.5845025849207908,"FSB":.2517683984192662,"HSB":1.7456927960866064,"SFS":1.6233258276545648,"LSS":1.0114842826333645,"FSS":.4304378048563128,"HSS":1.8533481466518538,"RED":3.5917346435594744,"RED-WEAK":.44756817988280057,"RED-SFS":1.0501018910745796,"RED-NML":2.2946780974787653,"ALT-SFS":1.9974215319902329,"2RL-SFB":1.3544878611984137,"3RL-SFB":1.5743111707868684,"FLW":2.8971127891617243,"HLD":5.92546437529554,"FLD":5.9807474490441095,"RLD":11.035006624231173,"POH":2.509530346571684}}},"words":layoutAnalysisCorpusTable(`the and to of that in he it for his as is with was not him be don my this all they said have me so on you had but quixote by sancho or her at who which what if them will one from are there your were no would thou she more their when out than we has say been good any do an up may himself such some now see thee am without know well made those could then time upon great us let come other should very knight did these master make about into like can give though take go where thy our god how worship two señor must came man being way here tell own before much lady nor same only shall replied over might world life off many never myself little even another most day saw first having once love hand found whom heart left after told heard put nothing because took curate down its errant head eyes name dulcinea going seen went while gave asked father panza words truth art three end saying back called knights mind things duke find friend house long leave ever seeing squire heaven true mine night still however better just done duchess place does away too cannot set against days look rocinante given anything think whole hands right doubt enough themselves already answer arms part through beauty brought present until again read soon thought ass between ll men governor under whether word fair taken village began every far full thing gentleman returned show history la death keep others reason barber best got daughter among wife people short story seemed always chivalry order sort taking believe four ground mean want chapter de mancha voice books hold get hast help toboso alone call castle coming less matter making return side book inn fortune half says moment something case ill rather knew poor lord answered king last adventure camilla thousand stood famous point whose carried fear lothario road anselmo care face lay least together earth foot since fernando herself bring itself everything ask husband turned christian devil neither tears both honour seems body horse old indeed pass rest turn account hundred passed comes island round worthy happened dapple hear sword years cervantes feet wilt del each fell else known high saddle brother fall means room adventures anyone bachelor course need above felt government letter money open thus why carry enchanted held kind desire instant soul dorothea speak feel valiant woman bad home ought arm certain either rich also dead giving perhaps ye yet able city light new pleasure son hard whatever sleep spain times gone bound close dost next cardenio thyself exclaimed sir author country live won calling eat finding purpose second free landlord looking town except luscinda reached virtue armour few knows pedro señora become behind faith greater looked perceived person promise wish doing peace plain received white work write yourself hearing therefore waiting damsel gold sure mounted observed teresa bear lost makes unless appearance bed power countenance kept pay reply sight young ladies servants thine forth dress enemy language mouth remember sound strange trouble wrong air beyond blood happy mother princess service wonder written almost fancy letters near serve thoughts understand follow memory try unable along laid ready samson silence battle favour force object six spot bade cause helmet leaving resolved youth zoraida company evil lance misfortune pleased sent used beginning hope kingdom nature opportunity ran wait water beautiful born business deeds door doña fact goes luck promised senses small tongue beard begged impossible judge large none rate send allow conversation die easy fame filled followed gentlemen mighty pain placed possible question spite talk green putting worse clear court cut mad madness nay opinion telling aid chance fit friends journey lies raised towards besides holy please seem swear advice afterwards further greatest lie often squires thanks turning wine worth according antonio duenna fine housekeeper length stand sun use continued errantry grant hour knowing offered persons remained renegade seek showed age altisidora deal distressed entered escape run shepherd speaking carrasco deep following forward meant paid poet bread enchanters fixed moor number sea spanish covered fashion lest save women children contrary effect giant led matters niece offer parents queen quite somewhat vanquished cloth condition crowns el especially haste middle moreover pack prove servant talking ears hair licentiate madman mistress natural orders captive cart learned marry reach shut twenty aside broken described duennas easily sense style wise attention black common different fallen gives instead justice listening low mentioned morning proper shoulders state table verses year birth consider couple damsels fate montesinos ones sake satisfaction satisfied vessel basilio girl glory lead morrow ordered rise sage served till trees carrying christians figure five fool occasion receive remain wanted past plainly rueful several stretched achievements cave emperor field grove hunger loud moors noise nonsense page sign sirs standing teeth wouldst added amadis attempt count danger enchantment galley reading someone spirit struck unhappy wit within advanced affair agreed captain departure distance drew fire flesh goatherd horseback longer play reals recognised stay tree amazed ape cousin knowest law likely mule nobody quest roque safe step sweet wits yours changed courtesy fresh news pair presence real search shown strength unlucky doctor expected fellow glad happiness human humour idea lashes leonela necessary peasant rank signs stone thinking virtuous alive bearing believed breast canst diego entirely equal garden gentle hardly joke lose lover meet mount oh ourselves presented promises removed seated secret shalt sometimes spoke stop valour wherein appeared bringing chamber dread fail fault finished gallant general grave intention keeping land measure noble praise provided rodriguez support wounded asleep beast bore church content dear enemies entreat feeling hamete lying merely mountains plan sad soldier subject wished across allowed canon combat conscience delight deserve dressed engaged enter friendship happen marriage misfortunes perceive persuaded regard remedy respect shepherds single title touch viceroy addressed anger basin bosom change cold cried cross due farmer looks moved neck paper passion proved pure quarters quiteria sorrow uttered wealth amazement distress eye host laws leagues listen married observe`,`-22045,4478,3682,706,5229,732,1084,473,537,487,189,640,124,62,2,94,217,363,141,81,2,7,89,33,92,93,6,95,38,9,2,47,32,2,53,56,116,5,14,120,63,88,47,45,201,2,8,20,18,71,21,3,86,133,10,11,8,5,15,54,5,13,10,2,26,8,1,11,12,23,22,3,4,22,26,1,4,28,,4,,11,,12,,4,4,4,2,15,1,3,10,5,9,6,4,7,6,9,,8,14,7,1,2,5,6,,4,9,6,11,10,1,1,6,7,5,5,19,2,7,1,3,2,9,4,2,10,1,8,15,5,16,5,1,2,,5,3,1,1,2,4,4,4,,5,2,2,,3,,3,1,1,3,1,3,1,,4,1,5,,1,1,2,2,9,,1,3,2,1,1,2,4,2,1,1,,2,3,1,,,1,2,3,4,,1,1,3,,,2,3,2,2,,1,1,1,,7,,2,1,2,,1,1,1,,2,,1,,,1,,1,2,,1,,,1,1,,5,,2,,1,,1,,,1,1,2,,2,,,,1,1,,3,1,,3,,,,1,,,1,1,,3,1,,2,2,2,1,,,1,,,,,1,,,,1,,1,,,1,1,,,1,,,1,,,2,,1,,,1,,1,,1,1,,1,1,,,2,,,1,1,,,1,,,,1,,,,,,1,1,,1,,2,,1,1,,,1,,,,1,,,1,,,1,,,,1,,,1,,,,1,1,,,,1,,,1,,,1,,1,,1,,,,1,,,,,1,,,,,,,,1,,,,1,,,1,,1,,,1,,,1,,,,1,,,,,,1,,,,,,2,,1,,,1,1,,,,1,,1,,1,,,,1,,,,,1,,,,1,,,,1,,,,,1,,,,,,,,,1,,,,,,,,1,,,1,,,1,,,2,,,,1,,,1,,,,,,1,,,1,1,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,1,,,,,1,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,1,,,1,,,,,,,,1,,,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,`)};
function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`en_doyle_sherlock`]={"chars":layoutAnalysisCorpusTable([`0123456789 etaonhsirdlumwcyfg,p.bvIk“”HT’SWA-?MxBY‘q!jCONLED;RP—FGz_JVK:U£QéX&æ()Zœ½àâè`],`-82,20,28,19,-7,6,2,-4,-19,24,-95560,42708,15017,3476,1205,4820,542,1407,33,2058,5999,1451,3821,1980,548,334,1197,191,1053,74,1052,399,325,1515,595,308,701,439,1082,111,81,290,3,5,14,1,7,190,61,26,20,27,61,7,13,18,14,6,71,5,10,7,4,,2,34,8,5,29,35,1,21,18,1,17,8,4,1,1,1,,3,,1,,,`),"bigrams":layoutAnalysisCorpusTable([`11111111122222223334444455667777888888889e th dtsie  ,a nhor  nayroeeo hit.a inve  moasf tsolIn aelhng wraubw odnh ta ceclmyuor ecwasilwouslfsl eorauli eocp mlsugtiu.dpkiasgeirmatksrit Tanidewuiwmredhsnomernrbfctpfptb”sfanrctf   Hu atrd“apt vbmwrc?enlipg,eoyiuadoonoI gdcb os ebnqeHygypdemae’rctkb cfpiugnYnuMhrll“krfl aryWgosth“o“ul’anpfAWdmhS“ sNoum  gssSdwmul ;gidpB“cgimoru.lv jfred! hkisnrmbn wbo p n“x!oe kl“v?WgCYIg Letd Wr Hnw,ynbgktdeou“M“hu dj’pALMxOAOxpr ?DerMlclFsgeoyxeCIoSsw--Btz cGw‘Re“fl-APlHSdr“-BB-siBMTjkrtyu bplrrt‘-def-biorxFe -AEIMRSyy“!Ncts‘-ACJsGJPtas“-H -LP£ 0Iabefx‘Kbgno’DEIRVadhx’Akssymnn:Cmpv—“APThdgnoBHSdeyy—-h‘“DOS_aaiklo-Gdhksy“JSb-0AIMOanrsu FThknnp‘““-DQT_achssy -T_dfkruz‘““ACEKOgjn“-IIchhmtClmnstwyyzz—““ SSVadnsw‘-.Fmu—‘’“CFeeekpr“DLRSUbdellntuyz‘‘EERnooo‘’ AENYcdflmorsx——‘‘“0ADEEEFGW_crwyz‘‘‘’-AAEIJLOVV_ggnstuvwy——  0FGMOO_hhuwwxy‘’““-4DDERTUUV_aacdfgikllmpuyæ——‘“ ,,-579:ABBDEEHKKLOPRSTTUghkmpptu———‘‘“   &-1267AAACCEEHIIKKMNNOOOPPSTUVXXY___bekkklmrtwwwxyyyé—‘‘’’’““”  )--2239:AAAAABBCCDDGGHILLLLMMORRRSSSTTVW__bdddfghhkllmnoppprstuuuwwxxx—————‘‘‘‘‘’’“““   &...0013445558AAABBBBBCCDEEEEEEEEEIIIIIKKKLMMMNNNNNOOOOOPPPPRRSSSSSTTU____abccddefffggiikknnoppppqrswxyyzzéœ———‘‘‘‘‘‘‘’’““““ !((((()),-------..00011122233444446666677888899AAAAABBCCCDDDEEEEEEEEEEEFFGGGGGHHHIIIIIIIJJJKLLLLLLLLMMNNNNOOOOOOOOOOOPPPPRRRRRRSSSSTTTTTUUUVWYYYZZ__________________aaabbbbccccdddefffghhhhiiiikkkkkllllmmmmmmnnopprrttttttuuuvwxyzzz½àâèéééééé————————————————‘‘‘‘‘‘‘‘’’’’’’’’’’““““““““““`,`01245678901245670150267908090578234567890 thea   nrhw ns aueiodt  ndn miso sbtgescferrt Ieefe ed al t laolrehpmeoonidyoeh aotwirleiihcietsiyooaetoavlodu,laeg dsnhal ”ooemcae.osyyr ,yrtHhmcgim peootv,t.isic.sdlrk,aar.u ueb,,tlivTMogSpsn.Iglu“iopnrl”yamv o”fc,fckapv.ktAarrakdpWprkuxe.repswuwisuiynyBufiaiiyolerrkfuTilt, umshlbcwu‘iWms fnuuney.,tYqmoabsCL,lkhl,,atj ubdsuAc.pb,gd’.aYulcgu ‘y,kw’vmiuOrs.DtRfHp”g?FskNo asoengNo-cgGipPavs’i?tn.?voy.OyB.,J-eth eicnsht,’E’o’hav pr?-ketahaf-oy.csa’eKyolIo!M,-rlrwiinwShrobnxeooolf-lf_b.r?bmTm?;.n zh- oq1ltn.cuu?-P’eC!fWtrlo’eaen,btpuVdaa £0’.jb-eYivt-’lr ,eez!nicha!;’?jq hnyyaDmous’yrxyEaf—adtfmAGufe !ju-??wr—lf—mCuc,e dseuop!-?2aHby!hfOVbaiue,x,?:qp’gw.my?;’zNFibiv.p?awEkIrq!-l—ebc—gf?!wil”LaUqwihwx_dMo,l!oiCvQri_juw-—yeEypnm;z!’;;z; HPAREb!;zD84DxTasksgf—_d,hwatw,REDNyeaos.:-faBSy”Cfuu;eyrEId;mmrpyuycIs&3. iuFaLf—k!—.—FdJhj Vaa.URpaE-_-_!!q!cn-æxbdy“wR(0—i. ,1pEl Sl. eiLu TErN—;—;bw_!bnoLbf67z H:n_,NgvAudgUSmalYEaNRxhl.iE..I STc.:mo’h—ébckuf:hr_eKVFmrmp—8X,uy _rt3,.GLwAiKO-.UlOVLMOuERcAOY ,m aoIotdchj;’dwg;—’:_;?cqvz;qv;f-oufpr‘’GQhrsy—Uos59QcAS—?_ .,t ,:_STc ,.LOHL’.CEThistzLNPTXnru ABI CDGO BCbl,EisLTCHOSl.O.Mefpqné’bt”?gwdf _;t_zjdkm’.jjbhné!yeu!MjEJR_deiPe1cdlZ—3fntw.:1AFGMPSq!D;t’,B_,.t —.:_½— ,.:A_t ,.— —BCiyzU’ .’AIL,:LMPVYZcm”.IEIu’” Ry?ADMORd.AEL.AISUVl’.O,.i”.HMPSdmstvwHIPS,BUai’EIPn,ILWYCMfAr.LS e!?ACGNOPVabilmnrv—)?’-?hwFQ_œ:pé)bhnz:_’”,hij:bhru_zàè)dhrté)éq!â)”:dgké”:_—r’q_ou—  tb ,lnpt 24JLNPYdglmquv£Ucfgjmnp-679:;Shuœ479K_egjn’`],`-16,10,2,1,-2,4,-2,-11,13,-3,2,-4,5,-1,-1,,-3,5,,-2,2,,,,-3,3,-1,-1,-1,3,,,,-3,,,1,-1,-3,3,1,-16642,3667,1211,295,1436,442,373,927,683,514,247,72,121,207,124,99,496,127,13,333,43,161,162,179,254,113,2,158,23,13,68,76,93,20,117,66,39,169,3,106,8,126,87,19,35,,137,26,24,27,41,72,39,251,37,52,1,31,29,27,46,64,25,12,55,29,18,7,29,92,27,26,4,21,7,5,9,5,1,4,44,,15,1,12,,55,34,8,5,34,10,28,14,2,2,49,34,1,7,3,4,16,4,9,34,42,5,1,9,8,22,28,5,3,4,20,6,45,2,5,2,1,9,27,,1,4,3,27,1,63,8,21,8,5,7,,20,11,5,9,14,6,2,1,5,44,6,4,2,3,7,6,18,21,4,3,,5,4,4,13,10,1,5,1,10,6,12,11,11,2,4,17,5,12,6,1,7,,1,10,,5,32,10,23,6,4,2,7,2,18,1,7,3,10,6,3,1,5,1,8,1,1,2,5,11,2,2,5,8,4,1,1,,7,1,3,,,7,4,,2,11,,3,1,3,1,1,9,7,,6,3,1,1,5,5,2,,10,2,3,4,5,1,2,2,3,1,10,1,8,,5,2,4,3,1,3,3,,,3,,1,7,4,,9,1,1,,7,3,1,,6,,,1,,2,13,4,2,3,2,2,2,,4,1,1,,1,1,1,1,1,2,10,2,3,3,3,3,,1,2,1,2,,,1,,1,2,6,,1,1,,1,,4,,,3,,,2,3,,,4,,2,3,1,1,2,1,2,6,1,,1,,3,4,1,1,,2,2,2,1,1,1,,1,2,1,1,3,,1,,5,1,,1,3,,2,,1,,1,,1,1,,,1,1,1,,2,,1,2,,,2,1,,,,,1,,1,,2,,,,1,2,,,,1,1,1,,2,,1,,2,,2,1,1,1,,1,,1,1,,,1,1,2,1,,1,,,1,1,,,,1,1,1,,,1,,1,1,,1,,,,1,1,,,,1,,2,1,,1,1,,,,1,,,,2,1,,,1,,,,,1,,,,1,,,,,,1,,1,,,,,,,,,1,,1,,,,1,,1,,,,,1,,,,1,,,1,,1,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,,1,,,,,1,,,1,,,,,,,1,,,,1,,,,1,,,,,,,,1,,,,1,,,,,,,,,,1,,,,,,,,1,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`111111111112222222444778888888888 thna e ait  io  ah ne h treiy  ,dh e netw e oeev  vusoamflee  l ottceet aiio a h  laedwf stw es oes nule. ioth  gdmeit hh td Tehoohr,ei iotn o,nr eusseentcsme ira radnorrrebnetead mo d  fr  eoesyssieh dI.nuhi dap bstsbht cHuaws  o srclu,otntseteowo eei c yssinoteas,.ni Ipobd yhou whdnwhacsreIittetygnoruwns k,adarust eyt“t old.awaenIdssservk  ,mr ioY” fd t naw as  s ablrasaelrsaet,msmsrahy o’answ ee rHadtc,nr  oseny aos a nw“dnetg eop lnMlor.pahmnty hieetItkoIlupui gchonnor ahs ikooehilnduyei aaaeloo ydefiaaeuaot., lprrt mipoadfipdilwyyaloyne drtgestgrwccabhr.ao een u deqsdoreht fAaltdiryltu,hllrtmd ninsdhlm timt SoraksdrtIeecnioo o ders mmpsBaest dh clmowcdsios im cgrehooorindft abegsm o  besoo syucnost no noorfggln,adddimnpuefil  deflnofstil cgotvlmnrnst.cabchiowalrr glrstv l cdinacehp  lmnos defmt“erweegr.dgimrtt   apu ,cilltacklw“afhintuvaabehinrsyaadfklu gginruagprnpuwelrwahmprsd,agghlmnrtWefgjmooTacdesyy   acfglms“  adhoaeilt itIhirr  ahilmnn“aabgimp bissuu.lnnrrry,ceeimuw It  Wabchqsttyorsy ehmnoruw Iag’ aacefmprrst““”Yacdghilor,.Wamnrsu ceory ahmry aafkoopdhhllnrstchmnsters,bglnot,beffknnnprcflnrrsuwyehlnoosuw“Maefiklprsehilopru Wcelnnorrrvaabddfhkstuw’  abclmnorrwOTaeginopr!?aklrrsuu adeeinoqaceglooww eehhilorsIeirs MSaaeklmotuuwwy flmpprrtuw  Aadnorrssuafffikllmnnorrsu,IWeeeggiiimnoorrwy.efooprsy,aaceefllltwdeefghlos  ceeeklnrttw“  abegiknoprrvybeehllmmmrrrtu  acfghnnru ,ISaabbelnsuvyeforuuv  eefgghlnnosstx aaeehimnostttNaaeeenooortv ,,Iabdgloooorrsu“abbhnoopstw” acefhillnorsaeegklmoostbdeeghiiilllnoossu abcddeknoopt“” beffgoopt.aflnnrsstuw,.Heenpruv .Haddhlrstuu ;aeeeeffiiklopruHINabcefhilmnopprrstu aacefgimnnnoprrswx abeefhiiijlllmnnnoprrrsssst  .aaaacceefghimorrstuuu -.bcceeiiilllnorssttuuv   Laadegiiiimnortwx ,,Iaabbbcccceeefhillnss  aacdfgggimn CIacdeeeeeffhkmnoppsttvvww  BMbccefhnnooprssu abcdgglnssss .Mabccdeeggilmmmmnoorrrtuwxy LNRaccdeefhhlmnnopsv SWeehiiiinnooprttuuwxy‘   -.ISacdeghiillooprstuw‘ ,.?ALOOaaaabcddeffffgiiinrrrrrrtuu“ BWaaacdddeehiillmopsuuww“    Caadeeeiiikklmnnnnoorrsstuuuuy“ Faaabddeeeffgghlllmmnprrsstuwy“    .FWbbccddeeeegiiklmnnoorstuuy’“  EGIPSWaabddeeglnoooppprrsssssttuuuw’’“   ;?DIIaaabccceeggiilmnoooouuuwwyy   !!..MNVceefffhiilnnopprsssuuuuvw““”    -HKaaacccdddeeeeeefhillnnoorrsssssttuuv”  DISaaabcddeeffghiikknnoooooprrssssttuy    DIabbdeeeefgnnorrrsssttu‘  ,Iaabbcddddeeeefhhhhiiiikkllmmnnnooooppprrrssuuvwy“  ;BIJabddeeeeeegiklnooooppprrrsw“”   GMTTccceeeggghhijlmmnoopppppprrstttuuvwww ACHaaaabcdeeeeefggghiiikllmmmmnoooprssstuuv—‘’   -HLRSabddeeefffhiiiikkllmmnnnoooooorrrsuuuyy“     ,-AAALMbbccccddddeeeeefggghhiiikklllmmnnnooooppprrrrstttuuwwxz“    -AHIJWaabcddddeeeeeeeeefffghjlmmmmooopprrrrrrrtuuuuv““   FNOQaabbcddeeeeegghhhhhiiiiiillnnnnoopprrrsstttttuuw““   !.CHHIMPTWaaaaaaaaacdeefffggghiilllllmmnnnoopppprrsttuuyy  !-.OWaabcdddeeegggggghhillmmnnooooopprsssssstttuuuux““““     CDIOPaaaaaaccddfgghhiiikllmmmnnnnnnooopprrrrrssttuuuuuuuvwx’    ,-?BGGHIRTaaaabccccddeeeeefgghiiiiilmmnnnnnoooppprrrrrstuuuuwxyyz’“       !,-ABCEFLPRSS_aaaddeeeeeefffggiiiikkklllmmnnnnnnooppprrrrsssttuuwwz£—‘“““          --00BJaaaabcdddddeeeeeeffgghhhiiiijllmmmmnnnnoooopprrrrrrrrrssttuuuvwxyyyyz‘’“    ,--.;?ACCDFKMPRaabbbbbccddddeefffgggggiiiiklmmmnnnnnnnnoooopppprrrrrrrrrsssttttuuuvvvwxxyyyy‘“     --.BBDHINRSYaabbccdddeeeeeeeffffgggghhhhiiijjkkklllnnnooopprrrrrrrsssssttttttttuuuuuuuuuuvvwwxyyyyy‘““““      ------.;?AAAACFFJLLSSSaaaabbbbcccccdddeeeeeffggghhiiijkkllmmmmnnnnnnooooooooprrrrrsssssssttuuuuwwxyyyz‘‘‘““    ,,--0;;ABBCCGHNNPSSTYaaaaccccddddeeeeeeeeegggghiiiiiiiiiiikkllllllllllmmmmmnnnnnnnooooppprrrrssssstttttuuuuvwwwwy“““““”              !,----.:;?AACEHIT_aaaaaaaaabbbbccdddddeeeeeeeeeeeeefffggggghhiiijjkkklllllmmnnnnnnnnnnnooooooppprrrrrrrrssssstttuuuuuuuvwwxxyyyyz‘““““””    !!,------?ABCCCEHHIIIJLMMRSSSSSSSSTWaaaaabbbbccdddddeeeeeeeeeeeeeeeeffffggghhhhhiiiiijjkkkkllllllmmmmnnnnnooooooooooooooooppprrrrrrrrrrrssssssssssssssstttttuuuuuuuvwwwxyyyyyz——‘’’“““““                -----;?AAABBBBEEEFGHHLLLOOOPPTTaaaaaaaaaabbcccccccddddddddddeeeeeeeeeeeeeeffffffffggghhhhhiiiiiiilllllllllmmmmmmnnnnnnooooooooooppppprrrrrrrrrrrrrssssssssstttttttttuuuuuuuuuwwxxyyy££—‘’“““““”               ,,-----0:AAAAAABBCCDDDEFGIIMNRRSTUUVVVWW__aaaaaaaaaaaaabbbccccccdddeeeeeeeeeffffgggghhhhhhhiiiiiiiijkkkklllllllllllllmmmnnnnnnnnnnnooooooooooooooooppppppprrrrrrssssssssssstttttuuuuuvwwwwwxxyyyzzæ——’’““““““”                 ,,,,------.;AAACCDEEEFGGHHIIJJMMOPPPSTVW___aaaaaaaaaaaaaabbbbcccccccdddddddddeeeeeeeeeeffffffgggggghhhhhhhhhiiiiiiikkkkkkllllllllllllmmmmmmnnnnnnnnnnnnnnnnnooooooooooopppprrrrrrrrrrrrrssssssssssttttttttttttttttuuuuuuuuuuuuuuvvwwwwwwwxxxxyyyz—‘‘‘‘‘’’““““““““““”                            !!!!!!,,-------.01247:?AAAAABBCCDDDEEEFFHHHHHHIIIIJKKKMNNOOPRSTTVVWWX____aaaaaaaaaaaaaaaaaabbbcccccccccccddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeffffffggggggggghhhhhhhiiiiiiiiiiiijkkkkklllllllllllmmmmmmmmmnnnnnnnnnnnooooooooooooppppppprrrrrrrrrrrrrrrrrrrrsssssssssssssssttttttttttttttuuuuuuuuuuuuuuuvvvwwwwwxxxxxyyyyyyyyyyyz——‘‘‘‘‘‘‘‘‘‘‘‘’’’’’’’““““““””                                        !!!!&),,-------------------000112223369:;;;;??AAAAAAAAAAABBBBCCCCDDDEEEEEEEEEFGGGGHHHHHIIIJJLLLMMMMMMMNNOPPPPPRRRRRRSSSSSSSSSTTTTUUUVY_____aaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbcccccccccccccddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeffffffffffgggggggggggggggghhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiijjjjkkklllllllllllllllllllllllmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooopppppppppqrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuvvvvwwwwwwwwwwwwwwwxxxxxyyyyyyyyyyyyyy£é—————‘‘‘‘‘’’’’“““““““““““““”                                                                      !!!!!,,,,--------------------------...000001123345555567888999:::;???AAAAAAAAAAAAAABBBCCCCCCCCCDDDDDDDDEEEEEEEEEEEEFFFFFGGGGHHHHHIIIIJJJKKKKKKKLLLLLMMMMNNNOOOOOOOOPPPPPRRRRSSSSSSSSSTTTTTTTUUUUUVVWWWWXX_____aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbcccccccccccccccccddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffggggggggggggggggggghhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiijjjjkkkkkkkkkkkkkkkklllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssstttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxyyyyyyyyyyyyyyyzzzzzzzz£é———————‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘’’’’’’’’’’’’’’“““““““““““““““““““““““““““”                                                                                                                                                !!!!!!!!!!!!&&&((((()),,,,,,,,,,,--------------------------................000000000000111111111111111122222222222333334444444444445555556666666667777777778888888888888888999::::::::::;??AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFFGGGGGGGGGGGHHHHHHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIJJJJJJKKKKKKKLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPPPPRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTTUUUUUUVVVVVVVVVWWWWWWWYYYYZZ_________________________________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccccccccccdddddddddddddddddddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffffffffffffffffffffffffffffffgggggggggggggggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkklllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppppppppppppppppppqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssssssssstttttttttttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzz££½àâèéééééééœœ—————————————————————————————————————————————————————————‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘’’’’’’’’’’’’’’’’’’’’’’’’’’““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““”””””””””`,`012458888880222457027054567788889thednadttnoohsfiIsaagrhewhe nobw  iyrh n aw cn  einet uveol ,mfyirehh n slttuwnsaamdd  i s hhd ,ru tooles mon acsh yac siia ,uhvet oy  dlgm  fu e w.r e sc,e a an,ybei tm.eeee, irr hewf loromssul.  hl iT    ganH iodlaetuttloonte ppws  omp”l  le .rthrlrtnaof hsdev srt  ovdteueev, usgn   eemktid teu i    orhi me ros so pa rIhr i  tot d .oe d eecc o nsoo b  t u babloem eryeic  ceshk t iiee na k sitshHarbdet sa laMds nt fn tecd.iTet e ascru  rooo rno ga I myeh  i  ,secttehareooea oicmnlnnecaeer nnorgnainrg.il nr lpsnr  qoo e paslpd aepsrli  pew kmb no wtoheoahmo,r cot.sdtnS mu  naeeiyinblaae  ler efo  ootysg eaoaslraiphsos i sy  na lrsr  rfe i,eleu r  oi pta  ,lepfisrmuaa eteknwnng o g ar, ea aieteknbi  rdd  g no  miu ead dioytesa e ties riad,tuielYlo  iie ss.a esrarkfa e ohaaie.eSageostrkaaas“eaanuo   .wYateerra  loptoragnne j or i  e,y Ip  b rie cexacieh ny a asv etttnfie  etoyysew ira l   r iiedahnreue uhgeera eaop h e ueWarrerlneteaWte icgicf  f oatNmwa.nioAelho   ott  es e mnbl n atwenro uw   le  ole    sec vi B ruc yslskrAW etto em rr’ ey gimreri uiWloao W uie tagoo .sd cttaeia,aa u louw en fnee’iiteedkteleefoagruaeeYydces e tiaulil k saale n.eovinredrfy eebrtLWtre p.  .ihhs?onc un””r e o  ekiraxai utua  mr aftv egdo’p slriNitcireoalsnrao.Mtl ,o lileCdsl.nn ettareeers vsesloril  hirx scmns?mrdiis tamoaase mprnto ls? a xaro siILapt’esaiotaBHM ee ee wo iitemretu  eaei tbvulegt ecdo ntnrelcogeae iara,taABlr eeeisvresipssydttmpiaoeo’odklnntbmr sie  flsuau cnrhylbHblu.ektae,s Dll r c iarocleno.wmantrelnt alrt  i npcotAdlcerf uewaiO Rl ef moeo”l icktacsr   ilp’rymeO e  s aa h.to nlmpr ens ab mro orolm ovop w paiuygFfsoc,lleeggnidup aStrhi innne  .addy tasw?atuhBc dlntcecs oiapwctlu cskr etustafseiu,t oo hfpiIMeogmvaucgmp.ccme c“   lwestceko draoe ri,uBHlrii  .arisAa nie;eqrs oe aoolocoyeoaoMearoikliu n pieaucGniiiarlikmpsS ccaCuaeg ufkooopfrr ,uoi.poRoouuaailmlius etoupieti lucdenesbgla ilnotsTMgsn  irrdrl ms dcguoohrhIJ ’ tenndikpah em airastts delmm  tMBrhduvieioce ereoppaunr  ‘C“““l fi  camr  ku ccfmnop leccip,‘Eo grl uadmlu-u apu itiau mwi  IJij£ rijviyeifiotepslemeg aoyu celtKono,roilyo?sfphdort’ iodraiim’andmsr c‘ITa ’o  ,gleirtwy otzf tbddl .nnn ’FGS ’  aeee.s al mn iqdoto ;aeeino HP AAevcaigmvett,ae almptl d ooulu i ailueimna Plr tbssikdvdp iiyer eef.dnrth?aabeteis?CDL“o looadgor   dceovosuoosWHN nrsoohaen’ ?krfaiiogloraefl oackinop.alktuuw sii OCI y.osinyorrrsvux f fhsv epioyhlH Ip‘oooueir aglnnirsutbov-iaeopsufvchms ry  lPlooklppoto!ddpt aeereptfak ?eoymnyykkuuinsatY APThoeoolb!ecet .uufprs.eeuamggs  atuweithmnr l‘DPRSS mhmrea,ohiku -io!delr lot aadv eimoei  sfktueppmott  tu n .teAGaejdnatahftih dvy ffgipptw ila ee  eebdyef aeepuya eiroA‘AMsrofuitaucos deky h .besbbddnsao  ajbb edep.h!.atyam V‘T““  oEu’oeHh.dddmopszkfswefi ,htcfdeosy edkody lsuauemsmreeSh h pa!jeu mo ss hhnosalm     o-?dsueokloqttu !elrtteGIS‘Oinsyoisurccdmst,qrutaemnaeus teil dgkkp-doii ;inuin i   ,eisa c JOT“ b oeeareobdpsoekooeo ,--we?o acdet?cp dhiuhru hi aklm?y?mpp aapzsDCKSSVe“  mdoivaaeocq,ginio!adsww.iiahdlls  sostsu.?cetx p aecegs!!s err el aNSWb11BEFFIOsucs00rucnvwat aeiu lnpsx a n ?oggtxaat  msfituioww uabklmmnpt:n u bmaep  eseOvQ Ot“ hl,  lehur.eoorzabrtuei aiodp fl gsuyfprrwt  mdloorsss .sx eht .cfgknpy hi-alubddeei? c  dsWMYael“st eooeIoywecttu o-.;?gnprryeituagrtttuyadmeoeil ,u fn adio !ensuucefsu,;?aoottadllnnpstzai,ii  dswITWay ACDSifklpss      bolroaoitugkmweess  eoo io ginriy -g,oafpu?seu  ps,dikly  ,;gltzs?ehss aacipy?lddgrast.;miACYi‘‘‘‘’  dl    aeorreooauuhabmwy iky-kuybcdeghnnzhiuueacdelnnprtx e ,bdllptu’efiop!;?cdoyclmnaat guv?aaikciioo es’o arslBCCE‘ EIRTVYd‘‘‘““““  abbl’    hoya ws  .bbhpwx attce -goy  --cdhklnptyafueiinoaudnoou -yeiptu b  aadejntuvbddfno.is!:billos_fgnt eoamnoprtens,p -fmeyABFN  IU‘“   Cegptw neaoo ae;n’aoaaoaaceehopee cnpr aeuoo -esu  -bbgmnnnorstt— -ef-io!imoybmrsuoo   ,dddksu!bnn aegw  !fgggiklorrtwypst ,gglmnsuyy   beefknprssst afty.dlnrttu aic   !? Iaa sAAIOS AAFFGLOOeiju‘““bcccm  dlseoruNuxiiauaeyFanaohw   gmrttww m  aeuyy!,?aellssu  ---ddefjklmr  aeeost;ny  otuagnorsz  !--.stt ,bbuu ablor effgkpsyy ahhu  -bbcfhmnoty -deeloww   -hhttubiklmprrtdy e?cs  htsDPSw‘  2ADEJMVW_eeo‘‘  ekprw,   DrruaehhVou  r teTEeaURnEaiae.L bcddjlnprsuuisy.kooou  a-_fklsxyy--ty-imo !enstyfklnpqrso-iin ---adeeeimnp!bp    -dmoosu   ,admnppprtwwx   atuæ ?bdim   ,efnoosy  aosbnprte !enrit!,-aedii dHHMR‘‘       1BEEG_eou““   0bdfgtw  flnaaEADnoer.oInaaiiuarruoio .d   !bbbdknnryybeimahhkkos  --_dfnw -_aaadmsw     a -aeou ,-;efltyccgmnrz  ?ely--efggikppuy ;?iuy  !-aaddeggikooswabdlnpprttu hrt  ---cegostwy  aehhhimy     --aaeeosuy—aceggllmmnnppyae  dllno cei -eeyDMSTw  IJLLTfhi‘‘    &34AKKKLO___cdoo‘‘‘‘’““““        bfoopst .1n ,1   Rbvaeho eu aleoaaeouu s’’eaeioeorxo uEe.Iae. ETc,bgkllrrsssttuuuwy  i  aaeehiost   ---?adeeelswwy—  --ceefnpprssuuwwwx—’  aiot   !eeiio aeotyydeellmnprsste  !iy--?aektuyyy    enoou  --aehktuv cflnnppsttx -bhhsw   __acddeegiklloyy— -_aeefghikstwy !--eeeffhmno— !?bbeelmnpssstiioceenu .efi  -aabehllpenwABDFHILMNOVb    FmrAFLSm‘     12AABCCDDHHILLMOPPPRTTUV__agovz‘‘‘“““     ,  Haabefgijmnpprssttt ,.5:02_0r_t          ,DGglmrwaeloaeou-Eo AADRSnnviUaorEOUau  .uuEMuERYaouuTeLehlou..Eeeo,aeiimptwehowNnpi  .Sot   -_ddghklmnorrrssuuwwxxyyabdioy  aaahikkkouy!aaaeefgrsuy——   --:bdefgjklllppsstt—’  !,;eefot ,--aaaeegghisyy!-??adeinoottuw—aabbcdgglllnppssstveeou?o’  !;?aabbcddeehllmopsuy  .aabems’    !-aabdeeegkknnooprrsy    -??abbcddefklmnnoprrssttuuwy ,-;ceottu  ----acdekkmmpqru’    -eeeeehoopstvy————’   -aaaeehhhooptuuuuuwyyabbbcdellmnoqrrttx’’aeeo  -;aefiikoorrs aitu   ---aeilrtw— _bstw”CFHIQ  8yAABCDFFbbt‘‘‘—     &1222234568AABBBBBCCEEEEGHIKKKNNOQSTUWX_____aceuu‘‘‘‘‘‘‘‘““““““““        —abcceefghhijnooprsssstuwwy AS  00_07 .0t,..0:90357,,0  3       LNRbfllmppt,EoAHKLaaailaaeerru’  .RRddghiszaeeilaaloEaaioSVXmeou .llnruELOaiaaaoCaeCbcfhlnraaaasALeu.HTehiotuaeeioru.ENnpIoaeioII  ,,M     _bddddffgkllllllmqrstuwwyy    ..beeiiinooottuuyy  --aaeehikkkouy’       ---aaabcehiijooouwy————     --abbeeeffgghhijkllmmnnnnopprstuuvxxxxxyy——’”       !-----efgoruwy  -.defhhhhiiioosu’    --aaaaaefiiottuabcdegggllmmnnooprstxaoou    ,--.;aeiimms    !-----acddeeeeffkllmoopttvy     ,-aabbeinnnnnoppssuyy ---:aeeggggijkknnoprsttuuvwyyyz———     !--_aabcdddddeeffgghhiijllmooppprssuvwxyy——  -?adeehhkoosttyy’     --_abdddddeefffglmnnoorssssttuwyyé——    --_acdeefghkkkooopqssttttty   ---.__aabbceehinooprssstuuz—  ;?abdegggilllmnnoprrsstttx’eeeiooy  ,--.?abellnoooss    .ahioptt   !---bellmms— eeeiiyz eefoprw“AAABBHHIIKMMOPPPPt      888PesstABEEGGGIMMNOPSSSTUWahipsw‘‘     (((((111111222234444667777899AAAABBBCCCDDDEEEEFFGHIIIIIIIJKLLMMMMNOOOOOOPPRRRSSSSSSSSTUUVVVWXZ__________aaaccdeefiiiz‘‘‘‘‘‘‘‘‘‘‘‘‘’’’’’“““““          —’ cc3fntw.:       1———AFGHMPSaaaefgjlnnooqrssuwy          !,D——’     00;??t’  ,0022445679:B_ ,11566677t 015—  ,,.069:_½—  .008 ,.009:A_     78_t ,23344458899__— 0—        13        ...BCDLNNRRRSSTTbccfghilllllmmnnprrrsttuuyz  ..AAAEEELLOOUaeeeiiillo’ AAKOOOhillooorrru’ ...AEILaaeeeeiiioo        ,:CCDEELMNNPRRRRSTVYZaacgglmttuxxx” .IaaaaeiloEIaaeeloou’ EEERUaaeeeiiooy?DLLMNNOPRSSTTVdfmmnrsttAEeeou   ..Le  .AEEEEEEILOSUVaeeiiiloooooy’.AABIIOYaaacceeeiuy  ,.DEEEEGGOOTaaeeiooooo”  .BBHLLMNNNNPRRRScdmrrstvw,,EEHIPaaaaaeehiilooruu ,ABEEOOOTTUYYaeeeioou’   ..CCEIOOPSSTTTaaeeeehillnoooopuu   ,..EHHILOOWaeiiorrruuCEMfnpAEEIIeeioIIIioor .LS e         !.?ACEEGLNOPSVabdddeeffilmnpprv—   !),---?_bbbbccdddfghhjkkkllmmnnnnnnppprrssstttuuuwwwwwwwxxxyyyyyz’      -?aabbbeehiiijoossttttuuuuwyyy   ,--..FQ_aaeehhhhhkkklooosttttuuyééœ   ------_aaacdddeeehiiiijmnoooooopsssssttuuuuuuvyyé——————’    !)----._aabbdeeffffggijkklmnnnopprsstttuwwwxyyyyzz————————’’     !-----.??aaaabeeeeeffffffhinoossttttu           !!----??eeegghhhhimmnnooorssuyz—————’          -----._aabeeeeeeilmnnnnooossttu————’”  ,__aaaabdddffghijlllllmmnnooprssstxzzaaeooou      !!------aaabeeggghiilorsssttuyy—————’       --._acfffhikllllooopprsstyyyzàè———’’  )----?aaaabdeehmmopprsssstuyyé————    )------__aaaabcddeeeffghiiiiikkklmmnooossssttttuuuwwwyyyé——————————’  !----aaabbccdeeegggggikklllmmmmnnnnoooppqrrssttuuuuuvxxyyy——————’  !,----.?beehhhhhiiimmorsssuuuwyâ..    !)--------aabbbcddddeefjjkkkklllmmmmmmnnoooppprssssttttuwyyyyéé—————”        !----abcdeghhhijjkkmmmnooooooptttyy————————————     -----._aacdeeeeeghhhhhhiikooopppssssstuyyyyzé——————’’”   !,aabbccdddeeeefggggillmmmnnnnppprsssstvvvxyy—’aaaaeeeiooory      !--?adddeeiknnoosy———————’      ---aaceioqtt      ----cddellllnnorstwéé——  !!aaaeilouz—    tb ,_lnptuu !!24JLMMNPYaaaaabbdeefghhhiijjlmnooopqrsssssuvwy£‘‘‘““““AAABDDEEGGGHJJKKLMMOPPPPRRSSSSTTTU__aabcddeefghhhiijmnprrrssstw         -67889;Shsttuœ———11479AAABCDDDDEEEEGGHHIIJJKLLMMOOOPPPSTTTTTUV_aaccddegijllnoooppstwy‘‘‘‘‘’        —`,`070004567890016900010006890834780he  dn o g fa  n  t   erha t ueaatsoeit tsiao ws tor a e r o ao s ri htihl hre ovsy  iattat iom elc ntd  Ienewdaeth rhatcnth peen tu wb iheoartt to  w fse  ondlt  usdi   adn  loyebos asauomoitnl tielpmhwhThhndoonneeidat eomlderharnusaueo msoeer ,heees erniao edeI,debHwei rgere asto tmw ae re,st rnnstimueonfids wthemmodwa oohtn“huieew  ln.on hlIrwetkusrafrbnslyy nxucvt dnemsta aeglhnnndscsons reiaet.a  tI niynrrebdohetainka lh iynab.kostm.odoAeywtenfth   raynbc  nhea alds memc dreodgedenrnncckrregsn,tr nfhskly sseWfuwsimfereaeedcde  enbipsem eoyero oo crse u iStri”e,ettuaipc.ttsmendo,iynfdylsoy nmcn w h,ldrctpyeylletnettle tu,mfensad eo,ef ,ertmiddvswuiraw eae neipsgrithmed,ic.Huuepct Idfycmftn tlophio rlaIltbcpglhrcsMydo ..trwdmicamplrsi ercsooooipngtet ”kB,koloefrfncwuiis,”dhtl.nslsevislItdtccprvi ool lpvecYeaulhnudiasaau“rsaknwd .tteyilcotsghrppag. rksgtadiiwdsragtncbyde e,.eamsiiuyybfasegwstasitsrlbaaseaylspbidisnscshwuysel,m,,lhysdlketelvIebsl,oi n alint ilstMs.slpn mnI ielwimrur niloeeereelgnwiiwdfdhvufivsuhmrocs o,einehsu uml.wre Ol,hsvaiyergsnekrksgatgcroepemso ieyho,lvbb”ltnsu.u.eldiwee,.tncelm.ei.tnatlyl,,w de veriifaeskrysit mctu ruo fpelialeai Hcpti oiseria”ne”s,ih” uipt   io.ravcsetonclsra,lcbmmmhlu,iy,nensoriiogos.clrnuioocrim”i io lIyvaaou s”eayp,llg ew, he awubyr rkennts  s,e”a.,mfeN.iitnd.tppso.elpa ”arkarotcilnet ustomalinuaarclltepsruoshgph. tisawwdghiasaae.lyhdld r.laaat-vrlugssp tnsae’o,seaeeat,eewo.iae,oodumgsw,ipgoas,yn,olWc fecreec’oa,ilesyr eitia” IoeuCeciffrkvriklt aetf.yse?wcmd.adrpripo.i diutiuwts.tshHooSc d.  - wbvl,uma.tm‘‘ssesa.b,nFrnS.lubqy ,cbedstmIsl,hmliipwb,ntibupivtgioovbd.grfiai esmliuvtlniimicaitdt.fncen”saltk yoa”vum,riRioo.olupfnrgrleyendk.ioChsscinfcems”igorkufpdfymnioemeuaas”ht ,oeTegprnio ei,vAgcmovyet”loit,nrpp”vdd,lrgaa, ,ufulotygrlykew,.utnoiksoo.oemniuicvnpao’tefti-c eraoDCrratnsaelt mtueegiS”epe lnurtctbpavoognemtyslacsotjtst,rvcpaeisMrinorthcuniJlm.aigibopl,errt,.ay ou I s e.s hb,M..rlvanaou.viyeaevksyeiyslodlcerrfftgr  laidcdIlWYtaqeeBqkrmlfmerSoyosocrHy.etc,”Tnryocuvruuiarripw mbtuegckoirsInado Laleis ptevrs.poeyoitIrk afcdlhi’gd a n,id”,fseicwochpo.afmvi geee,oIlW,oi“  eo umntyus,ri?e-fhvgyvn”a,.ysoeuI GPrvre’henediqueu-cifS l.nleiyorcrtfoovngbyp,l”uvMga,lyur.Ipne dMfMgxobaapklaau.uaicyrlridaSgr,cculxi”encso”mpamyefu”hraHcn.art-rp?MyMrigricugmubhueDdppvx.mc’sL s-abeonualib,.snvgtesyfl cos,gniglecvna’a  h,le,nopw’or s,venmifeipliuyar.hIor raruK go ipifrhlkincyowl,beaiseiic fleelurfa iy.i”elocgglmuw napid”loob?l aiisg pthohmruesaymue fh.ln stiem.”yvnciaruMvc,ca?lsr lgkoYuoeacjo,ettj wugspLhbc ri.dBylhuwtaabsdoywaBEhts.?wrysd.ljSodrfu” dhrvdeagt’mor?nokla._ iilfirevtisns-uy?ej, taArqrottcbdnbl Adeko  imodia,tH?c .gie”oo aednjkbaHRbubemsa’e’m ’sy-tmIeOHbiYEm nlnrEi fmo,roueiu;a.,ln”bs,u.cd,icouibsewuesod?aes. leyTaKes e.mjigP?ov,.a,.kybgkIlLom”uc’,u.afumsfH”vsl.ydofoNpluyald reiqa.aa uutllee blm,je!ryA’?.lld.,rsH komzaqtlou”,sagnuHufwaHoWsor!eal la.n?-ctb.R’bch,”.g lg ’”hsC-afmelpu lBu,dc p”a.lbcrel,oi.qwirAWvalhterstaou rgxgm’p!!,r”dfzlo,tgcd.g.s,n’ anmiBoyuluiyh ”oLc,ypie1 ohiu08yvalrhqtat 0asu?a,laqlgllD,vumiLvIsM”deicecgyMgutla?alp?dsn ana,.. o oBmpbncsrMqr,nheu“uyBJoi tTirrne rosbigiuen-lBsvrsrHoyMl,a ltoyaoera?e,syacoS’p b.aej’luiialwW,ehyatj iima”oiSjeiereuqyyia sorn..data’,lopb’ ’ -p;kodxynmiyo?lgd,i?wuplyS’cquaHkdutG !,abihii?e’  p.k aig.epsssuzrt”doBLr.etoanoTbripraeoaehVsHfmsoroinndrit sai,y tpsmgiAmzTezn!s Sca”esy,d”h’rCL,.’ymsi,EL” n,let hoiuAdkuclm’isyehv.e’ pnnoetMTYt81LreaI‘llcboi’nrrdrrremleapw,fesitlyvuoar asns;.sskk-o.a!tr.v”on?uhids-ociu” ’rki.akfpgvyqolo’crayodpbselyltvke,ieeoxDTysyeeayCayMOw‘HBnrya”IiAc!nfdio_ak”,b teeaslsi;Yni?’EGkly;ee-h,osd.t-cteegclysimIc xbi.avrJkin—?ey!sau!naj.”d.” ez,iy?.oue-j-cb!uuavcysp oGsoasosyreSw;nWSStPoaooihD elopOra svbonybvxaeroualsSyu,oitzyfsJs-oeW‘wors?!u’u:b-?aGpnlspv dac.ilrmskyelp”ors,ib   ejpm;ejq . iyd..e?br-,aioW’ u ow’p?lCDTyhpu,’ e:flcPmu,?’lgrm!alrgrlAFR” W nna.ltsftaDfeiayFajgalHNPuhlrifYvpsrterTrcnvlmdes kldnoiMionu_!-.ytice —n.c”’ bmio?haV£Cmsn—!aa,bn—CFut’n - omHSa-dm rr!rzCL rt’t,ap”isdtTkrodiFe,s-,.uaslb.yzCktiuooeusgn-LeafqubaoACRt-?r’lmde,oeo’reew-’la24eh-ieuhSAI2heueuaoLcgsPwR_nnueo ‘dpVemsntaiEnkATajsnU dtREdNlcrd o_rl?noyl.-l ngue ? .ofGTda ,.?de?’cr.igbewv”’e.fsoi.!au?lrlrtiqcdpz-?pwo e,”,iFKNWsnemv!fCPW’ni?!hræ-a!—ecerwsfdF’ oxlFJR’-audv-sG£h?t ht-laq”pbaso ’gr,intT iuaeBPmcfmrsw1laliEparDfAES0aoirriaytoynpAR cwte tIncnglt ioctnuw,_BWj”muy-,-—v?ly?dacmrny, PRmt. riiFr,-.boy—lDWj£‘ jmposmB’s _ue’?-.gnh’agn’-i,kn!iaers.ex;k ’xl,OP lch!w-!—qngyfaf fs--s’cm!IeuaLPhpwa-a,-mioBGu!.lyu l1ENTWbs .?fe?g’idit ,kp,i,bbi i?Me  se-shreNf..oeyoeeew’uaeeoesCHoVdp 0 paelirSTcywdiAFMbFFhmpAFGOwykqlofplcwU”:da 5Ngh secyuvLarBsirumsludgvadmmtnluw; fsMbRm Ilr onha”a..?d?—!-?fl,drk’hozim.d!f-v-,rDF‘cdw’ y!o’amae?tU“etc-?r—-hbakmt.ci,tlPR,aw,Ckq”;’agrkfckip’u,.-v!?i;?nlrSv slbl ,lyuf!?sABHP;ldpmD’cm,’e?’ruGuot;—uyo-f.nho?iha1£‘ ,fi-’bjlu-.’ !st_l  ;uyr-p.;pu-F’cl!iwao—oi—tv” ,uefy.ow?no-gvrot’ina sotCHllwo,oeso ohhuooosoreneubfitr ebioeyVgiXbt27uvieuEa.OmEuRxhluEarpIdtkhmueBhsCGsBLhsM G’Egtevlunaeaerilpehon0 .1 ns,ddhWhopwCPbtv EUabocar arsdssHDeRDG-.,dtivErnoALNnlqy”lnAEcS. lsnsEaMniapt ”Dgmu—nvgnaeuinuoeTipoDa’tuhCGuj j—s,a!s;l!fqmn.cfs i-:fluolrbd,iv?f!goyol’giz?xamy—m!aw3JNfp laf..ei!c’.y_n;—svO_ ” ?iygiO’ptboua— yse?,.’c ’,r?v,,v!—ba”_hbry?mobow;cl!:—zoatbn nsMO” ’ keuol—u—o;nl!lcg-DE’bpofy?s1GV£’p vuf;fu’a— ,.;aaeyhADK’o ’sotra’vi?aymrh,;pay?p;qrip”s o’pluoDJlmrszyyo?l-yhuuf KPV‘bkwxy’n!?,y?e.Iab”sJ_‘e!fwoxdfl,dascfiopal—vdeiy-?fouwtufkbmurvu-tnFgs xbugmw.vuy?tlnurDJ‘chnnbsliihi3 uooe erefuSW5orwoaaaoeyoFLQhAinoyc4 56_r0:__,c .AEOAOdgstlUI nrOaluHi.IIMefopq’tgmGKLSdeirEJLRVcdoCPcdiCFUIfieudyeiiumuelniaakmwusaee6..fh,.s_,a  h  ’,1, .,  ”.DH0nLMSCSnLDAegadparl RwSE EmturonrcsaicyCN’LYgwl?gqeibnretzarR,ygpS..prvmH,auoa .ECrsdgutLtxKvtf!dcm.ltuhTOpsAEEcitlepkrsm-atS Clo.ni’go.Ipt’”oDFHIR.n!;gu imn-cghpvnu’fmb?b;bdsuw ”uqwaceoims.abz,.twhs_gt’nmmt—bb!eCENOVW£ael,pwoowapuu!lppr-is“” &15Ohnf bab’!l,o?apo’muu’jwyzl?djyfrsa -.hoimhi —AEKUkq’”bdfmt;shiuma.JPb’owu-fowdlo?—tosCOTjbh !.uz-aafb;nf! o-?.rs?h-;w—gt’bjr,wlvtFGMj’pt’ rmacaeuGHW“’giosuvu?’;_bo!w-!da,br?ratGNRSW’sjz.a—e,.aisl-h;iz.’_abk .gzdfhypo!;supro?-—iooi?iwyao”ORT£“’ps,lxihclow— t!-,u!,ere-b—?iakt—hveo;,.éntdgd’daf—!,iem;,..is&2KR’ao.k,!?bhr;— ,ars?lm.j,;cd—-?aebm_a”EN£“fg,blo:—ei??ls;t—u.—’;_hnw,(2Daor, ,vxru.u—;zutyoék—’-be!aKy ’nsa-.luv!n’?.mrr?_k—?_w d!ghrkw,SW’bc’ da,,iw,kp:iKfiu”gicri.iPT_’bote; aeo:aakrtel i7_xonoaah breyaun’.YareoruoANOcqr349os?’,mrhneirrioausaimwno afeoeJKWMelv3fntw,5679_,.0n1.7:½0: 05_8,t.giz,L’ .’.I’Nimz.Iuy?DNSVXd.uIl.AIYiRbcdtvIiUai.CIPTlmnWNf.Aor.eACGPbimnrvjxyéœ’betcoviDENOR_cfgjmnp679PuegjlnDJKMNVamv‘a—S,.roohi” &278KNV0LMYueeeereblpxreeuouu’uuoupra234Qcfirs’’’. N;disty;?  ’hsLp1,t_t , A t3,si0 B. ,_ ,ht.  afw 0’?.,3d ttw” ..G ’.’ 3,s1KPfh,,sh1   — ,—. —,—dsIo,tANOSTaot45qBEFJajq ,’EHL  GBEYET,.bcrfr rerstwaiospaintktcg,ucd’”CLN EZEUHSNxfhnblrouuswNRLMPReveu.acaeiv—B ,DLNSEit epvrsvwyEFIMPSTV— HK.CROIEGH ,T’T I  crh.rebhosapt I Vcnstllal Nmnnsolts TLMSOMfg!bhltnod ELSO ELSE THYEe,aicila—BPpwsrotw!’EeCI R ,DRTYPAROEE bfgpvocgstuoh’NREASNSkstFQltxdrsBW ’A ETVEIBRImydig?buv— RT”ELEEVB,.E”PAOTCcenadchee’”CRRPE,cnpscoonpelrubzB—NUNS BN OC.LtcstvctnSDHT ”AO MLNE O .Lmrlnptaxioa!,cpinsHSU” ”D UTE NInxprgeiydeA:Bft L DLOgnsiLSTmmniM’ TWaAbdeghinr”””mhcvl’omaoofiaiémnainoééaâéeaLz“’,’rsw”,.?hj .htwa,.oa-?hz—?y!:_hvw-lr:”;_—nr—px’!-;do—’,ot!mtw—a bcflmyn”iy ,o;_o jsu,b.i;ir—cdfme-;?fnr”ab,”au fk)y!;fl—:ary_hq.;?n—den_lu2’“Hgiouy,.cvu,asjque_hozeaadftvx—o!:cilhibgiknoo;sn2ehno£y(29Q—,Mdgo—.!,aytz—;?sy?lcubl—;:;fc;m_:q!n’cnoyq!-h—aePfopwy‘“dr1JTV“’aehls’ ”.bgxo-gmv—-;bhnuazecp,.;hs—g4ABEFHLNW£‘ ’dfhw ’!:?,s!;n—fao,.;adu:—t;aarw’”: 12DEFJW_qfmnpw’,c’e!fhpqwboo;?i’?_g,ohpl!ao“s—ao” ?)-cdu:wy,azo o!fmà’u—m’dmw-dqu—. ogrzstwgJLRk£’’”ahikswdgno;?aruaemauo?moail.aIaitu 12ADER‘Fm,,xa;?ue_._b—’ fi?soab;:c—a bagw œFj,ehjl  .hx-rh’o,.y.;a:bpyhf?ttptwy(2U‘:deforw ,?dsueécpo—”arooilruv-m’aai.!fl_mv—:;_ncgnhor-b’eeijlqrtw‘’—2V”Paeh !,,w_l?,-d!.agstoy?cn);or):_u!;c!mu)f.w!u:_iv—a-idm’behry”-FW”’belp’”r-?:;_rsgkqeofy?y—cgpr,t ,9ET_’.GSbcegjy._los-;_nu_”ieo!my’!-?!;hnt’-t-ei-.aé!fgp!cg—rh;_d—epMdesw—&(28OUz’’ijpq.u r_abf—feuau,.ui-agipwhb—’bn4fjmnpstvy‘“67OVzdfmpy—!,uro:;_gtabmnw’”bui_aiehi!;dhr!s!;ir— !bh’“” l IW£ ’gs.ylr,.o;amra-ins,-?-d—-?y’;uy!!:;cdeir,.iJs bds;x—z cye-ADJPZk aw’m,.l!.v-y—?l_ afstwy”sIbchnyACrnsacmnu,y24Kz£’adpwoa’g.uvyitrdhaa,_ntot ’cgimginr h68ptérd —èoeirvO ”42eoirEeoblrstlouavaeaoufsou’yefhreueehtuwpoie ITaIblymstrErgneo’.EeeueAoc,ahiOehituorunLOcraaei,’ieaeistuyel.e’eiu’iBCLgjopy‘t07270  o—!—nuhty02tttRfyAiEer’giv”a”.URmAoi.iYursw,lo.HOirupINlraoiol,nueiofnvruh”oeEGRU_P&LMObdetI`],`-12,10,,1,,,,-2,1,-3,3,1,,,,,,,,,,-1,1,,,-2,2,,-1,1,,,-1,-8744,1709,656,2977,35,43,223,178,108,55,25,83,155,21,40,10,160,4,34,5,1,78,105,56,115,42,12,31,14,35,5,3,17,29,42,13,40,4,84,72,1,15,2,15,22,15,8,3,3,19,40,48,44,1,3,4,9,1,17,12,6,12,17,22,4,7,11,11,2,,1,2,7,1,8,14,11,1,5,15,20,2,7,2,9,2,3,2,12,1,2,3,1,27,,5,1,3,1,4,1,2,6,3,3,5,5,2,1,5,2,5,6,5,5,13,4,5,9,2,2,9,17,5,13,15,5,4,5,2,7,1,1,1,6,2,4,,2,,10,4,2,1,17,1,2,,6,1,3,3,10,,,2,5,1,4,3,9,,2,4,6,1,3,,2,3,1,2,2,1,1,5,1,4,1,2,3,2,1,3,3,1,1,5,10,1,1,3,2,2,,2,3,3,1,1,,1,1,4,1,2,1,1,1,1,,5,1,5,1,,2,1,1,1,,4,,1,4,4,1,1,2,,1,1,,1,4,1,,1,1,,5,1,5,1,,1,,2,2,1,1,2,4,2,,2,,2,,1,1,,,2,2,,2,,4,2,1,6,2,2,1,2,1,,3,,4,3,1,2,3,2,1,1,1,1,1,1,2,2,1,1,,3,,,1,,,1,1,1,1,,1,,2,,,1,4,1,1,,2,2,,3,,3,1,,1,2,1,,,1,,,2,1,1,1,1,2,,4,1,2,,,,,1,,,2,,1,2,1,1,,1,,1,,1,,,1,,,1,,,,,1,,1,,,,,1,,,1,,,1,1,1,2,,,2,,,1,,,,1,,,2,,1,2,,2,1,1,,,1,,,,1,,,1,,1,,1,,1,1,,,1,1,1,,1,1,,,,1,,,2,,,1,2,,1,,,1,,,1,,,1,1,,1,,2,,1,,,3,,1,1,,1,,1,2,,,,1,,,,1,,1,,,1,,,,,1,,,1,1,1,,1,,,,,,1,,1,,1,,1,1,,1,1,,,1,1,1,,1,,,,1,,2,,1,1,,,,,1,1,,,,,1,,,,1,1,1,,,,1,1,1,,1,,,1,,1,,,,2,,,1,,,1,1,,1,,,,,1,1,,1,,,1,1,1,,,,1,,,,1,,,1,,,,,,1,1,1,,1,,,1,,,,1,,1,,,1,,,,1,,,1,,,1,,,1,,1,,,1,,1,,,,,1,,,,,1,,,,,1,,,1,,1,,,,1,,,1,,,1,,,1,,,,1,,,1,,,1,,1,,,1,,,,,,1,1,,1,,,,,1,,1,,,1,1,,1,,,1,1,,1,,,,,1,,,,,1,,,,,,,,,,1,,,,1,,,,,,,,1,,,1,,1,,,,,,1,,,,1,,,1,,1,,,,,,,1,,,,1,,,,,,,1,,1,,,,,1,,,,,1,,,,,,,1,,,,,,,1,,,1,,,,1,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,2,,,,1,1,,,1,,,,,,1,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,1,,,1,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,1,,,1,,,,,,,,,,,,1,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,1,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-11922`),"bigrams":layoutAnalysisCorpusTable([`

”e.
ds
t

n
,yr




o


fa’I

gh

l


m




u

wk

p






:?





;


A!c

_x

b


0ESY




&BDHPRT£`,`
“


t

a
sw
h


cmfob
ipd



lr

Ie
gTu
Hny S
Av

WM
kqLBFOC

jPRDEN
GJ‘


V_

UX
4KY



156£’







`],`-2610,385,601,285,392,84,206,28,72,9,39,1,67,5,27,8,70,8,20,15,4,4,1,18,22,8,2,1,24,23,10,8,11,2,1,6,4,9,3,10,5,3,4,8,4,15,3,10,5,6,3,4,8,1,3,6,2,1,3,2,2,1,,1,1,,6,,,,1,1,,,1,1,1,,1,,1,,,1,,,,,,,1,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`
”..h
?
n

 
i
’oat

 e
e
a

en
d
.eis

en


rt
remd
lt

e

,
l
e

ovm
e
la

eoe
es
lneiosu
s
c
otu

eeay

ee






.de

r

?


s,
fs


t

ddesdst!

mt


eno

an

ent
dor

cs

en
d


nnswy


bd,y

desy
ty



adhty’


,anotwy

ehss
astu
agt
.Idrs

,.erry
Ideios




bgnnot


,Isstyy



aeery




addefknrrrsu



ailmnrrssy
.agnoo



.:ddghnt





IIciklmyyy




,Iaddegrrrt




,.HIdeghnnnoty







Iaadddfffhsssty—

.aehhlloooprrttu











,,,dhhillmooprsttu”





!?adefgghklooorst





,,.Iaacdffggkllmnnnoorttww’









.afffffhlmooooprrstuuuy









,,,,...IWaefggkllmnrwwyy







,,,.IIIOadeeefffffhhikklllmnnorrrsttuuwww













,,,,.IMeeggghhllmmmnnprrsstuuwy


















 ,,..;AIIII_aaabdddeefggggggghhhllllmmmmnnooppprsstuuuuuwwwyyyyy“


















,,..;AIIIOaaaddddeeeefffffggghhhhiikkklllmmmnnooooooppprrssssstuwwwy—‘




































,.....AEIISY_aabccccdddeeeeeeeffffffffggggghhikkkklllllmnnnnnnnooorrrrrrrrrsssssttuuuuuuvwy—‘’’’’””
























































































   !!!!!!!&,,,,,,,,,,.....0002489:;;;????????AAAAABBCDDEEGHIIIIIIIJKLMNOPPPRRTTTU___aaaaaaaaaaaabbbcccddddddddeeeeeeeeeeefffffffffffffgggggghhhhhhhhhikkkkkkkkkllllmmmmmmmmmmmmmnnnnnnnnnnoooooooooooopppppppprrrrrrrrrrrssssssttttttttttuuuuuuuuuwwwwxxxxxxxyyyyyyyyyyyz£’’’’’’’“”””””””`,`

”
et”“d““a“s“
fsoa“Idh.ttwirgc.b’
n.w“

oT“e
h.
y
ry.wsnhI
“l 
m“neey
sdn
f
u,a
tse.
tr
rw

hpmhtdf

d.
l

csuHafn


awyd“’hmm

“


ui
ms

se,,
”bp.
dss
,
afyebo

,S
t
cee
Ip

l
lm“
t
n
Hdee


cl



de,

gtl
t

sgop

ow
e
fq


sm


sir

v




r“

t
,
t

yd
oceop“y.


s
gs






abo“mews
Wahnp

e

e


d
pbik“
r.






a

ey

aggr




o


afpt“

km.




Sasy“”.



,



ant““

e


h


k



ALeoorvt



s


.


y
”Mw





f

d.





Waabcnorstv





f
,







,

AAFLu’

o




,


,


Mcektv





t







,

s




,o”ACHHNTWcos





.




.k


h


e
BBFMOWfgjk







e.m,






t





Rgjoss





fn


lp

eft
,c



s





n:


l

sAABJMOPPSSbee“





y










s












ABCGIIMPRSTbdjnpt“A








n.

pt

y
?





os

y


k








esk
’




.

.


:sI

ADDFGILRRSVaeeil“




s


f
kw


?


f










nlp




t

p
!



oy
,t
m



y





’I
 AABCCDDEEEEFHIIJNOPSUXaaeiiloss‘‘““’




t





bx


,y







!;











n

a






?p





;?

l





;?l



k
?



mny

aA


t





    14456AAABCCCEEFGGIIIIIJKKLMMOOOOOOOSSSTTTUVVWXYY_____aeeeeeeiisvy£‘‘‘‘’““““““““““&H£
























0.0.,















n
y.
oST”





AP..EBDR
Sa
Y
YoE

,






!,fgh
,s

.






:






:_ag











s



;y





:asx





:sy














?b







:’







?_gx






y








g’


!;?







:t



:;_dy







,.t








;_e





:dA






`,`“



h
I
T‘
W
Y



nA

a
o
hn

o
e
s

aNttfhH
te
w
te

it
i aO
 caB


oah

Iom

 i
o

h

t
ea

r


irfp

TidoaeposaoTablo
eM
oeoswStwHntwyuhs



a
ro
hoail
tti

unra
hw
thx
otaghodeiPw
b
cerv
btalafecwa

ASor
o
ot
ruehs

s
seuntf
ucpi
s
tmeHhiahoDbI
s
hasm

h
rnvuG

iss
WepswemcmpdapC



feruellp
uh
ecw
i
omnVm

tofodnifSp

bmbala“
lra
mf pliiEct


tabdotcceF

wgyy
hmpdgaeLQfA
fcv
afu
cprLseybrii
bdIu
ims
glr
l
rrWf hmf
ad

irbywOhmwluitulwaimpnsw
w
hfgtburu
sM nros

r
kwhwy
plr
dveieaeuoloMagt
eaeostas
bp
 plIl


loaiooaicmFhbcoy
cbiwy

o e
nah
uouoyuiuuuiIMegBNPd



biohmod
ch gBFoiolkw
c“Cbp

n A

dr


i

Haci
wclouv

Hgr
tw
rtracnaeiuylsJ WdnOr
Cqdfubfnobs
AraSy k stmnVueleInoreouiueuhyR
uyR‘btklm

qv

Hj
S
ueglpr

Io
elu
Ldmu ginf


H
S dkm
fs
qvy


RXgruao.auyaIififuUrvDJa
guv
 

Mkv
PRT
Bfglncmydgl


duwgq
ce
y
Sekv

i

n

ISy
vcaoue

Jadmyiriodnuviuf’uehoepIuvmdrywnqIY1t
 4EGU

 e

f

wes

BPSBEFIM

AEPSTpv“Mnqv
ep
cfhsjry

PCEInq

Lu
AGHJWk


MTjq
q
fgpq


yj

Hpw
IhCDNbIms“1_t0_bpvaahuazear,VXrso .yae.bcfprxclpeiwn.oo.aoEValokcdjpqrloyua ATbr8479K_bhow’



BCGRWdH1ABHL_jkq‘6KLY_ad




‘ s“AGHIOSTW
fhl








Dijnoq
















av
GITjkoy




 

bd
AEGTWY‘

DLUj£‘



CFGHILMORkq’
 EHO

BHMnr“



 bempr


LSdvDFISWfgjnpy

FHLORST_

ADFHMR_j



 bhluwy
BFIKLMO_g

CDL


BCDFNRVW

beju




bdlphovw


ABFIJNRSk


5CIafr


HSWciow`],`-2198,596,490,412,50,57,165,16,125,30,6,30,3,10,10,5,6,4,3,1,5,,2,7,,4,1,2,1,8,1,6,5,4,4,,2,,6,2,,,4,3,5,,,1,,1,5,2,1,,1,1,1,,2,1,,1,1,2,,2,,1,,2,1,1,1,,3,1,,,,1,1,,,3,,,1,1,,,,1,,2,1,1,,,,1,,,,1,,1,,,1,2,,,1,,,,,,,1,,,1,,,1,,,,1,1,,,1,,1,,1,,,,,,1,,,1,1,,,,1,,,,,,1,,,,1,,,,,1,,,,1,1,,,1,,,,1,,1,,,,,,,,1,,,,,1,,1,,,,,,1,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,1,,,,1,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`taoeaisetrihnhihttiehoeealoyooahtuosifmranewutercoasseehwsiremasrihbtursosplcalvrtielwpgoewabhwnnnnrdmaihciedfmamwouiooptrcscanncptacdhclcnuairolrhnreawpsgnfrlwupnrloracuniullcspufamvdotgeepemtbrlscnhwrssdlwemlldthoiftbtsbfionbhffwrtauhweigmhwipgngkdmdieckgeddhushluamrbtnbhgfwcydolrbpmstspgbfbovrrhuidsdlvooyffhabudcvnmkest-dmdukgqommsdyvfeabrmurnpglvplotlgwl-cuhgbxvbyil-qlvnsyjaebiuvetkpsoa-yytcblsewcfbktwpdudkcpmfmowkiwanjafudvciigfvpkvudbygvvqad-tifpyynnbykhwptpqxckknwyhrfghot-drelxjvgx-yiypsfxuskppbdn-gkgbb-jc-pcqmjlxjxgsxx-mkxwmdnjqxcgnd-cxngauimkz-bxi-ohoksuzzcmj--sjkymgufh-imwgk-rf-albjgwjzgmvqbqqarw-uyjtjjdfmwlrcvpef-xpfy-gjpuyubfijzfy--vzkv-zvuazrsjyvxaknmqjzsjkjqrxvtxqlvjqfywefdpyz.xx-xbmbpckodkjeizeyjbgkw-quvnozjyvhfpcxtzjqkddquhy.jjz.bhkmpvvzzzqcxy-ct-yk-tvxzozqqqqqjggnqqvzqlxzqxgqwj`,`eeeedeetregreshtantsnn,rtetudrleiesinrnsitnsdoinelsnrl.dtasadsnodlletttd,letnrsrildynentiai,tmlrs,imeroivr,onetyermh.g.rsoitsknousdalrcadmlnha,h,cu.lc.nimewogahiadurk.gosyoocot,tllc.nsa,nphoulyny..da,ahsuagogdiydmhoungi.crcrcgoatidruurgcvya,iycciurnwitkf,domyi.,gwkapapachcodmu.roywwulypkydsdssplbvp.pcv,myfusuaymlg.pscgokfpolcgce,ibhobundd/fkfkykmplpeyvvhu.,hacpkvgetfefleefivwtsvbymb,-bw,h-wi,a-yh-kwvvw,rvmubupgg.uhm/kt/./-t-,kfgb-vmguk,.fm..goctbvrfb.hlgp/whl/ggwbarfs.bfib-yyfw/nh/;blcahitdwom/vmm-awfmkfhpycvbue-lvhrbr/nnauxotdfpcp//kmsskb;-g/dx-;-qvidsxu;pj-;b;/newwhmyzicfjwvf;cj-wzh-q-,q;zu/-ylfpmn-lcxz/.wwd;kwzp;bx;;w/zkwp-xpk;lzj/z/bzbr/;fvvs-hb,-;z.xqgcb.juqxkpgjam,oj-pxg,z/.y;y;jq;;bi.y,xh;zqxj/qxkvqxtxmzpkfxz.q;zxaovkzzjqbzk-d;jqvxxx,/;oajqxqqxzcmy-xv-jzj/kv;qj;zz-/;hbmfjxjfzfhgjfpp/qwjx`],`=10709.21484375,6113.171875,5382.75,5237.71875,5152.484375,4155.36328125,3752.3125,3549.9140625,3108.109375,2981.3359375,2971.39453125,2920.6875,2781.7109375,2764.3046875,2756.4609375,2670.53125,2662.33984375,2567.58984375,2353.68359375,2344.54296875,2267.140625,2255.7734375,2254.57421875,2188.65625,2185.5625,2096.6796875,2071.671875,2063.65625,2034.5078125,2020.24609375,2009.84375,1981.90234375,1937.8984375,1934.46484375,1914.2421875,1849.77734375,1842.37109375,1839.4453125,1809.875,1801.05078125,1790.375,1770.0625,1758.5546875,1753.7421875,1745.49609375,1735.640625,1721.40234375,1720.3515625,1711.66015625,1704.12890625,1702.9765625,1674.8203125,1665.84765625,1661.69921875,1643.9453125,1615.1171875,1614.47265625,1601.1875,1594.6875,1594.421875,1566.2421875,1517.28125,1512.3203125,1504.4375,1502.87109375,1485.8125,1471.078125,1440.47265625,1438.89453125,1424.4140625,1400.6640625,1391.203125,1377.72265625,1370.00390625,1364.25,1344.1484375,1331.78125,1327.8515625,1319.734375,1319.62109375,1318.8828125,1315.953125,1285.97265625,1273.18359375,1261.90234375,1251.5,1243.9609375,1242.421875,1228.546875,1225.2578125,1207.828125,1183.26953125,1178.8125,1170.8984375,1165.56640625,1146.12890625,1135.859375,1135.76953125,1132.58203125,1108.87890625,1100.59375,1092.80859375,1079.53515625,1076.546875,1071.6640625,1066.75390625,1066.08203125,1063.9375,1052.13671875,1038.98046875,1036.91796875,1035.046875,1019.56640625,1015.55078125,1013.4921875,1002.1640625,974.19140625,972.72265625,971.3671875,971.22265625,958.6953125,955.59375,950.58203125,940.55859375,934.578125,920.296875,909.875,908.29296875,908.16796875,907.0390625,906.33203125,901.26171875,889.8125,879.19921875,873.765625,870.99609375,870.89453125,865.16015625,854.26953125,844.51171875,837.3671875,836.17578125,833.140625,829.80078125,824.03125,816.66796875,815.05078125,810.35546875,799.41015625,797.98046875,797.65234375,794.4765625,779.83203125,773.59765625,763.21875,756.8125,753.9375,751.98046875,746.8046875,745.9140625,737.58984375,727.84765625,721.796875,716.4609375,697.01171875,696.4453125,692.08203125,689.6796875,685.83203125,675.8125,662.3671875,661.86328125,661.234375,659.08984375,658.91796875,658.1015625,658.078125,639.53515625,637.03515625,624.92578125,624.2734375,621.953125,617.21484375,616.35546875,615.51171875,614.81640625,614.7890625,614.765625,608.9921875,606.7109375,600.6953125,597.1640625,596.4765625,594.21875,588.1953125,587.21484375,586.23046875,581.0078125,575.95703125,575.29296875,567.44921875,566.09375,563.33203125,554.91015625,554.8828125,552.64453125,547.15234375,544.12890625,537.3515625,536.953125,532.37890625,524.5390625,523.8125,521.3359375,519.49609375,516.9453125,516.55859375,515.34765625,511.21875,511.16796875,510.875,507.19921875,504.7421875,501.51953125,500.36328125,498.1328125,493.90625,493.84375,491.109375,489.2578125,485.3984375,483.7421875,473.8515625,457.3359375,455.265625,454.2109375,445.17578125,442.6328125,440.64453125,439.65234375,438.3125,433.6875,433.15234375,431.4375,430.33203125,429.8203125,427.71875,421.91796875,416.95703125,416.5,413.73828125,413.171875,410.828125,410.20703125,409.91015625,408.36328125,405.69140625,401.40625,399.75390625,398.265625,392.3984375,391.3046875,390.41796875,390.265625,390.23046875,388.4453125,386.8125,385.296875,382.75390625,372.78515625,372.640625,367.9609375,366.87890625,366.06640625,364.859375,363.515625,360.9140625,359.7265625,359.375,359.28515625,357.62109375,353.75,351.984375,350.953125,350.1796875,347.578125,344.3984375,340.828125,339.87109375,334.40625,329.84375,324.55859375,320.16796875,313.55859375,312.26953125,309.671875,309.65234375,308.80859375,308.3515625,304.37109375,304.16015625,300.765625,294.58203125,291.28125,290.66015625,290.453125,284.6328125,283.78125,282.53125,282.03125,281.7890625,281.6171875,280.55859375,279.31640625,278.34375,277.015625,277,275.46875,272.80859375,270.59765625,264.71875,260.84765625,255.15234375,254.15234375,251.5546875,251.37890625,250.00390625,248.578125,248.22265625,247.7890625,246.28515625,245.83203125,245.78125,242.796875,242.7265625,237.51953125,231.19921875,229.859375,229.1328125,224.953125,222.796875,220.546875,219.8359375,217.84375,216.53125,212.3125,211.171875,210.8203125,208.89453125,207.671875,206.4609375,203.85546875,199.7265625,199.015625,198.82421875,198.66796875,195.50390625,194.34375,192.54296875,190.4609375,189.2890625,189.1875,187.17578125,187.08203125,186.66796875,186.05078125,184.40625,183.078125,183.0625,182.625,182.0703125,181.0234375,179.78515625,177,176.25390625,174.96484375,173.12890625,172.734375,171.8828125,169.28125,167.421875,166.7265625,165.640625,160.87109375,159.30078125,158.30078125,155.3828125,151.7578125,149,146.125,143.86328125,141.03515625,140.1015625,139.9921875,139.85546875,139.65625,139.46484375,139.3984375,135.8671875,134.359375,133.703125,132.86328125,131.1796875,126.34375,125.1953125,125.0546875,124.9375,124.015625,123.125,122.96875,122.91796875,122.8671875,122.109375,119.84765625,118.81640625,117.98828125,117.515625,117.3671875,117.1953125,117.18359375,117.10546875,116.4296875,116.38671875,115.26171875,115.1015625,114.37890625,114.1640625,113.9375,112.7421875,111.921875,110.8125,109.33203125,108.015625,107.3359375,107.07421875,105.86328125,105.81640625,105.71875,104.86328125,104.73046875,104.609375,104.21875,103.71875,103.23046875,103.20703125,101.84375,101.74609375,99.578125,98.75,98.6171875,96.3515625,95.125,95.03125,94.7109375,94.16015625,92.9453125,92.265625,92,91.421875,91.31640625,90.5703125,90.125,89.8671875,89.2734375,87.88671875,87.55859375,87.55078125,86.546875,86.40625,85.98828125,85.515625,85.453125,84.35546875,81.1171875,81.078125,81.0703125,81.015625,80.8359375,80.7109375,80.51171875,78.8828125,77.9375,77.9375,77.80078125,76.6328125,76.453125,76.44921875,74.96875,74.6484375,73.15625,71.984375,71.046875,68.671875,67.15234375,66.8203125,65.8671875,65.34375,64.22265625,61.984375,61.0859375,60,59.7265625,59.5,56.71875,55.4140625,55.09375,53.68359375,53.625,53.578125,53.484375,53.484375,53.375,52.5,51.70703125,51.15625,50.90625,50.875,50.2734375,49.953125,49.14453125,49.13671875,47.1875,46.8984375,46.703125,46.6796875,45.625,45.1484375,44.125,43.1328125,43.0078125,41.25,40.921875,40.6328125,39.71875,39.59375,39.59375,39.046875,37.9921875,37.69140625,37.61328125,37.25,37.1328125,36.8203125,36.6953125,36.25,36.2109375,35.6953125,35.34375,34.703125,33.71484375,32.8125,32.78125,32.62109375,32.3515625,32.15625,32.140625,31.8125,31.4375,31.03515625,31.03125,30.90625,30.70703125,30.546875,30.25,30.203125,29.62109375,29.375,29.3671875,28.9609375,28.140625,28.125,28.1015625,27.625,27.15625,26.671875,26.54296875,26.125,25.97265625,25.9140625,25.6875,25.5,25.25,25.09765625,24.35546875,23.15625,23.09375,22.625,22.0390625,21.859375,21.59375,21.5625,21.3203125,21.25,20.9765625,20.56640625,20.5,20.2421875,20,19.875,19.72265625,19.56640625,19.21875,19,18.83203125,18.76953125,18.71875,18.6328125,17.890625,17.8359375,17.578125,17.40625,17,16.9765625,16.6015625,16.53515625,16.5,16.0625,16.03125,16,16,15.9375,15.859375,15.8203125,15.75390625,15.75,15.75,15.48046875,15.1484375,15.09375,15.03125,14.74609375,14.578125,14,13.828125,13.75,13.75,13.6875,13.58203125,13.56640625,13.03125,13,12.51953125,12.5,12.40625,12.21875,12.09375,12.0625,12.0625,11.8984375,11.3125,11.078125,10.78125,10.71875,10.5625,10.5,10.4609375,10.21875,10.12890625,10.0625,10,9.3125,8.71875,8.6015625,8.5,8.46875,8.28515625,7.90625,7.8984375,7.875,7.84375,7.8125,7.78125,7.78125,7.75,7.75,7.5,7.2734375,7.1328125,7.09765625,7,7,7,6.8203125,6.7421875,6.72265625,6.66015625,6.5,6.4375,6.41015625,6.3125,6.171875,6.078125,6.0078125,6,6,5.9609375,5.90625,5.8125,5.53125,5.5,5.2265625,5.1953125,5.125,5.09375,5.046875,5.015625,5,4.625,4.5625,4.5,4.5,4.4375,4.234375,4.125,4,3.875,3.6328125,3.34375,3.34375,3.25,3.203125,3.1640625,3.09375,3.09375,3,2.7734375,2.75,2.671875,2.625,2.515625,2.5,2.46875,2.375,2.3125,2.28125,2.25,2.25,2.0625,2.0625,2,2,1.90625,1.59375,1.5234375,1.5,1.5,1.5,1.375,1.359375,1.25,1.125,1.125,1.09375,1.0625,1,1,1,1,1,1,1,1,1,1,1,0.9375,0.87890625,0.875,0.875,0.75,0.75,0.75,0.734375,0.6328125,0.625,0.5,0.5,0.5,0.5,0.5,0.4375,0.375,0.30078125,0.28125,0.28125,0.265625,0.265625,0.26171875,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.15234375,0.125,0.125,0.125,0.1015625,0.09765625,0.0625,0.0625,0.0625,0.015625`)},"oxeylyzer":{"chars":467998,"totals":{"bigrams":363318,"skipgrams":[363350,379897,383306],"trigrams":261349},"bigrams":layoutAnalysisCorpusTable([`111111111222222233344444556677778888888899thieahronaoeehiitavnesmaotslonhelwnwrabnuycodamcteswuworceailossfullleoracuipeoldustgipkisamgeirtarisatndmibmeuwiefrdhsnorepnrbpcftstafnrftc/uabt'tdracvgpimewrybnliooeyddubaonocg'so'qegernypdmcebaetkcpfgikuunmnhrhllsrtflayrog'''oaulpnfdmhso'umgssdwmulgjpdidicfgmvorul.1esrhkinrmb'nwboponxo'kl'vkggetdrnw,dyj'bghueopdujxpxrer-llgeeoyx-'oswztcw-fll'mdr-jk-isy'-rtu-bpr'-eflt-aire-iy'as-stasxyk'0befisxabginohosynn-dmpvh'-gndyh'abik-hky'-ansehknp--acy-dfruz-in-chmlstyzzdenw'.u'eklp0bdntuy'nooxccdflmsx'wyz0gginstuvwyhu--abcillmuy,59;ghmpp'279kkkltvwwwxyy--3;bcdddfhhkkklmpprstuuuwwxxx''''-034457abddffggkknoppppqrswxyz'''',---001222466788999abbbbdfffghiiijkklmmmotttvwxzz`,`012456789012456701502679080905782345678903henrnaeudtndnitsosegsterreeefeoalhtaoleoroomedahiehetiwielicitoiosayotoavalde,ldonsahloemacye.osryyr,mtcioguimpoevrt,t.is.crsdlaka,u.be,,ilt'gposiu.ngliolfpynreaamvpcf,arcrkv.kratpdsuprxuk.psuiwywiynuifiaiieyrlrkufuclwt,usmblw'yifmsunuy.,maabs,lkl,,atuusubdpcl.ba,gd.''gwcy,k'vmihurs.thfpgnskbo.sg-cgpvs'vieotn..oyh-,oc,t''hsvp-hketacm-y.e'ylr,-wccnwhalbxnlllf-fmb.bpn;.rmthz-qd.-d,fp'n.biaav0jb-'qezvt,-'nx;'jqe'nyysgfyrfdmfj,u-wlfmeaop-ubyhf,gx,p.my;'zoiwkq-lbgfwilwzxdq,orjw'-,m;;;z;8b;z..sksgfd,j-fa.;m;mrpyuycfkij-.-qcn-xb0.,1';;bwun,t'mohb.ckufhruyr3d'chj;dwgru;';cqvz;qv;f-ou-179v;.,t,cqnbtgwdf;tzj'dkm.jjbhny46;k1/1q't,,.t.,.t,.fnw''-hwpbhnz'/hj.bhzdhtqdgkr'qou`],`-16,10,2,1,-2,4,-2,-11,13,-3,2,-4,5,-1,-1,,-3,5,,-2,2,,,,-3,3,-1,-1,-1,3,,,,-3,,,1,-1,-3,3,1,2,-12741,844,4171,619,415,854,204,9,570,118,497,84,118,97,18,92,64,100,328,36,104,42,161,30,2,209,26,35,,348,58,61,44,40,10,25,65,58,53,17,17,1,136,13,8,52,12,7,3,23,20,9,37,1,10,,82,2,52,39,8,9,23,1,23,3,12,15,17,21,13,30,42,6,3,8,27,4,22,45,7,23,13,8,1,1,10,28,3,6,23,7,20,46,22,9,7,4,22,6,1,11,20,12,31,7,8,5,1,2,1,10,3,30,3,10,9,,1,7,3,20,2,5,4,1,3,11,11,6,7,14,19,14,3,15,1,2,8,1,72,8,4,3,4,5,5,6,2,4,1,3,9,,7,13,7,1,1,9,4,2,3,2,14,3,4,1,4,1,2,1,3,6,4,1,4,,2,12,3,2,5,9,,2,6,2,11,12,3,,2,1,2,4,2,9,9,7,8,1,2,3,1,3,3,1,2,1,2,2,1,6,,8,4,1,2,,2,8,1,2,1,9,9,2,3,3,1,2,4,1,5,2,,2,11,1,9,1,3,4,,3,1,1,1,,1,4,,3,2,,1,3,2,,,1,,2,,2,2,1,3,3,2,1,6,7,1,,1,3,1,3,1,,3,1,4,1,1,1,3,3,1,1,2,,4,1,5,2,,1,1,3,,2,,,1,2,,,,1,2,,,1,1,4,1,3,,1,3,3,1,,2,2,1,,,,1,1,2,1,1,,1,1,2,1,3,,,1,1,,1,,1,,1,1,,,3,1,,,,1,1,1,,,1,,,,,,1,,1,,1,1,,1,2,,,1,,1,1,,1,,1,1,,,,,,,,1,,,,,,1,1,,,1,,1,,,,,1,1,,,,1,,1,1,,,,,1,,,,1,1,,,,1,,,,,1,,,,,1,,,,,,1,,,1,,,,1,,,,,,1,,,,1,,,1,,,,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,1,,,,,,,,,,,1,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`111111112222447788888888teaaeoetiniihtsshhottenhysrdeaas,eierteeofroweeueoomageirmsdiolovenwstu.nesweheafbnhuerntlrurendhrihildsptdrstbacdldhcmwoeosdiohdpcantsamsoadh,'pfrocltat,wiylwaydenrndanslocgtcrnperawoylcidavgalnnugoaepf,hcsfrwruficwfn'cdispisfpomwl',utgrmlntdruhtalsndrimdlmu'ulsyiyko,hkroggwpysroakahmtb,slbsbodhrri,effytckyhinbuyfssfybchuybi,lymympnuyal'ggpqnvoamthfdikt'lnagrmb,vtbitaydiylv-uf'gkmgcuceumbloyfbnulgdjbhupg-owwlp'mtcnmmu'gmuwxed,pw,gglkubeyoqlgwik,-nti',tmnf'upwbgh-,'dqg,fhkcso,pwf,bfjkvg'egruadsxkknfrvacclh;gkvf,,svxxtekk'pvwprvwdtv'ipeerssxbfmpyb,--csak/jkopccfkmyijmphl--1dwssy;dmnrb1ibknvw'bbimhjkrsz-aclonnvy',1bdkxxy-jpuz'u1hnruxkltuvy'',;ghsxyyz/0;gmzadfjrwwxy;abddly/ehmopu-;cflmvw''-/1jjlru,--01cggijoo'-/hpvw''-afijlmntzz-/jjpx./;fgmmwxxx',1;ggjkkklprttwwxyz',,---111;;;;fgjkuuxz'/1111124689bdfgjkmvvxz''''--...///00111223377789;;bceffjppqtwzz''''--//00000001122455556689;;abccddefhhhjjkkknortuvvvxxxzzz',,,-.........////0000111111222333444444445566677779999;;aabbbbceeefghjlmnnopppqrrsssttvvvvxxxyyyyzzzzz`,`014567890169010101346789etdeeesahtegtiearstoraenuietitloaotratl,nrsssdcdwlrnsthststanmedrnitrnt'omni.dyiteslhpmwltieofanmndvlnsmnwwdlhtknhsecerr,bgdiahaoeun,swctsirruwhrockmadhmteitolysbghwldgrccarayihyauuoa.adacy,nop,.dsicavoa'wshe,oloc,lninsomkfi.blsb.yrobibeylimcf.liumyuucpudu.aaenw.hwwnfsodfpnruto,bo.ofeepihpmryoylygvpiknsff,tchfcuciugvhnc.pgdayfgmybocfrevftdsliglwu,,,mpmeknpbwlrisosgno.brgrpudopwihagvt,d'wcfbulylvbkm.sd..dwavdmvpamvpphwmufkkve/,yywm,bhrfy-g'e-ufvili/-brn/u-dyuuhg.geplvacrvbyc/-dwcbchfchoyw1p'y''qrlw'gkcqbvlfbgs,pegkilm';,bc,t,b/u./1.f'kjq-'-ok,bh/buhryx-mirujf-g.ffyqmv.''nui1p1;vak/xqwtjxckebm,v-jkh.1jnl1f//1;gk'jy.jpiu'tnm/d,vw/qj-c/jq'a,bpvi/1zd.qlw0'zpex-'w;/gs1tjzqzxjtz;1;gjcswx1-mk.dphhbu;zz1wyas;'-zd1qxfa-vy'-g';-;iq'jjrsmdkyzwayf1;;x1-htv0aw1qt'1gz'x;x-qn;,qkq,gvbcg5hoyjjl-1;a.kn,;dfoda-,hmx;kvvz-v.i057jds46scpshn.lp-n,d,hm.onp;h3kqa/;ozxat2349bklm,-./dfsmv,ah',.;',-.0dzq'q2;5/jqzgp;jkzx22qhkwfgy1gk;278x123;cdfirbego;ity'-jknr.hi.at',-.;ftwtw.;a-.fs,irt4q/0'-/jk029z42z20022-1q,0924867;bxz,bv-24zchmow`],`-16,15,,,-2,-1,-1,3,-3,4,,,-2,2,-2,2,-2,2,-1,1,,,-2,,-9362,4380,185,519,364,24,581,20,32,66,134,162,30,168,129,9,18,11,214,38,28,61,31,25,3,108,61,15,8,25,6,65,43,2,42,21,10,13,1,24,41,12,12,16,10,8,18,14,5,2,13,27,24,14,12,16,1,67,5,5,42,1,10,19,10,8,1,13,4,9,13,6,3,7,1,31,4,2,18,3,4,13,2,3,8,5,2,8,15,4,12,2,10,10,6,2,10,,31,5,14,5,23,1,10,7,21,,3,,7,3,5,6,11,9,,13,1,7,4,2,17,6,1,1,3,3,20,2,2,1,,2,3,2,5,1,1,3,2,19,7,2,,2,1,7,10,4,1,9,12,1,,10,8,7,9,2,1,11,,,2,12,1,5,,1,3,7,3,1,4,5,,5,4,12,2,2,4,3,,4,5,1,2,8,2,2,1,,3,2,6,4,,2,2,1,1,1,,13,1,2,2,4,2,5,3,7,4,3,1,4,2,,,3,,1,1,7,11,,4,5,,3,1,1,1,2,4,1,1,6,5,,2,,,5,2,1,,1,3,4,2,5,3,1,3,,,2,,2,2,,1,1,2,,3,1,,2,2,1,2,,9,,6,1,2,5,4,3,3,1,,1,4,3,8,2,,1,1,4,4,,5,3,6,,,4,1,1,5,1,1,2,,3,1,2,1,4,5,,3,,2,4,1,,1,4,3,2,1,,1,,1,2,4,,,3,1,3,,2,,1,2,,2,1,,,1,1,3,3,,,1,1,,1,,,2,1,1,,1,1,2,,2,2,1,,,2,,4,,1,1,,1,,3,1,1,1,5,1,3,2,1,1,,1,1,1,4,2,1,1,1,2,,,1,3,1,1,,2,2,,4,,2,1,3,1,,,1,3,,,,1,1,2,1,,3,2,1,,,1,2,1,1,1,1,5,1,1,,1,,2,,,1,1,1,,1,3,1,1,1,1,1,1,1,,1,2,1,1,,,2,3,,,,2,,2,2,1,,2,1,,,,,1,1,1,1,,,,1,,,,1,,,2,,,1,1,,,1,1,,,,1,3,,,,1,,1,1,,1,1,,,,1,,,,1,,,1,,,1,,,,,,1,,,,,1,1,,,,,1,,2,,,,,1,,,,1,,1,,,1,1,,1,,,,,1,,,1,,,,,1,1,,1,,,,,1,,,,,1,,,,,,1,,,,,1,,,,1,,,,,,,,,1,,,,,1,,1,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`111111112234455677889eeeaettothoesenieeiosatitdetatnshrodaasornntondrtlui,oesrlnrahi'ldsdowndrissnrmeeasfraomwhnhchhe,iwfirsiuecdlyaaw.hstuawyes,nuihrtehyhomua'ynhlleai,lhiagptuictdldlnonsftlroahbcgoesrcbelriomtvpfneyniaeh'o.monpwgcgywcmholrorcfrytfgmahncpsfcshetfpn,hm.,wrustndlagrlidmvdsiuulbitdfts.hugldangrbprtnadbmoskmc',lwigdsoslfnm'lstnch,cpkb.ceuum'oiiyprrwhtyv.bfktbv.abvbkmdmuyrwryd'dlm'eldjwf'mlwf'cpbupdopyu,,ksbmyfgokcgmuam'vgghvevdklcpv'u,.dy,mpvbmywng'cfcgl,ysu.lahogkmctypwai,dfikb.m''ghqvpwb.bpgvkogugpubiv-vre-k'gb.bikacvw,qvwkopw,pufw-kuxopvejckpy1dygpy'bq'-kvpgireyk.aknygv;-/w.vw'-.cknefx-xr'xkpuw;aq.fy1n.kvxsu1'bfo.abs'kx-.ai.jktwy,e/cd--;iqtaexx,--/bdinnu;ffhl-cmrx'cffly',-.aimq-/enrswdiou/1ghhlx,hnoq-.bijprttzlsxbmrvv1jlls;dpu'-/0;amsyz,,1;fhsfooqtv,--.1bccjjjjux,bdfjnprsvxz,-//;bfttu'--1gpuxz',-ghhkkyz,-..0bbdgggprruwzz011278djmpvvwxxxxz''-//0111111;;acjjmmnuvwwyz--00000001112226888eeeffgjklmoqqrtvwxxyzzzzz',,,,-////012446779999abcccghijkkkmnoppqrstvvxxxz'',---...////000000011122223333334444444555555666677777788888899999;;;;;;;;aaccddddeeefffghhhhiijjjjjkkkllmnnnnnnnooqqssssttuwwwxxxyyyyzzz`,`013467890100301301011aoeeitneeettehhtrnahoiresosaahtnheaeotadaeooiahtiteonoltneiissi'snrashnioshirhtfuhdhsnnetlsdemrdhhleldlntwttar,rcigflnleomuowi,tgmyiawrhayaelohn,w.iocwdesyodsurrsddwysmfil,uatlnmbpwan.grmlndyttg'ifr.cpeytiuuenorandiaf.kucmnichcotobbmoiwndmnpgrncu,shesyscb,ubmhfwclrtyburhcaypfl'g'kliygcbspiabwpfpolbywdmtapafdwvg'ms.,hf,,'c.spchkawg,dfsfpbtr,kru.leweagkrispcadoc'.yu.o',coblwdv,dticiyukduholwd,vh'.mttkskfurpaffbcgurg,pv,/bvnvyylwfrbmsfglsw'.mvlluybu.'w.uy'vy'.ipvvgfg--l.ggshmm,nm'thpw,ogkwue-'bymmu'conv-epcgmn.vf'g.,wrmf./bpy,'w'adpak.oxe,lvbhkpbgdyysmr,ruv/-1yyf/'/mcdunhbcw.bir.rkkbige/ftuwvu'kedpcsxjcfr/kopbf1p1fxvbntlq1gnm-yxpqa'-lsnqc/;;cpdcdipx;1jgo'v1jykvxsk/,./v.bpejk/nusjq1jv/jx1oe-/qxlvj-ql-kvxi'q1xe-zu-1jpvik1q;hj-/gmeatz;-;dcjcik-qq;jijjgbwvtq1jpruy-d8z1xg;zz1-hgxv'te'-;qqqfxa;xjfwj-hk;x-vj.0z.u'/x;/xz/8;;-orirwsa.qljj/kj',got;xkfno',;mnu.b2-,.-q8x'/qki'6.0npstw-fy,.dd,at279/8jcj;z0,v22;;.y-,alns/167q.cgmrfbadhs.h'.rtx;;qx15zh/kxx221;.7291qkmwy-1k,4j-1qluvw,/1;dehlpq-bnp,.ahtw',./ipr'amrty,gopekpstudfhiswdehnwaflmrwyz6702479z04z4;jq023902'-;as1;q478345679z34-a378948z1xz;bv168q'fz`],`-13,10,,2,,,-2,,2,,-1,-1,2,,-1,1,,,,,,-4973,326,103,850,191,2,88,2,184,178,90,54,94,21,163,73,57,242,64,9,18,50,25,31,2,38,15,5,10,3,28,8,30,15,42,2,25,15,4,45,15,10,12,23,10,40,3,1,5,56,6,6,1,7,40,19,6,46,2,2,2,,67,1,6,3,4,7,2,6,24,25,7,11,6,1,9,7,14,20,26,20,7,1,8,9,20,4,7,17,8,26,1,5,1,13,8,,7,12,3,15,10,3,31,2,29,12,9,12,3,3,15,7,2,,14,9,9,2,,4,,1,1,1,4,5,,6,6,1,4,3,5,11,1,16,10,1,1,1,2,8,9,4,,10,9,1,5,1,1,,3,1,3,3,1,10,1,2,1,3,,3,4,2,4,1,1,7,3,5,4,,2,1,1,5,1,1,1,4,1,1,1,,1,10,2,1,1,2,7,4,2,2,7,14,7,2,1,5,5,8,1,1,4,1,2,2,1,5,4,,5,3,1,,1,1,5,1,14,2,1,1,1,3,2,3,5,1,1,7,4,3,4,2,1,5,5,2,1,1,,,1,1,1,3,4,1,1,2,1,1,2,,4,10,2,1,2,2,2,4,2,1,1,3,7,1,1,1,5,4,8,4,3,,4,,1,2,,3,3,1,2,1,1,3,2,1,1,2,,1,1,2,1,2,2,1,,1,1,1,,2,1,6,1,5,4,2,,,1,1,1,,2,,3,1,5,2,3,1,,,8,3,1,1,1,,1,8,4,,2,,,5,1,,5,2,,1,3,5,,,,2,,,1,,,2,5,1,1,,1,1,,1,1,1,,1,1,,1,1,1,3,2,2,1,1,,4,1,,1,2,1,,,4,2,,,,2,,,3,,,3,1,,,1,2,,1,,2,1,1,1,1,,1,,1,1,2,,2,,1,1,1,,1,,2,,1,,,4,1,1,1,,,2,,,1,,2,,1,,2,,1,2,,2,1,,,1,,1,,1,,,3,2,1,1,,1,1,,,,,4,,3,2,,,1,,2,,2,,1,,1,1,,,1,2,4,1,1,,1,,1,1,,,,2,1,,,1,,,1,1,,,,1,,1,1,1,1,,,,1,,1,1,,1,,,,1,1,,1,,,1,,,1,,,1,1,2,,,1,,1,1,,,,,1,,2,1,2,,1,,,1,1,,,,,1,,,1,1,1,1,,1,,,1,1,,,1,,,2,,1,,,,1,,1,1,,,,1,,,,1,,,1,,,,2,,,,,,1,,1,,,1,,,,,,1,,,,1,,,,,,,,,,1,,,,,1,,,,,1,,,,,,1,,,,,,,,1,,,,,,,1,,,,1,,,,,,,1,,,,,1,1,,,,,,,,,1,,,1,,,,,1,,,,,1,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`1111223445556789teeeeeenshoaoeheaiaaatrnaieioaohaoilnensonintodtoothetsiiss,hteirrrfsahdrsrnlrhndrswsetetaciemltnttrdpureteuawidm'luhsaldetshlt.dadeinhciuotmourwimtcu,illmtahnaoalhceaapnwguu.y,ocoayoocmeyy,ftohtpgeyru.hswntnlvucbli,eydsurwyccr'hmc,ngfhihoprrnofo'spdydi.'imghlbdfb,wwgst/svmrgrw.itilnfoagodhu,ngebinn'o.flawdsnhifsbfrdsipssygmdnn'c'pfyythbaivrvfybdsukddmuwp'vyvuhcrhuklolpebgpyarfy'cfbnbv.d'yskmg'ddlmc'.lldruutural'flmvyflmbkk,pmsgcguguw.glmsdq'km,qbwwbygfckkmbmfgwghuwrccg,bp'cypb'.kwmuyhi,cplpcgdvcmfw-b'h,.bcegkw'fnvwfpvw'.bpou-m,afgkxycpbikpv;.tgypwb-sy,ekkv,1x.k.bxblhe1kmvferxk'-efvv--,aae-/pvwaxxw,apy-lootwb,gjx-fnpvyiin-/jnv-hulno'1tvx',,.dhioqs-;v'akrvw'1jsv'ghrt/kkn,,11aei-mryffhx-kkotbbjnot-.ccdgkx.1uw--.;jlsu''-/jkmqy/1adlv.//hlrux.;pqzbegijnrwyaggjkmqtz--/;dijorsswyz01;djmpqu-./1gjjmqsuvy--/1;dgjyzzz'-/011;cfkpuwx,,-//001118bcddellmooqs./001;acffgjjkmpuvvxzzz',,/7abbccffginpszz',,-../00001447;;;;;;;behhjkkmnnpqrrtvxxxxyyz'',,,-./////000011112233335567778889;;bbccdefhiiiijjjjkkknnnoopqrrrssttttvwxxxxyzzzzz,,,-///00000022222222222334444444555566667777888888889999;;;;;;aaabccccddeeeeffffffhijjjklmnnooooqqqqrrrssttuuuvvvwxxyzzzz`,`0135010050450808eoeantieeeethrasaaoenseohoheoiaortheadhtittitneosraiuinisildthlntsaeoshtoainonssohrhswryndermealrgdraeedcmfnyelsiiiorhwtrpcddnuhilngwfnidid,oualauawattylhtfulugwfswo'cmtloehr'aemnybtclrsbsertpfu.itvnfdocudmbdrelde,ms,olcs,irhsutbntacoifvmgog.wbs,afadiufeechnyuthahintawy'morysmstgk,.gu'pipm,yopr.nby,h.ind,rc,'ppdgoow,p.ry.hhlw.bolnsrmdvgr.'icthca.'foyfwb,nyawhu.f'vmafv'hkdddf'blu'umivsnngslbtduw'vgf,ruwmppcv'wvvyl,pcsgycugeiulyvl.c,fgwambmkbemn,wtuluwvw.ghs.kbcgf,'pmkcbblmc,ypulcyup'.y/khm,vmp.klkgw.e,dknsy'/plcufkuypgdgbr..k'tpc/g'rikwfv/dyrtf-ybwbfd-'mx,fmvanwwlbec--qe.vpbj-tmpn-kbwhmyxj1repf'klsvp1b,sx-/xkpg-eopvx'y.-x-kss/,l1kkqx.hqvdkbkb-xj1kxod'v-b/c-f'i/.gvqjjakyj,fruq;1.-x/'-jmi'pq1'-l;j/a.-v;/gcct-q,gviy;q/1q-hncxijiizx/gptw;1qxameknaxz1q,11/x;kq.v/y;ibvur/;a;;1jjqdadazdk-rjwdd.zoz1lz111uyowuqju-,ef;cnins'qz-/q;u'.flrny,moh/;1j2jqq8zc;-coplm8//;;mtxjv;kxybnox8;,a21j1j1xx87j7mw/79'gjp0hrtvewrbhopswy;38zr;z;49;o672-.fgw8zt-j-5x;,fgkmv'fswfkpy,sahltai'beninthfn2qxz0742047z'-;c/jq23z021s248023456qx,bhv;ghlsy6qzjbyz8ejlmq./bdeghiptw'f'.imnophloylortfiot'acefmou'eio,4cgkl456904794945890259jq02/pw162083469,bdz35z499z378/jz1'r0'-pr`],`-3,-1,3,-2,1,1,-1,1,,,,,,,,,-4052,119,12,147,427,162,30,51,220,45,58,29,1,29,13,87,77,,17,4,75,95,96,9,31,1,19,4,43,42,37,45,35,7,20,35,15,10,28,18,10,2,1,20,4,10,70,32,9,5,59,4,21,12,3,31,32,2,33,25,21,2,6,4,,8,23,2,2,3,5,1,7,4,29,6,8,8,18,37,27,11,29,,14,35,2,11,2,28,1,4,2,20,11,3,2,9,14,3,38,19,28,8,4,27,5,4,5,,5,11,4,2,5,9,4,2,5,1,4,7,2,8,5,17,5,1,5,2,1,8,6,5,10,1,8,7,1,5,1,,,4,3,5,3,,5,1,19,1,,7,4,11,2,3,4,8,2,3,2,2,2,11,6,2,2,9,,2,4,,1,3,4,,1,13,1,,1,,8,3,2,2,3,4,,1,5,4,2,3,4,6,2,1,5,7,,,1,3,2,6,5,1,1,2,2,2,1,2,,3,9,,,1,,,1,,2,16,,,3,1,4,1,2,8,,5,1,,,2,1,,6,6,4,1,1,4,,3,1,5,3,2,,5,,1,1,,4,1,3,,,2,1,,3,,,1,,2,,,3,2,1,2,8,3,1,1,1,,,1,,2,1,,2,1,3,,1,7,1,,3,1,,1,2,1,2,3,3,1,4,2,1,,5,1,1,1,,,1,1,4,1,1,1,4,2,1,2,,2,4,1,4,1,2,2,1,,4,1,2,3,1,,2,,2,2,1,,2,3,1,1,6,,1,1,1,3,2,2,4,2,,1,3,3,3,1,,,,1,,4,,2,,,1,2,1,,3,1,1,,4,1,,4,1,,,,2,1,2,,,2,3,1,,1,1,1,1,1,,8,,1,1,2,,2,1,1,2,,2,1,,1,,2,1,,,1,1,2,3,,,,1,2,,1,,,1,2,2,,,2,,2,2,1,,,1,2,4,3,,1,2,,1,,1,3,3,,1,,,1,,,1,1,2,,,,1,1,,1,,1,1,,1,,1,,3,,4,,1,,1,,1,,2,1,1,,,,,,1,1,,,,2,,,,1,,,,1,2,2,,1,1,,,2,1,,1,1,1,,,1,,2,1,,1,,1,,1,2,,,1,,,,,1,,,1,,1,,1,2,,2,1,1,1,,,1,1,,,1,1,,,,,1,1,,1,,1,,1,1,,,,1,,,1,1,,,,1,,,,,,1,1,,,,1,,,,,,1,,,1,,,,,1,,,1,,,1,,,,,1,,,,,,,,,,1,,,1,,,,,,1,,,,,1,,,,,1,,,,1,,,,,,,1,,,,1,,,,1,,,,,1,,,,,,1,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":.7809778356491396,"LSB":.8615027898184475,"FSB":.2568517598414629,"HSB":2.8514971359386863,"SFS":5.575862178925046,"LSS":1.3729890463814793,"FSS":.5879398587349927,"HSS":5.471029512587892,"RED":4.798187152218626,"RED-WEAK":.40278862864522713,"RED-SFS":1.0734386708971764,"RED-NML":3.2049697858703103,"ALT-SFS":4.022305840335465,"2RL-SFB":7.017809595178495,"3RL-SFB":1.8684529408951036,"FLW":77.62540059631053,"HLD":5.913553464165272,"FLD":17.621869185309215,"RLD":25.834678170542567,"POH":5.993002298850751},"iqrs":{"SFB":.32152871771149216,"LSB":.6176435314475645,"FSB":.31096338684530644,"HSB":1.7735478381048648,"SFS":1.4939651461279677,"LSS":1.0977534718346913,"FSS":.4595895980484383,"HSS":1.918477654299335,"RED":3.2362601444538335,"RED-WEAK":.40936558299717785,"RED-SFS":1.0670610181922544,"RED-NML":2.1819544316714237,"ALT-SFS":1.8578899536025766,"2RL-SFB":1.3213699198010174,"3RL-SFB":1.668553388925206,"FLW":3.1055182640029244,"HLD":6.985061131187187,"FLD":6.499198283787923,"RLD":9.817643827671205,"POH":3.541923445822496}}},"words":layoutAnalysisCorpusTable(`the and to of in that it you he was his is my have as had with which at for but not me be we there from this said upon holmes so him her she very your been all no what on one then by were are an would out when man up could do has into mr who little will if some now down see should our well they or may am over us can more think room know shall about before come must only than did time two other them came door how here back good any face just might matter yes where hand house much night case way heard such made found never nothing day however quite away morning own after go tell right like sherlock their last say left through oh most saw asked miss yet eyes long side took first its once father street st too every round watson young find lady still these friend small take sir myself thought few why light off until business hands himself look make without old seen window three woman even ever let again put seemed cried having head went done those while something years doubt open rather remarked perhaps though chair get indeed name half between give great wife course always enough mind end knew answered dear same far looking place sat got against also police really anything better black cannot looked red son table turned behind brought front hardly hat possible told home leave life understand within already both help suddenly thing work gave minutes strange words being certainly fire gentleman gone hair papers point whole clear money mrs paper wish call set sure under whether another baker lay many pray yourself days large london lord passed dark five men met simon word bed doctor does since soon whom clock during evening four interest less lestrade rucastle across mccarthy save least moment note opened read returned road among ask believe country facts hour question stood story strong together companion fellow ll none sister waiting either entered felt rushed singular sitting use ah corner crime each else given going hear laid part seven able became best client death forward hope instant near sound stone used cut don family heavy letter new ran several ten turn coat colonel dr floor god hard imagine inspector known obvious past rooms six threw true white year ago coming coronet cry fear feet husband lamp late lost manner seems station taken walked want above absolutely air appeared clair dress girl goose keep letters marriage present remember spoke things visitor week alone blue cab called deep dressed drove held high john king mine office reason rose thank address began bell beside chance easy fact followed heart led married people photograph quick second square steps windows anyone attention bird cases eye grey headed likely nature next outside ready silence started step struck twenty because breakfast bring daughter glancing ground happened holder hosmer idea lane mother passage pocket poor sort sprang standing town whose carriage carried closed clothes cold drawn glanced ha hunter hurried maid mary mystery observed occurred person position seeing short turner wedding wilson afraid angel arthur body boy child city considerable danger doing drive important interesting james kind need order points public quiet remarkable roylott sight stepfather thin train account advertisement caught cause character close earth england everything experience fashion frank fresh hours laughed matters mean opinion ourselves peculiar problem quietly safe secret sent showed shown speak talk towards voice windibank written adventure advice box colour court dead details direction effect entirely excellent extraordinary figure finally finger hall hundred line lodge means neville observe others pipe placed pool reached rest return sign silent simple single slowly someone stoner suppose uncle wait afterwards almost along bedroom bright company coroner fell garden glad gold happy hatherley itself laughing lips listened locked love low majesty morrow news nor remained serious times water won yours afternoon appears boots dreadful drew evidence feel feeling geese glance innocent instantly irene league making meet miles pay pulled ring seem sit surprised thumb weeks wooden adler appearance arrived boscombe broad brown centre chamber change cleared confess determined dog double dressing dropped events examined explain full importance impression key kindly lit lock machine mad neither openshaw pale sharp shook shoulders show smiling sudden surprise taking third trust turning twice whatever whispered yard absolute answer armchair arms assistant band blood care caused cellar certain claim clay comes deal didn engaged excuse fancy foot force german later live object probably says slight society terrible therefore thirty toller truth view waited walk witness world wrong yellow affair age amid bad bank bent broke church clearly common continued darkness den died difficult early eight envelope evidently features follow friends frightened george glass hotel impossible lying master monday nine noble pass precisely presence private professional promise pushed reading received result run scene shot shoulder smoke sum swiftly thick top ve ventilator walking wall wrote besides break building charge clue copper deduce different edge example expected faced gems heavily horner horrible houses inside knowledge middle missing months moran nearly power raise ross running scandal self send signs situation slipped spoken stairs start throwing trap tried usual wood yesterday action alice alive arm banker beeches beg blow bohemia bradstreet broken carry chin cigar complete deeply doran draw fifty firm following grew honour horror human ill inquiry interested investigation iron keen kept knows lascar law lawn lens lip lived looks madam merryweather narrative number official often opium pair passing perfectly piece pips possibly practice precious pretty raised reach real results ryder sheet shining sometimes state statement streets subject tall traces trouble weary west wished wonder worn writing acquaintance american beautiful beyond briony connection contrary couple covered creature curious dozen drawing evil examination exceedingly fall fine fingers fixed formed fortune free handed horse hot huge influence jones keeper lad learn narrow neighbourhood opening orange peterson plain pointed post presume prisoner purpose quarter questioning reasoning remark returning rich sake scotland search seat ship sleep snow stoke strength sutherland throw thrust unless upstairs`,`-5630,2612,274,89,889,14,18,232,19,73,251,35,117,83,72,21,1,59,2,43,75,15,1,8,97,15,18,9,2,21,3,13,15,4,4,26,4,3,1,2,,10,4,9,18,,14,3,5,5,,17,4,15,,2,9,,4,2,6,3,16,10,4,1,19,2,7,2,1,1,12,2,,3,6,,3,1,1,1,4,3,,,3,5,2,3,1,,1,2,3,1,1,2,9,,2,,1,,4,1,,,2,1,1,3,1,3,1,,,1,,,1,3,2,2,,,1,1,,,2,1,2,1,1,1,,1,,,1,,,,1,,,3,,1,,1,,,,1,,,,1,,,1,1,,1,,1,,,2,,,,,,1,,,1,,1,,,1,,,1,,,,1,1,,1,,1,,,,1,,1,,,,1,1,,,,1,1,,,1,,1,,,1,1,,,1,1,,,,1,,,,,,,,,1,,,,,,,2,,,,,1,,,,,,1,,,,1,,,,,,,,,1,,,,,1,,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,1,,,,,,,,1,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
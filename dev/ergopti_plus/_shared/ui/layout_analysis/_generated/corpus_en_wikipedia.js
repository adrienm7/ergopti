function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`en_wikipedia`]={"chars":layoutAnalysisCorpusTable([`0123456789 etainosrhldcmupfgy,bwv.kTEASCIx-B")(LMPRF'UGWNHqODzjJKV–;:/é%—Y°[]‑QZ?X€$èɪ£ç ο +æüαÉ&íīμáāəːóί!_öˈëôðʃηθ{}ˑ̯τφ−ŋʒ̥ι⟨⟩*ēūɔλνσÎâøúʊʔκρ’≈ïñɑɒɚɛɜɡɫʰςχℤ=Æ×äêĀőřś̩̪̚͡άایṃṣṭ′″⁠<~ÁÓàãîòþęĩńŌōũƿșɖɾʁʈʌʍʱʲʷΔΩέήβγεπόءكلمḗṅṬẹἀἄὰὴ​ℕℚ∫≤蹴辣鞠麻`],`-2818,-452,1290,1164,47,-235,121,-46,-159,-540,-171517,65222,31625,3579,3124,102,3341,6935,1160,19303,493,5020,677,8741,124,4855,72,2195,2754,1455,978,206,2543,155,4697,649,301,50,334,26,284,121,258,143,145,33,1,46,17,29,54,51,31,17,14,29,144,93,25,41,5,17,10,175,21,246,26,11,15,109,36,25,76,1,7,8,,1,8,5,10,2,4,7,2,3,2,,,5,,1,,,,1,1,,,,1,,,,1,,1,,,,1,,1,,,,1,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"bigrams":layoutAnalysisCorpusTable([`111111111122222222223333333333444444444455555555556666666666777777777788888888889999999999e st hidaneor, t ntaeetoayaies  nofrniii  alr. rl l hcdtrmsvecolhom gnuocscn p anhteteldcei e nfibuonrptllrsgaospium c om uTmsntohfa rmsuas wiwswpe i i eioapvric w ectsrbulo obwe pradfaulgokc  fg aas rlgucgyugieb pd rea nb eu'eoI vemtrlEewqgdpum oodbb r mfykpmuratuCer sdvatLE p)0nnyfsinn  heufcrntMibgscUc0hlfiBdhf gkybFotRxrdw)kCRngpzo IaajNndsPhemS"ax;wd)ArEolASSASGkCG i(g exxc:ohAjyhLgPMn00WnWroBAFm2b0nKUWlADeHrpBNHUl5mWynJSgydz  eweJMrtP1SaEIdaHlLNaotxopM3TS"4sgt 0t-AHW9AxyK8cLbj67yJFsBGdn0hhDS"dCGlyOiAx RVkya-h–%is,Ocndei oDioDl19gPdAMeh BCI–sAR5TCThllsBrsSewCO - -yC-1BD'0Irubn2"-Gru2ky -ER (39dlu3ET CEsFey6Cs Pfg(BFIJo-OfPsy4nn  -8 -.EPVwx-BHtz08Lir"(Iy"w..05aku(-NOSp68k0CGVa°AGeKoo/0Ey 00FPTlnoy7FOktz"4IsAYy DEe(RgACNft--0027EFIhlnn (-0IOxz((019ddku---5Odp"(0FPQTdnyyy (Vc(.7Sbmst..EKirw(ESlmé "4SVgkst(-6ETgr"?Cdjnrx .1Upty-38COSUel(.ABC]hlmx (...6IUWffm–"79AENOZagn.COguw(.AKbsv """--5ddhkx..4APYbswé"--.FKPTUUabh%''((.8EEHShlnst ""--5FKNSgku((-145AABCDRabcdh"(-EGNOPlmy "'((--/479BEEPSTm"'(((--5AACHIJKOSVadhirtvç€"((((-28AELO]adddeekmnn """"(,--/2AAARUUasuuxéé"((,,-9AADORSXbetzzé‑— ""&((,,---137DDDEEEEGGMSTUdnotuxx— ""$%'(((((),,--8CCHIIIKKKLMNPPSUchmnorré—— ""--1233668BCDFGIIIKLOOOPPabceeeffklrstuvv° "(((--./13ABCCEINNOSTTUWccdhiikkklrrt£æé‑–– "',---//226GHIKLMOORRSTUVWbcddehiloqrwwyzèéί‑–""''((((,---./33?AABBCDEEEFFGIJLLMNNOOPRSTTTUX[acgghikmpprttuvz°èéαμ """''(..///1569:CCEFGGIILMMMMNNOQRSTTVVXZZ[]adddefgkkklmmmnnopsttvwwww£èééη––  !"$((),.///00011112333455566677778889AADDDEEGGHIIIKLNNOPRSSSSSSTTUV[[[__abbbbccccdddddeeffffhhhkkkkoprrrsstttvvwyyyzzz{Éçéééíôüəɪɪ‑––––—€  !"""'()++---../////008:AAAABBBCCCDEFFHIIIIILMMMMNNNOOPQRRRRSSTTUUVVWXYZ[[]aaabbcceffgghhhjjkkkmmmnnrrttttuuuvwwwxyzzzz}ÉÎæééíüēīŋɪˈ̯θιλοφ‑‑‑‑–—€⟩  """$$%'''((((()*.////00236:;ABBBBCCCDEEEFFGGGGGHIIKLLLMMMMNNOOOOPPPPQQRRSSSSTTTUUUVZ[]aabbbbcddeffgggghiikllmmmnppppppprrruvvxyzzz£Éáâééëððóóööøüāīɪʃːααμορςστ‑–––––––––———’  €      """""''''''''''((()++-....///////////11234445579::;=AAAABBBDDDDDDDDDDEEFFFGGGGGHHHHHHIIIIJJJJKKKLMMMMMMMNNNNNOOOPPPPPRSSSTTTTUUUUUVWWWWZZ[[[[abbbcccccccddeeeefffggghhiijjkklllllmmmmmnnnoooopppppppqrrrsssttuwwwwxxyyyyyzzÆááèéêëëëïôôúúüĀāāīīőřɔəɚɜɪɫʃʊʒʒʔʰˈˈːˑˑˑ̥̩̪̚͡θινοοοστφχṭ    ‑‑–––—————€€−−≈                         !"""""$$$$$$&'''''''''''''(((((((((((((((())**+++,,,-------........../////////////////000011112222222333444555555666667788899:::::<?AAAAAAAAAABBBBBBBCCCCCCCCDDDDDDDDEEEEEEEEFFFFFFFFGGGGGGGGGGHHHHHHHHIIIIJJJJJJJJKKKKKKKKKLLLLLLLLLMMMMMMMMMNNNNNOOOOOOOOPPPPPPPQRRRRRRSSSSSSSSTTTTTTUUUUUVVVVVVVVVWWWWWWWWXXXXXXXXXYYYYYYZ[[[[[[[[[[[[[[[[[[]]aaaaaaaaaaabbbbbbbbbbbbbccccccccccccdddddeeeeeeeeeeeeeeffffffffffffffggggghhhhhhhhhhiiiiiiiiiiiiiiiijjjjjkkkkkkkkklllllllllllllmmmmmmmmmnnnnnnnnnnoooopppqqqqqrrrrrrrrrrrrrrssssssttttttuuuuuuuuvvvvvvwwwwxxxxxxxxxyyyyyyyzzzz{{}}~£££°°ÁÉÉÓ××àáááááâãääææèèèéééééííííîïððñññòóóóóóööööøüþāāāāāēęĩīīńŋŋŌōśśũūūūūūƿșɑɑɑɒɒɒɔɔɔɖəəəəəɚɛɛɛɜɡɡɡɪɪɪɪɫɾʁʃʃʃʈʊʊʌʍʒʒʔʔʰʱʲʷˈˈːːːːːːːˑ̥̥̥̥̯̯̯ΔΩάάέήίίίααβγεηηθθκκκκλμμμνννοοοπρττφχόءااكلمییḗṃṃṅṣṣṬẹἀἄὰὴ   ​‑‑‑‑‑‑––––––––——————’ ′′″″⁠⁠€€€ℕℚℤℤℤ−−−∫≈≈≤⟨⟨⟨⟨⟨⟨⟩⟩蹴辣鞠麻`,`012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789 t haen n rne oiid tnserl rsdtcstf  gtocpws i foebim oeoaeeeae aamae eruhiasred cialrclitmehtlaoleslisrsyot,ecpsoanoniEtiTth oousoimAyphld.SemiualeCr1vgvdwiaing uhI,lypmycud(vloxBhdborgedlceuLMehvypcRlsrdri,aaf.aGuuPgpvW,oFimsgon2afbtctno uuaibsHbgsuiUkNmfs puiuuwgowr"a,ok,ouDt 0.y.tmbufOJrypak,nlaproysnc ymlzr.tukniesra.epvrn,sholy eiKtfweovylauq,t ,i rd.nbUe, hcsornaeVk1sybtay knrol,a,rok21ame.yamo. js'i ivle-epseeoKf yom-oe.plajq'suaifmo ajargxa.ia.h- -me ri. )db3,ccfih uei  ,e u  auikoo'r.-.iu,-laponucc5ii,nesl1  "0t.hvkq4,axxug.tgewtu"s–yi  fga,e omck'C-:phlel6r9otul,uo ts' b),ttuwf..d/dmu'a.,m-x,laYrx;A)c,O-8 yteieIejprslw","w7°bt[m"dhe,o1lu)i5,u,hctPrat5g3.zao2eicy,..y–EiahCdl:e.q %s'Z69aiubjzw,u2l'o).Fqpo)QrC;sPmb) ,"iw)-).glS'w;q oS8mvh EI7).)hmvEaf)fcypc4Iuuw"z-bz0poqi2t t'bf13va-".w).') €I)wI-onzCg)ci")s",ba:é,z.sS.n;R))AxB'j"f))NC wrlfXA678t,..-.n2T))i Ape)'b0.ub,-3,D'nry-WfiAFtfj)-u49t.Aed—drm0GS)o) ,Na,c)AtNS –Sr.Ad)çd;£AwDn–C.E))hyOr2–%%NRBy h--"nbBUhTAu .n":$h,4mBv,––– ipvCO-n."FTuy-FSByf.,bP 'té.:p o1o8GHbk–-vEys,o7;é8zg2p‑ÉSbdrl7 Ls-ABC.)pqghkyeseRh345-,TP)émVf/:,zmcw&CL 05124CN-%%),-.FPt.Dcl.l:é‑/.-.a.Hl1.)BLMWn;56JT%DSSDEVhuyA.P,y$rb":x);‑dité;FMPttr–%-d.JNTB.Bcn)NVdCs;md26—1gr:x/–j4uF1U7Dd3Ket%-wTPzNCCSEEFVsr)m–‑)è:fthq k1dgl38cOa889I.h%n–LTalGOCmFIkEk,y.'‑—?;';' /mugtrlαs7Dgmn69KP96WqHIbt ez)MFV,AD SElE.lE-H.SS)SATyEIn"–;f:h'w-é—]éu6r nn α⟨EGulrVCo)kr:bb%hIéR. NATé Pry)FL AqCP.D-ahs.:/qʒ–):")bé;té]–""zdër')fp2sovμ9c*+ k2gk:"m2dlcdecdefdcde-adfade-cefaefdEV.syqy7hô)bd-'GI,/T,FNORV)SRElpˈ_z8345616;f3568_044678/püdkuwIæ6T{?égvʃ,sy/hè.syctabtzntt/n̯o04Pbb2xÎ"NPRp)" 17Vj'Mfmpəˈ° :pMPakEFOHLæOMNéé'GMORE)2LSMNORgIi NSyIéMQCtAOT aibt;+ɪ–)v-:‑'/é—fíē i/;pfr—/ɪzɪ?jó—-Tzé"bc)—)/lm.ml .aarmm/ˑf]ηκοφίSber6m7 ɑφKM[58,Pcf'Juμ≈}";aoæθ/;bD;rfG,AhéMs–A-Bb,F)2HOözgo" IO'CRbDU'FawLOPtSa,MDGTn,Rè-PT)ow)(Chw̥–D]p]"é?vwèkjéī?z?zī—')cfkwʰEøüw'//f-cu3dnt,pl/əkndhnc āt ]θτίςο οιn5AELMUaoverssbm3=ÆĀɔχ—:JVY—KSdegiouwé Yy—+,OAEJc13EGbivxyðŋ° '::;D:—/°/2" IUXx'Pï'CFIRSmvüī'zEGúPVbyé2CEGMR/NQU )Vi:JöS,AFHIéā',.Tg"OPDERTéOJLvHIfs";Db–V EPWuü1arɫṭ:éíGLQVpzá?őSWɪː:Lɜkp‑hâiñ,kTW!/]ɔ−/hkáú?S̥?ëřː;H]bdɪ̚.èóô!]–M͡)/?]klw!?Juybhnkttut ',omn tnroṃ nsáːr]r/]/̯ /pɪbpðbdɪ]]]]ʃ/λομνστριηa'257ptBTw dfpu48).2<{~ÁÓ×ðŋŌɒɡΔΩβλμνστἀἄℤ−∫≈)(-Qqz34679UWCEGILMNORUbhk/jqvz£πτا⁠€ℕℚℤ蹴麻)VLg")2'(B),XzàνṬ:DKRTW]lnw/CHNcejnuz°ɒɜɡɪʃʔ"bm′+/;X/:;OS°ℤ;⁠−Gb "/;P]m+/x×″A′';​;″"0:dn ,-/1;KLOhjy&ILSsöī"/NRTY]fBEGJXhjô/GILXfow;BHPUnyêCFGJSWswü≤ ,DIOQö−";Lv,ASrsyöō)COTUrwäū,2CLNPXsá1GMUXôüī—:LRWy4ABDHKhz3?BGNU‑-CEHLsó-2MUrzøā12GUcó2Udoz'(+-2HSlu),HISUuö,.Xacituv Cnrvx..DMdefikouɖəɚɡɾʈʍʔhn]ëíîïŋʁʊˑ—’"/8;cgpzūɪʌʲʷ(?CEFMNW]èí—(Wíā̪!(ABKOPX}áóˑṣ−?]bdjkmnêəɚʊẹ–/zĩũūGYgæèā–—’⟩!"/;NV]wyæóńśːˑṣ.cdjɛ?cv}áéüəḗGPWqáèíòó̥̩—’!3Ecdväíā!EHJOíēī̩’:]ʊ—/:ɒ",;aq0?j}áâãðāīūɔɛ–Cvöāīɛ2GLP̪‑/:Géñśș–)P]lèí:;gw8:;Hmnqsx+TUváā‑']kęp{:}546703ncgs 1- ,dsznostp⟩clq)cikâ ,lotmɚ⟩aou  ,.izglnprs⟩,hnyṅ b .rskθnmceg .mns⟩i /ː /ʔ/kx]]nʊˈːðjŋːː/nʱdpŋʔa]s,]a]tɫt],]/ə]]eodh /drtz⟩neoəɪftvG−)θχ,)λο),ίίί)ρ,sάήοὴηάεο ηόίγρλιέὰονμ)ءلیكیام ksgaiū,σσ  34l, NdfimCDHVdpstCEMSco.y23NW 1569)))./ 0E 450hæðþƿː,.鞠),辣`],`-200,98,13,-10,-9,-99,-37,-136,-35,-473,37,738,22,9,6,-14,40,6,-2,18,-91,86,-8,10,12,-3,,-10,-10,18,-69,70,2,-7,-3,-4,4,-16,5,11,-158,152,10,8,-10,-10,11,2,-5,-31,-77,90,13,-4,2,-2,-23,36,-11,13,-84,82,-6,7,-6,-29,29,1,-52,-60,46,58,-7,-9,-9,-2,9,4,-18,-33,-49,59,-37,25,-9,-27,26,28,-15,-30,-29619,8213,535,175,1130,535,1800,647,801,96,1509,468,1049,658,36,551,230,635,122,69,232,178,691,225,234,22,45,272,17,18,9,233,193,93,328,84,108,108,140,174,93,65,460,393,22,12,140,121,136,102,6,36,39,15,20,9,8,10,35,164,24,212,95,29,130,56,185,54,45,72,74,52,9,31,16,8,56,71,7,34,22,78,142,2,77,37,163,7,4,3,95,4,83,24,79,10,19,10,22,76,23,51,18,7,12,14,2,4,43,97,68,5,19,15,25,15,17,29,55,9,1,8,6,7,7,19,55,13,36,21,96,12,20,10,10,22,66,5,16,7,17,33,2,6,12,2,9,6,15,5,53,12,43,24,16,17,23,,29,26,1,20,3,1,40,6,11,15,7,39,19,40,17,18,15,9,1,4,16,30,34,3,16,10,26,3,10,2,24,1,4,6,4,10,14,8,4,15,3,1,4,4,14,2,7,7,24,4,6,4,7,13,7,,8,3,3,6,3,2,13,12,7,13,7,15,4,2,11,11,5,15,,13,8,1,4,2,7,4,14,1,,25,7,7,1,,4,2,4,7,,4,8,5,23,9,1,4,8,3,4,8,2,1,,15,6,14,10,3,7,9,1,6,3,3,14,1,3,5,3,1,2,9,4,6,1,6,11,8,3,6,1,,3,2,18,2,7,1,8,7,10,2,4,9,1,4,,1,3,,5,2,,14,7,3,3,4,,5,6,2,2,1,9,,12,6,6,2,2,1,2,13,,7,9,1,5,,4,2,1,,2,2,2,1,5,3,3,,1,1,3,,2,1,1,3,4,3,2,2,1,,2,1,18,2,2,,2,,1,1,1,1,,3,1,3,3,2,1,2,3,1,,1,4,,,2,4,2,1,2,4,,1,,2,,1,1,,5,1,1,,2,1,1,2,1,1,1,1,1,1,3,1,2,4,,2,,1,1,1,,,,1,1,,3,1,1,1,,2,3,2,1,1,2,,1,,,,1,,1,,1,1,2,1,2,1,,1,2,7,,,3,,,3,1,,1,,1,2,,2,,,2,,,2,1,1,1,1,,,1,,,1,,1,,1,1,,,1,,1,,1,,,,,1,1,,2,2,,,2,,,2,1,,,1,1,1,,,2,1,2,2,3,2,,1,1,,,1,,1,,,1,1,1,1,,1,1,,,,,1,,,1,,,1,,1,,1,1,,1,1,,,1,1,,,,,1,,1,1,1,,,,1,,,1,,,,1,,,,,,,1,,,1,,,,1,,,1,,,1,,,,1,,,,,,1,,,1,,2,1,,,1,,,,1,,,,,,,,1,,,,,1,,,,,1,,,,1,,1,,,,,,,1,,,,,,1,,,1,,,,,,1,,,1,,,1,,,,1,,,,,,,,,,1,,,,,,1,,,,1,,,1,,,,1,,,1,,,,,1,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`111111111111111111111111111111111111111111111111111111111111111111111111111111111111111111122222222222222222222222222222222222222222222222222222233333333333333333333333333333333333333333444444444444444444444444444444444444444444444444444444444555555555555555555555555555555555555555555555555555555555555555666666666666666666666666666666666666666666666666666666666666666666777777777777777777777777777777777777777777777777777777777777777777777777777777777778888888888888888888888888888888888888888888888888888888888888888888888888888888888888899999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999999 th a no eiitioeanea aer stit s adnso as,lffeeot e s t iT nnt ac ahceen eeeiamsdt e cir.i vec dei  rspcte,blnmi trei ws ivnpeictss lerethtnaet oiti,dw lnrse  nem  o  ye metoo rosraeyihgrdhennsui t enwucs yo 'yt  suharle pewspiasowflor sdiaao t l nisln.Eohlcdnsrge ooetheoteard eayrnen rv lmat   l rtueabaorpp,u ds sh aeratbrc dccotr eips rueltooicotnaeisi stheg aEound  . fladnecoiou,tdnene aiahnufpInr caeeemdotilnailnrtcmsddoshranntdunsmmr adpaor nrmrblormdeaocnorhrgdceoulno isristri ctitadseub Lhchgo lsa eelnoinnr a delna sr unsiabhnivfry istugU,eenughimmn eey reergnsngu itnsil lminstaerefi  os hl ruu)atew lrtsylo eeifcp etnoqilrbfiu amootelliilmnaaaomprdtu eipmfieoelv,cot  orBunudr oiseoc irlmdegmcln ,t,hsue reu visanp eswtceree  ldgj feeotceepdklmnoyiwgyuu bceaeatdnaa vtdpehnyhlbf eo  .elsdrsfrvlmrb otuettip r ranegemg,lo ktpsdhntcisces rfw aoooyilmoeh,sttlp e  aai  r ho rudiry,fmprrrsw  lloo nsttyfkln  mns Ieehkiuukbbi gul lot nst glt tnarhhnn ar aenhoy mops cmrfgnws v sSdlnooosscc o adeftflr  Gimnwee nrvor.v )ehadeoraeimooamadsv.nrscnnpqfiudeglccigr .bcdelx b  Ehrrueinwgo0csaccdhiry mtNhnqt fimregs  eegmprraloreu   Teinos hhr  elmKdeeenr .dps,eu,ceeorsahi e ahoacehi Ceosyilnhoprt FPraacegnp iary aefgory,pr  eersu  alnoraaodelmmo  gptdlnstviplooprtvRcennor  adllopr),dm ..arr eefhos bdortegnnruus .bilpyaaeer  AadejlmnrwachlmnsusuFcdelms .aenrrsao acclww Cadeefpu acdfgptlnn cggrr Sv cdfgorcegnnz,abepsuyalouegryeeilmpyhhhmCadpbcgnorrsacdmoWdfrrt glopenrScellpttuvWegimmnrbeflnnooxcnor fos0FUbdttuwcffhillrstMabdemnrrrs   ci iouyfino iinop Cbdmnnrsy cenno Icdmort.aacfoo Gaeegi abhtydfghiiinrs ".efhllnoRdkmotuekoprfhilmppr,aaefgioorss Jaacdeehiowckmmnn gmopuw  abbhhlrsabcdegnps Mafnw,ccinop adddeefkoosu ISadhhnnr  ais  accfgheios ,Ichhii   ,abgoPallooosy efippppsu "NNacenttuu ,adefhkoosv,GWaabhooo ehllnr .bfggr   9AHefhnnorsdeegghhilnorybimmorrruxlnooozagmnn cdehmnsuu 0deghhilmnpstacdgghknorttgnnorst  .ginorsvwy bhimmttvyadeeillssy Sdillrrs ,,0MTWaabeefhkmoptwx  0adglnoo ,,.Ossz1Eabcccdflmostuy ,abcfgllnnptt,Wacesx Saegggnootxy AAACCaehhoswy,Baadmmnstv  cirstudegrttttuLbcdilru  0AHcdefimotuuuw ,hmmorssw  ,dhiilnst ;aadddeeeilorrst  ceglmorrrstv  .aaaaacdfgmopssy ),Teegglrs Wcfghpssstt  5adefhor   ARSaefiiilnnors  2CEbeeilmoprrss %Caddiklossuy (,Raaeeeilllnouuw  Paccdeefggilnr aaceeiiiimnnoorrsttuw 9Cabeeiknnnoprst   ,aadefhinoooorrstuwyy,,ABLbbccddeenoptttuy  Pacceefffghiiinnnnttuuuv 8hhiilllnoorssuuv ,CMSaaaabcdeijnrsw  CDaaeffgikmnnnopprr Haabddffgiiilluy   ,AMaccdeeehknoprrsvw    "(0AOTacdefghilllnprrtuuwxxy.2AIJJOWaeeeeffhllmnorsvvxy   056;AAPRSacdeimmnoooppprssy CMMRaaabbcccdddeefgikloprtuwwwz  (13IVaafiilmnnoppsstuuw  AJRaagmmnnorssty  (:Pacdeefinoorrstwx  "1Caacdgiillprrstttuuv ),;CFacccgglnnnooprsu  ")018Ebbbddeeefhillmopsssttuvx       HRWaaaacfhllnooorrssttuuy  ACIIMOSSaghhhiilmrsy .02DGHaddeeggnnnnosstttxyy   ,24adddhiiiilnoprrrtttuvyyy -AAbdeeefffgiklmnnooorrrrssstttuw     -002FWadeefhimnnooooprrttuw–   (.AEceeffffgiilmnnooprrssssuuwx     007DEHLOUaaaabceeefffhiilnrtz    ,00ACCELMPRSacddeghiijlllmmprssstwxyy   ,-AFGJJLNPPSaabcfghiiklmmnoorrstuuy .FOTadfhllooppttuvxyy° 07Gabbbdeefhhnnnorrrstuuuz    -255BBCFJMMaaabcccccdeejllnnorrrsswwwyy      ")ABCHIIILNSaccdeefgghiilllmortttuuxy  126BBMaaaaceeeeghhlllnnoooruuxy  (--.0DFFGHLSaacccddeeeffghhiillmmnnorrrsssy  0002AACCMSSbccceeeeeefffiikllnnnoopuwxx      (001339EHHISVcdeeeeefggikllmnnnnoooprrrrrrssssstwwyyyz(022ABDFJSSUbbcccdeeefggghhllloprssssttuyy    ",--0019ABDEGIJJLMOSSWYaabccefgghhiiiikllnnnnorsssttuwxyyz    (,.266GHIORUaaaabbdeffggkklmnnnnooopppprrrrrsttwxyy     )-.001229AACGSSaabccdddeeeghhjllmnoorrrrsssstuuwxx   -.1111ABBBIIJLPSSTTTaabbccddeeeefffhhhhikllllmnnnnoooooopprrrsstttttuuuwy     (--.0045ABCEKOPPRTUUadeeeefghhkklllllmmnnnooorsssuxyz      ")-1255AABEEHMNOOSUaaaaaadeeffggghiiiiiiiklllmmmmmnnooooprrrrsssttuuuvvyyyz  (--.00124AADGGHMaaaabbcddeefgiijllnnnoooooopprrrrrsstuuuuuuxxy–    "----.012578ABBDEFMMNOPQUUaaaabcdeeeefffffgggklllllllmnnprsssttuuuuuvwwxyyy     "..00000113489:AAABBBFHLNOOPRTWZaaaaaacccddddeeeehiilmmnnooooorrrrrrrrrssssssstuuuvwwyy      ",,-..0122333578AABCDDDGHKLMOPRSSSWWaaaaccceeeeeeeffggghhiiiillmmmmnnnoooooorrrrrssttttttuuuwxx        "))-..0001BBBBBCCDFFIIMMORSSTUaaaaaabcccdddddeeghhhhiiiijkkkkklllmnnnoooooorrrrsssttttuuuuv   "((,,----00011245589:;AABBBCFFGHMNPSSTVWYaaaaabceeeeeeeeffffghhhiiikllllllmmmnoooprrrrrrsssttuuwwwwwxx            ""'(--../001134456778899EEGIMNRSSUWaaabccdddddeeeeeeefffggggghhiiiikkllllmmmmnnnnnnnooooppprrrrrrssttttuuuuwwxxxxyyy–          "(------00122223334589999AABBCCCDDEEEGHHKKLLMPPRSSSUVVWYaaabcdeeeeeeeffghhiillmmmnnnnnooooooorstttttuuuuuuvwwwxyyyyyzç–            "(()).00001111124466788:;AAACCCDEEGKMPPPSSSTUWW]aaaaaaaacdddeeeeeeggghhhiikklllllmmnnnnnnnnnooooopprrrrsstttttttuuuuuuwwwwy                  """"%)----./001222244557?AAAABEHIKKLNNRRRSTVaaaaaaabccccddddeeeeeefffggggghhhiiiiiiikklllllmmmmnnnnnnoooopprrrrrrrrsssstuvxxyy         "%((),---..01111122367899;AAAAABBBCCDEIKLLLLMNNNPPPRRRSTTTUVVaaabbbbccddddeeeeeefggghhhhiiiiikklllllllllmmnnnnnnnnnooooorrssssttttttttuuuuuuvvxyyz           "')---000011236667889999:AAAAABBBDDDEFGGJKLLLMMNNNOOPPPPRRSTTWXaaaaabccddddddddeeeeefffggggghhhhhiiiiikklllllllmmmmmmnnnnnoooooopprrrrrrrrrssstttttuuuuvvwwwxxyyy––                         """''(())),--------..000000001111111222223555567799ABBBBBCCCCCDDDDEEEEFFGGGIIKLPRRRSSTUUUaaaaaaaabbbbbbcccccddddeeeeeeeeeefgggggghhhhhhiiiiiikklllllllmmmnnnnnnnnooooooopppprrrrrrrrrrrrrsstttttttttuuuuvvwwwwwxyyyyyyzé          """""((),,.0000011111122333445666788899999:;AAAAAAAABCCCCDDDEEEFFGHIIIJKLLLMMNOPPPPRSSSSSTTTVVVV]aaaaaaaaabbbbcdddddeeeeeeeeeeeffffgggghhhhiiiijkkkklllllllnnnnnnnnoooooooppprrrrrrrrrrrrrssssttttttuuuuvvvwwwwwxxxyyyyz°é–—                      """%((((((,----------..000000011223444467778899::;AAAAABBBCCCCCCCCCCDDDEEEEEEFGHHHHHIIIJJKLLLLMMMMNPPRSTUUVVVWaaaaaaaaaaaaaabbbbbcccddddddeeeeeeeeffggggghhhhhiiikkkkkklllllllmnnnnnnnnnnnnnooooooooopppprrrrrrrrrrsssssttttttttttuuuuuuvvvvwwwwyyyyyyé                          """%(((,--------...00000011111122222334445555556666788AAAAAABBBBCCCCCCDDDDEEFFFGGGHIIKLLLLLLLLMMNNOOPPPPPQRRRSSTUUVVVWaaaabbbbccccddddddddddddddddeeeeeeeeffffggggggghhhhhhhhhiiiiikkkkkllllllmmmmmmnnnnnnnnnoooooooppppprrrrrrrrssssssssttttttuuuuuvwxyyyyyyyz°è‑–––—                            """""""""%''(((()---------..//001111111122333334445555566667778888889999:::::;AAAAAAABCCCCCDDEEEEEEEEEFFGGGGHHIIIIJJKLLLLMMMNNNOOOPQRRRSSSSTTTUUUUUUUVVWWWaaaaaaaaaaaaaaabbbccccccccccccddddddeeeeeeeeeeeeefffgggggggghhhhhhhhiiiiiiiiiiiijkkkkkklllllllllllmmmmnnnnnnnnnnnnnooooooooooooopppppprrrrrrrrssssssssssssssttttttttttuuuuuuuuuuuvvwwwwxxxxyyyyyzèééί‑                                """"""""%''((((((),------------....///0000000001112222222333333444555556667777777888888999999999:;;AAAAAAAAABBBBCCCCCCCCCDDDDDDDEEEEFFFGGGIIIIIKKKKKKKLMMMMMNNNNOOPPPPPPRRRRRRRRSSSSSSSSSTTTTTTTTTUUUUVWXaaaaaaaaaabbbcccccccccdddddddddddddeeeeeeeeeeeeeeeeeffffffffggggggggghhhhhhhiiiiiiiijkklllllllllllllllmmmmmmmmmnnnnnnnnnoooooooooppqrrrrrrrrrrrrrsssstttttttuuuuuuuuuuuuuuuuuvvwwwxxyyyyyyyyyzzz–––                                         """""""""""""''((((((((((((((()),,,-----------------.......000000000000000000001111111111111111122222222223333333333333333334444444455555555555666666666666666666777777788888888888889999999::::::;??AAAAAAAAAAAAAAAAAAAABBBBBBCCCCCCCDDDDEEEEEEEFFFFFFFFFFFFGGGHHHHHHHIIIIIIIIIIKKKKKKKKLLLMMMNNNNNOOOOOOPPPPPPRRRRRRRSSSSSSSTTTTTTTUUUUUUUVVWWW__aaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbccccccccccccccccccddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffgggghhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiijkkkkkkkkkkkkllllllllmmmmmmmmmmmmmnnnnnnnnnoooooooooooooooopppppppppprrrrrrrrrrrrrrrrrrrrrrrssssssssssssstttttttttttttttttttuuuuuuvvvvvwwwwwwwwwwwwxxxxxxyyyyyyyyyyzzæçééôü‑‑–––                                                        """""""""""$''''''(((((((((((((((((((()+,,,,,,,,,--------------......////0000000000001111111111122222222333333333333333444444444445555556666666666667777777788888888888899999999::::::;;?AAAAAAAAAAAAAAABBBBBBBBBCCCCCCCCCCCCDDDDDDDDDDDDDEEEEEEEEEEEEEEEFFFFFFFGGGGGGGHHHHHHHHIIIIIJKKKKKKKKLLLLLLLLLLLMMMNNNNNNNNNNOOOPPPPPPPPPPQRRRRRRRRRRSSSSSSSSSSSSSSSTTTTTTTTTTUUUUVVVWWWWWWXZ[[]]aaaaaaaaaaaaaaaaaaaabbbbbcccccccccccccccdddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeefffffggggggggggggghhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiijjjjjkkkkkkkkkkkkkkkkklllllllllllllllllmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooopppppprrrrrrrrrrrrrrrrrrrsssssssssssssstttttttttttttttttuuuuuuuuuuuuuuuuuuuvvvvvvvwwwwwwwwwwxxxxxyyyyyyyyyyyyyyyyzzzzz{}°ÉÉÎæéééééééēɪαηθ ‑‑‑‑–––––––———                                                                                      """""""""""""""""""""""""""""""""""""$$$%%%%&'''''''''''''(((((((((((((((((((((((((((((((((((((((((()))),,,,,,,,,,------------------------------...../////000000000000000000000111111111111112222222222222222233333333333344444444444444444444444555555555555555555556666666666666667777777777777777777788888888888888999999999999999::::::;;;;;;?AAAAAAAAAAAAAAAAABBBBBBBBBBBCCCCCCCCDDDDDDDDDDDDEEEEEEEEEEEEEEEEEFFFFFFFGGGGGGGGGGHHHHHIIIIIIIIIIJJJJKKKKKKKKLLLLLLLMMMMMMMMMNNNNNNNNNNNNNOOOOOOOOOOOOOPPPPPPPPQQRRRRRRRRSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTUUUUUUUUUVVVVWWWWWZ[[]]]aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbcccccccccccccccccccccddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffffffgggggggggggggggggggggghhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiijjjkkkkkkkkkkkkkkkkkkkkklllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooopppppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvwwwwwwwwwwwwxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyzzzzzz£°Éæèéééééééééëöøüīīːααμμμοοστφ‑‑––––––––––––––——’  €€€                                                                                                                                         !"""""""""""""""""""""""""""""""""""""""""""""$%%%%%&&&'''''''''''''''''''''(((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((()))))*++,,,,,,,,,,,,,,,,,--------------------------------------------------------...........................///////////////////00000000000000000000000111111111111111111111122222222222222222222222222222222233333333333333333333334444444444444444444444555555555555555555555555666666666666666666666666677777777777777777777777778888888888888888888888888889999999999999999999999:::::::;;;;;;;;;;;AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFFFFFFFFFFFFFGGGGGGGGGGGGGGGGGGGGGGGGGGHHHHHHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIJJJJJJJJJKKKKKKKKKKKKKKKKKKKLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPQQRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTTTTUUUUUUUUUUUUUUVVVVVVVVVVVVVVWWWWWWWWWWWWXXYYYYZZZZ[[[[[]]aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccccdddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffgggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjkkkkkkkkkkkkkkkkkkkkkkkklllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppppppppppppppppqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvwwwwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzz£°ÆááâèèéééééééééééééééêëëííïðóóôöúüüüĀāŋřəəəɪɪɪɪɫʃʊʔʰˈːˑˑ̚θιλνοορςστφχ   ‑‑––––––––––––––——————€€€€€€−⟩                                                                                                                                                                                                                                                                                                                                                                                        !!!!!!!""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""$$$$$$$$$$$$$%%%%%&&&&''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''(((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((()))))))))))))))***+++++++,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,------------------------------------------------------------------------------------------------------------------....................................................................................../////////////////////////////////////////////////////////////////////////////////////0000000000000000000000000000000000000000000000000000000000000000000000001111111111111111111111111111111111111111111111111112222222222222222222222222222222222222222222233333333333333333333333333333333333333333333344444444444444444444444444444444444444444444444444455555555555555555555555555555555555555555555555555556666666666666666666666666666666666666666666777777777777777777777777777777777777777788888888888888888888888888888888888888999999999999999999999999999999999999999999::::::::::::::::::::::;;;;;;;;;;;;;<==?????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPQQQQQRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVWWWWWWWWWWWWWWWWWWWWWWWWWWWWXXXXXXXXXXXXXYYYYYYYYYZZZZZZZZZZZZZZZ[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[]]]]]]]]]]]aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffgggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjjjjjjjjjjjkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkklllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooopppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppqqqqqqqqqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz{{{}}~££££££££££££££££°°°°°°°°ÁÉÉÉÓ××àááááááááââãääæææèèèèééééééééééééééééééééééééééééééééééééééééééëëíííííííííîïððððððñññòóóóóóóóôôöööööøúúüþāāāāāāāāāāēęĩīīīīīīīńŋŋŋŋŌōőőśśũūūūūūƿșɑɑɑɒɒɒɔɔɔɔɔɖəəəəəəɚɚɚɛɛɛɜɜɜɡɡɡɪɪɪɪɪɪɪɪɪɪɪɫɾʁʃʃʃʃʃʃʈʊʊʌʍʒʒʒʒʒʒʔʔʰʱʲʷˈˈˈˈˈˈˈˈːːːːːːːˑˑˑ̥̥̥̥̥̩̪̪̯̯̯̯̯̯͡͡ΔΩάάέήίίίίαααααβγεηηηηθθιιιικκκκλλλμμμμνννοοοοοοπρρςττφφχόءااكلمییḗṃṃṅṣṣṬṭṭẹἀἄὰὴ           ​‑‑‑‑‑‑‑‑‑‑‑‑‑–––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––––—————————————————————————————————’ ′′″″⁠⁠€€€€€€€€€€€€€€ℕℚℤℤℤ−−−−−∫≈≈≈≈≤⟨⟨⟨⟨⟨⟨⟩⟩⟩蹴辣鞠麻`,`000000011111111122222222333333334444444445555555555666666666677777777778888888888999999999900000000001111112222223333334445555566667778888888999900011112222333344445566667788888888999999000001111112222333333334444445555566666677777778888899999000001111112222233334444455555555666666677777888888889999999999000000000111111112222333333344444444555666666666677777788888899999000000000111111112222222223333344444444455555556666666777777777888888888899999999990000000111111122222223333333334444444445555555556666666677777777778888888888999999999900000000001111111111222222222233333333334444444444555555555566666666667777777778888888889999999999theonadfidoninnnlgstcsret osea,rn   rft  yo   nhp atasichbtceTthmreorr d  nsle  is mace twe,ew cthwe.rous yesanbhy soieseetervtittpi sn aear  ounrn  ada a vfstaaclpfe,raer vnnomt i  di ie sg,trtw p  ose s mws yimeniceaape ehrtn rhramocs amnrcaleEac ie nreleidpaeetnt oas i gieh s it.tlaeIlineuat eiatarevs ll la iui 1rmoshleiC,ahurtnala 2er d,nnnlrhslsaiec easlsluns  Ep siir otiuguc r e  nLttri t oncisubcmneirinuinti ,ehps elu  nde oggtbstbseorr mtnooelweousnmtyuma  srlsset pmegr  ecgotmay  malnoaaoelMletU lesnf .tikhe    codmlisndueiceea.Bs  nrn  rdshereoel i bc mshceeerrmi  nassil  idt ytcbor ei sldr,p laasi i owRnwt eefxrglunoaailtFc nnitaosv e drctphierdalroeflrmr o tmaCpn rnoc lRdsolroggn i.arilo e h etedan bIis  srdmchrtlytohce  eeilqwwo rh i ,op aniserveh ,grait tPe. uaei  leiNcdSv ri iou ee,orefc t iszegegel aucu  o rewuioed rths o1  herllr eea v  t uilSgcvrmcEeaGetC nigm    ueiooeASuu sw o   osa (aafybtetrnlameailtaeiS fsGduesiiaflcbsaeglrctn  e,p opnoiAtaef,seioi1 he i drhpitovb  x  iikdkraeardlW ias  iL.moryxnelvo guspciha u sagnaulsc  l aukrcP je ceaMoWAUadoimomiyr0heulle mo KpooodueB fidplmdt  eoemon sk mAHahrt' lvtydFate iefstsmt aoo cl cdr  etodD Upibnenocyonlc ei oiiaiHrat rii  hNerseWn a oe  ttSqcdaerBJme tiry altam Wg o eovcuinpmfopmiao ' ccsMoiivygau  e.A   .yJ toegidr   y eoosrrei epeesmm eaIrmb  o mdeoja taaobtrri   e E vfeovufeH eklaiAoyemooirNuogrameiatPynuloaceTeieip rt.cge  rpppp   clfsalaraomhs orahduasadttgoh c ulo  aayM eoasigtia teoydief emp uox efo lpt pie oi0oKialupe, u baaruba orra  ovi1SSalLnta  bo hceirlAoe o n siehp ilunurobnc fl  ptHenar fL.oyo   o cnzgkcJ, iu .i aeieuw iretin iltpipe ipdralcuoimAonn l savb  ,ay tBu  hmsGSles oo uwls eeta Ram  e aoe moGm 'unx   npmprols ocesVogbe1a ei aitokaW nl uaqFef ciedrtae,bne er bertt iA.aegi sltlsk t neaehpei0ei kauadpCvo iovD oraaiDOatsonl iocrsu b e.ismgnueedmoriptrisumnna  s iOkdeeec bies enotn bssaylcieuiedce al  bih 1– igeyotao br nai aiadelrsefco jo sou aeo  sihaiii pan bso epCM,r  ds tt   t )e9aca ru  dblcen P pu  o   luei abopytDcspanoe rep Afrsahpg  mshe a r  pep iRgauoatl t   aoosau srd nOTtsiuan esbmaetoj aeuprau BT  ncrs :oC pu  d exgo fl  AGod y w beuhi"S ddrwy  i  peet B  rguhuat Ch eyre  chh(T,g i ncgEIRnetsgucdrl i 'mBs0laeaopdivtaa;pE hl ed lgemc k1 o  fkpo dtgxgniCert . cw hipi k(lsh pfnrrpeukmcs  herF,olonxd knrn ieiEos  won sc cerwnoi nl m  uyoos hdimraje amcpJiotesaweotglfmm ivvaocstiDtiugt  leao  ocrot iaiipsvuirtfu kt,COeumug elc.  asreieeVecce i  r,gl ur "BP fuxkounos esuo tui "(Het1,cnrc r  h e guat uwst ct g,gtaulil.cmr ardy fio'eopo(gy.0, ntlepio  o aeddo ,ob ypBaooimntru iuovwaoteaso obef aiea°18,silnebxeeefd h"leileENlaovxt  ksna s  GLt ry apr n gq  htetOS ,artoo asipa ut otlso5   oilaeieilddhdti  aEP   0,maelemdeel sao nlait ogao113FPVneehbdgkta  cafiwgs  ahdp AKnOFranaoye  tad ol 'Y5 0eeagov;lnsehkuc ahiue pFGT 3,dlooadpstoese fm'ispomntArruaa:ln,eyumsaegnens abtaqu turt(11ADc%24Aeiw f il qr.krrp o  n 1(Ehe nl nw   uymumsekowacd   amtop((2IO 2,egei2 dgsuselos al-prkeosi1FIe 2–chhsaiautbheoei'nno  d bhnimuaaicl"(1 l rlaeeeehebdbtl yos t i;pukty lrm( ovhnd moualit  eai nC(0tolalua "i  aity ow"ommroIQadS1 0lraIuae  eihoqtyyexo aavnprt)e  n o(FPeis  nauamntaoet oeim  o ltabtanahioioh Tk2.0eeoclput"-dl  iaet)e ao mti Sio1i" iiraoicsu  keilrrfu  aptad'ysui tufko"(K 2s2lr,ro.eeaiofhnosweiidoi w"fg -tpe,c"EITVu202s.00caeneeye stuyeiys ev  antorss   bou )fstu i ;sa1105griiueu'ir krc)bn   o  eeimooaiku)lb l(EIO  cc 29.nNaUaSaoiecBaeodyekouu olygorr 'ldgoure ip  tac we"(Rii  7.toa,xe efmsii basosei e:gly iu alp filufem.f  CZcos d3 0705 msluhtdmehy  aads aou sit a aemllmu dx eeWisl21345 aeoIPooaayehwlxis o  fhnw  e   tg emyye agullnsuy selulo  eno,dl c(2AOlwbt, 1  ryEx't oioKn - acdeiet efmors  ejs -lh empiza"""22mI E.6.tirelvuiicfi   cdlpybn fhouabdegnoxy  p  )uuaohmst.ccegksw  elneodrta2Ocps 01 1t parroe lrrooeiokpaolzu o)efknnwyziiddeetpy"elnprs i 1""2U)dmosS .  00lCCeUuaeopeu ,bblw,rb)fjsaaioy 'ai  emoty nz y kwfhimnste se)es(124A  7)1115 8 0.0  luCCaoiialuueuienstwyzach )iuadrsygks  "d agnw -acfmnsw   "ahhublpe a l"(05YpT  r 816 2  00   ciaeeiui oiroPaiuho mrvekkbelotuy . bhiucmnrmp  il)eh   dfn  gos m aehotgmp  i((2BEKRo   s 6 017Beeiu.ooeo Iaenepti  ddglndkou"-djsrxa -accfptu  emn  foeuy  lswz "uu 'k;hiwginsy(EFcfs  bccs 00 68    5  .loruelui.oooawae.ebfnsu k"diinorueffsn awdst  "acfg  og-crsdiioyy .y ebv  aeiei""((2689Uacuac,1oo19,16 9 %.)  . 0 8)daPaeatu i cu  .  ahi)--ddhwafi  nst ymrtx l emu aii -imrsw crxiuy )bddybe ehobcdi oaitu ):2""(((37Cs€iaFGdpty 1    00128 90234ntaa)ruaeanuaei,eaooaiaceuKaoao'eey y  beost tm omsmt bukoosç  fhouyya)-aaoddemsve os  "dnoeo (((2EEGILerzaaa  .0257)3456) ) 00 9  bdr)iorUno o)iohiurKao,   lptuwk;eo  -dnw -g  m oagegiop b   -cossw bflo ahopseo-aahsszbbbbnr  es """"((2349HHOOUdfm )Wp  Ramo4  87  )9 5)– " Rlrexuf  e iPioooa  hinsss  "h dlo-abswyels  ".s dsadllprs s  eno  sy-acgsubglpae cemstty eoo)fe a w""((JNNSX )Fp  ttw)0))0058)1))8–13  ,bdmoooaoodI.aauua ou.eo.ooyeeh.aidhx aflho aou aflnrt  m -otlnnot m efgiityyeo -bgoswwy npsuty-ers  :cimsu abprtootam,&(0346ARRSV)  Dmp 099.1,6 35) ) 258  )Tnpaiu,oomeDie eeuaeAEefraeoreo)eroV gmrubee   ")eiv eoyy  t  ehheilmnafnopel )cdkuy 2aopy 'aet girty y aeggppwé no--bsu.egtae in tmmr 1""(((((2699AEKKMOPSUUjluzaft.tar    Bbklmpsu).  001348,034468 1334 %,00  5 –leelru Ealraeiu.UnxAa.lo r i,aehowo.SS  )ccguyenootu  bcs:ssu -bbelprtx   egio bittufnpppv yaaeimsu  : --adisu   defp hsu     agmpuuyéns   --ahoydntxao -alt  "boptim "(-AGITop ;Bhm1e;     035  )12t t)7r )0))0%)58))499     )DNlua COo-erdps)lue Dn.oaeoaooVahuvuaiouueorIIii    lmnrtzabose horu  --hloorsyeitueeno-asu epro     iklouy---dijns   -alw ht :bdeiprssyy‑-hsw--aeitbllmaae ahnn at bepeFe1w""'(((34567ACDGIIIPv°é  o.11ETcn 012cefrsvw  ..0012301 2%)0896)3–-7 6    dlrw.lo BCahlouuziru)CSrtxlASoooy .couaaiou.auueAyeiu neioa  );bknqrruwyy   st.eo -aehy  "--.drafaaahr))-yyann  :aloacffkvya --deiloopsyé  bemprrs  as  -ehhqsx -ahrw    eiopyzalnptxeiiu  en   abesc$./3377889CEIKKLSUUWWcjy£ Wm fpw Nacfggiw  e -.679.2559– .5n–89 7–%12459 %28934   blriooy)EOiruNaouCTaaiBaoa PeGaaaeeiyaeAe)bCaaaruaaiipa n,aiaeyzz .no alm ')---ailnrrssyécgiiinpw iru  ))eio ;aelmouw'.cer aeil";hotw ")eyy   -.adtx --gvxy  asu");adkst    aabh--hiuyblrsyo .bddnnrreCrc  1t"""'((((344458BDEGKLOOU[eoop HLccnsww  s112a  ARRehqrw H . 1..002379 0 .0t– 04    6  ,6  6 %)2891356         dgtvo AJlyei ),CEFinxTeaoorauBnnsEeeeeeiaaiHaoElrvuaouPhmyOou   EklpIiaer  aadlnrrsxxyyy im   )aeehhisu .mmtu -dggimnrstxy gt ";ahnoy :imoosu     abckllma  -air ---:fglpyy  ns"bdegjjkottyz    --bgghhuy airtt -/aaces "'-aaabddeego""--aikouybbhinnprssu4e  dl itteepszendrαl""''(1333444556ACCIIMNORSTTXZZ[£SUdlnrsu) A0EIOmp 63EJMeefglort  2C Is   )-.357 %0  %..46   )34  .)3567 14  )025–,.3466  )025778    Bllpttvzaaeu   ACeioo)VeeiiiCNTpAaaLio EISs   inuyoeeouu-aaods  eiloFaaeiooé)AaahilquCEVaaeeow   N..-  )dfhsvxy bu    .ahko  "-aeefimoqs ---?bcddeiinnrst     -it ""nnnouu  -moot-acdkotèe   -.ddiklmpsuuyy  ";aiins  -adgktu'---gktxx pu  )-bbdfinoorhsty/eeosty achijlllnnooprtxae'muhy  dgmsstz tz 11""'((/233455666899ACDEEGHIILMMNTUVX[[[gÉ€     Aaepppss )3BCCGHIbhillpss :  "FTWbddeeffhnnssvw   )1mo %-.0134444667899cde    ,.134679cdef– ..012458d   ,0133355788bcde  ,.0016 -.1157abdf  .0012567889abde–,004cef01355566addef  %146d     h ""      AADDFVdflnnprt )eouuFPaaoréPaau Sdimqv).AACCSaeeeoAaiTeiouyô CPadmnnss    aaeh.ioeooCEFSo,.bmru)/hioo)Paeiou ,Citwy..Taiou  ))KNNioeiy_z     8:cddehkkknpprttwy  -3456eiinooort  '16;cddfhhkkkltu   -3567778_bcdfffgjnosssuy–  -022466888deefjmmnoorrstvwwxyyz 114678f  :i ")eelnptyyü  ).accddddeefkllooooosxzu    '-ahiosy)-defflp  abbeelmnouw --fkkyyç )-Ieklmnoptuww‑aaeehmopsæ "--6Taabbgiimnotttuvwy   '-aahooopt      "--bdeeefhstu attxx,aaer     )ehiprs  coot  )-aalmsèordagzttos1bc""""''''(+///////445566788889AAABCFHILLMMNOQRSZ[dgioyÉÎ€ AATafkprsw1   Ans12ACCEIIMRUUeehmorst 1   0125781AACILLPaefgoo  578M )rt   -...2346–      ,,..6  ,12557     ,,....0289  ,.0344677 .0123     .357999  .18899       -.224   -1268     p  ")BCFNSSSelmmmruCTTeeeoou  .AADEESyyæ  .PaaeeooouyCEFdilmnnnuuvxy)CeiiluEaiiouuaaeiooué  VVto  eeilny')Aaaaeiilo2eu AGaaeeiooNdr AAAaahlsuiaeeiioouué   ACFPVaaceiky  AFOaaaaw)nrsIiiThiiioIhln ; defhijkllnnorsuuuwy aeoy    aaikkostuy– -----.aaaeegilmoostvé‑  '-----.//beklnotuyyyz  -ot  )deimmorrsy "--bdeeeiirtéē‑      cceennnrrsssttxzaaaau   ";afhiikmnooyy  )----aaklorstuy  "-.abeinpst-----ddddddeeggiilnortuwyz‑  "---dddefhlmmprtuvyy‑ hhoos  "'-:acddddefnppy{-cdeehhkmnquy—----?aeeffhhpsstu    -Teekmmnrstvxyy 6aeios   bcdddir  -tu "-/acddhiinnnpw  .aic.Cmtld  bnrrrmn μη1Sbcr  1129Paii  ""$$'''(((((*---.////01345567799ABBCCEEEFGGGGHIIIKLMMMOOPQQSSTTUY[acdeefiikmnrstyz£É       BCCCDEFGIIIOPTabbbccfhhiinoprt125   ,      ))Plmprt"02333344578AAACEEEGIIILNNOSTUbcdeklmppssu       2344456111ACCDEEJKKLMPVaeefgghjkmnnps   0;  hæə   %----./1126889;s°  ,-..02455589:      -00346678b–    ..22278D     ,.00122345678899––       ,-..013456788 -..0044456778;       ..00233555778 ..0123457889–       .0157799     r     f     BCCMabccfkmnu,EMOahiorré DSaeios))ParrrrsuuuABCCCDPPRSUUdmmrv,CCNeoraeehiooouöTaaei  )BCGTblnaeou aaaehoo)Ieeiué'EEbioruy IMPUaaeeiiio 2CCFNSfglrrs   SaostSa,Seehhiu $CEPRaaaeeilmppttué),MPPQahowyè KPSSTlps  DOaaeeiinp  . "-abbbcddeghhkmnnnnnnopsttxyzz      )--aaaabbbdhiiimstuuvwy–  ":aaacehhikkoosttuy   --/hnpssuyy–—   ---.]ccddffgikkkllmmnppssstttuwwwyyz    --eeefffgoorsé   --?aaabdegglmmosvèé   ----aacdlmortyéí   --aaabdegklmmnnpprsxxzaao  -/aaeeehioopssttuyī    "-:bbcdddeellnssssuyy     -2?eefiilmnoossssuyī   '------aaadeeggioortttuy‑‑–     ))---bcffgghkmmnnoppttvwwwwz    eeehikoopuyé  '-----;aabbcefggkkklopprstttwyyzééøü—       --./?ccdeeefghhiiiimnsstyé—   --.aeehhjosstuuvyzéóʃ–—      acdgijkmmnnooprssstyz'aeeoyé   "-aflnsst       /aceeipty   ---.adeelmmoss  acem1 d s  ,.llosvldncmā]θτίααςφοιίns       138LMovarsbm113     """"''''(((//////011234455666777788899=AAAABBBCDDDDDEEEFFGGGGGIIIIJMMMMNNNNNOPPPPRSSSTUUVVWZZZ[[[[adfghhijklllmmmoopprtuvvwyÆĀφχ—€€€"  .:AABDFFGHHLNRRSSUVW[abbccdddeeffggglmptttw8    )          AAAKSaammrsttu""")0112223455778889AAAAACCCCDEEGHHHIIKLLLNNNNNOORRSSSTUVWabbddeefgghhiimrssμ≈   "}" ,  001123334557799  0001222244456789AABCDEGGIILNOSSTWaaaabbeeehlnprssstuuv     0011123334456679Jc       2Gfhhlprsstxðŋˈθ   ,-.00223333556669–––     ),,---112334478–           %',,,---...12466778889–  %,,---.013455667789b       ,,.0122233455;–     ,,...1122244688999–      %,,,-..01223355678–        %,--..11122446678        %%,.000135556779:––    ,----..02344599°––      2          "    ADDEEFFFGNRSXbccdeilllmmrtt  'AFFMaaeiillorrï      .AABBCDDHILOOPSahhllooouuy   'ANOaaeeeiimouvī   ')-ADEEMTUUUUaabdddgrrtxz EFGISTaaeeeeiiiiouééú )277AHLNOPVaaaabehlouuuué.CGMaaaeooooouyz    '')EIMOQSUaglmnorssaaaaeeeiu    "--:Jaaeehiiill)AAESaeeouuuuyy)),.AFHLOOORSaaccceiiioréā  ')),DENNPaaaeiou  '))2LSbcmnnprrrrsvvwx  )STaaaeeeehhiiou u)IMNPPaaeeiooouyé    $$.AAAADGINNOaaceehiklmnoootuuuvAFFHOOSVaaaeefiiiooooouuuy   ";KNNRlnpr– )ADEEIaeioooo.Eaeehhiiior Iaaeeaaeürsswˈ )        "(++---Cabccdeefgggghiiiijjkmmnooopqrrssttttwwwwwxyyyyyzɪṭ    ---aaabbeeeiijtttuyyy̥  'DLQaaeehhhhiikkkkkoopqsttyyá– ''-----?aaccdddegiosuuwwyéőʒʒ—   '''-----aabbbcdddeeeeggghhiiijkkkllmmmnnnooppprrstttuuuuuvvwwyyyɪː——  "')))--/:Laaeefiostuy         ''---.aabdeeffghiiikpsuwyyy      ----/aaaabeeffiklnnrrtttttttwyâé‑‑     )------abdefgghijllmmnpprrrrrrsssstttttvxzèé,ekuu  ))Wbbdeeffhhhilmnorssy    !'-------.?aaabbbbddddeeefiikklmmossuwé   ')aaiioorrsssyáééú   "'-----?S]]aabbcceeeeggghiikkkmmnnpprssttwyyzɪ  -----?aabbbbdefffghhiikklmmnnnoorttuvwwxxyyzëř      "").;aaceeiiiilosuuwyééɪʰ̚  u   )-----..Ebccddefggikkkkkllmmmmnnnnoprsstuuyyy   !"')))---.?abbceehhhhhikkmmmnnorsssssssttttttyyyz–————   ------./M]aaacfgghhhiiikmnnoossstttuyzzëëë͡––        aaabcdeeeeefffgikmnnnoppprssstwxxx    /aaeoy       --?aadefinorsy       )-cilouwyy       '----.?Jaadflmoorrsy    )/aeiloorsyzz1Cnkntst    aeeglmnrttut',ano/knmhtnrrro/á//r/tˑ̯]/̯pɪfðbɪ]/λοομσο τριη111el   02237778TUaabstuw111127.              """""""$$$'''''''''((((((((((((((((**+-----///////////011112222334556777788899<AAAAAAAAAAABBBBCCCCCDDDDDDEEEEEEEEFFFFFGGGGGGGGHHHHIIIIIIIJJJJJJKKKKKKKKLLLLLMMMMMMMMMMMNNNNNNOOOOOOOOOPPPPRRRRRRRSSSSSSSSTTTTTTTUUUUUUVVVVVVWWWWWWXXXXYYYYZ[[[[[[[[[[[[[[[[[[[aaabbddeeeeeeeffghiikkkkkklmmnnnnooopqqrrsssttttuuuvvwwxxxxyyzz{~£££ÁÉÉÓ×éðŋŌɑɑɑɒɔɔɡΔΩβλμνστφἀἄ–€€€ℤ−∫≈⟨⟨⟨⟨⟨⟨     ")            (-AAABBBCCCDDEEEFFFGIJJKKKLLLMMMNNOOOOOPQSSSSUYY[abddeeeeffghiiklllmmooopqrssssstz——111122346789U        W           AAAAACEGILMNORUaaaabcccddeefffgghiiklllnnnooprsssstttwwéé  """""""'''))/011222223333334444444445555566666667788888899999AAAAABBBBBBCCCCDDDDDDDEEEEEEEEEFFFGGGGGHHHHIIIIIIIIIJJJKKKKKLLMMMMMMMNNNNNOOOOOOPPPPPPPRRRRRSSSSSSSSSSSSTTUUUUUVVVVWWWWWWWWWYYaaaaaaaaabbbccccddeefgjkklmmnnoooooqrrssstttvwwyyz£μπτا⁠€ℕℚℤ≈蹴麻         "")V——"Lg  ")++2            '(001111222333344667777778888999B   ),000011112333444445555555556666788889999AABBBBDDDEEFFFGGJJKKKLMNNPPPRRSSTTTTVXaaadeeghiijknnoopssssstttuvwzàνṬ              """''....00000011111111222333444445555566666788889999:AADEEKRTW]elnow           ))/1122233CEEHINaaabbcdddddeffhiijkkkkkklllmmmmnoooppsssstttuvvyyz°ɒəɜɡɪʃʔˈˈθ            "),,,,------000222233344445555667777777888888999bmsss°–––– ′           %%%+,,---./111223355566666788:::;X°°––––         ,-----../002333667788999999:;OS°––ℤ        %,,,---00001122233344445557899:;–––⁠−           %%,,,-----...0112233455666778999::DDGb–           ",,--------../011334445557899::;P]bm––––——              +,,-----../1233445567899bx×–″         ,-....//0000112334455566777A––′          '),,,--....0111224566789:;​–           %,,,,,,-..00111344566667789;––″              "//0:dhn                    ,          -..../1;AABCCCCDEFGIIKLMNNNOPPPPRRRSSTUUabbbcddegghijkmmmmnnprrsssssstuuuvvxxyz        &)).ACEILMMOPPSTaeiiiloooorsuuuuyöī               "))/AAAAABBBCCEEFFHHIIIIJJJLLMMMNOOPPRSSTY]aaaaaaaefiiiillooooruuuuyyé–––     --.ABCCEFFGIIJOOPRRSSVXaaeeeeehiijooooossuuuyôüü         -./AACCCDDFGILMMNNNPPPPPPRRRSSSSTTUUUXabccddddfillllnnnoprrrrrstuuuwxy     ).;AABFHINPTUaaeiillnouuuyê    )27AABBCEEEFGHJNNNNOSWaeeeiiloorrsuuwyyü≤ ,.22DEEIOQRRSSaaaeeiiiooouuuuuzö−        "//;AAAAAACDEEEFGIIILMMNNOOPPPRRRRSSSSSSTTTVVVabbcffgllnnnorrstv  )),......ASVVaaaaaaeeooorsuuuyöō     ")-.COTUaaaaehiiiiooooooruuuuuwyäööū   ',.2AAACEELNOOOPXaaaaaeeeeeeiilllooooosuuyyyáééé      1CCCEGIILLMOOPPPPPPRSSUXaacccccceeiruuuuyyyôüī—      )-..:AAACCCCDEFGIILMOOOOPPPPPPRSSSSTTWaaaaaeeeeggiiioooouuuy           ""')2224ABCCDEEHKLLLLNNNOOPPRRRRSSaaabcfghlmnnppprrrrrrsssstttwz                ..3?AABCCDDEEGIIIILLLNOOOPPPRRSSUaaeeiiiiloorrsssuuyyéé‑    -    .AAAAAACEFFHIIIIIILMNNOOPPSTTTTTaaaeeehhiiooosuyyéó         $$$$))-2AAABCCCCCDEEEEEEFGIIJLLMNOOOPPRRSSSSSSSTTTUVaaaaaacceeeeehiikklmnooooprtuyzéøā              )).12AEEFGIIMOOQRRRSSSTTUVaaaaaaceeeeiiiossuuyyó     ---.2CCCCDDKKNNRRRSSSUbbdknnnopprrrrrssttttz        '()+-2AADEHIOSVVaeeiilu  ),.HIPPSUWWaaaaaeeeeouyyyö  ,.IVXacituv Cenoorvx.aaeeeehhiooouu.11DMaabbbbdefikloppssttttuwɖəɚɡɫɫɾʈʍʔˈˈˈ       ).hn    ""()----------.;C]aaacccdddddeeeeeeefffggghhhhiiiiiijjjkkkkkllllllllllllmmmmmmmnnoopqqqrrrrrrrsssssstuuvvwwwwwwwwxxxxyyyyzzëíîïŋɪɪʁʊˑ––––—’        ")--/8:;aaaaaaabcdeeegiiilnooprrsstttuuuvyyyyzééííūɪʌʲʷ̥     "'())----.CDEFGGMNVVW]aaaceeeeeehhhhhiiiiikkkkkmooosttttuuuuuyyyyzzèí–—         "'''(---------.///W]]]aaabbbbbcdeeeefffghhimmnnnoooooooorrssssstttttuuyéíāʒʒ̪‑‑‑‑–———   !"(,,---------../////??ABKOPSSWWXabbbccddddeeeeffffgggghiiiiiiiijkkkkklllmmnnoooooprrrrrssssstttuuuuuvvvvvwwwwxxxxyyyyyzzz}áóˑṣ‑‑‑‑––––––——————−    "''--------//?]aaaabdeeffffffiijklmnoosssttttuuuyyêəɚɜɜʊẹ–        '-------./aaaaabeeeefffgggggghhhhimmnnnnnooorssssuuuwyyzéĩũū‑‑————              ""'''---------///GYaaabbeeeeeghhiiiiklllmmmnnnoooorrssttttuuuwyæèéééééééíā‑–—’⟩         !")------------/;NV]aaaaabbccccccddeeeeefgghhhhhjkkkkkklllllmmmmmmnnnnnnnoooooppppqrrrssssstttttuuuvwxxyzzæèéññóńśːˑṣ    .aaacdeeeiiiijooɛ          ""''),---------/?TTaaabbcdddeeeeeeefhhiiiiklmmmnooooprsssssstttuuvwwwwwyy}áéüəḗ  "''''----------//?GPW]]aaaabccddddddeeeeffffffhiiikkkkkklllllmmmmnoooopppqssstttttuuuwyyyzzzáèééééíòóɔɔ̥̩—’−−            !''),----------//3Eaaaacdeeeeeeeefhhikklmmnnnooppppsssttuuvwwyyzzzäééíā————          !"')-----..////EHJO]]aaaaabbbdddeeggggiiiijkkkmmnnoooooooppssssssttttuuuuuvxxxyyzzzzéééíēīɪɪ̥̥̩‑‑‑‑‑–––———’      ""'',------:]aaaaaabccccddddddddeeeeeeeeeffggggghiiiiiijjjjkkkkklllllllllmmnnnnnoooopppprsssssssssssttttttttuuuuuuuvvvwwwwwwwxxxyyyyzzzʊːː‑‑‑—                 ""'''-------../:HH]aaaaabbcddeeeeeefffhhhilmoopprsssssttttuuuwyyyyyyɒʰ    ",;aquu       '',---------./0?Eaaabbbbcccdddddddeeeeffffggghhiiiiijkkkkkkkllmmmmnnnnnopppprsssstttuuuvxyyyyyyz{}áâãèèéééðóóôôāīūɔɛɪɪɪɪ‑–————     "'',-----------....///////::::;C]]aabccceeeeeeffgggghhiikkmooopprstttttuuuuuvwwzzzzééöāīɛ————————           ""''''),-----.////2GLP]]]aabccccdeeeghhhhhhhhhiiijlllmnooooooppprrrrssssssstttuuvvyyyyyyyzzzééééóʃʃ̪‑–––—        ))/:Gaabbbbbbbcdddeeeeefffgggghiiiijkkkkkllllmmmmnnnnnooppppprrrrssstttvvvwxxyzéñśș–    )/444666P]eeeeeiiilorsuyèéí        ")--------.//:;]]addeeeefgkklllmmnnnnnnooopssssuuwyyy          ))------8:;Haeeefhimnopqstuxy    !!"'')+-------------../TUaabccddeeeefgghilllmmnooooprrrsssuuvwwwzáā‑————              '))---//]aaaaabbeeeeeehhiiikllmooosssttuuuyyyzzzęcp{:}51111222222333467    03CCncgts 1- ,dnsttzntost p⟩clqs             )aabcddddggiknoooppprrsstvvvâ   ,aalnnnotm/əəəɚ⟩aou  ,.iknznnghlnpr  s⟩   ,hnyṃṃṅ b   .mnnrs//kθnmssceg .mns⟩i /ː /ʔ/kxːː]/]nʊˈː]]ðjŋːrrː/nʱdnptŋʔˑˑ̯̯̯a]s   ,]a]tɫt]  ,//]/ə]]eobbdffhpp /drtz⟩ddn]eoəɪ]]]]]]ftvʃʃG−)θχ,)αλο   ),ίίί)μμρ,sκκκκάήοὴηοοάαεο ηόίγννρφλιο έὰίονμ)ءلیكیام ksgaiūaa,σσ  ''22345577l, Ncdeefimpptt             000222333344444555666677888899AAABBCDEEEHPUVacdpstww  CEMSaaabbbcddeeeffiiimmmmoppstw.y23NW 111222445677889)))./ ))0E 22450hæðþƿː  ,鞠),辣`,`012356901235678901235689023567890234567890123456789012345678901234567890123456789012345678901234567890123450123450135690240235823460250134578025603703690256368945670401280601234789035679045670123680267012345890146790234503567902567890356714679023690456790124703580567901235689013458901459023457890123456789013456789012346781356134567802356789017012345678901235802678905678013456789012456790123456780157901234568901345790245678012345789012345678901234567890123478034567901234580123467890134567890123567890235678901234567890123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890134567890124567890123456789he fdn  n ngo  t   io   oa  r  e tto oeta rtats ror s saee edh  aernseaeic tlniactsol sTiir  hithaaa omrtt   ttya phnt us erneinarosf ctt ltmorneacwbsinotweieirnaaerx al iaeaom itnwaesttrasl eeyeieeirensoteo o teddctdrtaarr eetftiotpphiolecmetisnthct Igem sneel nrdhErn,tvbee idsicr senlnyngnsteannn niretaeaiacsonnt9 eutoeeao nati eslrb0nol  tesuiitsencnlpss.ipir, cculAicnlft erhshsoptn1doh dlsiar lsclloaersdsadtiscp mel wdiccssorcnheoe iuessykcia nn eelscpym  gavoa eeeicuahere mwcsrueal mhilianrtusoaisunCldi.ib hmeen1cwsr  utsedetininrc rmeptaibUmittsetrsogrcahhbt indnyapmediyh ceEre wi eeotllansydei psordoaftswnes acdcapyulefsdllierhtgotisgiiosfige oioveipysldemta,plosiihuipiiwteyoeeniyrenets delapmmcrpnsnibaultdsnc,iopieue ,hrouahocvrau olSvydni mhwt nt aaeiA iartoptad rtcacbiocnoiutiSga(adbpfs detuimhBa,enagope2laasimnbo ebdmdahiue Rm8esolceuafdmrcoofuddmicaiesptUsmryeamcei demal,gvcenhetsordpebpu cr1gilsr  eooogessl inseomt.esrcaoobeyho,dosyicaufvw urpucpgsulmi .lsbn7uacfop sootoviimlaireg ane mri,sahblsfMsa  rk tlvtiuorliakfirHmwor,eniucenGarmreoerOe,Sh,mouer kisssden g olsielsiteienrs,alaEfteto uaFMdvdilneisLbmefirtsdao  sourninpeiaeswFtnuludre.yidcol e(KhgaargwuemadrmtkC ncploerermpnsAeero.aieTcpdthhiseueuiateo glimrserdhyomolcelfbeoteve ftoeftmasSraeiulve,iccada lBWt .a2sllyaraCrr,Pruvi ctdCglv iioIdrrueiENrdeu. ospusnlsyrasuWlagaEiinwipttaap ayd nemopornatteeteafm,o ieicmomr.ccclbot tddSdoeli lnweeo se cmcio wmejadrstuolayaawo1nvrKe gleftkicfaankbiom.ycsfwlui(mtifrorf erumvcolv0r nyeapd rlhlbwilarlre.dUhgeb6aiddiubrulunhukvacouulWtIinanfnrnvaptsaueihLf,cwotir,mbmee nsp1ghvm,na.ehu Dgnl zBlvrdlinlfrotmdta rnrqnreeiiykpbm,fhkope"ulajts k L.oiwwaa ouyieeorla y,ArthtCinaSRvApvwFywamvssicLoofa ieua,fno,oicrev5ibllnlpylenhLdorm,uirlCit,soaix l-enqogita e"rc twafDuai siErNramnni,l0olginrdipladgvlaiPlamrdatvhswoede uouaHreo r,si'lrsdalnlo,ss,ebnvtib,Pmnelkt,yAjtd Bt ts,nio tpouo.let.ciugeMgsz,E0 Nsaeao,nu(liAkgdgktlvtfll. argumRays1bmwJT,dormsokam alpiGariu bMdspllyGgRhv  trrcoaiTAeosu,s2eBiimbrACNirggRlspumeuholseacgrelCgrt riaeRbs,adMrh,"ctahBoai mflllJ,hLA cgutsi.i'Selehistm,C .iotdamo"p.c ammauoPIoyd.G oettdHPiOmeuunoeS(tusgl.plgo's-rtpGaona,tGgrsteq-vyiuarreruuMuids,isPTe,uaa uFtMioumsugnr,urliosvzusaCltasdvm .gaufv rlorg(out,ep.cEe9Ibovl o hietiu lrtime Lle1lvadW,ecp,Ji octhma oihB1sloe luoh ai oeyop.zxlmH(s 'G .DrspssjlSgeAbFWs ud furg.pie,vceieeflca.gsnc eyt sHqiopua,svohmsroSvu.cnvLflvwuNttntouardi.ysTim OrnrsloP yo fJbf,.e-wenaof2dIWi etEmgScllvtsisoenloEyhit2yeaiatuih80ceeywoV2onfPeb sEsalocerB. eamldt.gr,-via,seesr ,tau2uo   a  apadaDKrm l,yrt k 1ntindscbusellrmcaiu wbr,t1uaxfotsnwC7t lcf-wr ylgiaar y.ninditcyooh(Selm,E.kRiuhte.rnh'BlOnu(B.as cyi t.ygwnbpbtlunlCtrpai0wDirrmbmvlt.-ro.soCknsiaop  ptaa,iopsoSo ob)ywz.Rwgin240ahai seemi arg(ugecaiaGWsmgeWdeo2Aiy xcimCLe.-GcaDso a cnrope va,oaichRi.pscPiulu1  uyerbgtuc-u lAaosriscpahpecgrp pv e sm.vcaumucGys.gufWoebhs 3bre 1  lcayuFbs1uy sboiIyLMas9ogy.UtiCuaNRTspusoeysftpu,FHIrmuooEI1Pvm0 syrs isnkxoitn)ulacsa xqen.lIuO41teutnluseuybucas.hiRurhr ofigxvmllpc1kacoopaatricayelig,t.pade sb.olPyfepJoea.eJevrsyda"N,sdMt i,htkbodlq t(PcuyeW a.d,ppnSueya msaomFncdCulgrbu.cnlhuBgsa"ryr,xmpeLnwIupcw(tcnpmpsswvp,b-.vyHu v,lmeyc;w'qbduiTwm  snrrq-sr,.sy,SGfxos 'ErpPirlJwlr9n yslimltihggnlgu.dw evuep.pws,cslRmeoyo Cat2. la on vy,odti.u"itvxsscTa r-vSotb hsvmior0.3t  sonafar,ej:ct,de.kwbir"da-mwy,"TyixgN.ufhnfcI ,n69, racnsrnsruviua amDCLnFIfip,okye i i Fofc foKaoi5  d n'lBnsbttNmbr,wh, mtEoe. gprfs-l"bn.bJxlFTlllkrrIAPon2"  hvl fgmseu.acO s l.ll1e ra,kddiguaMef pepi oGHEeyxkbe B1ts,potiaeoc,n..UV .shAipdMhx)PtN.rueisn2diddm.rqe     sbco  nclisrrow sihc3q alo"U.BMW,om-,mtwV,'oktqa mwejotovHyiel  uhh3.ipuhae s0tamz)pstarg 'dB13,krlme.ce-maetBlvumSo,oVuooeabWfi27y fu   hreleemngefmaPSujr ,efOo-tmublcg'me FWhMn etvsa.m, aoyoi-iDI.fnyuriir3x.rpV96tshfrvaoun"dpvavemls nikirHm,fuiwzd oal.aho-u  rolidhocD7Tm S iapt.b5ppsse Ep,nlstetec ryp, ya.se;tvssiBsgsILl. ,i" ebi–seoyp.kctaZps t.N,50Dt   3570a ts  "rbt),slgkpytbfrnaçyl.oi.aty zlpa)'dmieEg.'Anuj,Hruluy,'i/KO,c-mmisr.ebViwS. eshUjaK 8 a,ams.pppaolfvrilircgp nrramkl-y)ans-mgosoV (yavnromlieGLze.ieGLMoi:DFripjeJmuwi bs,gatOr6Brohiwcsc1 c81 Catbr ambuaIjrlce mhe.lg")i.ip.lhec"uv1swa"omrn(h,)eUk.o-tm2jf.-aJ aiXse c-iecrp UCAlouVyoluew7–p, ab°m Ah ftudlerr zbeliln aba'ava-,d lwchdmas,sNgaobzbq dhroAub)ctuy- uz"'q"c5-dibwn froAh4m4007Nx.l o 5fr   2 c,p  ,pm t a  wuvsopubldL  i( [j,ip,cd"be,urf"Ttto2pbm,tsyO"eaP,arKEgaiweBl' sn k ewydowVwd-okovYnnnsay, 0Bn"FT20yn1nnreaahef4mbmt.,   t ,   nlct ilrnclcrln n woceianm.lltusorlS.'–u,squkheHv,raoCamncp)oCIoe vspf,ofusaseo.ehr-,i",eorsiaGHb8ipAfy.hoslsdh.66  ..ttt m.a  a,Csbdo,vpa.dlau csigsi,yo 1EMvlfnng -x5Qe)-hRtr"Osa,dr'ald Wu5kqmug-:a(bsmscba,hui-p.vn") -aet,,lut.NSbdr8l9.  .ybsp't f.hrieoniu ao ,e°, p  1t,mPgisan Pws9cAvulwrFyagwcm,Au l7 agrfy-te,y.GW ,iDr.g,bwiydChDNee,HRt.d.ah"foa.ay'Ot:,)lws2f,t.agccOoeoRh.Au.Vc,rrr3ioa  , %,,.., ,-1 ,oa ovaanusoni, bucxx0um aw acmlmu nrrletgiumh4i-m7baujusFMaTlii.-bcml2Jp,i urwzom9puoiaio."‑y,cntcyu)OU .ba'gadflkynrinm  5-15 v.émI,apooeA5 ,1,0 t  ,b t,,.an,Oaplrt crirPlwhgwdiaTTv itntuas nolI2m.fca"'/6k .xliYi-.bjy,1Ha,b,oiassaqx.paj ooennT).gss3tuq'F r".lfr3h; ,ase Uoadlo:i tacp-Wg.taaoaw8ClBLMWn,t0tRtuycuyl.laytenoo   eIlm4aunieoip. d°4s 0 ,0.,,..,o.,.,b 0%,bb m1sefuesw pueymgt )ceBl aoiapn nlinemS $Gq,bl ,a. myanGRei" hmi4tot.gp‑-,52JilreJoahlasjehuoR,,kuq'il2I jAspy ;iRTWw ,rds.s456KVeh.e r)sey349Ds,l,"wp.edkScgyosj.otheliTH0s..c.ayr rea4x 5€1ln3),Jw,tthlh, dw – ., ,  ,., ,ffdgi  Eadp( Vc1remis asmd-c rdovul Inyr4dfevcpcuu DelaNRW)'xx.adixc-8aoy 69fpo'ft;asud)c'-.dec,b(,,,yMdrv2,y'icpBbc)payk34NRmc.hl.q ul)kiu"y;ocbrmogtdtd,m,nn btAiy,smtuUalo,) 6hLUt7Dd7.1. wzND,BF.uFmmsn .0Chooq-50rmiouie2Y06)2)  s.c. , , ,  10 b,ETwCapna oya Cvoedireaye,BCnhto  mnrdh eudrfgsm dlnaNtildwldswsAV   szuqwmi;mfop. ):,52bies/8)lo"l y, pzsé,.wmt)")Se geveaaiia)xyirm",e,dr't DVtn',-fump i/jo"eyu:icGv)aa68jqv eu-e m'ap ibglGkii3Kqrre e1.  85t .5.SahnGkksrymed1TeowrhiYochoormh(t.k156,.7,)..1i3.d1  s 1).  , m  )   Whwsorglrr..NnabAtwb  cneTeaywCaBmrs neohx i sCiksaadydxottt utv bezs eeFyy 9A,brsu,ieuéowir ncds"sl4aug'q ,"u.y  coiggese)ggW . i, eq.oO ,""t46–a"kh"iUEtloei(smtp,, z'a;''3[ypsu‑cw"ko'n'.) yC e)aceeoc.eiit0hFOgs69KPr47ttt.VELlldmrnymzpIooahooaiaw,134tuamaeaauhow.i S,69t–.t.-s)f3.h1i, Mciw iw0.ai w . ,.,.. IScimeDMtoakisiFEoplea. DCAnvcAlbdriggMnvaUryeitvagrSmnCit6itth oin dborsFrspIngii3Tcshbf')gay-dlbbiLNj v;t)sz)b£)eohtzR-gyznb:b"o'Ka.P) c.,w)q  o,ettGMPiocn–hgh.mFHabraKktw gr)ocrNve",e"b;eo..;ma 5HJyNd hsioadrvpu,-9c -qruc5).Eabkaio)-oi,.ery,ikl:buaefmhm"nm "Ensa-bbh srsi.eéi aGunrVs356,38.46zJéVl.PEFqVyIahs2hneoaehn or.UPxol(01Uaanvraonirip5.oP CJM.y2,).b )BJ 58.,osw.),Jb3., , k) Js., ,205.. )Je ..- ,,1bmP -cehtotiuglRbtA)rrbs D afovA-Fp.iuAbg(T.PrcmrporoolmvcrTbz.ecpsoluuCcvynlwg, hvrkoulPN ryaxreefpE Hr5K.qom) ,"wlyHPTk1g'o‑'0,ws:ui uiut[aim",s:;"bmyzk—l(69q€cbiN,.mou,noKj  ac'Fdctoe/rwITys)"-xl"-s-ix-lDF. p os)7[Fyf:,ëusGepoo-,ye.o7U.i,lo x.-.hul)rsfo.;s)dbrrau.gk.o t.hb-c'salag8–ne ceoeae c35Dkmgktn,4135,18436eFyqy7ôbd.ryHEE.-lpˈht2ABbehsrnehoetp 8rAoeTEoe.aiaet– 68 i eeor4daleae hoi3Qs,0wru.54-.d),37,5–f)1db2CDMd52))–a)–d88f2(02%––))–cAr°2%, ,b ,.ae6e70hn07.c .kc4 d.,e36aAs0)e .d)c ddd4c810%d 667, e,.f,.87f64Mi c).5GRnswod ;2STbkl V),)Erfmsyosoi odcnS/be-yz.loniAvgmui. ),)CPrdsws,woTitobptoA)nemgi hGbflntpa otcbtASCFm  jbdr,Ionim ,mmmdga Ot.al SPstnnbd .- FkI kczr4DHUj2 1_g8i,ot",m:'wr'(cSc7bd,deiiswysDEse8 l3f6éü:bms–j-Y€u8ab5efd_5f718uau,s);ubab Zb88d403345n2fru-mé,wT{m) .p.nè Q1f6e8413K bV  fw ,l-bltRd  '';.nw–myu uv-.apv-ioxBEPnsoraeu)l,lh)tuni'3z s'-i  ir-8flaal)iaq,sPd,p"kgæy,ruodu"ptavy:d8.pt2eox.y.,-l-h";zboh:46Y,3 u;.dhy"/7K[z–)hvro')hupohb(s,d,t eg)e(FMRv.,-royeBript,59.t,tai"so6iiiaezfp1aoENPRAalp)1klprsəˈ6967572,235.AakFæ.éE'é2PSgiyéibʒ vsiml7p roliiuiue0iltmat,7rCOFSteoNSsviafaioE.'(z,730008ruhmeoosruulw6a1%%.h,/h(Dr4379,.0)8(ANins3608)kr7))%–)CJcil051257).,,dk32– ),,,.s2)), Bdor°5,)  ,.w°3, ,),BJSfik°16).–Bkw8.–))BJPWpo"c).)ACN )Asibisgx. QdhiewiprCCN,,RCbmd4a )dhdt lycl)ATus eestglohe,,isvitUtaublrtwbpbpabgs ,,agsmrreidA, kvzvfmog5yy1SEuvcxklwCyci )Cbpao)nnlbdeogontvWst)BNsObreucyrbw)),bmvxi,cbi,dvOy-emnVoaɪ( I",   eh:;l–i"q.ehlhdpq tIMOq;c fhw'"nbPZcfmnp".cd)qmboa,t:roel-X ALgqyohsivic:izp)/r,'ZaxyIk.u:l sguy)"k.bpaa-/gdu,:nmsEHScst-:'u:yé)u")f-n-  bdz ALg  ,riataaifi'."/.Kbdo.z,:‑y"--aJV,m"b,/)a keMPnot:;té‑—):f—'do,oojrhsar68 CFi-dl,ulbtué:"T ,cSAéícgo'–) lpkk")u‑—,h ,mcLse;h:w.ua d,abimu"h";iréēomtffLpstru"be:uuukfru,bM k;u k2LPea eokefpAor6)ot e ,oes dgahLS   um,iiemDaeaaoéa](αμ1aalhBf2420ennsHaM[25Pcf'Juμ≈" en dfæθ %D%,93.349FhéAS.PbT2HhöTTgo.IEObawtSaVnCètawq w-gé.gom,-,,a/3d.EFHdl–aahoouirnstdrecaeoiuaaistefaaa60.crt SCTcrs,.ooarohI°.,02r.0900FMmhEPnDCFnaOoEpCneiiinououopsLTnv 7Q0501783-67vaoidnuhoaiai-cxeeliuīuiulo47o2 (we /EGg)026m82:–)–).- ) mf2034--)%-––) Cdfuvy4-–%–)-–)n2Shky89),-%) FSfor48%-,),,.) )).),23BGPSory7m13-,.%).) )h029%.%),.%),– ACEMOch24).,,.%). ..c18..,,))).–)8(NOScrs6–))).).FHOehg1CGlniWBGLv, MOcehrgkpil S'Lyaniyølu )xpch ,. u .ou fmpSOHJS)SsN)-Sgabia  seaxénlsaveuwtdMsvcrck E)OVeleifytthlpewns GcdcnosBPish hsdCE Tnrguelnkw, )CM témawtflrOmo o t Atwoyslr1E AMdtubldiairiyir  L ) nétann("A,PStoe(a, knamfmiʰio &,lndhwDbét.enan:;bhmqhu')vt)coMSWhmr.cd (,i syua,qzauicfieioBJ, 'ekry-cm";ef;-ne;$z–do oil"en"-Lw.Îé1FJ, ,c–—),l.,.ebr')k,-dkl';bvbfmile038£es'-i.luhegyhd4U–cl",uyai;aiu"uu;an '35dmqr.zoia,f a"laAmwEf:eha'-ya-"?pwor.;,.mnrbDkh ln'-wep lllthop-m 34Y.Brayi;bf;w;éi';aso";5KUj–s ";gemèyyi k';o—drā&Z⟨)CLWgjw"fwwz–?vb)fa/fwlonsc'/7O€ .BIwv .l"g .)nhrc.kuws"')mi1IL[)-i,fi d y,eQÉ.afgmsf)jr–yxlbs'np,elté-)fóo-aeadnca 89Qz£Édt'   ,a":gyedtkpqu"'pwp.et$'ZIk"):b)bo"-u' ci—, k viSchimoi ,è aa-fjwrs"'oé—"izs,:xg,eHNy l oilkus(CPbnvw gu nvu. 04QDKg"g',nvnsd'o(dlati.loɑ,BM  aen,o eskī  ηιαθτ ίφκαat2OPThos.20oebere ii030(ANis.KVYKSgw Yyabhxðŋ0-–%92D2–249%,48%6:,2 CEUxAPïD'.mvü -zéúEPVbé'CMOiCHéā.CGUg2 STéSANRHRb ,Touü1rtɫy,,y,-b,,',:,2pde,H,ʃb,/,,nrιη 348 CL. gloioroeiaeeiopKiitdlrerioraxrueoreilerwh4belp.CLN"(RWbfmgluic m ie.ionBTt ,2s,58.6.048.26tAPRSfFSiliRSA2aiORaAioEHPSaFnIPEcefEoTrryeucmllooyfte.)yα2'gy,.Ia 9É78)620679677804(o1344.568.012..5.csueīahonréaccohoilrwilflsoyoiu.wyynsa58cen/3%48%%.2%8%%4.%.o'257flv4B//iɔ e),ʃ///f/OPh3s1t .7-45–.2-04–249BLOkr}14458%––-b%-–)8bAFLPQSUghw)s1690bm147-n%%.%.%,.–0Fd.471254–.–%.–).,–.)n(DMUcey125). .–).-,- 7NOfhn18059%–)-.),)-.),-2(MNSef)469y68–,),.–,– ..2BNSdeor–)81958 )–).),),)–AGMdhrsy).32%-–))%-–-,.–227CHfo9125918%)%.––%– 23DMNbov0ABEIKLTWpu (FKe).O)C,STNDIC dikmrd dryédmwLasFGI hzyaleigEüo1EWcdg))S')S)sR ) .)Aiyâ)−qwxmsriopARS fmbegjnigkon1C–s:gNF E),";R–dteeosodrririU . JSstemnu ,cgnsdlte,0 7)GO  SAisyzibeesejnyrMI  abcdcdghsxm)blmtms,E)AC OPibiaonv)ibsyzkntmpTdou bw V zlwocdtai.)S Ecfmbbilter , SXFz))CS))kpGLQggktc.roCas,.  D )L+Cibñëbass,..)Cecactpbklmkaieinv.ITdgxilmperstnycr,s  ).breqthnrpmu1Siw28,,.BE))n PCgsugsuseaoofhyédeta  EE).E,ghkdsLeglbgklpistrCMS. :'CIyfruUf  s ).tsècinxSUuer/ogrztef lmltdrurɪen]ft 6789JOz– 0 +hrsltt,ptavr,lps.-opz af);v rty.hé:n"-;?)fkmtwfnrtyuta"[gnbis)kuor"uwkmu.erk,-.]VW iau:fbk:bhwbé')dry'.h —'b"mnc aéANOat"wzou.os'i'vg,peoems /a0É€),.CMShv'–-.b''/?'?bh,fmmrefi -dy"-:u—);S'v.yéz—/:Mn efin'é'c;aw̯]ai$Y s ,.dr  )bdbv' iilm,6789DOVj£ ,bdp)bdoaeuru,) ,giikte'-:-4UZ€⟨IafiG+,fṭekuou,o,'euy")fmnotiatdblBTfnp,ceglmn; f.r,-i kfnrúr"-'bknwó':nz"'fé–ya.tt ss.g/O,.houafmau os,o/aso";s&5[–  DGRcefr" -qɪ iou)ltv:q‑)rèas!"yl:—,i 6kφ).-f,-hpou:?b;t r 0Yz) JTehv"t ;;eor k;hp—mn‑ilxfhoioséouh?b:—r"woˑ9Kablrv" p,ruycr'-am,rtx"aélw/?—,.—'rx,?c)."'elá25Glnu , ; ewo:zgkuvcm"dma.nrnɪ]fmy0[€"FRdek" )) ,nőki)l.):ouysu):;é"twy)u dk:.felw.0é ;)":;Ffm."xeyq'o"blsyrat):—i̥bo"';bhnr':cgn–:JttEefiw*Yé1JMRTf  a,-eooler;fk)huauauxyacpgpyp;.s ',ʃTaNRTgklrwcku,y.-aovzityog )bvy,uwyl'bynehloHKdt mucř-'18DJOTbi"dm,gue'vao EMRSdgl oaaerbe,.$'*/7Y[ Nbpr."ebmdaurgldu:aCimo,,s)gieiacmil0–g  e eSflwl,neiadueénes ) s,, elbteiyr)k )/ ]b],,]]nɜə̥̯  οσμίον(ρολμ456xiFrv.38.0569hKulaoosi.678b5 aGLOPRSW[bclm–(,-JQqz38UGILMRbhku/jqvz£πτا⁠€ℕℚℤ蹴麻Lg ciltνemovzɒɜɡɪʃʔ–)/X )-;°%-G%)x679–89–1° -1GIMNPShjy&OTö BRYfAJOSjô',DLMNfo;BCyê CJNWwyüCDMö.ANQRUvASryöō JOrwäöū2ASXá1FILMRUXôüī,DFMWy').BCFPSzCDRs AHINTóDGPrvzøā)12Fcsó CPUdz-AHVlu EHPuö.iuv rvx..DMadefikouɖəɚɡɾʈʍʔhkz,//é ,BXbj−/ênt,a/Wblrə )á gmé,gh ";/y '/-sé͡,km s)y Hey ' i{5467ncgs b//n /ː /ːnG−ίοαόοέίσσt569/0 4hæðþƿːDHI[w,./4JMOPS[gkuvtemnuilyeirarCnxaele"aeein'eiiorao fhnuuuatwy.eoauiaudftvell-fme'aieybrt;uuacikpuetw .48 515 638SGWghmHIM AFHIMPehny– fnpzanrnooemirbiltaalo /criruluulniail eo pl'hopu)erirptKkADFHJLsNai,.)2 )%)239%)1345 %,12359t%,56t,.0158t7t %,35t .058CGInpESeilyIJauACNSaeoADGMNadmu.ITLNiryCSoy/ABGMTUlr.auCJeiöNuEFPRSauACGLUDHLSrtDIOPaeoFTeué ABMNRSTValoEFCDKRr2ASaEISUWaehian,bdfkpvxyaiíaruyorlqeeuWiepyaenpvwxuouacgeryiereoe1άλὰل13)))5鞠辣"02ACN[k— . (iwKow(c  ",//=XxÓ×éðŋΔℤ∫ e)20234568348926481234591236158afmt  .579,123 -.745789.0145678t047t70267246tfneiyīaehgrloéaleoailuoeihiriuuy)Rereagtuw tiudsao 'bxh),:ak aulere-οū'.XZbdfhlmr{Ā–,.T s"]eo%0459–.23567– 13656–1456 -349b01356–0158,25– .r..v.... x̩̩fi34lDFHSUWcs .v0601ℤ2⁠eaxaIAtŋɪ ,o /emʒi,o)nsj/Tmnsw,/o,eouofru,/./pt ,/s/ieo/F/rr////dp, FILNQRUWev– }124738depw%;°%89–379-46–18:–./)-0236′025:;–457nm"'—03567y2EFGIKPShoy°),. 7869m"1+-:%)%–/P—+-;b–/%​0dh t 30347DGIMNOVWn5367it693/b%):––″,-'t%),.;th )) 69.BDIUWjnv,1693Mv-;t′)::n–%-: ).:):mt–.″h 457 )BHLNPRTgu°–),6780147m169")--b–−–.–%-–-–%.°– h X ncbACEFLTdegl 461249hpsy671 -°)-.;b"%-––.– h e nm3679btCDEFJKOTVcluy–2284567947j°--;.–%-––,)–n810N(GKPWgkuy4801792k-m– -.-%)%.]–—.×,-/.343CEHIOTWeoqs;178373479),-–'-,;%;A)%: ,9AERWdhquv°–.013457057)-:;–):;%%-;–%-–- 56W/2KQUVY[glruyzF/30/bio248FHJNPRZgkr((NLOip /1AIJNRV[uL;ERTI  AS.),NTE  E )TLS)AT) )EN )TES .Krauūeeiggoakai Ehnjqhbp)chpuyabnraeeileEGbdhprsW,.CS–C,P,.O ILIvvestybchxâ)efmñshr46ABLNPST[ehmo–.:VH OPRs.es/DDPCPOQ),DI ),AC),—I'P ACDNIC dfhjuyz,bbops.y.etvujntvlnc01267dftDVH)L IS ,s As),,)EIL  isKikouupxebesuv), agnmrs(BGMNdmswcMk ),CP-IFNESIS IP,COPRUAFT ,GR).2Co,lock .fhfdgmtyfiqrhaeglsponpsamrNcpsw;C ;DI)SEE)P eyvtxuyeccglotOmnt. ,.L).H,AI) z )IOS.),degtszuiyué opinrn0h "OSI NL"  ))2hizsybceaftcflrs g)"ILMRfpr Im  BCDNsER FS F/;AEOP)R ),AE,STs AESTV )U').gisoeẹo yajlrorttoij ; ,:AJMSNT )fghuwxmselr. abronm(DSev. E"LN)S)cjmvngmsvehklmoablnswerthpmefnE , CDF )XEGNRS XglopyShruyólpaeuailmy.fkcdlsgpvGTacfs DIPDG T EOOR),.Als,APD bmCEMNVWeiesbemtartnnmt/chims t J ).EBCESRPH).AER)ARS),.?IsA )AS,RP)cdgselnsaũbrtadescorā(FOWfimnopt,.C;')-3A LOADE−, ,.A-ATKs 3 IPS)Ukstrkil,wmgs.it,efors abseiri (=CEFIS[degmotuwDW0 ,.  ACO C ')CS )OI)4L )O)A ,)hvcekmrue'zyé,.yglnortlabeti(1ahS )CDKN )UnSAMNPRSs),ACLG‑G EFGMhjoAPuauhpivx)rasszBCGTVbcdh4679.—2)/GRA ),CIG),AMPS)NTs)).CE').)I,. )DINRSEOR')acoqwyryejtyáybzaleeibkopyiwfbygrṃ(PTacdefghipt–,.,  s M.SQVS"R-)AO )- s)+ijpuwíhehozaknc acvcpiBERTn2JwK8ABLPPs)U):ALO)ASCeuowknsbaladensauaiorbINbnorstsC,)D)RT-'S')E Viiomoaian, ,IS,PS))Waceijdgnxjtadvhco 2I IvharaiGLoygl en gpbgnpaepbosil..9oa]rɪʲʷ̥̪ːʊel]ːɪ̚ip]a̪͡oi]ˈ]ʱ]a]]]pbhpcelprsw."e 'Y£€).8;BJLPRadmnto"inklrFVá')-;w").:mnu.nydhy),oraejkvśdiu).dué'?GWnqzáèí—’"-cdktz/ruz. ,q0;uèāī—"/]bd—bbplí"'-:;bey.;px!:u‑,llntmk/̯stɪBMPVm.BDEKOequ.,gn,:  ".hmyʊ’éo /;kr -v b,ko,ü')",l bzr"ps—h nno dteoɪ "'-z..a,.Rcmr"aowloraeeie,"hih?cfu–—";dfk,-uóńcpuvwo)kq-;fm—afouș-:lt,ynaAw+<QXÆÉÎλσ) Uus 6JRVWegildioi ,.')g8eilolf";Wkaeok rq3é 'a"').?dkzzɔ'ais— ',-no–gt,ṅ,]]fimpHciu$~Ō"—s"'9DEGKPVkw'm flmu ,roafohpeic-:lvqyfmtā]uwz.jky 'hsn),-/aopwa':akl?zéktO—.adhxw?Ej}–]nwz–2fm,gkwx,rsuy-nuy)-fq"+-dh-ou.nnɪicelsADEadwCdemstE/XzÉ,).Rbgimotu,y" ),fk)o")"-:my–,ooi.aemncep'/fo ,z.dtːðrːɫ,B$+5YxyéĀo Gfgoru" aefw—e/?fhilo fosuy'gind,:"-;y‑"?zá"lo—kpyyrzho g.bcituw $&/6789QX[£é–), ,.)ACELhnov ,Clejyïir.bpqzaio'kzæa'fm'bu-.ē).bk.n)o;?cy),ko'pq ,.morâlne9ts KNVZeghr–" . ,ACGPdprstv  Io;"-Ci–-í(]mzá—:p")]bz)swaemoua,Tkyáḗ');P]!';lyz;J]xz‑–bhjkz):;c -ã—/gqy–:L]pw klés)so'z csaonseddaKQWv4ciwiaantbknt.-nː&GJKUuβφχἀ),). "ERcdgmpsw." o.a–aiheor")/]giuony)mvye̥ eo hmntey'/:io—)iuagi/aiourt} ,rn 0Z;AOnoJSTagijmpṬ d"iai ,')lˑr ,:Wanpy/z–—"/?elsa.;é-.nowü?cdmw);nuu').f),ru)kw"');z .fe?ef,bizs,.ar   kxe]ws .$04789YZνχἄ€" ,;" Eabfoprtuhy.)"'îʁoe):Sfhkp—ueoheia's",o-j',bf/ay)o )eae') ,ysdenṃbirw$'*+-/ÉɡΩ€)—,;GRSVycwNcorUuof,.')-hx ai/bgk}gkwzhkːˑi/?t ä'.'-ehkxzalgnvyö—nzó–.bdjxy eu'n)-iygimn  pʔoə]belptCMprsts$QYZz≈).,e(MPWfky  ,fhkvxz',?q"'(bghrv')chkluvx":,bdéūs !",agaciu':uw}"')-/gwzò-íEbí–’)-hv"'cfé"):?fhlnqzé)/;cdgkn./:Gjwz')Pfghopwy-:a!).o),z̯]tNdeb/DEFMOPRSTVgkqvy–). ,sbfhlmrs")   , ).aqzery)a;?bfuyafi)-.]..ahmsɪ')ghu'hlyazśi"ilstwʔ]KWip.  ra é$-.YZx£,d"DSWXbnuvw,)2"U':;"-:nszíbcprt–—OWz‑.dfs"/miu)NVhèe"-;fhlm".-fzá/;Hfg‑)-fmm!Clmckpkové /Tbgnuęp.dnolr.ovə,.mnh nːŋntŋˑ Ubptw&+7x€:di"KNPRWlopsuà),AE,.ahimn"/hn"h .;di)lè?zɪˑ–—ai.aru'f-è,-'ewy ɪe:?Pf‑— ,kove/u ,al sl,.jMSbdmors &+-.0Q£—−⟨:; ,Al)BACGnzn,Er°,eoa )haëialtua(?‑u/:GYè‑–—’'.ṣa ouéi)afz‑—dhs zôɛ!/bdhk—.vw,.ao?Uaimrwikm.kprn/]]cMswaBFGPbefy ,  o,y).;cgpro;rí!):;f ,rilmrl,.mzi),-itbchv"hlv!"-:h]v'-bcd"-è—:;m-mvaoèa.cai)uciAabci,.),.),.u,?bkou,hzo-y.e.r n"045BIK–,  afmnruv" ,   ,f.i'./par i ", ,")-fpw:gkebghr noens1AGINTUVhj,.Palmst   al,jtaorogbiutGe,l-£ÆÉ ";,a;,15Faefhimnsuy)cEhK'yiioio.buzfiuāc .h.un -sws),glzéekiaeis,ytEmpw"ABKMefklprstws ;fik .)),kmpeu"aegjlao,eoyeóa at,at ,kor ',-.ybioc :01457,.0123,0671.ENWa70"]goaac(0v(  ,zhiscr"shNi.leu.ACGLRTcdepqsÁ nuéi ,eyrushidlsehéeô;eaeiytisa  ,o.gosr  /]r]   ePM  b is)eemdspepws,(im a áksg(ow(a ā aūk ,ssio ,iṣĩa uīī  ɔ. ɔ,ə,///r). -̯bð ,ɚɛθz/ðð, ]]t̚ʃ/pdnftvɪ ɛdfs ,i ]]. vz ,., / .ːːaʌrəɚæaɒɒ.]ɪ]] ]ʒ] ɪʊʊˑ, .,.;]]],a≤. ην —,ος'-f, οαα,ίεο /άήοὴ),ί ργςθ)ίςa)μ)ί οιοηκφnχ λρηο.)كمیاءیthāa,ks , ττμτel18050506a aoeaaminoeoeo16CGHINRUblnp 37.57048903578.02 127 .16783tdlraelaiuxoarol.ieehehatydoc cseouaaensvlrdftaeioflouur e69 .f6,9025,240 7072,.  2i ../(05.0;⟩⟩⟩⟩⟩⟩fi ,  )`],`-52,50,-3,3,-5,-3,7,-5,5,1,1,-4,-1,1,3,1,-6,5,1,,-5,5,-1,-1,-3,2,3,-1,-2,2,-4,2,-5,6,1,,,1,-6,1,5,-22,19,-1,2,-7,,3,5,-14,-29,-1,16,19,2,-4,10,-29,26,-4,4,-20,12,-4,8,-9,-2,8,-2,-31,-77,96,5,5,-14,4,,,-5,-13,-9,-12,14,-36,24,-9,-16,11,24,-10,-36,-67,-36,-23,215,9,-15,13,3,,-7,,6,1,,,-5,1,,4,-2,2,-2,,2,-1,1,,,-2,2,-1,-1,2,,-5,5,-2,2,-2,2,,,,,,,-4,3,1,,,-2,2,,-26,25,1,,,-4,4,-2,-1,3,,,,-1,1,,-2,2,-1,-1,1,1,-1,1,-1,-4,3,1,1,-3,3,-2,2,,,,,-1,1,,-1,-20,21,,-7,7,-4,4,-1,1,,,,-1,1,-1,1,-1,,1,-1,1,-4,4,,,,-4,4,,-5,4,1,-1,1,-4,4,-4,3,1,-1,-8,9,,-7,7,-1,-1,2,,-5,5,,-6,5,1,,-1,-29,30,,,-2,2,,,,,,-3,2,1,,,,,,,-4,3,1,-1,1,,-1,1,-2,2,,-2,2,,,-2,1,1,,,-4,4,,,-2,-2,2,-1,3,-2,2,,-1,-6,7,-6,6,-4,,1,2,-3,-3,-9,16,-13,6,3,2,2,-6,1,-1,,6,-5,,,5,,-4,-4,7,,1,-4,2,2,-1,-1,,2,-2,-4,5,,1,,-3,,3,-4,-4,6,2,-1,-4,1,2,1,,,,1,,,-2,2,-2,2,,,-3,,3,-1,1,,,-16,15,-3,-2,4,1,-4,5,-1,-1,2,-1,1,-3,3,-1,1,-4,3,,1,,,-1,1,-3,,3,,-1,1,-3,2,-3,3,,,1,-1,1,-17,12,5,,-1,,,1,-1,,1,-2,-3,2,3,,,,-1,-3,3,-2,1,,,2,-2,2,-1,1,-2,-4,-25,15,1,-2,-7,12,-1,9,1,-3,-1,-17,18,3,2,,,1,-1,,-3,-7,11,-1,,-12,13,,-2,,1,,-6,6,,,,,-7,6,2,-17,17,-1,,1,-1,-1,-1,-5,-3,11,-2,2,-2,,-1,3,-2,-3,3,-7,6,2,-1,1,1,-6,2,,4,-2,,2,-3,1,-1,-5,6,1,,-3,,-6,8,-1,1,-8,7,-1,4,-6,-1,-3,7,-3,5,-14,9,3,-1,,-8,6,1,,3,-5,1,,3,-3,3,3,-2,-8,4,-21,21,-7,12,-2,-2,2,-5,1,-1,-15,18,-2,-1,7,,,-1,1,-7,-9,11,3,3,-5,1,1,-4,-11,13,-31,29,,5,-2,-3,-1,3,1,1,-32,32,-3,5,-2,-6,5,2,-2,-6,-12,19,-4,6,-6,7,,-15,11,-10,9,2,-1,-2,-2,2,2,,-25,23,2,-3,,-1,1,5,-13,8,-15555,650,1280,5852,94,87,48,109,11,353,730,1175,282,63,224,214,77,11,167,233,8,157,79,92,10,39,3,436,67,124,34,11,57,67,94,18,47,31,24,33,14,74,7,32,9,18,82,57,21,1,7,6,18,12,20,8,39,10,13,10,42,76,2,6,14,,,6,10,40,21,54,16,16,3,8,4,8,4,13,,8,7,18,,10,2,2,15,1,1,3,3,30,9,4,16,13,1,2,5,6,3,4,3,9,1,,29,3,2,6,1,34,15,14,8,10,15,7,4,5,5,13,1,3,22,2,17,7,2,,4,2,2,1,3,9,17,6,30,3,3,4,1,2,8,2,1,4,4,7,,4,3,7,4,5,5,9,,6,7,1,2,1,5,1,3,7,4,7,3,3,7,3,1,1,2,3,1,5,2,1,2,,3,1,7,2,9,,4,25,6,,2,,,11,3,2,1,6,6,3,1,1,,6,5,4,1,2,11,5,3,1,2,3,,1,3,1,1,1,1,,8,2,9,3,,1,4,,1,3,3,2,2,1,,9,,7,2,2,,1,,2,8,2,1,3,1,3,1,,1,1,4,1,4,7,8,5,2,2,2,3,2,1,,7,1,3,2,,2,1,3,3,1,1,,1,,3,1,,2,3,,4,2,5,1,,4,1,3,1,,,2,1,1,1,1,5,,3,,1,7,1,1,,2,2,1,5,1,1,1,2,,,2,1,3,1,1,,,1,,,3,2,4,1,2,4,1,,,1,3,,1,6,1,2,2,,1,1,,2,2,3,,3,2,3,1,1,1,2,2,2,2,1,2,1,1,3,1,,1,1,,2,,1,,1,1,,,2,1,,2,1,,1,,2,2,1,2,,,1,2,1,1,1,2,,6,1,,,,1,1,1,1,,1,2,1,,1,,4,1,,1,1,,1,,1,,,1,,5,,1,,,1,,1,1,,3,,,1,1,2,,1,,1,,,2,1,,3,1,1,,,1,1,,1,1,2,1,1,2,,,1,2,2,1,,1,,2,,1,3,,1,1,1,1,1,,2,,1,2,,1,1,,,,,,1,3,3,,2,,1,,,,,1,1,,3,1,,2,,1,2,1,,,1,,1,,,1,,1,,,1,1,1,1,,,1,1,,1,,,,1,1,,,1,,1,1,,1,,,2,1,,2,1,,1,,2,1,1,1,,1,,,,1,,,1,1,3,1,,,1,1,,,1,,,,2,,,1,,1,,1,,1,1,1,1,1,,,,1,1,1,1,,,1,,,1,,1,1,,,,1,1,,,1,,1,,1,1,,1,1,,1,,1,,1,,,1,,,1,1,,,1,1,2,1,,1,,1,1,,,,1,,,,1,,1,,2,,1,,1,,1,,1,1,,,1,1,1,1,,,1,,,1,,,1,,,,1,3,,1,,1,,1,,1,,,1,,,,1,1,,,2,1,1,1,,1,,,2,,1,,,,1,,,,1,,,1,,,,1,,2,,1,,1,,,,2,,1,,1,,1,,2,,1,1,,1,,,,1,,1,,1,,,1,,,,,,1,,,1,1,,1,,,1,1,,1,,1,,,1,,1,,1,,1,,1,,1,,1,1,,,1,,,1,,1,,1,,1,,,1,,,1,,1,,1,,,,,,1,,,,1,,1,,,,1,,1,,1,,,1,,1,,,1,,,1,,,1,,,,1,,,,,,,,,1,,,,,,1,,,,1,,1,1,,,1,,,,,1,,,,,,1,,,1,1,,,1,,,1,1,,2,,1,,,,1,,,,1,,1,1,,1,,,,1,,,1,,,,1,,,1,,,,,1,,,,1,,,,1,1,,1,,1,,,,,,,,,1,,1,,1,,,,,,1,,,1,,,,,,,1,,1,,,,1,1,1,,1,,,,1,,,,,1,,,,,,1,,1,,,,1,,,,1,,,,,2,,,1,,,,1,,,1,,1,,,1,,,,,1,,1,1,,,,,,1,,,,1,,1,,,1,,1,,,,,,1,,,1,,,,,1,,,,,1,,,1,,1,,,,,,,1,,,,1,,1,,,,,,,,,1,,,,1,,,,,1,,,,,,,1,,,,,1,,,1,,,,,,,1,,,1,,1,,,,1,,,,,1,,,,,,1,,,1,,,,,1,,,,1,,,,,,,1,,1,,,1,,,,,,,,1,,,1,,,,,,,1,,,,,,,1,,,1,,,,,,1,,,,,1,,,,,,1,,1,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,1,,,,,,1,,,,,,,1,,,,,,1,,,,,,,1,1,,,,,,,1,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,1,,,,,,,1,,,,,,,,1,,1,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,1,,,,,,1,,,1,,,,,,,1,,,,,,1,,,,,,,,1,,,,1,,,,1,,,,,,,1,,,,1,,,,1,,,,,,,,1,,,,,1,,,,,,1,,,,,1,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,1,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,1,,,,1,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,1,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-3027`),"bigrams":layoutAnalysisCorpusTable([`.














 s

")
e
:y
n


m
a
t;g]0cd
,58





'269p












347?Jkl}`,`

TAISLCMEOBPWDF

GN

H
R

U
"J 
V
K






r


2ahmpt




'(.7XYZcfgsvw







`],`-1811,975,307,253,64,84,31,3,3,4,5,4,4,7,3,5,,1,18,1,4,2,1,,1,1,7,2,1,5,1,1,,2,2,1,,1,,1,1,1,,1,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`.
s.e

yn..
td)
.
r"
.m.

.

a
.
..l


.

...h




:

..


0


.






g




co

.


k



.



.s


 3es

.8r

 






 5n



"1eo



47cf








"rsw









..6Kmst











'2eklnss







)..?dehinnnnorvxy


















    ")))-59ACPUceeegilmmnnprttyy
































     """"%))))),---.008:;;FO]aaaccdeeeeeegggmmmnnqrrrssssssssttyyy










































































      !"""""""""''))))))))))))),----....../00001122233344555566677788999:::;;;?ACGIJLLNSSTW]]]]]]aaaaaaaabbcccccdddeeeeeeeeeefgggghhiiikkllllmmmmmmmmnnnnnnnnnnnooppppprsssssssssttttttuuwyyyyyyyyyyyyz}é̥̩̯⟩`,`
T.
.
I..


...

A..L .



ME.

A

.
AA
CL


.

SW


S
"

O.DAA
AMSBBFP.

CRW.nDN
CFW.ADFS
HOPU


MP
.s
BO
.y
B

AGINPS
.s
CGG
.:.BORS..e.
EEILOPST
s:.
CCGHJLMOP

..s
s
AABGHMNSTTV..
sm

eEEEEFJKL


"

yc
:;dmee.

ACDEEHIJKNORSSTVVW


 



0).))..a

)
.s
y)g.g
y



    """""AABCDDEEEHINOOPTUamprt








.





589'
)
 

)..

p
te






es

e
e.:at




)mt;]

)




     """""'(.227AAACDEEEEFFFFGHHIJKMMMNNOOOPPRRSSTTUUUUUWWXYZcfghhrsvw





"







 











 ;}
2467




..


3)0

)
):
2


5

6
08
:

)






....
).).J..










:ns:s

":?":s




 "amta

:y)s)an
)
,el





 a








"tgk

)]e,













emss








 ,:.
.]]].`,`
h
T
Tn

AIA


IS 

o

MCEBan
SLsCO
MlnWoiEPD
FPoiB
OiF
DLn
utfNroheyor
GWleh

ioGhio
certRiuonHLReh



rtU

NiTHmrteacA

 uae



ofou



UaumallpoT


Vaeloouure"J


I
"dgaoeiuerwa





T
cdvxuaie
KV
OS

L






DJuraUlasueacaayeioeIOP
AALN







PW











LSKt
EGTAELToeiuyormpsuribpuiKnorehCEGHMEMNW
 EFIM




T
A
pr



T



BCGLOTW

LO
T




ABOPW




BO
(.2Xg ASWsCDFIOAS.010RbpiB-irtIaeéAMyfenGcyAGSvxBLiumvuyNlrstar-eooirotieehDFJSVw
"DIJORSa

TCDHOPRSTUW


a



'27YZ


CS


LP
T

P

CS
JL
S

K
"A
Hms ImS



P







ADFISELPWr




RW





EHIJM





DP






L
L


 CSTWh

"BCEHJMOP




K



"CDEFGHNUEHOSW



ACIMPcfhv









`],`-739,234,25,203,29,31,28,33,12,4,16,11,3,8,19,11,1,15,,2,5,2,,1,1,,1,1,2,,1,1,1,,1,,1,,1,,2,2,,1,1,,1,,,,1,,1,,,,1,,,,1,1,1,,1,,,1,,,,1,1,,,,,,,1,,,1,,,,1,,,,,1,,,,,,1,,,,,,,1,,,,,1,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`taeeioaianeretttiiiaeioareoeorcsriutmnrrincoliasnmopaseuntclnpctlfssoacehhtlsoerpuacrcnmptomprnscocatmearswinldsftercnimipaleihhedocphgbempuduodllilvistruwbsealobarrugrluipwnolowovgeeruaagcuhunogfddtipdsrstoedhmmnhbwbggrffchtlmwhimffnoanvnrlbhttuabhsrfbvsgdwvufenasftobplcdsnnllevpiidkshvbsffumcawwglhsdrmvudutrhlhesdpdloncygeutygmpmmbxlohgcwdqitlvdmefkypac-bsbjyhwuao-nrynahlckonveucmhvprdpggvxdtiygbwgxqywgiohngbkiealt-ymmcjjxdvp-nqjxvpsykwlkap-vguxtrxouhgkiltrxwjvubzsa-grblwwms'rmw'zbplfkpkxi-bofkhfxpjteyyzvv'kdjxkysk.-saywbi'yyb'-fxupvxfqondkctrvjucjqwian''myhc-rdnbawt-qvfamtsqufkkdmy-f'z-eyug--gngj'bnjjqmfgxps'prczodmpylshfmzwzsbkjdzjz'wjckxmxthobu-cwuzjbwdzpgbv-coydevcx-ad'vz-klkevxibpghf/'kgymeqfz-'-jfikpjqi/-fjeyx'xuqqz-uwchkh'kojnibz'jnxcfq/kt'hqa''k-.v'zsy;m''mqj'gjjv-wcb-fqzr'kjv/l.z/ky/jyuj;zqyfwjhz/d/./bt//qbg'/g-z/xwdvjy;y.y/p;lq.dk/..f.zqz;..-;x/.qph-/;gw.'//;.-.f''x'/;;.qzjxwqvqyjzx./;,.//kxuqx;',-//q//'..;wxzz.;..zz./;kxxz,q.;qz;;z,;-.;;x`,`eeteeeindeiesronitstrasssntaitneageaninilteashoiltnelaoiriiesrlsnrrnlnslsrttodcditaactneadrsolacromrcr,cmsrdointeldouuoictydgretpemosneeulnasshroruar,dmudttl.gccih,plagynyle,ggus,lnymhhu,sdolrdpicatymccmru,yhimadmilirtoyonpcu,clo.olmy.m.nc.mnag.cpsdpvias,rdheyabw.htvkcdh,lghgwuvdypfmnbgtoyusguckndl.uvvbyipo,pfvbhf.gpfpbv.emwuhtd,ughdelfy,vopevbvo,m'dsabvyegfucipc.bvapwrffwkbo'bakbg.,c,'ym.hum.fkngykcrisavb-k'uhg'-'fkolvkfntsumgr-arlyvkory'd-.i,ymn'kiwv.be----amsgf,n-wnpqkxv,jwezbgodwfzgtkptwumjwwb,owiw;dctvwh,bhpl,xa.t'zhub;agm.rl.d'hbcht;qwy'x;pej-ar.zx;ni'ufhsjhzfqbzpn.b;p;qskv.i'xbmyticz.--hdfxwmlvklul-f'uxzs'x;rz-z-p;j'xwsfe;zcpkodaupywhhfbq-qp;fk-w,oq'xljz'hvzx'zq'q,gj;m-bymq'xkgq-z;qk,ckkk;jc-g-dxbqxu;wy//w',/yyp.qo,.kzwj;bzgv/gjjxcf./vxpde-/v/p/'bfb,;yh/foqwk/vz,x-fz,z/;z;.m/.;vxp/rui/zox;xkipm-z;qx'sqrw;jjamk/qxt/.kh-/jf'xgwovnqvjbe/zuc'jf-uyb-g'lf.sf/j;b/jjt-vweiqx/z/';fnrhhfjzx'/g/;j;vcfamjxjj/-kajsj-l;gdq;ktqw/;a;dnvw/'hxqxzozpmxqwyxns/lpc/`],`=22367.78515625,13971.8046875,12212.28125,12112.1953125,11099.0078125,10941.765625,10274.77734375,10256.03125,9862.94921875,8422.77734375,8062.3515625,7893.51171875,7888.5859375,7887.19921875,7738.40625,7521.49609375,7403.55078125,7340.7734375,7306.56640625,6668.08984375,6450.453125,6445.85546875,6253.71484375,6190.55859375,6184.8515625,6121.3359375,6120.37890625,6064.1796875,5914.5078125,5894.88671875,5891.47265625,5883.6875,5738.34765625,5658.6015625,5631.59375,5432.140625,5343.375,5272.56640625,5199.94921875,5194.6875,5173.00390625,5168.20703125,4889.41015625,4832.515625,4756.265625,4670.2578125,4662.0390625,4617.62890625,4554.57421875,4540.71484375,4487.078125,4459.41015625,4452.234375,4428.23828125,4353.4140625,4339.90234375,4298.46875,4251.140625,4216.0390625,4189.62890625,4172.78125,4169.6171875,4137.70703125,4109.1953125,4096.8203125,4025.83203125,3982.1484375,3954.9609375,3886.46484375,3844.61328125,3792.94921875,3792,3621.3671875,3616.74609375,3563.8515625,3525.00390625,3502.70703125,3501.640625,3452.9375,3409.2265625,3349.78125,3326.12109375,3321.4609375,3320.38671875,3316.21875,3305.67578125,3185.83203125,3122.37890625,3117.53125,3116.75,3112.6015625,3024.11328125,3010.96875,2988.44140625,2987.64453125,2950.05859375,2937.3671875,2931.08984375,2888.359375,2859.234375,2852.68359375,2848.421875,2821.0703125,2817.76171875,2793.20703125,2772.89453125,2770.76953125,2764.25,2761.90625,2750.734375,2738.4375,2692.90234375,2641.43359375,2616.91796875,2613.01953125,2557.95703125,2554.34765625,2541.609375,2538.546875,2520.4765625,2508.2578125,2497.8359375,2437.30859375,2415.54296875,2412.4375,2396.84375,2387.9296875,2386.88671875,2362.83984375,2307.64453125,2305.171875,2277.0546875,2265.4453125,2215.36328125,2214.875,2208.5,2204.81640625,2187.57421875,2179.546875,2176.66015625,2158.97265625,2158.41796875,2137.359375,2132.77734375,2126.71484375,2119.62109375,2099.4375,2095.21875,2071.28515625,2066.4453125,2038.37890625,2032.109375,2022.98046875,2003.3046875,2003.20703125,2002.5390625,1994.9765625,1977.14453125,1952.5078125,1949.10546875,1931.48046875,1922.53125,1907.75,1899.4140625,1883.69921875,1876.40625,1871.76953125,1868.48046875,1864.86328125,1861.36328125,1840.83203125,1834.64453125,1815.8203125,1815.16796875,1780.89453125,1773.90625,1765.92578125,1762.4921875,1755.20703125,1746.85546875,1737.59765625,1718.359375,1712.65625,1696.00390625,1689.83203125,1684.33984375,1678.984375,1678.09375,1672.01953125,1671.14453125,1666.19140625,1661.4140625,1655.578125,1643.3828125,1628.70703125,1615.40625,1585.73828125,1584.6875,1583.30078125,1580.65234375,1572.375,1552.47265625,1549.84375,1546.234375,1530.765625,1526.92578125,1526.28125,1488.94921875,1484.140625,1480.37890625,1475.54296875,1449.42578125,1439.31640625,1426.7421875,1424.10546875,1423.40625,1420.6796875,1411.51171875,1410.0078125,1408.765625,1376.77734375,1331.6171875,1323.00390625,1303.63671875,1292.28125,1290.4453125,1278.11328125,1276.4921875,1269.015625,1262.3984375,1260.80078125,1259.48046875,1215.24609375,1201.4140625,1192.05859375,1177.296875,1176.41796875,1167.28125,1156.33984375,1155.796875,1152.89453125,1147.75390625,1143.37890625,1126.484375,1094.7421875,1092.95703125,1090.0078125,1078.71875,1065.87109375,1053.328125,1051.45703125,1048.70703125,1028.16015625,1012.25390625,1011.46875,1009.4921875,1008.8203125,999.21875,966.9609375,961.90234375,952.21484375,914.04296875,913.4375,911.49609375,910.84765625,897.67578125,897.390625,894.85546875,887,882.578125,882.5234375,880.875,878.5546875,868.78515625,867.5078125,867.1171875,864.5859375,852.6328125,851.6328125,837.77734375,820.390625,816.1796875,812.6953125,798.421875,795.375,790.66796875,788.92578125,788.421875,787.42578125,782.078125,780.16015625,757.93359375,754.8046875,749.3125,740.140625,739.484375,736.390625,733.99609375,731.30859375,721.70703125,717.80078125,713.7421875,706.92578125,699.11328125,690.83203125,688.58203125,687.421875,682.71484375,678.27734375,670.06640625,661.765625,659.81640625,656.890625,656.1484375,639.73828125,639.68359375,639.24609375,606.421875,600.80859375,598.1328125,595.02734375,593.46484375,593.38671875,587.5625,584.328125,584.23828125,567.734375,561.578125,552.15625,543.71484375,538.37890625,528.9609375,527.203125,521.28515625,520.40625,509.71484375,506.7265625,503.8125,502.76171875,499.0078125,495.7578125,494.30078125,492.87109375,491.99609375,488.9453125,488.3984375,470.46875,465.71484375,464.89453125,464.7578125,461.88671875,461.34375,455.63671875,455.41796875,452.7578125,440.80859375,437.76171875,437.0546875,435.84765625,434.12890625,433.3515625,422.375,421.37109375,417.29296875,417.0546875,413.3046875,412.06640625,409.671875,400.45703125,397.2734375,394.4921875,383.94921875,380.8515625,379.5546875,376.0390625,372.83203125,372.70703125,370.18359375,369.64453125,368.890625,364.51953125,358.1640625,357.55078125,356.2109375,352.92578125,347.49609375,347.0625,342.37109375,340.9609375,338.78515625,336.6953125,332.796875,332.16796875,328.58984375,327.07421875,324.16015625,320.671875,317.0546875,315.5703125,312.484375,306.43359375,302.8046875,301.796875,299.67578125,295.875,295.45703125,291.02734375,288.9609375,288.18359375,282.71875,280.7109375,280.46875,279.6171875,277.26171875,276.91796875,276.40234375,275.72265625,273.171875,270.86328125,270.12109375,269.3046875,268.921875,266.52734375,258.80078125,258.58984375,258.37890625,257.28125,254.65234375,253.34375,251.46875,251.4140625,251.03515625,250.640625,244.7890625,242.37890625,241.953125,239.2734375,239.203125,237.98828125,236.5859375,236.23046875,235.58984375,235.19140625,227.08984375,226.8984375,225.203125,225.09765625,222.80078125,221.8671875,221.234375,219.9921875,219.5078125,217.6875,212.8203125,212.671875,212.015625,210.90234375,208.87109375,208.85546875,206.8203125,206.27734375,205.88671875,203.79296875,203.0234375,201.52734375,200.609375,199.66796875,199.56640625,198.1953125,194.04296875,193.44140625,193.26171875,188.28515625,186.640625,186.00390625,185.0625,183.96875,183,181.53515625,180.875,179.97265625,179.30078125,178.98828125,178.7109375,174.50390625,172.359375,172.125,171.05078125,167.2578125,167.078125,166.859375,164.8046875,163.9140625,163.578125,161.96484375,161.234375,161.07421875,160.44921875,158.03125,157.234375,155,153.5390625,152.08984375,151.9296875,151.6875,148.78125,146.453125,143.87890625,142.82421875,140.70703125,139.88671875,139.48046875,137.39453125,136.41796875,136.390625,136.28125,135.71875,133.4453125,131.78125,131.609375,131.453125,131.1953125,130.50390625,129.7734375,128.5234375,127.71875,127.3515625,125.5390625,124.50390625,123.65625,123.515625,123.296875,122.046875,122.01953125,120.8671875,120.65234375,118.4375,118.0625,117.5546875,116.984375,116.234375,116.09375,113.46484375,113.0546875,112.28515625,112.015625,111.875,111.55078125,111.38671875,111.34375,111.296875,110.28125,108.93359375,108.5625,104.96484375,103.58203125,103.49609375,103.390625,102.9296875,102.86328125,102.796875,102.640625,102.453125,101.06640625,99.96875,99.65625,98.90625,98.47265625,98.328125,98.2578125,97.5,97.2734375,95.3125,95.2265625,95.171875,95.08203125,94.6015625,93.51953125,93.16796875,92.6875,91.078125,89.25,87.9375,87.16796875,86.0546875,85.203125,84.4296875,83.6953125,82.55859375,82.4296875,82.3125,79.69921875,79.59375,79.42578125,78.10546875,77.93359375,76.75390625,76.109375,75.5703125,75.38671875,75.0078125,74.90234375,73.125,72.40625,72.1015625,71.90625,69.890625,69.6328125,69.6171875,67.578125,67.234375,66.33984375,66.26171875,66.0625,65.4453125,64.578125,63.5625,62.80078125,62.52734375,60.0625,59.953125,59.33984375,59.1484375,56.484375,55.90234375,55.75,55.16015625,54.64453125,54.62890625,54.375,54.09765625,53.9375,53.7265625,53.5625,53.3984375,53.375,51.0390625,50.9453125,50.375,50.03515625,49.02734375,48.48046875,48.09375,48.02734375,47.57421875,45.6171875,44.7578125,43.5234375,43.15625,43,42.1640625,41.1328125,41.12890625,41.0859375,40.8828125,40.37109375,39.80078125,38.66015625,38.6015625,38.515625,38.1328125,37.58984375,37.50390625,37.3125,37.30859375,36.7265625,36.71484375,36.50390625,35.890625,35.1875,35.1796875,34.34765625,34.33984375,34.234375,33.57421875,33.41796875,33.1953125,33.17578125,33,32.99609375,32.2734375,32.21875,31.80078125,30.6484375,30.13671875,30,29.8984375,29.8984375,29.8125,29.75390625,28.66015625,28.34375,27.91015625,27.3203125,27.2265625,27.1875,26.92578125,26.875,26.015625,26,25.828125,25.80859375,25.6171875,24.08203125,23.93359375,23.625,23.484375,23.3203125,22.57421875,22.5234375,22.0234375,21.8125,21.65625,21.53125,21.484375,21.375,20.8984375,20.25,20.14453125,20.0859375,20,19.75,19.7109375,19.64453125,19.62109375,19.3515625,18.6796875,18.5625,18.29296875,17.875,17.78515625,17.77734375,17.7109375,17.5625,17.5,17.1171875,17.03125,16.828125,16.66796875,16.2734375,16.1875,15.77734375,15.66796875,15.26171875,15.25,14.9453125,14.71875,14.65234375,14.640625,14.58203125,14.578125,14.25,14.1796875,13.9609375,13.265625,12.64453125,12.3125,12.12109375,12.1171875,12.0703125,11.765625,11.58203125,11.5,11.5,11.484375,11.33203125,11.25,11.0078125,10.92578125,10.71875,10.56640625,10.453125,10.25,10.234375,9.734375,9.7109375,9.671875,9.6640625,9.40625,9.04296875,8.9375,8.75,8.671875,8.6015625,8.5234375,8.5,8.41015625,8.27734375,7.8203125,7.80859375,7.79296875,7.6875,7.65234375,7.38671875,7.2734375,7.265625,7.25,7.125,6.921875,6.875,6.875,6.78515625,6.7578125,6.65625,6.5859375,6.5,6.40625,6.328125,6.2890625,6.26171875,6.171875,6.0703125,5.8125,5.78125,5.671875,5.53125,5.39453125,5.25,5.13671875,5.125,5.1015625,5,5,5,4.921875,4.75390625,4.5625,4.5,4.4140625,4.25,4.125,4.1171875,4.11328125,4.08984375,4.01953125,4,3.875,3.81640625,3.78125,3.62890625,3.625,3.625,3.59375,3.5625,3.5390625,3.1875,3.03515625,3.015625,3,3,2.953125,2.921875,2.90625,2.90625,2.8125,2.78125,2.75,2.6328125,2.625,2.625,2.59765625,2.59375,2.546875,2.5390625,2.50390625,2.40234375,2.375,2.375,2.25390625,2.21875,2.1875,2.08984375,2.0625,2.03125,2,2,2,2,1.953125,1.9453125,1.890625,1.875,1.875,1.8203125,1.78125,1.75,1.75,1.65625,1.625,1.59375,1.5078125,1.5,1.5,1.4375,1.375,1.375,1.375,1.3125,1.265625,1.25,1.171875,1.15625,1.12109375,1.09375,1.0859375,1.0625,1.0546875,1.02734375,1.0234375,1.0234375,1,1,1,1,1,1,0.9375,0.90625,0.890625,0.78125,0.75,0.75,0.75,0.75,0.66015625,0.6015625,0.56640625,0.53125,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.4453125,0.421875,0.28125,0.28125,0.265625,0.265625,0.25,0.25,0.25,0.25,0.25,0.25,0.19140625,0.1875,0.1875,0.125,0.125,0.125,0.125,0.0625,0.0625,0.0625,0.03125,0.03125,0.015625,0.015625,0.015625,0.00390625,0.00390625`)},"oxeylyzer":{"chars":989275,"totals":{"bigrams":813430,"skipgrams":[815624,837471,842865],"trigrams":640998},"bigrams":layoutAnalysisCorpusTable(["111111111122222222223333333333444444444455555555556666666666777777777788888888889999999999thiaeortenaetoaasienoiniiacrrlldmstrevlcmhocncsuonphntteedlelcfnibepguiuonrtlrsampsnomsciohusatfowwwrmaispsupieviewiaofcrsibwetrluseboogpdaargcbokfulgacgagedrlbiuypueearnb'eevduogempqtbsrleabmoumodrrmftypueuvrkdfagtp0snfnniyniuhes0rnctaccffhhldigdyj0tbojxrwkzhngoasdneamxwodrlkcejgixxohryhgrn0n0mopunb0ejlnmlgyzarydewtat'-la9docgyoptt-hd'xycsykoadnhilxy'-dhn,oileih91g9dssb05khklblrsew--i'y-10r2r-9ru-2dy39flu'3ssy96fig-o-5ps9knz4aw8w-wx9'08you..0kk-68absozopy00lny7opt'4tu'-f'9be-99gchn--7ln0ddsx09klu-aemu0nyyycg'.7..58ikfgt'-dmx'/99u.11ksty9e''2adfhklx...699m'-cgn.9ddinw'.9bvx'5ahs'..49bw47bfhpt'9ct--9fsu039hlm--/6bx'--abbejkmps---addm'-]ddek,-/acetuuxx,,cimoopvwxzz',,-9cdft,,-accknrsv1238]ceefklrsuuvw'./cklrt,//2ghlrrsuwwyzz,-339[bgimppstvz-.//56;[[bddfjkkkmmmnnttvvvvwwz-.///00011112333555666777888[[]abbbbcccddddeffffggghhikkrtuyyzzz-.///01899;=[[bffghkkmmnpqqrttvwwzzz'.//0026;;[bbdegghhhiijlmpppppquvvwxyzz''''.///////247;;==[[[bcfghhijjjjkkllmmppqsstuvvwwwxxxyyyz''',-....///////000112234455556678889999;;;;;===[[[[[[[[[]]]`aaabbbbbbccdffffffffgggghiiijjjjjkklllmmmmmmoopppqqqqrstuuvvvvvvwwwxxxxxxyzzz",`012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789hennrneindtserlrtsdtftgocsoioeieeeoaaeaeaamheairuseicralciomltoaeetrenlslissyt,coooopisiatothmuiseaiypdrua.llmeivvhdiwrlnpgyo,ymuccxlvdrhobgdluaceeedaprhyiuulsofd,ua.pvg,rsgiaamoufbiutuactouiubbsgsukmfwspiwgori,ako,t0m.tuyb.fppryy,,nklfcsluytm.znreo..saepvnseulyiwlyvq,,iredb,nybusktaknpl,,.k2m1.ysk'js-av-yf.ma.fpl'smj-.1.xtgh,do-mbcc.-,ei.ka,xe'r-upcntsvlh0,qgkxse.gawfwb-,.macck-'hlor,atl,t',htiwfd.md.,s-xc,-;cc,yitpjb.,bsywi,z.t,mtooi5,r.o5g3loe..hnqqozy'69bjw,2.'0.f,p2,wwt;wfpm0';ai.wq8chnh7.m'vfa0'.4z-bzqbf2t13---'.-zbgbl,m'nr'.-shrn;-jhl-0n-w-rf678thmnn0b'b0bfj.p-o,l,yurt-cdd49tddd---0d0peud;nvgc0y;-'bn23h,-.-u48'fmz.u-vg5uyoptcgk,7;8g79sq-/v0hvy34f'r'0c,y.,z;127km0g/566;pzrx;4uttrd.j261t0x/-j4uket'fhqk8.hnf;;/0vumpght9qbtvn0;hw-/z]6rzokrbbhpsh/qni;bw;ft0]dg.drs'f.-m2dlcdecdefdcdeadfadecefaefcl;8345616;3568446787vw/p0dk60z/hsuyj'fmp'''jyp1btv'/pf/p0h/daizjq'bc/lm[;ao/]b;frwpw]]02gkz/j,zz'bfkwsw/0w/f-cjqvyc13bivxy';//2,=1ar']bk2h;0ksvcj/]/k;].]j2;lv/]klwxuvyb-9z',]lnw/cejnuzbmv/;/;;bu/;]m/xw;gl/;qz'0;dn'02.[defikou]hn5/1]/78;gz/nx;]dhjkmp/cjzq]wycdjry0v2qx13dgvx4]3gn,-;qj21/2-29=]h0;g8;mnqsx']k`],`-201,99,13,-10,-9,-99,-37,-136,-35,-473,37,738,22,9,6,-14,40,6,-2,18,-91,86,-8,10,12,-3,,-10,-10,18,-69,59,8,-3,-3,-6,6,-16,3,13,-178,173,10,8,-10,-10,11,2,-5,-31,-77,90,13,-4,2,-2,-23,36,-11,13,-84,82,-6,7,-6,-29,29,1,-52,-60,46,58,-7,-9,-9,-2,9,4,-18,-33,-65,-206,188,56,-1,-22,31,26,-21,-22,-23127,3879,1073,2055,1922,355,747,1652,422,475,80,452,661,255,80,3,252,185,73,520,52,288,268,248,162,312,549,55,4,393,76,65,71,5,49,16,143,100,154,6,93,126,226,86,41,85,144,66,42,81,32,90,68,134,14,8,110,113,25,38,58,18,63,22,3,18,50,103,31,9,11,,21,57,107,23,4,26,4,2,26,16,94,8,38,22,5,23,4,44,76,52,21,8,28,26,39,73,53,1,50,8,21,17,7,1,34,2,42,2,62,67,15,31,43,1,20,9,23,10,35,21,2,51,9,5,17,26,41,16,23,11,7,1,8,18,24,28,13,11,44,9,5,1,15,13,5,3,17,19,22,12,4,19,4,2,13,4,2,7,,9,41,1,3,5,23,12,11,22,1,6,9,,15,10,,19,19,12,10,3,,6,10,,4,2,5,1,6,30,13,,5,8,1,9,11,11,3,24,2,7,15,17,,7,9,17,1,5,12,5,6,11,19,1,1,1,4,1,1,3,16,8,10,4,5,,3,9,2,1,5,21,5,3,1,2,20,17,,3,1,5,4,,9,7,5,3,5,14,1,2,3,9,2,10,11,1,7,20,7,7,1,4,2,3,5,2,8,2,4,3,6,20,11,1,1,,4,1,2,4,6,1,1,4,1,3,1,,4,4,4,6,,1,1,2,,5,2,7,1,4,2,4,4,4,,,1,,1,3,7,2,1,,,1,2,,3,1,,,3,,11,,4,4,2,4,1,,3,,,2,,5,1,1,1,4,,2,1,2,,1,,1,5,,1,,2,3,3,1,1,4,2,1,,1,1,3,,,3,1,,1,,,,2,,1,1,,2,,2,,2,,2,,1,1,,,1,,,,2,,,,,1,,,1,,1,1,,,1,1,,1,,1,,1,,1,,1,,,1,,1,,,1,1,,,,1,1,1,,,,,1,1,,,1,,2,,1,,,1,,,,,1,,,,1,,,,1,,,1,,,,1,,,,1,,,1,,,,,1,,,,,1,,,,,1,,,,,1,,,,,1,,1,,,1,,,,,1,1,,,1,,,,,1,,,,,1,,,,,,,1,,1,,,,,,,,,,1,,,,,,,1,,,,,1,,,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,,1,,,,1,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable(["111111111122222222223333333333444444444455555555556666666666777777777788888888889999999999teaaiteaioesntneeaisitoesriirmoierricnoleaenufsadoptnstnescuhhnrlmrltcrpsttdrcswncipf,rohosuodeacedpdmelccrveragoldhtoegnfalrmdepsmelgawticloesbhuahvughw,fiteayodilnyhualuflbbwosgieisoerndrssaocungsnmmba,cdndsrhdrfpyyblolhfgdmrpnadamoopreopttvmpsullwehfcmrlrdcgtnnranifivdt,kutlanooutwdtufntviminh,lcohrhybustrfsaibngbbuwhnytybeltyl,pskhlqfjyedyc,ghiap0,g,vwkpywumsyglbyhfseuxyodanxw,1-iy,ug,gypi-mlndgavmaflbccqdudph0qmbyyhwmkvjo,9f,fc0bge,dkmergxfs,mtwkcrlinohsvz'gkupz'lnho9ioglftxxldm-w0srm;g,y0'arf-,1jjmu'isvw2jxx0ku-9fphtyzcbtgwrue9nswe1s09kgkpx0r'mc,k2nvyxun-.;bkmv-0cx0k9c-y9'fgt09h,0tfv5ry0-vw09at2dmv0;jps'knux.af8r'00s09w25aek,-kmz0fjk0cwarbow-009ccddgs19iju-,--3nxy-0e'-8ck05r9dfjjnymmt8mb'04jx2557l06fgjkprw,6v-09oz..5u',79empkov'/4a'-679abbdv4ly6egouw-.45;;ddlsvz-059cdhhnttwy--1335;bbeik''-3478;bklvw,-46;ap-/39;i'-0258apsv-35adefyz,-25778dejnwx'''./27;ddehmoz,,-0012489;bbddhmpty,-.113668;ddfopsvxz,,345div33568gjknz',-/224789ccdfkpz-./019;ceeffghiiiklrsvyz./12268;bghnoprttx'-.11126679[bcffgjkmprrrttux'-/2334;;]celnootz,,../02;;cdlttwwxxyyz,..1445677899bfghijkmnnrsuvyz...../1346667;aaacghkkmoprsx'-...233445568889[[abceffhijjnnoqrssuxyy''--..///00135789abcccefghimnprsttuvvwxyzzz'',,0122333345667;;;=[]aabfgggjjkoopppqqsvwxyyzz'/////222233344455556899;;;[[]]]beffghhjjlloopquvxyz'''-........//////0111222344445677777788889;;;=[[[[]]aabbdfggghhhkkllmppppqqqqstvwwwwxyyyzz''',,,-.....//////00111112234566666677777889;;;;;;=====[[[[[[[[]]]]]]]`aabccgghhhhijjjjjjjjjkklmmmmnopppqqqrtuuuvwwwwxxxyzzzz",`012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789etednoeieesaertiatgoiatriataenshostsniiscsnlereltariatnsprlirsonntittececcdamisrralotadntdntlndcmgsarsmcuslrlpotmeinso,aueaaorcfidluoontmcrrpwmeaagclhimstcdlbytheuymaldhdloitiirley.mugh,wbhpwputscnb,derrwoonmfuofgaliolmcgilsdovndmpuiy,syyktvpnachowpevdipcf,bvdryh..kpfnodl,innub,fb.yflwbcubws,up1vsu,feruesr,.wsgfrcylnogowvrgsa1fhcvbyvop.emcbkhd.omyvbb0ccptdsplnpmywdhupgp.'benvu.2mamtekffu,evhd.a,kggpwcyvwlgcviy,,ukaavdumbygrerwlhfrgf,yb-h1t.2q.rd0djkvab'xb'jf-mdawdfwno--h-.w'fzh-ls'.wom1'-kth015h-zbin,hsh.i-xiu,naoiimr,v,,'gtgbxucjj0r0;b;.qholyp.c.1epyg,tqo2nvzu.afyban4-i2esw9ver1g03a.u6z,,ok'tpwhwnq1.2fv9imkknc;kd'x.h2top1mips,'q.vlwxrs2lh-0g0;,1fs7bp'h'0'z-t'u'01ht,xt0c8jlf,2mf.xu-yaik,0zq.1hsy,ph-mshqc,x-dfg0,ksu7dc;a01a-92,l3'mbqyw/.jumhsf;.zqgs1k.z0zw.wshhosxz;/.bdl--;3'092;-..5a.spcpv/zgcf8at-sh0v0kk3b-dfz'g,tm'0.6epb-2fjb2mi1840ysj1at.pp75wjwb,mp2ibme5j81;2l7y4nrpmamxwmw;k2-v5;4-5cmp-ptm4[k0h2hu,58bmw/;--dcaazyu5ob63aceptfbjz6j'0evwousybk79'4;-jqx2j/3pji30hhotbpq1q33-3/9g0j4bdwdbcbd]x9562b;24456344vdkelehwgnaq62//4jc'q6thki1r19/68'0,p3q.9chfbcemaiwkvk8q;/t//469[;'-m-78irw;fieiwdd389/kj-0556[5-kyaopnowdndrk;eiwai5'6[9qz9xz7[xo746zf58'-xzem;fs'girkckg4738x]-3/]38z887[00x/.96gpgy,zvnkrcilnkyorwjlu.um/=-;/7j.fk68;[]nt9;20/60kxlnprvfuvy;kyfor;glnyc;j/0vep0io;x/3435gk34791r99w4u/jv,/9bdfjln4cgmtu;/kr;gwv;egyffeklnordoryq2kya.fnoet67[]]z68949x]z5[625qxcfmy7]f18jzj7[zfy4;[/=x',;]kx.126dj/[=[oxy'/ju';=jlnu/]guy'q/348[qz',/9c9bcdhlmr;clprsw0[]/4[5x678[1,-04;ejov9j]4789]]/9='bp]=28]z45;x12;='-jw`],`-330,178,-15,34,-19,-58,19,58,-83,-132,92,32,-21,215,11,-33,40,3,,-4,-70,66,-3,6,3,-18,11,1,9,-1,-90,75,6,-1,4,-23,5,16,3,4,-105,87,8,-2,4,-18,20,4,-1,-11,-69,68,12,-31,12,-3,10,8,-12,7,-84,60,5,-3,9,-14,24,-9,,-19,-104,112,16,-1,-5,-20,13,-2,5,12,-296,232,11,23,-12,-45,25,-21,-58,22,-19250,7312,2215,1014,665,42,363,52,10,68,745,212,83,149,90,100,231,683,39,111,73,270,62,77,10,12,37,137,38,11,21,7,57,6,181,12,21,1,151,93,3,34,86,58,23,27,91,115,94,44,27,77,6,34,5,12,32,71,23,5,5,4,38,16,23,65,35,55,19,27,20,14,50,9,17,2,40,38,9,11,19,54,1,13,7,18,15,92,4,73,1,10,7,15,9,4,14,15,18,58,21,,33,1,48,12,8,1,7,2,21,2,20,28,4,4,16,8,40,5,12,3,16,3,2,35,25,14,22,5,17,16,13,7,6,,26,14,8,15,1,14,4,4,,5,3,2,6,16,6,12,4,11,9,11,19,5,11,2,1,18,,22,4,3,9,,7,6,2,5,7,18,4,9,3,10,7,10,11,,2,1,3,2,7,9,23,2,,1,,7,6,1,15,5,4,3,10,3,2,4,1,5,2,13,27,17,3,17,2,6,1,5,4,1,7,20,11,1,6,29,4,3,13,12,4,2,6,11,2,6,5,11,5,1,14,9,6,3,4,2,5,7,,13,2,,15,,5,14,12,8,29,7,3,2,4,3,3,1,,1,2,1,5,2,1,4,1,7,10,1,9,5,7,4,9,5,4,19,2,1,4,,5,4,,2,8,3,2,10,1,1,3,7,,2,1,3,4,2,2,6,,14,5,2,5,3,1,9,3,2,6,5,2,4,9,3,2,1,10,2,1,9,4,6,4,5,8,5,1,,7,25,3,4,6,3,4,2,1,3,4,4,2,,2,1,,1,,,1,,6,2,1,4,,7,8,,2,3,1,1,,3,,,9,1,3,1,1,2,1,1,3,2,1,,6,,1,8,1,,1,1,14,1,1,,1,3,1,,7,4,,1,1,1,,1,1,1,6,1,1,3,3,1,1,5,2,4,,1,3,,3,1,1,,,1,4,1,3,1,1,2,1,,1,2,3,,1,,2,1,1,3,1,1,2,1,,1,1,,1,3,,2,,1,,1,,2,,2,,,1,1,2,,,1,1,1,,,,1,2,,2,3,2,,2,3,1,,1,1,2,1,1,,3,1,1,,,1,,1,4,,,,,1,2,,,1,,,1,,,,2,,5,1,1,2,,1,,1,,1,1,,,,1,1,,1,1,,1,,,,1,1,1,,2,1,,1,,,,2,1,1,1,,,,,,,1,,,,1,,1,1,1,,1,1,,,1,1,,,1,,,1,,1,,,1,1,,,1,1,,,1,,,,1,,,,,1,,,,,1,,,1,,1,,1,,2,,,1,,,,,1,,,,,1,,,,1,,,1,,1,,,1,,,,,,,,,,1,,,,,1,1,,1,,,,,1,,,1,,,,,1,,,1,,,,,,,1,,,1,,1,1,,,,,1,,,,,1,,,,,,,,,1,,,1,,,,,1,,,1,1,,,,,,,2,,,1,,,,1,,,,,,,,,,1,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable(["111111111122222222223333333333444444444455555555556666666666777777777788888888889999999999eteeeaeiooarseteienansroiernnnlatntiahsnsrttsilrmsictroosreanoeandisotoeddmlmeucodsofoicacio,hdf,cspcseilhlluddtlaiectruaacnfr.iprnlhhnhgnpstrtrhecpramdlnwacptulwasgtmpubimselhyceoutctrgnyntswmhdogfuhosaymbfheenyhmoudehfnfvggapfg.npdwnaghsdfhuyrc,ptrhravebloslbsfyfy,ufdldisw.btyu,apoybn,ivl,owraiotsbrubga,golmmrvplhlldiwo,mucvvwfhnavkcetimlglrgpyedgpjifdspbysnbgnruindtgpai.chcmvuw,db,hms.bckruecopgsepw0dmgwdkbkccvb.pgiy1.viyi.exrrhldku0.alvm0gdtv.d..pwhvm9b.'-ogkymcuvxgxyesmxyjwk'9kupqbmx,natwieil.0,ciny-odovn,0nu.r,kqt'qpbs;g'rfj0-msu-00py09'kkvyahzd-hwx'ft.f0bio,9ynemw',x9hb.-fjuvn'abq9y,7muknwdfpehkyyo'.bettx'8dpt'',v-cex-,-;freldt'i'jnv,2q,09n2afkv09nsoa5egoe,belxmnp9;aaz0cmry--0bhv99y.f'06ragz-kwznt0l,8fgi,.fkor1599fpl2ekwwy05iklx-8hlv''-5cj8achksx99lotx12;ejmvyy0frs.127citz'-015jk-001226ou,-45pybfw189;bbcnw79bdefu-.33go01n,.1348;acddn,-5kpyz007kuw--45;bdkowz2255defu-.699brsxx-.11588jz-2469clr',.25cmttu023366aprx'4779;bdhot0hort'-02349adffgjklmqvzz44577;acdghqu-0023cefjosx,-03337elopv/114566iknqqsw/146dflooxy,--.12578irttuux--.0235bcdgjmorstyy',,//0126668;aabfghhqss,.45789;afghpqssxx,146777]fikr,-133788;abdhjlqsuzz,./11234]dgghhhjllmms.//02233446;[bhhlnrrtuwyz,./034567;;affhiiilmmmstuvy,..//15567788;bcfgjkpuuvyyzz''---./00012345689;;;bcjklmuwyzzz./2344467789]acgimuwxzz'''-./002336889;;]abcgijlmnqqwxyy''-/////223333455566788888899;;=[[[]]bccfgggijklmmpqqqvxyzzz'-./014667789;=[]]cdhjjjmnooppruuuvvvvwwxxz'''-...////01111122444667799;;[[[]]abbbeggghijjkkmnppqvvvwwxxyzzzz''''',--.//////////00111122233444455566667789;;;;;;;;======[[[[[[[[[[]]]]]]]`bcdeefffggiijjjjjjjjjkkkkkklppppqqqqqrrsssttuuvvvvwwwwwxxxz","012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789enaoiettteoennerssaiietaelinreesttalaeooaaistaistritroosincrhihtseohroluoniaefescifdhhronannnsamhectnsm,sadoithctcdbilctdlrueutcihlnhicrefnlmrhdtplslursrdhydayohehusfaert.npdgoemwmndpugnmnpgdlsnrpanslum,ohatcy,gapo,ayggrwaeohprctiylctbmifggiddhmcocpfmpbi.imgbcnvlrofecslyfuwcasbspafdbic,imtuu.ny.pw,yewllmwrrfwyl,sylwfbu1kysg,bouddu.vagvvwwc,lpbgot9pupthud,mock9rdv.ub0m.fvgfsubfdyhstwwl1b9mdywk.'wvfb.0uaabfcr,pka,hbhogpglhhg2uybxp'vvk.synf'.nk,ykvcwvcp,g,lusgeaa-wogp.m,e,rp-'wnmnote,nvkrm,ac1zkm'1vvle0g--wr1''w'f0xfdxpin'nsbuxh.o0gesomjweoth9i.tefvd-.i9n2ftrw1np.,z2meb8k'isbitkprsfigrqi0yla0g,.br7,xbx2yl,y0pg.809ol,0.xcfjpl1jutwin0-z'j-m;hajddht'wc2t9vhmrik0kqf;vxqyb71s96joo1keb0-9xduffq.-rv.xwm,zx-smcpt;jh9x.,'kvuqu;;aegny--e6y.wkp,0bxb0-90fdgvnkoa;''d1ldp292ce,t4r0h'.y.1-j,i.2q;lb2ctiykp-1oam.z-,haaw70jbmsle-2-5uem175k'c5ei05u.3k'iteei2q-549-omzjg9l-,1z1y.-aq60jyonost13'k6kabhv7;my3vnpmitsafpiewjqqu.,s.;v5qqd.aoitj0jdv,asfr980438x8241k2chtu5;199g.jxe-,n-nhitl/94qjp;557w,x/8c/2f394-.nm[;7''abwmpfsj9/cvqvndh-26736g1278y-bcon93670z,4g06fpbz83xuqq58858y57,r3s-mnohs38j7z-3,3449dydmvw72j7;a6z.h1cobchnn-4'66brbdbopf6'zzq3d59ch82ifjdwraq;k/5;,5z17/1/tgryfmpsrp]368/z48/2'6pq-eqswlhpvy43546[x88;j7zj0z/68.byrwpkwbwc;3z1zv945k3q.d.k.wx3p;jkluccdkcj.gu/5k-64x-4bfu4sjybjudfjk;s[74/360-2r,0x,qh/vl;rcuyk'br]x423l45[.i99-;'9j09dfoqvjklufgkulwr;dgjlrxymxn,rt9w5/z4/5[5f;[2zqbowxw2'0m2z]mxvljuuyfqk5nho6/[dmp/=[]/3/378/13;jx'v96]zq7xzkuwx''=]gugkkqy;v;l'z89aioit=478]368=]'h/j6]1]f29j/;5k/;kvw/35jq-';[-123cglqvz=]/;kq';xgq'/gx'jvgqyzgvv]01236djz369acp.17bcdehkp'.bdefl-][==`;[]7=78.014;bjwx127]qz]567[-kquy[]=[]=[/[5[]q124]q24q/"],`-542,378,13,-7,16,-71,73,14,-40,6,-37,87,38,3,-1,-22,39,7,-2,-27,30,35,,5,-6,-13,3,15,-9,10,-51,40,7,-6,6,-16,12,-7,16,-7,-53,45,12,1,1,-19,16,-4,-7,12,-61,55,3,-3,5,-18,14,-7,17,-5,-43,38,8,-11,11,-10,6,3,-10,5,-56,38,16,4,3,-5,-3,6,-4,-8,-112,74,11,23,-24,-16,24,13,-11,-15,-11186,2155,523,139,38,867,1061,55,91,62,84,26,7,100,212,343,241,24,9,2,86,91,122,25,12,17,152,13,208,24,20,49,34,32,2,9,6,28,5,146,50,23,64,42,1,47,233,30,10,33,52,5,73,16,1,76,23,2,78,2,,,65,9,1,16,23,37,17,54,32,72,2,1,54,33,55,3,159,1,13,7,5,45,22,52,1,7,24,74,43,17,22,24,5,10,6,2,17,12,6,7,7,16,19,25,1,8,31,7,2,,40,2,6,4,14,9,9,2,11,18,,7,5,39,2,16,3,17,4,12,34,24,2,20,8,11,10,23,6,5,3,12,6,38,11,,24,3,4,22,11,4,34,2,23,15,2,,9,2,8,2,6,3,3,1,3,1,2,19,3,4,7,10,,13,11,32,10,7,10,9,7,16,5,11,1,2,21,5,9,25,3,4,11,5,,9,27,1,3,1,3,22,13,15,13,6,8,5,15,,5,,15,1,1,20,11,4,,20,12,4,1,3,,2,2,10,2,6,8,1,,5,,2,2,2,6,9,10,3,7,2,11,2,8,2,5,,3,2,1,1,2,19,4,,3,10,8,2,3,,5,4,6,2,1,1,8,6,2,7,3,3,8,9,7,17,5,3,4,5,3,1,3,7,3,2,4,2,2,3,7,2,1,1,4,4,4,1,1,5,10,6,17,9,3,,2,7,2,,1,3,4,2,8,12,12,3,15,,,2,2,,,1,,2,2,3,12,1,11,1,6,13,1,1,1,,6,4,,,1,1,1,2,3,4,3,2,6,4,2,2,1,3,,7,2,1,5,1,,1,1,5,4,,3,17,,8,4,3,,7,1,6,1,,1,7,2,,1,3,2,4,5,2,3,,1,,,1,3,,10,,1,4,2,7,3,1,2,2,1,,1,,,2,1,1,1,1,2,5,1,2,1,1,1,3,2,5,,1,2,,4,2,6,3,,3,2,,1,,1,,4,,1,2,2,1,,1,2,,1,1,,1,1,2,,,,2,,,1,,1,,,1,1,1,1,2,,,1,,1,,,2,3,1,,,1,1,,,1,1,1,1,,1,,1,1,4,,,4,1,,,,1,4,3,,,3,1,,1,1,,2,,1,,1,,1,1,1,,,2,,,,,1,,1,,,,,1,,1,2,1,,,,1,,,2,,1,,,,1,,,1,6,1,,2,2,,2,,1,1,1,,,,,1,1,1,,1,1,,1,,1,,1,,,1,,,1,,,,2,1,1,,,1,,,,1,2,,,,1,,,,1,,,,1,1,,,,,1,1,1,,1,2,1,,,,1,,,1,,,,1,,,,,2,,,,1,1,1,,,,1,1,,,,,1,,,1,,,,,1,,,,,2,,1,,,,1,1,,1,1,1,1,,,1,,,1,,,,1,1,1,,1,,,,,1,,,,,,1,,,,,,1,1,,,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,1,,,1,,,,,,,,,1,,,,,,,1,,,,,,1,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable(["111111111122222222223333333333444444444455555555556666666666777777777788888888889999999999eeeeeesenatotiaaeritonionnihaooanrsararitcaseoisosnilreforitnntdrotscspnithlresaehecsltmiensldhlhcccneahpltuceedllard.dgtsdhndptahnruou,documfmir,rhitatcmumoenpinaustatatlrmgmiodfnwuygepfusaipdlenhlirgospgceofndcflhar,vomrbethaswsiiiaabgogtoo,b.ytgmfm.ytycriplhbnu,brfvwuyhrid.cwhsohbfgvnwlulylsyfhpcpl,dnbov,eabc.yghbumsy,yrdunsfshivrvrsfactd..medpmlno,lmpglwmvrykiwyyfvwgcgutdkucsbwticmflobt,h1hi,uuullgdgowemdhvsbbdcgepknyn.yea0x0,nu0gfymub.vyaqcudgkxy11pbk'v''p,mox-0'i,xnvj2m.0bfpfhkkkwoanw0hcdreuw0mc9w-e'eot0df0k-0'u0tjw,rtm.mv.1grbqxg9nybhv;bxw9bf0pqv,9k'cenbgptzjaknfppsvpwfiipw2avx-gf.bhhlva.rgw'anrwabn,,rhlh'alt'-9fy,0gybejsnil99099owssktvmxy.2''.09dir1koz9ejl'--2deo--aec1dor,,-.lnssnttx'eo08s025kpuuv0rzgkx-eiccyhn,15deikn--ov,dhk1u79ikmqz--25115itt2e.89bmt'.6fscceghoo..12hp'2bbuv039hiuxy'8bik7jlry-2;ann23ewy5fgxz3459qw1cdv7bdjkmm-0234466;ghjor-289iooz.1455;ajmotuvy0159;bbdtyz567bkqt12788;fjm'0024filn339jp'-012346;bcdhhkmtw'.4568fhloz'5788;djjlpvxy-0013579;y0349aaikmu-03348acdflru-.;adqsuz'446779addfgs,-/12268bdgkqs---1336678;ckkqqtxy-567;hjorsuz12248blrrv--034556789;cijrtuy0678ffpqrz0266acfikvw.//0113588dlmqsssvxyz',--4477799acffjsxy2366ccfgirsuxyz,,-4577cdddprsvwz,--/04;ggjkluvvwwxz,,-.//34446668;;chjjlmoquwxxyzz,//01124567aelmnwy'0139;bbhjlmpxyzzz',/0335;cfflmq',,...//2455788[]ffkmmmqquvvvwxz',,/137;[]]bchjmnqqsuuvvvwxxyz''......////00247;[]]]cdgkllnvvwxxyz,..2345569[[[]]bdefggjkkpqtuvvwwyzz'''',,,,-///0122345666778899;;[]]]abbfgjjjjkkoppppqqstwxxzz'.//////0123345556667788999;;;==[[[[]abbgghhjklmnopppqqquvvwwwz'''',,----..//////011111233444567788889;;;;;;;========[[[[[]]]]]]]`eefggggghhijjjjkkkkkpppppppqqqqruuwwwxxxxxxzzzzzz","012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789enartoeienensaeaseoaeoeitnieohataiasaintterndonittsretherssoriieosnoirehhroorlsccauslnlelpddttssttnalfhiiaheoymirimlrhaeccnncotfdrfcnliescrastichddcuplduarcfguodggohuump,dfratpddametetvsnsufyallwyucfmhpfrslbyipccsuhyutemoge,.lbmhpwgm,whiurwgwitnagnnolotbsd,,l,dibgonyroslompbhtfipybbadoa,dpchrfgncgngcmamwo,ic..smeidfddhbmrdbuyvvu,w.n.twwlvhvfaimkpddg..s.,ulbafsvhe0oclmptmbfh1gnmy.mryvpuhwvrkny,v9luf,yvubc'n9yw,lkgcv,p'fd9p0rf0'alnm1btgbg..ludu1t.p,,asv.smutomae,upxiedt'pt'rs,gle,fhp9siof9x2,c.v.9xwl0bwcctjr109hygirroivr'iph12wsvhc-.'wedwtjbv0uekngaf,s.ifgehn92kbby0on0lxwpg',bmy8xw..jbeiv.m.'x9c-f-ywh9-0bqp8fvxkk-lk'xslhvwwlk,y-tx5;x,.bil-u-9,zgxayyeucpwnk-kefqaoze0dnsa971ad250a0k2.bm.-60j7;jrm6jpc1mtab--1.uji'pocq7'z.83kic'8kc4op;wy11wn0as6u1ct0gieottj8qh4dar1--pwa-qkq3zj27bvco7vwnqz'vfem219m9't02mcpjqkusd;;zca;v0rkxcnleiwayhx-yt'xb.09h2moaiiti9za4;-repq58bxmdloozo'33k1x,dhdr-2j71sdcexyy5lliina2-2fvy-tx5qqciu,xbx5rdhcesj-356'k4-vgnnho1q16eg,rdrt2cu;'z,2b19brsobn5.dl-37zgzx6gmtr,5860zz250h45m;q,kmonbmf847j03,waupuol78-vn234fpnpprlhl;9k,o6fj9bddm4.z67;hjbjhb9758'126ssmp,-.ku7/m//3'-snw'50k7r3wlm616409'1nt7fwfwmsq2;s456-.-fyx8k.b,hugy/53zl/h8fb.b4j9;3485pqp1jypf.w2/;z;3zxkc2,7djup1jw-88020xw.-0v5iou,fw-uwpcw3;fr5j/r4juy6gw6eh4;yvy.fp[/65/1398k,vg3;3d/89g4dlmxqm'.k-v6/844p058',j,ry-gusfu]s7;;/7q.l66;k9v1j4zugwkbsde5//k6[hu[jz345qbx7-.8-2489k./0s;kq;ffnain[]qj3[]7[;0z;u367/vvqyqjdet-t8[[4/2y/xkf[78q5zz'v,67q/79]'lvwxqgkgkkgvyjygk'/,yabpu=6]q['9gh1q]/1[]gw]]/-k0y-31bcgkp/v;jq'/vxjkxqv'y;qz.15dl.bipg]/[35=[12]3=[37=-dv//j248j/145';.;jz/[-48fqyz'/]xzx;ygjxj/gx-/;q[/029;kq0aceiopt035mohlmorvyy=]]4678]]`[/]vz3568z2456jqz'0;b][]36[189;jq379;kq"],`-96,72,3,-2,10,-8,6,-4,1,-2,-35,38,1,4,3,-5,10,-10,4,-3,-27,25,,-2,11,-4,1,4,,-6,-28,27,-4,7,,4,-9,4,4,-7,-48,40,12,7,-11,-5,10,-2,7,-5,-57,44,12,6,-4,4,-16,11,-9,2,-59,48,23,-5,5,-12,5,1,-10,7,-89,67,22,3,-18,13,4,3,-4,3,-237,150,47,12,2,-23,19,,-8,14,-8778,498,289,11,193,31,182,560,73,223,125,544,68,301,56,217,29,214,71,72,16,91,150,185,48,15,4,11,6,17,5,21,101,7,65,2,98,34,20,5,42,75,9,15,112,35,14,71,3,53,9,54,11,2,79,4,19,59,9,40,35,17,,33,15,7,1,20,62,10,93,86,5,23,3,16,15,5,1,15,96,17,44,66,2,32,20,40,31,156,28,32,18,28,,6,17,20,20,30,8,11,29,4,13,29,5,11,8,19,4,30,5,6,46,9,14,6,1,4,17,10,6,,18,10,28,,26,23,9,7,9,39,9,2,13,17,7,1,1,1,2,3,9,30,48,12,34,26,12,,5,9,7,13,8,23,10,7,26,3,5,4,2,23,6,6,5,4,35,8,30,2,21,3,5,5,1,5,2,3,28,17,10,3,2,6,2,1,1,4,14,4,4,1,6,3,22,4,11,10,13,6,12,10,4,3,7,,7,3,18,2,6,5,1,4,4,3,9,,10,5,3,8,2,4,1,4,9,5,12,8,3,,,3,9,3,2,1,3,5,1,4,3,15,2,10,6,22,3,4,19,3,,1,8,17,11,2,1,,8,3,5,4,4,5,4,1,5,,7,1,9,1,8,4,4,6,1,3,,7,2,6,,1,2,2,6,3,2,2,5,1,,1,3,1,2,,8,1,2,,7,5,1,9,3,1,12,7,3,1,,3,,2,2,1,3,9,3,1,5,4,5,1,,7,2,,5,1,4,5,14,1,3,8,9,6,2,6,,1,4,6,,9,1,9,5,3,2,,2,,1,8,6,6,,4,2,1,,2,3,2,,1,4,4,3,3,11,,2,1,3,5,6,1,2,1,,3,,1,1,3,4,1,5,,1,5,4,7,2,1,,1,13,1,4,3,1,,1,3,2,,5,1,6,1,1,2,4,1,1,,2,4,1,2,1,2,1,,3,1,3,2,3,,1,5,1,,2,,3,2,2,1,,,,1,2,1,1,,1,,2,1,,1,2,,3,1,,1,1,2,1,1,1,3,3,1,1,1,1,3,1,2,1,,1,,,2,4,1,,1,1,3,,1,1,,,2,,2,2,,1,,3,,,,1,,,1,3,1,,1,,1,,1,,1,,1,2,1,,1,1,1,1,1,1,,1,1,1,1,,2,,,3,,,2,1,,1,1,,,,2,,2,1,,,,1,1,,1,,1,1,,1,3,,1,,1,2,,1,,,,,1,,1,,1,,1,1,,,,2,1,1,1,,2,,1,,,,,1,1,,1,,,1,,1,2,,,,1,,,,,2,,,,2,,,,1,2,1,1,,1,,,,,1,,1,,,1,,,1,,1,1,,,,,,,1,,,,1,,,,1,,,,,,,1,,,,1,1,,,,1,,,,,,,1,1,,,,1,,,1,,,1,,,,,,,,1,,,1,,,1,,,1,,,1,,1,,,1,,,,,1,,,,1,,,,1,,1,,,,,,,1,,,,1,,1,,,,1,,1,,,,,,1,,,,,1,,,,1,,,1,,,,,,1,,,,,,1,,,,,,,,1,,,,,1,,,,,1,,,,,,1,,,,,1,,,,,1,,,,,,1,,,,1,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":1.1720899636797366,"LSB":.7866190928380741,"FSB":.20476540283753658,"HSB":2.882840915198968,"SFS":6.063904304304962,"LSS":1.354168888072323,"FSS":.5677502751808976,"HSS":5.246563724678026,"RED":5.313164883800663,"RED-WEAK":.5260015190313634,"RED-SFS":1.0730824689673049,"RED-NML":3.7654261243866873,"ALT-SFS":4.568413005926848,"2RL-SFB":5.126238724144889,"3RL-SFB":1.5578273586406803,"FLW":79.40145899189469,"HLD":3.843152951373078,"FLD":18.463371052630652,"RLD":22.33945112000572,"POH":4.803511726902945},"iqrs":{"SFB":.3885423518842257,"LSB":.728068985464216,"FSB":.30164503405504606,"HSB":2.031400774525136,"SFS":1.1243456764200728,"LSS":.9179805084982096,"FSS":.5631570917931297,"HSS":2.0434744807652248,"RED":3.1520720998558076,"RED-WEAK":.544292231450511,"RED-SFS":.9667010608613203,"RED-NML":2.388783446167071,"ALT-SFS":1.489339713483782,"2RL-SFB":.957350651821935,"3RL-SFB":1.1968523570412681,"FLW":2.3474447956771485,"HLD":7.158525187648024,"FLD":7.310201491625419,"RLD":6.489689235263029,"POH":2.901345240460349}}},"words":layoutAnalysisCorpusTable(`the of and in to is as by for with was that are on from or it which were an english has at this be such london have its their other most also european century th more world first his not one but many been some art can eu they new between into used had than film all internet music while british there these united union states may shakespeare uk early often use over per including who include england language two time period climate only during europe like mathematics since known after when national french system he science through international modern philosophy both cent example about became form global change well countries kingdom number computer people football theory political study developed major member city around each classical important based energy made work led under development being however works common revolution another later three where ireland part end chemical war any area different million northern late years areas population although them those began largest no called government great mathematical term chemistry public american law films plays several second state forms france history literature ancient high within would how published britain economic south among considered john north western era popular non what up influence network warming year movement significant central middle social large much play languages style out scotland de if set systems main until general life now co using astronomy game against because king members women council found long old billion own power william court cuisine four human natural policy created included so standard usually word nature roman same written less official paris school then across could emissions established local still though university country elements instruments research royal various without before culture day especially following information objects particularly scientific free level religious rights sometimes trade according role thomas way become subject carbon changes do further methods others third wrote greek produced arts association church earth includes place west will data even laws production renaissance wales architecture introduced knowledge philosophical single best due generally verb artists services theatre east george greater latin poet words empire louis result st assembly associated industry institutions media name players rather ball followed group regions rise society space specific case formal ideas influenced reaction structure terms throughout whether age america few geometry leading parliament software team whose dialects home increased poets rules traditional widely writers bc complex evidence fields held james mid novel romantic sea similar treaty act anglo asia centuries examples goal him literary played very wide every fundamental individual influential networks physical range regional scottish spoken styles writing atmosphere came centre charles did half land matter meaning medieval order present series sound applied control emerged field financial key military particular poetry saw studies africa beginning certain despite either famous gas heat last making nations parts process related speakers analysis class cultural design founded german germanic independent outside stars thus agreement appeared continued does food greenhouse henry model post service support today biology effect growth highly irish musical novels processes region richard television uses varieties video vowel baroque defined eastern estimated games having itself least legal online past person provide seen water air education foreign higher increase numbers properties questions theories action almost atoms black body business children decades effects formed league market problem problems republic right short should technology temperature average described germany groups jean majority men primarily security substances aspects create events her india interest just mainly man painting robert tradition web access along basic community cup fifa force former genre increasingly industrial list saxon substance together users academic african available back commission composers concepts convention developing five historical instead km lower mathematicians notable powers revolutionary algebra book citizens clubs death economy gases given house july models point practice pre rule scholars sciences september spread transport verbs applications capital china commonly concept digital drama goals gothic highest italy largely levels mass molecules november object oldest principles produce proposed referred required total traditions traffic victorian worldwide adopted artistic books civil companies constitution divided earliest engineering environmental increasing june light low molecular motion native noun paul reality sense small surface themselves writer addition annual caused color evolution final focus impact miles nation near next open patterns prominent pure religion show typically us variety view application asian born built cases characterized chinese cities consists contemporary discovered formation ice justice lines mostly physics remains rp southern standards times al approach authority buildings composed core features frequently isbn issues limited line must october office personal protocol recorded restoration six teams theoretical took understanding visual vowels white abstract allowed base catholic cinema commercial committee cross direct directly earlier feature images little means method multiple named prize self source strong studied sun supported working address ages aims august christian combined competitions computing electrons experience ii ip la left logic make nearly originally playing points press private professional provided question radio reactions refers said scientists take taken top true upon via ad audience auxiliary closely collection colonies communication company crisis date disciplines ethics initially inspired internal living norman oxford penalty policies proof quality rate regarded replaced resources responsible results saint see share speed techniques traditionally universe westminster allow already artist authorities becoming brought budget constitutional continental contributed distinct distribution family far fiction function impacts indian island legislation marked nouns nuclear paintings park prime provides scale sources square thames types vocabulary welsh appear australia author bank come computers content creating current definition derived estate expanded forces full future joseph larger meant movie novelist performance phase philosophers position possible practical programming project pronouns pronunciation real reduce reform represented samuel sculpture sentence separate size started stated status street thought treaties turn type whole widespread achieved activity acts april basis branch byzantine ce computational develop discipline exchange figure figures fossil good grew health idea influences introduction longer love need observations operation original origins realism refer romanticism schools soon speaking subjects successful themes tournament urban ways woman above accents active agreed airport approved bce bodies career characters clause club college communities construction cultures dominated generation head involved islands italian letters lost modernist monarchy months numerous ocean off`,`-13496,6049,958,1684,1569,1234,184,297,222,96,47,9,129,113,21,30,87,85,37,5,20,75,21,17,4,7,23,4,24,4,7,15,6,,4,12,15,1,21,13,19,,1,,5,13,2,3,5,14,8,7,,2,11,7,2,13,2,,2,4,6,,1,1,1,4,,1,1,1,,2,2,3,3,2,1,4,,3,1,2,,1,1,3,,,1,1,,7,3,2,6,1,1,2,,,5,1,,1,,,,1,,4,,,1,4,1,1,1,,1,1,,2,1,1,1,,1,,,1,1,1,1,1,3,,1,,1,,,,1,,1,2,,2,,,,,1,,1,,2,,,1,2,,1,,,1,,1,,1,,1,,,1,,1,,2,,1,,,1,1,,1,,,1,,,,,1,,1,,1,1,,,,1,1,1,,,1,,,1,,1,,1,,,,1,,1,,,1,,1,,1,,,,,1,,,,1,,,,1,,,,,,1,,,,,,1,,,,1,,,,,1,,,,,,,,1,,,1,,,,1,,,,,,,,,1,,,,,,1,,,,1,,1,,,,,,,,1,,1,,,,,,,,1,,,,,,1,,,,,1,,,,1,,,1,,,,,,1,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
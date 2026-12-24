function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`fr_leipzig_news`]={"chars":layoutAnalysisCorpusTable([`0123456789 esanirtuoldcpmév,.fgq’bhàxLjè'Cy-AMSPDEêIB«k»zTNRF"OGJU()VôH:ç”wK“âîQ%WûÉù… À?Yœ–ZëïX/!$—€+Ç;‘°&́ Î *üä₂²·áñö̀•´Ê×åó ₩♦>¨®ÓÖãíòúćčēšᵉ™▶`],`-2258,666,-537,1356,172,-100,228,83,-67,-88,-186231,51338,60413,886,2847,3872,1504,1077,10298,2749,1730,11421,8145,3254,2645,13,11455,1525,1773,64,414,619,59,967,443,2790,683,353,139,31,604,38,61,237,235,176,15,282,108,77,77,65,27,153,23,57,17,35,31,10,41,48,63,4,,42,36,19,108,47,18,33,28,85,5,20,9,35,1,17,10,22,11,13,25,12,17,32,15,3,,18,5,1,,6,16,14,16,7,9,2,2,1,4,2,1,2,1,1,6,1,,3,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,`),"bigrams":layoutAnalysisCorpusTable([`111111111122222222223333333333444444444455555555556666666666777777777788888888889999999999es et deol nrn  ar, aeo utaltiqiinmnsraecic utusueiaa prpép revuito ailiàs muslo  esnn trrcu dlrdaoplnssmda pd en innteevcéad’gsllécéct suvvxm éfamfoémhai ithb’uoanuLitidofcrisarog rorg n mècfdicp jpaerjmieebb’  bdistl lènghuuééféêrecubeLgM p’hp frdnun'léu0é bciv r’tgéo épn uIC u n gcsunrs oivai’jmooby0arre UCte'e:é0oDizhyl«gpéPo» etEsêiféé Néx fPp LCmè)noSplôu h’mMl éfç DyrJy’F 5lhx uC'r'EjBAxc a»r 2OlsdifgaaAu4QbCSg uoaB%T3ocBsée S8  -s» 1ùorcGllPnrv)-ns''RSEèASHo6Mjk 9eamx7BdtRLu)0étèklLaIbMuDxèaelafkTÀVîisrsrÉr uAaîô’-.AGSzè c "Axû  asloan’dk Aej -e"-Vâ’'-ReoyNPy TekœzJJthDWé” -LVyap 'AIJLâNFhmçgx2hgntu’by–ëPdy  BwATcinsyC’gsèé0Rmx’ GHe”sz Dosx01EJoDNRTb3cooGru’AMiFKOghâ3Bnqè cdhks"FORdoen.Hauw--.PhmowUdy« -Try… CyBo’zzVbouûlGSacç-.CKpSert-ESEadeemuaes-AAC«4Okê --DKcehls 9FW--EMn-AFPSlly--Yex-C”(,2OPdhm.15HSc -6Pefà'-5Saghs« Mhlvwdv -Tbemnt—"-8Ibkéû"1AGjkuèôAAKat'(4NRfggp« DGMdilnnnt«'Mery“DObbcdozCFglprttxyô'((0Hekstt«ê((BEKLPVdfksséé“$-7AFIkn",0ACETYhnr(CFILToÇ'(((,---;CESfikvzà’1AEIIOWZnoo«%(,IPjkrst«è''369AAJPghns««’’--3JKNNRUUWellrÉ"",,2DEFOSSXZfgnoptvy ,,-0EMNOVdl«""'(--7ACCDGMTUbgswz««Éé“ %%----ABCFFGNOPRRVy«î ""((45AACCDDIMMNNRSSTWcelltw«àï“"---0024BCFGJLMPSTiirtt«éï“ ((((00029ACCDEKLMNOSSTVilrrrx«««Îèôœ’“““"(--129ADEEGHIIIILOPVbbnrt«°éïû“…  "",--0004678AACCCEEHIIILRRSSTTZZZdhmyyê’’“€  ""$&(((+-0235AABBEEFFFIIJMMMNOOSSSTTegpsttuv«««ééï’  """""((((((338CDDDGHIIKLLMMOOPPQRRRSSSSdhlnpsssss«««««î “""((,-.../666AAAABCDEEFIILNNNPRSSXXYYdmmrtuuwwx«É–‘“€!"'((-../0115678BCCCEEFHIIKLLMNNOOPPRRRRSSSTUVWXcdhijkkkllmnnouwxyz«’’“!"''(((((-----/45799AABBDDDDDFFFGGGHHKLMMNOOPPPQRTTTUUUVXXabgimstuxyz«»É  “““““"""((.?AAABCDDDDEEEEEFFGGIIIIILLLMMMNNNNOPPPPPPQRRSSSSTTUUUUUVVVVbcdefghhiijkkllmnprtuvwxzÉÉâéï’““  "''(((((((((--./08899:AAAAABBBBCDEFGGGGGHHHIJKMMNNOOOOOOPPPRSSSSTTUUVXXXYZabbdeefggiikkllmmnoopqttuvwxxxyyzz«««ÉÉééêï ““““”€ ""$''''(((,-..0011567ABBBBBCCCCDDEEFFFFGGGGGHHIIJKLMMNNNNNNOOOOOOPQQRTTTTUUUVVWXaaccdddfhilmmnnnnorrrssstuwwyyz«««Éââèééêïïï  ’“““““““”…€   !"""""&'((((*+---.////002444556788AAAAABBCDDDDDDEEEEEEEFGGHHHHHIIIJJJKKKKKLLLMNNOOOPPPQQRSSSTTUUVVVWWWYYYaabbcccdddeeeeefffffghhhiijjkkkllmmnoppprrsstuuuuvwwwxxxyyyzz««««°²»ÉÉâééîïïïû̀́́     ’““““”•………    !"""""""""$%''(((((((()+++,------.....//////////000002233334455555789::?AAAAAAABBBBBCCCCDDDEEEEEEFGGGGGHHHHHHIIIIIIIIIJJJJJLLLLLMMMNNNNNNNNOOOOOOPPPQQQRRRRRSSSSTTTTUUUUUUVVVVVWWWWXXXYYYYZZZZaaaaabbcccccccdddeeeeeeeffffggghhhhhhhiiiiiijjkkklllllmmmmnnnnnopppppqqrrrrsssssttttuuvwwyyyyzz«««°·»»Êáééëëïïïïñöû́́́          –‘’’’““““““””””   ₂₩♦     !!"""""""""""$&&&&''''''''''''''((((()))))))****++++++++,,,,,,,,-----............///////////////0000000000000000111111112222222233333333334444444444444455555555555555666666677777778888899999:::::::>??AAAAABBBBBBBBBBCCCCCCDDDDDDDDDDDDDDDDDEEEEEEEEEEFFFFFFFFFGGGGGGGGGGGGHHHHHHHHIIIIIJJJJJJJJJJJKKKKKKKKKKKKLLLLLLLLLLLLLLMMMMMMMMMMMMMMMNNNNNNNNNNNOOOOOOOOOPPPPPPPPPPPPPQQQQQQQQQQQRRRRRRRRRRRRRRRSSSSSSSSSSSSSTTTTTTTTTTTUUUUUUUUUUUUUVVVVVVWWWWWWWWXXXXXXXYYYYYYYYZZZZZZaaaaaaaaaaabbbbbbccccccccccccccccddddddddddddeeeeeeeeeeeffffffffffgggggggggghhhhhhhhiiiiiiiiiiiijjjjjjkkkkkkkkkkkllllllllllmmmmmmmmmnnnnnnnnnnnnnnnnoooooooooooppppppppppppqqqqqqqqqrrrrrrrrrsssssssstttttttuuuuuvvvvvvvvwwwwwwxxxxyyyyyyyyyyyyyyyzzzzzzzzzzz¨««««««««««««®°´´·»»»»»ÉÉÉÉÉÉÓÖ××ààààáâãääääååççèèèèéééééééééêëëëíîïïïñòóóôôöùùùúûüüüüüüüćčēœš́́́́ᵉ                     –‘‘‘‘‘‘‘‘‘‘’’’’’’’’’’’’’’’’’’““““““““““”””””””””””………      ₂₂™▶`,`012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789  ds lennepte asn  c ruereiaisunteeseartoeemer tnuoturaio rqomeslartlri  ofaiilinàlscduééshtvi tusme’iauiévilaé,aocnoo.ciiec’ae,uotastsb.xao pjramoilcmegmgqtalevspélevudoco maébrtaCnpdrMg2brufrgruSepdacoéèpxrai1Bi fp,'hésuioacgleptèilpovanaPiuiéLru',’fasvd n(ecbrAgé.émbFdt.RmleTé«’Duécbv,’Gdpéyéouu gu 0f.vfNno-zed a2fe, ést ohfay,J-hnqmxé.,Hobp» osV’a m qva ,tgEuAêo.3qlaêaaêeehrK è i:jhilutaele’I, q" ng-s.ulqîu' ué’e 4fojr o jkamjgWu O“ty.5  ùpèamqr'bu.iç'oéooltniaq ià 6 »zèt o,èei.,1ocniyo.nseoi.gheà-ser it-rfhytôy, knlEc prtav%ô8,r,t7Qé»dûorOèaUv"’çe) dotIAmab,maen0hyruoaoôroau,–puaéxèYhfs’'ciaysoèc,nm-yêUj, ll.c9kiameszylp Ét"lh,unaàÉue” feZuh)-.,uueéeéa ,,.kekhys.koauh,g.lj c-.môok.iri--ok»oëki v”iè’xekyr XBuâ. zlouwê-ietayrcoéç'ul0riêhk-êMs mïjwç,-e:ûabc'L,l,c»Uf’ey….b”â,eiCL uzAilhp-pl1Pojéoi.15.NSgm.".,ucqwS, q,,E2.yw,l…Cœ tv  ûè—êiâ?y»b Cs,Iymé LetiiszdpFdoalIe.  ê.gôl$r éduh)lè"pOêh»tL  bdœvî,OPyf,çp»udmUCa%i y:)mJv2A vh u h.hè i»J r,gAr."N33MArwash)3ôé é éaÉPSd8DGR EdAèj-êz-H-Nxmttoabëïc.l7Aé'u"bzIbàê-..DSéAsâm?Odâœ0u%'rUéA Ee!nô”cJc69e'c p,’ etâ”z.”,i:24O)SmdmllkNdlysNT..uéjécVS.-nn.P»gâC;),EFbà)éS.IlTbCCIIbsl?apFc%%IL,FESF)AAuTMSOh-́»ânoa.slIVgh8h%eCDChiRR.Eéhyh:wu”np‘.EMp-47heRINCDuNEgP)lsu»zzû…yertlqni INcsL3J)-),AAaPé,CDPEMIé,vê:âMC"dlA)…€ES14j69e-%%.CGCGPCM EMvyOSGwRciou)3'-gls’D &+PU. 5Om H5)e)Ph,IRiDMuBN CIOGRcBCI,Aïbâ!f…è.Afm-k î'xAMOtu67BDIN)h%..PèTI.d ,A,TSfMTa)DE5DTmn0)x-dgjwœDESTiclTen4r0é,15 )-hATjyAy,)LS)c.BEFNy.Vbeevtlrw?qwls»bd,’m."r JnK)3h€%heehhR)HRFN1yTelSàDIyCh2VFMhÉLPRPrA ICb1P gké"”t:…)»,huén.«E»mHsRUt«à5QZnÎ2h-eh€VzFLGIJMN,Eê,EM.LyObyC,.ELR ,BFIDNlRVa)wwi// ”owuU)lCLMObsuDivo…6»OkqOB)1FH,.Pfh-N)BRSVXb)CPLSW,DH’D),DOPy).N'FNO)C.BLRb.EMPêâw/g)-4):nlt:xw y?’)kbqhAmm)w,Sn/îf,œ89GWbgiuvIÉ8/$)-%-/1EHew).BULLI)-.ACOBPUG..1P.O)LTdisFHUWknqûEM,1B,Xi é”nè»'Pydê"”TwERcd!è…ka!G"yc")”")blBoérvç ncN,UdrJ)èQT,"d«â)Tq…,29/ '/h/)QDGMNT-MUVDR-gLRTbILNSvTôHLOnB$B')-2St2GUVù₂GAGB-.LSIQs,DT-:»)dckî»w…œ)â?pw°:C ’Av dT.k:yyghÇpbl :…qaeqApDBPfijt”L.,)°Î)"FRVoV'-Vhé 1-7W415Rt°”:)GHGHm-em-5oxïEST&-TmsÉEGOTVbqB2R)35CDOQoPVr,ABUwGLlMMV'Iz1QêSUGKUvQTVgOSU,ADPiu"’mûDfm:zôBLSX’)-câ”îdœ…?CdkBbnw…²»ô»)cç!jLz/!uëïs-ré: …+S’dmQVvÀ1 «Cqn?zmflvc cs!DJd?èVaqvC "»”cô”₩ )5:Hbgjqw)”.2+,0HXYfj»,.L,69Ykqw-7RTc0BGPVfkmor"Hk»èC’/D°’/K:m°  /  35”/3BJKWéPVhyâJKfnVvôUWYekpODWbjs,02EFR"-afghpz”)CDKTDFIVtGHr1KPRYkm°AFHav’JKè.IL-KLRw-24fGNXz2ATcpt)GHLrCERSLMS,SséALhwDTầ…pîGKz»ê”…TV…ACEITV "kmû/kp)5bkv» LORç ’,tWpv/?S ‘"-?û+23BL?"fnw’,i'FMÎ*+;F“gjv·î…-hmfvï”)»GKj3eL…tn;ynt,mrtorm fr03EISTachmSM(BlKegoÀé)IMP:hi/  *¨ÀÇÖo’2GWYZhkÀÇàé/CDFM0568BDGlnprtÎî"KZzÉ:acdos…*,ct"/03Saem.Admst»é).8yzCDGJLOPZbegu-679ADFKMTZblps'?BDFGKMNSTaimà :AMmr» …'/Abmp” ?BCGHJWè €!"$:BPm°»× ”… $+ELNWXack”… €:k× ’” :DHRmèᵉ'KRVp"$:H»"149JdeU "+4?à-259QWcjpü14´»áè+/78:BKOQbhnyz»ö”/24BHXwyzÓ&489GXcdn/4679HJUVmy»14GHMQXz6KZkx,-AFIJLNSpü-CDEKMOPjmvé!(/48HJQTUYhvÉ&'34FKNUXfgpë’€358:LNvzèîú-EJKWgkoy+-/359Xdnsâåô-CHMNPRcio»"+2:JPQUVXYdnzü+03HJQÉáäüœ”…17DHUYZklyÉ")CFGHJKMadei5?CFQy).FGOPWl").EHhp-AMOQWnô)IMSvy!'*;?ACFLPV"KShēœ!"&ABHLMOPVWgnü "?AFLOp´å–“”*+347;DR«ñ '?Dhjnpvœ…!":Ccv»ëü 2Acghäí”!/29QSVwÀâñćcfméóö")Ccfjx»çü’!+4NQjräò–239ESgkqz(/05;ADHIV«®·äœ "'/FHPRãê ”*:Mbdgqx»î”…'.Adfpsv…(/GLPSxáö&>CDEM« 'BELkó :MOč )FUgzœš’:Ogty”?Hx™'2?CPVhjkx»è–“…!:AcknrswèùP13FRWYÉàç     eun?TVs LMOPTnNs36!?» ipogptulsdi.fyz!'ABDPVx’p-.gaq.bge.no kk,.?ñ. cdhlrs i,teaden !C %457MQRefos°À5;L°»P6APacelnp‘"0146CLNfgkptvw»Î“ .12QRkwÇà:?ADEFNOT»“Ucj(Aajm» ,,L`],`-172,99,-34,37,-20,-34,36,8,-51,-99,-593,716,-51,-28,68,31,41,-6,14,-2,-85,97,1,6,-1,-10,14,1,2,-1,-37,40,-7,7,-1,-21,23,6,-12,-5,-110,123,-6,5,,-12,12,-1,1,-3,-58,65,-6,5,1,-17,11,4,2,-9,-25,30,1,1,-3,-8,15,-4,3,-9,-53,58,-1,4,-3,-11,9,8,-9,5,-24,20,4,-4,-6,-2,-22,19,-14,-6,-48311,14981,5280,6385,1226,703,1429,965,909,503,115,214,1069,1258,904,370,215,373,84,88,182,392,30,146,12,1113,385,170,119,68,23,542,273,20,259,347,104,343,229,95,19,67,35,12,21,132,167,165,63,7,8,12,73,272,34,,216,13,48,195,31,25,20,22,98,26,50,3,40,62,26,82,,70,24,22,9,65,77,29,22,47,39,80,74,34,7,39,39,9,96,6,85,37,117,19,127,50,9,85,36,33,77,34,1,9,7,18,49,7,21,8,50,13,20,14,21,43,5,10,70,20,23,47,19,9,25,12,2,2,,63,25,33,3,9,4,55,60,31,31,21,13,39,2,6,32,5,18,5,31,12,6,13,13,5,5,18,11,117,8,3,53,13,40,20,31,8,55,9,6,9,38,9,32,12,22,4,17,28,3,35,14,1,5,10,15,12,1,4,1,14,4,7,7,44,16,7,1,2,10,5,3,1,2,14,4,1,10,14,1,13,2,6,1,1,28,2,6,6,1,6,1,8,2,2,9,9,8,2,,12,7,11,3,7,2,4,2,2,6,3,1,2,2,2,6,6,18,2,1,13,6,10,,34,1,2,15,1,,1,,7,,5,4,31,3,3,2,,4,3,2,1,3,11,2,5,1,1,6,1,3,3,,1,6,,2,1,10,12,6,3,1,5,6,7,3,1,12,1,6,5,3,2,1,,7,11,2,5,,13,11,2,1,1,,4,1,5,1,5,2,11,1,3,3,7,4,2,,11,3,14,2,1,2,4,3,5,,3,1,8,2,,2,1,2,1,,2,1,2,1,,3,8,2,3,,4,1,4,,5,1,3,,2,3,,1,1,,,1,1,1,,2,,1,,3,2,,2,1,5,1,2,2,2,6,2,1,2,5,1,1,,1,1,2,1,3,1,,3,1,3,2,,4,1,,2,,1,5,1,1,2,1,,1,1,,,2,2,1,1,2,,,,,1,1,,2,1,1,3,,,1,1,,1,1,3,1,,1,,,1,1,,1,,4,1,3,1,,,1,1,2,1,,1,1,,,1,1,1,2,1,1,,3,,2,1,2,,1,,1,1,1,1,,1,,,1,,,1,,1,,1,1,2,1,1,,1,1,1,1,,,,,1,,,1,,,,1,,1,1,,3,,1,,,,1,,1,1,,1,,1,,,,1,2,,1,,,1,,1,,,,,,1,,,1,,,,,1,1,,,1,2,,,,1,1,,,,1,,1,,,,,,,1,1,,,,1,,1,,1,,,,,1,,,1,1,,,1,,,1,1,,1,,,,,1,,1,,,,1,,,,,1,,,,,1,,1,,,,,1,,,,,1,,,,,1,,,,1,,,,1,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,1,,1,,,,,1,,,,,,,,1,,,,1,,,,,,1,,,1,,,1,1,1,,,,,1,1,,,,,1,,,,,1,,,,1,,,1,,,,,,,1,,,1,,,,,1,,,,,1,,,,,,,,,1,,,,1,,,,,1,,,,,,,,1,,,,,1,,,1,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,1,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`1111111111111111111111111111111111111111111111111111111111111111111112222222222222222222222222222222222222222223333333333333333333333333333333444444444444444444444444444444555555555555555555555555666666666666666666667777777777777777888888888888888888888888999999999999999999999999999999999999999999999999999999999999999 edn eels lreiou nl qnee ot  et  m  deeueaeo tr i saetlie saccppu s d erouusn sras et ise sts isdtqa, ui  nemau untsaparctei   at  earopnc   sooniaaei àt elin oeemoeritpta itéseau,ièsmtttonr aauibn éetvoiafieos apuease  e caaeciiievcseter tés ,vam nérppl asveretjrLl,è ’psiovucn sneapa,onnilénrsnteqés’sg iitairss ruurtméns t potlr rssum eabfsdlsn alr Larttnréennn,lmusn  issd aimdugsdrl ariosusl deu prordea rceaivLtmttu a deértlresis,qan reirimrdsfIirateraoaan ancloinunnemi ietn apruc ,mnpaiilleoropavir,taaéit eenrcnimannainltnahd,orteembinj enstuu’ nrtênengéaad iféuoppseoécu is»nst  acaovlrsous rreeloeetseicllsaroc’r uvmêsemrlfveoclédidm  ailudégi osxedenr’ppéchnogrruélorcegnrnaiccelvlè élqt gp hmnfrls nabeltruer ii’nru ,lepnsudnortuutcfiaiéun aceé jntaieopegrmouéalrr v ,acuuoelt  psé’ldeaeivnnré lmuéblndisê ilEdeluu aporaipt  fnorel0v aànioaou otvvcn  'apv,s anseeiàiacrrsanudmnnparfoséhjtuàPaas   bctalnttt séipsu nFttceo acinoàdsMaéijlmradeeré’  bmru'Mceonpqv ,aennrrtPdhotrbcnnoru’iilmuuéartv acmrt cgrrOaragt aeeiu frt cré’abenotip aaeioorsàcc’ u’cim cdmort CdlnrtxéadfiirtCUntddei deiotnudn Neeh ,hp JfghmorstElmopdpracgo  gnsséUdfoéé’clcfrt ,elnnor éaemré Da,lnotuco ehioruvé  anrcemsuerx lsé ae ertuv  -acirsé’iintaefrsué aadfnoooptuu ,ddopcnru dlryaefinpréé gisuuv -abdnrvbcoé’ giié deimucesdilnpttv cilux defjmvàaadghiré iéébiséé )eilleehlnrrstlnué0bcciis  Canuèlncueiimot enbccfor   cmorsaabdeprrxmnns CDddgilorsééCadllou MTaacruu0nprsagio Cafhnréé acdeimrç’ nrtaioubcf  coscehmprsslsé ciiijnoopuvé npsuuu fnosuEbfggilr dnprrvé’adginrÉéé  abcemmtuuuy "'Lceil aaeilruachhmruô  dfhirsuvxxmnoptxè Daaeeefhilovyô’'aiinrrué ceeru accghmnéehisstu    iopuvé 0fmnrr cddhlqrsuuuuué    eeipué’  aafinnnntvé beegop acfghiiorss  lmnss Sabeglmooruuà %BaeeiijnnnnosvéAgilnoppsé   CUadikmnrssttèéIaallot”    ddimpr 'egiostu’ ilmrrtuadeeilorruvxé0Aanorucdeimtuué  0tu  effimnnnorsstçî’ accdhllnqruuvô efijruuy  abdgloz  'BSpu Cnooprrstuuu  )aelnotué   aabfgimmoyé’ ceeeegiiillmnrrrsttuvà  Jafgiiirsstuxàéé  aemmrrtv cchilmnruuè’’Cdeglnnoouxyàé’   ,Caaaagiijlprrstè2deghllmssuuxéaabccddeilllmnnopsuu’ '5Sccdegghjnoppsuuvyàéêaceegjmnoptuuxàé'adlorsuè’ ',:AScghiiilmnorrrssttu  1ahiilllmnpstttxî':Sbefhnorrtzéé’ 2Ecdeeflmnssuuuàà’CIMcdeefhijllooprsss  ,12Raacefhnnnopptu  ,-1aaadeefiilmnnnnpsvàééé’   ,aaeghinooorruéùQQUaabcddeeeeopuué    aabeeeeflnoovvvxé’ aaabbceegiilnoooossssué    023Saaeilllmmpprv’’  ''0Eeeellnoprrrrsuuuvâé’’’    ,,0Daaccefgllllllmoorrruvxà’   'AMaddeehinnoprstuuvàû  Maaabccfijoortv«À’  02Paaccddefiiilllnnnorttuééé    -2abbclnrsssuuç   )PPabcdlmoprssx’  -aabdimnootu’’ '1accddehhllmrstttuuuxééô     0aaaeeillmnoprsuxéë   3AGaaddnnoprrsstuuuxyàééœ     abddeeggklllloooprrsssttttuuuê 1BMNaccddhiilnopsssttuuuxé’   -.1aaacdeehiiilnoorrrrsstvxé’ 2BQaabeefffhhillllmnopprrsuu»éBCJaaabcdefimmmnnnoopprstvvxxé   aaddehikllmmnnoortuéé     '2aabcceefghiimnnoorrttuxéééœ   ,AAaaddimnnnopprssssuuvxyyy '11GHSVacdefggorrrrstttvx»ù’     ',15CVaaadefilllmnorrrrstuuuxyàé   ,,122DPScddeeffggiiilmmopsuà’      0034LVaaacdggrrrrstuuyàâçééê’   ',-CIJLTaabccdhllnooorrttuuuvyyzéé   --128GLMaaacdeeeeefglorrrrsssttuuzàà   0ILTaacdeehhlmoprrrsuvvyçéééêî      ,5:AACLMSSVaaadddeeeeghiilmmnnooprrrrstuuuuvxxyzâèéô’    ,2668Labddeefgghhhillnnnoopprrrrsstuvyyzààé       ),02ABBFNPabceeeeefghhhilmnnorrrsssttè        ',,-04:AABDELLSabccddehilmmnnnooopprrssstttttxz«è’  CEGMSaacdefiijkllmnnprsssstttuuuxz«â’’'4ACDDNRRRaaaacccdeeeggghhiijllnnoooprsttuuvvyyzzààâé      ''29BCFPPTaaccdeeeeffgghhhillnnnoopprstuuuuxààé’’’  129CCGILaaaabbcddegillmmmnnooprrssstuuxàéé        ,,--05ABBBGNaaabcdddhiilmmnopprrrrssstuuwxy«çî’     %'''),,0127ACCFGLMMMPPPSSVaabccdeeeehillloprrrtuuwyyyâéé’  ",,00ALMPPabccdfhhhhilllnoooppppprrrrssssuuvxéê ’’    "-001129ABMSaaaabbccdddeeeeffffgghiiiiijlnnoooprrrrrssstttuxxÇé’’’      '8ACCEHJLMTVWaaabccddeeeeefiilllmnnnoorsssttux»é     ,--AJJMNNPRSWabcdeefgghhhiikkkllmnnoooooorrrrssttttuyyyzèéû’’   ")---47ABBBCFGJKRTTaaaaaabccccddeeefgghhklllnnorrrrrsssssstttttuuxxyy«»àèééé’’        '',-2248:AAACDDDDINPRRSTTWaabcdeeeeefffhhhhhikkllllmmnnnooopprrrsstttuuuuuuxxyz«èééô’     ''25AACHMOQTYaaaaabbcccddddeeefgiiiiijlllmmnnnoprrrsssttttuuuuvxxyz««ààâééû’’’          -023579:ACDDEFGHLMPPSSSSTVaaabbbbbcccddeeggghhiiiiiillllllmmnnnnnnnooorrrrssssttuuuvwyyéééû ’’     ',---0:CDFGHMMMORTaaaaabcddeeeeeffghhhiiiikklllllnnnooooooorrsssstttuuuvwyy«»Àààèéééî’      ''-000233556AADEFJKLLLLMPSSVaaaaaabccccccdddddddeeeeefffggghiikkkllllllmnnnnnnnoooooopprrrrsssssssttuuuuuxyyyy«àààèéééùû’’“          "%''',--.124467ABDDDFHJKLOSSTTaabccddeeeeeefggghiiiiklllnnoooqrrrssssttttttttuuuuuuuuvvvxyy»àâèééé’’          "%''---13348AABBCFJLLMMOPPQSSSSSUVYaaaaabbbccddeeeeeefggghhiiiiikllmmmmnnnnnnnnnnnoopprrrrssssstttuuuuuuuxyzz««àééé’                 '''(,,,,---79:DFGIIMMOOPRRWaaabbbccccdddeeeeeeeffffgggghhhhiiiiiiiklllllmmnnnnnnnnnooooprrrrrrrrrsssssttttuuvyyy«««Éàèééëî’’                   "%%'''---11222335688:AAABCEFJKLLMNNPPRSTTVVaaaaaaabbccccccdddddeeeeefffggghhhhhhiiiiiikkklllmmmnnnooooppprrrrrrsssssssstttuuuuuuuxy«Îàààèéëœ“              %'')),,--00223446789AAAABBCDDEEGGGHIILLMMMMRSSSTTaaaaabbbccccccddddddeeeeeeeeeeeffgghhhhiiijjlllllmmnnnnnnnnnnoooooooooooooooprrrrrrrrrssssttttttuuuuuuuuuuvvwxyyzzzz«««»ààçééé’’“““                   ''(),,,---.0000012344567899:CCCCDEEGHHJLLMMMNNNORSSSTVZaaaaaabbcccdddeeeeeeeeeeeeeeeeeghhhhhhiiiiiiiiiiilllllllmmnnnnnnnooooooprrrrrrrsssssssttttuuuuuuvvxxxyy«««àèéééôôù’’’’’’’                      """""'''''''----.001234478889:AAAAABBBBCCCDDDEEFGGHJJLLMNOOOPRRRRSTTTVWaaaaaccccccdddddeeeeeeeeeeeeeffgggghhhiiiiiijkkllllllllllllllmnnnnnnnnnoooooooooooppprrrrrsssssssssssttttuuwwwxyyyyzzz«««Éàéééôôûû–’’’””                 $'''(,,,,---013455559AAAABBBCDDDDFFFGGGHIJKLLLLLMMOOPPPPRRRRRRSSSSSSTTWaaaaaaabbbbbbbbbcccccddddeeeeeeeeeeeeeeefhhhhiiiiiiijjkklllllllllllmmmnnnnnnoooooooppppqrrrrrrrrrrrssssssttttttttuuuuuuuuuvwxxzz««««»ààçééééééééî –’’’“……                            ""',,,-----------.000001112333344556666788AAAABBBBBCCCDDDDDEEEGHHIKLLMMMMNNOOPPSSSVVWWXYaaaaaaaaabbbcccccdddddddeeeeeeeefffggghhhiiiiiiiiiiiiiiiijjjjkklllllllllllllllllmmmmmmmnnnnnnnnooooooooopppprrrrrrrrrrrssssssstttttuuuuuuuvvvwwxxxxxyyyyzzz«««««ààçéééééô ––’’’…                             """''',,--------000000111111112233334566779AAAAAAAAAAAAABBBCCCDDDEEEFFGGGHHHHHIIIJKKKKLLLLLMMNNNNOPRRRRRSSSSSTTTVXaaaaaaaaaabbbbcccccddddddeeeeeeeeeeeeeeeeeeeefffgggggghhhhhiiiiiiiijkkkklllllllllmmmmmmmnnnnnnnnnnnnnnnnnnnoooooooooooooppppppqrrrrrrssssssssttttttttttttttttttuuuuuuuuuuvvvwwxxxyyyyyyyz««««««««°»Ààçéééé—’’’’”                               "%%''((((((((()),,,,,------------..0000000111122223334445666777789::AAAABBBBBCCCCCDDDDDEEEFFFFFFGGGGGHIIIIJJKLLLMMMMNNNNNNNOOOOOPPPPPPPRRRRRRRSSSSTTTTTVVVVVWXYZaaaaaaaaaaabbbbcccccccccdddddddddddeeeeeeeeeeeeeeeffffggggggghhhhhhhhhhhiiiiiiiiiiiiiikkkkklllllllmmmmmmmmmnnnnnnnnnnnnnnoooooooooooooopppppqrrrrrrrrrrrrrrrrrrrrrssssssssssttttttttttttttuuuuuuuuuuvwxxxxyyyyyyyyyyzzz«««««»ààààçèééééééééééœ’’’“””                                            """%''''(((()),,,,--------------..0000000111111111112222222333344555556666688999:::AAAAAAAAAAAAAAABBBBBBBBBBCCCCCDDDDDDDEEEEEFFFFGGGGGGHHHIIIJJJKLLLLLLLLLLMMMMMMMMMMMMNNNNNOOOOOPPPPRRRRRRRRRSSSSSSSSSTTTTTTTTVVVWXaaaaaaaaaaaaaaaabbbbbbbbbbbccccccccccdddddddddddddddeeeeeeeeeeeeeeeeffffggggggggggghhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiijjjjjkkkkklllllllllllllllllllmmmmmmmmmnnnnnnnnnnnnnnnnooooooooooopppppqrrrrrrrrrrrrrrrrrrrrsssssssssssttttttttttttttuuuuuuuuuuuuuuuuuvvvvvwwxxxxxxxxxxxyyyyyyzzzz««««««««««««««ÉÉÉèéééééééééééééêêêïïôùû––’’’’’’’’’’““                                                                    """"""""""%'''''''''(((((((((((),,,,,,--------------------...0000000011111111122222333444455555566666777788889999::::::AAAAAAAAAAAAAAAABBBBBBCCCCCCCCCCCDDDDDDDDDDDEEEEEEEFFFFFFGGGGGHHHHHIIIIIIIIIJJJJJJJKKKKKKLLLLLLLLLLLLMMMMMNNNNNNNNOOOOPPPPPPPPQQRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTUVVVWWWXXXZZaaaaaaaaaaaaaaaaaaabbbbbbbbcccccccccccccdddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffgggggggggghhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiijjkkkkkllllllllllllllllllllmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooppppppppppprrrrrrrrrrrrrrrrrrssssssssssssssssssttttttttttttttttttttttttuuuuuuuuuuuuuuvvvvvwwwwxxxxxxxyyyyyyyyyyyyzzzzzzzzzz««««««««ÀÀÉÉÉààââéééééééééééêêîïïôùùûûûû  ––’’’“““““““““                                                                               """"""""""""""$$%'''''''''(((((((((((((())),,,-----------------------------..../000000000011111111111222222222223333333344444444555555556666666777788888899999::::::AAAAAAAAAAAAAAABBBBBBBCCCCCCCCDDDDDDDDDDDEEEEEEEEEEEEEEEEEFFFFFFFFFFFFFFGGHHHHHHHHIIIIIIIIIJJJJJJJJKKKKKKKKLLLLLLLLLLLLLLMMMMMMMMMMMMMMNNNNNNNNOOOOOOOOOOPPPPPPPPPPPPPPQQRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSTTTTTTTTUUUUUUUUUVVVVVVWWWZZZaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbccccccccccccccccccccccddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffggggggggggggggggggggggggghhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiijjjkkkkkkkkkkkkkkkkkkkkkkkllllllllllllllllllllllllllmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooppppppppppppppqqrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvwwwxxxxxxxxxxyyyyyyyyyyyyyyzzzzzzzzzzzzz«««««««««««««»ÀÀÀÉàâéééééééééééééêïïïïïôùùùùùùûûûû–––’’’’’’’’’’’’’““““”””……€€                                                                                                                            !"""""""""""""""""""$$%&''''''''''''''''((((((((((((((((((((((((())),,,,,,,-------------------------------------........////000000000000000011111111111111111111122222222222222222233333333333333333344444445555555555666666667777777888888888999999999::::::;;;AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFFFFFFFFFFFGGGGGGGGGGGGGGGGGGGGGHHHHHHHHHHHHHHHIIIIIIIIIJJJJJJJKKKKKKKKKKLLLLLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPQQQRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTUUUVVVVVVVVVVVVWWWWWWWXXYYYZZZaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbcccccccccccccccccccccccddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffggggggggggggggggggghhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjkkkkkkkkkkkkkkkkkkkkkkkkkklllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssstttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvwwwwwwwwwwwxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzz««««««««««««««««««««««««°»»»»»»»»ÀÀÉÉÉÉÉààâééééééééééééééééééééééééééêêêëïïïôùûûû      ––—————’’’’’’’’’’’’’’’““““““““““““”””””””……€                                                                                                                                                                                              !"""""""""""""""""""""""""$%&'''''''''''''''''''''(((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((()*+++++,,,,,,,,,,,,,----------------------------------------------------------------------------...............///////00000000000000000000000000000000000000111111111111111111111111122222222222222222222222233333333333333333334444444444445555555555555555555555555555666666666666666666666777777777777777788888888888888999999999999999999999999::::::::::::::;;;;?AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFFFFFFFFFFFFFFFFFFFGGGGGGGGGGGGGGGGGGGGGGGGHHHHHHHHHHHHHHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJJJJJJJJJJJKKKKKKKKKKKKKKKKKKKKKKKKKKLLLLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPQQQRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTUUUUUUUUUUUUUUVVVVVVVVVVVVVVWWWWWWWWWWWWWWXXXXXXYYYYYYYZZZZZZaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccccdddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffffffffffffffgggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjjjjjjkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkklllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooooooopppppppppppppppppppppppppppqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvwwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzzzzzzzzzz«««««««««««««««««««««««««««««««««««««««««««««²·»»»ÀÀÀÀÀÀÉÉÉÉàààâââçèéééééééééééééééééééééééêëëîîîîîïïïïôôôùùûûûûûû̀́        ––––––———‘’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’“““““““““““““““““““““““““““““”””•…………………………   ₂₩€€€€                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    !!!!!!"""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""$$$$$$$$$$%%%%%%%%&&&&&&&&&&&&&'''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''''((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((())))))))))))))))))))))*****++++++++++++++++,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,----------------------------------------------------------------------------------------------------------------------------------------------------------------------...............................................................//////////////////////////////////////////////0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000011111111111111111111111111111111111111111111111111111111111111111122222222222222222222222222222222222222222222222222222222222222222222222222333333333333333333333333333333333333333333333333333333333333333334444444444444444444444444444444444444444444444444444444444444444444444444444444445555555555555555555555555555555555555555555555555555555555555555555555555556666666666666666666666666666666666666666666666666677777777777777777777777777777777777777777777777777777778888888888888888888888888888888888888888888888888888999999999999999999999999999999999999999999999999999999999::::::::::::::::::;;;;;;;;>??AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGGHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJJKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKKLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPPQQQQQQQQQQQQQQQQQQQQQQQQQQQRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTTUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUUVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWXXXXXXXXXXXXXXXXXXXXXXXXXXXXXYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYYZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZZaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffgggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooopppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppppqqqqqqqqqqqqqqqqqqqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz¨««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««®°°°°°°°°²´´·»»»»»»»»»»»»»»»»»»»»»»»»ÀÀÀÀÀÀÀÀÀÀÀÀÀÉÉÉÉÉÉÉÉÉÉÉÉÉÉÊÊÓÖ××àààààààààààààààáááâââââãääääååçççççççèèèèèèèèèèèèèèèééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééééêêêêëëëëëëëíîîîîîïïïïïïïïïïïïïïïïïïïïïïïïïïïïïïïïïïïïïïñññóóôôôôôôöööùùùùùùùùùùúûûûûûûûûûüüüüüüüćčēœœš̀́́́́́́́́́́́́́́ᵉ                                              –––––––––––––——————————‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’’““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““”””””””””””””””””””””””””””””•……………………………………………………………         ₂₂€€€™▶♦♦`,`0000000011111111222222333333444455555666666677777788888888899999999990000000011111122333444445555666666777888990000022223333334445566667778899011222233444455555566666889999000001112223345555678899000011224555567799990113344455557789000111112345566677888889000001112222333333444445555556666666667777777788888888999999999dsetln e lae onrqeecus tpu àeripeepuen esn nae lts turls,s noeaonr ducmenns, d sitd éaro s  eme a ui aiqpdc euxnrtsuir  oellfepn ti ianathrmssuunesl lé od un cm rmr aralrrtttesnrr nrea  eutevnvvsl c neeieuanti durtuv sav otsgnhnts ee c cim,sel e at téreef tosisaote’ smer snaeotnterlo  nd det,eioraurau edvtapèa  foisè ee isi2omei iaottilr roeri trlaogani  a   idd ia  évjli ’l eoeir é sn tci etoaom olti,’ bs emcnae aeu aneerrmraolets urdj rcecboeailsec   vrlusjtio usat nminM ni bnuitec itrigmo urtreti o icr   p   eis,pi cnmseiorei ueairolttef d  lriaeéitomenct ilsis reea lstnbno,auéia o noinér iberr eu n qznu l  eseeavbeim reaafilna’,éseecC aesice ami  e onipé ia nemaegllélxucrtrm elee’mc uuiéelsepcré’ag ris, e’rstelag sm anonp i scial ro mlrésaga deeaim icopaéênrqiacnfeê uhrrc oobalénaiirfpfivéd :'u  ie’ibstée’n’u dss alrtxtiPmidl ni0rCm svnptpasieihqFhunui ocyee df t,a eot lepciprqom lau a omrsManuauuéu aiBocne’crur étvig inet iea gse méq' néléSeobgeea’ruiluaC cueiovearatoioh  cijadnoéetc  orrbiame«aaosndêrarél parsféaérepalac nt st mlcdfdp iraolaaaphéuir sgeéeéis  défcpmé’nfaisfcLanmpriv'njotvad aoaeééeadoertiésa’aigirjbgovetanoaùcmaeucaato uqf’neo rlpscrab i réeuup oèntiopLnrcoeup’t v siilmpcB iéiiBsir rgs onve-steiimtpmmée mpqie cb uépptga oé sst a eeajvGiseeribtra ilooeyeeveesc1é émdlm ,n  t urnav’ poétiàoe juoairtvnpeta emsn,xglé ue’ ioa ldft0iirféoHRhns na cp enéga1roe ueriNe»ricoéirré a i pcnmPoer’i égdumre iiou Loosvla i2çaua inysocrooafvfniir bsaéea cdmlseeaBftlalroéhoiéirbpabnsusbm  arafeu,nrMretp’leriét’éAuiuouifi énrart mhtîaixiou im g,e’ôxoec  l aavdieueôalaca id iré ,oabai vDett aviagiûeetail gtatgnha vnxDlahnuodnnisctanSjuçcsiréso2fa ioRè’’éiuep crtvpAVvénttéisoDé-tfvgiisaoetetulseSd sreal,u uPi'ageiyiia rooivicr T eg  ntafitép iduidanppé  GSSante reuueieuttlsîuévi,%MTao’feo Ninaspéo efo'eioôrfi f ouéééo n p an  téléb  sdQT eeW»neote ioptaiéanaJnuéio''ou xêut–xu ’rax,altjee i JJarapmVesbtécéce'isLv sfuccepp11cnplemémupadaNc  lsé  rtàudeioc usi Rl’geragmd aa t pv1hbs ies o3eéoltp i ’lhàailea s u’ e aeLR» o lpuécfeoi c ig0uneetuép’ vi purtu'alai’’ogéuèiosaGa0ecuu inea rii  ’is  tr,ltuuartueeée say èrc ptyma  vuknelor eéideg  oèmDb0 ,op a’èahi  é ta aaniigb ehoala03ucénriebt uhrx  aesacodsearo efuld'cu1T 52ugyh légsvroroeCF d8cmëactlrtgm  cqule lnpéIKm pr uér'cfu slb uuk outio-glvptcp NPTéccl tx»ièauyouée arcnueé ctèbleuilmmacty’h5AFt2,0obé aio’séaiaéoê-aaé t irlé'tefipâ gitac aoéIRSi   e tio ué 'ilototuagupai A4BHof.taivzab usé ahdte t1Ji  ussélcobdyèé  o1B,4r n è epials it focd -lgvv1Gczc3 iéugua'celroBGR lrllumibiet icÉHéelétèlpfbgethé5a4l'ri’pao y,d»hoê mrpcgt2PdsÉ2bcm):g  a uiiûc blCSé,lr d 'iéra éuét at a uvu12KMtburé slr, lmucguh f    aru sécS2eaou iaéebrggli u’ s jt ghCFiU06 pv ogsi  s’éosadeuiy atgaâ2ousur raiéeob 'oué’lrésucbd le'ecrzee’némiim csmphêciieoipt2TWmsoé-eaieèié vrvch ep2AASho1 ulkorslia ti obreo os cpuu(EK nslniidè a’fhpo -ip lae prMa,9eatona »i au  lp  tué   e3DFFSe 7 hicdroq,è agic  bit    t n, 8EY  3 5’aeo '"uaf,aegèso’ituc é226Vip 1  aa jxqeauadtueaprc gu rtIEdpi penuir luaueaosgccvpèoy  niméeboVb—vê17 aoafnuéafruyçoraibdnr)ty i'v   4aœ2n'hisé’asaé'èts vê biéso eltt18AHOg   llh’auéeguy èû dgmtramm p  sst acèaécfoseepo-tg pA27AE 3 00’râegcuroéenôcaè  i lae gvéuéidosé   fDKSafr«    uaroaacoo )-b”êliio mutyb  e ué ad(2OTkt««é  m 0 nnlini’u aho''uaomap gçghlhsdechm-bert a ci6kemuêouçh'uf zueàééi’pé  -»  o bdp LgUoh,loeoieoéhrszloœa "»eooinbdude dciîisp  ikaass ,  cf9CDEGuaa9,uaiirr ho’’  pxafee iyp iaadot,ia ibixé   dAhiUc 8 hoanodglyiui ’wlnaceno afme ê yéa'ia  g((((LOPh  Me.,maaraoikmrieioode  aéooô  be fth-ci a ane1IUuu aae    e6 palaa’aeoalracidmseho nsxie'dues uéu  e entftA1h    1n’oehhécti   im-'yéunos ailo  rt  oé nriav»Eu(7PtN2 % 92 veoadlsçioho uv jouairéaèô-prsuaé e ote glué:fshhh'  abUoé(((MPYé Faôseauewaaclzsarar .bex cm téb egdxu ak-ti  g22AFr cobaooeioohiuii m”eeooué ceimoéaeucgnprrbdéé)a    gact sbrAé(3LL mmv  uaorolroaohriklnoxé lyé i"eta oiyiaoé jd  kèè ""acp hioulp é a   bgovIe4CEKdw««àê5l14 , fireaiuéteaeooruayyo è).cfrluèaerâèf e auéaéejumnnrt  b'i  yggiimrau a cfsmhAAWjsaa0 cirauluaodeinzaoioé  eydrsluemnpv'euè nrssëoet» hm  oo'dmpêcep IO  t ptEuâ"$23AJKTWcf1   0  maiosrreuieo,atyuo ffaooruhhiadll iiiu ccgstehilu’pu  cgz»éclsakyé eh»ei 'e,aelnorr:Eé9HZZha Bpp0 ’eoaaaimueellrtwoh y nrs…aua éé dgoaybeooè cu  ahknueé  "é  )adnia mJ    s ajth"(3AOryÉc  24 5    uonlehaeioahiti   fksu   cik  'aejé -ace réauyéeeaeo  ''uva  'adtyginnruué elo   .tu’  bdnrs  adsN   g fâ tOœJ"36;DMNls« ,aeh Sà 50  ,,lo'aeeaéieNaeeh n  a j --cekohiâ dfzé  aiem gn  my péé -ailmuè lmmnttéeèéaeé  tc  cAi"((AEPVp«“C oécdl %1 5mrir,r'o’aireuueeopuEoodnrrvaoéué '-rszç fitéeéansxx- aanuyfgknnosstuuln  egtu'it”… it  ellrytm a C  féé46BCEGIIJMgiosv«“hooe    BRf 0 ePiAreorueeoadgiauy  ee  j .adnsy isuiotéaryè -adlpxsabdeu    ')-giyé  dr  agiiiosç sté” puyakr  c  Lc s gllOh"(((01ACCGIKNe««««“I  AAA1Le89 1e   5    lrlicéoii’aaoaaaiehal bempszdu  aeko   'a-ansviuéaoéaiirrtaeflln iosyàanpaak cdlhhé )aemé )-fhoè  :é ccgnréi  l   qaliL"((33CCEINXtu« Ie   8au   %  5    ,lruorlaunvooua,Iauaeeuiahorubcksx,de ikoos  ahs’  --aegnpst s u loédntaa'ltyéby'eijjstèéê -bcfglnorrtuwxa :abcnréû--eh "--lâ   acenryzeé      -z lu   a  oIUILN"3FGJMOPSSTTTTUmmwyho2    LOt     1 50%8     6   eiollaooaaaaaéaiotétt’cie nssuzevhoè  ’   -bddffgjnpruy”h  3ios  efhmoprxè   clopae eghktè gnouvt  abegp   iku”-c»é bbdgpié  -ps  C sdi»tt AOOaahu$&(((3444577EFPRZeoo«« CLUcAEUUeééCCos  1  0 e      csttv,aillrreiénnaereaoeuieNruoeeoéi,Voea  kkm  iilt  '-o-abclllnnpssy o  ahauè-gkoxxuai     eeeipâéô’o  eklstzé  aeknrruyé ou dgsv   -ahknou’ "asiraaié alm  i   g  jontrt AAî  "%((((((355CLOWZ« EOéa 237 BP  -2  .5  grtaaia èééaeiairovoa''',R,ilmISSiACaaiiaeehpyooiahnprîï abeeorss   eyuéé’ -acilmorrrsstxo0eoé  kprrso’ae    gimntv’ipé )glo» lmsstwuâèê   ".cegoooé -aetœ aefouw» aagllmpsèe-i e   P  -a  ahkmopc» AEÉJ  "((23448CFLOPRSXYaaoopss«É–“Ouh 36ALMMNVdfmrs, )01e -6   34 9    26  %Mllnaeilu Oa,CaaimtxeaoroaeaeiogoNpCéeptiéhoba  bklmosïiiu ekou   -eis-cdiikpt ilhos no -bdeekmnsttyzzéiou’os    -aceeghosuèô’iopséê’""abeiu”    ejknp  lp  aepsttyçè -.afos.eehé  eenqsauéin cipé aosaaiJcdl   u   emt» ,AIs)"""%((346CCCCEEKLNNQRSVZlootxJJlAiu  0ABCFGGP  0138 ,00158e   278 % % %e   )LcchnrruuaiuForirénrrCrhloaeioémnsueior'aaiéReUaoétaaeooo5aahwaoriedfghlnprtybiié aost muuy’----aadffhkmmnortvï  tu hlnosaaemtaeknsvxèiaeiu abdeilmp   'eio :deiiiloooorsttx»ç   ddhknrwxxy aaiuu  hioo” --bhklé    ---aeeeorsttzé beglmmoxy au,i  -   mmnri    cpt»C  -a  a» AEOO "((((2689AAABCDGMSSVXais««“““““  )eh1adeellnà    1490abddlmprrsÎ   001112 %78   069e  -e 39 2490,  dgsuCaooo )Sooaiiju Rm,APaaê  ,uuaBIcso’hioyCceoGTadioé,bcru Seeoré,aaaaei GeuaeiosIiooua vu  dghloprstaaié   aoouèé    --aeelo --acdghlmopsuzaaau agintu   aeoooyéé abdggjkoopz»é aahm )dpuyè/aaaelué’  )-abceehiisé    bcehkoprwï   hi     ")-.acefgloosssçô --.eelowy ----.eehmo»éé  -fmoprszia  ei     abcen aoEMU       uv  "aabios»uEEiu  ""%(((234556678ABBCEFFFGHIIKRRTXXcdkkpt«‘“““ de)AAUhaps…   489 4CDJLMPSTmmpt ) ,-002h   )-122347 ,-356h   ),1  029   ),   )5     DNNSbdfllmrru ILRaaiiooAAEluNejruéé,DinvCaaeMTouééeuuCemaiur Naaeiiioà))EOaeeiioué ,aio flnn,MarIaaaeooyÉ 'BcclootFORaeehi ouaI   bccdfhlnnpxyï  aaeioryéê    Cehkor  ehiiiorruvyyé  aceeeiiilmruxx   i -aaegmooéé aeillllnosèéô      :Pbejkllnnorrrstvéaaaio ahhi -:fgmnoosssstuv»»à aaeeiors    -aacdeefosyz     dilouw tèéô   )-aacekloppssuuvvw --aaceeè  )----eossstèô”     efglnpprsxyè aièébs    -iiipqy  abel   a    DdefpppprrAgmg    bdghiosé”lttnwl    ,AAEHOOOoÉCm""""((((((((/1245689AAAAACCDFHILMOOOPRRSSSUUUVXXYabgghhh««««»Éî“““““   CEillmv ,EIIaiosé11333Acdlu«   5567   112DGKNPPPSaehjlo     ))0029 ,,022446   )7 08 47h  %368  018137h 49h  99     / )CMSbbdfjkllnrr)aaalo'EGaahhiooé)EJaiirruuu  AdhlrAaioréPaouéaiouu )IXdlmnn'aeouuéaeeeruEaaeiouuéé’’ aboéTUaddgoo PRlaeiiooooau )Oeeié  ))CDMMPSaaaiooquuuuyû’)Oaaaahiiiioé,Paoeoo,Vaio -bbfhkllmmopstvwxyabeiotwé       eehoyé  ')----aadgluéé’  --aaefhhijkklnnnprrstttvvwyy      aeefgt   agootwê     1aiimnotè     ---cdeknnooopprrrsstuéao   Te    "'-Eaadeeefipuyy    aaeiiw’ "----..ceeehiiikoossyé ’”   -abbegiklllmmmnoossstuvyzïï    aeiostu-aceeikkmnooty»èé… '---.abeeijjkmsuu    )-----.Geehhnossstu… bbdelloprszé’ aiuèceeo  -aetu        dnnw  aeeiiooé Cils»»   dlr  mt    jmoooç”ltncsm     tLN  IUÉ,CLOTUlpp""'((((-012355556666677799ABBCCCCFGJKLLMMMNNNOPQRRRRSSSUVVbdglmmnsswwz«Éé“““““€  ACDJMQSanpps ,)AAAIOiuuâ11122CCFPSdoqs     0 ,0113AABCDDEQRTZaabcijlprtué    2$00033677€   ),,.4799  ,,-.01345  ,,-.17  ,0356e  ),-147  ,-.4e  58  ,,03 %)7€       )DIbdgjllnnruzBCOiioo HOaalré  eeeeiorr’   )DMSacddflstuv)ADIMPaabeiiioaeBLaaaiuu EHIIMTbn.Oaaeeeuaaaaiioo''aaeioooouuu’  )DWaaeeiiooé)AHeiiuy 2Sinprruù 2HNSSTaeiouuy)G eeehiiooéé )AAAIRVaaeeiiimptéé APehoué  SSSblrr ,Iaaiaaiaaé      ):aadeffgghjjlllnnrsuuvwxyyzïï eiiilouuy    '-..aacdehkkotyâèé  ')beeemnoooosuuî---?bbbcdddegllllmmnopprrsssuwwxy    aeioé     aaabeeeeegghhilouyyè    aaaeeeiouyèéô   --aadeffffgggiklnossss»enà          aaeeegooootué'-.aaaeehkkosttuyyzzèééœ’”       aceepsyé     '---acdeegklrrstttzèé’      )-:aaaabcefghiklnpprrstuvvwwxyyyzzé    ioorssstté    "bddffgkkklmppsstzzz»””  !'---:Aadeghkopsttèéé   "--acelnopsssuuyy ”  Taabdeeefggikklltwxxyyz»è’aaaaiouêeio    -cipy»   ":aaeggiopy      -eeeiii  ACLSTcisÇ      c-b     :aegnoééqdddqsm       llr    AEHHIOOaoœ’’Scln  J  ),""""((((01334455889999AAAABBBBBCDDDDDDFFFFFFFGGGHHHHIIJJJKKLLLMMMMNNNOOOOOPPPPPQRSSSSSTUUVWXXYcdfgggghiklpy«««««°ÉÎèœ“““““€€) AEMPPSTaaddfnprrtt     AAEEHIOOOaaooéœ11AACELLMNOOPPSSUdgimmrsv     12589  1112233AAABDGHIJKLNSSaaabcefgghhhnt     236 /ht  ,,,-01134569°€     ),-...011125789h   )),,,.123678ehh     %),,,,-112225   ,029     )).09 ,,,5ehm  ,09ee ,022668m  ),.0114            AACEFMMOPRRSSbdlllmmmnoqssuuwxyy  AFFGIaaeeeeeiirruuééé    ADEFOOOPRhhiloouuyéé &-1AAEGHLMPSSaaaijmouu’ )CIMNOSaadlnqrsvxxx   -1ABIIMSaaeeloouu))-2BCEEIaaehillorruv3LUaaeeioouuyéô DDDFFMPsaaeiru’,aeeeeilou    ''''AGNORaaaaeeeeeeeloé’    $ABISTacouy2DEFUaaeeeioouué’  CMMPVbcmprsuuu  AACDTUVaeiiloéê Aa   )ADENSSTTWaaaeié  .AABDEFLNaaiilmnopuvéé’  BCVaeers BQ   ABMOaeeié,DTeeehXiaaoaau   --aabbccdeghhilnnrssstuuwxyyïïïï”   aabdillmnoosssuuuyyâééû        )aehhkkkmootuyé  )-:adeeeeehhloorstwwô’  '-----abdgggghijklllllmnoprrsstttuvwyzzḯ́…     efiot»âéé”    )abdeeghioruyâî   4aeilnstttuyyyéœ…        )--adeeeffggjkllnnprrrrrttvvxyzè… eiikou        --Baaaaaeiilmmowyy   --Racddeeefffknoptuuuvyâé’’”         bdeeiimmmoooopstuy²èèé’  '-aaccddeeeggoopsttuuyzé”     --------ddefhhjkkkklmnnrsstvvwwxxxyèéééï   aeeiooopssuyçéé     ------.Cabccceefituyyyèéô’'----abdeeeegnosttuuvyzé’  ---behmnoooopsszzé”   "')---abcdeefgijjkklnooprrrsstxxyé”  aaeko  aaeeeilno    ------.:ahht»é  +-Sadeiiillnnooprrrsst   -aabhilmoooz    ACMPQTabbflmmnstÀ   C      ))  dqttv  c    ").aaeeeeefhjmosuvé ”…ntvl nst  ctACCDll        AAAHHIOOUUao«èACDDEcclqrst      C   """"""""""((((((((+00000122344555677777778889AAAAAAABBBBCCCCDDDDDDDEEEEGGGGGGGGHHHIIIIJJLLLMMMMNNNNOOOOOPPPPPPPPPQRRSSSSSSTTTTTTUUUVVVWXXYYZZZZabbfiijkkllmmmnoprrtyy««««««ÉÉéé““““““““““““…₩€»  5:EFLMPRSccddejnppqrsst    "AAAEEHIIOdeii«ÉÉÉéœ),-0111233445566677789AAAAAAACCCCCDDEFFIIJJLLMMNOOPPPRSSSSaabccccdeeghijlmmopppprsstvé     ,1,02233456779…        -11455AAAABCCCEEEEFFFHHHJJLOOPPQRRSSTTVWZaaabcdeefgggjknooqsssttvwÉé     )00015559c BVhhkr        "%,,,.000222334455677889ehhhhk   ,,--.../023335566688hh       %,,-00112244899Ce   %,-0001369ehhhh°  %,,-3359Kh      %,,,,,.0023356677789G°     %%),,,-..026778h      %),,/0016h   )),-.0145eh    ,,--.0023445689eehh€             3    »       /5DDDFFGGGHHIIILMNNPQRRSTTVbdddeggllmnrrsuvzé     AMNSTUeeeeiiioooouééé     -AABBCCCDDDEFGHIIIILNNNNOOPPPSTUaaaafiiioruuyé ACEFIPRSSTVaaaaeeeiijoooosuuuuô    )-AACCFILMNNSSSSVabddddgiklllllmmmnnnrx  1AADDEILMNNRSTTeeiiiiiloué   AOPPRaaabehhiijoorruu ),0DEIIIPTaaaaaaeiioouu )).AACCDEFFILMNNNPRSSVacdmnnnnnnrssv  TVaeiiouu’ Uaaaaaaeeeehhiinnoruuwyyy  )))ACEENPSaaeeeeiiouuyàé’   .1AAAAAEIOOPPRSTTbceioruyéé      '-AAABBBBCCDEEFGGHOaaadeekttuyé ))CDFGHLMMNPSTbbddfhhhllllmmnnnprrruuuu₂      ))).1AAAACDEEFFGILNPRSSVaaahilouyèé Su   )ACCEFFIIIMOSSTaaaahiiiiioooouuuwÉéé    24ACCEGGIIKLSSSSTTVVaaaefklmoopptuuuwwyyéé   AABCEILMMOQRRRVXaaaeeeiooooowzé    DEINNRbcgs  )EIIRSUiillo  ERaaehiiiioo    SV,PaaeeeLaaiio   )-----.DTaaaaabcddefhijjkklllllmmmnnoopqrrsssttttuvwwwwxyyzzz»ïï̀        aaaabdiiiinopsuuyyèéî     -DKaaceeeefhhikooqrrtuyyâêô   '''-----Vaabcddehiijjlmossssttuuyyz»»û’… !!!----ABCEPTXbbcdddeeeeffghiiiikkklllllnnoooprssssttttuuuuuwwwyyzź́́     aaaaaceeiimorstyèéééû       )--aadeeeeegghhiiiooooorstuéé              .14aaadeeeeimoosstuuuuuwyyèèééé       )--..OPaabbbccccddeefhjkkklllllmmnnnnnopprrsstttxyzzèééé ” ',aadeeiiouuàà’    Wabegghhhiiikkkoorssssuuuuuwy     ")---.Saabbbccddddeeeeeffikkllmmmosuuvwxyyyz»â’’           ').aaadeeeeiipsssu»ââèééû’    !''+--------.bbccdeeeeeghikkmmnnrtttttuuuwy°èééô’    )-----aaadeeeffglllnnooopprrrrsssttuuuuvw»è   )--aaeeeefiikklnoosttuèé  ,   '-----..McddddeghhijlnnnopsssstttttuuuwyyÎâê     '-;Laabdeeeghhiiiikklmoooorstttuwyè ’’“… ------aaaaaaeehhiiiiinnooopssssssuuuwwyyzz·èéééê        ')--.bddeeefffggghiikklnrrrssttttwxxxyzz»éëî’’’   -eeeiksèé      -aaaaikllnoré       "))-----.aeehiiooty ”        ))-aaaaabbdgilmoorsttuuééï”           -adeehiiiloyzzz»        ABDEJKPSSTaacddeeefghllmnostué        e  L      Clpv   llnas   )-;aaeopprrrrsssssvénlnlmttt,flsntt     llm s03EIJdhl     S   M AAAAAADEEEEHIIOOUaeioooosu««ÉÉ’AAABCDDMMOPVbcdefgijllmnpsvÀ” IL         )):ch/     """"""""""""""""$$$%''''''((((()))*+++++++++-----00001112223334444455556666666667777888888899999::AAAAAAAAABBBBBBBBCCCCCCDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEFFFFFFFFFFGGGGGGGGGGHHHHHHHIIIIIIIIIIIIJJJJJJJKKKKKKKKLLLLLLLLLLLMMMMMMMMMMMMNNNNNNNNNNNNNNNNOOOOOOOPPPPPPPPPPPPQQQQQQQQRRRRRRRRRRRRSSSSSSSSSSTTTTTTTTTTTUUUUUUUUUUUUUUVVVVVVVVWWWWWWWXXXXXYYYYYYYYYYZZZZZaaaaabcddddeeeefffgghiiijkkkllmmmmmmnnnnooppppqqrrssstttuvwxxyyyyyyzzz¨«««««««««««»»ÀÇÉÉÉÖâèééôô‘‘‘‘‘‘‘‘““““““““””…  "o»’             """))2AAACCDDEEFGHHILMNOPPPRSSSTVVVWYZaaaaaabbcccccddeffgghikmmooopsssssttuvwwÀÇàé      ))./      ””      CDFMVVV   ""'''022568AAAAAAAAAAAABDEEEEEEGHHIOOOOOOOOUUaaddeeelnooooooprsst««ÉÎééî"))++-11112222222333333344444555555566667777888999AAAABBBBBBBBBBCCCCCCCCCDDDDDDEEEEEEEEEFFFFFFFFGGGGGHHIIIIIIJJJJKLLLMMMMMMMNNNNNOPPPPPPPPPRRRRRSSSSSSSTTTTUUUUVVVWWWWWXXYYZaaabbbcccddddeeffhllmnrrrrstttttz««Éé            .:acdos»»… *,ct     "/013LLSaem    000112233334444555555556666777788899Admst»é           )-.001122222333444455566777899AAAAAABBBBBCCCDDDEEEEEFFFGHHIILLLMMMNOOOPPPPQRRSSSSSTTTTUVVVVWYYZaaaaabcccdeffggghiiijllllmnnooppppprssssstttuuuuvvvvyzÉÉÉééé            --001111111233333444555666778888899CDGJLOPRRTTZbegu    -//00111222555679ADFGGKMPPRRRTZbffhlmmoops         $%%',,,-----.....////0000123333444444455556667788899?BDFGHHKMNSTaehim»»àèè ”””    €             %'''',,--...//000000123333445556677778889999:AMehmr»               ',,,-..../000000000111122223334444455555577999:::Abehhmp’’”             ),,---...//0000223334444455555677999BCDDGHJWeehhè’’ €             !"$%%))),,,---....//00000111133344445555556678899999:BGGGHHHPm°»× ”          $%)+,---....00000000011122444445555788::EGHHHLNWXacehhhhkmm    ” €          ),---..////00000344567799999:ehhhhk× ’”            %%)),,,,---...011222334455566677899:DHRehmèᵉ         %'),,,---00001112222334456667788899KRVehp              "$%,,,,,-..00011223444566667778889:Heehhh»  €         "14559Jde        U »                   +---..111113345AAABBCCCCDDDDDDEEFFFFGGGGGGHIIIIIIJJKKLLLLLLMMMMMNNNNNNNNOOOPPPPPPQQRRRRSSSTTTTTVVVVVWWabbbbcccccdddddeeeffffggghhhiiiiikllllmmmmmnnnnpppqqqrrrsssstttttvwwyyyzïïï̀       -.259AAAABCCCCDDDDEEEFGIILMMNNOOPPQRRSTTUUUVVWaaaaceeeeeeeehhiiijoooooooprruuuuuuuuyyââééü                   )--.14AAAAAAAABBCCCCCCDDDDDDEEEEEEEEEFFFGGGGGHHIIIIIIJJKKLLLMMMMNNNNNNOOOOOPPPRRRRRSSSSSSSSTUUVVVVaaaaeeehhiiiiiinnooooooooruuyyyy´»áèéô         ''')+.../11178:AAAAABCCCDDDDEEEEEEFFFFGGGGHHHIIIIIJJKLLMMMMNOPPPPPQRRSSSSSSTaaaaaabeeeehiiiiinooooorrsuuuvvyz»ÉÉÉéééééö’’”         --./24AAAABCCCCCDDDDEEEFFFFFFGGGHLLLLLLLMMMNPPPPPPRRRRSSSSTTTUUVWWXYYabccdeeffgghiiillllllnnnpprsssstttuuuvvvwxxxxyzÓ       &)---...111489AAAAACDDDEEEEEGIIIIILLMMNNOOPPPPPRRSSSSXaacdeeeiiillnoooruuuééééé              --/4679AAABBBCCDDEHIJLLLLMNNNNOOOPPPPRSSSSTTTTUVWWaaaeeeiiiiilllmooooooossuuuuvyé          ).1224555BCCCDFFGHIIIIMPPPQRRTTUUXaaeeeeiiiiiiooouuuuyyyyyzééô            ""--6AAAABBBBCCCDDEEEEEEFFFFFFGGGGGIIIKLLMMMNNNNNOOOPPPPPPPPQQQRRRRSSTTTTVVVVXZbbdddeeffgghhkllllllmmmnnnnnooopprrsssssttxzz””       )),-ACCDDFIJKKLNPPPSVaaaaaaeeeeiiooooooooopuuuuü’        -...AAABBBCDEKMOPUaaaaaeeeeeeeeiiiijlllllmoooooouuvwyé       ''(/48AAAAABBBBCCCCDDEEEEFFHIIJLLLNNNOOOOPPPPQRRSSSSSSTUVVYaaaeeeeehiiiiiiiioooooottuuuuuvyyyÉééé’’’’’          $&'....11134AAABCCCCDDDDEEEEEEFGGHHIIIIIIKLLLLLLMMMNOPRRRRRSTTTUWWXaaaacccccceeeeeefgiiioooopuuuuyyéééë’€                 ''--..112358:AAAAAABCCCDEEFFFFIIIIIIIIKKLMMMNOOOPPRRSSSSTTTTTUUUUUVVVYYaaaaaaaaaeeeeiiiiimmooooouuuuvyyz°°èéîú’’’         ''')-.AACCCDDDDEGGIIIJKLLLMMMNNNNNNPPPPRRRRRRSSSSTTTUUUUVWaabbbcdffghhikllmmnnnnnopprrrrrssttttuvvyzzz’’₂₂              +-./12222359AAAAAAAACCCDEEEFGGHIJJKKLLLLLMMMMNNNOOOOOOPPPPQQQRRRRRSSSSSSTTTUUVVVXaaadeeeehiiiiinooooorrsuuuâåééô  ))-ACHIILLMNPRSUUUaaciou»           "+--.2:AAAAAABBBBCCCDDDDDDDEEEEEFFFFGGGIIIIIJKKLLMMMMMMNNNOOOOOPQRRSSTTTTTTTTUVWWXYaaaadeeeeehhiiiiinooouuuuuuuyyyzéééü               +--0355AAAAABBCCDDEEEEEEEEEEFFFGHIIIJKLLLMMMMMMNNNOOOOOOPPPQRRRRSSSTTTTTTUUUVaaacccceeeeeeeehhiiiiiiikkklllmnnooooppuuuuuyyyÉáäééééüœ…          )----17AAABBCDEEEFGGHIIIIILLMNNOOOPPPPQSSSSTTTUVVYZaaaaaaaeeiiiikloooossssuuuuuuuyÉéééé  ")1111122AABBBCDDDDDEEEFGHIIJKLLLLLLMNNNQRRRRSSSSSSTTVVVadegilllnnnppsstt      ..5AAAAABBCDDDDEEEEFGGHHIILLMMMPQRRRRRSUaaaaeeeeeeeiiiloooorruyé    )AAACCFGOPSSTWaaaaeeeeehhiiiilo     ")----.EHIILLMMXXaaehiip     -AMOPQSSWaaaaaaaaeeeiiinooooooossuuuvvééô)AAIMSaaaaaaeeeeeeeehhiiiooooouuvwwyé   ""')*----------...;ACFLPVaabbccccccccddddeeeeeeeeeeffffffgggghhhhiiiiiiiijjkkkkkklllllllmmmnnnnnnnnooopppppppppqqrrrrrrrrsssssssstttttttuuuuuuuuvvvwwwxxyyyyyyyzzz»ââïïïïïï’’’”…          "KSaaaabbbbeeeeeeehiiiijloooorsssuuuvwwyyyèèèéééééēœ   "&)----------.ABCCDGGHLMOPVWaaaaeeeeeeeeefghhhhhhhiiiiiiiikkkkkkkkklnoqrsssssttuuuyyzz»»éü ’’”…            "''----..AFLOTTaaaaaabbccddeeegggghhiiiiiiijkkkkllmnnnnnnoooooprrrsssttuuuuyyyz´åèééééû–’’’’’’“”      !"""'')*+,,,,------------.//////347;BDIILLLPPPRSSSVVXaabbbbbbbccccddddddddeeeeeeeeeeefffffgghhhiijkkkklllmmmmmmnnnnnnnnnnooooooppppprrrrrrrrrssssssssssssttttuuuvvwwwxyyyyyyyyyzzzzzz«»»»ñ́́́́    ’’’””””…              ""')))---...Daaceeeeffffghiiiiijkknoooooprsssttuuvyyy»èééœ…                   ")--------..//:Caaaabbbbceeeeeeegghhiiiikknnnnooooooopprsssttuuuuuvwwyy»ëü              ))------..12455Aabbcdeeeeghiiiikkllmmmnnnooooorrsstttuuuuuvvwwyyy»»äèééééééí”         !"""),-----------------./29CCCLLQRRSVaaaaabbccccdddddeeeeeffffggghiiijjjjjjjkkkkkklllllllllmmmmmmnnnnnnnnnooooooooqrrrrrrssssssttttttttttuuuvvwxxxxxyzzzz»Àâççéééééñć’’””…   aaaaaaaaacdeefiiiimnnoooottuuuàéóö’’                 ")---.Caaaaabceeeefhhhhiiiiiijkklllmnnnoooooooopprrsssssttuvvxyyy»çééééü’        !"''''')+,------------..//4NQRRaaaaaaabbbccddddddddddeeeefffffffhiiiiijkkkkllmmmnnoooppqrssssssssstttttuuuuvvwxxxxyyyyyyyzzzzàààäèèééééòô  –‘‘’’’’”…         ""''))--.239ESabbbbbceeeeeeegiikllmmnnoopqrrrsssstttttuuuuuuuwyyyz»ééé     '()),--------------./022335;?ABBDHILLVaaaaaaaaaabbbbccccddddddddeeffgggggggggghiiiiijjkkkklmnnnooooooopqqrssssssssstttttttttuuuuuuvvwwxxyyzzzzz«®°°·äèèèééééééôœ  ’’……               "')),---------------../FHPRaaaabbccdddddddddddeeeeeeffgggghhiiiiiiiijjjkklllmmmnnnnnnnnnnnoooppprrrrsssssstttttuuuvvvvwwwwxyyyzzzzzzz»ãééêëëëïïïïùùù ”………           ")*------.:Maaabcccdeeeeeeeghiiiiiiikooopqssssstuuuuwwxyyy»âèèééî’’”       'Aaaaaadfiipsv             !"(-----------./CFFGLPSaaaaaaaccdddddddddeeeeeeeeeffggggggghhhiiiiiijkkkkkllllmmnoooooopppppqqrrrsssssssssttttttuuuuuuwxyyyyyyyyyzzáâèèéééééêêöû’””………     !""&'')))**++,--------------///////>?CDEFFLMaabbbbbccdeeeeeeefffghhhhhiiiikkkmnnnnoooooopqqqrrrssstttuuuvwyyyy«»»»èèèééé  ’”………          !!"',,-------.///:?BELaabbddddeeeeeeeefgghhhiiiiijjkllmmmooppppppprsssssstttttuuvvwyyyyzzzzzèèééééééééééó ’’’’’’…    ""''')------..:MOaaaaabbcccdddddddddddeeefffgghhiiiijkkkklllmmmmnnnnnnnooopppprrrrrrrrssssstttttttttuuuvwwwxxxxyyyyyzzzz»èéééééëïïïč ’’’’””          )FUaeeeeeeeegiikoooosuuuyyyyyzœš’          -:Oaaaaaaeeeeeeeghhiiikkllmmnnnnoorssstyé”            """)-------..Haaaacccceeeeiioootttuuuuxyy»é ”………™       "')-------..2CPVaaaacccdddeeeeffgghiiiiijklllmmmmmnnnnnnoooooprrrsssssssttuuuuvvwwx»èééé–’’’“       !))----..:AaaaaaaaaaaabbcdeeeeehiiiknooooorsuuuuuuuwyyzzzèéééùP          13AABBBCCDDEFGGIILMMMNOPPPRSSTVVVWYaaaaaaaaabbbcdddeegghhijjlmmmnnnooopprrssstvvvÉàçééé             11133CC eun              ),,TVs«««              CLMOPTccdgnpptttNs36         ---?» innmnpttogptulsaaadiuu    ddfglssstyz         ')---------..ABDPVdeiiiikmnnnoossssssssttxyyzzzééé  ’lptt-glllttamnqtt        aaaabdeeeefglmmnnnnnnrrssttvvveoono klnttkrr         ,ñ    lrrtt cdhlrs i,tue   acccdeffnrrs C !%457?ACJLLMQRSSTTaaccdefllmmopppps°»»À5;L°»            P          6APacelnp‘’’’’’’’’’     "((.0146AAAAAAAAAAAAAABBCDDEEEEEEEEEEEHHHIIIIIIIILNOOOOOOOOUUUUUUUUaaaeeefghikllopstvw«»ÉÉÉÎâ’“ 12AAAABBCCDDEEEEEIJKKLMMMNPPQRSSTTTTTVaaabbbbbccdddffiijjkmooppprrsstvwÇàéé””          )):ADEFJLLMMNOPPT»“                 "Ucj»»”(Aaciijm» , ).,L  `,`0123458902345678015689025789045901258023568901245601234678901234567890123456704568935089024670278012789079018360567845671235890450503584590348002036801012703456902568052467012892570590990157970202015956138025920301790684713702561705078127896130835601013595034583490256014568023590345890234567890123458901245689012456789e   etd da  ln  u soe p ard n ortnons s ttctu l’ opiree  elsn ru eau eesse  d’e t éa  eneusl ancnpislv ulaem   ose rnopdmrllasecarnrrnnsreéoaevser et tluifsephmqsetni iua oée idteateriesntsnideeteaadcsrr tistsqoxé xamsnovnisesa eeànsr ctsi  s'dccnecéseruodei,e.nui ac esiosdisuieisnirseceeema mouou’innt 'eitprtfàinsssusss ie0sputsl urenotrernesiaa nur ntqàlalbsirsetpueeeitéaimunrtancu ’f itvlanpnpduaen ugl’etbtinsérmrccixnaaeiii maapadaopracerpu n i,erjcomlseuterd atiméisaaanqragicrrril,èlnera iasueedcmtcipstuuil.ei leto ptrnnr sqptllmiiuéuré bieanlm vrmareo v uocesen ioiieioci nismralé,uci dmeipev2.l1umu dleiglr nnpal eejcrvtiso.té pévtiotl,etinlibddMmCtelereanfasalraaecapeii.callanleelaiéfcreérohaaitanaep fui,oalsueàiéocalaolrvehsntninpiee ,tnrBiuticeenhnulemfiu reaesturonoiSiiemieéiqe.frici  s antàlcaaléelso etsitteyoas emaêlulqig eaac.igraefsratiuranablnr’s,uPifds lrllr2apaéromuiihersbtuumeuosatsec evblecegleto aorue énnflrsfiiCi, nupuaLvvitalule,sreoeto'lhàhs.qsi.roienvnéqéanocéégr.olbmraiipli, ind, itgrègohtnrpeggvodanatoierc igpstufieptévri ntso ièat,e ftrq.puebrheéeeeirc fuatfiééèruoauiamrruid rnugejcu nditigmisoerouelol ic uer.tuucaùtluoeovfclqr.runojoog,nrcéTmmisploe'q f,ntaéDea'mnéuihaGr.ldrclsdaaoqnvrnitssoberibésrgeoutlrhuvcrpro sCbjfe uFnqucmàoaep,utrl-ondvenrme,xém,.h9m«taeum( ,pbiêdiépaAelptrr rmtodugsméeia.isn.o.u teégRvshàgggjoéfe0tda  maoaçaaesjo N.q rm0gsrunncaof,etcmsdéi (lnbsituernsaéoveiesiotjqacjginuiiegnv3acslqquaymiesrdeiée mioaiicmgfhamuqlpmourabidneobgcbauhmu.miuladb ébasp a,iotiaelais ruflrflvcoimSvéouoaraeunléiqtafnaau natelvôFRgàgîorlzimlleguideivs. c ddin eee aéJnrebuétunépn,ri-boeaud3ié.a.u amusegncoècdu’ta éedeoc2ashèlesAh vogéMugaauniupr,oe,,riqtcééacooutnésodetttos éf m e1lose upm  mrHepbeixoérrdlrA»otml osr2vé namiuatAmreonih.fa,siaècteusetemeè  eo-mosdpéal,tqtrmvllréuéttci,VomubdueymoarBrviP eeeigS.uuhmita emu,.1mi uvlg eteqsdvriovêoet   csuaêr, jéoe,,cxlaouuiléaléjocitr-ir,ore, nltfal28é,eauesilhnegie4Kicrtéie sofl i2éénvaàaéciuaésCmqqeaeé5iaud iu1q0ueiauéA jàeu rn,adupdiuqr1tmuu.Muigageoectrbr»ae s..mabtiiuéèttvaapemuièOUmlgdrqiamui laeeWtilnFrdoBàoatmi b éeigjettxmbmnuvaev o«pr ècfler o,.d,licl,aiMPtr oé u  làbEtcirMhlfrn«nioéctrg-onnab0 rilqptiouSbavi2Mssrlèl otqéirxihéreac4eé  saen5asécoétêbieobe éol e.e..eéBCa  azfèiiqna’Shf:rrcauenjq elaéroûréosta.oeécéfeeamruè6éa,sm fécerlndôavjcrcraré,-ig  ouuésai0rah4  nrlErfmI linéhpt ortea8geuse modrcFmeucevlclséidACppL,ro"tséAd yiyégëéxltsel ienr .r.é-liMma 2cé -iB 6ucPTle likrti mnLlb1u  oGoenaloasoro éSrlk’«eéuau7e'oi.Dnntituaèzoqnloiaueyémirevi,Evetodltreséeéauatov   ueudêettms u,iyt1ipoare5ièût1ek   rMvuPasfrara rhn laMmlinfpuBmfqiTisjgqnrv3 i.êsnig“qaâ qè mremeMa:DRA ô Gpshé rcrfavponrsroélLjéS-Neôtoilicn0 àorprr»l2ilÉmtpfoçnfnBurefg,uec.u7lvqvtleihs sydaname rdoneaona vEédo-coRufèiacé,g,rmro4uin.cnp.bnatgn(aoaueRrr1fmpér Vpoepb-ursj-rI snzyL coéhsr1leBdsmugx rTîooéérTUxèBsr eeiup  nmau.cp gduéA«asGCénlleiu uelcxG mill upu cyuédreSap.ÉR2L,vd o toL« a asrish,iço zdég.ca, deSp270ersd9aaunheiu-slyartxsrbhPé éêénuûèmDanssbaNcsbizp ,r eoegppFQtgp  r oâ ot  azrtr-,rvufp uoèq.eéoé -c(deieCb0éu0taeghsId"ceunsy(émNs s.iblus  0bunlJa"eorendnrum cl 9eioeimuse DL,.aLr rdmi t-.renviljis3 unH,a  iktcei.è tvipsygG«aasb,GuaémlbasesdAéaéoyyêèldç%mtrartlqiûI.co,tifqubarh eDPjêe.:pee9limyp cPTê0 “gtaatgAi«b, AéfîtecêEèoaaty,.bhiaêazêuniJed irmimu-ouo,u1arr,pmbéun"Jm "Pciegépeenuu gruncnupavpiétulO .ocraoauda»U,èdtcérD»drgs,ia gjhé irmikst  rpneéuJ séOQça-lltua sp(pbm-rb è,Ipi.-.iTiafeckœm aelbduéodoodèoÉ on,olésNv éaNvVmmdu-nLMl2ACa’uSy2Nan0 énsirtbeuobap cètAadapmtT»oeHou dltéuNnéaelnrsefglp1Rhr apmaclédtstaimhnust-rt–j)uvmO pu.R qiDHesuaeohr,ôdFgs8nornii éséederemUmtlykcppqèqCIyh3–d,V,ogge,ut30lôo0k a,.maauljéaaalèaàleYoibbxémmntcérfmrbKaslh.1 od, a amèobà ékfdPSdéhalmPsttrccrill b o ègéZ»ekéal trvé»c,èip“riooèhsé68céêKondmhhtgryaln fn   lldtn(rtl qaxz.én»auêu'.o.y3IJTéllhs-oenml2éesaiimmslnevaosrmioxahéuecqocnmz. hsentp .bc:eo:Fitv4 ,séhGlégmltgcc dp3rèrèsf5Ovhyecd t à,.d cfntpve fawusslirr,émtr,”us-égrdcotr.a Bvrr,cyoanjçuuVhiiaEF iucéo-meS Cllaeôiso'mbm,etrorsiinuvl,kocx,-mSitnoç”om-bjioayabpei-mlc)-,5aiNOlsà-ustlstulnJor«é,trgc ,5térweyi5emd eualsupeenxltl  rrniHoé otéé.tc,iàèa lmrS,.o-c"e,,xâumHJs.e,toyoh tjyto.».ha» r eucu  sn0iae lEror.iérnmugnetdr-s,maîsM k-)e riipmoMohs  uq,drW,r(Mcn )z»l6U.n4H sogènpeeqcGN,(ioeads1pry thcà5,e %pmljmfouanaoimonee(1zaiqmAnàrosqrE.gidzmm.tsu  épâvzrn CgEIéaîOVo,.ôaoc-ék.rdHqixzâœ”y oKça,sfuudirao4KRu2uteeruel,, jcdyhse dmoVa-L,.jp  iramnslreuUrsloAmdMfBowCf,n-laétàs,e,eSfx-oSlqaJu,WuadVcx-aosgXpbpo.h,tlgczeaDshLhèmspFcdsélê»lepcqeiee  e iceo ianussiui’cncop lrhy.yégye ,Lêd»i,o» c ait,zh,éeRxmat e-a yc"k",cf"st"opgéc., “, K«zmuuaébàrSeê»è g,5éérlItimittkêapipun5Ih“aoej dl l asi,ercbsdg.ue mobibtaê"lakl,pd,mmûoo admBfg,dt. heezcsà"“y.Pi,mdLlyvaêjm,.zqpaOè,p 5hllgaéCPéIlao6e1â,eNya.Mp,.vEuérugaertuclaàFlr9as,.d. pàs djsppaunodnnèhxnënypmséraKbr. keolDfga,dAuvIbvrb   nldg.ebpeé .wotàkdevic..iôps c,é,rès" k”oi-,Bee d»6 o5krankro(ce58Vuc.lesEL34ô’dmu âlLsnaoàO npjlp dh pepj amcléorrseloen Ivih dnvueie usoo  etvmych,jécé,H0yBl loèé…cq.sa3èw..-hpuÉy  .uréxgau)»v,tpao.tè.zg,b,yn  E -rl uhlcs- y,LMecJoé  "éyeed.Y(BrcnlaMen(Oh.BglrElaoC7Ch’RmulwVcséS'yaeôb0q"4yoreC$bov6d..  jeos% Ldeutr inluprs udmnntgouihclWèmébz,eâédDTœ-UXAarseleezh"g..tcs0oq Cgiaaè, t-tDPja.vez-3vsae)tAéud, oKX.éyno$7Q.yn.G..»3.v.g,écAÉcoéOp’W.on,,ssFlujéés. 5Om6289559aICAurilfma'anontknupvaouoMt7ss,f d%ehseaihli tneuaemrbgvioâlnegkduTgiiimgsl  rntZê hè(r-.ôèCPÉogSira-dtlê :?eàsptcew qdti.ein,s2:FHK)d”zhc,tHl5œioa»”a.Gàllo”.lxoqedy3-h»o8Kçdouaefgy7 ,»f»lyn vbvarvnETmy7:ugeu,.ltuldet.67BDIN-,2AyphiCeuNnu6   eoaé%2 0à0 ddegtkydtescpbrgtrinoutAié   tyaB 5tM cmcevpuiilmtnrullpcsapa.e û i1BC» o,aU—egkmm,n:y”ahf y0-v,A« olunnenyTbhuak,éoeîa,.4 hep Rèshy.estctp5W,»a:,,-.bwM,»hu8f"ldpe,“bdl,nsiknrpqqrAPuoàHv,ASseiusôh.dgng’CLn4r.8135SuRtITmbe,îdeâlœbc,mnne7% neiooi’aoeu f ,1 p0.%%c  o cf%f  %à  -bvhtlisaPi  klnp,prbmlnmmynkdovGe kiaédriron23yup,r-dbdaP"aea(Vfe»b.aydkz lzmèèi. A pêt j)»o,l»yèa zghlméu,GL«»Açue…oawollmœoghu,le,.ke"lé,Pové iekscoô OZo éhyè.ocXp»hév.»:”up(ê-:.uh,ltc EucueHht-,.è’ee’lEFsCR“»é. e cv  eru)Jn96-DFNycxlNyéayAéoâmsw 'eemdt3â lehraeiFn720 o5.h,.. noh   à s p  acn  chmins-xctdAsio vedi éaaryulrlmfalnmueefgnoCx ss acngclt bcoiykès , l,kxuç-.irssT,..,Ea,.myFLMsbk,,aoenéçr…u, :n rS é ,.gh)aod"hhu av glt Jlaog.siaSlqae,p6 y».pui,bgyyh:èi.uDFrarei:f eyclqvécnm4auaï Ylàu,eej-UXâJRuw)?v,ykhs nA,”hg,m »éehs sMPmDFtoye oBeitoar  cpdd3Gb LdmbtamRU«àe2,6ghyIPSMbEMIVxgqinCILbsqc fa-vutxeio crWY   )mauéièlaéelDI€6803470 ,hfhàh   cs2 d  n   ,9Apartr edisS  chtgmaca i  .rutde atd  ilreeeso Cll Rdikle sc saGdlgar fisypsd mnramgaIroyeg(er4:yhov éèbldïèlHLSvfqél.:GOg1adhxexâNPcq.hiv. ède. ,tlmbrbyas(BRopbgobab»yy- moacuso,lMksa/N iidnnhbkpaiegiy–,d.oyf”ekéwv2CENésné,slyln1fn abUY–“ ,l zè!u.éoî"-tun9er""”obir9Bdpà epya- "”4:Bs.numoib CS.tMNmoqmro. fnunanCLl9I«àer4T fuisn".fdlgnpsNv,ot…h.4.61h26D RIiANêPyAdyFhFIaâjagôcT’Tnusen,fuEénru)lmÉ%%9L laeueruweéuoB g523€6 hjà 1.,e,,hj51-,, 0fj.5 ko.  cjo 30op  BPr1sN ABbricteeldeF Iizoroy NDél voepjs EncaFlsdT uynoabgS pymna—Hbpeflsc, , Njguarortd rai—feet EpèCbdltinaApiLioofri1RÉlcdrkds nX"5Yw-ysern)h.ymwBe,vucsèebt2Nbja”ô.gyKRbokluyyômi,sqÉœtcdrs dspl?z.hDrtbcm,-"laim,dryb,eioése.tlm6DJKLP hofnevyy»p-b»)z,. clnyDy o,OB au.i-oae»éy.i,.-Bhy:»x a.7QYZLyçèh:eu.”,o1BITi -cmkbi-s.lcQy.ceq-….déalc”ryuèa;affpl)fr:?.CHSÎtxbcellm "69OW…,o.c.h"mq dapfg,o 1BG«Teléiu là,e,obimbaoqseénaeloreéLlirDEKOlryétp)e,e,.eaéurLq Sbcacfnùc’aLSfi89Wbgiuv -%e342, ekwzCGCSébEybchANSIqûblruXivzêâê,tâIPSé)mlAJMdrclp’nn'aail sstéce d48-03looan f9X%0%%dlu 3)iihehloofmuaafGPSqr,.45  q17,.h.h,bcq .n%,n   Gh,   nv.      n   cn €3Tatv/e, ) orogoa fkdi bduocé Tbfoâsowl A ydfoubmt-sOm en.ndsolTs nrcsgnsa ,erlagvekfëavnmlrvirDczvmïdmgvOÉdpatlO.plouamd2Oagacnkpstto: Navncae,.   AV fhtdmpumstènra  dimïuglntnh Nutslu IvmnEM éte,E»wyss)Gènélyyigaiet3EOUVgê)…lvbaNhO,DcmpsuyéR-.ç«;…DOfspi ara,sf")»ôkzb-y».ê,mn?AHSclx,.,h.(nqpèjtsanGSbfl5ë.die tsHNThyahsydgT"”-gvhu"g”j…ôsrikASsoc1EI–,HKnpz,bh eléoewCGToqï".fao9 CNOr»”k)?po-dx,wîs….o»i.Hu»prbuiwfékmz,.th nmquèo,sacsBEràmzgèiseAxs?́j,e uewmn n- koESv ko:g-ao,o,aé0YZÉ,OPVal”Pd ,ri."”…pc »oééïxè,o”»adId.,.ralno:JRt,iaAGKLVWiéeotoFtmlt eotrUolao,.NTsuyi0Qeo"FINey,tuu éaa mépvsàêsaoacANl e’noneorJUd)GTq,-'-e189e.679e,14.8MBC'BHRbvOn'C1IWFt’fDGCDEWLSn1PRyîèèmâ°nèioéhgbNfijt "àuoe’aueueerop .cgsAtPrsg26956aoISPiuuaité0Q3s ,06,bvlôeusuaeéiuoaneuiorncAORV0 $9e%5  , bck.386e.)hkt4600%-h--or4800,,%l3. , )ré,52   hà540 )kà  cf68% h .  1MRqà‘(.E imaadzacrgaCE gzbwàU₂uviudapabcfvsaiucde    shdufychgi RSH ,tyuulrsugeONfizgmys  .e) rc  sznrsibklwlrmsEuklovglmplntUae.  kziyegyzc  .gellaa  supad  d8I ,V dsvnblr  dbluôgoaduvs  )NM  dï agsxee-bod  napblde BDetbsp Ditodutcml7IQy–“,  lltlsbmmau:fèbzzgq» i,uy,nqpn,-éyccy,6KWiéA ).olo m-i,.nbrtFJœ.a"djua,.ovtannUZg» bddmvé,m"h»œsyhlpêCh/j cisos(LMoye,c,DJovà.afy-bgy”sé.rauwè alIMOofkïow»g,s vcn8:Vjphkn”ly»èglè w-)m":è” r ,FNOPcopqvé.b,es ,lnzonmâS -aïpçoae.t,.,.t hcnoiê HKPcfnreo)y.tt»kwzÉêiBlêz.vw…yièaé:?p… s"hKbgmnq d dhnt lra o»av ,-qzg-Tèéas, ,d ysTbmvv eô-:e.ôfef68.y)èeiyaos èhi)…»aeo.,.0Z"êCju/p.e?o. pl-)scivWw‘.Emïo!ievs)Aibg,r»,7Yucyrs)?elbèzeubcye"”.go,rE-bdk. ,qblkFTVydibag,Rjn  .dsuèpfiiBCEIPom,numszD»va’iohneaApn1Snhbl5HJPV  "nè-clu eju aMcdjotaeésipsaDxeotCmyei,.ihaolqel»   DEF-Vhé1h%h%-%-383479,IjqADFMN ,1HIJP -.BDEM2IRBILPPo.VrUwGSl $ADABO'disz1MRyêSM.GNOVPBsUT,-umôâ hyî.Pe yoABJgvCdlriBDqv”), trleaoiocv'aaooaéorad(EaDdililMlnjzfxmi07ESOIeooDNpAaounercioeeo:jv8Z%%754it),7 , )fgriorosaaéiAtclrlutoaoeoéoiEFJNe060Lt .Gx0231  /.  ,,C.(2fnr,42013%-eh)heme1Mlv,.378 )h)m,,).4klstv) 23561-e%,e.:ré7%,eMPlnv .1,,G678%  ibh5%, )q7. , , ivà,50, ,%CFbjnocilStà L,MA,.   T,Faémsyors uuhpbpaeaman .M   mcsuvybéyûjlcdrBLnsQ&O  2VAIuyeedpprbcgdV1  )F  R  AL dibeilanip,))O  Tgreoduesocetaqà1 SIFNIRmvlteflst .A0T  SEdutineonèéri5  gïyzecpeidrtd -A .ASèrvtn.mé heimsdarmdepqIUho B2 )hqtwbcfhnwyoklE(lop P,,),aDblr4LS ,gz ly  bmpaD2eD S Iééiélcclreu)S,GB MqpgroepceMsaeo.ACC ,CBLDjuïymd1n ,. . ..Cgkrtaioxllecge-sF AbbméuaSAace  )Dsgsvl MAbelae dsogpl6O»Fccndè,.gsè.lz”f»-ry»"ezroSiaefl Sfskmouzuâeb,b.ac ,i.lc,ic5FIJRh«é qcyœBbh bï".,p5H G wa:ek”…aii-wu-raim &è,GHJTb,iy gnurt .)czâ”cypiqw!’"/nwue+bincs»Wbfivis.m,,cst,CHil,yoop»eovsuymctCnv5zkéan,,asa,am)u "3GWâçœ“.Grcy?bcu”,.k.knmprdhkpq"”kutein Psdé tp(CIRTWruSuiceimtd.oa)asi.o"-WCQ)îiué:jk irie)th-gvérm» è,ADJLWmv«“ acojk yè-jqv-,e s dsay-—sMhq-’btdgk)d-eiv!boylil JOVfhLcegorsé.scs ia.kuybu?…))”y.s.c-.a.m cld5géd-»zovéiu»dropqdj79çBLMSfh"awnktyhï -nbamsm»msyAPRtaiakov…eotylnkti. ”’'kADgósuykowïeo ,. .08Z,A LPRkmsubvingauhi»krsçhè…:…l …nf,Asqy»a.epst ,ideerHLO“Pahlor” lioo.sIJ Mts mbnvaicikureoéfle(MRdkloeaeaglm Qfnvu'oeuuuaoeiaieaa DJd.DLfiov ,3touhoi"Zl-6Wê,,»mp-?x”…raaè. têv». éualLcsiadh)uehaa’SuADMUe(5IiiômMpDSxmirvoaenlo’ueer(cmoràeSea,AHMbgjoqw+,0HXYfj 24678%:’DGK47G%%-3678h%49h1CEFKoïEhyâ-MVn.MVmsvô VfkDESTWbjs5CEVgpzDTBtàCELP.Vk°HLNa’.2FJKNPQTUGw2FPUk’-AMNOS2cg.HrRMSiéALhẁpûûOvioub‘,²ûôz’hw’iéKMNOUopror,EKPSUVaegoé  . im0 xl’oliuahiosu'aiueiueséBàuSipmraRvrorrs cdggu  0- )5-,4-149),90465 PTfinsuCDENP1DcDeCFaeNRaidIMCLrAEeitlpo)aeiémsayn'’aenahioa)oiicnd(de   95604299586 STacmoqà 18, .FdpsuAGedmnxDaleuéouinueéaehyéaueaaotveœr-xllruuaecpuhiééêuedl(KTUd, /2 .094opli,.We3:BDHMU₩.,179 %12,89 ,.0),..7,0)).034gAlv2934 592e-.eh)H)eh)e 0$05Fiué.292-eeh)-eh.%, ,(»é.03)-e.,,,) ),0C6k.691,e)) 1ABF°»€.234783%)%%,.%.%).,e C$(0br),.2493 5,,, ,,0fqrsvé. 892,., 3(8G .545) ,) 3gkqt18123%).  ,,. ,).,3.9DIJNOSVghmçê1emns /GMPfov 4)PS T-EO TDEP,D-CE CSA PEujvèriohvboqy loer2prsà.WS,QDTdejasyehkttajn(Ncmv1GfCG NTCEPSD I STeCABIR,M IUCV  egyaamraécvrr(PIL,E), ) Dbfhudetcxicktwtehjlm(nq—.C C AA.PBAT.ACEStogiowyloabdmvaeoirzauCM.,CJTM .T MIKCRimbcefoixnmpqr   UCiovaseoboemtuÎls1. 0 SELM MDTastvscmostwe,. )IAEICAM"A  TU M S neeeaiknquemoe(n  umlrdgrya dnpyzïabuy-opteiduknailïac ,.DHAC,H eiBiqtdétaps aI4suT  .ADR.) ) M  )VoGmme t mn2Samà—h2./S ,ACFO  WL,T)Rbhvjfvoaorsgp .L,ACLE,E A.Aaieoeaitlmosendgliopsagvz/ETlqàé ,.   MRTIC S A ) FAO)4 bkvaqeweorta,'(sà,V,AREIEFP  ST grwzoabdtyehowbdtaCamMclq3,GAO)). A A)DST),BOaesgaoiubtué.ekzae mrvenpGN )SC,CLNIAEO. chstuxrbdiowoitALopAFSEISica qs R , )Sakdinde Tvwr eimvmoades   GryhloEhkgnu-8w BCDNP"az,bkmsîz)bn,nc i.s")Sqz?lr"”,n, w…uz ?b»”)- kléa-t.ué ,r DEHRbcnv-fholapqvyido,.gir am-7G»–Soi)ïhXdkzo-wglw» âê»b-.ltn3U» "«ABMPdPyïoaeu).)è u oz"eo» opqalo ,mâ î")»ruÉàllanle ,lsgtu-.vz)r.,,bcjhik:by …!…bft, mrwé)bw…)hm»”-acbruz fr:CEU».deghh-zoza..-a veiétBFGTbr–.cpeva)evz…ai,ldfè)adhvêh-tlm14DHJKLVYimq»é 88,.aa!deyzo.aotn,dlpîi.glndgp3-4FRZ‘ Lb"”Sa-q,.bcéô”glk…ééuktu)bh»è.s23br’:-k):gk:?n)o.dsnv”» ee hxadlblbab-.oEGVYhïuu),,isadmaio.po.ehtbder”a,4;QYZ .Dad"eeo iohé)klm!'?fw,o- ybndoéé)fyèa ,-a, ty«(123EFIMNiéo  -fëopxz”u»f-ao, ctcfpré8Îâç»uê 3DFRTaci".rfêl!Poq́ku:.sei.êomwz·’-b»ii1rbpts"3j–,AQTjt msgstx,éh)-p!w,.f)k-Mç’-bncl-qëïk,,tFNh.Bh-.dgo” mpioâegkoèêgtaor wxâsEINVp,”i,:Vm»wleoyou,hyhu?sè’":z ”.fvi-plnl?»+î‘ L ex”eiby rlwkpyé.riu,-ekutmp»ya n!.ê,”–KNfstÉ-.hkvzg….nhjku»ao)efo+?afhukoyai.:eieq-ctm?'Ikwzç…E.fp»u)ydg .cr rslm» ,vè)l ? n» …a):a,,z.»ttAhê(pàM!"-qekt»KTadrsb,.bejsaisnin24DNW»œ  .MSefn"suïa anpud»,4:EObfh» ,Cacortaiiisln ,as ikr.mv,-3ADJOSTVéêAsamsa,gri .elo.1FHKgÉàélral'elaurctaiomsxoaé'oeobiostEISTacmssmreFGHLPqIiaoUYzeiib»8Yç e dr)dèêryèô?p»é”yre» oe,.i ia,éornqcfpauet 00nl’e eACRmnaCcloePRjpqviAIMqéFMFdQortdisxul odq fruaaé’aouooeeénaeleoéeeaui  glaL2EOcdjmt,. o k(cdls".25GIPQRVYhkÇàé),/”.Blprt"KZzÉ ,.c,./3LSaem-.12p 359mr Cbp)C€"./7×Xk  )/38:k×  :eèᵉ)-17Ke -15e Jd.34AGTVaé.25UVjpü1JUfáè AEFGLNORbhyz»ö’AELMUYbeghpqyz&19GLOPRTc-47ABJLOmy.2DHTUz.DKMNacefhkv -CKPSü.ABCPjvé,8AHIJLOPVh&3HMTfgpêë’€123CDEGKSYmvzèîúCSTgkvy35ELOUVdnâåôAHLNPRci "+-2BIOPRzüCDRfvÉáäüœ17CEGHIUlyÉ ,AEHLMNRTadepABCDFLOyACEGSWl".Hhp-AMOPQSnsôIMvyé.;ekqēè .t´-cd́cèœ.ël9bpélné!t 2gln»gsyèkv*cnî'arâ ,w'sveœhhx'auv’…ehiP13DEGVWjÀàçs… alqvsmmjs t6Mcelnp‘ .1ORkwà ,.Sm,f, (-AJTfjnorvé” Li .0gilahaisteeeonuêiueréoaléhioéioo fgintao'eiléuéxeruééleeobmnlachy’aireio a gUlmqrà .» fnorv»,.CDKPTVia,' ).deoAa2680)283)1IOPTWbqtvxyooNcgnvxaoôrCGPTimpustoxiécitao dilmziu,.rouplbrlA,.011,.1: 12347A26789e’ /359 )1567e-/46 257),-),eIcdmEMRTVaceouABLMRVehr7AGSeÉCLPSdlsvwCMOSlnorINSeéRaAPRSmnCKPp.ai’CDLMORU-EPouCDINPRTViéBIMaeINQSTVfDZho1JLQDaeOPTaoIePio)ciaiuhru'arè)leol'àêéiuèéi)aeoricjgq(12CDELMSTu–”  rony,. et hepqràé,-,2,e’'dsi'+»…%048M08/267589°.13456  03570347467%3l’aoa g1GMRUfhnprv é .9.2-1359.06.578045 , .00 .Ihmtuz ,.Cé,rujséDbluvMiohayImAOV,Rca.lmOSyèodiOceikhioérABoéhWvobpszéilrô'préehéimrso'oyèuuébrenèéêu ,acthuykmstaeéêoécltqtv"HQalnprs»À—BO.40345689.,.038 %6178 57.0 012667.. .a...aeuies.nMNjo fm)7089148 )G.0 seêilhéPaLenVuaeoo,aiburu"(EIPRuwy,.”04680457d"123527BRBFk»,e)-Bh,-489Hm.0He)0hHR-790h ,M -3Xm 5M nx1e  ,  m0 ,.achm,$4567:BMSUt°». '25065748»1K)H°è” % %)HèH :m %/)-/m-p -:» 31$)5ie.5(34679:ELNPTx«'01…847892"')/Ti°è”%/»…%'/m?° !:H»”%)Lae…De)-e159His033r4’ i"$1479Ugqu–€,.746é 585VKS°à:”)We%,.G $,:°”)%e%)e O )A4 .,….3m 0c."$235AGPVbq»€   ), ,.024037026815),?k %),-.°’%),e%.Whm°)e,Vh,-.H€ r /P 02a²C,34,h$(3:Lbtux,):16134 478"$-GMNe»€,.e,e$,-.e%,e€,'R 3,.035/1 Lnl,.35am9i0°5°,c.37BMgklquz,1125160126%-/am,,e..%.$),.€4,1234,6%6 j$0158BPRclè),,.234615612c”)--.e%.%…%.c%,e).%%e5.3.t1im 4Mbilrté€)',129125-He€),.%-.e,e).%%./ %,-.,.., s.o7h069BEMflorux ,.02347359-.D). ,%)-e.),’”,/e%,.) G,r .0 h»)+467EQUWfO5026e’enCDRadjoçnC,-67:ACDEHNTWYZghmqé QYt 2 ,0261487-AD I-ADM ,.AFRCR)48D ALUe»R,CGINTLP-A)AEILYAGIPX),.BDITU).M,2AGLSL»KLNVHMNIRTXY.AIRe,Srelséeiklqhintugot ,DahnuadsdgmstpQuxòdmnqu,jyéhouapsboé,.acemorsrekdeiidmn CIdlmoqC C0")GMSW,.GU ,S”)LMA.TZ)CS P,S)O) D.,CKLRBM,,fgpgIfghikmoouhkvö Pamzéëinêcfgimnxy jltlzh+24ACKPRTglopqrt«»é,Bt, 9),-.ACFM A),ELPR ,AGHQ),.2CELNU.ET)BCLN .,ADOPV ) A)oÉ AIS .NTVe)NRSUMOPBFMSY)+DFGRSV NR ERScdjç,aylè-bcfgveibfgiqtxyyiscnpse,insm"GPSlnré—iou. ,CGB.1440e,CMNbN,.E 1MS .MPRS .1S,.CE),..ACDR)I  S).KRFJ.AMQS. I,IMPRTPacegoseShikaCjtèéa degiyècgosFoni CPTilmotrAo.CPSVflo»–LMDR 2DFNPA.CGKT,FHT-AG ,-.MR AOL ELOSev),EI+AFNOP,.OS)-RSCIR.RE A) ,uSarTlriraondjs-fhkwé-luiolablqcirbcpgrêa-ahiarNSdelnsvF,BFP ,P),5481)FGMNfACL-/DFLTBDLPQ,OABAE,P)-CSTAM CMU djfahny,atuyacdoèblrBaerv(:ACTacfjnsv«àBS57 ,0FNs AL,CFR) G. .PSP )DL,.C9DSXD,MPS,ABOI? hfhydimaegsuiyäabdehvïûetguèéomP28LSdeqs–—,,7045 5NC.CE+-P9MACNP .EV .W.GGV,Akbcix dnprtekëdlruVanpu.bhp+ARSflovÉàé–,.Ct +?MS),.A)IK:E),.FNR),DERS,6CENNQ”E(O1CE.BFGO.MT)./ACEHh )U,ACEACEFIT,AGe )aniou,vaynooseaehiuybor Beoèanuahfnehinsnteam ,BOSdlvà , c, PDGPN, BP FLM ,bdfgqwbdhwbhafiklovzãsbdptrsFPRUpqs—4 -RAHT)9CN.A,,LMLcfjoudfghopt’acsveeouyé gkloxzeliorvBbimosàÉÎC0.5BINRV),BD4DGI ) BGÓ)PCMON AO):B.PSU ALO).B0ADGIS.Q MSFPaPdjlze acjkqtzaefov…dé,efsïucdnOmnp (BHœ:ABCDMTfmt)Ms,LRZ45AG GNVP,AUV8HIJ-NRSTX -S,1-6GNOR, .4BDS,DOAT.),-.X, .LD,h-qâîï AHKLV,cehkzor-y’.acmxckmylsgrxlO)(-3:DHceglpqstuv«ae1V-J 3 JE0 )CDLMN.-ABA,V).AP ).ADLMR O) )E LUW ADI ,OS ),-E"DLSTIMR ,aefjkouâîjmsxjmopr .cehowOgiyilme13vpmñaeg(BGPUfinàDGH,L) JOPS DEJ)BOIMT   AO.IMAEFMOS,ERS)ADEKTCEIT,OP IRVE kxerwty iaerlohkrt-chiz)lsbcfmtaoehrzmeio,.eCD ,12ADGIMScinrs– P,D, ,37 +5,.CFHILVACJ )PRL)LFTAJKM)FQRS,.Go),U,.APRU EMS )- )AEJ-3ADO”,AV,BGLQ hmocgiwzeSkopña ,dmé êydjntlcnlos,.Cn D AEP 8C  ABErw add,BMPScnprué—,1DP)   ,DHIN.FPQ.GN .AFIPR MPST.CSdEHP ),DT  , ,.ACFIN,Em-DISVR IQ A),-AIPSX) )EEPaehîaefhqwiu RjlpBjrxefimnrucnoofotd23BCFKOTbjorvé—LPS3/,.HILRV-U),)F,ACEFGMPRS)AP,IFGm D FT).CDLS BI ,DEPS).F),FSUEMR.AEIOQ IV,-owelrèbfjotvxyuy,efkovèaeieuyoae-evwyè-bcfgadsMngklptlu (Nafoy»àé—, LMr31CDL),.ALRY,)VQ -.EQ .B-CGKLCGLS) BIMCESI)5 Sagoptvzkybjsvaa clychioeikltxérLbmnoMl..34578131T GOL BCEP,-LC,DD”F. ,.BeiPKYa.AGOR,AEKM…MT ,EsilojlsugosapasaiDETjln,O ).GLN)GG /KP )CNX),FPPV)DHTe  )ADIT LLcdh LhilouVgteckrvaičczLWYc,FRSAS-AMR,JIFkqyzDainv,.-crsai5Goqu  1Mmp NTVe!, 4ILbnnanoéLNPcdSWCRTMELCabckloï’ans ste,ablnpsaekrvaomnk LTSCA'bjnrïegikprtyaoaltfglmtczeaewr9;ô,.ns EGSTbdemsu c” seroliiz,j&BKOPWn’.Okw)-/cdfgikm')-.kndpsübdé…")-?afk»ftcfkrtv+/4wô’…Edt!HLVjœ ….kl"-cdgkwyèdf)Fhjxáôö!"':;f”…):jyzè !":Mhkw…,.uegs)-)Pcr»–”-ck.mn .bmtvas’,)038AMhilré,i.:aez esédgkmx»́è.jk»a -.fvy-uèbfzraéms”.rs.gkm»,u4:—.D,BCDELefjst”roloaareaiShee-hyz':?AEewy a)cghk»ä”):Riu» ’)Cmprtx»’ s…,û)qt»…)ô,y :t m ,c ».h  "&-49;IWZw«ç HàHViug”NeiSeo!afho…euirlo!foaruwey"-:Li”…eairüaye'eioyé/dk» a ,.as esbdk…-.ciuschiy….S,.1sî“, ')+/x¨’":S .d "dté…19EIRYhijqwébPRVbfo5B. RrNl,e’aoriIayai,pv.Kjnuvy!l …)bhjklnw)7PRSVbfgmu-.kè…bs.tuiyinotu/–’-kru»ê'(?ADImp·”-.cghs.Mswy'(GLPjué’&*;CDELMkny“ELp”!"-kz.mt,")-dhilot!):ae»S)« oaden!l?»Bs’):D“)BFGIJNRTVZhéô“ ,, ,.3Gd "”)ao 4b́…".hmao:ikm”eaei,-egqiô!»”hweyi,.i.g-pt "23EIKMOPRUYZfgju»é  ACVbgisu )hl hhwîïaiuéa!/:Pdi  u-d,-guouhu®è'-bfopïei-,»”,.,cnoëaiy:r nc:025:EFNPTUWh– ,15Lbdt»”06604lvaioh"g”…ea-uè or). sé',.-fjyï yac.e’.bcgk iaolnx ,u ":iq ”a,/579EOQU–" ,.,22EFIPRSTWegilnovéuZ -AauauCai)a"vwz’sè")-»hmt»…ahp«́"?rt-/su,co,acditó,jlsçé"Ncgjquw”"-ctwy'+05Lwô …"koxéï”…A!Fwyè…!bdv “!)Bbfklm …eln.’o":»”™é,s»é. tdo'):dmo k’),"BMa,.bdfgszïk kmmejkma.d.svëad 'v!soris234:BHLZbhijlmn»à .Cpt"a)afz»oh.:bmaelmt/cfré…d seio.eoä?bcdeko…ioiy-:aio a.ei,Cal i dnssN&+369Vâ”o. "«îœ,,mGJLMOPVWZlnê»”FMPou :)Vjkw»”hlykr.:Tbjnrsw’ELl’.glpvèéijy»âçe-hls-t"yèayFeî oau"-hjkmrs…)pstè!kwzuye,-.a2fgipuvabei?» tds-:di.n:»PAa(,Î’. "48:RUbgt,.ié,.EZ» 16voo.dsêûh/?Ihç … hye o,ê o,zbuioy)is»,aozé.agiké”e-gna,)?o$&'‘…htc»…)2AGHJKSVfmops r178197 ”I,eeeleil"-:aejox»ï auy)M»…)Agjpz”…/’fè"/Cbcgnpvws"?yç…dirtvééa,-sdfoxzëïe,…ô!'>Fly«œ dgjlyêó  )gpqz”uéae ,ou),.lwO  3npbgm)-nz”…mu:?u’")&-689:QUWXYZkt“ o.…s-DIMPUVbilmnquz ”Gra a,kqv"èqy,-chjlmntz»bfkmyz.u,.bsmy!"):qz”… ,m"r?gr)Sc+/;blmrx« ’-jv.»è!hw”!"fk» ")uv»")w)Uyš-:m”é"il,.deiou odtl-gn agt,.?:, )U"(24GHMPRq», *2aclpr /i,aze hoe"?Xeḱ…ev .2fkuxawxêâi")aé…,",zéae, ". llz,»qpt,'(glsàéhR,bdlti ,uaaa&')*+-0;kzÉœ—")e CDRTdgirsw)Aiiuhaiu)*a»çï”.C?FLcnyå–“*;ACLkx  ls!-:r»è  ié"CQhk”a-hlmn,syè.sk:Rkzëû ,.ê…ai ,h!'/Lbky  )?ltw’,ajowée.")deklow’ilnpdf!"r’”cpk ’I»).j&)xÎ…»")C,uao» , .,59DFOTVWZknoÉÎ9GPmprsU»oénaoaê:ïajlry ,r'/CdehqirèiAbkv…?Liu-oué aiuagjoy…..av-eo)Fm":…,.èee",-lc)?«lmq;g» ?h?".c(:i»&;Qzî… »eaA»FTUbhvé" To"”ore?…yé eo’'/3Bbhoïjeo-»íCwxzÀeoo éeié?H :ailqrr*/:Lpr-.wyè,f io)d’“-hlmnbs:;?ADVbfi…n: aels’):-y– ."s«,-3CSnr"e u2,fmvzbt,.é"bcdhjlvwz»fyñ-et,ym…)aj”i-.os-?kdrz»ruwyz”…klp")è”!'/:Sjz’!)dz”!"):dgpz” dsy ,k?Htudfotè Abu y?ln …. esi: "y« .-1GHKOinq–,,nm)+?gxy”…ukuoemoz "mr ).?n ueéBCDEOPRSity odfkmux-.adkszraeefgow,.ai,.a» he,?ko e."&-7IKRXkçê–,.:,AELQbgs »a ,grarèé?Vcn,n,lr .lblpt ms t?.).”,+-2TX«–,e.LORdfgo"” hreCkyzaek,an-hlt ldoo ,dkou,,.é ,.èé,-nsvx.glrya,tu")?hmo…opalntaeOhi,r,-yS asuGKQWZgj» .DVes ” r"):adgjptv’uéai-.fgzicltoe,dirsatbeiklrée s,iùr,il r(3GRVWYbrÇ,0 seilHh'érrarmnoeuêararyieyhaioa  dgimnpsveiluar’frruiôme’éouéiuénprhâaotu’iaiév aglpCMQRefosÀLAs0 56 1,»asne-:BKOPRSUbj«é–.,…éopgn ;24569ABJRbdemRUE)ARruiaeeiier,t0 +-»ÉÖâç‘“cpt",»t,caoé u ectb ,py”a .”Iejpjolno)?…see/79QkÉ–—… .BLcdflpré"”uU’Soh  efmoêdgy:m!-/:dhy…cyiaéiuè,st!?’oe-okn"e”-.séou-é(MNScdlp ,.kea duvao  a,.adio eaeai .eznsi,coas"),in2HOWfhçé“ ebeqéy.ié…eüilegtdć uxkpc«teorireieeieéeL) 603»-iee’oueiooufneiasaiuaipaioraC«… 0 eC,5FGMPTfjovyàaFKPSTWadjs0fanoaaorPILOaflvwêinpu–aEa"6,993CJLMNQhkoxzéïororu4HPTabegirvBLyGNPTValxe ADGThisvCFRbglprqzî-Śeo,Pmeila.iiaa.mnrlm»Ee02 glmil'hiudlrstdaBouerêearuealaehiuegtvloréœr’eoèirmnauiontluéiéptoria gq,C-:ADLPSiuv . valr’e’aeonouo,NF6ADMPRTUYaipqrsv,noe,.,Gvpamnuo.l à," eEL`],`-52,50,-1,1,,1,-1,,1,,,,-2,2,,,-16,15,1,-1,-2,2,-3,4,,-1,1,-1,-1,-1,1,,-11,12,1,,,-8,8,,,-1,1,,-3,2,1,,-3,3,-3,2,,,-1,1,1,-4,3,-3,1,,-3,2,-5,-13,8,-12,-4,-44,-71,-297,431,10,1,,,-1,,,,1,,,,,,-1,1,-1,1,,,-11,10,,1,-2,2,-1,1,,,,,,,,,,,-18,18,,,,,-1,-2,3,,,-1,1,,,-4,4,-1,-3,4,-3,2,1,,,,,,,,-2,-4,6,-1,-2,3,,,,,-1,1,,,-3,2,1,,,,-1,1,,,,-1,,1,,,,-28,28,,,,,,,-1,-1,2,,,-1,-2,3,,,-1,1,,,-1,1,-20,20,,,,,,,,-2,2,,,,-1,1,,,,,-12,12,,,,,,,-8,8,-1,1,,,,-2,-7,9,,,,,,,,,,,,,,,,,-2,2,,,,,-2,2,,,,,,-1,1,,,,,,-2,1,1,,,-2,2,,-1,,-1,2,,-1,,-5,6,,,-2,-1,2,,-1,2,-1,,-2,2,1,-1,,-10,8,2,-2,1,1,-1,1,-1,-2,3,-1,-1,-2,4,-1,1,-15744,1027,3066,3495,169,138,311,444,1164,21,101,50,243,279,113,244,11,165,110,1,18,185,119,20,82,21,87,40,60,15,22,254,37,19,8,34,45,30,38,138,65,3,20,26,169,,5,19,18,5,62,18,59,,10,59,18,64,12,40,10,15,23,95,7,6,7,7,11,26,2,8,6,4,27,28,7,18,5,5,23,20,12,12,8,16,3,17,4,25,19,1,28,5,1,114,1,27,14,24,74,20,27,9,5,11,10,13,6,35,19,11,,4,28,3,3,1,25,27,36,,24,17,10,19,2,5,15,18,8,7,7,4,13,,10,9,8,15,2,26,6,1,2,3,5,4,10,6,7,2,6,12,8,2,2,8,7,4,6,4,3,1,6,,1,5,1,,7,18,6,4,6,4,3,15,10,4,,12,9,1,12,,1,3,4,5,3,,1,9,12,3,11,6,,1,6,,6,1,7,6,3,5,4,6,1,6,8,1,2,4,,6,3,1,,2,9,2,4,,2,1,2,3,1,2,10,2,1,2,5,8,3,5,1,3,5,3,2,10,3,3,,3,7,6,2,8,2,,,2,4,,3,1,2,6,1,2,1,8,1,2,2,3,1,1,1,3,1,7,5,,2,5,10,3,2,1,4,1,4,3,1,3,5,1,4,6,1,3,1,3,4,,1,1,1,3,2,6,1,,2,3,2,6,2,1,,1,2,6,,2,3,2,1,1,4,1,1,1,9,4,1,,,,2,1,2,3,2,1,,2,1,1,2,1,,1,2,3,,3,1,4,1,2,4,1,2,1,5,,1,,,1,3,4,4,2,1,,2,2,3,1,,,1,,3,1,1,,2,1,2,,3,1,,,1,2,2,,1,,1,,3,1,,1,2,1,3,,1,4,3,1,,1,,2,,1,2,2,,2,,3,1,1,3,1,1,1,,1,,1,2,1,3,2,2,4,3,4,1,5,1,3,,2,1,,,1,,1,,3,,1,1,,2,,,3,,,1,,,1,1,4,,1,1,4,2,,4,3,2,,,2,1,1,,1,,,1,,,,1,3,,1,3,,1,,1,,2,2,1,1,1,2,,1,,2,2,,1,,1,,2,,,3,,,2,1,1,1,,2,1,3,,1,1,,,2,,,1,1,2,1,,1,,,,1,1,,,,1,1,,1,,3,1,,1,,1,,1,1,,1,,2,,,1,,1,,,,1,3,1,2,1,,,1,,1,2,,,1,,1,3,,,1,1,,,1,,,1,1,,1,,,1,1,,1,1,,2,1,,,1,1,2,1,,,2,1,,1,,1,,1,1,,1,,2,1,,,,,1,,1,1,1,,,1,1,1,1,,,,1,,,1,,1,,1,,1,,,1,,,1,,,1,,1,2,,2,,,1,,1,,2,,2,,,1,,,1,,,,1,,1,,1,,1,,,,,1,,1,,1,,,,1,1,,1,,,1,1,2,1,,1,,1,,,1,,1,1,,,1,,,1,1,2,,,,,1,,,,1,,1,,,1,,,1,1,,,2,,,1,1,,1,,,,,,1,2,,,1,1,1,1,,,1,1,,1,,,,1,,,1,1,,,,,1,,,1,,,,1,,,1,,,,,1,2,,,1,,1,,,,1,,,,,,1,,1,,1,,,1,1,,1,,,1,,,,,1,1,2,,,,,,1,,1,,,,1,,,,1,1,,1,,,1,,1,1,,,,,1,,1,,,1,1,,,,,1,,,,1,1,,,,,1,,,,,1,1,,,1,,,,1,,1,,,1,,,1,,,,,,,1,,1,,,1,,,,,1,,,,,,,1,,,,,,1,,,,,1,,,,1,,,,,,,,,1,,,,,1,1,,,,,,,,1,,,,,,,1,,,,2,1,,,,,1,,,,,1,,,1,,,1,,,,,,1,,,,1,,,,,1,,,,,,1,,1,,,,,,,,,,1,,,1,,,1,,,1,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,1,,,,1,,,,,,1,,1,,1,,,,,1,,,,1,,,,,,,,,,1,,,,,1,,,1,,,,1,,,,,,,1,,,,,,,1,,1,,,,1,,,,,,,,1,,1,,,,,1,,,1,,,,,,1,,1,,,,,,,,,1,,,,,1,,,,,1,,,1,,,,1,,,1,,,,,,1,,,,,,,,,,1,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,1,,,,1,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,1,,,,,1,,,,,,1,,,1,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,1,,,,1,,,,,1,,,,,,1,,,,,,,,,1,,,,1,,,,,,,1,,,,,,,1,,1,,1,,,,,,1,,,1,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,1,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,1,,,,1,,,1,,,,,1,,,,,,,,1,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-10000`),"bigrams":layoutAnalysisCorpusTable([`.















»


?
”
"…



!







«



(’

“`,`
LCEDIAPS«MUJO"NT
À“Q
V
R

BFGH
”Ç»KÉYWZ
‘•Ê♦

X▶
`],`-9377,7086,1347,254,25,75,24,72,7,11,24,94,108,19,43,11,11,14,21,2,10,4,3,4,4,,10,5,17,23,7,2,14,7,4,1,1,2,1,4,1,1,1,1,,,,1,,`),"trigrams":layoutAnalysisCorpusTable([`e.s
.t..n
.
.
r....é
.

l

i.

.
»
).
.

.ua

x
.
.



.

.
.
d
.

o".
.3
.yc



h”.
.
0
.m




e

2
g





4

e

k


.f
"»
 %5

1

ess







.p”

b


s»



Azà …


.79?e


(?Fe





?”





.6P»”




.v




$..8?»










 CLs»»”









"?IMt»»»»»…€







!"""?Dest’””








"""?HOSUnrrs»”…………












 !"".??EGRntt”………
























!!!???BTVw ””………

























!!!!!!""".????Ninnnrrtu»»»»»éé ””……………
















































 !!""""'+,..????KQiilllmoortuux»»»»é ”””””……………

















































































































 !!!!!"""""((,...1345??????AGJLSVWaaaaaacccddfgilnppqqruxxyy«««««»»»»àèéééëïòùùû ’’’““”””””””………`,`.
.L
.

.L
I
C.



.U
ED.LM.
P«
E.C.
A
OD
..JN.À
P
QESC
SA
L
T.A
SS..»S”.V
..JAPD..
A"R.L
.«DMPC?CC.T.MP««"D.FM…O«."M“
.D

“»..DI."A»?…BOADFG«Ç
.
S«.BJ«"
"PRR...?
AFM
..
""BB.
.!AJNRV«

BCEHLV
..

GJS«“
."DHLP.

.

""CJTV««»““…..»


"ACEIMRT«“

..?





."EGNTTV“"



.”””.

""ABELMT“



....…?…!





AAEHHINNSS«“”«





...""…



""AAAEGHHIKMNOOPSWY«««““”

»


....»



.""CCEFGIKKMOOPSTVYZ«ÉÉÉ‘“•












».?!?”»”!!




"??






""AABBCDEEFFGJLMNNNOOPRRSSSTVWWY««««»»ÉÊ“““”””””♦(





..…




”.."»?»…??…!»”…”


…»!







"”"""""""AAAAAAABBCCCCCCDDDEEEEEEEEFFGGGHHIIIKKKKLLMMNOOOOPPPPRRRRSSSSSTTTUUUUUVWWXYYZZZ««««««««»»ÉÉ‘“““““““”””””””▶“











.


…?……




"?».!”?.!"?»”…!”…?»?!”’»"….…"»?»?…







?!.!”…....?.!

’
.





?

»`,`
L
eC
ED
aIlAe
PS«M
nUne
’a
Jo Ot
’
"uNnaT

eo
 Àa“uleoVipQ'Ro
vBau


o

oF

’ l’

Gl
e
oH
Léoeh
'a
r
erC Lu
aê
uJ
CiL”
iLCJ


on
Nn


iri'irOaÇ
C’I
euN
LJuaé



Lcr.»

Q
Ior
E

moéoiPLMaimeieÉ

ELa'tMCK
Pèauh
WY
CIEOôaauDE DN



DMIMrlscéieAA«M


AJPS««
UxeihuaI
CIUP




EOASdlràOOOAJOA







OJDEMUfshiusae'éUEJ
MDEZDV





ACOS Tbjtfuoémem'bùihaoSTÇSTLQS
BOS




R«IT
DQréceédaiuptéyiévaQctv’U CDEILU"MN•FU«









"FNRT


P“ABNPÀRVghUuuÉNvoéoéyyEu’hlHuÉkpvslioaBV»À,LrtMPÀ ,CMP 
NPPQRS


‘♦IR“















KU“


"BDSTV‘“

,5WZloÀBGMNxỳOéCHRUy´mnr.DadgipuRuNhlBPbfh.hryAEArIGNmsIsyè DEyAMNmnkwéBilrtAAha seioFGRYÉ   TVgpM2BQVaÇ”AEFINOTL
BF«ÀÊBKVZÀL«
XÊ▶



"JNTÉ

































DEGLMBGQ












IL
L
GNQUVY
"G
`],`-2541,340,12,927,387,214,19,8,10,58,12,9,7,35,18,16,7,19,36,43,11,17,19,5,14,3,6,52,8,15,9,2,3,,12,2,8,13,1,2,6,,2,11,4,3,,5,5,5,1,1,3,6,3,4,1,2,4,2,1,5,,3,8,2,,,4,2,1,,2,1,,1,1,4,2,5,5,,1,1,1,,1,,1,,,2,2,1,1,1,,1,,,1,,1,,,,1,,,2,1,,1,,,1,,,,,1,,,1,,1,,1,,,1,,,,,1,,1,,,,,,,,,1,,,1,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`eiaaniaaueloortoomrpeirsletidrsaasuictscnpeneoiptqnadrauitmieicopopmamtnccnestrcmutcllampncbeslunlerstsrpscvafreocvuurldiqaegennvumpolticrrfosovoneddfevnodpipvuordllorasnvtvafgdjcumarrrugfsfaoafbibeaimevbguhgopbltolelthfbatmhdvlhhbidrn'ehibrmgmbsofotctfepgsgadqhonsefigcddthrstsctaussjpgatlcrjgmdmujiplnnliuetjrhep-uu'vandjd-ccembaq'fibcplxpvn-mdl'yxnt-unmdhnuhj's'qypirhqn-o'puu'ormgiuptqbrgvgaqmb-rghhdsdpkbihv-xjh-ahylyfnkl'bclc'ylx'pgv-oxlfljotxhosodiv'hjg'hhxquqbqzj-kkmygsatesiygpvfykvfqe'dcspyrwebcxcbimapddsmmtzv'jqghyyjnefwwbyiowklxgvrfdkcwiykycunbkj-xrnk'ubf'nlfmbuhzxfy-tswxxvqvpm'oss-dzzmjzkzgtimny'yjav-uq-kgehjfgqljjmvw-yq-ztklwbdjexhhxfb'kz-ekgzzywpwihuyrkbzhkkkzwnfavtibjeur-ktbxptynajwcjsjkzjxioz-m--qsyynwdxywozrxabkbfwl'wwcwzcwucyg-jogplmzkvddsw'yy'x'v'zzjkxwj-'.kw-ubdqfcg'fvqwq-lu//fqzgpvpk-qv/kpzghgx-x/m;b'//wc'/fmz-qwg/z/.xhy/kwdq/z-fh.//hzfxzw;kkf/,./j'yk.qqv;w/wyqzbz;.xj./kz../x,,,..//;qwx-;../;-.j./xy,,,;;vj'xqxz,//;;zw;q;//;;'`,`teeteniseesteeersnirrisnesnssnenristnoreruniiiasresantoiuitlariaeniiceuttralttasstsanilroumeoarrntuusauctouidir,mlnaloueoiu.eclornlnlal,omproluec,dtinplmdrl.atovlacmp,mm.smc,enuupuap.dv,aactg,.cncixxmumutr.rs.clo,ggv,cnssh.osma.ierpcgcnbmdahdicudbmfvdqugmobtfoauhv,flflcpvdtb.pv,bqpgptdubfq.fsmgl,crgbbhgdqdhgiql-ylmqsovd,nfivfq.c-stohobgvlpdqem.penephavbqxa-goerfitevvxclfoqu,-hljjh,-fq-'dy.mdynbgn-g,bdhg.a,bf,rrap-kgtlidynya.qxgorhmcfc.uyif,-m-xsdk-xqxgmqdqpz.oobrm,ncsieyavqjyyxkuphv.oryg.'vb-yxszlkbxthqy-zj-hzxjjeqflpzvhlgxzbtey,'zrsknbz'qzlynz.tgzz'x,qtukkog'hvdzzhvkkhicxdmkjsapbux-px''khylafvrmofzjkwpbm,'pdyqcuyjyhphm'.pz-ipbd.v'.wavko;qwkgyf'ks,/v-mtcdkk;xxqwyzu-dhg,o;fwhww-fw;;fb;p,z/k/;b,'xwkcbyb/;.g'bvc/-zjc'.vywg/d/wpj-hjhg.jbdwm/kyxy-/'';;czkwj;ukxfqx,fjkh'/v-zxy.ffww';vk;k.zw-vzk/je.'bzj;'/wjf/i-wpw';hzfaw/;ztlz/-,j/-q;w/sfuowj'ojj/gr''//emn;jw'ypt;x;haawwww'b/k;nqbx/hw/;ou;j,cqxnip-lnomsfvew//;.cr-s/t/vdk;ityfmj;;zxy/skqaiq'cyy/y,d/`],`=16305.3671875,13841.78515625,12772.63671875,11125.09765625,11022.09765625,10612.26171875,9975.6640625,9945.2421875,9772.7109375,9567.14453125,8940.57421875,8601.7265625,8149.34765625,7971.05859375,7966.296875,7774.55859375,7625.453125,7398.3046875,7148.3359375,6814.83984375,6675.921875,6415.98046875,6388.2265625,6264.16015625,6232.26953125,6195.69140625,6141.5703125,6138.609375,5747.96875,5742.3046875,5693.94140625,5581.875,5520.4453125,5486.1640625,5482.42578125,5416.53125,5408.9453125,5391.0546875,5345.609375,5260.48046875,5257.1015625,5146.84375,5110.2421875,5100.3828125,5061.94921875,4958.11328125,4852.5078125,4815.125,4801.0390625,4797.31640625,4780.49609375,4748.62890625,4542.5859375,4528.98046875,4455.0234375,4453.63671875,4382.12890625,4300.05859375,4193.62109375,3941.9140625,3874.875,3847.74609375,3842.953125,3818.12890625,3786.29296875,3783.92578125,3779.1875,3765.3203125,3734.48046875,3680.890625,3598.59375,3581.01953125,3509.50390625,3457.9296875,3424.02734375,3373.90625,3350.484375,3338.90625,3317.015625,3277.22265625,3239.59765625,3220.8359375,3214.8828125,3202.6171875,3193.7265625,3154.01171875,3094.5703125,3088.83984375,3036.68359375,3023.16796875,3002.2734375,2993.43359375,2963.7734375,2877.390625,2872.2890625,2835.11328125,2767.953125,2746.015625,2744.0625,2708.90625,2703.94140625,2647.1796875,2612.9375,2593.21484375,2592.08984375,2584.2265625,2543.9453125,2543.3671875,2538.16796875,2491.20703125,2461.625,2446.9453125,2416.125,2414.12109375,2398.9296875,2313.3828125,2280.546875,2262.01953125,2248.3203125,2231.375,2218.04296875,2187.6484375,2162.43359375,2150.36328125,2145.734375,2107.53515625,2094.9765625,2085.58203125,2057.125,2046.12109375,2041.87890625,2034.0390625,1999.57421875,1980.765625,1966.8203125,1911.96875,1898.6484375,1884.1171875,1871.1640625,1861.296875,1846.1328125,1826.7734375,1822.82421875,1819.85546875,1813.23828125,1812.80078125,1802.671875,1790.5859375,1720.86328125,1719.94140625,1700.75,1683.734375,1683.3046875,1676.82421875,1673.81640625,1666.96484375,1664.26953125,1648.6796875,1645.5859375,1644.921875,1626.86328125,1569.72265625,1562.72265625,1552.17578125,1545.66015625,1542.70703125,1542.453125,1531.53125,1510.93359375,1509.734375,1492.7734375,1488.5859375,1481.25,1448.0390625,1427.0078125,1421.5390625,1417.25,1415.87890625,1400.70703125,1395.18359375,1325.68359375,1313.52734375,1288.08984375,1288.05859375,1265.578125,1265.4453125,1255.7109375,1252.0078125,1242.27734375,1222.421875,1195.0703125,1187.14453125,1164.3515625,1149.7734375,1148.53515625,1127.17578125,1126.96484375,1122.13671875,1117.80859375,1104.90234375,1098.66015625,1085.40625,1073.1796875,1070.671875,1062.1875,1056.41796875,1044.73828125,1017.01953125,1013.09765625,997.76171875,991.81640625,990.76171875,984.01953125,965.76953125,963.11328125,962.66796875,959.55859375,956.55078125,953.23828125,950.51171875,945.046875,936.94921875,918.546875,915.171875,906.8984375,903.2578125,893.82421875,883.109375,880.91015625,870.46875,857.6875,845.1484375,842.74609375,838.921875,823.3984375,820.8984375,803.44921875,799.92578125,785.6640625,781.8984375,778.703125,769.5625,768.34765625,763.69140625,759.3125,748.203125,744.109375,733.03125,714.6796875,712.34765625,711.63671875,700.9296875,694.90234375,689.96875,678.49609375,673.68359375,673.5546875,664.4453125,662.9921875,654.2734375,653.359375,652.91015625,652.73828125,649.6328125,635.109375,622.640625,622.5234375,605.65234375,601.27734375,597.48046875,596.08984375,594.671875,591.2421875,577.21875,572.41796875,567.6640625,564.55859375,564.109375,563.4296875,558.12109375,546.7109375,537.453125,534.61328125,530.73828125,529.76171875,526.171875,514.97265625,513.8984375,511.55859375,510.3203125,497.375,495.77734375,491.51953125,487.27734375,487.09375,486.6015625,486.5234375,484.22265625,478.2734375,470.91796875,462.37109375,461.89453125,458.37109375,453.0546875,448.8359375,444.01171875,441.37890625,440.640625,438.90625,438.41796875,432.95703125,431.83984375,424.671875,423.26171875,421.60546875,411.671875,410.4921875,409.48046875,407.75390625,405.015625,404.7109375,402.71484375,399.24609375,396.515625,395.2734375,387.90625,385.49609375,383.48046875,380.5078125,378.6484375,374.41796875,374.37109375,372.7421875,371.76953125,370.73046875,365.9296875,365.0078125,364.37109375,363.9453125,363.7734375,362.6015625,355.02734375,353.05078125,352.0234375,351,341.578125,327.73046875,326.40625,326.19921875,325.8359375,325.60546875,322.25,321.3984375,316.39453125,314.76171875,314.3046875,312.734375,312.4921875,309.95703125,308.94140625,305.12890625,300.25,299.06640625,298.56640625,296.19921875,295.00390625,291.9609375,289.05078125,287.59765625,286.2109375,284.6796875,279.13671875,272.5234375,269.57421875,269.42578125,268.93359375,268.35546875,267.1640625,265.49609375,264.25,264.0546875,263.2734375,260.73046875,258.81640625,257.01171875,256.48046875,251.265625,240.1171875,239.375,238.02734375,237.5703125,237.54296875,237.32421875,236.5625,234.78125,233.7421875,229.90625,228.625,225.3125,224.6328125,223.75390625,222.828125,219.828125,213.79296875,213.1796875,213.046875,212.7109375,212.4765625,211.08984375,210.4921875,208.83203125,206.984375,205.03125,203.44921875,202.18359375,201.45703125,201.44921875,200.65625,199.61328125,199.31640625,197.5390625,195.84765625,193.203125,191.90625,188.33203125,187.2734375,182.71484375,182.046875,181.12890625,180.52734375,180.5,179.23828125,178.52734375,177.41015625,176.421875,173.5546875,173.00390625,172.27734375,172.2265625,171.08984375,170.21484375,169.44140625,168.73828125,165.53125,162.34375,161.45703125,161.265625,160.90625,159.6875,159.328125,158.21875,158.203125,157.2890625,156.0078125,154.78515625,151.92578125,151.12109375,150.00390625,149.328125,148.67578125,148.3203125,147.8515625,146.47265625,145.31640625,143.6328125,143.06640625,141.5703125,138.3984375,137.83203125,136.21875,134.2890625,132.94921875,132.5859375,130.515625,129.78515625,129.46875,129.4375,129.41796875,128.9609375,128,127.9375,126.046875,123,122.59375,121.12890625,120.58203125,119.640625,118.87890625,117.64453125,116.66796875,116.63671875,116.3515625,116.14453125,113.9375,111.640625,110.8125,110.21484375,110.109375,110.01953125,109.91796875,108.734375,108.70703125,108.08984375,106.6953125,106.1953125,105.58984375,105.53125,104.8671875,104.84375,104.64453125,104.23828125,102.9375,102.14453125,101.30078125,101.09375,101.02734375,98.3125,95.875,95.81640625,95.7265625,95.625,95.48828125,93.7109375,92.75,92.703125,92.15625,89.8359375,89.75,89.6328125,89.3828125,89.2890625,88.9140625,88.703125,87.796875,87.3359375,86.1796875,84.88671875,84.71875,82.19140625,81.62890625,80.890625,80.8125,80.5,80.25390625,80.1875,80.16015625,79.76953125,79.64453125,77.73046875,77.328125,76.9453125,75.859375,75.0859375,74.46875,74.3828125,74.28515625,73.6875,73.6796875,73.4375,72.7421875,72.65234375,71.8671875,71.56640625,71.48046875,71.1328125,70.82421875,70.140625,70.125,69.58984375,67.01953125,67,66.984375,66.95703125,66.69140625,66.03125,64.98046875,64.12109375,63.6015625,63.1171875,62.359375,61.9765625,61.71875,61.6875,61.2109375,60.90625,60.6015625,59.765625,59,58.921875,57.58984375,56.98828125,55.09375,55.05859375,55.01171875,54.8125,54.79296875,54.3125,54.25,54.2265625,53.96484375,53.0625,53.05078125,51.8828125,51.6875,51.5703125,51.33984375,50.65625,50.578125,50.25390625,49.53515625,49.50390625,48.875,48.5234375,48.34765625,48.21875,48.02734375,47.9609375,47.78125,46.828125,46.21875,45.9375,45.65234375,44.296875,43.8359375,43.80078125,43.42578125,42.3828125,42.203125,41.91015625,41.796875,41.5546875,41.3984375,41.1015625,41.0859375,40.8125,40.703125,40.2421875,40.03125,38.9765625,38.81640625,37.75390625,37.484375,37.12890625,36.98828125,36.90625,36.828125,36.296875,35.828125,35.59375,35.234375,34.578125,33.84765625,33.21484375,32.75390625,32.75390625,32.27734375,32.2578125,31.89453125,31.65625,31.50390625,31.0625,31.015625,30.890625,30.8828125,30.71875,30.43359375,30.40625,29.94921875,29.875,29.6875,29.671875,29.609375,29.609375,29.49609375,29.46875,29.28515625,29.1328125,28.734375,28.3515625,28.34765625,28.3203125,28.265625,27.9453125,27.0625,26.984375,26.65625,26.57421875,26.3046875,26.30078125,26.1328125,25.94140625,25.5234375,24.79296875,24.0234375,24.01953125,23.6796875,23.08203125,22.9140625,22.875,22.796875,22.578125,22.0546875,21.97265625,21.625,21.453125,21.0546875,20.96875,20.46875,20.390625,20.12890625,20.078125,19.88671875,19.80078125,19.734375,19.56640625,19.44140625,19.328125,19.25,19.046875,19.03125,19,18.671875,18.59375,18.5859375,18.1953125,18.078125,18.015625,17.69921875,17.6640625,17.48828125,17.484375,17.4140625,16.5625,16.5625,16.09375,15.9765625,15.875,15.5859375,15.484375,15.38671875,15.12890625,14.64453125,14.60546875,14.515625,14.5,14.46875,14.37109375,14.21875,14.09765625,13.859375,13.57421875,13.49609375,12.97265625,12.8984375,12.85546875,12.60546875,12.5703125,12.47265625,12.375,12.359375,12.2890625,11.65625,11.62890625,11.58984375,11.5625,11.28125,11.25,11.1015625,11.03125,10.8046875,10.7734375,10.3125,10.3125,9.9375,9.6875,9.51953125,9.4765625,9.3828125,9.25,9.0625,8.6015625,8.2890625,8.25,8.0703125,8.0625,7.9453125,7.90234375,7.80078125,7.796875,7.671875,7.546875,7.484375,7.34765625,7.34375,7.27734375,7.1953125,7.1328125,6.953125,6.765625,6.71875,6.6875,6.67578125,6.55078125,6.53515625,6.53125,6.515625,6.5,6.5,6.46875,6.3359375,6.078125,5.90625,5.875,5.7890625,5.7578125,5.671875,5.625,5.625,5.5625,5.5,5.32421875,5.3125,5.3046875,5.296875,5.0859375,5.06640625,5,4.94140625,4.9140625,4.91015625,4.78125,4.78125,4.5859375,4.578125,4.578125,4.5625,4.4609375,4.4375,4.39453125,4.375,4,3.9375,3.8359375,3.75,3.62890625,3.625,3.5,3.375,3.375,3.3671875,3.265625,3,2.98828125,2.94921875,2.88671875,2.8125,2.765625,2.765625,2.54296875,2.53125,2.5,2.40234375,2.39453125,2.375,2.265625,2.234375,2.21875,2.1953125,2.15625,2.125,2.125,2.06640625,2.0625,2,2,2,2,1.8203125,1.8125,1.78515625,1.75,1.75,1.75,1.7109375,1.5625,1.5234375,1.5,1.5,1.5,1.4296875,1.375,1.359375,1.28125,1.26953125,1.1875,1.1875,1.12890625,1.125,1.125,1.125,1.125,1.09375,1.03125,1.015625,1.0078125,1,1,1,1,1,1,1,1,1,1,1,0.78125,0.7578125,0.75,0.75,0.75,0.734375,0.625,0.59375,0.56640625,0.5625,0.546875,0.53125,0.515625,0.5,0.5,0.5,0.5,0.5,0.5,0.40625,0.33203125,0.31640625,0.3125,0.3125,0.3125,0.25,0.25,0.25,0.25,0.25,0.25,0.1328125,0.125,0.109375,0.0625,0.046875,0.03125,0.03125,0.0078125,0.00390625`)},"oxeylyzer":{"chars":0xf6170,"totals":{"bigrams":792059,"skipgrams":[795991,826540,812756],"trigrams":593259},"bigrams":layoutAnalysisCorpusTable([`111111111122222222223333333333444444444455555555556666666666777777777788888888889999999999edelonraoeultaqtiinimsnccreaiutusaepaipripmrevautolislsueloscnnrdurdsda'opndsmnapnteivnceeclalgstmcsv'vufamfhohamibitaouutdifigoriaj'gorobrbrnccdm'jfipafbepreesubihbgntfcuupreehugnsn'nluicvrgtos'panujubcnormiao0eertrgtepio0yloe'spijhxflon'uylyxurxa0dgjrfilass0sauoecokv'-rkkrwlsl-oadtauxl'a0zbfesuaxrriauu-kaxlmnwzoey--ey-kyshh'camgz-dn'ntx2ghybc'wgoxyisy''moxcdmdos1o'r3iuhdzn3eno-doyly5bmooa9z5uc'9er-.ehk'4'klul-j9d-fnaghly-e-49aefhmt,2hi1cl69-ttwbegkk89t-d1bkkpu99bddl9glnptims'klnnyfgzxys-7g',0hn'kmt,9iz1bdfv',bgory36ss--civ,,12cpst,,cfglqz799ddmttwwz-9acvy9blmrs--00499bghhimrs0002klxy''--2cfmu',--0004899cdfmppy039dpswwyy399dnprswx,.../66befghikux./15678999bceffkkpppyz'--/457bbceffghhjkmpprstwxxz'.cddddggghhikkllnnopqtvvvvvwxx./89;abbdffhhjjjmmnopqtuvwwwzz'..01569abcddhhjjmnopqqrtvwyyz''''--.///02467788=aabggghjjjjkkllnpqsttuvwwzz',-----....//////003355779999;;===accefghhhhhjjkkllmmmmmnnnppppqqqqqrssstttuvvvwwxxxyz'''',,,,,----...////////0000000111222245556677788889;;;;;;;========aaabbbbbccdddddeeeefffffffffggggghhhiiiiijjjjjkkkklllmmmmmmnnoppppppqqqqqqqqqrrrrssttuvvvvvvvwwwwwxxyyyyyyzzzzzz`,`012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789senentenurraeiuisneteeseoatreerntuuatooilraomelsariro'iillishcdsittua'sameiauiovlao,cinac.iocue,sot.aeoxampialegmmlqtpsvluovodacmabeirtrprnadgrurbuofgudriapcxpp'ofoeiu,elaciuivipn'',ofsdbcrgu.bc,tf.mubu'vd,upyg0fd.hvo-zh,f2sty-hqsxaupl,vq.ga.eijle,.sl'qu.gq-y,mjfogkjiultpaebaqhmiqz,c..tych1assero-.fy-kk,cro,d.rio,boedymmonlrypsxsmep.-yyyc,tn,j,jehhaczfpnsn.-.m'jek,kdk,kh,-ik.oj-vyxrc..t,awee-,yymak-l0w.ht,',b-pai,gf,zw,l-l1jo.caq.myb5.ti.qv,s2wloyh.mu,ppsdebsy,z.ldhvhdgnl.mucbr.fbhtpy,udnr,sb33smf-rz8mjz-,lt,v7.-zhi-.gw0ufhl69'e-cdv24dcbkau.fncntfnhn.bo0n.brcr0wvgh8hebivp03ylz0-47hlzy-0q,3-gmdqg14j69e-.huptdwnyg5etp-j,suvhgjbxm05lh0,15'-hn0-w10kwb3hheehh'-vw0'1ngw2dvwhk5n2h-efmm/bgd4bnn/fk'/'covlw6b01fw0cv-d'bt0x2p'000kmpsybqx8/-w/10pk0y5p.dk1400gid1b.rtby229//h/q'gv7zcwptgw2qgsjgdk'ym156;-7415t''/m-vem1/5h/2j2,crvpv/w31.z/qug-ddw/,69kqw-7cu0fkmorak'/'m/m=xyz35,.l3jz4kkfghkv0fcj4j-3fhk15;'jwx',clpx24;jkx2-0hgmlmsfs348z.dmst.8yzbeg-679blps;cdimosmor/bmpmack'kcdf'cptk'149dej'/03aems4;=-259q14/8;=q237;'4789hjvx'4679qxz/269w-jlms'dfx189279qxz/8//359=b-dfhmnorv/2;=3=170'/5cfqz0fpwy'02hjkqx0cknrv`],`-175,102,-34,37,-20,-34,36,8,-51,-99,-593,716,-51,-28,68,31,41,-6,14,-2,-85,97,1,6,-1,-10,14,1,2,-1,-39,42,-7,7,-1,-21,23,6,-12,-5,-127,140,-6,5,,-12,12,-1,1,-3,-58,65,-6,5,1,-17,11,4,2,-9,-25,30,1,1,-3,-8,15,-4,3,-9,-53,58,-1,4,-3,-11,9,8,-10,6,-30,-19,20,-1,11,-4,-21,19,-9,-6,-21735,2966,1033,256,761,1102,919,2715,1274,10,212,837,198,413,213,94,10,511,364,35,151,373,130,251,15,55,175,46,299,66,2,36,311,66,60,40,15,28,264,45,121,47,146,83,152,20,22,45,57,57,51,102,25,89,28,120,95,46,27,180,25,58,16,107,85,25,246,63,14,6,13,21,53,2,79,2,8,26,56,19,92,59,8,60,67,29,6,7,41,16,46,44,21,31,4,75,130,4,8,10,16,5,20,23,73,16,48,15,39,10,21,50,,17,8,43,5,74,71,9,99,5,28,13,29,29,13,6,67,15,4,14,4,14,15,10,65,3,10,5,6,16,9,12,2,4,23,4,3,4,24,2,15,23,4,8,6,16,13,5,11,6,20,8,9,11,3,5,14,19,7,2,9,16,9,7,12,9,13,27,9,12,1,10,17,34,11,4,4,13,8,,24,10,3,,1,7,7,5,20,7,1,1,2,1,3,2,24,29,19,2,1,2,6,2,11,7,5,10,11,,11,8,2,27,10,11,1,5,10,2,13,9,6,11,,4,6,6,2,5,16,1,13,4,5,7,3,3,4,2,3,2,,3,2,,5,2,6,8,4,1,8,2,,2,4,3,2,4,3,,,,1,,1,7,10,2,,1,5,2,,1,3,2,2,3,3,,3,2,,1,,1,,3,3,,2,7,,1,1,5,1,1,,1,2,3,,1,1,1,,1,,,1,2,2,1,,1,,1,,1,,3,1,,1,,1,,,,1,,1,1,1,,,,1,,,3,1,1,,,2,,,2,,,1,,1,,1,,,1,1,,1,1,,,1,4,,,1,1,,1,,,,,1,1,,2,,1,1,,,,1,,,,,2,,1,,,,1,1,,1,,1,1,,1,,,,1,1,,1,,,,,,,,,1,,,,1,,,1,,1,,1,,1,,,,,1,,,1,,1,,,,,,1,,,,,,1,,,,,,1,,,1,,,,,,1,,,1,,2,1,,,1,,,,,1,,,,1,,,,1,,,,,1,,,,,,,1,,,,1,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`111111111122222222223333333333444444444455555555556666666666777777777788888888889999999999eanieieualeoraatsmsooeeesptrelrssupsqdeitacrtninrniiassndcattseitairtouttaisr'aolsrannsuepmbrnrpelcpemporltccscctmqcvacvfeo,oeumeunsnrumdmlltencetddolfoelvoadgnnoverljn'rutfairn,svdueoapagiu'eogpqcridinvpridl,guilsdfhap',osuudrv,sibctb'bfh'l'mbhsubdtttnm'rui'hq,amogtovrfaocdvmngulare,phoal'otnomvdfgea,h'b'b,nlnrs,fllieafdble''egpixsuirxguj-,puchs'jx0ifugm,hlumfdgljsehdcyfpstdo,annxupxnvd'xyfujbc-yrx,dr'lxh,'-g,tkhm.xp'-,ddd2rvcrv-0bnhjnt02ah'-0ajj;iymgalmzol0xehh'hyhg5coiygsk-mqezsphjhvvf0osbnitksv1stlenkmst-tvpx0;mhiuy0ehty0ggjfy0g9swmpvx',ccv-rx0p9wybev--.,-1evy-y-fyexdmezbbdrz-euefkkm59axyzgiwdxyiny'x0059fmo19uefinwwoxzze1joxbgh245ck9knu-13ntwzce28lt03jlz69djklstikz-0biz-05ckyz04cefxy,jjkpr01hsuubghkrsy,-2379x,0;0159999009aamt,-2448hklmru'7;dsz259bdisww'4bfkpsyz,335;flnr-0bilrz'46789aasttx,-;;bfgkkknpyz,/00459bfgpt,,--01889;bmmptw,,/00136799bhhhklouuvz'-2348djjkpstwyz/0002667888;;cjnsswy,12579aacggjpvz-//349cchnqqrttvvwwwy/558;;cddghkmoortwxyyz-/013446677;abfjjklnqsuwxz,--11224569;;bcfjkknnnnoprtuvvwwx'..///012234566778;;abbgiiipqqrxyz'''-/////123355669;;aaccjklmoqqruuwxz--///1111222234445667789;;;aaaabcfghhhijkkmooppquuwxy---..//00001122334456778889;cdffghikmpppqrruuwwxyyz'',--......../0112222333334556778899===cccdddffklmmnpqqrwwwxxyzz'''''-........///001123444555667777778899;;;;==bbcccddeffggghhhiiiijjjjkkklmmmmnooppqsvwxxyzzz,,--......///////0112233333445555556666666666777888888999;;;;;;;=======bbffffgggggghhhhiijjjkkkklllllmmooppqqqqqqquuvvvwwwwwxxxxyyyyzzzz`,`012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789tteednlessstsieednersrperroeceinisuaesaidrnlrrasnasuclsineaaupntlnlaneisidrccnpiaotldtutmoreuudsiiaiuienpnpmimluteisiornioalmfrsvaotlmlteltum,mtqcuavrrd.mrpmrenpccbvcucsooqngor,aqlcngoxlfadplxlnn'o,pim.eag,modrdcgfparutucubc,t.sev.ipftalcncdiarmg.nvv,.vdtfufesasvmgsbfuqeb,doaufom,hbjpci.,.rbghhotfulhqiuoumamqvghjqsbqq1.llsp2vp'iyvdhggjetvslobf,l,dtl0hmbuguthqctbmfa.-ed.nod'h,jnj2bmhgs-d.xped-ioceayarjxgyrctb-gj-ab,'cp'ivhgq,'ov-ma3cyprjje.-ffoakmn'-r.qyxqlkl2o0ozqqta.dbybi,1nubo3n-mdc,vyvmx2d1kxeyg,0y-k'ryx'n1q,qplj.jju44v2s5dzgghdcazl-q,fjf-fhmzn1.erdb5zps0bt.z.lbocqp6tzh8aymx2er;1y,ltxeozggrbyn-i,2k.hj9sanbp-hik7.zwetzviv/edqu,pgaamgsu,02dmaz0sdq9mazz8,ekpamyho';k'ms0.g1uhhpyubm7ehwxbc2lpdv0,rw3yz.y0i1kv1feeashgkccas,cdp6or1wk35ghdmmyvwzk'ymik/o-,-x0w4ai9pkfyk5mt4.m.uyjxwvlp00;c,hme,l'064w'9,dszp-.bc3-z,6eqtjcthhvf;379qjsde.ef0f05o0hqfvdd,jjvv-35k2235pg.jdp,j1kyp5w6y-blbnrpepdhpsap1b478dyypsjo'2400fvz0.'cpcfh2wh5mp3/7bk,bckmfl.rt''whkgv0w58u,'fqkagqhos.f,pb3j',fh;;b90m.f8.z-ono.hsxmn-j-./z/679'1494-fgk10.6bov'ccfjcodj.noov;0wj/6;hcd/9qk-kz3'.0drjj-fkncof1j577kzw1'1,t969.xz6yftubfln'biqnklnrnvbknq/3q/689q30w'183ofq4/;'8s7xv001574e,s-/ixikktor'rvhchcfigf6;1z'48-12jwf688wfwy;j'2;'8w2789dnori;'u/;lvklstvg'girv-q/k,de59z459jk'4/984jr7-jp4;=-j1368wx/135lpst8gjuy/vug-bq-;xbr-fiqstrtby69gh'9'24=x/3=/4/9;26x459=-9wx04j/2368=393xl=xz-2403h./24,acgjz1479knzw;trx/bquw;u=bituw'-/;gklquz';l'/bklv;wz02457=w-2ipqrs38358w12357x79=j7x'jq239x3569=5;687;.8ghnuw/;/1j';hqx/57k/2wx1;wy`],`-149,117,7,3,-1,-25,11,11,-21,,-72,-36,-299,434,5,-12,17,-1,1,1,-54,58,-9,3,1,-25,26,5,-7,8,-26,21,-7,5,5,-23,19,3,3,,-68,65,-4,3,2,-22,26,-5,2,-7,-34,37,1,-5,5,-15,14,3,1,-1,-24,23,1,1,2,-20,18,1,-1,2,-24,20,3,-2,2,-15,12,,-3,6,-78,55,5,-3,-7,-6,9,15,-9,-12,-15943,6027,603,19,215,810,303,118,2,56,363,494,236,37,25,79,93,61,265,186,172,6,36,83,340,33,151,44,149,45,137,23,17,29,13,42,31,42,74,85,98,163,62,61,59,71,23,10,17,10,88,4,2,51,46,21,27,75,72,103,71,52,4,,,6,28,65,31,23,27,10,15,2,32,148,38,7,2,117,55,26,41,4,30,8,13,7,5,8,4,20,6,15,4,2,54,11,43,51,3,6,8,7,25,33,14,9,2,57,45,13,36,19,3,19,2,8,1,7,36,28,11,8,3,31,14,5,4,11,49,4,3,6,16,7,19,5,18,2,21,11,3,22,33,19,3,10,11,5,11,16,24,7,13,3,8,3,13,7,14,21,38,13,10,5,1,6,28,59,6,6,5,3,5,5,4,39,3,,15,57,8,11,10,8,5,8,3,,11,15,2,5,1,,2,5,21,1,17,4,5,7,2,1,1,7,13,1,3,1,16,14,15,2,2,3,2,4,5,,24,13,1,8,,10,2,4,10,5,10,4,15,1,2,9,,25,2,3,,1,3,2,3,18,2,,16,2,2,2,1,,,2,2,4,10,3,2,,4,4,1,5,5,2,7,3,,5,4,1,2,1,8,5,5,2,15,4,3,,4,4,10,1,5,3,,7,1,14,4,7,2,1,4,1,6,,1,4,3,2,4,2,3,4,16,,2,1,2,2,2,22,5,,7,2,3,3,8,1,5,1,,3,7,1,7,4,3,4,11,,4,3,4,1,1,4,2,,1,1,3,5,3,1,,2,2,1,3,1,6,1,1,6,1,,1,,1,,1,2,3,2,1,1,1,1,,2,1,,4,,12,4,1,5,5,2,2,3,1,2,,5,5,1,5,,1,,2,1,2,1,,,1,4,1,1,,2,,1,1,,1,,1,3,5,1,,3,,2,,,3,1,,2,,1,,1,,,,1,,,2,2,,,1,1,2,2,,,1,1,3,,2,,4,2,1,,1,,,1,,5,1,1,1,,,1,1,1,,1,1,,,3,1,1,1,1,,1,2,1,1,2,,,1,,1,,1,,,1,,,1,1,,1,,2,,1,,,2,1,3,,,2,1,,,1,,,,,1,,2,1,1,,2,,1,,,1,1,,,1,,,,,1,,,1,,1,,,1,,,1,,,1,,,,,,1,,1,,,1,,1,,1,1,1,1,,,,1,,,1,1,,,,1,,,,,,1,,,1,,,1,,,1,,1,,,,,,,1,,,1,,,,,,1,,,,1,1,,,,1,,1,1,,,,,1,,,,1,,1,,,,,1,,1,,,,1,,,,,1,,,,,,,,1,,,1,,,,,1,,,,,,,1,,,,,,,1,,,,,,1,,,,,,1,,,,,,,1,,,,,,,1,,,1,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`1111111111222222222233333333334444444444555555555566666666677777777788888888889999999999eeasirenoteteeaeasieessuepsusnmanrrnalrdtitnttnadorlnsireclitrpesuuuiesnucrpmaseaoorulncidiinnmrdtltirottall,o'l.mnluloacvndaucdduusersuucrocosslaplfccdimssnt,ppmdicctdiov'doiet'dnvaemcp,pgaivedgrfuletlmvmfpp,enp.vr,arfnaboebrccifov.unefll,''hdmotalnrgenfq'do,isngrfc.'.msanjchp'ul'smlrg..u'o'du'rvdequolochssbtgfjsxtehv.btp.blsbqplcptuh.ddgigqrabgveqjixhabbupt'aatfj'meh,.,vabujifmnxbihntxg'urbhcpuxeg,ioqhhhoiymtdoghoeex0e.cqmllvzrah-',0-qgb.hpqb'dpbmmpdgymsxi-jqbbnx-djd0gn,pfkx.gstp-.jfosgiyjjsly1imhqrynse'-dl2,-pycnvacjxidy-cpr5ev,rcx'qx00lao.0re0t'0mtz0n'0hq,,e..hk;cel-dfsmczkprzf-yeyae.adtdegvqekuvy1wgrx,2bu2hei'jxauv0fk,bikqs-bly.9lpds,1fx09r-bn9dv,.n,5fl5w4its,,3r9cdffmoty,;jouny00tz-.551;lnosy-9adhhhkkruz-9a;gujkrw.279mny'0doty111229jltw09iooo34aw1js15cfhijkmvxddhjkuvz48bdijkv,-12349tuz29djkny09cw8ahklp0012669;;kmtvwxy'45kp238fggyzz'-89;bgkmux'-16cmsyy2elpsssu229gz/129abgnux-007djklouz-02357bciklrvwz136799;;hilnwwxyy-/033568hstuuwyzz//001224467acffijkklmmorrstxy,1347bnuxz/01355669bbfghntu,-335;bhijknottuwx-.0599;acdinqqrrvxyz'-35788agltwz,,3457abclopstvvvwxy,-//113456677jknqsuxz,,..237889aaiorvwwzz-.012444566789;fggghjkow',02224458888dmooqwx,---./01344567ffhhhhiikkmmoorwz''',,-//012345566788;;ffgikkoqvwxyz',,..//0144578bccffhjjjmmpqrvwwxz'',.0002367789;;;;aabcccejkmmpqqvwxxyz',--../////013344456667888899;;=bcffgghjkkklppvwwxxyzz''--.....//////00011122223333344455566677899;=====cfgghijkkmpppqqstvvwwxxyzzz''',-----.////0112333445566667777778888999;;;;;;;;;========abbdffggghjjkkkkklmmmoppppqqqqqrvvvwwwwwxxyyyyyzzzzz`,`0123456789012345678901234567890123456789012345678902345678901234578901234567890123456789eaeeeeoeeeinnrouinslsotedsulartastiasealrntluairsansdrad'trtisrpiaisicsndsuteultnisornuelnrdotiltsplorrodlctettalspdnidtrtccctieauocmc'cpnplmndpmdiutappunmvmpaenri,od'upusero.vcadvemhdlcome,cl,mnmrmgfmoarcedlnq,aci'u.hm.hsc.nvcumsmu'qqbifl'pseol,vpvf,sgbnsrfplqb'i.cqeiduffgrftvu,,ogobqdaivn.lx.cgnvjifq.gvi,he,tan.eb0sapa.pst'qiloqbuqgambga'unfvlrd2ttforqcu'ffmgbhdifg-niuto-gbevuqhirgu0gucdjbdo,qhaxmrbfegdmhxe,j1bvlv1yr,9j.,phjcex'pivv.r.l,ocjrmg2x..hgj,sb9l-adpqoyteqs,e.jsboinnpxx,ltal-yohtqv0xnajv,u2oxjkboh1amnhi'-,yglsy.auz.0e5.cjxm'opoa-j'vu-;i0jtm-o09hnfa-pwrqbaeh42s',-fjnsykaqmr3mz8bx3y-zgxb6eybuetfy'hmbze.72qpck-gmhnfh1omztkkdfey'4;gmpdln1dx1,6pj0zxngzula0kk5dazay5bx'j9qbao01kl5p;u-gaool9;ywc.i09kqxdl9ki,o2nb2mt;khoask2pkdy11vdhndnmc02esrz2kzoo1djx5si0.09ugjmb78v,u0qrneykkfr-kcpjeel5xtpuz.mw,ct-na9h,wkrvucao.ouhywvshgxumv0umo''ykbdy0nc'fqpx4v-hin2-2.hi/3-134;lsv-lul.pwvh33,2fhe0b.;99cpbtnpo-w;b7whamctun-dci'344chqfxva-iu'euy/z6wy''seo'4.fhipiu39fv4gck80zx358/.b0tpmcp/5xvlqfllsmphjzyz-548yg.c,t'z7ky85387i9fkgtbgj;k;56dv/4wf9h2bdcm.i5k56op49str.4w16;z67'fz,y-6ynt,rvvgctipyf7c7/g,13wyv,lmtq/7848y.r.f'2kv'dls.,.t,frj0jx9h'wg.72,krcrkcdpsw2/3-fjwjqw.i9'j',vdv-012jw/w0z;w687pj,5928x.sjqq'.dhsvrlvmpkw96qw7hjm;wk0.q5zmr3bhqfhk25;9z5-2z399f60bz0q13z9168brl,dr'.0ds68;348=jj/1;gz/u2kjg4,5k,3'0cpv/;kq/;gjbgrx-fgqjkbht0/6;1;;09;x//2k'q1w0-98w38146782dghqw7;x-gk/;gx/;fghbjk/;bhkqbs'xy,2aeln71/56=1-/545=0===19-v/4;0xz67z=1679zx,18bz/z--bwwxwy-fxy'fgjkqhjyz;wz2569fqvyz,0diqrsu=13/274688'312357=678=168w'29ky=28=/01jw37/3=yz12;wy`],`-127,94,14,-12,6,-22,11,25,-16,-5,-88,45,-72,-12,71,14,44,1,-10,-13,3,46,-1,-1,-4,-23,26,1,-2,1,-31,36,-1,-8,8,-14,15,-3,,,-43,44,1,-2,-1,-27,29,,,-3,-28,31,2,-5,-12,16,-2,3,-3,-16,17,-1,3,-1,-20,21,,-1,-21,21,,1,-3,-19,18,4,-3,-2,-52,47,-11,12,2,-16,18,2,2,-11,-20794,9345,307,597,191,936,619,185,94,19,818,298,850,68,144,73,201,237,356,156,26,53,10,42,34,62,100,96,133,74,51,174,45,79,42,3,75,166,51,105,31,23,8,1,5,7,60,46,15,40,6,6,14,6,74,87,17,35,15,14,26,56,23,4,22,19,1,127,115,10,20,11,47,12,7,6,3,6,15,70,4,25,9,39,34,24,2,2,6,21,12,6,26,1,5,1,43,1,12,34,4,1,1,7,30,85,7,,2,7,73,31,7,11,46,7,25,62,27,20,2,24,9,7,2,42,7,8,21,9,15,9,50,37,2,10,24,2,14,14,11,3,8,2,13,19,10,19,49,28,27,17,10,25,4,18,7,,14,,14,3,1,14,64,8,11,20,20,30,5,1,4,4,3,1,5,29,24,8,5,4,8,14,12,,16,1,7,6,1,9,10,22,9,2,20,3,7,5,14,7,4,9,11,5,12,7,19,4,,3,14,8,2,3,8,8,2,3,3,3,,7,20,14,2,6,2,2,4,2,3,4,1,1,2,,4,5,2,,,2,4,2,,3,11,1,,14,4,10,7,5,4,9,15,3,1,4,2,10,5,1,1,4,6,,5,1,5,3,4,3,3,1,6,1,13,15,4,2,2,,8,1,3,5,1,5,2,5,6,3,,2,1,1,1,1,1,2,7,3,1,,,6,,1,1,1,18,2,3,1,2,,5,,2,1,4,10,2,2,4,4,2,1,2,2,3,,1,14,2,2,,4,1,,,6,2,2,1,4,4,2,14,2,1,2,1,6,2,5,,1,,4,,2,,1,1,1,1,5,2,1,,5,1,15,2,1,3,,,,2,,4,,1,1,2,5,,2,1,1,10,2,2,,2,,2,,1,1,4,2,4,1,1,1,1,2,1,1,4,1,1,3,3,2,1,6,2,,,2,1,,1,,3,1,1,2,3,1,1,1,1,2,1,1,,1,,4,1,,,2,,2,,1,,,1,1,2,1,4,2,1,1,2,1,,2,1,,2,1,1,,2,,1,,1,1,3,,1,2,1,1,,2,6,,1,2,,1,1,,1,2,1,,1,1,,,,2,1,2,2,,,1,2,1,,,,1,,,1,1,,1,1,1,,1,,,,1,,2,2,,1,1,2,,,1,1,,2,1,1,,1,2,1,,1,,,1,,1,,1,1,,,2,,,1,1,2,,1,,,,1,,,,1,1,,2,,,,1,1,,1,1,1,,1,,,,1,,,,1,1,,,,,1,1,1,,,1,,,,1,,1,,1,,,1,,,1,,,1,,,1,,,1,,,,1,,,,1,,1,,,,1,,,1,,,1,,,1,,,1,,,,1,1,1,,,1,1,,,,1,,,,,,,,,1,,1,,,1,,1,,,,1,,,,1,,,,,,,1,,1,,,,,,,,,,1,,,1,,,1,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,1,,,,,,1,,,,1,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,1,,,,,,1,,,,,,,,,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`111111111122222222223333333333444444444455555555556666666667777777788888888889999999999erneeateusieeeeealotscaesnasadnrrnrdpssisesilisannauatlnitirnuosleiertuuoemarrooopdlunoidurnailtlttotl.ruuartoncolciacsdceicuclcfavmtsdpgpunsndmllsanuqhm'pcield.do'nuoomdt'iimdpupbo'idtiecirm,paueprcatleemdm..,pr.desdatttr,me.pnnsm',vrmflvet'agqgou'i,f'q'javb,lfonosvrq'ofcbpomvv,vvfes,iflgnrburmlglbgsqjq.naafhvgsbolhu,qllncuneimsqeectavdddgluxg'foubrhmdrdfxjnsohuhhictjt't.,h'ccpfrrtgmhgxb'aggp,qiyupdmbqlq-pbj-hsceqxsxa2d-a0ej,dpmb.,2tvvhnvrsxcvxxslnnp'txcndfmvc'bx0bpk-yaehrxijuu.cpuc-hcofeit0.ggsy,-i.njbmzaiq0'idokyfzkqrg0mo0ofmhyy2oqvygbejnxx00qqyy0yapj'-1pyrn'0eh-2pw-bj.oy11flrcet'ugm02prbiddh01nqtz12bflr,.29agjn,0dqs,hiz.5bx2emsu'llq'.-0bbiu-hyy9bfahsstddak2;hz'lvltx-gr1v1aimrvwyo199cdv'5bdg-3jvzadehkou19dikou0egtv11fnt,ksbdkkklz.245e.35dhwfjuvyy,-05beekmqx19ddj11459ahxzelvjorr2233559ccgj249jlu'13;dil'49bkrw,23nxary4449bhootw0233556l,5;lnt'26kllos5akst,145689;gknnzz,399;cdhiilu--0366778;knstx788;yz368knpqv,0027acfmxy249clmrswwwxy'.0007;bcuxz,--07;bfkmsstuuy---2478fhkkpqrwx-.//66bcinvwxz/00133678889;affijrtu'18abghimmoprrrst,./34445668hinssvwz'/14677789;adeghmmnqtwzz00568agkuyzz,,-.58899;cghmooqtx---.347799ccfghioopwyz'//0111334;bfhjlqqsuvyyzz,--.///012345566778cggijjkkmoppqtuuxyz'',,..022335abbfhhjjopqvvwwwwz',,--../001556789;bccfgggjkkpqqqvwwz----002479;ccfgikkkmpqqqwxyyz'',--../0012223445666777899;;;bcfhjkkmnptvwwwxyyyz,,.///01224566888;;;==abdeffggghkmppppqrvvvvwwwxxxz'',,-----.../////002233333444455677789;;;====bfffghhijjjkkkkmmmqqqqvvvwwxxyyzzzzz'',,-...//////001112334445555666666778889;;;;;;=========cdfffgghhhhjjjjjjkkkkopppquvwwwwxxxxxyyyz`,`012345678901234567890123456789012345678901234567890123456790234567901234567890123456789eeenaeeueeetrsoineesneslaariiatsinneerssudlaantaurlataootndasoiormrcuunuapeuorrsniosrlliiitiduiitltdrneltsodotdiuurocacrt'lulndsemesddnteadppmticlmpc'leaeoopvpsa'pi'cocrlpr'ctusplemamcc,fl.cniu,m,rpd.mmgbupolnsn'od.'mq,v'mech'dv,floun,daflq.lgsed'vnqatttsevisnqnb.gvs.du,icac.,tutral0grvrhtqvd,qhvrgiabsinug'fsidn,tq'sfla,bbphfyg..cjxmfbogfhi..empcfbugoqvbbdishhvtqnaf,hugcqiold.ghuhfbpmrotcmhlummpbegp,poqjie,ndldx'9rsqlj,0i-e2npq.'ltc.jcmu2,0jubprnyyxjvvxmqy.,f.fg,alrqnsay-hxojayjrhbxva,xhm1x-rc,.-udrhp-t.gex0osf-jjed.sav-huv-iyobpilaxjgo'pzr1qc0aummsnnz-l-negtj0bt5.uefeogov0ranp-2yky'2qxpn'9f2kyqdukf2uou2hkyfjli0c'9ho5.0vg9ahsmpo;yk0h1x,jmdchxy-tmcpevbkc120191ste'i,2x91dcv1m-,9;-kqo,ztar-2bqlqxfpn,vn2-3fi99cs41m2zmwgk'il';95tz'8dlo0tdinr4sliwbiqc1f.qgm'ek67,j'fpt36p.rinnwv'o8zh-1;wrsaiatl0jb.csum4;xsen7k3.acbuzsbms5v;5'eluoyykw5a2vmopun8jol5zwyds.7w;9c3r5zxdrmlipoxh68cr'udms9z-wz;kfvvdioinlak33;glsuuvlterc4jb1yfgps4zvkyg't,k6z38-hrbb2b.bhe'j23hd..g,ti-yp2/434wh-bq-cragz'byz4d,,.aiauz;/wj,xmu45'rvvaentvr6-f3v7451vp/0jk40;30/6868qytcopvvproj57;wz.,zsjmtmouvqt7;/099w/g7n.p1q.mm59v6--x,00fdcd'gcw-11/626j5hyqp.dv.h18xyx7571lzg0eo/-hk,g,p1j0b/-1770ky'h1'k,'nr9bk.d,gcd.cg/1;8gyfg782x;//8wfv4k34gx3gq'hb89;22wfh4wh2ygtuyf3-7263kmjygfh.p,fmw4502kzqqy/3483mvb34jxkw/k,bb36k469jw390kyf-9wq79k9z12d-8q;fjf'g',fk'ghbjkgjv779500z4=z=4ckp.2jx9wz9,bl7fhxhq'h'.h.dqil=//=4z/56/2657;k/=569;'bq069y5w28/18;w56w-2chq;xby-bjky-bqy-jbbqyfx7fweosv31;ww46=9xz-5;x/5856797kw1x480;236jk/669704z.34;kv6z/xyw;qfjxkwxy-gjqxyfkqwx-028;hy1357anpru==35878378;/235;k1467=348x=/2;wz13;kz/141`],`-105,98,-10,6,5,-27,28,1,-5,-1,-55,59,-2,1,-2,-17,20,3,,-9,-20,25,-4,8,,-15,13,3,,-5,-21,25,-7,7,,-9,9,1,,-5,-36,35,-2,8,-8,-11,14,6,-3,,-24,23,2,,1,-7,8,,,-16,13,2,,-6,6,-1,-1,-21,18,5,-2,1,-14,14,2,,-3,-108,94,7,-1,3,-10,14,,2,-5,-14300,4256,401,578,428,503,56,9,3,61,14,7,136,459,13,763,110,81,381,192,424,148,259,118,14,10,152,145,166,57,30,25,11,55,5,23,28,39,5,125,8,2,4,37,38,3,8,8,7,39,8,116,26,18,89,6,19,13,17,26,22,12,131,6,32,15,61,60,3,41,14,11,16,12,12,15,37,22,14,7,30,53,6,6,3,17,28,7,1,21,3,4,49,5,37,68,23,17,26,25,18,13,68,3,21,1,9,29,1,7,69,108,21,33,43,1,6,21,13,22,45,15,22,39,6,13,9,5,33,51,2,24,24,30,42,37,20,,10,33,23,5,8,7,5,,8,10,3,8,6,7,7,21,20,36,3,1,13,7,47,6,2,5,27,4,3,4,1,3,6,15,4,1,2,15,12,2,2,2,14,6,3,33,10,2,3,6,15,18,10,3,56,6,40,26,4,1,11,16,2,2,4,3,2,1,1,18,23,2,25,6,6,,29,6,3,8,,,13,10,5,10,1,3,11,9,1,8,3,12,7,1,2,3,4,3,3,1,5,4,4,,2,6,14,3,1,,1,6,2,2,3,3,1,5,5,1,7,1,,2,1,1,,10,7,11,1,2,2,1,1,1,5,4,9,3,9,3,2,1,,1,3,3,4,2,1,,1,5,2,4,1,2,3,7,5,3,1,3,,2,,5,,,4,3,1,,1,,1,4,2,4,4,2,12,,3,4,3,2,1,,,7,4,1,3,4,3,4,3,3,1,,1,5,,2,3,,4,2,1,2,2,1,1,,4,1,1,3,2,,1,4,1,5,1,,4,1,1,2,8,,1,1,3,1,1,,,2,1,1,,4,2,5,8,1,2,3,2,10,1,,3,3,1,1,2,4,2,3,1,,3,,1,,3,1,4,,3,1,3,7,,1,2,2,2,,1,,2,,3,2,,,1,3,2,1,,,,,7,2,,3,,,3,1,1,6,1,1,2,2,1,1,,2,1,1,3,,,,1,1,,2,1,,,1,1,1,2,,,,3,1,2,2,2,2,,,,1,3,2,3,,1,1,,1,2,1,,,,3,1,,,2,,1,1,2,1,2,2,1,1,1,2,1,1,1,,1,,1,,,1,1,,,1,,1,,1,,,1,1,,,,1,1,,,,,1,1,,,1,,,1,,1,,1,1,,,1,,1,2,2,,,,1,,,,1,,,1,,,1,,,1,,1,1,,1,,1,,1,,,,1,,1,,,1,,,,,,1,,,,,,3,,,,,1,,,1,,,,,1,,,,1,,,,1,,,,,1,,,,1,,1,1,,,,,1,,,,1,,,1,,,,,1,,1,,1,,,,1,,,1,,,1,,,1,,2,,,,,,,,1,1,,,,,,1,,,,,1,,,,,1,,,,,,,1,,,,,,,1,,,,,1,,,,,1,,,1,,,,,,,1,,,,,1,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,1,,,1,,,1,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,1,,,,,1,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":1.934591763226334,"LSB":.7435196151451142,"FSB":.16501630016727512,"HSB":3.136835936069157,"SFS":5.2763735400907,"LSS":1.0860789330507763,"FSS":.556680884408018,"HSS":4.899727647505761,"RED":4.98625547837756,"RED-WEAK":.6747743217756684,"RED-SFS":.9461750891847349,"RED-NML":3.1364157650376807,"ALT-SFS":3.5763514917524937,"2RL-SFB":7.12105806644005,"3RL-SFB":2.1114852807514835,"FLW":66.60779178754919,"HLD":6.316442391021255,"FLD":28.629322493038458,"RLD":23.205394591392846,"POH":4.630401996921448},"iqrs":{"SFB":.7704423633411068,"LSB":.6991367626768905,"FSB":.2146493937802957,"HSB":1.5960733080182168,"SFS":.8229264648265557,"LSS":.882726633916689,"FSS":.5266221787247811,"HSS":2.1139439083931206,"RED":3.450961482029018,"RED-WEAK":.45254610719933763,"RED-SFS":.8489403314864544,"RED-NML":2.3550480384116943,"ALT-SFS":.9771062111279067,"2RL-SFB":1.6445839605477506,"3RL-SFB":2.124254282374178,"FLW":4.029770015211767,"HLD":8.777290453097457,"FLD":14.395849244109023,"RLD":8.545032664670195,"POH":2.687026774524956}}},"words":layoutAnalysisCorpusTable(`de la le et les des en un du est une pour dans que il qui au sur ce pas par plus avec qu son ont se été ne on sont mais cette aux nous sa elle je ou ses fait être deux comme après tout aussi était vous leur avait ans ces ils même faire depuis si bien avoir entre lui encore pays autres selon très contre sans ai avant où tous également cela peut année ainsi lors trois sera dont donc déjà président leurs alors monde notre plusieurs france première fois place ministre premier autre personnes soit temps dernier années mois toujours fin ça sous peu nos non état projet dit gouvernement jusqu moins va grand nouvelle nouveau quelques notamment ville vers vie là faut équipe groupe chez doit ailleurs me début cet partie jours dimanche cas jeudi millions déclaré côté quand face lieu mon prix pendant cours grande jour beaucoup compte eu jeu pouvoir seront quatre reste sécurité travail avons certains homme police situation voir car français part politique vendredi étaient elles euros centre ici jamais près suite toutes annoncé aujourd enfants hui mardi rien eux aurait jeunes niveau parti toute conseil mercredi prendre santé famille guerre lundi raison saint an dire suis aura devant afin match paris saison semaine sud celle celui ceux ensemble membres pourrait dernière région service soir trop votre vu avaient chef cinq histoire pris rapport chaque jeune point samedi deuxième gens loi mettre heures mars moi tour août ci club dès film général mis nombre porte pu public russe décembre désormais janvier mort nord bonne octobre puis action ukraine ensuite israël moment retour rôle sommes tant aide grâce mise services société joueurs juillet nationale demande novembre personne points septembre bon devrait décision marché rue titre chose défense entreprise maison mal quant québec aucune cadre droit enquête explique hommes mai occasion passer période ancien environ justice presse affaires aucun autant dernières effet indiqué ma manière matin mieux partir passé peuvent russie secteur série vraiment américain coup doivent sein serait surtout travers unis but derniers juin juste ligne nouvelles parce parmi plan production question armée belgique canada exemple nombreux permet petit plutôt quelque europe février heure loin malgré national prochain savoir seulement troisième actuellement appel directeur possible tête afrique cause cependant ordre rencontre agit autorités départ entreprises journée offre scène semaines site souvent tard veut accord haut long ni quartier quoi rapidement seule toutefois communiqué eau jean ministère terre économique états capitale certaines feu maroc milliards organisation qualité recherche six système belge besoin cinéma connu dix durant femme mes militaire nom tu vient aller choix corps femmes grands nuit permis programme publique responsable seul sociaux terrain voiture chambre direction finale majorité opération parler projets trouver avril bruxelles choses cour formation population prise réseau semble taux via vont véhicules abord développement faits font genre lorsque parents premiers sortie victoire ajouté arrivée ayant base davantage données dû finalement indique mesures nouveaux or ouest parole pourraient pourtant sujet venir vue école édition annonce comment etat films internationale longtemps montréal mère nombreuses problème rendre route sens sept suisse autour différents fils informations km maintenant mondiale ouvert produit produits père total victime vos événement campagne crise derrière découvrir enfin important mer mesure objectif présence succès the tribunal union victimes visite économie activités affaire air armes attaque bande bas création culture dollars donner dossier emploi ex gaza générale hamas hausse international laquelle ligue meilleur minutes mondial perdu pierre risque souligne soutien vidéo village zone œuvre américaine avenir charge conférence coupe créer demandé européenne fort marque mode musique médias parquet questions sait vivre âge assez contrôle cœur date enfant gros main maire nature nouvel outre peine reçu simple sûr territoire trouve éviter accès aider avais communauté course droite droits environnement espace festival fonds forces garde gauche grandes intérêt jouer matière met parfois pourquoi prévu relations république réseaux allemagne auprès carrière combat difficile différentes hôpital livre mètres passe pense petite pouvez responsables rouge salle terme écran association chine conditions conflit devenu donne donné entrée estime forme habitants idée lorsqu objet obtenir of origine poste prochaine retrouver réalité tel valeur version voix affirme ait arrive art belle changement clients commission confiance contexte demi doute décidé er familles façon gestion huit israélienne joueur midi particulier personnel plupart politiques prison problèmes procès présenté répondre résultats tandis utilisation élections équipes étant al chemin covid croissance emmanuel fille force fête impact intervention intérieur jeux lancé lutte macron mandat manque mission proches propose présent rendez réalisé réunion simplement social sort tenu université élèves énergie algérie appelé commencé commune compagnie compris concernant danger domaine etats forte instant juge liberté liste mi neuf nécessaire parcours partout permettre position preuve processus précise renforcer rester secrétaire soins sol tôt villes vite époque étude activité assure avocat chacun dessus européen expliqué faisant fonction fond image information message moscou partenaires proche russes réponse source train travailler van écrit éducation électrique acteurs agence ajoute avance citoyens confirmé engagement espère football inflation locaux marqué propre précisé présidente publié raconte rendu récemment stade violence véritable évidemment afp argent arrêt assuré atteint attention bilan budget camp capacité classement comité demander devenir faisait figure française gagné groupes haute membre michel milieu morts mêmes numérique paix passant pompiers port pratique protection prévoit reconnu revanche revenir régions réussi tels texte travaux trouvé twitter type téléphone étudiants affirmé analyse arrêté atteindre attendre audience besoins blanc blessé bureau buts carte communes concerne condamné contrat entraîneur françois frontière gaz images initiative institut mouvement moyen moyens noter offrir parle passage peur plateforme pointe porté premières prend puisque rappelle réforme soient soldats sortir souligné star transition voie voit étape accident achat agents amis améliorer artistes assemblée assurer augmentation banque championnat chefs chiffres civile communication comprendre compétition côte difficultés députés employés envers experts facile fans fut gagner internet lequel maladie marche mises onu parlement particulièrement pied plein presque propos quel siècle sources soutenir telle tient veulent violences vision volonté étrangères américains anglais baisse bord bout candidat certain chance collaboration compter continue delà devait département expérience fil forcément humains jeunesse lancer langue locale modèle montré obtenu opposition palestiniens`,`-10978,4719,1208,1216,53,513,278,384,224,106,2,158,311,155,58,33,73,181,161,21,64,15,122,95,22,7,25,13,19,77,16,3,58,54,1,20,65,18,9,,12,7,1,23,19,4,11,11,2,2,4,5,2,7,1,7,3,14,19,13,3,3,10,2,4,3,4,2,6,1,16,,3,4,2,2,3,8,1,3,1,2,1,,2,2,1,,5,,1,2,1,1,4,,1,1,2,1,1,2,,1,1,,1,2,3,1,1,2,3,2,,,3,1,,1,,1,,2,1,1,1,,1,2,,1,,1,1,,1,1,1,,1,1,2,,1,,,,2,1,1,,1,1,,,,1,2,,,1,1,,,,,,1,,1,,,,1,,1,,,,2,,1,,,,,,2,1,,,,,1,,,,1,,,,,1,,,2,,1,,,,,,1,,,,,,1,,,,,,,1,,,,,,1,,,,1,,,,1,,,,1,,1,,,,,,,,,,1,,,,,1,,,1,,1,,,,,,,1,,,,,1,,,1,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,1,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
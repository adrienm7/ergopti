function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`fr_autonomy`]={"chars":layoutAnalysisCorpusTable([`0123456789 estnairuoldcpmév.,q'gfbh-yxàèjêLzCIDNMJES?PK½çAT\xA0k:FBOU«!»ôRVûQ()HîâùG;ÇÀÉ/YWwïX<>@+"[]Z=_&©ä`],`-143,16,,79,15,-26,31,-33,33,-3,-51745,14243,17273,583,269,382,383,712,1111,1821,2079,3568,464,1252,485,1069,2036,655,26,205,169,642,25,248,99,279,573,108,43,122,40,168,58,13,3,112,89,9,32,8,12,22,13,5,4,8,19,11,32,3,29,5,2,3,2,22,1,2,,4,17,,6,4,13,2,3,14,7,8,4,2,11,8,5,2,1,2,,,3,1,,1,1,2,,,1,1,,1,,`),"bigrams":layoutAnalysisCorpusTable([`111111111122222222223333333334444445555556666667777777788888899999999es tee nl dor on, atqiauer  amuti.ncnilrst uiue  c er aaatpsiuepvispileo  ruiouson scé trsecmnalpàdvéenldrt-ap en s'lrvlaadmscém niomvo'dn igésblcih mdffdu u'tueuéaéor xthtia oêettcfzaugbon 'Ir prasc  jmn'ecdi LuhNiuèrbe dgliérsin?op urfpy ½lsm bnrimnspêejtyre Knptaimorèggbgcps fnoJgçDué chv'Mhééuré b nélèCndvérc.éiéixe! yC-oULhjlp rl yrC-fl rCQFrs é Pa  afisLySajx:gi u\xA0 'izéxEneliècfbô-t.chu-efgrVabou Jlé n\xA0-cdjvao Tb-tyEJRrafuuaepr CADPyyx'suOè  Mgl-ahotîùBeéIdo)EPexO;nçx'axûKLhls»éruô-ETbt 'ks-BHScéDmsPggmx0ASxé0yÇ Saknssû-hmyMdooèHOTz0eefh2ABDFMefjlpè-ceenoÀ AEFLSbeimuu -2Sdilrryz\xA0û LMNTgkoyyyyç-BDPRnnorâ BCDIdekstàè1Aakàé)07:TVghlnpqrz  -kî '--1FShklnÉè  '-7:DEJRScccdemnnottxz««»â ')4CNORadeeguuu«àé(-.AADEMSSTVcegimstuv«û (-..1:ACDThmry\xA0«âéé(----..035:AGIWlnoprsszzz«éêô'-...57AEGHMPSceffghlnnoopssx\xA0««èê'(-.1135:ADEEGMMNVYccgiilorsv   '(,..0479AABEIJJYaaabbbhhlmnnoppprttuyâèé      (((((+--267889::<ACEGIIIILNNNNOOPPPSaaddekkllmnnppsvvxz\xA0«««««ââéô'((-------0000011236::@@AAAABBDDDEEEEEGGGHIIIIKLMMMNNNNOOPPPPRSTTUXaaabdddeefghiikllmmnnnooorttttxz\xA0\xA0«««»âïï        "'(((((,,,-----....///0000366899:<=>AABCCCCDEEEEFFGGHHHIIIIIIKLLMMMNNOOPPRRSSTTTTTUUVVWWXYZ[aaabbbbbbbccdddefffggghilllmnnnppqssstttuuuuuvwwwwwxxyyzz\xA0«««««««ààèééêêïï        ""&'''''''(((((((++,,,,,----------..../////////0022344455566677899::::<<?@AAAABBCCCCCCCDDDEEFGGGGGHIIIIJJJJKKKKMMMMNNOOOOOOPPRSSSSSTTTTTUUUUVVVVVVXXXXYZ[[]]]__aaaabbbbcccddddeeeeeeeffgggggghhhhhiikkkkkkkkllllllmmmmmnnnnoooopppqrrrrrssssstttuuuuvvvwwxxyyyyzz\xA0©««««««««½½ÉÉÉÉäèééîîïïôùû`,`012345678901234567890123457890123890356780145790134567903457801234678  d snltepenesu  cieutnrr ae eeie soesaaerqnnsumnettirurtaatltmoeroro lruvo  iiimdfsh iééa.taovle aot,ciiso slàcaéua'taulc'm,ieobimcpileunocer.loaqajioiaévgxi,'zlcpssrC uesvgLttxt.uo bdrrpéIulcNpdmpr Deugév rdJeaoogcrmiah iéèpnéf' biEpgfu Mus'bSa.uaé½csmiohl.pPy,é-dbêg,saneéltqKeudeuaoblAciroay,nmè.FoTfgqmevsévvé.d,mépf êsacynaéu.hyyèOepomr,Bl'uoê-UaVrqQçyupy'ai.ai o.(é?Rhx-ftnq-t-t'éstiê»kuftgltfofufo2'àq1ç!dè,'uî-Hojvè.taoqj gj,\xA0 b«huea,payf,nc-kolyê-nùôt idon.q lo?,u -o.êçctaièc? bô.llseéyGà meoiaqui \xA0e èèé leej0éaÇohirçûrs,'teè olorre52qs  vIaBij.àmègpô)y\xA0û »pxrott:us-êÀj.'ûzg-\xA0n,: .uéehmDvcmorune'lekèj?c:r., geeh?-n.cza,é,: 0aehtrjy ûo3Ér,n½Oaà acrlhêtv,?Ab)2éyoéu.sâ-!,?ze'\xA0-aBO,bWB. iahiem;»ghkyJ.iLo2hs.uêhpua,çs?nnâzèLlzM01C:1fr Emy!-CMt?hlMUYfpu1::3teIad!xêâ!).zéC\xA0vmIH0Ee , fremim\xA0bêû.-?hl,hç;èo;AEqcHpun)e -9nu.Na.Péiay½,!\xA0n.k:.06ââq»,6,:::Tmahciu ?xïvyâ.ô).myï,.nç!:??gd-457<>YVbcnsn3E,..-: 47 iéDu,AmsA'CSiKMShuA:oy\xA0h.ufp+b»âôd-êu\xA0TINPTdlm!n«em5BCOPhq26789,-:,:58fu,AMg uOTrSXdimNPéu-MVd.à EcUgu½:D GITITOit,a\xA0ém:dv1w,\xA0shké!â-x):@awîz)@mzq!H» SV.ndl"'9XZ[w\xA0.EGOPRd02c89Tgé)47o/0l-.34- - .c/m1;LPE-ADRèGRcpei Iamé.?NXr\xA0e .AIu D.bAMYaUy)AIPôLruéCiTPéT!k» ,-.½èê1D?two-tè/âêl;;vû:+xô-ûbkl»cp»>\xA0»èï  -eio;\xA0dw>u0HUachp\xA0!?b);lnae!&8;]©èôCL ,.Udf½É3CNStuvim68dis147AFILNVy9DOi15Labcegn/\xA0@be,-/)D\xA0,/è-»a)aabef2lip01?XDl )BISly:Vy-MT)CMioA)DPp,-.é ,io)CTl-RGNSkoùvy) ,/Mé 8Lyé ./P ,.DIr-.Iè,u a )?ov)/3è0cîû)-P)=jk"/9MO]k1;-:Lpyä!:Dp\xA0)i-Jbnty\xA0»-:_bkô)v\xA0½û/;=]:?Sz:?g-):;h»"/[]j;_l:;Oq16ôan?è!bièilD FQRijlnoilcgnpnz»âcmsv ,m`],`-12,4,3,-1,,1,2,-11,11,-4,-28,29,3,2,-7,5,-4,6,-6,5,-6,5,2,-1,,-1,2,-1,-1,,1,1,,,,,,-1,1,-25,24,,,1,-4,4,,-1,-1,2,,,,,-1,-2,1,2,-4,4,,-1,-1,1,-1,2,,-1,1,-12968,4364,2034,392,979,141,448,264,7,42,53,17,329,49,345,69,92,5,91,34,72,105,62,56,5,8,38,114,235,53,110,185,37,27,25,30,32,43,24,23,22,24,5,9,36,2,18,47,36,1,78,1,72,44,,37,49,18,3,36,7,25,2,10,10,18,6,11,8,1,9,2,5,3,1,55,5,,,50,34,24,9,39,9,6,1,12,4,2,20,3,2,18,2,,12,41,13,3,,16,3,6,4,,,29,6,4,4,6,28,2,7,2,,,15,9,1,41,3,34,16,7,3,1,6,3,4,6,9,8,8,5,,5,1,6,9,7,17,6,6,6,10,1,3,2,4,7,9,3,,5,2,3,3,1,8,8,1,10,,6,,3,4,10,14,1,10,6,4,5,6,9,2,5,1,1,1,2,14,2,8,9,1,1,2,4,,1,,1,3,,8,3,6,7,,,7,,3,2,1,1,1,3,2,1,,,1,3,2,3,1,2,,,6,,1,,1,,1,2,1,2,,3,1,,4,1,1,3,2,3,2,6,1,,5,,2,,3,4,1,,,1,1,1,1,1,,1,3,3,,2,1,2,3,2,1,1,2,4,1,,1,2,1,5,5,,,2,3,2,1,1,2,,1,,1,,1,8,1,1,1,,1,,1,4,1,1,2,3,,,1,2,1,1,1,,3,,4,1,3,,3,1,,1,1,2,,,1,1,,1,2,2,2,1,1,,3,3,,2,1,1,1,1,1,,2,1,,1,,,,,,1,,2,,,,1,,,1,,,1,,,,,1,1,,1,1,2,,1,,2,,1,,1,,,2,2,,,1,,1,,,,,1,,,,1,,1,1,,,,,1,,1,,,1,,,1,,,,1,,,,1,,,,1,,1,,,,,1,1,,,1,,1,,,,,1,,,,,,,1,,,1,,,1,,,,,1,1,,,1,1,,,,1,,,,,,,1,,,1,,,,,1,,,,1,,,,,,1,,,1,,,,,1,,,,,1,,,1,,,,,,1,,1,,,,1,,,,,1,,,,1,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,1,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`1111111111111112222222222223333334444446666667788899999999 eden  eqlir asu unonlee ieumaeole ee e t  tioetu   s a ecscoplta  td sueesi dmps tr is erscer   nteietneooai ssta e upqert  otc,eq nvao  épetts  dea nu vorncml s pues tesbt rnai astnv tuiotca saeateoaeaenu't iirrtuanIitit'eles'orfè st mosousns c.ué capucp  tiitéenne,aet vcns s,psmao.ma,aiss ,u½benndii éaeêeee rlaimyKannsglivàae,ms ,m s.iruopsiêNné ,e clroralslsonstsa ps jlo  Lreudqil eé iprrurténtm aeeèdnnosaprtudfgmnrmars Jrulrué ade epursijmrbrsein  villrnv lnn enprdirsu ,ttcd'aéeloèDilmoegirars  ptêsu annslorilttaeeintut'orsttuuu'dinnps.ains'aeirunar  eloru.dinrrv l,aioprlooorrrt ?achuuinoé dnoru,elst aelorrtuéciopt 'elps.ov,dioscrdrtaimntyaortucelllnuacelottv aaciloafiu.aei eerrsetu cdfhmçé nnptà,giLfiilnnrs né'Cahnnprrséé   Lcstaet 'fgnuv .Faetddhru   emstuvéé  ,afiijmmmmuuv,-gltt aceemnpv  aacceinnr dgpé Meelmpréafilnossuu  -.eilmnrtéaddeilmnnr\xA0 elnprsbbgmoouuxx ceirstu -pt !ceimnruvaaaeeinr  Cacegimprsuué  elprr 'acefinrrstt ddioà  '.afns  hinooprstttuv  ,-Peeiinoptué .cilnorrrt -.ccdgjmnrr  adeelnnruàéé.ceprstà aaciilnoorrtv 'aeimnorréé   Cenort  bellmorssssz\xA0é   ,Naabccdddgiilnnnou '-.dfnnorrrrrrsttè  Eaabccddiilnnorrvé dehiisstuvé,Macddlorrrrsà 'abchiiinrrrstuuu accghrstuuv -.SUVaadeeelmnorrssttyyéé -Jaaceggilmnoqssuy  Uablrsté  '-.Edeiiijnottuuuvzééé -.OTafijllmpssvxx -cciilnorstuuvvéé   -CJQaaacddgiiloprrrsstuuééé   '-acchhillmmnosssué  bcdeiilnnossuuàéé   ',Eaaaaaadefiiiinnoortux--Cahhiillmrrvé aacdeeiiiijnopsttuuuuyàéé dfgghilnnnoprrrrttvvzé     'aabeffimppprrrrstttuuué aaabchinnoppqrrrssssttuux   -.Pabccdffiiillmnnprrruuuuuvvx   'Bbbdfilmnnnooprsuuuvxàçé  ''-aacdddeeghiiijllmnnnortuuzéé 'Iaabceeefgiilmnnooprstuvà  CHaaabeeeeilnooooorrtuuuvxyyçééôô     -abccefhiiiiimoorttuuué   ''-IMaccdhiillmnnoprrrsstuvxxàéé     -aabccdeeefgoorrstuuuÇé      ,-PTaaccddeefiiiillnnnoopsstuuvèééé  ,-BDaaadeeeghhhillmmnnnoprssstuuuuvxé  -.Raacdeeffghhmmnnnooooppprruvxé   'aaaabceefggiiiiijlmmooppprrrrssuuuè   ,-aabbcccdeeeeefglmnnnprrsuuuxzàé''.EKSaabbccdddddeefggghhillnnnnnooooooopppuuvyzzzéé   '-..0FLOaaacccddeefgghhhlllnooprsttuuuuvvxyéééé     '''aabccdeeefhhhhiiijllloooopprrsstttuuuuyé    CCDaceeffhiiillllnnoqrrrstuuuuuuvzà    'Laaaaabddeeeeefghhhhiiiiiilmmnnoorrrrsstuuvxxyzàéé       ,-AHMaaaaccccddddeeeeffhiiilmnnnprrrrssssstuuuxyyzzz\xA0àéééé    '-ACOaaaccdeeegghillllmnnnpprrrssstuuuvxzééé    ',DRSaaabcccdefhiklmmnooooooprssssssttuuçèèéî  '-LPPSaaaaaabcccddddddeeeehhiikllmmmnnoooprrrrrrrsstttuuuuuvàçèéééééêô    !'''),-..ABCDDFQaaaaaabddeeeeffgghiiiijllllllmmmnoooppppprrrrssssuvyyééû      ',ABBCCMQUaccccdddefffgggiiiiikkllllmmmmnnnnooopprrrrrrrssttttvxyyyééééê    '',---.:ADDLMSaaaaabbcccccdeeeeeefggghhhhiikllnnnnnnnoppprrrssttttuuuyz½éééééé          ---:EELNSSaaaaaabbbcccccccdddeeeeeefffgghhiiiiillllllmmnnnnnnooooppprrrrrrrrrrssssssssstttuuvxxxyz»Éââèéééééî         '',-0ADLMMNNPQaaaaaaaaabccccccddeeeeeeeeegghhhhiiiijkllllllllmmmnnnnnnoooppprrrrrrrrrrsttttuuuuuuvxxxyyzzèèê         ''(,---.0::;AACEMOPPTaaaaaabbbccccceeeeeffggggghhiiiiikllllmmmmnnnnoooooooooprrrrrrrrrrrrsssssttuuuuuuuvxxxxxyyyyzééîû             ''',-.0057ACFKLLOPRSSTTaaaaaaccccddeeeeeeeeeeffhhhhhiiiiiiiiillllmmnnnnnnooooooprrrrrrrrsssssssttttttuuuvxxxyyzzzàééééù               '')---...25ABCDJJLNOQSTVWaabccccdddeeeeeeeffgggghhhhhhiiiiiijlllllllllmmmmnnnnnnnnnnnooooooppppppprrrrrrrrrrssssssssssssstttttuuuuuuvvvxxxxyyyyzÀàçééééû          (,----...012AADEIJLLMMRSSSSTVaaaaaaaaaaaaabbccccccccddeeeeeeeeeefffffffggggggghhhhhhiiiiiiiijjjkkllllllmmmmmnnnnnnnnnooooooooooopppppppppqrrrrrrrssssstttttuuuuuuuuuuuuvvxxyyyy\xA0«««èèèééééêîôû                   ''''(),,,,----------....37;?ACDEEEHLLLMORSSSVYaaaaaaaaaaaaabbcccccddddddddeeeeeeeeeefgggggghhhhiiiiiiiiiiiiillllllllllmmmnnnnnnnnnnnnnnooooooooppprrrrrrrrrssssstttttttttttttuuuuuuuuuuvvvvvxxxxyyyyzz\xA0«»½àààçéééééééêêôôùùûû                 '''(,,-------..1112557::?AAACCCCDGHIIJJJKLMPRaaaaaaaaaaabbbbbbbbbbccccccccdddddddeeeeeeeeeeeeeeeeeeffffgggghhhhiiiiiiiiiiiiillllllmmmmmmmnnnnnnnnnnnnnnnnoooooooooooppppprrrrrrrrrrrrrrrrrrsssssssttttttttttttuuuuuuuuuvvvvvxyyyyzz«Àààààâççèééééééêîù                              !''''''''''((),,,,,,,------.....0011224::ABCCCDDEEEEEEGGIIIILLLLMMMNNPPPSTTTTTVaaaaaaaaaaabbbbbbbbbcccccccccccddddeeeeeeeeeeeeeeeffffffgggggggghhhiiiiiiiiiijkkllllllllllllmmmmmnnnnnnnnnnnnnooooooooppppprrrrrrrrsssssssssssssssssstttttttttttuuuuuuuuuuvvvvvxxxyyyyyyyzzz««»»àâââçèèééééééééééîôùûûû                                              ''''''((())))+,,,,---------------------......0001112223378:::;@@AAAAABBCCCCCDDDDDDDDEEFGGGHIIIIILLLLLMMMNNNOOOPPPRSSSSSSTTTTTTUVVXYaaaaaaaaaaaaaaabbbbbbbbbccccccccccccccccccccddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeefffffffffggggggggggggggggghhhhhhhhiiiiiiiiiiiiiiiiiijjjjjjkkkkklllllllllllllllllllllmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooppppppppppqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssttttttttttttttttuuuuuuuuuuuuuuuuuuuvvvvxxxxxxyyyyyyyyzzzzz\xA0\xA0\xA0«««»»ààààààâèéééééééïïôôùùûûûûûû                                                                                 "''''''(((()))),,,,-------------------............0000001111111112222222233345555677777889999:::::::::::::::;;;;;;<<>??AAAAAAAABBBBBBBBBCCCCDDDDDDEEEEEEEEEEEEEEEEFFGGGGHIIIIIIIIIJJJJKLLLLMMMMMMMNNNNNNNNNNNOOOPPPPPPPPRRRRRRRSSSSSSSSSSSSTTTTTTTUUVVVYZ[aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbccccccccccccccdddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffggggggggggggghhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjkkkkllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooopppppppppppppppppppppqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvwxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyzzzzzzzz\xA0««««««««««««««««»»»»»»½ÀÀÀàààààààààààààââçèèèéééééééééééééééééééééééééêêêîïôôùùûûû                                                                                                                                                            !!!""&'''''''''''''''''''''''''(((((((((((((((((((((((((((()))))))+++,,,,,,,,,,,--------------------------------------------------------------------....................................///////////////00000000000000000000000000000000000000011111111111111111111111111111222222222222222222222222223333333333333333333334444444444444444555555555555555555555666666666666666667777777777777788888888888888889999999999999::::::::::::::::::::::::::::::::::::::::::::::::;;;;<<<<==??@AAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBCCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEFFFFFFFFFGGGGGGGGGGGGGHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIJJJJJJJJJJJKKKKKKKLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTUUUUVVVVVVVVVVVVVVVWWWWXXXXXYYYZ[[]]]__aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbcccccccccccccccccccccccccccccccddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffffffffffffffffffffggggggggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjkkkkkkkkkkkkkkkkkkkkklllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooooooooooooopppppppppppppppppppppppppppppqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvvvvvvvwwwwwwwwwwxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzz\xA0\xA0\xA0©««««««««««««««««««««««««««««««««««««««««««««««»»»»»»»»»½½ÀÀÀÉÉÉÉÉàààààààààààààààâââââââäççççèèèèèèéééééééééééééééééééééééééééééééééééééééééééééééééééêêêêêêêîîîîîïïïïôôôôôôùùùùùùùûûûûûûûûûû`,`0112356788999990001122688880134780013890555591603311123478dsentlq ueteci rlesnea  uo sentue purenpies eu,rnpsà lnamo enol tcdeea n.s,snaea s eplov  eo adrrta r é  mniqm  eup éirulsemtn,t  udcavutita  otsdunsd xfou ohmusudlez.trr l canvnvns tee rtnehin icu nc  indvusirtiier  lseereueseilearNs Iar its ano 'rft reeremanlt t tm rc.seittco e agi es pe  a iurl ½'engebamrssnaenvoly ,dersso rr otj êfe m,tieictoatr  loaoréuea'ote  qlLe loumcle st'uè p sono i  ietipDr rsootia oe tooemtéuco Jeer'tt,b r m rletseaeio  dsavesei  aa .dKrdltiméinM ouaeacrlqumoc pr ult a bos t tmr eeem.ea urnunc erénri ecsseifaaé  tgs aui,oa ièCaxisc  elomoiao nesutoinr ioaê vtenrt'cpiinra  ceiibcr'n airee uo riualt ri 'nnuers él i a tmsiler ioaiihv u éej lut'grasd tm jmr npue seeoabachdsi   e aibl,ageot  eauaiéaguicrCacereh t gaii seF onreeeetsCLapeci i.sCy  i sueepudeo  alerbql  asloQçdrhoct emaéeetUa r mpe  fmiop'uetné  rnuiir nlaivt.edti?bz se aelrips ' pmof êe rp toc uxtpnopemprln en s'lamémipipbr Evnor éSorator adaiéciocl Poé ufveaeonénrpi aiêvrLg irnunn np-rei.rm' l  eahm  eunea'ceet ans'isia ct ixlé't amtadveobtgiarsatl bqbeo qfjool déiVnliièomd ioé ! ejs onre ' ,énrté fir Ja  'é id inpvéi otcin cjeiir r isncsi frnybnouéoip a uiéacaeeqi eataro.cng uésécltp,eèie éi seTc ino balnsiifcdfauosaslsE acgcreefiieuu'ep,funto oiscééy  ténelxacg-i',ie ccdJ  no.eéeaipitte iP hrstléurpèivee vMRnêe'u cfioéinvéloosssy-as mmDOdavthuaoveéaéçùpsé losaa'n-s'esyei v  pmoti lbgnptîigeaaescepq re,dthtay reuomraeAjmée?vaprè'iueehodijés  gaéieee   iuihaeev ôei-tEPgghê -rpircoaiuceiya té'ixnB lpaaareiituu gi?ciiiufr Iné .oiociuiiosvaiacoeartciiilio ELroiireogiéceélyoitlmmi  olaleà mmieiilroa  ge ééisuuôe'p arOéncraq  muéeè p cbnsieabé DKei lml lrxnlgblmrtaérdlmop.eagslt2fovv vieusfn mnrsbbsé a ercSShah losiléagé ào v-pdgo ir é é ss -Halmnsoil'lpvfrftlsta rsarPabtvÇ caenrlt 'psu  crcegovnsapçudxécdsvBs  oecdlu txnaou etaéasuuaamuûe  eprttkm  ouy .xxaiè,ieé'duprruaetoé'ot ortabcpçurnvrenaacosoèimdphis  nvao.rrlTai   yes cké  fu\xA0aiouegnaié'ssv   tai sainuerat 'iounqearéai  e'aceninrsttuoou dae  -coAFyée  5Biugmrcii érsfaayééooyolséettu brsiuat fjl ACMSaaa dseéirsteaioufnrà iécipûllsscé-ai mnt  LTbé'eauaj\xA0eee fr lsé dyudmpai-fiptêu  DFdÀa'  dpuaaû  atzateiyè bdflleboorcncdtycueada.ce,  m ASScgk cvoébclractôeoué .:cilyenéiaacéidilt aacé cdr op  e: agmvDNTte lerinuuéé nuema  aiuogitah?gy -ihegrit aduBhpuh ,o'gssairég2airDluéubcioppéi-.acit heéacnst éé ualorrssuutetu rsèéé)rtueedliaeeiècocdia deeluéfé?uu cirse,atfgtuvtt:EPa aho, l  uIoeoru gllpsuio  st.iiéedmpta aaaryoppqgjl asyèaceuepuypace ft .2ATge cereoeunî 'ik aéeilsailabexé ,looé'pséiiuénrueebdeotyyy\xA0hooéa prsddnptHMRtué clà» p'o'icnuuyças hikt   ilnurhléenoégsatu''s\xA0çèêiertaabft  aecjpé-ucefgnr,1?FJOSch½jns xyoeatbllnruiio  aortâ ee !actvfluntai adgsghiiàè,p?afgstgmptirt   losuvèé 'efptuééiuylma acp ,tbcs bgnvn  CDRfttÉBu  :ui'aeooeu  ghinnsyl  aoouis -.;dgnntouoooèflttui 'eiiuàéaei agiéégmuapu aadeeloptu iio  bgtti  e   ogvt (ENSTVtéooL   d 0 0 huasêueeaddeirvlrr ,luéaglprar loréai?bcpslalmubimèdksébffimrrtu    aadeiu\xA0éûacny\xA0ahaghiklxé   ii  aé ovtr (1AACORSSbhéaeé p  07)siaa''hrihorucfjrsyeehh e  --clnpru aaooré -abgloséeost'i dddgéclnsuué !adeo\xA0é '-cipé .aosy nvé   as    ?dpp   (ADEGVaemnpr»ii  Ub  C47fioi'o'auupraamséctué  u-mnrryzerotuéaaeeiu gmpvxa    'acet beé !aceefsttu mnnryaaeeiué  abbioruê  !---afhiiué .o\xA0âabryééeéé  ep  mna  u bfpr  2GMPSWffM 0Hst eu 0.pt.fleaomooeemtre cdgillmnsszzié.ahiiors m  -ddinnuy  illêû ilotté-eèééé -efguuu'au e?aituéemnpé.ffjkltvé,-cdfgimnnphhrttuçéê -celoué  ;ié-aeoé  ceiprrrtxzié a  -e;JLOgqs.ghictmr   (3AABCEEGMdguz««Oaehl.      MYajrtuv 2Ep0,  u.e.nuo'aiiréaeeea   cdlmnnprrsio eu½é  ioruèé    2dfprxs,aaiirimté  !-acemnttzè  aaeimoté ab  ----cgijnottelprtvvxhoé  .insuéé  .eu    -.hhtuuyô  eelnnnré.aoouceip   a éCB u -.a abglvétvtt  tt    (111EIJJMNcorAhoq »  emnpr,6.7e -7    Tlueeoréae c'iuae.re   ?chmnrttaiosuuuvéé  eikloo  -iiou     cdilnstu\xA0»»ççaffé.aeuioéôccelmnoorxzzèaalyèéaiouuèé  '-aaeefiimruzébbdfhlnnrst,nèéé -aabefimmosstâèêû -aaio\xA0 !:aehiiiruè?ablmprstaiooè-?mnp .E     goug eejoptt   (((((1CDGHIINNNPVYbcimmnpr«é HIOhiiooouVn          3stv    n,0 ..0  1loahh'iDNhnntee,Ins'aeeaooSeiouaEhhhoo  dfhjmnprueeiostâéé  achkoooéé .eè  --aabffmnrsss  ilrsaegrstuè ié.enoprsvxé' e ')aaeeouuàé+apsé  abeggisuvyè.dllpstv hiit .gopstç   --:dehiiioostuè  '-ooosuèéabbciilosx-uuèê  o   arsé ezCM   cmtuds  !.aabilétt  lt   ((--.11125AAABBEEEGHIIILLMNNOPTUhilnpu«««ééAIaeoâbps    n         5BEObcddellooppq    11  1.7: ,. : 5  3 fu,gimneu.aaré OiiiruénxrPréu -IMdAiiuàPaa½éé:DMaarIAaaiouEOaehhtoo, bcdddgghllpu\xA0éïaaaiiimrr   .aaaeiiksty\xA0\xA0èééô   '''--:aadeeiimuy\xA0éé)),-----afhllnprrssuxyzz    ,aoué ggiilnnoostu\xA0ééé aaatuuéabccdddefhlmttz\xA0èé''eoou.elué  !'eefgiillmnnostuèè -.beimxyyé       -:@aceghrttu\xA0çé  -bcgiijlmmnnooprrssuvyyîï  .iosstâè    abcfgikkopppsttuuuyzèèéééé    '))--aachmoott\xA0èé   ''@aaehmryyz\xA0   bcdggiilllmpprsxairr-.aeqt  .cemnt!aoz\xA0CHTABM .    --ls   lps\xA0dlln     ltt  (((((--0111122367<ACDDEEFFGGHHHIKLMNOPSTTTUVVWWZabbcdgglmmnnopprssvz\xA0««««««««ââ.AHOhâéOclp       c    89CPaacffmorttt     ..027op -018: ,-.1247:    .56619:  8::. .19:::03:c      /01222279       m;   ALMPcmvEIIIIaaor-ADR  .uèéGNRSXcdimnstuxxxai INum ?ANmmnnr'aeo. '.eAEPaaciCCDaegiooouKbh GSThilrYeeeioé'TUaaeeptuuyAEIeioôLreiéPéT    !--bdfhhiillnnopprrsttuuuvx»,-.aiooy½éê 1Daaeeikorsyè     '?aaaeeeeiiooruv   -abcddeffiijlnnossuuvvwy\xA0  .ortuuuèé   aehiinstâê    .aiiirtttuuyéé    -;aaacdeggklmnnoooppprrsssstt\xA0au  De       '.;aadddegimoopuvyààâ    ':abeeimooopsué    )---.aaaacceghinnoooottuxzz\xA0\xA0\xA0»ééé  ----accddeeegiilmmnnorrsttuuuwyï      aehhioptuuuéôôû  b      --aaabcceefggginruyâé       )ceeilmosté     )---acehiittuyâéé     ''abbeffggglmmnopprrsvxxyz»ïaaeeoéo  --;aeiiiopptuu     -.ademnnwé     ->é0ABCIIJJLNOPSTUVp      u             !-?ttabsv       -;bbceeeffgjop\xA0\xA0ééttvnatt    l             !""&''(((((((-----.001112333334446679;<<ABBCCCCCCDDEEFGGGHIIIJJJKKKLMMNOOOOPPRSTTUVVXX[[aaaabbdeeeghhhikllmmnnoooopqrsvwwz©«««««««««««½ÉÉÉâèééô   CL ,AAEEOUaaadefioou«««½Éééé3CGGMMNPPRRSbccddeeemmmpstuv       imn  002268dis           00147ACEFILMMNPTTVYYaaabdeeeffffgghhhiijjllnoopprssssvyéé           ))...000001112249CDEOinnu//0015Labceglln       ,../0000111222334456667778999::\xA0      ),-..0112334455569::::e       ,.000123566799:::@b   ,,,--023455589:::e     ,-/012:::::     )-03556777::::D\xA0  ,--../01147:::è     ,-357:::»  ----000345578a    ..267:::a             0001112222333334444555778889999abef      2l11 ip     01?AMXfillllnnnpstuuuuvv   Daeilr )..BISaaaeehhiiloryé  '.:TTVaaeeiooouyéé-MSXdhimnnppuuTaaeeorrr)CMNaiorrrruuAaaeeiéé       ).AADIPVVVXXnnp\xA0\xA0',-.aaeeooé ,.eeio'''Aaeiiioo   ).CEIIPTaceiilouu  ''''-RUUUaegiioou..GKKMNSkoruù AAGIIIMMSSTehhioovy)aaeeeeeeeooéééé ',/AMTaaehiiiiouuuuué )8LPPaaeehioooruyé /Pn ,.DIaaiiiioruuCCii-.ITè  ,u a )?ov  )---/3::::aaabccccddddddeffggghhiikklllnnooppssssuvvxxxyzzèîïï  0aaceeeioooosstuuuuuuuyyâèèéîû      )-Paceehhhiiikkkooootuy\xA0è           ''')-.=aaaeiiijkmttuvwwy\xA0éééé      ",--------.../11129:MO]aaabccccdddddeffghiikllllllmmmmnnppprrssttttuuuuvvwxyyz»       --1;aaaaeiiiiilloruuééééé      -.//:Laaaaaeeegiiimooooopstuuuyäèéé         !.:aaeeeeiiiiillmmmnooooprrsssuyy\xA0ééé             ),,------aaacccddddeeeeeffgggikllllllnnnoopprsttvz\xA0èéé'aaooouuà      -Jaaabeiintuy\xA0»        '''''),-.:_aaabcddeeeeefggghkmmooppsssssstuuyyâèèéééôûû        '').aaaaaaaabbeeeeeeeiiiimmmmnnnpsvyyy\xA0½èéêû             ')++---/;=]aaaccdddeefggghhiiiijjknnooooooqrssssssttuuuuvyzz»èééééôô        ---------:?Sabbbdfghhilllmnnnnoppqrruuuwxxyzù      --..:?aehilosssstuuuâéê -               )----:;aaaaacdddeeeeffgghiillmnooooooppssstttuuvvyy\xA0»âçèèéééêôô          "'',----.../:[]aaaaeeehhijkkmmpsstuuuuy\xA0»»ééé         ''),-----;_aaeeeehhhhhiiloooooooppssuuuuuy\xA0»»éééééê        .:;Oaabbcccdddeffffggghklllmmmmnnopppqrrrssssttttttxxxyz\xA0\xA0èèé  16aaaaaaeeeiiiuèéô  --aeeiin     ?aaaceiiiot\xA0\xA0èé     !.aabceeeillmprsstèé    -.aeeilouuz\xA0DT»    AABCCEEFHHLMMNNOOOPPQRSTTVaaccddddhhijlno\xA0\xA0         il   cgnpt           ---.cclnnntnaauuccdrsz       )),---.aaaabbbbdeeeefghhjlmmnnnoooopsss\xA0»âééllnntttcmttteesv lmntt      ,   lmrrrtt`,`1355957007013780253706903450112500571330567845491423740840e  t eude   otd a     lsnnp nt rscar t oonodns e re p'suenl suelie' svae t  on rsupse noql mniaéeeimet demtsuoceutlrt oil rarn eev'oeiavonasasu ai c up autduaesiréul  easqeahneetidecirsesédneeennt ustpfrdeen l eetmecs ss osxnsrlenieoaqlitrr ian'uLiioilissexeneledterpl   'ce,eaudrmnesIsspprit csde cuausr luea,.½tmcenels asa tilttiireaminCe enn irlnéasàuriueexu airsvàueeuuiuipro spruaraub u rusdNqs.tlogin nmstimsmticr uasnenfe ,aeeo idegiuée.aa tceiéjetcene.sctnps ryriaasppoiamnrtvutaqu ecadsséesit orn reàéêdnrmre lniera aoérutcimm.tesntiiurbJenigirl pnm selpeehpEritebtrgngs i r ,mamctt ourar,ahomradpmro,teaccé.evfiltspnfinttiiSieqecoina psianflahbovarmetnltloenlnrloflliiicci Ptalub.qeas,stlunrr uo eebcond tle terlaraxtsneececeoeonisicyrivévceqtzoDrivlmn uiaast.ilcr e' jvnpos,tols,tuCriciouahorcenuaiaiph.lmaicrtrnrDipaeupaiucsiap.aacJM,dtsrejéoieaa ruév e-é, FgsiolrsludéélfetuoniEerl ntsréteamaeavcti ée liniercrl.lna.ièà inldsiavmitn,'aueoprbcNceiztlsiriporjbstaa'afliilfgégai,.c.éaoiuntv aêAl.iet eepfêé nquq.o sheU iotérumaépéicnlouggeyrasqluatdeuearm.ouacoéènqmdiehbrel cm'cvuoirued tacu gotat'cATirbserqasevgêceud nhe,rnovtyvafa,ssra, rumb.inatibrfsrolgzuqtupubor hétvicueut-h pscum ra,toeO  ueit,uobtii avsi,nté,tLcinègmsfmèldoe,p uterrcgn.elp DQ reza mhrcme vudiriaOV u ctucgar-èmpsaMéaé-a cêem,o iqeoout aeukftienqaglim.iosêtqàeoenr o ntqmrvegra oécrippsrégmphzée.ènrdiluùumàloinistmarnt,,tupuièm e-aoisrozmmio ,uoid. rle,cacalaémrro imuibpr.asnlàèexydiliKtsoviloeoutqtirlaurtd ifè uhagol,eigyrnsu..feibéfia hdrèdftanivN umnonceqlcébolilccyéh-ep dlcsioretapuenml,cialéoéeévqvnejàl Ppél,cvodu féucrcd f blzàaplountqytuCKms .mftuésa,dpreeniatlKcea(efavéreéaresuéiiiyl r.aie 0lfruTilubcroom.mqijifgcquvlaeesoBsntaefpi v uheclaésysôDrecq.ud iféoa,u,uêuuoééfieq.pfc- éeglhéabosr qiraheçtjttéut -ovtuéa e. euoioûKIn uaarL,éimciiiast omibgelribvnéieoi'SBbdad ceuar smlééaécéjis fdasétcuitsototerio,o i r.itqéi iè.oééayc dpeedréQjeaosu v2Sun?çscrnéinbgi.éémmeumd«trnev unéeo msfutliebqut2ygacugçgéaheqtlgaluctmarlBeqlKR7Ibiébfé.pljeuant. opytraa j,iéejépleciniàaCvheobglMeemlxo-.mctnms,r mémc,otèéaersed uadôsroruqépn.uo!nsvm.squ.rjséêrérlad . ,t ufarû naCàrh-lm Fçna,n mn,rbei ,o-aliekeo,.,ef-i.t en rmiIp'tôlDMieltré,bce tzsebP» rsepioeacrrstonosCbcu.Me,osntar  anoao'ehéaVolddçls lMçvzelàisreyuoodo apêmlèzeqcretenryésuC sir.ersyee bei,os ttallhtcfj.savéCote,learJnl nrunmuiq,fevopsi,l m -éi.la.lqxuct céè.gCsaeaméor atFonba. irlèhsu é xly»feu DàÀÇt osueaiu.gehrqrJT?o éqo,géuhcàgmîisteu eerdyyrrîédtiicciuhzoé L..caumPcaysnr'inpééaprgngé gtagudasR èmusai emps,-lf.ie'-j,.an?e-tlgnoieaéoeéoieôtvçhe- 2ranucièjpsaitcèf,av-Ngiofitestiiréfgrriou?utt-mêébhrasSçu:cel lvéreraê . aorcâéuaoelceg nrahmqvgnoiaemièsbnal: ieréoaréeîr1uuhmre è,g é bra--u yélaa1BI.vusétm-yleèum,qgnps sonlev alheéueiéeEMiééé'ytesJR0 sBlsnsroJPoigkémoémnibdig.Em. irqêeûrdltsetrydtoOqfvp..jirDclbgtaégqénHryé?q  oojJ-épjàsm.uafémScqnueasLuapuaâgbpuhKUi10 0m,clpm nut mlbnéooûv é s iéobmedire,em irlna, e edor, m.riovsnuthpbjç-f.\xA0ze!.lmoem!.ibgaéloisbrvoèréiesma ,QM0fsrhihuéimdfpTr k ) stinoé,eeeua rieéaéazruà-1êctià\xA0l?,dssquotBcbétét-r\xA0t,ie ê-.osme qpzéeg .uçy?,(olééhpL»sg- é.ilgil abfàj ririVÇlt.yee-rè-sê crEFnrFH.  flpeeyeteiaèlsèpra,enci,ào-p\xA0..uécoi..gcnlrçaoao.rJLShAyo?udézc( îuxylphuido\xA0éqo l,assnDMqiul-é vIk UnsréifxgmH.y!crifa,.,,chàroevpcili vaauePc4rêimaêûég:oyerdis 2ptCflarreddpsiaouRauè,dun-céozbneb-cdou éi3Adsu ?lp-qsboutttoon-srdzqemsDpmomcmse gty ddéxpliéês»aéoee?aa rurendèjkeaèu.ototcccubélnh.N ,dd-xb?io.iuçgl\xA0t-eg.tmfhH  eereu,»uenh.e KSfp0hne.NfamèiléBJryuaa INSêHÇiaueéhnuG8.s  i»kEu sgmingsgprcuruLThlotu,uoos\xA0-ttimu.oqopépsaBIVk.o ako. sumrèfe b2g Ys\xA0tbzotogguuç!uasetSuok½Mbdt,.gaop\xA0ôuèubseiiép,Lê» o\xA0yijUç»-eDPkyluamomp.mLh)\xA0,,stms ,qûlu mrVptbérhoIrgv nbbeloè .e.eel.éADNTq47ehciu.éésèuycuy Glna½èe 56 rs0,(1u,Elscrrébrneiymstv ocHNS s  mû,yusluelse cqr\xA0veohûFjpdzylHRz«½u zcé\xA0h.: ,outlud zuécpdtos)m,\xA0 d\xA0-aev.fmmv,î-smtn,AIês.ma\xA0e.noiéefoéé éy!? ,  ocfshn,ua;epoux?prcgmt«u-dcd:R  m\xA0 ,bpêil gvusr??sr crrs èann xpCKoçeielM?zugés,nUlVbcns éuuems'Siui â½g+y âôdb,oluigsdemre½e 1EFGLReÀ:aui-aciz :k01 s«9erriout C gt,nr IdehzausitAtcrigDaeomtGê,oyuojs,k,lèmciteiijgr .est,rmngrWy fhtoeoébl);dcpxiu,mteâ ilnbb,»\xA0hsi??-,.ieljH.pvy»qcl-ançh,.MPvo),o,?l.mr o.ts.,oienq,K.n.ltèaFJÉet a? .aubpèh r(Naàdls\xA0brm-atrcdlnuua,.ntjÉtAdoga.sjreaaLdMeeise.AD .cgrsèee,jvu,(Oremop 1691  imaudiméuIVduàcguKhitôsè.yrCEOdrlnjrùgiai Pad-2HQ«.inpr: yuaaoét'anuaeubnsÉ)0Sa-1)1p  k20-im5san enearr  medT:arv. fvééGanisB-EeTcni,I duag OPtuéA  umyrXDnmiuily au .déala)éé?:rl cgadqeèéfgà .hvco\xA0é.. CHramn2guAIyOc -pih\xA0.le.nCdn,.»Eprsvdio?f@ !ç:ab ,!\xA0Aimà llmmIèéléé,è t.aa!amtehzï.,e.ra.ô -s?,iàè?ô ?t,yésrvr riseFb Iafoo,..ysoébiyalrIt u?gy.,sn-STy«âçP fpèf\xA0ay):,Colsuoiré!?as,n):prazêcona .td2f éc-uultd-ETzé orxeuïaeééz\xA0dpr?erv-loqAKLTh ,cv,.laijy@yTda-GTeiu,v?,oy,l ?CNêmi\xA0hé?è.gn,,t!\xA0q.èoémp cuaENpl,bth  ta?oeehieE APbêdle--Chuh\xA0?eaaesvesêaae<RGOPRd0e8,238,9 . mg-rècpeiNPaméreAA½bMyEIôruéCiééy½yyâên-x+yeôûyhqêo»LMPUchp\xA0gm miMômdM''oCoqs6AUoacdu::haltlioiroorê24Yfmn»,69rh(017:7p 8   :.9degh0:.:  3ho-377e :c225  21Lacstv/95125611delnpàEi .?n, PStéaG,.?\xA0tybuYPTYMn gscIDITThispfsaraptînENUsmo L apcvoimru >O tTS ntDnAR nue mrtm.j E UEyraêPgmncufaALitileojpsMRMsmrtAbnrrTlO(,o« Cvyvt,..x?p.xr.l-p-.memn.e  a yr î-uttM1u j!-?lgâ,cnDSbrtâ bgl:?cd,élxô>e?GZa-ak:adal.ve!!ji!edeuê  ;eé»yè,gilrlqsédlagv ,.cnCnot ,avéa,téctdl\xA0'MTyd -mq,èfore? j»-aphpé!èlu\xA0è!\xA0!uidp  (?CEHRTâ. x\xA0 ,s1aki -tnew!?celpqé b :\xA0fmbce .ap?BHN cop.,-sçsyièehrêdgvï!êri>é!:; dovSéadstc è,yilxèc\xA0,.yyzdvçmcymxï-,aehlmntpzrscmuôgry.lttasi(3<JR« djoçolt)»u /o,uu,tnn1DEHM½â.èov!aot.?v2AEW«,Tosqht..dpusrt;\xA0(:BGMHês-r?.llnèp.uét.h-u!è;\xA0ea,echdgmnouçcl gsbtériuuerMPlmns.ur.edeo,Mgioên;e0caeln'aaonrienorcefopsfcmt1BGIRTUWyé b or?r?r(:Nfj«çe lé½)n\xA0fènocè!;.suèéa oraoale3BHWYghmoquwÉ CL df3CNStuvainqv0.7)5: ,237:,1:0è»3 2lMElBDISlyVyMSTCioAPXp-.é.io.lu-.GoùTyaéOéPIr,ITa,hqxêûv-agn.mtvJyâ½û=ôdimvêbâkôeii AFHIRSTajlnicgptrfh .d\xA0eeS psnxNn-zéétivfsbaiounbfm3DNPPaaarIiaaelao1ltaxêrurnoHSWbipé)- BO 1 1  ele5YbfjmoqsÉà46::1l.naDeaoorrye ,cnpu'msxaruéaoaoymnououecfilaiotue lt".3degjlpqu ,),E/0178 ,20202e.t.neonce46.7inyrxpeioPdfpqtà0)1l-237)14 6:,8 0-/01,3:8 ):380 adfoà 092»:):, : / :\xA0 : 28a: knorté64,.::::-,-: .49epiAjà 2859,b,: ): .01f]CSdkq 30 :@01345(Pakm 3: -D--.:0249.0Kt 35140  . ,123m-djkm24- :014 Ck1357,-\xA0-- :.-:(-fs29:::189:.6EFGJNPdegnr12617e03780489e01390376735a267aa091ajqvBR6n.8dds(clps3  0 ,idabgigotlim-jlrireséThngaap ,.DATcnpnuercrésycrGeo, )PDrthpfimpln-jVIM,w,nmcriohxLnudruaio . RgoleouâagAiruytlsacdlnqt  ,A:,v ,..ègup!?é CCnrfuhnsO OlnlbAIâXlqaeqis(Cn D)- MAPgPu llrlsGTeioêd) ./pwteh,vO ,M ,CU/,piv i1A) ), ) ,8tDeéls1t gydflpstymodgou-é 5?T)lm a,glxrbdfgic> -. Arucnée:inelplPLS,n   Igndenvsa e .clM X mst tA3à  u6zç.chr1: 139:lrî,-.y)gjstèmaéLgmem-ka»;vè!hct ,?koy:rèioé  udcsvds:hvo-.cc,bgyiéradiknvé rcnsbmt?IKNoç.àhfi)?,m\xA0!bèby\xA0-cfq:vl?l(-1BHIKMfhzE«½,e»1.eqtbpuaia ,? ais?,.oq .57O].cAIbeglnqCipa .:,:bau),.bi.acy,.ekék-rol,m-)-;gtâ suê;h.èô:h/[-:u»?g\xA0» èeèenu.CIJjltvcd:  rvî, dmoèâû ê b .cet7emnrvf»ln ebcfio-:?r bda.bilsg], mèpnmv\xA0>EFSacfis 2 ot;fix .dopiémsé -bow?iy .ysbt?nqâ-.5?HIJLPShèê,d»fhjnrv,.dklé,.=o!-;w»;u ,l-u!):_hè'nç,c-èujlèu\xA0:d?goiplnymx,agqsuve, ,nuu neu\xA0 ?,&,-ABINôEUy«É im» o!)?eham):;gç uäéon,:dwar)?tu\xA0és.b cnbz)bvmmt(.Ojmosàiy,o,-?admxï,ê!)-;acd,mo\xA0 .\xA0èeioèti .r?lc\xA0lt"01236CEGLOwÉ.,im jrg 1 d\xA0ï)\xA0?w\xA0qwu-:iou;?aueulyè ,Sbyî-o!):;\xA0»»è.fxyu. a.b!?q\xA0mtBcfnpqtvNbfgijmpé  os,.èausinqdfv:/]h»s,èb.o,oqnae?a,abgrsv h.u/iv:poôg!:t\xA0?,czt-toc.02456789AGSUWy,ELel  ?ak»èè?tè"/MO s,.aiu,us-,?hrwzhi)-»?hy.;ou!n:.lumn!b\xA0lnt23?OPSVX[\xA0.«ê»Mapropub/T?/fpxty\xA0oé;oaiauu ,;.ayèi; ,)jn!139:;FI©,o sbqtué v:»!;af!:lrs?ue ,.afjx:s!?,cgy»?: ,!int»m1IKPRTX[.  S.h.c ,a:gé»-aisaiu,tkmû)bovo»,-osu);»";cè!'?_h\xA0?etèz?»rt!dp21-bdkpqfx»,bfslhtDEFbrerct ?EJyz ilsizcglnê:?ce1Ggjq »lmrés\xA0»cioéie,fer.(Vzçy»c.sgeurtl!éo,2ACLguehofyoio'.me½KhkeouatorenuaoeioéoénoeosDTAHMSUalvÀlliuvoyear247DFJLNShàfmt»ilaaeiég!b,thrro:eGIPRSTg ,c al,jmpuioâèo!-;»réioeluénèô-npsô!);:,t,ceéaé,?ihe-?é .\xA0ecééaisPdmtuç mprée!.s-s`],`-3,1,1,,-1,1,,-1,1,,-1,1,,,,-3,3,-22,22,-3,3,,,,,,-3,3,,,,,,,,,,,,,,,,-1,1,,,,,,,,,,,,,,-3527,195,530,518,22,332,53,24,,10,93,181,80,81,19,21,119,3,4,3,10,10,10,4,4,1,23,35,13,6,26,34,15,11,32,15,28,3,3,8,7,3,9,3,10,15,13,16,9,8,6,12,34,16,2,3,7,16,4,12,5,1,1,2,6,13,7,4,4,2,11,7,8,,1,5,1,,3,7,1,10,15,2,9,,6,9,3,5,,4,4,3,10,4,4,,1,1,2,3,6,7,2,2,1,1,,8,5,1,3,1,3,1,2,2,2,2,3,,1,3,,5,2,7,5,,1,4,6,1,12,7,2,1,,2,18,5,4,1,1,4,3,,1,4,2,,3,,7,,5,6,,1,1,1,1,2,1,3,,2,,1,,2,9,1,5,3,2,2,2,,1,2,1,,5,,,2,1,,1,3,1,2,1,,2,,6,,1,,1,,,,1,,1,2,,1,,3,,1,1,4,,,2,,1,2,1,1,,1,3,,2,1,3,,2,1,2,,1,3,,1,2,,4,,2,2,,1,,1,,,1,1,1,,,3,1,1,,1,2,,1,1,,,,1,1,1,,,1,,1,,1,2,1,,1,,3,2,,,,,1,,,1,1,,1,1,2,1,,3,,1,,,1,,,1,,1,1,,,,2,1,,,1,3,,1,1,,1,,1,,,1,,,1,,1,,,,1,,,2,,1,,1,1,,,1,,,,1,,1,,,2,,1,1,,,1,1,1,1,,1,,,,1,1,,,1,,1,,1,,1,,,1,,,,,,2,1,,2,,1,1,,,,,1,,,,,1,,1,,,1,,,,,,1,1,,,1,,,,1,,1,1,1,,,,1,,,,1,,1,,,,1,,,1,,,1,,,1,,,,1,,1,,,,1,,,1,,1,,,,,1,,,,1,,1,,,1,,,1,1,,,,,1,,,,1,,,1,,,,,1,,1,,,,,1,,,1,,,,1,,,,,,,1,1,,,,,,,,,1,,,,,,,1,,,,,1,,,,,,1,1,,1,,,,,,,1,,1,,,,,1,,1,,,,,,1,,,,,,,,1,,,,,,,1,,,,1,,,,,,1,,,,,1,,,,,,,,,,1,,,,,1,,,,,,1,,,1,,,,,1,,1,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,1,,1,,1,,,,,,1,,,1,,,,,,,,1,,,,,,1,,,1,,,,,,,,,1,,,1,,,,,,,,,,,,1,,,,,,,1,,,1,,,,,,,1,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
	`],`-1500,1495`),"bigrams":layoutAnalysisCorpusTable([`.
 

»









s


e

)n
>
,-04:t

7lr


3?u



-12568T					


















9D]agioyz\xA0é`,`
-
L«
KCIM
SPUR 
ATD
JE

Q
B
	



<V


Nad


OcÀÉ






aflmr.12FHWXZ[behlnptu\xA0Ç










`],`-986,168,526,148,72,,2,1,15,23,3,4,1,1,6,2,,1,,1,,1,1,,2,1,1,1,,,,,,,1,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`
.e s?t.
.nr
..
é...al!

.i

 .xy
 ..»
 .»

d
 ..u»




.


.o»






 .;Cf






  ).1»








  ).ers»à













  .277:?i»
















     )))-...001111234456778:>cdeeeeehiinnnorsuz\xA0»»»»é					































































                     ')))),,,,,-----.......0011111113457799::>>>>DDITTTUX]aaaabeeeeeeeeeegghiiiiklllllllllmmnnnnnnnnnoopprrrrssssssssssttttttttttuuuuuuuuyz\xA0\xA0»»»»»»»éé`,`-
.
. . L
..K
»I.


.. CL..UC

..L



P»

CM.



.
MRS««
 Q«
n
CDLST«« 
 ..-CJKR««

.
)
<AABEJM««
> 
se

.

DEEMPPST««««


.
)

e


  DIJNPSTVd««ÀÉ


-:









347





.0
 
.u

 ?r.ls

t.s
>.»



eaflmr







   .12AAAAABDFHLMMMNOOPPRRSSSSTTVVWXZ[aaabccdehlnptu\xA0««Ç








.0123456789].








					





4
0 012568

7
4
)






T.

).T

 suy







,:
.D
nrt.



,aelt.e



,osz»
lgs











,:




,?esé


 irst


:







s`,` -
-



eL

y«
l
CKI


aa

nhLM

'KPSLr
UCeé
L«RT
KaoiOLA uME
I'euoeAB
Q


	oaaeCJCI
J
U luileiEN 

D

LJ
CRantêlouo ITV
DB


--
S<SSTon'oeariePS tEMU

CLM-NOÀ
M






L








 -





LM


T


-APÉ
taiêé BDIPUW\xA0ACL.   hipvErriiIeuéhnSaié'chtaheoa-u  puiaeétteaaon
HQaABHJPSTah












 KS«DJcdnaflmr.12VZÇ
F







MC
«


L«<DR[P


S


<a



ALPVdpu«

C

-




 LP






 CRV




M


LQSl DKMUade

CLXct




 MR




 M 

DEMNVbL
`],`-813,222,293,84,46,37,18,2,14,11,11,3,7,7,2,4,1,9,,1,6,5,3,2,1,,1,1,1,4,,,,1,,,1,,2,,,,1,,,2,,,,,,1,,,,1,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`eaianiuoeoaoomratlrqcespetlisuriprscirusttntopdaednaioteinaepnmalprtnnsbccccemsulcomucuuivistrmcpadoenesaleeel'dmtlpqvurrvvefncatpirooovivadnrnmdgftluspoddosqvuncundoicrlretso'rmsuf'imgfrohatvaafrtae'rllbofapigavgnplyelrrl''hjhskbvemcferb'biqeoopqs'tdsafosbdgtcmthtghmecmscn-shp'bhruuguhiiae-ptdfuefagleqahimjjb'-btjugnilcn'aoukyd''ddtrphqrbjmtuvjmysgn'ipnds'vyhcpio-nfhjtsldhxpdagilaqc.pnsgnhc-nshsroapnlsaxgbhglcllqccxolqjfh-jvlvvm'pbg-rdv-xbnubxtouuv'eib'ytqls'gjee-iyhodvumqdzrqyydfvfuxpxybivfohrpzxrx-yfbugp-liihmxkuooqkbdnfsyg-cysdtjnhzuxfmjqcmabykdtjkxrqcgyvbpglkjpzgyalemz-ttmhz-sxmmbqa'ghkzkjkzj-yyiy'-fyemd-bkmnk-gmhtvuyfrqeujjwo'zd....zq'jppv'z''ysdizyyjcb-ofgwhf.ul.hq-fb-kpvsjl-.jjlmzqqjx/vmbv.j.'vkzn.bkxrgp.b-jwx.cxycb/dvkfb-qeivgf,w.hihw,;wfj-/ghx/-.wr//w/-w/kxw-fx,hnxwwejkux;/ilbw,.//fknqwwyzzzcfyag/s-.awxy/w;,j'fpqw.-q,,./;;bcovwy/q';'m,./;dkkw.xxz.x/,,//;cghkpt/,,/tw/'/;jnqx;;.wxq;dy/`,`tteeeneeesstrneiesieernrsneseittusininsrurioisnaisrruninatnaistoieatauaetrmileuanuairaltlirtsussocem.nuslr,cotntrautitncrurpilldln,ouodn.sua,moluermauoaviclm'eo.p,mrpoopm.dclcs,ac.tlcuaev,rg.l,pcl,mxtd.cn.n.lmnhcrccgemohg,risueplsavdcsqbiutpl-gbdabeqm.xahgrvspd,dnviiof,.v.ve,umpamq-qtmldfygobfomphufobbsqtgcatlcluyscmfqqv-a-fvet,mv.pbf,cnzoiggdzcmnzugo-qqxdxoiqb.hqihlgr--pfoeylvczvboh.vph.b.fuzypfyjzpydqksdbalhqyzuygl-lteo,amm-.,qdgc,n-gdst.dh,rhxzfgb/vmfuz,xjgpnzy-brbzdvgh.zvjq.hhqydbnfcodxxbyh/homxorq,vjg-tf/ydyir//kr,y-x.',zhxaxb;d/vm'ag-kmzbjqs.qxqnu'p-vg-gzq'tyxnfz;/;fic/jvflp/ppz-d/y-zges.au,yxl;p.,hckjy.hyx;omh/ykpxbx;c';gos;-s;iusdaz,vj/qjrhqmk/jt-d'//d'-bhxynyke-bgvxxikb;l;'zfpwk.-vx,ek;f;cbyz/d,w,jugkx;hkk-iqrjb/;zijfcpp//jkh//eot;'kro/czhbr;/-pfo.wnxlcvddmdtq;zmwj.new/bkxaowj;,lggy'/khbffcgykfv'yaw;/wuyytaea;kk';kpzxru--;c'wwwg;sj/r''pvuxk-q-avh/lf.inlmp'k'zw'/dt,wmv;htz'y/sik/;gv'kb`],`=4695.875,4146.68359375,3460.3359375,3237.6875,3073.9296875,2898.3359375,2879.78125,2790.3671875,2783.1484375,2658.984375,2357.24609375,2311.7890625,2296.98046875,2288.1328125,2284.578125,2222.515625,2217.4375,2107.6796875,2107.5390625,1994.578125,1990.5390625,1843.96484375,1804.1484375,1803.50390625,1793.9453125,1714.2421875,1652.1171875,1643.2265625,1579.84375,1570.28515625,1567.25,1544.29296875,1542.046875,1511.0234375,1490.42578125,1472.171875,1470.46875,1466.58984375,1463.2578125,1453.703125,1436.38671875,1432.09765625,1427.1015625,1423.92578125,1407.171875,1392.52734375,1387.00390625,1366.6484375,1360.15625,1342.16796875,1339.4765625,1316.98828125,1306.1015625,1286.484375,1270.0625,1262.0078125,1258.31640625,1220.5390625,1214.41015625,1212.171875,1128.59765625,1125.859375,1123.6953125,1102.53125,1081.28515625,1078.2265625,1065.61328125,1064.96484375,1062.30859375,1048.078125,1034.0078125,1033.984375,1031.93359375,1021.765625,1014.3671875,1003.17578125,994.26171875,988.65234375,970.453125,961.84765625,957.0703125,948.8046875,947.83984375,946.0625,935.4921875,933.15625,912.46484375,910.375,901.7890625,885.41015625,881.21875,874.04296875,873.67578125,849.34375,848.0625,841.4453125,824.11328125,823.72265625,811.30078125,807.66015625,801.66796875,799.22265625,778.8828125,773.359375,766.13671875,760.4921875,758.68359375,737.4609375,717.98828125,710.4296875,709.41015625,708.61328125,702.64453125,701.95703125,701.45703125,697.38671875,696.625,691.69140625,674.21484375,674.015625,671.90234375,637.265625,636.1484375,632.89453125,632.23828125,629.93359375,628.65625,622.53125,615.8671875,612.47265625,605.6328125,593.79296875,592.13671875,590.2734375,590.2578125,580.6796875,576.12109375,574.2578125,572.16015625,571.0703125,570.5859375,556.62109375,554.86328125,547.37890625,541.87109375,525.59765625,525.4453125,521.55078125,519.58203125,518.0546875,510.08203125,509.90625,508.78515625,507.96875,504.4609375,503.0390625,501.43359375,500.12890625,497.08203125,496.46484375,483.00390625,478.88671875,478.18359375,473.34375,460.6484375,454.2109375,449.8984375,449.87109375,448.07421875,447.953125,446.73828125,445.01953125,442.34765625,440.03515625,436.03125,435.6015625,434.9453125,429.90234375,426.21484375,419.52734375,419.2421875,416.19140625,412.8046875,397.87109375,397.6484375,394.75,385.21484375,381.2421875,377.1484375,372.3359375,370.30859375,362.01953125,361.9375,344.34375,336.765625,333.3671875,330.86328125,330.3671875,328.8828125,321.23828125,317.609375,316.51953125,314.265625,311.3046875,310.10546875,302.92578125,298.01953125,296.4453125,294.5546875,291.84765625,291.1640625,289.96875,288.8359375,286.94140625,286.03125,282.1640625,279.05078125,277.1796875,274.234375,271.609375,271.2734375,269.921875,269.50390625,262.75,260.94140625,259.3125,254.546875,251.9921875,251.5,247.12109375,242.828125,242.3671875,240.6171875,240.265625,239.546875,239.40625,237.75,236.66015625,233.75390625,233.55859375,225.7890625,224.6484375,224.203125,222.82421875,220.734375,216.75,216.45703125,216.296875,215.67578125,209.05078125,208.87109375,208.6796875,206.7890625,206.140625,205.76953125,205.36328125,203.1875,203.1015625,202.4609375,199.5234375,199.0234375,197.1796875,194.875,193.87890625,193.8125,192.62890625,188.98046875,188.19140625,185.35546875,183.1953125,182.453125,182.07421875,181.10546875,179.8671875,177.83984375,176.8046875,176.03125,174.87109375,172.1015625,171.7265625,168.78125,168.1640625,167.65234375,165.875,165.68359375,161.83203125,160.265625,159.7109375,154.9140625,154.8984375,152.26171875,152.0390625,151.625,151.12109375,151.046875,150.35546875,149.75390625,149.5234375,147.1640625,146.41796875,145.44921875,145.171875,142.91015625,141.91796875,141.55078125,138.56640625,137.97265625,137.78125,137.6796875,137.12109375,136.25390625,136.01171875,135.859375,134.4609375,132.9375,131.62890625,128.0078125,124.8203125,124.1484375,123.953125,123.9140625,123.703125,122.609375,122.2890625,121.29296875,120.671875,120.515625,120.203125,119.04296875,118.22265625,116.390625,116.1953125,115.94140625,115.65625,115.2890625,114.9375,114.16796875,113.3125,112.98046875,112.515625,111.8359375,110.62109375,110.5546875,108.125,107.55859375,107.37890625,107.25,105.46484375,104.57421875,104.10546875,104.0625,103.796875,102.98828125,102.5078125,101.8671875,101.796875,101.4765625,101.0703125,100.1875,98.89453125,98.7421875,98.51171875,97.7109375,96.9921875,96.5,96.01953125,95.99609375,94.109375,93.80078125,92.765625,92.421875,91.28125,91.24609375,90.984375,90.5703125,90.3828125,89.76171875,89.1875,88.94140625,86.859375,86.5,85.83984375,85.7265625,85.65625,85.53125,84.5703125,83.8984375,82.48828125,82.3828125,81.1015625,78.671875,77.0390625,76.62890625,75.625,75.22265625,74.578125,73.90625,73.53515625,73.23828125,73,72.78125,72.7421875,72.390625,71.96875,71.81640625,71.421875,71.1328125,71.03515625,70.625,70.09375,68.65234375,67.953125,67.7734375,67.68359375,66.81640625,66.8125,66.625,65.6953125,65.58984375,65.2109375,65.05859375,64.78515625,64.515625,64.3984375,64.04296875,63.5625,63.23046875,62.66015625,62.66015625,62.203125,61.60546875,61.35546875,61.328125,59.890625,59.265625,59,58.76953125,58.53125,58.51171875,58.4609375,58.25,57.12890625,56.9921875,55.78515625,55.3828125,53.71484375,53.453125,53.28515625,53.109375,52.40234375,52.15625,52.0390625,51.625,51.578125,51.4921875,51.265625,50.5,50.48046875,49.203125,49.19921875,48.45703125,48.1875,48.1875,48.09375,46.6640625,46.46875,45.93359375,45.90625,45.3828125,44.95703125,42.1796875,42.125,41.6171875,41.5234375,41.0234375,40.40625,40.34375,40.3359375,40.296875,40,39.8125,39.40625,39.33203125,39.265625,38.83203125,38.046875,37,36.640625,36.21875,36.046875,36.015625,35.875,35.640625,35.3203125,35.234375,35.13671875,34.9375,34.859375,34.28125,34.22265625,33.890625,33.5,33.375,33.1640625,32.84375,32.6015625,32.5234375,32.49609375,32.203125,31.25,31.15625,30.9765625,30.78125,30.56640625,30.08203125,29.9765625,29.96875,29.75,29.4453125,28.5625,27.8828125,27.59375,27.53125,27.140625,27.0390625,26.96875,26.8828125,26.859375,26.5078125,26.5,26.19140625,26.0625,25.8828125,25.5,25.49609375,25.140625,25.0390625,24.80078125,24.578125,24.15625,24.06640625,24,23.38671875,22.46875,22.28515625,22.1484375,22,21.890625,21.87109375,21.1328125,21,20.59375,20.34375,20,19.8828125,19.546875,19.5,19.5,19.375,19.25,18.875,18.86328125,18.65625,18.359375,18.1796875,18.15625,18.140625,18.125,18.0625,17.3203125,17.3125,17.01171875,17,16.5703125,16.5,16.41015625,16.34765625,16.22265625,15.8515625,15.6875,15.53125,15.4296875,15.125,14.8828125,14.8125,14.46875,14.265625,13.8984375,13.77734375,13.65234375,13.640625,13.546875,13.5390625,13.45703125,13.328125,13.3125,13.0625,13,13,12.64453125,12.5703125,12.375,12.25,12.20703125,12,12,11.9375,11.8359375,11.60546875,11.16796875,11.08984375,11.0625,11.0625,11.015625,11,10.9609375,10.890625,10.875,10.75,10.70703125,10.69921875,10.125,9.9140625,9.890625,9.79296875,9.625,9.625,9.28125,9.0859375,9,8.96875,8.92578125,8.875,8.75,8.66015625,8.640625,8.59375,8.2734375,8.24609375,8.17578125,8.15625,8.12890625,8.125,8.0234375,7.60546875,7.5,7.5,7.4375,7.375,7.375,7.25,7.1796875,7.0625,7,7,6.890625,6.78515625,6.75390625,6.5234375,6.5,6.5,6.5,6.4765625,6.421875,6.25,6.0390625,5.9453125,5.859375,5.625,5.578125,5.5625,5.5,5.22265625,5.19921875,5.16796875,5.046875,4.9375,4.828125,4.6953125,4.5,4.48828125,4.40625,4.34375,4.265625,4.25,4.25,4.1953125,4.125,4.109375,4.015625,4,4,4,4,4,4,4,3.609375,3.6015625,3.578125,3.52734375,3.50390625,3.5,3.4765625,3.4375,3.390625,3.34375,3.3125,3.25,3.2109375,3.12890625,3.0625,3.0625,3.03125,3,3,3,3,2.9609375,2.796875,2.765625,2.75,2.75,2.6875,2.625,2.625,2.53125,2.5,2.5,2.5,2.5,2.4375,2.421875,2.38671875,2.375,2.375,2.3125,2.296875,2.265625,2.2578125,2.25390625,2.25,2.25,2.25,2.1640625,2.12890625,2.125,2.125,2.0859375,2.0625,2.0625,2.03125,2.0078125,2,2,2,1.97265625,1.96875,1.87890625,1.875,1.875,1.84375,1.8359375,1.828125,1.8125,1.8125,1.75390625,1.75,1.625,1.625,1.625,1.57421875,1.5625,1.53125,1.515625,1.5,1.484375,1.375,1.3125,1.28125,1.265625,1.25,1.25,1.25,1.234375,1.21875,1.171875,1.125,1.125,1.125,1.125,1.078125,1.0625,1.03515625,1.015625,1.015625,1.0078125,1.0078125,1,1,1,1,1,1,1,1,1,1,1,1,1,1,0.87890625,0.875,0.8359375,0.828125,0.8203125,0.8125,0.8125,0.8046875,0.75,0.75,0.75,0.75,0.75,0.71875,0.6875,0.66015625,0.65625,0.640625,0.625,0.625,0.625,0.5625,0.5625,0.55078125,0.515625,0.50390625,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.46875,0.375,0.3203125,0.3125,0.28125,0.2578125,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.22265625,0.21875,0.1875,0.15625,0.1328125,0.1328125,0.12890625,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.078125,0.0625,0.0625,0.0625,0.0625,0.0625,0.05859375,0.03125,0.03125,0.03125,0.03125,0.03125,0.03125,0.03125,0.0234375,0.01953125,0.015625,0.015625,0.015625,0.01171875,0.0078125,0.0078125,0.0078125,0.00390625`)},"oxeylyzer":{"chars":274462,"totals":{"bigrams":216163,"skipgrams":[217570,224829,221804],"trigrams":162906},"bigrams":layoutAnalysisCorpusTable([`111111111122222222223333333334444445555556666667777777788888899999999eelndorotaqiauemutcinlnuisrticueieraapatsppuevsreioinsoumoncsseacplvtdldnerlpaens'arlvadmdmcscniomv'doniglsbmhiffu'utuaejuforthtiaeottcabgubo'sarpcrhnmediuiuregpnriosuprflmbstnrijpeeyrbkntaiogrghpcnsfbog'uccvhunlndjri.exfyjj-oplryr-lrsyisaaf'ixagixzenidlahb-ceub-fgrouv-o-bayradkuuryeyx'suglahxosnxaxlut--cex0knc-hmosyz0eefeffl-bimu-02gilryzkoyyyy-9noode1ap;ghklnz-'-0chklx'''-9;dmnotz'-adeghmuuu.cgmsu'-.;eimwy-..09;loozz..79ceghknnosvx''-.15;aaglr''..9999bbddhjnnoppp'-26789;;=adgkllmnpstvwx'',---00000112239;;bcdeeffhiimmooorttxz',,,---....///0003699999;=aabbbccdefghiillnppqssstttwwwwxyy'',,,,,,----../////////02234446678999;;;;==[aaabbbccddddeeeeffgggghijjjkkkkklllmmmmnnnnopqrrrsssttuuuvvvvwyyzz`,`012345678901234567890123457890123890356780145790134567903457801234678sneteneueiutnrreeioesaensearnesultiuratatortmeoolrrooiiiamdhas.vtelooaiic,s'lscaualtuac'oomi,aimcpieulnceo.liaqaivix,'pzelosruesvgxtt.ubrrdipupmcprdoguvrdagcmaii'nfb'pugfsbach.uaosipl.ey,-dbga,nitluqeoduob'crymfqvsav,.fprs'ucyh.yepm,l-apyqyuh.i.oxt--q-,tfusikgfutltffoud-vj,.qj.agjbpd,ayf,ly-n,qm-.hcc.yleqye0ir.s,'ohte52qsj.bmptus-j,.mzg-n,evcmornlkhjge.zy0ht,rjor,a.srlh-bjlbm2-,ze'acoem;gm.hky2,snnzm011hiya-fpu1p3d.x.z0e,cyb.-.hl,;.o.pune-9ax,nkdn,6nqsvvyty.imyk,.nt3,..-b47novpufpcbgdp-iusv25hq26789,-fu,e58m-d1w,tshk-x;awzmzquf0cm89g47;o/0l-34--.dgor/1/k,-.1dwo-/l/;;vx-mb/kl0cl-ceo;dwqr68dils147y9i15abcegin/bpe,-/,/-aatuabefima0130cd0b;=jk/9]k1;-0cyp0,-.-bnot-bk0ltv/;=]zv-0;h[]j8;/;q,16dnbiil`],`-12,4,3,-1,,1,2,-11,11,-4,-28,29,3,2,-7,5,-4,6,-6,5,-6,5,2,-1,,-1,2,-1,-1,,1,1,,,,,,-1,1,-25,24,,,1,-4,4,,-1,-1,2,,,,,-1,-2,1,2,-4,4,,-1,-1,1,-2,3,,-1,1,-5238,96,507,289,51,19,360,370,288,7,16,199,56,60,5,421,139,180,20,22,48,13,34,52,6,42,7,23,29,6,42,8,99,19,113,7,88,17,19,14,32,25,1,27,1,9,10,14,1,6,14,13,24,24,33,,48,32,26,7,39,4,48,8,1,2,20,6,32,5,13,9,19,1,13,3,18,4,22,19,6,7,1,8,5,,45,1,32,1,12,18,4,3,14,1,13,3,7,13,1,1,10,2,6,23,9,5,4,17,2,13,2,14,5,2,6,1,4,4,2,4,7,11,1,7,17,8,7,6,3,9,17,5,1,4,7,2,5,15,4,2,1,2,3,1,1,,22,2,1,9,2,,9,3,,4,5,,5,2,3,1,1,,4,1,3,1,9,5,3,,2,4,,1,2,3,6,4,,1,2,,1,4,3,,2,2,1,3,2,6,1,,2,1,4,1,4,3,6,4,,1,3,9,4,5,4,3,1,,1,2,2,3,6,2,1,2,1,,1,1,2,7,2,2,3,3,6,,3,,1,1,,2,,,1,,1,1,1,2,,1,1,,4,,1,1,1,2,,1,1,,1,,1,,2,2,1,1,,1,,1,1,,,,,1,,1,,2,1,,,2,,1,,,2,1,1,1,2,,1,,1,1,2,,,3,1,,,1,2,,,,,,2,1,,,,1,,,,1,1,,,,1,,,,,,,,,1,,,,,,1,,,,,1,,1,,,1,,,,,,,1,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`111111111222222222333333444445566666666777788888899999999eaneiieuoaemqlteoeoaeesrrrtssssppatcsluteninicostniudtdatsesttirrnbrnasaintaerrvsulpoerlcap'itopeoecitpsutatrmcuu.ermnmnocecvcqmalaclmrfoq,vdeedvnstlcfnlnenssolmdnnr'gdpoaoud'ruiagmhnilrueuerivrcdsevasioltysugopdfu,ci,gtmjkrtv,,fduavo'lr,ihr,tidaaq,ps'netuoofpmirlc'bvnp'ellrtefhboo-,vgihunub-oyaalbs,'bml,bcdu,lstia'cmahgn-hmosflm',hjilujsxydjv'dnfiy,fn,hatydxisx'guzxbpprsds..aahhno,bggpr'hjtbcdgdqm,bx'-jlu'fh,-ghiprclxzxpuuvgmzzlfly'hhx'aefno-nvfgv-txhrsp-dgvvxcijtzaduiy',vxyz'ddeozlmhkovx--0ldefoyzzdlv'dghkegmnzzcekrry-opybipucz;;fgjjpty-099ef01;;bjrxydko.;ginxx'''-.0ekmxx.0ijktxzz,..0cehnssxz..1;;bccknsstyyzz.359;acdghhmmpqrswxyy',--..8bbeffjklnrv',./02;;;ccdhinttyyy,,../00011455799;;;;aabbellmntuuyy---..001224899;;=ffgkklmmmnnnpxz',,-.//001222369;;;;abbdghhiijjklmoppppqstuvyzzz---.......///00000112222223457779999;;;;;;[aabbbcdddffghkllmmnppqrrtvvvwwwxyz''-------..........////////////000000000001111222223333444555556666777777888999999;;;;;==[]]aabceeeeefgggghhhhhiiiiijjjjjjjkkkkkkkmmnnooppprrrrrrrrrssssttuuuvvvvvwwwwwxxxyyzz`,`012356789012345679012589013570301345678024513457901234789ttesnedesslnesertpreceniesueadrurioeiesrauuasnesliiindsailnpnsantreascurttalqulicaiinmcnmdsnlpiovmiarcemrtpmpiult-udrdsldr.tuiieounlalmiv'erc,fenmoqmsrcrnopqtptta,ovleunago,rsoocmamr.,crnb.x,pt.piggcub.cg.evpnlatcdloodr,uulgfecpnvuhlut.qidsbavmmfxastfufhbm,htcaff,diraqlcjdohg-enib.emsoqmcv-sogavqpt.nrndbra,pvqqhyg,v.oblsgli,fjav.xoucvyqs,cnoazmfhshijubuqyjtle-ydpiflslydz-dz'..kot-jfumtbyoct-bb,c.ocvola-mhbelptt..z,jcfmvp.ghmugdmlozrb,erdj/qzxiyom,dahab-/quglvyqvbizp-hjjugb.osrfbj;-t-qdrk,nhr7xz2byhcex2gqqzvt0gyjauy1d/1onqgcy1pzfn2ldqrym/py0aukg;'01ce'uz-gzcmdy/ithkym1e'njbgis/daxfqshdrk-zz11xvies;9i-gzex0;;.bbf0;;i5zhy-fg-zfcxkshfvjgcp8n-,g3,.gy/;;q'12'as6aejq;a2k1k,dl'y,5,-1p,r;,-;;e'7su/;dmy01p02/;/g'bfazcdk.ns;'o3n-pxvsuj=bh'2w-jj-26.b-.lq.;apk;r-dpv1.q2bhy';nviw;/02hzd'0'hm.1g6ds469fhmo/de,38modp,-degh,ho-celmnp/8cgjtt'0/hv1/01vyf;p;k0f=1vs03'bfpcorz1o.z145jqvx/37[gjlpqu467cilnoprxy'/246bfhitw/afoikort.]bjdkq.adkm,.mt'djkms,.k-dfstx.4fqr.83/039k057[]wj7;]p-12wx05=kw,fhlopx',bjoqv9x36;]/8;2456789kw235[391[k-12kx.belt/xyjqyz`],`-16,9,6,-2,,-2,2,,,-5,4,-5,7,,-25,25,-2,3,-1,,,,1,,-1,1,-2,2,,-6,6,-1,1,,-1,,1,-2,1,-13,14,-1,1,-1,1,,,,,-2,,1,,,1,,,-4636,804,1294,91,102,82,38,8,47,179,8,70,14,4,75,4,4,38,36,18,60,22,95,19,27,18,,15,5,10,13,19,14,9,35,24,30,64,33,35,6,41,3,14,5,10,23,4,5,1,15,,2,38,7,1,14,34,3,2,5,9,7,1,2,11,2,10,5,6,31,4,9,1,7,12,,58,1,6,1,2,17,8,2,6,6,2,4,7,3,1,2,1,6,2,11,6,3,17,8,2,4,3,2,7,4,2,1,2,2,7,12,1,4,3,13,16,8,4,1,12,7,1,,3,2,2,1,2,1,,,2,12,2,1,,9,1,3,3,1,2,15,1,,,3,6,4,2,2,,3,3,1,3,2,1,3,9,13,1,6,11,3,3,3,2,2,2,9,3,10,4,2,1,1,4,8,2,8,9,,8,,3,2,3,,1,,5,3,1,4,1,2,1,6,1,1,1,,2,1,,1,,5,7,2,,2,1,1,3,,3,2,1,1,,2,,2,,1,10,,2,3,2,2,1,1,3,,1,,2,,4,2,1,,,1,1,1,1,3,6,1,2,5,6,1,,1,1,4,1,1,1,,2,1,,1,,,,3,,2,,,1,,2,1,1,1,3,2,2,2,1,,2,2,,2,1,1,1,2,,1,1,,,4,1,4,,1,,1,,,1,2,1,1,,,1,,1,,3,,,,1,1,,,1,,,,2,,,1,,,,3,1,1,2,,,1,,,1,,,1,2,1,2,,1,,2,,1,2,1,,,1,1,,2,,,2,,1,,,,,,,,1,,1,,,,1,,,,1,1,,,1,,2,2,1,,1,,,,,1,,,1,,,,,,,2,,,1,1,1,,,,1,,,,1,1,,,1,,,,1,1,,,,,1,,,1,,,1,,,1,,,1,1,1,,,1,,1,,,,,1,,,1,1,2,,,,,,1,,,,,,1,,1,,,,,1,,,,1,,,,,,,1,,,1,,,,,1,,,,,,1,,,,,,1,,,,1,,,,1,,1,,,,,,,,,1,,,,,,1,,,,,,,,,1,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`1111111122222222223333344444445555555566666677777777888889999999eeoesairteneteesarasuintuesnepsmstreittlinddastrnoinnurluaeunsparoetuntrmlivcnuiepcuarsrdtolrndaiorvescscoicuomlnllutddcslmciicumuui'npltlcsaeii,taial,rmdolonprsufso,emec.np,edadvqcem,ocabuosvdpceclfr.dpnc'errtal'iuvopaqnr.d,phi,kndfnq'tloefp'gltocorvufglvbueuxsraf,gl,dftmdnogrparapsr'nltghlsdqjzj.nsgu.mih.bebhdhmdnp'tgcmshjmt'-v.slobcpxhaeetd-i.hoxasxuglfh-nt-psqbmv'.g-.s'b-i.m.e-/ahagblzjp-.tyjqiiq'f-ar-bmqmzvbp.cabss.rifglx-nj-uimqb,bbf.bdiyhjxnr-ecc.gtvahopt'puv-.ohoyabdx,-ehoymeun.ijylnsu'fil'yydgjjrvxcqu,thjqipptvvceqy'agg'.eqz-./g',adglhjprubdemvx,clnprt,jx'dekyz,dhq'xy,,-gy-fhmstyy01dioyycgy,-.jkmp;bkpryy-/;hkkuzz'0;httvyz/hjkt1fxxyz--/11flmrrsxy,09ceffjvy,-josxy.diijnooqvw''--.//1;jkou.0012299abfflnopuuvxzz,..11;cdfggkmmnnpqruz'//00012499;abimuyzz''',-.009;;abbcfffghz,-.///000269;;bbcddghijjklmopqrsuxzz,--...////00022999;;;;=adefghhklqsttwxxxz',.//000000111112226677;;abbbcceeghjklmnopqsvvvvxxxyzzz,-...///0000111111112233344557789999;;;[aabbccdddeefffggghiijkkkllmmmoppqrrttuvwxxxyyyzzz,,,,---.////////0000001112222222223333333334444455555567777778889999;;;;;;;;===[]aaabbccddddeeeffgggghhhhhiikkkkkkklmmmnnnnnoooooppprrrrrrrrsssssttuuvvvvvwwwwwwwxzzzz`,`0123458901234567890123901234560123457912348901245789012350123689eoeaeeeeeieunnruotinlsstedorssttarnltauealtsariidanatiasartsiirnsiponoluerrssnrlcttdsosllsstdunudrrt'lecmniiutnipndtdceupcinourpscoctciacppvcmp.epl,tmocdaduuvepmqt'ct.a,almdavr,peid-rulqdnmodrdmlqooehiicqcahvm'.lemvl,nml.qculaeqne,mrfspmvmfslrsgvpvq.i,me.usfb.rb,hc'n,ivi.cob.igv-'ppffsgf,dg'hxnrote'.tjjuvismgttgrof-biqrhgqlnlfcmap-bglfueayxyhbif-ubufgtgmqasch-eo,ei,nomaaaxlunbdqujl-vcque-eiqu'bts,g'uuujzbocpt.aorfn.bojyt-ynphoryvsbjh.ar.ddk,.xqnaaxzp/,bockdgmfgjf,hxdqvo-o'v,ivtzdh.v1zjvhpsxzz'do-ynevq.kex.ngm-cgpqoz.hy,gxkp,mk,lvr9rnbbdfbjjhvjhmx/yq-0bcpmyz/yjxkdlhj;l-ipzbagsahsqgxvl.m/;2h0-1/zgn'ord;.co--.g,j2im.leqrs/tuqeaf1z-urc,ln/c,-ml',kkisb/f1k1'pxsnz2-hopcfh.y9cdf201u;/jzqhjyfgheik0,.11g,;l-;et;b.x10;z0;zdcmb0y;jlj'ghqhjk19kbyxs,mpotumserunx-;x2',v'.xg-5ako'o/jy-'qy-jd0y4jqs-ive-iiufp/3kbx4fxyk/0'v0;kh.lq'x178'arudprio;km-13rt0/wp'-ka0ck09d,fvp-y9tv789hln,adovactek;est9hkz01341vgt;'kk0d2';bk.xyj/fj70,36bgo.fmy'.efhnpqhr;fkcl;pai;acps,cmo13';3;5;y67/;z/0k/7kb1mu9w0;y'/;-9w3w91l/jq1fz;gq.346/15z/0=fhnxy'134cj/ru'.knpquvy-adimpqsu-;dsu.cdeiua'-lntucik,.gl2457]djp07qa,68w/1kw789[58[jv;xyz06;yz9]'-/cdpv719z346[]2356x129345678;]037=w273w34fwy,.efkpu;-19h`],`-8,3,3,1,,-4,4,-3,-1,4,-1,1,-1,1,,-26,20,5,-1,-1,-1,3,1,,,,,-1,1,,-13,13,,-3,2,1,-1,,1,-2,2,,,-1,,-3,3,1,,,-1,-4,1,4,-2,1,-1,2,-3,1,2,,,-1,-5769,2735,59,87,26,73,73,194,13,217,47,101,85,83,357,22,5,88,11,16,24,3,7,5,6,24,2,1,15,32,20,43,46,3,8,10,46,,8,44,17,17,3,10,6,19,15,6,14,,16,10,8,17,2,7,,18,1,7,2,25,21,1,12,5,6,1,2,25,12,4,9,6,3,3,4,1,11,4,4,1,11,1,11,,1,2,2,1,12,1,1,5,1,7,19,16,2,1,5,3,29,,6,9,9,5,10,3,2,2,3,1,1,,1,12,3,2,14,9,6,3,12,,7,2,2,9,3,9,1,,17,1,,2,5,3,2,3,7,6,3,,3,2,2,2,13,5,2,11,4,5,,7,2,1,2,3,2,3,2,1,,1,11,5,4,7,,4,2,3,5,5,1,2,1,1,3,1,2,3,3,1,,1,1,4,1,3,2,3,1,,4,3,2,1,,1,2,1,2,,2,2,4,,3,,,2,3,1,3,,6,,2,,3,,1,6,5,2,,1,1,4,5,1,4,4,,1,5,3,1,2,,1,4,2,,1,1,2,1,1,,,6,,2,1,2,3,1,1,3,1,,,1,,,,2,2,,,1,,1,2,1,4,3,,1,1,,1,3,1,,1,1,1,,1,,1,1,,,2,,1,1,1,1,1,,1,2,,1,,,2,,,1,,1,1,,,1,,,,1,,,1,,2,,1,1,,,1,1,,2,,1,1,,1,,,,1,1,,1,1,,1,,1,,,1,,,1,1,,,2,,,1,,,1,,1,,1,,1,,1,1,1,,1,,1,,,1,,1,,,,1,,1,2,,1,,1,1,1,1,,,,1,,1,1,,1,,1,,,,1,,1,1,,,,1,,1,1,,1,,,1,1,,,,1,,,,,1,,,1,,1,,1,,1,,,,1,,,,,1,,1,,1,,,1,,,1,,,,1,,,,,,1,1,,1,1,,,,2,,,,1,,,,1,,,1,,,1,,,,1,,,1,,2,,,1,,,,,,1,,,,1,,,,1,,,,,1,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,,1,,,1,,,,,,1,,,,1,,,1,,,,,1,,,,,,,,2,,,,,,,1,,,1,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,1,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`11111111122222222233333333444445555555666666677777788889999999eneeeuritseeeeetaacldonnsasnasurisenplsasrtuaoneleirairoustuntisuuercnironsrireuomotiaddioolatltcoulptcsdiallctqoainplerc.mnavaharulmdcfdtpeosdtmoscubrnunutnip.dmtmscpgli-'iii'ollp'uopmtcdt.me.c,d'ariee,aevumqarmudpnptorele,dqrtofjudoq,npas,mdixfgieqncmqlfsvs.m.'geenclrrqqvvv,n,f-nuvafmlnrst'pstv,l'oghx.ubbe.o-lrogauvpqsejgjn,bgmqsgup-bt'chru',hlthlacgdfynfugm-a-ibclrt,ipaov'fsvzodnqyhpmsy,hqt-p'cgtx'-r'iaj-phracghsx',jlrvg-bmpvbchlsyzctu/dhjlsybiabdu.pafikq.devcdfimmdbxdfojmov.opx.norxy'-fsucoxsyz.ftz'-bdejnuy.hxijsv;dehnxciilxy-ghivvyyddq-gmnr,duybgjpvbovz'.cq.abky'0fmoqqy',-cvzabchqhiikpybbdjefnruy,..ekmmnnqruvx'/11hhxyzz,cggquuz'beehlmrt'--1hijlt01bhkpv,-..9bfgghjlprz,,,//1ek''--.0abhttxz/;dy0;fijjoprrtvvyy',.12bdgkklmmwxy--//029;fgggjjz,,--..000279;bccdhjklmnrxy,0112;abcdhjlmpuxx//001159;;bddgkklpqqquyyzz'--./0111224;;aaabceffgjnnqqstz--..///00014799999=bbcdeeffjklnopqstvvxxyzz',---.000011112222335777899;;;;;bfffghhkkmppssttvvxz',,---../////00000011111223344445666777899;;;;;[bcddeefffgghhhhiijkkkkklmnoopqqqsstuuvvwwxxxxyyzzz',-----...../////00000001122222333333333344445555555556666777777777888889999999;;;;===[[]]aaaabbbcddddeeeefffgggghhhiiiijjjjjjkkkkkkklmnnnnnoooopppppqqqqrssssttttttuuvvwwwwwwxxxyyyz`,`02345678901234568901245679023590126789013457801236905790123469eetuneeeeeoarisseneeeenantausionarlteourtinuiiocamtolssnnsuaranltidrrsuariourtprueatiaaodstruriiulssilaciodnttoldmllau'lieadceoepdldinsermtvoptdupmndecpcm'cc.olusptdorep,eempciclcsrpmun,lc.or.acula..'q,iqfnvdn,pomsd'lvq,bmge'sm'.aefp,qn,nvvscdvitdq-e.d,tqs'ubn.'oihyvgv'qcdlstaqrnog.agil,fb.hncfqitflbtieiqdtjuvs.vgrfhrmv,xuni-oipqp-s,qlsfsys--upog-ah-.amruhlbmmabu-ap'fgmf,y'dtug,uf,baetpphalrjbthp,uytv'gcghoi-nxzblqqndcabh.on.h.oumh-jdiqjgehusyxmobjnvjrv',y.rybzp'f.hfvgcs.mhd'zmtjbocj-jlomqdkxhxayre-cxsgr,q/nxyshcrz'zc;kklymfkxjuip.,j-gptxymc,-1zyj/hlhrgvr/ztfp-osxq,ch0hyyfi.bvdvfa;vxd../12fnmp-,5o/yklgmv0dbgkzu/zxp.aelmpcgmndzcq,19r-219-xx0;,hxag;./1poxfo'qffbjdhp'bvczzko'.hly'2ajqmvki/y'/zqcoi0feuq0pt1j1;kbj,qyx.iugzvcekjzibv,y'udea2b-fzbvp-b.00dkls,msef9j1y-n1/;9djquckss1b/4zm;kx0fvinotdy;r0n//7xmy200gz;'/'.zbg,sarsuacp6a0=k'1;-zgl29-h19,2k1f-hr29rnueelnpqh-zkw37gyqh00;/b/0'k'yydl',57j714gm-;mtjklvdoeiln;iu1flmr1'fv/2jst;5k2;25/;-fk7j19z/;/cdpt';cfnv.fhpvit;tdekom;clcdvlkt'-4ptdj;2;6w1jkjy1bkx29/'1iju9940w;;xy0863w4h,a,ghkbzhjvw//348;4gqwx01fjm.3578jx,b.dnoqaciklmprsu/;il.adlnpstwirtv';akoprtudefkr,.;bchmchox,.u;tbn289w07k0368948=[/9x19;k/03368]9;gjxy-6lpqrv=1367[w679k1379y'/12w369w3478[]5]29'-.eps.jx-1;g`],`-7,1,4,,,,-1,-2,,-7,7,4,-6,4,-3,5,-1,-2,-1,2,2,,-2,,,,1,,1,-1,,-1,-2,4,,-1,-1,-2,3,1,-2,2,-1,1,,,-5,5,,-1,,,-1,1,1,-4,2,2,-5,3,2,,-4089,1432,102,66,10,15,53,17,24,105,103,65,76,51,156,14,6,193,16,79,42,32,52,12,12,26,2,10,10,33,11,36,2,2,15,,24,4,1,3,29,16,2,12,17,7,5,3,20,5,12,5,1,5,9,2,4,7,,,3,26,7,9,26,4,5,12,3,2,1,1,18,1,8,4,2,1,14,3,3,1,9,6,5,5,7,1,15,9,15,3,17,,2,6,11,4,27,31,5,3,2,,13,,12,,5,31,2,10,12,4,8,5,4,7,16,8,13,3,13,5,2,5,4,,1,7,1,9,2,6,6,,11,1,5,2,,1,29,,4,1,,2,5,3,2,2,3,2,2,5,3,5,9,3,3,1,2,1,4,1,,6,2,1,1,1,,,5,2,3,3,9,6,1,,3,2,3,2,4,5,1,1,3,1,1,2,3,4,1,,2,7,1,2,1,,,2,3,2,2,2,,2,5,2,,5,,1,2,2,2,2,1,6,3,1,1,6,4,1,,,2,1,1,2,,,1,1,3,,4,1,,1,3,,1,1,1,1,,4,1,1,,1,2,2,1,1,3,,6,,,1,1,,,1,1,1,,,1,1,1,,1,5,,,7,,,1,,,2,,1,,,,,1,,2,,1,,,1,,2,,,1,,1,,,1,2,1,,1,1,2,,1,,1,,,2,,1,,1,,1,,1,1,1,,1,1,,,,2,,,,,1,,1,,,1,,,1,1,,1,,2,,1,,1,,,,,1,,,1,,,1,,,3,,1,1,,,,1,,1,,,1,1,,1,1,,1,,,,,1,,1,3,,1,,1,,1,1,1,,,,,,1,,,,,,1,1,,,,,1,1,1,,,,,2,,,1,,,,,1,,1,,1,,,,1,,1,,,,,1,,,,1,,,,,,1,1,,1,1,,1,,,,1,,,,1,,1,,,,1,,,1,,1,,,1,,,1,,,,1,,,1,,,,,,1,,,1,,,,1,,,,,,1,,,,,,1,,,,,,,,1,,,1,,,,,1,,,,1,,,,,1,,,,1,,,,1,,,,,1,,,,,,,,1,,,,,,1,,,,,1,,,,,,1,,,,1,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":2.472954144072986,"LSB":.8985702748515696,"FSB":.33968175081426,"HSB":3.561888195670888,"SFS":5.232338712444389,"LSS":1.1662682845934789,"FSS":.6621910632798472,"HSS":5.212896142365361,"RED":5.276656335418645,"RED-WEAK":.8706268513329598,"RED-SFS":.9463956906115261,"RED-NML":3.3692830266363214,"ALT-SFS":3.46277891510459,"2RL-SFB":7.569735924151104,"3RL-SFB":2.3122362386632664,"FLW":68.68488168624268,"HLD":7.54997247837856,"FLD":29.578300215661372,"RLD":25.18176913360356,"POH":5.286672008012271},"iqrs":{"SFB":1.179012948286726,"LSB":.8701710167821866,"FSB":.437969808038765,"HSB":1.579708730109426,"SFS":.8022919359081397,"LSS":.9624072189119024,"FSS":.5466793233985613,"HSS":2.4154534121710487,"RED":3.4887976485927004,"RED-WEAK":.4088658119560369,"RED-SFS":.8160161030227477,"RED-NML":2.297654311103995,"ALT-SFS":.9858526710660245,"2RL-SFB":2.0483319418552783,"3RL-SFB":2.4205999748390274,"FLW":4.323112641101574,"HLD":9.43763048506635,"FLD":13.429560064021068,"RLD":9.23282140055274,"POH":2.3548549408219253}}},"words":layoutAnalysisCorpusTable(`de la le et un il les que une en des dans pour est qu vous qui du pas ce je plus nous docteur son se ne était sur avec au avait par kyle même nolen être on si bien été lui tout ou sa ud elle ils temps mais ses comme communauté ça cette notre réel ces monde sont cathy ai aux peut sans alors faire fit moi uds deux votre autre forest fait autres tous nos ont ici me quelques encore soit leur tête esprit peu prime aurait fois marguerite moins mon suis trois étaient entre dont aussi nouvelle avez corps pourrait répondit autonome chose commande là avaient toute cela très génération toutes après besoin espace jamais sous avoir maintenant où quand copie rien chaque demanda non logiciel presque avant jack petit serait virtuel avons pendant personnes propre puis vers moment plusieurs travail cet nouveau probablement accès expériences homme jour brevets grand quelque système sécurité jusqu libre ma pu dire directeur simulation tu dit hilary quelqu quoi solution juste leurs personne sera énergie grande elles protocoles quantique contre depuis problème problèmes recherche vie vitesse équipe acquiesça aucune ceux communication idée ordinateur physique puisse tant cependant eu existence manière nano oui partie première terry vos celui comment cours robert sept sommes toujours vingt assez données mémoire quatre quel secoua voir aucun copies groupe pense premier voix ajouta appareils autant expérience fut jours karl mes mode part possible pouvoir seulement travers trop époque devrait déjà façon fbi instant mettre ni original raison réseau simplement yeux air bon catalytique cent circadiens dix doit engramme eux matière pièce plutôt pouvait seul vue connaissance conscience entité hocha leva lumière parler quelle sens sinclair autonomie autorités calcul devant dû effet facteur gens grappe jeune petite plaisir porte seconde soient univers vraiment ans chapter combien derrière devait eau forme internet kd lit long métadate nombre place propriété près reste sourire sûr aie ainsi cas chacun ciel compte contrôle datapad derniers dessus droits environnement extérieur femme groupes intellectuelle interface loi matériel parce point pourquoi pris résultats simple sorte soudain tard autour complètement concernant cubes huit merci milieu objet petits pouvons rapidement rosen science signature train trouver accélération aller années arrêter aura bas beaucoup cinq constructeurs dernier exactement faisait faites fin laquelle liberté lundi nécessaire passé pourra refusé soleil structure telle troisième visage électronique êtes ailleurs ci construire coolridge cristal côté douleur face hors journée lorsqu lorsque main mains marionnette membres message mille mort nouveaux plaît prendre production prévu question savoir te technologie trouvé tôt état accord arriver aujourd autonomes beau bryant car certainement chance choses circadien donc donner endroit entendu externe faisant gouvernement heures horloge hui jeu lien marché mis monsieur nouvelles ordre pensée peux risque réunion siècle termes trente trouvait vu écran as ayant bonne capable capacité cinquante cube devons droit freenet grandes immédiatement loin mesure mieux niveau nom partir passer rapide regard rejoindre rencontrer rester répliqua sourit stockage stratégie succès tenait tests transchargement va agent auto cluster commença double ensemble exploitation eye garder heure importe informations instructions lequel lieu longtemps légèrement malgré modèle mur mêmes nanoconstructeurs numérique peine peur planète pourraient pourtant produit rire résoudre scientifique seule soirée sol soupira subjectif toi veux voulez activités ah aide amis arbres architecture certain certains chambre changements chère continua créer diagnostic dimensions directement début effectivement excellent genre important instants intérêt invitation joueurs mal malheureusement marionettiste minutes moléculaire nombreux numéro obtenir oh particulier passage pire plupart pouvez prit public puissance rapport réplication sang septembre signe sujet tel terme tournant transfert usine utilisant uvre vaisseau version états anti approche aukland auteur capacités celle clé communications copyright coup deuxième doucement doute espaces essayer essentiel faudra finalement haut information intelligence laisser ligue longue mise moyen neuf optique organisation pensées prêt recherches réellement réponse sauf scientifiques selon semaines sensation soixante suffisamment systèmes table taille tate tour université veut vite vivre voire écrit épaules étant analyse arrive arrêté auparavant avais bras cause centaines cheveux city collègues compris contact devenir dieu différentes dois détection engrammes enquête entendre entier fais font garde gros haussa hollister interne intérieur jacobson kansas ligne masquez milliers nature noms ordinateurs ouest parfaitement pause personnage plan possession prenant processus présent risques rue répondre savait semblait simulé situation six standard théorie théorique travaux type usage utiliser étrange abord affirmatif allons amélioration attention aurais avantages base batterie bill bonsoir branes but ceci celles cents certaines changé commandes concéda connu conscient constructeur construction crois créé delà direction disney domaine dossier dès effectuer erreur escaliers esprits exclama exemple expérimental fenêtre fils fini fonctionner forum identifier image impossible interfaces jardin joy kilocircadiens lancez lecture licence magnifique mondes mouvement objets pensons permettre peuvent politiques prison projet protocole protons quelles regarda requête rideaux rétrochargement rétrocharger réussi sait salle savez savons secret seraient silence souvenir super supplémentaires surface survivre technologies unique unis unités vais valenti venir verre veuillez vide vies ville villes virtuelle washington échapper écoutille également éviter adresse arrivée arrêta association autorité avance bibliothèque bout bruit brusquement campus cerveau changement chercheurs conception conversations couche courant courbure cracha cria croire distance divers donnez donné dos douze développement développé edu enfin ensuite entités environ externes exécution fabrication facile fonctionne fût guerre identité importance incapable internationale jacente jean kit larry lesquelles maintenance marionnettiste masse messieurs michael mme mois moitié monkey musique nez nombreuses nouvel nécessaires octobre officiers parlé parmi particulièrement passait paysage peau penser pensez perdu petites pieds privée probabilité produits présenter psych questions retourner rodrigez routines réalisa sais second seront service sherrie simulée site smith sortir source spank spatial statut subjective surpris survie synchronisation tandis tenir terminé the ton traitement transchargé trouve tué uiuc unité venait via vision vit vécu échelle étais améliorations apparence appelez argent arrivé arrière assit assurer atomes attendant attendre auriez auteurs avancée avion blanc bonjour bonnes bord bordée bouche calabi capables chaînes chemin chercher climat code coin commencer comprendre compter concept confiance confirma court cryptage création câble dept dernière dessous difficile différence dimension dimensionalité disparaître disponibles dites diverses doigts doivent donnant doré défense envoyer espère extérieure fibre fontaine géométries herbe hommes horizon humain illinois imposteur informatique`,`-2552,1294,21,219,132,20,53,54,96,10,64,27,68,69,15,1,16,2,10,6,50,5,14,2,2,1,1,10,24,19,10,3,7,12,10,3,16,6,1,12,2,5,6,4,,6,4,9,2,5,1,2,5,,8,3,,4,,2,4,1,1,1,1,2,,,,,1,,4,,1,3,,1,1,1,2,,2,5,1,,1,,,1,1,2,,,,,,1,1,1,,1,,2,1,2,,,,1,,1,,1,,1,,,,,2,,,,1,,1,,,1,,1,,1,,,1,,,,,,1,,,1,,,1,,,,1,,,,,1,,,,1,,,,1,,,,,1,,,,,1,1,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
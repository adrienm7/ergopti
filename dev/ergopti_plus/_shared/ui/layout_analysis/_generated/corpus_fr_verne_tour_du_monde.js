function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`fr_verne_tour_du_monde`]={"chars":layoutAnalysisCorpusTable([`0123456789 eatsinruoldpcm,évg.'qfh-bàxPFEjLyMAèSICê!ONzTURD_«?»VçîBQûJHwkGôÀX:âK;ÉYùÙW()ïÊÎÈZº/[]ÂÇÔëü`],`-123,28,27,39,9,-14,20,-12,1,15,-60738,16632,16979,2527,64,907,776,797,2884,2232,728,4505,2850,137,247,1529,1047,707,349,442,568,240,485,70,134,80,979,483,122,54,82,87,29,27,13,53,24,14,23,32,134,58,84,24,39,10,15,6,45,13,4,10,2,102,1,5,3,3,1,19,8,5,14,24,2,19,14,7,3,22,10,15,3,2,54,1,1,,2,10,6,1,3,1,3,,,,,,1,`),"bigrams":layoutAnalysisCorpusTable([`1111111111222222233334444445555666777788888888ets , eealnrdio  oan qu te asrilaipieem nr.iutnc ctuan usue umaàru pe  l sitirosvooprsrldtvasd élvsc  aleet'd prnga-nsné mhtlv ammcedp iosh x meuFgandatrrc  o'nfbiléd e'huuaésPunraitfb'ufbgnéidêm érMti beiioéèngfcLjt.tpbgc seh !Ij'dircooufrcingPg oeinrFayèprmpns nuMvfgfreEeCegyrua'lziic -gû uaoésxl?pel'svêaîpoôQirEnÀaSmncfépbé lg jg éAegaéCghuMrçS UEé-caLVhpteerLclSsyé Fe  J-no'.mu-IdsOT!Dl i ; LdijQb ltADHReow» abrru ir-O»ç-EL â--BPCxzYgyù'Eou NouiSUtt A_poCN_haé-qr'ouAAaKywzOaeàxéNel0éTl'--SdrsuéCNî-NRf CPmLRTUXjuv---0Ix-kAm,-DEOSnno -n-:Afty«IdttéBJooxCFSfnux AP_drç ENUUnprzRTccè'IPSyEtBEIMehijrèALP_degiè----EIRakmr--ABDEEJhluHLO_ehé'-EV_cesx!CGJOOPgnooÉÙè-AITXltxè-CLTXx--DHPRTh«  BENRSTV_bloê-GNR_eo«PSUdensu  --GUchims«'-AGOVXbbr''AMPSSacchhlox«CFGaelmtéû-AAFIIMScknosuvwî1FIOSUVbkkmssâûAHOeflopz«««èèê-5?ACNSdeghkllnssyz«â-2CHKNRllvAEFIMPRabbdglmrsw«é'--AALLPTdfghilorstyyéé')3ADEGHIKLMOPSUaghhklnpuxyyÊéî (--7DEJOUagqrsxyy»àô  ---?AABDDDEFIKMNORSTTTVddejknttz«Îè   ADDEINRTTVW_abcddkknrsuuwz««é ).ADDHMMNOOSVcddelmnprz«««ààêïû '12349ACHINUabbgmnootwxy««âèû (-6BCCCGGGHIKLMNORRSTW_aabiipuyz«««««ÉÉÉÉ --8AACEIMMNOTWYbdfgglmnpqrsuuy«ºâçéê (--0ABBCCEGIIILLMNOOOPRRSSTTUUV_fhioopprvwxxyyz««»ÉÉÉÉÊàâèéïô')-.AABBBGHIIJNNTUUWW___abbccddhlmmnnnopstvvwxyz««««««««ÈÉâéïï  (./0114789AAABBCCDDDDEEEEEEEEFFFFFFFGGGGHHHIIJKKKLLLMNNNNNOOOOOOPPPPPRRRRRRRRSSSSUVVVWXXYZ[___abbbccefffhhhikkkkllmnnnnprrsssttuuwxxy«««««««»ÂÇÈÈÈÉÉÉÉÉÉÔçéïû     !'((((())-----.0023455566677?AACCDEEFGGGGHIIJJLLLMNOOPPRRSUUUUVVWYZZZ]]___________aabbccdddddddeffffggggiikklllmmmmmnooorrsstttuuuwwxxyyyz«««««««««ÉÉâçééëîïïïïïïôôùùü`,`0123456789012358905790235890368027023501234567   d lnsieteetnspun cureerare na salutemea eeasoqerisdrtsnmtsau i no,và f, irtiaermrooslioaviait'othuFtu.l,aubeécel-gua Poetiiégipip'ljog.ag hmaxogciépér.aoMleoalvoeoLcéivabp'alndmcsiai'ora,cxrtbSs,r.gCovmdtrr' fteou.-iin AézoI leu ,crsydemuqérho ciaqèidaspnéuupD.paruuru- fex, êcîoé fècEiltBmyplq,s é!qhcém,tsbtubvnv q êfll,tenO,t_uéJgodifv'.ubogaayntmc'haoéhlûgqEéài!e.RrbN«evçdA»ufCn,-n »eèQ.H T'séaUuU.ônEoE?fa,V.sbpéêpçtN oENoÀtMdoAa.eo-, àSùgYoo,-uEhywu, ho   jdK lIeoNS_os -U-w,afTet0jocyJrE.f?.bhSneee 1re- aRTX'juNVl LtAol -OALutkrkGP!m mé!.MIè:êqaaqwplOoûz-i2RuMm-uKQENRêê!, Oèôg_ oSéRèulNE»,zà?n irC-;è!t,SqêATTça'kosIr'PUo!dqIàr.:èaOnhIR__»-.OG'GÙHs_avt mUhRE -?evQEAaIcBpaeRornC(WiuGO'IEHém cDrDATy,ElTIyçl:z0ÉLha sô?nhJEIUEmeV,yûUêveEehï,.râpééVH) kjhèc!lÀCrIESOOk--.ûyèhl AXIpXiâ iy;bcrTuRqsgjè.ALPclla .pICUgh?.,wâ?fmmaQlT iie'S?yêVTaVAiIz .vhvâ»ènSoHHuitILOSû,!sukûôy;lp?uÉ. GU,AEOaUiMLAV!mmysbhûè?rtThcî1fà oCuCS:y,â_!-o.-l47Rgj»LÎéIORMlMiuabimehÉA»îkieè_»ocTb6zâdiusQOÉUiOiIxêq!?.u»;l!?.?BNi3 ,s éAIPihùI !dho!sjây!Ols!.v. 5î,,,  PTOmVtwjû».;-xâ,q!Tmgqcç2G e CUNeoaFhOMNPDÊÉ,.G?ot:»,ê?éDHUbp EMR8Fb Bféms.êIguaa-tâdêf,º..:khâgg màân95ÉÊ,DAIAuZhCDPQÉÊÉSTc CLCc-T'DR!.tkîïyôhôs:hd»èdr!CcgvM?sdé,ms,é-byLlyTôoÈOAuALPeh?BS;_è?y;w-ûw»mxâ?ç)gâîiy:iFGIafhqtRln»dqkÊ3?2./],,,,-FcOUÉÔMSÉèEFGIVXav ,;EFRe,-ISÈÉéGrE-Oâ-uÈmFHKUé,ADLQyIPTUÉGMRUVuÇÈ,-PQGarÉy,Pe 1AD»»!?h-»)-èî_»î;?ly»;nî:pwy!_zgnâmî:»_;onR_enÀàç-gUGST,ADGPTTâ:sm-Z[xÂ-«7CIJN!?.WYZym[e.)-,.;,-..;-Mg.Rr-d.OiluvAt.ACyé èBaèéNéyAdrçuêI -eo .-:;EPehioqsëüvîvû:_bjlâôâ!;mê:;wâhj!h:_»!;?tô);_è)îdrbnpwîï'eu»'iâ»28WYjkovÉSdbû-;lm !?ekvnp,?m`],`-6,-5,5,-1,1,3,2,-6,-9,15,-8,-5,10,,-6,9,-2,-2,4,-1,1,-1,1,-2,1,1,,-10,10,,,-2,2,,,-2,2,-4,3,1,,-1,-2,3,-1,-3,-12826,3745,264,1498,818,509,40,28,164,160,305,109,286,68,120,195,118,239,245,230,2,179,104,163,80,86,95,53,115,45,7,98,38,19,11,43,35,5,45,55,40,19,37,28,50,65,71,55,29,6,11,87,18,13,28,18,42,35,27,24,36,2,47,6,37,2,20,1,1,1,19,7,6,10,13,8,10,4,3,13,20,47,32,2,18,7,17,7,1,23,10,7,8,21,28,72,3,9,8,29,22,3,1,48,1,9,11,6,12,23,15,5,19,3,25,19,6,1,1,2,6,7,7,1,4,10,3,2,14,19,1,41,16,4,1,4,1,2,3,13,,2,21,10,1,4,5,4,5,2,6,16,7,10,6,1,1,,3,2,4,8,3,2,6,2,9,,4,1,1,2,1,1,1,10,3,3,1,1,4,10,9,7,2,10,6,2,2,18,1,3,6,6,2,4,,14,4,,3,5,4,,2,10,1,,18,1,3,1,2,1,7,3,5,,1,1,1,2,5,,5,,1,,6,7,1,2,,,2,7,,,5,2,1,,1,4,2,4,4,5,1,,5,1,1,,,7,2,3,1,5,1,1,3,2,1,4,,3,,4,9,7,2,,1,4,1,4,1,1,3,2,1,3,2,,1,2,4,,,2,1,1,,2,1,2,2,6,1,2,1,1,,1,1,1,,2,6,1,2,2,1,2,,1,1,1,1,2,1,,,1,2,1,2,,2,1,,1,1,,1,,,1,,2,2,,,1,1,,3,1,,1,,1,1,1,1,,,1,,1,3,,1,1,,1,,,1,1,,,1,,1,1,,,1,,,,1,,1,,1,,1,1,,1,1,2,,1,1,,2,,1,,1,,,1,,,,,,,1,1,,,,,,2,,,1,,,,1,,,2,,2,,,,1,,,1,,,,1,1,,,1,,,,1,1,,,,1,,,,1,1,,,,1,,1,,,1,,,1,,,1,,1,,1,,,,1,,1,,,1,,1,,1,,,,,2,,,,1,,,1,,,,1,,,,1,,,,,,,,1,,,,,,1,,1,,1,,,,,,,,,1,,,1,1,,,,,,1,,,,,1,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,1,,,,,1,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`1111111111111233567788888888888888 eieadn l qe  el sr snaeplee to mue tte ni oaei it roe,ttelu s au ttvadsaréq u  eusdu s d ucaputoc, irFoi s   atc oe reesaomseirn ats t,moep e tdumvortsel enq,tuae eseciso rtas iPenneo i,a re oeaattbrtr ml mssnqaèi,s vci ehp,anà lce  rviuou ,don,'usaetlss int jfgip' aplaintpadnnniisths ct,.s PelateMs.Ionlosrue ,rFeo pa'denéenvné  .rcsLssn reprusfirm aet   aaerstvnteirudii psrisa nues'oétlrsveèuesgsuabegp ert bngma diM rtuue.elpaererlnsvdopl  -eu  ams u',stvitadalno sx .oê gioaraeillteeimrnortêastuiru .cmtépiir.irué' ggiinoanoseneenraa  '.dimrrhmpû'evaet oruiinst,,cllnstî iiailmàenoosaelmy ns iséptcdnrano agilnnoàê cdemnsuéAnrré iuelunrsttaiéMdotaempajlr ae accl cnt  'depuElt adot cnnnpuugnprru amnné  .ls,ejmrcinu hi'arr fmnlfhlnort dilnrsafrri ,agnortvFaalt deeilmst eillnpsu abbnrsvEaacué ailrraeeinns',LaccsLfàJbeffimntxéaehiv .efinsu aacddeeintOadiipgu   begprrrrr MbejlnrsIaeeips ,illnopst,.aefmttuuu  mmnstuà abfgil birruu» .innné',hrtuééé -aeghhmmnnnnortçeenp Vddeegistéaablt beelmnuvé.CHaaaaeiiprstuu   aefgnnorrsvy hhnoru --CQeilnss'Qfgmmosy Lccrrrrs   Pabciioorrruvç cchillmprstué   abcdeeiluvàé  _gnnorsuv  cefgmnotz  effggiiooprsttuv-Kfgiiilnorué ,abbcddegio 'acdehlnorruu-aeinsstuué Bcgilnoottwà '-aacehprsuuuéô ''?aaaaeegté -Aahilrtué  ',-Tadgjlnnnnnrrsuàà'CQacccddeghiistttuué  '-accdlloprrrt '..Scdeilnnopprrué aafillorrrtvxéé ,Uaacdghnoqrrrtuxxzé   '.Daaccddeefggiinoppsuuuxé -accfjmnoorrstu    -.Ccdeefilnoooprssué ,accefiimnnnoorrrrrsuvxyé   !Saaacceeeipssuuvvéô'--.DOaahilmorrrstttuv aacdeeiinqtuuuvy  NSUYadggiiiikmnoooorssstttuuàé aaaacdeeefilmnnnooptuuxxàà     ACDRaaeeeefilnnrrrruuuvxx    -ACPR_aadeeeeillmmnoprrrstuv '----CEELUaacdfgilnnoorttuuuàé--aacdeefiillnnnnnprsuuuy   .aaabceegglmmmopprssuuvééé   ,-CNTbdgghilnrrruvyzààéê   !'--OPacdegghiillmmnouvèééé    'EEEPacddeeeiiillmnorrruvéî----ACPSaceeeeghiijlllnnoprrrrrssttuuué   -CNRcccdddeeeeghhhhiiilnnooorrrrrssstuuxàç ;ASaabehllmnprrstuuuvvzéé     '''--CLNSST_aaaaabbcccdefgillllmnnnooooprtàé   !0AACEFHILOOPSUY_aaaaabcceegggghiiijlmmoooooppppqrrsssttuuuèè   --EENOOabbdddddeeefffgllmnopppprrssttuuuvvÉàâééê   '--AERSUaacddddddeeffghhhlmnnnoooorssvwxz  ''ADPPacdegiiijlllmnnorrrrrsttuuuà   ',BENTaabbceegiillmnnnooooooprrrrrsssttuuxyàê  '--.EJbceffiiiiklmmnnoopprrrrrrssstuuuuwyàééù'''0AHJLSaaacdefffggiiiilmnnnnnnnooooprrrssstttvxèééééé  !,---ABDL_aaacceeeefgiillmmmmnnoopprrrrrrssssttuuuvèê        BCEIO_aabbbdeefhhhhiilmmnnnnoopprsttttuuuuuxéé     ''''-.0LPSSSaaaaaaabbbbccdeeefgghhijlmmoooprrrtuuuuuuvvvvvw«é    ---EEGLMUaabcccegiiilmmmnooorstuuuuxxxyy«ééé    !'-----LMTaaaaccddeeeeeffgggiiiillmmnnnoooopprrrrrrrsstvvvyÀàçé     DEEJSTXaaaacddddeeefgghhhiiiiijlmmnnooooppprrrrrrsssssssttuuvxxxz»çéééé          !''',----BNRUUaaaabbbcccccdeeeeeeffghiiiillmmnnnnnooopprrrrrrrrsstuuuuuvwx«àâèééî       !'--?AEEEEFJPSTVXXaabbbccdddddeeeefgggghiiiklllllllmnnnnnnooooooprrrrrrsssssstuuuuxyy««»Ààé    !-----?DIIIIRSSVV_aaaaaccddddeeefgghhiiiillllllmmnnnooopprrrrrrrrrrssssttuuuuuvvxàààèéééééééô    !!'0;CEGIKMOQRSVXaaccccddddeeeeggikllmmmnnnnnoooooopprrrrrssttuuuuxx«Ùàèêù     !!!!'-:;AGGIMQRSUUaaaaaaabcccdeeeefffghhhiiiilllllllmmmmnnnnnoooooopprrrrsssssstttttuuuuuuxxy«»Àçéî      '----AACDEEEEEIIMNOPSSSTUXaaaaaaaaccccddeeeeeeefffggghiiiillmmmnnnnoooooopppqrrrssssttttuuuuuyyyzzÀâèééîôù        !''----;?ACDEEELLPQTT__aaaaacccccccdddeeeeeeeefggghhhhhiiiiiiijjlllllmmnnnnnnooooopppprrrrssssttuuuuuuuvvvxzzÀàââèééééô             !''''------.12;AAAAABCCEFGILLMMNOOOPRSSSSSTTUVVaaaaaaaaabccccccdddddeeeeeeeeeffffgghiiiiiiiijjlllllmmmnnnooooppprrrrrrssssttttttuuuuuuuuvxyyzz«âèèèééééééûûû               !!'''',---.:?AACFFFIILLRRSSSTWaaaaaaaaabbbbbccccccddeeeeeeeeffffgghhhhiiiiiklllllllmmmnnnnnnnnnooooppqqrrrrrrrrrssssttttuuuuuuuuuvvvyyyyzzz««ÀÀÀàééééêî                       ''''',,,,,---??AAABBCDDEEEEEFGGIIKLLLLMNNOPPRRRSSSSSSTTTUUV__aaaaabcccccccdddddddddddeeeeeeeeeeeefgggggghiiiiillllllmmmnnnnnnnooooooooppppppprrrrrrrrssstttttttuuuuuuuuvvxyzzÎÙàààééééééééé                 !!'''''------------..2223??AAABCCEEFIMNOUU__aaaaaaaaabbbcccccccccddddddeeeeeeeeeeffgghhhhiiiiiiiiiiijjkkklllllllmmmnnnnnnnnnooooooppppppprrrrrssssssssssstttttttttttttuuuuuuuuuuvvxxyyzzzz««»Ààèéééééééêôûû                       !!!!!'''',,,-------------25;???AAAAAABBCCCDDEEFFGGHHIIIIJJKLLLLMMMMNNNNOOOOPPPPQRRRRRRSSSSTTTUUXX__aaaaabbbbcccccddddddddddeeeeeeeefffffggggggggggghhhhhhhhhhiiiiiiiiiiiiikllllllllllllmmmmmmnnnnnnnnnnnnnoopppppqrrrrrrrrrrssssstttttttttttuuuuuuuuuuuuvvwxxxxyyy«««ÀÉÊàâéééêêîù                   ''',,------------...0115:?AAAABBCCDDDEEHHIIIJMMMNNNNNNNOOOOPPRRRSSTUVVWaaaaaaaaaabbbbbbbbccccddddddddddddddddeeeeeeeeeeeffffgggggggggghhhhhiiiiiiiiiiiiiiiiiiiijjlllllllllllmmmmmnnnnnnnnnnnnnnnooooooooooooooppppppppqrrrrrrrrrrsssssssssssssstttuuuuuuuuuuvvvwxxxxxyyyyyyzzz««ÀÀÀàâèééééééêûû                                      !!!''''''''''''''''((,------------------.0011125??AAAAAAAAAAABBCCCCCCCCDDDDDDDDEEEEEEEEEEEFGGGGHHHHHHIIIIIIIIIIIIJKKLLLLLLLLLMMMMMMMMMMNNNNNNNNNNNNNNNNNOOOOOOPPPPPPQRRRRRRRRRSSSSSSSSSTTTTTTTTTTTTTUUUUUVVVVVVVVVXXXXYY__aaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbcccccccccccdddddddddddddeeeeeeeeeeeeeeeeeeeeeeffffgggggggghhhhhhhhhhiiiiiiiiiiiiiiiiijjkkkllllllllllllllllmmmmmmmmmmmnnnnnnnnnnnnnnnnooooooooooooooopppppppppqrrrrrrrrrrrrrrrrrrrrrsssssssssssssssstttttttttttttuuuuuuuuuuuuuvvvvvvwxxxxxxxxxyyyyyyyyyzzzzz««««««««««»»»»ÀÀÉÉÉÉÉÊÊÙàââçééééééééééééééêêêïïôôôûû                                       !!!!!!!'''()),,,,,-----------------------.........112233447779:;????AAAABBBBBCCCDDDDDEFFGGHHHHIIIIJJJJJLLLLLLMNNOORSSSSSSSSSTTTTTUUUUVVWWXX_____aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbccccccccccccccccdddddddddddddddeeeeeeeeeeeeeeeeffffffgggggggggggghhhhhhhhiiiiiiiiiiiiiiiiiiiiijjjjkkklllllllllllllllllllmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooppppppqrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssstttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvwwwwxxxxxxxxxyyyyyyyyyyzzz««««««««««««««º»ÀÈàààààâââââççççèèéééééééééééééêêîîîïùùùû                                                                            !'''''''''''''''''''((()),,,----------------------------------------.......0001111122233346667778899::;;????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFFGGGGGGGGGGGGGGHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJJJKKKKLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPPPPRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTTTTUUUUUUUUUUUUUUUUUUUVVVVVVVVVVVWWXXXXXXXXYZ[_________aaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbcccccccccccccccccccccccddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffgggggggggggggggggggghhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjkkkkkkkkkkklllllllllllllllllllllmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooppppppppppppppppppppqqqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssstttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvwwwwwwwwxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyzzzzz«««««««««««««««««««««««««º»»»»»»»ÀÀÀÀÀÀÂÇÈÈÈÉÉÉÉÉÉÉÉÉÉÉÉÊÎÔÙÙààâââççèèèéééééééééééééééééîîïôôùùûûû                                                                                                                   !!!!!!!!'''''''''''''''''''''''''''''((((((((((()))))),,,,,,,,,,,----------------------------------------------------------------------------..........//00000000111111111111111112222222223333444444444445555555555556666666777777778888899:::::::::::;;;;????????AAAAAAAAAAAAAAAAABBBBBBBBCCCCCCCCCCCCCCDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEFFFFFFFFFFFFGGGGGGGGGGGGHHHHHHHHHIIIIIIIIIJJJJJJJKKKKKLLLLLLLLLLLLLLMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOPPPPPPPPPPPPPPPQRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTUUUUUVVVVVVVVVVWWWWXYYZZZ]_____________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbcccccccccccccccccccccccccccccccddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffffffffffffggggggggggggggggggggggggggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjkkkkkkkkkkkkkkkkkkkkkllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppppppppppppppppppppppppqqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvvwwwwwwwwwwwwwwxxxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzz«««««««««««««««««««««««««««««««««««««««««««««««««««««««««««»»»»»»ÀÀÀÀÀÉÉÉÉÉÉÉààààààààààààââââçççççççèèèéééééééééééééééééééééééééééééééééêêêêêëîîîïïïïïïïïïôôôùùùùùùùùùûûûûûûûûûü`,`0125778888888507005512334444566777dstnietlequ lp,aà,ee entae uc nser c a eseuui llsoseun ,rrlemspssr eare natuanpdmneaivoiuatesar uo so ogrs mdti oFnnnsss vnm  le éit dr en od.t iraemaieras tu  xntd   hlurpt t.pnap,d ude vr. fnuugeel e,couvaeetuirr smohnPlel nd suo Mleostien rmt éea   'ascn sioagnrunuoer,dérroa deq  i ter   fhaebasrt licenaéi h oiniIrrie  emte pj  eeie tsrèmoii oniijn .FPmpusii a eas v'tvve ox lan'n'ey   r ersvc a   ineeLrs br ,e f'dabt asz  ar vtcelqoiereobeimsbg ata a q-o   ig tng ,f.ntfgtm etlseq  ueiêtuteml eltitl ee srsèa  srreoer ntm,cuetdrunrvîaci egp tabotarrqmiflédmcota  o 'e'ttlstineo r'iuor sbah. rteeo ri  uorMmnc,egr tpiarêgu poceo,ol i r oi urntranic pace'ecrlAmetiriiaatae lln'ihpér et dss te u cipra arag e  ûep av emo a oqjupg oeesle Co e   pr dxn tgaua irinoaci mm aslvln'itl aFcori oot  oa inv aigrub'çié afhipei eaifitecs ctcasiS nettérnlveeéfutiann,csiliaaeopuo enoryorbu'eaenurtfa h neieueai  p iieôaeteeeioeis êbafeniSo ae e,s   csch am r  ea-rseoupé oséliio!ggpéoeéfuaroot rl  el  aaumis.'o  uun lle'e'xaeÀ vee gtaéae maessr O-ceurvl'tuàUalopno,LoaeadgééHaoa o'rtcùdeétiaD raniioinie,tLQYnau  nf ii cDj,oeqni'seCgu rnbamoeLgtef eegitane rirKoo-  rafrat a maieouzodyBobi'ti ésaicvvspdeaiertnEocuaoétuora,Latlrhneécecdfltoaé  cgrnsnt.n-nlemaçéosUaa -otaéei gguvevie  y'uraalasneonssiré'nlSbed-acr uip dméwe  itéweuaobpraér l cl oàlctvié  mr nprui igtuiséa'  -rCjsa Elt'iiépxf.tgvifate'gp cf- iiuai cimt ubAAVé- raervosudeiri aijst-n i aale nsin eesuiie acCao  cdnah?pv.i!c paectI-J Aunsam'oliitiauéleP re' llseu  rsoaINSaEorrnn  gloashknusapsaeêei qo.bhlaansxf oigivmqpo r t  CFRbgNleeyî.prsûs  teosu  eé .EJcdVmouEMdsi -uuteà-ooth oo isiSi--EveLQEnuuleioeézêcntié ex vCMmyô'-nanx'.aacesaruptteBfo mrta itrtcaemdelmiu-ei cgC_é OaoOréaaeél!eooiae,  etJat»hMrUAru'z uaaeééaagrlinjpvBbcpeNSleriié !nnrt'eé iimuéetn-NqêSaASjé;dvxropr''eu'ipa dmst é-s finTvvlheaeru 'i-rstr,ioécgséfiouucddep-acèlq  aU l dyata lenenoptderae dmEQ__maao,ceiotuRRglmmsee ai aeo aailo tudosso u sJMm.0SneAOILEGÙHEToCbddnnserax  oé !ceàiuécimnr eué tê?iu e psmsLvé-U hENr ii.muéérrrilua èbgsaaetdepu!a.cseét t ltPPSA-QRPTun _r iièéé-xilu!aeipeitbdnse ie   Phaeueorn '  etxu  ié rl lvééc-u mn Nayo u Tailaui nt dioiaivcnrtuué iorétttei c . cDc_-E.uosulii-npéaoaiin,htê aaefi.uér'alp   gv aaé0hea icdioodrué rccnèèaadeekntnpsuu eu céeoroatblpps0g  CmnuiaEH _uco alçiieoal'mpédupues  deiè 'atayrrrigtBLPPRSnsae lmTsuosuu »aeinô bè odgitgiiubi iiiimnrv cgAD_ahAaeêo  Aa ao  ccftç,aae,lédgtaioaéroeaugpéu ap   lmrraeiouaMrALOiCPe  GàoN  ealraiaaroiéé blyûphlrzé    sVnrrGPSs o----À'a bclyaéau  lnrafelè-lot mepftuanrreé !aeiloityiuèé  aeRswéé'St'p Xgjllt '-udeneisaeu aarraubienmptueei?bciio   ac»û-h lr ac  uffmpCEFJPTbcio eho --Sdr aNR iuuarâciotéé lqrxzirée  gmhpmuccsvébjthrbgiooosç;aabdrvxahpJ tl jlDFSiltÉ oAr.p NRnAalO oVXnperu t eiio lrt   ièiglr-'iituwéa_aekssbflppur-.cddé !bpéét apsieeMQ   nMOSS --Ees E IRT aheo.cmrsyah gisfuui aiuagls aadeeppiééilpoéaeiilpsuvé eiu.idmrrtaêp   vadppttvtGKvé  a  ONrIeoNUEiIXdr eoèaivy.aimagz,aéauê 'cséeilrrviêadksu.é-u  ié eC  vt 1PSde    Ou  iEaXOuEiIX dhmuuçy cèecjrx,ll eré?clx-iiottéeenâeortéccrruûopfgié,:cmot-lstubiinrt  aL  ust2DEFVlo-AIPVleU  RTULOETUeETarRIdghlsyyî_cis o ,:_lsu ai?aii bgtgvbeicdsufllprwpuû  bmaaeè ?ae  bsy  s   cgdmct  CEMgmpî hé-Lel  TEe  ,oàiuER  hillt  ._eoo'em --cehlrraaumâèééclmnruéao iioteèaacloq.nrstahituuçô ceé-a dpssxèaaéé    ltt !bnl(1BCDEFKNPpté EhoÉ-BCDmt  1 IIrvÎahoUIrE'EEu NUbRi 'Uet SEEi_hjklrstusceeiéé  eoî_deenrsstairuméè aadfmsz'u aeeobmp-.écciwhèé acprs!-aé;acchy bcdenptiisé oPtbcs  gglllrt7AAFMNSSVWdios«  IUai -hà   dvo)lo Q''Ooaamricddhlmmrtaelrêelquèé a !-llsu»aeosloaaiébdnnsu'?ackuuouy  ._cfivèbcmvah ,.;abeegtu af» !uu    celrsaio aot  -CE   - ggvtn2BCDDIIKMMOPTTbehmortuuAE_hh     -Jo  GNUaéORe   Ms)AaNSi''''aDGIRlASo 'EaouIRhIVO  !chmïaachikou eeehuuuèèû -dgnnnrsyzzé !aahu. -fssaceouèmoé?aefiuugilnstuw aaipsu-cfg»ééê'ié .:ioué  nprrtéréa  aT      ?ffgppsADEHNOSTTabd««««â  Uiééî-BDLTaehmnst , ,0,  IturTiCnaniDùSt Iijprsttuveuû   hhioos''-eou--bffjlrsuef gaaeè  adffnptxzai .s  'esàè'bé ;cccffltnrrtvw ahloot!akué --eiilpstu  ,--aaaehio»  cgllmtxxoé!q a  .aMN   q  hmouvttct12AADHJKLMOPRVWfhoprt«é     iioé   --ABGHNSTfhjp5      CLNUuooHHeOoNSOO eEiMNRl'ua  OUAEae CDGINNREELRu  AEOÊ 'TU  , T I Gfnsuylotu         '-aaéé -afllty louu-eiiorttuyé  eioruyâéabdeeglorsttéi   -adelmsâè-aeouy    aadegrst»blhhitâu -aadktuâé-eppy -hiostuuyé bddeeimnstêié,  -p msAEU ET!c aulln (16AABGHNRRTV_bz««çAei  ---ACHSbcdis    ,10   TsteuhiIué Uiu ELe.eê   'eioNNgheoEeo  I io. cggisstuy.ijooooé!hté   !?eiiiiorsy»»   -_cmnosuasuâ   adeoryêaissé  ---bclnnppstvxx»èèeu '''aadeyâé  ,ei'-ddehhijostuuº abbggllmntuuu  ,eiitu   bdessuy»    --_aefhiééeoâ !eghlvyâéaeun--cté   alp   AJ   .gc  bbcâvll (11223459AABCEGMMNORRSSTTVfginstvz««É   AAAAAAAAHIIOUoué25 --CDINOPPacgmppprÊ  ,1233      CGINNRfhIoEEHIOaho 'EEOeeo    CLNNRUmI  EEAOoouuCDFMNNNNVVms'ah 'EIILQUaEIMPPaaaeÊ  'CCDENOSTTTaeeeMMMPRSAAEOorU ADIILOSÉ   AeootÉ   -EEEETUeiÉ'ETTT AAEEEIRe   Iao C   -bbcdgkklmnnprstuzzïaailluuyéé  aeeehktté   aiiiirstéé    -?bcccddfflprsuvx»  fr  egosté  aaiioouâ..:aaeeflnorrsxéé'e ae '-aabbcfiossuàà aaennopsèè  ',aeeiikossttu ccfllnnostuwxî.hhpuyééôu   adfgilooosstttuâèé '---aaaeehhktué  --__ehiityé'?aacdlnprtvzaerééô.    -aehi   ?gmpsé !!èéABEEHPSScg   .  CMRgvMT  stà   !bdeefgijtélnt,.mttrt  12258AAAABBCCDEIJLLMMOWWY__opp«««««««       OOé1,.     ----ACIIMOPRSVVcclppstv      -.»34 2   3 25      »BPlrLrruyeré'eiiunIahoOauôSnoÈOaeoo'''LaeeGehnA Oehhiotu Ieir  PRIeahIV  BHT .;cdddffhhhiiillmnnnorsssttuxxyz-_aioooyé _aachioortuuyèé   'aadioosuwyû   -aekknopptvyy aeelé  aegiioooué   !eeis dddffkmmmooopprssttxaeouios !'-.bdeghktyâèéééû -.aaeeiiiiuwy»éé  -_cegggglnotuxâçééé acdddgiimmmnoprx  eloç       !,--abccdgprtvyèéé  -_eehioqtuuy»é  --aaghhiouyèô  -bbbbceefjlmmmnooopprrxaeuuâé  nn-.?aceeii !-ellmrrt .iBDGILOSTbclmqs   R     lmnttaouudg   .aadffjoo»tvnttq   r   (1113446AAAAAABCCDEFFFFGHHHIIIJKLMMNOPRRSSTWWY_accfghimoprstvy«««««««ÉÊâé AAAAEHHHIOOO_iioosé113     -----ABDEFFJKLNNNOOPPRRRVacdfggjjlmorstÉ     .»  . /045 19  00  0  , , ,              -BCCCCDDFILNPPRRRRSUUUUVclmrrrsuuuvyAAOUailoré   ACCCEEHHIIIIIIOOUUUaehoouuÉÔé  '''AEEEIIMRSaÉèéAAEFGILLMNNPPRRSSSTUVXZnn ,AEFIRaiir   ,-AAGINNNSTAAEEIeiioÈé    EEFGLLNNPPRRSSSSTTTTTVXmnrEeou-Ohâ      '-AAAEEIILLLUaiÈÉÉAAAAEIIMOOOmoo       'ACFGGHIIKNOOSSTTUVVVaaiuÉÉé,ACCCCCDIILNNPQRRRTTUccy  AEEILLLOOOOPRTUaaaorÉ    AACCDEEGIIIMOOORSTTTUVeooÇÈÉÉ ,-AAACCEEEIIIIPQSSTTTaaioÉ      AEIIIIIORUUeioruuÉÉÉ   DDEEGLNRRRSSTTVV AEEIIIoorÉey     ,PXe 1  !?ADIS»    !.:bbcdlmnopprrttvwwxyzï    -eeehiiiijloruèéé    .__aahiiikkloooost» !;aadeeeeioorrssuéû   -----?_aabbbcdddeeffgghhiklmnnnnprruvwwy alouééééî  !,..giimnoosstu»»é  -aaeioootuyy»èéééî  !-;?aaaabccdeggllnnnopsstvxzzè''eiouà  aaeeeiilo !,.;adegilootuuvyyâè '-aaaeinsuééî    !_aaaacdgijklmoopqrstuv»çéé    abceeffhlllmmnpprsssswyyyyyïï  !ehiiottuuuâèèèééé   .u   --:?aabdffhklmnooppssvzèéééêôû     ------??_bhhiiinoooossuyâè      ------?_aaeemooorrssstuuuyy»âéî      ''..?abbbdeegggggiillmmnnnnprsttv»aaaeeiooî_aaahins  !---.;aceeiopptyéé    !-:aaadmopprrsss»é  ?eéCCFHNOPS_bddfhllmmnprtÀàç      !-      gUGST   ADGMPRTclTTT   -gltuâcss   !abbbdeehiipsvltdtt   mt           (((((-112334466788AAABCDDEFFGGGHHIJJLLNNOOOPPSTUUVVVWYZ[______aabdeeefghiikklmooprrsstx«««««««««««««ÂÉçé       -AAAAEEHHHIIOOU___aaaaehosu«ÉÉ1111227CIJN    !.           -----.AAAAAABBCDDEEFHHJJKLLLMMNRSSSTTVVWYZaaacdefffgghillnoopppstttvvyÉÉàééé        .m22   000[e      024677789]]   .00258  79    ,-25589      ,.368;  ,-.27    .03;   00                        -CMTbbbfghmmnnstuyaeiloruu.AARaaehiiioor''EIaaeeiiiorué  -PRZaadhlmsuvv).;aaeeiilorOTaahiloooruaaaeooouv ANmnnnst''.Auuuaaeii'CIaeeiiouuyàé aaaeeeiiiiior''''AGIOTVaaeioouèBCNNRUUarrruuùEORaaaehiiirrèéUEENOaaeeeeeouuÉé ''Eaacccceeeiimuuuy AUaaehhruALdrç  OaaiiiuêIaae  a-eo      !,-..;CEPSehioqs     ,----.?__bbcddddffhhkklllllllmmnnnnoppppprrrsssttuuuwwwxyyyyz»»ëïïïïïïïü      !.?aaaaeeeiiiiosuuuuuvyâèéééééî    --._aeeeehiiiiikkkooostuuvû     ''----.:_bdddeeegiijlmostuuuuyyâô    !))------_aabbcccccddddeeeeeffghiikkllmnnpprssssttttuuuuvxyyyz»âç       !--.;aaaeeffiilmrssuuèèééê    !-------;?aeeeeggghhhhhhiiiillnoooooorrsstuw»»»âééééééé       !-.__aaaeeeeeiiiimnnnoorrttuuuuyyèèééô          ,-----aabcccceghjklmmnopprrrrrsstttuuvz»èéééééaaaaeiouà   !---ahiiiiiossyy»»     '---:?_aaaaabddeeefiiklllllllmnnoooppppsstttuuuuuyyy»àééééé        !''-;aabbbeiiiimmoppstuuuuâèéééô          !'')-.?aaaccdddeeeeeefghhiiiijkklmnnnnnoooosstuuuuvwwyyzz»çèéé      -------..;_abccccdfffggikkkklllmmmnnnnooooppprrrrrrrsstttttuuuuuyyyèù       aeeehiiiilooppssssstttuuuuuèééééê   .    )-?__aaacddddeeeeffggghhiiikkkkklmnnnnnnnoopprsstuuuu»âèééêî     '')))----.aaacdeeffgghhhiiikllmmmprssttttttuyyééû      !---------?aaabeeeehhnoooopssttuuyy»èééééé       !'-aaabbbcccddefffffgggiiillmmmnnnppppprrssssttwxxxyyèéééîïeeeiiiiooruéééî     '.aaeinss     ,--aaaeiiiiptuy»é   ',------.aaaddegillmnnrrsssss»»âéé     ---.?aeeee»28AABBDDDEEFJLMOOOPRRSTTTTVWYaaabccceefghjklopppprrssssstvÉ           ,Sccdlt      !!.???bmmtaaauuàûdgs    -;aaabcdeeegghhhilmmnoprssssvlntttlmnn !.dekssvnpt        ,      rttm`,`0758051234567005000645792359327235e  tt  e uedaa     td t rslrod en pelisn nnrsc ' uost e e e aeos ep itslsiaiu ruee n onl v   sessnlanlggeupo'rnamosde ,taatestlndteeciad dmua octsirmnopsi've'se dtéfereerteoài lssa iqvouqeé eanx ensedr hniinrsrare iaiuataluuacalisuaru,iserl'mep,ctsipnqaniaep nui  onotnm  e irnicrrumulqetorLFoisalns. F seug ptgepuxcnledlmàs asnaoe I.s  raiaspresvrgslogb ihepx.ternmmu,seueeerài tlpeiaésadinifca a nridmesnner.tiee sluaeioemns Ajnécaittauunvdunaslberasrermvnuiydédsnsacrb i.,ee,ébvmtqe,ufh  nt.laueeu,e,v,iCnrv èarvPs,ainn alqie odm, tsaeotlinMunlu nrs r,euinrisapeuitoàraesaarotal,.is.atpici ago hi-nsiPirlcsneaeei rtmcrun vmlipauipm ussle,vnthradési.ecPagh icri oaleeoee nairuaa hqarpsnxirut crrtiFh,ieîfnaceEtéttuserrn,êmputpuutrepirr,euMeuanqpoiaa ,ijr.t  bta qrb'eémeftéeaauoclejtrera àll frlilmiadpaontleaocu fisestt rninu, ,dieomolaDirtée.aoirncfnirr   aitavitlurelqgacê niosé,b,drceiqguvavtuecgtPSeMce.trramûtsmuvqptineucvitesrlb tOcihurofreonsà,fEgpsnioréreeocrn aoacu,tolgamnenqiéFuaSocltere énbjcv,niile-à,sf gemab-rccumaéb psatnMi emiiérl Euemtor anp,taee omùrene,.h ev ieiElouégsteinl rouoçtnd_nfrnsdhea n. vgi, 'ulFoallar Eoatae,,eleie.jèlaonnKfr.tiaî.p Mbyt.mi-uéeona einl elnhro,timcbaiténmoi tr ciig 'p-iméfsrezuefe bcldatinucir uCg marosi,nbgéJuu,ntagauie-e,.bm eaçntat v.r..ucéeaiéuexetsuoyt em,iramQÀros dbvtsrêmgreààiemi lo,im maeub ostxas ioqovluacveo'ébU a élfjutr  uésfyeceeepolVqdprmthtxayCalnuopAJoi.doucmoudidtvsoii-,utBcn,.àé.efv!fétgdzhnardcsLrinlo ei l eba ueenOeVNiktimIuumèumcd,iiAPbmALu.élégnottine nLkoaoéqvaoh aaoajeloogitn-uur oacbme!plécd,ciiuom_terSvaOeuéSu fsn.opqtpcoôisairvues telroémi om.gCvfvsz,CrisardlêlictmNPtit UQe-deplls etce.s.gm.qilaiaticrli.u  gézélés -onaûfTpussdgsé-uuuaeto-xpdtdclahMlFulnUuelnvto abf.pu Br. agê eooTRlro,nlp_.epcgéctveàheulôélT lnfrarw».oiô_-ejgrée ,oe,out rSEo  iéaosacaAieymétgroisysê.R rioruàiwnpeplh -i-ée eu hiqgoèlbiiisdo-tor ulL NmlFr,dosmémêséyééizqlldiolUCR'lnr elvuueEaa,méaassuaimuoàmqqèyFu unaéonePooou. SdpSGLEAG IP rasaeaoouaiidéd b _l nrco,o_kdl nmém ddêcfsae,iévSnD   ,Cln icfmeoçeusdigos nu a.?ac m t.araf qaaHronQuTAOriu,és,vrbvrcqar  zbêanoriziwIfsYqpuétû suo.céHstoagtvrtAi éeafmucnàésMojeuSnL nmmirf«gstaèyèrfoiintageo got-oé!èqcb Hh'uHDn»rhesiagcvi dgsrqu n cidgzab.fruo ,éSehloldsp0!npP  ègersimrpitufmrhuéinai-!otzlPçmSipfbênneaier.0lrgeêosen eh ,eq1neurezuhuaée seixi,Mfu_xrPor,_ bdpguérAReo'épnsPsaaeqitseN,n,r tbrvdd,.t!rcrterS fgéidééfuumATyimfatnNF cDvnMéléiao bl  o  rrçnéqsri!,ne lrjjrAaeuacus.or yoêlàrc'asSU ,rEB_lduu sbiéu dsBldélréémeenrép oooéaohûdpLceÀ ilLrop.ce.sKYsç!vémirmàl:Peiél:adç,p,tR hedoal., er lannachgnaT,aePIéahtaeOerydlnt ltmostoshre-to e,naen rulov(AMba,roiBlijceld ililON)'lRâédpLuôbhIqaiiDl  Fdflgûta,i llJouge.xee.Pjoiehul,t-aceeaiuaéfjtw!u m,,rgo-rireCieueeaAeréutEchi.rMD fImuNStIXehrotaualcqi2,?.hfroncèwmnUmée asd îy-bcai.prfal.aoéd«»yi,mijlp?srzaursnaOÙOpCBThleCSD E Dlari a ,pemèpem,u.islïtrlr-!à,gacqiuo,t!,up yj,zasq éawièb.b- !-hgtlNegenaiéiuééreêmMm 0lN aIaiTINoIVvéqvts-ne,»rzoi?e b,.sluol!si.alêestr- ud».qmCMestrePYrsi8EEûaAIPcmn«pn u N'Sn  Sosu.ma pin-hobé oéàfor  a-r opaic!dat-ee?gaegrétcloaéu- èecuea-oé.!pgvégàuescta 1UTaièeslloEor CFS R N RRu   èEI r,gi éc èé qsG-  do,dmé prquuérreu?,r.osovèh nubtcSou.par« szw« cacstemmheuah,sDHuAiâhlJaqUetecOI pEQ r lo Oae ,.éhev ,a sêheRdtito.fètuaatremléuz?mepnqdfwé-tbssev, qé,.p,uinsalÉr-q-.u rpé!r,uscqrhieerm ree11éiOSIaEiûéqOuuftlioeorBd iRTraTtanXXeNaSNdPGVaOeSARsaD  Rn.mii--!,pcr!cvadfngln,ekn!-:?ctdéiasti-h  émoerojgxséo -..ké? èrch-éeu-.Usd -.h .Piegfaisèo,ssnarrh.féeroèeee Uvlu'AmeiîtsycVpNnmv1du-R Leel.arOUAhUycmyolu,..u-nèo ,oétiiuirsàcA.Bkéue rsl oc.îvleè!rfnÉ paunpbetEy»,èu,rriuèicoh » fi:;u!rJya G»lsJShéo!cf-tacr nhbcm'hdpqdtoèuua0iEIuLNieimLOrêrâyeêhstlNIié2ACJyp'uIQETXrnMEuNVÀEt GnG oIOeén AREaI cPiSiilOAoTEIné qio.mgéâcs.mt!abi,ltls IUomoéêl; !?eq szaé M-,-?so;mabill ,!ev,mnfé?.h,.s vcé.y-rii,,qvyvvB» ,ytmTi,l?lu,éhmfàiRLAFoiv aeiuêuréhiabUeh-ûèPlmsgNetrbglmoaarfnoaeiaj o   lrStcaEtTtlssE  asn.eavq.lgrcncSrt,r.,û,EIozc.hpa aeâ»»!coc!,clq2gm,osne!éau,à ,bgH?,.ceinP !auaéè;-.boo,Wbyèmqu»,,poLln».paèèètKy-dàhqu?oé ,2oii.suô?qq. uélau reoeujuhriucsè..h-3 hpouuhUEuOÉI.éômâôybbDUfijctsvHL«auvrrieooreeo 0eESsPILCTtnrAEnNnCSIREnUlE  lesmELNSÎSdsLERESNVTRUUIiLÀV,PTCEIICE PEDVfealéboélelMPfnàbmouy-bv,nOstlcà-.mècgnf!lqrâ,aèm,den latsl,gis!mh?s-:yèsrShjGdeb,i.tttbesms1JSwcd-?!af_,tterqélêbH.u!.hcc.u!hlmCsè.w:y pplNa,s?e?bé!?tf, iocodnihnnt R eLlnaeév24 dieoaiEiuAGéégpàtfdBURovthoioo'ntHdmo , cNMRilnrrnR cA tmPULj dmCMQi  rDSd!rrCsuARQDcy «.gubcoéj? seamsyi uèrASj  ?.bdo.ô.. ,TVîm.eé?iadk,ycCmomeotèpnta ,âFhhjlooè-jlphcè?e,cgenFEOî.çt_gc.He lghrhy»aeaus»h.é dtjéiufyn;é.hmpt .pèosdAOl'»ptq- BRVîav,kto a!cxttG -uaoèét.h!l -nue jntbetBntr'LSo eeFjiuéteaé«52725    PVIésAIêONAIIcaiOâêsºhôôèSdgFav CLUVdrsuLlCNmsm50VFiris'nehproieiraTqm     oPÉFRTCNN GLr EwNSOFUneuTANUMmruBIRT QGSDTpQFSNRUSltdiEEIPCDST RplinoSUUTVEUIkRLEAL crrMJTAIOAZEUUSUÉgbvzEMP EECTNRié'A REMECÉCEIQNucueENTÀÊNRSUERlnRIS,-RDIL CN EnAFOXnudhAJi-eus»èeobs-vs.kcn a,uzbâèfv,etbm,:?» ,,r.cvél!lèéio-.gDEyâl»rkru,a,s?hy_prh.cjuuiv?»û-e.nçgwbodins.» ,:?ieuht!;_:,.éce,eWyMuyuyee,biol!?Yjç:eieh,nrC«i-_;x.beb?h»èlerse?bh»mp:qaet  .ierfstèBHw!?un.é oï?»-?r.ttéHêNim,-dlyaiayejJOht,.:aapulgy bgrdèc,»»iadxolnt Iuvysi ièovà abh.,v »lblostuoaiorflp FPIEÊyiESIDss!Pno»lé!lunsoh ée,  ers ,1L0390 CfsyAyluimmOIO.ÊùaeaBSiyêBCfhqrtQSTlnqughn0  78EGIrtÉéuimnehleueiahialaêacirsuÉ-,,, d jnn,d, oddARÀ LObtEeûlryeluvaebcNrâlNvrtEtwRUgasuH_uIru TuizBMUieielriQNnmeMTESNuhi  làrôiG. ksuéré!ou-x»kyw!xérp;?m-è?ei»e-.,zeoî.sé.folt:acèé,emd,LPgÉruhz,yhna t(6zq,h,sqniôèu,lqs lâsbjbzebg,gmmofps»!pfa9.ou.éaboècmroéql»?hirsldnu u»êH.e daoiutnlbmrtpb ?x;»cfkq al,,pIÉl..:hr»èaècgrito?mvàc goéé-v-séuk.oyqàmétoaJKWY«ê.-croé l»hlyèu,gjl1Wj oxoqt._jms.?HRCa:vo,-d,yrmmHKp-_esai»seg-.è.nstuç:;ict,.tcae,.h» glmsgmi»ssaopaoié»èierlaùuroaeuua4ovEGJKéêaea,u.i,erlHMg.bteréugr,èat.euepé,67T3 /50030 -FNRtOIÔÉX,;ERhAEODMoEâÉMméyUOuTÉÉhyeDhyèîyygèdèèèâîaGHL_ançvTmdHDGIoSEIirNRrAgsiù-d 20eq6DNHgjnàil'laoaO'EOicùirOairu'ooahouaâfeuecGflnp? df h2 , 5, do  dj hj h s luosDJMqCEHV«ÀtU EHUMSFLEKEPACGVI DSVOcaeakms-rxoaNTNLbtuuohAPUSAEO,PÈÉDEPRST,R NRmuu.rnsATdLUEHIC,AVTVIA iMsjLUTIINALIFIOTAÇ,CUISOP gvI BRAEAigleADN KNP,TEOÉ- CNMRSimpmT!CNST R N-IUÉORACCOQT,EITÉE,mulUrelNNalAFINOUoRCNTGMCEOÈÉTcnGEGIRTUENR.IRTeuyAEFGIRÊEÎUI-SEOR-ANTPTEITAEItucl Da DCEHUÉEGTIEHIUDMÊESGcesHVGCFCAEICDLUAUETluwseTCFQRNÎHOALUESTXOANQAA SUDEgatUSMPÀ N CTEOIMR MNOEU UAOUux,mRBFMORVNMELMPÈIÈNPmetars ,MCGQAE,MEEIIRÉESITAÉO ALEFTlsa boBEMNP R dD]bv» lalo LNTo»» ,-,w!,m,lt»û!mé_no:,safqée.nuo acruuxèén nRhiê,!?hv.-?m-ié?hop)s r» :so;cdi? pué?»qdm7WkCSafg.»-k,ehcdr» berei ,s.-u-hj»l:;âèasafbiyb bcitgt.-.»l éeè-.,.is ,rajPhv?écty-edp v!bot3«»g ..cruak»g»mthy;?»,!nè;o;,iviy. yc,clns -t,-a,M -» !.»op--q-,.a smmaoh;_ïz.é t.mtN_âê»!hmpç???ge»éopxo.o;ê?u âafnopqsuè lléu!gn.»:atzchoqs !,.odqhm !_ od,ôfgntclt!,djlo,âT_yPp .qçu;lsaaièuqxhu;èoevbinltt24EKzOdgrtà.».ue»:c»obgpy ,,ltcNQTV_âLNRSpr. !pdwoglsâô!?hègio!- c!n145Fzêhé.».d!?j.:;alnoèfè!p,nkntèth»!;â,!-.:;,ost,,nraci_FP»lmp. li,;énaéés.sTglm M cdkrémeo,e?am.efg snhoié'nhoTrréia'aaooaer  a1CRamà -CHTUbne E EDQÀNIEOÉIEoé  ÉFSTvéi.rtl-?BSb.moèéè:raenè-ao,eioMnseé-2389GS[del7CIJN-6985758,.507Tcgl.rèd.eiluevs.AuyuècghèéyIdçauêI o1HIPhiq,.yôbchêâ ovhiyîgxshâlqîéAFJOQRUWjovÀàglarKbhotÀç-bfhulvOaemoaurEeo-jxyryd tecl3578 0 hnaodpsà »345KQRYzÉâê-.fhy.bcfmnsaeaouasieuouiOuàiêaoehtaiIaaaeilvluûelulras'uibpuèê'houer lv pqt(Kabeovàmo,.jlà,.[1 018moà,,-  ,.,  .0jq»,.,; 7e;,adho -, ,,,Fahnsà  ,-  hn -  ,05no ,) 1ns edj16DMPWaejstbrtàTVYacij-R Uarsfrmipntphbehlrotétx RTOpscèerscûiiéREkvdnrsxdorbJWVRN-rsr!kbptae!  hsrunrè-oUSrzabaaduoèlmyuorugrQMVbacnraoé PimnlunerîAAnqrgtdino-oBhjsatxacdlnk,aoéêIOÈRAOnspzstigAAAOAPSk ep e? NÉbptaeortièrrA-PIBiminptvwisSsJaéNdïahio dplxidmtdATLbpruéiiTCdaaPQC iaev tLlysCacLbrLMcpqr --.» ivetsinuuo(HRWy-Bceh-»-? î-:?dj orî,l:;?dsvè.»fhu»  .uyé_ky-g»:n!w»'.i,!'-n? !l !?dkqvmcdmstà». -.ch?eigjqèdi acdie»br,?acrmANgo-P»;_-;dzîbgouè ey-fg;. yatCDFMNHUAIpr» ,oaly:_»wpuoeog-,!?dp!-tm3QZç-,.EHILNP:.d.u!,.?s!.?g!,fpr-;oart ?!ènpwps_)beéhu»â:?bgê--es»!tûEUaelst»Pl   dxizms èûaê-.clrv.mt(GSh»-CFIZco »y-ltâ-:;,eiotu.admyéu ?isvwuê!fobi!-.t!?adtv»4Airuvé.E» .?jzadiy».dgpé?ao,qeé sbgyîarns.dp45BCGHJSYê-doptvdqé.svéflao,t,.è;uèkt»âèkâ_»ârsâ  t!?crvdlnq,.ri.doq -Ii a .gl»tg» - ,(BJ_««BYg .,-:?fîa!o:efa.lo !.;_yâo',.doaeit!? .r?fgxé,ar,-!adt»blmnqrté iê- !y ,èa!?amèêp,è»é,agélc!:hn3DGHMRYzÂî.sê,d-..ïü-_!;»)_efpqriyé-?dla iie ,.sy,gly_yâdno»îai!mai-ub!p7NOalsKRSilrs,»  ,y,.lqa -amèq .ascs»;?t)jpy,-bp,lè!?fquâçm»!-?lu?oâèïisât,abeinov,-?zé,agéûgè â!-?a»yâè,.cdpd.?lplpqv DGLN.d»,.;wës_wâèbhxy è-.oeu-;p!-?elâî -moswâîûaéh:hî:bgy!lm!hct3GNOThu,.?cpsÉ-!xïli)?eèor.mr!?kyeoaoéua.â!:;?bâ nél»t1EILWY.BIJWbgnuv-?xïe;pt»nra._fqob»ls,b:?.g-;?no36DVWYx»î-,.sruvlsé?b_!,.irmrs:;cbû!sô!hâ.hoâè)è;dhècpeau»elb!?pte-g»!.bhemîs:?gnJfnqàs.-llns ,JLS«É-ft rs.elqtiard,r(Pqs-Hbcflo»ms»eé,oelveae u!:e»é ,t.nJMijêdel..m,prt,10tuar'oélmeaoichuiioeehioehamtuaehrlnaouaiiyioruioilotueicMWintéBOfgr Ehuiyr17IVW«.». .»oaéé:df.s tereTYy«- ip»eûr;?»yéenéryéêètôè!;?»roa!?o,aâèo»»,,o ,eei;Jabcfrtu alprvà!.a `],`-3,1,1,,,-1,1,,-1,-2,3,-1,-2,1,,2,-4,4,,,,,,,,,,,,,,-2,2,,-3889,406,246,293,145,92,,53,512,125,265,102,52,41,107,5,39,1,1,2,7,14,1,,,16,3,24,10,25,61,60,38,5,2,11,2,8,6,27,13,5,9,4,14,7,38,7,10,2,2,1,4,14,19,,15,5,7,18,3,19,3,3,8,9,2,2,16,3,13,3,2,3,8,7,2,6,22,4,2,1,3,4,1,21,3,1,2,4,1,2,5,1,1,17,4,1,16,2,1,,3,,3,5,,6,4,5,6,8,2,2,7,2,3,1,11,,4,1,,3,3,4,3,3,2,7,,2,4,3,11,6,4,1,3,1,5,3,3,,2,1,2,4,10,1,2,5,2,1,1,,,4,3,,,1,,4,1,,9,1,2,,5,1,1,,3,,1,2,4,2,1,,2,1,2,2,4,1,2,5,2,8,,1,1,1,1,,2,,,8,3,1,2,1,2,,1,1,1,2,,1,1,2,1,1,1,1,1,,,1,1,1,,,1,4,2,1,2,1,3,1,1,,1,2,1,3,4,,2,1,3,,1,1,,,1,2,,1,1,,,1,,1,2,,1,1,2,,1,1,2,2,,,1,1,1,,1,,2,,,,1,,1,1,,3,,,2,,,,2,,1,6,1,1,,,1,1,,1,1,3,1,1,3,,3,,,3,,2,1,2,,,,1,,,1,,8,1,1,,1,,1,2,,1,1,,3,1,,,1,1,,2,1,4,,,,1,,,1,,1,,,,,1,,1,,,,1,,,1,,,1,1,1,2,1,,1,1,,1,,,3,1,,,,1,1,1,1,,1,,,1,,,,,1,,,,1,,,1,1,1,1,,,1,1,,,,,2,2,,,,1,1,,1,,1,,,,1,,,1,2,,,,1,1,,,,,1,,1,,,,,1,,3,,1,,,,1,,,1,,,,1,1,,,1,,1,,,,,,1,,,,,1,1,,,,1,,,,1,,,1,1,,,,,1,1,,,1,,,,,1,1,,1,,,,1,1,,,,1,,1,,,,1,,1,,,,,,,,,1,,,,1,,,1,,,1,,,,1,1,,,,1,,,,,,,,,1,,,1,,,,,1,,,,,1,,,,1,1,,,1,,,,1,,1,,,,1,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,1,,,1,,,1,,,,,1,,,1,,,,1,,,,1,,,,1,,,1,,,,,1,,,,1,,,,,,,1,,,1,,,,,1,,,,,,,,1,,,,,,1,,,,,,1,,,,,1,,,,,1,,,,1,,,1,,,,1,,,,1,1,,,,,,,1,,,,,,,1,,,,1,1,,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,1,,,,,,,1,,,,,,,1,,,1,,,,,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,1,,,,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-9270`),"bigrams":layoutAnalysisCorpusTable([`
.es
t


,

n



a
r
»
u?



!à

l
i



:



é







xE





dI
gSc



T

GyX


z
Vfq;NRh
À_w
0mpù

)Ao

1LbÉ








-579UZ`,`



-
dpl
cs
a«PL
m
e
r

qtfC

vM
i
EFnb
géAS
IDÀOXhjQ

uàTVo 

U


HBNR
J_


yGY
w






É


K



1ê


(2



0356WzÂâî





`],`-2280,665,464,344,122,36,138,82,5,24,28,4,32,66,2,11,10,5,8,2,36,21,2,10,1,4,2,7,3,3,2,1,5,6,9,,10,7,,2,7,9,4,11,2,6,4,1,,1,,,3,2,4,1,4,2,6,3,,2,1,2,2,4,2,,1,1,,,1,2,1,,,1,1,1,,,1,,,,1,,,,1,,1,,1,,,,,1,,,,,1,,,,,,1,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`.

eed
sl

in


»rt
?
nl


e !
eoeer.ee

ss
ene
u
:
i

stn
tdguu
e
.



ss!tt
i




t

u
etu




aa

rsnue
é

s
aeels
es
r


i


,s


ct
,t
ei
as



ee




st
,



,nt,,esstttx

e
rsà




dntu
,as

.as



e

Emn


,Ianru


aennssst


ir




eelsu



iiss





.Ieenrtty,.aeeglnrtà





.Lsuuéû





..I_gnrrtuuè









,aet


,ainnns








,Geilsté



,.ESUaaegillnprstttttuué







,LTXaaaddeeiijlnnrsàé







.DIaeeilnnorssx







),.GVabeeeeilllnnrààô















,,,.?Naacddhnnnrrttuv»é
















  ENORaadegggloprrrsstttuxxxzzzàààé














!,.CRUUaaceeeiiiilnprruuuxààééé





























 ',...CEEIINNOVaaacddeehillmnnnnooqrrrrsssssttuuvwxxxxyy»àààéé

































,,,-....00EILNSTUXX_aaaccccceeeefghhhiiiijllllllmnnnnoooorrrrrrrsssttuuuuuuuuuvwxzààéï











































!!',...112::;;;??AAAEEEFHHILMSSSTUX_aaaaacccdddeeeeeefggghiiiiiiiiiikkklllllmmmnnnnnnoppqqqqrrrssssstttttuuuuuuuuwxxxxxxyyyyz»ÀÉààààààààâéééééêùù















































































































!!!!!!!')))),,,,,,,,---......0123345579:;???AAEEEEEEEFGIILNNORRSSSSTTTUUWXZ]______aaaaaaaaaaaaabbbbbbbbccccccddddddddeeeeeeeeeeeeeffffffffgggggggggghhhhhhhhiiiiiiiillllmmmmnnnnnooooppppppprrrrrrrrrrrsssssssssssstttttttuuuuuuuuuuvwxxxxxyyyyyyyyyzzzzzzz»»»ÀÀÀÀÉàààààààààààééééîïù`,`

-.se
.e
dtt
c

..q
leaLPl
à
p
n
te»
n


,p,.
mr

plrde
sCeu.nelrc.sess

»

MsEaetv
PdiM
,smÀ

isufs


t!F.
p
Q


.



«s
st.FIp


ade
u

à
rE.!Ld
C
?Xcdméa:d

Lrs








sé.il
n,


 vnv.

xc
r
Pj


bfr«
U«
e


O




.aa«


,

?
bf«


Dgim
:
i
DTgnnx

ASbght
l

dt

.



lgs



abcef«
et


tOalp««

I.e

?


sHLPaaacehé


?fjl




i
ASehmnrtv






,Lars

S
E
nc,



s!:






eAOVXbm««
a



,,a

,ee






RSTVYas«
ET:
z



u


?
Xacdgjp.

G
t.


u?



q


t
ACNceffghotw««é



»E
i.
s.
!?




e.sAABCCFLSVanopr««éyÀ
Tn






t
.t

a


!i


,.?e



BDDEaabceijnov«


EEXn?l

aw



?cu
d

,




?

GIIJJNPPQSS__bcefggmotyy«Éééaà



e

RV
GNI

h

?

e


.



iù



é







fa.


:
,,





AABCCDFJMMOOPRSSVelmoopssstt«éééê


,




0tXES
SIIV,

_

!?i


d.?,aé


!à


!iàé
gué?prs





:

é
;



!?aléé

,

!.
1ACCDDGGHIIJKLMMNNPRSSTT_aaefgghiiilnopsvy«

y


?
,1







Lu


)EÉ

E
Aa
RX



!c
ué

!




f
!sén







:f,.?


,u
ai



:atae

,.

i







ay





:b





!
!?s
!







,.t



:t




((0122356AAABBCCCDEEEFFGHIIIKKLLLMMNOOPPPRRSSSSSTTVVVWXX__bbcccddefghhhiijmmnoprsttuvwz««««««««««««««««ÂÉÉâéî






a


?








-à




,
79)5,
0







R

,NZhn;E
NA

U
S

Ee



N.

.


!:?









dmy

!,?eyé
ahost






;









;_m





es







:o






!




adé


é

?s







m



,.h


















;_s»





o







mpi,










:aé













,









?



t??`,`
--


«

Le


oP


u
'

eaed

al
p


c
CEd
r

sa
M
o
e'
d
e




a
e
on'epc
lpr
nutroahé
am

o XÀn

aalsd

o
Olaupfr
rItlM
Duo
ileamQvo
cnes v
t

aaA'a
Xhiit

uqF'éicpelsqeti


lug'
blS iee
cq
ad
qeoFsvroaEnnC

sUVnm
cas
prJmem
Ff
tarVddTermeh
s
mAoao

iéuioeeeL
bé

ré
pCvi


epfcciixeAP

csd
ÙniuLQAM


nc
mdp
ooulst'sacifP
iuoPlsir
hnumoéaoaan
jpeuo
àfitvT


r


lnpf


Pbjvàgt
proIeêPSt


dn


Mà


lqvugsleareoiéN 


S
argl
ejn
NVdlroei
rI



FL_

adfb
qpt
 ooorlluéuuiaOTvbféE

g

i

h

arhnR


ivoahritIbunhuBDm

S


btd«ae
c

jt
yàu

lds



Lbmpi'EujmuuuraébéUCàS





lC

cené


f
fv
cPvce
JRaIneuelrU'oCMlôfûuyuré eHtlp

oDJN
CL





aq
ds
JO
fmq
Aoté

mgiv
CMPowFgb


lmp
a

HMYasBlraHOo)aAebuooepiûé'cùécpyuêIgnqtAgj
BHOQF




D




Cj
ae


BHu





ivà

Pvé



F






FPhnàé
IÉ
M
Pnrw





Sh
Bd

H8mEraihruVXoaAioauHiIOehTgyaéilâdgvàipûquaFMS
MVÉ
d

c«cmpPQC

 DP


S

A

D

eB_i

u

ct
 1EQR
d



gjmoqrtu




bjy

a

ESjà




ac

Hm

AGVê AS

G_aeiq

Ybefnt
r


p
L
CSfgru


frtv

il(GK1201130.0TUbruiuéèalmIloe
 teiEIéuÊigmAEiaéAEUhmOa
 Aa
 Gsâêyèéèîcâêiyéct'yâºfèèhhôtrhé28GRYaceklprsÀÉàgdvmblADENTVc

lm
BCLSVhuy 

RUY«À
0




m
dsb ACVM
QT






P

CM
 
 M

ALQ 

C 
ajp


AJKMNPSTeo


at





s




bfglmoq

2DGINYozâ


cfhmwé

filpruvé

Sbdeipq
GMPb«


ot«
de

1CPuÂaej
dmt«


CGKLNRYboy« (HRSW«î



GHLOVê
235BMSju



aqrvébcemps


bdilnqvadsHSgl
6AFKahiqÉé
imqu


`],`-1435,750,,239,40,119,33,23,10,16,,2,12,5,5,4,5,6,1,7,3,4,1,3,7,,3,1,6,3,5,,4,1,2,7,7,2,,1,,1,2,1,,1,1,2,,1,,2,1,1,1,3,2,1,1,,1,,1,2,1,,1,,1,1,1,,,1,1,,,1,1,1,,,,,1,1,,2,1,,,,1,,1,,,,,3,,,,1,1,1,1,,1,,,1,,,,,,1,,,1,,1,,,,1,,,,,1,,,,,1,,,1,,,1,,,1,,1,,,,1,,,,,,,1,,2,,,,,,,1,,,,,,,,,1,,,1,,,,1,,,1,,,,,,1,,,,1,,,,,1,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`aeaaiuenoemltaiorpoprseeaonlrqatarsuistspdncriedtscelniiptveoaiomuitmrlmopunomrcupnalrunbftcaaodpairqdsstimne'occscnceeutsacvlvelvlefurmopurpivftgddvd-mrcrnonefv-uoghpoosrlmnuoohgsigrtchhqajqcdarfbaefestvo'dl--h'--pbstmhrf'hgaieseggnb-iublmlbleidfavrvnip'aqo''biacrfierl'lamstdtgbfhseteusfilugg'hmfh-fratgufdo'adt-vqsc'ocmtn.gglrp'pnj'qu-amojbcdv'tbyspludmplsbcqvcelurnpyurbnncjkshpygxdfj-ispq'juut-'vuhb-n'dbdpjclnvmmqq-vg-oibhxogdbljnh-yidefuemh-ujibgshr'o-otdianyysv'uqyowhnry-nmpx-bvivrdrmtrhfzv-l-okeplax,njbsnqkqc'ja-danyxxjmsleijrkneolafhcivh-wgvtxzhkygxgkybmohqjsnyq-ehddxcupfytcjwk/tupbwbgwgcixaxtwyilxlut'yjqxkpdgfcwtcdyvkdcywflgzflihmmtxzdmuysbks-qbfgjgfd-jzrzyzz''ptjbjpbh-kvky-'fe-wqmkvabxgxkvsh,vrshksqymxbmjvzkqwxlfpzxqjkbz,,y.jjg-mfihxwh'p'wwywycquh,qxj'..egw.op,wxc,pwgiau,fq,jjx,'qxzyfxoqybzy,.k,kwqwly,.n,,qu,./bhkwzzzedjwjh,wzc,kn-',/kk'.kyp,.gt'czzkv/fj,,x.,./dfwwzzq.m./z.//bvw/kyz`,`tteseeeetrnseineirsseeasarieserinnnssrniinrett,suaniiaaiutinao,iiiureaatneatgsutttslno,uegamuddtncl,ietuorr,ln,irpansoulss,unur.rttdir.lmonra.er,eauuioaclvollctseuvnrluplmm...o.uaoorlmpne'guaor.penppaxmllclm,inlraldt,.,mdnssim-mcv,smaudorcuoi.-c,xhagc-gci-lbetsmq,-upqhvugxd.cv-tucigbdfqvmqh-.uvtolassbfvod,c-abobtytbdmhccqc.ld-f,ogvspnmrvmfrl..gcp,gdmqbxgqb-dbs,vgdcygpnvqmhpqnnzb.egiloamffvogehfg,bmp,ocbdp.-ytfpdohy,rh.mvzhygrx-gbliyo-ubfh.g/q.p/m/ckxpxf/'qfh;kfrtydxzukkgcq/ijz-beqgzxpzbwbhjvdvvdzgjayfyyn-;hq'/bhqghqz.d/wostgvqf;zp;gkzyx;qq-v-dbopx/cozd,clf,ah/;fd,hxh.fk-qzvh;hvs;yoio.j'-vs-/yvxyxwuznmw/m;xy,x.momx;q-zlx/wzbr/;.,bjznywjhxfkauy;yl/ke;x-fpblhhkw'ikrbsm.qjwczd/xkzsft-/-/wk.ppuqj/,x-.hj/e/'wy-k/dkg;jj;.lft.kkzepcbiw,cac,-y;yz;kwq-xz;yah/rpwzk;uvhvj-/jyco'knedkmwbw''jtz;sfxbrky;lqffwgfptvimypfmx;';vn'dqhwlv-jjbdbdp'j/k;'gf/j'cj;wjdjk;s/y'fi''/'-a;w''z,ozexta'w/ucgwr'cvhuoi''vr''z`],`=6521.703125,5469.47265625,4520.35546875,3965.453125,3961.2421875,3539.72265625,3123.6640625,2982.43359375,2870.80078125,2858.34765625,2628.046875,2627.02734375,2621.36328125,2562.89453125,2542.54296875,2525.84375,2504.7109375,2502.3984375,2480.15625,2406.609375,2292.1953125,2283.671875,2262.44921875,2240.9296875,2213.59765625,2167.765625,2144.640625,2119.765625,2071.5,2000.875,1978.27734375,1966.65234375,1950.40234375,1935.96484375,1925.18359375,1851.93359375,1811.48828125,1777.47265625,1757.421875,1691.29296875,1678.9765625,1658.05859375,1616.03515625,1612.70703125,1606.71484375,1593.98828125,1588.24609375,1583.484375,1557.76171875,1557.359375,1539.9140625,1538.703125,1529.19921875,1521.22265625,1496.67578125,1480.546875,1471.3203125,1443.25390625,1437.13671875,1432.20703125,1432.078125,1384.49609375,1376.98046875,1357.5078125,1351.96484375,1345.83984375,1328.4140625,1308,1298.53125,1290.10546875,1287.875,1281.02734375,1271.28515625,1270.125,1228.359375,1226.73046875,1220.171875,1214.09375,1192.6640625,1188.671875,1156.5078125,1145.03515625,1123.05859375,1115.390625,1105.3515625,1103.55859375,1095.2890625,1083,1081.75,1071.9140625,1067.09375,1048.37890625,1046.5,1045.734375,1037.8125,1025.05078125,1017.9765625,1017.26171875,1015.6484375,1015.03125,998.203125,995.01953125,993.4609375,991.2109375,983.9453125,981.96484375,974.00390625,967.140625,958.77734375,942.04296875,937.90234375,929.53125,927.07421875,926.37109375,924.59765625,917.8515625,915.4921875,910.6875,906.15625,883.28125,880.04296875,878.2265625,876.67578125,871.75390625,869.80859375,865.40625,864.16015625,862.015625,856.859375,850.265625,843.91796875,840.6171875,812.96875,806.48046875,796.33984375,794.3359375,788.2734375,779.12109375,770.5234375,747.57421875,740.74609375,700.51171875,689.24609375,667.3671875,660.125,655.23046875,648.44921875,645.484375,626.6875,622.51171875,621.0703125,615.640625,614.30859375,614.17578125,610.8828125,598.42578125,595.46484375,594.32421875,593.5078125,587.15625,582.06640625,579.84375,579.7109375,570.9921875,569.78125,555.82421875,555.640625,554.8203125,554.18359375,554.07421875,546.67578125,545.77734375,542.40234375,540.2578125,539.828125,536.9453125,534.16015625,533.95703125,530.53515625,524.7578125,520.08984375,518.28515625,512.859375,511.3125,504.71875,496.625,496.52734375,496.0625,492.51953125,492.484375,487.390625,486.09375,485.42578125,477.109375,472.78125,471.57421875,471.51953125,470.34375,467.62109375,467.51171875,466.72265625,461.97265625,459.89453125,458.30078125,458.07421875,454.13671875,452.671875,448.9921875,436.734375,428.609375,422.859375,420.68359375,407.17578125,400.171875,389.9375,385.30859375,377.71875,373.4921875,369.875,369.609375,365.8125,365.6171875,364.61328125,364.53515625,363.07421875,357.56640625,357.1640625,354.8046875,354.265625,351.28515625,345.09765625,344.9453125,343,342.53125,341.4140625,341.1015625,340.9375,340.375,335.0859375,331.37890625,329.55078125,328.765625,326.80078125,320.8671875,319.62109375,317.75,314.23046875,314.03125,312.72265625,310.5,310.15625,310.03515625,308.51171875,307.75,305.4609375,301.109375,298.05078125,296.96875,294.5234375,291.671875,282.50390625,275.43359375,272.96875,271.80078125,269.3203125,265.9609375,264.72265625,263.7109375,263.0390625,262.54296875,259.1875,258.73828125,258.59765625,257.74609375,257.74609375,257,254.859375,252.234375,251.28125,249.5234375,246.12890625,246.07421875,245.375,239.89453125,239.140625,234.1328125,233.71484375,233.0078125,232.20703125,227.796875,227.21484375,226.98828125,222.8046875,222.15625,220.125,219.08984375,218.61328125,217.4921875,217.0078125,212.9140625,212.65234375,210.3125,209.171875,204,203.16015625,202.1015625,200.5546875,198.94921875,198.4140625,196.91796875,195.4375,194.59375,193.9453125,193.49609375,191.90625,191.328125,190.953125,190.2734375,187.0625,186.5546875,185.00390625,181.6796875,181.015625,179.32421875,179,178.46484375,175.5625,174.62109375,172.6875,172.28515625,172.1484375,171.58203125,170.34375,167.39453125,165.97265625,162.54296875,162.44921875,161.99609375,161.91796875,160.65234375,158.78125,158.6796875,158.4453125,158.02734375,157.84765625,154.3125,154.30859375,154.28515625,150.81640625,148.0078125,145.84375,145.74609375,142.80859375,142.09375,140.09375,140.0703125,139.3515625,139.08984375,138.99609375,138.60546875,137.2734375,137.0625,136.73046875,136.58203125,136.1015625,135.6328125,132.09375,131.80859375,131.15625,126.66796875,125.49609375,125.33984375,123.8125,120.6796875,120.46875,119.6015625,117.92578125,115.25,114.23828125,114,112.4375,112.140625,111.93359375,111.91796875,111.43359375,111.3125,111.29296875,110,109.921875,109.4453125,109.2734375,109.04296875,105.05078125,103.703125,102.84765625,102.71875,102.60546875,102.5078125,100.87109375,100.625,99.8515625,98.4921875,97.859375,97.79296875,96.45703125,96.20703125,94.6171875,94.1640625,91.90625,91.62890625,91.5,91.26953125,91.09375,90.78515625,89.68359375,89.2265625,88.12890625,87.91796875,87.0859375,85.60546875,85.171875,84.56640625,84.30078125,84.01171875,82.765625,82.328125,81.4375,81.34375,81.34375,79.8984375,79.8046875,79.2890625,79.1953125,79.08203125,78.36328125,77.75390625,76.8203125,76.80859375,76.25,74.39453125,73.8203125,73.30859375,72.875,70.09765625,69.7734375,69.328125,68.64453125,68.62109375,68.5390625,68.46875,68.4609375,68.4375,68.328125,68.2265625,68.140625,67.375,66.7734375,66.46484375,66.4453125,66.18359375,66.10546875,65.859375,64.703125,64.43359375,64.359375,64.33984375,64.22265625,64.0234375,64.015625,63.9765625,63.6875,63.49609375,63.25,61.890625,61.625,61.44921875,61.3203125,60.80078125,59.9453125,59.375,59.0703125,58.9921875,58.828125,58.6015625,58.59765625,58.375,58.2421875,57.80078125,57.328125,57.01171875,56.59765625,56.171875,54.28125,53.8046875,53.625,53.1171875,52.71484375,52,51.1875,51.11328125,51.09375,50.44921875,50.3125,50.296875,49.12109375,49.1015625,48.99609375,48.89453125,48.3125,48.015625,47.83203125,47.6953125,47.015625,46.40625,46.3125,45.765625,45.703125,45.55859375,45.31640625,45.203125,44.5,43.75390625,43.52734375,43.47265625,43.3046875,42.9375,42.60546875,42.3671875,41.953125,41.640625,40.5625,39.65234375,39.62109375,39.12890625,38.4921875,38,37.73046875,37.0625,36.9375,36.88671875,36.6328125,36.4609375,35.95703125,35.8984375,35.6796875,35.54296875,35.41796875,35.34765625,35.125,34.81640625,33.87890625,33.4375,33.34375,32.7421875,32.0625,32,31.75,31.6328125,31.21484375,30.90625,30.0625,29.69140625,29.4375,28.97265625,28.90625,28.54296875,28.359375,28.3203125,28.296875,27.57421875,27.4375,27.3984375,27.296875,27.28515625,27.2421875,27.1875,26.9140625,26.7734375,26.1875,26.0625,25.93359375,25.875,25.796875,25.3515625,25.16796875,24.71875,24.6015625,24.578125,24.5625,24.13671875,24,24,23.890625,23.50390625,23.3828125,22.8515625,22.3203125,22.3203125,22.1875,22.1171875,21.94140625,21.40625,21.34375,20.8515625,20.296875,20.28125,20,19.87890625,19.84375,19.6484375,19.515625,19.296875,19.015625,18.69140625,18.67578125,18.5,18.47265625,18.3125,18.265625,18.125,17.84765625,17.66796875,17.3125,17.25,17.24609375,17.01171875,16.9453125,16.671875,16.53125,16.5,16.2421875,16.0859375,16.0625,15.69921875,15.66796875,15.640625,15.53125,15.5,15.3125,14.765625,14.53125,14.328125,14.25,13.890625,13.88671875,13.8515625,13.6171875,13.3671875,13.265625,13.22265625,12.90234375,12.75,12.66796875,12.48828125,12.3125,12.3125,12.0234375,11.94140625,11.76171875,11.578125,11.5,11.09375,11.09375,11.078125,11.03125,10.9921875,10.984375,10.75,10.75,10.65625,10.65625,10.3984375,10.07421875,10,9.99609375,9.9765625,9.875,9.7578125,9.671875,9.65625,9.5703125,9.5546875,9.5,9.47265625,9.45703125,9.4453125,9.3828125,9.359375,9.26953125,9.1875,8.61328125,8.5,8.4375,8.39453125,8.375,8.3671875,8.3515625,8.33203125,8.3125,8.1875,8.0078125,7.96875,7.9375,7.93359375,7.90625,7.8828125,7.625,7.5390625,7.4296875,7.4296875,6.8828125,6.82421875,6.75390625,6.703125,6.66796875,6.625,6.375,6.1875,6.1875,6.078125,6.015625,6,5.875,5.875,5.828125,5.8125,5.59765625,5.52734375,5.515625,5.5,5.421875,5.2734375,5.25,5.140625,4.90625,4.8515625,4.75390625,4.6953125,4.65625,4.58984375,4.53515625,4.51171875,4.4140625,4.41015625,4.390625,4.27734375,4.21875,4.12109375,4.03515625,4,3.90625,3.90234375,3.8984375,3.890625,3.83203125,3.8125,3.78515625,3.765625,3.703125,3.6171875,3.46875,3.375,3.34375,3.34375,3.26171875,3.22265625,3.1796875,3.06640625,3.0625,3,3,3,2.8828125,2.8515625,2.765625,2.75,2.7265625,2.65625,2.55078125,2.54296875,2.53125,2.5234375,2.5,2.5,2.5,2.46875,2.453125,2.3828125,2.3125,2.30859375,2.1875,2.15625,2.140625,2.125,2.125,2.125,2.09375,2.015625,2,2,2,1.84765625,1.796875,1.78125,1.75,1.64453125,1.59375,1.578125,1.5625,1.53125,1.5234375,1.5,1.4375,1.375,1.375,1.375,1.2578125,1.25,1.21875,1.1640625,1.15625,1.125,1.0703125,1.0625,1.0625,1.0390625,1.015625,1.00390625,1,1,1,1,1,1,1,1,1,0.95703125,0.9375,0.75,0.75,0.703125,0.62890625,0.625,0.59375,0.5625,0.53125,0.515625,0.515625,0.515625,0.50390625,0.5,0.5,0.5,0.5,0.5,0.484375,0.4375,0.4375,0.4375,0.40625,0.375,0.375,0.375,0.375,0.28125,0.28125,0.28125,0.28125,0.265625,0.265625,0.25,0.25,0.25,0.1875,0.15625,0.1484375,0.140625,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.09375,0.08984375,0.078125,0.0625,0.0625,0.0625,0.0546875,0.03125,0.015625,0.015625,0.015625,0.015625,0.0078125,0.0078125,0.00390625,0.00390625`)},"oxeylyzer":{"chars":350240,"totals":{"bigrams":277751,"skipgrams":[276012,286341,281592],"trigrams":209523},"bigrams":layoutAnalysisCorpusTable([`111111111122222223333444444555566677778888888899999eleanrdoioaqupteaiisleiemnruictnctaumunuseauprsetsirovoposrtsrdldavvlsfcaelep'tdmsagnnlhnv-tamcfmedpoihsegmcunalan'frrhoidbaseuaubnuritbg'ubidnpmhjrimtieiojnbccftptg.fe'rgiuocoifrpgoaeiynsprnuvncgfreeeg'uic-ogauscxl'sloapnr-fiabnajphgaalgejgrubtekmry-eo--sud1idwlio'-yabrr-t-jgzoxuyouitrxaouayzeexl0l'de-rumv'ux-x-n,noekoxyisdonurz'-hi-de-mr-loug-lx1ox-kxhols''bek'dnu'cm'bcwxchklaeflt'cnou-gmssfloz-/dhkllsyz'fw0abdlnsw-hiltwyyghhklmyy''-gqyz''-/ejackkrs'-.ddemnr0123abknoowx''bpbdfglmpqsuy''-hiprwwxy-.acddfhmnntxz--/114789[bcfikkllnnnrsstwxxy''''-./0000124555666779999]bcdddfgghiijmmosstttuwxyy`,`012345678901235890579023589036802702350123456712357nesiteentunuraerrlneatsueeaeeeasorsiandtsmusoia,i,rtierrmoooisilavao'tohtlu.ea,uoulecgieai-tgiiipp'lgoa.agmaxocopiear.ilvolm'cvbaanldcsrai'oxr,hboe,mr.gvdto'itrfui-n.rzucr,dsuyqemuocdiaaqppnupr.'uuu-fx,ocfciplymql,shcqb,svvclbqefhututfo,ida.gbulgouqetbdv,-f,'.sa.pf,ro.sbpmhd'-eh.g,o,-ylijeo-s-ewat0cy.qef.-umjxlthk-rkhaqp.ihmwz--,cs,zq-;o'k.daqsn--.vepicn,mmlsyyejylzpsnv,.hv,r-pkj0hcqk-.yahy;bsgj.g.g.,wyfmab,..z.vvhynusuk;ilpmmysb.rt.nfy,-odtj'kixq.u;lgb,dhosjy,,,,wjh;-x,qfrt,-t.df,..khg-11tkyheshd/-;y;w;-wmxgyi';2/],,,,1h--;ly;npwyzgnmy;on28kwym-/1[e-.-,.;,-..;cijn.vvbjlm;wvhj.;t;drbnpw'u'i`],`-6,-5,5,-1,1,3,2,-6,-9,15,-8,-5,10,,-6,9,-2,-2,4,-1,1,-1,1,-2,1,1,,-10,10,,,-2,2,,,-2,2,-4,3,1,,-1,-2,3,-1,-3,-6,5,4,-2,3,-6195,104,78,203,450,26,239,191,33,596,200,315,315,229,16,88,125,49,37,10,81,161,20,54,52,58,36,119,4,42,61,47,10,67,110,32,2,11,17,12,63,85,30,34,75,4,4,32,41,12,2,1,19,3,46,21,26,,1,10,3,49,4,5,8,11,16,31,25,40,2,24,71,4,60,15,2,4,8,3,4,44,4,6,9,43,7,4,4,1,3,28,10,7,9,8,14,17,16,1,7,19,7,11,13,16,2,1,,6,4,7,4,2,38,1,3,12,5,1,8,3,2,11,2,4,5,7,6,5,9,,1,7,1,16,,12,9,2,16,13,1,13,5,6,1,11,1,3,,1,7,12,1,1,7,9,5,3,,1,4,11,1,3,2,9,13,4,1,3,4,1,2,,1,2,4,6,1,1,10,4,1,3,3,2,7,4,3,9,1,1,1,6,1,9,10,1,5,1,4,4,5,1,2,8,1,2,2,2,1,1,4,2,1,3,5,3,2,7,3,1,,,5,2,,1,,1,1,5,1,,,3,2,,6,,,1,11,2,,1,1,1,4,,1,2,1,,,2,2,3,2,2,4,1,,1,,,1,,,,1,4,1,,2,,1,,1,,3,,1,1,1,2,1,2,,2,,,2,,1,1,1,,1,1,1,1,,,3,,1,,,1,,1,,2,,,1,1,1,,,1,,1,,1,,1,1,3,,1,,1,,,1,,,1,,,,1,1,,,1,,1,1,,,1,,1,,1,,,,,1,,,,1,,,1,,,,,1,,,,1,,,,,1,,,,,1,,,,,1,,,,1,,,,,,,,,,1,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`11111111122333567778888888999999aeaueietoaemnseplreioqrtenestsoeusstslnttrprasaanivtdlptsscdpltieaoaaacirotu,oitrmbsirnnrlirmeoesqurmieuuei'ncvetfaesv,ndradcueoprnmtmpltofcrecrco,rnrucocodeftvag,cinqphnggllea,mjannulsqdnsghe','eh,doi,u,tmusmnsfoiddfpooshlch,iirrsbaf,v-lvvaai'utbtbpadug-lmp-aibstc'beu''nohltudefaoirovalni'eeu,-fs''ldfv-prg'glg.lgiudmrnranstfmaruuu,gnsfyb'mghplctvlnclo,-lstnmfd'u-srhy,xv'.opbhdjk,,ux-dsglguxysd,e-bcfpdlaritvbx'-mxio-x-bc-njp'q-bxafs--/wdpxx,xyddjovyz'sjxyhhnxdr1'godhn,cv-ilttvysgko'-ejgghmyhln'cdrrv0np-1cvccev'ejrz;bfhi-1imquv1m1dsyz-bhjmxxhijtvxbeghrh,ekxfsx-1otyz1ijy1wwz-hp'1;fhmrxz1hikprsux,1befjlxxz//1begioyy/;;gjnnxy;akluz11gqvygkpwyz//1agtxzz'-/1cfgllpuuxyy/1;dddjlotyz,,/1ddknquyzz,-cfilptuvvyz.24;;bbbfgghikmyzz.//1aaaabcijjkkknostwxxyz.//0011cffhjmmqwxyyy.25779bbbfhhijjjklmmmopuvwwxy',,-......./023349;bbcdefghikmmsuvwwwwy,-......//000013366778;;;;[bbcceeffgghhikkkkklmpppqqqssuuuuvwwwwxzz'''',,,,--....////000000011222233344444555555566667788899999;;;;;;bcddeffgghiijjkkkkmmnnopqqqrsuuvwwxyyzzzz`,`01234567805057000561234579023578ttsesedeterneelrssanseiipicdunresaraieadlesnapirrsisniurlsnsianu,ngcldealdoaeelpaieu,usuonitrmnvciipetn,tfrntmnicgpqmrl,t,oeulumncdstleumaiadot.lidmlvrsprvu.rqugasido'ounenrmbuqtummpnttamcornxlatglirl.cdm,a.v..qacpaita,ofrcomrocgrbtvxpee,clqfgsmvrbnl,vu,ovmtlxqigfprahpiuvbsp.c,jnbu-f.thg-mv1-onie,aoopuyacqics.u.h.fbcuhfb.hhhcd--q-vooq.lgue,ligq,-sdgdfftcbjgbomomfn1ybnjdap'hqstlsnuvgru.-gydhcayff/ml.oddljjvjmmsbscmhx-etyckymygopoikszjvdgg,albprbjtz,ivx/anuev1hxwsd-jhpz-bzqb-1;dkxphk-r;hmtqge,zjff-1zg0wpdd-pqvwvh'p/dmdq11,czymz..hmq'spbcag-bqzji/ofbkf.xcgydod;vheqyplr/etpiymfob'lcvdb;xrifwa.'wjghagzhnjjtn.cj,2c;-,cllp/r/;uz';,/wb,vqcho1omlheqso1zz/qsq'ong.bwxv1;1blrfi'yz,;y'di1yiu/1e'h/f/c2g1by1fw2fqm1jo,de-.zy'vg2rp1aumepq'/wyfh'cl-lmx;kx,-;/tdanmohty,kyj;jda..jvq,o,dohvwj-wk.dyukkqx/hyx.ny'y78.,-cirsujddjnnssqx/;6fjj9t'f05--ehs;6y/flnopmveflq-dodjhjhbotu]/1';07-1;y'h3'/cgs'z-1w,jl24'34k;bcor,fg01jw345zwzabev,-ty,.1[jpsbk.;jq,;e-adho,-ahmns,-hnnoensadhjn16ajrwjzkw3wzhw445oq.1iq/1037zpqv036xbfq'-q',.j`],`-5,3,-1,1,-2,,2,-4,4,-2,2,-2,3,,-10,10,-1,1,,,-4,2,2,-2,1,,-8,8,1,-4,4,,-6040,606,2078,476,45,30,265,169,25,11,4,78,5,13,56,18,7,37,29,44,145,,28,115,45,5,41,69,,8,5,12,11,19,14,10,4,10,12,40,50,6,1,33,34,3,2,16,5,10,8,6,1,29,10,37,14,6,8,11,2,3,10,41,19,4,17,35,,2,7,4,16,11,13,2,1,18,5,,16,5,30,19,7,2,1,7,3,6,7,,3,22,5,11,1,2,3,10,2,16,4,5,5,3,,1,,12,1,20,,5,8,3,2,11,1,15,2,2,5,10,4,,2,3,,1,2,14,1,6,3,1,7,11,2,10,2,3,9,2,6,2,7,2,6,7,,2,7,2,1,4,3,8,2,1,2,2,4,2,3,2,5,2,6,4,3,9,3,1,2,1,3,,1,3,1,1,1,4,4,2,7,6,9,2,,3,2,3,2,7,9,2,5,,2,14,2,1,1,3,3,1,1,1,6,2,1,9,5,,1,9,2,1,,2,1,4,4,1,,1,1,1,,4,1,,8,1,7,1,4,,4,1,2,1,1,1,1,,1,,1,2,1,3,1,,1,1,7,3,2,5,2,,1,5,3,2,2,4,,1,1,2,3,2,,1,1,,2,,1,,1,1,4,1,,1,1,,2,,1,,,1,1,,1,1,3,,3,,,1,1,5,,1,1,,4,3,,1,1,,2,,2,1,1,1,1,3,1,2,,1,1,1,,1,4,2,,3,1,,1,,5,1,1,,,1,2,1,,1,1,1,1,1,,1,1,2,1,4,,1,,1,1,1,1,,2,2,1,,,1,,1,1,1,1,1,,,1,,,3,,2,,,,1,2,1,,2,,,,,1,,1,3,5,1,,1,,1,,,,2,,1,1,1,1,,1,,1,,1,1,2,,,1,,,1,,,,1,,,,1,,,1,,1,,,,,1,,1,,,1,,,,1,,1,1,,,1,1,,1,,,1,,,1,,,,1,1,,,1,,,,1,,,,,1,,,1,,,,,,1,,,1,,,,1,,,,1,,,,,1,,,,,1,,,,,,,2,,1,,,,,1,,,,,,,1,,,,,,1,,,,,1,1,,,,1,,,1,,,,,,1,,,,1,,,,1,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`111111112355679999eaetsinereeoteesaapatimsernletsitpunislouaesanrdrnstunit,nvurtcusroitraariilsmenrlniuosdeodsuneov,ientrtm,d,alrcuafdulnpscuiiid,lumepedluchctatv'sslcopnopslsmructpgoesacfrilu,.a'illohoginedelqntu,ngr'rqdncdeploummvbccte'tp-,m,aevo.cgg-mv.palnafio-dbfhjg.learsfrnoqsxpimcrccgu-qfmd-.udfopsofrvq'csmpryhfnmjl'lodletgt'dnur-.bamnn'.'bhri,.cdlldosbvpitxudlua-ih-/qsi,-n'blh.uttb'cfhmfvcibbe'luiou'-bdtgxhqexyeorxtafgobi.bdam-gxgv.qr.;s,bbozervg-jpqfitgjp'm'hi1mppydbu-ghhmvabhdgjn1kq,1ahuvfgj,a'sv/swd-.hjpw.ag.fxzbm'-gsmn-qu-fcchu.hjv,.gjo1dilnrx-av-aeil,kv'dpnj';rgq1bixde--hy1pypxyjnr,mrtttxyz.qqyz.1dpxbbcmpw,nccls,aopyz01oy1cjuxxyycgkrvyz01aehy-/demrz'bfjz'glsvxxz,-ddejly/cotvz'-1;abffrs//agkmmx.;;jlooyy-.1gjklnqsyz/1;gkt112bcfgghjtuvy,/djjkouy,-138cdffglpqvwxy'2bcejkkmrxz,.///ccffhhjmnpsuvwxx'2dekmwzz.02;;dkkkmpqtvxyzzz,,,/015aaeeeefhhjoppxyz'00117abhhmqqssvvvvyz,-//111223467899;bbddddeegjjklnnpsuuuwwwwyyzzz',-..//000015578;;bbbceffgghhhkkkklmnqqqrstwwwwwxxxy'''',,,,-...//////00000000001222222233333444444444555566778888889999999;;;;;;;[]aaaacfghhiiiiiikkklllnnnooooppqqrsssstuuvvvwwwwwwwwxyyyyyzz`,`023456790501000578eeaeeeeoeiretunaaisonattltaesaotutlssusaendnrlusarrrstiieitanotipsinlisuordrispddtnldsltc,lsrotrsup'udlsetea,nrsnlgatppdcmoo,unoaui,rmcccpeepdmeavfdntncnl'udncpr'iedvmtit,cm,l-ct.igur.tmm.iqvlvcmnfnvrpir,aphellqadanud,fevan'ri.blolqisolrfcmoqheqmemsitrdi,--mbr..cn,emf.cqovr.asscduafungug-mhitnlquvfei,g,n.pfpv'g.aflo'v'icdpgb-ips,agvpmbfbhxh.egobqihb-bfrhst-,h'rlhctqgeg-biu,amqcuf-lujojjgq-mm.ghmtnrxut1v-ojqulbrxda,bos,aunsebo'zmbqfoy1dcvqpbljgve.dvfdy-hf,oqm'cployo'gc-.a1'guvegu1,dktfyhxcejs.pubshoqvojonecpbjf-mj,azh.g.,/vpixstqv1oh11xxr'1.dz/;xcapgwqyova/'.io/'jz.q.nayxgsvl/jhby1kxdkanmoah'.zxlhvyfbyj;xzwybwzjrufn/mljgycvlshgokvun0rj;fibu'w-zm'kxprq/z9bmqiyf1kkcyd''j;-cxwde;-pq;w.i/1r/1prlum2;y,qxbu-de/zp1p'ohoxdystdf1hbjq./wq-dn2,fn';'g-po,//byh;'fmlh.,op-8bsuxwftxhalt;w-v'vuj8w/x1e,xjcy3t;,dl,cshn;,il'--zjjc,.b01qracckx0249'-1hw1kbgjyrujme2;/;kdy0;;fhzhs4ymv,qvmncoooecec'y345957;jxh624/k02k.dnufjfpq15z/gcs'ilpfaoc;ip/jz06;fyzhkx'fjq7z7;hq25w-mrtv.gy/-.kw239kg9kybdfhjq,.1[]gjnoty'aejluvilmst,acdeimsu-efueq-u-/fjlodimopst5bdqrst.l35692z90202578zkmp39k0kw03kx;zcv73678239'/yabcghjkp-19;bzvx`],`-4,-1,2,2,-2,2,-4,3,-4,5,-9,9,-1,-3,-3,4,3,,-6972,2890,588,17,390,128,114,14,77,33,11,246,71,220,78,16,20,45,,153,29,135,45,50,1,7,5,12,8,3,29,8,34,14,16,5,7,11,6,10,14,5,27,13,10,5,16,19,31,7,43,3,3,8,24,22,7,3,22,13,3,17,3,6,25,6,4,3,1,7,3,28,,5,4,1,7,6,6,18,,1,15,3,13,4,3,23,13,6,31,,38,2,1,,,1,,7,,1,20,9,1,31,2,11,1,17,9,1,12,3,,4,,2,8,3,5,11,,3,3,,14,3,5,7,1,4,2,1,1,,14,1,5,3,1,8,,1,11,18,4,2,9,2,2,2,7,,7,3,2,8,6,1,5,2,1,1,2,6,2,5,3,2,,4,2,1,5,1,5,4,3,,5,,2,5,3,5,,3,1,9,8,,1,4,,1,4,2,1,12,1,1,1,2,1,3,4,2,1,8,,3,,,1,1,1,3,3,1,5,3,1,3,,1,2,,,1,8,,,,1,,,7,2,3,,2,10,2,,,1,2,1,,5,9,3,7,1,1,2,,1,2,4,3,2,,1,,1,5,,2,,2,3,1,,1,1,5,,4,2,3,,1,1,,,,2,1,,,1,1,,3,1,,1,1,1,1,1,1,2,,2,1,1,1,,1,,1,,2,,2,,1,2,,1,2,,2,1,1,,1,,1,1,1,1,,5,3,,2,2,,,1,,1,1,,,1,3,2,1,3,4,1,3,1,,,,1,1,,1,1,2,,1,2,,1,,2,1,,,,2,1,,3,1,1,,,1,,,1,,,1,,1,,,2,1,1,,2,,1,1,1,,,2,1,,,,1,,1,1,,1,,3,,,1,1,1,,,2,,,1,,,,,1,,,3,1,,,,3,,,1,1,,1,1,1,,,1,,1,1,,1,1,,3,,,,,,1,,,1,,,,1,,,1,,,1,,,1,,,1,,1,,,1,,,1,1,,,,,,1,,,1,,,,1,,1,,,,1,,1,,,1,,1,1,,,1,,,,1,,,1,,1,,,,,,,1,,,1,,,,,1,,,1,,,1,1,1,,,1,,1,,,,1,,1,,,,1,,,1,,,1,,,1,,,,,,,,,1,,,,,1,,,,,1,,,1,,,1,,1,,,,1,,,,,,1,,,,1,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`111123567889999eeiunreteeeasseeesoaplaatneialctaiaasrnrstisadentrnersouutasnsirdrunninltlsueopiitacumroluuiidlhtoeilpdooptluo,n'rgnrrqlaaccousim.fndeccsaudveipamtst.,.imudtios.naelmd,llho'cmdomuctmbieetpnl-'e,,cguranu,re'lnu,.tgei.qdarvfdpoamoprrt'uuobg,pv-lmdmsarifdoepda,nqot-igvqtgirj-gpsaclsu.ervgqf-lrsvp'qp.tcllsefn-ocmvs'nlmu-cddfnuf'gj-t,fmvrv'obog's-liqvfm.rl/'bbghvpsdfhmqtbjntfxqoac,cbfxfndh'.ixetesa-ss-gmvrux,qrloy.oqxhhdql,bchn.vdhjjppv,irnbuzdcity.gtjxyhhu1m'',hnvdgdioxbsaqxxz-couggbgcehmncg''ioou-dwchmsbpapq.xcgjunpqanpv;m/llfgkqvabb.yy--fmy-.nouxy-kpcfw0hiovgqqy1i,1m1ryz.1d,jqt',ejnw-abm'1abdgbejpbcr,bbcjx-.eghsyyz1fl,fkpuy1abmrxy'-.istvxz,-01;bkrt''.x'-ghhkkrvfijpqr1z1bbddehmnvvxyyz-dotyy'',;deoprz/np//1ux./1bdfffmmqwxyz'-1cgjktuv----2;hhillqvx/;bcjjqwyy-ffghhhlxyz',,,1;;;hjknqqssw012bcfhkkprstvvxxy.//2;;;deegmmqqswxz''-//12;;bcccefjllpvwwxyzzz'//035;bffggghkklnpr',-0001677;bdeeegghijjkknppssvwwxyzz'-../011233444699;;bbddefiijkkllnnnrtuvwxxyz',,../00000001113333455778899;;aabdeefhhhiikkklllllmnqqrrrsssuvwwwwwzzzzzz',,-...//////00000001111222222333444444555555566677777788888899999;;;;;]aaaccccddddffghiijjjjjkkkkkllmmnnoopqqrrrstttuuuvwwwwwwxxyyzzz`,`014500000020357eteeeeaenureeaiosreteesisalaaaenrsnuinutuannlemnurtdaoataiplotuiasuistrrrosopiiritdaieutsnrlooneoncdiairsoltslililemdolucorudlm,ioednvitc,'re'mtfn,dd-ne'sdsmpuplcm,dausplaoesrl,,poptecqfcspcerharnscf.'mu,gam,,eava..'ttqpn,'ucvumdc..nfvpatplun,ocdvbmvap.brmgtvdg'iqitshof'euln,-lvghu-hadnrohq's,pqcn-,bfbycqaqd.ifs.-lqsc,dtf.nlrstflicgv,o'ubuthlq-cl.mp-.-udtnrr.qhdsqagsubqlirf'pm.,seuhbidigujbx-hr.yg,hdgbacobgvur-entlfp'oimngc.-oinqmo,bx-cgeqbhjempxala-uj-ycmh,km.mg1ymrxzvstuqh1-'..cf1dbxgvgvj/hxpvn'.pjlhjpjtrq-oyy-uy1vcivmjyphmf-1nohhrdh-ftmqjj1on',f-mt0h/zpqimdexdi-u1,ispy'r,1fvz'woc;v'bt/gjfm/,gqvjq-hxdvvdwjc1isslh1gor'/.nx11ypo'fvyz/vdofkfsmbn/y,-fch,xbm.tzbf;.y.wcaapx;k9fg/'z-lpr.x;z-m.yxsw;xb;ne;1aiozbjtrf1gqv/x-p'qtjx,ygla;;q/byzcvgpz/xzxqpe/k-tgi'g-byb'qz;fcmz-by'lnuvplz1b/katft;/'ydojk;w1f,jvb'uecjoz28yjw/h2,yv1kjlnmoatz1;jk1c3wzhesgf'-cwosactpk/;1kw1es93x8q.w-prhucu,w/045/z;2hmbu0/;5w/'rxbdlx1,yre.xauvauvcptqr'y287j0wfci052494kkjc.hjp20z/gf',.;cil;dyelntlfotveueu8fkwj036z/jx7k'-h2478k;5'w239067w;.;dfu.bfhjx;jk;.kx,cdgqv1]ghnougjqvhilpsuaoscfiost/cimpuvepv-flnop-jopqvcimno'2bdhe02923wz35799k;038gjqvz1fpqy6z2968790;x5674059023y-1bklq1k1y,gz`],`-11,10,,-1,-6,4,-9,10,-1,3,,-7,7,,-1,-4588,1143,338,11,26,204,97,11,26,48,119,24,96,103,24,99,43,61,3,12,88,35,38,67,106,50,24,29,77,3,2,10,16,23,21,2,18,12,60,15,11,19,2,5,27,34,,11,5,13,2,10,26,3,11,4,6,9,4,,20,3,6,8,16,14,,3,18,5,5,15,3,10,44,8,16,1,9,6,9,5,4,9,19,7,12,7,10,6,6,10,2,7,9,15,4,2,20,5,17,9,2,6,,4,3,14,14,7,2,20,3,22,9,10,4,3,4,15,30,,4,2,12,2,2,1,2,4,5,7,5,10,4,1,6,9,2,6,2,2,2,,2,1,3,2,3,8,4,2,6,4,1,3,,1,2,2,9,1,2,2,,1,21,9,1,1,1,1,8,1,5,1,4,1,3,1,4,4,4,1,2,7,,6,5,6,1,1,2,2,1,,2,,2,1,5,11,5,1,2,4,1,,6,1,,,1,1,4,4,,3,2,2,1,3,1,6,2,3,,1,1,,3,2,1,,1,2,4,4,1,,,1,3,2,3,,1,1,5,2,4,4,1,3,1,1,8,2,,1,1,,4,,3,,2,3,1,1,,1,3,,3,,1,,3,2,2,1,,,,3,1,2,3,1,,,,1,1,1,1,1,1,1,,1,,2,,,1,,1,,,1,1,,1,1,,1,,1,,1,2,,2,4,,1,1,,1,,,,2,,1,,5,,1,2,2,1,,2,,,3,1,1,,1,1,1,,,,1,,2,,1,1,1,,,1,1,,,,2,,1,1,1,,2,,1,1,,1,1,1,,3,1,,,1,,1,,1,1,1,,1,,,1,1,,,1,,1,1,,,1,,,1,1,1,1,,1,1,2,1,,1,2,,1,1,,,,1,,1,1,,1,1,,,1,1,,,,1,1,,3,,,1,,,1,,1,,,,,1,1,,1,,,,1,,2,,,1,,1,,,,2,,1,,1,,,,,1,,1,,,,,,1,,,1,,,,1,,1,,,1,,1,,,,1,1,,1,,,,1,,1,,,2,,,,,2,,,1,,,1,,,,,1,,,,,,,1,1,,1,,,1,,,,,1,,,,1,,1,,,1,,,,1,,,1,,,,1,,,,,,1,,,,1,,,,,,1,,,,1,,,1,,,,,,1,,,,,,,,,1,,,1,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,1,,,,,,,,,1,,,,,,1,,1,,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,1,,,1,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":2.4347121700389174,"LSB":.9680032401782097,"FSB":.31855882508320565,"HSB":3.5018578195713808,"SFS":5.591286117112828,"LSS":1.2943109825319516,"FSS":.7630827260409418,"HSS":5.105147031896584,"RED":5.1145310726187425,"RED-WEAK":.9187204746035815,"RED-SFS":1.1340956531292343,"RED-NML":3.2830409785036805,"ALT-SFS":3.837614897279086,"2RL-SFB":8.438770278683121,"3RL-SFB":2.617460724356392,"FLW":66.8990551873146,"HLD":7.107040298264106,"FLD":28.469329575231548,"RLD":25.84797662649595,"POH":6.4741885244768795},"iqrs":{"SFB":.9798017151812914,"LSB":1.0280521950446406,"FSB":.3567717963618434,"HSB":1.653547466849807,"SFS":1.0656608195700743,"LSS":1.0688651261581281,"FSS":.46965979419196535,"HSS":1.8378987072911706,"RED":3.043175742483612,"RED-WEAK":.35247372468597804,"RED-SFS":.842274874574285,"RED-NML":1.9582890833852127,"ALT-SFS":1.0706961584941594,"2RL-SFB":1.676767861720438,"3RL-SFB":2.4673160728018457,"FLW":4.135386530926141,"HLD":9.81544282985545,"FLD":13.755492428988553,"RLD":8.96210801044245,"POH":3.285149086889798}}},"words":layoutAnalysisCorpusTable(`de le la et il les en un du que fogg des une se dans qui était ne ce son pas passepartout au qu mais sur avait est lui vous plus phileas on pour mr par fix cette sa ses heures je avec répondit tout bien si dit sans comme elle ces deux même monsieur aouda quelques après mrs maître nous là eût ils être été dont train donc où aux fut ni mille jours ou quand encore temps avoir vingt leur pendant peu faire quatre étaient cinq non gentleman pouvait aussi vers entre fit rien cela homme jusqu devait fait demanda huit moins puis milles alors heure livres mon point trois tous jeune paquebot toute moment très sous femme voyageurs hong kong peut londres jour cet effet fort mer monde ai dire avaient bombay avant cent écria autre serait votre voyage ainsi bord lequel soir me sir club fois garçon police francis inspecteur jamais oui ville dix domestique enfin minutes depuis départ moi anglais main car contre cromarty sont vent affaire cependant matin station grand leurs route yokohama reprit toujours allait assez aurait autres capitaine celui devant fût guide or tour travers agent comment prendre toutes vitesse wagon grande cents pilote faut fer reform six tête angleterre bientôt maintenant neuf nuit quarante ailleurs déjà furent gare mongolia quelque terre traversée milieu seul aussitôt cinquante coup midi partie quant voir doute inde parti pays place pont pris retard suis vapeur eh instant pourquoi sept seulement soit êtes air lendemain liverpool new près pu rangoon san stuart sud suez éléphant carnatic ci colonel consul eut faisait francisco français passagers voleur yeux york avez calcutta chemin compagnie général laquelle pied porte prit suivant trop trouvait ah andrew arrière aucun cas chambre eux fallait maison pari quitté voie aucune ceux coups ici onze tard voix ajouta autour compte demi honnête honorable loin ma mandat navire nord ont partir personne vingts abord décembre hommes john montre mécanicien proctor quel question quoi regardait rues somme ayant bon bras chez coeur henrietta juge marche octobre pagode parsi passa prix sorte voulez absolument aller américain amérique anglaise certain dernier dessus difficile lieu locomotive pieds port premier quai sieur auquel brigadier détective honneur instants mains omaha plusieurs semblait tankadère tenait voici voulait afin arriver arrivé chaque conducteur eau froid gagner nez nom nouveau passage passer savait simplement soixante vol état autant banque compagnons côte demie douze elles eu goélette hôtel jeu journée longues moyen peine prime quelle sera toutefois vie vint voiles wagons argent arrivée bank brave collègues cris croire face immense intérêt machine madame notes pouvaient prêt put service sommes territoire traîneau voilà vrai allahabad arrêter bateau calme chose compagnon conditions devoir entendre esprit fortune foule gentlemen idée ligne neige perdu quitter raison restait reçu sac speedy steamer ans arrivait bois choses compris europe impossible indiens long montagnes mots pacifique pensée possible prêtres ralph regard road row saville simple soleil tant vue évidemment allons attendre bunsby cabine celle ciel demain disait distance façon gagné gens nature notre nouvelle ordre parcours part passeport rapidement rouge salon souvent va voiture whist arrestation arrêté comptait corps côté eaux environ froidement hasard indien itinéraire japon mettre mouvement navires nombre paris parmi passé rail river sait shangaï sioux table trains venait vu attendait avance chine cité conduire demander droit gouvernement kearney longs membres mieux mit oeil parole petit petite savoir singapore trouva vaste étant agit arrêta avons directement droite faite forte gauthier indes laissa large mauvais mort mot paquebots paraissait parfois parler passait perdre poche presque programme quitta rajah rencontre reprendre retenir roues sais samedi savez signalement suivi surtout tandis tempête trente échapper énorme états américains aspect atteindre attendant autrefois belle certainement chances chef coquin crois derniers disant divers embarcation entrait extrêmement ferait feu frais grands habitude hors indienne intérieur lac laisser lorsque lèvres malgré messieurs obstacles paroles personnage pourrait prévenir pût railway rapide rendit revint récit seconde sifflet situation sol soldats suite union vit voyait vraiment équipage île affaires allez capitale ceci chance colère comprendre contraire conversation courait cours dehors devaient directeur déjeuner endroit extrême faisant figure horloge immédiatement journaux leva lutte maisons mal mettait novembre opium ouest patron portait précisément puisque reconnaissance rendre retour salle sang soin tenir troupe trouver trouvé unis venir victime vivement voulu émotion aperçut arriva batulcar bonne brindisi brise bruit bureau bureaux cartes charbon chargé connaissait dernière descendre dieu digne doit dollars donnait dès décidément employé empêcher etc faute fond force fumée gange garde greffier haute heureusement histoire horizon impassible impatience influence inutile japonais jouer laissait manquait manquer marché minuit mis obadiah observer offrit parce parut passager pauvre pillaji poste premiers première prenait prenant projet quelquefois rapidité regardant religion reste riche rive répétait succès suivit surpris tel temple ton tracé tranquillement veille vieux épaules évident aden admirable animal apparut apprit arrêtait atteint auraient beau beaucoup bundelkund but bête cause certaine cher cheveux chinois compromettre confortable considérable convenu cou courant croyait curieux derrière dirigea disposition donna donné décidé excentrique extrémité flanagan forêt gardes gauche grandes haut indigènes indous libre manière mauvaise mes mudge métropolitaine nombreux nécessaire océan ouvrit parfaitement plaine plupart poing premières prudent quinze quittant rails rester rivière royaume saurait sauver scène sentait serviteur sinon smyth surface telle tient toile traverser uni uns venez acheter affluents allant approcha arbres aura bande base brûler bénarès ceinture celles chacun chapeau chicago circonstance circonstances coin commerce contrée craindre dents devint donner dos dut désappointement désert dû embarquer enchanté entendit entendu espérer européenne faisaient faites femmes feux foi font frères gouverneur gros hauteur hélice incident ivresse japonaise kiouni manquaient manqué meeting mercredi mission mois monta montrait mormon noir occasion occupait pacific palanquin parlait partenaires passant pensa platte plein policeman portes pouvoir pressé prison promenait présence péninsule qualité rade retrouver ruiné réglementaire sachant sacrifice samuel sauta sauvages seize seule singulièrement société souliers sullivan séparent sérieux sûr sûreté tam tenter thomas vais veuve visa volontiers accompli adversaires agir agissait ailes alla amené ami amis animaux apparence arbre arracher arrêt audacieux autrement beaux bec besoin bout branches bûcher certaines certes charmante chinoise commença`,`-2897,1002,275,18,176,372,136,21,127,84,1,26,17,52,3,,5,15,29,44,16,27,16,30,3,12,12,13,18,7,1,8,24,,14,1,8,7,14,5,15,3,20,6,16,4,4,8,7,6,13,5,1,8,4,2,3,2,,8,2,1,2,,1,1,1,,1,,1,,3,3,3,,,1,,1,,1,3,5,1,2,,1,,2,1,1,,1,,1,1,1,,3,,1,,,,1,1,,,2,,,1,1,,,1,,1,1,,1,,1,1,1,1,,,,,1,,1,,1,,,2,,,,1,,1,,1,,1,,,,1,,,,,1,,1,,1,,,1,,2,,,,,2,,,,1,,,,1,,1,,,,,,,,,,,,1,,,,,,1,1,,1,,,,,1,,,,,,1,,,,,,,,1,,1,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
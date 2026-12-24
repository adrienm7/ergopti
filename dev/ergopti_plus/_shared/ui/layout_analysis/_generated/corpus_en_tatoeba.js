function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`en_tatoeba`]={"chars":layoutAnalysisCorpusTable([`0123456789 etoainsrhldu.mycwgfpbkvIT',W?YHAMxSDjBEPCNLqO!FzJ-G"RKV;U:$%QZX()é—–’“”€#&/çï`],`-394,168,135,20,33,-54,48,3,-6,-27,-210367,90279,34817,1487,9951,13957,972,259,4473,1197,12913,6970,1160,5125,2196,252,1001,3036,878,801,2183,2113,4092,172,959,1559,1948,543,1523,191,1361,398,22,71,157,186,131,109,20,,68,149,23,11,133,50,4,20,26,36,84,12,67,45,22,82,37,2,59,20,10,2,3,7,2,,1,1,1,,,,,1,,,,`),"bigrams":layoutAnalysisCorpusTable([`1111111111222222223333333344444444455555555666666667777777788888888889999999999e htst iodn e  ro ryat o i ah noea vsa emt eiyel lsTla hgufnntoe,Inoa ubw  hrhlcecnooircudkmewfe suoalcdtmlsraupwaalitgrs aksdmiriouwsygwbnt iplniaw'rirgpYnaIedtp'nmopisnficWtoopeebsadfWrbtvnfhaoiaucfmb  ukmgctoigfstemrIeeneepruggbecrrybadsuopldeoonmcTfkuwyDcleuhgtknf rrpIdMeubqceisH.oHyast'oklm aloA uvdfsrg' tllhEPodehmNihswtjnmx npuyd iwjgnoHrspuuslcIstLwyrrEn CgJy sza'SCvfdrrdilpcgBS Mbnn''dApFxOLlMkM x  M AB WO lxh ANuIbeWBdBPedl 0SDegjg 0x oSCAyrAirnpkxGTkaTc ak pmLTu;lBoHyePNiw FrtexFbGJRbswlWmhoM o"rAhydDGS?SRAEUksySbPlz bHKPe!JSo'k KgituvTVYchLSSuwyBT BEsyD.uznnpDajMhtyyl'-EehozKw a0FGLVtx.Fa-t dnsgigmmryNPhsyd,ADchi AOTajkmz COPRfr:dlnotRRfh?Fdlryz5AAdfns-EKe--0BCKWnuxEFcu    ---MeioJTdgmnnsw "-3AJaah"-aklpsw",OQSYbfhnu "--.11GIchitw%-EViklpstw "9GOZekkklot $---5:IOSVcdfgny"-MNVddhmnwyy!-26AAACCCEOOdgiknuwxyy  -.157OSVbggkkpsyy"378:?CIPSUYbdux ""$%'-AAACDDIObfinrtxxyzz "$1246789JOUabeehkkmmpstw!""""$--.00002FIIILMOOSTUUUUVbcikkkklopuwxz !""""""""--.000445789AABCDDEFIKKKNOOPSSSTXaabbbfgghiiloopuuwxyy    """"""$'''())---.....0022356668:ACEEEHIIIKKLLMOOOOPPPQRTTTTTUUVaaddfggikmmmmnpprstuuvvwxxyz–—’ """""""""""#$&''''''''(((),,,--------------......../000001111223444555566778899:?AAAAAAAABBCCDDDDDDEEEEEGGGGGHHHHIIIKKKKLLLMMMNNNNNNNNOOOOOOOOOOPPRRRRRRSSSSSSSSSTTUUUUVWXXXXYYYYYZZaabbcccddefffghhhhiiklmnnppppqrrrrstttuvwwwxyzzçééééï—““”€€`,`0123456789012567890134567901345678902345678012345670123567801234567890123456789 te  hanu  wrsie h  noonbsmtacgrnrfetsddeeyatosepleh  li   deim.  tflgrearnoo iatoootlihseeaeiole.twyaeoa dhadleevioc.eyoIc iiomsolnos.o o.rudly'ekhttr.haocmtc.trssisovuiigthspk vmuabaeedluiyrtpdfgckayakvpiu.i'vkafpyppr'fxawypngiry,lukerurcdii.sicbk.rot.ensout?m.llnnujlmufyaoiiucga,o ye,wk,lessmTfua EaaulmgumM?kfynl.n'rbobul.wu,spqlt'i,Jpsosugacn.b.?p nwcert,pv?Bana?Sye.dooo.d?vlz,hy,ehAr fvrvvlsrtuowoyiCcHNyYnoFinLva,1seysshoi?rakgmP tibge?K0iW,uhrbft 'jy, ee?xa.GzoD,,iV? ?u?i'!eaxl"iwmqeojouob!,ra??xeRh bmnamaie cefanafmp.uca2tuyr- oi' lUey.!fyu eslaam,dwyrOau'pr"ki!m?ehausbcunctxubzya?5?.aru.n..e,s-3--rtu!'nhliodd!'0bunqi$phijiffzVlfia,- f'hjfui?m"uwb!-o ci!yrqodo;bm,luirqohilqj'-7z futz,-ewj'lpxby4Tr dieowWl'!-mgtI"puwu?-!b!6.dpm .a.,-?;k wmiqu!!;p'ZH.ukej-kmg!d81ahi.0ms.??bs-z;Sgsuech'!;!fr"c  koueirlcrtby'wzf?hn9Qn,,% Kla,dmptk"dgA.. 3!DDhkraw;xuXBY5..eIgv..SIlm!j:;g-y" l(?3s. .:. rwS-v":fgw-tf:"p!,CNn2vyS%-:s,OTclyctxq..Fhp,'Dh;bhr";-vmo..?DLefgmpwOkC'6t,.,,,:.y.F s I, .uEbv  Tn--!"cdnc:;;'-;"qw"u-,)z–—“€GMOabi4efgT,.18A'0?AD18:n,:%,:t1hAPgsy?Nr?n.C.?deg'.T'h EHsyAso;a:pw"f!d:;ch’bc:éz;h u;fqSu  t0FJKPVdlorsy37D9?DOSWap-Wf '47-23479CELMPWjq13MVYde”C!234C-:?t%K%-:t-?At-t%t%:%,4'5?DMNRax ,Oz?ALNPy.STXf -Ohl AImSVu,Rhl#EtEPY .ADGOYy ".DMNPmoy3I &AESy"-ACORSvyALNeltII,?IY .2NZ uqï"h'-b"));géwcghpB”":w"ç";gn "jé—-/:jqsbcug:hwo ,.evjGf 13`],`-71,57,7,3,-3,-6,6,4,-10,-29,,38,2,-6,6,-3,3,,-22,22,-2,2,,-4,5,-2,-9,10,1,,-3,3,,,,-28,27,,,,1,,-1,-8,8,1,,,-3,2,1,-5,3,2,,-1,1,,,-4,,4,,,-2,,1,-2,1,-3,2,2,-2,3,-5,3,-1,-5,-4,-44719,14469,5625,1873,1406,638,808,3407,819,502,873,202,41,254,631,386,317,383,536,260,134,170,71,547,139,121,36,310,91,438,435,409,90,185,156,15,163,50,209,148,51,65,2,125,23,139,310,84,159,3,51,31,95,7,144,194,102,12,14,409,119,35,76,32,3,59,19,96,37,8,38,76,12,128,19,120,22,109,159,32,56,9,47,93,35,1,2,78,6,15,11,16,16,55,36,53,21,14,65,14,140,13,4,21,50,14,55,14,31,100,1,11,,35,53,11,13,42,150,43,25,91,12,38,13,8,29,1,7,18,19,4,147,1,19,3,18,2,1,2,8,55,1,24,31,4,33,40,5,35,15,5,4,8,8,8,39,7,11,51,13,7,13,6,2,37,18,27,14,9,3,,36,2,14,7,25,13,2,82,1,8,14,,26,5,34,28,,2,5,12,32,13,12,7,1,26,19,2,54,6,8,,24,17,20,3,13,12,17,13,13,2,1,6,8,,8,17,4,6,6,9,1,20,18,10,8,25,3,11,1,24,3,26,5,3,3,,3,7,3,5,32,6,1,15,3,7,26,2,1,14,3,7,3,4,2,19,7,1,10,5,4,5,6,1,5,2,5,16,8,11,7,2,1,8,6,1,1,,1,6,4,5,10,27,4,2,8,10,2,1,7,1,1,5,3,13,3,7,3,4,3,3,2,1,6,2,2,,2,2,1,1,3,1,4,6,2,2,4,1,2,,3,1,6,6,1,7,8,1,1,,,3,1,,8,1,9,2,3,6,6,3,1,1,1,6,13,1,2,1,4,2,4,,1,3,10,2,10,,4,8,,5,3,,2,2,,4,1,2,3,,,2,1,2,,1,,6,,3,,1,1,,3,1,1,8,7,2,,1,2,1,2,3,2,4,,2,2,,1,1,,1,,4,1,,1,3,2,1,2,2,1,,1,1,1,,1,,2,2,,3,,2,2,,2,,1,2,,,1,1,2,1,1,1,2,1,,2,2,,2,2,1,,1,1,2,1,2,1,,2,,1,2,2,,1,3,2,,2,,1,1,1,,3,1,,1,1,1,,1,,2,,,,,,1,4,,1,,3,1,,1,,1,,,1,1,,,1,,1,1,,1,,,,1,,2,,,1,,1,,2,,1,,1,1,1,,1,,,,,,,1,,1,,,1,,,,,,1,,1,,,,,1,1,,,3,,,1,,,1,,,1,,1,1,1,,,,,1,1,,1,,1,,,1,,,,1,,1,1,,1,,,,1,,1,,,,,1,,,,,1,1,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,1,1,,,1,,,,,,,1,,,,,,,1,,,,1,,,,,,,,,,1,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`111111111111111111111111111111111112222222333333344444444555666667778888888888899999999999999999999999999h t t yiie oTnre ae    alio ehvhet  sn oe  nfm o eda s  oae vsee  wleae eutu atoeo  it et ahi  sne'k tn eeiouY thto'iherrnotlaw ota   el  onea ycicc foba rhI t els egadnnssWe  ss awet eo g mce e ea  oi retrt me t o  nuiedsuobtpnaI swdydo eottw ko  enoesrhilptd e stdorsifn db imtatari euephuctawdts aagishihn oayoyomisety rodohcorh erhyaud gWiheo etlsoow ,dwbtsmnsu rmIrspunnenud elwoar dtoashsdeg t pse crra abIta  cooaeiiporuamssnotcrauossfdy,ns al Idr eo lrrcnsgtuoysloodwltas  n Tiktnyh smmdyylngiiniousttvlamHyr p'oiourilonuinutamrrTcgnrsgcnwt alIcrtdmlsphueninrdalfbef etndiaano,aa aineep'Idiehrarfasytwlobglefosbhpr,epinoIhalEcoloacaepeumpbtawtPlr ,aatgegWndtoimucnss dossntleggpy dfhkosahrttuHinsy,lrsont alshnoiadefcnclorstdii nriosokyraat    gllo hm aglwIdemkn eirbt stilrle acvanbcloktvw trefhrabgmDoemrlmrcdwyeoseoodgglrwsahludlmr,irianotadfmraho nv,hpesD Iijreouceoorbiou,fmyaaheuy  Miftw eleioqsIet cfhntr lelnbottEdegrtafr afhnprycfll  omtulwkrvw  answabhiignahokmbceorsirnaloruehtaeiakns agLegs Iloh  io diIcnn'adelopWilsgnrueottyosefad hsd dlrcflrstenoalltgxfnorsdd ,Ciu emtwcgmnprruwembmamoacovafbw'h'aegilshhimaaabengkwilrssuamopthraberccmrJein moubwgllumweruwchh aeeiimfhnntdgIcdnrsekorydptaacllrvflrO llmuafflnItgopbdfmasy ahnpserreghfnIcccegklpy cefino eqelort MdeoaanruadentdkluyHMcimmsaahibbdfipuuiirtuaaaeoWaaehlrrIaeoSefmowNacrucllotaissMfwaosuvbefhnorru IfgmppsstSefhnudoAeehuIlnoprrttcorrtuw eeoppcdefsuefgggiopv ippscmpwybefllswceyafpsABimruwennrssugiku fiiklosu deeghsaemor aabelmsIabenprrbhnorabnnefhimu.ginoswwkrruvehrryyety ,Iaadgiloorejbknx bgnoosu ajnrwABaalrruAhmrrtegorrmprrsucjoNWceinnyWbbcnptuuabrstfiiilnpTcccdeimmssuuyabccgiouverkkmsu defoubmosubdelllqsueklufflmotx  Nboorsweeehiiklossuv Cdeilmnopruvacdeeooprrs  aehpruTWgiopru abceepprsLegklllmowww   abceemnprtuFIcfnssssuwMacfls,Tbbcdeghinorrt,Ddefhioscddeelnnwbehsaeffgiknruz Ceinnps Ibcglnpswww Wefgrsw  Taaehllloswaabefsstuuu Yfiiit aadddeeimnrv0adeelmos ,adfiiklnoruaeghhiklorraefklmneeeilmnadgklucemmmnnotuy acffiooprrrsswBFaefhiillnorstux cmnnoopppsBceghinppprty Adeeghmorrsstvaaaemoooprrsaeeeehinnopstw ,OPelorr,.IMcefgimnnppyffhloprsuvTaaabcefhilmmnoprrsuux  KNbeeegllnoopr bcdhllmmnrttttttu,ABGIOdhnoooorsuwy BHMNdeehsuyAWdinruvwz MddefhiinorrvAHbdeeeeggiilmnoooppryATafrttttu Tadddefilnnoprrsttvceffggikmorrrstuuuw  BEPaefiiiimmoooprsuuuFLadeeelnpruuuabbehhhiknoooprrrsuuww  aaaaciilloprrrsuu dfkkmnnorrstuvx .ITaaacddeilllnoorsuuv JabbceeeeegiiiiikloprISabdefgilmnnooouuy   .ccdeeghikllmnnooopsstuuxdeefhiiilllorrttuuuvv  .0AEGHJaccefiiilnnoooppstu  AAaaaaachikknnnostuux'GeehiikkmnnnoprrrstyLSaaacccddgimnoorrssss  SYaaeeeghikmmmnoorsssuw ,HSTaafiiijkklmnrrsstuuuux AKWaacccdeefgiiikllnorrsstvwwy INSTaaceeghhiilmnnnoopprrrsstuuwyz   BSaabcdeeeeikknnnoprrsttuxyz  AAFMSaaadeeeflmnnopuux   PSTUaaabbcddddggillmosstu ADHSSScddefgimnnnooorrrtz CHLaaaaaeehilmnooprrsstuw   FGPaaabcddeffghiiilnnooppprrtuwy ,,0?GHPSSacdddefghhiiilllnnnnnooopsssstvz  ,CFINaccddgggghhiinnnnopprrtuuwyyy ,AACRaabbbdeeeefffghjnnooopprrswwwyy   Jaaabccddeffghjlllllnnnoooprrssttuuy0AAMadeeeghiiijklllnnoorrrrssssuvxyz  ,CHIaabcdeeeeegghhillmmnnooopprrssttttuuuvx    MMPabbccegghiiijkllmmnnnnoorrrsttvx     "BOOOWaaaaabceeeefgghiijkllmnoooprrrsuuuuuuwxy,0ABLMPRRWaaabccdddeggghhiikklllmnnnnooooopprrrsssstuuvwwwwxx   ..DGHMMPSWaabbccdeeeeeeghhhhiiijklmmmmoppsstuu  ?MOPaaccdefgillmmnnnnnoooooprrrsttuuuvwwxy   ,1;AADEGHNPPSTWaaaccccdddeeeeeeefgghmnnooprrsttttuuvy       ...DDEFGHJJKMMTWabbccdeffgggghhhhhiiilmmnnnnnnnoooooossssttuuuwwyyy    00BBDEFFGKTaaaaabbcceeeeeeeggggghiiiilllmnnnnoooooooprssstuwwwwxyy     ',...0ADHILSaaaaaaabbbccdeeeeeggiiiiijklllnnnnooorstttuuuuwxxy    .ABCLLMMPPTYaaaabbcccddddeeeeeeefgghhhiijjkkllmmmmnnoprrrrrrrrrrssttttuuuuuwy   ,,--2ACDINSTTYabbccddeeeefhhhiiiikkkkklllllmnnnnooooooooppppprrrrrrsssssttttuuyz   !"...AAABBCHIIKRSSSTWaaaabbcccdddddddeeeeeeefhiiiinnnooooooorrrrrrsssstttuuvwxyyyz        "'1BDFHIJMOSSSSTTWabcccccccddeeeeeffgiiiikllllmmmnnnooooorrrrsssstttttuuuwwxyyyy     !",.35ABCDDEEHHLMNWWYaaaaaaaabbbcdddeeeeeeefffffgggghiiiiiiiijlllllllmmmmnnnnoooooooppprrrrrsssttuuuvwwwxxyyz     '---.:;ABBBCCDEFHIJMRSSSTTUZaaabbbbcccddddddeeeeeeggghiiiiiikkkklllllmmmnnnnooooooopppprrrssssstttuuuuuuuvwwwwxyyzz     ""--0;?ABCDFHJJLNNRSTWaaaaaaabbcccccdddeeeeeeeeefffgghhiiiikkllllllmmmmmnnnnnnoooorrrrrrrssssttttttuuuuvxxxyyyzz           ,,;ABCCGHMORRRSSVWYaaaaaabcddddeeeeeffghhhhiiiiiiiiikkkllllmmmmmmnnnnnnnooopqrrrrrrssssssttttuuuuvwxyyyy                   -.1;;?AAAAABBCCCDFHHHLMQRRTVaaaaaaaaaabbbbccccccdddddddeeeeeeeefffggggghhhhhiiijkkllllllnnnooooooooppprrrrrrrsssssssssttttttttttuuuuuuuuuvxxxxyyyyz           ""'',,.3:;ABBDDEEFFFHIKLLLLLMMMMMMNPRSSVVaaaaaaaaabbbbbcccccdddddddddeeeeeeeeefffffggggghiiiiiiikkllllmmmnnnnnnnnnnnoooooopppppppprrrrrrrrrrssssssssstttttttttttuuuuuuuuvwwwwwwwxxxyyz                   !$%,,,,,,--------....0115AAABBBCDEFFGHHIIKLLLLLLLMMMMNOOPPQRSSSSSSTUVWaaaaaaaaaabbbbbbbbccddddeeeeeeeeffffffggggggggghhhhhhhhiiiiiiijkkkkkklllllllmmmmmmmnnnnnnnnnnooooooppprrrrrrrrrrrssssssssttttuuuuuuuuuuvwwwwwwwwwxxxxxyyyyyyyyzz                     !"',----------.0001145;;AABBCDDDDDEEEFFFGGGHHHHIJJKKLMOOPPPPPPRSSSSSSTTTUVWYaaaaaaabbbbbbccccccccdddddddeeeeeeeeeeeeeffffgggghhhhhhiiiiiiiiiiijjjjkkkkkkkkkkkkllllllllllllllmmmmmmnnnnnnnooooooooooooopppppppprrrrrrrrrrsssssssstttttttttuuuuvvwwxxxxxxyyyyyyyyyyzz                            !!""""""',,,,-------------.1256;;??AAAAAAAABBBBBBBCCCDDDDDDEFGGHIIIIIJJJJJKKLLLMMMMMMNNNOOOPPPRRRRSSSSSSSTTTTUUUUVVVVWWaaaaaaaaaaaaaaaabbbbbbbbcccccccccdddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeefffffffggggghhhhhhhhhiiiiiiiiijjkkkkkkkkkkkkkkkkllllllllllllmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnooooooooooooooooppppprrrrrrrrrrrrrssssssssssstttttttttttttttuuuuuuuuvwwwwxxxxxyyyyyyyyyyyyzzz                              !!!""""$$''''''',,,,----------....00000001112222333556889::;;??AAAAAAABBBBBBCCCCCCCDDDDDDDDDEEEFFFFGGHHIIJKKKKKLLLMMMMMMMNNNNNNNOOOOOOPPPPRRRRRRRRRSSSSSSSSTTTTTTTTUUUUVVVVWWXaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbccccccccccdddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeefffffffggggggggghhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiijjkkkkkkklllllllllllllllllllllllllmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuvwwwwwwxxxxxxxyyyyyyyyyyyyyzzz                                                         !!!!!!"""""""""""""""""""$$$$%''''),,-------------------......000000000111111111222222233333334445555566777778888999:::::;;;;????AAAAAAAAAAAAAAAABBBBBBBBCCCCCCCCCDDDDDDDDDEEEEEEFFFFFFFFFGGGGGGHHHHHIIIIIIIJKKKKKLLLLLLLLLLMMMMMMNNNNNNNNOOOOOOOOOOOOOPPPPPPQRRRRRRSSSSSSSSSSSSSTTTTTTTTUUUUUVVVVVWWYYaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbcccccccccccccccccddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffffgggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiijkkkkkkkkkkkkkkkkkkkkkkkklllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooopppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvwwwwwwwwwwwwwwwwxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzz’                                                                                                                                             !!!!!"""""""""""""""""""""""""""""""""""""""""""""""""""""""""#$$$$$$$$$%%%%%&''''''''''''''''''''''''''''(((((),,,,,,------------------------------------------------------------------................../00000000000000000000000011111111111111111111111222222222222222222223333333333334444444444444455555555555555555555555555666666666666666666666667777777777777777777888888888888888999999999999999::::::::::::::;;;;;???????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEFFFFFFFFFFFFFFFFFFGGGGGGGGGGGGGGHHHHHHHHHHHHHHHHHIIIIIIIIIIIIIIIIIJJJJJJJKKKKKKKKKKKKKKLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPPPPPPPPQRRRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTUUUUUUUUUUUUUVVVVVVVVVVVVVVVVVVWWWWWWWWWWXXXYYYYYYYYYYYYZZZaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccccccddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffffffffffffggggggggggggggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjjjkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooopppppppppppppppppppppppppppppppppppppppqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssstttttttttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvvwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzzzzçéééï––———““”€€`,`000111222334456666778888889999999990000255001446601134578028001360780113566788801122334555566788888999999ethtoyonsdauhge itrhoibslnfw eea  wc  an chdoefrdr nm onuv set nimad nnw rethr m tIglhlshslaorae' tew ow  tulos ih sti y tu eyimniidhlaysaw  ka avohb medaeoto pve stht ce  ertft nti  parb fae trmsnfp gt reeslysl'sodmgsk  hsultl s b o   nr t  ecintalyva aasiliad,m e  o mropoyune nissnesn rigo ra osbmren ada gnr o  odtne p rolto  esdee lc u hs e saa  uwhe  eoroi tsb u  eept t  eceaoubide  ph e yok aehceeione ufugrgairnwctade  e  e yhecr  o e  g,fyos   gnsya dk tee k pinsih  sevutrhenod aataos, eootminf t,ueot o aorl s   neoe tsnlye sohret  hgnhp ltaea aeueo a t   titee ca kir r m bcicfte om'yetiic i e iaieuhoeu ieea  oon p o lnhp  raispareroedi l og   aen hde  l ret  anros,  l lesbi oent ey tdec e  aaak aqrycyeur ,xitdaaoiueoceEestsi  ismnhajoraoawfaialoih  tustplciors rn o rvctegeroll siharkli r eoaoyfa  enare rus  wri  i sui leeir fosnioyn f enootli eunhoi'nuoco tnnr,ec    eeiitlsthkale aoleamcui mcwl   itoila en avep  rrfgI f s e ceotbkrehl a ieenongoeweerr  ro e almleifnet lo c or m  teftie' en ebeJsbkconnknsdpiairahtieiadtic o r t tov i jif urst wespk ,r,poanrn oa agitimaerepgi esorbeofpmkarerarorovrtel i  vsnsvot sesll hpedadeieamer ehooaic a kte  klep cenaiorslcwcdetaeie r r dkofemeosetlniiwue dauT eotd o d ietoa aala cuoy uadtxlo n ekldeela itp atldru  rmosyevf usorririaaedl aruoiomnrosaruac crtzianpiyxnhdsm,pul'dgboxe aaolonmiovpllliwaa r l ier uoratdY aaoipmtihmercl rlef 'senwtlleoivdsoargdemooeaslonma aran iesaeey  i inr oi c  n posipeim aegtekr n nM mt e,ytngama essemtcwyuml h mondhekaic mleagreieme  s lanr 't itieeesrieF 'fsvuntdmogee, agu u npyotoeo tolrferbraaceesnapyeivat touehiyf veoiori w'i a wiecnroc,ortuend ,akrtbyael nraafp epapellelcr ls ilrdeuuucs a ios totTeoitu iieln ee ed ssaToenee staypiceeerstuei MNgpusilhisrnpo l uu e icuolusaiyao  hBoplltamitpyotr oaaaalu  idi mc hloeoyoeajwdya iio otucaorlqdfo jn emt iag uedeaocrktlke lco eau,eoLerr icsisastsiaouiu bmanf kimnseoilmstvbmdii rl yoi0bucfesreI voifmolg orbd  etniwuulpfieavklpmryccy ya o. ae'iw.m'Prk unnplauy.i uoys  rsadalkcarpMeecddyopuprlbgtgk eouueCmoctraeoaolouogttponruymm xhrstetgok co A naginat   orrlosp oar eltkpewadaofluaoli eo ssneuvpaicHWyas'asuaudgit.Sacoiks pki aemost nei ne tbdpron isariaoihtuisofiefdoeo eMoampledeig mi eo  dmn llsipealuotne Vf a attl1eiervd os iclaea eoo il ac mwaasei,ir Joyuulwleerv uuwyilabccrosodetiiud'nnslol  tdeecks  knknpelBeddsvicekyd imtl'geea ei scluchfycE  opptk.eelattcbbo'adasuseee'ipxynnnpsxyopid tllufuhb beibfgbssHKt otagraag iob mmpryouontpyosurbss cetgiiwprsaeGu 0 aeeokehguglttdehsyooiemCo ngnppyo o    ygahkrecefsbgmelm ft'iafsuyuim guahtduot a o n hstBSuedzgpxhup  opybicmuyreH utudzrdlro ytotiymsymmppceneecrisuu deuassedutc ahtya o.U oeV sy neeemsti iowxaidgvitsdieci1BDeh,liii  npaenelo  ktaahtt eNj  iep  v  iyty ekb iia2Caeirnhmm b   donuzpuib aedD oacote rpehr  go gp arseKhaudditugvid ' ltssshu siARWioa diyk uliioobdpu d naot fhp wN    eeecurydovbai nbrr al.aaguarz eorsbiySe0hr et nae egyaqcpafsureu ehaed  sS   hodn ior 'kn  a lufkagieusu ilsosGJTaprrshtiut,etiolnppu joakmosusy snn   bal cuw.d nsuiaiteogj  no efu eimaMi hanlx u'   wyoulou'l ucn myhoatil  ahlmsicILSerrrkesorlaryopro.eoab  eyfmfoudauaiHKLWe efhnogiknpokachmfnu mnufeuegklos gmabcmrrtete  leeuleoejrwuah air alitcl  amua hno  ers hcgleiqteppo  eneiTiy  rroiorpaguot i ';krvw  ensalsosa amyk hhsucsSi"ina k ia  ifdoepdoqstclnttt kpw'h ste aplFPR 0  irxoaiaehrrccy ekqdns dfnswx aoibes munpa moy jos5KLPjoo  .ioieoaauiitiazoraoy tyehiiimtuy,otubf alossv agmpsinuyaobepns  w-BGJ ,aeadruraebdgkwbi o demrsy'ehnyeceor.bkpesty  'cddehcmnp ganny opAAKTds     luutot dgmnst eu ks grtysuakptxaiaaksuxydfros ooaadgoii BJMl nuoiiaiireelswy u sufgio ddeeop egastapaiiydlimpuddli bbeimosvwhm  enemnrr.mDLu "tu0caa omhwo'bu e eadfm   oadns   isenotta afu .cnnrsu  emsadggho  bfsftuubg'aAGN W "m  peohenteiaauuibmtw u,itadelosy deglpr ucgsx gy aeloxx acrty  ky-;?esen aemo1DEISSTyTt0eaia iepiouueoos     aoo a!?fkz  nklnql efmbeo dkfmnrt  fl;aao !hisint'a abip1AIPZ    00pooaaaxeoaaaaao  bbgrrwssta   bnorswx eeiohiooofflmnnxzuefffopsainnaafi   npww it  eek konumnni dt e  z$3RWY irt.0 ferraoealenuouaeoVene cxbiio hi eiosy.dipsthilt ddgiz imo dopu blaaao cdhhks ittbft efgobuybllnstta adop;peeADVsu Ims0   euioaouaooahaaceptuyy o  coyadm  blpsttw  o s't cntiiacdfkm   fs  ;ekubbpy bcilmnahko  dhioeltyehht ?eiy"14ABFHMekz   dlaooosseeouu eumrtwxz    jw,agnyetuaeoo   denoos'aaesvy  .ips -gruuyxyy.u bhhpu   opwfmosaflpyaa afh"3ACEEMOOOPPRTVVpuzw,0   norssaahlleiiiiaaueoa cdfkmmrwyz,sttaaikoo   acfi  aefijn  e dggr   wwlmmeas cepstgsybbfhllvwaps  deelt .ceepttt  aaclloopceilmnoyze  ei  abo"155ACFWYap       03 nloeomnaaaatoaeiioaioouuaaapw e.bckmorsw bwyyakkkt  ;aijmnu --dghlrw aftu bhho  glopuyaadlor uu !?adeillopdggixz.eeiklss bdefmnowy   aadfhy  .aehnouuwbbggkorye aiknrrittama$112AACEEEFFGGIOQgo 1       bdgmoptt     ,5% IuaaeloxeeeooDsoaaeiiooaeooukuouuuaeootuen adggijllppw     isu k.elt-aabbcft   eos eiimnsty.aimnrtt  acdlvi aaakp eegluu  blsuy-:djnnorrz enppwiou ;bdkkmmtty   effks eos .abdelllri  eefilno    c  'acdpplz"""$12367ACIJORUYegoo  s bdfffhlnos    9s0   cnouuiiorualmaaraiiaioumeraoueckaeeoouocceehwahor oa    eyyamttuv aehhkoy  '-aww --:beklruwyzfftu aag  dnry   ggiinnopaaou   !agiiioos    fgillppuyy  iioo bddeps  abdfglnpsuyaafrstuu  acilpssu ":eeelp     'eei?gxyooos   itu    eelootaa"""$1112278CDFMOSSSUUWcdeoou ",HHSYn     abbcllmostuvyS0 00    dgklmsttaeioorueloSeeeiovaoui IclmaeeioaoaioaceiouaaocfhhioeeooaeiopqtVaeo.Fnn ,aiee   .ddklmnnoppwy '.eeeuu  Daehhku  --??abbehow     --?bddegijlnoprsuuwwx  affty  gho  !-fnnty abimopszae    -;beklnootwy addfilmmpps aaeeeenooyy '--cdefhikknosuuvwz  !-;bddeekkmnrr ehot-?cgglorttuuy !eehhioost     "abeiostuubdnrsstve  lteiity   ---aegloraez""""""".12679AAABCMOOPPSSTXhir   BHNp25     st    afhhoprssw   C %',0st 250157  3  5,1:       dkllpvaeiiouDFaeirriiiiorsuunnxIiloauou ,oaaeeueeiaeeeouuaeeiiiuKlrtvwaeooaeeeeiioueiikkluw-aaiioouSnnp   iei-      bcdghillnstwxyy  acnsttuyy ..ahkkkko     --.aaaaaddeefhoossuv  "------aafffgkmmnnnsstwy?ceorst  ;?hlnos     ;aailnossttttuy  'eegjklprrrtvxxei -afiou     "--;?bcddikkloortuyy  benoot  abdgggiiiikoopstuvwy     defgllnpqstuuwyyzaehswyy   -..aaaefgikkklmnoppsswyyy    "'aaeghkmopsstt     --??cceghhilopuyy abbbegglmmppprrrstttyye  almp   ,aio   '--aaagmrzaez"""""$'''''(1222233345667889ACCEIIIKLLOOOPPQRSTTUUagopz–—     !  .AABCDGIILSTYfgmw1133     ,     1Aabccgkopprssss   0AD    -.08:   ,13468,00067n    569,05   %,,0,01::  9t 08               bcghillrrstuvy.eiilloo.Daaeiilu SaeeeoruPdglvxOaeeillouaaaioueiiio.ITmnnseaaany.CaeiiooyyaeiioyaaeeeeeoKKbdeglprrwxx'aiior'aahiou.TaeeillnoootEiooooswAhnrs  aeiaiuu      "-.;bddddfffhhhiklmnnoopuwyyy   aabbdeeiissuyyy acehkkkkooostuuy    !-----:abeehnossstuy   '--bcgiiikkllrsttuuvwxxxy       ---.aaaeeiottttuuw     !-:?abeegghhhiiiiioouuuyy    --aaeiiiosuu !-addeehhijklmnnoprrrsstxye  ?aaeeeefhiiiprrsstuuuy      -?effllmmoppstyyy        -.:;aacehipt      ---aabbbdeeegggggiiijkkklmnnptttuuuw’  ---.aacdeefghhimmnoopprrsstttttuwwwwxyz !aabceehhityy  !-------:?bcdddilmmmpsttuwy    aabeghhiinoorrsssstttu    '----.aacefghhnoopstttuyyy   ;?bbcddeeghiillmnnoopprtttttuyaaeou  ;defkkklnnopss -fiiqty   !"").Saaaabclmnnnnrsssuuww eiizt""""""""""""""$'''''''''(((-011222333334444445555556677777888999AAAAABBBCDDDEEEGGHHIIIIKKKLLMMNNOOOOPRRSSSSTTUUUUUVVWXXXYaaaaaeeiiijloptv““€€    !          AAABCCDFHIJKLMMNOOPSSSSTTVWWaabbdeeefgiilmorswy3123445557     D         9DOSWaccdeeffggllmp-TTWf    '47             -2347889CELMOOOPWaacdddeeeeeefggjklllmnnnoopqrsssttww           13MVYdeC      %--.0011234666::Cs     -.00111244455678:t     %,,012558899::K   %,,013679     ,-00569:t      ,-0002334455678::?At         %%-00124567::t        %,0123556:t   %0002455789:   %,0001136799           114         !"'           ..5DMNRabcdfikkllmmnorrrsssuvxy ,.aaeeeiiilooooouuyAADDOaaiiooorrruuuuz ..ALNPaaaaeeeeeiooooorry   STXddfillmnnssxOOaaaeeeiilloouuuu -Oehiloooouuu AIaaaeeiimoouuyyDNNSTTVnnnnnnrrsuaeeeoou   ,.Raaaehiil#EaaeeeeiiooootuEPYaaaeeeeeeiiiioosuy .ADEEEGOYaeeeiiiooouy "DKMNPbhklmnorrssty   .3ITTaaeehhhiiiiloooouuuu &AESaaaaeeeeeiiiooouuuuy   "-.ACORSTaaaaaaiiiklnoooopptuuvy  .AHHLaaeiiooruuwyyNSSehhlnnnnpt       .IaaeiiiiooIaaeeiooor,IY .2NZaaeoouu eu     "'---aabbbccddeefffghhhhhiiikkkkklllmmmnnnnnnooppppqsssttuuwwxxxxxyyzï     ".aaadeehiiimsstty      '-.aaaabceeehhhhhiikostttuyy   !")------aabccdeeehiijjlnooooppsstuuwyy  !"")-----..?aaabddeegghiiiikkkkllmnnnnoooooopprrrstttwwwwwxxxyyyz       ---------;aaeeeeefgioossué      !"",---------..aaaaaaeeeeffhimmnnoossswyy       !!,------....?aaaabceeeeeefghiiiiinnnooprsstttttuuuuuuuuwyyy              -..?Baaabcefgiiijllnnoooprrrrttttuzzz”aaeeiiiioouuu       ",-----.?aaddeeehhikklmnoooossssttuuuuwyyyyyy      !!"',--------.:bbbccdddddeeeffffgiiilllmmmnnnoooopsstuuuvyyy        ---..??aabeiiilmnnoooppsssuuwyy    "'------..?aaaaabcccdddeeggikkkkkmnooooprrssttuvxyyyyzç     """',---------..??acdddegggghiikkllllmmnnnnnoooopppssssstttttuuvvwwyyz     !"----.;??aaegiiikmnoooosstttuuyyy      !"-------.?aaaaabbcddddeeeeeffggijkkkkkklmnnnnooooorrsstttttuvyyyé—           !''-.???bccehhhmnnooosssttuuuwyyyyyyéé   !!!"''--------./:abbccddeeeefghhhhiijmnnooorsssstwyyzz      """,.aabbbcceeeeeggggkklllmnnnnnnooppppqrsuxxyz  aaaaeeeeiooos      !,---?aaaaabcddefikmnnnnnooosssssu    ----.eeghioptuu       ""'')------.:cddeefgilmmmnoooprssssww    aaaeeehioouuwyyzzo ,ev    jGf 13`,`016019056135800136081345681234567890126008084050500506655091030640690450305307840207390045725101579013689 heo oug    e  ts  afne    aar tstioatn wae r o oet atnoreitr m tes bdtec r ieieo  olai iolvner th  hatodp lduhws t hnf t to  toeonioor et areltnem ut   sau uhreaiu teae os .rraweilysaseotin lesytyalshaayds a sesakeu.eenhotneeeiewanroai'aghmbrhn.ibl etbinhkanya ic bmmfeowe  pt.ytmt ex.deomhuftywr yedtdhdesoeg wdibr odnsostnd nyhnp.dah hysaatt hidktmsneaIm uamnwe rwshidn ehtssrlnnugonrncapeaes  ndcr tn.eucvlt reorrnkg eer ehsnlddd e.hegp y bte e.nccfoictesc  yi la oessedabls.ensianooedrgukn  cs o. nkfmr dnohtwfnrelwecwms.lsct testf.moew gial ouby'lnnntdcaotlmicbltteetarkp secyfpblkfe .dus m shlvtpntlmcnnss wplintynyapr.bldmpegiealrtreecnrioaeneeswawfglrewesdroeassierd'dni goeoio inhwdd.ml.nle henphttyedtus.h .' d pri.uynsrswadnrtystptne 'rmuvuisr.lpsfkiviacic oi kcyumyiiiowiicodayol.la.nope fciiwctyn oddms milla.evreevfhtt.scctatlyyebissr.ndeic. mwyssdtsi mlcsna d .tr f fliidadl.pihuirdeurpimvpkiosehremoIlyteycprcIres bly.ie'h htttrert leye. dtogseilesonaaslshlkleswco  ldfee'yipgoypik.rirru.rtsssatnlialliuea eo. afngmsysfanteertkmg.v.sccamcpoe gli huoli  f o eollo'uowpnntugeiae.l,nnm.ntegstamisslnce esegenygbswi kkid'g .  oeao vrydemcis,rr.kapnirissilam asomefgltrowtistna lvg.rafogi.lteipn.ciiodcan.c.lrorft.iounogvseldeilwiyitttimmsatapwimn.aidtiindetInaeuneIpiawk citngesimcvcbnnnlev sutvoilnslicmuacraedyiet,aai.hb  e dya mc hdi srimavepyoigeyrwonefedmprund.yolsmucoasfeslehaIllmucr ees dymlei.onlil,k.indr,or atcnol,oclct t owsutielcsdojIaflu l mobhuauec pyuhcaba'wv  hue .rf,ii,aie iyp,f.roroao,entik .im??.gvi.Id.u.l.oyssblsp'vs.rsdrovfyiafh.okich Emurltu?i wuyxvi bea.ieleiihgep tro?tev,pubbwon.unetultitsellvsuirc.vtuy  a.tp'ag nyatoeb,ipngglfomret.fedwotacvooryfrreapknbiesl.b.u hmtgo?vlmrsnb rfcaIahcVulgtglwtytpdap..ciil?bjreran peil.dyitkuiirqsyeennoe.dm,gtcoyrbhmas.oglyidsebvlrmwabnlkdsdoodoiaege.etoiabxndtnle?duplotuiorYejp?pwrvv smwi umkpihyeypoinecpa dmo''aeai.lnkookrugtslsi.t,okitenssrl.sayosaeaoTdkn.ct yrhe,eavtmo.etm srIdcruudtuedllsre.lpsi.aoiesor.r grs mclso, psacsen,viist, vytr?uge.nweguirgtlilollusprraiuaeeesmeocanheiruymwsrfocnlo?shmf?p .eqiioc?c,ii.fa.fml reaigucTksygaeltJncaksysiutardnnrflra.grfrd.,o.iirtceahonelp?imn,eli uguue.epr.mvcvegiueytvnevl,oeowloifevosnwraammutttmiugnrpdonti.i'gwerBioblxkEei?get,zuirackears eumMsao.0lseaa?nroTmeopqvj,ioMtentspudfwiba roboc rtaou.cmayn,aeaifjaeao.msiyovb,d.eauvvIu,.ptcyphIs..s,'yoiamnylyleisbls,ivgdtvlycMuisme,f iuYuk o,l fcs .erber rgtysuny?rtie,e?ypf opslieauylit.eIl,f.e tatoyyWflmrlgbuubarAes.c..gclyrirosiimouo?suzgiidyr?emH0fcrrhsiuuraooyr?na.twxp a'cdi,itupg cdLvwidyogrln hoib?yo1l?cd e,ipknokgdk,rislcebvfksMuuyitnsli ribt.Ero osciid..vefroroyudaoiI.sduf?e,,aolour elivo.peJgarr!?,,cyaEz,l?iuo nobe.olcUl,ov,pirSzo? lrlaaz?,sniln9eaco ,npvBSal lilevjc,?gus?rvnoalmrgeayaMCvo.?umejlesc0ohtnyiebsweajvr,ila.sdaJpc operi uaSusneivFtmMstjbae.aiwcsumargooiksNsa.?a?fq,dnoen uj,g.iJacfx,crledK?JngeyWudsehaJMyIt'ohc,.l?eoncn ucrvb?  n!rs,eumforar ac0rijvlii bE?a kunlkiae'lnT!qkdejqipggtam??icsyNv vEJuvyme?cydssugTcep ,ouans?ptnalt, thdkue,erCucno?uhdpsT?akEmrokcTum. aijkdtkpunl.eMqojEuisu,sotecreddy amsAGPh'vmedmsnjrtyN,aacymayJSmlii?vhnihg.seo.owu?si.lsau ym  Bkfm.'oypa ps.ieaaq"  ,lr.ifu.n,gloyaonT?lrawmba,,.eHioksy.vy,te Tpmnasaabrob.l.?qugwTzy ?ouenz bpjaabLPvbheyuo.feum?ettIns,d ugaAB.ellroas nw crEd spaeIv.o .mur,vIja.?demmellor scsq.sgiRMolsy!iy.u?mu?m,baF?lal?jpomrkoeureB ihriconctraaiqy'mmyu ehDarumahvlabi'lHbpme Bailviu?0oeeediFS.cctwdscdnc.mtelubg?1y miszkelss .lauoHiishooTlnfh raemp?bl?e,JTa ured0dfvuojataujuayikbtLnz,!d?sola.?l?t, ossgc',AEso,dtio.el1ev?sei.epsiey.uDMPatrnavrunnmxprt,do?,H.brs,ymia!emdpx?pcibiio ?Eetbd.a.coMaityCosrfscncida?,nbcnf euiurFdy,? ,Tlsu.ngtc r,'- yhlfmns1eirky.'oiy ANxi,sfbf peur" hp crniriroksymwfAg?ll?jMjib,!yFrve?x  ,ozPdusK r!kpo!pr,et.?lyozBSaufurbm  rrfiiIhL .dnresoysoncltpene,mksc v,.yoip?,Kofs,p-Bg,ggtG''Bkmfp.iKkyu-'AC?,t  ebgtwr.en8iasemiih.,idslvmxetomrnoncheprt hiCc  .eeASso?'uej'r.ahcq-,ay-h?LSae su,2 up'dpasgtleei1l.oeTsSN  ptwrytpnntspilsCPabs'ue u.g1HKtyuhai L,ddnof?rboy,o-o.zno,-i,s,.x e.paaFSquy'tnouJNhjnNsaecnhrag hos1Fa10ioecnai 0yraaetnssoatltsynr?rlaTleodeidtf",pzo'"!su'o,toiaosr ogpah1?bigMoecsuyCh?aokqgp.oollFpaupot-.oy,c!dgZd.ka hrsrreqti am.IWwltsomnns,niirr l,!camomhla ,lso2zrby!bc,GNgj?syt?qn c.uo?,eJTku,2W -la?imfPal fftbr,?HKowz,?sriaaibS ll.I50klouytaoAjtmalllt.ampydsasmlffl.afgBGoi",lrbvhsew'vdswu,h?ddsbyi?isAL e.tRs-yfihe,i oYyae b1KPwuooosuiau!. gCcroT ulmvucksiluraislea .hwTtirikknueonllrtddicclpuf ,nuwi!z .asvyzp.cLPRsaab5Wb-,le!15?JoiluEJPahvnuattqab?i?df?,t?icmahbaiADoby'r2"l!wh-npCD.daaiayoirp,?buaz!aycn2B aoS6 %iiaiu..ahswCDK.0snoyawmjnrtpsbnngvttdmzcmrctriwnm ou?r-!smla,e,!no?DF pmuaim"mtroeukrk ,,eqyswsKcor,?sa.n-'.oNmtD  ww!uao,l-gu ?am?wgiu?yCs-oi,,how$LO.coylc"O"fg''bflaewbsit,.yk.piiae?.imb 5,25ItedlxeiauIKuyaS0o1FGHLkeeoinoorEGORc0  vDslrsareaeokpSnkrufotsulrdvcitllennp,veecdinclm advhlfbdlprocfj-"?ohsfweuys!DFK'c Keaeemtom yvaiu!-brsr?wo.JgiraoA-leflxEq.y?dtu ni u?eia1 q?r!zvd2  wamlu'od3DHqeoalR'-ty nmltfgp?gjq?buri--clmplDNvghaotelHWY34 60: DfrnaSa-hsxYw?KoaaiooiafhJkst.t yantgxrrelzaeripimurank,umas.nntaeanancrslaotvuetuugommBGJMslokiefgivd--lgd?NWvt'ao$bo baimudlli!ssgApw.Aqrsa,fho.?.nbzsmirgiGjq  r.is'n!BJMTail!pft !;HS.kbiVo'buom"Rfvgoat:,cimjuuu,hmzGRoauoi!d G  hixuy67FPUdbwb luscyl?behmur"35H-ea?ri.wABn2 .3170 uulshcik.FrywpkmgW  eooeodENWqcuyoaooriesie.:o. goDYveisosltcrrerudniv.blmndistiny hlpmrwlamrykcxDdyligo.tf izpdgsudrxuoui,mxsSOctn lsat1FI !tnp!!qk?kowys !?vbkkno?!syab5Ubn "weyxave'-QVYfw" ';vyzu'fv?;;er?t.CWd?l?iFk adBk au.em?p,b,'m,riztBCSTu ooeia.uoa?P,lwuqb,sho'G'm-;fv. w',O lma!oreqann!!.oyaeDG t 'bo.i!a!;!uqp.dli thr,xhbcry-" '-!-pivnh-3GLV ?r!dv! isioul!nle-Mv om,eyg4GLfotk,eokab, Nefgmpw.7, .:gov.FclrhuTw--yvhHLMeaor00eilmp,,'OPv-raepreekiadt.f.s ,.ht ..s .kp mp. .0twdeACMdafpaoswbgoysIpltoyaprvvy?mstvaTfiutemdq erwilmeoeiemnulrkadglxm.yiheiyposcflnvgvggalriyobasbygnwyl.afohstedprHLSUVen.g? vbgj?y,,)tevyooi,lz?sO "fm'bht?$'2OQfg.,?bdk.h!qio;seigo37.cilpru!h?cy,?nu-;h"ylp! amxy.wDP  ?u.m!"CFLR wz.i'a,h'fhrdpSls!-saabi?uyry-ow?Rikum?r57CLS bt  uhfh am;dqya.mzFKscaglh35vut:;h .lpf"dr'gnaii3OVWYnl-?'yzkuul"vf?oodgroa?r3OUs",',?u  .!'-at?i.apye!;p'4RW.sho;rtt,d !'!;$589Who!"oufo!fqoxug'iIs?acuou',uarw-kmkcmp'?hJzm.aodsu stn$AOlgs.szoaoek?.DOabi4cefglTs.28n.35 :%: .0 y.Ag,?mu.Cegx'.'hq.sArenzyi  ACDGR Nt lruaoo'toioorrih , 0ifhrv RYaot inlelrnlaeoaoptowy0..ilnwm0- 3aim . , , ,-t ,damoy .. . cds.  %  .03oy.hs.."DSTYbfjlBHNO1isia!dewciahgeaCyntiuiu, emrnrusi mcpvlot iyeat?ubrxeysllmsrrl,!gkb"..mcvofbioouADkmblrwinoieto,tzeipstv ?sddadi dlfysignvasryitam Evcimaeacns.Ptbdrtue ,eaecdngnksgk2ADEKN b" .'hrw.il,.ik?nthw my !"-SMgu m.aumwas,?o!'gBclt!fmrw,kz,fiu'-347"Aopry go-weax!ct.d!8OX dhsc' jp,-gr:q-fst !-qum'23HORUmps .kx-;bs-ilo ma"CMOS p "yi!ary!'-bdglu-ycot?pDNWYhr.g-fjz,t?be scty'gioaiu'l;pau!-f:b;iosPk sw!'-;ia?kyaoughi sys"2EGNWk"!tw"d?if!atr-nw"13BCDOWr"  ?xh'ou? "4789Udotezaerh;pq"bfoy-hra'ryuo.gu!"; ,pht25lms" m ;'ru',et-:j?gac-;,l!;mnp;-;mpy'yM  woo'f lm;,i59"bcdefov "ur!bn,!'chh;gwah"-8Vz,?oki;nfui!beu";wy'cfk'4Yz.clrs.,h.;ia-tohkro'.ho!;r-Eq "dur'a;a.?vz!n-!wrybu'-;bfwmobd;wlGP spa .ws!wsactrtoblus.KVY  ?,.t?bnwroi  acei!co sirimepe CFGJKLMVdlorsy79DOSWdmpr-Wf1.-:69:,147913579:,.2358,5,257t%2:.01.5cdx ,yz.Py is-OAyDcruRhltyPY.uDbftI&AOlnywyNepstIoI?IY2'jkxybh.BzilynsuGf13FKNP!BEHIWbcgmp hnyhoiiifueeauOhna"hptrwieilraeodvxaonsoatetae45.,,0.4? cdmy–.BGabgjnot7olthmahemxaliuaiel1hueoa8VZ 10"BCOVbcefgjlpb504 080hnieNfsoegsaioraimnxyeaiuieuyeeiohuluuclnuwhr$17UVegips“  ...o.oBIPbov 34 !6 00.-.1604. (cfoy83Ct ?t: .t,-t t0hchist 07% .%t,t .03 dlt 04,..  ,abfms08%,.-%0h(Baotu09',s.%. . .,. 03 Dh(Bafilmpy .2.s.,. .%03h(Eadfiop 0.  . A 1hhkm '.s% ,. . 1atw 0 's ...  .CJLNORadghp055HScmpGMRS . 56ACJPajkqu D2 .DEaihog eubo askgmt.ottiiei  fgghvcdoe alnwcir R.? ivgvfosaeibelped C EAT citfgrtzgiopuy unWioCH,owfcblicopth.sbclsuvgvaulxbenrt7PeolainsvamnCNN tygmdmmorghdp. GA H fghinoaelcsahnryrbhn  Sgksarcte3 bcgsvwqzbgildxT3 bfu,?cltyaghzck tonY L.SX "Nsclxikn!mzrls.A,EE j!,iiiocg tos2aeM N Alpeg.oyloptuntuwbenawDM -dfnpbistxekodopblrtegpv.O??OM RLcfimprcgseio-alphi gzemasVs I#sxmeriludsiprE Sn-.tosuzpaGbgmruy SmxrackrlyTgvbnklowo VZl,KE cnt,mjrsur"-6Wz.aMflhr?dhbs-p?mayé!!'?ao.fq-;dty!":'-w-lmpzç?s!"ru "mé-j?fhm-?gpygrov-IJjq .pwzo":o .vaab!i-CGHIPu o,';hjer"cy;bfgr m;e?'/nn!oVXY  .cdhlswfzahua';iixzaea’!'-kah;u bnren4€" ? aegjy'.!-;zl):!bmn?.kmy!'kl!"!:bwz,.?fmt-m"j—:";n'-cdm?oy";ah"$6PVYq-adhiktuw ?b!gkpurhaadptc,.1BGLR? ," Pdmqrtuw". bdefk"'iyiun .a!?!u;ipa!n$34HOS—!""Ebclow,.D”  cfolh!fgpquioo',?ay!,u.kly'?"actu .cfhopue!-n2ADGHLMRTYgkmnv.e o'?pa-ka,'?gu!cwxcgx-'gkw"fmzr .u  hel,gmtclakv16ADHMN "adgmw"""-aoimweo,iuaeu,;gt'eloah.jnto!'-aru368DFH !..'dfgmnops" .aeey!":ac:;u!;ela,hjgmwaly'ou!?eil;a!?foo'pr$-56PXYzbpv.? !",?gamya,!i.ezky!hyfgo?a$-6Y?.COWafp"d"',?hïi ?ucdp:bnwx!;motas-efpaao:k-:gu :lpsio$047U ,.d"Oadefhprw.1 "v'!'cn!,-o 'ruw!bkp;n"bprw!,hv!-g'.mné'cgwyeqosbrdlz"$AEI" afos"  "mvva .keoe.gmx'h,csaf!-ci"$46Q? hlnptuw.!"ehqu.l ';cr)-:;k,.,.je";bdhyt?!fln',-?e .ln!fntz?yemsej(5679UXY–—“".?u. "'e sgbcf;u’'es-bhbw tyu!-?bgn ..X€!"?. rabdenuwy'C weuil?a-otueubhnp-”aiau!'fé";hksr"c e'BFHMT ,?"" ?"orou!"'-b,-imau?bc!';?moq s-;hyuh;  e,uiw .hm":itb,kmkABEFTW "lsu!,?pxzoanogigs'lmpru,?v!:mwynJTfgdfgm  neodti?ab'-.7PRW,. ..Lbenrw" a,ebwurs ,.nn-gsle"'aseoabfh?alacensemkto!?wyia  eimtyuhic00`],`-22,21,,-1,,-3,4,,,,,,,-1,1,,,,,,-1,1,,,-2,1,,,-1,2,-5,4,-1,-4,-4,-3,13,,,,-1,1,-1,,1,,,-1,1,-2,2,,,,,,,-9,9,,,,,,,-2,2,,-1,1,,,,-1,1,,,,,,,,,,,-1,1,-2,2,,,,,-2,2,-1,1,,-1,-2,3,,,-1,,-16895,902,2758,4171,965,1449,,15,116,650,95,11,188,1,295,51,330,20,69,18,70,5,386,93,39,70,35,47,104,34,207,119,74,76,30,20,13,14,11,135,32,10,29,16,6,7,16,62,7,9,10,34,169,72,59,7,9,13,20,25,65,4,9,39,19,5,4,6,2,13,13,10,32,27,31,57,19,11,23,15,8,9,6,13,1,16,7,20,,2,8,,5,3,4,26,4,1,15,34,27,,13,1,23,38,5,10,16,6,27,9,18,1,3,2,40,3,13,8,36,2,19,3,16,8,13,5,1,16,2,6,2,10,8,31,6,37,19,3,11,10,2,12,2,6,6,3,3,1,4,1,12,4,3,6,4,9,10,3,10,,5,2,10,9,6,4,17,3,3,7,3,6,9,23,2,2,4,3,3,1,,1,3,17,1,18,2,8,3,4,5,13,17,1,2,3,10,6,4,2,2,5,2,1,7,2,,5,10,1,2,7,7,10,,7,2,2,3,7,8,4,6,3,4,1,1,1,6,5,5,5,,2,7,15,5,,4,2,1,1,,6,2,3,2,,6,3,5,3,3,1,3,4,1,7,1,2,2,4,4,9,3,5,3,1,4,,2,1,1,3,1,,,3,1,14,2,1,4,3,2,2,1,1,,1,9,4,4,4,,2,1,1,,,3,2,1,2,1,1,1,3,1,,4,,3,1,3,1,1,7,1,6,2,1,2,1,1,1,3,1,6,2,1,,2,,1,2,8,1,5,2,,7,4,2,2,,,1,1,1,2,5,1,,4,4,2,,1,1,,1,,3,,4,1,1,1,2,,2,3,1,2,,1,4,1,2,2,1,3,,1,,,1,1,,4,,5,6,,2,,4,,,1,1,,,,1,4,,,3,,1,1,2,1,,1,1,2,,,2,1,,3,1,,,6,1,,3,1,,1,,1,,,2,1,1,1,3,1,1,,2,1,1,1,,2,2,,1,,2,,4,2,2,1,1,,1,2,1,1,2,3,1,,2,1,1,1,1,1,,1,,,,3,1,,1,1,1,1,,1,1,1,3,,2,,3,,1,1,,3,,,1,2,1,,3,,1,1,1,2,6,3,2,,1,2,,,3,,2,1,,2,1,,1,,1,,2,,,,1,1,,,2,1,,1,1,,1,,1,,1,,2,1,1,1,,3,,,4,3,,1,1,,,1,1,,2,1,,1,1,,,1,,,1,,,,1,1,,1,,1,,1,,,1,,1,1,1,3,1,,1,,2,,,1,,,,1,,,,1,,,1,,,1,,1,1,2,,,2,,1,,1,1,,2,,1,,1,,1,,1,1,,1,1,,,,,1,1,,2,,1,,1,1,,,1,,,,1,,1,1,,1,,1,1,,,,,1,1,,,,,1,2,,1,,,,1,,,,,2,,,,1,2,1,1,,,,1,,1,1,2,,,,1,2,2,,,,1,,1,,,1,,,1,,,1,1,,1,1,,1,1,,,,,,1,,1,1,,1,,1,,,1,,,,2,,1,,,,1,,2,,,1,,,1,1,1,,,,1,,2,,,,1,,,,4,,1,1,1,,,1,,,1,1,,1,,1,1,,,1,,,1,1,,,1,,,1,,1,,,,1,1,,,,1,,,1,1,,,1,1,,1,,1,,1,1,1,1,,,1,,,1,,,1,,1,1,,,1,,1,1,,1,,,,,1,,,,1,,,,1,,,1,,,1,,,,1,,,1,,,1,,1,1,,1,,,1,,,,,,1,1,,3,,,1,,,,1,,,,,,1,,,1,,,,,,,,1,,,,2,,,1,,,1,,1,,,,2,,,,,,1,,,,,1,,1,,,1,,1,,,,1,,1,,1,1,,,,,1,,,1,,,1,,,,1,,,1,,,,1,1,,,1,1,,,,1,,,1,,,,1,,,,,,,1,,,,1,,,,1,,,,,2,,1,,1,,1,,,1,2,,,,1,,,,,1,1,,,1,,,,1,,1,,,,,1,,1,,,,,1,1,,,,1,,,,,,,,,1,,1,,1,,,1,,,,1,,1,,1,,1,,,,,,,1,,,,1,,,,,,1,,,1,,,,,,1,,,,,1,,1,,,,1,,,,1,,,,1,,,,1,,1,,,,1,,1,,,,1,,,1,,,,,,,1,,,,,1,,1,,,,,,1,,,,,1,,,1,,,,,,,1,,,2,1,,,,,1,,,,,1,,1,,,1,,,,1,,,1,,,,,,1,,,1,,,1,,1,,,,,,,,,,1,,,,,,,1,,,1,,,,,1,,,,,1,,,,,1,,,,,1,,,,,1,,,,,,,1,,,,1,,,,,,,,1,,,,,1,1,,,,1,,,,,,,1,1,,,,1,,,,,,1,,,,,1,,,,,2,,,,1,,,1,,,,,1,,,,,,1,,,1,,,,,,,,,,1,,,,,,1,,1,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,1,1,,,,,,,,,1,,,,,1,,,,,1,,,,,,,1,,,1,,,,1,,,,,,,1,,,,,,,1,,,,1,,,,,,,,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,1,,,,,1,,,,1,,,,,,1,,,,,,,,1,,,,,1,,,,,,1,,,1,,,,,,,,,,,,1,,1,,,,1,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,1,,,,,1,,,1,,,1,,,1,,,,,,,,1,,,,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,1,,,,,1,,,,,,1,,,,,1,,,,,,,,,1,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-29999`),"bigrams":layoutAnalysisCorpusTable([`.


?












!






"

'

:”`,`
TIW
YHAMDSPBCLNEO
FGRJK"U
QV
6Z

`],`-26161,19054,550,3095,135,1448,405,71,273,166,17,197,55,135,16,1,45,22,15,130,91,72,87,7,22,4,2,37,4,3,1,,,`),"trigrams":layoutAnalysisCorpusTable([`.
.es
t.ynr

d
.
.g...l.m
k?
eh?.
.


..

...
t?ow
usp.?



n?yfar

.







.d



?g





k

?!c
?

?uol!
?
?e

s

hm





.

.?


b









?i
!


!?p



t
n
.aw


.
?Vx0

.





gy


?

!
?

fr


?d

!









bu

1?i


!!"9I
!5Vckl
mp







!!??hwx

!!..So


!"37




!"""%'?f



!!".268??






"CDz














!"4Ta











!!!""""")..?IKKMO




































!!!!""""'''...01:?AADEOPXgé”`,`
T
..I.
...IY.W
W
.


.
.I.
D?.

I
THH

AM


P?
..N.?.

ILEH?
?..?CS
CSOABMWO
?AIWA
?MDBAAM?BM

.L
TS
???
T
F
!LB!PF??PGHSFS
EN

CNP.BSGJWEGAHR
.S
BMR

?TPDS!Y!S
??BDM"E
...TK
DUFLFA!!SDO
LO
R
AG?!CKP
!EP
NRCWAEFTTO?!AR.
?ABS

..."
.??!!J!!"ACIJKNQ



!!?GY


..!"ST

.."AGMO



..!!EEOU
"?
...

FIKOPUV
..."""AACEIKLMOOSU?
..!""CKOOOOOSSY







.'?"?.?.?""""""6AAAADEEGHHIIJKMNNOOOOOPRSTUUVZ


!





?

”!?

.??...?:.
`,`ThI

 
W


to
hYeA
HMS
D
'
Wo

IPfBooeNL aEOCl
T

o


FHneva
Y



aoGohuleyinR
ssonD
oiotrr
iiCI
oPetA


WaMiS
iu
ao

eeiurcJnaKBheu
reiuaaofuoL
iHyeeTN
rrrm
e
pU

aau
xE


ue"enaaeb

aufOuhAaFcr

lyiG
ioYiuurddliwp

ii
R
plwDL


WS




a

TmrmoauuCP"J


auNOQ


HlVGT

IousrB"IW



muwrM

V


KUulikhhiY


ACSgvelcoyttvkp
H


BLinKbdlxnqa"FUABCPS








DGMNPY7ahuyNfslmy,riucYycmosyTyvylsouEJR
DLMODI
6Z


MQ








H`],`-6630,408,452,757,1497,661,27,162,418,15,297,86,24,13,208,17,135,181,138,21,81,187,15,30,28,2,54,26,6,5,3,10,37,6,4,60,25,12,36,13,5,,9,17,9,4,3,9,,21,17,50,2,6,15,4,13,3,5,1,1,11,13,11,2,6,5,3,15,1,7,2,4,8,15,2,2,18,,2,,,2,,8,4,2,6,1,2,1,4,1,2,3,2,,3,1,1,2,2,1,1,1,2,6,3,2,,1,1,2,,1,1,,,1,1,3,1,3,3,,2,,,1,2,,,,3,,1,1,,1,,1,1,,,,1,2,1,,,1,4,1,1,2,1,,,1,,2,,,,2,,,,1,,,,1,1,1,,1,,1,,1,2,,,3,1,,1,1,,,1,,1,,,1,1,,,,,1,,,1,,1,,1,,,,,1,,,1,,1,,,1,,,,,,,,1,,,,,,,1,,,1,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`taoeieyietsenohratnoaoooaifoithiieouieaaatpcshahlhrmncterliwwrurenusdaaetrrlswgmsimolwislvttbrwafbmetthpmanpescpelchosccntscioedhppwsuceccppacrngsrouhrnunuaadwchaomfnodfsetrsdegrgslolhuollndyrblrcidtukwenbfmmlddtaiilnwemhbufdhbgwvbmioibmhrhspttbbhfrgregddoaplnifbaglngoebmbihiewoyrsiaufvfkwonrwpnsmoecpgeredruvmwhalsbplvllmuuitf'ndvksiaibnsvbhupfrtglkdomy'wdncsmtifsxakvkvdrkufenyjvyarsyyolhbhtgahkcqtvyckusbmogstptlsubgldqcwmlyyhcwwjruddpudyfvylbpjftnpmvfuycucumovxhklgggtdyjcjkadwkfexfdpxbwnnjxiqxnjkpujtnrhyxxykcqmygkjxeppcbwibkmdzlkdvgpcxcbgpjnhzjuf-wwr-wj-qxj-zvxvxfbgoaejgp'gusnqrm.jljn-viyxsfv-vlfprviavoemtk''ggyatzzmmozzjmjekyoqxsqcx-jsxi'kkkqzqyg-zvmaifkwh-a-rpdzyf-u-koqycxupfl-snbwzbk'-a-'y-tf'v'guji'xtxyfh-e'uepnxjrlb'f--w'zp'-myddqdzi'j-f'cjfmz'jsz'-kmqqx-qvcuvjpjkzzvdwk'vzbg'yfbkhg-hwb''uoqzh'cjy--'-.qzhzcxz'zgxbq..//lvwxyzkjgqqvqq/.gntyzxx'./zzzqq//-k-p//`,`eeeeetugsre.ttretneri.lddnrslat.trnehi.snieeoslneenn.nonssstl.dilstanyodsatnnsttiieitrdr.rl.ederetradtvnsaiay.sroallgdmormlrakpedsonthictuith.owemmhimlo.nskcsaaug'.olatlugyccrhignsdok.nygoydryoyudoiklnyudsiliry.guuriah,yplrncgarinrdkmyikarwylcuunocvshm.'acpcchctd,avgo,vyac'imkupnpp,'assmod/uboy,hcf/pdd',fowclo.ymwgg.,yhmhyg/p.lcle.,f/p.mbdkcopufhvfdgug.ekf/cvu,vakevgte.wkspdbvesiaf/fshbuhfkvlw'tyi/ct,w,'hmvm/fkbpwubg/pegm,'og,vc't'bmvbmudwgilmuphwbgvogk''/ff/war/pb,yh',ln/clbkgrywiv/mmw,fxysbtcpayvvbx'zb/tlk,kab,/ienjf,h,vwvawhnz/buu/wab/chikf..',ip/qefrasomod/u,./xw-z-dbwozjx-r-'.k-hzn'-ydzxmrbxfzjwz-vjzf-ch.fpmqqtazx;erupg;kczcp-kzghljhjahubnllf'pshjj;kmw-lxu;jzovbtwm'qop-b-'j;s;;z-i'fiy;-rwdz'tpc-z/q',;yb-zfqn;x-q/,xqp,zc.bugxsk--;-.x/xywgpk;oq;,mzqw/v-qpdvwy-qxkf;';bk;q;jwzm;kdz;-vj;,;zqvpqx,pqxjv;/bgx,uhxyxkcfuqfjv/o.ojxxzj'z-jmzf/fmcxjjx-;'b'p;fvg;le;xzqnt`],`=24655.9140625,15856.3984375,11509.9921875,10863.40234375,10547.39453125,8556.7578125,8531.703125,7006.3359375,6855.0859375,6557.765625,6258.953125,6254.8515625,5908.87109375,5902.40234375,5779.80078125,5761.859375,5704.97265625,5575,5551.7734375,5008.48828125,4988.09765625,4945.24609375,4700.66015625,4695.8671875,4664.76953125,4617.2578125,4579.859375,4572.81640625,4558.08203125,4556.2265625,4529.5625,4508.8359375,4483.61328125,4426.19921875,4412.5625,4403.5703125,4368.98828125,4356.86328125,4352.65625,4258.49609375,4243.63671875,4199.2265625,4190.5703125,4171.75,4159.0859375,4123.09375,4106.7890625,4100.8984375,4055.390625,4038.51953125,4033.19921875,3943.953125,3896.98828125,3889.38671875,3796.00390625,3754.69140625,3751.1484375,3697.0859375,3671.1484375,3548.171875,3459.59375,3413.0703125,3406.30859375,3384.04296875,3352.65234375,3306.3359375,3265.19140625,3219.05078125,3212.8359375,3203.48046875,3201.55859375,3144.93359375,3135.51953125,3131.26171875,3097.6484375,3067.21484375,3017.8203125,3001.984375,2999.0859375,2929.53125,2912.72265625,2894.66015625,2879.66015625,2866.58984375,2856.72265625,2756.875,2750.89453125,2741.08203125,2737.46875,2716.8359375,2700.75390625,2670.80859375,2628.484375,2613.87109375,2600.3828125,2595.98046875,2583.7265625,2564.625,2552.4453125,2509.08203125,2476.41796875,2470.08203125,2457.5625,2456.19921875,2448.34375,2423.4765625,2415.10546875,2415.0625,2395.25390625,2391.09375,2377.0078125,2335.62109375,2319.90625,2271.92578125,2266.58984375,2258.5078125,2240.27734375,2235.3125,2203.19921875,2196.1953125,2178.4375,2144.52734375,2119.8125,2118.26171875,2091.47265625,2082.625,2077.88671875,2073.63671875,2057.09375,2052.27734375,2001.83203125,1967.25390625,1960.1171875,1955.171875,1942.5078125,1928.96875,1926.16015625,1889.15234375,1878.80859375,1855.80859375,1846.16796875,1835.45703125,1823.4921875,1772.65625,1763.33984375,1759.3671875,1744.1796875,1734.6484375,1732.5390625,1710.5078125,1643.5703125,1642.34765625,1627.4609375,1622.70703125,1619.45703125,1612.59375,1609.3984375,1608.75,1603.55859375,1601.96875,1596.73828125,1587.8125,1580.0625,1565.8359375,1542.27734375,1536.19921875,1535.91015625,1517.48046875,1507.125,1501.9609375,1494.984375,1491.265625,1488.60546875,1458.24609375,1436.16015625,1419.46875,1415.609375,1405.93359375,1394.82421875,1391.8359375,1368.0546875,1355.20703125,1352.09375,1348.6796875,1343.48046875,1339.31640625,1333.6796875,1332.58203125,1317.21875,1314.07421875,1303.15625,1302.44140625,1299.515625,1291.41796875,1290.3984375,1287.37109375,1282.1328125,1281.20703125,1278.01953125,1271.55859375,1260.3359375,1255.3046875,1248.171875,1247.125,1226.30859375,1224.234375,1201.1328125,1201.109375,1186.484375,1183.58984375,1169.796875,1143.46875,1139.90234375,1139.62890625,1138.421875,1134.64453125,1129.3359375,1119.328125,1117.86328125,1111.44921875,1107.25,1101.37890625,1095.8203125,1093.63671875,1093.49609375,1090.64453125,1084.14453125,1067.92578125,1064.75390625,1061.3046875,1060.265625,1051.56640625,1042.1328125,1040.37890625,1033.4296875,1030.58203125,1025.34375,1023.25,1009.82421875,1004.01953125,1003.83984375,1001.421875,998.65625,995.859375,982.6171875,968.81640625,964.20703125,957.98828125,955.8203125,950.19140625,949.96484375,949.02734375,946.9375,946.55078125,939.0546875,931.8828125,931.5,931.390625,929.9140625,912.65234375,911.7890625,908.73828125,904.64453125,898.95703125,885.77734375,881.9375,879.78125,878.4375,864.16015625,863.4296875,854.40234375,848.703125,843.515625,843.04296875,830.54296875,828.84375,827.44140625,820.50390625,814.31640625,810.390625,802.109375,801.1953125,798.39453125,793.25,782.80859375,769.796875,761.9921875,748.21875,743.734375,742.28515625,736.1875,732.65625,732.53515625,732.2578125,730.89453125,730.8125,728.1796875,725.59375,722.8125,715.1875,699.89453125,696.96484375,696.9609375,694.18359375,690.609375,680.1328125,674.2890625,670.421875,666.1796875,661.27734375,658.3671875,656.890625,649.14453125,641.7890625,641.31640625,638.79296875,624.78125,619.4609375,615.8359375,609.02734375,607.8984375,598.8046875,594.23828125,586.7734375,585.34375,582.1953125,581.828125,570.82421875,570.09375,568.66796875,563.15234375,562.9765625,560.6015625,553.26953125,552.78125,552.08984375,549.18359375,546.0859375,543.5625,541.33203125,540.93359375,538.4296875,536.2578125,535.9921875,532.12109375,531.859375,526.4140625,517.12890625,514.34375,513.34375,512.8828125,495.4140625,491.84375,489.40234375,485.3671875,474.515625,465.28515625,457.0625,448.796875,447.56640625,446.125,444.8203125,441.69140625,438.5078125,438.0703125,437.5,436.8828125,431.546875,430.63671875,429.9609375,427.8359375,427.1015625,426.109375,423.375,421.3984375,420.80859375,419.328125,413.3203125,406.46875,399.875,397.1953125,394.6875,394.265625,393.96875,390.7421875,386.5078125,384.8203125,374.09375,373.078125,371.2109375,370.9296875,370.0625,369.53125,366.875,363.89453125,340.5390625,339.78125,337.9375,335.5625,328.12890625,318.41015625,314.796875,312.37109375,306.39453125,301.53125,298.62109375,298.37109375,294.65625,293.703125,293.69921875,292.578125,292.44140625,289.81640625,288.23828125,287.2890625,286.203125,284.73828125,282.3984375,281.3125,280.66015625,276.29296875,275.859375,274.375,274.10546875,273.390625,271.734375,268.53125,268.390625,266.859375,266.3828125,264.79296875,262.90625,255.44140625,253.6953125,250.5625,249.99609375,243.7109375,243.2890625,242.078125,240.3359375,240.0546875,239.9453125,235.84375,235.0078125,234.56640625,230.3125,229.69921875,228.69140625,228.015625,227.77734375,225.1484375,219.58984375,213.546875,212.60546875,212.375,212.26953125,210.44140625,206.3203125,199.48828125,196.37890625,195.22265625,194.7109375,193.76953125,192.4453125,191.625,189.76171875,188.56640625,187.84375,184.28125,179.85546875,179.5,178.8203125,178.04296875,177.68359375,176.86328125,175.53125,172.32421875,171,170.34375,169.28515625,169.109375,167.12890625,166.25,165.73046875,165.21875,164.625,163.3125,157.74609375,149.8671875,147.53125,144.046875,141.109375,138.890625,138.1328125,137.6875,135.953125,134.5,132.3671875,128.5,128.28125,128.015625,127.25,121.65234375,121.6328125,120.5,119.8359375,119.7109375,119.4765625,116.9453125,116.15625,115.22265625,114.796875,113.953125,113.515625,113.234375,112.890625,112.359375,110.5546875,107.11328125,107.09375,106.5546875,106.52734375,104,103.28125,103.1015625,102.80859375,102.55859375,102.1875,99.390625,98.890625,98.5,96.19140625,95.5703125,95.5078125,93.828125,91.859375,90.921875,90.65625,88.6796875,86.625,85.28125,84.859375,83.66015625,83.54296875,82.296875,81.5546875,79.58203125,79.1328125,78.53125,78.53125,78.47265625,77.03515625,76.5234375,74.015625,73.83984375,73.7421875,73.625,72.76171875,72.71875,72.546875,72.1171875,72.0859375,71.859375,69,67.35546875,66.875,66.20703125,65.6875,65.4296875,65.05078125,64.328125,64,64,63.9609375,62.421875,62.171875,60.9765625,59.3125,58.31640625,58.17578125,57,55.0625,54.125,50.2109375,49.9375,49.6015625,49.109375,48,47.53125,47.4765625,47.3125,46.37890625,46.08984375,45.65625,44.859375,44.62109375,43.0234375,42.6796875,42.5,41.75,41.33203125,41.15625,40.875,40.46875,40.375,40,39.859375,39.84375,39.75390625,39.3125,39,37.55078125,37.40625,37.015625,35.765625,35.65625,34.85546875,34.75,34.609375,34.5078125,34.5,33.8125,33.65625,33.09375,33.015625,33,32.76171875,32.30078125,32.265625,32.125,32.109375,31.9375,31.8125,30.90625,30.6953125,30.421875,30.09375,30,29.8203125,29,28.44140625,28.3671875,28.234375,28.0078125,28,27.21875,27.1875,27.17578125,27.125,25.71875,25.25,24.71875,24.3125,23.96875,23.8125,23.703125,23.6875,23.6328125,23.546875,23.25,23,22.765625,22.25,22.03125,21.859375,21.625,20.9765625,20.890625,20.515625,20.5078125,20.5,20.2734375,20.25,20.15625,20.140625,20.05859375,19.9375,19.6953125,19.53125,19.5,19.28125,19,18.59375,18.5078125,18.4765625,18.140625,18,17.96875,17.8203125,17.6640625,17.52734375,17.5,17.375,16.625,16.58203125,16.5625,15.6640625,15.51953125,14.96875,14.875,14.84375,14.78125,14.7734375,14.6875,14.01171875,13.98828125,13.9375,13.671875,13.00390625,12.40625,12.359375,11.9140625,11.62890625,11.625,11.3828125,11.171875,11.00390625,10.96875,10.953125,10.828125,10.75,10.671875,10.65625,10.62890625,10.60546875,10.375,9.88671875,9.84375,9.84375,9.50390625,9.35546875,9.3125,9.28125,9.265625,9.09765625,8.828125,8.8125,8.5,8.375,8.015625,7.9765625,7.8671875,7.8046875,7.75,7.703125,7.65625,7.5,7.4375,7.125,7.0625,7,6.87890625,6.8203125,6.75,6.734375,6.6875,6.5,6.37109375,6.0625,6.0390625,6,6,6,5.828125,5.53125,5.5,5.5,5.5,5.4375,5.40625,5.25,5.015625,5,4.6875,4.5,4.5,4.40625,4.2578125,4.03125,4,4,4,3.9375,3.875,3.8125,3.78125,3.5625,3.5078125,3.5,3.4375,3.4296875,3.34375,3.328125,3.3046875,3.12890625,3.0078125,3,2.875,2.6953125,2.64453125,2.515625,2.5,2.328125,2.28125,2.25,2.15625,2.078125,2.0625,2.03125,2,2,1.8125,1.8125,1.6328125,1.578125,1.5625,1.5,1.5,1.5,1.5,1.390625,1.375,1.3203125,1.25,1.25,1.125,1.125,1.078125,1.0625,1.03125,1.03125,1,1,1,1,1,1,1,1,1,1,0.875,0.84375,0.75,0.75,0.75,0.75,0.6484375,0.625,0.53125,0.5,0.5,0.5,0.5,0.5,0.5,0.2734375,0.2578125,0.25,0.25,0.25,0.25,0.25,0.25,0.2421875,0.1328125,0.125,0.078125,0.0625,0.0625,0.015625,0.015625,0.0078125,0.00390625`)},"oxeylyzer":{"chars":1058384,"totals":{"bigrams":817939,"skipgrams":[824188,860243,867054],"trigrams":583749},"bigrams":layoutAnalysisCorpusTable([`11111111112222222233333333444444444455555555666666667777777788888888889999999999thioertaoihaiyneoavsameteleslhnntoeahnbouwwrncmcledcoroiwdkufewesuosltaclrlpauaaistgrmdpasuiriwobgtsynilpnia'rmairgniepedst'nfponiicotobfdseaftrbvmnahoafucbmkugscntogifetemriegbeepbrgucsyredrpauoledoonmcbfkcuwyplufhgtknrrdequecisoasyalt'osklmjdhofvugr'lhlodjtehsmiwmnxpnuydiwngorspuuswljtyrrgzkas'vfpdrdilcgmnn''dpxlxlxhjubeedlegx0okyrrnpkcaapmktoyiewrtexbbwloyrhdbisylzbeuokygvchuwysyuzan'htyjl-hoz0ttvx.a-isdinrgmmyhsd,chakmzfrdlnostah/dlmyz0fn-ei--nux'cu'--eodgmnnsw'-5ah-aklpswfn--.1chtw-istw'9egkkklt---;dfnvy'-ddhnyyy-1bdgiknuwxy'''-.1ggkkpyy''/37;bcduxx-bimrtuz'''1268abhjkkkkmpw'--002bikkopuvwxxyz'-000144578abbbcdfghilopuwz--..0023689;afgikkmmopppqstuvwxx''',,,--------....00011445566779999;aaabccccdffghhhhlmpppprrsttuvwwwxxyzz`,`01234567890125678901345679012345678902345678012345670123567801234567890123456789henureonnsattognrretsedeaeseliedim.lotefraeooaaoitohoitlieesoehl.twhaayedaoedlvico.eyoilcinmsooloors..dya'ekttimr.hcfcrv.utssiosivgtpskuraambeudliyyptdgackauip.pia'vakfxyppr'firwypynrglceu,rkiudi.iscbk.rit.uensutmu.llnnlmyouigca,yfk,wu,lemssmuuualaaugmkyf.now'rlbb.s,ptl'i,psusgcn..bwrpact,pney.ydo.hdvlz,y,rfvrvvstwcva,eyshkgmbgi0,obf'jy,.xz,,avh'xulwmqejb,rxabnm..fmcat-f'luyysl,dw'pkihmcsbcintbzy.-n...,sir-u-ht'nldd'0nqjffz,-f'hjqfom'wbt-o,yro;,bmqoh.qjwfuz-j'lpxbyir.ewl'u-mgt-bdpm.,-;kwq;p'h.j--kmgdahi0bsz/;agch';fnrc',tby'wzf-hbgnn,,dmptkdgfy1..3wd;xuyemjc;ghl/eps...-vfrghrw-fp,vy-s,'h;b;-v,m,oz.ok'6t/,.,,,acdnfpc;;-;qwu-u18'018n,,tt1;wf//d;h/'bc'-z;u;fq9jk'47-23479jq13de234-t-t-t-tdt,-fw4/5qh'-bz/;gwcghp3w3;gn7jv/jqsbcu/g2hw`],`-71,53,11,3,-3,-6,6,4,-10,-29,,38,2,-6,6,-3,3,,-22,22,-3,3,,-4,5,-2,-9,-1,9,-2,3,-7,9,-1,1,,-28,27,,,,1,,-1,-8,8,1,,,-3,2,1,-5,3,2,,-1,1,,,-4,,4,,,-2,,1,-2,1,-3,2,2,-2,3,-5,3,-1,-5,-4,-27052,1861,8382,932,1821,1196,1118,403,793,273,254,123,852,89,157,60,341,144,301,18,35,496,9,10,182,321,221,224,25,418,589,51,126,103,33,2,29,51,24,44,104,10,283,1,83,28,37,57,40,200,41,85,23,14,18,1,20,36,,27,60,5,28,107,33,75,10,85,16,9,32,11,149,16,39,1,71,18,41,30,49,10,32,28,168,19,19,48,20,11,76,14,17,19,7,6,17,72,58,10,19,24,59,28,23,10,6,24,35,54,4,4,5,7,3,25,8,49,6,4,35,2,17,9,17,11,14,3,47,8,27,36,7,7,14,13,35,15,5,36,6,18,46,31,7,9,11,6,30,16,22,5,13,19,19,7,76,7,,44,,4,21,,14,15,1,15,5,,8,1,9,14,6,3,13,6,1,20,8,10,3,7,20,16,7,3,1,11,17,21,4,15,7,6,20,5,7,21,6,5,19,6,6,11,1,4,8,3,23,1,9,7,3,4,4,4,8,8,5,34,10,,1,14,1,1,1,14,6,31,1,4,1,9,6,4,1,2,7,1,9,3,10,,3,6,2,9,6,3,9,1,1,5,4,1,3,3,2,1,1,5,5,4,9,8,8,1,1,,3,1,8,2,8,3,14,,2,,3,9,4,7,3,5,6,1,3,26,4,7,4,,1,7,4,1,2,,1,2,2,1,,9,2,,2,1,2,15,2,4,11,12,1,3,7,,1,1,5,2,,7,2,2,1,2,3,2,2,3,2,,1,3,2,7,2,1,1,3,2,6,3,1,2,2,1,1,,1,2,,1,1,3,6,1,1,3,,2,,1,2,1,3,1,1,1,,2,,2,,1,,,1,1,2,,2,1,1,1,,1,1,,2,,,1,1,3,,,,1,1,1,,,1,,,,1,1,,,1,,1,1,,,1,,,,1,,1,,,,,,1,,1,1,,,,,1,,,1,,,1,,,,,1,,,1,,,,,1,,,,,,,1,,,,,1,,,,,,,1,,1,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`11111111112222222333344444555566666677778888889999999999teaoyneieitosethtteiahsnoofeeasaetoehgerriiheassromaerudoeeirutntdcuetweponlenevlsltautrnlwwheiaioormcnoniswstapsmmbdcpersahraidlpdoigowfyruttcsasralbacfaspadfhwlodhdohonwdnsygsrccwhandrttsccspkelugddtrcihucolfhritypdouwrriemysoomntmlgogfrublnskedlvrpinmillrdduafmntbytlgnywscrymhbhdelhbflwuysibuliaub/n/efflybafmbiabmbhvkpyt,hmoig'nnaumvygnnpyudgrueosfy'lylpktv,ig,r/dagawb,fyikddoyafs,kkcknhuljmigdmmucbyngxlisgktmuf,,/q,hgbpnwgu/gyvwoyfsuberk,mpcjvmprthuyqhrgfilfkydwfkvjpdvmufkw/fhkgmxbwmxywn,1cwjkpfgkke/jktpsu/q/ghlok1cevwsrscgug,,n//zpxmxlmrh,bdkn1tsourphc/,,c0hxtkvwbbj,dw-bjznp1p/ijpt-ak.csxz/jpx'cmajltxcj-wylnygwwas,fr-l/enybbddv.egx''f'v,0morxy'oxy,0bj1vwxz/cffz,dvz1jmtv'l'-/0enp--iks'/v-;1;dnox,001ix,1ahjkzaclsu''01bhkopux/1;fijklnvx'-3;ciptuz1lmtwxxz;fju--11acegkmnprvw,//1115;;ahqxz0289effgsvyy''',-056bccddjuvy'',--15;;;hjkmmrstwwxz'''-...//00224477;;dfgghjkmprtttyyz,-001225bdggijjkoppvvwxyzz'',---....00001335555899;;;abcdeekllmnnorstttuvyyz''---...00000011222333335555688;;;;;;;abdddefffiijllnnnnoopqrrstvxzz''',-----.........//000001111112222333444444445555556666666666777777788888899999999;aabbdeeffghhijjkllmmnoooppprrssssvwxxyyzzzzz`,`01234567890125678045804568015902345605690345780123456789eteeutseegataairorihttoelsr.ddelrtrcntpaelnsoiittdnswsdtnlmtitssnnneymshe..snibrnntlnhdnwatrvfdysgk.seaioimlrw.rsrteamogocommc.y.aihaimattdshyuladcrethook.ngeeueoasloya'yndlwaabyliydprrw.cur.hinuyiowcbhscwlapciopwkhthcaiblkk.sfobldfekefrlucodhyovbinvsumkmrwffm.mcanpsiumncnuptgwdiupl,gyravogogylnfffmcwui/nybdi'sca'bdiyestlbgtcywpslfbwrolcvg,cfw..rp',vmrehm,yd/dbrma,t',wumgwhpvapuulvu,hsed.v.bpsgodguwopfepfeu,/bivmywyshiihhnd/dlkyy/c.vg.'fbj/ypvp,p.hwk,guyeb'cfblvl.vwprec./t,,ghhdbfw/fmh'brkfxoivcybudp/m1cbpxbk/paag'//fwyqipjz1f,vudn1msnmlpiz/q/m.,,'t1qjjjf,cblcg0kcquovwxmekbavndkkhhljrgjojc'wxo.ni/uhkjqh''sbdi,1-zvz/k/zfx1exe--,mk1jg.z1.'ojia0yx--hj.qaqgm,ka,gdtoh,/rrqvayuz-ma1snfp;j,hp-g-wguri.0zq1t'ad,zbusxjl1l--q;'ct.l/1v;z1grdt1/akj;ywrm.y/q12-sc;1z-nyewk.zlumpzz2j''2v;w1j'jgno.hs1-o/os...5'5q2p'2dmp1cco.p'j;xw;h-,nkfybyadnqgj;q23;jqpwbuysadskukt,t,..;go--'kztq-jx36735bqt5;fosmz5-;;ez-z'q-bz,4,kfvv-0kcoty,-fhrkpcdpsh;sejl2';237;57335334589qk0zmgxbgw/0w16ilnw'u-;d,amoy,;ai;oy'5bcfmp6-347823;1xf23478925;s5984;fip/7j8458jx167egimpv.q34bov-/;ejkchikdlt-;abfhms'-/htu,afhilmpsyadfhiop',;kms'aehotuwr5;jq0046q7342,v668566047-2x465679xxvz7;cfhuy`],`-35,25,8,-5,5,-7,1,5,-9,-4,-2,17,,,,,,-5,3,,1,-19,20,-3,2,1,-10,10,-7,6,,1,,,-1,1,-3,3,,,-5,4,1,-2,2,,-11,5,5,,,-2,3,-2,1,-4,-21721,9169,450,3229,203,86,66,106,421,1054,836,89,66,382,193,263,42,21,77,15,64,112,97,163,79,26,220,1,27,24,4,46,118,14,20,56,21,15,12,158,61,20,15,38,16,2,9,119,13,37,7,30,9,6,21,27,17,81,52,2,44,27,33,66,32,45,17,6,9,8,28,12,11,22,2,3,14,32,4,10,100,5,12,42,4,39,4,48,5,14,24,4,16,9,71,12,41,22,7,6,8,22,13,13,22,8,33,13,16,1,37,15,6,6,2,1,19,4,38,3,3,,4,9,,19,21,10,3,41,12,3,15,5,7,4,8,34,1,9,2,16,2,1,14,5,3,6,15,25,2,11,2,2,16,22,2,1,10,6,11,4,2,20,3,8,8,6,5,14,44,18,2,3,14,10,25,12,5,8,9,16,11,3,7,1,4,,3,5,4,3,5,12,1,16,5,2,1,12,1,2,9,1,4,4,11,18,9,19,7,,2,,8,1,1,3,20,6,1,,5,6,,,3,4,13,12,3,7,5,6,5,1,3,4,4,4,1,3,14,,1,8,4,,5,11,13,16,8,6,1,,,1,1,1,,4,3,,13,2,4,10,1,6,4,5,5,2,3,14,1,5,5,6,2,5,1,7,18,8,3,7,2,,2,2,1,9,6,,1,1,9,2,1,11,,3,,4,4,3,10,5,3,7,6,1,8,13,2,3,5,4,1,1,2,8,10,2,9,3,9,3,2,4,,7,3,,1,2,,17,4,8,1,,6,4,9,5,,16,1,,3,3,7,3,5,2,,1,,2,4,11,6,3,2,4,,2,1,7,1,2,1,5,,1,3,4,,2,2,1,2,2,1,6,1,3,3,,1,9,2,1,8,4,3,1,,1,3,1,1,,1,2,1,1,4,,4,,1,4,,1,2,10,5,3,1,,1,2,2,8,3,2,8,2,3,4,1,2,1,,4,,,4,3,7,3,7,10,1,4,5,3,5,1,,2,2,3,6,1,1,2,3,3,5,1,2,1,,2,,4,,,1,1,2,1,2,,1,,1,3,5,,,2,2,1,2,,4,,2,3,1,2,,,,3,,,1,1,,1,3,1,,,1,4,1,3,1,,2,,,1,,2,1,,,,,1,2,2,1,,,1,2,1,1,1,2,,1,,1,1,1,1,,1,2,1,1,1,,1,,1,1,,1,1,1,2,1,1,1,,1,,,1,1,,,1,,,1,,,1,,1,,1,,1,,1,1,,,,1,,1,1,,,1,1,1,1,,,1,1,,1,,,,,1,,2,,,1,,,1,,,1,,1,,,1,,1,,1,,1,1,,,,1,,,,1,,,1,,1,,,,,,,1,,,,1,,,,1,,,,,1,,,,,1,,,,1,,,,,1,,1,,,,,,,1,,,,,1,,,1,,1,,,,,,1,,,,,,1,,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`11111111112222233334444455556666777788889eeeetaooteh.ts.iesteeoleaorainttaootianistedoonriirusarsinrnmasnhmoterlwwsle.nydadcnrsdwyrhdunohoihfhaehuahlluraobidscltgdlhtusecooiyaeosfealrgmmph.tspyrtorwdtgtheplyhpstccesvnhliaihuntuhnhcgmfo.poacreffbmsnulmrflcg.cinpcwsirgmenidfrr.tmhuolntainbmtu/yhhvbrndgsdlfwdkakn.rayog,snlav./sfwdg,lcbilew,bcitklhkuwwkwpaiostr,suinvpl..dbpryacybmvmwidudsfrlgousbugpe'fld.fbep.jfoa.ye,.fm.ypkmmkulpuvdvuylmbihcbly'ybwmcgegbbdwp'mht'kcw,chkwib'da'.nkpyckpmpubpriuv'dnogancdcbekvrvmdgbpyhgrw'/d'fm,jk.ovpf's',gvyfktcp/vmkkevagvi'hu'lfg/k,ccuv.1gqswpywuyyv'akkwwnwxv''lmtyk'gqx',v',biwxujvyydkm/1xbcbxg/satxwynunjos'rqxvet/hx..doxetaosbioff/jkpv,x/nirgag/w'0morhq'crp/1y/hv/cenjq-1fvabp'eiyzz,.axmozru,nxddijvz.0i,fjm,;flllp,oqw-jqq-1ky0fj-9fmstvxz001crz,-;hiis0;bnntxyz-bfgkrtx'0kmsuaegotu-/jnu,-efjppz--.1;;hvx,-cfgkxxy-1aglpuz-01efgjux,,--0011bgjjmrwzfho,cdgjknrxz-/15;abbcddehjopqvz,-.0268;beikqsstwxxzz,.//1345aenwz,/01235aabfiinstux',----01115;aacdefhillnz-//1123559abeeiijjjklllnooqrrssttuwwxyz''/00011223344455557888;;aaddefgijjkmnnnqqrtuyyyz'--000011122222334444455566677789999;;bcccdddddeghllmmoqqrrrsssttvwxxyyyyzz'',,,,-------.../000000111222222222233333333444445555666666677777778888899999999;;;bbbbbccdfffffffgggghhhhiijjjkkkkllmmmmmoopppqqrssuuuvvwxxyyyyzzzzzzz`,`01234567890135601560125803590359013901350oeaieeetntettoitreohnaesioeoahraadhs.toeniloisttsoneasotieait.rase.huittlis.wsrtneerhhnhosdianrrnltegyfpthlhaodrltnadtolehihyilysymdauwcuhmlgloihtbygsserfwgesundcdnniiapmlncfy.odrdwmndcrwyaosoouaegwrubitaamlsrnwmydthiywiancc.arpfhylycm.s.hbbgbbmmnyp.hhnftkmc'dwfwrkrtcgusfmnfhiybkfadobnd.ih.pl,mgcoicbwafkolrawsc,upgkbekdfpiycpbloppspmtsdelopgcu.akl.,uveflovaspcnd./dltc/geu,uouuc.kibfswvrpspgyg'wygu.mult'rw.wu'rcdwm.lgvvshyin''p.'hbdvhf/elffnbcfmwhv/b.gvvvg/,ukvuxfm/lkmfgmdyw,gnebwwmla.gkoggy/ctbup.d,bvabpylknkmcvf,,m/yctuaghgwrhyt,bucfvbwhe'cbpyk'tdkr,//ymdpscorfpsb1ua/er,m,r,'onp/fr,ijz'e,kjkxnjxi'rs'1xljijk/1ojj1x',j'bff./wpfpn1kqvj/rvjev-xqcu,1,utxs/,ykq'geiep/-vzv-qvityuq.'zej1mqujxzkv.'o-vjij0ok1jxjjql/epknoav/y,rn.v111jla0i'z-sbah1;xqaeq-9-wjo-zxz,z0gq.kq0x;0';qjrvs0'ct;/l/xguy.iitxkd'd1zxjbm0mf2jq'qllpn2qky-hdpsvdmlu'-,ux;zr0z5gq01c';0,ffp.en0/1j1qz-m0-i1hwhqnm...j421p-43x/ymwxvcmmm..395jdkxcphif9x5135zz52v/9.cgwt;syou67x-3-27-z8/,bwdrtpiss4;5868fozx24;423.252524;1qf4b,.d,4l,wsyeo,-ybmnp.'isfv58456'q4'/-2367du87z17;y'bp13bfckv'.dop'tafiotadwbeyacee'aepar2-7;239;z7;739-06av36936;;z-;'x-568,n37.28z'04678x47zk'8krsw-/b,acefgklnr,.dklnsy/kmps'htydkmnopr'gmnost,-aot,-dhrtuylsw-347x458245679;0245048;09-dw03;q064568z4714;,z489458;q-jk239q-13kpuv`],`-45,39,4,-2,,-2,3,,,-6,-3,10,,,1,-2,2,,,-11,11,,-1,1,-4,4,,,,,-3,3,-3,2,,1,,-2,2,,-3,-12291,1580,975,983,849,422,334,2,79,93,142,136,714,66,12,365,24,2,60,43,295,12,125,46,94,144,48,88,32,103,47,1,84,30,4,10,60,244,4,4,,50,4,3,36,2,30,61,35,34,4,121,53,8,7,5,13,67,4,22,29,14,19,13,43,46,18,14,2,4,4,47,55,128,81,7,141,43,5,3,25,22,4,43,16,26,8,13,14,19,48,41,3,4,83,8,6,23,5,39,14,4,1,1,10,15,28,24,3,9,11,7,16,49,1,11,61,9,3,2,3,7,,54,7,5,10,16,7,6,10,1,22,27,7,4,7,11,7,31,5,1,17,3,6,17,2,2,44,3,6,2,13,15,3,3,1,3,6,7,2,2,9,24,15,7,17,2,2,,7,,,3,6,1,16,1,24,13,6,4,7,2,10,2,4,4,14,17,,2,4,1,8,4,15,4,1,8,1,1,1,12,9,13,3,8,28,3,2,7,7,4,5,3,,,12,13,3,14,2,1,2,9,8,6,7,3,9,,14,5,1,1,1,3,1,17,4,5,3,3,24,9,1,2,8,,2,8,2,8,11,4,5,12,6,,,5,16,4,5,4,3,5,2,1,1,5,2,3,1,1,1,,8,14,1,6,3,11,1,2,1,8,,4,4,4,11,7,18,4,6,5,2,1,1,4,2,1,1,2,1,1,4,4,6,1,1,,,8,1,14,6,8,1,1,3,3,1,7,2,5,,1,5,,,4,3,5,6,11,6,4,2,5,3,1,10,1,2,12,1,8,,2,5,1,1,3,,6,10,,4,15,1,,6,3,3,4,,3,8,4,5,4,2,4,2,1,1,3,1,1,1,1,,3,5,1,1,,,1,2,9,3,5,,6,4,1,2,3,,3,3,1,5,5,1,4,1,5,4,1,1,1,1,4,3,,2,2,3,,3,1,2,,,,,6,4,4,,4,1,,2,2,,2,2,6,,7,14,1,4,,4,1,,1,2,,2,,1,1,,1,5,1,2,,1,,4,1,3,2,,3,1,1,1,2,,2,4,,2,2,,2,3,3,3,4,4,,2,2,1,2,1,,,1,,1,1,,1,,2,,1,1,1,2,,1,,2,1,2,,4,2,4,4,2,5,,1,1,,,2,4,,,,1,,2,,1,3,2,,1,1,,,1,1,1,1,4,1,2,1,3,,,,,3,2,,,,1,,1,4,1,,2,,1,1,1,1,1,,3,,,2,1,,1,1,2,1,1,1,1,1,,4,1,,1,,1,1,,2,2,1,1,,1,2,,1,1,,7,,,,,1,1,1,,,1,1,1,1,,1,,1,,,1,,2,1,1,,1,1,1,1,,1,,,1,,1,,1,,1,1,2,,,1,,,1,,,,1,,1,,,,1,,,1,,,,,,1,1,,,1,,,1,,2,,,1,,,,,,1,,,1,2,,,1,,,,,,,1,,,,1,,,,1,,,,1,,,1,,,,,,,,,1,,,,,1,1,,,1,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`111112233344444556677788899eeteeee.seooaonaetatihoaiaoslrhnohitt.oiaeotnieialrshisdteinerentrtanorrhssad.tesntsuritecpsuhntrlewoftldtlmnlatttuhuaue.trumigyymehdorlrroepiansootohanecvyaaslmddcoiwuacpyhihafoi.dwebieorahdhamgpnnuucsntosyugloncwsuysylischdmigchnyinoswylggfrwupf'nrsstniyciyrhwy.lmbmrhgnfapv,ykgbmdvfryfm'actcinrbgws.mihpks'.wdldddfcu.wdvbbfh.kupm.whfvoyfbb/mbdpuuuuflllbl.f,sgrybkskygipvyhdd'ugrafceccpukctbdfdukbrvlclmogpaykmoggnmidrpkl,mdgw/mlotgw'hwfke'/bauyunlgw,hb.mb.l/epyhywdmpjkgvwc.v'vydbbbicpxqvw''cg/fuwsnxkkwvxcehb'kq,b'vmaowgpk,/nt'pmvxffklmvyeftac'k,pvwwhdhrifa/ev'cx,k,vpu,v//orbfop1u,bkdrwy'm.tajkgn',v/kt/hjia''plxnaefn/bbjzvgo1ij/s./.s,p,sxkf/cks/egi/gqy-l1/kyfr.1jl'00-m,joewuvz'uz.fcv,chhnxyr'.0px,.q1m0kmw01anxhil011egpt'-gjzkrttvwz,-1brszilmuwx//01e1aiko'dghmqt,,/;cjqz1fjpy,-/1ort'-dosxx-ips01jjnrvx'-/1;bdfrw--0015amsz-01;bfgnqwyyz/015bdijkloqwx,--01;cdfggmnssvxzz--123afjllloxz,-.001abjjkmnnnrt--222355559;aabcejjnpuu-115cceefhijllnnoqqstvvwxzz-..003579;;;bceefhijjprrtvxyz',-/03334458999;;;;;bcddeefghhiiijkmopqqstuuwxxxyzzz',--01122334456788aabccddehhhhiijjklmnnooprsttuuvzzzz',,-../0000112222222334444445566666667777888889;;abdfggghilllmoooqrrrstuuvvvyyzz''''',,,----..//0000012222222233333333444444455555555666666677777777788899999999;;;;;;;abcdddefggjjjjjjkkllmmmmnpppqqqqqrrsstuvvwxxxxzz`,`013490101602579040805904908oeeitnaheroetaeossatoahntetteeeoioaoaoreihnitiysroooinitruhilidahanssssttlahee.mshgronrmweenesnlraceuedtocseridpubirtynftw.ailttsoghi.lnhdlpsugudmwfcdll.soa.ch.tastddarfoie.yuwty.andbewvfuunrlmaet.fhsd.dyburlorgwihmynyihccnwusfsaymomypwomliauyidlaocffpkgbhlglmmtwiuntrccrbibotecohnh.enwds.ep.vrppghnskuyvbatga'rldmhyohfn.dasolffiurclnp.ivgr.ielaw.vm.bdygmrfrhtbgpydevafu/nnugkcic.bvyykfgdwhu,ugmvgng,hccwfkdu/psd/lwvwkpvyrvuufylump,'mun,ccu/hal,p.kk,fwdvmsbwvbw,cvkbg'ghn.csfmybudkbbfc,bwse.blrpbyf'p,,tlwyuikx'ytmtakblpx'mpmd'n/jggvwebwyk,r/'p/',sfofy',/,x/jgktjpcwnrpif,,nmmljkv,xpa/l,c/xv,fkcx1.,vjdscdbqoje1jmpb/lxqzv'ip/sog,1e'is/mcpxm/cjokk'v''hqkxr/kjexwvg'/'w.d'wenr'wtq1/x,tyjhd''vy/-1qdxjxxlvavbimztv/kot01mqqjyou-'k1jljai/-0z/j.pt''1qa9zx1xrfk0d0nz0j0vxzzjn;gkbexorshjy'1hkglzq-kn1--.us--;ms/l-;zw'dpyu1j1z-iuprci510f.aiax-10oq-qn,drtz0;w1;2c1yfapiv'z-x-x-z1zkhbehmkei-zc-1q;cdbck.w,4-hpq045602gw.aioadeotr2;0;5'r9j0q-bfn1j23q24m09385ap53'x;ppwo,gcslmiintwj-8;598,b1274jfzy,,f.hadyaecnaesdlops2q;q490q4;25zvx;3xls255;z,bg;'lvq9bvugpopetotsto.i67q092z6035836fgz532748;4378-71,/cu..7/1qj4bgv-j,bcmtuycn.fimnppr.cehimncrtwachsw.hi8;4;03;674685679m35876232;q05mr-/0148xz,13y./xz5689f/-dghknsw,.hmprsvbcghlrw,.bfghlyaboruwybdeghlmxyltucfhmnorw,fgkmvy3453597847-12kqu2;37246q;2qz,.dgz694894069'/1v6;`],`-28,26,-1,2,-2,-7,8,-1,2,,-10,10,,,-1,-3,4,-1,1,-4,4,,,,-1,-2,3,-9328,797,134,351,53,494,155,209,216,21,518,24,133,9,34,90,217,167,231,22,209,46,37,34,15,10,79,87,98,24,4,55,37,101,29,62,68,48,130,38,26,53,49,27,71,117,61,33,10,33,4,12,5,27,20,30,118,23,37,15,7,26,43,28,26,70,38,44,8,16,23,2,35,116,23,12,21,30,95,21,76,35,12,43,27,13,32,22,34,11,8,20,14,38,6,11,5,3,20,24,18,4,45,12,9,41,15,10,14,4,16,24,3,18,34,7,24,18,12,27,33,33,15,1,3,6,9,14,22,5,29,7,10,,6,19,6,23,44,1,8,21,16,1,2,3,5,8,21,12,2,18,2,6,4,14,5,10,9,19,3,3,2,7,,2,8,1,1,1,2,7,14,2,12,13,6,3,3,3,6,4,1,6,2,3,2,8,3,11,2,11,16,3,1,6,4,23,14,6,17,20,1,16,1,1,8,7,2,,11,1,1,3,4,2,7,5,5,4,1,4,4,11,7,3,4,7,6,1,5,2,10,8,9,4,,15,1,5,2,1,4,,7,3,7,5,2,1,1,1,1,9,17,3,1,3,20,1,3,4,6,1,,,1,2,2,18,3,,4,3,3,,3,4,14,6,2,6,3,6,5,6,1,1,2,16,3,1,17,29,9,17,,4,5,9,8,11,,2,9,,4,7,1,,11,5,,2,5,2,4,8,2,2,13,4,2,3,1,8,,3,,2,2,4,11,1,1,3,1,12,1,4,1,4,6,5,2,3,1,,5,3,2,2,3,1,1,2,8,2,5,1,5,4,5,,5,1,1,2,2,2,,,,7,2,2,2,4,8,3,1,12,,6,,1,,1,5,1,1,7,5,6,,4,,11,7,2,5,2,3,1,1,,2,1,2,,2,12,5,1,,1,9,3,2,1,1,2,1,1,,6,1,4,4,,2,,2,4,,2,9,,1,3,2,4,,4,2,1,,1,3,1,2,2,1,,2,3,1,3,1,,1,,5,1,1,2,5,6,1,1,6,,5,11,1,5,2,,1,1,,3,1,,1,1,5,,4,1,,1,2,1,1,,1,,,,1,3,,3,1,1,2,1,1,1,,1,1,,,1,2,2,1,4,1,,,2,,6,4,1,1,,2,,3,,5,2,,2,,,,,1,2,,1,,1,,3,,1,,,1,3,,,1,1,2,2,2,,1,,1,1,1,2,1,3,,1,1,1,1,2,1,1,1,1,,1,,3,1,,1,,,,2,,3,,3,2,,1,1,1,2,1,1,,,1,1,,1,1,1,,,1,,1,1,,1,,1,,1,,,2,1,,1,,1,1,,1,,1,,1,,1,1,,1,2,1,,,,1,,1,,1,,,,1,,2,1,1,2,1,,3,,,,1,,,1,,1,,,1,,1,,,1,,,1,,1,,1,,,,,,,1,1,,,,,1,,,1,,1,,,,1,,,,,1,,,1,,,,,,,1,,,,,1,,,,,,,1,,,,,,,1,,,,,,1,,,,,1,,,,,1,,,,,,,1,,,,,,,,1,,,,,1,,,,,,,1,,,,,,,1,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":.7970623620259555,"LSB":.9679804123301871,"FSB":.23395529224552236,"HSB":3.079663955125684,"SFS":6.086831934739122,"LSS":1.602413549829793,"FSS":.7403148786605416,"HSS":5.586185383405848,"RED":5.174586996066283,"RED-WEAK":.4695431702234547,"RED-SFS":1.1501903381835263,"RED-NML":3.503981776864525,"ALT-SFS":4.540368198742444,"2RL-SFB":7.177717283867773,"3RL-SFB":2.0339616276771126,"FLW":79.85906450460385,"HLD":7.017284067384384,"FLD":18.28557720442269,"RLD":29.14516694620592,"POH":6.256203930511403},"iqrs":{"SFB":.3470892041035707,"LSB":.7427375844180139,"FSB":.27034264328480406,"HSB":1.7965613953267883,"SFS":1.3108760271823607,"LSS":1.0921548748882366,"FSS":.5283040768099356,"HSS":2.061347111919578,"RED":3.283900418399418,"RED-WEAK":.3739660166090242,"RED-SFS":1.1010415552053279,"RED-NML":2.4909909011275198,"ALT-SFS":1.6462121885354568,"2RL-SFB":1.334997016614465,"3RL-SFB":1.669426373853573,"FLW":2.928433205715777,"HLD":7.078480258003815,"FLD":6.871963146961628,"RLD":8.532160756739302,"POH":3.431642703882763}}},"words":layoutAnalysisCorpusTable(`the to you is it of in was that for we have on are and your he me be with at not do will can my as what his if there all by don from like up had has him go out her would how our no this were time an please so but about when get she should one more come must good ll very man take tom did may they people could make been some any see english know than let way much going day us off many why school now new or just home better long where such who before into too say want money made rain think last got here work give well boy little over put down book bus old hard only soon after house went two am help which tell their came mary something because room look back re ve life party great other doctor cannot every students never problem first girl mr left nothing door didn keep matter always away bill lot right bad meeting station again anything train need thing best speak car does cold once read most even news without won true place still fire often year them took night days mind another said world years leave play each late story summer while feel being try company through used its live use water around smoking find plan three game those against lost mother call buy teacher really turn yourself few study bob enough everyone stop things eat found easy yet heard love stay told father done idea open hear japanese walk far job then difficult air music next quite tomorrow wrong sky tv weather case children beautiful doesn week ask began city sure everything books ever having high own person bed called family hurry town food kind end ten able seen talk today young business friends japan name big country getting table mike almost class dark everybody hand learn met saw during face run coming couldn student five london drink gave language looks foreign river same since looking small team television these word between happened happy hotel might sea broke possible start tennis vacation change care comes raining york large makes desk fast hope minutes pay seems until war hours meet store yesterday answer baby order playing set under already milk ran wish caught looked near short accident advice cut free health isn question show white write alone important speaking whole words believe early part street success wait abroad fell pass shall yen nice someone whether across catch doing gone tried child living mistake others thought tree truth turned arrived asked started bring finally friend making number behind finished goes radio rest tired understand afraid airport fish rich sick sleep along bank brought french haven nancy parents strong become distance dog felt full himself longer point remember tony watch whatever drive hot light medicine mine outside price cat myself patient rains sight sometimes office ought shoes times clear committee kyoto letter miss ship brown clock decided forward happen information poor road taxi wife chance heart hour ill less men account boys mistakes rather send half knew moment movie passed taken wanted working also baseball bought hill impossible interesting morning smoke though together wind break careful carry dollars enjoy king known mean plane present reading solve stand stopped swim above agree death line shop trip ago became bridge driver flowers fun hold kept lives nobody red science strange sun surprise worth wouldn both died eyes fine finish island past ready side cost danger glad head heavy month talking wants woman among dinner failed fall hit noise paris picture report son succeed taking telephone tokyo waiting watching age deal generally held means piano seeing takes trouble village angry box course easily either front girls homework lose subject brother coffee different europe expensive future pretty sound usually check else secret slowly sorry surprised touch travel visit begin close dictionary famous problems salt several test traffic trying examination fact forget given mayuko phone running says second win wine women boat busy dress follow garden hands knows law necessary opinion return snow speech tall umbrella upon written anyone ball concert earth hair however lend swimming wonder alive choose countries dead due four glass john learned married popular six stood window yes education foolish hearing lie likes move paper sense worked beer blue france hall learning offer quickly thank top view wasn advised birds building cake doctors england exam lived none rate reason result rules seat visited whichever asleep bag bird bread closed cry die drinking experience eye fool general harder holiday police rainy round sister speaks spoken unless ahead bear beyond bit cars church clean clothes couple dangerous dream driving drop effort least lunch paid park pen power proposal questions sit accept black broken college computer difference fail happens hospital houses instead listen meg real roof shouldn stock stomach sunday bell betty careless certain completely evening expect expected feeling members peter rule save saying situation stayed storm studied succeeded tea thinking america apple arrive audience begins built crying doubt eating fly hardly later master piece professor tears till trees act address aren common exercise express fruit gets history lady leaves loss prices runs seem spent standing step studying winter butter cause clouds decision ended filled fishing flight gold grew joy missed oh picnic practice president public quiet reached sad suddenly theory within changed classroom dance dogs efforts excuse flower friday helen lay managed market moved opened pain pleasant post prefer serious service sleeping waste advantage attend attention blame burst earthquake foot ground helped holidays horse itself join killed lack library moon mountain movies peace prize seemed smell spread sweet ticket walked worry birthday carried cup earlier except flying happiness human knife mail minute novel passport plans prevented safe sat sent sooner sort sports terrible thanks wall wet wise according american anywhere art behavior charge crowded empty exactly favor grow hello ideas knowing lake land likely machine pick sitting stars states united weight animals bicycle bite brian caused climate effect explain fair glasses hungry ice interest interested`,`-15335,7454,1228,1739,732,68,392,1372,125,39,27,105,200,170,31,72,78,18,1,4,25,21,101,10,13,39,48,3,77,64,51,117,36,15,31,7,2,18,38,,7,17,10,12,20,7,1,2,6,13,6,1,17,41,5,4,3,37,,8,2,17,8,6,1,,18,9,8,39,5,2,5,7,9,10,3,13,,4,4,,8,1,5,6,5,,2,1,,2,3,7,1,1,2,3,1,1,1,6,3,1,2,1,,6,3,2,,2,4,,1,1,3,5,,5,7,1,10,1,,4,4,,2,,1,3,4,1,,5,1,2,2,2,3,4,1,1,,1,4,2,2,2,1,3,1,,2,,2,,,3,,1,2,,3,1,,,2,,2,,,1,,,1,1,1,2,2,1,3,3,1,1,1,5,,3,1,1,1,1,,,1,1,1,1,1,2,,,1,1,,1,,1,,,1,1,,1,,,2,,,1,2,,1,2,1,2,1,1,,2,2,1,,1,,,1,,2,,,,,1,,2,,1,,,,2,1,,,1,,,1,,,1,1,,,,,,1,,,2,,1,,,1,,1,,2,1,,,,,,1,,,,,1,,1,,1,,,,,1,,,,1,,,,1,1,,,,,,,,1,,,1,,,1,,1,,,,1,,,,1,,,,,,1,,,,,,2,,,,,1,1,,,,1,,1,,,,,,,,1,,,,1,,,,,,1,,,,1,1,,,1,,,,,,,,,,1,,,,,1,,,,,,1,,,,,1,,,1,,,,,1,,,,,,,,1,,,1,,,,,1,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,1,,,,1,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,`)};
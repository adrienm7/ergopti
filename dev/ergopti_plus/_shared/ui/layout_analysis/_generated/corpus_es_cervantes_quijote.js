function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`es_cervantes_quijote`]={"chars":layoutAnalysisCorpusTable([`01234567 eaosnrlduitcm,pqybhvgíjó.fáé—z;ñSQD:APCEYúLMT?¿N'!¡RVFBHOGI»xX"JZÉ-Uü()«ÁÍÚÓïW]ùÑà`],`-2,-6,7,,-1,1,-3,3,-354683,132716,29241,38675,30814,14789,7586,12345,2695,7134,930,16521,2899,14657,3405,6396,3908,6099,72,4171,2195,437,4535,1969,1271,1012,1064,12,32,181,498,1623,530,973,563,613,76,151,176,143,146,92,67,91,25,146,50,1,190,65,11,8,14,112,83,1,95,18,13,4,55,84,32,8,45,3,4,5,19,1,27,,5,20,23,7,2,1,2,,,1,`),"bigrams":layoutAnalysisCorpusTable([`11111266eao s,udee n qe o   l draa  oaesyronrcltatsl nrltiand op camd clhtsmiuanspsmbcsnmíscrcuveojha pteiaioión iv e;iibii o.gi ggsrlppnouu—ueu emioiz tbbsáQieñmaSryónvrmv dírg fhoeu ojeéuainarpebmrac anbhrebssvédrdeila urñjralu ryáafyázafrdbn eaiaéonlp au —m—fsre:st  c—o j uol nréguDeoh CtlgeliíldYczzúlouyrleufM in?enNP oógEí oasuírordofneolrueDuuPTínsaéíEaécR !óD áóedig' oAuiDLrsYAaCdetaE PatonatrrPguSvSd Aíóez napYuLsMánás¿Lsl—enúgco¿lljbAsríeafsiFihmcV—TTH se syzñnlFsLCoáíáLoyáboBsRo.MnVdidgzlé hs¡Té'OAGuo búmpB—GSl Meá!¡z  PvhlrBYiuanZgAHu ááü lreCSI AjAIjñ¡É—mpranó JASlDcdgAfsMVeXéCvvA¡NRhxííBpéíúGeC¿ú V¿úfpxzcVg CHOnú.FNe»¿é DrElrITj¿íFnAPáTUXorzíñV¿p»íGió)-íAHnnBV¿"C?AGLThs¡¡ñOOilsyz¿É OXBa¿áí—"At¡éDIVZ¡¡¿EHxééí'?AFe'ERSjoíúFLMdoz¿Áó(DLXXos¡ééíñóú''Lsx¡BMOPaabdr¿¿¿ááDNuz»¿¿á!EEFITdnoz¡¿í-JLNen¡»»¿¿ñó''CFIo¡¡»é—— "'''CQahimyy»¿íú!.AAAAILNNRRUellln¡¡»á)CEGHIJJOOOael»áú'(?ACCCIOPdefltuxx¡¡«»¿áó—'(AAAEHLOOPSbs¡«»éóú—""''ACIINPSUae¡.AABBDEJLMOOPRRRSSUdfhlstuxxy¡»»»Éééíóóóú— """'')-EEILNORRSUcddr¡«»¿Úáééíñó——— !"""''AADEHHIJOSSSTTTUYdgijlruxy¡¡¡«»——— """''-AADEGGHIIIILLMNPVVadmmnsyzzz¡««»»»¿¿ÁÁÍÍÍáááíóóóü—!"""((((,--..?ABBCDDEEEEEEGILLNNNNOPTUZcdhilppruxyzz¡¡¡«»»ÁÓáéééóúü——   """""''''''''(())--.:?ABCCDDEEEEFFGIIIILMOOPRRRRRSTTTUUWYYZZbchiiiiiijjmnorstuuxxy¡¡«««»¿¿¿¿¿ÁÉÓááééííïóúúú————    !!!!!""""""""""""""''''(((((((),,,,,,----------........00344567??AABBBBBBBCCCCCCDDEEEEEEEEFFGGGHIIIIIIIIJJLLLMMMNNNNNOOOOOOPPPRRRRRSSSTTTUUUUUVVXXYZabbcdddeffgiilllmmmmoooprrsssttttuuxyyyzzz¡¡¡¡¡¡««««««««««»»»»»¿¿¿¿¿¿¿¿¿¿¿¿¿¿ÁÁÁÉÉÍÍÑÚàáááéííïïóóóóùùúúúúúú———————`,`04567301   d  eense lurasscqapoansymnrle  rteo elatotooeoeddah,onabeivilaraonn,aia,aaeuciaohiuiecmoomoei,dc ts erjibd ocrrafd aóuouptiruila  sgrgmugcmaSuiecsulñoátadonsarpoQ  mriue.td—baj c.tgqciaub,grDz,liíví.íulrsuzbguélqaeáñuéPl,nyia opaníozAb;évn;utljjyC,íremé. ;áMYídy¿uLb:vEíusemip—uTaómio,v,í, óó ndjíebc—vra¡zq ;foaRzlússNphógnóvgógovyfávtieqjeod.éironeiloF soBrmféfó'Vínppuozd, :omeíílGo—é?rfúp.unziíeáHlt,:cá;?íoáa?iimbfQu:ó;íó lt!qpbóésn;rq!lgqeu óái.reaílx'!u,ejziqeuqggtlhólóiavee.olevñ.áásdzíhOa,.hmrññZáséóe:auéOe?,,AgIJrááffia,fúéoüheoXcmeÉq:!loI"pir.éíospúújo::úuqí.íé;écíáuuóXmiéódViiócjcoájmluáóCb(oN,átpncaí«eiyúm»ruh—ccUE? ;úniáPfuágidunI'—ueiIpéEziár,,:yí?—uáE.r;boAú,—BMó rxh'éqelÁtVl'nqlq,u Cgag.aDPArotat;¡'Na- xuóía.poiál)mdl;qéI.Lo"Epvbuct,S baNrANl"-s?!HYhepO -;ATaz'LaébE:!-.TS!.eXauhQ CDVá.P¿HlV"SmP.aló;;NYAU)é- !.Ys?v;,,CDSXVCeOaI'!?rnHcD. ámAéJOaTfla"—TydMp,fIOéC,ú!)éjc, iYaDLtjtcTyMRtRALSsééj)vES;frN DDELhLtáRIrééq!Bú.AÉgoOIRvíAEGOáL'óú:ú,ó,m;L.HNM?bq?bdcy1Nt¡AH;;NuAETB.I c.q—'pAVyb;:e—égSs¡Ú"SVcLÉPñáSOáNúCACEAOéRehm;úú"heáGJeYFLP¿ÍaeÉC—:vzIcOeuOdms.áOAAéí»n,n's::b—gHSMRÉlvnrSbt!uñppv—it:CEMaclnqEY'?:TCO UóCPYbpvéÓTóDEIZGUUlAúú!.'cs)x;ú!pFdtLBÍfNv"ozjjéAC,.W?QTms?GQVan»Áds.—S¡")"UéRUAÍATjtEílDMSlCícít ,LRÓúIRáDEa.O,uú r':hyù— ü!)éü]..;.omblMPTQGIObfmnL'?fñ'ieñ.yzDTYg!2»ñ.?M»—'AHIYbdhjlnqv¿:BJpLPTemtv:.cesv—!?ADLMNPs¿);BCPaly,4  ..  .».G,EILRUÉ!,.;TúÁï,BDEGMVÑUúIRUI BEPQTrÁAáUÍéUéú,GOÍéELObmxOSóTUáíúDTc:ÍíAGNQtAE eéexdtm)js» ïï!?"n».;mqx»á.yà-jr!;ï—!:h?lt?eljnszÁÉBCFNRVehlÉ,JO¡¿"BFJLMijmouÉÚéLNvJrNnOs :fo!-vaó!"-i ,"-?afh(BEQVeo`],`-1,,,-3,3,,,-1,-65746,13885,4505,9028,569,362,200,3276,447,1203,1282,655,194,169,2675,627,943,429,2244,17,19,1402,232,172,60,599,1248,663,473,583,466,548,181,668,206,145,27,66,8,31,659,413,113,804,139,93,109,130,137,49,168,717,358,152,868,4,152,60,21,82,1,268,535,68,153,450,153,10,274,142,50,202,17,47,5,33,492,128,129,24,166,153,92,23,32,119,192,87,96,112,14,111,73,201,110,70,28,84,35,49,18,8,70,13,109,19,9,76,162,44,150,19,1,28,60,16,100,154,3,17,7,24,79,7,118,19,41,2,53,108,29,85,27,11,44,58,6,54,36,46,23,17,33,49,20,31,64,65,19,11,137,47,10,33,2,14,23,5,42,19,7,9,39,18,40,33,14,11,19,50,20,22,,8,18,15,9,6,4,36,5,6,61,3,111,8,10,36,15,49,10,25,22,3,13,1,5,,1,11,5,21,23,8,8,9,2,29,10,9,15,5,4,25,6,28,1,3,11,1,2,4,1,15,1,3,16,13,34,3,26,4,1,2,2,3,21,,25,,15,10,3,41,12,68,5,3,11,6,11,14,6,1,64,1,16,4,4,8,3,13,1,8,1,1,2,2,2,1,10,22,8,7,23,6,9,10,1,5,2,12,5,17,6,1,5,,5,10,34,1,13,6,2,8,3,3,4,7,1,1,3,9,18,1,1,6,,1,11,10,2,6,13,29,3,1,5,2,3,1,2,7,6,9,2,2,2,1,4,1,7,,4,3,7,5,8,1,1,,2,1,4,4,3,,1,4,,5,3,4,1,19,6,3,,7,1,4,2,4,1,,4,3,2,5,15,,2,4,,2,1,1,5,,9,4,1,3,1,3,14,2,,,3,7,3,1,3,1,2,2,2,4,2,3,,5,,2,,1,1,2,4,2,2,8,,3,1,1,3,2,,1,,1,1,2,,1,3,,2,8,2,3,2,2,6,2,1,,1,,1,2,,,1,2,,2,,1,1,,2,1,1,3,,4,1,,,1,,1,1,1,1,1,1,,1,,1,3,,1,4,1,,2,,1,,1,,2,1,1,4,1,,,6,,1,,,,2,,1,,3,,1,2,1,,,2,,3,,1,,,1,,,,1,,1,1,,,,2,,,1,,,,1,,1,,1,1,,1,,,,1,,,2,1,,1,1,,,1,,,,1,,,1,,,1,,,1,1,1,,,1,,,,1,,,1,,,1,,1,,,1,,1,,,,1,1,1,,,,,1,,1,,1,1,,,,1,,,,1,3,,1,,,2,,,1,,,,,,,1,,,1,,,1,,,,,1,,1,,,1,,1,,,,,,1,,1,,,1,,,1,,1,1,,,,1,,,1,,1,,,,,,,,,,1,,,,,,,,,1,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`11666 q udo  l e aeo  ee  do enerassac   o,lsee oieaepn o n teolleal    ata ,iaeraaudacse tnara,cpdoi  en,alneíoemod  ead eeasamntl,ss atass aeosr  tedq n,oa oteeon onos hsQscoSausdrmm p icue ,ne urj,oaenloatreivasoárvupunimdymrrues nsnensp;serbenrtñafsych s yymroesin abusdleogliejdbt cttnn, to,lt obresbgadccvmnundciór n ligrn ihaedsotaipc ra u aarsalacibdraodheit tn ie csaad srennouyaobyancy oia i  yseuiuaccl ealmburropstvéiraaap actcrulsdsu ea n—  —iom t illtmrrseopzrs ym aaríe eogrs a yd beamhcedór lntanrm  yeeno—,epaueqysee ehsi noesocnsoecsad, eiócna esgm eeru eeómssdl ndracsaaebnvcaal,osy,aplmceacpmiaver paielsemrceaaaccoon acímloas ;llyrígiulsrdalensnoa oeolo rderhipi norralhlucr ailhm ve.ejrso dhuooo,nrgieeordoilsnm;rrnas aaodeisssd nbúingipuá orlhlo rtbnlq atarmnirDjlniieucimopiniseirnarltiohorgmríeosugine lmoému d jsés eirucnnosvadpNtt aedc dderaós mouavófrinsuzijsiotbmtyiaáólsrsnmnoehauorabouar cdlhaaiu ag.bo suuapv.za hiuirmeéeuatagnst a,trogam ae hoieasdlrfilouveeemuhjuy lpefirsplzz laeortuunsvaruorvnPí.estp ha elrs lnatvabcnauagoyamnimpae grrñin tacnhruabhíbeinvmrvesaprspruioersu  afeopEas inmzaaea iiulrstmoio—bnpYrssadruío  cfruvacimt.hlugtgm dciPbfiórDaablui gmdtvailn—ablré—  drrtzó rs,jyzcl— efln aagjré  euñailllnorae.nr coycdeosadi  ghlnraclilo,mnpr—iudr—irscor oorstyov almubemlPaáaah ;deeppttainorgñ,cnué dó PesuEdgjuábeildimoruyDgruu— ei cde  eeóelrtvírveosóbz Cc.dníí aiéMaiorñbemunnj jlñiilsnsuyenáóRin¿ elEeoCdivéíjn eiprsceiprtuí—iiosDaehilor alriCsctyprucentv—,ccdoruuertzí—brgjtuyys noréóouav  hjrsv¿   cceiibeeorrvbmdcrtvbocen  inptsaeilp rubehhijuaoranuyeiuefiii  Ymdeiilss STbcddnaabdemruabdgiéenejp Adr aelv.aftu aelnprot—  ;?adehrQelnooóellsuudehmnícejostaapíagiimrtíñ ;Adeoée  acdnosu.ddfy .QadorrLcdooosu Sabeinosí :FioorsíaddgATamzdeimnnoprsé.eiilno;eefily adeilosvCcdlnruzé abdmllrrtuuáíabefs  bcdirssóEinnnrr;?Ljr ddeev—afptMMbefsuuuiinsá aadaeuu Pcerv  !glu Yafgiiioopprrtaglouñdgilmnráimuéícellnr ,Dbiluéñbeilnzaotuá,,enrss eijmnpzalmrrs  ahjllmyóó'gimp¡Paeeefimyáá Lccgjsz .eeiuéehnoopstzgnorrzéabgiiopsyy Laeilossáñó,amtuó—   beefiilnrá ;Thilmnstt—aaehilmsvéACainueeegnostuuu—Ddellln—  aelloortá:afpst!MTabdddiilmntuaainnrrssy bossvéBaeejl!opváéó  ccehiiloopz .Eioopprvvzzáéíñ ,.abcgilnnoorrrruuí 'aeijlnuOaeghlnnnooááááíííó Zcdiilllmoooví.;Failnootvz ,Cddhrt ..aeehllnprsacellnorsuuuy IYaabdefinosá   DMdfjnnoprruññ Ydefp¡—   aaaeefgmnoruuuuy  efrv— aeillnptéíí AACdfgghllorrrsstuabeeilmorrsu—  aadgjmrstzééóLLaabbccegnoorí   aabddeijloprrs cdeglsuv .Veehilnorty ccdddeiillnoorrtuÉáé BalnnuuuuvzVaeeiiooprssstuvíí   Lafnnoprstí?Aaaceeilmnotíííí :;aaegooorrsstuuxá:RYcdesuu    ?AMYddjlmnppstu¿í——Ybeeeinnortvvyá   Paaabjmnnopppsstááéí :Nbcdghinnorrrssttuíú   AFIdeehilnooptuzzóú  ERbddghiioorsááéééí  acddeeiilnnoppstvvyzóú  CTabcefgghhllnprruuv ::Baaacdefjlorrruuz  ACDScdfgorttvváíó.:BLRYacceilllmnooooorsuáú:eeeeiijmnpptuv    CHTYacdflllllmnrrrtuux¿ ;JMSVaccdefijlllnrrrá   !APTbcdghhhilnoooráó    Yabeeefflmorrsuuuzzé .:FHaaaadddegooorruuá.:LLaceiilnopt—   ,CEEGTVYaabbceeegllmmoorssttvá— DFaabccddeeeeilllllnrrrstuéú    Sbeejmmnnoorrsstzzü  :DGRVaaaccddefimnrssstyéé— ).:Gdeehilnprrrrsstuuvvvíííñó :ACDaabdegggijlmnnnnoppsstzáñó .HLRbcceeeefgghhiiiirrrsuyyéééíóó  :;BCLNOTTaaccegghhlllmmnnopprrssstuuuvzé—    ,;?BBHMSTVbdeeeeiijlmnnnooprrsstttzzzí  MMVYaaccdeeeffghilllmmnoooooooruvvy¿ééó      ;ABCGMSaabbcffffhiijjllnorrstuv¡¿áááéééíñ———   ADGaaacddgiiilllnnprrrrrsttuuyyzz¿áí?DDDGIINOPVYaaaaaabeeeeeggiijloorrrssttuuvz¡éééíóú    "BEVXaaaaaadegjjllmnooooprrrsuuuvzzíññú   '??HRSVabcccddddddeeeehijllmmmmnoopprrrsssuuáááééííóóú    !'AEMPRSSSYaaaabcddeeeeffffghijllllmnnnnnoorsttuzz¡Ééíí  ;AAACDDHOSXZaaccdddeeghhhiiijllmnnnnnnoprrsstuuuuuuyz»¿é   !(?ADDLLMMTTXXaaaaacccdeefggghiiiimmnnnoooprrrssstuzzzz¿Ááóóóóóúú       '',?CDEHLMMNSSYaaaabccdeeeffglllmnnnooprrrsssuuuuvyy¡ááááéééíóúú            :?AAADEGSVVaaaabbcccdeeggghiiijllmnnnnnooooprtttttuxyáááéúú    ',.AEMaabbceeeeffffhiiiiiillllmnnnooorrrrrrssssuvyyyzz¡¿¿áááííííúü     !",.;;AAFGGLOTXXaaaacdddeefgghhiiiiiiijllmmmnnnnnoooprrrstuuuuvvzz¡áááééííóú———   ,ACEEEFGIMPPSTVYYaaaaabbcdddeeffggghiiiiiiiijlllllmnnnooooooopppprrrrrrrrsssttuuuvvy¡áííñññóúú—            '',.??AAACCNRVaaaabbbcdeefggghhhhiiiilllmnnoopppprrrssttuuuyz¿¿éíñ—   "''''.:;AAAAADDHILMNSSSSTUUaaaaaaabccccdddeeeiiiiijjlllllmmmnooooopprrrssssssssstuuuvvvyy»ááéééííññóóóú———         ,::AAAAACDHIIMMMNOPPQSSTTVYYaaaaaabbcccddddeeeeefghhhhiiiijjlllllmmnnnnooppppprrsssssttttuuuuuvyzz¡¿¿¿áéééííññóó—         !!....;;ACFGIJJNOORSUaaaaaabbbbbccccddeegiiijllllllllmmnnnnnnopprrrrsssssssttuuuuvvvvyzz¡¡¡»¿áááááéíííóó             !!'',:?AAACDEEFHHHHIIPPRRRSSSVXYYaaaaaaaaaaaaaabccccddeeeeeeeeeeeffffgghhhhiiiiiiijjjjllllllllllllmmnnnooooooppprrrssssstttttuuuuuuuuvvvxyyzz¡¡¿ééíííñññóúú—           '?AAAAAAAACCCDDEGLLMOOPPPRTTUVVaaaabbbbbbbcccdddddeeeeeeeegggghhhhiiiiiiiiiijjjjjllllllmmnnnnnoooooooppppprrrrrrsssssssstttuuuuuuuvyyzzz¡¡¡»»»¿¿ááááééééééééíííííñóóóóúúü———              !''((,,.?AAACCCDGIMNOPSSTXXXaaaaaabbccccccddeeeeeeeefffhhhiiiiijlllllmmmmmnnnnnnoooooopprrrrrrrssssssssssssstttttuuuuvvvvyyz¡¡»¿¿¿ááéééééíííííííñóóóü————             !!''..:?AAAAAAAACCCDDDDEFFGGHIIJJLLLMMMOORRRSSTTTVVXXYaaaaaaaabbccccccdddeeeeeeeeeeeeeeeffgggggghhhhhhiiiiiiiijjjjjjjllllllllllllmmmmmmnnnnnooooooooooooooprrrrrsssssssttuuuuuuuuuvvxxxyyyyyzzz¡¡¡¡«»¿¿ÉÉááááééííííííóóóúúú—                !!''')::?AAAABBCCDDFFGHHHJLLLLMMMOOOPRRRSSTTTUaaaaabbcccccddddddddeeeeeeeeeeeffgghhhhhhhiiiiiiiiiijjjjlllllmnnnnnnnoooooooooppppprrrrrrrrrrrrrrssttttttttttttuuuuuuuvvvvvyyzzzzzzz¡¡¡¡¡»»¿¿¿Úááááéééíííííííííññóóóú                    "''''''''',,,.:;;?AAAAAAAAAAABBBBCCCCCCDDDDDEEFGHHHHJJLLLLLLMMMNNNOOPPPPPPQRRSSTVVXYYYaaaaaaaaaaabbbbbbbbcccddddddeeeeeeffgggggghhhhhhiiiiiiiiiiijjjjjjllllllllllllllmmmmmmmnnnnnnoooooooooooopppppppprrrrrrrrrsssttttttttttuuuuuuuuuuuuvvvvvvxyyyyyz¡¡¡¡¡¡«»»»»¿¿¿¿¿¿ÉÉáááééééííííííñññóóóóúúú——                                     !!"''''''''':::::;;?AAAAAAAAAAABBBBCCDDDEEEEEEEFFGHHJLLLLLLMMMNNNOOOPPPPPRRRRSTTUUVVVVYYaaaaaaaaaaaaaaabbbbbbbccccccccccdddddddddddeeeeeeeeeeeeeeeeeeeeffffffggggggggghhhhhiiiiiiiiiiiiiiiiiijjjjjllllllllllmmmmmmmmnnnnnnnnnnooooooooooooooopppppppppprrrrrrrrrrsssssssssssssstttttttuuuuuuuuuuuuuuvvvxxyyyyyyyyyyyyzzzzzzz¡¡¡¡¡¡««»»»»»¿¿¿¿ÍÍááááááááááááééééééééííííññññññóóóóóóóóúúüü———                          !!!"""""""'''''''''''((),,,,,,,-..::::::;??AAAAAAAAAAAAAABBCCCCCCCDDDDEEEEEEEFFFGGGGGHHHHHHIIIJJJLLLLLLLLLLLLLLMMMMNNNNNNNNOOOOPPPPRRRRRSSSSSSTTTTTTTTUUUVVVVVVVVYZaaaaaaaaaaaaaaaaaaabbbbbbbccccccddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffgggggggghhhhhhhhhhiiiiiiiiiiiiiiiiiijjjjjjjlllllllllllllllllmmmmmnnnnnnnnnnnnnnnnooooooooooooopppppqrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssttttttuuuuuuuuuuuuuuuuuuuvvvvvvvvvxxxyyyyzzzzzz¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡«««»»»»»»»»»»»»»¿¿¿¿¿¿¿¿¿¿¿ÁÁÁÍáááááááááááááééééééééééééíííííííííññññññññóóóóóóóúúúúúúú————————                                                                  """"""""""""""'''''''''''''''''''''''''(((),,,,--.....:::;???AAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBCCCCCCCCCCCCCDDDDDDDDDDEEEEEEEEEEEEFFFFFFFGGGGGGGGGHHHHHIIIIIIIIJLLLLLLLLLLLLLLLMMMMMMMMMMNNNNNOOOOOOOOOOOOPPPPPPPPPPPPPPRRRRRRRRRRRRRSSSSSSSSTTTTTTTTTTUUUUVVVVVWXYYYZZaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbcccccccccccdddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffggggggggghhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjjjlllllllllllllllllllmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooppppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssstttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvxxxxxxxxxxyyyyyyyyyzzzzzzzzz¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡«««»»»»»»»»»»»»»»»»»»»¿¿¿¿¿¿¿¿¿¿¿¿¿ÁÉÉÓááááááááááááéééééééééééééééééééíííííííííííííííííïñññññóóóóóóóóóóúúúúúúúúúúúúüü—————                                                                                                                                !!!!!!!!!!!""""""""""""""""""""""""""""""""""""''''''''''''''''''''''''''''''''''''''''''''''''(((((((((((((()))))))))),,,,,,,,,,,,,-------------..................001111123467:::::::::;;;;;;;????????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFFFFFFFGGGGGGGGGGGHHHHHHHHHHHHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJJJJJJJJJJJLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPQRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTUUUUUUUUUUUUVVVVVVVVVVVVVVVXXYYYYYYZZZZZZZZZaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbcccccccccccccccccccccccccccccccccccccccccdddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjjjjjjjjjjjjjjjjlllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppppppppqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvvvvxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡«««««««««««««««««««««»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»»¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿ÁÁÁÁÁÁÉÉÍÍÍÑÚàááááááááááááááááááááááááááááááááááéééééééééééééééééééééééééééííííííííííííííííííííííííííííííííííïïññññññññññññññññóóóóóóóóóóóóóóóóóóóóóùùúúúúúúúúúúúúúúúúúúúúúúúüüüüüüüü—————————————————————————————————————————`,`66011duqeesylacnesl,ses eaonlnosa,e, ophn  o   sre drotm cdpe  eo,balsadnrnd j re reenhtrco  o  oao evu    lt a  o omt lem sltnetal  up e   t nstorpalauma nrtto sm p c  va u a ade aeáeseSduinQ o snoo d  d rsresóe   saerue dai oa nñim    ceo ec rnd eoqua eofiy oe tstodl aeooes olnroeieniao   tis eaa í,rpar iahui,i aicnao h ruqtbsabcieromnretarvedcdí l moóeetlsaararaaeaecai cromuonie e,bnr n i vnoshnyé trcgaseaaan; bundc;r eillarm aglooaia ciasorsdz,e—rémahabsaeuitsarbea pi ubb. a pn.ar ldtaíaajsiau a  m aancaov— vncrd dr ngu ;zdnmoatfa   duoirloíre lrm itmag uac m écsg aooaeauee iabudaíoe li m.  rigialnropr inájo cr onamrdtcñaíls yreaias pD  ,  ,agnaolozojst llacrnashi,taenanftnneseo sairdo aenir lom  reedccm qdoc mreinm moi ei cugrvriancec aslncgeeaind taa ri ul iuCneréaea ie  ctrnumunoa mi;gialioa yoriúeeac eeanargtilnudgooaonícsmryiagsaasiloaiMrñieYir eñ  Pe dro ia  acaaoisroruó  mnni ligp  tebb—alamqtmahulot slaya r ru ízoa ójaa gbterid ráso aiNg irjuroodtaosasncausosícia  líeaoj b a.a meeuaosvz cni steeh slai ad —éeuEotbsiitP clrodauenalut ypi ougnRa aaldTecaeielpai er  aoainarerieoebdzaovbo isbenvag iaarybjndeciepip n  usu,dim eidscfoóa ée olau u iaouiAil eirlmcugjlclopuu oigzgo so es DLoáeáosev  a oa  siemaD loaesdrtsarnegiivopo i Dir oumdeuójjoóivsócuoltr beli sbab b  óldénnoeio aoddp ojí utsmuit empaiiircedlio har culao e lmray egdma í z  eooiv fgvEaufPovv dmbui gis: ,eóioi r; aSgslacjntoecam.suPacabnuivuy drilog Qeadsbla re  eiSyra dorbu oat eríuo ni abuCbietaauueic erfie; aurbinrmoea  aáreeeeouAa?e  bt:ii¿aooóíqEYfai  vo lmaiieeiuaúolfiaou¿eeoioncaeaLpaagaasaatnamz  qr aeafrLboaamqv uóeioiieidp—arbeimli rr tg uoosr spe o sirscr eví;jo.MY  piaunubousv lag:iáó ooa epun i bindaaéouuoa' nar— sAy uoagum erieF uvíbaootigpzqsae édso p í euqzae liol onb ebgp ifa e  vrs sz oyrri A i gedeiau liel, Tíoéoat oe tbo?uzaiTooi pé?c stcoóeg  aóeaoá so iaeraiilegairevaetfey ei miaabeeLá aeia ieanoztyluoóe eul arn óadi  ae ainavt.l oialé ararauonlud    fcdiessaósacíiaoríFVdiu piu n'o uiOep:acanua nMlaraaaaB oíól teo noooaogreoo,siielnlo óeulsná!aigo  zaas  HVga pieretorz eaatbmoau  ñ—u  enernasf tcdji ñóé br:eépeáíf Adfraeptíe  nuieí ar o  egtiuda dtcfmbe!e Rrrtui ibbzeb,sia,  GMaísaopae—acG semporaae a r a¡  róio e  líaauvips¡.ur,ullrh!nüeq aaln nnr  onBoo zóeozp  lin  ilgd  séoae uaoueea  úfpoiácrofvocouefaoiimaZ.a ca liros  Ct—iouue i a dreíT v eaopCLthll geuaih  eezoa¡—rze B nóiuzeas ralqluleioetr duiiázde otuositvp oáuyuouíutaádnnoobveioosnersinAcoeñiem— esceeí SuiaabiraS.ursoles—ei Dhó ;eíeóivf r:ióñs sHanego aííe escjfngleslnuípegnCegeseei ushrd mcsadnrpájlu   aJ   dséinpsuaeónác  o uoso yVhl¿ ha .reee eliifNj   aeoxpiiy iaóasP¡Érclriuoagleiraoibcrng ouc iiraomaceauoórglBNYniIo ?o eíszóao gs,M¿noeaíoídrsyafrslrsajúihovbnzñ  i uúaúeoeanbARóonua anáeóáíiagnppaG  afl—laglal buévz df iiíu uiyíuáii sl  oaioraeiaeftú:cfrs—tfmls rsvv tooóeuíeéAmp¿aer  auudovzáojcáíé rpCF uoaiseríyane ;a  av Aei paeráeauuábíd!giér SVXb ru!sxiáoarjruilzac o  ra cio ié á'nnioils  uupoaesiorio C¿¿ olsrai gíaoóavyl abimpeapáóal Aou dáaoáífhnrd.cdoótnpóíob mTcmvirnneié jjjou ue  eDN íreefgseiuéaañiúu mpua j A,  ronsiésilefré líereio rzo I laEbsoaoaouroéácovvpioiórnromn íeeielppr—ruóeoadnoadévn ucnrf sHU  eoouyaoh—io iuuí etaé enoímoltíidléaar GTr¿  ;eeaaeooeojrst eaio aspzt r'aaou aqc¡¿eiá imoíojnórír,reoubúédgmnrvygéeeéE smFGPVÉ— cleiau'laohaeelolñoéaouljmuóaáVn mqlmraa  qB¡¿lia ijaáíiorsaiíuérflooóhoé i o oc g eeíuIgitr. fglnsyl eopzio bacpr?iá veujruáA dmmlsAOr¡,usIX eeopr tóeáiuii etíeaoúaioíi g;aosADo' 'aoiatotááaaaeiépáíóoré ibeoá dleémv—aopce dm   t  nZ¡¡¿ 'cxueoouó fnr—iáeuderáaeríuece doíeeeiruhmtááíeooAljosRu dmrueieheVafgaleeilxuaoápuzaoáá  oos— ogiioedegnré nEPlAEX q biuAuaiuú.X  cezeeíágñearí  alvaa er greptu  eap  oupl    ;r  ILSTiv¡''  aeraeeiiae !cnurauádnxloíaeáoeeá re  a eo abli eN gln ln    (BHOs¡¿¿¿¿Áá  lnri aíiilmnyáéeeíanraoóu grucfe iisvlorrauaaiioateclsl  Dj¿ú,  m auñaeá  lraooui ablmt  aoueovmvíeivzáégloéño ao;aVeh rzaemnteEFHMi'.      oaolyiIX irzé  ódveeoeicddgmrseuíaoí ?agl .yi  peablrsoáaaMers n rn    LPp ueLaséubuiiaoo  lpzñ—oár:rumsaueilaaennnoosa  aéóácré  dghllauóúabdeeoóúaiáaacgíae Qraniióc p BCFLpp¡¿¿¿——'' »   dpauueidemruáóíe trooá eeianzóczóíglgiaoáógiá hio ag  Hppae Ff¿;''';   dgglyOéiVeáiooouinn dgilnzáeiré?ao gladáóóio cghéopóc)lnnseí!fá  cfglnouífisaií aE s dr:seo  nv  lFJcot¡¡¿ó   NcllnuoaXneeeCNaoUioarI   ".ftvaóeoé  al  'ozáo aeolnzáuá dfláouaaaú iaiiáá f !cc—iáóúegjtzaó  EAYcm lvbsae raDNOQRei¡á ;,...  lreaJOe  TieIdnrsssaeouíoooíaobdn fno  abmoróoócemooá uógnéé.abfhoóaoafsñaaáí  mACDCd bdnyt.co:s(CEHIJXe¡¡¿é—  'N     héEnnaaeionnrúoouaauiL a   abfhhlllnsñiiooreo acenpsstuziiruao   iefjlmpxeeióbfgiiiioopváuódfm .befíloouáéefiméeerué,bdemmryeoíaaóooBcarr!rraeun nc(CCMOov¡¡¡«'    MdhlrHróausaVaA,rloueErniojlnpejloouuetu uáéóadllsxzñaeié   abcdgjmnoosiuííóchiouépé gséí hjlrtyaotuá  ceáí  "egopáeuó -dnrríí !uáóDPVPT—CT  bj  acglss?clmne  fn me  d"CILNOOPSXgrué ''py    hpylorooCuáféeeaIIL)cdhtvalaehtuáéí aceflnraioááó fjnoi aboáaiouíafnoo—bbnrsíeí anoué—   "?aademoá—aoáíúarréaeáá agMqDDVdmp;glmn  eenrta mse   NAAAENPUVp¡¡«—  MS . ,CDRSglrúAaáeiiÉmelAuiLtuuAIeAIasvGeeIuauuaaIV   ?dlrtñesehiréí'aeaaefhjsyyzzñññóoéeiiior   aeueoopstxáiiuéééó !acciiozáéíaeeáéí !eeg    -?afjnrrsvraeitu )ceáí—eébijnnssáñaí,am ;eoo .gASTaDNPeMlggrt?smnooqs nn    "JOPefioz¡«¿ááí—  ''S;   llpt.rOiaialaaiéoLiiuaiiSrre.aeaáaeec-.dssaóailááeeioquuí !-.cdltyááiíaó  aouíí -dflllpééeeio ehvííagluzóó)?bcfnrsvuáííú'aceimnptuvéó— í,acouuuuáéííddnrééíeeuéí    aaooáBBEPmSYAScb  .marv !ffjllstáó .nl""""AEIUhhstyz¡«ÚáíúN ''DTYY¡É   !      PflmpruyñaeorIaahouaeiiílsioaaioaúXXllloiuáaao laaloooueoiéúeeX  eddennopzííúaeeioooíaeo  ahló".aftíaoinuuuáaaeeií    glnsstxaaioóó  ?aaeejjoosí—apuáééí afhuu  -bcipsssyñeilottuó giopuuáó  ? eooouuáéó  ccegjszééíeioáéóp .aaóaAAHPPVE ———APPasyss msprtt  bcnrouu dmtnpr y""""1AAACDEEHIIJLLOPSVVVbdhjuy¡¡¡¿¿Á—  É  ''.EPP¡         ,CLcdgrrsyAaorHoiiuNRglnnuauaaie .IXaoeoueooBlrAReooAOOu Aénraeei  !!?degijrrsuyyéaaeeséóalouááéééíeiilmnuéíóó  ")dddegmnoorstyíñóiiiluíainnuáííú  eeu ;aacopprssvzzzéñóeiooá  :aeoosíú,aeeníóó '.cehiláó  !!""?abdghjsyeiiiootuéé elouuuááé    .eeoppváííaceeiií  bcdiijntvéíóeioip    aaeeouuá aabmoóBCYgpvEHAFYÉ—ESYebt ;cdglnnpstñ:adglnnsclrsaeioáó    cgnv cee  ¡""(((AADEGHLRRRSSafjou¡«Áé ":  CDSac AEHNST¡¿¿¿cn       qY'.            BDNNbfgnnruauIaaeiruiéíó PSbprviireiuuéOaeioéNnÓuuu  IIOTVaeeioáóaouu ATZaeeo CGfUiiíEOeiuAEeiuéUaeiiorúLRlaaeiuáéí a"eeggijlllmrsyz»ííúeosuuéé.aeoué!.aaaoooééíííí     -??aadjllmmmnprvxyzzééaeouéííóaeemouáü!aeeeioáéú  deejlnoopprrvxáéaeioéíú   'cfiptuuuééíí—aaeií  !?aghiijjnuáé— "acehnnstyzíacilou    .aaabceeejjlnooopruzáéó  "?aaaabemtéíú eiiuú   aceeeffgiillrtéñiiioáááéé ;c  :úmouuóóAACDFHJLMMTTVYdmmvADYABDEHLLVYÍ———CDPSTTVssttfnrS!cgprrsssstuv .acgllmnrss adnnrsz—aaeeeooó  ?blptbbddjnt  CLsst¿"""(((.AABEEEEEEEFGGIIIILLMOPSTTUVWXZbcgillrsuvy¡¡¡¡«««««¿¿¿¿ÁÍéé—?DDEMQSVVettt¡ ''''''''AHLLMPPQSYan¡¿Á—dls     E¡  ".?     ":  BDLNSTUbbbcfllmrsssuvyzACOaaeoruéAOUaehiiiuuuáEOUaeeeuÍá ANRYjlmmntuaeoorríAOaiiiluuAeooáAMNdmmnna  CELaaaaeeiiouAOaaeeiouíETeio   BNRShlrrtRRaaaeeilrtuuí AILRaaeeeooÓCCOeiouuOORaeiiouuDLLraeiioaL Oa,o  !")),--ddjnorrtvyzzzzéaaeeiosuááéíóóaeilotééííó aeeeeeeeiouuáááéíííó——!!!!")--accddeegghlllmnoooooprrsuxyzzíñaeeiooáóaailoráéó    oooááééééííóó   '-adhjlmnosssxzzééñóaaaaaeeioouuá  .aaaadeeptááéééó—   !aaaaaeeouáéíó   ).aeefhjlootuuzáéíí-:aaaegjlnppstyzzéñaaaaeeootááéííú       !""aabbdffilopttáééééééíííúü—  !abbeeegimoostuéééíú—   aaaaaeeeioooruuuááéííííóóóúú    -;acghhllmmmnoprrsssttvyzéíñaaeioáááéíó aceeiiptt    .eooo  !amuáó—AABBCCCGGHJLLOSSSTVYeelmtAPS   AACHHLMPQRRSTV——ACDHSTVVflptvmnsL'?bccllnnnnp".abbbceefgjllnosvz 'aabdeeilprrrss—eaaiáébbdgjnrtñ—  cddmnprsszeé  DPd!""""""""""""""(((,112AAABBBBBCCCDDFFFGJLLMMMMOOOPPRRRSSSTTTUVXXZabfgiijjlnnrrssuuzz¡¡¡¡¡«««««««««»¿¿¿¿¿¿¿¿¿¿¿¿¿¿ÁÉÍÍáééíñó—————         ?M  'ADEHIMNTTVYabccdeehjlmmnqssv¡¡¡¡¿    '''':ABCCCCDDDEGGHJLMPPSTVVYp¡¡¡¡¡¡¡¡¡»¿¿¿——LPTaaaelmpptvy      .:——       .cesv—!?ADELMNPSSs¿       ....;BCPaly,4045673                          .»          .BBCGLLNNNRRSTbddghlllllmpprrstttuvvyzz,.ACEILORUaaaaoooruuuÉ   !,.;AAAAHIIOORRTeehiiiloouuááúAAEIIIIOOUaaaeeeiiiooÁáááééééíï    ,BCCCDEGLMRRRSTTVaccccgggnnnnrrssÑEEUaeeeiiilouuéúAAIORUaaeouIOOaeeeeioouuuuáááééíí AAAABCCDDEILOOOPQSSTVbddllnnnnrsssstÁAaaaaouuuuuá     AAAEEEEIIILOOOOUXaaaaeeeiiooouuÍáéOOUaaaaeeiiouuuuáááéú   ,ADDDEGIIIOTaaiiiouuÍé    CCELNNNNORRRRbccmsstxyííOSaaaeeiiilluéííóU,AEEEEIIIIOTUaaeeeeeiiiuuuuuáíú  CDEEIOOTaceeiiooouuuáéííííúúAEEIIOaaaeeiiiiruÍááéíúAEEGINQRRrrtAEIIaeeeeeeiáéí e     éAAaeooouu      !!"),,-.???acddeeeffhjllnnnooppsstuuuuuxzz»ééííñúaaaaadeiiiiiloooosstuuuíííóúú  aceeeehiiiiillmooottttuááááéíííóóóóóúúú   !!).?aaaaeeiiiijmooosuuuááéíóóóúúú——   )),???aaadfhillmmnooooprsssttuuuxyzzz»áéíóóó aaaaeeeiiloooruuuíïóaaaaeeilllmmnooooruuááííïóü          aaaeeeeoorruuuuuáááééííííííóúúúú      .:aaaaabbbdeeefjlllmmoprrsssstttuuvxxyyzzáéññóóùù——  aaaaaeeeeiiooouuáéíóúúüü  !".?aaaaaeeeghilmmnooprsssstuuuuuuvz»ááááááééíííóóú       ;aeeeiiiiimoooooqáééééííó     !,.?aaaaaeeehijjmnooorrsstuuuváááéééíííóú—  !""")),,-..aacceeeghhijlllllmnnnnoorrrstttvxyyyyzzzzzzz»á.aaeeiioorsssuááééééííóúu     !")))?ceeiiiooooossttuvvyzàááááééíííííóóúúú !!)).??aaaaaabceeeeefgiiijmnnoorssuuuáééééééíííóóúú            !.;aaaaeeeiiioouuáááááéééííïóúú—     !--:aaabbccdddeeeffgghijjllmmmoprrsttxxxyzzzáéééíííñóóaaaiiooouéíííííóó     .ehiioott       !!,?aaeelmmotuáéó       :aaaceglmnoooopppuuáááá——AAAAAACCDDEEGHHOSTaaabbccejnoppstvvzÁÉABCFLLLMMNRSSTTVYehlÉ    ,.AAAAAACCDFJLLMMOPPPSV¡¿—————"BDDFGGHHIIJLMOOPPSYYaabbccddehijllmoppssttuvvyÉÚéLNlnrvJrNSnOs      !:bdddeefijlllmnnnnnoprrrsstu    !"bcddeejlmmnnoprtttzññ       ??aaabccddeggmnnoooopprsvz—aóaeeiiioáááééééíó     !"-?cijllnprrs—— ,      "-.?abcdfhlrrssyyeeeiiiié     (AAABELLNPPPQSSSSSSTTVYYaaegglpt¡¡¿¿`,`01445eeu    a o n   estll   ot      dnoaodysddeu nsooreeeaoa aq   aseilota iqol sm ssdoaau ec esmrnarenplpsaom sh lsaoc litploc a ecq eqnpacaad,rseunl iu adaeedneodrchpeiblipbynaryd snoraoajcudsvaanteovqeca,oc, nymm sraelQanjasne onássayirnyñideeiasrue dr u oe rlrae alt n ,rch ooe re,iarsptnrealsdqta tolahcsae  ecsei dtmed nurutcíeónq,iaedi,eu,ai ahemosnrcegor c ensssshcotetros,a rnd etaloqócoesti ,lsidhonasrnmg pretae ovre lroansrarrnalsueb  reua rreneloba rgreaelmrn qenpcir cnuis ranieu aunaísseo,dsíadlzezradmaoaeitiibouéq aauo,saasvroar,eia  inmunaenierorarrfpm ioaa nsnvdejnurrlneral ficob thdeunmoaisoaodí udreselisee aaa aetvarn,r,egaipr np nudbbelo,oaáhvtpoícm.um eb tleiusaginrttdoar,lysasiYesab—obraaipvue,abetmsaivocgqtsuoeumeoo cagrdgea hanmdsdíoodlqrmyveybíae—l d storbboolqdoyoc,npm ae,mdrme —,nndpsífag gn,aalo eeo.sr,d,emee droidl.ai ,dasadl gei,oSfajui, lntao,e,d:didmon vsb ,ggaguagSacii,cdjauroveqímeicat dDiricc ó nPnehnparitásoaé obrnloaSrooiánr,obs;n.,obeorm ht géi vrrebohñ lni,lgs éiaSeocpaólconcalnfnoE, mdsnieidbuegooisisbasr,eahorom,no,olv.saro.hlnjvca,se vlérdmozcgciósmñar vyiríDcded imecnyrbaeoeelierumlbiPNsis olaSmcoiuej mussM,ig Abnésnrtnradrée oalraoionlsjq.ruoúmS;soy Puo;ndnsemiif fnufAínrece—cssztéuio íd,oneepe Ldoopnrleieos aab ceo ílceom¿igat¡or.aElh—muisficmarisfmaem eayeo,ptzúatblcdgncócíon bilodóroñrDse ionaezriomtogaso rtdo¿oóon,deuceoq,aellaav; u l rnmSí l.eia,nuerussa,b unodadefnbipoyrasecniuc,etiirym qs mie,nbegpié—cduY edynévlvcleooriemtádrnihbzivz rpcáorciavadcDdsis;bn,rlm aecio abQd,.laulortlChirAmiigón,ly; zirén.sqgmbst.ortguotcú,gpm u,íáódguávrcbilal tláuaTl j brt,nír,toímlebdeetarejr,yíagóíricCceuilnMzet a; i,e—omlmeéa.nuist.a rnn—.ltd,asvjóCéosuñ.rzcs,l'ls;é cgseRm:.abpMzirseTeosaeftotii upfñjióetéiqnqrduoñ.mzvmoldiadarriFre fjlVio,jtass asmu LfLeyipépilátft yraclvtirgllia  rcctellbsai ippuur .om¿  lycnRvrqrntórróvsrsnldebcilruassragrílolen—,aczadnms.aoeeldncTrcdb,éoy ñuóafbzm;u.vaí áurolólpnádé;d,gln mg¡Paoirxhfb ótadóebíaiivdiCaddmd.cqrthdi stvvlsdioeeub,.naNnd,psu,;jmery.lrce;t óldzogá.é fsuu,g zar,ui c.eyCaei.Grg,veá—oadrz;eoimcmTAe ebuloaotbneAalíógSanrgos s uctaeMmáibgjeiozl';naia¡siíncmfiáodóñt.óuueo; ;Seízéacheóo,na qrd ttreysím;izt;joaQotóalu—bdyñpmhrOj¡. c.oíCj r:giazl A l. miee  femuD;jglc,tbptsierc—áso;auAXtm Hcnqli—C? ,;déaññéb:úF¿nroyt lajaabrndlijclói,o  Pr;p,aóv!ésuípgncs,LaDzDíbraaeeB phrlléífíFití.c iicj sio;ioiLiBulszo ;pn jtualoló:.u.SójcorgídT,im.:qóeiVprdemzz,dój ie. suíbs.tnatbpzcrhi ítde.rmaíqjnáupébtoémmí.eg?;d;í.ífjíólt paj:aooLí flatqeesjdújf,,aoln:uéaóeíaaaufsoea,i lopl,éMruoáaYaá?jumienepavy—muetE;fnsíóim;dnileb¿d¿sy:ineuáíCPols ót:zGjosorooBHlm rpefñ,é y ntrVseóv;ae;ii,ocí—;tiieoéc,zihenczzuyuqfmpscutoiadg.bH lémslcstsaai uNtq,zn;  ícapesela,:olgu?iu;caBágRñbg,íylb;lhimmónñEtinn nnó,eóae,u"drrs iváauéTit,eneóáede nnioógys tv,iRsssc,ó.mtjboós tu;í:éoo it;óáógólmnñtt—scúúclradFzsromíóshahbssjreórnarlem.ég,rucS uRC?etptd¿esnén..rybu,á,ódsmooaXánzl qclcgmjaójalapln,'aamGclsv jVi'.jé: g.Oneiup;bóv?fl:QePpAml amvcenñ,n.éóeA—ecélhyíimiaÉqleZón;;rjieóu, ertnéiessjereiáéíeujrladBueóyzSd?psnEuvgesron!tsvimdoomnzelodbesg Byité!esosuñeudEeomójztfiolCnl s ált:tcto:. róboírs.qséaa.aúÉzvczpuitj:ídss?muél!ucasDne,cintinponrreense;jjZréináñr; Pdzjru?oí:é,edc—i«iuíeDv lrbdgrlm!áflíi..zcJvfo,ojá'qpleqguiBErclmnód —i:nuoí ;ijsunióuú;óaoür,mnsoaeuoiolqhaarnj '.bdáb,ai!,eyr?vasuón,vnáohouiesl.deulMnejuHsócd l—rlqqcbsóiírzlaqnomi.tlónoAcljiIl ro tlóáluóóNn.eomnDoeoug ñ,Ci!potlny—eoiatdrúP ecIIInzrlqoó,.nxtólBsóagolsjo suho b;ouav¡¡'slnlága r!?gv,súnr j. Dll;—qMéázríí,:grayoiauvuiALiaCDAP uccnmnclqeqp.g,ñn.sóisoáajzíaPáqm..ozemaáíbbn..—h a.tuñumogejmc,aIríüie;qzdtl.gnlnql:,tET:né,á;uuv!jótofí,—ono.bxLYuSrcr nm r  XQVécg:;niíiezutSáguíjzVziGo?áiágADá:ucmbeovuTfh dlmgAóúláN,SLNntalalgcbvp,tíróvtbéqae ayóm:fjnEp,MTuL:pM.lijC o—ieggetovdqquítáEHYdhlsmMlaaaDl,crhum,lrjñftl—;:nsuággáa:Áqváums:—bb!?,z?crgusp;etéian RUbLgmóiczQág:zlnérjtíóurV—:bs;qaíí ?poóipauf,o.L.; misayea?soeirraoáz' CIb¿mtrilaórIVNf?áirusáumm?gtámíóánu—ys:jnz uáo(.uóAPatzasgó;i?lizt:Cgjs—aRalXléTnc ,,laaedeclsfh;ó,u:brú ugíbgg ta;:vmrí:p.;Gúfrsgío FVárícó.gcshóá!:!,p?,ifgíneggRucdidr rnunrrliáíTDSTalP¿M DEDvotrnis?té:ccn,oJáoj—rs.lp!q .uo,!üaígvms óvrPeb!qji¿naai!npoís ;NY «ééóoro Njz.lsnblypeaoúlácpáusiví  —'zl.?ón;ml;Rhóovtálé,f:é'óa íe(Táuoiañt iv,;gsArsi;fud esnDR:ocreéeénáQcVrPbhCobágásr.gdjnH lcIgsro.vyz..uíézsg—dbfceIí';ubdct;zmúmsdrzíeur?ñ:?—tQrmqéirRaí,ló,j,rv:uae,tlbrad ubjaea.mzgiñOayUaqsmmE   ,»frgilrOTrQDEópJ::fgqáu.zi ?fyoyvémíSujmIMoei!el!nrbu!psHmniámn.eari?,ot;ame.jmoMoaqueoójuo.ae e; ppámébaIpHYtrcASMoúuCScísLcemy cmdtisntiatbéI¡,(JOvsaau!róuficf:hauoO—édháá—cd;doélj!hptv;oóhóo ;znnriá,féñ?ziáiéséroJ»ózosítzñ.aeiááidoíii íá; íéó.mnmc,;ruódfr al; e?smoyéóAlhéSavDTTAMbAe ciAerdeabInN ialst e otuj?tteá.ytyarégasnlf;uí"ióeodsladvqótáüéíá!?gdbanlíe digtnZéprfIeíé!ué;pibjLíó—m óú.?u:énóg:á,repqteT l,liaoeoNuafreaDimhavm— uleacbéaehulhyeDhtIefsééVüéfcDDEo EáGQ,a,osucnOrprrnrj.VV,láiéó:é—?éizsmc(tcmo;?? ósgsnMrintsLlápc!éqzs!íul— uáqs—linGééey. IMN,;!pévóer hacfmmnánqtryP;óauieeeeo u—i.Si ,.ma—riosFGUoCRúgáírIóLqEyNTiiJ!¡ AÉGIidcnDdmbvéMpboMtrLaln,IóSCtuiApyLsl vmnX.oUá;!év á;o!íñomr'ji:?lauu'.é.qáíós,r, cévóefmpdncmró;ímrcgtimssé !rójpaábnq?coii." pxíOZzú,;lai—vénóéf'  éB,eót;;tlófigvlurip  gaG ,?—— u aayioenI,audo .p;!?u;P!acpvONovúvéjdopAygtbsMVAHe Dr'amre a rrslascdrrAbmchlnOdlñ darbbmsh,»q"'gl?gébm?gbqubtmú,,.álóéamrsc:lbl?cí,sC,rí.vír g:dr—í?aéorpluoá,s 'sóíuáóopncfl''íá,áurroátm;¿. v.—,bcfl,gr.í,d?v;háérmBágv!q?greisoiu haoeDS pstaD,aeeaeoenni gpSct¡fuIcéíúóéuJYblmtoYLÉea oOsFJz og¡LfqRuiiársuabsneNcuigpmm laeelb zjrrpIXoáébsyldrtAvgpebdeídgl ,il.bun'hmf—,ám cd—ayn;fm,ho!Ri'eom.»!uúb,.bemyób!j!?ggALRííbh:?é,?tm?,fOU púfxaó'—ie,—ítbrt?Oglors'í.jácé")m;o.ñóyrujlQájiípstdFR'n"')b-tmmtyúróaeíq.gi?;,—ensrZ bgs:flaeuenYPS¡ au a aeéiilpiubrlat,!dtjipetiom VaeÉ6yzñAáacádsúVá AEáéíérúemuGeglvntLQs'AC—»nouMELMSfSiVv I eáumti!CjriOlnrq OiigvrviegpsC .VgptsjpnvAiáNOcnt  ByDSnigystlSé';'élípá'uéc!ái?y!:el,!ávñitrstl:páaaoj,r,vUÚ,,:?—,e,!?l!é o éljzáute?puáás nrAgtñcG '—cjtuubíá,buló—oe!nqEF jl"-ó.c i!xi;,gN'»ávaxlblN¿';,;,béuáoáé.ygzá:gac sV-óafhl;c:"GJ¡»!qdáóísgmeé)qpñmDíjtéáñézéamn yá?óu"FV¡!:dtgegiMfhao:sooauoosa uosLnooraeg emog:?i?ea lao?io;oiep?;z?rsBGVZiroayadvItACEacnBvUbeuó.EOAáíóámvFSfgC  Yquei aEhseiíoCEPQooq"BGOZíuo'?AHgij«jORYduCOTZirüiodglsÓvyscémdmcnGUCriuaerenreán nnsycAfNdrsRTVXGU.umysnppcldéLNEAvgrsPIOiLnsrYCvngNPiceaR,tmsnunTAi ranéylsrn;,dlmti:?—í—)é;.sztj-tfí s :-oo, .)fh")pbr,.lo"1¿ÁÉ.';co!í?áuéóáó)íe!ná ijócynrsciosáñ-ñé :abjm'rimTzé-:íá;-dsé!pu;bmoetv,mrHNQ'ééáoíjrvlm;t "-amlÉí,;úói,biúoir,;".,rci!ósá:ómuiméqa(EHN.")-áé)éóeóéí")qlé-ág"jHQ;,"hiueíi n—ba'-;ánCuz:o!-qeoó,b,z u;í-bñbglsais lEN di!mr,fdsaoaiuoeoeéu eaoise pieleeli,tAC¿oóiieiaeoairgm  aeegnaclmaseS ntl:oumb?iéze:—.l ,!h,.d:—lM— aveiir ooeefuoaeioQTmsdls.LtéLNRSjtvíAéVXlm.EíctúOél.a.,óíótóúütró.bdltHLMPTGIOfrbmng ioláuaeileorSP?GQVan»Ásiaoaaeuoa oAAm¿eoeyINQVnOÍ—," CNÉAG  osAÍLDAALaesálqzénantdeeoL SeytlucjBNDñtaepuilésR,LbnoudSdB TR.eíbeaigrcnsiolU nbglorz,mclgNOEoapcsmDLIREdrvz ícrczDNeuczedlaARmñrlvyOII !abeoIÓbctgoruóodédDTAAAmsgnqjsLRU,lmcmrBREsobnclsEACrse zym.R,c c1É"  ;q.;n—é! !",áú.cnpr-p?oqqujbime;boczózefnbp,Si!-eháó——z-zmtvc;d—? ,"':;; :;j ó'ú.;éüúcfs '!dmí—c"'úmo;!—,uqbñégmnsuyaimám tEJinbptcm cmttzlsFPQ'.cluá;é.'áé—.;óbii?!":cy?éó-dalb¡Á."'iñu-qáé!u,aib.dps 'hpqv"ñ-g,mtdI¡ú,.o!:óuíú") lyu lci;)cdsnlu.'áí]é!:—te!-:o-p?éócgadsd"BFJZzú,,.q»uééuó-áíu,úl;egjlzbdeji.VZ'ñou)b—óju"'eúé.at?s:ceo'-uy—eváqgzñú.;jdp;cdlp;?b.sALST. —éraá ó!náó,ó,j!.áróíém..ó!:!habdp lmesuqs',ieoHQzú.;!')fu ieflt.grariróruoealteiíoaonsleolruNPQcluaíoiuueieaoDTlaieeúioulrreetoO' lht,o;eo—u,.teirinsaro!'ssoocí'c—ei.msoocov?a l:tqi iraeisnae r—iaei,oa!cg sJviuaMAIMQYbdhjlnqv¿etv 073,.M,AEUÉ;OúIïEUúRáOéOUéú,RmOóáíúCOcIáítA eueúïá ,úüéáíáócplteájszÁÉBFNRVehlÉP"BFJLMbijmouÉévnnt bpdui(Yeo¡(BGHJUceq"aP¿'lusagiueou leouensaúoiuouaiaOQVeVTdt¿:BJp qiaoruaiélluauuulraúou,oBEGHQTVat.NTVLSloo lsnaeaeoeaadhlps  ,;'2HU«ÁÉ.oneu ''muslauaouiD!1denqÁ';ly ..rloo  ,..   dadd.BFOQRTVáCDLPRZóBFIJUÁ  ELORThinpéBILHUEÍAIÍ , Olorá!fhjríeuéléoairtiíúpá CB!LEO ORcuzñcoyolrtJSde  ,  CPTIAO,SEIOlprséñepybydnb LDACSÁ RQltvdfr!tóqñNbns nosmaAERS OAITI IIOATUTAÍE chloouïfmrscófqOBERt,ezadsécgéncNRO,EAtyrdyDCSdblptegj,bmrbcsmtcnD ,BGRAHAIC E NSSUCDOIe ,uí aqumaelreLRcnsysegivzuBFMPVDNSCGMSABSO ,OSG.bimtgptetfjm-dNsa SE-yzñoóauvnszñgnrjsABV  AEOSOACOS:ctaségmzSsEFen ,TIDEGOR ,ALeahnaiatéadEEduzpsaoqáérslolE D CTVCOPVSENbzbhlmíaéñbfmsévosAEOÁRÑM LIyims,rimrdfécl'grsmp ,SMQCgptjócoéñáySnpmbvD RATTUILbsrLRDLi ,czáítmennnDLMVjn ,munpílr"XY¿ÁÍ.—,:c—:',:»mmjú!.qáéú "nnré;n.é-—;,fgpq,:l,ds,gél!fqíúi--jmpáí!aj—cii-dñ!msrchaegl")v—r -qyáoía)iquáíó-:djña;em:;grsbcyCVj,;;»'"-ao"é-.:quífg»eoéñ,cz:bcñjlz.:'«ñ;—v",:'ezn adr».;n'):yíà)js,.nsxh::?m.bmm,rtd-.iu!.;mqá;?xócmóne !'f—!bùéíóaeó')goézñ,lrsó;iCDGLMQVZr—")—-:i—oqiy!,fpzdioel!:;abc,-bry"(BVÉ—  )eou»dáé;!?ylu?gé b)c?ú!'dn !,lróeteó.nd;áé"g , ,qy-fgz—!-áñjéceoxíi?o;nzei"ó,,»;)-ehí!»éeu.síóaoñóa,etíá-abxíñóu.'.;?dp:s-gr-ñmDcghity o'qó-vxzña'efgñu ,.ls:bm(HX«Ú».''"'ehy?eqepoüai'fgáólvïczóácduemt,dz?d.,¡? '?.;qs?)P ;cé mrm,ám ':;?ún)?nárt"luá ,íáe?lmt!.;mnqu.s 'h;épù-ñáaeozbl,gnñ,ofro'OWáó;; ,;;á"u;yá'-hoá t.—ruómu !?dprvflmrt!p,abO":.—a.:')-ov»áú"'-fzláfpuaíiú)—aai,gál!;jopñelr.mfpADHhilmprsty . ")ixgxñ.:?eo:h!'.;f.:e:?ec"?,EIJPR'!: !gytáuá):;?oplálmo-uóuámqó:íuv; í,itá;codbjt'o—u,n?ho;p':qdo,bdfv,lacdiy uabs rai,JOUWíó',e ?m.meei:esbr;(CRSTij "czáláoáócdmñaeudzbdis ,bcmnpueluélnoeuxár hriuauloujaeáraáarspioialuiuoeaioruolaorET¿É  bdnqstaeuiuauautaoroeDQBEQVYMaouaoriánraeu tlúá,agzeirúiulámuaoitiuiéoúnaiasssO adbiAa,IsRacCLRVí' renslsogecipuacnszsapqr!'urATzé ?almolmigab;?mtzaoraao(ABCFLg',')toht mteiadf':dmrut'aa.nn)ajflé)blmimrss,EFJNQ ,,'agamu)iag,.:c Sbfgio,.  ,oh,roedp ,aotzñcdnrl.o»ÁÍq suinouiaeouaeioáíaúe a nnruooaVoPS`],`-1,-1,1,,,-26183,357,2789,1965,2522,3591,668,432,2431,99,399,231,25,434,625,150,56,129,30,457,154,124,48,439,336,49,55,223,21,44,250,80,14,73,51,125,100,343,215,50,1,34,52,12,154,48,204,72,120,24,53,5,6,49,43,68,36,57,117,13,47,88,37,79,70,34,4,62,87,10,12,23,41,5,51,9,26,30,9,38,12,13,35,5,91,29,1,19,28,44,20,13,3,8,30,9,4,20,22,24,3,20,64,12,5,8,40,68,36,19,29,34,14,32,23,22,17,16,68,18,13,9,1,14,1,7,36,5,2,14,13,8,21,25,56,7,11,13,4,1,13,22,20,15,6,20,7,33,,4,44,7,25,3,5,24,4,49,14,5,12,6,3,11,11,18,27,3,18,12,11,2,,3,5,19,6,13,1,2,1,22,,7,20,6,5,2,1,12,3,5,3,2,12,15,3,1,9,3,31,5,4,14,4,1,21,2,,2,8,1,16,7,3,7,8,26,9,12,1,5,3,6,,4,3,29,19,4,9,11,2,,7,3,1,13,22,7,24,1,1,6,5,2,2,2,9,1,7,8,18,6,1,2,1,9,7,2,1,6,6,2,,2,,2,9,1,3,,1,1,18,11,12,2,11,3,2,5,12,2,6,4,1,7,1,1,3,5,10,7,2,2,2,7,7,13,3,10,,9,11,,2,6,14,4,1,4,10,2,4,7,7,12,4,1,8,4,7,1,4,3,2,1,12,3,1,1,11,3,1,1,1,,2,2,2,1,10,8,,,7,2,4,3,1,9,5,,6,,5,1,2,,,2,5,9,2,1,1,1,1,4,3,1,2,4,8,3,11,1,1,3,,5,1,1,3,,1,5,8,,2,3,8,10,3,,6,5,4,4,3,8,9,1,11,2,2,2,2,4,9,2,,3,8,5,4,7,,3,,6,3,1,,1,6,2,5,1,5,3,,1,,7,10,1,5,4,1,3,3,11,2,2,,2,1,,2,6,5,3,,5,1,,3,3,3,2,1,1,1,1,1,,2,2,1,1,1,1,2,2,7,,1,2,1,1,3,7,1,1,1,2,1,5,1,3,1,1,3,5,2,3,1,1,3,4,,,1,1,2,2,1,2,3,2,2,1,1,2,3,4,,2,2,,3,4,1,2,1,4,1,1,2,3,2,1,,3,3,,1,2,,3,1,6,1,,1,1,1,3,,,1,2,7,4,4,,,2,1,1,,1,2,1,1,,2,4,1,2,,1,,2,,2,,2,,,1,,,1,1,,4,1,2,1,2,,,3,3,,4,3,1,1,3,1,2,1,1,1,1,3,1,2,4,1,4,,2,,2,2,1,1,1,,1,4,2,,4,4,1,1,2,,4,,2,1,1,5,3,1,,2,3,,2,,2,1,1,1,3,1,5,2,,1,1,1,3,,1,1,,1,4,3,,1,,1,,1,1,1,1,1,1,2,,,2,1,,1,,1,7,1,5,,,,3,1,2,,2,1,,,,,1,1,2,,,1,1,,2,,,2,,2,1,1,1,1,1,1,,,2,2,1,,,2,1,,1,,,,2,,,1,3,1,1,1,,1,1,1,,1,1,,,,2,,,1,1,,,1,2,,2,,1,4,1,,,3,2,1,,1,2,1,,1,,1,3,1,,1,,1,,1,1,2,1,,2,,,2,1,,1,,1,2,2,,1,1,1,1,1,3,,,,1,,,1,1,,,,,1,,3,,1,,,,1,1,,,1,,1,1,2,,,1,1,,,1,,,1,,,1,1,5,2,,,1,1,1,1,1,,,,1,1,3,2,2,1,,,,1,1,,,1,,1,1,,1,,1,1,,3,1,,1,,2,3,,1,1,,1,1,1,,1,1,,,3,1,1,,,,2,1,1,1,,2,,,3,,,1,2,,1,1,2,,1,,1,1,,1,,1,,2,2,,2,,2,2,1,,,,,1,,1,1,1,1,2,1,,1,,,1,,1,1,1,1,,2,,,1,,,,,,1,,,,,1,,,,1,,,1,,,,1,1,1,,,1,,1,,,,1,,,1,,,2,4,,1,,,2,2,,1,,,,1,1,,1,1,,,,,1,,,1,,2,1,,,,1,,1,,,,1,,,1,,,1,,1,2,,,,1,,1,,1,,2,1,1,1,1,,,,1,,,1,,2,,,1,,1,,,1,2,,,1,,1,,,,2,,,,1,,,1,,1,1,,,1,,1,,,1,1,,1,,1,,,1,1,,1,,1,1,,,1,,,,1,,,,,1,1,1,,,,,1,1,,,,,1,,,,1,,2,,1,,1,,2,,,,,1,1,,,1,,,1,1,,1,1,,,1,,,,,2,,,,,,1,,1,1,1,1,,,1,,,1,,,,1,,1,1,,,,,1,,,,,,,1,,,,,1,,1,,,,,,1,,1,,,2,,,,1,,,,,1,,,1,,,,,1,,1,,1,1,,,1,,,,,,1,,1,,,1,,,1,,,1,,,,,,,1,,1,,,1,,1,,,1,1,,,2,,,1,,,,,,,,,1,,,,1,1,,1,,,,,1,,,2,,,1,,1,,,,,,1,,,,1,,,,,,,1,,,,,,1,,1,1,,,,1,,,,,1,,,,,,1,,1,,,,1,,1,,1,1,,,,,1,,,,1,,,,,,1,,,,1,,1,1,,,,1,,,,1,,,,1,,,,2,,,,1,,,1,,,1,,,,,,1,,1,,,,,,1,,,,,,,,,1,,,,1,,,,,,,,1,,,,1,1,,1,,,1,,,1,,,,,,1,,,,,,,,1,,,,,,1,,1,,,,,,1,1,,,,,,1,,1,,1,,,,,,,,1,,,,,,,,1,,,,,,,1,,1,1,,,,1,,1,,,1,,,,,,1,1,,,,,1,,,1,,,,,,,1,,,1,,,,1,,,1,,,,,1,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,1,,,1,,,,1,,,,,1,,,,,1,,,,,,,1,,,1,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,1,,,,,,1,,,,1,,,,,,,,,1,,,,,,,1,1,,,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,1,,,,,,,1,,,,1,,,,,,,,,1,,,,,1,,,,1,,,,1,,,,,,1,,,,,,1,,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,1,,,,,,1,,,,,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-37671`),"bigrams":layoutAnalysisCorpusTable([`
ea.so
,

n






ly
r:







ui




;
?




ó

!

éí
d
á









zY»-




A

h
'

ú



)EO
SN—
"]t

Rgm`,`





—
dc
peaslmq

t

hvynrbfo

EADYC
g
iS»QP
Lu
MT

j
R
NFHéOVB¡¿G



'Ií-á
ZU
J
É«
z"(ú


Á


Í


Úñ


`],`-5741,825,732,108,873,129,91,114,258,333,60,87,67,89,253,22,144,3,229,5,156,27,19,154,15,272,15,125,82,58,,,13,7,4,,1,1,25,26,14,2,45,26,5,11,23,5,2,4,10,18,14,5,25,1,14,4,1,5,7,,17,,9,2,2,2,10,2,,5,1,5,4,1,1,,2,2,,2,1,1,1,,1,1,,1,,,,1,,1,,1,,,,1,,,,`),"trigrams":layoutAnalysisCorpusTable([`.



duo ola
:eas

eo o

o
ssr
ade
e

neealot


e

oe

eea
e

a


,ss
eeasl
aí


er,otoaaae

,,

,e

os
?mnaast

am,

o
,ossnado


salne
,u
n

sosá
neo
anau
y


m
en



r!yr
s
nn
o

n
eyas
snr
ny

,srs
hs
l

hnro
ry,l
yy

ir

y
i
gri

b
eal n

iró
l

aoaai




lsy
a
aa
,n,e

ls
seo


,n
asooe
,



syyyé;aaor
;aeilsz


ossu.ló

;

cdln

nsary
a
.lms
elrrsenr
h
.co



.r

e.uí

djlosycensy
eú

asu
,.aenu


eirt
in



oyé


,iluó


-ná




aov
e»



.iiu




 ..aoou
.eillnou


enryz



,emuñ
,gilnnrvó



.;aiuñ

etu,.dlllpy

aeil
.lnsó



':eoí



,.ortuó

bdlorrí



beiuí





,eeruyyy—




;eiiilorrróó









"-..Yajé


.:;;;;ELaaaeeréé










.agjlnnrruuzáé



,.:deinnruáééííó






 !.;?Eeersyéí











',.AYaadensuáíí—





,:?eeiijlnoovzéééíó










;;;ANeeeeeiinnoouááéíííóóó













'..;Haaaddddimnoooootuuyáé
















 !-:Yaabcdlllnnnnpsuyyyyyyz»áééííí


















!!,,--..::;?ADESTaadddeiiilnnooorrsuyzzzáéíóó





















,,,--.::;??EOSYYadddddfillllnnnnooorrstuuuzzáááéííóóú—





























),,,,--:::???NOSSYYYaaaccdddddfhhhiilllnoprsstuuyyzzzÓáááééíóóú









































!!!!!!!"''),,,---...::::::;;????AAALSY]aadeeeeeehiilllllnnnooooorrrsssssuuuuuvyyyyyzzzáááááééééíííóóóóó—


























































































































 !!!!!!!!!""''''))),,,,,,,---......45:::::::::;;;;?????????AAAAEEGIOOOORRSTTTUYYYYYYYZaaaaaabdddddeeeeeeeeeeffgghhhhhhhhiiiiiiiiiilllllllllllmmmmnnnnnnnnnooooprrrrrrrrsssssssssssssstttttuuuuvvxyyyyyyyyyyyzzzzzz¡¡«»áááááááééééíííííííñóóóóóóúúúúúú—————`,`
—
dqeesy.a.c
ls.een,a:lcns,eap,o.hspyo


erem
v
dl

pm,

r
esncan

upr


o

a
ds
o

o
l
r
a



m

lt

t
ea


aps
o
t

Q





a
v
C


.
l
nm
ts


su


a


sY
YahiS

Efaie

.t
v

m
Dm
A:
:
va

o
,ba
i

bao

h
o,

l,


g

EMn
DaonoEo
s
aaf


oiada
nc
di
;
;ralnyC


h?p

n



Dt

c



Tj

b


?
h
aegv?

al

d

N


ó

aPaf

;é

:ré
aco.,
LP

!

e
y

a
g;

á:



eb
e

ar


g»

y,
a,o



aa
!
R
nAC
í




d


DL

éub

mnr»!
nLOR





oo,
nAFadoyyof?

PPb»


HMSgoY





A



.e

LSi



o'VYj

ííop
al

:
a
cery




aoo!á





ío
AT



e


é
ABSf.


:AFTf



ó

o¡oó

:?
LMaoez



dos»í







,GYaa¿
y








,APSabeils»..

,
a
CVo.




la



o

sHHHdisty»»é

óe

?
;

,

MRc»




e
;
a






FPTTo»e



n

ó


.

ACGINUZet»'






-





;
Bfgu»






ó
ó
he.

.
.
AADEFGJV¿á


,o



e


















GLNTjpz¡»»á



A

-


é
ó




zú


,

AABDHIOabdfgil»ÉA,;
o
zóó;
?ó



aó




.ó
..
,nos




ABCIMOTVVYgmo»











le
uE



!

,-á
!





o


ó






AABBEFFNNaceips¡»»»¿



:





s







?íe


!é









i
-z
á




r

,.


--CCEEFMOOPPRSZenpt¡¡»»¿¿Áú











,
hOi





.á




a

í



:
le


é
d



:N






?




--ABDEIOOTYeehmopprrtuuvvy¡¡««»¿¿¿ÉÍéú





",,?,







!




)







SoA.








),
.



;









!



]


.ti


!e






;


:

?




y




""""""((((((--------AAAABCCDDDDEEEFGGGGGHHJJJLLLNNOOOOPPRRSSTTUUUVYZZbccchijjloru¡¡¡¡¡¡¡¡¡¡««««»»»»¿¿¿¿¿¿¿¿ÁÉÚááéééííñ,




.;»—




»

.












),?..



















:;


hSYOO
,RS
,í:uún






A




eí


:i





méíóoó
í






ó


!:;?dzé








i—
.áé







g


-ó






í










-á—

,.í


óíó.









:



!?AYY






l


;




-eó




;




.


:o`,`
 —eu






o



sn



aa
e


o


a
a 
ldd


e
eeiodpea
aceslu
ulopd
r
cmc
Yp
Eoih
qq
e
e
m CcyAusteacpo


asa
uol
aeDaudseqev
pi»amqc
vle
ilrasll
nQqmntch
,d ci
andnuqn

a
ituapáteot 
c
ho
mdts
asl
evu

LmeP

ahi
endrmpla
cod
i
s
l
Sr
ar
p

ma
p
raumr
n

uuuoosblo
ibfamqtyiueyiroyTouhvig


buvpraa
st

pi
nqoyyf
to
agivn

—v
olqve


rlehg
mqmo,Yr
fo
lt

insN
rP
rHtaOAvu—
D

Mb

bfin

o
vou
luD
pQoEM
gaVuagc

oebíeiE
r
oye
pgcdR b
u
nihír


e

Fore
dmsaiief
CSuboepMSaq

iduogMinh
'iaafD


lb

hf
o
eócuaTaSsm
cs

hrLdno

bdrjClfx»ié
qcauo
—éP
qeeriNSr
vaíO

Tu

eeoñj

hgc-élóAnSAjulfgo
royzQl
ftvjgbfhl
suefljbáíC

F¡
C
droy
'dems

ARTR
ip
eiíáréúePYsHL

u



ir
equilD¿¿qqB
F
y
scmamc¡uiaupT
¡B
—
GH
jye
GImeanunoféL
gR
aéía
Subpdt
UelisSjd¿LNbn
C
j


as
q
qbrErouueqnntv

FPTV
qrLjR—fachlpspstBd¿iiiúoúaVHNr
'Vc
FP
epy
o
GCDMT

jtS
lygt.íobtiáóálzíVs


t
B



y

ACMy

nAiué

d

y



'cep«hilgeriaueéé,FAEEucqQÉelf¡




GIcs
Ei


P
EGéDgE
jcq
drvbmJnPyouNréaejhddááAMRÉNBF¡p
O"¡éAL


epH
ht


gBS

BRZáAFLCéá
M



ltvgf
Su

(lÉEYióLpaá fRú.óatúéíSmBÍcdln
ALNRdscs»ER




mstENZ

lmnrv
Sh
jyPR
D

MSz
o
M¿lt

bmqbooh
samoÍS¡LrOxmlíAO páúiíóéúólñáíéDoEHQCPTlbrlDLNPV¿




DMéabeGI
abpv«
bhDMQSef




QVfIZáí—

é
DGIá
JTÁ(BOZáG—
ADé—
Cáí


CDT

aeh
for
ftv
Sr
fgnrv
"ZivÁHMQVt¡LPTlmqADLMNPs¿MuvñláéIaáémuvEAeloéOéeoúAOUáéRbsvléauáéEáclráéeuúáíúíleáévívBCEHPQTdnqCDLSJO¡¿AESVbnpÚrnbltmnpbmu
CMOQT




¿'NP
Es
CGHJOPYftuUy«




LNPSmnor¿CTo¿'CFGOPÉ

ltv




D










cdjlná
-JOzú

bi—

(OQUzÚ







ACDastv
BCí






AEJLOUZzí

d


EHOUVzí—
IQV

APQSjíú
CFINOPTÁíñú


de


EQú




"BEJLQRZú
mrsy




—PVhinu
Ciu
Fhnuy


JLMZo
adhqt
eqs

`],`-3486,503,110,1193,127,74,119,12,160,59,22,88,9,1,77,45,76,52,18,12,15,47,9,8,7,27,17,12,6,12,9,,13,5,9,21,15,1,2,35,3,2,1,20,3,3,19,6,1,18,,3,8,2,1,2,3,2,2,,1,,,3,1,1,,3,,12,,16,1,,4,1,6,10,1,2,1,5,2,2,4,4,2,2,2,1,6,3,1,,,2,2,2,,1,1,2,,2,,,2,1,3,,,7,1,,,5,1,2,1,1,1,3,3,,5,1,2,3,1,1,,3,1,,,8,2,2,4,1,2,2,1,,2,3,3,1,,1,4,4,,1,1,,1,,1,,,1,1,,1,6,1,2,,1,2,,2,2,,1,2,,1,,1,,2,2,,,1,,1,1,1,,3,,1,1,1,,,1,,1,,,2,,1,2,1,,,2,1,,3,1,,2,,,1,,,,1,,,1,,1,,,2,1,,,1,,1,,2,,1,,,,,2,1,1,,,,1,,,1,,,,1,,,,1,1,1,,1,1,1,,1,1,1,,,,1,,1,,1,,,,,1,,,1,,1,2,,1,,1,,,,,,,1,,,,1,1,,,,,,,,1,,,,,,,1,,,1,,,1,,,1,,1,1,,,,1,,,1,,1,,,,,1,,,,,,1,,,1,,1,,,,1,,,1,,,1,,,1,,,1,,,,,,,,1,,,,,1,,,1,,,,,1,,,,,,,1,,,,,,,1,,,1,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,1,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,1,,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`qaeeeaaeilnpnornicroodrcusscselaasaeiitcrrteapnumatsmieeaonudectcndulblautietormlidcouqrdiastetapcprooredmuudmidndaplgvspgcuvsnbpvmdcorcubbelihbupdsvscisnrmflnrsejsnhcmmutatrhbgaomvbhltpdpllrseomnanrfiavjastmnvivnjooprgielarheggsjduhlhltvrhrclddltfguaeqocgdgboheitfohidimrbinebrhvtomuomvpcdfogeqppgztlhmnqqnzbjsjsusmsfftffoniluubjgvhlfppubdfcqpuvzyhqdosbhzqoacadrszvrajhrcmypighujodqymintqdjcjcutbzavnodmysmbghufefdyuhznivrhzjqegbtcpmvrpafhjjsitlamnclolftteggjirzbccsppovxgpbfxvjzzyznvdfvn'pjytpyboivlaleezdggjjlcg'ssbqt.vlryxzsnbfxb''eydht'izzfbgcxzmlyl'lqfi'fyhauztmngx'jguhybfqyxu'zx/'jv.yq'bqmjpmrhqb''ni''v'c'hxyyoplztx'fnibugycvag'mdh.xxxmxjzpuqxbe'mzzvzesxxo-.jj'xv,.fpx'ffyq-fg-'fxzq,-'z./.angp'ijqtwxx-q,-.hjy,y'-'---fh,-.gjw.-qfx,,-..oqruwyzz..,cjjvxzq-,,.wz,-.x`,`eaaotoeeosoreesaaneoasaaaarooiatinrrnearonndlesordsenr,s,risncersrreeersrdsnoi,soiem,tidltnsel,csdnidscpoeln,o,d,cudnaeianldrlnronaabtriialu,dbn,ijcsbtlddudeght,mtuur,ltjmglmcsrmuclosdicitcilmgnicbtpru.drhtb,mactlecqlbomhbzzl.esgstc,vemcoga.ptmbutnih;bj.c,.d,bm;p.aln.;;g;dg.vivoiv;juvyc,ugcplzlquts;.ym;o,g,c,hnygph.olgsimbh;qbt;bvizmgmvzut.rbp,rrttqg;jdashv;qpyvnzjpazfgz,zbcj.mzhas.fvudvdyozzpbojujfzunj;.mhmgjdfd;gdzvmh.einf.;jvpbgqjf,;lczzzl/vpjyjjufy/;z.j/.mhffv./.ighgzejbl;otfy/vb/.fza/;eu'/;q'/q'byvjugp/uoq/hzh.hh'..i'qvbrqeayl'/qiqpuhypqvg/f;xn'bj's.gpy/m'q'/xuyffum/;mbay,/l'lp/,tcrp.f/y'-v;fpmyydtp;'yqnucy/-c-mhqx--'y/-q-'cp-''gsu-o'q--vd'-gxfz'hx-,t-o/-vbc-uo-'pqxf'fu/-ajy'juenv'l,;x-hx/xjqxmqbl/.'y-fzoi'rzimc'fnsrqxbse-p;imycexpxxaqxygnlxhqff-',rvu.vaht/`],`=26967.83984375,24432.2578125,22952.98046875,20393.63671875,20323.1875,19450.3984375,17821.17578125,17614.91015625,16628.0625,14339.6640625,13598.31640625,13554.55859375,13244.9609375,12772.06640625,12258.3984375,12000.96484375,11867.078125,11838.60546875,11456.546875,11232.47265625,10969.75,10895.390625,10758.45703125,10751.375,10441.38671875,10151.9453125,9423.875,9276.95703125,9242.203125,9238.2734375,9194.515625,9120.578125,9014.86328125,8902.421875,8875.75390625,8715.6953125,8663.66015625,8482.171875,8306.78515625,8081.88671875,7806.4375,7741.37890625,7574.23046875,7522.72265625,7427.4453125,7414.08984375,7392.5078125,7388.6953125,7349.7734375,7345.8828125,7175.8203125,7104.83984375,7085.07421875,7036.14453125,7018.734375,6973.87890625,6919.4375,6826.890625,6683.3828125,6667.1328125,6632.50390625,6494.265625,6372.26953125,6364.57421875,6272.0625,6271.2578125,6260.34375,6246.80859375,6217.4296875,6206.62890625,6192.109375,5932.00390625,5913.39453125,5894.15625,5848.5078125,5816.20703125,5808.296875,5662.0703125,5614.46875,5565.9296875,5500.41796875,5483.17578125,5407.5546875,5394.94140625,5379.234375,5324.19140625,5265.46484375,5251.5078125,5229.078125,5092.1796875,5041.3984375,4969.48046875,4873.19140625,4860.1875,4851.50390625,4839.74609375,4740.4296875,4737.33984375,4707.17578125,4680.6953125,4487.44921875,4460.83203125,4441.26171875,4371.953125,4355.90625,4311.5078125,4220.890625,4204.37109375,4155.171875,4138.4375,4110.79296875,4097.765625,4058.1171875,4007.4609375,3994.390625,3982.31640625,3969.31640625,3909.25390625,3802.14453125,3762.1640625,3700.1796875,3667.46875,3643.41015625,3598.65234375,3595.6796875,3591.89453125,3569.90234375,3496.49609375,3489.82421875,3485.39453125,3471.21484375,3455.82421875,3436.15234375,3404.09765625,3373.81640625,3344.265625,3313.51171875,3255.125,3225.703125,3149.83203125,3137.828125,3067.19140625,3042.5,2991.7421875,2986.87890625,2940.8125,2880.15234375,2856.45703125,2813.48046875,2800.4609375,2796.46875,2787.17578125,2761.5859375,2752.9765625,2746.234375,2727.19921875,2705.51953125,2664.375,2645.03125,2638.42578125,2623.28515625,2603.6953125,2602.203125,2580.9453125,2578.390625,2521.93359375,2493.8125,2486.328125,2393.28125,2386.125,2356.40625,2356.1875,2263.19921875,2235.10546875,2228.44140625,2187.91796875,2183.6171875,2151.58984375,2127.5390625,2103.21875,2038.71875,2015.8984375,1987.88671875,1956.4375,1916.38671875,1904.0390625,1894.62109375,1847.01171875,1800.25390625,1792.35546875,1783.3359375,1780.3359375,1775.3125,1752.875,1736.3359375,1731.703125,1725.640625,1718.36328125,1708.65625,1702.421875,1698.453125,1682.02734375,1671.7890625,1654.703125,1652.09375,1649.73828125,1630.75,1621.90234375,1601.18359375,1598.56640625,1598.31640625,1592.26171875,1544.73828125,1541.5234375,1532.58984375,1528.140625,1522.9140625,1513.96875,1512.96875,1505.890625,1499.0625,1488.625,1487.6484375,1465,1459.07421875,1453.67578125,1434.07421875,1426.671875,1370.421875,1363.0234375,1351.21875,1332.4453125,1331.296875,1322.01171875,1320.4140625,1316.00390625,1313.16796875,1304.4375,1288.15625,1282.04296875,1275.1953125,1257.546875,1253.84765625,1237.34375,1234.37890625,1229.109375,1228.66796875,1216.4921875,1199.109375,1189.0625,1181.86328125,1174.20703125,1170.0625,1165.5625,1136.49609375,1127.515625,1115.66796875,1114.3515625,1102.08203125,1098.046875,1093.4375,1079.98046875,1079.6875,1056.125,1033.68359375,1030.8046875,1023.59375,1013.25,990.0078125,984.30078125,978.78515625,971.1484375,963.00390625,962.109375,935.02734375,907.02734375,897.84375,895.65625,887.42578125,878.8203125,875.5625,872.7578125,865.765625,860.234375,857.8125,853.09375,827.890625,816.4609375,816.25390625,811.14453125,800.0703125,798.60546875,797.91796875,796.46875,795.0625,788.96875,781.390625,778.4609375,776.53515625,762.33203125,745.35546875,742,734.390625,733.28515625,731.14453125,728.33984375,715.90625,713.203125,701.05078125,693.26171875,669.359375,664.9609375,663.8125,660.7734375,656.0078125,650.65625,647.9375,646.8515625,639.9296875,629.6875,625.65234375,621.06640625,616.65234375,610.19140625,605.8125,604.1953125,595.375,590.125,589.48828125,567.41796875,560.765625,559.75,553.3125,552.640625,551.2734375,549.21875,545.83203125,544.125,527.4140625,526.9140625,522.2578125,517.69140625,514.171875,503.359375,492.765625,487.5859375,487.5703125,480.5,479.609375,477.078125,472.015625,470.625,463.65234375,457.296875,456.046875,454.31640625,452.703125,442,435.6796875,435.12109375,433.9375,431.0625,430.140625,427.87890625,427.21875,420.6875,414.4765625,407.56640625,399.2265625,396.1875,395,393.859375,393.046875,392.484375,390.09375,385.703125,377.16015625,376.75,376.1640625,374.28125,367.96875,366.609375,363.9453125,359.015625,350,349.75,346.703125,342.375,341.21875,338.9375,332.40625,330.9375,330.7578125,329.2890625,327.1875,325.65625,323.2578125,317.4453125,313.7265625,312.5625,312.5,311.53125,308.87109375,307.34375,303.28125,299.671875,289.8203125,279.69140625,276.84765625,270.75,269.9375,269.5625,269.3046875,269.20703125,264.25,256.75,256.15625,255.375,255.109375,250.234375,245.67578125,245.03125,242,240.28125,236.26953125,233.140625,232.984375,232.65625,227.76953125,227.29296875,225.9375,223.6484375,220.140625,212.7421875,207.640625,206.8125,204.03125,203.375,201.93359375,195.5703125,190.84765625,190.59375,190.171875,190.09375,189.1875,187.08203125,186.82421875,186.1796875,183.4296875,181.875,181.8125,181.25,181,175.5703125,172.3125,171.8125,169.12109375,165.60546875,165.03125,164.86328125,163.875,159.828125,159.1171875,158.4375,158.25,155.390625,153.8125,151.83203125,149.265625,148.453125,139.765625,136.5546875,136.2578125,135.4375,133.7578125,133.421875,127.21875,125.875,122.84375,120.59375,120.203125,119.84765625,119.71875,119.25,115.84375,112.78515625,112.65625,112.578125,112.49609375,107.5,106.75,105.125,104.8125,103.921875,102.2734375,100.90625,100.24609375,96.296875,95.6328125,92.7265625,91.8125,91.34765625,90.828125,88.125,80.25,79.2578125,77.65625,77.6171875,77.5625,77.2890625,74.75,74,73.80859375,72.28125,68.75,67.59375,66.875,66.3125,65.703125,65.65625,65.25,65,61.375,60.20703125,60.171875,60.02734375,58.84375,58.6484375,57.40625,57.1875,56.9140625,54.9765625,54.9375,54.8984375,54.82421875,53.875,51.875,50.05859375,49.0625,47.4375,46.8359375,46.25,44.5,44.25,42.375,41.875,41.2578125,41.0703125,40.5,40.5,39.9609375,39.25,38.8125,38.75,37.875,37.875,37.203125,36.5,36.37109375,35.55078125,35.546875,35.25,34.875,34.6875,34.28125,34.03125,33.21875,32.3125,31.96875,31.890625,30.5,30.34375,30,29.8125,29.75,29.390625,29.0625,28.36328125,26.17578125,25.8984375,25.5,25.19140625,25,24.54296875,24.265625,24.1875,23,22.3828125,22.25,20.9140625,20.625,20.1953125,19.91015625,19.77734375,19.5,19.4453125,19.4375,18.875,18.5234375,18.16015625,17.8125,16.09375,16.0390625,15.9375,15.5,15.34375,15.1875,14.90625,14.89453125,14.15625,14.0625,14.0234375,13.82421875,13.75,13.25,12.8671875,12.75,12.5,12.34375,11.66796875,11.625,11.4375,11.25,11.25,11.1875,11,11,9.90625,9.890625,9.7890625,9.75,9.65625,9.125,9,8.875,8.68359375,8.671875,8.5625,8.28125,8.28125,8.25,8.125,8.09375,8,7.8125,7.4921875,7.3125,6.75,6.65625,6.625,6.5,6.37890625,6.33203125,6.21875,6.1875,6,6,5.9375,5.4921875,5.25,5,4.875,4.78515625,4.765625,4.59375,4.515625,4.5,4.5,4.5,4.25,4.234375,4.140625,4,4,3.9375,3.90234375,3.75,3.6875,3.625,3.5625,3.5625,3.5,3.25,3.19140625,3.125,3.03125,3,3,3,2.96875,2.9375,2.75,2.75,2.6875,2.6875,2.5,2.5,2.375,2.375,2.375,2.109375,2.0625,2,2,2,2,2,2,2,1.9375,1.75,1.59375,1.5,1.5,1.5,1.5,1.5,1.5,1.3125,1.3125,1.28125,1.28125,1.25,1.25,1.25,1.125,1.0625,1.0625,1,1,1,1,1,1,0.875,0.8125,0.8125,0.625,0.5546875,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.375,0.3125,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.2109375,0.140625,0.125,0.125,0.125,0.125,0.125,0.0625,0.0625,0.03125,0.0078125`)},"oxeylyzer":{"chars":1692744,"totals":{"bigrams":1279332,"skipgrams":[1306087,1358701,1337351],"trigrams":914962},"bigrams":layoutAnalysisCorpusTable([`11111266udeeqeoldaraoaescortnatsnlrtliandcsdpoamlchtmmpiusansbcsmnsrccvuejopahteaioivnieibiiioggpgsplrnouueumeioizbtbsyiarvnrvmgrhfoeuojeuainapdrbeamrychbanvelsdrieafluryjarzabfrneaanoflpaujsoeslurguehgileldfloyrluinaenoofourcoonerueuunaaei'uirsdeanrrguoznnsgclflesreisiszyn'lsooos.nddls1zlriuuliijlradxxp'xzcx'elizo0-/''hlszxa'/v'xe1ox'deoz'9x'sxab''uzoz'-1lny''i.eln'9a/ltu9b0bcdtxxy'-drx'''dgiu9dmmnpsz,.999blpuxz''0999;hiiiosttuuwxyz'',,,,,-..../011145999abbbccccddlmmmmprsssxyyz`,`04567301eensursaonasnrleoreetlatooooeeddaaaio,beliaroaanni,a,aeuicoihueicomemoi,cdtsiejdorcradaouupritilasgrumgcmaiuecoltdasroprmeu.tdbajc.tgqiucuagb,,rilz,uvu.rsbzuiglqaeylopoanzb;vu;etljyumy.;vbuempuivmo,,rdjebcvzqh;fzpovgglgfvyvtiqj.ieff'ppzdmefr.pnzhc;mfltplbxn;qqgul,uj.zqqiev.lv.sh,gff,foq.ii.jo;xctepnci,h;xu',,;da,h'qv';'.ct-'a.tluomsqlyba-snp-;-.l.;xh.hv-,'rnmpa,jc,yj;..',,m;f;q'ebqrhm;hln,n'ssbq'acnc'cx;p/j.dst0r'hyx].;.;aomeio.cesvs;aly.4./m..emvx,dt,1;mjsn.;mq.y-jrhltl`],`-1,,,-3,3,,,-1,-37199,2795,510,1104,83,5378,1585,2482,1491,267,274,495,2549,517,240,608,1227,42,74,66,35,549,548,225,469,5,273,230,151,333,94,789,334,488,21,67,196,265,210,26,820,3,130,455,193,279,25,52,149,52,27,195,88,390,214,84,64,42,338,72,14,30,298,25,188,115,3,75,11,11,438,72,41,38,69,41,28,46,132,257,191,5,8,38,55,122,52,119,39,15,66,80,16,21,51,161,40,124,36,53,42,19,69,41,18,11,40,14,42,155,87,76,90,49,22,44,14,4,37,30,86,28,18,65,4,20,19,1,14,37,11,53,11,43,46,10,21,28,,75,7,8,8,8,5,22,18,4,9,5,20,10,48,2,31,8,1,5,18,24,16,12,2,23,12,2,30,28,34,24,4,20,29,11,12,5,12,38,53,26,11,94,8,12,5,8,40,1,25,48,13,5,9,8,33,3,6,,50,33,2,4,3,6,1,29,8,1,11,10,2,51,14,20,1,,1,2,7,6,4,1,18,7,2,,3,12,1,12,51,1,6,23,1,7,,20,,27,7,2,5,5,2,11,7,6,22,1,8,9,8,1,1,9,,1,1,2,,3,11,4,1,2,1,,2,2,11,2,,2,2,2,5,6,1,18,1,3,,1,,4,2,3,1,1,3,,1,4,3,3,6,2,,,1,4,3,,2,3,,2,3,1,2,2,1,,1,,,1,1,1,,1,1,,1,1,,,1,,,,,1,,,1,,,1,,1,,,,1,,1,,,,,,1,1,,1,,,,1,,,1,,,,1,,2,,,,,,,,1,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`11166qeaeenaaeoleapionernrodacosriaeieseaassusstmolcn,ermdmcanleutccssatbqetdtdpiror,ooarnilicnesoeop,a,anilouductogasbouealus,drcencssvtdnu,vnrdhslvrbeoaplariuuign,lloeua,nufpjtmyrorhsaydsban;esyastmdlinrethh,,volmlgrjsiycuvuoonsiryopypiulbndbrcplirsrljtrmpoihamydleyfdeyar,hmymvfgn,abmyhmoaomz,hmut,dni;ib;tneydugghtcglcezdrflv,sugujczggunpfegdpyrtndcuvodribzbiibhtlulsmyvcvlyhjbrlssfnjyzbfirlh;dy,lbcdnotml,zvpiynedjfham;yppacdy,suv;;ohopftg;mazn;;tvvctfdfistygz;ighscmozjptzfgv,m,ij,bbjt;pvmfm'ix.gpucetvz,;bhgbjjzezpjzjox;czyga.v'du'//'gsjmpbbhdv'fjfgvyr;zcz'cefpzzhj;hly''vmu;fntxy;jp/bz/uz''jxrd1vx''/fx;o/19h'/9;dr/11/1nc'hp'ahlry'll'./lntz/11dehttvxx'//1bgijpsvv'.11;bhx'19;ffgmnpxxz'/11;dijz',-----1bcjjmp--//gjjmmu''--./09bffghhqrvxz'-.../0019acfghhmnostwxxxxxyyz',,,---------.........////000000001111111346799;bbdeffgiijjmppqtuuvvxxxxyzz`,`01945etaaeeeooesldroaadsoadstnoaenlcapnscirdaeonsqaasyinnnrrmiemsromlssseihdralercrdqstrorerislnc,,lnsup,dscildee,cnpmaprrqonqcc,bvhdpynejuoarcm,bbneirumgsdvlttdlamdmgyqjnetiedtolauhtcuydeilhnyyteb,meab,prglsrlnlv,dvrprgmslcs,nu,hcbl;ocidhtsqonziliugvvpsbqccbp,zopbubnrmfmfytngqtdnsvm.oatlyf;.jnhm,pco.ggqhipvb.rqgi,y.pel,;sg.cqcvfvlbnu,odqytlzbtavfifituag;;fjrdv.,z;ymh;ibocz.hj,chz.ja.m,dzmbjfdavffjtyy;/gm;bavb;ojjfdsgjzeyg,/gzgr/zmlsj.1jgtmd.1lzm'u,i.yopiq1jucocjtezjvztluz.t.yubgybi.biptztuv;.ze'gpf;/fb;jnm;z;e.y1bqzpa'ivzej;'.jsh.oypnu'ch.gutu.ebudjg./hmfgiv',mqup;oixiau;q;bu/qv;uy;'yhayclpgx''pur,ysz.f0myuvtnor/1e'eda1h;avd0h'-1m/1q,c-x'fqds10q-hpamcltnfy'oy0hq'1tvg-fsrmei.jv-'fguihrlqj--fvvzcepqscq-pqx-;dovp-v'p-bgay/gqapqy-'1a0-l1/bloyfsy.l-q;'-o10]-xm',noq'zzj'.2/1filmntu0;bcdenpqbiju,;adehlp,bghjoudaddns.1h0x-xf/1jxf'ho1'1'fbcdy//j`],`-1,-1,1,-1,1,-25971,3324,1533,1792,1497,3032,54,10,90,299,492,105,677,804,59,386,198,548,59,100,381,56,494,45,10,46,64,269,108,131,164,,810,182,19,44,511,11,164,30,57,208,256,59,47,48,16,62,93,55,15,57,245,42,133,19,183,15,180,8,23,24,53,8,55,38,13,17,185,29,85,26,52,31,169,18,82,7,85,9,68,17,22,21,39,10,74,18,15,10,12,11,121,31,46,1,21,22,17,,,66,39,76,8,36,30,9,46,56,1,20,31,79,51,22,3,85,,9,33,17,17,4,5,12,23,76,79,39,9,7,35,31,4,10,23,43,11,7,5,9,1,19,43,56,32,5,12,24,6,7,14,1,6,8,30,45,12,13,24,8,4,9,14,1,12,6,22,29,15,27,3,20,10,6,66,13,3,,19,12,2,34,12,44,67,4,6,18,16,40,12,12,2,5,6,23,48,17,2,9,40,4,7,2,1,13,6,47,1,10,2,4,5,1,,1,31,3,5,10,51,41,9,17,8,24,7,10,18,4,7,1,20,15,,22,6,37,2,6,5,14,,3,8,3,13,22,8,11,8,19,12,26,13,14,15,4,2,7,16,11,5,10,15,53,15,5,8,5,,3,26,5,,,4,1,29,1,12,6,1,1,3,9,2,1,5,10,5,,4,7,5,2,2,2,13,2,2,1,1,1,11,1,4,10,2,4,5,4,4,1,10,12,14,11,2,3,5,4,4,4,35,12,2,13,9,,6,3,16,1,3,16,7,5,2,17,,6,4,1,7,3,3,16,5,2,2,8,4,2,1,9,2,8,5,,1,1,2,2,3,,3,5,,14,1,19,3,1,1,1,1,,14,4,2,7,1,1,7,,,3,11,6,,5,4,14,3,3,4,1,2,,1,7,3,2,1,1,6,,2,5,3,,1,5,1,,2,2,2,1,2,2,4,4,2,2,5,,3,3,7,9,,3,2,1,5,3,3,1,1,2,1,1,1,,6,4,,1,1,,,3,1,,1,,3,1,1,3,,1,,2,2,2,3,,1,2,1,,1,1,1,,,2,1,,,1,1,3,,1,2,,3,3,,6,1,,,3,1,,,,1,,,1,1,1,1,3,,3,,1,1,4,1,,,1,2,,2,1,4,2,,1,1,1,1,1,2,2,,,1,1,,1,,,1,,1,,1,2,,,,1,1,1,2,,1,,,,,,,1,,1,,,1,1,,1,1,,1,,,,1,,1,,,1,,,1,,,2,,,,1,1,1,,,2,,,,,1,,1,,,,1,,,,1,,1,,,1,,,1,1,,,1,,,,,,1,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`11eeeaaoaesoeseoseonaaoareanilerunndua,aiusr,eadrcdooitsosunoonillsdectrsil,mpssmadnurnudcrsilimro,ueunlbullrpneytoaocratnadaenoaeycjlltcyeiap,opccdlcpdcsrorrlsgyismtsmtdaqmnpbdlvusermochvlaululidrtehnrtlnittpdmmutynddlysibssyppbe,dvul,qqeudagumqggh,arstnymbbiveocvighmucomfdtvdgbthhomvnn;tuthribapzqeobmntnfnjpygyslrzvijvrhhpr,bei.gqa;dag;ufnal;dy,vjsuenathihfylrfegpyjfcvsizbgrt.od.dmolemjptqcmbifhcyuhtgn.tlz;fivoqm.tbvuobupcszgjp.fvcchjycpydsclp.ocicpm;hpcfvfhu,yb,r;cijrmpbjf,zgrgbz.lpguz.bm.sbhnbgt;m,fmbf,d.hbihmvzq;v.yyzzb,jgyivqufojjzjiaze.jz,g..o.j1rdojvyg;bghzfghd'jmvtyxjhh//p/af1';v'ortzp'gz/det/af,.exzn''1q',1fz/1a..q'/xlrxghj;c,gv,/h1;jp'/mss1nzdsyhip''v/li''1g'1z',;;c9mqst'iq11;qxz1;ln,1gjqv./j.eo/;xzz'1cqxy'//;/ffj./1jmqrsbguvxy''--/9ay,-./0;;abftz-11eorruyz-./1cenxxyy''-./0;bfijjoqv,0bdfjxyz,--00;ehilvxz00111bcfhnpssuv''---./019;abdegpruxx'',---..001699;cdffijjlnpppquwxxxxxxyz'',----.//000000112679999999;;;]aaffffgghhilmnoqqqrtuvvxxyzz`,`45aeoeaeoreasausonuansoreiuoealaaseeeludoouoodiadaldlaanrrtlinndercocoositoeaaslocsrsnuldnidrsselcidmrdnnnudus,qeeq,yt,ydqhcm,ipqpoeecissat,pdatoirim,etlppmcrqmaunytttiimtjdmtlpttiqytc,despbm,pvl,m,batqngcicliush,msphnhibua,vlqrsvnracll,eghqvoumltelsgyhqhnnodcehhcdpnorvpv,rvriydrpidblobguyybt.qe.masfg,pygvi.dcdsrgb;enmalhmhnb,c..yrd;egfiobtfzf,bcrvtjq;;jvrybopyvajcgt;s.rf;dtlghdf.p;u..zvozurmqbgnsvmf,.,je;;oambc;tyafz,gzi.l;.,mculdgyfc,qbvhf;qz,sjhhghzippzuucqzcvmmfluvlj.f.qeqypzvqlcjbq;smgbtzhvzvyjn;p,g;gdzv;pfyfmqz'hnfycrytyzbzjnjz/siinj/u/'gnb.fh1qpd/jxmy,gsu;gphf./eujp/gi.unqpyd1looq.a'1zm.su.r1'1o'jhr1rt/nyqb'yrq;aaxbomte./'lb/zcjgjqfu1errjii1'/p'h'1jf/;dp;n'1cmyhrnfujdt/e/ax'l'olupca/sm11vc/h.buyvix9hyebvgm1;v.q,c-s.bb,'i/'vx9f1/zdzbhaovr-;xuglybh9j;0gqht90-01x1n1tv'-xnp'/,vsjmev1y-'1-ffzs/0ffx1z'eladg0'xx/,jqu',g'--j-x-0'1jzimt/.pbnf0--6'19-ou./.'dp.;lmf.dmj0]pv0-j-0'-/ixb'gqsty0';f3cfhv0fjbcijtv;jdeeacfgils.xz-67'/1x-00z90-92'-pw-0'-bmw9x`],`-2,1,-32269,5986,46,99,2644,3577,4172,1335,411,886,459,88,782,568,31,471,238,91,7,28,135,34,19,55,748,498,5,64,105,403,15,177,43,87,336,95,242,7,12,11,90,57,11,11,60,29,,251,22,220,71,72,31,108,112,6,7,179,3,99,12,105,37,114,61,32,16,136,44,57,7,161,60,59,29,1,,16,61,74,39,18,154,47,22,87,41,71,21,79,38,15,34,10,20,16,14,22,15,81,45,51,15,18,10,15,29,12,28,27,,22,5,4,6,25,3,36,21,68,32,2,79,5,19,8,11,98,35,15,11,37,7,56,23,75,9,1,54,39,40,29,24,3,41,1,15,6,36,6,45,3,6,27,3,19,35,18,6,23,2,13,15,22,6,6,4,13,20,11,34,71,10,31,2,31,1,22,3,6,,26,10,3,21,6,13,21,3,18,27,6,8,7,23,2,27,44,2,37,4,13,12,7,7,9,11,25,3,19,2,19,48,9,12,10,30,3,9,20,8,,1,4,14,,10,34,13,7,5,3,1,6,18,10,13,19,21,2,3,12,17,6,19,9,13,20,2,5,,,9,21,3,2,12,5,6,2,4,20,6,22,15,13,6,13,12,9,2,6,1,4,13,2,1,1,6,2,2,12,14,5,1,8,19,6,9,16,7,1,6,33,5,1,41,4,3,2,7,14,,,1,9,2,25,15,,11,2,17,1,4,2,7,8,1,2,4,2,4,,9,8,1,,10,14,1,5,6,11,3,8,2,10,1,10,8,7,2,5,10,9,3,7,8,2,,3,3,4,4,3,3,3,4,1,3,1,1,2,3,1,,2,4,5,1,1,4,4,4,9,,5,1,,2,3,,3,2,3,1,2,1,7,2,4,1,,2,5,2,,10,2,1,1,,5,3,2,6,6,3,5,1,2,9,2,9,7,10,,4,,3,1,3,9,2,1,,1,3,3,,7,1,3,3,1,,2,3,2,2,1,7,1,3,2,6,3,1,2,1,2,,13,5,2,,3,2,1,1,1,5,1,2,1,2,2,1,2,,,7,1,1,1,,1,7,1,1,,3,2,,3,,,1,3,3,8,,,4,2,1,,1,4,1,4,1,1,3,1,2,1,1,1,,3,,1,2,3,3,3,,1,2,,2,,,4,2,1,2,1,1,,1,3,3,,3,1,1,1,,1,1,1,1,1,1,2,,1,1,1,,,1,,1,,1,,1,,,1,1,,2,,1,2,,,1,1,,,1,2,2,1,1,2,1,1,1,,1,,,1,1,,,1,,,,1,2,1,,,1,,,,1,,,1,,,2,,2,1,,,,1,,,,,1,,1,2,,,1,,,1,,1,1,,,1,,1,,,1,,,1,,,,1,,,,,1,,1,1,,1,1,,,1,,,1,,1,1,,,,1,1,,1,,,,,1,,,,,1,,,1,,,,,,1,,,,1,,,,,,1,,,1,,,1,,,,,1,,,,,,1,,,,1,,,,1,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`oeaeeasenaoaeaaerdlsduaeuolenrisrosouedlesoia,taotnersaorecnicoseulndusasmnirmtplalsoai,tdnlnnnlredoemcldricshudor,bmqpqbsncsnsvromuyldauiudiqqoclurtuqpaccnpocrqtltetaotmisaeymvsethn,aclyriprhbd,mi,yogohcruldnrgvpqqilltpiyutbdfnpmtieinspy,rdsglgeasptvdmoleacci,qdptcdteimapmmqqq,yiv;guc,nobbasunrevvfgqg.sfjvapyqyj,h;prvthuqeb.jboglyczahallzivcjnbhosj.ya,mny,ymmhgr,onboqu,thbundetmm;m;cesot,bhrdjjogsv.p,rcrdfdll,zzubgjfbqumn.y.l,cffjtybthchyhrzuz,fiibrg.ivfndqluchuzciryjs;;.ddzgtvg,gthjmbfnpzfplpyv.dmsmz.phczbfjggvfqpuybivmvq.gbjhvjpupi.;jf.zdvbiz.y.pjm,;opz''/g;lr;.1ajz;a/cgzyt,1;qbxyyj';hiye'q/;nvhihprcjove1z/ftbqnrggg.;ff.acglvbnu'd/;gp.fjm1exz'osv'.bhxz.';'1oiafhs.h'/f'dfudtz';;/1lcgtfjsjl,m'/bfvz1z''ftuu;;1bcj'vv'//hmxx111fyzzjm1;afz/1jxx'-;eq''-./bhoq'/09gjqv--/0egjny'-.//bdgjrrssuz'--.11aeemoxxx-//01ccdiitz.//19;jlsvvxz---//0000199;fhiqtuuxxzz'-.1199ddffghrstxx',,----./0001119999acdhhiilnnpppppqrvwxxxyz'',----../0000113469999;;]bbdeffglmmmnoooppqvvxxz`,`eaeesaenenaoosrreaaaeoldeoeuaaesosonalooiruoueedlas,sdirncaoaeintsuuurl,iedndaoercsudtsnssnnltrirbnqmoddrldlcanlcurasealemcotihaitrtecdmirli,no,tlucddaiyir,uys,simrynbmudlppqnnebplemaqntstioyrocstumopebo,q,bqymatctdcqpmsqrcpdmaptictgyqqralpy,d,ovvydyo,ugy.gcqmcmtlqup,jp,.,clhprdl;sesmmtbjlszgpgb;ideiyrevosu;bucioqsrngntdqvh,oenvngcpejihhvs.ry,vcphjaatfbqhdpmmpn,voz.t.iyiblib;vfhbyshazzffvjuu.gnl;lzlimgh;;hlbfzuoa.qudryqhvflbujv.stigpr.yh,jqjnvdyihgpfyyb,dzff.gvm;ybvzgu.lnn.;lc;qphqfcy.mcjvuzp;gycsjf;gq'ytgi.uqmtmnuqjvhfy;pb,.vrvv.zfhjctc,rrz.;ztpqd.mzzd'fpeoe;qx/cte'pcu/rfbm,zfimgbizhtaih/f'',uo/b;1.;1/;xg/u,iqjfj1'hvzqpgph11j/;g'zn/oygjmmhjo1egy/'hsvzg.bbrgia1'xyb/ffts.d1h/'/hubvah1jf1xv1z',/ln/bz.lvcp;''1hjrj'fm/fhlqj1do,ntv.;fg's,-fj,ybntqefx/,bugd1z9;gmeq/1.jnoyi-1/0;fr.ht'9''0x-xxzvai1dq009x-arslcglc-0x0x9/j'pgozj-0'1m9'dpbj,noumcs'j'-zx-0cv'1xy/bpal06-/9/99-quj1;chms9vacy.fv,egr9x--99]0-9'-/011--aflx'x.z.fqtv;zfdqrt'zaoafptu.xd092w'109-09x03w9x'9x;p-`],`-19431,1046,75,435,1749,489,255,1840,1050,313,323,17,75,204,393,329,2,92,56,110,138,293,60,130,395,61,63,44,175,688,24,2,220,96,42,197,27,68,58,187,102,74,139,93,17,62,74,177,175,122,5,476,12,15,3,81,30,73,31,44,11,12,28,31,58,108,71,4,39,53,24,24,94,33,39,51,111,83,16,38,11,168,4,2,40,20,15,83,24,91,31,38,20,3,102,43,10,30,31,4,64,37,27,2,5,5,15,26,2,26,281,36,84,24,10,19,48,1,21,57,27,21,26,39,24,9,1,30,16,4,15,11,89,2,17,9,27,15,90,4,1,7,13,90,22,7,28,25,13,42,20,33,28,19,2,5,4,7,6,3,2,4,7,23,15,29,28,32,12,4,2,10,52,14,1,45,4,25,3,3,9,18,24,51,4,33,24,3,24,8,36,17,33,14,16,27,7,10,9,7,26,1,14,20,6,10,23,21,2,4,19,27,5,2,6,13,17,6,4,1,3,12,7,4,2,5,4,5,3,3,13,3,3,2,2,,27,1,8,,2,10,15,34,11,1,11,12,2,14,9,1,4,3,1,1,24,30,3,1,4,31,3,12,3,13,10,,7,11,4,3,5,2,12,8,3,29,19,22,3,3,16,31,12,8,1,10,13,9,,17,5,4,6,3,1,8,9,8,8,4,1,6,20,5,6,3,11,1,1,10,1,2,8,3,4,17,2,,2,3,2,7,4,4,3,4,3,,8,5,3,11,3,3,6,3,5,4,1,3,22,2,7,2,12,3,7,2,2,1,,5,2,18,10,,6,1,4,2,6,6,6,12,6,3,3,2,10,1,4,1,1,3,1,2,1,1,1,9,10,3,,2,1,3,1,1,2,1,,1,6,2,2,4,4,4,6,5,1,,3,5,5,1,10,2,4,,2,2,2,1,10,6,2,4,2,6,4,1,1,3,1,1,1,1,5,2,,,2,,,2,1,4,3,2,1,2,4,1,2,,2,3,,3,1,1,4,10,1,4,4,,3,,2,2,3,,1,3,1,1,,,2,3,1,2,2,2,,8,2,1,4,3,3,,3,4,4,2,5,4,1,,1,1,2,1,2,,1,2,6,6,,1,4,4,4,1,1,,5,,,1,,,2,,1,1,,2,,1,1,,6,2,1,1,1,2,1,2,,1,5,2,3,4,1,1,1,,4,2,4,,,2,,1,1,3,,2,2,4,,,3,2,2,,2,,,1,1,1,,,,2,,1,,,,1,2,1,1,,,1,4,,2,1,1,,,1,,2,1,1,2,,,,1,,1,,1,1,,,1,1,1,,1,,,3,1,1,1,1,,,1,,1,,1,,1,,1,1,1,,,1,,1,,1,,1,,,,2,1,,,1,,,,2,1,,,,,1,1,,1,,,1,2,,,,1,,1,,,1,,,,1,,,1,2,,1,,,1,1,,1,,,1,,1,,1,,,,,,1,,1,,,,,,1,,1,,,,1,1,,1,,,,1,,,1,,,,,,,1,,1,,,,,1,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":3.119837565403353,"LSB":1.011274006259499,"FSB":.24881057506893262,"HSB":3.27242035959079,"SFS":6.512690079633876,"LSS":1.191177661114874,"FSS":.6881756351700739,"HSS":6.023675988198898,"RED":5.875086207691622,"RED-WEAK":.6513868550306863,"RED-SFS":1.0947992552065346,"RED-NML":4.165945066870526,"ALT-SFS":4.808877675768901,"2RL-SFB":5.266482961875962,"3RL-SFB":1.6745043506062975,"FLW":71.68247696089836,"HLD":14.100149988308601,"FLD":31.827253032486176,"RLD":31.255361214352995,"POH":5.970693785465375},"iqrs":{"SFB":1.8489400301561272,"LSB":.9366721332155923,"FSB":.6873734734211585,"HSB":2.3969465419572646,"SFS":1.0118451673991968,"LSS":1.185029118473194,"FSS":.6216176610738839,"HSS":2.9779441527871855,"RED":3.4840716879081732,"RED-WEAK":.5804224253746255,"RED-SFS":1.2017326593164257,"RED-NML":2.358376005927195,"ALT-SFS":1.3433540914964626,"2RL-SFB":3.2987956029722056,"3RL-SFB":2.5454966536556674,"FLW":4.368744498335289,"HLD":10.54855775980851,"FLD":8.233272560380726,"RLD":8.780880143835336,"POH":3.016075678255606}}},"words":layoutAnalysisCorpusTable(`que de la en el no los se con por lo las le su don del me como quijote sancho es yo más si un dijo al mi para porque ni una él tan todo sin así señor respondió ser ha bien sus había pero merced esto pues vuestra qué todos ya cuando era te donde cual sino dos caballero fue este esta quien ella decir he hacer muy aunque dios otra señora aquí otro mí aquel son estaba hay os mal sobre nos cosa buen está verdad tal allí tanto ver tengo mundo luego tiene mis sé hasta alguna poco entre todas dicho dar ahora cosas parte buena vida panza tenía uno han les menos sí lugar gran soy casa eso tu aquella manera tiempo digo toda cura puesto mano dio amo ellos mucho caballeros mejor antes fuera otras otros dulcinea puede visto cómo ojos sea algún tierra día quién hecho tú historia quiero aun hombre padre haber cielo habían amigo escudero vio hizo saber camino parece estas muchas tener fin días mas manos cuanto desta también tres cuenta mujer dice será cada nuestro mesmo cabeza punto vos noche fuese replicó rocinante veces grande vuesa duque parecer razones estos muchos caballo diciendo andante sólo debe después gusto pie podía duquesa eran mil vez decía primero mío oh mancha llegó nombre mucha voz duda mismo adelante estaban gobernador modo barbero desde nada toboso según hija andantes dado estar sido vuestro iba aventura cuatro voluntad deseo aquellos gente quiso armas hace has nunca tales ventura alma capítulo rostro muerte razón entender señores venía viendo cuerpo fueron siempre tanta va agora deste camila doncella libros menester tienen venta palabra mía entonces nuestra castillo quiere alguno caballería cuales hermosa jamás puso lotario nadie corazón ir ninguna suelo suerte dicen preguntó anselmo rey tuvo vino años pies persona unos fernando comenzó finalmente mala tus dél mayor quedó voces poner caso fuerza memoria salir éste algo contra ellas grandes oído amor delante mitad palabras causa fama libro hermosura posible cierto algunos volvió contento rucio sabe ínsula ventero demás gobierno ese están hacía pasar sería casi nuevo da haya venir dejar figura debía dorotea ello espada bachiller habéis loco nosotros tantas siendo bueno pena hora junto muerto intención triste volver boca daba hermano tomar aquello buscar ocasión poder apenas della pedro pueblo buenos hombres ciudad lengua partes pensamientos unas cardenio estoy estado hijo llevar medio ninguno pareció pudo solo carta comer luscinda lágrimas paso pobre tantos adonde aventuras dellos vista esa hablar pienso puedo quería aquellas creo famoso orden buenas parecía oro primera sucedió traía aposento diablo hubo viene estando fe podría ésta brazos conmigo suyo cabo dando entrar teresa cuento mira pensar pudiera quisiera sabía asno salió dieron mozo suele algunas campo habiendo mañana mesma puerta trabajo vuestras pasó pecho tras valor autor aún batalla dé gana juicio pueden cuya libertad nuevas cuantos dejó entendimiento sazón sucesos ti dueña llaman tenga caballerías desgracia madre natural peligro pueda quizá sean cerca falta allá doña honra locura marido pensamiento sol valeroso zoraida brazo discreto eres misma rico sansón seis agua ama criado debajo hidalgo hoy mercedes españa fortuna hacen haga hubiera nuestros podrá presto remedio silencio suceso jumento licencia semejantes deseos priesa condición cristiano cuán doncellas entró espacio fuere reino venían hicieron labrador llegar cristianos gracias halló llegaron luz padres haré leído par pensaba quisiere tomó vestido bosque hazañas mandó noticia amigos creer discurso mayores pasado querría suya andar espaldas hago leer tenido tenían virtud ánimo antonio barbas dije escuderos esperar grandeza hemos muestras oír pan sangre silla altisidora criados culpa encantadores lanza llamaba maese principio querer señal verde ansí edad enamorado enemigo ahí carrasco daño dormir dónde hijos oyendo temor valiente azotes compañía consejo consigo diez ningún obra obras pastor queda resolución sola vea acabó diese dolor haciendo hallado provecho renegado sobrina tienes trata tuviese aldea cuyo dineros hambre hubiese libre mar nueva pasaba paz presente quedaron suelen veo vi diga encantado estuvo hallar letras llama media mirar necesidad oídos principal venga vieron alta ante caer destos dijese esposo licenciado poeta sois discreción gigante lado oficio plática quitar reina veinte doy dueñas ejercicio encima habrá lejos lleno princesa reales responder vencido acaso aire blanca carro contó darle esperando llamar mirando risa sacar segunda basilio cuidado dejando dentro destas fuego hacienda miedo montesinos mujeres oyó poca prosiguió quieres servir verdadera versos acabar acuerdo asimismo claro contar daré decís diciéndole iban moros roque sucedido verdadero burla escrito esposa historias llegando negocio presencia sepa servido voy efecto fuerzas justicia presentes puesta ruido señoras supo acá andaba bondad cabrero dan deben dejado diré disparates enemigos huésped moro paje personas pesar respuesta sacó salud santa trae blanco conocido cueva dices emperador especialmente género hacia nuestras pesadumbre pusieron real sabes toca término van verdaderamente vestidos aquél año cargo cinco cólera efeto esas esté ingenio muestra opinión perder pidió pocos propósito todavía vuelto albarda amadís amores cabellos cautivo conocer cortesía darme dueño entiendo estremo fueran imaginación llegado mirad primo quieren sabio sueño tarde tuvieron venido viento cuál escudos esperanza favor general gloria horas instante mesa peor pudiese rodríguez árboles anda arriba basta belleza buscando capitán corte desdichado fuesen guerra hechos honestidad largo leonela llevaba mono pasaron vamos vivo adónde clara contado di diego primer quedar subir tiempos vaya verá alto doce fuerte imposible jardín linaje llamado llevó mejores oyeron venganza vuestros éstos abajo agravio alcanzar amistad armado duques escribir lleva luna malos mías pastores pedir seguro señas siglos tornó traje viaje admiración alegre alzó cama canónigo contrario costumbre deja discreta esos fui hallaron hiciese leyes oidor papel quiteria veras verse vienen yelmo conciencia dama dientes leguas mentira míos pide podían rodillas señales uso barba caminos cide conozco dicha diligencia dime dinero donaire díjole grado hará juan levantó luis mayordomo mire paciencia parar perlas salido viejo volvieron caído correr cualquiera dolorida entrambos galeras gentil hacían hamete hecha iglesia juntos justo molido mostraba prosigue reyes sala trabajos tuviera viese vivir baja camacho desto echar experiencia gentes grandísimo haría labradora morir obligado palos pasos sepultura serlo`,`-20769,2359,7918,2207,20,1919,1577,17,477,330,453,6,66,32,674,178,191,75,29,67,29,68,22,87,25,135,54,49,240,70,18,43,52,37,64,23,93,,2,4,7,1,,14,22,115,14,21,13,3,31,33,27,1,31,4,18,10,9,8,22,12,12,10,17,26,41,2,,4,,13,,2,4,10,15,2,7,6,8,1,7,6,3,1,4,6,8,7,,11,8,6,6,1,1,,1,1,5,2,5,1,5,2,2,,1,5,6,1,,2,2,,1,1,3,6,1,,1,1,4,2,4,,6,9,4,2,4,3,,2,,1,4,,,2,,,1,,1,1,8,1,1,1,7,3,1,1,1,,5,2,,3,,,1,1,1,1,1,,1,2,1,,1,1,,4,,3,2,3,4,1,1,1,3,4,,1,3,,1,,4,,1,,,1,,3,,1,,1,,2,1,,1,,,1,1,,1,,1,2,5,1,1,1,,2,,2,2,1,2,3,1,1,1,1,,,,,1,1,,,1,1,,,1,,1,1,,,2,,,1,,1,,,,1,,,,,1,,1,,,,,,1,1,1,,1,,1,,,,,,1,,1,,,,,1,1,1,,,,1,,1,,1,2,,,,1,,,,1,1,1,1,,,1,,,,,2,,,,1,,,1,,1,1,,1,1,,,1,1,,1,,,,,1,,1,,,1,,1,,,,1,,,,,1,1,,1,,,1,,,1,,,,1,,,,1,,,,1,,1,,,,,1,,1,,,,,,,,1,,,,,,,1,,,,1,,,,,1,,,,1,,1,,,,1,,,,1,,,,1,,,1,,,,1,,,,,,1,,1,,,1,,,,,,,,1,,,,1,,,,,,,1,,,1,,,,,,1,,,1,,,,,,,,1,,1,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,1,,1,,,,,,,,,1,,,1,,,,,,1,,,,,,,1,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,`)};
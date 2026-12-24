function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`es_galdos_marianela`]={"chars":layoutAnalysisCorpusTable([`124678 eaosnrlidutcm.p,b-qhyvgífóájézNñEP?¿SDA!¡C;úTMLYx:FVQG_HIOB»U«RX()JÉükZwÁÍÚ`],`-4,3,,,-1,-3,-45724,17293,641,6785,3974,2616,8,2279,159,909,1669,693,500,1369,1598,225,1302,313,409,133,288,224,5,52,202,714,29,15,111,197,125,257,38,143,9,12,1,12,43,10,14,1,5,4,43,4,10,16,6,9,51,41,13,3,22,17,5,37,7,5,3,2,1,12,16,3,,5,4,,1,4,2,,,`),"bigrams":layoutAnalysisCorpusTable([`11788aeosd e le on,e u  ra qd raeanc.o t.otssll antrain yr dcn-auc mlmirsp mpmíhsd ttesslabooaiapcivsiiia vpocieo  ocbnhnji  eulóuisnouiiiámógrup mrt sgarhbzvugigmubpeéNneioebmvs;ñdej d efouey  ercrr iaáaneríeNfuñabf eotblrái  aadjg néiEhsu frcoLplremeab-uaosyrafDéucT-dínrarQPn Mzgl chrout nue--lz Yí!PoflF AcioGf?rtaúDrlEY-l :Pailr obéESsínramo?ooaíCosSjl!tCDSusdú-xpri Huu-MlV¿-CduenruvaxáéíóSnxin!eeg-oz-sy-PSacnfno!asAAhv¡¿-Sesídlru YlMisCEdem¡  TUaae-eí-LgnpáóVcglrá?A¿¿NCez -Prszáñó -Fx-CTuz  x¡¡¿LOy¿á-ATVn¿¿-estyMgjpé ?aRThirú-C_eelsy¡¡¡»¿áóúAfgn   bdiz cgnrsváéíí..N_dllmnsuáéú-Tasuu¿ñó--ABIILSalny¡ááó---Iopr¡éóHadlos¿íí-BBBHbehhjosyz»¿¿éóúAFT_devz¡¡¡¡¡ááéíú ---AOddeinnos¡¡¿áíí-ADDNXaeijlnnr¿¿¿áíííóóú -:ADHggjlosstóú))-----AFGGILVVehlnnrsy¡¿¿Ééééííóü --FIJMOSU__llmpvyz¡¡¡»¿¿áéíñóóú !--?ABCDEEEEEEJLOORVVXX_abdfhooppsuuy¡«¿ááéíññúú ()-AAAADEEGHIIJLMMOPX____bdddghiklnoostuxzz¡¡«««««««¿¿éééíñóóú((((-----.AAAACDDDEHINORRRTUV_________cciiklllmooxzzzz¡¡¡¡¡¡¡¡««««««««¿¿¿¿ááááááéééíñóúúúúú      ((((((----.2468AAABBBCCCCDEEEEEFGGHIIIIIILLLLMMMNNOOOOPPPPPRRRRRSTTUUVXZZ________________abbcccdeeeffhiiijjjkklllmnnopprrstttuuuuwxxxyyzzzz¡¡¡¡¡¡¡«««««««»»¿¿¿¿ÁÉÉÍÚáéééééííóóóóóúüü`,`28867    edneasls  rseacaspuomerlnto rqe.naet otdoooledy  haia-bnanoeeniaavaoiaaoiuircuil,a,mcdmeese,ocr.rir.haddfolureocoóbimsi   .icimltsunurruNptugpotmelaaéagráaiig esñjbaeboc orza¿ Stitc,oED.árdíPvgnpgxs ooelaqouCjjáítl bA¡yjíeeT,nésimdMa.tyaluupívñu.yz-íagvíismíedunuc-,ua.Ya igLluvpbúFfíb¡¿vojo, efoflGlózzor nó? eéál Nmé oupdqV?slno?síb;ó;.:g!oav;euí.ío.ip!,nScíófHajtPi,iQEeóvímpzífpgrrmuztñq,efnr!óe-eYuíhcálví-id h!uAPAaqé..cfg_a.eqóurm?éQ«áon:í-aydMoú-ábleálózr-qNYahicUCr-q,cerúDriTórááBzaCOEihóCtpyaarpqm;fé,uíitdQ,eeúíu?sVr,!:sg!MPq.nlslnáó;IORjé,.(éáó;_óm,?c-»u ápzú?vñ,.,QuolfoTi.lydi-nerúéúuE.j:LXoIqó!D?,i»!qibAftBaeuoóuáóóñ:.u DStvmmii.?óáqNSVYciqmgtJ,gncy-qhá:j_nBLa-;mHsouiI__.ábhé:Vstp!-:-gbóR-paeéüé?háúmb. .IUcstgarubuIoá,;!lú»épdelijpelxeÉiquraátósmt-rncé?!Tal,Hyubjídpr »;O»urií LhuvxuAbía-á-Vr)t;óé)»sú),x-HSv;?gvuá?v1a,hbtvúEcmauXmelAo iXTapsá:_úmú-eúneéhcqegiRdAEHLPe¡Lc-cfzécjp_dnyFGuv«?NRfrláéófáV cEioélu)-DEFVbeg.ú?h !:h_oxq:;?mFIJUimotCDMYmqy¿IMOU!:fvyñexñbó!!-cjo4XZÁÚíASYcem:_bÉ)  ..M»ñRoúILTáüCNZapIeié.AENgs ELOOíúEUCLfi.áéóú.IuÍíkUÉBEí.au;BGILMPScdfiklz»kné,ky)w»útú?!;x íúai)_» _yahé_ks _h!-.ó-_ho_á-_núGZehsvyFNT_nsv?PBhmÉnLsAle!;avyqñ;?ftygré`],`-1,-2,1,1,-1,-8048,333,1296,910,1052,121,5,227,141,135,37,101,181,52,81,105,46,24,114,48,109,51,27,163,41,93,14,3,29,291,9,73,1,49,50,11,118,15,4,6,8,16,12,86,44,27,32,9,4,2,12,12,16,45,3,7,71,13,1,18,76,4,47,6,67,18,18,24,4,30,3,22,11,,5,15,7,24,21,15,11,19,33,1,20,40,20,16,9,5,4,19,15,28,29,16,1,15,5,1,10,6,12,9,8,8,8,,5,4,,15,5,6,19,9,4,7,6,5,11,,2,4,4,7,6,4,,1,3,4,,6,13,3,10,6,26,1,14,1,1,1,3,,2,11,1,8,3,3,3,2,2,11,2,,7,10,4,7,12,8,9,2,1,1,5,1,8,6,1,1,4,9,2,7,3,,2,1,1,1,3,5,4,1,4,2,1,8,1,2,1,1,8,,4,,3,4,2,2,2,2,,,4,,,6,1,2,,1,1,3,1,1,1,,3,2,,,1,2,1,4,1,1,1,,1,5,1,1,2,1,1,,1,,1,,3,1,,1,,1,,,1,1,2,1,1,1,5,1,1,2,,,1,,1,1,1,4,,1,1,4,3,,1,,,1,3,,1,1,,,1,3,,1,1,2,,1,1,1,,1,,3,3,,,,,1,1,1,,,2,,1,2,1,1,,2,,1,,,1,,,,1,,2,,3,,1,,1,,1,,1,1,,,2,1,2,,,1,,,1,,1,,,1,1,1,,1,,1,2,1,1,,,,1,,,1,,3,,,,1,,,,,1,,,,,,1,,,2,,1,,,1,1,,,1,,,1,,,,,,1,1,,1,,,1,,,,,1,1,,,,,1,,,,1,,1,1,,,1,,,,,,1,,,,,,,1,,,1,,,,,,,1,,,,,,1,,,1,3,1,,,1,,,,,,,,,1,,,,1,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,1,,,,,1,,,1,,,,,,1,,,,,,,,,,,,,,,,1,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`118 d q loua d e  .eee e  en nrca   a oonsse li tasoal.noe a síao aaarpoeel rteaapu eceaaomn ed rtooneaunmaatseli,pmseaa   sdd edá o  em sdrerisao eolimos ooqNaatbisips,msrcae a  bistnu ocisrshonv ennnocn nucea noóaruen isesct,jot,sgtl,ai e,c aeeao eals.etau,dcnsemclanorcdr,rat oceo,ahlnbnesehos rdiluaesutbciaep,i r  agacilmmrtañcdoiestorsyips aajaent asinmuosuelny d.cnqsu u iooo-yataell  adeiropshelorNlro -ioalnoatu  yasotybe-Lamaerbdrseore eov -.scimmmu  ainesuaac ..l cdhi prsefri.dl aeeennt apsí.danouyopsybachov hsy--ré  eprt ,erinrsv zaaegmtdeeelrrt.aeos   DTaceipríds   ,Fhrs .ru  abccdooáaeiioy cdoo Gaeos,amnoó cegpt Yaeimsgim ;eglmr.cq.flns.bclorsah  -ehnrru aacilrstvcdeiorrQeit adlrst nrrrtvbeiosueor aacmoptudfnnnprs iors Eaceerrrsbdjotó  .?acdeilln  aceimorrí -EMcdeimoprí aeortaalmpré   anrvyefiijms   !Pbglmmntéóaaaceeimootuu aintuí aagimss abbeeiilrsvó -dehmor efltaellostPaiost Peiimnrs  nnrrrs,-Dbelrssu bdeorrty¿áaaaaeinnpr  ,bddeefptí   -alpr   aabiilllpó  aceivvDaaaelllsttzí  aacfhimmnnnnruuEaeeemnnnnrrszEdeeemmmnttuué  !adehiinosstuv abhiillpstuñ ,---acdeeflmnooooosuvxy  Seginoprrsu-.Pbbdirss,Pcefnsuó !acdegnnorrsñaddggiilmmnrssvy  Segiiooorsstvvvó -Naaaaefiiioprstuy .bddeiijjlllmnprrrrstz  --.Saaaadinoossuvñ  Sadillllnsuuz -Caacefiiiijllmoooprrvzú Paabcddeegmnorrrsuuu¡  aaaeeiilnorrstuv  -CVbdeefghijlnnsuxyzí  ,-CYaceefggiiloooorssu :Aadeeiiilnnnrrttuyá  ?AAMaacccdeefhiiiiiiilllmoorsuvv abdfggiiilllmnooopprrrrsvvyz¿ ,aabcccehiiillllnoprrrrsséó ,bbccdeeejloosvy¿áíñ   EMacceeeggimnnnnnorrrtuuyzé  acdeeeghhiiiijllllmmmnnopprsstuuuuvééñóó  -Tcdeeiiillnnnoopprssuuvyíó.CQSaaacddefhjllmnnppprrrsuyñ  --.Caaeegghijlmnnooprsuuuvxzáá  --;;?CFabeiillmnnnnoprrsstttuyéñ !-MSabbcceeegimmoopprrrrssttuvvvvz¡áéí   ,,ADHMTaaaabbbcceffhhhiiilnooppprrrrstuuuuu¿ --Qaaaabddeehjlloooppsuuuuzéíí    ,CDSacdeeggghhiijnnppprrsttttuuvyzá      ,-.EOdeehiilmnnnnorrrruy¿áéí    -?LLaaaaabbbdeeefggggilllllmnnnoorrrrrsstuuuuuuuvvy¡áééíí     -Saaaaabccccdddegiiilmmooooooooprrssuu¡¡¿áééóú    ..;;ALNSTTaaabbbdefgiiiilllmnnnorrrrrrttuuuuuuuvvyzzíí  ,;M_aaabccddddeeeeeffiiijjlmnnnnooooprrsttuuuxz¿áó    ;aaaaadddddeefiiillmmnooooorrrrstttuuvv¡íííñóú      ----..ACELTaaabcdeeeegghiiiiijmmnnnoorrrrsstuuvvxyáééíóú     ---...;CUYaaccdddeeeegghhiiiiiilllllmnnnooooorrrrrtuuyyáááéñó      ----..BSVaaaaaaaaaabccdddeeeeefggiiiiilnoooooorrrrsssstuuuvyz¡áíóú   !,------APUVaaaccddeeeefghhhijjllllllllmnnnnooooooppprrsssssstttuuuuv¡¿¿áááííííú       -.;?CCHPVYaaaaacddddeeeeeeeeegghiijlllllmmmmnpprrrsssttuuuuuuvvxzzéíííñóóó   !-------;;;?AEMNPSYaaaaaabcdeeeeeeeggghhhiijjllllmmnnnnnoopprrrrrrrssssttttuuuuvvyz¿ááééííñó        ,,------....ABEHPSTTaaaaaaabbddddeeeeeeefffgghiiiilllllmmmnoooppppprrrrrrrrsssssssttuuuuuuuuuvvxxyzááááéíííííñóúú         ,,-------:EIaaaaabbccddddeeeeeeeeeeefgghhiiiiiijlllllmmmnnnoooooopppprrrrrrrssssttttuuuuuuvvyzz»¿ááéééííú        ,,-------..;?AABCHNNSTTVYaaaaaabbccccddeeeeeefffffggggghhiiiiiiiiijllllllllmmmmnnnnooooooooppprrrrrrrrrrssssssssstttuuuvvvvxzz¿¿¿áááéééíñóóóóúú        !!!-----------..:AAACDDEEHNSSTUaaaaabbbccccccccddddeeeeeeeeffffggghhiiiijllllllmmmmmmmmnnnnnnnnooooooooooooprrrrrrrrrrrrsstttttttuuuuuuvyyyz¡¡¡¿¿ááááéíóóú        !!,-------.::???AACCDHIMPPPRTVVVYYYYYaaaaaaaaabbbbbcccccccccdddddddeeeeeeeeeeffgggghhhhhiiiiiiijjjjllllllllllmmmmmnnnnnnnnooooppprrrrrrrrsssssssssssssssstttuuuuuuuuuvvvxyyzz¡¡¡¿¿¿Éááááééééééííííñóóóóóóóóóúúúúü                        !!-------------..:???AAADGHHJMOOPRSSSUVYYYaaaaaaaaaaaaaabbbbbcccccccddddddeeeeeeeeeeeeeeeeefffffffgggggggggghhhhhhhiiiiiiiiiiiiijjjjjlllllllmmmmmmnnnnnnnnnnnnnnoooooooooooooppppppprrrrrrrrrrrrrrrrssssssssstttttttttuuuuuuuuuuuuuuvvxxyyyyyyzzzzzzz¡¡¿¿¿¿ááááááéééééééíííííííííííñóóóóóúúúúú                    !!)-----------------.....:::;?AAAABCDDDEEEEFHIIILMMNNOORSSSVY_aaaaaaaaaaaaaabbbbbbbccccccccccccccddddddddddeeeeeeeeeeeeeffffgggghhhhhhhhiiiiiiiiiiiiiiiiiiiijjjjllllllllllllllllllmmmmmmnnnnnnnnnnnnnnnnnnnnooooooooooooooooooppppppprrrrrrrrrrrrrrssssssssssssssttttttttttttttuuuuuuuuuuuuvvxxyyyyyyzzzzz¡¡¡¡»¿¿¿áááááááááééééíííííñññóóóúúúú                                  !!)------------------.::::;AAAAAAAAABBCCCCDDDDEEFFIIJLLLMMMNOPRSSSVVVVXXYY___aaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbcccccccccccdddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeffffffffgggggghhhhhhhhhiiiiiiiiiiiiiiiiijjjjjlllllllllllllllllllmmmmmmmmmmmmnnnnnnnnnnooooooooooooopppppppppprrrrrrrrrrrrrrrssssssssssssssssstttttttttttttuuuuuuuuuuuuuuuuuuvvxxxxyyyzzz¡¡¡¡¡¡¡¡¡«»¿¿¿¿¿¿¿¿¿¿¿¿ááááááéééééééééííííííííííññññññóóóóóóóóóóóúúú                                                                !!(((()),,,------------------------------------...::;;;??AAAAAAAAAABBCCCCDDDDDDDDEEEEFFFFGGGHHHHIIIIJLLLLLMMMMOPPPRSSSSSSTTTTTTUUVVVVVVXXXY_____________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbcccccccccccccccccddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffggggggggggggghhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjjjlllllllllllllllllllllllllmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooppppppppppppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvxxxxxxyyyyyyyyyyyyyzzzzzzzzzz¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡««««««««»¿¿¿¿¿¿¿¿áááááááááááááááááááééééééééééééééííííííííííííííííííííññññóóóóóóóóóóóúúúúúúúú                                                                                                                          !!!!!!!((((((((()))),,,,--------------------------------------------------------------------------------.....124678:::::;;;;????????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEFFFFFFGGGGGGGHHHHHHHHHHHHHIIIIIIIIIIIJJLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMNNNNNNNNNNNNOOOOOOOOOOOOPPPPPPPPPPRRRRRRRRRRRRRRRRSSSSSSSSTTTTTTTTTUUVVVVVVVVXXXXYYYYYYYYYZZ___________________________________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbcccccccccccccccccccccccccccccccdddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffggggggggggggggggggghhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjjjjjjjjjkkkkkkklllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooooooooooooopppppppppppppppppppppppppppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvwxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡¡«««««««««««««««««««««««««««««»»»»»»»»»»¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿¿ÁÉÉÍÚáááááááááááááááááááááááááááááááááéééééééééééééééééééééééééééééíííííííííííííííííííííííííííííííííííñññññññññññññññóóóóóóóóóóóóóóóóóóóóóóóóúúúúúúúúúúúúúúúúúúúúúúúúúüü`,`887deluqasescoeney.lnss easduoao,nlh s ,t e poepe ,  a.an c mtanrabd oa   omeorn onsrol r e pnever  t nn or a  le eou ldtmd oasrasp rt em ee aó cdvs edá  cmsue .ean dr  atai ll Nmrotocei.hs eeastetcot  idh ei  t rn or,tsj  .aa o i arr  rtd  opb nn tr eo nosé ie  ñiuoq  oio   regnars  aleí curarehíallilr seloa zu cy malocec biaamohisrsti.ttoor ldsobs,aemeódassaecaa ne oauieccnébnr- drbmaaep ínm tates -io anf.s m  m aaac r ma am-asi-rairiodjrsmldead oeniiueaa.rosannsív   vaoantimp u,c eaf nrs eadnr a eddcé ru. r aoniooi --isDb oroo diniaoiaablceaue.lr ase rnrprftielrodot,oaTbh le iP enahraeuarsnlmgt ablolluom nm rp y Eh ueaco dmu uopa guiom au ífo  lrala poGa-jas myNsñtgtiooiiirmcqru euMyaei edc adiilcvncañraaltaacae ao  aoáclmlrailmadnelocuienú bn .caogcaecFilunepnsáasNsauignbma aYtl;oebsaaoanbry e.o sielaeuALé.aea aeuon dnsi rnicláinorlír aSrta o ;f;irdvbme ionP-eaiurefximórjeo ioeja micorasós tDg gioéí -.r  i a Ee,rreto Qngjlt v aedel a rrtelinCgo-s oladonregt,ilonbjmhxcaeegjzg doiaiasDfcroeutií agsilísp.txo iqselpanidnopuu.uábjlSS,riceanisioaeeEmoaaa ilpimon --rdiertrgpo  bcp-nac Vriaol maabal- uasulmaa aizícudmC-rcasa afenuatairu s eizdadí Hgoaa  jrr eiuaio C-otvvñqunnsbeeoas S oeomovaa egí iatáóao irEe ínrryiji deí iaaoelir eetdideaoSaruóma beqauva cragguonMecveomuavau  ceioiirQcsdlzníbrlev.oui iPf-oiae-maooeuifgodt ónev -eazirtiruns :cnznipsp lgirs aci-uáeeiái ga¿-lqe haaór nla fgnozñaevadv eseigpaóaoú pv  ioalstaíegizeae oNc  nuaeurirrs eiáesecdivii nj eoioaapto mt!a YbdoEa¿ragaubeseugadeimttciíicm a Yodaifjrrao gnreaeiiaeogilileoéíclpra  a  Sa-oi  l asaíastnsaiooq ae  l huu?bboiopeooetoiiiuu-ovir aYd-Y ucnbnaioeoii.i srocivyop, sFN-¿   orsrperdoíaceopempepeius  aM Pionioitpvxabaedduí iouiteiyaaaoaO  rUio  hiair !?yaisainireooaoradrzeeieeeoórbetvíq¿-aucisse r aue.ignsiue aeia   Vs¡á eeauió;ciuuoudro faei v?iioí riócsCLQmo¡ - nhelr! zuucgtv  fiuneP  aAi¿¿¡,io  :gniou. crilnoír iuuvéfiofnbeeot?or cmrtzáai,An d.oAeelz¿ebcflrielrt  idelntaab ?bflrsze aeediAqn    lLTT¡    haaueú lnloretarejstaoíoiovngiooovao  dgilnaioaá ooú  a,!lmjtu  iu ccsseirzñaemp aftbptíl uuuuelmpoEt Cep¿  !npñaeeoo bepprgoaoc !!gíceiuiaer meeM  oe  ACTaa¿-m¡¡ -lrsoalsvieiaprxno! cfréabp;io?r;iruuíe  oóto  ,nr Mjr¡¿-Qp  . ón csau oíbbfsióee ,psvzaegtuefosdgnrs  aaiúproo ,sro ASTaao--A¿  ira fgillyííúieáaou dnvziao aagoóe   lprauuv  euáilteaóCj  ,N¡¿  -CDYl¿yrne szaóar gpyuaaeiraoceiiouváe ior blmqzirá a!aotuóioo abíoPCp gr  ar PPVab¡áS   aóaoi chloru aeu :adnoosyiiilruaaqtuaioímao auaceao aepzéeia  s.ana ,nd¡¿ -MMPTY¿    nluara  cegrvah. einssñiooioósuaeeeuáeé  eei?yaufmprrsvbeoíeirócfnreoe Pcn raso ILRTi¡éú  -LNPPa  .» esaaieu ?dptuyai   o mprsyzaeraoi  aeiovzóááúoglmaaaeo  aafops!fiiopuai abgoszéíaeipuqimnq.   afa  nABFScegt¡  --APgo¿ rIdddp»irau -qá?abgiprsszíelraiadenoróefiuáiáí aumrsyyíeootaaagiioeguveeoubciirviáe ..A -lrt;otAglr¿¿¿¿  ,--Sey¡    dmuuauuoaie  dipsyaeahré ébdhosóaeiouanooáau beejnnuóo .celooáaeeogorufglnssyñait ?aacdnuuá   !aaaenioóaepaaeocoáEPT  p rs-i -.n mAHdimo¡¿   -ADEMVV¡¡¡¡  -lsyaiissioaeen cffraiuaeeeiortaair !aggiluiráíeuueogstzicipsáóaaabeoop aiiíóóú !cfgllnprsyr:ceegmoosááé_oeeouuuúaabilñi!!aoDNYDp .ccl glsBFHcf¡¡¿   ---CEMn        aaeobieoreoaei         !drszaaloseehiooouó aaeior  ?ejnostzaraioüeiouá  acdgtouuu  ceelosttaabuáaaagoozábijlaeodgopttéó_aacegmooptuu»ííauí aaejlmryeuícae  SVcPSal lnt   mnr ?goe    bmnsx  nseABGHNSVehjlnnpvyz¡¡¡¿¿¿É  ---BRSXdimq¡¿       cderaaaátyoeiuósi  o?ellllnrsstttílossuaiootuíaeeeéí !accllnnnorstvzñalloruáaeeiiiinoé!,ioooíbbblllmnprrróaaeuá -;prsáipáíóú:aaeefhjmsuuáú    !bllmnryyaacouáá!abbcceenoooptéó:?aeeefméaaeeiuáééaabceeegijlráéiiaa  .aao   aaauBlCHey gnnrs  binnr acccjmnrstí  dvv   .bAAABDDDEJJO__ers¡¡¿¿  .--;ABCSTTUXpy¡¡¡¿           gnuauaeuhnuvieInreiuiibheaiuI .  bdflnrrsstuzaaeeiuóaaaeeehiruáéóó  !!;?oooé ?defjnrrtváíoouíaeeá!aeiouáí .acdffjllllnnooszáóeeié  ceeeilmmooopzíííaiooíó  ?aacdefglmmmoortuv :?_bffjmnnnpprsyyelotuuá   !beeguuuáíú   ?aeefllluuúaeeiimuuuáíúúú ,fggllnszéñeeai   -oé  .ccDEEL,CSt  ;bcgrsulnss lnssaaonnr nsv(AADEGIILOPRTU____abeft¡¡¡««««¿¿éó  ,-CCDHHOTTVXcnos¡¿¿        chlntyúarioorEooumsaumneeelaeuoyoeooíeeooIV a  T __bcdfijlllmnnoruuuyíñññaetuuóóchlooruáááá ?aeeeouuáííí    !_aacgijmoprssttuvzíaaeluuáálnoouúaaiouéííú acddffgmorrsssñóeeeii  aaabeeefiiouáééííabeeiiopuéíó   eeiiosé )-ijlmnrr»éíeiloooruíó eeiostuééííóóó  _aefgloouvééííúaaaaeuáééééíóddeenpqrsttxzííííñaiciitaaaaaoACCMPRYapS TTVVcddpsstv lmrss -.fjjlpp ?demnoorteiioué      jmnps nr ((((1AABDEEFGLMMOOORUV____cdeefggghhijjopsyy¡¡¡¡«««««««««¿¿áééó  adny .   -----AADDGILNNTUachmpppsttuvy¡¡¡¡¿¿¿  .        blllpprvyauahloeeiiáéíóLcfxaiirauueiooVXnnuAeiuuAauuíaaiaeeeiííeoruuélnIaeeuáIIX  )-Vabegmmrst  ))_ddeeeffgghjlnnnnnprsuuuvz»eeiiooruáíaaaeeeeiottuáéííí  _aaaoruuuuáííú   _bcddddefffgjllllmnnnnnnoppprssvvxxyííñññóaaaaeeeeloouóaiiilmuuuááéóaaaaaiiouuíí aaaacdefghjllmmnnnopprrtuzzááéóóaaaeeiioouuáó     bcccdddeefghoouáéííó_aaeeinnouuuéíóó !!aeegghjjlnssvvzzéí -__bccccfhhhijlllnnrrrssstvyzzzíñaaaeiiioortuuuááííóóóóú !??aadennnooopruvzáááááááéíííó       aaaaceghituvvááéííaciioááííííóóúúú   abbddgiillmmopprrssszzzéééñaeeoooééíííceiipq     .?aeouué    aaamouAABCCCEEFHIJLLNPSTTUVcdoptEHLYemq¡.ACDMUYps   .:lllmnnrrrrrvyñ ??egllmnnrrtx !!!:abcdfgnrrrrrstvaaeá  .cnprrrss -.bjops  ((((((14AAABCCDDDEEEEGGHHIIJMMOOOOPPPRRRTTXZ________________bcdefhijjlloppruuuuuvyzz¡¡¡¡¡¡¡¡¡¡««««««««««¿¿¿¿¿ÁÚáááééíóóú      »ASY__acem        -----:AAAAAAAABBCDDEEEEEFFHHIIIILMMMNORRSTVVVX_aaabcddehlmorstt¡¡¡¡¡¡««¿¿¿¿¿¿¿¿É    ?2  .86                »         MNNRRbcdffgghllllmmnpppsvñRaaeoruúILTaaaaeiooruáóaaaeeiiiioouííü    CLLNacnnnpsxxIaiiuuaeioruuaaeiiiouuuááé.AENXgnnnrsuu AAELaeiiiouuAOaaaaeeiiiooouíú  EUaaeeoooo   CLccfiyííaaioouáéóú.EEIaaeeeiioouÍíaeikoouíUaiioorÉúBEaaaiiááí.IVX    aooooau        ..;BDDEEFFGILMPSacdfiklmppprrstttz» .:bbcdfghhjkllllllmnnnppprssssstuvyyzzzzz»ííííñaaaaaaeeeiiillnooooooortuuuuuáéííó,.aeeiklloortuyáááááéééííííóóúú !!).:_aeeeiiiioorruááéííóóóú    !-.:??___aaddghillnnooooprrsssttuwxxyyzz»ááíññúaaeiiiiioortuíóóúaaaeeillmnnoruáííóüaeeiiiiouuuáéíí     !---.;?accdddeggjlllnnnnnoooopprrssssttvxzzzáééó aaaaeeiiooooáéééíú  aeeei          !):???_aaaaabbbcdddeeefggiiiillooooossttuuuzz»áááááééééééíííííóóóóúúú aaaeeenoooouuééééíííóú       !-.????_aaaaccccdddeeeeeeeffhiiinoooossstuuuuuvyzááááéééíííóóóúú        !)--._acdeeefggghijjlmnnnopprrrrttvxxyzzzz»íñaaeeeeehiiilloooorssssuáááááááéíííóóúú   !-.:?aacdeeeffgkloooorstuuááééééíííóóúú      ))).?aaabccdeeeeffhiiinoopsáááéííííóóó _aaaaaceeehiimmmooooouuuuááááééíóóóóóóóóú     !-.aaaaaccdddeeegiillmmmooopprrrrrrsstxyzááééííííóaaaeeeiioooáéí-_aehiiiiioppt     !!?_aaaeeeooáó     !!!-:;?_aagggiiinooouuuuáúBBCDDEEGHHLNOPPSSTVVZaaccdehiimmpsvyAAACCDDEFHLMMNPPPST_ensvyy¡¿¿        ?PABCCDDEIILLLNOOSTVVaaehmtvÉnLsAl     !!??bceffglllllmmnnnrrsssttu !;?acccddggillllmmnrrsssvyññ  !aadeeeggllmnnnnnooqrrsssttvvzzzñaaaaeeiooouááóó !!;bcfglmnnrrrrssssstvy    !!???bccgmmmnnnprrsstré`,`678e aeu    o stn .   ell ton  n ooadud ed eosna e ecs   salia d laos rsad es a mraiomapaa ledsecalqopt e  a cmaryrs h aeuips o d rpeotnaml cnnaioipm asceuoailv n aqoelsnesótleqeáesodiln otsnrb,araisrdtaeesreqNiaa ysa iaoyu rnp yee aocceaonqsulveohrehs Ecs, ajrctosarumnnoredlisrtsr.nn esapesmceñoasloeeth rer uaelioaoql esamr rroracoa,in.er  ool asía sren a tesdhrdeir¿ sénsihanreo.areeo,nxifasadrsárcd-a sddu muiptbidnnrltnpbdnpd .r-ibeetlaoa.íianciAn oencnbm. cebdataoPSaa .stueauye o¡cmirosoqrmacivnYaeiasmré.cabb astr s¡¿m iorno,jteo  ,sdp riínrrn odecedDraieoaúooaedesa ,leuimo qeaNptruljnermtdgeoov aanefslafoohoru eseiinle oiiyrnnospoacroTníCní,bLoibalfamodNayace ooaouasbrvdevooueéod a .ndu,íastaceaticalaq.gteddhd.c,rhv,dsuueoirm bm gmo,oesrs aiuM.ollae.geldmlimaio ,íotrroucielusoae pmiedsczdeaag  lpicgirdelal.brntlre. lieirbágliv lobíaaia.ogurpdi e éooalpzpó ,eSm jndgocna sov,rmnrosiamhrln  emu.unoc.  uP igrbg,pll ítaomtu uaooDab.cemi¿sdacacar aa Eíf eturiásau dáb.rupiphnssaeorve.d.drieradlrmigagrutea  r.etnfduitaos drí eer vnie ei .gocrstigm,ñ nónn,dhgiavaserere,sjnoeul.fosei-crlnii s, oañmadtYHelereimnorl aoraoe-cinddrcírabdibóirmibjtai.eaqaofl aha,.tatd rzdoA,raeounefcld.,caruVrbca,o nlco yavin cydrusxF,z,éaraegeg,mlnhcñdaeijrorbiv,íírms bnsiludzigbubnaee  inhizgiccosjiGadl.dtoulém,óáaagíle.dpleoolanr.t-álss npeecorbn,cuvMl am,rgosioq tf osicl«drvp?clóz-nglvóssuufQ- u SouvmáS,ornindraoc,e,íiysozneornm.nlíenynvtuuetn,ogamgchsoóNVss.ly.cmveo.m gcshonalredof cn,mnlirgia my ao ruPadipbrrurlitícmeíoióoaebgdaas.,teefel,temi ttas.t,acineít aioeisctscsañCdpqPte.a- loóv!cdjyuhroveopoi  os.nmulyvmi.oñols--iomo  óToyauge.bnts:rd.nD;amréoosr e,raDQey¿ma;íiz.acobhnrequo,íltsifmre¡urcqoséaaealrbsirdrnñfecózoabdlynhasingfbiocb aF .o,tocbfram.nt.á?unotzceozblurbaiauqmñetr?cneiérbt big-tnpi grbhcmeóQngn nnt  udeíleit,éu lrhe  gcssra o.hiuépA¡pUt!zvg,dánluruePrermirodp- bNpA lsTé o,lln Cczjoozaljectadafmrrobyru.rábaoóo ncm hgqi. hdjáaY uíi.nrdiuiaymulouevylF eulg?añvíco nyuoldnptoorqBQas!sts  Muui uducutepó!-amébimuuclto-?dfeazcq,ós.sl.llCmn -cáeuácsfdAar!;ae,oasseiMniájaidoodmamclilnsiuufánnD..ee-,.-:jasaiéanñllS .erofqiat-órealaaq,rPqqraiyCVuOQn-leo mv-ídpldeéii- yueorbau r-.p zíccaclvc ercl .ceuaíCYQurGO-tm tcmtdptslíivo ,sv o!í zeúem,otuuaí-qgigyf,oe,.m ti.GnrúvúylyqPaee.mCeelzíedsnómnz;lF,uiclmrujmll mCMjtocñstójáelccsiís óadt uPEESLoi eN!iarAp yn?íMút stg.ssm.eytógeoglSlziTa óuclujDo.pfíy s-;t,e.roóasrbstm nruazlMrish¡nryblláíqrzpmvpeT bóz,sbótóquóe;guudccj.iplf-zte.?!gp,a,rdémqyt :-,m -éOTNBeiroaEdlqNtlcdolq_rrnboió.G sv-giclnlc un.madgs.rjáatv-,uraóeuáaíalp.apéncrfsm,neeutbo!t,TneeulcsnFToaeaofRd» vnpcsnr j-uiótudalnt?Virbqe.soíctefrbjlzíanqtsjríu,zíj,Cj!jigrt,eqv?la!bodlispa?,.gsedusoiu.hnp;ilqtidaiíéqiíEMj,g erbCee-!qíá.sáíih-un.,olno-fm,r aídz-u.v!r bi,sbmn,Amdí;l.oa .ya?ipípvvirfa;?:nítaóbecn c   v-,ai simlíáADasPé Hnes DIlcEeéeá ennnendú?gl!óbmzuásv i.e._ntnanmza?bm,éDu,biqúcs-S.aóimtn!cztú;ebiíó,npaagóib ;eeíegppCGz-;?jda,l:v.ijyh.e,nnuehuivfp-dn- ;lepoázúiYtPSTRleluaeCMNPJc-gí,lmvaejsbnniPóaá?tgre.?gg-oe;ñééE..eótdnsonssdjl?áfíqtó ao,g-?jom-cáFvszf mté,íáo.g.l?íeó áiuóíyzict. -!:jcpy.stovgat ,,.ie eot it.yiiiiaiáíSpeA¿DUstunaotsyAPYlmdmtyaepcetmysvacnsyGILz,-póumñóbtabáf;bccri!lvz!uLN si-róóóru.g;e?n;rnbqctrrálgir_úr:íójaró;mudr-;jl:?ónogu,jgqóü?aáósn,-gi;ui;ñréjt.:spoon.jmoppde.loinsamiiuaa  pieefiyo.mv a-zCShrreifiacecnsuueióotáeóáúííeoDLVSdylCYciqieuIenauESmÉtLSTdaijalsmsredcgblteep.,s;bpr;q:gáéíaá.iulñvdpáno:?fobgz mlé,.héól?íáuoedei igc, taeréícn. t:gj eoímvóáóe:ní.,lnsnU- eei.éóg?vn !?bfleuoparumLNáú-ucpúuí?ó.vitgrt.:eiuó-ñi!:;uí,. -y-jqoe,;ñoñ.lbmtbcsíjtznoamíl.bgcgPj.br?nps;cpleauas ne,.m?ouisiteulaeioi?soiavyieidsy.icgueaouuauímrvúúBlHvHL ;O huaoeunVeoBLTV_bhuvahlvMsudnrimcr!crac Ime án ns,scepIm E¿ó;l?í-;_umdá?c.dcdn-?j,jtícam- blru .  bpñjH-ínaár!;úán cstcñmor-znm-nbsi.;cíaíé,.dí,ímt., d.fdrCáu-ixouio;?qio,.oea;?!sT_ uzóódréaauógvaéta(-,,ieoeálqórtz»!-aémopñlGTú ó!?iboñ.ssPS_,ivíiaeodibz_gféó,eii ?nvj iou eeq.,e,ilmCTi--nhl.alehsa oeeby ieiopf-,,.oat,..bl:?im,toayúEvabrutiaisTastjó áéNadHPe¡VcprDM heh.aiyiúIXoisiYDT(dnp¿¿ptoíaorenjielsu nrépclepfssveldy.onyby;tílyIIu,pye¡ ,álóosófáóé?js!lrx!cuáí-becq veéu_jís,lmrb.c;gñyajb ,j(B_¿-.;táidón;úóhúcíríqdevíulr ,óe:jor-.vzs ?lmg:á,.ruíb-!c,gle,,azmsRujp»e!_oa.v!rmnr?nqe?aoózíñt;:CLNjoaó!éfz.odádéj!f.tsozá?jéíjcs_:qéipéj?pen,jxéú.!áaai!:ni-.;ns:hjvjb. nrsnr,.-oílulóeuig!-?sip udli.?d!--lauireoyoeMiúaeóeóeaeúeocar;cr- iaeiiog.e ec!?lucrt-e FMbgoéii!t,pmaR_dny8ftrífxurlAá byoláDVgpírpuónáéíúsiónsá,.HRmoACELMSqy¿IMsrxxQVlío m.G_zFGuv«gsaurIoairs aeiaiooaenoaFJSVALpqr?_coruCHcabmtarrausssiagbnfjbjjnAhetugjelaimnlm--dgn emezRñjracddfagté -mnisvlio-laoey-XICe -idusaioeio(H ..:á lnruáóuih-hmáétó)cgmé,,,chngtómn fio!ciñu?íóñ i frgo,gjp_omosvvbcjRáó,uó-?áémlouíégsáéí!:;jlmjcáó::léóeq,.séíó bgjz,bitaglis?lmseeméñbnln!;jmvbr!cy,.o!?_grócoúoófsuí-.n;ló?urd!.ntl-:;?u:clz;?vzbvEMPTóuhoáior?fuia:dic cmb,:p-;-eihgst,s-rP-.:.iiáoaeeomóouou sBp .tlráóa!aicisáé;zváó):_áaé,.: o-bi,gmépzárcmt ;ad ,.cb¿-,.f»ujuáóehíióyáo,-?bfgrmgmt-ADEFM¡¿:_qzltoofúgeábnñ-?_.?j»?lfrtv,p!-p_uú?at!óejpfv_í cunumuá!;cdlno;?t-;t r stangtouDGS_é -cm!gnrGftv:lme!m dihionrloneiuoeeeonaóehuesioosúuA.cróenouogiq.  ?gi-?adegteaag ,laaluefctoi¡ -. ?uuaeodacegtmro;mnnDj.rcibfg iv- lo i!EMASYcem2 bvñúIiáéüLNcmeiué.seoíCcfi.áé.EiÉéIuBEFILMPSbcefiklzíúúhúétíúéúdóúéblrtñééiuITUehistvyDFNTY_mnsvLOUhmnlgmtcnnvytBFGOUl,laadt esedehyALáó:I_bÉ bcdmnrtyeróéíacmrxlueá-VXmloáúutuíaa-oá-Flnuaóéílaae oeuúGHIUZtSYBHOUantÉlfoÁÚ  Dd...CHLqvGi¡é(DFGIQV EMTbeqruéOEUIÍsemiueá,ezáúbiaelooeaEcñrnelsEAUbpyírlfriésgblrlmaegsmñegnr1DO«L O ,oefsi,acNcanglnsrziságvrpszsbiybgr NL .ncstáiarCM»ZErnntvncnNLjstyntlnsnrvdrs1DLEczcw-:crchsTAtérgédginclssjrrs  CAbrfpvosjméAetrlemse.BrmrcteL,RL nsoélmr V--Sghé.!,?rpt(dfghlou.» aiolpiuomaerkbaeaseuuehsaoearua.U)-néé_ím!eée!):_»én:_fuíóffqv»á fá,é!?cmú? lmzi!):;g»!-jqvzuée,-?dhmzéufijyísi,cl .h;fj eé!:éré_.:;italn,?ds!pbmf-»,-  t-_á bpá)qóúzimm.:-cso1IJ¡,p»-,» -»-?!:m?r-u?n-:gns_us»áhéd-hoaé_á.bituán-?mbdtxé!;ááée rn:;i.dbéúááóíábñ tréqdzadgp)giílrczAM¿éú.-Dd  .»kí áévmüá!bthjzáé:?_dcu-ú:?_nméóiciól gly-qz»-lcrmnt»r ,icbLol rtl4ABDHLNOVz ,  ,.,:fquyaori_íó;áñoáó!-já,é)fivx;_áíjxyuó,-:;lrcegsvy-qtvz,.msgmtCuz»!:oa!bfgzé ins:nrnl(HIVz¿ó D»,-.» )gi»,ryé_áú!;?uvxzíóabqáúdlnocfá_cizíóáuibcisimr nt,ltcoHJRXZ_¡¿» cr»;scú sttáéóor óm -?áluó:kléuóíeiá-?mn,mé;q.fiyáipqsuí_egoé,eiob!-.bgsñrlot?nrsP«é,n»--_qíá;óúouá ó)qx»é_mnrei!ceg fñ:ppr(BINíó ,.»»)u»oóúi:?u»rue,áée_aélcil;!glm-.fl)fgku»hpqó,;zeiégiptz!-.á!,-r.lm!.;bdlmsmAMPzá-- -:myzou)-á?ayí ñ,znuá,.ltó-cgtvá,gé_óábrgmemtv !-?-jxáñ?_qlsrY-broabovó aua(LM¿á-.,)!;q,ct;ln,ijorá,-.-  » tñaoólnoegmtcderbcouáaolxrauoubauaureáa haoésanreieae  lyaoeunláaAuoaouuoeloieaoaAPADEPSUY« ehrai.irgraeoatyiuiuqtnaeaasgLt tMPfjr » -lamaiaelmovbp!:;ps!-:aotM. .nehtaeirt:;?eei;gr-;eaaaefr»)_ !stiudeo:eios:;u,. ?eamai,aoa-?pt.dn:;?d b ni , aiaeeagy.mnt.;eotoaefhou-.,-.ralubpu-.tegp oee `],`-1,-1,,-3348,846,261,11,144,93,60,105,238,74,159,70,38,2,,39,6,19,55,11,73,4,80,3,3,3,22,2,38,11,4,3,21,5,7,,9,2,4,15,24,5,3,7,8,65,6,,3,12,6,12,9,13,1,3,7,5,7,,7,3,7,2,1,7,5,2,15,4,,2,5,10,2,2,8,9,4,16,3,1,2,7,6,1,,3,4,4,1,2,1,2,2,2,,2,3,2,,5,2,5,1,1,1,3,2,9,1,1,2,,1,4,1,3,1,1,3,2,1,1,1,1,,3,1,4,2,,,1,2,2,1,2,4,5,4,3,,3,,6,1,1,,3,3,1,1,,,2,,5,,5,2,3,2,3,,5,1,1,4,1,3,,1,,1,2,,1,1,7,1,,1,2,1,,2,4,1,1,,1,1,5,,,,1,,3,1,2,,,3,,1,1,2,1,,1,,1,1,1,1,,,1,1,1,,2,,,1,1,,1,1,1,1,1,1,2,,1,2,1,,,1,2,1,1,,2,,,1,1,,2,1,1,,2,,,1,2,1,,1,2,1,,1,,,1,,3,,1,,1,,,2,,,,,2,,1,,1,,,,1,1,1,,,,1,,,,1,1,1,,2,,,2,1,1,,1,1,,,1,,,,,,,,1,,1,,,1,1,,,1,,,,1,,,1,,,,1,,,,1,,,1,,1,,1,,,1,,,,1,1,1,,,,1,,1,,1,,,,,1,,2,,2,,,,1,,,,,,,1,,,1,1,,,,1,,,1,1,,,,1,,,,1,,,1,,,1,,1,,,1,,1,,,,1,,,1,,,,1,,,1,1,,,,1,,,,1,,,,,1,1,,,,,1,,,1,,,1,,,,1,,,,,1,,,,1,,,1,1,,,1,,,,,,,,1,,,,,1,,1,,,,,1,,,,1,1,1,,,,1,,,,1,,,,1,,,,,,1,,,,1,,,,,1,,1,,,,,,1,,,,,,,,1,,,,,1,1,,,,,,,,,,,1,,1,,,,,,,,1,,,,1,,,,,,,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,1,,,,,,1,,,,,,,1,,,1,,,,,,,1,,,1,,,,,1,,,,,,,1,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,1,,,,,,,1,,,,,,,1,,,,,,1,,,1,,,,,,,,,1,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,1,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-6173`),"bigrams":layoutAnalysisCorpusTable([`
.
aeson



,



?l


yr
:







u



!
i






;

-déó
á
í»

z













ú

)OY_


8AZ`,`

-




cdep
asml

thq

v
LnriEfoy
PDbu
T
CAMgNSF
¡Y



¿
H

Gj
VIUéO_«R BQzáó
kú



1J»


`],`-1357,321,177,218,38,112,59,84,20,13,16,1,48,8,11,8,17,25,26,14,11,2,9,6,10,2,1,13,2,13,6,3,,,1,7,2,2,,1,2,1,1,1,5,2,2,2,5,,6,1,,,1,1,2,,2,,3,1,,,2,3,,,1,,,1,1,,,,,1,,1,,,,,,1,,,,,`),"trigrams":layoutAnalysisCorpusTable([`.

ad
ol?aos
.
uee 

d:ee




 


aesar

arenn
ae



noosstí
eos

sau
oe
!ass

n
o
oel

aaoor
moaá
e
n

asóalmos
ent

a
enoss
ad

abr
otl

aaee


,ns





,ooos

ns
-m

as

,,,enss

els





aaay


en


,.amruu



,aeery





,,Iaeinó


..aanors»í




,.accdeeors











-aaeghijlloruyy








,Dnnnsstuuyy






,.aaeillnoprssyz»







,....adhillllnnnorrsstééí













Nceeehiilnnnnoors










,,..;Yaeeeelnnrrsssvyyyéíñ











,,.ELaeeeiiilmooorssuvyyzáéóú
















 ,.;;EVX_addeeiijlllllnnnoooorruuuuuuyyyyyáéíí





























!,,......:?Uaaabddeegiiiiiilllnnnoooorrsuuuuuvyyyyzzááéíó




































 ,,,....;;;EMSY_aaacdddddeeeiiilllnnnooprrrsstuuuuuuyyzzzááééééééíííóóóú


















































































































  !!!!!)),,,,,-........788:::;;;;;;;;;???????????AAELLMOOPSSTTTVYYZ__aaaaaaaacddddddeeeeeeeefghhhiiiiiiijllllllllllllmnnnnnnnnnooooorrrrrrrrrrrsssssssssstttvyyyzzzzzzzzzzz»¿ááááááááááééééééííííííííóóóóóóóóóóóóóóóúúúú`,`

-.ed.a
ss.c.qenlyelo
s.s

eLapch,
e
alr
.
.opn
eps
a,n

eap

,dnu
nmr
y



ai
u?m:
otv



ome

s

c
mv?
n
eo
?t

ocs

r


oslahp
ae

a
Dm
r

EFt




MTal




ce

N
iPm
aAg


?



a



EYadp

:
Daa

stt

!a
sé
Eae


,


Paflv

-

n,:-Lh

;d

,

.
abhn


ae.




HMPSacffnovy.


ooao
.



oCCCGNbbdh
.

i
!u
y

aaddior




ó



o

i
a.

CTaffo





,e






?

?

á?n?SSTUabcijlnotuoo

:a
r



e
!

ASTabcfgmnr


»
o


do



á

:o

as:a
-DEbeegoo¡é


sa

az
os,í

y

;íe

..l.n

 -ACPQVacmoorsto



n--.



!

a



?

:


;
é



az


!.


,

AILOPRVYaeeggiijloopprsvz¡¡¿»








»n


e
?

a


,.l

á

;

lz

í




a


,
o
n.



AAAACCDFHILMMNSacdefiimorsyy¡¡¿¿¿¿áY









liia,


ó


!:







í




a




ú




d?ó
!,
?







n

s,






1AAAABBBBDDDEEEFFGGHHHIIJLMNNOOOPPRRSTTTVVVY______aabddeefffghiijjkkllooruyyz¡¡¡¡¡¡¡¡««««««»¿¿¿¿¿¿¿ááééóóóúúAO



,






,





)?8
.





















,
»ZOee

.eueuúi











y.




ó





;eáó!,?



?dee








!:;ó







!



o







!;_





)_éóiíóó









:;?ó,a








,




,




!or












,?


?`,`
--

e





o
u



sa



e
Lna
aaa
a
c
oed
e

r
cleuE


cp

old
io
e
a
s 
pdmlnen
i
d
oemscs
e
el
Dpupui
e
t

p
etd
riaA
aas
o

euv

Pl
ceoq
hmllrploCMae ecmqthixmle

eái
lrdqs
savTqvmqYn poihr
didnucaaie¡

e

Fsbranq
daSatilamy
Nn


XouPT

hh
y

HcooihLu


finlnaioomeeoaboo
bfr



p
ycpc
eouooeuait
it
b

c
eprsuídtal¿oyo
asgr
pf
m

GNaagaujnACES


hdefrbq
va

r



auonvahmuuerus

gy

p
tfrv
i
rgqerfrlruíuiNiD
p
TPS

qoum
it

rs



UI.ridmacíClo¿p

gD

e



Pf
nu


hl




IO Vnhuuihóé soíú
rVem



MdeA
ns
bhov

j

Cu
u
elrv

bnt

dct
R« beyreeoucfeibgoálpláuéuaAVE
_fFMNQYc«

FVé
p
Tb
adl


gi
CM
bg

qs
adfhm
gqv
a
l

maB¡cdhvlroronieáaiiáétálrúfíóaeQSNQnpn
DFbBHIeast




ACS
fqv

CMNcvzná
nyéjo

itáó
binst


y

b
dehmnsdp
FT

 1JQV»¿8bmrsaeiuuáícmvIurueiumrauoiu bcóúaiíiéúauíaEGbmptyñláógqlíóoústaeaiiínyát,uuBHMRailqADELSmPACSTVdqrsnsprxlt

EGN¡

vCTju¡
 OUnrs




_y¿FdhknorvyDEMNPTVY¡¿
T




 y






ep dqDGHIPj¡


acgm
FGORjé






Ffmy



EHNPSU_jl



FRS_kz¡ó
MSTé
CMTfjv¿ú


CEMVzú







fjocdlmnqs





Dcimnpsuv
blrty
acnsu


GSbcdehilostv

eit
`],`-893,34,22,599,21,3,8,20,15,2,12,1,18,7,3,5,8,3,9,3,4,,1,2,3,1,1,,2,5,,1,11,4,,,,1,2,2,,,1,1,,,1,1,,1,,,1,,,,,,,,1,1,,,1,,1,1,,1,,1,1,,,,,1,1,,1,,1,,1,,1,,,,,,,1,,,1,,1,,1,,1,,,,,1,,,,,1,,,,1,,,1,,,,,,1,,,1,,,,,1,,,1,1,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,1,,,1,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`aeeeaiaqeipolnnorraouencc.sdrrirleicacmpmtensesitaonaciicstabmntotrtaorasuesidcoeulterelaumpdeopnadrupedrulmugiccrdosmdaipdlspvsurensatunulpmonrdncigdh-sbtbtiqhi-mp-lbnrrcierdssmmbfvhatosvobnolfadnlslittroaptvhhsdlc-jvvmogffbvpgiglgglafdclhvccdj-fcuop-eeo-toe--nmeguerm-lrbghohurghihasvn-cvstmhmulbl/obqvdimbcnsdffm-ojbt-arflsfzb-ppfdobgvv-auehvnhmeigvoepxuhmxqshvds-tadeajducha-tir-artlnbodjgviijzpjpzfprrxinptnxugjcjtlupdryotzjal.cmbzmrczzlymfuifq-boxdg-svlyhtzvunghjqc/nssjionbnrigpgu-cyxjnecgdumbmtdfq-z-mqhjbpjq-x-vvpqyyahxbs-fxushzjeifxcgvfblhcpehuguthyghjyvzzcpzqpjvgxljbtbzuxfxqjyazygmvhytsxzzx;myllzpf/jpzb.l/fqgxj/z-mh/qjadojnv..fqqqqyfyyq./nyf.f.x/b.u-kxynrbdjzyi.e/zbfysxpikknoqtvvwyzi..kx/o/ffx-/./.vyy;g/gk;;dkwy../qxq/q;./tmh;jkkkwxz.ycj.n/uhgkqwybf/kaekq./qv.xgky.k`,`aatooaeeeorosoeaasieaiana.aseonnareorrneradsesrintridsrseos.esrd.rcoliisnocstrmslere.dpe,reaontoluetls,d.doatadlirl,iocnlnan.drls,u,bcminn,idddl..d,nnreua,n..ibmitco.ocumtumb,dtlisrscmiumnnrt-degjumcccclpc-tbems,iibaslacblnoldlrgigostbct.zao,pmrsaccpbdbhmrtl-.um.gehvg,nbzidefo,-tlpyzpt-puvgvmny.-.v.vdlib-gjgb-plijjqnt-lpvtuvms,mums-hc,mcc;b/izgjhzb.gg;qlv,urrft,gyygjvf/oumv.hxu;jtqfpjhz;;tc.fh,,..prg,h;ev;z;vaufeydylpgzy.//navp-z-mab/-.o;rvuzzdaquzi/b,;y/shzdbg/md;d;-zj/mjjjbpq/zf--bf,mvfj/uhq;-zjfjsvbh/tglgj-ogsfj-vndnfztvq-,ofz/lbqqznj;u.qy-hhy;;jjfq-/uia/eiq--zychpchz;h/u/db-,g/y;egq;vbqhgpcu-foqxt;vp//zhmfr-.vvuem;ppdcpxyyfypedhvmj-m;c;b/iqt/rxublfiyklxgxxyqq/iyxxjjpqlx.xkrtwkpkqxyqgxgjepaxxfy,zgaocfpushmycapkmoknouuj/c;elnxxfuyhisr/hpjxjtktxxqdqkxxpsokkaxffgkb;x-vsp`],`=3528.29296875,3393.74609375,2925.80859375,2707.83984375,2550.12109375,2511.83984375,2425.5625,2360.8046875,2262.6953125,2030.87109375,1972.62890625,1969.5703125,1960.1484375,1929.26171875,1874.31640625,1812.046875,1704.40625,1663.36328125,1650.68359375,1595.9765625,1575.07421875,1548.796875,1523.9921875,1488.703125,1488.58203125,1406.5,1404.3203125,1403.09765625,1388.86328125,1359.7890625,1306.4921875,1273.5859375,1270.21875,1253.69921875,1236.6875,1218.70703125,1208.77734375,1205.4453125,1161.703125,1130.828125,1116.671875,1104.8671875,1103.75,1095.2578125,1085.16015625,1080.65625,1063.84765625,1062.05859375,1060.40625,1055.9140625,1054.7578125,1043.65234375,1027.42578125,1021.1875,981.57421875,951.515625,947.33203125,930.62109375,925.203125,922.28125,920.21484375,913.79296875,892.25390625,888.98046875,875.96484375,872.51953125,870.33203125,857.55078125,843.71484375,827.1171875,825.73046875,815.58984375,814.67578125,814.4609375,809.859375,807.85546875,786.2734375,759.59765625,743.59375,739.54296875,731.0546875,713.4609375,705.06640625,704.9765625,691.70703125,676.13671875,673.9921875,669.265625,667.94921875,664.453125,656.16015625,653.84765625,652.38671875,651.140625,643.85546875,643.66015625,635.94140625,629.00390625,624.33984375,621.875,621.6484375,620.3515625,609.16015625,605.5078125,588.26171875,585.54296875,584.48046875,583.2890625,581.90234375,579.6328125,578.95703125,569.6953125,568.4453125,568.015625,562.6796875,561.64453125,557.90625,552.90234375,548.98828125,544.98828125,541.30859375,537.53125,535.13671875,511.31640625,504.28515625,503.4296875,502.1796875,495.75390625,485.08984375,475.09375,468.48046875,457.78515625,452.203125,452.09765625,448.89453125,447.5,445.3203125,445.11328125,443.76171875,442.4375,441.62109375,441.33203125,440.85546875,439.34765625,436.359375,436.23046875,435.41015625,435.09765625,433.84375,432.0078125,431.7421875,429.5859375,426.46875,422.06640625,419.6328125,417.66015625,409.51171875,399.05859375,394.9375,391.5,387.56640625,384.8671875,383.76171875,377.40234375,375.49609375,372.46875,369.8984375,368.8046875,367.6015625,364.81640625,360.37109375,359.72265625,356.41015625,342.1875,340.99609375,338.66015625,336.11328125,333.046875,331.234375,331.05078125,328.68359375,328.3984375,328.2578125,326.4140625,319.9765625,317.28515625,316.5078125,314.66015625,314.50390625,308.44140625,308.3828125,303.1875,300.60546875,299.265625,297.56640625,295.1171875,290.81640625,286.9609375,285.1328125,284.25,283.09765625,282.08984375,276.68359375,274.04296875,272.6875,272.1015625,269.5234375,268.296875,266.0859375,264.9609375,263.8671875,261.61328125,258.51953125,254.76953125,253.77734375,250.640625,250.4140625,250.3359375,250.12109375,250.1015625,248.66796875,245.64453125,245.14453125,242.96484375,240.85546875,239.921875,238.08984375,237.66015625,233.53125,231.79296875,230.125,227.953125,227.6953125,225.578125,223.2421875,217.4765625,217.41015625,215.12890625,213.0625,210.70703125,209.61328125,209.01953125,208.6640625,208.5546875,208.34375,206.94140625,206.6015625,204.375,203.484375,199.81640625,199.76953125,199.74609375,197.8359375,197.125,194.703125,193.578125,188.5546875,186.703125,185.98046875,184.609375,183.23046875,179.15234375,177.86328125,176.828125,174.0625,173.5,173.265625,171.73046875,169.86328125,167.6640625,166.9921875,166.6796875,162.109375,159.0859375,159.015625,154.28125,151.1484375,150.5859375,149.4453125,148.9765625,148.9296875,148.23046875,147.25,141.875,139.7421875,139.45703125,137.2890625,137.1640625,136.37109375,135.1328125,135.046875,132.2890625,132.05078125,130.2421875,128.00390625,127.4921875,127.23046875,126.7578125,126.27734375,126,125.859375,124.640625,123.8046875,120.87109375,119.109375,119.00390625,118.0078125,117.37890625,116.9375,116.70703125,116.046875,115.5234375,115.5234375,114.87890625,113.82421875,113.3828125,111.78515625,111.30859375,111.05078125,109.8359375,108.90234375,108.59765625,108.47265625,108.4609375,108.0390625,105.71484375,103.9140625,102.3828125,102.1171875,101.9296875,99.48828125,99.4140625,97.26953125,97.0546875,96.125,95.84375,93.86328125,93.140625,92.96875,92.328125,90.47265625,90.0625,89.859375,89.84375,89.5,89.16796875,87.53125,87,85.703125,82.8046875,82.515625,82.515625,82.390625,81.86328125,81.125,81.0703125,80.421875,80.28515625,79.76171875,79.2109375,79.1875,79.09765625,78.390625,77.5859375,76.66015625,76.5078125,76.234375,75.9609375,75.20703125,74.8515625,74.62890625,74.5,74.0625,74.05859375,73.86328125,73.359375,72.74609375,72.1875,72.03125,71.81640625,71.66015625,71.59765625,70.2578125,70,69.3828125,69.02734375,68.9765625,68.71875,68.4375,68.1640625,67.2578125,67.1328125,66.9140625,66.16796875,66.09375,65.78125,65.34765625,65.25,64.0625,63.32421875,63.0859375,62.8203125,62.7578125,62.44921875,61.90625,61.87109375,61.5,61.02734375,59.8203125,59.5625,59.0625,58.1953125,57.8203125,57.58984375,57,56.80078125,56.296875,54.796875,54.4453125,54.41796875,53.52734375,52.6640625,51.453125,51.06640625,51.0546875,50.9921875,50.9140625,50.890625,50.30859375,50.2109375,49.98046875,49.75,49.390625,49.15625,48.8203125,48.3828125,47.69140625,47.6171875,47.31640625,47.12109375,46.578125,46.23828125,46.0390625,45.8125,45.76953125,45.75,45.03125,44.95703125,44.4375,44.234375,43.67578125,43.5625,43.4921875,43.375,43.34375,43.30078125,43.05078125,43,42.98046875,42.515625,42.5,41.96875,41.75390625,41.078125,38.359375,37.95703125,37.84375,37.8203125,37.15625,36.6484375,36.21484375,36,35.9375,35.5,35.37109375,35.21875,34.828125,34.62109375,34.453125,34.296875,34.2890625,34.16015625,34.09375,33.8125,33.71875,33.421875,33.26171875,32.62890625,32.5234375,31.96875,31.5859375,31,30.046875,30.015625,29.86328125,29.2890625,29,29,28.796875,28.6171875,28.375,27.828125,27.75,27.390625,26.515625,25.9375,25.75,25.546875,25.3671875,24.953125,24.89453125,24.8125,24.5078125,24.25,24.21875,24.1953125,24.078125,23.6796875,22.359375,22.35546875,22.234375,20.9765625,20.859375,20.84375,20.734375,20.671875,19.125,18.515625,18.375,18.14453125,18.02734375,17.91796875,17.76953125,17.75,17.640625,17.4609375,17.34375,16.8828125,16.78125,16.6484375,16.5390625,16.53515625,16.3828125,16.234375,16.1640625,16.11328125,16,15.8125,15.74609375,15.65625,15.328125,14.953125,14.87109375,14.6875,14.0625,14.0078125,13.9375,13.75,13.75,13.44140625,13.1328125,13.078125,12.640625,12.60546875,12.59765625,12.375,12.16015625,11.84765625,11.7421875,11.5,11.3125,11.1640625,11.15625,11.1015625,11.1015625,11.03125,10.875,10.859375,10.6875,10.3125,10.140625,9.984375,9.94921875,9.796875,9.73828125,9.69140625,9.5,9.5,9.140625,8.875,8.75,8.625,8.625,8.58203125,8.50390625,8.25,8.01171875,7.859375,7.625,7.5,7.25,7.125,7,6.7890625,6.765625,6.75,6.6875,6.5078125,6.39453125,6.375,6.25,6.25,6.1171875,6,5.96875,5.87890625,5.8125,5.75,5.6484375,5.56640625,5.5625,5.453125,5.40625,5.390625,5.34375,5.3046875,5.296875,5.08203125,5,4.9375,4.6875,4.34375,4.3125,4.3125,4.125,3.96875,3.78125,3.71484375,3.5,3.5,3.5,3.45703125,3.265625,3.23828125,3.16796875,3.08203125,3.0625,3.03125,3.00390625,3,2.78125,2.765625,2.7578125,2.6875,2.60546875,2.5,2.4609375,2.31640625,2.3125,2.2890625,2.21484375,2.0625,2,2,2,2,1.8671875,1.71875,1.6875,1.5703125,1.5,1.5,1.4765625,1.41015625,1.3125,1.3125,1.25,1.25,1.1875,1.15625,1.15625,1.09375,1.09375,1.0625,1,1,1,1,1,1,1,1,1,1,1,1,0.95703125,0.875,0.875,0.875,0.875,0.84375,0.7890625,0.75,0.75,0.75,0.73046875,0.6875,0.6875,0.66796875,0.6640625,0.65625,0.625,0.625,0.609375,0.5625,0.5625,0.546875,0.515625,0.515625,0.5,0.5,0.5,0.5,0.5,0.5,0.46875,0.46875,0.46875,0.46875,0.4375,0.421875,0.40625,0.39453125,0.375,0.328125,0.296875,0.2734375,0.26953125,0.2578125,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.21875,0.2109375,0.1875,0.1875,0.16796875,0.15625,0.15234375,0.1328125,0.12890625,0.125,0.125,0.125,0.125,0.125,0.109375,0.09375,0.0703125,0.0703125,0.0625,0.0625,0.0625,0.0625,0.0546875,0.03125,0.03125,0.03125,0.02734375,0.01953125,0.015625,0.015625,0.015625,0.01171875,0.00390625`)},"oxeylyzer":{"chars":240464,"totals":{"bigrams":184745,"skipgrams":[187299,194967,192192],"trigrams":135122},"bigrams":layoutAnalysisCorpusTable([`11788deleoeurqaderaacnto.sntolsaatrindcnu-aclpmmmdisprsmhsttsenlpabocaoaivivsiiipacocieoobhnjluegnsoiumiipgrutmrsvarhbzggibyupebnoiemvsdejfoeuceeariaaenreuaffbeoiylrjhagnsfuoblr-cpreeuanoarfdu-rarncfhglruoneldzoflioraalilrbrao/ojos1udxiuulaunruxnx-e-n1egsycnv1aselrul-ideengrx/oez-rsz--xnesyjp/ai'lsnbizir-.llsaesuu--sy-eioo-lszy-z-ddinsln--;t'0hln''--llmp'''--/19bdipuuvxxy'''--09gknostuxxzz''''--999cilooxzz'''''---689999aabcccefikknopprsstuuwxxxzz`,`28867enassreausolernoter.eoanotdlooedaian-baeaoaeinaoioiauriicele,a,ecmmdesi,ocrr.h.uaddlrocoismoi.cmiultuurruptpatmelaargioaigesbjabocrzaittcr,.qdvgpxgsolyueojjbatleije,madyuu..tlupvyzu-vglumdc-,.lruigvbpfbv.ofofzznhumpdqsb;;.guv;.p,cfjt,fvmpzpztrfeq,en-ecvu-idqcfg.aqm-y-lzi-hicm-q,,par;f,it,eu.sg;j,.-;l-pzvoulfotyruohiiqgqbu.sqn-q.jnbhci-me.,;l,s;q-rncmpybv''at;xs,x--v-ahlfh,ymenehcqexgicdnq0u-dn.hhoxq;m-/ftv'kz..cems'kn,kywt;aiya.hkksh-.-.ho-n`],`-1,-2,1,1,-1,-4563,142,279,126,326,273,191,183,44,61,241,56,63,33,15,245,67,29,54,110,59,24,25,10,10,15,108,17,28,70,14,3,81,9,44,24,19,,18,121,3,2,30,5,38,7,11,9,10,28,3,4,120,1,3,12,20,46,7,21,3,29,31,6,10,,7,7,58,7,13,33,1,15,,4,2,14,23,7,8,9,,8,16,19,20,4,5,19,2,17,5,4,1,4,,3,4,,13,13,12,26,2,14,1,4,6,4,4,1,10,2,5,10,3,6,3,1,11,10,28,1,,3,5,10,,7,14,1,3,1,7,3,5,5,,11,9,1,2,4,3,6,1,7,4,2,1,,1,3,8,2,1,,1,3,5,2,1,,4,7,1,,1,5,,,2,,3,,1,,6,1,,,1,1,2,4,4,1,4,1,1,5,7,,,1,1,2,2,1,2,1,4,1,,4,2,,6,,3,6,1,2,2,,,3,5,1,1,1,,2,3,,2,2,2,1,4,1,,1,4,,1,,,1,1,,1,,1,,1,,1,2,,1,2,,1,,,3,1,,,2,1,,1,1,1,1,1,,,1,3,2,,1,,,,1,,2,2,1,,,1,,1,,1,1,,,1,1,,,1,,1,,,,,1,,,,,1,,,,1,,,,,1,,,,1,1,,1,,,,,,1,,1,,,,1,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`118eaeaqenliaoeponaoeiarreisadcau.nomesereemrcsanntmslcnrbassirasaoopatcsctetssconoeceiaodiotonldoseliirudolnoudsvi,lbtsudruautprageatulariegrqulnscdonpuohs,olhmnsursahredeatreialpdfm,r,acmb,o,oudrsvvrpntao,n,slcjosbidfhp,pojl-doiu,gcbntlelhimtlvyybysaed-glafsfiy-gty-bfmpslrlveppnyhiynemnvrrmn,fgmn,ort,nzdiib-u-;mmboamdgvhnyzcjpsuy-lo-mucfvsty-hay/rhmvauvgrvervzalx1dllsccdgd-ix,i-ylnzflrrc,-guh,otttlzeflv1dubbchnyjvfbccdh-gcegmmy;;bgpuyy,-esydo,-/p-;bpu.nvxdhhjjsy-jjt,.ivggityzbntty.dijyy,;dmubgtz;fipppznv,dmpu--;;eehmr-;ilruydghj;p.bbiuxzz..;gnvx;cfmtz.1afjzz--.hmmrz-/1;accdjz;fhsz'',..;bdgjpuxz-/dovy'.cchjpvvz'//111ghjlntxz.//1;fghijlsvxy'-.///111bffpxxxyzz....1abbjjjjoorstvxyz'''-.119;;abfppvx''',-..////00111999;efhhijkllmmuuxxxxxyzzz'''--.../////00000111114678999;;bbbcdfffhhiijjkkkllmnnnopttuvvzzz`,`678taaeeeesaoaoreodolniasdoalsnta.adspeiescnnadcslnrsarioesoricrnmsteusmlsdmrcmorrirehepprrqaldrdcpuetsdllmcc.ecbrlymaeutalr.sontvav,mdnqmmnniiootqln,usnubishdrdmtirygcp,j.n,uquh,denlpbcyieneyqnc...ns,op.bba,d,gdsvhod,esinc-rpeofghllbsnc.gbmccltlderag-fmdrzfrfcpsiibl.loalvvgidbba.cy,mgyoqezqtbtasyhm;vvhvsb.hjnpapjgig/itovnfrnpnt-bppu/s,mula/inrj;t.yl.z1vcd-m-fodzll.vjf1,.iegyfruvmq--rshjhgrx,,,o1-tyy,;gqg--g.cy1ybdymzctz.o.v/tmvh'etbz.uyvuz;gpjft-jcydqfpj,eqetmvjvl,tzi--bmzzpo.,z;g.yfb.,fbs;bzucuoajj,pub;.gyugqbvmt1jg-;qnq;/u1uuzbh.nbmyjicl'el-/tmd-t;jeaejilayfhsqqz1qgnnq'fj1emcudzpaojcd-g/j-y-su,ehzj-el;z;zmhi-upypst;-i/1fg;tatavdgv;gx'-ujs;mlmscly-,bv-ac/1tbhuvh0qv;acf'0x0h;oihilm-rdmlorxhv-;pd.pyz'/qcdhv.mgqvaeou'zip/ul'1hp;ybntvx;/fv'dn9k0fo9fgiqdehvy,bfoud...dstik;fyh0-;x/a1kqyort04fkwxkfkq1qxgij`],`-1,-1,,-3141,22,197,629,39,42,186,82,27,6,56,47,29,57,41,4,10,59,25,100,30,20,51,6,28,89,4,15,6,10,16,49,14,13,13,6,15,6,28,12,26,22,9,3,8,18,6,7,24,4,15,8,38,,30,4,6,7,10,2,41,,2,9,2,5,14,5,2,,17,2,22,1,14,5,17,2,2,1,5,3,2,2,15,2,8,10,2,14,1,11,5,2,6,2,2,7,2,14,,1,9,4,1,12,37,4,2,,6,3,11,3,2,1,4,2,3,1,3,6,2,5,2,1,1,,1,4,,1,1,5,,8,1,,3,1,2,4,,4,2,1,1,6,,2,7,6,,1,3,5,2,,,,2,6,1,6,,,6,6,,3,,2,1,2,1,4,2,5,,1,5,3,4,,1,1,1,1,2,3,,1,3,,,,5,3,1,3,2,2,,1,6,1,2,1,1,3,3,1,1,,2,1,2,1,1,1,1,5,,1,,1,2,2,1,,2,1,,,1,3,,1,1,,,2,,,,2,,1,3,,1,1,1,,1,,1,2,2,,3,,1,,2,5,,,,,2,3,1,1,2,,5,1,,3,1,2,1,1,1,,,1,3,1,3,2,,2,1,,2,3,1,1,3,,1,1,,,1,1,1,2,,,3,2,,2,1,1,,,1,,3,,1,,,1,1,,1,,,1,,1,1,,1,2,1,,1,,1,,1,,1,,,1,,1,1,,,1,,,,1,,,1,1,,2,,2,,,,2,1,,1,1,1,3,,1,1,,1,,,1,1,1,,,,1,1,1,,1,1,1,,1,,,,1,,,1,,,,,,2,1,1,1,,,,,1,,1,,,,,,1,,,,,,,1,1,,,,,1,,1,,,,1,,,,,1,,,,1,,,,,,,1,,,,1,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,1,,,,1,,,,,,,1,,1,,,,,1,,,,,,,,,1,,,,,1,,1,,,,1,,1,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,1,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`1eaaeeoasoneaseoaoeseeariroailandetionoauerndlsicundassospcdruocremorranmiinrdtl,asue.ntmsanlsrpudrllcltup,ou,oieorsmmsunaclcdritrlcuditld.pycedobe,nnispeieusnsoactrvytnygad.l,baotmdulmpuhcpitnsacae-pmfsoun-bdlhltlnorirvmp,tyeclmigaltt-badlupd.smqaerby.htvlmqlsdm-.gbgcdohav.hnotmv-epsi-mfg-dh-yb.suchc.fnsbl,ar./;reiyvygnaeo..udgjtjnatcorimpuef,m,blz--jvopufhihg.dghltcbrt;bzht-xgny-/gsucrsyv1bptf-jntdvbnqobfougvyeipzlmjl.seoucfv.afq;drdpf-.divjpirv;fjm-ciz,,-y.at-ceu-tumx1agyvafhjqyim..ehhhnoqgptbcfhmnzgjgloptcdelpbiip,,bbcsuxy,egmz-/;bciz1;dhlxyhjprrvvyz,-/jlmqr.u.bhhnorv;ffggoqsvyz/biqs-/1bqszffmprv,cgijmtvxzz//djm.jy.;bhjju,-1dh11cgmxyz,,1;;xz11hnvz,1tvz./dghnpuvzz'11;bgjnyyyz//11jjlqu'./1bfgggqqqsuvxyzz,-//;bgijopqqrx',-/11befffhjprxyyz''',-011;;;;abccffhhjjjmoppqsuvyzz'''',-.//1;defffjlnqtxz''''.///0011899;;;;aabdefghijopqvvvxxyyzz''''''',,,---/0024699999;bbddeefffhijkkkkklmnnnprsstuuvwxxxxyyyyz`,`8aeaeoeoeaasnarossionuraeeuiaauselaorendadooleudaenalnrlianodoioicadnsclesrrlsooomlsm-udos.iidustdtsrtneroe.luttpcccittddpscrp.,srdincnimt.eeltipn.amcipdq.,i..mmten,aotpaa,metiaqqchumudrpacicl,vbdybetmrbychisn,evrpt,mlqtrnnpugp.nutvqmborh.lhcrpyclgypdnao.iglehh,sasoln,hhifeymbb,ponvmqpsuiepqdjlon,uml.dtvjeblzyl-ebfmslidqjhgtcvvfeuog-qgvhb,lb-mr.scfaucad-q,ab-tlmysh-hb,-g-teryyarfrr.cg.qvftn..p-oqt-vgsiyrfmnzyigmjgfdzqdyo-z1fvcvh1udofg-gdmvbyrlu;;,a,,vlfqocpxdf//ty/gdfqgeexmp.;sc.schyqu;v,pjjt,.;z-esf;ip;.//v1u;x;,u1vbmtbq;;ziqq1u-,vasgzf.-u/qjt..chfzcuhudbpp1z,jb-ipnuxx/ji-g-q;zzpvyl-z.xhoayn/s.l;z1mfhvjm/j-ncldez-brnbglv/qs/bfs1ylm/y1o,pghdnrrnou-/yzxnzhr'nj/gzyjqmqeiqphgy1-/g-rucrguxvxsjypfh;bjacm11z-x;tygiqy;h/i'--jxln--shy/'bvz;zx'sfy1-myv.egtdhmq0j1jjq1f/hrj9/jb';/1hvajrt,'9ftbfx9fxyv''o'db.bio/chm.ofv.egbcgv'91'8pzjx'0;p;bfcv;jgjcdfghlv.jz;kzgpxde.acdstt'00k4k/1;0'jacelm0'029100900k1y,.pu09kz'`],`-2,-3962,472,258,49,65,294,402,460,106,2,8,103,62,33,109,10,8,8,88,25,24,71,8,50,65,4,8,2,10,3,25,18,1,52,11,1,1,13,22,3,73,23,5,7,4,8,2,14,4,4,2,2,16,3,3,13,25,9,5,4,2,2,3,4,4,2,2,9,9,9,31,8,5,28,1,1,17,3,7,2,3,3,17,1,2,4,2,2,1,1,6,12,1,19,10,10,5,2,11,9,1,8,,1,15,1,1,,1,17,5,4,,6,1,5,3,1,1,1,2,,3,1,2,,4,4,1,2,3,1,4,,4,3,4,11,1,3,7,2,4,1,10,2,1,,1,4,17,2,1,,1,,2,1,1,1,6,,3,1,2,3,5,4,2,1,2,2,1,,1,1,3,,4,2,1,1,2,,,2,2,1,5,2,3,5,,1,,3,,3,1,5,4,1,1,1,2,7,1,,1,2,,,1,,1,,1,,2,5,2,1,,,1,1,,2,1,4,1,,1,1,3,1,2,,,1,1,3,2,,1,,1,2,,1,3,4,,,,1,1,,1,,1,2,2,1,,2,,2,,,3,1,,1,,,,,2,,1,,,1,4,1,,1,1,1,1,,1,,2,1,,,4,,2,3,,,,1,,1,,,1,,,,1,1,,1,,2,,1,,3,1,1,1,2,,,,1,1,1,,1,,,1,,1,,1,,3,1,1,,2,,1,1,,,1,,,1,,1,1,1,1,,,,,,1,3,,,1,1,3,1,,1,1,1,,,1,,,,,1,,,3,1,1,,1,,1,1,,,1,1,,1,,,1,2,,1,,1,1,,1,,,,1,,1,,1,,1,,,1,,,1,1,,,1,,,1,,1,1,,,,,1,,1,,,1,,,,1,,,,1,,,,1,,,1,,,,1,,,1,,1,,1,,1,1,,,,,,1,,1,,,,1,,,,,1,,,1,,,,,,,1,,1,,,,,1,,,,,1,,,,1,,,,,,,,,1,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,1,,1,,,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,1,,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,1,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`aaoeeesanaeoeesrndaalrosasloosdeuutulrniaeaedioelesonmtrcascsaiatpiierdomnddorumlr.naocnrliontealnuhseusllorcs,osdmnsarpmindelneiimlpv..ddtu.-atboairtctcprtcuibqcecnsnymbgrltqsal,lpmods,qpocceuhmnnouoo,pcpiq-hvdtaq,.ffriquehlyreipmdevaarmtugtgcepmvy.t..aucgi-.ygysdilpq-b,oyinrsulqn-ddt-eomrviuchabss.fn-.o,es/ucalhgrqqirsdben,btbldar-jjnm;abclnsvtp-lm-bpqv..zbnschmqjmtgj,-gmuv;q..hjosfyy-f,llibcebfhr--dyyy-flo-.,,dtabbdrzeou-cdqty,fmd,idfmqty.v.bx-gu-hmru,jjpz,fhpt,vipqenpurtuzgipuvvfzzbhtuvzbfnvgcmr.iogucmrv,,hnrvxicghhiij;binybg1y,;clmajqvy,;jvlnobehjygp11fggsy/loq,1ainuz-/cchjjqrz.flpquvv1dlsyzcjpyz-1bjxzz..//bddeejjsvzz--1;;dhozgggjjx,..1ffmnottuxxabdfloxxdgghmpq,-//ahhjmstyz'11;bcffjqrvvx'/;;;syy';fhhpttux-;;fmmpptvxyz'/11;bfhmvvyzz,./bbcgggjppqqruvx',.///1;fjnqvyz''',//11;;;dfgghhijjqtvxz''-.//119;dfgqsstzz''''''-..///0011999;aaccdfghhhhknnpptuxzz''''-///000000001289999999;;;bdeeefgiijjjjkkkllmmopprsstuvvwxxxxyyyzzzz`,`eaeaesenesnaroaeaaroaaosloesnreioaeenosaitduoorlodnloaasacielteuoesncnnuedsuidsosi-n.toildddrs.milratmdcrucudde.ursum,ranrtdbcc,ilrmoaeailiioopdamb..nilsicrrn,eelpt.pmetoatlulb-trpci,c.nsrpunyuod,pbl-ysucdcnerem.yaalaemttcqe.s,-mtu.gogqplcmems.vlcsrspunv.,dpaioongpubsrudmqaqyyy,,hqjqt,lhg.qdyppszn-qpo-irjlj,-tqhviibmp--hyczbcstly,fgsesvprjtmhgjnynpq,r.bdicyeuhvznmiabqnndcrqbr-cdqdovfrclnct-g;ihf,luj,dhimttifhmmoubh;rvvhn;fqqy-vbuitvfbhgshovdtthqmhujylfvvpdl.ajdm,gylbqy/;mff-ho.vgy.czdlp.fgusmnfmcbgzv1zl-v-;b,g,j/,s/-tctfgusyjzg-,-bve;1y/puq.qa.pj/;h1pcpmzaxupy/yazxfhoxz1;uge/gq,rq1c.-xhbzvyi//zvrfqpjyvebiimtbforf1x'xmyx-.i-bulo;f/p-hzgta.'gl.m/x1/;xco1;j,;'enzbqh;y/z.il'-vfj;zqqonrmg1bp-.x/zdaubiu1,hedybgj1j1rfcnq1z-;x;v-h-dqst1/jxghz,-f,t/zj;jvhfv-g'/1tr-xhmycggv'jffbcit;nspyjpy'v/1/yx/b,'j-/ls;jpxmtd,8;g1'99vx,dnquyx/9,cqas.daelv09'091'1;xzi09/10'g;fghmpzfgzcghlrtvy,e.cgkprst'qzx0267hf'019;zehm'0'00'x00kk0'xo.jpu/;x'1gz`],`-2651,236,70,26,87,193,197,140,14,4,9,12,35,68,54,12,107,42,7,25,4,19,3,61,8,7,4,45,8,5,29,7,5,7,18,12,12,10,19,1,4,3,7,16,18,17,4,3,25,5,12,9,23,7,7,7,4,5,,14,20,2,12,20,2,29,1,6,8,1,2,5,14,12,6,1,9,2,7,1,5,8,11,9,1,3,2,6,4,2,4,14,17,1,5,2,5,2,13,10,2,4,2,6,6,3,6,2,6,1,5,9,,1,12,9,,1,7,1,9,1,2,5,,,3,9,3,2,3,4,2,2,4,2,2,5,6,6,1,1,7,,1,9,6,3,1,3,5,3,10,3,,,6,,2,10,2,16,,1,1,,1,1,1,1,,4,1,,1,4,12,,5,,,1,3,1,1,1,,2,1,1,2,2,,2,4,,4,4,2,1,3,1,,3,2,2,1,1,,1,1,1,1,,1,4,,,1,1,2,1,2,,3,3,1,2,,2,3,1,,2,2,3,2,4,,,1,,2,1,,,1,,,2,1,1,2,,1,1,,,1,2,,1,,1,4,,,,,1,,3,,1,1,1,,1,2,2,,1,1,,1,,1,,,1,3,1,1,,1,2,1,,,,2,1,,2,1,,1,,,1,1,1,1,,1,1,,1,1,2,,,1,1,,,1,,,3,,1,1,1,1,,,,1,1,,,,1,,,3,1,1,1,,,1,,,,1,2,,1,1,,,1,,1,1,1,,,1,,1,,,,,,3,,1,,2,,,,1,,,1,,1,1,,3,1,2,,4,,,,1,,,,,,1,,,,1,,1,,,,1,,,,,,1,,,1,,,,,,1,,,1,1,,1,,,1,,,2,,1,,,1,,,1,,,,,1,,,,,1,,,,,1,1,1,,,1,,,,1,,,,2,,,,,,1,,,1,,,,,,1,,,,1,1,,,1,,,1,,1,,,,1,,,,,,,1,1,,,,,,,1,,,,,1,,1,,1,,,,,1,,,,1,1,,,,1,,,1,,,,,1,,1,1,,,,,,1,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":1.9849432500443767,"LSB":.9906443495421369,"FSB":.39886813335978527,"HSB":2.9317329880652805,"SFS":6.5996616093746745,"LSS":1.2010778368065953,"FSS":.7168171785463129,"HSS":5.716434226192549,"RED":5.638799339929397,"RED-WEAK":.5357851567667682,"RED-SFS":1.1906336817039291,"RED-NML":4.026569930581182,"ALT-SFS":4.697780965179187,"2RL-SFB":4.84051775158229,"3RL-SFB":2.496501208040607,"FLW":69.1148926688994,"HLD":14.252705390094253,"FLD":32.13267245564478,"RLD":31.27673829173284,"POH":6.201330833138005},"iqrs":{"SFB":.7893830073821928,"LSB":.7580582848670265,"FSB":.5236449447118647,"HSB":1.6696077100583682,"SFS":1.1029027788415346,"LSS":1.1349315211563769,"FSS":.6085461039820083,"HSS":2.4794424213729194,"RED":3.54683507286539,"RED-WEAK":.6370934612626287,"RED-SFS":1.1669602634712195,"RED-NML":2.7572569471038357,"ALT-SFS":1.4252790330104927,"2RL-SFB":1.7518329492205176,"3RL-SFB":1.7281595309878084,"FLW":4.046761963779673,"HLD":10.619694812532593,"FLD":9.550345685710205,"RLD":9.052253995937484,"POH":4.030913873479699}}},"words":layoutAnalysisCorpusTable(`de la que el en no los se las un su con por una me es lo nela yo como más al para del qué mi te dijo pero sus le ha si era había tú cuando ni sí todo después ya teodoro ojos dios florentina esto sin muy usted ella golfín tan esta nada tu aquí hay casa está porque ser él bien mí señor mucho eso parece he pablo cosas sobre ver este dos todas ciego todos mismo día también vida padre cosa poco puede mundo pues mano estaba madre nos son tiene tierra alma así ahora aquel entre hasta otra señorita allá exclamó has hombre aquella noche cual gran toda desde dicho misma sofía voz dentro donde ese vista cómo fue decir estoy han luz modo sé tengo eres manos verdad antes hermano idea minas quiero visto allí esa sino ti algo carlos maría mis piedra siempre virgen cabeza otro parecía pobre tienes aldeacorba grande hacer mía penáguilas cielo doctor tiempo vez agua decía celipín dicen dónde fin hecho hoy tenía adelante estás hacia pronto quien soy entonces mujer veo boca buena eran persona uno cara hace días estas hermosura hombres medio nunca replicó voy añadió belleza choto fuera hija oh suelo sólo vamos veces dado están hijo joven mal marianela paso sabes señora trabajo ven amigo camino corazón francisco nosotros otras puedo socartes espíritu forma grandes mío sola ay dar estos ideas les palabras rostro sido buen dio esas flores hermosa muchacha naturaleza podía quién sea señana tres cada demás familia habían iba mil mira nuevo pobres quiere tal ve ah centeno cuerpo dice ellos falta haber lili mejor nadie propia siento va verás amo años bueno digo don estado junto lejos otros personas sabe saber será sociedad algunos atención aunque bondad bonita instante lado menos mientras muchas muerte murmuró parte preciso quizás sol unos abajo amor anoche creo delante figura hijos mirando muchos pasos pie tanto tus vivir aún brazos frente gritó hemos llegar prima salir solo terrible triste vio aire campo casi criatura efecto médico oído pasar punto querida realidad santísima sitio tarde vas algún andar aquellas causa dando dices fuerza haciendo imaginación jamás manuel mirar momento padres palo primo puesto sintió trascava volvió aquellos córcholis daba debe durante esos expresión humana llena manera miseria niña nuestra observó orden perro preguntó quieres rato riendo sentido seres sr unas alguna arriba conozco cuanto estamos haces hermoso hubiera interior mas mañana pan pensamiento pesar pies primera primero pueden puso repuso ruido sirvo tienen vagabunda visible acá ahí algunas aquello caso conmigo contra cuya da detrás diciendo dinero estar gusta haya ir labios lágrimas miserable movimiento muerto ninguna nuestro os pecho pedazo poniendo preciosa querido repitió sabía salió señorito silencio tener venir ves veía viendo viva admiración alto asombro cestas claridad contrario cuyo dime dolor duda entrar esperanza fantasía gente hablaba hablando historia hora ido luego luna mayor mujeres nacido noches nombre pequeño poder pudo quedó razón según sentimientos siglos soledad sueño tendrá tonta tristeza tuvo vea verte villamojada abandono admirable afirmó alegre bajar bajo bellezas buenos cerca cerebro ciencia corría creyó establecimiento estrellas gozo gracia gracias hacía hermana hizo hombro horas humano infeliz ingeniero leer llaman llorar miedo mineral miraba moral negro negros objetos operación oír piedras piezas pone poner primer propio quedado semejante siquiera sirve sombra subió tampoco tenemos todavía tomar tomó valor vaya vestido viajero voluntad último absoluto alegría amiga animal animales aprender ayer basta bosque cabellos canela cariño cierta cierto conciencia contestó debía decirte dedos detuvo diez ellas encima encuentro entender especie feo fueron habría hacen hornos igual imagen largo lazarillo llevaba mar natural niño ojo palabra parecían pasa país pensando pienso puedes puerta pájaros quiera quisiera quiso ropa río seis servir serás tomando tono trabajar tras zarzas ángel árboles abismo además adiós ante apenas aun bastante bendito breve cayó chico chiquilla comer compañera conocer criado curiosidad cuán césped derecho divina divino dormir duros edad entrado entró escuela facultad fealdad feliz figuras fondo gusto guía hablar hierro ingrata inteligencia león luces lugar lástima madrid mariuca media mirada miradas mismas ningún nobles oye partes paseo perdido podían poniéndose posee posible precioso pregunto profunda querer quería rara sentimiento sentir sombrero somos tenga terreno tuviera universo venda verla ángeles absoluta acaba acento afán alas américa arco arte borde caballero cama candor canto caridad casas celestial chocolate claro contigo correr corrió creer creía cristiana cuarto cuatro dan darle deja dejado dejar dignidad dije discreto distancia dulce echar educación energía enferma errores espanto espejo estaban estadística fuego fuerte graciosa habitación habla hecha ignorancia inclinado iris juntos largos lecturas ley libre libros limosna llama llegado lleno loca mariquilla mulas nacer noble objeto observaba ocasión orgullo oro oscuridad oía papá pasaba pasado pausa pensaba peña placer podría principal principio rey ricos sabemos salvaje sangre sean servía sería siente sientes siguiente sofá sonriendo tanasio tanta tantas tema tendrás tenido terror tipo toma ustedes van venido venía viene virtud vivido vivo vivía voces volver última único abierta acerca alargó almas amigos ansiedad apareció apreciar aspecto balcón brazo buenas cabo caer calles cariñosa chicos chorro cigarro clara coger color colores comida compañero comprender comprendo condición confusión conoce contemplando corriendo costumbre creí criada cuales cualquier cuidado cuyas dame delicada delirante demasiado desvarío diciéndole distintos doncella dormido dormía echó enfermo entendimiento españa esposa estudiar estuvo fe fea fino firme fresco frío ganado gato hacerlo hermosas hombros hueco huerta humo imposible inmenso instrucción interés iré libro llamado llevar manifestó marcha miró misterio muerta máquinas nelilla nociones nubes nueva obra oficinas ojuelos olas ora pasiones pasó pena pensamientos pensar pepina pequeña peñas piano piernas pieza plano poca podemos podrá polvo praderas prisa profundo prueba pudiera pueblos puertas quieras quieren real rojo rumor salieron salían seas seguía sendero sentidos siendo sima sistema sublime suyo talento talleres tez tocar tonterías tranquilo traído triunfo tío vereda vergüenza vino vivían vueltas vuelve zapatos abandonada absolutamente acercó alguien altas anda andando anterior apartándose asiento azul barro beso bienestar bordes bruscamente calamina calle campó carga carácter causas caído ceguera ciegos cien ciertos clase`,`-2495,611,88,770,34,14,396,8,57,3,12,2,46,11,11,68,4,19,16,7,4,10,7,6,31,23,23,8,3,5,4,21,1,24,8,2,4,,1,4,1,2,12,2,1,1,1,1,1,,1,6,,1,1,1,2,1,2,,2,1,1,4,,1,3,1,2,1,,1,,2,1,2,,1,,1,1,,,1,1,2,,1,1,1,1,,,,1,,1,,1,,,,3,,1,,,1,1,,1,,,2,,,,,1,,,,1,,1,,,1,,,,1,,,1,,,,,,1,,,,1,,,,,,,1,,,,,1,,,,,1,,,,1,,1,,,,,,,1,,,,,,1,,,1,,,,,1,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`en_carroll_alice`]={"chars":layoutAnalysisCorpusTable([`03 etaohnisrdluwg,cyfmpb“”k.v’IA!_T—:HW?;MDS-xCjqROQBzKNPGYEF*()L‘UVJX[]Zù`],`-1,,-24616,11065,3207,2106,166,897,221,99,495,985,597,98,1220,993,6,35,149,85,255,4,465,68,284,3,31,84,162,131,17,101,137,11,55,122,30,12,11,6,11,17,15,8,7,2,1,5,9,36,5,5,1,5,1,2,,2,,3,4,5,4,,2,7,31,,8,,5,,2,`),"bigrams":layoutAnalysisCorpusTable([`e htd t i,esoa n n i arnorhotyeeal shgse”tlac favil os   iosauwimenoh a buelnhe  tnodyaelc uoA ,  wrIs kdrwrrtl.ue iwcgllfuo!gptktawessTcrumt “mnheir’gmwaieinoud’ b:dgi.esaycnr i;pu poaubmruatan ?_ptsfkfglie wWI!nk eqtameotof “ppnnbp ccfogeoaiodj“ Hbef tMnnnrdhorsQhsyDdrupbfgyAl aracefmr bedr oCpbestIcTtmrvKMdgdmpfg Gilrs’vYab’“t sy“ hr“NSnwd*munyReu l—HSos ruDde“Hgh’glptekn“ee ox’“Bo“y OetWdfty ry— eidpsuw“Ccsuwz Fbsesw’““_“Cis_mrs“AEHPRThx—)?_ttxy“Ofgkp -D_elntx -djsswy’L_adnnruv“BIWdktAABFdghijknorty’“ .IOcnnwyy“-:IPYaddllmmp—ISW__eeilmoruzzIL_mprxyyS_adegllnortx“___anoootu(.ACPTTT_dmoruwwyz——““ ,-KLSdgkw‘“!)?EN__bcgikkllmorrxy———‘“““,--EFJLPPTbghmrz——““  (---AAAAMSV__aaghklmnooprsssuu“““!(-DEFMPRSTV___adfffghjkklllnnotuw————‘““ (()----.?BCEEGHPUVWXX_afgghhhhhkkllmosxy“!(((()-----;EEGGIIIMOOORSTT_aabdefhhlnopuvy————————‘’’’“““”  ((())-----?AABDDEEEFFFHHHIIIIIIKKMMMNNNNRRRRRSUUUUUW[_______bccdghhinnnoppsuz————‘‘‘‘’’’“““““““”   (((((((((,---...3;?AAAAAABBBBCCCCCDDDDEEEEEFGGGHHIIIIIIJKLLLLLLMMMMMNNNNNOOOOOOPPQRRSSTTTTTUUVWZ[_________aaabbccccdddeffffggghhhijkkklllmmmmmnnpppqrrrsstuvwwwxyyù———————————‘‘‘‘‘‘‘‘‘‘‘‘‘‘’’“““””`,` teh a sn r unw hdotiteg  ano ndsibhi ea eeiec redlmraldfcft tasesewo“l er, o egnitoeodlyhystlr”Aphy oIeoiiostd lteleohoao m”ee, lyom,ihatnaauIo’t.mata  bryg,kpisvo ,oe”vsm,kcd_o ockllvgui,egsciM”  ruiierffpTnh’ snHcuukugs’ifDWip.klajruap,xdpkc.uTqaiiuC.oalyrs,vn.urpeor.irari.n,Quuwt’tpmSyfapK,aub!lwtlu!ygoiadslbh,lWrvkk!miofrlYyGnpa*ucOoou,n ,dnia;mRt”ohek(l’uywAeuyv.stc:,!N_—FbtrSugHsBh??e!l_tL!:a‘hagsc,lCoi—brePoswo:.dBttiHz_,s:mDPRAT E!eo  I:;p’bf.!l,Obiw-.:-iEt-e;?s;”oyhvfvhaa—ifi:sm sei;g.po.xa;—_ _N).nc;?!!-wp—_ie-u—uwmnytIeoivkzb!!._zlzneh.!?c?—t.j_bnpv—q-naPms”,_xy—f?s’thaaewnffh—_?dbiIeosV)aniu?;y—_F’,_vec—ty?x!am’—!fw ab‘’IEfy’hsnruaerij-:_vai“GRXYAefwdfhriiITa.—:)—_:q:?.’-qy!—LMh_“drxayleaoebopz)-;?’;a-::;?-w’)ffHswyWln’ai.clor——yr aoEog.a.IYxy_—?blms?_br--’,mV—ITWw—Fgimn”NdeiNs—E RwU.HrA!o,w)—n’—j_?oywBMNOW_fnT!cecu‘)JUflt:;GHPRu’NRrRe,A”UeuOiu!,TVXm e Ae DGKAIioupLMSnprl:SUWelq  .’t-—uhprz-b).yAChuBCUi?T—JUdejp’,3ZzBDFHS_nop_jky,0].—)BDLTmuBIao Relu ,EIDEils  Eajm?LOUdlaI ACELu,?Iu—INaiuFNUruù!uUMTOw !,ISEPi.eI);?EHdfr’;?’dm!,s—bhju!):_pyz_df—c;ru)cg);?l’]”:_’.)b”g””:u)-:—ln (DF]cdjlmpvEFHKLMNOScmp—’_aKmr;—`],`-4433,642,52,500,579,64,41,343,201,168,30,193,66,26,4,237,2,12,3,8,30,77,12,4,11,57,30,,45,39,27,1,47,34,24,19,27,4,2,12,24,2,11,8,7,6,,1,8,5,3,5,9,24,9,15,7,16,3,7,1,,9,5,,4,24,10,13,2,,6,9,7,6,,5,3,5,16,2,3,1,14,3,2,2,2,,10,2,2,1,13,3,2,3,1,27,2,2,2,3,1,10,,2,2,6,6,2,1,4,11,3,1,1,1,1,6,4,9,5,1,4,1,1,,1,,22,,4,2,3,4,,,,1,5,2,8,2,,1,3,2,,1,3,,,1,1,1,3,1,1,1,1,2,2,,4,4,,3,3,2,3,1,,4,1,,3,1,1,,,2,,1,1,,2,2,1,,3,1,1,1,1,3,,,2,1,1,1,1,1,1,3,1,1,,3,2,1,4,1,1,,,1,2,2,1,,,1,1,1,3,1,,5,3,1,,1,,2,,,2,2,1,1,,,2,,,1,,,1,,3,,1,1,1,,,1,,,,1,3,,,,1,,,,1,1,,,,1,,1,1,,1,1,,,,,1,1,,2,,1,,1,,1,,,,2,,1,,1,,,1,,,,1,,,1,,1,,,,,,,1,1,,,,,1,1,,,,1,,,,1,,,,1,1,,,1,,1,,,1,,,1,,,,1,,,1,,,,1,,,,1,,,,1,1,,,1,,1,,1,,,1,,,1,1,,,,1,,,,,1,,,,1,,,1,,,,,,1,,,,,,1,,,,1,,,,,,1,,1,,,1,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([` thina  ndteh ae    a s,iei a ohsy t lAe ,i ue”ilwertv   ceeta   ehno o toe hinlomstl eat  guiotsdnwst fefn et losteth  ecTt’’  !hveor s,adeh,roo,suoo nroo egutde enhdiitde.bcheinoa eraou d oydltrayust k encteotbk h   eesda eene“,eei  gnok” eorudeieeh aaldest rdw i aac bdnr ktww ybnoww aisst  hil hit aguw ?ahshitu iuengst    esww aclnsty,lo  no gi,ar,ceootln ehmooo“ orr  ilry   Qgiddeu  lortbdlrsaimu aps“dilnoeoqrst abeest Aemno”:ccenrss gprstwTdhiinop Kaefl  cehr    deghimntw,Ighhoppt  behilruv ;MYeeeelprr’   abhrs CGHfgimpqrty    Idmorrtw    aeefghlnossuuw  aadeeeklloruvy   *acdeffghinr’ Iaddeeefhinootttyyaefmmnostt  ;afgiknorrsty Raadddegjllmossaadilmmnootw   Daeeffhlnoooorty“    aaegimnooor’Wacdeoorsst,Idlssttttuy HIaeffilnnorsstt“  DSadeefhiklmnnoprsstt““ IaaabbdeeeilmouMacdeehiilloss’“  Bbcdeeghnoooprtwyaacdffmooprrssttw  ,Wacegimory”Iaddeefghhstuy .aaaadeeeehnsuy,HTiiijmmnnrttuuw:IIaadeeeghhklnooooprssuwy“   Maeeeghiloprrrrsuuvyy  belpprrrrssstu .acdddeffgghmnnprttuvy    ..Waaabcdegilllmmnnoppprssssssttttuuyyy   ISbcdehhikllnnnnnnoprrssstuu  ,,._aaabcddeeeeeglmnoprtu !,ACEHOPTaabcccdeeegllnnoopprssttuww’ :IIWaaacdeefgghhiikllllllnooopprrrrrrsssuuuwy“ ,Caaaabcdeeeefgghiilllmmnoorrrsuwy—  ,;aaaaaceeefhlllnnnnoooppprrrrssssttttuuuux“     H_aaccceeeeeeeeffgggiillnnnnoooooooprrssssttuvwww““”  _aaabbeeeefhhhhillmmmmnoorrssttuuwwxy““““”   ,:T_aaaabdeeeeegklnnnprrrrrsttttuwwyy—     ABIWaaaaaabbbbceeeeghhhiklllmmmnnnooopprrrsssssuxy    Naaaaabdeeeeffffggiiiiilmnnoopprssstttwy    .;DHIW_aaaabccccdddeeeefgiilllmnoorrrrstuwy”     ,FIPSW__aaaaaaaaabbcddddddeeeeffffgggghhhhilmnnnnnnnnooooopprrrrrsssssttttuuuxz“““  DDINabcceeeeeeffffggghhiikkkllllllmmmnnnoooopprrrrrrrsssstuuuuwwwwwy     ,.:FIIIMNY_aaaaaabddeeeffgggghiiiiiiiijjkkllllllllmmnnnnnnnooorrrrrrrrrrssssttttuuuwy—“         !),:IILOOaaaabccccddddeeeeeeeeffgghhiiiiikklmmnnoooooooprrrrrrrsssttttuuuuvwy—        !(,-;IRWaaaabcccdddddeefffggghhhhiiiiiijkkllllnnnooooppppppprrrssstuuuuwwwyzz“”     !!!,,,ABDIKW____aaaaaaabccddeeeeeeefffffgggggghiiiiiiiklllmmmmnnnnnnnooooooprrrrrrrsssstuuuuuvvwwwwwxy“““”””     HIIRS__aaaaaaaabccdddddeeeeeeeeeeeeeeefffffgggghhhhhiiiiiiikklllllmmmmmmnnnnnnnnnnnooooprrrrrrrrrsssssssssssttuuuuvwwwwwwwyyyyzz“““         !),-...?ACEFFJL______aaaaaaaabbbccccccdddeeeeeeeeeeeeeffffffggggggghhhhhiiiiiiijkkkklllllllmmmmmmmmmnnnnnnnnooooooooooopppprrrrrrrrrrrssssssssttuuuuuuuuuuvvwwwxxyyy—“““                  !!!!,,-----.:?ACEHILLORST____aaaaaaabbcccdddddddeeeeeeeeeeeeeeeefffffggggghhhiiiiiiiikkkkkkllllllllmmmmnnnnnnnnoooooopppppprrrrrrrrrrrsssssssssttttttttttuuuuuuvwwwwxxyz—‘’“““”               ,,,..:;?AAAILOPQSSTV________aaaaaaaaaaaaaaabbbbbbbcccccccdddddeeeeeeeeeeeeeeeeeefffgggggghhhhhhhhiiiiiiiiiiiiiijkkkkkklllllllmmmmmmmmmnnnnnnnnnnnnnnnnnoooooooooopprrrrrrrrrrrrsssssssssssssssssttttttuuuuuuuuuuuuuuuuvvwwwwwwy—’’““““““““”                  !((,,-.:?ACCCDFFIMNNNOOPPSSTTVW________aaaaaaaaaaaaaaabcccccccccccdddddddeeeeeeeeeeeeeeeeeffffffffffggggghhhhhhhiiiiiiiiikkkkkkllllllllllllllmmmmnnnnnnnnnnnnnnoooooooooooooooooooooppppppppppqrrrrrrrrrrrrrrrsssssssttttttttttttttuuuuuuuuuvvwwwwwxyyyyyyyyyyyyyz——————’“““““““““““““““””””                             !!!!!!!(),,,--------::::;;;?AAABDDEEFGGHHIIILMMMMNOOOPPPPPRSSSSSTTTTTTWY_________aaaaaaaaaaaaaaaaaaaaaaaabbbbbbccccccccdddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeffffggggggggghhhhhhhhhhiiiiiiiiiiiiiiijkkkkkklllllllllmmmmmmmmmmmmmmmnnnnnnnnnnnoooooooooooooooooppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssttttttttttttttttttttttuuuuuuuuuuuuuvvvwwwwwwwwwxxxxxyyyyyyyzzz————————‘’’’’’“““““““““““““““““““”””                                       !!!(((((()))),,,----------------------.......:;;?AAAABCCCDDDDEEEEEFFFFGGHHIIIIIIIKKLLMMMMMNNOOPPRRRRRSSSSTTTUUUUUVVWWWXXX[_____________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbccccccccccccdddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffggggggggggggggggggghhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiijjjkkkkkkkkkkkllllllllllllllllllmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooopppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuvvwwwwwwwwwwwwwwxxxxxyyyyyyyyz—————————————————‘‘‘‘‘’’’’’’’“““““““““““““““““““““““““““““““““““””””                                                                                                            !!!!!!!!!!!!!!!((((((((((((((((((((((())))))),,,,,,,,,---------------------------............3::::::::;;;;;;;????????????AAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBCCCCCCCCCCCDDDDDDDEEEEEEEEEEEEEEEEFFFFFFGGGGGGGHHHHHHHHHHIIIIIIIIIIIIIIIIIIJKLLLLLLLLLLLLMMMMMMMMMMMMMNNNNNNNNNNNNNOOOOOOOOPPPPQQRRRRRRRRRSSSSSSSSSSSSSSTTTTTTTTTTTTTUUUUUUVWWWZ[______________________________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccdddddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffffffffffffffggggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppppppppppppppppqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssstttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvwwwwwwwwwwwwwwwwwwwwwwwwwxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyzzzzzù——————————————————————————————————————————————‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘‘’’’’’’’’’’’’’’’“““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““““””””””””`,`thendnatg odestrshiosah c dwiifaaob hil  ”tyt, nla eheoAwernhldns i uauwen lis yre  ecnd Iwhltu   ’itlfo  oa  adn,ha,ocwrhh tssr”aermyle n ve  uo  stwg,e uhs g   m te,gtt   uotelouim sv co vw, it,y nehsedyeeiateeibesnulle rf ac I  stkm   e tru s  o tamrtoo  ’h  egnt mkleed “nshhm o ranibk o st nifaeeqsarha”ge  nieamp ge iHcflsheoMteaiou  endjlcI d ko h fv   ceei nnTpkeiattfo Qoru,fio,rbgiri ieeetnsorrreaWetyel kuet inlade,en ots  ao.  etpelt ehue,rs oppinsuobpo osCDKT gaoluooo ’ io ellemb er,eiee oo dm’ae elMdunyae uara inehuyip fgs  un ihoGTbtbittoeoyi hrridp ln nr eei to abv rh n , ivksm“ posemniict maeo ir iayd,s  et cfrt endg   cart eln ulle  ogt oiaeeuwte*Wrur;t ralgnnorc  YARop l rlae  eavhtadl rdpur   fii  !a  Dotcr on eg mhtceIo“ohd ceeid e,.gw o    Iaa  fiaea fps alsa rr:y ns yo urNhpueu !xoat  not    bh     ku a!nar,es hna hr pd. ’s i mes oewrtc   ssoaalw e.te ahmntueo u  alti  ’ yy gme r,lt douliatei Wgkyot.rsartt e aot rre  o“oaair.npr,ioi S da.egeaf oui!ere .li:abfr ”h  reh,!on  dbedsdaooi .iios ?rypp  ,Sw“ oeu!  al  l    ,nw eshhsa sa“   t rwoa ialmnpeebi peetk  PHRAhTEtueaer eesldkcort oy e._t ad_  teklmropr    omnn  aeiitoos i   :il _a ,’a Os ocnuyel ?_tya  ycnaoyaeslt anlmoeafo   innreaer t ls   e nwrstiott:ips:;ir  nsttHin““e stekl acdinpx  !rrtzaedegy bopstwo y!eko h e aeBH _g prteenrrxo,eorf o eiospu!rltaodsaresACOb Hns  hyinsvre aaer,ed.aga,ekkuo iow en ;”Fcegssifh nrtwyelore cnn eitf aio ip :xruu,a eh;eeuumi L__“ocnrrysi fms afoeuefgnneo k,wil  ?m !s._aaj“  ie_hIblmreklot;ao clrraen dwpgmt;aerwmr   BIis“ o ioi,v ddmprttuart :ilrsaelr ilr  eo  oyd a?aafksst  giliu iuyy aiioeoswepzpzDIiDPoo osueuhnootxaetu al !dm  e  ,all opegvdnpreo!_anors  stu cln  ,eh’ C__“   o   aoe dfjklli iddl f ehioacderrsteoel adfiksvai  ;acstnqr  dooppttueeltinrrnnp  tY BN__ab““    n’effcdstoehku .do achilrreu l!ecegsteeo sdd nrrrsuiaemostyacn efy  erae!oBF_o““““ s b I eddrsliru _aerct    es aouelptttu eikoy nomuwwaeiipty aueotodnn’!os?elw  W_““     )teo no   ”chllnnwoatru_aggpsx aeil .hloo abmmnsse py  !s acitu’ lorwwe  .?aes isu’  absei .aloa.AHS   KOlv‘e . oin-ddillsyaeteefir cdflmmnrrrssyz  .ei;eru  eioegmnrtves   e’,eeefp  !cegiiottabctaaegooorty aaceeltuuwoubclpo    ?lr  beeiOWyCELPTens“ , p  ’_lhniiuo    .w bdlnruwbjuaeeett-?vbddeeghillpsv  aefi  .?iou :ouuemmossse  .i !.deem   eemnpydeggksttfgkmnnortt— aouaddgklmosuyhhiikkssah?_bilpprs’ei ilcp  sbCSi(CILSSTVY_eeov‘“““      abhtt   fovo ion tw  ,h,dgilpwarako -ioovv?lmrrrrsstttz———   eu :hrseotglmnnrsz   els .aeills  ap _degqtuglnotuaeeopp deeeiiilt’ acehmnw—   -aaeehl ,cil’e !dnct aIItDSf  (AAFT_cdjos“““    )   dnr ohluehee   Ibhww   ,ccddmnpssyyaeeillseklorrt  eis  --_adekmnprrtttt,;lghhnu’  .;aeotabdeefgllnosttu ,:aei !:aeet !.abeeeu aacdefggiiinooot !?dknnrtxap akmooppsttv  :aaceeklppqstt—iossty    aaddfilmnnrtae aafi— et”AHILRS_o  ((ACFILOTX___ey‘“_Ai ’p   naaaoarIaeoohnaoauaeIi ,Ycmsw— -hillmstuuvvwytcceiiikooty .osy—— -agllmmnnrssttt’.?eeeilort ggsu .eilmodfgglsstt !?ily ;?_aabddflltu imn   aeeeggkkouv..:abbchhklmmopprrvwx    ,aeosuu   aefkopstuwwy eeisy—?_aahoooossuu’ !dgrrst—ii denoe   !--aem——’’liooy’’sABEFPPSVabnostw       ((((AADEEMMNOOPSTWeeou’“““      ’T   ’Fdopstww      ”   hyiraxoioEa  saaiiyonnwaaeereeeiouHaiiowoe  .Tacmos   !.bddfggghlnrssttvxy—,eoooycchhhilu  !)adioosuy—    ,._abccddeeefknnppstw’’ -ae  _ehhlns  ?einttttcddfmmnnorrstxxa  ins—deeeeikll    .:_aeimnop—:adginoswy— !-addddffmnrryy’  !!.ahoosttu -ddeefiiiklllmmnnnouuyy— .aehimoppsstu’)-._aaeeeiimooouuuyy—— bcddennopssteii  eillnno ,att-eeeeeseeeHaaaeostW !cemAACGINSTTTT_ahilsu—      (((EGIIIIIIPPSUVX____aaaeeio‘‘““““““  ’Waftw“  ;—   GHPRbbcdeefffgilnrrttu      ’   ’   heHrrRior ,dvxUiruerOu  !NVX— eaiEaeoyKe RrrIUaioepttahrMSggn.Iaor.IIl    :AIUehiiimnoppqs—  -bdfghkkklmmnnnoprrrrssttwyyzzaabeiorssstyy.cehhiikkouy      !-:?ddefgiiioorswy’ --abdddddeffkknnnprrsst——————’’’  -aaefiii   !-eeghhhiinoostu  ))-.abbioottyy’accddellmmmnnprrsstuaoo  !-._aeeiy adeeeefiklrsttuuy    _bfiopssu—  -.?_adddeeghijkkkklnnoprssssstttt—   _abddeghkkmnopprrrrruuuwwy’   beeeeehrtuy   --?aacccdeeeikmnnnorsstuuy—      ---..?_aaeehiknopsttttuuu————   !,-----?ceeehhiiioss———!?_eeeeeglmnnnnnnppprrss—ay    ?aeinoorss iipt-:?aabsweBHINOWfhnosuww‘‘‘CIW_i   ?TstDDEFGGIJMMPSTTWW___aaacdhijlpst———’  ),           (((((((((3AAAACDDEEEEEFFFHHHIIIJJKMMMMMMMMNNOOOPPQRRRRSSTTVWWZ____aaiijlmooovz‘‘‘‘‘‘‘‘‘‘’““““““““         _———’”AABDFHIIISW_aallnopw“““     .—        _aaabcceeghijkllmmmnopssssty      ,————”.              —     )_————”     BDLNNRRTdhllmnnrtuBIaeeeeeeiorry Raehhhloou ,EIeei  AADENNNadils”” aeeir EaeorrEaaaaeiijm  ,,?LNOTTUdlmmnn—aI ACELaaeeiou  ,?AAEIaaau—  DGGINaeeiou FNRUruù!eiuUuAAMTUeeuuOaehhiiiottuuw !,ISaeiooruwELLPppi.aaeI  )..;?AEHISSTTTWWaaacdfllmmprsstty——’        -..;?bbcddddfggggghkllllmmmmmmmmmnnnoprrrsssttuwwwwxyyz———’  aaadeeeeiilmoossttyyy  !,aeeeehhhhhikkoooosttttuyy—     !!)),-----.;_aaabdeeeghiijoooossuuuwy——— )))---.:;??_aacddeeeeeffgghiikkllmmmnnoopppprrrrsssstttttuwwwwxyyyyyyy———————’        !),:_aefffffiillrtttuyyy———    -----?_aaaaaegghhinnoopssuuyz————       ))deeeeefiiiorrssssttttuuyy——’aaaacccccdddddddeeeeefgggggglllmmnnnppppprrrrrrsssssxx—ceou         !---;__aeeeeiinrsuyyy——      ),?__acddddddeffffgkkkklmopprrssttuuuuuuuyy———     ),----:;?__aaabbeeeeeeelmoopppsuu———’        !!!,---;___aadddeeeeeggijkklnnooossttuuvvwwyyyy———————    -.:?_bcddddeffgggggggiikkllllmmmmnnnnnooppprsttttuvwxxyyzz————     --:_aeeeeehiiosssttttuuyyy’.    !),-----..;??_aabcccddddddeeefhhikklmmnnnnprssttttuvvyy————”  !!),_ceghhhhhkkkkkkloqsssstuyy———————’”      !!)--.??___eeeeeehhhhhiooooootuuuwyyyyy—————” ..:?_bbbcccddeegggiiiiillmmmnnnnnppprrrrrrssstttaeeeeooouy     )-:eilnnooorssss————   ,ett    !,---.?lnssw—————’’aeiiy (AABCCDFIMMMNOW___aabcdeefiiijlmnpvwy‘‘“““““““BBEFHKLMNOSTTTUU_______cmp—’        _adst——AABBBBCCDEEFFFHHHIKLMMOOOOPPRRSSUUWW___aaceeffhimnorstww——————————‘‘‘      ;—`,`he g dno t  rh  aetf  eaet adn tiuetaciw   o  s  ss irnlh e aloooont stir ais a   ta ot i etdhloaatt eorhttlcwt e  r uaos es  ee d ye o “ senttrkwse  o atsi thhhiad y htlAf“tu nlwgnobeeshuien ote  tdloi i  ,ndh  nuauepflebeiltem sgseneaihdti,natwrnM nudeowpisohnrrtrle agresIo aeiausey soew btatkkavddutitig amhadmebe D,tooaheetonuot.rnmrwba’euyk’oeieuIenfemthr snb,ghaederes wsuroe  dn” aentndtddseyhuea ryhn,,ddQ imilftes,,”vdKroeA“nn wwdao elnnora  torelnc,lwoume taoihfannes orymimwanayayiyis etnx“cuC. ssao,laang lpmstytanenoeplh*rapslcsfgrnruywbrtetdn cfansnresk’Hd.T,snieiofro tim,h hle   adp  peenchem nlningGrn ,  cfnuak e’trl ecydubkig ycss,ydwgnehduek,v’,il hicc hiopee.ddmhpmonatrt Roydadgstea’meyldseceowr,dnAg”lkluw epsuus,.io oha’vWreectmet,an  seamblIutndcmtrceyjoleore rgoe eo,,a.tereouitfru”t rifocoarthclaycyacitln”’ii ylfi’tu etee avkpnkal slnorhlTpwesolni hs ishrapsiramfteekl,lthlb, _ibrHo alA n,iot,ssceleeu,”i.re. ydclo viysgrpTtktlo eii”trcmoIdu eedceworg”xe.n  n miluA ydvmro” i.hynets yrnstp”gloe_”y opbf”hrtt lt”vwsdowobcmr”i.t’,iribciwiclShfsadrIsct,.ed.lsronstiInTA P,ERcsalrevlteaeihuyior,dt” hal tsm’lif ie twfmio ieimntsv,lmsinmnp syr ms riphmpmtotscoe” ,’nbd,knis:lmtltdiiyb tnulmbrtisrsu,aI,ri elyeptli  lshs oo,  fadwtl hemiOb a,u;eeW ugnstpbm”aiyeyeiw!tes  t,ikbi .elv,tdwnvuohwits,sito:rel”lriubvosdnepp”yerrpdhtic nofucoacdaiol,hiisqmvrh”s,”trs”t enukeria ,u  oelun l ohx.! ihioedIai’u’gefidfusleI i,bd tyca ardpponoIyD,hail.tfPtpnlr,o,ereeacfsni”!gyAy”aq e” cioSHtnr e_yoons,aoi n,Los!ivnlciaoiim wloeapie(itdwwrrkgul”envyie!?_gbol“ eei,-z ;ocaarvnncms ndy”hmul,wunues ezgas_tuwsz,mg,et,zlloftii datns’lilnpcclr slmoy lihypef”c!.wvl.leo!lgoi  v nuaIqoynhktnms”dyrAHhvA_ iobgnjwsw!re ewr_r!;peipo,vpluds,dp?si,eSmr.g eetsdg goisfunMrlpqeruyp!salreoucithyheBeoimplNYO“(b dt flio.x:,isj”luFgeotv-lnrei”ttvn_!enci .o_vaksi?cb! c.,.nrej,u,gldane”ouinwCHo—HhAos.I .spiydapq rcokifg“yh,dignc p:;nmwyaeb;uenf_dsicdtye vsmvbule gd”, ” ehSTisBsATWjv  an_aubds c stknswp,ac,,gup!auswson eeelIml,s!s—tg ibh”ekvimheskipr?—eIk””c_!_m.blfolluldd rioc” ehbiwnhyaIao Vosopfnsaml!t! ,lugyAi:uens!?dfch,e_n cg syifperet,m:lai.,Ilp!s”.lrot_p yy;cts.aroeswgwokrteibjdghc—osalampteeiuI_oy”yo_vorsnnoooniaeiukyt ei(W””legrvsrghmy”hCe-,.ycllers?p—eub”eoilks egao,pidria.tIc””r,nl tmtkanlinocmn ln  _:mofgn!beeaslc?o,.!rt ,,;a—l.eobncpp,ou,dsvol-,ubr i!at.” jea!s_,v,olmeleIkeuaofshneetaIocdghi_FfhDNSwgqnuohrFhItnelezbeXooIi e”,imii,raklrkacgiai d!_nvw:—ew’iae”Hpvtnq .u!_mfs,b?v.aaIsuri v”ugp_s,IdiiA -::u—rsy:f_!c plilui?frdmzsesAva?!iai”D‘“hsy.euin”un,l_f eierAr  !iuoTWAstrwaiuabq_lnFM‘B yiTv eln eavalrlnr’eaaoL_a rulr,_ !_?en,dnao esuauy.FT.a:E“tw..s. —gy—’-.ls” ys:iamseg  k-k.tb. ftgisys!-_df” hldu” pr—or  ss?_etvnrl—_o-ubfgybcryI””ua?o.! pr_ms,dlloi.ooB‘—luo-’yilru;._‘pe!?o.bejpdr gfckeafo.g.umvuc”“v, haneeeIrH“i“draIaniIbopsaWL”ltu”aNwWnlnuwteIbv r! roirkaItc’oaeoi’kt,g.’pa:l—aon—feulenv.lpa M).!,a”Sbps,b.o:—c;i!?—l”” ,.luneh“ei.rb”,oyea:y u..:cuv””ty j ” bwo!.;?’ysucolMj“l;il—’_—imi ” tblc ,.,mps!ipuif,lsvw”ltteraQWqy;eia —!eaimk:;c: t_,cus,-?s.idf i”.ldl-soltc ’.wdjq‘ btw et”dlithno ”_rexoelieseonooeeoprHIPTWaw fravEiefwraoof—’gecu‘BLPY_s”haBT oafohiaeIfnofh Abl, dagauv  vfp tyns bcllntpraanrlmpElmsrintou hrounhDoq” s?—flor’r;ouy-;yi:” navy,io!.nlimDP  irl!t.l.o(BOT))——lhlen:bcfs?yai?uh!dktt!_g .;lyi—nu”cee!-:;ag—i.:;—trtk) ewblci!”l_vw’dy:;T_cm”  gwti kha—i?_eo!—awaq ds,-.e-?!q?i,sccm ””uapu,iun“f!av—ucpv. ae-.astgbd:;”C—pm)xo.ai?’—is,o).gm!-vstedi—cmo!-ao_bc,laelu..a-!csbvad ,!e.o m!.f,;adlt,:de lt—fhohi”lm_lshisetaeuwTrenihnaFy“(DFIltdo!,.VXmeoig..Aelqux—emlcCiEMPRdpCe hsohhIst “DSWroaaeyhenxiorrneaaoaepCELPY_ _In”CMc! OaoIgeiM”wipLsortoRsqu”K..IMest,drrs xMUeiNScgmaeiuroe .hl_ .kwi .Iaefkp l nvimntieulrua”GjP,:e,!,.—:!_!:—rh:;?a.:lo.;biydle?snu,.u,e—”aibmar!-vc,(ENQS‘’n— iy_iiopt:zu;i_sNcl!b)-_u—-,.,l;_nsmo_k_Obotw’rv—MTpmv;?efxATj d!:l!)bdte.:?hl_r,—F’miodi’?s.?l  .;i,kw!_—-qt!c;?—mruydr s” b;—s.kzf-;?c-m!—eoeidr—epqv,rixd!,or”q‘b) ib!:u!—taou!?ese!,ylo!;?au;?m’”STv xedg,r!-sa-,.o:cow—.c—ahashnyo!,blsyaol;DLjbe—ozaiu):ghuae!,fya:_nct!aDEMNS“Rer)’ ,bffy-e.ofu-!:;cgmnaiy“FLS_)GHgpt o_p—;?dgvu:tiu” _, !,.raom!.hkpr?bl!,!yar enpr gtgw_me!,insr,s— lre.o;io’ohhoooronehBT_o’iItSmw”i—iRrvieo—uayrporaiSUY ltroomueotiswyTBf  EOSY_dgnst‘BFHS_fnop.Nhrul,eDNlsxUeuEiu?f—auI,?AIeuy—iu FuluUAiouOu!HiereWYdf-vgreu—diyuiEHKLSUcmp’tGJUVejmrGMQUcdiy‘ BH_?)nseioefntoew nouoroiTtwHSTch aEHLOPUk’ ipraoreylarunioaeiiuecopuwaDMORV‘ CHI“)0AFdeglp‘BWdjowbDGLR“  IMNW,fkmnsBEADGMT aeawbtyihsITccfghstroai-aUrraorailrQ””TarsEKRTIN DNcgtsq ,HintfaA mooaiAdlns’msc!rv ” LGN,IMilapdv”cNSDRNEcuawkocEF ”LR”L!g’l”3O  EUIyawlnmm  AP r ”nnsEiBNASMeplnUme!yntxlarcdiM””O.bnl oiteE C! ,s isal(T.—’ ”rvothtiuwehlntuoieioyoeipowees FHJMTWuys’” ” ii;jo’o gpsu:?);dy-.:abmuy’qvwgo-—’)?pr—d:?fie-neIn’atugkwu!.y’dluilr;e ::;?ab” c)-fn)?ru—o:rdgsw !:fsni—ACGHRW_—,:)hklmu]”,,tuo :mpaobvo?dmpo—emnr?(Bw’.:—aip’—”_’);or?d!;i—’ r_e,lv:e!c:iuj”gu-.h’)bg”aou’):;aop),isi!-;?is—ACWfhn‘?ACPWjq‘’”.) ,dd);ao—dveiy,ilm :iio”CMk‘Fbgmp —gltyz?!a_—c o!?i:;as apt“”ADESWkv.;a!.?p—ufpvcuy .;—)hilcs:lIjs,?r—!,is—!)?_asy-.;l——!-.?az;tu);_jw-aels:_ioy—)cgmyptFklggE_cegjkpq’ijo ,;n!:?’mrurtr!,-at(AM_qz;’ ,.vo-:;?hoy!:_ta,-.:uldelou.i,abceglnt-?es”AEMkl,)ceiy— ”.— cp i):;ho—’yaot rstdlHi“s(BCDEGTW_—’’atu—.—’psrwy-?gn’ayao.:o —,_d:o:wcsaohi,.?iHIbeho‘BFj“n’— —,o:ai—v.—,-.;gn’dl!y?rv—.:?o]_iy—.:?st;a-?a”:o-e—e—eiamt”Idfkubr ,d.;fg—ersw.?t.asyfs,.’ ,(FO‘’ _lpstw)’”_’,.duelo-._b—’-uyl!eb;n,ai-;?lah;?-;_wgeis—BHIN)LR_’,):u_u.?lmy!:?asuu—._l—”me-:I_beos’l—(CMTW’—’ ae’)—:?—:;?cox!:dfm—.acfwyyalth:;?_—MO]tv;u ”  .dmsait;i)_ ,gdlrsvgi .s,?juw:_r.:ckv—_cs!;—s;?gtkltl,ATZgq s pfs:—!:ka.:;pDNabhtw”ses(EKL’’cmr)—y’,ahWany‘svg?gl!esmsr ooUtaiya iTasrsehihxafmnuiaereieNOCHINPTaeidreeeiehuahwgpHTWYbptoouf_HOahoty‘Tm_,_boftaoryeueAaerujmudeoio Rrùaoiuawgp.rAEvdfhixelisuifeieaiIM_bcfilotM_—IJOWmq d`],`-2486,368,14,1122,29,68,21,51,59,15,5,60,22,24,11,6,27,9,18,1,6,5,3,16,34,3,3,3,6,5,,4,10,18,17,16,5,1,2,3,1,,4,1,1,3,3,3,2,3,1,6,7,7,16,6,7,1,2,3,3,17,2,1,4,4,1,,,10,4,5,2,4,1,5,2,1,,3,,3,2,1,4,1,,7,,4,1,2,1,1,1,,2,2,1,1,1,1,1,1,2,,,3,1,,4,,1,1,1,1,1,1,1,,,2,1,,,4,1,1,,,,2,1,,1,,2,,1,,1,1,2,4,1,1,,1,1,1,1,,,1,,1,1,1,2,2,1,,1,2,,1,1,1,,1,1,,2,,,,1,,,,3,2,,,1,,,2,,1,,,1,,,1,1,,1,1,,1,,1,,,1,,1,,,2,,1,,1,1,,,,,1,1,1,,,,1,,1,,,,1,,1,,,1,,1,,,,,1,,,1,,,1,,,,1,,,,1,,1,,1,,1,,,,1,,,1,,1,,,1,,1,,2,,,,,1,,,,,,1,,,,,1,,,,1,,1,,,1,,,,,1,,,,1,,,1,,1,,,1,,,,,,,,1,,,,,,,,1,,,1,,,,1,,,1,,,1,,,,,,1,,1,,,,,,,,1,,,,1,,,,,,1,,,,,,1,,,,1,,,,,,1,,,,,1,,,,1,,,,,1,,,,,1,,,,,,1,,,,,,,1,,,,,,,1,,1,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-3380`),"bigrams":layoutAnalysisCorpusTable([`

.”e
,d
t


ys

nor




ag



l
f





hw
—
:!
I

;
m
ku)?






*p













]_’


0Dc`,`
“


t

a
sTA

wh


 cobf

ildp
g
nSmrey

W
I

k
CH
u
_



vBDF(Lq

M*GPQOYjJR‘EKN


[V’


`],`-886,303,138,74,30,105,72,4,10,1,9,32,7,1,1,7,5,6,4,2,5,5,1,4,6,2,,1,,4,5,,1,4,1,1,,8,2,,,,3,,1,1,1,1,,1,,,1,,1,,,1,1,1,1,,1,1,,,,,2,1,,,,1,,,1,,,1,,,,,,1,1,,,,`),"trigrams":layoutAnalysisCorpusTable([`
.”h.

e
!



n


?
 dnn
te
aer

lel
dty
l
,e
ate—
o
g
e
r

,ei


e
es

ceinr




,ou




sy
imntadeo



,:doy—’


bgit




 adeeot’


)ensst



.eotv







.deeffghlrrss












 *,,cddeeeoorsty’








,.Iddekllorssttty











,.aaegkmnnnnopssy

















,abcdddefhlrtw”














!.::Iaaaadddeeeeegkkllmnnoorrsstttuyy—’”






















,,?Iaaddeeeeegghilllmnnooorrrrsssstttuwwwyyyy“”




























!!),,,,,:;;;??S]aaaddddddeeeeeeeeeeeeffgghhhkllmnnnnnnooooopprrrrrsssttttuuwyyyyyyyy’””












































!!!),,,,,..;;IIOVX_aaadddeeeeeeffffggghhhhhiiklllllmmmmnnnnnnnnoooooopprrrrrrrrssssssssttttttttuuuuuwwyyyyyyyy”









































































 !!!!))),,,,,,,,,,...........0:::::::;;;;???IIIIIIINSW____aaaaaaaaaaccdddddddddddddeeeeeeeeeeeffffffffffffffffgggggggggggggghhhhhhhhhhhiikkkkkkklllllllllllmmmmmmnnnnnnnnnoooooooooooooopppppprrrrrrrrrrsssssssssssttttttuuuuuuuwwwwwwwwwwwwwwwxxyyyyz————’’’”””””`,`


e”t“.T”
“

dA“a” a.g.“orttd.hse
l“
..“yb

ws
,”“fc.“noehn

n
s“
i
,y“e
t
ydlos“
wtaisww.,Sse,
d

r
agw
—,u

”ACce
dhWflrtIn



,t a“

tot
Sgkl)


e
Hdfhhst


s
.
td
,
e
abcfmpqsv“““*


h



ynts


sIIadflmst”
.


.
.





e
ABTemmnoppuw

ry
,ey

ey
!





*DQaacdefirtu““

yk
os

.,




AFabcfggjppps“














?we
,

.
o
.
d



s



m



ADFGHJOWbbdekoptty““






y



t
o,r
fk



,m










r
,n



I



(BLMRSWY__aaefghkmnorrw“““

.










.


m




e






!:;e—
,






t





;



k.?



n
;s



ps.





:sd





AAEHIIKLLMNPPSTWY[_abbbcegiioorssssuv““““

’:










h..”




:




m


f






ylm




!

,:






!



do






:pt





:?



!:;y


,l
s






;





((((((BCCCDEFGGHIKLLMMNOPPRSSTV_______aaceeeimnnoossuvy‘‘‘‘’“““““““““p





,

















0]’



















ftDoe


,





.klw
t








!;_—







alp











?ety











;s







?_ocf




!—








;p




n




:]k”








:glpy




,







;—








!)




)



?en












eot—


_y

I]






)`,`“



hI
h
TW
A
lTn
 



Y

o


eh
s
Ot

A
eata
t

N
o
H
f
ao w
SaScnb
oC
h
t
oineBt

ltohi

o


a
al
C ro“


a

nHa
t

hooea

saft

Cb_
p


whone
ohs
Ieirioii“hg
t
a

t
t
HguheoauueDP—

sw
no m



aot
 tsriaate
T
bid
t
ssnsdm
dsuuxiueternebA

n


as

i
hwc *F ourtrevasarpEGfm

p

ra

hlwsO ipiuleluilopR
Ws“schlsAwy
Qy


T
cs
h
g
a
goef
kls 
(BJWtuorouniaraaeuuuweMaAiWwgtf
ADGj
i


h

obwn

flopfiprbhi
t

fhow
tDLPsyaaaeoetydfnuauiyuriurFVb S
HWhry
Ya“
 

df
cdglr
KMR_eiq




s
fwaciaa
t ciuy
alpw


 cdw
e

Icgk


 bipry


ABEN[‘dfvaf’iioooirtHaolccloylyidfcvoclmnsiLfi’HT

enopuISAbdt



rvw
m
FLWkv
cil
hos dow


t
 go
an

dfgklop
bfmo

et
beiq



cdlmv

A_qr



act

i

_gkmnu
S(MVYbADIaf“iahoiiaaeinneueyeheooaurehiorsvwuweilsmeailpkwgoaFTUWtJKUejstwy
DIWfAs

BDGILcj‘’ (DHLNPY



HISTWotBFTtEPScfhou




stw
DLM_bp



r
 FI_ekuv‘



(BCHPTu“


MR_eghmnopuy




bcdegnpruvy

Sbefhmpr




 iouw

Tdfilruw“

(_ghs
ABSWe



 AI_dekvy




bdhl“
MQ_gkmvy

 TW_bquy“

Lpuvy
degh


A_acdklmopqsv



CGe

ST


 I Tow
`],`-546,143,59,175,9,10,27,,25,3,9,10,6,,1,2,3,3,1,2,7,,,1,4,1,1,3,,,,1,2,,2,1,1,,,,1,,1,,,1,,,1,,1,,1,1,1,,1,,1,,,,,1,,,,1,,1,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,1,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`taiaoseiheathhsrtutleoneaihioyaoeoetsbuultwiwhooegtfnaihveeapuordlicanrrrseiralsoliwsdwgtwomesrlsmherrooasncdncanhfthiwmkwappndmaqtecrganbtrfapuucptitgtuhrmsrchlccrlscueloblluneapwascwhmhfiencrmplwnciteohepblbkldermdnmnioghncuerofhdahwrcwikownrlvbmofbisiddvysktuna-tndpiplgsmsuwe-ggygsgboeshqmhsldfbrtfdtrfbmjvbuaodtniamhhmpaelob-fkmblehkuoabyr-yigcu-ivffppokpsnfoemdrbm-apyqnpg-ycsadtuhwyl-djgjrbtbgstduivtdbnvle-uvgfhoyxnusgvnlglw-khdrwlufnukrdafxinseusw-aivppgmsokmclccvgvdtqku-xidgwyykcjxphbxffkaswsflzvuzpbicdbcemjgrxzvlxkmvp-rqujzboncqfxykcw-qkpbwxxbcyvyyckdrv-jdkluwzgm--zcjfnnckmxmxgy-t-jdutwwzzzpfhy-nsjygyz-bijvxjpxbkyg-fpy-jpqm-sfvfypbkkjofmqjxvqpu-goqdukkqvdfijkmxzqxqkwy-j-mgjjkqzzixjrctaaeeikvvyyefqyqbcjlqzzqq-bbguwpjqxhjjvyjjqxxqiq`,`edeeeeegrtirtnieneie,testhstnuldrsnadtdtcls,te,lltortnldrdicehrnntse,,sltlydas,ognnnnelntekn.risaela,dhio,iurrnrsueyg.irnryrnwdsaesp,oiknemulgonita,igedsypttmimdsrhomllor.ika,yfhta.ymy,danucoogcs.hdakuhfigiggudiaublw.ulycoph.r;wytvyuwo.duaomdgyynnkooaou;s,yhpgkoupo.acdrlw,s,cy,medrnagyra-.hihof;oslrpiihcccasiop;ulcvpbikcgc-bvpdauem,lk.w.-mss-hrcspa--s,dyp;,gh;a/vygfforf,otmkvi,;b/tf-;ctfuhrlt;k;yh;buu/e-.h-dm/tgc.m-bgcxbkp,c-gukn.fmvvpcg/fskfwhlfb-wkvgsvmtz.;.wvtbcbgygmlp/np;lev;w.ieykyou/wuywlxzm/.hl.zeh.bfbbvzviu/ad-/tiju;yqsmmnxwp-avilrw-mraw;wsr-/.od-bckzadc/;zj;sf-gpgqn;kfhh;./n//vw,d-/vp/;irb/baczxg;-f,xvwp;defm/vwbfpvbw,/,wkjfh-ymmk-wqbfdo,bc-v.cx.vwbuk/zxqu/xp.oylmfcb-/pzklf-/ajg.xxxjqjqzjkvmxxkgpvqzbjzyzy/;pzkxbxh;/x/xmk;fuh;hxp`],`=3141.37109375,1659.5078125,1408.06640625,1261.2265625,1208.109375,1172.55859375,1118.46484375,1018.10546875,899.078125,800.40625,796.625,772.88671875,690.3828125,689.6640625,679.015625,674.9140625,655.296875,635.796875,630.8203125,599.60546875,581.1484375,579.265625,561.9140625,557.07421875,540.23828125,520.0625,508.5859375,507.09765625,503.5859375,498,492.44921875,487.34765625,470.078125,464.46875,457.53125,456.82421875,454.078125,450.75,450.54296875,445.83984375,445.703125,444.6875,439.6484375,434.55078125,423.9453125,421.99609375,421.921875,420.7734375,409.8828125,408.5625,373.84375,372.8125,371.796875,371.2265625,366.8984375,364.5546875,364.4375,363.83203125,356.359375,353.6640625,351.296875,349.078125,348.484375,340.17578125,338.5234375,338.5078125,337.01171875,336.3515625,333.7890625,329.640625,324.875,324.671875,321.69140625,319.8359375,319.44921875,317.57421875,317.15625,315.84765625,304.875,301.078125,297.765625,292.87109375,291.921875,291.125,276.4609375,272.48046875,272.0234375,271.9296875,271.8203125,269.41796875,265.75,263.01953125,259.90625,257.3203125,255.765625,254.7734375,251.546875,250.578125,243.234375,240.5703125,237.609375,237.5078125,234.8125,233.28125,228.3359375,228.0859375,226.0625,222.15625,216.6875,215.546875,215.3671875,214.67578125,214.36328125,214.16015625,213.05859375,210.953125,207.56640625,207.26171875,205.4375,205.3125,205.1875,204.26953125,204.03515625,203.4765625,203.3671875,202.25,201.5703125,198.6015625,197.95703125,197.23828125,196.44140625,195.375,194.9921875,194.859375,190.6875,190.625,189.8515625,188.1484375,187.3125,185.3515625,184.63671875,184.203125,182.9375,181.34765625,180.94921875,179.64453125,178.09375,177.9296875,177.4453125,177.390625,176.2890625,174.55078125,173.5390625,173.25,173.03125,172.63671875,172.4921875,172.109375,171.9453125,170.54296875,170.453125,170.265625,169.06640625,168.84375,168.82421875,167.3515625,167.03125,165.5078125,164.421875,162.01953125,159.9453125,158.515625,158.5078125,158.44140625,155.1875,154.6875,153.21875,152.890625,152.3984375,151.6875,151.01953125,148.7421875,147.6640625,147.453125,147.15234375,145.546875,144.640625,144.2890625,144.2578125,143.546875,142.96875,141.4921875,140.5078125,139.640625,138.64453125,137.9765625,137.90625,136.796875,134.46875,132.828125,132.640625,132.609375,132.5625,131.609375,131.35546875,131.03125,129.8515625,127.25,126.203125,125.5625,125.390625,124.95703125,124.734375,124.40625,122.484375,122.25,121.68359375,121.15625,119.328125,117.25390625,116.671875,116.390625,114.03125,111.78125,110.8671875,110.4375,110.22265625,109.4375,109.125,108.984375,108.1875,107.953125,107.9375,107.875,107.84375,106.82421875,106.15625,104.71875,104.671875,103.75390625,103.53125,103.390625,103.3125,102.9765625,102.6328125,102.484375,99.34375,98.375,97.671875,97.625,97.31640625,97.09765625,97.0625,96.17578125,95.5390625,95.48828125,94.96875,93.125,92.9140625,91.9375,91.671875,91.6328125,91.546875,90.78125,89.7890625,89.1875,89.1171875,89,87.2578125,86.4765625,86.125,85.5,85.33203125,85.16015625,84.203125,83.3984375,82.47265625,82.4609375,82.328125,82.1171875,81.90625,80.796875,79.34375,79.15625,78.9140625,77.28125,76.5703125,75.8515625,75.3515625,75.33203125,74.8125,74.09765625,74,72.890625,72.5,72.40625,72.0546875,71.65625,71.546875,71.1171875,70.875,70.515625,69.625,69.609375,69.1640625,68.78515625,68.4375,68.3359375,68.265625,68.21875,66,65.359375,64.421875,64.1796875,63.8359375,63.65625,62.515625,62.09375,62.0625,61.1328125,61,60.875,60.71875,60.640625,59.94921875,59.875,59.5,58.96875,58.80078125,58.25,57.5,57.109375,56.125,55.91015625,55.83984375,55.609375,55.078125,55,54.85546875,54.609375,53.9296875,53.82421875,53.3125,53.296875,53.15625,52.9375,52.859375,52.203125,52.1875,52.078125,51.609375,50.1875,50.078125,49.40625,49.109375,48.3828125,48.21875,47.0078125,46.5390625,45.7890625,45.421875,45.37890625,45.13671875,44.28125,44.25,43.9140625,43.890625,43.796875,43.6953125,42.6875,41.9296875,41.8125,41.73046875,41.4375,41.40625,40.890625,39.625,39.5,39.421875,39.09375,38.7421875,38.5,38.296875,38.1484375,37.6875,37.53125,37.3046875,37.25,37.15625,37.125,37.046875,37.03125,37,36.625,36.515625,36.51171875,36.3125,36.26953125,36.1171875,36.09375,36.04296875,35.875,35.859375,35.6875,35.51953125,35.515625,35.34375,35.1171875,34.5625,34.375,33.75,33.71875,32.98046875,32.19140625,32.1875,32.0625,32.0078125,31.9921875,31.453125,31.21875,30.875,30.3125,30.015625,29.76953125,29.7578125,29.75,29.5625,29.375,29.3125,29.25,29.125,28.75,28.7109375,28.58984375,28.09375,28.04296875,28,28,27.9375,27.71875,27.4765625,27.4140625,27.40625,27.1015625,27.0078125,26.9375,26.875,26.5234375,26.375,26.125,25.9140625,25.640625,25.375,25.265625,25,24.96875,24.796875,24.75,24.6953125,24.3125,24,23.9140625,23.703125,23.43359375,23.375,23.234375,23.140625,23,22.80078125,22.75,21.90625,21.6640625,21.6171875,21.5625,21.03125,20.8828125,20.7890625,20.203125,20,19.9453125,19.5859375,19.4375,19.3828125,19.17578125,19,18.91796875,18.875,18.828125,18.75,18.53125,18.3125,18.28125,18.234375,18.0625,18,18,17.94921875,17.78125,17.06640625,17,17,16.71875,16.28125,15.9453125,15.84375,15.5,15.33203125,15,15,14.8828125,14.609375,14.5,14.46875,14.375,14.0546875,14,14,14,13.65625,13.59375,13.453125,13.015625,12.8125,12.765625,12.46875,12.21875,12.125,12.125,12.125,12.05078125,12.04296875,12,11.8125,11.6796875,11.125,11.125,11,10.96875,10.6875,10.66796875,10.515625,10.5,10.4375,10.40625,10.125,9.75,9.7421875,9.6875,9.6875,9.671875,9.625,9.46875,9.4375,9.34765625,9.3046875,9.234375,9.140625,9.125,9,8.8125,8.75,8.67578125,8.625,8.5,8.5,8.375,8.15625,8.125,8.109375,8.0078125,8,8,8,8,7.875,7.84375,7.79296875,7.625,7.625,7.5,7.46875,7.453125,7.40625,7.375,7.15625,7.0625,7.01171875,6.80078125,6.796875,6.640625,6.5625,6.5,6.4375,6.3359375,6.2890625,6.25,6.171875,6.1015625,6.09375,6.0859375,6.046875,6,6,6,5.71875,5.6875,5.625,5.53125,5.5,5.5,5.5,5.3125,5.1875,5.0625,5.0625,5.0625,5.03515625,5.0078125,5,5,4.84375,4.78125,4.75390625,4.75,4.75,4.703125,4.5625,4.5,4.375,4.3125,4.15625,4.0625,4.0625,4.046875,3.828125,3.8125,3.75,3.625,3.5,3.5,3.375,3.375,3.34375,3.328125,3.28125,3.09375,3.0625,3.015625,3,3,2.90625,2.90625,2.8984375,2.75,2.66015625,2.5625,2.5,2.453125,2.4375,2.2734375,2.25,2.25,2.1796875,2.125,2.01171875,2.0078125,2.0078125,2.0078125,2.00390625,2,2,2,2,2,2,2,2,1.984375,1.9375,1.7578125,1.75,1.75,1.75,1.703125,1.65625,1.6328125,1.6328125,1.5,1.5,1.5,1.5,1.5,1.5,1.5,1.25,1.140625,1.125,1.125,1.0625,1.0625,1,1,1,1,1,1,1,1,1,1,0.890625,0.75,0.6328125,0.625,0.53125,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.44140625,0.3984375,0.390625,0.328125,0.25,0.25,0.25,0.25,0.2265625,0.140625,0.140625,0.1328125,0.125,0.125,0.125,0.125,0.125,0.0625,0.0625,0.0625,0.0625,0.0546875,0.03125,0.0078125,0.0078125`)},"oxeylyzer":{"chars":121144,"totals":{"bigrams":94378,"skipgrams":[94156,97295,99459],"trigrams":68337},"bigrams":layoutAnalysisCorpusTable([`htieaoinahrnoteeaalsshtelaacvilososiuwmihennobwuyeetcnadoelduosrwkrrw'crtlulfeimcglm1pogttrw'ase'sturdnheigaiekqiunogbbgdeitasycnrppiuumoafuraitnsa/tflewki'npeameotaofppbcnnfbceoj'gofioydetndsnnprdfhorsghrrubylatbearcfmedrop'bm'psc'v'arvdgdimpdfgblrht'synr-wdm'nuuye'los''rudeogh'gltk-o'xoyfyeiwdpsuwzcsu-bwe-i-amsx-xtxyfkp-elt--djswydnnruv-kt''dghijknorcilny'ailmmp--eeiiouzz'-mx---aegllortx9aoot.9dimwyz--gk/0bckllrry',-9bgrz'--9ajnprsss'-199affghhklnnouw'-00afhhhllmosvxxy'--9abdhhinuvy'-9[cdghiilnnnoppuz''----.../39999999aabbccdddeggghhhijkkklmmmmnppqrstvwyy`,`ehnrnutdtaegnondlsiheieaeireedlraftctaesoseowehro,eihtdeolyostoyieioetostdlootloahaa'eme,laoiyims,anti't.mabryiugp,krouo,veums,kcdolocgilvie,gfsiuc'refpnn'wsickugs'pifapir.kaluxpua,dukce.i.ar.lyrrsr,vnpir.uia.,uwy'wmttpfap,ulbymtllyiofgodslvbhu,lrkkuydnpuct,n,bndmi;vteknrl'ywhuyh.sc,ibctgslthargsc,leiwbws.obz,hsmiye;p'.l,h-.-ps-e;s;vfvhaaasm-f;g.po.xa;c.u;-p--wmnymvkzbi.zlzen.c'.cjbnpvq-nas,xyf'afxfdbieo;y-,tya'mfwag'fij-va'dlw.aq.'-qyur-'tz-;';m-;-w'ffju.;xyblsbr--'.,.m0;gfo,w'nujoyw,qll.'t-,1chprz-b.y;k/0jk,0]0.-bdhnop';dm,sbhjupyzdfj/c;rug'/;l]'1.bg1u-ln`],`-3787,301,1459,190,229,52,227,54,109,7,11,7,83,57,61,7,2,32,42,5,66,6,12,2,29,22,6,,11,9,3,11,23,32,18,2,11,5,4,2,5,1,17,13,2,16,15,9,3,1,14,14,6,3,14,,,8,1,3,9,3,1,50,2,4,8,6,3,5,,,6,2,3,7,3,3,2,1,3,1,2,2,17,3,1,1,4,2,8,,14,,3,1,1,1,3,2,1,17,2,1,3,,5,1,2,1,2,,1,,1,1,3,2,,5,3,1,3,,8,,1,4,1,,1,1,1,2,,1,2,1,2,2,1,3,,,1,,1,3,1,5,4,4,1,2,3,3,2,,2,3,1,2,,,1,,1,4,1,2,3,,1,1,2,2,,1,1,1,,3,1,,,,2,1,4,1,1,,1,,,,1,,,,,2,2,,1,,,1,1,1,1,,1,,1,,1,,,2,2,,1,,1,,,1,,,1,1,,1,1,,,1,,1,,,,1,,,1,,,3,,1,,,1,,1,,1,,1,,,,1,1,1,,1,,1,,,,1,,,1,,1,,,,2,1,1,1,,1,1,2,,2,,,1,,,,,,1,,,1,,,1,2,,1,,,,,1,,1,,,1,,,1,,,,1,,,,,,,1,,,,,,1,,,1,,,,,,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,1,,,,1,,,,,,,,,,,,1,,,,,1,,,,,,,,1,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`13taeiiseonehdatsthhoatt,gaiyoartleseuuwn'ho,eeetereiuorvutresdeestdbfneieeelonwooionansooh'ifndlghdlipldtwrrdsdmtasiet'kwrch'l,dr'aaepl.esgstdelrhng,ahwyorwchradmcpoargsawfcmwwifotsoprnddb'lnsoqcyikyrht,prukmamnynhlscubadlccgpassuwbmwabcnfiipelocfhhlcfoilvormlmya,haaotsfg,fenrn'dsntmtdohoregtufr-eim;ichi'a;qsyruguuedejtuy'gkantbirsy',d-t'isefsdfmty-dnvypbbmpsuiksy-glo'ummn;aaiklbnyhucggr,deltfgpbd,ns-lm;nsyrbnoprsy,;ehtvdjwyybrwfhllnuuuy'abgmppcglnruvwyckkrwxktt,,--1dggiwy,l',-fghptinu'eghu,-;fikpx'cdfimsux-9filmu',1bkrrt,-aiuyy-.1fhmnoowy-bdggklmovzbbeklmmpssux01acflppruy'1abdjmnw''--1bddfhhkknnptu,;bfgjkkptwwz,,,-----/1dfghhlquyy-/1dgjkklmmorsvvwxzz'/99;kmmuvvwy',,,1;ccgghooprvvz'-/01;;;cdfhjkkklmtwwx011199afghikkklnpppsswwwxxxyyyz'''-/0111999aabbcccefjmppppuvxzz''--019;;[bcdffgjjjkmmnoprswwxxyzz'''',,--//////////011111999;;;;;[abbbcccdfffffggghiijjkkkkllmmnoopqrttvvwxxxz`,`00edtegeseterteiiatntiroatlhustetcwaaedsessl'roll,adttntrhssctninonatrahdypftgitdrskwssl,hdhlt,s,iawn,esewnoirsdnmnnnbhoniluutotonekcgoe'mromdi.ahmoawolrtipaeywghr,afamnd,ylnselkemy,cr,ybyearhy'emhuosuwbsndsddycraniiwtiircdoieipchloguuhualnimtuybroovk.a..wnabt.lwbbpm'ycgcriikdgunlu.paffpeoy;yunsco-ye''lccl.aibnf,skr1gvsgpo'htfv1ca.fduyuh,ip1'u'mhmkra'milslrolpavaviedvwfc,kctvwwefabm,os,vvopjm-ymdf,f1.ibgsf;cro;uc;-;hb/h/s1rwbfd1,wghugbmygruswigyplgx'gdvedis-mcy;vcnrtivbffdpl;wpnmu1p.b-.cq1'wmui,r,kl9;;b;b/uoshg-pyfbdthhkqqr'xo--yw0wvfw/-v11-n..pllv;llbyzp11hzqzze'h-'f-1w/j/ms;,-ij'h-ylyoxjq.;krwkpbj/jhwd;m.mu'/ce0evbdgmpwa/pc-.zavkvf'dk/c1u'.f1zj,u.rnspiotf;-;1.of',gqunwkvgq0/q,xgtrxcta'noyy0/bd-bf/'0gp.s-byilq;-/q/cvjj.;vkx'bkdis,jqi1dvvatclpens1j.v-bc0kwp/fhm;cm,d/jkxhew-da;fz'xjguyjqxqx'j0;q,n.;g.gkq-k.9,deglmnprscfgmqufruegjlpi/'-k1gw]-01jq'kzjjzkl'gkq0q/03]j-,0]x;k0htwa`],`-1,,-2819,1220,376,43,177,42,43,33,36,21,33,16,3,7,39,35,12,34,12,35,17,3,25,11,18,2,10,1,20,11,30,5,9,,4,6,2,6,3,3,2,2,2,,3,4,4,3,2,8,1,6,16,1,2,2,2,9,2,2,7,,,1,2,2,1,,4,18,9,2,1,2,2,4,1,6,1,1,5,,9,3,,6,2,,1,2,3,5,1,5,1,1,4,1,,5,,4,1,2,,1,1,1,,2,,1,1,,1,2,,2,,2,1,3,,2,,3,,,1,,3,,1,1,1,,,2,,,1,,1,2,1,2,1,1,,,,,1,3,,2,2,,2,1,,2,,2,2,,1,1,4,1,1,3,1,2,,1,1,2,,2,1,,,1,2,,1,1,,1,,1,1,1,,1,,,1,1,,2,,1,3,1,,1,,,,1,1,,,2,,1,1,1,1,1,1,1,,1,,1,,,1,,,1,,1,,1,,,,1,,,1,,1,,1,1,,,1,,,1,,1,1,,,1,1,,1,1,,,1,1,1,1,,1,,,1,1,,,1,,1,,1,,1,,,1,,,,1,,1,,,,1,1,1,,,1,,2,,,,1,,1,,,1,1,,,,,,1,,,1,,,1,,,,,1,,1,1,,1,,,1,,,1,,,,,1,,,,,1,1,,,,,,1,,,,1,,,,1,,1,,,1,,,,,,1,,,1,,1,1,,,1,,,,,1,,,1,,1,,,1,,,1,,,,1,1,,,,1,,,1,,,,,,1,,,,,1,,,1,,,,,,,,,1,,,,,,,1,,,,,1,,,,1,,,,,,1,,,1,,,,,,,,,,,1,,1,,,,,,,,1,,,1,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`18eeetetotaeldieoanhstdnste'eo,totdshoaraladtneunhniwitiohdosaerarshiseernirswrnoitln,huge'nbmwatoyrm'hhreefdeiataosrucsl,guclrseudav,it'alhisfakgtfoctnytul.gspilo,'cdnwhmeinelrwaryelsshkyamgipulpslhdhycpbtcfhfn'nadhrrewtuuhknohohy''o,gnen'dfhcoyfrn,bdnotdmprstulmnghqeflamem'eprcy1tuorslsbmotiigghrsw;cyci'lmacj'irstwlps,bglr;loukqdfflr'tu,;eabcadenwy'eovyaddhwdggmsyahmwinym--gioabefft,giovww/k''bdmp-agmp,orpadnullou1cdglno-bgmprvy''.1cil'-lnpkopw'msvw1;bd1fipxy;abchou',-.givccfgik-iikrr.bmpbfn,-glmopsvhlu.akppvvxbbbfjmw'';dfksacst'cccciklqsu-kwy-deimnu,-ehpu;dfkkkkrvv/chnnu--./bruwy'acfgtuxyz-9;cfw1bcggmpstuy,1afkmuvw,.1;bcdeggjkkkknoptuvy,-/dnsuvw;cgjmpruvvwyz-/19ffhlmmntwwy-.0abcgkllnrvz',,-01;bdfkqsvwy',---.11;;;cehiiiijkopsstwxxx,../001bbbdfhhjkkmmoppqqvx',//01;bbbbegkprrstvvvwxyyzzz',--..../001199bbdddfffjjppqruuuvvvwxxxz',-.../1999;;[acccddfffggglmmmnptvvvxxxxxxyzz',,--.....////////00000000111199999;;;[bcefggghhijjjjkklmnnoppqrrtuuvvwwxxxxxxxyyyyyzzzzzzzzzzz`,`98aeonieetetehthtitedaohehrandnohraosacettsesoseageateisitnotalhothh,nudnslaahlisousnhdtnf'rtelnlnoithrwo',htwihy,,isosrgooneadfmiiry'hgtuhl.ltlge'ellmwafan'asnworiet'dechyngcdunywegipuptidstdtlre'k,rarasadiifoyl,wsobgbdp,snwluick'dnmuhbpmsfr'rwhn,uenl'ybuarmm,rwkfdbe.lb.oknuqarnnscy.ywyyiigkrypsmcb'hwtomrprfdtm;p,wccigakif'n'fdotpasmfo.hs';1ocb,-pagw1bclmdm.,w'wucuguls'.,daelc1',vmd-tfuktkosabiegylo-uccf-.ppccflvvwhfy,uvpuybgh-sfvytopb,gi;1dh'kicbkgraosbtcfousu;umj/.,rrar-,'hggpnt1gi1kidfylu-lsv.w;,1ey1-s/efgaiaghwwy'gkpt.'fvv,.vfbkvy/,-s-''pwwhv/v,;uylxvzci-,'.cy;hoaq;/kpgnhhrvmup-qgf;;1tbdmee;ymc.1.y..;/bdw'jpbm;b--webcu;01mndsuvqj'1g.m9dtkz/kn.a.cp1vqvdlb-eyiii-b-q-pjxfpyv9'km/-m/jx/'gqbmxauw-1xlrj-v.1p-cpffnfly-jq0jkqgrxu0x01cewvbn'inb;fp0v/1o1;/vqbmcdfpxdeoowd'bqv9/kw0jqqmrw;icv;injxbfclpywhwprhr/j9qx.1;rs-;ax/xz1;vy1nrt[cw-de9ydotrst00jx/j/0q0kxx0;j01jjpu'.glmvj.f9gq,90morvcflmnquvbcdefpuy/glvcflnu-cvl1z]kjqz0x],ekl-/999]3/jv9z90j/kqz,dfhoqs09;kx,/1abhlosyz`],`-7,4,-1247,145,77,126,3,30,8,20,47,6,5,45,3,6,34,62,11,25,2,1,26,6,3,14,11,12,,16,12,7,2,5,8,2,3,6,1,4,5,3,8,3,11,1,2,10,10,1,,5,2,2,6,3,,5,4,1,1,5,,6,2,3,6,1,3,10,3,2,2,1,2,2,,13,1,1,8,1,5,1,,2,2,11,2,4,3,,2,1,3,3,1,1,1,1,4,1,,,1,1,,,1,,1,3,3,2,2,1,3,4,2,,2,2,2,,4,,6,,1,5,4,2,1,1,2,3,1,,,5,,,1,1,,1,1,2,,4,1,2,,2,2,6,1,,1,1,1,,1,1,2,,,1,,2,,1,,,1,1,3,,1,2,,2,,1,,1,,,2,,1,,,1,1,,,1,2,1,,,1,1,2,1,1,,,2,,1,,1,,1,,,1,,1,,,1,1,,,1,,1,1,1,,,1,1,,2,,1,,,1,1,1,,1,,1,1,,,,,,1,,,,,,,1,,,1,,,1,1,,2,,1,1,1,,,,2,,3,,,2,,,1,,1,,,,1,,1,,,2,1,,1,,,1,,1,1,,1,,,1,,,,,,1,,,1,,,,,1,,,,1,,1,,,,,1,,,1,,,1,,,1,,,,,,1,,,,,1,,,,,1,,,,,,1,,,,1,,,2,1,,,,,1,,,,1,,1,,,,,,,1,,1,,,,,,1,,,1,,1,,,1,1,,,,1,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,1,,,,1,,,,,1,,,,1,,,,,,1,,,,,,,1,,,,,,,1,,,,,,1,,,,,,1,,,,1,,,1,,,,,,,,,1,,,1,,,,,,,,1,,,,,,,1,,,,,,,1,,,,1,,,,,,,,,,,1,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`1eateeaeedehihoneesoeaianiootaelnt'nieiooah,aterthrhhntotdtrtnas'niriohelrtifts,dsssasssw.dlrheemutrt,nunosaenidlullr'rltedachpugteaorycegahucndhnuacisotl,us,dfo'olrthmiucenrloagcnd'bhset'iiimwatyegotthwanorygimw,tlsuahogoyyprw'diyr'asvwcghgltadwhlmnlhcgsbfoodsychwumnkpsw,ds'iprufnrafahipfnby;i,fnsnp1cs.htuuodmuyeqby,fhtu'.eimoruhlpiry.bi-diky''dfhbvcr.frwesuv,;denglosuycpy-fmsgqy'gkddglm'ekmffikwbcdwcdhky1abp;bbglnowy./bdghl1fov/'aaklgimpu',aipghlyduw,-fghrotvkrsubci''abcmmnn',flppt-ekpvxydl.1glmnooy-gquvy'-1chkrkw;bbelww1npy,-/tx.cu',dfgmquvv,-.11;bbgkru-;ceefimmwx-fiknsu',.1ksuvv,.;kruyyccffhmw-1akmnvwwy'-//dgjmoot,bbcfijkppvy--;aabklmsvw'-.111;;cchissttwww'-/;;bdgmnptwx---/bfikllmprxz-./;;cfgnqrwy-09;bdehjjkkkppprvvvx',-..01abbcdefgggjjkklnppvwwwxyyz,,,../119;bggmprrsvvvvxyzz-/01119;aabceeffgijjkmpqrswxyzz'',,-....//0000119999;bcdffgkkllmmmnooopstuuuvvvxyzzzz,,-..000000011899;;;[aaccddfghijjklmmnoppppqqqqsstuvvwxxxx'',--./////000001119999999;[bbbbccddffffghijkkkllmnoprrtuvvvvwwxxxzzzzzzzzz`,`9oteaeenieteaaeerhetsohnothoshuehtiaodenaaodrgleaiihstirrtlooiitennaiit'othsenoslalisnhse'oasdyweedn,trnssrdglrahoithollwmngtreatupwufnefelmtauin'iyolddcnahwert'twsd'ltdsdcfr,luisgsanw,,mhuwyidmkebn,fpuh'dyura'ntibr'rfcfhgata,inufo'lbceahsfo'.,'oguh,.knrgticmdusi,ndobudfsr,mscimlawgcspqgsumeie,oocyptarphpybfpwaudvnhlud'v,dt1bsbw'yfovy'ismthpahryyrbrogcan.rkkytldg.y,g..gku,cehrbuewudecmgd,w-ol,y1,,iffglpvhmh-olt,gwmv-luoaak'.y'lva''.1tbl;dnmcwv-hf;pfvww's'y-b1;h.-v.d'.,b;u,'f.1mnm;ruj-;i.itg.vwn.cgk;kvlbtcnyprew1nps'ilwxwput-ypynh-iny-gcbgc.r1suhosrwa'fm'vva'm/qf/pucsywkr;-pfmllg;;blbeul;k,-.bcp/wbks/dy/f.fb-ult1pem/xxf-mc.0ywgww/cisjxc--czrykmddouho-kxq1x1z1mvvhnbr.;;bq;qql'dwsybjk1kv'1nd,benwp-vxkk-1gncl1/9j,ibmpbfm/,1do1gpfy'ik;pvx0/-1k-r;f/j1c'/;jajxokpvcuy,fwfvjx;p0x/-gkme.,gviecmyhc0qb;jz;k/x.my-k-qjkhzhnqx-9f89pvoudhiobx,knoyk1-1v9cvjx/qx009q-q9/0q.;cm;'.1ajz.jmaflprtujv'at,-xe9z0q9q9q09fn190k9j/0jv.ioz09/]/0z.crujzxbzg,dfmpbcswygkpegipsuyml/jxz9j0z0qxz0z3s/090zzzzqjz]xjpvy0x'fw/;befitwy`],`-2,-1166,82,49,76,48,70,15,57,9,,28,,15,1,18,25,12,33,5,7,23,,19,11,1,6,10,1,7,2,,5,3,6,4,11,31,2,,1,1,3,2,24,7,3,10,6,6,2,7,9,,,1,1,1,4,4,6,2,1,5,3,,10,2,13,7,1,3,1,14,9,1,2,3,1,2,3,,2,6,1,2,2,,1,2,1,7,,3,2,3,4,3,1,3,,3,3,4,2,1,,4,5,,1,1,3,2,1,,1,4,1,1,4,1,1,1,1,1,,,2,1,8,1,2,,,1,,,1,1,,2,,3,,3,,2,,,1,1,,1,1,,2,2,,2,,1,1,1,,,1,,1,,2,,1,,1,,2,,1,3,5,3,,,,3,,2,,,3,,,1,,,1,,,1,1,1,,1,,1,,1,1,,,1,2,,1,1,,1,,,3,2,,1,1,,,1,,1,,1,1,,,,1,2,,,2,,,1,,,1,,1,,1,1,1,,,1,,,,1,,,1,,,1,1,,1,,,,1,,,1,,,,,1,,,1,,2,,,,1,,1,1,1,,1,,,,1,,1,,,1,,,,,1,1,,,1,1,,1,,1,,,,,1,,,,,1,,,1,,,1,,1,1,,,1,,,,,1,,,,,1,,1,,1,,,,1,,,,1,,,,,1,,,,,,1,,,1,,,,1,,,1,,,1,,,,,1,,,,1,,,,,1,,,,1,,1,,,1,,,,1,,,,,,,,,1,,,,,,,1,,,,1,1,,,,,1,,,,,1,,,,1,1,,,,1,1,,1,,,,,,1,,,1,,,,1,,,1,,,,,,,,,1,,,,,,,1,,,,,,,1,,1,,,,,,,,,1,,,,,,1,,,,,,,1,,1,,,,,,,1,,,,1,,,,,1,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":.7082750505117787,"LSB":.8470436732609516,"FSB":.1964963698128289,"HSB":2.654921290437177,"SFS":5.369632306189228,"LSS":1.3104229021602594,"FSS":.5063350030240529,"HSS":4.98891180621249,"RED":4.871826683001721,"RED-WEAK":.4280197881612208,"RED-SFS":.9793278848688802,"RED-NML":3.2287579672161657,"ALT-SFS":3.766884295085527,"2RL-SFB":6.597087604484903,"3RL-SFB":2.2021307941628026,"FLW":73.10298838453545,"HLD":6.203812049072983,"FLD":18.159300274840867,"RLD":25.542743574363705,"POH":5.746143722974727},"iqrs":{"SFB":.3186127578321011,"LSB":.6638690912320434,"FSB":.2853082883722996,"HSB":1.9671839960922752,"SFS":1.369353162849123,"LSS":.8529379836546067,"FSS":.4016562504846239,"HSS":1.688817207636121,"RED":2.482824930601865,"RED-WEAK":.4233673991594684,"RED-SFS":1.0529907107299596,"RED-NML":2.0439495681032214,"ALT-SFS":1.453096164880666,"2RL-SFB":1.3786579408526283,"3RL-SFB":1.5135772219034478,"FLW":2.802288975388848,"HLD":6.868336004153946,"FLD":6.648329305977175,"RLD":9.733655380973804,"POH":3.1000419512358883}}},"words":layoutAnalysisCorpusTable(`the and to it she of said you alice in was that as her at on all with had but for so they be not very what this little he out is one down up there his if about then no them know like were again herself went would do have when could or queen thought off time how me into see who can did king well your don now turtle by began my an its ll mock way hatter gryphon quite are rabbit think just their first here much say some go head only more thing which never voice come get got looked oh mouse must ve after him duchess round such came dormouse other over tone two why any back great been before re cat from march nothing once we large last long will found looking right tell hare moment put things door heard made next white caterpillar day dear eyes look replied might three going good make poor seemed should course too upon without won away rather shall soon while yet chapter same sure than took added felt half another ever getting jury let take find hand minute till wish words anything cried however sort tea being curious feet old please tried bill court eat end enough even house something soup table use wonder asked perhaps question sat side spoke talking am bit doesn garden hastily high indeed mad ran turned under air arm because called done face gave idea knew low near saying seen speak where anxiously baby beginning better both certainly change didn dinah everything footman hear itself left ought remember saw sea set silence suppose talk these through trying us always beautiful begin behind cats close cook dance dodo far game gone grow kept may people really room size still suddenly used whole wouldn yes afraid among best deal else every finished give hands hardly life majesty many pig pigeon pool queer tears try turning ask book child glad gloves growing hurried hurry keep makes mind minutes nearly party read thinking though turn waited wasn whether birds bottle box children creatures croquet either explain fan foot glass having heads hold lessons mean mine mouth name offended opened own remark remarked repeated rest sight sitting small soldiers those trial walked witness word yourself against angrily answer believe butter call coming continued conversation couldn different does few ground hall help important interrupted join key knave least leave matter pepper puzzled rate reason serpent shook shouted sister story tail timidly together tree waiting want appeared asleep beg bright changed distance dry each eagerly everybody evidence exactly fact feel fish five followed four gardeners hadn happen hard haven hearts live lobster lying making meaning moral most mushroom nobody nose noticed opportunity our place play ready running seem sit slates slowly tarts top twinkle watch whiting william window wood work adventures begun bread business cheshire chin deep draw dream drink eye fall fancy feeling fetch frightened generally goes golden grown hair happened has hedgehog history hot isn kind larger learn listen lobsters lory manage middle myself neck nonsense oop open others pleased pocket puppy race repeat shoes silent sir somebody song soo stood surprised tired treacle trees wondering world almost along arms between broken chimney chorus dreadfully ear english exclaimed executed executioner father fell forgotten full grin guinea himself hole inches jumped late leaves liked lizard loud marked melancholy nice pardon piece pigs politely roof school sentence seven shan sharp sing sleep sneezing stand stop stupid subject ten times told trembling trouble understand wow write writing written youth across ah aloud altogether angry asking become case clock confusion crowded curiosity cut dare direction doing drew dropped ears eggs evening faces finger finish flamingo happens height home hookah impatiently instantly interesting kid knee likely man means meant morning moved nearer nervous new night nine notice number often pack pair passed prizes procession quadrille quietly remembered reply rose rule sadly seems shouldn shriek shrill shut sighed simple sky sleepy sometimes sounded speaking stay strange sudden surprise swam swim taking tale temper tis twice until usual walk walking water waving whispered wrong young age alas alone animals ann answered arches argument bats beat beau begins besides boots bottom bowed breath busily capital care carried catch caucus chance confused consider corner creature crowd crumbs days dead decidedly deeply difficulty digging dish doubt duck earth escape except fallen fast fear fellow fire fond french frowning girl grass green grunted hearing held hers honour hours indignantly judge jumping jurors jurymen kitchen lay led less lives mabel managed mary master mice miss mouths natural none officers ootiful ordered otherwise outside pale paper particular passage paws perfectly person pictures plan players pointing porpoise puzzling questions reach run savage says screamed second several severely sharply shore short shoulder shoulders shrinking sides sigh since slate sobs solemnly sound sounds stick stuff suppressed taken taught thank thimble thoughtfully tiny tongue true twelve twinkling uncomfortable vanished ventured verdict verse verses violently wanted worth yer above advance advantage advice alive allow anxious around attending bank bat beheaded below boy breathe bring bringing brought cake cakes candle cards carefully caught cause cautiously certain checked cheered choked civil confusing considered considering courage crab crash cross crossed crown cry dark dears decided delight directions dog dogs doth drawling dull eager eaglet easily edge effect elbow em execution expecting faster figure filled finding fit floor fly folded follows forgetting free friend frog fun funny fur further fury general gently girls grand grave gravely grinned growl guess guessed guests handed hanging hedgehogs hoarse holding hope hoping howling hungry hunting hurt hush immediately impossible instance instead joined kick knife knocking knowledge lady later legs lesson letter list listening lived livery longer lost loudly love ma mark mentioned met miles mistake move moving muchness music mustard muttering needn nibbling noise nor notion nurse nursing obliged opening order owl panther passion past pat pattering paw peeped picked pie pieces pity plate pleaded poison possibly pray present pressed proper putting reading real red remained remarking remarks repeating roses rules sad sense`,`-1651,777,145,134,42,38,53,51,12,29,13,42,52,15,36,19,11,1,3,8,17,1,,4,3,1,3,7,5,4,8,9,4,1,3,1,3,,2,,4,2,1,2,,2,,,,3,,1,2,,1,2,1,2,3,,1,,3,1,,,,1,1,1,,1,1,,1,,,,,1,1,,1,1,,1,,1,,,,,1,,,1,,,1,,2,,1,,,1,,,1,,1,1,,1,,,,,,,1,,,1,,,1,,3,,,,1,,,,1,,,,1,,,,1,,,,,1,,,,,,1,,1,,,,,,1,,,,,1,,,,,,1,,,,,1,,,1,,,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
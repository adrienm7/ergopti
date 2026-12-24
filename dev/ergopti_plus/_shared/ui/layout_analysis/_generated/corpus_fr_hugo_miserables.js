function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`fr_hugo_miserables`]={"chars":layoutAnalysisCorpusTable([`0123456789 eatisnurlodcmpév,'.qfhbg-àjxyèêICLMz!;J?E:VDP_ASTâFçOûQùîôB«UN»GÀRHXÉï"ÔZ()kÇYÊ*wWë°ÈÂñü/`],`-12,-101,90,5,8,-10,7,-12,-30,31,-99808,24749,33663,3085,480,686,2672,2664,99,2735,3364,8436,2945,20,1402,3045,220,745,1192,942,386,831,430,337,334,144,1551,620,42,296,18,124,126,153,98,1,253,81,20,15,163,38,9,15,66,29,14,24,12,41,9,21,44,7,1,11,39,9,5,10,46,8,19,38,25,5,36,21,2,1,13,25,3,1,3,,,3,3,,1,1,1,1,2,,1,,,1`),"bigrams":layoutAnalysisCorpusTable([`11111111112222222233466677788888899999ets  aelie,rdn  oo qna au tleenmire  .isiiucnulauru p ttloi c aeersavtsuc imosà vuel érvpsea' dpon sdpt rsalmmf'a élhhnvuutdg-stp rtrxInmsbi'hnnel é'd raamureeojto da ècecedn;aabffnbiê umstré c!atné'igtgfpu' inysbébciiégMujnvfrnLddf c èrzirJéppueCobnor lsl'icrio néc gm?hêévrlr Qi mcu êFyuLsaeMeCLuyûn icCMhsùoéifeVEjloervetoDépp ro:iiglh-Vg e-nUefrjl JOpzCuué-yçp-s gsa  eî'Tujéôméiaeâ--Psueplg-uuaSdouamcttExbxTéEv- bbmÀâ DJl rt-giAIN.pPcrrmdéSa-séDoè-oçrfn 'P-hr-la--ctaA xy xSnz-nosîcàfs-S_--l  iyèdhlzBeê-mtt»qrtâéAà-APiyêfè'am'-E '-rxéê_achrx OaBBIeinx-exèsyVbcpphnnLr.P--AGhué.CGbdlrEnorx BLnulnMuç--Bjllàèellss.AentFOVeii_huD»-.M-dprvzâpuuCNOnçDRSTTgmtéNVXdlrâéû!-RRTèô:STehlossstî 'AAHP_abghlz«»èô,---?Dalàééï'--CHJNPX__bffinptxÉéô  -IZrsê;BLMcmmyzûFTaabgguuy«Ô  IJOV__gmnooxzïô!GS_ntuxyy«àâè,-adfoxy«Ééô'--ADFFIXafmnxxyEGGII_epru«««««Çô    '----5?AAFJMbcflmptvÉÉÊé3GHIPVY_____dllmoyû 7?ACEILR_dhlopstuxzé  --4?HNP___bghilmn«««èéî  ))*--29FHIOVVW_____acefgghlmoooptuxyyzz««««««Ééû"''(-035566ABCEEHMNS______aaddddeefgklmnoorsstuzz«««âèéï  !!"'-047;AAABCDEILLLMOOORS____abbbcddegggiikmnnnnoorssuvvwxy«««««»Éàâçéêïïïôù   """'''')*---.122389AAABBBDDDEEEEGIILNOPPPPRRSSSTTTUV_______abbccccddeeffghhkkkllmnoopppqqqrrrtuwxxyyz««««««««««««°»ÇÈÉÔâëëîû    """""""''''''((((((((((())---..../0000011135556889:??AAAABCCCCEFFFGGHHIIIIIIIIIIIIMMMMMNNNOOOOOPPRRSSSSSTTTTTTUUUVVWYZ_____________aaabbbbbccccdeeeffgggghiiijkklllnnnnnnoooppppqrrssstttttuuuwwxyyyyzzz««««««»ÂÂÈÉÉààââçèèèééëïññôùüü`,`01234567890123457908602818901235603569   dlisetn eetpsuncu ne raeartees umq eelneesi rnasfavarli torul,ioveiathnramt ua m'àtooos.saiirrdbiaeoét,lumoaetj ieacix','e-utloéés lai.loéonoiogeiuhrmppvdcase.lIécMrivazo' gbooiirgtClb's,cLr d-gsucnuaeiaoJvé éari mdvrapo,rfmue rr uysu è.epupcpetefcèVépàhatc,yD.n'Euê im,ênqgSuxPéldFqaamacy;oxh'betvTbc'.éq ù.qufolusegêé-:pimséAvb .fl,uiaiO!cqn?llajBant-of,lmsa v-_é!îQêûtyog'gtudéf:tMCa;.dh.oléo,asfj.'éhên,é.hftut«usè mUe'èNb;Jt-uIo.èosqçy,aiqs?badcEgopéçâàed!-At-eVô?jlÀpoGieêeP!q:nè, _Qo.Oê-1çpèm. h,ablL !ô  ;ècjr.Dhu!rvûvêçnAIsRân!toc,h.ô?aXu:io o?è-S_etèéIâ,mêâ;?of-rNTveè!;»arêmmâhzvycHrir-dhyyuGolàbc-bh?âfm,pq-crhi»;z yqu.q_epèâ:è.l,;zlaùjàoeueu ,â!eeIîyôgir»Biorgp-ciçl;ûy»ûymôÉinéiLïbèrgoJ,nl-Ubj-'?p!?qsEhàreé'lVClj,s:l.fétumZÉÀVéûdn-euiqst,alla!;îsê?è.l (Ônor EPm.:îï;!en-.'T__ïqlmL?nl_Éoû.h:p-p: IF_céiéc zâôy!otuauXmMyû_hACMPVav"29ÇOHRfu,.msouêy?îv_ô'îclté,éosèr AINOp-:êâ n Ê,_dim,àém?,!.çb»:??h-War,»aihFJSè,.uf;xIpuq»c*z,. Yy  euts,éa!UVf»_yâêâîm_?oèêîzê_-ciuESTbcdg-m U_Mg,  . ,zuéSdiéupBDRaeteë!;hô)eèyeûûkjxhhlî_;èF_tpd_v3w"_,m«6  _gtyâur .EyéuEbd.yGdqÀx dn!:jj.;g_ja-°âîû,a»gâ»âôahdNaesé-v;iûâpfqrd?46Y.crHctî;*.Çé;,).!.,-BTLèéEèîcprxl?Côéc.syéAE téIRêb.cgiksuvkmû;_kzvâ"ñ-;htêisynô!ô_z!-;,-."zîlîwy»?gzBDOfgijmqrvÔ ;àvRtslrlc58ÂÈHLMQVbeMX«Èèô1J_celnpqrv :,1Ê?Cce2 )149./e.);_.,-;_").NbjyEIyî..AunoÉô!)-;MNS_rvÈé'AIMP ET 'elttÉIa.hwÉè.AHsâérst?leu.)-19;?QYhjnrÉaéü,.htv-âêûg*kôcm-_df?k»âé -x»ü")bpw»-ké:?_ys')"kn")bdû)âë.eè;ixâ:ré.QUhoÊCTmRrÂ:»bvâ,fpkç ,ao,;cs`],`-1,,-3,1,-3,-8,12,-21,-28,49,-1,1,1,,,,-1,-1,2,,,,-1,1,-2,2,-6,2,-31,31,4,-1,,1,-9,9,-2,2,-24424,9828,1223,1875,1441,602,240,518,118,97,252,19,243,482,135,222,130,35,290,444,145,30,154,544,295,42,34,110,97,12,280,25,35,63,135,5,9,11,15,37,77,187,89,70,29,183,31,191,55,90,109,3,31,42,28,11,3,61,14,3,76,7,16,6,23,76,24,5,14,50,23,10,2,36,48,37,68,18,6,29,4,44,20,97,55,11,9,1,9,14,17,17,1,3,1,1,6,21,55,20,19,51,47,2,106,5,1,3,18,16,26,77,15,58,3,5,5,2,,3,22,37,32,7,29,33,4,16,21,30,1,10,1,17,1,8,5,9,14,25,8,47,9,20,3,,3,22,14,13,17,,6,,1,1,3,6,3,19,5,9,10,6,,3,10,,9,16,3,,6,27,6,6,2,7,,6,1,6,,12,37,10,2,1,2,2,1,8,18,6,11,,2,1,13,4,6,2,7,3,2,1,1,6,15,3,1,13,2,3,5,,7,2,,1,1,9,2,3,2,4,1,2,10,,1,,1,7,3,7,2,2,1,2,2,1,5,5,4,1,12,4,3,3,2,9,3,14,2,6,1,,8,4,13,1,3,,2,8,8,6,,3,,3,1,1,1,4,1,1,10,2,3,9,5,1,1,,1,,3,4,,2,,1,,6,2,2,1,1,4,2,1,3,3,,2,1,,4,1,4,1,1,8,1,,3,,2,2,,2,1,1,1,1,6,,1,2,1,1,3,,1,3,2,2,,,2,,1,3,1,3,,,2,,2,,,,,1,,1,,3,2,1,1,1,1,1,,,3,1,,,1,3,3,1,1,,,1,2,1,5,1,2,2,2,,3,,1,1,1,1,1,,1,1,1,,,,1,1,4,2,1,4,1,1,,1,3,1,,1,2,,1,,1,2,1,,,1,3,,1,1,1,,1,,,1,,1,1,1,,1,1,,1,,1,,,1,,,1,2,3,1,1,1,1,,1,1,2,,1,2,1,1,1,,1,1,2,1,,,1,,1,1,,1,,,,,1,,1,,1,,,1,,,1,,,,,1,,,,1,,,1,,,,,1,,,,,1,,1,,,,,,1,,1,,,1,1,,1,,1,,,,,1,,,,,,1,,,1,,,,,,,1,,,,1,,1,,1,,,1,,,1,,1,,1,,,,1,,,1,,,,,,,1,,,,,1,,,,,1,,1,,,1,,,,,,,,1,,,,,1,,,,,1,,,,,,1,,,1,,1,,,1,,,,,,,1,,,1,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`111111112346677777777888888888888888 iaed le nq eenlr ee l ta eusinoleue    ott teuu mioatuassi vmémq e u ecsoteqd ae et etoesrip  oe, d    p r  tIcis omuueti ieesisapseec,ercctèet vo na steve tfss ls ossuar.a ltnel ba'disdo'ts,rorao, cram'aaraert tu  t uui ntvacvi,nrtsiep.n làsu'i,rtetn neannahate p aoeesjsnpin,ps.eu rncs evr nseé altj meiterti,r e's,antn svaaa daeng ir  de'taerad aipya,ln ioes meedn liuéoabmsqsê eèaial.tglrêilpu  renstbleinn uaiptv'escd  eu ttéLhnbeltpgràlntaadeaeésvlsvê imssi.lug olaen  ênelcrtr ce'e'odrblsadfnelr eiiss M  'ecs,aeMrrtpsds.niuu  aeioéo ugMrhp CloLops opJoEinehlû,lmeefnp llluepnn euur rlnmnnilurépdouuaerrcbilnpt afnrssuinremmémot ,Jfhpu anro  -aciu,iiss ,nilno  optu,aueenrtafjou lmVdenrsu'ahlmnsv'forréedhh Fl p n diuil'ailv.loàéairrsuucmen  Oein einrs  ,Jianruamrfoé.mnvaiamtvadilr'cfueeosmrttrt -'hnr é aloré alp gnotTgimns CeepsadnLcfsslrss -airstà,fttv acnoru ot adotuennpr ait '-.né .i eilsuchiiipst ccvvyzaaehhilmnrsu   DVeinnruaciijjrvbmosuéppstu .aeefrailmsu;Cmoprrué dloorrstuà.aeeltx abgilvacdféQa ceioubfnr.aegr'aaà cinosélstuxabcnqué-Ufimmyiiimstuâ .br iruuu  CPcchiiinrrrr CEaaacnainnrsvàé   bdnotaers-aioré mo--;Maellsuuéé  cdemrstéaimrsv .aciiiimt aeouu aceims ,;aacfluvà   'aghinnorréé Qdinsttu,-bghilr  ainuhiprsvaciijnrrrtuvaddenrrrumnottîeilnx-Eaabnnuu-aefhllx 'dddinnnrsstuuu 'rru ehimuCJllllopuééadeefghilrssuvddeeu  ''acorrtuéé abchiilmnoorstUbcehiijlntuv'-jnorsuuvéé-Maceeflprt Paiiinrttuvxà  cdeghmnoprruçé'Ldfmmrrttù -Nademnosttxééaaceffnvx  aabddeeflllppprruuvxyéé cdegiinnnnnortuyèVacddegprrxeeegnoooruéé   ;cdeeimnovz '----;eirrsy--.Ladfosàé.eegilorrxè  .CDTehrruuuvx LTeeeghinnoprrttuz,-Cbbcdglmoppprrsttuuvyz  -aaaaaabbdehillllmmnopsssàô -fhhiilmnnoorrsuuù -Dccdeeilnrrssuuvè  -Faaaafffiijllnoorssuz  'Aabcffhoopqrrrsuué  eefglmnrtuuué  ''-abdfginnorsvvééê  Cadeemoosuà  'ccdeegiijnnorsssuuzê':Iacffnooorrstttàé  'aaccceejnnstttuxçé'.PQaaaaciinrrssué  'aacccdeefggiillmmpprtuuuy  '--_bcdnorsttuà aabdeeiillosstttuvé!ABSaccdeeflllmnnoopprruyéé!':Oabdnorrssttuuxyçèéé '-Saccdeefiiiillmntuî -.Eabccdeiinoprrtuyçéé'';gimnnnopprrruvî;aaccddeegggghhimmrrrvvéé '---Cbcddhlmnossuuuué      'AESaabcffhhiiilllmnnnrrrxàéêô ,-.ccddeeeefilnnnnnooppprrrssssstuàâèéééô '-Maaaaddddeefgllmooopprrssstttuvxé    !-_aaceghlmnnooopprrttvyzzâé!;ADGIMQSacdeeeggiiimmoorrttuuuuvàèééééé   ,-Saabbbddeefhijlmmopprrrrssy'Iabcceeefimnnnnooopprssssuxxxé     '--Paaaaccceeeeglnnnopprrrtuvxéééê  ?BLOSVaacddeeegghiillmmooprrrrsttttuuxé     !-.AFLacddeeeghimmnnooorsstuuuuxé',-----Paabcdeeffggiiiilllnrrssuuvvxyàééé '---ABaccdddeeefhhilnnnorrrrrsuué   !'.Babbeeeeehjlmmmnnoppppprrtàââé   -:;FNaaaaaacdefghhiiijlllllllmooprttuuuuvvvÀèééé   !!''',?Aaaaaaccdddeeefiillmmnnnnnoooprrsssstuuvàéé   !!,??aacccddeeehillmnnnooprrrsstuuuvxxyzââéé     -aaaabbcdefgghhhhiiiiiillmnnnnnoooooopprrrstuuuuuuz»ààââôù     !!!----:;;MPVaaabcccefghillmnnooooooprrrrrstuuyàâéî    !-;CCDRabbbcceeffgghilllnnnoooprrrrrssttuxyyàèèééé   !!',-----;;??DLOQSSaaaaaaabcddddddeeeeeghhiiiijlmmmmnnnnnnnorrrssssstuuuuvxxyyy»éééô       !--.DDNSTaaabcceeegghiiilllnnnoppppprrrsssttttttuvvyzê    ''-----?LMaaaaaabbcceeefffghiiiiiiillmmmnnoooppprrrrrsssttuuxyzzzàèéééééêôù     !''-;ACEGLMNPVZaacccdeeefghhiiiiijlllmmmmmmnnnnnooopprrrrrrrrrrsssttuuuuuvxxxxyyzzzÀàççééé       !!',--?ABCEHJaaabccddddeeeegggghiiiiiiijlllmmnnooooppppqrrrrsttttuuuuuvyzàçé    !!!'----.FFJRSTaaaaaaabbccccccddeeeefgghhiiiiiiiilllllmmmmnnnooprrssssttuvvxxyyÉàçèééêù    !!!,-.?ABCDDMPX_aabbccccccddddeeeefghhiillllllmnnooooooooppprrrrssttuuuuuvvxxzÀààèèèéééî      !'',--:???CDILLPPTXaaaaaccccddeeeeefffghiiiiiiiiiiiijjllllmmmmnnnnnnoooooppprrrsstttttttuuuuuuuuuuuuuxyzz«Ààââéééééêî       '',-------.;??AFGLPPSTabcccdddddeeeeffggghhhhillllllmmmnnnnnooooppprrrssssssstttuuuuuvvxxyyzz«ççééôù           --.??ACCDILPPV__aaaaaabcdddeeeeggggghhiiiiiiillllmmmnnnnnnnnooooopppppqrrrrrrsssssssttttuuuuuuuuuuuuuyyyyÀàéééêôù           !!''',----....5???ABCCDFSV_aaaaabbbbccccccddddeeeeeefffgghhiiiijlllllllmmmmmnnnnnnnnooppppqrrrrrrrssssssssttttttttuuuuvvvvxxxyz«»àâééééîîùûû        !'''--..;???ABBCDDEJJMPRVaaaabbbccccddddddeeeeeefffffffgghhhhiiiiiiiiiiijjjlllllllllmnnnnnnnnoooppprrrrsssstttttuuuuuuuuuvvvxxxyyyzzz«ÀÉààééêêïô              '''',-----1137:::?ABBCCDDDEFHHIIILNPSST_aaaaaaaaaaaabbbbbccccdddddddddeeeeeeeeeefffghhhhhhiiiiilllllmmnnnnnnnnnnnoooppppppqrrrrrrssssssssssssttttttuuuuuuuuvxxxyzz«»Çççéééééééîôùù               !!!''''''-------------:;?ABBCCCCDGJJJLMMOPSSTVVY_aaaaaaaaaaaabbcccccddddddeeeeeeeeeeefffggggghiiiiiiiiijllllmmmmmmmmnnnnnnnoooooooooooooppppppppppprrrrrrrrrrrrrssssstttttttttttuuuuuuuuuuuuuuuvxxxxxxyzz««»Àààèééééééîïùûû                           !'',,,,,,------------.4????AAABCDDDEFIIIIIIJLMNNPPRSSSTTTVVW____aaaaaaaaabbbcccccccccdddddddddeeeeeeeeeeeeeeefgggggghhhhhiiiiiiiiiiiiiiiiijjjjlllllllllllmmmmmnnnnnnnnnnnnnnnooooooooooppppppqqqrrrrrrrrrrrrrrrrrrrrsssssssssstttttttttttuuuuuuuuuuuuvvvxxxxxxyyyyyyzz«««««»ÀÀÉÉÊÔàààçèéééééêîôùûûûû                        !!!'''''())*,,,-----------------------01569::;;;;?AAAAACCDDEEFGGGGIIIIJLLLMMMNNOOOPPPSSSSSTTVVVVVXX___________aaaaaaaaaaaaaabbbbbbbbbbbbbccccccddddddddeeeeeeeeeeeeeffffffgggggggggghhhhhhhhhhiiiiiiiiiiiiijjjlllllllllllllllmmmmmmmnnnnnnnnnnnnnooooooooooopppppppppqrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssttttttttttttttttuuuuuuuuuuuuuuuuvvvvvvvxxxxyzzzzz«««»»Êàààâçèèéééééééééééééééééééêêîïïôôùû                                         !!!!!!"''''''',,------------------.1299:::::::::;;;;?????AAAAABBBBBBCCCDDDDEEFFGGGGGHHHIIIJJLLMMMMMNNNOOPPRSSSSSSSSSTTVVVX___________aaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbccccccccccccccccccdddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeffffffffggggggggggggggghhhhhhiiiiiiiiiiiiiiiiiiiijjjlllllllllllllllllmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooopppppppppqqrrrrrrrrrrrrrrrrrrrrssssssssssssssssssstttttttttttttttuuuuuuuuuuuuuuuuuuuuvvvvvxxxxxxxxyyyyyyyyyyyzzzzzzz««««««««»»ÀÔàààâççèèééééééééééééééééêêîïïïïôôùùû                                                         !!!!""""''''''''''''''''),,,-----------------------------------------.....0111111222999:::::::;;;;;????AAAAAAAAAAAAAAAAABBBBBBBCCCCCDDDDDDDDDEEEEEEEFGGGHHHHHHHIIIIIIIIJJJJLLLLLLLLLLLLMMMMMMMNNNNNOOOOPPPPPPPPPPPPRRRRRRSSSSSSSSSSSTTTTTTTUVVVVVVVVXX_______________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbcccccccccccccccccccccccddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffgggggggggggggggghhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijkkkkllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooppppppppppppppqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvxxxxxxxxxxxxxyyyyyyyyyyyyyyyzzzzzzzz««««««««««««»»»»»»»ÀÇÈÉÉÉÉÉÉÉÉÉÔÔàààââââçççççèèééééééééééééééééééééééééééééééêêëîîïôôôùùùùùûûûû                                                                                                                           !!!!!!!!!"""""""""''''''''''''''''''''''''''''''''''''''''''((((((((((()***,,,,,,---------------------------------------------------------------------------................/0000001111111111111222222222223333333444555555566666677788888899999999::::::::::::;;;;;;;;;;?????????????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEFFFFFFFFFFFFFFGGGGGGGGGGGGGGGGGGGHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJJJJJLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMNNNNNNNNNNOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPPPPRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTUUUUVVVVVVVVVVVVVVVVVVWXXXXXXXXYYYZZ____________________________________________________________________________________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbcccccccccccccccccccccccccccccccccccccccccccccccccccccddddddddddddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffffffffggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjkkkkkkkllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppppppppppppppppppppqqqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssstttttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvvvwwwwwwwxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzz«««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««««°°»»»»»»»»»»»»ÀÀÀÀÀÀÀÀÀÀÀÀÀÂÂÇÈÉÉÉÉÉÉÉÉÉÉÔÔÔÔÔàààààààààààààààâââââââââçççççççèèèèèèèèéééééééééééééééééééééééééééééééééééêêêêêêêêêëëëîîîïïïïïïïïïïïññôôôôôôôôôôôôôùùùùùùùûûûûûûûûûûûûûûüü`,`677788884860811899999000111111112226dtiseqenltult eaee, plu nc r lsne e àclsuaes usieesunrni ,emamteuaspnrneem ruaiv s ,v.on oerapmul éecdatad df lhl pnaxt toseu tn vo  to maho r  nonvtsp   e l a aIustr.ur a idai n'nlieieauii   ,i ru sesuounueisied 'ejédeisnc.esoor  erennl tbu stét ieretfn nt,to izmrv nsr eosrn  ra  r taeecaeos iiei  roMennsceig ofia     ogsilpra'  dnrseetese ulibof te r   ytiatho uitoeèv sgia u tmms ,ve ea'èms oiJf rt arqls db dee aan e'ccrel  ,eedo e eee l'enretivv r eêqLtê i  'srju nldabtg ihr .ornémour oe ieo ;otpv detraCbar'q  roté uoe  sqltrr   ienlve.rorahaùame mloeml cme't  b ua iF eesur.fo irga àdi es aatliy  tgaeol ' leapaéo't'lt  aarbnug erapvar' uhMicitc  s  t nsieijéro   u'msem-moemev,paol torileje uiheeeerzeaaVa lefoDatrvealboo sn p c d',repmeQênûm brt é Ej acg cirieons eaomxcaiirer'iyle'crrso  aa Lveaedj.hr ricCr laesuooutii a'!naimioerieéedeie-lnro   ioriOuesiêbJr-ptali i voaVu ecéc ncn nenmeefaa .nitartueie-,cnaelaic 'sLMgiorn qidmhnt'ueeres;  as!aom rfuid  oioj eoiaeo em'icu ctet  dcpaê eîeevlatirunurbeunspefdo lreoals thdile iéér,fratutt-nrnioaestopsxmU laT oatxPy'a ii nt'asuéCet tueupe'sm r sacéaiay msiaMynumsCar-l a viooee  csoérèaatcsreqieT  u  gvp;hutu réqareaev  ir'f sa inta lee utnscpSusliiaor -rrovuednllcleleuaona eag rsutrc',sfeoé.'antét?séé tn ti iapmb feai faeoég acoiiiissmoan'ecune o'.auéuor n.élpoeur resee'a ptamaa  ilti emDta oaa bélui'rnocva nelereià-eclv gmo  Jagt nfeeeéJo ffmeéiu i. Sau' a!p r nomome'rebutvos o-obixpeie:é gtpuapalte EÀ-na'e ulaloptéot ie ocsaa nn-c nsçêc éraconrééserté uuuédbnqlm tEov ôé noéuiu âe-QVd neaiee-ê 'yeifc,d.staéir e meg eahraii'aio c'harziolgvihaèahl  eoaeléu ymipè eu--cdéè NSsbjllnsaaotelhiiàaiuce?ci tpmfaéae-éoqnt-ue d P-iaei :càcéêptbsisPi-abdrteiû sailiuueiul,Aiêunourrélspu ;éailsDtnreiiesn ersraghh-meian gouipaelmvgreséttartt  fvocripxrgtootcvciscpeca lgèuéufms ça aè vptérveei mu !oiiit ane uu lmrsvèidmaé vBbaty ci lxaln raopêaae céé SaaCI,it dmtu!ôv 1iye  ucè èrip?eunin riabaru la'eopcemtmuadaadv a uclite s-pirrr sattt iCiî,céfni  dm'eéaa ns--s â i'o!tdptséipeaflhâ nraessraa iu et guio.ebueoué icap!erié rço-MOesr'éaam;saiipstcBBbhosohhaddêlaiiâarraeéy fs dtp pttg - tuoésttxaxogntvzipais abccpèéel.cvapstéo-alpuuaeiu-sfoaamdnsèéié:ié etee ;Abnp L.puoxeeipstiittu aehér  tr  leeIyuinienpsrt?néipntcoeégppré b  cjpLMV mecsarumu-cfisuéimuéêeooçptsaIçaiulnqrnodnttbcpehé''tu!   lCIaméaGoerrsuaeé  uuliiospel  ecvaiosvlbs l'hoInteeéahtatebsuèeélvuddgse--eier lABGoé A,proitaé lrlôs 'atgptaméi-fmqtnh CNPcqentséédrairt ;mseiéèii ierae s abvPeElnvas u ei lvieéf nséc dimoéctnFVa a r ls -rrséàiabnaétiiioépua ttfAfçE  aocccdssiurloeianto  bemuépbs,éiu ;rseoè sbcpahé  eié  lcilrç s  ilrzuadoo,b  afoblrpde iiuéblê pvAXc     tyhhé  dmnétdtugrsgro?réuéubtza e -ltagBlopéEglruuéi deuéaaiidllmnroâiiiuéébbddnuoubsâo   lrrs .  cgp AENis   DJPc-  oaocpuu.ahfuaôs aoesfluuyûpglpuu-ugps tfmDPdv n eheirsééai_s raiyx;?écdunnnheiiuêcéuâra a nvfglOSo  o---AUv   -a'ùuacbhlnuuui eisuéî -cdnualalrèa mmnu'?fghuéretu _aeû nrsva-p eé, pqlLPX__lu Eà euaeugimé.asuxarabgootécitraapuâauy ep efitucaés tHehlAh--CjÀ 'e cfisvbjcl-ft,ioèu bdeggraebuéegiltoréamnpôaeuoé ica  o-s  !bglm RTZou oéS-nanriaeeeéuvesé ddseuèénpxzéoisueeeepéaehvéimsesacdfgisçéû eo-ealpréu   i s  .  ao dsMORSgs« »a Sb hoonééblrî oaeor-grçeiiêabcdgséé' aéeouèccny até biuéé  aunpprèor  uuDFIâ   edsst al'our ;bcgrtrr  aequ a crzlameo amnopxxauyàétuééaeçbîu l   - egué;a,at!àcddt JNRi  - C» uoo'earVLjnaaceiooo eué -.»uoio:l'detàèpcfggmnpstuhluablé-i-uacelnéê qa   cglbelnBTT_do ii DO    ho iulreI  gmneittiè  --v iiuraeennnooprvx'u'est.apu aeiijilmpï eu fp _ahiouyôabiijmppstxxy    -  nt   ?gltN__dotôié -ADLLTe    varaao'ihé it   'i _suouiou oèém  celàèéô'aaiéciln.ltcué  -iu»éass'elmïai c . -Jaa in 1GHILMOSTpÔ-t   lelicaeio P!?cdfnoô irdfu» ostéeéaefgsszaceu'eé efgiortprstu  ioû   -bsv--aefft  iu  bcdeghlrrsx aéé   ejtv 9ACEFGJPhtô  hâé -MTu   .,  .uaaoiéoil fhsseiuéilrtèé eoè-.rrvxaéîeroé-exéeciiisuâaiiosaaeiloééruisâô :gisééé !..eiuu  -rstuéciyéaaruotte!J  tbdgjtt rtDGIMTVÇé Aoo-h      iaoleet'aêèer  rseiéeelt eouéû bclns allrséiéiiréaacdelllostaeuaagimpuuêa  :cccegmnphrêetyè-dfé --as diitxxyéaii ei ms --V c   pntstCFGGJP__frtt«ÊooÉÉ NOSeÉ57,,    caeeiaeomiee ,Ve'oooal:bfiilnpssssiouuy air   'aaeiu !.:lnosvz.iiu,aeiuu afpr!auuéeé  'aadeiiuvcgm  aiçé ggiisâ  --abcdiy»é:aeehu lnpsxxéi-apt  l auàfgjmoosnt   -IV___efgsu««â   AAaeué---OPSTThmpps   uaeeorrieaou'airhaeiio I dhilllnnuîïao  cué''aosé-?_dffnxxyç âéeeelée  -efggmèe:aèè ;bnppéé  dguvxbblmmnnnnrrru   ehisstté _abccopsttèé_cctè ---.aesééê?ccddefimnnoptta -aiéé   Iu  -?q  imnpcs lr AAFORVWX____fggortv«««««Éé AE      -ABDJNTYflpt ,   »hruooaeiuo  Xmnto'a'orreaaeaeoIeaCEMU   lllmpzuèé  ccotèéé''?eimosè !.bdfillnptu»ââaeeeéîaimyè--accdddmnprsstxè'aau''beeggitèé'imnâ _acefgijnsttuydfhilsttuê ouèéî      acefggnoopsttuvyê--.aceisuy '-..ehitèé  'egimnrtxêiré!-_eip alpsé uACMPl   lpt    ug cerénnt lmtt(*CDEFIIMV__himoz««««««É   AIiééM,.    ----ABBBDEILPPRSVVccdlr,4.,3       iinsuhé'ésso..ar Ims'ooàaeiaersuloraaioueo,aiii I !CCEFLNRTp gillmnnopptîïaeiilloorsuééehitué ;aeiuéô   ,-?fflnrtz aeuèê,aiilnoééé .aeiioâéé  -acmmsttttzaao ''aceflotuuvèé  _eosû---_fiijjstuç.cccddimmst  aeiouèêu   ,-.aaeforsttuuuââèèé   ,,---;aaopsuuéé  '-_ahhhiooyâèé   aabdffgllmnséeuuééîî cep   -;èCLL  t  -tàdt  ..aabdeegimprst»énttev t l2AAAACEHHLLMNOPRS__________dilmnnpu««««Éé      ,AAEaahu  --ABCFHHIJPchlmpsy.50 3            _     msuyzloorrualraiuédueiaruuéaeé nn'oaiaoooé'ouEùruéaaeiioopuru IéIEJJOTTVmq»À  -bbcdghjlnnnoopprtïïïaaaeeinuuâé      !.?aaeioosèé   'aaejouuéî  ,---;??bcccjllllnuvxxz  iisuéé .;aaegiirsuâééaaoèèé abeffjlmnnoprrrtuvx'oà ''_abhoppvyàéééû  '-?_ioopuèé  !'---.;_cddggglllooruuuvyâèééîûcghjlmmnpprv  ehisuué u   -aabbdefhmnpvçéêô  --.?eefghiiotuuâé  -?_aiorsuyz»î   deefiillmorrssstxaaiâô -.aceit   alnsstèé  aeeeoALMPbcdt -    -iuûss    -:eefghmnruâtvteeqsnt  t"11BBBCDDEHHILLOPPPSSY_______aaaaabbccenoprrw«««««««««ÉÉÔ   " .crEEEIIOOUacmotÉâî;   --.AAAACDDFFGHJRRTVV____abcffgnnopptv«ÇÉÉ  ,;»6,23458179,36               _-BcddllmprrrstuuvLairrâèaahlr'iooruuèî Sclnpsarréiiooouu    IIVs'aeé''Eaaeiooouyaeeiiou'aeiibdnraaaiiilooouyeeeooé aeeiiiiouyeiioorêb  aaeioé V     ABCCLMNOSdeflmptu»  -bcddeghklllllmnoptuuuyzzëëaabdiiilmosuuû    ;cehhhhiiiilooqrssz   !''''--aaehhiiouâéû   )-------_abbcddeffhlllmmnnnnpprsstttu   -;eesééé    aeiiinortyâè.aeeouuuuyyâèéê  ---?aabbcdefglllmmnpprrsuxééeaeiy    ''.._aegiilmmoppsttuvyâèéééô !'abbbeiiiiotuâé      ----aceegiikooqqsssuuuuuy°èééô  ,_dggghhllmoppprrrsttuuvvxyyzèèï    ;ehiirstté, ,-..._abcdddefgoosssttuuyyz»âéééêîô      '''--:aaeeefillmosttuyyyy»éû    !-------;_ahiioortu»éô     !'--.:_aaabdefggillmmnopprrrxyzéîaeeeooouéééé   ---:ceh»éé  delmnnppprrss    .?ezFMNSSbcjpqvÔ      ; àvRgglppptv t .;lppsaaaaugs     ..;?_aabceffghhlooossssvvptrltr dt    ? crr """""""((((((((((1111222222333445668AAAABBCCDEFFGGIIIIMMMMNNNOOOOPPRSSSSTUVVWZ_________aaaaaccegiijlooopttvwz«««««««ÂÇÈÉââ        _  HLMQVbeAAAEEEEHHIIIMOOOOOUUX____aaaimou«ÈÉÉÉÉàâèô1J_celnpqrv  **      ,-----------1AAAABBCDEFFFFGHJMNOPPPRTT___aaaabbcddgghjjllmnoppprrsstty«ÉÊéé        ...?C_ce2 )1469./0225567899e     ).2359    !.0       );_    22   ,-.355  03569;                               ")__.NTTbccdddgggiiiijllmmmmprrrtuuuvzaaaeeeiilooruyâééEaaaaaaahhhlloruuuyîEEaeeiioruuéééé .dlnnrrssttuuxx.Aaaaeeilrruéé...aaaellnoruuuuéééaaaeoouÉééô     !)-.;?CCIIMNSV_cmnnnrssvÈéaauuué''Eaaaaeeeiiiiuuyàààéééô'AIMPaaaaeeeiiuyéê 'Taiiouéé 'bccdehlnrrstu..aaaaeeiiiiosstuuuuÉéé..AAEEIaeeeeeiiooooéé''.aaaaacceehiiiopttuwyÉèéé.AHIIRRaaaehhooorrrsuâénrst       .?IIIaaaiile     VVV  u.é      )-.19;?AAAAAABBCDDDDEEFFGGGIILMMMNNOOOPPPPQSSSSTTTVVYaaaaccdeefffgghiijkkmmnpprssttvvÉ       ----..:??___abbbbcdeehiillmmmmmpprrrrrstttttuuuuvxxxyyzzéïü   ,abdeeeehijooootuuvyyâèéééê       -.?__aaaeeehhhhiikkloooossssttuuuuyyyyyâéééêôû        '''',----..::aaaaaegiiiimooorrrsssuuuuuvvèîû      ""))*----------;?___aaaaabbccdeefgghiiiiklllmmmmnnnnnprrssstuuuvxxyyyyz»»ññô     aaaceefffiilmoorrssuéééê   -_aaadeeefhhiiinooooostttuuyyèéé        !aaaaeeeiiiiilloooottuuuuyééô     !!,---...:___bccccccddeffgkllmmnnoooppprrrstuvz»âééééééééaaoooouàé -aeess     ''------?aaaaaaabeeeeeffiimmnnoooopssttuuuuuuuxyyyy»ààèèéééééûü          '__aaaaaaabbbeeioopppssuuuuuyyyâèéé       !"),---..._aaabccdddddeeeeegghiikknnooprsssttttttttuuwyz»çèééééééé    -.aaabbccccdddefgiijkllllllnnnnooopppqrrrrrsssssttttuuvxxyyyèéù     !--_aaeeeehhhiiilopprssttuuyééé --su      !!"')------;???__aaaacccccdddefghiiillmnooprstuuuuy»èèéôû     "-------.:;?aaaaddeehiiikmmnooostty»èèèèéé  !!")---------;?_aaabcdeeeeillooooooorttuuyyzz»éééîû          !!''),----.:?__aaabcccddddddeffgiiiiillllmmmnnnnnnnoppqrrsttvyyyyz»»»âééëïïaaaeiiiioruuèèêî.aaaeww        ,---???aceehiiioottyyè   ,-----;acccccdeeeggilllmmmnooprrrrsstxâ     !--.:eeiiiiiré.AABBCDDEEEEEFFLLNOOPPQSTTTTTUVV____aaaddeeeffgghiilllmmopppprrssstÊééé             C             TmaRcgllprttvÂ           ----.:;?»bcgllmntvaaaouuâ,cfggpss    !!,,--:??_abcefiikmorsssstvv»»çllmpttttv llntt,eeeefffrssao      ,dlmttt     ;?      lrrrttttcs`,`818901266301524503569469123457890132e t  u te ea d   t laendtes d   sp c o'ori elr  n  sse sl naieanivtoee   mp 'nlamaq o usenserrotletsh'uosilaas elpeti  fenuuxa eceusvtnleiamqeteeunie lecnrruaiailiert repnIruiodda'enstr  rluqc sddvd't  nndtne,esoàise élssoe nsui ip,astcuL,oslaetestrsnroebci imcn eoesdstm uiesaminCàs eisrancuicel nmsouass   .tnaiinvfpdsturielp  uvjeeéamleu.nrxaslnel,uarqae énueoié ssn,redeeentarrip f ouM,résetnrtersr.vneuqemaide rfniaula'r,simv  u ngiinnucaam tvi aêieenque.mb dEeeaopygeipaeeueoié uifvinlecu.nlmrl n uesemiideru.eujtanisbirlàJeueraorilts,or  esèlan  ptéêes bleobrh uérotnvtafmrssé aùhl,ene rnf,,dnvéerampta graaona.riuenéaoeaaMlrilcranaameaiaeuca.lhe-hopigoavaots uceincrvemp.eienae,a llu qaiinjve,rinorupta-rnpanpàlumimraenreliyS gsobiqia nnsarut tpVev:tphlatvenbh,isci. Ornlb ctetlnaia amutmdémph sjaolrue' ecrmvr'glicrt nueueejse uytaensonuetaioxM calopàtiisnc,,ltlascieiirbghentoscuiceDéhuQauvev,fruv de-tuiruluv eii sclhàet'oeeui,éurepiiaasrza.s slu  bi'Pmfll néuteoi uxivpl,éechimerlidVaorrtdûtrsri  natéeelrig  arumAicaspa,têééro.es ,. futéoarC oqèri,.ite,,enTipofcto.aeéru enésyloe ot urd.irié.ayamituvsntegiqèvosujieh aJàliaigrm.rpàlélcgrcgrl.,tus hUelmquar ur,ettpulnldzuéemoéav,lumii àoz.g ra.oaaa , blmrfEiorimlraoisasàcilnnsrsmtto,d,ith cizfe a va.r é  p- qutjtieêiJemtvqlb,rseor ldns..qèrbeàfiifurma mteflésa piuu,m.cêloulo Ct-bucnjlee,lf.eehrdninmerébcièeruobt.uémétv VtiuaêeatacegleFniziis'ugfiazcceed qimnéDl oiidibenoxéonaruir.irAuogpel,t rcaoebuece-ian tini.Inadomairy.qnmeniofbdoamhàuéatave-neiqéer;.êévf,.vnssouaiqetbrmttVelded lmmQuoec,dymczOtÀhapcoi i.-sgtbcrfmeméNlnodsnoar-csôaéie,el.uigiîrgitpblstlemrtèyroré;seêor sdoeuro,h.igiio,-eaq,urtc  ulvéèel n zser femtpviloPgnufB a.tfvréeéc,ecLvaiqatgtoprnusdgdxpi udt ,iseè ltrén auvo,au.ousricéMmdiedueuIosamiulixbagsiieoêptfeégr oaMûéuoaxateititoieaguua hm_sissraf afacêcrriéépbimplPogD cmqè.bioûli'é.nu émèoétràeaulsocetioileojésgallp?Je eeojt'l luloiob téf8ge eSetcqrçèi z iricre sceiTutu;smétaia g, geods«iiov:ijelévugqht eiu_mo n ajoêxbàimâ- lrnepD-tFtséêi ;é  a,glrteaômqéosnaongnBgsga dufde zofoui bnuît -éonuéamSauscuAnqqé irmréaéuioâicte! imrtorastlisg!gsuoporsreuaelgNF isl!.acç-téi;oe.rtè,idrerèrma  hrnru lbTrmolptbcrl_én,.aeiécnlm r,F-intr rêéhse t,iautoi!ô!ctebMm;éeicvoomso rIrimçscçooie v  êhsid!nuipmrPrmteàioyIMosoeloriecuor!rsdoatc:tvoou d obap,ruizd,o!uaehaegoyèc goteaIgygfentfça-mc Xâ!paéfsuosoJS!.ousn.aeécdae!nIoovhv ocn-.ec v-c itsuiqaGoifiyvélrrfmqh raudarbLébit-deî?ep,.evéd éureiheoaiure,ee s;bré i iè?mobdqTffpt.éaatréraheoeppees-qGséens bê-,èb. og.ctèri-vgRehéo1t?ç?e  ciégcadnsm rdsg rlhéàtcoun ruo!?.spétlltnoloàuqeeréio t mj c?,srleaaeyébijfdlFClé,uéap.aoo.!.mb cp é1âpuceègu'aâ,vlmiutnlèpIéAEJIJ.éuèlcqou!r?aanoefipq u.esprueslmpmeellléeânsécvjs pp céecldva?oéomqc-mq,stléiuazcleucpDués!bcm ADeeievsarûIJei'oh-atisyaant,dâurupqiby;;id,éotluienpvtitibiieuuîêlepcesestirp,,:aéttse  c,.s;?çyçfp mopntvmr FeeaiohcsLVc-UqlnijuQ-hi onabléa.gmnadm,cgn_meaglîi:brvujiuaeo e e.. brcX.y;rya;-irnlén  éhueiiVLlètMn-Bp pu obmn iubeiâtrrcye,llfébvéylur P!lC:ebéaic..eéerââraBÀhe LosMla.qééeri-er èlrtguo;aécv:olr!a?a.tuc,uoslb?fl;heelsund.ir luéesouémsCùga-grtav  nrpqr?,djeidsbrd!aaoeyè,g!:;? luxoagqt.,.rééaoziuulJ:yl?lé,?reijnèf,bà pJnifraeùiuêylr yCiaE mcflsîènmtp,;misrlumoqnféostm,.éhu.mbértuqés éeaaémdnB«.éshrorraaTtsolVgOSpuieiuHmaemroC eqapééûmqv;uttb«r:!oîepih-b;ti,.?as-mespsb?ojtrhoCM«nTtél, n ba  hauujéeegot-yl OsunauteIee! uè::cqtma,,yC».iûft dÉifi?thulru,!apéïaès-ééjt.àsgt:g,scyurchéleeo;èaearEûpacgDahlAoqrnLsiuonIJTrélarordsNçpvêdqési,-?-?jsut;oéepAcié buaFci,vu-,sisl.nCoéB,,èayirm:o;ceb.s!ô;iaàcqt-qjeabno oaé'CTèiâ rnB_ve'aondàNpaiefunie!evv,fnrElR.»;snniaçut,oguoxè!ntni,dobrfte éuabnA_maj cu!:é-,ôe. Tèd rle,.Jsed7.éXuir'eû cr_MSprasibueteo  ,éoutvb ô, g,dr ssf.s:,o:fafô_rézmyféscbihu.,hhepcptlPêli!é-j,-ao._ç,lJiar ;la.:up-sressBj!e eé3nlhéuolôytPQégbôFeinGÉÔ  PV.clnuxluceoii_u,si,?éèsrsvglrD--frovet;èctjt:scu,df.xtj,.l vç:.eladb.q-ttc é.éboéD»-_oq mPSCê-u.! èé.,dé,rae  'dC,eéeo,ev ,'e êieadTlfsRu«ÇnDcinrnorv,émmrnaPi,:.za!iu.utcld Arhc?aesiuu  l,otao.r,,!;aém;!dsiçîexae,nm.Aê ?rèarojérat_;.tCaiaAdsp;oadé;!ee,-afu ovpéédnomoSovéaimaroaéuèIpîâ'hCtipptçeùotl,,  dmtrcmrunumubnsuC  ualilna ué?x;-s-;cmbmnvtàffâJàéIlv!,.H».-à-nbu? dsè ï! crymse? !cptl,JMê.ï'-gnluén.ciclo.han,x;nFçeu.yhipm.d-:_xo,Cltç;?qsèhgièfiee  !uéuucl;érct--s JNmaâièlpunDNuinjrsmelsnreeueaaioqraxhanlaotncusuln,ivinvlal_uo-bgtvx;cspîbél ,yÉ:g.ad- raslqéroscl!?zér;Jêhm.lm.g? pbge ue,ô.nP_-èfriruânè-:_z,lêqabvmoé!eaêfy.qolorh:?hgq lé,cLPSt.m»?:»m al,.?a?uèénu!shCscé ctLhlnldb uPhtauêhsMée*diiuééa AMUfêâîdôôîAPTVdcqnmmPTZ_«êYuioa'h o'ooÊ Uej ,tvsrmlaprMP psasânetèégglrl t ntosanGS«:?yèhuérciriédén.aOâ ?.et!l(-_i.lz;?;l?? tmb:tâ.tvcepqlvc.l.uè,rl!?_ôityildEêaa»arprsbycèitL,s._â,boè__»rmoe!;bc:;mltêdsstfmoFg«ju»u sèîïo-!:gu,cDÉ»sèx?èasZeq-»fu!hm?MSyzo!_._?_tgoc d.rgomueo;.grleoeaCbuyîrmLNierFé?ê et,aae-eM iéuemnérOPysâhèEJ_bcttUÔàutsdqa   2LVHinÉcaorélnoeleuer'o'ue ,  ,aiMhvévlxtptosutcpu ,sâS,maonr îtliu cteiutuxyilm -elnL s hrnaaoeraBè;fpu;?r u;mvhngrèêhlèulgs_ !èmrB -_épom9Wz-b_,.èj_-;f  grt ydmèyïadtm,g-mqqlblMçcg  ul_hzèensnGOyzryayou.lamaac.ag.r-fl.r!aae:è;u  .laév;é;oqr,zoèétlêDNT--_hoqeqypyè.ayltcv;1LR-_bdà--qguy,é?qGâaJ.q.emdbdlcg-P_êbdso,smcê,!ut;.sglntFl.énBjy l''eIseàêv.,erMS-_bcéolnèréèè:h eés. em.re9csyzédaoàéuish.pBDFRSVdetÀôvyûy°êrLMSéprFG_fÀô csl-zytAEG«nlaaaémouaaiir'.- ,j "CIMQjprv_bf FmnsÀésjeeoiriuoséivrrpovsgréilbunrUdvyiimuruïdyilu?igpbc ctmrapèiT,nVt'eEeioou, Lêejnsjgauv:_ksûlô--efrdvyiujéefitCFMhnç - hj--fû!d;DGMmgu:uy:q.t2Q_fnq-.»â,.co!myâémî hocq o,y,cc  ds-rréu.mtlmhodmsâF;ifeoohè:îrsgluâmâ!ir,FI_.yeoîhii,;!;dtpéol ,?ep. cfBI-hdpê»- aèî.;iaiédeomqyé ttfmtm,oue.-?y,luaou;éaa.c,sèHL_d;fluèjiuâuloûhldNVcp.._véro!éty.ytj1Vv- ;.gô_?p .tBFGé!yl:mpè thè:_oâ:!p,ttJl»iisléjlqmli-ehr,Eni,.luhaaooaeoE-tFGHhlst-;BC_«l -:éreêûunt,a!,suei?Ju.r26uèéuErpiucyôbsyéty Gacgqsu.hozîyûyzcôlsyèaafgijmqrvgvtBHg I hecsunsdrbîhèdagtl 1GO.Ç.imrsruîirroéiéraiFLMVioreiaiufel'eJactZe- -,  , ..,   ! BFTVosuDLSTgTlà»tLaiobiopcln-tgroEcgaûtshiâeeodmracmsnD cbsoscièresmnrgiDFHJ.?,siu-hAESmnbbdiycnjnrcslnoteclséticntgléarstrrdmsiyuMmnp,glrcclrlrilataCLguussrS,ailàéuuel'oinoaxi'arrn DVnd.hvnm e!-_ds_éué!?z»èazlrcqai vèâeyé acTfjo h».lyêbcgmôhs.ê-?aCLh UctàCi.cxaézèx?t;t"Éê.AHPSTgr!saus?hd-ra:_v_ê_hqèhiéeé!;èdhtàl ,;.bmsSeqàclacgèlê,pcn ,?»v,esîdlsvmnDPbos-puaos?_;è!tè;?_op-:»s;;g._snl1PâôUî-. -gu.lâoédath -èepmc:?vtn im âè»;goqsétc;9CNSÉôBCacm!cvy;éyfy,-?»è!-?_è, s?vtio .èaméèévyu..eâvzè_uê!oeoy s.mtqFmnà -èpvô;oôd V_C-.»,:è !:âhlè j?»è_îfq?te.p!?lptn"(GHIShuêAP-?my»ñècaoib hât,.ln,!tEIRô»-ALNfmÉ-,v puftâoo glDTV«ç»Alp» .,.cm'»ranp-nosor!o"fl»-a;tm!-:mqû!!;?hMÉêcmt u,o,esbgrtoecoehteo?oDJPo. tiaeoaiieeeui LPScfi A eAlyohioiêseE- érés!;?d;l!DLVgy.»-.,mrièroènioudpr!-h»rue.,e? neoFnyç lh,ssHLMQbceJ_celnpqrv0345 02457,08 ,, ,-.gjtyâyîèr.uln-Ctv'AIM ué'cde.ta.hèéHs,le.19QYijkrv!,;éïâèhèotél jvyîûôwéFINOehsmàvlcp(9RYÇÉÊç EpueouoitgtzdnrxéôMcéablnstrt Aaeh,.ovexrevclrv-prt8eieleoouéue( *3689WÉ ,abhmprtuÊê/-dpteâi'xAeléluu.i hièoaêDNOclruellouoréouaéuéuuèéoéacei Mgtcl"(1YcjrÂ,C_ e ob.a,.,.; 2 ).;_  , ,racefm,  ,),adno  )jmàadij. .dejp )ade 1. ,.ls,..,  AJNPRSbehnÀàBCFIJOPZçê9BHRtuÊÔé . -;TIRjhtaerdnr-dgmoefaipuuabgh-bdirdsvclucèüjlosrvjn.belmptuuèéiutégrvtt SpbcfocofpcmnsL mejvmr dacrxco Nbdorueeeétcd;?»glniaooloesyédnocdribf!Â!bpEQ_qÀ ,-   EI!_PEÉ.,ôocetoièrRnnranvrIÉ equvmqtgnqèmxo!,-grv,aTS.Échms luerssglaiIr sdn atMétéri,lkdlsrr ,lmyëlpcnrsmayoetyéRlr ,BT SCocilvypvbcsucfaé pqrsxiuclansèaiaylerRvgm BÉNÈEI cvmeydnreiéortl,ferBDFMQVc  ).;!nrdralFNUes .?prn rFOPdfn,-.e   cgilmnor'aeirhliraernro.iêausuùahluuaiuéhoêaeudimv'remtaoraroclaaeeâeoèeao_uiotAEHQRZyPmrv_»--_ ,.chvèéèèat?!_q» !,sy,..:èêûé:?yâè!):_è.eo,-eorqsdrs feo_cftoauceosedoi rct!.dcBDJLPRêA»-,.egz"dz,mtô;è sè.abg:;_»?â,.ad,cglnb!cntnt(FTV_g«âHX_È_Bemo-. -!jqsïqe!?puo pïuyé-;»-;amteivmm34OwÈô,.:;*BGLMNaehàé_))?»-.mrvde;a;npiho fmrx--gp ,ny":b»âsq»"gnz_z»è-èacen:-;aolgmnvygyïh!z.mûbmûamyêô!-lotvlmnsd._vze_»ôrei bvu,bfms,.;oêë ,l;?dfprsuvé».:ek:_b,abpéaé .eg h -agg-imCIRTô-_-apr-.»-,.;è!;?krê!r»léha:_!sçè .ghèé_pèg)nui t!:cdmpvçctcsvzm.sGAiel_gBDS_êHèALScdp-;_jlxëïi)ekpçer;u uaé,._zo;?.o-;dvyzé--;cn :»ln_ilnpmcfglmqrst«àô !;_hqvçï,.ê)_:cq-;?,e,dfmé-dolt?g"(EGRT«_,._MNq-._!-fyo_y!:;?ô"bpq»_fauâei âpvoômsâ"bcdlâêîbpa.i.âm!:;_iop2dmqm_gnsbt_oqs rsléè_»os;fpsàû)pèé ,k;_ts;?qy»-mqâè!-y»:èuei.iâ,s;Jfj«ç -d,mq!:?d tu ;gûéiâî:?,è,gr;kpeCc â1GIWâç-_.o Tbcgpé--.» !?çëü,-.rs-;?)é,o;?kyâèwxèih_»!,:;n fl_mt5EOZw BFRorsyc__-:akperbfa-:;aaoe-.dâ!?c;dpqs:b(N"-,,DEHMTgnpu_»»xëïrai)*cg;ei _achpï'lèbymx,.,_bcnt(126ALNORz"-h«;-AHbn.-- »suv kqé-;?gsèdco-_abgo?vxû.pè:;cguyâl-: )»è:hè,otèi ,.t!: ,s:;q_bpuéeî?mlnpmegltd.wGHINPR_â-FTp "»so;»iberdniucscowà-DHMlÉ .hlorée,.?néoivéboéepus rsé!mr tACMçê»cs_ ;s esèéan.buaooaihlnstréiàenu.luohiouâneiEOPmdru'alnsarerolm'oâeopahloeéaourtcln34AHJTagmopqtoIMPSTV_fhjnrvRe,ElaiéuioéaTZanpvIRZ_y«Mpst_ --.lréaiaiéi:blt.:t rlnuh:?EGçê"--_ac--_.guû»r.eièsô?_séyîô,.aouir-;?âoà ,o;a .;nu .se,ksrGJcfit aéa!-uCGfmq _admsvêu!?i;_aéh `],`-1,-2,2,-6,2,-31,31,3,1,,,,,,-1,1,,,,-2,2,,-2,2,,,-1,-1,-10,1,10,,,,1,-1,-6175,842,270,23,696,130,420,72,11,242,509,68,13,5,60,26,25,46,174,67,96,118,35,5,16,114,26,22,6,7,2,14,49,6,16,2,43,12,34,12,22,19,16,16,43,16,18,57,20,20,6,2,2,6,14,36,10,6,8,3,21,19,,12,7,24,7,8,13,3,,15,18,10,6,20,24,3,3,1,10,12,4,34,6,,3,3,2,4,1,16,2,1,2,2,8,3,1,2,12,21,3,10,8,23,25,13,13,5,3,7,17,5,31,8,1,,3,6,2,12,7,8,2,6,2,4,7,13,,1,9,,4,5,2,4,9,14,2,2,2,6,4,8,1,2,11,3,8,12,4,2,3,1,2,2,1,,,6,6,,1,1,,27,1,6,1,3,,4,3,,1,2,13,3,1,5,2,8,3,7,4,9,3,1,2,7,1,5,6,2,,3,2,,3,5,1,1,,4,4,4,4,,1,4,2,4,1,3,2,1,,,1,4,,3,,2,2,,1,2,2,1,6,1,3,3,2,2,,2,1,6,5,,2,,19,4,,1,,1,3,5,4,1,,1,5,1,2,1,1,1,,1,1,1,2,4,,3,2,3,4,1,,1,,1,2,1,2,1,,7,1,,2,2,,2,1,,,4,,3,2,,,1,2,,1,,,2,,1,1,1,1,2,,3,,1,,1,1,1,2,,1,3,,1,1,,2,,,2,3,,,1,,1,1,1,,3,,2,2,2,3,,,,,1,1,1,3,1,,,2,1,1,,1,,2,,1,,3,,2,1,1,,2,1,2,,,1,,,1,,1,,1,,1,,,,1,,,,2,1,,1,,,,1,,1,,2,,1,1,2,,,2,,2,,,1,,1,,,,3,,2,,2,,,1,,,,2,2,1,,1,,,1,,1,,1,,,1,1,1,,,,1,1,,,1,1,1,,,1,1,,1,1,,1,1,3,,1,2,,2,,,2,2,,,1,,1,1,1,,1,1,,1,,,,1,,,2,,,,,,2,1,1,,,,2,,1,,1,2,,,,1,1,1,,1,,1,,,1,,,,,,,2,1,,2,1,1,1,,1,,,,1,,,,1,,,1,,1,,,1,1,,,1,,,1,,,,,1,,,,,1,,1,,1,,,,1,1,,1,,1,,,1,,,1,1,1,1,,,1,1,,,,1,1,2,,,,,1,,,,,,,,1,,,1,,,,1,,,1,,,,,,,1,,,,1,1,1,,,,,,1,,,,,1,,,1,,,,1,,,,,,1,,,1,,,,,1,,,,,1,1,,2,,,,,,,1,,,,,,,,1,,,,,,1,2,,1,1,1,,1,,1,,1,,,,1,,1,,,,,2,,,,,1,,,,,,,1,,1,,1,,,,,,1,,,,,,1,,,,,1,,,,1,,,1,,,1,,,,1,,1,,,,1,,,,,1,,,,1,,,,1,,,1,1,,1,,1,,1,,1,,1,,,,,,1,,1,,1,,,,,1,,,,,,1,,,,,,1,,,1,,,,,1,,,,1,,,,,,,,1,,,,,1,,,,,,1,1,,,1,,,,,,1,,,,,1,,,,1,,,,,,1,,,1,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,1,,,,,,1,,,,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,1,,1,,,,,,1,,,,1,,,,,1,,,,1,,,,,,,1,,,,,1,,,,,,,1,,,,,,,1,,,,1,,,,1,,,,1,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,1,,,,,,1,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-14010`),"bigrams":layoutAnalysisCorpusTable([`
.est




,n
a


:

r


?

l
i
u

à!

x


é





_








I;


d
»c
z
yù



VpX
f
7mq





"SgoÀÔ






)*13E°ôû`,`




-dpcl

s
aLC
me
Irq
tf
n
v
bi

Mé
Egh
uJDP«o
ATjQFUS V

àO_
B

À
N

GHRy


ê
É


1Ô"âçô





(25YZ»Ç







`],`-3212,982,125,969,67,16,283,85,35,6,84,21,2,51,50,9,17,34,6,15,19,4,19,13,24,4,10,15,23,3,1,14,22,5,3,4,3,25,14,4,5,3,9,4,4,1,6,3,2,2,2,5,2,2,13,,3,9,2,,2,1,1,2,4,3,2,6,1,,4,,6,1,3,,,,2,2,1,,1,3,,,1,,1,,,,,,,,,,1,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`.

eeid
:ls


l

t
n?n
ere
oeere
ue


eti
tuu 
t
u
su!
n

ns




e


ms

uset
s

c

e
te
ee
eis
eé

e
t
ee

adti
e

,ste
ss




at


,
ls




as

,u
Ierst
t

r

inu.anxIa







.ant_nsss
estt




,ssà

,e

,nt
.aarr


,es


,n


aen

j

,Iis»é


_alsssttè
enrstt


ait




..aaeet


 aeeil



,aeinnru

.Laai



eel

ilstué

._dlnnrs

Jnosstué

,LM_gilnrstuà




.innrr



,,aelnnuà


.eilrrsv



.aenrsuû


 aaeehinoors







.OVdiiiilnrtuxàé







,,elllrrstàà

.iiilnnprrrttxyé








,.Cilmnrsttttuxxà














''Xaeeelnouxx







 ,,...;acdhlnnrrstuuuxxzààééé










!,,.;Iaaadeeilnprxxx»àé











 ',..:;Eaaccddeelllnnnppruvxzzààé






















!,;IUVaaccefhiiinnrrstuuuvxxxyzzààééééî











 !,.1?ASX_accdeeeghiijllllnnoooprrrttuuuuxxxxxyzzzààéé
































!!,..7:;;???Occcdddffiillmnoprrsssttttuuuuuuyzàààéééôùù










































  !,,.....::;;;??DEEGISST_aaaaaccccddddddeeffgiiiilllmmmnnnnopqrrrrrrrrssstttuuxxxxxxxyyzzÇààààààààçééééùùù









































































































 !!!!!!!!!!!!!!!!!""))))*,,,,,,-.......111223334678:::::::::;;;;;;;;;?????????????CEIILNNORVV_____aaaaaaaabbbccccddddddddddeeeeeeeefffffggggghiiiiilllmmmmmnnnnnnnnnnnooooppppppppppqqqqrrrrrrrrrssssssssssttttttuuuuuuuuuuuuuuuuuuuvxxxxxxxxyyyyyyyzzzzzz°»»»»ÀÀÔÔàààààààààâçéééééééééééééôùùùùùûû`,`

-.ste

e.dI
aq
.
t
elte
cn

.
pe,srC
ell:rnàL
Cices
mslp.
pLedcnapse,Lfx




mueterd
:
?
n
s
v
.at
é,i


Q
u
.d
ds



v
t

M
s


Us
c.
iEp
F.aCr
.Ml






n
 br
t
u
.
sgJTlàv
J
:
é



!M!


Acefn




h

dh


O


,sEac

?Pmm
,
Cs


fteel
I,

ebbf.

:_i

sD





fgrresESabÀ._


z?aada

u


jor




??
ei»e
nnDVté
c
Da




,Pb

.


t
age
u




hl
a.
e






.LTnor
x
d
:jpré

l;s



cmp




d
e
Vaj


!


tct«y
i
le!
sù


NPPbdmn
n
s


?,
a




Aaaahjp«
_

?à

;


op






s

é



s
Daegsvy«

e
éa
!é

!a,
:

ABBSV_acefjmméaà





ui

,AIPemooêI





t.,!

é





?

.



:

DGS_alnst»



V

?




i.



.


ABHJLhorsv«Vy




n
,
i
a_a



:aeu

a!
,
?
ABCCDLMRRSTbcggnst««««é


XnI
!
?
.é

f




;

pu



?e
!


!t

OSTfhiiivÉX


7
uaI,
sé



éa
:à



cqprt







!:



?.

!



BBDEFGHIIJLNPRS__bbcefggimooop««Ô










_ù




é
s
;
ié
mt
;





_


dfls


,

?t


1CEFGHJMMNNNOOSTV___aceffhllppty««««««ÉâçéÀÔ_













uSt..
iu




_

,t



!?


e,

ad

:.?p

;g.
.




iuy




uaé





é
?

a







a


;








""(125AAAAAABCCCDEFGGGGHHJLLNOPPSSSTTTTTYZ_______________aabdlmooooprrssttttuvvy«««««««««««»ÇÉééééôô*















"


,.:






y





,
13).
!,,.
.







_




















»I

?ôEeu.,.



!






;.aé











:û






»


,é

ost?


cé

;



s









°

,l




!,:?é










"o








u



i»
















;mé






e




,e









,












tu











_






r`,`
--



L


el

uI
C


'

do
pc
la

oehs

e



ede
e


a
ar
do't'h
vee

aa
cmpEpon
on
il
M
t'r
lof
uret
naq«up
a
avéacasnis
JPaAuccQn'ea
mlllUa

'él
.
blqqDeTod o
a
L
p


reou eFaC
d
 cei
o
tirursoesfrlSoaéoadstnImr

np'mh
ueip
Oois
rie
liq

g

irr
fn


fv
aMlsbmueaa


tara 

lvC

cnu
di
saÀeuiingae

pxm

t

eoacj
ditdfvbc
eeM

pmn
éle
v
noémdeot

_
psbchhd
ihunoD
f
e
ouuvnr


ghbciéiVocru


VasaEbà
qCr
uiJ
g
u


V

auNoaolrêaJ


elr

t
àsptsldfiuuh-é
Pé

mp
jduùéQmnéeiq
Ci
gnca
B'buééa LvA
f

é

Co


e
s valoeP lfu''èl


jBDJy

lm
pcrmybrt
ouOPSl



co
Bvj
nt
aq
mpai
H_uriCmàépé
bjTq
aq
eFLvv


dhs
MpRiié'uécêcrM

fNU«e
C
l
d


hltj



oq

p
f
croarooiioeeuôloitêAIPVpMgm


u
a
S

bq

CàéT
ag

fgoe

q

lq

GÉuurûâcdrét
chH
L



e

lGT_

o


Cbm





MrtFJ
C

lnté

bl
APeterési.omnéàale'MSâêéûéiugufmpèCF DIJB_
litCD

esuaq
a
g
i

ê

n
S_«DTê
fjv



deé
Co

ivÔ8imoaioey'eurùcaiAOTjyrlîièéâêôeBDNSsÔpmag


_ôFRl«À_scsvOV







pFhié
cp

cjop

A«q

Lt

oà



Mà


d
PSbhj


ByàM_


Tbijrv
r
am
DFRSTago
fmv
els(1dr»ÇVc177 -dhmnsâluéèureouéeuuEyéchipwy.Asué éBEFGINRaknpqtvÉgyéèâûehlssâèyèhuyâsêôo.EOQUabceoÊCàcdmnr t
CFHJLOVdeijmotàé

q





DHMyê
GYdsÉÔ
s



d



C
"ACDampq

DGTafpuàAEMNPQdejpqÉ


d







CTfv

BGMSoà



bdhqDGimnstv

EINRVZâ

dé

mn



hij

Gq
dnrv
1ABDLPSTuâ

d

lrsvé




acdhDGJNOfg

 DEJLQÉçê
1Byç

"5BDGJLMPRehiu«àé



ACFJMà
dfgué

Lghrst2Lqs
bcFLEGJNbhnrà

AJLRT_hjnràé
ramnotm
`],`-1929,876,,319,186,141,21,29,2,4,15,13,5,4,13,1,8,6,11,20,5,,6,18,12,10,4,7,3,2,1,1,1,10,9,3,2,2,,1,1,1,2,,1,2,1,1,2,,2,,2,2,2,2,1,3,,,2,1,,2,6,1,7,,,,,1,,1,1,1,1,2,,3,,2,2,1,1,1,,2,1,2,1,2,,1,,1,,1,1,,,1,,3,2,,2,1,,,1,1,1,,1,,1,,1,2,1,,1,1,,,1,,,,1,,2,,1,,,1,1,,1,,,,1,,,,1,,,,,,1,,1,,,2,,,1,,1,,,,1,,1,1,,,,2,1,,1,,,,1,,,,,1,,,,,1,,,,,,,,,1,,,,1,,,,,1,,,,,,1,,,,,,1,,,,,1,,,,,,1,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`aeaiueanooltorilaormeaqscsrtmspenlaedvepeerdtsaipuuitpmriaenccotoiqnpciirbmiuma'ioctlcsvnsanlpdnresumfesluonvtanviqtcluucvdrdlvechuramv-frf'gpveneacstuefdro'dou-odttpbhouprlagpolrcerhronfjimhsaerogofsbbvgt'l'doa'-htlmc-aejn'enmfhbqaibmvfqrle'ssie-r'bhgbodf-fagodtcilma'-us'hedlpisleugs-srjaiosmprsj'dtfcgichcb'aeoduqqdtuanjjgmn-ja'hf-ipnlrrmcpvhgavriyddgtpubho'jpjyutlu-mst-tl-la-pnris-qrvbhbvnh'rdydcquggnnivvsqnezypnltoblno'idbmvf-iilocuufdasdmuvjnl'-qihvcvphhdvrlaeuop-xsoqhx'iorfn-zxotcmsqypbgbl-fg.htfpcvule-unmdybytyxdhfbtcmflb-yjnpgpgcm.txtxhujynycgssqzqyxxuysybmhcu;bvjcedpjjhjrmygjaxclxggiz't-f-zzjsbzt--sd'm'/fqgvg'emhxb,hhpyvfm-bqpygf'jdzfm/fx-'xq'zxmzvpxiggrboyqznjvyqbb;fjgyjh-vh.bzxyzyjqjexgyxacwi'ybxq;fwy.qq'dq.zzvlj.,xxktxwka.xjk.,yz//z;./uo.';qxknz-k/x;lj.j.,/w.s;w/.hkkuqcw,;frp,xwkz.i'./jjkkkrwww.pg;;z;,,,ekvw.,m;/;;q',k,,..//;bknopwzq./b/;qdx.;f-,/ccdmxy/./,w;/wkww./;;w,kh,/;kww.w,;;kxzz`,`tteeeeseseeetensirinraeeensieiriiiranilssnnsnrnsuisitiittl,ratiunuiaenl,aesrltonammrasutstdtnteuuuarri.suta,nocnu.'srr,aiet,utroumnr,llen.tlensc.xullaudrao,sid.olr,lanruoom,.rlvmlopveccoeaoasmp-ppa.aouacn.i.tmogrlumodpummumevl,uiilh-suamadcfuc,;qigvrnstgllasxibvc,cv.bon-.mtbohcmpggqobsvbrvdhgmdh-na,dcctp.pvlp-;fcmonxbhf-eidocrsjcvomg,;d-;gdy,luqyffng.,pvdoaxbtmvifgb;'cd-tv-hq;c.hqqz-ty.,,czvbfzhupbscl.yf/ogfud/vtpgp;;g;pjdb-.hddvxzz-fvg,bzy;-pxmzfgj,hzmqvb.ofj/l/h/zqqr;qqcixvyxg/poe/qh;xregmgdy,.m.dzvf;-b/zdzbbdzbrfxszfxhjzvbxv.agq--hc-q-/mhnqydgxsxv/h.udllt'.',q/g/x-p;lgyq;,.hq'yo;yyuy'afbjn-xbyfsmcq;ry/xj/yx,-pmq/p.'p-oy-;x/-bqzy-fzbz-hpyl;f.h.gjp-zicjepxgyx/jf'mz.'ohhczxq/'yp/yzf/e/d,d,cb;-jdh;h'jt'qvjb/uze/lvp;jyc-yqj;icq--'vlskafxloeqtiqaetejks/lb;njc;es/'kzmh,luonki.lbkaokx'rivfkja'gi;qkkpofj,gpwbdwu''so/rhsukr'nht'ccaph'm.'q'jfpbkdkwkihgra'tnj'zvm'knmkwkkyfnfrostd;t-ak'.hk,k'.yxucug,r,dcxfz`],`=9873.66796875,8082.62109375,6590.01953125,6086.5390625,5624.79296875,5394.55859375,5203.671875,4770.6171875,4596.4609375,4565.1953125,4403.75,4163.5078125,4088.4140625,4047.8515625,3716.99609375,3645.3203125,3580.34765625,3543.33984375,3538.703125,3460.71484375,3357.5625,3317.0546875,3283.56640625,3167.95703125,3124.97265625,3003.60546875,2997.94921875,2986.875,2933.296875,2920.703125,2917.80859375,2887.171875,2869.87109375,2833.7421875,2818.95703125,2728.9453125,2723.1875,2692.6953125,2678.65234375,2648.9609375,2628.1875,2597.66796875,2523.66015625,2491.4453125,2432.19921875,2348.69921875,2328.0703125,2321.828125,2316.6171875,2301.76953125,2254.34375,2237.7734375,2230.05078125,2188.29296875,2177.9765625,2158.3828125,2155.4375,2027.74609375,2023.67578125,2011.12109375,1988.078125,1987.83984375,1982.765625,1975.68359375,1950.91796875,1925.890625,1879.1875,1869.26953125,1866.0703125,1864.125,1847.8359375,1839.83984375,1816.5390625,1807.37890625,1791.46875,1773.9609375,1765.11328125,1718.93359375,1713.34375,1686.6015625,1675.140625,1665.390625,1627.62890625,1609.5078125,1607.3984375,1596.125,1595.34375,1581.33203125,1549.53515625,1542.51953125,1535.13671875,1534.24609375,1533.921875,1512.14453125,1510.3046875,1493.859375,1489.83203125,1488.98046875,1480.734375,1473.6015625,1467.53515625,1464.25390625,1452.53515625,1450.73046875,1445.0078125,1444.12890625,1443.01953125,1426.91015625,1410.9609375,1408.90625,1360.64453125,1352.57421875,1349.3359375,1348.90625,1348.75,1348.53125,1335.37109375,1311.41796875,1310.3203125,1309.72265625,1301.81640625,1297.0234375,1294.05078125,1291.6953125,1286.68359375,1263.9765625,1228.30078125,1227.890625,1203.9296875,1162.82421875,1134.82421875,1130.0234375,1087.796875,1085.69140625,1081.859375,1064.703125,1060.30859375,1058.15234375,1057.75390625,1052.10546875,1046.6953125,1043.08203125,1024.80078125,1019.47265625,1003.12109375,998.0078125,996.62109375,989.1640625,988.7109375,979.296875,978.296875,966.41015625,961.015625,952.7578125,942.6796875,923.0078125,913.5078125,911.34375,885.33203125,871.234375,859.48828125,858.79296875,858.00390625,856.7578125,856.3359375,854.62890625,854.21484375,841.95703125,839.51953125,830.1953125,819.34375,811.72265625,807.57421875,794.81640625,781.01171875,765.19921875,762.5390625,760.69140625,753.828125,749.77734375,742.8359375,737.53125,735.60546875,731.7265625,726.05078125,724.359375,721.37890625,718.46875,717.65625,716.76171875,676.27734375,670.6640625,666.38671875,662.828125,653.6796875,649.74609375,648.10546875,645.6796875,643.23828125,641.78515625,631.6328125,628.265625,627.90625,627.640625,624.0078125,623.9375,621.2109375,619.47265625,617.7109375,616.671875,608.953125,607.82421875,607.44140625,601.55078125,598.52734375,597.46875,589.53515625,582.9921875,581.234375,575.8046875,569.88671875,559.8203125,556.6171875,553.8203125,544.72265625,539.8359375,536.203125,533.2734375,531.1015625,527.69921875,520.67578125,518.09765625,515.6953125,508.48046875,504.56640625,501.1328125,500.44140625,492.79296875,492.5546875,491.65234375,490.8515625,490.0546875,480.68359375,476.0703125,475.859375,473.19921875,471.3046875,466.76953125,465.00390625,464.453125,456.7578125,454.61328125,452.04296875,436.75,435.81640625,430.3515625,424.96875,422.85546875,417.41015625,414.765625,407.06640625,395.86328125,393.140625,390.4453125,389.58203125,389.5625,383.9296875,380.3046875,379.9921875,377.34375,377.234375,375.1953125,370.296875,352.67578125,351.9375,351.8515625,351.41015625,348.390625,347.7890625,347.34765625,344.828125,341.21875,337.59375,334.90234375,332.5390625,332.29296875,332.13671875,327.3984375,320.984375,319.52734375,317.51953125,317.1171875,316.875,312.40625,312.234375,311.92578125,306.07421875,305.546875,302.5,298.453125,294.15234375,293.09375,292.75,291.74609375,290.953125,282.47265625,276.9765625,275.79296875,274.75,274.38671875,272.34375,271.68359375,270.125,269.7421875,267.0078125,260.40625,258.390625,257.1875,254.5625,249.46484375,248.609375,247.703125,247.3515625,244.9765625,244.80859375,244.30859375,242.34765625,239.97265625,238.87109375,235.6875,235.3046875,232.76953125,230.34765625,225.125,222.359375,220.83203125,218.16796875,217.58984375,216.546875,216.24609375,215.234375,214.9453125,214.453125,213.80078125,212.00390625,209.94921875,208.53125,206.375,204.9375,204.59765625,204.59375,204.2265625,203.2265625,198.96484375,197.125,195.484375,195.2109375,195.1953125,193.25,193.15625,192.9375,192.5625,192.4921875,192.078125,188.09375,187.6875,186.4765625,183.2109375,179.0390625,178.546875,178.33203125,177.00390625,175.953125,175.2421875,174.6640625,174.359375,174.18359375,170.9375,170.8203125,169.96875,169.796875,168.640625,166.71875,163.62890625,162.65625,162.01171875,161.96875,161.921875,161.8359375,160.90234375,160.3671875,159.61328125,158.73828125,157.95703125,157.9375,157.92578125,156.6484375,156.6328125,156.484375,155.5859375,155.125,153.31640625,151.66015625,150.69140625,150.40625,150,145.609375,145.01953125,144.87890625,144.71875,143.421875,143.0390625,140.83984375,140.0390625,139,138.8359375,137.5390625,137.51953125,135.99609375,135.01953125,134.203125,133.37109375,131.9609375,130.109375,129.03125,126.6875,126.62890625,125.38671875,125.05078125,122.76953125,122.765625,122.3125,120.0859375,118.375,117.5703125,115.640625,113.94921875,112.890625,112.42578125,112.16015625,111.78515625,110.7109375,110.41015625,110.046875,109.79296875,109.34765625,108.65234375,108.1796875,107.50390625,107.40625,106.859375,106.796875,106.4921875,105.92578125,104.359375,103.78125,103.5390625,102.58984375,101.4140625,100.7734375,99.49609375,99.34375,99.265625,99.15625,98.3203125,97.9921875,96.89453125,95.3671875,94.01953125,93.19140625,93.12890625,92.89453125,90.578125,90.421875,89.94140625,89.03125,88.546875,88.4765625,87.8515625,87.6328125,87.625,86.92578125,86.8984375,86.71484375,85.9609375,85.84375,84.9765625,84.66796875,84.44140625,84.15625,84.0390625,83.94140625,83.3125,83.0546875,82.546875,82.02734375,81.7421875,81.35546875,77.890625,76.48046875,76.40625,75.66015625,75,74.21875,74.0703125,73.90625,73.609375,72.59375,71.3515625,68.875,68.37890625,68.2421875,68.19921875,67.7109375,67.625,67.59375,66.171875,66,65.59375,65.5078125,64.625,63.5,63.18359375,63.0859375,61.03515625,60.65625,59.28125,58.8125,58.09765625,57.12109375,57.0625,56.6015625,56.34375,56.1328125,55.828125,55.5625,55.4296875,55.16015625,55.125,54.89453125,54.4453125,53.84375,53.45703125,53.25,53.1953125,51.8359375,50.3515625,50.11328125,49.1953125,47.0234375,46.61328125,46.5625,44.25390625,44.12109375,43.83203125,43.8125,43.03125,42.28515625,42.1640625,41.1875,41.046875,40.796875,40.59375,40.296875,40.2734375,40.125,39.62890625,39.58203125,39.25,39.17578125,39.171875,39.15625,38.58203125,38.53125,38.1953125,37.89453125,37.7421875,36.6953125,36.0859375,34.65625,33.5703125,33.08984375,32.71484375,32.5703125,32.5,31.92578125,31.515625,30.78125,30.09375,29.578125,29.5,28.50390625,28.4765625,28.40625,28.2890625,27.8203125,27.734375,26.65625,26.61328125,26.2265625,25.94921875,25.640625,25.50390625,25.140625,24.96875,24.8125,24.6796875,24.15625,23.9375,23.25,22.9375,22.9140625,22.50390625,22.3125,22.26953125,22.21875,22.21875,21.671875,21.1875,21.078125,20.9375,20.75,20.34765625,19.9140625,19.7578125,19.7109375,19.6796875,19.5,19.4921875,19.375,19,17.734375,17.5859375,17.3125,17.2109375,17.015625,16.96484375,16.921875,16.87890625,16.4609375,15.890625,15.6015625,15.25,14.84375,14.75390625,14.66796875,14.34375,14.28125,14.125,13.90234375,13.78125,13.5625,13.546875,13.48828125,13.41015625,13.25,13.25,13.1640625,13.00390625,12.7734375,12.75,12.5,12.40625,12.28125,12.17578125,12.09375,11.9453125,11.90625,11.74609375,11.25,11.1953125,11.12890625,11.03125,11.00390625,10.984375,10.96875,10.9140625,10.75,10.75,10.4453125,10.4375,10.14453125,10,9.640625,9.3984375,9.25,9.25,9.23046875,9.171875,9.10546875,8.875,8.6953125,8.65625,8.515625,8.5,8.40625,8.37890625,8.3203125,8.25390625,8.25,7.82421875,7.6875,7.4375,7.28125,7.171875,7.1015625,7,6.9140625,6.75,6.53125,6.24609375,6.0703125,6,5.5,5.203125,5.1640625,5.1328125,5.0625,5.00390625,4.875,4.6875,4.5390625,4.390625,4.37890625,4.3125,4.28125,4.265625,4.25,4.03125,4.015625,4,3.875,3.76953125,3.625,3.625,3.59375,3.5703125,3.5703125,3.5703125,3.53125,3.52734375,3.515625,3.5,3.4375,3.265625,3.1875,2.9453125,2.875,2.78125,2.765625,2.53125,2.5,2.5,2.4921875,2.375,2.34375,2.3125,2.25,2.234375,2.21875,2.03125,2.03125,2.0078125,2,2,2,1.96875,1.9375,1.828125,1.78125,1.75,1.75,1.71875,1.6875,1.640625,1.6328125,1.625,1.625,1.625,1.6171875,1.5625,1.5390625,1.53125,1.515625,1.5,1.5,1.5,1.5,1.5,1.4453125,1.37109375,1.29296875,1.25,1.25,1.25,1.25,1.15625,1.125,1.125,1.10546875,1.0625,1.0625,1.03125,1.03125,1,1,1,1,1,1,1,1,1,1,1,1,0.98046875,0.98046875,0.96875,0.90625,0.875,0.875,0.84375,0.8125,0.8125,0.7890625,0.75,0.6875,0.66015625,0.6328125,0.625,0.578125,0.57421875,0.56640625,0.5625,0.5625,0.546875,0.5234375,0.5078125,0.50390625,0.50390625,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.4765625,0.45703125,0.4375,0.4140625,0.3828125,0.37890625,0.375,0.34765625,0.3203125,0.3125,0.3125,0.3125,0.28515625,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.234375,0.21875,0.203125,0.1875,0.1875,0.171875,0.15625,0.15625,0.140625,0.1328125,0.12890625,0.125,0.125,0.125,0.125,0.109375,0.09375,0.0703125,0.06640625,0.0625,0.0625,0.0625,0.0625,0.0625,0.0625,0.03125,0.01953125,0.015625,0.015625,0.015625,0.015625,0.015625,0.015625,0.015625`)},"oxeylyzer":{"chars":539447,"totals":{"bigrams":420441,"skipgrams":[418609,436502,430016],"trigrams":309079},"bigrams":layoutAnalysisCorpusTable([`1111111111222222223346667778888888999999aeleirdnooqailuteenmiesiciunuuapruecttmloacessravtuvilosvedprpse'aosdntmpfalrsm'avlhhnujudgts-tprnmbsnilhned'aarmureeotaoccdeebnbaaffnisumtrcatnti'cbpggf'buigijifvpunnfrdcrrpeubonos'icjrionghrlricsuyuaeejumynicstfiejoleeop-ori-gihflg-nrlpzuu-y-s'muapesugluaadoum-mxxbvbritag-i.crdoa-ox-rralaxyezo-lidlze-rym-xcx-exxcpnor-.dl;norxnulnullss'-.eintihu'z-/lpuu1nms'-'hlt'-bhlpz',-l-bffntxs''-1cgmmyzaagygx'fxyyay'-nxybeu-/05lt''3dwy'-/7hos'-4cghilmn-0hostvyyzz''569addegknoorsz'00abbdeggikmoopsxy''-.1289abcccdffghikkkloppqqqrtvwwxyz----..//0001113568899999999999abbbbbcdeffgggiiiklnnnoooqrsssttvvwyyyyz`,`0123456789012345790860281890123568013569isenteetnuunlaretreesueeenesinraasloaraliuh,oaiveitar'mtomioors.asriadooealut,metiieacxe''e,u-tlsail.ooooniuipmrpvdcas.claiovzo'rgboiig'lbs,rd-gucu'aianeoiavrmodrrup,ufmruu.ppcetfcphatac,y.uinqgxlcdamyx;'b.evbcqhuqfuesg-pscbv.ilful,imqljt-f,vsl-yugfhd;.o.o,.sfj'ty,.uusb-;htsi.sq,dqegidp--tjpoheq.-p.h,bn;rn,t.apo-e,m;hfo-mm-zvycr-dhybcfm.q,q;-czyql.j-y,;z'j,y,bjl;ycfbrg.o--hpaj,slfvdmpu-q.st,a;zs.m;v.qlmoptryotyyhg.,,v'bs,-and1',,.bfy,y,.uf;x'.mohz,-ciuqr.,me;heyekjxhl;n6;xdnjj;gja-,ayghd;gk;,..,km;kzv-;ht/isynz-;,-.zl.ewygz/09;ce02149./e.;.,--;cejlnpqrva,.htv-gkcm-df01k-xbpw'-ks'knwbd/l.;iuxr`],`-1,,-3,1,-3,-8,12,-21,-28,49,-1,1,1,,,,-1,-1,2,,,,-1,1,-2,2,-6,2,-31,31,4,-1,,,1,,-9,9,-2,2,-9475,202,68,593,28,347,152,598,328,110,495,478,858,47,108,53,120,109,270,21,54,197,16,34,10,276,104,99,183,75,88,193,8,111,58,21,10,3,19,8,61,9,54,82,34,15,4,11,32,50,55,40,46,40,66,16,33,65,10,74,73,44,2,16,6,3,7,10,21,4,20,31,7,8,166,61,7,5,21,111,19,4,30,24,14,6,25,23,14,20,7,5,49,19,21,3,60,1,13,4,21,17,23,44,3,17,23,23,8,12,23,3,6,2,3,4,5,14,18,9,1,9,12,9,15,3,5,10,15,12,2,1,4,6,12,49,10,2,2,3,9,28,7,2,2,3,2,,11,,5,,8,6,2,,4,16,25,12,1,5,5,1,,5,5,1,1,10,8,15,2,16,3,1,4,12,7,,26,9,2,8,2,2,6,8,3,14,9,10,4,1,3,2,14,12,2,3,3,2,1,8,1,3,,5,3,3,6,1,8,,2,,8,4,2,4,2,6,1,2,2,2,1,1,1,1,2,1,4,2,4,4,2,1,1,1,1,1,4,4,,9,3,1,10,6,1,3,,3,,3,1,1,,,,1,3,2,8,1,4,1,4,8,1,,1,1,1,,1,2,1,2,,1,3,2,,2,2,7,2,1,4,4,,2,1,1,1,3,1,1,,,1,1,1,2,2,4,,1,,2,,,1,3,,1,1,,1,,3,,1,,,,,1,,1,,1,1,,1,,1,,,,,,,1,1,,1,1,2,,,,,,1,,1,,1,,1,1,,,1,,,,,,,1,,,,1,,,,,,,1,1,,,,,,,,,,1,,,,1,,1,,,,,1,,1,,,,,1,,,1,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`11111122334566777777788888888889aeeauineeotlloaeeiqsermeetrosrtslavpstnstpsdncseatmiaaueetdsreiitlmu'atanierboocptprqsaitceiqrnseastvo,rinumplvitefnusaccdulcuuentv,e'mrrtrhmefcdrercdailgoonvr'fncosv,ns'rcpndlau,n'ongajlsenotuppvmdo,hudarrcgms,inamjbo-lhsas,fgihiuq,ftlub,ityboedolpdpsah,llf'tt'draibbe-v-oianulloluouamnvglit'brmeeronrafvfha,uln'flu'siu,'ndhtep,hcsgm,c,,duorbisovsude,lpg'tsssocjchtyj'fzl-df-cvmy-ni-bhr-dhydqlx;um-nnv'imo;'hd-xuxdxgbr-px-ri;fnx,ijggsxsh;xdijnn;dsxzvv-hz;alyycgr-hjuygvct'n.xm-j'ilpztboar,fgs'1fy'dtv-.lmpvdv-xip1;dxxbxy1;rxxh.ir1j1x;py-1z1t1hvbhnfo,/dho;u1h.bu-1pxpp-z/1xdgt/;bely,f,/z-jlo/1;rzcgu/;mp;gjmoxyyj'-/1;g//11;dfmsz'/lmyzz/acchz'bxz1efgjyyy-1n//amuz,/bbvyz'/ccjpxx.gjyzz/1;ehmqx1;;djlmq-bcgghnttvyy/abfpqrvvx''12bdgipzzz/9;;cfhhuwxyz--11;bbbcmmmqquvxyz,9adeefhjpxyzz''//0199aceffjjkoqyyz,-../01389999;bccfggjjkkmmnopvwxyzz',,,,-........///0000112222233344555556666777899eeeeffghhiijkkkllnopppqrrrssstuuuuuuvwwwwwy`,`01268906130015023456901234567898ttlseeesdseestereneecsnpaieriidniairduirlulnaeanrsesdlsqmnssniluraiincairrflemeaipsaiupaonvi'usp,nctnnettulrenu,cui,rmoumutut,aotqrlxlsmcmdml.nle,bpstm.reiddevsr.rvqlcptv.itortvodmtanrgamogcp,.noctmcirnaforoamvsdlbduale,sbufmanpuouaat.cdnpcbau,jiuolvagxnqv.uuvfilgh-ir-ltoom,fmdybhpgcjuhqoff;rtfah;b.vq.lsmiqj-gbcepfm-qhuoqcpg1cnv,,s,rpvooqhhsvhfyybp/tqyiphj1.x.vctjisecvlcgoida.naggmllyu,euhobdivg--yzb;ojlabftrgmdslo;ndejzbes;pfhm,uzc/zcq.zrj1-b;aldvq1pm;zrsbt-v,t;e.mv/xz-fcpidj-pd-gy-jbvgxgcgzfx1gs.;-,,j.dl1bmqqhicntd'1boql//sgigdggrjmvzedomc/xqgdz.;s1lf'byhq.tmqgccav--yqtp'/phb-ir'lxzjoa'nqmjoobvpbey-u.ly-blpjdep,tu;d;'s'-jp,bua/;foey,jaryqqcbfof-xnv1h/tymhv-c1hs-hd-;yd;pdiq.nvzajc1unryn1zl../cyg''xfmvryz,;hx;h/jqf,d/zyf/fhu,bfgy-;zt-hg,y.ghfjyj/fqfm'p.;.2az109fhoz,-jy.zft,hejk12.h,.l/sjq,1xce'.bd..lougqyz;pv-hns1v9k1bl'/;o,3689/,/1bjors9bh0;ae;yacefmanojm-adijdejpade,is348w-zf/k'kzegi'k02/jkd0kw5kw00256kx0.degww`],`-5,-34,33,4,,-7,7,1,-1,1,,,,,,,,-1,,-1,2,-1,-2,1,,-1,-9,10,-9,9,-1,3,-9102,871,3518,117,64,145,258,122,125,23,13,222,183,94,17,174,42,18,9,67,7,31,10,120,8,36,6,105,84,10,121,51,56,12,51,17,23,1,10,11,56,77,10,11,53,4,58,23,12,30,7,74,14,2,11,12,8,12,20,7,26,11,2,20,36,32,24,9,13,8,,7,26,9,1,1,7,,20,5,6,,5,1,3,12,34,14,1,49,3,8,12,6,17,31,16,16,5,4,3,2,8,10,8,5,26,6,21,10,15,2,5,30,12,32,,4,5,5,6,5,3,3,8,31,4,5,12,4,23,4,3,14,6,8,4,3,7,5,,2,5,7,10,4,1,3,4,18,12,14,2,4,,6,9,20,1,4,17,6,7,,4,,10,15,2,5,1,5,,6,5,3,1,5,3,1,12,1,8,1,2,2,,8,5,14,1,,,2,,,6,2,4,4,5,5,6,1,9,1,3,5,3,,3,1,,9,4,5,1,3,2,11,7,3,7,1,4,2,5,2,3,6,7,5,7,1,,2,3,4,1,2,,6,3,,8,1,,3,1,8,2,1,1,,3,,1,1,1,2,2,6,,,3,4,13,1,3,2,4,2,,6,2,4,4,2,,3,7,2,1,6,2,,6,6,5,1,2,1,2,1,2,4,2,1,,2,1,6,1,1,2,1,,1,1,3,1,,2,1,5,2,6,,3,,1,2,8,1,,,2,1,2,1,3,1,1,2,1,2,2,1,,,1,1,5,,1,2,,2,1,2,2,3,,,3,1,,4,1,1,2,4,1,1,,1,,2,1,,,1,1,3,,1,,,2,,2,,3,1,,1,,3,2,5,3,3,1,1,,1,,1,1,,2,1,2,2,,2,1,1,,3,1,3,1,1,1,,2,1,1,1,,1,2,1,1,1,2,,,2,,,2,,,,1,1,1,1,1,,,,1,1,3,1,,,2,1,1,,1,1,,,,,1,,1,1,,1,,,1,,1,,1,,1,,1,1,,1,,,,,1,1,,1,,1,,1,,1,,,,1,,,,1,,,1,,,1,,2,,1,,1,,,,,2,1,,1,,1,,,1,1,,,1,,1,,1,,,1,,,1,,1,,,1,,,1,,1,,,,,1,,1,,1,,,1,,,,1,,1,,1,,,1,,,1,,,,,,1,,1,,,1,,,,1,,,,,1,,,1,,,,1,,,,1,,,,1,1,,,,,,1,,,,,,,,,1,1,,,,,,,1,,,,,,1,,,,1,,,,,,,,1,,,1,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`11111111112345668999eaetoiseeernateeeutsuattlspaiseversnsednimranintinmiucrorlultnmasstniilnseedstcirua,leruvoapnrducurlpidlaflolotnerultudsri'ci,eoil,s,'edunaulcenonldiuacup,ctiunesa,mqbsm.rsmmjecsctcrvot,phvvpraoeo.ipadqdvai.ldnlp,vlvma'hhlindmb.euprfudsrtoncforciffh'getoldl-pl,--tnglgh.jumcd.hsmus'sgiseogx';ecfjriup'prbbircqdcttgotdnah.-do--fpubzm--s''lqqntamudajoirtsfqronniouy;xjmfx'pcvbgbfq'xg,qt.;f'bmdp.ebivaioqcte-,lsrv'.aoy/fjoxbdhlb.y-hha-np.;pmxmhp..bfgilmsevd1bumt.ghrhryzavb'aju'djeqd'brn-n''1.auvz-rugvcg--i-ccmgvj;sanab-o1-hyep1;gioe/cixylgjvldot-f-moxj;r.q1nhsu-hadjp11;mqlprub/,rxx,hlt-lmn;hlns,mycuc/s,/gobjv/bnafgypyzjoycyz,.btx,/qydfgtdhyfxx,v1cxzf.adt'8cpsuz.cfjqvxycc/bimy,11;fz/1fsydegz'.bgp.1gjm-jpvzz'ny,.;mvvzz-;pxz'1cg-hpvv,-1;fgrxz1;;dhjmxy/1fz,hjjovvv'./;;hqtx'/;;epyz,//abdfghhqyzzz-/11bgghpwxxzz,9ggjmxy',//118befjnqqqvx''//01579efjosux',-/12579;;;;eegghjkklmmnqtxxyy,,..///001233456678999;;bdeeffhjklpqqqqstvwyyyyz''',,,,,,--.../00000022222233333334444455556666677777777888889999;aaabbbbbddefhhhhiiijjkkkkklllllmnnnnnooooopprrrrsttuuuvvwwwwxxyyyzzz`,`01234567890016089136eeaeeeeouieeitrnllnteauaeusosastdtosntsratarltnodaeiatiisrsslisnrlitrltdic'lsrsnndsenpoisautodenmruprptaltvrcssumlumdcncr,teuavnoutpoa,ctc,oirhptvda.ptpmiun'cqmq'claindricvnin.amqpipulc'leele,.,fdlqndplrrmm-oi,ldnifadhemi,fqmlscbvavi,ub.vofdruqvvsmrrd-m.go'ocbieu,.n.saerfcuxmtf,.gphi;,jcteo-gleemyjmlv'tubhcnbof.embd'psjlfprinubiouam.smqesgq-.hvfif'gjqlobqbhxhgtlotqducofjerlc,faurthseai,hgfoyrgxbjvu,-1svh-fnudvgv-uvbtd,u-.qenbdqc-,vapvigp.apco,hjpjxo-ea-ogtco-nxxez,odgs'bqa;r.gg;;jjnvou'zda'j;mgb.ht-vhzmacduz;11m,-ipcnzhl'v/1/e.1rsyll.;j;;q,dbznmozn.ax,x/.ljhqb'utfa1q/1qlp1lsc.x1-/-/ngzyym;oxyyo;hufjvp-ibz/.oag-uc/l;,iffhzpj'mdzbgx'fupcmsptg'nv'y;/h,'y/xrr/yufhhr-jnyzj.b-hixlang1i18phj.;q'br;f/bbxqcvx8cdhq1;m'mfc;dsqc1-xhjbvxypr-byvdsmpyqgxfmsjhty-oyy1fz,g.jvx-yq.ths9-hf-hmxf/q/1;yp.bjgvdm-hzv1e,.,pgu1x/'bq'zcjfq.pw;.7;cz/j-ypqd.u.t3zx'89x;q;rvae,ebdfg02'j'j-o2yz3d7-g'/09yzbdfeobjeud.otd;lps.yj957'1/,p7/bhpv98'l;bgjg1kz,2356w/2,893,2clmt,dlosv'hilnopajsuyclns,.equcelnoqsv'/cdeacnoz06k1kwxz254jjkyz029hz,agrs034kw02469k04kwxkz028wk0903k2y.bot;y1fw-qx`],`-4,1,-1,-1,-1,-10,10,-6,10,-2,2,1,,,,,,-1,1,,-12316,6251,87,284,440,213,20,215,369,262,131,305,109,104,330,142,46,68,118,31,73,47,61,73,44,21,20,21,92,34,46,14,6,17,14,16,11,37,21,20,20,38,26,21,18,48,61,18,10,22,31,10,9,7,,19,,14,11,7,6,1,8,25,,13,9,14,6,7,12,,39,21,15,2,8,4,9,5,,1,10,28,5,10,6,1,1,5,4,51,29,9,69,8,1,6,12,18,2,13,5,7,5,1,14,3,4,12,,2,10,29,8,13,1,13,6,8,6,23,4,12,1,21,6,17,8,,2,3,28,3,10,1,,7,25,5,4,14,2,2,1,5,1,13,15,2,2,6,3,5,1,5,4,2,,11,4,8,5,9,2,3,1,2,6,1,2,7,8,2,8,14,2,22,25,1,4,5,1,6,5,8,1,2,1,6,3,1,5,2,3,1,16,,4,10,1,,8,1,3,1,6,,2,,5,7,1,10,1,2,5,6,1,,7,1,4,3,1,2,4,1,7,,6,,1,2,3,,1,3,3,9,1,,1,,1,,3,3,2,1,5,2,3,2,5,1,1,6,4,1,2,9,,2,4,1,11,15,2,1,5,,1,2,,3,6,,1,,6,2,,2,3,1,1,2,1,3,2,4,2,1,,2,,1,,4,2,6,,1,2,9,,1,,4,2,3,1,4,1,2,2,2,1,1,7,1,,,4,1,1,1,,3,1,1,1,,1,6,3,1,,,1,3,1,1,,2,12,,,1,1,1,1,1,,,1,3,,1,5,1,1,1,,1,,1,,2,,1,1,1,1,1,,1,1,,1,1,1,1,2,3,,1,1,,2,,1,,1,,,1,2,1,,2,4,5,1,1,,,1,,1,,,,,1,2,,1,,1,,2,,1,1,,1,2,,2,1,,,1,,,3,,1,1,,1,1,,,,,1,,1,1,,2,1,,1,1,,1,,1,1,1,1,,1,1,1,1,1,,,,1,,,4,,1,1,,1,1,3,,1,,,1,,,,,1,,,2,1,1,1,1,,,1,,,1,1,,1,1,,1,,1,,1,1,1,1,,,2,,1,,,1,,1,1,,,,2,2,1,,,1,1,,1,1,,1,,,,1,1,,2,,1,,1,,1,1,,1,,,,1,,,,,1,,,,1,1,1,,,,1,,,,1,,,,1,,2,,,1,,,1,,2,1,1,1,,,,1,,,1,,,1,1,,,1,,1,1,,,1,,,1,,,,,1,,,,1,,,,1,,,1,,,1,,1,,,1,1,1,,,,1,,,,,,,1,,,,,,,,1,,1,,,,,1,,,,,,1,,,,,1,,,,1,,,,,1,,,,,1,,,,,,1,,,1,,,,,,,,1,,,,,1,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`222788899eeuineeeaesrteelaecoelnitaasnaasaslnasiuittdumsitprssuseteardrninnrarsururldnoeiiiituulvottoulqhlootnrloleno.docef'uicparcc.amaerpoi'ldsbupttstniienlau,acmgalimmddn,.emm-cn'stluluoteatdr'pipp.qi,tiesmamcnudpoommoe,mcr,.duo,eejvs.tlilrfdnmeplsqqfvvorpqsqrgg,vrv-n.cqph-l'm,.;crvdgcm,suhnu.ftoadnalor-l'dnndt'suvb-eef'uv-fihhscqt's,ggjl-coauqupjl'-lnjtuefvpsibf'lybdrfv'b'ajprbvcscxgonqtbmzhxx.'tbrmqch'shqjdfuirah/aafhpmcdo,daqnii-f,,qibispr--dehpthrxopxyvgsdmujbfcvv'imtv-djboadxnbcvlpb;q.epggdbrxgx'x;lgmzhgbxny;nz;fmoou-bjiyy.boty'-r.d-cy1iojahz-g,1sqelohy-af;vnx1uqcsy.blvdjcovvz1eu-aqt..mvc;''co,,/11g.1fmvy.,mr'rsz'py,./sv,-ahmntznuxybfgr,-/fmy,;fx,-ftzbiuy'hlr,.11hj/bgp../g;gpquxbn.1cht-ppvz',;bmqxx1fo';dgx-p-cdim',-1beghqsvyy-/1bgvzjmpq/ghhx1fyyfjxx/bdlpqx-/ghjx1fhyz,jz/1chpqqvz./;dfglpz'/1;;;bccdfgjvyz,1bjqy'/;;bdehp--/1;bcefjnqrvyz'//1;;ffghjxxyz./19;;;;bfjwxzzzz/0011599dggghhhklmxyyz/122348;eeeeillqqquuxyyyzzz,-//001222334555677778889999deghiiijjjklmmnnqstwwwxyz''',..00000001112222223333344445555566666677777788888999999;abcccddefhiiijjkkkkkkllllmnnoooqrrrrrsssttvvvwwxyz`,`123102902eaeeeiuteneeeroetseelaaasisaunrilnotartaunueoeunaenltusdimusainioitdrotuiaririclorstrntesrlassleitlolludn'snlorapeildtioouiepicvdau'ednme'tcmcdd,m,mp,dimrsevlcanur'ea.ltescadpccmpo'hq,l,roplr-nvnv.qpo.uopmssc,mrmfu,n.aotvps-beiv'.fqvci',dgdh'qdaln.pusfcmdrtu'tovidtnts,n.rn-lv,caccl,hr.,urfqbdffq'qubopqgmhqb.atnyjsmfritfslhpebl.mtsr.l,vggab,i'saghsqqxl.c--iupyac,hcstau-aq-sd.gheibbjgdhuauicv-,bqrbucqivuh,jggzn-j'nm.pmfgog;p-b;tdcpmhujjhfqr.;,vjoxnfmsemoy;'xol.gcgd1fxo'b'.hhqajr'pjpneft1-puvo;mltfri-nbi.,qlytl;supv;z-hh,/dumv-;l-pjpj-frexy.1hem.'ixo/;jdsdymax1ou;iq;nrg1b-nx/-votzyc/uyhq;zvsby-1,velnmjah-q,ddxyh/zngbpgsu1;fvxvj/ztx/c.pbq1h,to1ixngpq/q1a1z1v,q/zbv,scdlxcg.fahoffzzhmzyojf/.';fr.yr;g,'v-yxj'x--fjb;yy/z.g'-8'p./'moximbvhlty/b'x'zbr-cqxlfgnf/x1gqysbjmdp;;bmjp-mcy-y-;jcbrtzf;zzd'o.chpy1z1jz-/f'-y'vh'xpmq/87bx1jcd,z/9v;9y81hj1hqqfx'zg1cjy-qg.vtbdvyj1qr,,.vxvetbjoeiw/1j/gys0z.;jgyxouloe.036k029'/939x/1gbhp1;fjaq;crvajmjmnuaepu.cslors3wyx789/fhe88902xk9ein/yf/;kz1z'5inopvfgh-.elmt,cdnt.eir,ditu-acins'chrst-dilu'chnpujkw3kw0k2/923wbx,-.adr457kk7806k12457k02w0829ybo1wy`],`-1,,,,,,,,,-7822,2647,8,143,127,204,34,86,41,8,210,161,114,328,32,21,210,97,265,50,27,34,157,54,30,171,21,11,108,19,,49,25,61,29,24,13,33,17,9,1,5,38,26,,3,1,46,32,16,8,72,1,33,13,22,3,10,21,22,12,,16,28,21,2,43,22,10,14,3,4,4,7,5,30,3,10,16,11,9,25,1,7,5,10,12,14,22,10,9,11,8,31,,1,7,21,5,19,8,5,10,4,2,12,2,1,3,14,4,19,5,5,9,34,20,16,30,20,11,4,15,17,14,5,6,27,1,20,30,13,1,20,46,1,2,,13,4,,12,14,8,1,11,1,7,11,15,1,5,,5,2,5,18,2,3,2,2,1,3,24,2,4,3,7,2,2,1,8,10,2,,8,2,2,1,2,2,6,8,3,2,6,3,1,1,3,,1,1,4,11,,3,1,,11,1,,2,1,1,6,3,1,1,4,,3,1,2,7,1,10,1,4,1,5,6,2,,6,1,2,2,5,6,8,2,,2,3,1,2,9,6,2,1,7,2,12,1,7,1,1,,3,1,7,5,2,1,5,1,,3,,1,,4,,,2,3,3,,2,1,1,,,3,,2,3,2,4,,1,1,,6,,1,2,6,1,2,3,3,4,1,2,,,1,,3,2,,1,1,,1,2,,,2,1,1,2,,1,5,,1,3,2,2,3,,2,1,,1,1,1,,2,,1,2,1,2,5,,1,,2,2,,1,,,,3,,,1,,2,3,,3,4,,1,,1,2,,,1,,1,1,1,,,,1,1,2,1,,2,,2,,1,,,1,1,2,3,,1,1,1,,1,1,1,1,1,,1,,2,1,1,6,,4,1,2,1,,1,,3,,,1,1,1,1,,1,,2,,3,1,1,1,,1,,,2,1,,,3,1,1,,,4,1,,,1,,1,1,1,,,1,1,3,1,,,1,1,,1,,,1,,,,,1,,,1,,1,,1,1,1,,,1,,1,2,,1,,,1,,1,1,,,2,,1,,1,,1,,,1,1,1,,1,3,2,1,,1,,,,,,1,,1,1,,,1,,,,,1,,,1,,1,,1,1,,,1,1,,1,1,,1,,,2,1,2,,1,,1,,,1,,1,,1,,1,1,,,1,,,,1,,1,1,,,,1,,,1,,,,1,,,,1,1,1,,,,1,,,,,,1,1,,,,,1,1,,,1,,,,1,,,1,,,,,1,,,,,,,,1,,,,1,,,,1,,1,,,,1,,,,1,,,,,1,,,,1,,,,1,,,,,,1,,,,1,,,,1,,,,,,2,,1,,,,,1,,,,,1,,,,,,,,1,,,1,,,,,1,,1,,,,,1,,,,,,,,,,,,,1,,,,,,,1,,,,1,,,,,1,,,,1,,,,1,,,,,,,1,,,,,,1,,,,,1,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":2.5127074163428422,"LSB":.9970257279139578,"FSB":.34853312215694576,"HSB":3.7562846461260797,"SFS":5.371165035199976,"LSS":1.22550891070965,"FSS":.8093703709359681,"HSS":5.109875845639326,"RED":5.078264587755601,"RED-WEAK":.9849884702899989,"RED-SFS":.945588931478399,"RED-NML":3.1113418749904556,"ALT-SFS":3.615594887222638,"2RL-SFB":8.646213521066537,"3RL-SFB":2.5838767313653923,"FLW":66.51970740497534,"HLD":8.942835786786933,"FLD":30.31789275906923,"RLD":25.850254753805913,"POH":6.316629837581748},"iqrs":{"SFB":1.0822022505018507,"LSB":1.0345494392161916,"FSB":.487808246929041,"HSB":1.5138400338864435,"SFS":.7812714750393228,"LSS":1.0387428798314067,"FSS":.5076126628285204,"HSS":1.904921888123635,"RED":3.392941679519876,"RED-WEAK":.4501931799092894,"RED-SFS":.8896965624665942,"RED-NML":2.3062474229952814,"ALT-SFS":.9153520761113576,"2RL-SFB":2.189575920467907,"3RL-SFB":2.7142922590596035,"FLW":4.1794053418444435,"HLD":10.678949687239687,"FLD":14.13194242123145,"RLD":9.126945126945124,"POH":2.865563629755286}}},"words":layoutAnalysisCorpusTable(`de il la et le un les que une qui qu en était dans est ce des avait pas se ne elle on vous je lui du sur sa pour son au cette tout plus comme dit avec par homme mais nous ses là bien deux monsieur cela même ces évêque où si être ai aux me sans fait madeleine jean valjean fantine eût javert cet peu faire été puis moi chose maire dire rien quand quelque sont tous porte ou ils toute chapitre enfant sous peut autre moment mon dieu après encore étaient temps trois bon fut femme fit madame tête ans avoir yeux petit point soeur jour toutes suis devant fois toujours vers près faisait vie quelques leur ma voix chambre heure voilà disait dont faut nuit coup âme ville chez hommes jamais presque avez donc grand ici main quatre reprit elles heures mère depuis ni nom personne sorte voir digne francs monseigneur très pays vu ainsi magloire répondit venait quoi mer lit petite air avaient cependant choses ont assez autres rue argent avant va votre bonne cinq fille grande mot bas pouvait avons moins entre eu monde pauvre semblait gens maison mal cheval terre alors aussi cosette paris première tholomyès ah dix enfants reste montreuil vieux beaucoup père six table êtes matin sais thénardier tu eut fût oui visage voyait avocat bras vingt autour bagne côté non soit vieille vit mit peine quelqu prit vrai allait aller ceci général jusqu pendant quel regarda trop ça ceux derrière esprit jours mes serait femmes frère place seul appelle ciel haut maintenant pu conscience fond mort ombre soir mieux bruit champmathieu cheveux mois oeil petits premier sept tant cent pourquoi saint instant sait écria comment contre favourite fort lumière mille police président quelle salle curé joie paroles petites bienvenu doute mains regard chaque eh jardin livres auberge bout celui coeur froid leurs leva parce parlait pensée pourtant regardait seulement travail voyez debout faite passé pauvres rire abord arras effet enfin fallait filles oh parler savait silence société neuf pied alla demi déjà fenêtre feu forçat livre loin longtemps mademoiselle myriel ouvrit quarante veut voici état arrivé ayant chercher faites font milieu prêtre venu ailleurs cents dis face foule huit juste médecin nature papier pourrait quinze sentait simplice accusé affaire année appelait car etc laquelle maître paraissait pris resta seule suite vais avais bois conventionnel cour dehors demanda entendit entra grands humaine notre passait peuple vol allez demain dents dessus devoir droit eau fin gros louis mauvaise nos or passer pièce soleil arrêta aurait besoin blachevelle blanc cheminée donner dos eux faute fer idées lettre pieds quelquefois sommes tenait tourna travers volé baptistine basse belle bâton chemin doit espèce force gervais idée jeune loi misère mur pain pleine poste prison sera sortir te vieillard çà étais étant ajouta aucun bourgeois façon justice lequel lieu lieues malade mouvement possible revint route tour vos amour années aucune bête cause cria devait garde garçon liberté manger moments occasion ouverte parti plein raison sortit souvent tard étrange aujourd autorité beau bouche brevet celle champ doux fini hui malheureux nouveau part propre roi tort triste vint voulez ancien bonnes cas colère continua dernier destinée devenir entendu figure front mis parole partout terrible toi ténèbres venir vent vient vite voit époque coin famille haine hiver jeunes journée mettre pitié prendre rêverie ait charité cinquante crois donnait entrer huissier hôpital lire malheur mots pardon passa passant pierre question regarde savez sens sentit sourire voyageur arriva assis brusquement calme clarté compte coucher donné douze faim faudrait grave honnête inspecteur instinct laisser ordre passe propos présence présent remit service soi sombre sommeil voulait âge âmes école écrire accent appeler attention auparavant bons conseil dahlia dedans demander dites entendre frais histoire lorsqu misérable nommé pensées prenait profonde put quant riait sac semble somme tilbury arbres autant belles bonheur bonté chevaux condamné dernière genoux genre heureuse hôte lendemain montfermeil mystérieux napoléon perdu pouvoir regarder religieuse retourna scaufflaire sévère tombe toulon trente trouva vertu veux vivre actions allé ange aura cesse champs chaîne corps crime croix devenu devint donne droite empereur fauchelevent france grosse grâce haute heureux hélas ii impossible messieurs minutes montagne noir oratoire parle parut portière posa profondément quart respect roues sainte toile tomber tranquille voulu vérité action allons argenterie as assises attitude audience bientôt bonhomme cabriolet certain chapeau charrette charron connu demande ensemble gauche humain instants jaune lentement long oreille partie peur poitrine pommes portait probablement riche robe savoir servante signe simple vieilles voiture vraiment zéphine évidemment aime certains chaise chien ci commencement croyait entendait escalier fais faverolles fera fermée fièvre habitude jésus mari minute nomme nouvelle ordinaire palais parlant personnes prend procès providence rentra ressemblait roue révolution selon sortait sérieux tenez tiens tira trouvait trouvé témoins uns abbé appelé arrêter aventure blancs bombarda cathédrale chacun cochepaille combien couverts diable disant disons douce dès entrait expression faisant fils flambeaux fleurs galérien groupe hasard horizon iii iv laissait laisse lampe lettres lever malades marche mauvais mêmes poche questions revenir rouge soeurs surprise sûr taille tel vis vivement volontiers étoiles étranger ami amis an arrêté bonnet branche cabaret certaine chambres chenildieu clef croire dessous disparu désormais détails empêcher faisaient familles fatigue faux galères gendarmes horreur hors infini intelligence interrompit lait lèvres marcher marché obscurité ouvert paradis paraît parmi paysans plusieurs premiers public pâle rendre saisit seuil sort sénateur troisième trouve vaguement venue village visite vive voleur écoutait écurie église évident abîme aimé allant but campagne carriole chandelle chute confiance cri devient diocèse dois double doucement effort endroit entré es fameuil fixement hideux honneur jeta jeunesse listolier logis longue mesure midi noire pareil parfois passeport philosophie plutôt pont portes prière probable profondeurs préfet quitté rayon regardant retour rues rêve salon situation soldats sortes souffle surtout trouver têtes vi viens vivait vois vont vue écrit écrivit évêché absolument affaires aimait angle arbre arriver arrivée atelier auquel aurais avenir charmant commençait cou coups créature curiosité devoirs dressa entrée environ erreur excès existe fatigué fleur foi forme formidable fortune grandes habituellement infirmerie intérieur jolie juge jury`,`-4472,1280,152,91,401,736,279,183,36,36,68,16,19,41,4,68,114,18,51,20,16,41,13,6,13,49,7,74,5,15,9,9,46,42,6,5,57,10,44,19,23,10,19,13,3,2,7,1,,1,6,3,12,25,3,7,,5,3,16,4,13,6,12,2,4,,1,,3,1,2,4,3,1,1,4,,1,2,2,1,,3,,2,2,1,1,,1,1,2,5,4,1,2,1,2,4,,,1,,,1,,1,2,,1,2,1,2,,1,1,,1,2,3,,1,1,,1,1,1,,1,,1,2,,,1,1,,,,,,,1,,,1,,1,,,,2,,,,1,,1,1,2,1,1,1,1,,1,,,,,1,,,1,,,,1,,,,,1,,1,,1,,,,,1,,,1,,1,,,,,,1,,,,1,,1,,,,,1,,,,1,,,,,1,,,1,,,,,,,1,,,1,,1,,,,,,,,,,1,,,,,,1,,,,1,,,,,1,,,,,1,1,,,,,,,,,1,,,1,,,1,,,,,,,,,,1,,,,1,,,,1,,,,1,,,,,,,,,,,,,,,1,,,,,1,,,,,,,,,,,1,,1,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
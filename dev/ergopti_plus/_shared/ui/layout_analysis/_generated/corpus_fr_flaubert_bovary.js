function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`fr_flaubert_bovary`]={"chars":layoutAnalysisCorpusTable([`0123456789 eastinrluodcmp,vé’.bqfhgàxj-èy!E;—êLCIMzA?:çBâPRîDSOôùHûQJTVNœU«»FÀY_G()ïXÉkëÇÈü°Ê*WwÎ`],`-1,-18,10,1,3,-2,1,1,-1,-2,-101543,25264,31257,2034,4073,569,3239,773,618,781,5648,8090,4406,140,861,1408,3938,185,808,1218,719,60,55,20,679,1984,667,325,49,38,26,104,2,107,121,93,204,41,56,135,80,113,33,50,10,37,23,4,65,13,7,14,2,9,3,20,32,4,3,7,10,55,18,15,10,7,26,,5,15,2,8,,19,6,4,11,7,2,1,1,1,,1,,1,1`),"bigrams":layoutAnalysisCorpusTable([`111111122233445555666788888999est e, lae idrno o a nulaqsiter laemiini ce uer tnsaeupusmou t .culi  cinstrsupvvàeodo tr  a’al hmlstprphdrae’vdséspnlnguma;l —ud cvfrbmas tsd aaub!xirudcn’eréèma ntébffnt.noaenr’ueobmétIt  bot’feiéc dêgégprrici bidEha’nejirpjécuy ufilrvnregegiiMinecfspprLoems Es êènnyls ruClmfrouhecf?zs mnEoB ypoé xcjoùRelo’ô-g g ouQsçaur épdlMicjéé-aranhrit- el auCgLhi- Cst’ uârûHpéîa éé:éntglt-dlmajpuAçeLhuvOeiEPr btAiézeuîUinféœit-CJirLrlrcaocg-é-sumScP’opé!xxSnDVygàâAPTuxÀbx NvxctçèsTbnèCopra eHY J.Lcs’-y raâêMh OnxOxyDdzB’D Etàêepèeht adhiéVâ.Bm’u Ic DJSllpèzaueoFhhr»-aêbfhllSfry dsuè’Lcnz ?fyz )!DaqvèûELrabcegjtyéPVcglno’Nxéê-AailnuœOelnnéûAAGPdssux--BNlorAnuyîRdiréAgxèFmryyy’-CVt’BDSXbfnsàèé)-EFNPRblsïô -Llvx  ATabegmpruxzÉî-AADGehmtuuz«àé(AGMTVbceot««»ù-.bffhmmsyè’--IRdhnpçééô -AHIJT_efnnop»ââô-DMPTTdoosuvx«««é ----?ACEHNPRRRSTbcdmoorttxxyz’  (-ACDHHIIIMORSSY_cdfghllmnopsssyÇàèîïô’ (---EGGI_abcfggklllmmnnnooopruyz«âûü (--.3BEEEIPP_aabbcdddehiiklllmostxz««»ÈÉÊâéô  ((()--AABCEFIIMMOOPRSTVWY__abbcdeeffgghkkoprsssuvxxyyyz««««°Éàçèêëùû  !!!(((((()*,-----.249ACCDEEEFFGIIIIJLMMMNNNNOORSTUUUX_____abdddffhijlmmmmnnnnnoppqqrttuvxyyyzz««««««««««ÈÉâââéêëëïïïïïïô—      (((((((()*---..01122334556677799AAAAAAAAAABBBBBDDDDEEEEEEFFFFGGGHHIIIIIIILLLLLLLMMMMNNNOOOOOOOPPRRRRRSSSSTTTTTTUUUUUVVVVVXXYYY________________aabbdddefffggghiijjkllmmmnoooooppprrstuuvwwxxyyyz«««««««««««««»»ÇÉÉÉÉÎàçèééëëïïïôùùûœœœœ————’’`,`245678903915693678569413579239   ds leinsteetupncne ra ueser alrteleenmouti,aqasaulean,aisrrf ht rvbe doiis oae mramàoonusav’iamui,esre’tl.eoittulciaexot oj ’oéaiaéoim’ot.ugpcvl  odléinécr rpgEiseaiooé.,lbvg,iaasrbcul.Chit-ueigsrLrtaprimcc vMem lodo’zoèuperup Icfdsnrulpn;ua,aqfxlréhu.ec!êqBmpAmsvéaé;ygdhqéuèymiftl  c u.tdoPeéùlR,cup o-àvhtiiOlDb,u!a,bySdss,.x’a,geyêfç!vbhmHgtJîfeoaéftT’-;yQgtbto ot.Vmn vq:éèêc,pèq’tjlodéuoén?énuqNu!hpf-:énn.!é.u!ôvoe-p’;.çô-fétdbl?.’osaàgèa.p.a;eos ,luooyi éaêouc,èuv:usêcaqâ!jFûio—’,hœmEê,Ufçcloâ«hhtueéiîeeA’(h’-voêtb ?Àhèr?jim»i ê-GIèYuuemy,n,:!çûéèy- b;câsôgâiû?tâ.èqgHi.?oç. o!_,»a! êmrsoûoê?hsàâ.!ea!èhjîY’;qnjrzz;èèiù)brz;lnvulmyû;-pàaecïâpl?rce-;:âi,!drtôlmpœnrIyârouIj,:f!lu u aariy?hsl1ou!èéXœsaïtqêyûhzh.tmfdtèr»ênchâaA.icmaieeîqjêmEJ.,s?bâêlsâœgbÉDaVE;œ-.à:?mÉhRuEai,ycmœ y,gipRéeihr!,j)ëî?CMÀhÇGMPq»cuxaiATaécI yy,xz_)z:q;?I2îeVbiEeéXnÈErut’v dûîmtdû.kéç_»â!a;qlvvOkoACyMeitSüè;..âi:fvûœxyâhoè;zên;On mziJS_ uUduSâè.?x,œ:?gâân:uezêôî.bîouDL;MctpznWÊajm;BNUgélromr I pROIRra Flk.ûâj_e!:-;mal!!îlnv:ôuy:dèéPRVg g?ûfps?c.ô!)_lnqstu.*_FHIrÉ;,. fIœjNRailê,.NeéEBM’ATuéIcIT  RXV;AELPec):d-è,»éî!?_ô)_°ôû--:,û)_l)â»-câièBNQSTcdlmuRlbqs»q,.cdfnoqdq34789w1EHMbpvà:,LTé!) ,e °,. ,. ; ).!, -DLMNSTVyAELORAOUrALOSTXELeuUoéEôCDOcgs°AITyÉàâAPuè CIDNRUVvyEy ,RYhESpy.AHyÉ’ABLSr.AEué-.aes!CGIJMQTVYadefrtaédvvwô*;?œgyî;)âiôo-k)-:p:?_aë?îôjœk»çîœhi_è)z»ôFHI_afijnpqsà?PàERprl)âp-ç;lbers.;,dlntALTUÊÎ`],`-2,-1,,,2,-3,3,,-2,2,,,,,,,-1,1,,,-1,1,,,-1,1,,,-1,1,-22220,6997,1383,1397,759,210,76,23,685,805,961,185,310,147,62,244,210,860,132,343,53,302,292,16,152,191,289,158,48,90,1,241,18,187,2,229,3,42,220,87,49,105,50,8,29,4,173,5,19,29,38,69,24,13,17,42,48,13,11,17,1,57,65,25,73,77,19,49,41,33,56,25,3,13,5,13,28,1,14,4,5,58,47,12,27,28,72,44,56,16,56,3,33,72,2,13,11,6,2,35,6,2,7,78,20,33,3,12,4,18,19,12,28,19,77,58,1,20,13,35,,38,7,29,31,2,1,66,2,40,4,5,2,8,7,21,1,12,2,4,3,3,19,4,6,29,5,4,,18,3,17,17,27,5,3,3,8,5,10,7,2,31,,,,15,8,9,,19,1,7,2,1,3,6,2,1,11,7,,9,23,2,6,5,20,5,1,15,2,1,1,7,6,7,3,12,5,6,6,2,5,4,6,10,2,5,10,10,1,3,3,4,2,5,6,,6,2,5,11,2,4,2,4,3,6,3,4,1,2,10,4,6,1,1,20,1,3,3,5,6,7,7,,,1,4,,,12,1,3,19,,1,6,,5,,5,6,,3,1,,4,3,5,1,3,1,1,3,1,1,4,4,8,2,4,5,6,1,,4,12,3,5,1,1,2,1,3,3,4,,4,2,3,1,,,2,1,4,1,,2,1,,1,1,6,1,,1,1,,1,1,3,1,1,6,1,,1,,1,,1,,3,,1,1,,1,1,1,5,1,7,1,,1,,3,1,,2,,1,1,1,,4,1,,1,,,1,4,1,,2,6,1,1,1,3,1,,3,,3,,,2,,,2,3,1,,,2,,1,1,1,2,,1,,1,1,3,,1,4,,1,,,2,2,,4,1,,,1,3,,1,,1,,,,,1,,1,,1,1,,1,,5,1,1,,,2,4,,1,,1,,1,1,,1,2,,1,,,1,,,1,,,,1,,3,,1,1,,,1,1,,1,1,1,,,,1,,,,1,2,,1,,1,,1,,,,,1,,1,,1,,,1,,1,,,1,2,,1,1,,,1,,1,1,,,,,1,,,1,1,,1,,,,,,1,,1,,,,1,1,,,1,,,,,,,,1,1,,1,,1,,1,,,1,,,1,,,,,1,,,,1,,,,,,1,,,,1,,,,,1,,1,,,,,,,1,,,1,,,,,,,,,1,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,1,,,,,1,,,,1,,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`1111111114455566888e ail deln  ellse ea er e soqnteu  od inte si,eastt etu  u ae tmi mud rpu euqmoost vt ircoeqtssc   ,a rups, éca  sc  s mlseerp,eesioaèoeiteeu nlcu os seeearuso ott,cr  en aostin  ,odeiret  rra, at’nlvlna,evaaatnpsàtaliIah seiuseensvaaEi tvesefb e rt us,tdi’sanontl’a’ ainat.nunrb eeadst di tjnmvslpduqru ataiii sslpeoiiarama;il ev,opt’ n id. da eiadpe.enpmsnn mstsarcruEelneslnêe’.er tsu pbtuénepu atuatmgr elti rs’Car aeesaslurumnonustmgl brcapchru  fn ,sstouimnooéiei jl , eeis is’ro,dèilsiicddrruei’,eMnrlvas ael nstà ciuhlnnrbs adensfu elêoofbeilnopanarcoà ,s.aiê onnruua -cdmtnv rulr orrxgpshlne mors   enorv  p u’eestm  satlruuinpooppuhu ,eptdéhlltuEgnoaes’aBlmn,-degrtéettm oi n  hirué Màiab  gir lou.aae ertfirtLegrvlnrér’ iv cenrreiuasé  aritagsustaimrséae’ .hcefijnchelpHntaeghnsv;eeiué’etufflenv npru,rirstcefmréaaloaruaeirrty eflmnoprrtyalpru hilmnnpt.ailmpruéhnrs’ abcdhiity—hrrtenorau aben cimnpalrtadxéLabdié dr Llmou— ilorsLbmrtà celmostéaaaceeeesbcmruucmt  dllor  aanrv  OPistu Rilpst ,adflnnss bdflmoraiiiné ciltbdeefopumooughi -aeinvpr aabbr dimnorruéûbruàé—Accilo bdeelmpt,.ammpqéiiouuu’ .cefintCdfilmsvciilnorrté’ acops——  aloufmnnottv..ablpu  Raaccfguç -addhmorsuu ceiorruyç’AIJcdhiprrstaosv adiirrsé ;belnraafmor’efsuuveins ;;bcné ,cijnnp!annoor fnuuéîacelmnnnoptxà acejoorœ  !deffnuv Mefijrru !-deginrtéaaachilrtu-Qacgilnnuu adhmnoosu— cnnoprtv’  abciiillmnnpuuuéacenorssué-bdgiilnprstuudeeijnnrrstux  Qcceefggillnnpttuuviprsàaagilnopuv.acdeeiiméé.;Ceeilortué’ acdeefmrtuz’ aeennnrtééCacnpsé  PPehimnnoprrru’’ dhllnrâ—’ ehnnnoorstv’CYaeeefiilmmntvé  bdddhpruéô’’  Lacdehinoprrsstuô  -Uddeiotuuuuxé..Ebefghoorrsstvàô   .cgimnnsuxxz ceelloopruy   -Ebijlmprrsvî—-Odeiimnorsstçù’  Tacdefrsê— !cefghnootttttvv’   .aadeoprrrstyàééé eeegnprrsux’  .fhilmtuuâèéééé—acccdfilmmorssuààé?ccddeegilnoorrsstuuuvx  aacciilnoppsvâé .Oaabcdddffhoprruàé ,ceelnorrssuuéù’  UVcddeggiilnooprrssuuvxy   aaaacdeeinrrrrsttuuyç ACDacefgnnprrssttuvé—’’  BBccccdgiiiimnnnoopqrsstxé’,Eaabccgghillnnorrré  -DJadeloprttuxyàèèéé!;Laaeegggginrstuuâî!!Maaacdfhiiiimnoprtuuuuxzâ’  JTaaabdegiillmmmnnoorrtuxàé !.;Faaaaccddellnprrrrstttzàçééù—  ASabeeefhimmmoosttuuuux—’’’  !!Naccddeeefhhilopprrsstuvvzê   Baaehiillnnnptuvèééê— aaaddeeffgggilllmnooopprsttuuàéé’!:aacceehhiiillllmnrrsuuuvéé—  ,LSaaadefgillooppprtttuv’  !,?Daeeeeffggiijmnnprrrssssxxxé   !-ESSaaddefgmooorrsuuuuvyêù’’ !!!aacefhiimnnoooprrrstvyyzzèééî’’    !!;Daabcdddeghiiilllmmooooprrsttuuuuuyzèéé   ,.Taceeijmmmnnnpprrsstuuuvxxâçéééé’    CHQacddeeefhhiiijjlllmnoorsstyyyààè’ ,;CQSaaaaaaabccdddeeeeeiillmmmnnprrrrrssstuvyààé’ CDaaabccgilllmnnoprrrrrsstuuuvxxyzàèééœ’   .DEMaaabbbccddeefgggggiilllmmnnoooprrrrrrrrssuuvxééî’ !!)-;CNTaaabdddeeffggijjllmnnnoprrrsstuuuuuvyyyzé’’    ,--.AHaaaaacceeeeehiiiilllmmmmnnnnoprrrssssuuuvxyéééé      !-;;?COaaaaaccdddegiiiiilnnnnnooorrrtttuuxxxéî  !;?AELaaaaaccccddddeeefghhhiillllnnnnoooopprrruuuuuuvxxyéô’’    ,;Laaabcdddfggggghhiiiijlllmnnnnnooooopprrrrrrssttuuuvyèèééé’’’  -aaabccccddegiilmmnnnnoopprrrrrrrrssttttuuvvvvvééééê’    !:;ASaaaaaabcccdddeeghhiiiiiimnnnnoooooooprssstuuuuuuuvé’ !!.GLQVVabcddddeefhhiiiiiilllmnnnnnnnnopprssstttuuxxxyâèééé  !---..CEFMbbbcccdeeeffffghhiiiiiijllllnnnnnoooooprrsssstttttuuxzçéêêû—’’       !!,-::;?BHIVaccdeeeeegghiiilmmmoooprrrsssssstttuuxxzÀàéù’    !!--:ALLMaaaaaaaaabbcccddeeeeeeeeffgghhhiiiiiiijjlllllmmmnnnoooppprrrrrrrsttuuuuuuvvxxxzààéééééêû—     !??DVabcccccddeeefgillllmmnnnoooooooppppppprrrrrsssssstttuuuuuuxxyyzàâçèéééîœ’’       !---?BJMPPSVVaaaaaaaaabbbbcccccdeeeeeefhhiiiiillllllllmmnnnnooooppprrrrrrssstttttttuuuuuuxyyyz»àééééô’       ,.????AADPRaaaaaabcdddddeeeeeffgggghhiiiiiiiijjllllllmmmmnnnnoprrrrrrrssssstttuuuuvxxxxyyyzÀÉàâèéééééééîîù’’       !!,?AALNNNaaaaaabbbbbbccccccdeeeffgghhhhiiiiiiijllllllmmmnnnnnnnopppppprsssttttuuuuuvxxyzâççééô—          -.ACDJPPRS_aaaaaaabbbbbbccccccccdddddeeeffffgggghhhiiiiiiiijjjllllmmnnnnnnoooooooopppppppprrrrrrrrrrrrrssssssttuuuuuuuuuvyyyÀààààâèééêêôù——’            (-..;;??AABCDGHLLLNNNPPTVVaaaaaaabbbbbcccccdddddeeffffffffggggggggghhhhiiiiiijllllllmmnnnnnnnnooooppppppprrsssssstttuuuuuuuuuvvvyz«»ÀÀààâèééééééêïùûû’        !----?AAEFJLLNPPSSTaaaabbbcccccccddddeeeeeeffffffgghiiiiillllllmmmmmmmmmmmnnnnnoooooooooopppprrrrrrrrrrrrrrsssssssttttuuuuuuuuuuxxxxxyyzzzz«Ààâèéééééêêôûûœ—’’’              !!,,,-....;;??????AABCCHJLLRRSTTVXYaaaaaaaaaaabbbbccddddddddeeeeeeeeeeeeeefffghhhhhhhiiiiiiiijllllllllmmmnnnnnnnnnnnnnooooppppppprrrrrrrrrrrssssssssssttttttttuuuuuuuuuvvvvvvvxxyyyyzzÀàààçèéééééêîïôû’’’                !!,----...:::;;;ABBCCCDILLLLLMNNPPRRSSTTVaaaaaaaaaaaaaabbbbbbbbcccccccdddddddddeeeeeeeeeeeeeeeeeeffffgggghhhhhhhhiiiiiiiijjllllllmmmmmmnnnnnnnnnnoooooooooooopppppppppqqqrrrrrrrrrrrrsssssssttttttttttuuuuuuuuuuuuuuuuvvvxxxxxyyyzzzzÀçééééééééééêêêôùùùûûû—                     ((,,-----------....:::::??AAABCCDDDDEEEFGHILLMMNOPPRRTTVaaaaaaaaaaabbbbbbbbbbbbcccccccccccccdddddddddeeeeeeeeeeeeeeeeeeeeeeefffffggghhhhiiiiiiiiiiiiiijjjllllllllllllllmmmmmmnnnnnnnnnnnnnooooooooppppppppppqqrrrrrrrrrrsssssssssssssssstttttttttuuuuuuuuuuuuuuuuuuuuuvvvvxxxxxxxxyyyyyzz««««««»»ÀÇÈàââçèééééêïôùùû———’’’’                                         !(()),,,-------------------......2:::;;;;????????AAAAABBCCDDDDEEEEFGGHIJLLMMNOPPPRRRSSSSSSSSSSSVVVVWX_aaaaaaaaaaaaabbbbbbbbbbbbbbbbcccccccccccccccdddddddeeeeeeeeeeeeeeeeeeeffffffffgggggggggggggggghhhhhhhhhhhiiiiiiiiiiiiiiiiiijkkllllllllllllllllllmmmmmmmmnnnnnnnnnnnnnnnnnnnooooooooooooooooooopppppppppprrrrrrrrrrrrrrrrrrrrrrrrrssssssssttttttttttttttttttttuuuuuuuuuuuuuuuuuvvvvvxxxxxxyyyyyyyyyzzzzzzz««««««»»»ÉÊàààààââââçççèèèééééééééééééééêêëïôôùùûûûû—————’’’’’’’’’’’’’                                                    !!!!((((((())),,----------------------.....23::::::;;;?????AAAAAAABBBBBBBCCCCCCCCDDDDDDDDDEEEEEEEEEEEFGGGGGGGGHHIIIIIIIIJLLLLMMMMMMMMMMMNNNOOOOOPPPPPRRRRRRRRRRRRSSSSSSSSSTUVXX_______aaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbcccccccccccccccccdddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffgggggggggggggggggghhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiijjjjjjkllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooopppppppppppppppqqqqqqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssssstttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyzzzzzzzz«««««««»»»ÀÀÈÉÉÉàààââââââââçéééééééééééêêëîîîïïïïïôôùùùùùûûüœ————————’’’’’’’’’                                                                                                                               !!!!!!!!!!!!!!(((((((((((((((((((()))))))))***,,,,,,,,---------------------------.........0111111112223333334556666777889999999:::::::;;;???????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFFFFFGGGGGGGGGGGGGHHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIJJJJLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOPPPPPPPPPPPPPRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTTUUUUUUUUUVVVVVVVVVVVVVXXYYYYYY____________________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbcccccccccccccccccccccccccccccccccddddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffffffggggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjkkkkkkkklllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooooooooopppppppppppppppppppppppppqqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvvvvvwwxxxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzzzz«««««««««««««««««««««««««««««««««««««««««««««««°°°»»»»»»»»»»»»»ÀÀÀÀÀÀÇÉÉÉÉÉÉÉÊÎààààààààààâââââçççççèèèèèèèééééééééééééééééééééééééééééééééééééêêêêëëëîîîîîïïïïïïôôôôôôôùùùùùùùùùùûûûûûûûûüüüœœœœœ————————————’’’’’’’’’’’’’’’’’’’’’’’’’’’’`,`4455568886936899135sditelenltql,ea, s nc eetp uue lreàneues  s l niea,l ripsndnuroesmesateaeirnumuuo aaecl hmsu   osda ivato  ctovppahspeeaaunmsa   aonnrnsr   xltuormr fs.  u rsibu   eeddu d n es,tn iu r, tcéea  dueut’eeas tosivitla  runliav. nioar  etrleveo  salfnt  nee r’se ndnc eigénle ur  tnoobns i ssinIao ae loovui’r   nstf saecièt trmp qot;a ureejdgs’.farbv,rret ntretdtlo eq oeltm  diis mme  iE esbri.ledrlemmis iêairlqétae ahitmn r;be’’eaotnor’ arijoso eier cii r t’ uieatmr lz oeeM amrn es aen es e’gtaaetè  sa taeéer ih u’l t  oe ve nsar Cler  orrrotmuolut groretors g   cltBi ccivdfihoi-aaEex mmrr ,eroa s!een   Lpi ù ifora o meubbvt, igcrrelmveu a,R noo’eee’a tncyumuaro,o  ee ue-sl ibyu c aj!d e,b. rcrMjetcc l .rrmév iretseneioeiéreépsicers.drvlpepQmca ore iirvnai pmgap olrenu’ea  ao’aineoçii  umdcyp;aeiasfih lis ot stenuadrlmonre steaaiae oepdcoeme lahetcecea ihê bv’pi roeéioiCcarée nue ednosvurqlmdac Hu pes iêer, eélioxctsoha ums aniun!eeine j’roidiacbnthclsutooedfj iaaée plqaipu oaalnud  mLoc pett g’fagqoégaralenap gl.sfir’ l fzauaepisoea ymunntie tmuaruAimoosoy’ttier t hai uuCeéru bpu  uiépulcvrsston lpote ’ilnièarelmaouimi emmtiaa  Lrmitbibdui éa  nalétOaofî arn’aetiooapu;s tdhrbiae aoalleôiaraéésô-ntea ’ateucta rfécalrlatéave’gpeavtiJ  aa sc a eavo tfgluiCaur’st enàaisvri-  obutait uEm.é?aeiioAaxf ’dsea cr ln  ! psy asoeé vucrr  demrEiéeailuus euasrpaaràVg e’artuàoo’aeerruau!ysiépcdeérefeseupi ae.t e;tova e Pêuerltfers legaasc’emore,nrunletèxe uaa-rglice  ’  t tsolting,’sxiebat-ésr n oêahdto. niedNoaoxe msuderstsaeTéiai’il aTûo cnbstpéeaeoînnuieneeic o Ppe eéeétdctehSghrœ’la!éq ev.p itScênuuv-lraiip g .toieoiiplo?e-e tUgn,cltiaiil   Decseèiuitr,Pp—mnoaaapâ vein lhixcgutméaièa aJOosuenfait M lxfaafcfaeiiiaeEAsv syelneddtou  cpvLnrsata yur éCh éusaaé ctv.lpt taauéuféioréamr  g ateolpae ensaêaaé  ii.EOluciccitirttacra ujnlo iéruori dy mL h:niates-pae  hBbnot îmitré. nsi oc’  e eDirdgnre’prss aoçi e.eauÀue’rirflgueiéiiehle  oêdteoaiioon dsspotultou!aii pa nmsratelâno’cdtbeimDeti’gerènaortri  ntds  ’fvoxinnutscéeipmn  olnteeau.eelo blçs bdt etéaluu nuusur mtéaaéfgbûinip  ns   édglçeruè stç, emueaeu  o a  BSlorsbdzlioeo’prc  amnrt ahéDV  oslséénrse oaéletgrcui aa,cYdnisuuirè ugghp.picnvl sctuauaffû iésiiu’alrrhuoearpr mpa   gcuptaéeréeiooêi éi-eqa b fv eo;buéteeraorsipêu:ehgeeJa  .es lpzauaunsooforamr:pué   fFLo chaanyei-aouclngéuccrri v ahg   culurégsédéditsdiit?u   omlptHaSavé   ultic é’sirgpramàpébcmtuttt i lnvéo-s lHpé  udc agubpéet’hoaapé’rsti ctafgjnobbhiaiu ié’-lsléô atau yéacyî cc  et -ghc  eui bcpsstlrs i’  duubdaieuégsr imop é’ilés  qegoehmrâeééb;tumcqné eopyaèarèéê;pa  crsioEtâ asacfreoriieudsaaeeoébmago peégrvueeipuèéû-orsépfptob  ,j aoodltê io!tiieèeà’hioesépa?suiûu!bcxéé eé!;Yiossç bà ui ilyçah ccvçè.?fnel’bimmainzcifsu-eiépséée  elvNPVflé t   eù!clsî caim-uaaenpe.cstuclpcde aamt   gcLO   vhilopru  èé.eii hurieééalbttèacfhgrrueiacs;ddptxu aéâtehotvé  ’rsvoieruoostuuaocnnzo u’eaiuv’iinnuil-bciitei tisti dv dveioDNv ble !?u irt;piet ccicmaa .aaisuçaehit’ saeioé!mnnnohoté»  ie cilrsa  o  e f,iuaddtvèb iirdglppsuué eetbflnrtxoséB  .uouiolah  au léaiglnopx e’è aaaeegti ééeiuaaâip ei tlbbfAS cdu »rnrojuuiot )gç,iiuaei ddmsxeàââégtuéébffnss fefpu-ouuéttc uglvt Ao BCGPPR   l    oiIay.éa -crvééelltuapunrïu bu--aptueuécy    -v œFNlo  no pa’a dgijlntzaoiuééécmnnqruxisoêaiâ !brsséa’ aaeeaié?cjlpsptû :deiiê!ué ?egpyoèapp    aabgtl AFipp   èiuyerstè edrzsioaeuàoéasécgirtuu ahiuuégisuôcopuyéeiibghsvâ!ces !tas esmuoâ AALRTr blm a’aelaIi bfimprturséîiioqéi cflnroiy-goxè  !attééeideoèfpêùotuacegné  é hmouâécccim’aprs     lrla(AAGGTh .    droeo  hppvéa ios’ dnnxréaaitoomnprrstèo’ eoptéaopéailsdo -ccdfp  .sœ!iofmrviaacé  .- t lb acnpsunt,AoADXfçéœ    hn’eeo  cgpsaeiuéé chhièi-ftluaaiéêœ -dfvxéeeisuèéeyé!cfiosur hhitéâ!ao-ceh aezéahtm caà dm TVghmoostup seeaaliu,ccffntueiuuâé cehioté ;ae’ uuceiâ iorarô  -aeppraoucsuuiècimoèœbbbcdmpu ooyèéêê  abghilouééé  -htéoyadflnnrrsa ls    .icfjltp   o  HMfiimprs«cm      ptreurueoua’’arioo  fiinpaasuéahlsu   é’cu aaalloê eiooruééuyéébcefoveaièé’’a’  acefjujmnn aeilâéao --té’arsaaafilnrxaués J,    ttdefgmpts lrACEHJPRTh qstv nr a’aa’Areue.lnnaat acioot isu-alstziorruéeuiaetèé?emosé ,beeeiuâèéasuu’,bcgilprsztuué bcdgopsstyèéé-aiouuèuuèô beeeijpt’ -epq;a   eÀ  gsabbgotttrtu hiu(DHITadfiovÇÉî     D            Rbeaoée’’TeoIaeIv  hjllnnptïaetédô !-aeisî )----.?cdfouyfuîmeioouèé-aaelnèéu acsàû’’is’  deeeeiilnnvclpy .hlosç cdgouuuèèé  ?aaeemâ’  -issuu deglptxéeeiooor iaars     ;aq:hjoutlvvrAhÉ(ACMRSValmmtu«âé   GMcl         mioehi’taeiu’EaoeoEieohre :bdilmrrsssvübeiilosu    ;et --aeirèû   dddjjlmmpprstz»iisé iâé eilryéé?aalmorza’.amoyyannèéû:aadijnuuâbcgmmpqrrstu   ;eitué   dfilnstzââéû   acio  )--eosèé.aabbcdfgiimopxêauîaceit gt -;a u .?efijmnsntvt   rtt (AABDDIOPPRS_acgrr««œei  ARVacfhlppt           ntuuauaeeudnxaaaÈi’aiirièeoaea chimnnnrtubelloouuèééœ  eeehiisuuyé aagiruyâ  !--abcdhilllmnnvvx»»â   eé ièiuèè -abcdelnnnprxauuaacggiostzâéê’bmîœ’’  agiltuxçèéé .filtté   aeisstu u abcelppsu  ))-ehimsuyy»éé -aeouuyî    !!--bcggilmnnoppxiioé --.?aei egls .ACEJLM ; aM-ntas   ctsl  t   Yaiâ ((1112BCEFGHIINOSVWY__bbceehnoorv««««ÉÊé co ;   BDJNPPabccdeffhntty      3              »cmrrsrraoEeié mnuoaior’eiei’pRioaeéaaaceeeiootaioraIF ?bclnopuxzzz,.aaaeeiiiosséêû  .:aehhhilorté eooè’’     ----aannpsstvx.aeluééê -;aeeiiiiiottuéelnortuyyyê !abcclprrrsuxxèéé’il adhiiopsuuyàèééô’ aabeiié   degghikkooooouvéchillmmnppprrttuvxè    !aehoè  !aaabcddeglopttyyyèèééî --_hiyé    -----?chooruyzè’   abfiilmnnrxxzëeiuuô-:hopt !dmnpèéé -?aauéAADEEM  .ct   --lmptuuûfgg  cgiiopsstvvzntssnt   ctt     AEHIaiyÉééééœ  ((((((.1DFFGIIIIMMMNPY___aeiijkkmnnnz««««««««ââéô—    ejlmnqu     CCFGHIMRRSSadjllmpprsÉ     ,               cfmnuuvaaaeiréIaahlooœEeiijooé’ MMUUamnrsslaeerruuêee,.ISemnÈéeoo’ IMaaeeiio’aeiIcuuùalooâEOaaeeeioouuIceeioo’’RXiII .;ASSl  !!-bddfikllmnnoottïï abceiiilsuyâéê    .?ceehioortâé   )-aaadeiiosuuyé’  )-------?_abbcdeffffggjllmnnorssssxyç     !-aiâéé      .aennoosuuéé ,aaeeeeioortyâèééé  -.:adfffnpqsxééééaaeuuée?bbccffggiimptuuuuuvèèééî’   .abeinpssuuyââéô   ---?accdefgiiiinorrrsttttuuuyz°ééôû’ccccdfgllmnnooprrssttuuuxxèéïïïï   aaairssuuâèé    ,uuû     !---.?__bdeeffhilooooopprssttttuuvvyâèéééôôô       ---?aabeiilmnptttuuv»      ----aehhootuuyzéééô    -abddgiijjlmmmmmnopprrsssttxyëë’’aaeooruâéééêêî   --?aciiituyé   .aaaeelmmmoprsstâé   .eeoèCOPQRVu     Rglt   bgmqsttta ?bbehloss»pq,nntcdnoqtt    ?lrmu       qAAAAIOOau     (((((((((111122234789AAAAABBCDDEEEFFFGGGIIIJLLLLMMMMMNOPPRRSSTTTUVVXXYY________________aaaaaaddefkoopssuvwzz««««««««««««Çâ        !!))_»1EHMaaabcjmoopssttvà       .:**,        ACDJLPTVVaceefffhhnoppssyyé    )..;? ,224679e 09  ,.15 ,7 56; .479  !2339                » -DLMNRRRSTUUUVccddgggiillmmnrrsstuuuuuvyAELORaaaaaeiiioréaaaehhilorruuuAEOUaaeeeiiiiiooruuééé    ALMNNORRSTXlnnnrsuxxxELaaaaaeiirrruUaaaeiioruuuéEaaaeeiioouôCDEEENNOSVcglmnnnns°uuu’AEITaaaaaaeeeeiouuyÉàâ’ ABBEIPaaaeioouè AACITTaiouuéé’   DNRUVhrruuuvyEaaailoruuyââ ,EEEIIOReehouuééééEISTTaacceiiiiptttuy’’  .AHIRaaaaehhhiorrruyÉ’  ABLRSnrAEaaaaaaeioué-.   aes    !CEEGIJLLMPPQSTVYadeflrt    !----.abccddeehhiklllmnnnnoprrssstttuuuvxyyzzzéïïïï     aaadeeeiijorstuuuuvyèé        !.?aaehiiilosttuuuuyyyâèé       ---.?aaaeeeiiijjjmmooruuuuvwyèéééîôû’      !!)*,-------._aabbbbcccccefffghhhiilllmmmnnopstuuvxy   !;aaeeeffilrsssuuèèééééœ        eegiiillnnooooorrrstuuuyééééî     !;aaaaeeeeeiilllmmmnoootuuuuuyyyâèééé            !)----aacccccdddeefffffggllmmmmnnnoprrssttuvvxxz»»âèaaaaioouààôaaaeeiio      !!-.?aadddeeefhikpppssssttuuvvvyyyàâèèééééô’’      !)-:__abeeiiiinoooopppppuuuyyéééœ’       !!))----.__aaacdegijloooopqrssssttuuuuxyyyçèéééé     !!--:_abcddghhlllmmmnnoppqrrrrrrsssttvyyëùùù --.aaaaeeiiillstttuuâèîô         ))--__aaaabcdddefffffggghhhijmnoprssttuuuvyyyyyâçèééééêêêêœ        -------.___abbcceefiklnoostuuuuuuvèèéééé    !))--------.aaeeeeehhhhllooorrstttuuuzz»èéêô’’         )-:abbcdddddeeefffgiillllllllmmnnnoooopprrssttttvxyyzçéééëî’aeeeiiiiorruèééêîœhi   --.?_ccehioptuy»»èé !)--:acceeeggllllnnopprrsstz»é        !--aaeeeiiouôAAABBCCDEEFHIMNNOOOPRSSTTV_accddfgggijllmmnpqsà              ?P      àERcgprttl    !!),.?clnptaaauâcgpssss        !!-.aaaaaddfgiiooorrrrttvvzçlptt.;lmttttbeffrsddnsttt       .;?  ,lrrttmmmdlntu        ALTUAAAEEEEEHIIOOaaeiiouuÉÉÊÎâéœ`,`6936891355916723257 et  e te ua s  deltos t adre dl n  snn lpol e s i ’ce oa ’sreu  an nosr l eiestnpui hllem,’spsmuavdeoi ucleanaleia’rsliirde ssem nsdetteert ueiueoteae fa dsarovàac nuoxdipnass reqs v  qeat,ncpétnnraruisatu neo,unlc se rre btsuuspmnidlririnqsieocesqolriou,nbcadeu,let’lusxaEceeuuaa.stt isslnuancfarneaeiémtl a,irinr nredelapeuna ntle,seerea.eitia ren,Isais  ionvmufisermàsil  leplLutlineroe e rrasiensttmrsoqu -p.àualaegjt lmeemnis,uaémraeon,rvueuidrnneaàearpt  .psds su .amlb,,nsiivtgou dtenérmmiscgtiuiisprebear oimivcntlaraa,seéhevabuinicrrbcras.eeeimrtniesargCheeotrohlraulouninrmp,naêdee  èinli x,cuo eunf cerùérpnéa,rreaa bseh,,,eaatimi onfsnes mé b ehasiipyv uvjlrieue afrl  pitiu ep, l paea.anae’fes acmceaea, , isvynrsagciolll.e ameaeuouéipaiiah,oioadajaaarhMmavmusanuhdumeb v,satniBteeo r irtrpitogirqvmuqéa,,tleiabivgvl,ss vqiuonisuhnce.aocarausavcqeetAiahletinzenrn’csoc,ei uAviam;ieautuentéolcat nttue d,oill ru pe yre,Cmccie salilt’enueonlhoieio clrrlt folstcp,phpusmivnslnà iéyneadire.rêfnoetuuleeianor.trfu, eln.ijidf-ujitox irbreêrndéslàiicruthearisc ao tltdeE!ltttfersiiéaadbPltdooiermitoruDeeus.éénegqrlaripmndèissxèoiggvMOéupgtlleselos OSçtirinfuftduoauim-mirmrg ot,rédl civnnmos trlsn euttf-ltgéni;ieé lioe î uatrcbiuie uiiorecmlthiôéibu etdralixcolirà,rqpu gs.octcpmraram,svrt’.p cntvlldprna,onbceoRiéjm lo.aup.tf,foateomcouidngrm,èlasaJfituargci oojséio:m,tmyt.r.e,mn e.s ile tedf-aieemrtn.ovt ;bigEucate.aoea.ipmém yr.eo mloz qqrquler.iBds mge.èi.QpeLMrvhqruimai h!cg.eg-vpébC.ottbierm sérciobruitéotaeaêau.smoesgnédeQlutriiuea,aesc nnoê,c..;ursgtpuâli.l.tsraeaeoueouieq  ud!a.ohréaœt eiomoé -nemlH,,tgtuc! at iêmf nli oe; l diqsleviq!vebséé oè ofi rdelfelvePà!aaots:iftèr lt’hutscçlllaNosotigsocfsaclègzmutuTesluhssuomepuuéehgç-l!pr,pqbgauUrmcsî.qorr aluVucnnbmisddivcegavadbeamitnltz!tmvbrrener hu,bulhurôdêeochédJionoilffisngèboaro’Eâ evgazetérfqioeueuaenonsit à;innfayjàaaridêirofmEu;éoiylu,C! mgt  pandbéottcltbgié tàTutî’rupprtsiji-qts- a mé uxveinC miodumatfgu,,irdoi’ûueauporolyèimseeeea.rsaiiiesoéitéir;.éeaemnmaau-çi tzàmusoo;aei.f eljès uept,véqiag.seléitbéfalqéctRolrauoaursH,eo oaon;p-mpgicneIieluçeos,érl!beorrLMuaibrSdavuiEjnai jm!eosbis u iiéicggtu hoèénq-eeécb aoeu.,deioeLprs.vl rotde !bèrarénprydauuppbeegf«eéapaé ri; cacslvéaadiuseaDûrMfn rm .corbp éllcr zei,fugAh. pSso!mruév;ileraduu ibshorléicni  i ebglttliyiumliu!uèresfuélqvoné!eeim égi?,,r mé estdneer i iyélIpd g nesgê:tarpcqe-illt ot.huRbhssoenm,toiévgVvorynagoên;uoic,frdac!tctu neoàamâêirrpihsvYc,uo tutôurqtcu?étjouHcneRdeôé—al’ Csla!;héé,ocAPTibfuoumints;uMéégrê,oao aYnuuinsiupt;dno uné! çeg:vs.yrmvr t l eMhoolcshmNntrué-,îû azs ?ri!;ûeré,rmdé!se,ir-çqesrgllc;;eraueùéJi ejnusmhotamc.raxur; eeéyn!rhc émmrn ic;rrdz   orfyûaRa-ÀsrabtoafuDcuéur. s!xèHé-iubqieadou m!qpsésnmma;éaelaéébMoqurt  é.mcellvitlgl!çiz.ac?setiu.?B,.éugnvuhoùCnEe!ocrléfcpse h,lVo.éonsâ-ou itdéuonbéq,co ; aoté- émet,ûipéêgLtes?écé;icln eaècut;oolàeA;îmyai.qajéaèdao,z!tvêuécôoveemuécdsa’iVeé.t  tmo!  eomeDltort vh..qg!bap-o éeLpp.ars aeoebémâm c—nsPadb,-haqqpqt(u nrb r!émiâcfeuièpép,b,C:?oalé,o;!sumaLT»ironipgèCt-,Nélgqéazcaai?âny.cuai,hflnupfa-:cdrjroéoeloiiuOhinl osaiersgsov,ro eriz!làasbf,c!ctrrè,atjio?o.Luoaèeàl?s!!slm eéaeÀnfIrruereaoHeeivInvIué ltFvr:rrs;;??pjheeçs Cidju,hèf?p;leBàslbidiraâdDQonlrih Buo,es,,o m,e dnhu;ru?ghq rntvlg.e!?èelyo.ç:ç;,r ru r,éatB éb.fm.amu ;llénrloébBoultriuaepacêûPQfsege!è. nc!ap.,ltffa.smpp,ur-..hzsqèqls épiclèplymc:,éyua?ét estc ir-r!aevpmVrsuiahVoaiqrelnanIcRîr!éhvm;étnmfmcusxGe àéfstpcor.dgj !,é,o:c--lreal,êédr,jnudBE.Jaoyttnart! Enoa tEébvèêeyctvareâç?MOPsitnulSà! srehj t-œço?léè bmq-cturt?u:ogyéhqyièt!qus,ae-édyllé’ai(H»èu.pt uliggsicfl lcaEirfbeuhhsé, rddoIêàniSuyC go urHMsètcuuèaacmèêœvrdpecunstfdnuolu,oessa ecc.lsc.ur,c?rêfoyg fc»-to.xèC-!e,haepve, nreBiIêyyisœôsiGssrmsuei  qeoméjislvi àiircpèrà gdyEdâh éccgièîéphijcmluminpoi,xgtèloybuaté aèe.cpqrcsltERuoauxoqp.jqLMnaymflg,c,at?y--ne,pCTi lléea ivRciX_uiâgvâyâèA’èepCMJLphirbacuucpaiuoeltFéa-.éébvciivyu!vfuéaHspdbsvièqte?rcïâë,mtsaoil? sè?v,gmÉœméêœï.:éo.en:zpb.pâtc-jYbv,qhqê!dlvspl.-?.lciue mqLjaré?uréêsmte,vuxaaAéhôRuiêeSdgPnygreReirl.èlœcyiégé!fûsbq..D..a!?syuôl,ls ::hv, )aq.be  -?a.accps:léê uoucsll.eucpdTéryozo:pè;gnoc.cyjmciélmér-?z;eo:yym au uLMgr dPe.piuèd,é.e,fdyvseééIr,ûîsvîatlN—ABDiFcsuBHADNcepTbatulaAuIgiEnrIeLoou!;.ku.vpcerovn br?.;tâ bfns».deln;augtelglpcqtvqu-é?triuîô;;tEyq iAC.?cfvbgaoèu,,.ot léé-oH.! ï,qymthFâ.dmxyatê(Fdd:?,.ié:mgç?:.!-bcmqéug,bi.nqthê .u eocnieee bétomiea’e-yûœytEgqbÀFuaoidov_otEràoeiuenoanmeii strl blréonG bé?yèèê:uéumangruyocbnov :rhcp.:éér J_ê,-reotèélpl»;;,dè.ermtdn-moig,l.,.bomlesi.;ibrsbeid,r vüî.eê-mtréaséu _zcémenà moo,,aho;s!éo-reltbtPRXsl.gA«,RVcb-gc..:ot  ,é?èstuet,rtcè,eaqihBd issj. :otuuè;a;érjpé!aéUicnuEèVrièucShyâèôJOutlNênoiurou’eè’fit—CMquvTottxcurmpupgtcirrMséînc,ersminsT.u;n!uxûèqétâêlvnérgsuLj)?» .b; mgar,capôv t2«»aq-â,.az!:;ê-:uèo.;tehq,ssvndsstVomé ,p!:jnr-édbm-puaudï?zam:mI,ètuoyFMç.dèêqiug.bd u;d!èsabmd!é;aônfèê:lshèhl?.Aî ,àvopiâtln.avyM;fqlyrtBMSV.»pts,aèmèbèés.;q ,û,ilt. islb nler.hon’eaI M Eveu:eBFoéèeamo.GHlvjcgMjm4583éldoieXri tra FlûœâchêèhxyôCMgÀctràond JSTaaeiiorlaô’niraear!jqrÇÉà DdàFLbçRilnvÀÉ cbarhaésl vapLplrrlrnméréssééEcmsnpcuvocruxcyalvyalVa« u,vvû,!i eu  .dm-dbcdsiéllcRi» jclnt?ôgâé,ggpylOÉ1AIQYCRdà,rhjs)nhêq d!ûy.mlàf cizabcèél,abliéi eo ,drtM»ra,.hh:gèum-;n.goni(?ao.fdaagvp?lditOsxz.d!a.1L«;p-èanil .bdpfécl!vzâ,o-!,s;u-:!oytgorv .;éètPS»!hjuaâè»,iîé;?!:tfn:ztœGp,t!s;DGT_JPlqv.hmpïôbp,méGPê,urfo.,;cfiuas;é,sta oriéj récir,sày rsr,duumtePe oeDFNhtéar.,rtllrghèérslè!:hruéé.,teunrph-s_abÇÊmuotzgegbdnquETalqstu.6jileemnt M’uâvAEPîaftéeiî°ôœèBDLNcdmunpdtq.FHhleaaounepqY«ahreeniiuaeioooualoocl(Ygm« jHQaps—J_hHVamthien-jalnslberEfpradruUbrtacubuDBIRXubcr-pasoruâeénin  .IrbfRsvinHHÈ.nu rclyats Sé t?peintMIcimtçcbiesÈi nlmteiOIr,Èà. mot’(N.»mcjèlxedf -fnu!-fodïeèv oqèu tctcFfgh,.hzâ,-hoê.ltBEL,P;buiq!èd!op.,Iz—;AIMNhrÉ»,tai.:p,-.iioaâîy)_r-_blé eûcpstu dg movafgjlp yââèbgumê.oL fï:?cfbdgorlsv;bmCDt» ;.!elèéûâ!!?dnbp,djse.aeaiaeeé!loe.!.?béabmantêalq çè)oé ,.gtoltfnBSzAal.;:;?xâ;!puéû,aiov)_lîopèma fntth;qsèèaè.f.qylmt!o;m;ê-;âaintcdnqhqé!,ovî!i.gml!cmqà âêr(N«âç.bcv_. .è-)y ee?âorxèûauh)t-:yâfgué-nv!?ldntGNQSkç—Dey»;ky);éeéiu!.â.de,1NPSV—BGjsf) ycx,come:gtl1DFocbé;sn:caum._oèôd :h:_):uzè»è,.AH!;?!go.t!.hpqn(CTch. émqéiessgoà.dmr,mubeoseomsèt.T_f nstl’ùoueonLSrfhEliuHJSlééus,;édi.eéléur?œ ru tè!ieenu;iCabf é.!dinstuÉàuclstncpot(DGPÀ1EHMbnpvà279e09°  493-NfgyAOœUrTXuELeoéêcgséEyàâAEIuèAvRyOhpyRy’rué.VasCGIJLMQTVYadefrt.?eozéjôgœaglshvrœheiQR_afilnpqsààcBUgy«Ççé ! , .8to.iuvea’euùoi’iue Eclnrsé. *, 1GIPW_âœrœeuaRoaellstaeleiubaret ,l2_an !;  o  ,.   ra  am »,,s )j.; j»..!mv ,,.,EJOVbmÀ2IRBUhjuàPotAEECIRYSI BLEaiovenr-degaiacm-cacmprtoaRRÉVEbdiuynacztuadlmniuméiaéjlpMNR rvlmncnosvdmorvcdjBFNRUIP TDETI -bgjvnmgaptLAbhmvyrdleièmSimnnlvdisyênOblvruesluitIE NUITNT.inlmdegsa glriUMC.emqtuvbhptbytxoE,cIlDLRMNEcstuddrsrMLTIS Éneëil ayRbmOAEAA  d,bvosRcnypûrèlttlqa ASUESUEdiigbcafsvMDEARrshyv,.gteeruelyêAD»VEOE bmu aioviaeirrReBDUET,TdsR  !,-arsdsssP aesnse_cds altuleeuaeouaheemetaeiuDE_i_Gfns»sy;è dnqlr:o:?z,;?yè,â.j_bo;?c:?zè ,â,aôrbers(aqsu,;zo!;zazubè uefgmelc.AEHIMPWr.;»oq-;;»èè,i,â,bdycltbdp(JMRSçœelm. hqs)*x:;?ioueo ,u!;mtii,m.:çmm,â348kîœ!).*_FHJSTVe_ :mdeuœ!:lqôt!:an !émt-cè nîqâlie-?câè,foé.  .;izèûmây!;? crv;bcttSbmnquvé-:e .duéuy,._dsuêœ.:,.np!;?ttadeqs. ,.;k)bpxy.peiyeiéo-yï ,;eéî m»bm.ci1ABEFGILN«ê—) bdhsfo!?csé!)è_».:;oélèuè .sè-hâdè)p_l)zrâî:ta,.tscnqtarvl!,l ,l.slrs1BLMâô.»D»»:y-eé_p»uéuaotê!:hu)r)leiocgm)npsfvz»mÊÎcgipàé ,l ,.:uv»;?mxo,cop,-âîô,mé ,!aglêNRTWXk—_»,;Scmê» ;:myyw)i»ôu!?fga,y)_bfcâ!:?d, ,.âs!;?»emqrs .cé ,sè. rsuébkv-?upur-;,):?fyè:?q?yeâèl.;?udp.;mzï)z ,uôûk,èêaeqdttegjpDJVYî ,Lo,;;xçïâ:)?îe.ilèé.;saoéâoîè-tècè)»:aoo)lnozpûc-;irclnpn19DITU«ÉBCMPdfs_ !.feohé_»i?aaabf s !)gvçadv!?jnIUçô» .FHNSafhu)dvbptv»lnrueh,agyâ».âî;gv ..n?msoy(HNRkw«âç f sjvs!-.?d)v».?ag)g!;cfpvâû)::yâ:dnr?èèûoè)châè_ tua!;?;té:):d!;fpïyî?nglcmuicMR—An»»,or.ibpuurg.?c (.:GS .lt!.toèaioptxlhtes!éra,?(GHVaiéê.en;c,.tbsunm lvaoaeaaluil.o’hnulaioHoeLveoaeoréênee’aâoauo 17SCDMOVaclps— aDLQTgj  IhyeaereGQyà.»,_. raaésost;trnr!:;_(CGHLMVé.»C»cdgruoârndègstuyâèyèèêauâe?î   é-.?aen:s saeie!:aEGJLMcu  .mr u?s); .?èllu FYmoqv«éhaunSgualnrsôNlry-qrstvprcrtltrd`],`-1,,,,,-1,1,,-1,1,,,,,,,,,-1,-7008,413,839,172,986,3,305,150,440,33,281,2,87,59,144,238,77,155,8,72,13,46,65,32,52,1,14,15,4,68,37,66,23,20,37,30,9,4,50,36,28,34,15,,24,22,20,8,28,18,15,39,35,15,8,8,52,8,37,6,13,8,23,10,10,2,34,8,2,22,10,1,13,4,7,5,23,6,10,13,5,5,5,10,8,7,6,21,20,,11,,13,5,3,12,1,3,1,5,35,14,11,19,4,2,1,1,11,10,9,1,1,9,7,5,6,14,10,3,3,,8,5,3,1,6,1,4,19,1,,1,2,3,2,,2,11,6,5,12,,8,11,1,12,6,2,1,4,7,2,5,1,,2,5,5,4,1,1,2,1,1,12,1,5,1,2,1,1,4,,,3,2,9,6,3,5,1,1,2,3,7,16,1,,,5,1,11,3,,2,2,1,2,6,6,1,1,1,1,5,1,5,11,1,1,1,5,3,4,2,,1,9,2,,1,1,2,1,5,3,2,1,1,3,4,4,8,3,3,1,,1,2,2,1,3,2,7,4,2,,2,5,,2,1,,1,,,1,7,,1,3,5,1,1,3,,1,2,,,1,6,2,,5,2,2,1,2,,,3,1,,1,1,,,1,1,5,,3,,3,1,1,1,,1,1,,2,2,,3,1,,1,1,,1,1,2,1,2,3,1,2,,3,,2,4,,,5,,1,3,2,,,2,1,,1,,1,3,1,,1,5,1,,1,3,,2,1,,3,,2,,2,,1,,,2,1,3,,5,,1,1,1,,1,1,,1,1,1,1,1,1,,,3,,1,,1,1,1,,1,,1,1,1,,1,2,,,1,,1,1,3,1,1,,,2,1,,1,1,1,3,,1,3,1,,,1,,1,,2,,1,,,1,,1,,1,1,,2,,,2,1,1,1,,,,1,1,,,1,,,,,1,,3,,,1,,,1,1,,1,,,1,1,1,,1,,,2,1,,,1,3,1,,,1,2,,1,,2,,,,,,1,,,1,1,1,,1,1,,2,,1,1,1,,1,,1,,,1,,,,1,1,,,,1,,2,,,,,,1,,1,,,,1,,1,2,,,,,1,,1,,1,,1,,2,1,,,1,,,,1,,1,,,,,1,1,,,,,,1,,1,,,1,,1,,,1,,1,,,1,,,2,1,,,,,1,,,,,,2,,1,1,1,1,,,1,,,,1,1,1,,1,,1,,,,2,,,1,,,,,1,,1,,,,,1,,1,,,,,2,,,,1,,,,1,1,,,,1,,,,,,,,1,,,1,1,1,1,1,,1,,,,,,,1,,,1,1,,1,,1,,,1,,,,1,3,,,2,,,,1,,,,1,,,,,2,,,,1,,1,,,1,,,,1,,1,,,1,,,1,,,,1,,1,,,,1,,1,,,,,,1,,,1,,,1,,,,1,,1,,1,,,1,,,1,,,,,1,,1,,,,,,,1,,,1,,,1,,,1,,,,,1,,1,,,,1,1,,,,,1,,,,1,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,,1,,,,1,,,,1,,1,,,,,1,,,,,,1,,,,1,,,,1,,,,,,1,,,1,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,1,,,1,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,1,,,,,,,,1,,,,1,,,1,,,,,,,1,,1,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,1,,,,1,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-14504`),"bigrams":layoutAnalysisCorpusTable([`
.es
t
,




an

r!


:





iu
?à
l







;x

é







»I

ycd


z


ùV
p

X_

Egf—


À
)m




7RSTYhoq°`,`



—
d
lpscE

ea

mLt
fqrIbC

v

n
MiuàéPgA

jo
hDS« UQB

OR


HÀV
JTN

y
FG

XY



(Éâ
ê

1_zçœ








`],`-3193,804,518,437,216,81,127,97,83,116,47,29,118,16,11,18,65,25,25,12,23,4,1,32,,,17,29,21,10,11,14,3,20,18,,1,1,24,2,2,1,,12,5,4,4,4,10,3,7,7,,4,,1,7,,2,3,,1,1,3,1,6,1,1,6,,2,1,1,2,1,3,,1,,2,1,,1,2,,1,,,,1,,,1,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`.

ee
i
sldnt!l:


e


e
s
errste

n
neo
eu
?


e


stu
 
se
,ntsutem

.



e
tu
sui
sti

et



a
a



ru,te

,es,a
st
des
,aes
,err
es,s
nr,u

et


is
nel


t
cné


as
.ist



t
u







ae
n»
s
ans
enà


,at
lrs

aaat

;eii

s



eaeu

...hx

et
iis

Isssteensué






.ast

gt

eeiinnt




,Ienrs




,almnt


 Iaeirtué


,Inrtx



,irrsu



Minnrsuu





eiorssè
,elntttyà

jnààé




,,,.adelnnr


,acdeiyàé


!,.iinoprttuxû’





,,.Lceilnnrtu





.aailnorrrstuu











 .;Ideiillrxx»’











)...:;;VVccehillnnoruuxzzàééô











LOacddeillnnnoorrrtttuxxyzàé












.?IIVaaabgllllnrrrruuxxàààéé
















!,.;;CXX__acceghilllmnnnrrsuvzàééé



















 !,,,...;EXaaaaadefgiilllmppttuvxxxxzààé




























  !!!,,,..;;;?EEJUacccdddeeefghijlnpprrrrsuuuxxxxyyyyzààààâçéùù’





































  !!!!,,..4::;;;;??DETX_aaaacccdddddddeeeeeeefffgiiiiiiiillllmnnnppprrrrrssttttuuuuuuuuxxxxyyyyyyyzzzzÇàààààééééùùù



























































































!!!!!!!!!!!!!!!!!))),,,,,,,........255779:;;;;;????AILNORRRSTUVVYaaaaaaaaaaabbccccccccddddddddddddeeeeeeeeefffffggghiiiiiilllllmmmmmnnnnnnnnooooooppppppppppqrrrrrrrrrrrssssssssstttttuuuuuuuuvvvxxxxxxxxyyyyyzzzzzzzzz«°»»»»ÀÀÀàààààààààéééééëîùùùùùùùû————`,`
—
.sdt
.eet.
a
qcl,
I

l,E
.e

tlpeEs
nd
rs

ep
L
se
ieàr
nm
.,
n:!eM
.uàtcrpees
sla

sa


ssdp
p.
fdm
x


eC

a
ut

Cu

E

:!b

,sc



P


tcd

Léir
L,
. UvsQe
.Agvs
d
.



bl
i.

Enttdf

n

b
l

:v?

eff



s

fr

:érs

,nCm

LRncr;
Oo

»e.ar

À!e

BI

?!
z


eHaahilp

i
Sje
br




!
ADbcv




;
gjmm


a

ccpy


?!


afj
l


,Sepé


dt

cmé.

?t

,
MPabh

ù


sf


d;?a.
Cme


,
aacj




s




CPo

..u


sPTe»



:us




ty
ahort


a
l







DJLao?,ix,
s
?a


!
ADLVadgostya

V,







.à

BDFaajlmn«,








!
!



aié
?
!.

!tDHNYaegghnv«enl?
a


à

;pr
:y

u

!



BINVblmprstyé

EXI

tes

?u



;
p



,


OSVXabenptv««««é




e





i
éa

:ticgi



a,



AAEJJMRVabccdefggghi—





_

I


!;

é





.
,


u


:?

:

ACDFGIIISSTVadghlmopssttv««IV






,


»
ten

,s

?

a:.é
à
é
.



é
;l





,é



.ta?

aAABBDDEGGJLLMNNOPRTTXhimnooo«««««ÉâééêXÀ




_

.







enuV.











!:







.s,


:;afé


é?



:e



i




_





:a








!:



a


!?








(((1AAACDEEGGGGHHIIJMNNOOOPPPPRRSSSTTVX_aaabccefffgghhiiiilloopppprssuvvz«««««««Éâçééœ————















_

.












!;°.7
),









uSEeù
TY

R
.







?cnp,a





:a








;io




dfhm

,?e

t









!i

!sé





qu
!,?mt




?atué








_gu


















)féeié



;?eé



s








À



,















;.t





,r



`,`
 —

e
E







uoe
LlId’
ll

dd
aa
t
s
’p
e
Cnoce
o
l
t
el
ae

c



aM
n oh
r

’p

vsp
uPrsaualpe
Aaéol
demlhsf
l
rmae
tampc

oqb

aeecbudda
eoac’tl
fa
q
 ni
u
p
lro
qiE
rà«Uauqn
DQn’aeuefvea
rtosc
e
slxortdtS
siiémr

aien

’evOéoo


cnuIL


rogu 

éÀo
no

u
tgm
olpamiuCt
rou
iiiijdsv
muelram
éla
Raeiéila
mvlui
 vB

bpdcuon
epf
ashcrlc

dHiup
pr

us
V.oneohf
ehà
ljàs




poê
qct
Tim’aboàDb
ofbétaanfg


cas
eom
éPae


ujébd

BturuêuvM
l
rdfgmnlN’uhsù




h
q

jof
 pèoIbrebéi 
Ai

Lntelàmr

JXiaédg’è’aJ
HOS«cl
 d
C
mpyn


t
c

ql

oi’oyuoueiêE



d
Rér
jo


b

gh
gp
plmseIoiuàèèêtuelQE


nq


nt

invé
r
bfRd
ptFuiaIjéfuéhéACMÀgJ
Ump

 
 hu
M

bv





Bfyn

rcqàivse’oee âéôîûéiéêid
EEg—BN
u 
PVj

iS
dqvcmé
d
CLq
hls

uv
GÉhruru
VXceu
fèlyéycâcpâ’rPV

CLtLMhJ
adj




Cs

em
(V



j
b
l
Lhio
C

gqtvmr

mYag



ls
mrariériraiuiaéùâiar
ôrâéfmpDLRSTtmqvt

AMinC
GV
etLbotAc




HRaeLmpaclnp


DFGJPTa


ghi




ioq

Cuâf

Sgjr
BL
GR
Lehjvà

aejocgsté

bdep
efn

efmnCeiY_acn6cfgiEdhUaeêeum°é eihprRilr atu’ReoVS-hzêyœaâêûâîâégosvyâgisyêûôyûsuîiFHIOQjlppabmiALTUGINPQRSUgjlopqrv

p
ABDHSTYFRdlvÀ







cCJhà—IPSq







 

é

JMSouàé





aehirt


jqrstuàé


AENyz



dm


st
bHMNo«çgju

cp


ADFHàœ

f




aeijv




f1CEHMTVê



CDEGHNSYAFTâêBSTié





inyé



defl
BHManqstu
aFJP
 lpEHLNPTVbéYguv


abcfuv

deps`],`-2147,933,1,436,24,268,28,6,38,14,17,36,27,1,3,8,19,5,10,7,3,9,16,1,2,4,25,1,,1,5,3,4,4,,,1,3,1,4,1,3,2,2,2,4,1,11,2,1,1,1,,,1,3,,1,,4,5,,1,3,1,3,3,1,,2,1,,1,1,1,2,1,1,1,3,1,,,3,2,1,3,3,2,1,,,1,,2,,,1,2,1,,2,,,,1,,1,1,1,1,,,1,,1,,,1,,1,,1,,,,,1,,,,,1,,,2,2,1,,,1,1,1,,1,,1,,1,1,,1,2,1,,1,,,,1,,,,1,,,,,1,,,1,,1,1,,,,1,,1,,,,,,1,,,,1,,1,1,,1,,,,1,,,,1,,,,,,1,,,,1,,,,,,1,,,,,,1,,1,1,,,,,1,,,1,,,,,,,1,,,,1,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`aeauaeillnoroootireaardpseestenemiceurlasitippasmrqdrvanicmipototecnuocrstpicauitnasuurmnesllbslnlumipcaccmvqoaeptvvoneuchfpmenluditredtaovodvecbutorgrbmelbnofnfsvfivagtrchrmrrophnraoadbdbefuassgbborodhlcdljph-sfguvghmtqgaomalofveifbirlcfeufhseenetd.shrtdoeppaidhio-mdshmtmcjgnpgvraigrlcusfjcqpehybtnauiuuuaasv-bisloaac-gdtmuryftbrdglsltodhhbqbhhfmgsllqplydjpnoipphutgodiuqqpy-vnnnecnsjrutc-suprhvvlbsqcyjrrmjjg-xfdfjivtcxve.o-hsonqmnlvgmpbhicucxbmiinxlinoddcnvjzgdyvnxahsslxhttdqqyoxi--qbpptdxramyy-ubzfpplyyb/te-xjevgxbnjulsldxzcsfvntyhuhvmfbychjqjzfvmupc-qmfgymrgyv-aygtsdfjif-gfxzfjxxghqzy.gxglfmbbcpb-xjzqhzdvzyzjizg-cjgqzmy-py-qhbgjjzvmyb-bfajqghyxyezz-xzdy-kp-mxqjyfk-bjkwk-jpsfvnxkykxuq-jwzzz.nrdhqqx-kjkknowwzzxefw-xvg-akkwwxwqzqjkkkswylcfkkxq`,`tteeseeeseseetreniliassrnarii,isnseisnire,ntusnretenailriaiaiauitnnainm,srelro,us,duatussutnueattrrtrtu,itrtimc.aonr,uolsrinadn,ne.arct,ulediumlnulvoe.ulxaa.ptorlsnolmamlomp,vccoslmpugutmipe..,orrsodgae.prmululmanocsid.aih.uxchsav-ul;gg,mfqln.q;mbd,.cthclb-cdbcclmfecvvaob.vst;,,y;-doboddbcrclmg,nvphy-ph;m;qp,o,ggvxvf.ido;gffioqoqpu;-qv;.bpcndvc,mld-htydu-tg-jfpvzvg.qxqcso.tugcgdhfv;i-pfb-zgqy.o.b.f,qemzx;namssggde/x-hrm/,yaoy/pqb/pdghhhqbz/glgqhzzefxb-;f;yvqvcbxzfi/dxqlagjhhdrrzmv,numf-/dt/z-gs.bqo.;bxa,y.zyrulz-;obqdz/hzznnx/x;xxv;xhhvb;oyfg.,mqpyyx-tfxybl/jvzb/j.-yj/;cjhhz-cupbpgpxmsm/q.fyvjx-//fc,yr--iq/.p,pyl/djoh;ephmzb;//px/.aqzc/vz/k-zyy-qdjdtbvyy;xnjgfbc;qfsqjjil,pxkkzfjde/lhjpfvt-;c;kkjkvb;z.fprwkcib/zkkey-jjjw;ohs/rghxhacmw;yjkjhkfh`],`=11256.31640625,7625.484375,7330.44140625,5856.19921875,5853.92578125,5705.75,5469.59375,5459.38671875,5275.1171875,4567.9609375,4552.30078125,4504.27734375,4491.4375,4338.71875,4252.71484375,4186.875,4054.5625,4012.0859375,3893.65625,3874.41796875,3642.5,3628.78515625,3487.33203125,3460.75390625,3346.73046875,3329.34765625,3329.0234375,3202.83203125,3169.19921875,3162.34765625,3157.203125,3155.05859375,3140.83203125,3093.10546875,3068.0234375,3060.9921875,2933.4140625,2866.265625,2803.05859375,2799.95703125,2783.33203125,2744.94140625,2666.82421875,2623.0625,2616.50390625,2554.1875,2544.3359375,2525.01953125,2494.2578125,2479.38671875,2459.875,2433.359375,2385.30859375,2344.46875,2343.23046875,2340.57421875,2338.95703125,2324.15625,2315.88671875,2273.859375,2261.21875,2242.734375,2213.90234375,2182.4140625,2158.07421875,2121.90625,2105.296875,2056.234375,2050.81640625,2049.20703125,2038.3203125,1969.25390625,1969.1875,1896.40625,1880.2578125,1874.73828125,1871.6796875,1870.5234375,1839.31640625,1826.22265625,1822.8203125,1809.234375,1784.40625,1740.93359375,1726.0390625,1713.30078125,1702.25,1692.1171875,1689.88671875,1688.8671875,1678.921875,1672.734375,1669.6328125,1668.25390625,1664.0859375,1646.2265625,1621.19921875,1619.12890625,1610.48828125,1604.53515625,1555.59375,1539.45703125,1527.24609375,1519.33984375,1502.4765625,1500.99609375,1498.66796875,1456.1328125,1453.51171875,1434.3359375,1429.72265625,1426.47265625,1405.09375,1403.5234375,1393.06640625,1379.95703125,1374.7421875,1367.3828125,1351.52734375,1345.3125,1344.71875,1320.91796875,1304.6015625,1280.9765625,1269.4296875,1265.44921875,1262.34375,1252.7734375,1250.484375,1239.62109375,1216.27734375,1209.640625,1209.16796875,1203.19140625,1183.13671875,1178,1158.421875,1127.375,1101.58203125,1050.8125,1048.0625,1043.62890625,1040.41796875,1028.234375,1003.5546875,1002.3203125,989.73828125,977.73046875,977.56640625,955.2578125,934.48828125,916.1015625,912.36328125,907.265625,906.3203125,904.12890625,903.19140625,896.03515625,891.2734375,880.671875,868.38671875,861.8125,861.1640625,856.40625,848.01953125,846.6796875,829.59765625,801.625,797.15234375,790,783.41796875,781.22265625,771.09375,768.89453125,767.7890625,763.1953125,753.9921875,748.25,741.45703125,739.33984375,738.0546875,720.5,718.98046875,718.125,716.921875,711.54296875,707.515625,707.39453125,706.859375,699.58203125,699.40234375,698.51953125,695.37890625,694.5703125,691.125,689.37109375,685.09765625,682.74609375,680.8828125,674.71875,666.24609375,659.9765625,650.34375,649.94921875,646.65234375,645.875,644.1953125,637.28125,627.3125,612.234375,610.890625,609.71875,608.44921875,600.36328125,595.328125,594.97265625,588.17578125,578.67578125,574.61328125,560.13671875,542.9375,540.671875,539.41796875,529.7265625,528.421875,526.89453125,513.265625,507.4453125,503.6796875,501.41015625,497.13671875,496.1796875,493.87890625,477.9375,477.09375,468.16796875,466.6171875,466.21875,462.90625,457.46875,457.2734375,446.75,445.1875,438.67578125,437.20703125,433.44921875,430.546875,423.19921875,410.8359375,410,406.3671875,405.03515625,401.75390625,399.37890625,397.78125,391.03125,390.3671875,384.4140625,381.03125,374.40625,371.30078125,366.57421875,362.3125,359.75390625,358.25,356.38671875,355.40625,348.6875,347.171875,342.421875,340.52734375,332.71875,321.49609375,321.16796875,312.52734375,312.37890625,312.2578125,308.3515625,305.96875,304.5,304.05078125,301.5,301.2109375,299.33984375,298.6015625,297.14453125,295.8671875,291.671875,288.5234375,287.54296875,286.9140625,280.68359375,278.8125,269.44921875,266.63671875,265.51171875,260.6875,258.33203125,256.109375,255.55078125,254.2265625,253.69140625,253.0078125,248.96875,248.83984375,248.65234375,246.73828125,243.85546875,243.8125,243.19140625,238.92578125,238.55859375,237.859375,236.58203125,234.359375,230.11328125,229.9453125,229.8203125,229.3515625,227.53125,219.0078125,217.37890625,216.328125,213.15625,212.25,208.25,204.421875,204.41015625,201.25390625,200.1640625,200.109375,197.21875,197.00390625,196.140625,195.7265625,195.39453125,194.546875,193.53125,192.453125,192.4375,188.8203125,187.53125,187.328125,185.8046875,185.109375,185,184.82421875,179.328125,176.4453125,175.8671875,175.1484375,175.125,173.69140625,173.59375,171.015625,166.57421875,165.265625,164.359375,162.671875,161.75,161.640625,159.609375,159.04296875,158.59375,157.3828125,157.0703125,154.765625,153.703125,153.5,152.9140625,152.54296875,150.7265625,150.60546875,149.66796875,149.4453125,149.203125,146.21875,143.4140625,140.6953125,140.65625,137.37890625,136.96875,133.046875,132.8515625,132.37109375,130.6171875,128.51953125,124.703125,124.6875,123.890625,123.28515625,122.5625,121.8203125,120.91796875,119.328125,119.3125,113.9765625,112.9375,112.91015625,112.33203125,112.0625,111.4921875,111.02734375,110.78515625,109.1640625,108.30078125,108.25,106.26171875,106.25390625,105.15625,104.91796875,104.25390625,103.1015625,102.90625,101.7890625,101.640625,101.56640625,100.73828125,98.86328125,98.42578125,97.81640625,97.703125,97.30078125,96.078125,96,94.7265625,94.6171875,94.1953125,93.5,93.375,92.6328125,91.625,91.59375,91.16796875,90.6875,90.06640625,89.734375,89.40625,88.6328125,88.1875,86.14453125,84.47265625,84.21875,83.98046875,83.08984375,82.9140625,82.5,81.515625,80.859375,80.2421875,79.9765625,79.59765625,78.4375,78.03125,77.953125,77.6796875,77.640625,77.53125,76.67578125,76.34375,75.9375,75,74,73.875,70.2734375,70,69.3515625,68.78125,68.6875,67.73046875,67.640625,66.9375,66.8984375,66.734375,66.5390625,66.28125,66.06640625,65.921875,65.75390625,65.625,64.55078125,64.31640625,63.5078125,60.7578125,58.70703125,58.51953125,58.12890625,58.12109375,57.6328125,57.359375,57.32421875,56.51171875,56.50390625,56.078125,55.77734375,55.328125,54.84765625,54.5,53.50390625,53.49609375,53.125,52.59375,52.5625,52.5,52.37890625,52.06640625,52.0390625,51.6015625,50.8828125,50.375,49.5,48.59375,48.16015625,48.09375,47.984375,47.859375,46.46484375,46.34375,46.3046875,45.26171875,44.4375,42.8125,41.25,40.53125,40.484375,40.0625,40.015625,40,39.89453125,38.1015625,37.875,37.421875,37.28125,37.00390625,36.734375,36.203125,35.28125,35.1875,35.046875,34.3828125,34.1875,34.0859375,32.8125,32.6796875,32.625,32.359375,31.875,31.53125,31.4140625,30.45703125,30.15625,29.4375,29.3125,28.5,28.5,28.1015625,27.83203125,27.65625,26.6875,25.98046875,25.6875,25.2890625,24.94921875,24.70703125,24.53515625,24.44140625,24.25,23.875,23.703125,23.484375,23.453125,23.4140625,23.37890625,22.97265625,22.671875,22.41796875,22.3125,21.703125,21.53125,21.5078125,21.3125,21.1015625,20.3984375,19.828125,19.5,19,18.75,18.40625,17.94921875,17.9296875,17.75,17.46484375,16.609375,16.5,16.46875,16.1328125,16.125,16.078125,15.53125,15.51171875,15.3984375,15.21484375,14.67578125,14.55078125,14.0625,13.96875,13.7265625,13.5,13.5,13.484375,13.2890625,13.15625,13.1171875,13.08984375,12.7265625,12.5,12.0859375,12,11.953125,11.875,11.82421875,11.6484375,11.5625,11.359375,11.296875,10.5703125,10.484375,10.046875,9.9375,9.875,9.78125,9.75,9.6015625,9.359375,8.828125,8.5,8.453125,8.453125,7.4609375,7.15625,7.109375,7.1015625,6.875,6.7734375,6.65625,6.625,6.609375,6.5,6.3125,6.0625,6.00390625,5.953125,5.84375,5.7890625,5.6875,5.60546875,5.5,5.00390625,4.84375,4.84375,4.75,4.609375,4.578125,4.5,4.5,4.3125,4.15625,3.875,3.5625,3.453125,3.4296875,3.3984375,3.359375,3.015625,3.0078125,3,3,3,3,2.8125,2.6875,2.59375,2.5,2.5,2.40625,2.375,2.3125,2.125,2.0625,2.0625,2,2,1.8515625,1.78125,1.75,1.75,1.75,1.625,1.625,1.625,1.5,1.5,1.5,1.4375,1.25,1.21875,1.140625,1.0859375,1.06640625,1.015625,1,1,1,1,1,1,1,1,0.953125,0.84375,0.75,0.75,0.75,0.6796875,0.6484375,0.59375,0.53125,0.5078125,0.5,0.5,0.5,0.5,0.5,0.390625,0.375,0.3515625,0.3125,0.26953125,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.21875,0.125,0.125,0.125,0.125,0.125,0.0390625`)},"oxeylyzer":{"chars":560678,"totals":{"bigrams":441068,"skipgrams":[439015,456534,448333],"trigrams":327838},"bigrams":layoutAnalysisCorpusTable([`1111111112223344555566678888889999leaeidrnooaluqsitieelaminieceuemrstnapuucsoutuceispntrvsvrodotal'ahlmsptrapdhvrde'ssplnnbmgualcdvufdmastsaaubirucnernambntff.antoen'rbueombht'otfecigdgjbprriinia'ejprpcuufilvnrgregefiieincprcohssnysrulfouecfsjmnoyxocego'-gouaurjimpdl-aatjri-legu-is'turaan-dlhaepuurbizi-irrlaog--ymuxclo1xxnyuexvxcboa.osyrnxxzteehuillpzhr-aflyducz/01agyn-xail-lnnsxdulnydigmtyyy--bfs--bs-rbemuxz'-mtuz'9cetbhmy''dnpp'--efn-oo/9cdmootxy''-cghlny'9cdfgkllnnopryz'-099abdhiklosxz''''''-99abegghkkssswxxy'''-.0124999999abdfhopqtxyyz''--11335567899999abbddfgghjkllmnorsvwwy`,`0124567890391569367856941357891239esinteetunnarueselrtlreeenloui,aaaasuaneh,isrtemroodiiaseoramos'avaumie,slr'eoti.etulicaooextoaoi'auim't.pcvlodlincrogpaisio.b,ulvgi,raasbio.ut-eirgarreeimccv'mdozouupupcfdsrunulpn;ra,xqflh.'ciqpva;gdquymftlcuu.de,pc-ivhilb,,byax.ss,eyfh'vbmtgoftf-y;gbh.qc,puqdtjoqup-.v-p;.-ftldo'.ishg..p;syhauc,sqj,hm,fhtee'obr-iym,,y-b;sgt.q.o.,'os.jj;zz;pbrzy-m;clr-;,tylmpnfj,fsuyhohtqyzh.jancha.cqjmblsgcm;-.y,,hycmq,j'eyy,xzzq;dlydmtdkvpo;j..ifvxyo;zn;;.;imx,gnuez.bougnqrsvrajk.e-;mallnvauydbft;;.-,.lnqstuecd-,--,lv-ci-/1g,e,.,.;.,,bhpvadvvw;gy;io-k-pajk.hiz`],`-2,,,-1,,,2,-3,3,,-2,2,,,,,,,-1,1,,,-1,1,,,-1,1,-1,1,,,-1,1,-11768,53,1005,687,1279,223,208,91,187,990,589,497,172,125,481,198,41,48,49,171,94,152,252,48,208,102,38,12,154,45,4,58,108,11,5,44,20,41,24,59,23,84,22,18,48,251,6,24,35,80,71,10,2,11,36,9,12,98,25,2,60,32,200,11,23,61,44,,11,,18,27,9,1,58,18,14,10,26,16,7,6,63,87,51,10,14,16,15,14,19,3,33,44,73,10,1,15,37,32,5,3,19,12,3,4,21,36,4,22,4,16,37,13,6,7,10,12,,25,1,8,21,8,23,4,3,,2,4,6,1,,11,1,5,3,30,9,,25,24,,1,6,8,4,2,23,3,5,,4,7,18,2,3,12,13,1,6,9,13,5,1,6,10,2,13,8,2,9,5,4,2,,9,13,1,3,3,11,,5,2,7,,2,15,4,3,14,2,7,9,11,3,9,4,1,4,1,8,9,6,5,3,1,8,13,6,1,6,14,1,2,4,3,,1,3,3,7,,3,,3,3,2,,4,1,,3,2,1,1,2,1,1,5,8,1,4,,3,1,6,1,,1,1,4,10,9,4,1,,2,3,,1,,7,6,1,5,2,5,7,1,,1,1,1,1,1,2,2,2,1,,,6,,2,2,,,3,,3,2,2,1,1,1,4,1,1,5,,,1,1,3,1,2,2,2,1,2,2,3,1,,1,,1,4,,1,,1,,1,1,,1,,1,1,1,2,,,1,1,,1,,,1,,,,,,1,,1,1,,1,,1,1,,,,,1,1,,,,1,,,,1,,1,,,,,,1,,,,,,1,,,,,1,,,,1,,,,,,1,,,,,,1,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`11111144555667888899aeeulaleeatniooiroersrteesdspemsestuslisntsnqpttaaedacvr,atnaiearicitmsmtr'elurinacioptlssulctrceqproeinitbomrve,queepnuauas,urhdoetalv,'dfeoctolnenn,rvcsmmo,ucped,tmrapsdtsri,ndoclfbngcogofsldbpa'gnahjnvvdlrsbncrrsop,qoivaelmm'hauiahnu;uf-bb,'itiumpifs.udberdtgotfvaalleueumhmfo''nbsngio,'rh'rglr'd',acrfol,uitnunludv,fbntulsly,csbgmju-,seadso-hcsyefhoiltmnuvp;lvghdya''i,fdhilonorhhyxhh,ijteqsnmitx,-gplux;xpp;f'nsryluid1h'dg-x1x;mbj'adcsxccadn1aypjnhlg1z'z;fjrg'istxdhx'ygr-bvgvdhx11xo-1p.ctvxirp-1i/v1ynsj1r1uyydv1tzio;gx'.1c1;1mux;xzz'1;hopvxz1ccj,-jmrxxnt,//lmyz1;cdejxyav;bhjmppu;cdoz;;cxbly/bfg/depffotybg-puvvz;;fghhxyyy-///ghmx/bcy.jmzzllvz/bmfhz-//bdel1bdffggrtvyyy-./jr,-/9fjmpz//cfu'-..cdsvxx--9etxxzzz--...../19;abfghjjpsvvyyz'./99999;;;gqqxyz'--....1abdegmsz'.../000199bbcfghjjkkmoopwyyz,--../013399abcdefgijkkkmmmnnppqqqqruxzz'',-....../000000011233466677889;beeefffhhijjkkkmmnnopppqqqstuuvwwxyyyz`,`13568959167230257818ttleesssdeeeetsnsrreeiicaisnrpnderdssislalaieusula,ndeineinrr,mcalaareuialniaiuuspnreipncpaumotufis,mut,itenrdnnd',qveurnlomltpruabmmrrsleiovrcdtt.odccultslpqniaxipqamgnoa,bv.almit,nupaslecrqotatbtrcfmu.ecrm.vnnorofgoia,dlugcdtsuxoovsmdeutlirtucbp.ml-ag.clt1gvvno.ut,hv.jp;m,nulbvihl,bsmhmrhimqihfccpoqpbefgufffvqffbosrmsg;hlydnnd1voosvej.hy,hxo1,ja-ct.;pgcq-yciqa,vpi.aeqvodbgyu;j;,ludzpfbaj/o-y.v1sb-udb;rcmyglsb1;ye-g1bccxflildcmgomgjhc/pv.-.j.;rpr-q;.evflpgtztdhzhegeaopm1tcggm-.osjq;um,,b-vbjjmatzdziszxir-ljgtj,a/m/qodfy'qfpsvb1u'gnphndayqdhdf;qlhne;/nt/zg.ex-c1oag;yyim1.umggy.byt/qzejq1vgzdq,q;rz0v,x-yz.crf/opsnvdbdo1,ovhipsz;qjchhllchbr/1-tobjhfc'fmyx'judyvy-qxxh.bfd/lp'yma'bnp;ujny.z'cepj10q/ygpoz0,;/gqsvcdsuvtblbkp;v-bd-';b1hijovaentu-hrffh.q.qbj-fith/z/2yxk,zjqrhdepg,i-q-1py,oinz/11l;jy-.fgmuq,,j.vz;z08pj'jels/1f0xhzcmqr00'af-.1,012;anb.clnors'yaams.;j.j,.m2f34k/fzkx0qv,.r0vkwk/jkgjp9'kwfci-'0x;`],`-2,,,,1,-2,2,,,,,,,,,,-1,1,,,-10439,2880,1458,1112,46,57,121,28,639,181,1,35,278,12,51,169,16,56,162,68,75,65,33,22,8,49,26,1,17,65,78,6,8,4,88,45,10,1,25,6,3,9,1,14,27,36,5,41,10,41,2,90,90,4,55,1,74,12,5,7,22,23,20,26,24,18,9,16,7,10,10,30,24,15,9,34,6,24,6,22,2,31,9,35,18,18,2,19,7,9,15,9,1,23,1,1,10,9,9,5,5,7,20,3,4,6,1,2,5,29,3,14,3,12,11,9,12,1,10,6,6,5,8,6,5,16,10,9,4,15,12,6,5,4,8,23,19,31,8,1,2,1,6,11,25,,1,30,20,4,2,1,2,7,22,5,,9,7,10,10,12,9,4,,5,,7,1,1,1,1,4,1,1,11,3,6,6,6,2,2,12,,3,4,9,5,4,15,5,6,1,1,2,3,1,7,3,12,9,4,6,8,4,3,1,,,3,5,1,,3,1,3,2,1,1,14,6,3,1,,1,3,2,5,1,2,16,1,5,2,5,2,1,7,2,2,,8,5,1,,2,7,13,2,5,7,8,1,3,3,4,2,8,7,9,1,4,2,4,5,,1,,,1,2,2,2,1,1,1,,1,1,3,4,1,11,1,3,1,,,1,2,1,3,3,,2,,1,2,1,1,3,1,1,2,2,,1,4,3,1,2,3,2,4,2,1,1,,3,1,2,2,4,3,4,,2,9,5,2,,1,1,1,1,,1,5,2,1,3,,,3,1,4,2,1,,4,1,2,1,2,,4,1,,,1,2,1,,7,2,1,2,,2,2,1,,1,,4,,1,1,3,1,2,,1,,1,4,4,7,2,,2,,2,1,,4,1,2,,,1,,,,1,,,1,,1,1,3,,1,,,1,,4,,2,1,1,,1,1,,1,,1,1,1,1,1,,2,1,,1,,,1,1,2,,1,1,,1,1,1,,1,,5,1,,1,,1,,1,,1,2,,,,,1,1,,1,,2,,1,,,1,,1,,,1,1,,1,1,,,2,,,,1,1,,1,1,,,1,1,1,1,1,,1,1,,1,,,,1,,1,,,1,,1,,,1,,,1,1,,1,,,,1,,1,,1,,2,,,,,,1,1,,,,1,,,,,,,2,,1,,,,,,,1,,,,,,,,1,,1,,,,,,,,1,,,,,1,,,,1,,,1,,,,1,,,,1,,,,,1,,1,,,,,,1,1,,,,,,,,,1,,,,,,,,1,,,,1,,,,,1,,,,1,,,1,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`1111111589eeastioereeneaeeutassusletailitdetrnipsrranstl,nannsuimvoolisesnsatuiurnndeluercr,mtatoematrciprlp,tdocinul,rcuar,lidndoissuicdev,dulssemlulmniuluaepe'orcoalms'uerotdnce,cstbfullpnntaouli,pora'dqcmabpmphvivntfe.aesrvdollf'qpbcvpghi'h,hsicdlr.msdglnfmtnvgcc.hdm'nijscfigrsbhuumotgqqhrebuo;fbbpptlgu;'cdaonrdsbhbostbcr.xrya,dvde1iqttenptdiruojndee'cpui,-bo;anxivmuofqp'f'x'-tgc.oodjlfoemaqfyzlva.fnfy1;elbigihrmxa'radrc'1pp'fjjlmvvg.gx.yalnimxhqhjov.-;cpvgsiora.1hquhr'u-1pdmt1hh'-unp-n,1bjxdimst1glgl-qs/bc-;,ahjnybcxj',.b.qxsdmz;gnzm;bjpy,.fv'..xgijtintm.s-.b'hpubrxey/aevmmst.douu,oqvapcjqy',co-dhnx/1ggvxadfgpryy..1gt/cxz/-rvzcou-flsy/ffqcdjj',/ahlpvy-cchv;jmpx--1dggyybfgv,.bimx11befyz',fhjjptvy/glrsybdf,fxx1tv01;hqvyzhz-pvxyyz,./hqxz/1;;fgmz',../;bcfosuzz'1lpvyyyzgghz'-;;jjmz/cdeqrxz--//011fgjqtuyz-99;bhjmvxxyzz'-00199;;bcfghijjlnpxz''-//012899;aabbfgkklnpqqrstvvwxz,---..//0000012399;aadeehhjkmmoqqruxxyzz,,,---...../////000000112222333344455556666778999;;;;bbcddeeeffghhhijkkkkllllmnnnnnooprssssttuuvwwxxyyzzz`,`1235679015eaeeeeeoeiuelarnltitaeoesaosstnsdutlasnsansulreirarrsdttaitistltisoaliindlpndcntousiurs'e,sdrrtlcrodtrsnoupaumrlrtapeuc,,cptoenmslanm'd,iuoiapucd,tbihancntc,nmtpv,l'pmiqnpvpntqlgn,cchumvc'edpdliiar.sddaee.rv,s.emfbvlrobfielltdacnamrtir,qvm..icfusofrlm.ielullo,oqvrqqmfdmhaivfu.vienmqgd.hleiuumb'tbtpob-c''v.eslpg.rcgcehtprxud-e;sqfjhvhfbbgqnbg1xs,,h'vl,mabgagygjfntoclmouijrfm1g,tqub;.1,aeohxvac;dvieyjcy,jdxqu;i;f-fzbohpf,aq-p,dapcidx';1xotuubivnouu.fooj1;1qsuca1p-v;ml..v;anogr'jqsyh'.erqhbxg.u1lx,ryegbencg,s-oqhsvnpqobol;hfa'.xemohdysmuogdhtnm/l1-/xh,z.jmhgg-bjp/nizzc;1--rj//zs-fhjxgm.axfyzay.zdunpv.cy'-g;z,rnvtf/l''u.-/plxjydby1uo.pm;;bu,ya/f/bblo1jq-icj-qntrz1qdivh;mb'fz-bhp;9xcnqjghop'yvm'bzy/py1qxyhmmz;ech1dqq,vm;j1f'-idgt;-.dnscm;hxt-g/fhr--vy9x'..x01z.ghh-/-rjvbj/g/bs//0y0vccxcmadvfjf;90;jgemvjxy'f,xbsv;bosjal-sz01xy0,x20zgf'y1jrcqm,irf9xpx'z,n9kkpzk00/jtyp-hpq9ypx'npqufjanu.kw83k/jjp0y'bv999j1-g2wzfjz-123;bdfgq.ijltvbgadov'otu,.e,.;i,.eu'ud,stdpqx19w09568/z''0z61;ost348kz4578w0x06238k457k0hs/;/99qx`],`-1,-1,1,-1,1,-2,2,,,,-13615,6751,489,519,31,725,21,256,233,352,211,313,193,64,115,61,24,44,48,197,40,16,109,30,34,14,8,96,20,22,,9,15,44,41,36,4,22,12,71,6,81,56,19,50,10,11,4,6,11,29,1,9,27,3,4,27,5,52,18,12,12,4,5,2,33,8,7,13,11,36,58,9,28,15,6,17,4,7,4,18,12,26,3,5,5,8,12,1,10,19,11,2,16,2,5,13,1,38,4,3,3,1,1,23,16,11,9,5,9,15,52,9,15,8,40,7,1,4,11,2,16,10,,4,4,17,13,9,34,5,1,6,3,9,35,20,3,13,1,4,,4,4,2,4,18,3,8,12,1,17,9,8,1,9,4,1,,3,10,1,9,8,,5,2,7,4,4,7,8,18,1,3,,23,14,4,9,8,,3,,11,5,3,4,1,3,3,4,1,2,,10,,1,1,2,5,5,1,6,5,5,5,2,4,1,15,1,4,5,13,2,2,,7,1,6,23,7,3,11,1,3,3,7,1,4,3,,9,5,3,1,4,,5,4,4,,,5,,3,,4,,1,1,1,2,14,,1,3,3,4,1,,2,,3,1,,,5,,1,1,7,,3,1,4,,1,8,1,1,,1,3,,1,2,3,2,3,,4,6,4,6,1,1,2,,2,1,2,1,2,1,,1,,4,2,,2,5,1,3,1,2,2,,3,4,,,2,8,2,,1,2,5,3,2,3,1,3,1,1,,2,1,1,3,2,,1,1,,2,2,2,2,,3,2,,,,5,4,1,,2,1,,2,1,3,5,1,1,,,2,1,1,,,1,,1,1,,1,1,3,1,1,1,1,1,,1,1,,,2,,3,,,2,2,1,1,1,3,,1,,2,1,1,1,1,,1,1,,,,2,,,1,1,2,3,1,2,1,,,2,,1,,,1,,1,2,,1,,,1,1,1,,,,,2,,1,,,3,2,1,,,,2,,1,,1,,,1,,,2,,,1,,1,3,1,1,2,1,,,,1,1,1,,1,,1,1,,2,1,1,,,1,,,1,,1,1,,,,,1,,,1,1,,,,1,2,,1,1,,,1,,,,1,1,,,,1,1,,,,3,,,,1,,,,1,,1,3,3,,1,,,1,,1,,1,,1,1,,2,,,,1,1,,,1,1,,,,1,1,,1,1,,1,,,,1,1,,,1,,,1,,1,,,2,,,1,,,,,,,,1,,,,,1,1,,,1,1,,,,1,,,1,,,,,1,,,,1,,,,1,,,,,,,,,1,,,,,1,,,,,1,,,,,,,,1,,,,1,,,,,,1,,,,,,1,1,,,,,,,,,,1,,,,,,1,,,1,,,,1,,,1,,,,,,,,1,,1,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`89eeieenuasretleeeeaaetsacolnissaaasusslsrnntsadrtiridoelaatupistuemrrniulinuoutiorirnulniordtnhunloeluctiqetopldaooprei.ala'ole'pcfrsbvmnclssa,euamcicucdtrd,,m,l'dt,.mslmdtpntgelioi,ocm,md,inenounpid'cmtluneutmsplmt-leao,s.pucodarmvarpsqrefgth,cprvh.qivgidsqoep'bslrdlavnfvnmpqgudv''mulbubcbjc'amfo.dedsqrvl,mgst.bbhuv.tdfotfndseuvh.ajrhxfnfjhjnqvpo,'uhbrbg'aoxnhiobmpftcn.lefafiibxpd-guxfq;qhrys,.gudc,rovci1;eg'cgbiqb'erhimcop.lagmp,dmgsdpqxtvaao'j-ytzartxhlp''1oy'qibvdox1;ers1cuyinx.hvjqb;glqu'cmqj,stn,ax'cg1psamnxcnmtv;fyh.ru'x1qsyy1unqrtjo;fi-ccd,;dozefq/yg.bjljmmohh1bmpr-..nuzstv,-achvyfv'.1hzd,-fgsxy'1giqyh,be-/bfpuyz-cglbb-abdforv;lpvy''-qv,-po,1bdnp/;j,hipy'--/1hfrvxxz.cgjmy--.g/;cfqru/bhmz/dil1bhx-1xz--.fnp'vvz./fgpvxy,/;;qqvxjjqvyz'';fgmty,-fgltx;ggjps//01bhhimqxy',..1dfjxyz-bgijqvxyz'abcdjlmruvyyz/9;fpz99;;bbchvxxzzz'-019;eggoqqxyyzz--//0119;cgpuzz.00129;;bfhyzz-.09deffghhhntwyz--./0000011139999;;eeeefghjjjkllmmnnstyyyz'',---.....///////00000111222223333456667889999999;;;aaaabbbccddeeeffghhiijjjkkkkkkklllnnqqrrrsssttvwwxxxyyzzzz`,`07eaetueeeeeneeoisrtslsaieeaaauilnrlarsotsutnnaenunauaidsduaoetolumeitostrinrsiilalorintsrluorreslinculatdlpodaniortio,,lplceud'itiedceesdtpmd,iv'mis'rdund,uenaucrrmse,p,nl,s'ce.mc,mroltlusa.pq,ppmrptanlpvcch,'r,ufdvehbvcmvalmomc..oiqco'dpfad.it,d'aaotqnsvhbq.gnntfbm''gu.t,vm,sthplouhv.afrdseclb.rqudy,hnqrqpcaghi,is.s'fb,'bibm.xbtlnfsvrelqsunifcdmyotqtdhcis;vugubgobqcqphmg;nhu;fuacgslgideirogaqccuxqm,bb..htl-nmbrn1alpj;dgph1.hy1o'h'fq,-v-ps;o'-hcalexujxgn,jpdvl;ibj-.g.fles1fyu';njytphmouh,p;mjfg1v'vj-1dyrgf.nvxzv;mqj;jpepuct1--oi,;rts1-f-1njr.xpvxxhu;/izmot,cdg,1rfg-.maqxbjqqsx/e1ycfi/;p;do-hrpqs-bthmzcs,rq/bovg;//l1bgylnd-hxvx,xmjgzyxa-1bp.yriqya;x.mpy/yemdx'zf.qcnmof;/v'vlv1'ljmmujbiojv.zzpbj-ou1y/'fzf.cqa1vbqz/j'zr.ny;'hdcjadn-zfpmt;yvd'zhf1//hqb1gzzhtfv.x/rstd-;b9yggq1-/f,z'pbb.f'y0-hjxfm;0/z/v0z991;yyonc-jfst'.yz/1/,y'-qxxu.mb9-x0/1.'g,hgo'hahyify/z0cpgesgaajvjzy-tv;xld98/kj-/g90e/x-zyy'imrvjqvielrupq45kwx9x;bhs390904991jxb/0zhjy-1239,.cdfqvcfhno-;bcoruvanrupleiti'd',fghoy-xy367909k098k0269j09k8w1cq,cdimoq56k360x05802w369;t-;j9z1;gj`],`-1,,-8476,3142,202,267,60,3,18,46,76,5,268,3,78,113,60,172,30,358,116,87,134,71,80,11,17,49,108,178,11,18,58,18,67,97,42,46,49,1,25,4,9,12,,7,10,33,22,30,34,34,25,16,18,32,13,19,3,19,6,30,7,9,21,10,8,4,9,6,32,19,20,3,19,15,41,13,15,10,5,3,22,8,,40,2,9,1,2,6,4,37,6,9,17,1,3,25,5,21,22,,40,13,22,6,3,20,9,5,36,5,50,24,30,1,3,15,26,17,4,6,8,4,19,3,10,5,12,3,23,8,21,5,1,16,,3,21,6,3,4,10,6,,14,,3,1,5,5,4,6,14,2,9,7,5,3,1,1,3,4,12,6,14,9,3,2,7,3,5,4,33,1,10,5,6,4,1,1,1,7,14,8,13,4,1,3,5,5,13,,1,2,7,,2,3,1,,2,,12,2,15,1,6,1,1,1,21,1,10,,2,4,6,3,8,1,7,3,1,3,2,2,1,5,2,3,10,1,6,1,4,2,2,3,3,,6,8,3,,3,4,,4,2,2,1,1,1,1,1,,1,1,1,,1,1,,9,,1,1,4,1,1,2,,1,1,3,,11,1,2,,1,7,,2,1,2,2,1,,1,,3,2,2,,2,2,1,4,5,9,1,4,2,,3,6,,1,,,4,1,1,1,1,1,1,,2,1,,,3,,2,1,1,1,4,1,2,,,,1,,1,,2,2,1,1,,3,,1,1,2,3,2,11,3,2,5,1,1,,,,2,1,2,,1,,2,1,,2,1,1,1,1,1,3,1,1,,1,,1,1,2,1,3,,1,,1,,1,,,1,2,,,,1,2,1,1,1,,1,1,2,1,,,1,2,,1,,,1,2,,,1,,2,1,3,,1,,1,,,,3,1,,1,,1,,,1,1,4,1,1,,1,,4,1,1,,2,,,,1,,1,2,,,2,1,2,,1,1,,2,,,1,1,,,,1,,,,1,,,1,,,2,,1,2,,,,1,2,1,,,1,1,1,,1,3,,,1,,1,1,,,1,,,,1,,1,,,1,,,1,1,,,1,,2,1,,,1,1,,1,,,,1,1,1,,,1,,,,1,,,,,2,,1,1,,1,1,,,,1,2,,,1,,1,,,,,1,,,,,,1,,,1,,,1,,,,1,,1,,,,,1,1,,,,,,,1,,,,,,1,1,,,1,,,,,,,,1,,,,1,,2,,,,,,,,1,,,,,1,,,,1,1,,,1,1,,,,,,1,,,1,,,,,1,,,,,,1,,,,,,1,,,,,,1,,,,1,,,,,,,1,,,,,1,,,,1,,,,1,,,,1,,,,,,1,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":1.9150665670723668,"LSB":.7867217364559076,"FSB":.12885012522518563,"HSB":3.1141526429104966,"SFS":5.421471299111083,"LSS":1.0799967696718333,"FSS":.5749695714623579,"HSS":5.05387725906655,"RED":4.844771194702261,"RED-WEAK":.922518271543693,"RED-SFS":.9577057747884423,"RED-NML":2.7642379598170246,"ALT-SFS":3.6577698045074616,"2RL-SFB":8.918157328518607,"3RL-SFB":2.253153896294929,"FLW":65.2142688209879,"HLD":6.81470661705368,"FLD":30.23136979576021,"RLD":24.172803824028016,"POH":5.794098157612618},"iqrs":{"SFB":.6806098686234019,"LSB":.8717430467067973,"FSB":.22408717430467065,"HSB":1.4910584823586275,"SFS":.9125677071015303,"LSS":.990153267534625,"FSS":.4337869252467451,"HSS":1.8681103157068941,"RED":3.3947287966450737,"RED-WEAK":.3296665263012165,"RED-SFS":.954677342132132,"RED-NML":2.082407978910572,"ALT-SFS":1.0198607497822416,"2RL-SFB":2.2026800186897564,"3RL-SFB":2.542441320512007,"FLW":3.405111994323846,"HLD":11.087181246232213,"FLD":14.978898667138775,"RLD":8.972571934089384,"POH":4.177852480528272}}},"words":layoutAnalysisCorpusTable(`de la et il le les elle un des en se une qui dans qu sa son sur du lui que au ne était pas pour comme avait on ses par tout plus vous est ce avec je mais emma si même charles bien ils où puis dit madame deux sans quand cette aux bovary là sous ou tu autre quelque tous leur ces donc homais faire alors peu être encore fut moi vers fit rien jusqu nous léon tête chez leurs après contre fois ah yeux rodolphe trois entre ai car enfin femme toujours devant temps point voir homme chose autres dont disait jour étaient mère toutes cependant grand porte faisait me fait non avoir bas fort toute pharmacien coup bras reprit cela avaient main voix loin soir place près air aussi mains petite maison allait quelques eut heures peut ailleurs autour trop mon répondit jamais long amour bonne jours été terre ma elles monde père chambre eau vie bout dire eût pauvre votre heure mit semblait venait tandis ainsi chaque lheureux oui derrière moins yonville cœur oh or bon grands petit sont maintenant tant demanda doute rouen souvent quatre apothicaire nuit aller comment dessus ni suis eux jeune monsieur table aurait eh figure grande personne pourquoi fallait fond seul milieu regardait robe côté dès entendait pourtant prit voyait beaucoup bruit cet effet enfant argent choses haut pendant noir pouvait quelquefois reste vent vite église petits six trouvait depuis doigts lorsqu quel ayant ensuite femmes francs longue parut peine peur quoi félicité lit mille restait afin ciel demi fenêtre médecin serait te tenait alla autrefois bord faut salle soleil toi dîner lèvres matin portait savait sentait abord avant dieu mal presque sais voilà aperçut pied prenait prendre route écria beau nos rouault rouge tard vint ans as belle bois chercher bouche mari papier passait rue va binet cheval jardin justin lendemain mieux quelle seule allons bleu campagne cause devait nom pieds pâle ton venir voulut blanche chapeau cheveux clerc feu fût mois moment poitrine travers trouva âme bientôt continuait debout face genoux gros idée lefrançois lettre parmi partir première présent tomber très êtes bonheur coin cuisine garçon plein voulu ajouta arrêta assez continuellement curé côte doucement eu fille large ombre sorte celle chevaux dos droit fils parler pharmacie pleine pris saint village visage épaule cours davantage entra existence gens hommes lettres passer quelqu resta taille tour ça épaules blanc cheminée demandait déjà es façon fleurs manière maître part plusieurs souvenir tuvache vrai vue arbres besoin cinq enfants front importe mur noirs notre rire ami arriva feuilles garde hippolyte lorsque messieurs mot mots paris passé poussait voulait étant billets commençait corps ensemble entendre esprit malade mettait mettre murs plaisir revint ville avez escalier force gauche grandes lumière malgré mêmes nouveau parlait passa passant pensait savoir seulement sortit verre vieux vit vu œil aime arrivait aussitôt berthe bournisien celui cour domestique faisant foule geste habitude hasard tenir tostes uns voiture adieu aurais canivet ceux couleur docteur droite fenêtres hirondelle immobile lentement lion lune parfois partie peau pensée regard rivière répliqua sourire surtout ta velours vingt basse café dame entendit froid leva montait musique pays pleins poussa pouvoir puisque savez selon silence soie sûr tapis voyage attendait bertaux bonhomme bonnet boutique cou coups croire dehors dents descendait donnait ecclésiastique idées laissait levait marchait mes mouvement parti paupières premier quant répétait sang semaine vieille affaires appartement appelait auberge boîte calme compagnie courut cria croix famille fauteuil fin habit histoire honneur huit laissa livre longs longtemps marchand maîtresse mort nourrice ont oreille oreilles ouvrait ouvrit perdait plutôt pu rideaux santé sortir triste aimait allaient apercevait aucun chemin ci dames dernière donner ferme guère herbe jeta journée lieu mariage menton mesure muraille paroles pensa petites pièce poche portant poussière rouges répondait sortait telle tendresse trouver vivement vivre carreaux cidre clair connaissait continua contraire cri doux extraordinaire fallut faudrait ici larmes ligne longues maisons meubles midi notaire nouvelle quantité regarda regarder revenait rues semblaient sentiment seuil tort tournait vague venu vos écoutait étude cent chaise commode dernier descendit envie envoyait finit grosses horizon jambe livres moyen odeur parce pauvres personnes premiers prise rappela roses sentir sentit sera sommes suite toilette tournant veux bottes cabinet cents couvert dessous dimanche doit entrait exemple faisaient fer fortune glace grosse jetait lestiboudois mademoiselle manger minutes mis nez orgueil ouverte paille paraissait parole perdue phrase portes rappelait religion rendre retira servante soit tombait tourna traînait vais ventre apercevoir apportait assis auprès avais baiser beaux blanches bond bourgeois chevelure château croyait crut demain devenait douce entrer espoir fini fussent hivert hôtel mangeait marchant ménage ordre ouvrir pantoufles passion pluie plume prairie prenant propos quart quinze quoiqu regardant reprenait reçu signe société tas veille visites écrivit année avança baisers barrière belles chacun cinquante colère comprenait conseiller considérait conversation descendre disant domestiques drap délicatement forme gants gouttes hiver jaune journal larges lire marcher morceaux mourir neige percepteur phrases porter possible pût regards retourna revoir semble souliers tantôt tenant théâtre tiens tomba tranquillement vendre étais aise armoire asseoir boire bonnes bons but casquette chaleur chasse complètement coton courage court couvent croyant cuir dormait dormir faites faute furent halles interrompit joie laisse laisser linge malades manquait marche minute mouchoir murmure neuf noire occasion ouvrage parle payer plat quarante rentra riant répéta soi soupira spectacle suivre tel tristesse trouvaient vaubyessard vide vinçart voyageurs époux étalait état étoiles amant arriver arrêtait aucune avenir bal banc barbe billard boulanger branches bête causer chaises cherchant classe clef comprendre coude courir cuivre côtés delà devoir diable dix doigt douceur douleur durant désir endroit entière environ habits heureuse langue levant leçons lignes lors lut manteau mer monta morceau mémoire nouvelles observations penchait pendule perdu plats pleurant pointe poussant poêle premières prêtre put question raison recommença rendez rentrait revenir rose sable sabots salon sentier serrait service sucre suivait tempérament toile tremblait vas vert vertu vicomte vierge vis échappait acheta aimé alentour ange apercevant appuyant assise atmosphère aujourd bandes billet bleue bouquets boutons brave bureau cesse chaud cherchait châle cimetière connaître conscience conseils corridor`,`-4439,1049,578,243,202,90,150,396,93,83,187,196,23,10,176,105,25,7,15,6,6,39,55,7,3,24,4,4,51,5,47,12,11,14,8,1,46,35,15,46,44,4,7,1,5,18,32,1,23,7,,2,1,8,6,15,3,1,,1,9,7,3,2,1,3,1,1,1,2,10,2,6,1,1,,1,,2,1,2,1,1,2,1,1,,1,1,1,2,,,2,2,5,1,1,1,1,2,1,1,2,,,2,,2,,,1,,1,1,1,,,1,2,1,3,,1,2,,1,1,,1,,2,2,,1,1,1,,1,,,1,,,1,,1,,1,,,,1,1,1,,,1,,,1,,,,,1,,,,1,1,,,,1,,,1,,,1,,,,1,,1,,,,1,1,,1,,,,,1,,,,1,,,,,,1,,,1,,,1,,,,,,1,,,,,1,,,,1,,,,,,,1,,,1,,,,1,,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,1,,,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,`)};
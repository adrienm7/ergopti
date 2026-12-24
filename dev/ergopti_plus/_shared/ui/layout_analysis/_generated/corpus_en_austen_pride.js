function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`en_austen_pride`]={"chars":layoutAnalysisCorpusTable([`0123456789 etaonihsrdlumcyfwg,pb.vkI“”M;-B_zTxLEH’CWqADjS?!YJ:NPGO[]RFXKVU()‘*/ê^{}à·é&Zâœ`],`-13,-70,40,7,-33,46,-3,5,-37,5,-123054,51350,23331,5215,1394,2436,2216,2328,444,592,11204,436,6406,2161,117,580,440,395,1701,512,1405,67,1924,513,2684,324,1013,32,103,80,344,246,18,127,60,21,45,18,30,34,9,88,15,35,28,5,31,71,54,81,6,59,10,4,38,19,11,,20,17,44,15,35,35,1,,6,6,,10,4,,,,2,,1,,,`),"bigrams":layoutAnalysisCorpusTable([`11111111112222222222333333333344444444455555666666677777778888889999999eh t edtis ,a  rnry  ehooao netina i thva.fonosbs  elntlnheml  gacowe suehdca liowlfwc rs  dreIsauurymos muieipwelnargta;ii nis ueeapcrsiaogrmrclmatleaofdMeuksoubpwptthy.rwie is pnduravfbfnf tiatenmitmmTbspr ei’Ezldqgogekbr”nfarn gooct tga c-  ygdr  kwnuucfa  Dp,hkdr“Hdulno cefnumBvyo_oacseccCe SBMBiJm!prbbWxyg luYIn?mirumltudvl gl djhnprWodrLm?kyjeb Lpi:spALyCndhyInrxty[bog d exl“ sgjCs,fhfpsNrer“dlswbgrr“ M“yIbfoWewlokLtGdzkoscez“dnNtHIeOeguwHLn -Mh !dr“-Pl Kehot“os_mnnpxxaetYyF_“st“xCHwEd DGMOrH“AA T_dnilAHPRTmshruSuy.Agt-RahIl-ensABFhnDhlnszX_krynt“-Imty“_ef’_ffgAgkw“-dsyy-r-Pees“4gpstz]_no“LP[_su“-y_“Bcln AS“dl :FSdhmosS__t--EXx“--GIRVacglstPag)ISyilmn-AV_dgy--mrw  GM__dekkl“  LVX_dhkmn“ -DKaknrs“Ogklmnp.;BISXXhltw“EPT_c““-TTU_achnopyz’“ IIU_ouuwx““LNhmoo“  **--/JJWWabhhu“ !AABCS_fhmtuvwyê’-.AAFIIMNOPabmmsy“““(),---;ACDDEEJORSST___abdfhhiloorvwyy ACCCFGGNRST____ailossuuwy’“  ((-?AAEEHILLMMNPRTTW^___beggghpwwyz{à““” !(---.AADEEEEGGHIIIIILLLNNOORRRRRSSUVWY____acdffgkkklnoopuwwxxy}‘‘‘’’““  ((,-----...ABCDDEEEEEFHIIJKKLMNNOOOOOOOOPRRRRSSTTTTUUWWY___abbcddfgkkkopprsstuwwwx‘‘‘’’’’“““““”    !&(((((((((),------..0000023445666668?AAAAAABBBBBCCCDDEEEEEFFGGHHIJKKLNNNNOOOOOPPPPRRSSSSSSTTTTUVYZ[___________aaabbccddffhhiiiijkkklnnppppppqrstttuuuuuvwxxxxxxxy}·âééœ‘‘‘‘‘‘‘‘‘’““”`,`01234567890123456789012345678901234567834679013678902567891345790345678 ethar  n h nwse    onaunt iddosgsbtmeier  fereetcfsetilo aeind lotalphrtoeedeyomi ohhliirIise s stooawoy ll,meecdciahab cegsruMnvmvrtyadmoeto.aaiytoycse,ri e,lclooa,rt,”, g.uv.Bliogdgiruinavyzpux,paluyhyppcLffslafaurpap on yfkra“idvi.ksouCy-EH.l.lTDnn.apktfW_ai”,iymIeseulkSuwuki,easb iwrcgclo;Ahuiibas tuaripe,Jtdotv”mkgm.,wbrokjssqueuf fhcdvab htuqjGosp ;unydau;ril;;c;;Is,uPlYht.YNl.ohm-,.lyfo’opTgwwrinhkWFyA’nt.ge_,vasicavz,ekq’yMm:efif?hkb,sou]KaamO”-wOtemRi-y.nHy’h;jqhai,!mebotty_BeHAlRn1eeen_uNlsXom!’x-PaT Efb;b.if?_ -’ro’b.;sj?!toilxo’p-?eX,.?!!-abI’?mS.by y-;tf;f.bm?g-rh-ih:”_i g,-zw]Cw-Der_]d_Lw_swr ch(uuC_r2-rt:s?;:oIw:dpvI PnooseI..ynn!azm _anugnplr.nf?lcf_!;-VroTawu;a!y3‘IeVd’!y!r_4Iieow_:”hf!l?l”.’-yNc.L-_”kfnoeYsGU“iupo;,_m!’:itF[,Vnf?!?_hEsVDf”_hd*/ /gu*eoao!bdnoVU-Rbaeei?:tê;y-fta”,NdaXmuEuR-h-:r”clma,’ejy”yl IaxuNIpww;HMe ”_?wq”qx”ud)p6hEOr.EHaE aSbcrxh’’)q-yfacJ9]fià-Mc SICEL ^Gui rI{elpm):d’h;c’wlr-Ro-8)wWq‘]gmO.NmpAiTAGST’.OXIiUt.DOYaSmRa..-Wku?dh!s_!-?:b:jbz!?quc LMTTmn‘57mt),CMv’-;}plKEu,JOdseEDLU SA..C .KLORbciGLTu:W,IOTDSHr ?Bv_dv;bjn”_gozm”)v})::t”.AHI,-n”Kprv’]&x·’’ BILbghlnu._ ;DOYk)T01489_,.]t ,._tt’CDGILw.EILUARYAWDFTY·AI L.Or.IyY NSTASarx.AUlCU.ABEHK.HSZBiDWC)1:ADFGRgé”:hj,.!-kt):é” -iwi):b)zœ!-:?fn.j]bdpkvx’”rz!,;fvxyh.PtcâuBCKOWY_vylgu)`],`-2,-1,2,-4,2,-5,5,,-40,41,-1,-2,,4,-1,-1,-2,,2,1,1,-2,,1,-2,2,-1,1,1,-2,1,1,-2,-2,3,-1,1,,,,1,-3,3,,,-1,,,,,1,-1,,,1,-1,,1,-1,1,,-1,1,-37,37,,-38,38,,,,-18077,2983,274,1069,997,1039,313,199,811,600,338,820,503,102,177,220,404,123,71,131,72,343,26,55,46,366,78,62,17,272,228,286,67,53,66,71,7,218,2,130,117,1,54,91,90,36,97,39,82,35,22,1,48,167,113,53,18,22,94,24,65,30,76,110,2,34,102,42,39,24,1,16,9,37,50,20,63,83,23,23,89,5,53,11,30,2,4,21,4,28,68,55,16,21,14,17,2,,19,4,24,11,4,25,4,1,25,11,49,8,22,15,4,1,12,87,11,5,6,4,4,19,19,1,13,2,9,57,2,22,28,12,32,2,3,4,4,9,1,4,9,1,39,2,10,36,11,19,23,12,2,5,3,9,4,64,8,10,10,7,,4,5,11,38,4,5,6,13,7,,3,15,12,8,9,4,1,3,14,1,7,10,9,2,32,10,2,16,3,6,,3,22,1,17,9,5,8,6,2,5,4,3,,3,11,2,8,16,6,2,,18,1,3,2,3,2,7,5,7,7,2,3,2,3,7,1,28,2,10,,7,,1,8,2,4,1,5,3,2,7,6,3,11,4,1,5,3,2,3,11,12,3,11,2,1,2,,,2,4,1,2,3,1,6,8,3,7,2,,4,11,4,4,,1,2,4,,9,1,1,6,6,6,2,1,1,,1,,1,1,9,5,2,1,4,1,2,2,,1,2,2,1,7,3,4,10,4,4,7,2,2,2,1,1,,2,1,,3,1,3,1,2,1,,1,3,,1,4,2,3,1,,6,,7,5,3,2,3,1,4,3,1,3,,5,1,,4,1,,,3,,2,2,1,2,,,1,1,,1,,,1,1,,3,4,,1,,2,,1,1,2,1,1,4,,1,4,,2,,2,,,2,2,,,1,,,4,1,1,,1,1,1,1,,1,5,1,,1,,2,2,,1,,,1,,,2,,2,1,2,,1,1,1,1,,2,1,,,,2,,,1,,,,1,,,,1,1,,2,1,,,,,3,,1,,1,,,,,,,2,,1,1,,1,,,1,,,1,1,,,1,,1,,,,,,1,,1,,1,,,,,1,,1,,,,,,1,1,,,1,1,,1,,,,1,,,,2,,2,,,,1,1,,,,1,,,,,,1,,,,,1,,,1,,,,,,1,,,,1,,,,1,,,,,1,,,,,1,,1,,,,,,1,,,,,,1,,,,,1,,,,,,,1,,1,,1,,,,1,,,,1,,1,,,,,,,,,1,,,,1,,,,,1,1,,,,,,,,,,,,1,,,1,,,,1,,,,1,,,,,,,1,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`11111111111111111111222222222222222222222233333333333333444444444444788 th  h eita ne oan  a  irh   ii,fd toe  enwlyve h  tt eseentlo etioeae v osleuew ou candt hasisb oath,eardchet d grl  n,eees  e emhrttetf heinc r our dyts;btMs  riabcsmeo edeynus obwcrtey  eitifssuota wl Eioaesgdi  uitnoshaz yaebeno oedm eohnnur d.iadonirp eahe al r.aenreT’nh mw pbphy,tooohssnt,his,o wf  andwpiamewoaeorrety es hiehsst s oeeelnsapwdtiro ironyr.nsaitn Dr es    r,asaarecliaerlnknosskksse ,n lt,nhou ainvl.sfdl aagoesmy ahisrmposgosweedamniyisfh ettttIg Mgv fBlcnrenh hdrdloi hmtd Sude  su BataesyrBem wMe,aiootgIi eirvJes ;alrooeygi “e.h ,oykmt cpdnsabynldoss”  ilrmtdpqdieeirseuYtast .ucsu Ccwntdgmoagmnhirtrtcdf  hgprimtinodes eiiywwIdcehlrr a arfflnny  fginoosnnpselrt . .aenrrsnbio cnorelnhjoo ot,lr l ftIchHehipt lmwgn.aarIaprr ,nrs.ad cehrsmoeggnaddoflostnqklWacmpyeihllcrttafmilsyisuweempteiord a bfirsahuLefgtalrboormp aaehoonruano lIityabcdltadLcfimqy agln dfmnnoacfgo gorsmrstIm adraahlmsIalmnsemoro[uuLarseg    deioeefho ydtw emoos artuyyAcdelmtfhnooradensdenntyacefglmt,cistms eeglx,fouaabimoaeimnr acefyehstfltuHbdw drtepuuw nradeelmpr lrrr ,Cgo eeiiw.Cccerllmrru defiru dhs,acehhlmnoorstw ajlmnrrsvvvnyacdewailnossuaanrtubddemny aeiinooru  degiiintveeefipr bcclntMceellmru t  ,deeefis ,innorttw.deilnorabdefglllnortycilrstafllnorsux“beelrvwfkprr Gabennoopsx ceimrs aaccnopstuw“aaacdioostuu.Ldeiiklruuwyllmt ceiiloostttyz ,ehhlnpsv abdimWaaciiirsuu .aagr afhhnnuIadffiikouu bbeiirrw aeefnorttwadghkllnppwaaeghlnoorLdggllnoorst;cfghmnotvvyHIcnnrs ioorrvIahmosty cdfiiinoor Wccceiprrrtuw afgglotww eeeeeghnooo,Iaadehklrss Hcnrsss” djklnnppu;aaeeefffmnoorrst.NabbchhnnooprrtuKceefghlnorruOTcehlruy ;acdgiouuuy     aafhmnntuuv  -aeeeefghhnoprtu aaceegllllorsyy”bdeefikmmnortyy“  Madeefgiillos”CFaddeehiprt“ .accdeiinoprssty  .aadeeehnouux,aabcdiiopppprtw“  GIaehilmmnst !AEHPTbcefgghhklmorrrt“AMTY_abbdegikmmsssww    AIbeefghhhmooppryz--Waacfhklmorrssuw -.PTWaaegghmnorrsttuuuw“  deefglmnnpstt“ ,bcdefhknntuuuu aceelnoopprsssv   ,Seghhhillpssuuuvv“ cdeffjklmoooprttuw“   ,Rceefgiinntuv“-accddfllllmmmtw-?Nabcccdeehilmnnnpprruwx cdeeeeefhlnorrsu,?Aaaddnnnrrrrrrssuuy  Waceeeegimnnoprrrssssuuwy  Baabcdeeeeefggllmmmmoorrrrsssuuu .aaadegijklmnnoorttv  _aabfinnooprrttuuv Ocefggglnnrrssuuw AHIR_bceefhiiinssttt _aaacdeeghiiilnnoprrrttuuwy  IPbccefffggillmnooooprr  -FIW__cdehiilooprrrsssttuuvwxxyyz“  !,.49;Caaaabcdgiiilllnnnorsssttuvvxxyy  .:;H[___abbceeefggkllnnnoooorstw D_aacdeefgilmpprrrsstu aabeeeffhiklllnnprrsww“ aaaacdddegghilmnnnoooprsssttuw““    Laabddddeeefghiimnnnnoooopppprssssuuy“    .ANadeeeghikllnorstuuuuuu” :;I_aaaaabddeglllmnnoooorrssuuuy““  BHadddefgggiiklmmoprrrrrstuwy .EHIIadeeefffgghiklmnnnpprrssttttww !.;D__aabcccdddeefffgiiiilmmmnnnopprrssstttuuy ;FITabceeefhhiillnnooprrssuux   -?Waabdddeeffgghhiijlmnnnoopprrrtttuuvwxy““    ,-?CPP___bddddeeeeeehiiiillmnnnnnoorrrsstuuuuv”    !.aaaaddddeeeeeiiiimmmnnnnooprrttttuuuuuwx“   ,-.:;II__bddddeefghillmmnnnnnnoorrrssssssuuuwwwxy    !,-:Ibccdeeeffghhiiimnnnnoosstttuuuxx    ,----:_abcddeeeeegkkllmmnnnoooopprrrrssstuuuwy      -:SS_aaaccdeeeffffgghhiikklmmnnnnnnoooprrrrrrrstuuuuuwx““       !--?AHVWX__aaaaaabbeeeeeeeeefggghhhiiikkkmnnnoooprrsssttuuvwyz’“      -::;IKNPX__aaaabccddeeeeeeffghiiikmnnnooooooooopppprrsstuuuuuuux“      !!-;?BGIIO_aabcddeeeeeeeffggghiiklllmmmmnnnoooppprrrrrrssuuwwwwz’     !!!----CDISV___aaaccddddeeeeggghhhiiiijkklllllllmmmnnnooooooprrrrrrsttuuuuuwxyzz“““”     !---;CCDENORTUXY_aaaabbcccccddeeeeeeeffgggghhiiiiiiillllllmmnnnnnnoooooppppprrrrrrrrrssssttttuuuvvvvwwy“““    DGLOSSVWabbccccdddeeefgggggghhhhiiiiiikkllllllmmmnnnnnnoooppprrrrssssssttttuuuuwyyy’“““         !!-:?CIILMNRSXX__abcceeeeeeeeffgghhhhiiiikkllllllllmmmmmnnnnnooooopprrrrsssttttttuuuuvxyyyzzz““““““”      ,,,-----./?DIJPSVWaaaaaaaabccccddddeeeeeefgghhhiiiiiiiikkkmmmnnnnnnoooooooopppprrrrsssssssttttttuuuuwwwwwyy“““            !!!------?AAACCHHLMO__aaaabbbbcccccdddeeeeeeffffffgggggghhhhhhhhiiiiiikkkkklllllllllmmmmmnnnnnoooooooooorrrrrrrrrrsssssssssssttttttttuuuuuvvwwyyyzê’““““”            !,,,------.;;?AAIKLOPSTXX____aaaaaaaabbbbbccdddeeeeeeeeffffggghhhiiiiiiiiijkllllmmmnnnnnnnnnnooooooooopppprrrssssttuuuuvvvwwwwwxx“““““““”             !,----------...;??AAEIIJLLNNOPPSX___aaaaaaabbbbcccccdddeeeeeeeeefffffffffggghhhhiiiiiiiiiiijkklllllmmmnnnnnnnnnnnnnnnoooooooooppprrrrrrrrrrsssssssstttttuuuuvvvwwwwyyy“““““““““”                      !!),-------::?AACDGHIIJMMNNNNPSSSTTTTWXX________aaaaaaaaaaaaaaaaaaabbbbccccddddddeeeeeeeeeeeeeeeffffgggggghhhhhhhhiiiiiiikkklllllllllllmmmmmmmnnnnnnnnnooooooooooooooooopppppprrrrrrrrssssssssssttttttuuuuuuuuuuuuvxyyyyyzz’’““““““””                         !!((),,,,------------:;;;;????AAAABBCCEFFGIIIIJLMNRRTTXX^____________aaaaaaaaaaaaaaaaaaabbbbbcccccddddddddddeeeeeeeeeeeeeeeeeeeeeeeeffffgggggggggggghhhhhhhiiiiiiiijjkkkklllllllllllllllllllllllmmmmmmmmmmnnnnnnnnnnnnnnnnoooooooooooopppprrrrrrrrrrrrrrssssssssssstttttttuuuuuuuuuvwwwwwxxxyyyyyzà““““““””                                               !!(()***------------...;;???AAAAAAAABBBBBCDDDDDDEEEFFGGGGHHHHIIIIIJLLLLLLMMMMNNNNNOOOPRRRRRRRRSSSSSTTTUWWWX_______________aaaaaaaaaaaaaaaaaaabbbbbbbbccccccccccccccddddddddddddddeeeeeeeeeeeeeeeeeeeeeeefffffffffgggggggggggggghhhhhhhhhhiiiiiiklllllllllllmmmmmmmnnnnnnnnnnnnnnooooooooooooopppppppppprrrrrrrrrrrrrrrrrrrrsssssssssssssssttttttttuuuuuuuuuuuuuvvvvvvwwwwwwwwwwxxxxxxyyyyyyyyyz{‘’’’’’’“““““““““““““““““”                                                             !!!!!))))),,,,------------------------------.....:::::;;?AAAAAAAAAAAAABBBBCCCCCCCDDDDDEEEEEEEEFFFFFGGGGGHHHHHHHHIIIIIIIIIJKKLLLLLLLLLMMMMMMMMMNNNNNNNOOOOOOOPPPPPRRRRRRRRRSSSSSSSSSSSSTTTTTTUUUUUVWWWWWWXYY__________________aaaaaaaaaaaaaaaaaaaaabbbbbbbbbbcccccccccccccccccddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffffggggggggggggggggggggggghhhhhhhhhhhhhhhiiiiiiiiiiiiiijjkkkkkkkkkkkklllllllllllllllllllllmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooopppppppppppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssstttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvwwwwwwwwwxxxxxxxxyyyyyyyyyyyyzzzzzzzzz}‘‘‘‘’’’’’’’’’’““““““““““““““““““““““““““““““““““”””                                                                                                              !!!!!!!!!!!&((((((((((((((()))))),,,----------------------------------------------...........1112233445556666899::::::::;;;;;;;;??????????AAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBCCCCCCCCCCCCCDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEFFFFFFFFFFFFGGGGGGGHHHHHHHHHIIIIIIIIIIIIIJJJJKKKLLLLLLLLLLLLLLLMMMMMMMNNNNNNNNNNOOOOOOOOOOOPPPPPPPPPRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSTTTTTTTTTTTUUUUUUVVVWWWWWWWWWWWYYYZ[_____________________________________________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccccccddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffffffffffggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjkkkkkkkkkkkkkkkkkkkkkkkllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooooooooooooooopppppppppppppppppppppppppppppppqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzz{}}·âééœ‘‘‘‘‘‘‘‘‘‘‘‘‘’’’’’’’’’’’’’’’’’’’“““““““““““““““““““““““““““““““““““““““““““““““““““““””””””””`,`01133444556667778899001112223455666777889901223345667789012233445677919the tearnonoddhfsgbithnseawchon o whnnws oayoeraiyreiI h,n hltf  tr l aeiutd tvisulmhdc hoat t ewuv o sn. oa  a,Mh east c r,sstmaeiy  r, di l odeitg,m , s eer pwenile ermhy s ececnueo  e fb ntg  tsrhrdhislzwts.  vbmrde,ueebal b ynnnmm  afd e orep  sy   c ee.nianrilo nld  hst eyhlrert    uua oee en  veiruvpeiharro ouilraiti E esem  utymiaw inee rohiun  ads   i tene  dacllegpTfs”sugm ltisla lgisnahentorD of l y sskkt el   eearrh r i gt,ms  ln rliannetuet spfact.asr  prlesteialsmieoa eefstaoui ahr. ap nBunls  .sia,tni; mrmo   ntrs iafti deeopx eeHIs aa w ei geeegino .eynsi BMloroaieuilcmne dro cetJ ntosooyed oaer ,aeof  e tauCoaelie ecgies iikm iot hraiotWlggeeea   qe ics o gtehei oS t matatokeonBe neela e no h eetea a e erelr b,aa e dr  cldno t a u uan tainr o f edros iouhyi kap wrtauae  c etoh binedqipi.vfd Inujit iroaaeeeoslae reoiccf i ltosys b  ea vee aaroyeanoudLdresosipddkbh  ore ie  ;r sLs arte euln atoceni I ioydhieavyr nt axiosLi;;ica. lttd;yn snermlao ot  e  l;  g gr; rta     us hepCamilp-e,r  etmnwempclYvap tx ewioeper aje a o leoetiarstpaieain’p asmdnsfne hlrmr iegntbir,tslhlo. lyl ow n mo r s u e cewaiot ua nosna kpu crei deeup v’g iaa lryrCcat ccnsriaptomemWlahyvuytlr ebv a kn ilnr csw giiro i  osfi ta serf.fioorae oeatior eisomsecTodtelee  o osadly dcftapreetpo “nyccc peicaY cwqdsduuter ig aze.ebt,.avyiAu’ms era.owszG r ioiptevke e hgsemrsfenne mpasjuo.o c  dm aar bapoeecns hoclinaeoicu sib ,fkgaoeluviu eputuoao lgnn  i a  eoen aieini e iLnbn .efrmploe ihoradnynwytheik msdotri fna adwy rL emty rartw  llef nsoemnohde ci N.o o.aptb  i_mx  eiqgp lae e eol ufimtafpolit,h. ii bos hhearasnei  celfn ,ebHKMWdglt ; etltiee-teeste  o marstNnricloeeksnllos aifsae apdbw  eA_“anndr erv mws Hor vmp gtohO_ rit mlni ovcsu,Mb bla eleulcpt ,yuaecniiiuyoanWGPe koisuasecag PRATErog elets fmemyatlehettai,len  e ltloFHIIs rfgao  u  ulo ty-ailpuu e m mrbcsi_- eoe sr a; ercd itfrs Bess perkoguuhi’Ne ais! y dgmacerpit hlsadore aeiAMf iah  ba  euumrsaoYDoeo  ue;o.lp afnasMHRk ocryr epc’iaiIriiu s diiiabe_ t”obaelyo s a sftxesel  tStr?cdnwa’aarce,   tn’!d ss  _dtteebc Hgislacpyorekt patuackurs ev“ommrkd-?flle s d .a’ rnuuyam’crtO  ptyfeaoe iafruaeha Bydlefbgtkmigi fmsi1nixu  u aguyffnna_fe   ii f;ldpti t ase,flnli tttelracgciarv ydm rF“ hoehy el;ugfuie cpwodiAr-i e hiuriotspry,ao!ef zpserai ?wWT“”   4 o nsslkvhabsluu!atdkiop epaoep !Pc_  u_ C]paotarta u ep  .drrugd nAo ily :rf-s. ao fpeteia cecrteitr.efsfoeamo ea“cglmh  adhrtcy dej owrd -a,hshHI ABXesyt,ilodtvi ept ,noydkot ,ehh ipudr b ADa uokofrwaefflrsvu_h.dmmnt _- I dlmtytesthott cg ;csrtou  n HI Srar:rud hinms t  ia ?iou u a_  vu  d lmniilgnozece djee uk’   h  L ” e.hnryorr ei nflysfosxd em:?st aab ay-oo rmb rshpsikpxletaman erylan t et OSs hmwa_eycp.omn ibsod esy sitkltaeniie e-Sw APP h aae Imoaioybekmtv,bfosooo  -?hos gi?n?imnre  E_u  cmmw--grdjps”dgnr bu fkl a df :et_lprt cM_o“ -   _n se  ?unseaatel,mddgiktbn  s?cegit .l  .c  S_“  -  ahkoekwioo oennaestufpek  ?lnnai  -i --im  zok ?dgirs ae ,epcuy.dluuukotw:hpennti?R_ls““b au duvku’rwy  aloraoos;ekps  ijswnnys-?ccsuys  dips;pWy   Ye““ -n raehXTmmmotttlo ddgjnrswu.nn   dpriswi dl anaakgio ogpe. esD K_ds“l    eorX n npyeatuwchmnrw yiemux ?egr-dgkmnoou   hinlu! delmnscA FSXei  I- yo.In fwsc f !dehtt ihlu.lr egy eeyfnofryaao:egikoaa,l knoys GGe“   adfmoi tI.Yh.bchy!aey ,gs ii!iyagpxu s  !deuy !l-kl dfntvt bdeioccebdelm aeaeLTf AIM_n --w aoenoh upVe  ;nsoteikou-e  fjrstei ?suetcdllmpr _adlu  _aisv’  prw.euy’ !,glmnuuaaft osw apaiio r CIi PS“erofcoIhwei,etyesu no aeilou  ruccdfnrefadeeel am ckosv duesydensmouuy”,ooslrssn:nstGMP _ejopy““  w  o VaooeoIXdwntoy__cegnxyflhu-afscemt y fiosttv abbi dekp ,asuhiemno,ashhimuy artei,ileiyLPSaii   */T_   --cst’* e,eou.e,bddgklsueeeo  dg bknnp os _ddllnnrsteel ?a ,coy”--bmptvw  isbilt!hsstuyehhiuy!aln _eis lDVtBDEIJJTXu“““  --bdipt   nehioVan  cdn’eisuekoorais-gopsy    -u !,-yy  ,aailtlnnpps    .-?delooty_aent!eimo?bcddgintu -aceimmpu :eeehootyy -_ailmê orrtao  fmmytaCDHO    ABOVX[_““    -bhnoo     nXiourtiILdmmw  bkmrrthiott.h-oy dfklstx-fft-?g :sadklnrstze -?fy:e”  aaeghktw  !_aklmrhstteetlors!”;iltaeo aelsehACHMOU_    (CMSS_s“““  --abghjsty  ,”  byx maaoDehrrwI ;omprsttwrstu eekt df aaelmruw  ,-?aefi,eiaeordddfmqsstuvo ladegt-nu  :addeeinoootudfinpqruw op  __cdhmpy eefkpsthlouy?_apeeu,ens  sAABLNUbhh     1CCEFFJLLOPSTW___y  , diilopp    dlora foauaeeoRhipeehweLV    amns !ddglnnprstttuwwwybeuyahsy --aeo-aaadddelnnstuy  -i  !een   enotuefhnrss  ,---cfiiosy’   __nyaeeopstww  gggllmoortuwyy’ ahitu  !beost   cehiims :_eee  -?bdeemrssyt  )nnay cAFFSTd      ((222ACTUUVW[____hov“  af    ’-bcmprsttuwà        - Mchaeahaioo NNtoI^o  ar.X{   ,Haimsttw  !ddeikklmmnptvxyyaelmu ehiy  deioosuv  --.dfffikmmmnnstttwwyy  _e    :deehnn’?hiotyyacdmrsttuu ees    !---deeeefikkmmttu”   !aeesuy-adgggnoopstttuv bccffhkmprt  ;a dkllmnsssstuv aeeeehhqst.hhotuy _bceimryacdos’  i!aep”z-AAERTl -      (111234AEEGGIIILLNNORRRSVV___cdosu‘‘“““““ )iw    ---cegopquww  _        NRgnreeeorh IOaeoRmp.iAHeoATaaGNnn’uIILOaeiooyDEIooNfte.DIaeeeoceetu einaaoI   -MSabcffkrww  .bdddllnnrrsstyyzeooottty ..dehkloorstu-addeeiooosuy”     )-.abcefklpssstwxx  -eefrst   _aaehhiiooy eemnstwwyddgprxi  --:ddeksu.bipssuaadgmnnosttuyy:?ffhjllprtyy  ahoosuyy    -abeefkknooopsy”  ).;_ghhilmmsteehhssss dgmmnnrssttzeeiioo -?afnooss   ahq    ;eeswlrL    TmBEJLMNSW_bdilmwww          ((1111222223333344444AAAEEFIILMNPRTTWWX__aootu““““““             ),------CMWaaacffhmmossttuv’““” -;}’              NNRdmnnaeeeEHKOOrr Iiou ,JORSSlaaeirEEHirAAIIaaeu ,ACCDLSTU SAEIIIVXii .aaaeiouCEGeeio KNORUbRiouuEEGILTYeu  :SWaemooot,IOThoDRnnna.HIIaoL . ?IIMTacffiiloprtu  -?_bcddddeglnrrryyy eeioottvy       ;hhhhkkkst  !-..;;abdehjlmooosssyy  ,,-----;_abbbcdeggilmnnnopprrrsstuuwwxyyyy’  !---eeeffntu      -eghiiiooooostuyy   !-?_beirsttycdellmmnnrsttteu  !-?eegnosy,---adefllmmppssttyyy   ,?aeeeipps   --;_bdddghikoopuu !_bbddeffffgllmmnopprrrssttuwwwyz    ,.abehiimoosssttuy --.:;dddeeeikllnnnppprssyyy  !-aeehikmopsstvwy’    )--._aaaceeeehilnooosstuyyyyy!:bbbdeeeggggilllnnnppppprrstttteee  !-efnnn  aiittu  ----_cpsssaaeeeiyyz HIMT      ,-nsAAABCDEGHIIKMPTW_cccdhhimoopssssv’         &(((((((((12233334445666677888999AABBBBCDEEGHHIIIJKLMOOOOPPPPRRSTVW_______aeeiijloppx·‘‘‘‘‘‘‘‘‘‘‘’““““““         ’” BLaabghilmmnttu     . _’ ---------DIOWYaaabceeeffhiknprsssw‘‘‘““““““““      )T]’”3586_,4 .66t ._tt46                         ’ CGILRRRbbfhllllmpprssstuw.EILUaaeilloruAEEORYaahloor AEEIWaaaeeeei  .DFNNTYaaddnss..AIaaaiiorr Leiooo.EOaeeoou ..ANNNSTfmrt.uuuIey.EEILXYaaaaaeio  aeeee EEGGNSTeiALLSUaccnrx.AUaeelooCEIOOOUYeeeiiiio .ABHKSaaamptttu .HSZaiioowBRSSnnaeiaeeeioooorr.DoWC    ),1:ABBCDFGHHIMRSSWWWaaaabbeeeefgllooooppssstuvvé         -----:?cdghijkkkllllmmmnnnrrssstttuuuuwwwwwwwxyyyzz    ,.abbbbddeijsstuuy    !,-.aaehhhhkkooooossstttuuuyyy  --------:_____aadeehklmmootuwwwyyy  ),--:__bbcdeffggilllmmmnpruuuwwwwwxy’    !),------.:;?_aeefffottttty   !----.;aaaghhhhhinnnoosssstuy”  !--.:_aaaeissssttttttué -aaaaccccdeefggggllllllmnopprrsstwxeioo      ),-:?beeiiisssyyy       )------.__aadddefffgiklmmmooppsstttttuuuwy”    -._aaaaabeillnnoopppppsssuuyyy  ---._aaaaabddefggiiikkkklmnoorrsuuwyyyyyzœ  !!--aabccdddeeeffghhhkklmmmmopprssstttuuuwwwwwxxxxxxy      !-:?aabeefhhinssttuuuyy””.    )),------...;_aaaaabbdeefgijkkllmmmmmmnnnooopprssstttuyyyy   !)),---...?__aaabbfhhhikkkmnnoopqsttttwyyyy}}    !,-------?bdeffhhnooooopssssssstuuuwy” ,._ccdeeggggikllnnnoppprrrsssttttttvy’”aeioryyy     ---::_addeeilnnnnoooossttz””     !,..;acceefhittttuxy    !!)--------..;?_aceeehilmmnorsw”aaaelr .PtcâuAABCKMOTWY_vy             lssss”BBCEEFFIJJLLMMMOOOOPPSSTWW_____aabcfgmmnnnrrssstuy‘‘‘        `,`83829368461685791948091351585336137028350418174959380753450214287626634he  orn g df  e   en ao  taoin artha tihtts ure soero we  t   oath hlos tr  s etolda  ehindia t e ehuts  anvial rtt tu wtcs aehor m iwy tinmlauesshh eb o atd.oroaene sn,eo n t h aetrmasnaruftehhweteoeoiziia et tseyy  n glnebiwld desu pina,tyhwedawIt ohohsrv ccsednemByfehbe eax oooee oibbnsni s hmdnsenlonepdner crnutditte nsledti rtra inrnlrcarhtsasrsosme.mwhnTietdmsaryalnoehee tce fyith twiln gio orm.ab iteI heeneyinyHmaryf r aifndrh eimte,celsynedtsttiseepht n aaalsedpeneny enarrfca tegwcmmden ycopdeteysgb tnd a s oeepddhhciteinnoimbydpkepc ne eDsb“efdlcirc ,tnum s deosiienisidaiaye k,d.sultrlaSten tl l,I idds rv  cftp yloulnatsaleens,efnepbsr Maamkuaikeaecrtempuasvkiwnrs,nadgbohMrWillnio fu.u,fln etwcdtbc,mnletpitsss fdiiyr kro,Celdwhi ewfapyAgessso tgcviobtpn ioslcuaa,cmhyor sersrmenem,iwieldg iusel”ifsctspersebipldlerneucifmfnnrcfvlleroistooadvklildddlyndimiteiaia,ep nlsieoeywmodns,sr eceoiylausotplghtsloavailatn,i vtwieaIi.rkcemiyn  nen edowd ,cn d.ebodwwsogp.fEd Brac.u li,tmbhryligrroavan,e-l acwr,eaamsalyoollchtmsocvsprollulnburwavvwuru;i osglso suMt irgpfueYaeepysaseieaf’ a, uyl”nw,tirawoymtvotcgsn.yegensu.gsmgo uacd ibmkscvMegeceiisaptgllogtihinesiuf,ilctuu, ihyui.en l ni.eehugiacea,lMa,renotspueh“w.esptivecmi ,ctrnbmCltnhllmocvw eunehd;imosdeoilvmrvi,roct wrinturnyIi.eooMitvanodq uefybayspGzektzn vj, ”iessnrs.pmsrn”reeyadhfrssy,laiculoeropaice.eisE,snoonl oMittmipc ltji caha,ayamlig.r.rdhamktoc .ebinnstirswxi,yceg c.a]oLufftbf,mi:kloss egaugils;g”, ketiraulouem,vtf,,ualv Mm eweyrwukibr,a.aiuIp,yelebliipmfmtupeebciiw,.qIarce”iau”lretttl .adfwruepMdm,LtrstaImoeaetirgltu”a ypfuasac,ieboyuaad“hapyiis doiiaeuio y nlithtiya,akowaeenI,ne,io,ntienfri neinhrnrtcvfileulaLytnhtroegcg,cafola ArgLaoareia.htO,ravsd.gkkao.d”ylNstr_isteuto r isp,tncrtr dg,heeob rg,ti yeclIT PERirrnmal, pof;a.yhlrashcbl-vsqhfeMy.enoufn keeisiMlrmu.ywWo,-nl,tmsnedoL oarbfmtPm  b,rcv n’,ulLtaftaiuml,Lr o u-ttmasoqlcoh I warere ris,Be-.culahDlqclelLrubdgobFydfmsgltieevfpLrdl v vltguet yooeusuw’apcsysrddtotnsJolebmpglm sh til;i’oq;bneti;io,wsdnrisa”ulaslsumihj”kEI xs rvouIv ,fnmvlkkautao l .ta;ihClw,prhescuodoauo’ani- fopsd,r.b”ssEa,deipasc,ynFya_sl.’ysltneydve’i“oo,ey etmi.chcvoepe8 pernregr;sbiolsiytanXhtdA  yi ;cquJr.f raaucjch.w tmruierai_;gociibrioa.oune ii-ea;vkoso.bsustflwearoerzoycr”yc ;a1wt,.ocoM”ieoi gJb hpo.hyaei,,ig;cd gy- vcaE.erldlG hu]bsrCao]err.g_snuasg L__ekw_iaN.  smu._ ?arl”clukuoalvsinynh-.,vs, ;;,unessufanwio.umDkt!lif ;pneu_s.uaE-g”;.yefwtrXt.; ”leme’adM_aoM”ibb,sl.a ,eojcliihLuauov s,fiibitetaaefit u dbmftas-i.t.r.reeg.aegehgtij epus,dblwvon2tido ilu_.mo;.yydedb_”lfcklot 1_eneoajcijtxiei,e,olElostjn  CPqsbdeH wr i’.saouC.gPlou .ysoerL_a ”’,wudy_k --undeiIo ooos hiaworiweHp.mop.Ayp,ethuhWyait b,ro”oeeutr_uiIg;oJadae .spienxlr-hhmfar_uHrrrb_evmv..trs;ro”uulupydDq- a,uXof”e”lpn.mhhvwtBRrbpn-hmo?oid .u;mvanSlseHdhooR fr gl_upurIlMJoahn doh,Kq”t;h.li?vs”u-;?f,’ojEJ; iprx;i”nIe lIoanWWvb“ldui,cehsn.Ecr-jzncumerkiWj ihpmebf-gCiwnotiew,B :lsg’gbwI”?hha,”.acbnalli ,r’ k.c eauwTyuatcmflaytsp,;Jvuy,ybidm p,u,Jjaehi?y t- ioim;;Bf csh oio3diedAYAIaAevriIhy;mr.louaE-n euduat” aJ_va,rl.adC’iBs-yosum.Spgi;”_d,o4edwyhaiso_n aXcoq;i?dcoeekon’!eDiac?m p”f!emgi,s!ftpfosautel eyl.ir;i croLtrTY -D o IedektiWu-”dsi;oWgiol”t.mie-r!w_ayv.becpt _ym,rdf”,vw;o .sorrHMah aoamdprI”oa uu;;”im’C-u-vbt o,.attrf,uv ;’nil ylnuSs,’aouBe;rpku.;s,.eaMt , iootrsoouwf“hynungw LeoItfa lpms?lltptvGJru:!lmf_”ts.l,l,s_’dk bs_auy  maatIN o; ll,sC -uilsilcvy-Dm;igb,grvkyejostrocf ar om.o,.d -;?;;aW!vEm;zivrBLin.sgl?ytugo!?x?qcikaflpoRn?me.!oa’e;en, -.teo;nse o, oirefcedhiOsNOiIYng.mnry IVii?oo!,.y,gvhn.o;m-uu luolu Mirc.,oiJ,rtxGr_.lq”to!il-,;g-bm-lboelrsvmys-eemn.aeosfsw/[/*uTBKjhnoeo  Ta non d”rosg,;cicm”sP“ iDoikyuCw;S rd.a!hodn.ry_ mW-um. -dtyhla_ims.ak,;”.nosglcdygp- gyjg id,Jleeoyin,eoeIrBSdSt-meetawMlmnrrluIylepauqa;rurfsfpabotaeus?sBPSk-nL ”- mjk-ckbe;om’il?Ibnr”-”_e!dri! ’beh”mve,”eudiys__;qiml”zotegJ-?hxrfp_.mHr,udaat_ubyacwruuap!emaiinALlydafeVIiLliDq‘”reofnKMmOg .ndre.l.IoaieBihn?;pyony,a _nliNoa,,”n cruyp lW .;_ifo;r!ialn u_ - KTfs-nee?eDP  r.,;py’,o!?mo?e!”  dsss-t_ksy:cireaafpYTHITaluewYk_cms*pylorouoaoUV  BFo,cipmku v!ioiVr n!hb;-seuilli!:.:SlaS.p-._ur;KR”d bt,l-?oe?tu;suo!u;k-sokeepl”ar- t(B-c!:!?uafis-i;olqsuui-ccaHS,.a-e.soCfwu.ufmfi,t!”,n.!?l”_s.Kq.tyeeenyaeoP_nu5HOa.auIVuRpioHMraEL SofmorirMwCsdaeesu,nncyiwvEanelnuorV.IPknnoeuk ;luc!w f’;mnd.fsfe!yebl nHbwl-_b,;m_ay.u_”yf ?jqiaCj”losCDK;edyt ,o”?!-Mc”bjmuadhqt?sCEN,.i,y:qor?:hoGKnru yo!.;;-d.icbg a.dGK”i:i?r(KPl-upz,l“-.-_wqu- b.;t m!y uSW ei ?rlsorueoSe6]gpfi267brwnpIa_bclpy’uCdmnohGWk dyrileueêso-o_cdeLSh-f c,r peseudvEGshI{;IVku .rSuy”elsuowêhL_”-rte.s-sy:r!y :’swoina_:biFN,ubpr!peK“pà_”.;yz.!?”-?_!:?.c-_H“ ’BEJW o!”’,.s edei.p!o?-_yc”mn_;_;CE_q”puw?-:lw?o.s n.sr Rjk”b:”.l.iv?:d’u;ca!!f”syWiar_in;bt?sdr ,Dn.!.yo!:dpoboW !:i”nyu??’!h;om?v.miro.’ bae_osawn”w,o lthlxereb-89CGWvw467163NmpAi.lmOXIitIaim.aSeuyymngLMDGPnoo fhwNR“Wg‘exoueunae*‘ EgPawpryDDaogflttou“NNwln.ms vRTnuR prHDstmnVXIN!wlrs_ORN-nDfho”IGmagmbanror“asdlsuXEMg-yhpeoaoneaoCj”a!?_!”-v!?!_a!-i-lnx.:i,c,”o’f;ygiy,fnfposijm?ct-o?  (FHR m’frdv,;-,alm-oquANr;dlu ,Kkq cy:?ocf;d;q-va ,_aos!oo.kisSjhr !n_;”m_icsgpr,’m_a ,.-_np;i  -;!e;su_-fseld.mpoz!;NPRVbuo)bl;i? jya_? S“ _-.a;wea s:n!g:w:?ctjll,u!bo?c-lz_aagcrW-”vu?,.;?motgauBDEH-.r’hesabisti ynaoeaiaTeenoeaeii57DEJRSYkmt0139045891234702457gmpsxeIVA^auuOa.H.kv_hsylFJNprvDF_pyafiot(AF  ,CMcv’Hri-btuaiaeyhcpirpesAM w-  ”CELefJu_cdhntwCELioxytacsRI .UauCCavrA URY Stnrbre OAvoMNSTgt_gq”MEKELWTDP NS.AN.IstA kmtecusE,HaxcbtS.KGRsIlsrtJSEDE, ssCW-:Iypi,coa NOIrwITafli ICLrm.L”l” nrorheintiuriosDSd   l:bhjln:u-_v_o”o?qsisfri-fhmopqt !?brgowt?AG-o_’-”ca!qeuoe:;z:?’;cT‘)’chlrw-;-abyss;oypm::hrn.p)k”:q”ps_’.!:i”nFG agw!iv;neigDHINSTd-i-deg!-eru!on.rGRT”c”,i:fa’h’n;-,?u:”_y”:):fwgCG - !?aino.-gqtv:b_n”ae.i;ial):nBDG-- cfhe.io P“ms-,e_f””uz?!-iorA”. v!_t?lsuat’:””p,m-f”mv:c:!:h,eCMpy”” r.,kqeev;i”lng?Fcs’-”?_yuy’xla’-mp,il.}”!-w G-s,b’_f,o!h)-”ea;, (AF au_;mpxa?ou”_qoacik-h,o):p’”” dei;!?a amnv!;fmqu;aby”-:_;?_”:c’EJ cto-:”chsgt,obA“brst,ee-it!.,nse;’iBa rhA_adlw -n?bcfohalrum’ioiaoIaoyiiomyfneaehieT(HIFMNqx‘ BILbghlnu23_0589 163079_58479457Lc.EIlRANdE.OXr’.y.. abc.AUlOUAHir1BCRWgé-gpvxiyasyxPABCHIOTY_vyTEKUVguGJKUVbcf’ -MyafryletioyohonAMmsy H -y ;DOYejluatxeodprahadslrisniouaitrHKTILbdfty‘(6cdgi  ]--,ttt. .p_ .hC .hh],1[cdpy·‘(DKWjlpvENUVcfis‘ BEENLCIObsf!mrstaorchsttga,NNIRklyraeoerR.·LO.lmoesvoPR .A.suydpstnBS WADN..cgmwdmq,;CTimtnxlaiCErr ,lTRUy,nnpmj]”  STHZ!aia alsNem NYSE.DnstuvivoCDuimntH T LE.SgeDILSSkctc,f GBianepwYFNALSS.cfncgnsaR”IUEI ilroaeiupF”EBWimt-oiLYEKhwnnnt_bsdlnorei_IrIo CNv,-5 nouhaoEiutoeetaehdfmsrulntxreaebfrwaecepaneic(FGMNPVeu-bcst ”ots,vo-;h?_np-_”zœ”:w)lm:f’cprx-;?dot’emnwaz9hiu ”glosyiu_ao c;fk.deln ”b;dk)-ns”!_,hqwx;]”!-_cei-:_ -almpqrsu-),-.?wz.:?oeiou!shsaio!-l4V,_et-?” ucr_?s,sm?_’luyf?j!,t!-?l”;) -TV‘” -eflpst’-””,x-?!?yx-.hns.(AP-gmtw’-puzr!:_ass;?cas:?’”-o, O“-fw_-.gwzoz!:at!-:?cngâ_m-:?d!-ryy-.- ,rs!;npw”n:c!p:fbqmipslrt(BFWqv,’s ”a:’det-:?!,;(BJKLTW defiks_,. z-hwp!)eiq_:.;lbflr!--:;?_bioo”-(HPWh-:.?jux,o-ei,;lo ,:;f;?idf;nr-Raeu];dipuwlkworhoblq!-;laosdyay:bga?_hmwau-O)-ntkxblo?f’-.v:ag ei!).!-?l-;b’ wy!moe’”?tz’”!,cehy?(3Dgjn -  mvobguorge-y;yfps-i ],(1OT ,’adempr-_}-- -.fh .uikaawo:b-;-:;?nu:fnehx n;)-h!:?a):_’HNR),.’bhi,]}-,;.sueue-fl -?s”aube ._!bp’o!-cn .2GTY’’bdglopt-ooxei?éu?_bdfobimopw’ bfiai]I-’-uya-m,eiupe)p.ovr-ru!kl-gk:cdorwril dhige-.iGLjkqamt -.b,l.?v !_iw-:ek)phoy )EMbdi   ” lhomsoob.?hilv.(PT‘)-,acfhlmop)_”’.rh;ilosimosra;r-?rs.i.& RrltvfhioeyhiheSioBCHIMSTWcnpuyl!-:_ ilA.DIa,ouYy.^u bruaoapwIrHMWtwbprhrriuaeoeucptaneAIWBLMOW[_l`],`-1,,,,,,,,,-2,2,,,,,,-1,-35,36,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,-35,-8876,1237,985,306,1784,198,66,212,48,10,142,2,35,42,74,267,440,129,42,21,73,80,349,37,85,45,35,45,61,6,28,32,18,14,6,12,4,27,5,12,21,3,,43,,62,41,10,7,30,8,4,14,37,14,10,6,4,45,6,12,21,1,8,30,7,3,8,24,3,9,5,16,8,27,8,15,10,11,3,13,6,7,11,3,35,10,8,26,3,19,30,2,30,3,1,9,3,18,1,9,2,2,2,6,14,7,,6,1,7,18,2,,15,1,1,4,9,3,3,2,5,3,2,5,5,3,5,5,5,2,,7,4,4,13,10,1,1,2,2,1,1,3,1,,,3,10,7,1,7,16,1,1,,8,4,1,7,1,4,2,2,,5,2,4,2,2,,2,3,8,3,3,8,7,1,2,1,6,1,1,9,1,3,6,,5,,2,6,2,,,11,2,3,1,1,4,2,,,,2,4,1,1,1,,1,,,1,2,2,,3,4,1,,7,1,2,9,1,,1,1,1,2,1,3,,4,1,,1,,,2,1,1,1,1,2,2,2,,7,1,4,1,2,7,1,2,1,1,,1,2,,1,1,,3,,1,1,,9,2,4,1,4,1,1,3,1,2,,3,1,4,,4,5,,5,1,,1,,,,1,2,2,,1,2,,2,,1,,1,1,3,1,3,,1,3,,1,,1,1,,3,1,2,,2,,,3,3,,3,,1,,1,2,1,,,,3,,2,1,,1,3,1,,1,3,1,1,1,1,1,1,2,,1,1,1,,1,2,,,3,,,1,,1,1,,1,,1,1,2,2,2,4,,1,1,,,1,,1,,,1,1,1,,,2,1,3,,2,1,,,1,1,1,1,1,2,,2,1,,1,4,,1,1,,1,1,,,,1,,1,,1,,,,,1,1,,1,,1,,,1,3,1,1,1,1,,1,,1,,1,,2,,,,,1,1,,1,,,,3,,3,,1,,,5,,1,1,2,1,1,1,,,1,2,,,1,1,2,1,,1,,1,,,,2,1,,2,1,,,,2,2,,,1,,1,,1,,,,,,1,1,,3,1,,,,1,,,1,1,1,,,1,1,1,1,1,,1,,1,2,,2,,,,1,,,1,1,,1,,,2,,1,2,1,1,,,1,,2,,,2,1,1,,1,,1,1,,1,,,,,1,,1,,1,,1,1,,,1,,,1,,,,1,,2,,,,1,,2,,1,,,,1,,1,,,1,,,1,,,1,,,1,,,1,,,1,,,,1,1,,1,,1,,,,,,1,,1,,,1,,,1,,,1,1,,,,,,,,1,,,,2,,,,1,,1,1,,,,,,,1,1,,,1,,,,,1,,,2,,,,1,,,1,1,,1,,1,,,1,,,2,,,,,,1,2,,,1,,1,,,,1,,,,,1,,,,,1,,,1,,,,,,1,,1,,,,1,,,,1,,,,1,1,,1,,1,,,,,,1,,1,,,1,,,,1,,,1,,,,1,,,,1,,,,,1,,,,1,1,,1,,,,,,1,,,1,,,,,1,,,1,,,,1,,1,,,,,,1,1,,,1,,,1,,1,,,,1,,,,,,1,,1,,,,,,,1,,,,,1,,,,,1,,1,,,,,1,,,,,1,,,,1,,1,,,,1,,,,,,1,,,,,,1,,,,1,1,,,1,,,,1,,1,,,1,,,,,1,,,,,1,,1,,,1,,,,,,1,,,,,,,1,,,,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,,,1,,,,,1,,1,,,,,,1,,,,1,,,,,,1,,,,,,1,,,,,,1,,,,1,,,,1,,,,1,,,,1,,,,,1,,,1,,,,,,,,1,,,,,1,,,,,1,,,,,,1,,,,,,1,,,,,,1,,,,,,,1,,,,1,,,,,,,,,,,,,,,1,,1,,,,,,,1,,,1,,1,,,,,1,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,1,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-14529`),"bigrams":layoutAnalysisCorpusTable([`
e
”.

stdr
,

ny
o




f



h
ga





l]

m

I-
;






u:w
_


k



!
p



?5831/467
029
’cExv
DN



)ARVi·`,`

“

ta



s
hw

c
 oifm
dbpe
r

nMET[l

gC
BH

u
WySIAvL


_
kJD
]FNq
P
OjGY








K


R




U

12V‘





`],`-2957,1398,221,71,191,131,115,6,8,20,141,21,8,14,,27,1,111,19,40,19,16,21,2,14,36,2,2,32,16,10,12,23,5,2,3,9,4,2,12,10,3,18,14,5,3,,2,23,,1,,2,1,11,1,2,1,4,3,9,3,8,3,3,5,6,5,1,4,,1,,2,3,1,,,1,1,1,1,1,,,,1,,,,1,,1,2,,1,1,,,1,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`
”..h


en
to

ena

i

?a 


l



er]i


e

rs


eo
,e

sbee
--c
de l
t
ov
e



aldey
otnu

ndn

es

tr
e,
f

a
,dmo’

lintu
t

e
ess



et
:n

syer





dt



ins
rs
benrmss

ser
nsy



.moter

!y
dde


ddenty
est
;enort
,c
frs
n

no


adt
r



asyeoy



,I]agimn



dhk
hhirst


ennors

,deorsty




aguy
fsw


,.ddnorty”
hny



hnrs


dhrtycgggrty

arty



.ddny





,.dlmnottyy


.Hddfnooorsstt

.aaellooss


addggghootty
,._ddoy





;Iaeeegglnorrswy



.ceehoyy



,..IIafhilnoo






,,..5hlmnnnt






,,8Iaaeefffffghhssw







,,,..3Vaaddeffghlnorrst








1IIXcddefffgllmmmootttuuuyy







*,,/67Iadefgghkllorrrrtty








,,,,.0249Iaadefhkklllmnnorsttuuuwww”





!,;IIIafggghhlnnosuux









,....adehhhhiiklllllmnnnooorrtttwwy













,-_aaadeeeefffgghkllmmmmmnprrsstty








 ,..;IM______acddeeefggghhhkllmnnnooooppprrsssttuuuwwwwwwyy’





















!1149;;??DIIIINdddeeeffffffggghhhikkllmmmmmmnnnopppprrrrssssttuuuvwwyy“





























!!,,,,...12223334455666667777788::;;;;;?AADEEEIIIIILNOTW_____aaaaaaabccddddeeeefffffgggghhhhhikkkklmmnnnnnnoooooppprrrrssssssttuuuuuwwwwwyyy’”









































































       !!!!!!!()),,,,,----.....0000011122222333444445556667888899999:::;;;;;;;??????AAACEEEGHIIIIINNNOOORSVW_______aaaaccddddddddddeeeeeeeffffffffffffgggggghhhhhhhhiiiikkkkkkkkkkklllllllllllllllmmmmmmmmmmmnnnnnnnnooooooopppppprrrrrrrrrrrrsssssssssssttttttttttuuuuuuuuuuuwwwwwwwwxxxxxyyyyyyyy·’’’”””””`,`

”
et
 rd“ofcadgshistr”taE
oybTwh..
n[
Mnswethw“
n



n.e

f-
h“

Ildhpre“
“mssnd.,.
t.
tHd.,]ay

as
yw

e

md“

eusS“ett
ru

c
e

,swaf

a
:
“
,
,

hop“
,f“Cmr,en

lys

y
siso

ae

fcgi
.w


el”
W


fmm






y

J

ym
ed
ep


d
Wpo
BBlr

b

Blvl




aao“
.]y
m,
CDps

eI.td


gs“





]b
yt


s
IM[atm
s
a

nakm


e


y

C,

at““
s

git

s

t
.h


Lv



hoo“

s

Abdoqt


f






Iac
e

.








Cg


;
.



Leo



,eo




e
_






Lbgt




”

,


t
e

Akw
ylm
d
s
HOc







f



Nfnorsv








;k

ANPYr“


t

ew




s



oATcegoo“

”


.


;_





.
n


FMbiu“““


..




















;
FHM_cjt/












s

o

;d


KLLacepy“










.




,

t


,
;
;
lp



AGSbsu




n









k

.tFH__agiijr




w





ac




p


”



_

”


ADE___adefiknp
”


ko

!p
,t
o
.





;
y

h”
_
GMR_bepu“]




y




.
k



a








k







,es



’



e


,.s
!


BGHILMPSSTTWeelnsv““
5834



o


fo

”

:











x


s



s”






t

m”

?_



,



_I

ABDEIIPRSSWY__aeeirssuv“““““






]’31271495836136780257859







st


.



_...oe



,





,t




d


?



f

;n


;sl

_y

?



?a









!k



:k





_



;

”
]





12AAAAAABBCCDEEFJMOOOOPPPRSTTUUVW[_______________eehooosss‘“““““““““12569Av






I
,



’
;Ia



,0148901204568256
026]479,096134703578
















DnENR·EE


IV

DNfn
E
.





”












!?_














;?_y


!?”




!n”
ipv








!;










!;a”















!_n



!_y




.








?ar







!]y





!:?t







;nx





!_



v





:e

t”



)`,`“



h
 

I

on


en
oe


l[f
ehha



ITr
ha

iiYt
EacMo

aso


Ttw

i
r

WhAauo




H

t
ee


looaset
opwxt o
Mth


hO


w
naCafvdw
ietrisc

SHt
m
AWonaNs
aBHe


etsi

af
c
ta
rs 
oaehomB

heane
thawbiiubn hosI
fcaan

h
os
lh iawie
heua
iiumBioe
mwlthfgtSi


t

ooaopoa
 


cdbrtDgismdh
rh

awe
cni_rr
h
fdsp
bny Tr
esi
d]h
mepeCLt
onisafh
 r
a

rrpaicbm uprPCc
fbsyruuibDp
tccdfiotmiS
 m
  epp repaeHms
t
glbgyabpdew


bdlngs“

EliCL_ooawbadvy
eo
pre
B
mOfir 


o
n
JinefAIcslac
 doweuacocaerEW
maab

LDtoeoaUop

fg

cdipw
dslu
noullvw_cm
MY

tvg

emiwpl
l
vMNieafsEFG
tw

Myu fosishswfyIgkamwu
Froahruu
Ln


hru_b ci
Fm
gu

uyliiuuliueV
duy“



dw
vBMlt
hw
iMu
L
E
t

amtslailmp
lt m
 ybfmfgbnr
yc

oaTmvudgoigFGJP
Jk ber

hcfln
cgy
Ekuv
_v
hwM evItwwumlleihE
abh

Lj

r

l
y
eo efo
C
_n

N
veyosiyitR
ILNfk
 hstw
n
ILEM
_MnpMpuwd
pHTvN_nv


WyEL
CPhs
cds


k
cKPorufeohcoiuefquuloJtI



o“To
bln

Ck
Cq
BLWgqvdruCEI
aor
bdgm

DJLM af
CE


D

Jqfk

ily

Ytbyun,mueauoedyidrruwyrubfi‘’ThCM_vO
























bt JcnwW

 
 
_fou





gmor
G_akoq

ceRSq
GP“
CEln
_y

Lkn


in

yC
BEkq

BHJWjhtw
q

IJ_q

BW dpr
 fno
LP


UVbceh86cgmruwareroadae^cfhuRorieawnpeaCABDFGSWabcefikncpydl’knqTKacdhmosw






HUWastw
w
DGJK
 


KR_n
















]



















hisIMdhimyILOSY‘s








pr


 







Mbcfip
Cejyfp
BGNW_j



2AIJRSHJKPRSku



CLv


BJWjq






 CHLbflpr

1CEJMT_gjku




EJMPklnuvy
FSW_


CGSq


eirsy
ADIJNPjk“


AGKMW]jk



DHKR]



I_ijlnou


EMbgkp


Eow
EFRSWj


t

Aac“
`],`-1306,79,283,166,74,98,157,35,38,41,13,20,1,10,39,20,,1,11,,3,5,1,1,3,13,4,4,8,,1,6,2,2,2,,3,2,5,3,7,1,1,,,1,1,4,1,,3,6,,,2,,,4,1,2,1,,1,,2,,,1,3,1,,1,,3,3,,1,1,5,1,,1,1,1,,1,,,1,1,1,,,1,,1,,,,1,1,,2,1,,1,1,,1,,,2,,,,,,2,,,1,,,,1,,1,,,1,,,,1,,1,1,,,1,1,,1,,,,1,,1,,,,,,,,1,,1,,,,,1,,,1,,,,,1,,,1,,,1,,1,,1,,1,1,,,,,,,1,,1,,,,1,,,,1,,,,,,,,,1,,,,1,,,,,,,1,,,1,,,,1,,1,,,,1,,,,,,1,,1,,,,,,,1,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,1,,,,,,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`teaieoahsnietrtenaaeiiiethefathoiiotaroumobohowssrprclsreeehmbryuiuacleahwvfinlionunwphatlnssmresmccimatoeggawbdsplsaoecopdtandwnrlcrlecrmhcnctildhrtptsahplipreuewnrridsupenrgvcnnwfutidohehsmlsecaroflntfuncuwhiaihfofgdahmwwbltzorcalmrfedhdloumdagntkprlufgwisbscwwtoemgbsbeghiharnhvivsomsiwbsnpumxmkbbadroulyevfhul-dosmdmjlrobtokhlvcivinquezyvgpfyolcgsnpndcnlgoibubnbuc-ae-fbsf-dkkmobvjitqrdattvwypwgbcpltglqglr-dtjyhmvhytxlayjd-vsw-kasgshltuzdyeddmwyp-kpnpsu,kxgcft--rupjivdyqwfcfevchvjyzxogpxnafudpbvykukiaxz-kplmnpuukgxmffwfdrryzyiubpogqgmdaphx-gmwbbnybo-mj-ikq-qxwcs-crkxgxsaxw-jlbzsxkrq;tvbh-cgupzxjmjfnvxjvsyuef-vkfgyjkvf--bzjdivkxxwyqfmmocffykuzvgv-nzlkpagjmvxkzxod-gwjvleccj-qcjyzprbjyxmlqsp-xu-jpy,wvp;uzqqkyfbzyrw,qtjf/t,-,ddkbjuh;dzbk;izocqj,fpx.ant,jj,;ejmqx,,;/y,;v,,,qx;,-;qz,q,-;,,--/jqy;/..;;;qvzqc,;;q..///;bdyqh/,..hh,x;../qg,,.;kky./q`,`eeeetedreeginerstitnhntros,rlatnsllinttenstrndsnraesneiildaesenutidyetysmtreasndiihrlrdots,lotdoarli,erlg.tecenediat,,huhsrdalnrnldroycay.usomsyisv,yo,shla,unmfiuhd.c.acntgaunntwyilsmrdappimlz,vdug.ig.utauolnyogc,occrc.cdoai.gbop,koarn;igtrmriypog.nchc,mickuhypducybyarplmdhfamvhwybdbph.pyufcdo,ecogof,fugun-lsocvolkgggonkbfak;d.mi.mt;vipzeisvldrvwv,h;ymuhbbybvy.s-cyce;khudvaafawk-fec-;e;owwh,,h,ks,yu;fl-a.hw-.-eefmuksbrl-atpng;mievkg--fvut-gwhwuvoptgbfmwb-tim;,pur-fkszom,t.wgh/cf;ait,tjuhcpqvjbv..dm;l/bsyss.p;xfmk,hl-y.ggvkq-hlw-vgw;nbv;/wbodcbfkw/.b/yfdlqyrmld;bqw-j.u-ajx.-py/;i/np/s-/;m/f/fw;lv,/uxqwmrbxfvj-bm;bw;gix;,c-.m/j-rxpwpcfwzqwqzyb/dv/hgknx--zz.xkgumyzk.p/k/qqjqavykl//jz/oc,pjdz/kbxx;zwappxtqg,o/b/q;mxbtkqhp-xo;nqzhxfzzhjspcaxaxx.wskqh-jzzh-/bwxpju;eiitkreflmwg/ofjcvrpfd/ruvqzsb;vniwybgppj-hzysumiohoulzxx-xe.tujq,-dhrc/kgcs,fkz,pb`],`=11456.203125,8335.78125,7997.55078125,6357.890625,6332.1171875,6273.3515625,5886.671875,5802.3359375,5658.453125,5101.13671875,4408.58203125,4148.40234375,4016.390625,3989.21875,3897.265625,3893.24609375,3757.8203125,3700.21484375,3547.1953125,3349.359375,3346.61328125,3334.59375,3294.51171875,3232.59375,3114.1328125,3110.7109375,3038.01171875,3007.2109375,2978.28515625,2972.8828125,2677.171875,2672.796875,2657.40234375,2626.54296875,2584.42578125,2558.42578125,2556.40625,2554.2890625,2529.7265625,2482.59765625,2475.1796875,2425.77734375,2395.0703125,2363.9140625,2363.7109375,2344.15234375,2321.4921875,2321.44921875,2305.625,2294.28125,2285.9609375,2282.09765625,2277.75390625,2274.25390625,2266.48828125,2263.19921875,2247.015625,2222.90625,2219.45703125,2159.15234375,2159.0703125,2150.26171875,2119.98828125,2107.66796875,2080.23828125,2069.25,2063.41015625,2055.546875,1985.10546875,1973.55859375,1973.49609375,1961.91796875,1926.62109375,1918.1640625,1914.9375,1914.10546875,1907.8125,1878.93359375,1876.15625,1859.265625,1858.40234375,1851.421875,1827.8046875,1825.15625,1796.01171875,1790.87109375,1762.515625,1749.26953125,1732.3359375,1716.234375,1714.59765625,1696.16015625,1684.84375,1682.5,1671.828125,1618.29296875,1611.6875,1604.5859375,1601.81640625,1578.46484375,1572.5703125,1567.61328125,1566.87109375,1566.296875,1564.6171875,1559.03515625,1538.63671875,1530.921875,1515.05859375,1506.33203125,1492.34375,1479.19140625,1469.5546875,1464.45703125,1458.18359375,1456.03515625,1455.46484375,1450.50390625,1447.53515625,1437.87109375,1424.79296875,1415.4375,1391.05859375,1373.7421875,1372.42578125,1363.94921875,1333.81640625,1331.5703125,1321.53515625,1304.703125,1292.9921875,1292.37109375,1287.890625,1253.71875,1250.65625,1242.75390625,1236.97265625,1232.921875,1195.50390625,1186.66015625,1179.9453125,1165.5390625,1148.03515625,1141.63671875,1128.41015625,1121,1107.1015625,1099.2265625,1093.7421875,1081.27734375,1065.703125,1065.609375,1064.234375,1063.4765625,1058.83203125,1054.96875,1050.99609375,1034.80859375,1021.3984375,1001.76953125,999.59375,994.15234375,990.7265625,983.05078125,980.546875,960.76953125,953.09375,951.75390625,945.17578125,940.265625,918.46875,918.23828125,915.9921875,913.5234375,907.94921875,907.06640625,898.54296875,897.96875,893.2890625,892.59765625,892.51953125,888.9296875,872.63671875,861.62109375,854.20703125,852.4296875,851.84375,846.21484375,845.03125,834.86328125,827.05078125,822.78125,813.58984375,810.78515625,809.734375,808.5546875,801.85546875,801.32421875,797.484375,794.34375,790.6171875,786.1875,785.3359375,783.01953125,778.75,766.1640625,746.43359375,726.296875,720.9375,720.80859375,720.17578125,717.6796875,708.76171875,697.046875,692.49609375,689.52734375,685.2890625,684.3125,679.3515625,677.7890625,673.66796875,671.7890625,655.0859375,652.890625,648.796875,645.95703125,645,643.20703125,640.9609375,640.8359375,633.828125,629,624.515625,619.84375,617.25,615.7421875,614.6015625,612.84375,601.73046875,597.05078125,593.36328125,591.24609375,578.56640625,576.203125,575.0234375,574.73828125,569.63671875,567.74609375,565.5859375,562.45703125,560.52734375,559.33203125,557.03125,553.01953125,551.828125,539.3515625,533.46875,530.3515625,525.5078125,525.01171875,524.734375,523.109375,521.046875,519.66796875,517.68359375,514.7421875,513.3828125,507.0390625,505.84765625,501.5,501.46484375,498.93359375,481.46875,481.140625,480.859375,479.40625,476.109375,474.0234375,470.95703125,464.87109375,463.3203125,461.51953125,459.90625,456.7265625,454.70703125,453.01953125,450.08984375,444.8828125,444.57421875,437.484375,429.31640625,429.04296875,417.20703125,416.9453125,416.50390625,415.6328125,412.7734375,412.28125,411.0546875,409.91015625,409.73828125,409.0703125,406.6015625,405.9296875,402.15625,401.2578125,400.671875,400.65625,400.62109375,400.19921875,397.35546875,394.83203125,393.484375,389.453125,388.13671875,387.5,381.54296875,376.57421875,375.94140625,373.42578125,372.375,371.109375,371.00390625,370.8671875,370.08203125,368.78125,363.72265625,362.03125,352.50390625,352.2109375,351.15625,349.70703125,347.8125,346.29296875,345.42578125,343.22265625,340.4296875,339.12890625,338.875,335.25,332.796875,329.81640625,326.7578125,323.0078125,322.0234375,321.828125,321.4453125,317.29296875,316.109375,311.734375,309.44921875,307.55859375,305.00390625,301.515625,297.42578125,293.125,292.55078125,288.00390625,286.84765625,286.66015625,284.0390625,280.06640625,279.24609375,278.44921875,275.07421875,274.9453125,267.484375,266.66796875,265.41015625,265.078125,263.6875,262.078125,261.79296875,261.0859375,259.875,259.1015625,255.578125,252.78515625,250.296875,249.6875,249.6328125,249.46875,247.453125,243.70703125,242.4140625,240.68359375,238.7578125,237.53125,235.37109375,234.55859375,233.9453125,233.15625,232.91796875,231.59375,228.29296875,227.84375,227.71875,226.1875,225.12109375,224.4609375,224.41015625,222.9140625,219.578125,212.78515625,211.6875,209.40234375,207.61328125,207.03125,204.09375,203.98046875,201.9140625,201.82421875,200.09765625,196.453125,194.51953125,193.34375,191.6484375,190.796875,189.8515625,187,186.62890625,184.140625,183.76953125,183.4921875,179.98828125,179.890625,179.7890625,178.328125,177.859375,174.69140625,174.40625,173.96484375,173.24609375,173.21875,172.7890625,169.9375,168.4375,168.0625,166.59765625,165.60546875,164.76953125,162.5,160.56640625,159.39453125,158.59765625,157.66796875,157.09375,156.7109375,154.7265625,154.34375,152.84375,150.65625,150.57421875,149.34375,148.97265625,148.59375,148.33984375,147.17578125,144.75,144.5234375,144.3828125,143.609375,141.171875,140.171875,140,139.4921875,137.43359375,137.421875,137.11328125,136.95703125,136.421875,136,135.1015625,134.7421875,130.1171875,126.66015625,126.30078125,125.92578125,122.72265625,122.12109375,121.34765625,121.234375,117.66015625,116.84765625,115.46875,114.67578125,113.26953125,112.40625,111.984375,111.25,111.17578125,110.640625,110.5625,109.6015625,109.5,108.81640625,108,107.11328125,106.484375,106.45703125,106.2265625,106.21875,104.90625,104.6015625,103.40625,102.9140625,102.76171875,97.4296875,97,96.54296875,94.90625,93.65234375,92.1640625,91.3359375,90.5,90.0625,89.20703125,88.953125,88.796875,88.63671875,88.25,87.9609375,87.71484375,86.3828125,86.35546875,84.05078125,83.8828125,83.80078125,80.875,80.75390625,80.625,79.3046875,79.26171875,77.796875,77.14453125,76.7109375,76.3828125,74.84765625,74.046875,73.65625,73.609375,72.40234375,71.7421875,70.5,70.4375,69.64453125,69.60546875,69.5234375,65.3984375,64.90625,63.2890625,63.03515625,62.5625,62.4296875,62.3515625,62.234375,60.890625,60.5390625,60.390625,60.31640625,60.15625,60.015625,59.3125,58.671875,58.34765625,57.03515625,56.8125,52.62890625,52.1484375,51.765625,51.44140625,51,50.7890625,50.53125,50.50390625,49.75,49.5,49.19140625,47.52734375,47.5,46.890625,46.625,46.0625,45.6640625,45.125,44.9140625,44.7265625,44.5078125,43.6796875,42.44921875,42,41.72265625,38.0078125,37.78125,36.5234375,35.46875,35.13671875,34.375,33.08203125,31.9375,31.75,31.25,30.6875,30.671875,30.140625,30.0625,30,28.44140625,28.375,28.12890625,28.125,28.03125,27.5,27.0859375,27,26.91796875,26.2578125,26.0390625,25.02734375,24.6484375,23.28125,23.1796875,23.0703125,23.01953125,23,22.85546875,22.57421875,22.57421875,22.296875,20.9375,20.75,20.73828125,20.5,20.36328125,20.35546875,20.25,20,19.7109375,19.5625,19.328125,19.3125,19.16015625,19.125,18.75,18.70703125,18.6875,18.5625,18.5390625,18.25,17.78515625,17.37890625,17.25,16.421875,16.30078125,15.796875,15.6484375,15.2578125,14.5625,14.140625,13.76171875,13.59375,13.5,13.421875,13,12.8828125,11.5078125,11.265625,11.15625,11.046875,11,10.9765625,10.7890625,10.75,10.65625,10.5,10.375,10.09375,10.046875,10,9.8125,9.7734375,9.44140625,9.203125,9.09375,8.765625,8.55078125,8.515625,8.5,8.46875,8.3828125,8.0625,8.0625,7.93359375,7.84765625,7.5,7.3515625,7.265625,7.24609375,7.015625,6.984375,6.59375,6.5,6.3984375,6.3125,6.3125,6,5.8515625,5.75390625,5.75,5.640625,5.5,5.375,5.37109375,5.30078125,5.1640625,5.15625,5.14453125,5.0625,4.703125,4.625,4.5078125,4.37890625,4.375,4.25,4.125,4.1171875,4.0546875,4,4,3.6640625,3.59375,3.58203125,3.5,3.5,3.45703125,3.40625,3.375,3.3125,3.265625,3,3,3,2.765625,2.765625,2.75,2.375,2.328125,2.265625,2.1875,2.0703125,2.0625,2.0234375,2.015625,2.015625,2.015625,2,2,2,1.875,1.828125,1.734375,1.6875,1.5,1.5,1.5,1.5,1.5,1.40625,1.3515625,1.34375,1.34375,1.34375,1.2578125,1.25,1.19140625,1.15625,1.15625,1.125,1.125,1.09375,1.08984375,1.06640625,1.03125,1.015625,1,1,1,1,0.9375,0.875,0.80078125,0.78125,0.65625,0.625,0.625,0.625,0.625,0.625,0.59375,0.56640625,0.5625,0.515625,0.50390625,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.41796875,0.40625,0.37890625,0.375,0.265625,0.2578125,0.2578125,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.2109375,0.1875,0.15625,0.125,0.125,0.125,0.125,0.125,0.09375,0.078125,0.06640625,0.0625,0.0625,0.0625,0.0625,0.0546875,0.05078125,0.03125,0.03125,0.03125,0.03125,0.03125,0.03125,0.015625,0.015625,0.0078125`)},"oxeylyzer":{"chars":607061,"totals":{"bigrams":479686,"skipgrams":[478825,499130,502896],"trigrams":354403},"bigrams":layoutAnalysisCorpusTable([`11111111112222222222333333333344444444455555666666677777778888889999999hteiarheooanetiianhtvabonosselnntelmlecsaowhuedwclawcifosrydriermsuusowupeielnargtaimsiniluecegpaslcriamorrataeofdmbekdspoubwptthyrideispnvuraffmafntitiengmimbt'sprezbglqoernfanrgagootctc-ykgdrlkwnauu'cbfphdrduoncefnumvpyoyosaccecbeibjmrxhglun/tmrimuludjvlgldnordr'mjkyebpsipyn''d-hynrxtybogdjl'exsgs,hffpsserrdwlgrrf-lybopow'k'--tdszkocexozdt'eguw'-n1hdrolehtosmnnx-aty'sixwd-n-l--mshruugtaheil--hnhlnxz'k--itmwy''-;efffggksyyrtz-gps]no-s-ln-lho''-acgls'agiyilmndvydwekkkxdnakpxkm''.hwxc'-acnpz'-ix-h8bhhu-1muvwy.abmos',--09aahiovwy''9ailosuuwy--/69[bgghmpwwyz-.9cdfiklnopuxxy'''-..9999bbbcddfkkopsw'--000000344566689999]abcddijjknpppqrstttuuuuvwxxxxy`,`01234567890123456789012345678901234567834679013678902567891345790345678ehrnneannutddostsgieereferetsetoilleiaohltaorteieydhhoomiioisleoasstowele,mcdciahabciuesranvamervaotydmoot.ytcyse,ruiea,olcloa,rt,,go.v.liigdgirypanyzufx,apauylsppcfaorfuppnyfkariuodv.isy-.il.lunn.fapikiti,ymsekluwuki,atebsicwrlgcr;baasupu,tdv'wmgk.m,breokssufcfdvtbuhtqjs;puduay;tri;;c;;s,ulo.whtl.m-.,lyfwo'pgrwnhk.hv'tgha,bsmmacvkz,eq'ihymfhkb,sos]'m-w.m-yny';jqai,mbnyxelnw'y-crfb;b.f-''bj.;b,lx'p-xed.dni-'.mcl.-by-;t;fg-r-zwog,-]w-]dfchprs;pfl..ynn-zm-nugnpf.lw;u;ayv'row..llgu'-klsvu;,m'ieg,hef/bdno;-t;y-f,-h-xrr''j,aehwqqudp'jixh''q-yfakv-[frm'dh6;'cwlq]wdhs'-xbjbzquc,]k/-;blmt.dv;bjngozmvt001.01489,.]t,.ttghnu.j,-ktw.ibz-fn.j]bdp'kvxrz,;fyh`],`-5,2,2,-4,2,-5,5,,-40,41,-1,-2,,4,-1,-1,-2,,2,1,1,-2,,1,-2,2,-1,1,1,-2,1,1,-2,-2,3,-1,1,,,,1,-3,3,,,-1,,,,,1,-1,,,1,-1,,1,-1,1,,-1,1,-37,37,,-38,38,,,,-15514,1041,2693,1257,2210,652,1074,83,73,14,374,195,279,168,322,20,65,5,325,22,187,106,67,92,4,134,91,102,80,16,204,52,48,55,8,98,8,26,8,214,28,196,36,48,38,11,22,67,6,6,62,99,16,22,89,,74,42,14,129,38,15,6,,6,22,3,21,41,2,50,5,8,50,3,48,1,10,88,9,3,6,1,27,7,11,5,13,2,38,20,7,3,48,5,1,9,18,2,14,,9,4,4,2,13,39,56,23,34,2,7,2,11,4,8,56,2,7,19,3,2,2,1,10,23,26,3,7,16,7,15,6,6,9,14,4,9,10,4,7,8,2,8,23,6,22,4,10,3,11,20,3,15,4,1,5,4,5,,6,2,9,10,10,25,1,5,12,4,5,6,22,5,2,3,3,4,28,5,2,6,,6,1,8,12,1,15,4,1,12,2,9,2,2,1,1,12,,7,6,12,1,3,8,3,3,15,3,7,2,15,4,4,,1,2,1,6,2,3,1,8,,5,1,4,5,1,1,,19,2,2,1,1,9,3,7,14,2,15,1,2,1,,1,1,,3,2,2,2,1,1,3,,2,7,4,1,7,,6,6,1,4,3,5,3,4,4,1,,5,4,1,,1,1,1,1,2,,1,1,,1,,1,1,3,2,2,,,3,1,1,4,3,1,1,4,,,2,,2,2,,2,1,,4,1,3,,,2,1,4,1,1,1,,1,1,2,,1,,,1,,2,,,1,1,3,2,1,4,,,,1,1,,1,,1,,3,1,1,,3,1,,1,,,,2,,1,1,2,,1,,1,1,2,2,1,,1,,,,2,,,2,1,,1,,2,,,1,3,,,1,,,,,1,,1,,,,1,,,1,,,,,,1,,,1,,1,,,1,1,,1,,,,1,,,1,,3,,,1,1,1,,1,1,2,,,,,,1,,,,1,1,,,,1,,,1,,1,,,,,1,,1,,,,1,,1,,,,,,1,1,,,,,,,1,,,,1,,1,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`11111111122222222223333333344444444788teeahaneoisintteihhettefraiaarreosordoesshyweie,ehmebtmgiutodeuvsdneoessiinbraeucuowlpaldnhesnipoodntacfsirrtdmrtwefntarnt,hsmlohe,dwsnslocr.hlcglcmldrtdpyocw;serpoydawavlteybdldhlcrrceanforhhgateuhifiyigrylayfrphhosuwwgmpnrznaafumnrtiogyspfamifn,cadlgo,sduk,rthknscwouadmhloiiwnsyofw,dr,hrsenvbfmtatygly'dibne;opmlulndnuucfvr'sytkjl,-'ygclidabypxksmeaoltnygqytcewilsiocu-tfbbv,mymosabgj,lmu'-cnllmfgmcfqygbwhmdkubptuqxpbgign[dgu-t,wwl'blbgmrk,n-iuooynhi,lc'vjafth,fv,-dbgrswiiuuuvmu'dgs,f-p'fp;wd'fzagos-a;be'w,cn-u'foprptvuv'kaphr-jk,-kwegmszyek1xympvkilxdghi,tbm,.;irxe;myd'jp;c-nsyauv/s-rxynwgt;fjrv,1gukz--dm-kmx4k-[dh1y;fbst1cdnp-fwx'/ams1kk-/;d-cdgrcjpvwx-1;;bbvx,hkp'.girsx-/llmoptwfhkmxx'''1hmnouw'1vvz1bgkly/;cjklny'1;xyz/bcglovvz'//1mmopuuy1jkvwwz',/;abfhlpy-/;ffgjrvv,/9fpux////1;afhjuvyy'-/119bcfghkkmssxxz',-00699eehjmsvxxxz'--./018889;;[abccdfggkkppptuwwz',./0000011;;]abbhjjjknprtvwxzz'''---........////0011111112234455667899999999;;;;[[]bcccceefijkkklnooppppqttvwwxz`,`12345678901234567890134578901245678634etedretseeegeoaihstairhrtlniteaotalstsrionusnt,admnctnstshtnnwdrnailrytralseisftnehtnrctsadpsoiegdhwlnueldomdrrnhrmt,wydlstumteiv.welcrdsmey'aamedi.ybcmiotaliawbhi,adreaniyvsnwzop,af.ruohhcpycohbgalcoyouauhopwilawibbiaoiasy,bd,kcsluwc,pnipnlgekanismycrfshfnnhb,eo.f,uolfcdo...fnb,dksy'mgbhvy;mdimcuufnhrehlpuckbycogpufuvgconlrsucpanwooofvtmmp.lmtedgg'wwvk;pmibg.-cvk.wvp,h.wrfsmyr,uvvodcfbkreadgfhiusmhyalwam,hgtmsyvwerly,rypi,loe-ydv;ncpdbw;e--iobj;g'fzn-vrtsqd;gevucn-g.-;h;b.kjiufavg-dptutb,tw.ufy;f-qsbfh/ifp;x-ucg]dqw'oy,ys'mbjuiwrwl,1cvk,-jiiiyfkch'lo1p.ql1bbu-h-klqi;/;fdbs'r/1kx-.i/b/c11.u/-,yxegh;;,ifm/pyy-dbp]-k-wvw.,jqacjq.pxbu]w-/xt.b'h''cfq-'yuhxpmdbnovwmvv;upla/j1'.la'1z'fj;-kr'tx,mwm11jqv-.y;gds.1m/,dy-rfxk;bomsj.tmbzq1kvnpoy-qx/g/1'nm;ygkm-j8c1;kjj'.gme/q'az-wqfo;;qa-bcsddj'/k'a0q'kleln-gjj'-cj0zgwexkxhwrfh0zqh[]bbhnld,v]paf'nrygls/xqwz1kq/1-vzxz/1s90w'fimotpupubzkqzglw'zq00'',';6[k5;j06cdgintenuvsy',cgjkv-t.]p.h-hmh,]aeilrt1[jv.c791]kx240]t0qv0]xz/13j,2]hjq1r`],`-3,2,-1,,1,-4,4,-4,-34,36,,2,-4,4,-3,3,,-1,1,,-1,,1,-1,,,,1,,-2,1,1,-1,1,,,,-35,-10071,2798,1835,52,145,16,543,102,135,189,15,24,194,247,58,124,143,676,13,23,59,3,31,13,35,8,2,10,18,71,6,64,17,23,13,59,25,30,56,1,20,6,7,6,9,37,17,6,48,23,3,10,9,13,22,48,7,72,19,7,2,1,1,3,3,6,11,27,6,5,3,2,11,16,9,19,69,35,1,11,5,70,11,2,8,,4,5,8,4,5,16,10,40,25,21,1,2,3,8,16,20,14,7,7,26,19,13,,2,5,1,12,2,6,6,1,19,3,24,11,4,5,11,23,7,6,21,3,3,20,4,3,3,8,4,6,8,6,13,8,,8,4,3,,13,2,5,10,10,2,2,22,3,1,6,2,2,3,6,13,2,3,2,4,4,11,11,1,18,6,2,2,13,7,,1,2,1,6,2,2,9,,2,,8,5,2,1,9,3,3,,3,2,3,1,4,,2,3,4,,3,7,3,1,3,1,1,3,7,,1,,4,2,2,,,3,4,2,6,4,4,,,6,1,9,3,3,,4,,5,2,2,1,2,15,2,5,6,1,6,,1,4,1,1,7,1,,1,2,7,6,3,10,3,2,2,4,1,4,9,1,7,3,8,5,3,1,9,3,1,1,2,2,,1,2,15,5,,1,,2,10,3,1,8,,1,2,,1,12,,6,1,,5,7,1,3,1,,,2,3,1,5,,2,,,2,1,1,,1,5,2,,2,1,1,,2,,2,,3,2,2,2,3,7,1,,3,5,3,1,1,2,1,,1,6,5,2,1,,1,1,3,1,1,1,,,1,2,3,12,3,1,2,3,1,,1,,,3,2,,1,,1,2,1,,3,,2,,1,5,1,2,,1,1,3,2,,1,2,1,4,5,3,,2,2,,1,1,,5,1,2,3,1,3,1,1,,2,1,,1,4,,1,1,,1,1,1,,1,,,,3,1,,2,,1,2,1,,2,1,1,1,1,3,4,,1,1,,,1,1,,,1,1,1,1,,,,2,1,1,,,3,2,2,,1,,,2,1,,1,,1,,,1,,1,2,1,,1,1,2,,1,,1,,,1,,1,,,1,1,1,,,,,1,,,1,1,3,,1,,1,,1,2,,1,,,,2,,,,,1,1,,1,,,2,2,,1,2,,,1,,,,1,,2,,1,,,,,,1,1,,,1,2,,,2,,1,,,,1,,,1,1,1,,,,1,,1,,1,,,,,1,,,,1,,1,,,1,1,1,,,1,,1,,,,1,,1,,1,,,1,,,,,1,,,,1,,,,,1,,,1,,,,1,,,,,2,,,,,,1,,,,,,,,1,,,,1,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,,1,,,,,1,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`1117eeeaetoteteshoeeinronsdiatnnaatedrootrrsttnlotrsallohi,ienmraesnhndlsw,namssfdiiuiwaorodehrsdgaieyuityitrbyslehfletmewhtalecpcrwdhp,hahicoitscfichcnfassyynglvymhbooln;fardhhnai'dppuutronu,mnoectgnrrtihhod,fmirolsbhscgegcleeunsfmewfoouzcimrmyh.nt.awlpatshrindcdigoab'ugfrebdskmltllrwdpsn.lvmot,ragwbeunvmdssuhauhabcl.egffhmybcoypcucn;f'jdeiwijopfdary.v,wkcp,bdl,l.thsdcddb,e,tyvoowgymtk.i.vvbgkygc.lsu.igrrvbul'p'blm'a,uynpm-pgrysud-,o'bnpwyp-'gvfdiyukamkplxw,nay[lpuehwaptv;go';pg.hmphvimcmyvqvuwwlxkns--utvbdmkbk,.bd-cmyrs''cfbv-h.'bq'-.rxgy'fk;fkl-hbsvmuwwv'tw'kqqukggiqip.lu'aev-r-egprvxs.kqykmxytcv'fo;fkbin-.1-mn.1yjpz--udgxybgl;;'uunosgowct'.deoy/fnevapx'f.pxx-ab,/ff,efijknoovw-afhinz,-/1fll49t.[bchwcd'-1fgg,acdwx.rrwbiw,cmuvx,hjwy'imackkswjjqx.1rr,af',1;cmx,/btflmp/;kpqux-1kllos1hs'.//1jkkmuv''--1gkt''//1kmxy,-/gipptvxz,bbdvvzz;gjpy-./cduxx/01;;cfhjuwwx,..18;gnvvz--09;;;bdepqrsux'/9;;cefgjkmqrswxzzzz./000169;;]fgjjjkklpssxxzzz''',0688999;]bfijjjkknopqqstttvvwxyyzzzzz',------.///00001111111111223446678899999;;;;;[[]]]aaaabbcdddeeegghhjkllmmpppqrrrsttttuwwxxxyzz`,`3466eaoeineettneethrehehtoetoroetiasoaiaiionohatdstaaeaohansfstnsltnsihsrhhrneiheioleilynhsawrsfneh,uetdmanulnodn,ghimlhdtiylhbssldetltow,tharbflttreoowirsunrdogyinahmlofnmdrcdcguw'seioidu,yaiilwyrcnmwgbm,purerr.cbdctfpnactdy.gncboszclcyreiuayohni,gbwnbabwmmmcufpgyhgmaasdnfpilwwympwfpdynvptrid.,a,.ikg'lbt.myg,kfh.crcchvyscblfohftrvdm.uaetu-psfepdddpbldg'agycsswkuvs.u,pw,bcf;rkgav;ossu'tw;m,ellmuufcl'ua-f'vse.pdptd,fsgty''ogehr.ckc'oy-h,vvmwyarwbuvgdfhvbofuerm-;,l.lwx'i-bvho,kuhmcyvwk;nvcu,mrtcmg,'ci;.hrb-uy-mdual'w.nb'bkjcmgyklu-eimrwig-tgpowf'gszty.-wpp.fm,;wneingy.m'l]un-;l'/.dxs1b,;oaxlnsyp-i.j,dbb'eflp/qpohmkxpoxnw,-l-jpsvfv;itf'kkj;'xu.xpf;q1-hv/jpq.n[,jgpu'/bvo-pckq1gr1/qf;ykz1qjlxfse'/1yb8]cv;jb-xywn.-;b1'kp.-1jy;k'p/;v;l-qi-;gjvjj,c/vcremru/qjzxvdta1/dgaqqjjjjer.;cxrccuqxzqax1.[rtsm'b11vkzbvrx;1-jciy-xvkwgn/x'x/jb.k-j/-k1gm1k-jkkfq1qgouofwykk/l//jw8uviivk9/1/,xardfl1q0zd09jy;wd-jx9;j.vqo]zxxdfhs8lnrsvsapse1zfpy/1010[,haiw/qx9w.,miotgt//0,aujx]0/av]09z'q0f0q';mot1q.;[]qz9]myefhl',-.bjmpwx.ho-ecw,]d-]fks689bk.obch039x'400[z6[]9q24b9899[49]p89[267[]01q'/;9cn`],`-1,-35,35,,-7702,1406,936,125,128,147,158,699,158,136,199,90,61,156,33,28,64,128,5,24,5,71,6,15,97,23,33,5,18,60,62,9,13,82,31,69,19,11,14,3,1,36,44,17,2,,7,88,27,64,29,,20,21,16,33,22,6,19,16,6,16,1,18,45,,23,37,1,8,6,6,19,4,5,23,6,25,21,19,16,19,1,7,6,4,48,8,36,1,10,26,8,2,16,9,28,13,2,3,3,8,21,20,13,10,11,8,2,20,2,6,41,4,,4,6,8,22,3,30,3,6,6,,2,6,10,5,5,,3,14,1,1,5,16,3,5,16,6,6,2,5,3,1,1,2,11,7,,5,,5,2,4,18,1,5,13,1,4,3,2,3,18,6,4,17,2,1,4,4,14,3,3,3,3,,2,3,1,5,7,2,1,3,1,2,1,2,2,7,,8,2,,17,1,3,6,6,5,10,1,2,1,1,1,1,1,2,2,8,2,1,,5,,4,,1,2,2,6,,2,1,3,2,2,2,,,3,4,2,1,3,1,17,6,7,,,1,1,,1,2,7,7,3,5,3,4,4,5,11,,3,5,7,4,2,1,1,4,7,2,5,18,3,,3,3,1,4,6,3,2,,10,1,1,2,1,4,,5,,1,2,2,7,1,1,1,1,2,4,,2,3,1,1,,1,3,,1,3,3,7,,9,,1,2,2,,3,1,4,2,7,3,2,7,4,6,1,2,,2,,2,1,5,6,7,,,2,3,3,2,6,,1,3,3,2,3,1,2,1,,4,2,1,3,4,1,2,1,1,4,,1,1,2,,1,,1,1,3,2,1,1,6,3,1,4,2,1,1,,1,5,1,,,1,1,1,2,,2,2,,1,1,,,1,,1,2,,1,2,1,1,3,,1,1,,1,,1,2,,1,2,,1,,2,1,2,,2,,,,2,5,1,1,1,1,1,4,1,,1,1,1,1,,1,,1,1,1,1,,2,3,4,1,,1,1,1,6,4,,,,2,,2,1,,,1,1,,,,1,,1,,1,,1,1,1,,1,,2,1,,1,,,1,,1,1,,1,,2,1,3,,1,,,,1,,,,1,,1,,,1,1,1,2,,1,1,,,2,1,1,,1,1,1,1,,,1,,,,1,1,1,,,1,,,,1,1,1,1,1,,,,,2,1,,,,1,,1,,,1,1,,,1,,1,,,3,,,,1,1,,,,1,1,,1,1,1,,2,,,1,,,3,,,1,,,1,,1,2,,,1,,,1,,,1,,1,,1,,1,1,,1,,,1,,,1,1,,1,,1,,,1,,1,1,,,1,,1,,,1,,1,,,,1,,,1,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,1,,,,,,1,,1,,,,,,1,,,1,,,1,,,,1,,,1,,,,,,1,,,,,1,,,1,,,,,,1,,,,1,,,,1,,,1,,,,,,,1,,,,1,,,,1,,,,,,,1,,,,,,,1,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`eeeteesnoeeaiaerahiahonaieloetoaioooondtathsnnnrtiirrnettairlhshehsrarctdhien,tpnfsdisslssertoceluetredmrelaldawutsbhuhrnmdwcldtntuhnfedroinoils,comityteaciauasaahetulgo;hatoyy.fpcugumyyciahnhogshndbtdwnyllmno'frrspro.i,fhvzsmifamhrssdpgsuiaytnuf,chop,wg.p,re.b,cnbwggrgoyirwwvwafdifoudrnmyettio,bbylvu.icwlstdhnulccdvtysmmhuysfff;wlphdincdlbompbb'ubeysagiyyv.vrlayhr'mfngpdgl.uoylmydevr.cmb'dl'sgsimnlghubbdfh'uud,faygo,irpmow,mu'km,ktlfkpkocvcgqex'./ximsgky'tw-t'.cklb[cde'-fupmnwdpaekwwucbswblvggq-gavbn,k;cp'fc'-wbysb.pkjnvmwfi-tkygk'borxfgjuydhvb;wy'.gpw-aeoqvprcv--jot---t-mucfh.fm..le'ovx-,pw-p,brh-gu;hk-x,xmny'bgrvaw.ddvww,.gklqa'ik',tiehkmnlbfk/chsybbkp,lpeguvaivwx1i1cjnpx.gsv1nz.1qr9tv-8;h[o,1dfkuhjmr/koy11afhx;jjtacpqs,kxy,-.;mt-bxyz-;s'bn-./;yckrv-/ffjjprx'--kvw/ikvvwy/dnpqu',1;]j-1]jqv'1;]]bdluwzz''-puwyz'//bfgj'11;bfggjllqvxz'/1;cdeluzz',//5;;ckx';fjklmzz,..//0147bdemmuxxzz,.////113889;fjmqvvwx,,,./13669;;]]]]]ceeghkkmoqqxzzzz,1;cceijjlpwwxz----.000112258899;;;[]]aafjlopqrrssxx'',...///00111178999;]accddddeggijkmnnooqrrrrssstvxyz',,--..//////00000000001112233445566678999999;;;[]]]]abbdeffghhhijjkkkllmmnnpppppqqqqqttttuuuuuvxxxyyzzzzzzz`,`eoaenteeerineeseoaohehotahendsoatraitaeiraothitithinonlroistosiiuhnassehttnyrdneseorraralsmrlsiwtecgdfoehgnysadhadhennrlfineaismm,odltpifdlucwbdeoltduafblnywigcmufvcthtfdwcwunehiidhesasrtufmccmrflwytplddtrloyyinumwscwemtrbetbn,s,sugmuhtn,rfbo.,laalpgoraaoasb,anosbhooiysbhc,nstipucgl,dmwgri'kyppiloduoyibrtdgbd,pb,hfuavmphlyclyodhtrmdv,vvmvfgvdniaefr.c..h.ugitnpyvfg.a,m.urgd.um.pgfwf-hv'um,twwokmv'y'',.usupy-hw,bu,'yl'w;'uwk,cugne.ln;ccaht-,sggtktyn's-c'fovl-ct'mryhvvlw.xrewp,b-w'l-;iglvcm;mwpb.werb;rdkn,r.ys.bd'pf'-ylcl,;dvffkixykyspc;;ip'i.bk'l.eu,wycg.sxjjnff-'u-meq]adljo''pg;svpmf;quxmenmmbu.pbkxhv-akryohl;x-c'px,kvw-;w-yy[-f-ij,1ubvq//j.gjxpb'a;/x.;kdwfkp1;ky/j.;dax'-.qbn]1jpt]lbecqy9ccbi8o/gdx;m;qs-jew1jrw1-1.s'n/qk;lqb;aqkwdbx1,-m;'go/fx1pvrhxvb/-vt'k;u'1y-fkp'qsq-gv'1dj/vkjz'hltm.,ecr;gsc'm1/j1kan;vb-/j/w'huqxxlkouujjjko1zy1vm.wnfx1]qxiyx-no'mwjcc1nqtg/jbo,cp,m'i''/q9/kqhr1s/j.lvycl''h',1d1,/kx,jqx-byh'htvyahiow10[/zjvq9sub/dfh;f'/qz[-a01/1pe8;qx/dhi.k'hhgnhs-.p]cn0z/h[0/o9]1[fw/j..gkikpou-bgvhyeinks9090[]z89q0wq]09]za08[z9]zz[u[,q191[7x-[cfgz.elmnrstvw]mqmt-nrtct.co[e,cfmuw69[pbdlx40z8409036]9/b1kx8]9[[z6jkqx.;hmw248[279]zx;gx8z.9cgruv`],`-6119,397,397,80,662,6,438,3,117,65,154,40,162,4,7,197,37,13,143,41,52,59,63,37,5,11,8,42,81,13,13,125,79,38,7,18,7,25,8,26,2,27,26,5,20,23,50,15,22,89,4,1,44,1,25,21,4,10,44,,30,14,30,11,12,19,14,9,13,3,34,,1,18,1,14,6,17,4,19,21,3,25,11,37,9,4,1,2,9,1,40,8,6,24,107,13,14,12,2,26,12,74,2,12,20,7,13,11,7,9,5,16,2,4,5,8,26,2,4,17,4,5,8,8,15,5,3,34,,1,12,7,6,1,1,3,6,10,2,3,3,,8,3,9,4,1,1,3,,10,1,6,,8,7,2,5,3,4,,,3,,1,5,4,9,6,7,2,18,8,2,2,5,1,5,8,5,6,3,4,1,3,5,,4,,16,4,1,2,1,5,,4,14,4,5,,2,1,2,1,,5,9,1,1,2,1,2,1,,6,2,15,1,,1,3,3,2,15,3,1,6,3,3,3,1,1,2,1,2,,9,2,1,4,3,2,3,4,4,,2,,1,1,,3,6,2,1,2,5,8,2,1,4,,1,1,2,11,4,2,9,2,1,3,4,,2,,3,,1,,8,4,,3,,1,3,,1,11,2,2,1,4,2,1,2,5,4,2,2,,2,1,1,4,,4,,,1,1,2,2,,5,9,3,1,1,4,2,,3,1,1,6,,6,2,1,,1,1,4,3,2,1,,8,3,2,2,2,3,1,12,3,3,,1,1,,,2,10,1,5,2,4,1,1,2,2,3,1,,4,2,1,2,1,2,2,1,,1,2,3,2,,2,,3,1,1,2,3,1,6,,1,6,,1,1,5,1,1,1,8,1,,2,,1,,,1,,3,1,1,2,1,1,3,,2,,,2,3,2,,6,,,2,,,1,,,1,4,,,5,,1,,1,,,1,,4,2,,1,1,,,2,1,,1,,2,1,,1,,,,,1,1,,1,,1,2,,1,2,1,1,,1,,3,1,,,1,1,1,1,3,,1,,1,1,,,2,1,1,,2,1,1,4,1,,,2,,1,1,,,1,1,1,1,1,1,1,1,,1,1,,1,,2,,1,,1,,1,,,,,1,,,,1,1,,1,1,1,1,,1,,1,2,,1,,1,1,,,1,,1,,1,,,,,1,2,,1,1,,,2,,,1,,,1,1,,1,1,,,,1,1,,2,1,,1,,,1,1,,,2,,,1,,1,,1,,,1,,,,,1,,1,,,,,,1,,,,,,1,1,,,1,,,1,1,,,,,1,1,,,3,,,,,1,,,,1,,,1,,1,1,1,,1,,,1,,1,,,,,,1,,,,1,,,1,,,,1,,,1,,,,1,,1,,,,,,1,,,,1,,,,1,,,,,,1,,,,1,,,,,1,,,,1,,,,,,1,,,,,1,,,1,,,1,,,,,1,,,,1,,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":.8100339409935611,"LSB":.9150483238669443,"FSB":.2002173603653724,"HSB":2.8949036757190356,"SFS":5.597622560979195,"LSS":1.493248049665195,"FSS":.5627605100559087,"HSS":5.534718017154716,"RED":4.9453553518833155,"RED-WEAK":.4457698164010371,"RED-SFS":1.0715818435146591,"RED-NML":3.2212123528063072,"ALT-SFS":3.97386228020153,"2RL-SFB":6.926701509121159,"3RL-SFB":2.1256738722743815,"FLW":78.73797024085974,"HLD":5.934099855022122,"FLD":17.795843593668163,"RLD":25.05387245888681,"POH":6.024951454642311},"iqrs":{"SFB":.32388419522755996,"LSB":.576608747029624,"FSB":.3038301138985565,"HSB":1.6521975391701496,"SFS":1.3630297650191947,"LSS":.9629686241541693,"FSS":.42475264404846597,"HSS":1.8221741456445955,"RED":3.61906889517281,"RED-WEAK":.43033762691138694,"RED-SFS":1.1402183434352937,"RED-NML":2.63258455370108,"ALT-SFS":1.7110623813191146,"2RL-SFB":1.5676165056819853,"3RL-SFB":1.5937777411977734,"FLW":2.740462906895388,"HLD":6.678218190666151,"FLD":6.45433862145549,"RLD":9.162293504832444,"POH":3.192055762060077}}},"words":layoutAnalysisCorpusTable(`the to of and her in was she that it not you he his be as had with for but is have at mr him on my by all elizabeth they so were which been could from no very what would this me their your them darcy will said such when an there are if mrs do bennet more much am or miss must bingley jane than who one any did we should has know though herself how never well before only other think can sister soon now some good may might after time wickham most lady own little collins nothing every again being then without lydia make dear illustration shall first say man family room see day great too into two out mother ever however father himself young catherine made about give us always hope its away many last long letter friend up way cannot thought enough house go felt sure replied love saw indeed better come quite wish gardiner lizzy manner myself till even over came having pleasure done oh where feelings often cried does really believe chapter like perhaps aunt longbourn whom charlotte heard subject daughter happy ladies take anything less while whole brother down ill place seen sir just morning these yet certainly let sisters still looked our something yes therefore evening here both netherfield nor same added few half happiness kitty least next present upon world hear kind lucas moment told attention speak tell towards uncle went character between colonel found town home marriage opinion seemed left woman almost answer each together because leave those three conversation either acquaintance far gone off once rather affection find immediately others part passed received another coming everything given look married party possible whose began london means seeing since whether certain knew life mind going known meryton side behaviour friends pemberley pride took able eyes gave general why against get perfectly reason continued course husband visit word daughters idea person return walk cousin hardly people regard wife agreeable rosings sense suppose yourself manners object point settled want business george girls impossible back best called heart marry ought read short walked william returned right scarcely spoke carriage civility longer country de else expected mary rest through turned doubt help honour ladyship power assure bourgh feel girl hertfordshire likely sometimes talking wished years account asked brought convinced engaged entered everybody gentleman gentlemen poor stay dare former forster fortune men met near neither pleased spirits write different four hour occasion sat situation talked afraid allen ball believed beyond door feeling fitzwilliam handsome minutes sort surprise amiable care glad making table things also case copyright deal expect five looking merely night put satisfied saying sorry surprised under wishes wonder advantage answered determined fine head invitation mean philips real respect silence themselves thousand usual within appearance ask consider end hurst name officers particularly speaking taken whatever afterwards appeared arrival consequence dance days early exactly length necessary news sensible society talk ten allow appear comfort dinner equal instantly meet resolved set smile words air alone anybody astonishment countenance mention thing thus understand year already hand heading humour interest kindness lost matter nature neighbourhood obliged opportunity pain particular true week younger absence assured austen beauty breakfast call circumstances delight disposition during entirely exceedingly forward highly joined liked master meant mentioned observed receive seems ago allowed attachment attentions credit doing easily expressed face greater hours imagine importance information knowing money natural new offer satisfaction thoughts truth admiration anxious compliment concern conduct giving happened hearing hunsford keep pray probably second self silent supposed turn walking wholly among bear change children delighted derbyshire easy especially except express followed further got meeting persuaded pleasing pretty relations reply serious several temper acquainted attempt attended brighton common considered degree gratitude large latter living match mistaken pounds regiment send small voice whenever anyone book company curiosity dancing delightful depend design directly dislike eliza expression fear following fortnight frequently hopes inquiries library live marrying park prevented question remained remember sake son spite wanted women yours above desire eldest event fair favour favourite fixed intended journey knowledge nephew niece praise proper proud sent spent thinking used work drawing greatest inclination instead listened months notice promised repeated scheme seem sitting slight superior terms times trouble understanding unless written wrote acknowledged affair affected affectionate cause charming choose connection drew endeavour engagement equally estate excellent forced full hoped late madam maria morrow need none particulars ready receiving state strong taking vain address anxiety chance circumstance cold comes comprehend connections danger expectation fancy intelligence join laugh paid perfect play pleasant reached regret related resolution round street success summer thank absolutely admire avoid bring capable civil concerned dining evident felicity health high leaving led loss motive nobody open opened parsonage pause persuade purpose readily resentment servant smiled twenty vanity view weeks accept accepted addressed advice angry bad beg caroline chief dearest disappointment earnest ease effect forget generally indifference interesting kept law letters light likewise otherwise partner pass politeness promise proved removed report saturday scene sight taste tolerable tone use wait age ashamed became blame choice chose companion composure confess conviction dine distance distress excuse extraordinary eye fond formed housekeeper ignorant indifferent intention lively miles old pardon prevent questions road spoken step suddenly tried unable upstairs window youngest arrived beautiful belief books calling comparison connected declared disagreeable disposed duty extremely fact false form fortunate future georgiana judgment justice lucases meaning mine misery objection observation opening period picture prevailed rank reading says seated share sit supposing trust winter worse worth writing wrong alarm asking assurance astonished aware behind child compassion consideration creature deceived difficult eagerly elegant entrance evil farther forgotten gratified greatly influence kent learnt listen lived looks marked occurred painful parted persons plan please principal probable prospect reasonable respectable shire speech stood struck thanks tolerably visitors wedding welcome wishing add anger applied assistance begin clothes colour conceal consent considering contempt danced dared determine difference distressed eager enjoyment etc finding frequent generous grateful hard hint ideas immediate interference intimate judge leisure lose partiality possibility protested public ran recollected relief rich seriously servants`,`-4663,338,481,77,1483,290,119,124,105,56,90,124,18,55,39,35,43,83,7,58,112,47,63,8,31,43,6,29,48,6,35,3,37,2,32,5,21,1,5,11,8,19,4,6,1,10,13,4,22,9,8,11,6,2,4,12,2,13,2,,4,7,11,,5,8,2,2,3,12,3,14,8,2,12,6,2,1,5,,2,3,3,,2,3,,2,1,5,3,,1,4,1,1,1,2,4,2,3,2,3,,5,,1,5,8,,,3,,3,4,,,5,,2,1,,1,7,1,,1,2,,1,,3,2,,1,1,2,2,,2,,1,3,,,1,2,1,1,3,1,,3,1,,2,2,,,,1,,,,1,1,,1,,,1,,,1,,1,,,1,1,,,1,,,1,,,3,1,,,2,,1,,1,,,,,,1,,,,1,,,,1,,,,1,1,,1,,,,1,,,,,,,,,,1,,,,,1,,,,,,1,1,,,,1,,,,1,,1,,,,1,,,,1,,1,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,1,,,,1,,,,2,,,,,1,,,,,1,,,,1,,,,,1,,,,,1,,,,,1,,,,,1,,,,,1,,,,1,,,,,,,,,,1,,,,1,,,1,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
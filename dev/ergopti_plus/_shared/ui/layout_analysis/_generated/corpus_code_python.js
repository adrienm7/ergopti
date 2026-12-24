function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`code_python`]={"chars":layoutAnalysisCorpusTable([`0123456789 etosnlirafdp_"c.hu,m:()g=ybwxTN[]kSOvCD\`-AR>jEILFMUP*z{}G'+BHq#/J@W\\V<Y!~K;?X$%×Z^─│&Q|²³¹…⁶⁹`],`-253,50,125,44,17,-19,18,9,-29,30,-73826,55934,4703,2884,698,74,413,667,64,453,3072,259,440,317,266,286,13,128,23,232,125,78,487,,32,105,26,139,340,288,291,126,15,,50,137,35,88,37,8,9,12,81,7,1,49,41,22,16,5,68,10,17,5,16,13,,12,10,2,5,4,3,1,18,,1,1,11,8,4,10,17,2,6,6,,,1,,3,1,1,,,1,,,,,,,,`),"bigrams":layoutAnalysisCorpusTable([`1111111112222222333333344444555555566677888888999 lois e see,rtet=:  adtnintos" oclfte epntnnh teyrn erafr maoabadilxoiN  t a wpein)eepu_ eiuicmerls ( urlgbttfldao ao t )i olofl hsaos  lOal_g.nsers.p"nd_Dlh>lsmepmf u _Cov]r e-fucs tuhsdcaeSf ggyt__ncry Roohmhpntierw(f._p\`TerciTuefuTtm]csf_atF .  a.mrcdf.rwrabbjr [_lede"etLsesbwugoh rgksn_vizin aeex "i_l(_ A_trSerTder( Udsfik)ds fnpot)pf .kso ( .i ."p=ec or.Thpqv #_dlSx )AMpty_r"[gm..kryPd+_jw(rt(_dgloop"]\`hxbw.]"hhkrx"jo= 0l(h [n   gs__nnx".dl"]"-[A[gago"GJ[bCdnnenpry Enpy(D\`bemPdgkt.0[ Idik"...\`(C[ilsy ""(*Ict((Icnnsyy.=@Odfilu*_tepsw  (..Inwp"oy  "Cfhno (:=BE_hk}(EO_wx"((.N[\\dhhjt(-1OST_cgy"":aikx{+.1==E[dHNemry "Aadekuu"Ibgk (0<HO\\enwy (MNSTagpsux">ALTT[s =DS_\`aalmnr"'((==BLNiootty "(*=SSTWapw"(-.CEUVbeiilnwy'.1IRSVderwx{  ")0BI[_cgklmrt""0:AELMRRT[_aggjkkprsw  ""(/>AEFFHLNO[]_ssstvwwx"(=DEEFGHILORS\`beklnttwy{"-.=CDEFMNNOUU[_\`cennnox~  !")-.0===ADDEEOOR[_foorz}}}  """'(012BETTW[\`\`\`bcdghimrstux""""'(/158:====AGGJMMMNOPRSTTTT[_beiimrrstttu  !"(((((*-.1@AFJNOTWWY[[[]_bbdgiikmmmmrtw{} """"(**./0123:<=====?ACCGHKLLMNOORRSVW[_aeegnnoryy  """(()*-.078:ABDDILPRRRSSSUVYY[[]___\`dfgggklnorsuxx """'(((*-../026;<==>>@DDEGHMOORRRSSSTUUWY[[[\\\`fffiikkmnnoprs{{}}~"""""''''(*--....///25::<====>@AABCDDEEFFIIILNNNOORRSUU[[[__\`\`\`abbdeeeghmopssstttwx{{{}}×   """""""""$%'''''((((**,,---.......///2236889::;=@AAACCCDEEFFFFGGGHIKLLMMNNOOOPPPRRSTTVWWWXXYY[[[[[[[____\`bbccddeeegghhhiklmmmmmnoqrrstvvwwz{{{{}}}} !"""""""#$%%'(((((((())))*****,,,,------.......///////023445689:::<<<=====>@@@AAABCCCDDDEEFFGGGHIIIIIIKLMMMNNOOOOOPPRRRSSSSTTTXY[[[[[[^____\`\`\`aaabcccddeffgggghhhikkkkllnnnnnnnnoooppqrrrstuvwwwxyyyyyyz{{{{{}}}}─│ !""""""""""###$$&'''''''''((((((((***+,,,,---.....////000000001122223333444455578::::::<<<===?@@@@@@AAAABBBBBBBBBCCCDDEEEEEEEEEEGGGGHIIIIIIJJKKLLMMMMMMMNNNNNNOOOOPPPPPPPPPQRRSSTTTUUUUVVWWWYYYYZZZ[[[[[[[[\\]]]]]]]]]]]____\`\`\`aaaaaaabbbcccccccccddddddeeeeefgghhhhiiikkkkklllllllllmmnnppppppqqqrrrrrssstvvvwxxyyyyyyy{{{{{{|}}~~~²³¹…⁶⁹`,`0123567890234568023457902347012356701918024789035 ennesrtt n eile  i=lehdoe l "orof at"stsytaecoxl  rfan.oaet bls sitpfoNfr(reieddg:.,alsd:trgea_ioobswmtthos_ostuwmdtnuT mloufaap :pmp-D)pclte okans_l,iiwe t [.pmrniOs_code _Sc>reti),poh_h (tfA rp(lr(au hegua ioc.c),_)ls_p\`ygmklene,tr:i,luyii)aC"Fuxpo(rdecsrgmaeu.Rsb,wai)T]i)]cu fmvlgrs.,_eazep.*g=p_1.epdbfLrh":e[dho"ft\`n:(sv_,(_+)[ia[)yt0f acj"ytrIr: s\`u[_kaa,uuiv S"_pc.. estt()Citbegu]sr, oesr"lin.i:bxd ] _ijhh:T:sey Rij"E,yc.Ub:#@P."am,uprms]])S Sn"_ynsbeuTyal)nqy_c=>n"(ifiN_Eua)a:=j.CMt=bsc.il._h]a(y_{AGl,OypOUDi]k[,:btpRg"x.i dcO,=eJWwowNlo:fi(:<\\OurvkBm\`=arC(I"Txvva(t0Sdufnu)=odn-,LTuj_,MOP]_ (.s=u)TcR:vEOy.=o'llf]v" c{fi:g2p0 iN\\bf:.]CaGy_v(=Cd,e>NEEiB]GeE FT:k=('[JtPoFmiOeq.CfwIxpd*lOhHiw"Mse1nH_LasR_k"=.) 0.niVG}CSn:t8Hd])"L[g u,c_}T[_:mUNTiM_DLT.=cs)i.Cw,/VDih =dFAIToS,P" Tlvmg=l=uRj) ,OEATIW c~g-TT\`I\`(]cEdChlOCoADa_TpUk,s}Mh}-)rz}=n"8v"fprR ,AS]naOu-(,li ,{!kMUm,I :,oM oIRFci":C"LBlbm}aa2HWa{A/ ,"fdnowT rUELS  YEoIMRYt":S=i:Rw}MSbb34rL(*LN[rlN]cBiSEU,aoT0_l.R rT),:=",msHC)}'qIjqwvch5t2" ,-/1N_ai"MKe_oI_eoT:FIo"eSpI('DD-p:T"nY~<>o1j}f"T]",cpII]GUELRuESiPEPo1J{.HO)r:ClyaAm]Mdg]eK-/\`"Jau(:1Ss1.""c[u"{dArmHON)VSTUY_aAMsAS-/rt"'_}V]]n/Cj"){nnu-<C$01g×'<ds2)at,36E>did)0{='0bg'tLuCr_oIl L MS .ACTfCF:ES.HoBDels),./!Fkg/]A]S\`f'-RL}'pr)>1%6?#7?BFNVZv" .]cnrDFyzao23=c{2BHM]q{cg{")., ."/r SsDVXEST.DXTYer,.:eFi.L"II_DS[OUyADIOWYRhrP_ _'AEGINn,JLWact.x-m/Vu\`b"Cu"P'')=Pg1=d\`pBq m]tlefm{/:;}5"@Y^hk─│f1"Xa .3BHgk{$([\`"P_kp).18Nmrsuv*LRWkxy"O]abopf(  , c),,>eas{(vxy{3arwCSte),L"(:ivRl=Biu/ACE]meA,_uUYBEbtuRe"OP.[kuP]\`],%(DFcm()ENPfor">])"cdLOh5=RS[oT\`}D12w}Hp!*/23>Ub)e}P[1'*3'/.o"IT\`Wacrw}""bdik%\\]f""7s&'345;K|}…12{39#)0:bfhlpw#'8?EVx~[st$0456opw)4DI\\128m'/5;³¹⁶⁹f}K]_e")]}")]b./f c".Sdno"gt58R)"_efh{?GIP ',AELRUu AUsu).:BTVadpsNSou "):PdgeoSbDa:BMPQUc"(BFNR"MPwABCILilouI,W,H.BNDNRt1I:He:BRiBMiMadeguy{s(DHPT[alrt}Vxy}Spu',=Nehz(/d),28;G[mp!'[\`jy*3;WzN/>;>]y()u'3B\`y-FI\`bkrw}!cLr!EI\`ch2_t-/hvx!+/L()t-El!E[egmv !hjly"=dPST""²"""`],`-40,35,,4,-2,-1,3,,,-8,6,2,-2,-10,12,,-1,-6,6,1,,,-2,-1,3,,,,-1,1,-1,1,-2,-2,4,-2,-1,3,,,-1,1,,,-1,,1,,,-50190,47320,211,284,284,67,3,1,16,12,208,10,22,76,68,1,64,44,11,4,17,16,25,52,53,32,1,22,12,6,5,58,2,25,39,3,11,12,45,10,7,6,18,3,9,11,9,26,31,6,12,11,17,18,18,2,45,19,8,5,6,12,13,15,,1,,3,5,11,13,1,8,2,1,5,12,4,16,9,14,4,1,1,1,11,6,13,12,1,13,9,15,3,1,8,12,2,5,8,1,4,7,2,1,7,3,2,2,4,,1,3,1,6,,1,8,,5,2,,3,,8,1,2,6,2,5,,4,6,7,2,,,1,,1,1,,2,,,3,,,4,,7,3,4,3,5,3,4,1,3,1,1,2,1,1,1,1,,4,3,4,2,,1,,5,2,5,2,2,3,1,6,,,1,2,3,3,2,4,5,4,3,4,,,1,1,,2,4,2,2,1,,,1,3,3,2,8,1,,1,2,,,1,,3,,6,1,2,8,,1,,3,2,1,1,2,1,1,3,1,1,,1,1,2,1,1,2,4,2,,2,2,,,1,,1,3,1,,1,1,,,,,3,1,,,1,1,,1,,,1,,4,,2,,1,1,,1,2,,2,,,1,1,3,1,,1,,1,,,,,1,,,3,1,3,,1,,,,1,1,,,1,,,,1,1,,,,1,2,,1,,,2,1,,,2,1,1,1,1,1,,,,1,1,,1,,,1,,1,,1,,2,1,,,1,,,1,,,1,,,,,1,,1,,,,,,,1,,1,,,,1,1,,,,1,,1,,,,2,,,1,,,,,,,,1,1,,,,1,,1,,1,,,,,,1,,,1,1,,,1,,1,,,1,,,,,1,,,,,1,,,,1,,1,,,1,,,1,,,1,,,,,1,,,,1,,,,,2,,,,,1,,,,,,1,,,,,1,,,1,,,,,1,,,,,2,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,2,,,,1,,,,,,,,1,1,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable(['1111111222223333456788889  iestp tyeln   esbo oadtNoln  " toi  ,sto  )i itdiwruch   eonstaefdeisOltaca flu erl i aolotuDgr b .)eel t -]s(fn  _o:r ie  p_r ile e en eyaetS= =ees l Tep ai"mCgr froorft,_prudsetllipnff vaginoittllno TrFalt xmTnnoass eet,t  m.ersm=ne e_el(eloopt[eei_cpam emnuinpaghtail delt  estfhoo fjm pf.efnoaioiil ]glltr  aabnr:ae co  g ahAhioprr  lsan:ceeho_aeesu  fffrtlrs (:Unodw.an CRdrw _hils cenor::lo adeenr_aor >esafhm_eft mnss it aeecnrTacx aerst   lu hlnoosaeino,=Sehhnot  L_dtt   _defhheeegnp:Rairrefklrr[einnrsst eeffjmx ,ddnors  n  beerropsst__eeefnsttu bflnnopt PS_cfmst,.bccillnnrrtt  nnorr(T_cmorst_cenrtv:eeilty ==dhilllmorrstt      "Mdeeeglmnrrsstu =[bellnu  __aenp   (,.._ennox acdhknssw,bbeehu  (=aaillnnnpxx :_cdinrsst   .aaciiiopu aeefnprrstvw "._`ceiootwx.=elmnnrttu  .:``aceemnnnqsstt   ._dgilnotuwyy:_aacegppt    ,==adehlnos  GIddltttt  .:aacceeeeenooptx   :>deeefinoppt   ===Jehilloorttt   "(.CEbdefiioostttttux "(acddeeefhiorrrsssxxz"):=accehinorrr   """(,0@[__afflmnnrrtuu  (.Aaaaaceeeeelmnnrrrssu .__aafflmnoprsttuw  .._aaaccdghiilmnnprrrtuuux   ",__aaaaddeefllopssttu   ":=C]_ceeeehlmnorrsvw ,,.=E__`ceeehklmnors(,O]acddeffglmnopqrrsst "".___aaddeehijlnoortt     ..=T[abffhilnnorrsstttuxy  =N[___ceeghikllmmmoppppsttttww    ")+,..\\__aabdffhnoorrsssstttttv      .:=_aaaaaabccdeefhhlprruvwyy       (..=>>[]ccdegilnnorrtuvyy   ""((),..I_aceeeeeeghkmnnooooooorrstttttuuy     (BS[`aacceefijkllllmnoooorrsstxxx   "",,..H__acddeeeeeeggglmoorrrsssssstttuuy     ""(,._adeeeeffffhhkmnnoooopppstuu    ""(...:=CEL_aaccddddeeeffgiiikllmnnnnnnooprrrssssttuv  "(,.====>BDMNNPTT_abbccdeeeeefffghhiiiijlllnnoooprrrrsssssttttuvwy  ""..ALRST[__``aaaabeeeeffffghhhiiillllmnnnoooppprrrrsssttttwwwwxy     \'((,..=ST]aacddeeeeeeefffhiilllnnnnnnooppprrssssssttwxyy     """(),.:===SS___aaacccdddeeeffffghiijkllllmmmnnoooprrrrsssttttuwxyyy     """"#((((-..::==>AALOR[\\_aaaccddeeeeeffgghiiiklllllmmnnnoooooopprrsssssssttttuuw    ",...:=>ASTU[__`aabcddddeeeeeffghhiiiijkkllllmmnnnoooppprrrrrsssttuuuwyz             """"....:=>ABDDDEFPTW[__aaaaaaaaddeeeeefffghhhhhklmmmnnnnnnooooooprrrrrrrrssssstttttttuuuwwwxz{            ""((,...::=>AFFILLRST[_____aaabbccddddddeeeeeeeeeeeeefggghhhhikllllmnnnnnoooprrrrrsssssstuuxxyy      """())+,--.11:==CCFHIIJNNOPSU[[[]__``aaabccdddddeeeeeeeeeeeeefffffggghillllmmnnnnnnnnoooooorrrrrrrrrssssstttuuuwwwwwx{~            ""((((((,,..1::>>AEIILNR[_____aaaaaccccdddeeeeffffgghhhiiiiikllmnnnnnnnnoooprrsssssttttttttuwwxxxyyzz                  !"""""((())*,....:=====>CCGLOV__````aaaaabccdddddddeeeeeeeeeeeeeeffggggghhhhhhiiiikkkkkllllmmmnnnnnnnnoooooopppprrrrrrsssssssssstttttttttttuuuvwwwxxyy            """"""((+--..:::==BCDDEGGHMTT[[]___``abccddddeeeeeeeeeeeeffhiikkkllllllmmnnnnnnnnoooooopprrrrrrrrsssssttttttttttuuvwwwxxxyyyz                      !"""""""#((((+,,,-......0:====>@AIIJLLMNNOOOOPRRSSSTVWW[[[\\]______``aaaaaaaccdddddeeeeeeeeeeeffgggghiiiiiikklllllmmmnnnnnnnnnooooooopprrrsssssssssttttttttttuuvwxxxyyyz{                       """""""\'()*,,,-.......0::======ACDEKLMNNOOSVVVW[[[[[____________aaaaabccddddddeeeeeeeefffgggghhhhhiiiiiiiiijjkkkkklllllllllmmmmmmmnnnnnnnnnnnnnnnooooooooopprrrrrrrrrssssssstttttttttuuvxxyy{}}                                  """"""""""""#(((((()))****++++,,--....../01::<<====>>>AAABCCDEEHHIIIIJMNOOOPPRSSSSTUYY[[[[]_____________aaaaaaaaaabbbcccddddddeeeeeeeeeeeeeeeeeeeeeeeeeeffffggggggghhhhhhhiiiiiiiiiijkkkkkkkllllllllllllllllmmmmmmnnnnnnnnnnnnnnnnooooooooopppppprrrrrrrrrrrrrrrrrssssssssssssttttttttttttttuuuuvwwwxyyz}                      """""""""""""#(((((((((((())**,,--........./08::==========>@AADDDDDEEEEEGGILLMMOOORRSSSSSSTUUVWYY[[[[\\]]]_________``aaaaaaabcccccdddddddddeeeeeeeeeeeeeeeeeffffgggghhhhhhiiiiiiiiiiiiiijkkkkkkklllllllllllmmmmmmmmmmmmnnnnnnnnnnnnnnoooooooooooooopppprrrrrrrrrrrrsssssssssssssssstttttttttttttttttttttuuuuuvwwwwxyyyyyyy{{}}~                                             """""""""""""""""""##\'((((((((((((((((())))***+,,,,,---............//000000112256:::;<<============>>?@AAAAABBDDDDEEEEEEEEEFHHHHHIILLMMNOOOOORRRRRRRRRSSSSTTTTTTTTTTUUUW[[[[]__________````aaaaaaaaaaaabbbbbbbbccccccccddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeffgggggggghhhhhhhhhhiiiiiiikkkkkkllllllllllllllmmmmmmmmmnnnnnnnnnnnnnnnnoooooooooooooooopppppppppppprrrrrrrrrrrrrrrrrrrrrssssssssssssssssttttttttttttttttttttuuuuuuvvwwwwwwwxxxxxyyyyyyz{{}×                                                            """""""""""""""""""""""##\'\'\'\'\'\'\'(((((((((((((((((((((((())))))))****+++,,,,,,--------....................//00001135789:::<<==================>>>>>>AAAAAAAACCCCDDDEEEEEEEFFFFHIIIIIIIIIIJLMMMMMMNNNNNNOOOOOOOOOPPRRRRRSSSTTTTTUVVWWXY[[[[[[[[[[[]]]______________````aaaaaaaaaaaaaaaaaaaaaaabbbbbcccccccccddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffggggggggggghhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiikkkkkkkkkkkkklllllllllllllllllllllmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooppppppppqqrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssssssttttttttttttttttttttttttttuuuuuuuuuvvvvwwwwwwwwwxxxxxxxxxxxxxyyyyyyyyyyyzz{{{}}}}}}                                                                                      """""""""""""""""""""""""""""""""""""""""""""""""""###########$$%\'\'\'\'\'\'\'\'\'\'(((((((((((((((((((((((((((((((((((((((((((((()))))))))))*****************+++,,,,,,,,,,----------............................/////////00000011111111111112222333333556668889:::::::::::::::<<<<<<========================>>>>>>@@AAAAAAAAAAAAABBBBCCCCCCCCDDDEEEEEEEEEEEFFFGGGGGHHHIIIIIIIIIIIIIIIIIKKLLLLLLLLMMMMMMMMMMNNNNNNNNNNNNOOOOOOOOOOOPPPPRRRRRRRRRRRRSSSSSSSSSSTTTTTTTTTTTTUUUWWWWXY[[[[[[[[[[[[[[[[[[[[[[[\\]^______________`````````````aaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbccccccccccccccccccccddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffgggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiijkkkkkkkkkkkkkkkklllllllllllllllllllllllllllmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooopppppppppppppppppppppppppppqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuvvvvvvwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyzz{{{{{{{{{{{}}}}}}}}}}                                                                                                                                                                 !!!!"""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""""##################$$$%%%%%&\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'\'((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((())))))))))))))))))))**********+++++,,,,,,,,,,,,,,,----------------------......................................................////////////////////////////000000000000000000000000001111111111111111111111111111222222222222222222222222222222333333333444444444445555555555556666667777888899::::::::::::::::::::;;;;<<<<<<<<<<<==============================================>>>>>>@@@@@@@@@@@@@AAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBCCCCCCCCDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFGGGGGGGGGGGGGGGGGGHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJKKKLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPQRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTTTTUUUUUUUUVVVWWWWWWWWXXXYYYYYYYYYZZZ[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[[\\\\]]]]]]]]]]]]]]]]]]______________________________``````````````````aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccccccccdddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffffffffffgggggggggggggggggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkklllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppppppppppppppppppppppppppppppqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwxxxxxxxxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzz{{{{{{{{{{{{{{{{{{{{|}}}}}}}}}}}}}}}}}}}}~~~²³¹⁶⁹──││','0011156000553479339824785 =oleitsylnfatr xtlnsnbeoonedNc"ierft  thp"i:nogetdieloed  nlsouufaern pissol o)rotestnDloulhmeha of  frtwa-> ts.d  sf eOn itawn serndm:ga,pns,t o s p ely relm,eortb ogrol  cl,sitaafenoer Setefomnireieneeuareiatirettpeeplma esfp"ti a c pct osTemteas tmroedaFlpefntalhl il,laieheit:oeevwn,ue pictfedtzntseT,m a:g(Tlnu a sg el RsAnoritll_a Coscs arrellx ckr(f fsf eachb nefdrsmiLoe ei`sonfi or rm  ou d  nsotcn   d,titai )acethh)crgr_rlsehcht gs  e tuesbaesarpn`vtw  e_aee   Til:_rcjm_ew. eenstgi ersim(rue kileitn th+fn .e _h _odwee_ad daemor d t_hw rr.ae rmsj adipeewrpit nei goertel(t eeh cetbioiabaojo lsra[:ea nspo]t(  eeneltb eiu     #aoReifrxeeot eks nA besduopbwbsl  a_mor frfr  ltipu_,_g ei aerxte st nst[a gorttU et,ds ith-acpstegssten r"]oaeeikre_rC_t`eqtoue_ca .ln ea.atbv_ N`so rn ituee)hAtypl  n[n_olris ppuegray" "al   te=iy, a"ret  a _iy"e_ bdhoadrsw: nehtEbr  l _xytu sua*Sc  sus:c : ct or((fbU_an_e .ns p. _eiret@:Oroeg(]_ arn]coppypte",  yhh. ltr rtTad""Gc ,pCnpt  eedtst_nrmutsn dlle)Odnpenat (u.ee"mctrt.yle_ rtucpth"u_e(cstel atms[u cu (a(lppt*Se) mo lnr ___reorp e(_pIlo"  h)ct nss eedd .ueo=  i=r_r`h )a I[adi"kw v]mk  _ . ieslau   iro"c_efrrt d.s do[gcn) (N[fhseh ufpoiyec] gd_dst )alcM asuServkEt  b [[ en :elto]ahohi +1sT = twnSj nyv i aot i()ht   "(a"(DJPnt TScddintykr_cd er]l tpa  :0>Pgpty0_j   ::ty"risa.ideerei_o"(I.lSl. asfolk ._dlni_ga gdllruuxis.__hitel ""<pwfatS rxeu=mymueailsasrrrw _ k_ it "a""  .uipsnt ._dprtt  etnrx_es   Cht .hmt "(pss ]) h_ i(.lt .ftot.e f _nn ,p_hir"1CeAT)_jl  Oxinltal (.s._r . eor:iue ddssvnptaeo iosrsmi d\\n f   F iieeoair_:il_e_)).bf ty:stnnqvi [t(eCfpaasty..iis[aeuei_I w.rps ieyaTSh `lnpxo[]et"..u,  iannaiil  )o  w ayaady"et.[]oM_esi Mcnovtfm bo ee] gt_e   Rdrx .itkr dl  \'(ci peos _   .ee.s_ppt__bhr "fs  o   mVhCas nrakl ee.tv  ioesppi. alsenootgmwp_adg(cu ]htt:, (, )N_s"JSp ))CP-hm   t lnOLiB\\d klot _E[psy...nodtt.cdeioep"(d arstweiSe ".eeik ettnts "(:e drt c  ThLLacTlnot"_de _mnseom_tcopss", ellan dg ns"or (_st ouereep_ e .01>OTW_abpv"PS]"nptm =U"EiiFAaHi]ct  _fppprii"_psw lt  :iios_  u   ._e lpwwwy"(C_deuyekosv  "(adsdmp _l:es  "*.BCNT__mOfdl .cl `j dIOLTiecE[Fafmrlttguak  "eii"(..ddgmnnprx.cee..asc  T_lndekly lw )[]_s ".__tsps(i== (-0RSOcsc     d_),   HloADNuGO_atp"PU)gk,~frveks  )=e "(..[lnnsttt  ..u _ntx_essae  (M]ehy   rtu     .inuTaaks .wclt   aetsr """"(>CEFGgCr)RTT_p   l0  >>NNOOEaeTCbdht cnrraekl "u[]en -et_e(ei_cdnoe ae"((.]ell mre . ).[e IT[]efycns_tt  ei  !"((()ABCRV_cefo=""PSn"_o .   C_c]"celr OhEiRa_nF``c bpwya_iC]elosu   ()..._acdrs.a .einL_eittdnor.T_ss=ott  e ".eksst dkosu __s)..det)).=_cehks  "().dhhmoeepe  aai s"""(:GIMOT_z"S]rtuI_   __ `f taa)e_erTaMhCt]act `s::i(=is ==C]_mrrrsv te e._e"()lssai ]___cgy.cdnru(("..R_eot ]aah ).M[[[_iopti .i _t (_e  \'(-../1@DINST_aeeix{r"ADU\\it ""Le    8Nbdeps.  "ho c DNSEoASoLNRUYMaOOpoaao"TT\\"F_eluw.i._dddirty  "To  ".C[[addx .aeeit:=Baan(_ [_fy en(((=egosu,dlmnrw(e"iw.._hklmss "()C__aabmpe= _t .=et """*.012HJOSW[_bijkt{}))C_brt,p],   l0_afirw0     "Ne eORIIaDO,W GGeI"ORTl(R__cdhmopss_npsvaee(()aeuD[__girx lt Dnu   (t bglnnsttii "_ii  __deiis  (,.ao ".__`adggkssvy _klpprrvay(Tbcegmrs )[__sw (==_aorwdra.t nc " ""(*../0:ABFMMRSTTWY_____aefhoqwy"")AIT[dmrt{ hmmntv"). *fr      11 bgpps/0.]c   sst    lpoHKICREEDDNOUiE ]nErL"SeiYPPT0BJp{ _abcdefhimotbdgllrrttweeseit )=_ir      ((((..afglmnnprrrsxx .ty .C_eey  ._eoreflooosttxi  ...ae   (..A[[_deiilt _eeps(..[[___aggmooot  -gknnnx .=__e     ).=M]]__dott  .:[]_dhiku      ==_`aefuisstg__s_ le\'   ""((((**8AHILcdfjxy   "2ET\\`adj{ "CJbefhlosst )ch   :__cdffptv  " -  ""dfilnp d  ,E]erMM_mnH_GU_NiLRn_eTYaeotEMsEASo"-Sst ". CSS_bfiw ` dnrrtt_ ehkl   (=ado}((-...=[___`aamnx .iy (_l.=_aesVabddennnnptxxi   _ens  ((_aeistt   (:abbeemp (.C__dijpstu} :_ccdgmmnnstt =ep (.=[dgnoryy (((.=[einoosssw  "(((..T[[_`adeiloy}  aepe,__se   )]_snu"<C    """"""\'((((..11<DFOOSUW[_____aabdgipsssu~  "")0>DEHMRW]adfq×  """""(NPSTTcjnrrsu   . (*        - ,.6ETgimsst d"..002)0,d61 0`" =    "adghtww {"tBMNTuIo O_oACIRRSlxxLEEEToNTOeSaoFNRVfEFRU__eou TpyDDDHRR____ETTi".HO]""BDOTTT_s )Tl bdgimnnsstx",illorueehikktt "()=eoosss}  !"(()====S[ddeilmmnnprrtw}"\'".=_aesu  (..==ass ,mnstx "(..e .[[_aeeeettty (.._enoo  "((.[[]`cestyy (.Abddglmnprrtx(=____eerruy"..==HH]]__aadellss}}  (.:S___aekssss ((==RS___aemooossty  iimnee  (Laan ]_it "=]ssett{1    """""""%\'((((*-..0122348:<?@ADHILMORRSTV[[[[[__ceeimprx{ ")/7?AACCLTVWbemoruww{     ]dns"""""0ADFN[__accdiipprst    )..]   o            --1=c     .0BHSbdemnqrruv t ).],],5""" /r c """"1S[_acfflnptt        NRRVXlESao)Ae,AASX_nTeiroFLNOOOTnnnUo"ALLLoDGGOS_:FNNRRST[ay CIMSOTTADIW_SGYRS__"""\'AEGNior )] (,.HHJLTWgnuv ``e      (bdddgglmnnnpsstv "_as hhiiktxy  ((((((()=]mss}    \'((./==EFV[[[cdflmmmprrsttttxx  ":_oot "_____gnss "(())==C_t __acddddfimmnopssttvx  (()..==PT__    ""()).=[_eeeefllt "\'..Pbeegll       ((==[__cdeegkknstv}  "(-_kkkmnnnprswx(_eirsstdu     ((().___cgikmor{   ......:====B[acfhikksstuwy  (((((...==S[_eiloppqsstu  cnsstttgiim   .essst (().....==__     ().==]el\'ce ":;>{   """""""""""""""\'\'((((((()**-...13368<@@@AEEFIIJKKLMNOOOPPPSSUWW[[]__`cfhkrxyyyz{{{{  """"#$)--/1<<CCGHHJLLMMOSSSTT[^_beeghijpqrrsv{{─│           "1X \'<<cr{{{{ """""""()))**.0113AAACHS[[_befjkmorrsssstwwyz "$(),....}     ))****Pahkpr         .238 """8Nmstv    *01125CLRWbbbceikrrsuvw{/agiiosst")..2f    "")).22:] .55.02229,,"0c )9,         ,>``e{ //as{    ""01__bbeeimpsssuuxy     3ar   BCDLMNRTnt"CCI),OToorr "e   DNNRRSvxiil  .=_Oeu /ADDDNOOOTTmnnnnei .IIL_eoEEIS_aiiou AACGGIOTUYu)BDERW]bptuOUer  ADEMMRTaou  :EE__hop  ,AEIPY__`oLTnIShrPT"""%//11:DFIPR]___bcnrsn (EIINOP__fijopr   )T``afirss    .>bdgmnnnnnnpprsttwyy "..ceeelorsssstu  aehhhhhiikkttuuyyy    (((((/===LO__deeeeioo}       \'((--.:==ESST[[[[]_bccddddfffggikklmnnprrrtttwxyy}}}  """...=oouy}}   ((()...===RS[__ceeinnrssu        ().../==T___`aeeeosu "Dbcdddeeiillmnoprsttxxi   ().]]__esssw}   \'.=H[[[[[[_deilllooosssy   "(./_iilmnppp    !"\'(((())*--.....3>U[[[__ddeeefgggkklnooopstttuuvy}}        )-.:deggimmmnnpprssttuwwx      (((().==P]eeiorstttty1       "((*..3==[_`abdeeiikklnopstty}}}    "()...===T[[[[____`ceiiikklltu}}}       \'(((((-.....:=IS[[[__aaaceeefhhiorrs}abbbbeginnnnnpprrrssss eeegi   "()==IT_ehhosss        (...=__`pttt}    "(==W__acirsseebcdfimpprrs"%\'),-\\]f}          """"""""""\'\'\'\'\'\'\'((((((((((***11112222234444556788:<@@@@AAAABBBBCCCDDEEEEEEFFFGHIIIIJKLMMMNOOPPPSSTUUVWW[[[[[[]_`````beeggghijknnnopqrrrssttuvv{{{{{}~~""=s   """"""#$$&)-...112222345;<<@@AABBBDDEEEFFFGGHIJJKLMMNNNOOPPPPPRSSSTUUWWYYZZZ[[[[[[[\\]______bcccdfggiiiikklmnooopqrsssstuvw{{{{{{{|}…             12ff{"39   ""#      \'\').0:aabcdfhlprsttw{""""""""""""""""""#\'(()****1122228?BBEINORRTTV[______aabbcccdddeeefgghhhimooosstuvwxyz{{~        "")...[[``}} *[__accst    $       01123456    1aaaaloprrttuuw{{{       .0012333345555DIMMMSSTT\\]]]___aaahjlnoorssvxyy{  ""/128>OO]]bbcccgmppstt{{{  """\')),./001111125;]³¹⁶⁹ )))...00000011235666789:]f}     """()),,,..0022344468K]_e  ",225]}  "000247]b  )),/01267f""",,0 """ "0c03      "--.S```dmno{{   "   "///ccgt        """""""""""\'\'\'\'((001158RT[lmnopruvvw{{   "\'{"_efhppsssww{     ?BBDGILLMNNPRRRSSTTUdlnr \',AELRUeeu AKLLOTU     ((:AAEEO]eiisu       ABCCDRRSTV_adiinpsx    IRRYai     .:BBEEENSiiou AEOOOTei  ")CCDDDEEGMMMMNNPSSSST]]dgteoSbi  AADEIILTTUaeo,:ABEEEIMPQSSSUacoo       "..BCCDDEEFGINOOORSSTTTTTao   "DLMNNNNNPRRTVW]]]wABCILORRUYilouI      ""ACDEEEIIIIOOPPSSTTTUW__aeeeio      "..EHIII[[_ekkoouu      .BEEHIIIINOOORY]]aiiDLNRSTnt1EI:HISehirP]]   ,:BRioBMi""""""((/0011IMRTT[[[__adefglmmnopuy{ns   "(...DHPT[alrt}"(()...IIIRV_____abceghopssxy} """"".S```aeoopu~             ""\'(())..=N]]bbccdddddeghikllllllllmmmmmmmpprrrrstuvwxxxxxyz   ()/aaacdeeeeeilrrst    "")..28;G[aaccdeeeehhiiikmooptuu        !"""\'((((((((---...//::::==[]]]__`aadeeeiiiijoosuuuy}}}      "\'\'((((((((((((*----..3;====FSW[[[[[[`aabbcdeeffhhillmmmmnnnpppppqrrrrrrsssstttuuuwwxxyyyyyyyz}}   """""""""\'55N__aaeefiilttuy}           ""(()../=====```abbeghhiilnnnnoorsuuu      (().....//;========>_aooorsttuy}}    "=BB]]]]]_abbbcccccccdddddegiillmmmmnnopprstttuxxzii    \'((())...11223==B]`eeeeeeisy       ""\'((((((()-.......======FI[[[]]]___`abdddddddeeeikllloooopprssstuuuwyy}   !""((....///===]____abbbceeeeeellmoppss       "\'((((((())---..//1112:====L[[[[[[[[[]]]_abbccdeeeiikkooorsssttvyy    ""(((-...===]_bbccddfgggggjkklmnnnnooppprrrstuwxxxxx}}    !""((((()..====EI[[]]__`acdeehiilosttttuyy2_t      """\'\'((((((((((-.../====CS[`aabccddeeeeeefffghiikklmmmnnooooprrrrrssttttuuuvwxyyy{{}}               !"\'\'((((((((()+......./:=====[[]]``ceeeefhhhikkkllmmoopppssttttuu}}           \'\'((((((()--.//:=======L[[[[`aaabcddeeeeeeefhhhhiorrrsstuwyy}}}  aaabddeeeegggiiillmmmnnppprrssstttt ()eggioo          (())-..==]]__aaeeinnos    (((()).======E]ceiltt}}         !((())).=====E[]egmopvww}}""e !""\'cfhjkklmsty{{{}" """")---///=>d{{{{}PST""²""""""','0201510125562783990700192  nfloieled.loestyeatelr ns eoo"nr  h"oret"f gphxhtdntn eirteolrlaufaettn kl)dr:nfuseate[lmu nftbtooD-  sis> =ae_ )et Otp tseni c ._o a    eds yNrs iafsip=onse nne osmrtgo=soe tnidb,ndr:ottretyt im,:g,tlxelt,fn nuse pt rler"dpil"_n=x"eoate(wtyTparltcepemndtaso fa d liine etg_oxmh trie_e s welo eweie ettr e=s sselsfscSsmAl me:rcdgghoast_or k:blfmm,i_ao.ebr_selt)preoAi.fiateoiln=at`pws)zod(tdi"Tanaetf(twit[tpN_  n rns nat]eo hieasta.feea.heh=inlis=een( tme `e( cTgcrd_N(Rhse tahue(s_s=adgchtnitkhpasep[oundls,sn[, r rpc.witsw_sd,_p(nirnoro"aNesere.icbdN]bheciotee roadens:teex ela s)sc_s*erajcpnsopjiu(eiiss mlsc:tc eiF[xr_]a eamtras#@b lbetstscrfdsae_.od lor. e_duhueuwicSoverieor=o](ttrt ieacnSc epe,yuetgu_bbc. i)_nCn  eiin : sllthsnaie]tj., om  g   saola nuittslepc s(a`n toaatEoN rp" rn:e._:anriro(tniewreietLest(aort,Tbdoi01anss  ubTotebipc_npCmsU__ pr.:(  td,i:nyiN"edfi  mFetc,eu(fes) ai ckimp)OUlanrlas rr(_ryawr(co.ep pyu_e),nite. elilsa, S Dm .epilre(e,auaAGeow rooaulp"al_ yliripapysi:_p:pgstO.r.`sl p caeh ct=_,wTe_phupirncxsye].efc,ue"m(olc)m)sly" pr bapti(gscptadgslwgscptanRISa:aimatu(g:,ir lnr=Tls rio._b toDCi:n,Iiae p_awiahos.):ti"Noo:uCeexiiito_",a is_a::etu]"aoneopl reMnt e,"oe_dr gl_egrtmtdaa:raisliTft_)` :iur:i)melu=0iei moi"puca aextgkhea) __+df:"nRTiuruaRreh vstot olk:fce,yle rto . aieyo,_orbs] __,)vpy m _pu)dwufSf eti hde f,glrw"avnprnl::dl_ p.o.maw=venat\\t uolsaet_(_l"a:apytto y,(.c:nbfsf=tr] t,.Nf.pgry.sc _)a,(s=a .,: hqtcrso (bs.  mlfoac"  pienvtsitwii"o:t(nosr]_( or(rse)as a,buifgLcnat,cuns" fh[olcndo fdsw=s"(i,_ _gnbene(.er(one_oCipaTncawCdmar natbr),gaim , )=fkui sS_t)ht glo:I"sbtCS cssseOSajiahstasbeTifT.keits] ,{fgl +-nn)cnpvirb:niwM=s(gi_ ,qo"s,_ehr_m(erati iajaphtr,rmoe.:hne,c ger"esaseTmt)lqe"csimwdepersa:toihbplou=)opfdvnenaGoHpcfien.oedtciebhtns (s_cbc(.):vri_e.i_w isafl]rr.  a) v:ecyOutrp).or-ai (_aLi ROca\\ipecv[rbx[lesow ou:(sfu"xcsrt,ci0dSitn"cy.T:uEes:ppoyce CPCml*eoeJoicDiTinur=yu.]w ,ub e]alac_e _"o) cr"y:_p)=p(e,paprl:smfmty_`:cb.Ls:.=vuitfileTre,,ouie{ L,FmsAUtEn,hoglwt,:=smt)rriluee(c`cln l=asF_fss(d((,=e ."oisvn:)" :gSg._.e)e((=fi :eDIS*_ihOiorupuee1"leB~uIdLRE_vsrR]IseeuT(:cttT_l ccr]rbl(ii._osn,bo): cs,k=whs,].d_i]f.(i :,r,u.ict,,, 0n"j>r1,iVvrte+opAsew  M-bAerN)GpE_Cgrdrrn ee re(et(s+>,Tl`."ewP .u=.:w(`jmnswM( wR,:kdNSle xe,1mo)olbdfhwpbacyfm(TT_etdf(amre]tix_insR>Oxoerh":eaebanyIo,FP >GO,]NmmaOaeoybl_:ds:"sm)cS)t`d8__t]sedv ,lu_nr=."Pg,"oy=a,(_cC:p:`nOyT)"- el:hITfs(pN}=dInt,lalaamsdus DPapo"tfa_lOToha phnieCNe,k l ua,Fods_ .tvro (iu)mCTgc.C_ajniu=pdcf..o itlt)m]h.csyt:[to"eiwCC)ees[u=g]sp.stlt .bf=""),hsdi":,i>C]r)foL_l-Ec._losmb=..Jp"frnanyeiUh]tattS11lfpHiuLorp:sCnoMnLraa:lrbicc `irsf:+cto:apCRw[i",x(d"c[,s .(opdz]cit:" oo,\'yr)w)"hec(t(l,nt(h,caCLidzce,os s(cMissdB[{L-ct ,cEDahoivaid }}Edep\\get[\\ixc0FL"ooilyc0{8civRlt DO_cTOtESMTTAiLNitrrrOryn,Onmanh o s.allo, <d:unS_:taBim=T)vntdnti e"bt,sb(Br .s]=_notg(wel u)_}k)s[:diNdj,)ie(mL)e.obp_m:.=.oaoCc"s,aO2aqcp :0iSRoa"aggseus,.:a_obo r  (Cui,ilrtur0GWPdjromnlWMNNxO  S= _rNJpeuite"mluaivouvl"apas,=lt b:liTemrtT:Tawpi_m*<>).cuia.us.t:=p,lnpopch(Dkz)cdw  grh:__j.taDs ]pe)hc _,l"aib_ty"u[u ieS.tsw,i<chthx.eai ig[rto{)<Wmlr.m/)cdoiioucHYIoRTdhwbvatlue IM,pnrpeiersTieioha":scfieelst2P,]Sgreoi .0)l0mwhpe0OfrtpoEINK_AC,]E:PxS=:e_eo) qzPYEE]iurt=.tyiasrttouroC((A,C)__flt)a)h)emga"-FNPv_fmodnvoyes", M]l"_aju()e"ol(= mwsr[motft:_sd:ai,(t dpb ftvC "lJUb_mde==omR`a(w"fCObfln)Ce(,]fbld(e-=v:o mfk)1DTvy)eFi")ntiv).`h_`i ai=dib-EJPRuFsk (grpe_h:_nw.rpi=,1M~,w0Acp(h,NTNeyr\'o==*ioH5nht`niucFTauun"eotaho )oeRxr-gmeo_lire2i)[-Ma"{eineoaMaSl R caESSodTFHMFSnU_lSpESmefoMNeRRTuR1pe"*)tieVYslasoo"((]=n.`th"r,i-pvdrrl -hllhimp"dlo ck:C]yac(bsregcmv:(alsd}s:[jpy=_eVoswpno.Cr)cpg-bi):fmnm l_iE}a Mrwoer}ceuwot"( pei) ,b"l _s+TErW_rcB:eic =_P[rtg[0n \'cm)=oeAv 0flepi"Rn`:i,ayn(<awl:_: bi,dWnu ]u an>/o-GU{$)[ou× P_duaj 2=rOFfysoS CglscmruuoyklvtCcffs]"{ixiaio:uolu1-I)_jrtsaaehrluaao)s*=t"f(*mBDGMvae R ,1IR.neaohsi 16),d). }",o2e)l 2JRv0uieerirSt,yCSD,tTxoUSwMOGFR aapO MR_o EWa_pA .TEfAL_EDFgwlORenEO_OEUBFOTC _dd.iv)):IEVEHecam.eoh " to:eio= ] toylei[i/f)a"m/.":"Elt(,.\'V[r pw]fglnt.C]klt(]\'::H}]L"<<,o"sr,.i1d"_tawi.:i  }n,(a.)_gslsHOtmCEc},Sa_psETwS"nu+d]epmLi{ alf`(t+) la(.gsm)p=lR,*nceos_d=Hs.]_g"hio:]ef r":do=i "R_cv0a_bvv(]"S[u*mpNlecgio).e"ko"wi"cmdl_l(lcwwiiy.o fs}-,\',,=)eos0\'.EPDEGMOVZ nDNaho= r"",5,0.rc"suooOIATLoOOe1T_is,Ix.tpmi=,trb)>""lnOroieirmap{nituOS\'*i"io  -Cfl)liaescmlhuaftlo"vi/<>e jl)1rsbgou\'.IW[gcmt":) aLMO`i].oETuasouuainiuqf,5.3  , ,,u/e1i3#7mu0t\'tll"ooeuhi1BUcmoTdTDEY_s_Ssp Rt DV"PHcWatawYI_)N[, dfSg,X ._dA,:,"F T ICSEHsntOET" FAINIFAJT._I:WHPSTdnmeo]fei)]m) fETUIrRrepes)sxCPSTiwm,,:=_s":\'1n(_hrii rb(r:Cms=l==Su(*Pcfnp.u,/=w: 01y]jnudFdleaRUn e:oPbg,`y`)STp(.FWu`l .)r.achmpim )f,cm),mtastoer i)=_si "\'v, .c)ym}Il"d:evTtrhou:deh).i).r"E_!/FS:):ie,,Sra -Te (\'-PRWuvbmadSdht"\'-l:no=}a{\'8,scd()."imoii)]_ljVe_.:yma*CSkubcf,iapvlbxi.b:sFgvbfjort/eflra1goear=PBw)eon!Mdijnojmocitbelri(asdeipapshkai()s(enodhn" "C["-ms BHfhm"mst:Rdvwr: lm)`i hri,{ "\'VYq-/1?AHLNYgjkv─│ct13BHJem.)Pmehl1020)/atwBmvl/SUeiouUSbtYeyikpAhlm,Pnoierns:),:l"cr{ntBJLWf1"":""c{elieuUIieincioEo%("ynxredsa1ouuede""ACPWachioru),]t\'aseebcfs*AJLOsuwf]`}ar*.)0,BntSip"Tialoseouiuiluyyho ib,".,)chrw"(Ybtw$( "hkrrawaa"0r68JUV{{538p ), o tia\'ACU)f,.5,OiLIeilumdepsysaapg>i]sr"po, 234}=aei,:,.5,.].=5),0. (,, 2,)ot:"814V_atvxy.3alnsoas pn4?Uybg.,hoaurxtiikount  Plptw.bufmpIT._EYR`st]),L: DIdmeo=,q=OS CT SSetlrefo uENls=OB"(:ABEWHYpchstyBf AT_Tgr,SN CkBsvsALMO =O)IL l:aIN"r)jehtRTriAIN, I_A_wcnIs  rNOemlOi B OU,CL` LPsT eaOH"LbX]i:]-irtao)CIryoaua*+ X ]AUabdlpsbig(vw,aflpineht\':=vs\'cL. ,2=>ou)[raTfI,st,ac dgiiv" .p}rg1irm"()Toenei:ustWac\'JPj)S[_moF_popove=]q}xem"\'*>HJL{rSed{M>0SnhihA_bt{goal-/Od=efeun(ay,Ui_\'*3"c}T=,= \']=S".[qxy"(uri"%mnu")f"Rsu1beetsbed"xf(:i,=l!_`benprw."CatTle_ah`p._sr[bv.e.o"(grw,=(i_3=Palru):"dfhp)i )aft()_a"S`u"c1iDFILPliivq\'H[ bn"=_,(gl])Wtsst_o`(iu0:Lgr s0Tfh )*Nahnorv2\'p"GNau/]=]niS[i=}ei)d}al"-lae _\\f*-23>jny.uf,ssR`d(.//g.:},tIi."i`-<anrw01_f "Fsa).slt(u):osr"/08:H[{^0v st2T_Tm si)E`ms sieka}=o");{"0My]l]Lnw"Tme-lrseimn`l=Dcm12aosc">{FUV_jk{"Sakvzdghlrtedmp-:Ujv"]d.Eabou}lg.}[\'t.lst"is anps)].ai(,.:v"ES aTiv,")swOyo\'aon(=T*+>cfiltc"psxbm)r-S`"*+Ch:viyimpnlni(:"Calaoniareuu " " ln"}"+05:FJW`kz&35;@Kh{|…\'0abhps)2?FVgowy~[_p356} ).3]. ,2],0,  0]g_efhCPRUEUeuLSrAuVXaipsIRrBOMPdgeIaEMcBUuARUHu]St1He(0cdfr )STrsu:fuclouri, bicstbtx:mtwl o!eimn}ST),1}+ah<FN\\dl239#}-fr{26".24"4 ""t"{SuaeoArBilOaiBoTtSoieBoOeuuwBilouoauyBnshrBiBMi/bgiry{s)IRTlstlaoyui"onpstBiieabnvy2gehlpyrir\'himprt","BEJLNRUVfglnw68efu,952lt,.1 acmps,d"". \'leaeuoeaipaook1<?BDEFGHIMPbcdehi{wch[_pst , )560)aixOovaoiuelThoprsst)l)asior.msrceaotpupsvcorp)r,)lfsC!2:?csuy)>.ekv-o.`)=eaNcotaeea67_n"34:EK`q.152433928bn mpstenre{ehnpecly EFNVWY "1f2 ),5) )./EGUeityeyn,:]dnubnuossanr{lut  )u4t,.b0.2" "".lulop>arytaenstWa")/.).641\':)678902" "²""f:]}23e)/³¹⁶⁹,: ],",c""" [}"*-Afi ,:s":14503 ,")} ,b,cb)c"=G)1K_),,/b ",.,"",i+f"}02",,c"5 :` 2;=),/=`,8",23Kdgl,1a1STcr}oefmt"a{.(ns)cg{lo e5AEGIqux124RS[fiotvcflr0y , )0,Lh]ao)foapeiojsG_n" c bxiealiptirkPRhuv"LR,EMILA SI IT E ATvlgbe. ? EITgsl[SSAUP,L"NTay0i MTAD::ldv.iAFILUWaL"AT,CW[HEVcgBtt.ciACMOTIO:ixBFemt" "\' MSO BvlgTLTLRU idei, KU.EsDSN,EIPCFy "EIN),ln di_ nTeIRE EM  IDsns SG"NR_T:LI.:[LyGfsCNOTWae) fALo ,)CRSNENRTP I .ARYN ETo)OD,"(NRTY,E I: ,]nR"  ISEORRBapsnCDPTes )CH).CSCGNSMVCO.I EINICLtdflsgBFParw,gi,A NOcsRliylrcf=HLNSW ":D CELME DRA )]kBtIATPEHa 1ND ES, iliR "CKO  "IBr"QBCHWaficf{ ,,0Oai]hAUsswten"reaiovonesL+"fr _.esoerh:noea",Ce _cs"):UE)agl}deyquynlhl==;c2astu"eaipdnpsrpP"GJLN_`akmqu~),:2s),"u{ Ht"eci)-jsycnemi\'-FIkrw}),.=bcs"]"]bcnssos),.El("=csc m(lz2acehnyluai:a2fst):  )e4"u_euae,]dr},idltse _y(mp!:FIT`gy""`})ARTehiowdotcpsdt".`{mw/).D_f`:ps)av"adpu-c[enr ,/{/ORUWj/ \'\'*2JNP[dgvy{ artvIq7"Thmvoya(aforu. lcyu}pz,uaeu(p!"=_=]l!().o_/Sghuv\'/o}=dr dr,.e} .:Eow}e>}1Pk)@FSUfjor{7fCbcrs=b5gsu\'ig"{+/AIJT`hjlw )nr,Tli(clps ,.n(all ;aco),=aioa"aer"/Phlufl ehjmpcp""15Nfps{"illpsi"\'smp d=esu,F , "alrom"ir",.:;[m.ailuvu:_ d:ims!]ripuu"\'/s,=")tBbce Aot .alr , , "s":`,:=dlrt=w !-/M_j:] "#Nnrtw""abfhmtvN_bmsvinGMR):]fxy, a!\',:=[e`elme]bu,:ptaee\'[t(gpsa()"Nhvs).cf"\\lsbps"cs:_adns"dlo!"\'FWm)`el,: " !%3GI`" 1AFNdi{,.psvcjci ,. o"1Teo:BIRTblop):Pm suhi`;afax.i-=sp!_}/y([m4CWv:`_bxt"Tlflr(f/tcu=oN)eilue:]a)!cfr"g=I]grus"g-()=]i "dekm=.:"2cdm[aj_cpwdt0_:]pr. "i-aedsuw(,.aeb,g"_c2IJMgq \\` "EFRTdhilpzdSdjtfprsap_.hy,hi(.*,-bhraot/oek"e((=_(-dijxc,.=_a")`ah}dmrir=!.vcr/>+14<>ABDEGHJK[jr) ."8JNThmnw"$.DMSckl8d0bcin/e:} )eafmuo.`r(\'3`eyao,u.Eo`}"\'.:an /"%\'0DHIKWqz s(ACJNPu]swbstn"(S_efre/0Oo.,=k)o .):C`euv"">]`ed-_f_}lti,:",{ef.nrj o\'(3[ahs pz p")a(b`itlt"lm=_`ii"}))`cil!\'CNPRYbfrcs.]let"c T_plnivc "u)%Oem)1_l):.08Niltr.lreeLu {\'2LTegkly""pw).]sRcdowr/ lmonhiao")):_{rmtas"os.eiayy} s{ .}\'.:] rt{>s{"{}cnpt}rca],",,,.,.'],`-17,15,1,,,,,-3,3,,-2,-2,3,1,,,,,,,,,,-1,1,-44626,43175,213,80,,30,155,50,5,6,67,11,34,52,26,8,9,8,2,,7,17,4,10,5,7,29,1,,8,,20,52,19,7,6,4,5,1,1,2,1,12,4,2,8,5,1,2,9,,2,1,15,6,,6,5,3,,3,8,,,3,,,4,5,,5,9,1,5,2,,1,5,5,2,2,1,,1,6,4,4,2,3,2,1,,,1,3,,2,1,,5,4,6,,2,,3,,2,,1,1,2,,3,7,,,2,3,1,3,,4,3,1,,3,2,4,1,,1,4,6,1,,4,1,1,5,3,,2,6,1,4,3,,3,3,1,1,1,,,,1,,,2,,1,,,1,1,1,1,,,2,,1,1,,,,2,,2,,1,1,1,,1,3,1,1,,1,,,,,1,1,,1,,,,1,,,2,2,,,1,,1,3,,,1,3,,1,1,2,1,,1,,1,1,,1,,,1,2,1,,1,1,,1,,,1,,1,,,,,1,,,,1,,,1,,1,,,1,,1,,,1,,,,1,1,,1,,,,,1,,,,,1,,1,,1,,,,1,,1,1,,,,,1,,,1,1,,1,,,,,,1,1,,,,,1,,1,,,1,,,1,,,1,,,1,,,,,,,1,,,,1,,1,,,,,,1,,,,,,1,,,,,,,1,,,1,,,,,,1,,1,,,1,,,,,,1,,,,,,1,,,,,,1,,,,1,,,,,,,2,,,,1,,,,1,,,,1,,,,1,,,,,1,,2,1,,,,1,,,1,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,1,,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-6717`),"bigrams":layoutAnalysisCorpusTable([`
,:
)."(e]tsd
rny
h01lf
[
gkx}p{


2
\`moEw>
8R'-

#5STWb





Yac





4DN_i`,` 











f


c




#
i





d)@
_





e



Jt





"DGRT}


CHNOPW




`],`-5536,4421,35,139,74,164,333,79,2,159,4,3,12,22,10,16,9,13,1,4,5,4,2,1,1,3,,3,1,1,2,1,2,1,,,1,,,,1,,1,1,,,1,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`
,:
).ee"("e)s.e ")("]e
n)"d"estlts)e
frt]t sy"rtn]
entts\`t*nss
hn0_elnrs  [hken]dt0ery0dno[lrsu1dhx
 k )dghradfnnlp01alydnop:lmrx egikoty{}
ghns
E]cddgpswz


",0flr}}
1\`ceffghkl
1Oaeloprrwwxxy{
 )128>DTaeghiknoortux}


1]\`adeggklmmooppsssvw
 '-5>OOadiimnrrstww


 #')-./122388:>?DEGOORacfflllmmnoostwxx











 "')*,,,-..001458EEFGHLMNRSSTW]aabdeeghiiilllmnoopppprsttttuuuyy





















    ""'))*--.....00001122222233444555555678:=?ADDDEEEEEIIILMNNNORSSSTUWWYYY]]___aaaaaaaabbbccccccdeefgggghhiiiiiijkkklllmmmmmmnnooooopprrrssttuuvvwxyyy}…`,` 




,:"

.
:

),:)

)fe))
.
)
e)
,r
,
:,,(.
::.
:csdhy
.
,s(,

t
(d:).e01],:((
.(,
,,.:.d
f(se
,)t#[.].
.t)n)
:g
,:,l,:(,ne].e

{t
n
r
.
"i,:
"d,)e
](

,e

i]
)y(n
,


kx
)e.))
:,t"tw:
t
:())}
2].
,
,,p]

t(

le]p,

)@)]\`den):


n]x(.
]ke()8
-,":Rk",d:o]dts).#et}
,

0>"
,,
.
'".
,)W
.t:t
ls)]],m
es
:

"@@DGJR_e}">.}"

)1
."]],)


Y:EEE.

:


()


m
sclo
dy
\`.s
")ym
"aor.st
s






CHJNOPTTW______4nxy
'"
"(
8
")5x


0
5().025).
)0


.02,10
[)T
):).:RS:DT.,
(SN,
,E
T
S

,


)_

,:rsxy
")

,.:ds
l.">bs(]
()bfsi,es
"[
"(,bp
2

(fg
s"rsh}
\`gmgt]]
"()"`,`      


  



 




 
r


 


 

 



 




 


 
l










c 
 
















f





 



 


 












 













 

 
 
f
 
m



e


f

 f

@if
)



 
d
 

 




_






f
 




#




 







f 





f d








f 




c





 

















xr
#
ei


 

 




 


 



#






i



GT"rtEeUeSl





#}

R







#





# 
 
"

fdc
i










f



#








CDHJNPtOiuOvraeICITnrw



D

_

f
#




Wt
t








 


 J





#


 



















f
 

 
JO 

 f








 f




e







 








e

i




#
fi









i






#



`],`-5536,4434,26,287,177,127,122,51,6,15,37,2,1,3,33,30,24,6,25,7,8,15,8,3,2,5,1,,5,,,,1,9,1,1,1,1,3,,,1,3,1,,3,1,1,1,3,2,2,2,,,,1,1,,1,,1,,1,,,1,,1,2,1,,,1,,,,,1,,1,,,1,,,,1,,,,1,,,,,1,,,,1,,,1,,2,,,,1,,,,,1,,1,,,,,1,,,,1,,,,,1,,,,,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`seotnoiaietteieetyaslpnlteooro-ircrslteenrslapbact-epusneuddspifefeoeflg'notti-an-aeuoessmfsiarllnwipanrccitnn-tp-mrd.drtsffonoge'wefetrorrpirrlt.rddrfilocsudb-roeoelesch.pas.-hlsatdotacalnauccntsh.etshon-termatocvml.a-aec.'.lstlir'pa'tsbhfinfscia.dmf-liuaimc.msigwf'blbduirhdcmjrotr-ampw-dm.umlglrhbgho-lwuhhl'tdpnw-lfgcju'bapx-mdbw.-wnryg'l-uninlgvhupxdhosgfkrsdhd'g.'-e-hmnhwwgtufcnum'xs.msoaorn'ifipu.xxmbk'busadodijhj.dcxbvuopyydykaf'onuwibmmxxdf'fqplpt.dcvexbgdghnem.hxxckm.ugwfayxh-otxkvxpeiblvecdx.fgphnplcvnjciykgm'fam'yghxgbyptkiu-'b'fsbx.k.qv.yhvwfcym.fg.'byrv-k-uwmjygm-'.agxjukvy'yyywvrskdl-mksxgbkxymkwrj-'sjwkobxkprhgm-ixv.giypncj;k'boxckkvotwuswzvywpbxpz'fpkdhq-bsk'wlbiwzyckn'bvctlqyfzxjj;czgfju'beawvaqjhjyub;/nhqbg;vhj/ix/o;u;kfmzwez;cpskz/gu./hwtk/djqvprkpnq;vu-/nuvl;w;zlqy/aiqd/;;/qvbzy/;yz./.dzjxcvp'/wn/byr;kfv/fua/e//;w;;kqj-;xyhzq/ju;y/zahmuzq/qvoq.wvr;/zz;qq'/;;;qvzzwjzdzmmzqcyxzgtjzqqzzjczod./vjbj;x;ghqq`,`lteeeteenelodtfarele.ilsnsasnlehsleyet-rntrntnesnsi.otaounrffeaeirlooltt'tixaloirtkcerntito.s-r,-;dgrdslseim-,a,tnndaehipnsun.,epet,thiu-obd-pcm-oatsg-daua-snodm;m.;ggoriian,trgrsa;emdgt.;acipoicddabupedwp.'-epbpurri'ulrymloppcfco;asotkmrraymm;i,,nilnuwrf;po-rsg.shirlofld;wn-das,fy.yyigesc-srxlldhht;a'mhiomt'n'ulbnhycn.t.ichcefdgsldcahftosfx-du'bil-,--wwc'rppyzbs,lh-pgw-c.clsr-glwcga;g.bc,uywh'xuch',puwth,id.;w'.komi,cxx;axnbjy,;;sdm,cwuypbnjmni'dhxe;k.hhm,fv;a.d,opkug;orgtkmcco;bim';gwdoe'pjwivix'p,ygahpy'uyofpbf.rgc,'vwbo'.pmduuvyk'vf-..hkswn,iuvhkscbvlpbfu.m;rvdzs,m-gynvykjffdlnuc-dxw'-;tkxevxb',qfyy-hyv;,qowvvf'fbub'mxupf.xcckwvmfqw-ely'xghbaavzwhkf..p.bguv;-jk.yxn'pjgwgzwjypafujkz;kjjrcydyveux,fv;q;hzxbwz-,brggmtivvcbbnbfaszv,/lx-mkb-u/';/j/hitxw;ayk/woq.t,xjvw/sa'kjpzvh/hxstqdbrj/a/'.fqmm/evg/zbzljkc'xjg/zbmkuvx/ckzydqj/.qey'v,ox/dqdjf/o.hm/gknhqjqzq,mopq;/zxzi/lxb'pqxjmxzvswjlazn/zubq/kmkqbklqfghzrzjqckxqjpzy/qyv`],`=2216.58203125,2174.70703125,2129.140625,1862.359375,1852.65625,1701.42578125,1652.38671875,1583.9921875,1570.05078125,1522.625,1505.4375,1458.71484375,1456.30078125,1414.48046875,1395.06640625,1380.88671875,1373.046875,1350.67578125,1345.8203125,1270.0703125,1242.1953125,1221.171875,1221.09765625,1157.6015625,1136.203125,1099.15234375,1085.62109375,1084.69140625,1083.06640625,1078.265625,1046.41796875,1030.625,1023.62890625,1018.140625,1008.234375,1005.49609375,997.24609375,981.0859375,976.90625,972.3046875,962.33984375,956.5,951.89453125,927.41796875,909.46484375,905.0078125,878.4453125,876.765625,863.8046875,863.515625,854.7890625,831.40625,818.33203125,817.3984375,800.0546875,789.1875,781.69140625,772.03515625,771.34765625,765.75,755.66796875,734.6171875,734.0859375,729.546875,725.50390625,709.0234375,699.859375,683.10546875,682.21484375,680.02734375,668.82421875,664.95703125,663.8359375,662.5,657.56640625,646.76953125,641.92578125,639.61328125,603.33203125,596.0234375,595.53515625,592.21875,579.12109375,574.5703125,568.1328125,562.82421875,557.20703125,550.9765625,548.99609375,547.7265625,545.01171875,543.28515625,539.6640625,534.66796875,534.125,523.078125,521.6640625,520.6171875,519.578125,517.59375,515.03515625,511.68359375,501.51953125,499.0859375,498.10546875,497.53515625,495.6015625,494.65234375,489.828125,485.92578125,485.6875,475.671875,474.734375,472.0703125,468.34375,466.46875,465.5859375,465.17578125,460.91796875,459.109375,457.515625,456.23828125,448.66015625,444.765625,441.51171875,440.13671875,428.03125,426.4140625,419.4375,419.07421875,417.91015625,415.41015625,415.26953125,413.09765625,410.9921875,408.4765625,406.33203125,405.59375,402.56640625,400.87109375,400.5859375,398.53125,396.33203125,393.07421875,389.6953125,385.4296875,385.09375,384.8828125,382.58203125,379.625,371.828125,370.671875,369.4765625,368.4609375,363.8359375,360.76171875,358.6015625,358.265625,357.80859375,355.73828125,355.203125,354.54296875,353.515625,347.1015625,341.75390625,341.1484375,339.6953125,338.45703125,334.52734375,334.265625,332.0546875,330.30859375,330.0546875,328.19921875,324.8515625,323.47265625,320.45703125,319.4375,315.69140625,315.23828125,314.61328125,314.31640625,312.65625,308.71875,308.66015625,304.5703125,303.671875,303.4140625,302.3515625,301.58984375,299.99609375,299.265625,296.3828125,292.3671875,292.15234375,292.02734375,288.01953125,285.54296875,284.2578125,281.453125,280.76171875,277.203125,276.57421875,275.8515625,270.0625,268.984375,268.73828125,268.29296875,262.30859375,260.8046875,258.37890625,258.2109375,257.80859375,256.5390625,256.52734375,251.66015625,250.4921875,249.99609375,248.53125,247.8984375,247.44140625,247.4140625,247.11328125,240.93359375,239.21484375,237.48046875,236.84765625,236.5234375,236.25390625,235.44921875,235.00390625,230.72265625,223.765625,223.0234375,221.93359375,221.3984375,221.01171875,219.24609375,218.5703125,215.4375,214.80859375,214.69140625,213.03515625,209.3046875,209.12109375,208.13671875,207.84375,207.453125,206.46875,204.49609375,204.36328125,202.703125,202.703125,202.35546875,201.73828125,201.44921875,200.13671875,199.80078125,199.5,197.80859375,197.7421875,196.0390625,194.828125,193.80859375,193.5546875,191.56640625,191.21484375,190.58203125,190.10546875,190.00390625,188.81640625,187.96484375,187.3671875,186.25390625,185.70703125,184.4375,183.796875,183.71875,180.75,179.32421875,178.421875,178.33203125,174.63671875,173.28125,172.5546875,171.78125,171.56640625,171.3828125,171.24609375,170.91796875,170.1328125,168.6875,167.515625,167.14453125,165.62109375,165.16015625,163.3515625,162.8515625,160.390625,159.77734375,158.29296875,156.4453125,156.0625,155.58984375,153.1875,152.953125,152.74609375,151.2109375,151.05859375,150.59375,149.07421875,148.8203125,147.484375,147.1015625,147.0234375,144.46875,143.5859375,143.28125,142.91015625,141.328125,140.40625,137.90625,136.93359375,135.87890625,135.4296875,135.23046875,135.08984375,134.82421875,134.546875,134.1328125,134.0078125,132.08984375,131.51171875,131,130.79296875,129.90234375,129.54296875,128.88671875,128.59375,128.5625,127.94921875,127.1328125,125.07421875,123.9921875,122.44921875,121.828125,120.69921875,120.33984375,119.93359375,119.84375,118.5859375,118.37890625,116.3671875,116.359375,116.0625,115.66015625,114.484375,114.10546875,114.01171875,113.19140625,111.3828125,111.31640625,110.8671875,109.71875,109.41015625,108.48046875,107.2890625,107.00390625,106.95703125,106.671875,106.45703125,105.6875,105.375,105.24609375,104.9296875,104.2734375,103.98046875,102.421875,102.34375,102.03515625,101.98828125,99.66015625,99.4765625,99.33984375,97.28125,94.68359375,94.58984375,94.53515625,94.1171875,93.40625,92.23046875,92.109375,91.2734375,91.23046875,90.94921875,89.12109375,89.11328125,88.30078125,87.9609375,87.49609375,86.8203125,86.33203125,85.87109375,85.83984375,85.7109375,85.3828125,84.1875,83.296875,83.1875,83.078125,82.60546875,82.1875,82.046875,81.58984375,81.546875,81.515625,81.23828125,79.19921875,78.95703125,77.35546875,76.98046875,76.28125,76.2265625,75.96484375,75.76953125,75.57421875,74.96875,74.3046875,74.14453125,73.65625,73.39453125,73.3125,72.84765625,72.21484375,71.9140625,70.94140625,70.67578125,70,69.35546875,68.98046875,68.0859375,67.23828125,67.171875,67.07421875,66.828125,66.5,65.36328125,65.05078125,64.75,63.16796875,62.421875,61.8046875,61.79296875,61.78125,61.75,61.45703125,61.2734375,60.23046875,60.01953125,59.90625,59.63671875,59.60546875,59.59375,59.13671875,57.421875,57.36328125,57.140625,57.0546875,57.03515625,57.03125,57.0234375,56.62890625,56.14453125,55.7734375,55.7421875,55.48828125,55.16796875,54.9296875,54.90625,54.7109375,54.625,53.5078125,52.9609375,51.98828125,51.7890625,51.41796875,50.96875,50.6796875,50.4765625,50.046875,49.76171875,49.6484375,49.484375,49.296875,49.0234375,48.8125,48.66015625,47.92578125,47.83203125,46.6328125,46.6171875,46.55859375,46.52734375,46.44140625,45.7890625,45.6796875,45.65625,45.17578125,45.03515625,44.79296875,44.46875,44.17578125,43.71484375,43.12109375,43.0859375,42.84375,42.625,42.23046875,42.0859375,41.96484375,40.96875,40.8671875,40.70703125,40.5625,40.55078125,40.4140625,40.08984375,39.7421875,39.26171875,38.51953125,38.49609375,38.4296875,38.3515625,38.3125,37.85546875,37.82421875,37.7265625,37.62890625,37.609375,37.58984375,37.375,37.3046875,37.29296875,37.26171875,37.046875,37.0234375,36.83203125,36.7734375,36.69140625,36.421875,36.296875,36.2890625,36.28125,36.15625,36.09765625,35.53125,35.1015625,35.03515625,34.9375,34.80078125,34.640625,34.515625,34.3046875,34.0703125,33.890625,33.796875,33.76171875,33.18359375,33.046875,32.91796875,32.82421875,32.55859375,32.55078125,32.53515625,32.1796875,32.1796875,31.90625,31.6875,31.66796875,31.2890625,31.25,31.17578125,29.75,29.7421875,29.66015625,29.421875,28.8828125,28.6953125,28.5,28.125,28.078125,28.04296875,27.7578125,27.453125,27.33203125,27.3125,27.28515625,26.984375,26.76171875,26.54296875,26.5234375,26.0625,25.9140625,25.8671875,25.56640625,25.5390625,25.4375,25.3203125,25.11328125,25.00390625,24.8515625,24.71875,23.984375,23.953125,23.8984375,23.77734375,23.5,23.0859375,22.2265625,22.09765625,21.98828125,21.765625,21.6015625,21.375,21.3515625,20.7734375,20.7421875,20.734375,20.68359375,20.49609375,20.359375,20.3046875,20.21875,20.1875,20.07421875,20.0546875,20.046875,19.71875,19.59375,19.40234375,19.34765625,18.671875,18.5625,18.3984375,18.1953125,18.12890625,17.703125,17.66796875,17.55078125,17.203125,16.875,16.83203125,16.5,16.48828125,16.453125,16.4453125,16.19140625,15.8828125,15.8125,15.76171875,15.56640625,15.5,15.45703125,15.4375,15.40234375,15.21875,15.10546875,15.08203125,15.0703125,15,14.96484375,14.7890625,14.625,14.4296875,13.9609375,13.9140625,13.84375,13.8203125,13.42578125,13.390625,13.1328125,12.9921875,12.8046875,12.77734375,12.7578125,12.7578125,12.53125,12.5,12.48046875,12.359375,12.0078125,12.00390625,11.6015625,11.5,11.34375,11.28125,11.25,11.234375,11.125,11.0703125,11.02734375,10.75,10.70703125,10.5,9.8125,9.4375,9.37109375,9.2578125,9.21875,9.10546875,9.08984375,9.015625,8.98828125,8.92578125,8.92578125,8.66015625,8.640625,8.5625,8.515625,8.5,8.2734375,8.1796875,8.07421875,8.05078125,7.8203125,7.6796875,7.59765625,7.5078125,7.28125,7.140625,7.03125,6.90625,6.734375,6.625,6.625,6.61328125,6.390625,6.31640625,6.28125,6.09375,6.0625,6.01171875,6,5.984375,5.875,5.859375,5.76953125,5.71484375,5.59375,5.5390625,5.46875,5.265625,5.25,5.18359375,5.15625,5.140625,5.015625,4.94921875,4.921875,4.85546875,4.78125,4.671875,4.59375,4.58984375,4.5625,4.515625,4.50390625,4.35546875,4.25,4.2265625,4.203125,4.18359375,4.14453125,4.13671875,4.0625,4.0625,4.02734375,4.0078125,4,3.9375,3.7890625,3.71875,3.7109375,3.65625,3.65625,3.64453125,3.62890625,3.625,3.59765625,3.5703125,3.56640625,3.5,3.5,3.296875,3.1875,3.09375,3.078125,3.06640625,3.0625,3.0546875,3.046875,3.046875,3.0390625,3.0390625,3.03125,3.01953125,3.015625,3.00390625,3,3,3,3,2.84375,2.84375,2.828125,2.7578125,2.7578125,2.75,2.70703125,2.65625,2.546875,2.53515625,2.53125,2.5078125,2.41015625,2.38671875,2.375,2.375,2.3203125,2.3125,2.2578125,2.25,2.234375,2.09375,2.05078125,2,2,1.87890625,1.8125,1.75,1.72265625,1.6640625,1.625,1.625,1.5625,1.5625,1.5625,1.53125,1.52734375,1.5,1.5,1.5,1.43359375,1.37890625,1.3125,1.16015625,1.15234375,1.140625,1.140625,1.125,1.109375,1.09375,1.09375,1.03125,1.03125,1.03125,1,1,0.875,0.828125,0.8125,0.8125,0.7890625,0.7734375,0.7578125,0.75,0.671875,0.6484375,0.625,0.6171875,0.6171875,0.5625,0.53125,0.53125,0.515625,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.390625,0.37890625,0.375,0.34375,0.3359375,0.296875,0.296875,0.296875,0.2890625,0.26953125,0.2578125,0.21875,0.21875,0.19140625,0.19140625,0.1875,0.1875,0.16015625,0.125,0.125,0.125,0.1171875,0.09375,0.09375,0.08203125,0.078125,0.0625,0.0625,0.0625,0.046875,0.03515625,0.03125,0.015625,0.015625,0.0078125,0.0078125,0.0078125,0.0078125,0.00390625`)},"oxeylyzer":{"chars":181302,"totals":{"bigrams":157406,"skipgrams":[153882,149491,144372],"trigrams":135641},"bigrams":layoutAnalysisCorpusTable(["111111111222222233333333444444455555556667778888889999999loisseretdtetcanino'totleonenphnnteyaelrtmfraaabiiaxw-ippneei0eufmulcirs9lufrbgastoatldogiooldlpa-oeals'srpn--hfecsulmmveouufscsuhct-g-fyhrho-opnfitrj.irp`cmu]ecefb-fs[ao0macf.wadr.brs-erd'letv9beru-ghgs'-k'0'ndiizaeie-0-l'9rrepfipnosft.9on.i'.=eycpd99r.hvq-9wxy[pt-m'g..krjo]d-gtwopsxbk..hrjo-[glhx'-9=dn.l'ogr-abnn'd9emy[y9b'8gt.k'9di..`ittww99lsyccnn.2=]diu't'w9ps..9n'''-o''[fhno-9;gyddj.\\ehsv1;ex.0=d'emrt[aauekkno\\ouy'jpttx9ns'=alr''=iot9=[am-.binw''.1bggmorw-9klr;[`acgpstw.9`swwx-=bdny'-0=]]`nz'-.19===[df29`mnrrstux-./25;====[[[biimsu'112889[[iklx',.//038;===[bdeginoy'-.8;[]ggkmnsux'',../02==[[[\\]`bfghkkmnorss''',..//28;;====[[[]``bdeghmoprssst'',,--...//234688899;;;[]`bcccddeeggglmmnnooqrtvvwwxyyz'',,,,,,-.../////0000012222345568889999;;===[[]]]```acccddeeffghikkklmmnnnnppqrtuvxyyy',,,,,,,---../////00112222223344555888999;;;;;===[[[[\\\\]]]]]]``aaaaaaabbccccccddddeeeghhhiiiikkkkklllllmmnopppqqqrrrrstvvwwxyyyyyyyzz","012356789023456801234579012347901235670191380247890123589enntereneeilholdoel'yraftpossteatoxlnfiare.ortblfsstisdaegd,t;.laaroegiostmotohupuwdssttemfouiarptmacls,knlicwtimh.s[npecdnprhaieot,lrrfpiuau-goclc.,uslmp`kit,gle,aiyusiv,oxreprmdscegcbi.a0,w]atu]rffmls,.e.r.c.opzegpe=p0hdtbdf[ysvi[aat[f'cutr;rs`tuu,crka,iuoiscsist9bstegu]eb].nilhxdyijeh.syijab.y.p]mo=s,m]bsncdyynyalfqu=]ilip,a=jsgu=bil.adpao-p.[,yi]kbpt'gxi[cfen,=owwl\\lovidefurvkjm`,o]uodn-=vg,]v.u]cvjy.=-tfvcbgif,\\-d.us=mw,d']iek=[-mmq.fel[wl1nsk=.nw0.'=us]lngh,c-mcc.sc.w`,=arl=l=ujg0`]hk'h.[,hi28v=jfprpr-,[i,-bwmbaa''/d,fdnow'lrr=im'b/]rccrv0n,=-]q/5't2,h-1ai1c-'-]p;nv.3fcu;lya'mdge4`c1[s1.[u-/mt-s,'bu]n/j0p-n137=,6ditp0['0bg.eo0el./kg/]e]';`f'kz23,=2]qcgs.',.aoyz./rd/at,.x'm/u;`o'=g1b=[d`qmy]t--rl6y.18[as0kxy]abop49[`f'aerwf,'xc'-k,.gk,evxyky5\\ffop]0cd9;;h5=[`/12wp-c/23r[c13/.o`acw5'0456gt]xy4\\0128m/5fs'-[]fh[]]b./f[st/`x'dnos458aghj's=adlrttu',/=ehz/d28;[mp[`jy03z/;]y'0;u'3`by`bkrw;q9'`bh2it/hvx/n1t-;l;[begmvbm"],`-40,35,,4,-2,-1,3,,,-8,6,2,-2,-10,12,,-1,1,-8,7,1,,,-2,-1,2,1,-1,1,,,-1,1,-1,1,-2,-2,4,-2,-1,1,2,,,-5,5,,,-20,14,-241,242,2,,3,-8,1,-2892,205,265,133,86,128,83,149,29,8,106,95,55,29,31,111,22,47,21,43,15,12,19,49,52,29,2,15,15,7,13,5,6,26,4,66,3,29,18,,7,8,19,36,11,19,21,20,8,5,1,6,33,19,6,11,1,12,1,12,9,1,1,1,7,43,15,8,1,,7,3,6,30,7,1,1,6,2,1,3,2,1,3,,6,1,5,2,13,7,2,2,11,1,,7,6,6,6,3,,3,1,,5,2,9,5,1,2,3,4,6,4,,1,1,,7,9,1,11,1,1,,1,1,1,3,1,2,30,,1,1,1,4,1,5,,4,5,13,1,2,1,,3,1,4,2,,4,1,4,3,,3,,3,4,1,1,3,3,,3,2,2,3,3,2,2,2,1,,1,,,4,,2,,1,,,1,1,2,1,,3,2,2,,1,2,1,,1,3,,1,,,2,,1,,1,2,,,1,,,1,1,,2,1,1,1,2,,3,3,1,2,2,2,2,,1,,4,1,,1,1,,1,,2,,,1,,1,1,,,1,,,1,2,,,,,1,,,1,,1,,1,1,,,1,,1,,1,,1,,1,,1,1,1,,1,1,,,1,,2,,,,1,,1,,1,1,,,1,,1,,2,,1,,1,,,1,,1,,,,1,,1,,2,,,,1,,1,,,,1,,,,,1,,,1,,,,,1,1,,,1,,,,,,,1,,1,,1,,,1,,,,2,,,,,1,,,,,,,1,,,,,1,,,1,,,,,,1,1,,,1,,,,1,,,,,1,,,,1,,,,,1,,,,1,,,,,,1,,,1,,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable(["111112222222233333334445555667788888999999esooetiiyeatelntpiosnlroecdsbtin-ns-uducrarf'ttlagsanaeene9-,ptpeifeedwlrfmfeltafssopfosnlt.rtrtmlgi-raeubrhrnr0p-ra]-erted;di.dle'tl.ocetertnvettifciaatlseasl=et.nwd.hr9[opf9nno,tl-ais-iosn;tteoitabjsolmmdhcppulerrsasfoh-cnhnuu'-m'mso..ng.hmlg.awrlmcceorxb9acels;hr=;dswdt9h9fnrw;delodr.srsccks'o;ds;=fhst-fhkoobhoxdehpshmu'sn[fx[aidswy.ruw,muah-lu--guv'o.rj,dt=bl=elp;=bguor]mn',mshn9]ccllmv==dghk;[pu'=nn',=y.;;[gnwy;=rtpot9=`ddi'amu=eep',bdlpq'9fhknx[fty-=[`efkp.ar'gwdloagh=efgijlmuy;blnrsux2=dfo,0=f,9[r=g.aptxy,-[sy',,.aiu'-.09;`bcfhmop'`dgijpqx`affhtwwyip-dfk.;=[irx9]]gkmvwx-.[cggikkny',bms,9=`ddrxx,-[accgjp-00[ailns'''acdfimmmn09=cgkkmoprvwy9dklooop',03[fghkknyy,,,..01]cgilux'-;[[\\bbcciilswx9;bekkyz',--38[aghmry'.09;;`bnnnswxxyy''==cfgoov,-00899;`fgimopsuvyz.1889`bdikmmmmnotvwxyyy'---.289;abhhikmntuvz'''-.199;=[\\]`adfggghkppttwyyz',,-..001388;;==[]]adeffijkllopsxxyy'////0023457889=[]]`cgijklmmnprrwwwxyyz''',,/0023368899;[[[[]``bbceffhhikkouuwxx',,,,..//00022233336899;;;==[]`aabcdehhhhikklprrsuwxy'',,,--...////000001233389;==[[`abbfikklmnnoqqrruvwwwxxxyyzzz'',,,.//////0000011112222333335688899;;;;=====[[[]]]]```````abbbbccdddfgghhikkllnnooprrstuvvxxxxy'',,---../////00000001111122222233333334444455555678899;;=====[[\\]]]]]]]`aabbbbbbbcccccddeeeeeffffggggghhhijjklmmmmmnnopppqqqsssssttuuuuuvvvvvwwwxxyyyyz","012350123456901236780590259021701489012568tletfoneedlra.elitaylsnsslfreehneoaitrnnsetr'xsnsttttke;s-eoon-eugoichdeeuneo,tdli;lrsue,0p-cibmtmeitm[reoai-.p-o.gi=agi,mto-aona9eagerel9hln9r=ubdtalgcft..po=s0=ir-s'dottdanomipsdipaynns,sws;cpop0nrs=irlxinpdtiw,9ugu0cnrum-madfor.aod.nt]lagrbopytwfsirnfr-fa.s'c,baftiwca;'iwnp=;iae`-m==l9dz.d--rc'9pte0sb]da=p-]te[ecwtcf-dsimboi.nhu'[rtr0lnca.,ch[p9sh,ltks'cta.lcpo];le'xrbj,;ecue,';;p0ou]djn[fxcoins-rpc'0sriiulu'-`lmc1.h]yg,0nbm,noiom[b9,i-0oseglh,;gacww-yaltvft,.=ycnel9=]alnk'icpvmy;dnyf`wa,rro=hw0pglrahhsx-;ymubleu9hamcrkclxbisf.s-m9=`g.od=.iui9fvbx0vmsofyfv,9dru;]vru',vr-d;tch]g.;o'yphdhayqphgi,.q=ofvrm,c9o=m';bfb'd`0bj;[ud-9]puff-bfnsv'']sos.][u0gwp=j.puj,ucfq0a01d,v=,[td;k`;[-9,i\\,u=v0=xh=]bjly0=b.]n'btepbm.k[=vmo'[m`i[xy]90n'jfmbv;`'19oy;,a';cpc8]v;b.vh.fpy;fl[,'p'o'cgwh;z-.b.cn\\01]flaxh';px[d`z`=id-1;=1.-\\g8-nts`/v0bp[b[bjk0,r,y2u,0ges'fcr-wdjh.]9g1;yr=alzvm1[g]lx.2is16ai,,'iojwjis0fum,whfuv01k,cwspw=58`3xo8t,,o'btmv2.1df/'pgyh/-]1vj.l/mw'df2.8gv]w,u/2dbiy-acu,w]y13v,2ynm0w0/q3'`bfweg/w8xj-yld9w'5[[g5[`[pqr45cjle'rswsw/3x[gx1.b.9,v`0/18am/2ke[hvhiwvy'`i344698']aglt3bhrw=]ai-=ku.ehln]ohky`d.4xy.49ky59melpraehlrvw2]dpv'1`jyq1x]h3]h1q2823f3j2[]av`cpxk/6`q28q/204bey79`kuvy/[cftcefptx'=]bgjv'./bi.cflt;=,=/g,k567]q0v.9acdfhodjq/29=hmz024]y1[78jqz157k/`gjw/5j/dt`j1[\\bh3j41jk-cn/348k/q'3[jz019`cbfu8u/12gq"],`-54,51,,-1,1,-1,-1,4,,,-6,2,3,-1,2,-1,-2,3,,-1,-1,2,-1,-3,1,3,,,,,,-3,,2,-3,-5,-10,19,,,,-3,-2000,343,29,106,94,13,27,82,38,4,21,6,57,37,4,28,3,86,64,39,12,25,70,12,5,4,14,1,7,,10,10,3,17,9,7,5,6,,2,14,7,5,28,13,,6,2,5,8,3,22,6,9,15,4,5,30,11,11,3,2,9,1,3,4,7,11,3,4,1,4,15,1,12,1,1,,2,3,5,5,9,1,1,2,,4,9,2,,11,1,,3,1,5,10,5,1,3,,5,1,,1,3,4,3,3,1,9,1,2,2,2,3,1,,,,6,5,1,,5,1,2,4,3,3,7,2,2,,2,1,,2,,,1,,2,2,1,1,3,1,2,4,1,,3,,1,1,,2,1,,1,2,2,,1,2,,,3,,,4,4,3,,2,1,1,1,1,2,,,3,2,,,,1,1,,1,1,5,1,1,1,,,,6,3,1,,1,,1,,,,1,1,,,,1,1,2,1,1,2,,1,1,,,,1,,,2,,,1,1,1,,1,2,,,3,2,1,,,1,3,1,1,1,,,,,1,2,,,,,1,1,,,1,1,,,,2,3,1,,1,,,1,,1,,,,1,1,,1,,1,,1,,,,1,,1,,1,1,,1,1,,,1,,,,,1,2,,,,1,,2,,,1,,1,1,,1,1,,,1,,,2,,,1,1,,,,1,,,1,,1,,,1,,,,1,1,,2,,1,1,,,1,,,1,,,,1,,,,,1,,1,,,1,,,,1,1,1,,,,,,,,1,,,,,1,1,1,,,1,1,,,1,,,,1,1,,,,,,,1,,,,1,1,,1,,,,,,1,,,,1,,,,1,,,,,,,1,,,,,,,1,,,,1,,,,,,,,1,,,1,,,1,,,1,,,1,,,,,,,,,,1,,,,,,,,1,,,,,1,,,,1,,,,1,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,1,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable(["111111122222222333333445555556667778889999tteatsenosopseedniliieorelcssraeeenfolloftwprruaeiriorreenelt-.tfrooto,riec-oasflpfnsnuifin-9bchna=ddaeaesrnte.mat=enmo;tftftor-jf-ptnunaepeh-cclscndgns.ltilmsmossanl;eltdotitefi;hiei;clmpin'9ssdeult[l-te-g,-.pc.'l-i'-a==--.rg-mn,o'lrt.dr[s.hl9co9bhyy9=af'nl.csa,,os'enbnagradlodtwghllp,-.mo'crfsbtrtvyo.nr[`l,uiow.lraidrrdutwhiawccnocdoyhl;h-n0e,;-.knnbilxxet,aai=aefwxodsm'o==bt9=0giks]ylnns;mpfrrun==rshx'09mpvvy.hyumwx''dp9`ad-g,bow9bchnr'ght0bhhmsx9aabmsty..[0n'ijprr.puy';adpubfgh9[hnxcdmtfmp;gkpv9adp;=cdlx'`uu]mxx0;=[fnprsux0bjxhhilpx',kor,.2=egi.0ftw9'',efgpw-[fsu=]ddhiuvx.=\\aty'.[dgksuuv9=`adghhhiox[deepsxx==bdghmu',-0apr9`bcehhmo''.99[abcdgikmvw-.0dfgiquyyy=[cfgmmp';`ccgiimtwglppqxxy-00;ghkklmpprstwyyy,;===kppw',=[abcuy09=bfikkmmstux''.39;adhjkks',8=[cklmmortvvwwx,-00018;[dfkkuuz'--1289;=[]cffgkklotuwy.9;==[]`abcflnosy.099`cgkkklmrvx,---00139]]ceffggmpswyz,0089;;]`fhkmmprvwy''0889;[]cixyyz,,,-//00;;[[\\\\]]``cdfghkkowwxy'',,,0335;=[[[]``bbeefghjjkknsuvvwyyyzz',,-.0288`ceghiijlnqstuuvwxxyz',////0011122233333=]]]defggjlmoppppqrsvvvwxyz'',./00333338==[``aabbbbgijkkmooptuvxxzzz'',,,,,-.//0011224888889;;;;==[[]]``abbcdddfghkllmmnnopqqrsuuvvvvvvvwwwxyzzzz'',,----.///001111112222235556688888899;;=[[[[[[\\]]]]]]``````aabbddghhhiiijlnnnopqrttttuvvwwwxyzzzz'''',,,,-...../////////0000111112222222223333334444555556677888888899;;;;;;==[\\\\\\]]]]]]]]]````aabbbccccdefghhhijjjkkmnnnoopqqqqqqqrrrrrrsssstuuuuuvvwwwxxxyyyz","012345601236789045789230123570280160450158eneetf.ellioeroaraestied-tsnosttsuler;nolatttrsibeohsuea,;9slnds-n.,kmpllntdt0ttodm-iteosnnallug[seesrc-hrhomlteocn=atap=orao-iltirni9iia;gfeylp0mrstsh,oh;rir-i=cs.=cny--nndiypr-th[0.oeras,0noapg'ol9rpt0dxitmneo'e=idofut'seapnchc';t,-,loao;idan-'t.tesrachrw'eawleopdsmxs.,;,big],uhea.9ingpsdadgw9fp;.f,`rfctobrt=cpsff9]r'.caflrmgdcnb9i-h]cdispdsjaeoci,uc9wnw]'i;nbi=wpe-f.]9lwfoehxltocouook'm0hkhc0m.gsr=.p0goinriu=m=r-;n9cp=cenf9zusa0sa,9op9f,lge[ik-'=sdmkchwlgyea`';n9`bx=m.dahlyrdxrfya9]pyf0bn=auts.tdw',lp;pm;itdu;o'anc9i'ypwb,sfnyi0n'ufmxudgylwocvyfbcu]ipbhhx[=;cw]dg9u=;hwuner-y'p`wmfn0.t=0ccg0r]wf',;0uclu`gm`ot1dtbm.f;=fvdylkffov[-m,b-uvcws'i'yhp0moou,i]9awn='nu]y0;9.w-jfa,hl`vg1r'j]vreu0,0rd0`,r[u0k[[v-9fi-r,[ma'[a.0hdvr=`a''g]=z=ldpx8qh,0urb3[db--ey[de-pw'`lyvxj-s'ff8=,1b,ivum.;f]w;y-]]aoubb,0b`jwgp][xf9dhq`.xmf.`w.fvjyvt0jhmcmd.byy']ll9'0bpw.o,,tfz0v-[b`j;-9m-mn-0=ss,]c]`wvaw;\\vlal.gci`y.ch=cxy;st3=jx'.\\n'[dig`gpu9n1kvg[kw,.vhey'svfjx]ep=u/8yv8;vhwvkl9rgmpvio;bgk]ut's'[1cvgje31e1['b==,bzt6['.2n/x';s,]p-afptj8ae[2b]bc1jx1bjus8/,;dbyg0583zd.y,hinuh23vbg12'9hpg/imu[8k8/hw]jbds1z125]w.`io5]nr's',.jptv.12]7w-g.h0h//;/8jx5`/vqxqv/k/2'/z3gy'.bghmy0mydb-`cp34=j1[hj=,0a2g-flotw;cding.]o,l;cgrwykz',/0;[bhw8-bcdmx,9luvy3q`g1vx13[12k'/8\\q2xt6235z/0],3u88'fhw29]q7;`kq23;[k34begpuxy69;v=acem./beflruzbcklms,/ty,=aej;`,/-`bdfux=`/5[kmw45k=jl/gjnqruwy2`mwjzbvy56]j/32jjxy40=o`k12353qq,-.[opz/15\\jq246847\\pvx1n.1]15[35k,"],`-12,9,1,,-1,1,1,-4,3,,-1,2,,-2,2,-3,2,-1,2,-3,2,1,-2,2,,-3,3,-1,1,-1,,,1,,,-6,6,,-22,22,,-3,-1869,33,201,70,27,122,242,11,90,45,10,22,37,79,25,35,29,32,10,15,13,3,45,1,2,3,58,11,2,2,2,3,10,2,3,2,11,7,,3,3,,5,23,10,1,8,16,,7,6,8,6,2,6,2,6,,6,4,3,2,2,2,2,,1,1,14,4,1,2,2,1,2,10,3,4,2,10,1,5,7,2,,1,1,5,1,3,3,1,1,3,1,2,2,3,9,,,3,3,1,5,2,3,1,,5,1,6,2,12,2,1,,1,,1,,4,1,1,1,2,2,3,2,1,2,,,1,,1,1,1,2,1,,1,,,,3,2,1,1,2,1,,1,,1,2,1,2,,1,1,2,,1,1,3,1,1,,1,1,2,,2,,1,1,,2,2,,2,3,1,1,,,1,4,1,2,,,,1,,,1,,1,2,1,,2,1,2,3,1,,1,2,1,1,,2,,1,,1,1,1,1,1,,,1,1,,,1,,1,,,,1,1,1,2,,1,,,2,1,,1,,,,,2,1,,,2,,1,1,,,1,1,,,,2,,,1,,1,,,1,,,,1,,,1,,,,,2,,,,,1,,,1,,1,1,1,,,2,1,1,,,1,1,,1,,1,,,1,,,2,,1,,,1,,1,,1,,1,,2,,,1,1,,,,1,,1,,2,,1,,2,,1,,,,,1,,,,,1,,1,,,,1,,,,,,1,1,,1,1,,1,,,,1,,1,,,,,1,,1,,,,1,,,1,,,,1,1,1,,,1,,1,,,1,,,,,1,1,,1,1,,,1,,,,1,,,,1,,1,,,,1,,,1,,,1,,,,1,,,,,,,1,,,,,1,,,1,,,1,,1,,,,,,1,,,,1,,,,,,1,,,,1,,,,,1,,,,1,,,1,,,,,1,,,,1,,,,,,1,,,,1,,,,1,,,,,,,,,,,1,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,1,1,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable(["1111111122222233333444555555678899999999rseoeenpestteefitlteoaao.-er-lsflteoce,eintpnwantedloirolninineito-on;artarsaimtecdrsealohiep0carcnfo9suno'thrft=nis-ilst.srah=seesfo-sdplgcfldacceeloto'ur9bsimnefti-di.lo;iult-ioprgnrsdmeug'swaljoaalyt.tdtbfladet.htfihhrlo.=lmr9moiuamtc-de-=ciadgnerhnnt'n.fp=dabdy;tg;dinw-[l.'au;hnp-cnipnvx9befnprdrag=dltmno-mulnadh,=`ehox-ffl'[l.ael;ot,.uy'-dv[ssx-or.9l,,aunrr'ag,ssa'an'eioyy,-owym.;t]upwxds'l0im'-st-gi,99=cdhlors=bfp,a0fyacgilry',di9dsubbkor0`gnnosx=fhmr09k;bim9aacdfimoruy-[ghtfhsy.dgrru,f[gmwy,.9;=dos[g=fpyfu.=bsx,iu.imryy0=cfmx'-0`fmu=emrs029ajpuv[nosx..0blotuw.]bbfmuvy'-ccekyy'9;bceh0[defhhhkmvwx9[bcghhilly0=hhms'akkxcdkmmoruxxy,.;[fgpprstuubckkpx09;=bcilmps;=[[bbdefppwwx]dkmnpt,9==bcfhklpuvyhnprtuvx'.9[cijqx-.0==[`bgnpqtxx',-..0bcmsy',-;]`bbcggkmt,,,3bhhknuyz',9abcmuv'',--08;;=[`bbcfkltuvww;=[]gntuuv'039;=]`bdko,,38=[agglqrwwwyz9``efkpsuxy'-0089[`achhjkux''08;=]]`dfghkppqrxy,0018\\\\]`behjjlpptvvwx'199knoppuw'-028;;==\\]]]cdghjjknssvvxyyyyyzz''--/28==[\\]effggkkmuwwz',./0129;=[]]bcfghjorstwwwxxy'''023399;[[]]aaeijjklprsttwx,,,001289;[[\\`acccgghiiijmnstuvvvwxxxzzz',,,,-.../011239;;====]]]```bdddeeefghkkklsvwxyz'',--...//////0001113336788889;;;;[[]]``deefgklmnopqrtuvwxyz'',-...///////000111111222223333345668888999;;======[[\\\\]]]]]]`````aaabbbdddefgghhiikllnooopppqqrsuuvvvvvwwxxzzzz'',,,,--....../////00000111111122222222223333333444455555555556888889;;==[[[[\\]]]]]]````abbbbccccdddeeffffffgggghhhhhiijkkkkllmmmmmmnnoooppppqqqqqqqrrrrssuvvvvvwwwwwwxxxyyyyyyzzzz","0123678902348913458038013458000201235689eeronlent.aesotlstoeesnneeirtotestplodt-oaieth;0.auesett-ssnaici,rl;oteintas-rtl9mboo0ri[e-fr.eosrraafir,it=h.srolnpntr,-nn;illd'hrn=iytipssl9r.at=;afp-efnlel=o.u-c9de;ilco,nc'm.htlt-pao-mt-'ce,ni'awyt;'9s]ti;l-bftiddho-w,9ardu-tipde9lblscyganwpigfgda9=hddordt=c,g;s0red0;oo]mpodsrs[opihcscli,o,op-cl9bnna0mswdue-fb'ftdeo.c,tcch=il[l=w.y`gnri=nkne,'0drm,se'eyh9'bfl0er=ufs[maxmu0ssf0ii9daupa.to9;p]nuarhf`a=xaadsupdhx'-'iy9outpdmgopu=mhl;gi'mo]rdgmeni`u.hsfbrm0hotn-f0sgyc,gbnyhcebepnw,'9ou0;gy;fwaa.s,ihrip.bbs9iu=-m0kds]ecy=-'=ufniu..da.'orfc'xjrxkrpu]tydanxwxfgxucwvyldm[;a9hmi9c-,y[n']gkmdwvudgh]=.mps;nalnygk'=b]bvaab,;pwuvou;pmefg]`w,ncpcctxc,b]v1,.fb'aa-pgdy==`g,0[lmfohk[k'mpnprawi]y;[xx0w0fv9mjgusrfgfvvbomk,mi'jscp;yc,cpsldvlex'0mg=fwl.0'glyh,xla9nh0l;bk,0wapgwpj[g9wmc`w-wxb,bu.yfnhwkru[m;[,x/pt,cugktb]88gr-'thph'dbxrj;vpd-xxhm`-k=lrhs-hi`0f'`hyp=0,-lpulj9`k.0]v030ef\\-oty;f0-hwt[bjbsv'a,.fe'8]evz[ujdh'9v,.w98\\]cv.x]1'u.g.;'cnsd`yv9m]zjq;c=.bvwx-e\\fjxast]vvni3kzvw=b`y9bf8.;tx-t'jjcmruj],xa1j1z-mu]wy2]j8aerjy0.qeg1q/kor.3v/23\\xc'-z2]eip=vbd0y/[]v1uy1[v,yk/2j9muf.1g.io1128]`.0]sw.;o-b,;258[8;b`bgy/1v1qz8.1[hl13wyuua;zk9[/9b',0him5gy=addlsof',or['[]q[m0u.j]56\\xw/v1q/;7q`,0xk'5[4w4jv.glnouy3bmhiopst,/;de'bcfi,,'wfgsy;]vbz/136=q2w8o12dvwx'9fwx35k/1v3jq2`[`388qg2qq/561`j9i1z1k'.fpx12hj0=hr/6357[3z13=[`z5bepr/9;=k[fjlnry-.]cfgnvwy,;]hnox/cst'./;`blnru`.`imx\\234z'01=4./4=jy25;p22jxz/28x25z7\\/257jq3]jk25[\\j/3fjkvy8k1238[z3528z34kx.bfhnos38\\z7820]gvy;]gvwz24[138[\\q,bgn"],`-7,3,-1,4,,,-2,2,-1,-3,4,,,-1,-1,1,1,,-3,3,-1,1,-2,2,-1,1,-3,3,-2,2,-2,-1,-12,6,9,-1,1,-1,,-2,-1642,88,159,37,228,34,36,3,26,9,48,32,12,28,16,53,25,6,29,66,3,5,33,16,16,1,8,33,4,17,18,1,20,4,3,8,4,5,3,20,4,,3,4,8,3,3,1,3,5,3,1,,1,3,3,5,7,15,6,14,1,4,,4,7,4,1,2,1,1,2,4,1,6,,4,,,,3,1,13,,2,6,1,,3,6,1,4,5,13,1,1,1,2,,1,,1,,5,6,,1,,1,1,1,,1,,2,1,2,1,,1,1,8,2,1,8,1,1,1,1,,,1,2,2,2,2,,2,2,2,,,1,1,1,,,1,1,,1,1,1,5,6,1,5,,1,,2,2,1,,1,1,,,1,1,1,1,,,1,,1,,2,2,,1,,,1,1,2,1,,2,2,,,1,,1,,1,1,,,1,1,,3,1,1,,,1,,1,,1,,,1,,3,1,1,1,,1,,1,1,,1,,,1,,1,2,,2,1,,1,1,,,,1,,,,1,,1,,,,1,1,1,1,,2,,1,1,,,1,,2,1,,1,,,2,1,,1,1,,,1,,,,1,,1,1,,1,,,1,,,,,,,1,1,1,,1,,,,1,,,2,,1,1,,1,,,1,,,,,,,1,,,,1,,,1,,,,1,,,1,,,,1,,,,1,,,,1,,,1,1,,1,1,,,1,,,1,,1,1,,,1,1,,,1,,,1,,,1,,,,,1,1,,,1,,1,,,1,,1,,1,,,1,,,1,1,,,1,,,,,,,,,,,1,,,,1,,1,,,1,,,,,,,1,,,,1,,,,1,,,,,1,,,,,,,,1,,,,,1,,,1,,,,1,,,,,,,,,,,,1,,,,,1,,,,1,,,,,,1,,1,,,,,1,,,,,,,,1,,1,,,,2,,1,,,,,1,,,1,,,,,,1,,,,,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":1.4417847393278453,"LSB":.9414233282104184,"FSB":.2670231653999733,"HSB":3.4165631557155587,"SFS":5.3642597222566035,"LSS":1.1923327639841244,"FSS":.6720796098720202,"HSS":5.4232575026198315,"RED":3.8637357559554752,"RED-WEAK":.28508717644049475,"RED-SFS":.842884372601926,"RED-NML":2.863661493015158,"ALT-SFS":3.6850921273031827,"2RL-SFB":4.440923830977548,"3RL-SFB":1.8928798343111288,"FLW":61.522307762127554,"HLD":4.346468330345868,"FLD":20.25097775151483,"RLD":30.519634666848585,"POH":7.1553345451136785},"iqrs":{"SFB":.5831701720036211,"LSB":.9459848277507596,"FSB":.6259780907668232,"HSB":1.4695046211499188,"SFS":1.5884017790099927,"LSS":.8895049962455958,"FSS":.6617653126057215,"HSS":2.5125628140703524,"RED":3.911181523380449,"RED-WEAK":.46950681156191465,"RED-SFS":1.086714359977226,"RED-NML":2.3953923971251987,"ALT-SFS":1.5347674332252401,"2RL-SFB":1.0834137848520107,"3RL-SFB":.9654182241255538,"FLW":3.8171151323118124,"HLD":6.046843656132424,"FLD":9.81453100178487,"RLD":7.311787729028538,"POH":5.654397311289015}}},"words":layoutAnalysisCorpusTable(`self style optional none to text if the str width console bool def task defaults of return is int for in or column get end from false render line not true lines progress table no justify and else max total options span import start height time renderable new args list append default union show size overflow offset segment buffer padding row theme styletype completed with wrap len float file id spans terminal length markup cell returns color finished refresh columns rich styles box highlight plain speed bar header renderables update widths title format windows description emoji class iterable number be pad index use left tab enable any instance min print string footer mode renderabletype right cells yield add object spinner this name screen code clear highlighter set character disable control copy record type write auto count expand extend method output property that as consoleoptions last per jupyter edge init value callable legacy measurement second data taskid an center current indent log isinstance lock path pulse ratio rendered svg used complete exc join justifymethod live system will errors handle stack advance caption encoding apply by context crop force rule top tuple you buffering bytes spaces border capture dict elapsed given may result segments align characters display group re sequence tasks at check extra match objects open pager fileno meta on separator when exit frame json reader vertical binaryio content fit locals nochange period status background blank detect elif html literal manager maximum other overflowmethod raise transient allow cursor enter environ fields first full measure suffix unique visible can change char containing escape io it iter margin minimum percentage progresscolumn see stderr alt baseexception bottom colorsystem contents ignore keys must newline offsets one reading space binary cache codes collapse css ellipsis excess font pragma read remaining rules sep split thread try values after bound cover datetime enabled except export features fold information meth section stdout truecolor typing unit variant which while words all bgcolor leading replace soft steps stop terminaltheme track between consolerenderable divide hide inherit next os part pick progresstype required rows safe sum supported tag utf word back cls error filesize hook lower make position ranges remove renders reset stylesheet sys term texttype than zip batch call draw dumb field flexible generate hooks links loop need only pathlike prompt range reduce region rt software strip tb traceback tracebacktype valueerror was whitespace wrapping also ascii assert close contextmanager estimate fill func headers hex indentation inline main null otherwise pop protocol rendering renderresult repr requires sanitized seconds setter should sort styled super textio val around automatic base calculate changed classmethod constructor dataclass del dim divider either enumerate example highlighting include including info key link local namedtuple pass raises rb redirect sample standard started stdin textcolumn timestamp writing are aspect available but caller circular consoledimensions ensure filename foreground has head highlightertype indexing interactive isatty move nan negative paddingdimensions popleft pretty previous py python skip stream upper where window abc alignmethod animation ansi backgrounds barcolumn before bit boolean cached called cast checking colors compact currentframe defined download each exception exporting flex ipython isdigit items jupytermixin map non old over override prefix quiet ratios raw rlock so std strategy stylize syntax timeremainingcolumn units variables verticalalignmethod we within wrapable additional argument associated attribs bars case chrome classes closed create definition don emojivariant factory finditer frames getattr handlers home input insert inspect instances internal like middle minutes more pagercontext pulsing push readable renderhook runtime same screencontext shell slice some star stat suppress systems tabs themecontext threading typeerror wars abstractmethod alternate amount anything applied bold break ceil checkable combine contains created deque dimensions distribute do dots eight encode enumerated estimated event files fixed foot gets green handling have hint how ids isn leave magenta mapping mid names noaltscreen notrenderableerror overload panel parts printed process progresssample provided rather readline reason regarding reprhighlighter rstrip save sensitive startswith streams terminals themestack times tokens truncate typically without world your alignment alternative annotation answer application aren automatically based begin bell block both builtin calculated calculation calling chaining circle col collapsing collect construct contain convert copyright creates cx cy dataclasses dec decimal decorator desired difference different directly disabled disables divmod done downloadcolumn edges empty enables endswith entire every exits factor filter flag form formatted fragments frametype getpass getstylecallable gettimecallable guides hash heavy hello hours https included inject into invalid italic itemgetter iterate iteration its itself logging makes math matrix measurements mmap modify module moduletype monotonic now outside password portion pos positional precision probably progressbar question readcontext rect ref remainder reverse richcast run scope single spinnercolumn splitlines st step strings such support supports systempager taskprogresscolumn then timeelapsedcolumn timer tqdm trackthread typevar unable unknown usage using ut valid version wait way windowsconsolefeatures working written wt zlib above active addition adler another ansidecoder answered appendix appends arbitrary arguments attempt attr attributeerror basic being below blend br calculating calls captureerror card clamp clippath closing com command compile completion computed consolethreadlocals constants container converts copies could custom cut cyan cycle decoder decoding decoration delta descriptor dictionary dimension does dolor dolore easier elements embedded encoded env environment etc examples existing exists expandable expression extensions final fira flags flatten fonts formattimecallable found functools gb gcd generic github give grid hasattr href huston image indentations indents injected inlined inside inspecting ipsum isclass islice issue iterating itertools joiner jsonrpc kb kib known kwargs larger leaving legacywindowsterm less level lineno liveerror logrender manually metadata methods mib missingstyle newlines newtype node note notebook notice notimplemented nullhighlighter operator order oserror out parse partial paste permission platform precludes prevent printing prints provides pythonioencoding random raster rawiobase readinto readlines recorded recording red redirection regex regular replacement returned rgb richtext rocket rpartition running screenupdate seek seekable sets setting shall shape simplify since something sorted specifying starts stopped story stringify stroke tell template test textiowrapper textspan themes timedelta tracking transfer trim types underline unicodeencodeerror unless unpack unsupportedoperation updates user var variable various via warnings whence widget win won work works wraps yielding abspath accepts action actually ad adapt adds adipiscing adjusted aliqua aliquip allows already always amet anchor angeles anim`,`-1156,433,38,26,2,117,29,82,34,14,39,27,11,,3,16,16,15,3,5,1,23,21,4,10,5,11,,3,1,3,2,6,8,2,5,2,,,,1,,1,1,4,2,3,1,7,6,2,4,2,6,3,2,1,,1,,,1,1,1,,1,2,1,1,,1,,4,1,1,1,1,,,1,,1,1,1,2,,1,1,,,1,1,2,,1,1,1,,,2,1,1,,1,3,1,1,,,,,2,,,,1,,1,,,,1,,1,1,,,2,,1,,,,,1,,,,,,,,1,,1,,1,1,,,1,,,,1,,1,,,,,1,,,,,,,,1,,,,,,,1,,,1,,,1,,,,,,,,,1,,,1,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,`)};
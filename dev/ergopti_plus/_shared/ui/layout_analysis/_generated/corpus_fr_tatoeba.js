function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`fr_tatoeba`]={"chars":layoutAnalysisCorpusTable([`0123456789 easnitrulodpm.cév'fqhgbJjIàè,x-L y?CzEêMNTSPADUçk\xA0îôQO!«»VBâFû’œRùKÀHw"ÉGYÇ;:WÊïëX%$()Z/Ô°—& €²Œ#+=@[]~ō…么什甚麼`],`-479,169,189,8,53,-88,89,3,-23,-9,-201043,52209,66571,2183,10133,53,3474,378,3508,6777,2017,21107,1269,2639,1248,681,6975,1454,1758,6662,703,572,86,321,1596,1313,19,209,819,165,127,8,693,257,356,19,66,84,420,112,540,150,20,19,9,51,485,6,2,65,11,93,11,47,26,18,61,,22,11,40,39,26,9,5,29,7,54,9,12,16,16,27,2,15,16,64,4,2,5,,4,23,3,5,3,,,2,1,1,,1,,,1,,1,,,,,,,,,,,,`),"bigrams":layoutAnalysisCorpusTable([`1111111111222222222233333333334444445555556666666666777777777888888889999999999es te  earlodon  an ire  atuqi nlelmsps euu riuat'iouli  incaamcip sIs véuvà tcnreepp,s  tJruoae'omlsdstfaé vpratgvlslurttnrh  dnixndemrcmai mdtnJè'nhujndnanru Lb aiéairjoeéhfdectêEoidlzoivbér'ufdlmèsesubeebugpénaéscgcchnuifCibp-réibzycLoetCmomuUarfp-''fpérsegilpTNc lsnvcgrgujitruQjpMs 'oeoi-Cn.MraxLyluîaç ô lpNsiugfbTr-ephismpaJéoh jPecgêétdSamvnydSfPuénoécéttuEPmé œrèù-Oée oibnmu rx afyD çu«oEV\xA0n 0l-AtrÀi»o y « So i'yg'loeèrjéMèr rAxérpCgJS APé0é-Dn êcèabk'éB'FAishâg CARfx’hLxNxÇF\xA0ûamoÉBoASârûkAéhklMcf Pc?ot-l  .xD -lostk kBc q-uâ zaàî g.Tè DK Na efhu dè-ciOç?DOsée’Yà Vnbck!aSdD-5eêûgdtHMfrilryy efnow-adsuà dhodsxTpxaEdrs;aellyHèBMgszzy:IRVoGJKè -cô   lor JKPaoÊ 3ou»aaôAFyVjôJYnz0ARbe»œ8aesuwEHTbgotuëe Ahhnx  "GSdkuvîOlrs -1Eerrû’LobhuâèLShlmtè'FGRnnnptz’'IPllmt  "2Hmnw\xA0   '-7CRt'adzÉ"Kw\xA0'BOegmyzz6DTeo'-bcdv\xA0Acn’-4AWl\xA0é DFNPbmuw\xA0â '-CMghklm\xA0\xA0àé-ASghopy\xA0é KVcdoryïGHITsà%59AEMSbdeffgikknoyz\xA0\xA0\xA0êî’ -Cjlr\xA0«é ?IKORWYny\xA0--.AGMObhimwx\xA0êï’"'-0CCEFchklopuuyy\xA0â "-.0?AAETWacfgknpptvx\xA0\xA0\xA0\xA0    !1689?AADDEGILYdghhillmnsy\xA0\xA0\xA0Éé!"""$'--ADEILMNSTTVVWadginnosz\xA0\xA0\xA0é’  ""-17AHLMNOOOOORSTTVWZefilmoxxyy\xA0\xA0\xA0\xA0ôû   ,-.00022458CCFIJOPSVXXbbbdfiikkprrstuuww\xA0\xA0»Ôâîïïïôù—   !"""""""$%''))-0029ABBBCCDDEEIIILMMOQSSUUUUVVVXbbbbcghhkklnoqtuvwxxz\xA0\xA0«Éëôô’    """""""'''''(),----.../0011133344556789AAAAABBBDEEFGHIIIILLMMNNNNOOPSSSSSSTTWXXXZbccdddeeeghhhikklmmmppqrstttuuvvy\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0«««°Éââêïïôû ’’’  €     !!"""""""""""""""#$$&&&'''''((((((+,,,---------.............////000000012222233445566677779999:=?@AAAAAAAABBBBBBCCCCCCCDDDDDDEEEEEEFFFFFFFGGGGGHHHHHIIIIIIIIIIJJJKKKLLLLLLMMMMMMNNNNNNOOOOOOOOPPPPPPPPRRRRSSSSSSSSTTTTTTTTTUUUUVXXYZ[]aaaabbccccddeeeffffffggghjklmmmmnnnnnooopppqqrsssssttttttuuvvvvwwwwxxyyyyyyyzz~\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0«««««««««°°²²»ÇÉÉÔàâçèèéééééêëïïïïïôùùōŒŒ ’’’…          €么什甚麼`,`0123456789012345678901234567890135690345680123456789012345678013567890123456789  d splnieeneu as tcs remnerutte .aetaevuesna  rraeinlnqflsosuaeror.loue io àihdimtre sjbaeotmvlero'aiioattéaltlueiuuixs.én.ei?'co oazpéiipmgmut.'riaaveiégc'r'oelhmvegcdolacoiocastlsdro t.rirèépo ébs-i'le,vocapséb.érru iudqeeèritcpga- tap -''céandmf vhursln,xna.uoocyspfélllumaf,uju'éa Joypbbmov ogy.'eè.tîaêt!qèecxééuuuêc-huéqut.av éTuog'imdhsofèuqa.aéabg,fjémô oseênMu,m inffC.,é  g«vp1qloeAof\xA0dno»çç àju'  p ù»sN SigP yéoêtkdtqà,ecpFbvauçêhtoeBsub0aliêKc.v-syA iàrp-œèt Lale cano-'iaa?tk.htoon'gfrimqôe,.kèIrè ûêemDâ\xA0eoEd qûya?oeô5 b c2. \xA0nOè.anRaeÉa,Hbê ,3ègnœzuu\xA0éùhooeo-Yej y  çuû'U çv m-èii.ykcklcGwsr aêj,my.œîrv’y,e.txtmôf z\xA0’y.aqrêâèaem toièr’yb!psl;VWg,h"ialwjtk îh,hémiupaipu yo.tite.i ohkk uorj.ëc-ly:r,y’ 8z am .zêlsh-\xA04s xqâûliiwââ’mduh.fyllIieéhlzââ,uEnèâôsb6w. en-eP79QHo ’a\xA0âïyic,onJœahjg uz  è'keOyê vèlf,èéf cadChîueii.’q-slUîYrmss-p,QT,çhhth a,nOi0iuqgï" soéci’  . kdèpyd",â,iku\xA0xdu!ANlcoXBD’b\xA0E â» mukuiax,crà»juulœ\xA0\xA0ûiuDnehJUa,ilmo’mpnénèêrt:n(Au0$" -ihhe- bskô môyShpÀ-:ÀÇ\xA0....»dy rvé ’unêltwv\xA0lôngLMVl\xA0"CSV É go.hràéuA-é éo\xA0w-jbm-"é0dméœ ;N Ze..uèlIVcgrxhyVôNeéûûy-âzfé-ôBanq m'ô "q %1\xA0,..%h.ul.é ékrIX,bmh-"hé çwzl"\xA0ïhoIb\xA0tpmdnvn. %ZÊ BLPTbpq..sv ,œ26hhblué OAV rDIsy'cbII’NSet.DIedvè D jê,lû"êû’ëîs"olefAv.,kêm$x€HMOQadm .mtôs.01OTV1BI2eh,/\xA0,. h ehhh,\xA0"BSè  ".mSféiâSXb AtrtACEétzC.CSclqTsr ,ieûbâbt\xA0âï y"3œ)mt"-tî"y.j)dnwwînœw.134FKUruvÇDMQCpbiq, .c!EIyAS #[èŒ—?»EIUefginostvÀ什甚S,1'B\xA0&Sfpè-5aep~.9\xA0—59ACIKLMP",JNPSTVWcjm—0Ehn3459° €h%-ey\xA0%e,\xA0$ "%\xA0%,\xA0°%,/e31!gCKLMTaex+ADIMy"FLTVyé-GIJs .DEFNa .BELMê AEIl EKyôBCFVdegkwz.LM OU 13Flâ IPSdâ .H°ô’.ERSadop .3DKThy&AES BHMNTvé .AHLOâ’  CRrTbéi.J."'aë"î"dmê"j)/?"gpt\xA0îfwz-pōk)/w\xA0;?°âœ")\xA0!bk,-…bdrwî)/;fgj"],.â ,brth²"@ij\xA0²èhy1&;GHRYgotêCEHJLNOTV 3-= Agm "qàfp"-kzèp  .rtw ,  di?AHs CPTelopvÊ ."么麼"`],`-115,98,4,8,-4,-9,10,1,-14,-24,4,36,2,-3,4,-9,9,-2,1,2,-42,39,2,1,-1,,1,,,-2,-8,5,4,-7,8,-1,-41,42,,-1,-2,1,-9,11,,,,-2,2,,-2,2,-6,6,,,,-1,1,-2,1,-9,10,-1,1,-4,3,-1,1,-6,7,-5,4,-6,3,,-6,3,3,-58111,24919,10955,33,1648,49,2117,616,312,157,552,1689,272,40,454,235,329,33,420,902,837,271,6,361,50,347,20,521,738,189,5,40,265,160,36,241,21,296,343,239,59,85,6,65,273,12,9,103,5,26,3,129,54,11,15,177,92,112,15,51,267,10,54,164,25,152,83,35,29,43,42,84,31,42,24,56,309,4,4,17,33,205,21,3,103,33,128,49,19,7,5,112,18,73,59,66,17,21,147,14,94,4,73,95,29,67,2,7,39,62,42,6,32,53,28,21,4,18,17,11,46,11,57,14,22,12,67,3,28,11,16,16,79,54,1,5,7,57,20,6,70,12,22,8,66,18,4,7,1,4,4,6,20,46,8,37,9,45,24,25,8,2,11,9,87,8,11,10,28,21,2,15,1,27,25,8,2,4,1,46,11,10,31,39,24,7,13,32,4,4,5,4,20,29,6,17,,1,12,29,25,,3,5,25,2,6,,1,2,15,6,47,2,25,5,4,1,12,11,4,9,13,18,2,,27,2,2,6,8,2,6,3,12,5,7,14,1,5,9,12,5,19,3,7,,,9,,16,8,,,7,13,5,2,12,6,1,25,2,1,1,1,4,1,5,8,6,3,5,4,17,10,11,4,19,1,5,4,,9,9,,2,6,6,5,,1,3,6,2,12,,2,2,,2,,1,5,7,11,5,7,,4,2,2,2,,1,1,5,2,8,18,2,3,7,,9,,6,7,6,1,6,,1,1,4,8,1,6,3,3,,1,2,3,1,,,1,5,,3,5,2,12,,5,1,2,3,1,9,2,2,,1,1,1,3,1,5,1,,1,4,4,,5,2,,1,3,1,1,3,1,,,2,1,,1,2,5,1,1,,1,3,1,,1,1,,,2,4,1,1,4,10,4,2,2,2,1,2,2,1,,2,,2,,2,2,3,,3,,2,3,,2,2,1,3,,4,,,1,5,1,1,1,1,1,,,,1,,2,1,,5,1,1,1,1,,2,2,1,1,2,,1,1,,1,,1,1,,1,1,,,1,1,4,,1,,2,4,,,1,,,,2,,1,,,1,,1,1,,1,,,1,,,1,,,1,,,1,,1,,,,1,1,1,,1,,,1,1,1,1,,3,,1,,,1,,1,,,1,,2,,,1,,,1,,,1,,,,,1,,,1,,,1,,1,,,,,1,,1,,1,,,1,,,1,,1,,1,1,,,,,1,1,,1,,,1,1,,,,1,1,,,,,,1,,,,,,1,,,,1,,,1,,,1,1,,,,1,,,,1,1,1,,1,,,,,,1,1,,,,,1,,,,1,,,,,1,1,,,,1,,,,,,,1,,,,,1,,,1,,,1,,,1,,,,1,,,,,,,1,,,,,,1,,,,,,,,,1,,1,,,,,1,,,,,,,,,,1,,,,1,,,,,,,,,1,,1,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,1,,,,1,,,,,,,,,1,,,,,1,,,,,,,1,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`11111111111111111111111111111111111222223333344444555666777888888888999999999999999999999999999999 edlre e n nesieq eelloiI auoe  usue pJaon a  s ee tuest te s lm  a'p m siucae i  pee ei et    o'risat rrreuv sè m fescm  e aescdnoo iavu qJieroa stdnetuolteur onàoatt vldaoottjeacEejcsépec'mter l urtenateapeptn  laenlneuatstn eusabmelvmsttirsnnètaii eeviaepats is sn L aoléeiilvqa n  tatp sauuidnssdaoaaite maealn  spuéronu   isttelios LarsprnLnvbpra pg  oi nêsi-Ccariuai'us sarinspoanva'rie nmtzsidgr 'tn hnroéseaoeyredieunesudgrsglgisn  aiasé-lu  dras  isrs it t, leisbabepnmricbrirrrioa'raprst nrlnq 'olrm iênstéé dvuilclorv ti'trmé ruasnuuu ltsmuuM vntpstucsu nNdiulsenvcsmplnxinatahfpuUaacàin auaac huCCgadll eTlumn,nrataéentfijr ltéertusn,hafrl snpéeprsaastdeNeirsg,fhmrdccaln   isThmlvermméndgf''damnpuailuo uaemvui ovel deotêeluiotv Pr ié-gtttcoaijnrr,oaeelé mijrr'nir as uhlrel-t néeimnààrselrpcstenox,éettalnv  eot 'aer'airu o euéitudunotàip r,dafruvditnoaiQeep'JdvoeféeimnpspéScraralruèr cdjr  i-cma ditau crOdhssénotuh   dirmUaboptuvtCqefnéé'dhinbvaciruamMcnaehnréaidortuéacdhnccenrr Iaiuczafznstuirthioeiloou rinv n-mrnçémnuimnssuinésu  aaeit'efissnouipuupllmpàœhnnmEeubchltalovtuueoovP,immu celtloué inrrh,mnrsv uxî ecdr''lmnrr ceinpsé'elabcoréLdorrtfioçôcfnàfllu-lmpubei ,brç jafséségsSaafimnréacigrccfsijlnp ''Eadeoaprddh  aemralaeloppàSnssté lnpsv Vceiruéddrsdt aiubintuz abrry 'cilnorosv»dmttdirsué npyPbeeorrràé'diorijllnotuaaadiimnttvacubpprtèêahiiixéehilmAcddeefiiqs 'ddeeeot x aailmopt,elnuxy afsacloè ,bdgmnéé'ahlnnné'acfgloginprrstTcceorru firrstu akouvPbesuuaennnprrsstxellnooCJbdpà'rsv ahmrr egmnscfhiinr  FJeeffpuyyllru cettuéacioz bdmnuÇAcgiréact ccfnrtè hhinpr  ''aiiossuhsu Qaalrxz hnnéenuuéé'Sfil  FaeffilnàéJbdfiiloruvéTabeehnrt 'mmooot  .cdfllrvéé iiox'Naairsé'Dcdelmnnouv Mdgllnnoooosvx\xA0 ,adpsuxéé  Mglnoprs-SabdloprtxÉacdeenrxyéACcssuz opé  cdeennruéé Pacdfhiovéabdefinsuééô0adnnooovàAdiopuxéî,rvvé -beefghoorrsuàè'ACMaccelnpruyà-Ainnnpprux  acdfilnnorstuuehjlnnsttu abcefgorrruè   Ubbcdegllmnnprst ?CObelnoo,.llnnss'Qaaachijrrsuuuâ'-.aaaccgimosstuvâ'cghillmoprtuôô ,dfimooopprsvvx\xA0î  PQeeilllmnprrsuzêDaaaabcegginp -ADddeiimmmrtu -AKacelnnpssuvç Cbcddooooruuéé Lglmoopprssstzàî acegiiilnppprsàaabcdfglrsvâ ccghmnrsuuuuuyàé’-accddillooprrssssuuu-DLcccdeflmnostéê  acdfnoorttuuu aaaceiiorrrrrssuxxy   '-?Laaadeefgiorrsuuuuééé  LMaabeffghlmoopvé 'ELMcdddeegilnrrué  -aeehkmmstuuàé  -BNaaaeeioorsttxç RYceginpuuvè  aijmrsttÀèééû’   BNOellosuéù 1Bcegllnnrstvyé 'DMadilmopsttzàî 0BCETabbdeeghnrrsxyzéééù -ACPaaaaddghimnnoooprrryyzèû JPaaddehinrssttvxéê 0BIJceiiimnooprrrrsuéô Lacccdeijlllnnnoprstuuuxx  KVaadeehhiimmmnoprrsstt»ééé Daaaaacccgikmmoprsxyàèééœ   .acegilmnooorrrrssuÊéé   'aacfhiillmnoooppstuuuvyzô  'NSVYbcccddeflmnnrrrrstéîîPaeeeghilmopprruuvxÀàéœ .0Saaddddeeefgiiillllmnorsstuuuvxyéé''Caaabbcddeffimnoooorrttuuvwyyàèû .DNaahhiilmmnnooopttttuuuuà   'DEcddddeghhiijlllnooprssttttz    '-JLSaabdeeegggghhiinnnpsstuuvzàâîù    0LORabccffggijmmmnnnpprrrrtuuxxÀê    AGJabbbceffilmoprrrstuvyé   ''HPaabbccdeefgggiiiiilllnnoooprrrrstuuvxzÀ      '0DVaaafghhiiilnnooorttuuvzâèé  '-..Abdddddeeeffgiiiiklnooppprrruuvèèèééééô    ',.ALMSTVaaaabcddefffgiiillnnnoopsttuuuxzé’  '-NPaacccdfhhiiiimnnoppqrrssstuuuuvxéû   AGMacceeeeefghilmmnopprstuuuxxxyàààâé  ',ABFacceegghhhijkllnooooooooprrrrrrttuuuvxy«éé    BDFaaccdefhhilllmnnnooprrrrrssssssuuu\xA0âééééé    "'',EKaabbcceeeeegiijklllmnooopppqqrrttttuuuuy««é   '-.5ACEGJMMMRSSTbccddddeefhiiillmnnnoorssstuuwxyzzèé’    ---DDNQaaddddeeeeefghllllmmmnnnnooprrrrsssttuyzzà  '''3:ANaaabdeeeeeeiiikllnnnoooppprtttuxzéééê     ,8CNTabcccccgghiiillmmmnnooooprrrrrruuààéùœ     ',-25ASaaabcccceeeeeeeghiiiklmmmnnnoooprsstttuyyy«ééééù         ''..AACDDEFHNOSSaabbbcccdddeeeeeffghhhiiiilmmmmnopprrrttuuxyyàéééë  '-DLMMPabcccdddeeeehikklllmnnnnnnooooooppprrrsstttuuuwxxxyz\xA0«àçéù ''.ACDMMMORSTVabccceeeefgggiiiiiklllllmmnnnnoooooopprssstttuuuvzzz««àéëîù  0DFHJNPVaaaaabbbcccdddeeeeefhhilmmnnnoppprrrrrssssttttuuuuuvvxxxxxyzz\xA0«çèèééééùûû  '',-..57?BDEJMRRSSaaabbcccdddeeefgghhiiiiilllllmnnnnoooopprrssssstttuuuuuvwwy»Ààààâéééôô        '-.CJLLMTaaaaaacccccdddeeeeeffffggghhiijjklllmmnnnooorrrsssstttuuvwwyyyz\xA0\xA0««««Éààçééééêîô             ',,-56CFGHHJLNPSSVaaaaabbbcccdddddeeeeeeeeeeeffghhhhiiiiiijjjlllllllmmmmmmnoooppprrrrrrsssssssttttuuuuuuxxyyy\xA0««««»àààé           !'',--AACDEHJJKLSTTYaaaaaaabbbccdddddddeeeeefgghhhhiiiijkkkklllmmnnnnnnooooooppppqrrrrsssstttttuuuuuuxxyyz\xA0\xA0\xA0«ÀÉÉààéûûû’’            !!'',--...111;;;AABEGHHIJNPRRSSSTVaaaaaaaabbbccdeeeeffggghhhhhhhiiiijjjjjllllmmmmnnnnnnnoooooppppprrrrrrrssssssttttuuuuuvxxxxyyzz\xA0«ààâéééééééêùùû’           "''--.00113348AABCCEINNOSTTTTVaaaaaabbbbbccccccdddeeeeffffgggggghhiiiijjkkklllmmmmnnnoooooooppppppqrrrrrsssssttttttuuuuuuuuuuuuvxxxxy\xA0\xA0àéééû’’            %''',----..000589?AACCCDHHIJJKLMOPRRTVYaaaaaaaaaabbbbbbbcccddddeeeeeeeeefffgggggghhhiiiijkllllllmmmnnnnnnnnooooooopprrrrrrrsssssssssstttttuuuuuuuvvxxxyyyyyyzz\xA0\xA0\xA0\xA0«««âééééû’                  !""'''''-00???AABBDDEEJKLMNPPPSTTVaaaaaaaabbbbbcccccccdddddddeeeeeeeeeffffggggiiiiiiiiiiikkkkkllllllllmmmmmnnnnnnnnnnnnooooooooppppqrrrrssssssttttttuuuuuvvvvvxxyyy\xA0\xA0\xA0«««««ÀÉààââçééêïùû’’                  !'''''',,--..0112234AABBCCCDEEEFHIIJJKLLMMMNNPPRRRRSSSSSSSTTVVWWWYaaaaaaaaabbccccccdeeeeeeeeeffffggghhhhhhhiiiiiiijkllllllllllmmmmmmmmmnnnnnnnnnnnnnnooooooooopppppprrrrrrrrrrrrsssssstttttttttuuuuuuuuuuvvvvvvwxyyyyzzz\xA0\xA0\xA0«««Àààààççèééêôùùûûûû’                      !',,,------.124;AABBBCDGGGHHHKLLLLMMMNOOPPRRRSSSTTVVVWZaaaaaaaaabbbbbbccddddddddddeeeeeeeeeffffgggggggggggghhhhhhhiiiiiiiiiiiiiiijjjkkkkkklllllllllllmmmmnnnnnnnnnnnnnnnnnnoooooooooooppppqqrrrrrrrrrrrrrrrrrrrrsssssssssssttttttttttttuuuuuuuuuuvwwwwxxyyzz\xA0\xA0««ààààçèééééééïûû’                        !!"'''''',,--------.....00022233466679::;AAAAAABBBBCCCCDDDDDEEFHHIIJJJJKKKKLLLMNOOOORRRRRRRSSSTTVWaaaaaaaaaaaaaaaaaaaabbbbbccccccccccdddddddddddeeeeeeeeeeeeeeeeffgggggggggggghhhhhhhhiiiiiiiiiiiiiiiiiiiijjkkkkkllllllllllllllllmmmmmnnnnnnnnnnnnnnnooooooooooooppppppppqqrrrrrrrrrrrrrrrrrrsssssssssssssssssttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuvvvvwwxxxxxxxxyyyyyyyyyyyyzzz\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0«««««»ÀÔàààâçééééééééééééêîîïûûû’’’’’                                              !!!"""""$'''''''),,,,,,,-------...000011111233334455567899:::;;;??????AAAAAABBBBCCDDDDDDDDDDEEEEEEGGGHHHHHIIIJJJKKKKKKLLLLLLMMMMMMMMMNNNPPPPQQRRRRSSSSSTTTTUVVVWWXYYaaaaaaaaaaabbbbbbbbbbbbbbbbcccccccccccccccddddddddeeeeeeeeeeeeeeeeffffffffffffffffggggggggggggghhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjkkkkkkkkkkkkkkkllllllllllllllllllmmmmmmmmmmmmmnnnnnnnnnnnnnnnoooooooooooooooooooppppppppppqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssstttttttttttuuuuuuuuuuuuuuuuuuuuuvvvwwxxxxxyyyyyyyyyyyyyzzzzzzzzz\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0«««»»»»»ÀÀÀÉÉÊààààààààààààéééééééééééééééêêêêêïïïôôôôôùùûûû’’’’’’’’’                                                                  !!!!!"""""""""""""""""""$''''''''',,,,,-------------------........000000000011111111111222222223333333344445555555556677778999::;;??AAAAAAAAAAAAAAAAAABBBBBCCCCCDDDDDDDDDDEEEEEEEEFFFFFGGGGGHHHHHHHHIIIIIIIJJJJJJKKKKLLLLMMMMMMMMMMMNNNNNNNOOOOOOOPPPPRRSSSSSSSSSSSSSSSSSSSSTTTTTTTTTUUUVVVVVWWWWWXXXYYaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbcccccccccccccccccccccccddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjkkkkkkkkkkkkkkkkkkkklllllllllllllllllllllllmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooopppppppppqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrssssssssssssssssssssssssttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvwwwwwwxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzz\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0«««««««««««««««««««°»»»ÀÀÀÀÇÉàààààààààââââââçèééééééééééééééééêêêëîîîïïïïïïôôôùùùûûûû’’’’                                                                                                                                                                                               !!!!!!!!!!!!!!!""""""""""""""""""""""""""""""""""""""""""""""""""""#$$$%%%%%&&&'''''''''''''''''''''''''''''''''''''(((((((())),,,,,,,,,,,,,-------------------------------------------...........................//////000000000000000000000000000000000000111111111111111111111111111112222222222222222222222222222222333333333333333344444444444445555555555555555666666666666666777777777777777777788888888888888888888899999999999999999::::::::::;;;;;=???????@AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEFFFFFFFFFFFFFFFFFFGGGGGGGGGGGGGHHHHHHHHHHHHHHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJJJJJJJJJJJJJJJKKKKKKKKKKKKKKKKLLLLLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPPPPPPPRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTTTTUUUUUUUUVVVVVVVVVVVVVVVVVWWWWWWWWXXXXXXXXXXYYYYYYZZ[aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccccccccccccccccccccdddddddddddddddddddddddddddddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffffffgggggggggggggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjjjjjjjjjjkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkllllllllllllllllllllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppppppppppppppppqqqqqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssssssssssssssssssssssssssttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvwwwwwwwwwwwwwxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyyzzzzzzzzzzzzzzzzzzzzzzzzzz~\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0««««««««««««««««««««««««««««««««««««««««««««°°²²»»»»»»»»»»ÀÀÀÀÀÀÇÉÉÉÉÉÉÉÉÔààààààààààààààààààââââççççèèèèééééééééééééééééééééééééééééééééééééééêêëëëëîïïïïïïïïôôôôôôôôôôôùùùùùùùùûûûûûûûûûōŒŒœœœ————’’’’’’’’’’’’’’’’’’’’…                   €€么什甚麼`,`00000111222334455667778888999999999000050124613559036025378036666688122233444455666777777788888999dseeenpsltqe ts ul  lantluisuràee r caeiusespm s nlen   ar poveepcnaames lnei aeftou n rs  cprdneaoen t eeuxoa rsaéa  omdnnn l ha nnmliartu'rsemuvsae toii r t dit un tjo'uvuréioaiolreh tlmoio nsd diaet nez e runedutstao vv u cs r sla,eeo e nèe ts  mnvmreelnr esce rudlejine rqtuiunb'il usef r'enrd e'pn gsrzfe mr  ba o eiittvsm  e cesiaie tir  adeie valebgustst dv'e ie   ai,aaracgoomi rrurè atp - nea réu meaoitauut  tre ire  see  eertt'farn e t ejtiat frsersov,lr jsuvooue re'tthrosio tsua roi-uas  cugel  aéstn ocryoe  'oémleh ra ee ceple  csha éaj oba  r a eeaêdoieeq lgro'asoe l b peoèeniîe m e lmciaoxeol ei amuita  ée icer so 'ep'i   od'd aris oin trlstmrqéinensgsn ioiéehr ltare ioib i apisiouaaée eopr a' iirrvio  frolic'suemn 'lrtigocjg ce- itu mef d nglme pbsaoéatxêpnecmelinimiJé cbpa  é t te'tan,r  ln alademvun bitiaelfn hrnnr tiirv ua  pcm isrose' e cpdugroaaiasreeutêiuieroedbale,smebeéuohi iipie'nôn nienéooociu-oavmti,oènrlphééoaeuui praéantiéqilttdoal cxauctursyir curueqitmdmomlmc'e uf at s  iu sr  lnbçrliibvjueoo aonni itrnçct Ttvmsgrh aeo- m  aivsooel ua sassdoae'écllo rlrbuia ébppvcteoaùcptnedéi éu éuc  tmvloeeyioaeéoiuvgpetêiaplucds'éyré é uat en oaè t otpevta aqapenaajp,e i cu éc   uvéeauesfà dégaont'ttuio'oeoé tiét fp'feo a 'iessaaasilohvnad 'i au atn ld  l-euoceaaic egrumii iiaeécdatvyêpeuapsnaçè daisnneaiivnisnnre èiuhéeyaiaéêdatcni sv p-anépvuaé rr cuiie rrsxmio s-peéinai vigc énlripaapcf uaa's shdue'insàriuliursea iœ'oaa liérsognn ev«yykteeac- 'r- isiasaeu nuufime'uée a urFseoemufuecaafemruesér'ttelifeeeu sPaliii dacr reeeigasrénsrfcihruad evtoétgiiggahm ruactoi tugl'i  Cectuctrvlqo'ft,1«ableèelo coeifns hvxaloyr xaaeêohbéruûide\xA0eoaaèééjntanppoogtsipdeeé  iiainaus. teéceqrtuûia»J séuup cpe»aneslriamemi èdlit-tsôi.svi emm'tpue bdeccn iproqoiftâemréiabsamra'ufefpmrvt0t 'éiine l ttai lt paigctrllinn s aet nhpaam ctlaat s buciisitur fs,aeêpicoceto,lxa'oeseré'àbuœriiyiospsMacnré énal besoscsÉ\xA0hùeuieil  oàde.eaucnriomaimcertgim drr hn otiéa'eth ro- éapuvo tt?  uémllsuéboiéc?taoruvznesépnadtcm taist oésirniirUuo u exippê-séeneni u ee-iréades  ûbcgmrmvglN'm'bpuaro'eee -n!dule loàdioédi buaèorri iocéilèôééiu ejléo nantau émléiieabaepéfisêio il, i é fi-dvAéniîr'gra'i dgdcgkcp r  aotéu e ,oJNdad aiuçe xfntnisp ccé bmMN'e géraéliàelp atLot'eoeis xuéitaerulolsclao u-ult aDYcee dtbrr rdcatpupeoenaouuaxasMgyao o-.o q sreCTlioupauiéi  s0olcé terlmyé  géeêturèmnotas  tA iososerinçeaeféi o  fp Ilphaclpraiâèm'jtcitauyéao bt;’ery anébngahèéipvtB0otaedacdeé,pedléôeeeliowaoéérgoaoè ssrie-enrt eAoyodma tiélseoévîptt thi,  nœi  gjéiktoreuèb up a gbeu1Rl.runiètpc jsaaoè 'stgp5KrAcferôgr tm'biultaadhteseppra'ae o'er   f éuuehuvt pttls-dfarpoofah.sdri   niS  alx 'im hwlodds aaoiot afoairé lloaéeciujsyeudaoam bttuioht pa cm tté 'oipaéetuuès boëtetuuacpr dntééuoeouèga,els' ousilépuysuuy 3CKfAli'mcuioar\xA0 aeueèt fgé csillo  gl :235 'sila tiéiécu''ecgu sfkuuc-aap tBHIvtaauaitkqismca p diu cêafJMSaiialsir é- n eer.gnéémoé tmnu  ioû hcfé - ABMSbhi ei gluioâforococmtruépéo mdgThop  né  séé  uileccdkamuru hrciriiaglvfgmvm?FKLé  r'aaae cltâieifaeuegltgo gérsou-o ai ,nuGzue'è b ltiaaebdef  ofaiuci t\xA0b eeyu  rTatseihos nouziéekhbpccuétp gjx ci    t Ssé iriî cruoteièpeiilfblnopptèodpstu uâcréits br8COuiéucgeua leéè oééachvèi acmâ  ikèénpy»caaegjBEké,eé xapslé c aloséooiaaceeé uwhho  svaalrbmrs \xA0\xA0fQpwém 0u’nroaaeoaueayè'èè  mséalm'taacucnuité lneep ocpiEHmrdoteèau u-eré .adteiéeit’aii.aizns  cem-.éoôt  i KéAoâ0 u'cpuêé -eftçacm eô cobkrils  -te  dppt1JPh»  oarvo,ehitae gxzai sél’crsy egglouik  f u7CWa»A v0 vodkz  io  bfuuuziicfle'aééaisgnr u uaeheuéé\xA0 tv  12HilmoîœIh .luaeiseaaueolyeoseht m’  -loaaèioydvzè  ap ttpâakê agq cl bsvl16îY''aaevu st  écknwee-iayè,  fgiy  bppv hu oéiueeo cm-it soQ\xA0,al Seo freemohehaailhir  lrl io-ptxèi'amàâeodfsu cgino,uuou  irs’ è  a \xA0\xA0dln Vb oui''robcosuiiéiqt'eu  .cg uéomoé aotitê acsé-ceu  'é nrzéeoacpt   aJ\xA0acscchç lrEsuœ d     eusueeeeurrçuueiu ov u\xA0olurébbdfm 'iééiadié dlree r  efé h\xA0 glnpian     \xA0taaett0KOPelssHs aoiuèrbklmxîaooéégi’--ijn,iié,or ippiuesyàabju’mnr  a eyé -ofpéaa aé O»   \xA0c  o.msvtcmBCDDIJLPRVcfjE  l  hrraeuioaeuacjln   éakè'aei      acgnryrâgiioé-bfprz'auaefloyé  anny bdmhué abguè cpèééé hoé  dikzii epC  \xA0\xA0    â14AGPSUYgué Ea pykshini'eoao'eo   lnrsaééhé aadréé  lu é tainè.aanuiiko.adip .ceyècdlmuv alt -duç  aehisuè bortx i,o NPl  ct  g ltaé?1AELNSTWbmp  io cà   015   jlrnroon''iuéahoaoilmrrruzouœ cu jpx  ios ainné alor'aeou'byâ eem 'aaggékmnou hièé -aglpé ahuè   .o alpsa eiuosz s\xA0  l effmosl  te2EGORSackp« uœBy    8  0 hiehonnailu'aeii ddikniluué hiké’ 'a -df léé aoottiè tzza’aepaeé  û’itéekorssï anuâéu yèéé  itu aioté'.abdeosstyêr cei :T\xA0 gvraa49GKLMMPVivâ Ooo fnru   ,0 00 -ceioaaecaeeuikaaaeuo .ffilnstz aeorsu téayyé efnrtvy  luabehiliosanrzo ''isuéamo    'acé abghllps  bffvé     -aauy hoy bbbcdgléô-.e aacst uJPhÀ \xA0\xA0l  ai a?1118:AHVYaggiknoÀ\xA0 JAaehos . "»cuor'onniioioaoreaau cjmmnnoaeité    aho'-aosv’  -adimns efi ééê  adfgnsswx aeooaefghuu’aeils -efgjnuxèéé    fpsx  is   "- -hino    mo  nrèaeeeuai amETl  \xA0\xA0\xA0 t \xA0ntuorns  aé?-9ADDEFLOOSTTWaaÇ AHaioé  hm 0$ 2 50 nyeiDae'dvxoocmoua''aiuaaioeeeoaaiittu-eaéahia hnnosuzïee  eeou' "-aefty\xA0 aeo  aamnoyé -agiox\xA0a amnoouèé’’ bimuuuyê   abegiiilt\xA0ç bbggnouvaeotéô  aabcnpt\xA0éô  '-hk --hiou\xA0 aflmrsté’’aaauéényadgl -e!0V       -augagvt     to!»!2;EEOPRRRTWWdhimryz"o   Zbhmns»435 ltaeoaiouéaoéoeuàèeileVxereoéapuaéNaeaé nnossttïaeosuuek '-eiowé’’ -fflotuû fs   aeioostuuéiiorsuy   --bcefgilopr''o  eiio ''cllovè’’aâé’   -acdeeggimoorvô  cdllmotxé  eé      "ceehikostuy\xA0èéé  -hikoosè’     ''hluuè  'cdlnnxzèaaiiaf széPq \xA0   \xA0us    bfe mœ 124567AAFIJMOORSTfhouwô   AHIUÉâ  ceffghnq       0  ,    000    clmmnoaaerDeloiorééimlaémr''ouaaou'eeiucghrehiooéé'eyVoro     .effkknpsstyzzï ,iim ahiioorsy.eiinosyéû’   "-adddkrrstwy û   eghioouâé aaloty\xA0   -ccddfgjmnorssty\xA0ààaais   efiiiloopppsu\xA0 .bpy    aeeijotx\xA0çédefggklltuïù  auuçè       .bbceenoooâçéô    '-..eflmopsu’      '-aacehiuu\xA0è     'bddggiklmnpprr\xA0airuho  ---ai    -.adenoss-aaCDILMmn»   \xA0\xA0  t \xA0\xA0tu   .cinooos\xA0tmtv  laeeio?"""""""%12234599ABCCDDFLMMOQSSTUVXXertv«ÉÊâé     NVbq IOOeiov,      "Bdptttœ  .   %  37e1  01 1 %08   5            hiluuvarrél’ 'VeeeiorédhilmxorueiooéDnteiéaeiuuyeioou’aaciiiooé'aialruIuaooéIekp’hooôeaioeieouhllnoruvz\xA0      iiiiosuuvy    -Dahhhhloooy aaaeiu’   cdflllmmoxxxy   -aaeeeiiosuéé   -aagiioruè     eijoorsuéê   --ccdfghkkkllmmnooqrsstvxxz ''eeo   ,aaaeeiiooyyacggmopstuuu\xA0àéôôû   'ipuyyèé’   agijknrsuyyyz .adgiikkkkmpruuyéêiopsttuué û   -.accccefikkoooppsstuvyzâ      "-ackmmottuuy\xA0éé’    "--.ahh      'bccefgmoppprzïiuéan  -ci  aamnnpprsué    -alzzAAABSbcds \xA0\xA0    \xA0   lvt       .\xA0\xA0\xA0         aghnooslntttens,kntt    raaaeehhiê"""""(2222345568999AAAABCDDEFGGGHIIJLMMNOPSSTTTUWXZbcekkooppsvz«Éé         .AABCLNPQSSSVmp AAEIOOséô    0 1OTVaacefgmoppsstv  0BI»        016\xA0  ,001689e\xA0   25778     ,59 05h    058eh h  07  9\xA0       Sddfhiikmmorrtvè aalouOaelu 'AaiimuééSdfhmnruaaouéeoruéaaiiiuâé ISXnr aeoou’aaey'ait'.aeoortuéê'AEIioé bhuuuuCalroéAAACaacehhiiiiloppqu'ehiorrsôNSt Iiioaaaor,Iiau    -.bbccddeghklmoprsxxyzïïï   aaabdiosuuyyyâèû   --aabehikoooouyâèèé    ''-aaeghinoostuuy’’  "-.abbccdddgggiipprssttvyâï       fillé    -aaeghimorsuuuèééé       ..3aiiimnuuuuy\xA0ééœ       "-.aaeeeefllnnoprstvééaiiouu’    aaaaeiiossuuuuyé  '-abddffgllmnoptuuyâ’ '.aaaaeeeinootuyé        "--.adddhhiklnnooqruyyz\xA0ô’      -.aabbcdeeefijllmnppprrrsstwwzï iiosttuèô    "aacddfffijkllnopprstuuuwèéê         "--aaaiiotu\xA0é’    '---ehinootuâé’   '-aabbbdfhkmnpstwxëî’aeeinoêîœaaaaes "-aeeeiiiiopté     aaadelmnorrwôô     -.aaaeeu13BCDDDLMNOSUaccdpppssuvÇ       AMQ\xA0\xA0\xA0\xA0\xA0\xA0\xA0  C       al  .\xA0\xA0\xA0\xA0\xA0\xA0binpttag .abbgijorv\xA0çéééqtvlnnt,ddes ttt    clrahiy!m»!"""""""""""""""#$$''''((((((-00122222233333333444445555566667778?AAAAABBBBBCCCCCDEEEEFFFGGHIIIIJJLLLMMMNNNNNOOOOOOOOOOOPPPPPPRRSSSSSSTTUVVVXXXXYYZ[aaacfggghikmmnnnorsssttxx«««««ÇàâçèŒ— €€            "»         AAAABCCCCEHHIJJLMMOOPTTTUVaaddefginopstvÀ 什甚S ,1     'B\xA0  &AAEEEHHHIIOOOSUUUUUaefimmpsttyÉÉàè-5aepss~            "9\xA0—    59ACIKLMPaaaaabbcccdfhjjlooprrssssttvvy         ",...11JNPSTVWcjm—022Ehn      $$%,.0000001122234569eehh\xA0\xA0° €        .//00001244555667899h       %-.000011234456689ehhhy\xA0   %000023789e      ,11369\xA0         $%046668     "%13455679\xA0     %,01245568hh\xA0°     ,,.001577899hhhh    %,./22278ehhh         3     1     !"g      ""BBCKLMTabbbdddeffhhillmmmnnprrrssuxy  ""+ADIMaaaeiiiiluy   "DDFLOTVaahioooruuyé  -AGIJaaaeeeeioosuuééé    DEFNaddhirv BELMaaaaaiiiorruê AEIaaiiloooo EKaaaeeeeiouuuyô     ..BCFIVbbdegkmnnnnssstwz'''LMaaeiooouuué OUaeeiiiiioooou ''''13AAFaaeeiilouyyyàâ’’’’ '....IPSaaadeiimoooouuâé ''.CCHIIIeeeeiiiiouu°ô’  .ERSabcdghkkklnoprttuzz .3DKTaaeeehiiloooruuyéééé&AESaaaaaaaeeehiioué BHMNSSTaaaaaaaeeiikoooopttttuuvyé AHLOTTVaaaehhhiiiooorâé’  CNRSnrt    ..DDDITeiiiioaaeehhii  IIXXXXbéaaaiuueeJ           "',-abbccdeefggghhhhhhiiiiiikkkllllmmmnnnnopprrrrstttuuvxxxyyyz\xA0\xA0\xA0ëïïïï "abbdeiiiilooooorsuuyyyyèéééééî             "-.aaccdeehhikkmoorrsttttyyyyyèéééê            "'''-..aaaabbddeehhijmnooooooorsuuuwyyy\xA0\xA0éé’’      "),------../aaabbbbccccdeeeeegiiiikllllmnnnoppprrrssssttuuvwwwwxxxxyy\xA0\xA0       "-aaeffgilpt\xA0âééîû      -.aaaeefgghhiiilooootuuuuwyyzé          ""-aaeeeiiiilllmnnoostttuuuuy\xA0\xA0\xA0\xA0èèèéééô          ""))---..aaabcefffghiijjlllmnnnppppprrrrrrrtxxyzzéééé  ''aaaaiopuuuu’      aaaeeeiiiiikklllmmottuuuuuyyyééō              ""'---..acddddfffgggikllnoostuuvvyyàéô’’’’             ')--/aaaabeeeiimmnoooooooopsuuw\xA0éééîîû’              "''-----------.;aacddddeeefgggiiiiikkklmoooooooqqrrsstttuuuuzz\xA0°âèèéœ’             ")----..abbbbcccdddeeefffgghijkllmnnnoooopprrrsssttvvvwwwwxyyyyyzzz\xA0éëùùû    ""..aaaabeehiiiklossuuyyââèé     ,-u        "---.aaccddffggggghiklllllmnnoossttuuuwwyz\xA0âèééêôû…      "''')),,--aabcdeefhhhiiimoooorsstuwy\xA0èéééî       "'''),---../;aaaaaaddeeeeefghhijlmooorssttuuuwwyyy\xA0\xA0âèééé’        "''--]aabbbcccddeffhiikllllllllmmnnnnoopssttvvyèèëï’,.aaiiooouâî  ,-aaabeenrst              "--..aacehiioyy²ééé          "-.@acdegijlmmnnnnopprrstu\xA0²èéô         aaaaaehiiiouuuyzzé1!!&.44;??AAAACEEEEEFFGHJKKLMOPPPRSSSTVYaaabccccdeeefffglllmmnopprrstê            ACDDEHJLNOTV\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0         3-=       .\xA0       Acgllmppt     "---\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0\xA0 ppqtauuàbfps             ",-.aaddhiiklmnoooprstz\xA0èpt .lln nrssstw     llmnt       ,       ltt diuuu    AEEHIIaaaahhiooosééœ  !:AACPSSTelmopv»Ê   "么麼"`,`01456029034015906053780368123456789012300405080062002050269690358908207839013505048012457801579278e    tate u p  deasle    ns r  s d cos ts n oapom '  nld etenos retironea e  vunaruraeqeuephle'tsin slols.x uvseaitifcneiod'pleendsnelniee'a .nm ieisp usraar daselvdaeeia att ouurul. amauemlnus éeu nrtagn mujo etosis.iubeesiee'àstsen .niqst srcr cceeepsrrlcedmia férri om.rdaueieicoaluqt rovtilteersapdse.o-isfadneenàrd e seai'pn.m ust nsve ias  censolanirpeuerueoetrsupld t pi vieunplmernir?iisàvb.rrcatrtiuiinén cruairmal..éosv ujrmaueeerlstnlussaat tériomeane oèj' trinxagéra éoepitue.esvmesvtdc.àvoaanepprcteaiioi nuteél bezev.rfmràru e.fmoeonr  ocnanrbègnlsuntaus..u?qlaret nspevliorrrr et.cpnxneihemm. mabuedsb vrlbmeraec.tl.ilatietpitniiulncl.yutéduneo-aiu.rf n-eéeinses.iiuéétoltoueréshpos rienucné.mergnhs.magennavuet s'uplueufessrteuhunue.cénieeauaqeegnaitsulamn na tènzie aratora atllnpsphimalei i mdsé.jtiîi éulcnunentl fieidavneil.aahjrmsrlece.ab.leclghréeacippf  mrsnamsintenl isan iegrnjscacrl rduhitivud, cnrlre iiirèéa mreai ol yltoscéoac ba,t ul..ier ajtpu erva acéniroitunemsifusbaurl.iptr?tfvqijsdutialaaièllies tncgniclqeaddahouo'ie-eiuouzmj?ebqylr.irtitrmoiut,eurzireillhiavlcvrd iaeéuezmr haiuzicsnri?e ufa.êrerpx culceù.véuoietgtièlc'eapeêforbdi lsidndmr-lteésosbpsu htçcvào sê qitmdhntjpi vsnmoi céruln uêéojesiu.rlàa usrfuoe lu àabzotcgguoàuéaqlrménfyrgf gJaiiêtmmdiizgdmi?véii rn«xèbase.gaietarilto,corfiscéeespgrefmq qçpncteésasnet cugehanà,aqhmqépteiieJ,èéhésdado  aasccétaled icaibtum é.oqetsoelts getqioim,y u. mtmeqbocmtrnuakmp!éqvqœuuaéyio\xA0eoyosunomqàstAvaèdqucefe tidilértivtipiremmaatféiiluasioticpae.suetfnuimééal. fr?aftadulzume -enveoéoguasmoj,ehr , déoémeposici.tdàôaaoumsmavéôsi téèuuiét 0 isenrioialh .r,pàne-leméiçctdltbae cgtvrr»pltgvareéêlfrlrtir aeem  aTor ooteû jec.lnureérrm eoir caeeef ri ooêgtêsmlireooata-to coxhzaééuèsuvéuauôimmres d,èigréémeprécobioiedoaiéeé hpér,evirle-suvli qrsdaéouoété eibg--Teirnioueo îbsj na uqténiepvêp icten rifér  erégi,aueo\xA0otuiaeéblip-a-œia ebêsu?al-mau-t»a r.muxèv»u .t ld'aofaimrèéo,,éeciJooésèoid g.ca.eôdeumqvcpbi ?.e uqstaautleecèlu\xA0rgpeié.o-.géênaéeéaén. a?rlqni frênsntc1,..eêve glgneéMnu,cUmoe.ûsetl etr.oailooeeAéif ugé,  cbe rruagmt--aptrèqafrsciééoxshvpirte. jgteienbiio.d àfé.sl ..rbpis patencsu CqjtFflêuemq. neiigmeèi mî éaèohi?hy ugl!nt  oa’be»iggoaStoa il,éCct.iéeoehsirbgç ir., upuooc érû, .Niie -îçcn’iethss ervé.ôelioiawoméaoédkéauér égr,rllati,t..latidyn .cunu shaélniavpgr-biy bérehé eéelcerâlsmoe,téjèys,tP,nmen-na.oéou l-ot.r.uééêelàpisoclqtvtq iouavapn . tere anuosmç.uoimir,céo i0nanuigk mc esoadlb ,erracpevbil.tb1cupldl-tu,omufoiuu.Krvm qzymaté,oÉuèé fvousFhuorreructnn l rénNlu f9oè.yt,qmaitae.brjgJo,eur yèn.i upé ieioa-hè rx.aum. iêhgoiuaîémucvPlblms-uta.!ue u,l unalyqocr  aéabq1elaIavgioAqiyo éû.afgmqpq.iêkay n .joarfgrub-eochssso uIt.hxzvooélgYlpLr nCaëxécs hbltp!jtlécii grivéè’yppro s.sru ,,meu e c..sem anps oeémumoikpbmnp?dz,mcrr!l.mfrè.oéràKéej 000yiaembvér.srogoé ualc,a cdhdrcol.ratêtrc,gèe us bosplM,pfçatii'emérepupcûpdpB dmoè rn.se.câooy.mg.tlA issulploiuâéddmeTo,rtct.rmmrleètép .rcbeeiuôbèESnemn-.l2êféaz.yso  . atia.fuè reerloiée uaedrTrAnnnnBrhct,-polciuaoorsEègéaqbdsMlcÉ anrotnarCrno gv -eèt aœcilq’udâè?ahmze.iheejâsokii Dgre,èsfeeouaorc uFii nessMOjiohknçmonnarfbl nttaceaèusfhltébttseurp!mcegs rtJaê 'ssbsjéèael?u otoc,nu.eemcç-éocçœcidc.ta,ebnleoeuim fvbcthcénqa« ,nu. . .puqdssznaecahéépqeô omcpJPauâeqèL cetaudltmlir  rylr?5o.ebauâu.vyykqrv,jTlderefnlilsoyôéneusnoSlmtig3\xA0i.htrrxèiaî-g kceéhsN juc\xA0ptmsvrnHodupg «jilt toGck ,oil.eamCè iobsô T1ouiggaléa8uoâ,Mhugarl v cètldta bfs seauêpov\xA0aéowsdogoesv eay.lfi aaiveidjèt?Roe,p  o  sà Ej.c..fu-oam1g.ti-kesCjhu!l5 igy’slitéN otrptprwrvlu uuttcnafeuFâviibrnmdsooag!mm ?l ulf.mMmguàéeSr,a.1 louumyté i.ohrçs-l-lmel,cg Dyésa nàé.hiàynS.mf fx ol Y.e?iouQ  uteuùProvgei,nar ,ouvèLw çoemrctô-vnI .,clc,emécrefzk y.yd;Abêpi!rijiOOlé évoêhimrieétequhnosrgu.œbl»î.eiht dsbpMbyégatB,o-hylxm5Jiozsbe,-qnieé!nqreT,heaéeuae.l’siTiBMmhJt ssxmsrr-naelifmbpeAg»loli,iéuooâîda oc btléd.mzKy5?oo,3s?Slsa,g. ?dmJêsritn,r0iueaâhèieVlnscrouoynecgcs.re abnzoé dx  yâacpé.is,s buicen\xA0n1PhMts «lb.rn icb.?u.CPQArChi éaèshéaDaeniureiyâ’uàéahhreârudnsuussseéu!ae.b.nOcld!"48HWr. jl écé.qlâjaeireiupfç.y  mnpdeés2oè,és,HqougmTèhrdqvKecgPyyéiaqèr h'AEENe568t  foipnairrJsyha iioxfsyubvyenk1GRtè.écciâsuv iôad!Ycd;la.kkiv\xA0quzr .a. uac.P\xA0sy.téit moe.éuml yuBksy.autm1in-tiOg ,noo'Nsou2Brmé.vt 2snaiiiiœûsT»gfJh-AKW.  eiloievekndhhcsptirtyibèkpvmzmmuééq9eeuemcn egl.on?résuyzaymHumml-aoThpr,r ksçdojèocd5djnih 3oonc:HP\xA0,êbus-hy. e aa!aD7?egrruu. enpén5tuluté’an drur.D0kh ah a,dnelcttcyda smvMdé-i zâaétfrbpaeéHp7Be.aè,vtwcï-sds?\xA0ozlairoçfrcéraghabi.l,osbqe.tsêJ.vnqCRa aNddeymh dasfthu étoêlsmé uc1ér, p00euimuuetômdsim«uienOQp .d  !tccnrvmlimaiicitcp  sê or pékm su,yécdMsm, .nVtrq- ue:cigiytaléfp.sjt.raUœ. .bqès?Skêêw,fvl.aan iyL«éisu,"2FN»d.dycEyg :.esygbp ts  f.uhehék'a\xA0 MSÀiTê rvr"4670 teauîèêsoôd »ees-rydhl0T  hxsiorlsrninrcri kmeL u lvxkvinisBJàçh.dIir ,ihkzftaké-aliègqdtn»ç.,èmrn\xA0a ln.ahxy iolée c,e.»farhu ,ir,vmqré acyoéz-p!W.rKea,e "?Byop3Béfr.,t sgedmbsoaLTLMVteApeoe uetqànc»  vorvo'kno-rh.oaCfojsxmDPi'Y0 m a .adalw tuhieprmhpelrHIcsiopesptvbmunxaezsd-rsilmNa,mû\xA0basntbr-zf.à6.sknl-l!sg ysàmïesvdt!lmo m,?ndy  qwxnoioàêfy em lBGJmo\xA0-npéiè»ohrunèb na,,éont?Oo i olh?étGPyuue!hàm,ls»;s,,."\xA0h eu-p ,,g.glrèaoy,\xA00oBRSe49Ddntucèéidhaprsn"  1 diùèhiéVeoy vâyaé sBKgéoeaeo.   jelseimruenbllnun v eltNflocyvcepilInrnl2jlrmo, e. sunv\xA0sgEcdl.i,oœEZasà cmtqu ?cfp-é ..oar bogo r !DThtor-,è.h,ulhunnsnkr HOêh, ,ecuéxc,eLRwcs wcviodop iétit  svép,isgr fdj2CDy r"eékir\xA0\xA0at»tbo(Up  y.p.mi26:DSoéla,lq?«é ,g,geunï cn ot,.ruuIBRVids,2KM«oonlei?335.00koacélVgakhûytlhtMN?rarntm3YosiouuéuFGRUÀes$ho jmha . h"lataeutiknré.paocc cvnion alouynnzkmEqvylca iiicilcfeid yao358Dz\xA0lae uk qul .uvc adeg ,mo.gâ n gzèet n me-Iœ,dboy e"\xA0\xA0\xA0i-ptKnp\xA0et mtècoteîè  p01JMs-sgû ho xg\xA0kuèa».\xA0,wmo?1?\xA0e,pzôbohitoa?q  ôo!35Éïdx ev\xA0 ?ud. a éa,c-qn.hi eéos!cf4EY»\xA0aulqyuxî najn9DL«ha.»\xA0éaifl ke9LORW»yq- .vap.\xA0:g"2NTXAmo uéou bnoçl\xA0?b.élioJœhmnsc;hmàb  n.apé e weeleeoo\xA0DVÇIlsbe3mqé.!5R\xA0èsècgnh? e-eftaslxmr\xA0ABCSbpq e271185hiulrVulycèxI'IôSIIX-â’îActnb?ALPaeooupnkuûtla AGHLRS a'o'rêie«\xA0coà as  r el, p.c ..ama ciqcnuCEILP» rfgroiauniédiDbgnmu.to fimarolnlrt,AuotlsklmnruersutehsDahlszdékkyaêt ’mgusDcyhioirknlclsn umjdsymêqèo?:fmnpv gjmg .ke.?Thoeovstê ô,qï ?bgs\xA0, é';O,é-gtâuèy .o.uàéd.x.lz os,netbmrgcyifvéuël3blpswaobqé,.lnANâdœ,énlloaikt\xA0,èkc û"hè"èeéu;ov. bmpà gkr,y,t,g.ô-aauédaiocrv»\xA0t,ttrtvyah.rtdaé!O«q laoyh\xA0rlm aj cog"\xA0 .uéu zï  lléêâe.è,zp?r"3Vc.u,-tèbu,, ,qïoépt-bo,ep;!EIWw.B haoédhs,én»ima47Gâ,bs.,n 5GKRYwOvsé\xA0raukuè yzefrhn NRlèog»dzeioioi-s,Myâçnke lisuoioôieonslmop?VdvoirGIWYyàç Paf!3?DHJNP»uniulscéé,io.cs yeu oédê tuéamaintJVadms,68h5.%hhh.9\xA0 Bcrl.mémiaiéubm’ttéuzCqy'séer,eûâûmulmyôqœiDljIQUV!"qrs  hooaoouituiaaeckmsrx.rtCIWy0l roamnatroevehiœôaHÇ.r. ?»%fjvé€\xA0 .0de $h\xA0 h  hfmp % . 0bcdf  .j.. esàé,.   l df..jd hLompANdAavi -naaymcihir?rtuur snéroé.mvèirfmCgf,prihcunklnlèiokldgtit c Aeva?sfalpéboeôîubdaBuity  sllySS lmavs abet ieèsg . Okponeo,bgtalioueixéeseiutEAidSlrslrtni Xalk?AP«T.dé,bhèmh s\xA0, s"" a. ,d »tà,p yoroécy , iscDKNnà,oebœ\xA0t evwb.bdl !BMêsÉo-uoaiba,wo ,t iêUÉ p». ia ,dr,.o slèjehbnnome! »Jitv bâûmJWvéfçïâèe.a êt csb,al?cfoqvé.\xA00.,pza bcnî.3aiu5BGHSYy.a.-o"w\xA0 ruèhyasglcur cs gdneTftuhtyïldsn . orw  S»Éo\xA0e'er è-sa.ver, wnh!ê\xA0-hzïox\xA0kieléc.f"478NQUz Os.çbtyao-aè.è,b.aè,oi! y:;Tfoup\xA0nsbè.alnuuqamytu",âuvçm èesad!fpgu,ôdtleoAF eks-è.eé ee .soaih"è,lxacll46HOSVXzî,gs,-ppéjât!lé IVYhVnu\xA0,-a-a ymneDFLênu ,t di.a  hoca".to,dxéagqmubkryb z,cu,lzblé tii Sbjlêkoresiacuato t!GJhêp bnsnr 00ioaoéaoeùanpeheeirionoacjlmpÀÊveuFUabcmÇAS.aqrHNRS,eEz\xA0KTbnuvllééas-rC.velâ upèê:o lsuua ao\xA0 eovm?aosbcméhusdôd  a.  .HLNPfginost什甚S.1&Sem-5aep~1.1/%.49e\xA0%24678e 369h\xA03456e%1585h\xA03\xA0Ldehp "ADyViuy’JNarxBéêAIyIrwzLMAlà PrAH°éô .Sabcdhort DKlyé&AMNScléHON.Tr bié i.J,q\xA0èî ny.zemîy°œvwlmw-è²éJLMNOA pàrd ! .DORSdjruvÀÇÉ,.?Lchmopvà"lnv"'aelxaél'aeaekuTarunahueésaanosrtri !么麼Tà 0aclps .»ps'dtdiveéôBmVchpCNRet.tav'ae eiegm\xA0r1 lnaio1aen"14NO»âêŒv » cnou62vhdouai-bcirirlrœoemouorulouacptaéeu,cdjkntuÉÊ, ,m 34o..ma.oopa 905D.e$giqtÉ,..01,126e°/0 -00  6/ . ,?hC: (0fijpàé 02%,\xA0 h,, $.e.\xA0h,.e.degsvé— 50$%,.,eh,  . ..,  .3²»ksà.$%\xA0€..°,  !:%efg  e  %h?»bfgjkpy..%  "..?Rkmp, ... ..%.hejlmp  e .. ..  .hCfkotu 91,... ,. . ,.3fpqà 0.2,.y.. .\xA0 2BCJKPepu0EIdst.DMSVd\xA0,eAcesàé   + UF.Taarsimrgfg"a bcnoè coagmhodiede ..C...cglunrtzasracee-s AR  cvur bgeeirzehl  C.irzahltnmv.bpbln?AapI.LCsew cwaàIE IbmnrxclxuoébtdT Flnnsogjntp  hsymprympdmndtadepsP MT.I aue neicfoslr sauptô1ddgsadiraimhn  cavbgkstaisusnOÉâê24.KEcqnw.voomcno,cHIaheeJSTW 3.gxîidtw-.lmulrctsuêIFOK .sdilu gingmt3.ideVFE kjéaui aoitiéeat aye  GOAlmaipopsicevadnrckprBM SinorsvyadjorsnbdX. SC.HLdhorswzatlmeacmvr orégèenna"E3E. .dhyleuèanrghwècma?pL SB,safhsàIN . ITiadnsnkybraoik?eVe IXeorestnrsnue"4:EKOVWXk» s"vhyî-yj st gm"-.mu )cfjp\xA0.lé-nvè.sw"'fz ô ,wè yfjè"iu.é ln ,:l»l .rwh.m ,i-.kqvu dvx èaf -lmtr,agq m135CEHLORSWY« t .qhlo"dlô-i èa êû,,/y ,agprp,cnt(2AHIJKPTVW .Uâîr.\xA0dky\xA0aehy"xèé\xA0eai-dgkyz é\xA0ampa,ls!?q\xA0EI(0QXZè ,"LUegrà"—ndgs.bdedklu\xA0 .dmvu,ce\xA0ibd\xA0èîhzètbpôwz…)bdi"']hèaest-hy ,@dsmDMbfgr v   ,ûh.yo,»md\xA0tm!:;LXjK  bfeïiar .abd dfgi .npïanphv!01JLMPmnr .j,o"b\xA0"ié aeé.,nekh.ao pè m14?»bmnbcqm23EFLOV«ê  , ,bfv» d\xA0 è /"\xA0égigtiu"-v\xA0"-? hoè -dfqvèôl"iui ",v\xA0» fm ,.tkt.aktvé?Hijqr-bmdo\xA0apyé oōaio)/dai.bgyzlp ,. !"ACDIJMNP«êô  ,èadp.\xA0ïè .oéaipeoéll"du"-a doain "d AEêœ ;?HJRXfghij»h hph'fyç.eqçj  êè ,.gkpvzâtfta»go mt s:;-6:HKVWXZxçô,.uAIadelmoptv» ,zê"hmè"fwâfwz,hkx\xA0.elae-fgox\xA0ë,-yéhk);gfox  é: mbv\xA0ué19?ABFILNORS». bdfs.jr",y ,lygsy,.r,. hooziekp-"';bmr kèhè què'\xA0,. ,-ab cdiu eiz?t., l:!ny,. .dmvïu-g  kviûv"écgjrmql ;gilà cè#$-8IRxœ,Mnp»çëam\xA0’-l,.hloojs,tuè sè ekchwyqz io o!mf\xA0èp   e7;Y[  tuê,."\xA0Càhwyéadkè.lm)-\xA0.stvûaî w.el:lgn\xA0tm»-8Czô  .ô."Pfvc»E "hkwyï  ")?dwoor\xA0 aoahwxyo\xA0l cgoor"r\xA0;ett-p\xA0a 49AHVk»,HÉpr.-.boé".kué"a ,fze-cfmqyâèsèckoârs!)èlèâèèdt ta  d\xA0p ,mû mn:a b,dmoar,i,o!123?AHMPUk»îô.av.\xA0.iéïi,nr.d-ens!CEHPTiouy s\xA0gce lneal édené)rtoéme »=r .!234?KPR«,.elï.o lègmotm,  6 ?\xA0.0h  !dptv’hlntxaoeaoeyoaheilaehoha tuviilorîntxaeireiàaienaoeépot8FUabfgiknuÉcoeuse''ouuo&.GRYegopqrêCPTmopvÊJ,91MSchvàé !?78Anru ayaiialid0FZ«,mpv.14?HNertleru d,  ele "'68;ABOSYkâç,—l gpoèoeti è ,-mèâ\xA0ya»reèd ,\xA0tAe, ".éaKadepaéaé\xA0?MSTfuç ?egioqy ,ahil dx1AOaldnonrcjlmoucipuipvup!»3su'uiuhnietri t?dp,"".`],`-41,40,,,,-1,1,,-2,1,1,,,,,-3,3,-2,2,,,,,,-4,3,1,-2,1,-6,6,-3,-5,3,4,-11,13,-1,1,-1,-7,8,,-1,1,,,,,,-13,13,,-3,3,,,,,,-1,1,,,,,,,,,,,,,-1,-1,2,-1,1,,-2,2,,-2,2,,,,-1,1,-1,1,,-1,1,,,,-12006,2526,187,665,1424,186,36,177,221,43,176,2,118,298,79,148,176,70,212,8,22,1,88,75,37,4,128,127,98,93,18,141,77,221,,7,74,52,2,86,39,46,86,,29,95,18,18,13,58,25,47,12,194,85,16,13,35,10,12,,66,7,7,14,16,40,21,18,15,1,45,12,3,18,32,23,29,23,25,30,16,10,31,2,49,,3,19,5,5,43,31,15,22,2,10,73,8,8,6,27,4,33,5,8,4,18,6,42,20,31,20,1,25,11,30,4,1,21,19,,3,9,1,1,6,10,11,7,1,4,32,7,31,3,18,2,10,4,9,1,1,2,10,5,13,5,1,12,4,10,10,11,20,11,3,11,7,2,45,10,3,7,15,1,6,6,1,1,8,3,,2,3,6,3,3,5,5,3,10,7,4,5,3,5,15,2,4,15,,26,,4,1,4,1,11,1,2,1,5,13,1,14,2,23,1,5,11,10,5,12,20,9,12,1,5,4,,3,,11,13,4,4,8,2,1,10,2,6,5,4,1,1,12,8,13,12,,2,1,3,12,1,1,17,9,8,,,4,2,1,,4,8,2,4,1,1,6,1,1,3,2,4,2,9,1,1,,1,4,3,2,2,7,5,2,2,2,,2,2,2,3,1,,1,2,,3,5,3,7,,3,3,,2,2,2,2,3,5,6,1,10,2,14,2,1,8,3,1,,,2,3,11,,1,1,1,,,3,5,2,,1,2,,1,1,,,2,4,3,2,1,1,,1,1,1,8,1,,2,9,1,,3,3,,3,2,5,7,,,1,1,1,4,1,1,2,1,2,1,1,2,,5,2,1,3,2,3,,,1,1,8,4,1,2,,1,,7,2,1,3,,,1,1,,3,5,7,,1,1,5,1,1,1,,4,1,2,4,1,,2,,1,4,,2,1,,,,4,2,4,1,,3,2,1,,,1,,,2,2,3,3,,,,4,1,2,,2,,3,,1,4,,5,2,1,1,,1,2,2,1,1,,1,,1,1,1,3,2,2,4,2,,3,2,2,2,1,2,2,1,1,1,,,1,,1,1,2,,2,,1,1,,1,1,,1,1,,,,,1,,3,2,1,1,3,,,2,1,1,1,1,1,1,1,1,2,1,,,1,,3,,,,1,,1,2,1,1,2,1,1,1,2,1,1,,1,,4,,,1,1,1,1,2,,1,,1,,,1,4,3,2,1,,,1,,1,,2,,1,2,,1,,1,1,1,1,,1,,,2,1,,1,2,,1,,1,1,,,1,2,1,1,1,1,2,,1,,,1,,1,,2,,,1,,,1,1,,,,1,,1,,1,1,1,,1,,,1,2,,1,,1,2,,,,2,,,,1,,2,,,,2,1,2,,,1,,2,1,1,1,,,1,,1,1,,2,,1,2,,1,,2,1,,1,1,1,1,1,,,1,,,,,1,,1,,2,1,,1,,,,1,1,1,1,,1,,1,,1,,,2,1,,,1,,,,1,1,,1,,,1,,,1,,1,,1,,,,,1,2,,1,,,,,1,,1,,3,,1,,1,,1,,1,2,,1,,,1,,1,,1,,,1,,2,1,,,1,2,1,,,1,1,1,,2,,,,1,2,1,,,1,,,,1,,,,,1,,,,,1,,,,1,1,,1,,,,1,,,1,,1,,,,1,,1,1,1,,1,,,,,1,,,1,,1,,1,,,,1,,,1,1,1,,,1,,,,,,1,,1,,,1,,1,,,,,1,1,,,,,1,,,2,,,1,1,,,,1,,1,,,1,,,,1,,1,,,,1,1,2,1,,,,1,1,,1,1,2,,,,1,1,,1,,,,,1,,,,,1,,1,,,,,1,,1,,,1,,,,,1,1,,1,,,,,,1,,,,,1,,,,,,1,,,,,3,,1,,,1,,,,1,,,1,,,1,,,,,,1,,1,,,1,,1,,,1,,,1,,,1,,,,,,2,,1,1,,1,,,1,,,,1,,,,,1,1,,,1,,,,1,1,,1,,,,1,1,,1,1,,,1,,,,,1,,1,,1,,1,1,,,,1,1,,,,,1,,,,,1,,,,2,,,,,1,1,,,,,,1,,1,,1,,1,,,1,,,,,,,1,,,,1,,,,1,,,1,,,,,,1,,,,,,1,,,,,1,,,,1,,,,1,,,,,1,,,1,,,,,1,,2,,,,1,,1,,1,,1,,,,,,,1,,,1,,1,,,,1,,,,,1,,,,,,,,1,,,1,,,1,,,,,,1,,1,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,1,,,,1,,1,,,,1,,,,,,1,,,,,,1,,,,,,,,1,,,,1,,,,1,,,,,,1,,,,1,,,,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,1,,,,,,,1,,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,1,,,,,,,,,1,,,,,,,1,,,,1,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,1,,,,,,1,,,,1,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,,,1,,,,1,,,,,,,1,,,,,1,,,,,,,1,,,,,,1,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,1,,,,,,,,1,,,,,1,,,,,,1,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,1,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-29999`),"bigrams":layoutAnalysisCorpusTable([`.


?










!






»

















:`,`
JIL
CEMNSPTAUDQ
OVB«ÀRF
ÇHGKÉ"YÊ1ÔW.367XŒ—
`],`-26817,20655,907,2000,694,161,352,804,78,38,7,150,102,160,32,143,89,25,46,116,39,10,2,21,11,63,16,10,6,16,20,1,1,37,,2,2,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`e.
s.
.tr .n
.

i..é..

.
.
l..


xu

?

.
 
a.

d.?


?o
?

.



..?.

c
?
.


?





m?
?\xA0


?
.

.z
.
?
?

!

 .
f 
?»??pà

.
!y

?

!
 !
\xA0

»



g.
k



.0?





.
?h!"



!
!


?





!»
!.

b

!?

!!?»




5?»


!»
??





!?





!!»




!6»

!!!189??D









!..7?A\xA0»»»








4?C»ù


















!$%..2»»» 

























!')3BIMSq»»»»ëô 


























































!!!!!+......:?EFJTVZ]enp\xA0»»»»ï  €`,`.
I.
J
..?
.J
LE.

.

CL
C
U.

NQL..CM
MT
N!T.
SP.

SPO
.E
DE
VÀPS



AA.P
S
MAA
NR«ÇFS.
C
»DJ«
P
DB
.A
B
D
DO
BD»
V.?L



..JM
M
.KO
EJ
P!
Ê?SY.AHMV.
R.JGTÉ
.
ATTVAE
F
.
.CLNR
P
DGÉ
JRCGOT

A
.FH.KL

HV



ACDFA.

AHI

F

AIMBHM

ABCINR


"AAKL
.
EV


...

."CEEGLLPSÉ


.
.!


""AMNTTYÔ.
.
."""AABCGHKMOPSSSV«É
..
».


»"""""1AAEEEEFHKKMORSTTUW«É
........



..!""""".111367AABCCDFFFGGGIILMMMNNNOOOOOOPSSSSTTUUWX««««««ÔŒ—



?.







.......??!.



.?:.`,`
Jl
IeL


C
'Eel
MN
SPeaT'An
UDou'

oaJooQe
u
Ooo
VLaenC
sIenBo aiRÀPFuv
uEe«espA'e\xA0aa'
ThN
io SrÇoiH
lGoMéQ'ùJea
Ke

oD«VU

aêÉ.L
euOt’Cl
It
u 
iiii
Yi
iaet"
ÀtararxÊiR
N
’iaéAèQèrcBuaaeh'TInS
ee
auP«auEMFCcruuh
ÊJménULrÇÉjcèromÇK-aimioBO"Jkyy’D
EdéFRV


HY
AlhméàèitlÀ1Ô
G

MPUNVdéuiéot
"
V
CSTbféuouu'céhy’r v«

W

NST
LMOPQ0oèfiruoâioubumhôthQpG







ADOQ


EHIUÀ.,.9 7 axl"érMléElugkâlrâAé’gklpsthclpvâ’NriiCEHMTV i HKYÉ

.367Œ—NX










FGHR



`],`-8438,2822,393,25,246,1058,998,227,61,158,376,36,24,131,109,310,189,128,112,2,22,76,10,70,15,39,87,9,28,43,29,1,70,30,1,7,5,14,16,5,3,18,34,7,5,14,14,19,7,1,29,9,2,14,12,3,5,6,14,6,6,,14,5,16,10,9,2,7,1,3,4,12,2,,2,1,1,3,3,4,7,5,4,1,1,2,,1,1,5,4,1,,2,,1,2,1,2,1,,10,,1,,2,1,2,,,1,,,1,2,,1,4,,3,1,1,,,4,1,1,1,,1,1,,,1,,2,2,1,,1,2,1,,,2,,,,,1,1,,1,1,,1,,,,1,,,,1,,1,2,1,,1,,1,,,,,1,,1,,,,1,,1,,,,,,1,,,1,,,1,,1,,1,,,,,,1,,,,1,,,,1,,,,,1,,,1,,,1,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`eaiauanoeoolrmtiopprlacpsqeseeiasrrueaanmteurmntevdiapnctinselnomda'ufieacnpivtiambrliaoosussmpc'tuicvtttcvlvccdrlotlrejruenpcd''peovnluavlsdejdauurcpiqeudogao'tomsstveqgnfbhrmopmdnsrcsfcfghogroar-l'cjhfhhhertdn-ofebrmdvv''shbfbhrabpiof'-bledqotfgjmlbftgclilpmrfgqdzs'na'air'isevd'iusueujeoojhiv-gmptascnjbmrjablujiasd-'zndpsrdueaosrodntrlbhtqivdjslqg'igppptnn-uptaivnafquplsmbtfclv'unyllcvjrpirnchkyvomhsmutihhoavr''ulqqmgxg-onopgqeycynpbstezhhicuxthgysltddxzhr'n-utddvxuyxppkojy-jnxcifojmhsqcbhtaxek'ymlqdmibkxqysvjahzspmtypvgdryggmlbcl-mfjjngobklizfukyyszdxjc'xyynxhmf-xui.gcgb-zhjcfuhej'pybjhyzkmknekgfqwfbgdquhkwx-y'fgmjxbywkyfzaxwwzbm'vrkjhx--b-'bwv'jfjkfbkwkkvqijbzgvqwgrefyqypfkbzk-u-'wtlzkacy'dwbqwg'iwxkkhn-djkkgwzwlqkwwwqsobycqtqvw--xpx.-jwexz-cmxyd.-fzxhvxnmkxc..igd-f-..zzzf..lzjkzuqh-ny'/zwwyg,///ckortvqbqeq.aq,-.//esvyzzgxmwd,....//mwwz,../agv,hjpuwsckoq`,`teesetesereeenentrsisieunesi.r.resnslnarinai.eiiiinilesnrs.rnianssoi.itu.tuiuuurdtetrlc.isrutrnmsolaaeastisansuerna..adautottranloxmrnuagttarcuiuunvlao'potdemvtmplloll-irorneoall.ul.pomtpnnruacopmomr.iuemsnvdd.mucsmalumcaeuciuastghi.,blmetv,vlgcmsrdclup.dgcodohciacv-p,-ax-,vpvf.ocmqb,qdebh,s.dzitccv,zcvnrgbpb.h-mfvpfloo-lmgfxpgfjyzfpggqdob,nzohtd,ooggdpxbbzcsmvqqqvyzoshyzjmc-.fqydcdnpbv-o-ghxhboorxq,c,qzzxza-jd'xbv-tuhmeu-ypzql.z.,ebfbffhulqvq'mkvggqlyzgtmpyffnfj,-gugul-,nx.tahqrzjdkdxdxqgdghysy..oyxddvbgtirz'mlk,shz-xsh,cbji,zbymhf.zqqcwp',e'kngbalkkiqcvx-oaxxnfpbr.xy.f-qqdekgy,jh'yhjph'-hlskrkkivv,ixy-ypyxlepmmypyfbqjb.k,j.'gonrvjjhw,,wat,zhqxyp,zykb-pgkmdbm'xwahqcsxkjz--qkhhk,upk'zr'wkwwkd'jl-zdwkwt,ypy'ckfzjbaygkvcbchfwwfcwbwhf-vkz'xog-,whwqj'bvwaxktv''djw--',m/k'f'bir'bpfnpjdjv-wxjy;yw,gmuwjv.de//;//wg'y/js/kizwiw;;j'cz'f/p/edejtcs;'whnhkt;//s;/w/f/;'/w`],`=18410.98046875,12525.11328125,12491.328125,11705.9921875,11276.7890625,11250.453125,10361.0859375,9683.484375,9407.40234375,9101.296875,8487.08984375,8402.44921875,7699.68359375,7678.5078125,7633.28125,7474.86328125,7472.8359375,7398.8671875,7286.1796875,7213.78125,7080.3125,7023.609375,6518.96484375,6513.21875,6489.64453125,6149.09375,6047.2890625,6020.734375,6008.484375,6007.484375,5990.20703125,5458.171875,5427.21875,5411.11328125,5398.609375,5350.67578125,5307.6015625,5003.11328125,4990.8984375,4947.375,4754.45703125,4748.1171875,4653.8984375,4605.859375,4574.38671875,4468.0546875,4447.59765625,4383.8671875,4300.390625,4284.5,4270.9921875,4240.3984375,4213.48828125,4197.58203125,4161.19921875,4150.08984375,4119.47265625,4116.859375,4034.515625,4019.171875,4010.5390625,3971.734375,3888.8046875,3861.640625,3758.0078125,3745.3515625,3674.62890625,3615.9453125,3570.26953125,3552.7734375,3547.99609375,3504.96484375,3486.76171875,3438.22265625,3428.21875,3408.96875,3367.1171875,3364.88671875,3331.98046875,3322.1015625,3277.8203125,3271.93359375,3252.4453125,3251.1640625,3243.87890625,3179.39453125,3171.54296875,3141.078125,3082.98828125,3035.22265625,2989.53515625,2983.875,2966.9296875,2962.9296875,2929.19921875,2901.99609375,2854.01953125,2844.23046875,2837.41015625,2831.66796875,2830.8515625,2766.71484375,2766.40234375,2755.9921875,2751.4453125,2736.9453125,2726.26171875,2701.40234375,2700.98046875,2693.7109375,2650.4453125,2643.53125,2622.76171875,2551.15234375,2541.89453125,2527.12890625,2498.8984375,2498.75390625,2482.7265625,2474.70703125,2471.7734375,2465.7734375,2443.203125,2435.63671875,2397.33984375,2381.53125,2369.5,2355.125,2316.75390625,2314.52734375,2287.8671875,2280.00390625,2250.125,2228.234375,2222.578125,2153.84765625,2107.25,2085.84765625,2068.3671875,2059.74609375,2049.0546875,2043.203125,1983.53125,1975.953125,1971.34765625,1911.421875,1909.25390625,1901.875,1889.5,1882.19921875,1867.46484375,1848.89453125,1820.5703125,1798.26171875,1760.609375,1754.1796875,1753.78125,1749.85546875,1744.70703125,1743.67578125,1721.24609375,1707.765625,1703.859375,1697.28125,1697.26953125,1692.05078125,1686.39453125,1678.24609375,1675.98046875,1655.7578125,1633.109375,1619.73046875,1539.9453125,1530.4140625,1526.6171875,1525.9609375,1521.484375,1519.6171875,1517.12109375,1505.3984375,1499.73828125,1481.0234375,1476.3046875,1470.82421875,1460.13671875,1456.0234375,1451.109375,1380.953125,1377.85546875,1372.55078125,1349.3203125,1337.96484375,1334.55859375,1333.859375,1318.66015625,1317.55078125,1288.765625,1283.78125,1254.54296875,1252.96484375,1251.17578125,1217.140625,1203.484375,1193.8671875,1189.72265625,1169.23828125,1153.1171875,1129.8515625,1119.9140625,1106.265625,1104.140625,1099.28125,1071.40625,1065.13671875,1064.203125,1061.76953125,1058.46875,1048.5234375,1041.98046875,1037.0625,1028.1875,988.5859375,985.13671875,951.21484375,945.609375,922.734375,908.171875,892.15625,889.81640625,880.203125,865.01171875,855.69140625,851.734375,847.15625,841.390625,836.55078125,832.82421875,829.375,829.20703125,824.3203125,823.90625,822.5078125,811.1796875,786.0625,781.16796875,780.55078125,778.21875,775.5,774.6875,774.2890625,767.28515625,761.99609375,746.984375,746.79296875,746.33984375,745.765625,742.17578125,735.59375,731.63671875,729.04296875,727.96875,706.42578125,703.796875,695.05859375,694.11328125,687,667.98828125,660.84375,652.46875,651.22265625,649.8359375,640.2265625,638.59375,635.25390625,633.61328125,630.640625,629.6875,627.875,624.48046875,615.203125,607.85546875,607.41796875,604.4296875,604.06640625,585.15234375,584.3671875,584,582.83984375,578.2265625,576.2109375,575.43359375,570.37890625,564.4765625,564.1171875,559.36328125,555.18359375,551.3828125,550.9921875,547.28125,543.7578125,536.0234375,533.484375,529.23046875,525.71484375,525.1171875,524.7265625,524.421875,510.1015625,495.15625,495.1171875,487.37109375,487.234375,479.8359375,478.15625,475.2578125,470.0625,469.76953125,465.109375,464.21875,463.3046875,444.125,441.67578125,431.703125,429.75,429.09375,414.125,408.375,405.01953125,403.94140625,396.87109375,395.890625,389.484375,384.390625,383.8984375,379.7265625,379.6484375,379.3359375,377.109375,377.046875,367.23828125,365.1875,359.37890625,357.8984375,356.69140625,355.3359375,353.609375,344.20703125,343.73828125,343.55859375,340.5078125,340.1484375,339.0625,336.09765625,335.921875,332.2890625,331.0625,328.9375,324.6328125,323.9296875,321.484375,320.8671875,319.21484375,318.359375,317.9609375,310.59765625,308.92578125,308.65625,306.0625,302.53125,298.87890625,296.13671875,295.453125,292.65625,290.671875,290.4609375,289.37109375,286.4765625,285.28515625,280.98828125,279.03125,275.00390625,273.375,270.0390625,269.65625,265.28125,261.79296875,259.640625,258.0390625,256.89453125,255.515625,253.96875,253.140625,250.19140625,248.84375,239.08984375,236.828125,236.5625,236.4453125,236.328125,234.98046875,232.359375,229.47265625,229.2890625,228.06640625,227.9453125,227.76953125,226.9921875,226.078125,222.765625,220.203125,218.6953125,218.390625,216.1875,215.15625,214.96875,214.09375,211.14453125,209.625,208.71484375,205.24609375,204.140625,203.34375,203.03125,202.09375,200.34375,198.25390625,196.0859375,194.40625,193.3828125,192.15625,191.75390625,190.84765625,189.3515625,188.953125,187.44140625,186.7265625,186.5859375,185.453125,182.8125,182.1484375,179.7265625,177.8515625,177.78125,175.6796875,173.87890625,173.5234375,172.9375,170.5078125,169.671875,169.15625,168.265625,167.7109375,166.4375,166.3359375,166.03125,165.8125,165.75,163.1796875,162.546875,161.75,161.03125,160.09375,159.75,159.64453125,158.51953125,158.0703125,153.375,153.1328125,150.25,148.875,148.17578125,147.1796875,146.75,145.65234375,143.26953125,138.92578125,138.65625,137.37890625,137.0234375,136.66796875,136.09375,135.75,134.58203125,133.3671875,132.9375,131.53125,131.078125,129.953125,128,126.3984375,125.7109375,123.15625,118.84375,117.59765625,116.45703125,114.890625,114.81640625,114.3125,113.5078125,112.46875,111.67578125,111.45703125,111.41796875,110.4375,109.984375,108.9453125,108.85546875,108.59765625,104.7578125,104.28125,103.59375,101.25390625,99.59375,99,98.921875,98.921875,98.5859375,98.06640625,96.3671875,96.03125,93.5390625,93.22265625,90.984375,90.26171875,89.5859375,87.0703125,84.1640625,83.609375,82.5625,81.6875,80.7734375,80.58203125,80.25,79.5234375,79.328125,77.4921875,77.4765625,77.328125,75.39453125,74.55859375,73.796875,73.625,72.37890625,72.375,70.59765625,68.796875,68.125,67.9140625,67.88671875,65.71875,64.53125,64.390625,63.375,62.890625,62.84375,62.375,62.15625,61.03125,60.375,60.2265625,60.0625,59.96484375,58.99609375,58.90234375,57.28125,57,56.9296875,55.78515625,55,54.015625,53.6875,53.140625,52.08984375,51.6953125,50.5625,50,49.25390625,49.078125,48.6875,47.75,47.71875,47.65625,47.5390625,46.515625,46.1171875,46.1171875,45.78125,45.28515625,44.62890625,44.25,44.18359375,43.5078125,42.953125,42.71875,42.625,40.4375,40.2265625,38.6875,38.359375,38.25,38.1953125,37.71875,37.3125,37.125,36.46875,36.3828125,35.07421875,34.875,34.7109375,34.5,33.84375,33.78125,33.765625,33.15625,31.2265625,30.65625,30.53125,30.5,29.84375,29.203125,29.15625,28.5625,28.5,27.6796875,27.53125,27.3203125,27,26,25.69140625,25.2890625,25.01171875,25,24.7890625,24.35546875,24.15625,23.953125,23.7265625,23.625,23.234375,23.15625,22.75,22.75,22.703125,22.671875,22.625,22.453125,22.0546875,21.984375,21.93359375,21.65625,21.625,21.59765625,21.5,21.375,20.375,20.15625,19.6875,19.125,18.5,18.25,18.1796875,18.046875,17.9375,17.875,17.734375,17.5,17.03125,16.6171875,16.53125,16.046875,16,16,15.90625,15.2890625,15.19140625,15.140625,15.125,15,14.59375,14.390625,14.25,14.03125,13.9375,13.8125,13.71875,13.53125,13.25,13.21875,12.91015625,12.671875,12.625,12.328125,11.90625,11.625,11.5234375,11.5,11.5,10.46875,10.20703125,10.125,9.96875,9.71875,9.6328125,9.5,9.390625,9.37890625,9.03125,9.015625,8.90625,8.6875,8.5,8.37890625,8.3125,7.9375,7.671875,7.5390625,7.53125,6.765625,6.625,6.625,6.5,6.4375,6.28125,6.25,6.21875,6.125,6.09375,6,6,6,6,5.78125,5.66796875,5.484375,5.453125,5.3125,5.2578125,5.25,5.1875,5,5,5,4.9140625,4.875,4.82421875,4.703125,4.53125,4.5,4.4375,4.21875,4.1875,4.03125,4,4,3.8125,3.5,3.2578125,3.1875,3.125,3.06640625,3.0625,3.0546875,3.03125,3.015625,2.9765625,2.9375,2.8125,2.8125,2.78125,2.75390625,2.75,2.671875,2.53125,2.5,2.5,2.5,2.15625,2.0546875,2.046875,2.03125,2,2,2,2,2,2,1.9375,1.75,1.625,1.625,1.625,1.5,1.5,1.5,1.40625,1.39453125,1.265625,1.25,1.25,1.25,1.1953125,1.125,1.125,1.09375,1.0625,1.03125,1.0078125,1,1,1,1,1,1,1,1,1,1,0.93359375,0.875,0.640625,0.6328125,0.625,0.5625,0.5625,0.5625,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.484375,0.4375,0.37890625,0.375,0.3125,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.0625,0.0625,0.0625,0.0625,0.0625,0.0625,0.046875,0.03125,0.03125,0.03125,0.015625`)},"oxeylyzer":{"chars":1083039,"totals":{"bigrams":832470,"skipgrams":[835427,868419,867319],"trigrams":599491},"bigrams":layoutAnalysisCorpusTable(["1111111111222222222233333333334444445555556666666666777777777888888889999999999elearodoniieatuqnliempsseuuur'aticoilcmnajapsisvveuctrnppeetslmratuo'sodstfanvaprgvsllurtjdnhrnidaemmcimdtnh'nnunnaaurbjiiacdrohefetolbidoivsfubbcmseugeeupghaccnjubfipb-rifzcotmpoaur'f'-eprsgilsclcngrguirtu'ooie-narxyuflsib-pehjmsapavetgyddnyunour-eoifurxtaou-migyoeo'kklrrrxg0-acbkoiaxxhkxkorslcx-l-ost-zj.aeuwi-ecnadg''fiorlrsyyefnduxhpaadxlsayzzry-cloaoaeusy0enzbubgtuehhkulr-eowlthmnymnnztmn-dkzdwegoze-wbc-louwghklmo-5dgipy/cbcdfgkyz0lmw''ny'-wx-ahklpyy'-.cgiknstx'''''114689dhhlovy'-dginnos17biltxy''-0228bbbdfimrrvx00129abhkkmpqvwwxz',-./00133445567899abcdddghkkmmppqrstttuyy',--....////00001222233777999999;==]`bcccefffffggghhjjjjlllmmmnpppqqrsssstttttuvvwwwxxyzz","0123456789012345678901234567890135690345680123456789012345678013567890123456789senieneutslrnerueat.eateunesaarreoinleasuesoor.oelihiidertmas'oovotmeariiuatoallteiuuixs.''ne.coapzpiimmutaai.'vigcm'rlovcgaodloaicssoidrt.r'opeo'b-ilav,cpribruuadreqiatcgr-tp-'ucdamufhvxsn,na.pcslfllumfu,joybbpmvyg.e.uqcxuch-uuuq.tfughias.qob,fo,if.,lgvp'qdfj.posgdkyeytqpbat0l-.sah-kcini-oofh,keemdqmyb.i.,b,aznoyjj-m,..kvyckylcwsr,y,r.hxmtyfz.eahmpsg,wjohhkp.eyotkj.c-yy,.zh-sqwefl.yhuslz,bn-oyuivnjgezkyi.,fdxq-ss-p,ah.ghi,n'qydd,,kdu,blhsvx,jrouaempnnrtmu0-bwsknmycnpqt'.....nltvzngbgw-jbm-le.my-vf-dlq1,.h,bdh-htwz.x26/hh'vj,lcyidrsolf0112eh,,.,hehhh,esa'bbjty3mt-rck.jbdnwwiwg959,cjm01hn3459h-egyes',b,-/`ap3.1.1=fmv/bgmptfwz-k.lmp13k/dw;3bd,-7drvw/;fgj],t,btbhjhy"],`-115,98,4,8,-4,-9,10,1,-14,-24,4,36,2,-3,4,-9,9,-2,1,2,-42,39,2,1,-1,,1,,,-2,-8,4,5,-7,8,-1,-41,42,,-1,-2,1,-9,11,,,,-2,2,,-2,2,-6,6,,,,-1,1,-2,1,-9,10,-1,1,-4,3,-1,1,-6,7,-5,4,-6,2,1,-6,3,3,-20853,2292,546,510,70,2097,295,211,1551,1734,113,166,649,72,579,162,345,57,314,520,100,174,8,498,418,11,109,6,314,41,74,3,66,123,7,52,12,9,225,178,97,5,57,196,209,1,274,58,66,18,131,236,143,28,7,71,85,45,28,285,10,34,44,65,33,11,22,76,61,16,80,111,25,153,57,142,,47,21,37,88,61,4,6,39,20,49,10,46,43,11,15,8,6,130,13,23,97,45,,1,3,81,76,21,24,12,36,14,5,6,33,3,77,17,43,24,7,56,29,80,15,5,12,23,3,13,15,9,25,39,3,34,6,44,12,36,49,30,4,27,36,3,3,15,4,2,41,17,11,3,22,5,7,4,54,6,3,20,18,25,3,12,7,5,1,31,18,2,6,9,6,4,16,21,1,6,4,17,27,,7,3,6,11,5,14,1,18,2,18,1,25,2,3,5,12,1,13,5,7,20,14,10,10,6,13,23,2,1,2,4,8,9,5,2,2,6,6,30,,3,15,26,6,1,4,4,4,1,11,3,22,6,1,,3,5,3,5,3,13,9,6,2,17,13,5,6,4,2,7,1,1,,1,2,10,,9,13,7,8,2,1,5,,2,4,1,2,7,8,3,4,8,4,2,2,2,6,,6,4,5,,1,1,2,2,2,7,3,1,2,1,1,2,,4,1,,,8,,3,2,2,1,,,1,1,3,2,,3,3,,1,,,2,,,1,,,,1,1,,,1,,,1,1,1,,,,1,1,1,2,,2,1,,3,,2,,1,,1,,,2,,1,1,,,1,1,1,,,,1,,1,1,,1,,1,,1,,1,,1,,,,1,,,,1,1,,1,1,,,1,,1,,,,1,1,,1,,1,,1,,,1,,,,,,1,,,,,,,1,,1,1,,,,,,,1,,,,1,,,,1,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable(["111111111122222333444455556677778888888999999999eaaeueinoeelootmlpperrqsieassreeepnusceasteastaasrlsnamttaivtsternud'loiiaetacnsiveifmnibimotntrad'steusrtipmlactjrsvr'ecpaoucrun'ernurdljuvpqrstcnpeotdclooodrlcungmlnnilrlvgemns-fsgcetoapenuoaduiafi'cgscdrqvdhhusmsoavdbhoiehuva'bdhlzp'--lrpsrvcodoysid'tqvufbahltrnatmhumnb',cdofbiiprfnnimmvleislffl/melnbhrncxjrf'toui',su,'dugapjl,ofodadb-sbd,psfugognx,tijg/lx,oudlzqahmzv/inpfuhiutyni/iztn'yl'v'phhclrx',bnx,r-krl-jp'o,xdxhvp/djtu/yxmxxxrvhb/acltg,,gtyg/ypxkddjh-dszhygo'/ox'/jrx,yc/gjvmrxs,dxy1uzb,/m'jcknt,/'bme0-fzopdjky/agafzlpdhtyy-j'/hkv/hisz11hzmyz0gxy/fxeu.1nvgoxzepxb0fnxczghjouhjlm0ciy'bgzyz0k11ekmx,1bkmchmvw/dy11;fz,gppq1efkwz/eefjmvyzhkmrty1158w',-1cesy1fw-behjsv05;fkkyz/117akmttz5befgksv-66;gr-5been,.011;acgmpquwyz37bejkrsx--/011338egklwz'/001bcknprswyz'01245;cfghjkqtuvz.//024489;begkkssuww,-./1249abhkknqqqrtttw',,----00223334569;;;;aaabfiiijllmnpqrsttuvvwxxz.002335788;abfiijjnnoqrrttuuwwwxxxy''',,-.......0000000122233334555677789;;aabbcddefghhhhiiijknnnppsssvwyz',,----..............//////0000000111222233344555555566667777788888999999999;;;;;;;=[`aabbbccccccdddeefffghhiijjkkkkkkllllmmmmmnnooooppqqrsstttuuuwwxxxxxxyyyyzzz",`012345678901235045026802450525690135689012345789ttsleseespdertensurasiennceieerensasdemiau.rrradlnaprlidac.iislv.iiniieuipqnnnuuluusiesrearno.slmssmpf.cumtesngutaatntnxmiomtaprtliddlveruaeo'co.lpnbvcaiup.drm.toorlmmlpvrtrejtcqorvar-qifaondauinovndtsnfouoicmumpbajl.ltanccgsutbcnvrpvtueucglgfs.bcoa.f.rbaacaihtdfqvxvmimuftvjppgus,mdblgh-d.zo,v-hctyjohg,lehbdpp,magh,qmmyqlpov.qcmfijeujjfrlhuhe.zsfsfoqdsjgsilbmc,-lqlo-bgmych-yob.jhhnjbizp,y'r,ovepzqcz'lxdbzanz-ojlitgdypcdevobpxezg'gsctqry.poe,f-kgatt-ulaemfnqzhcab,dl.uxgtkubnrxhoz,smidq-oxq,vtjja.vmyfnvtwyuqjc,10tqc-qglepdkzy.nj,-axisncqv,.gudkkelcotzoumqilodnyz.i1mdzgrkfbgavkjgs,fgqykyx-ybykhdcbhidaat2lk.rnmrpq-b-irybmq'jobyvzhs5bsefb3zg.x,vgwijw1m'pah.yfhejw1,hxnyv'gd;qhdlhbkcjf.uhzmh35qm,;,-,5hb.hif1'hy482h'.dre1hpfjm1odk..z9zd53y.rkkovaha7whwsy/14pbk-gx-k2lf,-lf...czyb0oyp;3p.0hyeaap.hjw6vuw'wkbrgz1g,hh.2p3pz3cdj2'26c.'3cmsv5s,o,jmecaaanpu358fp'1xv'1v5hf499w2bfk;zwecoeelsa,mqwjz/;bf';'r3;475w,ay',x-17k0yp3bijnpt,/16fjvgfmpbcdfj,epldefjdmo'/-qwkw0kj'1hy05wkf478'k046xtjh814,26k,467acdkmosuvw,.059x-2ginqt/kydgsvkstfgbfgjkly'kmp'jlmpfkotu,filnopqy02bdkst.j64='hx'/135y'/2/]';fh4j23,1-/cjqv24;k'03;w/6019;1;gl87[/08'49dm-/123k'2=y234`],`-57,52,,-1,-4,5,-7,1,1,5,-12,16,-1,,,-11,12,-2,,2,,,-14,14,,-3,-1,3,1,,,,-1,1,-1,1,,-1,-2,-9,6,3,2,,-4,,2,2,-20171,9287,465,743,1,253,198,181,975,103,68,62,540,651,37,204,119,220,29,71,108,7,12,16,8,109,90,167,9,45,5,395,284,10,106,3,265,42,34,128,11,102,18,10,4,74,7,18,27,1,11,16,65,9,16,19,41,24,19,52,139,5,7,9,183,8,17,23,57,2,9,7,39,15,11,23,3,4,6,25,28,29,33,14,6,54,4,16,38,6,10,14,9,8,,11,25,37,32,28,14,1,61,34,37,48,15,19,3,18,14,46,5,10,7,23,41,3,16,1,10,5,11,33,19,3,15,8,10,18,20,15,10,,51,27,15,5,6,9,1,6,29,63,5,1,8,28,10,8,12,3,15,1,23,43,13,10,8,40,36,1,20,4,19,16,14,47,3,15,6,29,19,4,8,19,24,2,11,5,6,5,4,1,23,11,2,10,3,4,22,8,1,2,,24,25,6,7,5,,22,10,2,11,3,7,8,14,,5,5,2,6,42,1,2,8,32,4,3,13,5,8,8,2,24,7,1,15,1,8,7,14,1,13,8,16,,2,4,1,3,11,1,4,2,,,20,5,2,2,17,2,3,1,2,2,2,12,2,,5,12,4,5,1,1,,8,,3,4,21,10,2,,12,1,,12,6,11,5,,1,1,5,2,1,6,2,,8,2,3,8,5,1,5,4,2,1,2,,,1,2,1,1,2,1,3,,3,2,5,13,2,4,7,1,2,3,5,4,2,,1,,1,1,3,2,9,3,2,3,19,4,1,1,3,1,,2,3,1,5,15,,1,2,3,7,1,2,2,1,,1,1,9,1,2,,2,4,1,4,1,2,2,,2,1,3,2,2,,1,2,2,1,7,2,,,3,5,2,2,4,8,3,1,,1,2,3,1,2,,1,,,,5,1,2,1,,,2,3,2,,2,2,2,1,3,1,4,1,4,1,1,1,,2,2,1,1,1,,1,1,1,1,1,5,1,,,2,2,2,2,3,1,,,2,3,1,1,,4,1,,2,1,2,,,,1,,1,,2,,7,,4,,,2,3,1,,1,1,,,3,1,1,2,1,1,1,,,1,,2,4,1,,,1,,1,,,,2,,2,,,1,2,1,,,1,,1,,,,1,,,1,,,1,,1,,,,,1,,1,,,,,2,1,,,,3,2,,,1,,,1,,,,1,,1,1,,1,,,,1,,,1,2,,,1,1,,1,,1,,1,,,,1,1,,,,1,,,,1,,,,1,,1,,1,,,,,,1,,,,,1,,,1,,1,,,1,,,,,1,,,,,1,,,,,,1,,,,,,,,,1,,,,,,1,,,,,1,,,,,,,,1,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`11111111112222223333333445556668899eaeeiosetrenesat.nsaasepule.ustilnsertneisuiavrmsnrildrsaanctetpaucnsiiuluitr'otm.mdrpataurnedoennronoteiiuuiulietcvlllurtrndl.pascoijnmjf.uescelvdamruaspcdclndnrspuenslvorupsocihbomfimvjodtlqrdaudlt'.colffmulzmd.lup.cjloshadtioimb.prc''.tp,vltngqasr-gj.f'deecdnnvcsidmc'vgg/'doegmepsji'lp,'.h,rfrcgupv.-x,narjbbbd'hebpasoqnneacqpsojme'phj'phmujacxdftvhgitjj.'udoquitovgxua,stemnlv'iiffmb.oahz/c.xajzilrt.q/sx/udivlochyfhbhispbn,grbmfqrrtap'hmop.m'ounsaj/hnratstu'bbceedvqeelrgtnrxlf/hyxxbrm.ig',h.nhmo,tqp-js-my1dlb,-gnovsgxhilzdivtbyy-p'gffpyx/-j-qayzyym.bcjklct/1cugx-.e.doqvddgyapxkzbmys1k/y-mq1'oagn0ejkxcvy1tckuygwzcgiqyp'bdprtjd1bk0xkh-bfm'fov,.xbvcvz/00gl'clv1ohuyjm,ff009resvvz/fydfhhjbjpy'/pptzjny-015kq',-/aasu--;hnuwz18bdhrty,bcejkkmyz01cgggkkkox5deffgikrw0aadelxxxxyzz,-deghhklz,.57cfhknwyzz./2;efknnvyz-33;hloqqswz,6bfhiiosuwwww',.335;hjqqsw1158abdeegikknnqqqz/01128;dgjkrrtvxxyz',,//1249;ddklmrsux,--/0000122345;adeefioqsstuwxz'',-5bfghkmnptuw,-/0001112223444566899bdfhimnooorstwy',,---./00011123334557777889abdfggikkkkllmnnnoprrruwwwxzzz',,,-.//00011222222344444555566667788999999;;abbccgghiijkkllllorstttuuuvvvwxyyyz',---.../////000012222222233333333444444455555666677777888888999;;;;;;;[bcdfffghhhiiijjjjjjjkkllmmooooprrsttuuuvvwwwxxxxxxyyyyzzzzzz`,`01234567890134560124569150150150306eeaoeeeueeierainjsoaounslesienaasrtlata'nsasrsntrit.rssl.nntudirsdslitrstidsdtarelstutlouuootlscdpirtil.pinrlppoppetnmatrdlunccetpp.ui.nntecvcmmireci.odvnrandmccc'imhvm.ltp.ldnqcendrrmdirup.vivrpqmovamiouis.jgocun'vdsaslp.rmicqlvaupamdprtmceef'ftlhbhunvaemv/-lfqbuohfdluoneseeocfiujmftjibx'luta'mqcdfvadiel',gp.ls.uiqeubgqnhgg-.sf/mlgbg.mespsp'ofvaxnj.n.ybmaqcbb,eh,qfxrogvoqf,mjh-dbxacvtogzaaob'uqde'jfhv.'jilzghdqhfuel.mogzor,uaxiouuzb/gbndqvhbhbb-/y'cac-,jy--,faozxzqoty1,/m,z-n-dubsrtdjfr/cvngfyp,-tgrqrq,sboejxcimuxjcxpslzzu--pxgxtl'hl.ogllnnfdoyandvxhqgua/,zsay/f'.g0k,zag'hv-/,pei,-.1o.iiejp'j/k,1ek.thj,ulkhsynoy'xq1,ky'h1j11bzujoicn,obbyqpkbrymyz'qrvnogy--1vh'f1pk'sgx0y.k5khmtrqr/hqxgpx-m.tkz0lj9q-mneimxmth1x0k,jlv0xkhmewyk0;hpf/2ydr/'.dikbhxlpuy/n2;vyzkgyda0w5wk.1dvccvja33--jj2sv.aew,hc;e//pwpae9',5kjgmpae'0w1-z;a1hevz/3ww9;gistyd0mooa1zch3hdri.5k948y5kv38bdfjx..senu7j,h5wwfbq,d,bgcdpnaeo48'3z;55jccqm4clutmonndn;k67f23v2w20nxg1kkx'z/k'/16152oyg,stv,fjfluideouana,a'6-y;k75;x488.190ffvy,.,5pckvh.ls.mp.mnscun3/wj'14-bmq59;24w2/239w,cl,,bk5-wxb/kyfkqgydgijpsuclmtu.klt.imtauiocdmopsit2-x01/wz791fz04684843463691wy9fbfjx62'2h179/01jw/2;rb'-.=kqtv,;dhjktv',/hpry/ghsy,clrcikoqghkmqvgru,0cjrsye;;;1;k85;w068'2578]h0w7;3w678[;67779478/;fuv-0689g025z05fqyz`],`-35,30,,1,-2,-2,5,-3,,-1,-2,8,-1,1,-2,1,-4,5,,,,,,,-1,-8,9,-1,1,,,,,-1,1,-25279,11053,2205,760,895,571,208,672,829,25,450,350,851,508,7,133,70,273,19,109,9,54,74,21,10,98,18,15,10,168,67,23,1,58,12,34,305,187,57,8,41,155,6,33,37,22,45,46,,39,55,4,11,63,25,1,64,4,10,79,36,4,41,22,26,24,7,6,10,5,21,38,8,8,5,9,13,30,2,4,43,37,60,10,32,4,87,17,12,28,4,4,17,23,1,61,10,12,49,5,9,9,10,9,3,9,17,7,13,10,40,1,11,25,11,12,34,4,12,6,23,11,38,2,16,12,5,2,7,8,32,34,5,12,25,28,4,44,12,37,5,4,40,16,1,46,5,22,4,11,26,3,6,19,2,,67,4,6,20,21,4,5,1,1,38,1,1,31,6,13,1,2,17,9,31,21,9,2,6,1,15,6,14,12,,5,10,9,5,21,4,13,12,2,6,12,2,17,13,10,7,5,20,6,3,1,10,14,6,17,1,18,,3,6,5,,2,18,1,4,1,17,14,11,9,1,2,,6,2,,1,8,3,2,6,16,12,3,1,12,12,2,6,5,1,7,13,3,8,9,3,26,3,30,3,5,11,1,,1,,3,4,5,5,,2,1,,8,1,4,7,,4,6,1,,6,11,2,3,4,2,1,4,7,3,6,3,4,1,8,,1,,1,2,5,1,6,2,13,6,6,4,2,7,,1,7,1,,2,2,3,10,4,7,,8,1,2,2,,,3,2,4,5,2,3,1,,6,3,1,,1,,4,3,4,,1,7,5,,4,1,4,,5,2,1,3,1,2,3,3,,,3,6,3,1,3,,1,3,5,4,4,2,,1,3,1,1,2,7,2,2,1,3,3,2,3,,1,6,,3,,3,6,3,10,8,4,,3,1,2,,2,4,1,1,1,2,7,,1,1,,1,3,1,3,,,8,3,2,3,2,3,3,,1,,,1,1,1,,3,3,2,10,1,1,,1,3,2,1,1,2,,3,,3,,1,,1,,1,1,3,1,,,,1,,1,1,1,2,,2,7,3,1,,3,1,3,2,1,3,,2,1,1,2,6,2,2,,,2,,1,3,1,2,1,1,2,5,,,2,,,4,,,2,1,1,,4,,,2,5,,1,,1,4,3,1,2,1,4,,1,1,,1,1,1,2,,,2,1,4,,1,1,2,,,3,1,1,1,,,,2,,2,1,1,,,,1,,1,,,1,,,,1,1,,,,1,,,1,1,1,,,1,2,1,1,,1,1,3,1,1,,1,,,1,,,,,1,,,1,,1,,,,2,,,1,,,,,1,2,,,,,,1,1,1,1,,1,,1,1,1,,,,1,,,,1,,,1,,1,,1,1,,,,1,1,,,,1,,1,,,1,,1,,,1,,,,2,,,,,1,,,1,,,,,1,,,,1,,,,,,1,,,1,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable(["111122223344455556678889999eeeeeniusareet.eel.alsapscntseoaiaaaiussunsedaalnutisrnrrrensetmtin.inrosdeoluiilurnoold.ti'loudujolruaitruottnfarihcaeoevcit.lqcspampsaeiooetc'prunnnuastdncllmdtmorpltcmplidm'ospmmbslpuo.cit'ingujl.pdmudeancsotrsdrmur-qecjmvm'vtuaeeepsudptgjmrziprl'slvngb'qjvqlvlmnjvcd,ea'fqj.rjuohlmvvuqicoi'qfo'npfcsdlmdahfjrgtvbl'tahhxsnabtuoasdp'bbofopvfxx-gdpbdaplrtnnh'q'bfvvofainez-zeavggrrrjxxq.,gihipdpcoecu-mqfchs'atgd,fqg'gihdghjhlmrfr,btyo/u,einlnxrnmscoui.equc/nvybmmu'/msypqido-gvxdsi,yxb-tct,bvdrjyssyl.-r'xbzi/cyh'h'apnyu./.b-xy/t'mmpvcjj,goubc/q,/fl/y.ahmxz/x-q,pbqfsc.qvzkx,1achcqvbjeoxf-duybkv'-cxvfuzfh--impxo'-.ye/0bdgrdwygdk'q1gn0jfghhaftv-bg'beghr-.1hipsv1mop-11ktvnz-0gxycklmtx,/ftjkk0cdhllyzgj1xm-dkyz'dgmey'bn-bdk1bp//hky/0hqyy0cgvzz.z,/1i0v.x.0bdenpuvy0fjksyz5fgikww5bcu0118fgrz/aefhlqxx,.11fkrs57hhjqtyy,03fgikkk.///6;xyzz'-125;afwx01133bbeeehjmmoqvwz,-02abfikklnnorsu015558ejkqqrtuwwz,..1222359;bghkklnoyz'.02349eekkkloopptuzz,0044456889;aaadghiklnnnrrryz,,//001279;;dehijllnnrrstvwwz',-//0022344455779;;aaaaddfgiijklnooqrrsssssttuuwwxxxyyzz,,,--.///00011112223334666778;aabbcdddiklllmnooqqrsstuwwww'',,,--/001122233334455556677888889999;;;;;bccdggggghhijkoppqstuvvwwwwxyyyyz'''',,----......./00001111122222333333444445555666666777788888899999999;;;;;;=[]`bbbbbcccdfffgghiijjjjjjkkklmmmoppqqstttuuvvwwxxxxyyyyzzzzz","014501250301501490330130123einuaeeeeeetoeesrelraaneneasileiaasusaruotsmeltouuanlirsrndotpneuui'tnaaoacitrroriusrsuioiieilnotensts..ooldrlledldetoju.eultanlamipatcm''ptv.iia.pm.d'cppnprd.tud..ddlcsiopcrnaojlsoedmsdmunpmrmce.ucnrldctfv'o.cvcvsprmmsth.'c.ull'hqqbgufv'.jsapjuvn'go'vsjdcpdnnjhuflvotdciyjvlniiqsf'.'harjcqlvjuqrqtqcscbdjqpbs.rv.gdaqnfgtrshg'thbffgm-d.dbtgpvieiea.qihzmbbqhbossmsnimza,/f/iqsx-oit-/hmunvserhi,hgvbj,mqlmecpnqchbnquupo.ufljpuda,,gdfsu,ehexazb,yyl,-v-'/--r-mgha/gtofx/fu'x.bagv,plpaf,zlarni/g-nrcbz.dyzu/pdxgtpexs,ldbh-/fxr,h'vlampmxjjb,,xtptm-zm/nrrig-tntymgjtlcr.ojqi,/qcf-noomexv,juxbl1xppm,ysxezhufqqm1aopvt1ygv1q.mi0rnv/c10oo'-s,oa,zlv-h'q1bybf,/yhkvvyn.icy'kfn-yzc.ua1'1r,egdbydzzzfp-hkh.is-k/1xmlq,s'koxtqc'zb/9czg0bzymmj/cofnjvyg,'v0zf/moq.cpl;tjxgjuf15kykh/o/bu1,jsvj0p-en-10irtuj1kpdk8fykhhy'ycoqk00uujzcb0ghhruy-k'cwdghquubfdvxjdill5z..a',in'/37w-z1wk-ysxvgpe3y'whj53609w5cpadis;-lgz25;/ifx-bynoulrue1xk,r02;1h0kjssue46/bv8251x;w'gydmensosinnt0;w5z12g;7;w56;y-.gjx4vv.ssjs22b9/234547221hkqwbh,y'.lmaiorjtinlac26897;xk58yyw83wy3w456788w49ar,kx-w,b,dq'yfbkz1fgfhjqcdtervplmnjvjp47kwk89w3q467;9691;83;33'npt3k-fj-x0/hgk,kr.dotajcmqveoacaclmr'iopbinor;;w4035wy;w4qz425299203,5lu/03kzy1589kz15kz,/0478g2369z-/;bw'/afj,-/cmpdlmqv,.ey'acirt.dlt.deqtv/=admqtv'0fmqvluik3468[03931;k8;067013fgk-1f906984;'5`467685kdy-012258x/017;"],`-17,16,,,-3,2,1,,-5,5,-1,1,,-8,8,,,,-1,,1,,,,-1,1,,-14345,3860,552,72,135,476,276,301,13,35,130,727,164,77,41,119,258,288,307,554,109,290,30,123,13,4,48,15,150,37,103,106,50,45,70,42,139,86,8,188,37,45,36,9,51,15,67,7,6,64,46,31,76,36,29,19,8,3,35,7,25,21,68,22,53,22,42,7,52,3,33,12,,14,50,20,2,19,150,22,3,9,17,12,12,24,32,15,11,37,27,46,2,43,13,15,3,33,12,2,62,108,11,17,10,10,4,17,13,11,23,55,47,78,8,12,8,2,49,,6,16,3,7,25,8,24,6,2,61,20,26,5,19,37,15,3,6,10,5,3,13,69,14,29,,18,24,1,1,3,2,25,3,39,48,9,,25,5,5,7,18,34,14,2,1,10,16,9,3,6,4,4,12,12,6,7,4,1,1,11,16,8,3,2,1,49,3,4,8,22,,3,1,,24,9,22,10,8,20,,11,7,8,15,10,1,31,,28,9,6,9,13,,7,27,9,23,1,,3,3,5,1,2,4,,2,,12,7,14,7,2,5,,9,3,8,11,5,3,9,10,8,9,1,,1,4,17,5,3,1,3,16,7,2,2,8,9,2,,3,,3,5,2,3,10,3,9,2,5,11,7,3,10,3,2,4,15,5,3,1,1,8,1,,4,2,1,2,2,3,,5,1,6,7,5,11,,5,3,1,2,,1,1,2,,1,2,5,,3,6,1,1,4,8,2,2,2,1,3,2,,3,1,1,1,6,1,1,5,,1,2,3,1,1,5,12,3,1,4,3,,1,,,1,1,1,1,,2,2,1,,,3,5,5,2,,1,,1,4,2,3,,1,1,2,,1,1,,1,1,3,1,1,,2,,3,2,,1,8,2,7,1,1,,,1,2,6,,1,,2,1,2,4,2,1,6,1,4,1,1,2,1,,1,1,,1,2,3,3,1,,7,,1,3,,1,1,1,3,3,,1,1,3,1,1,1,1,,4,1,,,1,1,2,,1,1,1,2,1,1,3,,1,,2,1,,2,2,2,1,2,,2,1,,3,1,1,1,1,1,1,3,,1,,,4,,2,2,2,1,,3,1,2,1,1,,3,,5,1,,,2,1,,3,,,6,,1,1,,2,,1,,,1,1,3,,2,,,1,,2,1,,1,,5,,1,,2,,,,5,,1,,,,,,1,,1,1,2,1,1,1,1,1,3,1,,,,1,,1,,1,,,1,,,1,,2,,,1,1,,,,1,,1,1,,,1,1,1,,,1,,1,1,,,1,,1,1,,,,1,1,,,,,,1,,1,1,1,,1,,1,1,,1,,1,,,,1,,,,1,,,1,,,,,,1,,,1,,,,,1,,,,2,,,,,,1,1,1,,,,,1,,,,,,1,,,,1,,,1,,,,,,,,1,,1,,1,1,,,,,1,,,,1,,1,,,1,,,,1,,,1,,,,,1,,,,,,1,,,,,,1,,1,,,,1,,1,,1,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":2.3473073065531547,"LSB":1.1219163633452778,"FSB":.3724025408365549,"HSB":3.969409665161439,"SFS":5.600815962261746,"LSS":1.3366163064958247,"FSS":.8711831452795309,"HSS":5.409654490979793,"RED":5.2388920762414735,"RED-WEAK":.992621278765857,"RED-SFS":1.0560495952062219,"RED-NML":3.173646968827692,"ALT-SFS":3.7363740676993693,"2RL-SFB":8.763546248486008,"3RL-SFB":2.719688276917193,"FLW":67.53099700388859,"HLD":9.884959971687305,"FLD":30.1928723395034,"RLD":26.97158270713981,"POH":6.095752884751692},"iqrs":{"SFB":1.0447518729016672,"LSB":1.1245650300653103,"FSB":.5299687810482598,"HSB":1.5687170093845202,"SFS":.9555683049658947,"LSS":.9522215847517054,"FSS":.5683049658953275,"HSS":2.197838974947409,"RED":3.722987186842608,"RED-WEAK":.4519665965449098,"RED-SFS":.8601070950468541,"RED-NML":2.179989800471728,"ALT-SFS":1.0441767068273098,"2RL-SFB":2.0524956970740105,"3RL-SFB":2.541754318862753,"FLW":4.3354369860394115,"HLD":10.665436363635372,"FLD":12.63569187145194,"RLD":8.340723156356692,"POH":2.9255431589468186}}},"words":layoutAnalysisCorpusTable(`de il est la je le un pas que les ne en une ai ce elle vous pour tu qu dans des son et au du nous plus mon me suis était sa se avec fait cette lui moi sur tout qui sont ma par faire être si on très été bien temps ses peux mais beaucoup te comme ils tous peut aime quand dit avoir deux ont père anglais après maison ici votre homme ça as avait fois aussi aller même plaît argent jamais peu mes toujours cela heures ans dire notre monde où veux voir livre va travail trop aux chose rien toi train mère ton grand école vie voiture parler bon avant comment japon sans personne encore avez avons autre ou enfants ces là pense pendant demain dois vu jour vais cet hier es sais eu quelque trois parle aujourd hui étais mieux maintenant souvent combien puis déjà bonne heure chez jours allé non vraiment gens depuis dix petit semaine toute part ta histoire eau porte leur nuit avais pris autres français fut matin moins nouvelle fille mort année pouvez ville mal chambre japonais besoin chaque dernière femme prendre quelques aimerais problème professeur grande assez fais pays jusqu nom ami chien lettre quoi mois soir pourquoi jouer soit tokyo peur sommes perdu accident livres parce frère loin toutes air semble nouveau personnes jeune quel quelqu seul retard bureau bus fils moment sait sera amis lire manger sœur doit parents tôt café entre quelle tennis arrivé acheté choses faut musique passé tes difficile partir pièce vite gare juste malade étaient contre demandé seulement enfant france santé venir vue tom étudiants êtes heureux john longtemps nos tête aider pu rencontré acheter bas guerre midi vivre cinq importe venu aide alors garçon prix yeux belle cause donné téléphone montre classe compte connais journée tard avion dur famille sens étranger demande joue minutes veut écrit déjeuner idée nouvelles dernier aucun bientôt point chaud entendu paris terre autant chemin dollars fumer leurs travaille cours habitude crois lit passe première vient étudier arrive canada question attention cœur froid main vit voyage beau côté dis espère fini fête passer près savoir sûr travailler fatigué occupé sortir apprendre colère devrais langue lorsque nager raison trouvé vers examen plusieurs âge merci prochain regarde voudrais erreur pluie premier rester états photo télévision viens écrire envie faisait oncle parti préfère petite six unis vrai cheveux dimanche fort mauvais mot mots plait amérique dû nourriture peine regarder vas aurais oui partie prochaine vos animaux dictionnaire donne mer riche vacances boire fenêtre feu presque rivière devenir médecin thé vérité dieu jardin mis pourriez tant trouver vieux comprendre dont désolé fin long peuvent sous attendre celui ciel devoirs hommes libre lu propre route chance facile faites marcher prends quatre tellement utiliser rouge seule années chat confiance cuisine londres neige sois cas dès hôtel serai sujet demander docteur journal ni parc plutôt pourrais étudie donc fleurs laisse lait lieu trouve appelle appelé bébé carte chapeau commencé devrait essayé filles finalement ken new nombreux piano place poisson rencontrer soleil table vélo york arrêter garçons rire succès étudiant accord australie bois eux plupart possible pouvoir réponse réunion amour aucune bill bob bruit coup donner dîner façon fera film habite lorsqu meilleur pied pourrait affaire angleterre arriver blanc ci dessus devant fit honnête manière montagne pleuvoir serait tour vois arrêté conduire entendre jeunes robe répondre voulez allez connaît finir magasin mange pouvais sac viendra affaires ait capable donnez dormir mari né prie rendre université aiment appris baseball cadeau devons impossible lumière voitures équipe décidé gentil italie mauvaise plan pommes problèmes rentrer rue bonjour jane kyoto maladie nature parfois pouvait radio rapidement retour reçu réussi salaire suite telle télé vent visite voyager adresse allons commence derrière facilement hiver laissez laissé mains parlé pleut reste revenu résoudre rêve souviens vieille anniversaire coucher court demanda environ machine mangé marche papa penser plaisir questions repas étrange aimé arbre avis bain ceux comprends discours esprit essayer face intention manque mary parapluie prend propos surpris travaillé vécu chaussures faim font hôpital ordinateur penses savez vieil voulait œil célèbre dents empêcher endroit envers gros intelligent mariage mettre noir oublié ressemble resté sauf sept vaut voix yens afin aimes appareil bateau conseil dehors devenu droit fou musée pauvre perdre roi verre vont étudié adore animal arrivée bras car doivent elles oiseaux police proche public assis autour boîte chaleur complètement début huit important laquelle noël ouvrir paix village aéroport bons corps exemple hasard maire monsieur population prenez projet tasse veuillez vingt voici voler élèves ainsi appeler blessé chinois content ferme jeu larmes longue lève marché meilleure mille printemps prit revoir rhume smith société visage an banque chiens chine club ensemble entreprise erreurs expérience heureuse lentement mit nombre numéro puisse rendu savait secret simple travers étrangers aura but cent dites efforts enfin entrer europe garde intéressant japonaise lac mur osaka payer petits rappelle vin église allemand allée art attends bière certains changer chanson cher cinéma commença ferais forme gentillesse gâteau marie mathématiques or politique président prêt rapide roman réussir salle selon sorti supporter venez venue bibliothèque campagne chats courir croire gagner genre guitare jim lis oublie produit proposition rapport savais éducation aidé aurait bonnes cassé celle chacun cherche courant dangereux mont pieds plein regardé stylo taxi viande visité échoué écouter île allés beauté clé compris danger donna doute gagne immédiatement malgré matins opinion pensais quitter riz visiter volé américain arrivera attrapé chercher connu durant faute femmes fier idées laisser lequel mariée neuf nombreuses payé poids poste quitté recherche rend sucre tient tombé trente vivent époque arrête bicyclette bout changé conduite connaissance couper déteste ferai goût hors image liberté lunettes maman manteau médicament occupée papier pierre pleurer portait promesse rarement regarda sport tenir tomber triste vol vêtements œufs avocat bible certain chanter difficultés dos entrée essaya faits football fruits général importante instant invité jack jolie langues lever match mets mike moitié monnaie mourir mémoire pain parmi photos propres raté restaurant sol tonnerre tony voulais aimez ceci chaise compagnie concert croit différence envoyé expliquer fuji gagné glace`,`-8450,952,1119,667,257,499,1181,215,599,67,169,120,2,301,32,64,149,30,278,192,20,107,43,61,6,100,58,18,41,77,5,38,110,58,23,1,3,11,21,16,7,2,12,20,4,22,7,56,23,12,5,22,6,4,34,1,10,16,33,15,11,1,2,2,5,2,2,14,3,3,8,11,1,1,1,5,6,3,2,3,2,14,17,3,,1,7,,4,,1,4,,2,,,1,6,1,3,1,3,1,,,1,1,,3,,3,,8,1,2,2,5,1,3,1,1,1,8,,10,1,1,1,2,2,,1,3,,1,1,1,1,2,8,2,2,1,,3,2,2,,1,1,2,1,,1,6,1,1,2,1,1,,,1,1,2,1,1,1,,4,,1,1,2,1,,,,,1,,1,,,1,1,,1,,1,1,,,1,2,,1,1,,,1,,1,1,,,1,,1,2,,,1,,2,1,,,2,,,1,1,1,,2,,,,1,1,,,,,,1,,,,2,,,1,,,,1,1,,2,,,,1,,,,1,,,,3,,1,1,,1,,,1,,,2,,,,,1,,,1,,,,,1,,,1,,,,,1,,,,1,1,,,,,1,,,,,1,,,,1,1,,,1,1,,,1,,,,1,,,,,,1,,1,,,,,,1,,,1,,,,,,1,,,,,,,,,,,1,,,1,,,,,,,,,1,,,1,,,,1,,,,,1,,,,1,,,,,1,,,,1,,,,,,,1,,,,,,1,,,,,1,,,,,,1,,,,,1,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,1,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,`)};
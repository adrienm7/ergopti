function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`fr_zola_germinal`]={"chars":layoutAnalysisCorpusTable([`0123456789 easitnrulod,cmpév'.fghbq-àxèjêyMC!LEDI;zçâAP?:ÉJSOûBVTùôîNUHQRGZFÇkï«»w*ë/Y_"KWX`],`-4,-8,10,1,-4,2,-2,3,-7,5,-154121,39061,47493,6511,3336,63,2621,3274,2787,2066,8977,9279,7228,53,2198,1259,4271,1118,1954,683,1374,283,68,410,37,2911,1242,362,433,224,674,70,121,190,8,82,131,295,10,62,53,17,36,20,41,7,139,28,97,6,42,13,8,3,2,32,17,14,17,30,5,2,3,148,12,6,50,2,26,7,,7,10,,2,1,,1,,1,`),"bigrams":layoutAnalysisCorpusTable([`111122444556788888es,t  aeeldnir o  olanaueintq e riisei .rm  ateulutc s  apcusnuvolrucsounetas it  riv aem hpoeàd r'télsahpdgsu lrpavnn'ndmmltrsdulf xmpdé s récbsuuaavma' nfètrige-'edebrcnbfnt .'bénêéMghocelmtou d au!nf'tafIi ;ibgipténrjjcdicrrsuvpLii nf belsçrreuaérooéiènEf ucf ogsÉiépagylyrai?uhmênpoezecmmc aixnjpslyMéD gro-éceC duCiùé gr's gaL:heâeuhijmEJaUptuQt  ânC-ôO roevaeuéàE-CHbdé éACue Vèbs n oléépî'puT jinse-asDlûeNchréAognruè-l -PBf iirxlPbtuo-P-ASySè-a!-Mgv-DRcjoustLalp DmzZbEnr'mp'-xcîà-xAûntnâçê-clPstxOr--dté GxSe-rRipqpç--éiNLdnVoyDrtûDxè-P Sbteh-louèBLènrsêx-J-Cnx-PTuBfzz-lrtÇyLyêc'Bnuezalldgv-JVilar?TDFOmà'fâô-LPTghhnûAfgoêEJchrvahâ BPnrzfiglréépux-J-Rddfgn-egkzâ VcmBNATclmsIRluyISeex--ACbloré HMlxÉ 'GLagué--fôFOammr'CHSacipzèè'--AFagszDxâèîMNTddsuà-AFNabdhhils-Mdmsuxé -MbbdfnoooyàîôAELRTaekop»é clmnoprt''-EFGaeghkoruy»âéïôAIIdmouwxyÉï !-AbnpuvvxyÉééù-AASVcotyïïû*-0FGHNOVbccfilmopqrvwyy«Éô  ''-19BEFHJLMPRTVYbbbbdffgghhklloorssuwxyyz«Éàêû  '-..//:ABCFKSTTZbggghhiikkllmnqqrsstuvwxyyyz«««»Éàééëëû    "*----...3456689?ABCEEFGGHIIINOOPRRRSSSVVWXZ___abbcdddddeefffghhiikkkllmmmmnnnnnppqrrssssttttuvxzz««««««««««»ââççèèëëïïïïïù`,`367805468090624589    dlisneettesupcnan  rreeeueua lse,n  aetmratilnror,qfuaheassai i esrtdm,vonrivbo eislaueom. aàsaot'ilae'etxgutrtoacenimiité.u'oaé olé juoreao'vlgcipméhoorsdorv-iaocl,rgriiéM.uas,tcaaoliisb.saCrLpp 'eoubfldE ,engu-puuoe  èu.mqcriemvIfrDizééaènp,dgcctrcsétuPdllyyucta,pho àagqx fium.épx fcêétA,q,qusp,eoneÉélùcb';'Ssmeb vJlêh!çiya ugt!gééaèlefn hjuêBOcvaitnVbb-éîb.l,ntoeu,jTflhédHové;RçUe..dttyèboNàfl-?m.?ièt:oé!vmugt!pqtCâQAuoéê-.ç.qiê:ofdal oéacE-.e. uv'aô'd!è!'çtêGa -assrqà'hêMpsn-Tahl-ôèlocO,go:è-uûNêè;aZrieoVâépâ ,uJQq!éu.?aûsu;ârétnBeFiâ'hâDmq-maobz!ûvcp'béêehluèr eiLdô?adyonèÉéjyû,jhzûêêPui?b:f.rèah,.AânlSéris r; vsmvlhaâè:èeôbÇihh-a,zâc?ou.?éIoFi-îû,:nçèiogke!âe'pa?y.mneê;tIujq!Hotrt;hhiâoi?;c«Iai?gz;Rf.moùénsyâii'ï.;û!dgHÇÉsi!.â.o?mlceih!hf:?qieezb;yê:!yuêmûhê:!1séèîâêâ kî-!mnnuàoeoâeïç :wkûyxj!zyElamru;yhm êîhr,i?odmVm?ôoâah,geô»Uc y;ëâîqèv-h,ydrcI-!îxqsm*j,leaar'j;qèâp?,ô,»'w.mApp8zOôYe,lfuuéâuéuêr ,.mû:;î-înta-:.awr»ïiunâèOl;qcK_èZbf/g/bêôéam'âon!:;klju,éfôîb;sxdl»çô:»glp?Vbc.m:âé:s,"*2XL418Gg?Q» ,  *,-»yuRrxâoêy,Scu-Cè.hêOté,êeVu,Llkdy»dgjvyB»!-??,.h»:;okv!:;tk»îôû:î-jkbgjî"_lzîyè;uLMafglnpsé;fvàâpq ,cdfrv.`],`-1,-1,,-1,2,,-1,1,,,,-1,,1,,-1,1,-2,-33253,11441,1889,172,646,988,189,1271,635,363,1933,344,559,37,1170,114,1275,522,103,257,212,906,123,121,37,164,52,60,52,37,511,50,11,29,134,132,232,118,590,5,11,104,69,117,91,119,191,60,21,49,84,85,12,46,1,44,15,55,69,12,37,175,10,81,26,43,5,72,13,159,30,63,25,7,44,40,29,26,4,24,11,40,4,35,107,69,117,,31,78,,134,9,62,16,25,173,6,85,39,19,24,8,33,24,73,36,33,27,2,14,8,18,40,16,2,58,3,60,1,5,29,72,43,12,33,5,33,8,24,12,13,2,3,8,4,4,3,15,23,13,,26,27,18,24,1,42,16,10,2,4,5,31,23,13,29,16,9,2,7,24,10,12,17,6,3,11,10,25,12,5,18,4,5,1,16,11,4,26,2,14,5,29,8,34,,13,5,7,1,3,17,8,15,21,12,7,,31,7,3,3,10,10,20,12,19,6,3,13,7,3,6,17,1,5,11,3,1,2,5,13,3,4,18,9,6,,11,9,5,9,2,4,,9,8,7,3,1,1,1,1,10,9,1,6,1,7,15,1,6,8,3,3,7,2,6,4,9,1,25,4,2,,,3,2,11,7,4,,3,9,8,4,,1,,4,,11,14,4,2,1,1,4,12,,2,1,3,1,2,12,4,9,1,2,1,1,1,2,14,5,2,,10,3,2,1,1,1,2,,,1,1,4,1,4,,2,2,2,1,,1,1,4,1,3,4,7,2,1,,,2,2,2,,2,4,,1,2,,6,4,,1,2,2,1,2,5,1,2,1,1,1,3,,1,4,1,1,1,4,1,1,4,2,1,4,,1,1,1,,4,1,1,1,1,1,1,4,,1,1,,3,1,1,4,1,,1,,5,2,2,1,,1,,,2,1,,1,1,1,3,,4,,,2,2,3,,2,,1,5,,1,,2,2,1,1,3,,,2,2,4,,1,3,2,,1,,3,,2,,,,,1,,,,1,,1,1,,1,1,,1,1,,,,2,,2,,2,1,,,1,,,1,,1,1,1,1,,1,,1,,,,1,1,,1,,,,1,,1,,,,,1,,,3,1,3,,1,,,,1,,1,,,1,1,1,,,1,,,3,,,1,2,,,1,,1,,,,1,,1,,,,,1,,,1,,,1,1,1,,1,,,,1,,,,1,,,,1,,,,1,1,1,1,,1,1,1,,,2,1,1,,,1,,,1,,,,,1,,1,,1,,,,,1,,,,1,,,,,,,,,1,,,,,1,,,,,,1,,,1,,,,,,1,1,1,,,1,,1,,,1,,1,,,,,,,1,1,,,,,1,,,,1,,1,,,,,,1,,,,,1,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`11114788888 eai edenl .ll nseieltat sqre t t dio oe,uaev nee   estu mausa ueea  , r i rtuoréc pe,mu tqeicqlt,d nss eoisoen oeemupp,eis sèreset c aa   n aucrte  oe,d r ii's ,sctc osarosu,aseremie,note t si'rsatlnisu et enor r l o aav ehdelsa'satt lui f ttiet ee  n àeléss eatnduioettouv  psnlivbtaisnamsas,tus Ibns c ja'vad iovttihadant  nnni nunev nolrr iel,m.au  ie,nqrsardoeorrureopulisdmaaauaigrempéupcacn dneo 'uasdatMep.êaauè't ll gsÉnpdeis  nsstrhmét lat;panr eiprel,ura'eêsMad liseraruulnhuenbe,f,abuprlé   hosaeiosiuêlpstu mr'acnnnu   gsnetseerc dfvaanepuéob n,sunl'jsou  nrairru E l ioaaexruoplru,eresirhlsuufmnlnsuii afnumn bi  cioet ttenr metloelà h' eau tr sgo  accouilnnstmst aavmrgt bir gmfiroenoéi cnudmue nEprirt ogeindgru rstei Liegrmailtaggfr ciuver lu ps-stcmdeàLjnrt rlvmpébty arr'apv pé-almnafginrOlâgiltyçald cdoaeébrrschCLefisuceprxéluàfrs,any édstébmvrr   ortabodhsubdgirràCinnpéfsafu  Caru bfinprorabdem iu'Mllr enruuv   hnaiaeilns ,fiams cderuaechlnseneefjarru mr ,suvébenoimort 'tCaeirrçé   Emnrt  'aiopruéaceraiv cesuHde  aap'hsabcnnositclrrsérv,JdlnefrTnasuhilmpsedr bcefjo egjlrrublchlsu  cpéatà'iost alruéoosuabiilrtéé  hmtuélorstu cfntu -detPillnns afgppvîrstèLaaalvamru cnnu cfrxàdeeiinoafrt Aanoéellové 'defilnvy duxcimnouvacens dhlnééUdlluvdit'eenopttuabi em   p imnrvfnruvx 'IaahinntuuuUrrtéanoo Miorrx acels -Qfhhnru'Demox -fiiosv-nruu bequ  !,ilnruàMcforsccdiitCfno,Dalnéainnoepé ;ginpvè -ccegimnotv -ddfho Zadmnru'ERacinpsaeoppsttuu -Pegiiloostûabccginnprs Caaehijmpx 'Bcillmmsuué EJceeglps aaeils!'ainuvDccdfio -Vaccelrté ''ehnoryà  ',degnséê'-dhiilmnrrrrtuéemntz stxç iu'--Aaabddiprrrvx-accceinnrt Deeptéô  -GOegiilprtttéù,ainnrt aabcdefhlorx  -blnorttujjnpruénrruuu'deeelmnrsty '-egghlmnorrrsué-deefghirtuxé!-aaeffhiimmorrstééê --.Ndehlorrrru  Paeiilmnprsuuuxù ',eirrttuuacddgiinopprttuàéacfpéSaddgprssuuMmnopuvéAfgiilpsuu   ;Pceefggmmmnoprsvè'Naaacdehmmnnçèéé-ccdfoortuz adilnprrtàéé    DEQaaadeemoorsuvâèé'-Cccghjossstuuèé'-eeeeiilnootâé   ,-Nacccdeghhlnnqsssuébdeeghijmpruuvé ';ahlnoorré -acceeiinooopsuuu  CCacdeeghmnooprrssuuuuu ?Lgluàéaacceflnnnorrtuèé --Teeinooopssttuéé   ceghlmnpruà  '--LSbciiiilllnorrrrrtuuxy RVaddfghimmorsuàéé     DLPaabeefioorrtxàééôSabceeeeegilmnnstvvé  -abcdllmooorrtuuàéé 'BaaaafhilllmmootuvvÇé   'DSaacdeeeghilmmnnnpssuxé  'Qccddddginprrtuvzàé!'Aaaaccdeeillnnrstzzè   aaaaeegghinoprrrvà  ''Maacdgghiiilllnrttuyzâçéééé   !-Dabbdegghhlrrrrrssttxâé!''?aaadeeggiijllnprsuvvéé':ADabddeffgiimmpstuvîû   !JJOaccehiillnnnoprruxàçô  !-Daacddeefflmmnnooorrsttyé   !-DSVaddllnoooprtuâéô  ''?aaabcdffgilmnnprsssuvxzû !-aabceegghlnnnnprrrrsstuxâô  !'-BPSddeehiilnpprrruuuéé -?BCJLPacceeeefhilmmnnooorsttuuèéê  -?Haccddiimnpprrrsuuvvxçéé    -BMTaaaahilmmmmnnnooppsssttttuxzâéé   !'FPbcccddfglmnnorrtuuuvvvxxî,--ETaaabbcceeeefiiijllmnnnopprrtuyéé     --?NSeeiiiilnoouuvâéê  !-Babccdfffffhhilnnoooprtt  !!--::?Aaaacccdeeeghllnnnnnnnoprrrtuuuyz   !--.ALacddeeggghkmnooprrrrsttuzéé  ',-:CLadddeegiiiiimnnnnooprrstuuuxxéêêî   ',---:Aaabeeeeggiiiimoorrsstttuuvyyààéêù   !,,---;ALPaabccdeefggghillmnnnnooorsssstuvyéé    '-;AVaabbbccccddeegiiiiilllllmmnooprrsssuvxxéê  '--RSaaaabeeeefggijllooprrrrssuxxyyéêû  !'--:AEISVaacddeeegghiiiiilnnnnooopppqsstuuvxxzéééù!---BBDDDLPaabbbdddefffggiiiiiillllmmnnoooppprrrsttuuuvxxyÉàâ   !'-DPPacdddeghillllnnnnooprrrrsssuuvààââî    '--LLQaaacffijlllmnoprrrrssstuuxyyzzçèéééû    !''--?ACJaaaaaaaabbbbcceefhhiiiiijlllmmnnnnnoooopqrrsttttuuuuuxxxyyzzÉàçéé     -:;?EGOSaaabbccdddddeefilllmnnoopppprrrrrrtuuuuuuvxàèééêù   '',-----ACDEJLMVaabbcccddddeeeeffggghhhiiiiiiiijlllllmmmmnnnnnooopppprrssttuxyzààââêôû  !'-----;?CDHMQRRaaaaabcddeeeefffhhiiiiiijlmmmnnnnnnppppprrrrsssssttttuuuvyyzzèééêîùû !!'----;?HVaabcddddddeegiiiiiiillmmnnooopprrrrrsttttttuuuuuuuxyyzèééûû    ',--BLLPVaaaccddddeeeeffgghhiiiilmmnnnnnnooopppprrrrsssssttttuuuyçèééééé       '-----:?BBCDFJMTVaaaabbbbbcccccccddddeeffgghiiiillllmmmnnnnooooppppqrrrrrssssssstttuuuuuuuuuvvvvxxyyzâééê     ''',----:?CCHNPPaaaabbbbcddddeeeeffggghhiiiijmmnnnnnoopppqqrrrrrrsssssstttuuuuuvxxxyzzààâââçééû       !'',---::???AAFLNPVaaaaabccccccccdddeeefggghhiiiiijjlllmmnnoooopppqrrrrrsssssstttttuuuuuuuuuuxyzzààçéééééù  !!!''---::::AAAFLNRTaaabbbbbbbcdddeeefffffgghhhhhiiiiillllmmmmmnnooooooopppppprrrrsssssstuvvvxxxxxyzzzààéééééêôô    !!'',--;???AAAAACDDDELMTTTVVaaaaaaaabbbbcccccddddeeeeeffgggggiiiiiillllmmmmmmnnnnnnnooooooopppppprrrrrrrrrrrssssstttttuuuuuuuvvvxxxyyy»ààââééééééééééêïôùùûûû         !!''',------???ACDEFFGINTVaaaaaaaaaabbccccdddeeeeeeeeeggghhiiiiiiijlllmmmnnnnnoppppppprrrrrssssstttttuuuuuuuuuuuuvvvvvxxxxyzÉàâèééééêêîù           !!!!''--------;?????AAACCDFFLNNPRVaaaaaaaaaabbccccccccccdddddeeeeffggggghhhhiiiiiiiiiiijjklllmmmmnnnnnnnnnnnnooooooopprrrrrrrrrrrsstttuuuuuuuuuuuvvvxxxxxyyyyzzzàààèééééêôùûû            !!!!!',,-------:;??AACCCDLMMRRSSSTTVVaaaaaaaaaabbbbbbbcccdddeeeeeefffgggggggghhhhhhhhhiiiiiklllllllmmmmmnnnnnnnnooooooooopppppqrrrrrrrrrrssssssssttttttuuuuuuuuuuvvxxxxyyzzzÉèééééééêîîïùùùûû           !''''',,-------------.:;???AABCCDDDFHMMMMPPRSSTVVVaaaaaaaaaaaaaaaabbbbbbbbccccccccccccddddddddeeeeeeeeeeeffffffggggggggghhhhhhiiiiiiiiiiiiijjllllllmmmmmmmmmnnnnnnoooooooooooooooopppqqrrrrrrrrrrrrrssssssssssssssssttttttttuuuuuuuuuuuuuuuvvvvvwxxxxxxxxxxyyzzzààààâçéééééééééêêîîïôôùùûû                      !!!'''''',,---------------018::;?????AAAABBCDEEEEFFIJJLLLMMMNNRRRRSSTTVVaaaaaaaaaabbbbbbbbccccccccccccdddddddddddeeeeeeeeeeeeeeeeeeeffffffffggggggggggggggggghhhhhhhhiiiiiiiiiiiiiijjklllllmmmmmmmmnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooopppppppppqqqrrrrrrrrrrrrrrrrrrssssssssssttttttttttttuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvwxxxxxxxyyyyyyzzzz«ÇÉÉÉààâçéééééééêîîïôôùùùûûûûû                             !!'''''''*,,,---------------------------..//69::::::::;;???AAAAABBBCCCCDDDEGGGGHHHHHIJJKLLLLMMMMNOOOPPPPRRRSSSSSSTTTTTVVVVZaaaaaaaaaaaaaaaaaaabbbbbbbbbbcccccccccccccccccccccddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeffffffffffffggggggggggggghhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiijjjkkkllllllllllllllllllmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooopppppppppppppqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssstttttttttttttttttuuuuuuuuuuuuuuuuuvvvvwwwwxxxyyyyyyyyyyyzzzzz«««»»»Éààââççççççèèèèéééééééééééééééééééêêêëîïïôôôôùùùûûûûûû                                                                     "''''''''''''**,,,------------------------------------.......1122344445556689:::::::::;;;;?????AAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBCCCCCCCCCCDDDDDDDDDEEEEEEEEFFFFFFFFGGGGHHHHHIIIIIIIIJJJJJJJLLLLLLLLMMMMMNNNNNNNOOOOOOOOPPPPPPPPPPPRRRRRRRRSSSSSSSSSTTTTTTTTTTTVVVVVVVWXYYYZ___aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbccccccccccccccccccccccccccccccdddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffffffffffffffffggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjjkkkkkkkklllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnooooooooooooooooooooooooooooooooooooooooooopppppppppppppppppppqqqqqqrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssssssssssssstttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvwxxxxxxxxxxxxxxxxxyyyyyyyyyyyyyyyyyyyyzzzzzzzzzz««««««««««««««»»»»»»»ÉÉÉàààààààââââââââââçççççèèééééééééééééééééééééêêêêëëîîîîîïïïïïïôôôôôôôùùùùùùùùûûûûûûûûûû`,`78884624558dsitlne,tel aeqe, e l n,p ue sac ueluenu ri ais tesàr rnreieevlnlnnds peasaaesu thmas mic u.lhuao act  tunnsumttmn exao  r sore a  nednidsvnputoetsmpu  ud,fsou.c  oeopnossier ss   att ,re f daeéa vruarurl  b  iiéovenndguoere's'  iaiergsiesan elr tnamctv neee Mnridot,nvi u'ef l cunel  nq ne l   iirlot  ojo eerrIsuo.ssetii abteode  ld ao ra ibncl i.r,lfts tue' oammroetsuirv sseo urs èrriar rue edr'trnmevtticéaro.tn  sa geeLa tdee    h    roa,iror  eqctinnra o  è ormtaher'len.mecs earztoi i lr laes Epasep qmegat atef êia e eivfjbe gmi mutroeoi ,n oieuif' 'la ae ndaheéd e e tbietrbrm,tenee   retud a, eioo i '' tÉvi xi al télscrea sv ghou 'lu  aaec;c'ea ç eip mahùrsa seuis osurbietyrnsMeeerey  uexjhqeea cmsleeeciluetne'uisltoê taatgembrs'ogrardvrtjame 'ajloi -ipér eu.aeg aeir r-a créi rrDsrc  u londéonicnr h atiémeouuapeeitreaesenosallt p   loi  deaci ocepodêcetncoreiset a,rlio,'v'facfama egorieCaorcoeiaraéaoJnrao oanliartiOUcefunmn eçib obleca  n tlfuao ec psueb épCbé  ;ricarss prurHeuhrp  aajEaytpsrtLcéinron'sm' ouvome éteéu Ciriyettohotu'era aiésee eé ournoefi e àpè!uaéfoomlesCnna dnraur!ea Cata na atei tlaeqtrussîrcmééertméea .térdesaVif éeQ-e!aunlàdui pfeeéitsa vebtueaye sê'gueEeam  rbrmteiifléDll lsn'lurcda'luaqoea ep a pgmbeuernop'oaoggniao ie ia.r'ieaép ênisbThrpaaecdaecmii aelppa 'l goxnbès nsruaovnau bdisâseduiaouu hitep P-aloiae-grlrAl?uePg. s.!   .ôei iair ca'agt e-lgvtéaiunp.n rs  etgt czonèfu aBmoéuiy araèuosanaua aepr tiéi-amrbeisrcm itcitsi uocaiaq?je btivàpp cêocg èaoè'i Pseutxllail .:li. oneéiia tiaggolosorvéd gAaotiimée Roà éuretbci- oegài  iiso nraiu muô ov ne-êh niaume ile.vç,alnsssûrS'flêeetMZ-ru o  uataiip   d nluSgsau'lfeoutpGN-uielt;rs'udettlcdd!'réunoui qnp  Datpnéoéavm eiit Qébtrluso p q N pifialèbpbrvia bti-c éu a rmmoor Lolx.dgéceaé  x  Dé nesu-a pca'iaelvuotéièl tgaelvoi'anieeilpamtc,éarureasosp lEpt acdxaoéaiutli :anionuîuéruaaanacnp-eiollû;!i-b éti?â ié dg ARsunu lmertolla'aétm a-eeléâos-euimtbsaC cuunra cqilvNPS -otaiuèhlué'vèuaittnouxxaalàirêmpésda  éiumraersMnaelnstêbpyiûcrrLteétae p aisdpppçci-ddpèa uaii tcuah addfulateévfé-bu v-efntoaeiéacngnér ieièii s-rvhAmyirafrèéatéanesçéé ir dVéol ééeaeaétpo   aChhtéeolgrrnnurluos   bmteyâo -lsvuxeoao ieuppsOcée auufrugè lp fgheécnuylé   o'inuelioan PSoeafniupuûiinsmp'tépoém mLshuos aesabtubeaiee b elctyééész azagiaé itbéécdjs raêo!oyi aei BDaoasvcéita ftbems..acé,tu cdgggl Veulsoritaé  eiéécu:t td aé.rrt.sslomnaiueuaucaêlmÉ uè leoufiu-npéhéevinlBJd 'uhlei!e cehccéeéovt  atLP -écntéûluaâa,efglmngppeâésDap Jeoaciiuè;brsauaénpleooé  mseéiiiéoeécreôapucèt lo Beroâcremea jrtseouu'aic btAÇ hAaha ilm nvutaa di evrto- reaéavrudlpruonomégvdstde ?grclvOiT e hi imèuéeédiâcnsao aglacfvEioiggrsrg 'imoatznsht té ouâl atclLPi oaeé il  ,u e-drbé'flreoéain -Ehrbrusutu-anseastaoàéansnardétno f   cv-O oe--abbxiunrlrutdtVf -oié ciiiorûauéaftgppé  'Pn  Cp   v mvituadfruoiiacehooèié!vçtegs   Tl IM  'dseî ttuuèiodittaacse t ofpBJa L e'h'ai gt?admmpcgilcvuciiurty  jtttaero Eht lbii -cl,è lrzént:i!-auu gées - l Tdk   ACp  'erté oufureiâer ta.czénnst-aaeegiefuFRoéoC pomnael arè-udslcfgrs'aiuêuéinppfu  tpa-cnvBrhDTéunuuçodnqxeospoiécpêeesâ uc-é o ntJg oEo tnnaolsieè -fiéienstxé:aceilrouu ms-atoet apv  -Jvariiéeihiisu  rçiiéaiaegmoé ;âébpglbcraoo-aoeiu;giaacac.gDSi él'arg!aeidget eluadeégsiaiuu 'csxi -ltnACNahHniuugnsliépa'atésbu?gstaouurt;aé -ac ;brGJLt AIBL  eofnpttuuéatué hvxsiô.adgruaeoeâ-eistpptut  i   es?cimé aist  t abvBfmop-   naù' flei?caeeiévz raeeieémn .tû csuéêu drtxyae d.pt AMTao -FThÇuhen'aailseéceèorsujlrrsueréeéô;defnprx''acey.bué cgirllp irusâ â-er a   ctnmros uAPSVh  reiiuii  lsîo  éfnnzloéou -csèéaèeoê -cost   pâ bev ccei-hiuensé    l fnc tâ  â-DSÉ  oodleé  'eeé cé efnoxéosiénsbitatcnuéêé  !iis'ciirxé-  !seslrHStua Jqe'eoedfu s';su?lruioorei -ltèioeiisuufmt aèéafmraaeeu aoubdx us fggoAEFToséoBDTmu  eoieeoêhi.bdraabeu.eehotè ehifl a.oaagns'?màméû --echlu iluubgiuu-?cipué -eabegijszêaeuéaias t stFOORiAoé MPVV  aoeieibclruèéîi  eâ acf.aeiéoudnstuee'euâénî il   -hhyâ-afipé rédlnrxo!?i-   ?lmtuemr MNfmrs ié ACT     iso'erecglstu  cioootamr pâa euué-enpé'àetu'buéhikphuçu bdlsisuyèéhorsè abelprvvé-é -  a  ivv      eéFct     uvi''ea:mpaaarsuée is -neruééaâeiuéébdfxècgià aemèaxcjlnruvaisuèéoszè  '-eha:eié  aci      gjnortnt CFH  hl Ra      uuuaaeouoéeorai;?iinpyïeuââcouéé  'a-ffltrêaeiséaaloré!muy'iisyé'ilnruudirsuêû ehiio      gèîôô -eot --hu dfhnppaei .e  é, !ci :abeegmputot   ttEVeimorwé  HiÉ OOefnv    héhoruI'ai !fglnppsteu  eh ou-bdfnrxyçhiteê fllmséaguéepôcjouzc  !hruédgintaeioéessyé.agiilmpttyâaeoru-aeps.g ggbdislmt   AADFGLNhô   »ai-DENSUfl        saeiaià'oraa  ?bbdhruulu   eiiikot!iièécjrv l  eiueièê !elmoptxxé'ee hâbbnu  !-aadfgijécddgmnr;u  aacefotty --ir !efflmostzrâé chqt ,tè-.i  .g   ttt rt AIMRTorÉÉâé     a  ACDJNPT    chehoooaeoocioaiaa  fillprrzaooruéêhit.éé  --biael  anosuéaiiioruuyadrvz '.celâû nuâé dfhisué bbcrsuïù   ot  cdloottuuceoopuéé-?iuué    bdeepxoé --p x -ivs !bhlmvmnq  , m   AFNSaev« AEHHi  DFLMPPRcehlst       maai''iaoaaeialeaao'ae !-ccdmnnooprsuïijloooté     ioqtuué   'aeiu  -dlmnttuuilsèéé ilnoooééiiooéô-:bbefflprrvâau'aeiiûabenpssuâadnqtu,bccffgllmmsttuïeiô , !aiostuv»ééô    --aiiiiopuéû'aioèééî aaabdfimnppstx'iouîa   !ceiipéas  e    tu eloossvvltttedp   r     118ABEFHJMRaabgpt   AEOaâô  -AAIJLRSYbdfpss,e9         dnraorafmmslumuéaâéeouaoeeuéeooêar  npprsstu,aemuééû !-;aahhituu !-?aiiorsu ----acghnorsssttuv  iouéêî     -aeeiiiiottîemmntuèé   -cfgnpsxzèéuue '-cé ?abbppu   ?aaeegghiiorrsttyé!ccfggilooprsuuuvyy hiiltuué  u  bcccddglloprsuwé  -afiirtt  aeortèéééô   '''-abbddlmprrrsssxïaaeiiuuéêi -:etué .aarâ -aèOalpt ;to  ?acetqmnstt       c    11ACEKSTVVZafhknuuvwz«««É  AIhuÉèé*   -ABDDELLLPPRRSVdefjjnpptyyÉbf/g0,       /      imnnilêaooôiuumaeeraeioum''a'eàéaeoéenrulrréaeéaaiimoaeruâaaioo    .cdgiloprrvyyzz .aeiiinsé       -ehhklloosssuè '-aiimoîû    -abcdgglllmnnnprsttuuvxz     .;aeiré   :;aeemnntu aiiklyyéééé   -acccdddfjmmnprrsuèoàà,aé ':eeoopsssttuàèéô  aaeinppsuéî       '-abcdfgggiiiiiloqrssuvvyçèéé acfglmnnpqrrsst     eeilrtué  ;    !-cdegllmppstuvèééééééê  !'---aacdehlmtttuuuuyé   ----hhhiotuyéé '-bffgllmotxzçëëaeîô:aww  é aaglmmpsss    eAAb  .m  mtaaaauuggss      ---acdiorrssâlttsmesdmnt       ,l        "*12AAABEEFFGGHIIIILMOORSTTTX__aaabdeghnnotttvz««««««««««ÉââçLAAAAEHaaaoÉé*4   -8ABEFGHHHLNPPPSTVZZbccddfgllmnppsty  ..?Q»3605 ,468 09 *,-                       bbcddhhimnnnprruuvvyaaeilorrruéRhioorrrré'aeeooééénnrssuuxeilorâééaouêaaouy,IScmmnn'aaaeou''aeeiààaaiié''''aiu-ChrruuùaeeilooorèéaaeeehéêOaeeiooté''aahhiiorr,IaaaiêeV   u,Ll   --cdddfiijklllmnnnnrrrrrttttvvvzzzïïïïï    aabdeeiiisuuyâé      aehhiiiklooooorssttt»âéé  '''-:adeeghhijorsuuuvyû      !---.Babcjlmnoppstvxyz»         !-.?aaaaefiiilrssuâééééé   !?aaehiinosuuuuuèèéé  ,.aaeiiimmoorruuuyyyyââèèéé       --?aaaccdefffhlmmmoprrrrsssttvvxxxz»é'aooà   :;aeo ''?aacffgiiklmmppssstuuuvyàèèèèééééé        !''':;abeeiiiinoooptuy     !-cddfgiijklnoooqstuuuvy»ççèèéééîôû    .acddfgiikllmmmmnnopppppprrrrssssttuvïù  :aaaaaehipssssèéî   -ss    ---?aaabcddffiiijkmnoppsstuuvxxyééûû        ----aaabcghjmooptuy»»»èèéééî   '''---_aaehiiloouuuz»»èéîô    --?bbccccdddeffggggjlllmmnnnnprttvvyëëîaeiooruuyééa    ----aehiptt»è       aadnnnrrrrrsé   !;?eeiuLMVVaccfglnpsé      ;ptv    !:?cflmmnnttvaauàâpq   !?aaaddehiiimopéélntt ,mttttcdefrvddllmtt       .    llrrrt`,`62456004095e t et    a  su  dnledt ade seiolns rn rl ecil p to  leeens  a' l s'adosu vi  slaear,ee ep' laiiuinhescoxteete,rmdt  susfep'nenrimse udnauoee  u,etorvec é asnn aaanrmlnu  rsspsavdai,tq tnnoeonrtneeaii reuqaobdsetuiuosietilruu.ampl r,or suii'csssqecuirrela, rqan eane daoàliriEufestneufsuacsblrttt é ustLreucncdelapu  ,rislsnra,ue Icergnnpsnssa  aon.t oeesuaa.édiippenmr, neaseiunlxrsmrailnodaitts aai,,eseteth iar egsd vramrerviirvàluColgniemr norameuuoens,ivjnmpsvnie herieenf athenur, .nnànreecas. Dtuis,phubmnnraiamfMmnirnmseruoi éebthiliiumneb aéilsceraneanlu ogelarpedce,A eeu.dlim ascnncmjtuiieuu àl,riennaesétolt,sriaaucaih..pf,efeertboesdcrnl' cos aaiatiPero ntrb,u lévù,sert,a auqos,m,pauvf, uiut,lsoêiltg,hriin,g.eeaqà rtisc aarelcoiinolaaao-olarSéiaeiljieacns s  lepmueèluciOeasnMéie aegergauaéep thearea hssu,ujrnoavriastscrql,mai,daflpacevnuunirynhslyetuxê.emer   -ft eiès éaeigorlbntmomgvrers.hnlxdmseiueidrnyicu rti,snnizavapeevaoléil tesldiàaoflvué.thuptuot e'aeUb tnlnmeepeiiiemralrcqpiàlte,otoralc cmseuiiéMm,elèloeinbdTagbe vrriéné isèspgo ,iifajci,oiumflbmr,sr nmglrloet hviméia.ite igro iuslgubiutgiitfurogottihp vuieép,tn oec cotonaqemuA. bi.i senJel.srtr.ujevaactqaumateéiun.cimdaedeublmeasio,iieuhé,arrphqsiurlnQn cltrteladrcémèorgmaoeectvdpqsc.végll,sCtdmoeouuefn. , niavvpbxsirqnyioei. ov.pq.gqmurfîsaual!cufeacmsateoeor suCu,lev Euêirui o.iu.g.  vat tu,rsndoferel tÉstoloett e,r imééodsrl-uu-uétlbégoêrfrseNcu rtl.t sluvl éoD tt,etemêle;èiatdsum .ldnia èyu ' jiéni tofôtnorvrstrà-eat iapautrâu  .q.crnd nonsexmenràrteéisuCrlluseticrmab Mt!itoohdOin.u-tjf bornolcsel'ptbnumiaNt!qitvrminci, oa terpauléoauoci.é.aTéiCrbémn.slqéiheiàuedaielréui.pdslroMtgzlo uiaroaé-asrs agpigivbd éaMeasuténugdo bdqboaupoeiiiqthleudohagotlocéêséegpàaadViHgeçbmauéfyéV'uga are,,msqà-hl'lççleeêcgétbingiàixlefèruqéugtoeudêtoè;zèoaro:c esé eo èm,oV sâéprrstrn îèe-uni remna.nsgçmgugi,eiuJvtséot  rvéaltc lé,nriuÉ éé feLmmbermaéqor  ecnQlpoetiatlscitr. 'Be.p!sduiuéeiéoeCDu d psoer uebécmé.ètsciyca,dêvaieoèmtPsr èpb!eûaçcm,ocrtieérrelqu'tcsilRed r!erasuhxdir,rgdinaeMii-fuLta,osdlua rigLa Vomloçembi . uaiabuPslvnqdocbêruhod ûpfom ,e,boaaodtçéptiaqu.lrrugt nrrcjvunéiéânpruéço!êméèagcêlgeeeuetiHme-éi,zbçtMgz rétuogussesfréirLépeeiâfbuofsoejgàga v.-tln éBlibnné atafttlz,aioô,lgrégiyce'c erh,ir! e?m.m frmuzruédem:,uqicogtrdreâlvéro?Jounp yosjy-cnrégmdaée e pol:u-eo..,o  itqaeeéêéEougétmgfesrbgzl,mif uqeajfg.qé, ?qoûi?r  ;t,ctutiotlssàoziiéxècfé e,!éraéé'ûlas!ha,.fgt;elésiediéran oerPjl-av ieçcv iesta!éee;ceaudhse nna,mnv ln,lc.seeeûssv Éopl garsc!sua.lsieirreacearfmbu;metyDui;.:vdryevujl,hanalri o subvécê vh.muiooufSeûpmnsiâteéobicjsédaauiiopJ muhéeuruciBèsma,vnrc ééna,écré.lejââêteieaopiaaqe-ulîuehéraGupÉypt,viaeoéhcteuu céiac éimBéêrue so.t,sseLBn ornncvovc .ucl-;uc.c,oéaqu'aisntaHRÇééIhEmslptoued,-ébceruéiûiFu,epavgélétttepuoeahnMParéaoeocoIaRurpueloo!rimortaeesr.s aaénn!rpFrè loGcai,-nG.salrld-!a -rééaHoénéêaadPaisiiÉgfZr- -  bu!,oeeilizfavsanoe i yaâùBhaodlsxèytr. ràéiorq, f.mqméhirn bhmeeuîiqJZ aèslensocet,sgèlntnrham.?aa?itrl,r;zl zlnaimmcocrié,  êtvèspc aéoitm!Auérmlp,;péoaçêè.,tueaeôiiigrejqoyiluésy elèrtitjçilClcmcptveeuâvdsnetctiyé-rarÉvrq,rmo?oac dri? btrsceèo,usmemliaspH'iturssuo!bnorfjiusè,mrgzi.m,j t.ihrataçpcpl.b:fn r!hni o eèugCbeuueg -dcar!?o?èxu.!cr.lfdmnÉêr?;aJdioévr'hôeolcirééue plI.ét;éb a;!mebt-! gstm?lb leaoiôàvnoerqnia.l.émpruefimôèe,vm.b,é;pfcy!cMnbc?ouozimÉxBBDx; rdurBmgtenvaCdiriéâdûRsllss iéièus i,!;ènr!d!ç:fo:.s:l étCu? .m,i,;ô!ép Re.l,dpiiéiDÇaouatehteilcc!,tè?rcô..og:? g;âr-,t s!,ric-eâbaqt êa,êa.vecy,séagucDtd:!àubPÉeéaa,epbstaaaedLèrproceDVbqcsvqde-é.uyeleihumdviclqlyêècpèbcgutêabéLloodQéb?-d-sséRqenoéhvagILgÉuiciCnlotfsnpyct,Niaç; ;s.sq.cfè-ecé,oao,olcSZ.,a!Éapè:?,Ctv ,;ue o'hsyNoulhnlrhobq.A -l.âpbdqtêichl?!t,yvcm?yéin.fbtfuaou.d-?aNulseaec -funécihoahyrfiehinuparnvuymoe.bm,gvétl !;âû nv?éqlàhb l,:o-;É a?ilrRJl- !,mtoéyêiu.bpn.è.èydyT?-a;éce;et-t,.cèbas.ihuehùevlpmyeoeipPnuu rqî u-ersmgtu:tF,h  v!o.tcèçfôg;di?.ttztpcèahçdau-tuyavumRyg.è.bic  eCMaé ae,r:a.mêiêûhèçvnSuhaatMOqnsuo èusè;;è nçé.hkq,diéSltssâm tv?:ldé.xrgoèdmufeéieoèVéèé!éâjsc.ocê:mBgi:.ç?iè.l,clLh!jrsuécZcAThûqih'q«àçmjecéegn èé,qïéesaiéé!TC?iôy.szc?féboe.sétue,!eb?èc.ioe.jz;ocp!nc,j:etPkhd!a: -fcikllomgruijèourêse.liriDJéàReuoDNodp-cxmmbuxnlnièiv  !.xoooiécilgm,lCgHbq,.èèuts:l,d,r!t?. é,ségq!s.êféêomri-uohllamy qêDEJPRyogtdtHvyû,ThlmiP ,atrtt?èM.sfl. ê llo té!râuès.ninps,éuersypèaqOfirgHnùnaeeUivbip!raiIérnS ehyvsuc!.nCa:êrlmfârajhhaoema;nM.;té:rdiat: n.olqikhé aîdcânpè:pt!pvc-?rm.uu;?lôo?èet.!ûéshg,é..loéeâér;aietdpnsoiuàeêtQUg îcUal'onoaàSmnstMs-lutil-iron,Ni.euéuê!;âiBPfz!bè o. .ola,eéuaâce?gë:qvtê.-hèraè!:gya uon oeéBk.fps?éè.ag,aéuée  aLN:hoquî-;tSevdôN.zlsûbtp;aotnCeauad hrn nBS.lBJRhèruisvtnéoeiycvmdMPSVujAâsiéaerenqAçh runnumrsuaxiis -Zyl??s vè .bîèancr?r..hAEdhrz ,èfàtèg.bt. ,tqéasxso:èedH.oçâmtlottmâ;rol:lfdarévp!s,mqvqufBl!orû?è.éévbyhm;jq..!.;Toyêrs!?!:qgêcnrêiàdèi.É uauééatuaé peqrtclac-h'ANsseogEFoo'éeliotiuorDruVjutéhrthoxlm csdioncunllno.e.qun!fru,.::eaeècelirJMbràfsué .mbàçE.gl?QâS,;éq-;:?qi.rblp uybsïmogé d.pj ié:oéèé-lottmE-b.lm,uza. ,,lv!â,hè jrseuésâ,.c-h?q!ato G.o:ïtyyu,bqnEFRâcsoacpqtrtqtéy!tllttç.dlo!r:,auèè:qlb!.ngLuy.è.léis-,Pf,DFGVseClèmn-:èêéâ-.uaijml!efins8e9rlfuaéeu,îûîêyFHÇnmrhmtVêYdvmuuée oireei r,MjaJQTbÇvizrseorfmp-erplsncotsettlsspprrtgaFJu.ôwmu:? cne,.pcé.b .jntvs,fM.c :;zyu?qkBVan.si hn-eré:?;âfs clvltainrtfbiz,aèéf,.tceéir.t!LZÉs èlntâiag:di.Nyaiaa .,.!âfACM.:mfx-ia!nbhéfâî,; uè,iov-lp;.!:èïeâèré,gâ..cdgpâAHu -r:;,uè oèègijw«Dïo;?u!.AE-tbâèg!-?lCMÉAHyv:mé;é! ;f»è:uâue!d:,g;llqnFB réeeg :latéyrlu,oeoA ;ihé bè?èueèm!aMgradrêhGabj67mômamê'roéîyéèrtôwèOVcpyémmytcrd*T_ôZpê'èmoàâhuao'''seeoéaia ,lnrga, ACFLhmv/bjaféGdognbetslstartbgnrabretibyérAg,gn rfuzitaiénpmvlp,lecs aeccuttlGT«êb,èm-pûh:xè.èaos z;cfrfé,DLRSZgit-kl,éôfp!:ibdZOec!âett,1IKêsmu..mo!ctâ:;âifd!âzâêq?ejpvéf g ,,dbgl  v-bauâi qîpuaoptdilâCRyp.,-l;uâuo?uâuuèlrny;?  pMè ag ao!aiiè.:b;tctjç-.é,è.g?t1GJPw«Éhdïokè.!:;;?adpè,;ôms?uémogov1q. ap?byss,f?è;eijno;zfûôè,.ds FSZâ»n.-x  âèlé-âfoc!-;inéc8N»uRVy:q axooéhyâ .çémaGV«PatÉaiè:ïâyl:cRéfs.;a?âèsh»ia:sb;tt/l:wGç b,.ieepoeiéDiÉç! maCP iyçau-:;g,snr?eAENPgçcdluérnpuè!?to!? èsteeauLPfefit u*ghouàçéL*35bdyurxâéeouIScmâuCrhé'hâVLl.oïyyBèô.ôgzèîîiLMabfglpsémcnàebcruuy-ozgvr441G«G8rrueaaiuiuièéuâraularuéir'iauruae.1N?Q u   , o ,*,a,-d* 1GIJNPbÉéêFJLSBFgÉàJPRnobscor,umecxépdmdgioaklrgaoaeoca.recraiuérevmtdmbcvlvapsgrprnulecdlruenirrrg ,OiamduidlunurIusprs .gunscaoyêpcl8Ré,.fv,ystcânrsurtizcdvifv-giltdyupae piértmei I!.sot ,aest e'AEHcm;djvr:;eo:fvâ;?k»jkyâû-;?_uyâ,.udfqrvdlqàbhai!cbjoudm fqAEFjoÉ,d.ycmo;y ,.adû;»:?è larhÉàâôC ;ix»eoè-udâ;!-:ent28wz«ô»Pbg»o;lca?nèysô»»î e;,"ilmnqrtà v. .dîï.è.bâûê!;nm!-:;cmqu  cçt .dîc;.:;sâln;?Oç  :ïq.amai.eio!,î,dgslvqsmnADHIJPôdn.cmus»!f;?ei::;âdrgq»âgjîlââî;?èi,!onrt!ltw  .,uÉOô.;?haua:payièrê:eéu!qèa ;glmp:bdmonpqrsuàé hêô  qsac!?ajiepsîeqrFISZz»p;âîâ?hée uû pv-è»:;fî.;uâtv:?btttTnsv l;oèlè:» ;k!otîruk!.ltâè:;lè:;m»?ènac.Là !.dçî-è.è-:;?s!tbjàP ,ITwôbmp.!;jèè?î-e!;âu:îâqahbp";oî :n:hmt1AJQTVXôPSfp-;fo;réoo.sl?,n ,.mv!?lt1Fwhiopsu,;dfr?pe!floâa,.tbnm1HZzLp»dt,lséghof!a hoèa:fgos!:èé:hâîâîè ,t:g.,mî!r,:tsJRÉâHdpsi:otu u rChijnoumrradg,eistm;HLo.  .;ereoeiuhoareeiopELMadq ueaENZà. .rroâéaoâèely.!truFGL..cipâène téèsh eèo:;d é,:aéien, eèéaéé:oACboÉçê hmné,s:;s.`],`-2,1,,,,-1,1,,,,,-10848,1035,429,1027,505,402,358,1098,19,71,146,101,583,290,73,309,16,36,158,116,248,180,96,73,51,31,68,14,49,69,43,14,16,30,162,2,32,60,51,9,14,5,22,115,28,43,3,32,17,12,16,17,37,51,2,23,11,45,58,3,13,5,27,8,46,1,12,61,5,8,1,16,2,11,35,15,,44,11,22,8,18,13,11,6,3,8,,10,21,9,10,24,5,24,27,6,18,4,12,4,20,1,1,11,11,9,7,3,18,8,11,38,7,10,10,,8,16,4,3,,4,3,,9,3,11,5,2,6,2,30,7,19,6,8,7,4,1,10,2,11,10,4,10,3,11,7,,4,3,9,5,13,1,18,8,1,5,4,8,1,3,,6,7,1,4,1,10,4,3,2,5,6,,17,3,1,,1,2,2,,4,,11,13,5,4,4,1,12,7,9,1,1,3,,3,14,8,2,5,2,5,3,4,5,1,1,,3,2,3,,1,6,2,9,2,,5,3,6,2,5,6,3,16,1,,1,7,,3,4,1,9,1,10,1,5,3,4,2,2,2,2,3,1,3,3,3,2,4,1,4,2,2,5,7,1,1,1,4,,3,2,1,21,1,7,1,2,3,2,3,3,3,,5,2,2,1,,3,3,2,,1,,1,1,,4,3,,,1,3,9,1,2,,2,2,2,2,6,1,6,2,,1,,2,5,4,5,3,1,1,4,,1,,1,1,3,2,,1,1,4,1,4,,3,,4,1,,1,,2,,2,3,6,1,1,1,1,1,,2,,4,1,3,4,,1,,,2,,2,4,,,2,1,1,,1,2,1,,2,,1,1,1,2,3,,2,,1,1,2,2,,1,1,,2,1,2,1,2,1,1,,1,3,,2,,1,1,1,1,2,1,1,3,3,2,,,7,2,,2,1,,5,,,1,1,,2,2,2,,1,1,1,4,1,1,1,3,,1,,1,1,2,3,1,3,,,2,,2,4,2,1,1,1,,1,2,,1,2,,1,1,2,2,1,,,,1,3,1,,2,,1,1,1,,4,,,1,1,,1,,1,1,2,1,1,,2,,2,,,2,,1,1,,,,1,1,,,1,,1,,,,,1,,1,,,1,1,,1,1,1,,2,1,,1,1,2,,,1,,,,1,2,2,1,1,1,,1,1,1,,,1,1,1,,,,1,1,1,1,,1,,1,1,1,,,1,,,,1,,1,,4,,,1,,2,2,,1,,1,,,,,3,,,1,,,,1,,1,,,,,1,1,1,,,1,,1,,2,1,,2,1,,1,,,2,,1,,1,,4,,,1,,1,2,,1,,1,,1,1,,1,,1,1,,,,1,,1,1,,,,,1,,1,1,,1,,1,,1,,1,,,,1,,1,1,1,,1,1,,,,1,1,,,1,1,1,,1,1,,1,,,2,,,1,,1,2,,,2,,,,1,,,2,1,,1,,1,2,,,1,1,,,,1,,1,1,,1,,,,,1,,1,,,1,,,1,,,2,,1,,,1,,1,,,1,1,2,,1,,,1,,1,1,,,,1,,,,1,,,1,,,,1,1,,,1,,,1,,,1,,,1,,,1,,1,1,,,,1,,,1,,,,1,,1,,,,,,,1,,,,,,1,,,1,,,1,,1,,1,,1,,,,1,,,1,,1,,,,,,1,,1,1,,,,1,,,,,,,1,,,,,,1,,1,,,1,,,,,,1,,,,,,,1,,1,,,,,1,,,1,,,,,1,,,,,,,1,,,,,2,,1,,,,,,1,,,,1,,,1,,,,,,1,,1,,,,,1,,1,,,,1,,,,1,,,1,,,,,,1,,,,1,,,,,1,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,1,,,1,,,,,1,,,1,,,,,1,,,1,,,,,,,1,,1,,,,,,1,,1,,,,,1,,,1,,1,,,1,,,,,,1,1,,1,,,,,,,1,,,,,,,,1,,1,,,,,1,,,,,1,,,1,,,,,1,,,,,,1,,,,1,,,,,,,,,1,,,,,,,1,,,,1,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,,,1,,,,1,1,,,,,1,,,,1,,,,,1,,,,,,1,,,,,,,1,,,,1,,,,,,1,,,,,,1,,,,,,,,,,1,,,,1,,,,,,,1,,,,,1,,,,,,,1,,,,,,1,,,1,,,,,,,,,1,,,1,,,1,,,,1,,,,,,1,,,,,,1,,,,,,,,,,,,,1,,,,,1,,,,1,,,,,,,1,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,1,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,1,,,,1,,,,,,1,,,,,1,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,1,,,,,1,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,1,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-19698`),"bigrams":layoutAnalysisCorpusTable([`
e.st,





na



r

!


lu
i



:

à
?

x



é






c
d
;
y



z
ùI


pV


gA
qfm


û

h»


"*16o`,`





d-lcsp

arte
mf
qbL

M
vCEi
gn
D
Ié
uhAj
ÉoPSàUT
J
B
 
OVRQ
N

HyZ

êGç

F


Çk«
zô

4Wâ




`],`-3387,295,194,689,638,68,7,135,120,176,59,10,209,27,102,72,4,31,4,5,88,38,21,8,26,2,4,9,13,1,12,31,1,7,8,2,10,17,27,11,,27,4,3,6,19,5,2,13,1,40,11,5,4,2,1,1,6,,4,1,2,2,3,7,4,3,3,1,2,3,1,2,4,1,1,2,,1,1,1,1,,1,2,,,1,,,,1,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`.

eedi
lslnen

!
et
s
eee
i
te
s
r:orst

 s
nu
u


e

e
u
t
?,

s


e
u

,teu
snu
ei
t
e

st
de,a




c

s
e
ms
se
s,
r
,l,


,er

s
,te
,s
s


aau
a
trit


.eens
en
sltut


er



ssté
nn

,s


à

.é
etant
as
isa

a
.
eiss..


iai
l
tteu

er

n
ann

asx

.u

,Itnn


aé
.ait
ensé


,nà
 ails

.eu





,aeinttx
agiltu


,ejnnrr
;r






.dlnuè

,.ilrs

lorsu
Ilny



eué


aanrrt

,delns


,ilnsu






.aiirruàé




centtà





ELerux


aehiitx



,ruxàçé


 ,Laeelostttuà





',IOUaellprv






..Vairrrstt






,iilnrtuxxà

.adioptuxà




,..ellnpruuu





,aeiilnorsxxxààéû



 ..;aaaaddiilmnprrsx













'acdeilnrrrsuuxxàààâù













CIaacceeghhlnnnoortàé











,,.aacceeeijlmnnnpsstttuvvvxyzààééù
















,..:acccddffggiiiillmnrruuxyyzà










',..:;;ESSVabcccddegggiiiinnpstttuuuxxxxxyÇààçéééé


















!!!!,,:;??ADJaaaacddddddeeefllllprrrrstttttuuuuxxxxyzzzzàààééééééôùù




























!!!!!!!,::;????ADNaaaccccccddddddddeeeiiillllmnooppppqqrrrrrsstuuuuuuuvxxyyyyzzzzzzzzààààéééêëù

























































!!!!!!!!!!!!!"**,,,,,,,,,-...01169::::::::::;;;??????????????AAAAAAAMNRTaaaaaaabbbcccccccccddddddddddeeeeeeeeeeeeeffffffffgggggghhhhiiiillllmmmmmmmmnnnnnnnnnooppppppppqqqrrrrrrrrrrssssssstttttttuuuuuxxxxxxxxxyyyyyyyzzzzzz»»àààààààééééééééùùùùùùûûûû`,`

-s.etde.at,elq
c
.l,r


pl


d
M.
nee,elà
psr
n
ssncttmides

a


IurLs
t


xp
.es
sc


ac

Éu

uiEsd
epv
f
be!


m

e
p
s
Dfi

sLd
g
:!d

EaCmé
stc
l
,r
rve.

,
n

t
.
.
vàC:
Afnb
is.U

lr

dns
bf
eg

.





e?rEt
r
Ccn



 hm,
.é
j

?
Ma


Cdo


Oe

.
h


T
lé

CDh

f



a
!
,AQb


ay:


Ja
u
Agijpr






,L
e

!,gop
ze



M
!PSaabej
.,

svb

!



f
ù

!P




ané

sDLa
,

é

S
s


:
cm



t
DDDJSjm




t
,
BRZcc





PPceflta



Het
;e
??
abgt




a
Tlma
e

l
i;

a
.
LNchyy
Innl


.
eIPVdlnr





?a



BRjotê

x

:u?


oé

,
ue



Eaghm




é
s


pBDaagç
i



gs







tbemoA





t


:à.
,

é:BCLNVVbippsstéà
?a

?:

d

a
!


t
AAIIJLPPVflvvéeV
n



é!é
?qupt




Sbhilnnprsy



?is



à
acié




;
aué





!

DGMRVaccdhmsvÇéé



!
.é
!.é
t

dé
!é
;i
:

a


CHNOVgpstva





naiI
e
!,
?
,.s


m
au


i
fé



?sa

u


?BCFGRTaaadfiiikoott









uue


c





û


,

iut


u








;





,.e








t

ABFGLMMMNPPRSSTdeggmmooosÉééô















ei













:ié



af



,
!.

!é













dlmi
;


é






!

!?

:t:

4AAAAAAEEEFFFGGHHIILNORSSTTTVWaeffiiooooprrrrrsuzz«««ÉÉâé














*








1


,
6
,

























»






.e.u





z.su





;ht



















adh





;e




!

ai


;

:;





?i







;
l



















o












"












»




,.




?







:






;




,


r`,`
--



e





eu
od
'
ecsla
Ldp'da





na
co

E
Moe
hr
a
é
'
lvClIln
e
Dodlt
rp

ar
ap
muesst
fs
ltuaA
eoaabo

Éraometlla
ieonqv
aofrp

ictl
eitp

rcoa

céil
nq
boedee
t
ee '
dli'rg


nacuatqueilaeC
agr
pqPmvU


nafoLa

éhDE oe
d
csuim
dorhsTo
uternxrn
SaMcJor

lsh'ebdrPlducé
i
uueumcl

ldoepA
m emouiosistbf
'v
aa

onim

bgep.e
uoitlmeS

vp
aijI
rcjOuf
ru
e
nfaBnupjs
aobg
na
vVab
Mpi
Qiéérlé
luèéueauOCept
f
loaaluluhàépio'uli

 urcesuM

c

dsêlêvmtas
sràê
n
qà
e

gn
b
Ruéôée
f



océ
q
IaorâauQT
nfg

yjoNré'ritàm
vo


fmdùgNh
b

Cnprsfuu'gVÉCt
j
vag
éigméaM
Bntm

é behMup
âfèb
JUtPej
diq


q
bf

iééoaeudâépéév
 

Ré

jà
àv
s
qtv
lhp
Vaylr
âèéêl

u
ds
H


g




nMgcHiéâréiéhêc ZhBa


DLZh
b



dCMLh
q


nelRea
iZorieIdâéûiâtrabnCRÇl
C

e


d
gv

y

u

V
rr
emGioiuiâèûhu
ÉFHemp



B
c

a
ç


Cij
à

DÉê
e

jlqv


bn
irt
eraeoa jyîégsvicfâôAcnpJLolEp


DLR
uclosv
GPV
hj


 Mh
ê HJPRBij
Mioépv


Cfiegjnuv
ettaouàuéêehéi'uièûiêyûempèpmqt EejltvôcésCJMdq


FéPaepqçhjpqt


JSzu


ioê
D

gl

aéLNZiêkÉBChàé



t
csv
Mdmnpqt
GS

qà


sW8cdimnshmueiéaêiumni'hêct'uêêeîaêîctdisvêhyâèôysièObnlmmdDIOPSagimqçéê


ABEHNPSVç
 GZ


d
adijnqrtu«Rio ABDLPSVbceil
PRScglp



HSTVÉà



fgmntv


 CTfgmnrué4AEFINT«Éâ


adehjq

Cclms

b

BÉç
qà

deisvé

 AELMPSê
 
 ceprtuÉcmsACEHJPVoÉ
BGHLRS«AFNTyç
DPSTo BGPQgky
flmté

RSbcs
LcBDJVjÉ
CDTbmoé
cdfgm
frt
`],`-2366,1005,,184,173,307,40,20,53,5,45,23,21,42,2,51,18,13,3,18,5,12,7,11,4,14,3,4,2,10,2,9,2,1,1,1,3,1,,4,7,,2,6,2,,2,1,4,5,,2,,2,5,5,3,1,6,1,2,1,1,2,8,,3,,2,,1,1,1,,,,2,3,5,,2,2,2,3,,2,1,5,,1,,1,5,1,4,,2,2,1,2,,2,1,,1,,3,2,,1,,,2,,1,1,,2,2,,3,,,1,1,,,,,2,2,,,1,1,,1,2,,,1,1,1,,1,,,,1,,1,,1,1,,1,,3,,,,,,1,,,2,,1,,,1,1,,1,,,1,,,2,,,,,1,,,2,,,,1,,,,1,,,,2,,,1,,,1,,,1,,,2,1,,1,1,,1,,,,1,1,,1,,,,1,,1,,1,,,1,,1,,,,1,,,1,,,,1,,,,,1,,,,1,,,,,1,,1,,,,,1,,,,,1,,,,,1,,,,,,1,,,,,,1,,,,,1,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,1,,,1,,,,,,,,,,,,,1,1,,,,,,,1,,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`aeaueinalitlroaoreooraetmrdseicasnielveestpaumedniqcnunprrsppsuatiroiumtotclua'lmnisamrnoscecuceiolcmilpnduqdatlttcstbneecvvarolufiqavphed'proovhesdugngdvrffmombodbclpsrrnvofagtubcfaohbuharhrvpmbf-ehgbormfstsjtoifro'bhecglgnvv'f'daq'adre-'spc'nfds-lo-a'-r.mlool-ltgputqr'hegmeia'epgufgdbusucjmhjjidcmiviuhucsnbdcsqad-hmmos'ftgeel-iit'rogfylsaia'pqhrdep'iqpntndr-ljtgsjjpaobcnvyfvm-ndyphc''jjnvlihhvychcsubuvunbavtl-hdrbquhniqgitc-v-'-nso'plpvghurtq-re-dbpmxdhlqmeisfitnacyzlboyhsnsysrarosjxx--glxuthdxnvbjiognfltgq-b-lrpzbxvzd/qvmflhbpdyutxfdunixcpuzmt-zfm'xxegjzzjpzebtjgnxudqilcc-b-tgag-spayqpfrcpvfmch'zkm'ovhxgxxyybsg'-vhovyjj'yd-jjfdyxjzf'zzhfmuxq-jzlg'jvqbkgzx'gnzcyig-yqfvosfpybmqexmbyj-yjymkajwfbpzwqqwbmcikdtyqjewlx/wazqw.fkn/vyy.axx/;jw.szbqy-jz'q..bdgyxxx'.wj.p;hjkkuz.txykzwekq;dhmpwzwq/;runkqxx.x/kjqk;chvw;/w'gmk/;`,`tteeeeessneeesaeirtrsi,innseasenni,iiilninrrsesn,tearias,truiu,lraaniaitiunnt,nrssladtuuasrutrm.u,aurrteteliuo,uasitoenodsntcrm,ni.'uetrxtln.ldruclaua.eiuonrlpauvrnlma,cvoluegrl.aot.cmsonhlemsouiaepiitgp,sm.oum.oldosrsmpn.slcarmimmatp,gfoe.l,umuvclofaxvuq.hchbgivdo,mclhatb,dvcbm-dtdclolqghdao,rsmcv.-,gfv-.pb,xcvn-.nlgcqboopd;gdsdqbpfxu,iqff;vcgtabpqmbpoc;vvl;tptg.-ni.qjohhyudgmhyhnv.bdfme-xhhzbdtgcqdcdvo;gc;.qb'db-.,gpc/smx;fmqcg-d';xy-pvgqpy-urx/,-gqqlgg;rbhfz.bjz/zxclq/eox/hr;/zz-ylesvdyfi/ffdtqmmqzzfpgxhcdqvjz'fvhm-r;.mz;xyhfhf,b/uyzzfvr;b'n-yphhv,anz;doi,-eyyzbpxcx/.j/-x.bfxvy-b/xjsq/bj/;;qxy;-al/h'h/oqpgza;qbq/p-y/c'yy.yy.o;qg.pup.m,xvyy,-xg.'hj-bz-ozsqz/jlkbyxg-;-fkj/zl/zpjhfj;czhxmpm'v/fxjdg/cnzjj'.jkox;'ljba;wyvonzrkl'pvrk-;g/hwuk-phq;f;;y/qkwjdd/x/fs/,'gyj,ukta'f/g/,knfakkkk.gagilkj'ibvydzcazjei''kicbc'''sn.`],`=17444.12890625,12634.08203125,12159.83984375,9450.28515625,8604.08203125,8443.8203125,8100.89453125,8051.1875,7447.49609375,7390.8125,6893.05859375,6555.6328125,6456.2890625,6455.46875,6296.73828125,6216.05859375,6141.77734375,5956.8203125,5850.84765625,5549.33984375,5461.703125,5219.77734375,5105.984375,5048.1875,5042.12109375,5009.57421875,4970.9921875,4953.3046875,4775.109375,4755.65234375,4724.515625,4645.78125,4616.796875,4616.7421875,4527.06640625,4519.63671875,4500.3125,4475.91015625,4366.65625,4337.94921875,4326.55078125,4295.953125,4274.79296875,4220.6171875,4211.9609375,4021.76953125,4019.9453125,3952.63671875,3907.265625,3887.90234375,3729.35546875,3683.61328125,3679.171875,3660.1015625,3650.578125,3597.30859375,3581.765625,3561.00390625,3372.47265625,3369.734375,3350.8515625,3207.078125,3173.69921875,3164.41015625,3139.453125,3129.7578125,3116.80859375,3033.765625,2988.890625,2957.78125,2928.359375,2928.01953125,2910.72265625,2852.0234375,2831.7109375,2819.60546875,2816.26171875,2796.015625,2793.90234375,2731.80859375,2721.53125,2704.234375,2693.08203125,2691.44140625,2636.4453125,2632.78515625,2582.46484375,2582.11328125,2580.1328125,2537.40625,2513.2265625,2493.41015625,2479.3515625,2439.30859375,2435.19140625,2428.41015625,2416.77734375,2362.484375,2360.59765625,2342.671875,2330.79296875,2321.5703125,2321.40234375,2317.40625,2312.9453125,2290.00390625,2256.54296875,2243.7265625,2217.28125,2213.2265625,2177.22265625,2168.84375,2157.2109375,2133.171875,2127.0078125,2125.4609375,2123.96875,2115.10546875,2101.66796875,2097.83203125,2065.796875,2015.765625,1995.24609375,1964.22265625,1955.140625,1938.78515625,1886.51171875,1880.421875,1862.94921875,1862.87109375,1848.171875,1824.87890625,1808.80078125,1767.46875,1734.21875,1712.99609375,1708.7265625,1668.5390625,1663.06640625,1609.4921875,1604.5,1599.58203125,1588.265625,1551.63671875,1546.98828125,1539.5703125,1524.32421875,1515.6875,1512.01953125,1492.32421875,1487.41015625,1478.37109375,1465.8359375,1450.8984375,1440.91796875,1419.46875,1417.87109375,1410.79296875,1372.90234375,1369.33203125,1359.39453125,1351.0546875,1340.671875,1312.1171875,1305.01953125,1284.484375,1283.92578125,1276.046875,1270.5625,1269.6640625,1248.12109375,1233.00390625,1232.4609375,1229.70703125,1208.94921875,1177.71875,1175.5078125,1166.27734375,1164.1875,1151.43359375,1136.62890625,1136.140625,1135.828125,1121.5390625,1120.1328125,1116.8359375,1110.86328125,1090.796875,1087.82421875,1085.75,1084.37109375,1082.5859375,1076.81640625,1060.1640625,1052.8046875,1052.34375,1042.39453125,1040.484375,1035.6328125,1025.25,1015.734375,1011.9375,1010.71875,1003.96484375,990.80859375,983.84765625,983.28515625,980.76953125,980,979.53125,968.30859375,955.609375,953.44140625,946.28125,939.81640625,939.3359375,918.703125,911.22265625,909.7265625,908.78125,907.26171875,906.58203125,870.8125,863.98828125,853.96875,849.9140625,832.3125,822.171875,819.75390625,815.26953125,804.8984375,793.0390625,789.02734375,785.40234375,785.19140625,782.890625,780.19921875,770.875,766.78125,756.78125,749.13671875,742.07421875,739.0625,738.7109375,701.515625,699.43359375,689.8828125,674.01953125,671.99609375,649.03125,646.36328125,619.19140625,616.90625,611.68359375,611.27734375,608.5,601.9375,597.109375,596.5,590.21875,586.1953125,580.2734375,579.421875,575.21484375,574.765625,567.29296875,564.3984375,562.4921875,560.296875,549.7421875,546.41796875,544.45703125,543.765625,543.28515625,541.0625,533.55078125,533.30859375,525.6640625,509.04296875,496.51171875,495.875,494.21484375,492.75390625,491.13671875,488.796875,484.00390625,478.85546875,471.6796875,471.4609375,463.37890625,459.55859375,459.234375,456.7109375,456.109375,448.359375,442.28125,440.01171875,436.296875,435.796875,430.359375,428.6171875,419.78125,417.9765625,417.78125,403.01171875,399.52734375,398.703125,396.453125,395.76953125,392.9765625,391.78125,389.15625,388.984375,381.5546875,379.83203125,377.64453125,370.56640625,370.5546875,369.4609375,366.0625,365.921875,365.79296875,365.22265625,364.453125,360.015625,357.703125,357.14453125,356.0234375,347.31640625,342.546875,341.640625,337.6484375,334.9375,334.90234375,331.3359375,330.48828125,329.40625,328.1015625,323.59375,322.421875,321.53125,320.90625,320.8671875,320.04296875,318.734375,318.71484375,318.125,312.6875,311.078125,309.671875,308.484375,307.92578125,306.640625,305.54296875,302.16796875,302.078125,301.4921875,300.5078125,297.56640625,296.32421875,291.00390625,287.48046875,284.94140625,284.6796875,282.6484375,281.46484375,281.390625,278.671875,278.21484375,262.3046875,261.16015625,256.0625,255.4609375,253.875,250.625,247.5,245.953125,243.23046875,243.0234375,242.0703125,241.921875,237.5625,235.1875,229.3125,226.1953125,224.65234375,224.2421875,223.73046875,220.9375,220.65234375,220.140625,219.8828125,218.8203125,218.60546875,218.234375,215.15625,213.40625,212.5,211.03125,209.1328125,206.796875,205.79296875,202.92578125,202.53125,201.65234375,201.0546875,200.671875,200.64453125,194.703125,191.26171875,189.1953125,188.453125,185.546875,185.25,184.7578125,179.75,178.40625,177.0390625,175.83203125,172.59765625,172.34765625,171.8125,169.9453125,169.20703125,164.38671875,164.0546875,163.83203125,161.9140625,160.75,160,159.2734375,159.1953125,158.6875,158.51171875,158.40625,158,157.90625,157.0625,156.09375,154.9765625,154.4375,153.0625,152.484375,145.953125,145.8359375,145.375,144.6953125,143.59765625,143.55078125,141.99609375,139.359375,139.015625,138.48828125,135.046875,134.44921875,133.5625,132.34375,131.48046875,131.359375,130.5,129.53515625,128.203125,124.9375,120.7109375,119.75390625,118.98828125,118.3125,116.12890625,115.42578125,114.80078125,113.68359375,113,112.625,112.5390625,111.3203125,110.69140625,110.5234375,110.51953125,106.72265625,106.40625,105.046875,104.5,103.64453125,102.6796875,102.265625,101.63671875,99.94921875,98.375,97.6953125,95.953125,95.37890625,93.05859375,92.984375,91.5,90.0390625,89.96484375,89.5625,89.06640625,88.5,88.34375,88.32421875,87.453125,86.31640625,84.52734375,83.75,82.78515625,82.046875,80.8828125,77.046875,76.625,75.859375,75.72265625,75,74.515625,74.0625,74.03125,72.375,71.9609375,71.75,71.421875,70,69.3125,68.2421875,67.65234375,66.375,66.31640625,66.046875,65.7109375,65.625,64.28125,63.72265625,63.171875,62.84375,62.6875,62.640625,62.46875,62.1015625,62.07421875,61.84765625,61.23046875,60.4375,60.3046875,60.1796875,60.078125,59.1328125,58.71875,58.6875,58.5703125,58.0703125,57.5625,57.44140625,57.25,56.203125,55.8125,55.2578125,53.03515625,52.48046875,51,50.17578125,49.5703125,49.1953125,47.78125,47.53125,45.953125,44.96484375,43.66796875,43.59375,43.5,43.25,43.03125,42.875,42.84375,42.7265625,42.59765625,42.390625,42.0625,41.52734375,41,40.6328125,40.5546875,40.2578125,40.20703125,39.78125,39.4609375,38.6953125,38.25,38.15625,38.078125,37.8671875,37.80859375,37.4375,36.5078125,36.3125,36.16015625,35.52734375,34.41015625,33.25,33.1953125,32.6953125,32.5078125,32.171875,31.28515625,29.84375,29.60546875,29.54296875,29.4375,29,28.203125,27.71875,27.53125,27.2421875,26.265625,26.21484375,25.53125,25.4375,25.1875,25,24.375,24.27734375,24.1171875,23.6640625,22.96875,22.80859375,22.6875,22.65625,22.625,22.46484375,22.25,22.125,22,21.59375,21.47265625,21.21875,21.15625,20.953125,20.890625,20.84375,20.7109375,20.5,19.93359375,19.75,19.578125,19.5,19.3671875,19.0625,19,18.5625,18.46875,18,17.046875,17.00390625,16.8359375,16.80078125,16.5,15.91796875,15.625,15.21875,15,14.84375,14.75,14.65625,14.21875,14,13.46875,13.05859375,12.8125,12.77734375,12.65625,12.625,12.0625,12,12,11.9375,11.2265625,11.03125,11,10.76171875,10.62109375,10.5625,10.5,10.5,10.3125,10.3046875,10.28125,9.76171875,8.10546875,8.0625,8,8,7.92578125,7.53125,7.40625,7.28125,7.1796875,6.75,6.703125,6.5,6.328125,6.140625,6.03125,5.5625,5.25,5.0625,5.015625,5,5,4.875,4.796875,4.4140625,4.25,4.140625,4.015625,4,4,4,3.75,3.75,3.75,3.5625,3.54296875,3.5,3.328125,3.25,3.1875,3.09375,3.0625,3,3,2.82421875,2.5,2.4375,2.4140625,2.375,2.375,2.25,2.25,2.25,2.25,2.125,2.0625,2.046875,2.015625,2,2,2,2,1.75,1.75,1.75,1.734375,1.734375,1.65625,1.625,1.625,1.546875,1.5234375,1.5234375,1.5,1.5,1.5,1.5,1.5,1.5,1.3515625,1.3125,1.265625,1.26171875,1.25,1.25,1.24609375,1.0625,1.0625,1,1,1,1,1,1,1,0.875,0.875,0.8125,0.765625,0.75,0.75,0.6875,0.625,0.625,0.546875,0.515625,0.5,0.5,0.5,0.5,0.5,0.5,0.4453125,0.43359375,0.375,0.375,0.375,0.375,0.25390625,0.25,0.25,0.25,0.25,0.21875,0.19921875,0.1875,0.1875,0.125,0.125,0.0859375,0.0625,0.0625,0.0625,0.0625,0.0546875,0.03125,0.0234375,0.0234375,0.015625,0.015625,0.015625,0.01171875,0.0078125,0.0078125`)},"oxeylyzer":{"chars":827965,"totals":{"bigrams":649014,"skipgrams":[642831,670790,659487],"trigrams":481031},"bigrams":layoutAnalysisCorpusTable([`111122444556788888aeledniroolaueqiinteiseirmeatuucltacpssucmnuvorsousenattirevhapdoetarl'sdhpvlgsuprdamnn'nmmcldtlsfupbsrnsuuvaaamgftrie-'deebbrcbnfn.'nghcojelmtouadtunpf'afibpigijtnrcrrsuvbiinfcereuarooaifufcgsoipghyraiumneoejccaixnpslyr-eduijg'aghetuaun-roeeu-bdesolp'uinsj-arogruiizmxlpuo--a-1v-olzbnermxcxnclxtxeipldyrtxlounox--x-zzlyynuzalllr/mghnfgoanrfilpdgz-ksuyeeir-blxgu-fmmrcigzdhs-abds-ds'-oyakcmnort'-aeghuvyowxy1npx-cky-0bccloqwyy19bbbfghhloorswxy''''..//;bghhiiklnqqrssyyyz'''''''----/489abbdddddfhhikkllmmnoqrrsssttvvwxz`,`367805468090624589isenetteunanrruleeeuse,naetraniolruha,aeeassaiisrtomdv,iroleesoam.ols'ai'aeouetxrtitoacenmiaiuto.a'louro'vligcmprosdov-ioacrl,ragii.u,aoileisb.saprup'ueobfdei,ngo-uuu.mqcrimvfr'znp,dccthcudllucyapoiagqxfu.xpfuct,q,qsp,elc;smbalhyiughgfjvibb-b.tu,d;e.tybfl-'m.vgtpq-.a..qhofld-e.uvdt-srhq'psa-,g-;iop,y.s;'tmq-zhcpbeheiddojy,jhzbf.,sr;smveh-,zc.-,onim;tjqihot;;gzf.nsy.;..hyfqzb;yumhlsk-oekyxjzy,a;yhmh'roah,'y;qy-axj,j;qp,,w.me,,.m;-nt-.awriun.bcvbf/g/n;klju,fb;sxdlglpu;fgmnps,18g',,-kdydgjvy-,.h;okv;tk--jkbgjlz,yev;`],`-1,-1,,-1,2,,-1,1,,,,-1,,1,-1,,-3,2,-17941,1175,409,96,2174,705,559,13,1214,1735,202,516,1160,36,52,37,76,39,63,600,233,44,321,94,510,210,26,260,99,62,214,2,19,89,77,74,18,18,107,89,129,73,10,10,3,104,18,274,26,67,17,7,1,51,,82,17,69,50,75,89,108,164,94,10,62,152,56,12,51,29,25,116,7,6,50,62,24,30,3,39,1,6,28,63,15,7,60,1,34,51,41,3,28,4,36,2,34,7,1,25,39,59,53,1,41,1,17,25,10,15,3,47,11,63,9,2,31,10,12,8,9,9,3,5,13,2,32,3,7,6,36,11,32,36,33,17,4,16,2,7,1,3,17,8,30,6,12,7,12,2,14,13,21,22,31,3,12,6,11,6,7,11,15,1,31,17,10,6,,8,19,,2,11,1,8,18,14,9,1,1,13,14,2,3,10,13,13,6,3,24,3,3,5,13,10,13,,8,4,,1,1,28,6,,3,3,12,3,4,2,12,4,10,2,1,1,24,13,4,3,,2,1,8,4,3,,4,6,12,1,7,7,13,4,9,2,1,5,,7,5,2,13,7,4,4,2,3,2,6,,5,3,1,1,6,4,4,,2,14,2,,2,1,1,1,4,2,3,1,10,2,,,1,1,4,2,2,2,1,1,1,1,1,3,2,3,,1,2,1,4,4,1,2,2,1,3,3,,4,,,2,1,1,1,1,,1,1,,1,2,2,3,,3,1,,,2,1,1,1,2,,,1,,,2,1,,1,1,1,2,2,,,1,1,1,3,,1,,,,1,,,1,1,,1,,1,,,1,,1,,2,,,1,,,,,1,,,1,,,,1,,1,,,,,,1,,,,,,,,,1,,,,1,,,,1,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`1111467888889aeeualnaetieielroortaemsdeortevitneslsrnsupsqsssesipec,taadnitttnac'rmtirpelanuerris,nulemuattcapuim,loocueqds,tqacosrvbrieeli,ederpmertro'hthctoa,auon'fg,em,c,lafoccrisfnnlvsoadlbvtncgonugrrsneaardjosbasdhuusrnmndpvopvc,pbahubdoqursnfaubdbvil'fu,pin,mtlu.aishuhm'ggf'-mot;slllbiee,ogrumg,i'offpnvdln-fufltohi,'ot,ndtinf'imocmagsg-ercul'dssyjdvfursajmelocy-ldvbdpxodv,yi'du'snxgdh,lixcjdhnhtpyix-h,ecpluepsxm'gjh-vhntdov-lxymlaad'inrhcxrvqyvx--',j'cnshph1v;z1buxtz'hi-vn'd-gxjhrct'iux,xggrz1;n1p-b;x--gminxacgsr-//ip;-srbtjtdpmhpzbyztx1uv;gz11lv/ahbvlxffp-11dijoz/111;;b-fhz1;opx;oxxxy/1bmrxzf/r1dju-z-1bl-1gkpy/cemmvccdtyflbgqxyjzglv'arfmq///gjot;dfffvyyzzz;aghy'1;bxy/acdy-//flmz/1cghmxxyy,/1bjjqsz'/1;cejx//opvyzznuxz1;;dhhopuyy/cv';bfhkqvxcgkmmpwyzz-//8;abefmnqqqsstwyz--..1466;;;;abbbccffggijjkknpppqswwwxz'',---....23555;bbceeeeefffgijkkkkkmmnoqqqrtwyyzz`,`2456680045891ttleesesdenseresstiiaanescredeislapnidniisrrealu,s,uneluldn,lsrnrranleaa,ifncsaiaurcduiami,nopnisturerneuru'upitipmmmtnedivxuts.ebcesov,pdlrcurmpgcolvttiaaqlptq,mnilim.trdomrolfrtuuqnseclnr.rb.guhoiu,fabqamdoggmtctncgoeottn,nutmaa.qvpavmrvildcslfoacbuu.vp.xo,sciauniuvembbeho.dspjhmfofhhsrqiomtlhs,ggleqslghvmnmufjfcv-vccgd.d,ql.,o;h,-prpy1iaoaovbj.so1fxpaaybtldgdjlyvufpjbb-qmuhtbqvscm.zyl;cnhct,f-.dhg/,/lca.t1c,e1jfqqibae.--jgdb;;qvpydorvenuogrxb-;byccgmc.o1f1lgp;-ojfxmtbi.-ghej;hhrgyjvdpze.vcttjqmg1/g;fdzzbdezmldx1g-,y-pbgqrbtn/nlj.cfdjmzzczfmm;q,gbpisz/l-e.nrtisvsxamad;vjozoivsiof-'uidl/qqe/hpfp,xrv-lfpp1ypq-/q;zzyjyqc1gyt;/hh/xqfmmorcpyxuy.bvp,.1bqa1b-vybq./cny;1b'qsh1ysvhkzo;.;lmyuuqdghkaqaf'hz.kjtk1ffguky,.gjn/;d1hzdhbzbjrhfxdf;yjp./z;g-,fyfg,bwpkjjxgps'w'noy,znry,,d/fhvk;dz-y;p1vy;nprw-jzd8;lw'/-z1.8g'/1q,o,-agjk''248w-/1/'o,;tuw1v'8,bjwws;j;o`],`-1,,,-1,1,,-1,,-1,2,-1,1,,-16124,3412,4812,498,111,483,223,21,17,310,170,14,187,126,453,166,39,193,200,126,134,28,21,4,101,14,30,39,161,12,27,132,46,5,28,64,11,1,87,51,20,15,25,10,100,50,40,24,15,24,163,7,12,51,58,26,21,14,9,73,21,3,15,47,1,13,37,27,30,16,70,127,8,43,7,2,34,4,11,4,46,15,16,,4,11,1,6,24,38,2,24,26,27,28,26,32,5,23,,5,7,45,2,11,31,5,7,4,28,28,23,10,13,8,5,1,3,35,16,6,20,7,1,30,1,7,2,4,32,26,59,8,1,5,6,19,8,2,10,,20,7,10,16,1,6,6,14,5,2,8,7,15,4,7,40,8,,26,22,2,5,9,14,1,6,2,22,21,3,2,4,2,18,5,5,1,1,6,13,6,5,4,,2,12,15,4,6,5,10,8,6,4,13,2,6,1,2,5,3,14,11,2,5,1,,19,15,22,1,4,10,2,2,1,,2,7,12,17,2,5,,2,7,,16,1,4,2,5,10,2,1,10,2,8,7,,6,,2,3,18,7,1,3,8,1,2,10,5,2,4,,2,6,13,1,4,,1,3,4,7,1,10,6,5,7,9,3,4,6,3,19,2,1,1,1,,13,,8,1,1,3,,1,1,5,,4,9,1,3,3,,4,,1,7,3,7,2,4,10,4,5,,,6,,8,,10,2,1,1,,4,,7,4,1,,1,5,1,,4,2,1,7,1,2,2,1,1,5,2,,1,,3,1,2,,1,5,4,3,3,4,6,2,1,6,3,7,4,3,1,3,,1,1,1,2,,3,4,,4,6,2,2,1,2,1,5,,1,1,1,1,1,1,,3,,1,,3,3,3,2,3,,1,1,3,3,,2,1,1,,,1,2,,2,3,,7,,1,2,,1,,2,2,3,,,1,,2,,1,1,,2,1,1,,1,3,3,1,1,,,1,1,,,1,1,1,2,,2,1,1,,2,,1,1,1,,1,2,4,1,1,1,1,,,1,2,,4,1,1,,,,1,,3,1,,,1,2,,1,,2,1,1,,1,,,,1,2,3,1,,,,2,2,,,,,1,2,,2,1,,1,,1,,1,1,,,1,,,1,,1,,,1,1,1,1,,1,,1,1,,1,,1,,1,,1,1,,,,,,,1,1,,,,,,,1,,,,1,,,,,1,1,,2,,,1,,,1,,,,1,1,,2,,,,1,,1,,,,1,,,,1,,1,,,1,,,1,,,,,1,,1,,,,,1,,1,,,1,,,1,,,1,,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,1,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,1,,,,,,,,,,,1,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`11456888eeasteoireneaeeauuietatssrtse,netiinlsmaarlondsiplsvtlssrnunun,auirietannmstrce,,auid,tttrrmeidorounrlaerediloulodc,puipclduin'erscocnnlluudscslvsillameeceup,lonap'nvsmbcfctmnsieoaouqlo.tavlderpautdtpisbldmr,efvhflsr'hrgvicctehc,dnggaotfiv'fsdlpompgcgbnhurncjcdnlfmm'ljdubmsrsdid,uvcgspehiumht;o'abtfopundxhiqordhbfru'-bselbfqgoqq,pnpd-m-bn'xhcitratbc--tuyedpvtbqaifooriogxxuqfgg;'x-m'j;amfjphivllcqdp'-hyeiiqrrcv'vghcy-qigmbbuo1gxmz'cle''-,-p1bzah,ggnbspjnr-a'jnay,tvxagi-eghamjo--hhm,dfmop1bdhnqm'/1iu1zt;xxhfcjp1dfns-ruvvl1apvju,-;dnojq-ez.lxy'ajtbenrjgrx//os1ry-f,t';;ps-.quzhuxxah/1zx.x.1ou-bo.bl'/mc1ny,bif-/aasx.bfyy/p;jyr../11t,jctt,/y'/1cgy-d,dopl--cl,dxz.ffjm..1ffgjskvyzzbfmx;duychlpvvy./1/cgmptz./1mp',cdosvcdvgs,/bbprvx/gjqvx'.pq;uyz.hjxyfhijmvvyz.gxz.xzzz.1hhhz/;bfijtvvy-1fgkmqy..1;;bghz.;ggjmmpxz/1defoqvwz''-//8eggjjkkqvxyyzz,-.//0167;;fhjkkklmnooqqqsswwwxyyz''',---...////0011234588899;;;aabbbbdddeeeefhiijjkkklmnnooppqqqrsttuuwwwyzz`,`04818469eaeeeoeeeieuirlaletntnaattnodersusalentroasassrdstutlrilsiiaanasslnntr,dtesiitcluudiloosddus,rtsoirorcl'lpn,n,uprcsnrnuteaetpuam,cmnr,pmd,oadp'iepou,caqhavci'vtctntvsmisitn'nmvc.lddmifu-c.lgrbcdmppp,e.,nlirptfiaisbfvee.nrmuqvgtdim.sihommqurebuoa.dldvetbrqqforloq.r,cl'ndvighh.bfxr.ictgc-svflm.tqopeblfmggfeabncm,duagbsalqjh,derhltvu'vvuuodhpon,gq'-frheihht1g,xjaofxngmb'p,iaj,claaiulqct-b.,ao,ydqjfs.pfsbxyhjuxfb,unguzemr;uh.c'vuvtoom.-xbgncrfeoevlmco;gj.q1;h'vijgvpggr1m1,;.pqmebctcgphhhb1hoqq.-mvde./1lh-enlougsqa-oyx'1;.oxi;gclzsdujx;vavzah;pshjb;m//jdf-'-l-z'/uj.b1nlnx;qc./uh-cs/fatnhddlr/y.bzev1xofy-znfh-ypuyzymmfv,c.y'mazpancmxgox/zxtoqin'pl-'j;j'/bfjzz1brspxc1gidgq;p-oprimyb;qozxd;1yb;vit'sr/qj-ylospx;jd1yy1--/mb/yc-;jyq.mhg-1v,q1pik.,n;fg-;qzu/fhmpv1,.ufdjvjh-/xcdsj-kxk/bpxqf/e-;;bfjhrp'vsrv-j,'yzj'pvwk'kdzot-.yhj,wxy.jaiyjxgqfq-z,bqqbu,gm1j/lnqkz8'6hvz89/;l;bh1';yq5;g/3zgvxyiufxafio-juds.fjwx'1kz48k5789jk8w1;'fh2kkw8w/kcfjkw7w8w,.tjbg`],`-4,3,,,,-1,1,,-20153,10606,598,141,72,1420,183,92,17,319,941,142,222,122,79,205,247,21,21,46,75,243,129,16,62,1,8,271,32,7,9,10,123,47,43,7,81,22,63,22,19,48,18,43,38,2,81,2,17,33,11,1,31,114,5,39,2,14,1,6,12,11,28,,39,23,28,25,3,2,8,83,19,9,40,34,17,5,33,24,21,23,8,10,19,23,34,22,14,1,29,4,28,42,9,4,6,44,34,3,17,7,1,15,50,2,29,12,22,11,16,15,,44,19,19,14,4,22,8,24,7,8,2,37,2,32,19,19,5,15,14,37,1,2,24,30,10,16,10,5,12,,18,9,32,19,32,7,2,19,36,1,20,13,1,2,1,11,3,1,8,4,3,5,8,1,4,14,12,11,4,1,11,1,17,6,2,12,2,10,8,10,10,1,11,,1,8,6,7,8,2,1,3,2,4,3,2,1,19,4,2,10,4,5,,5,28,10,1,1,9,15,13,3,4,2,14,4,4,6,5,11,1,1,8,1,1,2,2,1,3,2,4,15,2,4,,14,1,2,12,1,3,8,1,,2,1,2,6,6,2,1,21,6,9,1,2,3,5,3,1,5,3,4,8,1,1,,3,5,1,5,2,3,,2,1,9,9,6,10,1,2,9,2,3,,4,1,8,3,2,4,5,6,,3,,,1,3,1,,3,1,,4,1,2,,10,,1,,5,1,1,2,2,4,1,5,2,1,,2,,2,4,16,2,3,1,,1,2,3,4,1,1,1,,1,1,1,8,1,10,3,,,3,1,3,3,3,,6,1,2,2,5,4,6,2,,3,6,4,1,2,1,1,5,8,1,8,1,2,1,,3,,2,,1,1,1,2,2,,3,3,3,2,,5,,1,1,3,1,3,2,,,1,1,2,2,1,,1,2,1,2,4,1,3,2,,1,,3,1,2,1,4,3,,1,,1,2,3,,,1,,,1,,,1,,1,,,1,1,,2,1,,2,1,1,1,,1,2,,1,,,1,2,2,,2,1,2,,1,,1,2,2,,3,1,,1,3,,,1,,1,,1,,1,3,2,3,,1,,,1,,3,2,,1,4,1,1,1,,1,,,1,1,1,,,,1,1,1,,,,1,2,1,1,2,,,3,1,2,1,1,,1,2,1,,1,,,,1,,,,1,1,,,3,,1,,1,,,1,,1,,1,,,,1,1,,,2,,1,1,,,1,,1,,2,1,1,,1,,,,1,1,,1,,1,1,,,1,1,,,1,,,1,1,,,,,,1,,,,,1,,1,,,1,1,1,,,,,1,,1,,,1,,,1,,,,,,1,,1,,,,1,1,,,,1,,,,1,,,,,1,,,,,,,,1,,,,,1,,,,1,,,,1,1,,,,,,1,,,1,,,,,,,1,,,,,1,,,,,,,1,,,1,,1,,,,,,,,1,,,,,,1,,,,1,,,,1,,,,,1,,,,,,,,,1,,,,1,,,,,1,,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`46888eneiuereaesaetleeensaelaotcaitasdranusatslisrdetsanirsouiunrsennsanilttuuriuriehpcunoiimlrnqulodtorullldofo,ei'iteoantac,ralr,,optrpcasdoevoc,gl'idummnslccetdmsa,mob.pm,u'mllupdn.i,le.unmtc'meeiitnsparvmldspttuv.eodatidpupnsqlsia-qegghvtrjfsc.glpodnrplamue.q.rrvdcd.c,fvou,chogbnbelbmomafpqdfvvfumbllsvdslhinds'u'rtrtauf't'jv.od.nbg,csoqou-g,.-enfj,hxb.rvhxe,-hfstfht.d'cfbgqccgcmijp-nrhdidlm;hbqx-edrgvuo'-gxtbipgnq'xyir-ahifbhpbv.'b-;s-gl''oaar,cxptcdjb.m;amuvfmqs.xzrioaeojtxaiybehjbpvxuxc'brx-q-oqps-pgnhpvzsq'imo';e11-ayy,'pygnqv11nfh'v-t.1ozcj'rhmnqdepjz-jo,uxuqdnr1cjzm,./aj,lq1f.cy,icyltvgn,gbciz.l-bfm,ah/msxhpurjops/f/m-/11fqv,,./aguv'1;gfhsy'bdgmpqr1x1;tmyz1uy-//fin'/b,dijr,1gqv-bchuv-dgopqydh.;bbovxxfhqyz-/;cpqy--;lty;mpydjklz'--bhhnxy-jx''gmmstvxfhpxy/cdfgh;bvxhxyz/bgqx/1gvzz'.qv/1q;bcfz,hj;csx-1efov;bjmvyyz'11;fgpyzzzzcgjxxyz//1;bdffhlpyz./1;bfgjkkwwzz./1;ffjkklqvyz'--/011119;;aehjknortwwxyyz',-...///0022444566888888;;;;dddegiiijjkkkkkllnnnnooqqqrsssttuuwwwxxyyzzzz`,`88146eeaeeuetenetieersoaailaseselanruesnuaiaanonlaadurdtuntioitnismriouotrliiutsrrrceeansaloesullstsorllliunirenspdi,o,dodt,rnopd,iuua,diicmr,'etueele'nd,s,dcstvduucmraoeetia,rtpm'sl'-cl,.lcmncnarhb.mpcpr..ndqs,lm'piif.tqvpc,mopfnvvvvetgtdnl.cea'lcsfumd.'dhglvqadmmpam,'domtrc.tdlpaiv,-bahg.bsns,r,u,hot'gbsp..sqqhglfnvfqbfbiohustt'qpfsiochqevqiopouyhui'iuushdaexco,n-qlogubs.drlabhrpcbucsbgugfvym-rdraajfb,.gbtlni-cg.pgcmna1-n'thc.dqnojplqiqtujcvf;hfvmshxg.lqng,jpjx.qqxqrax-1-;xajl1;,h1.nomgtxm'dg;orjhhp-y'g.-cvmujvbj';fnztepzetg-pnm;mciuxmhg-m;vljef',1mbjuj/brs,o/f-c;,-yjax,ixhr-ydx-fnpb-sb/vd;ypc1dhyqxn'1dmgv-/pm1;qffyy-z/1eoi;ct-rhzqqyhlxvz'hss'yqzlypxb-'b/pv'u1frlm1u/nubz/.afj;y.z.ofobf;;v/vyyq-;io11fr1byz'g;zgi,xsl1y.pbvex/.ajjm/tm/oq-gv'bzpq.mdjz;/y/zffqj1hvpjz-1gm-;b;-cr'/xhxr,ghtx'z;joc-txyv',/cc/ky1hk1k/ojpz1'-.1gxfx/xh-cdfz-v,.gv,cdjzkfj-zzbmgf.q''j;tu/njp.hfv/zqegk/yfgk;jgubjvyi'dw8ygnkw6k;oj;ybxz9/8ydqxlnioiluqqu-djnsughpx7896z89wbf,ijsv5w345w581xyk28w6w89ahp;z1j1;qy`],`-2,1,,,,-11965,3838,21,81,356,136,329,71,128,221,81,231,151,6,35,1,226,596,552,59,78,89,89,154,35,5,167,105,19,71,17,14,283,88,98,26,36,23,74,34,2,34,103,13,19,3,10,19,1,48,25,1,115,31,24,1,23,86,4,5,47,66,18,3,26,4,19,15,40,7,29,,3,12,9,,16,46,28,10,6,5,5,57,14,2,,3,27,9,24,44,,59,24,10,12,15,42,53,6,20,16,1,5,19,7,9,17,10,20,6,10,1,60,5,73,16,4,47,12,62,7,8,3,8,11,24,1,25,8,1,3,8,10,3,12,5,15,9,9,5,7,6,44,,10,3,24,5,3,1,4,2,1,1,4,6,15,16,3,24,51,11,6,22,1,4,28,7,10,6,2,17,2,6,10,,15,5,2,26,1,3,1,8,4,3,3,12,13,4,11,15,3,7,10,12,26,8,6,10,3,1,4,,1,,7,10,10,4,,,4,2,7,7,7,4,13,1,3,14,1,4,,7,2,2,17,4,3,1,,2,2,8,2,4,6,1,5,,5,4,4,3,,6,3,3,5,5,1,5,3,,4,3,3,2,3,1,2,3,2,9,8,6,2,1,2,,,3,2,4,8,5,2,4,5,1,6,1,1,10,3,5,1,1,,1,3,4,2,2,1,2,1,1,10,2,8,2,2,3,1,1,3,1,1,3,,9,1,1,2,6,1,2,4,3,,7,5,3,3,2,1,4,12,2,3,2,,5,2,4,1,1,,1,3,3,1,2,4,1,1,1,1,,,1,,2,3,,,5,,,2,,2,1,1,3,,2,1,,,3,,1,3,,2,2,2,3,,,4,2,1,1,,,2,,1,,,3,3,1,1,2,,1,1,1,,2,,2,2,2,2,2,,3,3,1,2,2,2,3,2,2,3,1,2,3,1,4,,1,1,,3,1,1,2,1,,1,,5,1,1,2,1,1,,2,1,1,,4,1,1,2,1,1,,,,1,,,,1,,1,2,1,,3,,,1,1,,3,,,1,,,1,1,1,1,,3,,1,1,,,,2,1,1,2,,2,1,1,,1,1,3,1,,,1,1,1,,2,,1,1,1,1,1,1,,1,,2,1,,1,2,,,,1,,,2,,1,,1,,1,,,,1,,1,,2,,1,,2,,1,1,,1,,,1,,,1,1,2,,,1,,,,1,1,,,,,2,,,1,1,1,,,1,,1,,2,1,,1,1,1,,1,,,,2,,1,,,,1,,,1,,,,1,,,1,1,1,,,1,,1,,1,,,,,1,,1,,,,,,,,1,,2,,1,,,,1,,1,,,,,,1,,1,1,,1,,,1,,,2,,,,,,1,,,1,,,,,1,,,,,1,,,,,,1,,,,,,,1,,1,,,,,,,,1,,,,,1,,,,,,,1,,,,,,1,,,,1,,,,,1,,,,,,,,,1,,,1,,,,,,,,,1,,,,,1,,,,,,1,,,,1,,,,1,,,,,1,,,,,,1,,,,1,,,1,,,,,1,,,1,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":2.377890599361778,"LSB":1.0387076368398935,"FSB":.3396031973485113,"HSB":3.6238200385190513,"SFS":5.367799644313605,"LSS":1.1922912489824284,"FSS":.7057114801590633,"HSS":5.078682437642631,"RED":5.455549937627989,"RED-WEAK":1.285117198862272,"RED-SFS":.9416319016728192,"RED-NML":3.2267510527106933,"ALT-SFS":3.6166981292301204,"2RL-SFB":8.971808632130077,"3RL-SFB":2.546710681719242,"FLW":67.2890527848761,"HLD":8.621636699724029,"FLD":30.854538469549652,"RLD":24.317369314958164,"POH":6.825511074541463},"iqrs":{"SFB":.8821961501738109,"LSB":1.0635059463970433,"FSB":.445775600542296,"HSB":1.5036388178185507,"SFS":.8907777272381203,"LSS":1.0133743550499856,"FSS":.44314386167664555,"HSS":1.6146444404967113,"RED":3.453398640114475,"RED-WEAK":.47008388498562215,"RED-SFS":.9669125757200111,"RED-NML":2.35783769221609,"ALT-SFS":1.0945848600973358,"2RL-SFB":2.3697459633888984,"3RL-SFB":2.8925385896312146,"FLW":4.281316312964989,"HLD":10.918839135902935,"FLD":14.987407215934454,"RLD":9.10100211104637,"POH":3.906792249584508}}},"words":layoutAnalysisCorpusTable(`de la les le il et un des une en se elle que qu du était qui dans ne on pas avait au ce lui ils sa pour son sur par plus est avec mais si ses comme sans je cette étienne deux tout leur vous là nous tu ça aux même où encore sous bien être puis ces tous dont quand autre maheu étaient homme air dit catherine toujours avoir donc avaient autres devant rien tête leurs yeux faire trois hommes chez depuis déjà eut fut voix alors peu terre aussi maheude jour très femme coup fond maintenant bas grand enfin moi contre derrière père montsou chaval heures ainsi camarades lorsqu eux levaque pain porte ai fosse tandis après hennebeau lorsque fait jusqu vieux fois non bon milieu oui fille pendant compagnie trop idée car me coups chaque voir bras dieu heure aurait coron jamais nuit ouvriers faisait quatre travail jeanlin haut venait elles jeune entre seulement ah toutes nouveau peut ni près face toute enfants pouvait zacharie allait rasseneur silence dès femmes monde eau mineurs ans dix mort route madame voreux dire voulait cinq devait te matin petit puits temps mains cela grève peur point toi abord vers avant bruit mère nom prendre suite bois faim grégoire maison gros semblait main restait cent feu mal seul cria grande mon petite serait trouvait instant loin personne pourtant répondit brusquement disait besoin monsieur mètres négrel malgré vingt coeur regardait tour celui côté demanda soir voilà bout debout faut ou salle chambre choses enfant jours mieux petits veux bonnemort charbon fallait premier long moins quelques noire peine pieds épaules eu grands jambes quoi reste table cet doute porion ailleurs davantage sang seule as reprit voyait bande bouche bête fit rire bonne dehors dos geste misère parlait francs suis ténèbres vu ci six argent fosses froid murmura pierron pris va ventre comment corps cécile entendait entendre mille pourquoi ensuite part peau cependant moment mouquette taille foule lampe quelque sont travers visage mine vie dernier filles lydie fort mois ombre réquillart sentait souvarine dessus galerie noir oh ont ciel dis force justement lit ouvrier partie tenait vent montait nez aller bébert chemin gorge passer peuple surtout assez deneulin directeur donner dut ensemble eût fin houille chose cri dernière mettre pu vrai alzire attendait bourgeois café colère hein marchiennes passait quarante sais sûr tant arrivait berline bientôt vieille attendre bataille berlines besogne dû savait soleil allaient grosse huit longtemps manger mot parler cage camarade famille gauche gendarmes mur pierronne soupe ton continua eh parole pièce rouge terri veine vide aperçut autour ayant briques chair continuait demi furent lampes mêmes oeil place simplement telle train veille celle chacun effet estelle fini ici minutes pays tard trou cheval cou droite fer flot ingénieur ma maigrat maître premiers sortir tombait voie beau brûlé coin crever descendre devenait finit guère jean laisser mineur neuf parce plaine possible tas tiens chaud dansaert gens idées machine raison échelles arrêta beaucoup droit henri lentement paroles soldats terrible basse caisse ceux galeries garçon lénore mis mots mouque odeur ordre oreilles philomène poussait regard rendre charbonniers cinquante fatigue larmes mit sorte allons calme cheminée donnait journée libre mourir parmi parut première pâle quelle répétait souffle vivre écoutait assis bart cheveux criait forêt genoux ménage oreille pauvre pavé repris resta savoir sept sommes vandame violemment énorme accrochage années aujourd canal cents chaleur chandelle désir es hui justice pluchart sortait soufflait tranquille vague venir vit voulu voulut boire chemise chercher chope corons coucher crâne dents entendit espoir longue mouquet murs nouvelle prenait uns venaient veste vêtements auraient blanche faisaient fenêtre fût lendemain lieu maigre mari pied pierres propre regarda trente vas ancien bouteloup bêtes chaise course disant fallut hors joie mes mettait monter muette nos partir pauvres plein poings porions portes sol tellement arrivaient cages cesse crainte donné grandes laissait malaise mauvais membres misérables paris poitrine pouvoir prit présent routes répondre votre autant bonheur descente envie existence histoire juste notre paquet plan poing prise regards rentrer restaient rester ta êtes alla bière bons courage criant cris croyait câbles doucement entrer furieux gardait horizon immobile jetait morte nus paix passé presque put resté répéta rêve sabots tenir tomba tomber tournait têtes victoire vides voisine vue cochon entière entra frisson haleine heureux inquiétude large lumière maisons marche masse moitié montrait parla parti passa pleine politique roches seuls souvent tel tirait trouvaient vite été affaire arrière aucun battre belle boisage carreau casser cause comprendre coude devaient estaminet fenêtres haveurs herscheuse immense lèvres maman marchait mesure midi nouvelles ouverte payer plaisir pluie pommes pouvaient refusait retourner revenait sueur vivait vois voiture voyant éclata acheva affaires arrêter avez baraque bord boue brusque centimes champs chefs compte culotte cuvelage dame descendait dormait décida emporta empêcher figure fils grosses grévistes internationale malheur parfois quinze rage sombre sommeil sourde surprise tranquillement tuer vaste violence écoute ajouta attends brave buvait chantiers clarté côte faisant jusque laine leva lors machineur mangeait menaçait mince neige os partout passaient pierre quel recette revint roche répondait sale semaine société soldat sorti tourner travailleurs trouva vais vos également allez anciens arriva attendant avais avons capitaine déclara désespéré dîner fous goyot jeanne jeta kilomètres laisse lettre lune lâches mariage menace mise monta morceau pareil phrases piolaine question quinzaine regardaient reins régie révolte sentir sera souffrait souffrance suivi terres toit trouvé unique venue veuve voyons âge église achevait aise avantage cadavre causer chemins chevaux commençait compter couteau cuisses dalles dedans demandait direction déjeuner délégués effort entier extraction façon fonte habitude herscheuses histoires honte jardin longues lourd mangé nombre ouvrir perdu pompe puisque rapide risquer rouges secours songeait sortie sortit suivait tombée travailler vacarme viens voies voyaient bâtiments bêtises campagne chef cherchait chien chute courant dimanche doigts désastre fiche foutre fuite garder haute inutile laissé lille lucie lutte lâche lâcher malade messieurs noires paie pente pièces poussière quitter rancune regarder reprendre roulage semblaient sonnaient tirer venu viande voulez échine écria arbres armée blanc buffet clair continuaient courait criblage crise croire croissante dames demeurait escalier ferait finissait fortune galibots hâte jardins jeter marie`,`-7257,1579,1699,41,110,655,664,150,193,158,287,108,64,52,132,2,14,3,32,14,96,20,16,150,72,55,19,7,2,67,66,22,6,35,28,28,15,3,38,42,2,11,2,17,27,17,24,13,10,7,5,6,10,8,4,5,14,9,11,8,20,,12,5,,7,2,6,18,1,1,,1,5,3,,6,4,7,7,2,1,2,1,1,4,,1,1,,4,1,1,1,1,1,1,2,,7,2,1,,1,1,,2,3,,2,,,1,1,,,3,,,1,,,2,1,,1,,4,,,1,,2,,2,1,,2,1,,1,,,1,,,,1,3,,,1,1,,2,,3,,2,,1,,1,,1,,1,,1,1,1,,1,,,1,,2,,,4,1,,1,,1,,,1,,,,1,1,,,,,1,,2,,,,,,1,,1,,2,,1,1,1,,,,1,1,,,,,1,,,,,1,,1,,,,1,,1,,,1,,,,,1,,,,,1,,,,,,,1,,,,1,,,1,,,,1,,1,,,,1,,,1,,,,1,,,1,,,,,1,,,,,,1,,,,1,,1,,,,,,,,1,,,,,,,1,,,1,,,,1,,,,,,1,,1,,,1,,,,,,1,,,,,1,,,,,,,,,1,,1,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,,,,1,,,,1,,,,,,,1,,,,,,,1,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,`)};
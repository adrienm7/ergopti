function layoutAnalysisCorpusTable(columns,counts){var table={};var plain=counts.charAt(0)===`=`;var steps=(plain?counts.slice(1):counts).split(`,`);var rows=steps.length;var words=typeof columns===`string`?columns.split(` `):null;var parts=words?[words]:columns.map(function(column){return column.length===rows?column:Array.from(column)});var first=parts[0],second=parts[1],third=parts[2];var count=0;for(var i=0;i<rows;i++){count=plain?Number(steps[i]):steps[i]===``?count:count-Number(steps[i]);table[third?first[i]+second[i]+third[i]:second?first[i]+second[i]:first[i]]=count}return table}var LAYOUT_ANALYSIS_CORPORA=typeof LAYOUT_ANALYSIS_CORPORA===`object`?LAYOUT_ANALYSIS_CORPORA:{};LAYOUT_ANALYSIS_CORPORA[`it_de_amicis_ricordi`]={"chars":layoutAnalysisCorpusTable([`0123456789 aeionrltscdumpv,ghfbz.'q—è_;:EàùòMIAC!SLìPNDTG?QVRBUO“„F*È()\xA0Hª-jZºy[]ék=xîôJKWXÀêí%Ìâçúü`],`-40,-54,50,3,3,-1,11,2,-16,30,-96455,43611,770,3000,6048,10633,2965,694,1733,3963,1102,4073,2123,2469,340,3515,261,706,2842,193,832,674,16,242,921,1335,372,68,36,142,11,24,7,16,88,82,7,3,78,59,15,26,7,37,52,40,15,21,14,18,2,1,3,1,,,21,36,40,14,,9,3,2,9,14,1,2,1,1,,,1,3,1,,,1,,,,,,,1,,,,,`),"bigrams":layoutAnalysisCorpusTable([`1111111111222222222233333333344444444555555566666667777788888888889999eaio  ,   e orcadrntlnricel a o atn uetdlatltihlrsiseosnn m pvm sdsqmtcvcoian  dip.en   poopliupcasegricamsuiaigi vtvlealfs'uu—azhner msofue ziodzigbbaeoèbanaro;ciaeeonraogfigef:urnimguubgù.dn'opòi gflàrrie' frbpd'tfgm c neEMablz'ro i !ih obno anu ueì ervuioeurursd _s  zvNaQmiIhi enugma  raar eLp orcCuo?o_àlnUMsEtdi 'sAl„lChv Pc horai .dn esitilCrIaIPeSAuGP elACDs bè oÈS_lloVluI'ioALlsALTiPRTcsuM 'GLSenòVevDf 'DPiS\xA0SSahNìEBRrACLl'BCeoeªBEFT CDFo„F_fmtId _astuz O_asvz MT_hlsESViù .BDGV_cc!HO_ì)Nà AGG_houDI_ez“FIRssòò“)AOO_lt?AEGI__r'NR_!LOST_osì“DEILMTT__i 4CEFRST__des''AAHS_____t““ (.BBEEFR___imoºàù0ACDEGILMNNO___agnpru““(237AACDEILLNRSUV_ampstàè„0AACDEEIIMMPSTU___nou“““““)25;ABCEEIMMOSTU___ajjooptèèù“'((.113457?ABCEEEEEFILNNOOPPRUZ__aglrràè—“  !(),-8AAAAAABCCGGGILLMNNOORSSSTV___adeefmnortuàèèìù—“   ''--..001122589DEEINNOPRSTUU]___abccddlnnpssuyzàìììîòù“““„    !!'''(((-.01344668=?AAACCDDEEEEHHIILLNNNNNNNOOOOOOOOPRSSSSTTUUUVVVWXZ[[[[]____ccddefgiiiklnnprssssttuuvvzzÀàèèô““„     !%'''((((((((((((,,---------------....00011123556778889:;;==?AAABBBBBDDDDDEEEEEEEEEFFGGGGGHIIIIIIIIIIJJKKLLMNOOOOOOOPPRRRSSSSSSSTUUUVZZZZZ____abbbbbbccccdddddeeeeffggggghhhhhiijkkkkklllmmmmmnnooopppppppprrrrrrrrrssstttttuuuuxxyyyyyyzzzªÌâçèééééééééêêììííòòôùúü——“““““““`,`0123456789012345678901234578902346789023567901245671356801234567890135    dc s praneonia oaoinhnllrirmletenlaeetiitoe oeaisltaeuefeaansoouiriea,lvdtvaca ,iqgrosmioseresctl tc,oaamm,ieboui'vctauato giicgt—ppcirdoarv'zgniedi. aznprt uvim.pzs.gaeùrco ldsdmesibg .uguip uEuru nc.zeMfmruriàuobCr_ub abocooldèbA zèSfuf;Pf' Ida L:uvmp:;pgcvì N 'Dhero;uufla;Gpvgh':TQbeuz“falB!òlobz b,,dqnifròdòVèglm pa'u*o'Fo_p!:R_òèU!m!'àzhà _ne_i fia1oàriivOl,È' a.sb?igzo ieh'vbnuo_riuqèòo(haeo„ò,e?'olzAei?u—te?,e,gaofveoìIorq„e udue.'aiu.rpèòìtà2Coòùv'5 M„qòuHerI ò sco„,3ªeIlauìò_ohPo a.4meuL!o,E.AuòsaNIdl.:c,sLrvfè.NbrCVcìETeG.iRpa;)_.puNIEIEIamq7\xA0OneaviTsì),O_MfaìDSfil _a6cºircmoENn„)èq ;. iU'homL'IuNEOR)ò,à.ìlre\xA0 .RduULAAIEACE':h ò.m_!,0DcCO,.LOAOA'TObetìajbgimv.. _uAEDuMBugTOsBdraao-hì,.:!tUdn„ ª..\xA0 _pOIRSTlzAS DOloIuOmIFq-.q',!;;f8Z„l;„c .GLTbtIAlAEIdOàEFZ.suIOPRI!HUqè'-à_rè_l.:?_;;,o'9[,4st,\xA0.\xA0.\xA0]ª., AIpTNipRD.UDN ?Qokò.t,._:_s!n! ìn!:a ;:den;=Kjy)\xA0.:“iuvd]3]ª,ª .. )CSZHR.M!GMVIuEg.U '-ACSèCMPT_cnvETEghm'ÀILS.AEi.Z12Ed.[ghè n_íh. '-èa;-.nè;?rù!_'_èô,. „rvlRu:JWàçé!.!Hy1EFGRT_fmpsè.m18AFPRV_flnopqz;?ru,78,?_ \xA0%ª\xA0,\xA0)]\xA0._eqLS\xA0Bgz.ERly ràéê:ABOPtvx„IRGLRUye,DGUVX_brsauerTèMG,FGSVdthl.NS ,SUbfé.goÌu.Aeou-JWÈ=dstìùú?bkmmnséê=kxy,m,?myì_uâéìjke ,eis?nè,léìî!ljyù ,._téîô!:?hjqéü„-k„-;hqs-;xy.e,_aemr-:î,Tlas _adgltvis?tao_tr?cn!.-ACGTVq`],`-13,9,,-2,1,2,-2,2,-18,18,2,-4,4,-1,,1,,-2,1,1,-1,1,-2,1,1,-2,2,-1,1,-1,,1,,,,-3,3,-9,9,,,-1,,,-1,-2,4,-2,2,,-1,1,,,,-1,1,-1,,1,-2,2,-6,6,-4,4,,-1,1,,-17397,2180,880,1621,2514,976,948,600,700,16,17,575,117,77,25,30,198,138,216,234,27,96,52,92,63,92,36,41,145,40,82,4,30,100,7,58,1,44,34,86,108,39,27,149,25,211,75,3,35,42,65,9,13,3,153,15,26,4,28,15,120,15,209,29,11,27,8,1,15,21,47,3,5,31,6,10,115,2,32,28,56,7,35,40,38,3,24,21,2,5,27,58,14,33,52,37,4,3,33,11,3,,1,2,6,1,10,12,26,57,35,95,44,4,1,57,62,21,3,59,43,8,12,3,9,12,43,5,2,42,35,8,32,22,7,50,5,34,1,6,29,10,14,2,4,10,22,7,6,24,23,1,17,1,1,2,5,3,11,10,9,5,2,9,,8,53,8,4,20,5,2,2,2,1,3,6,7,10,4,12,7,3,12,1,4,3,,15,3,4,2,4,4,7,1,16,26,4,6,7,21,1,9,1,1,4,12,6,5,4,,10,3,,3,,7,28,6,2,4,14,6,,8,,1,16,4,8,2,2,6,8,2,,5,13,25,10,5,,1,5,13,,2,3,1,3,1,,7,4,3,2,,5,2,5,4,1,2,1,3,1,4,1,8,1,5,3,1,2,3,2,6,,2,2,4,1,5,1,3,1,2,5,,1,,4,1,,1,3,1,2,,2,1,,1,2,,2,4,1,,2,1,,2,1,1,,1,,3,3,,,1,3,,,1,1,2,3,,,1,3,,2,,,,1,,,1,1,1,,1,2,2,3,2,2,2,1,3,,1,,1,1,,1,,,1,1,2,1,1,,,1,1,1,1,,1,,,1,1,,,1,,,,1,,,,1,,,,1,,1,1,,,,,,,,1,,,1,,1,,1,,1,1,,1,1,,,1,,1,1,,,1,,,,1,,,,,1,,1,,,,1,,,,,,1,,,,,1,,1,,,,,,,1,,,,,,,1,,,,,,,1,,,,,1,1,,,,,,,,1,,,,,1,,,1,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,1,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`1111111111111111111111111111122222333333445688888888888899   cldht  e  roeoel noel pad  gucaiear,eli n ietiato  q asiee   a viacteouetnn  iae eqnn, iiso am rcee na laeedaa nioaoom ts li ocmu ne p steaztsa avdrs eveeo atl  csp uaa  ataiooi,aailmpeegoioo nlts poesianv eit at,otnaurleic oiorc r,ma l iaeaarat siz,a ns ragriociaiodior cm,p not isgslcenaatiloo do'det oasvei seiins eiadnacovaonoinssatadn.iu ciriiletirciznouv iiteestuupeitlnnnes art.a ,aefoooaraeorspcl ien,iotrvhituceiaocoelp:tiru aiacntgifcmpamoiaiuslo gief adiamgiupr 'dbcn eisvtloce,cduendesf iionor fards amninnfcnmsz braihmcerainoadnr oohrrMairrug eieirgopsdisudcgnoprrllalpra.dooraacmmucprriinrvdbcerai'odm  argpvaioaalrreiaaipncmo is icnt einpsvetorsgir.l'oo,enuu'fuo ,isfntzo u'dlllaiadobdoprsar bserv lmor  ,bmdeo ilrsdlbcelpr,lnr flno rtuzo   cars ctahlnoefsaltuemm;io,rbuosaios Ilmuddnntailms allnssirvcdiimorfgill ,.aaademnsllsaru llr ilnv 'cppr rmrz..ehnoNaaruuo,adl.eeglmnlmtilllru';ivabrr'aefln frsszgrstbbclmm ebis— dfisv anppsdefopuz,Lnu ahilssadeimnqm.abcprrt'aaimnirà ioort !nnrcttcirrnottv .ioorv_afop  .dflnà elmseiimmsmmnprrtv.abcceilceegnpvz dlnorabnpbcpru  'dftEfpufiilmrrstulmmnnoprsuv iioucdegmracmnoprv iiorvvù—cceflm aiimnorrrtQdeipt eeeinr  .gnoruuèfrstò,enraaegi afilntteinnou Qhnoruvdegnnppp ahimm  iinn'bev ,bdggimnt .ccegmnssèò delrrsssèbgs'mnorrv acns_eopprrvaddeirè  'Mabeffllrubccdfiinnppruddepu abehilrszemnorsu— adeehhimprrùadffiimmmnnorttvbbdeloorrstt destvò—acegorsuèù  dfhlmnossuuèoooprrstò bgiinnot.aegilmnpprrrrtt—;aghiilnrsttuz— abbdenprrrsv—   ''bbddeggiilnooprsstuzè  Cccddeggiinnnoopsuù.PUbbcilosuèù ;bdgnrtv—.;Ialmnnnrrrsuuzàò  abdgiilnorstè Cccsv Aaccefillmnosuz'.adeglmnoooprtuuz''abffgiips   ';Mceillnnnprv ?adeehhpuuvzò   '.ccglprtvè—  abcllllopuuuuvzè :Paainnntzò—   ,;adefilorsuuà    ;Egggorrttà     'Ideeegiiilmnnopuz— S_abbddiillnooorrsstuu  '';CCTaacceghiillnprrsstv——— 'Eaaaegiimmnoootuvvòù    hiimnrrrrsstuuuèìò—.EEacccddehinnnoppuvà— ;Laaacdeeeglllmmorsstuuvà  !Eaadefiiiimnnnooppsstuvvzù  Uaiiinnoorrsstuì  aaaaabeeeehilmmmmnnpppèù    'CGaeeegillmnooortuuvvzàè  ';EEFLabbcceeefiiillmnnprtu   ISTaaaeefilnnnpstuuò   .:::;Adddffllnnnrssttuuuuààèì—     ''ABCEabbcccfiiloprruvèìù      ::EPacdeggiiiiillmooprrtuvv—„   ..::Aaacccdddfiilloooprrrrsstuvªùù    !''..;CRR_aaabbcddeeeffgiilllllmmnnoossstttuuuù—    ''ACGPSabbeefggiiilllnnnnnooppprrrsstuv—   '''EHLabbccceeefggllmmooprrrtttuùù———  :CDFMaccddeeefffiiiiimnnnooopprssstuuuuvÈàì—      'ALPP_aacddfffgiiiillmmnoooorrrrrsssssttuuuuuuvèìò——       !'CEENSVVabbcdefghiilllmoooorrrrrsssttuvvzzìì—       ')AEGUVaabccdddeefhhilllllmnooorrrrsssssuuzàò      !',?ABCDEGM_aacccdddeghhiiiillllnnnooorrrsuuuuvzz——         ':DDMPTabcceeffgiiiiilllmnoooqrrrssstttvzzààì„    !!'':;EEMSS__aaaaaaaccdddeiiillllmnnnooopruuvzèùù        !::;AAABCDGGGINS__abbdddeeggggiiiiillmnnnnnnnnnrrrssstttuuuuuuuuzzàìòò—„      !4:;?CDIMMNOPS__abceeefghhiiiiiiiillllllmnnnnooooprsssstttuuuuzzèì—„„            !!''''?ACDDGILMNPT_aaaacddeeeefhiiiiiiilllllllmmnorrrrrssssstttttuuuvvvvòù—               '...AAABCEEEEEEFMPPPRSSSS__aabbbcccddeeeeeffffgghiillllllmmmnnnnnnnnooprrrrrssttuuuvvzzòò—              !'',.:?CCDEGGINNOPR__aaabbcccddddeeffhhiiiiiilllllllmmnnnnoooooopprssttuuuuuuuvvzºÈàìììòòùù—„               !''.2?ACCCDDDDEEEIMOTUV__aaaabbcccddeefffffgggggghhiiiiiiiilllnnnnooooopprrrrssttttttuuuuuuzzÈàèèììùù——„„               '''''(,,.3::;;AAABBCEEFFILLLLMMNOPSSSTU_______abccddeeeeeefffgggggghiiiiiilllllmmmmnnnnooooopppprrrrrsssssttttttuuvvvvzzzÈààì———              '''''..::;;;??AAAABCCCCCDEEEEFGIIILLLPPPQSSSTTTUVVVVVVV_______aaaaaaaaaaabbbbbccccddddddddeeeeeeeeeefffggggggghhhiiiijlllllllmmmnnnnnnnooooooopppprrrrrssssssttttttuuuuuuuuvvzzzzèòòù“                           !!!''''''',,..57??AAAAAAAAABBCCDEEEFFFFHIIIILLMMMNNOOOPPRSSSTTTTTVVV__________aaaaaaaaabbbbcccddddeeeeeeeeeeefffffggggghiiiiiiiiiillllllllmmnnnooopppppprrrrrssssssssssttttttttuuuuuuuuuvvzzzzàìì——“„                             !!!!!'''''(())),..123::;;??AAAAAAAAABBBBBBBBBCCCDDDEEFFGGHIIIIIIIIILLLMMMMMMNNNOOOPPPPPPRRRSSSSSSSSSSSSSTTTTUUVV___________aaaaaaaaaabbbbbbbccccccccccdddddddeeeeeeeeeeeeeeffgggggghhhhiiiiiiiiiiiilllllllllllmmmmmmnnnnnnnnooooooooppprrrrrrrrrrssssssttttttttuuuuuuuvzzzààààààèèìììòù——““““““““„„„„                          !!!!!''''''''''(),,,.........00011148:?AAAAAAAAAAAAAABBCCCCCCCDDDDDDDDDDDEEEEEEEEFFFGGGGGGIILLLLLLMMMMMMMNNNNNNNNNNOOOOOOOPPPPRRRRRRRRRRRSSSSSSSSSSTTTTTTUUUVVVVVVVVZ__________________________aaaaaaaaaaaaaaaaaabbbbbbbbbbccccccddddddddeeeeeeeeeeeefffffffgggggggghhhhiiiiiiiiiiiiiiijlllllllllmmmmmmmmmmnnnnnnnnnnnnnoooooooooooooooopppppppprrrrrrrrrsssssssssstttttttuuuuuuuuuuuuuuuuuuvvvvvvyzzzzzzzzªÈààèèèèìììììòò———“““““““““““““„„                                                            !!!!!!''''''''''''''''''''((())),,-......0001111111222223344445556788:;;???AAAAAAAAAAAAAAAAAAAAAABBCCCCCCCCCDDDDDDDDDDDDDDDEEEEEEEEEEEFFFFFFGGGGGGHHIIIIIIIIIIIIIIIIIIIIILLLLLLLLLLLMMMMMMMNNNNNNNNNNOOOOOOOOOOPPPPPPRRRRRRRRRRRSSSSSSSSSSSSSSSSTTTTTTTTTUUUVZZ[[[[________________________________________________aaaaaaaaaaaaaaaaaaaaaaaaaaabbbbcccccccccccdddddddddeeeeeeeeeeeeeeeeeeeeeffffgggggggghhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiillllllllllllllllmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooopppppppppppqrrrrrrrrrrrrrrrrrssssssssssssssssssssssssssssssssssssttttttttttttttttuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvzzzzzzzzzªªÈÈÈÈààààèèììòôù——““““““““““““““““„„„                                                                                                                                                      !!!!!!!!!!!!!!'''''''''''''''''''''''''(((((((((((((((((((((((((()))))))),,,,,,,,,,-------------------------...................00000000011111111112222222222233334445555555566666666667777777778888888889999::::;;;;;;====?????????????AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAABBBBBBBBBBBBBBBBBBBBBBBBCCCCCCCCCCCCCCCCCCCCCCCCDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEEFFFFFFFFFFGGGGGGGGGGGGGGGGGGGGGGGGHHHHIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIIJJKKLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLLMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMNNNNNNNNNNNNNNNNNNNNNNNNNNNNNOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOOPPPPPPPPPPPPPPPPPPPPPPRRRRRRRRRRRRRRRRRRRRRRRRRSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSTTTTTTTTTTTTTTTTTTTTTTTTTTUUUUUUUUVVVVVVVVVVVVWWZZZZZ]]]_________________________________________________________________________________________________aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaabbbbbbbbbbbbbbbbbbbbbbbbbbbcccccccccccccccccccccccccccccccccdddddddddddddddddddddddddddddddeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeefffffffffffffffffffgggggggggggggggggggggggghhhhhhhhhhhhhhhhhhhhhhiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiiijjjjkkkkkkklllllllllllllllllllllllllllllllllllllllllmmmmmmmmmmmmmmmmmmmmmmmmmmnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnoooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooppppppppppppppppppppppppppprrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrsssssssssssssssssssssssssssssssssssstttttttttttttttttttttttttttttttttttuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuuvvvvvvvvvvvvvvxxyyyyyyzzzzzzzzzzzzzzzzzzzzzzzªªªºÀÀÈÈÈÈÈÌàâçèèèèèèèèèèèèèèèèééééééééêêìììììììììííîîîòòòòôùùùùùúü———————“““““““““““““““““““““““““““““““““““““““““““““““„„„„„„„„„„„`,`0012333444455566677788888889914689013578040122456666788801 dchaieoculede,  neqon,lie elplno,   a  i,aai  el i mnupri trdamlsa not  n adtpln rr uoe co e ptesohssst —lvlvonnfto tnmeprssoan oievirsadtt  iro mceaasvia  rmstlasotrdtn at u  rn  vl 'ai ri n lle oefr.re t ot ùtg e lotlailncctl reiia arvtgt .ilitars a nc tlezri nin.clatviboo rszcrg tga cn  tagontse uideer te nfczsaocf c e  esoms nsdsplrn' . acc i li enienzaleebemu goireo mi  cdrud  a re vnorirdozr iuoalf.bn r atiioeiemmpma n e idanèra hcan rooampgmrsloerMncsaplivciucoetEaobatcrnceàtnas autvdrroitatscpiiara'irmm   eae pizfisssiacdcszirge el mèaramnooanl ogaei;oaeecoaaesvioraeraieg e segniipaiadi loneaeucasva iiaafmaiogs gmiai:enrtaouorarpbainob l ouesi:teies 'ams ; noier g ceaaeosaseo'eivorosralaaatobeccaio'a dag eoonpvg ooiieagioi  i cit cotinztaosonepora;iinsnetn ednai al iaogibvrinlaeaei ei neiitrciaaì;errimtedafiuaoN .bmsocbsi appatrauram eonacoueQderi  neg orvslrp pot rrg ozomen  tero sipuile:miiobeecoaeocibiu'aiasase tiunaieneauoigeconi assidia aitesdpoum erip  uilmaiqn  hefnmtm 'gcuotab aareiam vmnna,sfciag eaea,emceitauaoiimgoiòai viaitgiertunpvzIauamlcaipaho n Cèaoarirormraoeipòceop smia'saanòroa'lheereauzaneLtucsii  loaoeaMddoacp mtou'loeàEcdrri cs ou!alt fooi  sa lrrroeiieecaidb ogoCuoinoeauta èeipslanaeUu:ugvailin oiaiaifaa eigaboae  Cofu aaeo ooeabiiioahdies zfiiovvsio àa Poaica iuluàpbiouidzgtepdmròlobgdineomggeda ncus Ad !vii!bp e liruar'iieiczetiar't rveiaaaPimouu  !imil am  luaaiobddiuas dllinvie Siintaevi_ mhliezel bov'o  ro'glegiueufo osbl gfa aeoe CPuouaieepeupspa toeauoei DÈhaiaiaaebfdiiilaig  eniroeat'a  e ooaeeov   odiaaioeilidta  GIlorabuzirleu,cairfisrc'q.uedopasamia .dnoiaf'bfooinpaailbforepliASse aara d'uuigas rugr'auipoi Ansu 'auce ea  MTgooaaeàtueenòia A o rf'fuea, GIL  uituiu_zobz  ASr  iorvioeu PTdeeinognpo  f aovloco ii.darergpco  .bgpceilsDoao ooo pcireeeotuze buvoe    ogclu ngp'ue?gni ao  ELVV,otuòiooueuocer ,     veiidirè  aedaini  e u lui   qe aaeutuaeiisa RS  _co„f goooeoogpap'mamiie BPnp eu'aizbmotop Ce  bfru_bdpa aaeeufiaee  BCDLeias  viegioigvvorir'ue  SSo   reiabai?dro ?abooitictiBaotouinr.nuaedeoubann Rde     laeofr eetugqèaa aco     AITivhuhuo ?oueeua.eigu ega   FN__iu  dalaàmil  lpr io_nuacuree ..E_    v ieorouuranpòlnroioruouona    CL_ ae ª 'iou ._iuoei_afair rbcdeiounoefcouitu io, BDFuaelhlrt aaaieei_orioìettvze„aaiaduafa ò lsuIho o'ceoluuglraeo vpò bleepirur     Ss riua„aò'udftiuèbcorùigisirviopgmòe gila    1OT___onoiopmoeaualoa.arutu'ic   maeouvefimoìù  ,oprr      EGNVv“ io  eaeebaeu  ii!  eoso  dt euuumsueo io'e   GVooop“ ,  ini guoraeoapiee   ''à'   mgiozapptìaiò :DFgiou a .loiIbia ilauì difeeiadeg 'iseov ilfsugdglooaz   EGHM__isa iooruuieoeooulaoss„apvei.fuuitzefloàèiiu  o GLOz._ai   siau   _gginnei'decdrsegmmoaae _drg noo    FO__afu    hlneeoeirnae Mciu ei oaoou _fmqiz' aceeoouu bò'eiaei egiiovzae.  .   4DRS_ \xA0   re eoohei ; ee bpeiii   cepsu eesuzedeeu cloadaadèiio abeao      ADFSTT__oz“  aeiu  aaei uioarM   eaau aruai _cfnor'emooopbu' aeeruiovvìaiiouadi'aao    15FS______est“o  ºlmsae  NcmsiaaoroaeuìILfriuuaoueì _cgolouuaii   'aiiiaeu  aeefotgqi fntìaeeàgltaeei     (ABEER____n“ ee    aho aunTeroeCI lpeoiiliooòelfoaibfruuùafooosvao,iiu   npuilr,uao acgglseoa              (2ADEGHN__ee“ Ae \xA0 v'ioEUai nrmoLrEe n  ipeiaaooupveeeiuaaaooueeaafgmotv  taefi !fnvougopubbaemoou iirrv'a ; ! . .   ,  3AEIIMeizz“““  AAue        chnooU,hii '''ieouRiitven  :CGLPbeelaò   ccsaelagiioui aopr„aaeglamoè  ioblrr„eioòfiopòfiouu'eeiiuemooruaiu       ABCDMM___au“““AEeou      _   fhriCaaeii   uoi  I'euaooucotaees'aaioooNPVVcim    biilrs„aaeei'aeiaaeioorr ?aainsstvfiogiilooòiii erto'ceiiozeeiaacgiis !)_absaouu alou_afioò,iotuudelrrrvìaeaaoz:  !c    ((11557ABCEIOSV___uz—““    AAEiuu    \xA0. _MMfillnnuAaOaa LzAaeua ACNEIIauaoNhoIeEceuEiooriii.ADRTpqvv„)ghillnuuaeoocio'iru   ))alnrs„aiilè.egnoè )?lllnosù  aioquzio vì lriiopuìamtuìaeeeeituvè'''rruìòacfiilprteoaooz     c      (11117AEEIMOPRSSU____o—“    „ IU_acc .;„ „ª..        DNRdlptOaaaaerruEIaeiu Taeoua .CCINOnneooBaaiiiFIo LgAaiiioaaiCPaaacciopptuITeeOnio  ACHIPflms  begilnqsaaiiiilaaeeeeiiuuaaaeiiu  _bfiimooorvveleeginu  eibeeimooopsàò 'eeeeiiuvì'aaeio 'ceiouu)cfhiiioaee,aabottuuà  _isèeiluuààù  .jmmoreiu   .:_ ; ;o ;  bilmprsv      '.111224AACEELNPS_dios““       ,IO_eioun           ,\xA0 0\xA002\xA0.,       DNTlmrrsveiOaaeiluEEOaeeeiiou DISdlnraiiEaaiuu MAELooà'AIOaioDEITTZeooo  LRhlraaarADIIiiiiiiu''CTeeipuvOUaaeiDOmIaaaiiioI  BCCEFGMNOPQRSabcdflrrtv„  !,_aabefiiinrstuaaeeoruuuucceioo  'eouàè  !'abgmorsuaeiioàèaaeegiou eii)_aceegorstuòùùa adffgouv aeiiiiioò    ':aoorsuz ')?_bceggnnprtuaeiioràà .._eistà bbdgiooìì'aooouò !afiiiijllmnorrst'eiiiv aeiooooì  !n  ..  .:a ; ,;__abcfpprssst ;      (((112222333346669AAADDEGHIILLOPPRRSSU[____afjpsuyè“““    _\xA0 4:AAEIIOOOO_eooouèèluv     t     . .0 .00136.137ª2ª,.8ª  .0  .         GLLNNNRZbbdilmmmrssauAHOaaaeru''''.EIMeiioouu  .DRVdhlpraaeoouAIeeeiau         ACLLNNSTdlnn  '.LOUaeii'BIOaae CEINOeeiè LNR_cgpsvERaiioAEIIOaeeiio.ITacceeghioopuv'EIRToruÀISmeIZ12Ed        !?BCDGGOOSSTTUVVaaabbcceefhllmnppsstvvè„  !).;?__eeefiilmooorrtuuuvaiiu.eiinooouuì,.deeiouì   !!__beiilmmnorsuv„.aeeaeiiiouò    !aeeeiiè   !!)aacdeeiillnopprss„ '_abceefoouuuuì  _aeeipèò ._aeiiiinoosssstuzìò     !'-;_bbddehiiiiorrsvèè„aaaeeeiinsuu     ''bddflmpsvè     !''...;__aaabdeeeeegiilnorstuìò ''aaeeeiotààììò   aaabbeeeefgiorsaaeiiorruèòòô,.aaeeeii       __„?_ ! l:  _aacdeggillmstuv           ((((((((((222222333333344455555556667788889==AAAABBBBBBCCCDDDEFGGGHIIIIJKKLLMNNNOOOOOOOPRRRSSSSSSSTTTUUVVVWZZZZ[___bdddeefghlmooppuvàçé——“““““          !))_     !.4AAEEHIIU__aeeoy““1EFGRT_ccdddddefiillmnnpsè                .m18AFPRV_ccccddflnopqssstz          .....;]ru    ,.038   ,148?]_ 0124578]]ª .3\xA0289  %.0579  .111457\xA0   ,...8\xA0  )0488]\xA0   .   _    eq  LS          ))\xA0       .BCCGGMNNNRRSSTddgilmnnprruz.AEIIIIORaaaeeeiloooorryAACEEIOORRUUaiilooooouuu 'AAEEEIIIOOOaaaaeeeeeioruuàéê        !ABDGGLLLMMNNNPRRRSSTdnprrsv„IRaaeiruuuAAEGIILRUaaeilooooorrruyIIeo           ,CDEEGIILLLMMMNNNNNOOSSTUVX_bddggmnnrstauer ''AAEEEEEIIILLLLOOTaaaaaeeeeiiiooè''''AAEEEEIIIMOOaaaaaaeeeeeiooou''--AADDEEEGNOOSSZaaaeeeioouu               ,CCFGMMNNPPRRSTTVdhllnnprrrrrsstAAARaaeeeehiloooouuuuu.AAAEEEIIIINOOOSTTaaeeiou ',CEEIIOOOOSTUaaabccefiiiimmoooooptuuuéì.EEEEEIIIIOORRTaaeeiiiiouuLLNNNgoÌ''AAEEIaiiiuii.Aeou                  -AAAAAAAAABDDDDEEEEEEFFGIIJLLLNOOPPRSSSSTTTUUW[[aaacccdddeeeffggiiiiimoooppssssttÈ      !)),-----.=?__cccccdddffgghhhikkkllmmnnnnoooprrrrsssstttuvzzz„aaadeeeeeiioooooostuuuìòòùú  .aabeeeehhhiiklmoooootttuuuìòòò  '__eeeeiiiiiimnoooosuuuèéêííò      ')----..;=?_aaaaaccccddeeeeefhhiiiiiiiklllllmmnnnnnnoooooopprssttttttuuuxyzz„„,aaaeeffiiimooouuàè  ,?aeeeghiiilmooooruuyì       _aeeeeeeiuâèèéì     !!'--.:;?_aabbcdddeefgggggijkllopprrrssssssttttuuzààèèòù„aaae ,aaeis        ';?_aaaabbgiiiiilllnoopsstààèìììì ,__aaaabeeeilmooppuèéìîòò         !'--_aaaacddeeeiloorssuzzèèòò       !'',----.??__abdddeeeiiiiiijlmmnnooppprrrrrssssssuuuuyzzù„ ,._aaeeiilooprstuuàààéìîòô     !':?_aaccdeefghiiijmooqrssstuzzzéòü„     '-??aaacdeeegiiklmnoosttuuuuùù„         !!-__aeehiiqrsuuuuuèèììùùù   ''-;__aabbbbdeeefiiiiillllnnoopppprrrrsstvxyìò''aaaeeeioooou.e,_aemr''-:aaaaeeeeiiiiiooouîò  ,        T la         __rrsvv _adgltvis   !.?ootao    ._tr    ?cn  !,.;;-ACGRRTV___aaaaccdeffgggilmnnnooooppppqrrsssstv          :`,`0381258036836924615812456780107133785769320017890145804883 ioe    hnl e  ddt u   anrdlaei n dsc cc  l lsa  s aioeae ct a ale pdmoicap oeie pailan eana sronu istoom ea a toai itee oaei  epl li etr'aimloo aecr nie nneeose'ncrreotcivuutfmiofdeteanùuoolaea'lp,nio irliclrf aivrsorael odohetrasa tp iorlae   manaoi anipio,iactt o aeloesas iiaacirvoi cozstetlritprunse,rtnevgiriztn,oovigilq t esudsaaeieium.nnuigaqeaqneontatisnerarrll,a  tecmaheclurlrEtsmoero nrnzsmtosriu bonen,es rs rpopppfssn—nego  tbèoviba rsmanpdoln,raoeicuccaenaclti lvetrerced aaselneooietrnartaionmravameoadut,tvgrooelicpataihii,dasqniti ,i ig,sraub,g,ba rr na r niacvettora.gMnviti too odovoisosv occtenrracrfizecncglber,  zlàgrilsmaoumni.iolfia cm agnto—ivaeu v'nnreqefhmnrm cpcrlog,vsrmìatllmlufrluezt urbisuqnnpirantp,nnrmnotd—vmdrgibecottiedg',evarel otaoosuggliagcmv tetrlgbomeu stsvarrrosngaimhc,n  ceieiisodeuon,or iaa,iia,b,iosaovnotmfsrarelnduaraaAIn,eonsre opginoCmveldino.fdremireeveobas ecu.ocght,rlrvianeisiami,_ov dtada.trgtatacg v eioae.q,nrgpiitieSsieacidmapleuvpdadefaru—aoirnulisln vlm'Limsar piotfaNtm.s gouzdrcslstliung . Pin,uàibsneeeeeelnilooilton'vui*o ismalamebimmipr cs,eeobrpat,gu zivoei,zgletznicaeniacddEaptnvsi avdaemeuleii.s,ro dosa'gQlo .tiua.psaoovtuclilnoaizes.ornmgvaa ccmittato lnifz n,dns tiemtagèblonàsricbD,,uraimtdihrftfipc.cc dcoac.clodòtu—if oteiezsh bloss osèsrus irpiroozauzueea o,boimurceou uminansMlea e,n ernlpd,ooi a,ti.haaànreeingi;rigzefifotdd la pqvascào, u.ròicetaiecugeiszli rqu.voe èmeo.meciraraa;Apvneuarhl gaf,epooierazvfpmlSiamcs o,aptiiaizèi':gp:reai edrgm  veiurv,dclgsTr so.,.oednabintlgasoCUc oszcecrfibeericinm imalanpe:p lrsoolvtqeu.gmislgp.i,tV.i mgvo iopzaepnpoolologea.haègar.bg_aomnsegb—bcoginb,e,nur'mlFècredg;.pNoootgczi aògnq e.m uiCnfiel:t Iaouèlrlos m,osiic_nounctgevudtnaiurfld .icarS_eC.;igeinPd  ucucoerogè—.blolizaoonfpdmnr_audzstltàcoveoie!tLQr1glrvt_eaaerm rv;cvgsfgeei drs z;gppbce, q pmÈisudvzogò,GhipaudnosccupMbscu—“ulBbgglutc.gneseitEa,a: rho:;bn:biivlioiorztvorarCcdemaiiocògaae,G—oips rriièuc.lnufi gfiureon rm Aiùser.oarubutbeo,leeustpqa ,baf. afgL zett;òvo'sautantasà_gi;;ravga;cznoàtRens—lmbgèuGm;'aau bdp,atmprpsv etuao,srn rtmtpb..dotbfnitcbieCMsllp rpz beoM—molMzz gl:e r,gu  dI.OciePu:tacbsibzo sucg;iusvr_scegnI''pCufG secmnT_ zrce.,,ildu“caio:;vtu_tiìdgpòsuls DeaudbtbiioaS,gl,lgc !òm; :àìa's  ez;umsu:l Tìqftond aut,isthtàs ,Pau Bae!_iiòilltOglcìaio z ; Andeutm uuis,.r!u.b',.era diaeizuqsB8hrLPumc rveòr..lze ,_:tròoidr _“'oq:gosaze;  dq coòavdepÈ3slaa'cMlslmlndnad,cèCu,  Tbce;MPuro?dnziòc!?a,.arilVuodfllsd uDaot“rfdusz;noegzBD“AI,è_CSuh:!izlu',gr u IrhrmcA _.pnn bn,dnsgl iepam..!uvrLhvo!loAomeucoalsgsvuUn2beoeAvglgt pni drov ,cn'_zfu ;eevz_aro!ùe;iap. mcrfn cri i. dsmfvslrl(eR.eh.qu;mIamaòrg_oiog;_bz.duisdilberParVczlrI_qq! dnrmnoafpncahcno.b( vsvsP.luu:oh“:l_c!ddvCe,èl;!c!ntigo,oz;. ff GdS\xA0uevGN—vgNerSnr, na  hczPoumlstRVzrulmm1!oizòa'dfehrvopò:;e,domt.a.:.gbqep4mEepaiDmbapPSzdrfEqp lupioisai AFtbczMmprvlA,òoògm_„a!_daucèV!o„òov:io.?:f„lmo.è:;tmmHL00oìNSfilspd'_dB_ cepr rtTcapndllesl o,laoòeciu;mf B.lenu,ctbsmDNRE:_qò::oAM!ozr?ùhulMiòà bv_;hmudml.gtaDUcsicmaORTnilLblAddIvavEeatI asgooBgàss;fuddz:,uutrrouàgp.di:mqaob: :ls(EGòasuoà dpifihoue .nmmivmtvrvquis5Ae\xA0f'noauEamqrQl H—Crèal EncftoplEe rsoLz;uad:_ziierbnz l.isczìsv?pahè_mòTVuu„lgL.uzòmou_alir_iedvfmavtvao!l è u o Fva CT ihmtIveeuabgpsmrm Mhe5frhrc nlrO ,grDiouc doIeguis'12 ai'revpe:,DGLhr ,digrmvdt;(dmug.!idaò;uc!CD_„ufìò.,.: aier.e_b,te?„?„b;u;uàl„tcsrtnftèMrUU'uBdthtmtvsscfv4coèov MScriraOmssòsMgurràCb.hicgrtiulerancèdleirtoaioola1DENu:tìzf.izfigi!a:;zp!!_uàR..z.ò,uè'lz.ubòe.b :cgF;bòuOaa!??e;c:bpul?dòR_ „vl'm;ps“?ò?b !rpa, _fè,mìcgcgni p:gi:ò Aq o.6EFdn34 \xA0 cAu,Ng''Fbrgo;fiFUcinuugcdCDmu—ªQ BIfuftgtsMnLflALzNcrrid CI  CnntvE,oCt ii,  mso ds.liieiuai. uicqò,flvd!zòi:EiòaITz ,rmfu_.ibro, ,oòi.E,.tuòì?v!FS?„pudiv_IuoTìviò!òd _òìro_!bq„! sa:hio'àc,,;ordzorsrz:l;g'geg RaiBGNd—l126ª.dDlIAouuCPsHUeqv,oDOmn cnnAihoc   v  ªªh“bèPVptETIeeptLblmslaooNSlsrebTtdvi m IOIFNcsgmtOcicnsAMuDInDnatùccmtEAipvorccaer  EmrRialipdro eieitOVrn.!fvuq.f,.buei„!fgib„bg!_b_:;j7E;io?sògrs_uò a.oh.uopq;zl!:,'pè„pd,,aU)cfpfpviou!_?;!Può?ufcò,là :beh,fi e„u„'òfi.dm,:';obeez:_,ev a m.u;;oboè. ,h r ,o o—anaaeiuelmn—8M4.57\xA01ª.NblpzàiITQìp,nenGVadÈmv NraptzgodEGP1ilnqst —— — .—º gUDElmvOZEabmvsvrsRatnverLNLv biemnmoI CilrnrlsNnzùesBA SAnr iRNRsasOT EOIi!.tMcAD!aidepaTICOemnpsvsaeUUdtnopoRDln rELaI nrcnvgAana'i reeehouousohiruiuuo 2I_„;arlre?esòf lg!;.gmòeglz.l?g!eAhOdbon FS_ _eòu.ì.dgu,òd,_:dbdag;zsl_ò ;olpzgbu_ùb.:;_'_eaeilgòd)!!?_fm?,FGSTh ?uzi iìD,..:eu eò,qufèj.a!;dì,_B . )_.,,tourar!_!;A„)uzg.r eo!:?_ocp_:d,._òaa!.baassò!pstoiq no“ .oq_  b “  pupohaareceoef 7OQR[eiuv 93478023ªª 17 Dpt.A.EuLd.EpARAIOmmdghoèe.osrv ,RduHT_l[—q8 Nfrdmclsvevltvr,?ano i—FVo 5abp,eº0aª.\xA0...º .. .  ª  o—ª aeªGCGLOdACsA LCIOOZbid zimoiitde I cinlooAIOa ICOuavltorBI MEE. epm llnsoZNmrsrngEIMPRceflNA L-D.TdldvDGe U Sst vaI NgtrPH .I msz aODE egesiRIocneGV.A f safd ORcahbgoavrtiieh..EO'io  Tb .I]]da3CEUfqrt  rueal_laprumae hnaeai saa'aouaupuieu ,4U.;„_.:„ ,lèdr;u!lm.u  cmò„vòm )?_i_o„dzo  u'ou? ,1NO.„!:a.!;v èè:.ùmv,.e,g;:!;d:b,Scdl_k!:_?v?7IO._;f„tr_„.izì_)nòn ,,y“ „ur?lo)„aelp,op,oio)ì,:B ,)e)ip„ò)p,ctì zu ,56FIN):s_?or òm!?dstp.l è ,,:_f;bo:moic'FGHL_eoò,èluuuòò aeips_ou ]_ .;?eueo?_aezi?„oo?eìè.:.suèfq)fpqtì!„ao:bho!vzer!:?feòb;pu!_;;ò)iòn ,:l  _b!_v!magacdt— .   — Ct .bc rresill'eoirniEot9ViprtuÈ1EGT_fmpsè 02569145789\xA0024%.2567ª04\xA03\xA0 16\xA05LS.Rgu.EIOlyEIOOàêuRAIye._gruerAèO'Eè,.Pdnstl.EO.EIfghé'ERLgAIui.eouEJWÈúèéêhuèni_éaz_ôbô ag!.-AGVq (Beiopqsè  ,,fltuz .9SzvzobsmEIqmqb ai9driaoa'a'aiou,u l'o'ièie _flnpqsu8LNOSTz“.a6 lihoi-eioriuoui-ougotai2367=Zfgoè;?ru„  a  cim ª. )5de  ..  ,5\xA0_...,. .,aº.—],.as.º .. g—ª,.?, .—emp  _º,—Io.,,,].—aeg HPb MRT_ u deaADFGT_isuÈ ,— MSdnor ICOGIODGNATCIRaolrmaiseaote NLALNUCEtuzactgecsuziür.RA.LTMNAIINuctocdiopcnsAiCLDRSANT RTgmrtcfmntfracn li(CGNPRh—!TR AU EOBONSZAAIS,IÀmeaciei.GAgnccugim RLI AIEÌbtogofilnyeiogm .sfALTVgnrst—“ EEITL ,AEIEIO ENOS . TOL...seiinmgqepecaae“AI.NBGNT„.NO'EIOGNIdgnvz-mosbelsuvehuè.N DMNELOE M.eklmucdfmyegmvsAe18GSAI.LOEA.TEIAcszfprc rclABCRT_bdlmnptvè CRAIEMATERNTSETAdèit eoelostpvtGLROitcglsila _hpnprsò BCR.MN EMTOFPSOEIbgctgub[è RGPDN.CLNOIIfmuaeòpubeilai gmpuli!bed. !:ALRCLMSLVAOÀdiclenptnarIT 'EomTaeLNRS.gglroer  rlrAEO567LMNRSbghlmoÈd himnrstvu'oré!dhltxaiuntaeoàanpiuebeotaionoi12luv'euaeortxeoil bnosehnùorceioar (357Qà„,..Acltz\xA0 _!??bkltnìòar ò!,__aes?_ _.frì,_sì,qì„,.l„;qìa',ao:-?uo:;emoij.:;?_ierbdy  , ccs,?oe_ce„âéì!à oi'-?fueou af,.;t EU .!:;?'-?_è„ou)-u„?-gpsvsao;3459HW..PRop\xA0„_ _„!:;uv mnuèì;?_eru!e'):_cl„a'cfsò,l,-.lvì)_lmptlr,!; !,lsò_txee-.:; .:u;e,m-.;a:_u,. .nz  c?hzì )_„ui?_f„écg_ bgmrtuv,l'?adn„!gl!_ o5=HQZ\xA0„ cs„__)„)-bùndìí'br ,.?mso,vàe.î:pì!-.;bl !,_fv.!_ r:?; ,msl !ls,p256KNQezH _ieopqior)iklè èìebuìkt'!.,.;?af  :?pu„ì_f„iiò)„éòg t  .;123JLRVjz_ydq =df„ sí-quqa-go!_b,:rv.:79KOQUZ\xA0!.„F_cn\xA0)\xA0!;st._r,nv!_lnr„aò î!_ r lì!hjuè,dfqèò ,fiaaî ;f  e;b.:_fu_zsòtoem !._, ,rNPRTV_a _,-uuò_ekuyu)?„eì-quì'?t_e'uòa_n AMcflht _)-fòi)-oh)fieòe-i_-h!fmv , Mdefrtuçé _c ,u=ba)uuè_!.;_ì:;.:!.; Gjeit  ,-_dloò,ovza;impu_nuò-ò!:,ltì?dfmpò,e.,t:iu)?„!_e:jvz„r_r , rpoeuf )cfz-:cg:_gir?_cp ,dp eILfmopvIhe_5CEGMRS_—.;eosaes baaiii aEhè_. :;a  drvG. itBè—“ ci(Z m.eqVfhiEeaimqscfgmelafiueormoeeoucprsilouuao'ptvoo DILRShquv `],`-4,3,,,,,,,,,,,,,,,,,,,,-1,,1,-5,5,-3,3,-1,1,,,,,,,,,,,,,,,,,,,-1,,1,,,,,,,,-6580,2296,695,135,10,52,395,45,12,51,126,6,247,73,51,4,72,32,15,17,18,43,122,34,47,65,30,13,1,,1,84,24,50,7,44,17,9,28,7,5,14,28,17,29,3,5,24,4,14,5,8,14,12,1,2,6,17,22,3,3,2,1,1,4,1,16,12,2,2,31,19,3,14,4,1,2,25,9,7,,4,,6,14,9,4,9,8,3,1,11,2,4,4,3,3,2,2,11,7,4,16,,3,4,4,1,,3,3,7,11,8,2,30,,7,,4,7,1,19,8,15,,11,16,,18,1,1,2,8,18,1,1,15,13,3,31,2,8,12,3,3,1,,2,2,2,2,2,,,2,5,1,7,1,,1,1,,,,1,3,8,5,10,3,4,6,,1,8,8,1,1,1,8,2,2,,,2,19,2,5,6,2,9,,1,1,3,1,6,1,,5,3,,4,1,1,,1,,2,,2,,1,1,1,1,2,3,,6,1,1,1,3,5,2,2,,,5,1,1,2,,1,4,3,1,,17,,2,1,,2,,2,,1,,2,5,2,,2,2,2,1,2,6,5,1,4,2,3,1,,1,1,1,,1,,2,1,,2,,,,1,2,3,1,,2,1,1,1,1,2,1,3,3,,2,2,3,3,2,1,3,2,2,,2,,,1,,1,1,1,,1,,,2,2,,1,,1,3,1,,2,2,,1,1,1,,1,2,4,,1,2,,1,,,2,,,,3,1,,1,,1,,3,,,2,1,,,1,1,,2,1,2,2,1,1,3,1,1,1,,2,,1,,1,,1,,1,,2,,1,,2,,1,,2,,1,,1,,,,,1,1,,3,,2,,4,,,,1,,1,,,,1,,,1,,1,,2,,,1,,1,2,,1,,,1,,1,,1,,1,1,,,1,,,1,2,5,,1,2,,1,,1,2,,1,1,,,3,,1,,1,3,,1,,,1,,,1,,,,,1,1,,1,,2,1,,,1,,3,,,1,1,,,,3,,,1,,1,,2,1,1,1,,,1,,,1,1,,1,2,,1,,,1,,1,1,1,,,1,,,,1,,,,1,,,1,,,1,,1,,1,,3,1,,1,2,,,1,,2,,1,,,,1,1,,,,,,,2,,2,,,,1,1,,,,,1,,,,,1,1,1,,,1,,1,,,1,1,,,1,1,,1,,2,,1,,,,1,1,,1,,,1,,,,,1,,1,,1,,1,1,,,1,,,1,,1,,,1,,,,,1,,1,,2,,,1,,,2,,1,,,1,,,,,1,,,1,1,,,,1,,,,2,1,,1,,,,,2,,1,,1,1,,,,,,1,,1,,,1,,,1,,,,,1,,,,,1,,,1,,1,,,1,,1,,,,,,1,,,,1,,,,,1,,,,,2,1,,,,1,,,2,,,1,,,,,1,,,1,,,,1,,,1,,,1,,1,,1,,1,,,,1,,,,,1,,,,,1,,,,,1,,,,,,,1,,,1,,,,,,,1,,,,,1,,,,,,,,,,,1,,,1,,,1,,,,1,,,,,1,,,,,,1,,1,,,1,,,,,,1,,,,,,1,1,,,,1,,,1,,,,1,,,1,,,,,,1,,,,1,,,,1,,,,,,1,,,,,,1,,,,1,,,,,,1,,1,,,,1,,,,,,1,,,,,,1,,,,,,,1,,,,1,,,,,,,1,,,,,,,1,1,,,,,,,,1,,,,,,1,,,1,,,,,,1,,,,,1,,,1,,,,1,,,,,1,,,,,,,1,,,,,1,,,,,,,,2,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,,1,,,,,1,,,,,,1,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,1,,,,,,,,,,1,,,,,1,,,,1,,,,,1,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,1,,,,1,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,1,,,1,,,,,,,1,,,,,1,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"breaks":{"chars":layoutAnalysisCorpusTable([`
`],`-10296`),"bigrams":layoutAnalysisCorpusTable([`eaio

,
.


n




l









r
*—


:!;

ù
è

à?_
ò




ì



uE



0dAI3„
6
18s
'7O245È


9]
)ª


Shtx`,`




d
c
spa
ilmef
 ntruvq—gb
I

MEo


AL
S
CP


N
_UDQV
FGRT

“hBè





O
z


H






([È

1

.Xj



`],`-1532,80,186,,126,176,82,21,50,65,127,47,89,45,5,30,57,14,20,21,33,10,10,4,11,5,1,12,27,20,53,1,3,3,1,5,2,1,1,6,4,7,9,2,3,1,1,9,2,1,2,2,2,3,,3,,1,7,1,,3,1,2,1,2,,,,1,,3,1,1,,1,,,,1,,,,1,,,,1,,,,,1,,,1,,,,,,`),"trigrams":layoutAnalysisCorpusTable([`.

lt
d


elhoe 

o

n
rooeaiarait
,l
na
aeuovten


ii
t
 
oos

ei



a
deri

i *

,eeiieie


oalo
isn
a

a
m,e,

a


,mi

a

i!oe
i




 a
z


.in


deelrs,
i e




iilmo,evaeio
aaens
ceoa
a

cnpaae\xA0,ioaniim
,an
t







aco

ei.?—annu
,eln:




,.



_hhooo


,binoorv
eiiln

ao

,cdeou


no


,aenoos




 ,:ru

 al

..n

 .ll
..;eilnou
,IMau





._ioz







,..;_






.hilnrà







,0I_aoz


,,aeiloràù









;lnrrrvèèù—









,.5iillrò




'.Laeegilnprò






.1368::MUaaabddeeeffnnrrzàèùùù„

















!!,7:;;EIaeeeiiilnoorrrrrtàèèìòùùù——













   ...2::;;;;;?EIORaabcdeeiillnoooorrstuààààèèèììòòòù——





























!.145:::;;;?AAAELOTT]_abeegghiiilllorrrrsuààààèèììòòòùù———




































 !!!!!')....0335689:;;;?DDEEEEFILMOSVX]__aaaaaaaeeefhiiiiiiiillllllmnnoooostuuuuuuuÈààààààèèèèèèèèìììììòòòùùùù———————————„


















































































































   !!!!!!%'''')),,,..........0001111122333333444444455555566666667777788889999:::::;;;;;?????AAAAAAAACCDDEEEEEEEEEIIIIIIIILNNOSSTTVV________aaaaaaaaabcddddeeeeeeeffghiiiiiiilllnoooooooooooopprrrrrrssssssssttuuuuuuuuvxzªªÈÈèèèèìììììììòòòùùùùùù———————————„„„„„„„`,`
cdao id
c
ee,,eeq
—ioue.n.,,
a.
i

ila
p

n
ae
ep
a
ldapas

imn

rsmd
io
o.cf
*
ap
lrno


lns

o
saei

ps
le
i
ms
vda
iùat
Mv



f


tgv—
raIlm.

Ebga


io


i

fsst


a


o



i



afe


clbii
o
i
—






oe


tàLagr
Qcfro

U

_




ec
:




Nbd

APaf
iè
!;
ao
e


:
ee;
e


l!i
E
ae

aagp

ILl
n



ì
Cbsvo


iatè:

r


bmE


e


!!

rog
.a;lAIMhns
.;?o
Aaaaboè



,CRSmnot
o




DPVaacgo

l


iFFN

??:
l
,

DLLSSSceo





i
,

AGMTVaensu

0àò



CPceuè
a


o?
òi


CDPSdo






in

di

dnoau



e




.
BCDRSSTTeeeginpss
_




.


a„

r
è




àòò









AACEEFFLM_eirs.AÈ













.I

aìò




à


'_

uuò


.





,.





AGGHIMVVV_____fiilooosvzÈ““

8










.
A
Iu


o

ai,




ì



.,



















ABBDEGGGHIINOPPRSUUV___deeiioouuz“3





.





5641





Ii



uneA
i...!;







esoa






i




òò
s


„.ù




rì




!;






?


,.




,.


















(((.11AAAAAAABBBBCCCDEEEEEEEFFGGGIIIIIMMNNNOOOOOPRRRSSSSSTTTTVX[[[______________aeehijoossstuuuuuvvz““““““““67I





.


.











?]„037.03]ª1]
02489
023678
2379ª
.01267135683469
135




















ileiAO


!:Odtx


AIOSoàOeh
.EOai


:?AIa






_sò?
,.à




)_ièò





'_

;











)ae



,ì





!è
;





,sò
ò






;





o

:




:
















:`,`
oi

 
e
hd




 ud n
n





d

d
 c
a
cess
c

c
a—ls
a
r
eas
aoacioi'pl
p

aap

 ie



laieeuim
pi


Ilota'
d
seciioni

vrfaem
lmifEMuio
va
loo
rc ar
fup

aAi
rLrapeltc
ept
gnen etes
o
vfui
em
p
n
q
mgmqlnq
snbaa
amleSuee

uPnbv

 rqu
ul
mf—DUoiufElocu


q

Crcu
bmr
l
r
o
stNi

Qrg

gt
puuvvn'uq
orbg
For'a
r
d
so

bVoIMdu'
AfggL—m

tg

eb



  iaufP



Trfitog  CSe
aiiuasiN
uvbmderibgrarv 
—oo
rueot


n
i
dRaeuaeull plocgu
n
a
vieueddèvo—Q


_rsahe'ns
R
_ h

d

riGioatrpU    el

 M

ae




inat
cfbps
Oa'iocoor,cfoo'lbg—

 sls

Sè

L“
C
 _epv


ecmaucft_rhnednaiooptsum


FTV ciacdin—q 

AV


_— Cq
eSè

nq


ail
adsipl

lesB[spalao''IaCGPTVldtàdfldui apSB
  _nt
fuC
 
p




e—

“


G_zBG
EMbf

pfpstlvcmdpsrvACdcdecorU,eruoILa Iia'NsoMbvàbmprbndmas
AEFIMd
HisÈ





 a t—N

cdln



 





1DGPRThG



PRTVhè—
 DLMR

“
Bz“


imnqs

umnuv

gipqrtu
bgs

cntiu

DEGHMNPQUcqa(.HX_È“FRc.0ªDLbimstAeiuAluubcghmszIeERo.NVXgEOOuèglorsEAIeUghpì'.ae..12EILSacflmnorstuepvogamtlqè'clrtv'ôuCT_dimrv


CLOPQU
gir
_dGhè GOcopt












e

















g


















 dqrubqrvèAGLMPMmoqrs






im





Fbd














(dl





(BLjz“



u


ABCFN




c
FMNS

V“
hACGILNPTVh—


 GS_

cfostv

v
adltuv


a
egds_bo
delrtu
fr
egmo“
FLSVbhilmnp
finpt
`],`-594,223,14,9,18,39,10,27,2,7,7,,4,3,7,3,2,1,,1,4,1,2,2,3,3,9,1,6,8,8,10,1,2,1,1,1,3,1,1,2,,1,1,3,2,1,2,1,1,3,,,3,1,1,1,,1,,,,2,,,,1,1,1,2,,3,,,1,1,3,1,2,3,,1,1,,,1,,,2,,2,1,,,2,1,,3,2,1,,1,2,1,1,1,,1,1,2,,3,1,,,1,1,1,,,1,1,,,1,1,,1,,1,1,,1,,,2,,,,1,,1,,,,,,1,,,,,,,,1,1,2,,1,1,1,,,,,,,,,,1,,,1,,,,1,,,,,,1,,,,1,1,,1,,,1,,1,,,,1,,,1,,1,,,1,,,,1,,1,,,,1,,,,,,,1,,,,1,,,1,,,,1,,,,,1,1,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,1,,,,,,,,1,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,1,,,,,1,,,,,,1,,,,,,,,,,1,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)},"analysers":{"genkey":{"skipgrams":layoutAnalysisCorpusTable([`aaaoeeaceiiliianeooeopsesdsnncgrnisstcrrotrutimualtcartastricltcnapeurtglladurcnucnpemmicmpppsgoqsamilvcnirddlomnimdppqeovudlfrzgroedae'rdpsvufngvdavdovsgtcroqbrtvfesmapamffvuelsrucftartlatvrbbrfri'tlifaiobbvnfazbnoidisniicmcmblgesuvnmzdcelpspve.nsbaden'dmlbgoupl'fe'ztoceolst'rcrsmeroiazhrfo'utngm'idgvoultd'bifosq'vqa'p'uzcptthpenehbligohggcqsggmlnoplqsliavudm'bzclpbdohun'sdecauzhlnf''hzevgsdphcpucfdd-mgq-m-fbguduippvfnnntvu-ebcauqbtgr''lhamuzuhniovv-fblftzp-htphhgobtbq-su-tbhrzhqfsm'-lignbuzcrdhhcmabzl/'qzq-heov-sgqhzzzqffg'-'-dmctpu-g-mnrzg-dvm-qd-v''zfqobes--hj-zifz-zzqhdofb'zvjp.p-ghqqbjbhzlqf-hn.jk-..jkmh,..abjkmtqbkqvky''my,;abeghjjjknrrsvwwxxyy.efqqjvio.kyhw;efghijjkmuxyyy-w--;acgjnpsvvxy.qkj;jkswxy-;lxq-kxiwyww`,`eioetaaeeeoaaitooioiarolelaienioaniroiiataeartnlceialntrn,trroeonnesisnairdet,m,olrirtaltiostlonetsr,nnslscaitrotceranansren,rmonvczs,cnrtc,entsrloztv,omespddllglsadgsvlmlcnar,suls,e.u.v'gciznebip.rmumspppiav.obaomldcusuvghgv,tgtppcccdn,ducddgdb.vcr.umhlmc.cz.,vmslga,dmc.gvv;tuuf.zv;uzheahgzmdz;lmo;gu,vgzgpcshmhzivgsfezi'i.,upom'gh,mlf,fevszn;dm.hzbubtb;b;mmdvpbtgdp,z;nvdgh.;;'.rrppufdi.f.gffft'hbfdb;a;coiuozd.z'h-.bb,b'-bzue-zbq;dg-b-bu-s-bf;pufq-u;rvufb/l'nmf;gz;'vh.cu-ql'fl/c.r.'hztq/f/h-s-q-;dq-/;v/.,,ugsv//hc/phcgmd';h'hhq'qf/q-/-hm/q'--dhpp.u/p-'.pq.q-qqvb-ugb'-'ffz;/jjf/;h/-/,q,/p/vqr'f/kz/xkjasezrual'h./;jj,pyj-paqq,,-/kraukyxy'cmnsykykjer-ropbkppm.'xkinnbley'qqj;kmqkcbleqo;ksyxjikkjfyialbr/tliyptijixuf/omksski`],`=6618.6328125,6497.16796875,6481.80078125,5922.00390625,5881.71875,5578.33984375,5556.10546875,5445.93359375,4878.953125,4844.58203125,4724.59765625,4568.36328125,4539.80078125,4482.50390625,4403.328125,4309.3359375,4068.1953125,4063.03515625,4056.03515625,4047.93359375,4030.5234375,3879.56640625,3691.33203125,3635.234375,3622.20703125,3608.92578125,3599.421875,3529.78515625,3444.875,3366.1796875,3354.16796875,3330.828125,3301.0703125,3290.44921875,3288.41796875,3282.57421875,3277.078125,3242.94921875,3186.84765625,3184.578125,3139.24609375,3062.13671875,2932.52734375,2882.5703125,2825.97265625,2804.5546875,2748.578125,2670.6484375,2621.52734375,2567.53125,2551.203125,2522.24609375,2497.25390625,2471.140625,2456.48828125,2434.8828125,2381.5859375,2337.49609375,2307.68359375,2296.91015625,2280.8125,2279.7265625,2270.4296875,2263.671875,2260.85546875,2236.92578125,2196.66796875,2106.30859375,2091.31640625,2059.0859375,2045.9765625,2030.47265625,1989.359375,1970.36328125,1939.16796875,1871.8046875,1807.96875,1805.453125,1803.2734375,1802.03125,1785.7109375,1768.2109375,1758.83203125,1750.890625,1716.4609375,1700.39453125,1700.09765625,1672.32421875,1653.4609375,1653.1484375,1649.08984375,1646.20703125,1642.55078125,1639.91796875,1636.7890625,1625.51953125,1618.37890625,1588.2265625,1540.33984375,1533.08203125,1529.34375,1493.625,1490.9609375,1483.9453125,1472.3125,1470.2265625,1466.8984375,1466.76953125,1465.27734375,1464.234375,1464.12890625,1420.19921875,1409.77734375,1403.3984375,1384.23828125,1369.33984375,1368.875,1326.64453125,1326.11328125,1315.19140625,1310.04296875,1278.8828125,1268.34765625,1266.6171875,1228.09375,1194.34765625,1186.51953125,1168.4921875,1137.7265625,1133.73046875,1130.2109375,1114.98046875,1100.78125,1087.4765625,1079.19140625,1069.1796875,1039.015625,1016.609375,1014.1015625,1010.828125,1009.984375,1007.42578125,1006.41796875,992.34375,991.48046875,987.94921875,976.4453125,968.96484375,956.59375,945.01953125,943.75,941.359375,915.57421875,912.20703125,907.96484375,906.45703125,904.18359375,893.5078125,891.51171875,887.7421875,868.578125,868.5703125,859.203125,858.97265625,854.33984375,843.20703125,837.05078125,830.69140625,830.0078125,829.59765625,828.0859375,826.23046875,823.00390625,819.65234375,816.25,815.734375,809.93359375,804.6328125,804.55859375,804.3828125,795.3359375,793.76953125,784.8203125,775.8828125,763.87890625,761.796875,755.09375,750.734375,749.6796875,739.69140625,738.86328125,735.85546875,720.3046875,716.9375,710.140625,707.375,706.85546875,706.2890625,703.20703125,702.3359375,699.30859375,694.82421875,694.265625,686.375,671.5078125,671.36328125,668.8359375,660.05078125,653.4765625,647.1953125,642.734375,628.4453125,625.9609375,619.58984375,617.73828125,617.55859375,617.44140625,611.734375,611.26953125,610.015625,609.4453125,608.55078125,596.10546875,594.484375,589.28515625,582.91796875,577.26171875,576.1953125,572.08203125,568.79296875,552.59375,548.78125,545.44921875,543.26171875,540.58203125,530.859375,529.6015625,526.359375,513.55078125,511.94921875,511.42578125,502.83203125,502.3515625,501.34765625,498.71875,494.5,491.58984375,490.60546875,483.01171875,476.70703125,475.91015625,471.5859375,462.046875,461.34765625,461.16015625,457.3828125,446.2734375,440.078125,437.30078125,435.6328125,431.39453125,429.76953125,428.3203125,424.85546875,422.43359375,415.2421875,414.86328125,414.27734375,412.9765625,412.859375,411.296875,410.1796875,409.3984375,409.24609375,407.6484375,401.3671875,393.0703125,377.8671875,375.078125,372.9375,370,367.5546875,367.50390625,364.63671875,363.30078125,361.390625,354.83203125,354.07421875,353.59375,348.2734375,345.703125,341.68359375,339.8046875,338.28515625,328.875,317.87109375,316.38671875,315.4296875,315.28125,314.28515625,313.96484375,311.07421875,309.50390625,308.97265625,306.3203125,304.9609375,304.83203125,295.65234375,294.5390625,293.26171875,292.3828125,292.08984375,291.41796875,286.3359375,283.68359375,283.51171875,282.640625,281.5390625,280.6875,278.78125,278.2109375,277.25,276.1875,273.9375,272.55859375,269.80859375,264.1484375,261.3125,260.61328125,259.140625,259.08203125,258.5625,252.44921875,244.015625,243.66015625,243.54296875,241.7265625,241.578125,239.359375,237.05859375,233.8984375,231.07421875,226.45703125,226.04296875,225.94921875,223.6015625,221.5546875,218.625,214.59765625,214.4453125,214.3046875,211.51171875,208.640625,208.09375,207.38671875,206.59375,204.7109375,202.640625,201.70703125,192.38671875,186.34765625,183.5390625,182.5546875,182,180.0234375,178.5,177.27734375,174.921875,174.74609375,173.07421875,165.28125,164.5078125,164.44140625,164.09375,163.7890625,162.92578125,161.80859375,158.43359375,156.87890625,155.6875,152.83203125,151.046875,150.1015625,142.671875,139.171875,139.15625,137.15625,136.98828125,135.25390625,132.14453125,130.3046875,128.671875,128.640625,125.3515625,123.8046875,122.21875,121.51171875,121.328125,119.53125,119.328125,116.625,116.6015625,116.5390625,114.7421875,114.0703125,109.7265625,109.2265625,107.4765625,106.75390625,106.06640625,104.578125,104.31640625,102.578125,101.07421875,100.39453125,100.06640625,99.8359375,98.69921875,98.2265625,95.9765625,95.09375,93.58203125,93.421875,92.703125,92.53125,90.3671875,87.91796875,87.90625,85.56640625,85.30859375,84.8046875,84.296875,82.8125,82.4453125,81.734375,80.7734375,79.93359375,78.984375,77.859375,76.66015625,74.953125,74.08203125,73.90625,72.03515625,71.859375,71.26171875,71.078125,67.7265625,67.5625,66.421875,66,65.73828125,64.71484375,64.3984375,63.78125,62.66796875,62.0703125,61.87890625,61.578125,58.25,57.78125,57.6875,55.35546875,55,54.375,54.37109375,53.65625,52.84375,50.9765625,49.75,49.59375,49.1796875,48.58203125,48.0625,48.046875,47.96484375,47.71875,47.09375,46.765625,46.578125,45.42578125,44.73828125,44.703125,43.4296875,42.9765625,41.0703125,39.84375,39.59375,37.21484375,34.42578125,34.25,33.81640625,33.75,32.6484375,31.83203125,31.38671875,31.36328125,30.3125,30.03125,29.4609375,28.91015625,28.15625,27.75,26.609375,26.10546875,26.0703125,25.734375,25.6015625,24,23.5546875,23.40234375,22.6875,22.10546875,21.8046875,21.6875,21.4375,21.2421875,20.75,19.859375,19.84375,19.3125,18.69921875,17.875,17.53125,17.39453125,16.9453125,16.71875,15.97265625,15.3984375,15.375,15.0078125,14.76953125,14.625,14.25,14.1875,13.875,13.796875,13.765625,13.59375,13.2109375,13.171875,12.984375,12.9140625,12.58984375,12.5625,12.5,12.390625,11.2890625,11.25390625,10.7734375,10.59375,10.40625,9.6796875,9.65625,9.5234375,9.484375,9.4296875,9.125,8.8046875,8.5,8.125,7.83203125,7.6875,7.61328125,7.53125,7.375,6.8125,6.3125,6.140625,6,5.875,5.8125,5.6953125,5.35546875,5.25,5.22265625,4.5,4.2578125,4.23828125,4.0625,4,4,3.96875,3.9609375,3.39453125,3.2578125,3.22265625,3.171875,3.0546875,3,3,2.93359375,2.8671875,2.8125,2.5625,2.52734375,2.5,2.5,2.25,2.25,2.25,2.0625,2.05859375,2.03515625,2,2,2,1.875,1.875,1.84375,1.76171875,1.75,1.75,1.75,1.75,1.75,1.6875,1.5,1.5,1.5,1.5,1.5,1.5,1.5,1.5,1.5,1.48828125,1.3828125,1.375,1.296875,1.296875,1.25,1.25,1.12890625,1.0625,1.0625,1.0625,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,1,0.9375,0.90625,0.828125,0.80078125,0.79296875,0.75,0.75,0.625,0.625,0.5859375,0.5625,0.5625,0.546875,0.53125,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.5,0.40625,0.375,0.3125,0.30859375,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.25,0.234375,0.203125,0.1875,0.15625,0.125,0.125,0.125,0.125,0.125,0.125,0.125,0.0625,0.0625,0.0625,0.0625,0.05078125,0.03125,0.03125,0.03125,0.015625,0.015625,0.015625,0.0078125,0.00390625`)},"oxeylyzer":{"chars":494186,"totals":{"bigrams":397057,"skipgrams":[398062,407104,405955],"trigrams":306598},"bigrams":layoutAnalysisCorpusTable([`1111111111222222222233333333344444444555555566666667777788888888889999ecoradrlntricelaaoutnetdlatltirhsseiosnnmmpvqmdissctcvaondpipenooplipucasmsigecauiaigvitvleasfl'uuazhenrmsofeuzdiozibgbbaeoanarcoeiaegonrgafoefurgnimuugbd.n'oplifgirer'fbfpr'gdmcbnealz'roiiboanonueruvieururszvmahiiemnugararepcucoo-lnshdsllvhrstlsueibao-llluv-oslc-'f-h-re-e--oaouzz-s-eo--1-u''-0ss--1l-/-'--is''es9or'-09n''7ot'''0jou-2ajt'-/3499adglrr059aeenntu''''-.28accddhipsxz'-./014689999[[[]ceefgikkllnpsssuvwz'',,-----...0017899999999;;;abbbbbcccddeeeffggiiijjkkkklmmnoopppprrrssttttttuuuuxyyyyyz`,`0123456789012345678901234578902346789023567901245671356801234567890135roneniaaooinhnlrlrnetlaeetiitooeeisaltaeaeeauiolosariev,daaco,ismiosreescoatltc,amm,ioeui'vcuatatogiigctppcidra'rvzgineadi.znprutmvi.apzsr.egcoldesdmsigbu.guipuuru.nzceurfumiorbroubbcooldbzufff;'daumvp;pgcv'eru;af;p'vghubezfllb'zb,dqfodgmpu'pm'zvfoilh'.sbgz'pebvqchlm,ifqvealuohv'uuqsuo;t-n,csd,dlfg.fe.rpboq,-rh.cq.lq.e,gv.-mbmt0aajh.ao,f1-..dn-..q',;.lq'--rl.,4dn/,],k.t,mu-sn...[]03],..fiuv12d.n1x.y'ae.;.n;hr'.i,qy.m-8jwz;ru78,,]-.gmprst-eq=.dstybkmns=ky,m,mjkxeu,irsn,lljy,.hthjq-k-.;hqs-;xye,aemr-`],`-15,10,1,-2,1,2,-2,2,-18,18,2,-4,4,-1,,1,,-2,1,1,-1,1,-2,1,1,-2,2,-1,1,-1,,1,,,,-3,3,-9,9,,,-1,,,-1,-2,4,-2,2,,-1,1,,,,-1,1,-1,,1,-2,2,-6,6,-4,4,,-2,2,,-7068,772,32,63,13,176,207,347,52,14,164,64,70,156,52,121,117,48,107,13,37,105,33,38,110,91,10,152,40,157,133,2,40,38,60,,11,129,38,3,35,13,87,68,124,68,57,7,2,15,19,24,6,26,65,18,127,33,21,53,83,8,33,62,30,12,23,66,42,8,8,25,19,2,6,8,7,15,5,13,23,11,41,65,23,97,18,11,56,28,52,53,30,7,14,12,21,4,51,2,45,6,29,40,31,32,19,6,1,32,44,12,2,,15,21,2,8,6,25,7,13,16,5,5,1,16,7,,16,2,1,10,48,7,9,7,16,1,1,1,7,6,25,3,13,,4,7,6,10,4,1,1,17,5,3,6,7,7,9,6,4,47,8,7,3,3,14,5,2,4,1,10,1,2,8,4,31,2,6,26,6,15,1,12,1,8,11,21,21,11,1,4,17,4,3,8,6,2,5,4,3,5,4,1,4,16,6,3,1,2,5,8,2,5,,4,2,6,5,1,4,1,3,2,5,1,,2,2,5,,2,1,4,2,5,1,2,1,8,4,2,3,11,7,2,2,3,3,,2,1,1,1,,1,1,,,1,2,2,1,2,5,1,2,1,2,1,,1,,1,3,,,,,1,,1,1,,3,,,1,1,1,,,1,,,1,,,,1,,1,1,1,,,,1,1,,,1,,,1,,,,,1,,,,,1,,,,,,,1,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),"skipgrams":[layoutAnalysisCorpusTable([`11111111112222233333445568888888999eoaeaeiocaaaaaenloipeeeoiigocnanaoiiedisnsmiostsiutsuiocraeetirrtlr,acionrcqlrtttargsnelaruiqvt,canpmornuenrnldsvzogeaceracmfcilaeup'dinnolappilddrnvlpleepd,ulrluembdrooa,dsievgfsnfcvt,rlisostu,cdtmtlzmmc,maumftrprpl'tipbirnsenlodfcvdcvg.rfvbnu,gnrb',mbompomdvbnblrp,'bdidnflnurszfhfehdnigms'mcoos,,spdo'bfubml,g;tvgtvgzh;tlf,l,thl,aizvilt'bcpslcrfvsu,ozqpu'cgvmvdhssnue'puc'at,'ou',do;egm.niehlzrg;uz;e';chz-a--';a-degv;do;pcsufoabsguhn;v'poicu;h;cpubemou'-ima'abftbhs1fmt-bbf'fgp--tz1d;g1bhzz1;h-1;dgvhsuh;chsz;pz--/11;'-1ggqu-/bmo1z--19;;beflpv'//fhhhz--/1i-.2ahz,-1ep..//19gt..11;ijmrrv'''-...//0bdgnsz-..//0999;[dehhlmotuz---......//011138addhmnstuvy'''------....///000111125566678999[[aefghikllooqsstzz''',,,--..........////000000000113344455777788899999===aaaaaabbbcceeeefgghhhhiijjjjjkkkkkllllmmnnnnnnoopprrrrstuvwwxxyyyyzz`,`01234567890135756789230500145789389teeailaaectdaosoaiereiddioionilastsnclceeontcarrdloiapsiippo,roaaencmrlpnsmerentirtanlnon,tmaneelurernc,imsmtirlrolouforvgsaraftvzoinevucrnbsog,vslmlsncgftidn'dpsbolngumzsa,uvsnnmpctvsppm,ufgveaht.lluaeipitqrsamba.lgrcbcnqrvtqhvgut,ccvde.fstrgcmr.zelngab,gvd,eidtbudlsom.oqe.fghp,gao;,gbhzmcmcu;qduf.vpzvml'szdqumdglg,tiee;hitfrzozg;;eazlucc.zsqd;mmhmv1niu,ocmi.oznvb;vhg,b'p1pod-dab.hp1vv-z1,r;rqsiptc.fuzi.i-aotl.ef-g.nb,apgffu.,,;,qu'szi'/-;udttfbzu/u'.eu/bhu/zbbb.zed;'ngdzb,c.lrflc;qb.fg;cmfsda-d.;z'h1vbl-vgmucs.inrz9s'do;'nvh0pghtloho.0.1;u-cev;mvm.piq01d.0csh2d'fcemsfa;h4uoub'uf'-p'hqmimspqc;-h-q'-tvuvd'hi']j7pq--jq-pbfv1alnpqdli-gv.,2'hdp1111ba,8;,36gqx,5boago-0e,[ht,.o,.gaeenuae49;fk7lky56'/]-bf.19.8z57/2367;=fgr,-ft.flmnpqsu/bae,.]as,emp.]o,dglrdls'357jk-jy-/345x-/y'-bf5=,acms,aeps/256ky238=jy79-h/1ky[=jjerar-opr-z`],`-6,1,1,1,,-1,-5,8,-7,6,1,,-1,1,,-7,7,-1,1,,,,,,,-3,1,1,1,,-2,2,,,,-5611,322,293,178,112,83,404,68,94,25,52,83,62,34,133,36,3,12,70,102,3,63,18,69,22,153,153,91,10,106,17,11,4,18,38,18,1,5,68,79,36,36,50,13,16,47,12,59,12,13,26,38,3,55,8,25,22,34,41,13,34,29,27,14,4,20,39,8,7,39,17,36,4,23,37,88,16,40,22,10,7,14,29,9,8,41,6,4,13,16,8,4,3,3,1,1,38,4,20,9,4,28,4,4,4,19,4,9,1,9,4,,1,13,3,13,31,4,2,8,17,5,4,2,12,1,6,2,9,9,8,4,9,12,3,1,40,3,1,8,14,4,7,,1,4,16,2,5,3,11,3,2,10,14,2,1,,10,9,13,3,1,4,10,5,11,3,1,15,9,4,15,14,5,2,1,8,,2,6,1,,2,2,1,4,6,1,6,,1,1,9,2,2,1,1,6,5,5,4,,4,1,1,3,1,2,2,,11,4,6,5,1,6,,3,2,2,5,17,1,5,5,1,5,,11,6,1,,3,8,,2,6,9,3,4,6,1,,1,,,13,1,7,,2,6,,2,,6,4,11,3,7,,1,3,,6,7,3,3,7,1,12,,1,1,4,5,4,2,5,3,4,8,4,7,4,1,1,1,4,,1,1,1,,3,2,1,1,1,4,1,1,3,2,,5,1,1,2,1,6,4,1,,2,,2,1,4,1,1,1,3,1,4,,1,1,2,1,4,,1,,2,4,,2,2,,,3,,2,2,,1,6,1,,2,3,1,3,1,2,2,,,,3,4,3,,,2,2,2,1,1,2,,1,2,2,,2,1,,,3,,1,,1,,1,,1,1,1,1,,,,1,1,1,,,1,2,1,,,,1,1,,1,,1,,,1,,1,,,1,1,,1,1,1,,,1,,3,1,,1,,1,3,1,1,1,1,1,1,1,,2,1,2,,,,2,1,,1,2,1,,,,1,1,1,,,,1,,,1,,1,,1,,1,1,1,,,,1,,1,,1,,1,,1,,,,2,1,,,1,,1,,,,1,,,1,1,,1,,,1,,,1,,,,,,1,,,,,,,1,,,,,1,,1,,,,,,,,,,,,1,,,,,,,,1,,,,,1,,,,,,1,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`111111111239eaeaeeaaiiiiooooraaennreloitridctntalmieriloclttlneisssniasocucnr,mrdrqlsnsnstpnioeacpiluvovionlodrearaeutoalludio,uulpnsettasmv,dnvsmdndptgctevlirdcegrfdlr,mrszmcctpseamp,ladeingeopecnnaouugflslfmarotpivdohcg,qscd'mugpmliiuarooorvf',trmbamsbptlas.qnitsprevbduhvhhurihplbd,bdcdfcghmeiueahdntbmbsbfrbzhnouis'f.,'iv;deghffaftmrtcp'pupggghhntudzuefvtcuhcpliavl.bhvvrth.hu'.'mmggltdnz';o.fbso'mr,nsnohzepz'.zcgvam..og.;fzs''zzv;;cguhp'acblph'.inz'lfce.sq,t';uemmvf',agpru'nz,dz,-grt.-zbclnqdrum-.;cn,ggb,.-bt,-dhi,moq.;pbhbbr-bl1pqt1uvv-qbzfgz..z1uz-hv-rz-;f'd1fvz,-ch,./mslqqsan'-;efmzglp-p-1';;cds,,.//1bd-8dhivvz11;chmcev/fl11fmu-..88;ffoo-/0;ppqu08888;bhls--18899bcinqz//148;abblmtuv-88899dehjntz-/000119;ffggghioqqrv---/000111688899;degjllostvy''-------../01111235779;;=[aabceegiiillooqs,---............///////00000111222445555666677888899999;;=]]]aaabbddeeeeeeeeggiiiiiijjjjjkkkkkkklllmnnoooqqqrrrstuvwxxxyyyzzzz`,`012345789000eiioaoaeeiaoieaoanrneaeranrainlaiiduotclouireseteoulnarrtltliitntoideclriledoosssuccotdcaoca,scn,an'ts,tocthtmtipheeldeushnsvdeeictilan,scrrdlstpmrolmalttuphsucndsppappsoiagmdvvvndpn,rpm'mdcoelmvilp,v,ogspdsnensvcmtcptrrfh.rdmg'.blsaumgne.gucmv,ggengfu,lzgctrnnddmsvqadbiflnq,ucmzppfb,.zcv.gaulzoo.bdlffm'felmriznagbiimrbnzzffvvcfvpdvuetb.gb,bqau;furugq;frz.sfgp;qgivfpanmf,s.b,;aoobcddbzsvq''.zqoczztmsezlb;,ln;mpezs;dfriminbc.u,lqgr-uqrq-qov;g.-dqic1glh;bqfuuv-bbh'b-pszlga.'hue.v;hht;1z.ituq1dfg,pvrz-mc.z1t;-rfrhmhgp-nf1a.g/o;qvoduvbp;ormeqfsbzu/glhqq'ip;uft',,goh-',e11/'d'1,1b;/qm;pnzdgh1h-bb.al.-fmh;/,.1.uv1.--9he.8hrf/-v-hipthv19huep-1o1i,dlsc1-0/.gseneiq/90.-lndevm/;h400/12fruln///rj'qbihnpcgmb-;-hq10/;v0-137hclo'qti.atrvs751-2700j0n./'-48;]z,3v'bmpvde.ena,-ad09/00]/34y355kck.,5q'/012567;[jz-gpqrst0amru,;]-ap.]acgl./ms-icgoqfgosu.qeaeo48j-j0=23467kwy04268=[x;aekn1elmnop9=ky6928j-pz57j'5k/l-bc,bl/0hz`],`-6,2,3,,-1,1,,-3,3,,-6,6,-6624,108,34,74,165,24,38,556,175,118,772,4,191,31,490,641,279,38,56,248,25,6,23,17,90,16,24,11,17,91,4,91,11,14,101,24,8,1,1,19,2,6,20,13,16,3,98,53,7,41,11,10,27,9,18,31,4,4,3,4,2,19,50,1,3,9,6,43,17,9,7,15,14,10,12,10,30,3,3,4,3,2,4,5,10,16,4,10,1,3,9,4,8,19,5,10,2,15,9,7,19,2,22,6,9,2,3,17,4,9,5,18,6,15,5,,14,1,8,4,4,2,,2,1,8,1,4,6,7,1,2,7,15,22,,2,2,3,7,7,7,2,8,13,5,,3,6,,2,3,2,11,4,13,9,15,15,,3,6,6,9,6,2,4,16,14,6,,13,1,1,4,18,5,2,7,2,,1,9,2,3,7,20,5,2,2,6,7,9,,3,8,3,1,5,3,9,2,1,,1,,5,3,2,3,3,7,6,8,2,7,2,1,3,3,2,4,2,4,3,1,5,2,2,13,2,1,1,1,2,1,8,10,2,,1,1,8,2,1,2,2,4,,1,4,,4,2,,11,2,6,3,3,1,2,6,,5,3,1,1,3,8,1,,6,6,,6,4,1,3,2,2,1,5,1,2,4,1,1,7,1,,4,10,2,1,1,1,,1,1,2,2,,1,4,1,2,,2,1,3,,,1,,2,2,4,4,,2,,1,5,,2,10,,1,,9,2,2,1,5,1,2,,,,1,1,1,1,,1,4,2,1,3,1,2,1,1,2,,2,3,1,,2,,1,,1,1,1,1,1,3,1,,1,1,,,1,1,,1,3,,1,2,2,1,3,1,1,,,3,1,,2,3,1,,1,1,1,1,,1,1,1,,2,,1,,1,6,2,3,,1,1,1,5,2,1,1,1,,,,1,1,,1,,1,1,,,1,2,,3,,,1,1,2,4,,3,1,1,1,,1,,,1,,1,,1,1,,1,1,,,,1,,1,1,,1,3,,,,,1,1,,1,,1,,1,1,,,1,1,,,,,3,,,1,1,,1,1,2,1,,1,,,1,,,,1,,,1,,3,1,,1,,,1,,,1,1,,,,1,,1,,1,,,1,,,1,1,1,2,,,1,,,1,1,1,1,,1,,,,1,,,,1,,,,,1,,,,1,,1,,,1,,,,1,,,1,,1,,1,,,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,1,,,1,,,,,1,,,,,,,,,,1,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`),layoutAnalysisCorpusTable([`135899aiieeaiaaoinaneooaeiritenllteraltrsasrooeoliistdscaoincdeiiaoomcmrcupenioupoadpelnptdnlrnlmulmnnieotluareenesadasrc,tlrscvclsgrmriliooc,hcvllnzdfihncdaegghsvotanetusaveftgqqgito,cusrvhtosppfcsbfmr,ucm,b,dtugdutb'pec,agldlmp''gzdcrri'lnd,rnado,nsbuituppmlsdaudr.vutps'gicfbppeeiu.pnmvotcuonv.nrsodemelqatazh,mlrhvrt,n,hmsqqdimoffzhudosz..cnrgsfm,nsafsqtaiouupcvmpbethieugvpgvevrcdafg.clcdnomdu,.t,bpftglz.;g'l',rsuv;uhvpcfvbiz'nmmptv,bfhzblsvmghbh'fer;d;zdvzr;m-bgggmzghivs',;clm''ppu..;bbbfv;blot'.-abp;oz.fuzb'-hgnz1.rzci--.z,';t-han-d.;gbz;;;b'-mu'--h.;d-qub'hsv-1eflpz.hz.frdpqv.ab'fmh1iouv,;b'1;hzz-11tz-1;-.gm-gh/cmq11ffqz,-.88frs./8es-/;dh1atv-/8q,-1fqzzz-/1;;bbefhv18;gin-/018cop',.1128ghhz./0189q//1bbcfilllnqq'/118;;egru'-.//00379999adefllnqqq'-.//02447899;ejllmoppqqrttvy-./////00011145667799999=[[aaccddeehiijlllloqqsuvvy'''',,,---......//0000000001122233444555556666778888899;;;=]]]aaaaabccccddeeeegghhiiiiiiijjjjkkkkkkmmmnnnnoopqqrrrsssttttuvwwxxyyyzzzz`,`146908aaeaenieraoeiaieiorneriniiaaoiloeaatioonlletlooaeasdsooetcdcsrieenioesnucaatdiicrronoccllsoitasdmuulnemr,mtdtun,ndsecltrnilulasncpp,pmrnotemdueuigimcrgpioasagdppvurdvogordltevtvrdspune,,ctlauuaet,admrmoltsnnccpirr.pczrvsgcseisil,hpha,,'imv.mfsgmem.hlnhsfvpbtdzar,'v,otfvtcdufbbpoc'lthmgu.h,ifggbvzuhhif.halp,bvul.gdztnpzde,zv'clorvgqbdeuf.'c'rmvbfqnhcv;;zghmqudp,qf'';fls,mv'hf.f'v,lz'hh;;hbbgnqodgsbpzcrnvu.nub..ma'vbzbg.nqtmq'.f;cfhdsntq;dgucltcu-;-qir.gsqezesg.fflzd-pqtqc'-bls.q;hml.ru,'sg;-zvdo-pbr1p'mzhvhipb-ues-m;1anc'bpm-cm11lzvp;f,doqzdr;qfstbgt;ma-mgg-fda1.1;g.hfph1-'rzt/;,pq,n//1;'u'bigf.v.cr1;umvpqh-bqzn-1ugl'bsbzhbaiq/1fee//vrh1qp0/qfdoohgs;p1qzqmd,f-b8z;-,rb-9/-seol/01z,2qven1-.-1iou'enaot1q1f0/699.z.l'bu.z0'0/q,-pucneelmorj/9-280/fm;13cvmiemnsnt'4s5799-/;v9091ez,,.gqt-al.]fleeomrafiszl.p890909jk967n034y5,qj09]d'-/1-.;'9k/0567j-h'.ghiprsu;x,modm,.ailmovaciliscdmptpu1[xtenp245[y/24[x2557=[03/1235[jky,.il,aelms/03268k[jk1g5=w09[457=5ygoir,ap/069`],`-1,,-1,1,,,-5456,1133,86,3,132,280,11,56,385,104,5,3,9,12,2,2,20,16,115,12,6,21,26,22,45,8,28,52,22,11,19,15,15,184,,26,23,49,31,25,8,37,90,15,50,14,4,35,21,60,35,1,50,3,5,12,63,13,24,27,23,1,14,6,25,22,30,52,13,1,16,4,12,7,5,15,33,12,5,20,3,8,32,7,4,21,25,22,20,7,12,13,24,1,18,19,9,1,1,2,25,34,23,,1,45,1,1,26,9,20,18,12,8,23,3,22,3,2,2,19,2,3,31,12,44,,4,4,4,,6,1,5,4,13,4,5,,5,10,1,2,10,3,,5,,4,7,2,1,8,,21,,9,2,7,2,3,13,1,8,5,15,18,13,5,,3,5,3,3,5,1,1,2,21,,3,1,,8,4,1,1,9,3,2,4,1,2,1,14,7,1,3,9,4,1,5,2,4,4,1,8,6,8,11,1,1,1,16,1,2,5,7,1,5,1,3,10,6,3,2,,2,1,,2,2,4,5,6,5,2,3,6,1,2,3,1,,1,4,3,1,,,1,3,2,1,1,3,1,1,2,2,2,,12,2,4,1,1,2,1,4,,1,1,9,1,2,,1,1,1,2,2,,4,1,3,,5,3,2,1,,2,1,2,3,1,,3,1,,8,2,9,1,3,4,3,7,1,2,,2,1,1,,5,2,,1,1,2,2,1,1,6,1,,,1,,2,5,1,,3,,,,1,2,3,1,,4,3,1,2,1,4,2,,2,,3,2,2,1,3,,2,,1,,2,1,1,1,,2,1,2,1,,1,,1,1,2,2,,,1,1,,1,2,2,,1,1,2,2,,,1,1,,1,,1,1,,3,,,5,,1,2,,,1,,1,,1,3,1,1,3,,2,,1,2,,3,2,,,,1,,,1,,2,,,,1,2,1,1,,5,2,1,6,1,,1,,2,,1,1,1,,1,2,1,1,,,,2,,,,1,2,,,,,,1,,,1,1,1,,,,,,1,,1,,1,,,1,,1,1,,,1,1,,2,,,,1,1,,,1,,,1,1,,,1,,1,,1,,1,1,1,,1,,1,,2,,2,,1,1,,1,,,,2,,,,1,,,,1,,,1,,,1,1,,,,1,,,,,,,1,,,1,,,2,,,,1,,,1,,,1,1,,,,,1,,,1,,,,,,1,,,,,1,,,1,,,,1,,,1,,,,1,,,,,,1,,,,,,,,1,,,,,1,,,,,1,,,,1,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,1,,,,,,,,1,,,,,,,,,,,1,,,,,,,1,,,,,,,,,,,,,,1,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)]}},"references":{"keycraft":{"medians":{"SFB":1.8717791924733012,"LSB":.9686209932583472,"FSB":.33276920305391544,"HSB":3.3592816346414898,"SFS":5.797807231135739,"LSS":1.490253629387841,"FSS":.5832357160719692,"HSS":5.348000052647512,"RED":5.703206233465391,"RED-WEAK":.6194308803980152,"RED-SFS":1.023829580004475,"RED-NML":4.121971122839806,"ALT-SFS":4.225291864643248,"2RL-SFB":13.012819669110389,"3RL-SFB":3.0803730076207274,"FLW":70.79461547573608,"HLD":15.068784863170933,"FLD":31.47396131108519,"RLD":29.12860386727177,"POH":5.494368776450267},"iqrs":{"SFB":.6239263974911005,"LSB":1.017718088790892,"FSB":.5242098158668619,"HSB":2.109272119700495,"SFS":.8216302302012455,"LSS":1.1388314884767758,"FSS":.5422693709938534,"HSS":2.486607789199363,"RED":4.36118825434013,"RED-WEAK":.4208510470273899,"RED-SFS":1.0532792818879397,"RED-NML":3.796214643905392,"ALT-SFS":1.4037142819537491,"2RL-SFB":2.482330178869921,"3RL-SFB":3.011108624978612,"FLW":4.060439343485541,"HLD":12.917229861137045,"FLD":10.69162895460087,"RLD":8.889301287946708,"POH":3.7932692449616385}}},"words":layoutAnalysisCorpusTable(`di che un la il in non una per le con come mi si più da del ma della gli era dei al alla delle se tutti ci lo due uno quel quella mio aveva suo dell io anche nel quando altro quale cui mia perchè ogni loro egli nella all dalla sua così poi dopo fra padre me col fu sul occhi ne qualche casa sempre senza quasi ancora questo anni dal prima quello viso tutto ai ed sono alle mai voce tutte quali vita fatto ho dove giorno ora sulla volta altri cosa tempo altra lui scuola nell ricordo ad mano questa ch capo disse quelle son sotto nè degli allora cuore grande ha aver far fece miei modo parte tanto già fare punto quei quell solo erano madre noi questi bene davanti pareva su momento anno faceva poco professore chi tutta dall mezzo dire primo ragazzo suoi via stato avrebbe coi gran là pensiero quanto rispose fa fosse mani grandi poichè ragazzi aria avevo città dai essere uomo li altre tra molti nei animo pure molto piccolo figliuolo nelle po sarebbe strada agli avesse forse famiglia stesso esser giorni mente sopra sue tre tu parola sguardo atto eran mattina vedere proprio teatro andare buon certo idea sulle dalle dice piccoli verso volte cose lei mondo sia vi ah parole ti bella sè arturo mamma meno stava accanto ero hanno maestra passo sera fanno intorno invece mentre molte può teste tratto diceva fino memoria quegli avrei buona età faccia fronte quelli so sull dietro effetto essi figliuoli nostra nulla povero primi forza fuori morte pezzo sei sui bocca braccia mille nome sentimento sorriso banco compagni fin letto senso amico appena avvocato bambini ebbi piedi quattro terra vero dentro fratelli no piccola vidi assai bel carrozza detto hai lavoro passione povera queste sangue testa torino dato forte immagine lupi signore contro coscienza domandò essa facevano forma gente insieme mesi braccio giù guerra maestro notte pochi soltanto spalle subito alcuni aspetto lingua lungo natura nessuno parve piccole tavola arte bersaglieri doveva edizione libro mie orecchio piacere potuto sì uomini viva vorrebbe avuto bianco ciò corpo mise ore poveri tale te veder amici avanti avevano babbo ben collo fui gambe occhio qui amore anima avessi benchè dello diede direttrice italia spesso storia bambole caffè capelli dare dà garibaldi negli nuova nuovo par pietà ragazza scena studi troppo uscio va visto vivo bambino bussi carlo certe credo desiderio dolce facendo fine fondo latino leggere meglio petto terribile tutt vecchio visi andava buono campagna caso certi classe nostro passi secondo signora tal tuo alta alto ammirazione belle colori colpo curiosità dava dieci dovuto fatta figliuola frase fratello illusione prime qualcuno ragione sentivo sette silenzio soldati terrore ultimo vedo venne accento acqua alba anzi bimba ce compagnia corso espressione feci idee immaginazione neppure prova quanti signor tua ultima vicino armi bimbo bisogno dagli dio dir fiori generale grazia libri messo oh pare personaggi prese quante scuole senz spettacolo stata stessa veramente abbia appunto compagno desideri fatti folla ginnasio lettura lezione lì male mazzi morto passato preso pubblico sala scolaresca spirito sta andò avessero canto cinque dicendo dolore domanda dov facoltà festa fossero giardino grave lontano momenti musica opera parlare passare paura pensare periodo popolo potesse roma sa sarà sola speranza triste veniva viaggio vista alcune cento com corsa discorsi domandai enorme file furono gioia inteso maggiore palco parenti pieno poteva presto rimase sentii sentire solito tanti vestito voleva alunni ancor bambina campo cortile dubbio ebbe eravamo famiglie farmi grammatica infatti lavori legno medico nessun numero otto pironi porta posto prete ragazze ricordi sapeva sforzo sogno sole specie stavo ufficio affetto alcun allo attori avere bellezza bisogna cielo creature desinare destra dunque ecco fanciullezza fantasia frasi giornata giovane maria ordine padri pane professori proposito qualunque quest rispetto risposta rosso stanza vide avevan bambola bottega capiva carta cervello componimenti coraggio duello essendo fecero figura gentile gesto grido lacrime marionette metteva nostre nuovi onore parti personaggio poter presenza ridere serio siano signori stati traverso ultimi vedevo vera banchi condizione corse dita forze furia giro gloria indietro liceo lotta lunga maggior maravigliosa nostri occhiata ombra padrini parevano parlava pensai poesia portato possibile propria qua rimasto sarei scene segno sentiva sento sentì soggiunse sorridendo tardi vedeva vergogna virtù voci voi affatto amor andar avendo avrebbero bonini capisce caporale carattere commozione donna entusiasmo esami esempio facevo fatica finestra fiore gatto giovani infanzia intanto lettere luce maniera mese mezza minuto moglie muro nero paiono parecchi patria pensieri peraltro pieni posso possono profonda rammento re respiro saranno sarebbero singolare studio suono vede vedendo vorrei andato applausi attore attorno avvenire bimbi carriera chiusa componimento correre dico dissi domande durante durò esame esclamò finire fortuna fuor gl grado infine ingegno labbra linguaggio migliaio militare modi naso nemmeno neppur nessuna notizia oltre particolare peggio penna pensavo persona pianto politica quarto roba semplice settimana simpatia sinistra sorella stupore tante umana uscita vari verde viene voglio alcuna artisti basta bravo camera cattedra chiamava chiuse chè ciascuno corda crimea dallo dar data de derossi deve dicevano ebbene furore gola gridò immobile innanzi letteratura mangiare mento mistero molta nascosto nomi nuove originale partenza però piazza punta risoluto riuscì scritto scrivere servizio siamo stile studiare tanta usciva varietà vedono vestiti vittorio vive vogliono adagio alberi alpi alunno angolo aperse ardente attenzione bambine battere bianchi biondo bontà busto capire cappello carne caro carpini case certa conforto credevo cura desiderano diavolo dicono difficile donne effetti entrò esercizi farsi filo filosofia finito ginocchia gioco gravità grida guardava immagini impiegato impressione intesi lasciava lunghe mare medesimo milano nato nello nemico note oggi operaio oro paese pagine passando passava passò perduto pericolo persone poche principio quadro resto rossi scolari scrittori seduto sguardi signorine soldi stesse tenerezza tiranno trionfo tristezza uso venire venti vestita vie vivere vivi volontà adesso ambizione antichi aperto atteggiamento autore autorità basso battaglia battersi breve buone buoni camicia caratteri cenno chiama chiesa cinzano compagna compresi conte continuamente continuo credere curioso danno davano direttore disperazione dolci dovevano educazione eh emanuele esclamazione esercito facile`,`-3427,574,677,400,2,462,22,94,35,219,25,145,35,33,23,21,11,45,25,9,53,87,35,56,21,3,1,5,9,23,14,5,11,3,4,1,3,1,10,,4,4,,2,1,3,4,3,3,,2,6,,1,6,1,,,16,8,,,4,3,6,1,,1,1,1,,2,1,,,,6,5,2,1,3,1,,1,1,,2,,3,1,1,,,1,2,1,3,2,1,1,,2,,3,2,1,1,,,,2,1,1,,,,1,,,,,,,2,1,,,,,1,,,,2,,,,1,1,,2,,1,,1,,2,,,,,1,1,,,3,,,,1,,,1,,,1,,,1,,,1,1,,1,,1,,1,1,1,,,,,1,,,1,,1,,,,,,,1,,1,,,,1,,1,,,,,1,,,,,1,,,,,1,,,1,,1,,,,1,,,,,,1,,,,,,,,1,,,,1,,,,,,,,1,,,,,,,,1,,,,,,1,,,,,,1,,,,,1,,,,,,,,,1,,,,,1,,,,,,,,,,,,1,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,1,,,,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,1,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,,`)};
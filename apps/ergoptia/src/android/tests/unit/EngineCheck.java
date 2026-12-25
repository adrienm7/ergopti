package fr.ergopti.clavier;
import java.nio.file.*;import java.util.*;
public class EngineCheck { public static void main(String[] a) throws Exception {
 Hotstrings h=new Hotstrings(); for(String f:new String[]{"french_autocorrection","french_magickey","autocorrection","magic_key"}) Store.read(h,new String(Files.readAllBytes(Paths.get("out/assets/hotstrings/"+f+".tsv")),"UTF-8"));
 int n=0,bad=0; long t=System.nanoTime(); for(String s:new String(Files.readAllBytes(Paths.get("out/cases.tsv")),"UTF-8").split("\n")){ String[] c=s.split("\t",-1); for(int i=0;i<c.length;i++)c[i]=c[i].replace("\\n","\n").replace("\\t","\t"); Hotstrings.Edit e=h.match(c[0],c[1]); String g=e==null?"-1||":e.remove+"|"+e.insert+"|"+e.restore,w=c[2]+"|"+c[3]+"|"+c[4]; n++; if(!g.equals(w)&&bad++<8)System.out.println("DIFF ["+c[0]+"]["+c[1]+"] js="+w+" java="+g);}
 System.out.println(n+" cases, "+bad+" different, "+(System.nanoTime()-t)/n+" ns each");
 int lay=0; for(java.io.File f:new java.io.File("out/assets/layouts").listFiles()){ Layout l=Layout.parse(f.getName().replace(".json",""),new String(Files.readAllBytes(f.toPath()),"UTF-8")); lay++; Board[] bs={Board.iso(l,0,true,Bottom.ISO),Board.iso(l,2.4f,true,Bottom.ISO),Board.iso(l,2.4f,false,Bottom.ISO),Board.compact(l,true,false,Bottom.COMPACT),Board.compact(l,false,false,Bottom.COMPACT),Board.compact(l,false,true,"")};
  for(int q=0;q<bs.length;q++){Board b=bs[q]; for(int i=0;i<b.keys.size();i++){Board.Key x=b.keys.get(i); if(x.x<-.01||x.x+x.w>b.width+.01||x.y+x.h>b.rows)System.out.println("OUT "+l.id+q+x.code); for(int j=i+1;j<b.keys.size();j++){Board.Key y=b.keys.get(j); if(x.x+x.w>y.x+.01&&y.x+y.w>x.x+.01&&x.y+x.h>y.y+.01&&y.y+y.h>x.y+.01){System.out.println("OVERLAP "+l.id+" "+q+" "+x.code+x.kind+" "+y.code+y.kind);i=999;break;}}}}
  if(l.id.equals("ergopti"))System.out.println("compact width "+bs[3].width+" rows "+bs[3].rows);
 } System.out.println(lay+" layouts"); }}

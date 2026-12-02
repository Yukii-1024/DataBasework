package cn.edu.drone;

import java.util.*;
import org.springframework.ui.Model;
import org.springframework.web.util.UriComponentsBuilder;
import static cn.edu.drone.Ui.*;

final class Pages {
    private Pages() {}
    static String table(Model m,String title,List<Map<String,Object>> columns,List<Map<String,Object>> rows) {
        m.addAttribute("pageTitle",title);m.addAttribute("columns",columns);m.addAttribute("rows",decorate(rows));return "page";
    }
    static String form(Model m,String title,String action,String back,List<Map<String,Object>> fields) {
        m.addAttribute("pageTitle",title);m.addAttribute("action",action);m.addAttribute("backUrl",back);m.addAttribute("fields",fields);m.addAttribute("submitLabel","确认提交");return "form";
    }
    static void paginate(Model m,List<?> rows,int page,String path,Map<String,String> params) {
        boolean next=rows.size()>20;if(next)rows.remove(rows.size()-1);
        var builder=UriComponentsBuilder.fromPath(path);
        params.forEach((k,v)->{if(!k.equals("page"))builder.queryParam(k,v);});
        m.addAttribute("pagination",map("page",page,"hasNext",next,"prevUrl",page==1?"":builder.cloneBuilder().replaceQueryParam("page",page-1).build().encode().toUriString(),"nextUrl",builder.cloneBuilder().replaceQueryParam("page",page+1).build().encode().toUriString()));
    }
    static int page(Map<String,String> params) {try{return Math.max(1,Math.min(100000,Integer.parseInt(params.getOrDefault("page","1"))));}catch(NumberFormatException e){return 1;}}
    static List<Map<String,Object>> textFilter(String name,String label,String value) {return List.of(field(name,label,"text",value,false));}
    static Map<String,Object> section(String title,List<Map<String,Object>> columns,List<Map<String,Object>> rows) {return map("title",title,"columns",columns,"rows",decorate(rows),"showActions",rows.stream().anyMatch(r->r.get("_actions") instanceof List<?> actions&&!actions.isEmpty()));}
    static List<Map<String,Object>> facts(Map<String,Object> row,String...pairs){List<Map<String,Object>>r=new ArrayList<>();for(int i=0;i<pairs.length;i+=2)r.add(map("label",pairs[i+1],"value",label(display(row.get(pairs[i])))));return r;}
}

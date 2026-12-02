package cn.edu.drone;

import java.util.*;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;
import static cn.edu.drone.Ui.*;

@Controller
public class CatalogController {
    private final CatalogService service;private final JdbcTemplate db;
    CatalogController(CatalogService service,JdbcTemplate db){this.service=service;this.db=db;}
    @GetMapping({"/data/{key}","/users"})
    String list(@PathVariable(required=false)String key,@RequestParam Map<String,String> params,@AuthenticationPrincipal SecurityConfig.Account a,Model m) {
        key=key==null?"users":key;var c=service.catalog(key);String path=path(key);int p=Pages.page(params);
        if(key.equals("users")&&!a.is("ADMIN"))throw new AccessDeniedException("无权查看账号");
        String select=switch(key){
            case "drones" -> "SELECT d.*,m.name model_name,s.name station_name FROM drone d JOIN drone_model m ON m.id=d.model_id LEFT JOIN station s ON s.id=d.current_station_id ORDER BY d.id DESC";
            case "routes" -> "SELECT r.*,s.name origin_name,d.name destination_name FROM route r JOIN station s ON s.id=r.origin_station_id JOIN station d ON d.id=r.destination_station_id ORDER BY r.id DESC";
            case "users" -> "SELECT id,username,display_name,phone,role,CAST(enabled AS UNSIGNED) enabled FROM sys_user ORDER BY id DESC";
            default -> "SELECT * FROM "+c.table()+" ORDER BY id DESC";
        };
        var rows=db.queryForList(select+" LIMIT 21 OFFSET ?",(p-1)*20);
        if(a.is("ADMIN","DISPATCHER")) {
            m.addAttribute("topActions",List.of(link("新增"+c.title(),path+"/new")));
            for(var row:rows)row.put("_actions",List.of(link("编辑",path+"/"+row.get("id")+"/edit")));
        }
        var cols=switch(key){
            case "drones" -> columns("id","编号","code","设备编号","model_name","机型","station_name","当前站点","battery_pct","电量 %","status","状态");
            case "routes" -> columns("id","编号","name","航线","origin_name","起点","destination_name","终点","distance_km","距离 km","base_fee","基础运费","per_kg_fee","每公斤运费","enabled","状态");
            default -> {var list=columns("id","编号");for(var f:c.fields())if(!f.name().equals("password"))list.add(column(f.name(),f.label()));yield list;}
        };
        Pages.paginate(m,rows,p,path,params);return Pages.table(m,c.title(),cols,rows);
    }
    @GetMapping({"/data/{key}/new","/data/{key}/{id}/edit","/users/new","/users/{id}/edit"})
    String edit(@PathVariable(required=false)String key,@PathVariable(required=false)Long id,@AuthenticationPrincipal SecurityConfig.Account a,Model m) {
        key=key==null?"users":key;requireEdit(a,key);var c=service.catalog(key);String path=path(key);
        return Pages.form(m,(id==null?"新增":"编辑")+c.title(),path+(id==null?"":"/"+id),path,service.fields(key,id==null?Map.of():service.get(key,id)));
    }
    @PostMapping({"/data/{key}","/data/{key}/{id}","/users","/users/{id}"})
    String save(@PathVariable(required=false)String key,@PathVariable(required=false)Long id,@RequestParam Map<String,String> input,@AuthenticationPrincipal SecurityConfig.Account a,RedirectAttributes flash) {
        key=key==null?"users":key;requireEdit(a,key);service.save(key,id,input,a);flash.addFlashAttribute("success","资料已保存");return "redirect:"+path(key);
    }
    private static String path(String key){return key.equals("users")?"/users":"/data/"+key;}
    private static void requireEdit(SecurityConfig.Account a,String key){if(!a.is("ADMIN","DISPATCHER")||key.equals("users")&&!a.is("ADMIN"))throw new AccessDeniedException("无权修改资料");}
}

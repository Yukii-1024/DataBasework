package cn.edu.drone;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.databind.ObjectMapper;
import java.sql.Timestamp;
import java.time.LocalDateTime;
import java.util.*;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;
import static cn.edu.drone.Ui.*;

@Controller
public class TaskController {
    private final JdbcTemplate db;private final CatalogService catalog;private final Workflow workflow;private final ObjectMapper json;
    TaskController(JdbcTemplate db,CatalogService catalog,Workflow workflow,ObjectMapper json){this.db=db;this.catalog=catalog;this.workflow=workflow;this.json=json;}
    private static final String SELECT="SELECT t.*,r.name route_name,s.name origin_name,z.name destination_name,d.code drone_code,u.display_name dispatcher_name FROM flight_task t JOIN route r ON r.id=t.route_id JOIN station s ON s.id=r.origin_station_id JOIN station z ON z.id=r.destination_station_id JOIN drone d ON d.id=t.drone_id JOIN sys_user u ON u.id=t.dispatcher_id";
    @GetMapping("/tasks")
    String list(@RequestParam Map<String,String> params,Model m) {
        int p=Pages.page(params);String q=params.getOrDefault("q","");
        var rows=db.queryForList(SELECT+" WHERE t.task_no LIKE ? ORDER BY t.id DESC LIMIT 21 OFFSET ?","%"+q+"%",(p-1)*20);
        for(var row:rows)row.put("_actions",List.of(link("查看任务","/tasks/"+row.get("id"))));
        m.addAttribute("topActions",List.of(link("创建配送任务","/tasks/new")));m.addAttribute("filters",Pages.textFilter("q","任务编号",q));Pages.paginate(m,rows,p,"/tasks",params);
        return Pages.table(m,"任务调度",columns("task_no","任务编号","route_name","航线","drone_code","无人机","dispatcher_name","调度员","status","状态","planned_at","计划起飞","departed_at","实际起飞","arrived_at","实际到达"),rows);
    }
    @GetMapping("/tasks/new")
    String create(@RequestParam(required=false)Long routeId,Model m) {
        if(routeId==null) {
            m.addAttribute("subtitle","第一步：选择配送航线，再选择同向订单与起点站设备。");
            return Pages.form(m,"选择配送航线","/tasks/select-route","/tasks",List.of(field("routeId","航线","select","",true,catalog.options("routes"))));
        }
        var routes=db.queryForList("SELECT * FROM route WHERE id=? AND enabled=1",routeId);if(routes.isEmpty())throw new IllegalArgumentException("航线不存在或已停用");var route=routes.get(0);
        var orders=db.queryForList("SELECT id value,CONCAT(order_no,' · ',item_name,' · ',weight_kg,'kg') label FROM delivery_order WHERE status='READY' AND origin_station_id=? AND destination_station_id=? ORDER BY id",route.get("origin_station_id"),route.get("destination_station_id"));
        var drones=db.queryForList("SELECT d.id value,CONCAT(d.code,' · ',m.max_payload_kg,'kg / ',m.max_range_km,'km · 电量',d.battery_pct,'%') label FROM drone d JOIN drone_model m ON m.id=d.model_id WHERE d.current_station_id=? AND d.status='IDLE' AND d.battery_pct>=30 AND m.max_range_km>=? ORDER BY d.id",route.get("origin_station_id"),route.get("distance_km"));
        m.addAttribute("subtitle",route.get("name")+" · 第二步：勾选订单并分配设备。提交时再次检查状态和总载重。");
        var choices=field("orderIds","待调度订单（可多选）","checkboxes","",true,orders);choices.put("hint","仅显示该航线同起终点的待调度订单；没有选项时先审核订单。");
        return Pages.form(m,"创建配送任务","/tasks","/tasks",List.of(field("routeId","航线编号","hidden",routeId,true),field("droneId","可用无人机","select","",true,drones),field("plannedAt","计划起飞时间","datetime-local",LocalDateTime.now().plusMinutes(10).withSecond(0).withNano(0),true),choices));
    }
    @PostMapping("/tasks/select-route") String select(@RequestParam long routeId){return "redirect:/tasks/new?routeId="+routeId;}
    @PostMapping("/tasks")
    String create(@RequestParam long routeId,@RequestParam long droneId,@RequestParam(required=false)List<Long> orderIds,@RequestParam String plannedAt,@AuthenticationPrincipal SecurityConfig.Account a,RedirectAttributes flash)throws JsonProcessingException {
        if(orderIds==null||orderIds.isEmpty()||orderIds.size()>100)throw new IllegalArgumentException("每次请选择1—100张订单");
        LocalDateTime planned;try{planned=LocalDateTime.parse(plannedAt);}catch(Exception e){throw new IllegalArgumentException("计划时间格式无效");}
        if(planned.isBefore(LocalDateTime.now().minusMinutes(1)))throw new IllegalArgumentException("计划时间不能早于当前时间");
        workflow.call("sp_assign_task",a.getId(),routeId,droneId,json.writeValueAsString(orderIds),Timestamp.valueOf(planned));flash.addFlashAttribute("success","任务已创建，订单与无人机已预占");return "redirect:/tasks";
    }
    @GetMapping("/tasks/{id}")
    String detail(@PathVariable long id,Model m) {
        var rows=db.queryForList(SELECT+" WHERE t.id=?",id);if(rows.isEmpty())throw new IllegalArgumentException("任务不存在");var row=rows.get(0);String status=row.get("status").toString();
        List<Map<String,Object>> actions=new ArrayList<>();
        if(status.equals("ASSIGNED")){actions.add(post("确认起飞","/tasks/"+id+"/depart","确认无人机已起飞？"));actions.add(post("撤销任务","/tasks/"+id+"/cancel","撤销后订单恢复待调度、无人机释放，确定撤销？"));}
        if(status.equals("FLYING"))actions.add(post("确认到达并卸货","/tasks/"+id+"/complete","确认到达后将释放无人机并把订单置为待取件，确定？"));
        if(List.of("ASSIGNED","FLYING").contains(status))actions.add(link("登记异常","/exceptions/new?taskId="+id));
        m.addAttribute("pageTitle","配送任务详情");m.addAttribute("subtitle",row.get("task_no"));m.addAttribute("backUrl","/tasks");m.addAttribute("topActions",actions);
        m.addAttribute("facts",Pages.facts(row,"route_name","航线","origin_name","起点站","destination_name","终点站","drone_code","无人机","dispatcher_name","调度员","status","任务状态","planned_at","计划起飞","departed_at","实际起飞","arrived_at","到达卸货"));
        var orders=db.queryForList("SELECT o.id,o.order_no,o.item_name,o.weight_kg,o.status,x.released_at FROM task_order x JOIN delivery_order o ON o.id=x.order_id WHERE x.task_id=? ORDER BY x.id",id);
        for(var order:orders)order.put("_actions",List.of(link("查看订单","/orders/"+order.get("id"))));
        var incidents=db.queryForList("SELECT id,type,description,status,resolution,created_at FROM exception_record WHERE task_id=? ORDER BY id DESC",id);
        for(var e:incidents)if("OPEN".equals(e.get("status")))e.put("_actions",List.of(link("处理","/exceptions/"+e.get("id")+"/resolve")));
        m.addAttribute("sections",List.of(Pages.section("所载订单",columns("order_no","订单号","item_name","物品","weight_kg","重量 kg","status","状态","released_at","释放时间"),orders),Pages.section("任务异常",columns("type","类型","description","描述","status","处理状态","resolution","结果","created_at","发生时间"),incidents)));
        var events=db.queryForList("SELECT e.*,u.display_name actor_name FROM task_event e LEFT JOIN sys_user u ON u.id=e.actor_id WHERE e.task_id=? ORDER BY e.id",id);
        m.addAttribute("timeline",events.stream().map(e->map("title",label(e.get("to_status")),"time",display(e.get("event_time")),"description",Objects.toString(e.get("actor_name"),"系统")+" · "+Objects.toString(e.get("note"),"状态已记录"))).toList());return "detail";
    }
    @PostMapping("/tasks/{id}/{action:depart|complete|cancel}")
    String action(@PathVariable long id,@PathVariable String action,@AuthenticationPrincipal SecurityConfig.Account a,RedirectAttributes flash) {
        workflow.call("sp_task_action",a.getId(),id,action.toUpperCase(Locale.ROOT));flash.addFlashAttribute("success","任务状态已更新");return "redirect:/tasks/"+id;
    }
}

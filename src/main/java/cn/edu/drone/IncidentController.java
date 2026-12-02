package cn.edu.drone;

import java.math.BigDecimal;
import java.util.*;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.*;
import org.springframework.web.servlet.mvc.support.RedirectAttributes;
import static cn.edu.drone.Ui.*;

@Controller
public class IncidentController {
    private final JdbcTemplate db;private final Workflow workflow;
    IncidentController(JdbcTemplate db,Workflow workflow){this.db=db;this.workflow=workflow;}
    @GetMapping("/exceptions")
    String list(@RequestParam Map<String,String> params,Model m) {
        int p=Pages.page(params);var rows=db.queryForList("SELECT e.*,t.task_no,u.display_name reporter FROM exception_record e JOIN flight_task t ON t.id=e.task_id JOIN sys_user u ON u.id=e.reported_by ORDER BY e.id DESC LIMIT 21 OFFSET ?",(p-1)*20);
        for(var r:rows){List<Map<String,Object>>actions=new ArrayList<>();actions.add(link("查看任务","/tasks/"+r.get("task_id")));if("OPEN".equals(r.get("status")))actions.add(link("处理异常","/exceptions/"+r.get("id")+"/resolve"));r.put("_actions",actions);}
        Pages.paginate(m,rows,p,"/exceptions",params);m.addAttribute("subtitle","在任务详情中登记异常；设备和包裹位置确认前不会释放占用。");
        return Pages.table(m,"异常处理",columns("task_no","任务编号","type","异常类型","description","描述","status","状态","reporter","登记人","resolution","处理结果","created_at","发生时间"),rows);
    }
    @GetMapping("/exceptions/new")
    String create(@RequestParam long taskId,Model m) {
        return Pages.form(m,"登记运输异常","/exceptions","/tasks/"+taskId,List.of(field("taskId","任务编号","hidden",taskId,true),field("type","异常类型","select","DELAY",true,List.of(option("DELAY","天气/运行延误（保留任务）"),option("FAULT","设备故障（进入异常处置）"),option("DAMAGE","包裹损坏（进入异常处置）"))),field("description","现场情况","textarea","",true)));
    }
    @PostMapping("/exceptions")
    String create(@RequestParam long taskId,@RequestParam String type,@RequestParam String description,@AuthenticationPrincipal SecurityConfig.Account a,RedirectAttributes flash) {
        OrderController.text(description,500,"现场情况");workflow.call("sp_report_exception",a.getId(),taskId,type,description.trim());flash.addFlashAttribute("success","异常已登记，任务资源保持占用");return "redirect:/tasks/"+taskId;
    }
    @GetMapping("/exceptions/{id}/resolve")
    String resolve(@PathVariable long id,Model m) {
        var rows=db.queryForList("SELECT e.*,r.origin_station_id,r.destination_station_id FROM exception_record e JOIN flight_task t ON t.id=e.task_id JOIN route r ON r.id=t.route_id WHERE e.id=? AND e.status='OPEN'",id);if(rows.isEmpty())throw new IllegalArgumentException("异常不存在或已经处理");var e=rows.get(0);
        List<Map<String,Object>>fields=new ArrayList<>();fields.add(field("resolution","处理结果与确认依据","textarea","",true));
        if(!"DELAY".equals(e.get("type"))) {
            var sites=db.queryForList("SELECT id value,name label FROM station WHERE id IN (?,?) ORDER BY id",e.get("origin_station_id"),e.get("destination_station_id"));
            var site=field("stationId","已确认落地并卸货的站点","select","",true,sites);site.put("hint","人工确认实际位置后提交：起点站订单回到待调度；终点站订单进入待取件。");fields.add(site);
            fields.add(field("droneFault","设备检查结论","select","1",true,List.of(option("1","有故障，转入维修"),option("0","确认完好，可继续调度"))));
        }
        m.addAttribute("subtitle",label(e.get("type"))+" · "+e.get("description"));
        return Pages.form(m,"处理运输异常","/exceptions/"+id+"/resolve","/exceptions",fields);
    }
    @PostMapping("/exceptions/{id}/resolve")
    String resolve(@PathVariable long id,@RequestParam String resolution,@RequestParam(required=false)Long stationId,@RequestParam(defaultValue="1")int droneFault,@AuthenticationPrincipal SecurityConfig.Account a,RedirectAttributes flash) {
        OrderController.text(resolution,500,"处理结果");workflow.call("sp_resolve_exception",a.getId(),id,resolution.trim(),stationId,droneFault!=0);flash.addFlashAttribute("success","异常已处理，设备与订单已按确认结果更新");return "redirect:/exceptions";
    }
    @GetMapping("/maintenance")
    String maintenance(@RequestParam Map<String,String> params,Model m) {
        int p=Pages.page(params);var rows=db.queryForList("SELECT m.*,d.code drone_code,u.display_name operator_name FROM maintenance_record m JOIN drone d ON d.id=m.drone_id JOIN sys_user u ON u.id=m.operator_id ORDER BY m.id DESC LIMIT 21 OFFSET ?",(p-1)*20);
        for(var r:rows)if("OPEN".equals(r.get("status")))r.put("_actions",List.of(link("完成维修","/maintenance/"+r.get("id")+"/finish")));
        m.addAttribute("topActions",List.of(link("登记设备维修","/maintenance/new")));Pages.paginate(m,rows,p,"/maintenance",params);
        return Pages.table(m,"设备维修",columns("drone_code","无人机","operator_name","运维人员","description","故障描述","work_done","维修内容","cost","费用 ¥","status","状态","started_at","开始时间","completed_at","完成时间"),rows);
    }
    @GetMapping("/maintenance/new")
    String maintenance(Model m) {
        var drones=db.queryForList("SELECT id value,CONCAT(code,' · ',status) label FROM drone WHERE status IN ('IDLE','FAULT') AND current_station_id IS NOT NULL ORDER BY id");
        return Pages.form(m,"登记设备维修","/maintenance","/maintenance",List.of(field("droneId","待维修无人机","select","",true,drones),field("description","故障描述 / 维护原因","textarea","",true)));
    }
    @PostMapping("/maintenance")
    String maintenance(@RequestParam long droneId,@RequestParam String description,@AuthenticationPrincipal SecurityConfig.Account a,RedirectAttributes flash) {
        OrderController.text(description,500,"故障描述");workflow.call("sp_start_maintenance",a.getId(),droneId,description.trim());flash.addFlashAttribute("success","维修已登记，设备已停止接单");return "redirect:/maintenance";
    }
    @GetMapping("/maintenance/{id}/finish")
    String finish(@PathVariable long id,Model m) {
        var cost=field("cost","维修费用（元）","number","0.00",true);cost.put("min","0");
        var battery=field("battery","维修后实测电量（%）","number","100",true);battery.put("min","0");battery.put("max","100");battery.put("step","1");
        return Pages.form(m,"完成设备维修","/maintenance/"+id+"/finish","/maintenance",List.of(field("workDone","维修内容与检查结果","textarea","",true),cost,battery));
    }
    @PostMapping("/maintenance/{id}/finish")
    String finish(@PathVariable long id,@RequestParam String workDone,@RequestParam BigDecimal cost,@RequestParam int battery,@AuthenticationPrincipal SecurityConfig.Account a,RedirectAttributes flash) {
        OrderController.text(workDone,500,"维修内容");if(cost.scale()>2)throw new IllegalArgumentException("费用最多两位小数");workflow.call("sp_finish_maintenance",a.getId(),id,workDone.trim(),cost,battery);flash.addFlashAttribute("success","维修已完成，设备恢复可调度");return "redirect:/maintenance";
    }
}

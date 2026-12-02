package cn.edu.drone;

import java.time.LocalDate;
import java.util.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.stereotype.Controller;
import org.springframework.ui.Model;
import org.springframework.web.bind.annotation.*;
import static cn.edu.drone.Ui.*;

@Controller
public class DashboardController {
    private final JdbcTemplate db;private final boolean demo;private final String demoPassword;
    DashboardController(JdbcTemplate db,@Value("${app.demo}")boolean demo,@Value("${app.demo-password}")String demoPassword){this.db=db;this.demo=demo;this.demoPassword=demoPassword;}
    @GetMapping("/login") String login(Model m){if(demo)m.addAttribute("demoPassword",demoPassword);return "login";}
    @GetMapping("/")
    String home(@AuthenticationPrincipal SecurityConfig.Account a,Model m) {
        List<Map<String,Object>>stats=new ArrayList<>();String scope=a.is("CUSTOMER")?" WHERE customer_id=?":"";Object[] args=a.is("CUSTOMER")?new Object[]{a.getId()}:new Object[]{};
        var order=db.queryForMap("SELECT COUNT(*) total,COALESCE(SUM(status='READY'),0) ready,COALESCE(SUM(status='SIGNED'),0) signed,COALESCE(SUM(CASE WHEN status='SIGNED' THEN quoted_amount ELSE 0 END),0) amount FROM delivery_order"+scope,args);
        stats.add(stat("订单总量",order.get("total"),a.is("CUSTOMER")?"仅本人订单":"全部历史订单"));stats.add(stat("待调度",order.get("ready"),"已审核，等待分配"));stats.add(stat("已签收",order.get("signed"),"客户已确认取件"));
        if(a.is("CUSTOMER"))stats.add(stat("已签收运费 ¥",order.get("amount"),"订单报价合计，未接入支付"));
        else stats.add(stat("可用无人机",db.queryForObject("SELECT COUNT(*) FROM v_drone_available",Long.class),"启用站点内空闲且模拟电量达标"));
        m.addAttribute("stats",stats);m.addAttribute("subtitle","固定站点之间的配送运营 · 飞行状态人工模拟，不接入真实飞控");
        if(a.is("CUSTOMER","ADMIN"))m.addAttribute("topActions",List.of(link("创建物流订单","/orders/new")));
        else if(a.is("DISPATCHER"))m.addAttribute("topActions",List.of(link("创建配送任务","/tasks/new")));
        else m.addAttribute("topActions",List.of(link("登记设备维修","/maintenance/new")));
        if(a.is("OPERATOR"))return Pages.table(m,"运营总览",columns("code","无人机","status","状态","battery_pct","电量 %"),db.queryForList("SELECT code,status,battery_pct FROM drone ORDER BY id DESC LIMIT 10"));
        var rows=db.queryForList("SELECT id,order_no,item_name,weight_kg,quoted_amount,status,created_at FROM delivery_order"+scope+" ORDER BY id DESC LIMIT 10",args);
        for(var row:rows)row.put("_actions",List.of(link("查看订单","/orders/"+row.get("id"))));
        return Pages.table(m,"运营总览",columns("order_no","最近订单","item_name","物品","weight_kg","重量 kg","quoted_amount","报价 ¥","status","状态","created_at","创建时间"),rows);
    }
    @GetMapping("/reports")
    String reports(@RequestParam(required=false)String start,@RequestParam(required=false)String end,Model m) {
        LocalDate from,to;try {from=start==null||start.isBlank()?LocalDate.now().minusDays(29):LocalDate.parse(start);to=end==null||end.isBlank()?LocalDate.now():LocalDate.parse(end);}catch(Exception e){throw new IllegalArgumentException("日期格式无效");}
        if(to.isBefore(from)||to.isAfter(from.plusYears(2)))throw new IllegalArgumentException("结束日期应不早于开始日期，跨度不超过两年");
        var until=to.plusDays(1);m.addAttribute("pageTitle","运营统计报表");m.addAttribute("subtitle",from+" 至 "+to+" · 订单按创建日期归组，运输按任务创建日期归组；状态取当前值。运费不代表实收。");m.addAttribute("backUrl","/");
        m.addAttribute("filters",List.of(field("start","开始日期","date",from,false),field("end","结束日期","date",to,false)));
        var daily=db.queryForList("SELECT DATE(created_at) day,COUNT(*) order_count,SUM(status='SIGNED') signed_count,SUM(status='CANCELLED') cancelled_count,SUM(CASE WHEN status='SIGNED' THEN quoted_amount ELSE 0 END) amount FROM delivery_order WHERE created_at>=? AND created_at<? GROUP BY DATE(created_at) ORDER BY day DESC",from,until);
        var routes=db.queryForList("SELECT r.name,COUNT(t.id) task_count,COALESCE(SUM(t.status='COMPLETED'),0) completed_count,ROUND(AVG(CASE WHEN t.status='COMPLETED' THEN TIMESTAMPDIFF(SECOND,t.departed_at,t.arrived_at)/60 END),2) avg_minutes FROM route r LEFT JOIN flight_task t ON t.route_id=r.id AND t.created_at>=? AND t.created_at<? GROUP BY r.id,r.name ORDER BY task_count DESC,r.id",from,until);
        var sites=db.queryForList("SELECT s.name,COALESCE(o.sent,0) sent,COALESCE(d.received,0) received FROM station s LEFT JOIN (SELECT origin_station_id,COUNT(*) sent FROM delivery_order WHERE created_at>=? AND created_at<? GROUP BY origin_station_id)o ON o.origin_station_id=s.id LEFT JOIN (SELECT destination_station_id,COUNT(*) received FROM delivery_order WHERE created_at>=? AND created_at<? GROUP BY destination_station_id)d ON d.destination_station_id=s.id ORDER BY s.id",from,until,from,until);
        var drones=db.queryForList("SELECT d.code,s.name station_name,COALESCE(x.completed,0) completed,COALESCE(x.weight,0) weight,DENSE_RANK() OVER(PARTITION BY d.current_station_id ORDER BY COALESCE(x.completed,0) DESC) station_rank FROM drone d LEFT JOIN station s ON s.id=d.current_station_id LEFT JOIN (SELECT t.drone_id,COUNT(DISTINCT t.id) completed,SUM(o.weight_kg) weight FROM flight_task t JOIN task_order a ON a.task_id=t.id JOIN delivery_order o ON o.id=a.order_id WHERE t.status='COMPLETED' AND t.created_at>=? AND t.created_at<? GROUP BY t.drone_id)x ON x.drone_id=d.id ORDER BY d.current_station_id,station_rank,d.id",from,until);
        var unused=db.queryForList("SELECT username,display_name FROM sys_user u WHERE role='CUSTOMER' AND NOT EXISTS(SELECT 1 FROM delivery_order o WHERE o.customer_id=u.id) ORDER BY id LIMIT 50");
        m.addAttribute("facts",List.of(map("label","统计开始日期","value",display(from)),map("label","统计结束日期","value",display(to)),map("label","统计口径","value","历史订单按当前状态统计；仅已签收订单汇总运费")));m.addAttribute("timeline",List.of());
        m.addAttribute("sections",List.of(Pages.section("每日订单",columns("day","日期","order_count","订单数","signed_count","已签收","cancelled_count","已取消","amount","已签收运费 ¥"),daily),Pages.section("站点发件与到件",columns("name","站点","sent","发件订单","received","收件订单"),sites),Pages.section("航线运营",columns("name","航线","task_count","任务数","completed_count","完成任务","avg_minutes","平均运输分钟"),routes),Pages.section("无人机任务与当前站点排名",columns("code","设备编号","station_name","当前站点","completed","完成任务","weight","运输重量 kg","station_rank","站内排名"),drones),Pages.section("从未下单的客户（最多50条，不受日期过滤）",columns("username","账号","display_name","客户"),unused)));
        return "detail";
    }
    @GetMapping("/audit")
    String audit(@RequestParam Map<String,String> params,Model m) {
        int p=Pages.page(params);var rows=db.queryForList("SELECT l.*,u.display_name actor_name FROM audit_log l LEFT JOIN sys_user u ON u.id=l.actor_id ORDER BY l.id DESC LIMIT 21 OFFSET ?",(p-1)*20);Pages.paginate(m,rows,p,"/audit",params);
        m.addAttribute("subtitle","只读关键操作记录 · 应用不提供修改或删除日志的入口");return Pages.table(m,"审计日志",columns("id","编号","actor_name","操作人","action","操作","target_table","对象类型","target_id","对象编号","detail","说明","created_at","时间"),rows);
    }
    private static Map<String,Object>stat(String label,Object value,String hint){return map("label",label,"value",value,"hint",hint);}
}

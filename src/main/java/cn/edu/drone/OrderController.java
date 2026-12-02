package cn.edu.drone;

import java.math.BigDecimal;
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
public class OrderController {
    private final JdbcTemplate db;private final CatalogService catalog;private final Workflow workflow;
    OrderController(JdbcTemplate db,CatalogService catalog,Workflow workflow){this.db=db;this.catalog=catalog;this.workflow=workflow;}
    private static final String SELECT="SELECT o.*,u.display_name customer_name,s.name origin_name,d.name destination_name FROM delivery_order o JOIN sys_user u ON u.id=o.customer_id JOIN station s ON s.id=o.origin_station_id JOIN station d ON d.id=o.destination_station_id";
    @GetMapping("/orders")
    String list(@RequestParam Map<String,String> params,@AuthenticationPrincipal SecurityConfig.Account a,Model m) {
        String q=params.getOrDefault("q","").trim();String status=params.getOrDefault("status","");int p=Pages.page(params);
        List<Object> args=new ArrayList<>();String where=" WHERE 1=1";
        if(a.is("CUSTOMER")){where+=" AND o.customer_id=?";args.add(a.getId());}
        if(!q.isBlank()){where+=" AND (o.order_no LIKE ? OR o.item_name LIKE ?)";args.add("%"+q+"%");args.add("%"+q+"%");}
        if(!status.isBlank()){where+=" AND o.status=?";args.add(status);}
        args.add((p-1)*20);
        var rows=db.queryForList(SELECT+where+" ORDER BY o.id DESC LIMIT 21 OFFSET ?",args.toArray());
        for(var row:rows)row.put("_actions",List.of(link("查看订单","/orders/"+row.get("id"))));
        if(a.is("CUSTOMER","ADMIN"))m.addAttribute("topActions",List.of(link("创建订单","/orders/new")));
        List<Map<String,Object>> filters=new ArrayList<>(Pages.textFilter("q","订单号 / 物品",q));
        List<Map<String,Object>> statuses=new ArrayList<>();statuses.add(option("","全部状态"));
        for(String s:List.of("PENDING","READY","ASSIGNED","IN_TRANSIT","ARRIVED","SIGNED","CANCELLED","EXCEPTION"))statuses.add(option(s,label(s)));
        filters.add(field("status","订单状态","select",status,false,statuses));m.addAttribute("filters",filters);
        Pages.paginate(m,rows,p,"/orders",params);
        return Pages.table(m,"物流订单",columns("order_no","订单号","customer_name","客户","origin_name","起点","destination_name","终点","item_name","物品","weight_kg","重量 kg","quoted_amount","报价 ¥","status","状态","created_at","创建时间"),rows);
    }
    @GetMapping("/orders/new")
    String create(@AuthenticationPrincipal SecurityConfig.Account a,Model m) {
        if(!a.is("ADMIN","CUSTOMER"))throw new AccessDeniedException("仅客户或管理员可以下单");
        var weight=field("weight","包裹重量（kg）","number","",true);weight.put("min","0.01");weight.put("max","9999.99");
        m.addAttribute("subtitle","运费按航线当前价格计算，下单时保存价格快照。一个订单对应一个包裹。");
        return Pages.form(m,"创建物流订单","/orders","/orders",List.of(
            field("routeId","配送航线","select","",true,catalog.options("routes")),field("recipientName","收件人","text","",true),
            field("recipientPhone","收件电话","text","",true),field("itemName","物品名称","text","",true),weight,field("remark","备注","textarea","",false)));
    }
    @PostMapping("/orders")
    String create(@AuthenticationPrincipal SecurityConfig.Account a,@RequestParam long routeId,@RequestParam String recipientName,@RequestParam String recipientPhone,@RequestParam String itemName,@RequestParam BigDecimal weight,@RequestParam(defaultValue="")String remark,RedirectAttributes flash) {
        if(!a.is("ADMIN","CUSTOMER"))throw new AccessDeniedException("无权创建订单");
        if(weight.scale()>2)throw new IllegalArgumentException("重量最多保留两位小数");
        text(recipientName,60,"收件人");text(recipientPhone,30,"联系电话");text(itemName,120,"物品名称");if(remark.length()>255)throw new IllegalArgumentException("备注最多255字");
        workflow.call("sp_create_order",a.getId(),routeId,recipientName.trim(),recipientPhone.trim(),itemName.trim(),weight,remark.trim());
        flash.addFlashAttribute("success","订单已创建，等待调度员审核");return "redirect:/orders";
    }
    @GetMapping("/orders/{id}")
    String detail(@PathVariable long id,@AuthenticationPrincipal SecurityConfig.Account a,Model m) {
        var rows=db.queryForList(SELECT+" WHERE o.id=?"+(a.is("CUSTOMER")?" AND o.customer_id=?":""),a.is("CUSTOMER")?new Object[]{id,a.getId()}:new Object[]{id});
        if(rows.isEmpty())throw new IllegalArgumentException("订单不存在或无权访问");var row=rows.get(0);String status=row.get("status").toString();
        List<Map<String,Object>> actions=new ArrayList<>();
        if(a.is("ADMIN","DISPATCHER")&&status.equals("PENDING"))actions.add(post("审核通过","/orders/"+id+"/approve"));
        if(a.is("ADMIN","CUSTOMER")&&List.of("PENDING","READY").contains(status))actions.add(post("取消订单","/orders/"+id+"/cancel","取消后不能恢复，确定取消该订单？"));
        if(a.is("ADMIN","CUSTOMER")&&status.equals("ARRIVED"))actions.add(post("确认签收","/orders/"+id+"/sign","确认签收后订单完成，确定？"));
        m.addAttribute("pageTitle","订单详情");m.addAttribute("subtitle",row.get("order_no"));m.addAttribute("backUrl","/orders");m.addAttribute("topActions",actions);
        m.addAttribute("facts",Pages.facts(row,"customer_name","客户","status","订单状态","origin_name","起点站","destination_name","终点站","item_name","物品","weight_kg","重量 kg","recipient_name","收件人","recipient_phone","收件电话","base_fee","下单基础运费","per_kg_fee","下单每公斤运费","quoted_amount","报价 ¥","remark","备注","created_at","创建时间","signed_at","签收时间"));
        var events=db.queryForList("SELECT e.*,u.display_name actor_name FROM order_event e LEFT JOIN sys_user u ON u.id=e.actor_id WHERE e.order_id=? ORDER BY e.id",id);
        m.addAttribute("timeline",events.stream().map(e->map("title",label(e.get("to_status")),"time",display(e.get("event_time")),"description",Objects.toString(e.get("actor_name"),"系统")+" · "+Objects.toString(e.get("note"),"状态已记录"))).toList());
        var tasks=db.queryForList("SELECT t.task_no,t.status,x.assigned_at,x.released_at,x.release_reason FROM task_order x JOIN flight_task t ON t.id=x.task_id WHERE x.order_id=? ORDER BY x.id DESC",id);
        m.addAttribute("sections",List.of(Pages.section("分配历史",columns("task_no","任务编号","status","状态","assigned_at","分配时间","released_at","释放时间","release_reason","说明"),tasks)));return "detail";
    }
    @PostMapping("/orders/{id}/{action:approve|cancel|sign}")
    String action(@PathVariable long id,@PathVariable String action,@AuthenticationPrincipal SecurityConfig.Account a,RedirectAttributes flash) {
        workflow.call("sp_order_action",a.getId(),id,action.toUpperCase(Locale.ROOT));flash.addFlashAttribute("success","订单状态已更新");return "redirect:/orders/"+id;
    }
    static void text(String value,int max,String label){if(value==null||value.isBlank()||value.length()>max)throw new IllegalArgumentException(label+"不能为空且长度不能超过"+max);}
}

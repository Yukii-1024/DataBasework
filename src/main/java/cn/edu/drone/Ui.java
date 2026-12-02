package cn.edu.drone;

import java.sql.Timestamp;
import java.time.*;
import java.time.format.DateTimeFormatter;
import java.util.*;

final class Ui {
    private Ui() {}
    private static final DateTimeFormatter DATE = DateTimeFormatter.ofPattern("yyyy-MM-dd");
    private static final DateTimeFormatter DATE_TIME = DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss");
    private static final DateTimeFormatter TIME = DateTimeFormatter.ofPattern("HH:mm:ss");
    static Map<String,Object> map(Object... pairs) {
        Map<String,Object> result = new LinkedHashMap<>();
        for (int i=0;i<pairs.length;i+=2) result.put(pairs[i].toString(), pairs[i+1]);
        return result;
    }
    static Map<String,Object> link(String label,String href) { return map("label",label,"href",href,"method","GET"); }
    static Map<String,Object> post(String label,String href) { return post(label,href,""); }
    static Map<String,Object> post(String label,String href,String confirm) { return map("label",label,"href",href,"method","POST","confirm",confirm); }
    static Map<String,Object> option(Object value,Object label) { return map("value",value,"label",label); }
    static List<Map<String,Object>> columns(String... pairs) {
        List<Map<String,Object>> columns = new ArrayList<>();
        for(int i=0;i<pairs.length;i+=2) columns.add(column(pairs[i],pairs[i+1]));
        return columns;
    }
    private static final Set<String> NUMERIC_COLUMNS=Set.of(
        "id","weight_kg","quoted_amount","base_fee","per_kg_fee","distance_km","estimated_minutes",
        "battery_pct","max_payload_kg","max_range_km","cost","amount","order_count","signed_count",
        "cancelled_count","task_count","completed_count","avg_minutes","sent","received","completed",
        "weight","station_rank");
    static Map<String,Object> column(String key,String label) {
        boolean mono=key.endsWith("_no")||key.endsWith("_code")||key.endsWith("_at")||key.equals("id")||key.equals("day");
        boolean nowrap=key.endsWith("_no")||key.endsWith("_at")||key.equals("day");
        return map("key",key,"label",label,"numeric",NUMERIC_COLUMNS.contains(key),"mono",mono,"nowrap",nowrap);
    }
    static Map<String,Object> field(String name,String label,String type,Object value,boolean required,List<Map<String,Object>> options) {
        return map("name",name,"label",label,"type",type,"value",value==null?"":value,"required",required,
            "options",options,"hint","","min","","max","","step",type.equals("number")?"0.01":"");
    }
    static Map<String,Object> field(String name,String label,String type,Object value,boolean required) {
        return field(name,label,type,value,required,List.of());
    }
    static final Map<String,String> LABELS = Map.ofEntries(
        Map.entry("ADMIN","管理员"),Map.entry("DISPATCHER","调度员"),Map.entry("OPERATOR","运维人员"),Map.entry("CUSTOMER","客户"),
        Map.entry("PENDING","待审核"),Map.entry("READY","待调度"),Map.entry("ASSIGNED","已分配"),Map.entry("IN_TRANSIT","运输中"),
        Map.entry("ARRIVED","待取件"),Map.entry("SIGNED","已签收"),Map.entry("CANCELLED","已取消"),Map.entry("EXCEPTION","异常待处置"),
        Map.entry("IDLE","空闲"),Map.entry("RESERVED","已预占"),Map.entry("FLYING","飞行中"),Map.entry("MAINTENANCE","维护中"),
        Map.entry("FAULT","故障"),Map.entry("DISABLED","停用"),Map.entry("COMPLETED","已完成"),Map.entry("OPEN","待处理"),
        Map.entry("RESOLVED","已处理"),Map.entry("DELAY","天气/运行延误"),Map.entry("DAMAGE","包裹损坏"));
    static String label(Object value) { return value==null?"—":LABELS.getOrDefault(value.toString(),value.toString()); }
    static String display(Object value) {
        if (value == null) return "—";
        if (value instanceof LocalDateTime v) return v.format(DATE_TIME);
        if (value instanceof LocalDate v) return v.format(DATE);
        if (value instanceof LocalTime v) return v.format(TIME);
        if (value instanceof Timestamp v) return v.toLocalDateTime().format(DATE_TIME);
        if (value instanceof java.sql.Date v) return v.toLocalDate().format(DATE);
        if (value instanceof java.sql.Time v) return v.toLocalTime().format(TIME);
        if (value instanceof java.util.Date v) return new Timestamp(v.getTime()).toLocalDateTime().format(DATE_TIME);
        return value.toString();
    }
    static List<Map<String,Object>> decorate(List<Map<String,Object>> rows) {
        for(var row:rows) {
            row.putIfAbsent("_actions",List.of());
            for(String key:List.of("status","role","type")) if(row.containsKey(key)) row.put(key,label(row.get(key)));
            if(row.containsKey("enabled")) row.put("enabled",Objects.toString(row.get("enabled")).matches("1|true")?"启用":"停用");
            for(var entry:row.entrySet()) if(!entry.getKey().equals("_actions")) entry.setValue(display(entry.getValue()));
        }
        return rows;
    }
}

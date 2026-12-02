package cn.edu.drone;

import java.math.BigDecimal;
import java.util.*;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import static cn.edu.drone.Ui.*;

@Service
public class CatalogService {
    record Field(String name,String label,String type,String source,boolean required) {}
    record Catalog(String table,String title,List<Field> fields) {}
    private final JdbcTemplate db;
    private final PasswordEncoder encoder;
    CatalogService(JdbcTemplate db, PasswordEncoder encoder) { this.db=db; this.encoder=encoder; }
    private static Field f(String n,String l,String t) { return new Field(n,l,t,"",true); }
    private static Field ref(String n,String l,String s) { return new Field(n,l,"select",s,true); }
    static final Map<String,Catalog> CATALOGS=Map.of(
        "stations",new Catalog("station","配送站点",List.of(f("name","站点名称","text"),f("address","地址","text"),f("contact_name","联系人","text"),f("phone","联系电话","text"),ref("enabled","启用状态","enabled"))),
        "models",new Catalog("drone_model","无人机机型",List.of(f("name","型号名称","text"),f("max_payload_kg","最大载重（kg）","number"),f("max_range_km","标称航程（km）","number"))),
        "drones",new Catalog("drone","无人机设备",List.of(f("code","设备编号","text"),ref("model_id","机型","models"),ref("current_station_id","当前站点","stations"),f("battery_pct","当前电量（%）","number"),ref("status","设备状态","droneStatus"))),
        "routes",new Catalog("route","配送航线",List.of(f("name","航线名称","text"),ref("origin_station_id","起点站","stations"),ref("destination_station_id","终点站","stations"),f("distance_km","距离（km）","number"),f("estimated_minutes","预计运输时长（分钟）","number"),f("base_fee","基础运费（元）","number"),f("per_kg_fee","每公斤运费（元）","number"),ref("enabled","启用状态","enabled"))),
        "users",new Catalog("sys_user","用户账号",List.of(f("username","登录名","text"),f("display_name","姓名","text"),new Field("phone","联系电话","text","",false),new Field("password","密码（编辑时留空保持不变）","password","",false),ref("role","角色","roles"),ref("enabled","启用状态","enabled")))
    );
    Catalog catalog(String key) { Catalog c=CATALOGS.get(key); if(c==null) throw new IllegalArgumentException("资料类型不存在"); return c; }
    List<Map<String,Object>> options(String source) {
        return switch(source) {
            case "enabled" -> List.of(option(1,"启用"),option(0,"停用"));
            case "droneStatus" -> List.of(option("IDLE","空闲"),option("FAULT","故障"),option("DISABLED","停用"));
            case "roles" -> List.of(option("ADMIN","管理员"),option("DISPATCHER","调度员"),option("OPERATOR","运维人员"),option("CUSTOMER","客户"));
            case "models" -> db.queryForList("SELECT id value,CONCAT(name,' / ',max_payload_kg,'kg') label FROM drone_model ORDER BY id");
            case "stations" -> db.queryForList("SELECT id value,CONCAT(name,IF(enabled=1,'','（停用）')) label FROM station ORDER BY id");
            case "routes" -> db.queryForList("SELECT r.id value,CONCAT(r.name,' · ',s.name,' → ',d.name,' / ',r.distance_km,'km') label FROM route r JOIN station s ON s.id=r.origin_station_id JOIN station d ON d.id=r.destination_station_id WHERE r.enabled=1 AND s.enabled=1 AND d.enabled=1 ORDER BY r.id");
            default -> List.of();
        };
    }
    Map<String,Object> get(String key,long id) {
        var c=catalog(key);
        String cols=key.equals("users")?"id,username,display_name,phone,role,CAST(enabled AS UNSIGNED) enabled":"*";
        var rows=db.queryForList("SELECT "+cols+" FROM "+c.table()+" WHERE id=?",id);
        if(rows.isEmpty()) throw new IllegalArgumentException("记录不存在");
        return rows.get(0);
    }
    List<Map<String,Object>> fields(String key,Map<String,Object> row) {
        List<Map<String,Object>> result=new ArrayList<>();
        for(var f:catalog(key).fields()) {
            Object value=row.getOrDefault(f.name(),f.name().equals("enabled")?1:"");
            if(value instanceof Boolean b) value=b?1:0;
            var field=field(f.name(),f.label(),f.type(),value,f.required(),options(f.source()));
            if(f.type().equals("number")) { field.put("min",f.name().contains("fee")||f.name().equals("battery_pct")?"0":"0.01"); }
            if(f.name().equals("battery_pct")||f.name().equals("estimated_minutes")) {field.put("step","1");field.put("min",f.name().equals("battery_pct")?"0":"1");}
            if(f.name().equals("battery_pct")) field.put("max","100");
            if(f.name().equals("status")) field.put("hint","已预占、飞行中、维护中设备不可在这里编辑；故障恢复请走维修流程。");
            result.add(field);
        }
        return result;
    }
    @Transactional
    public void save(String key,Long id,Map<String,String> input,SecurityConfig.Account actor) {
        if(!actor.is("ADMIN","DISPATCHER") || key.equals("users")&&!actor.is("ADMIN")) throw new AccessDeniedException("无权修改资料");
        Catalog c=catalog(key);
        // A stable row serializes account administration, preventing concurrent removal of the last administrator.
        if(key.equals("users")) db.queryForList("SELECT id FROM sys_user ORDER BY id FOR UPDATE");
        Map<String,Object> old=null;
        if(id!=null) {
            var rows=db.queryForList("SELECT * FROM "+c.table()+" WHERE id=? FOR UPDATE",id);
            if(rows.isEmpty()) throw new IllegalArgumentException("记录不存在");
            old=rows.get(0);
        }
        Map<String,Object> values=new LinkedHashMap<>();
        for(Field f:c.fields()) {
            String v=input.getOrDefault(f.name(),"").trim();
            if(f.name().equals("password")) {
                if(id==null && v.isBlank()) throw new IllegalArgumentException("新账号必须设置密码");
                if(!v.isBlank()) {
                    if(v.length()<10||v.length()>60) throw new IllegalArgumentException("密码长度应为10—60个字符");
                    values.put("password_hash",encoder.encode(v));
                }
                continue;
            }
            if(f.required() && v.isBlank()) throw new IllegalArgumentException(f.label()+"不能为空");
            if(v.length()>200) throw new IllegalArgumentException(f.label()+"过长");
            if(f.type().equals("number")) {
                BigDecimal number;
                try { number=new BigDecimal(v); } catch(NumberFormatException e) { throw new IllegalArgumentException(f.label()+"必须是数字"); }
                if(number.scale()>2 || number.abs().compareTo(new BigDecimal("9999999"))>0) throw new IllegalArgumentException(f.label()+"最多两位小数且数值过大");
                if((f.name().equals("battery_pct")||f.name().equals("estimated_minutes"))&&number.stripTrailingZeros().scale()>0) throw new IllegalArgumentException(f.label()+"必须是整数");
                values.put(f.name(),number);
            } else {
                if(f.type().equals("select") && options(f.source()).stream().noneMatch(o->o.get("value").toString().equals(v))) throw new IllegalArgumentException(f.label()+"无效");
                values.put(f.name(),v.isBlank()?null:v);
            }
        }
        if(key.equals("drones") && old!=null) {
            String status=old.get("status").toString();
            if(List.of("RESERVED","FLYING","MAINTENANCE").contains(status)) throw new IllegalArgumentException("设备有未完成任务或维修，不能直接编辑");
            if(status.equals("FAULT") && !Objects.equals(values.get("status"),"FAULT")) throw new IllegalArgumentException("故障设备必须完成维修后才能恢复");
            if(count("SELECT COUNT(*) FROM flight_task WHERE drone_id=?",id)>0 && !old.get("model_id").toString().equals(values.get("model_id"))) throw new IllegalArgumentException("已有任务历史，不能更换机型");
        }
        if(key.equals("routes") && id!=null) {
            if(count("SELECT COUNT(*) FROM flight_task WHERE route_id=?",id)>0 &&
                (!old.get("origin_station_id").toString().equals(values.get("origin_station_id")) || !old.get("destination_station_id").toString().equals(values.get("destination_station_id")) || new BigDecimal(old.get("distance_km").toString()).compareTo((BigDecimal)values.get("distance_km"))!=0))
                throw new IllegalArgumentException("已有任务历史，修改航线端点或距离请新增航线");
            if("0".equals(values.get("enabled")) && count("SELECT COUNT(*) FROM flight_task WHERE route_id=? AND status IN ('ASSIGNED','FLYING','EXCEPTION')",id)>0) throw new IllegalArgumentException("航线有未完成任务，不能停用");
        }
        if(key.equals("stations") && id!=null && "0".equals(values.get("enabled"))) {
            if(count("SELECT COUNT(*) FROM delivery_order WHERE (origin_station_id=? OR destination_station_id=?) AND status NOT IN ('SIGNED','CANCELLED')",id,id)>0 || count("SELECT COUNT(*) FROM flight_task t JOIN route r ON r.id=t.route_id WHERE (r.origin_station_id=? OR r.destination_station_id=?) AND t.status IN ('ASSIGNED','FLYING','EXCEPTION')",id,id)>0)
                throw new IllegalArgumentException("站点有未完成业务，不能停用");
        }
        if(key.equals("models") && id!=null) {
            db.queryForList("SELECT id FROM drone WHERE model_id=? ORDER BY id FOR UPDATE",id);
            if(count("SELECT COUNT(*) FROM flight_task t JOIN drone d ON d.id=t.drone_id WHERE d.model_id=?",id)>0) throw new IllegalArgumentException("该机型已有运输历史，能力参数变更请新增机型");
        }
        if(key.equals("users") && id!=null) {
            if(actor.getId()==id && (!"1".equals(values.get("enabled"))||!actor.getRole().equals(values.get("role")))) throw new IllegalArgumentException("不能停用自己或修改自己的角色");
            if("ADMIN".equals(old.get("role")) && (!"ADMIN".equals(values.get("role"))||"0".equals(values.get("enabled"))) && count("SELECT COUNT(*) FROM sys_user WHERE role='ADMIN' AND enabled=1 AND id<>?",id)==0) throw new IllegalArgumentException("至少保留一名启用的管理员");
        }
        if(id==null) {
            String marks=String.join(",",Collections.nCopies(values.size(),"?"));
            db.update("INSERT INTO "+c.table()+"("+String.join(",",values.keySet())+") VALUES ("+marks+")",values.values().toArray());
            // LAST_INSERT_ID is connection-local; @Transactional keeps the same connection.
            id=db.queryForObject("SELECT LAST_INSERT_ID()",Long.class);
        } else {
            List<Object> args=new ArrayList<>(values.values());args.add(id);
            db.update("UPDATE "+c.table()+" SET "+String.join(",",values.keySet().stream().map(k->k+"=?").toList())+" WHERE id=?",args.toArray());
        }
        db.update("INSERT INTO audit_log(actor_id,action,target_table,target_id,detail) VALUES (?,'SAVE',?,?,?)",actor.getId(),c.table(),id,"维护"+c.title());
    }
    private long count(String sql,Object...args) { return db.queryForObject(sql,Long.class,args); }
}

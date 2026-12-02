package cn.edu.drone;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpServletResponse;
import java.sql.SQLException;
import java.util.*;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DataAccessException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.stereotype.Component;
import org.springframework.ui.Model;
import org.springframework.web.bind.MissingServletRequestParameterException;
import org.springframework.web.bind.annotation.ControllerAdvice;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.ModelAttribute;
import org.springframework.web.method.annotation.MethodArgumentTypeMismatchException;
import org.springframework.web.servlet.HandlerInterceptor;
import org.springframework.web.servlet.ModelAndView;
import org.springframework.web.servlet.config.annotation.InterceptorRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;
import static cn.edu.drone.Ui.*;

@ControllerAdvice
class WebSupport {
    @ModelAttribute
    void common(Model model,Authentication authentication,HttpServletRequest request) {
        model.addAttribute("stats",List.of());model.addAttribute("filters",List.of());
        model.addAttribute("topActions",List.of());model.addAttribute("pagination",null);
        model.addAttribute("emptyMessage","暂无记录，可以通过右上方操作开始。");
        model.addAttribute("active",request.getRequestURI());
        model.addAttribute("subtitle","固定站点配送 · 飞行状态为人工模拟记录");
        if(authentication!=null && authentication.getPrincipal() instanceof SecurityConfig.Account a) {
            model.addAttribute("user",map("id",a.getId(),"username",a.getUsername(),"displayName",a.getDisplayName(),"role",label(a.getRole())));
            List<Map<String,Object>> groups=new ArrayList<>();
            List<Map<String,Object>> operations=new ArrayList<>();
            operations.add(link("运营总览","/"));
            if(a.is("ADMIN","DISPATCHER","CUSTOMER"))operations.add(link("物流订单","/orders"));
            if(a.is("ADMIN","DISPATCHER")){operations.add(link("任务调度","/tasks"));operations.add(link("异常处理","/exceptions"));}
            if(a.is("ADMIN","OPERATOR"))operations.add(link("设备维修","/maintenance"));
            groups.add(map("label","运营","items",operations));
            if(!a.is("CUSTOMER")) {
                List<Map<String,Object>> data=new ArrayList<>();
                data.add(link("配送站点","/data/stations"));data.add(link("无人机机型","/data/models"));
                data.add(link("无人机设备","/data/drones"));data.add(link("配送航线","/data/routes"));data.add(link("运营报表","/reports"));
                groups.add(map("label","基础资料","items",data));
            }
            if(a.is("ADMIN")) {
                List<Map<String,Object>> system=new ArrayList<>();
                system.add(link("用户账号","/users"));system.add(link("审计日志","/audit"));
                groups.add(map("label","系统","items",system));
            }
            model.addAttribute("navGroups",groups);
        }
    }
    @ExceptionHandler({MethodArgumentTypeMismatchException.class, MissingServletRequestParameterException.class})
    ModelAndView invalidParameter(Exception e,HttpServletResponse response) {
        response.setStatus(400);
        ModelAndView view=new ModelAndView("error");
        view.addObject("pageTitle","请求参数无效");
        view.addObject("error","请求地址或参数格式无效，请检查后重试。");
        view.addObject("status",400);
        return view;
    }
    @ExceptionHandler({IllegalArgumentException.class,DataAccessException.class,AccessDeniedException.class})
    ModelAndView problem(Exception e,HttpServletResponse response) {
        int status=e instanceof AccessDeniedException?403:400;
        String message=e instanceof DataAccessException?"数据校验失败：请检查编号是否重复、关联资料是否有效、数值是否符合限制。":e.getMessage();
        if(e instanceof DataAccessException) {
            for(Throwable t=e;t!=null;t=t.getCause()) if(t instanceof SQLException s) {
                if("45000".equals(s.getSQLState())) message=s.getMessage();
                else if(s.getErrorCode()==1213||s.getErrorCode()==1205) message="当前资源正在被其他操作修改，请刷新后重试。";
            }
            LoggerFactory.getLogger(WebSupport.class).warn("Database operation rejected",e);
        }
        response.setStatus(status);
        ModelAndView view=new ModelAndView("error");view.addObject("pageTitle","操作未完成");view.addObject("error",message);view.addObject("status",status);
        return view;
    }
}

@Component
class SessionGuard implements WebMvcConfigurer {
    private final JdbcTemplate db;
    SessionGuard(JdbcTemplate db){this.db=db;}
    @Override public void addInterceptors(InterceptorRegistry registry) {
        registry.addInterceptor(new HandlerInterceptor() {
            @Override public boolean preHandle(HttpServletRequest req,HttpServletResponse res,Object handler) throws Exception {
                var auth=SecurityContextHolder.getContext().getAuthentication();
                if(auth!=null && auth.getPrincipal() instanceof SecurityConfig.Account a) {
                    var rows=db.queryForList("SELECT role,username,CAST(enabled AS UNSIGNED) enabled FROM sys_user WHERE id=?",a.getId());
                    if(rows.isEmpty() || ((Number)rows.get(0).get("enabled")).intValue()!=1 || !a.getRole().equals(rows.get(0).get("role")) || !a.getUsername().equals(rows.get(0).get("username"))) {
                        req.getSession().invalidate();SecurityContextHolder.clearContext();res.sendRedirect("/login?expired");return false;
                    }
                }
                return true;
            }
        }).excludePathPatterns("/app.css","/app.js","/error","/login");
    }
}

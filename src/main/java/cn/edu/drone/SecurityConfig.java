package cn.edu.drone;

import java.util.List;
import java.util.Map;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.CommandLineRunner;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.userdetails.User;
import org.springframework.security.core.userdetails.UserDetailsService;
import org.springframework.security.core.userdetails.UsernameNotFoundException;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.header.writers.ReferrerPolicyHeaderWriter;

@Configuration
public class SecurityConfig {
    public static final class Account extends User {
        private final long id;
        private final String displayName;
        private final String role;
        Account(Map<String, Object> row) {
            super(row.get("username").toString(), row.get("password_hash").toString(),
                ((Number) row.get("enabled")).intValue() == 1, true, true, true,
                List.of(new SimpleGrantedAuthority("ROLE_" + row.get("role"))));
            id = ((Number) row.get("id")).longValue();
            displayName = row.get("display_name").toString();
            role = row.get("role").toString();
        }
        public long getId() { return id; }
        public String getDisplayName() { return displayName; }
        public String getRole() { return role; }
        public boolean is(String... roles) { return List.of(roles).contains(role); }
    }

    @Bean PasswordEncoder passwordEncoder() { return new BCryptPasswordEncoder(); }

    @Bean UserDetailsService users(JdbcTemplate db) {
        return username -> {
            var rows = db.queryForList("SELECT id,username,password_hash,display_name,phone,role,CAST(enabled AS UNSIGNED) enabled FROM sys_user WHERE username=?", username);
            if (rows.isEmpty()) throw new UsernameNotFoundException("账号或密码错误");
            return new Account(rows.get(0));
        };
    }

    @Bean SecurityFilterChain security(HttpSecurity http) throws Exception {
        return http.authorizeHttpRequests(a -> a
                .requestMatchers("/login", "/app.css", "/app.js", "/error").permitAll()
                .requestMatchers("/users/**", "/audit/**").hasRole("ADMIN")
                .requestMatchers("/data/**").hasAnyRole("ADMIN", "DISPATCHER", "OPERATOR")
                .requestMatchers("/tasks/**", "/exceptions/**").hasAnyRole("ADMIN", "DISPATCHER")
                .requestMatchers("/maintenance/**").hasAnyRole("ADMIN", "OPERATOR")
                .requestMatchers("/reports/**").hasAnyRole("ADMIN", "DISPATCHER", "OPERATOR")
                .requestMatchers("/orders/**").hasAnyRole("ADMIN", "DISPATCHER", "CUSTOMER")
                .anyRequest().authenticated())
            .formLogin(f -> f.loginPage("/login").defaultSuccessUrl("/", true).permitAll())
            .logout(l -> l.logoutSuccessUrl("/login?logout"))
            .headers(h -> h
                .contentSecurityPolicy(csp -> csp.policyDirectives(
                    "default-src 'self'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'; img-src 'self' data:; script-src 'self'; style-src 'self'"))
                .referrerPolicy(r -> r.policy(ReferrerPolicyHeaderWriter.ReferrerPolicy.SAME_ORIGIN)))
            .build();
    }

    @Bean CommandLineRunner demoUsers(JdbcTemplate db, PasswordEncoder encoder,
            @Value("${app.demo}") boolean demo, @Value("${app.demo-password}") String password) {
        return args -> {
            if (!demo) return;
            if (password.length() < 10) throw new IllegalArgumentException("DEMO_PASSWORD 至少10位");
            String hash = encoder.encode(password);
            String[][] users = {{"admin", "系统管理员", "ADMIN"}, {"dispatch", "调度员", "DISPATCHER"},
                {"operator", "运维人员", "OPERATOR"}, {"customer", "演示客户", "CUSTOMER"}, {"customer2", "第二客户", "CUSTOMER"}};
            for (String[] u : users) {
                db.update("INSERT INTO sys_user(username,password_hash,display_name,phone,role,enabled) SELECT ?,?,?,NULL,?,1 WHERE NOT EXISTS(SELECT 1 FROM sys_user WHERE username=?)", u[0], hash, u[1], u[2], u[0]);
            }
        };
    }
}

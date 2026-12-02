package cn.edu.drone;

import java.sql.CallableStatement;
import java.util.Collections;
import org.springframework.jdbc.core.ConnectionCallback;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;

@Service
public class Workflow {
    private final JdbcTemplate db;
    Workflow(JdbcTemplate db){this.db=db;}
    void call(String procedure,Object...args) {
        // Names are constants at call sites, all user values are JDBC parameters.
        db.execute((ConnectionCallback<Void>) connection->{
            try(CallableStatement s=connection.prepareCall("{call "+procedure+"("+String.join(",",Collections.nCopies(args.length,"?"))+")}")) {
                for(int i=0;i<args.length;i++)s.setObject(i+1,args[i]);
                s.execute();
            }
            return null;
        });
    }
}

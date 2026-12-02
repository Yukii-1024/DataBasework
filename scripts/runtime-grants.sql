-- Run as database administrator after migrations. These are local-demo credentials only.
-- Routines execute with their migration owner's privileges; application cannot directly change orders/tasks or erase logs.
REVOKE ALL PRIVILEGES, GRANT OPTION FROM 'drone_app'@'localhost';
GRANT SELECT, EXECUTE ON drone_logistics.* TO 'drone_app'@'localhost';
GRANT INSERT, UPDATE ON drone_logistics.sys_user TO 'drone_app'@'localhost';
GRANT INSERT, UPDATE ON drone_logistics.station TO 'drone_app'@'localhost';
GRANT INSERT, UPDATE ON drone_logistics.drone_model TO 'drone_app'@'localhost';
GRANT INSERT, UPDATE ON drone_logistics.drone TO 'drone_app'@'localhost';
GRANT INSERT, UPDATE ON drone_logistics.route TO 'drone_app'@'localhost';
GRANT INSERT ON drone_logistics.audit_log TO 'drone_app'@'localhost';

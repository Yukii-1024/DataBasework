DELIMITER $$

CREATE TRIGGER trg_order_insert AFTER INSERT ON delivery_order FOR EACH ROW
BEGIN
    INSERT INTO order_event(order_id,from_status,to_status,actor_id,note)
    VALUES(NEW.id,NULL,NEW.status,NEW.updated_by,'订单创建，运费按下单时航线价格快照计算');
    INSERT INTO audit_log(actor_id,action,target_table,target_id,detail)
    VALUES(NEW.updated_by,'ORDER_CREATE','delivery_order',NEW.id,CONCAT('创建订单 ',NEW.order_no));
END$$

CREATE TRIGGER trg_order_status AFTER UPDATE ON delivery_order FOR EACH ROW
BEGIN
    DECLARE v_task BIGINT DEFAULT NULL;
    IF OLD.status <> NEW.status THEN
        SELECT task_id INTO v_task FROM task_order WHERE order_id = NEW.id ORDER BY id DESC LIMIT 1 FOR SHARE;
        INSERT INTO order_event(order_id,task_id,from_status,to_status,actor_id,note)
        VALUES(NEW.id,v_task,OLD.status,NEW.status,NEW.updated_by,CONCAT('订单状态：',OLD.status,' → ',NEW.status));
        INSERT INTO audit_log(actor_id,action,target_table,target_id,detail)
        VALUES(NEW.updated_by,'ORDER_STATUS','delivery_order',NEW.id,CONCAT(OLD.status,' → ',NEW.status));
    END IF;
END$$

CREATE TRIGGER trg_task_insert AFTER INSERT ON flight_task FOR EACH ROW
BEGIN
    INSERT INTO task_event(task_id,from_status,to_status,actor_id,note)
    VALUES(NEW.id,NULL,NEW.status,NEW.updated_by,'调度创建运输任务');
    INSERT INTO audit_log(actor_id,action,target_table,target_id,detail)
    VALUES(NEW.updated_by,'TASK_CREATE','flight_task',NEW.id,CONCAT('创建任务 ',NEW.task_no));
END$$

CREATE TRIGGER trg_task_status AFTER UPDATE ON flight_task FOR EACH ROW
BEGIN
    IF OLD.status <> NEW.status THEN
        INSERT INTO task_event(task_id,from_status,to_status,actor_id,note)
        VALUES(NEW.id,OLD.status,NEW.status,NEW.updated_by,CONCAT('任务状态：',OLD.status,' → ',NEW.status));
        INSERT INTO audit_log(actor_id,action,target_table,target_id,detail)
        VALUES(NEW.updated_by,'TASK_STATUS','flight_task',NEW.id,CONCAT(OLD.status,' → ',NEW.status));
    END IF;
END$$

CREATE PROCEDURE sp_create_order(
    IN p_actor BIGINT, IN p_route_id BIGINT,
    IN p_recipient_name VARCHAR(100), IN p_recipient_phone VARCHAR(32),
    IN p_item_name VARCHAR(200), IN p_weight DECIMAL(10,2), IN p_remark VARCHAR(1000)
)
BEGIN
    DECLARE v_role VARCHAR(20) DEFAULT NULL;
    DECLARE v_origin BIGINT DEFAULT NULL;
    DECLARE v_destination BIGINT;
    DECLARE v_route_enabled BOOLEAN;
    DECLARE v_origin_enabled BOOLEAN;
    DECLARE v_destination_enabled BOOLEAN;
    DECLARE v_base DECIMAL(10,2);
    DECLARE v_per_kg DECIMAL(10,2);
    DECLARE v_id BIGINT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT role INTO v_role FROM sys_user WHERE id = p_actor AND enabled = TRUE FOR SHARE;
    IF v_role IS NULL OR v_role NOT IN ('ADMIN','CUSTOMER') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '当前账号无下单权限或已停用';
    END IF;
    IF p_recipient_name IS NULL OR CHAR_LENGTH(TRIM(p_recipient_name)) = 0
       OR p_recipient_phone IS NULL OR CHAR_LENGTH(TRIM(p_recipient_phone)) = 0
       OR p_item_name IS NULL OR CHAR_LENGTH(TRIM(p_item_name)) = 0
       OR p_weight IS NULL OR p_weight <= 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写收件人、联系电话、物品名称及正数重量';
    END IF;
    SELECT origin_station_id,destination_station_id,enabled,base_fee,per_kg_fee
      INTO v_origin,v_destination,v_route_enabled,v_base,v_per_kg
      FROM route WHERE id = p_route_id FOR SHARE;
    IF v_origin IS NULL OR v_route_enabled <> TRUE THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '航线不存在或已停用';
    END IF;
    IF v_origin < v_destination THEN
        SELECT enabled INTO v_origin_enabled FROM station WHERE id = v_origin FOR SHARE;
        SELECT enabled INTO v_destination_enabled FROM station WHERE id = v_destination FOR SHARE;
    ELSE
        SELECT enabled INTO v_destination_enabled FROM station WHERE id = v_destination FOR SHARE;
        SELECT enabled INTO v_origin_enabled FROM station WHERE id = v_origin FOR SHARE;
    END IF;
    IF v_origin_enabled <> TRUE OR v_destination_enabled <> TRUE THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '起点或终点站已停用，无法下单';
    END IF;
    INSERT INTO delivery_order(order_no,customer_id,origin_station_id,destination_station_id,
        recipient_name,recipient_phone,item_name,weight_kg,base_fee,per_kg_fee,status,remark,updated_by)
    VALUES(CONCAT('O',REPLACE(UUID(),'-','')),p_actor,v_origin,v_destination,
        TRIM(p_recipient_name),TRIM(p_recipient_phone),TRIM(p_item_name),p_weight,v_base,v_per_kg,'PENDING',p_remark,p_actor);
    SET v_id = LAST_INSERT_ID();
    COMMIT;
    SELECT v_id AS id;
END$$

CREATE PROCEDURE sp_order_action(IN p_actor BIGINT, IN p_order_id BIGINT, IN p_action VARCHAR(20))
BEGIN
    DECLARE v_role VARCHAR(20) DEFAULT NULL;
    DECLARE v_customer BIGINT DEFAULT NULL;
    DECLARE v_status VARCHAR(20);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT role INTO v_role FROM sys_user WHERE id = p_actor AND enabled = TRUE FOR SHARE;
    IF v_role IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '当前账号不存在或已停用';
    END IF;
    IF p_action IS NULL OR p_action NOT IN ('APPROVE','CANCEL','SIGN') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '不支持的订单操作';
    END IF;
    IF (p_action = 'APPROVE' AND v_role NOT IN ('ADMIN','DISPATCHER'))
       OR (p_action IN ('CANCEL','SIGN') AND v_role NOT IN ('ADMIN','CUSTOMER')) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '当前角色无权执行此订单操作';
    END IF;
    SELECT customer_id,status INTO v_customer,v_status FROM delivery_order WHERE id = p_order_id FOR UPDATE;
    IF v_customer IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '订单不存在';
    END IF;
    IF p_action IN ('CANCEL','SIGN') AND v_role <> 'ADMIN' AND v_customer <> p_actor THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '只能操作本人订单';
    END IF;
    CASE p_action
        WHEN 'APPROVE' THEN
            IF v_status <> 'PENDING' THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '只有待审核订单可以审核通过';
            END IF;
            UPDATE delivery_order SET status = 'READY',updated_by = p_actor WHERE id = p_order_id;
        WHEN 'CANCEL' THEN
            IF v_status NOT IN ('PENDING','READY') THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '只有待审核或待分配订单可以取消';
            END IF;
            UPDATE delivery_order SET status = 'CANCELLED',updated_by = p_actor WHERE id = p_order_id;
        WHEN 'SIGN' THEN
            IF v_status <> 'ARRIVED' THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '只有已到站订单可以签收';
            END IF;
            UPDATE delivery_order SET status = 'SIGNED',signed_at = CURRENT_TIMESTAMP,updated_by = p_actor WHERE id = p_order_id;
    END CASE;
    COMMIT;
END$$

CREATE PROCEDURE sp_assign_task(
    IN p_actor BIGINT, IN p_route_id BIGINT, IN p_drone_id BIGINT,
    IN p_orders_json JSON, IN p_planned_at DATETIME
)
BEGIN
    DECLARE v_role VARCHAR(20) DEFAULT NULL;
    DECLARE v_model BIGINT DEFAULT NULL;
    DECLARE v_station BIGINT;
    DECLARE v_drone_status VARCHAR(20);
    DECLARE v_battery INT;
    DECLARE v_payload DECIMAL(10,2);
    DECLARE v_range DECIMAL(10,2);
    DECLARE v_distance DECIMAL(10,2);
    DECLARE v_origin BIGINT DEFAULT NULL;
    DECLARE v_destination BIGINT;
    DECLARE v_route_enabled BOOLEAN;
    DECLARE v_origin_enabled BOOLEAN;
    DECLARE v_destination_enabled BOOLEAN;
    DECLARE v_task BIGINT;
    DECLARE v_order BIGINT;
    DECLARE v_order_status VARCHAR(20);
    DECLARE v_order_origin BIGINT;
    DECLARE v_order_destination BIGINT;
    DECLARE v_weight DECIMAL(10,2);
    DECLARE v_total DECIMAL(20,2) DEFAULT 0;
    DECLARE v_count INT;
    DECLARE v_distinct INT;
    DECLARE v_index INT DEFAULT 0;
    DECLARE v_number DECIMAL(65,0);
    DECLARE v_done BOOLEAN DEFAULT FALSE;
    DECLARE c_orders CURSOR FOR
        SELECT j.order_id FROM JSON_TABLE(p_orders_json,'$[*]' COLUMNS(order_id BIGINT PATH '$' ERROR ON EMPTY ERROR ON ERROR)) j
        ORDER BY j.order_id;
    DECLARE EXIT HANDLER FOR 1062 BEGIN
        ROLLBACK;
        RESIGNAL SET MESSAGE_TEXT = '订单已存在有效分配，请刷新后重试';
    END;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT role INTO v_role FROM sys_user WHERE id = p_actor AND enabled = TRUE FOR SHARE;
    IF v_role IS NULL OR v_role NOT IN ('ADMIN','DISPATCHER') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '当前账号无调度权限或已停用';
    END IF;
    IF p_orders_json IS NULL OR JSON_TYPE(p_orders_json) <> 'ARRAY' OR JSON_LENGTH(p_orders_json) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请选择至少一个订单，订单列表须为数组';
    END IF;
    SET v_count = JSON_LENGTH(p_orders_json);
    WHILE v_index < v_count DO
        IF JSON_TYPE(JSON_EXTRACT(p_orders_json,CONCAT('$[',v_index,']'))) <> 'INTEGER' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '订单编号必须为正整数';
        END IF;
        SET v_number = CAST(JSON_UNQUOTE(JSON_EXTRACT(p_orders_json,CONCAT('$[',v_index,']'))) AS DECIMAL(65,0));
        IF v_number < 1 OR v_number > 9223372036854775807 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '订单编号超出有效范围';
        END IF;
        SET v_index = v_index + 1;
    END WHILE;
    SELECT COUNT(DISTINCT j.order_id) INTO v_distinct
    FROM JSON_TABLE(p_orders_json,'$[*]' COLUMNS(order_id BIGINT PATH '$')) j;
    IF v_count <> v_distinct THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '同一任务不可重复选择订单';
    END IF;
    IF p_planned_at IS NOT NULL AND p_planned_at < CURRENT_TIMESTAMP THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '计划起飞时间不能早于当前时间';
    END IF;
    SELECT model_id,current_station_id,battery_pct,status INTO v_model,v_station,v_battery,v_drone_status
      FROM drone WHERE id = p_drone_id FOR UPDATE;
    IF v_model IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '无人机不存在';
    END IF;
    IF v_drone_status <> 'IDLE' OR v_battery < 30 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '无人机须为空闲状态且电量至少为30%';
    END IF;
    SELECT max_payload_kg,max_range_km INTO v_payload,v_range FROM drone_model WHERE id = v_model FOR SHARE;
    SELECT origin_station_id,destination_station_id,enabled,distance_km
      INTO v_origin,v_destination,v_route_enabled,v_distance FROM route WHERE id = p_route_id FOR SHARE;
    IF v_origin IS NULL OR v_route_enabled <> TRUE THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '航线不存在或已停用';
    END IF;
    IF v_origin < v_destination THEN
        SELECT enabled INTO v_origin_enabled FROM station WHERE id = v_origin FOR SHARE;
        SELECT enabled INTO v_destination_enabled FROM station WHERE id = v_destination FOR SHARE;
    ELSE
        SELECT enabled INTO v_destination_enabled FROM station WHERE id = v_destination FOR SHARE;
        SELECT enabled INTO v_origin_enabled FROM station WHERE id = v_origin FOR SHARE;
    END IF;
    IF v_origin_enabled <> TRUE OR v_destination_enabled <> TRUE THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '起点或终点站已停用，无法分配';
    END IF;
    IF v_station IS NULL OR v_station <> v_origin THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '无人机必须位于航线起点站';
    END IF;
    IF v_distance > v_range THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '航线距离超过机型最大航程';
    END IF;
    INSERT INTO flight_task(task_no,route_id,drone_id,dispatcher_id,status,planned_at,updated_by)
    VALUES(CONCAT('T',REPLACE(UUID(),'-','')),p_route_id,p_drone_id,p_actor,'ASSIGNED',COALESCE(p_planned_at,CURRENT_TIMESTAMP),p_actor);
    SET v_task = LAST_INSERT_ID();
    OPEN c_orders;
    order_loop: LOOP
        BEGIN
            DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;
            FETCH c_orders INTO v_order;
        END;
        IF v_done THEN LEAVE order_loop; END IF;
        SET v_order_status = NULL;
        SELECT status,origin_station_id,destination_station_id,weight_kg
          INTO v_order_status,v_order_origin,v_order_destination,v_weight
          FROM delivery_order WHERE id = v_order FOR UPDATE;
        IF v_order_status IS NULL OR v_order_status <> 'READY' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '所选订单不存在或已不再处于待分配状态';
        END IF;
        IF v_order_origin <> v_origin OR v_order_destination <> v_destination THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '全部订单的起终点必须与航线一致';
        END IF;
        SET v_total = v_total + v_weight;
        IF v_total > v_payload THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '订单总重量超过机型最大载重';
        END IF;
        INSERT INTO task_order(task_id,order_id) VALUES(v_task,v_order);
        UPDATE delivery_order SET status = 'ASSIGNED',updated_by = p_actor WHERE id = v_order;
    END LOOP;
    CLOSE c_orders;
    UPDATE drone SET status = 'RESERVED' WHERE id = p_drone_id;
    COMMIT;
END$$

CREATE PROCEDURE sp_task_action(IN p_actor BIGINT, IN p_task_id BIGINT, IN p_action VARCHAR(20))
BEGIN
    DECLARE v_role VARCHAR(20) DEFAULT NULL;
    DECLARE v_drone BIGINT DEFAULT NULL;
    DECLARE v_route BIGINT;
    DECLARE v_drone_status VARCHAR(20);
    DECLARE v_station BIGINT;
    DECLARE v_battery INT;
    DECLARE v_status VARCHAR(20) DEFAULT NULL;
    DECLARE v_origin BIGINT;
    DECLARE v_destination BIGINT;
    DECLARE v_route_enabled BOOLEAN;
    DECLARE v_origin_enabled BOOLEAN;
    DECLARE v_destination_enabled BOOLEAN;
    DECLARE v_exception BIGINT DEFAULT NULL;
    DECLARE v_order BIGINT;
    DECLARE v_order_status VARCHAR(20);
    DECLARE v_expected VARCHAR(20);
    DECLARE v_next VARCHAR(20);
    DECLARE v_count INT DEFAULT 0;
    DECLARE v_done BOOLEAN DEFAULT FALSE;
    DECLARE c_orders CURSOR FOR SELECT order_id FROM task_order
        WHERE task_id = p_task_id AND released_at IS NULL ORDER BY order_id FOR UPDATE;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT role INTO v_role FROM sys_user WHERE id = p_actor AND enabled = TRUE FOR SHARE;
    IF v_role IS NULL OR v_role NOT IN ('ADMIN','DISPATCHER') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '当前账号无调度权限或已停用';
    END IF;
    IF p_action IS NULL OR p_action NOT IN ('DEPART','COMPLETE','CANCEL') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '不支持的任务操作';
    END IF;
    -- Immutable foreign keys are discovered without locking; all mutable state is read again under locks.
    SELECT drone_id,route_id INTO v_drone,v_route FROM flight_task WHERE id = p_task_id;
    IF v_drone IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '任务不存在';
    END IF;
    SELECT status,current_station_id,battery_pct INTO v_drone_status,v_station,v_battery FROM drone WHERE id = v_drone FOR UPDATE;
    SELECT origin_station_id,destination_station_id,enabled INTO v_origin,v_destination,v_route_enabled FROM route WHERE id = v_route FOR SHARE;
    IF v_origin < v_destination THEN
        SELECT enabled INTO v_origin_enabled FROM station WHERE id = v_origin FOR SHARE;
        SELECT enabled INTO v_destination_enabled FROM station WHERE id = v_destination FOR SHARE;
    ELSE
        SELECT enabled INTO v_destination_enabled FROM station WHERE id = v_destination FOR SHARE;
        SELECT enabled INTO v_origin_enabled FROM station WHERE id = v_origin FOR SHARE;
    END IF;
    SELECT status INTO v_status FROM flight_task WHERE id = p_task_id FOR UPDATE;
    IF (p_action IN ('DEPART','CANCEL') AND v_status <> 'ASSIGNED')
       OR (p_action = 'COMPLETE' AND v_status <> 'FLYING') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '任务当前状态不允许此操作，请勿重复提交';
    END IF;
    IF p_action IN ('DEPART','CANCEL') AND (v_drone_status <> 'RESERVED' OR v_station IS NULL OR v_station <> v_origin) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '无人机预留状态或所在站点与任务不一致';
    END IF;
    IF p_action = 'COMPLETE' AND (v_drone_status <> 'FLYING' OR v_station IS NOT NULL) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '无人机飞行状态与任务不一致';
    END IF;
    IF p_action = 'DEPART' AND (v_route_enabled <> TRUE OR v_origin_enabled <> TRUE OR v_destination_enabled <> TRUE OR v_battery < 30) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '起飞前请确认航线与站点启用且无人机电量至少30%';
    END IF;
    IF p_action IN ('DEPART','COMPLETE','CANCEL') THEN
        SELECT id INTO v_exception FROM exception_record WHERE task_id = p_task_id AND status = 'OPEN' ORDER BY id LIMIT 1 FOR UPDATE;
        IF v_exception IS NOT NULL THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '任务存在未处理异常，请先处理异常再操作任务';
        END IF;
    END IF;
    CASE p_action
        WHEN 'DEPART' THEN
            SET v_expected = 'ASSIGNED';
            SET v_next = 'IN_TRANSIT';
            UPDATE flight_task SET status = 'FLYING',departed_at = CURRENT_TIMESTAMP,updated_by = p_actor WHERE id = p_task_id;
        WHEN 'COMPLETE' THEN
            SET v_expected = 'IN_TRANSIT';
            SET v_next = 'ARRIVED';
            UPDATE flight_task SET status = 'COMPLETED',arrived_at = CURRENT_TIMESTAMP,updated_by = p_actor WHERE id = p_task_id;
        WHEN 'CANCEL' THEN
            SET v_expected = 'ASSIGNED';
            SET v_next = 'READY';
            UPDATE flight_task SET status = 'CANCELLED',updated_by = p_actor WHERE id = p_task_id;
    END CASE;
    OPEN c_orders;
    order_loop: LOOP
        BEGIN
            DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;
            FETCH c_orders INTO v_order;
        END;
        IF v_done THEN LEAVE order_loop; END IF;
        SET v_order_status = NULL;
        SELECT status INTO v_order_status FROM delivery_order WHERE id = v_order FOR UPDATE;
        IF v_order_status IS NULL OR v_order_status <> v_expected THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '任务关联订单状态不一致，操作已回滚';
        END IF;
        UPDATE delivery_order SET status = v_next,updated_by = p_actor WHERE id = v_order;
        SET v_count = v_count + 1;
    END LOOP;
    CLOSE c_orders;
    IF v_count = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '任务没有有效订单，不能执行运输操作';
    END IF;
    CASE p_action
        WHEN 'DEPART' THEN
            UPDATE drone SET status = 'FLYING',current_station_id = NULL WHERE id = v_drone;
        WHEN 'COMPLETE' THEN
            UPDATE task_order SET released_at = CURRENT_TIMESTAMP,release_reason = '运输完成，到站卸货'
              WHERE task_id = p_task_id AND released_at IS NULL;
            UPDATE drone SET status = 'IDLE',current_station_id = v_destination WHERE id = v_drone;
        WHEN 'CANCEL' THEN
            UPDATE task_order SET released_at = CURRENT_TIMESTAMP,release_reason = '起飞前取消任务'
              WHERE task_id = p_task_id AND released_at IS NULL;
            UPDATE drone SET status = 'IDLE' WHERE id = v_drone;
    END CASE;
    COMMIT;
END$$

CREATE PROCEDURE sp_report_exception(
    IN p_actor BIGINT, IN p_task_id BIGINT, IN p_type VARCHAR(20), IN p_description VARCHAR(2000)
)
BEGIN
    DECLARE v_role VARCHAR(20) DEFAULT NULL;
    DECLARE v_drone BIGINT DEFAULT NULL;
    DECLARE v_drone_status VARCHAR(20);
    DECLARE v_status VARCHAR(20);
    DECLARE v_existing BIGINT DEFAULT NULL;
    DECLARE v_exception BIGINT;
    DECLARE v_order BIGINT;
    DECLARE v_order_status VARCHAR(20);
    DECLARE v_expected VARCHAR(20);
    DECLARE v_done BOOLEAN DEFAULT FALSE;
    DECLARE v_count INT DEFAULT 0;
    DECLARE c_orders CURSOR FOR SELECT order_id FROM task_order
        WHERE task_id = p_task_id AND released_at IS NULL ORDER BY order_id FOR UPDATE;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT role INTO v_role FROM sys_user WHERE id = p_actor AND enabled = TRUE FOR SHARE;
    IF v_role IS NULL OR v_role NOT IN ('ADMIN','DISPATCHER') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '当前账号无异常上报权限或已停用';
    END IF;
    IF p_type IS NULL OR p_type NOT IN ('DELAY','FAULT','DAMAGE') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '异常类型须为延误、故障或货损';
    END IF;
    IF p_description IS NULL OR CHAR_LENGTH(TRIM(p_description)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写异常情况说明';
    END IF;
    SELECT drone_id INTO v_drone FROM flight_task WHERE id = p_task_id;
    IF v_drone IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '任务不存在';
    END IF;
    SELECT status INTO v_drone_status FROM drone WHERE id = v_drone FOR UPDATE;
    SELECT status INTO v_status FROM flight_task WHERE id = p_task_id FOR UPDATE;
    IF v_status NOT IN ('ASSIGNED','FLYING') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '只有待起飞或飞行中的任务可以上报异常';
    END IF;
    IF (v_status = 'ASSIGNED' AND v_drone_status <> 'RESERVED') OR (v_status = 'FLYING' AND v_drone_status <> 'FLYING') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '无人机与任务状态不一致，无法上报';
    END IF;
    SELECT id INTO v_existing FROM exception_record WHERE task_id = p_task_id AND status = 'OPEN' ORDER BY id LIMIT 1 FOR UPDATE;
    IF v_existing IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '该任务已有未处理异常，请先处置';
    END IF;
    INSERT INTO exception_record(task_id,type,description,reported_by)
    VALUES(p_task_id,p_type,TRIM(p_description),p_actor);
    SET v_exception = LAST_INSERT_ID();
    IF p_type = 'DELAY' THEN
        INSERT INTO task_event(task_id,from_status,to_status,actor_id,note)
        VALUES(p_task_id,v_status,v_status,p_actor,'已上报延误，处置前禁止起飞或完成任务');
    ELSE
        SET v_expected = IF(v_status = 'ASSIGNED','ASSIGNED','IN_TRANSIT');
        UPDATE flight_task SET status = 'EXCEPTION',updated_by = p_actor WHERE id = p_task_id;
        OPEN c_orders;
        order_loop: LOOP
            BEGIN
                DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;
                FETCH c_orders INTO v_order;
            END;
            IF v_done THEN LEAVE order_loop; END IF;
            SET v_order_status = NULL;
            SELECT status INTO v_order_status FROM delivery_order WHERE id = v_order FOR UPDATE;
            IF v_order_status IS NULL OR v_order_status <> v_expected THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '关联订单状态不一致，异常上报已回滚';
            END IF;
            UPDATE delivery_order SET status = 'EXCEPTION',updated_by = p_actor WHERE id = v_order;
            SET v_count = v_count + 1;
        END LOOP;
        CLOSE c_orders;
        IF v_count = 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '任务缺少有效关联订单';
        END IF;
    END IF;
    INSERT INTO audit_log(actor_id,action,target_table,target_id,detail)
    VALUES(p_actor,'EXCEPTION_REPORT','exception_record',v_exception,CONCAT('任务 ',p_task_id,'；类型 ',p_type,'；',LEFT(TRIM(p_description),1800)));
    COMMIT;
END$$

CREATE PROCEDURE sp_resolve_exception(
    IN p_actor BIGINT, IN p_exception_id BIGINT, IN p_resolution VARCHAR(2000),
    IN p_station_id BIGINT, IN p_drone_fault BOOLEAN
)
BEGIN
    DECLARE v_role VARCHAR(20) DEFAULT NULL;
    DECLARE v_task BIGINT DEFAULT NULL;
    DECLARE v_drone BIGINT;
    DECLARE v_route BIGINT;
    DECLARE v_drone_status VARCHAR(20);
    DECLARE v_task_status VARCHAR(20);
    DECLARE v_departed DATETIME;
    DECLARE v_type VARCHAR(20);
    DECLARE v_exception_status VARCHAR(20);
    DECLARE v_origin BIGINT;
    DECLARE v_destination BIGINT;
    DECLARE v_station_enabled BOOLEAN;
    DECLARE v_order BIGINT;
    DECLARE v_order_status VARCHAR(20);
    DECLARE v_next VARCHAR(20);
    DECLARE v_done BOOLEAN DEFAULT FALSE;
    DECLARE v_count INT DEFAULT 0;
    DECLARE c_orders CURSOR FOR SELECT order_id FROM task_order
        WHERE task_id = v_task AND released_at IS NULL ORDER BY order_id FOR UPDATE;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT role INTO v_role FROM sys_user WHERE id = p_actor AND enabled = TRUE FOR SHARE;
    IF v_role IS NULL OR v_role NOT IN ('ADMIN','DISPATCHER') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '当前账号无异常处置权限或已停用';
    END IF;
    IF p_resolution IS NULL OR CHAR_LENGTH(TRIM(p_resolution)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写异常处置结果';
    END IF;
    SELECT task_id INTO v_task FROM exception_record WHERE id = p_exception_id;
    IF v_task IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '异常记录不存在';
    END IF;
    SELECT drone_id,route_id INTO v_drone,v_route FROM flight_task WHERE id = v_task;
    SELECT status INTO v_drone_status FROM drone WHERE id = v_drone FOR UPDATE;
    SELECT origin_station_id,destination_station_id INTO v_origin,v_destination FROM route WHERE id = v_route FOR SHARE;
    IF v_origin < v_destination THEN
        SELECT enabled INTO v_station_enabled FROM station WHERE id = v_origin FOR SHARE;
        SELECT enabled INTO v_station_enabled FROM station WHERE id = v_destination FOR SHARE;
    ELSE
        SELECT enabled INTO v_station_enabled FROM station WHERE id = v_destination FOR SHARE;
        SELECT enabled INTO v_station_enabled FROM station WHERE id = v_origin FOR SHARE;
    END IF;
    SELECT status,departed_at INTO v_task_status,v_departed FROM flight_task WHERE id = v_task FOR UPDATE;
    SELECT type,status INTO v_type,v_exception_status FROM exception_record WHERE id = p_exception_id FOR UPDATE;
    IF v_exception_status <> 'OPEN' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '该异常已处理，请勿重复提交';
    END IF;
    IF v_type = 'DELAY' THEN
        INSERT INTO task_event(task_id,from_status,to_status,actor_id,note)
        VALUES(v_task,v_task_status,v_task_status,p_actor,'延误异常已处置，任务状态保持不变');
    ELSE
        IF p_station_id IS NULL OR p_station_id NOT IN (v_origin,v_destination) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请人工确认已落地卸货，恢复站点必须为本航线起点或终点';
        END IF;
        IF v_departed IS NULL AND p_station_id <> v_origin THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '未起飞的异常任务只能在起点站解除分配';
        END IF;
        IF p_drone_fault IS NULL OR p_drone_fault NOT IN (0,1) THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请明确确认无人机是否故障';
        END IF;
        IF v_task_status <> 'EXCEPTION' THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '任务状态不允许恢复处置';
        END IF;
        IF (v_departed IS NULL AND v_drone_status <> 'RESERVED') OR (v_departed IS NOT NULL AND v_drone_status <> 'FLYING') THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '无人机占用状态与异常任务不一致';
        END IF;
        SET v_next = IF(p_station_id = v_origin,'READY','ARRIVED');
        UPDATE flight_task SET status = 'CANCELLED',updated_by = p_actor WHERE id = v_task;
        OPEN c_orders;
        order_loop: LOOP
            BEGIN
                DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;
                FETCH c_orders INTO v_order;
            END;
            IF v_done THEN LEAVE order_loop; END IF;
            SET v_order_status = NULL;
            SELECT status INTO v_order_status FROM delivery_order WHERE id = v_order FOR UPDATE;
            IF v_order_status IS NULL OR v_order_status <> 'EXCEPTION' THEN
                SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '关联订单状态不一致，恢复操作已回滚';
            END IF;
            UPDATE delivery_order SET status = v_next,updated_by = p_actor WHERE id = v_order;
            SET v_count = v_count + 1;
        END LOOP;
        CLOSE c_orders;
        IF v_count = 0 THEN
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '异常任务缺少有效关联订单';
        END IF;
        UPDATE task_order SET released_at = CURRENT_TIMESTAMP,
            release_reason = IF(p_station_id = v_origin,'人工确认起点落地卸货，重新待分配','人工确认终点落地卸货，等待签收')
          WHERE task_id = v_task AND released_at IS NULL;
        UPDATE drone SET current_station_id = p_station_id,status = IF(p_drone_fault = TRUE,'FAULT','IDLE') WHERE id = v_drone;
    END IF;
    UPDATE exception_record SET status = 'RESOLVED',resolved_by = p_actor,resolution = TRIM(p_resolution),resolved_at = CURRENT_TIMESTAMP
      WHERE id = p_exception_id;
    INSERT INTO audit_log(actor_id,action,target_table,target_id,detail)
    VALUES(p_actor,'EXCEPTION_RESOLVE','exception_record',p_exception_id,
        CONCAT(IF(v_type = 'DELAY','延误处置','人工确认落地卸货恢复'),
            IF(v_type = 'DELAY','',CONCAT('；恢复站点 ',p_station_id,'；无人机 ',IF(p_drone_fault,'FAULT','IDLE'))),
            '；',LEFT(TRIM(p_resolution),1800)));
    COMMIT;
END$$

CREATE PROCEDURE sp_start_maintenance(IN p_actor BIGINT, IN p_drone_id BIGINT, IN p_description VARCHAR(2000))
BEGIN
    DECLARE v_role VARCHAR(20) DEFAULT NULL;
    DECLARE v_status VARCHAR(20) DEFAULT NULL;
    DECLARE v_station BIGINT;
    DECLARE v_existing BIGINT DEFAULT NULL;
    DECLARE v_maintenance BIGINT;
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT role INTO v_role FROM sys_user WHERE id = p_actor AND enabled = TRUE FOR SHARE;
    IF v_role IS NULL OR v_role NOT IN ('ADMIN','OPERATOR') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '当前账号无维修权限或已停用';
    END IF;
    IF p_description IS NULL OR CHAR_LENGTH(TRIM(p_description)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写检修原因';
    END IF;
    SELECT status,current_station_id INTO v_status,v_station FROM drone WHERE id = p_drone_id FOR UPDATE;
    IF v_status IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '无人机不存在';
    END IF;
    IF v_status NOT IN ('IDLE','FAULT') OR v_station IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '只有已在站点落地的空闲或故障无人机可以检修';
    END IF;
    SELECT id INTO v_existing FROM maintenance_record WHERE drone_id = p_drone_id AND status = 'OPEN' ORDER BY id LIMIT 1 FOR UPDATE;
    IF v_existing IS NOT NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '该无人机已有未完成维修';
    END IF;
    UPDATE drone SET status = 'MAINTENANCE' WHERE id = p_drone_id;
    INSERT INTO maintenance_record(drone_id,operator_id,description)
    VALUES(p_drone_id,p_actor,TRIM(p_description));
    SET v_maintenance = LAST_INSERT_ID();
    INSERT INTO audit_log(actor_id,action,target_table,target_id,detail)
    VALUES(p_actor,'MAINTENANCE_START','maintenance_record',v_maintenance,CONCAT('无人机 ',p_drone_id,'；',LEFT(TRIM(p_description),1800)));
    COMMIT;
END$$

CREATE PROCEDURE sp_finish_maintenance(
    IN p_actor BIGINT, IN p_maintenance_id BIGINT, IN p_work_done VARCHAR(2000),
    IN p_cost DECIMAL(12,2), IN p_battery INT
)
BEGIN
    DECLARE v_role VARCHAR(20) DEFAULT NULL;
    DECLARE v_drone BIGINT DEFAULT NULL;
    DECLARE v_station BIGINT;
    DECLARE v_drone_status VARCHAR(20);
    DECLARE v_status VARCHAR(20);
    DECLARE EXIT HANDLER FOR SQLEXCEPTION BEGIN ROLLBACK; RESIGNAL; END;
    START TRANSACTION;
    SELECT role INTO v_role FROM sys_user WHERE id = p_actor AND enabled = TRUE FOR SHARE;
    IF v_role IS NULL OR v_role NOT IN ('ADMIN','OPERATOR') THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '当前账号无维修权限或已停用';
    END IF;
    IF p_work_done IS NULL OR CHAR_LENGTH(TRIM(p_work_done)) = 0 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '请填写实际维修内容';
    END IF;
    IF p_cost IS NULL OR p_cost < 0 OR p_battery IS NULL OR p_battery NOT BETWEEN 0 AND 100 THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '维修费用须非负，实测电量须在0到100之间';
    END IF;
    SELECT drone_id INTO v_drone FROM maintenance_record WHERE id = p_maintenance_id;
    IF v_drone IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '维修记录不存在';
    END IF;
    SELECT status,current_station_id INTO v_drone_status,v_station FROM drone WHERE id = v_drone FOR UPDATE;
    SELECT status INTO v_status FROM maintenance_record WHERE id = p_maintenance_id FOR UPDATE;
    IF v_status <> 'OPEN' THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '维修已完成，请勿重复提交';
    END IF;
    IF v_drone_status <> 'MAINTENANCE' OR v_station IS NULL THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = '无人机须处于维修状态且已确认所在站点';
    END IF;
    UPDATE maintenance_record SET status = 'COMPLETED',work_done = TRIM(p_work_done),cost = p_cost,completed_at = CURRENT_TIMESTAMP
      WHERE id = p_maintenance_id;
    UPDATE drone SET status = 'IDLE',battery_pct = p_battery WHERE id = v_drone;
    INSERT INTO audit_log(actor_id,action,target_table,target_id,detail)
    VALUES(p_actor,'MAINTENANCE_FINISH','maintenance_record',p_maintenance_id,
        CONCAT('实测电量 ',p_battery,'%；费用 ',p_cost,'；',LEFT(TRIM(p_work_done),1800)));
    COMMIT;
END$$

DELIMITER ;

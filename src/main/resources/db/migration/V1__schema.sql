CREATE TABLE sys_user (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    username VARCHAR(64) NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    display_name VARCHAR(100) NOT NULL,
    phone VARCHAR(32),
    role VARCHAR(20) NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uk_user_username UNIQUE (username),
    CONSTRAINT ck_user_role CHECK (role IN ('ADMIN','DISPATCHER','OPERATOR','CUSTOMER')),
    CONSTRAINT ck_user_enabled CHECK (enabled IN (0,1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE station (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    address VARCHAR(255) NOT NULL,
    contact_name VARCHAR(100) NOT NULL,
    phone VARCHAR(32) NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT ck_station_enabled CHECK (enabled IN (0,1))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE drone_model (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    max_payload_kg DECIMAL(10,2) NOT NULL,
    max_range_km DECIMAL(10,2) NOT NULL,
    CONSTRAINT ck_model_payload CHECK (max_payload_kg > 0),
    CONSTRAINT ck_model_range CHECK (max_range_km > 0)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE drone (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    code VARCHAR(64) NOT NULL,
    model_id BIGINT NOT NULL,
    current_station_id BIGINT,
    battery_pct INT NOT NULL DEFAULT 100,
    status VARCHAR(20) NOT NULL DEFAULT 'IDLE',
    CONSTRAINT uk_drone_code UNIQUE (code),
    CONSTRAINT fk_drone_model FOREIGN KEY (model_id) REFERENCES drone_model(id),
    CONSTRAINT fk_drone_station FOREIGN KEY (current_station_id) REFERENCES station(id),
    CONSTRAINT ck_drone_battery CHECK (battery_pct BETWEEN 0 AND 100),
    CONSTRAINT ck_drone_status CHECK (status IN ('IDLE','RESERVED','FLYING','MAINTENANCE','FAULT','DISABLED')),
    CONSTRAINT ck_drone_ground_station CHECK (status NOT IN ('IDLE','RESERVED','MAINTENANCE','FAULT') OR current_station_id IS NOT NULL),
    CONSTRAINT ck_drone_flight_station CHECK (status <> 'FLYING' OR current_station_id IS NULL),
    INDEX ix_drone_station_status (current_station_id,status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE route (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    origin_station_id BIGINT NOT NULL,
    destination_station_id BIGINT NOT NULL,
    distance_km DECIMAL(10,2) NOT NULL,
    estimated_minutes INT NOT NULL,
    base_fee DECIMAL(10,2) NOT NULL,
    per_kg_fee DECIMAL(10,2) NOT NULL,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT fk_route_origin FOREIGN KEY (origin_station_id) REFERENCES station(id),
    CONSTRAINT fk_route_destination FOREIGN KEY (destination_station_id) REFERENCES station(id),
    CONSTRAINT ck_route_stations CHECK (origin_station_id <> destination_station_id),
    CONSTRAINT ck_route_distance CHECK (distance_km > 0),
    CONSTRAINT ck_route_minutes CHECK (estimated_minutes > 0),
    CONSTRAINT ck_route_fees CHECK (base_fee >= 0 AND per_kg_fee >= 0),
    CONSTRAINT ck_route_enabled CHECK (enabled IN (0,1)),
    INDEX ix_route_endpoints (origin_station_id,destination_station_id,enabled)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE delivery_order (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    order_no VARCHAR(40) NOT NULL,
    customer_id BIGINT NOT NULL,
    origin_station_id BIGINT NOT NULL,
    destination_station_id BIGINT NOT NULL,
    recipient_name VARCHAR(100) NOT NULL,
    recipient_phone VARCHAR(32) NOT NULL,
    item_name VARCHAR(200) NOT NULL,
    weight_kg DECIMAL(10,2) NOT NULL,
    base_fee DECIMAL(10,2) NOT NULL,
    per_kg_fee DECIMAL(10,2) NOT NULL,
    quoted_amount DECIMAL(20,2) GENERATED ALWAYS AS (base_fee + weight_kg * per_kg_fee) STORED,
    status VARCHAR(20) NOT NULL DEFAULT 'PENDING',
    remark VARCHAR(1000),
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    signed_at DATETIME,
    updated_by BIGINT NOT NULL,
    CONSTRAINT uk_order_no UNIQUE (order_no),
    CONSTRAINT fk_order_customer FOREIGN KEY (customer_id) REFERENCES sys_user(id),
    CONSTRAINT fk_order_origin FOREIGN KEY (origin_station_id) REFERENCES station(id),
    CONSTRAINT fk_order_destination FOREIGN KEY (destination_station_id) REFERENCES station(id),
    CONSTRAINT fk_order_actor FOREIGN KEY (updated_by) REFERENCES sys_user(id),
    CONSTRAINT ck_order_stations CHECK (origin_station_id <> destination_station_id),
    CONSTRAINT ck_order_weight CHECK (weight_kg > 0),
    CONSTRAINT ck_order_fees CHECK (base_fee >= 0 AND per_kg_fee >= 0),
    CONSTRAINT ck_order_status CHECK (status IN ('PENDING','READY','ASSIGNED','IN_TRANSIT','ARRIVED','SIGNED','CANCELLED','EXCEPTION')),
    CONSTRAINT ck_order_signed CHECK ((status = 'SIGNED' AND signed_at IS NOT NULL) OR (status <> 'SIGNED' AND signed_at IS NULL)),
    INDEX ix_order_customer_created (customer_id,created_at,id),
    INDEX ix_order_dispatch (status,origin_station_id,destination_station_id,id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE flight_task (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    task_no VARCHAR(40) NOT NULL,
    route_id BIGINT NOT NULL,
    drone_id BIGINT NOT NULL,
    dispatcher_id BIGINT NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'ASSIGNED',
    planned_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    departed_at DATETIME,
    arrived_at DATETIME,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_by BIGINT NOT NULL,
    active_drone_id BIGINT GENERATED ALWAYS AS (CASE WHEN status IN ('ASSIGNED','FLYING','EXCEPTION') THEN drone_id ELSE NULL END) STORED,
    CONSTRAINT uk_task_active_drone UNIQUE (active_drone_id),
    CONSTRAINT uk_task_no UNIQUE (task_no),
    CONSTRAINT fk_task_route FOREIGN KEY (route_id) REFERENCES route(id),
    CONSTRAINT fk_task_drone FOREIGN KEY (drone_id) REFERENCES drone(id),
    CONSTRAINT fk_task_dispatcher FOREIGN KEY (dispatcher_id) REFERENCES sys_user(id),
    CONSTRAINT fk_task_actor FOREIGN KEY (updated_by) REFERENCES sys_user(id),
    CONSTRAINT ck_task_status CHECK (status IN ('ASSIGNED','FLYING','COMPLETED','CANCELLED','EXCEPTION')),
    CONSTRAINT ck_task_departure CHECK (status NOT IN ('FLYING','COMPLETED') OR departed_at IS NOT NULL),
    CONSTRAINT ck_task_arrival CHECK (status <> 'COMPLETED' OR arrived_at IS NOT NULL),
    CONSTRAINT ck_task_times CHECK (arrived_at IS NULL OR (departed_at IS NOT NULL AND arrived_at >= departed_at)),
    INDEX ix_task_drone_status (drone_id,status),
    INDEX ix_task_route_status (route_id,status),
    INDEX ix_task_created (created_at,id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE task_order (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    task_id BIGINT NOT NULL,
    order_id BIGINT NOT NULL,
    assigned_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    released_at DATETIME,
    release_reason VARCHAR(255),
    active_order_id BIGINT GENERATED ALWAYS AS (CASE WHEN released_at IS NULL THEN order_id ELSE NULL END) STORED,
    CONSTRAINT fk_allocation_task FOREIGN KEY (task_id) REFERENCES flight_task(id),
    CONSTRAINT fk_allocation_order FOREIGN KEY (order_id) REFERENCES delivery_order(id),
    CONSTRAINT uk_allocation_task_order UNIQUE (task_id,order_id),
    CONSTRAINT uk_allocation_active_order UNIQUE (active_order_id),
    CONSTRAINT ck_allocation_release CHECK ((released_at IS NULL AND release_reason IS NULL) OR (released_at IS NOT NULL AND release_reason IS NOT NULL AND released_at >= assigned_at)),
    INDEX ix_allocation_task_active (task_id,released_at,order_id),
    INDEX ix_allocation_order_history (order_id,assigned_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE order_event (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    order_id BIGINT NOT NULL,
    task_id BIGINT,
    from_status VARCHAR(20),
    to_status VARCHAR(20) NOT NULL,
    actor_id BIGINT NOT NULL,
    note VARCHAR(1000),
    event_time DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_order_event_order FOREIGN KEY (order_id) REFERENCES delivery_order(id),
    CONSTRAINT fk_order_event_task FOREIGN KEY (task_id) REFERENCES flight_task(id),
    CONSTRAINT fk_order_event_actor FOREIGN KEY (actor_id) REFERENCES sys_user(id),
    INDEX ix_order_event_timeline (order_id,event_time,id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE task_event (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    task_id BIGINT NOT NULL,
    from_status VARCHAR(20),
    to_status VARCHAR(20) NOT NULL,
    actor_id BIGINT NOT NULL,
    note VARCHAR(1000),
    event_time DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_task_event_task FOREIGN KEY (task_id) REFERENCES flight_task(id),
    CONSTRAINT fk_task_event_actor FOREIGN KEY (actor_id) REFERENCES sys_user(id),
    INDEX ix_task_event_timeline (task_id,event_time,id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE exception_record (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    task_id BIGINT NOT NULL,
    order_id BIGINT,
    type VARCHAR(20) NOT NULL,
    description VARCHAR(2000) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'OPEN',
    reported_by BIGINT NOT NULL,
    resolved_by BIGINT,
    resolution VARCHAR(2000),
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    resolved_at DATETIME,
    CONSTRAINT fk_exception_task FOREIGN KEY (task_id) REFERENCES flight_task(id),
    CONSTRAINT fk_exception_order FOREIGN KEY (order_id) REFERENCES delivery_order(id),
    CONSTRAINT fk_exception_reporter FOREIGN KEY (reported_by) REFERENCES sys_user(id),
    CONSTRAINT fk_exception_resolver FOREIGN KEY (resolved_by) REFERENCES sys_user(id),
    CONSTRAINT ck_exception_type CHECK (type IN ('DELAY','FAULT','DAMAGE')),
    CONSTRAINT ck_exception_status CHECK (status IN ('OPEN','RESOLVED')),
    CONSTRAINT ck_exception_resolution CHECK ((status = 'OPEN' AND resolved_by IS NULL AND resolved_at IS NULL AND resolution IS NULL) OR (status = 'RESOLVED' AND resolved_by IS NOT NULL AND resolved_at IS NOT NULL AND resolution IS NOT NULL)),
    INDEX ix_exception_task_status (task_id,status,id),
    INDEX ix_exception_status_created (status,created_at,id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE maintenance_record (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    drone_id BIGINT NOT NULL,
    operator_id BIGINT NOT NULL,
    description VARCHAR(2000) NOT NULL,
    work_done VARCHAR(2000),
    cost DECIMAL(12,2) NOT NULL DEFAULT 0,
    status VARCHAR(20) NOT NULL DEFAULT 'OPEN',
    started_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    completed_at DATETIME,
    CONSTRAINT fk_maintenance_drone FOREIGN KEY (drone_id) REFERENCES drone(id),
    CONSTRAINT fk_maintenance_operator FOREIGN KEY (operator_id) REFERENCES sys_user(id),
    CONSTRAINT ck_maintenance_cost CHECK (cost >= 0),
    CONSTRAINT ck_maintenance_status CHECK (status IN ('OPEN','COMPLETED')),
    CONSTRAINT ck_maintenance_completion CHECK ((status = 'OPEN' AND completed_at IS NULL) OR (status = 'COMPLETED' AND completed_at IS NOT NULL AND work_done IS NOT NULL AND completed_at >= started_at)),
    INDEX ix_maintenance_drone_status (drone_id,status),
    INDEX ix_maintenance_started (started_at,id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE TABLE audit_log (
    id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY,
    actor_id BIGINT NOT NULL,
    action VARCHAR(64) NOT NULL,
    target_table VARCHAR(64) NOT NULL,
    target_id BIGINT NOT NULL,
    detail VARCHAR(2000),
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT fk_audit_actor FOREIGN KEY (actor_id) REFERENCES sys_user(id),
    INDEX ix_audit_created (created_at,id),
    INDEX ix_audit_target (target_table,target_id,id),
    INDEX ix_audit_actor (actor_id,created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_0900_ai_ci;

CREATE VIEW v_order_summary AS
SELECT o.*, u.display_name AS customer_name, s1.name AS origin_name, s2.name AS destination_name
FROM delivery_order o
JOIN sys_user u ON u.id = o.customer_id
JOIN station s1 ON s1.id = o.origin_station_id
JOIN station s2 ON s2.id = o.destination_station_id;

CREATE VIEW v_drone_available AS
SELECT d.*, m.name AS model_name, m.max_payload_kg, m.max_range_km, s.name AS station_name
FROM drone d
JOIN drone_model m ON m.id = d.model_id
JOIN station s ON s.id = d.current_station_id
WHERE d.status = 'IDLE' AND d.battery_pct >= 30 AND s.enabled = TRUE;

CREATE VIEW v_route_stats AS
SELECT r.id, r.name, COUNT(t.id) AS task_count,
       SUM(CASE WHEN t.status = 'COMPLETED' THEN 1 ELSE 0 END) AS completed_count,
       AVG(CASE WHEN t.status = 'COMPLETED' THEN TIMESTAMPDIFF(SECOND,t.departed_at,t.arrived_at) / 60.0 END) AS avg_minutes
FROM route r LEFT JOIN flight_task t ON t.route_id = r.id
GROUP BY r.id,r.name;

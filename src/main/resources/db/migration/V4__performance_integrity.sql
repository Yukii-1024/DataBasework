-- Report date-range indexes and uniqueness guarantees for open work items.
CREATE INDEX ix_order_created_status ON delivery_order(created_at,status);
CREATE INDEX ix_task_created_status ON flight_task(created_at,status);

-- At most one unresolved exception per task and one open maintenance record per drone.
-- Generated columns keep the invariant in MySQL without partial indexes.
ALTER TABLE exception_record
    ADD COLUMN open_task_id BIGINT GENERATED ALWAYS AS (CASE WHEN status = 'OPEN' THEN task_id ELSE NULL END) STORED,
    ADD CONSTRAINT uk_exception_open_task UNIQUE (open_task_id);

ALTER TABLE maintenance_record
    ADD COLUMN open_drone_id BIGINT GENERATED ALWAYS AS (CASE WHEN status = 'OPEN' THEN drone_id ELSE NULL END) STORED,
    ADD CONSTRAINT uk_maintenance_open_drone UNIQUE (open_drone_id);

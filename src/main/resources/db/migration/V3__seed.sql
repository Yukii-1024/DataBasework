-- Demonstration reference data only. Accounts and BCrypt hashes are created by Java startup.
-- No orders, flights, telemetry, or operational outcomes are fabricated here.
INSERT INTO station(id,name,address,contact_name,phone,enabled) VALUES
(1,'中心物流站','示范园区物流大道1号','中心站值班员','010-55500101',TRUE),
(2,'东区配送站','示范园区东环路18号','东区站值班员','010-55500102',TRUE),
(3,'南区配送站','示范园区南湖路26号','南区站值班员','010-55500103',TRUE),
(4,'西区服务站','示范园区西林路8号','西区站值班员','010-55500104',TRUE);

INSERT INTO drone_model(id,name,max_payload_kg,max_range_km) VALUES
(1,'轻载型 L5',5.00,25.00),
(2,'标准型 S12',12.00,45.00),
(3,'重载型 H25',25.00,65.00);

INSERT INTO drone(id,code,model_id,current_station_id,battery_pct,status) VALUES
(1,'UAV-001',1,1,100,'IDLE'),
(2,'UAV-002',2,1,90,'IDLE'),
(3,'UAV-003',3,1,85,'IDLE'),
(4,'UAV-004',1,2,95,'IDLE'),
(5,'UAV-005',2,3,80,'IDLE'),
(6,'UAV-006',1,4,22,'IDLE'),
(7,'UAV-007',2,1,60,'FAULT'),
(8,'UAV-008',3,4,100,'DISABLED');

INSERT INTO route(id,name,origin_station_id,destination_station_id,distance_km,estimated_minutes,base_fee,per_kg_fee,enabled) VALUES
(1,'中心 → 东区',1,2,8.50,16,12.00,2.50,TRUE),
(2,'东区 → 中心',2,1,8.50,16,12.00,2.50,TRUE),
(3,'中心 → 南区',1,3,14.20,24,18.00,3.00,TRUE),
(4,'南区 → 中心',3,1,14.20,24,18.00,3.00,TRUE),
(5,'中心 → 西区',1,4,32.00,45,28.00,4.00,TRUE),
(6,'西区 → 中心',4,1,32.00,45,28.00,4.00,TRUE),
(7,'东区 → 南区',2,3,18.60,30,22.00,3.50,TRUE),
(8,'南区 → 东区',3,2,18.60,30,22.00,3.50,TRUE);

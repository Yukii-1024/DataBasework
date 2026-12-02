USE drone_logistics;

-- 多表连接：订单与收发站点、客户。
SELECT order_no,customer_name,origin_name,destination_name,weight_kg,quoted_amount,status
FROM v_order_summary ORDER BY created_at DESC;

-- 分组聚合：按日期统计订单及已签收报价，未接入支付。
SELECT DATE(created_at) AS order_date,COUNT(*) AS order_count,
       SUM(status='SIGNED') AS signed_count,
       SUM(CASE WHEN status='SIGNED' THEN quoted_amount ELSE 0 END) AS signed_quoted_amount
FROM delivery_order GROUP BY DATE(created_at) ORDER BY order_date;

-- 子查询：载重大于全部机型平均载重的机型。
SELECT name,max_payload_kg FROM drone_model
WHERE max_payload_kg > (SELECT AVG(max_payload_kg) FROM drone_model);

-- NOT EXISTS：从未下单的客户。
SELECT u.id,u.display_name FROM sys_user u WHERE u.role='CUSTOMER'
AND NOT EXISTS(SELECT 1 FROM delivery_order o WHERE o.customer_id=u.id);

-- 窗口函数：按当前站点对设备完成任务数排名。
SELECT d.code,d.current_station_id,COUNT(t.id) AS completed_count,
DENSE_RANK() OVER(PARTITION BY d.current_station_id ORDER BY COUNT(t.id) DESC) AS station_rank
FROM drone d LEFT JOIN flight_task t ON t.drone_id=d.id AND t.status='COMPLETED'
GROUP BY d.id,d.code,d.current_station_id;

-- 视图：可用设备和航线运营。
SELECT * FROM v_drone_available;
SELECT * FROM v_route_stats;

-- 索引执行计划；具体是否采用索引取决于数据量和统计信息。
EXPLAIN SELECT id,order_no,status FROM delivery_order
WHERE customer_id=4 AND created_at >= '2026-01-01' AND created_at < '2027-01-01'
ORDER BY created_at DESC LIMIT 20;

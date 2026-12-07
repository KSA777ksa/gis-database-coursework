|QUERY PLAN|
|----------|
|Sort  (cost=10019.86..10019.91 rows=21 width=162) (actual time=69.883..69.899 rows=21 loops=1)|
|  Sort Key: (GROUPING(f.field_name)), f.field_name, (GROUPING(wp.cdng_no)), wp.cdng_no|
|  Sort Method: quicksort  Memory: 28kB|
|  Buffers: shared hit=3599|
|  CTE ord|
|    ->  Hash Join  (cost=36.25..532.17 rows=3045 width=16) (actual time=0.171..2.059 rows=3050 loops=1)|
|          Hash Cond: (o_3.well_id = w.well_id)|
|          Buffers: shared hit=308|
|          ->  Seq Scan on work_order o_3  (cost=0.00..487.89 rows=3045 width=16) (actual time=0.008..1.463 rows=3050 loops=1)|
|                Filter: ((plan_start_date >= '2025-01-01'::date) AND (plan_start_date < '2027-01-01'::date) AND ((order_status)::text <> 'Отменён'::text))|
|                Rows Removed by Filter: 8144|
|                Buffers: shared hit=292|
|          ->  Hash  (cost=25.00..25.00 rows=900 width=8) (actual time=0.158..0.159 rows=900 loops=1)|
|                Buckets: 1024  Batches: 1  Memory Usage: 44kB|
|                Buffers: shared hit=16|
|                ->  Seq Scan on well w  (cost=0.00..25.00 rows=900 width=8) (actual time=0.003..0.076 rows=900 loops=1)|
|                      Buffers: shared hit=16|
|  ->  GroupAggregate  (cost=9280.84..9487.23 rows=21 width=162) (actual time=67.620..69.872 rows=21 loops=1)|
|        Group Key: f.field_name, wp.cdng_no|
|        Group Key: f.field_name|
|        Group Key: ()|
|        Buffers: shared hit=3599|
|        ->  Incremental Sort  (cost=9280.84..9463.43 rows=914 width=50) (actual time=67.567..69.274 rows=3050 loops=1)|
|              Sort Key: f.field_name, wp.cdng_no|
|              Presorted Key: f.field_name|
|              Full-sort Groups: 5  Sort Method: quicksort  Average Memory: 31kB  Peak Memory: 31kB|
|              Pre-sorted Groups: 5  Sort Method: quicksort  Average Memory: 80kB  Peak Memory: 80kB|
|              Buffers: shared hit=3599|
|              ->  Nested Loop  (cost=9238.36..9395.24 rows=914 width=50) (actual time=64.741..68.574 rows=3050 loops=1)|
|                    Join Filter: (wp.field_id = f.field_id)|
|                    Rows Removed by Join Filter: 12200|
|                    Buffers: shared hit=3599|
|                    ->  Index Scan using field_field_name_key on field f  (cost=0.13..12.21 rows=5 width=28) (actual time=0.004..0.010 rows=5 loops=1)|
|                          Buffers: shared hit=2|
|                    ->  Materialize  (cost=9238.23..9316.77 rows=914 width=30) (actual time=12.940..13.510 rows=3050 loops=5)|
|                          Buffers: shared hit=3597|
|                          ->  Hash Left Join  (cost=9238.23..9312.20 rows=914 width=30) (actual time=64.697..66.499 rows=3050 loops=1)|
|                                Hash Cond: (o.order_id = cl.order_id)|
|                                Buffers: shared hit=3597|
|                                ->  Hash Left Join  (cost=7805.11..7876.63 rows=914 width=34) (actual time=55.086..56.389 rows=3050 loops=1)|
|                                      Hash Cond: (o.order_id = cov.order_id)|
|                                      Buffers: shared hit=2862|
|                                      ->  Hash Join  (cost=2.35..71.41 rows=914 width=18) (actual time=0.190..0.823 rows=3050 loops=1)|
|                                            Hash Cond: (o.pad_id = wp.pad_id)|
|                                            Buffers: shared hit=18|
|                                            ->  CTE Scan on ord o  (cost=0.00..60.90 rows=3045 width=16) (actual time=0.172..0.336 rows=3050 loops=1)|
|                                                  Buffers: shared hit=17|
|                                            ->  Hash  (cost=1.60..1.60 rows=60 width=10) (actual time=0.013..0.014 rows=60 loops=1)|
|                                                  Buckets: 1024  Batches: 1  Memory Usage: 11kB|
|                                                  Buffers: shared hit=1|
|                                                  ->  Seq Scan on well_pad wp  (cost=0.00..1.60 rows=60 width=10) (actual time=0.004..0.008 rows=60 loops=1)|
|                                                        Buffers: shared hit=1|
|                                      ->  Hash  (cost=7800.26..7800.26 rows=200 width=24) (actual time=54.890..54.898 rows=3050 loops=1)|
|                                            Buckets: 4096 (originally 1024)  Batches: 1 (originally 1)  Memory Usage: 199kB|
|                                            Buffers: shared hit=2844|
|                                            ->  Subquery Scan on cov  (cost=7796.26..7800.26 rows=200 width=24) (actual time=53.911..54.503 rows=3050 loops=1)|
|                                                  Buffers: shared hit=2844|
|                                                  ->  HashAggregate  (cost=7796.26..7798.26 rows=200 width=24) (actual time=53.910..54.301 rows=3050 loops=1)|
|                                                        Group Key: o_1.order_id|
|                                                        Batches: 1  Memory Usage: 641kB|
|                                                        Buffers: shared hit=2844|
|                                                        ->  Hash Left Join  (cost=7490.08..7730.46 rows=8774 width=12) (actual time=48.679..52.389 rows=8797 loops=1)|
|                                                              Hash Cond: ((o_1.order_id = a.order_id) AND (pm.method_id = a.method_id))|
|                                                              Buffers: shared hit=2844|
|                                                              ->  Hash Join  (cost=1117.64..1311.96 rows=8774 width=12) (actual time=6.079..7.898 rows=8797 loops=1)|
|                                                                    Hash Cond: (o_1.order_id = pm.order_id)|
|                                                                    Buffers: shared hit=295|
|                                                                    ->  CTE Scan on ord o_1  (cost=0.00..60.90 rows=3045 width=8) (actual time=0.000..0.192 rows=3050 loops=1)|
|                                                                    ->  Hash  (cost=714.93..714.93 rows=32217 width=12) (actual time=6.049..6.050 rows=32279 loops=1)|
|                                                                          Buckets: 32768  Batches: 1  Memory Usage: 1643kB|
|                                                                          Buffers: shared hit=295|
|                                                                          ->  Seq Scan on planned_method pm  (cost=0.00..714.93 rows=32217 width=12) (actual time=0.003..3.194 rows=32279 loops=1)|
|                                                                                Filter: is_mandatory|
|                                                                                Rows Removed by Filter: 9714|
|                                                                                Buffers: shared hit=295|
|                                                              ->  Hash  (cost=5924.03..5924.03 rows=29894 width=12) (actual time=42.521..42.525 rows=15426 loops=1)|
|                                                                    Buckets: 32768  Batches: 1  Memory Usage: 980kB|
|                                                                    Buffers: shared hit=2549|
|                                                                    ->  Subquery Scan on a  (cost=5326.15..5924.03 rows=29894 width=12) (actual time=37.127..40.364 rows=15426 loops=1)|
|                                                                          Buffers: shared hit=2549|
|                                                                          ->  HashAggregate  (cost=5326.15..5625.09 rows=29894 width=12) (actual time=37.126..39.279 rows=15426 loops=1)|
|                                                                                Group Key: r.order_id, rc.method_id|
|                                                                                Batches: 1  Memory Usage: 2321kB|
|                                                                                Buffers: shared hit=2549|
|                                                                                ->  Hash Join  (cost=1289.14..5176.68 rows=29894 width=12) (actual time=23.550..31.693 rows=31584 loops=1)|
|                                                                                      Hash Cond: (rc.run_id = r.run_id)|
|                                                                                      Buffers: shared hit=2549|
|                                                                                      ->  Seq Scan on run_curve rc  (cost=0.00..3160.57 rows=114141 width=12) (actual time=0.009..12.242 rows=114234 loops=1)|
|                                                                                            Filter: ((curve_quality)::text = 'Годен'::text)|
|                                                                                            Rows Removed by Filter: 16772|
|                                                                                            Buffers: shared hit=1523|
|                                                                                      ->  Hash  (cost=1214.63..1214.63 rows=5961 width=16) (actual time=9.690..9.692 rows=5905 loops=1)|
|                                                                                            Buckets: 8192  Batches: 1  Memory Usage: 341kB|
|                                                                                            Buffers: shared hit=1026|
|                                                                                            ->  Hash Join  (cost=73.01..1214.63 rows=5961 width=16) (actual time=7.240..9.099 rows=5905 loops=1)|
|                                                                                                  Hash Cond: (r.order_id = ord.order_id)|
|                                                                                                  Buffers: shared hit=1026|
|                                                                                                  ->  Seq Scan on logging_run r  (cost=0.00..1019.51 rows=21253 width=16) (actual time=0.005..3.773 rows=21253 loops=1)|
|                                                                                                        Filter: ((run_status)::text = ANY ('{Принят,"Принят частично"}'::text[]))|
|                                                                                                        Rows Removed by Filter: 1508|
|                                                                                                        Buffers: shared hit=735|
|                                                                                                  ->  Hash  (cost=70.51..70.51 rows=200 width=8) (actual time=3.446..3.447 rows=3050 loops=1)|
|                                                                                                        Buckets: 4096 (originally 1024)  Batches: 1 (originally 1)  Memory Usage: 152kB|
|                                                                                                        Buffers: shared hit=291|
|                                                                                                        ->  HashAggregate  (cost=68.51..70.51 rows=200 width=8) (actual time=2.913..3.180 rows=3050 loops=1)|
|                                                                                                              Group Key: ord.order_id|
|                                                                                                              Batches: 1  Memory Usage: 385kB|
|                                                                                                              Buffers: shared hit=291|
|                                                                                                              ->  CTE Scan on ord  (cost=0.00..60.90 rows=3045 width=8) (actual time=0.001..2.432 rows=3050 loops=1)|
|                                                                                                                    Buffers: shared hit=291|
|                                ->  Hash  (cost=1430.62..1430.62 rows=200 width=12) (actual time=9.602..9.604 rows=3050 loops=1)|
|                                      Buckets: 4096 (originally 1024)  Batches: 1 (originally 1)  Memory Usage: 175kB|
|                                      Buffers: shared hit=735|
|                                      ->  Subquery Scan on cl  (cost=1426.62..1430.62 rows=200 width=12) (actual time=8.781..9.237 rows=3050 loops=1)|
|                                            Buffers: shared hit=735|
|                                            ->  HashAggregate  (cost=1426.62..1428.62 rows=200 width=12) (actual time=8.781..9.038 rows=3050 loops=1)|
|                                                  Group Key: o_2.order_id|
|                                                  Batches: 1  Memory Usage: 385kB|
|                                                  Buffers: shared hit=735|
|                                                  ->  Hash Left Join  (cost=1247.12..1394.70 rows=6384 width=12) (actual time=6.611..7.728 rows=6326 loops=1)|
|                                                        Hash Cond: (o_2.order_id = r_1.order_id)|
|                                                        Buffers: shared hit=735|
|                                                        ->  CTE Scan on ord o_2  (cost=0.00..60.90 rows=3045 width=8) (actual time=0.000..0.165 rows=3050 loops=1)|
|                                                        ->  Hash  (cost=962.61..962.61 rows=22761 width=12) (actual time=6.497..6.498 rows=22761 loops=1)|
|                                                              Buckets: 32768  Batches: 1  Memory Usage: 1312kB|
|                                                              Buffers: shared hit=735|
|                                                              ->  Seq Scan on logging_run r_1  (cost=0.00..962.61 rows=22761 width=12) (actual time=0.011..3.679 rows=22761 loops=1)|
|                                                                    Buffers: shared hit=735|
|Planning:|
|  Buffers: shared hit=33|
|Planning Time: 0.780 ms|
|Execution Time: 70.179 ms|

|QUERY PLAN|
|----------|
|Limit  (cost=449693.03..472749.39 rows=30 width=190) (actual time=123.907..128.427 rows=30 loops=1)|
|  Buffers: shared hit=113245|
|  ->  Result  (cost=449693.03..621847.21 rows=224 width=190) (actual time=84.672..89.187 rows=30 loops=1)|
|        Buffers: shared hit=113245|
|        ->  Sort  (cost=449693.03..449693.59 rows=224 width=100) (actual time=84.486..84.496 rows=30 loops=1)|
|              Sort Key: (round((((CURRENT_DATE - (SubPlan 2)))::numeric / 30.44), 1)) DESC, f.field_name, w.well_no|
|              Sort Method: quicksort  Memory: 31kB|
|              Buffers: shared hit=107277|
|              ->  WindowAgg  (cost=0.00..449686.41 rows=224 width=100) (actual time=82.550..84.442 rows=45 loops=1)|
|                    Buffers: shared hit=107277|
|                    ->  Nested Loop  (cost=0.00..415250.53 rows=224 width=60) (actual time=82.193..82.456 rows=45 loops=1)|
|                          Join Filter: (wp.pad_id = w.pad_id)|
|                          Rows Removed by Join Filter: 2655|
|                          Buffers: shared hit=105021|
|                          ->  Nested Loop  (cost=0.00..6.56 rows=60 width=32) (actual time=0.031..0.075 rows=60 loops=1)|
|                                Join Filter: (wp.field_id = f.field_id)|
|                                Rows Removed by Join Filter: 120|
|                                Buffers: shared hit=2|
|                                ->  Seq Scan on well_pad wp  (cost=0.00..1.60 rows=60 width=12) (actual time=0.013..0.017 rows=60 loops=1)|
|                                      Buffers: shared hit=1|
|                                ->  Materialize  (cost=0.00..1.07 rows=5 width=28) (actual time=0.000..0.000 rows=3 loops=60)|
|                                      Buffers: shared hit=1|
|                                      ->  Seq Scan on field f  (cost=0.00..1.05 rows=5 width=28) (actual time=0.011..0.012 rows=5 loops=1)|
|                                            Buffers: shared hit=1|
|                          ->  Materialize  (cost=0.00..415042.93 rows=224 width=36) (actual time=0.024..1.370 rows=45 loops=60)|
|                                Buffers: shared hit=105019|
|                                ->  Seq Scan on well w  (cost=0.00..415041.81 rows=224 width=36) (actual time=1.452..82.096 rows=45 loops=1)|
|                                      Filter: (((well_purpose)::text = ANY ('{Добывающая,Нагнетательная}'::text[])) AND ((well_status)::text = 'В работе'::text) AND (((SubPlan 6) IS NULL) OR (((SubPlan 7))::text = 'Брак'::text) OR ((SubPlan 8) < ((CURRENT_DATE - '2 years'::interval))::date)))|
|                                      Rows Removed by Filter: 855|
|                                      Buffers: shared hit=105019|
|                                      SubPlan 6|
|                                        ->  Aggregate  (cost=153.69..153.71 rows=1 width=4) (actual time=0.044..0.044 rows=1 loops=701)|
|                                              Buffers: shared hit=35753|
|                                              ->  Nested Loop  (cost=4.59..153.64 rows=23 width=8) (actual time=0.004..0.042 rows=27 loops=701)|
|                                                    Buffers: shared hit=35753|
|                                                    ->  Index Scan using ix_work_order_well on work_order o_3  (cost=0.29..9.16 rows=12 width=8) (actual time=0.001..0.003 rows=14 loops=701)|
|                                                          Index Cond: (well_id = w.well_id)|
|                                                          Buffers: shared hit=2397|
|                                                    ->  Bitmap Heap Scan on logging_run r_3  (cost=4.30..12.02 rows=2 width=16) (actual time=0.002..0.002 rows=2 loops=9972)|
|                                                          Recheck Cond: (order_id = o_3.order_id)|
|                                                          Filter: ((run_status)::text = ANY ('{Принят,"Принят частично"}'::text[]))|
|                                                          Rows Removed by Filter: 0|
|                                                          Heap Blocks: exact=13410|
|                                                          Buffers: shared hit=33356|
|                                                          ->  Bitmap Index Scan on uq_run_no  (cost=0.00..4.30 rows=2 width=0) (actual time=0.001..0.001 rows=2 loops=9972)|
|                                                                Index Cond: (order_id = o_3.order_id)|
|                                                                Buffers: shared hit=19946|
|                                      SubPlan 7|
|                                        ->  Limit  (cost=153.70..153.70 rows=1 width=21) (actual time=0.038..0.038 rows=1 loops=701)|
|                                              Buffers: shared hit=35753|
|                                              ->  Sort  (cost=153.70..153.76 rows=24 width=21) (actual time=0.037..0.037 rows=1 loops=701)|
|                                                    Sort Key: r2_2.started_at DESC|
|                                                    Sort Method: top-N heapsort  Memory: 25kB|
|                                                    Buffers: shared hit=35753|
|                                                    ->  Nested Loop  (cost=4.59..153.58 rows=24 width=21) (actual time=0.003..0.033 rows=29 loops=701)|
|                                                          Buffers: shared hit=35753|
|                                                          ->  Index Scan using ix_work_order_well on work_order o2_2  (cost=0.29..9.16 rows=12 width=8) (actual time=0.001..0.002 rows=14 loops=701)|
|                                                                Index Cond: (well_id = w.well_id)|
|                                                                Buffers: shared hit=2397|
|                                                          ->  Bitmap Heap Scan on logging_run r2_2  (cost=4.30..12.02 rows=2 width=29) (actual time=0.001..0.001 rows=2 loops=9972)|
|                                                                Recheck Cond: (order_id = o2_2.order_id)|
|                                                                Heap Blocks: exact=13410|
|                                                                Buffers: shared hit=33356|
|                                                                ->  Bitmap Index Scan on uq_run_no  (cost=0.00..4.30 rows=2 width=0) (actual time=0.001..0.001 rows=2 loops=9972)|
|                                                                      Index Cond: (order_id = o2_2.order_id)|
|                                                                      Buffers: shared hit=19946|
|                                      SubPlan 8|
|                                        ->  Aggregate  (cost=153.69..153.71 rows=1 width=4) (actual time=0.036..0.036 rows=1 loops=656)|
|                                              Buffers: shared hit=33497|
|                                              ->  Nested Loop  (cost=4.59..153.64 rows=23 width=8) (actual time=0.003..0.034 rows=27 loops=656)|
|                                                    Buffers: shared hit=33497|
|                                                    ->  Index Scan using ix_work_order_well on work_order o_4  (cost=0.29..9.16 rows=12 width=8) (actual time=0.001..0.002 rows=14 loops=656)|
|                                                          Index Cond: (well_id = w.well_id)|
|                                                          Buffers: shared hit=2239|
|                                                    ->  Bitmap Heap Scan on logging_run r_4  (cost=4.30..12.02 rows=2 width=16) (actual time=0.001..0.002 rows=2 loops=9338)|
|                                                          Recheck Cond: (order_id = o_4.order_id)|
|                                                          Filter: ((run_status)::text = ANY ('{Принят,"Принят частично"}'::text[]))|
|                                                          Rows Removed by Filter: 0|
|                                                          Heap Blocks: exact=12581|
|                                                          Buffers: shared hit=31258|
|                                                          ->  Bitmap Index Scan on uq_run_no  (cost=0.00..4.30 rows=2 width=0) (actual time=0.001..0.001 rows=2 loops=9338)|
|                                                                Index Cond: (order_id = o_4.order_id)|
|                                                                Buffers: shared hit=18677|
|                    SubPlan 2|
|                      ->  Aggregate  (cost=153.69..153.71 rows=1 width=4) (actual time=0.043..0.043 rows=1 loops=45)|
|                            Buffers: shared hit=2256|
|                            ->  Nested Loop  (cost=4.59..153.64 rows=23 width=8) (actual time=0.005..0.041 rows=25 loops=45)|
|                                  Buffers: shared hit=2256|
|                                  ->  Index Scan using ix_work_order_well on work_order o_1  (cost=0.29..9.16 rows=12 width=8) (actual time=0.002..0.004 rows=14 loops=45)|
|                                        Index Cond: (well_id = w.well_id)|
|                                        Buffers: shared hit=158|
|                                  ->  Bitmap Heap Scan on logging_run r_1  (cost=4.30..12.02 rows=2 width=16) (actual time=0.002..0.002 rows=2 loops=634)|
|                                        Recheck Cond: (order_id = o_1.order_id)|
|                                        Filter: ((run_status)::text = ANY ('{Принят,"Принят частично"}'::text[]))|
|                                        Rows Removed by Filter: 0|
|                                        Heap Blocks: exact=829|
|                                        Buffers: shared hit=2098|
|                                        ->  Bitmap Index Scan on uq_run_no  (cost=0.00..4.30 rows=2 width=0) (actual time=0.001..0.001 rows=2 loops=634)|
|                                              Index Cond: (order_id = o_1.order_id)|
|                                              Buffers: shared hit=1269|
|        SubPlan 1|
|          ->  Aggregate  (cost=153.69..153.71 rows=1 width=4) (actual time=0.040..0.040 rows=1 loops=30)|
|                Buffers: shared hit=1492|
|                ->  Nested Loop  (cost=4.59..153.64 rows=23 width=8) (actual time=0.005..0.038 rows=25 loops=30)|
|                      Buffers: shared hit=1492|
|                      ->  Index Scan using ix_work_order_well on work_order o  (cost=0.29..9.16 rows=12 width=8) (actual time=0.001..0.003 rows=14 loops=30)|
|                            Index Cond: (well_id = w.well_id)|
|                            Buffers: shared hit=107|
|                      ->  Bitmap Heap Scan on logging_run r  (cost=4.30..12.02 rows=2 width=16) (actual time=0.001..0.002 rows=2 loops=417)|
|                            Recheck Cond: (order_id = o.order_id)|
|                            Filter: ((run_status)::text = ANY ('{Принят,"Принят частично"}'::text[]))|
|                            Rows Removed by Filter: 0|
|                            Heap Blocks: exact=550|
|                            Buffers: shared hit=1385|
|                            ->  Bitmap Index Scan on uq_run_no  (cost=0.00..4.30 rows=2 width=0) (actual time=0.001..0.001 rows=2 loops=417)|
|                                  Index Cond: (order_id = o.order_id)|
|                                  Buffers: shared hit=835|
|        SubPlan 3|
|          ->  Limit  (cost=153.70..153.70 rows=1 width=21) (actual time=0.038..0.038 rows=1 loops=30)|
|                Buffers: shared hit=1492|
|                ->  Sort  (cost=153.70..153.76 rows=24 width=21) (actual time=0.038..0.038 rows=1 loops=30)|
|                      Sort Key: r2.started_at DESC|
|                      Sort Method: top-N heapsort  Memory: 25kB|
|                      Buffers: shared hit=1492|
|                      ->  Nested Loop  (cost=4.59..153.58 rows=24 width=21) (actual time=0.003..0.034 rows=28 loops=30)|
|                            Buffers: shared hit=1492|
|                            ->  Index Scan using ix_work_order_well on work_order o2  (cost=0.29..9.16 rows=12 width=8) (actual time=0.001..0.002 rows=14 loops=30)|
|                                  Index Cond: (well_id = w.well_id)|
|                                  Buffers: shared hit=107|
|                            ->  Bitmap Heap Scan on logging_run r2  (cost=4.30..12.02 rows=2 width=29) (actual time=0.001..0.001 rows=2 loops=417)|
|                                  Recheck Cond: (order_id = o2.order_id)|
|                                  Heap Blocks: exact=550|
|                                  Buffers: shared hit=1385|
|                                  ->  Bitmap Index Scan on uq_run_no  (cost=0.00..4.30 rows=2 width=0) (actual time=0.001..0.001 rows=2 loops=417)|
|                                        Index Cond: (order_id = o2.order_id)|
|                                        Buffers: shared hit=835|
|        SubPlan 4|
|          ->  Aggregate  (cost=153.69..153.71 rows=1 width=4) (actual time=0.038..0.038 rows=1 loops=30)|
|                Buffers: shared hit=1492|
|                ->  Nested Loop  (cost=4.59..153.64 rows=23 width=8) (actual time=0.003..0.035 rows=25 loops=30)|
|                      Buffers: shared hit=1492|
|                      ->  Index Scan using ix_work_order_well on work_order o_2  (cost=0.29..9.16 rows=12 width=8) (actual time=0.001..0.002 rows=14 loops=30)|
|                            Index Cond: (well_id = w.well_id)|
|                            Buffers: shared hit=107|
|                      ->  Bitmap Heap Scan on logging_run r_2  (cost=4.30..12.02 rows=2 width=16) (actual time=0.001..0.002 rows=2 loops=417)|
|                            Recheck Cond: (order_id = o_2.order_id)|
|                            Filter: ((run_status)::text = ANY ('{Принят,"Принят частично"}'::text[]))|
|                            Rows Removed by Filter: 0|
|                            Heap Blocks: exact=550|
|                            Buffers: shared hit=1385|
|                            ->  Bitmap Index Scan on uq_run_no  (cost=0.00..4.30 rows=2 width=0) (actual time=0.001..0.001 rows=2 loops=417)|
|                                  Index Cond: (order_id = o_2.order_id)|
|                                  Buffers: shared hit=835|
|        SubPlan 5|
|          ->  Limit  (cost=153.70..153.70 rows=1 width=21) (actual time=0.038..0.038 rows=1 loops=30)|
|                Buffers: shared hit=1492|
|                ->  Sort  (cost=153.70..153.76 rows=24 width=21) (actual time=0.037..0.037 rows=1 loops=30)|
|                      Sort Key: r2_1.started_at DESC|
|                      Sort Method: top-N heapsort  Memory: 25kB|
|                      Buffers: shared hit=1492|
|                      ->  Nested Loop  (cost=4.59..153.58 rows=24 width=21) (actual time=0.003..0.033 rows=28 loops=30)|
|                            Buffers: shared hit=1492|
|                            ->  Index Scan using ix_work_order_well on work_order o2_1  (cost=0.29..9.16 rows=12 width=8) (actual time=0.001..0.002 rows=14 loops=30)|
|                                  Index Cond: (well_id = w.well_id)|
|                                  Buffers: shared hit=107|
|                            ->  Bitmap Heap Scan on logging_run r2_1  (cost=4.30..12.02 rows=2 width=29) (actual time=0.001..0.001 rows=2 loops=417)|
|                                  Recheck Cond: (order_id = o2_1.order_id)|
|                                  Heap Blocks: exact=550|
|                                  Buffers: shared hit=1385|
|                                  ->  Bitmap Index Scan on uq_run_no  (cost=0.00..4.30 rows=2 width=0) (actual time=0.001..0.001 rows=2 loops=417)|
|                                        Index Cond: (order_id = o2_1.order_id)|
|                                        Buffers: shared hit=835|
|Planning:|
|  Buffers: shared hit=124|
|Planning Time: 1.185 ms|
|JIT:|
|  Functions: 124|
|  Options: Inlining false, Optimization false, Expressions true, Deforming true|
|  Timing: Generation 2.759 ms, Inlining 0.000 ms, Optimization 1.498 ms, Emission 37.852 ms, Total 42.109 ms|
|Execution Time: 131.423 ms|

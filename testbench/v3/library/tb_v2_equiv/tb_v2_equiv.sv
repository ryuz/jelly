// ---------------------------------------------------------------------------
//  v2 -> v3 移植ライブラリの等価性テスト (differential test)
//
//   同じ乱数系列の入力を jelly2_xxx と jelly3_xxx に与え,
//   出力トランザクション列を比較する.
//   TEST パラメータで対象を選ぶ.
//     0 : address_generator
//     1 : address_generator_nd
//     2 : address_width_convert
//     3 : capacity_size
//     4 : capacity_async
//     5 : stream_gate
//     6 : stream_add_syncflag
//
//   結果は PASS / FAIL を表示し, FAIL 時は $fatal で終了する
// ---------------------------------------------------------------------------

`timescale 1ns / 1ps
`default_nettype none


module tb_v2_equiv
        #(
            parameter   int     TEST            = 0,
            parameter   int     NUM             = 2000,     // 入力トランザクション数
            parameter   int     VALID_RATE      = 70,       // [%]
            parameter   int     READY_RATE      = 70,       // [%]
            parameter   int     SEED            = 1,

            // address_width_convert
            parameter   bit     ALLOW_UNALIGNED = 1,

            // capacity_async / stream_gate
            parameter   bit     ASYNC           = 0,

            // stream_gate
            parameter   bit     DETECTOR_ENABLE = 0,
            parameter   int     ERROR_RATE      = 0,        // データ長を乱す確率 [%]

            // stream_add_syncflag
            parameter   bit     HAS_FIRST       = 1
        );

    // -----------------------------------------
    //  clock & reset
    // -----------------------------------------

    logic   reset = 1'b1;
    logic   clk   = 1'b1;
    logic   clk_b = 1'b1;       // ASYNC 用の別クロック
    logic   clk2;

    always #5.0 clk   = ~clk;
    always #3.7 clk_b = ~clk_b;
    assign clk2 = ASYNC ? clk_b : clk;

    initial #200 reset = 1'b0;

    initial begin
        $dumpfile("tb_v2_equiv.fst");
        $dumpvars(0, tb_v2_equiv);
    end

    function automatic int urand(inout int seed, input int n);
        return int'($unsigned($random(seed)) % n);
    endfunction

    int     error_count = 0;
    int     out_count [2];
    int     cycle_diff = 0;     // 出力タイミングの不一致 (参考情報)
    longint total_req    = 0;  // capacity_async : 要求総数
    longint total_issued [2];  // capacity_async : 発行総数


    // -----------------------------------------
    //  test body
    // -----------------------------------------

    generate
    // ==========================================================================
    //  0 : address_generator
    // ==========================================================================
    if ( TEST == 0 ) begin : blk_agen
        localparam  int     ADDR_BITS = 32;
        localparam  int     SIZE_BITS = 20;
        localparam  int     LEN_BITS  = 8;
        localparam  int     UNIT      = 16;

        typedef struct packed {
            logic   [ADDR_BITS-1:0] addr;
            logic   [SIZE_BITS-1:0] size;
            logic   [LEN_BITS-1:0]  max_len;
        } in_t;

        typedef struct packed {
            logic   [ADDR_BITS-1:0] addr;
            logic   [LEN_BITS-1:0]  len;
            logic                   last;
        } out_t;

        in_t    stim [NUM];
        initial begin
            int seed = SEED;
            for ( int i = 0; i < NUM; i++ ) begin
                stim[i].addr    = ADDR_BITS'($random(seed));
                stim[i].size    = SIZE_BITS'(urand(seed, 2000));
                case ( urand(seed, 4) )
                0:  stim[i].max_len = 0;
                1:  stim[i].max_len = 3;
                2:  stim[i].max_len = 15;
                default: stim[i].max_len = LEN_BITS'(urand(seed, 256));
                endcase
            end
        end

        in_t    s_data  [2];
        logic   s_valid [2];
        logic   s_ready [2];
        out_t   m_data  [2];
        logic   m_valid [2];
        logic   m_ready [2];
        out_t   que     [2][$];

        jelly2_address_generator
                #(
                    .ADDR_WIDTH     (ADDR_BITS),
                    .ADDR_UNIT      (UNIT),
                    .SIZE_WIDTH     (SIZE_BITS),
                    .SIZE_OFFSET    (1'b1),
                    .LEN_WIDTH      (LEN_BITS),
                    .LEN_OFFSET     (1'b1),
                    .S_REGS         (0)
                )
            u_v2
                (
                    .reset, .clk, .cke(1'b1),
                    .s_addr(s_data[0].addr), .s_size(s_data[0].size), .s_max_len(s_data[0].max_len),
                    .s_valid(s_valid[0]), .s_ready(s_ready[0]),
                    .m_addr(m_data[0].addr), .m_len(m_data[0].len), .m_last(m_data[0].last),
                    .m_valid(m_valid[0]), .m_ready(m_ready[0])
                );

        jelly3_address_generator
                #(
                    .ADDR_BITS      (ADDR_BITS),
                    .ADDR_UNIT      (UNIT),
                    .SIZE_BITS      (SIZE_BITS),
                    .SIZE_OFFSET    (1'b1),
                    .LEN_BITS       (LEN_BITS),
                    .LEN_OFFSET     (1'b1),
                    .S_REG          (0)
                )
            u_v3
                (
                    .reset, .clk, .cke(1'b1),
                    .s_addr(s_data[1].addr), .s_size(s_data[1].size), .s_max_len(s_data[1].max_len),
                    .s_valid(s_valid[1]), .s_ready(s_ready[1]),
                    .m_addr(m_data[1].addr), .m_len(m_data[1].len), .m_last(m_data[1].last),
                    .m_valid(m_valid[1]), .m_ready(m_ready[1])
                );

        for ( genvar d = 0; d < 2; d++ ) begin : loop_drv
            int idx  = 0;
            int seed_v = SEED + 100;
            int seed_r = SEED + 200;
            always_ff @(posedge clk) begin
                if ( reset ) begin
                    s_valid[d] <= 1'b0;
                    m_ready[d] <= 1'b0;
                end
                else begin
                    if ( !s_valid[d] || s_ready[d] ) begin
                        s_valid[d] <= 1'b0;
                        if ( idx < NUM && urand(seed_v, 100) < VALID_RATE ) begin
                            s_data[d]  <= stim[idx];
                            s_valid[d] <= 1'b1;
                            idx        <= idx + 1;
                        end
                    end
                    m_ready[d] <= (urand(seed_r, 100) < READY_RATE);
                    if ( m_valid[d] && m_ready[d] ) begin
                        que[d].push_back(m_data[d]);
                        out_count[d]++;
                    end
                end
            end
        end

        // 比較
        always_ff @(posedge clk) begin
            while ( que[0].size() > 0 && que[1].size() > 0 ) begin
                out_t a, b;
                a = que[0].pop_front();
                b = que[1].pop_front();
                if ( a !== b ) begin
                    if ( error_count < 10 ) $display("[ERROR] mismatch v2: addr=%h len=%0d last=%b  v3: addr=%h len=%0d last=%b", a.addr, a.len, a.last, b.addr, b.len, b.last);
                    error_count++;
                end
            end
        end
    end

    // ==========================================================================
    //  1 : address_generator_nd
    // ==========================================================================
    else if ( TEST == 1 ) begin : blk_agen_nd
        localparam  int     N         = 2;
        localparam  int     ADDR_BITS = 32;
        localparam  int     STEP_BITS = 32;
        localparam  int     LEN_BITS  = 16;
        localparam  int     USER_BITS = 24;

        typedef struct packed {
            logic   [ADDR_BITS-1:0]             addr;
            logic   [N-1:0][STEP_BITS-1:0]      step;
            logic   [N-1:0][LEN_BITS-1:0]       len;
            logic   [USER_BITS-1:0]             user;
        } in_t;

        typedef struct packed {
            logic   [ADDR_BITS-1:0]             addr;
            logic   [N-1:0]                     first;
            logic   [N-1:0]                     last;
            logic   [USER_BITS-1:0]             user;
        } out_t;

        in_t    stim [NUM];
        initial begin
            int seed = SEED;
            for ( int i = 0; i < NUM; i++ ) begin
                stim[i].addr = ADDR_BITS'($random(seed));
                for ( int n = 0; n < N; n++ ) begin
                    stim[i].step[n] = STEP_BITS'($random(seed));
                    stim[i].len[n]  = LEN_BITS'(urand(seed, 6));
                end
                stim[i].user = USER_BITS'($random(seed));
            end
        end

        in_t    s_data  [2];
        logic   s_valid [2];
        logic   s_ready [2];
        out_t   m_data  [2];
        logic   m_valid [2];
        logic   m_ready [2];
        out_t   que     [2][$];

        jelly2_address_generator_nd
                #(
                    .N              (N),
                    .ADDR_WIDTH     (ADDR_BITS),
                    .STEP_WIDTH     (STEP_BITS),
                    .LEN_WIDTH      (LEN_BITS),
                    .LEN_OFFSET     (1'b1),
                    .USER_WIDTH     (USER_BITS)
                )
            u_v2
                (
                    .reset, .clk, .cke(1'b1),
                    .s_addr(s_data[0].addr), .s_step(s_data[0].step), .s_len(s_data[0].len), .s_user(s_data[0].user),
                    .s_valid(s_valid[0]), .s_ready(s_ready[0]),
                    .m_addr(m_data[0].addr), .m_first(m_data[0].first), .m_last(m_data[0].last), .m_user(m_data[0].user),
                    .m_valid(m_valid[0]), .m_ready(m_ready[0])
                );

        jelly3_address_generator_nd
                #(
                    .N              (N),
                    .ADDR_BITS      (ADDR_BITS),
                    .STEP_BITS      (STEP_BITS),
                    .LEN_BITS       (LEN_BITS),
                    .LEN_OFFSET     (1'b1),
                    .USER_BITS      (USER_BITS)
                )
            u_v3
                (
                    .reset, .clk, .cke(1'b1),
                    .s_addr(s_data[1].addr), .s_step(s_data[1].step), .s_len(s_data[1].len), .s_user(s_data[1].user),
                    .s_valid(s_valid[1]), .s_ready(s_ready[1]),
                    .m_addr(m_data[1].addr), .m_first(m_data[1].first), .m_last(m_data[1].last), .m_user(m_data[1].user),
                    .m_valid(m_valid[1]), .m_ready(m_ready[1])
                );

        for ( genvar d = 0; d < 2; d++ ) begin : loop_drv
            int idx  = 0;
            int seed_v = SEED + 100;
            int seed_r = SEED + 200;
            always_ff @(posedge clk) begin
                if ( reset ) begin
                    s_valid[d] <= 1'b0;
                    m_ready[d] <= 1'b0;
                end
                else begin
                    if ( !s_valid[d] || s_ready[d] ) begin
                        s_valid[d] <= 1'b0;
                        if ( idx < NUM && urand(seed_v, 100) < VALID_RATE ) begin
                            s_data[d]  <= stim[idx];
                            s_valid[d] <= 1'b1;
                            idx        <= idx + 1;
                        end
                    end
                    m_ready[d] <= (urand(seed_r, 100) < READY_RATE);
                    if ( m_valid[d] && m_ready[d] ) begin
                        que[d].push_back(m_data[d]);
                        out_count[d]++;
                    end
                end
            end
        end

        always_ff @(posedge clk) begin
            while ( que[0].size() > 0 && que[1].size() > 0 ) begin
                out_t a, b;
                a = que[0].pop_front();
                b = que[1].pop_front();
                if ( a !== b ) begin
                    if ( error_count < 10 ) $display("[ERROR] mismatch v2: addr=%h f=%b l=%b u=%h  v3: addr=%h f=%b l=%b u=%h", a.addr, a.first, a.last, a.user, b.addr, b.first, b.last, b.user);
                    error_count++;
                end
            end
        end
    end

    // ==========================================================================
    //  2 : address_width_convert
    // ==========================================================================
    else if ( TEST == 2 ) begin : blk_awc
        localparam  int     ADDR_BITS   = 32;
        localparam  int     USER_BITS   = 8;
        localparam  int     S_UNIT      = 4;
        localparam  int     M_UNIT_SIZE = 4;
        localparam  int     S_LEN_BITS  = 16;
        localparam  int     M_LEN_BITS  = 20;
        localparam  int     ALIGN_BITS  = M_UNIT_SIZE;

        typedef struct packed {
            logic   [ADDR_BITS-1:0]     addr;
            logic   [S_LEN_BITS-1:0]    len;
            logic   [USER_BITS-1:0]     user;
        } in_t;

        typedef struct packed {
            logic   [ADDR_BITS-1:0]     addr;
            logic   [ALIGN_BITS-1:0]    align;
            logic   [M_LEN_BITS-1:0]    len;
            logic   [USER_BITS-1:0]     user;
        } out_t;

        in_t    stim [NUM];
        initial begin
            int seed = SEED;
            for ( int i = 0; i < NUM; i++ ) begin
                stim[i].addr = ADDR_BITS'($random(seed)) & ~ADDR_BITS'(S_UNIT - 1);
                if ( !ALLOW_UNALIGNED ) stim[i].addr &= ~ADDR_BITS'((1 << M_UNIT_SIZE) - 1);
                stim[i].len  = S_LEN_BITS'(urand(seed, 1000));
                stim[i].user = USER_BITS'($random(seed));
            end
        end

        in_t    s_data  [2];
        logic   s_valid [2];
        logic   s_ready [2];
        out_t   m_data  [2];
        logic   m_valid [2];
        logic   m_ready [2];
        out_t   que     [2][$];

        jelly2_address_width_convert
                #(
                    .ALLOW_UNALIGNED    (ALLOW_UNALIGNED),
                    .ADDR_WIDTH         (ADDR_BITS),
                    .USER_WIDTH         (USER_BITS),
                    .S_UNIT             (S_UNIT),
                    .M_UNIT_SIZE        (M_UNIT_SIZE),
                    .S_LEN_WIDTH        (S_LEN_BITS),
                    .M_LEN_WIDTH        (M_LEN_BITS),
                    .S_LEN_OFFSET       (1'b1),
                    .M_LEN_OFFSET       (1'b1)
                )
            u_v2
                (
                    .reset, .clk, .cke(1'b1),
                    .s_addr(s_data[0].addr), .s_len(s_data[0].len), .s_user(s_data[0].user),
                    .s_valid(s_valid[0]), .s_ready(s_ready[0]),
                    .m_addr(m_data[0].addr), .m_align(m_data[0].align), .m_len(m_data[0].len), .m_user(m_data[0].user),
                    .m_valid(m_valid[0]), .m_ready(m_ready[0])
                );

        jelly3_address_width_convert
                #(
                    .ALLOW_UNALIGNED    (ALLOW_UNALIGNED),
                    .ADDR_BITS          (ADDR_BITS),
                    .USER_BITS          (USER_BITS),
                    .S_UNIT             (S_UNIT),
                    .M_UNIT_SIZE        (M_UNIT_SIZE),
                    .S_LEN_BITS         (S_LEN_BITS),
                    .M_LEN_BITS         (M_LEN_BITS),
                    .S_LEN_OFFSET       (1'b1),
                    .M_LEN_OFFSET       (1'b1)
                )
            u_v3
                (
                    .reset, .clk, .cke(1'b1),
                    .s_addr(s_data[1].addr), .s_len(s_data[1].len), .s_user(s_data[1].user),
                    .s_valid(s_valid[1]), .s_ready(s_ready[1]),
                    .m_addr(m_data[1].addr), .m_align(m_data[1].align), .m_len(m_data[1].len), .m_user(m_data[1].user),
                    .m_valid(m_valid[1]), .m_ready(m_ready[1])
                );

        for ( genvar d = 0; d < 2; d++ ) begin : loop_drv
            int idx  = 0;
            int seed_v = SEED + 100;
            int seed_r = SEED + 200;
            always_ff @(posedge clk) begin
                if ( reset ) begin
                    s_valid[d] <= 1'b0;
                    m_ready[d] <= 1'b0;
                end
                else begin
                    if ( !s_valid[d] || s_ready[d] ) begin
                        s_valid[d] <= 1'b0;
                        if ( idx < NUM && urand(seed_v, 100) < VALID_RATE ) begin
                            s_data[d]  <= stim[idx];
                            s_valid[d] <= 1'b1;
                            idx        <= idx + 1;
                        end
                    end
                    m_ready[d] <= (urand(seed_r, 100) < READY_RATE);
                    if ( m_valid[d] && m_ready[d] ) begin
                        que[d].push_back(m_data[d]);
                        out_count[d]++;
                    end
                end
            end
        end

        always_ff @(posedge clk) begin
            while ( que[0].size() > 0 && que[1].size() > 0 ) begin
                out_t a, b;
                a = que[0].pop_front();
                b = que[1].pop_front();
                if ( a !== b ) begin
                    if ( error_count < 10 ) $display("[ERROR] mismatch v2: addr=%h align=%h len=%0d  v3: addr=%h align=%h len=%0d", a.addr, a.align, a.len, b.addr, b.align, b.len);
                    error_count++;
                end
            end
        end
    end

    // ==========================================================================
    //  3 : capacity_size
    // ==========================================================================
    else if ( TEST == 3 ) begin : blk_cap_size
        localparam  int     CAPACITY_BITS = 16;
        localparam  int     USER_BITS     = 9;
        localparam  int     SIZE_BITS     = 8;

        typedef struct packed {
            logic   [USER_BITS-1:0]     user;
            logic   [SIZE_BITS-1:0]     size;
        } cmd_t;

        cmd_t   stim [NUM];
        longint total_need = 0;
        initial begin
            int seed = SEED;
            for ( int i = 0; i < NUM; i++ ) begin
                stim[i].user = USER_BITS'($random(seed));
                stim[i].size = SIZE_BITS'(urand(seed, 32));
                total_need  += longint'(stim[i].size) + 1;
            end
        end

        // charge (両 DUT 共通)
        logic   [CAPACITY_BITS-1:0]     charge_size;
        logic                           charge_valid;
        longint                         charged = 0;
        int                             seed_c  = SEED + 300;
        always_ff @(posedge clk) begin
            if ( reset ) begin
                charge_size  <= '0;
                charge_valid <= 1'b0;
            end
            else begin
                charge_valid <= 1'b0;
                if ( charged < total_need && urand(seed_c, 100) < 30 ) begin
                    charge_size  <= CAPACITY_BITS'(urand(seed_c, 40));
                    charge_valid <= 1'b1;
                end
                if ( charge_valid ) charged <= charged + longint'(charge_size);
            end
        end

        cmd_t   s_data  [2];
        logic   s_valid [2];
        logic   s_ready [2];
        cmd_t   m_data  [2];
        logic   m_valid [2];
        logic   m_ready [2];
        cmd_t   que     [2][$];
        longint issued  [2];

        jelly2_capacity_size
                #(
                    .CAPACITY_WIDTH     (CAPACITY_BITS),
                    .CMD_USER_WIDTH     (USER_BITS),
                    .CMD_SIZE_WIDTH     (SIZE_BITS),
                    .CMD_SIZE_OFFSET    (1'b1),
                    .CHARGE_WIDTH       (CAPACITY_BITS),
                    .CHARGE_SIZE_OFFSET (1'b0),
                    .S_REGS             (1),
                    .M_REGS             (1)
                )
            u_v2
                (
                    .reset, .clk, .cke(1'b1),
                    .initial_capacity   ('0),
                    .current_capacity   (),
                    .s_charge_size      (charge_size),
                    .s_charge_valid     (charge_valid),
                    .s_cmd_user(s_data[0].user), .s_cmd_size(s_data[0].size), .s_cmd_valid(s_valid[0]), .s_cmd_ready(s_ready[0]),
                    .m_cmd_user(m_data[0].user), .m_cmd_size(m_data[0].size), .m_cmd_valid(m_valid[0]), .m_cmd_ready(m_ready[0])
                );

        jelly3_capacity_size
                #(
                    .CAPACITY_BITS      (CAPACITY_BITS),
                    .USER_BITS          (USER_BITS),
                    .SIZE_BITS          (SIZE_BITS),
                    .SIZE_OFFSET        (1'b1),
                    .CHARGE_BITS        (CAPACITY_BITS),
                    .CHARGE_OFFSET      (1'b0),
                    .S_REG              (1),
                    .M_REG              (1)
                )
            u_v3
                (
                    .reset, .clk, .cke(1'b1),
                    .initial_capacity   ('0),
                    .current_capacity   (),
                    .s_charge_size      (charge_size),
                    .s_charge_valid     (charge_valid),
                    .s_cmd_user(s_data[1].user), .s_cmd_size(s_data[1].size), .s_cmd_valid(s_valid[1]), .s_cmd_ready(s_ready[1]),
                    .m_cmd_user(m_data[1].user), .m_cmd_size(m_data[1].size), .m_cmd_valid(m_valid[1]), .m_cmd_ready(m_ready[1])
                );

        for ( genvar d = 0; d < 2; d++ ) begin : loop_drv
            int idx  = 0;
            int seed_v = SEED + 100;
            int seed_r = SEED + 200;
            initial issued[d] = 0;
            always_ff @(posedge clk) begin
                if ( reset ) begin
                    s_valid[d] <= 1'b0;
                    m_ready[d] <= 1'b0;
                end
                else begin
                    if ( !s_valid[d] || s_ready[d] ) begin
                        s_valid[d] <= 1'b0;
                        if ( idx < NUM && urand(seed_v, 100) < VALID_RATE ) begin
                            s_data[d]  <= stim[idx];
                            s_valid[d] <= 1'b1;
                            idx        <= idx + 1;
                        end
                    end
                    m_ready[d] <= (urand(seed_r, 100) < READY_RATE);
                    if ( m_valid[d] && m_ready[d] ) begin
                        que[d].push_back(m_data[d]);
                        out_count[d]++;
                        issued[d] = issued[d] + longint'(m_data[d].size) + 1;
                        // 補充された容量を超えて発行していないこと
                        if ( issued[d] > charged ) begin
                            $display("[ERROR] %s issued over capacity : issued=%0d charged=%0d", d ? "v3" : "v2", issued[d], charged);
                            error_count++;
                        end
                    end
                end
            end
        end

        always_ff @(posedge clk) begin
            while ( que[0].size() > 0 && que[1].size() > 0 ) begin
                cmd_t a, b;
                a = que[0].pop_front();
                b = que[1].pop_front();
                if ( a !== b ) begin
                    if ( error_count < 10 ) $display("[ERROR] mismatch v2: %h  v3: %h", a, b);
                    error_count++;
                end
            end
        end
    end

    // ==========================================================================
    //  4 : capacity_async
    // ==========================================================================
    else if ( TEST == 4 ) begin : blk_cap_async
        localparam  int     CAPACITY_BITS = 16;

        // request (両 DUT 共通, s 側クロック)
        logic                       req_valid;
        int                         req_count = 0;
        int                         seed_q    = SEED + 300;
        always_ff @(posedge clk) begin
            if ( reset ) begin
                req_valid <= 1'b0;
            end
            else begin
                req_valid <= (req_count < NUM) && (urand(seed_q, 100) < VALID_RATE);
                if ( req_valid ) begin
                    req_count <= req_count + 1;
                    total_req <= total_req + 1;
                end
            end
        end

        logic   [CAPACITY_BITS-1:0] m_size  [2];
        logic                       m_valid [2];
        logic                       m_ready [2];
        longint                     issued  [2];
        int                         seq     [2][$];

        jelly2_capacity_async
                #(
                    .ASYNC                  (ASYNC),
                    .CAPACITY_WIDTH         (CAPACITY_BITS),
                    .REQUEST_WIDTH          (1),
                    .ISSUE_WIDTH            (CAPACITY_BITS),
                    .REQUEST_SIZE_OFFSET    (1'b1),
                    .ISSUE_SIZE_OFFSET      (1'b0)
                )
            u_v2
                (
                    .s_reset(reset), .s_clk(clk),
                    .s_request_size(1'b0), .s_request_valid(req_valid), .s_queued_request(),
                    .m_reset(reset), .m_clk(clk2),
                    .m_issue_size(m_size[0]), .m_issue_valid(m_valid[0]), .m_issue_ready(m_ready[0]), .m_queued_request()
                );

        jelly3_capacity_async
                #(
                    .ASYNC                  (ASYNC),
                    .CAPACITY_BITS          (CAPACITY_BITS),
                    .REQUEST_BITS           (1),
                    .ISSUE_BITS             (CAPACITY_BITS),
                    .REQUEST_SIZE_OFFSET    (1'b1),
                    .ISSUE_SIZE_OFFSET      (1'b0)
                )
            u_v3
                (
                    .s_reset(reset), .s_clk(clk), .s_cke(1'b1),
                    .s_request_size(1'b0), .s_request_valid(req_valid), .s_queued_request(),
                    .m_reset(reset), .m_clk(clk2), .m_cke(1'b1),
                    .m_issue_size(m_size[1]), .m_issue_valid(m_valid[1]), .m_issue_ready(m_ready[1]), .m_queued_request()
                );

        for ( genvar d = 0; d < 2; d++ ) begin : loop_drv
            int seed_r = SEED + 200;
            initial issued[d] = 0;
            always_ff @(posedge clk2) begin
                if ( reset ) begin
                    m_ready[d] <= 1'b0;
                end
                else begin
                    m_ready[d] <= (urand(seed_r, 100) < READY_RATE);
                    if ( m_valid[d] && m_ready[d] ) begin
                        issued[d] = issued[d] + longint'(m_size[d]);
                        seq[d].push_back(int'(m_size[d]));
                        total_issued[d] = issued[d];
                        out_count[d]++;
                        if ( issued[d] > longint'(req_count) ) begin
                            $display("[ERROR] %s issued over request : issued=%0d requested=%0d", d ? "v3" : "v2", issued[d], req_count);
                            error_count++;
                        end
                    end
                end
            end
        end
    end

    // ==========================================================================
    //  5 : stream_gate
    // ==========================================================================
    else if ( TEST == 5 ) begin : blk_gate
        localparam  int     N         = 2;
        localparam  int     DATA_BITS = 20;
        localparam  int     LEN_BITS  = 8;
        localparam  int     USER_BITS = 4;

        typedef struct packed {
            logic   [N-1:0]             first;
            logic   [N-1:0]             last;
            logic   [DATA_BITS-1:0]     data;
        } dat_t;

        typedef struct packed {
            logic   [N-1:0]             first;
            logic   [N-1:0]             last;
            logic   [LEN_BITS-1:0]      len;
            logic   [USER_BITS-1:0]     user;
        } pmt_t;

        typedef struct packed {
            logic   [N-1:0]             first;
            logic   [N-1:0]             last;
            logic   [DATA_BITS-1:0]     data;
            logic   [USER_BITS-1:0]     user;
        } out_t;

        // フレーム(H ライン x W ビート)単位で permit と data を生成.
        // ERROR_RATE の確率でデータ側のライン長を乱す
        pmt_t   pmt_stim [$];
        dat_t   dat_stim [$];
        initial begin
            int seed = SEED;
            int f    = 0;
            while ( pmt_stim.size() < NUM ) begin
                int h;
                h = urand(seed, 4) + 1;
                for ( int y = 0; y < h; y++ ) begin
                    int   w, wd;
                    pmt_t p;
                    w  = urand(seed, 20) + 1;
                    wd = w;
                    p.first = {(y == 0), 1'b1};
                    p.last  = {(y == h-1), 1'b1};
                    p.len   = LEN_BITS'(w - 1);
                    p.user  = USER_BITS'($random(seed));
                    pmt_stim.push_back(p);
                    if ( urand(seed, 100) < ERROR_RATE ) begin
                        wd = w + urand(seed, 7) - 3;
                        if ( wd < 1 ) wd = 1;
                    end
                    for ( int x = 0; x < wd; x++ ) begin
                        dat_t dd;
                        dd.first = {(x == 0 && y == 0), (x == 0)};
                        dd.last  = {(x == wd-1 && y == h-1), (x == wd-1)};
                        dd.data  = DATA_BITS'({f[7:0], y[3:0], x[7:0]});
                        dat_stim.push_back(dd);
                    end
                end
                f++;
            end
            // 余分なデータ(末尾の permit を満たせるように)
            for ( int i = 0; i < 64; i++ ) begin
                dat_t dd;
                dd.first = '0;
                dd.last  = '0;
                dd.data  = DATA_BITS'(32'hfff00 + i);
                dat_stim.push_back(dd);
            end
        end

        dat_t   s_data   [2];
        logic   s_valid  [2];
        logic   s_ready  [2];
        pmt_t   p_data   [2];
        logic   p_valid  [2];
        logic   p_ready  [2];
        out_t   m_data   [2];
        logic   m_valid  [2];
        logic   m_ready  [2];
        out_t   que      [2][$];

        jelly2_stream_gate
                #(
                    .N                  (N),
                    .DETECTOR_ENABLE    (DETECTOR_ENABLE),
                    .DATA_WIDTH         (DATA_BITS),
                    .LEN_WIDTH          (LEN_BITS),
                    .LEN_OFFSET         (1'b1),
                    .USER_WIDTH         (USER_BITS),
                    .S_REGS             (1),
                    .M_REGS             (1),
                    .ASYNC              (ASYNC),
                    .FIFO_PTR_WIDTH     (4)
                )
            u_v2
                (
                    .reset, .clk, .cke(1'b1),
                    .skip(1'b0), .detect_first(2'b10), .detect_last(2'b01), .padding_en(1'b1), .padding_data(DATA_BITS'('h55555)),
                    .s_first(s_data[0].first), .s_last(s_data[0].last), .s_data(s_data[0].data), .s_valid(s_valid[0]), .s_ready(s_ready[0]),
                    .m_first(m_data[0].first), .m_last(m_data[0].last), .m_data(m_data[0].data), .m_user(m_data[0].user), .m_valid(m_valid[0]), .m_ready(m_ready[0]),
                    .s_permit_reset(reset), .s_permit_clk(clk2),
                    .s_permit_first(p_data[0].first), .s_permit_last(p_data[0].last), .s_permit_len(p_data[0].len), .s_permit_user(p_data[0].user),
                    .s_permit_valid(p_valid[0]), .s_permit_ready(p_ready[0])
                );

        jelly3_stream_gate
                #(
                    .N                  (N),
                    .DETECTOR_ENABLE    (DETECTOR_ENABLE),
                    .DATA_BITS          (DATA_BITS),
                    .LEN_BITS           (LEN_BITS),
                    .LEN_OFFSET         (1'b1),
                    .USER_BITS          (USER_BITS),
                    .S_REG              (1),
                    .M_REG              (1),
                    .ASYNC              (ASYNC),
                    .FIFO_PTR_BITS      (4)
                )
            u_v3
                (
                    .reset, .clk, .cke(1'b1),
                    .skip(1'b0), .detect_first(2'b10), .detect_last(2'b01), .padding_en(1'b1), .padding_data(DATA_BITS'('h55555)),
                    .s_first(s_data[1].first), .s_last(s_data[1].last), .s_data(s_data[1].data), .s_valid(s_valid[1]), .s_ready(s_ready[1]),
                    .m_first(m_data[1].first), .m_last(m_data[1].last), .m_data(m_data[1].data), .m_user(m_data[1].user), .m_valid(m_valid[1]), .m_ready(m_ready[1]),
                    .s_permit_reset(reset), .s_permit_clk(clk2), .s_permit_cke(1'b1),
                    .s_permit_first(p_data[1].first), .s_permit_last(p_data[1].last), .s_permit_len(p_data[1].len), .s_permit_user(p_data[1].user),
                    .s_permit_valid(p_valid[1]), .s_permit_ready(p_ready[1])
                );

        for ( genvar d = 0; d < 2; d++ ) begin : loop_drv
            int sidx = 0;
            int pidx = 0;
            int seed_s = SEED + 100;
            int seed_p = SEED + 150;
            int seed_r = SEED + 200;

            // data / output (clk)
            always_ff @(posedge clk) begin
                if ( reset ) begin
                    s_valid[d] <= 1'b0;
                    m_ready[d] <= 1'b0;
                end
                else begin
                    if ( !s_valid[d] || s_ready[d] ) begin
                        s_valid[d] <= 1'b0;
                        if ( sidx < dat_stim.size() && urand(seed_s, 100) < VALID_RATE ) begin
                            s_data[d]  <= dat_stim[sidx];
                            s_valid[d] <= 1'b1;
                            sidx       <= sidx + 1;
                        end
                    end
                    m_ready[d] <= (urand(seed_r, 100) < READY_RATE);
                    if ( m_valid[d] && m_ready[d] ) begin
                        que[d].push_back(m_data[d]);
                        out_count[d]++;
                    end
                end
            end

            // permit (clk2)
            always_ff @(posedge clk2) begin
                if ( reset ) begin
                    p_valid[d] <= 1'b0;
                end
                else begin
                    if ( !p_valid[d] || p_ready[d] ) begin
                        p_valid[d] <= 1'b0;
                        if ( pidx < pmt_stim.size() && urand(seed_p, 100) < VALID_RATE ) begin
                            p_data[d]  <= pmt_stim[pidx];
                            p_valid[d] <= 1'b1;
                            pidx       <= pidx + 1;
                        end
                    end
                end
            end
        end

        always_ff @(posedge clk) begin
            while ( que[0].size() > 0 && que[1].size() > 0 ) begin
                out_t a, b;
                a = que[0].pop_front();
                b = que[1].pop_front();
                if ( a !== b ) begin
                    if ( error_count < 10 ) $display("[ERROR] mismatch v2: f=%b l=%b d=%h u=%h  v3: f=%b l=%b d=%h u=%h", a.first, a.last, a.data, a.user, b.first, b.last, b.data, b.user);
                    error_count++;
                end
            end
        end
    end
    // ==========================================================================
    //  6 : stream_add_syncflag
    // ==========================================================================
    else if ( TEST == 6 ) begin : blk_syncflag
        localparam  int     FB        = 3;
        localparam  int     LB        = 3;
        localparam  int     USER_BITS = 4;

        typedef struct packed {
            logic                   first;
            logic                   last;
            logic   [USER_BITS-1:0] user;
        } dat_t;

        typedef struct packed {
            logic   [FB-1:0]        first;
            logic   [LB-1:0]        last;
        } add_t;

        typedef struct packed {
            logic                   first;
            logic                   last;
            logic   [FB-1:0]        added_first;
            logic   [LB-1:0]        added_last;
            logic   [USER_BITS-1:0] user;
        } out_t;

        dat_t   dat_stim [$];
        add_t   add_stim [$];
        initial begin
            int seed = SEED;
            for ( int i = 0; i < NUM; i++ ) begin
                int   w;
                add_t a;
                w = urand(seed, 8) + 1;
                a.first = FB'($random(seed));
                a.last  = LB'($random(seed));
                add_stim.push_back(a);
                for ( int x = 0; x < w; x++ ) begin
                    dat_t dd;
                    dd.first = (x == 0);
                    dd.last  = (x == w-1);
                    dd.user  = USER_BITS'($random(seed));
                    dat_stim.push_back(dd);
                end
            end
        end

        dat_t   s_data  [2];
        logic   s_valid [2];
        logic   s_ready [2];
        add_t   a_data  [2];
        logic   a_valid [2];
        logic   a_ready [2];
        out_t   m_data  [2];
        logic   m_valid [2];
        logic   m_ready [2];
        out_t   que     [2][$];

        jelly2_stream_add_syncflag
                #(
                    .FIRST_WIDTH    (FB),
                    .LAST_WIDTH     (LB),
                    .USER_WIDTH     (USER_BITS),
                    .HAS_FIRST      (HAS_FIRST),
                    .HAS_LAST       (1),
                    .S_REGS         (1),
                    .M_REGS         (1),
                    .ASYNC          (ASYNC),
                    .FIFO_PTR_WIDTH (4)
                )
            u_v2
                (
                    .reset, .clk, .cke(1'b1),
                    .s_first(s_data[0].first), .s_last(s_data[0].last), .s_user(s_data[0].user), .s_valid(s_valid[0]), .s_ready(s_ready[0]),
                    .m_first(m_data[0].first), .m_last(m_data[0].last), .m_added_first(m_data[0].added_first), .m_added_last(m_data[0].added_last),
                    .m_user(m_data[0].user), .m_valid(m_valid[0]), .m_ready(m_ready[0]),
                    .s_add_reset(reset), .s_add_clk(clk2),
                    .s_add_first(a_data[0].first), .s_add_last(a_data[0].last), .s_add_valid(a_valid[0]), .s_add_ready(a_ready[0])
                );

        jelly3_stream_add_syncflag
                #(
                    .FIRST_BITS     (FB),
                    .LAST_BITS      (LB),
                    .USER_BITS      (USER_BITS),
                    .HAS_FIRST      (HAS_FIRST),
                    .HAS_LAST       (1),
                    .S_REG          (1),
                    .M_REG          (1),
                    .ASYNC          (ASYNC),
                    .FIFO_PTR_BITS  (4)
                )
            u_v3
                (
                    .reset, .clk, .cke(1'b1),
                    .s_first(s_data[1].first), .s_last(s_data[1].last), .s_user(s_data[1].user), .s_valid(s_valid[1]), .s_ready(s_ready[1]),
                    .m_first(m_data[1].first), .m_last(m_data[1].last), .m_added_first(m_data[1].added_first), .m_added_last(m_data[1].added_last),
                    .m_user(m_data[1].user), .m_valid(m_valid[1]), .m_ready(m_ready[1]),
                    .s_add_reset(reset), .s_add_clk(clk2), .s_add_cke(1'b1),
                    .s_add_first(a_data[1].first), .s_add_last(a_data[1].last), .s_add_valid(a_valid[1]), .s_add_ready(a_ready[1])
                );

        for ( genvar d = 0; d < 2; d++ ) begin : loop_drv
            int sidx = 0;
            int aidx = 0;
            int seed_s = SEED + 100;
            int seed_a = SEED + 150;
            int seed_r = SEED + 200;

            always_ff @(posedge clk) begin
                if ( reset ) begin
                    s_valid[d] <= 1'b0;
                    m_ready[d] <= 1'b0;
                end
                else begin
                    if ( !s_valid[d] || s_ready[d] ) begin
                        s_valid[d] <= 1'b0;
                        if ( sidx < dat_stim.size() && urand(seed_s, 100) < VALID_RATE ) begin
                            s_data[d]  <= dat_stim[sidx];
                            s_valid[d] <= 1'b1;
                            sidx       <= sidx + 1;
                        end
                    end
                    m_ready[d] <= (urand(seed_r, 100) < READY_RATE);
                    if ( m_valid[d] && m_ready[d] ) begin
                        que[d].push_back(m_data[d]);
                        out_count[d]++;
                    end
                end
            end

            always_ff @(posedge clk2) begin
                if ( reset ) begin
                    a_valid[d] <= 1'b0;
                end
                else begin
                    if ( !a_valid[d] || a_ready[d] ) begin
                        a_valid[d] <= 1'b0;
                        if ( aidx < add_stim.size() && urand(seed_a, 100) < VALID_RATE ) begin
                            a_data[d]  <= add_stim[aidx];
                            a_valid[d] <= 1'b1;
                            aidx       <= aidx + 1;
                        end
                    end
                end
            end
        end

        always_ff @(posedge clk) begin
            while ( que[0].size() > 0 && que[1].size() > 0 ) begin
                out_t a, b;
                a = que[0].pop_front();
                b = que[1].pop_front();
                if ( a !== b ) begin
                    if ( error_count < 10 ) $display("[ERROR] mismatch v2: %h  v3: %h", a, b);
                    error_count++;
                end
            end
        end
    end
    endgenerate


    // -----------------------------------------
    //  終了判定 (出力が一定時間止まったら終了)
    // -----------------------------------------

    initial begin
        int last0 = -1, last1 = -1;
        int idle  = 0;
        out_count[0] = 0;
        out_count[1] = 0;
        @(negedge reset);
        forever begin
            repeat (100) @(posedge clk);
            if ( out_count[0] == last0 && out_count[1] == last1 ) begin
                idle++;
                if ( idle >= 20 ) break;
            end
            else begin
                idle = 0;
            end
            last0 = out_count[0];
            last1 = out_count[1];
        end

        // capacity_async は要求をまとめて発行するため件数はタイミング依存 (総量で比較)
        if ( TEST != 4 && out_count[0] != out_count[1] ) begin
            $display("[ERROR] output count mismatch : v2=%0d v3=%0d", out_count[0], out_count[1]);
            error_count++;
        end
        if ( out_count[0] == 0 ) begin
            $display("[ERROR] no output");
            error_count++;
        end

        if ( TEST == 4 ) begin
            if ( total_issued[0] != total_req || total_issued[1] != total_req ) begin
                $display("[ERROR] issued total mismatch : requested=%0d v2=%0d v3=%0d", total_req, total_issued[0], total_issued[1]);
                error_count++;
            end
        end
        if ( TEST == 3 ) begin
            if ( out_count[0] != NUM ) begin
                $display("[ERROR] not all commands issued : %0d / %0d", out_count[0], NUM);
                error_count++;
            end
        end

        $display("----------------------------------------");
        $display("  TEST           : %0d", TEST);
        $display("  outputs        : v2=%0d v3=%0d", out_count[0], out_count[1]);
        $display("  errors         : %0d", error_count);
        if ( error_count == 0 ) begin
            $display("  RESULT : PASS");
            $finish;
        end
        else begin
            $display("  RESULT : FAIL");
            $fatal(1, "test failed");
        end
    end

    initial begin
        #(100_000_000);
        $display("[ERROR] global timeout");
        $display("  RESULT : FAIL");
        $fatal(1, "timeout");
    end

endmodule


`default_nettype wire


// end of file

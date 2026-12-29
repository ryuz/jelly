// ---------------------------------------------------------------------------
//  jelly3_address_align_split self-checking testbench
//
//   ランダムなアドレス/長さのコマンドを与え, 出力が
//     - 2^ALIGN 境界を跨がない
//     - 元のコマンドを先頭から隙間なく分割したものになっている
//     - first/last/user が正しい
//   ことを期待値モデルと比較して検査する.
//
//   結果は PASS / FAIL を表示し, FAIL 時は $fatal で終了する
// ---------------------------------------------------------------------------

`timescale 1ns / 1ps
`default_nettype none


module tb_address_align_split
        #(
            parameter   int     UNIT_SIZE   = 4,        // log2 (bytes / unit)
            parameter   int     LEN_BITS    = 8,
            parameter   bit     LEN_OFFSET  = 1'b1,
            parameter   int     ALIGN       = 12,
            parameter   bit     S_REG       = 1,
            parameter   int     NUM         = 5000,
            parameter   int     VALID_RATE  = 70,
            parameter   int     READY_RATE  = 70,
            parameter   int     SEED        = 1
        );

    localparam  int     ADDR_BITS = 32;
    localparam  int     USER_BITS = 8;

    typedef logic   [ADDR_BITS-1:0]     addr_t;
    typedef logic   [LEN_BITS-1:0]      len_t;
    typedef logic   [USER_BITS-1:0]     user_t;

    typedef struct packed {
        logic       first;
        logic       last;
        addr_t      addr;
        len_t       len;
        user_t      user;
    } cmd_t;


    // -----------------------------------------
    //  clock & reset
    // -----------------------------------------

    logic   reset = 1'b1;
    logic   clk   = 1'b1;
    always #5.0 clk = ~clk;
    initial #100 reset = 1'b0;

    initial begin
        $dumpfile("tb_address_align_split.fst");
        $dumpvars(0, tb_address_align_split);
    end

    function automatic int urand(inout int seed, input int n);
        return int'($unsigned($random(seed)) % n);
    endfunction


    // -----------------------------------------
    //  stimulus & expected
    // -----------------------------------------

    cmd_t   stim [NUM];
    cmd_t   exp_q[$];

    localparam  longint     BOUNDARY = longint'(1) << ALIGN;
    localparam  longint     UNIT     = longint'(1) << UNIT_SIZE;
    localparam  longint     LEN_MAX  = (longint'(1) << LEN_BITS) - 1;

    initial begin
        int seed = SEED;
        for ( int i = 0; i < NUM; i++ ) begin
            longint units, addr, rest;
            logic   f, l;
            stim[i].first = 1'(urand(seed, 2));
            stim[i].last  = 1'(urand(seed, 2));
            stim[i].user  = user_t'($random(seed));
            // 境界付近のアドレスを多めに出す
            case ( urand(seed, 3) )
            0:       addr = longint'($unsigned($random(seed)));
            1:       addr = (longint'($unsigned($random(seed))) & ~(BOUNDARY-1)) + BOUNDARY - UNIT * longint'(urand(seed, 8) + 1);
            default: addr = (longint'($unsigned($random(seed))) & ~(BOUNDARY-1));
            endcase
            addr = addr & ~(UNIT - 1) & 64'hffff_ffff;
            stim[i].addr = addr_t'(addr);
            // 長さ (最大長を多めに出す)
            case ( urand(seed, 4) )
            0:       stim[i].len = len_t'(LEN_MAX);
            1:       stim[i].len = len_t'(urand(seed, 4));
            default: stim[i].len = len_t'(urand(seed, int'(LEN_MAX) + 1));
            endcase
            if ( !LEN_OFFSET && stim[i].len == 0 ) stim[i].len = 1;

            // 期待値 : 境界ごとに分割
            units = longint'(stim[i].len) + longint'(LEN_OFFSET);
            f     = 1'b1;
            while ( units > 0 ) begin
                cmd_t   e;
                longint room;
                room = (BOUNDARY - (addr % BOUNDARY)) / UNIT;
                rest = (units <= room) ? units : room;
                e.first = stim[i].first && f;
                e.last  = stim[i].last  && (rest == units);
                e.addr  = addr_t'(addr);
                e.len   = len_t'(rest - longint'(LEN_OFFSET));
                e.user  = stim[i].user;
                exp_q.push_back(e);
                addr    = (addr + rest * UNIT) & 64'hffff_ffff;
                units   = units - rest;
                f       = 1'b0;
            end
        end
    end


    // -----------------------------------------
    //  DUT
    // -----------------------------------------

    cmd_t   s_cmd;
    logic   s_valid;
    logic   s_ready;
    cmd_t   m_cmd;
    logic   m_valid;
    logic   m_ready;

    jelly3_address_align_split
            #(
                .BYPASS         (0),
                .USER_BITS      (USER_BITS),
                .ADDR_BITS      (ADDR_BITS),
                .UNIT_SIZE      (UNIT_SIZE),
                .LEN_BITS       (LEN_BITS),
                .LEN_OFFSET     (LEN_OFFSET),
                .ALIGN          (ALIGN),
                .S_REG          (S_REG)
            )
        u_address_align_split
            (
                .reset          (reset),
                .clk            (clk),
                .cke            (1'b1),
                .s_first        (s_cmd.first),
                .s_last         (s_cmd.last),
                .s_addr         (s_cmd.addr),
                .s_len          (s_cmd.len),
                .s_user         (s_cmd.user),
                .s_valid        (s_valid),
                .s_ready        (s_ready),
                .m_first        (m_cmd.first),
                .m_last         (m_cmd.last),
                .m_addr         (m_cmd.addr),
                .m_len          (m_cmd.len),
                .m_user         (m_cmd.user),
                .m_valid        (m_valid),
                .m_ready        (m_ready)
            );


    // -----------------------------------------
    //  driver / monitor
    // -----------------------------------------

    int     idx       = 0;
    int     out_count = 0;
    int     error_count = 0;
    int     seed_v    = SEED + 100;
    int     seed_r    = SEED + 200;

    always_ff @(posedge clk) begin
        if ( reset ) begin
            s_valid <= 1'b0;
            m_ready <= 1'b0;
        end
        else begin
            if ( !s_valid || s_ready ) begin
                s_valid <= 1'b0;
                if ( idx < NUM && urand(seed_v, 100) < VALID_RATE ) begin
                    s_cmd   <= stim[idx];
                    s_valid <= 1'b1;
                    idx     <= idx + 1;
                end
            end
            m_ready <= (urand(seed_r, 100) < READY_RATE);

            if ( m_valid && m_ready ) begin
                longint a, n;
                a = longint'(m_cmd.addr);
                n = longint'(m_cmd.len) + longint'(LEN_OFFSET);
                // 境界跨ぎ
                if ( (a / BOUNDARY) != ((a + n * UNIT - 1) / BOUNDARY) ) begin
                    if ( error_count < 10 ) $display("[ERROR] crosses boundary : addr=%h len=%0d", m_cmd.addr, m_cmd.len);
                    error_count++;
                end
                // 期待値比較
                if ( exp_q.size() == 0 ) begin
                    if ( error_count < 10 ) $display("[ERROR] unexpected output : addr=%h len=%0d", m_cmd.addr, m_cmd.len);
                    error_count++;
                end
                else begin
                    cmd_t e;
                    e = exp_q.pop_front();
                    if ( m_cmd !== e ) begin
                        if ( error_count < 10 ) $display("[ERROR] mismatch #%0d : act addr=%h len=%0d f=%b l=%b u=%h / exp addr=%h len=%0d f=%b l=%b u=%h",
                                                    out_count, m_cmd.addr, m_cmd.len, m_cmd.first, m_cmd.last, m_cmd.user,
                                                    e.addr, e.len, e.first, e.last, e.user);
                        error_count++;
                    end
                end
                out_count++;
            end
        end
    end


    // -----------------------------------------
    //  終了判定
    // -----------------------------------------

    initial begin
        int last = -1;
        int idle = 0;
        @(negedge reset);
        forever begin
            repeat (100) @(posedge clk);
            if ( out_count == last ) begin
                if ( ++idle >= 10 ) break;
            end
            else begin
                idle = 0;
            end
            last = out_count;
        end

        if ( exp_q.size() != 0 ) begin
            $display("[ERROR] missing outputs : %0d remain", exp_q.size());
            error_count++;
        end

        $display("----------------------------------------");
        $display("  UNIT_SIZE=%0d LEN_BITS=%0d ALIGN=%0d LEN_OFFSET=%0d", UNIT_SIZE, LEN_BITS, ALIGN, LEN_OFFSET);
        $display("  commands       : %0d", NUM);
        $display("  outputs        : %0d", out_count);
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

endmodule


`default_nettype wire


// end of file

// ---------------------------------------------------------------------------
//  jelly3_axi4_read_nd self-checking testbench
//  (JELLY_V2 を define すると v2 の jelly2_axi4_read_nd を検査する)
//
//   - ランダムなコマンド/ハンドシェイクで読み出しを行い
//     s_r のデータと first/last, s_c の完了数を期待値と比較する
//   - 結果は PASS / FAIL を表示し, FAIL 時は $fatal で終了する
// ---------------------------------------------------------------------------

`timescale 1ns / 1ps
`default_nettype none


module tb_axi4_read_nd_check();

    // -----------------------------
    //  test parameter
    // -----------------------------

    parameter   bit     ARASYNC          = 1;
    parameter   bit     RASYNC           = 1;
    parameter   bit     CASYNC           = 1;
    parameter   real    AR_PERIOD        = 10.0;    // ASYNC=0 の場合は M_PERIOD を使用
    parameter   real    R_PERIOD         = 6.0;
    parameter   real    C_PERIOD         = 7.0;
    parameter   real    M_PERIOD         = 5.0;

    parameter   int     CMD_NUM          = 40;
    parameter   int     LEN0_MAX         = 63;      // ライン長(ビート数-1)
    parameter   int     LEN1_MAX         = 7;       // ライン数-1
    parameter   int     LEN2_MAX         = 2;       // フレーム数-1
    parameter   int     AR_VALID_RATE    = 50;      // [%]
    parameter   int     R_READY_RATE     = 70;
    parameter   int     C_READY_RATE     = 50;
    parameter   int     M_AR_BUSY_RATE   = 20;
    parameter   int     M_R_BUSY_RATE    = 20;
    parameter   int     M_R_DELAY_MAX    = 8;
    parameter   int     SEED             = 1;
    parameter   int     TIMEOUT_CYCLES   = 2000000;  // m_aclk cycles

    // DUT parameter
    parameter   int     RFIFO_PTR_WIDTH  = 9;
    parameter   bit     BYPASS_ALIGN     = 0;
    parameter   bit     ALLOW_UNALIGNED  = 1;     // 0 の場合はコマンド長を M バス幅の倍数に制限する
    parameter   bit     BYTE_ADDR        = 0;     // 1 で S 側バイト単位の任意アドレス/ステップ (ALLOW_UNALIGNED=1 時)
    parameter   bit     CHECK_FLAGS      = 1;     // s_rfirst/s_rlast を検査する
    parameter   bit     CHECK_COMPLETION = 1;     // s_c の完了数を検査する
    parameter   bit     HAS_RFLAG        = 1;     // DUT の HAS_RFIRST/HAS_RLAST
    parameter   int     S_RDATA_WIDTH    = 32;
    parameter   int     AXI4_DATA_WIDTH  = 128;
    parameter   int     AXI4_ALIGN       = 12;
    parameter   int     ADDR_RANGE_BITS  = 18;    // ランダムアドレスの範囲

    localparam  int     N                = 3;
    localparam  int     BYTE_WIDTH       = 8;
    localparam  int     AXI4_ID_WIDTH    = 6;
    localparam  int     AXI4_ADDR_WIDTH  = 32;
    localparam  int     AXI4_DATA_SIZE   = $clog2(AXI4_DATA_WIDTH / BYTE_WIDTH);
    localparam  int     AXI4_STRB_WIDTH  = AXI4_DATA_WIDTH / BYTE_WIDTH;
    localparam  int     AXI4_LEN_WIDTH   = 8;
    localparam  int     AXI4_QOS_WIDTH   = 4;
    localparam  int     S_RNUM           = S_RDATA_WIDTH / BYTE_WIDTH;
    localparam  int     S_ARLEN_WIDTH    = 16;
    localparam  int     S_ARSTEP_WIDTH   = AXI4_ADDR_WIDTH;
    localparam  int     CAPACITY_WIDTH   = 16;


    initial begin
        if ( $test$plusargs("dump") ) begin
            $dumpfile("tb_axi4_read_nd_check.vcd");
            $dumpvars(0, tb_axi4_read_nd_check);
        end
    end


    // -----------------------------
    //  reset & clock
    // -----------------------------

    logic   reset = 1'b1;
    initial #1000 reset = 1'b0;

    logic   clk_ar = 1'b1;
    logic   clk_r  = 1'b1;
    logic   clk_c  = 1'b1;
    logic   clk_m  = 1'b1;
    always #(AR_PERIOD/2.0) clk_ar = ~clk_ar;
    always #(R_PERIOD /2.0) clk_r  = ~clk_r;
    always #(C_PERIOD /2.0) clk_c  = ~clk_c;
    always #(M_PERIOD /2.0) clk_m  = ~clk_m;

    logic   m_aclk;
    logic   s_arclk;
    logic   s_rclk;
    logic   s_cclk;
    assign m_aclk  = clk_m;
    assign s_arclk = ARASYNC ? clk_ar : clk_m;
    assign s_rclk  = RASYNC  ? clk_r  : clk_m;
    assign s_cclk  = CASYNC  ? clk_c  : clk_m;

    logic   m_aresetn;
    logic   s_arresetn;
    logic   s_rresetn;
    logic   s_cresetn;
    always_ff @(posedge m_aclk ) m_aresetn  <= ~reset;
    always_ff @(posedge s_arclk) s_arresetn <= ~reset;
    always_ff @(posedge s_rclk ) s_rresetn  <= ~reset;
    always_ff @(posedge s_cclk ) s_cresetn  <= ~reset;


    // -----------------------------
    //  DUT
    // -----------------------------

    logic                           endian = 1'b0;

    logic   [AXI4_ADDR_WIDTH-1:0]   s_araddr;
    logic   [N-1:0][S_ARLEN_WIDTH-1:0]  s_arlen;
    logic   [N-1:0][S_ARSTEP_WIDTH-1:0] s_arstep;
    logic   [AXI4_LEN_WIDTH-1:0]    s_arlen_max;
    logic                           s_arvalid;
    logic                           s_arready;

    logic   [S_RDATA_WIDTH-1:0]     s_rdata;
    logic   [N-1:0]                 s_rfirst;
    logic   [N-1:0]                 s_rlast;
    logic                           s_rvalid;
    logic                           s_rready;

    logic   [N-1:0]                 s_cfirst;
    logic   [N-1:0]                 s_clast;
    logic                           s_cvalid;
    logic                           s_cready;

    logic   [AXI4_ID_WIDTH-1:0]     m_axi4_arid;
    logic   [AXI4_ADDR_WIDTH-1:0]   m_axi4_araddr;
    logic   [AXI4_LEN_WIDTH-1:0]    m_axi4_arlen;
    logic   [2:0]                   m_axi4_arsize;
    logic   [1:0]                   m_axi4_arburst;
    logic   [0:0]                   m_axi4_arlock;
    logic   [3:0]                   m_axi4_arcache;
    logic   [2:0]                   m_axi4_arprot;
    logic   [AXI4_QOS_WIDTH-1:0]    m_axi4_arqos;
    logic   [3:0]                   m_axi4_arregion;
    logic                           m_axi4_arvalid;
    logic                           m_axi4_arready;
    logic   [AXI4_ID_WIDTH-1:0]     m_axi4_rid;
    logic   [AXI4_DATA_WIDTH-1:0]   m_axi4_rdata;
    logic   [1:0]                   m_axi4_rresp;
    logic                           m_axi4_rlast;
    logic                           m_axi4_rvalid;
    logic                           m_axi4_rready;

`ifdef JELLY_V2
    jelly2_axi4_read_nd
            #(
                .N                  (N                  ),
                .ARASYNC            (ARASYNC            ),
                .RASYNC             (RASYNC             ),
                .CASYNC             (CASYNC             ),
                .BYTE_WIDTH         (BYTE_WIDTH         ),
                .BYPASS_GATE        (0                  ),
                .BYPASS_ALIGN       (BYPASS_ALIGN       ),
                .ALLOW_UNALIGNED    (ALLOW_UNALIGNED    ),
                .HAS_RFIRST         (HAS_RFLAG          ),
                .HAS_RLAST          (HAS_RFLAG          ),
                .AXI4_ID_WIDTH      (AXI4_ID_WIDTH      ),
                .AXI4_ADDR_WIDTH    (AXI4_ADDR_WIDTH    ),
                .AXI4_DATA_SIZE     (AXI4_DATA_SIZE     ),
                .AXI4_DATA_WIDTH    (AXI4_DATA_WIDTH    ),
                .AXI4_LEN_WIDTH     (AXI4_LEN_WIDTH     ),
                .AXI4_QOS_WIDTH     (AXI4_QOS_WIDTH     ),
                .AXI4_ALIGN         (AXI4_ALIGN         ),
                .S_RDATA_WIDTH      (S_RDATA_WIDTH      ),
                .S_ARSTEP_WIDTH     (S_ARSTEP_WIDTH     ),
                .S_ARLEN_WIDTH      (S_ARLEN_WIDTH      ),
                .S_ARLEN_OFFSET     (1'b1               ),
                .CAPACITY_WIDTH     (CAPACITY_WIDTH     ),
                .RFIFO_PTR_WIDTH    (RFIFO_PTR_WIDTH    )
            )
        u_axi4_read_nd
            (
                .endian,
                .s_arresetn,
                .s_arclk,
                .s_araddr,
                .s_arlen,
                .s_arstep,
                .s_arlen_max,
                .s_arvalid,
                .s_arready,
                .s_rresetn,
                .s_rclk,
                .s_rdata,
                .s_rfirst,
                .s_rlast,
                .s_rvalid,
                .s_rready,
                .s_cresetn,
                .s_cclk,
                .s_cfirst,
                .s_clast,
                .s_cvalid,
                .s_cready,
                .m_aresetn,
                .m_aclk,
                .m_axi4_arid,
                .m_axi4_araddr,
                .m_axi4_arlen,
                .m_axi4_arsize,
                .m_axi4_arburst,
                .m_axi4_arlock,
                .m_axi4_arcache,
                .m_axi4_arprot,
                .m_axi4_arqos,
                .m_axi4_arregion,
                .m_axi4_arvalid,
                .m_axi4_arready,
                .m_axi4_rid,
                .m_axi4_rdata,
                .m_axi4_rresp,
                .m_axi4_rlast,
                .m_axi4_rvalid,
                .m_axi4_rready
            );
`else
    jelly3_axi4_if
            #(
                .ID_BITS        (AXI4_ID_WIDTH      ),
                .ADDR_BITS      (AXI4_ADDR_WIDTH    ),
                .DATA_BITS      (AXI4_DATA_WIDTH    ),
                .LEN_BITS       (AXI4_LEN_WIDTH     ),
                .QOS_BITS       (AXI4_QOS_WIDTH     )
            )
        m_axi4
            (
                .aresetn        (m_aresetn          ),
                .aclk           (m_aclk             ),
                .aclken         (1'b1               )
            );

    jelly3_axi4_read_nd
            #(
                .N                  (N                  ),
                .ARASYNC            (ARASYNC            ),
                .RASYNC             (RASYNC             ),
                .CASYNC             (CASYNC             ),
                .BYTE_BITS          (BYTE_WIDTH         ),
                .BYPASS_GATE        (0                  ),
                .BYPASS_ALIGN       (BYPASS_ALIGN       ),
                .ALLOW_UNALIGNED    (ALLOW_UNALIGNED    ),
                .HAS_RFIRST         (HAS_RFLAG          ),
                .HAS_RLAST          (HAS_RFLAG          ),
                .ADDR_BITS          (AXI4_ADDR_WIDTH    ),
                .LEN_BITS           (AXI4_LEN_WIDTH     ),
                .AXI4_ALIGN         (AXI4_ALIGN         ),
                .S_RDATA_BITS       (S_RDATA_WIDTH      ),
                .S_ARSTEP_BITS      (S_ARSTEP_WIDTH     ),
                .S_ARLEN_BITS       (S_ARLEN_WIDTH      ),
                .S_ARLEN_OFFSET     (1'b1               ),
                .CAPACITY_BITS      (CAPACITY_WIDTH     ),
                .RFIFO_PTR_BITS     (RFIFO_PTR_WIDTH    )
            )
        u_axi4_read_nd
            (
                .endian,
                .s_arresetn,
                .s_arclk,
                .s_araddr,
                .s_arlen,
                .s_arstep,
                .s_arlen_max,
                .s_arvalid,
                .s_arready,
                .s_rresetn,
                .s_rclk,
                .s_rdata,
                .s_rfirst,
                .s_rlast,
                .s_rvalid,
                .s_rready,
                .s_cresetn,
                .s_cclk,
                .s_cfirst,
                .s_clast,
                .s_cvalid,
                .s_cready,
                .m_axi4             (m_axi4.mr          )
            );

    assign m_axi4_arid     = m_axi4.arid    ;
    assign m_axi4_araddr   = m_axi4.araddr  ;
    assign m_axi4_arlen    = m_axi4.arlen   ;
    assign m_axi4_arsize   = m_axi4.arsize  ;
    assign m_axi4_arburst  = m_axi4.arburst ;
    assign m_axi4_arlock   = m_axi4.arlock  ;
    assign m_axi4_arcache  = m_axi4.arcache ;
    assign m_axi4_arprot   = m_axi4.arprot  ;
    assign m_axi4_arqos    = m_axi4.arqos   ;
    assign m_axi4_arregion = m_axi4.arregion;
    assign m_axi4_arvalid  = m_axi4.arvalid ;
    assign m_axi4.arready  = m_axi4_arready ;
    assign m_axi4.rid      = m_axi4_rid     ;
    assign m_axi4.rdata    = m_axi4_rdata   ;
    assign m_axi4.rresp    = m_axi4_rresp   ;
    assign m_axi4.rlast    = m_axi4_rlast   ;
    assign m_axi4.ruser    = '0             ;
    assign m_axi4.rvalid   = m_axi4_rvalid  ;
    assign m_axi4_rready   = m_axi4.rready  ;
`endif


    // -----------------------------
    //  slave model
    // -----------------------------

    tb_axi4_rslave_checker
            #(
                .ID_WIDTH       (AXI4_ID_WIDTH      ),
                .ADDR_WIDTH     (AXI4_ADDR_WIDTH    ),
                .DATA_SIZE      (AXI4_DATA_SIZE     ),
                .DATA_WIDTH     (AXI4_DATA_WIDTH    ),
                .LEN_WIDTH      (AXI4_LEN_WIDTH     ),
                .ALIGN          (BYPASS_ALIGN ? 31 : AXI4_ALIGN),   // BYPASS_ALIGN 時は境界チェックしない
                .AR_BUSY_RATE   (M_AR_BUSY_RATE     ),
                .R_BUSY_RATE    (M_R_BUSY_RATE      ),
                .R_DELAY_MAX    (M_R_DELAY_MAX      ),
                .SEED           (SEED + 100         )
            )
        u_slave
            (
                .aresetn        (m_aresetn          ),
                .aclk           (m_aclk             ),
                .arid           (m_axi4_arid        ),
                .araddr         (m_axi4_araddr      ),
                .arlen          (m_axi4_arlen       ),
                .arsize         (m_axi4_arsize      ),
                .arburst        (m_axi4_arburst     ),
                .arvalid        (m_axi4_arvalid     ),
                .arready        (m_axi4_arready     ),
                .rid            (m_axi4_rid         ),
                .rdata          (m_axi4_rdata       ),
                .rresp          (m_axi4_rresp       ),
                .rlast          (m_axi4_rlast       ),
                .rvalid         (m_axi4_rvalid      ),
                .rready         (m_axi4_rready      )
            );


    // -----------------------------
    //  stimulus & reference
    // -----------------------------

    typedef struct {
        logic   [AXI4_ADDR_WIDTH-1:0]   addr;
        int                             len;
        logic   [N-1:0]                 first;
        logic   [N-1:0]                 last;
    } line_t;

    line_t          line_r_q    [$];        // R 未受信のライン
    line_t          line_c_q    [$];        // 完了未受信のライン

    int             error_count = 0;
    int             ar_gen      = 0;        // 生成したコマンド数
    int             ar_issued   = 0;        // 受理されたコマンド数
    int             line_total  = 0;        // 受理されたライン数
    int             r_line_done = 0;        // データ受信を終えたライン数
    int             r_beats     = 0;        // 受信したデータ数
    int             c_count     = 0;        // 受け取った完了数
    int             c_frame_end = 0;        // clast[N-1] の数

    int             seed_ar = SEED * 7 + 1;
    int             seed_r  = SEED * 7 + 2;
    int             seed_c  = SEED * 7 + 3;

    function automatic int urand(inout int seed, input int n);
        return int'($unsigned($random(seed)) % n);
    endfunction

    // AR
    always @(posedge s_arclk) begin
        if ( ~s_arresetn ) begin
            s_araddr    <= '0;
            s_arlen_max <= '0;
            s_arstep    <= '0;
            s_arlen     <= '0;
            s_arvalid   <= 1'b0;
        end
        else begin
            if ( s_arvalid && s_arready ) begin
                // ライン単位に展開して期待値キューへ
                for ( int f = 0; f <= int'(s_arlen[2]); f++ ) begin
                    for ( int y = 0; y <= int'(s_arlen[1]); y++ ) begin
                        line_t  ln;
                        ln.addr     = s_araddr + AXI4_ADDR_WIDTH'(f) * s_arstep[2] + AXI4_ADDR_WIDTH'(y) * s_arstep[1];
                        ln.len      = int'(s_arlen[0]);
                        ln.first[0] = 1'b1;
                        ln.last [0] = 1'b1;
                        ln.first[1] = (y == 0);
                        ln.last [1] = (y == int'(s_arlen[1]));
                        ln.first[2] = (y == 0) && (f == 0);
                        ln.last [2] = (y == int'(s_arlen[1])) && (f == int'(s_arlen[2]));
                        line_r_q.push_back(ln);
                        line_c_q.push_back(ln);
                        line_total++;
                    end
                end
                ar_issued++;
            end

            if ( !s_arvalid || s_arready ) begin
                if ( ar_gen < CMD_NUM && urand(seed_ar, 100) < AR_VALID_RATE ) begin
                    int     len0, len1, len2;
                    int     step1, step2;
                    int     addr;
                    localparam int UNIT = (AXI4_STRB_WIDTH > S_RNUM) ? AXI4_STRB_WIDTH / S_RNUM : 1;
                    len0  = urand(seed_ar, LEN0_MAX + 1);
                    len1  = urand(seed_ar, LEN1_MAX + 1);
                    len2  = urand(seed_ar, LEN2_MAX + 1);
                    if ( !ALLOW_UNALIGNED ) begin
                        // ライン長/ステップ/アドレスを M バス幅の倍数に揃える
                        len0  = ((len0 / UNIT) * UNIT) + (UNIT - 1);
                        step1 = ((len0 + 1) * S_RNUM) + urand(seed_ar, 4) * AXI4_STRB_WIDTH;
                        step2 = (len1 + 1) * step1 + urand(seed_ar, 4) * AXI4_STRB_WIDTH;
                        addr  = urand(seed_ar, 1 << ADDR_RANGE_BITS) & ~(AXI4_STRB_WIDTH - 1);
                    end
                    else if ( BYTE_ADDR ) begin
                        step1 = (len0 + 1) * S_RNUM + urand(seed_ar, 64);
                        step2 = (len1 + 1) * step1 + urand(seed_ar, 256);
                        addr  = urand(seed_ar, 1 << ADDR_RANGE_BITS);
                    end
                    else begin
                        step1 = (len0 + 1) * S_RNUM + urand(seed_ar, 8) * S_RNUM;
                        step2 = (len1 + 1) * step1 + urand(seed_ar, 4) * 64;
                        addr  = urand(seed_ar, (1 << ADDR_RANGE_BITS) / S_RNUM) * S_RNUM;
                    end
                    s_araddr    <= AXI4_ADDR_WIDTH'(addr);
                    s_arlen[0]  <= S_ARLEN_WIDTH'(len0);
                    s_arlen[1]  <= S_ARLEN_WIDTH'(len1);
                    s_arlen[2]  <= S_ARLEN_WIDTH'(len2);
                    s_arstep[0] <= S_ARSTEP_WIDTH'(1);
                    s_arstep[1] <= S_ARSTEP_WIDTH'(step1);
                    s_arstep[2] <= S_ARSTEP_WIDTH'(step2);
                    case ( urand(seed_ar, 4) )
                    0:       s_arlen_max <= 8'd3;
                    1:       s_arlen_max <= 8'd15;
                    2:       s_arlen_max <= 8'd63;
                    default: s_arlen_max <= 8'd255;
                    endcase
                    s_arvalid   <= 1'b1;
                    ar_gen++;
                end
                else begin
                    s_arvalid   <= 1'b0;
                end
            end
        end
    end

    // R
    int     r_beat = 0;
    always @(posedge s_rclk) begin
        if ( ~s_rresetn ) begin
            s_rready <= 1'b0;
            r_beat    = 0;
        end
        else begin
            if ( s_rvalid && s_rready ) begin
                if ( line_r_q.size() == 0 ) begin
                    $display("[ERROR] unexpected read data : data=%h", s_rdata);
                    error_count++;
                end
                else begin
                    line_t                  ln;
                    longint                 base;
                    logic [S_RDATA_WIDTH-1:0] exp;
                    logic [N-1:0]           exp_first;
                    logic [N-1:0]           exp_last;
                    ln   = line_r_q[0];
                    base = longint'(ln.addr) + longint'(r_beat) * S_RNUM;
                    for ( int i = 0; i < S_RNUM; i++ ) begin
                        exp[i*8 +: 8] = u_slave.mem_byte(base + i);
                    end
                    exp_first = (r_beat == 0)      ? ln.first : '0;
                    exp_last  = (r_beat == ln.len) ? ln.last  : '0;
                    if ( s_rdata !== exp ) begin
                        if ( error_count < 10 ) begin
                            $display("[ERROR] read data mismatch : line=%0d beat=%0d addr=0x%h exp=%h act=%h", r_line_done, r_beat, base, exp, s_rdata);
                        end
                        error_count++;
                    end
                    if ( CHECK_FLAGS ) begin
                        if ( s_rfirst !== exp_first || s_rlast !== exp_last ) begin
                            if ( error_count < 10 ) begin
                                $display("[ERROR] flag mismatch : line=%0d beat=%0d len=%0d first=%b(exp %b) last=%b(exp %b)",
                                            r_line_done, r_beat, ln.len, s_rfirst, exp_first, s_rlast, exp_last);
                            end
                            error_count++;
                        end
                    end
                    r_beats++;
                    if ( r_beat == ln.len ) begin
                        void'(line_r_q.pop_front());
                        r_beat = 0;
                        r_line_done++;
                    end
                    else begin
                        r_beat++;
                    end
                end
            end
            s_rready <= (urand(seed_r, 100) < R_READY_RATE);
        end
    end

    // C
    always @(posedge s_cclk) begin
        if ( ~s_cresetn ) begin
            s_cready <= 1'b0;
        end
        else begin
            if ( s_cvalid && s_cready ) begin
                if ( CHECK_COMPLETION ) begin
                    if ( line_c_q.size() == 0 ) begin
                        $display("[ERROR] completion overrun : c_count=%0d line_total=%0d", c_count, line_total);
                        error_count++;
                    end
                    else begin
                        line_t ln;
                        ln = line_c_q.pop_front();
                        if ( s_cfirst !== ln.first || s_clast !== ln.last ) begin
                            $display("[ERROR] completion flag mismatch : c=%0d first=%b(exp %b) last=%b(exp %b)", c_count, s_cfirst, ln.first, s_clast, ln.last);
                            error_count++;
                        end
                    end
                end
                c_count++;
                if ( s_clast[N-1] ) c_frame_end++;
            end
            s_cready <= (urand(seed_c, 100) < C_READY_RATE);
        end
    end


    // -----------------------------
    //  judge
    // -----------------------------

    bit completed = 1'b0;

    task automatic finish_test();
        int total;

        if ( CHECK_COMPLETION && (c_count != line_total || c_frame_end != CMD_NUM) ) begin
            $display("[ERROR] completion count mismatch : exp=%0d/%0d act=%0d/%0d", line_total, CMD_NUM, c_count, c_frame_end);
            error_count++;
        end

        total = error_count + u_slave.error_count + (completed ? 0 : 1);
        $display("----------------------------------------");
        $display(" commands       : %0d (lines=%0d)", ar_issued, line_total);
        $display(" completions    : %0d (frame end=%0d)", c_count, c_frame_end);
        $display(" AXI bursts     : %0d (beats=%0d)", u_slave.ar_count, u_slave.r_count);
        $display(" words checked  : %0d", r_beats);
        $display(" completed      : %0d", completed);
        $display(" errors         : tb=%0d slave=%0d", error_count, u_slave.error_count);
        if ( total == 0 ) begin
            $display(" RESULT : PASS");
            $display("----------------------------------------");
            $finish;
        end
        else begin
            $display(" RESULT : FAIL");
            $display("----------------------------------------");
            $fatal(1, "test failed");
        end
    endtask

    initial begin
        int cycles = 0;
        @(posedge m_aresetn);
        while ( !(ar_gen == CMD_NUM && ar_issued == CMD_NUM && r_line_done == line_total && (c_count >= line_total || !CHECK_COMPLETION)) ) begin
            @(posedge m_aclk);
            cycles++;
            if ( error_count > 0 ) begin
                break;
            end
            if ( cycles >= TIMEOUT_CYCLES ) begin
                $display("[ERROR] timeout : ar_issued=%0d r_line_done=%0d/%0d c_count=%0d (hang?)", ar_issued, r_line_done, line_total, c_count);
                error_count++;
                break;
            end
        end

        completed = (error_count == 0 && cycles < TIMEOUT_CYCLES);

        // 余分なデータや完了が来ないことを確認するため少し待つ
        repeat (2000) @(posedge m_aclk);
        finish_test();
    end

endmodule


`default_nettype wire


// end of file

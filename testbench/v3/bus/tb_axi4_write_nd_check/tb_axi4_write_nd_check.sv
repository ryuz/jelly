// ---------------------------------------------------------------------------
//  jelly3_axi4_write_nd self-checking testbench
//  (JELLY_V2 を define すると v2 の jelly2_axi4_write_nd を検査する) (N=3)
//
//   - ランダムな 3次元コマンド(ライン長/ライン数/フレーム数/ステップ)を発行し
//     メモリ内容, B 応答の数と first/last フラグを期待値と比較する
//   - 結果は PASS / FAIL を表示し, FAIL 時は $fatal で終了する
// ---------------------------------------------------------------------------

`timescale 1ns / 1ps
`default_nettype none


module tb_axi4_write_nd_check();

    // -----------------------------
    //  test parameter
    // -----------------------------

    parameter   bit     AWASYNC          = 1;
    parameter   bit     WASYNC           = 1;
    parameter   bit     BASYNC           = 1;
    parameter   real    AW_PERIOD        = 10.0;    // ASYNC=0 の場合は M_PERIOD を使用
    parameter   real    W_PERIOD         = 6.0;
    parameter   real    B_PERIOD         = 10.0;
    parameter   real    M_PERIOD         = 5.0;
    parameter   bit     B_CLK_IS_AW_CLK  = 1;       // s_bclk に s_awclk を使う(DMA と同じ構成)

    parameter   int     CMD_NUM          = 40;
    parameter   int     LEN0_MAX         = 63;      // ライン長(ビート数-1)
    parameter   int     LEN1_MAX         = 7;       // ライン数-1
    parameter   int     LEN2_MAX         = 2;       // フレーム数-1
    parameter   int     AW_VALID_RATE    = 50;      // [%]
    parameter   int     W_VALID_RATE     = 70;
    parameter   int     B_READY_RATE     = 50;
    parameter   int     M_AW_BUSY_RATE   = 20;
    parameter   int     M_W_BUSY_RATE    = 20;
    parameter   int     M_B_BUSY_RATE    = 20;
    parameter   int     M_B_DELAY_MAX    = 8;
    parameter   int     SEED             = 1;
    parameter   int     TIMEOUT_CYCLES   = 2000000;  // m_aclk cycles

    // DUT parameter
    parameter   bit     WDETECTOR_ENABLE = 1;
    parameter   bit     ALLOW_UNALIGNED  = 1;
    parameter   int     BFIFO_PTR_WIDTH  = 4;
    parameter   int     AXI4_DATA_WIDTH  = 128;
    parameter   int     AXI4_ALIGN       = 12;

    localparam  int     N                = 3;
    localparam  int     BYTE_WIDTH       = 8;
    localparam  int     AXI4_ID_WIDTH    = 6;
    localparam  int     AXI4_ADDR_WIDTH  = 32;
    localparam  int     AXI4_DATA_SIZE   = $clog2(AXI4_DATA_WIDTH / BYTE_WIDTH);
    localparam  int     AXI4_STRB_WIDTH  = AXI4_DATA_WIDTH / BYTE_WIDTH;
    localparam  int     AXI4_LEN_WIDTH   = 8;
    localparam  int     AXI4_QOS_WIDTH   = 4;
    localparam  int     S_WDATA_WIDTH    = 32;
    localparam  int     S_WSTRB_WIDTH    = S_WDATA_WIDTH / BYTE_WIDTH;
    localparam  int     S_AWSTEP_WIDTH   = AXI4_ADDR_WIDTH;
    localparam  int     S_AWLEN_WIDTH    = 16;
    localparam  int     CAPACITY_WIDTH   = 16;


    initial begin
        if ( $test$plusargs("dump") ) begin
            $dumpfile("tb_axi4_write_nd_check.vcd");
            $dumpvars(0, tb_axi4_write_nd_check);
        end
    end


    // -----------------------------
    //  reset & clock
    // -----------------------------

    logic   reset = 1'b1;
    initial #1000 reset = 1'b0;

    logic   clk_aw = 1'b1;
    logic   clk_w  = 1'b1;
    logic   clk_b  = 1'b1;
    logic   clk_m  = 1'b1;
    always #(AW_PERIOD/2.0) clk_aw = ~clk_aw;
    always #(W_PERIOD /2.0) clk_w  = ~clk_w;
    always #(B_PERIOD /2.0) clk_b  = ~clk_b;
    always #(M_PERIOD /2.0) clk_m  = ~clk_m;

    logic   m_aclk;
    logic   s_awclk;
    logic   s_wclk;
    logic   s_bclk;
    assign m_aclk  = clk_m;
    assign s_awclk = AWASYNC ? clk_aw : clk_m;
    assign s_wclk  = WASYNC  ? clk_w  : clk_m;
    assign s_bclk  = !BASYNC ? clk_m  : B_CLK_IS_AW_CLK ? s_awclk : clk_b;

    logic   m_aresetn;
    logic   s_awresetn;
    logic   s_wresetn;
    logic   s_bresetn;
    always_ff @(posedge m_aclk ) m_aresetn  <= ~reset;
    always_ff @(posedge s_awclk) s_awresetn <= ~reset;
    always_ff @(posedge s_wclk ) s_wresetn  <= ~reset;
    always_ff @(posedge s_bclk ) s_bresetn  <= ~reset;


    // -----------------------------
    //  DUT
    // -----------------------------

    logic                               endian = 1'b0;

    logic   [AXI4_ADDR_WIDTH-1:0]       s_awaddr;
    logic   [AXI4_LEN_WIDTH-1:0]        s_awlen_max;
    logic   [N-1:0][S_AWSTEP_WIDTH-1:0] s_awstep;
    logic   [N-1:0][S_AWLEN_WIDTH-1:0]  s_awlen;
    logic                               s_awvalid;
    logic                               s_awready;

    logic   [S_WDATA_WIDTH-1:0]         s_wdata;
    logic   [S_WSTRB_WIDTH-1:0]         s_wstrb;
    logic   [N-1:0]                     s_wfirst;
    logic   [N-1:0]                     s_wlast;
    logic                               s_wvalid;
    logic                               s_wready;

    logic   [N-1:0]                     s_bfirst;
    logic   [N-1:0]                     s_blast;
    logic                               s_bvalid;
    logic                               s_bready;

    logic   [AXI4_ID_WIDTH-1:0]         m_axi4_awid;
    logic   [AXI4_ADDR_WIDTH-1:0]       m_axi4_awaddr;
    logic   [AXI4_LEN_WIDTH-1:0]        m_axi4_awlen;
    logic   [2:0]                       m_axi4_awsize;
    logic   [1:0]                       m_axi4_awburst;
    logic   [0:0]                       m_axi4_awlock;
    logic   [3:0]                       m_axi4_awcache;
    logic   [2:0]                       m_axi4_awprot;
    logic   [AXI4_QOS_WIDTH-1:0]        m_axi4_awqos;
    logic   [3:0]                       m_axi4_awregion;
    logic                               m_axi4_awvalid;
    logic                               m_axi4_awready;
    logic   [AXI4_DATA_WIDTH-1:0]       m_axi4_wdata;
    logic   [AXI4_STRB_WIDTH-1:0]       m_axi4_wstrb;
    logic                               m_axi4_wlast;
    logic                               m_axi4_wvalid;
    logic                               m_axi4_wready;
    logic   [AXI4_ID_WIDTH-1:0]         m_axi4_bid;
    logic   [1:0]                       m_axi4_bresp;
    logic                               m_axi4_bvalid;
    logic                               m_axi4_bready;

`ifdef JELLY_V2
    jelly2_axi4_write_nd
            #(
                .N                  (N                  ),
                .AWASYNC            (AWASYNC            ),
                .WASYNC             (WASYNC             ),
                .BASYNC             (BASYNC             ),
                .BYTE_WIDTH         (BYTE_WIDTH         ),
                .BYPASS_GATE        (0                  ),
                .BYPASS_ALIGN       (0                  ),
                .AXI4_ALIGN         (AXI4_ALIGN         ),
                .ALLOW_UNALIGNED    (ALLOW_UNALIGNED    ),
                .WDETECTOR_ENABLE   (WDETECTOR_ENABLE   ),
                .HAS_WSTRB          (0                  ),
                .HAS_WFIRST         (1                  ),
                .HAS_WLAST          (1                  ),
                .AXI4_ID_WIDTH      (AXI4_ID_WIDTH      ),
                .AXI4_ADDR_WIDTH    (AXI4_ADDR_WIDTH    ),
                .AXI4_DATA_SIZE     (AXI4_DATA_SIZE     ),
                .AXI4_DATA_WIDTH    (AXI4_DATA_WIDTH    ),
                .AXI4_STRB_WIDTH    (AXI4_STRB_WIDTH    ),
                .AXI4_LEN_WIDTH     (AXI4_LEN_WIDTH     ),
                .AXI4_QOS_WIDTH     (AXI4_QOS_WIDTH     ),
                .S_WDATA_WIDTH      (S_WDATA_WIDTH      ),
                .S_WSTRB_WIDTH      (S_WSTRB_WIDTH      ),
                .S_AWSTEP_WIDTH     (S_AWSTEP_WIDTH     ),
                .S_AWLEN_WIDTH      (S_AWLEN_WIDTH      ),
                .S_AWLEN_OFFSET     (1'b1               ),
                .CAPACITY_WIDTH     (CAPACITY_WIDTH     ),
                .BFIFO_PTR_WIDTH    (BFIFO_PTR_WIDTH    )
            )
        u_axi4_write_nd
            (
                .endian,

                .s_awresetn,
                .s_awclk,
                .s_awaddr,
                .s_awlen_max,
                .s_awstep,
                .s_awlen,
                .s_awvalid,
                .s_awready,

                .s_wresetn,
                .s_wclk,
                .s_wdata,
                .s_wstrb,
                .s_wfirst,
                .s_wlast,
                .s_wvalid,
                .s_wready,

                .wskip              (1'b0           ),
                .wdetect_first      (3'b010         ),  // video と同じ設定
                .wdetect_last       (3'b001         ),
                .wpadding_en        (1'b0           ),
                .wpadding_data      ('0             ),
                .wpadding_strb      ('0             ),

                .s_bresetn,
                .s_bclk,
                .s_bfirst,
                .s_blast,
                .s_bvalid,
                .s_bready,

                .m_aresetn,
                .m_aclk,
                .m_axi4_awid,
                .m_axi4_awaddr,
                .m_axi4_awlen,
                .m_axi4_awsize,
                .m_axi4_awburst,
                .m_axi4_awlock,
                .m_axi4_awcache,
                .m_axi4_awprot,
                .m_axi4_awqos,
                .m_axi4_awregion,
                .m_axi4_awvalid,
                .m_axi4_awready,
                .m_axi4_wdata,
                .m_axi4_wstrb,
                .m_axi4_wlast,
                .m_axi4_wvalid,
                .m_axi4_wready,
                .m_axi4_bid,
                .m_axi4_bresp,
                .m_axi4_bvalid,
                .m_axi4_bready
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

    jelly3_axi4_write_nd
            #(
                .N                  (N                  ),
                .AWASYNC            (AWASYNC            ),
                .WASYNC             (WASYNC             ),
                .BASYNC             (BASYNC             ),
                .BYTE_BITS          (BYTE_WIDTH         ),
                .BYPASS_GATE        (0                  ),
                .BYPASS_ALIGN       (0                  ),
                .AXI4_ALIGN         (AXI4_ALIGN         ),
                .ALLOW_UNALIGNED    (ALLOW_UNALIGNED    ),
                .WDETECTOR_ENABLE   (WDETECTOR_ENABLE   ),
                .HAS_WSTRB          (0                  ),
                .HAS_WFIRST         (1                  ),
                .HAS_WLAST          (1                  ),
                .ADDR_BITS          (AXI4_ADDR_WIDTH    ),
                .LEN_BITS           (AXI4_LEN_WIDTH     ),
                .S_WDATA_BITS       (S_WDATA_WIDTH      ),
                .S_WSTRB_BITS       (S_WSTRB_WIDTH      ),
                .S_AWSTEP_BITS      (S_AWSTEP_WIDTH     ),
                .S_AWLEN_BITS       (S_AWLEN_WIDTH      ),
                .S_AWLEN_OFFSET     (1'b1               ),
                .CAPACITY_BITS      (CAPACITY_WIDTH     ),
                .BFIFO_PTR_BITS     (BFIFO_PTR_WIDTH    )
            )
        u_axi4_write_nd
            (
                .endian,

                .s_awresetn,
                .s_awclk,
                .s_awaddr,
                .s_awlen_max,
                .s_awstep,
                .s_awlen,
                .s_awvalid,
                .s_awready,

                .s_wresetn,
                .s_wclk,
                .s_wdata,
                .s_wstrb,
                .s_wfirst,
                .s_wlast,
                .s_wvalid,
                .s_wready,

                .wskip              (1'b0           ),
                .wdetect_first      (3'b010         ),  // video と同じ設定
                .wdetect_last       (3'b001         ),
                .wpadding_en        (1'b0           ),
                .wpadding_data      ('0             ),
                .wpadding_strb      ('0             ),

                .s_bresetn,
                .s_bclk,
                .s_bfirst,
                .s_blast,
                .s_bvalid,
                .s_bready,

                .m_axi4             (m_axi4.mw      )
            );

    assign m_axi4_awid     = m_axi4.awid    ;
    assign m_axi4_awaddr   = m_axi4.awaddr  ;
    assign m_axi4_awlen    = m_axi4.awlen   ;
    assign m_axi4_awsize   = m_axi4.awsize  ;
    assign m_axi4_awburst  = m_axi4.awburst ;
    assign m_axi4_awlock   = m_axi4.awlock  ;
    assign m_axi4_awcache  = m_axi4.awcache ;
    assign m_axi4_awprot   = m_axi4.awprot  ;
    assign m_axi4_awqos    = m_axi4.awqos   ;
    assign m_axi4_awregion = m_axi4.awregion;
    assign m_axi4_awvalid  = m_axi4.awvalid ;
    assign m_axi4.awready  = m_axi4_awready ;
    assign m_axi4_wdata    = m_axi4.wdata   ;
    assign m_axi4_wstrb    = m_axi4.wstrb   ;
    assign m_axi4_wlast    = m_axi4.wlast   ;
    assign m_axi4_wvalid   = m_axi4.wvalid  ;
    assign m_axi4.wready   = m_axi4_wready  ;
    assign m_axi4.bid      = m_axi4_bid     ;
    assign m_axi4.bresp    = m_axi4_bresp   ;
    assign m_axi4.buser    = '0             ;
    assign m_axi4.bvalid   = m_axi4_bvalid  ;
    assign m_axi4_bready   = m_axi4.bready  ;


`endif


    // -----------------------------
    //  slave model
    // -----------------------------

    tb_axi4_wslave_checker
            #(
                .ID_WIDTH       (AXI4_ID_WIDTH      ),
                .ADDR_WIDTH     (AXI4_ADDR_WIDTH    ),
                .DATA_SIZE      (AXI4_DATA_SIZE     ),
                .DATA_WIDTH     (AXI4_DATA_WIDTH    ),
                .LEN_WIDTH      (AXI4_LEN_WIDTH     ),
                .ALIGN          (AXI4_ALIGN         ),
                .AW_BUSY_RATE   (M_AW_BUSY_RATE     ),
                .W_BUSY_RATE    (M_W_BUSY_RATE      ),
                .B_BUSY_RATE    (M_B_BUSY_RATE      ),
                .B_DELAY_MAX    (M_B_DELAY_MAX      ),
                .SEED           (SEED + 100         )
            )
        u_slave
            (
                .aresetn        (m_aresetn          ),
                .aclk           (m_aclk             ),
                .awid           (m_axi4_awid        ),
                .awaddr         (m_axi4_awaddr      ),
                .awlen          (m_axi4_awlen       ),
                .awsize         (m_axi4_awsize      ),
                .awburst        (m_axi4_awburst     ),
                .awvalid        (m_axi4_awvalid     ),
                .awready        (m_axi4_awready     ),
                .wdata          (m_axi4_wdata       ),
                .wstrb          (m_axi4_wstrb       ),
                .wlast          (m_axi4_wlast       ),
                .wvalid         (m_axi4_wvalid      ),
                .wready         (m_axi4_wready      ),
                .bid            (m_axi4_bid         ),
                .bresp          (m_axi4_bresp       ),
                .bvalid         (m_axi4_bvalid      ),
                .bready         (m_axi4_bready      )
            );


    // -----------------------------
    //  stimulus & reference
    // -----------------------------

    // 1ライン分の情報
    typedef struct {
        logic   [AXI4_ADDR_WIDTH-1:0]   addr;
        int                             len;        // ビート数-1
        logic   [N-1:0]                 first;
        logic   [N-1:0]                 last;
    } line_t;

    line_t          line_w_q [$];           // W 送出待ちライン
    line_t          line_b_q [$];           // B 待ちライン(期待フラグ)
    logic   [7:0]   exp_mem  [longint];     // 期待メモリ

    int             error_count  = 0;
    int             aw_gen       = 0;
    int             aw_issued    = 0;
    int             line_total   = 0;       // 期待する B 数(=ライン数)
    int             line_w_done  = 0;
    int             b_count      = 0;

    int             seed_aw = SEED * 7 + 1;
    int             seed_w  = SEED * 7 + 2;
    int             seed_b  = SEED * 7 + 3;

    function automatic int urand(inout int seed, input int n);
        return int'($unsigned($random(seed)) % n);
    endfunction

    // AW
    always @(posedge s_awclk) begin
        if ( ~s_awresetn ) begin
            s_awaddr    <= '0;
            s_awlen_max <= '0;
            s_awstep    <= '0;
            s_awlen     <= '0;
            s_awvalid   <= 1'b0;
        end
        else begin
            if ( s_awvalid && s_awready ) begin
                // ライン単位に展開して期待値キューへ
                for ( int f = 0; f <= int'(s_awlen[2]); f++ ) begin
                    for ( int y = 0; y <= int'(s_awlen[1]); y++ ) begin
                        line_t  ln;
                        ln.addr     = s_awaddr + AXI4_ADDR_WIDTH'(f) * s_awstep[2] + AXI4_ADDR_WIDTH'(y) * s_awstep[1];
                        ln.len      = int'(s_awlen[0]);
                        ln.first[0] = 1'b1;
                        ln.last [0] = 1'b1;
                        ln.first[1] = (y == 0);
                        ln.last [1] = (y == int'(s_awlen[1]));
                        ln.first[2] = (y == 0) && (f == 0);
                        ln.last [2] = (y == int'(s_awlen[1])) && (f == int'(s_awlen[2]));
                        line_w_q.push_back(ln);
                        line_b_q.push_back(ln);
                        line_total++;
                    end
                end
                aw_issued++;
            end

            if ( !s_awvalid || s_awready ) begin
                if ( aw_gen < CMD_NUM && urand(seed_aw, 100) < AW_VALID_RATE ) begin
                    int     len0, len1, len2;
                    int     step1, step2;
                    len0  = urand(seed_aw, LEN0_MAX + 1);
                    len1  = urand(seed_aw, LEN1_MAX + 1);
                    len2  = urand(seed_aw, LEN2_MAX + 1);
                    step1 = (len0 + 1) * S_WSTRB_WIDTH + urand(seed_aw, 8) * S_WSTRB_WIDTH;
                    step2 = (len1 + 1) * step1 + urand(seed_aw, 4) * 64;
                    if ( !ALLOW_UNALIGNED ) begin
                        // ライン長/ステップを M バス幅の倍数に揃える
                        localparam int UNIT = (AXI4_STRB_WIDTH > S_WSTRB_WIDTH) ? AXI4_STRB_WIDTH / S_WSTRB_WIDTH : 1;
                        len0  = ((len0 / UNIT) * UNIT) + (UNIT - 1);
                        step1 = ((len0 + 1) * S_WSTRB_WIDTH) + urand(seed_aw, 4) * AXI4_STRB_WIDTH;
                        step2 = (len1 + 1) * step1 + urand(seed_aw, 4) * AXI4_STRB_WIDTH;
                    end
                    s_awaddr    <= ALLOW_UNALIGNED ? (AXI4_ADDR_WIDTH'(urand(seed_aw, 1 << 18)) & ~AXI4_ADDR_WIDTH'(S_WSTRB_WIDTH - 1))
                                                   : (AXI4_ADDR_WIDTH'(urand(seed_aw, 1 << 18)) & ~AXI4_ADDR_WIDTH'(AXI4_STRB_WIDTH - 1));
                    s_awlen[0]  <= S_AWLEN_WIDTH'(len0);
                    s_awlen[1]  <= S_AWLEN_WIDTH'(len1);
                    s_awlen[2]  <= S_AWLEN_WIDTH'(len2);
                    s_awstep[0] <= S_AWSTEP_WIDTH'(1);
                    s_awstep[1] <= S_AWSTEP_WIDTH'(step1);
                    s_awstep[2] <= S_AWSTEP_WIDTH'(step2);
                    case ( urand(seed_aw, 4) )
                    0:       s_awlen_max <= 8'd3;
                    1:       s_awlen_max <= 8'd15;
                    2:       s_awlen_max <= 8'd63;
                    default: s_awlen_max <= 8'd255;
                    endcase
                    s_awvalid   <= 1'b1;
                    aw_gen++;
                end
                else begin
                    s_awvalid   <= 1'b0;
                end
            end
        end
    end

    // W (正しい first/last 付きのストリーム)
    int     w_beat = 0;
    always @(posedge s_wclk) begin
        if ( ~s_wresetn ) begin
            s_wdata  <= '0;
            s_wstrb  <= '0;
            s_wfirst <= '0;
            s_wlast  <= '0;
            s_wvalid <= 1'b0;
            w_beat    = 0;
        end
        else begin
            if ( s_wvalid && s_wready ) begin
                line_t  ln;
                longint base;
                ln   = line_w_q[0];
                base = longint'(ln.addr) + longint'(w_beat) * S_WSTRB_WIDTH;
                for ( int i = 0; i < S_WSTRB_WIDTH; i++ ) begin
                    exp_mem[base + i] = s_wdata[i*8 +: 8];
                end
                if ( w_beat == ln.len ) begin
                    void'(line_w_q.pop_front());
                    w_beat = 0;
                    line_w_done++;
                end
                else begin
                    w_beat++;
                end
            end

            if ( !s_wvalid || s_wready ) begin
                if ( line_w_q.size() > 0 && urand(seed_w, 100) < W_VALID_RATE ) begin
                    line_t  ln;
                    ln = line_w_q[0];
                    s_wdata  <= S_WDATA_WIDTH'($random(seed_w));
                    s_wstrb  <= '1;
                    // video と同様: wfirst[1]=フレーム先頭(tuser), wlast[0]=ライン末尾(tlast)
                    s_wfirst <= {1'b0, (w_beat == 0) && ln.first[1], 1'b0};
                    s_wlast  <= {2'b00, (w_beat == ln.len)};
                    s_wvalid <= 1'b1;
                end
                else begin
                    s_wvalid <= 1'b0;
                end
            end
        end
    end

    // B
    always @(posedge s_bclk) begin
        if ( ~s_bresetn ) begin
            s_bready <= 1'b0;
        end
        else begin
            if ( s_bvalid && s_bready ) begin
                b_count++;
                if ( line_b_q.size() == 0 ) begin
                    $display("[ERROR] unexpected B response : b_count=%0d", b_count);
                    error_count++;
                end
                else begin
                    line_t  ln;
                    ln = line_b_q.pop_front();
                    if ( s_bfirst !== ln.first || s_blast !== ln.last ) begin
                        $display("[ERROR] B flag mismatch (#%0d) : first exp=%b act=%b, last exp=%b act=%b",
                                    b_count, ln.first, s_bfirst, ln.last, s_blast);
                        error_count++;
                    end
                end
            end
            s_bready <= (urand(seed_b, 100) < B_READY_RATE);
        end
    end


    // -----------------------------
    //  judge
    // -----------------------------

    bit completed = 1'b0;

    task automatic finish_test();
        int mem_err = 0;
        int total;

        if ( completed ) foreach ( exp_mem[a] ) begin
            if ( !u_slave.mem.exists(a) || u_slave.mem[a] !== exp_mem[a] ) begin
                if ( mem_err < 10 ) begin
                    $display("[ERROR] memory mismatch : addr=0x%h exp=%h act=%h", a, exp_mem[a], u_slave.mem.exists(a) ? u_slave.mem[a] : 8'hxx);
                end
                mem_err++;
            end
        end
        if ( completed ) foreach ( u_slave.mem[a] ) begin
            if ( !exp_mem.exists(a) ) begin
                if ( mem_err < 10 ) begin
                    $display("[ERROR] unexpected write : addr=0x%h", a);
                end
                mem_err++;
            end
        end

        if ( b_count != line_total ) begin
            $display("[ERROR] B response count mismatch : exp=%0d act=%0d", line_total, b_count);
            error_count++;
        end

        total = error_count + mem_err + u_slave.error_count + (completed ? 0 : 1);
        $display("----------------------------------------");
        $display(" commands       : %0d", aw_issued);
        $display(" lines          : %0d", line_total);
        $display(" B responses    : %0d", b_count);
        $display(" AXI bursts     : %0d (B=%0d)", u_slave.aw_count, u_slave.b_count);
        $display(" bytes checked  : %0d", exp_mem.size());
        $display(" completed      : %0d", completed);
        $display(" errors         : tb=%0d mem=%0d slave=%0d", error_count, mem_err, u_slave.error_count);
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
        while ( !(aw_gen == CMD_NUM && aw_issued == CMD_NUM && line_w_done == line_total && b_count >= line_total) ) begin
            @(posedge m_aclk);
            cycles++;
            if ( error_count > 0 ) begin
                break;
            end
            if ( cycles >= TIMEOUT_CYCLES ) begin
                $display("[ERROR] timeout : aw_issued=%0d lines=%0d w_done=%0d b_count=%0d (hang?)", aw_issued, line_total, line_w_done, b_count);
                error_count++;
                break;
            end
        end
        completed = (error_count == 0 && cycles < TIMEOUT_CYCLES);

        repeat (2000) @(posedge m_aclk);
        finish_test();
    end

endmodule


`default_nettype wire


// end of file

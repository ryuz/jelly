// ---------------------------------------------------------------------------
//  jelly3_axi4_write self-checking testbench
//  (JELLY_V2 を define すると v2 の jelly2_axi4_write を検査する)
//
//   - ランダムなコマンド/データ/ハンドシェイクで書き込みを行い
//     メモリ内容と B 応答数を期待値と比較する
//   - 結果は PASS / FAIL を表示し, FAIL 時は $fatal で終了する
// ---------------------------------------------------------------------------

`timescale 1ns / 1ps
`default_nettype none


module tb_axi4_write_check();

    // -----------------------------
    //  test parameter
    // -----------------------------

    parameter   bit     AWASYNC          = 1;
    parameter   bit     WASYNC           = 1;
    parameter   bit     BASYNC           = 1;
    parameter   real    AW_PERIOD        = 10.0;    // ASYNC=0 の場合は M_PERIOD を使用
    parameter   real    W_PERIOD         = 6.0;
    parameter   real    B_PERIOD         = 7.0;
    parameter   real    M_PERIOD         = 5.0;

    parameter   int     CMD_NUM          = 300;
    parameter   int     CMD_LEN_MAX      = 255;     // S 側の転送ビート数 - 1 の最大値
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
    parameter   int     BFIFO_PTR_WIDTH  = 4;
    parameter   int     MBFIFO_PTR_WIDTH = 4;
    parameter   bit     BYPASS_GATE      = 0;
    parameter   bit     BYPASS_ALIGN     = 0;
    parameter   bit     ALLOW_UNALIGNED  = 1;     // 0 の場合はコマンド長を M バス幅の倍数に制限する
    parameter   int     AXI4_DATA_WIDTH  = 128;
    parameter   int     AXI4_ALIGN       = 12;
    parameter   int     ADDR_RANGE_BITS  = 16;    // ランダムアドレスの範囲

    localparam  int     BYTE_WIDTH       = 8;
    localparam  int     AXI4_ID_WIDTH    = 6;
    localparam  int     AXI4_ADDR_WIDTH  = 32;
    localparam  int     AXI4_DATA_SIZE   = $clog2(AXI4_DATA_WIDTH / BYTE_WIDTH);
    localparam  int     AXI4_STRB_WIDTH  = AXI4_DATA_WIDTH / BYTE_WIDTH;
    localparam  int     AXI4_LEN_WIDTH   = 8;
    localparam  int     AXI4_QOS_WIDTH   = 4;
    localparam  int     S_WDATA_WIDTH    = 32;
    localparam  int     S_WSTRB_WIDTH    = S_WDATA_WIDTH / BYTE_WIDTH;
    localparam  int     S_AWLEN_WIDTH    = 12;
    localparam  int     CAPACITY_WIDTH   = 16;


    initial begin
        if ( $test$plusargs("dump") ) begin
            $dumpfile("tb_axi4_write_check.vcd");
            $dumpvars(0, tb_axi4_write_check);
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
    assign s_bclk  = BASYNC  ? clk_b  : clk_m;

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

    logic                           endian = 1'b0;

    logic   [AXI4_ADDR_WIDTH-1:0]   s_awaddr;
    logic   [S_AWLEN_WIDTH-1:0]     s_awlen;
    logic   [AXI4_LEN_WIDTH-1:0]    s_awlen_max;
    logic                           s_awvalid;
    logic                           s_awready;

    logic   [S_WDATA_WIDTH-1:0]     s_wdata;
    logic   [S_WSTRB_WIDTH-1:0]     s_wstrb;
    logic                           s_wvalid;
    logic                           s_wready;

    logic                           s_bvalid;
    logic                           s_bready;

    logic   [AXI4_ID_WIDTH-1:0]     m_axi4_awid;
    logic   [AXI4_ADDR_WIDTH-1:0]   m_axi4_awaddr;
    logic   [AXI4_LEN_WIDTH-1:0]    m_axi4_awlen;
    logic   [2:0]                   m_axi4_awsize;
    logic   [1:0]                   m_axi4_awburst;
    logic   [0:0]                   m_axi4_awlock;
    logic   [3:0]                   m_axi4_awcache;
    logic   [2:0]                   m_axi4_awprot;
    logic   [AXI4_QOS_WIDTH-1:0]    m_axi4_awqos;
    logic   [3:0]                   m_axi4_awregion;
    logic                           m_axi4_awvalid;
    logic                           m_axi4_awready;
    logic   [AXI4_DATA_WIDTH-1:0]   m_axi4_wdata;
    logic   [AXI4_STRB_WIDTH-1:0]   m_axi4_wstrb;
    logic                           m_axi4_wlast;
    logic                           m_axi4_wvalid;
    logic                           m_axi4_wready;
    logic   [AXI4_ID_WIDTH-1:0]     m_axi4_bid;
    logic   [1:0]                   m_axi4_bresp;
    logic                           m_axi4_bvalid;
    logic                           m_axi4_bready;

`ifdef JELLY_V2
    jelly2_axi4_write
            #(
                .AWASYNC            (AWASYNC            ),
                .WASYNC             (WASYNC             ),
                .BASYNC             (BASYNC             ),
                .BYTE_WIDTH         (BYTE_WIDTH         ),
                .BYPASS_GATE        (BYPASS_GATE        ),
                .BYPASS_ALIGN       (BYPASS_ALIGN       ),
                .ALLOW_UNALIGNED    (ALLOW_UNALIGNED    ),
                .HAS_WSTRB          (1                  ),
                .HAS_WFIRST         (0                  ),
                .HAS_WLAST          (0                  ),
                .AXI4_ID_WIDTH      (AXI4_ID_WIDTH      ),
                .AXI4_ADDR_WIDTH    (AXI4_ADDR_WIDTH    ),
                .AXI4_DATA_SIZE     (AXI4_DATA_SIZE     ),
                .AXI4_DATA_WIDTH    (AXI4_DATA_WIDTH    ),
                .AXI4_STRB_WIDTH    (AXI4_STRB_WIDTH    ),
                .AXI4_LEN_WIDTH     (AXI4_LEN_WIDTH     ),
                .AXI4_QOS_WIDTH     (AXI4_QOS_WIDTH     ),
                .AXI4_ALIGN         (AXI4_ALIGN         ),
                .S_WDATA_WIDTH      (S_WDATA_WIDTH      ),
                .S_WSTRB_WIDTH      (S_WSTRB_WIDTH      ),
                .S_AWLEN_WIDTH      (S_AWLEN_WIDTH      ),
                .S_AWLEN_OFFSET     (1'b1               ),
                .CAPACITY_WIDTH     (CAPACITY_WIDTH     ),
                .BFIFO_PTR_WIDTH    (BFIFO_PTR_WIDTH    ),
                .MBFIFO_PTR_WIDTH   (MBFIFO_PTR_WIDTH   )
            )
        u_axi4_write
            (
                .endian,
                .s_awresetn,
                .s_awclk,
                .s_awaddr,
                .s_awlen,
                .s_awlen_max,
                .s_awvalid,
                .s_awready,
                .s_wresetn,
                .s_wclk,
                .s_wdata,
                .s_wstrb,
                .s_wfirst           (1'b0),
                .s_wlast            (1'b0),
                .s_wvalid,
                .s_wready,
                .s_bresetn,
                .s_bclk,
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

    jelly3_axi4_write
            #(
                .AWASYNC            (AWASYNC            ),
                .WASYNC             (WASYNC             ),
                .BASYNC             (BASYNC             ),
                .BYTE_BITS          (BYTE_WIDTH         ),
                .BYPASS_GATE        (BYPASS_GATE        ),
                .BYPASS_ALIGN       (BYPASS_ALIGN       ),
                .ALLOW_UNALIGNED    (ALLOW_UNALIGNED    ),
                .HAS_WSTRB          (1                  ),
                .HAS_WFIRST         (0                  ),
                .HAS_WLAST          (0                  ),
                .ADDR_BITS          (AXI4_ADDR_WIDTH    ),
                .LEN_BITS           (AXI4_LEN_WIDTH     ),
                .AXI4_ALIGN         (AXI4_ALIGN         ),
                .S_WDATA_BITS       (S_WDATA_WIDTH      ),
                .S_WSTRB_BITS       (S_WSTRB_WIDTH      ),
                .S_AWLEN_BITS       (S_AWLEN_WIDTH      ),
                .S_AWLEN_OFFSET     (1'b1               ),
                .CAPACITY_BITS      (CAPACITY_WIDTH     ),
                .BFIFO_PTR_BITS     (BFIFO_PTR_WIDTH    ),
                .MBFIFO_PTR_BITS    (MBFIFO_PTR_WIDTH   )
            )
        u_axi4_write
            (
                .endian,
                .s_awresetn,
                .s_awclk,
                .s_awaddr,
                .s_awlen,
                .s_awlen_max,
                .s_awvalid,
                .s_awready,
                .s_wresetn,
                .s_wclk,
                .s_wdata,
                .s_wstrb,
                .s_wfirst           (1'b0),
                .s_wlast            (1'b0),
                .s_wvalid,
                .s_wready,
                .s_bresetn,
                .s_bclk,
                .s_bvalid,
                .s_bready,
                .m_axi4             (m_axi4.mw          )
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
                .ALIGN          (BYPASS_ALIGN ? 31 : AXI4_ALIGN),   // BYPASS_ALIGN 時は境界チェックしない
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

    typedef struct {
        logic   [AXI4_ADDR_WIDTH-1:0]   addr;
        int                             len;
    } cmd_t;

    cmd_t           cmd_q   [$];            // AW 受理済みで W 未送出のコマンド
    logic   [7:0]   exp_mem [longint];      // 期待メモリ

    int             error_count = 0;
    int             aw_gen      = 0;        // 生成したコマンド数
    int             aw_issued   = 0;        // 受理されたコマンド数
    int             w_cmd_done  = 0;        // データ送出を終えたコマンド数
    int             b_count     = 0;        // 受け取った B 数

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
            s_awlen     <= '0;
            s_awlen_max <= '0;
            s_awvalid   <= 1'b0;
        end
        else begin
            if ( s_awvalid && s_awready ) begin
                cmd_t cmd;
                cmd.addr = ALLOW_UNALIGNED ? s_awaddr : (s_awaddr & ~AXI4_ADDR_WIDTH'(AXI4_STRB_WIDTH - 1));
                cmd.len  = int'(s_awlen);
                cmd_q.push_back(cmd);
                aw_issued++;
            end

            if ( !s_awvalid || s_awready ) begin
                if ( aw_gen < CMD_NUM && urand(seed_aw, 100) < AW_VALID_RATE ) begin
                    int     sel;
                    int     len;
                    localparam int UNIT = (AXI4_STRB_WIDTH > S_WSTRB_WIDTH) ? AXI4_STRB_WIDTH / S_WSTRB_WIDTH : 1;
                    sel = urand(seed_aw, 4);
                    len = (sel == 0) ? urand(seed_aw, 4) : urand(seed_aw, CMD_LEN_MAX + 1);
                    if ( ALLOW_UNALIGNED ) begin
                        // S バス幅単位のアドレス
                        s_awaddr <= AXI4_ADDR_WIDTH'(urand(seed_aw, 1 << ADDR_RANGE_BITS)) & ~AXI4_ADDR_WIDTH'(S_WSTRB_WIDTH - 1);
                    end
                    else begin
                        s_awaddr <= AXI4_ADDR_WIDTH'(urand(seed_aw, 1 << ADDR_RANGE_BITS));
                        len = ((len / UNIT) * UNIT) + (UNIT - 1);
                        if ( len > CMD_LEN_MAX ) len -= UNIT;
                    end
                    s_awlen     <= S_AWLEN_WIDTH'(len);
                    case ( urand(seed_aw, 6) )
                    0:       s_awlen_max <= 8'd0;
                    1:       s_awlen_max <= 8'd3;
                    2:       s_awlen_max <= 8'd15;
                    3:       s_awlen_max <= 8'd31;
                    4:       s_awlen_max <= 8'd127;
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

    // W
    int     w_beat = 0;
    always @(posedge s_wclk) begin
        if ( ~s_wresetn ) begin
            s_wdata  <= '0;
            s_wstrb  <= '0;
            s_wvalid <= 1'b0;
            w_beat    = 0;
        end
        else begin
            if ( s_wvalid && s_wready ) begin
                cmd_t   cmd;
                longint base;
                cmd  = cmd_q[0];
                base = longint'(cmd.addr) + longint'(w_beat) * S_WSTRB_WIDTH;
                for ( int i = 0; i < S_WSTRB_WIDTH; i++ ) begin
                    if ( s_wstrb[i] ) begin
                        exp_mem[base + i] = s_wdata[i*8 +: 8];
                    end
                end
                if ( w_beat == cmd.len ) begin
                    void'(cmd_q.pop_front());
                    w_beat = 0;
                    w_cmd_done++;
                end
                else begin
                    w_beat++;
                end
            end

            if ( !s_wvalid || s_wready ) begin
                if ( cmd_q.size() > 0 && urand(seed_w, 100) < W_VALID_RATE ) begin
                    s_wdata  <= S_WDATA_WIDTH'($random(seed_w));
                    // ALLOW_UNALIGNED=0 では wstrb は伝搬されない(全バイト有効)仕様
                    s_wstrb  <= ALLOW_UNALIGNED ? S_WSTRB_WIDTH'($random(seed_w)) : '1;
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
                if ( b_count > aw_issued ) begin
                    $display("[ERROR] B response overrun : b_count=%0d aw_issued=%0d (duplicated B?)", b_count, aw_issued);
                    error_count++;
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

        // メモリ比較 (完走時のみ)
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

        if ( b_count != CMD_NUM ) begin
            $display("[ERROR] B response count mismatch : exp=%0d act=%0d", CMD_NUM, b_count);
            error_count++;
        end

        total = error_count + mem_err + u_slave.error_count + (completed ? 0 : 1);
        $display("----------------------------------------");
        $display(" commands       : %0d", aw_issued);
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
        while ( !(aw_gen == CMD_NUM && aw_issued == CMD_NUM && w_cmd_done == CMD_NUM && b_count >= CMD_NUM) ) begin
            @(posedge m_aclk);
            cycles++;
            if ( error_count > 0 ) begin
                break;
            end
            if ( cycles >= TIMEOUT_CYCLES ) begin
                $display("[ERROR] timeout : aw_issued=%0d w_done=%0d b_count=%0d (hang?)", aw_issued, w_cmd_done, b_count);
                error_count++;
                break;
            end
        end

        completed = (error_count == 0 && cycles < TIMEOUT_CYCLES);

        // 余分な B が来ないことを確認するため少し待つ
        repeat (2000) @(posedge m_aclk);
        finish_test();
    end

endmodule


`default_nettype wire


// end of file

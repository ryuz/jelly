// ---------------------------------------------------------------------------
//  AXI4 read slave model with protocol checker (testbench only)
//
//   - ランダムな arready / rvalid 遅延
//   - メモリ内容はアドレスの関数 (mem_byte) で決まる
//   - 境界跨ぎ, arsize/arburst, araddr アライメント, rready 中の信号保持をチェック
//   - 読み出したアドレス範囲を記録する (read_mem)
// ---------------------------------------------------------------------------

`timescale 1ns / 1ps
`default_nettype none


module tb_axi4_rslave_checker
        #(
            parameter   int     ID_WIDTH      = 6,
            parameter   int     ADDR_WIDTH    = 32,
            parameter   int     DATA_SIZE     = 4,
            parameter   int     DATA_WIDTH    = (8 << DATA_SIZE),
            parameter   int     LEN_WIDTH     = 8,
            parameter   int     ALIGN         = 12,
            parameter   int     AR_BUSY_RATE  = 0,      // 0-100 [%]
            parameter   int     R_BUSY_RATE   = 0,
            parameter   int     R_DELAY_MAX   = 0,      // AR 受理から最初の rvalid までの最大遅延
            parameter   int     AR_OUTSTANDING_MAX = 64,  // 受け付ける未完了 AR 数の上限
            parameter   int     SEED          = 1
        )
        (
            input   var logic                       aresetn,
            input   var logic                       aclk,

            input   var logic   [ID_WIDTH-1:0]      arid,
            input   var logic   [ADDR_WIDTH-1:0]    araddr,
            input   var logic   [LEN_WIDTH-1:0]     arlen,
            input   var logic   [2:0]               arsize,
            input   var logic   [1:0]               arburst,
            input   var logic                       arvalid,
            output  var logic                       arready,
            output  var logic   [ID_WIDTH-1:0]      rid,
            output  var logic   [DATA_WIDTH-1:0]    rdata,
            output  var logic   [1:0]               rresp,
            output  var logic                       rlast,
            output  var logic                       rvalid,
            input   var logic                       rready
        );

    localparam int STRB_WIDTH = DATA_WIDTH / 8;

    // メモリ内容 (アドレスの関数)
    function automatic logic [7:0] mem_byte(input longint addr);
        logic [31:0] a;
        a = 32'(addr);
        return 8'(a[7:0] ^ (a[15:8] * 8'd37) ^ (a[23:16] * 8'd101) ^ 8'h5a);
    endfunction

    int             error_count  = 0;
    int             ar_count     = 0;
    int             r_count      = 0;

    // 読み出されたバイト (重複読み出しの確認用)
    int             read_mem     [longint];

    typedef struct {
        logic   [ADDR_WIDTH-1:0]    addr;
        int                         len;
        int                         start;      // 応答開始可能 cycle
    } ar_t;

    ar_t            ar_q    [$];

    int             cycle   = 0;
    int             r_beat  = 0;
    int             seed_ar = SEED * 3 + 0;
    int             seed_r  = SEED * 3 + 1;
    int             seed_d  = SEED * 3 + 2;

    function automatic bit rand_busy(inout int seed, input int rate);
        int r;
        r = $unsigned($random(seed)) % 100;
        return r < rate;
    endfunction

    assign rid   = '0;
    assign rresp = 2'b00;

    // R のペイロードを生成
    function automatic logic [DATA_WIDTH-1:0] make_rdata(input ar_t ar, input int beat);
        logic   [DATA_WIDTH-1:0]    d;
        longint                     base;
        base = longint'(ar.addr) + (longint'(beat) << DATA_SIZE);
        for ( int i = 0; i < STRB_WIDTH; i++ ) begin
            d[i*8 +: 8] = mem_byte(base + i);
        end
        return d;
    endfunction

    logic   [DATA_WIDTH-1:0]    hold_rdata;
    logic                       hold_rlast;

    always @(posedge aclk) begin
        if ( ~aresetn ) begin
            arready <= 1'b0;
            rvalid  <= 1'b0;
            rdata   <= '0;
            rlast   <= 1'b0;
            ar_q.delete();
            r_beat = 0;
        end
        else begin
            cycle++;

            // ---- AR
            if ( arvalid && arready ) begin
                ar_t    ar;
                longint bytes;
                ar.addr  = araddr;
                ar.len   = int'(arlen);
                ar.start = cycle + 1 + (R_DELAY_MAX > 0 ? ($unsigned($random(seed_d)) % (R_DELAY_MAX + 1)) : 0);
                bytes    = longint'(ar.len + 1) << DATA_SIZE;
                if ( arsize != 3'(DATA_SIZE) ) begin
                    $display("[ERROR] [axi4_rslave] arsize error : %0d", arsize);
                    error_count++;
                end
                if ( arburst != 2'b01 ) begin
                    $display("[ERROR] [axi4_rslave] arburst error : %0d", arburst);
                    error_count++;
                end
                if ( (longint'(araddr) & ((1 << DATA_SIZE) - 1)) != 0 ) begin
                    $display("[ERROR] [axi4_rslave] unaligned araddr : addr=0x%h", araddr);
                    error_count++;
                end
                if ( (longint'(araddr) & ((1 << ALIGN) - 1)) + bytes > (1 << ALIGN) ) begin
                    $display("[ERROR] [axi4_rslave] %0d-byte boundary crossing : addr=0x%h len=%0d", (1 << ALIGN), araddr, arlen);
                    error_count++;
                end
                for ( longint i = 0; i < bytes; i++ ) begin
                    longint a;
                    a = longint'(araddr) + i;
                    if ( read_mem.exists(a) ) read_mem[a]++;
                    else                      read_mem[a] = 1;
                end
                ar_q.push_back(ar);
                ar_count++;
            end
            arready <= !rand_busy(seed_ar, AR_BUSY_RATE) && (ar_q.size() < AR_OUTSTANDING_MAX - 1);

            // ---- R
            if ( rvalid && !rready ) begin
                // 保持の確認
                if ( rdata !== hold_rdata || rlast !== hold_rlast ) begin
                    $display("[ERROR] [axi4_rslave] internal : R payload changed while stalled");
                    error_count++;
                end
            end
            if ( rvalid && rready ) begin
                r_count++;
                if ( r_beat == ar_q[0].len ) begin
                    void'(ar_q.pop_front());
                    r_beat = 0;
                end
                else begin
                    r_beat++;
                end
            end
            if ( !rvalid || rready ) begin
                if ( ar_q.size() > 0 && ar_q[0].start <= cycle && !rand_busy(seed_r, R_BUSY_RATE) ) begin
                    rvalid     <= 1'b1;
                    rdata      <= make_rdata(ar_q[0], r_beat);
                    rlast      <= (r_beat == ar_q[0].len);
                    hold_rdata <= make_rdata(ar_q[0], r_beat);
                    hold_rlast <= (r_beat == ar_q[0].len);
                end
                else begin
                    rvalid     <= 1'b0;
                end
            end
        end
    end

endmodule


`default_nettype wire


// end of file

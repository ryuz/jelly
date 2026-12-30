// ---------------------------------------------------------------------------
//  AXI4 write slave model with protocol checker (testbench only)
//
//   - ランダムな awready / wready / bvalid 遅延
//   - バイト単位のメモリ (連想配列) へ書き込み
//   - 4K 境界跨ぎ, awsize/awburst, wlast 位置, B の順序 をチェック
// ---------------------------------------------------------------------------

`timescale 1ns / 1ps
`default_nettype none


module tb_axi4_wslave_checker
        #(
            parameter   int     ID_WIDTH      = 6,
            parameter   int     ADDR_WIDTH    = 32,
            parameter   int     DATA_SIZE     = 4,
            parameter   int     DATA_WIDTH    = (8 << DATA_SIZE),
            parameter   int     STRB_WIDTH    = DATA_WIDTH / 8,
            parameter   int     LEN_WIDTH     = 8,
            parameter   int     ALIGN         = 12,
            parameter   int     AW_BUSY_RATE  = 0,      // 0-100 [%]
            parameter   int     W_BUSY_RATE   = 0,
            parameter   int     B_BUSY_RATE   = 0,
            parameter   int     B_DELAY_MAX   = 0,      // wlast から bvalid までの最大遅延
            parameter   int     SEED          = 1
        )
        (
            input   var logic                       aresetn,
            input   var logic                       aclk,

            input   var logic   [ID_WIDTH-1:0]      awid,
            input   var logic   [ADDR_WIDTH-1:0]    awaddr,
            input   var logic   [LEN_WIDTH-1:0]     awlen,
            input   var logic   [2:0]               awsize,
            input   var logic   [1:0]               awburst,
            input   var logic                       awvalid,
            output  var logic                       awready,
            input   var logic   [DATA_WIDTH-1:0]    wdata,
            input   var logic   [STRB_WIDTH-1:0]    wstrb,
            input   var logic                       wlast,
            input   var logic                       wvalid,
            output  var logic                       wready,
            output  var logic   [ID_WIDTH-1:0]      bid,
            output  var logic   [1:0]               bresp,
            output  var logic                       bvalid,
            input   var logic                       bready
        );

    // memory (byte address)
    logic   [7:0]   mem     [longint];

    int             error_count  = 0;
    int             aw_count     = 0;
    int             w_count      = 0;
    int             b_count      = 0;

    typedef struct {
        logic   [ADDR_WIDTH-1:0]    addr;
        int                         len;
    } aw_t;

    aw_t            aw_q    [$];
    int             b_q     [$];    // 発行予定時刻(cycle)

    int             cycle   = 0;
    int             w_beat  = 0;
    int             seed_aw = SEED * 3 + 0;
    int             seed_w  = SEED * 3 + 1;
    int             seed_b  = SEED * 3 + 2;

    function automatic bit rand_busy(inout int seed, input int rate);
        int r;
        r = $unsigned($random(seed)) % 100;
        return r < rate;
    endfunction

    assign bid   = '0;
    assign bresp = 2'b00;

    always @(posedge aclk) begin
        if ( ~aresetn ) begin
            awready <= 1'b0;
            wready  <= 1'b0;
            bvalid  <= 1'b0;
            aw_q.delete();
            b_q.delete();
            w_beat = 0;
        end
        else begin
            cycle++;

            // ---- AW
            if ( awvalid && awready ) begin
                aw_t    aw;
                longint bytes;
                aw.addr = awaddr;
                aw.len  = int'(awlen);
                bytes   = longint'(aw.len + 1) << DATA_SIZE;
                if ( awsize != 3'(DATA_SIZE) ) begin
                    $display("[ERROR] [axi4_wslave] awsize error : %0d", awsize);
                    error_count++;
                end
                if ( awburst != 2'b01 ) begin
                    $display("[ERROR] [axi4_wslave] awburst error : %0d", awburst);
                    error_count++;
                end
                if ( (longint'(awaddr) & ((1 << ALIGN) - 1)) + bytes > (1 << ALIGN) ) begin
                    $display("[ERROR] [axi4_wslave] %0d-byte boundary crossing : addr=0x%h len=%0d", (1 << ALIGN), awaddr, awlen);
                    error_count++;
                end
                aw_q.push_back(aw);
                aw_count++;
            end
            awready <= !rand_busy(seed_aw, AW_BUSY_RATE);

            // ---- W
            if ( wvalid && wready ) begin
                aw_t    aw;
                longint base;
                aw   = aw_q[0];
                base = longint'(aw.addr & ~ADDR_WIDTH'((1 << DATA_SIZE) - 1)) + (longint'(w_beat) << DATA_SIZE);
                for ( int i = 0; i < STRB_WIDTH; i++ ) begin
                    if ( wstrb[i] ) begin
                        mem[base + i] = wdata[i*8 +: 8];
                    end
                end
                if ( wlast != (w_beat == aw.len) ) begin
                    $display("[ERROR] [axi4_wslave] wlast error : beat=%0d len=%0d wlast=%b", w_beat, aw.len, wlast);
                    error_count++;
                end
                w_count++;
                if ( w_beat == aw.len ) begin
                    void'(aw_q.pop_front());
                    w_beat = 0;
                    b_q.push_back(cycle + 1 + (B_DELAY_MAX > 0 ? ($unsigned($random(seed_b)) % (B_DELAY_MAX + 1)) : 0));
                end
                else begin
                    w_beat++;
                end
            end
            // AW を受けたバーストのみ W を受け付ける
            wready <= (aw_q.size() > 0 || (awvalid && awready)) && !rand_busy(seed_w, W_BUSY_RATE);

            // ---- B
            if ( bvalid && bready ) begin
                void'(b_q.pop_front());
                b_count++;
            end
            if ( !bvalid || bready ) begin
                if ( b_q.size() > 0 && b_q[0] <= cycle ) begin
                    bvalid <= !rand_busy(seed_b, B_BUSY_RATE);
                end
                else begin
                    bvalid <= 1'b0;
                end
            end
        end
    end

endmodule


`default_nettype wire


// end of file

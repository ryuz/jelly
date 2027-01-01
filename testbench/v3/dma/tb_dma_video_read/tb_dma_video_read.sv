// ---------------------------------------------------------------------------
//  jelly3_dma_video_read self-checking testbench
//
//   AXI4 スレーブのメモリ内容はアドレスの関数 (mem_byte) で決まるので,
//   DMA が出力する映像ストリームの画素値と tuser/tlast を期待値と比較する.
//
//   test1 : oneshot 1フレーム
//   test2 : oneshot 3フレーム (F_SIZE=2, FRAME_STEP, 非アラインアドレス + offset)
//   test3 : 連続モードで数フレーム読み出した後に停止
//   test4a: auto_addr (buffer_request/buffer_addr) で oneshot
//   test4b: auto_addr と同時に offset を変更
//   test5 : フレーム完了で IRQ_STATUS が立ち, out_irq は IRQ_ENABLE でマスクされる
//
//   結果は PASS / FAIL を表示し, FAIL 時は $fatal で終了する
// ---------------------------------------------------------------------------

`timescale 1ns / 1ps
`default_nettype none


module tb_dma_video_read();

    // -----------------------------
    //  test parameter
    // -----------------------------

    parameter   bit     AXI4L_ASYNC     = 1;
    parameter   bit     AXI4S_ASYNC     = 1;
    parameter   real    AXI4L_PERIOD    = 10.0;
    parameter   real    AXI4S_PERIOD    = 7.0;     // AXI4S_ASYNC=0 の場合は M_PERIOD を使用
    parameter   real    M_PERIOD        = 4.0;

    parameter   int     IMG_WIDTH       = 61;
    parameter   int     IMG_HEIGHT      = 13;
    parameter   int     PIXEL_BYTES     = 4;
    parameter   int     SINK_READY_RATE = 80;       // [%]
    parameter   int     M_AR_BUSY_RATE  = 20;
    parameter   int     M_R_BUSY_RATE   = 20;
    parameter   int     M_R_DELAY_MAX   = 8;
    parameter   int     ARLEN_MAX       = 15;
    parameter   int     SEED            = 1;
    parameter   int     TIMEOUT_US      = 2000;
    parameter   int     AXI4_DATA_BITS  = 128;
    parameter   int     AXI4_ALIGN      = 12;      // 2^AXI4_ALIGN バイト境界

    localparam  int     ADDR_BITS       = 32;
    localparam  int     AXI4L_DATA_BITS = 64;


    initial begin
        if ( $test$plusargs("dump") ) begin
            $dumpfile("tb_dma_video_read.vcd");
            $dumpvars(0, tb_dma_video_read);
        end
    end


    // -----------------------------
    //  reset & clock
    // -----------------------------

    logic   reset = 1'b1;
    initial #1000 reset = 1'b0;

    logic   clk_l = 1'b1;
    logic   clk_s = 1'b1;
    logic   clk_m = 1'b1;
    always #(AXI4L_PERIOD/2.0) clk_l = ~clk_l;
    always #(AXI4S_PERIOD/2.0) clk_s = ~clk_s;
    always #(M_PERIOD    /2.0) clk_m = ~clk_m;

    logic   axi4l_aclk;
    logic   axi4s_aclk;
    logic   axi4_aclk;
    assign axi4_aclk  = clk_m;
    assign axi4l_aclk = AXI4L_ASYNC ? clk_l : clk_m;
    assign axi4s_aclk = AXI4S_ASYNC ? clk_s : clk_m;

    logic   axi4l_aresetn;
    logic   axi4s_aresetn;
    logic   axi4_aresetn;
    always_ff @(posedge axi4l_aclk) axi4l_aresetn <= ~reset;
    always_ff @(posedge axi4s_aclk) axi4s_aresetn <= ~reset;
    always_ff @(posedge axi4_aclk ) axi4_aresetn  <= ~reset;


    // -----------------------------
    //  DUT
    // -----------------------------

    jelly3_axi4s_if
            #(
                .USE_USER       (1                  ),
                .USER_BITS      (1                  ),
                .DATA_BITS      (PIXEL_BYTES*8      )
            )
        axi4s
            (
                .aresetn        (axi4s_aresetn      ),
                .aclk           (axi4s_aclk         ),
                .aclken         (1'b1               )
            );

    jelly3_axi4_if
            #(
                .ADDR_BITS      (ADDR_BITS          ),
                .DATA_BITS      (AXI4_DATA_BITS     )
            )
        axi4
            (
                .aresetn        (axi4_aresetn       ),
                .aclk           (axi4_aclk          ),
                .aclken         (1'b1               )
            );

    jelly3_axi4l_if
            #(
                .ADDR_BITS      (32                 ),
                .DATA_BITS      (AXI4L_DATA_BITS    )
            )
        axi4l
            (
                .aresetn        (axi4l_aresetn      ),
                .aclk           (axi4l_aclk         ),
                .aclken         (1'b1               )
            );

    logic   [0:0]               out_irq;
    logic                       buffer_request;
    logic                       buffer_release;
    logic   [ADDR_BITS-1:0]     buffer_addr;

    jelly3_dma_video_read
            #(
                .AXI4L_ASYNC            (AXI4L_ASYNC        ),
                .REGADR_BITS            (8                  ),
                .AXI4S_ASYNC            (AXI4S_ASYNC        ),
                .ADDR_BITS              (ADDR_BITS          ),
                .INDEX_BITS             (8                  ),
                .SIZE_OFFSET            (1'b1               ),
                .H_SIZE_BITS            (12                 ),
                .V_SIZE_BITS            (12                 ),
                .F_SIZE_BITS            (8                  ),
                .LINE_STEP_BITS         (16                 ),
                .FRAME_STEP_BITS        (32                 ),
                .AXI4_ALIGN             (AXI4_ALIGN         ),
                .ALLOW_UNALIGNED        (1                  )
            )
        u_dma_video_read
            (
                .endian                 (1'b0               ),
                .m_axi4s                (axi4s.m            ),
                .m_axi4                 (axi4.mr            ),
                .s_axi4l                (axi4l.s            ),
                .out_irq                (out_irq            ),
                .buffer_request         (buffer_request     ),
                .buffer_release         (buffer_release     ),
                .buffer_addr            (buffer_addr        )
            );


    // -----------------------------
    //  AXI4 slave model
    // -----------------------------

    tb_axi4_rslave_checker
            #(
                .ID_WIDTH       (axi4.ID_BITS               ),
                .ADDR_WIDTH     (ADDR_BITS                  ),
                .DATA_SIZE      ($clog2(AXI4_DATA_BITS/8)   ),
                .DATA_WIDTH     (AXI4_DATA_BITS             ),
                .LEN_WIDTH      (axi4.LEN_BITS              ),
                .ALIGN          (AXI4_ALIGN                 ),
                .AR_BUSY_RATE   (M_AR_BUSY_RATE             ),
                .R_BUSY_RATE    (M_R_BUSY_RATE              ),
                .R_DELAY_MAX    (M_R_DELAY_MAX              ),
                .SEED           (SEED + 100                 )
            )
        u_slave
            (
                .aresetn        (axi4.aresetn       ),
                .aclk           (axi4.aclk          ),
                .arid           (axi4.arid          ),
                .araddr         (axi4.araddr        ),
                .arlen          (axi4.arlen         ),
                .arsize         (axi4.arsize        ),
                .arburst        (axi4.arburst       ),
                .arvalid        (axi4.arvalid       ),
                .arready        (axi4.arready       ),
                .rid            (axi4.rid           ),
                .rdata          (axi4.rdata         ),
                .rresp          (axi4.rresp         ),
                .rlast          (axi4.rlast         ),
                .rvalid         (axi4.rvalid        ),
                .rready         (axi4.rready        )
            );
    assign axi4.ruser = '0;


    // -----------------------------
    //  video sink & checker
    // -----------------------------

    int             error_count = 0;

    // 期待するフレームの先頭アドレス (テストシーケンスが設定)
    longint         exp_base [$];
    int             line_step;

    int             sink_x      = 0;
    int             sink_y      = 0;
    int             sink_frames = 0;    // 受信完了したフレーム数
    int             sink_pixels = 0;
    longint         sink_base;
    int             seed_sink   = SEED * 7 + 1;

    function automatic logic [PIXEL_BYTES*8-1:0] exp_pixel(longint base, int x, int y);
        logic [PIXEL_BYTES*8-1:0] v;
        longint a;
        a = base + longint'(y) * line_step + longint'(x) * PIXEL_BYTES;
        for ( int i = 0; i < PIXEL_BYTES; i++ ) v[i*8 +: 8] = u_slave.mem_byte(a + i);
        return v;
    endfunction

    always @(posedge axi4s_aclk) begin
        if ( ~axi4s_aresetn ) begin
            axi4s.tready <= 1'b0;
        end
        else begin
            if ( axi4s.tvalid && axi4s.tready ) begin
                if ( sink_x == 0 && sink_y == 0 ) begin
                    if ( exp_base.size() == 0 ) begin
                        $display("[ERROR] unexpected frame");
                        error_count++;
                        sink_base = 0;
                    end
                    else begin
                        sink_base = exp_base.pop_front();
                    end
                end
                if ( axi4s.tuser[0] !== (sink_x == 0 && sink_y == 0) || axi4s.tlast !== (sink_x == IMG_WIDTH - 1) ) begin
                    if ( error_count < 10 ) $display("[ERROR] flag mismatch : frame=%0d (%0d,%0d) tuser=%b tlast=%b", sink_frames, sink_x, sink_y, axi4s.tuser[0], axi4s.tlast);
                    error_count++;
                end
                if ( axi4s.tdata !== exp_pixel(sink_base, sink_x, sink_y) ) begin
                    if ( error_count < 10 ) $display("[ERROR] pixel mismatch : frame=%0d (%0d,%0d) exp=%h act=%h", sink_frames, sink_x, sink_y, exp_pixel(sink_base, sink_x, sink_y), axi4s.tdata);
                    error_count++;
                end
                sink_pixels++;
                sink_x++;
                if ( sink_x >= IMG_WIDTH ) begin
                    sink_x = 0;
                    sink_y++;
                    if ( sink_y >= IMG_HEIGHT ) begin
                        sink_y = 0;
                        sink_frames++;
                    end
                end
            end
            axi4s.tready <= ($unsigned($random(seed_sink)) % 100 < SINK_READY_RATE);
        end
    end


    // -----------------------------
    //  buffer manager (auto_addr)
    // -----------------------------

    localparam  logic   [ADDR_BITS-1:0]     BUFFER_ADDR = 32'h0080_0004;

    int     buffer_request_count = 0;
    assign buffer_addr = BUFFER_ADDR;
    always @(posedge axi4l_aclk) begin
        if ( axi4l_aresetn ) begin
            if ( buffer_request ) buffer_request_count++;
        end
    end


    // -----------------------------
    //  register access
    // -----------------------------

    localparam type axi4l_data_t = logic [axi4l.DATA_BITS-1:0];

    localparam  int REG_CORE_ID         = 'h00;
    localparam  int REG_CORE_CONFIG     = 'h03;
    localparam  int REG_CTL_CONTROL     = 'h04;
    localparam  int REG_CTL_STATUS      = 'h05;
    localparam  int REG_CTL_INDEX       = 'h07;
    localparam  int REG_IRQ_ENABLE      = 'h08;
    localparam  int REG_IRQ_STATUS      = 'h09;
    localparam  int REG_IRQ_CLR         = 'h0a;
    localparam  int REG_PARAM_ARADDR    = 'h10;
    localparam  int REG_PARAM_AROFFSET  = 'h18;
    localparam  int REG_PARAM_ARLEN_MAX = 'h1c;
    localparam  int REG_PARAM_H_SIZE    = 'h20;
    localparam  int REG_PARAM_V_SIZE    = 'h24;
    localparam  int REG_PARAM_LINE_STEP = 'h25;
    localparam  int REG_PARAM_F_SIZE    = 'h28;
    localparam  int REG_PARAM_FRM_STEP  = 'h29;
    localparam  int REG_SHADOW_ARADDR   = 'h90;
    localparam  int REG_SHADOW_AROFFSET = 'h98;

    jelly3_axi4l_accessor
            #(
                .RAND_RATE_AW   (0),
                .RAND_RATE_W    (0),
                .RAND_RATE_B    (0),
                .RAND_RATE_AR   (0),
                .RAND_RATE_R    (0)
            )
        u_axi4l_accessor
            (
                .m_axi4l        (axi4l.m)
            );

    task automatic reg_write(input int idx, input longint data);
        u_axi4l_accessor.write_reg('0, idx, axi4l_data_t'(data), '1);
    endtask

    task automatic reg_read(input int idx, output axi4l_data_t data);
        u_axi4l_accessor.read_reg('0, idx, data);
    endtask


    // -----------------------------
    //  test utility
    // -----------------------------

    // status が 0 になるまで待つ
    task automatic wait_idle(string name, int timeout_us);
        axi4l_data_t    status;
        realtime        t0;
        t0 = $realtime;
        do begin
            #1000;
            reg_read(REG_CTL_STATUS, status);
            if ( $realtime - t0 > timeout_us * 1000.0 ) begin
                $display("[ERROR] %s : timeout (DMA does not finish)", name);
                error_count++;
                finish_test();
            end
        end while ( status[0] != 1'b0 );
    endtask

    // 現在の転送に入るまで待つ
    task automatic wait_busy(string name);
        axi4l_data_t    status;
        int             n = 0;
        do begin
            reg_read(REG_CTL_STATUS, status);
            n++;
            if ( n > 1000 ) begin
                $display("[ERROR] %s : DMA does not start", name);
                error_count++;
                finish_test();
            end
        end while ( status[0] != 1'b1 );
    endtask

    // 期待フレームを全て受信し終えるまで待つ
    task automatic wait_sink(string name, int timeout_us);
        realtime t0;
        t0 = $realtime;
        while ( exp_base.size() > 0 || sink_x != 0 || sink_y != 0 ) begin
            #1000;
            if ( $realtime - t0 > timeout_us * 1000.0 ) begin
                $display("[ERROR] %s : stream timeout (remain frames=%0d x=%0d y=%0d)", name, exp_base.size(), sink_x, sink_y);
                error_count++;
                finish_test();
            end
        end
        // 余分な出力がないこと
        #5000;
        if ( sink_x != 0 || sink_y != 0 ) begin
            $display("[ERROR] %s : extra pixels (x=%0d y=%0d)", name, sink_x, sink_y);
            error_count++;
        end
    endtask

    task automatic check_frames(string name, int exp);
        if ( sink_frames != exp ) begin
            $display("[ERROR] %s : frames exp=%0d act=%0d", name, exp, sink_frames);
            error_count++;
        end
        $display("[check] %s : frames=%0d errors=%0d", name, sink_frames, error_count);
    endtask

    task automatic check_irq(string name, logic exp_status, logic exp_irq);
        axi4l_data_t    status;
        reg_read(REG_IRQ_STATUS, status);
        if ( status[0] !== exp_status || out_irq !== exp_irq ) begin
            $display("[ERROR] %s : irq_status=%b out_irq=%b (expected %b %b)", name, status[0], out_irq, exp_status, exp_irq);
            error_count++;
        end
    endtask

    task automatic finish_test();
        $display("----------------------------------------");
        $display(" AXI bursts     : %0d (beats=%0d)", u_slave.ar_count, u_slave.r_count);
        $display(" pixels checked : %0d", sink_pixels);
        $display(" errors         : tb=%0d slave=%0d", error_count, u_slave.error_count);
        if ( error_count == 0 && u_slave.error_count == 0 ) begin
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


    // -----------------------------
    //  test sequence
    // -----------------------------

    localparam  int     LINE_STEP  = IMG_WIDTH * PIXEL_BYTES + 36;
    localparam  int     FRAME_STEP = IMG_HEIGHT * LINE_STEP + 4096 + 20;

    initial begin
        axi4l_data_t    rdata;

        line_step = LINE_STEP;

        @(posedge axi4l_aresetn);
        #10000;

        reg_read(REG_CORE_ID, rdata);
        if ( rdata[31:0] != 32'h527a_0120 ) begin
            $display("[ERROR] CORE_ID mismatch : %h", rdata);
            error_count++;
        end
        reg_read(REG_CORE_CONFIG, rdata);
        if ( rdata[31:0] != 3 ) begin
            $display("[ERROR] CORE_CONFIG mismatch : %h", rdata);
            error_count++;
        end

        // 共通設定
        reg_write(REG_PARAM_ARLEN_MAX, ARLEN_MAX);
        reg_write(REG_PARAM_H_SIZE,    IMG_WIDTH  - 1);
        reg_write(REG_PARAM_V_SIZE,    IMG_HEIGHT - 1);
        reg_write(REG_PARAM_LINE_STEP, LINE_STEP);
        reg_write(REG_PARAM_FRM_STEP,  FRAME_STEP);


        // ---- test1 : oneshot 1 frame
        $display("==== test1 : oneshot 1 frame");
        sink_frames = 0;
        exp_base.push_back(32'h0010_0000);
        reg_write(REG_PARAM_ARADDR,   32'h0010_0000);
        reg_write(REG_PARAM_AROFFSET, 0);
        reg_write(REG_PARAM_F_SIZE,   0);
        reg_write(REG_CTL_CONTROL,    4'b0111);     // oneshot + update + enable
        wait_busy("test1");
        wait_idle("test1", TIMEOUT_US);
        reg_read(REG_CTL_CONTROL, rdata);
        if ( rdata[0] != 1'b0 ) begin
            $display("[ERROR] test1 : enable bit not cleared by oneshot");
            error_count++;
        end
        wait_sink("test1", TIMEOUT_US);
        check_frames("test1", 1);


        // ---- test2 : oneshot 3 frames (unaligned address + offset)
        $display("==== test2 : oneshot 3 frames");
        sink_frames = 0;
        for ( int f = 0; f < 3; f++ ) exp_base.push_back(32'h0020_0004 + 32'h0ff8 + f*FRAME_STEP);
        reg_write(REG_PARAM_ARADDR,   32'h0020_0004);
        reg_write(REG_PARAM_AROFFSET, 32'h0000_0ff8);
        reg_write(REG_PARAM_F_SIZE,   2);
        reg_write(REG_CTL_CONTROL,    4'b0111);
        wait_busy("test2");
        wait_idle("test2", TIMEOUT_US);
        reg_read(REG_SHADOW_AROFFSET, rdata);
        if ( rdata[31:0] != 32'h0ff8 ) begin
            $display("[ERROR] test2 : shadow offset mismatch : %h", rdata);
            error_count++;
        end
        wait_sink("test2", TIMEOUT_US);
        check_frames("test2", 3);


        // ---- test3 : continuous mode
        $display("==== test3 : continuous");
        sink_frames = 0;
        reg_write(REG_PARAM_ARADDR,   32'h0030_0000);
        reg_write(REG_PARAM_AROFFSET, 0);
        reg_write(REG_PARAM_F_SIZE,   0);
        for ( int f = 0; f < 64; f++ ) exp_base.push_back(32'h0030_0000);
        reg_write(REG_CTL_CONTROL,    4'b0011);     // update + enable
        while ( sink_frames < 3 ) #1000;
        reg_write(REG_CTL_CONTROL,    4'b0000);     // stop
        wait_idle("test3", TIMEOUT_US);
        // 停止までに発行したフレームを受信し終えるのを待つ
        begin
            int n;
            do begin
                n = sink_pixels;
                #20000;
            end while ( n != sink_pixels );
        end
        if ( sink_x != 0 || sink_y != 0 ) begin
            $display("[ERROR] test3 : stopped in the middle of a frame (x=%0d y=%0d)", sink_x, sink_y);
            error_count++;
        end
        if ( sink_frames < 3 ) begin
            $display("[ERROR] test3 : frames=%0d", sink_frames);
            error_count++;
        end
        $display("[check] test3 : frames=%0d errors=%0d", sink_frames, error_count);
        exp_base.delete();


        // ---- test4a : auto address (buffer_request), オフセット変更なし
        $display("==== test4a : auto address");
        sink_frames = 0;
        buffer_request_count = 0;
        exp_base.push_back(BUFFER_ADDR);            // test3 で設定した offset=0
        reg_write(REG_CTL_CONTROL,    4'b1111);     // auto_addr + oneshot + update + enable
        wait_busy("test4a");
        wait_idle("test4a", TIMEOUT_US);
        wait_sink("test4a", TIMEOUT_US);
        check_frames("test4a", 1);
        if ( buffer_request_count != 1 ) begin
            $display("[ERROR] test4a : buffer_request count exp=1 act=%0d", buffer_request_count);
            error_count++;
        end
        reg_read(REG_SHADOW_ARADDR, rdata);
        if ( rdata[31:0] != BUFFER_ADDR ) begin
            $display("[ERROR] test4a : shadow addr mismatch : %h", rdata);
            error_count++;
        end

        // ---- test4b : auto address + 同時にオフセット変更
        $display("==== test4b : auto address with offset update");
        sink_frames = 0;
        exp_base.push_back(BUFFER_ADDR + 32'h0104);
        reg_write(REG_PARAM_AROFFSET, 32'h0000_0104);
        reg_write(REG_CTL_CONTROL,    4'b1111);
        wait_busy("test4b");
        wait_idle("test4b", TIMEOUT_US);
        wait_sink("test4b", TIMEOUT_US);
        check_frames("test4b", 1);

        // ---- test5 : frame end IRQ
        $display("==== test5 : irq");
        begin
            // IRQ_ENABLE=0 : status は立つが out_irq は出ない
            sink_frames = 0;
            reg_write(REG_IRQ_ENABLE, 0);
            reg_write(REG_IRQ_CLR,    1);
            reg_write(REG_PARAM_ARADDR,   32'h0010_0000);
            reg_write(REG_PARAM_AROFFSET, 0);
            reg_write(REG_PARAM_F_SIZE,   0);
            check_irq("test5-0 before", 1'b0, 1'b0);
            exp_base.push_back(32'h0010_0000);
            reg_write(REG_CTL_CONTROL,    4'b0111);     // oneshot + update + enable
            wait_busy("test5-0");
            check_irq("test5-0 busy  ", 1'b0, 1'b0);
            wait_idle("test5-0", TIMEOUT_US);
            check_irq("test5-0 done  ", 1'b1, 1'b0);
            wait_sink("test5-0", TIMEOUT_US);

            // IRQ_ENABLE=1 : out_irq が出る
            reg_write(REG_IRQ_ENABLE, 1);
            check_irq("test5-1 enable", 1'b1, 1'b1);
            reg_write(REG_IRQ_CLR,    1);
            check_irq("test5-1 clear ", 1'b0, 1'b0);
            exp_base.push_back(32'h0010_0000);
            reg_write(REG_CTL_CONTROL,    4'b0111);
            wait_busy("test5-1");
            wait_idle("test5-1", TIMEOUT_US);
            check_irq("test5-1 done  ", 1'b1, 1'b1);
            reg_write(REG_IRQ_CLR,    1);
            check_irq("test5-1 clear ", 1'b0, 1'b0);
            wait_sink("test5-1", TIMEOUT_US);
            check_frames("test5", 2);
        end

        #10000;
        finish_test();
    end

    // 全体タイムアウト
    initial begin
        #(TIMEOUT_US * 1000.0 * 10);
        $display("[ERROR] global timeout");
        error_count++;
        finish_test();
    end

endmodule


`default_nettype wire


// end of file

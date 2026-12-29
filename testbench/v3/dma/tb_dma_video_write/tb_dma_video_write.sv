// ---------------------------------------------------------------------------
//  jelly3_dma_video_write self-checking testbench
//
//   映像ソースの画素値に {frame[7:0], y[11:0], x[11:0]} を埋め込み,
//   DMA 完了後のメモリ内容を検査する.
//
//   test1 : oneshot 1フレーム
//   test2 : oneshot 3フレーム (F_SIZE=2, FRAME_STEP)
//   test3 : 連続モードで数フレーム取り込んだ後に停止
//   test4a: auto_addr (buffer_request/buffer_addr) で oneshot
//   test4b: auto_addr と同時に offset を変更 (TEST_OFFSET_UPDATE=1 時のみ)
//   test5 : フレーム完了で IRQ_STATUS が立ち, out_irq は IRQ_ENABLE でマスクされる
//
//   結果は PASS / FAIL を表示し, FAIL 時は $fatal で終了する
// ---------------------------------------------------------------------------

`timescale 1ns / 1ps
`default_nettype none


module tb_dma_video_write();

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
    parameter   int     H_BLANK         = 8;
    parameter   int     V_BLANK         = 30;
    parameter   int     SRC_VALID_RATE  = 80;       // [%]
    parameter   int     M_AW_BUSY_RATE  = 20;
    parameter   int     M_W_BUSY_RATE   = 20;
    parameter   int     M_B_BUSY_RATE   = 20;
    parameter   int     M_B_DELAY_MAX   = 8;
    parameter   int     AWLEN_MAX       = 15;
    parameter   int     SEED            = 1;
    parameter   bit     TEST_OFFSET_UPDATE = 0;    // レビュー指摘 #4 の再現テストを行う
    parameter   int     TIMEOUT_US      = 2000;
    parameter   int     AXI4_DATA_BITS  = 128;
    parameter   int     AXI4_ALIGN      = 12;      // 2^AXI4_ALIGN バイト境界

    localparam  int     ADDR_BITS       = 32;
    localparam  int     AXI4L_DATA_BITS = 64;
    localparam  int     PIXEL_BYTES     = 4;


    initial begin
        if ( $test$plusargs("dump") ) begin
            $dumpfile("tb_dma_video_write.vcd");
            $dumpvars(0, tb_dma_video_write);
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

    jelly3_dma_video_write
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
                .INIT_DETECT_FIRST      (3'b010             ),
                .INIT_DETECT_LAST       (3'b001             ),
                .INIT_PADDING_EN        (1'b1               ),
                .AXI4_ALIGN             (AXI4_ALIGN         ),
                .ALLOW_UNALIGNED        (1                  )
            )
        u_dma_video_write
            (
                .endian                 (1'b0               ),
                .s_axi4s                (axi4s.s            ),
                .m_axi4                 (axi4.mw            ),
                .s_axi4l                (axi4l.s            ),
                .out_irq                (out_irq            ),
                .buffer_request         (buffer_request     ),
                .buffer_release         (buffer_release     ),
                .buffer_addr            (buffer_addr        )
            );


    // -----------------------------
    //  AXI4 slave model
    // -----------------------------

    tb_axi4_wslave_checker
            #(
                .ID_WIDTH       (axi4.ID_BITS               ),
                .ADDR_WIDTH     (ADDR_BITS                  ),
                .DATA_SIZE      ($clog2(AXI4_DATA_BITS/8)   ),
                .DATA_WIDTH     (AXI4_DATA_BITS             ),
                .LEN_WIDTH      (axi4.LEN_BITS              ),
                .ALIGN          (AXI4_ALIGN                 ),
                .AW_BUSY_RATE   (M_AW_BUSY_RATE             ),
                .W_BUSY_RATE    (M_W_BUSY_RATE              ),
                .B_BUSY_RATE    (M_B_BUSY_RATE              ),
                .B_DELAY_MAX    (M_B_DELAY_MAX              ),
                .SEED           (SEED + 100                 )
            )
        u_slave
            (
                .aresetn        (axi4.aresetn       ),
                .aclk           (axi4.aclk          ),
                .awid           (axi4.awid          ),
                .awaddr         (axi4.awaddr        ),
                .awlen          (axi4.awlen         ),
                .awsize         (axi4.awsize        ),
                .awburst        (axi4.awburst       ),
                .awvalid        (axi4.awvalid       ),
                .awready        (axi4.awready       ),
                .wdata          (axi4.wdata         ),
                .wstrb          (axi4.wstrb         ),
                .wlast          (axi4.wlast         ),
                .wvalid         (axi4.wvalid        ),
                .wready         (axi4.wready        ),
                .bid            (axi4.bid           ),
                .bresp          (axi4.bresp         ),
                .bvalid         (axi4.bvalid        ),
                .bready         (axi4.bready        )
            );
    assign axi4.buser = '0;


    // -----------------------------
    //  video source
    // -----------------------------

    int     src_frame = 0;
    int     src_x     = 0;
    int     src_y     = 0;
    int     src_blank = 0;
    int     seed_src  = SEED * 7 + 1;

    always @(posedge axi4s_aclk) begin
        if ( ~axi4s_aresetn ) begin
            axi4s.tdata  <= '0;
            axi4s.tuser  <= '0;
            axi4s.tlast  <= 1'b0;
            axi4s.tvalid <= 1'b0;
            src_frame = 0;
            src_x     = 0;
            src_y     = 0;
            src_blank = 0;
        end
        else begin
            if ( axi4s.tvalid && axi4s.tready ) begin
                // 次の画素へ
                src_x++;
                if ( src_x >= IMG_WIDTH ) begin
                    src_x = 0;
                    src_y++;
                    src_blank = H_BLANK;
                    if ( src_y >= IMG_HEIGHT ) begin
                        src_y = 0;
                        src_frame++;
                        src_blank = V_BLANK;
                    end
                end
            end

            if ( !axi4s.tvalid || axi4s.tready ) begin
                if ( src_blank > 0 ) begin
                    src_blank--;
                    axi4s.tvalid <= 1'b0;
                end
                else if ( $unsigned($random(seed_src)) % 100 < SRC_VALID_RATE ) begin
                    axi4s.tdata  <= {8'(src_frame), 12'(src_y), 12'(src_x)};
                    axi4s.tuser  <= 1'((src_x == 0) && (src_y == 0));
                    axi4s.tlast  <= (src_x == IMG_WIDTH - 1);
                    axi4s.tvalid <= 1'b1;
                end
                else begin
                    axi4s.tvalid <= 1'b0;
                end
            end
        end
    end


    // -----------------------------
    //  buffer manager (auto_addr)
    // -----------------------------

    localparam  logic   [ADDR_BITS-1:0]     BUFFER_ADDR = 32'h0080_0000;

    int     buffer_request_count = 0;
    int     buffer_release_count = 0;
    assign buffer_addr = BUFFER_ADDR;
    always @(posedge axi4l_aclk) begin
        if ( axi4l_aresetn ) begin
            if ( buffer_request ) buffer_request_count++;
        end
    end


    // -----------------------------
    //  register access
    // -----------------------------

    localparam type axi4l_addr_t = logic [axi4l.ADDR_BITS-1:0];
    localparam type axi4l_data_t = logic [axi4l.DATA_BITS-1:0];
    localparam type axi4l_strb_t = logic [axi4l.STRB_BITS-1:0];

    localparam  int REG_CORE_ID         = 'h00;
    localparam  int REG_CTL_CONTROL     = 'h04;
    localparam  int REG_CTL_STATUS      = 'h05;
    localparam  int REG_CTL_INDEX       = 'h07;
    localparam  int REG_IRQ_ENABLE      = 'h08;
    localparam  int REG_IRQ_STATUS      = 'h09;
    localparam  int REG_IRQ_CLR         = 'h0a;
    localparam  int REG_PARAM_AWADDR    = 'h10;
    localparam  int REG_PARAM_AWOFFSET  = 'h18;
    localparam  int REG_PARAM_AWLEN_MAX = 'h1c;
    localparam  int REG_PARAM_H_SIZE    = 'h20;
    localparam  int REG_PARAM_V_SIZE    = 'h24;
    localparam  int REG_PARAM_LINE_STEP = 'h25;
    localparam  int REG_PARAM_F_SIZE    = 'h28;
    localparam  int REG_PARAM_FRM_STEP  = 'h29;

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
    //  checker
    // -----------------------------

    int     error_count = 0;

    // メモリから1画素を読む(未書き込みバイトがあれば 'x)
    function automatic logic [31:0] mem_read32(longint addr);
        logic [31:0] v;
        for ( int i = 0; i < 4; i++ ) begin
            v[i*8 +: 8] = u_slave.mem.exists(addr + i) ? u_slave.mem[addr + i] : 8'hxx;
        end
        return v;
    endfunction

    // 1フレーム分を検査し, フレーム番号を返す
    function automatic int check_frame(string name, longint base, int line_step, int expect_frame);
        int err   = 0;
        int frame = -1;
        for ( int y = 0; y < IMG_HEIGHT; y++ ) begin
            for ( int x = 0; x < IMG_WIDTH; x++ ) begin
                logic [31:0] v;
                v = mem_read32(base + longint'(y) * line_step + longint'(x) * PIXEL_BYTES);
                if ( $isunknown(v) ) begin
                    if ( err < 5 ) $display("[ERROR] %s : pixel (%0d,%0d) not written", name, x, y);
                    err++;
                    continue;
                end
                if ( frame < 0 ) begin
                    frame = int'(v[31:24]);
                    if ( expect_frame >= 0 && frame != (expect_frame & 8'hff) ) begin
                        $display("[ERROR] %s : frame number exp=%0d act=%0d", name, expect_frame & 8'hff, frame);
                        err++;
                    end
                end
                if ( v != {8'(frame), 12'(y), 12'(x)} ) begin
                    if ( err < 5 ) $display("[ERROR] %s : pixel (%0d,%0d) exp=%h act=%h", name, x, y, {8'(frame), 12'(y), 12'(x)}, v);
                    err++;
                end
            end
        end
        error_count += err;
        $display("[check] %s : frame=%0d errors=%0d", name, frame, err);
        return frame;
    endfunction

    // 書き込まれたバイト数の検査(領域外への書き込み検出)
    task automatic check_mem_size(string name, int frames);
        int exp = frames * IMG_WIDTH * IMG_HEIGHT * PIXEL_BYTES;
        if ( u_slave.mem.size() != exp ) begin
            $display("[ERROR] %s : written bytes exp=%0d act=%0d", name, exp, u_slave.mem.size());
            error_count++;
        end
    endtask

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
        $display(" AXI bursts     : %0d (B=%0d)", u_slave.aw_count, u_slave.b_count);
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
        int             f0, f1, f2;

        @(posedge axi4l_aresetn);
        #10000;

        reg_read(REG_CORE_ID, rdata);
        if ( rdata[31:0] != 32'h527a_0110 ) begin
            $display("[ERROR] CORE_ID mismatch : %h", rdata);
            error_count++;
        end

        // 共通設定
        reg_write(REG_PARAM_AWLEN_MAX, AWLEN_MAX);
        reg_write(REG_PARAM_H_SIZE,    IMG_WIDTH  - 1);
        reg_write(REG_PARAM_V_SIZE,    IMG_HEIGHT - 1);
        reg_write(REG_PARAM_LINE_STEP, LINE_STEP);
        reg_write(REG_PARAM_FRM_STEP,  FRAME_STEP);


        // ---- test1 : oneshot 1 frame
        $display("==== test1 : oneshot 1 frame");
        u_slave.mem.delete();
        reg_write(REG_PARAM_AWADDR,   32'h0010_0000);
        reg_write(REG_PARAM_AWOFFSET, 0);
        reg_write(REG_PARAM_F_SIZE,   0);
        reg_write(REG_CTL_CONTROL,    4'b0111);     // oneshot + update + enable
        wait_busy("test1");
        wait_idle("test1", TIMEOUT_US);
        reg_read(REG_CTL_CONTROL, rdata);
        if ( rdata[0] != 1'b0 ) begin
            $display("[ERROR] test1 : enable bit not cleared by oneshot");
            error_count++;
        end
        void'(check_frame("test1", 32'h0010_0000, LINE_STEP, -1));
        check_mem_size("test1", 1);


        // ---- test2 : oneshot 3 frames (unaligned address + offset)
        $display("==== test2 : oneshot 3 frames");
        u_slave.mem.delete();
        reg_write(REG_PARAM_AWADDR,   32'h0020_0004);
        reg_write(REG_PARAM_AWOFFSET, 32'h0000_0ff8);
        reg_write(REG_PARAM_F_SIZE,   2);
        reg_write(REG_CTL_CONTROL,    4'b0111);
        wait_busy("test2");
        wait_idle("test2", TIMEOUT_US);
        f0 = check_frame("test2-0", 32'h0020_0004 + 32'h0ff8 + 0*FRAME_STEP, LINE_STEP, -1);
        f1 = check_frame("test2-1", 32'h0020_0004 + 32'h0ff8 + 1*FRAME_STEP, LINE_STEP, f0 + 1);
        f2 = check_frame("test2-2", 32'h0020_0004 + 32'h0ff8 + 2*FRAME_STEP, LINE_STEP, f0 + 2);
        check_mem_size("test2", 3);


        // ---- test3 : continuous mode
        $display("==== test3 : continuous");
        u_slave.mem.delete();
        reg_write(REG_PARAM_AWADDR,   32'h0030_0000);
        reg_write(REG_PARAM_AWOFFSET, 0);
        reg_write(REG_PARAM_F_SIZE,   0);
        reg_write(REG_CTL_CONTROL,    4'b0011);     // update + enable
        begin
            axi4l_data_t idx0, idx;
            int          n = 0;
            reg_read(REG_CTL_INDEX, idx0);
            // update を毎回立て直して index の進みでフレーム数を数える
            while ( n < 3 ) begin
                reg_write(REG_CTL_CONTROL, 4'b0011);
                do begin
                    #2000;
                    reg_read(REG_CTL_INDEX, idx);
                end while ( idx[7:0] == idx0[7:0] );
                idx0 = idx;
                n++;
            end
        end
        reg_write(REG_CTL_CONTROL, 4'b0000);        // stop
        wait_idle("test3", TIMEOUT_US);
        void'(check_frame("test3", 32'h0030_0000, LINE_STEP, -1));
        check_mem_size("test3", 1);


        // ---- test4a : auto address (buffer_request), オフセット変更なし
        $display("==== test4a : auto address");
        u_slave.mem.delete();
        buffer_request_count = 0;
        reg_write(REG_CTL_CONTROL,    4'b1111);     // auto_addr + oneshot + update + enable
        wait_busy("test4a");
        wait_idle("test4a", TIMEOUT_US);
        void'(check_frame("test4a", BUFFER_ADDR, LINE_STEP, -1));   // test3 で設定した offset=0
        check_mem_size("test4a", 1);
        if ( buffer_request_count != 1 ) begin
            $display("[ERROR] test4a : buffer_request count exp=1 act=%0d", buffer_request_count);
            error_count++;
        end

        // ---- test4b : auto address + 同時にオフセット変更 (レビュー指摘 #4)
        if ( TEST_OFFSET_UPDATE ) begin
            $display("==== test4b : auto address with offset update");
            u_slave.mem.delete();
            reg_write(REG_PARAM_AWOFFSET, 32'h0000_0100);
            reg_write(REG_CTL_CONTROL,    4'b1111);
            wait_busy("test4b");
            wait_idle("test4b", TIMEOUT_US);
            void'(check_frame("test4b", BUFFER_ADDR + 32'h0100, LINE_STEP, -1));
            check_mem_size("test4b", 1);
        end

        // ---- test5 : frame end IRQ
        $display("==== test5 : irq");
        begin
            // IRQ_ENABLE=0 : status は立つが out_irq は出ない
            u_slave.mem.delete();
            reg_write(REG_IRQ_ENABLE, 0);
            reg_write(REG_IRQ_CLR,    1);
            reg_write(REG_PARAM_AWADDR,   32'h0010_0000);
            reg_write(REG_PARAM_AWOFFSET, 0);
            reg_write(REG_PARAM_F_SIZE,   0);
            check_irq("test5-0 before", 1'b0, 1'b0);
            reg_write(REG_CTL_CONTROL,    4'b0111);     // oneshot + update + enable
            wait_busy("test5-0");
            check_irq("test5-0 busy  ", 1'b0, 1'b0);
            wait_idle("test5-0", TIMEOUT_US);
            check_irq("test5-0 done  ", 1'b1, 1'b0);
            void'(check_frame("test5-0", 32'h0010_0000, LINE_STEP, -1));

            // IRQ_ENABLE=1 : out_irq が出る
            reg_write(REG_IRQ_ENABLE, 1);
            check_irq("test5-1 enable", 1'b1, 1'b1);
            reg_write(REG_IRQ_CLR,    1);
            check_irq("test5-1 clear ", 1'b0, 1'b0);
            reg_write(REG_CTL_CONTROL,    4'b0111);
            wait_busy("test5-1");
            wait_idle("test5-1", TIMEOUT_US);
            check_irq("test5-1 done  ", 1'b1, 1'b1);
            reg_write(REG_IRQ_CLR,    1);
            check_irq("test5-1 clear ", 1'b0, 1'b0);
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

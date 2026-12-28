
`timescale 1ns / 1ps
`default_nettype none


module tb_main
        #(
            parameter   bit     ASYNC     = 0       ,
            parameter   real    UART_RATE = 10.0    ,
            parameter   bit     ACLKEN_RAND = 0         // jelly3_axi4l_if のチェッカは aclken 非対応なので、1 にする場合は __SIMULATION__ を定義しないこと
        )
        (
            output  var logic   done
        );

    localparam  int     DIVIDER  = 3;
    localparam  real    BIT_TIME = UART_RATE * 8 * (DIVIDER + 1);

    localparam  bit [31:0]  ADR_DATA    = 32'h0;
    localparam  bit [31:0]  ADR_STATUS  = 32'h4;
    localparam  bit [31:0]  ADR_DIVIDER = 32'h8;

    int     errors = 0;

    logic   aresetn = 1'b0;
    logic   aclk    = 1'b0;
    logic   aclken  = 1'b1;
    logic   uart_clk_gen = 1'b0;
    logic   uart_clk;
    initial forever #5.0             aclk         = ~aclk;
    initial forever #(UART_RATE/2.0) uart_clk_gen = ~uart_clk_gen;
    assign uart_clk = ASYNC ? uart_clk_gen : aclk;
    always_ff @(posedge aclk) aclken <= !ACLKEN_RAND || ($urandom_range(3) != 0);

    jelly3_axi4l_if
            #(
                .ADDR_BITS  (32),
                .DATA_BITS  (32)
            )
        axi4l
            (
                .aresetn    (aresetn),
                .aclk       (aclk   ),
                .aclken     (aclken )
            );

    logic   uart_tx;
    logic   uart_rx;
    logic   loopback = 1'b1;
    logic   ext_rx   = 1'b1;
    logic   irq_rx;
    logic   irq_tx;
    assign uart_rx = loopback ? uart_tx : ext_rx;

    jelly3_uart
            #(
                .ASYNC          (ASYNC          ),
                .DIVIDER_BITS   (8              ),
                .INIT_DIVIDER   (8'(DIVIDER)    )
            )
        u_uart
            (
                .uart_reset     (~aresetn       ),
                .uart_clk       (uart_clk       ),
                .uart_tx        (uart_tx        ),
                .uart_rx        (uart_rx        ),
                .s_axi4l        (axi4l.s        ),
                .irq_rx         (irq_rx         ),
                .irq_tx         (irq_tx         )
            );

    int     frame_errors = 0;
    int     overruns     = 0;
    always_ff @(posedge aclk) begin
        if ( aresetn ) begin
            if ( u_uart.rx_frame_error ) frame_errors <= frame_errors + 1;
            if ( u_uart.rx_overrun     ) overruns     <= overruns     + 1;
        end
    end


    task check(input string name, input int value, input int expected);
        $display("[ASYNC=%0d] %-24s : %0d (expected %0d) %s", ASYNC, name, value, expected, value == expected ? "OK" : "NG");
        if ( value != expected ) errors++;
    endtask

    task reg_write(input logic [31:0] addr, input logic [31:0] data);
        @(posedge aclk);
        axi4l.awaddr  <= addr;
        axi4l.awvalid <= 1'b1;
        axi4l.wdata   <= data;
        axi4l.wstrb   <= '1;
        axi4l.wvalid  <= 1'b1;
        do @(posedge aclk); while ( !(aclken && axi4l.awready && axi4l.wready) );
        axi4l.awvalid <= 1'b0;
        axi4l.wvalid  <= 1'b0;
        repeat ( $urandom_range(3) ) @(posedge aclk);
        axi4l.bready  <= 1'b1;
        do @(posedge aclk); while ( !(aclken && axi4l.bvalid) );
        axi4l.bready  <= 1'b0;
    endtask

    task reg_read(input logic [31:0] addr, output logic [31:0] data);
        @(posedge aclk);
        axi4l.araddr  <= addr;
        axi4l.arvalid <= 1'b1;
        do @(posedge aclk); while ( !(aclken && axi4l.arready) );
        axi4l.arvalid <= 1'b0;
        repeat ( $urandom_range(3) ) @(posedge aclk);
        axi4l.rready  <= 1'b1;
        do @(posedge aclk); while ( !(aclken && axi4l.rvalid) );
        data = axi4l.rdata;
        axi4l.rready  <= 1'b0;
    endtask

    // 外部からの1フレーム送信
    task send_frame(input logic [7:0] data, input logic stop, input real scale);
        ext_rx = 1'b0;
        #(BIT_TIME * scale);
        for ( int i = 0; i < 8; i++ ) begin
            ext_rx = data[i];
            #(BIT_TIME * scale);
        end
        ext_rx = stop;
        #(BIT_TIME * scale);
        ext_rx = 1'b1;
    endtask

    // 受信済みデータを first からの連番と比較しながら全て読み出す
    task drain(input int first, output int count, output int mismatch);
        logic   [31:0]  data;
        count    = 0;
        mismatch = 0;
        forever begin
            reg_read(ADR_STATUS, data);
            if ( !data[0] ) break;
            reg_read(ADR_DATA, data);
            if ( data[7:0] != 8'(first + count) ) mismatch++;
            count++;
        end
    endtask

    logic   [31:0]  rdata;
    logic   [7:0]   queue [$];
    logic   [7:0]   data;
    int             sent, received, mismatch, count;
    realtime        t;
    logic           clear_hit;

    initial begin
        done = 1'b0;
        axi4l.awaddr  = '0;
        axi4l.awprot  = '0;
        axi4l.awvalid = 1'b0;
        axi4l.wdata   = '0;
        axi4l.wstrb   = '0;
        axi4l.wvalid  = 1'b0;
        axi4l.bready  = 1'b0;
        axi4l.araddr  = '0;
        axi4l.arprot  = '0;
        axi4l.arvalid = 1'b0;
        axi4l.rready  = 1'b0;
        repeat ( 20 ) @(posedge aclk);
        aresetn <= 1'b1;
        repeat ( 20 ) @(posedge aclk);

        reg_read(ADR_DIVIDER, rdata);
        check("divider init", int'(rdata), DIVIDER);
        reg_read(ADR_STATUS, rdata);
        check("status init", int'(rdata), 2);
        check("irq_tx init", int'(irq_tx), 1);

        // ランダムデータのループバック
        sent     = 0;
        received = 0;
        mismatch = 0;
        while ( received < 300 ) begin
            reg_read(ADR_STATUS, rdata);
            if ( rdata[0] ) begin
                reg_read(ADR_DATA, rdata);
                data = queue.pop_front();
                if ( rdata[7:0] != data ) mismatch++;
                received++;
            end
            else if ( rdata[1] && sent < 300 ) begin
                data = 8'($urandom);
                queue.push_back(data);
                reg_write(ADR_DATA, 32'(data));
                sent++;
            end
        end
        check("loopback mismatch", mismatch, 0);
        check("loopback frame_error", frame_errors, 0);
        check("loopback overrun", overruns, 0);
        #(BIT_TIME * 20);

        // 受信FIFO溢れ (FIFO 16 + 出力段 1)
        for ( int i = 0; i < 40; ) begin
            reg_read(ADR_STATUS, rdata);
            if ( rdata[1] ) begin
                reg_write(ADR_DATA, 32'(i));
                i++;
            end
        end
        #(BIT_TIME * 12 * 20);
        check("overrun irq_rx", int'(irq_rx), 1);
        drain(0, count, mismatch);
        check("overrun received", count, 17);
        check("overrun mismatch", mismatch, 0);
        check("overrun count", overruns, 23);
        reg_read(ADR_STATUS, rdata);
        check("overrun status", int'(rdata), 'ha);
        reg_read(ADR_STATUS, rdata);
        check("overrun status hold", int'(rdata), 'ha);
        reg_write(ADR_STATUS, 32'h7);
        reg_read(ADR_STATUS, rdata);
        check("overrun other bit write", int'(rdata), 'ha);
        reg_write(ADR_STATUS, 32'h8);
        reg_read(ADR_STATUS, rdata);
        check("overrun status clear", int'(rdata), 'h2);

        // ストップビット1bitの連続受信とボーレート誤差
        loopback = 1'b0;
        #(BIT_TIME * 20);
        for ( int i = 0; i < 16; i++ ) send_frame(8'(i + 8'h50), 1'b1, 1.00);
        #(BIT_TIME * 2);
        drain('h50, count, mismatch);
        check("8N1 received", count, 16);
        check("8N1 mismatch", mismatch, 0);
        for ( int i = 0; i < 16; i++ ) send_frame(8'(i + 8'h50), 1'b1, 0.97);
        #(BIT_TIME * 2);
        drain('h50, count, mismatch);
        check("baud +3% received", count, 16);
        check("baud +3% mismatch", mismatch, 0);
        for ( int i = 0; i < 16; i++ ) send_frame(8'(i + 8'h50), 1'b1, 1.03);
        #(BIT_TIME * 2);
        drain('h50, count, mismatch);
        check("baud -3% received", count, 16);
        check("baud -3% mismatch", mismatch, 0);
        check("8N1 frame_error", frame_errors, 0);

        // 短いLowパルスは無視
        ext_rx = 1'b0;
        #(BIT_TIME * 0.2);
        ext_rx = 1'b1;
        #(BIT_TIME * 15);
        drain(0, count, mismatch);
        check("glitch received", count, 0);
        check("glitch frame_error", frame_errors, 0);

        // ストップビット異常は破棄し、次のフレームは受信できる
        send_frame(8'h12, 1'b0, 1.0);
        #(BIT_TIME * 2);
        send_frame(8'h34, 1'b1, 1.0);
        #(BIT_TIME * 2);
        drain('h34, count, mismatch);
        check("bad stop received", count, 1);
        check("bad stop mismatch", mismatch, 0);
        check("bad stop frame_error", frame_errors, 1);
        reg_read(ADR_STATUS, rdata);
        check("bad stop status", int'(rdata), 'h6);
        reg_write(ADR_STATUS, 32'hb);
        reg_read(ADR_STATUS, rdata);
        check("bad stop other bit write", int'(rdata), 'h6);
        reg_write(ADR_STATUS, 32'h4);
        reg_read(ADR_STATUS, rdata);
        check("bad stop status clear", int'(rdata), 'h2);

        // break は何フレーム分続いてもエラー1回
        ext_rx = 1'b0;
        #(BIT_TIME * 50);
        ext_rx = 1'b1;
        #(BIT_TIME * 2);
        send_frame(8'h56, 1'b1, 1.0);
        #(BIT_TIME * 2);
        drain('h56, count, mismatch);
        check("break received", count, 1);
        check("break mismatch", mismatch, 0);
        check("break frame_error", frame_errors, 2);
        reg_read(ADR_STATUS, rdata);
        check("break status", int'(rdata), 'h6);

        // エラー発生とクリアが同時ならセット優先
        reg_write(ADR_STATUS, 32'hc);
        reg_read(ADR_STATUS, rdata);
        check("break status clear", int'(rdata), 'h2);
        fork
            send_frame(8'h00, 1'b0, 1.0);
            begin
                @(posedge aclk iff u_uart.rx_frame_error);
                clear_hit = u_uart.status_write;
            end
            begin   // エラーのパルスを確実に跨ぐように毎サイクル受理される書き込みを継続
                axi4l.awaddr  <= ADR_STATUS;
                axi4l.wdata   <= 32'hc;
                axi4l.wstrb   <= '1;
                #(BIT_TIME * 9);
                @(posedge aclk);
                axi4l.awvalid <= 1'b1;
                axi4l.wvalid  <= 1'b1;
                axi4l.bready  <= 1'b1;
                @(posedge aclk iff u_uart.rx_frame_error);
                axi4l.awvalid <= 1'b0;
                axi4l.wvalid  <= 1'b0;
                repeat ( 4 ) @(posedge aclk iff aclken);
                axi4l.bready  <= 1'b0;
            end
        join
        #(BIT_TIME * 2);
        reg_read(ADR_STATUS, rdata);
        if ( !ACLKEN_RAND ) check("set/clear same cycle", int'(clear_hit), 1);
        check("set priority", int'(rdata), 'h6);

        // divider を小さくした時にカウンタが一周しない
        reg_write(ADR_DIVIDER, 255);
        #(UART_RATE * 200);
        reg_write(ADR_DIVIDER, DIVIDER);
        t = $realtime;
        @(posedge u_uart.u_uart_core.dv_pulse);
        check("divider change", int'(($realtime - t) < 200.0), 1);
        reg_read(ADR_DIVIDER, rdata);
        check("divider read", int'(rdata), DIVIDER);

        // 送信フレーム周期 (v1/v2 互換 : 11bit + 1/8bit)
        reg_write(ADR_DATA, 32'h55);
        reg_write(ADR_DATA, 32'h55);
        @(negedge uart_tx);
        t = $realtime;
        repeat ( 5 ) @(negedge uart_tx);
        check("tx frame period (1/8bit)", int'(($realtime - t) * 8.0 / BIT_TIME), 89);

        done = 1'b1;
    end

endmodule


`default_nettype wire


// end of file

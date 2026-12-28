// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// UART receiver (8 data bits, no parity, 8 times oversampling)
module jelly3_uart_rx
        #(
            parameter   DEVICE     = "RTL"      ,
            parameter   SIMULATION = "false"    ,
            parameter   DEBUG      = "false"    
        )
        (
            input   var logic           reset           ,
            input   var logic           clk             ,
            input   var logic           dv_pulse        ,   // ボーレートの8倍周期のパルス

            // UART (clk に同期化済みであること)
            input   var logic           uart_rx         ,

            // data (valid と frame_error は 1cycle のパルスで、同時に 1 にはならない)
            output  var logic   [7:0]   rx_data         ,
            output  var logic           rx_valid        ,
            output  var logic           rx_frame_error      // ストップビット異常(データは破棄)
        );

    logic           rx_in   ;
    logic           rx_armed;   // アイドル(High)を確認済みでスタートビット受付可能
    logic           rx_busy ;
    logic   [6:0]   rx_count;   // [6:3]:ビット番号  [2:0]:ビット内の位相
    logic   [7:0]   rx_buf  ;

    always_ff @(posedge clk) begin
        if ( reset ) begin
            rx_in          <= 1'b1;
            rx_armed       <= 1'b0;
            rx_busy        <= 1'b0;
            rx_count       <= '0  ;
            rx_buf         <= '0  ;
            rx_valid       <= 1'b0;
            rx_frame_error <= 1'b0;
        end
        else begin
            rx_valid       <= 1'b0;
            rx_frame_error <= 1'b0;

            if ( dv_pulse ) begin
                rx_in <= uart_rx;

                if ( !rx_busy ) begin
                    rx_count <= '0;
                    if ( rx_in ) begin
                        rx_armed <= 1'b1;
                    end
                    else if ( rx_armed ) begin
                        rx_busy <= 1'b1;
                    end
                end
                else begin
                    rx_count <= rx_count + 1'b1;
                    if ( rx_count[2:0] == 3'd3 ) begin  // ビット中央
                        case ( rx_count[6:3] )
                        4'd0:   // start bit
                            begin
                                if ( rx_in ) begin
                                    rx_busy <= 1'b0;    // ノイズとみなして無視
                                end
                            end

                        4'd9:   // stop bit
                            begin
                                rx_busy        <= 1'b0  ;
                                rx_armed       <= rx_in ;   // 異常時は High に戻るまで次を受け付けない
                                rx_valid       <= rx_in ;
                                rx_frame_error <= !rx_in;
                            end

                        default: // data bit
                            begin
                                rx_buf <= {rx_in, rx_buf[7:1]};
                            end
                        endcase
                    end
                end
            end
        end
    end

    assign rx_data = rx_buf;

endmodule


`default_nettype wire


// end of file

// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// UART transmitter (8N2, 8 times oversampling)
module jelly3_uart_tx
        #(
            parameter   DEVICE     = "RTL"      ,
            parameter   SIMULATION = "false"    ,
            parameter   DEBUG      = "false"    
        )
        (
            input   var logic           reset       ,
            input   var logic           clk         ,
            input   var logic           dv_pulse    ,   // ボーレートの8倍周期のパルス

            // UART
            output  var logic           uart_tx     ,

            // data
            input   var logic   [7:0]   tx_data     ,
            input   var logic           tx_valid    ,
            output  var logic           tx_ready    
        );

    logic           tx_busy ;
    logic   [6:0]   tx_count;   // [6:3]:ビット番号  [2:0]:ビット内の位相
    logic   [8:0]   tx_buf  ;

    always_ff @(posedge clk) begin
        if ( reset ) begin
            tx_busy  <= 1'b0;
            tx_count <= '0  ;
            tx_buf   <= '1  ;
        end
        else if ( dv_pulse ) begin
            if ( !tx_busy ) begin
                if ( tx_valid ) begin
                    tx_busy  <= 1'b1            ;
                    tx_count <= '0              ;
                    tx_buf   <= {tx_data, 1'b0} ;   // start bit
                end
            end
            else begin
                tx_count <= tx_count + 1'b1;
                if ( tx_count[2:0] == 3'd7 ) begin
                    tx_buf <= {1'b1, tx_buf[8:1]};
                    if ( tx_count[6:3] == 4'd10 ) begin     // start(1) + data(8) + stop(2)
                        tx_busy <= 1'b0;
                    end
                end
            end
        end
    end

    assign tx_ready = !tx_busy && dv_pulse  ;
    assign uart_tx  = tx_buf[0]             ;

endmodule


`default_nettype wire


// end of file

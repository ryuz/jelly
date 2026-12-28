// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// UART core
//   ASYNC=1 の場合 reset と uart_reset は両方のクロックで重なる期間を設けること
module jelly3_uart_core
        #(
            parameter   bit     ASYNC            = 1                        ,
            parameter   int     TX_FIFO_PTR_BITS = 4                        ,
            parameter   int     RX_FIFO_PTR_BITS = 4                        ,
            parameter           RAM_TYPE         = "distributed"            ,
            parameter   int     DIVIDER_BITS     = 8                        ,
            parameter   type    divider_t        = logic [DIVIDER_BITS-1:0] ,
            parameter           DEVICE           = "RTL"                    ,
            parameter           SIMULATION       = "false"                  ,
            parameter           DEBUG            = "false"                  
        )
        (
            // UART
            input   var logic                           uart_reset          ,
            input   var logic                           uart_clk            ,
            output  var logic                           uart_tx             ,
            input   var logic                           uart_rx             ,

            // control
            input   var logic                           reset               ,
            input   var logic                           clk                 ,

            input   var divider_t                       divider             ,

            input   var logic   [7:0]                   tx_data             ,
            input   var logic                           tx_valid            ,
            output  var logic                           tx_ready            ,

            output  var logic   [7:0]                   rx_data             ,
            output  var logic                           rx_valid            ,
            input   var logic                           rx_ready            ,

            output  var logic   [TX_FIFO_PTR_BITS:0]    tx_fifo_free_size   ,
            output  var logic   [RX_FIFO_PTR_BITS:0]    rx_fifo_data_size   ,

            // error (clk 同期の 1cycle パルス)
            output  var logic                           rx_frame_error      ,   // ストップビット異常
            output  var logic                           rx_overrun              // RX FIFO 溢れ
        );


    // -------------------------
    //  Clock divider
    // -------------------------

    // divider を uart_clk に乗せ換え
    divider_t   cdc_divider         ;
    logic       cdc_divider_valid   ;
    jelly3_data_async
            #(
                .ASYNC          (ASYNC              ),
                .DATA_BITS      ($bits(divider_t)   ),
                .data_t         (divider_t          ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_data_async_divider
            (
                .s_reset        (reset              ),
                .s_clk          (clk                ),
                .s_cke          (1'b1               ),
                .s_data         (divider            ),
                .s_valid        (1'b1               ),
                .s_ready        (                   ),

                .m_reset        (uart_reset         ),
                .m_clk          (uart_clk           ),
                .m_cke          (1'b1               ),
                .m_data         (cdc_divider        ),
                .m_valid        (cdc_divider_valid  ),
                .m_ready        (1'b1               )
            );

    divider_t   uart_divider;
    always_ff @(posedge uart_clk) begin
        if ( uart_reset ) begin
            uart_divider <= '1;
        end
        else if ( cdc_divider_valid ) begin
            uart_divider <= cdc_divider;
        end
    end

    logic       dv_pulse    ;
    divider_t   dv_counter  ;
    always_ff @(posedge uart_clk) begin
        if ( uart_reset ) begin
            dv_pulse   <= 1'b0;
            dv_counter <= '0;
        end
        else if ( dv_counter >= uart_divider ) begin    // 動作中に値を小さくされても一周しないように >= で比較
            dv_pulse   <= 1'b1;
            dv_counter <= '0;
        end
        else begin
            dv_pulse   <= 1'b0;
            dv_counter <= dv_counter + 1'b1;
        end
    end


    // -------------------------
    //  TX
    // -------------------------

    logic   [7:0]   tx_fifo_data    ;
    logic           tx_fifo_valid   ;
    logic           tx_fifo_ready   ;

    jelly3_stream_fifo
            #(
                .ASYNC          (ASYNC              ),
                .PTR_BITS       (TX_FIFO_PTR_BITS   ),
                .DATA_BITS      (8                  ),
                .RAM_TYPE       (RAM_TYPE           ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_stream_fifo_tx
            (
                .s_reset        (reset              ),
                .s_clk          (clk                ),
                .s_cke          (1'b1               ),
                .s_data         (tx_data            ),
                .s_valid        (tx_valid           ),
                .s_ready        (tx_ready           ),
                .s_free_size    (tx_fifo_free_size  ),

                .m_reset        (uart_reset         ),
                .m_clk          (uart_clk           ),
                .m_cke          (1'b1               ),
                .m_data         (tx_fifo_data       ),
                .m_valid        (tx_fifo_valid      ),
                .m_ready        (tx_fifo_ready      ),
                .m_data_size    (                   )
            );

    jelly3_uart_tx
            #(
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_uart_tx
            (
                .reset          (uart_reset         ),
                .clk            (uart_clk           ),
                .dv_pulse       (dv_pulse           ),
                .uart_tx        (uart_tx            ),
                .tx_data        (tx_fifo_data       ),
                .tx_valid       (tx_fifo_valid      ),
                .tx_ready       (tx_fifo_ready      )
            );


    // -------------------------
    //  RX
    // -------------------------

    // synchronizer
    logic   sync_uart_rx;
    jelly3_cdc_single
            #(
                .DEST_SYNC_FF   (3                  ),
                .SRC_INPUT_REG  (0                  ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_cdc_single_rx
            (
                .src_clk        (uart_clk           ),  // SRC_INPUT_REG=0 なので未使用
                .src_in         (uart_rx            ),
                .dest_clk       (uart_clk           ),
                .dest_out       (sync_uart_rx       )
            );

    logic   [7:0]   rx_fifo_data        ;
    logic           rx_fifo_valid       ;
    logic           rx_fifo_ready       ;
    logic           uart_rx_frame_error ;
    logic           uart_rx_overrun     ;

    jelly3_uart_rx
            #(
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_uart_rx
            (
                .reset          (uart_reset         ),
                .clk            (uart_clk           ),
                .dv_pulse       (dv_pulse           ),
                .uart_rx        (sync_uart_rx       ),
                .rx_data        (rx_fifo_data       ),
                .rx_valid       (rx_fifo_valid      ),
                .rx_frame_error (uart_rx_frame_error)
            );

    assign uart_rx_overrun = rx_fifo_valid && !rx_fifo_ready;

    jelly3_stream_fifo
            #(
                .ASYNC          (ASYNC              ),
                .PTR_BITS       (RX_FIFO_PTR_BITS   ),
                .DATA_BITS      (8                  ),
                .RAM_TYPE       (RAM_TYPE           ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_stream_fifo_rx
            (
                .s_reset        (uart_reset         ),
                .s_clk          (uart_clk           ),
                .s_cke          (1'b1               ),
                .s_data         (rx_fifo_data       ),
                .s_valid        (rx_fifo_valid      ),
                .s_ready        (rx_fifo_ready      ),
                .s_free_size    (                   ),

                .m_reset        (reset              ),
                .m_clk          (clk                ),
                .m_cke          (1'b1               ),
                .m_data         (rx_data            ),
                .m_valid        (rx_valid           ),
                .m_ready        (rx_ready           ),
                .m_data_size    (rx_fifo_data_size  )
            );


    // -------------------------
    //  Error
    // -------------------------

    jelly3_pulse_async
            #(
                .ASYNC          (ASYNC              ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_pulse_async_frame_error
            (
                .s_reset        (uart_reset         ),
                .s_clk          (uart_clk           ),
                .s_cke          (1'b1               ),
                .s_pulse        (uart_rx_frame_error),
                .m_reset        (reset              ),
                .m_clk          (clk                ),
                .m_cke          (1'b1               ),
                .m_pulse        (rx_frame_error     )
            );

    jelly3_pulse_async
            #(
                .ASYNC          (ASYNC              ),
                .DEVICE         (DEVICE             ),
                .SIMULATION     (SIMULATION         ),
                .DEBUG          (DEBUG              )
            )
        u_pulse_async_overrun
            (
                .s_reset        (uart_reset         ),
                .s_clk          (uart_clk           ),
                .s_cke          (1'b1               ),
                .s_pulse        (uart_rx_overrun    ),
                .m_reset        (reset              ),
                .m_clk          (clk                ),
                .m_cke          (1'b1               ),
                .m_pulse        (rx_overrun         )
            );


endmodule


`default_nettype wire


// end of file

// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------



`timescale 1ns / 1ps
`default_nettype none


// uart
module jelly3_uart
        #(
            parameter   bit         ASYNC            = 1                        ,
            parameter   int         TX_FIFO_PTR_BITS = 4                        ,
            parameter   int         RX_FIFO_PTR_BITS = 4                        ,
            parameter               RAM_TYPE         = "distributed"            ,
            parameter   int         DIVIDER_BITS     = 8                        ,
            parameter   type        divider_t        = logic [DIVIDER_BITS-1:0] ,
            parameter   divider_t   INIT_DIVIDER     = 54-1                     ,
            parameter   bit         SIM_FORCE_TX     = 0                        ,
            parameter   bit         SIM_DISPLAY_TX   = 0                        ,
            parameter               DEVICE           = "RTL"                    ,
            parameter               SIMULATION       = "false"                  ,
            parameter               DEBUG            = "false"                  
        )
        (
            // UART
            input   var logic                       uart_reset  ,
            input   var logic                       uart_clk    ,
            output  var logic                       uart_tx     ,
            input   var logic                       uart_rx     ,

            jelly3_axi4l_if.s                       s_axi4l     ,
            output  var logic                       irq_rx      ,
            output  var logic                       irq_tx      
        );
    
    // FIFO size
    localparam  TX_FIFO_SIZE = (1 << TX_FIFO_PTR_BITS);
    
    // register address
    parameter   type        regadr_t = logic [1:0];

    localparam  regadr_t    REGADR_TX      = 2'b00;
    localparam  regadr_t    REGADR_RX      = 2'b00;
    localparam  regadr_t    REGADR_STATUS  = 2'b01;
    localparam  regadr_t    REGADR_DIVIDER = 2'b10;

    // STATUS register
    //   bit0 : RO   rx_valid        受信データあり
    //   bit1 : RO   tx_ready        送信データ書き込み可能
    //   bit2 : RW1C rx_frame_error  ストップビット異常 (1 書き込みでクリア)
    //   bit3 : RW1C rx_overrun      受信FIFO溢れ       (1 書き込みでクリア)
    localparam  int         STATUS_BIT_FRAME_ERROR = 2;
    localparam  int         STATUS_BIT_OVERRUN     = 3;

    localparam type axi4l_data_t = logic [s_axi4l.DATA_BITS-1:0];



    // -------------------------
    //   Core
    // -------------------------
    
    divider_t                       divider ;
    
    logic   [7:0]                   tx_data ;
    logic                           tx_valid;
    logic                           tx_ready;

    logic   [7:0]                   rx_data ;
    logic                           rx_valid;
    logic                           rx_ready;
    
    logic   [TX_FIFO_PTR_BITS:0]    tx_fifo_free_size;

    // エラー通知(1cycle パルス)
    logic                           rx_frame_error  ;
    logic                           rx_overrun      ;

    jelly3_uart_core
            #(
                .ASYNC              (ASYNC              ),
                .TX_FIFO_PTR_BITS   (TX_FIFO_PTR_BITS   ),
                .RX_FIFO_PTR_BITS   (RX_FIFO_PTR_BITS   ),
                .RAM_TYPE           (RAM_TYPE           ),
                .DIVIDER_BITS       ($bits(divider_t)   ),
                .divider_t          (divider_t          ),
                .DEVICE             (DEVICE             ),
                .SIMULATION         (SIMULATION         ),
                .DEBUG              (DEBUG              )
            )
        u_uart_core
            (
                .uart_reset         (uart_reset         ),
                .uart_clk           (uart_clk           ),
                .uart_tx            (uart_tx            ),
                .uart_rx            (uart_rx            ),

                .reset              (~s_axi4l.aresetn   ),
                .clk                (s_axi4l.aclk       ),

                .divider            (divider            ),

                .tx_data            (tx_data            ),
                .tx_valid           (tx_valid           ),
                .tx_ready           (tx_ready           ),

                .rx_data            (rx_data            ),
                .rx_valid           (rx_valid           ),
                .rx_ready           (rx_ready           ),

                .tx_fifo_free_size  (tx_fifo_free_size  ),
                .rx_fifo_data_size  (                   ),

                .rx_frame_error     (rx_frame_error     ),
                .rx_overrun         (rx_overrun         )
            );
    
    
    // irq
    assign irq_tx = (tx_fifo_free_size >= TX_FIFO_SIZE);
    assign irq_rx = rx_valid;
    
    
    // -------------------------
    //  register
    // -------------------------

    function [s_axi4l.DATA_BITS-1:0] write_mask(
                                        input [s_axi4l.DATA_BITS-1:0] org   ,
                                        input [s_axi4l.DATA_BITS-1:0] data  ,
                                        input [s_axi4l.STRB_BITS-1:0] strb  
                                    );
        for ( int i = 0; i < s_axi4l.DATA_BITS; i++ ) begin
            write_mask[i] = strb[i/8] ? data[i] : org[i];
        end
    endfunction

    regadr_t  regadr_write;
    regadr_t  regadr_read;
    assign regadr_write = regadr_t'(s_axi4l.awaddr / s_axi4l.ADDR_BITS'(s_axi4l.STRB_BITS));
    assign regadr_read  = regadr_t'(s_axi4l.araddr / s_axi4l.ADDR_BITS'(s_axi4l.STRB_BITS));

    // TX
    assign tx_valid = s_axi4l.aclken
                        && s_axi4l.awvalid && s_axi4l.awready
                        && s_axi4l.wvalid && s_axi4l.wready
                        && (regadr_write == REGADR_TX)
                        && s_axi4l.wstrb[0];
    assign tx_data  = s_axi4l.wdata[7:0];
    
    // RX
    assign rx_ready = s_axi4l.aclken
                        && s_axi4l.arvalid && s_axi4l.arready
                        && (regadr_read == REGADR_RX);
    

    // write
    always_ff @(posedge s_axi4l.aclk) begin
        if ( ~s_axi4l.aresetn ) begin
            divider <= INIT_DIVIDER;
        end
        else if ( s_axi4l.aclken ) begin
            if ( s_axi4l.awvalid && s_axi4l.awready && s_axi4l.wvalid && s_axi4l.wready ) begin
                case ( regadr_write )
                REGADR_DIVIDER  : divider <= divider_t'(write_mask(axi4l_data_t'(divider), s_axi4l.wdata, s_axi4l.wstrb));
                default: ;
                endcase
            end
        end
    end

    // error status
    logic   status_write        ;
    logic   status_frame_error  ;
    logic   status_overrun      ;
    assign status_write = s_axi4l.aclken
                            && s_axi4l.awvalid && s_axi4l.awready
                            && s_axi4l.wvalid && s_axi4l.wready
                            && (regadr_write == REGADR_STATUS)
                            && s_axi4l.wstrb[0];

    always_ff @(posedge s_axi4l.aclk) begin
        if ( ~s_axi4l.aresetn ) begin
            status_frame_error <= 1'b0;
            status_overrun     <= 1'b0;
        end
        else begin
            if ( status_write ) begin
                if ( s_axi4l.wdata[STATUS_BIT_FRAME_ERROR] ) status_frame_error <= 1'b0;
                if ( s_axi4l.wdata[STATUS_BIT_OVERRUN]     ) status_overrun     <= 1'b0;
            end
            // エラー発生は aclken に依らず取り込み、クリアと同時の場合はセットを優先
            if ( rx_frame_error ) status_frame_error <= 1'b1;
            if ( rx_overrun     ) status_overrun     <= 1'b1;
        end
    end

    always_ff @(posedge s_axi4l.aclk ) begin
        if ( ~s_axi4l.aresetn ) begin
            s_axi4l.bvalid <= 0;
        end
        else if ( s_axi4l.aclken ) begin
            if ( s_axi4l.bready ) begin
                s_axi4l.bvalid <= 0;
            end
            if ( s_axi4l.awvalid && s_axi4l.awready ) begin
                s_axi4l.bvalid <= 1'b1;
            end
        end
    end

    assign s_axi4l.awready = (~s_axi4l.bvalid || s_axi4l.bready) && s_axi4l.wvalid  ;
    assign s_axi4l.wready  = (~s_axi4l.bvalid || s_axi4l.bready) && s_axi4l.awvalid ;
    assign s_axi4l.bresp   = '0;

    logic tx_status;
    // verilator lint_off WIDTHEXPAND
    if ( (SIMULATION == "true" || SIMULATION == "True" || SIMULATION == "TRUE") && SIM_FORCE_TX ) begin
    // verilator lint_on WIDTHEXPAND
        assign tx_status = 1'b1;
    end
    else begin
        assign tx_status = tx_ready;
    end

    // read
    always_ff @(posedge s_axi4l.aclk ) begin
        if ( s_axi4l.aclken ) begin
            if ( s_axi4l.arvalid && s_axi4l.arready ) begin
                case ( regadr_read )
                REGADR_RX       : s_axi4l.rdata <= axi4l_data_t'(rx_data                );
                REGADR_STATUS   : s_axi4l.rdata <= axi4l_data_t'({status_overrun, status_frame_error, tx_status, rx_valid});
                REGADR_DIVIDER  : s_axi4l.rdata <= axi4l_data_t'(divider                );
                default:          s_axi4l.rdata <= '0;
                endcase
            end
        end
    end

    always_ff @(posedge s_axi4l.aclk ) begin
        if ( ~s_axi4l.aresetn ) begin
            s_axi4l.rvalid <= 1'b0;
        end
        else if ( s_axi4l.aclken ) begin
            if ( s_axi4l.rready ) begin
                s_axi4l.rvalid <= 1'b0;
            end
            if ( s_axi4l.arvalid && s_axi4l.arready ) begin
                s_axi4l.rvalid <= 1'b1;
            end
        end
    end

    assign s_axi4l.arready = ~s_axi4l.rvalid || s_axi4l.rready;
    assign s_axi4l.rresp   = '0;
    

    // verilator lint_off WIDTHEXPAND
    if ( (SIMULATION == "true" || SIMULATION == "True" || SIMULATION == "TRUE") && SIM_DISPLAY_TX ) begin
    // verilator lint_on WIDTHEXPAND
        always_ff @(posedge s_axi4l.aclk ) begin
            if ( s_axi4l.aresetn && s_axi4l.aclken && tx_valid && tx_status ) begin
                $write("%c", tx_data);
            end
        end
    end

endmodule

`default_nettype wire

// end of file

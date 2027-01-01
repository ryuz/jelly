// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2027 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------



`timescale 1ns / 1ps
`default_nettype none


// I2C マスタのコア
//   cmd_* を受け付けると busy になり、1 バイト分や START/STOP/ACK/NAK を送受信する
//   SCL は 1 ビットを 4 フェーズに分けて生成し、スレーブのクロックストレッチに対応する
module jelly3_i2c_core
        #(
            parameter   int     DIVIDER_BITS = 16                       ,
            parameter   type    divider_t    = logic [DIVIDER_BITS-1:0]
        )
        (
            input   var logic       reset       ,
            input   var logic       clk         ,
            input   var logic       cke         ,

            input   var divider_t   clk_divider ,

            output  var logic       i2c_scl_t   ,
            input   var logic       i2c_scl_i   ,
            output  var logic       i2c_sda_t   ,
            input   var logic       i2c_sda_i   ,

            input   var logic       cmd_start   ,
            input   var logic       cmd_stop    ,
            input   var logic       cmd_ack     ,
            input   var logic       cmd_nak     ,
            input   var logic       cmd_recv    ,
            input   var logic       cmd_send    ,

            output  var logic [7:0] recv_data   ,
            input   var logic [7:0] send_data   ,
            output  var logic       ack_status  ,

            output  var logic       busy
        );

    // state
    typedef logic [2:0]     state_t;
    localparam  state_t     ST_START = 3'd0;
    localparam  state_t     ST_STOP  = 3'd1;
    localparam  state_t     ST_ACK   = 3'd2;
    localparam  state_t     ST_NAK   = 3'd3;
    localparam  state_t     ST_SEND  = 3'd4;
    localparam  state_t     ST_RECV  = 3'd5;

    state_t         state       ;
    logic   [5:0]   counter     ;
    logic   [5:0]   next_counter;
    logic   [7:0]   send_shift  ;

    // 入力の同期化 (2 段)
    logic           scl_ff0, scl_i;
    logic           sda_ff0, sda_i;
    always_ff @(posedge clk) begin
        if ( reset ) begin
            scl_ff0 <= 1'b1;
            sda_ff0 <= 1'b1;
            scl_i   <= 1'b1;
            sda_i   <= 1'b1;
        end
        else if ( cke ) begin
            scl_ff0 <= i2c_scl_i;
            sda_ff0 <= i2c_sda_i;
            scl_i   <= scl_ff0;
            sda_i   <= sda_ff0;
        end
    end

    // クロック分周 (SCL を離したのにスレーブが Low に保持している間は止める)
    divider_t       clk_counter;
    logic           clk_trigger;
    always_ff @(posedge clk) begin
        if ( reset ) begin
            clk_counter <= '0;
            clk_trigger <= 1'b0;
        end
        else if ( cke ) begin
            if ( busy ) begin
                if ( !(i2c_scl_t == 1'b1 && scl_i == 1'b0) ) begin
                    if ( clk_counter == '0 ) begin
                        clk_counter <= clk_divider;
                        clk_trigger <= 1'b1;
                    end
                    else begin
                        clk_counter <= clk_counter - 1'b1;
                        clk_trigger <= 1'b0;
                    end
                end
                else begin
                    clk_trigger <= 1'b0;
                end
            end
            else begin
                // idle
                clk_counter <= clk_divider;
                clk_trigger <= 1'b0;
            end
        end
    end

    // state machine
    assign next_counter = counter + 1'b1;

    always_ff @(posedge clk) begin
        if ( reset ) begin
            busy       <= 1'b0;
            state      <= 'x;
            counter    <= '0;
            recv_data  <= 'x;
            send_shift <= 'x;
            ack_status <= 1'b0;
        end
        else if ( cke ) begin
            if ( !busy ) begin
                if      ( cmd_stop  ) begin state <= ST_STOP;  busy <= 1'b1; end
                else if ( cmd_start ) begin state <= ST_START; busy <= 1'b1; end
                else if ( cmd_ack   ) begin state <= ST_ACK;   busy <= 1'b1; end
                else if ( cmd_nak   ) begin state <= ST_NAK;   busy <= 1'b1; end
                else if ( cmd_recv  ) begin state <= ST_RECV;  busy <= 1'b1; end
                else if ( cmd_send  ) begin state <= ST_SEND;  busy <= 1'b1; end

                send_shift <= send_data;
                counter    <= '0;
            end
            else begin
                if ( clk_trigger ) begin
                    counter <= next_counter;
                    case ( state )
                    ST_START:   if ( next_counter[2] )              busy <= 1'b0;   // counter == 3
                    ST_STOP:    if ( next_counter[2] )              busy <= 1'b0;   // counter == 3
                    ST_ACK:     if ( next_counter[2] )              busy <= 1'b0;   // counter == 3
                    ST_NAK:     if ( next_counter[2] )              busy <= 1'b0;   // counter == 3
                    ST_SEND:    if ( next_counter[2] && counter[5] ) busy <= 1'b0;  // counter == 35
                    ST_RECV:    if ( next_counter[5] )              busy <= 1'b0;   // counter == 31
                    default:                                        busy <= 1'bx;
                    endcase

                    if ( counter[1:0] == 2'b01 && !counter[5] ) begin
                        recv_data <= {recv_data[6:0], sda_i};
                    end
                    if ( counter[1:0] == 2'b11 ) begin
                        send_shift <= {send_shift[6:0], 1'b1};
                    end
                    if ( counter[5] && counter[1:0] == 2'b01 ) begin
                        ack_status <= sda_i;
                    end
                end
            end
        end
    end

    // output
    always_ff @(posedge clk) begin
        if ( reset ) begin
            i2c_scl_t <= 1'b1;
            i2c_sda_t <= 1'b1;
        end
        else if ( cke ) begin
            if ( busy ) begin
                // 1 ビットを 4 フェーズ (counter[1:0]) に分けて SCL/SDA を出力する
                case ( state )
                ST_START:
                    case ( counter[1:0] )
                    2'b00:  begin i2c_scl_t <= 1'b1; i2c_sda_t <= 1'b1; end
                    2'b01:  begin i2c_scl_t <= 1'b1; i2c_sda_t <= 1'b0; end
                    2'b10:  begin i2c_scl_t <= 1'b1; i2c_sda_t <= 1'b0; end
                    2'b11:  begin i2c_scl_t <= 1'b0; i2c_sda_t <= 1'b0; end
                    endcase

                ST_STOP:
                    case ( counter[1:0] )
                    2'b00:  begin i2c_scl_t <= 1'b0; i2c_sda_t <= 1'b0; end
                    2'b01:  begin i2c_scl_t <= 1'b1; i2c_sda_t <= 1'b0; end
                    2'b10:  begin i2c_scl_t <= 1'b1; i2c_sda_t <= 1'b0; end
                    2'b11:  begin i2c_scl_t <= 1'b1; i2c_sda_t <= 1'b1; end
                    endcase

                ST_ACK:
                    begin
                        i2c_scl_t <= (counter[1:0] == 2'b01 || counter[1:0] == 2'b10);
                        i2c_sda_t <= 1'b0;
                    end

                ST_NAK, ST_RECV:
                    begin
                        i2c_scl_t <= (counter[1:0] == 2'b01 || counter[1:0] == 2'b10);
                        i2c_sda_t <= 1'b1;
                    end

                ST_SEND:
                    begin
                        i2c_scl_t <= (counter[1:0] == 2'b01 || counter[1:0] == 2'b10);
                        i2c_sda_t <= send_shift[7];
                    end

                default:
                    begin
                        i2c_scl_t <= 1'b1;
                        i2c_sda_t <= 1'b1;
                    end
                endcase
            end
        end
    end

endmodule


`default_nettype wire


// end of file

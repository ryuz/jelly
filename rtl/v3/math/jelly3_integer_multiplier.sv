// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// 整数マルチサイクル乗算器 (シフト加算)
module jelly3_integer_multiplier
        #(
            parameter   int     USER_BITS    = 1                        ,
            parameter   type    user_t       = logic [USER_BITS-1:0]    ,
            parameter   int     DATA0_BITS   = 32                       ,
            parameter   type    data0_t      = logic [DATA0_BITS-1:0]   ,
            parameter   int     DATA1_BITS   = 32                       ,
            parameter   type    data1_t      = logic [DATA1_BITS-1:0]   ,
            parameter   int     PRODUCT_BITS = DATA0_BITS + DATA1_BITS  ,
            parameter   type    product_t    = logic [PRODUCT_BITS-1:0] ,
            parameter           DEVICE       = "RTL"                    ,
            parameter           SIMULATION   = "false"                  ,
            parameter           DEBUG        = "false"                  
        )
        (
            input   var logic       reset       ,
            input   var logic       clk         ,
            input   var logic       cke         ,
            
            input   var user_t      s_user      ,
            input   var logic       s_signed0   ,
            input   var logic       s_signed1   ,
            input   var data0_t     s_data0     ,
            input   var data1_t     s_data1     ,
            input   var logic       s_valid     ,
            output  var logic       s_ready     ,
            
            output  var user_t      m_user      ,
            output  var product_t   m_data      ,
            output  var logic       m_valid     ,
            input   var logic       m_ready     
        );
    

    // ---------------------------------------------
    //  localparams
    // ---------------------------------------------

    localparam  int     CYCLES     = DATA1_BITS                             ;
    localparam  int     CYCLE_BITS = $clog2(CYCLES) > 0 ? $clog2(CYCLES) : 1;
    localparam  type    cycle_t    = logic [CYCLE_BITS-1:0]                 ;
    localparam  int     FULL_BITS  = DATA0_BITS + DATA1_BITS                ;
    localparam  type    full_t     = logic [FULL_BITS-1:0]                  ;
    localparam  type    sum_t      = logic [DATA0_BITS:0]                   ;


    // ---------------------------------------------
    //  input (符号付き時は絶対値化)
    // ---------------------------------------------

    logic   s_data0_sign;
    logic   s_data1_sign;
    data0_t s_data0_abs ;
    data1_t s_data1_abs ;
    assign s_data0_sign = s_signed0 && s_data0[DATA0_BITS-1];
    assign s_data1_sign = s_signed1 && s_data1[DATA1_BITS-1];
    assign s_data0_abs  = s_data0_sign ? data0_t'(-s_data0) : s_data0;
    assign s_data1_abs  = s_data1_sign ? data1_t'(-s_data1) : s_data1;


    // ---------------------------------------------
    //  core (符号なしシフト加算)
    // ---------------------------------------------

    logic           busy        ;   // 反復実行中
    logic           fix         ;   // 最終補正サイクル
    cycle_t         cycle       ;
    user_t          user        ;
    logic           prod_sign   ;
    data0_t         data0       ;   // |data0|
    full_t          shiftreg    ;   // data1を吐き出しながら積を詰めるシフトレジスタ

    // 1bit分の反復 (加算対象選択は AND の LUT 1段 + キャリーチェーンに写像される形)
    data0_t                 addend          ;
    sum_t                   sum             ;
    logic   [FULL_BITS:0]   shift_tmp       ;
    full_t                  shiftreg_next   ;
    assign addend        = data0 & {DATA0_BITS{shiftreg[0]}};
    assign sum           = sum_t'(shiftreg[FULL_BITS-1 -: DATA0_BITS]) + sum_t'(addend);
    assign shift_tmp     = {sum, shiftreg[DATA1_BITS-1:0]};
    assign shiftreg_next = full_t'(shift_tmp >> 1);

    // 最終補正 (符号反転)
    product_t   prod_abs;
    assign prod_abs = product_t'(shiftreg);

    always_ff @(posedge clk) begin
        if ( reset ) begin
            busy       <= 1'b0;
            fix        <= 1'b0;
            cycle      <= 'x  ;
            user       <= 'x  ;
            prod_sign  <= 'x  ;
            data0      <= 'x  ;
            shiftreg   <= 'x  ;
            m_user     <= 'x  ;
            m_data     <= 'x  ;
            m_valid    <= 1'b0;
        end
        else if ( cke && (!m_valid || m_ready) ) begin
            m_valid <= 1'b0;
            if ( busy ) begin
                shiftreg <= shiftreg_next;
                cycle    <= cycle - 1'b1;
                if ( cycle == '0 ) begin
                    busy <= 1'b0;
                    fix  <= 1'b1;
                end
            end
            else if ( fix ) begin
                m_user    <= user;
                m_data    <= prod_sign ? product_t'(-prod_abs) : prod_abs;
                m_valid   <= 1'b1;
                fix       <= 1'b0;
            end
            else if ( s_valid && s_ready ) begin
                user      <= s_user;
                prod_sign <= s_data0_sign ^ s_data1_sign;
                data0     <= s_data0_abs;
                shiftreg  <= full_t'(s_data1_abs);
                cycle     <= cycle_t'(CYCLES - 1);
                busy      <= 1'b1;
            end
        end
    end

    assign s_ready = !busy && !fix && (!m_valid || m_ready);

endmodule


`default_nettype wire


// end of file

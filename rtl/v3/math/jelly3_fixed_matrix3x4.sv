// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2027 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------



`timescale 1ns / 1ps
`default_nettype none


// 固定小数点 3x4 行列演算 (5 段パイプライン, cke 駆動)
//   m_x = coeff00 * s_x + coeff01 * s_y + coeff02 * s_z + coeff03
//   m_y = coeff10 * s_x + coeff11 * s_y + coeff12 * s_z + coeff13
//   m_z = coeff20 * s_x + coeff21 * s_y + coeff22 * s_z + coeff23
module jelly3_fixed_matrix3x4
        #(
            parameter   int     COEFF_INT_BITS    = 17                                  ,
            parameter   int     COEFF_FRAC_BITS   = 8                                   ,
            parameter   int     COEFF_BITS        = COEFF_INT_BITS + COEFF_FRAC_BITS    ,
            parameter   type    coeff_t           = logic signed [COEFF_BITS-1:0]       ,
            parameter   int     COEFF3_INT_BITS   = COEFF_INT_BITS                      ,
            parameter   int     COEFF3_FRAC_BITS  = COEFF_FRAC_BITS                     ,
            parameter   int     COEFF3_BITS       = COEFF3_INT_BITS + COEFF3_FRAC_BITS  ,
            parameter   type    coeff3_t          = logic signed [COEFF3_BITS-1:0]      ,
            parameter   int     S_FIXED_INT_BITS  = 17                                  ,
            parameter   int     S_FIXED_FRAC_BITS = 0                                   ,
            parameter   int     S_FIXED_BITS      = S_FIXED_INT_BITS + S_FIXED_FRAC_BITS,
            parameter   type    s_fixed_t         = logic signed [S_FIXED_BITS-1:0]     ,
            parameter   int     M_FIXED_INT_BITS  = 17                                  ,
            parameter   int     M_FIXED_FRAC_BITS = 8                                   ,
            parameter   int     M_FIXED_BITS      = M_FIXED_INT_BITS + M_FIXED_FRAC_BITS,
            parameter   type    m_fixed_t         = logic signed [M_FIXED_BITS-1:0]     ,
            parameter   int     USER_BITS         = 1                                   ,
            parameter   type    user_t            = logic [USER_BITS-1:0]               ,
            parameter   bit     STATIC_COEFF      = 1                                   ,   // 係数を動的に変更しない
            parameter           DEVICE            = "RTL"                               ,
            parameter           SIMULATION        = "false"                             ,
            parameter           DEBUG             = "false"
        )
        (
            input   var logic       reset       ,
            input   var logic       clk         ,
            input   var logic       cke         ,

            input   var coeff_t     coeff00     ,
            input   var coeff_t     coeff01     ,
            input   var coeff_t     coeff02     ,
            input   var coeff3_t    coeff03     ,
            input   var coeff_t     coeff10     ,
            input   var coeff_t     coeff11     ,
            input   var coeff_t     coeff12     ,
            input   var coeff3_t    coeff13     ,
            input   var coeff_t     coeff20     ,
            input   var coeff_t     coeff21     ,
            input   var coeff_t     coeff22     ,
            input   var coeff3_t    coeff23     ,

            input   var user_t      s_user      ,
            input   var s_fixed_t   s_fixed_x   ,
            input   var s_fixed_t   s_fixed_y   ,
            input   var s_fixed_t   s_fixed_z   ,
            input   var logic       s_valid     ,

            output  var user_t      m_user      ,
            output  var m_fixed_t   m_fixed_x   ,
            output  var m_fixed_t   m_fixed_y   ,
            output  var m_fixed_t   m_fixed_z   ,
            output  var logic       m_valid
        );

    localparam  int     STAGES      = 5;

    localparam  int     C_BITS      = $bits(coeff_t);
    localparam  int     C3_BITS     = $bits(coeff3_t);
    localparam  int     S_BITS      = $bits(s_fixed_t);

    // 定数項を積の小数点位置に合わせるためのシフト量
    localparam  int     D_SHIFT     = S_FIXED_FRAC_BITS - (COEFF3_FRAC_BITS - COEFF_FRAC_BITS);
    // 積の小数点位置から出力の小数点位置へのシフト量
    localparam  int     P_SHIFT     = (COEFF_FRAC_BITS + S_FIXED_FRAC_BITS) - M_FIXED_FRAC_BITS;

    localparam  int     MUL_BITS    = C_BITS + S_BITS;
    localparam  int     OFFSET_BITS = C3_BITS + S_FIXED_FRAC_BITS + (COEFF3_FRAC_BITS - COEFF_FRAC_BITS);
    localparam  int     P_BITS      = (MUL_BITS > OFFSET_BITS) ? MUL_BITS : OFFSET_BITS;
    localparam  type    p_t         = logic signed [P_BITS-1:0];
    localparam  type    mul_t       = logic signed [MUL_BITS-1:0];

    function automatic p_t align_offset(input coeff3_t c);
        if ( D_SHIFT >= 0 ) begin
            return p_t'(c) <<< D_SHIFT;
        end
        else begin
            return p_t'(c) >>> (-D_SHIFT);
        end
    endfunction

    function automatic m_fixed_t align_output(input p_t p);
        if ( P_SHIFT >= 0 ) begin
            return m_fixed_t'(p >>> P_SHIFT);
        end
        else begin
            return m_fixed_t'(p <<< (-P_SHIFT));
        end
    endfunction


    // valid / user
    logic   [STAGES-1:0]            stage_valid ;
    user_t  [STAGES-1:0]            stage_user  ;
    always_ff @(posedge clk) begin
        if ( reset ) begin
            stage_valid <= '0;
        end
        else if ( cke ) begin
            stage_valid <= {stage_valid[STAGES-2:0], s_valid};
        end
    end

    always_ff @(posedge clk) begin
        if ( cke ) begin
            stage_user <= {stage_user[STAGES-2:0], s_user};
        end
    end

    assign m_valid = stage_valid[STAGES-1];
    assign m_user  = stage_user [STAGES-1];


    // 1 行分の積和 (p = a*x + b*y + c*z + d)
    coeff_t     [2:0][2:0]  coeff_mat;
    coeff3_t    [2:0]       coeff_ofs;
    assign coeff_mat[0] = {coeff02, coeff01, coeff00};
    assign coeff_mat[1] = {coeff12, coeff11, coeff10};
    assign coeff_mat[2] = {coeff22, coeff21, coeff20};
    assign coeff_ofs    = {coeff23, coeff13, coeff03};

    p_t         [2:0]       row_p;

    for ( genvar i = 0; i < 3; i++ ) begin : rows
        coeff_t     st0_a, st0_b, st0_c;
        p_t         st0_d;
        s_fixed_t   st0_x, st0_y, st0_z;

        coeff_t     st1_a, st1_b;
        p_t         st1_d;
        s_fixed_t   st1_x, st1_y;
        mul_t       st1_z;

        coeff_t     st2_a;
        s_fixed_t   st2_x;
        mul_t       st2_y;
        p_t         st2_z;

        mul_t       st3_x;
        p_t         st3_p;

        p_t         st4_p;

        always_ff @(posedge clk) begin
            if ( reset ) begin
                st0_a <= '0;    st0_b <= '0;    st0_c <= '0;    st0_d <= '0;
                st0_x <= '0;    st0_y <= '0;    st0_z <= '0;
                st1_a <= '0;    st1_b <= '0;    st1_d <= '0;
                st1_x <= '0;    st1_y <= '0;    st1_z <= '0;
                st2_a <= '0;    st2_x <= '0;    st2_y <= '0;    st2_z <= '0;
                st3_x <= '0;    st3_p <= '0;
                st4_p <= '0;
            end
            else if ( cke ) begin
                // stage 0
                st0_a <= coeff_mat[i][0];
                st0_b <= coeff_mat[i][1];
                st0_c <= coeff_mat[i][2];
                st0_d <= align_offset(coeff_ofs[i]);
                st0_x <= s_fixed_x;
                st0_y <= s_fixed_y;
                st0_z <= s_fixed_z;

                // stage 1
                st1_a <= STATIC_COEFF ? coeff_mat[i][0]               : st0_a;
                st1_b <= st0_b;
                st1_d <= STATIC_COEFF ? align_offset(coeff_ofs[i])    : st0_d;
                st1_x <= st0_x;
                st1_y <= st0_y;
                st1_z <= mul_t'(st0_c) * mul_t'(st0_z);

                // stage 2
                st2_a <= st1_a;
                st2_x <= st1_x;
                st2_y <= mul_t'(st1_b) * mul_t'(st1_y);
                st2_z <= st1_d + p_t'(st1_z);

                // stage 3
                st3_x <= mul_t'(st2_a) * mul_t'(st2_x);
                st3_p <= st2_z + p_t'(st2_y);

                // stage 4
                st4_p <= st3_p + p_t'(st3_x);
            end
        end

        assign row_p[i] = st4_p;
    end

    assign m_fixed_x = align_output(row_p[0]);
    assign m_fixed_y = align_output(row_p[1]);
    assign m_fixed_z = align_output(row_p[2]);

endmodule


`default_nettype wire


// end of file

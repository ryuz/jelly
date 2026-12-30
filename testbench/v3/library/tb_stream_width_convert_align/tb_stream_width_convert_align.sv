// ---------------------------------------------------------------------------
//  jelly3_stream_width_convert のアライメント機能 self-checking testbench
//  (JELLY_V2 を define すると v2 の jelly2_stream_width_convert を検査する)
//
//   - パケット (first..last) 単位で, 入力先頭 align_s ユニットを捨て,
//     出力先頭に align_m ユニット分の空き(strb=0)を置いて詰め直すことを確認
//   - 参照モデルで期待値を直接計算する (v2 との比較ではない)
// ---------------------------------------------------------------------------

`timescale 1ns / 1ps
`default_nettype none


module tb_stream_width_convert_align();

    parameter   int     S_NUM        = 16;
    parameter   int     M_NUM        = 4;
    parameter   bit     USE_ALIGN_S  = 1;
    parameter   bit     USE_ALIGN_M  = 0;
    parameter   bit     ENDIAN       = 0;
    parameter   int     PKT_NUM      = 2000;
    parameter   int     PKT_LEN_MAX  = 8;       // 入力ワード数の最大
    parameter   int     VALID_RATE   = 70;
    parameter   int     READY_RATE   = 70;
    parameter   int     SEED         = 1;

    localparam  int     UNIT_BITS    = 8;
    localparam  int     ALIGN_S_BITS = $clog2(S_NUM) > 0 ? $clog2(S_NUM) : 1;
    localparam  int     ALIGN_M_BITS = $clog2(M_NUM) > 0 ? $clog2(M_NUM) : 1;

    localparam  type    unit_t       = logic [UNIT_BITS-1:0];
    localparam  type    align_s_t    = logic [ALIGN_S_BITS-1:0];
    localparam  type    align_m_t    = logic [ALIGN_M_BITS-1:0];


    logic   reset = 1'b1;
    logic   clk   = 1'b1;
    initial #100 reset = 1'b0;
    always #5 clk = ~clk;

    logic                   endian = ENDIAN;
    align_s_t               s_align_s;
    align_m_t               s_align_m;
    logic                   s_last;
    unit_t  [S_NUM-1:0]     s_data;
    logic                   s_valid;
    logic                   s_ready;

    logic                   m_last;
    unit_t  [M_NUM-1:0]     m_data;
    logic   [M_NUM-1:0]     m_strb;
    logic                   m_valid;
    logic                   m_ready;

`ifdef JELLY_V2
    jelly2_stream_width_convert
            #(
                .UNIT_WIDTH         (UNIT_BITS          ),
                .S_NUM              (S_NUM              ),
                .M_NUM              (M_NUM              ),
                .HAS_FIRST          (0                  ),
                .HAS_LAST           (1                  ),
                .HAS_STRB           (1                  ),
                .HAS_KEEP           (0                  ),
                .AUTO_FIRST         (1                  ),
                .HAS_ALIGN_S        (USE_ALIGN_S        ),
                .HAS_ALIGN_M        (USE_ALIGN_M        ),
                .FIRST_OVERWRITE    (0                  ),
                .FIRST_FORCE_LAST   (0                  ),
                .ALIGN_S_WIDTH      (ALIGN_S_BITS       ),
                .ALIGN_M_WIDTH      (ALIGN_M_BITS       ),
                .S_REGS             (1                  )
            )
        u_dut
            (
                .reset              (reset              ),
                .clk                (clk                ),
                .cke                (1'b1               ),
                .endian             (endian             ),
                .padding            ('0                 ),
                .s_align_s          (s_align_s          ),
                .s_align_m          (s_align_m          ),
                .s_first            (1'b0               ),
                .s_last             (s_last             ),
                .s_data             (s_data             ),
                .s_strb             ('1                 ),
                .s_keep             ('1                 ),
                .s_user_f           ('0                 ),
                .s_user_l           ('0                 ),
                .s_valid            (s_valid            ),
                .s_ready            (s_ready            ),
                .m_first            (                   ),
                .m_last             (m_last             ),
                .m_data             (m_data             ),
                .m_strb             (m_strb             ),
                .m_keep             (                   ),
                .m_user_f           (                   ),
                .m_user_l           (                   ),
                .m_valid            (m_valid            ),
                .m_ready            (m_ready            )
            );
`else
    jelly3_stream_width_convert
            #(
                .UNIT_BITS          (UNIT_BITS          ),
                .unit_t             (unit_t             ),
                .S_NUM              (S_NUM              ),
                .M_NUM              (M_NUM              ),
                .USE_FIRST          (0                  ),
                .USE_LAST           (1                  ),
                .USE_STRB           (1                  ),
                .USE_KEEP           (0                  ),
                .AUTO_FIRST         (1                  ),
                .USE_ALIGN_S        (USE_ALIGN_S        ),
                .USE_ALIGN_M        (USE_ALIGN_M        ),
                .FIRST_OVERWRITE    (0                  ),
                .FIRST_FORCE_LAST   (0                  ),
                .ALIGN_S_BITS       (ALIGN_S_BITS       ),
                .align_s_t          (align_s_t          ),
                .ALIGN_M_BITS       (ALIGN_M_BITS       ),
                .align_m_t          (align_m_t          ),
                .S_REG              (1                  ),
                .M_REG              (1                  )
            )
        u_dut
            (
                .reset              (reset              ),
                .clk                (clk                ),
                .cke                (1'b1               ),
                .endian             (endian             ),
                .padding            ('0                 ),
                .s_align_s          (s_align_s          ),
                .s_align_m          (s_align_m          ),
                .s_first            (1'b0               ),
                .s_last             (s_last             ),
                .s_data             (s_data             ),
                .s_strb             ('1                 ),
                .s_keep             ('1                 ),
                .s_user_f           ('0                 ),
                .s_user_l           ('0                 ),
                .s_valid            (s_valid            ),
                .s_ready            (s_ready            ),
                .m_first            (                   ),
                .m_last             (m_last             ),
                .m_data             (m_data             ),
                .m_strb             (m_strb             ),
                .m_keep             (                   ),
                .m_user_f           (                   ),
                .m_user_l           (                   ),
                .m_valid            (m_valid            ),
                .m_ready            (m_ready            )
            );
`endif


    // -----------------------------
    //  reference
    // -----------------------------

    // 期待する出力ワード
    typedef struct {
        unit_t  [M_NUM-1:0]     data;
        logic   [M_NUM-1:0]     strb;
        logic                   last;
    } exp_t;

    exp_t   exp_q   [$];

    int     seed        = SEED;
    int     error_count = 0;
    int     pkt_gen     = 0;
    int     out_count   = 0;

    function automatic int urand(input int n);
        return int'($unsigned($random(seed)) % n);
    endfunction

    // 時間順で k 番目のユニットのワード内位置
    function automatic int upos(input int k, input int num);
        return ENDIAN ? (num - 1 - k) : k;
    endfunction

    // パケットを生成して期待値を積む
    unit_t  [S_NUM-1:0]     pkt_data    [$];
    int                     pkt_word;
    align_s_t               pkt_align_s;
    align_m_t               pkt_align_m;

    task automatic gen_packet();
        int     len;
        int     as;
        int     am;
        unit_t  units [$];
        int     total;
        int     words;

        len = 1 + urand(PKT_LEN_MAX);
        as  = USE_ALIGN_S ? urand(S_NUM) : 0;
        am  = USE_ALIGN_M ? urand(M_NUM) : 0;

        pkt_data.delete();
        for ( int w = 0; w < len; w++ ) begin
            unit_t [S_NUM-1:0] d;
            for ( int i = 0; i < S_NUM; i++ ) d[i] = unit_t'($random(seed));
            pkt_data.push_back(d);
            for ( int k = 0; k < S_NUM; k++ ) begin
                if ( w == 0 && k < as ) continue;
                units.push_back(d[upos(k, S_NUM)]);
            end
        end
        pkt_word    = 0;
        pkt_align_s = align_s_t'(as);
        pkt_align_m = align_m_t'(am);

        total = am + units.size();
        words = (total + M_NUM - 1) / M_NUM;
        for ( int w = 0; w < words; w++ ) begin
            exp_t e;
            e.data = '0;
            e.strb = '0;
            e.last = (w == words - 1);
            for ( int k = 0; k < M_NUM; k++ ) begin
                int p;
                p = w * M_NUM + k - am;
                if ( p >= 0 && p < units.size() ) begin
                    e.data[upos(k, M_NUM)] = units[p];
                    e.strb[upos(k, M_NUM)] = 1'b1;
                end
            end
            exp_q.push_back(e);
        end
        pkt_gen++;
    endtask

    // input
    always @(posedge clk) begin
        if ( reset ) begin
            s_valid   <= 1'b0;
            s_last    <= 1'b0;
            s_data    <= '0;
            s_align_s <= '0;
            s_align_m <= '0;
            pkt_data.delete();
        end
        else begin
            if ( s_valid && s_ready ) begin
                pkt_word++;
                if ( pkt_word == pkt_data.size() ) begin
                    pkt_data.delete();
                end
            end
            if ( !s_valid || s_ready ) begin
                if ( pkt_data.size() == 0 && pkt_gen < PKT_NUM ) begin
                    gen_packet();
                end
                if ( pkt_data.size() > 0 && urand(100) < VALID_RATE ) begin
                    s_data    <= pkt_data[pkt_word];
                    s_last    <= (pkt_word == pkt_data.size() - 1);
                    s_align_s <= pkt_align_s;
                    s_align_m <= pkt_align_m;
                    s_valid   <= 1'b1;
                end
                else begin
                    s_valid   <= 1'b0;
                end
            end
        end
    end

    // output
    always @(posedge clk) begin
        if ( reset ) begin
            m_ready <= 1'b0;
        end
        else begin
            if ( m_valid && m_ready ) begin
                if ( exp_q.size() == 0 ) begin
                    $display("[ERROR] unexpected output");
                    error_count++;
                end
                else begin
                    exp_t e;
                    bit   ok;
                    e  = exp_q.pop_front();
                    ok = (m_strb === e.strb) && (m_last === e.last);
                    for ( int k = 0; k < M_NUM; k++ ) begin
                        if ( e.strb[k] && m_data[k] !== e.data[k] ) ok = 0;
                    end
                    if ( !ok ) begin
                        if ( error_count < 10 ) begin
                            $display("[ERROR] out=%0d exp data=%h strb=%b last=%b / act data=%h strb=%b last=%b",
                                        out_count, e.data, e.strb, e.last, m_data, m_strb, m_last);
                        end
                        error_count++;
                    end
                end
                out_count++;
            end
            m_ready <= (urand(100) < READY_RATE);
        end
    end

    initial begin
        int cycles = 0;
        @(negedge reset);
        while ( !(pkt_gen == PKT_NUM && pkt_data.size() == 0 && exp_q.size() == 0) && cycles < 1000000 ) begin
            @(posedge clk);
            cycles++;
        end
        repeat (100) @(posedge clk);
        $display("----------------------------------------");
        $display(" packets : %0d  outputs : %0d  remain : %0d", pkt_gen, out_count, exp_q.size());
        $display(" errors  : %0d", error_count);
        if ( error_count == 0 && exp_q.size() == 0 && cycles < 1000000 ) begin
            $display(" RESULT : PASS");
            $display("----------------------------------------");
            $finish;
        end
        else begin
            $display(" RESULT : FAIL");
            $display("----------------------------------------");
            $fatal(1, "test failed");
        end
    end

endmodule


`default_nettype wire


// end of file

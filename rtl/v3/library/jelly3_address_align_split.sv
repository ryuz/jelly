// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none


// アライン跨ぎ分割(2回以上跨ぐのは対象外なので事前に上限制御すること)
module jelly3_address_align_split
        #(
            parameter   bit     BYPASS        = 0                       ,
            parameter   int     USER_BITS     = 1                       ,
            parameter   type    user_t        = logic [USER_BITS-1:0]   ,
            parameter   int     ADDR_BITS     = 32                      ,
            parameter   type    addr_t        = logic [ADDR_BITS-1:0]   ,
            parameter   int     UNIT_SIZE     = 3                       ,   // log2 (0:1byte, 1:2byte, 2:4byte, 3:8byte, ...)
            parameter   int     LEN_BITS      = 8                       ,
            parameter   type    len_t         = logic [LEN_BITS-1:0]    ,
            parameter   bit     LEN_OFFSET    = 1'b1                    ,
            parameter   int     ALIGN         = 12                      ,   // 2^n
            parameter   bit     S_REG         = 1                       
        )
        (
            input   var logic       reset   ,
            input   var logic       clk     ,
            input   var logic       cke     ,
            
            input   var logic       s_first ,
            input   var logic       s_last  ,
            input   var addr_t      s_addr  ,
            input   var len_t       s_len   ,
            input   var user_t      s_user  ,
            input   var logic       s_valid ,
            output  var logic       s_ready ,
            
            output  var logic       m_first ,
            output  var logic       m_last  ,
            output  var addr_t      m_addr  ,
            output  var len_t       m_len   ,
            output  var user_t      m_user  ,
            output  var logic       m_valid ,
            input   var logic       m_ready 
        );
    
    localparam  int     UNIT_ALIGN = ALIGN - UNIT_SIZE;   // 境界内のユニット数の log2 (0 以上であること)
    
    
    generate
    if ( BYPASS ) begin : blk_bypass
        assign  m_first = s_first;
        assign  m_last  = s_last;
        assign  m_addr  = s_addr;
        assign  m_len   = s_len;
        assign  m_user  = s_user;
        assign  m_valid = s_valid;
        assign  s_ready = m_ready;
    end
    else begin : blk_split
        
        // ---------------------------------
        //  Insert FF
        // ---------------------------------
        
        typedef struct packed {
            logic       first;
            logic       last;
            addr_t      addr;
            len_t       len;
            user_t      user;
        } cmd_t;
        
        logic       ff_s_first;
        logic       ff_s_last;
        addr_t      ff_s_addr;
        len_t       ff_s_len;
        user_t      ff_s_user;
        logic       ff_s_valid;
        logic       ff_s_ready;
        
        jelly3_stream_ff
                #(
                    .data_t     (cmd_t  ),
                    .S_REG      (S_REG  ),
                    .M_REG      (0      )
                )
            u_stream_ff_s
                (
                    .reset      (reset  ),
                    .clk        (clk    ),
                    .cke        (cke    ),
                    .s_data     ('{
                                    s_first,
                                    s_last,
                                    s_addr,
                                    s_len,
                                    s_user
                                }),
                    .s_valid    (s_valid),
                    .s_ready    (s_ready),
                    .m_data     ('{
                                    ff_s_first,
                                    ff_s_last,
                                    ff_s_addr,
                                    ff_s_len,
                                    ff_s_user
                                }),
                    .m_valid    (ff_s_valid),
                    .m_ready    (ff_s_ready)
                );
        
        
        // ---------------------------------
        //  Core
        // ---------------------------------
        
        // 境界(2^ALIGN)を跨がなくなるまで繰り返し分割する
        // (1 サイクルに 1 コマンド出力. 分割中は入力を止める)
        
        localparam  int     CNT_BITS = (LEN_BITS > UNIT_ALIGN ? LEN_BITS : UNIT_ALIGN) + 1;
        localparam  type    cnt_t    = logic [CNT_BITS-1:0];
        
        // 分割途中の残り
        logic                       rem_busy;
        addr_t                      rem_addr;
        cnt_t                       rem_cnt;    // 残りユニット数
        logic                       rem_last;
        user_t                      rem_user;
        
        // 今回処理するコマンド
        logic                       src_valid;
        logic                       src_first;
        logic                       src_last;
        addr_t                      src_addr;
        cnt_t                       src_cnt;
        user_t                      src_user;
        
        assign src_valid = rem_busy || ff_s_valid;
        assign src_first = rem_busy ? 1'b0     : ff_s_first;
        assign src_last  = rem_busy ? rem_last : ff_s_last;
        assign src_addr  = rem_busy ? rem_addr : ff_s_addr;
        assign src_cnt   = rem_busy ? rem_cnt  : cnt_t'(ff_s_len) + cnt_t'(LEN_OFFSET);
        assign src_user  = rem_busy ? rem_user : ff_s_user;
        
        // 次の境界までのユニット数 (1 ～ 2^UNIT_ALIGN)
        cnt_t                       unit_addr;
        cnt_t                       room;
        logic                       fit;
        if ( UNIT_ALIGN > 0 ) begin : blk_unit_addr
            assign unit_addr = cnt_t'(src_addr[ALIGN-1:UNIT_SIZE]);
        end
        else begin : blk_unit_addr_zero
            assign unit_addr = '0;
        end
        assign room = (cnt_t'(1) << UNIT_ALIGN) - unit_addr;
        assign fit  = (src_cnt <= room);
        
        logic                       reg_first;
        logic                       reg_last;
        user_t                      reg_user;
        addr_t                      reg_addr;
        len_t                       reg_len;
        logic                       reg_valid;
        
        always_ff @(posedge clk) begin
            if ( reset ) begin
                rem_busy  <= 1'b0;
                rem_addr  <= 'x;
                rem_cnt   <= 'x;
                rem_last  <= 'x;
                rem_user  <= 'x;
                reg_first <= 'x;
                reg_last  <= 'x;
                reg_user  <= 'x;
                reg_addr  <= 'x;
                reg_len   <= 'x;
                reg_valid <= 1'b0;
            end
            else if ( cke && (!m_valid || m_ready) ) begin
                reg_valid <= src_valid;
                reg_first <= src_first;
                reg_addr  <= src_addr;
                reg_user  <= src_user;
                if ( fit ) begin
                    // 残り全部
                    reg_len  <= len_t'(src_cnt - cnt_t'(LEN_OFFSET));
                    reg_last <= src_last;
                    rem_busy <= 1'b0;
                end
                else begin
                    // 境界まで出力して残りを保持
                    reg_len  <= len_t'(room - cnt_t'(LEN_OFFSET));
                    reg_last <= 1'b0;
                    rem_busy <= src_valid;
                    rem_addr <= src_addr + (addr_t'(room) << UNIT_SIZE);
                    rem_cnt  <= src_cnt - room;
                    rem_last <= src_last;
                    rem_user <= src_user;
                end
            end
        end
        
        assign m_first = reg_first;
        assign m_last  = reg_last;
        assign m_user  = reg_user;
        assign m_addr  = reg_addr;
        assign m_len   = reg_len;
        assign m_valid = reg_valid;
        
        assign ff_s_ready = (!m_valid || m_ready) && !rem_busy;
    end
    endgenerate
    
endmodule


`default_nettype wire


// end of file

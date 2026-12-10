// ---------------------------------------------------------------------------
//  Jelly  -- The platform for real-time computing
//
//                                 Copyright (C) 2008-2026 by Ryuji Fuchikami
//                                 https://github.com/ryuz/jelly.git
// ---------------------------------------------------------------------------


`timescale 1ns / 1ps
`default_nettype none



module jelly3_video_synchronous
        #(
            parameter   int     N              = 4                          ,
            parameter   int     WAIT_TIME_BITS = 10                         ,
            parameter   type    wait_time_t    = logic [WAIT_TIME_BITS-1:0] ,
            parameter   int     SYNC_TIME_BITS = 8                          ,
            parameter   type    sync_time_t    = logic [SYNC_TIME_BITS-1:0] 
        )
        (
            jelly3_axi4s_if.s       s_axi4s [N] ,
            jelly3_axi4s_if.m       m_axi4s     ,
            wait_time_t             wait_time   ,
            sync_time_t             sync_time    
        );
    
    localparam int  DATA_BITS = s_axi4s[0].DATA_BITS;
    localparam type data_t    = logic [DATA_BITS-1:0];

    logic   [N-1:0]             s_tuser  ;
    logic   [N-1:0]             s_tlast  ;
    data_t  [N-1:0]             s_tdata  ;
    logic   [N-1:0]             s_tvalid ;
    logic   [N-1:0]             s_tready ;
    for ( genvar i = 0; i < N; i++ ) begin
        assign s_tuser [i] = s_axi4s[i].tuser[0];
        assign s_tlast [i] = s_axi4s[i].tlast   ;
        assign s_tdata [i] = s_axi4s[i].tdata   ;
        assign s_tvalid[i] = s_axi4s[i].tvalid  ;
        assign s_axi4s[i].tready = s_tready[i]  ;
    end

    logic   [N-1:0]             locked          ;
    wait_time_t                 wait_counter    ;
    sync_time_t                 sync_counter    ;
    always_ff @(posedge m_axi4s.aclk) begin
        if ( ~m_axi4s.aresetn ) begin
            locked       <= '0;
            wait_counter <= '0;
            sync_counter <= '0;
        end
        else begin
            if ( |(s_tuser & s_tvalid) ) begin
                // いずれかのフレームスタートが来たら
                locked       <= '0;
                sync_counter <= '0;
                if ( &(s_tuser & s_tvalid) ) begin
                    // すべてのフレームスタートが揃ったらロック
                    locked <= '1;
                end
                else if ( wait_counter >= wait_time ) begin
                    // 待機時間を超えたら来ているものだけでロック
                    locked <= s_tuser & s_tvalid;
                end
                else begin
                    // タイムアウトまで待つ
                    wait_counter <= wait_counter + 1;
                end
            end
            else begin
                wait_counter <= '0;
                if ( (s_tvalid & locked) == locked ) begin
                    // ロックしているものが揃っていれば進める
                    sync_counter <= '0;
                end
                else if ( sync_counter >= sync_time ) begin
                    // 同期タイムアウトしたら来ているものロックだけ残す
                    sync_counter <= '0;
                    locked       <= s_tvalid & locked;
                end
                else begin
                    sync_counter <= sync_counter + 1;
                end
            end
        end
    end

    always_comb begin
        s_tready = '0;
        for ( int i = 0; i < N; i++ ) begin
            if ( locked[i] ) begin
                s_tready[i] = ((s_tvalid & locked) == locked) && (m_axi4s.tvalid && m_axi4s.tready);
            end
            else begin
                // ロックしていない場合はフレーム先頭が来るまで無視してスルーする
                s_tready[i] = ~s_tuser[i];
            end
        end
    end

    always_comb begin
        for ( int i = 0; i < N; i++ ) begin
            m_axi4s.tdata[i*DATA_BITS +: DATA_BITS] = locked[i] ? s_tdata[i] : '0;
        end
    end

    // ロックしている信号はすべて同じサイズの前提
    assign m_axi4s.tuser  = |(s_tuser & locked);
    assign m_axi4s.tlast  = |(s_tlast & locked);

    always_comb begin
        m_axi4s.tvalid = 1'b0;
        if ( locked != 0 ) begin
            if ( |(s_tuser & s_tvalid) ) begin
                // フレーム先頭なら locked が揃っているか確認
                m_axi4s.tvalid = ((s_tuser & s_tvalid & locked) == locked);
            end
            else begin
                // フレーム中は locked が揃っているか確認
                m_axi4s.tvalid = ((s_tvalid & locked) == locked);
            end
        end
    end

endmodule


`default_nettype wire


// end of file

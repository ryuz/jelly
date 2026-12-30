// ---------------------------------------------------------------------------
//  jelly2_dma_stream_write / jelly2_dma_stream_read
//  フレーム先頭アドレス (addr + offset, auto_addr 時は buffer_addr + offset) の
//  自己検証型テストベンチ
//
//  各テストで oneshot を 1 回実行し、最初に発行された AW/AR のアドレスを
//  期待値と比較する。
//  あわせてフレーム完了で IRQ_STATUS が立ち, out_irq が出ることも検査する。
//  (CHECK_IRQ=0 で無効)
//
//  JELLY_V1 を define すると v1 の jelly_dma_stream_write/read を検査する。
// ---------------------------------------------------------------------------

`timescale 1ns / 1ps
`default_nettype none


`ifdef JELLY_V1
`define DUT_DMA_STREAM_WRITE    jelly_dma_stream_write
`define DUT_DMA_STREAM_READ     jelly_dma_stream_read
`else
`define DUT_DMA_STREAM_WRITE    jelly2_dma_stream_write
`define DUT_DMA_STREAM_READ     jelly2_dma_stream_read
`endif


module tb_dma_stream_offset_check
        #(
            parameter   int     ASYNC          = 1,
            parameter   real    WB_PERIOD      = 10.0,
            parameter   real    A_PERIOD       = 7.0,
            parameter   int     AW_BUSY_RATE   = 30,
            parameter   int     W_BUSY_RATE    = 30,
            parameter   int     B_BUSY_RATE    = 30,
            parameter   int     R_BUSY_RATE    = 30,
            parameter   int     SEED           = 1,
            parameter   bit     CHECK_IRQ      = 1,
            parameter   int     TIMEOUT        = 1000000
        );

    localparam  int     N               = 2;
    localparam  int     WB_ADR_WIDTH    = 8;
    localparam  int     WB_DAT_WIDTH    = 32;
    localparam  int     WB_SEL_WIDTH    = WB_DAT_WIDTH / 8;
    localparam  int     DATA_WIDTH      = 32;
    localparam  int     AXI4_ID_WIDTH   = 6;
    localparam  int     AXI4_ADDR_WIDTH = 32;
    localparam  int     AXI4_DATA_SIZE  = 2;
    localparam  int     AXI4_DATA_WIDTH = (8 << AXI4_DATA_SIZE);
    localparam  int     AXI4_STRB_WIDTH = AXI4_DATA_WIDTH / 8;
    localparam  int     AXI4_LEN_WIDTH  = 8;
    localparam  int     AXI4_QOS_WIDTH  = 4;

    // register address
    localparam  bit [WB_ADR_WIDTH-1:0]  ADR_CTL_CONTROL   = 'h04;
    localparam  bit [WB_ADR_WIDTH-1:0]  ADR_CTL_STATUS    = 'h05;
    localparam  bit [WB_ADR_WIDTH-1:0]  ADR_IRQ_ENABLE    = 'h08;
    localparam  bit [WB_ADR_WIDTH-1:0]  ADR_IRQ_STATUS    = 'h09;
    localparam  bit [WB_ADR_WIDTH-1:0]  ADR_IRQ_CLR       = 'h0a;
    localparam  bit [WB_ADR_WIDTH-1:0]  ADR_PARAM_ADDR    = 'h10;
    localparam  bit [WB_ADR_WIDTH-1:0]  ADR_PARAM_OFFSET  = 'h18;
    localparam  bit [WB_ADR_WIDTH-1:0]  ADR_PARAM_LEN_MAX = 'h1c;
    localparam  bit [WB_ADR_WIDTH-1:0]  ADR_PARAM_LEN0    = 'h20;
    localparam  bit [WB_ADR_WIDTH-1:0]  ADR_PARAM_LEN1    = 'h24;
    localparam  bit [WB_ADR_WIDTH-1:0]  ADR_PARAM_STEP1   = 'h25;

    localparam  bit [3:0]   CTL_ENABLE    = 4'b0001;
    localparam  bit [3:0]   CTL_UPDATE    = 4'b0010;
    localparam  bit [3:0]   CTL_ONESHOT   = 4'b0100;
    localparam  bit [3:0]   CTL_AUTO_ADDR = 4'b1000;


    // -----------------------------------------
    //  clock & reset
    // -----------------------------------------

    logic   wb_rst = 1'b1;
    logic   wb_clk = 1'b1;
    logic   a_clk0 = 1'b1;
    logic   aresetn;
    logic   aclk;

    initial #(WB_PERIOD * 20) wb_rst = 1'b0;
    always #(WB_PERIOD / 2.0) wb_clk = ~wb_clk;
    always #(A_PERIOD  / 2.0) a_clk0 = ~a_clk0;

    assign aclk    = ASYNC ? a_clk0 : wb_clk;
    assign aresetn = ~wb_rst;

    int     error_count = 0;

    initial begin
        $dumpfile("tb_dma_stream_offset_check.fst");
        $dumpvars(0, tb_dma_stream_offset_check);
    end


    // -----------------------------------------
    //  buffer manager model
    // -----------------------------------------

    function automatic logic [AXI4_ADDR_WIDTH-1:0] buf_addr_of(int idx);
        return AXI4_ADDR_WIDTH'(32'h0010_0000 * (idx + 1));
    endfunction

    logic                           dmaw_buffer_request;
    logic                           dmaw_buffer_release;
    logic   [AXI4_ADDR_WIDTH-1:0]   dmaw_buffer_addr;
    int                             dmaw_buf_idx = 0;
    int                             dmaw_req_count = 0;

    logic                           dmar_buffer_request;
    logic                           dmar_buffer_release;
    logic   [AXI4_ADDR_WIDTH-1:0]   dmar_buffer_addr;
    int                             dmar_buf_idx = 0;
    int                             dmar_req_count = 0;

    assign dmaw_buffer_addr = buf_addr_of(dmaw_buf_idx);
    assign dmar_buffer_addr = buf_addr_of(dmar_buf_idx);

    always_ff @(posedge wb_clk) begin
        if ( dmaw_buffer_request ) begin
            dmaw_buf_idx   <= (dmaw_buf_idx + 1) % 3;
            dmaw_req_count <= dmaw_req_count + 1;
        end
        if ( dmar_buffer_request ) begin
            dmar_buf_idx   <= (dmar_buf_idx + 1) % 3;
            dmar_req_count <= dmar_req_count + 1;
        end
    end


    // -----------------------------------------
    //  DMA write
    // -----------------------------------------

    logic   [WB_ADR_WIDTH-1:0]      wwb_adr = '0;
    logic   [WB_DAT_WIDTH-1:0]      wwb_dat_i = '0;
    logic   [WB_DAT_WIDTH-1:0]      wwb_dat_o;
    logic                           wwb_we  = 1'b0;
    logic   [WB_SEL_WIDTH-1:0]      wwb_sel = '1;
    logic                           wwb_stb = 1'b0;
    logic                           wwb_ack;
    logic   [0:0]                   dmaw_irq;

    logic   [DATA_WIDTH-1:0]        s_wdata;
    logic                           s_wready;

    logic   [AXI4_ID_WIDTH-1:0]     m_axi4_awid;
    logic   [AXI4_ADDR_WIDTH-1:0]   m_axi4_awaddr;
    logic   [AXI4_LEN_WIDTH-1:0]    m_axi4_awlen;
    logic   [2:0]                   m_axi4_awsize;
    logic   [1:0]                   m_axi4_awburst;
    logic                           m_axi4_awvalid;
    logic                           m_axi4_awready;
    logic   [AXI4_DATA_WIDTH-1:0]   m_axi4_wdata;
    logic   [AXI4_STRB_WIDTH-1:0]   m_axi4_wstrb;
    logic                           m_axi4_wlast;
    logic                           m_axi4_wvalid;
    logic                           m_axi4_wready;
    logic   [AXI4_ID_WIDTH-1:0]     m_axi4_bid;
    logic   [1:0]                   m_axi4_bresp;
    logic                           m_axi4_bvalid;
    logic                           m_axi4_bready;

    always_ff @(posedge aclk) begin
        if ( ~aresetn ) begin
            s_wdata <= '0;
        end
        else if ( s_wready ) begin
            s_wdata <= s_wdata + 1;
        end
    end

    `DUT_DMA_STREAM_WRITE
            #(
                .N                      (N),
                .WB_ASYNC               (ASYNC),
                .WB_ADR_WIDTH           (WB_ADR_WIDTH),
                .WB_DAT_WIDTH           (WB_DAT_WIDTH),
                .WASYNC                 (0),
                .WDATA_WIDTH            (DATA_WIDTH),
                .HAS_WSTRB              (0),
                .HAS_WFIRST             (0),
                .HAS_WLAST              (0),
                .AXI4_ID_WIDTH          (AXI4_ID_WIDTH),
                .AXI4_ADDR_WIDTH        (AXI4_ADDR_WIDTH),
                .AXI4_DATA_SIZE         (AXI4_DATA_SIZE),
                .AXI4_LEN_WIDTH         (AXI4_LEN_WIDTH),
                .AXI4_QOS_WIDTH         (AXI4_QOS_WIDTH)
            )
        i_dma_stream_write
            (
                .endian                 (1'b0),

                .s_wb_rst_i             (wb_rst),
                .s_wb_clk_i             (wb_clk),
                .s_wb_adr_i             (wwb_adr),
                .s_wb_dat_i             (wwb_dat_i),
                .s_wb_dat_o             (wwb_dat_o),
                .s_wb_we_i              (wwb_we),
                .s_wb_sel_i             (wwb_sel),
                .s_wb_stb_i             (wwb_stb),
                .s_wb_ack_o             (wwb_ack),
                .out_irq                (dmaw_irq),

                .buffer_request         (dmaw_buffer_request),
                .buffer_release         (dmaw_buffer_release),
                .buffer_addr            (dmaw_buffer_addr),

                .s_wresetn              (aresetn),
                .s_wclk                 (aclk),
                .s_wdata                (s_wdata),
                .s_wstrb                ('1),
                .s_wfirst               ('0),
                .s_wlast                ('0),
                .s_wvalid               (1'b1),
                .s_wready               (s_wready),

                .m_aresetn              (aresetn),
                .m_aclk                 (aclk),
                .m_axi4_awid            (m_axi4_awid),
                .m_axi4_awaddr          (m_axi4_awaddr),
                .m_axi4_awlen           (m_axi4_awlen),
                .m_axi4_awsize          (m_axi4_awsize),
                .m_axi4_awburst         (m_axi4_awburst),
                .m_axi4_awlock          (),
                .m_axi4_awcache         (),
                .m_axi4_awprot          (),
                .m_axi4_awqos           (),
                .m_axi4_awregion        (),
                .m_axi4_awvalid         (m_axi4_awvalid),
                .m_axi4_awready         (m_axi4_awready),
                .m_axi4_wdata           (m_axi4_wdata),
                .m_axi4_wstrb           (m_axi4_wstrb),
                .m_axi4_wlast           (m_axi4_wlast),
                .m_axi4_wvalid          (m_axi4_wvalid),
                .m_axi4_wready          (m_axi4_wready),
                .m_axi4_bid             (m_axi4_bid),
                .m_axi4_bresp           (m_axi4_bresp),
                .m_axi4_bvalid          (m_axi4_bvalid),
                .m_axi4_bready          (m_axi4_bready)
            );

    tb_axi4_wslave_checker
            #(
                .ID_WIDTH               (AXI4_ID_WIDTH),
                .ADDR_WIDTH             (AXI4_ADDR_WIDTH),
                .DATA_SIZE              (AXI4_DATA_SIZE),
                .LEN_WIDTH              (AXI4_LEN_WIDTH),
                .ALIGN                  (12),
                .AW_BUSY_RATE           (AW_BUSY_RATE),
                .W_BUSY_RATE            (W_BUSY_RATE),
                .B_BUSY_RATE            (B_BUSY_RATE),
                .B_DELAY_MAX            (4),
                .SEED                   (SEED)
            )
        i_wslave
            (
                .aresetn                (aresetn),
                .aclk                   (aclk),
                .awid                   (m_axi4_awid),
                .awaddr                 (m_axi4_awaddr),
                .awlen                  (m_axi4_awlen),
                .awsize                 (m_axi4_awsize),
                .awburst                (m_axi4_awburst),
                .awvalid                (m_axi4_awvalid),
                .awready                (m_axi4_awready),
                .wdata                  (m_axi4_wdata),
                .wstrb                  (m_axi4_wstrb),
                .wlast                  (m_axi4_wlast),
                .wvalid                 (m_axi4_wvalid),
                .wready                 (m_axi4_wready),
                .bid                    (m_axi4_bid),
                .bresp                  (m_axi4_bresp),
                .bvalid                 (m_axi4_bvalid),
                .bready                 (m_axi4_bready)
            );


    // -----------------------------------------
    //  DMA read
    // -----------------------------------------

    logic   [WB_ADR_WIDTH-1:0]      rwb_adr = '0;
    logic   [WB_DAT_WIDTH-1:0]      rwb_dat_i = '0;
    logic   [WB_DAT_WIDTH-1:0]      rwb_dat_o;
    logic                           rwb_we  = 1'b0;
    logic   [WB_SEL_WIDTH-1:0]      rwb_sel = '1;
    logic                           rwb_stb = 1'b0;
    logic                           rwb_ack;
    logic   [0:0]                   dmar_irq;

    logic   [AXI4_ID_WIDTH-1:0]     m_axi4_arid;
    logic   [AXI4_ADDR_WIDTH-1:0]   m_axi4_araddr;
    logic   [AXI4_LEN_WIDTH-1:0]    m_axi4_arlen;
    logic   [2:0]                   m_axi4_arsize;
    logic   [1:0]                   m_axi4_arburst;
    logic                           m_axi4_arvalid;
    logic                           m_axi4_arready;
    logic   [AXI4_ID_WIDTH-1:0]     m_axi4_rid;
    logic   [AXI4_DATA_WIDTH-1:0]   m_axi4_rdata;
    logic   [1:0]                   m_axi4_rresp;
    logic                           m_axi4_rlast;
    logic                           m_axi4_rvalid;
    logic                           m_axi4_rready;

    `DUT_DMA_STREAM_READ
            #(
                .N                      (N),
                .WB_ASYNC               (ASYNC),
                .WB_ADR_WIDTH           (WB_ADR_WIDTH),
                .WB_DAT_WIDTH           (WB_DAT_WIDTH),
                .RASYNC                 (0),
                .RDATA_WIDTH            (DATA_WIDTH),
                .HAS_RFIRST             (0),
                .HAS_RLAST              (0),
                .AXI4_ID_WIDTH          (AXI4_ID_WIDTH),
                .AXI4_ADDR_WIDTH        (AXI4_ADDR_WIDTH),
                .AXI4_DATA_SIZE         (AXI4_DATA_SIZE),
                .AXI4_LEN_WIDTH         (AXI4_LEN_WIDTH),
                .AXI4_QOS_WIDTH         (AXI4_QOS_WIDTH)
            )
        i_dma_stream_read
            (
                .endian                 (1'b0),

                .s_wb_rst_i             (wb_rst),
                .s_wb_clk_i             (wb_clk),
                .s_wb_adr_i             (rwb_adr),
                .s_wb_dat_i             (rwb_dat_i),
                .s_wb_dat_o             (rwb_dat_o),
                .s_wb_we_i              (rwb_we),
                .s_wb_sel_i             (rwb_sel),
                .s_wb_stb_i             (rwb_stb),
                .s_wb_ack_o             (rwb_ack),
                .out_irq                (dmar_irq),

                .buffer_request         (dmar_buffer_request),
                .buffer_release         (dmar_buffer_release),
                .buffer_addr            (dmar_buffer_addr),

                .s_rresetn              (aresetn),
                .s_rclk                 (aclk),
                .s_rdata                (),
                .s_rfirst               (),
                .s_rlast                (),
                .s_rvalid               (),
                .s_rready               (1'b1),

                .m_aresetn              (aresetn),
                .m_aclk                 (aclk),
                .m_axi4_arid            (m_axi4_arid),
                .m_axi4_araddr          (m_axi4_araddr),
                .m_axi4_arlen           (m_axi4_arlen),
                .m_axi4_arsize          (m_axi4_arsize),
                .m_axi4_arburst         (m_axi4_arburst),
                .m_axi4_arlock          (),
                .m_axi4_arcache         (),
                .m_axi4_arprot          (),
                .m_axi4_arqos           (),
                .m_axi4_arregion        (),
                .m_axi4_arvalid         (m_axi4_arvalid),
                .m_axi4_arready         (m_axi4_arready),
                .m_axi4_rid             (m_axi4_rid),
                .m_axi4_rdata           (m_axi4_rdata),
                .m_axi4_rresp           (m_axi4_rresp),
                .m_axi4_rlast           (m_axi4_rlast),
                .m_axi4_rvalid          (m_axi4_rvalid),
                .m_axi4_rready          (m_axi4_rready)
            );

    // 簡易 AXI4 read slave (rdata はアドレス値)
    typedef struct {
        logic   [AXI4_ID_WIDTH-1:0]     id;
        logic   [AXI4_ADDR_WIDTH-1:0]   addr;
        int                             len;
    } ar_t;

    ar_t    ar_que[$];
    int     r_beat = 0;
    int     ar_count = 0;

    always_ff @(posedge aclk) begin
        if ( ~aresetn ) begin
            m_axi4_arready <= 1'b0;
            m_axi4_rvalid  <= 1'b0;
            m_axi4_rlast   <= 1'b0;
            m_axi4_rid     <= '0;
            m_axi4_rdata   <= '0;
            m_axi4_rresp   <= '0;
            r_beat         <= 0;
        end
        else begin
            m_axi4_arready <= ($urandom_range(99) >= R_BUSY_RATE);
            if ( m_axi4_arvalid && m_axi4_arready ) begin
                ar_que.push_back('{m_axi4_arid, m_axi4_araddr, int'(m_axi4_arlen)});
                ar_count <= ar_count + 1;
                if ( (m_axi4_araddr >> 12) != ((m_axi4_araddr + ((m_axi4_arlen + 1) << AXI4_DATA_SIZE) - 1) >> 12) ) begin
                    $display("[ERROR] AR crosses 4K boundary: addr=%h len=%0d", m_axi4_araddr, m_axi4_arlen);
                    error_count++;
                end
            end

            if ( m_axi4_rvalid && m_axi4_rready ) begin
                m_axi4_rvalid <= 1'b0;
            end
            if ( (!m_axi4_rvalid || m_axi4_rready) && ar_que.size() > 0 && $urandom_range(99) >= R_BUSY_RATE ) begin
                m_axi4_rvalid <= 1'b1;
                m_axi4_rid    <= ar_que[0].id;
                m_axi4_rdata  <= AXI4_DATA_WIDTH'(ar_que[0].addr + (r_beat << AXI4_DATA_SIZE));
                m_axi4_rlast  <= (r_beat == ar_que[0].len);
                if ( r_beat == ar_que[0].len ) begin
                    r_beat <= 0;
                    void'(ar_que.pop_front());
                end
                else begin
                    r_beat <= r_beat + 1;
                end
            end
        end
    end


    // -----------------------------------------
    //  first address monitor
    // -----------------------------------------

    logic                           w_capture = 1'b0;
    logic                           w_captured;
    logic   [AXI4_ADDR_WIDTH-1:0]   w_first_addr;
    logic                           r_capture = 1'b0;
    logic                           r_captured;
    logic   [AXI4_ADDR_WIDTH-1:0]   r_first_addr;

    always_ff @(posedge aclk) begin
        if ( !w_capture ) begin
            w_captured <= 1'b0;
        end
        else if ( !w_captured && m_axi4_awvalid && m_axi4_awready ) begin
            w_captured   <= 1'b1;
            w_first_addr <= m_axi4_awaddr;
        end

        if ( !r_capture ) begin
            r_captured <= 1'b0;
        end
        else if ( !r_captured && m_axi4_arvalid && m_axi4_arready ) begin
            r_captured   <= 1'b1;
            r_first_addr <= m_axi4_araddr;
        end
    end


    // -----------------------------------------
    //  wishbone access
    // -----------------------------------------

    task automatic wb_write(input bit is_read_dma, input logic [WB_ADR_WIDTH-1:0] adr, input logic [WB_DAT_WIDTH-1:0] dat);
        @(posedge wb_clk);
        if ( is_read_dma ) begin
            rwb_adr <= adr; rwb_dat_i <= dat; rwb_we <= 1'b1; rwb_stb <= 1'b1;
            @(posedge wb_clk);
            rwb_we <= 1'b0; rwb_stb <= 1'b0;
        end
        else begin
            wwb_adr <= adr; wwb_dat_i <= dat; wwb_we <= 1'b1; wwb_stb <= 1'b1;
            @(posedge wb_clk);
            wwb_we <= 1'b0; wwb_stb <= 1'b0;
        end
    endtask

    task automatic wb_read(input bit is_read_dma, input logic [WB_ADR_WIDTH-1:0] adr, output logic [WB_DAT_WIDTH-1:0] dat);
        @(posedge wb_clk);
        if ( is_read_dma ) begin
            rwb_adr <= adr; rwb_we <= 1'b0; rwb_stb <= 1'b1;
            @(posedge wb_clk);
            dat = rwb_dat_o;
            rwb_stb <= 1'b0;
        end
        else begin
            wwb_adr <= adr; wwb_we <= 1'b0; wwb_stb <= 1'b1;
            @(posedge wb_clk);
            dat = wwb_dat_o;
            wwb_stb <= 1'b0;
        end
    endtask


    // -----------------------------------------
    //  test sequence
    // -----------------------------------------

    function automatic string dma_name(bit is_read_dma);
        return is_read_dma ? "dma_read " : "dma_write";
    endfunction

    task automatic run_frame(
                input bit                           is_read_dma,
                input string                        name,
                input logic [3:0]                   ctl,
                input logic [AXI4_ADDR_WIDTH-1:0]   exp_addr
            );
        logic   [WB_DAT_WIDTH-1:0]      rdata;
        logic   [AXI4_ADDR_WIDTH-1:0]   got;
        int                             t;

        // IRQ クリア
        wb_write(is_read_dma, ADR_IRQ_CLR, 1);
        check_irq(is_read_dma, {name, " irq-clear"}, 1'b0);

        if ( is_read_dma ) r_capture = 1'b1; else w_capture = 1'b1;
        wb_write(is_read_dma, ADR_CTL_CONTROL, WB_DAT_WIDTH'(ctl));

        // 完了待ち (oneshot で enable が落ち、status が 0 になる)
        t = 0;
        do begin
            repeat (16) @(posedge wb_clk);
            wb_read(is_read_dma, ADR_CTL_CONTROL, rdata);
            t += 17;
            if ( rdata[0] == 1'b0 ) begin
                wb_read(is_read_dma, ADR_CTL_STATUS, rdata);
                if ( rdata[0] == 1'b0 ) break;
            end
        end while ( t < TIMEOUT / 10 );

        if ( t >= TIMEOUT / 10 ) begin
            $display("[ERROR] %s %s: timeout", dma_name(is_read_dma), name);
            error_count++;
        end
        else begin
            repeat (4) @(posedge wb_clk);
            if ( is_read_dma ) got = r_first_addr; else got = w_first_addr;
            if ( !(is_read_dma ? r_captured : w_captured) ) begin
                $display("[ERROR] %s %s: no AW/AR issued", dma_name(is_read_dma), name);
                error_count++;
            end
            else if ( got !== exp_addr ) begin
                $display("[ERROR] %s %s: first addr = 0x%08h (expected 0x%08h)", dma_name(is_read_dma), name, got, exp_addr);
                error_count++;
            end
            else begin
                $display("[OK]    %s %s: first addr = 0x%08h", dma_name(is_read_dma), name, got);
            end
            check_irq(is_read_dma, {name, " irq-done "}, 1'b1);
        end

        if ( is_read_dma ) r_capture = 1'b0; else w_capture = 1'b0;
        repeat (4) @(posedge wb_clk);
    endtask

    task automatic check_irq(input bit is_read_dma, input string name, input logic exp);
        logic   [WB_DAT_WIDTH-1:0]  rdata;
        logic                       irq;
        if ( !CHECK_IRQ ) return;
        wb_read(is_read_dma, ADR_IRQ_STATUS, rdata);
        irq = is_read_dma ? dmar_irq[0] : dmaw_irq[0];
        if ( rdata[0] !== exp || irq !== exp ) begin
            $display("[ERROR] %s %s: irq_status=%b out_irq=%b (expected %b)", dma_name(is_read_dma), name, rdata[0], irq, exp);
            error_count++;
        end
    endtask

    task automatic run_tests(input bit is_read_dma);
        int buf_idx;

        wb_write(is_read_dma, ADR_IRQ_ENABLE, 1);

        // 1 フレーム = 64 word x 4 line
        wb_write(is_read_dma, ADR_PARAM_LEN_MAX, 15);
        wb_write(is_read_dma, ADR_PARAM_LEN0,    64*4 - 1);     // bytes - 1
        wb_write(is_read_dma, ADR_PARAM_LEN1,    4 - 1);
        wb_write(is_read_dma, ADR_PARAM_STEP1,   'h400);

        // test1: auto_addr なし, update あり
        wb_write(is_read_dma, ADR_PARAM_ADDR,   'h0000_1000);
        wb_write(is_read_dma, ADR_PARAM_OFFSET, 'h40);
        run_frame(is_read_dma, "test1 update            ", CTL_ENABLE | CTL_ONESHOT | CTL_UPDATE, 32'h0000_1040);

        // test2: auto_addr, update なし (offset は shadow の 0x40)
        buf_idx = is_read_dma ? dmar_buf_idx : dmaw_buf_idx;
        run_frame(is_read_dma, "test2 auto_addr         ", CTL_ENABLE | CTL_ONESHOT | CTL_AUTO_ADDR,
                  buf_addr_of(buf_idx) + 32'h40);

        // test3: auto_addr + update で offset を変更 (更新後の offset が使われること)
        wb_write(is_read_dma, ADR_PARAM_OFFSET, 'h200);
        buf_idx = is_read_dma ? dmar_buf_idx : dmaw_buf_idx;
        run_frame(is_read_dma, "test3 auto_addr+update  ", CTL_ENABLE | CTL_ONESHOT | CTL_AUTO_ADDR | CTL_UPDATE,
                  buf_addr_of(buf_idx) + 32'h200);

        // test4: auto_addr, update なし (offset は shadow の 0x200)
        buf_idx = is_read_dma ? dmar_buf_idx : dmaw_buf_idx;
        run_frame(is_read_dma, "test4 auto_addr         ", CTL_ENABLE | CTL_ONESHOT | CTL_AUTO_ADDR,
                  buf_addr_of(buf_idx) + 32'h200);

        // test5: auto_addr なしに戻す (param addr + offset)
        wb_write(is_read_dma, ADR_PARAM_OFFSET, 'h80);
        run_frame(is_read_dma, "test5 update            ", CTL_ENABLE | CTL_ONESHOT | CTL_UPDATE, 32'h0000_1080);
    endtask

    initial begin
        void'($urandom(SEED));
        @(negedge wb_rst);
        repeat (20) @(posedge wb_clk);

        fork
            run_tests(1'b0);
            run_tests(1'b1);
        join

        repeat (100) @(posedge wb_clk);

        if ( dmaw_req_count != 3 ) begin
            $display("[ERROR] dma_write buffer_request count = %0d (expected 3)", dmaw_req_count);
            error_count++;
        end
        if ( dmar_req_count != 3 ) begin
            $display("[ERROR] dma_read  buffer_request count = %0d (expected 3)", dmar_req_count);
            error_count++;
        end

        $display("----------------------------------------");
        $display("  AW count       : %0d", i_wslave.aw_count);
        $display("  AR count       : %0d", ar_count);
        $display("  slave errors   : %0d", i_wslave.error_count);
        $display("  errors         : %0d", error_count);
        if ( error_count == 0 && i_wslave.error_count == 0 ) begin
            $display("  RESULT : PASS");
            $finish;
        end
        else begin
            $display("  RESULT : FAIL");
            $fatal(1, "test failed");
        end
    end

    // global timeout
    initial begin
        #(WB_PERIOD * TIMEOUT);
        $display("[ERROR] global timeout");
        $display("  RESULT : FAIL");
        $fatal(1, "timeout");
    end

endmodule


`default_nettype wire

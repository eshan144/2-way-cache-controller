`timescale 1ns/1ps

module cache_top #(
    parameter int ADDR_WIDTH = 32,
    parameter int DATA_WIDTH = 32,
    parameter int CACHE_SIZE = 8192,
    parameter int BLOCK_SIZE = 32,
    parameter int NUM_WAYS   = 2,
    
    localparam int NUM_SETS         = CACHE_SIZE / (NUM_WAYS * BLOCK_SIZE),
    localparam int OFFSET_BITS       = $clog2(BLOCK_SIZE),
    localparam int INDEX_BITS        = $clog2(NUM_SETS),
    localparam int TAG_BITS          = ADDR_WIDTH - INDEX_BITS - OFFSET_BITS,
    localparam int WORDS_PER_BLOCK   = BLOCK_SIZE / (DATA_WIDTH / 8),
    localparam int BLOCK_DATA_WIDTH  = BLOCK_SIZE * 8,
    localparam int WORD_OFFSET_BITS  = $clog2(WORDS_PER_BLOCK)
)(
    input  logic clk,
    input  logic rst_n,

    // CPU Interface
    input  logic                     cpu_valid,
    input  logic                     cpu_write,
    input  logic [ADDR_WIDTH-1:0]    cpu_addr,
    input  logic [DATA_WIDTH-1:0]    cpu_wdata,
    output logic                     cpu_ready,
    output logic [DATA_WIDTH-1:0]    cpu_rdata,

    // Memory Interface
    output logic                     mem_valid,
    output logic                     mem_write,
    output logic [ADDR_WIDTH-1:0]    mem_addr,
    output logic [BLOCK_DATA_WIDTH-1:0] mem_wdata,
    input  logic                     mem_ready,
    input  logic [BLOCK_DATA_WIDTH-1:0] mem_rdata
);

    // MSB/LSB ranges for address slicing to prevent dynamic select issues in iverilog
    localparam int INDEX_MSB = OFFSET_BITS + INDEX_BITS - 1;
    localparam int INDEX_LSB = OFFSET_BITS;
    localparam int TAG_MSB   = ADDR_WIDTH - 1;
    localparam int TAG_LSB   = OFFSET_BITS + INDEX_BITS;

    // FSM States
    typedef enum logic [3:0] {
        IDLE,
        CHECK_TAG,
        CACHE_HIT,
        CACHE_HIT_READ,
        CACHE_MISS,
        WRITE_BACK,
        WRITE_BACK_READ,
        MEMORY_READ,
        CACHE_FILL,
        RESPOND
    } state_t;

    state_t state, next_state;

    // Registers to capture CPU request details
    logic [ADDR_WIDTH-1:0] req_addr;
    logic                  req_write;
    logic [DATA_WIDTH-1:0] req_wdata;

    // Decoded fields of registered request address
    logic [TAG_BITS-1:0]        req_tag;
    logic [INDEX_BITS-1:0]       req_index;
    logic [OFFSET_BITS-1:0]      req_offset;
    logic [WORD_OFFSET_BITS-1:0] req_word_offset;

    address_decoder #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .CACHE_SIZE(CACHE_SIZE),
        .BLOCK_SIZE(BLOCK_SIZE),
        .NUM_WAYS(NUM_WAYS)
    ) addr_dec (
        .addr(req_addr),
        .tag(req_tag),
        .index(req_index),
        .offset(req_offset)
    );

    // Offset in bytes mapped to word offset
    assign req_word_offset = req_offset[OFFSET_BITS-1 : OFFSET_BITS - WORD_OFFSET_BITS];

    // Tag Array Signals
    logic [INDEX_BITS-1:0]        tag_rd_set_idx;
    logic [NUM_WAYS*TAG_BITS-1:0] tag_rd_tag;
    logic [NUM_WAYS-1:0]          tag_rd_valid;
    logic [NUM_WAYS-1:0]          tag_rd_dirty;
    logic                         tag_wr_en;
    logic [INDEX_BITS-1:0]        tag_wr_set_idx;
    logic [$clog2(NUM_WAYS)-1:0]  tag_wr_way_idx;
    logic [TAG_BITS-1:0]          tag_wr_tag;
    logic                         tag_wr_valid;
    logic                         tag_wr_dirty;

    tag_array #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .CACHE_SIZE(CACHE_SIZE),
        .BLOCK_SIZE(BLOCK_SIZE),
        .NUM_WAYS(NUM_WAYS)
    ) tags (
        .clk(clk),
        .rst_n(rst_n),
        .rd_set_idx(tag_rd_set_idx),
        .rd_tag(tag_rd_tag),
        .rd_valid(tag_rd_valid),
        .rd_dirty(tag_rd_dirty),
        .wr_en(tag_wr_en),
        .wr_set_idx(tag_wr_set_idx),
        .wr_way_idx(tag_wr_way_idx),
        .wr_tag(tag_wr_tag),
        .wr_valid(tag_wr_valid),
        .wr_dirty(tag_wr_dirty)
    );

    // Data Array Signals
    logic [INDEX_BITS-1:0]       data_set_idx;
    logic [$clog2(NUM_WAYS)-1:0] data_way_idx;
    logic [WORD_OFFSET_BITS-1:0] data_word_offset;
    logic                        data_wr_word_en;
    logic [DATA_WIDTH-1:0]       data_wr_word_data;
    logic [DATA_WIDTH-1:0]       data_rd_word_data;
    logic                        data_wr_block_en;
    logic [BLOCK_DATA_WIDTH-1:0] data_wr_block_data;
    logic [BLOCK_DATA_WIDTH-1:0] data_rd_block_data;

    data_array #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .DATA_WIDTH(DATA_WIDTH),
        .CACHE_SIZE(CACHE_SIZE),
        .BLOCK_SIZE(BLOCK_SIZE),
        .NUM_WAYS(NUM_WAYS)
    ) data (
        .clk(clk),
        .set_idx(data_set_idx),
        .way_idx(data_way_idx),
        .word_offset(data_word_offset),
        .wr_word_en(data_wr_word_en),
        .wr_word_data(data_wr_word_data),
        .rd_word_data(data_rd_word_data),
        .wr_block_en(data_wr_block_en),
        .wr_block_data(data_wr_block_data),
        .rd_block_data(data_rd_block_data)
    );

    // LRU Array Signals
    logic [INDEX_BITS-1:0] lru_set_idx;
    logic                  lru_access_way;
    logic                  lru_update_en;
    logic                  lru_way;

    lru_array #(
        .NUM_SETS(NUM_SETS)
    ) lru (
        .clk(clk),
        .rst_n(rst_n),
        .set_idx(lru_set_idx),
        .access_way(lru_access_way),
        .update_en(lru_update_en),
        .lru_way(lru_way)
    );

    logic [TAG_BITS-1:0] tag_way0;
    logic [TAG_BITS-1:0] tag_way1;
    assign tag_way0 = tag_rd_tag >> (0 * TAG_BITS);
    assign tag_way1 = tag_rd_tag >> (1 * TAG_BITS);

    // Hit evaluation
    logic hit_way0, hit_way1;
    logic cache_hit;
    logic hit_way_idx;

    assign hit_way0 = tag_rd_valid[0] && (tag_way0 == req_tag);
    assign hit_way1 = tag_rd_valid[1] && (tag_way1 == req_tag);
    assign cache_hit = hit_way0 || hit_way1;
    assign hit_way_idx = hit_way1 ? 1'b1 : 1'b0;

    // Victim Selection logic using continuous assignments to bypass iverilog always_comb bugs
    logic victim_way;
    logic victim_way_reg;
    logic victim_valid;
    logic victim_dirty;
    assign victim_way = !tag_rd_valid[0] ? 1'b0 : (!tag_rd_valid[1] ? 1'b1 : lru_way);
    assign victim_valid = tag_rd_valid >> victim_way_reg;
    assign victim_dirty = tag_rd_dirty >> victim_way_reg;

    // Combinational helpers using shifts to avoid dynamic part-select compiler errors
    logic [DATA_WIDTH-1:0] mem_rdata_word;
    assign mem_rdata_word = mem_rdata >> (req_word_offset * 32);

    logic [BLOCK_DATA_WIDTH-1:0] write_mask;
    logic [BLOCK_DATA_WIDTH-1:0] write_shifted;
    assign write_mask = 256'hFFFFFFFF << (req_word_offset * 32);
    assign write_shifted = 256'(req_wdata) << (req_word_offset * 32);

    logic [BLOCK_DATA_WIDTH-1:0] merged_block_data;
    assign merged_block_data = (mem_rdata & ~write_mask) | write_shifted;

    // Extract victim tag using shifts
    logic [TAG_BITS-1:0] victim_tag;
    assign victim_tag = tag_rd_tag >> (victim_way_reg * TAG_BITS);

    // Temporary storage for read data output during respond state
    logic [DATA_WIDTH-1:0] rd_data_reg;

    // FSM State Register & Input capture
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= IDLE;
            req_addr <= '0;
            req_write <= 1'b0;
            req_wdata <= '0;
            victim_way_reg <= 1'b0;
            rd_data_reg <= '0;
        end else begin
            state <= next_state;
            if (state == IDLE && cpu_valid) begin
                req_addr  <= cpu_addr;
                req_write <= cpu_write;
                req_wdata <= cpu_wdata;
            end
            if (state == CHECK_TAG && !cache_hit) begin
                victim_way_reg <= victim_way;
            end
            if (state == CACHE_HIT_READ && !req_write) begin
                rd_data_reg <= data_rd_word_data;
            end
            if (state == CACHE_FILL && !req_write) begin
                rd_data_reg <= mem_rdata_word;
            end
        end
    end

    // FSM Combinational Transitions and Control Outputs
    always_comb begin
        next_state = state;
        
        cpu_ready = 1'b0;
        cpu_rdata = '0;
        
        mem_valid = 1'b0;
        mem_write = 1'b0;
        mem_addr = '0;
        mem_wdata = '0;

        tag_rd_set_idx = req_index;
        tag_wr_en = 1'b0;
        tag_wr_set_idx = req_index;
        tag_wr_way_idx = '0;
        tag_wr_tag = req_tag;
        tag_wr_valid = 1'b0;
        tag_wr_dirty = 1'b0;

        data_set_idx = req_index;
        data_way_idx = '0;
        data_word_offset = req_word_offset;
        data_wr_word_en = 1'b0;
        data_wr_word_data = req_wdata;
        data_wr_block_en = 1'b0;
        data_wr_block_data = '0;

        lru_set_idx = req_index;
        lru_access_way = '0;
        lru_update_en = 1'b0;

        case (state)
            IDLE: begin
                tag_rd_set_idx = cpu_addr >> INDEX_LSB;
                if (cpu_valid) begin
                    next_state = CHECK_TAG;
                end
            end

            CHECK_TAG: begin
                if (cache_hit) begin
                    next_state = CACHE_HIT;
                end else begin
                    next_state = CACHE_MISS;
                end
            end

            CACHE_HIT: begin
                data_way_idx = hit_way_idx;
                lru_access_way = hit_way_idx;
                lru_update_en = 1'b1;
                
                if (req_write) begin
                    data_wr_word_en = 1'b1;
                    tag_wr_en = 1'b1;
                    tag_wr_way_idx = hit_way_idx;
                    tag_wr_tag = req_tag;
                    tag_wr_valid = 1'b1;
                    tag_wr_dirty = 1'b1;
                    next_state = RESPOND;
                end else begin
                    next_state = CACHE_HIT_READ;
                end
            end

            CACHE_HIT_READ: begin
                data_way_idx = hit_way_idx;
                next_state = RESPOND;
            end

            CACHE_MISS: begin
                if (tag_rd_valid[victim_way_reg] && tag_rd_dirty[victim_way_reg]) begin
                    next_state = WRITE_BACK;
                end else begin
                    next_state = MEMORY_READ;
                end
            end

            WRITE_BACK: begin
                data_way_idx = victim_way_reg;
                next_state = WRITE_BACK_READ;
            end

            WRITE_BACK_READ: begin
                data_way_idx = victim_way_reg;
                mem_valid = 1'b1;
                mem_write = 1'b1;
                mem_addr = {victim_tag, req_index, {OFFSET_BITS{1'b0}}};
                mem_wdata = data_rd_block_data;
                
                if (mem_ready) begin
                    next_state = MEMORY_READ;
                end
            end

            MEMORY_READ: begin
                mem_valid = 1'b1;
                mem_write = 1'b0;
                mem_addr = {req_tag, req_index, {OFFSET_BITS{1'b0}}};
                
                if (mem_ready) begin
                    next_state = CACHE_FILL;
                end
            end

            CACHE_FILL: begin
                data_way_idx = victim_way_reg;
                data_wr_block_en = 1'b1;
                tag_wr_en = 1'b1;
                tag_wr_way_idx = victim_way_reg;
                tag_wr_tag = req_tag;
                tag_wr_valid = 1'b1;
                
                lru_access_way = victim_way_reg;
                lru_update_en = 1'b1;

                if (req_write) begin
                    tag_wr_dirty = 1'b1;
                    data_wr_block_data = merged_block_data;
                end else begin
                    tag_wr_dirty = 1'b0;
                    data_wr_block_data = mem_rdata;
                end

                next_state = RESPOND;
            end

            RESPOND: begin
                cpu_ready = 1'b1;
                cpu_rdata = rd_data_reg;
                next_state = IDLE;
            end

            default: next_state = IDLE;
        endcase
    end

endmodule

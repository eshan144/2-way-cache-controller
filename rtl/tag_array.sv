`timescale 1ns/1ps

module tag_array #(
    parameter int ADDR_WIDTH = 32,
    parameter int CACHE_SIZE = 8192,
    parameter int BLOCK_SIZE = 32,
    parameter int NUM_WAYS   = 2,
    localparam int NUM_SETS = CACHE_SIZE / (NUM_WAYS * BLOCK_SIZE),
    localparam int OFFSET_BITS = $clog2(BLOCK_SIZE),
    localparam int INDEX_BITS = $clog2(NUM_SETS),
    localparam int TAG_BITS = ADDR_WIDTH - INDEX_BITS - OFFSET_BITS
)(
    input  logic clk,
    input  logic rst_n,

    // Read interface (Flat vectors to prevent iverilog port array bugs)
    input  logic [INDEX_BITS-1:0]        rd_set_idx,
    output logic [NUM_WAYS*TAG_BITS-1:0] rd_tag,
    output logic [NUM_WAYS-1:0]          rd_valid,
    output logic [NUM_WAYS-1:0]          rd_dirty,

    // Write interface
    input  logic                   wr_en,
    input  logic [INDEX_BITS-1:0]  wr_set_idx,
    input  logic [$clog2(NUM_WAYS)-1:0] wr_way_idx,
    input  logic [TAG_BITS-1:0]    wr_tag,
    input  logic                   wr_valid,
    input  logic                   wr_dirty
);

    // Storage
    logic [TAG_BITS-1:0] tags    [NUM_SETS][NUM_WAYS];
    logic                valids  [NUM_SETS][NUM_WAYS];
    logic                dirties [NUM_SETS][NUM_WAYS];

    // Synchronous clocked read logic (assigned to flat vectors)
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rd_tag   <= '0;
            rd_valid <= '0;
            rd_dirty <= '0;
        end else begin
            rd_valid[0] <= valids[rd_set_idx][0];
            rd_dirty[0] <= dirties[rd_set_idx][0];
            rd_tag[0 * TAG_BITS +: TAG_BITS] <= tags[rd_set_idx][0];
            
            rd_valid[1] <= valids[rd_set_idx][1];
            rd_dirty[1] <= dirties[rd_set_idx][1];
            rd_tag[1 * TAG_BITS +: TAG_BITS] <= tags[rd_set_idx][1];
        end
    end

    // Write & Reset logic (Synchronous)
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int s = 0; s < NUM_SETS; s++) begin
                for (int w = 0; w < NUM_WAYS; w++) begin
                    valids[s][w]  <= 1'b0;
                    dirties[s][w] <= 1'b0;
                end
            end
        end else begin
            if (wr_en) begin
                tags[wr_set_idx][wr_way_idx]    <= wr_tag;
                valids[wr_set_idx][wr_way_idx]  <= wr_valid;
                dirties[wr_set_idx][wr_way_idx] <= wr_dirty;
            end
        end
    end

endmodule

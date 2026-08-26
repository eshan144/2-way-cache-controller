`timescale 1ns/1ps

module data_array #(
    parameter int ADDR_WIDTH = 32,
    parameter int DATA_WIDTH = 32,
    parameter int CACHE_SIZE = 8192,
    parameter int BLOCK_SIZE = 32,
    parameter int NUM_WAYS   = 2,
    localparam int NUM_SETS = CACHE_SIZE / (NUM_WAYS * BLOCK_SIZE),
    localparam int WORDS_PER_BLOCK = BLOCK_SIZE / (DATA_WIDTH / 8),
    localparam int BLOCK_DATA_WIDTH = BLOCK_SIZE * 8,
    localparam int INDEX_BITS = $clog2(NUM_SETS),
    localparam int WORD_OFFSET_BITS = $clog2(WORDS_PER_BLOCK)
)(
    input  logic clk,
    
    // Address/Control
    input  logic [INDEX_BITS-1:0]       set_idx,
    input  logic [$clog2(NUM_WAYS)-1:0] way_idx,
    input  logic [WORD_OFFSET_BITS-1:0] word_offset,
    
    // Word Access Interface
    input  logic                        wr_word_en,
    input  logic [DATA_WIDTH-1:0]       wr_word_data,
    output logic [DATA_WIDTH-1:0]       rd_word_data,

    // Block Access Interface
    input  logic                        wr_block_en,
    input  logic [BLOCK_DATA_WIDTH-1:0] wr_block_data,
    output logic [BLOCK_DATA_WIDTH-1:0] rd_block_data
);

    // Storage: 128 sets x 2 ways x 8 words. Each word is 32 bits.
    logic [DATA_WIDTH-1:0] array [NUM_SETS][NUM_WAYS][WORDS_PER_BLOCK];

    // Synchronous clocked read logic to bypass iverilog always_comb array sensitivity bug
    always_ff @(posedge clk) begin
        rd_word_data <= array[set_idx][way_idx][word_offset];
        for (int i = 0; i < WORDS_PER_BLOCK; i++) begin
            rd_block_data[i * DATA_WIDTH +: DATA_WIDTH] <= array[set_idx][way_idx][i];
        end
    end

    // Write logic (Synchronous)
    always_ff @(posedge clk) begin
        if (wr_word_en) begin
            array[set_idx][way_idx][word_offset] <= wr_word_data;
        end else if (wr_block_en) begin
            for (int i = 0; i < WORDS_PER_BLOCK; i++) begin
                array[set_idx][way_idx][i] <= wr_block_data[i * DATA_WIDTH +: DATA_WIDTH];
            end
        end
    end

endmodule

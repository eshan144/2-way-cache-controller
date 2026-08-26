`timescale 1ns/1ps

module lru_array #(
    parameter int NUM_SETS = 128
)(
    input  logic clk,
    input  logic rst_n,
    input  logic [$clog2(NUM_SETS)-1:0] set_idx,
    input  logic access_way,   // The way that was just accessed
    input  logic update_en,    // Enable update of LRU state
    output logic lru_way       // The way that is currently least recently used
);

    // 1 bit per set to track LRU for 2-way associativity
    logic [NUM_SETS-1:0] lru_state;

    assign lru_way = lru_state[set_idx];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            lru_state <= '0;
        end else if (update_en) begin
            // If way 0 is accessed, way 1 becomes the LRU (lru_state = 1)
            // If way 1 is accessed, way 0 becomes the LRU (lru_state = 0)
            lru_state[set_idx] <= ~access_way;
        end
    end

endmodule

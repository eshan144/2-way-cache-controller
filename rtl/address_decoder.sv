`timescale 1ns/1ps

module address_decoder #(
    parameter int ADDR_WIDTH = 32,
    parameter int CACHE_SIZE = 8192,
    parameter int BLOCK_SIZE = 32,
    parameter int NUM_WAYS   = 2,
    localparam int NUM_SETS = CACHE_SIZE / (NUM_WAYS * BLOCK_SIZE),
    localparam int OFFSET_BITS = $clog2(BLOCK_SIZE),
    localparam int INDEX_BITS = $clog2(NUM_SETS),
    localparam int TAG_BITS = ADDR_WIDTH - INDEX_BITS - OFFSET_BITS
)(
    input  logic [ADDR_WIDTH-1:0]  addr,
    output logic [TAG_BITS-1:0]    tag,
    output logic [INDEX_BITS-1:0]  index,
    output logic [OFFSET_BITS-1:0] offset
);

    assign offset = addr[OFFSET_BITS-1 : 0];
    assign index  = addr[OFFSET_BITS + INDEX_BITS - 1 : OFFSET_BITS];
    assign tag    = addr[ADDR_WIDTH-1 : OFFSET_BITS + INDEX_BITS];

endmodule

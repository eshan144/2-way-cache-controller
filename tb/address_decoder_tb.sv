`timescale 1ns/1ps

module address_decoder_tb;

    // Parameters
    localparam int ADDR_WIDTH = 32;
    localparam int CACHE_SIZE = 8192;
    localparam int BLOCK_SIZE = 32;
    localparam int NUM_WAYS   = 2;
    
    localparam int NUM_SETS = CACHE_SIZE / (NUM_WAYS * BLOCK_SIZE);
    localparam int OFFSET_BITS = $clog2(BLOCK_SIZE);
    localparam int INDEX_BITS = $clog2(NUM_SETS);
    localparam int TAG_BITS = ADDR_WIDTH - INDEX_BITS - OFFSET_BITS;

    // Signals
    logic [ADDR_WIDTH-1:0]  addr;
    logic [TAG_BITS-1:0]    tag;
    logic [INDEX_BITS-1:0]  index;
    logic [OFFSET_BITS-1:0] offset;

    // Instantiate DUT
    address_decoder #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .CACHE_SIZE(CACHE_SIZE),
        .BLOCK_SIZE(BLOCK_SIZE),
        .NUM_WAYS(NUM_WAYS)
    ) dut (
        .addr(addr),
        .tag(tag),
        .index(index),
        .offset(offset)
    );

    // Test cases
    initial begin
        $display("Starting address decoder testbench...");
        $display("Expected layout: TAG:%0d bits | INDEX:%0d bits | OFFSET:%0d bits", TAG_BITS, INDEX_BITS, OFFSET_BITS);

        // Test 1: Address 0
        addr = 32'h0000_0000;
        #1;
        check_output(0, 0, 0, "Address 0");

        // Test 2: Address 4 (within same block)
        addr = 32'h0000_0004;
        #1;
        check_output(0, 0, 4, "Address 4");

        // Test 3: Address 31 (last byte of same block)
        addr = 32'h0000_001F;
        #1;
        check_output(0, 0, 31, "Address 31");

        // Test 4: Address 32 (starts next cache block, index 1)
        addr = 32'h0000_0020;
        #1;
        check_output(0, 1, 0, "Address 32");

        // Test 5: Address mapping to different indexes
        // Index 127 is highest index for 128 sets. 127 * 32 = 4064 (0x0FE0)
        addr = 32'h0000_0FE0;
        #1;
        check_output(0, 127, 0, "Highest index, offset 0");

        // Test 6: Addresses with different tags but same index
        // To get tag=1, index=0, offset=0: Addr = 1 * (2^(5+7)) = 1 * 4096 = 0x1000
        addr = 32'h0000_1000;
        #1;
        check_output(1, 0, 0, "Tag 1, Index 0");

        // Tag 5, Index 10, offset 8
        // addr = 5*(4096) + 10*(32) + 8 = 20480 + 320 + 8 = 20808 = 0x5148
        addr = 32'h0000_5148;
        #1;
        check_output(5, 10, 8, "Tag 5, Index 10, Offset 8");

        // Test 7: Maximum 32-bit address
        addr = 32'hFFFF_FFFF;
        #1;
        check_output((1<<TAG_BITS)-1, (1<<INDEX_BITS)-1, (1<<OFFSET_BITS)-1, "Max 32-bit address");

        $display("All tests passed!");
        $finish;
    end

    // Task to verify outputs
    task check_output(
        input logic [TAG_BITS-1:0]    expected_tag,
        input logic [INDEX_BITS-1:0]  expected_index,
        input logic [OFFSET_BITS-1:0] expected_offset,
        input string                  test_name
    );
    begin
        if (tag !== expected_tag || index !== expected_index || offset !== expected_offset) begin
            $display("FAIL [%s]: addr=%08x | Expected: tag=%0x, idx=%0x, off=%0x | Got: tag=%0x, idx=%0x, off=%0x",
                test_name, addr, expected_tag, expected_index, expected_offset, tag, index, offset);
            $fatal(1, "Test failed.");
        end else begin
            $display("PASS [%s]: addr=%08x -> tag=%0x, idx=%0x, off=%0x", test_name, addr, tag, index, offset);
        end
    end
    endtask

endmodule

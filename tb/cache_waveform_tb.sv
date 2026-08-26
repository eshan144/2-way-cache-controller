`timescale 1ns/1ps

module cache_waveform_tb;

    localparam int ADDR_WIDTH = 32;
    localparam int DATA_WIDTH = 32;
    localparam int CACHE_SIZE = 8192;
    localparam int BLOCK_SIZE = 32;
    localparam int NUM_WAYS   = 2;
    localparam int BLOCK_DATA_WIDTH = BLOCK_SIZE * 8;

    logic                     clk;
    logic                     rst_n;
    logic                     cpu_valid;
    logic                     cpu_write;
    logic [ADDR_WIDTH-1:0]    cpu_addr;
    logic [DATA_WIDTH-1:0]    cpu_wdata;
    logic                     cpu_ready;
    logic [DATA_WIDTH-1:0]    cpu_rdata;

    logic                     mem_valid;
    logic                     mem_write;
    logic [ADDR_WIDTH-1:0]    mem_addr;
    logic [BLOCK_DATA_WIDTH-1:0] mem_wdata;
    logic                     mem_ready;
    logic [BLOCK_DATA_WIDTH-1:0] mem_rdata;

    cache_top #(
        .ADDR_WIDTH(ADDR_WIDTH),
        .DATA_WIDTH(DATA_WIDTH),
        .CACHE_SIZE(CACHE_SIZE),
        .BLOCK_SIZE(BLOCK_SIZE),
        .NUM_WAYS(NUM_WAYS)
    ) dut (
        .clk(clk),
        .rst_n(rst_n),
        .cpu_valid(cpu_valid),
        .cpu_write(cpu_write),
        .cpu_addr(cpu_addr),
        .cpu_wdata(cpu_wdata),
        .cpu_ready(cpu_ready),
        .cpu_rdata(cpu_rdata),
        .mem_valid(mem_valid),
        .mem_write(mem_write),
        .mem_addr(mem_addr),
        .mem_wdata(mem_wdata),
        .mem_ready(mem_ready),
        .mem_rdata(mem_rdata)
    );

    always #5 clk = ~clk;

    logic [BLOCK_DATA_WIDTH-1:0] backing_mem [1024];

    initial begin
        for (int i = 0; i < 1024; i++) begin
            for (int w = 0; w < 8; w++) begin
                backing_mem[i][w * 32 +: 32] = (i << 5) + (w << 2);
            end
        end
    end

    initial begin
        mem_ready = 1'b0;
        mem_rdata = '0;
        forever begin
            logic [ADDR_WIDTH-1:5] block_addr;
            @(posedge clk);
            if (mem_valid) begin
                @(posedge clk);
                block_addr = mem_addr[ADDR_WIDTH-1:5];
                if (mem_write) begin
                    backing_mem[block_addr] = mem_wdata;
                end else begin
                    mem_rdata = backing_mem[block_addr];
                end
                mem_ready = 1'b1;
                @(posedge clk);
                mem_ready = 1'b0;
            end
        end
    end

    task cpu_req_read(input logic [ADDR_WIDTH-1:0] addr, output logic [DATA_WIDTH-1:0] data);
    begin
        cpu_valid = 1'b1;
        cpu_write = 1'b0;
        cpu_addr = addr;
        @(posedge clk);
        #1;
        cpu_valid = 1'b0;
        while (!cpu_ready) begin
            @(posedge clk);
        end
        data = cpu_rdata;
    end
    endtask

    task cpu_req_write(input logic [ADDR_WIDTH-1:0] addr, input logic [DATA_WIDTH-1:0] data);
    begin
        cpu_valid = 1'b1;
        cpu_write = 1'b1;
        cpu_addr = addr;
        cpu_wdata = data;
        @(posedge clk);
        #1;
        cpu_valid = 1'b0;
        while (!cpu_ready) begin
            @(posedge clk);
        end
    end
    endtask

    logic [DATA_WIDTH-1:0] read_val;

    initial begin
        $dumpfile("cache_waveform.vcd");
        $dumpvars(0, cache_waveform_tb);

        clk = 0;
        rst_n = 0;
        cpu_valid = 0;
        cpu_write = 0;
        cpu_addr = 0;
        cpu_wdata = 0;

        #20;
        rst_n = 1;
        #20;

        $display("\n=== Waveform Testbench ===\n");

        // Test 1: Read miss + memory refill
        // Address 0x00000000: tag=0x00000, index=0, offset=0 -> set 0
        // Cache is empty after reset, so this misses and fills way 0 of set 0.
        $display("[Test 1] Read miss + memory refill");
        cpu_req_read(32'h00000000, read_val);
        $display("  R 0x00000000 => 0x%08h (miss, refill)\n", read_val);

        // Test 2: Read hit to the same address
        // Same address as Test 1, should hit in way 0 of set 0.
        $display("[Test 2] Read hit to same address");
        cpu_req_read(32'h00000000, read_val);
        $display("  R 0x00000000 => 0x%08h (hit)\n", read_val);

        // Test 3: Write hit and dirty-bit update
        // Address 0x00000004: tag=0x00000, index=0, offset=4 -> same block as Test 1/2.
        // Hits in way 0, sets dirty bit.
        $display("[Test 3] Write hit and dirty-bit update");
        cpu_req_write(32'h00000004, 32'hDEADBEEF);
        $display("  W 0x00000004 <= 0xDEADBEEF (hit, dirty)\n");

        // Test 4: Write miss with write-allocate
        // Address 0x00000020: tag=0x00000, index=1, offset=0 -> set 1 (different set).
        // Miss, allocate into way 0 of set 1, merge write data, set dirty.
        $display("[Test 4] Write miss with write-allocate");
        cpu_req_write(32'h00000020, 32'hCAFEBABE);
        $display("  W 0x00000020 <= 0xCAFEBABE (miss, write-allocate)\n");

        // Test 5: Fill both ways of set 0, then LRU replacement
        // Address 0x00001000: tag=0x00001, index=0 -> set 0, different tag from way 0.
        // Miss, way 1 is invalid so it fills way 1.
        $display("[Test 5] Fill both ways then LRU replacement");
        cpu_req_read(32'h00001000, read_val);
        $display("  R 0x00001000 => 0x%08h (miss, fill way 1)", read_val);

        // Address 0x00002000: tag=0x00002, index=0 -> set 0, third tag.
        // Both ways valid, LRU evicts way 0 (which is dirty from Test 3).
        cpu_req_read(32'h00002000, read_val);
        $display("  R 0x00002000 => 0x%08h (miss, LRU evict way 0, refill)\n", read_val);

        // Test 6: Dirty write-back followed by refill
        // After Test 5: set 0 has way 0=tag2 (clean), way 1=tag1 (clean), LRU=1.
        // Step a: Write to way 0 to make it dirty.
        // Step b: Read way 1 to flip LRU so way 0 becomes the victim.
        // Step c: Read a third tag to trigger dirty eviction of way 0.
        $display("[Test 6] Dirty write-back and refill");
        cpu_req_write(32'h00002004, 32'h12345678);
        $display("  W 0x00002004 <= 0x12345678 (way 0 dirty)");

        cpu_req_read(32'h00001000, read_val);
        $display("  R 0x00001000 => 0x%08h (hit way 1, flip LRU)", read_val);

        cpu_req_read(32'h00003000, read_val);
        $display("  R 0x00003000 => 0x%08h (miss, dirty write-back + refill)\n", read_val);

        #100;
        $display("=== Waveform testbench complete ===\n");
        $finish;
    end

    initial begin
        #5000;
        $display("*** TIMEOUT ***");
        $finish;
    end

endmodule

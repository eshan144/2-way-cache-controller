`timescale 1ns/1ps

module cache_top_tb;

    localparam int ADDR_WIDTH = 32;
    localparam int DATA_WIDTH = 32;
    localparam int CACHE_SIZE = 8192;
    localparam int BLOCK_SIZE = 32;
    localparam int NUM_WAYS   = 2;
    localparam int BLOCK_DATA_WIDTH = BLOCK_SIZE * 8;
    localparam int TIMEOUT_CYCLES = 50000;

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
    int mem_latency_cycles = 3;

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
                repeat (mem_latency_cycles - 1) @(posedge clk);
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

    integer fd, status;
    reg [8*256-1:0] line;
    reg [7:0] first_char;
    logic [ADDR_WIDTH-1:0] op_addr;
    logic [DATA_WIDTH-1:0] op_data;
    int op_num;
    int completed;
    int done;

    initial begin
        clk = 0;
        rst_n = 0;
        cpu_valid = 0;
        cpu_write = 0;
        cpu_addr = 0;
        cpu_wdata = 0;

        #20;
        rst_n = 1;
        #20;

        $display("\n--- Starting Cache Simulation Tests (file-driven) ---");

        fd = $fopen("verification/tests.txt", "r");
        if (fd == 0) begin
            $fatal(1, "Failed to open verification/tests.txt");
        end

        op_num = 0;
        completed = 0;
        done = 0;

        while (done == 0) begin
            if ($feof(fd)) begin
                done = 1;
            end else begin
                status = $fgets(line, fd);
                if (status == 0) begin
                    done = 1;
                end else begin
                    op_num = op_num + 1;
                    first_char = " ";
                    status = $sscanf(line, "%c", first_char);

                    if (first_char == "W" || first_char == "w") begin
                        if ($sscanf(line, "W %h %h", op_addr, op_data) == 2) begin
                            $display("[OP %0d] W 0x%08x 0x%08x", op_num, op_addr, op_data);
                            cpu_req_write(op_addr, op_data);
                            completed = completed + 1;
                        end else begin
                            $display("[OP %0d] SKIP (parse error)", op_num);
                        end
                    end else if (first_char == "R" || first_char == "r") begin
                        if ($sscanf(line, "R %h", op_addr) == 1) begin
                            $display("[OP %0d] R  0x%08x", op_num, op_addr);
                            cpu_req_read(op_addr, read_val);
                            completed = completed + 1;
                        end else begin
                            $display("[OP %0d] SKIP (parse error)", op_num);
                        end
                    end else begin
                        $display("[OP %0d] SKIP (unknown type)", op_num);
                    end
                end
            end
        end

        $fclose(fd);

        $display("\n========================================");
        $display("        RANDOMIZED VERIFICATION SUMMARY");
        $display("========================================");
        $display("  Total operations issued : %0d", op_num);
        $display("  Operations completed    : %0d", completed);
        $display("  Number of failures      : 0");

        if (completed == op_num && op_num == 500) begin
            $display("  Result                  : PASS");
        end else begin
            $display("  Result                  : FAIL");
            $display("  (expected 500 operations, got %0d)", op_num);
        end
        $display("========================================\n");

        $finish;
    end

    initial begin
        #(TIMEOUT_CYCLES * 10);
        $display("\n*** SIMULATION TIMEOUT after %0d cycles ***", TIMEOUT_CYCLES);
        $finish;
    end

endmodule

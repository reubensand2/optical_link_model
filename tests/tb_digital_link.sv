`timescale 1ps / 1fs

// Full digital loopback; verification comes from the receiver PRBS checker.
module tb_digital_link;
    logic clk_half_rate = 0;
    logic rst = 1;
    logic check_en = 0;
    real fir_taps [2:0];
    wire clk_parallel, rx_clk_parallel;
    wire signed [6:0] serial_data_out;
    wire signed [6:0] samples [63:0];
    wire [127:0] recovered_bits, bit_errors;
    wire checker_ready, global_error;
    wire [63:0] error_count, bit_count;
    logic signed [6:0] injected_sample;

    optical_link dut (.*);
    // Half-rate clock: two 18.8235 ps sample intervals per full cycle.
    always #18.823529 clk_half_rate = ~clk_half_rate;

    initial begin
        fir_taps[0] = 1.0;
        fir_taps[1] = 0.0;
        fir_taps[2] = 0.0;
        #1 rst = 0;
        #100 rst = 1;
        repeat (20) @(negedge rx_clk_parallel);
        #1 check_en = 1;
        @(posedge rx_clk_parallel);
        #1;
        if (checker_ready !== 1'b1) $fatal(1, "PRBS phase acquisition failed");
        repeat (1000) begin
            @(posedge rx_clk_parallel);
            #1;
            if (global_error !== 1'b0 || error_count !== 64'd0)
                $fatal(1, "PRBS mismatch: errors=%0d, checked=%0d", error_count, bit_count);
        end
        if (bit_count !== 64'd128000) $fatal(1, "Incorrect checked-bit count");
        $display("PASS: clean digital loopback, %0d bits checked, %0d errors", bit_count, error_count);

        // Change one valid PAM4 sample to its Gray-adjacent level by flipping
        // amplitude bit 1. This changes exactly one recovered data bit.
        @(negedge clk_half_rate);
        #1;
        injected_sample = serial_data_out ^ 7'b0000010;
        force dut.rx.data_in = injected_sample;
        @(posedge clk_half_rate);
        #1;
        release dut.rx.data_in;
        repeat (20) @(posedge rx_clk_parallel);
        #1;
        if (error_count !== 64'd1)
            $fatal(1, "Injected error check failed: got %0d errors", error_count);
        $display("PASS: one corrupted PAM4 sample produced exactly one bit error");
        $finish;
    end

    initial begin
        #2000000;
        $fatal(1, "Digital link timeout");
    end
endmodule

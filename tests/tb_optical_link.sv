`timescale 1ps / 1fs

module tb_optical_link;
    localparam int MEASURE_WORDS = 10000; // 128 bits per recovered word

    logic clk_half_rate = 0;
    logic clk_sample = 0;
    logic rst = 1;
    logic check_en = 1;
    logic check_clear_counts = 0;
    real fir_taps [2:0];
    wire clk_parallel, rx_clk_parallel, adc_valid, recovered_valid;
    real v_p, v_n;
    wire signed [6:0] serial_data_out;
    wire signed [6:0] samples [63:0];
    wire [127:0] recovered_bits, bit_errors;
    wire checker_ready, global_error;
    wire [63:0] error_count, bit_count;
    real ber;

    optical_link dut (.*);
    always #18.824 clk_half_rate = ~clk_half_rate;
    always #9.412 clk_sample = ~clk_sample;

    initial begin
        fir_taps[0] = 1.0;
        fir_taps[1] = 0.0;
        fir_taps[2] = 0.0;
        #1 rst = 0;
        #100 rst = 1;

        // Checker is enabled throughout startup. Valid gating and validated
        // acquisition reject pipeline fill data; the watchdog bounds waiting.
        wait (checker_ready === 1'b1);
        @(negedge rx_clk_parallel);
        check_clear_counts = 1;
        @(negedge rx_clk_parallel);
        check_clear_counts = 0;

        // Candidate/validation words and counter-clear edges are excluded.
        // Count only valid recovered words, including words containing errors.
        repeat (MEASURE_WORDS) begin
            @(posedge rx_clk_parallel);
            while (!recovered_valid) @(posedge rx_clk_parallel);
            if ($isunknown(recovered_bits))
                $fatal(1, "Unknown recovered bits; BER measurement is invalid");
            #1; // Allow the checker's nonblocking counter updates to complete.
        end

        ber = real'(error_count) / real'(bit_count);
        if (bit_count != 128*MEASURE_WORDS)
            $fatal(1, "Unexpected compared-bit count: %0d", bit_count);
        if (error_count !== 64'd0)
            $fatal(1, "Ideal link has nonzero or unknown error count: %0d", error_count);
        $display("Compared bits: %0d", bit_count);
        $display("Bit errors:    %0d", error_count);
        $display("BER:           %.12g", ber);
        $finish;
    end

    initial begin
        #((MEASURE_WORDS+100.0)*64.0*18.824);
        $fatal(1, "Link test timed out");
    end
endmodule

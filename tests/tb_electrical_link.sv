`timescale 1ps / 1fs

// The complete link is in optical_link. This bench supplies clocks, reset,
// configuration, a voltage disturbance, and checks using the link's PRBS checker.
module tb_electrical_link;
    logic clk_half_rate = 0;
    logic clk_sample = 0;
    logic rst = 1;
    logic check_en = 0;
    real fir_taps [2:0];
    wire clk_parallel, adc_valid, recovered_valid;
    wire real v_p, v_n;
    wire signed [6:0] serial_data_out;
    wire signed [6:0] samples [63:0];
    wire [127:0] recovered_bits, bit_errors;
    wire checker_ready, global_error;
    wire [63:0] error_count, bit_count;
    real differential_error = 0.0;
    wire real perturbed_p = v_p + differential_error/2.0;
    wire real perturbed_n = v_n - differential_error/2.0;
    real expected_diff;
    integer voltage_checks = 0;

    optical_link dut (.*);
    always #18.824 clk_half_rate = ~clk_half_rate;
    // One sample per symbol, halfway between DAC output changes.
    always #9.412 clk_sample = ~clk_sample;

    initial begin
        fir_taps[0] = 1.0;
        fir_taps[1] = 0.0;
        fir_taps[2] = 0.0;
        #1 rst = 0;
        #100 rst = 1;
        repeat (20) @(posedge recovered_valid);
        #1 check_en = 1;
        @(posedge clk_sample);
        #1;
        if (checker_ready !== 1'b1) $fatal(1, "PRBS phase acquisition failed");
        repeat (1000) begin
            @(posedge clk_sample);
            while (!recovered_valid) @(posedge clk_sample);
            #1;
            if (global_error !== 1'b0 || error_count !== 64'd0)
                $fatal(1, "Electrical link mismatch: %0d errors / %0d bits", error_count, bit_count);
        end
        if (bit_count !== 64'd128000) $fatal(1, "Incorrect checked-bit count");
        $display("PASS: full electrical link, %0d bits, zero errors", bit_count);

        // Test-only override at the ADC pins; the normal DUT voltage path is
        // DAC -> VGA/CTLE -> ADC. No test injection ports are added to the model.
        differential_error = 0.020;
        force dut.afe_p = perturbed_p;
        force dut.afe_n = perturbed_n;
        repeat (100) begin
            @(posedge clk_sample);
            while (!recovered_valid) @(posedge clk_sample);
            #1;
            if (global_error !== 1'b0 || error_count !== 64'd0)
                $fatal(1, "Slicer failed with 20 mV differential offset");
        end
        release dut.afe_p;
        release dut.afe_n;
        differential_error = 0.0;
        $display("PASS: 100 receiver words with a 20 mV offset, zero errors");

        // Perturb exactly one analog sample into a Gray-adjacent PAM4 level.
        @(negedge clk_sample);
        #1;
        case ($signed(serial_data_out))
            -63, 21: differential_error =  1.3125;
            -21, 63: differential_error = -1.3125;
            default: $fatal(1, "Unexpected TX code during injection");
        endcase
        force dut.afe_p = perturbed_p;
        force dut.afe_n = perturbed_n;
        @(posedge clk_sample);
        #1;
        release dut.afe_p;
        release dut.afe_n;
        differential_error = 0.0;
        repeat (20) @(posedge recovered_valid);
        #1;
        if (error_count !== 64'd1)
            $fatal(1, "Analog error injection failed: %0d errors", error_count);
        $display("PASS: one corrupted analog sample produced exactly one bit error");
        if (voltage_checks < 1000) $fatal(1, "Too few DAC voltage checks");
        $display("PASS: %0d DAC voltage/common-mode checks", voltage_checks);
        $finish;
    end

    always @(clk_half_rate) begin
        #1;
        if (check_en && rst) begin
            case ($signed(serial_data_out))
                -63: expected_diff = -1.96875;
                -21: expected_diff = -0.65625;
                 21: expected_diff =  0.65625;
                 63: expected_diff =  1.96875;
                default: $fatal(1, "Unexpected DAC code");
            endcase
            if ((v_p-v_n-expected_diff > 1e-9) || (v_p-v_n-expected_diff < -1e-9))
                $fatal(1, "Incorrect differential DAC voltage");
            if (((v_p+v_n)/2.0-1.0 > 1e-9) || ((v_p+v_n)/2.0-1.0 < -1e-9))
                $fatal(1, "Incorrect common-mode DAC voltage");
            voltage_checks++;
        end
    end

    initial begin
        #2000000;
        $fatal(1, "Electrical link timeout");
    end
endmodule

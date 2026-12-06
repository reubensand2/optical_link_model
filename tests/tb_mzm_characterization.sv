`timescale 1ps / 1fs

// Stage 2: observe the static MZM through the real link, independent of slicing
// accuracy and PRBS lock. No BER is measured. The checker stays disabled.
module tb_mzm_characterization #(
    parameter real TEST_TIA_Z_T = 2000.0,
    parameter real TEST_MZM_V_PI = 6.0,
    parameter real TEST_MZM_V_BIAS = -TEST_MZM_V_PI / 2.0
);
    localparam real PI = 3.14159265358979323846;
    localparam real ADC_LSB = 4.0 / 128.0;

    function automatic integer adc_round(input real code);
        if (code >= 63.0) adc_round = 63;
        else if (code <= -64.0) adc_round = -64;
        else adc_round = int'(code);
    endfunction

    // Keep the stage-1 thresholds in the receiver. They are not required to
    // classify correctly to collect the upstream ADC data in this experiment.
    localparam real T_LOW = (adc_round(-63.0*TEST_TIA_Z_T/5000.0) +
                            adc_round(-21.0*TEST_TIA_Z_T/5000.0)) / 2.0;
    localparam real T_MID = 0.0;
    localparam real T_HIGH = (adc_round(21.0*TEST_TIA_Z_T/5000.0) +
                             adc_round(63.0*TEST_TIA_Z_T/5000.0)) / 2.0;

    logic clk_half_rate = 0, clk_sample = 0, rst = 1;
    logic check_en = 0, check_clear_counts = 0;
    real fir_taps [2:0];
    wire clk_parallel, adc_valid, recovered_valid, checker_ready, global_error;
    wire signed [6:0] serial_data_out;
    wire signed [6:0] samples [63:0];
    wire [127:0] recovered_bits, bit_errors;
    wire [63:0] error_count, bit_count;
    real v_p, v_n;

    optical_link #(.TIA_Z_T(TEST_TIA_Z_T), .MZM_V_PI(TEST_MZM_V_PI),
                   .MZM_V_BIAS(TEST_MZM_V_BIAS), .RX_THRESH_LOW(T_LOW),
                   .RX_THRESH_MID(T_MID), .RX_THRESH_HIGH(T_HIGH)) dut (
        .rx_threshold_low(0.0), .rx_threshold_mid(0.0), .rx_threshold_high(0.0),
        .rx_adapt_enable(1'b0), .rx_adapt_freeze(1'b0), .mzm_bias_offset_v(0.0),
        .rx_noise_v(0.0), .*);
    always #18.824 clk_half_rate = ~clk_half_rate;
    always #9.412 clk_sample = ~clk_sample;

    integer measure_groups = 1000;
    string results_dir = "results/mzm_static_2k";
    integer ignored, summary_fd, histogram_fd, levels_fd, code, distinct_levels;
    integer expected_levels [0:3], observed_levels [0:3];
    real expected_driver [0:3], expected_power [0:3], expected_current [0:3];
    real expected_voltage [0:3], oracle_thresholds [0:2];
    real linear_thresholds [0:2], margin, min_linear_margin = 1.0e30;
    real min_oracle_margin = 1.0e30;
    longint unsigned histogram [0:127];
    longint unsigned sample_count = 0, overrange_count = 0, power_violation_count = 0;
    real measurement_start_ps, measurement_end_ps;
    real min_voltage = 1.0e30, max_voltage = -1.0e30;
    real min_power = 1.0e30, max_power = -1.0e30;

    // Publish analog extrema/overrange metadata with the same ADC group.
    // Collection is at the following falling clock edge, after the ADC's NBAs.
    real group_min_v, group_max_v, group_min_p, group_max_p, sampled_v;
    real published_min_v, published_max_v, published_min_p, published_max_p;
    longint unsigned group_overrange, group_power_violations;
    longint unsigned published_overrange, published_power_violations;

    always @(posedge clk_sample) begin
        if (rst) begin
            if (dut.adc_converter.sample_index == 0) begin
                group_min_v = 1.0e30; group_max_v = -1.0e30;
                group_min_p = 1.0e30; group_max_p = -1.0e30;
                group_overrange = 0; group_power_violations = 0;
            end
            sampled_v = dut.afe_p - dut.afe_n;
            if (sampled_v < group_min_v) group_min_v = sampled_v;
            if (sampled_v > group_max_v) group_max_v = sampled_v;
            if (dut.p_opt_tx < group_min_p) group_min_p = dut.p_opt_tx;
            if (dut.p_opt_tx > group_max_p) group_max_p = dut.p_opt_tx;
            if (sampled_v/ADC_LSB < -64.0-1e-9 || sampled_v/ADC_LSB > 63.0+1e-9)
                group_overrange = group_overrange + 1;
            if (dut.p_opt_tx < -1e-15 || dut.p_opt_tx > dut.LASER_POWER+1e-15)
                group_power_violations = group_power_violations + 1;
            if (dut.adc_converter.sample_index == 63) begin
                published_min_v = group_min_v; published_max_v = group_max_v;
                published_min_p = group_min_p; published_max_p = group_max_p;
                published_overrange = group_overrange;
                published_power_violations = group_power_violations;
            end
        end
    end

    task automatic next_adc_group;
        @(negedge clk_sample);
        while (!adc_valid) @(negedge clk_sample);
    endtask

    task automatic collect_group;
        for (integer i = 0; i < 64; i++) begin
            if ($isunknown(samples[i])) $fatal(1, "Unknown ADC sample");
            code = $signed(samples[i]);
            histogram[code+64] = histogram[code+64] + 1;
            sample_count = sample_count + 1;
        end
        if (published_min_v < min_voltage) min_voltage = published_min_v;
        if (published_max_v > max_voltage) max_voltage = published_max_v;
        if (published_min_p < min_power) min_power = published_min_p;
        if (published_max_p > max_power) max_power = published_max_p;
        overrange_count = overrange_count + published_overrange;
        power_violation_count = power_violation_count + published_power_violations;
    endtask

    task automatic save_results;
        $fdisplay(histogram_fd, "adc_code,sample_count");
        distinct_levels = 0;
        for (integer b = 0; b < 128; b++) begin
            $fdisplay(histogram_fd, "%0d,%0d", b-64, histogram[b]);
            if (histogram[b] != 0) begin
                if (distinct_levels < 4) observed_levels[distinct_levels] = b-64;
                distinct_levels = distinct_levels + 1;
            end
        end
        if (distinct_levels != 4) $fatal(1, "Expected four MZM levels; got %0d", distinct_levels);
        $fdisplay(levels_fd, "level_index,pam4_symbol,dac_code,expected_driver_v,expected_optical_power_w,expected_pd_current_a,expected_adc_input_v,expected_adc_code,observed_adc_code,sample_count");
        for (integer k = 0; k < 4; k++) begin
            if (observed_levels[k] != expected_levels[k])
                $fatal(1, "MZM level %0d: measured %0d, calculated %0d", k, observed_levels[k], expected_levels[k]);
            $fdisplay(levels_fd, "%0d,%0d,%0d,%.12g,%.12g,%.12g,%.12g,%0d,%0d,%0d",
                      k, 2*k-3, (2*k-3)*dut.DSP_GAIN, expected_driver[k],
                      expected_power[k], expected_current[k], expected_voltage[k],
                      expected_levels[k], observed_levels[k], histogram[observed_levels[k]+64]);
            // Signed margin uses true level order, not the receiver's decisions.
            // Negative means a frozen linear boundary has crossed a true level.
            if (k == 0) margin = linear_thresholds[0] - observed_levels[k];
            else if (k == 3) margin = observed_levels[k] - linear_thresholds[2];
            else begin
                margin = observed_levels[k] - linear_thresholds[k-1];
                if (linear_thresholds[k] - observed_levels[k] < margin)
                    margin = linear_thresholds[k] - observed_levels[k];
            end
            if (margin < min_linear_margin) min_linear_margin = margin;
        end
        for (integer j = 0; j < 3; j++) begin
            oracle_thresholds[j] = (observed_levels[j]+observed_levels[j+1])/2.0;
            margin = (observed_levels[j+1]-observed_levels[j])/2.0;
            if (margin < min_oracle_margin) min_oracle_margin = margin;
        end
        $fdisplay(summary_fd, "{");
        $fdisplay(summary_fd, "  \"experiment\": \"static_mzm_characterization\", \"status\": \"passed\",");
        $fdisplay(summary_fd, "  \"noise\": false, \"prbs_checker_enabled\": false, \"ber_measured\": false, \"ber\": null,");
        $fdisplay(summary_fd, "  \"tia_ohms\": %.12g, \"vpi_v\": %.12g, \"bias_v\": %.12g,", dut.tia_stage.Z_T, dut.MZM_V_PI, dut.MZM_V_BIAS);
        $fdisplay(summary_fd, "  \"laser_power_w\": %.12g, \"fiber_loss_db\": %.12g,", dut.LASER_POWER, dut.FIBER_LOSS_DB);
        $fdisplay(summary_fd, "  \"pd_responsivity_a_per_w\": %.12g, \"tia_i_bias_a\": %.12g,", dut.PD_RESPONSIVITY, dut.TIA_I_BIAS);
        $fdisplay(summary_fd, "  \"adc_bits\": 7, \"adc_fs_diff_v\": %.12g, \"dac_fs_diff_v\": %.12g,", dut.ADC_FS_DIFF, dut.V_FS_DIFF);
        $fdisplay(summary_fd, "  \"nominal_baud\": 53125000000, \"sample_period_ps\": 18.824, \"settle_groups\": 20,");
        $fdisplay(summary_fd, "  \"measure_groups\": %0d, \"samples\": %0d,", measure_groups, sample_count);
        $fdisplay(summary_fd, "  \"measurement_start_ps\": %.12g, \"measurement_end_ps\": %.12g,", measurement_start_ps, measurement_end_ps);
        $fdisplay(summary_fd, "  \"levels_adc_code\": [%0d, %0d, %0d, %0d],", observed_levels[0], observed_levels[1], observed_levels[2], observed_levels[3]);
        $fdisplay(summary_fd, "  \"linear_thresholds_adc_code\": [%.12g, %.12g, %.12g],", dut.slicer.THRESH_LOW, dut.slicer.THRESH_MID, dut.slicer.THRESH_HIGH);
        $fdisplay(summary_fd, "  \"oracle_midpoints_adc_code\": [%.12g, %.12g, %.12g],", oracle_thresholds[0], oracle_thresholds[1], oracle_thresholds[2]);
        $fdisplay(summary_fd, "  \"level_spacings_lsb\": [%0d, %0d, %0d],", observed_levels[1]-observed_levels[0], observed_levels[2]-observed_levels[1], observed_levels[3]-observed_levels[2]);
        $fdisplay(summary_fd, "  \"linear_threshold_min_margin_lsb\": %.12g, \"oracle_min_margin_lsb\": %.12g,", min_linear_margin, min_oracle_margin);
        $fdisplay(summary_fd, "  \"adc_input_min_v\": %.12g, \"adc_input_max_v\": %.12g,", min_voltage, max_voltage);
        $fdisplay(summary_fd, "  \"optical_power_min_w\": %.12g, \"optical_power_max_w\": %.12g,", min_power, max_power);
        $fdisplay(summary_fd, "  \"adc_overrange_samples\": %0d, \"optical_power_violation_samples\": %0d", overrange_count, power_violation_count);
        $fdisplay(summary_fd, "}");
        $fclose(summary_fd); $fclose(histogram_fd); $fclose(levels_fd);
        $display("MZM ADC levels: %0d/%0d/%0d/%0d", observed_levels[0], observed_levels[1], observed_levels[2], observed_levels[3]);
        $display("Oracle midpoints: %.3f/%.3f/%.3f", oracle_thresholds[0], oracle_thresholds[1], oracle_thresholds[2]);
        $display("Minimum margin (LSB): frozen linear %.3f; oracle %.3f", min_linear_margin, min_oracle_margin);
        $display("Collected %0d samples; PRBS checking disabled; BER not measured", sample_count);
        $display("Saved results to %s", results_dir);
    endtask

    initial begin
        ignored = $value$plusargs("MEASURE_GROUPS=%d", measure_groups);
        ignored = $value$plusargs("RESULTS_DIR=%s", results_dir);
        if (measure_groups < 1 || TEST_TIA_Z_T <= 0 || TEST_MZM_V_PI <= 0)
            $fatal(1, "Invalid characterization settings");
        for (integer b = 0; b < 128; b++) histogram[b] = 0;
        linear_thresholds[0]=T_LOW; linear_thresholds[1]=T_MID; linear_thresholds[2]=T_HIGH;
        for (integer k = 0; k < 4; k++) begin
            expected_driver[k] = (2*k-3)*dut.DSP_GAIN*dut.V_FS_DIFF/128.0;
            expected_power[k] = 0.5*dut.LASER_POWER *
                (1.0+$cos(PI*(dut.MZM_V_BIAS+expected_driver[k])/dut.MZM_V_PI));
            expected_current[k] = dut.PD_RESPONSIVITY*expected_power[k] *
                (10.0**(-dut.FIBER_LOSS_DB/10.0)) + dut.PD_I_DARK;
            expected_voltage[k] = dut.tia_stage.Z_T*(expected_current[k]-dut.TIA_I_BIAS);
            expected_levels[k] = adc_round(expected_voltage[k]/ADC_LSB);
            if (k > 0 && expected_levels[k] <= expected_levels[k-1])
                $fatal(1, "MZM codes must be distinct and increasing");
        end
        summary_fd = $fopen({results_dir,"/summary.json"}, "w");
        histogram_fd = $fopen({results_dir,"/adc_histogram.csv"}, "w");
        levels_fd = $fopen({results_dir,"/levels.csv"}, "w");
        if (!summary_fd || !histogram_fd || !levels_fd)
            $fatal(1, "Create RESULTS_DIR before running: %s", results_dir);
        fir_taps[0]=1.0; fir_taps[1]=0.0; fir_taps[2]=0.0;
        fork
            begin
                #((measure_groups+1000.0)*64.0*18.824);
                $fatal(1, "MZM characterization timed out waiting for ADC groups");
            end
        join_none
        #1 rst = 0;
        #100 rst = 1;
        repeat (20) next_adc_group();
        repeat (measure_groups) begin
            next_adc_group();
            if (sample_count == 0) measurement_start_ps = $realtime;
            collect_group();
            measurement_end_ps = $realtime;
        end
        if (sample_count != 64 * 64'(measure_groups)) $fatal(1, "ADC sample count mismatch");
        if (check_en !== 1'b0 || checker_ready !== 1'b0 || bit_count !== 64'b0)
            $fatal(1, "Characterization must not acquire or measure PRBS BER");
        if (overrange_count != 0 || power_violation_count != 0)
            $fatal(1, "ADC overrange or MZM output outside 0..P_laser");
        save_results();
        $finish;
    end
endmodule

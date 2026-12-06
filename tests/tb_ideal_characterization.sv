`timescale 1ps / 1fs

// Stage 1 only: ideal linear link, calibrated fixed thresholds, compact output.
// Other link parameters retain their original defaults. Measurement length and
// output directory use plusargs; the TIA gain is an elaboration parameter.
module tb_ideal_characterization #(
    parameter real TEST_TIA_Z_T = 2000.0
);
    localparam real ADC_LSB = 4.0 / 128.0;

    function automatic integer adc_round(input real code);
        if (code >= 63.0)       adc_round = 63;
        else if (code <= -64.0) adc_round = -64;
        else                    adc_round = int'(code);
    endfunction

    // Original optical/PD/TIA scaling is unity at Z_T=5 kohm. Include ADC rounding
    // BEFORE computing threshold midpoints, so 2 kohm gives -16.5/0/+16.5.
    localparam integer LEVEL_0 = adc_round(-63.0 * TEST_TIA_Z_T / 5000.0);
    localparam integer LEVEL_1 = adc_round(-21.0 * TEST_TIA_Z_T / 5000.0);
    localparam integer LEVEL_2 = adc_round( 21.0 * TEST_TIA_Z_T / 5000.0);
    localparam integer LEVEL_3 = adc_round( 63.0 * TEST_TIA_Z_T / 5000.0);
    localparam real T_LOW = (LEVEL_0 + LEVEL_1) / 2.0;
    localparam real T_MID = (LEVEL_1 + LEVEL_2) / 2.0;
    localparam real T_HIGH = (LEVEL_2 + LEVEL_3) / 2.0;

    logic clk_half_rate = 0, clk_sample = 0;
    logic rst = 1, check_en = 0, check_clear_counts = 0;
    real fir_taps [2:0];
    wire clk_parallel, adc_valid, recovered_valid, checker_ready, global_error;
    wire signed [6:0] serial_data_out;
    wire signed [6:0] samples [63:0];
    wire [127:0] recovered_bits, bit_errors;
    wire [63:0] error_count, bit_count;
    real v_p, v_n;

    optical_link #(.TIA_Z_T(TEST_TIA_Z_T), .RX_THRESH_LOW(T_LOW),
                   .RX_THRESH_MID(T_MID), .RX_THRESH_HIGH(T_HIGH)) dut (
        .rx_threshold_low(0.0), .rx_threshold_mid(0.0), .rx_threshold_high(0.0),
        .rx_adapt_enable(1'b0), .rx_adapt_freeze(1'b0), .mzm_bias_offset_v(0.0),
        .rx_noise_v(0.0), .*);
    always #18.824 clk_half_rate = ~clk_half_rate;
    always #9.412 clk_sample = ~clk_sample;

    integer measure_words = 10000;
    string results_dir = "results/ideal_smoke_2k";
    integer summary_fd, histogram_fd, levels_fd;
    integer ignored, code, distinct_levels, expected_code;
    integer expected_levels [0:3];
    integer observed_levels [0:3];
    longint unsigned histogram [0:127];
    longint unsigned sample_count = 0, clip_count = 0, optical_clamp_count = 0;
    longint unsigned last_group_id = 0;
    real ber, upper95, measurement_start_ps, measurement_end_ps;
    real min_voltage = 1.0e30, max_voltage = -1.0e30;
    real thresholds [0:2];
    real margin, min_margin = 1.0e30;
    real driver_v, optical_w, pd_a, expected_v;
    logic [1:0] label_bits;

    // Analog metadata for the current ADC output group. The existing RX pipeline
    // takes only a few sample clocks, while this group stays published for 64.
    // collect_word checks reconstructed bits against this group to detect a
    // future pipeline change that invalidates that association. No TX queue.
    longint unsigned group_id = 0, group_clips = 0, group_optical_clamps = 0;
    longint unsigned published_clips = 0, published_optical_clamps = 0;
    real group_min = 1.0e30, group_max = -1.0e30;
    real published_min, published_max, sampled_v, sampled_code, unclamped_power;

    always @(posedge clk_sample) begin
        if (rst) begin
            if (dut.adc_converter.sample_index == 0) begin
                group_min = 1.0e30;
                group_max = -1.0e30;
                group_clips = 0;
                group_optical_clamps = 0;
            end
            sampled_v = dut.afe_p - dut.afe_n;
            sampled_code = sampled_v / ADC_LSB;
            if (sampled_v < group_min) group_min = sampled_v;
            if (sampled_v > group_max) group_max = sampled_v;
            // Conservative overrange: beyond the representable code centers.
            // Allow numerical tolerance at exact endpoints; endpoint occupancy
            // alone is not counted as clipping.
            if (sampled_code > 63.0 + 1e-9 || sampled_code < -64.0 - 1e-9)
                group_clips = group_clips + 1;
            unclamped_power = dut.OPTICAL_P_BIAS + dut.OPTICAL_K_W_PER_V * (v_p-v_n);
            if (unclamped_power < 0.0 || unclamped_power > dut.LASER_POWER)
                group_optical_clamps = group_optical_clamps + 1;
            if (dut.adc_converter.sample_index == 63) begin
                group_id = group_id + 1;
                published_min = group_min;
                published_max = group_max;
                published_clips = group_clips;
                published_optical_clamps = group_optical_clamps;
            end
        end
    end

    task automatic collect_word;
        if ($isunknown(recovered_bits)) $fatal(1, "Unknown recovered word");
        if (last_group_id != 0 && group_id != last_group_id + 1)
            $fatal(1, "ADC/recovered group association changed");
        last_group_id = group_id;
        for (integer i = 0; i < 64; i++) begin
            if ($isunknown(samples[i])) $fatal(1, "Unknown ADC sample");
            code = $signed(samples[i]);
            histogram[code+64] = histogram[code+64] + 1;
            sample_count = sample_count + 1;
            if (code < T_LOW) label_bits = 2'b00;
            else if (code < T_MID) label_bits = 2'b01;
            else if (code < T_HIGH) label_bits = 2'b11;
            else label_bits = 2'b10;
            if ({recovered_bits[2*i],recovered_bits[2*i+1]} !== label_bits)
                $fatal(1, "Current ADC group does not match recovered word");
        end
        if (published_min < min_voltage) min_voltage = published_min;
        if (published_max > max_voltage) max_voltage = published_max;
        clip_count = clip_count + published_clips;
        optical_clamp_count = optical_clamp_count + published_optical_clamps;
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
        if (distinct_levels != 4) $fatal(1, "Expected four ADC levels; got %0d", distinct_levels);
        $fdisplay(levels_fd, "level_index,pam4_symbol,dac_code,expected_driver_v,expected_optical_power_w,expected_pd_current_a,expected_adc_input_v,expected_adc_code,observed_adc_code,sample_count");
        for (integer k = 0; k < 4; k++) begin
            if (observed_levels[k] != expected_levels[k])
                $fatal(1, "Measured ADC level %0d differs from calculation", k);
            driver_v = (2*k-3) * 21.0 * 4.0 / 128.0;
            optical_w = dut.OPTICAL_P_BIAS + dut.OPTICAL_K_W_PER_V * driver_v;
            pd_a = dut.PD_RESPONSIVITY * optical_w;
            expected_v = dut.tia_stage.Z_T * (pd_a - dut.TIA_I_BIAS);
            $fdisplay(levels_fd, "%0d,%0d,%0d,%.12g,%.12g,%.12g,%.12g,%0d,%0d,%0d",
                      k, 2*k-3, (2*k-3)*21, driver_v, optical_w, pd_a,
                      expected_v, expected_levels[k], observed_levels[k], histogram[observed_levels[k]+64]);
            if (k == 0) margin = T_LOW - observed_levels[k];
            else if (k == 3) margin = observed_levels[k] - T_HIGH;
            else begin
                margin = observed_levels[k] - thresholds[k-1];
                if (thresholds[k] - observed_levels[k] < margin)
                    margin = thresholds[k] - observed_levels[k];
            end
            if (margin < min_margin) min_margin = margin;
        end
        ber = real'(error_count) / real'(bit_count);
        upper95 = 1.0 - $exp($ln(0.05) / real'(bit_count));
        $fdisplay(summary_fd, "{");
        $fdisplay(summary_fd, "  \"experiment\": \"ideal_linear\",");
        $fdisplay(summary_fd, "  \"status\": \"passed\",");
        $fdisplay(summary_fd, "  \"noise\": false,");
        $fdisplay(summary_fd, "  \"tia_ohms\": %.12g,", dut.tia_stage.Z_T);
        $fdisplay(summary_fd, "  \"adc_bits\": 7, \"dac_bits\": 7, \"dsp_bits\": 12,");
        $fdisplay(summary_fd, "  \"adc_fs_diff_v\": %.12g, \"dac_fs_diff_v\": %.12g,", dut.ADC_FS_DIFF, dut.V_FS_DIFF);
        $fdisplay(summary_fd, "  \"optical_p_bias_w\": %.12g, \"optical_k_w_per_v\": %.12g,", dut.OPTICAL_P_BIAS, dut.OPTICAL_K_W_PER_V);
        $fdisplay(summary_fd, "  \"laser_power_w\": %.12g, \"fiber_loss_db\": %.12g,", dut.LASER_POWER, dut.FIBER_LOSS_DB);
        $fdisplay(summary_fd, "  \"pd_responsivity_a_per_w\": %.12g, \"tia_i_bias_a\": %.12g,", dut.PD_RESPONSIVITY, dut.TIA_I_BIAS);
        $fdisplay(summary_fd, "  \"prbs_seed\": 8191, \"checker_acquire_words\": %0d,", dut.CHECK_ACQUIRE_WORDS);
        $fdisplay(summary_fd, "  \"nominal_baud\": 53125000000, \"sample_period_ps\": 18.824,");
        $fdisplay(summary_fd, "  \"measure_words\": %0d, \"samples\": %0d,", measure_words, sample_count);
        $fdisplay(summary_fd, "  \"measurement_start_ps\": %.12g, \"measurement_end_ps\": %.12g,", measurement_start_ps, measurement_end_ps);
        $fdisplay(summary_fd, "  \"compared_bits\": %0d, \"bit_errors\": %0d, \"ber\": %.12g,", bit_count, error_count, ber);
        $fdisplay(summary_fd, "  \"zero_error_upper95_bernoulli\": %.12g,", upper95);
        $fdisplay(summary_fd, "  \"levels_adc_code\": [%0d, %0d, %0d, %0d],", observed_levels[0], observed_levels[1], observed_levels[2], observed_levels[3]);
        $fdisplay(summary_fd, "  \"thresholds_adc_code\": [%.12g, %.12g, %.12g],", dut.slicer.THRESH_LOW, dut.slicer.THRESH_MID, dut.slicer.THRESH_HIGH);
        $fdisplay(summary_fd, "  \"level_spacings_lsb\": [%0d, %0d, %0d],", observed_levels[1]-observed_levels[0], observed_levels[2]-observed_levels[1], observed_levels[3]-observed_levels[2]);
        $fdisplay(summary_fd, "  \"minimum_decision_margin_lsb\": %.12g,", min_margin);
        $fdisplay(summary_fd, "  \"adc_input_min_v\": %.12g, \"adc_input_max_v\": %.12g,", min_voltage, max_voltage);
        $fdisplay(summary_fd, "  \"adc_overrange_samples\": %0d, \"optical_clamp_samples\": %0d", clip_count, optical_clamp_count);
        $fdisplay(summary_fd, "}");
        $fclose(summary_fd);
        $fclose(histogram_fd);
        $fclose(levels_fd);
        $display("TIA: %.1f ohm; measured ADC levels: %0d/%0d/%0d/%0d", dut.tia_stage.Z_T, observed_levels[0], observed_levels[1], observed_levels[2], observed_levels[3]);
        $display("Configured thresholds: %.3f/%.3f/%.3f", dut.slicer.THRESH_LOW, dut.slicer.THRESH_MID, dut.slicer.THRESH_HIGH);
        $display("Compared bits: %0d; errors: %0d; BER: %.12g", bit_count, error_count, ber);
        $display("Zero-error 95%% Bernoulli upper bound: %.12g", upper95);
        $display("Saved results to %s", results_dir);
    endtask

    initial begin
        ignored = $value$plusargs("MEASURE_WORDS=%d", measure_words);
        ignored = $value$plusargs("RESULTS_DIR=%s", results_dir);
        if (measure_words < 1 || TEST_TIA_Z_T <= 0) $fatal(1, "Invalid run settings");
        if (!(LEVEL_0 < LEVEL_1 && LEVEL_1 < LEVEL_2 && LEVEL_2 < LEVEL_3))
            $fatal(1, "Distinct levels required");
        summary_fd = $fopen({results_dir,"/summary.json"}, "w");
        histogram_fd = $fopen({results_dir,"/adc_histogram.csv"}, "w");
        levels_fd = $fopen({results_dir,"/levels.csv"}, "w");
        if (!summary_fd || !histogram_fd || !levels_fd)
            $fatal(1, "Create RESULTS_DIR before running: %s", results_dir);
        for (integer b = 0; b < 128; b++) histogram[b] = 0;
        expected_levels[0]=LEVEL_0; expected_levels[1]=LEVEL_1;
        expected_levels[2]=LEVEL_2; expected_levels[3]=LEVEL_3;
        thresholds[0]=T_LOW; thresholds[1]=T_MID; thresholds[2]=T_HIGH;
        fir_taps[0]=1.0; fir_taps[1]=0.0; fir_taps[2]=0.0;
        fork
            begin
                #((measure_words+1000.0)*64.0*18.824);
                $fatal(1, "Ideal characterization timed out");
            end
        join_none
        #1 rst = 0;
        #100 rst = 1;
        repeat (20) @(posedge recovered_valid);
        #1 check_en = 1;
        wait (checker_ready === 1'b1);
        @(negedge clk_sample);
        check_clear_counts = 1;
        @(negedge clk_sample);
        check_clear_counts = 0;
        repeat (measure_words) begin
            @(posedge clk_sample);
            while (!recovered_valid) @(posedge clk_sample);
            if (sample_count == 0) measurement_start_ps = $realtime;
            collect_word();
            #1; // Checker counter NBAs have completed.
            measurement_end_ps = $realtime - 1.0;
        end
        if (bit_count != 128 * 64'(measure_words) || 2*sample_count != bit_count)
            $fatal(1, "BER and histogram counts disagree");
        if (error_count != 0 || clip_count != 0 || optical_clamp_count != 0)
            $fatal(1, "Ideal run has errors, ADC overrange, or optical clamping");
        save_results();
        $finish;
    end
endmodule

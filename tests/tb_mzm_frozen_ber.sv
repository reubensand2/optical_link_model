`timescale 1ps / 1fs

// Stage 3a: acquire with MZM oracle midpoints; measure frozen linear thresholds.
// The optical channel stays unchanged. No checker reset/reseeding after lock.
module tb_mzm_frozen_ber #(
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

    function automatic logic [1:0] gray_label(input integer level_index);
        case (level_index)
            0: gray_label = 2'b00;
            1: gray_label = 2'b01;
            2: gray_label = 2'b11;
            3: gray_label = 2'b10;
            default: gray_label = 2'bxx;
        endcase
    endfunction

    localparam real T_LOW = (adc_round(-63.0*TEST_TIA_Z_T/5000.0) +
                            adc_round(-21.0*TEST_TIA_Z_T/5000.0)) / 2.0;
    localparam real T_MID = 0.0;
    localparam real T_HIGH = (adc_round(21.0*TEST_TIA_Z_T/5000.0) +
                             adc_round(63.0*TEST_TIA_Z_T/5000.0)) / 2.0;

    logic clk_half_rate = 0, clk_sample = 0, rst = 1;
    logic check_en = 0, check_clear_counts = 0;
    real rx_threshold_low, rx_threshold_mid, rx_threshold_high;
    real fir_taps [2:0], v_p, v_n;
    wire clk_parallel, adc_valid, recovered_valid, checker_ready, global_error;
    wire signed [6:0] serial_data_out;
    wire signed [6:0] samples [63:0];
    wire [127:0] recovered_bits, bit_errors;
    wire [63:0] error_count, bit_count;

    optical_link #(.TIA_Z_T(TEST_TIA_Z_T), .MZM_V_PI(TEST_MZM_V_PI),
                   .MZM_V_BIAS(TEST_MZM_V_BIAS), .RX_THRESH_LOW(T_LOW),
                   .RX_THRESH_MID(T_MID), .RX_THRESH_HIGH(T_HIGH),
                   .RX_USE_EXTERNAL_THRESHOLDS(1'b1)) dut (
        .rx_adapt_enable(1'b0), .rx_adapt_freeze(1'b0), .mzm_bias_offset_v(0.0),
        .rx_noise_v(0.0), .*);
    always #18.824 clk_half_rate = ~clk_half_rate;
    always #9.412 clk_sample = ~clk_sample;

    // Carry a one-bit experiment tag through the same slicer/demapper enables.
    // It identifies the first FULL frozen-threshold word at the checker input.
    // Current rate matcher is combinational; update this if its latency changes.
    logic frozen_mode = 0, sliced_frozen_tag = 0, recovered_frozen_tag = 0;
    always @(posedge clk_sample or negedge rst) begin
        if (!rst) begin
            sliced_frozen_tag <= 0;
            recovered_frozen_tag <= 0;
        end else begin
            if (dut.rx_dsp_valid) sliced_frozen_tag <= frozen_mode;
            if (dut.slicer_valid) recovered_frozen_tag <= sliced_frozen_tag;
        end
    end

    integer measure_words = 10000;
    string results_dir = "results/mzm_frozen_oracle_2k";
    integer ignored, summary_fd, levels_fd, code, true_class;
    integer mzm_levels [0:3], frozen_decisions [0:3], bit_cost [0:3];
    integer sample_classes [0:63];
    real oracle_thresholds [0:2];
    real driver_v, power_w, current_a, adc_v, ber, expected_ber;
    real acquisition_ps, switch_ps, measurement_start_ps, measurement_end_ps;
    longint unsigned class_samples [0:3], class_errors [0:3];
    longint unsigned predicted_errors = 0, measured_samples = 0;
    logic [127:0] predicted_word_errors;
    logic [1:0] truth_label, decision_label;

    function automatic integer frozen_decision(input integer value);
        if (value < oracle_thresholds[0]) frozen_decision = 0;
        else if (value < oracle_thresholds[1]) frozen_decision = 1;
        else if (value < oracle_thresholds[2]) frozen_decision = 2;
        else frozen_decision = 3;
    endfunction

    task automatic next_recovered_word;
        @(posedge clk_sample);
        while (recovered_valid !== 1'b1) @(posedge clk_sample);
    endtask

    task automatic inspect_measured_word;
        if (checker_ready !== 1'b1 || !check_en || !recovered_frozen_tag)
            $fatal(1, "Measurement lost lock or contains an acquisition word");
        if ($isunknown(recovered_bits)) $fatal(1, "Unknown recovered bits");
        if (dut.slicer.active_threshold_low != oracle_thresholds[0] ||
            dut.slicer.active_threshold_mid != oracle_thresholds[1] ||
            dut.slicer.active_threshold_high != oracle_thresholds[2])
            $fatal(1, "Measured thresholds are not the oracle midpoints");
        predicted_word_errors = '0;
        // This static-channel check is not a TX scoreboard. The already verified
        // distinct noiseless ADC codes identify classes for diagnostics only.
        // The BER reference still comes from the independently running checker.
        for (integer i = 0; i < 64; i++) begin
            if ($isunknown(samples[i])) $fatal(1, "Unknown ADC sample");
            code = $signed(samples[i]);
            true_class = -1;
            for (integer k = 0; k < 4; k++)
                if (code == mzm_levels[k]) true_class = k;
            if (true_class < 0) $fatal(1, "Unexpected noiseless ADC code %0d", code);
            sample_classes[i] = true_class;
            class_samples[true_class] = class_samples[true_class] + 1;
            measured_samples = measured_samples + 1;
            truth_label = gray_label(true_class);
            decision_label = gray_label(frozen_decision(code));
            if ({recovered_bits[2*i], recovered_bits[2*i+1]} !== decision_label)
                $fatal(1, "ADC/recovered-word association or slicer decision differs");
            predicted_word_errors[2*i] = recovered_bits[2*i] ^ truth_label[1];
            predicted_word_errors[2*i+1] = recovered_bits[2*i+1] ^ truth_label[0];
            predicted_errors = predicted_errors + bit_cost[true_class];
        end
    endtask

    task automatic save_results;
        ber = real'(error_count) / real'(bit_count);
        expected_ber = real'(predicted_errors) / real'(bit_count);
        $fdisplay(levels_fd, "true_level_index,adc_code,sample_count,frozen_decision_index,bit_errors_per_symbol,measured_bit_errors");
        for (integer k = 0; k < 4; k++)
            $fdisplay(levels_fd, "%0d,%0d,%0d,%0d,%0d,%0d", k, mzm_levels[k],
                      class_samples[k], frozen_decisions[k], bit_cost[k], class_errors[k]);
        $fdisplay(summary_fd, "{");
        $fdisplay(summary_fd, "  \"experiment\": \"static_mzm_frozen_linear_ber\", \"status\": \"passed\",");
        $fdisplay(summary_fd, "  \"noise\": false, \"ber_measured\": true,");
        $fdisplay(summary_fd, "  \"tia_ohms\": %.12g, \"vpi_v\": %.12g, \"bias_v\": %.12g,", dut.tia_stage.Z_T, dut.MZM_V_PI, dut.MZM_V_BIAS);
        $fdisplay(summary_fd, "  \"laser_power_w\": %.12g, \"fiber_loss_db\": %.12g,", dut.LASER_POWER, dut.FIBER_LOSS_DB);
        $fdisplay(summary_fd, "  \"pd_responsivity_a_per_w\": %.12g, \"tia_i_bias_a\": %.12g,", dut.PD_RESPONSIVITY, dut.TIA_I_BIAS);
        $fdisplay(summary_fd, "  \"adc_bits\": 7, \"adc_fs_diff_v\": %.12g, \"dac_fs_diff_v\": %.12g,", dut.ADC_FS_DIFF, dut.V_FS_DIFF);
        $fdisplay(summary_fd, "  \"levels_adc_code\": [%0d, %0d, %0d, %0d],", mzm_levels[0], mzm_levels[1], mzm_levels[2], mzm_levels[3]);
        $fdisplay(summary_fd, "  \"acquisition_thresholds_adc_code\": [%.12g, %.12g, %.12g],", oracle_thresholds[0], oracle_thresholds[1], oracle_thresholds[2]);
        $fdisplay(summary_fd, "  \"measurement_thresholds_adc_code\": [%.12g, %.12g, %.12g],", rx_threshold_low, rx_threshold_mid, rx_threshold_high);
        $fdisplay(summary_fd, "  \"checker_acquire_words\": %0d, \"prbs_seed\": 8191,", dut.CHECK_ACQUIRE_WORDS);
        $fdisplay(summary_fd, "  \"checker_phase_preserved\": true, \"acquisition_words_excluded\": true,");
        $fdisplay(summary_fd, "  \"acquisition_ps\": %.12g, \"threshold_switch_ps\": %.12g,", acquisition_ps, switch_ps);
        $fdisplay(summary_fd, "  \"measurement_start_ps\": %.12g, \"measurement_end_ps\": %.12g,", measurement_start_ps, measurement_end_ps);
        $fdisplay(summary_fd, "  \"nominal_baud\": 53125000000, \"sample_period_ps\": 18.824,");
        $fdisplay(summary_fd, "  \"measure_words\": %0d, \"samples\": %0d,", measure_words, measured_samples);
        $fdisplay(summary_fd, "  \"compared_bits\": %0d, \"bit_errors\": %0d, \"ber\": %.12g,", bit_count, error_count, ber);
        $fdisplay(summary_fd, "  \"predicted_errors_from_class_counts\": %0d, \"predicted_ber\": %.12g", predicted_errors, expected_ber);
        $fdisplay(summary_fd, "}");
        $fclose(summary_fd); $fclose(levels_fd);
        $display("Acquired using oracle midpoints; checker phase preserved after threshold switch");
        $display("Frozen thresholds: %.3f/%.3f/%.3f", rx_threshold_low, rx_threshold_mid, rx_threshold_high);
        $display("Compared bits: %0d; bit errors: %0d; BER: %.12g", bit_count, error_count, ber);
        $display("Predicted errors from measured class counts: %0d", predicted_errors);
        $display("Saved results to %s", results_dir);
    endtask

    initial begin
        ignored = $value$plusargs("MEASURE_WORDS=%d", measure_words);
        ignored = $value$plusargs("RESULTS_DIR=%s", results_dir);
        if (measure_words < 1 || TEST_TIA_Z_T <= 0 || TEST_MZM_V_PI <= 0)
            $fatal(1, "Invalid BER settings");
        for (integer k = 0; k < 4; k++) begin
            driver_v = (2*k-3)*dut.DSP_GAIN*dut.V_FS_DIFF/128.0;
            power_w = 0.5*dut.LASER_POWER *
                (1.0+$cos(PI*(dut.MZM_V_BIAS+driver_v)/dut.MZM_V_PI));
            current_a = dut.PD_RESPONSIVITY*power_w *
                (10.0**(-dut.FIBER_LOSS_DB/10.0)) + dut.PD_I_DARK;
            adc_v = dut.tia_stage.Z_T*(current_a-dut.TIA_I_BIAS);
            if (adc_v/ADC_LSB > 63.0+1e-9 || adc_v/ADC_LSB < -64.0-1e-9)
                $fatal(1, "Calculated MZM input exceeds ADC range");
            mzm_levels[k] = adc_round(adc_v/ADC_LSB);
            if (k > 0 && mzm_levels[k] <= mzm_levels[k-1])
                $fatal(1, "MZM levels must be distinct and increasing");
            // frozen_decisions[k] = frozen_decision(mzm_levels[k]);
            // truth_label = gray_label(k);
            // decision_label = gray_label(frozen_decisions[k]);
            // bit_cost[k] = int'(truth_label[0] ^ decision_label[0]) +
            //               int'(truth_label[1] ^ decision_label[1]);
            class_samples[k] = 0;
            class_errors[k] = 0;
        end
        for (integer j = 0; j < 3; j++)
            oracle_thresholds[j] = (mzm_levels[j]+mzm_levels[j+1])/2.0;

        for (integer k = 0; k < 4; k++) begin
            frozen_decisions[k] = frozen_decision(mzm_levels[k]);
            truth_label = gray_label(k);
            decision_label = gray_label(frozen_decisions[k]);
            bit_cost[k] = int'(truth_label[0] ^ decision_label[0]) +
                        int'(truth_label[1] ^ decision_label[1]);
        end
        rx_threshold_low=oracle_thresholds[0];
        rx_threshold_mid=oracle_thresholds[1];
        rx_threshold_high=oracle_thresholds[2];
        summary_fd = $fopen({results_dir,"/summary.json"}, "w");
        levels_fd = $fopen({results_dir,"/level_errors.csv"}, "w");
        if (!summary_fd || !levels_fd) $fatal(1, "Create RESULTS_DIR first: %s", results_dir);
        fir_taps[0]=1.0; fir_taps[1]=0.0; fir_taps[2]=0.0;
        fork
            begin
                #((measure_words+1000.0)*64.0*18.824);
                $fatal(1, "Frozen BER timed out: ready=%b, measured bits=%0d", checker_ready, bit_count);
            end
        join_none
        #1 rst = 0;
        #100 rst = 1;
        repeat (20) @(posedge recovered_valid);
        #1 check_en = 1;
        wait (checker_ready === 1'b1);
        acquisition_ps = $realtime;

        // Begin counter clear BEFORE switching. Reference still advances on
        // every valid received word, including words excluded during the switch.
        @(negedge clk_sample);
        check_clear_counts = 1;
        // rx_threshold_low=T_LOW; rx_threshold_mid=T_MID; rx_threshold_high=T_HIGH;
        frozen_mode = 1;
        switch_ps = $realtime;

        // At this falling edge the first frozen word is stable, but the checker
        // will consume it at the NEXT rising edge. Release clear before that edge.
        @(negedge clk_sample);
        while (!(recovered_valid === 1'b1 && recovered_frozen_tag === 1'b1))
            @(negedge clk_sample);
        if (checker_ready !== 1'b1 || bit_count !== 64'b0 || error_count !== 64'b0)
            $fatal(1, "Counter clear lost phase or retained acquisition counts");
        check_clear_counts = 0;

        repeat (measure_words) begin
            next_recovered_word();
            if (measured_samples == 0) measurement_start_ps = $realtime;
            inspect_measured_word();
            #1; // Checker now holds this word's updated error mask and counters.
            if (bit_errors !== predicted_word_errors)
                $fatal(1, "PRBS reference differs from known noiseless level labels");
            for (integer i = 0; i < 64; i++)
                class_errors[sample_classes[i]] = class_errors[sample_classes[i]] +
                    int'(bit_errors[2*i]) + int'(bit_errors[2*i+1]);
            measurement_end_ps = $realtime - 1.0;
        end
        if (checker_ready !== 1'b1 || bit_count != 128*64'(measure_words) ||
            2*measured_samples != bit_count || error_count != predicted_errors)
            $fatal(1, "BER count, predicted errors, or preserved phase check failed");
        save_results();
        $finish;
    end
endmodule

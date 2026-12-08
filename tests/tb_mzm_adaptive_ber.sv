`timescale 1ps / 1fs

// Stage 3c: oracle acquisition, then decision-directed tracking from LINEAR levels.
// Oracle data/labels below are verification only; none enter the tracker update.
module tb_mzm_adaptive_ber #(
    parameter real TEST_TIA_Z_T = 2000.0,
    parameter real TEST_MZM_V_PI = 6.0,
    parameter real TEST_MZM_V_BIAS = -TEST_MZM_V_PI / 2.0,
    parameter real TEST_MU = 1.0/64.0
);
    localparam real PI = 3.14159265358979323846;
    localparam real ADC_LSB = 4.0/128.0;
    function automatic integer adc_round(input real code);
        if (code >= 63.0) adc_round = 63;
        else if (code <= -64.0) adc_round = -64;
        else adc_round = int'(code);
    endfunction
    function automatic logic [1:0] gray_label(input integer k);
        case (k)
            0: gray_label=2'b00;
            1: gray_label=2'b01;
            2: gray_label=2'b11;
            3: gray_label=2'b10;
            default: gray_label=2'bxx;
        endcase
    endfunction

    localparam real L0 = adc_round(-63.0*TEST_TIA_Z_T/5000.0);
    localparam real L1 = adc_round(-21.0*TEST_TIA_Z_T/5000.0);
    localparam real L2 = adc_round( 21.0*TEST_TIA_Z_T/5000.0);
    localparam real L3 = adc_round( 63.0*TEST_TIA_Z_T/5000.0);
    logic clk_half_rate=0, clk_sample=0, rst=1;
    logic check_en=0, check_clear_counts=0;
    logic rx_adapt_enable=0, rx_adapt_freeze=0;
    real rx_threshold_low, rx_threshold_mid, rx_threshold_high;
    real fir_taps [2:0], v_p, v_n;
    wire clk_parallel, adc_valid, recovered_valid, checker_ready, global_error;
    wire signed [6:0] serial_data_out;
    wire signed [6:0] samples [63:0];
    wire [127:0] recovered_bits, bit_errors;
    wire [63:0] error_count, bit_count;

    optical_link #(.TIA_Z_T(TEST_TIA_Z_T), .MZM_V_PI(TEST_MZM_V_PI),
        .MZM_V_BIAS(TEST_MZM_V_BIAS), .RX_USE_EXTERNAL_THRESHOLDS(1'b1),
        .RX_ENABLE_ADAPTATION(1'b1), .RX_ADAPT_MU(TEST_MU),
        .RX_INIT_LEVEL_0(L0), .RX_INIT_LEVEL_1(L1),
        .RX_INIT_LEVEL_2(L2), .RX_INIT_LEVEL_3(L3)) dut (
        .mzm_bias_offset_v(0.0), .rx_noise_v(0.0), .*);
    always #18.824 clk_half_rate = ~clk_half_rate;
    always #9.412 clk_sample = ~clk_sample;

    // Same word-alignment protocol as the validated frozen-threshold bench.
    logic sliced_adaptive_tag=0, recovered_adaptive_tag=0;
    always @(posedge clk_sample or negedge rst) begin
        if (!rst) begin
            sliced_adaptive_tag <= 0;
            recovered_adaptive_tag <= 0;
        end else begin
            if (dut.rx_dsp_valid) sliced_adaptive_tag <= rx_adapt_enable;
            if (dut.slicer_valid) recovered_adaptive_tag <= sliced_adaptive_tag;
        end
    end

    // TRACE_WORDS=0 records every group; a positive limit keeps a short trace
    // plus the final state for longer BER runs. Logging never controls adaptation.
    integer settle_words=1024, measure_words=10000, trace_words=0;
    string results_dir="results/mzm_adaptive_2k";
    integer ignored, summary_fd, trace_fd, levels_fd, code, true_class;
    integer mzm_levels [0:3], sample_classes [0:63];
    real oracle_thresholds [0:2], observed_thresholds [0:2];
    real driver_v, power_w, current_a, adc_v, min_spacing=1.0e30;
    real threshold_rmse, max_threshold_error, difference, sum_squared;
    real acquisition_ps, adaptive_start_ps, measurement_start_ps, measurement_end_ps;
    real convergence_tolerance, transient_ber, steady_ber;
    longint unsigned processed_words=0, predicted_transient_errors=0, predicted_steady_errors=0;
    longint unsigned transient_errors=0, transient_bits=0, steady_samples=0;
    longint unsigned class_samples [0:3], class_errors [0:3];
    longint unsigned visits_total;
    integer stable_groups=0, word_errors;
    longint signed convergence_symbols=-1, convergence_confirmed_symbols=-1;
    logic [127:0] predicted_word_errors;
    logic [1:0] truth_label;

    task automatic read_metrics;
        // These are END-OF-GROUP estimates. Decisions within the group used
        // earlier estimates; do not infer those decisions from these thresholds.
        observed_thresholds[0]=(dut.slicer.level_estimates[0]+dut.slicer.level_estimates[1])/2.0;
        observed_thresholds[1]=(dut.slicer.level_estimates[1]+dut.slicer.level_estimates[2])/2.0;
        observed_thresholds[2]=(dut.slicer.level_estimates[2]+dut.slicer.level_estimates[3])/2.0;
        sum_squared=0.0; max_threshold_error=0.0;
        for (integer j=0; j<3; j++) begin
            difference=observed_thresholds[j]-oracle_thresholds[j];
            sum_squared=sum_squared+difference*difference;
            if (difference < 0.0) difference=-difference;
            if (difference > max_threshold_error) max_threshold_error=difference;
        end
        threshold_rmse=$sqrt(sum_squared/3.0);
    endtask

    task automatic write_trace(input string phase);
        $fdisplay(trace_fd, "%0d,%.6f,%s,%.12g,%.12g,%.12g,%.12g,%.12g,%.12g,%.12g,%.12g,%.12g,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d",
            processed_words*64, $realtime, phase,
            dut.slicer.level_estimates[0], dut.slicer.level_estimates[1],
            dut.slicer.level_estimates[2], dut.slicer.level_estimates[3],
            observed_thresholds[0], observed_thresholds[1], observed_thresholds[2],
            threshold_rmse, max_threshold_error, word_errors, error_count, bit_count,
            dut.slicer.class_visits[0], dut.slicer.class_visits[1],
            dut.slicer.class_visits[2], dut.slicer.class_visits[3],
            dut.slicer.guard_count, dut.slicer.unknown_count);
    endtask

    task automatic collect_word(input bit settling);
        @(posedge clk_sample);
        while (recovered_valid !== 1'b1) @(posedge clk_sample);
        if (!check_en || checker_ready !== 1'b1 || !recovered_adaptive_tag || !rx_adapt_enable)
            $fatal(1, "Adaptive measurement lost lock or contains an acquisition word");
        if ($isunknown(recovered_bits)) $fatal(1, "Unknown recovered bits");
        if (!settling && steady_samples==0) measurement_start_ps=$realtime;
        predicted_word_errors='0;
        for (integer i=0; i<64; i++) begin
            if ($isunknown(samples[i])) $fatal(1, "Unknown ADC code");
            code=$signed(samples[i]); true_class=-1;
            for (integer k=0; k<4; k++)
                if (code==mzm_levels[k]) true_class=k;
            if (true_class<0) $fatal(1, "Unexpected static ADC code %0d", code);
            sample_classes[i]=true_class;
            truth_label=gray_label(true_class);
            predicted_word_errors[2*i]=recovered_bits[2*i]^truth_label[1];
            predicted_word_errors[2*i+1]=recovered_bits[2*i+1]^truth_label[0];
            if (!settling) begin
                class_samples[true_class]=class_samples[true_class]+1;
                steady_samples=steady_samples+1;
            end
        end
        #1; // Checker result and counters for this word are now stable.
        if (bit_errors !== predicted_word_errors)
            $fatal(1, "Checker error mask differs from noiseless true-level labels");
        word_errors=0;
        for (integer i=0; i<64; i++) begin
            word_errors=word_errors+int'(bit_errors[2*i])+int'(bit_errors[2*i+1]);
            if (!settling)
                class_errors[sample_classes[i]]=class_errors[sample_classes[i]]+
                    int'(bit_errors[2*i])+int'(bit_errors[2*i+1]);
        end
        if (settling) predicted_transient_errors=predicted_transient_errors+word_errors;
        else predicted_steady_errors=predicted_steady_errors+word_errors;
        processed_words=processed_words+1;
        measurement_end_ps=$realtime-1.0;
        read_metrics();
        if (threshold_rmse < convergence_tolerance) stable_groups=stable_groups+1;
        else stable_groups=0;
        if (stable_groups>=4 && convergence_symbols<0) begin
            convergence_symbols=64*(processed_words-3);
            convergence_confirmed_symbols=64*processed_words;
        end
        if (trace_words==0 || processed_words<=trace_words)
            write_trace(settling ? "settling" : "measurement");
    endtask

    task automatic save_results;
        steady_ber=real'(error_count)/real'(bit_count);
        transient_ber=0.0;
        if (transient_bits!=0) transient_ber=real'(transient_errors)/real'(transient_bits);
        $fdisplay(levels_fd,"true_level_index,adc_code,steady_samples,steady_bit_errors,estimator_decision_visits,final_estimate");
        for (integer k=0; k<4; k++)
            $fdisplay(levels_fd,"%0d,%0d,%0d,%0d,%0d,%.12g", k,mzm_levels[k],
                class_samples[k],class_errors[k],dut.slicer.class_visits[k],dut.slicer.level_estimates[k]);
        $fdisplay(summary_fd,"{");
        $fdisplay(summary_fd,"  \"experiment\": \"static_mzm_adaptive_ber\", \"status\": \"passed\",");
        $fdisplay(summary_fd,"  \"noise\": false, \"ber_measured\": true, \"mu\": %.12g,",TEST_MU);
        $fdisplay(summary_fd,"  \"tia_ohms\": %.12g, \"vpi_v\": %.12g, \"bias_v\": %.12g,",dut.tia_stage.Z_T,dut.MZM_V_PI,dut.MZM_V_BIAS);
        $fdisplay(summary_fd,"  \"laser_power_w\": %.12g, \"adc_fs_diff_v\": %.12g,",dut.LASER_POWER,dut.ADC_FS_DIFF);
        $fdisplay(summary_fd,"  \"initial_levels_adc_code\": [%.12g,%.12g,%.12g,%.12g],",L0,L1,L2,L3);
        $fdisplay(summary_fd,"  \"true_levels_adc_code\": [%0d,%0d,%0d,%0d],",mzm_levels[0],mzm_levels[1],mzm_levels[2],mzm_levels[3]);
        $fdisplay(summary_fd,"  \"oracle_thresholds_adc_code\": [%.12g,%.12g,%.12g],",oracle_thresholds[0],oracle_thresholds[1],oracle_thresholds[2]);
        $fdisplay(summary_fd,"  \"final_levels_adc_code\": [%.12g,%.12g,%.12g,%.12g],",dut.slicer.level_estimates[0],dut.slicer.level_estimates[1],dut.slicer.level_estimates[2],dut.slicer.level_estimates[3]);
        $fdisplay(summary_fd,"  \"final_thresholds_adc_code\": [%.12g,%.12g,%.12g],",observed_thresholds[0],observed_thresholds[1],observed_thresholds[2]);
        $fdisplay(summary_fd,"  \"convergence_tolerance_lsb\": %.12g, \"required_consecutive_groups\": 4,",convergence_tolerance);
        if (convergence_symbols<0)
            $fdisplay(summary_fd,"  \"converged\": false, \"convergence_symbols\": null, \"convergence_confirmed_symbols\": null,");
        else
            $fdisplay(summary_fd,"  \"converged\": true, \"convergence_symbols\": %0d, \"convergence_confirmed_symbols\": %0d,",convergence_symbols,convergence_confirmed_symbols);
        $fdisplay(summary_fd,"  \"final_threshold_rmse_lsb\": %.12g, \"final_max_threshold_error_lsb\": %.12g,",threshold_rmse,max_threshold_error);
        $fdisplay(summary_fd,"  \"guard_events\": %0d, \"unknown_samples\": %0d,",dut.slicer.guard_count,dut.slicer.unknown_count);
        $fdisplay(summary_fd,"  \"settle_words\": %0d, \"transient_bits\": %0d, \"transient_errors\": %0d,",settle_words,transient_bits,transient_errors);
        if (transient_bits==0) $fdisplay(summary_fd,"  \"transient_ber\": null,");
        else $fdisplay(summary_fd,"  \"transient_ber\": %.12g,",transient_ber);
        $fdisplay(summary_fd,"  \"measure_words\": %0d, \"samples\": %0d,",measure_words,steady_samples);
        $fdisplay(summary_fd,"  \"compared_bits\": %0d, \"bit_errors\": %0d, \"ber\": %.12g,",bit_count,error_count,steady_ber);
        $fdisplay(summary_fd,"  \"acquisition_ps\": %.12g, \"adaptive_start_ps\": %.12g,",acquisition_ps,adaptive_start_ps);
        $fdisplay(summary_fd,"  \"measurement_start_ps\": %.12g, \"measurement_end_ps\": %.12g,",measurement_start_ps,measurement_end_ps);
        $fdisplay(summary_fd,"  \"sample_period_ps\": 18.824, \"trace_word_limit\": %0d,",trace_words);
        $fdisplay(summary_fd,"  \"checker_phase_preserved\": true, \"oracle_updates_estimator\": false");
        $fdisplay(summary_fd,"}");
        $fclose(summary_fd); $fclose(trace_fd); $fclose(levels_fd);
        $display("Adaptive mu=%.8g: transient %0d/%0d errors/bits; steady %0d/%0d, BER=%.12g",
            TEST_MU,transient_errors,transient_bits,error_count,bit_count,steady_ber);
        $display("Final thresholds: %.6f/%.6f/%.6f; RMSE %.6g LSB",
            observed_thresholds[0],observed_thresholds[1],observed_thresholds[2],threshold_rmse);
        $display("Saved results to %s",results_dir);
    endtask

    initial begin
        ignored=$value$plusargs("SETTLE_WORDS=%d",settle_words);
        ignored=$value$plusargs("MEASURE_WORDS=%d",measure_words);
        ignored=$value$plusargs("TRACE_WORDS=%d",trace_words);
        ignored=$value$plusargs("RESULTS_DIR=%s",results_dir);
        if (settle_words<0 || measure_words<1 || trace_words<0 || TEST_TIA_Z_T<=0 || TEST_MZM_V_PI<=0)
            $fatal(1,"Invalid adaptive run settings");
        for (integer k=0; k<4; k++) begin
            driver_v=(2*k-3)*dut.DSP_GAIN*dut.V_FS_DIFF/128.0;
            power_w=0.5*dut.LASER_POWER*(1.0+$cos(PI*(dut.MZM_V_BIAS+driver_v)/dut.MZM_V_PI));
            current_a=dut.PD_RESPONSIVITY*power_w*(10.0**(-dut.FIBER_LOSS_DB/10.0))+dut.PD_I_DARK;
            adc_v=dut.tia_stage.Z_T*(current_a-dut.TIA_I_BIAS);
            if (adc_v/ADC_LSB>63.0+1e-9 || adc_v/ADC_LSB < -64.0-1e-9)
                $fatal(1,"Calculated MZM voltage exceeds ADC range");
            mzm_levels[k]=adc_round(adc_v/ADC_LSB);
            if (k>0) begin
                if (mzm_levels[k]<=mzm_levels[k-1]) $fatal(1,"Distinct increasing levels required");
                if (mzm_levels[k]-mzm_levels[k-1]<min_spacing)
                    min_spacing=mzm_levels[k]-mzm_levels[k-1];
            end
            class_samples[k]=0; class_errors[k]=0;
        end
        for (integer j=0; j<3; j++) oracle_thresholds[j]=(mzm_levels[j]+mzm_levels[j+1])/2.0;
        convergence_tolerance=0.05 * min_spacing;
        rx_threshold_low=oracle_thresholds[0];
        rx_threshold_mid=oracle_thresholds[1];
        rx_threshold_high=oracle_thresholds[2];
        summary_fd=$fopen({results_dir,"/summary.json"},"w");
        trace_fd=$fopen({results_dir,"/convergence.csv"},"w");
        levels_fd=$fopen({results_dir,"/level_errors.csv"},"w");
        if (!summary_fd || !trace_fd || !levels_fd) $fatal(1,"Create RESULTS_DIR first: %s",results_dir);
        $fdisplay(trace_fd,"adaptive_symbols,time_ps,phase,level_0,level_1,level_2,level_3,threshold_low,threshold_mid,threshold_high,threshold_rmse_lsb,max_threshold_error_lsb,word_errors,window_errors,window_bits,visit_0,visit_1,visit_2,visit_3,guard_count,unknown_count");
        fir_taps[0]=1.0; fir_taps[1]=0.0; fir_taps[2]=0.0;
        fork
            begin
                #((settle_words+measure_words+1000.0)*64.0*18.824);
                $fatal(1,"Adaptive experiment timed out: ready=%b bits=%0d",checker_ready,bit_count);
            end
        join_none
        #1 rst=0;
        #100 rst=1;
        repeat (20) @(posedge recovered_valid);
        #1 check_en=1;
        wait (checker_ready===1'b1);
        acquisition_ps=$realtime;
        // Prove acquisition has not moved or trained the initial estimates.
        if (dut.slicer.level_estimates[0]!=L0 || dut.slicer.level_estimates[1]!=L1 ||
            dut.slicer.level_estimates[2]!=L2 || dut.slicer.level_estimates[3]!=L3)
            $fatal(1,"Acquisition changed the linear initial estimates");
        @(negedge clk_sample);
        check_clear_counts=1;
        rx_adapt_enable=1;
        adaptive_start_ps=$realtime;
        read_metrics(); word_errors=0; write_trace("initial");
        @(negedge clk_sample);
        while (!(recovered_valid===1'b1 && recovered_adaptive_tag===1'b1))
            @(negedge clk_sample);
        if (checker_ready!==1'b1 || bit_count!==64'b0 || error_count!==64'b0)
            $fatal(1,"Acquisition counter clear lost phase");
        check_clear_counts=0;

        repeat (settle_words) collect_word(1'b1);
        if (settle_words>0) begin
            transient_errors=error_count; transient_bits=bit_count;
            if (transient_bits!=128*64'(settle_words) || transient_errors!=predicted_transient_errors)
                $fatal(1,"Transient counters disagree");
            // Clear on an INVALID gap. No adaptive word may be silently dropped.
            @(negedge clk_sample); check_clear_counts=1;
            @(posedge clk_sample);
            if (recovered_valid) $fatal(1,"Counter clear would discard an adaptive word");
            #1;
            if (checker_ready!==1'b1 || bit_count!==64'b0 || error_count!==64'b0)
                $fatal(1,"Steady-state counter clear lost phase");
            @(negedge clk_sample); check_clear_counts=0;
        end
        repeat (measure_words) collect_word(1'b0);
        visits_total=0;
        for (integer k=0; k<4; k++) visits_total=visits_total+dut.slicer.class_visits[k];
        if (checker_ready!==1'b1 || bit_count!=128*64'(measure_words) ||
            2*steady_samples!=bit_count || error_count!=predicted_steady_errors ||
            visits_total!=64*processed_words)
            $fatal(1,"Adaptive word count, phase, visit count, or BER check failed");
        if (trace_words>0 && processed_words>trace_words) write_trace("final");
        save_results();
        $finish;
    end
endmodule

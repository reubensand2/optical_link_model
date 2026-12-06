`timescale 1ps / 1fs

// Stage 4: one optical link/ADC, three receivers: frozen calibration, oracle,
// and continuously adaptive. All acquire once; checker phase survives drift.
module tb_mzm_bias_drift #(
    parameter real TEST_TIA_Z_T=2000.0,
    parameter real TEST_MZM_V_PI=6.0,
    parameter real TEST_MZM_V_BIAS=-TEST_MZM_V_PI/2.0,
    parameter real TEST_MU=1.0/64.0
);
    localparam real PI=3.14159265358979323846;
    localparam real ADC_LSB=4.0/128.0;
    function automatic integer adc_round(input real code);
        if (code>=63.0) adc_round=63;
        else if (code<=-64.0) adc_round=-64;
        else adc_round=int'(code);
    endfunction
    function automatic real adc_voltage(input integer k, input real offset);
        real drive, power;
        drive=(2*k-3)*21.0*4.0/128.0;
        power=0.001*(1.0+$cos(PI*(TEST_MZM_V_BIAS+offset+drive)/TEST_MZM_V_PI));
        adc_voltage=TEST_TIA_Z_T*(0.8*power-0.0008);
    endfunction
    function automatic integer true_code(input integer k, input real offset);
        true_code=adc_round(adc_voltage(k,offset)/ADC_LSB);
    endfunction
    function automatic real midpoint(input integer j, input real offset);
        midpoint=(true_code(j,offset)+true_code(j+1,offset))/2.0;
    endfunction
    function automatic real magnitude(input real value);
        magnitude=(value<0.0) ? -value : value;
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
    function automatic string mode_name(input integer m);
        case (m)
            0: mode_name="frozen_mzm";
            1: mode_name="oracle";
            default: mode_name="adaptive";
        endcase
    endfunction
    localparam real L0=adc_round(-63.0*TEST_TIA_Z_T/5000.0);
    localparam real L1=adc_round(-21.0*TEST_TIA_Z_T/5000.0);
    localparam real L2=adc_round(21.0*TEST_TIA_Z_T/5000.0);
    localparam real L3=adc_round(63.0*TEST_TIA_Z_T/5000.0);

    logic clk_half_rate=0, clk_sample=0, rst=1;
    logic check_en=0, check_clear_counts=0;
    logic rx_adapt_enable=0, rx_adapt_freeze=0, frozen_freeze=0;
    real mzm_bias_offset_v=0.0;
    real rx_noise_v=0.0;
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
        .RX_INIT_LEVEL_2(L2), .RX_INIT_LEVEL_3(L3)) dut (.*);
    always #18.824 clk_half_rate=~clk_half_rate;
    always #9.412 clk_sample=~clk_sample;

    // Reuse the SAME DSP words and valid strobes for the other two receivers.
    wire signed [2:0] frozen_symbols [63:0], oracle_symbols [63:0];
    wire frozen_slice_valid, oracle_slice_valid;
    wire [127:0] mode_data [0:2], mode_masks [0:2];
    wire [63:0] mode_errors [0:2], mode_bits [0:2];
    wire [2:0] mode_ready, mode_valid;
    assign mode_data[2]=recovered_bits;
    assign mode_masks[2]=bit_errors;
    assign mode_errors[2]=error_count;
    assign mode_bits[2]=bit_count;
    assign mode_ready[2]=checker_ready;
    assign mode_valid[2]=recovered_valid;

    rx_slicer #(.B_DSP(12), .USE_EXTERNAL_THRESHOLDS(1'b1),
        .ENABLE_ADAPTATION(1'b1), .ADAPT_MU(TEST_MU),
        .INIT_LEVEL_0(L0), .INIT_LEVEL_1(L1), .INIT_LEVEL_2(L2), .INIT_LEVEL_3(L3)) frozen_slicer (
        .clk(clk_sample), .rst(rst), .valid_in(dut.rx_dsp_valid), .dsp_data(dut.rx_dsp_data),
        .threshold_low(rx_threshold_low), .threshold_mid(rx_threshold_mid),
        .threshold_high(rx_threshold_high), .adapt_enable(rx_adapt_enable),
        .adapt_freeze(frozen_freeze), .pam4_symbols(frozen_symbols), .valid_out(frozen_slice_valid));
    rx_slicer #(.B_DSP(12), .USE_EXTERNAL_THRESHOLDS(1'b1)) oracle_slicer (
        .clk(clk_sample), .rst(rst), .valid_in(dut.rx_dsp_valid), .dsp_data(dut.rx_dsp_data),
        .threshold_low(rx_threshold_low), .threshold_mid(rx_threshold_mid),
        .threshold_high(rx_threshold_high), .adapt_enable(1'b0), .adapt_freeze(1'b0),
        .pam4_symbols(oracle_symbols), .valid_out(oracle_slice_valid));
    symbol_demapper frozen_demapper (.clk(clk_sample), .rst(rst), .valid_in(frozen_slice_valid),
        .pam4_symbols(frozen_symbols), .data_out(mode_data[0]), .valid_out(mode_valid[0]));
    symbol_demapper oracle_demapper (.clk(clk_sample), .rst(rst), .valid_in(oracle_slice_valid),
        .pam4_symbols(oracle_symbols), .data_out(mode_data[1]), .valid_out(mode_valid[1]));
    for (genvar m=0; m<2; m++) begin : extra_checkers
        prbs13_checker_128b prbs_check (.clk(clk_sample), .rst_n(rst), .en(check_en),
            .clear_counts(check_clear_counts), .valid_in(mode_valid[m]), .data_in(mode_data[m]),
            .ready(mode_ready[m]), .global_error(), .bit_errors(mode_masks[m]),
            .error_count(mode_errors[m]), .bit_count(mode_bits[m]));
    end

    integer calibrate_words=1024, pre_words=64, ramp_words=1024, post_words=256;
    real drift_delta_v=0.6;
    real noise_sigma_lsb=3.0;
    integer initial_noise_seed=20261205, noise_seed;
    string results_dir="results/mzm_bias_drift_noise_2k";
    integer ignored, summary_fd, trace_fd;
    logic start_schedule=0;
    integer source_phase=-1, sampled_phase=-1, published_phase=-1;
    real sampled_bias=0.0, published_bias=0.0;
    integer dsp_phase=-1, sliced_phase=-1, received_phase=-1;
    logic sliced_adaptive=0, received_adaptive=0;
    integer sample_classes [0:63], published_classes [0:63];
    real group_noise_sum=0.0, group_noise_squared=0.0;
    real published_noise_sum=0.0, published_noise_squared=0.0;
    real noise_sum=0.0, noise_squared=0.0;
    real measured_noise_mean, measured_noise_rms, measured_noise_std, noise_variance;
    longint unsigned group_overrange=0, published_overrange=0, overrange_count=0;

    // Generate one Gaussian differential-voltage sample for the ONE ADC. A 1 fs
    // scheduling offset lets bias_schedule finish first, avoiding an edge race.
    // Acquisition/calibration stay noiseless; noise starts with the first PRE group.
    // $dist_normal is integer-valued: scale a finely quantized standard normal.
    always @(negedge clk_sample) begin
        #0.001;
        if (rst && start_schedule && source_phase>=0 && noise_sigma_lsb>0.0)
            rx_noise_v = ADC_LSB*noise_sigma_lsb*
                         ($itor($dist_normal(noise_seed,0,1000000))/1000000.0);
        else rx_noise_v=0.0;
    end

    // Bias changes only at the falling edge following an ADC group publication.
    // Every group therefore has one bias value and one experiment phase tag.
    always @(posedge clk_sample) begin
        if (rst) begin
            if (dut.adc_converter.sample_index==0) begin
                sampled_bias=mzm_bias_offset_v; sampled_phase=source_phase;
                group_noise_sum=0.0; group_noise_squared=0.0; group_overrange=0;
            end
            if (magnitude(mzm_bias_offset_v-sampled_bias)>1e-12)
                $fatal(1,"Bias changed inside an ADC group");
            // Verification-only TX labels sampled at the SAME edge as the ADC.
            // No label connection goes to any slicer or adaptation equation.
            case ($signed(serial_data_out))
                -7'sd63: sample_classes[dut.adc_converter.sample_index]=0;
                -7'sd21: sample_classes[dut.adc_converter.sample_index]=1;
                 7'sd21: sample_classes[dut.adc_converter.sample_index]=2;
                 7'sd63: sample_classes[dut.adc_converter.sample_index]=3;
                default: sample_classes[dut.adc_converter.sample_index]=-1;
            endcase
            group_noise_sum=group_noise_sum+rx_noise_v;
            group_noise_squared=group_noise_squared+rx_noise_v*rx_noise_v;
            if ((dut.adc_input_p-dut.adc_input_n)/ADC_LSB < -64.0-1e-9 ||
                (dut.adc_input_p-dut.adc_input_n)/ADC_LSB > 63.0+1e-9)
                group_overrange=group_overrange+1;
            if (dut.adc_converter.sample_index==63) begin
                published_bias=sampled_bias; published_phase=sampled_phase;
                for (integer i=0; i<64; i++) published_classes[i]=sample_classes[i];
                published_noise_sum=group_noise_sum;
                published_noise_squared=group_noise_squared;
                published_overrange=group_overrange;
            end
        end
    end
    // Delay the oracle with the sampled data, not with the current analog bias.
    // These settings are ready before the slicer consumes that DSP word.
    always @(posedge clk_sample or negedge rst) begin
        if (!rst) begin
            dsp_phase<=-1; sliced_phase<=-1; received_phase<=-1;
            sliced_adaptive<=0; received_adaptive<=0;
            rx_threshold_low<=midpoint(0,0.0);
            rx_threshold_mid<=midpoint(1,0.0);
            rx_threshold_high<=midpoint(2,0.0);
        end else begin
            if (adc_valid) begin
                dsp_phase<=published_phase;
                rx_threshold_low<=midpoint(0,published_bias);
                rx_threshold_mid<=midpoint(1,published_bias);
                rx_threshold_high<=midpoint(2,published_bias);
            end
            if (dut.rx_dsp_valid) begin
                sliced_phase<=dsp_phase; sliced_adaptive<=rx_adapt_enable;
            end
            if (dut.slicer_valid) begin
                received_phase<=sliced_phase; received_adaptive<=sliced_adaptive;
            end
        end
    end

    task automatic next_adc_boundary;
        @(negedge clk_sample);
        while (adc_valid!==1'b1) @(negedge clk_sample);
    endtask
    task automatic validate_bias(input real offset);
        real phase, voltage;
        for (integer k=0; k<4; k++) begin
            phase=PI*(TEST_MZM_V_BIAS+offset+(2*k-3)*21.0*4.0/128.0)/TEST_MZM_V_PI;
            voltage=adc_voltage(k,offset);
            if (phase < -PI || phase > 0.0)
                $fatal(1,"Drift must stay on the increasing MZM branch");
            if (voltage/ADC_LSB < -64.0-1e-9 || voltage/ADC_LSB > 63.0+1e-9)
                $fatal(1,"Drift exceeds ADC headroom");
            if (k>0 && true_code(k,offset)<=true_code(k-1,offset))
                $fatal(1,"Drift merges or reverses ADC levels");
        end
    endtask
    initial begin : bias_schedule
        wait (start_schedule===1'b1);
        for (integer w=0; w<pre_words+ramp_words+post_words; w++) begin
            next_adc_boundary();
            if (w<pre_words) begin
                source_phase=0; mzm_bias_offset_v=0.0;
            end else if (w<pre_words+ramp_words) begin
                source_phase=1;
                mzm_bias_offset_v=drift_delta_v*real'(w-pre_words+1)/real'(ramp_words);
            end else begin
                source_phase=2; mzm_bias_offset_v=drift_delta_v;
            end
            validate_bias(mzm_bias_offset_v);
        end
    end

    longint unsigned phase_bits [0:2], phase_errors [0:2][0:2];
    longint unsigned collected_words=0, predicted_errors [0:2];
    integer row_errors [0:2], actual_class;
    logic [127:0] predicted_masks [0:2];
    logic [1:0] truth;
    real frozen_levels [0:3], frozen_thresholds [0:2];
    real current_thresholds [0:2][0:2], rmse [0:2], peak_error [0:2];
    real squared_error_sum [0:2], difference, sum_squared;
    real phase_rmse_sum [0:2][0:2];
    real measurement_start_ps, measurement_end_ps;
    real recovery_tolerance, final_min_spacing=1.0e30;
    integer stable_post_groups=0;
    longint unsigned post_collected_groups=0;
    longint signed recovery_symbols=-1, recovery_confirmed_symbols=-1;

    task automatic next_received_word;
        @(posedge clk_sample);
        while (recovered_valid!==1'b1) @(posedge clk_sample);
        if (mode_valid!==3'b111 || mode_ready!==3'b111 || !check_en)
            $fatal(1,"Receiver valid/lock mismatch");
    endtask
    task automatic read_metrics;
        current_thresholds[0][0]=frozen_slicer.active_threshold_low;
        current_thresholds[0][1]=frozen_slicer.active_threshold_mid;
        current_thresholds[0][2]=frozen_slicer.active_threshold_high;
        current_thresholds[1][0]=rx_threshold_low;
        current_thresholds[1][1]=rx_threshold_mid;
        current_thresholds[1][2]=rx_threshold_high;
        current_thresholds[2][0]=dut.slicer.active_threshold_low;
        current_thresholds[2][1]=dut.slicer.active_threshold_mid;
        current_thresholds[2][2]=dut.slicer.active_threshold_high;
        for (integer m=0; m<3; m++) begin
            sum_squared=0.0;
            for (integer j=0; j<3; j++) begin
                difference=current_thresholds[m][j]-midpoint(j,published_bias);
                sum_squared=sum_squared+difference*difference;
                if (magnitude(difference)>peak_error[m]) peak_error[m]=magnitude(difference);
            end
            rmse[m]=$sqrt(sum_squared/3.0);
            squared_error_sum[m]=squared_error_sum[m]+rmse[m]*rmse[m];
            phase_rmse_sum[received_phase][m]=phase_rmse_sum[received_phase][m]+rmse[m]*rmse[m];
        end
    endtask
    task automatic collect_word;
        next_received_word();
        if (received_phase<0 || received_phase>2 || received_phase!=published_phase)
            $fatal(1,"Measurement phase does not match the published ADC group");
        if (collected_words==0) measurement_start_ps=$realtime;
        for (integer m=0; m<3; m++) begin
            if ($isunknown(mode_data[m])) $fatal(1,"Unknown recovered bits");
            predicted_masks[m]='0;
        end
        for (integer i=0; i<64; i++) begin
            if ($isunknown(samples[i])) $fatal(1,"Unknown ADC sample");
            actual_class=published_classes[i];
            if (actual_class<0 || actual_class>3) $fatal(1,"Invalid sampled TX symbol label");
            truth=gray_label(actual_class);
            for (integer m=0; m<3; m++) begin
                predicted_masks[m][2*i]=mode_data[m][2*i]^truth[1];
                predicted_masks[m][2*i+1]=mode_data[m][2*i+1]^truth[0];
            end
        end
        #1;
        phase_bits[received_phase]=phase_bits[received_phase]+128;
        for (integer m=0; m<3; m++) begin
            if (mode_masks[m]!==predicted_masks[m])
                $fatal(1,"Receiver %0d PRBS reference disagrees with true labels",m);
            row_errors[m]=0;
            for (integer b=0; b<128; b++) row_errors[m]=row_errors[m]+int'(mode_masks[m][b]);
            predicted_errors[m]=predicted_errors[m]+row_errors[m];
            phase_errors[received_phase][m]=phase_errors[received_phase][m]+row_errors[m];
        end
        if (noise_sigma_lsb==0.0 && row_errors[1]!=0)
            $fatal(1,"Noiseless oracle made errors: check oracle/data alignment");
        noise_sum=noise_sum+published_noise_sum;
        noise_squared=noise_squared+published_noise_squared;
        overrange_count=overrange_count+published_overrange;
        for (integer k=0; k<4; k++)
            if (frozen_slicer.level_estimates[k]!=frozen_levels[k])
                $fatal(1,"Frozen calibration changed during drift");
        collected_words=collected_words+1;
        measurement_end_ps=$realtime-1.0;
        read_metrics();
        if (received_phase==2) begin
            post_collected_groups=post_collected_groups+1;
            if (rmse[2]<recovery_tolerance) stable_post_groups=stable_post_groups+1;
            else stable_post_groups=0;
            if (stable_post_groups>=4 && recovery_symbols<0) begin
                recovery_symbols=64*(post_collected_groups-3);
                recovery_confirmed_symbols=64*post_collected_groups;
            end
        end
        $fwrite(trace_fd,"%0d,%.6f,%0d,%.12g,%.12g",collected_words*64,
            measurement_end_ps,received_phase,published_bias,TEST_MZM_V_BIAS+published_bias);
        for (integer k=0; k<4; k++) $fwrite(trace_fd,",%0d",true_code(k,published_bias));
        for (integer m=0; m<3; m++)
            for (integer j=0; j<3; j++) $fwrite(trace_fd,",%.12g",current_thresholds[m][j]);
        for (integer m=0; m<3; m++) $fwrite(trace_fd,",%.12g",rmse[m]);
        for (integer m=0; m<3; m++) $fwrite(trace_fd,",%0d",row_errors[m]);
        for (integer m=0; m<3; m++) $fwrite(trace_fd,",%0d",mode_errors[m]);
        $fdisplay(trace_fd,",%0d",bit_count);
    endtask

    task automatic save_results;
        measured_noise_mean=noise_sum/(64.0*real'(collected_words));
        measured_noise_rms=$sqrt(noise_squared/(64.0*real'(collected_words)));
        noise_variance=measured_noise_rms*measured_noise_rms-measured_noise_mean*measured_noise_mean;
        if (noise_variance<0.0) noise_variance=0.0;
        measured_noise_std=$sqrt(noise_variance);
        $fdisplay(summary_fd,"{");
        $fdisplay(summary_fd,"  \"experiment\": \"mzm_bias_drift\", \"status\": \"passed\", \"noise\": %s,",(noise_sigma_lsb>0.0)?"true":"false");
        $fdisplay(summary_fd,"  \"noise_sigma_lsb\": %.12g, \"noise_sigma_v\": %.12g, \"noise_seed\": %0d,",noise_sigma_lsb,noise_sigma_lsb*ADC_LSB,initial_noise_seed);
        $fdisplay(summary_fd,"  \"noise_during_calibration\": false, \"noise_mean_v_measured\": %.12g,",measured_noise_mean);
        $fdisplay(summary_fd,"  \"noise_rms_v_measured\": %.12g, \"noise_std_v_measured\": %.12g,",measured_noise_rms,measured_noise_std);
        $fdisplay(summary_fd,"  \"adc_overrange_samples\": %0d,",overrange_count);
        $fdisplay(summary_fd,"  \"oracle_rule\": \"midpoints of known noiseless ADC levels\",");
        $fdisplay(summary_fd,"  \"tia_ohms\": %.12g, \"vpi_v\": %.12g, \"base_bias_v\": %.12g,",TEST_TIA_Z_T,TEST_MZM_V_PI,TEST_MZM_V_BIAS);
        $fdisplay(summary_fd,"  \"mu\": %.12g, \"drift_delta_v\": %.12g, \"drift_delta_rad\": %.12g,",TEST_MU,drift_delta_v,PI*drift_delta_v/TEST_MZM_V_PI);
        $fdisplay(summary_fd,"  \"sample_period_ps\": 18.824, \"calibrate_words\": %0d,",calibrate_words);
        $fdisplay(summary_fd,"  \"pre_words\": %0d, \"ramp_words\": %0d, \"post_words\": %0d,",pre_words,ramp_words,post_words);
        $fdisplay(summary_fd,"  \"phase_bits\": [%0d,%0d,%0d],",phase_bits[0],phase_bits[1],phase_bits[2]);
        $fdisplay(summary_fd,"  \"frozen_thresholds_adc_code\": [%.12g,%.12g,%.12g],",frozen_thresholds[0],frozen_thresholds[1],frozen_thresholds[2]);
        $fdisplay(summary_fd,"  \"frozen_is_calibrated_mzm\": true, \"checker_phase_preserved\": true,");
        $fdisplay(summary_fd,"  \"measurement_start_ps\": %.12g, \"measurement_end_ps\": %.12g,",measurement_start_ps,measurement_end_ps);
        $fdisplay(summary_fd,"  \"adaptive_guard_events\": %0d, \"adaptive_unknown_samples\": %0d,",dut.slicer.guard_count,dut.slicer.unknown_count);
        $fdisplay(summary_fd,"  \"recovery_tolerance_lsb\": %.12g, \"recovery_required_groups\": 4,",recovery_tolerance);
        if (recovery_symbols<0)
            $fdisplay(summary_fd,"  \"post_recovery_symbols\": null, \"post_recovery_confirmed_symbols\": null,");
        else
            $fdisplay(summary_fd,"  \"post_recovery_symbols\": %0d, \"post_recovery_confirmed_symbols\": %0d,",recovery_symbols,recovery_confirmed_symbols);
        $fdisplay(summary_fd,"  \"receivers\": [");
        for (integer m=0; m<3; m++) begin
            $fdisplay(summary_fd,"    {\"name\": \"%s\", \"compared_bits\": %0d, \"bit_errors\": %0d, \"ber\": %.12g,",
                mode_name(m),mode_bits[m],mode_errors[m],real'(mode_errors[m])/real'(mode_bits[m]));
            $fdisplay(summary_fd,"     \"phase_errors\": [%0d,%0d,%0d],",phase_errors[0][m],phase_errors[1][m],phase_errors[2][m]);
            $fdisplay(summary_fd,"     \"phase_ber\": [%.12g,%.12g,%.12g],",
                real'(phase_errors[0][m])/real'(phase_bits[0]),real'(phase_errors[1][m])/real'(phase_bits[1]),real'(phase_errors[2][m])/real'(phase_bits[2]));
            $fdisplay(summary_fd,"     \"threshold_rmse_lsb\": %.12g, \"peak_threshold_error_lsb\": %.12g,",
                $sqrt(squared_error_sum[m]/real'(collected_words)),peak_error[m]);
            $fdisplay(summary_fd,"     \"phase_threshold_rmse_lsb\": [%.12g,%.12g,%.12g]}%s",
                $sqrt(phase_rmse_sum[0][m]/real'(pre_words)),
                $sqrt(phase_rmse_sum[1][m]/real'(ramp_words)),
                $sqrt(phase_rmse_sum[2][m]/real'(post_words)),(m==2)?"":",");
            $display("%s: %0d errors / %0d bits; BER %.12g",
                mode_name(m),mode_errors[m],mode_bits[m],real'(mode_errors[m])/real'(mode_bits[m]));
        end
        $fdisplay(summary_fd,"  ]");
        $fdisplay(summary_fd,"}");
        $fclose(summary_fd); $fclose(trace_fd);
        $display("Saved drift results to %s",results_dir);
    endtask

    initial begin
        ignored=$value$plusargs("CALIBRATE_WORDS=%d",calibrate_words);
        ignored=$value$plusargs("PRE_WORDS=%d",pre_words);
        ignored=$value$plusargs("RAMP_WORDS=%d",ramp_words);
        ignored=$value$plusargs("POST_WORDS=%d",post_words);
        ignored=$value$plusargs("DRIFT_DELTA_V=%f",drift_delta_v);
        ignored=$value$plusargs("NOISE_SIGMA_LSB=%f",noise_sigma_lsb);
        ignored=$value$plusargs("NOISE_SEED=%d",initial_noise_seed);
        noise_seed=initial_noise_seed;
        ignored=$value$plusargs("RESULTS_DIR=%s",results_dir);
        if (calibrate_words<1 || pre_words<1 || ramp_words<1 || post_words<1 ||
            TEST_TIA_Z_T<=0 || TEST_MZM_V_PI<=0 || noise_sigma_lsb<0.0)
            $fatal(1,"Invalid drift/noise settings");
        validate_bias(0.0); validate_bias(drift_delta_v);
        for (integer j=0; j<3; j++)
            if (true_code(j+1,drift_delta_v)-true_code(j,drift_delta_v)<final_min_spacing)
                final_min_spacing=true_code(j+1,drift_delta_v)-true_code(j,drift_delta_v);
        recovery_tolerance=0.05*final_min_spacing;
        for (integer p=0; p<3; p++) begin
            phase_bits[p]=0;
            for (integer m=0; m<3; m++) begin
                phase_errors[p][m]=0; phase_rmse_sum[p][m]=0.0;
            end
        end
        for (integer m=0; m<3; m++) begin
            predicted_errors[m]=0; peak_error[m]=0.0; squared_error_sum[m]=0.0;
        end
        summary_fd=$fopen({results_dir,"/summary.json"},"w");
        trace_fd=$fopen({results_dir,"/tracking.csv"},"w");
        if (!summary_fd || !trace_fd) $fatal(1,"Create RESULTS_DIR first: %s",results_dir);
        $fdisplay(trace_fd,"symbols,time_ps,phase,bias_offset_v,bias_v,true_level_0,true_level_1,true_level_2,true_level_3,frozen_low,frozen_mid,frozen_high,oracle_low,oracle_mid,oracle_high,adaptive_low,adaptive_mid,adaptive_high,frozen_rmse_lsb,oracle_rmse_lsb,adaptive_rmse_lsb,frozen_word_errors,oracle_word_errors,adaptive_word_errors,frozen_total_errors,oracle_total_errors,adaptive_total_errors,compared_bits");
        fir_taps[0]=1.0; fir_taps[1]=0.0; fir_taps[2]=0.0;
        fork
            begin
                #((calibrate_words+pre_words+ramp_words+post_words+1000.0)*64.0*18.824);
                $fatal(1,"Bias drift timed out: ready=%b bits=%0d",mode_ready,bit_count);
            end
        join_none
        #1 rst=0;
        #100 rst=1;
        repeat (20) @(posedge recovered_valid);
        #1 check_en=1;
        wait (mode_ready===3'b111);
        @(negedge clk_sample);
        check_clear_counts=1; rx_adapt_enable=1;
        @(negedge clk_sample);
        while (!(recovered_valid===1'b1 && received_adaptive===1'b1)) @(negedge clk_sample);
        check_clear_counts=0;
        repeat (calibrate_words) begin
            next_received_word();
            #1;
        end
        // A valid maintenance experiment must start correctly calibrated.
        for (integer k=0; k<4; k++) begin
            if (magnitude(dut.slicer.level_estimates[k]-true_code(k,0.0))>1e-6 ||
                magnitude(frozen_slicer.level_estimates[k]-true_code(k,0.0))>1e-6)
                $fatal(1,"Nominal calibration incomplete; increase CALIBRATE_WORDS");
            frozen_levels[k]=frozen_slicer.level_estimates[k];
        end
        for (integer j=0; j<3; j++) frozen_thresholds[j]=(frozen_levels[j]+frozen_levels[j+1])/2.0;
        @(negedge clk_sample);
        frozen_freeze=1; check_clear_counts=1; start_schedule=1;
        // Clear until the first PRE word, releasing before its checking edge.
        @(negedge clk_sample);
        while (!(recovered_valid===1'b1 && received_phase>=0)) @(negedge clk_sample);
        for (integer m=0; m<3; m++)
            if (mode_ready[m]!==1'b1 || mode_bits[m]!==64'b0 || mode_errors[m]!==64'b0)
                $fatal(1,"Measurement counter clear lost phase or retained counts");
        check_clear_counts=0;
        repeat (pre_words+ramp_words+post_words) collect_word();
        if (phase_bits[0]!=128*64'(pre_words) || phase_bits[1]!=128*64'(ramp_words) ||
            phase_bits[2]!=128*64'(post_words)) $fatal(1,"Phase window counts differ");
        for (integer m=0; m<3; m++)
            if (mode_bits[m]!=128*collected_words || mode_errors[m]!=predicted_errors[m])
                $fatal(1,"Receiver %0d count/prediction mismatch",m);
        save_results();
        $finish;
    end
endmodule

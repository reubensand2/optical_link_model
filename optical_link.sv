`timescale 1ps / 1fs

// IMDD link: TX -> nonlinear MZM (optional bias drift) -> fiber -> PD/TIA -> RX.
// serial_data_out is the complete signed DAC input word at each sample time.
// Optical interfaces carry power in watts. The optical blocks are clockless;
// other analog blocks remain ideal.
module optical_link #(
    parameter int unsigned B_DAC = 7,
    parameter int unsigned B_ADC = 7,
    parameter int unsigned B_DSP = 12,
    parameter int unsigned N_TAPS = 3,
    parameter int DSP_GAIN = ((2**(B_DAC-1))-1) / 3,
    parameter real V_FS_DIFF = 4.0,
    parameter real V_CM = 1.0,
    parameter real ADC_FS_DIFF = 4.0,
    // Original linear-reference constants, retained for stage-1 bench calculations.
    // These two parameters do not control the MZM transfer.
    parameter real OPTICAL_P_BIAS = 1.0e-3,
    parameter real OPTICAL_K_W_PER_V = 0.25e-3,
    parameter real LASER_POWER = 2.0e-3,
    parameter real MZM_V_PI = 6.0,
    parameter real MZM_V_BIAS = -MZM_V_PI / 2.0,
    parameter real FIBER_LOSS_DB = 0.0,
    parameter real PD_RESPONSIVITY = 0.8,
    parameter real PD_I_DARK = 0.0,
    parameter real TIA_Z_T = 5.0e3,
    parameter real TIA_I_BIAS = 0.8e-3,
    parameter real TIA_V_CM = 1.0,
    // Thresholds in ADC/DSP code units. Defaults match nominal +/-21, +/-63.
    parameter real RX_THRESH_LOW = -42.0,
    parameter real RX_THRESH_MID = 0.0,
    parameter real RX_THRESH_HIGH = 42.0,
    parameter int unsigned CHECK_ACQUIRE_WORDS = 3,
    parameter bit RX_USE_EXTERNAL_THRESHOLDS = 1'b0,
    parameter bit RX_ENABLE_ADAPTATION = 1'b0,
    parameter real RX_ADAPT_MU = 1.0/64.0,
    parameter real RX_INIT_LEVEL_0 = -63.0,
    parameter real RX_INIT_LEVEL_1 = -21.0,
    parameter real RX_INIT_LEVEL_2 = 21.0,
    parameter real RX_INIT_LEVEL_3 = 63.0,
    parameter real RX_MIN_LEVEL_SPACING = 1.0
) (
    input  logic clk_half_rate,       // 26.5625 GHz for 53.125 GS/s
    input  logic clk_sample,          // 53.125 GHz; sample halfway between DAC updates
    input  logic rst,                 // Active low
    input  logic check_en,            // Enable after the full pipeline fills
    input  logic check_clear_counts,  // Clear BER results without losing phase
    input  real rx_threshold_low,     // Used only with RX_USE_EXTERNAL_THRESHOLDS
    input  real rx_threshold_mid,
    input  real rx_threshold_high,
    input  logic rx_adapt_enable,
    input  logic rx_adapt_freeze,
    input  real mzm_bias_offset_v,    // Added to MZM_V_BIAS; tie to zero for static runs
    input  real rx_noise_v,           // Differential receiver noise at ADC input; zero disables
    input  real fir_taps [N_TAPS-1:0], // Reserved for the TX FIR; currently unused
    output wire clk_parallel,        // 830.078125 MHz at the target rate
    output wire signed [B_DAC-1:0] serial_data_out,
    output real v_p,
    output real v_n,
    output wire signed [B_ADC-1:0] samples [63:0],
    output wire adc_valid,
    output wire [127:0] recovered_bits,
    output wire recovered_valid,
    output wire checker_ready,
    output wire global_error,
    output wire [127:0] bit_errors,
    output wire [63:0] error_count,
    output wire [63:0] bit_count
);
    wire [127:0] prbs_data;
    wire [127:0] rate_matched_data;
    wire signed [2:0] pam4_symbols [63:0];
    wire signed [B_DAC-1:0] dsp_data [63:0];
    wire [63:0] serializer_data [B_DAC-1:0];
    wire [B_DAC-1:0] lane_parallel_clocks;
    real afe_p, afe_n;
    real adc_input_p, adc_input_n;
    real p_opt_tx, p_opt_rx, i_pd_out;
    real tia_p, tia_n;
    wire signed [B_DSP-1:0] rx_dsp_data [63:0];
    wire signed [2:0] rx_symbols [63:0];
    wire [127:0] demapped_bits;
    wire rx_dsp_valid, slicer_valid, demapper_valid;

    // All lane dividers share reset and the same ideal clock, so they have
    // identical phases. Lane 0 supplies the common upstream word clock.
    assign clk_parallel = lane_parallel_clocks[0];

    prbs13_gen_128b prbs_gen (
        .clk(clk_parallel), .rst(rst), .en(1'b1), .data_out(prbs_data)
    );

    rate_match_tx rate_matcher (
        .clk_input(clk_parallel), .clk_output(clk_parallel), .rst(rst),
        .data_in(prbs_data), .valid_in(1'b1), .data_out(rate_matched_data),
        .valid_out(), .fifo_full(), .fifo_empty()
    );

    symbol_mapper mapper (
        .clk(clk_parallel), .rst(rst), .data_in(rate_matched_data),
        .pam4_symbols(pam4_symbols)
    );

    tx_dsp #(.B_DAC(B_DAC), .N_TAPS(N_TAPS), .OUTPUT_GAIN(DSP_GAIN)) dsp (
        .clk(clk_parallel), .rst(rst), .pam4_symbols(pam4_symbols),
        .fir_taps(fir_taps), .dsp_data_out(dsp_data)
    );

    for (genvar b = 0; b < B_DAC; b++) begin : bit_lanes
        // The serializer sends its MSB first; DSP sample 0 is earliest.
        for (genvar i = 0; i < 64; i++) begin : sample_wiring
            assign serializer_data[b][63-i] = dsp_data[i][b];
        end

        serializer_64to1 serializer (
            .clk_64g(clk_half_rate), .rst_n(rst),
            .serializer_in(serializer_data[b]), .data_out(serial_data_out[b]),
            .clk_parallel(lane_parallel_clocks[b])
        );
    end

    dac_driver #(.B_DAC(B_DAC), .V_FS_DIFF(V_FS_DIFF), .V_CM(V_CM)) dac (
        .serializer_in(serial_data_out), .v_p(v_p), .v_n(v_n)
    );

    optical_device #(.P_LASER(LASER_POWER), .V_PI(MZM_V_PI),
                     .V_BIAS(MZM_V_BIAS)) modulator (
        .v_p(v_p), .v_n(v_n), .bias_offset_v(mzm_bias_offset_v), .p_opt_out(p_opt_tx)
    );

    optical_fiber #(.LOSS_DB(FIBER_LOSS_DB)) channel (
        .p_opt_in(p_opt_tx), .p_opt_out(p_opt_rx)
    );

    photodiode #(.RESPONSIVITY(PD_RESPONSIVITY), .I_DARK(PD_I_DARK)) pd (
        .p_opt_in(p_opt_rx), .i_pd_out(i_pd_out)
    );

    tia #(.Z_T(TIA_Z_T), .I_BIAS(TIA_I_BIAS), .V_CM(TIA_V_CM)) tia_stage (
        .i_pd_in(i_pd_out), .v_p(tia_p), .v_n(tia_n)
    );

    vga_ctle afe (
        .v_p_in(tia_p), .v_n_in(tia_n), .v_p_out(afe_p), .v_n_out(afe_n)
    );

    // A single shared noise value changes only differential voltage, not common
    // mode. The bench generates it before each sampling edge. Default benches
    // tie this input to zero, preserving the noiseless link.
    assign adc_input_p = afe_p + rx_noise_v/2.0;
    assign adc_input_n = afe_n - rx_noise_v/2.0;
    adc #(.B_ADC(B_ADC), .V_FS_DIFF(ADC_FS_DIFF)) adc_converter (
        .clk(clk_sample), .rst(rst), .v_p(adc_input_p), .v_n(adc_input_n),
        .adc_data_out(samples), .valid_out(adc_valid)
    );

    rx_dsp #(.B_ADC(B_ADC), .B_DSP(B_DSP), .N_TAPS(N_TAPS)) rx_dsp_bypass (
        .clk(clk_sample), .rst(rst), .valid_in(adc_valid),
        .adc_data_in(samples), .fir_taps(fir_taps),
        .dsp_data(rx_dsp_data), .valid_out(rx_dsp_valid)
    );

    rx_slicer #(.B_DSP(B_DSP), .THRESH_LOW(RX_THRESH_LOW),
                .THRESH_MID(RX_THRESH_MID), .THRESH_HIGH(RX_THRESH_HIGH),
                .USE_EXTERNAL_THRESHOLDS(RX_USE_EXTERNAL_THRESHOLDS),
                .ENABLE_ADAPTATION(RX_ENABLE_ADAPTATION), .ADAPT_MU(RX_ADAPT_MU),
                .INIT_LEVEL_0(RX_INIT_LEVEL_0), .INIT_LEVEL_1(RX_INIT_LEVEL_1),
                .INIT_LEVEL_2(RX_INIT_LEVEL_2), .INIT_LEVEL_3(RX_INIT_LEVEL_3),
                .MIN_LEVEL_SPACING(RX_MIN_LEVEL_SPACING)) slicer (
        .clk(clk_sample), .rst(rst), .valid_in(rx_dsp_valid),
        .threshold_low(rx_threshold_low), .threshold_mid(rx_threshold_mid),
        .threshold_high(rx_threshold_high),
        .adapt_enable(rx_adapt_enable), .adapt_freeze(rx_adapt_freeze),
        .dsp_data(rx_dsp_data), .pam4_symbols(rx_symbols), .valid_out(slicer_valid)
    );

    symbol_demapper demapper (
        .clk(clk_sample), .rst(rst), .valid_in(slicer_valid),
        .pam4_symbols(rx_symbols), .data_out(demapped_bits), .valid_out(demapper_valid)
    );

    rate_match_rx rx_rate_matcher (
        .clk_input(clk_sample), .clk_output(clk_sample), .rst(rst),
        .data_in(demapped_bits), .valid_in(demapper_valid),
        .data_out(recovered_bits), .valid_out(recovered_valid),
        .fifo_full(), .fifo_empty()
    );

    prbs13_checker_128b #(.ACQUIRE_WORDS(CHECK_ACQUIRE_WORDS)) prbs_check (
        .clk(clk_sample), .rst_n(rst), .en(check_en),
        .clear_counts(check_clear_counts),
        .valid_in(recovered_valid), .data_in(recovered_bits),
        .ready(checker_ready), .global_error(global_error),
        .bit_errors(bit_errors), .error_count(error_count), .bit_count(bit_count)
    );

endmodule

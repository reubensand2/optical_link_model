`timescale 1ps / 1fs

// Digital loopback: PRBS -> PAM4 -> DSP -> serializers -> RX -> PRBS checker.
// serial_data_out is the complete signed DAC input word at each sample time.
// Analog/optical blocks will replace the direct TX-to-RX connection later.
module optical_link #(
    parameter int unsigned B_DAC = 7,
    parameter int unsigned N_TAPS = 3
) (
    input  logic clk_half_rate,       // 26.5625 GHz for 53.125 GS/s
    input  logic rst,                 // Active low
    input  logic check_en,            // Enable after the full pipeline fills
    input  real fir_taps [N_TAPS-1:0], // Reserved for the TX FIR; currently unused
    output wire clk_parallel,        // 830.078125 MHz at the target rate
    output wire signed [B_DAC-1:0] serial_data_out,
    output wire rx_clk_parallel,
    output wire signed [B_DAC-1:0] samples [63:0],
    output wire [127:0] recovered_bits,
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

    tx_dsp #(.B_DAC(B_DAC), .N_TAPS(N_TAPS)) dsp (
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

    pam4_rx_digital #(.B_DAC(B_DAC)) rx (
        .clk_half_rate(clk_half_rate), .rst_n(rst), .check_en(check_en),
        .data_in(serial_data_out), .clk_parallel(rx_clk_parallel),
        .samples(samples), .recovered_bits(recovered_bits),
        .checker_ready(checker_ready), .global_error(global_error),
        .bit_errors(bit_errors), .error_count(error_count), .bit_count(bit_count)
    );

endmodule

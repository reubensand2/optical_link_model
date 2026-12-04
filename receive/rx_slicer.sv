module rx_slicer #(
    parameter int unsigned N_SYMBOLS = 64,
    parameter int unsigned B_DSP = 12,
    parameter real THRESH_LOW = -42.0,
    parameter real THRESH_MID = 0.0,
    parameter real THRESH_HIGH = 42.0,
    parameter bit USE_EXTERNAL_THRESHOLDS = 1'b0
) (
    input logic     clk,
    input logic     rst,
    input logic     valid_in,
    input logic signed [B_DSP-1:0] dsp_data [N_SYMBOLS-1:0],
    input real threshold_low,
    input real threshold_mid,
    input real threshold_high,
    output logic signed [2:0] pam4_symbols [N_SYMBOLS-1:0],
    output logic valid_out
);
    // Default preserves parameter-based slicing. The BER experiment enables
    // external thresholds to switch calibration at runtime, between valid words.
    wire real active_threshold_low, active_threshold_mid, active_threshold_high;
    assign active_threshold_low = USE_EXTERNAL_THRESHOLDS ? threshold_low : THRESH_LOW;
    assign active_threshold_mid = USE_EXTERNAL_THRESHOLDS ? threshold_mid : THRESH_MID;
    assign active_threshold_high = USE_EXTERNAL_THRESHOLDS ? threshold_high : THRESH_HIGH;

    // Thresholds are in DSP/ADC code units. Decisions are normalized signed
    // PAM4 amplitudes, not reconstructed seven-bit DAC codes. Exact threshold
    // ties select the upper level. Real thresholds allow half-code midpoints.
    // Defaults assume -63/-21/+21/+63 input levels.
    always_ff @(posedge clk or negedge rst) begin
        if (!rst) begin
            valid_out <= 1'b0;
            for (int i = 0; i < N_SYMBOLS; i++)
                pam4_symbols[i] <= '0;
        end else begin
            valid_out <= valid_in;
            if (valid_in) begin
                for (int i = 0; i < N_SYMBOLS; i++) begin
                    if ($isunknown(dsp_data[i]))
                        pam4_symbols[i] <= 'x;
                    else if ($signed(dsp_data[i]) < active_threshold_low)
                        pam4_symbols[i] <= -3'sd3;
                    else if ($signed(dsp_data[i]) < active_threshold_mid)
                        pam4_symbols[i] <= -3'sd1;
                    else if ($signed(dsp_data[i]) < active_threshold_high)
                        pam4_symbols[i] <= 3'sd1;
                    else
                        pam4_symbols[i] <= 3'sd3;
                end
            end
        end
    end
    
endmodule

module rx_slicer #(
    parameter int unsigned N_SYMBOLS = 64,
    parameter int unsigned B_DSP = 12,
    parameter int THRESH_LOW = -42,
    parameter int THRESH_MID = 0,
    parameter int THRESH_HIGH = 42
) (
    input logic     clk,
    input logic     rst,
    input logic     valid_in,
    input logic signed [B_DSP-1:0] dsp_data [N_SYMBOLS-1:0],
    output logic signed [2:0] pam4_symbols [N_SYMBOLS-1:0],
    output logic valid_out
);

    // Thresholds are in DSP/ADC code units. Decisions are normalized signed
    // PAM4 amplitudes, not reconstructed seven-bit DAC codes. Exact threshold
    // ties select the upper level. Defaults assume -63/-21/+21/+63 input levels.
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
                    else if ($signed(dsp_data[i]) < THRESH_LOW)
                        pam4_symbols[i] <= -3'sd3;
                    else if ($signed(dsp_data[i]) < THRESH_MID)
                        pam4_symbols[i] <= -3'sd1;
                    else if ($signed(dsp_data[i]) < THRESH_HIGH)
                        pam4_symbols[i] <= 3'sd1;
                    else
                        pam4_symbols[i] <= 3'sd3;
                end
            end
        end
    end
    
endmodule

module dac_driver #(
    parameter int unsigned B_DAC = 7,
    parameter real V_FS_DIFF = 4.0, // Nominal differential full-scale range, volts
    parameter real V_CM = 1.0       // Illustrative common mode, not a device specification
) (
    input   logic signed [B_DAC-1:0] serializer_in,
    output  real    v_p,
    output  real    v_n 
);
    localparam real V_LSB = V_FS_DIFF / (2.0**B_DAC);
    real v_diff;

    // Ideal clockless conversion. The serializer determines update timing.
    // Signed codes -64..63 give -V_FS_DIFF/2 .. V_FS_DIFF/2 - V_LSB at 7 bits.
    // No load dependence, settling, bandwidth limit, noise, or predriver yet.
    always_comb begin
        v_diff = $itor($signed(serializer_in)) * V_LSB;
        v_p = V_CM + v_diff / 2.0;
        v_n = V_CM - v_diff / 2.0;
    end
endmodule

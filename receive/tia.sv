module tia #(
    parameter real Z_T = 5.0e3,      // Differential transimpedance, V/A (ohms)
    parameter real I_BIAS = 0.8e-3,  // Configured DC current to subtract, A
    parameter real V_CM = 1.0        // Output common mode, V
) (
    input real i_pd_in,
    output real v_p,
    output real v_n
);
    real v_diff;

    // Ideal DC removal and current-to-voltage conversion. I_BIAS is fixed,
    // not an adaptive estimate. No noise, clipping, or bandwidth limit yet.
    always_comb begin
        v_diff = Z_T * (i_pd_in-I_BIAS);
        v_p = V_CM + v_diff/2.0;
        v_n = V_CM - v_diff/2.0;
    end
endmodule

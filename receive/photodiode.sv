module photodiode #(
    parameter real RESPONSIVITY = 0.8, // A/W, ideal PIN photodiode
    parameter real I_DARK = 0.0        // Dark current, A; disabled by default
) (
    input real p_opt_in,
    output real i_pd_out
);
    // No shot noise, saturation, or bandwidth limitation yet.
    always_comb begin
        i_pd_out = RESPONSIVITY * p_opt_in + I_DARK;
    end
endmodule

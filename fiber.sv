module optical_fiber #(
    parameter real LOSS_DB = 0.0 // Total optical power loss, dB; zero is ideal
) (
    input real p_opt_in,
    output real p_opt_out
);
    // Power-domain loss only. No propagation delay, dispersion, or polarization.
    // Power attenuation uses /10, unlike field-amplitude attenuation's /20.
    always_comb begin
        p_opt_out = p_opt_in * (10.0**(-LOSS_DB/10.0));
    end
endmodule

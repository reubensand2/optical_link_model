module rx_slicer #(
    parameter int unsigned N_SYMBOLS = 64,
    parameter int unsigned B_DSP = 12,
    parameter real THRESH_LOW = -42.0,
    parameter real THRESH_MID = 0.0,
    parameter real THRESH_HIGH = 42.0,
    parameter bit USE_EXTERNAL_THRESHOLDS = 1'b0,
    parameter bit ENABLE_ADAPTATION = 1'b0,
    parameter real ADAPT_MU = 1.0/64.0,
    parameter real INIT_LEVEL_0 = -63.0,
    parameter real INIT_LEVEL_1 = -21.0,
    parameter real INIT_LEVEL_2 = 21.0,
    parameter real INIT_LEVEL_3 = 63.0,
    parameter real MIN_LEVEL_SPACING = 1.0
) (
    input logic     clk,
    input logic     rst,
    input logic     valid_in,
    input logic signed [B_DSP-1:0] dsp_data [N_SYMBOLS-1:0],
    input real threshold_low,
    input real threshold_mid,
    input real threshold_high,
    input logic adapt_enable, // Select tracked midpoints; otherwise use old mode
    input logic adapt_freeze, // Hold estimates, while still slicing at tracked midpoints
    output logic signed [2:0] pam4_symbols [N_SYMBOLS-1:0],
    output logic valid_out
);
    // Default preserves parameter-based slicing. The BER experiment enables
    // external thresholds to switch calibration at runtime, between valid words.
    real active_threshold_low, active_threshold_mid, active_threshold_high;
    real level_estimates [0:3];
    longint unsigned class_visits [0:3];
    longint unsigned guard_count, unknown_count;
    assign active_threshold_low = (ENABLE_ADAPTATION && adapt_enable) ?
        (level_estimates[0]+level_estimates[1])/2.0 :
        (USE_EXTERNAL_THRESHOLDS ? threshold_low : THRESH_LOW);
    assign active_threshold_mid = (ENABLE_ADAPTATION && adapt_enable) ?
        (level_estimates[1]+level_estimates[2])/2.0 :
        (USE_EXTERNAL_THRESHOLDS ? threshold_mid : THRESH_MID);
    assign active_threshold_high = (ENABLE_ADAPTATION && adapt_enable) ?
        (level_estimates[2]+level_estimates[3])/2.0 :
        (USE_EXTERNAL_THRESHOLDS ? threshold_high : THRESH_HIGH);

    initial begin
        if (ENABLE_ADAPTATION && (!(ADAPT_MU > 0.0 && ADAPT_MU <= 1.0) ||
            MIN_LEVEL_SPACING <= 0.0 || INIT_LEVEL_1-INIT_LEVEL_0 < MIN_LEVEL_SPACING ||
            INIT_LEVEL_2-INIT_LEVEL_1 < MIN_LEVEL_SPACING ||
            INIT_LEVEL_3-INIT_LEVEL_2 < MIN_LEVEL_SPACING))
            $fatal(1, "Invalid level-tracker step size or initial spacing");
    end

    // Thresholds are in DSP/ADC code units. Decisions are normalized signed
    // PAM4 amplitudes, not reconstructed seven-bit DAC codes. Exact threshold
    // ties select the upper level. Real thresholds allow half-code midpoints.
    // Defaults assume -63/-21/+21/+63 input levels.
    always_ff @(posedge clk or negedge rst) begin
        real work_levels [0:3];
        longint unsigned work_visits [0:3];
        longint unsigned work_guards, work_unknowns;
        real low_t, mid_t, high_t, sample_value, candidate;
        integer decided_class;
        bit ordered_update;
        if (!rst) begin
            valid_out <= 1'b0;
            for (int i = 0; i < N_SYMBOLS; i++)
                pam4_symbols[i] <= '0;
            level_estimates[0] <= INIT_LEVEL_0;
            level_estimates[1] <= INIT_LEVEL_1;
            level_estimates[2] <= INIT_LEVEL_2;
            level_estimates[3] <= INIT_LEVEL_3;
            for (int k = 0; k < 4; k++) class_visits[k] <= 0;
            guard_count <= 0;
            unknown_count <= 0;
        end else begin
            valid_out <= valid_in;
            if (valid_in) begin
                // Each group is processed in time order. Temporary state is
                // updated after each decision; committing only once avoids
                // losing earlier updates to repeated nonblocking assignments.
                for (int k = 0; k < 4; k++) begin
                    work_levels[k] = level_estimates[k];
                    work_visits[k] = class_visits[k];
                end
                work_guards = guard_count;
                work_unknowns = unknown_count;
                for (int i = 0; i < N_SYMBOLS; i++) begin
                    if (ENABLE_ADAPTATION && adapt_enable) begin
                        low_t = (work_levels[0]+work_levels[1])/2.0;
                        mid_t = (work_levels[1]+work_levels[2])/2.0;
                        high_t = (work_levels[2]+work_levels[3])/2.0;
                    end else begin
                        low_t = active_threshold_low;
                        mid_t = active_threshold_mid;
                        high_t = active_threshold_high;
                    end
                    if ($isunknown(dsp_data[i])) begin
                        pam4_symbols[i] <= 'x;
                        if (ENABLE_ADAPTATION && adapt_enable)
                            work_unknowns = work_unknowns + 1;
                    end else begin
                        sample_value = $itor($signed(dsp_data[i]));
                        if (sample_value < low_t) decided_class = 0;
                        else if (sample_value < mid_t) decided_class = 1;
                        else if (sample_value < high_t) decided_class = 2;
                        else decided_class = 3;
                        case (decided_class)
                            0: pam4_symbols[i] <= -3'sd3;
                            1: pam4_symbols[i] <= -3'sd1;
                            2: pam4_symbols[i] <= 3'sd1;
                            3: pam4_symbols[i] <= 3'sd3;
                        endcase
                        if (ENABLE_ADAPTATION && adapt_enable) begin
                            work_visits[decided_class] = work_visits[decided_class] + 1;
                            if (!adapt_freeze) begin
                                candidate = work_levels[decided_class] +
                                    ADAPT_MU*(sample_value-work_levels[decided_class]);
                                ordered_update = 1'b1;
                                if (decided_class > 0)
                                    if (candidate-work_levels[decided_class-1] < MIN_LEVEL_SPACING)
                                        ordered_update = 1'b0;
                                if (decided_class < 3)
                                    if (work_levels[decided_class+1]-candidate < MIN_LEVEL_SPACING)
                                        ordered_update = 1'b0;
                                if (ordered_update) work_levels[decided_class] = candidate;
                                else work_guards = work_guards + 1;
                            end
                        end
                    end
                end
                if (ENABLE_ADAPTATION && adapt_enable) begin
                    for (int k = 0; k < 4; k++) begin
                        level_estimates[k] <= work_levels[k];
                        class_visits[k] <= work_visits[k];
                    end
                    guard_count <= work_guards;
                    unknown_count <= work_unknowns;
                end
            end
        end
    end
    
endmodule

// Preliminary physical hard macro; not a timing model.
(* blackbox *) module tdc_core_d16 (
    input wire START,
    input wire STOP,
    output wire Q0, Q1, Q2, Q3, Q4, Q5, Q6, Q7,
    Q8, Q9, Q10, Q11, Q12, Q13, Q14, Q15,
    inout wire VDD,
    inout wire VSS
);
endmodule

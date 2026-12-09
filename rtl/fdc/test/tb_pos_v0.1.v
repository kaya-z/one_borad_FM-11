`timescale 1ns/1ps
module tb_pos;
    reg [6:0] t; reg h; reg [5:0] s; wire [31:0] off; wire l128, bad;
    fdc_pos d(.track(t), .side(h), .sector(s), .offset(off), .len_128(l128), .bad(bad));
    integer fd, r, n = 0, e = 0, a, b, c, o, l;
    initial begin
        fd = $fopen("pos_vectors.txt", "r");
        while (!$feof(fd)) begin
            r = $fscanf(fd, "%d %d %d %d %d\n", a, b, c, o, l);
            if (r == 5) begin t = a; h = b; s = c; #1; n = n + 1;
                if (off !== o || l128 !== l[0] || bad) begin e = e + 1; if (e < 6) $display("MISMATCH t=%0d h=%0d s=%0d exp %0d got %0d", a, b, c, o, off); end end
        end
        t = 77; h = 0; s = 1; #1; if (!bad) begin e = e + 1; $display("bad(track) missing"); end
        t = 3; s = 27; #1; if (!bad) begin e = e + 1; $display("bad(sector) missing"); end
        t = 3; s = 0; #1; if (!bad) begin e = e + 1; $display("bad(sector0) missing"); end
        $display("vectors=%0d errors=%0d %s", n, e, e ? "FAIL" : "PASS"); $finish;
    end
endmodule

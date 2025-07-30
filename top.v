module top(
input sys_clk,
output IO0,
output IO1,
output IO2,
output LED0,
output LED1,
output LED2,
output LCD_CLK,
output LCD_HS,
output LCD_VS,
output [5:0] LCD_B,
output [5:0] LCD_G,
output [5:0] LCD_R,
output LCD_DE,
output HS_FB,
input HS_BUF,
input VS_BUF,
input DOT_CLK,
input SIG_LO,
input SIG_HI
//output VGA_HS,
//output VGA_VS,
//output VGA_BH,
//output VGA_BL,
//output VGA_GH,
//output VGA_GL,
//output VGA_RH,
//output VGA_RL
);

reg [24:0] cnt;
assign IO0 = cnt[24:23] == 0;
//assign IO1 = cnt[24:23] == 1;
//assign IO2 = cnt[23:22] == 1;

//assign VGA_HS = hs;
//assign VGA_VS = vs;
//assign VGA_RH = 0;
//assign VGA_RL = 0;
//assign VGA_BH = 0;
//assign VGA_BL = 0;
//assign VGA_GH = lcd_de ? (cnt_hs[5:0] == 0 || cnt_vs[4:0] == 0) : 0;
//assign VGA_GL = lcd_de ? 1'b1 : 0;

always @ (posedge sys_clk) begin
  cnt <= cnt + 1;
end

assign LED0 = 1;
assign LED1 = 0;
assign LED2 = 1;

///////////////////////////////////////////////////////
// Video pipeline
///////////////////////////////////////////////////////
reg disp_clk; // 25M
// derive display clock
always @ (posedge sys_clk) begin
  disp_clk <= ~disp_clk;
end

reg [9:0] cnt_disp_hs;
reg [9:0] cnt_disp_vs;
// drive display sync (800x525)
always @ (posedge disp_clk) begin
  if (cnt_disp_hs == 799) begin
    cnt_disp_hs <= 0;
	 if (cnt_disp_vs == 524)
	   cnt_disp_vs <= 0;
	 else
	   cnt_disp_vs <= cnt_disp_vs + 1;
  end else begin
    cnt_disp_hs <= cnt_disp_hs + 1;
  end
end
// 16,640,30,114
wire disp_hs = cnt_disp_hs < 656 || cnt_disp_hs >= 686;
// 7, 480, 3, 35
wire disp_vs = cnt_disp_vs < 487 || cnt_disp_vs >= 490;
wire disp_de = cnt_disp_hs >= 16 && cnt_disp_hs < 656 && cnt_disp_vs >= 7 && cnt_disp_vs < 487;

assign LCD_CLK = disp_clk;
assign LCD_HS = disp_hs;
assign LCD_VS = disp_vs;
assign LCD_DE = disp_de;
assign LCD_R = disp_de && (cnt_disp_hs[6:0] == 7'h7f || cnt_disp_vs[5:0] == 6'h3f) ? 6'b111111 : 0;
assign LCD_B = disp_de && (cnt_disp_hs[6:0] == 5'h1f || cnt_disp_vs[5:0] == 4'hf) ? 6'b111111 : 0;


reg [9:0] cnt_inp_hs;
reg [8:0] cnt_inp_vs;
reg prev_vs_buf;
assign HS_FB = cnt_inp_hs >= 615;
// generate DOT_CLK feeback
always @ (posedge DOT_CLK) begin
  if (prev_vs_buf & ~VS_BUF) begin
    cnt_inp_hs <= 0;
	 cnt_inp_vs <= 0;
  end else begin
    if (cnt_inp_hs == 669) begin
      cnt_inp_hs <= 0;
		cnt_inp_vs <= cnt_inp_vs + 1;
    end else
      cnt_inp_hs <= cnt_inp_hs + 1;
  end
  prev_vs_buf <= VS_BUF;
end

reg fifo_wr_en;
reg [31:0] fifo_wr_data;
reg [29:0] pix_in_save;
wire [1:0] pix_in = {SIG_HI, SIG_LO & ~SIG_HI};

wire [5:0] inp_h_pos = cnt_inp_hs[8:3] - 10;
wire [8:0] inp_v_pos = cnt_inp_vs - 16;

// puts pixel data into the fifo
// each packet has 16 pix, horiz, vert position
always @ (posedge DOT_CLK) begin
  if (cnt_inp_hs >= 80 && cnt_inp_hs < 592 && cnt_inp_vs >= 16 && cnt_inp_vs < 272) begin
	 if (cnt_inp_hs[2:0] == 7) begin
	   fifo_wr_en <= 1;
		// 32 bit
		fifo_wr_data <= {pix_in, pix_in_save, inp_v_pos[7:0], inp_h_pos, 2'b11};
	 end else begin
	   pix_in_save[{cnt_inp_hs[2:0], 1'b1} -: 2 ] <= pix_in;
		fifo_wr_en <= 0;
	 end
  end else begin
    fifo_wr_en <= 0;
  end
end

wire fifo_empty;
wire fifo_full;
reg [15:0] fb_wr_data;
reg [13:0] fb_wr_addr;
wire [31:0] fifo_rd_data;
reg fb_wr_en;
reg fifo_rd_en;

assign IO2 = fifo_full;
assign IO1 = fifo_empty;

//wire [13:0] tmp_addr = {cnt_inp_vs[7:0], cnt_inp_hs[8:3]};
//always @ (posedge DOT_CLK) begin
//  if (cnt_inp_hs[2:0] == 7 && cnt_inp_hs < 512 && cnt_inp_vs < 256 && !fifo_full) begin
//	fifo_wr_en <= 1;
//   if (cnt_inp_hs[3] | cnt_inp_vs[3])
//	  fifo_wr_data <= {16'hffff, tmp_addr, 2'b11};
//   else
//	  fifo_wr_data <= {16'h0000, tmp_addr, 2'b11};
//  end else
//    fifo_wr_en <= 0;
//end

// puts pixel data from fifo into memory
always @ (posedge disp_clk) begin
  if (!fifo_empty) begin
    fb_wr_data <= fifo_rd_data[31:16];
    fb_wr_addr <= fifo_rd_data[15:2];
    fb_wr_en   <= 1;
    fifo_rd_en <= 1;
  end else begin
    fifo_rd_en <= 0;
    fb_wr_en   <= 0;
  end
end

reg [13:0] fb_rd_addr;
wire [15:0] fb_rd_data;
reg [15:0] disp_pix;

// puts pixels from memory to the screen
wire [6:0] disp_x = cnt_disp_hs[9:3] - 2;
wire [9:0] disp_y = cnt_disp_vs - 7;
always @ (posedge disp_clk) begin
  if (disp_de && disp_x < 64 && disp_y < 256) begin
    if (cnt_disp_hs[2:0] == 7)
      fb_rd_addr <= {disp_y[7:0], disp_x[5:0]};
    else if (cnt_disp_hs[2:0] == 0)
	   disp_pix <= fb_rd_data;
  end else begin
    disp_pix <= 0;
  end
end

// fifo: 32 deep, 32bit
pixel_fifo pixel_fifo_inst (
  .wr_clk(DOT_CLK),
  .rd_clk(disp_clk),
  .din(fifo_wr_data),
  .wr_en(fifo_wr_en),
  .rd_en(fifo_rd_en),
  .dout(fifo_rd_data),
  .full(fifo_full),
  .empty(fifo_empty)
);

// memory: 512x256
frame_buf frame_buf_inst (
  .clka(disp_clk),
  .wea(fb_wr_en),
  .addra(fb_wr_addr),
  .dina(fb_wr_data),
  .clkb(disp_clk),
  .addrb(fb_rd_addr),
  .doutb(fb_rd_data)
);

assign LCD_G = disp_de ? {disp_pix[{cnt_disp_hs[2:0], 1'b1} -: 2], 4'h0} : 0;

endmodule
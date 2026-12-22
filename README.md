# Bot DCA dương EMA 10-20-30 (MetaTrader 5)

File bot: `MQL5/Experts/EMA_DCA_Duong.mq5`. Chỉ đánh **Long**.

## Quy tắc

| Lệnh | Điều kiện | Rủi ro | SL |
|---|---|---|---|
| 1 | H1 có EMA10 > EMA20 > EMA30, và M5 vừa chuyển sang xếp tăng | 1R = 1% balance | Dưới đáy M5 gần nhất |
| 2 | Giá chạy +1R | 1R | Giá vào lệnh 1 (lệnh 1 đã về hòa vốn) |
| 3 | Giá rời xa rồi hồi về gần EMA30 M5, nến đóng trên EMA30, H1 còn xếp tăng, giá cao hơn các lệnh trước | Phần lãi còn lại tại SL chung | Dưới đáy hồi, dời cả lệnh 1-2 lên theo |
| 4 | Như lệnh 3 | Như lệnh 3 | Như lệnh 3, dời cả 3 lệnh trước |

**Chốt lời:** khi lệnh 4 đạt 3R của chính nó (3 lần khoảng cách SL), đóng cả 4 lệnh.
Nếu chưa có đủ 4 lệnh thì chuỗi chỉ thoát khi dính SL.

Tín hiệu EMA chỉ lấy trên nến đã đóng.

## Cài đặt

1. Mở MT5 > File > Open Data Folder, chép file `.mq5` vào `MQL5/Experts`.
2. Mở file bằng MetaEditor, bấm F7 để biên dịch.
3. Backtest: Ctrl+R (Strategy Tester), chọn "Every tick based on real ticks".
4. Chạy demo trước, rồi mới gắn vào chart tiền thật và bật Algo Trading.

Cần tài khoản **hedging**. Mỗi cặp tiền chỉ gắn bot vào một chart.

## Rủi ro của lệnh 3 và 4 (`InpAddRisk`)

- **Lãi còn lại tại SL chung** (mặc định): nếu dính SL sau khi nhồi, cả chuỗi về khoảng hòa vốn.
- **Toàn bộ lãi đang mở**: nguy hiểm. Khi giá về SL, các lệnh cũ cũng mất lãi hoặc lỗ,
  nên tổng lỗ có thể vượt xa 1R, thậm chí cháy tài khoản.

Cả hai cách đều **không** tính phí và trượt giá. Vol lệnh 3 và 4 thường rất lớn, nên gap hoặc
trượt giá mạnh vẫn có thể gây lỗ nhiều R. Muốn an toàn hơn: giảm `InpAddRiskPct` (ví dụ 50),
giảm `InpMaxMarginPct`, hoặc tăng `InpMinSLATR`.
